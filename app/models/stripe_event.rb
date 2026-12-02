# A Stripe webhook event, stored on receipt and processed later in ProcessStripeEventJob
# (ADR 0030). The Stripe event id is unique, so a redelivered event is stored and processed once.
# == Schema Information
#
# Table name: stripe_events
#
#  id              :bigint           not null, primary key
#  error           :text
#  event_type      :string           not null
#  payload         :jsonb            not null
#  processed_at    :datetime
#  received_at     :datetime         not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  organization_id :bigint
#  stripe_event_id :string           not null
#
# Indexes
#
#  index_stripe_events_on_organization_id  (organization_id)
#  index_stripe_events_on_stripe_event_id  (stripe_event_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => nullify
#
class StripeEvent < ApplicationRecord
  STALLED_AFTER = 1.minute
  HANDLED_TYPES = %w[
    checkout.session.completed customer.subscription.created customer.subscription.updated
    customer.subscription.deleted invoice.paid invoice.payment_failed
  ].freeze

  # The event names no organization we know (yet). Raised so that the job retries: a customer id may
  # be saved just after the event arrives.
  class OrganizationNotFound < StandardError
    def initialize(message = "organization not found") = super
  end

  belongs_to :organization, optional: true

  validates :stripe_event_id, presence: true, uniqueness: true
  validates :event_type, :received_at, presence: true

  # Stores a verified event (the parsed webhook body) and returns the record, or nil when that
  # event id was already received. The unique index decides; the validation is its early form.
  def self.receive(event)
    create!(stripe_event_id: event.fetch("id"), event_type: event.fetch("type"), payload: event, received_at: Time.current)
  rescue ActiveRecord::RecordNotUnique
    nil
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record.errors.of_kind?(:stripe_event_id, :taken)

    nil
  end

  # Received but not processed for a while: the job was probably lost (the enqueue failed after the
  # row was stored), so a redelivery enqueues it again.
  def stalled? = processed_at.nil? && received_at < STALLED_AFTER.ago

  def object = payload.dig("data", "object") || {}

  def occurred_at = Time.at(payload.fetch("created")).utc

  # Applies the event once. The row is locked so concurrent jobs wait; a failure leaves the event
  # unprocessed with the error for the job's retry (and for whoever looks at the table).
  def process!
    report_usage_before_cancellation
    with_lock do
      next if processed_at

      apply if HANDLED_TYPES.include?(event_type)
      update!(processed_at: Time.current)
    end
  rescue StandardError => e
    update_columns(error: "#{e.class}: #{e.message}".truncate(1_000), updated_at: Time.current)
    raise
  end

  # The retries are exhausted: stop for good and keep the reason (the table is the dead letter queue).
  def give_up(error)
    update!(processed_at: Time.current, error: "gave up: #{error.class}: #{error.message}".truncate(1_000))
  end

  private
    # Usage up to the end of the subscription is reported before the cancellation is applied; if
    # that fails the event stays unprocessed and is retried. It runs outside the transaction of
    # #process! on purpose: the two-phase report (UsageReport#flush) depends on its own short
    # commits around the HTTP call, and inside an outer transaction a rollback would forget what
    # Stripe already accepted (double billing on the retry).
    def report_usage_before_cancellation
      return unless event_type == "customer.subscription.deleted" && processed_at.nil?

      resolve_organization { nil }&.flush_usage
    end

    def apply
      customer_mismatch = nil
      self.organization = resolve_organization { |candidate| customer_mismatch = candidate }
      return record_customer_mismatch(customer_mismatch) if customer_mismatch

      raise OrganizationNotFound unless organization

      self.error = nil
      case event_type
      when "checkout.session.completed" then organization.sync_checkout_completed(object, at: occurred_at)
      when "customer.subscription.created", "customer.subscription.updated" then organization.sync_subscription(object, at: occurred_at)
      when "customer.subscription.deleted" then organization.sync_subscription_deleted(object, at: occurred_at)
      when "invoice.paid" then organization.sync_invoice_paid(object, at: occurred_at)
      when "invoice.payment_failed" then organization.sync_payment_failed(object, at: occurred_at)
      end
    end

    # The Stripe customer id names the organization. Without a match, the organization id the app
    # itself put into the object (the checkout session's client_reference_id, else the metadata) is
    # trusted only while the organization has no other Stripe customer; otherwise the block gets that
    # organization and the event is rejected.
    def resolve_organization
      customer = object["customer"].presence
      by_customer = Organization.find_by(stripe_customer_id: customer) if customer
      return by_customer if by_customer

      id = event_type == "checkout.session.completed" ? object["client_reference_id"].presence : object.dig("metadata", "organization_id").presence
      candidate = Organization.find_by(id:) if id
      if candidate && customer && candidate.stripe_customer_id.present?
        yield candidate
        return nil
      end
      candidate
    end

    def record_customer_mismatch(candidate)
      Rails.logger.warn("Stripe event #{stripe_event_id}: customer #{object['customer']} does not match organization #{candidate.id}")
      AuditEvent.record("billing.customer_mismatch", subject: self, organization: candidate, actor: nil,
        metadata: { event: stripe_event_id, customer: object["customer"], expected: candidate.stripe_customer_id })
      self.error = "customer mismatch"
    end
end

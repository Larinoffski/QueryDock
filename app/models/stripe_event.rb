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

  belongs_to :organization, optional: true

  validates :stripe_event_id, presence: true, uniqueness: true
  validates :event_type, :received_at, presence: true

  # Stores a verified event (the parsed webhook body) and returns the record, or nil when that
  # event id was already received.
  def self.receive(event)
    return if exists?(stripe_event_id: event.fetch("id"))

    create!(stripe_event_id: event.fetch("id"), event_type: event.fetch("type"), payload: event, received_at: Time.current)
  rescue ActiveRecord::RecordNotUnique # a concurrent delivery of the same event won the race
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
    with_lock do
      next if processed_at

      self.organization = resolve_organization
      self.error = organization ? apply : "organization not found"
      update!(processed_at: Time.current)
    end
  rescue StandardError => e
    update_columns(error: "#{e.class}: #{e.message}".truncate(1_000), updated_at: Time.current)
    raise
  end

  private
    # Returns nil: the only error text is set above, for events that match no organization.
    def apply
      case event_type
      when "checkout.session.completed" then organization.sync_checkout_completed(object, at: occurred_at)
      when "customer.subscription.created", "customer.subscription.updated" then organization.sync_subscription(object, at: occurred_at)
      when "customer.subscription.deleted" then organization.sync_subscription_deleted(object, at: occurred_at)
      when "invoice.paid" then organization.sync_invoice_paid(object, at: occurred_at)
      when "invoice.payment_failed" then organization.sync_payment_failed(object, at: occurred_at)
      end
      nil
    end

    # The checkout session names the organization; everything else is found by its Stripe customer,
    # with the organization id stored in the object's metadata as the fallback.
    def resolve_organization
      Organization.find_by(id: object["client_reference_id"].presence) ||
        Organization.find_by(stripe_customer_id: object["customer"].presence) ||
        Organization.find_by(id: object.dig("metadata", "organization_id").presence)
    end
end

# Plan, subscription state and the Stripe calls of an organization (ADR 0029, 0030).
#
# `plan` is the plan the subscription was last synced to; `effective_plan` is what limits are
# computed from: pro only while the subscription is active or trialing, or past due inside the
# grace period (STRIPE_PAST_DUE_GRACE_DAYS). Stripe webhooks are the only writer of the
# subscription fields, through the sync_* methods below.
module Organization::Billable
  extend ActiveSupport::Concern

  ACTIVE_STATUSES = %w[active trialing].freeze
  # Statuses of a subscription that is (or may still become again) paid.
  PRO_STATUSES = (ACTIVE_STATUSES + %w[past_due]).freeze

  included do
    has_many :stripe_events, dependent: :nullify
    has_many :usage_reports, dependent: :delete_all

    validates :stripe_customer_id, uniqueness: true, allow_nil: true
  end

  def effective_plan
    return "free" unless pro? && billing_in_good_standing?

    "pro"
  end

  def subscribed? = effective_plan == "pro"

  # Creates the Stripe customer on first use. The organization row is locked so that two
  # concurrent requests do not create two customers.
  def stripe_customer!(email: nil)
    return stripe_customer_id if stripe_customer_id.present?

    with_lock do
      next stripe_customer_id if stripe_customer_id.present?

      customer = Stripe::Customer.create({
        name:, email:, metadata: { organization_id: id.to_s }, address: (country ? { country: } : nil)
      }.compact)
      update!(stripe_customer_id: customer.id)
      stripe_customer_id
    end
  end

  def checkout_session(success_url:, cancel_url:, email: nil)
    billing = Rails.configuration.x.billing
    Stripe::Checkout::Session.create(
      mode: "subscription",
      customer: stripe_customer!(email:),
      client_reference_id: id.to_s,
      # The metered price has no quantity: usage comes from meter events (ReportUsageJob).
      line_items: [ { price: billing.price_pro_base, quantity: 1 }, { price: billing.price_pro_metered } ],
      subscription_data: { metadata: { organization_id: id.to_s } },
      success_url:, cancel_url:
    )
  end

  def portal_session(return_url:)
    Stripe::BillingPortal::Session.create(customer: stripe_customer!, return_url:)
  end

  # Webhook handlers. Each applies one Stripe object at the time of its event and returns false
  # (changing nothing) when a newer event was already applied: events arrive out of order.
  def sync_checkout_completed(session, at:)
    sync_billing(at:, action: "billing.checkout_completed") do
      self.stripe_customer_id ||= session["customer"]
      self.stripe_subscription_id = session["subscription"] if session["subscription"].present?
      if session["payment_status"].in?(%w[paid no_payment_required]) && !PRO_STATUSES.include?(subscription_status)
        self.subscription_status = "active"
        self.plan = "pro"
      end
    end
  end

  def sync_subscription(subscription, at:)
    sync_billing(at:, action: "billing.subscription_synced") do
      assign_subscription(subscription["status"], since: at)
      self.stripe_subscription_id = subscription["id"]
      self.current_period_end = subscription_period_end(subscription) || current_period_end
    end
  end

  def sync_subscription_deleted(subscription, at:)
    return false if stripe_subscription_id.present? && stripe_subscription_id != subscription["id"]

    sync_billing(at:, action: "billing.subscription_canceled") { assign_subscription("canceled") }
  end

  def sync_invoice_paid(invoice, at:)
    sync_billing(at:, action: "billing.invoice_paid", metadata: { invoice: invoice["id"], amount_paid: invoice["amount_paid"] }) do
      assign_subscription("active") if subscription_status == "past_due"
    end
  end

  def sync_payment_failed(invoice, at:)
    sync_billing(at:, action: "billing.payment_failed", metadata: { invoice: invoice["id"] }) do
      assign_subscription("past_due", since: at) if PRO_STATUSES.include?(subscription_status)
    end
  end

  private
    def billing_in_good_standing?
      return true if ACTIVE_STATUSES.include?(subscription_status)

      subscription_status == "past_due" && past_due_since.present? && past_due_since > Rails.configuration.x.billing.past_due_grace.ago
    end

    def assign_subscription(status, since: Time.current)
      self.subscription_status = status
      self.plan = PRO_STATUSES.include?(status) ? "pro" : "free"
      self.past_due_since = status == "past_due" ? (past_due_since || since) : nil
    end

    # The period end moved from the subscription to its items in newer API versions.
    def subscription_period_end(subscription)
      timestamp = subscription["current_period_end"] || subscription.dig("items", "data", 0, "current_period_end")
      Time.at(timestamp).utc if timestamp
    end

    # Runs the block on the locked, fresh row, stores the sync time and audits what changed.
    def sync_billing(at:, action:, metadata: {})
      with_lock do
        next false if billing_synced_at && at < billing_synced_at

        yield
        self.billing_synced_at = at
        save!
        changes = saved_changes.except("updated_at", "billing_synced_at")
        AuditEvent.record(action, subject: self, organization: self, actor: nil, metadata: metadata.merge(changes:))
        true
      end
    end
end

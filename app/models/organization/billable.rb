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
  TERMINAL_STATUSES = %w[canceled incomplete_expired].freeze
  # Tiebreak for two events with the same `created` second: the worse state wins, so a canceled
  # subscription never goes back to active (ADR 0030).
  STATUS_RANK = { "canceled" => 4, "incomplete_expired" => 4, "unpaid" => 3, "past_due" => 2, "paused" => 1 }.freeze

  class AlreadySubscribed < StandardError; end

  included do
    has_many :stripe_events, dependent: :nullify
    has_many :usage_reports, dependent: :delete_all

    validates :stripe_customer_id, uniqueness: true, allow_nil: true

    # Organizations whose usage may still need reporting: subscribed now, or recently enough that the
    # counters of the last two months can hold unreported usage (they expire after 45 days).
    scope :reportable_usage, -> {
      where.not(stripe_customer_id: nil).where.not(subscription_started_at: nil)
        .merge(where(plan: "pro").or(where(subscription_synced_at: Usage::EXPIRY.seconds.ago..)))
    }
  end

  def effective_plan
    return "free" unless pro? && billing_in_good_standing?

    "pro"
  end

  def subscribed? = effective_plan == "pro"

  # A subscription exists at Stripe and has not ended: a second checkout would bill twice.
  def subscription_open? = stripe_subscription_id.present? && !TERMINAL_STATUSES.include?(subscription_status)

  # Reports the unreported usage of the previous and the current month (ReportUsageJob, and before
  # a subscription is ended).
  def flush_usage(now: Time.current)
    this_month = now.utc.beginning_of_month
    [ this_month.prev_month, this_month ].each { |month| UsageReport.flush(self, month, now:) }
  end

  # Creates the Stripe customer on first use. The organization row is locked so that two
  # concurrent requests do not create two customers.
  def stripe_customer!(email: nil)
    return stripe_customer_id if stripe_customer_id.present?

    with_lock do
      next stripe_customer_id if stripe_customer_id.present?

      customer = Stripe::Customer.create({
        name:, email:, metadata: { organization_id: id.to_s }, address: (country ? { country: } : nil)
      }.compact, { idempotency_key: "org-#{id}-customer" })
      update!(stripe_customer_id: customer.id)
      stripe_customer_id
    end
  end

  # The organization row is locked so that two clicks cannot open two sessions, and the Stripe
  # idempotency key makes a double submit within the minute return the same session.
  def checkout_session(success_url:, cancel_url:, email: nil)
    billing = Rails.configuration.x.billing
    with_lock do
      raise AlreadySubscribed if subscription_open?

      Stripe::Checkout::Session.create({
        mode: "subscription",
        customer: stripe_customer!(email:),
        client_reference_id: id.to_s,
        # The metered price has no quantity: usage comes from meter events (ReportUsageJob).
        line_items: [ { price: billing.price_pro_base, quantity: 1 }, { price: billing.price_pro_metered } ],
        # Bill on the first of the month (prorated first period), like the usage counters (ADR 0031).
        subscription_data: { metadata: { organization_id: id.to_s }, proration_behavior: "create_prorations",
                             billing_cycle_anchor: Time.now.utc.next_month.beginning_of_month.to_i },
        success_url:, cancel_url:
      }, { idempotency_key: "checkout-org-#{id}-#{Time.now.to_i / 60}" })
    end
  end

  def portal_session(return_url:)
    Stripe::BillingPortal::Session.create(customer: stripe_customer!, return_url:)
  end

  # Webhook handlers. Each applies one Stripe object at the time of its event and returns false
  # (changing nothing) when a newer event of its class was already applied: events arrive out of
  # order (ADR 0030).
  def sync_checkout_completed(session, at:)
    paid = session["payment_status"].in?(%w[paid no_payment_required])
    sync_billing(at:, action: "billing.checkout_completed", status: ("active" if paid)) do
      self.stripe_customer_id ||= session["customer"]
      self.stripe_subscription_id = session["subscription"] if session["subscription"].present?
      assign_subscription("active", since: at) if paid && !PRO_STATUSES.include?(subscription_status)
    end
  end

  def sync_subscription(subscription, at:)
    return false if subscription_open? && stripe_subscription_id != subscription["id"]

    sync_billing(at:, action: "billing.subscription_synced", status: subscription["status"]) do
      assign_subscription(subscription["status"], since: at)
      self.stripe_subscription_id = subscription["id"]
      self.current_period_end = subscription_period_end(subscription) || current_period_end
    end
  end

  def sync_subscription_deleted(subscription, at:)
    return false if stripe_subscription_id.present? && stripe_subscription_id != subscription["id"]

    sync_billing(at:, action: "billing.subscription_canceled", status: "canceled") { assign_subscription("canceled") }
  end

  def sync_invoice_paid(invoice, at:)
    sync_billing(at:, action: "billing.invoice_paid", kind: :invoice, metadata: { invoice: invoice["id"], amount_paid: invoice["amount_paid"] }) do
      change_status_from_invoice("active", invoice, at:) if subscription_status == "past_due"
    end
  end

  def sync_payment_failed(invoice, at:)
    sync_billing(at:, action: "billing.payment_failed", kind: :invoice, metadata: { invoice: invoice["id"] }) do
      change_status_from_invoice("past_due", invoice, at:) if PRO_STATUSES.include?(subscription_status)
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

    # An invoice moves the status only for the current subscription and not against a newer
    # subscription event; when it does, it also advances the subscription watermark.
    def change_status_from_invoice(status, invoice, at:)
      return unless invoice_subscription(invoice) == stripe_subscription_id
      return if stale?(:subscription, at, status)

      assign_subscription(status, since: at)
      self.subscription_synced_at = at
    end

    # Old API versions: invoice.subscription; newer: invoice.parent.subscription_details.subscription.
    def invoice_subscription(invoice)
      invoice["subscription"] || invoice.dig("parent", "subscription_details", "subscription")
    end

    # Older than the watermark of its class, or in the same second with a better status than the
    # current one (subscription class only).
    def stale?(kind, at, status)
      watermark = self[:"#{kind}_synced_at"]
      return false unless watermark
      return true if at < watermark

      kind == :subscription && at == watermark && STATUS_RANK.fetch(status, 0) < STATUS_RANK.fetch(subscription_status, 0)
    end

    # Runs the block on the locked, fresh row, stores the watermark and audits what changed.
    def sync_billing(at:, action:, kind: :subscription, status: nil, metadata: {})
      with_lock do
        next false if stale?(kind, at, status)

        yield
        self[:"#{kind}_synced_at"] = at
        self.subscription_started_at ||= at if PRO_STATUSES.include?(subscription_status)
        save!
        changes = saved_changes.except("updated_at", "subscription_synced_at", "invoice_synced_at")
        AuditEvent.record(action, subject: self, organization: self, actor: nil, metadata: metadata.merge(changes:))
        true
      end
    end
end

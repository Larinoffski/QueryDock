require "test_helper"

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
class StripeEventTest < ActiveSupport::TestCase
  setup do
    @org = organizations(:acme)
    @org.update!(stripe_customer_id: "cus_acme")
    @pro = organizations(:initech)
    @now = Time.current.change(usec: 0)
  end

  def receive(type, object, created: @now.to_i, id: "evt_#{SecureRandom.hex(6)}")
    StripeEvent.receive(stripe_event(type, object, id:, created:)).tap { |event| event.process! }
  end

  test "receive without an id or type raises KeyError" do
    assert_raises(KeyError) { StripeEvent.receive({ "type" => "invoice.paid" }) }
    assert_raises(KeyError) { StripeEvent.receive({ "id" => "evt_1" }) }
  end

  test "receive stores the event and a duplicate id is not stored twice" do
    event = stripe_event("invoice.paid", invoice_object(@pro), id: "evt_dup")

    assert_difference "StripeEvent.count", 1 do
      assert_kind_of StripeEvent, StripeEvent.receive(event)
    end
    assert_no_difference "StripeEvent.count" do
      assert_nil StripeEvent.receive(event)
    end
    stored = StripeEvent.find_by!(stripe_event_id: "evt_dup")

    assert_equal "invoice.paid", stored.event_type
    assert_equal "in_test", stored.payload.dig("data", "object", "id")
    assert_not_nil stored.received_at
    assert_nil stored.processed_at
  end

  test "checkout.session.completed links the customer and subscription and upgrades the organization" do
    event = receive("checkout.session.completed", checkout_object(@org, customer: "cus_acme", subscription: "sub_new"))

    @org.reload

    assert_equal "pro", @org.plan
    assert_equal "active", @org.subscription_status
    assert_equal "sub_new", @org.stripe_subscription_id
    assert_equal "pro", @org.effective_plan
    assert_equal @org, event.organization
    assert_not_nil event.processed_at
  end

  test "checkout.session.completed is audited without an actor and stamps the sync time" do
    receive("checkout.session.completed", checkout_object(@org, customer: "cus_acme"))
    audit = AuditEvent.where(organization: @org).last

    assert_equal "billing.checkout_completed", audit.action
    assert_nil audit.actor
    assert_equal @now, @org.reload.subscription_synced_at
  end

  test "checkout.session.completed finds the organization by client_reference_id when the customer is unknown" do
    @org.update!(stripe_customer_id: nil)
    receive("checkout.session.completed", checkout_object(@org, customer: "cus_brand_new"))

    assert_equal "cus_brand_new", @org.reload.stripe_customer_id
    assert_equal "pro", @org.effective_plan
  end

  test "checkout.session.completed of an unpaid session does not activate" do
    receive("checkout.session.completed", checkout_object(@org).merge(payment_status: "unpaid"))

    assert_predicate @org.reload, :free?
  end

  test "customer.subscription.created syncs status, period end and subscription id" do
    period_end = 25.days.from_now.to_i
    receive("customer.subscription.created", subscription_object(@org, id: "sub_1", period_end:).merge(customer: "cus_acme"))

    @org.reload

    assert_equal "pro", @org.plan
    assert_equal "active", @org.subscription_status
    assert_equal Time.at(period_end).utc, @org.current_period_end
    assert_equal "sub_1", @org.stripe_subscription_id
  end

  test "customer.subscription.updated moves between active and past due" do
    receive("customer.subscription.updated", subscription_object(@pro, status: "past_due"), created: @now.to_i + 5)

    assert_equal "past_due", @pro.reload.subscription_status
    assert_equal Time.at(@now.to_i + 5).utc, @pro.past_due_since
    assert_equal "pro", @pro.effective_plan

    receive("customer.subscription.updated", subscription_object(@pro), created: @now.to_i + 9)

    assert_equal "active", @pro.reload.subscription_status
    assert_nil @pro.past_due_since
  end

  test "every applied subscription event is audited" do
    receive("customer.subscription.updated", subscription_object(@pro, status: "past_due"))
    receive("customer.subscription.updated", subscription_object(@pro), created: @now.to_i + 1)

    assert_equal %w[billing.subscription_synced] * 2, AuditEvent.where(organization: @pro).order(:id).pluck(:action)
  end

  test "a subscription period end in the legacy top-level field is read too" do
    receive("customer.subscription.updated", subscription_object(@pro).except(:items).merge(current_period_end: 5.days.from_now.to_i))

    assert_in_delta 5.days.from_now.to_i, @pro.reload.current_period_end.to_i, 5
  end

  test "an incomplete or canceled status gives the free plan" do
    receive("customer.subscription.updated", subscription_object(@pro, status: "unpaid", id: "sub_initech"))

    assert_predicate @pro.reload, :free?
    assert_equal "free", @pro.effective_plan
  end

  test "customer.subscription.deleted cancels and downgrades" do
    receive("customer.subscription.deleted", subscription_object(@pro, status: "canceled", id: "sub_initech"))

    @pro.reload

    assert_equal "canceled", @pro.subscription_status
    assert_predicate @pro, :free?
    assert_equal "free", @pro.effective_plan
    assert_equal "billing.subscription_canceled", AuditEvent.where(organization: @pro).last.action
  end

  test "deleting a subscription that is no longer the organization's one is ignored" do
    receive("customer.subscription.deleted", subscription_object(@pro, status: "canceled", id: "sub_old"))

    assert_equal "active", @pro.reload.subscription_status
    assert_equal "pro", @pro.effective_plan
  end

  test "invoice.paid ends past due and is audited" do
    @pro.update!(subscription_status: "past_due", past_due_since: 2.days.ago)

    receive("invoice.paid", invoice_object(@pro))

    assert_equal "active", @pro.reload.subscription_status
    assert_nil @pro.past_due_since
    audit = AuditEvent.where(organization: @pro).last

    assert_equal "billing.invoice_paid", audit.action
    assert_equal "in_test", audit.metadata["invoice"]
  end

  test "invoice.paid does not revive a canceled subscription" do
    @pro.update!(subscription_status: "canceled", plan: "free")

    receive("invoice.paid", invoice_object(@pro))

    assert_equal "canceled", @pro.reload.subscription_status
  end

  test "invoice.payment_failed makes the subscription past due and is audited" do
    receive("invoice.payment_failed", invoice_object(@pro))

    @pro.reload

    assert_equal "past_due", @pro.subscription_status
    assert_equal @now, @pro.past_due_since
    assert_equal "pro", @pro.effective_plan
    assert_equal "billing.payment_failed", AuditEvent.where(organization: @pro).last.action
  end

  test "a second payment failure keeps the original past due start" do
    receive("invoice.payment_failed", invoice_object(@pro))
    receive("invoice.payment_failed", invoice_object(@pro), created: @now.to_i + 3600)

    assert_equal @now, @pro.reload.past_due_since
  end

  test "an older event never overwrites a newer state" do
    receive("customer.subscription.updated", subscription_object(@pro, status: "canceled", id: "sub_initech"), created: @now.to_i)
    stale = receive("customer.subscription.updated", subscription_object(@pro, status: "active", id: "sub_initech"), created: @now.to_i - 60)

    @pro.reload

    assert_equal "canceled", @pro.subscription_status
    assert_equal @now, @pro.subscription_synced_at
    assert_not_nil stale.processed_at
    assert_equal 1, AuditEvent.where(organization: @pro, action: "billing.subscription_synced").count
  end

  test "in the same second a worse status wins and a canceled subscription never goes back to active" do
    receive("customer.subscription.updated", subscription_object(@pro, status: "active"))
    receive("customer.subscription.updated", subscription_object(@pro, status: "past_due"))

    assert_equal "past_due", @pro.reload.subscription_status

    receive("customer.subscription.deleted", subscription_object(@pro, status: "canceled"))
    receive("customer.subscription.updated", subscription_object(@pro, status: "active"))

    assert_equal "canceled", @pro.reload.subscription_status
  end

  test "an invoice event cannot overwrite a newer subscription event" do
    receive("customer.subscription.updated", subscription_object(@pro, status: "canceled"), created: @now.to_i)
    receive("invoice.payment_failed", invoice_object(@pro), created: @now.to_i - 30)

    assert_equal "canceled", @pro.reload.subscription_status
  end

  test "invoice events and subscription events have separate watermarks" do
    receive("invoice.paid", invoice_object(@pro), created: @now.to_i)
    receive("customer.subscription.updated", subscription_object(@pro, status: "past_due"), created: @now.to_i - 30)

    @pro.reload

    assert_equal "past_due", @pro.subscription_status
    assert_equal @now, @pro.invoice_synced_at
  end

  test "a payment failure changes nothing when the invoice belongs to another subscription" do
    invoice = invoice_object(@pro).merge(parent: { subscription_details: { subscription: "sub_other" } })

    receive("invoice.payment_failed", invoice)

    assert_equal "active", @pro.reload.subscription_status
  end

  test "a subscription event for another subscription is ignored while the current one is open" do
    receive("customer.subscription.updated", subscription_object(@pro, id: "sub_other", status: "canceled"))

    @pro.reload

    assert_equal "sub_initech", @pro.stripe_subscription_id
    assert_equal "active", @pro.subscription_status
  end

  test "a new subscription is taken over once the previous one is canceled" do
    @pro.update!(subscription_status: "canceled", plan: "free")

    receive("customer.subscription.created", subscription_object(@pro, id: "sub_second"), created: @now.to_i + 1)

    assert_equal "sub_second", @pro.reload.stripe_subscription_id
    assert_equal "pro", @pro.effective_plan
  end

  test "the first sync stores when the subscription started" do
    receive("customer.subscription.created", subscription_object(@org, id: "sub_1").merge(customer: "cus_acme"))

    assert_equal @now, @org.reload.subscription_started_at

    receive("customer.subscription.updated", subscription_object(@org, id: "sub_1").merge(customer: "cus_acme"), created: @now.to_i + 60)

    assert_equal @now, @org.reload.subscription_started_at
  end

  test "a checkout for an organization that already has another customer is rejected and audited" do
    event = receive("checkout.session.completed", checkout_object(@org, customer: "cus_attacker"))

    @org.reload

    assert_equal "cus_acme", @org.stripe_customer_id
    assert_predicate @org, :free?
    assert_not_nil event.processed_at
    assert_match(/customer mismatch/, event.error)
    assert_nil event.organization
    audit = AuditEvent.where(action: "billing.customer_mismatch").sole

    assert_equal @org, audit.organization
    assert_equal({ "event" => event.stripe_event_id, "customer" => "cus_attacker", "expected" => "cus_acme" }, audit.metadata)
  end

  test "client_reference_id is ignored for events other than checkout completion" do
    event = StripeEvent.receive(stripe_event("invoice.paid", { id: "in_x", customer: "cus_unknown", client_reference_id: @org.id.to_s }))

    assert_raises(StripeEvent::OrganizationNotFound) { event.process! }
  end

  test "deleting the subscription first reports the usage still unreported" do
    Usage.redis.call("SET", Usage.billable_key(@pro, @now), 12)

    receive("customer.subscription.deleted", subscription_object(@pro, status: "canceled"))

    assert_equal 12, @pro.usage_reports.sole.reported_quantity
    assert_equal "canceled", @pro.reload.subscription_status
  end

  test "the usage report before a cancellation runs outside the event's transaction" do
    Usage.redis.call("SET", Usage.billable_key(@pro, @now), 12)
    event = StripeEvent.receive(stripe_event("customer.subscription.deleted", subscription_object(@pro, status: "canceled")))
    outside = StripeEvent.connection.open_transactions
    during = nil

    with_class_method(Stripe::Billing::MeterEvent, :create, ->(*) { during = StripeEvent.connection.open_transactions }) do
      event.process!
    end

    assert_equal outside, during
    assert_equal 12, @pro.usage_reports.sole.reported_quantity
  end

  test "a failed usage report keeps the subscription as it was and the event retriable" do
    Usage.redis.call("SET", Usage.billable_key(@pro, @now), 12)
    event = StripeEvent.receive(stripe_event("customer.subscription.deleted", subscription_object(@pro, status: "canceled")))

    with_class_method(Stripe::Billing::MeterEvent, :create, ->(*) { raise Stripe::APIConnectionError, "down" }) do
      assert_raises(Stripe::APIConnectionError) { event.process! }
    end

    assert_equal "active", @pro.reload.subscription_status
    assert_nil event.reload.processed_at
  end

  test "processing twice does nothing the second time" do
    event = receive("invoice.payment_failed", invoice_object(@pro))

    assert_no_difference "AuditEvent.count" do
      event.process!
    end
  end

  test "an event without an organization is retried, not marked processed" do
    event = StripeEvent.receive(stripe_event("invoice.paid", { id: "in_x", customer: "cus_nobody" }))

    assert_raises(StripeEvent::OrganizationNotFound) { event.process! }

    assert_nil event.reload.processed_at
    assert_equal "StripeEvent::OrganizationNotFound: organization not found", event.error
  end

  test "give_up marks an event processed with the reason" do
    event = StripeEvent.receive(stripe_event("invoice.paid", { id: "in_x", customer: "cus_nobody" }))

    event.give_up(RuntimeError.new("still failing"))

    assert_not_nil event.reload.processed_at
    assert_match(/gave up: RuntimeError: still failing/, event.error)
  end

  test "an unhandled type is marked processed" do
    event = receive("customer.updated", { id: "cus_acme", object: "customer" })

    assert_not_nil event.processed_at
    assert_nil event.error
  end

  test "a failure keeps the event unprocessed with the error and re-raises" do
    event = StripeEvent.receive(stripe_event("invoice.payment_failed", invoice_object(@pro)))

    with_class_method(AuditEvent, :record, ->(*, **) { raise "audit down" }) do
      assert_raises(RuntimeError) { event.process! }
    end

    event.reload

    assert_nil event.processed_at
    assert_match(/audit down/, event.error)
    assert_equal "active", @pro.reload.subscription_status

    event.process!

    assert_not_nil event.reload.processed_at
    assert_nil event.error
  end
end

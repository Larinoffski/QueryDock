# Builds Stripe event payloads and signs them like Stripe does. The events are realistic enough for
# the handlers; stripe-mock itself never sends webhooks (ADR 0032).
module StripeTestHelper
  WEBHOOK_SECRET = ENV.fetch("STRIPE_WEBHOOK_SECRET")

  def stripe_event(type, object, id: "evt_#{SecureRandom.hex(8)}", created: Time.current.to_i)
    { "id" => id, "object" => "event", "type" => type, "created" => created, "livemode" => false,
      "data" => { "object" => object.deep_stringify_keys } }
  end

  def subscription_object(organization, status: "active", id: organization.stripe_subscription_id || "sub_test", period_end: 1.month.from_now.to_i)
    { id:, object: "subscription", customer: organization.stripe_customer_id, status:,
      metadata: { organization_id: organization.id.to_s },
      items: { data: [ { current_period_end: period_end } ] } }
  end

  def invoice_object(organization, id: "in_test", amount_paid: 4900)
    { id:, object: "invoice", customer: organization.stripe_customer_id, amount_paid:,
      parent: { subscription_details: { subscription: organization.stripe_subscription_id } } }
  end

  def checkout_object(organization, customer: organization.stripe_customer_id, subscription: "sub_test")
    { id: "cs_test", object: "checkout.session", mode: "subscription", client_reference_id: organization.id.to_s,
      customer:, subscription:, payment_status: "paid" }
  end

  def stripe_signature(payload, timestamp: Time.now.to_i, secret: WEBHOOK_SECRET)
    "t=#{timestamp},v1=#{Stripe::Webhook::Signature.compute_signature(Time.at(timestamp), payload, secret)}"
  end

  def post_stripe_event(event, signature: nil, **options)
    payload = event.to_json
    post stripe_webhooks_path, params: payload,
      headers: { "Content-Type" => "application/json", "Stripe-Signature" => signature || stripe_signature(payload, **options) }
  end
end

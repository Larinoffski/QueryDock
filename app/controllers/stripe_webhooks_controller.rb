# POST /stripe/webhooks: Stripe's event delivery (ADR 0030). No session and no CSRF token: the
# request is authenticated by the signature of the raw body alone. It only verifies, stores and
# enqueues; the work happens in ProcessStripeEventJob, so the answer is fast and a retry by Stripe
# is harmless. ActionController::API: no browser checks, no CSRF, no cookies.
class StripeWebhooksController < ActionController::API
  # Stripe's events are a few KB; anything much larger is not from Stripe.
  MAX_BODY_BYTES = 1.megabyte

  rate_limit to: Rails.configuration.x.billing.webhook_rate_limit, within: 1.minute, by: -> { request.remote_ip },
    store: RateLimitStore.new, with: -> { head :too_many_requests }

  def create
    return head :content_too_large if request.content_length.to_i > MAX_BODY_BYTES

    payload = request.raw_post
    return head :content_too_large if payload.bytesize > MAX_BODY_BYTES

    event = Stripe::Webhook.construct_event(
      payload, request.headers["Stripe-Signature"], ENV.fetch("STRIPE_WEBHOOK_SECRET"),
      tolerance: Rails.configuration.x.billing.webhook_tolerance
    )
    if (stripe_event = StripeEvent.receive(JSON.parse(payload)))
      ProcessStripeEventJob.perform_later(stripe_event)
    else
      # A redelivery of an event we already hold: nothing to process, unless its job was lost.
      stripe_event = StripeEvent.find_by!(stripe_event_id: event.id)
      ProcessStripeEventJob.perform_later(stripe_event) if stripe_event.stalled?
    end
    head :ok
  rescue JSON::ParserError, Stripe::SignatureVerificationError, KeyError
    head :bad_request
  end
end

# Billing configuration from the environment (ADR 0014): Stripe object ids are not secrets.
# STRIPE_API_KEY and STRIPE_WEBHOOK_SECRET are secrets (see stripe.rb and the webhook controller).
Rails.application.configure do
  config.x.billing.price_pro_base = ENV.fetch("STRIPE_PRICE_PRO_BASE")
  config.x.billing.price_pro_metered = ENV.fetch("STRIPE_PRICE_PRO_METERED")
  config.x.billing.meter_event_name = ENV.fetch("STRIPE_METER_EVENT_NAME")
  # A past due subscription keeps pro limits this long, then falls back to the free plan.
  config.x.billing.past_due_grace = ENV.fetch("STRIPE_PAST_DUE_GRACE_DAYS").to_i.days
  # Webhook timestamps older than this are refused (replay protection); Stripe's default.
  config.x.billing.webhook_tolerance = 300
  # Webhook requests per client IP and minute (optional; Stripe's own volume is far below this).
  config.x.billing.webhook_rate_limit = ENV.fetch("STRIPE_WEBHOOK_RATE_LIMIT", "300").to_i
  # Processed StripeEvent rows older than this are deleted daily (PruneStripeEventsJob).
  config.x.billing.event_retention = ENV.fetch("STRIPE_EVENT_RETENTION_DAYS", "90").to_i.days
end

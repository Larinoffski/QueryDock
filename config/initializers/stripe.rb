# Stripe is configured from the environment: the real API in staging and production,
# stripe-mock locally and in tests (STRIPE_API_BASE points at it).
Stripe.api_key = ENV.fetch("STRIPE_API_KEY")
Stripe.api_base = ENV.fetch("STRIPE_API_BASE")

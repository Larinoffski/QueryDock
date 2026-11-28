# Applies a stored Stripe webhook event (StripeEvent#process!). Retried with growing waits through
# Sidekiq; the event is processed at most once however often the job runs.
class ProcessStripeEventJob < ApplicationJob
  retry_on StandardError, wait: :polynomially_longer, attempts: 10
  discard_on ActiveJob::DeserializationError

  def perform(stripe_event)
    stripe_event.process!
  end
end

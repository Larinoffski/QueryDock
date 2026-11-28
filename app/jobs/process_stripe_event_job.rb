# Applies a stored Stripe webhook event (StripeEvent#process!). Retried with growing waits by
# Active Job; when the attempts run out the event is marked processed with the reason and the job
# ends normally, so Sidekiq does not retry it again on top (no stacked retries).
class ProcessStripeEventJob < ApplicationJob
  ATTEMPTS = 10

  retry_on(StandardError, wait: :polynomially_longer, attempts: ATTEMPTS) do |job, error|
    job.arguments.first.give_up(error)
  end
  discard_on ActiveJob::DeserializationError

  def perform(stripe_event)
    stripe_event.process!
  end
end

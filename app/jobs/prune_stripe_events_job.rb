# Deletes processed Stripe events older than the retention (STRIPE_EVENT_RETENTION_DAYS, default 90;
# scheduled daily, see config/schedule.yml and ADR 0030). Their payloads hold customer data. Events
# that were never processed stay for inspection.
class PruneStripeEventsJob < ApplicationJob
  def perform
    StripeEvent.where(processed_at: ...Rails.configuration.x.billing.event_retention.ago).in_batches.delete_all
  end
end

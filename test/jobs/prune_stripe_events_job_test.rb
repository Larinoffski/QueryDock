require "test_helper"

class PruneStripeEventsJobTest < ActiveJob::TestCase
  def event_at(time, processed: true)
    StripeEvent.create!(stripe_event_id: "evt_#{SecureRandom.hex(4)}", event_type: "invoice.paid", received_at: time,
      processed_at: (time if processed))
  end

  test "deletes processed events older than the retention and keeps recent and unprocessed ones" do
    old = event_at(91.days.ago)
    recent = event_at(89.days.ago)
    stuck = event_at(120.days.ago, processed: false)

    PruneStripeEventsJob.perform_now

    assert_not StripeEvent.exists?(old.id)
    assert StripeEvent.exists?(recent.id)
    assert StripeEvent.exists?(stuck.id)
  end

  test "retention comes from the configuration, 90 days by default" do
    assert_equal 90.days, Rails.configuration.x.billing.event_retention
  end

  test "is scheduled daily with sidekiq-cron" do
    entry = YAML.load_file(Rails.root.join("config/schedule.yml")).fetch("prune_stripe_events")

    assert_equal PruneStripeEventsJob, entry["class"].constantize
    assert_match(/\A\d+ \d+ \* \* \*\z/, entry["cron"])
  end
end

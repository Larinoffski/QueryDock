require "test_helper"

class PruneStaleSessionsJobTest < ActiveJob::TestCase
  test "deletes sessions idle for more than 30 days and keeps the rest" do
    stale = users(:alice).sessions.create!.tap { |s| s.update_columns(updated_at: 31.days.ago) }
    fresh = users(:alice).sessions.create!.tap { |s| s.update_columns(updated_at: 29.days.ago) }

    PruneStaleSessionsJob.perform_now

    assert_not Session.exists?(stale.id)
    assert Session.exists?(fresh.id)
  end

  test "is scheduled daily with sidekiq-cron" do
    entry = YAML.load_file(Rails.root.join("config/schedule.yml")).fetch("prune_stale_sessions")

    assert_equal PruneStaleSessionsJob, entry["class"].constantize
    assert_match(/\A\d+ \d+ \* \* \*\z/, entry["cron"])
  end
end

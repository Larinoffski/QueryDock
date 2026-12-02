require "test_helper"

class PruneSearchesJobTest < ActiveJob::TestCase
  def search_at(time)
    organizations(:acme).searches.create!(status: "success", http_status: 200, duration_ms: 1, created_at: time)
  end

  test "deletes searches older than the retention and keeps the rest" do
    old = search_at(31.days.ago)
    recent = search_at(29.days.ago)

    PruneSearchesJob.perform_now

    assert_not Search.exists?(old.id)
    assert Search.exists?(recent.id)
  end

  test "retention comes from the configuration, 30 days by default" do
    assert_equal 30.days, Rails.configuration.x.api.search_log_retention
    old = search_at(8.days.ago)

    with_retention(7.days) { PruneSearchesJob.perform_now }

    assert_not Search.exists?(old.id)
  end

  test "is scheduled daily with sidekiq-cron" do
    entry = YAML.load_file(Rails.root.join("config/schedule.yml")).fetch("prune_searches")

    assert_equal PruneSearchesJob, entry["class"].constantize
    assert_match(/\A\d+ \d+ \* \* \*\z/, entry["cron"])
  end

  private
    def with_retention(value)
      original = Rails.configuration.x.api.search_log_retention
      Rails.configuration.x.api.search_log_retention = value
      yield
    ensure
      Rails.configuration.x.api.search_log_retention = original
    end
end

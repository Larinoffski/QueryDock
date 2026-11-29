require "test_helper"

class DashboardRefreshJobTest < ActiveJob::TestCase
  include Turbo::Streams::StreamName
  include ActionCable::TestHelper

  def log_search(organization, status: "success")
    organization.searches.create!(engine: "bing", q: "tea", status:, http_status: 200, duration_ms: 5)
  end

  test "a served search schedules one throttled refresh for its organization" do
    assert_enqueued_jobs 1, only: DashboardRefreshJob do
      3.times { log_search(organizations(:acme)) }
    end
  end

  test "each organization has its own throttle" do
    assert_enqueued_jobs 2, only: DashboardRefreshJob do
      log_search(organizations(:acme))
      log_search(organizations(:globex))
    end
  end

  test "searches that were not served do not refresh the dashboard" do
    assert_no_enqueued_jobs only: DashboardRefreshJob do
      log_search(organizations(:acme), status: "invalid_parameter")
    end
  end

  test "a Redis failure does not break the search" do
    broken = Object.new.tap { |redis| redis.define_singleton_method(:call) { |*| raise RedisClient::CannotConnectError, "down" } }

    with_class_method(Usage, :redis, -> { broken }) do
      assert_difference -> { Search.count } do
        log_search(organizations(:acme))
      end
    end
  end

  test "a second throttled enqueue within the window enqueues nothing" do
    assert_enqueued_jobs 1, only: DashboardRefreshJob do
      DashboardRefreshJob.enqueue_throttled(organizations(:acme).id)
      DashboardRefreshJob.enqueue_throttled(organizations(:acme).id)
    end
  end

  test "the job frees the window first, so the next search schedules the next refresh" do
    acme = organizations(:acme)
    DashboardRefreshJob.enqueue_throttled(acme.id)

    DashboardRefreshJob.perform_now(acme.id)

    assert_equal 0, Usage.redis.call("EXISTS", DashboardRefreshJob.lock_key(acme.id))
    assert_enqueued_jobs 1, only: DashboardRefreshJob do
      DashboardRefreshJob.enqueue_throttled(acme.id)
    end
  end

  test "a failed enqueue frees the window" do
    acme = organizations(:acme)

    with_class_method(DashboardRefreshJob, :set, ->(*) { raise "queue down" }) do
      DashboardRefreshJob.enqueue_throttled(acme.id)
    end

    assert_equal 0, Usage.redis.call("EXISTS", DashboardRefreshJob.lock_key(acme.id))
  end

  test "broadcasts the dashboard of the organization per locale and role, nowhere else" do
    acme = organizations(:acme)
    streams = %w[en es].product(%w[admin member]).map { |locale, role| OrganizationStreamChannel.stream_name(acme, :dashboard, locale, role) }

    streams.each { |stream| assert_broadcasts(stream, 0) }
    DashboardRefreshJob.perform_now(acme.id)

    streams.each { |stream| assert_broadcasts(stream, 1) }
    assert_broadcasts OrganizationStreamChannel.stream_name(organizations(:globex), :dashboard, "en", "admin"), 0
  end

  test "each stream is rendered in its language and for its role" do
    acme = organizations(:acme)
    acme.update!(plan: "free")
    Usage.redis.call("SET", Usage.organization_key(acme, Time.now.utc), 100)
    DashboardRefreshJob.perform_now(acme.id)
    stream = ->(locale, role) { broadcasts(OrganizationStreamChannel.stream_name(acme, :dashboard, locale, role)).last }

    assert_match "Búsquedas este mes", stream.call("es", "admin")
    assert_match "Searches this month", stream.call("en", "member")
    assert_match "dashboard_live", stream.call("en", "member")
    assert_match "/billing", stream.call("en", "admin")
    assert_no_match "/billing", stream.call("en", "member")
  end

  test "a vanished organization is ignored" do
    assert_nothing_raised { DashboardRefreshJob.perform_now(0) }
  end

  test "the stats are queried once per run, not once per locale and role" do
    acme = organizations(:acme)
    log_search(acme)
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?('FROM "searches"') }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { DashboardRefreshJob.perform_now(acme.id) }

    # today's count, the chart's past days and the latest searches
    assert_equal 3, queries.size
  end

  test "the chart's past days are cached for a minute, today stays live" do
    acme = organizations(:acme)
    log_search(acme)
    acme.daily_search_counts
    log_search(acme)

    counts = acme.daily_search_counts

    assert_equal 2, counts.last.last
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?("GROUP BY") }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { acme.daily_search_counts }

    assert_empty queries
  end
end

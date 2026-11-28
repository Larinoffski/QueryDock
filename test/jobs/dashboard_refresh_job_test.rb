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

  test "broadcasts the dashboard of the organization in every locale and nowhere else" do
    log_search(organizations(:acme))
    acme = organizations(:acme)

    assert_broadcasts "#{acme.to_gid_param}:dashboard:en", 1 do
      assert_broadcasts "#{acme.to_gid_param}:dashboard:es", 1 do
        assert_broadcasts "#{organizations(:globex).to_gid_param}:dashboard:en", 0 do
          DashboardRefreshJob.perform_now(acme.id)
        end
      end
    end
  end

  test "the Spanish stream is rendered in Spanish and carries the current counters" do
    log_search(organizations(:acme))
    acme = organizations(:acme)
    DashboardRefreshJob.perform_now(acme.id)

    es = broadcasts("#{acme.to_gid_param}:dashboard:es").last
    en = broadcasts("#{acme.to_gid_param}:dashboard:en").last

    assert_match "Búsquedas este mes", es
    assert_match "Searches this month", en
    assert_match "dashboard_live", en
  end

  test "a vanished organization is ignored" do
    assert_nothing_raised { DashboardRefreshJob.perform_now(0) }
  end
end

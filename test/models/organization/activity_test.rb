require "test_helper"

class Organization::ActivityTest < ActiveSupport::TestCase
  def log_search(organization, at: Time.current)
    organization.searches.create!(engine: "bing", q: "tea", status: "success", http_status: 200, duration_ms: 5, created_at: at)
  end

  test "a search created today shows at once, even with the past days cached" do
    acme = organizations(:acme)
    acme.daily_search_counts

    log_search(acme)

    assert_equal 1, acme.daily_search_counts.last.last
    assert_equal 1, acme.dashboard_stats.days.last.last
  end

  test "the chart cache is per organization" do
    acme = organizations(:acme)
    globex = organizations(:globex)
    log_search(acme, at: 2.days.ago)

    assert_equal 1, acme.daily_search_counts.sum(&:last)
    assert_equal 0, globex.daily_search_counts.sum(&:last)
    assert_equal 1, acme.daily_search_counts.sum(&:last)
  end

  test "stats and chart use the one day they are given, so a midnight cannot split them" do
    acme = organizations(:acme)
    day = Date.new(2026, 3, 10)
    log_search(acme, at: day.to_time(:utc).change(hour: 12))

    assert_equal 1, acme.searches_today(today: day)
    assert_equal 0, acme.searches_today(today: day + 1)
    assert_equal [ day, 1 ], acme.daily_search_counts(today: day).last
  end

  test "dashboard stats take the date once" do
    travel_to Time.utc(2026, 3, 10, 23, 59, 59) do
      acme = organizations(:acme)
      log_search(acme)

      stats = acme.dashboard_stats

      assert_equal 1, stats.today
      assert_equal [ Date.new(2026, 3, 10), 1 ], stats.days.last
    end
  end
end

require "test_helper"

class DashboardsControllerTest < ActionDispatch::IntegrationTest
  def log_search(organization, **attributes)
    organization.searches.create!({ engine: "google", q: "coffee beans", status: "success", http_status: 200, duration_ms: 12 }.merge(attributes))
  end

  test "requires sign in" do
    get dashboard_path

    assert_redirected_to new_session_path
  end

  test "the home page sends signed-in users to the dashboard" do
    sign_in_as users(:alice)

    get root_path

    assert_redirected_to dashboard_path
  end

  test "shows usage against the limit, today, the plan and the latest searches" do
    sign_in_as users(:alice)
    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 42)
    log_search(organizations(:acme), q: "a" * 100)
    log_search(organizations(:acme), status: "invalid_parameter", http_status: 400)
    log_search(organizations(:globex), q: "other tenant")

    get dashboard_path

    assert_response :success
    assert_select "#usage-count", /42\s+of 100 this month/
    assert_select "[role=progressbar][aria-valuenow=42]"
    assert_select "#dashboard-plan", "Free"
    assert_select "#searches-today", "1"
    assert_select "#recent_searches tr", 2
    assert_select "#recent_searches", text: /#{"a" * 39}…/
    assert_select "#recent_searches", text: /other tenant/, count: 0
  end

  test "chart has one bar per day for 14 days" do
    sign_in_as users(:alice)
    log_search(organizations(:acme))
    log_search(organizations(:acme), created_at: 3.days.ago)
    log_search(organizations(:acme), created_at: 30.days.ago)

    get dashboard_path

    assert_select "svg[role=img] rect", 14
    assert_equal [ 1, 1 ], organizations(:acme).daily_search_counts.map(&:last).select(&:positive?)
  end

  test "pro plan over the included amount shows the overage" do
    sign_in_as users(:alice)
    organizations(:acme).update!(plan: "pro", subscription_status: "active")
    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 5_100)

    get dashboard_path

    assert_select "#dashboard-plan", "Pro"
    assert_select "#dashboard_live", /100 searches over the included amount/
  end

  test "is rendered in Spanish" do
    sign_in_as users(:alice)

    get dashboard_path(locale: "es")

    assert_select "h1", "Panel"
    assert_select "#dashboard_live", /Búsquedas este mes/
  end

  test "subscribes to a stream signed for the current organization and locale" do
    sign_in_as users(:alice)

    get dashboard_path

    name = css_select("turbo-cable-stream-source").first["signed-stream-name"]

    assert_equal Turbo::StreamsChannel.signed_stream_name([ organizations(:acme), :dashboard, :en ]), name
    assert_not_equal name, Turbo::StreamsChannel.signed_stream_name([ organizations(:globex), :dashboard, :en ])
  end
end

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
    assert_select "#usage-count", /42\s+of 250 this month/
    assert_select "[role=progressbar][aria-valuenow=17]"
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
    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 10_100)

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

  test "subscribes to an expiring stream signed for the organization, locale and role" do
    sign_in_as users(:alice)

    get dashboard_path
    source = css_select("turbo-cable-stream-source").first
    payload = Turbo.signed_stream_verifier.verified(source["signed-stream-name"], purpose: :organization_stream)

    assert_equal "OrganizationStreamChannel", source["channel"]
    assert_equal [ organizations(:acme).id, "organization:#{organizations(:acme).id}:dashboard:en:admin", "admin" ], payload.values_at("organization_id", "stream", "role")
  end

  test "a member gets the member stream and no upgrade link at the limit" do
    sign_in_as users(:carol)
    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 250)

    get dashboard_path
    payload = Turbo.signed_stream_verifier.verified(css_select("turbo-cable-stream-source").first["signed-stream-name"], purpose: :organization_stream)

    assert_equal "member", payload["role"]
    assert_select "#dashboard_live", /limit of your plan is reached/
    assert_select "#dashboard_live a[href=?]", billing_path, count: 0
  end

  test "an owner sees the upgrade link at the limit" do
    sign_in_as users(:alice)
    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 250)

    get dashboard_path

    assert_select "#dashboard_live a[href=?]", billing_path
  end

  test "toasts wait in templates and the live region is empty at load" do
    sign_in_as users(:alice)
    post api_keys_path, params: { api_key: { name: "CI" } }
    follow_redirect!

    assert_select "[data-toasts-target=region]:empty"
    assert_select "template[data-toasts-target=template] #notice[role=status]", "API key created."
  end
end

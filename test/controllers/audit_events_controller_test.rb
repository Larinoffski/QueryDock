require "test_helper"

class AuditEventsControllerTest < ActionDispatch::IntegrationTest
  def event(action, at: Time.current, actor: users(:alice), organization: organizations(:acme), metadata: {})
    AuditEvent.insert!({ organization_id: organization.id, actor_id: actor&.id, action:, metadata:, ip: "203.0.113.7", created_at: at })
  end

  test "requires sign in" do
    get audit_events_path

    assert_redirected_to new_session_path
  end

  test "members are forbidden, admins and owners are allowed" do
    sign_in_as users(:carol)
    get audit_events_path

    assert_response :forbidden

    sign_in_as users(:bob)
    get audit_events_path

    assert_response :success
  end

  test "lists the events of the organization only, with translated actions" do
    sign_in_as users(:alice)
    event("api_key.created", metadata: { name: "Prod", prefix: "sk_x" })
    event("membership.role_changed", metadata: { from: "member", to: "admin" })
    event("api_key.created", organization: organizations(:globex), actor: users(:dave))

    get audit_events_path

    assert_select "tbody tr", 2
    assert_select "td", "API key created"
    assert_select "td", /name: Prod, prefix: sk_x/
    assert_select "td", "203.0.113.7"
    assert_select "td", "Alice Owner"
  end

  test "an event without an actor is shown as system" do
    sign_in_as users(:alice)
    event("billing.invoice_paid", actor: nil)

    get audit_events_path

    assert_select "td", "System"
    assert_select "td", "Invoice paid"
  end

  test "filters by action, actor and dates" do
    sign_in_as users(:alice)
    event("api_key.created", at: 10.days.ago)
    event("api_key.revoked", at: 2.days.ago, actor: users(:bob))
    event("user.signed_in", at: 1.hour.ago, actor: users(:bob))

    get audit_events_path, params: { event_action: "api_key.revoked" }

    assert_select "tbody tr", 1

    get audit_events_path, params: { actor_id: users(:bob).id }

    assert_select "tbody tr", 2

    get audit_events_path, params: { from: 3.days.ago.to_date.iso8601 }

    assert_select "tbody tr", 2

    get audit_events_path, params: { to: 5.days.ago.to_date.iso8601 }

    assert_select "tbody tr", 1

    get audit_events_path, params: { from: "garbage", to: "also bad" }

    assert_select "tbody tr", 3
  end

  test "hash and array filters are ignored instead of failing" do
    sign_in_as users(:alice)
    event("user.signed_in")

    get "/audit-log?event_action[a]=1&actor_id[]=2&from[x]=y&to[]=z"

    assert_response :success
    assert_select "tbody tr", 1
  end

  test "the actor filter lists former members that appear in the events" do
    sign_in_as users(:alice)
    event("user.signed_in", actor: users(:dave))

    get audit_events_path

    assert_select "select[name=actor_id] option", text: "Dave Globex"
    assert_select "select[name=actor_id] option", text: "Carol Member"
  end

  test "paginates and keeps the filters in the page links" do
    sign_in_as users(:alice)
    30.times { |i| event("user.signed_in", at: i.minutes.ago) }

    get audit_events_path, params: { event_action: "user.signed_in" }

    assert_select "tbody tr", 25
    assert_select "nav[aria-label='Audit log pages'] a[href*='page=2'][href*='event_action']"

    get audit_events_path, params: { event_action: "user.signed_in", page: 2 }

    assert_select "tbody tr", 5
  end

  test "paginating does not count the whole log" do
    sign_in_as users(:alice)
    30.times { |i| event("user.signed_in", at: i.minutes.ago) }
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get audit_events_path }

    assert_response :success
    assert_empty queries.grep(/COUNT\(\*\).*audit_events|audit_events.*COUNT\(\*\)/)
    assert_select "nav[aria-label='Audit log pages'] a[href*='page=2']"
  end

  test "the page is a Turbo Frame that advances the history" do
    sign_in_as users(:alice)

    get audit_events_path

    assert_select "turbo-frame#audit_events[data-turbo-action=advance] form[method=get]"
  end

  test "avoids N+1 queries on actors" do
    sign_in_as users(:alice)
    5.times { event("user.signed_in", actor: users(:bob)) }
    event("user.signed_in", actor: users(:carol))

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?('FROM "users"') && payload[:name] != "SCHEMA" }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get audit_events_path }

    assert_operator queries.size, :<=, 4 # session, membership user, org users, actors
  end

  test "is rendered in Spanish" do
    sign_in_as users(:alice)
    event("api_key.created")

    get audit_events_path(locale: "es")

    assert_select "td", "Clave de API creada"
    assert_select "h1", "Registro de auditoría"
  end
end

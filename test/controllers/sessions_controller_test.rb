require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = users(:alice) }

  test "new" do
    get new_session_path

    assert_response :success
  end

  test "create with valid credentials" do
    post session_path, params: { email_address: @user.email_address, password: PASSWORD }

    assert_redirected_to dashboard_url
    assert cookies[:session_id]
  end

  test "create records a sign-in audit event for the current organization" do
    assert_difference -> { organizations(:acme).audit_events.where(action: "user.signed_in").count }, 1 do
      post session_path, params: { email_address: @user.email_address, password: PASSWORD }
    end
    event = AuditEvent.order(:id).last

    assert_equal @user, event.actor
    assert_not_nil event.ip
  end

  test "create with invalid credentials" do
    post session_path, params: { email_address: @user.email_address, password: "wrong" }

    assert_redirected_to new_session_path
    assert_nil cookies[:session_id]
  end

  test "destroy" do
    sign_in_as(@user)

    assert_difference -> { AuditEvent.where(action: "user.signed_out").count }, 1 do
      delete session_path
    end

    assert_redirected_to new_session_path
    assert_empty cookies[:session_id]
  end

  test "a failed sign-in is audited without the password" do
    assert_difference -> { AuditEvent.where(action: "user.sign_in_failed").count }, 1 do
      post session_path, params: { email_address: @user.email_address, password: "wrong-password" }
    end
    event = AuditEvent.order(:id).last

    assert_equal({ "email" => "alice@example.com" }, event.metadata)
    assert_equal organizations(:acme), event.organization
    assert_nil event.actor
  end

  test "a failed sign-in for an unknown email is audited without organization" do
    post session_path, params: { email_address: "nobody@example.com", password: "wrong-password" }

    event = AuditEvent.order(:id).last

    assert_equal "user.sign_in_failed", event.action
    assert_nil event.organization
  end

  test "the session cookie has a finite expiry" do
    post session_path, params: { email_address: @user.email_address, password: PASSWORD }

    assert_match(/expires=/i, Array(response.headers["Set-Cookie"]).join)
  end

  test "sessions idle for more than 30 days are rejected" do
    sign_in_as @user
    Session.last.update_columns(updated_at: 31.days.ago)

    get members_path

    assert_redirected_to new_session_path
  end

  test "activity is recorded at most once an hour" do
    sign_in_as @user
    record = Session.last
    record.update_columns(updated_at: 10.minutes.ago)
    get members_path

    assert_in_delta 10.minutes.ago, record.reload.updated_at, 5

    record.update_columns(updated_at: 2.hours.ago)
    get members_path

    assert_in_delta Time.current, record.reload.updated_at, 5
  end

  test "more than 10 attempts for one email are throttled even from different addresses" do
    10.times do |i|
      post session_path, params: { email_address: @user.email_address, password: "wrong-password" }, headers: { "REMOTE_ADDR" => "10.0.0.#{i + 1}" }
    end
    post session_path, params: { email_address: @user.email_address, password: PASSWORD }, headers: { "REMOTE_ADDR" => "10.0.1.1" }

    assert_redirected_to new_session_path
    follow_redirect!

    assert_select "#alert", /Too many attempts/
    assert_nil cookies[:session_id].presence
  end

  test "more than 10 attempts from one address are throttled" do
    10.times { |i| post session_path, params: { email_address: "user#{i}@example.com", password: "x" } }
    post session_path, params: { email_address: @user.email_address, password: PASSWORD }

    assert_select "#alert", count: 0
    follow_redirect!

    assert_select "#alert", /Too many attempts/
  end
end

require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = users(:alice) }

  test "new" do
    get new_session_path

    assert_response :success
  end

  test "create with valid credentials" do
    post session_path, params: { email_address: @user.email_address, password: PASSWORD }

    assert_redirected_to members_url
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
end

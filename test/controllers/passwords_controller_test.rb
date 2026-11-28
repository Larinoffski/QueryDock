require "test_helper"

class PasswordsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = users(:alice) }

  test "new" do
    get new_password_path

    assert_response :success
  end

  test "create" do
    post passwords_path, params: { email_address: @user.email_address }

    assert_enqueued_email_with PasswordsMailer, :reset, args: [ @user ]
    assert_redirected_to new_session_path

    follow_redirect!

    assert_notice "reset instructions sent"
  end

  test "create for an unknown user redirects but sends no mail" do
    post passwords_path, params: { email_address: "missing-user@example.com" }

    assert_enqueued_emails 0
    assert_redirected_to new_session_path

    follow_redirect!

    assert_notice "reset instructions sent"
  end

  test "edit" do
    get edit_password_path(@user.password_reset_token)

    assert_response :success
  end

  test "edit with invalid password reset token" do
    get edit_password_path("invalid token")

    assert_redirected_to new_password_path

    follow_redirect!

    assert_notice "reset link is invalid"
  end

  test "update" do
    assert_changes -> { @user.reload.password_digest } do
      put password_path(@user.password_reset_token), params: { password: "new-password", password_confirmation: "new-password" }

      assert_redirected_to new_session_path
    end

    follow_redirect!

    assert_notice "Password has been reset"
  end

  test "update with non matching passwords" do
    token = @user.password_reset_token
    assert_no_changes -> { @user.reload.password_digest } do
      put password_path(token), params: { password: "no-match-1", password_confirmation: "match-2" }

      assert_redirected_to edit_password_path(token)
    end

    follow_redirect!

    assert_notice "Passwords did not match"
  end

  test "a valid token for a deleted user redirects instead of failing" do
    token = users(:carol).password_reset_token
    users(:carol).destroy!

    get edit_password_path(token)

    assert_redirected_to new_password_path
  end

  test "requesting and completing a reset are audited" do
    assert_difference -> { organizations(:acme).audit_events.where(action: "user.password_reset_requested").count }, 1 do
      post passwords_path, params: { email_address: @user.email_address }
    end

    assert_difference -> { organizations(:acme).audit_events.where(action: "user.password_reset_completed").count }, 1 do
      put password_path(@user.password_reset_token), params: { password: "new-password-1", password_confirmation: "new-password-1" }
    end
  end

  test "reset requests are throttled per email" do
    10.times { |i| post passwords_path, params: { email_address: @user.email_address }, headers: { "REMOTE_ADDR" => "10.0.0.#{i + 1}" } }
    post passwords_path, params: { email_address: @user.email_address }, headers: { "REMOTE_ADDR" => "10.0.1.1" }

    follow_redirect!

    assert_select "#alert", /Too many attempts/
  end

  private
    def assert_notice(text)
      assert_select "div", /#{text}/
    end
end

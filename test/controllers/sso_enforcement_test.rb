require "test_helper"

# Enforce SSO (ADR 0036): passwords are refused for the verified domain, except for organization owners.
class SsoEnforcementTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:acme)
    @connection = sso_connections(:acme)
    @member = User.create!(name: "Anna", email_address: "anna@acme.test", password: "password1234")
    @organization.memberships.create!(user: @member, role: :member)
    @owner = User.create!(name: "Olga", email_address: "olga@acme.test", password: "password1234")
    @organization.memberships.create!(user: @owner, role: :owner)
  end

  test "passwords work while SSO is not enforced" do
    post session_path, params: { email_address: @member.email_address, password: "password1234" }

    assert_redirected_to dashboard_url
  end

  test "an enforced domain refuses the password of a member" do
    @connection.update!(enforce_sso: true)

    assert_difference -> { @organization.audit_events.where(action: "sso.password_sign_in_refused").count }, 1 do
      post session_path, params: { email_address: @member.email_address, password: "password1234" }
    end

    assert_redirected_to new_sso_path(email_address: "anna@acme.test")
    assert_nil cookies[:session_id]
    assert_equal I18n.t("sessions.create.sso_required"), flash[:alert]
  end

  test "an enforced domain refuses addresses with no account too, without revealing anything about the person" do
    @connection.update!(enforce_sso: true)
    post session_path, params: { email_address: "ghost@acme.test", password: "whatever12345" }

    assert_redirected_to new_sso_path(email_address: "ghost@acme.test")
  end

  test "organization owners keep the password (break-glass)" do
    @connection.update!(enforce_sso: true)
    post session_path, params: { email_address: @owner.email_address, password: "password1234" }

    assert_redirected_to dashboard_url
    assert cookies[:session_id]
  end

  test "an owner of another organization is not exempt" do
    @connection.update!(enforce_sso: true)
    globex_owner = User.create!(name: "Greg", email_address: "greg@acme.test", password: "password1234")
    organizations(:globex).memberships.create!(user: globex_owner, role: :owner)
    post session_path, params: { email_address: globex_owner.email_address, password: "password1234" }

    assert_redirected_to new_sso_path(email_address: "greg@acme.test")
  end

  test "addresses outside the domain are not affected" do
    @connection.update!(enforce_sso: true)
    post session_path, params: { email_address: users(:alice).email_address, password: "password1234" }

    assert_redirected_to dashboard_url
  end

  test "an unverified domain is not enforced" do
    @connection.update_columns(enforce_sso: true, verified_at: nil)
    post session_path, params: { email_address: @member.email_address, password: "password1234" }

    assert_redirected_to dashboard_url
  end

  test "password reset is refused for members and allowed for owners" do
    @connection.update!(enforce_sso: true)

    assert_no_enqueued_jobs do
      post passwords_path, params: { email_address: @member.email_address }
    end

    assert_redirected_to new_sso_path(email_address: "anna@acme.test")

    assert_enqueued_jobs 1 do
      post passwords_path, params: { email_address: @owner.email_address }
    end
  end

  test "a reset token issued before enforcement cannot set a password afterwards" do
    token = @member.password_reset_token
    @connection.update!(enforce_sso: true)
    patch password_path(token), params: { password: "brand-new-pass-1", password_confirmation: "brand-new-pass-1" }

    assert_redirected_to new_sso_path(email_address: "anna@acme.test")
    assert @member.reload.authenticate("password1234")
  end
end

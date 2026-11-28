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

  test "password reset looks the same for every address and sends nothing for enforced members" do
    @connection.update!(enforce_sso: true)

    assert_no_enqueued_jobs do
      post passwords_path, params: { email_address: @member.email_address }
    end

    assert_redirected_to new_session_path
    enforced = [ flash[:notice], response.location ]

    assert_no_enqueued_jobs do
      post passwords_path, params: { email_address: "ghost@nowhere.test" }
    end

    assert_equal enforced, [ flash[:notice], response.location ]

    assert_enqueued_jobs 1 do
      post passwords_path, params: { email_address: @owner.email_address }
    end

    assert_equal enforced, [ flash[:notice], response.location ]
  end

  test "sign-up with a password is refused in an enforced domain" do
    @connection.update!(enforce_sso: true)

    assert_no_difference -> { User.count } do
      post registration_path, params: { user: { name: "New", email_address: "new@acme.test", password: "password1234", password_confirmation: "password1234" }, organization_name: "NewCo" }
    end

    assert_redirected_to new_sso_path(email_address: "new@acme.test")
    assert_equal I18n.t("sso.password_refused"), flash[:alert]
  end

  test "sign-up works while SSO is not enforced and for other domains" do
    post registration_path, params: { user: { name: "New", email_address: "new@acme.test", password: "password1234", password_confirmation: "password1234" }, organization_name: "NewCo" }

    assert_response :redirect
    assert User.exists?(email_address: "new@acme.test")
  end

  test "accepting an invitation with a new password account is refused in an enforced domain" do
    @connection.update!(enforce_sso: true)
    invitation = @organization.invitations.create!(email: "invitee@acme.test", invited_by: users(:alice))

    assert_no_difference -> { User.count } do
      post registration_path, params: { invitation_token: invitation.token, user: { name: "Invitee", email_address: "other@example.com", password: "password1234", password_confirmation: "password1234" } }
    end

    assert_redirected_to new_sso_path(email_address: "invitee@acme.test")
  end

  test "enabling enforcement signs out the domain's non-owner members at once" do
    member_session = @member.sessions.create!
    owner_session = @owner.sessions.create!
    @connection.update!(enforce_sso: true)

    assert_not Session.exists?(member_session.id)
    assert Session.exists?(owner_session.id)
  end

  test "a reset token issued before enforcement cannot set a password afterwards" do
    token = @member.password_reset_token
    @connection.update!(enforce_sso: true)
    patch password_path(token), params: { password: "brand-new-pass-1", password_confirmation: "brand-new-pass-1" }

    assert_redirected_to new_sso_path(email_address: "anna@acme.test")
    assert @member.reload.authenticate("password1234")
  end
end

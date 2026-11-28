require "test_helper"

class RegistrationsControllerTest < ActionDispatch::IntegrationTest
  PARAMS = { user: { name: "Eve", email_address: "eve@example.com", password: "password1234", password_confirmation: "password1234" }, organization_name: "Eve Inc" }.freeze

  test "new" do
    get new_registration_path

    assert_response :success
    assert_select "input[name=organization_name]"
  end

  test "create makes the user, organization and owner membership, signs in and audits" do
    assert_difference [ "User.count", "Organization.count", "Membership.count" ], 1 do
      post registration_path, params: PARAMS
    end

    user = User.find_by!(email_address: "eve@example.com")

    assert_redirected_to dashboard_url
    assert cookies[:session_id]
    assert_predicate user.memberships.sole, :owner?
    assert_equal %w[organization.created user.signed_up], user.memberships.sole.organization.audit_events.order(:action).pluck(:action)
  end

  test "create with invalid data renders errors and creates nothing" do
    assert_no_difference [ "User.count", "Organization.count" ] do
      post registration_path, params: PARAMS.deep_merge(user: { password_confirmation: "different" })
    end

    assert_response :unprocessable_entity
    assert_select "[role=alert]"
  end

  test "create without organization name creates nothing" do
    assert_no_difference [ "User.count", "Organization.count" ] do
      post registration_path, params: PARAMS.merge(organization_name: "")
    end

    assert_response :unprocessable_entity
  end

  test "signed-in users are sent to the dashboard" do
    sign_in_as users(:alice)

    get new_registration_path

    assert_redirected_to dashboard_path
  end

  test "sign up with an invitation token joins the invited organization" do
    invitation = organizations(:acme).invitations.create!(email: "eve@example.com", invited_by: users(:alice))

    get invitation_acceptance_path(invitation.token)
    get new_registration_path(invitation_token: invitation.token)

    assert_select "input[name=invitation_token]"
    assert_select "input[name=organization_name]", count: 0

    assert_no_difference "Organization.count" do
      post registration_path, params: PARAMS.merge(invitation_token: invitation.token)
    end

    assert_redirected_to dashboard_url

    assert_equal [ organizations(:acme) ], User.find_by!(email_address: "eve@example.com").organizations.to_a
    assert_includes organizations(:acme).audit_events.pluck(:action), "invitation.accepted"
  end

  test "with an invitation the email is forced to the invited one" do
    invitation = organizations(:acme).invitations.create!(email: "eve@example.com", invited_by: users(:alice))

    get new_registration_path(invitation_token: invitation.token)

    assert_select "input[name='user[email_address]'][readonly]"

    post registration_path, params: PARAMS.deep_merge(invitation_token: invitation.token, user: { email_address: "other@example.com" })

    assert_nil User.find_by(email_address: "other@example.com")
    assert_equal [ organizations(:acme) ], User.find_by!(email_address: "eve@example.com").organizations.to_a
  end

  test "passwords shorter than 12 characters are rejected" do
    assert_no_difference "User.count" do
      post registration_path, params: PARAMS.deep_merge(user: { password: "short-pass1", password_confirmation: "short-pass1" })
    end
    assert_response :unprocessable_entity
    assert_select "input[name='user[password]'][minlength='12']"
  end
end

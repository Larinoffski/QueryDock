require "test_helper"

class InvitationAcceptancesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @invitation = organizations(:acme).invitations.create!(email: "dave@example.com", invited_by: users(:alice), role: :admin)
    @token = @invitation.token
  end

  test "a deactivated member is refused and never reactivated by an invitation" do
    membership = organizations(:acme).all_memberships.create!(user: users(:dave), role: :member, deactivated_at: Time.current)
    sign_in_as users(:dave)
    post invitation_acceptance_path(@token)

    assert_response :forbidden
    assert_predicate membership.reload, :deactivated?
    assert_nil @invitation.reload.accepted_at
  end

  test "an invalid token is a 404" do
    get invitation_acceptance_path("nope")

    assert_response :not_found

    post invitation_acceptance_path("nope")

    assert_response :not_found
  end

  test "an anonymous visitor is offered sign up and sign in" do
    get invitation_acceptance_path(@token)

    assert_response :success
    assert_select "a[href='#{new_registration_path(invitation_token: @token)}']"
    assert_select "a[href='#{new_session_path}']"
  end

  test "signing in from the invitation page returns to it" do
    get invitation_acceptance_path(@token)
    post session_path, params: { email_address: "dave@example.com", password: PASSWORD }

    assert_redirected_to invitation_acceptance_url(@token)
  end

  test "a signed-in user accepts and joins with the invited role" do
    sign_in_as users(:dave)

    get invitation_acceptance_path(@token)

    assert_select "form[action='#{invitation_acceptance_path(@token)}']"

    assert_difference "Membership.count", 1 do
      post invitation_acceptance_path(@token)
    end

    assert_redirected_to members_path
    assert_predicate organizations(:acme).memberships.find_by!(user: users(:dave)), :admin?
    assert_equal "invitation.accepted", AuditEvent.order(:id).last.action
    follow_redirect!

    assert_select "h1", /Acme/
  end

  test "an accepted invitation cannot be reused" do
    sign_in_as users(:dave)
    post invitation_acceptance_path(@token)

    get invitation_acceptance_path(@token)

    assert_response :not_found
  end

  test "posting while signed out sends the visitor back to the invitation page" do
    post invitation_acceptance_path(@token)

    assert_redirected_to invitation_acceptance_path(@token)
  end

  test "a signed-in user with another email is refused" do
    sign_in_as users(:carol)

    get invitation_acceptance_path(@token)

    assert_response :forbidden

    assert_no_difference "Membership.count" do
      post invitation_acceptance_path(@token)
    end
    assert_response :forbidden
    assert_nil @invitation.reload.accepted_at
  end
end

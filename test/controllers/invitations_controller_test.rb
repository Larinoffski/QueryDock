require "test_helper"

class InvitationsControllerTest < ActionDispatch::IntegrationTest
  test "an admin creates an invitation and sees its link" do
    sign_in_as users(:bob)

    assert_difference "organizations(:acme).invitations.count", 1 do
      post invitations_path, params: { invitation: { email: "new@example.com", role: "admin" } }
    end
    assert_redirected_to members_path

    invitation = organizations(:acme).invitations.find_by!(email: "new@example.com")

    assert_predicate invitation, :admin?
    assert_equal users(:bob), invitation.invited_by
    assert_equal "invitation.created", AuditEvent.order(:id).last.action

    follow_redirect!
    link = css_select("code").first.text

    assert_equal invitation, Invitation.find_by_token(link.split("/").last)
    assert_no_enqueued_emails
  end

  test "owner is not an invitable role" do
    sign_in_as users(:alice)

    assert_no_difference "Invitation.count" do
      post invitations_path, params: { invitation: { email: "new@example.com", role: "owner" } }
    end
    assert_response :unprocessable_entity
  end

  test "an invalid email renders the members page with errors" do
    sign_in_as users(:bob)

    post invitations_path, params: { invitation: { email: "nope", role: "member" } }

    assert_response :unprocessable_entity
    assert_select "[role=alert]"
  end

  test "members cannot invite" do
    sign_in_as users(:carol)

    assert_no_difference "Invitation.count" do
      post invitations_path, params: { invitation: { email: "new@example.com", role: "member" } }
    end
    assert_response :forbidden
  end

  test "an admin revokes a pending invitation" do
    sign_in_as users(:bob)
    invitation = organizations(:acme).invitations.create!(email: "new@example.com", invited_by: users(:bob))

    assert_difference "Invitation.count", -1 do
      delete invitation_path(invitation)
    end
    assert_redirected_to members_path
  end

  test "an invitation of organization B is a 404 for organization A" do
    foreign = organizations(:globex).invitations.create!(email: "new@example.com", invited_by: users(:dave))
    sign_in_as users(:alice)

    assert_no_difference "Invitation.count" do
      delete invitation_path(foreign)
    end
    assert_response :not_found
  end
end

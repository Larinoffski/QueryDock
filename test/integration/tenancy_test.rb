require "test_helper"

# Every tenant-owned record is reached through Current.organization, so another organization's
# records are invisible: 404, never 403 and never a leak.
class TenancyTest < ActionDispatch::IntegrationTest
  test "a member of org A gets 404 on org B's resources, whatever their role in A" do
    foreign_membership = memberships(:dave_globex)
    foreign_invitation = organizations(:globex).invitations.create!(email: "x@example.com", invited_by: users(:dave))

    [ users(:alice), users(:bob), users(:carol) ].each do |user|
      sign_in_as user

      patch member_path(foreign_membership), params: { membership: { role: "member" } }

      assert_response :not_found, "#{user.name} updating a foreign membership"
      delete member_path(foreign_membership)

      assert_response :not_found, "#{user.name} deleting a foreign membership"
      delete invitation_path(foreign_invitation)

      assert_response :not_found, "#{user.name} revoking a foreign invitation"
      patch current_organization_path, params: { organization_id: organizations(:globex).id }

      assert_response :not_found, "#{user.name} switching to a foreign organization"
    end

    assert_predicate foreign_membership.reload, :owner?
    assert Invitation.exists?(foreign_invitation.id)
  end

  test "the members page never shows another organization's members or invitations" do
    organizations(:globex).invitations.create!(email: "secret@example.com", invited_by: users(:dave))
    sign_in_as users(:alice)

    get members_path

    assert_no_match(/dave@example\.com|secret@example\.com/, response.body)
  end

  test "a forged session organization id is ignored" do
    sign_in_as users(:alice)
    patch current_organization_path, params: { organization_id: organizations(:acme).id }

    get members_path

    assert_select "h1", /Acme/
  end
end

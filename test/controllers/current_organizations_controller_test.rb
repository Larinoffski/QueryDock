require "test_helper"

class CurrentOrganizationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    organizations(:globex).memberships.create!(user: users(:alice), role: :member)
    sign_in_as users(:alice)
  end

  test "switches the current organization and keeps it across requests" do
    get members_path

    assert_select "h1", /Acme/

    patch current_organization_path, params: { organization_id: organizations(:globex).id }

    assert_redirected_to dashboard_path

    get members_path

    assert_select "h1", /Globex/
    assert_select "select[name=organization_id] option[selected]", text: "Globex"
  end

  test "an organization where the membership is deactivated is a 404 and leaves the switcher" do
    organizations(:globex).all_memberships.find_by!(user: users(:alice)).update!(deactivated_at: Time.current)
    patch current_organization_path, params: { organization_id: organizations(:globex).id }

    assert_response :not_found

    get members_path

    assert_select "select[name=organization_id] option", text: "Globex", count: 0
  end

  test "an organization the user does not belong to is a 404" do
    patch current_organization_path, params: { organization_id: Organization.create!(name: "Other").id }

    assert_response :not_found
  end

  test "after leaving the current organization the next membership is used" do
    patch current_organization_path, params: { organization_id: organizations(:globex).id }
    organizations(:globex).memberships.find_by!(user: users(:alice)).destroy!

    get members_path

    assert_select "h1", /Acme/
  end
end

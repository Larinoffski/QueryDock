require "test_helper"

class OrganizationsControllerTest < ActionDispatch::IntegrationTest
  test "create makes an organization owned by the user and switches to it" do
    sign_in_as users(:carol)

    assert_difference "Organization.count", 1 do
      post organizations_path, params: { organization: { name: "Carol Labs", country: "es" } }
    end

    organization = Organization.find_by!(name: "Carol Labs")

    assert_equal "ES", organization.country
    assert_predicate organization.memberships.sole, :owner?
    assert_redirected_to dashboard_path
    follow_redirect!

    assert_select "p", /Usage and activity of Carol Labs/
  end

  test "create with a blank name renders errors" do
    sign_in_as users(:carol)

    post organizations_path, params: { organization: { name: "" } }

    assert_response :unprocessable_entity
  end

  test "new" do
    sign_in_as users(:carol)
    get new_organization_path

    assert_response :success
  end

  test "admins update name and country and it is audited" do
    sign_in_as users(:bob)

    patch organization_path, params: { organization: { name: "Acme Corp", country: "ES" } }

    assert_redirected_to edit_organization_path
    assert_equal "Acme Corp", organizations(:acme).reload.name
    assert_equal "organization.updated", AuditEvent.order(:id).last.action
  end

  test "edit shows the form to admins" do
    sign_in_as users(:bob)
    get edit_organization_path

    assert_response :success
  end

  test "update with invalid data renders errors" do
    sign_in_as users(:bob)

    patch organization_path, params: { organization: { name: "Acme", country: "XYZ" } }

    assert_response :unprocessable_entity
  end

  test "members cannot edit the organization" do
    sign_in_as users(:carol)

    get edit_organization_path

    assert_response :forbidden

    patch organization_path, params: { organization: { name: "Hacked" } }

    assert_response :forbidden
    assert_equal "Acme", organizations(:acme).reload.name
  end
end

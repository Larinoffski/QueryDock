require "test_helper"

# Platform staff (users.admin) verify SSO domains across organizations (ADR 0036).
class Admin::SsoConnectionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @staff = users(:staff)
    @pending = organizations(:initech).create_sso_connection!(email_domain: "initech.test", idp_metadata_url: "https://idp.initech.test/metadata")
  end

  test "signed-out visitors are sent to sign in" do
    get admin_sso_connections_path

    assert_redirected_to new_session_path
  end

  test "organization owners and admins are not staff" do
    sign_in_as users(:alice)
    get admin_sso_connections_path

    assert_response :forbidden

    post verify_admin_sso_connection_path(@pending)

    assert_response :forbidden
    assert_not_predicate @pending.reload, :verified?
  end

  test "staff see the pending domains without being a member of any organization" do
    assert_empty @staff.memberships
    sign_in_as @staff
    get admin_sso_connections_path

    assert_response :success
    assert_select "tr##{dom_id(@pending)}"
    assert_select "td", text: /initech\.test/
    assert_select "tr##{dom_id(sso_connections(:acme))}", count: 0
  end

  test "staff verify a domain and it is audited with the organization" do
    sign_in_as @staff

    assert_difference -> { AuditEvent.where(action: "sso.domain_verified", organization: organizations(:initech)).count }, 1 do
      post verify_admin_sso_connection_path(@pending)
    end

    assert_redirected_to admin_sso_connections_path
    assert_predicate @pending.reload, :verified?
    assert_equal @staff, AuditEvent.last.actor
  end

  test "a domain already verified for another organization cannot be verified again" do
    squat = organizations(:initech).sso_connection
    squat.update!(email_domain: "acme.test")
    sign_in_as @staff
    get admin_sso_connections_path

    assert_select "tr##{dom_id(squat)}" do
      assert_select "button[disabled]"
    end

    post verify_admin_sso_connection_path(squat)

    assert_redirected_to admin_sso_connections_path
    assert_predicate flash[:alert], :present?
    assert_not_predicate squat.reload, :verified?
  end

  test "the page is translated" do
    sign_in_as @staff
    get admin_sso_connections_path(locale: "es")

    assert_select "h1", "Dominios SSO"
  end
end

require "test_helper"

class MembershipsControllerTest < ActionDispatch::IntegrationTest
  test "requires sign-in" do
    get members_path

    assert_redirected_to new_session_path
  end

  test "lists the members of the current organization only" do
    sign_in_as users(:carol)

    get members_path

    assert_response :success
    assert_select "tbody tr", count: 3
    assert_select "td", text: "dave@example.com", count: 0
    assert_select "select[name='membership[role]']", count: 0
    assert_select "form[action='#{invitations_path}']", count: 0
  end

  test "admins see role selects and the invitation form" do
    sign_in_as users(:bob)

    get members_path

    assert_select "form[action='#{invitations_path}']"
    # Bob can manage carol (member) and himself (admin) but not alice (owner).
    assert_select "select[name='membership[role]']", count: 2
    assert_select "option[value=owner]", count: 0
  end

  test "owners see role selects for everyone, including the owner option" do
    sign_in_as users(:alice)

    get members_path

    assert_select "select[name='membership[role]']", count: 3
    assert_select "option[value=owner]"
  end

  test "an admin changes a member's role and it is audited" do
    sign_in_as users(:bob)

    patch member_path(memberships(:carol_acme)), params: { membership: { role: "admin" } }

    assert_redirected_to members_path
    assert_predicate memberships(:carol_acme).reload, :admin?
    event = AuditEvent.order(:id).last

    assert_equal "membership.role_changed", event.action
    assert_equal({ "email" => "carol@example.com", "from" => "member", "to" => "admin" }, event.metadata)
    assert_equal users(:bob), event.actor
    assert_equal organizations(:acme), event.organization
  end

  test "an admin cannot grant ownership or touch an owner" do
    sign_in_as users(:bob)

    patch member_path(memberships(:carol_acme)), params: { membership: { role: "owner" } }

    assert_response :forbidden

    patch member_path(memberships(:alice_acme)), params: { membership: { role: "member" } }

    assert_response :forbidden

    delete member_path(memberships(:alice_acme))

    assert_response :forbidden
    assert_predicate memberships(:alice_acme).reload, :owner?
  end

  test "an owner grants ownership" do
    sign_in_as users(:alice)

    patch member_path(memberships(:carol_acme)), params: { membership: { role: "owner" } }

    assert_predicate memberships(:carol_acme).reload, :owner?
  end

  test "a member cannot change roles or remove anyone" do
    sign_in_as users(:carol)

    patch member_path(memberships(:bob_acme)), params: { membership: { role: "member" } }

    assert_response :forbidden

    assert_no_difference "Membership.count" do
      delete member_path(memberships(:bob_acme))
    end
    assert_response :forbidden
  end

  test "the last owner cannot be demoted or removed" do
    sign_in_as users(:alice)

    patch member_path(memberships(:alice_acme)), params: { membership: { role: "admin" } }

    assert_redirected_to members_path
    assert_predicate memberships(:alice_acme).reload, :owner?
    follow_redirect!

    assert_select "#alert", /at least one owner/

    assert_no_difference "Membership.count" do
      delete member_path(memberships(:alice_acme))
    end
    assert_redirected_to members_path
  end

  test "an admin removes a member and it is audited" do
    sign_in_as users(:bob)

    assert_difference "Membership.count", -1 do
      delete member_path(memberships(:carol_acme))
    end

    assert_redirected_to members_path
    assert_equal "membership.removed", AuditEvent.order(:id).last.action
  end

  test "a member of organization A gets 404 on organization B's memberships" do
    sign_in_as users(:alice)
    foreign = memberships(:dave_globex)

    patch member_path(foreign), params: { membership: { role: "member" } }

    assert_response :not_found

    assert_no_difference "Membership.count" do
      delete member_path(foreign)
    end
    assert_response :not_found
    assert_predicate foreign.reload, :owner?
  end

  test "the mutation is rolled back when its audit event cannot be written" do
    sign_in_as users(:bob)

    with_class_method(AuditEvent, :record, ->(*, **) { raise ActiveRecord::StatementInvalid, "boom" }) do
      assert_raises(ActiveRecord::StatementInvalid) do
        patch member_path(memberships(:carol_acme)), params: { membership: { role: "admin" } }
      end
      assert_raises(ActiveRecord::StatementInvalid) do
        delete member_path(memberships(:carol_acme))
      end
    end

    assert_predicate memberships(:carol_acme).reload, :member?
  end
end

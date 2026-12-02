require "test_helper"

class MembershipDeactivationTest < ActiveSupport::TestCase
  test "a deactivated membership is invisible to access checks but still listed for SCIM" do
    membership = memberships(:carol_acme)
    membership.deactivate!

    assert_predicate membership, :deactivated?
    assert_not_includes users(:carol).memberships, membership
    assert_not_includes organizations(:acme).memberships, membership
    assert_not_includes organizations(:acme).users, users(:carol)
    assert_includes organizations(:acme).all_memberships, membership
    assert_nil users(:carol).default_organization
  end

  test "deactivating ends every session of the user" do
    session = users(:carol).sessions.create!
    memberships(:carol_acme).deactivate!

    assert_not Session.exists?(session.id)
  end

  test "the last owner cannot be deactivated" do
    owner = memberships(:alice_acme)
    organizations(:acme).memberships.where.not(id: owner.id).where(role: "owner").delete_all

    assert_raises(Membership::LastOwner) { owner.deactivate! }
    assert_not_predicate owner.reload, :deactivated?
  end

  test "a deactivated owner does not count as an owner" do
    organizations(:acme).memberships.create!(user: users(:staff), role: :owner)
    memberships(:alice_acme).deactivate!

    assert_raises(Membership::LastOwner) { organizations(:acme).memberships.find_by!(user: users(:staff)).deactivate! }
  end

  test "reactivating restores the membership" do
    membership = memberships(:carol_acme)
    membership.deactivate!
    membership.reactivate!

    assert_includes users(:carol).memberships, membership
  end

  test "inviting a deactivated member is refused" do
    memberships(:carol_acme).deactivate!
    invitation = organizations(:acme).invitations.build(email: "carol@example.com", invited_by: users(:alice))

    assert_not invitation.valid?
  end

  test "accepting an invitation never reactivates a deactivated membership" do
    membership = memberships(:carol_acme)
    membership.deactivate!
    invitation = Invitation.new(organization: organizations(:acme), email: "carol@example.com", invited_by: users(:alice), role: "member")
    invitation.save!(validate: false)

    assert_raises(Invitation::Deactivated) { invitation.accept!(users(:carol)) }
    assert_predicate membership.reload, :deactivated?
    assert_nil invitation.reload.accepted_at
  end
end

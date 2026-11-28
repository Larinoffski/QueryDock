require "test_helper"

# == Schema Information
#
# Table name: invitations
#
#  id              :bigint           not null, primary key
#  accepted_at     :datetime
#  email           :string           not null
#  role            :string           default("member"), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  invited_by_id   :bigint           not null
#  organization_id :bigint           not null
#
# Indexes
#
#  index_invitations_on_invited_by_id                      (invited_by_id)
#  index_invitations_on_organization_id                    (organization_id)
#  index_invitations_pending_on_organization_id_and_email  (organization_id,email) UNIQUE WHERE (accepted_at IS NULL)
#
# Foreign Keys
#
#  fk_rails_...  (invited_by_id => users.id) ON DELETE => cascade
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => cascade
#
class InvitationTest < ActiveSupport::TestCase
  setup do
    @invitation = organizations(:acme).invitations.create!(email: "New@Example.com ", invited_by: users(:alice))
  end

  test "normalizes the email and defaults the role to member" do
    assert_equal "new@example.com", @invitation.email
    assert_predicate @invitation, :member?
  end

  test "the signed token finds the invitation" do
    assert_equal @invitation, Invitation.find_by_token(@invitation.token)
    assert_nil Invitation.find_by_token("garbage")
  end

  test "the token expires after 7 days" do
    token = @invitation.token

    travel 8.days do
      assert_nil Invitation.find_by_token(token)
    end
  end

  test "accepting creates the membership and invalidates the token" do
    token = @invitation.token
    user = users(:dave)

    membership = @invitation.accept!(user)

    assert_equal organizations(:acme), membership.organization
    assert_not_nil @invitation.accepted_at
    assert_nil Invitation.find_by_token(token)
  end

  test "accepting for an existing member keeps the existing membership" do
    @invitation.update!(email: "carol@example.com")

    assert_no_difference "Membership.count" do
      assert_equal memberships(:carol_acme), @invitation.accept!(users(:carol))
    end
  end

  test "rejects existing members, duplicates and bad emails" do
    assert_not organizations(:acme).invitations.new(email: "carol@example.com", invited_by: users(:alice)).valid?
    assert_not organizations(:acme).invitations.new(email: "new@example.com", invited_by: users(:alice)).valid?
    assert_not organizations(:acme).invitations.new(email: "nope", invited_by: users(:alice)).valid?
  end
end

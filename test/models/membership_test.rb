require "test_helper"

# == Schema Information
#
# Table name: memberships
#
#  id               :bigint           not null, primary key
#  deactivated_at   :datetime
#  role             :string           default("member"), not null
#  sso_linked_at    :datetime
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  organization_id  :bigint           not null
#  scim_external_id :string
#  user_id          :bigint           not null
#
# Indexes
#
#  index_memberships_on_organization_id                       (organization_id)
#  index_memberships_on_organization_id_and_scim_external_id  (organization_id,scim_external_id) UNIQUE WHERE (scim_external_id IS NOT NULL)
#  index_memberships_on_user_id_and_organization_id           (user_id,organization_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#
class MembershipTest < ActiveSupport::TestCase
  test "role predicates and hierarchy" do
    owner, admin, member = memberships(:alice_acme), memberships(:bob_acme), memberships(:carol_acme)

    assert_predicate owner, :admin_or_owner?
    assert_predicate admin, :admin_or_owner?
    assert_not member.admin_or_owner?
    assert admin.at_least?(:member)
    assert_not admin.at_least?(:owner)
    assert owner.at_least?("admin")
  end

  test "a user belongs to an organization once" do
    duplicate = Membership.new(user: users(:alice), organization: organizations(:acme))

    assert_not duplicate.valid?
  end

  test "the only owner cannot be demoted or removed" do
    owner = memberships(:alice_acme)

    assert_not owner.update(role: :admin)
    assert_includes owner.errors.full_messages, I18n.t("activerecord.errors.models.membership.attributes.base.last_owner")
    assert_not owner.reload.destroy
    assert Membership.exists?(owner.id)
  end

  test "an owner can be demoted or removed when another owner exists" do
    memberships(:bob_acme).update!(role: :owner)

    assert memberships(:alice_acme).update(role: :member)
    assert_not memberships(:bob_acme).destroy, "bob is the only owner now"
    memberships(:carol_acme).update!(role: :owner)

    assert memberships(:bob_acme).destroy
  end

  test "manageable_by: admins manage members and admins, only owners touch owners" do
    owner, admin, member = memberships(:alice_acme), memberships(:bob_acme), memberships(:carol_acme)

    assert member.manageable_by?(admin)
    assert member.manageable_by?(admin, "admin")
    assert_not member.manageable_by?(admin, "owner")
    assert_not owner.manageable_by?(admin)
    assert owner.manageable_by?(owner)
    assert member.manageable_by?(owner, "owner")
    assert_not owner.manageable_by?(member)
    assert_not owner.manageable_by?(nil)
  end

  test "the last-owner check locks the organization" do
    assert_queries_match(/FOR UPDATE/) { memberships(:alice_acme).sole_owner? }
  end
end

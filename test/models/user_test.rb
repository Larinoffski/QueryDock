require "test_helper"

# == Schema Information
#
# Table name: users
#
#  id              :bigint           not null, primary key
#  admin           :boolean          default(FALSE), not null
#  email_address   :string           not null
#  locale          :string
#  name            :string           not null
#  password_digest :string           not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#
# Indexes
#
#  index_users_on_email_address  (email_address) UNIQUE
#
class UserTest < ActiveSupport::TestCase
  test "downcases and strips email_address" do
    user = User.new(email_address: " DOWNCASED@EXAMPLE.COM ")

    assert_equal("downcased@example.com", user.email_address)
  end

  test "locale is optional but must be an available locale" do
    user = users(:alice)
    user.locale = ""

    assert_predicate user, :valid?
    assert_nil user.locale

    user.locale = "es"

    assert_predicate user, :valid?

    user.locale = "xx"

    assert_not user.valid?
  end

  test "requires a name, a valid unique email and a password of at least 8 characters" do
    user = User.new(email_address: "alice@example.com", password: "short")

    assert_not user.valid?
    assert user.errors.added?(:name, :blank)
    assert user.errors.added?(:email_address, :taken, value: "alice@example.com")
    assert user.errors.added?(:password, :too_short, count: 8)
  end

  test "sign_up creates the user, an organization and an owner membership together" do
    user = User.sign_up({ name: "Eve", email_address: "eve@example.com", password: "password123", password_confirmation: "password123" }, organization_name: "Eve Inc")

    assert_predicate user, :persisted?
    organization = user.registered_organization

    assert_equal "eve-inc", organization.slug
    assert_predicate organization.memberships.find_by!(user: user), :owner?
  end

  test "sign_up creates nothing when the organization name is missing" do
    assert_no_difference [ "User.count", "Organization.count", "Membership.count" ] do
      user = User.sign_up({ name: "Eve", email_address: "eve@example.com", password: "password123", password_confirmation: "password123" }, organization_name: "")

      assert_not user.persisted?
      assert user.errors.added?(:organization_name, :blank)
    end
  end

  test "sign_up with an invitation joins the organization instead of creating one" do
    invitation = organizations(:acme).invitations.create!(email: "eve@example.com", invited_by: users(:alice), role: :admin)

    assert_no_difference "Organization.count" do
      user = User.sign_up({ name: "Eve", email_address: "eve@example.com", password: "password123", password_confirmation: "password123" }, invitation: invitation)

      assert_predicate user, :persisted?
      assert_predicate organizations(:acme).memberships.find_by!(user: user), :admin?
    end
    assert_not_nil invitation.reload.accepted_at
  end
end

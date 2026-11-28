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

  test "requires a name, a valid unique email and a password of at least 12 characters" do
    user = User.new(email_address: "alice@example.com", password: "short")

    assert_not user.valid?
    assert user.errors.added?(:name, :blank)
    assert user.errors.added?(:email_address, :taken, value: "alice@example.com")
    assert user.errors.added?(:password, :too_short, count: 12)
  end

  test "sign_up creates the user, an organization and an owner membership together" do
    user = User.sign_up({ name: "Eve", email_address: "eve@example.com", password: "password1234", password_confirmation: "password1234" }, organization_name: "Eve Inc")

    assert_predicate user, :persisted?
    organization = user.registered_organization

    assert_equal "eve-inc", organization.slug
    assert_predicate organization.memberships.find_by!(user: user), :owner?
  end

  test "sign_up creates nothing when the organization name is missing" do
    assert_no_difference [ "User.count", "Organization.count", "Membership.count" ] do
      user = User.sign_up({ name: "Eve", email_address: "eve@example.com", password: "password1234", password_confirmation: "password1234" }, organization_name: "")

      assert_not user.persisted?
      assert user.errors.added?(:organization_name, :blank)
    end
  end

  test "sign_up with an invitation joins the organization instead of creating one" do
    invitation = organizations(:acme).invitations.create!(email: "eve@example.com", invited_by: users(:alice), role: :admin)

    assert_no_difference "Organization.count" do
      user = User.sign_up({ name: "Eve", email_address: "eve@example.com", password: "password1234", password_confirmation: "password1234" }, invitation: invitation)

      assert_predicate user, :persisted?
      assert_predicate organizations(:acme).memberships.find_by!(user: user), :admin?
    end
    assert_not_nil invitation.reload.accepted_at
  end

  test "sign_up audits the user and organization creation" do
    user = User.sign_up(SIGN_UP, organization_name: "Eve Inc")

    assert_equal %w[organization.created user.signed_up], user.registered_organization.audit_events.order(:action).pluck(:action)
  end

  test "sign_up copies invitation errors to the user: wrong email" do
    invitation = organizations(:acme).invitations.create!(email: "someone@example.com", invited_by: users(:alice))

    assert_no_difference "User.count" do
      user = User.sign_up(SIGN_UP, invitation: invitation)

      assert_not user.persisted?
      assert user.errors.added?(:base, :invitation_email_mismatch)
    end
  end

  test "sign_up copies invitation errors to the user: already used" do
    invitation = organizations(:acme).invitations.create!(email: "eve@example.com", invited_by: users(:alice))
    invitation.update!(accepted_at: Time.current)

    user = User.sign_up(SIGN_UP, invitation: invitation)

    assert_not user.persisted?
    assert user.errors.added?(:base, :invitation_used)
  end

  test "sign_up reports a unique violation as a validation error" do
    with_class_method(Organization, :create!, ->(*) { raise ActiveRecord::RecordNotUnique }) do
      user = User.sign_up(SIGN_UP, organization_name: "Eve Inc")

      assert_not user.persisted?
      assert user.errors.added?(:email_address, :taken)
    end
  end

  test "the only owner of an organization cannot be destroyed" do
    assert_no_difference "User.count" do
      assert_not users(:dave).destroy
    end
    assert_includes users(:dave).errors.full_messages, I18n.t("activerecord.errors.models.user.attributes.base.sole_owner")
    assert Organization.exists?(organizations(:globex).id)
  end

  test "a user who is not the only owner can be destroyed with their memberships" do
    assert_difference "Membership.count", -1 do
      assert users(:carol).destroy
    end
  end

  test "default_organization is the oldest membership's organization" do
    organizations(:globex).memberships.create!(user: users(:alice), role: :member)

    assert_equal organizations(:acme), users(:alice).default_organization
  end

  SIGN_UP = { name: "Eve", email_address: "eve@example.com", password: "password1234", password_confirmation: "password1234" }.freeze
end

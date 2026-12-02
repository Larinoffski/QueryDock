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
class Membership < ApplicationRecord
  include ScimResource

  ROLES = %w[member admin owner].freeze

  belongs_to :user
  belongs_to :organization

  enum :role, ROLES.index_with(&:itself), default: "member", validate: true

  # Deactivated memberships (SCIM, ADR 0037) keep their row, so the identity provider can reactivate
  # them, but grant no access: User#memberships and Organization#memberships list active ones only.
  scope :active, -> { where(deactivated_at: nil) }

  validates :user_id, uniqueness: { scope: :organization_id }
  validates :scim_external_id, uniqueness: { scope: :organization_id }, allow_nil: true
  validate :organization_keeps_an_owner, on: :update
  before_destroy :ensure_not_last_owner, prepend: true
  # A removed member's open live pages stop receiving the organization's streams at once.
  after_destroy_commit { user.disconnect_cable_connections }

  class LastOwner < StandardError; end

  def deactivated? = deactivated_at.present?

  # Takes access away at once (SCIM, ADR 0037): the membership stops counting and every session of
  # the user ends, which also closes their live pages. The last owner cannot be deactivated.
  def deactivate!
    transaction do
      raise LastOwner if sole_owner?

      update!(deactivated_at: Time.current)
      user.sessions.destroy_all
    end
  end

  def reactivate!
    update!(deactivated_at: nil)
  end

  def admin_or_owner?
    admin? || owner?
  end

  # Role hierarchy: member < admin < owner.
  def at_least?(minimum)
    ROLES.index(role) >= ROLES.index(minimum.to_s)
  end

  # Admins manage members and admins; only owners touch owners or grant ownership.
  def manageable_by?(actor, new_role = nil)
    return false unless actor&.admin_or_owner?

    actor.owner? || !(owner? || new_role.to_s == "owner")
  end

  # True when no other owner exists. Serializes concurrent changes by locking the organization row,
  # so two owners cannot demote or remove each other at the same time.
  def sole_owner?
    return false unless owner?

    Organization.where(id: organization_id).lock.pick(:id)
    !organization.memberships.owner.where.not(id: id).exists?
  end

  private
    def organization_keeps_an_owner
      return unless role_changed? && role_was == "owner"

      errors.add(:base, :last_owner) if Membership.find(id).sole_owner?
    end

    def ensure_not_last_owner
      return unless sole_owner?

      errors.add(:base, :last_owner)
      throw :abort
    end
end

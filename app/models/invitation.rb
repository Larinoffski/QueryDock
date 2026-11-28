# An emailed (or shared) invitation to join an organization. No mail is delivered: the signed link
# is shown to the inviter. The token is signed, expires and stops working once accepted.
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
class Invitation < ApplicationRecord
  INVITABLE_ROLES = %w[member admin].freeze

  belongs_to :organization
  belongs_to :invited_by, class_name: "User"

  enum :role, INVITABLE_ROLES.index_with(&:itself), default: "member", validate: true

  normalizes :email, with: ->(e) { e.strip.downcase }

  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :email, uniqueness: { scope: :organization_id, conditions: -> { pending } }
  validate :not_already_a_member, on: :create

  scope :pending, -> { where(accepted_at: nil) }

  generates_token_for :acceptance, expires_in: 7.days do
    accepted_at
  end

  def self.find_by_token(token)
    find_by_token_for(:acceptance, token)
  end

  def token
    generate_token_for(:acceptance)
  end

  # Creates the membership for the user and marks the invitation used, together.
  # Returns the membership (an existing one if the user already belongs to the organization).
  def accept!(user)
    transaction do
      membership = organization.memberships.find_or_create_by!(user: user) { |m| m.role = role }
      update!(accepted_at: Time.current)
      membership
    end
  end

  private
    def not_already_a_member
      errors.add(:email, :already_member) if organization&.users&.exists?(email_address: email)
    end
end

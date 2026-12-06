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
class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy

  has_many :memberships, -> { active }, dependent: :destroy
  has_many :all_memberships, class_name: "Membership", dependent: :destroy
  has_many :organizations, through: :memberships

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  normalizes :name, with: ->(n) { n.strip }
  normalizes :locale, with: ->(l) { l.presence }

  validates :name, presence: true
  validates :password_digest, presence: true
  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password, length: { minimum: 12 }, allow_nil: true
  validates :locale, inclusion: { in: ->(_) { I18n.available_locales.map(&:to_s) } }, allow_nil: true

  # Closes the user's open Action Cable connections (live pages). They reconnect only with a valid
  # session cookie and subscribe only to organizations they still belong to. Called when a session
  # ends and when a membership is removed.
  def disconnect_cable_connections
    ActionCable.server.remote_connections.where(current_user: self).disconnect
  rescue StandardError => error
    Rails.error.report(error, handled: true, severity: :warning, context: { user_id: id })
  end

  attr_accessor :organization_name, :registered_organization

  validates :organization_name, presence: true, on: :registration

  # A user who is the only owner of an organization cannot be deleted: the organization would be orphaned.
  before_destroy :ensure_not_sole_owner, prepend: true

  # Enforce SSO (ADR 0036): when the organization that verified this email's domain requires SSO,
  # passwords are refused, except for that organization's owners (break-glass when the IdP is down).
  def password_sign_in_allowed?
    connection = SsoConnection.for_email(email_address)
    return true unless connection&.enforcing?

    memberships.owner.exists?(organization_id: connection.organization_id)
  end

  # Pre-hijack defence (ADR 0036): a password account can exist for an address nobody verified, so
  # when an identity provider links such an account to its organization the password is replaced
  # by a random one and every session ends (their live pages too). The person signs in through SSO.
  def secure_for_sso!(organization:)
    update!(password: SecureRandom.hex(32))
    sessions.destroy_all
    AuditEvent.record("sso.account_secured", subject: self, metadata: { email: email_address }, organization:, actor: nil)
  end

  # The user's first organization, used to file user-level audit events.
  def default_organization
    organizations.order("memberships.id").first
  end

  # Registration: the user plus either an organization they own (owner membership) or, with an
  # invitation, the invited membership, all audited and all or nothing. Returns the user; check
  # #persisted? and #errors.
  def self.sign_up(attributes, organization_name: nil, invitation: nil)
    new(attributes).tap do |user|
      user.organization_name = organization_name
      transaction do
        user.save!(context: invitation ? nil : :registration)
        if invitation
          invitation.accept!(user)
          AuditEvent.record("user.signed_up", subject: user, organization: invitation.organization, actor: user)
        else
          user.create_owned_organization!(organization_name)
        end
      rescue ActiveRecord::RecordInvalid => error
        error.record.errors.full_messages.each { |message| user.errors.add(:base, message) } unless error.record.equal?(user)
        raise ActiveRecord::Rollback
      rescue ActiveRecord::RecordNotUnique
        user.errors.add(:email_address, :taken)
        raise ActiveRecord::Rollback
      rescue Invitation::AlreadyAccepted
        user.errors.add(:base, :invitation_used)
        raise ActiveRecord::Rollback
      rescue Invitation::EmailMismatch
        user.errors.add(:base, :invitation_email_mismatch)
        raise ActiveRecord::Rollback
      end
    end
  end

  def create_owned_organization!(name)
    self.registered_organization = Organization.create!(name: name)
    registered_organization.memberships.create!(user: self, role: :owner)
    AuditEvent.record("user.signed_up", subject: self, organization: registered_organization, actor: self)
    AuditEvent.record("organization.created", subject: registered_organization, organization: registered_organization, actor: self)
  end

  private
    def ensure_not_sole_owner
      return unless memberships.owner.any?(&:sole_owner?)

      errors.add(:base, :sole_owner)
      throw :abort
    end
end

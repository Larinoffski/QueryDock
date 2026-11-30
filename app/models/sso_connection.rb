# Enterprise single sign-on of one organization (ADR 0035): the email domain its members use, the
# identity provider (IdP) behind it, the sign-in policy and the SCIM token (ADR 0037).
#
# A connection signs people in only after a platform admin verified its domain (ADR 0036): without
# that, anyone could claim a domain and mint sessions for its addresses.
# == Schema Information
#
# Table name: sso_connections
#
#  id                      :bigint           not null, primary key
#  email_domain            :string           not null
#  enforce_sso             :boolean          default(FALSE), not null
#  idp_certificates        :text             default([]), not null, is an Array
#  idp_metadata_fetched_at :datetime
#  idp_metadata_url        :string           not null
#  idp_sso_url             :string
#  jit_enabled             :boolean          default(FALSE), not null
#  new_member_role         :string           default("member"), not null
#  scim_token_digest       :string
#  scim_token_generated_at :datetime
#  scim_token_prefix       :string
#  verified_at             :datetime
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  idp_entity_id           :string
#  organization_id         :bigint           not null
#
# Indexes
#
#  index_sso_connections_on_email_domain           (email_domain)
#  index_sso_connections_on_organization_id        (organization_id) UNIQUE
#  index_sso_connections_on_scim_token_digest      (scim_token_digest) UNIQUE
#  index_sso_connections_on_verified_email_domain  (email_domain) UNIQUE WHERE (verified_at IS NOT NULL)
#
# Foreign Keys
#
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => cascade
#
class SsoConnection < ApplicationRecord
  include IdpMetadata
  include Saml
  include Scim
  include Provisioning

  # Never owner: ownership is granted by an owner, not by an identity provider.
  ROLES = %w[member admin].freeze
  # Mailbox providers: nobody owns the whole domain, so it can never be an organization's SSO domain.
  PUBLIC_DOMAINS = %w[
    gmail.com googlemail.com outlook.com hotmail.com live.com msn.com yahoo.com ymail.com icloud.com me.com mac.com
    aol.com proton.me protonmail.com pm.me gmx.com gmx.net mail.com zoho.com yandex.com yandex.ru qq.com 163.com
    126.com mail.ru fastmail.com hey.com tutanota.com tuta.io
  ].freeze
  DOMAIN_FORMAT = /\A(?=.{1,253}\z)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}\z/

  belongs_to :organization

  normalizes :email_domain, with: ->(d) { d.strip.downcase.delete_prefix("@") }
  normalizes :idp_metadata_url, with: ->(u) { u.strip }

  validates :email_domain, presence: true, format: { with: DOMAIN_FORMAT }, length: { maximum: 253 }, exclusion: { in: PUBLIC_DOMAINS, message: :public_domain }
  # Exclusive once verified only: an unverified claim must not block the domain's real owner.
  validates :email_domain, uniqueness: { conditions: -> { where.not(verified_at: nil) } }, if: :verified?
  validates :idp_metadata_url, presence: true, length: { maximum: 2048 }
  validates :organization_id, uniqueness: true
  validates :scim_token_digest, uniqueness: true, allow_nil: true
  validates :new_member_role, inclusion: { in: ROLES }
  validate :metadata_url_is_http
  validate :enforcement_needs_a_working_connection

  # A new domain, or a new IdP (the metadata URL decides who may sign in), has to be verified again
  # by platform staff; enforcement ends with the verification.
  before_validation :reset_verification, on: :update, if: -> { verified? && (email_domain_changed? || idp_metadata_url_changed?) }
  # Turning enforcement on signs everyone out who could only have come in with a password.
  after_save :end_password_sessions, if: -> { saved_change_to_enforce_sso? && enforce_sso? }

  scope :verified, -> { where.not(verified_at: nil) }

  # The verified connection for an email address, or nil.
  def self.for_email(email)
    domain = email.to_s.strip.downcase.rpartition("@").last
    verified.find_by(email_domain: domain) if domain.present?
  end

  def verified? = verified_at.present?

  # Signing in through SAML needs a verified domain and the IdP's metadata.
  def ready? = verified? && idp_sso_url.present? && idp_certificates.any?

  # Password sign-in is refused for the domain's addresses (owners excepted, see User#password_sign_in_allowed?).
  def enforcing? = enforce_sso? && verified?

  def email_in_domain?(email)
    email.to_s.strip.downcase.end_with?("@#{email_domain}")
  end

  def verify!
    update!(verified_at: Time.current)
  end

  private
    def reset_verification
      self.verified_at = nil
      self.enforce_sso = false
    end

    # Sessions of the domain's members, owners excepted (they keep the password as break-glass access).
    def end_password_sessions
      owners = organization.memberships.owner.select(:user_id)
      Session.joins(:user).where("users.email_address LIKE ?", "%@#{self.class.sanitize_sql_like(email_domain)}")
        .where.not(user_id: owners).find_each(&:destroy)
    end

    def metadata_url_is_http
      schemes = Rails.configuration.x.sso.allow_internal_hosts ? %w[http https] : %w[https]
      uri = URI.parse(idp_metadata_url.to_s)
      errors.add(:idp_metadata_url, :invalid) unless schemes.include?(uri.scheme) && uri.host.present?
    rescue URI::InvalidURIError
      errors.add(:idp_metadata_url, :invalid)
    end

    def enforcement_needs_a_working_connection
      errors.add(:enforce_sso, :needs_working_connection) if enforce_sso? && !ready?
    end
end

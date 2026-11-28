# The SCIM bearer token of the organization (ADR 0036). Only the SHA-256 digest is stored; the
# plaintext exists once, on the connection that generated it, and is shown to the admin once.
module SsoConnection::Scim
  extend ActiveSupport::Concern

  PREFIX = "scim_".freeze
  PREFIX_LENGTH = 12

  class_methods do
    def digest_token(token)
      Digest::SHA256.hexdigest(token.to_s)
    end

    # The connection a SCIM token belongs to, or nil.
    def authenticate_scim(token)
      return if token.blank?

      find_by(scim_token_digest: digest_token(token))
    end
  end

  included do
    attr_reader :scim_token
  end

  def scim_token? = scim_token_digest.present?

  # Generates a new token (replacing the previous one, which stops working at once) and audits it.
  # The plaintext is available as #scim_token on this record only.
  def rotate_scim_token!
    transaction do
      @scim_token = "#{PREFIX}#{SecureRandom.urlsafe_base64(32)}"
      update!(scim_token_digest: self.class.digest_token(@scim_token), scim_token_prefix: @scim_token.first(PREFIX_LENGTH), scim_token_generated_at: Time.current)
      AuditEvent.record("sso.scim_token_rotated", subject: self, metadata: { prefix: scim_token_prefix }, organization:)
    end
    @scim_token
  end
end

# Credential for the search API. Only the SHA-256 digest of the token is stored (ADR 0023); the
# plaintext exists once, on the record returned by ApiKey.issue!, and is shown to the user once.
# == Schema Information
#
# Table name: api_keys
#
#  id              :bigint           not null, primary key
#  last_used_at    :datetime
#  name            :string           not null
#  prefix          :string           not null
#  revoked_at      :datetime
#  scopes          :string           default(["search"]), not null, is an Array
#  token_digest    :string           not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  created_by_id   :bigint
#  organization_id :bigint           not null
#
# Indexes
#
#  index_api_keys_on_created_by_id                        (created_by_id)
#  index_api_keys_on_organization_id                      (organization_id)
#  index_api_keys_on_token_digest                         (token_digest) UNIQUE
#  index_api_keys_one_active_playground_per_organization  (organization_id) UNIQUE WHERE ((revoked_at IS NULL) AND (scopes = '{playground}'::character varying[]))
#
# Foreign Keys
#
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => cascade
#
class ApiKey < ApplicationRecord
  SCOPES = %w[search playground].freeze
  # Internal key of the playground: it cannot authenticate API requests (they need the search scope).
  PLAYGROUND_NAME = "Playground".freeze
  PREFIX_LENGTH = 8
  SECRET_LENGTH = 32
  LAST_USED_INTERVAL = 1.minute

  belongs_to :organization
  belongs_to :created_by, class_name: "User", optional: true
  has_many :searches, dependent: :nullify

  attr_reader :plaintext

  scope :active, -> { where(revoked_at: nil) }
  # Keys that people manage (the playground's internal key is not one of them) and keys that
  # can call the search API.
  scope :listed, -> { where.not(scopes: [ "playground" ]) }
  scope :searchable, -> { where("? = ANY(scopes)", "search") }

  normalizes :name, with: ->(n) { n.strip }

  validates :name, presence: true
  validates :scopes, presence: true
  validates :prefix, presence: true
  validates :token_digest, presence: true, uniqueness: true
  validate :scopes_are_known

  def self.digest(token)
    Digest::SHA256.hexdigest(token.to_s)
  end

  # The active key for a plaintext token, or nil.
  def self.authenticate(token)
    return if token.blank?

    active.includes(:organization).find_by(token_digest: digest(token))
  end

  # Creates a key and audits it; the returned record answers #plaintext.
  def self.issue!(organization:, name:, created_by: nil, scopes: [ "search" ], audit: true)
    transaction do
      organization.api_keys.build(name:, created_by:, scopes:).tap do |key|
        key.generate_token
        key.save!
        AuditEvent.record("api_key.created", subject: key, metadata: { name: key.name, prefix: key.prefix }, organization:, actor: created_by) if audit
      end
    end
  end

  # The organization's internal playground key: attributes playground searches and their usage to
  # "Playground" in the key counters. Its plaintext is discarded, so nobody can use it elsewhere.
  # A partial unique index allows one active playground key per organization; a concurrent first
  # use loses the race and finds the winner's key. It is internal, so it is not audited.
  def self.playground_for(organization)
    find_playground(organization) || issue!(organization:, name: PLAYGROUND_NAME, scopes: [ "playground" ], audit: false)
  rescue ActiveRecord::RecordNotUnique
    find_playground(organization)
  end

  def self.find_playground(organization)
    organization.api_keys.active.find_by(name: PLAYGROUND_NAME, scopes: [ "playground" ])
  end

  def generate_token
    self.prefix = "sk_#{SecureRandom.base58(PREFIX_LENGTH)}"
    @plaintext = prefix + SecureRandom.base58(SECRET_LENGTH)
    self.token_digest = self.class.digest(@plaintext)
  end

  def revoked?
    revoked_at.present?
  end

  def allows?(scope)
    scopes.include?(scope.to_s)
  end

  def revoke!(actor: Current.user)
    return if revoked?

    transaction do
      update!(revoked_at: Time.current)
      AuditEvent.record("api_key.revoked", subject: self, metadata: { name:, prefix: }, organization:, actor:)
    end
  end

  # At most one write per interval, so authenticating stays a read on the hot path.
  def touch_last_used
    return if last_used_at && last_used_at > LAST_USED_INTERVAL.ago

    now = Time.current
    self.class.where(id:).where("last_used_at IS NULL OR last_used_at < ?", LAST_USED_INTERVAL.ago).update_all(last_used_at: now)
    self.last_used_at = now
  end

  private
    def scopes_are_known
      errors.add(:scopes, :inclusion) unless (scopes - SCOPES).empty?
    end
end

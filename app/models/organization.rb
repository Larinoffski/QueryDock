# == Schema Information
#
# Table name: organizations
#
#  id                      :bigint           not null, primary key
#  country                 :string(2)
#  current_period_end      :datetime
#  invoice_synced_at       :datetime
#  name                    :string           not null
#  past_due_since          :datetime
#  plan                    :string           default("free"), not null
#  slug                    :string           not null
#  subscription_started_at :datetime
#  subscription_status     :string
#  subscription_synced_at  :datetime
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  stripe_customer_id      :string
#  stripe_subscription_id  :string
#
# Indexes
#
#  index_organizations_on_slug                (slug) UNIQUE
#  index_organizations_on_stripe_customer_id  (stripe_customer_id) UNIQUE
#
class Organization < ApplicationRecord
  include Billable
  include Activity

  # Monthly search limits per plan, in one place. A hard cap refuses searches over the limit;
  # otherwise the limit is the included amount and the overage is billed through Stripe (ADR 0031).
  PLANS = {
    "free" => { monthly_limit: 250, hard_cap: true },
    "pro" => { monthly_limit: 10_000, hard_cap: false }
  }.freeze

  enum :plan, PLANS.keys.index_with(&:itself), default: "free", validate: true

  has_many :memberships, -> { active }, dependent: :delete_all
  # Including memberships deactivated through SCIM: only the SCIM endpoints need them.
  has_many :all_memberships, class_name: "Membership", dependent: :delete_all
  has_one :sso_connection, dependent: :destroy
  has_many :users, through: :memberships
  has_many :invitations, dependent: :delete_all
  # Audit history is append-only and outlives the organization: the foreign key nulls organization_id.
  has_many :audit_events
  has_many :api_keys, dependent: :delete_all
  has_many :searches, dependent: :delete_all

  normalizes :name, with: ->(n) { n.strip }
  normalizes :country, with: ->(c) { c.presence&.strip&.upcase }

  before_validation :generate_slug, on: :create

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true, format: { with: /\A[a-z0-9]+(-[a-z0-9]+)*\z/ }
  # ISO 3166-1 alpha-2: two uppercase letters. The full code list is not checked.
  validates :country, length: { is: 2 }, format: { with: /\A[A-Z]{2}\z/ }, allow_nil: true

  # Limits follow the effective plan: a canceled or long past due subscription is back to the free limits.
  def monthly_limit = PLANS.fetch(effective_plan)[:monthly_limit]

  def hard_cap? = PLANS.fetch(effective_plan)[:hard_cap]

  private
    def generate_slug
      return if slug.present? || name.blank?

      base = name.parameterize.presence || "org"
      candidate = base
      candidate = "#{base}-#{SecureRandom.hex(3)}" while Organization.exists?(slug: candidate)
      self.slug = candidate
    end
end

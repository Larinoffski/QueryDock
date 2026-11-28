# == Schema Information
#
# Table name: organizations
#
#  id         :bigint           not null, primary key
#  country    :string(2)
#  name       :string           not null
#  slug       :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
# Indexes
#
#  index_organizations_on_slug  (slug) UNIQUE
#
class Organization < ApplicationRecord
  has_many :memberships, dependent: :delete_all
  has_many :users, through: :memberships
  has_many :invitations, dependent: :delete_all
  # Audit history is append-only and outlives the organization: the foreign key nulls organization_id.
  has_many :audit_events

  normalizes :name, with: ->(n) { n.strip }
  normalizes :country, with: ->(c) { c.presence&.strip&.upcase }

  before_validation :generate_slug, on: :create

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true, format: { with: /\A[a-z0-9]+(-[a-z0-9]+)*\z/ }
  # ISO 3166-1 alpha-2: two uppercase letters. The full code list is not checked.
  validates :country, length: { is: 2 }, format: { with: /\A[A-Z]{2}\z/ }, allow_nil: true

  private
    def generate_slug
      return if slug.present? || name.blank?

      base = name.parameterize.presence || "org"
      candidate = base
      candidate = "#{base}-#{SecureRandom.hex(3)}" while Organization.exists?(slug: candidate)
      self.slug = candidate
    end
end

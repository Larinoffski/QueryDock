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
  has_many :memberships, dependent: :delete_all
  has_many :organizations, through: :memberships

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  normalizes :name, with: ->(n) { n.strip }
  normalizes :locale, with: ->(l) { l.presence }

  validates :name, presence: true
  validates :password_digest, presence: true
  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password, length: { minimum: 8 }, allow_nil: true
  validates :locale, inclusion: { in: ->(_) { I18n.available_locales.map(&:to_s) } }, allow_nil: true

  attr_accessor :organization_name, :registered_organization

  validates :organization_name, presence: true, on: :registration

  # Registration: the user plus either an organization they own (owner membership) or, with an
  # invitation, the invited membership, all or nothing. Returns the user; check #persisted?.
  def self.sign_up(attributes, organization_name: nil, invitation: nil)
    new(attributes).tap do |user|
      user.organization_name = organization_name
      transaction do
        user.save!(context: invitation ? nil : :registration)
        if invitation
          invitation.accept!(user)
        else
          user.registered_organization = Organization.create!(name: organization_name)
          user.registered_organization.memberships.create!(user: user, role: :owner)
        end
      rescue ActiveRecord::RecordInvalid
        raise ActiveRecord::Rollback
      end
    end
  end
end

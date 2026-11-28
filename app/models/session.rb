# == Schema Information
#
# Table name: sessions
#
#  id         :bigint           not null, primary key
#  ip_address :string
#  user_agent :string
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  user_id    :bigint           not null
#
# Indexes
#
#  index_sessions_on_user_id  (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id)
#
class Session < ApplicationRecord
  IDLE_TIMEOUT = 30.days
  TOUCH_INTERVAL = 1.hour

  belongs_to :user

  # Signing out, a password reset or an expired session also ends the live connections of the user.
  after_destroy_commit { user.disconnect_cable_connections }

  scope :active, -> { where(updated_at: IDLE_TIMEOUT.ago..) }
  scope :stale, -> { where(updated_at: ...IDLE_TIMEOUT.ago) }

  # Records activity at most once per TOUCH_INTERVAL; returns true when it did.
  def touch_activity
    return false if updated_at > TOUCH_INTERVAL.ago

    touch
    true
  end
end

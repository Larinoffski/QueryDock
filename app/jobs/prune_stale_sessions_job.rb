# Deletes sessions idle for longer than Session::IDLE_TIMEOUT (scheduled daily, see config/schedule.yml).
class PruneStaleSessionsJob < ApplicationJob
  def perform
    users = User.where(id: Session.stale.select(:user_id)).to_a
    Session.stale.delete_all
    users.each(&:disconnect_cable_connections) # delete_all skips callbacks; idle sockets must close
  end
end

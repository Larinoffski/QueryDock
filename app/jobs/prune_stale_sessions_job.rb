# Deletes sessions idle for longer than Session::IDLE_TIMEOUT (scheduled daily, see config/schedule.yml).
class PruneStaleSessionsJob < ApplicationJob
  def perform
    Session.stale.delete_all
  end
end

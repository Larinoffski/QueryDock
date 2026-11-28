# Route constraint for platform staff tools (/sidekiq, /pghero): the request must carry a session
# cookie of a user with users.admin. Anyone else gets a 404.
class AdminConstraint
  def matches?(request)
    session_id = request.cookie_jar.signed[:session_id]
    session_id.present? && Session.active.joins(:user).exists?(id: session_id, users: { admin: true })
  end
end

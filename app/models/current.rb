# Per-request state: who is acting, in which organization, from where.
# Tenant-owned records are reached through Current.organization.<association>, never a global find.
class Current < ActiveSupport::CurrentAttributes
  attribute :session, :organization, :membership, :api_key, :ip_address, :user_agent
  delegate :user, to: :session, allow_nil: true
end

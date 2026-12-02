# Live updates for the pages of one organization (the dashboard, ADR 0033). Unlike a plain
# Turbo::StreamsChannel, a subscription needs two things: a signed stream name (it expires, and
# only pages rendered for a member contain one) and a membership of the connected user in that
# organization right now, with at least the role the stream was signed for. A removed member,
# or someone who copied a name from another user's page, is rejected, also on reconnects.
class OrganizationStreamChannel < ActionCable::Channel::Base
  SIGNED_FOR = 12.hours

  class << self
    # { organization_id:, stream:, role: } is signed; `stream` is the name the broadcasts go to.
    def signed_name(organization, topic, locale, role: "member")
      Turbo.signed_stream_verifier.generate(
        { "organization_id" => organization.id, "stream" => stream_name(organization, topic, locale, role), "role" => role },
        purpose: :organization_stream, expires_in: SIGNED_FOR
      )
    end

    # Where DashboardRefreshJob broadcasts to; one stream per organization, topic, locale and role.
    def stream_name(organization, topic, locale, role)
      "organization:#{organization.id}:#{topic}:#{locale}:#{role}"
    end
  end

  def subscribed
    payload = Turbo.signed_stream_verifier.verified(params[:signed_stream_name].to_s, purpose: :organization_stream)
    if payload && member_allowed?(payload)
      stream_from payload.fetch("stream")
    else
      reject
    end
  end

  private
    def member_allowed?(payload)
      membership = current_user.memberships.find_by(organization_id: payload["organization_id"])
      membership&.at_least?(payload.fetch("role", "member"))
    end
end

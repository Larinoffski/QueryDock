# Pushes the organization's dashboard (usage, today, chart, latest searches) to everyone who has it
# open, through Turbo Streams (ADR 0033). A burst of searches is coalesced: the first search of a
# window schedules one job for the end of the window and the job renders the state at that moment.
class DashboardRefreshJob < ApplicationJob
  # The window. Sidekiq moves scheduled jobs to the queue by polling (about every 5 s on average),
  # so the real delay between a search and the update is roughly 1 to 5 seconds.
  THROTTLE = 1.second

  # The throttle lives in Redis (SET NX PX), so it holds across web processes. A Redis failure must
  # never break the search that triggered it: it is reported and the update is skipped.
  def self.enqueue_throttled(organization_id)
    return unless Usage.redis.call("SET", lock_key(organization_id), 1, "NX", "PX", (THROTTLE.to_f * 1000).to_i)

    set(wait: THROTTLE).perform_later(organization_id)
  rescue StandardError => error
    # The lock may be set while the enqueue failed: free it, or the dashboard stays stale for a window.
    begin
      Usage.redis.call("DEL", lock_key(organization_id))
    rescue StandardError
      nil # Redis is down; the lock expires on its own
    end
    Rails.error.report(error, handled: true, severity: :warning, context: { organization_id: })
  end

  def self.lock_key(organization_id)
    "#{Usage.namespace}dashboard:refresh:#{organization_id}"
  end

  discard_on ActiveRecord::RecordNotFound

  # One broadcast per locale and per role variant (admins and owners see an upgrade link, members
  # do not): each stream is rendered for its audience, so nothing is hidden by CSS only.
  def perform(organization_id)
    # Free the window first: a search during the render schedules the next refresh.
    Usage.redis.call("DEL", self.class.lock_key(organization_id))
    organization = Organization.find(organization_id)
    usage = Usage.count(organization)
    stats = organization.dashboard_stats # once for all the renders below
    I18n.available_locales.each do |locale|
      I18n.with_locale(locale) do
        %w[admin member].each do |role|
          Turbo::StreamsChannel.broadcast_replace_to(
            OrganizationStreamChannel.stream_name(organization, :dashboard, locale, role), target: "dashboard_live",
            partial: "dashboards/live", locals: { organization:, usage:, stats:, can_upgrade: role == "admin" }
          )
        end
      end
    end
  end
end

# Pushes the organization's dashboard (usage, today, chart, latest searches) to everyone who has it
# open, through Turbo Streams (ADR 0033). A burst of searches is coalesced: the first search of a
# window schedules one job for the end of the window and the job renders the state at that moment.
class DashboardRefreshJob < ApplicationJob
  THROTTLE = 1.second

  # The throttle lives in Redis (SET NX PX), so it holds across web processes. A Redis failure must
  # never break the search that triggered it: it is reported and the update is skipped.
  def self.enqueue_throttled(organization_id)
    return unless Usage.redis.call("SET", "#{Usage.namespace}dashboard:refresh:#{organization_id}", 1, "NX", "PX", (THROTTLE.to_f * 1000).to_i)

    set(wait: THROTTLE).perform_later(organization_id)
  rescue StandardError => error
    Rails.error.report(error, handled: true, severity: :warning, context: { organization_id: })
  end

  discard_on ActiveRecord::RecordNotFound

  # One broadcast per locale: each stream (organization, :dashboard, locale) is rendered in its language.
  def perform(organization_id)
    organization = Organization.find(organization_id)
    I18n.available_locales.each do |locale|
      I18n.with_locale(locale) do
        Turbo::StreamsChannel.broadcast_replace_to(
          [ organization, :dashboard, locale ], target: "dashboard_live",
          partial: "dashboards/live", locals: { organization:, usage: Usage.count(organization) }
        )
      end
    end
  end
end

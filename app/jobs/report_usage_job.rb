# Sends the billable search usage of organizations with a Stripe subscription to Stripe Billing
# Meters (every 5 minutes, see config/schedule.yml and ADR 0031). The previous month is finished
# first, so usage counted just before the rollover is billed in its own month. Organizations whose
# subscription ended (or whose grace period ran out) are included while their counters can still
# hold unreported usage.
class ReportUsageJob < ApplicationJob
  def perform(now = Time.current)
    Organization.reportable_usage.find_each do |organization|
      organization.flush_usage(now:)
    rescue StandardError => e
      # One organization's failure must not stop the others; the next run retries the same
      # (identifier, value) pair from the stored state.
      Rails.error.report(e, handled: true, context: { organization_id: organization.id })
    end
  end
end

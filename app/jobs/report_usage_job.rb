# Sends the search usage of subscribed organizations to Stripe Billing Meters (every 5 minutes,
# see config/schedule.yml and ADR 0031). The previous month is finished first, so usage counted
# just before the rollover is billed in its own month.
class ReportUsageJob < ApplicationJob
  def perform(now = Time.current)
    this_month = now.utc.beginning_of_month
    months = [ this_month.prev_month, this_month ]

    Organization.pro.where.not(stripe_customer_id: nil).find_each do |organization|
      next unless organization.subscribed?

      months.each { |month| UsageReport.flush(organization, month, now:) }
    rescue Stripe::StripeError => e
      # One organization's failure must not stop the others; the next run retries from the same delta.
      Rails.error.report(e, handled: true, context: { organization_id: organization.id })
    end
  end
end

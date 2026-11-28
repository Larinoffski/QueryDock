# What has been reported to Stripe Billing Meters for an organization and calendar month (UTC),
# so that each report sends only the delta since the last one (ADR 0031).
# == Schema Information
#
# Table name: usage_reports
#
#  id                :bigint           not null, primary key
#  period            :string           not null
#  reported_quantity :bigint           default(0), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  organization_id   :bigint           not null
#
# Indexes
#
#  index_usage_reports_on_organization_id_and_period  (organization_id,period) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => cascade
#
class UsageReport < ApplicationRecord
  belongs_to :organization

  validates :period, presence: true, format: { with: /\A\d{4}-(0[1-9]|1[0-2])\z/ }, uniqueness: { scope: :organization_id }
  validates :reported_quantity, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # Reports the usage counted in Redis for the month starting at `month_start`. Returns the
  # quantity sent (0 when nothing is new).
  def self.flush(organization, month_start, now: Time.current)
    total = Usage.count(organization, at: month_start)
    return 0 unless total.positive?

    period = month_start.utc.strftime("%Y-%m")
    # Insert-if-absent, so that two workers starting the same period do not collide.
    insert({ organization_id: organization.id, period: }, unique_by: %i[organization_id period])
    organization.usage_reports.find_by!(period:).flush(total, now:)
  end

  # Sends total - reported_quantity as one meter event and records the new total in the same
  # locked unit of work. The identifier makes a retry of the same total a no-op at Stripe.
  def flush(total, now: Time.current)
    with_lock do
      delta = total - reported_quantity
      next 0 unless delta.positive?

      Stripe::Billing::MeterEvent.create(
        event_name: Rails.configuration.x.billing.meter_event_name,
        identifier: "org-#{organization_id}-#{period}-#{total}",
        # A report for a finished month is stamped inside that month, so it is billed there.
        timestamp: [ now, period_end - 1.second ].min.to_i,
        payload: { stripe_customer_id: organization.stripe_customer_id, value: delta.to_s }
      )
      update!(reported_quantity: total)
      delta
    end
  end

  private
    def period_end = Time.utc(*period.split("-").map(&:to_i)).next_month
end

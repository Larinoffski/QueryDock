# What has been reported to Stripe Billing Meters for an organization and calendar month (UTC),
# so that each report sends only the delta since the last one (ADR 0031).
# == Schema Information
#
# Table name: usage_reports
#
#  id                :bigint           not null, primary key
#  pending_total     :bigint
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

  # Reports the billable usage counted in Redis for the month starting at `month_start`. Returns the
  # quantity sent (0 when nothing is new). A month that ended before the subscription started is skipped.
  def self.flush(organization, month_start, now: Time.current)
    started = organization.subscription_started_at
    return 0 if started && month_start.utc.next_month <= started

    total = Usage.billable_count(organization, at: month_start)
    period = month_start.utc.strftime("%Y-%m")
    return 0 unless total.positive? || organization.usage_reports.exists?(period:, pending_total: 1..)

    # Insert-if-absent, so that two workers starting the same period do not collide.
    insert({ organization_id: organization.id, period: }, unique_by: %i[organization_id period])
    organization.usage_reports.find_by!(period:).flush(total, now:)
  end

  # Two phases, so that no database lock is held during the HTTP call and any crash retries the same
  # (identifier, value): `pending_total` is committed before the request and cleared after it. A
  # pending total left by a crash is sent again first (Stripe ignores a repeated identifier), then
  # anything newer.
  def flush(total, now: Time.current)
    sent = 0
    2.times do
      target, delta = claim(total)
      break unless target

      deliver(target, delta, now:)
      sent += delta
    end
    sent
  end

  private
    # Short transaction: the pending total to (re)send and its value, or nil when nothing is due.
    def claim(total)
      with_lock do
        if pending_total
          [ pending_total, pending_total - reported_quantity ]
        elsif total > reported_quantity
          update!(pending_total: total)
          [ total, total - reported_quantity ]
        end
      end
    end

    def deliver(target, delta, now:)
      Stripe::Billing::MeterEvent.create(
        event_name: Rails.configuration.x.billing.meter_event_name,
        identifier: "org-#{organization_id}-#{period}-#{target}",
        # A report for a finished month is stamped inside that month, so it is billed there.
        timestamp: [ now, period_end - 1.second ].min.to_i,
        payload: { stripe_customer_id: organization.stripe_customer_id, value: delta.to_s }
      )
      # Conditional: if another worker already moved this report on, this write must not undo it.
      self.class.where(id:, pending_total: target).update_all(reported_quantity: target, pending_total: nil, updated_at: Time.current)
      reload
    end

    def period_end = Time.utc(*period.split("-").map(&:to_i)).next_month
end

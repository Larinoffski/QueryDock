require "test_helper"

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
class UsageReportTest < ActiveSupport::TestCase
  setup { @org = organizations(:initech) }

  test "one row per organization and period" do
    @org.usage_reports.create!(period: "2026-11")

    assert_not @org.usage_reports.build(period: "2026-11").valid?
    assert_predicate @org.usage_reports.build(period: "2026-12"), :valid?
  end

  test "period is a year and month" do
    %w[2026-13 2026-1 26-11 nov].each { |period| assert_not @org.usage_reports.build(period:).valid?, period }
  end

  test "reported quantity is never negative" do
    assert_not @org.usage_reports.build(period: "2026-11", reported_quantity: -1).valid?
  end

  test "deleting the organization deletes its reports" do
    @org.usage_reports.create!(period: "2026-11")

    assert_difference "UsageReport.count", -1 do
      @org.destroy!
    end
  end
end

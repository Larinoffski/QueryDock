require "test_helper"

class ReportUsageJobTest < ActiveJob::TestCase
  METER_URL = "#{ENV.fetch('STRIPE_API_BASE')}/v1/billing/meter_events".freeze

  setup do
    @org = organizations(:initech)
    @now = Time.utc(2026, 11, 28, 12)
  end

  def set_usage(organization, count, at: @now)
    Usage.redis.call("SET", Usage.organization_key(organization, at), count)
  end

  def meter_events
    WebMock::RequestRegistry.instance.requested_signatures.hash.keys
      .select { |signature| signature.uri.to_s == METER_URL }
      .map { |signature| Rack::Utils.parse_nested_query(signature.body) }
  end

  test "reports the whole month counter as one meter event, with an idempotent identifier" do
    set_usage(@org, 5_250)

    ReportUsageJob.perform_now(@now)

    event = meter_events.sole

    assert_equal "querydock_searches", event["event_name"]
    assert_equal "org-#{@org.id}-2026-11-5250", event["identifier"]
    assert_equal({ "stripe_customer_id" => "cus_initech", "value" => "5250" }, event["payload"])
    assert_equal @now.to_i, event["timestamp"].to_i
    assert_equal 5_250, @org.usage_reports.sole.reported_quantity
  end

  test "an immediate re-run sends nothing" do
    set_usage(@org, 40)

    2.times { ReportUsageJob.perform_now(@now) }

    assert_equal 1, meter_events.size
  end

  test "only the delta since the last report is sent" do
    set_usage(@org, 40)
    ReportUsageJob.perform_now(@now)
    set_usage(@org, 55)
    ReportUsageJob.perform_now(@now + 5.minutes)

    first, second = meter_events

    assert_equal "40", first.dig("payload", "value")
    assert_equal "15", second.dig("payload", "value")
    assert_equal "org-#{@org.id}-2026-11-55", second["identifier"]
    assert_equal 55, @org.usage_reports.sole.reported_quantity
  end

  test "a failed update after a successful send is retried with the same identifier" do
    set_usage(@org, 40)
    report = @org.usage_reports.create!(period: "2026-11")

    sent = []
    with_class_method(Stripe::Billing::MeterEvent, :create, ->(params, *) { sent << params }) do
      report.flush(40, now: @now)
      report.update_columns(reported_quantity: 0) # the database lost the write
      report.flush(40, now: @now)
    end

    assert_equal [ "org-#{@org.id}-2026-11-40" ] * 2, sent.pluck(:identifier)
  end

  test "usage counted before midnight is reported in its own month, before the new month" do
    november = Time.utc(2026, 11, 1)
    december = Time.utc(2026, 12, 1)
    set_usage(@org, 300, at: november)
    set_usage(@org, 7, at: december)

    ReportUsageJob.perform_now(Time.utc(2026, 12, 1, 0, 2))

    previous, current = meter_events

    assert_equal "org-#{@org.id}-2026-11-300", previous["identifier"]
    assert_operator previous["timestamp"].to_i, :<, december.to_i
    assert_equal "org-#{@org.id}-2026-12-7", current["identifier"]
    assert_equal Time.utc(2026, 12, 1, 0, 2).to_i, current["timestamp"].to_i
    assert_equal({ "2026-11" => 300, "2026-12" => 7 }, @org.usage_reports.pluck(:period, :reported_quantity).to_h)
  end

  test "a finished month is reported once more only if its counter grew" do
    set_usage(@org, 300, at: Time.utc(2026, 11, 1))

    ReportUsageJob.perform_now(Time.utc(2026, 12, 1, 0, 2))
    ReportUsageJob.perform_now(Time.utc(2026, 12, 1, 0, 7))

    assert_equal 1, meter_events.size
  end

  test "a counter below what was reported (Redis data loss) sends nothing" do
    @org.usage_reports.create!(period: "2026-11", reported_quantity: 90)
    set_usage(@org, 10)

    ReportUsageJob.perform_now(@now)

    assert_empty meter_events
    assert_equal 90, @org.usage_reports.sole.reported_quantity
  end

  test "organizations without usage get no report row and no event" do
    ReportUsageJob.perform_now(@now)

    assert_empty meter_events
    assert_equal 0, UsageReport.count
  end

  test "free, customerless and canceled organizations are skipped" do
    free = organizations(:acme)
    set_usage(free, 10)
    customerless = organizations(:globex)
    customerless.update!(plan: "pro", subscription_status: "active")
    set_usage(customerless, 10)
    @org.update!(subscription_status: "canceled")
    set_usage(@org, 10)

    ReportUsageJob.perform_now(@now)

    assert_empty meter_events
  end

  test "usage of a past due organization inside the grace period is still reported" do
    @org.update!(subscription_status: "past_due", past_due_since: 2.days.before(@now))
    set_usage(@org, 12)

    travel_to(@now) { ReportUsageJob.perform_now(@now) }

    assert_equal 1, meter_events.size
  end

  test "a Stripe error for one organization leaves its report unchanged and does not stop the others" do
    other = organizations(:acme)
    other.update!(plan: "pro", stripe_customer_id: "cus_acme", subscription_status: "active")
    set_usage(@org, 10)
    set_usage(other, 20)
    calls = []
    failing = lambda do |params, *|
      calls << params
      raise Stripe::InvalidRequestError.new("nope", "payload") if params.dig(:payload, :stripe_customer_id) == "cus_initech"
    end

    with_class_method(Stripe::Billing::MeterEvent, :create, failing) { ReportUsageJob.perform_now(@now) }

    assert_equal 2, calls.size
    assert_equal 0, @org.usage_reports.sole.reported_quantity
    assert_equal 20, other.usage_reports.sole.reported_quantity

    ReportUsageJob.perform_now(@now)

    assert_equal 10, @org.usage_reports.sole.reported_quantity
  end

  test "is scheduled every five minutes with sidekiq-cron" do
    entry = YAML.load_file(Rails.root.join("config/schedule.yml")).fetch("report_usage")

    assert_equal ReportUsageJob, entry["class"].constantize
    assert_equal "*/5 * * * *", entry["cron"]
  end
end

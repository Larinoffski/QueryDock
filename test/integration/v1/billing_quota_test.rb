require "test_helper"

# The search quota follows the effective plan (Organization::Billable): downgrades and unpaid
# subscriptions are back to the free hard cap, a past due one keeps pro during the grace period.
class V1::BillingQuotaTest < ActionDispatch::IntegrationTest
  setup do
    @org = organizations(:initech)
    @key = ApiKey.issue!(organization: @org, name: "pro")
  end

  def search
    get "/v1/results", params: { source: "google", query: "x" }, headers: { "Authorization" => "Bearer #{@key.plaintext}" }
  end

  def used(count)
    Usage.redis.call("SET", Usage.organization_key(@org, Time.now.utc), count)
  end

  test "an active pro subscription is billed for overage, not capped" do
    used 10_000

    search

    assert_response :success
  end

  test "after a downgrade the free hard cap applies again, even with high usage" do
    @org.update!(subscription_status: "canceled", plan: "free")
    used 300

    search

    assert_response :too_many_requests
    assert_match(/250 searches on the free plan/, response.parsed_body.dig("error", "message"))
  end

  test "a canceled subscription under the cap still searches" do
    @org.update!(subscription_status: "canceled", plan: "free")
    used 249

    search

    assert_response :success
  end

  test "past due inside the grace period keeps pro limits" do
    @org.update!(subscription_status: "past_due", past_due_since: 2.days.ago)
    used 10_100

    search

    assert_response :success
  end

  test "past due beyond the grace period falls back to the free cap" do
    @org.update!(subscription_status: "past_due", past_due_since: 8.days.ago)
    used 10_100

    search

    assert_response :too_many_requests
  end
end

require "test_helper"

class Organization::BillableTest < ActiveSupport::TestCase
  setup do
    @pro = organizations(:initech)
    @free = organizations(:acme)
  end

  test "pro is effective while the subscription is active or trialing" do
    assert_equal "pro", @pro.effective_plan
    assert_predicate @pro, :subscribed?

    @pro.subscription_status = "trialing"

    assert_equal "pro", @pro.effective_plan
  end

  test "a free organization is free whatever its subscription status says" do
    @free.subscription_status = "active"

    assert_equal "free", @free.effective_plan
  end

  test "a canceled, unpaid or missing subscription falls back to free limits" do
    %w[canceled unpaid incomplete incomplete_expired paused].push(nil).each do |status|
      @pro.subscription_status = status

      assert_equal "free", @pro.effective_plan, status.inspect
    end
    assert_equal 250, @pro.monthly_limit
    assert_predicate @pro, :hard_cap?
  end

  test "past due keeps pro during the grace period and then falls back to free" do
    @pro.subscription_status = "past_due"
    @pro.past_due_since = 6.days.ago

    assert_equal "pro", @pro.effective_plan

    @pro.past_due_since = 8.days.ago

    assert_equal "free", @pro.effective_plan
    assert_predicate @pro, :hard_cap?
  end

  test "past due without a recorded start is not granted pro" do
    @pro.subscription_status = "past_due"

    assert_equal "free", @pro.effective_plan
  end

  test "the monthly limit and the hard cap follow the effective plan" do
    assert_equal 10_000, @pro.monthly_limit
    assert_not @pro.hard_cap?
  end

  test "stripe customer id is unique" do
    @free.stripe_customer_id = @pro.stripe_customer_id

    assert_not @free.valid?
  end

  test "stripe_customer! creates the customer once with the organization in its metadata" do
    @free.update!(country: "ES")

    customer_id = @free.stripe_customer!(email: "alice@example.com")

    assert_equal customer_id, @free.reload.stripe_customer_id
    assert_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/customers", times: 1 do |request|
      body = Rack::Utils.parse_nested_query(request.body)
      body["metadata"] == { "organization_id" => @free.id.to_s } && body["address"] == { "country" => "ES" } && body["email"] == "alice@example.com"
    end

    assert_equal customer_id, @free.stripe_customer!
    assert_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/customers", times: 1
  end

  test "checkout_session asks for a subscription with the base and metered prices" do
    session = @free.checkout_session(success_url: "https://app.test/ok", cancel_url: "https://app.test/no")

    assert_predicate session.url, :present?
    assert_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/checkout/sessions" do |request|
      body = Rack::Utils.parse_nested_query(request.body)
      prices = body["line_items"].values.pluck("price")
      body["mode"] == "subscription" && body["client_reference_id"] == @free.id.to_s && body["customer"] == @free.reload.stripe_customer_id &&
        prices == [ "price_mock_pro_base", "price_mock_pro_metered" ] &&
        body["subscription_data"]["metadata"]["organization_id"] == @free.id.to_s &&
        body["success_url"] == "https://app.test/ok" && body["cancel_url"] == "https://app.test/no"
    end
  end

  test "checkout anchors the billing cycle on the first of next UTC month with prorations" do
    @free.checkout_session(success_url: "https://app.test/ok", cancel_url: "https://app.test/no")

    assert_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/checkout/sessions" do |request|
      data = Rack::Utils.parse_nested_query(request.body)["subscription_data"]
      data["billing_cycle_anchor"].to_i == Time.now.utc.next_month.beginning_of_month.to_i && data["proration_behavior"] == "create_prorations"
    end
  end

  test "checkout and customer creation carry idempotency keys" do
    @free.checkout_session(success_url: "https://app.test/ok", cancel_url: "https://app.test/no")

    assert_requested(:post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/customers") { |request| request.headers["Idempotency-Key"] == "org-#{@free.id}-customer" }
    assert_requested(:post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/checkout/sessions") { |request| request.headers["Idempotency-Key"].to_s.start_with?("checkout-org-#{@free.id}-") }
  end

  test "checkout is refused while a subscription is open, whatever its status, and allowed after it ended" do
    %w[active past_due incomplete unpaid].each do |status|
      @pro.update!(subscription_status: status)

      assert_raises(Organization::AlreadySubscribed, status) { @pro.checkout_session(success_url: "https://a.test/", cancel_url: "https://a.test/") }
    end
    @pro.update!(subscription_status: "canceled")

    assert_predicate @pro.checkout_session(success_url: "https://a.test/", cancel_url: "https://a.test/").url, :present?
  end

  test "portal_session opens the customer portal for the stripe customer" do
    session = @pro.portal_session(return_url: "https://app.test/billing")

    assert_predicate session.url, :present?
    assert_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/billing_portal/sessions" do |request|
      body = Rack::Utils.parse_nested_query(request.body)
      body["customer"] == "cus_initech" && body["return_url"] == "https://app.test/billing"
    end
  end
end

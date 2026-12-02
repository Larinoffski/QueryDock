require "test_helper"
require "rake"

class StripeEventSimulatorTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { @org = organizations(:acme) }

  test "builds a realistic event for the organization" do
    simulator = StripeEventSimulator.new(@org, "checkout.session.completed")
    event = simulator.event

    assert_match(/\Aevt_sim_\h+\z/, event["id"])
    assert_equal "checkout.session.completed", event["type"]
    assert_equal @org.id.to_s, event.dig("data", "object", "client_reference_id")
    assert_equal "cus_sim_#{@org.id}", event.dig("data", "object", "customer")
    assert_equal "paid", event.dig("data", "object", "payment_status")
  end

  test "reuses the organization's Stripe ids when it has them" do
    simulator = StripeEventSimulator.new(organizations(:initech), "invoice.payment_failed")
    object = simulator.event.dig("data", "object")

    assert_equal "cus_initech", object["customer"]
    assert_equal "sub_initech", object.dig("parent", "subscription_details", "subscription")
  end

  test "subscription events carry a status, canceled for deleted" do
    assert_equal "active", StripeEventSimulator.new(@org, "customer.subscription.updated").event.dig("data", "object", "status")
    assert_equal "past_due", StripeEventSimulator.new(@org, "customer.subscription.updated", status: "past_due").event.dig("data", "object", "status")
    assert_equal "canceled", StripeEventSimulator.new(@org, "customer.subscription.deleted").event.dig("data", "object", "status")
  end

  test "refuses to run outside development and test" do
    production = ActiveSupport::EnvironmentInquirer.new("production")

    with_class_method(Rails, :env, -> { production }) do
      assert_raises(StripeEventSimulator::Refused) { StripeEventSimulator.new(@org, "invoice.paid") }
    end
  end

  test "refuses to run when Stripe is not the local stripe-mock" do
    original = ENV["STRIPE_API_BASE"]
    ENV["STRIPE_API_BASE"] = "https://api.stripe.com"

    assert_raises(StripeEventSimulator::Refused) { StripeEventSimulator.new(@org, "invoice.paid") }
  ensure
    ENV["STRIPE_API_BASE"] = original
  end

  test "the task aborts when the simulator refuses" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("stripe:event")
    original = ENV["STRIPE_API_BASE"]
    ENV["STRIPE_API_BASE"] = "https://api.stripe.com"

    assert_raises(SystemExit) { capture_io { run_task(TYPE: "invoice.paid", ORG: "acme") } }
  ensure
    ENV["STRIPE_API_BASE"] = original
  end

  test "rejects an unknown type" do
    assert_raises(ArgumentError) { StripeEventSimulator.new(@org, "charge.refunded") }
  end

  test "its signed payload passes the webhook's signature check and upgrades the organization" do
    simulator = StripeEventSimulator.new(@org, "checkout.session.completed")

    perform_enqueued_jobs do
      post stripe_webhooks_path, params: simulator.payload,
        headers: { "Content-Type" => "application/json", "Stripe-Signature" => simulator.signature_header }
    end

    assert_response :ok
    assert_equal "pro", @org.reload.effective_plan
    assert_equal "sub_sim_#{@org.id}", @org.stripe_subscription_id
  end

  test "a wrong secret fails the check" do
    simulator = StripeEventSimulator.new(@org, "invoice.paid")

    post stripe_webhooks_path, params: simulator.payload, headers: { "Stripe-Signature" => simulator.signature_header(secret: "whsec_nope") }

    assert_response :bad_request
  end

  test "deliver posts the signed payload with the accepted host header" do
    stub = stub_request(:post, "http://app:3000/stripe/webhooks").to_return(status: 200)
    simulator = StripeEventSimulator.new(@org, "invoice.paid")

    response = simulator.deliver(url: "http://app:3000/stripe/webhooks", host: "localhost")

    assert_equal "200", response.code
    assert_requested stub.with(body: simulator.payload, headers: { "Stripe-Signature" => simulator.signature_header, "Host" => "localhost" })
  end

  test "the stripe:event task sends the event and aborts on a refusal" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("stripe:event")
    stub_request(:post, "http://app:3000/stripe/webhooks").to_return(status: 200).then.to_return(status: 400)

    out, = capture_io { run_task(TYPE: "invoice.paid", ORG: "acme") }

    assert_match(/Sent invoice\.paid \(evt_sim_\h+\) for Acme: HTTP 200/, out)
    assert_raises(SystemExit) { capture_io { run_task(TYPE: "invoice.paid", ORG: "acme") } }
  end

  test "the stripe:event task needs ORG, TYPE, a known organization and a known type" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("stripe:event")

    [ {}, { TYPE: "invoice.paid" }, { ORG: "acme" }, { TYPE: "invoice.paid", ORG: "nope" }, { TYPE: "nope", ORG: "acme" } ].each do |env|
      assert_raises(SystemExit) { capture_io { run_task(**env) } }
    end
  end

  private
    def run_task(**env)
      Rake::Task["stripe:event"].reenable
      env.each { |key, value| ENV[key.to_s] = value }
      Rake::Task["stripe:event"].invoke
    ensure
      env.each_key { |key| ENV.delete(key.to_s) }
    end
end

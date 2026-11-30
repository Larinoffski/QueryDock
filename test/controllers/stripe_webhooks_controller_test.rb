require "test_helper"

class StripeWebhooksControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @org = organizations(:initech)
    @event = stripe_event("invoice.payment_failed", invoice_object(@org), id: "evt_hook")
  end

  test "a validly signed event is stored and its job enqueued" do
    assert_enqueued_with(job: ProcessStripeEventJob) do
      assert_difference "StripeEvent.count", 1 do
        post_stripe_event @event
      end
    end

    assert_response :ok
    stored = StripeEvent.find_by!(stripe_event_id: "evt_hook")

    assert_equal "invoice.payment_failed", stored.event_type
    assert_nil stored.processed_at
  end

  test "requests over the per-IP limit are refused before anything is stored" do
    limit = Rails.configuration.x.billing.webhook_rate_limit

    assert_no_difference "StripeEvent.count" do
      (limit + 1).times { post stripe_webhooks_path, params: "{}", headers: { "Content-Type" => "application/json" } }
    end

    assert_response :too_many_requests
  end

  test "needs neither a session nor a CSRF token, whatever the user agent" do
    with_forgery_protection do
      post_stripe_event @event
    end

    assert_response :ok
  end

  test "end to end: the enqueued job applies the event" do
    perform_enqueued_jobs do
      post_stripe_event @event
    end

    assert_equal "past_due", @org.reload.subscription_status
    assert_not_nil StripeEvent.find_by!(stripe_event_id: "evt_hook").processed_at
  end

  test "a bad signature is a 400 and stores nothing" do
    assert_no_difference "StripeEvent.count" do
      assert_no_enqueued_jobs do
        post_stripe_event @event, signature: "t=#{Time.now.to_i},v1=deadbeef"
      end
    end

    assert_response :bad_request
  end

  test "a signature made with another secret is refused" do
    post_stripe_event @event, secret: "whsec_other"

    assert_response :bad_request
    assert_equal 0, StripeEvent.count
  end

  test "a missing signature header is a 400" do
    post stripe_webhooks_path, params: @event.to_json, headers: { "Content-Type" => "application/json" }

    assert_response :bad_request
  end

  test "an expired timestamp is refused (replay protection)" do
    post_stripe_event @event, timestamp: 10.minutes.ago.to_i

    assert_response :bad_request
    assert_equal 0, StripeEvent.count
  end

  test "a signed body that is not JSON is a 400" do
    payload = "not json"
    post stripe_webhooks_path, params: payload, headers: { "Stripe-Signature" => stripe_signature(payload) }

    assert_response :bad_request
  end

  test "a tampered body is refused" do
    payload = @event.to_json
    post stripe_webhooks_path, params: payload.sub("in_test", "in_evil"), headers: { "Stripe-Signature" => stripe_signature(payload) }

    assert_response :bad_request
  end

  test "a duplicate event id answers 200 and is neither stored nor processed again" do
    perform_enqueued_jobs { post_stripe_event @event }
    audits = AuditEvent.count

    assert_no_enqueued_jobs do
      assert_no_difference "StripeEvent.count" do
        post_stripe_event @event
      end
    end

    assert_response :ok
    assert_equal audits, AuditEvent.count
  end

  test "a duplicate of an event whose job is lost is enqueued again once it has stalled" do
    post_stripe_event @event
    clear_enqueued_jobs

    assert_no_enqueued_jobs { post_stripe_event @event }

    StripeEvent.update_all(received_at: 5.minutes.ago)

    assert_enqueued_jobs 1, only: ProcessStripeEventJob do
      post_stripe_event @event
    end
    assert_response :ok
  end

  test "a body over one megabyte is refused with 413 before it is read" do
    huge = "x" * (StripeWebhooksController::MAX_BODY_BYTES + 1)

    post stripe_webhooks_path, params: huge, headers: { "Content-Type" => "application/json", "Stripe-Signature" => stripe_signature(huge) }

    assert_response :content_too_large
    assert_equal 0, StripeEvent.count
  end

  test "a signed payload without id or type is a 400, not a 500" do
    [ { "type" => "invoice.paid", "created" => 1 }, { "id" => "evt_1", "created" => 1 } ].each do |event|
      post_stripe_event event

      assert_response :bad_request
    end
  end

  test "requests are rate limited per IP" do
    limit = Rails.configuration.x.billing.webhook_rate_limit
    limit.times { post_stripe_event @event }
    post_stripe_event @event

    assert_response :too_many_requests
  end

  private
    def with_forgery_protection
      original = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      yield
    ensure
      ActionController::Base.allow_forgery_protection = original
    end

    def post_stripe_event(event, secret: nil, **options)
      return super(event, **options) unless secret

      payload = event.to_json
      post stripe_webhooks_path, params: payload, headers: { "Stripe-Signature" => stripe_signature(payload, secret:) }
    end
end

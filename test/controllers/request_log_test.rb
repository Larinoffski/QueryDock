require "test_helper"

class RequestLogTest < ActionDispatch::IntegrationTest
  test "the instrumentation payload carries the request id for Lograge" do
    payload = nil
    subscriber = ActiveSupport::Notifications.subscribe("process_action.action_controller") { |event| payload = event.payload }

    get root_path, headers: { "X-Request-Id" => "req-123" }

    assert_equal "req-123", payload[:request_id]
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "the bearer key never reaches the logged parameters or the log line" do
    token = ApiKeyTestHelper::TOKENS[:acme]
    payload = nil
    subscriber = ActiveSupport::Notifications.subscribe("process_action.action_controller") { |event| payload = event.payload }

    get "/v1/results", params: { source: "google", query: "tea" }, headers: { "Authorization" => "Bearer #{token}" }

    assert_response :success
    assert_equal "[FILTERED]", payload[:params]["query"]
    assert_not_includes Rails.application.config.lograge.custom_options.call(Struct.new(:payload).new(payload)).to_s, token
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end
end

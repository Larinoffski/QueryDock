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
end

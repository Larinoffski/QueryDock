require "test_helper"

# Tenant isolation of the live dashboard: the stream names are signed, so a client can only
# subscribe to the stream of an organization whose page it was served (ADR 0033).
class DashboardStreamTest < ActionCable::Channel::TestCase
  tests Turbo::StreamsChannel

  test "subscribes to a correctly signed stream name" do
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ organizations(:acme), :dashboard, :en ])

    assert_predicate subscription, :confirmed?
    assert_has_stream "#{organizations(:acme).to_gid_param}:dashboard:en"
  end

  test "rejects an unsigned stream name for another organization" do
    subscribe signed_stream_name: "#{organizations(:globex).to_gid_param}:dashboard:en"

    assert_predicate subscription, :rejected?
  end

  test "rejects a tampered signed stream name" do
    signed = Turbo::StreamsChannel.signed_stream_name([ organizations(:acme), :dashboard, :en ])
    other = Turbo::StreamsChannel.signed_stream_name([ organizations(:globex), :dashboard, :en ])
    subscribe signed_stream_name: "#{other.split("--").first}--#{signed.split("--").last}"

    assert_predicate subscription, :rejected?
  end
end

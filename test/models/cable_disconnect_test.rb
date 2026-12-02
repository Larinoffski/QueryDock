require "test_helper"

# Open live pages are closed when the session ends or the membership is removed.
class CableDisconnectTest < ActiveSupport::TestCase
  class FakeRemoteConnections
    attr_reader :disconnected

    def initialize = @disconnected = []

    def where(current_user:)
      disconnected = @disconnected
      Object.new.tap { |remote| remote.define_singleton_method(:disconnect) { disconnected << current_user } }
    end
  end

  def record_disconnects(&)
    fake = FakeRemoteConnections.new
    with_class_method(ActionCable.server, :remote_connections, -> { fake }, &)
    fake.disconnected
  end

  test "destroying a session disconnects the user" do
    session = users(:alice).sessions.create!

    assert_equal [ users(:alice) ], record_disconnects { session.destroy! }
  end

  test "removing a membership disconnects the removed user" do
    assert_equal [ users(:carol) ], record_disconnects { memberships(:carol_acme).destroy! }
  end

  test "pruning idle sessions disconnects their users" do
    users(:alice).sessions.create!.update_columns(updated_at: 31.days.ago)

    assert_equal [ users(:alice) ], record_disconnects { PruneStaleSessionsJob.perform_now }
  end

  test "a failing cable server never breaks the session destroy" do
    session = users(:alice).sessions.create!

    with_class_method(ActionCable.server, :remote_connections, -> { raise "cable down" }) do
      assert session.destroy!
    end
  end
end

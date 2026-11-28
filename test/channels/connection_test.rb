require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  test "rejects a connection without a session" do
    assert_reject_connection { connect }
  end

  test "connects with a signed session cookie" do
    session = users(:alice).sessions.create!
    cookies.signed[:session_id] = session.id

    connect

    assert_equal users(:alice), connection.current_user
  end
end

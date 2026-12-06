require "test_helper"

class AdminConstraintTest < ActiveSupport::TestCase
  test "matches only a session of a platform admin" do
    constraint = AdminConstraint.new

    assert constraint.matches?(request_for(users(:staff).sessions.create!))
    assert_not constraint.matches?(request_for(users(:alice).sessions.create!))
    assert_not constraint.matches?(request_for(nil))
  end

  test "a destroyed session no longer matches" do
    session = users(:staff).sessions.create!
    request = request_for(session)
    session.destroy!

    assert_not AdminConstraint.new.matches?(request)
  end

  private
    def request_for(session)
      jar = ActionDispatch::TestRequest.create.cookie_jar
      jar.signed[:session_id] = session.id if session
      ActionDispatch::TestRequest.create("HTTP_COOKIE" => ("session_id=#{jar[:session_id]}" if session))
    end
end

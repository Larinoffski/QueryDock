require "test_helper"

class SessionFixationTest < ActionController::TestCase
  tests SessionsController

  test "sign-in resets the Rails session but keeps the return-to URL" do
    session[:planted] = "attacker"
    session[:return_to_after_authenticating] = "http://test.host/members"

    post :create, params: { email_address: users(:alice).email_address, password: SessionTestHelper::PASSWORD }

    assert_nil session[:planted]
    assert_redirected_to "http://test.host/members"
  end

  test "sign-out resets the Rails session" do
    record = users(:alice).sessions.create!
    cookies.signed[:session_id] = record.id
    session[:organization_id] = organizations(:acme).id

    delete :destroy

    assert_nil session[:organization_id]
    assert_not Session.exists?(record.id)
  end
end

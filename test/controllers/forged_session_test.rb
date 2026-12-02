require "test_helper"

class ForgedSessionTest < ActionController::TestCase
  tests MembershipsController

  test "a foreign organization id in the session falls back to the user's own organization" do
    cookies.signed[:session_id] = users(:alice).sessions.create!.id
    session[:organization_id] = organizations(:globex).id

    get :index

    assert_response :success
    assert_select "h1", /Acme/
    assert_equal organizations(:acme).id, session[:organization_id]
    assert_select "td", text: "dave@example.com", count: 0
  end
end

require "application_system_test_case"

class PlaygroundTest < ApplicationSystemTestCase
  test "a search shows results, the raw JSON and the curl command, and is billed" do
    sign_in users(:alice)
    visit playground_path

    assert_text "count against your monthly quota"
    fill_in "Query", with: "coffee beans"
    select "Bing", from: "Engine"
    click_button "Search"

    assert_selector "#playground-result", text: "Organic results"
    assert_selector "#playground-result", text: "Related questions"
    assert_equal [ 1, "bing" ], [ Usage.count(organizations(:acme)), Search.order(:id).last.engine ]
  end

  test "the raw JSON is collapsible and the curl command can be copied" do
    sign_in users(:alice)
    visit playground_path
    fill_in "Query", with: "coffee beans"
    click_button "Search"

    assert_selector "#playground-result", text: "Organic results"
    assert_no_selector "#raw-json", visible: :visible
    click_button "Raw JSON"

    assert_selector "#raw-json", text: "\"organic_results\""

    within("#playground-result") do
      assert_text "curl -H \"Authorization: Bearer $QUERYDOCK_KEY\""
      click_button "Copy"

      assert_button "Copied!"
    end
  end

  test "an exhausted free quota is explained" do
    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 100)
    sign_in users(:alice)
    visit playground_path

    fill_in "Query", with: "coffee"
    click_button "Search"

    assert_selector "#playground-error", text: "monthly quota of 100 searches"
  end

  private
    def sign_in(user)
      visit new_session_path
      fill_in "Email address", with: user.email_address
      fill_in "Password", with: SessionTestHelper::PASSWORD
      click_button "Sign in"

      assert_selector "h1", text: "Dashboard"
    end
end

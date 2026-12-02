require "application_system_test_case"

class DashboardTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include ApiKeyTestHelper

  setup do
    # Run the throttled refresh job when it is enqueued (the test adapter would only record it).
    @adapter = ActiveJob::Base.queue_adapter
    @adapter.perform_enqueued_jobs = true
    @adapter.perform_enqueued_at_jobs = true
  end

  teardown do
    @adapter.perform_enqueued_jobs = false
    @adapter.perform_enqueued_at_jobs = false
  end

  test "the counter and the latest searches update live after an API search" do
    sign_in users(:alice)
    visit dashboard_path

    assert_selector "#usage-count", text: "0 of 100 this month"
    assert_text "No searches yet"
    assert_selector "turbo-cable-stream-source[connected]", visible: :all

    api_search "espresso machines"

    assert_selector "#usage-count", text: "1 of 100 this month"
    assert_selector "#searches-today", text: "1"
    assert_selector "#recent_searches", text: "espresso machines"
  end

  test "every further search updates the counter and prepends its row" do
    sign_in users(:alice)
    visit dashboard_path

    assert_selector "turbo-cable-stream-source[connected]", visible: :all
    api_search "espresso machines"

    assert_selector "#usage-count", text: "1 of 100 this month"

    # A search inside the same window would be coalesced: open the window.
    Usage.redis.call("DEL", DashboardRefreshJob.lock_key(organizations(:acme).id))
    api_search "second query"

    assert_selector "#usage-count", text: "2 of 100 this month"
    assert_selector "#recent_searches tr:first-child", text: "second query"
  end

  test "searches of another organization never show up" do
    sign_in users(:alice)
    visit dashboard_path

    assert_selector "turbo-cable-stream-source[connected]", visible: :all

    api_search "globex secret", key: :globex
    api_search "acme visible"

    assert_selector "#recent_searches", text: "acme visible"
    assert_no_text "globex secret"
    assert_selector "#usage-count", text: "1 of 100 this month"
  end

  test "the language switch translates the dashboard" do
    sign_in users(:alice)
    visit dashboard_path

    assert_selector "h1", text: "Dashboard"

    within("header") { click_link "ES" }

    assert_selector "h1", text: "Panel"
    assert_text "Búsquedas este mes"

    within("header") { click_link "EN" }

    assert_selector "h1", text: "Dashboard"
  end

  private
    def api_search(query, key: :acme)
      uri = URI("#{Capybara.current_session.server_url}/api/v1/search")
      uri.query = URI.encode_www_form(engine: "google", q: query)
      response = Net::HTTP.get_response(uri, bearer(key))

      assert_equal "200", response.code
    end

    def sign_in(user)
      visit new_session_path
      fill_in "Email address", with: user.email_address
      fill_in "Password", with: SessionTestHelper::PASSWORD
      click_button "Sign in"

      assert_selector "h1", text: "Dashboard"
    end
end

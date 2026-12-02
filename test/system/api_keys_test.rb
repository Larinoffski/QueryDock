require "application_system_test_case"

class ApiKeysTest < ApplicationSystemTestCase
  test "create, reveal once, copy and revoke an API key" do
    sign_in users(:alice)
    visit api_keys_path

    click_link "Create API key"
    secret = nil
    within("dialog") do
      fill_in "Name", with: "Staging backend"
      click_button "Create key"

      assert_text "Copy your API key now"
      secret = find_by_id("new-api-key-secret").value
      click_button "Copy"

      assert_button "Copied!"
      click_button "Done"
    end

    assert_no_selector "dialog[open]"
    assert_selector "#api_keys tr", text: "Staging backend"
    page.refresh

    assert_selector "#api_keys tr", text: "Staging backend"
    assert_match(/\Ask_[A-Za-z0-9]{40}\z/, secret)
    assert_no_text secret
    assert_not_includes page.html, secret
  end

  test "revoking asks for confirmation and marks the key revoked" do
    sign_in users(:alice)
    visit api_keys_path

    row = find("#api_keys tr", text: "Production")
    accept_confirm { within(row) { click_button "Revoke" } }

    assert_selector "#api_keys tr", text: /Production.*Revoked/m
    assert_predicate api_keys(:acme).reload, :revoked?
  end

  test "members see the keys but no way to create or revoke" do
    sign_in users(:carol)
    visit api_keys_path

    assert_selector "#api_keys tr", text: "Production"
    assert_no_link "Create API key"
    assert_no_button "Revoke"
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

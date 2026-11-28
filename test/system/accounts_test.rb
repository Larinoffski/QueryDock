require "application_system_test_case"

class AccountsTest < ApplicationSystemTestCase
  test "sign up creates an account and organization, then sign out and back in" do
    visit new_registration_path
    fill_in "Name", with: "Eve Example"
    fill_in "Email address", with: "eve@example.com"
    fill_in "Password", with: "password1234", match: :prefer_exact
    fill_in "Password confirmation", with: "password1234"
    fill_in "Organization name", with: "Eve Inc"
    click_button "Sign up"

    assert_text "Welcome to QueryDock."
    assert_selector "h1", text: "Dashboard"
    assert_text "Usage and activity of Eve Inc"

    click_button "Open user menu"
    click_button "Sign out"

    assert_selector "h1", text: "Sign in"

    fill_in "Email address", with: "eve@example.com"
    fill_in "Password", with: "password1234"
    click_button "Sign in"

    assert_selector "h1", text: "Dashboard"
    assert_text "Eve Inc"
  end

  test "an owner invites someone who signs up from the link and joins the organization" do
    sign_in users(:alice)
    visit members_path
    fill_in "Email address", with: "newbie@example.com"
    click_button "Create invitation"

    link = find("code").text
    click_button "Open user menu"
    click_button "Sign out"

    visit link

    assert_text "Join Acme"
    within("main") { click_link "Sign up" }
    fill_in "Name", with: "Newbie"
    fill_in "Password", with: "password1234", match: :prefer_exact
    fill_in "Password confirmation", with: "password1234"
    click_button "Sign up"

    assert_selector "h1", text: "Dashboard"
    visit members_path

    assert_selector "h1", text: "Members of Acme"
    assert_text "newbie@example.com"
  end

  test "an owner changes a member's role and the organization switcher changes organization" do
    organizations(:globex).memberships.create!(user: users(:alice), role: :member)
    sign_in users(:alice)
    visit members_path

    within "#membership_#{memberships(:carol_acme).id}" do
      select "Admin", from: "Role"
      click_button "Change"
    end

    assert_text "Role updated."

    select "Globex", from: "Organization"

    assert_text "Usage and activity of Globex"
  end

  test "language preference from settings translates the app" do
    sign_in users(:alice)
    visit edit_settings_path
    select "Español", from: "Language"
    click_button "Save"

    assert_text "Ajustes guardados."
    assert_selector "h1", text: "Tus ajustes"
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

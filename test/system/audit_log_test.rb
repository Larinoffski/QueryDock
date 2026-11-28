require "application_system_test_case"

class AuditLogTest < ApplicationSystemTestCase
  test "filter by action and page through the log without leaving the page" do
    30.times do |i|
      AuditEvent.insert!({ organization_id: organizations(:acme).id, actor_id: users(:bob).id, action: "user.signed_in",
                           metadata: {}, ip: "198.51.100.#{i}", created_at: (i + 1).minutes.ago })
    end
    AuditEvent.insert!({ organization_id: organizations(:acme).id, actor_id: users(:alice).id, action: "api_key.revoked",
                         metadata: { name: "Old" }, ip: "203.0.113.9", created_at: 1.day.ago })
    sign_in users(:alice)
    visit audit_events_path

    assert_selector "tbody tr", count: 25
    within("nav[aria-label='Audit log pages']") { click_link "2" }

    assert_selector "tbody tr", count: AuditEvent.where(organization: organizations(:acme)).count - 25
    assert_current_path(/page=2/)

    page.go_back
    select "API key revoked", from: "Action"
    click_button "Filter"

    assert_selector "tbody tr", count: 1
    assert_text "name: Old"
    assert_current_path(/event_action=api_key.revoked/)

    select "Any", from: "Action"
    select "Bob Admin", from: "Actor"
    click_button "Filter"

    assert_selector "tbody tr", count: 25
    assert_no_text "name: Old"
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

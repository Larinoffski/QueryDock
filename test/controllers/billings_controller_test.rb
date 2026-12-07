require "test_helper"

class BillingsControllerTest < ActionDispatch::IntegrationTest
  test "requires sign in" do
    get billing_path

    assert_redirected_to new_session_path
  end

  test "free plan: plan, usage against the hard cap and an upgrade button for owners" do
    sign_in_as users(:alice)
    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 42)

    get billing_path

    assert_response :success
    assert_select "#billing-plan", "Free"
    assert_select "#billing-status", "No subscription"
    assert_select "#billing-usage", /42 of 250 included/
    assert_select "form[action=?]", billing_checkout_path
    assert_select "form[action=?]", billing_portal_path, count: 0
  end

  test "pro plan: status, period end, overage and a manage button" do
    organization = organizations(:initech)
    organization.memberships.create!(user: users(:alice), role: :owner)
    sign_in_as users(:alice)
    patch current_organization_path, params: { organization_id: organization.id }
    Usage.redis.call("SET", Usage.organization_key(organization, Time.now.utc), 10_300)

    get billing_path

    assert_select "#billing-plan", "Pro"
    assert_select "#billing-status", "Active"
    assert_select "#billing-period-end", /#{organization.current_period_end.year}/
    assert_select "#billing-usage", /10,300 of 10,000 included/
    assert_select "#billing-overage", /300 searches over/
    assert_select "form[action=?]", billing_portal_path
    assert_select "form[action=?]", billing_checkout_path, count: 0
  end

  test "past due shows the end of the grace period" do
    organization = organizations(:initech)
    organization.update!(subscription_status: "past_due", past_due_since: 1.day.ago)
    organization.memberships.create!(user: users(:alice), role: :owner)
    sign_in_as users(:alice)
    patch current_organization_path, params: { organization_id: organization.id }

    get billing_path

    assert_select "#past-due-notice"
    assert_select "#billing-status", "Past due"
  end

  test "members see the page without buttons" do
    sign_in_as users(:carol)

    get billing_path

    assert_response :success
    assert_select "form[action=?]", billing_checkout_path, count: 0
    assert_select "p", /Only owners and admins/
  end

  test "checkout result banners" do
    sign_in_as users(:alice)

    get billing_path(checkout: "success")

    assert_select "#checkout-result", /Thank you/

    get billing_path(checkout: "cancelled")

    assert_select "#checkout-result", /cancelled/
  end

  test "is translated" do
    sign_in_as users(:alice)

    get billing_path(locale: "es")

    assert_select "#billing-plan", "Gratis"
    assert_select "h1", /Facturación de Acme/
  end

  test "the navigation links to billing" do
    sign_in_as users(:alice)

    get members_path

    assert_select "nav a[href=?]", billing_path
  end
end

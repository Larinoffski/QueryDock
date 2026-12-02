require "test_helper"

class Billing::PortalsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @organization = organizations(:initech)
    @organization.memberships.create!(user: users(:alice), role: :owner)
    @organization.memberships.create!(user: users(:carol), role: :member)
  end

  def sign_in_to_initech(user)
    sign_in_as user
    patch current_organization_path, params: { organization_id: @organization.id }
  end

  test "requires sign in" do
    post billing_portal_path

    assert_redirected_to new_session_path
  end

  test "an owner is redirected to the Stripe Customer Portal" do
    sign_in_to_initech users(:alice)

    post billing_portal_path

    assert_response :see_other
    assert_match %r{\Ahttps://}, response.location
    assert_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/billing_portal/sessions" do |request|
      body = Rack::Utils.parse_nested_query(request.body)
      body["customer"] == "cus_initech" && body["return_url"] == billing_url
    end
  end

  test "a member is forbidden" do
    sign_in_to_initech users(:carol)

    post billing_portal_path

    assert_response :forbidden
    assert_not_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/billing_portal/sessions"
  end

  test "an organization without a Stripe customer is sent to the billing page" do
    sign_in_as users(:alice)

    post billing_portal_path

    assert_redirected_to billing_path
    assert_equal I18n.t("billing.portals.create.no_customer"), flash[:alert]
  end

  test "a Stripe error goes back to the billing page" do
    sign_in_to_initech users(:alice)

    with_class_method(Stripe::BillingPortal::Session, :create, ->(*) { raise Stripe::APIConnectionError, "down" }) do
      post billing_portal_path
    end

    assert_redirected_to billing_path
    assert_equal I18n.t("billing.stripe_error"), flash[:alert]
  end
end

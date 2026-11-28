require "test_helper"

class Billing::CheckoutsControllerTest < ActionDispatch::IntegrationTest
  test "requires sign in" do
    post billing_checkout_path

    assert_redirected_to new_session_path
  end

  test "an owner is redirected to the Stripe-hosted checkout page, and the customer is created" do
    sign_in_as users(:alice)

    assert_difference "AuditEvent.where(action: 'billing.checkout_started').count", 1 do
      post billing_checkout_path
    end

    assert_response :see_other
    assert_match %r{\Ahttps://checkout\.stripe\.com/}, response.location
    organization = organizations(:acme).reload

    assert_predicate organization.stripe_customer_id, :present?
    assert_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/checkout/sessions" do |request|
      body = Rack::Utils.parse_nested_query(request.body)
      body["success_url"] == billing_url(checkout: "success") && body["cancel_url"] == billing_url(checkout: "cancelled") &&
        body["customer"] == organization.stripe_customer_id && body["client_reference_id"] == organization.id.to_s
    end
  end

  test "an admin may start checkout" do
    sign_in_as users(:bob)

    post billing_checkout_path

    assert_response :see_other
  end

  test "a member is forbidden and nothing is sent to Stripe" do
    sign_in_as users(:carol)

    post billing_checkout_path

    assert_response :forbidden
    assert_not_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/checkout/sessions"
  end

  test "an organization that is already pro is sent back to the billing page" do
    organization = organizations(:initech)
    organization.memberships.create!(user: users(:alice), role: :owner)
    sign_in_as users(:alice)
    patch current_organization_path, params: { organization_id: organization.id }

    post billing_checkout_path

    assert_redirected_to billing_path
    assert_not_requested :post, "#{ENV.fetch('STRIPE_API_BASE')}/v1/checkout/sessions"
  end

  test "a Stripe error goes back to the billing page with a message" do
    sign_in_as users(:alice)

    with_class_method(Stripe::Checkout::Session, :create, ->(*) { raise Stripe::APIConnectionError, "down" }) do
      post billing_checkout_path
    end

    assert_redirected_to billing_path
    assert_equal I18n.t("billing.stripe_error"), flash[:alert]
  end
end

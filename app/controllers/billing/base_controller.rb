# Hosted Stripe pages (Checkout, Customer Portal): owners and admins send the browser there with
# a redirect. Stripe errors go back to the billing page with a message.
module Billing
  class BaseController < ApplicationController
    before_action :require_organization
    require_role :admin

    rescue_from Stripe::StripeError, with: :stripe_failed

    private
      def redirect_to_stripe(session)
        redirect_to session.url, allow_other_host: true, status: :see_other
      end

      def stripe_failed(error)
        Rails.logger.error("Stripe request failed: #{error.class}: #{error.message}")
        redirect_to billing_path, alert: t("billing.stripe_error")
      end
  end
end

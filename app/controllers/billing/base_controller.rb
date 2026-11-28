# Hosted Stripe pages (Checkout, Customer Portal): owners and admins send the browser there with
# a redirect. Stripe errors go back to the billing page with a message.
module Billing
  class BaseController < ApplicationController
    before_action :require_organization
    require_role :admin

    # Where the browser may be sent. Development and test use stripe-mock, whose URLs are fake.
    STRIPE_HOSTS = %w[ checkout.stripe.com billing.stripe.com ].freeze

    rescue_from Stripe::StripeError, with: :stripe_failed

    private
      def redirect_to_stripe(session)
        raise Stripe::StripeError, "unexpected redirect URL" unless stripe_url?(session.url)

        redirect_to session.url, allow_other_host: true, status: :see_other
      end

      def stripe_url?(url)
        return true if Rails.env.local?

        uri = URI.parse(url.to_s)
        uri.scheme == "https" && STRIPE_HOSTS.include?(uri.host)
      rescue URI::InvalidURIError
        false
      end

      def stripe_failed(error)
        Rails.logger.error("Stripe request failed: #{error.class}: #{error.message}")
        redirect_to billing_path, alert: t("billing.stripe_error")
      end
  end
end

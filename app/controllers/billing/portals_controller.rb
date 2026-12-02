# POST /billing/portal: opens the Stripe Customer Portal (payment method, invoices, cancel).
module Billing
  class PortalsController < BaseController
    def create
      organization = Current.organization
      return redirect_to billing_path, alert: t(".no_customer") unless organization.stripe_customer_id

      redirect_to_stripe organization.portal_session(return_url: billing_url)
    end
  end
end

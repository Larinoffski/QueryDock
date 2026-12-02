# POST /billing/checkout: starts a Stripe Checkout Session for the pro plan and redirects to it.
module Billing
  class CheckoutsController < BaseController
    def create
      organization = Current.organization
      session = organization.checkout_session(
        success_url: billing_url(checkout: "success"), cancel_url: billing_url(checkout: "cancelled"), email: Current.user.email_address
      )
      AuditEvent.record("billing.checkout_started", subject: organization, metadata: { checkout_session: session.id })
      redirect_to_stripe session
    rescue Organization::AlreadySubscribed
      redirect_to billing_path, alert: t(".already_subscribed")
    end
  end
end

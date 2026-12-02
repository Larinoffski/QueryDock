# GET /billing: plan, subscription status and usage of the current organization. The buttons
# (upgrade, manage) go to Stripe-hosted pages through Billing::CheckoutsController and
# Billing::PortalsController.
class BillingsController < ApplicationController
  before_action :require_organization

  def show
    @organization = Current.organization
    @usage = Usage.count(@organization)
  end
end

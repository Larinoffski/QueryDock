# The organization switcher: only organizations the user belongs to can be chosen (others are 404).
class CurrentOrganizationsController < ApplicationController
  def update
    organization = Current.user.organizations.find(params[:organization_id])
    session[:organization_id] = organization.id
    redirect_to dashboard_path, status: :see_other
  end
end

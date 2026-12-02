# Fills Current with the request origin and, for a signed-in user, the current organization:
# the one kept in the session if the user is still a member, otherwise their oldest membership.
module OrganizationContext
  extend ActiveSupport::Concern

  included do
    before_action :set_request_origin, :set_current_organization
  end

  private
    def set_request_origin
      Current.ip_address = request.remote_ip
      Current.user_agent = request.user_agent
    end

    def set_current_organization
      return unless authenticated?

      memberships = Current.user.memberships.includes(:organization)
      membership = memberships.find_by(organization_id: session[:organization_id]) || memberships.order(:id).first
      Current.membership = membership
      Current.organization = membership&.organization
      session[:organization_id] = Current.organization&.id
    end

    def require_organization
      redirect_to new_organization_path unless Current.organization
    end
end

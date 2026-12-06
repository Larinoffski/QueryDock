# Role checks without a policy gem: `require_role :admin` allows admins and owners of the current
# organization (roles ascend member < admin < owner) and answers 403 to everyone else.
module RoleAuthorization
  extend ActiveSupport::Concern

  class_methods do
    def require_role(role, **options)
      before_action(**options) { forbid unless Current.membership&.at_least?(role) }
    end
  end

  private
    def forbid
      render "errors/forbidden", status: :forbidden
    end
end

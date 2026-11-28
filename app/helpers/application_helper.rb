module ApplicationHelper
  # Roles a membership can be switched to by the signed-in member: admins cannot grant ownership.
  def role_options(membership)
    roles = Current.membership.owner? ? Membership::ROLES : Membership::ROLES - [ "owner" ]
    options_for_select(roles.map { |role| [ t("memberships.roles.#{role}"), role ] }, membership.role)
  end
end

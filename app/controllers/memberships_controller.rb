class MembershipsController < ApplicationController
  before_action :require_organization
  before_action :set_membership, only: %i[ update destroy ]
  require_role :admin, only: %i[ update destroy ]

  def index
    @memberships = Current.organization.memberships.includes(:user).order(:id)
    @invitations = Current.organization.invitations.pending.order(:id) if Current.membership.admin_or_owner?
    @invitation = Invitation.new
  end

  def update
    new_role = params.expect(membership: [ :role ])[:role]
    return forbid unless @membership.manageable_by?(Current.membership, new_role)

    old_role = @membership.role
    updated = Membership.transaction do
      @membership.update(role: new_role) && AuditEvent.record("membership.role_changed", subject: @membership, metadata: { email: @membership.user.email_address, from: old_role, to: @membership.role })
    end
    if updated
      redirect_to members_path, notice: t(".updated")
    else
      redirect_to members_path, alert: @membership.errors.full_messages.to_sentence
    end
  end

  def destroy
    return forbid unless @membership.manageable_by?(Current.membership)

    removed = Membership.transaction do
      @membership.destroy && AuditEvent.record("membership.removed", subject: @membership, metadata: { email: @membership.user.email_address, role: @membership.role })
    end
    if removed
      redirect_to members_path, notice: t(".removed"), status: :see_other
    else
      redirect_to members_path, alert: @membership.errors.full_messages.to_sentence, status: :see_other
    end
  end

  private
    def set_membership
      @membership = Current.organization.memberships.find(params[:id])
    end
end

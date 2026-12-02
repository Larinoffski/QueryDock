# Creating an invitation shows its signed link on the members page; nothing is emailed.
class InvitationsController < ApplicationController
  before_action :require_organization
  before_action :set_invitation, only: :destroy
  require_role :admin

  def create
    @invitation = Current.organization.invitations.new(invitation_params.merge(invited_by: Current.user))
    if save_and_audit
      redirect_to members_path, notice: t(".created")
    else
      @memberships = Current.organization.memberships.includes(:user).order(:id)
      @invitations = Current.organization.invitations.pending.order(:id)
      render "memberships/index", status: :unprocessable_entity
    end
  end

  def destroy
    @invitation.destroy!
    redirect_to members_path, notice: t(".revoked"), status: :see_other
  end

  private
    def save_and_audit
      Invitation.transaction do
        @invitation.save && AuditEvent.record("invitation.created", subject: @invitation, metadata: { email: @invitation.email, role: @invitation.role })
      end
    end

    def set_invitation
      @invitation = Current.organization.invitations.pending.find(params[:id])
    end

    def invitation_params
      params.expect(invitation: [ :email, :role ])
    end
end

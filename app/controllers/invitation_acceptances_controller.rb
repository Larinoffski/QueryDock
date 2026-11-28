# Opened from an invitation link. Signed-in users join with one click; others sign up (or sign in) first.
class InvitationAcceptancesController < ApplicationController
  allow_unauthenticated_access
  before_action :set_invitation

  def show
    session[:return_to_after_authenticating] = request.url unless authenticated?
  end

  def create
    return redirect_to invitation_acceptance_path(params[:token]) unless authenticated?

    membership = @invitation.accept!(Current.user)
    session[:organization_id] = membership.organization_id
    Current.organization = membership.organization
    AuditEvent.record("invitation.accepted", subject: @invitation, metadata: { email: Current.user.email_address })
    redirect_to members_path, notice: t(".joined", organization: membership.organization.name)
  end

  private
    def set_invitation
      @invitation = Invitation.find_by_token(params[:token])
      render :invalid, status: :not_found unless @invitation
    end
end

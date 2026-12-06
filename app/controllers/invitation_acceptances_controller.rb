# Opened from an invitation link. Signed-in users join with one click; others sign up (or sign in) first.
# An invitation only works for the email address it was sent to.
class InvitationAcceptancesController < ApplicationController
  allow_unauthenticated_access
  before_action :set_invitation

  def show
    if !authenticated?
      session[:return_to_after_authenticating] = request.url
    elsif !@invitation.email_matches?(Current.user)
      render :mismatch, status: :forbidden
    end
  end

  def create
    return redirect_to invitation_acceptance_path(params[:token]) unless authenticated?

    membership = @invitation.accept!(Current.user)
    session[:organization_id] = membership.organization_id
    redirect_to members_path, notice: t(".joined", organization: membership.organization.name)
  rescue Invitation::EmailMismatch
    render :mismatch, status: :forbidden
  rescue Invitation::AlreadyAccepted
    render :invalid, status: :not_found
  rescue Invitation::Deactivated
    render "errors/forbidden", status: :forbidden
  end

  private
    def set_invitation
      @invitation = Invitation.find_by_token(params[:token])
      render :invalid, status: :not_found unless @invitation
    end
end

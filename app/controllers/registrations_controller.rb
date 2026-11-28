class RegistrationsController < ApplicationController
  allow_unauthenticated_access
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_registration_path, alert: t("registrations.create.throttled") }
  before_action :redirect_signed_in
  before_action :set_invitation

  def new
    @user = User.new(email_address: @invitation&.email)
  end

  def create
    @user = User.sign_up(user_params, organization_name: params[:organization_name], invitation: @invitation)
    if @user.persisted?
      start_new_session_for @user
      set_current_organization
      record_sign_up
      session.delete(:return_to_after_authenticating) if @invitation # it points at the invitation just used
      redirect_to after_authentication_url, notice: t(".welcome")
    else
      render :new, status: :unprocessable_entity
    end
  end

  private
    def user_params
      params.expect(user: [ :name, :email_address, :password, :password_confirmation ])
    end

    def redirect_signed_in
      redirect_to members_path if authenticated?
    end

    def set_invitation
      @invitation = Invitation.find_by_token(params[:invitation_token]) if params[:invitation_token].present?
    end

    def record_sign_up
      AuditEvent.record("user.signed_up", subject: @user)
      AuditEvent.record("organization.created", subject: @user.registered_organization) if @user.registered_organization
      AuditEvent.record("invitation.accepted", subject: @invitation, metadata: { email: @user.email_address }) if @invitation
    end
end

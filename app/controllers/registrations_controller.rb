class RegistrationsController < ApplicationController
  allow_unauthenticated_access
  rate_limit to: 10, within: 3.minutes, store: RateLimitStore.new(fail_closed: true), only: :create, with: -> { redirect_to new_registration_path, alert: t("registrations.create.throttled") }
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
      session.delete(:return_to_after_authenticating) if @invitation # it points at the invitation just used
      redirect_to after_authentication_url, notice: t(".welcome")
    else
      render :new, status: :unprocessable_entity
    end
  end

  private
    # With an invitation the email is the invited one and cannot be changed.
    def user_params
      permitted = params.expect(user: [ :name, :email_address, :password, :password_confirmation ])
      @invitation ? permitted.merge(email_address: @invitation.email) : permitted
    end

    def redirect_signed_in
      redirect_to dashboard_path if authenticated?
    end

    def set_invitation
      @invitation = Invitation.find_by_token(params[:invitation_token]) if params[:invitation_token].present?
    end
end

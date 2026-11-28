class PasswordsController < ApplicationController
  allow_unauthenticated_access
  before_action :set_user_by_token, only: %i[ edit update ]
  rate_limit to: 10, within: 3.minutes, store: RateLimitStore.new(fail_closed: true), only: :create, with: -> { redirect_to new_password_path, alert: t("passwords.create.throttled") }
  rate_limit to: 10, within: 15.minutes, store: RateLimitStore.new(fail_closed: true), only: :create, name: "email", by: -> { params[:email_address].to_s.strip.downcase.presence || request.remote_ip },
    with: -> { redirect_to new_password_path, alert: t("passwords.create.throttled") }

  def new
  end

  def create
    if (user = User.find_by(email_address: params[:email_address])) && !user.password_sign_in_allowed?
      redirect_to new_sso_path(email_address: user.email_address), alert: t("sso.password_refused")
      return
    end

    if user
      PasswordsMailer.reset(user).deliver_later
      AuditEvent.record("user.password_reset_requested", subject: user, organization: user.default_organization, actor: nil)
    end

    redirect_to new_session_path, notice: t(".sent")
  end

  def edit
  end

  def update
    return redirect_to new_sso_path(email_address: @user.email_address), alert: t("sso.password_refused") unless @user.password_sign_in_allowed?

    if @user.update(params.permit(:password, :password_confirmation))
      @user.sessions.destroy_all
      AuditEvent.record("user.password_reset_completed", subject: @user, organization: @user.default_organization, actor: nil)
      redirect_to new_session_path, notice: t(".reset")
    else
      redirect_to edit_password_path(params[:token]), alert: t(".mismatch")
    end
  end

  private
    def set_user_by_token
      @user = User.find_by_password_reset_token!(params[:token])
    rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
      redirect_to new_password_path, alert: t("passwords.invalid_token")
    end
end

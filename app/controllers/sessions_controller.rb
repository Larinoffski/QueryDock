class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: t("sessions.create.throttled") }

  def new
  end

  def create
    if user = User.authenticate_by(params.permit(:email_address, :password))
      start_new_session_for user
      set_current_organization
      AuditEvent.record("user.signed_in", subject: user)
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: t(".invalid")
    end
  end

  def destroy
    AuditEvent.record("user.signed_out", subject: Current.user)
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end

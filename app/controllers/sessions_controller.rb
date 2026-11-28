class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, store: RateLimitStore.new(fail_closed: true), only: :create, with: -> { redirect_to new_session_path, alert: t("sessions.create.throttled") }
  rate_limit to: 10, within: 15.minutes, store: RateLimitStore.new(fail_closed: true), only: :create, name: "email", by: -> { params[:email_address].to_s.strip.downcase.presence || request.remote_ip },
    with: -> { redirect_to new_session_path, alert: t("sessions.create.throttled") }

  def new
  end

  def create
    if user = User.authenticate_by(params.permit(:email_address, :password))
      start_new_session_for user
      set_current_organization
      AuditEvent.record("user.signed_in", subject: user)
      redirect_to after_authentication_url
    else
      record_failed_sign_in
      redirect_to new_session_path, alert: t(".invalid")
    end
  end

  def destroy
    AuditEvent.record("user.signed_out", subject: Current.user)
    terminate_session
    redirect_to new_session_path, status: :see_other
  end

  private
    # Never records the password. The email is what was typed, known or not.
    def record_failed_sign_in
      email = params[:email_address].to_s.strip.downcase.first(255)
      AuditEvent.record("user.sign_in_failed", metadata: { email: email }, organization: User.find_by(email_address: email)&.default_organization, actor: nil)
    end
end

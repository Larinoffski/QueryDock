module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :authenticated?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated?
      resume_session
    end

    def require_authentication
      resume_session || request_authentication
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    # Sessions idle for more than Session::IDLE_TIMEOUT are rejected; activity is recorded hourly
    # and renews the cookie.
    def find_session_by_cookie
      session_id = cookies.signed[:session_id] or return
      record = Session.active.find_by(id: session_id) or return
      set_session_cookie(record) if record.touch_activity
      record
    end

    def set_session_cookie(record)
      cookies.signed[:session_id] = { value: record.id, httponly: true, same_site: :lax, expires: Session::IDLE_TIMEOUT.from_now }
    end

    def request_authentication
      session[:return_to_after_authenticating] = request.url
      redirect_to new_session_path
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || dashboard_url
    end

    # The Rails session is reset on sign-in (session fixation); only the return-to URL is carried over.
    def start_new_session_for(user)
      return_to = session[:return_to_after_authenticating]
      reset_session
      session[:return_to_after_authenticating] = return_to if return_to
      user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |record|
        Current.session = record
        set_session_cookie(record)
      end
    end

    def terminate_session
      Current.session.destroy
      reset_session
      cookies.delete(:session_id)
    end
end

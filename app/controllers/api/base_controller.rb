# Base of the JSON API: no sessions, cookies or CSRF. Authenticates an API key (Authorization:
# Bearer <key>, or the api_key query parameter) and renders every failure as
# { "error": { "code": "...", "message": "..." } } with the message in the Accept-Language locale.
module Api
  class BaseController < ActionController::API
    include Localizable

    # Errors are rendered inside the locale block (rescue_from would run after it ended).
    around_action :render_api_errors
    # Before authentication, so a flood of requests with bad or no keys is cut off too. The counters
    # live in Rails.cache (Redis outside tests), shared by all app processes.
    rate_limit to: Rails.configuration.x.api.ip_rate_limit, within: Rails.configuration.x.api.ip_rate_window,
      by: -> { request.remote_ip }, with: :ip_rate_limited, store: RateLimitStore.new, scope: "api-ip"
    before_action :authenticate_api_key

    private
      def render_api_errors
        yield
      rescue Api::Error => error
        render_error(error)
      rescue ActiveRecord::RecordNotFound
        render_error(Api::Error.new(:not_found))
      end

      # The API has no signed-in user, so no saved preference: params, then Accept-Language.
      def saved_user_locale = nil

      def authenticate_api_key
        api_key = ApiKey.authenticate(bearer_token || params[:api_key]) or raise Api::Error.new(:unauthorized)
        Current.api_key = api_key
        Current.organization = api_key.organization
        Current.ip_address = request.remote_ip
        Current.user_agent = request.user_agent
        api_key.touch_last_used
      end

      def bearer_token
        request.authorization.to_s[/\ABearer +(\S+)\z/i, 1]
      end

      def ip_rate_limited
        rate_limited(Rails.configuration.x.api.ip_rate_window)
      end

      def rate_limited(window)
        raise Api::Error.new(:rate_limited, headers: { "Retry-After" => window.to_i.to_s })
      end

      def require_scope(scope)
        raise Api::Error.new(:forbidden) unless Current.api_key.allows?(scope)
      end

      def render_error(error)
        error.headers.each { |name, value| response.set_header(name, value) }
        render json: { error: { code: error.code, message: error.translated_message } }, status: error.status
      end
  end
end

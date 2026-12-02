# Base of the SCIM 2.0 API (ADR 0037): no sessions, cookies or CSRF. Authenticates the organization's
# SCIM bearer token and renders every failure as a SCIM error (RFC 7644 section 3.12). Every query
# goes through the token's connection, so a token never reaches another organization.
module Scim
  module V2
    class BaseController < ActionController::API
      MEDIA_TYPE = "application/scim+json".freeze
      ERROR_SCHEMA = "urn:ietf:params:scim:api:messages:2.0:Error".freeze

      class ScimError < StandardError
        attr_reader :status, :scim_type, :headers

        def initialize(status, detail, scim_type: nil, headers: {})
          super(detail)
          @status = status
          @scim_type = scim_type
          @headers = headers
        end
      end

      # First, so that every later failure, rate limits included, is rendered as a SCIM error.
      around_action :render_scim_errors
      # Before authentication, so a flood of requests with bad tokens is cut off too; then per token.
      rate_limit to: Rails.configuration.x.sso.scim_rate_limit, within: 1.minute, by: -> { request.remote_ip },
        with: :rate_limited, store: RateLimitStore.new, scope: "scim-ip"
      rate_limit to: Rails.configuration.x.sso.scim_rate_limit, within: 1.minute, by: -> { SsoConnection.digest_token(bearer_token) },
        with: :rate_limited, store: RateLimitStore.new, scope: "scim-token"
      before_action :authenticate_scim

      private
        def render_scim_errors
          yield
        rescue ScimError => error
          render_error(error)
        rescue ActiveRecord::RecordNotFound
          render_error(ScimError.new(404, "Resource not found"))
        rescue SsoConnection::Provisioning::Conflict => error
          render_error(ScimError.new(409, error.message, scim_type: error.scim_type))
        rescue SsoConnection::Provisioning::Invalid, Scim::UserAttributes::InvalidPatch => error
          render_error(ScimError.new(400, error.message, scim_type: error.scim_type))
        rescue StandardError => error
          Rails.error.report(error, handled: true, severity: :error, context: { source: "scim" })
          render_error(ScimError.new(500, "Internal server error"))
        end

        def authenticate_scim
          @connection = SsoConnection.authenticate_scim(bearer_token) or raise ScimError.new(401, "Invalid or missing bearer token", headers: { "WWW-Authenticate" => "Bearer" })
          raise ScimError.new(403, "The organization's email domain is not verified") unless @connection.verified?

          Current.organization = @connection.organization
          Current.ip_address = request.remote_ip
          Current.user_agent = request.user_agent
        end

        def bearer_token
          request.authorization.to_s[/\ABearer +(\S+)\z/i, 1]
        end

        def rate_limited
          raise ScimError.new(429, "Too many requests", headers: { "Retry-After" => "60" })
        end

        # The request body as a Hash (application/scim+json is not parsed by Rails).
        def scim_body
          body = JSON.parse(request.raw_post)
          raise ScimError.new(400, "The request body must be a JSON object", scim_type: "invalidSyntax") unless body.is_a?(Hash)

          body
        rescue JSON::ParserError
          raise ScimError.new(400, "The request body is not valid JSON", scim_type: "invalidSyntax")
        end

        def render_scim(body, status: :ok)
          render json: body, status: status, content_type: MEDIA_TYPE
        end

        def render_error(error)
          error.headers.each { |name, value| response.set_header(name, value) }
          body = { schemas: [ ERROR_SCHEMA ], status: error.status.to_s, detail: error.message }
          body[:scimType] = error.scim_type if error.scim_type
          render_scim(body, status: error.status)
        end
    end
  end
end

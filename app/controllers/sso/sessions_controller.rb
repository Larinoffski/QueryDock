# Starts SP-initiated SAML sign-in: the email address picks the organization through its verified
# domain, then the browser goes to that organization's identity provider with an AuthnRequest.
module Sso
  class SessionsController < ApplicationController
    allow_unauthenticated_access
    rate_limit to: 10, within: 3.minutes, store: RateLimitStore.new(fail_closed: true), only: :create, with: -> { redirect_to new_sso_path, alert: t("sso.sessions.create.throttled") }

    def new
    end

    def create
      email = params[:email_address].to_s.strip.downcase
      connection = SsoConnection.for_email(email)
      if connection&.ready?
        # An interstitial page instead of a redirect: the Content-Security-Policy form-action
        # directive also covers redirects that follow a form submission, and the IdP is another origin.
        @identity_provider_url = connection.authn_request_url(sso_url_options, nonce: bind_browser)
      else
        redirect_to new_sso_path(email_address: email), alert: t(".unavailable")
      end
    end

    private
      # Ties the flow to this browser: the nonce is in the Redis record of the request and in a signed
      # cookie the ACS must see again (login CSRF). Over HTTPS the cookie is SameSite=None; Secure so
      # it also travels with the IdP's cross-site POST; over plain HTTP (local development) it is Lax,
      # which is enough there because localhost ports are the same site.
      def bind_browser
        SecureRandom.urlsafe_base64(24).tap do |nonce|
          cookies.signed[:sso_flow] = { value: nonce, httponly: true, secure: request.ssl?, same_site: request.ssl? ? :none : :lax,
            expires: Rails.configuration.x.sso.request_ttl.from_now }
        end
      end
  end
end

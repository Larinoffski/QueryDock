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
        @identity_provider_url = connection.authn_request_url(sso_url_options)
      else
        redirect_to new_sso_path(email_address: email), alert: t(".unavailable")
      end
    end
  end
end

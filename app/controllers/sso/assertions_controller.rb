# The assertion consumer service (ACS): receives the IdP's SAMLResponse and, only if every check
# passes, signs the person in (ADR 0035, 0036). The response is verified cryptographically against
# the certificates stored for this organization, so there is no CSRF token; the browser is
# recognized by the signed cookie set when the flow started.
#
# Security invariant: the asserted email must belong to the connection's verified domain. A user is
# found by email and gets a session only with a membership in this organization, or through a
# new membership when JIT provisioning is enabled. An IdP can never sign in another domain's user.
# A password account that existed before its first SSO link is secured (User#secure_for_sso!).
#
# Failures are audited (`sso.login_failed`) only once a valid, unused RelayState was presented, so
# unauthenticated junk cannot fill an organization's audit log.
module Sso
  class AssertionsController < ApplicationController
    allow_unauthenticated_access
    skip_forgery_protection
    rate_limit to: 30, within: 1.minute, store: RateLimitStore.new, with: -> { redirect_to new_session_path, alert: t("sso.assertions.failed") }

    EMAIL_ATTRIBUTES = %w[email mail emailAddress http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress].freeze

    def create
      connection = SsoConnection.joins(:organization).includes(:organization).find_by(organizations: { slug: params[:organization_slug] }) or return rejected("unknown_connection")
      pending = SsoConnection.consume_request(params[:RelayState])
      return rejected("unknown_request") unless pending && pending["connection_id"] == connection.id
      return failed(connection, "browser_mismatch") unless same_browser?(pending["nonce"])
      return failed(connection, "not_ready") unless connection.ready?

      response = connection.validate_saml_response(params[:SAMLResponse], request_id: pending["request_id"], url_options: sso_url_options)
      email = asserted_email(response)
      return failed(connection, "no_email") if email.blank?
      return failed(connection, "domain_mismatch", email:) unless connection.email_in_domain?(email)
      return failed(connection, "replay", email:) unless connection.class.claim_assertion(response.assertion_id || response.response_id, response.not_on_or_after || 5.minutes.from_now)

      sign_in_asserted(connection, email, response)
    rescue SsoConnection::Saml::InvalidResponse => error
      failed(connection, "invalid_response", errors: error.errors.map { |message| message.to_s.first(200) }.first(3))
    rescue SsoConnection::Saml::WeakSignature
      failed(connection, "weak_signature")
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      failed(connection, "jit_failed")
    rescue OneLogin::RubySaml::ValidationError, REXML::ParseException, ArgumentError, RedisClient::Error => error
      failed(connection, error.is_a?(RedisClient::Error) ? "state_unavailable" : "malformed_response")
    end

    private
      def sign_in_asserted(connection, email, response)
        organization = connection.organization
        user = User.find_by(email_address: email)
        membership = user&.memberships&.find_by(organization:)
        provisioned = membership.nil?
        if provisioned
          return failed(connection, "deactivated", email:) if user&.all_memberships&.exists?(organization:)
          return failed(connection, "not_a_member", email:) unless connection.jit_enabled?

          user, membership = provision(connection, user, email, response)
        end
        link_to_identity_provider(user, membership) unless membership.sso_linked_at

        start_new_session_for user
        session[:organization_id] = organization.id
        Current.organization = organization
        AuditEvent.record("sso.jit_provisioned", subject: user, metadata: { email:, role: connection.new_member_role }, organization:) if provisioned
        AuditEvent.record("sso.login", subject: user, metadata: { email: }, organization:)
        redirect_to after_authentication_url, status: :see_other
      end

      # Creates the membership (and the user, unless an account exists already) linked to the IdP.
      # An existing account is secured before anything else (pre-hijack defence).
      def provision(connection, user, email, response)
        User.transaction do
          if user
            user.secure_for_sso!(organization: connection.organization)
          else
            user = User.create!(email_address: email, name: display_name(response, email), password: SecureRandom.hex(32))
          end
          [ user, connection.organization.all_memberships.create!(user:, role: connection.new_member_role, sso_linked_at: Time.current) ]
        end
      end

      # A member who has never signed in through the IdP: their password account may have been
      # opened by someone else for an address nobody verified.
      def link_to_identity_provider(user, membership)
        User.transaction do
          user.secure_for_sso!(organization: membership.organization)
          membership.update!(sso_linked_at: Time.current)
        end
      end

      def same_browser?(nonce)
        cookie = cookies.signed[:sso_flow]
        cookies.delete(:sso_flow)
        cookie.is_a?(String) && nonce.is_a?(String) && ActiveSupport::SecurityUtils.secure_compare(cookie, nonce)
      end

      # NameID when it is an email address (the requested format), else an email attribute.
      def asserted_email(response)
        candidates = [ response.name_id, *EMAIL_ATTRIBUTES.map { |name| response.attributes[name] } ]
        candidates.map { |value| value.to_s.strip.downcase }.find { |value| value.match?(URI::MailTo::EMAIL_REGEXP) }
      end

      def display_name(response, email)
        attributes = response.attributes
        attributes["name"].presence || attributes["displayName"].presence ||
          [ attributes["firstName"] || attributes["givenName"], attributes["lastName"] || attributes["surname"] ].compact_blank.join(" ").presence ||
          email.partition("@").first
      end

      # The reason goes to the audit log; the person only learns that sign-in failed.
      def failed(connection, reason, **metadata)
        AuditEvent.record("sso.login_failed", metadata: metadata.merge(reason:), organization: connection.organization, actor: nil) if connection
        rejected(reason)
      end

      # No audit row: the request carried no valid, unused RelayState (or no known organization).
      def rejected(reason)
        Rails.logger.info("SSO ACS rejected: #{reason}")
        redirect_to new_session_path, alert: t("sso.assertions.failed"), status: :see_other
      end
  end
end

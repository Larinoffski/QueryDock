# SAML 2.0 service provider side of a connection (ADR 0035): the AuthnRequest, the validation of the
# IdP's response and the short-lived state in Redis that ties a response to the request it answers.
#
# The state lives in Redis keyed by the SAML RelayState, not in the Rails session: the IdP posts
# the response cross-site, and a SameSite=Lax session cookie is not sent on that request. The
# browser that started the flow is recognized by a nonce that is also in a signed cookie
# (see Sso::SessionsController), which closes login CSRF.
module SsoConnection::Saml
  extend ActiveSupport::Concern

  # The response did not validate: #errors says why.
  class InvalidResponse < StandardError
    attr_reader :errors

    def initialize(errors)
      super(errors.first.to_s)
      @errors = errors
    end
  end

  # A signature or digest algorithm other than SHA-2 (SHA-1 is broken).
  class WeakSignature < StandardError; end

  STRONG_ALGORITHMS = %r{(sha256|sha384|sha512)\z}i

  class_methods do
    # Remembers a sent AuthnRequest for the response to find: RelayState -> request id and connection.
    def remember_request(state, request_id:, connection:, nonce:)
      Usage.redis.call("SET", request_key(state), { request_id:, connection_id: connection.id, nonce: }.to_json, "EX", Rails.configuration.x.sso.request_ttl.to_i)
    end

    # The request a RelayState belongs to, as { "request_id", "connection_id", "nonce" }; it can be
    # used once. Nil when unknown, expired or not a string.
    def consume_request(state)
      return unless state.is_a?(String) && state.present? && state.length <= 128

      raw = Usage.redis.call("GETDEL", request_key(state))
      JSON.parse(raw) if raw
    end

    # Replay protection: true the first time an assertion id is seen, false afterwards. The id is
    # kept until the assertion would have expired anyway (plus the allowed clock drift).
    def claim_assertion(assertion_id, expires_at)
      ttl = [ (expires_at - Time.current).ceil + Rails.configuration.x.sso.clock_drift.to_i, 1 ].max
      Usage.redis.call("SET", "#{Usage.namespace}sso:assertion:#{Digest::SHA256.hexdigest(assertion_id)}", 1, "NX", "EX", ttl) == "OK"
    end

    private
      def request_key(state) = "#{Usage.namespace}sso:request:#{Digest::SHA256.hexdigest(state)}"
  end

  # The URLs this organization's identity provider is configured with, built for the host of the
  # current request (`url_options` of a controller or view): the SP entity id is the metadata URL.
  def service_provider_urls(url_options)
    helpers = Rails.application.routes.url_helpers
    { entity_id: helpers.sso_metadata_url(organization.slug, **url_options), acs_url: helpers.sso_acs_url(organization.slug, **url_options),
      metadata_url: helpers.sso_metadata_url(organization.slug, **url_options) }
  end

  # The SP metadata document an IdP admin imports.
  def service_provider_metadata(url_options)
    OneLogin::RubySaml::Metadata.new.generate(saml_settings(url_options), false)
  end

  # Where to send the browser: the IdP's SSO URL carrying the AuthnRequest and a RelayState that
  # is remembered for the response. Needs #ready?.
  def authn_request_url(url_options, nonce:)
    state = SecureRandom.urlsafe_base64(32)
    request = OneLogin::RubySaml::Authrequest.new
    url = request.create(saml_settings(url_options), RelayState: state)
    self.class.remember_request(state, request_id: request.request_id, connection: self, nonce:)
    url
  end

  # Parses and validates a SAMLResponse posted to the ACS. `request_id` is the id of the AuthnRequest
  # it has to answer (never nil: only SP-initiated sign-in is supported). Checks the signature
  # against the stored certificates, issuer, audience (our SP entity id), destination, InResponseTo,
  # time conditions and subject confirmation; the assertion has to be signed and every signature and
  # digest algorithm SHA-2. Returns the valid response; raises InvalidResponse or WeakSignature.
  def validate_saml_response(raw, request_id:, url_options:)
    raise ArgumentError, "request_id is required" if request_id.blank?
    raise InvalidResponse, [ "SAMLResponse is not a string" ] unless raw.is_a?(String)

    reject_weak_algorithms(raw)
    response = OneLogin::RubySaml::Response.new(raw, settings: saml_settings(url_options), matches_request_id: request_id,
      allowed_clock_drift: Rails.configuration.x.sso.clock_drift)
    valid = response.is_valid?(true)
    raise InvalidResponse, response.errors.presence || [ "invalid response" ] unless valid && response.errors.empty?

    response
  end

  private
    # ruby-saml verifies whatever algorithm the message names, SHA-1 included: refuse it first.
    def reject_weak_algorithms(raw)
      xml = Base64.decode64(raw)
      xml = Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(xml) unless xml.lstrip.start_with?("<")
      algorithms = Nokogiri::XML(xml).xpath("//*[local-name()='SignatureMethod' or local-name()='DigestMethod']").map { |node| node["Algorithm"].to_s }
      raise WeakSignature, algorithms.join(", ") unless algorithms.all? { |algorithm| algorithm.match?(STRONG_ALGORITHMS) }
    rescue Zlib::Error
      raise InvalidResponse, [ "SAMLResponse is not a SAML message" ]
    end

    def saml_settings(url_options)
      urls = service_provider_urls(url_options)
      OneLogin::RubySaml::Settings.new.tap do |settings|
        settings.sp_entity_id = urls[:entity_id]
        settings.assertion_consumer_service_url = urls[:acs_url]
        settings.assertion_consumer_service_binding = OneLogin::RubySaml::Utils::BINDINGS[:post]
        settings.name_identifier_format = "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress"
        settings.idp_entity_id = idp_entity_id
        settings.idp_sso_service_url = idp_sso_url
        settings.idp_cert_multi = { signing: idp_certificates }
        settings.soft = true
        settings.security[:want_name_id] = true
        settings.security[:want_assertions_signed] = true
        settings.security[:strict_audience_validation] = true
        settings.security[:check_idp_cert_expiration] = true
        settings.security[:digest_method] = XMLSecurity::Document::SHA256
        settings.security[:signature_method] = XMLSecurity::Document::RSA_SHA256
      end
    end
end

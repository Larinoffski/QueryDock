require "openssl"
require "base64"
require "zlib"

# Plays the identity provider in tests: a throwaway RSA key and self-signed certificate generated
# when the test process starts (nothing is committed or written to disk), and SAML responses signed
# with it at test time.
module SamlTestHelper
  def self.build_identity
    key = OpenSSL::PKey::RSA.new(2048)
    certificate = OpenSSL::X509::Certificate.new
    certificate.version = 2
    certificate.serial = 1
    certificate.subject = certificate.issuer = OpenSSL::X509::Name.parse("/CN=test-idp")
    certificate.public_key = key.public_key
    certificate.not_before = 1.day.ago
    certificate.not_after = 1.year.from_now
    certificate.sign(key, OpenSSL::Digest::SHA256.new)
    [ key, certificate ]
  end

  IDP_KEY, IDP_CERTIFICATE = build_identity
  OTHER_KEY, OTHER_CERTIFICATE = build_identity
  IDP_ENTITY_ID = "https://idp.acme.test/entity".freeze

  def self.certificate_base64
    Base64.strict_encode64(IDP_CERTIFICATE.to_der)
  end

  def self.other_certificate_base64
    Base64.strict_encode64(OTHER_CERTIFICATE.to_der)
  end

  # Metadata document as an IdP publishes it, for the metadata URL stub.
  def idp_metadata_xml(certificate: SamlTestHelper.certificate_base64, entity_id: IDP_ENTITY_ID, sso_url: "https://idp.acme.test/sso")
    <<~XML
      <md:EntityDescriptor xmlns:md="urn:oasis:names:tc:SAML:2.0:metadata" entityID="#{entity_id}">
        <md:IDPSSODescriptor protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">
          <md:KeyDescriptor use="signing"><ds:KeyInfo xmlns:ds="http://www.w3.org/2000/09/xmldsig#"><ds:X509Data><ds:X509Certificate>#{certificate}</ds:X509Certificate></ds:X509Data></ds:KeyInfo></md:KeyDescriptor>
          <md:SingleSignOnService Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect" Location="#{sso_url}"/>
        </md:IDPSSODescriptor>
      </md:EntityDescriptor>
    XML
  end

  # A base64 SAMLResponse. Everything a validator checks can be overridden. `sign` is :both (response
  # and assertion, like the mock IdP), :assertion (like Okta by default), :response or false; `key`
  # signs, `signature_method` and `digest_method` pick the algorithms.
  def saml_response(email:, request_id:, audience:, destination:, assertion_id: "_assertion#{SecureRandom.hex(8)}", in_response_to: request_id,
    not_before: 1.minute.ago, not_on_or_after: 5.minutes.from_now, issuer: IDP_ENTITY_ID, key: IDP_KEY, certificate: IDP_CERTIFICATE, sign: :both, attributes: { firstName: "Test" },
    signature_method: XMLSecurity::Document::RSA_SHA256, digest_method: XMLSecurity::Document::SHA256)
    sign_with = lambda do |xml|
      document = XMLSecurity::Document.new(xml)
      document.sign_document(key, certificate, signature_method, digest_method)
      document.to_s
    end
    # The assertion declares the namespaces of the Response around it: ruby-saml signs with an
    # InclusiveNamespaces prefix list, so the digest depends on the namespaces in scope.
    assertion = <<~XML
      <saml:Assertion xmlns:samlp="urn:oasis:names:tc:SAML:2.0:protocol" xmlns:saml="urn:oasis:names:tc:SAML:2.0:assertion" ID="#{assertion_id}" Version="2.0" IssueInstant="#{Time.now.utc.iso8601}">
        <saml:Issuer>#{issuer}</saml:Issuer>
        <saml:Subject>
          <saml:NameID Format="urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress">#{email}</saml:NameID>
          <saml:SubjectConfirmation Method="urn:oasis:names:tc:SAML:2.0:cm:bearer">
            <saml:SubjectConfirmationData NotOnOrAfter="#{not_on_or_after.utc.iso8601}" Recipient="#{destination}" InResponseTo="#{in_response_to}"/>
          </saml:SubjectConfirmation>
        </saml:Subject>
        <saml:Conditions NotBefore="#{not_before.utc.iso8601}" NotOnOrAfter="#{not_on_or_after.utc.iso8601}">
          <saml:AudienceRestriction><saml:Audience>#{audience}</saml:Audience></saml:AudienceRestriction>
        </saml:Conditions>
        <saml:AuthnStatement AuthnInstant="#{Time.now.utc.iso8601}" SessionIndex="_session">
          <saml:AuthnContext><saml:AuthnContextClassRef>urn:oasis:names:tc:SAML:2.0:ac:classes:PasswordProtectedTransport</saml:AuthnContextClassRef></saml:AuthnContext>
        </saml:AuthnStatement>
        <saml:AttributeStatement>
          #{attributes.map { |name, value| %(<saml:Attribute Name="#{name}"><saml:AttributeValue>#{value}</saml:AttributeValue></saml:Attribute>) }.join}
        </saml:AttributeStatement>
      </saml:Assertion>
    XML
    assertion = sign_with.call(assertion) if [ :both, :assertion ].include?(sign)
    response = <<~XML
      <samlp:Response xmlns:samlp="urn:oasis:names:tc:SAML:2.0:protocol" xmlns:saml="urn:oasis:names:tc:SAML:2.0:assertion" ID="_response#{SecureRandom.hex(8)}" Version="2.0" IssueInstant="#{Time.now.utc.iso8601}" Destination="#{destination}" InResponseTo="#{in_response_to}">
        <saml:Issuer>#{issuer}</saml:Issuer>
        <samlp:Status><samlp:StatusCode Value="urn:oasis:names:tc:SAML:2.0:status:Success"/></samlp:Status>
        #{assertion}
      </samlp:Response>
    XML
    response = sign_with.call(response) if [ :both, :response ].include?(sign)
    Base64.strict_encode64(response)
  end

  # Starts SP-initiated sign-in for an address and returns what the IdP would receive:
  # { relay_state:, request_id: }, read from the redirect page's URL.
  def begin_sso(email)
    post sso_path, params: { email_address: email }
    url = css_select("meta[http-equiv=refresh]").first&.[]("content").to_s[/url=(.+)\z/, 1]
    return unless url

    query = Rack::Utils.parse_query(URI(url).query)
    request_xml = Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(Base64.decode64(query.fetch("SAMLRequest")))
    { relay_state: query.fetch("RelayState"), request_id: request_xml[/ ID=["']([^"']+)["']/, 1], url: url }
  end

  def sp_entity_id(organization) = sso_metadata_url(organization.slug)

  def sp_acs_url(organization) = sso_acs_url(organization.slug)

  # Posts a response to the ACS as the IdP's browser redirect would. Overrides go to #saml_response.
  def post_assertion(organization:, email:, flow: nil, relay_state: nil, **overrides)
    flow ||= begin_sso(email)
    raw = saml_response(email:, request_id: flow[:request_id], audience: sp_entity_id(organization), destination: sp_acs_url(organization), **overrides)
    post sso_acs_path(organization.slug), params: { SAMLResponse: raw, RelayState: relay_state || flow[:relay_state] }
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) do
  include SamlTestHelper
end

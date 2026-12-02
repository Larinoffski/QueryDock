require "test_helper"

# == Schema Information
#
# Table name: sso_connections
#
#  id                      :bigint           not null, primary key
#  email_domain            :string           not null
#  enforce_sso             :boolean          default(FALSE), not null
#  idp_certificates        :text             default([]), not null, is an Array
#  idp_metadata_fetched_at :datetime
#  idp_metadata_url        :string           not null
#  idp_sso_url             :string
#  jit_enabled             :boolean          default(FALSE), not null
#  new_member_role         :string           default("member"), not null
#  scim_token_digest       :string
#  scim_token_generated_at :datetime
#  scim_token_prefix       :string
#  verified_at             :datetime
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  idp_entity_id           :string
#  organization_id         :bigint           not null
#
# Indexes
#
#  index_sso_connections_on_email_domain           (email_domain)
#  index_sso_connections_on_organization_id        (organization_id) UNIQUE
#  index_sso_connections_on_scim_token_digest      (scim_token_digest) UNIQUE
#  index_sso_connections_on_verified_email_domain  (email_domain) UNIQUE WHERE (verified_at IS NOT NULL)
#
# Foreign Keys
#
#  fk_rails_...  (organization_id => organizations.id) ON DELETE => cascade
#
class SsoConnectionTest < ActiveSupport::TestCase
  include SamlTestHelper

  setup { @connection = sso_connections(:acme) }

  def metadata_stub(url = @connection.idp_metadata_url, **options)
    stub_request(:get, url).to_return(status: options.fetch(:status, 200), body: options.fetch(:body) { idp_metadata_xml })
  end

  def build(**attributes)
    SsoConnection.new({ organization: organizations(:initech), email_domain: "initech.test", idp_metadata_url: "https://idp.initech.test/metadata" }.merge(attributes))
  end

  test "normalizes and validates the domain" do
    assert_equal "initech.test", build(email_domain: " @Initech.TEST ").tap(&:valid?).email_domain
    assert_not build(email_domain: "not a domain").valid?
    assert_not build(email_domain: "localhost").valid?
  end

  test "a domain is exclusive only once verified" do
    assert_predicate build(email_domain: "acme.test"), :valid?, "an unverified claim is allowed"
    squat = build(email_domain: "acme.test")
    squat.save!

    assert_raises(ActiveRecord::RecordInvalid) { squat.verify! }
    assert_not_predicate squat.reload, :verified?
    assert_equal @connection, SsoConnection.for_email("someone@acme.test")
  end

  test "the database also keeps a verified domain exclusive" do
    squat = build(email_domain: "acme.test")
    squat.save!

    assert_raises(ActiveRecord::RecordNotUnique) { squat.update_columns(verified_at: Time.current) }
  end

  test "public mailbox domains cannot be claimed" do
    %w[gmail.com outlook.com hotmail.com yahoo.com icloud.com proton.me].each do |domain|
      connection = build(email_domain: domain)

      assert_not connection.valid?, domain
      assert_match(/public mailbox/, connection.errors.messages_for(:email_domain).first)
    end
  end

  test "outside development and test the metadata URL must be https" do
    original = Rails.configuration.x.sso.allow_internal_hosts
    Rails.configuration.x.sso.allow_internal_hosts = false

    assert_not build(idp_metadata_url: "http://idp.initech.test/metadata").valid?
    assert_predicate build(idp_metadata_url: "https://idp.initech.test/metadata"), :valid?
  ensure
    Rails.configuration.x.sso.allow_internal_hosts = original
  end

  test "validates the metadata URL and the role" do
    assert_not build(idp_metadata_url: "ftp://idp.test/metadata").valid?
    assert_not build(idp_metadata_url: "javascript:alert(1)").valid?
    assert_not build(idp_metadata_url: "https://").valid?
    assert_not build(new_member_role: "owner").valid?, "an IdP never grants ownership"
    assert_predicate build(new_member_role: "admin"), :valid?
  end

  test "enforcement needs a verified domain and loaded metadata" do
    assert_not build(enforce_sso: true).valid?
    assert_predicate @connection.tap { |c| c.enforce_sso = true }, :valid?
  end

  test "changing the domain drops verification and enforcement" do
    @connection.update_columns(enforce_sso: true)
    @connection.update!(email_domain: "acme-new.test")

    assert_not_predicate @connection, :verified?
    assert_not @connection.enforce_sso?
    assert_not_predicate @connection, :enforcing?
  end

  test "changing the metadata URL drops verification and enforcement like a new domain" do
    @connection.update_columns(enforce_sso: true)
    @connection.update!(idp_metadata_url: "https://other-idp.acme.test/metadata")

    assert_not_predicate @connection, :verified?
    assert_not @connection.enforce_sso?
  end

  test "enabling enforcement ends the sessions of non-owner members of the domain only" do
    organization = organizations(:acme)
    member = User.create!(name: "Anna", email_address: "anna@acme.test", password: "password1234")
    owner = User.create!(name: "Olga", email_address: "olga@acme.test", password: "password1234")
    organization.memberships.create!(user: member, role: :member)
    organization.memberships.create!(user: owner, role: :owner)
    member_session = member.sessions.create!
    owner_session = owner.sessions.create!
    outside_session = users(:carol).sessions.create!
    @connection.update!(enforce_sso: true)

    assert_not Session.exists?(member_session.id)
    assert Session.exists?(owner_session.id)
    assert Session.exists?(outside_session.id)
  end

  test "changing the metadata URL clears the cached IdP fields" do
    @connection.update!(idp_metadata_url: "https://idp2.acme.test/metadata")

    assert_nil @connection.idp_entity_id
    assert_empty @connection.idp_certificates
    assert_not_predicate @connection, :ready?
  end

  test "for_email finds verified connections by the address's domain only" do
    assert_equal @connection, SsoConnection.for_email(" Someone@ACME.test ")
    assert_nil SsoConnection.for_email("someone@sub.acme.test")
    assert_nil SsoConnection.for_email("someone@evilacme.test")
    assert_nil SsoConnection.for_email("no-at-sign")
    assert_nil SsoConnection.for_email(nil)
    @connection.update_columns(verified_at: nil)

    assert_nil SsoConnection.for_email("someone@acme.test")
  end

  test "email_in_domain? matches the whole domain" do
    assert @connection.email_in_domain?("a@acme.test")
    assert_not @connection.email_in_domain?("a@xacme.test")
    assert_not @connection.email_in_domain?("a@acme.test.evil.com")
  end

  test "refresh fetches entity id, SSO URL and certificates" do
    metadata_stub
    @connection.update_columns(idp_entity_id: nil, idp_sso_url: nil, idp_certificates: [])
    @connection.refresh_metadata!

    assert_equal IDP_ENTITY_ID, @connection.idp_entity_id
    assert_equal "https://idp.acme.test/sso", @connection.idp_sso_url
    assert_equal [ SamlTestHelper.certificate_base64 ], @connection.idp_certificates
    assert_not_nil @connection.idp_metadata_fetched_at
  end

  test "refresh picks up a rolled certificate" do
    metadata_stub(body: idp_metadata_xml(certificate: SamlTestHelper.other_certificate_base64))
    @connection.refresh_metadata!

    assert_equal [ SamlTestHelper.other_certificate_base64 ], @connection.idp_certificates
  end

  test "refresh errors are reported without changing the connection" do
    assert_metadata_error(:http_status, status: 500)
    assert_metadata_error(:invalid_metadata, body: "<html>nope</html>")
    assert_metadata_error(:invalid_metadata, body: "not xml at all <<<")
    assert_metadata_error(:no_sso_url, body: idp_metadata_xml(sso_url: ""))
    assert_metadata_error(:invalid_sso_url, body: idp_metadata_xml(sso_url: "javascript:alert(1)"))
    assert_metadata_error(:no_certificate, body: idp_metadata_xml.gsub(/<md:KeyDescriptor.*<\/md:KeyDescriptor>/m, ""))
    assert_metadata_error(:too_large, body: "x" * (SsoConnection::IdpMetadata::MAX_BYTES + 1))
    assert_equal [ SamlTestHelper.certificate_base64 ], @connection.reload.idp_certificates
  end

  test "every metadata error code has a translation in both languages" do
    codes = %i[http_status too_large no_sso_url invalid_sso_url no_certificate invalid_metadata unreachable not_https not_public unresolvable]
    codes.each do |code|
      %i[en es].each { |locale| assert I18n.exists?("sso_connections.metadata_errors.#{code}", locale), "#{locale} #{code}" }
    end
  end

  def assert_metadata_error(code, **options)
    metadata_stub(**options)
    error = assert_raises(SsoConnection::IdpMetadata::MetadataError) { @connection.refresh_metadata! }

    assert_equal code, error.code
  end

  test "refresh turns network and protocol failures into metadata errors" do
    [ :to_timeout, [ :to_raise, EOFError ], [ :to_raise, IOError ], [ :to_raise, Net::HTTPBadResponse ], [ :to_raise, Zlib::DataError ], [ :to_raise, OpenSSL::SSL::SSLError ] ].each do |failure|
      stub = stub_request(:get, @connection.idp_metadata_url)
      stub.public_send(*Array(failure))
      error = assert_raises(SsoConnection::IdpMetadata::MetadataError) { @connection.refresh_metadata! }

      assert_equal :unreachable, error.code, failure.inspect
    end
  end

  test "the metadata fetch ignores proxy environment variables" do
    ENV["https_proxy"] = "http://proxy.invalid:3128"
    metadata_stub
    @connection.refresh_metadata!

    assert_equal IDP_ENTITY_ID, @connection.idp_entity_id
  ensure
    ENV.delete("https_proxy")
  end

  test "the metadata fetch does not follow redirects" do
    stub_request(:get, @connection.idp_metadata_url).to_return(status: 302, headers: { "Location" => "http://169.254.169.254/" })

    assert_metadata_error_code(:http_status)
  end

  def assert_metadata_error_code(code)
    assert_equal code, assert_raises(SsoConnection::IdpMetadata::MetadataError) { @connection.refresh_metadata! }.code
  end

  test "outside development and test, internal and special-purpose metadata hosts are refused (SSRF)" do
    original = Rails.configuration.x.sso.allow_internal_hosts
    Rails.configuration.x.sso.allow_internal_hosts = false
    %w[
      127.0.0.1 localhost 10.0.0.5 192.168.1.1 172.16.0.1 169.254.169.254 0.0.0.0 0.1.2.3 100.64.0.1 100.127.255.254 198.18.0.1 198.19.255.1
      224.0.0.1 240.0.0.1 255.255.255.255 [::1] [::] [::ffff:127.0.0.1] [::ffff:10.0.0.1] [64:ff9b::7f00:1] [2002:7f00:1::1] [2001::1] [fc00::1] [fd12::1] [fe80::1] [ff02::1]
    ].each do |host|
      @connection.update_columns(idp_metadata_url: "https://#{host}/metadata")

      assert_equal :not_public, assert_raises(SsoConnection::IdpMetadata::MetadataError, host) { @connection.refresh_metadata! }.code, host
    end
  ensure
    Rails.configuration.x.sso.allow_internal_hosts = original
  end

  test "outside development and test, plain http is refused" do
    original = Rails.configuration.x.sso.allow_internal_hosts
    Rails.configuration.x.sso.allow_internal_hosts = false
    @connection.update_columns(idp_metadata_url: "http://93.184.216.34/metadata")

    assert_metadata_error_code(:not_https)
  ensure
    Rails.configuration.x.sso.allow_internal_hosts = original
  end

  test "a public host is fetched at its checked address" do
    original = Rails.configuration.x.sso.allow_internal_hosts
    Rails.configuration.x.sso.allow_internal_hosts = false
    @connection.update_columns(idp_metadata_url: "https://93.184.216.34/metadata")
    stub_request(:get, "https://93.184.216.34/metadata").to_return(body: idp_metadata_xml)
    @connection.refresh_metadata!

    assert_equal IDP_ENTITY_ID, @connection.idp_entity_id
  ensure
    Rails.configuration.x.sso.allow_internal_hosts = original
  end

  test "the SCIM token is stored as a digest and shown once" do
    token = @connection.rotate_scim_token!

    assert_equal token, @connection.scim_token
    assert_not_equal token, @connection.scim_token_digest
    assert_equal @connection, SsoConnection.authenticate_scim(token)
    assert_nil SsoConnection.authenticate_scim(token + "x")
    assert_nil SsoConnection.authenticate_scim("")
    assert_nil SsoConnection.find(@connection.id).scim_token
    assert_match(/\Ascim_/, token)
  end

  test "SP URLs are per organization" do
    urls = @connection.service_provider_urls(host: "app.example.org", protocol: "https://")

    assert_equal "https://app.example.org/sso/acme/metadata", urls[:entity_id]
    assert_equal "https://app.example.org/sso/acme/acs", urls[:acs_url]
    assert_includes @connection.service_provider_metadata(host: "app.example.org", protocol: "https://"), "https://app.example.org/sso/acme/acs"
  end

  test "validate_saml_response needs a request id" do
    assert_raises(ArgumentError) { @connection.validate_saml_response("x", request_id: nil, url_options: { host: "example.org" }) }
  end

  test "deleting an organization deletes its connection" do
    organization = organizations(:globex)
    assert_difference -> { SsoConnection.count }, -1 do
      organization.destroy!
    end
  end
end

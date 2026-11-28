require "net/http"
require "resolv"
require "ipaddr"

# The identity provider's side of a connection, cached from its SAML metadata document: entity id,
# SSO URL and signing certificates. Fetched when the connection is saved with a new metadata URL and
# on demand ("refresh metadata").
#
# The URL is typed by an organization admin and fetched by the server, so it is an SSRF vector:
# only http(s), no redirects, a size and time limit, and (outside development and test) no host that
# resolves to a loopback, private or link-local address. The request is pinned to the checked address.
module SsoConnection::IdpMetadata
  extend ActiveSupport::Concern

  class MetadataError < StandardError; end

  MAX_BYTES = 1.megabyte
  TIMEOUT = 5

  included do
    before_validation :clear_idp_cache, if: :idp_metadata_url_changed?, on: :update
  end

  # Fetches and parses the metadata document, replacing the cached fields. Raises MetadataError.
  def refresh_metadata!
    parsed = parse_metadata(fetch_metadata)
    update!(
      idp_entity_id: parsed[:idp_entity_id], idp_sso_url: parsed[:idp_sso_service_url],
      idp_certificates: parsed.fetch(:certificates), idp_metadata_fetched_at: Time.current
    )
  end

  private
    def clear_idp_cache
      self.idp_entity_id = self.idp_sso_url = self.idp_metadata_fetched_at = nil
      self.idp_certificates = []
    end

    def parse_metadata(xml)
      parsed = OneLogin::RubySaml::IdpMetadataParser.new.parse_to_hash(xml, sso_binding: [ OneLogin::RubySaml::Utils::BINDINGS[:redirect] ])
      certificates = Array(parsed[:idp_cert_multi]&.dig(:signing)) + Array(parsed[:idp_cert])
      certificates = certificates.map { |certificate| certificate.to_s.gsub(/\s+/, "") }.reject(&:blank?).uniq
      raise MetadataError, "no SSO URL in the metadata" if parsed[:idp_sso_service_url].blank?
      raise MetadataError, "no signing certificate in the metadata" if certificates.empty?

      parsed.merge(certificates: certificates)
    rescue REXML::ParseException, ArgumentError, NoMethodError => error
      raise MetadataError, "the metadata is not valid SAML metadata (#{error.class})"
    end

    def fetch_metadata
      uri = URI.parse(idp_metadata_url)
      address = checked_address(uri.host)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = http.read_timeout = TIMEOUT
      http.ipaddr = address if address
      response = http.request(Net::HTTP::Get.new(uri.request_uri, "Accept" => "application/samlmetadata+xml, application/xml, text/xml"))
      raise MetadataError, "the metadata URL answered HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      raise MetadataError, "the metadata document is too large" if response.body.to_s.bytesize > MAX_BYTES

      response.body
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError, Resolv::ResolvError, URI::InvalidURIError => error
      raise MetadataError, "could not fetch the metadata (#{error.class})"
    end

    # The address to connect to, or nil when internal hosts are allowed (development and test: the
    # mock IdP lives on the compose network).
    def checked_address(host)
      return if Rails.configuration.x.sso.allow_internal_hosts

      addresses = Resolv.getaddresses(host).map { |address| IPAddr.new(address) }
      raise MetadataError, "the metadata host does not resolve" if addresses.empty?
      raise MetadataError, "the metadata host is not a public address" if addresses.any? { |address| internal_address?(address) }

      addresses.first.to_s
    end

    def internal_address?(address)
      address.loopback? || address.private? || address.link_local? || address.to_s == "0.0.0.0" || address.to_s == "::" ||
        (address.ipv6? && address.ipv4_mapped? && internal_address?(address.native))
    end
end

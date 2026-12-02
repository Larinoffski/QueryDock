require "net/http"
require "resolv"
require "ipaddr"

# The identity provider's side of a connection, cached from its SAML metadata document: entity id,
# SSO URL and signing certificates. Fetched when the connection is saved with a new metadata URL and
# on demand ("refresh metadata").
#
# The URL is typed by an organization owner and fetched by the server, so it is an SSRF vector:
# https only (http where internal hosts are allowed), no redirects, no environment proxy, a size
# limit enforced while streaming, timeouts and (outside development and test) no host that resolves
# to a loopback, private, link-local, shared, reserved or transition-mechanism address. The request
# is pinned to the checked address.
module SsoConnection::IdpMetadata
  extend ActiveSupport::Concern

  # `code` selects the translated message (sso_connections.metadata_errors.<code>).
  class MetadataError < StandardError
    attr_reader :code, :interpolations

    def initialize(code, **interpolations)
      super(code.to_s)
      @code = code
      @interpolations = interpolations
    end
  end

  MAX_BYTES = 1.megabyte
  TIMEOUT = 5
  # Addresses a metadata host must not resolve to, beyond what IPAddr knows as loopback, private or link-local.
  DENIED_RANGES = %w[
    0.0.0.0/8 100.64.0.0/10 192.0.0.0/24 198.18.0.0/15 224.0.0.0/4 240.0.0.0/4
    ::/128 ::1/128 64:ff9b::/96 100::/64 2001::/32 2002::/16 fc00::/7 fe80::/10 ff00::/8
  ].map { |range| IPAddr.new(range) }.freeze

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
      raise MetadataError.new(:no_sso_url) if parsed[:idp_sso_service_url].blank?
      raise MetadataError.new(:invalid_sso_url) unless acceptable_url?(parsed[:idp_sso_service_url])
      raise MetadataError.new(:no_certificate) if certificates.empty?

      parsed.merge(certificates: certificates)
    rescue REXML::ParseException, ArgumentError, NoMethodError, RuntimeError, OneLogin::RubySaml::ValidationError
      raise MetadataError.new(:invalid_metadata)
    end

    def schemes
      Rails.configuration.x.sso.allow_internal_hosts ? %w[http https] : %w[https]
    end

    def acceptable_url?(url)
      uri = URI.parse(url.to_s)
      schemes.include?(uri.scheme) && uri.host.present?
    rescue URI::InvalidURIError
      false
    end

    def fetch_metadata
      uri = URI.parse(idp_metadata_url)
      raise MetadataError.new(:not_https) unless acceptable_url?(idp_metadata_url)

      address = checked_address(uri.hostname)
      # nil proxy address: never the proxy of the environment.
      http = Net::HTTP.new(uri.hostname, uri.port, nil)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = http.read_timeout = TIMEOUT
      http.ipaddr = address if address
      read_limited(http, Net::HTTP::Get.new(uri.request_uri, "Accept" => "application/samlmetadata+xml, application/xml, text/xml"))
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, EOFError, IOError, Net::ProtocolError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Zlib::Error, OpenSSL::SSL::SSLError, Resolv::ResolvError, URI::InvalidURIError
      raise MetadataError.new(:unreachable)
    end

    # The body, read in chunks; the transfer is aborted past MAX_BYTES.
    def read_limited(http, request)
      body = +""
      http.request(request) do |response|
        raise MetadataError.new(:http_status, status: response.code) unless response.is_a?(Net::HTTPSuccess)

        response.read_body do |chunk|
          body << chunk
          raise MetadataError.new(:too_large) if body.bytesize > MAX_BYTES
        end
      end
      body
    end

    # The address to connect to, or nil when internal hosts are allowed (development and test: the
    # mock IdP lives on the compose network).
    def checked_address(host)
      return if Rails.configuration.x.sso.allow_internal_hosts

      addresses = Resolv.getaddresses(host).map { |address| IPAddr.new(address) }
      raise MetadataError.new(:unresolvable) if addresses.empty?
      raise MetadataError.new(:not_public) if addresses.any? { |address| internal_address?(address) }

      addresses.first.to_s
    end

    def internal_address?(address)
      return internal_address?(address.native) if address.ipv6? && address.ipv4_mapped?

      address.loopback? || address.private? || address.link_local? || DENIED_RANGES.any? { |range| range.include?(address) }
    end
end

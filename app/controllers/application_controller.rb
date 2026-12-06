class ApplicationController < ActionController::Base
  include Authentication
  include OrganizationContext
  include RoleAuthorization
  include Localizable
  include Pagy::Method

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  private
    # Host options for the SSO URLs (SP entity id, ACS) of the current request.
    def sso_url_options
      { host: request.host, port: request.optional_port, protocol: request.protocol }
    end

    # Lograge reads the request id from the instrumentation payload.
    def append_info_to_payload(payload)
      super
      payload[:request_id] = request.request_id
    end
end

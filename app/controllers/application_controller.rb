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
    # Lograge reads the request id from the instrumentation payload.
    def append_info_to_payload(payload)
      super
      payload[:request_id] = request.request_id
    end
end

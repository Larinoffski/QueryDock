# The organization's SP metadata (entity id, ACS URL) for its IdP administrator. Public, like any SAML metadata.
module Sso
  class MetadataController < ApplicationController
    allow_unauthenticated_access

    def show
      connection = SsoConnection.joins(:organization).find_by!(organizations: { slug: params[:organization_slug] })
      render xml: connection.service_provider_metadata(sso_url_options), content_type: "application/samlmetadata+xml"
    end
  end
end

# SCIM discovery documents, minimal: what the identity provider needs to see that only Users exist.
module Scim
  module V2
    class DiscoveryController < BaseController
      skip_before_action :authenticate_scim, only: :not_found

      USER_SCHEMA = Membership::ScimResource::USER_SCHEMA
      RESOURCE_TYPE = {
        schemas: [ "urn:ietf:params:scim:schemas:core:2.0:ResourceType" ], id: "User", name: "User",
        endpoint: "/Users", schema: USER_SCHEMA
      }.freeze
      USER_DEFINITION = {
        id: USER_SCHEMA, name: "User", description: "User account",
        attributes: [
          { name: "userName", type: "string", multiValued: false, required: true, uniqueness: "server", mutability: "readWrite" },
          { name: "externalId", type: "string", multiValued: false, required: false, mutability: "readWrite" },
          { name: "name", type: "complex", multiValued: false, required: false, mutability: "readWrite" },
          { name: "displayName", type: "string", multiValued: false, required: false, mutability: "readWrite" },
          { name: "emails", type: "complex", multiValued: true, required: false, mutability: "readWrite" },
          { name: "active", type: "boolean", multiValued: false, required: false, mutability: "readWrite" }
        ]
      }.freeze

      def service_provider_config
        render_scim({
          schemas: [ "urn:ietf:params:scim:schemas:core:2.0:ServiceProviderConfig" ],
          patch: { supported: true }, bulk: { supported: false, maxOperations: 0, maxPayloadSize: 0 },
          filter: { supported: true, maxResults: UsersController::MAX_COUNT }, changePassword: { supported: false },
          sort: { supported: false }, etag: { supported: false },
          authenticationSchemes: [ { type: "oauthbearertoken", name: "Bearer token", description: "Organization SCIM token", primary: true } ]
        })
      end

      def resource_types
        render_scim list([ RESOURCE_TYPE ])
      end

      def resource_type
        raise ScimError.new(404, "Resource not found") unless params[:id] == "User"

        render_scim RESOURCE_TYPE
      end

      def schemas
        render_scim list([ USER_DEFINITION ])
      end

      def schema
        raise ScimError.new(404, "Resource not found") unless params[:id] == USER_SCHEMA

        render_scim USER_DEFINITION
      end

      # Anything else under /scim/v2 (unauthenticated: nothing is revealed).
      def not_found
        raise ScimError.new(404, "Resource not found")
      end

      private
        def list(resources)
          { schemas: [ UsersController::LIST_SCHEMA ], totalResults: resources.size, startIndex: 1, itemsPerPage: resources.size, Resources: resources }
        end
    end
  end
end

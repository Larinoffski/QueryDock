# SCIM 2.0 Users (RFC 7644): the identity provider's view of the organization's users.
module Scim
  module V2
    class UsersController < BaseController
      LIST_SCHEMA = "urn:ietf:params:scim:api:messages:2.0:ListResponse".freeze
      DEFAULT_COUNT = 100
      MAX_COUNT = 200
      MAX_START_INDEX = 1_000_000
      FILTER = /\A\s*(userName|externalId)\s+eq\s+"([^"]*)"\s*\z/i

      before_action :set_membership, only: %i[ show update replace destroy ]

      def index
        scope = filtered(@connection.scim_memberships).order(:id)
        start = params[:startIndex].to_i.clamp(1, MAX_START_INDEX)
        count = params[:count].present? ? params[:count].to_i.clamp(0, MAX_COUNT) : DEFAULT_COUNT
        page = scope.offset(start - 1).limit(count).to_a
        render_scim({ schemas: [ LIST_SCHEMA ], totalResults: scope.count, startIndex: start, itemsPerPage: page.size, Resources: page.map { |membership| resource(membership) } })
      end

      def show
        render_scim resource(@membership)
      end

      def create
        membership = @connection.provision_user!(Scim::UserAttributes.from_resource(scim_body))
        response.headers["Location"] = scim_user_url(membership.id)
        render_scim resource(membership), status: :created
      end

      def update
        operations = scim_body["Operations"]
        attributes = Scim::UserAttributes.from_patch(operations, current_name: @membership.user.name)
        render_scim resource(@connection.update_provisioned_user!(@membership, attributes))
      end

      def replace
        attributes = Scim::UserAttributes.from_resource(scim_body)
        raise ScimError.new(400, "userName is required", scim_type: "invalidValue") if attributes[:user_name].blank?

        render_scim resource(@connection.update_provisioned_user!(@membership, attributes))
      end

      def destroy
        @connection.deprovision_user!(@membership)
        head :no_content
      end

      private
        def set_membership
          @membership = @connection.organization.all_memberships.find(params[:id])
        end

        def resource(membership)
          membership.to_scim(scim_user_url(membership.id))
        end

        # Only `userName eq "..."` and `externalId eq "..."` (what Okta and Entra send); userName is case-insensitive.
        def filtered(scope)
          return scope if params[:filter].blank?

          match = FILTER.match(params[:filter]) or raise ScimError.new(400, "Only userName eq and externalId eq filters are supported", scim_type: "invalidFilter")
          if match[1].casecmp?("userName")
            scope.joins(:user).where(users: { email_address: match[2].strip.downcase })
          else
            scope.where(scim_external_id: match[2])
          end
        end
    end
  end
end

# The organization's single sign-on and SCIM settings, for owners and admins. Domain verification
# is the one action only platform staff (users.admin) can take (ADR 0036).
class SsoConnectionsController < ApplicationController
  before_action :require_organization
  require_role :admin
  before_action :set_connection, except: :show
  before_action :require_saved_connection, only: %i[ refresh_metadata verify_domain scim_token ]
  before_action :require_platform_admin, only: :verify_domain

  def show
    @connection = Current.organization.sso_connection || Current.organization.build_sso_connection
  end

  def update
    @connection.assign_attributes(connection_params)
    new_record = @connection.new_record?
    if save_and_audit(new_record)
      refresh_after_save
      flash[:notice] ||= t(".saved")
      redirect_to sso_connection_path
    else
      render :show, status: :unprocessable_entity
    end
  end

  def refresh_metadata
    refresh_metadata_and_audit
    redirect_to sso_connection_path
  end

  def verify_domain
    @connection.verify!
    AuditEvent.record("sso.domain_verified", subject: @connection, metadata: { domain: @connection.email_domain })
    redirect_to sso_connection_path, notice: t(".verified")
  end

  # Rotating replaces the token at once; the new one is shown on this response only, never cached.
  def scim_token
    @revealed_token = @connection.rotate_scim_token!
    response.headers["Cache-Control"] = "no-store"
    render :show
  end

  private
    def set_connection
      @connection = Current.organization.sso_connection || Current.organization.build_sso_connection
    end

    def require_saved_connection
      redirect_to sso_connection_path, alert: t("sso_connections.save_first") unless @connection.persisted?
    end

    def require_platform_admin
      forbid unless Current.user.admin?
    end

    def connection_params
      params.expect(sso_connection: [ :email_domain, :idp_metadata_url, :enforce_sso, :jit_enabled, :new_member_role ])
    end

    def save_and_audit(new_record)
      SsoConnection.transaction do
        @connection.save &&
          AuditEvent.record(new_record ? "sso.connection_created" : "sso.connection_updated", subject: @connection,
            metadata: @connection.saved_changes.slice("email_domain", "idp_metadata_url", "enforce_sso", "jit_enabled", "new_member_role"))
      end
    end

    # Fetches the IdP metadata when the URL is new or changed; the connection is kept either way.
    def refresh_after_save
      refresh_metadata_and_audit if @connection.saved_change_to_idp_metadata_url? || @connection.saved_change_to_id?
    end

    def refresh_metadata_and_audit
      @connection.refresh_metadata!
      AuditEvent.record("sso.metadata_refreshed", subject: @connection, metadata: { entity_id: @connection.idp_entity_id })
      flash[:notice] = t("sso_connections.metadata_refreshed")
    rescue SsoConnection::IdpMetadata::MetadataError => error
      flash[:alert] = t("sso_connections.metadata_failed", reason: error.message)
    end
end

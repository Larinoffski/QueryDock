# Platform staff (users.admin) verify the email domains organizations claim for SSO (ADR 0036). In
# production this approval is replaced by a DNS TXT check; verified_at and everything reading it stay.
# Staff are not organization members here: the page lists every organization's claim.
module Admin
  class SsoConnectionsController < ApplicationController
    before_action :require_platform_admin

    def index
      @pending = SsoConnection.where(verified_at: nil).includes(:organization).order(:created_at)
      @verified_domains = SsoConnection.verified.pluck(:email_domain)
    end

    def verify
      connection = SsoConnection.find(params[:id])
      connection.verify!
      AuditEvent.record("sso.domain_verified", subject: connection, metadata: { domain: connection.email_domain }, organization: connection.organization)
      redirect_to admin_sso_connections_path, notice: t(".verified", domain: connection.email_domain), status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_to admin_sso_connections_path, alert: t(".taken", domain: connection.email_domain), status: :see_other
    end

    private
      def require_platform_admin
        forbid unless Current.user.admin?
      end
  end
end

# API keys of the current organization. Everyone in the organization can list them; creating and
# revoking is for owners and admins. The plaintext of a new key is rendered once, in the answer to
# the create request, and never stored (ADR 0023).
class ApiKeysController < ApplicationController
  before_action :require_organization
  require_role :admin, only: %i[ new create destroy ]

  def index
    @api_keys = Current.organization.api_keys.listed.includes(:created_by).order(id: :desc)
  end

  # Rendered inside the Turbo Frame of the modal.
  def new
    @api_key = ApiKey.new
  end

  def create
    response.headers["Cache-Control"] = "no-store" # the answer holds the plaintext key
    @api_key = ApiKey.issue!(organization: Current.organization, name: api_key_params[:name], created_by: Current.user)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to api_keys_path, notice: t(".created") }
    end
  rescue ActiveRecord::RecordInvalid => error
    @api_key = error.record
    render :new, status: :unprocessable_entity
  end

  def destroy
    @api_key = Current.organization.api_keys.listed.find(params[:id])
    @api_key.revoke!
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to api_keys_path, notice: t(".revoked"), status: :see_other }
    end
  end

  private
    def api_key_params
      params.expect(api_key: [ :name ])
    end
end

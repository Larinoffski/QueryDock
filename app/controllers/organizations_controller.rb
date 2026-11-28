class OrganizationsController < ApplicationController
  before_action :set_organization, only: %i[ edit update ]
  require_role :admin, only: %i[ edit update ]

  def new
    @organization = Organization.new
  end

  def create
    @organization = Organization.new(organization_params)
    if save_with_owner(@organization)
      switch_to @organization
      AuditEvent.record("organization.created", subject: @organization)
      redirect_to members_path, notice: t(".created")
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @organization.update(organization_params)
      AuditEvent.record("organization.updated", subject: @organization, metadata: @organization.saved_changes.slice("name", "country"))
      redirect_to edit_organization_path, notice: t(".updated")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_organization
      @organization = Current.organization
    end

    def organization_params
      params.expect(organization: [ :name, :country ])
    end

    def save_with_owner(organization)
      Organization.transaction do
        organization.save!
        organization.memberships.create!(user: Current.user, role: :owner)
      end
      true
    rescue ActiveRecord::RecordInvalid
      false
    end

    def switch_to(organization)
      session[:organization_id] = organization.id
      Current.organization = organization
      Current.membership = Current.user.memberships.find_by!(organization: organization)
    end
end

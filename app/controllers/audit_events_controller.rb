# The organization's audit log for owners and admins: filter by action, actor and date range, paginated.
# The query is served by the (organization_id, created_at) index; actors are preloaded.
class AuditEventsController < ApplicationController
  before_action :require_organization
  require_role :admin

  def index
    @actors = Current.organization.users.order(:name)
    events = Current.organization.audit_events.includes(:actor).order(created_at: :desc, id: :desc)
    events = events.where(action: params[:event_action]) if params[:event_action].present?
    events = events.where(actor_id: params[:actor_id]) if params[:actor_id].present?
    events = events.where(created_at: date_param(:from).beginning_of_day..) if date_param(:from)
    events = events.where(created_at: ..date_param(:to).end_of_day) if date_param(:to)
    @pagy, @events = pagy(:offset, events)
  end

  private
    # Invalid or missing dates are ignored rather than failing the page.
    def date_param(name)
      Date.iso8601(params[name].to_s)
    rescue Date::Error
      nil
    end
end

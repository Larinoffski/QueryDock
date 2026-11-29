# The organization's audit log for owners and admins: filter by action, actor and date range, paginated.
# The query is served by the (organization_id, created_at) index; actors are preloaded.
class AuditEventsController < ApplicationController
  # Actors offered by the filter besides the current members: those of the latest events.
  ACTOR_LOOKBACK = 5_000

  before_action :require_organization
  require_role :admin

  def index
    organization = Current.organization
    @event_action, @actor_id, @from, @to = %i[event_action actor_id from to].map { |name| string_param(name) }
    @actors = filter_actors(organization)
    events = organization.audit_events.includes(:actor).order(created_at: :desc, id: :desc)
    events = events.where(action: @event_action) if @event_action
    events = events.where(actor_id: @actor_id) if @actor_id
    events = events.where(created_at: date(@from).beginning_of_day..) if date(@from)
    events = events.where(created_at: ..date(@to).end_of_day) if date(@to)
    @pagy, @events = pagy(:countless, events)
  end

  private
    # Only plain strings count: a hash or array parameter (`actor_id[a]=1`) is ignored, not a 500.
    def string_param(name)
      value = params[name]
      value if value.is_a?(String) && value.present?
    end

    # Invalid or missing dates are ignored rather than failing the page.
    def date(value)
      Date.iso8601(value.to_s) if value
    rescue Date::Error
      nil
    end

    # Current members and former actors that still appear in the latest events.
    def filter_actors(organization)
      recent = AuditEvent.where(organization_id: organization.id).order(created_at: :desc).limit(ACTOR_LOOKBACK).select(:actor_id)
      User.where(id: recent).or(User.where(id: organization.memberships.select(:user_id))).order(:name)
    end
end

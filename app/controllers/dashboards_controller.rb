# GET /dashboard: usage of the month against the plan, today's searches, a 14-day chart and the
# latest requests. The "live" part is re-rendered by DashboardRefreshJob over Turbo Streams.
class DashboardsController < ApplicationController
  before_action :require_organization

  def show
    @organization = Current.organization
    @usage = Usage.count(@organization)
  end
end

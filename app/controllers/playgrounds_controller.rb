# The playground: runs a search for the signed-in user through the same pipeline as the JSON API
# (Serp::Execution, ADR 0034), in-process. It is billed like the API: it counts against the monthly
# quota, writes a Search row and shares the organization rate limit with the API (same counter).
class PlaygroundsController < ApplicationController
  before_action :require_organization
  before_action :set_api_keys
  rate_limit to: Rails.configuration.x.api.org_rate_limit, within: Rails.configuration.x.api.rate_window,
    by: -> { Current.organization.id }, with: :rate_limited, store: RateLimitStore.new, name: "org", scope: "api/v1/search", only: :create

  def show
    @query = Serp::Query.new(engine: "google", q: "")
  end

  def create
    @query = Serp::Query.from_params(params)
    @selected_key = selected_key
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    if @query.valid?
      run(@query, started)
    else
      log_search(status: "invalid_parameter", http_status: 400, started:)
      render :show, status: :unprocessable_entity
    end
  end

  private
    def set_api_keys
      @api_keys = Current.organization.api_keys.active.searchable.order(:name)
    end

    # Blank means the internal session key of the playground.
    def selected_key
      id = params[:api_key_id].presence
      id ? @api_keys.find(id) : ApiKey.playground_for(Current.organization)
    end

    def run(query, started)
      Serp::Execution.run(query, organization: Current.organization, api_key: @selected_key) { |result| @result = result }
      log_search(status: "success", http_status: 200, started:, cached: @result.cached)
      render :show
    rescue Serp::Execution::QuotaExceeded => error
      log_search(status: "quota_exceeded", http_status: 429, started:)
      @error = t("playgrounds.create.quota_exceeded", limit: error.limit, plan: t("billings.plans.#{error.plan}"))
      render :show, status: :too_many_requests
    end

    def rate_limited
      @query = Serp::Query.from_params(params)
      @selected_key = nil
      @error = t("playgrounds.create.rate_limited")
      render :show, status: :too_many_requests
    end

    def log_search(status:, http_status:, started:, cached: false)
      Current.organization.searches.create!(
        api_key: @selected_key, engine: @query.engine.to_s.truncate(32), q: @query.q.to_s.delete("\0").truncate(512), params: logged_params,
        status:, http_status:, duration_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round, cached:
      )
    end

    def logged_params
      @query.attributes.slice("page", "country", "language", "no_cache").transform_values(&:to_s)
    end
end

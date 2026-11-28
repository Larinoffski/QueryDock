# GET /api/v1/search: validates, meters, serves a SERP (from the shared cache when possible) and
# logs the request as a Search. Order of checks: key, scope, rate limit, parameters, quota.
module Api
  module V1
    class SearchController < BaseController
      # engine and q are columns of Search; the rest goes to its params column.
      LOGGED_PARAMS = %w[page country language no_cache].freeze

      before_action { require_scope(:search) }
      # Per key, then per organization so that many keys do not multiply the throughput. Both count
      # every request, cached or not, no_cache included.
      rate_limit to: Rails.configuration.x.api.rate_limit, within: Rails.configuration.x.api.rate_window,
        by: -> { Current.api_key.token_digest }, with: :key_rate_limited, store: RateLimitStore.new, name: "key"
      rate_limit to: Rails.configuration.x.api.org_rate_limit, within: Rails.configuration.x.api.rate_window,
        by: -> { Current.organization.id }, with: :key_rate_limited, store: RateLimitStore.new, name: "org"
      around_action :record_search

      def show
        query = Serp::Query.from_params(params)
        raise Api::Error.new(:invalid_parameter, details: query.errors.full_messages.to_sentence) unless query.valid?

        organization = Current.organization
        api_key = Current.api_key
        at = Time.now.utc # one month for reserve and release, even across midnight
        raise Api::Error.new(:quota_exceeded, plan: organization.effective_plan, limit: organization.monthly_limit) unless Usage.reserve(organization, api_key, at:)

        begin
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          result, @cached = Serp.search(query)
          render json: payload(query, result, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
          Usage.bill(organization, at:)
        rescue StandardError
          Usage.release(organization, api_key, at:)
          raise
        end
      end

      private
        def payload(query, result, seconds)
          {
            search_metadata: { id: SecureRandom.uuid, status: "Success", engine: query.engine, created_at: Time.current.iso8601, total_time_taken: seconds.round(3), cached: @cached },
            search_parameters: query.to_echo,
            search_information: { total_results: result[:total_results], page: query.page },
            **result.slice(:organic_results, :ads, :related_questions, :related_searches, :pagination)
          }
        end

        def key_rate_limited
          rate_limited(Rails.configuration.x.api.rate_window)
        end

        # Lograge logs the length of q, never q itself (see config/initializers/lograge.rb).
        def append_info_to_payload(payload)
          super
          payload[:q_length] = params[:q].to_s.length
        end

        # Wraps the checks after the rate limits (and the scope check), so parameter and quota
        # refusals are logged. Not logged: 401 and 403 (they run before) and rate-limited requests
        # (a flood must not turn into a flood of rows). ADR 0027 lists the logged statuses.
        def record_search
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          begin
            yield
          rescue Api::Error => error
            @error_code = error.code
            render_error(error)
          end
          log_search(((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round)
        end

        # The log must never turn a served search into a 500: failures are reported and swallowed.
        def log_search(duration_ms)
          Current.organization.searches.create!(
            api_key: Current.api_key, engine: logged_value(:engine)&.truncate(32), q: logged_value(:q),
            params: request.query_parameters.slice(*LOGGED_PARAMS).transform_values { |value| logged_value(value) },
            status: @error_code&.to_s || "success", http_status: response.status, duration_ms:, cached: @cached || false
          )
        rescue StandardError => error
          Rails.error.report(error, handled: true, severity: :warning, context: { organization_id: Current.organization&.id })
        end

        # Raw client input, bounded and without NUL bytes (PostgreSQL rejects them).
        def logged_value(name_or_value)
          value = name_or_value.is_a?(Symbol) ? request.query_parameters[name_or_value.to_s] : name_or_value
          value&.to_s&.delete("\0")&.truncate(512)
        end
    end
  end
end

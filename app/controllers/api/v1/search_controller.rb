# GET /api/v1/search: validates, meters, serves a SERP (from the shared cache when possible) and
# logs the request as a Search. Order of checks: key, scope, rate limit, parameters, quota.
module Api
  module V1
    class SearchController < BaseController
      LOGGED_PARAMS = %w[engine q page country language no_cache].freeze

      before_action { require_scope(:search) }
      rate_limit to: Rails.configuration.x.api.rate_limit, within: Rails.configuration.x.api.rate_window,
        by: -> { Current.api_key.token_digest },
        with: -> { raise Api::Error.new(:rate_limited, headers: { "Retry-After" => Rails.configuration.x.api.rate_window.to_i.to_s }) }
      around_action :record_search

      def show
        query = Serp::Query.from_params(params)
        raise Api::Error.new(:invalid_parameter, details: query.errors.full_messages.to_sentence) unless query.valid?

        organization = Current.organization
        api_key = Current.api_key
        raise Api::Error.new(:quota_exceeded, plan: organization.plan, limit: organization.monthly_limit) unless Usage.reserve(organization, api_key)

        begin
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          result, @cached = Serp.search(query)
          render json: payload(query, result, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
        rescue StandardError
          Usage.release(organization, api_key)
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

        # Wraps the checks after the rate limit, so refused requests are logged too (rate-limited
        # ones are not: a flood must not turn into a flood of rows).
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

        def log_search(duration_ms)
          logged = request.query_parameters.slice(*LOGGED_PARAMS).transform_values { |value| value.to_s.truncate(512) }
          Current.organization.searches.create!(
            api_key: Current.api_key, engine: logged["engine"]&.truncate(32), q: logged["q"], params: logged,
            status: @error_code&.to_s || "success", http_status: response.status, duration_ms:, cached: @cached || false
          )
        end
    end
  end
end

# One metered search, shared by the JSON API and the playground (ADR 0034): reserves a unit of the
# organization's quota, serves the SERP (from the shared cache when possible), yields the result so
# the caller can deliver it, and only then bills it. A failure after the reserve releases it.
module Serp
  class Execution
    class QuotaExceeded < StandardError
      attr_reader :plan, :limit

      def initialize(plan:, limit:)
        @plan = plan
        @limit = limit
        super("quota exceeded")
      end
    end

    Result = Data.define(:payload, :cached, :seconds)

    def self.run(query, organization:, api_key:, &)
      new(query, organization, api_key).run(&)
    end

    def initialize(query, organization, api_key)
      @query = query
      @organization = organization
      @api_key = api_key
    end

    def run
      at = Time.now.utc # one month for reserve and release, even across midnight
      raise QuotaExceeded.new(plan: @organization.effective_plan, limit: @organization.monthly_limit) unless Usage.reserve(@organization, @api_key, at:)

      begin
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        result, cached = Serp.search(@query)
        seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        execution = Result.new(payload: payload(result, seconds, cached), cached:, seconds:)
        yield execution
        Usage.bill(@organization, at:)
        execution
      rescue StandardError
        Usage.release(@organization, @api_key, at:)
        raise
      end
    end

    private
      def payload(result, seconds, cached)
        {
          search_metadata: { id: SecureRandom.uuid, status: "Success", engine: @query.engine, created_at: Time.current.iso8601, total_time_taken: seconds.round(3), cached: },
          search_parameters: @query.to_echo,
          search_information: { total_results: result[:total_results], page: @query.page },
          **result.slice(:organic_results, :ads, :related_questions, :related_searches, :pagination)
        }
      end
  end
end

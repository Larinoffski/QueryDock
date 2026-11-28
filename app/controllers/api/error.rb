# An API error: a stable English code for machines and a message translated for the request's
# locale (ADR 0028). Raised anywhere in an API request and rendered by Api::BaseController.
module Api
  class Error < StandardError
    STATUSES = {
      unauthorized: 401, forbidden: 403, invalid_parameter: 400, not_found: 404, rate_limited: 429, quota_exceeded: 429
    }.freeze

    attr_reader :code, :headers

    def initialize(code, headers: {}, **interpolations)
      raise ArgumentError, "unknown API error code #{code.inspect}" unless STATUSES.key?(code)

      @code = code
      @headers = headers
      @interpolations = interpolations
      super(code.to_s)
    end

    def status = STATUSES.fetch(code)

    # Translated at render time, inside the request's locale.
    def translated_message
      I18n.t("api.errors.#{code}", **@interpolations)
    end
  end
end

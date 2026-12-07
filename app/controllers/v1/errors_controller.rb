# JSON 404 for unknown /v1 routes (no authentication: nothing is revealed).
module V1
  class ErrorsController < BaseController
    skip_before_action :authenticate_api_key

    def not_found
      raise V1::Error.new(:not_found)
    end
  end
end

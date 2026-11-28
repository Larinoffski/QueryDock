# JSON 404 for unknown /api routes (no authentication: nothing is revealed).
module Api
  class ErrorsController < BaseController
    skip_before_action :authenticate_api_key

    def not_found
      raise Api::Error.new(:not_found)
    end
  end
end

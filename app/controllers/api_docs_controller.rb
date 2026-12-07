# Public API reference: Swagger UI over docs/openapi.yaml (ADR 0042). The document is read from
# docs/, so the page and the contract test in test/integration/v1/openapi_test.rb share one file.
class ApiDocsController < ApplicationController
  allow_unauthenticated_access

  def show
  end

  def openapi
    send_file Rails.root.join("docs/openapi.yaml"), type: "application/yaml", disposition: "inline"
  end
end

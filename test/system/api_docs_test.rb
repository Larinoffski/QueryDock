require "application_system_test_case"

class ApiDocsTest < ApplicationSystemTestCase
  test "Swagger UI renders the operations of docs/openapi.yaml under the CSP" do
    visit api_docs_path

    assert_selector ".swagger-ui .opblock-summary-path", text: "/v1/results"
    assert_text "Get the results of a search"
  end
end

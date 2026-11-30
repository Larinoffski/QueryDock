require "test_helper"
require "json_schemer"

# Real responses must match docs/openapi.yaml (OpenAPI 3.1), so the document cannot drift.
class V1::OpenapiTest < ActionDispatch::IntegrationTest
  include ApiKeyTestHelper

  OPENAPI = JSONSchemer.openapi(YAML.safe_load_file(Rails.root.join("docs/openapi.yaml")))

  def assert_matches_schema(name)
    schema = OPENAPI.ref("#/components/schemas/#{name}")
    errors = schema.validate(response.parsed_body).map { |error| error["error"] }

    assert_empty errors, "response does not match #{name}"
  end

  test "the document is a valid OpenAPI 3.1 description" do
    assert_empty OPENAPI.validate.map { |error| error["error"] }
  end

  test "successful responses match ResultsResponse for both sources and several locales" do
    [ %w[google en us], %w[bing es es], %w[google pt-BR br], %w[bing en gb] ].each_with_index do |(source, language, country), index|
      get "/v1/results", params: { source:, query: "coffee beans", language:, country:, page: index + 1 }, headers: bearer(:acme)

      assert_response :success
      assert_matches_schema "ResultsResponse"
    end
  end

  test "error responses match Error" do
    get "/v1/results", params: { source: "yahoo", query: "x" }, headers: bearer(:acme)

    assert_response :bad_request
    assert_matches_schema "Error"
    get "/v1/results", params: { source: "google", query: "x" }

    assert_response :unauthorized
    assert_matches_schema "Error"
    get "/v1/results", params: { source: "google", query: "x" }, headers: bearer(:acme_no_scope)

    assert_response :forbidden
    assert_matches_schema "Error"
  end
end

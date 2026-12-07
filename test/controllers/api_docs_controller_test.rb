require "test_helper"

class ApiDocsControllerTest < ActionDispatch::IntegrationTest
  test "the docs page is public and mounts Swagger UI on the OpenAPI document" do
    get api_docs_path

    assert_response :success
    assert_select "[data-controller='api-docs'][data-api-docs-url-value='#{api_docs_openapi_path}']"
    assert_select "link[rel=stylesheet][href*='swagger-ui']"
  end

  test "the docs page asks Turbo for a full page load" do
    get api_docs_path

    assert_select "meta[name='turbo-visit-control'][content='reload']"
  end

  test "the docs page is translated" do
    get api_docs_path, headers: { "Accept-Language" => "es" }

    assert_select "h1", text: I18n.t("api_docs.show.title", locale: :es)
  end

  test "the OpenAPI document is served from docs/openapi.yaml" do
    get api_docs_openapi_path

    assert_response :success
    assert_equal "application/yaml", response.media_type
    assert_equal Rails.root.join("docs/openapi.yaml").read, response.body
  end

  test "other pages neither preload the Swagger UI bundle nor link its stylesheet" do
    get root_path

    assert_select "link[href*='swagger-ui']", count: 0
  end
end

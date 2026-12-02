require "test_helper"

class PlaygroundsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:carol) }

  def search(params = {})
    post playground_path, params: { engine: "google", q: "coffee beans" }.merge(params)
  end

  test "requires sign in" do
    sign_out
    get playground_path

    assert_redirected_to new_session_path
  end

  test "shows the form and says that searches are billed" do
    get playground_path

    assert_response :success
    assert_select "#playground-billing-note", /count against your monthly quota/
    assert_select "turbo-frame#playground form select[name=engine]"
    assert_select "select[name=api_key_id] option", text: "Playground session key"
  end

  test "runs a search through the API pipeline: usage and log" do
    assert_difference -> { Search.count } do
      search
    end
    log = Search.order(:id).last

    assert_equal [ 1, 1 ], [ Usage.count(organizations(:acme)), Usage.billable_count(organizations(:acme)) ]
    assert_equal [ "success", "google", "coffee beans", ApiKey::PLAYGROUND_NAME ], [ log.status, log.engine, log.q, log.api_key.name ]
  end

  test "shows the results, the raw JSON and the curl command" do
    search

    assert_response :success
    assert_select "#playground-result li", minimum: 10
    assert_select "#playground-result", /Related questions/
    assert_select "#raw-json code", /"organic_results"/
    assert_select "[data-clipboard-target=source]", /curl -H "Authorization: Bearer \$QUERYDOCK_KEY"/
    assert_select "[data-clipboard-target=source]", %r{/api/v1/search\?}
  end

  test "a chosen key gets the usage" do
    search(api_key_id: api_keys(:acme).id)

    assert_equal api_keys(:acme), Search.order(:id).last.api_key
    assert_equal 1, Usage.count_for_key(api_keys(:acme))
  end

  test "a key of another organization cannot be chosen" do
    search(api_key_id: api_keys(:globex).id)

    assert_response :not_found
  end

  test "invalid parameters answer 422 with the errors and use no quota" do
    search(q: "")

    assert_response :unprocessable_entity
    assert_select "#playground [role=alert]"
    assert_equal 0, Usage.count(organizations(:acme))
    assert_equal "invalid_parameter", Search.order(:id).last.status
  end

  test "the free plan hard cap refuses with a message" do
    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 100)

    search

    assert_response :too_many_requests
    assert_select "#playground-error", /monthly quota of 100 searches on the Free plan/
    assert_equal 100, Usage.count(organizations(:acme))
  end

  test "shares the organization rate limit with the API" do
    Rails.configuration.x.api.org_rate_limit.times { search }
    search

    assert_response :too_many_requests
    assert_select "#playground-error", /Too many requests/
  end

  test "results are not linked to fake external sites" do
    search

    assert_select "#playground-result a", 0
  end
end

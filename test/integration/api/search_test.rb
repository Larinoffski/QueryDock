require "test_helper"

class Api::SearchTest < ActionDispatch::IntegrationTest
  include ApiKeyTestHelper

  def search(params = {}, key: :acme, headers: {})
    get "/api/v1/search", params: { engine: "google", q: "coffee beans" }.merge(params), headers: (key ? bearer(key) : {}).merge(headers)
  end

  def json = response.parsed_body

  test "returns the documented JSON document" do
    search

    assert_response :success
    assert_equal "Success", json.dig("search_metadata", "status")
    assert_equal "google", json.dig("search_metadata", "engine")
    refute json.dig("search_metadata", "cached")
    assert_kind_of Float, json.dig("search_metadata", "total_time_taken")
    assert_equal({ "engine" => "google", "q" => "coffee beans", "page" => 1, "country" => "us", "language" => "en" }, json["search_parameters"])
    assert_equal 1, json.dig("search_information", "page")
  end

  test "the document lists organic results, questions, related searches and pagination" do
    search

    assert_equal 10, json["organic_results"].size
    assert_equal %w[position title link displayed_link snippet], json["organic_results"].first.keys
    assert_equal 4, json["related_questions"].size
    assert_equal 8, json["related_searches"].size
    assert_equal 1, json.dig("pagination", "current")
    assert_match(/start=10/, json.dig("pagination", "next"))
  end

  test "bing, page, country and language shape the result and are echoed" do
    search({ engine: "bing", page: 2, country: "ES", language: "es" })

    assert_response :success
    assert_equal({ "engine" => "bing", "q" => "coffee beans", "page" => 2, "country" => "es", "language" => "es" }, json["search_parameters"])
    assert_equal 11, json["organic_results"].first["position"]
    assert_match(/\.es\//, json["organic_results"].first["link"])
  end

  test "authenticates with the api_key query parameter" do
    get "/api/v1/search", params: { engine: "google", q: "tea", api_key: ApiKeyTestHelper::TOKENS[:acme] }

    assert_response :success
  end

  test "records last_used_at on the key" do
    assert_nil api_keys(:acme).last_used_at

    search

    assert_not_nil api_keys(:acme).reload.last_used_at
  end

  test "missing, malformed, unknown and revoked keys are 401 with a JSON error" do
    [ nil, :acme_revoked ].each do |key|
      search({}, key:)

      assert_response :unauthorized
      assert_equal "unauthorized", json.dig("error", "code")
    end
    search({}, key: nil, headers: { "Authorization" => "Bearer sk_nope" })

    assert_response :unauthorized
    search({}, key: nil, headers: { "Authorization" => "Basic abc" })

    assert_response :unauthorized
    assert_equal "application/json", response.media_type
  end

  test "a key without the search scope is 403" do
    search({}, key: :acme_no_scope)

    assert_response :forbidden
    assert_equal "forbidden", json.dig("error", "code")
  end

  test "invalid parameters are 400 invalid_parameter and counted nowhere" do
    [ { engine: "yahoo" }, { q: "" }, { q: "x" * 257 }, { page: 0 }, { page: 11 }, { country: "usa" }, { language: "klingon" } ].each do |bad|
      search(bad)

      assert_response :bad_request, bad.inspect
      assert_equal "invalid_parameter", json.dig("error", "code")
    end
    assert_equal 0, Usage.count(organizations(:acme))
  end

  test "error messages follow Accept-Language, codes stay English" do
    search({ engine: "yahoo" }, headers: { "Accept-Language" => "es" })

    assert_equal "invalid_parameter", json.dig("error", "code")
    assert_match(/Parámetro no válido: motor/, json.dig("error", "message"))
    search({}, key: nil, headers: { "Accept-Language" => "es-MX,es;q=0.9" })

    assert_equal "unauthorized", json.dig("error", "code")
    assert_match(/clave de API/, json.dig("error", "message"))
    search({ engine: "yahoo" }, headers: { "Accept-Language" => "fr" })

    assert_match(/Invalid parameter: engine is not included in the list/, json.dig("error", "message"))
    assert_includes response.headers["Vary"], "Accept-Language"
  end

  test "unknown API routes and methods are a JSON 404" do
    get "/api/v1/nothing"

    assert_response :not_found
    assert_equal "not_found", json.dig("error", "code")
    post "/api/v1/search"

    assert_response :not_found
    assert_equal "application/json", response.media_type
  end

  test "the second identical search is a cache hit, also across organizations, and no_cache bypasses" do
    search

    refute json.dig("search_metadata", "cached")
    first = json["organic_results"]

    search({ q: "  COFFEE beans " }, key: :globex)

    assert json.dig("search_metadata", "cached")
    assert_equal first, json["organic_results"]

    search({ no_cache: "true" })

    refute json.dig("search_metadata", "cached")
    assert_equal first, json["organic_results"]
  end

  test "every request counts for usage, cached or not, per organization" do
    3.times { search }
    search({}, key: :globex)

    assert_equal 3, Usage.count(organizations(:acme))
    assert_equal 3, Usage.count_for_key(api_keys(:acme))
    assert_equal 1, Usage.count(organizations(:globex))
  end

  test "the free plan hard cap answers 429 quota_exceeded and does not count" do
    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 100)

    search

    assert_response :too_many_requests
    assert_equal "quota_exceeded", json.dig("error", "code")
    assert_match(/100 searches on the free plan/, json.dig("error", "message"))
    assert_equal 100, Usage.count(organizations(:acme))
    assert_equal "quota_exceeded", Search.where(organization: organizations(:acme)).last.status
  end

  test "pro plan allows overage" do
    key = ApiKey.issue!(organization: organizations(:initech), name: "pro")
    Usage.redis.call("SET", Usage.organization_key(organizations(:initech), Time.now.utc), 5_000)

    get "/api/v1/search", params: { engine: "bing", q: "x" }, headers: { "Authorization" => "Bearer #{key.plaintext}" }

    assert_response :success
    assert_equal 5_001, Usage.count(organizations(:initech))
  end

  test "rate limit per key: 429 rate_limited with Retry-After, other keys unaffected" do
    limit = Rails.configuration.x.api.rate_limit
    limit.times { search({ engine: "bing" }, key: :globex) }
    search({}, key: :globex)

    assert_response :too_many_requests
    assert_equal "rate_limited", json.dig("error", "code")
    assert_equal Rails.configuration.x.api.rate_window.to_i.to_s, response.headers["Retry-After"]
    search

    assert_response :success
  end

  test "rate-limited requests are not logged and are not metered" do
    limit = Rails.configuration.x.api.rate_limit
    (limit + 3).times { search({}, key: :globex) }

    assert_equal limit, Search.where(organization: organizations(:globex)).count
    assert_equal limit, Usage.count(organizations(:globex))
  end

  test "every authenticated request is logged as a Search, failures included" do
    search
    search({ page: 99 })

    ok, bad = Search.where(organization: organizations(:acme)).order(:id).to_a

    assert_equal [ "success", 200, "google", "coffee beans", api_keys(:acme) ], [ ok.status, ok.http_status, ok.engine, ok.q, ok.api_key ]
    assert_equal({}, ok.params, "engine and q are columns, not repeated in params")
    assert_not ok.cached
    assert_operator ok.duration_ms, :>=, 0
    assert_equal [ "invalid_parameter", 400 ], [ bad.status, bad.http_status ]
    assert_equal({ "page" => "99" }, bad.params)
  end

  test "a key of one organization never reaches another's data" do
    search({}, key: :globex)
    search({ q: "tea" }, key: :acme)

    assert_equal %w[coffee\ beans], Search.where(organization: organizations(:globex)).pluck(:q)
    assert_equal %w[tea], Search.where(organization: organizations(:acme)).pluck(:q)
    assert_equal 1, Usage.count(organizations(:globex))
    assert_equal 1, Usage.count_for_key(api_keys(:acme))
    assert_equal api_keys(:globex), Search.where(organization: organizations(:globex)).first.api_key
  end

  test "a failing search releases the reserved quota" do
    with_class_method(Serp, :search, ->(*) { raise "boom" }) do
      assert_raises(RuntimeError) { search }
    end

    assert_equal 0, Usage.count(organizations(:acme))
    assert_equal 0, Usage.billable_count(organizations(:acme))
  end

  test "a served search is also counted as billable, a refused or failed one is not" do
    search

    assert_equal 1, Usage.billable_count(organizations(:acme))

    Usage.redis.call("SET", Usage.organization_key(organizations(:acme), Time.now.utc), 100)
    search

    assert_response :too_many_requests
    assert_equal 1, Usage.billable_count(organizations(:acme))
  end

  test "control characters in any string parameter are 400" do
    [ { q: "a\u0007b" }, { engine: "go\ngle" }, { country: "u\u0000" }, { language: "e\u0001" } ].each do |bad|
      search(bad)

      assert_response :bad_request, bad.inspect
      assert_equal "invalid_parameter", json.dig("error", "code")
    end
    get "/api/v1/search?engine=google&q=tea%00", headers: bearer(:acme)

    assert_response :bad_request
    assert_equal 0, Usage.count(organizations(:acme))
  end

  test "page and no_cache are strict" do
    [ { page: "1abc" }, { page: "2.7" }, { page: "-1" }, { page: " 3" }, { no_cache: "garbage" }, { no_cache: "yes" } ].each do |bad|
      search(bad)

      assert_response :bad_request, bad.inspect
    end
    search({ page: "3", no_cache: "1" })

    assert_response :success
    assert_equal 3, json.dig("search_parameters", "page")
  end

  test "a failing search log never turns a served search into a 500" do
    reported = []
    subscriber = Object.new
    subscriber.define_singleton_method(:report) { |error, **| reported << error }
    Rails.error.subscribe(subscriber)

    with_class_method(Search, :new, ->(*) { raise ActiveRecord::StatementInvalid, "boom" }) { search }

    assert_response :success
    assert_equal 1, reported.size
  ensure
    Rails.error.unsubscribe(subscriber)
  end

  test "NUL bytes in a logged value are stripped" do
    get "/api/v1/search?engine=google&q=tea&country=us%00x", headers: bearer(:acme)

    assert_response :bad_request
    assert_equal "usx", Search.where(organization: organizations(:acme)).last.params["country"]
  end

  test "403 and 401 are not logged" do
    search({}, key: :acme_no_scope)
    search({}, key: nil)

    assert_equal 0, Search.count
  end

  test "the organization rate limit is shared by all its keys, no_cache included" do
    second = ApiKey.issue!(organization: organizations(:acme), name: "second")
    first_key = Rails.configuration.x.api.rate_limit
    first_key.times { search({ no_cache: "true" }) }
    (Rails.configuration.x.api.org_rate_limit - first_key).times do
      get "/api/v1/search", params: { engine: "google", q: "x" }, headers: { "Authorization" => "Bearer #{second.plaintext}" }

      assert_response :success
    end
    get "/api/v1/search", params: { engine: "google", q: "x" }, headers: { "Authorization" => "Bearer #{second.plaintext}" }

    assert_response :too_many_requests
    assert_equal "rate_limited", json.dig("error", "code")
    assert_predicate response.headers["Retry-After"], :present?
  end

  test "the client IP is rate limited before authentication" do
    Rails.configuration.x.api.ip_rate_limit.times { search({}, key: nil) }
    search({}, key: nil)

    assert_response :too_many_requests
    assert_equal "rate_limited", json.dig("error", "code")
    search

    assert_response :too_many_requests
  end

  test "the search is logged with the length of q, never q" do
    payload = nil
    subscriber = ActiveSupport::Notifications.subscribe("process_action.action_controller") { |event| payload = event.payload }

    search({ q: "secret words" })

    assert_equal 12, payload[:q_length]
    assert_equal "[FILTERED]", payload[:params]["q"]
    assert_not_includes SensitivePath.filter("/api/v1/search?q=secret+words&engine=google"), "secret"
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end
end

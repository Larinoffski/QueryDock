require "test_helper"

class Serp::QueryTest < ActiveSupport::TestCase
  test "defaults and normalization" do
    query = Serp::Query.from_params(ActionController::Parameters.new(engine: " Google ", q: "  Coffee   Beans ", page: "", country: "US", language: nil))

    assert_predicate query, :valid?
    assert_equal({ engine: "google", q: "Coffee Beans", page: 1, country: "us", language: "en" }, query.to_echo)
    assert_equal "serp:google:coffee beans:1:us:en", query.cache_key
  end

  test "cache key ignores case and spacing of q and ignores no_cache" do
    a = Serp::Query.new(engine: "bing", q: "Tea ", no_cache: true)
    b = Serp::Query.new(engine: "bing", q: "tea")

    assert_equal a.cache_key, b.cache_key
  end

  test "rejects invalid parameters" do
    {
      { engine: "yahoo", q: "x" } => :engine,
      { engine: "google" } => :q,
      { engine: "google", q: "x" * 257 } => :q,
      { engine: "google", q: "x", page: 0 } => :page,
      { engine: "google", q: "x", page: 11 } => :page,
      { engine: "google", q: "x", page: "abc" } => :page,
      { engine: "google", q: "x", country: "usa" } => :country,
      { engine: "google", q: "x", language: "english" } => :language
    }.each do |params, attribute|
      query = Serp::Query.new(params)

      assert_not query.valid?, params.inspect
      assert_includes query.errors.attribute_names, attribute
    end
  end

  test "accepts a language with a region" do
    assert_predicate Serp::Query.new(engine: "google", q: "x", language: "pt-BR"), :valid?
  end
end

require "test_helper"

class Serp::QueryTest < ActiveSupport::TestCase
  test "defaults and normalization" do
    query = Serp::Query.from_params(ActionController::Parameters.new(source: " Google ", query: "  Coffee   Beans ", page: "", country: "US", language: nil))

    assert_predicate query, :valid?
    assert_equal({ source: "google", query: "Coffee Beans", page: 1, country: "us", language: "en" }, query.to_echo)
    assert_equal "serp:google:coffee beans:1:us:en", query.cache_key
  end

  test "cache key ignores case and spacing of query and ignores no_cache" do
    a = Serp::Query.new(source: "bing", query: "Tea ", no_cache: true)
    b = Serp::Query.new(source: "bing", query: "tea")

    assert_equal a.cache_key, b.cache_key
  end

  test "rejects invalid parameters" do
    {
      { source: "yahoo", query: "x" } => :source,
      { source: "google" } => :query,
      { source: "google", query: "x" * 257 } => :query,
      { source: "google", query: "x", page: 0 } => :page,
      { source: "google", query: "x", page: 11 } => :page,
      { source: "google", query: "x", page: "abc" } => :page,
      { source: "google", query: "x", country: "usa" } => :country,
      { source: "google", query: "x", language: "english" } => :language
    }.each do |params, attribute|
      query = Serp::Query.new(params)

      assert_not query.valid?, params.inspect
      assert_includes query.errors.attribute_names, attribute
    end
  end

  test "accepts a language with a region" do
    assert_predicate Serp::Query.new(source: "google", query: "x", language: "pt-BR"), :valid?
  end
end

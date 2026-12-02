require "test_helper"

class SerpTest < ActiveSupport::TestCase
  def query(**overrides)
    Serp::Query.new({ source: "google", query: "coffee beans" }.merge(overrides))
  end

  test "search generates on a miss and serves the cache on a hit" do
    first, first_cached = Serp.search(query)
    second, second_cached = Serp.search(query(query: "  Coffee BEANS"))

    assert_not first_cached
    assert second_cached
    assert_equal first, second
    assert_equal 10, first[:organic].size
  end

  test "no_cache regenerates and refreshes the entry" do
    Rails.cache.write(query.cache_key, { stale: true })

    result, cached = Serp.search(query(no_cache: true))

    assert_not cached
    assert_not result.key?(:stale)
    assert_equal result, Serp.search(query).first
  end

  test "entries expire after an hour" do
    Serp.search(query)

    travel 61.minutes do
      assert_not Serp.search(query).last
    end
  end

  test "the cache entry is keyed by search parameters only, never by tenant" do
    assert_equal "serp:google:coffee beans:1:us:en", query.cache_key
  end
end

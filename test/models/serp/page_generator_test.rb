require "test_helper"

class Serp::PageGeneratorTest < ActiveSupport::TestCase
  def query(**overrides)
    Serp::Query.new({ source: "google", query: "coffee beans", page: 1, country: "us", language: "en" }.merge(overrides))
  end

  test "the same query always renders the same HTML" do
    assert_equal Serp::PageGenerator.html(query), Serp::PageGenerator.html(query)
    assert_equal Serp::PageGenerator.html(query(query: " Coffee   BEANS ")), Serp::PageGenerator.html(query)
  end

  test "each parameter changes the page" do
    base = Serp::PageGenerator.html(query)

    [ { source: "bing" }, { query: "tea" }, { page: 2 }, { country: "es" }, { language: "es" } ].each do |change|
      assert_not_equal base, Serp::PageGenerator.html(query(**change)), "changing #{change}"
    end
  end

  test "Google and Bing pages use different markup" do
    google = Nokogiri::HTML(Serp::PageGenerator.html(query))
    bing = Nokogiri::HTML(Serp::PageGenerator.html(query(source: "bing")))

    assert_equal 10, google.css("#rso div.g").size
    assert_empty bing.css("#rso div.g")
    assert_equal 10, bing.css("li.b_algo").size
    assert_empty google.css("li.b_algo")
  end

  test "pages have ten organic results, up to three ads, related questions and searches" do
    page = Serp::PageGenerator.new(query(query: "running shoes")).page

    assert_equal 10, page.organic.size
    assert_includes 0..3, page.ads.size
    assert_equal 4, page.questions.size
    assert_equal 8, page.related.size
    assert_equal 10, page.organic.map(&:url).uniq.size
  end

  test "country shapes domains and language shapes wording" do
    spain = Serp::PageGenerator.new(query(country: "es", language: "es")).page
    britain = Serp::PageGenerator.new(query(country: "gb")).page

    assert(spain.organic.all? { |result| result.url.include?(".es/") })
    assert(britain.organic.all? { |result| result.url.include?(".co.uk/") })
    assert_match(/Aproximadamente/, Serp::PageGenerator.html(query(language: "es")))
    assert_match(/About/, Serp::PageGenerator.html(query))
  end

  test "unknown languages fall back to English wording" do
    assert_match(/About/, Serp::PageGenerator.html(query(language: "xx")))
  end

  test "page numbers move the pagination markers" do
    result = Serp.parse("google", Serp::PageGenerator.html(query(page: 4)))

    assert_equal 4, result[:pagination][:page]
    assert_equal 31, result[:organic].first[:position]
    assert_equal 5, result[:pagination][:next_page]
    assert_equal((1..10).to_a, result[:pagination][:pages])
  end

  test "generator and parser round-trip titles, links and counts for random queries" do
    rng = Random.new(2026)
    words = %w[coffee café tea laptop ñandú "quoted" a&b <b>x</b> rails 東京 100%]

    50.times do
      q = Array.new(rng.rand(1..4)) { words.sample(random: rng) }.join(" ")
      source = Serp::SOURCES.sample(random: rng)
      query = Serp::Query.new(source:, query: q, page: rng.rand(1..10), country: %w[us es gb de jp].sample(random: rng), language: %w[en es fr].sample(random: rng))
      generator = Serp::PageGenerator.new(query)

      parsed = Serp.parse(source, generator.html)
      page = generator.page

      assert_equal page.organic.map(&:title), parsed[:organic].pluck(:title), "titles for #{query.to_echo}"
      assert_equal page.organic.map(&:url), parsed[:organic].pluck(:url), "links for #{query.to_echo}"
      assert_equal page.organic.map(&:snippet), parsed[:organic].pluck(:snippet)
      assert_equal page.ads.map(&:url), parsed[:ads].pluck(:url)
      assert_equal page.questions.map(&:question), parsed[:questions].pluck(:question)
      assert_equal page.related, parsed[:related]
      assert_equal page.total_results, parsed[:total_results]
      assert_equal query.page, parsed[:pagination][:page]
    end
  end
end

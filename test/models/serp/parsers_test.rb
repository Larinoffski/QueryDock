require "test_helper"

# Golden files: HTML pages under test/fixtures/files/serp parse to the committed JSON. The HTML is
# frozen (it was produced once by Serp::PageGenerator), so a parser change that alters the output
# shows up as a diff of the JSON.
class Serp::ParsersTest < ActiveSupport::TestCase
  Dir[Rails.root.join("test/fixtures/files/serp/*.html")].each do |path|
    name = File.basename(path, ".html")
    engine = name.split("_").first

    test "#{name} parses to the golden JSON" do
      expected = JSON.parse(File.read(path.sub(/\.html\z/, ".json")))

      actual = JSON.parse(JSON.generate(Serp.parse(engine, File.read(path))))

      assert_equal expected, actual
    end
  end

  test "an empty page parses to empty collections" do
    %w[google bing].each do |engine|
      result = Serp.parse(engine, "<html><body></body></html>")

      assert_equal 0, result[:total_results]
      assert_empty result[:organic]
      assert_empty result[:ads]
      assert_equal 1, result[:pagination][:page]
      assert_nil result[:pagination][:next_page]
      assert_equal [ 1 ], result[:pagination][:pages]
    end
  end

  test "Google result links are unwrapped from the redirect" do
    html = '<div id="rso"><div class="g"><a href="/url?q=https%3A%2F%2Fexample.org%2Fa%3Fb%3D1&amp;sa=U"><h3>T</h3></a></div></div>'

    assert_equal "https://example.org/a?b=1", Serp.parse("google", html)[:organic].first[:url]
  end

  test "selectors are translated to XPath once, not on every parse" do
    html = File.read(Dir[Rails.root.join("test/fixtures/files/serp/google_*.html")].first)
    Serp.parse("google", html)
    translated = Serp::Parsers::Base.translated_selectors

    assert_not_empty translated
    Serp.parse("google", html)

    assert_equal translated, Serp::Parsers::Base.translated_selectors
  end
end

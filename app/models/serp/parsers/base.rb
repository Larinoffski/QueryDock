# Parses an engine's results page into one normalized Hash:
#
#   { total_results:, organic_results: [{ position:, title:, link:, displayed_link:, snippet: }],
#     ads: [{ position:, title:, link:, displayed_link:, description: }],
#     related_questions: [{ question:, snippet:, title:, link: }], related_searches: [{ query: }],
#     pagination: { current:, next:, other_pages: { "2" => url } } }
#
# Subclasses name the engine's selectors; the structure and numbering live here.
module Serp
  module Parsers
    class Base
      PER_PAGE = 10

      # CSS selectors translated to XPath once per process (Node#css and #at_css translate on every
      # call; measured 1.7x slower than at_xpath for the same query, docs/performance.md). One map
      # per scope kind, keyed by the selector string, so a lookup allocates nothing.
      DOCUMENT_XPATHS = Concurrent::Map.new
      NODE_XPATHS = Concurrent::Map.new

      def self.translated_selectors = (DOCUMENT_XPATHS.keys + NODE_XPATHS.keys).sort

      def self.parse(html)
        new(Nokogiri::HTML(html)).parse
      end

      def initialize(doc)
        @doc = doc
      end

      def parse
        pagination = pagination()
        offset = (pagination[:current] - 1) * PER_PAGE
        {
          total_results: total_results,
          organic_results: organic_results(offset),
          ads: ads,
          related_questions: related_questions,
          related_searches: related_searches.map { |query| { query: } },
          pagination: pagination
        }
      end

      private
        # Descendants of a node (or of the document) matching a CSS selector, like Node#css.
        def all(scope, selector)
          scope.xpath(xpath_for(scope, selector))
        end

        # First match, like Node#at_css.
        def one(scope, selector)
          scope.at_xpath(xpath_for(scope, selector))
        end

        def xpath_for(scope, selector)
          document = scope.is_a?(Nokogiri::XML::Document)
          (document ? DOCUMENT_XPATHS : NODE_XPATHS).compute_if_absent(selector) do
            Nokogiri::CSS.xpath_for(selector, prefix: document ? "//" : ".//").first.freeze
          end
        end

        def clean(node)
          node&.text.to_s.squish
        end

        def digits(text)
          text.to_s.gsub(/\D/, "").to_i
        end

        def organic_results(offset)
          organic_nodes.each_with_index.map do |node, index|
            { position: offset + index + 1 }.merge(organic(node))
          end
        end

        def ads
          ad_nodes.each_with_index.map { |node, index| { position: index + 1 }.merge(ad(node)) }
        end
    end
  end
end

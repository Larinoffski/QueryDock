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

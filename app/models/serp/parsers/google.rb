# Parser for Serp::Markup::Google pages.
module Serp
  module Parsers
    class Google < Base
      private
        def total_results
          digits(one(@doc, "#result-stats")&.children&.first&.text)
        end

        def organic_nodes = all(@doc, "#rso div.g")

        def organic(node)
          anchor = one(node, "a")
          { title: clean(one(node, "h3")), url: unwrap(anchor&.[]("href")), display_url: clean(one(node, "cite")), snippet: clean(one(node, ".VwiC3b")) }
        end

        def ad_nodes = all(@doc, "#tads .uEierd")

        def ad(node)
          { title: clean(one(node, "[role=heading]")), url: one(node, "a")&.[]("href"), display_url: clean(one(node, ".x2VHCd")), snippet: clean(one(node, ".MUxGbd")) }
        end

        def questions
          all(@doc, ".related-question-pair").map do |node|
            { question: node["data-q"], answer: clean(one(node, ".hgKElc")), url: one(node, ".wDYxhc a")&.[]("href") }
          end
        end

        def related = all(@doc, "#botstuff a.k8XOCe").map { |node| clean(node) }

        def pagination
          page = digits(one(@doc, "td.YyVfkd")&.text).nonzero? || 1
          others = all(@doc, "table.AaVjTc td a.fl").map { |node| digits(clean(node)) }
          { page:, next_page: (page + 1 if one(@doc, "a#pnnext")), pages: (others + [ page ]).sort }
        end

        # Result links are redirects: /url?q=<target>&sa=U.
        def unwrap(href)
          return href unless href&.start_with?("/url?")

          Rack::Utils.parse_query(URI(href).query)["q"]
        end
    end
  end
end

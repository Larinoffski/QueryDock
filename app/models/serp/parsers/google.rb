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
          { title: clean(one(node, "h3")), link: unwrap(anchor&.[]("href")), displayed_link: clean(one(node, "cite")), snippet: clean(one(node, ".VwiC3b")) }
        end

        def ad_nodes = all(@doc, "#tads .uEierd")

        def ad(node)
          { title: clean(one(node, "[role=heading]")), link: one(node, "a")&.[]("href"), displayed_link: clean(one(node, ".x2VHCd")), description: clean(one(node, ".MUxGbd")) }
        end

        def related_questions
          all(@doc, ".related-question-pair").map do |node|
            { question: node["data-q"], snippet: clean(one(node, ".hgKElc")), title: clean(one(node, ".wDYxhc a h3")), link: one(node, ".wDYxhc a")&.[]("href") }
          end
        end

        def related_searches = all(@doc, "#botstuff a.k8XOCe").map { |node| clean(node) }

        def pagination
          other = all(@doc, "table.AaVjTc td a.fl").to_h { |node| [ clean(node), node["href"] ] }
          { current: digits(one(@doc, "td.YyVfkd")&.text).nonzero? || 1, next: one(@doc, "a#pnnext")&.[]("href"), other_pages: other }
        end

        # Result links are redirects: /url?q=<target>&sa=U.
        def unwrap(href)
          return href unless href&.start_with?("/url?")

          Rack::Utils.parse_query(URI(href).query)["q"]
        end
    end
  end
end

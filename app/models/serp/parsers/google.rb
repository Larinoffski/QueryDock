# Parser for Serp::Markup::Google pages.
module Serp
  module Parsers
    class Google < Base
      private
        def total_results
          digits(@doc.at_css("#result-stats")&.children&.first&.text)
        end

        def organic_nodes = @doc.css("#rso div.g")

        def organic(node)
          anchor = node.at_css("a")
          { title: clean(node.at_css("h3")), link: unwrap(anchor&.[]("href")), displayed_link: clean(node.at_css("cite")), snippet: clean(node.at_css(".VwiC3b")) }
        end

        def ad_nodes = @doc.css("#tads .uEierd")

        def ad(node)
          { title: clean(node.at_css("[role=heading]")), link: node.at_css("a")&.[]("href"), displayed_link: clean(node.at_css(".x2VHCd")), description: clean(node.at_css(".MUxGbd")) }
        end

        def related_questions
          @doc.css(".related-question-pair").map do |node|
            { question: node["data-q"], snippet: clean(node.at_css(".hgKElc")), title: clean(node.at_css(".wDYxhc a h3")), link: node.at_css(".wDYxhc a")&.[]("href") }
          end
        end

        def related_searches = @doc.css("#botstuff a.k8XOCe").map { |node| clean(node) }

        def pagination
          other = @doc.css("table.AaVjTc td a.fl").to_h { |node| [ clean(node), node["href"] ] }
          { current: digits(@doc.at_css("td.YyVfkd")&.text).nonzero? || 1, next: @doc.at_css("a#pnnext")&.[]("href"), other_pages: other }
        end

        # Result links are redirects: /url?q=<target>&sa=U.
        def unwrap(href)
          return href unless href&.start_with?("/url?")

          Rack::Utils.parse_query(URI(href).query)["q"]
        end
    end
  end
end

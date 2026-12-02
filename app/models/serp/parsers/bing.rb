# Parser for Serp::Markup::Bing pages.
module Serp
  module Parsers
    class Bing < Base
      private
        def total_results
          digits(@doc.at_css(".sb_count")&.text)
        end

        def organic_nodes = @doc.css("li.b_algo")

        def organic(node)
          { title: clean(node.at_css("h2 a")), link: node.at_css("h2 a")&.[]("href"), displayed_link: clean(node.at_css("cite")), snippet: clean(node.at_css(".b_caption p")) }
        end

        def ad_nodes = @doc.css("li.b_ad ul > li")

        def ad(node)
          { title: clean(node.at_css("h2 a")), link: node.at_css("h2 a")&.[]("href"), displayed_link: clean(node.at_css(".b_adurl cite")), description: clean(node.at_css(".b_caption p")) }
        end

        def related_questions
          @doc.css(".df_alaqs").map do |node|
            { question: clean(node.at_css(".rwrl_pri")), snippet: clean(node.at_css(".rwrl_sec p")), title: clean(node.at_css("a.b_citation")), link: node.at_css("a.b_citation")&.[]("href") }
          end
        end

        def related_searches = @doc.css(".b_rs li a").map { |node| clean(node) }

        def pagination
          other = @doc.css("nav.b_pag a.b_widePag[href]").reject { |node| node.matches?(".sb_pagN") }.to_h { |node| [ clean(node), node["href"] ] }
          { current: digits(@doc.at_css("nav.b_pag a[aria-current=page]")&.text).nonzero? || 1, next: @doc.at_css("nav.b_pag a.sb_pagN")&.[]("href"), other_pages: other }
        end
    end
  end
end

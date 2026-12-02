# Parser for Serp::Markup::Bing pages.
module Serp
  module Parsers
    class Bing < Base
      private
        def total_results
          digits(one(@doc, ".sb_count")&.text)
        end

        def organic_nodes = all(@doc, "li.b_algo")

        def organic(node)
          { title: clean(one(node, "h2 a")), link: one(node, "h2 a")&.[]("href"), displayed_link: clean(one(node, "cite")), snippet: clean(one(node, ".b_caption p")) }
        end

        def ad_nodes = all(@doc, "li.b_ad ul > li")

        def ad(node)
          { title: clean(one(node, "h2 a")), link: one(node, "h2 a")&.[]("href"), displayed_link: clean(one(node, ".b_adurl cite")), description: clean(one(node, ".b_caption p")) }
        end

        def related_questions
          all(@doc, ".df_alaqs").map do |node|
            { question: clean(one(node, ".rwrl_pri")), snippet: clean(one(node, ".rwrl_sec p")), title: clean(one(node, "a.b_citation")), link: one(node, "a.b_citation")&.[]("href") }
          end
        end

        def related_searches = all(@doc, ".b_rs li a").map { |node| clean(node) }

        def pagination
          other = all(@doc, "nav.b_pag a.b_widePag[href]").reject { |node| node.matches?(".sb_pagN") }.to_h { |node| [ clean(node), node["href"] ] }
          { current: digits(one(@doc, "nav.b_pag a[aria-current=page]")&.text).nonzero? || 1, next: one(@doc, "nav.b_pag a.sb_pagN")&.[]("href"), other_pages: other }
        end
    end
  end
end

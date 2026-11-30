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
          { title: clean(one(node, "h2 a")), url: one(node, "h2 a")&.[]("href"), display_url: clean(one(node, "cite")), snippet: clean(one(node, ".b_caption p")) }
        end

        def ad_nodes = all(@doc, "li.b_ad ul > li")

        def ad(node)
          { title: clean(one(node, "h2 a")), url: one(node, "h2 a")&.[]("href"), display_url: clean(one(node, ".b_adurl cite")), snippet: clean(one(node, ".b_caption p")) }
        end

        def questions
          all(@doc, ".df_alaqs").map do |node|
            { question: clean(one(node, ".rwrl_pri")), answer: clean(one(node, ".rwrl_sec p")), url: one(node, "a.b_citation")&.[]("href") }
          end
        end

        def related = all(@doc, ".b_rs li a").map { |node| clean(node) }

        def pagination
          page = digits(one(@doc, "nav.b_pag a[aria-current=page]")&.text).nonzero? || 1
          others = all(@doc, "nav.b_pag a.b_widePag[href]").reject { |node| node.matches?(".sb_pagN") }.map { |node| digits(clean(node)) }
          { page:, next_page: (page + 1 if one(@doc, "nav.b_pag a.sb_pagN")), pages: (others + [ page ]).sort }
        end
    end
  end
end

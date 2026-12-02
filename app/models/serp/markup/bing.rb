# Bing-like results page: ordered list #b_results of li.b_algo items (h2 > a title, b_caption with
# cite and p), li.b_ad ads, a b_rs related block, "People also ask" in b_ans and nav.b_pag paging.
module Serp
  module Markup
    module Bing
      def self.render(page)
        query = page.query
        wording = page.wording
        Nokogiri::HTML::Builder.new(encoding: "UTF-8") { |doc|
          doc.html(lang: query.language) {
            doc.head { doc.title "#{query.normalized_query} - Bing" }
            doc.body {
              doc.header(id: "b_header") { doc.input(name: "q", value: query.normalized_query, class: "b_searchbox") }
              doc.main(id: "b_content") {
                doc.div(class: "sb_count") { doc.text format(wording[:count_only], count: Markup.number(page.total_results, wording[:delimiter])) }
                doc.ol(id: "b_results") {
                  page.ads.each do |ad|
                    doc.li(class: "b_ad") {
                      doc.ul {
                        doc.li {
                          doc.div(class: "b_adurl") { doc.cite ad.displayed }
                          doc.h2 { doc.a(ad.title, href: ad.url) }
                          doc.div(class: "b_caption") {
                            doc.span wording[:sponsored], class: "b_adSlug"
                            doc.p ad.description
                          }
                        }
                      }
                    }
                  end
                  page.organic.each do |result|
                    doc.li(class: "b_algo") {
                      doc.h2 { doc.a(result.title, href: result.url) }
                      doc.div(class: "b_caption") {
                        doc.div(class: "b_attribution") { doc.cite result.displayed }
                        doc.p result.snippet, class: "b_lineclamp2"
                      }
                    }
                  end
                  doc.li(class: "b_ans") {
                    doc.h2 wording[:people_also_ask]
                    page.questions.each do |question|
                      doc.div(class: "df_alaqs") {
                        doc.div(class: "rwrl_pri") { doc.text question.question }
                        doc.div(class: "rwrl_sec") {
                          doc.p question.snippet
                          doc.a(question.title, href: question.url, class: "b_citation")
                        }
                      }
                    end
                  }
                }
                doc.aside(class: "b_rs") {
                  doc.h2 wording[:related_searches]
                  doc.ul {
                    page.related.each do |related|
                      doc.li { doc.a(related, href: "/search?q=#{CGI.escape(related)}") }
                    end
                  }
                }
                doc.nav(class: "b_pag", role: "navigation") {
                  doc.ul {
                    Serp::Query::PAGES.each do |number|
                      doc.li {
                        if number == query.page
                          doc.a(number.to_s, class: "sb_pagS sb_pagS_bp b_widePag sb_bp", "aria-current": "page")
                        else
                          doc.a(number.to_s, href: link(query, number), class: "b_widePag sb_bp")
                        end
                      }
                    end
                    doc.li { doc.a(wording[:next], href: link(query, query.page + 1), class: "sb_pagN sb_pagN_bp b_widePag sb_bp", title: "Next page") } if query.page < Serp::Query::PAGES.max
                  }
                }
              }
            }
          }
        }.to_html
      end

      def self.link(query, page)
        "https://www.bing.com/search?q=#{CGI.escape(query.normalized_query)}&setlang=#{query.language}&cc=#{query.country}&first=#{(page - 1) * 10 + 1}"
      end
    end
  end
end

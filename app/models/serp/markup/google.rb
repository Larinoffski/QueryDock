# Google-like results page: ads in #tads, organic results as div.g blocks with an h3 title and a
# /url?q= redirect link, "People also ask" blocks, related searches and a table pagination.
module Serp
  module Markup
    module Google
      def self.render(page)
        query = page.query
        wording = page.wording
        Nokogiri::HTML::Builder.new(encoding: "UTF-8") { |doc|
          doc.html(lang: query.language) {
            doc.head { doc.title "#{query.normalized_query} - Google Search" }
            doc.body {
              doc.form(id: "tsf", action: "/search") { doc.input(name: "q", value: query.normalized_query, class: "gLFyf") }
              doc.div(id: "result-stats") {
                doc.text format(wording[:results], count: Markup.number(page.total_results, wording[:delimiter]))
                doc.nobr " #{format(wording[:seconds], seconds: page.seconds)}"
              }
              doc.div(id: "tads") {
                page.ads.each do |ad|
                  doc.div(class: "uEierd") {
                    doc.a(href: ad.url, "data-rw": ad.url) {
                      doc.div(class: "CCgQ5 vCa9Yd QfkTvb") {
                        doc.span wording[:ad]
                        doc.span ad.displayed, class: "x2VHCd"
                      }
                      doc.div ad.title, role: "heading", class: "CCgQ5"
                    }
                    doc.div ad.description, class: "MUxGbd"
                  }
                end
              }
              doc.div(id: "rso") {
                page.organic.each do |result|
                  doc.div(class: "g") {
                    doc.div(class: "tF2Cxc") {
                      doc.a(href: "/url?q=#{CGI.escape(result.url)}&sa=U") {
                        doc.h3 result.title, class: "LC20lb MBeuO DKV0Md"
                        doc.cite result.displayed, class: "qLRx3b tjvcx"
                      }
                      doc.div result.snippet, class: "VwiC3b yXK7lf"
                    }
                  }
                end
                doc.div(class: "related-question-pair-group") {
                  doc.h2 wording[:people_also_ask]
                  page.questions.each do |question|
                    doc.div(class: "related-question-pair", "data-q": question.question) {
                      doc.div(class: "JlqpRe") { doc.span question.question }
                      doc.div(class: "wDYxhc") {
                        doc.div question.snippet, class: "hgKElc"
                        doc.a(href: question.url) { doc.h3 question.title }
                      }
                    }
                  end
                }
              }
              doc.div(id: "botstuff") {
                doc.h2 wording[:related_searches]
                page.related.each do |related|
                  doc.a(related, href: "/search?q=#{CGI.escape(related)}", class: "k8XOCe")
                end
              }
              doc.table(class: "AaVjTc") {
                doc.tr {
                  Serp::Query::PAGES.each do |number|
                    if number == query.page
                      doc.td(number.to_s, class: "YyVfkd")
                    else
                      doc.td { doc.a(number.to_s, href: link(query, number), class: "fl") }
                    end
                  end
                  doc.td { doc.a(wording[:next], href: link(query, query.page + 1), id: "pnnext") } if query.page < Serp::Query::PAGES.max
                }
              }
            }
          }
        }.to_html
      end

      def self.link(query, page)
        "https://www.google.com/search?q=#{CGI.escape(query.normalized_query)}&hl=#{query.language}&gl=#{query.country}&start=#{(page - 1) * 10}"
      end
    end
  end
end

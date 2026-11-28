# Engine-specific HTML for a Serp::Page: Markup::Google and Markup::Bing, each with .render(page).
module Serp
  module Markup
    # 1234567 -> "1,234,567" with the language's delimiter.
    def self.number(value, delimiter)
      value.to_s.reverse.scan(/\d{1,3}/).join(delimiter).reverse
    end
  end
end

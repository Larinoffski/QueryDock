# Content of one generated results page, before it is rendered as engine-specific HTML.
module Serp
  Organic = Data.define(:title, :url, :displayed, :snippet)
  Ad = Data.define(:title, :url, :displayed, :description)
  Question = Data.define(:question, :snippet, :title, :url)
  Page = Data.define(:query, :total_results, :seconds, :organic, :ads, :questions, :related, :wording)
end

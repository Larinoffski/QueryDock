# Renders a results page as HTML for a Serp::Query. Deterministic: the same (source, query, page,
# country, language) always yields the same bytes, from an RNG seeded with a digest of them.
# Google-like and Bing-like pages differ in structure and class names (Serp::Markup).
module Serp
  class PageGenerator
    PER_PAGE = 10
    MARKUP = { "google" => Markup::Google, "bing" => Markup::Bing }.freeze

    def self.html(query)
      new(query).html
    end

    def initialize(query)
      @query = query
      @wording = Lexicon.wording(query.language)
      @tld = Lexicon.tld(query.country)
    end

    def html
      MARKUP.fetch(@query.source).render(page)
    end

    def page
      @page ||= begin
        rng = rng_for(@query.source, @query.normalized_query, @query.page, @query.country, @query.language)
        stats = rng_for(@query.source, @query.normalized_query, @query.country, @query.language)
        Page.new(
          query: @query, total_results: stats.rand(12_000..980_000_000), seconds: stats.rand(18..95) / 100.0,
          organic: organic_results(rng), ads: ads(rng), questions: questions(rng), related: related_searches(rng), wording: @wording
        )
      end
    end

    private
      def rng_for(*parts)
        Random.new(Digest::SHA256.digest(parts.join("\0")).unpack1("Q>"))
      end

      def topic
        @topic ||= @query.normalized_query.split.map { |word| word.sub(/\A./, &:upcase) }.join(" ")
      end

      def slug
        @slug ||= @query.normalized_query.parameterize.presence || "result"
      end

      def fill(template, titlecase: false)
        format(template, q: titlecase ? topic : @query.normalized_query)
      end

      def organic_results(rng)
        brands = Lexicon::BRANDS.sample(PER_PAGE, random: rng)
        titles = @wording[:title_patterns].shuffle(random: rng)
        brands.each_with_index.map do |brand, index|
          host = "www.#{brand}.#{@tld}"
          path = "#{Lexicon::PATHS.sample(random: rng)}/#{slug}-#{rng.rand(100..999)}"
          Organic.new(
            title: "#{fill(titles[index % titles.size], titlecase: true)} | #{brand.capitalize}",
            url: "https://#{host}/#{path}", displayed: "https://#{host} › #{path.split("/").join(" › ")}",
            snippet: @wording[:snippets].sample(2, random: rng).map { |sentence| fill(sentence) }.join(" ")
          )
        end
      end

      def ads(rng)
        Lexicon::BRANDS.sample(rng.rand(0..3), random: rng).map do |brand|
          host = "www.#{brand}-shop.#{@tld}"
          Ad.new(
            title: fill(@wording[:ad_titles].sample(random: rng), titlecase: true), url: "https://#{host}/offer/#{slug}",
            displayed: host, description: @wording[:ad_descriptions].sample(random: rng)
          )
        end
      end

      def questions(rng)
        brands = Lexicon::BRANDS.sample(4, random: rng)
        @wording[:questions].sample(4, random: rng).zip(brands).map do |question, brand|
          host = "www.#{brand}.#{@tld}"
          Question.new(question: fill(question), snippet: fill(@wording[:answers].sample(random: rng)), title: "#{topic} | #{brand.capitalize}", url: "https://#{host}/faq/#{slug}")
        end
      end

      def related_searches(rng)
        @wording[:related].sample(8, random: rng).map { |template| fill(template) }
      end
  end
end

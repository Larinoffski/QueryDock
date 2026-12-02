# The in-house SERP algorithm (ADR 0024): pages are generated locally as HTML, one markup family per
# engine, and parsed back into one normalized structure. No search engine is ever contacted.
module Serp
  SOURCES = %w[google bing].freeze

  CACHE_TTL = 1.hour

  # Generates, parses and caches the SERP of a Serp::Query. The cache is shared across tenants (the
  # page is public data, ADR 0026); no_cache regenerates and refreshes the entry.
  # Returns [normalized result, cached].
  def self.search(query)
    unless query.no_cache
      cached = Rails.cache.read(query.cache_key)
      return [ cached, true ] if cached
    end

    result = parse(query.source, PageGenerator.html(query))
    Rails.cache.write(query.cache_key, result, expires_in: CACHE_TTL)
    [ result, false ]
  end

  # Normalized result of parsing a page; see Serp::Parsers.
  def self.parse(engine, html)
    Parsers.const_get(engine.to_s.camelize).parse(html)
  end
end

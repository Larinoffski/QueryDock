# 0024. SERP pages generated locally and parsed, no live scraping

## Status

Accepted

## Date

2026-11-28

## Context

The product is a SERP API, and its core is turning an engine's results page into structured data. Scraping real search engines in a demo breaks their terms of service, needs proxies and CAPTCHA handling, is flaky, and makes tests and benchmarks non-deterministic.

## Decision

`Serp::PageGenerator` renders an HTML results page for a `Serp::Query` (engine, q, page, country, language) from an RNG seeded with a digest of those values, so a page is reproducible byte for byte. Google-like and Bing-like pages have different structure and class names (`Serp::Markup::Google`, `Serp::Markup::Bing`); country changes domains, language changes wording. `Serp::Parsers::Google` and `Serp::Parsers::Bing` parse them with Nokogiri into one normalized structure (organic results, ads, related questions, related searches, pagination). No code path performs external HTTP; WebMock blocks it in tests. Parsers are tested with golden files and a generator-to-parser round-trip property test.

## Alternatives considered

- Scrape real engines: realistic, but legally and operationally out of scope for a demo.
- Return JSON built directly from the generator: skips the parsing step that is the point of the product.
- Third-party SERP data: a paid dependency for no gain.

## Consequences

Tests, benchmarks and load tests are deterministic and offline. The parsers are exercised against markup that mimics real engine structure, but real markup changes are not covered: pointing the parsers at live pages would need new fixtures and a fetch layer, which is out of scope.

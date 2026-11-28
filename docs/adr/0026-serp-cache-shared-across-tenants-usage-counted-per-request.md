# 0026. SERP cache shared across tenants, usage counted per request

## Status

Accepted

## Date

2026-11-28

## Context

Generating and parsing a results page costs CPU, and identical searches repeat. A search result page is public data, not tenant data, but customers are billed for searches.

## Decision

Parsed results are cached in `Rails.cache` (Redis outside tests) for one hour under a key built from the normalized parameters only: engine, query downcased and squished, page, country and language. The key has no organization id, so one organization's search warms the cache for all. `no_cache=true` skips the read and refreshes the entry. A cache hit is still a search for the customer: usage, quotas, rate limits and the `Search` log count every request regardless of cache.

## Alternatives considered

- A cache per organization: no cross-tenant sharing, a much lower hit rate for the same result.
- Billing only cache misses: customers would pay for our infrastructure luck; usage would be unpredictable.
- No cache: simplest, but wastes work on repeated searches and removes the cache-hit path from benchmarks.

## Consequences

Higher hit rate and predictable billing. The cache must never hold tenant-specific data; if results ever depend on the caller (personalization, per-customer proxies), the key must include the organization id. Timing differences between hit and miss are visible to all customers, which is acceptable for public data.

# Search API

## Purpose

`GET /v1/results` returns a search results page as JSON for an organization's API key, with rate limits, a monthly quota, a shared cache, metered billing and a log of requests. This page explains how a request travels through the code. The reference for callers (parameters, response, errors) is [api.md](../api.md) and [openapi.yaml](../openapi.yaml).

## How it works

A request passes these steps in order. Code: `app/controllers/v1/base_controller.rb`, `app/controllers/v1/results_controller.rb`, `app/models/serp/execution.rb`, `app/models/usage.rb`, `app/models/serp.rb`, `app/models/search.rb`.

1. **IP rate limit** (`V1::BaseController`). Per client IP (`API_IP_RATE_LIMIT` per `API_IP_RATE_WINDOW_SECONDS`), before authentication, so floods of bad keys are cut off. Over the limit: 429 `rate_limited` with `Retry-After`.
2. **Authentication.** The key comes from `Authorization: Bearer <key>` only. `ApiKey.authenticate` hashes it (SHA-256) and finds an active key by digest. No key, unknown or revoked: 401 `unauthorized`. On success `Current.api_key` and `Current.organization` are set and `last_used_at` is written at most once a minute.
3. **Scope.** The key must carry the `search` scope, else 403 `forbidden` (the playground's internal key has only `playground`).
4. **Key and organization rate limits** (`V1::ResultsController`). Per key (`API_RATE_LIMIT` per `API_RATE_WINDOW_SECONDS`) and per organization across all its keys (`API_ORG_RATE_LIMIT`, same window). Every request counts, cached or not, `no_cache` included. The counters live in `Rails.cache` (Redis) through `RateLimitStore`, which **fails open**: if Redis is down the request is let through and the failure is logged and reported.
5. **Parameters** (`Serp::Query.from_params`). Validated and normalized: `source` `google` or `bing`, `query` up to 256 characters without control characters, `page` 1 to 10, `country` two letters, `language` such as `en` or `pt-br`, `no_cache` strictly boolean. Invalid: 400 `invalid_parameter`. The query is lowercased and squished, so `"Coffee  Beans "` and `coffee beans` are one cache entry.
6. **Quota reserve** (`Serp::Execution`, `Usage.reserve`). One Lua script checks the hard cap and increments the organization and key counters atomically. Free organizations have a hard cap of 250 a month, so the 251st search gets 429 `quota_exceeded` and nothing is counted. Pro has no hard cap (10,000 included, overage is billed). The limit follows `effective_plan` ([billing.md](billing.md#plans-and-the-effective-plan)).
7. **Cache** (`Serp.search`). Key `serp:<source>:<normalized query>:<page>:<country>:<language>`, no organization id, TTL one hour, shared by all tenants because a results page is public data ([ADR 0026](../adr/0026-serp-cache-shared-across-tenants-usage-counted-per-request.md)). A hit skips generation. `no_cache=true` skips the read and refreshes the entry.
8. **Generator and parsers** (miss only). `Serp::PageGenerator` renders deterministic HTML for the engine (`Serp::Markup::Google` or `Bing`), seeded from a digest of the query; `Serp::Parsers::Google` or `Bing` parse it with Nokogiri into organic results, ads, questions, related searches and pagination ([ADR 0024](../adr/0024-serp-pages-generated-locally-and-parsed.md)). No external HTTP happens anywhere.
9. **Response and billing counter.** The payload (`request`, `results`, `info` and `pagination`, built in `Serp::Execution`) is rendered, then `Usage.bill` increments the `billable:` counter. If anything between reserve and bill raised, `Usage.release` undoes the reservation, so only served searches count and the billable counter never goes down.
10. **Search log** (`record_search` around action, `Search.log`). One `Search` row for every request that passed authentication, scope and rate limits, so 400 and quota refusals are logged and 401, 403 and rate-limited requests are not ([ADR 0027](../adr/0027-json-errors-with-a-stable-code-and-a-translated-message.md)). Logging failures are reported and swallowed so a served search never becomes a 500. A served search triggers the dashboard refresh (`after_create_commit`, see [dashboard-and-playground.md](dashboard-and-playground.md#live-dashboard)).

The playground calls the same `Serp::Execution` in process ([ADR 0034](../adr/0034-playground-calls-the-search-pipeline-in-process-and-is-billed-like-the-api.md)); it is described in [dashboard-and-playground.md](dashboard-and-playground.md#playground).

Errors are `V1::Error` values with a stable English `code` and a message translated by `Localizable` (`?locale=` or `Accept-Language`); `V1::BaseController` renders them inside the locale block. Unknown `/v1/*` paths answer a JSON 404 without authentication.

## Data model touched

- PostgreSQL: `api_keys` (digest, prefix, scopes, `revoked_at`, `last_used_at`), `searches` (organization, key, `engine` and `q` columns holding `source` and `query`, `params` jsonb, status, HTTP status, duration, `cached`), `organizations` (plan fields).
- Redis: `usage:org:<id>:<YYYY-MM>`, `usage:org:<id>:key:<key id>:<YYYY-MM>` (quota, reserved and released), `billable:org:<id>:<YYYY-MM>` (served searches, billed), `serp:*` cache entries and the rate-limit counters. Counters expire after 45 days ([ADR 0025](../adr/0025-usage-metering-in-redis-per-organization-per-month.md)).

## Security and tenancy invariants

- Only a SHA-256 digest of a key is stored; the plaintext exists once, at creation ([ADR 0023](../adr/0023-api-keys-stored-as-sha-256-digests-with-a-visible-prefix.md)).
- Every counter key carries the organization id; a key reaches only its own organization's data. The cache holds no tenant-specific data; if results ever depend on the caller, the key must include the organization id ([ADR 0026](../adr/0026-serp-cache-shared-across-tenants-usage-counted-per-request.md)).
- Request logs never contain `query` or the key: `query` is a filtered parameter, the key travels only in the `Authorization` header, and Lograge logs `query_length` ([ADR 0028](../adr/0028-search-log-retention-and-no-raw-queries-in-request-logs.md)). Stored `Search` rows hold the raw query, so `PruneSearchesJob` deletes them after `SEARCH_LOG_RETENTION_DAYS`.
- The API controllers inherit from `ActionController::API`: no session, cookies or CSRF.
- The key is accepted only in the bearer header, so it never appears in URLs ([api.md](../api.md#authentication)).

## Configuration

| Variable | Meaning |
|---|---|
| `API_RATE_LIMIT`, `API_RATE_WINDOW_SECONDS` | Requests per key (and window of the organization limit) |
| `API_ORG_RATE_LIMIT` | Requests per organization, all keys |
| `API_IP_RATE_LIMIT`, `API_IP_RATE_WINDOW_SECONDS` | Requests per client IP before authentication |
| `SEARCH_LOG_RETENTION_DAYS` | Retention of `Search` rows, default 30 (see the note in [operations.md](operations.md#configuration-variables)) |
| `REDIS_URL` | Cache, rate limits and counters |

Plan limits are in code (`Organization::PLANS`: free 250 with a hard cap, pro 10,000 included). The cache TTL (`Serp::CACHE_TTL`, one hour) is also code. Values per environment: `envs/*.env`.

## How to verify by hand

```sh
make api-key ORG=demo-org NAME=docs        # prints a key once
export KEY=sk_...
curl -s -H "Authorization: Bearer $KEY" "http://localhost:3100/v1/results?source=google&query=coffee+beans" | head -c 400
```

- Repeat the same command: `request.cached` turns `true`; add `&no_cache=true` and it is `false` again.
- `source=yahoo` returns 400 `invalid_parameter`; with `-H "Accept-Language: es"` the message is Spanish; no key returns 401; `/v1/nope` returns a JSON 404.
- Local limit: send 70 requests in a loop ([walkthrough.md](../walkthrough.md#5-search-api)): the 61st answers 429 `rate_limited` with `Retry-After`.
- Quota: Demo Org is on the free plan; after 250 successful searches in a month the answer is 429 `quota_exceeded`. Counters: `make console`, then `Usage.count(Organization.find_by(slug: "demo-org"))` and `Usage.billable_count(Organization.find_by(slug: "demo-org"))`.
- Log: http://localhost:3100/dashboard shows the request in "latest requests".

## Tests

`test/integration/v1/results_test.rb` (pipeline, limits, errors), `billing_quota_test.rb` (quota and plans), `openapi_test.rb` (real responses validated against `docs/openapi.yaml`), `test/models/serp_test.rb`, `test/models/serp/{query,execution,page_generator,parsers}_test.rb`, `test/models/usage_test.rb`, `rate_limit_store_test.rb`, `search_test.rb`, `api_key_test.rb`, `test/jobs/prune_searches_job_test.rb`, `test/lib/sensitive_path_test.rb`.

## Known limits

- Only two sources, ten results per page, ten pages; results are generated, not real ([ADR 0024](../adr/0024-serp-pages-generated-locally-and-parsed.md)).
- Quota counters live in Redis. If Redis loses its data the quota and unreported usage are lost; the `searches` table allows rebuilding the quota counter by hand but nothing does it automatically ([ADR 0025](../adr/0025-usage-metering-in-redis-per-organization-per-month.md)).
- Near the hard cap a request can be refused while another in-flight request holds a reservation that is later released; a retry succeeds ([ADR 0025](../adr/0025-usage-metering-in-redis-per-organization-per-month.md)).
- Rate limits fail open: during a Redis outage the API is unthrottled.
- Per-IP limits use `request.remote_ip`; behind a proxy the trusted proxy setting must be right ([operations.md](operations.md#before-a-real-deployment)).
- The playground shares only the organization rate limit with the API, not the per-key limit.

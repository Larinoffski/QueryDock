# Search API

`GET /v1/results` returns the results page of a search source as JSON: organic results, ads, questions, related searches and pagination. Result pages are generated locally and parsed, no real search engine is called (ADR 0024). The machine-readable description is [openapi.yaml](openapi.yaml) (OpenAPI 3.1); a test validates real responses against it. The app renders it in Swagger UI at `/docs` ([api-docs.md](api-docs.md)).

## Getting a key

An API key belongs to an organization and is shown once, when it is created.

- Development: `make seed` prints one demo key per demo organization (development only). Seeding again does not print them again.
- Any environment: `make api-key ORG=demo-org NAME="CI"` runs `bin/rails api_keys:create ORG=<organization slug> NAME=<name>` and prints the key.

```sh
export KEY=sk_...   # the printed key
```

Only a SHA-256 digest of the key is stored, so a lost key cannot be recovered, only replaced (ADR 0023).

## Authentication

Send the key as a bearer token, the only accepted transport: there is no query-parameter alternative, so the key never ends up in URLs, proxy or load balancer access logs, browser history or the `Referer` header. Serve the API over TLS only and set HSTS at the edge.

```sh
curl -H "Authorization: Bearer $KEY" "http://localhost:3100/v1/results?source=google&query=coffee+beans"
```

## Parameters

| Parameter | Required | Description |
|---|---|---|
| `source` | yes | `google` or `bing` |
| `query` | yes | Query, up to 256 characters, no control characters |
| `page` | no | Integer 1 to 10, default 1 (ten organic results per page); `1abc` or `2.7` are rejected |
| `country` | no | ISO 3166-1 alpha-2 code, case-insensitive (echoed in lowercase), default `us`; changes the domains of the results |
| `language` | no | `en`, `es`, `pt-BR`, ..., default `en`; changes the wording (English and Spanish are translated, others fall back to English) |
| `no_cache` | no | `true`, `false`, `1` or `0` (anything else is rejected); `true` skips the one-hour cache but still counts against limits and quota |

```sh
curl -H "Authorization: Bearer $KEY" \
  "http://localhost:3100/v1/results?source=bing&query=caf%C3%A9+en+grano&page=2&country=mx&language=es"
```

## Response

```json
{
  "request": { "id": "5d1c...", "source": "google", "query": "coffee beans", "page": 1, "country": "us", "language": "en",
               "created_at": "2026-11-28T04:08:54Z", "duration_ms": 8, "cached": false },
  "results": {
    "organic": [
      { "position": 1, "title": "How to choose Coffee Beans | Bluelantern", "url": "https://www.bluelantern.com/articles/coffee-beans-499",
        "display_url": "https://www.bluelantern.com › articles › coffee-beans-499", "snippet": "Step-by-step help with coffee beans, ..." }
    ],
    "ads": [ { "position": 1, "title": "Shop coffee beans online", "url": "https://www.maplewood-shop.com/offer/coffee-beans", "display_url": "www.maplewood-shop.com", "snippet": "..." } ],
    "questions": [ { "question": "What is coffee beans?", "answer": "...", "url": "https://www.brightpath.com/faq/coffee-beans" } ],
    "related": [ "coffee beans near me" ]
  },
  "info": { "total_results": 453025461 },
  "pagination": { "page": 1, "next_page": 2, "pages": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] }
}
```

`position` counts across pages (page 2 starts at 11). `ads` has 0 to 3 entries. `pagination.next_page` is `null` on page 10. `request.duration_ms` is the time spent serving this response: generating and parsing the page on a cache miss, the cache lookup on a hit. Google-like and Bing-like pages have different markup, so the same query gives different results per source.

## Errors

Every error has the shape `{ "error": { "code": "...", "message": "..." } }`. `code` is stable English; `message` is translated by `Accept-Language` (`en`, `es`) (ADR 0027).

| Status | `code` | When |
|---|---|---|
| 400 | `invalid_parameter` | Missing or invalid parameter |
| 401 | `unauthorized` | Missing, unknown or revoked key |
| 403 | `forbidden` | The key lacks the `search` scope |
| 404 | `not_found` | Unknown path under `/v1` |
| 429 | `rate_limited` | Too many requests for this key; see `Retry-After` |
| 429 | `quota_exceeded` | The plan's monthly hard cap is used up |

```sh
curl -i -H "Accept-Language: es" "http://localhost:3100/v1/results?source=yahoo&query=x" -H "Authorization: Bearer $KEY"
# HTTP/1.1 400 Bad Request
# {"error":{"code":"invalid_parameter","message":"Parámetro no válido: source no está incluido en la lista."}}
```

## Limits, quota and cache

- **Rate limits** (configured in the files under `envs/`), all answering 429 `rate_limited` with a `Retry-After` header and counting every request, cached or not (`no_cache` included): per API key (`API_RATE_LIMIT` per `API_RATE_WINDOW_SECONDS`), per organization across all its keys (`API_ORG_RATE_LIMIT`, same window) and per client IP before authentication (`API_IP_RATE_LIMIT` per `API_IP_RATE_WINDOW_SECONDS`, so bad or missing keys cannot flood the app). Counters live in the Redis cache store.
- **Quota**: searches are counted per organization and calendar month (UTC), in Redis (ADR 0025). Free plan: 250 searches, hard cap (429 `quota_exceeded`, nothing is counted). Pro: 10,000 included, overage allowed and billed through Stripe (ADR 0031). The limits follow the organization's effective plan: a canceled or unpaid subscription, or one past due for longer than the grace period (`STRIPE_PAST_DUE_GRACE_DAYS`), is back on the free hard cap. Every successful request counts, cache hit or not; failed requests (400, 401, 403, 429) do not. Stripe details: [stripe.md](stripe.md).
- **Cache**: results are cached for one hour per (source, normalized `query`, page, country, language), shared across organizations because a results page is public data (ADR 0026). `request.cached` tells whether the response came from the cache; `no_cache=true` bypasses it.
- **History and retention**: authenticated requests that pass the scope and rate-limit checks are stored as a `Search` row (organization, key, source and `query` in the `engine` and `q` columns, other parameters, status, duration, cached) for the dashboard, so 400 and quota refusals are logged and 401, 403 and rate-limited requests are not (ADR 0027). Because rows hold raw client input, `PruneSearchesJob` deletes rows older than `SEARCH_LOG_RETENTION_DAYS` (default 30) every day (ADR 0028). Request logs never contain `query` (only its length) or the key.

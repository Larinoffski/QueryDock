# Search API

`GET /api/v1/search` returns the results page of a search engine as JSON: organic results, ads, related questions, related searches and pagination. Result pages are generated locally and parsed, no real search engine is called (ADR 0024). The machine-readable description is [openapi.yaml](openapi.yaml) (OpenAPI 3.1); a test validates real responses against it.

## Getting a key

An API key belongs to an organization and is shown once, when it is created.

- Development: `make seed` prints one demo key per demo organization (development only). Seeding again does not print them again.
- Any environment: `make api-key ORG=demo-org NAME="CI"` runs `bin/rails api_keys:create ORG=<organization slug> NAME=<name>` and prints the key.

```sh
export KEY=sk_...   # the printed key
```

Only a SHA-256 digest of the key is stored, so a lost key cannot be recovered, only replaced (ADR 0023).

## Authentication

Send the key as a bearer token (preferred) or as the `api_key` query parameter. The parameter is filtered from the logs, but URLs end up in more places than headers do.

```sh
curl -H "Authorization: Bearer $KEY" "http://localhost:3100/api/v1/search?engine=google&q=coffee+beans"
curl "http://localhost:3100/api/v1/search?engine=bing&q=coffee+beans&api_key=$KEY"
```

## Parameters

| Parameter | Required | Description |
|---|---|---|
| `engine` | yes | `google` or `bing` |
| `q` | yes | Query, up to 256 characters |
| `page` | no | 1 to 10, default 1 (ten organic results per page) |
| `country` | no | ISO 3166-1 alpha-2 code, default `us`; changes the domains of the results |
| `language` | no | `en`, `es`, `pt-BR`, ..., default `en`; changes the wording (English and Spanish are translated, others fall back to English) |
| `no_cache` | no | `true` skips the one-hour cache |

```sh
curl -H "Authorization: Bearer $KEY" \
  "http://localhost:3100/api/v1/search?engine=bing&q=caf%C3%A9+en+grano&page=2&country=mx&language=es"
```

## Response

```json
{
  "search_metadata": { "id": "5d1c...", "status": "Success", "engine": "google", "created_at": "2026-11-28T04:08:54Z", "total_time_taken": 0.006, "cached": false },
  "search_parameters": { "engine": "google", "q": "coffee beans", "page": 1, "country": "us", "language": "en" },
  "search_information": { "total_results": 453025461, "page": 1 },
  "organic_results": [
    { "position": 1, "title": "How to choose Coffee Beans | Bluelantern", "link": "https://www.bluelantern.com/articles/coffee-beans-499",
      "displayed_link": "https://www.bluelantern.com › articles › coffee-beans-499", "snippet": "Step-by-step help with coffee beans, ..." }
  ],
  "ads": [ { "position": 1, "title": "Shop coffee beans online", "link": "https://www.maplewood-shop.com/offer/coffee-beans", "displayed_link": "www.maplewood-shop.com", "description": "..." } ],
  "related_questions": [ { "question": "What is coffee beans?", "snippet": "...", "title": "Coffee Beans | Brightpath", "link": "https://www.brightpath.com/faq/coffee-beans" } ],
  "related_searches": [ { "query": "coffee beans near me" } ],
  "pagination": { "current": 1, "next": "https://www.google.com/search?q=coffee+beans&hl=en&gl=us&start=10", "other_pages": { "2": "https://www.google.com/search?q=..." } }
}
```

`position` counts across pages (page 2 starts at 11). `ads` has 0 to 3 entries. `pagination.next` is `null` on page 10. Google-like and Bing-like pages have different markup, so the same query gives different results per engine.

## Errors

Every error has the shape `{ "error": { "code": "...", "message": "..." } }`. `code` is stable English; `message` is translated by `Accept-Language` (`en`, `es`) (ADR 0027).

| Status | `code` | When |
|---|---|---|
| 400 | `invalid_parameter` | Missing or invalid parameter |
| 401 | `unauthorized` | Missing, unknown or revoked key |
| 403 | `forbidden` | The key lacks the `search` scope |
| 404 | `not_found` | Unknown path under `/api` |
| 429 | `rate_limited` | Too many requests for this key; see `Retry-After` |
| 429 | `quota_exceeded` | The plan's monthly hard cap is used up |

```sh
curl -i -H "Accept-Language: es" "http://localhost:3100/api/v1/search?engine=yahoo&q=x" -H "Authorization: Bearer $KEY"
# HTTP/1.1 400 Bad Request
# {"error":{"code":"invalid_parameter","message":"Parámetro no válido: motor no está incluido en la lista."}}
```

## Limits, quota and cache

- **Rate limit**: per API key, `API_RATE_LIMIT` requests per `API_RATE_WINDOW_SECONDS` (`envs/<env>.env`). Over the limit: 429 `rate_limited` with a `Retry-After` header.
- **Quota**: searches are counted per organization and calendar month (UTC), in Redis (ADR 0025). Free plan: 100 searches, hard cap (429 `quota_exceeded`, nothing is counted). Pro: 5,000 included, overage allowed and billed. Every successful request counts, cache hit or not; failed requests (400, 401, 403, 429) do not.
- **Cache**: results are cached for one hour per (engine, normalized `q`, page, country, language), shared across organizations because a results page is public data (ADR 0026). `search_metadata.cached` tells whether the response came from the cache; `no_cache=true` bypasses it.
- **History**: every authenticated request is stored as a `Search` row (organization, key, parameters, status, duration, cached) for the dashboard.

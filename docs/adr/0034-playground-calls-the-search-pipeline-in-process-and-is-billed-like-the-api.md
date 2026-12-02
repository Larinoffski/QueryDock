# 0034. The playground calls the search pipeline in-process and is billed like the API

## Status

Accepted

## Date

2026-11-28

## Context

The dashboard has a playground where a signed-in user tries a search. It could call the public API over HTTP with a key (the browser would need the plaintext key, which is shown once, ADR 0023) or run the same code in the Rails process. A free playground would be a way around the quota and the rate limits.

## Decision

The playground controller runs `Serp::Execution`, the same class the JSON API uses (reserve a unit of the monthly quota, serve the SERP from the shared cache or generate it, deliver, then bill; failures release the reservation). It writes a `Search` row like the API does, so the search appears in the dashboard and the audit of usage, and it shares the organization rate limit counter with the API (same cache key as the API's organization limit). Quota refusals and rate limits are shown as messages in the form. The UI says that playground searches count against the quota.

The search is attributed to a key: a chosen active key of the organization, or by default an internal "Playground" key with the `playground` scope. That key cannot authenticate API requests (the API requires the `search` scope), its plaintext is discarded at creation, and the API keys page does not list it. It exists only so the per-key usage counter and the `Search.api_key` column have a value.

## Alternatives considered

- Calling `/api/v1/search` over HTTP from the server with a real key: exercises the whole stack, but needs a stored plaintext key, adds a network hop and a second rate limit.
- Calling it from the browser with a key typed in by the user: the secret would have to be pasted into a page; no.
- A free, unmetered playground: simple, but bypasses the quota and the hard cap of the free plan.
- No key at all for playground searches: needs the usage counters to accept a nil key, an exception in the hot path.

## Consequences

The API and the playground cannot drift apart: a change to the pipeline applies to both. The playground does not exercise API authentication or the per-key rate limit; only the organization limit is shared. Each organization gets one extra `api_keys` row (and one `api_key.created` audit event) the first time the playground is used with the default key.

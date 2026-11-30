# 0027. JSON errors with a stable code and a translated message

## Status

Accepted

## Date

2026-11-28

## Context

API clients branch on errors in code and show them to people. ADR 0019 set the rule: JSON API errors carry an untranslated English `code` and a `message` translated to the request's locale. The results API (`GET /v1/results`) is the first JSON API to apply it.

## Decision

Every API error is `{ "error": { "code": "...", "message": "..." } }`. `code` is one of `unauthorized` (401), `forbidden` (403), `invalid_parameter` (400), `not_found` (404), `rate_limited` (429, with `Retry-After`) and `quota_exceeded` (429), never translated and never removed. `message` comes from `api.errors.<code>` in `config/locales/api.<locale>.yml`, in the locale chosen by `Localizable` from `?locale=` or `Accept-Language` (an API key has no saved user preference). Errors are raised as `V1::Error` and rendered by `V1::BaseController` inside the locale block; unknown `/v1` routes answer with the same JSON `not_found`. The API controllers inherit from `ActionController::API`: no session, cookies or CSRF.

Rate limiting uses the Rails 8 `rate_limit` with an explicit `store: Rails.cache` (Redis outside tests), so the counters are shared by all app processes: per API key, per organization and per client IP (the last runs before authentication). Which requests become a `Search` row: those that pass the key, scope and rate-limit checks, so `400 invalid_parameter` and `429 quota_exceeded` are logged, and `401`, `403` and `429 rate_limited` are not (a flood of refused requests must not become a flood of rows).

## Alternatives considered

- Translated message only: clients cannot branch reliably.
- RFC 9457 problem details: a standard, but heavier than the plain `{ "error": { "code", "message" } }` shape this API uses.
- Error code in the message text: brittle for clients and for translation.

## Consequences

Clients switch on `code` and may display `message`. A new error needs a code, a status and keys in both locales (`i18n-tasks health` checks them). Adding a code is compatible; changing or removing one is a breaking change.

## Rate limit store failures

All `rate_limit` calls use `RateLimitStore`, which logs and reports a failing cache (Redis down, nil count) instead of raising. The API (per IP, key and organization) and the Stripe webhook fail open: the request is let through, since refusing everyone would be an outage. Sign-in, sign-up and password reset fail closed (`RateLimitStore.new(fail_closed: true)`): the request is refused with the usual "too many attempts" answer, because those limits are what stops password guessing and email floods.

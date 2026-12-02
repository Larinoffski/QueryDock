# 0019. English and Spanish through Rails I18n, locale per request

## Status

Accepted

## Date

2026-11-27

## Context

The product serves English and Spanish speakers and must be able to add languages without touching code paths.

## Decision

`config.i18n.available_locales = %i[en es]`, default `:en`, fallback to `:en`; `rails-i18n` supplies Rails' own Spanish strings. `Localizable` (a concern of `ApplicationController`) sets the locale per request with `around_action` and `I18n.with_locale`: `params[:locale]`, then the saved user preference (hook `saved_user_locale`), then `Accept-Language`, then the default. The locale appears in URLs only when it came from params. Every user-facing string goes through `t()` with keys in `config/locales/<locale>.yml` (later `<area>.<locale>.yml`). `i18n-tasks health` in `make lint` fails on missing or unused keys. JSON API errors carry a stable English `code` and a translated `message`.

## Alternatives considered

- Locale in the URL path (`/es/...`): cleaner for SEO, but every route and API URL changes; rejected for the MVP.
- A gem for `Accept-Language` parsing: a ten-line parser is enough.

## Consequences

Adding a language is two yml files plus one symbol. Every new string needs two translations or lint fails.

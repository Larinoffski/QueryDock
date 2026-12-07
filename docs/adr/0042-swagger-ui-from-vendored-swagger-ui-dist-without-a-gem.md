# 0042. Swagger UI from vendored swagger-ui-dist, without a gem

## Status

Accepted

## Date

2026-12-06

## Context

The Search API is described by `docs/openapi.yaml` (OpenAPI 3.1), and `test/integration/v1/openapi_test.rb` keeps real responses in line with it. Readers had no page to browse the document or try a call; they had to open the file in an external editor. The page must work under the existing Content Security Policy (`config/initializers/content_security_policy.rb`: scripts and styles from `'self'` or with a per-request nonce, no inline code) and without a Node toolchain (ADR 0012).

## Decision

- `/docs` renders Swagger UI; `/docs/openapi.yaml` serves `docs/openapi.yaml` itself, so the page, the contract test and the repository read one file.
- Swagger UI comes from the `swagger-ui-dist` npm package, vendored and pinned to an exact version: the bundle through importmap (`bin/importmap pin`, file in `vendor/javascript/`), the stylesheet from the same package version in `vendor/assets/stylesheets/swagger-ui.css`.
- The `api_docs` Stimulus controller imports the bundle with a dynamic `import()` on connect; the pin has `preload: false`, so other pages do not download it.
- The page sets `turbo-visit-control` to `reload`, so the Swagger UI stylesheet is always loaded by a full page load.
- The page is public, like the document in the repository: it describes the API, it does not call it. "Try it out" sends requests with the reader's own API key, under the usual authentication, rate limits and quota.
- A system test opens the page in headless Chromium under the enforced CSP and checks that the operations are rendered.

## Alternatives considered

- `rswag-api` and `rswag-ui`: the ready-made route and page, but `rswag-specs` (generating the document from RSpec) does not fit Minitest and a hand-written document, and the `rswag-ui` page configures Swagger UI in an inline `<script>`, which the CSP blocks; the template would have to be copied and changed anyway. Two gems for one controller action and one view.
- Swagger UI or Redoc from a CDN: no files in the repository, but it needs third-party origins in `script-src` and `style-src` and makes the page depend on that CDN at run time.
- Redoc: a clean read-only reference, but no "Try it out".
- No page, only the file: nothing to maintain, but the API cannot be browsed or tried without external tools.

## Consequences

- No new gem and no CSP change; the bundle (about 1.6 MB) is served from the app's own origin and only on `/docs`.
- The vendored files do not update themselves and Dependabot does not see them: `bin/importmap outdated` reports a newer bundle, and the stylesheet is replaced from the same version by hand (`docs/api-docs.md`).
- `servers` in `docs/openapi.yaml` lists `http://localhost:3100` only, so "Try it out" targets the local stack; a deployed environment needs its own server entry.

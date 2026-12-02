# AGENTS.md

Guidance for AI coding agents (Claude Code, Codex, Cursor) and humans working in this repository.

## Overview

QueryDock is a small SERP API built as a Rails 8.1 monolith (Ruby 3.4, PostgreSQL 18, Redis 8, Sidekiq, Stripe, Hotwire, Tailwind). Organizations sign up, create API keys, call a paid search endpoint and see usage and billing in a dashboard; enterprise organizations use SAML and SCIM. SERP pages are generated locally and parsed with Nokogiri; no real search engine is called. Configuration is environment variables only (`envs/`, ADR 0014).

## Commands

Everything runs in Docker. Nothing is installed on the host: no language runtimes, package managers or build tools.

- Run commands via `make <target>` or `docker compose exec app <cmd>`.
- `make help` lists the available targets.
- Stack: `make build up down ps logs` (app on http://localhost:3100).
- Inside the app container: `make sh console db-prepare seed annotate`.
- Quality: `make test lint fmt hooks check-env` (`lint` = all linters and static analysis, `fmt` = autocorrect, `hooks` = install the pre-commit hook).
- Helpers: `make api-key ORG= NAME=`, `make stripe-event TYPE= ORG= [STATUS=]`.
- Performance (heavy, results in `tmp/perf/`): `make seed-volume bench profile load`.
- Infrastructure: `make terraform-validate terraform-fmt`.
- `make config ENV=<env>` validates compose files; `ENV` is `local` (default), `test`, `staging`, `production`, plus `load` used only by `make load` (ADR 0039).
- Details: `docs/make.md`.

## Project structure

- `app/`: controllers (UI, `api/`, `scim/`, `sso/`, `admin/`), models with concerns (`serp/` pipeline, `organization/` billing and activity, `sso_connection/`), jobs, channels, views, Stimulus controllers in `app/javascript/controllers/`.
- `config/` (locales `en`/`es` per area), `db/structure.sql` + migrations, `lib/` (rake tasks, simulator, perf helpers), `test/`, `perf/`.
- `docs/` (+ `docs/adr/`), `envs/`, `infra/terraform/`, `Dockerfile` (targets `dev`, `prod`), `compose.yaml` + `compose.<env>.yaml` overlays, `.github/workflows/ci.yml`.

## Conventions

- Everything committed to the repo is in English: code, comments, commit messages, docs.
- A new file follows the pattern of its neighbours: structure, naming scheme, headings. File names without spaces.
- DRY: knowledge lives in one place; similar-looking code is not duplication by itself.
- Simplest code that passes the tests; no abstraction, option or layer without a current use.
- Vanilla Rails, majestic monolith (ADR 0012): domain logic in models and model concerns (`app/models/<model>/<concern>.rb`), controllers thin.
- No service-object, repository or interface layer without a second real implementation.
- Controller concerns for cross-cutting behaviour: authentication, organization context, roles, locale.
- Tenant data is reached only through `Current.organization` (ADR 0020).
- Background work is a job that receives ids, never `Current`.
- Every user-facing string goes through `t()` in `en` and `es` (ADR 0019).
- Money and usage changes must be idempotent (ADR 0030, 0031).
- Follow `CONTRIBUTING.md`: commit messages, branches, PRs.
- Architecture decisions are recorded in `docs/adr/` (copy `docs/adr/template.md`).
- One ADR records one decision and has one status; related decisions are separate ADRs that reference each other.

## Communicating with the developer

- Call files, jobs and tools by their real names and paths: `.github/workflows/ci.yml`, the `compose` job, `make config` — never "the YAML", "the workflow file" or other improvised shorthand.
- Do not invent new names for existing things; use the names already present in the repo. When referring to a construct for the first time, name the file and line or section it lives in.

## Testing

- Test first: write a failing test, then the code that makes it pass.
- Run tests via `make test` (it uses the test stack, database `querydock_test`; `test/test_helper.rb` aborts for any database not ending in `_test`).
- Minitest with fixtures: `test/models`, `test/controllers`, `test/integration`, `test/lib` (stack wiring), `test/system` (headless Chromium).
- Gates in the test run: Bullet raises on N+1, strong_migrations, WebMock (stripe-mock and localhost allowed), SimpleCov minimum 90% lines. `make lint` must also be green (ADR 0018).
- User-facing strings go through `t()` in both `en` and `es` (ADR 0019).
- Heavy targets (`make load`, `make seed-volume`) are not part of the test run.

## Security

- Never read, print or edit secrets: `envs/secrets/` (local secrets), `.env`, `.env.*`. Committed `envs/<env>.env` files may be read; edit one only with the developer's explicit permission, asked for per change. `*.example` templates are fine to read and edit.
- Secrets and tokens are stored as digests and shown once (API keys, SCIM tokens).
- Never log tokens, API keys or raw search queries (`lib/sensitive_path.rb`, lograge config).
- Every new endpoint needs authentication, a role check (`require_role`) and tenant scoping, plus a test that another organization gets 404.
- Rate limits use `RateLimitStore`: fail closed for authentication, fail open for the API (ADR 0027).
- The audit log is append-only (database trigger); record security-relevant actions with `AuditEvent.record` in the same transaction.
- External URLs supplied by users are SSRF vectors (see `SsoConnection::IdpMetadata`).
- CSP is nonce-based: no inline scripts, styles or event handlers.

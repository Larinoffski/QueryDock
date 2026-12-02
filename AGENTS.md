# AGENTS.md

Guidance for AI coding agents (Claude Code, Codex, Cursor) and humans working in this repository.

## Overview

QueryDock is a small SERP API built as a Rails 8.1 monolith (Ruby 3.4, PostgreSQL 18, Redis 8, Sidekiq, Stripe, Hotwire, Tailwind). Organizations sign up, create API keys, call a paid search endpoint and see usage and billing in a dashboard; enterprise organizations use SAML and SCIM. SERP pages are generated locally and parsed with Nokogiri; no real search engine is called. Configuration is environment variables only (`envs/`, ADR 0014).

## Commands

Everything runs in Docker. Nothing is installed on the host: no language runtimes, package managers or build tools.

- Run commands via `make <target>` or `docker compose exec app <cmd>`.
- `make help` lists the available targets.
- `make build`, `make up`, `make down`, `make ps`, `make logs`: the stack (app on http://localhost:3100).
- `make sh`, `make console`, `make db-prepare`, `make seed`, `make annotate`: work inside the app container.
- `make test`: tests in the test stack. `make lint`: all linters and static analysis. `make fmt`: autocorrect. `make hooks`: install the pre-commit hook.
- `make config ENV=<env>`: validate compose files; `ENV` is `local` (default), `test`, `staging`, `production`.

## Project structure

- `app/` Rails app (Hotwire views, Stimulus controllers in `app/javascript/controllers/`), `config/`, `db/`, `test/`.
- `Dockerfile` (targets `dev`, `prod`), `compose.yaml` + `compose.<env>.yaml`, `envs/`, `docs/adr/`.

## Conventions

- Everything committed to the repo is in English: code, comments, commit messages, docs.
- A new file follows the pattern of its neighbours: structure, naming scheme, headings. File names without spaces.
- DRY: knowledge lives in one place; similar-looking code is not duplication by itself.
- Simplest code that passes the tests; no abstraction, option or layer without a current use.
- An interface only where there are two implementations or a deliberate swap point recorded in an ADR.
- One class, one responsibility; depend on contracts bound in the container, not on concrete classes.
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

## Security

- Never read, print or edit secrets: `envs/secrets/` (local secrets), `.env`, `.env.*`. Committed `envs/<env>.env` files may be read; edit one only with the developer's explicit permission, asked for per change. `*.example` templates are fine to read and edit.
- TBD

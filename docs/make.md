# Make targets

Everything runs in Docker through `make`; the host needs only Docker with Compose v2 and `make`. `make help` prints the target list. The Makefile is the source of truth: this page explains what each target does, its parameters and its caveats.

- [Global parameters](#global-parameters)
- [Environment files and load order](#environment-files-and-load-order)
- [Stack](#stack) | [Database](#database) | [Development](#development) | [Quality](#quality)
- [API and billing helpers](#api-and-billing-helpers) | [Performance](#performance) | [Infrastructure](#infrastructure) | [Environment checks](#environment-checks)

## Global parameters

| Variable | Default | Meaning |
|---|---|---|
| `ENV` | `local` | Selects `compose.<ENV>.yaml` and `envs/<ENV>.env`. Values with an overlay: `local`, `test`, `load`, `staging`, `production`. Pass it on every call that must hit a non-default stack, e.g. `make down ENV=load` |
| `SECRETS_DIR` | `envs/secrets` | Directory of the optional per-environment secrets file `<SECRETS_DIR>/<ENV>.env` |

## Environment files and load order

Files are loaded in this order, later ones winning: `envs/<ENV>.env`, then `envs/mock.env` (only for `local`, `test` and `load`), then the optional secrets file `<SECRETS_DIR>/<ENV>.env`. A key defined in any of these files always beats a shell variable of the same name (the Makefile unsets those keys before calling Compose); the shell only fills keys no file defines, such as staging and production secrets. Details, the variable list and the secrets policy: [envs/README.md](../envs/README.md).

## Stack

The default stack (`ENV=local`) runs `app` (Puma, http://localhost:3100), `css` (Tailwind watcher), `worker` (Sidekiq), `postgres`, `redis`, `stripe-mock` and `mock-saml` (http://localhost:4100). Ports are bound to `127.0.0.1` only.

| Target | What it does | Notes |
|---|---|---|
| `make build` | Builds the app image (`dev` Docker target) | Run once, and again after any `Gemfile` change (gems are baked into the image). The dev image is large (about 1.6 GB) because it includes Chromium for system tests |
| `make up` | Starts the stack in the background | Re-run after pulling changes that add env variables or jobs, so containers are recreated |
| `make down` | Stops the stack | `local` and `test` share one Postgres container: `make down ENV=test` also stops the local database |
| `make rebuild CONFIRM=yes` | Rebuilds the local stack from scratch: stops it and **deletes its volumes** (database and Redis data), rebuilds the image without cache with fresh base images, starts the stack and waits until it is healthy, then loads the seeds | Destructive: refuses to run without `CONFIRM=yes` and for any `ENV` other than `local`. The test database lives in the same Postgres volume and is recreated by the next `make test`. The seeds print a new demo API key and SCIM token once. Use it after a change of the Compose project name, database names or Postgres major version, or when the local state is broken. Leftovers of an older Compose project name (its volumes and images) are not touched: remove them with `docker volume rm` / `docker image rm` |
| `make ps` | Lists services | |
| `make logs` | Follows service logs | Ctrl-C stops following, not the stack |
| `make config` | Validates the compose files for `ENV` | `CONFIG_FLAGS=-q` by default; `make config CONFIG_FLAGS=` prints the resolved config. `ENV=staging` and `ENV=production` need the secret variables exported (CI uses dummy values) |
| `make sh` | Opens a shell in the running `app` container | Needs `make up` first |
| `make console` | Opens a Rails console in the running `app` container | Needs `make up` first |

## Database

These run a one-off `app` container (`docker compose run --rm app`); Postgres and Redis start as dependencies, so the stack does not need to be up.

| Target | What it does | Notes |
|---|---|---|
| `make db-prepare` | `bin/rails db:prepare`: creates and migrates the database | The schema lives in `db/structure.sql` (SQL, because of the audit-log trigger) |
| `make seed` | `bin/rails db:seed`: demo users, organizations, keys, activity, SSO connection | Development only (a no-op elsewhere); idempotent. Prints the demo API keys and the SCIM token once, when they are created. Accounts: [walkthrough](walkthrough.md#demo-accounts) |
| `make annotate` | Runs `db:prepare`, then `annotaterb` for models, fixtures and routes | Rewrites schema comments in the source files |

## Development

| Target | What it does | Notes |
|---|---|---|
| `make fmt` | RuboCop autocorrect (`-A`), `erb_lint -a`, `i18n-tasks normalize` | Run before `make lint` |
| `make hooks` | `git config core.hooksPath .githooks` | Installs the pre-commit hook (RuboCop on staged files, then `make lint`) |
| `make lint-staged FILES="a.rb b.rb"` | RuboCop on `FILES` | Used by the pre-commit hook |

## Quality

| Target | What it runs |
|---|---|
| `make lint` | RuboCop (rails-omakase), `erb_lint`, `i18n-tasks health` (missing and unused keys, EN and ES), Brakeman, `bundler-audit` (updates the advisory database, needs network), `db:prepare`, `database_consistency` |
| `make test` | `tailwindcss:build` and `db:prepare`, then `bin/rails test`, then system tests (`SYSTEM_TESTS=1 bin/rails test:system`, headless Chromium in the container) |

Caveats:

- `make test` always runs in `ENV=test` (a target-specific variable), against the database `querydock_test`, whatever `ENV` you pass. It needs no secrets.
- Coverage (SimpleCov, 90% minimum) is written to `coverage/`; unit and system reports are merged.
- Both targets use one-off containers; the stack does not need to be running.

## API and billing helpers

| Target | Parameters | What it does |
|---|---|---|
| `make api-key` | `ORG=<organization slug>` (required), `NAME=<key name>` (default `CLI key`) | Creates an API key and prints the plaintext once (`bin/rails api_keys:create`). Works in any environment: `make api-key ORG=demo-org NAME="CI"` |
| `make stripe-event` | `TYPE=<event type>` (required), `ORG=<organization slug>` (required), `STATUS=<subscription status>` (optional) | Builds a Stripe event, signs it with the mock webhook secret and POSTs it to the running app (`bin/rails stripe:event`). Types: `checkout.session.completed`, `customer.subscription.created`, `customer.subscription.updated`, `customer.subscription.deleted`, `invoice.paid`, `invoice.payment_failed`. Refuses to run outside local and test, or against a host other than `stripe-mock` |

`make stripe-event` needs the stack up (`make up`): the worker applies the event. Background: [stripe.md](stripe.md).

## Performance

Method, interpretation and measured results: [performance.md](performance.md). Output goes to `tmp/perf/` (git-ignored). These targets are heavy and run by hand; CI does not run them. Run them one at a time with other heavy programs closed.

| Target | Parameters (default) | What it does and where results land |
|---|---|---|
| `make seed-volume` | `ROWS` (2000000) | Creates the `load-test` organization and inserts `ROWS` rows into each of `audit_events` and `searches` (idempotent). Local database, minutes of work. Run before `bench` |
| `make bench` | `BENCH_TIME` (5 s), `BENCH_WARMUP` (2 s) | `benchmark-ips` of the SERP generator, parsers and `Serp.search`, plus `EXPLAIN (ANALYZE, BUFFERS)` of the audit-log and dashboard queries. Writes `tmp/perf/bench.txt` and `bench_full.txt` |
| `make profile` | `PROFILE_N` (500), `MEMORY_N` (100) | stackprof (wall and cpu) and memory_profiler over cache-miss searches. Writes `stackprof.json`, `stackprof_wall.dump`, `stackprof_cpu.dump`, `profile.txt`, `memory.txt` |
| `make load` | `RATE` (200 req/s), `DURATION` (60s), `WEB_CONCURRENCY` (2), `RAILS_MAX_THREADS` (5) | Always `ENV=load`: builds the production image, starts app, worker and their own Postgres and Redis (`querydock_load`), creates 20 API keys and runs k6 (`constant-arrival-rate` against `GET /v1/results`). Writes `load.txt`, `k6_summary.json`, `docker_stats.txt` |

Caveats for `make load`:

- It builds the prod image (slow the first time) and leaves the stack running: stop it with `make down ENV=load`.
- It writes the load-test API keys in **plaintext** to `tmp/perf/keys.raw` and `tmp/perf/keys.txt`. They are throwaway keys for the `load-test` organization, but delete them afterwards: `rm tmp/perf/keys.*`.
- It exits with k6's exit code, so a failed threshold (p95 under 500 ms, p99 under 1000 ms, errors under 1%) fails the target.

Typical session: `make seed-volume && make bench && make profile && make load && make down ENV=load`.

## Infrastructure

Validation only: nothing here plans or applies, and no AWS credentials are needed. Layout and notes: [infra/terraform/README.md](../infra/terraform/README.md).

| Target | Parameters (default) | What it does |
|---|---|---|
| `make terraform-validate` | `TERRAFORM_IMAGE` (`hashicorp/terraform:1.14`) | In the pinned Terraform image: `terraform fmt -check -recursive`, `init -backend=false`, `validate` |
| `make terraform-fmt` | `TERRAFORM_IMAGE` | `terraform fmt -recursive` in place |

## Environment checks

| Target | What it does |
|---|---|
| `make check-env` | Runs `test/scripts/env_precedence.sh` (env-file values beat shell variables) and `test/scripts/mock_keys_isolation.sh` (mock keys never reach staging or production). Plain shell scripts; CI runs them in the `compose` job |

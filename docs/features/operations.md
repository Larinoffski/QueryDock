# Operations

How the environments differ, which variables the app needs, what runs on a schedule and what has to be configured before a real deployment. Make targets are in [make.md](../make.md), the variable reference in [envs/README.md](../../envs/README.md), the AWS layout in [infra/terraform/README.md](../../infra/terraform/README.md), the release procedure in [deployment.md](../deployment.md).

## Environments

Selected by `ENV` (default `local`); each is `compose.yaml` plus `compose.<ENV>.yaml` ([ADR 0002](../adr/0002-compose-overlay-per-environment.md)).

| `ENV` | Rails mode | Image | Services | Notes |
|---|---|---|---|---|
| `local` | development | `dev`, code bind-mounted | app (http://localhost:3100), css, worker, postgres, redis, stripe-mock, mock-saml (http://localhost:4100) | Database `querydock_development`, Redis database 0, fake keys from `envs/mock.env`, mail written to `tmp/mails/`; `/sidekiq` and `/pghero` for staff |
| `test` | test | `dev` | One-off app containers for `make test`; postgres, redis, stripe-mock, mock-saml; no css, worker or published ports | Database `querydock_test` (must end in `_test`), Redis database 1, tiny rate limits, jobs run on the `:test` adapter, memory cache store |
| `load` | production | `prod` (`querydock:load`) | app, worker, postgres, redis, k6 profile | **Performance only** ([ADR 0039](../adr/0039-performance-methodology-benchmarks-profiles-and-constant-arrival-rate-load.md)): own database `querydock_load`, rate limits raised to 1,000,000, placeholder values in `envs/load.env`, no stripe-mock; never a deploy target |
| `staging` | production | `prod` | app and worker only | PostgreSQL, Redis and secrets come from the platform |
| `production` | production | `prod` | app and worker only | As staging; sandbox Stripe in staging, live Stripe in production |

CI runs `ENV=test`, plus `make config` for `local`, `test`, `staging` and `production` with dummy secrets ([ADR 0015](../adr/0015-ci-runs-the-test-environment.md)). There is no `ci` environment.

## Env-file load order

`envs/<ENV>.env`, then `envs/mock.env` (for `local`, `test` and `load`), then `envs/secrets/<ENV>.env` if it exists; later files win. The Makefile passes them as `--env-file` and unsets those keys in the child environment, so **a key defined in any of these files always beats a shell variable**; the shell only fills keys no file defines, such as staging and production secrets. `compose.yaml` hands variables to the containers through `environment:` with `${VAR:?}`, so a missing one fails `make config` (this is what CI checks). Keys are lines of the form `KEY=value` at the start of a line; `export KEY=value` is not a key. `make check-env` proves the precedence rule and that mock keys never reach staging or production ([ADR 0016](../adr/0016-mocked-keys-in-committed-mock-env.md)).

## Required variables

The app reads only environment variables ([ADR 0014](../adr/0014-configuration-through-environment-variables.md)). Compose requires all of these (`x-rails-environment` in `compose.yaml`):

| Group | Variables | Where they come from |
|---|---|---|
| Runtime | `DEPLOY_ENV`, `RAILS_ENV`, `APP_HOSTS` | `envs/<env>.env` |
| Database | `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD` | `DB_PORT` and `DB_NAME` in `envs/<env>.env`; `DB_HOST` there for local and test, platform for deployed; `DB_USER` and `DB_PASSWORD` from `envs/mock.env` locally, platform when deployed |
| Redis | `REDIS_URL` | `envs/<env>.env` locally, platform when deployed |
| Rails | `SECRET_KEY_BASE` | `envs/mock.env` locally, platform when deployed |
| Stripe | `STRIPE_API_KEY`, `STRIPE_WEBHOOK_SECRET` (secrets); `STRIPE_API_BASE`, `STRIPE_PRICE_PRO_BASE`, `STRIPE_PRICE_PRO_METERED`, `STRIPE_METER_EVENT_NAME`, `STRIPE_PAST_DUE_GRACE_DAYS` | secrets as above; the rest `envs/<env>.env` |
| API limits | `API_RATE_LIMIT`, `API_RATE_WINDOW_SECONDS`, `API_ORG_RATE_LIMIT`, `API_IP_RATE_LIMIT`, `API_IP_RATE_WINDOW_SECONDS` | `envs/<env>.env` |
| SSO | `SSO_ALLOW_INTERNAL_METADATA_HOSTS` | `envs/<env>.env` (`true` only locally and in test) |

The `mock-saml` service additionally needs `MOCK_SAML_PRIVATE_KEY` and `MOCK_SAML_PUBLIC_KEY` (local and test, from `envs/mock.env`).

### Configuration variables

Optional variables, read with defaults:

| Variable | Default | Used by |
|---|---|---|
| `SEARCH_LOG_RETENTION_DAYS` | 30 | `PruneSearchesJob` |
| `STRIPE_WEBHOOK_RATE_LIMIT` | 300 a minute | `StripeWebhooksController` |
| `STRIPE_EVENT_RETENTION_DAYS` | 90 | `PruneStripeEventsJob` |
| `RAILS_MAX_THREADS` | 3 for Puma, 5 for the database and Redis pools | `config/puma.rb`, `config/database.yml`, `Usage` |
| `WEB_CONCURRENCY` | Puma default | Puma workers (the `load` overlay sets 2) |
| `RAILS_LOG_LEVEL` | `info` | production logger |
| `PORT`, `PIDFILE` | 3000, none | `config/puma.rb` |

**Forwarding.** `compose.yaml` forwards only the variables listed in its `x-rails-environment` block (plus `WEB_CONCURRENCY` and `RAILS_MAX_THREADS` in the `load` overlay). The optional variables `SEARCH_LOG_RETENTION_DAYS`, `STRIPE_EVENT_RETENTION_DAYS`, `STRIPE_WEBHOOK_RATE_LIMIT` and `RAILS_LOG_LEVEL` are in that block with the application defaults (`VAR: ${VAR:-default}`), so a value in an env file takes effect. A new variable has to be added to the block, or the containers never see it. In the AWS layout they belong in the `app_environment` map of the Terraform root module.

## Scheduled jobs and retention windows

Schedules are in `config/schedule.yml` (sidekiq-cron, `default` queue), run by the `worker` service.

| What | When | Window |
|---|---|---|
| `PruneStaleSessionsJob` | daily 03:17 | Sessions idle for over 30 days (`Session::IDLE_TIMEOUT`) |
| `PruneSearchesJob` | daily 03:41 | `searches` older than `SEARCH_LOG_RETENTION_DAYS` (30) |
| `PruneStripeEventsJob` | daily 03:53 | Processed `stripe_events` older than `STRIPE_EVENT_RETENTION_DAYS` (90); unprocessed ones stay |
| `ReportUsageJob` | every 5 minutes | Sends billable usage of the previous and current month to Stripe |

Other lifetimes: Redis usage and billable counters 45 days, SERP cache 1 hour, dashboard chart cache 60 seconds, SSO request state 10 minutes, signed live-stream names 12 hours, invitation links 7 days, password reset links 15 minutes (Rails default for `has_secure_password`). Audit events are never deleted. Without a running worker nothing is pruned, no usage is reported, Stripe events are not applied and the dashboard does not update.

## Health check, logs, ops pages

- **Health**: `GET /up` returns 200 when the app boots (500 otherwise). The compose healthcheck (`curl -fsS http://localhost:3000/up`) and the ALB health check use it. In production it is exempt from host authorization and from the request log. It does not check PostgreSQL or Redis.
- **Logs**: production writes to STDOUT, tagged with `request_id`, at `RAILS_LOG_LEVEL`. Lograge emits one JSON line per request (method, path, status, duration, `request_id`, filtered `params`, `query_length`); `query`, keys, tokens and emails are filtered. Locally, `make logs` follows all services.
- **Ops pages**: Sidekiq Web (`/sidekiq`) and PgHero (`/pghero`) exist **only in development**, for `users.admin`. Deployed environments have neither; use the platform's own tooling (CloudWatch, RDS insights) ([stack.md](../stack.md#logging-and-ops)).
- **Backups**: the Terraform layout sets RDS backup retention and deletion protection; nothing in the repository backs up Redis.

## Before a real deployment

Nothing here has run against real infrastructure ([ADR 0041](../adr/0041-terraform-for-aws-ecs-fargate-validated-only.md)). Configure at least:

1. **`APP_HOSTS`**: `envs/staging.env` and `envs/production.env` hold placeholder domains (`staging.querydock.example.com`, `querydock.example.com`). The app answers only these hosts in production (`/up` excepted); the first host builds links in mail. In the AWS layout the value is the `app_hosts` Terraform variable.
2. **Stripe ids**: replace the `price_replace_me` placeholders for `STRIPE_PRICE_PRO_BASE` and `STRIPE_PRICE_PRO_METERED`; create the meter, the product and prices (graduated tiers: 10,000 at zero), the Customer Portal configuration and the webhook endpoint, and store `STRIPE_API_KEY` and `STRIPE_WEBHOOK_SECRET` in the platform secret store. Step by step: [stripe.md](../stripe.md#6-going-live-staging-and-production).
3. **Mail delivery**: `config/environments/production.rb` sets no Action Mailer delivery method, and `ApplicationMailer` sends from `from@example.com`. Choose a provider, configure delivery and a real sender address, or password reset mail will not arrive.
4. **Redis persistence and eviction**: billing counters live in Redis. Run it with append-only persistence and a **no-eviction** policy (compose uses `--appendonly yes`). The Terraform data module uses the AWS default parameter group and sets no parameters or snapshots, and the same instance also serves the cache, Sidekiq and Action Cable: check the default `maxmemory-policy` of the group and do not let a cache-style policy evict `usage:*` or `billable:*` keys, or give the cache its own instance (a code change: `Rails.cache` and `Usage.redis` both read `REDIS_URL`).
5. **Trusted proxies**: per-IP rate limits, audit-log IPs and sessions use `request.remote_ip`. Behind a load balancer verify that `X-Forwarded-For` is trusted correctly (`config.action_dispatch.trusted_proxies` is not set in this repository; Rails' defaults trust loopback and private ranges). The app assumes SSL (`assume_ssl`, `force_ssl`) so the proxy must terminate TLS and send the forwarded protocol; add HSTS at the edge.
6. **Migrations**: staging and production start `bin/rails server` only (the image default); run `bin/rails db:prepare` as a separate step before each deploy (the AWS layout has a one-off `migrate` task).
7. **Processes**: run at least one `worker` (`bundle exec sidekiq`) next to the web process.
8. **Secrets and SSO flags**: keep `SSO_ALLOW_INTERNAL_METADATA_HOSTS=false`; never load `envs/mock.env`; inject every secret from the platform ([ADR 0006](../adr/0006-deployed-secrets-from-the-platform.md)).
9. **Monitoring**: there is no error tracker, metrics or tracing configured; handled failures go through `Rails.error.report` and the log. Add alerts for `/up`, queue latency and failed Stripe events (`stripe_events` rows with `error`).

## How to verify by hand

- `make config ENV=local CONFIG_FLAGS=` prints the resolved Compose file; `make config ENV=production` fails with a missing-variable error unless the secrets are exported.
- `make check-env` ends without errors.
- http://localhost:3100/up returns 200.
- `make console`, then `Rails.configuration.x.api.search_log_retention` and `Rails.configuration.x.billing.event_retention` show the effective retention windows.
- http://localhost:3100/sidekiq as `admin@example.com` shows the four schedules (development only).

## Tests

`test/scripts/env_precedence.sh` and `test/scripts/mock_keys_isolation.sh` (run by `make check-env`), `test/lib/stack_test.rb` (auxiliary services wired), `test/jobs/prune_*_test.rb`, `test/jobs/report_usage_job_test.rb`, `test/integration/admin_constraint_test.rb`. CI validates Compose for every environment and the Terraform layout.

## Known limits

- `/up` checks only that the app boots, not its dependencies.
- No Sidekiq Web, PgHero, metrics or error tracking outside development.
- Production mail delivery, real Stripe ids and real domains are placeholders until configured.
- Redis is one instance for cache, counters, queues and pub/sub.

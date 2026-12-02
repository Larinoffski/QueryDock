# QueryDock

A small SERP API: organizations sign up, create API keys, call a paid search endpoint and see usage and billing in a Hotwire dashboard. Enterprise organizations log in through SAML and provision users through SCIM. No real search engine is called: result pages are generated locally and parsed with Nokogiri.

Stack: Ruby 3.4, Rails 8.1, PostgreSQL 18, Redis 8, Sidekiq, Stripe (stripe-mock locally), Hotwire, Tailwind CSS. Everything runs in Docker.

## Getting started

Prerequisites: Docker with Compose v2, `make`. Nothing else is installed on the host.

```sh
make build && make up
```

Open http://localhost:3100. Health check: http://localhost:3100/up. `make logs` follows the logs, `make down` stops the stack.

Demo data: `make seed`, then sign in at http://localhost:3100/session/new with `demo@example.com` / `Demo-Passw0rd` (owner of "Demo Org", member of "Second Org"). `admin@example.com` / `Admin-Passw0rd` is a platform admin (`users.admin`) who may open `/sidekiq` and `/pghero`; `owner@example.com` / `Owner-Passw0rd` owns "Second Org" (Spanish preference). Seeds also add faker members and a pending invitation.

Local runs need no secrets: fake values come from `envs/mock.env`. Environments and secrets: [envs/README.md](envs/README.md). `make help` lists all targets.

## Project structure

| Path | Purpose |
|---|---|
| `app/`, `config/`, `db/`, `test/` | The Rails application |
| `Dockerfile` | Targets `dev` (compose) and `prod` (staging, production) |
| `compose.yaml`, `compose.<env>.yaml` | Services (`app`, `css`, `worker`, `postgres`, `redis`, `stripe-mock`) and per-environment overlays |
| `envs/` | Per-environment configuration, see `envs/README.md` |
| `docs/adr/` | Architecture decision records |

## Development

- `make test` runs the Minitest suite and system tests (headless Chromium in the container) in the test stack against `querydock_test`.
- `make lint` runs RuboCop, erb_lint, i18n-tasks, Brakeman, bundler-audit and database_consistency. `make fmt` autocorrects.
- `make hooks` installs the git pre-commit hook (RuboCop on staged files and `make lint`).
- `make console`, `make sh`, `make db-prepare`, `make seed`, `make annotate`.
- After changing the `Gemfile`, run `make build` (gems are baked into the dev image).
- Development-only tools: `/sidekiq` (Sidekiq Web) and `/pghero` (database health), both visible only to signed-in platform admins (`users.admin`), the rack-mini-profiler badge on pages, the Bullet footer.
- Mail in development is not delivered: Action Mailer writes files to `tmp/mails/` (password reset links are in there); no SMTP is configured.

### Accounts and organizations

Sign up creates a user, an organization they own and an owner membership in one transaction. Users may belong to several organizations; the current one is kept in the session (switcher in the navigation). Roles per membership: owner, admin, member (an organization always keeps one owner). Members page: change roles, remove members, invite by email: the invitation link is shown on the page, nothing is emailed. Tenant data is always reached through `Current.organization`, see ADR 0020.

### Search API

`GET /api/v1/search?engine=google|bing&q=...` with an API key (`Authorization: Bearer <key>` or `api_key`), documented in [docs/api.md](docs/api.md) and [docs/openapi.yaml](docs/openapi.yaml). `make seed` (development only) creates one demo key per demo organization and prints it once; `make api-key ORG=demo-org NAME=...` creates more in any environment. Try it:

```sh
make seed          # prints: API key for Demo Org (demo-org): sk_...
curl -H "Authorization: Bearer sk_..." "http://localhost:3100/api/v1/search?engine=google&q=coffee+beans&country=us&language=en"
```

The stack must be restarted (`make up`) after pulling changes that add environment variables (`API_RATE_LIMIT`, `API_RATE_WINDOW_SECONDS`, `API_ORG_RATE_LIMIT`, `API_IP_RATE_LIMIT`, `API_IP_RATE_WINDOW_SECONDS`).

Search log retention: each request is stored as a `Search` row (including the raw `q`) and deleted after `SEARCH_LOG_RETENTION_DAYS` days (default 30) by `PruneSearchesJob`, scheduled daily with sidekiq-cron (ADR 0028). Rate limits survive a broken cache: the API and the Stripe webhook fail open, sign-in, sign-up and password reset fail closed (ADR 0027). Request logs carry the length of `q`, never its text. Prefer the `Authorization` header to the `api_key` parameter, see [docs/api.md](docs/api.md).

### Dashboard

After sign-in the landing page is the dashboard (`/dashboard`) inside an app shell (sidebar, organization switcher, language switcher, user menu). It shows the month's searches against the plan limit, today's searches, a 14-day chart and the latest requests, and updates live over Turbo Streams (Action Cable on Redis, one signed stream per organization and language, throttled to one refresh a second, ADR 0033). Other pages: API keys (`/api-keys`: create in a modal, the key is shown once with a copy button, revoke with confirmation; owners and admins only for changes), Playground (`/playground`: runs a search through the same pipeline as the API and is billed like it, ADR 0034), Usage & billing (`/billing`), Audit log (`/audit-log`, owners and admins: filters and pagination) and Members. Try it with `make seed` and `demo@example.com`: send searches with the demo key (see "Search API") and watch the dashboard counter move. The stack must be restarted (`make up`) after pulling: the worker runs the refresh job.

### Billing

How the integration works, the API version, stripe-mock and the switch to a real Stripe account: [docs/stripe.md](docs/stripe.md).

Plans: free (100 searches a month, hard cap) and pro (5,000 included, overage billed). Upgrade and card management are Stripe-hosted pages (Checkout and Customer Portal, ADR 0029); the plan changes only when Stripe's webhooks are processed (`POST /stripe/webhooks`, stored in `stripe_events` and applied by `ProcessStripeEventJob`, ADR 0030). Search usage is sent to Stripe Billing Meters every 5 minutes by `ReportUsageJob` (ADR 0031): the app reports all usage and the included 5,000 are free through the tiers of the metered price in Stripe (first 5,000 units at 0, then the overage rate). Stripe ids and the grace period for past due payments (`STRIPE_PRICE_PRO_BASE`, `STRIPE_PRICE_PRO_METERED`, `STRIPE_METER_EVENT_NAME`, `STRIPE_PAST_DUE_GRACE_DAYS`) are in `envs/<env>.env`; `STRIPE_API_KEY` and `STRIPE_WEBHOOK_SECRET` are secrets (mocked in `envs/mock.env` locally). Billing reads its own Redis counter (served searches only) and Redis must persist (append-only, as in `compose.yaml`; ADR 0031). Processed Stripe events are deleted after `STRIPE_EVENT_RETENTION_DAYS` (default 90) by `PruneStripeEventsJob`. Restart the stack (`make up`) after pulling changes that add environment variables.

#### Billing locally

stripe-mock is stateless: it answers API calls but has no Checkout page and never sends webhooks (ADR 0032). `make stripe-event` plays Stripe's part: it builds a realistic event, signs it with the mock webhook secret and POSTs it to the running app.

```sh
make up && make seed
# 1. sign in at http://localhost:3100/session/new as demo@example.com / Demo-Passw0rd (owner of Demo Org)
# 2. open http://localhost:3100/billing and click "Upgrade to Pro": the app creates the Stripe customer and a
#    Checkout Session in stripe-mock and redirects to its (fake) checkout.stripe.com URL
# 3. play what Stripe would send after the payment:
make stripe-event TYPE=checkout.session.completed ORG=demo-org
make stripe-event TYPE=customer.subscription.updated ORG=demo-org            # period end, status active
# 4. reload /billing: plan Pro, status Active, usage against 5,000 included
make stripe-event TYPE=invoice.payment_failed ORG=demo-org                    # past due: grace period banner
make stripe-event TYPE=customer.subscription.updated ORG=demo-org STATUS=active   # any Stripe status works
make stripe-event TYPE=customer.subscription.deleted ORG=demo-org             # back to the free plan
```

Types: `checkout.session.completed`, `customer.subscription.created|updated|deleted`, `invoice.paid`, `invoice.payment_failed`. The worker applies each event within a second (`make logs`; processed events are the `stripe_events` rows and every change is in the audit log). Usage reporting: run `ReportUsageJob.perform_now` in `make console` or wait for the 5-minute schedule; the meter events go to stripe-mock, which accepts and forgets them. In tests the same stripe-mock container answers the real calls.

### Internationalization

English and Spanish through Rails I18n. The locale is chosen per request: `?locale=es`, then the signed-in user's saved preference (Settings page), then the `Accept-Language` header, then English. Every user-facing string uses `t()`; keys live in `config/locales/en.yml` and `config/locales/es.yml` (split later as `config/locales/<area>.<locale>.yml`). `make lint` fails on missing or unused keys.

To add a locale (for example `fr`): add `config/locales/fr.yml` (and per-area files), add `:fr` to `config.i18n.available_locales` in `config/application.rb` and to `locales` in `config/i18n-tasks.yml`, run `make lint`.

JSON API errors carry a stable machine `code` in English (never translated) and a human `message` translated according to `Accept-Language` (ADR 0027); the search API applies this rule.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

TBD

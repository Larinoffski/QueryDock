# Walkthrough: see every feature working

A hands-on tour. Each section has numbered steps, what you should see, and where the code lives. Everything runs locally in Docker with fake keys, no accounts and no secrets needed. Reference docs: [stack.md](stack.md), [features/](features/), [make.md](make.md), [api.md](api.md), [stripe.md](stripe.md), [performance.md](performance.md), [architecture.md](architecture.md).

Contents: [Start](#start) | [Demo accounts](#demo-accounts) | [1 Home and i18n](#1-home-and-i18n) | [2 Accounts](#2-sign-up-sign-in-and-password-reset) | [3 Organizations](#3-organizations-roles-and-invitations) | [4 API keys](#4-api-keys) | [5 Search API](#5-search-api) | [6 Playground](#6-playground) | [7 Dashboard](#7-live-dashboard) | [8 Audit log](#8-audit-log) | [9 Billing](#9-billing) | [10 SSO](#10-single-sign-on) | [11 SCIM](#11-scim) | [12 Domain verification](#12-staff-domain-verification) | [13 Ops pages](#13-ops-pages) | [14 Quality](#14-quality-gates) | [15 Performance](#15-performance) | [16 Terraform](#16-terraform) | [Technology and feature map](#technology-and-feature-map)

## Start

Prerequisites: Docker with Compose v2 and `make`. Nothing else is installed on the host.

```sh
make build        # once; builds the dev image (large: it includes Chromium for system tests)
make up           # app, css, worker, postgres, redis, stripe-mock, mock-saml
make seed         # demo data; prints the demo API keys and a SCIM token ONCE: copy them
```

Open http://localhost:3100. Health check: http://localhost:3100/up. `make logs` follows the logs, `make down` stops everything.

Keep the printed values in shell variables for the curl examples below:

```sh
export KEY=sk_...          # "API key for Demo Org (demo-org): sk_..."
export TOKEN=scim_...      # "SCIM token for Demo Org (shown once): scim_..."
```

If you lost them: `make api-key ORG=demo-org NAME=walkthrough` prints a new key; a new SCIM token is generated on `/settings/sso`.

## Demo accounts

Sign in at http://localhost:3100/session/new.

| Email | Password | Role |
|---|---|---|
| `demo@example.com` | `Demo-Passw0rd` | Owner of "Demo Org", member of "Second Org" |
| `admin@example.com` | `Admin-Passw0rd` | Platform admin (`users.admin`); admin member of Demo Org |
| `owner@example.com` | `Owner-Passw0rd` | Owner of "Second Org", Spanish preference |
| `member1@example.com` | `Member-Passw0rd` | Admin of Demo Org (`member2` to `member5` are plain members, same password) |

Seeds also create a pending invitation for `invited@example.com`, 140 searches over 14 days and 40 audit events for Demo Org, and an SSO connection to the mock IdP with the verified domain `acme.test`. Code: `db/seeds.rb`.

## 1. Home and i18n

1. Open http://localhost:3100. You see the landing page with a Turbo Frame ("about") and a Stimulus demo.
2. Open http://localhost:3100/?locale=es: the page is in Spanish. The locale is chosen per request: `?locale=`, then the signed-in user's saved preference, then `Accept-Language`, then English.
3. Check the header: `curl -s -H "Accept-Language: es" http://localhost:3100/ | grep -i "<html"` shows `lang="es"`.

To add a locale (for example `fr`): add `config/locales/fr.yml` and per-area files, add `:fr` to `config.i18n.available_locales` in `config/application.rb` and to `locales` in `config/i18n-tasks.yml`, then run `make lint`.

Where: `app/views/home/`, `app/controllers/concerns/localizable.rb`, `config/locales/*.en.yml` and `*.es.yml`, `app/javascript/controllers/`. `make lint` fails on missing or unused translation keys. ADR: [0019](adr/0019-english-and-spanish-through-rails-i18n.md).

## 2. Sign-up, sign-in and password reset

1. Open http://localhost:3100/registration/new and create an account. One transaction creates the user, an organization and an owner membership; you land on the dashboard.
2. Sign out from the user menu (sidebar), then sign in at `/session/new`. Sign-in attempts are throttled (10 per 3 minutes by IP, 10 per 15 minutes by email) and recorded in the audit log.
3. Request a reset at http://localhost:3100/passwords/new. No mail is delivered in development: the message is written to `tmp/mails/`; open the newest file there and follow the link to `/passwords/<token>/edit`. Passwords need at least 12 characters.

Where: `app/controllers/sessions_controller.rb`, `registrations_controller.rb`, `passwords_controller.rb`, `app/controllers/concerns/authentication.rb`, `app/models/user.rb`, `app/models/session.rb`. ADR: [0021](adr/0021-rails-built-in-authentication-instead-of-devise.md).

## 3. Organizations, roles and invitations

1. Sign in as `demo@example.com`. The sidebar switcher lists Demo Org and Second Org; switching changes the data you see (`Current.organization`).
2. Open http://localhost:3100/members: change a role, remove a member, or invite an email. The invitation link is shown on the page (nothing is emailed). A pending one for `invited@example.com` exists already.
3. Open the invitation link in a private window and sign up or in with the invited email: the invitation can only be accepted by that address and only once.
4. Sign in as `member2@example.com`: the member sees the pages but cannot change anything (no key creation, no upgrade button, no audit log).
5. An organization always keeps one owner: try demoting yourself as the only owner and it is refused.
6. Create another organization from the switcher (`/organizations/new`); edit it at `/organization/edit`.

Where: `app/controllers/memberships_controller.rb`, `invitations_controller.rb`, `invitation_acceptances_controller.rb`, `organizations_controller.rb`, `current_organizations_controller.rb`, `app/controllers/concerns/role_authorization.rb`, `app/models/membership.rb`, `app/models/invitation.rb`, tenant isolation test `test/integration/tenancy_test.rb`. ADRs: [0020](adr/0020-organizations-as-tenants-with-row-level-organization-id.md), [0022](adr/0022-roles-in-membership-without-a-policy-gem.md).

## 4. API keys

1. As `demo@example.com` open http://localhost:3100/api-keys and click to create a key in the modal.
2. The full key is shown once with a copy button. After closing the dialog only the prefix is visible; the database stores a SHA-256 digest.
3. Revoke a key (with confirmation); a revoked key answers 401 on the API.
4. From the CLI: `make api-key ORG=demo-org NAME="CI"`.

Where: `app/controllers/api_keys_controller.rb`, `app/models/api_key.rb`, `lib/tasks/api_keys.rake`, Stimulus `dialog` and `clipboard` controllers. ADR: [0023](adr/0023-api-keys-stored-as-sha-256-digests-with-a-visible-prefix.md).

## 5. Search API

Full reference: [api.md](api.md), machine-readable spec: [openapi.yaml](openapi.yaml). No real search engine is called: pages are generated locally per source and parsed with Nokogiri.

```sh
# Google-like results (the key goes in the Authorization header, the only accepted transport)
curl -s -H "Authorization: Bearer $KEY" \
  "http://localhost:3100/v1/results?source=google&query=coffee+beans&country=us&language=en"

# Bing-like markup, page 2, Mexico, Spanish wording
curl -s -H "Authorization: Bearer $KEY" \
  "http://localhost:3100/v1/results?source=bing&query=caf%C3%A9&page=2&country=mx&language=es"

# Bypass the one-hour shared cache
curl -s -H "Authorization: Bearer $KEY" "http://localhost:3100/v1/results?source=google&query=coffee+beans&no_cache=true"
```

What to see: `request`, `results` (`organic`, `ads`, `questions`, `related`), `info`, `pagination`; `request.cached` is `false` the first time and `true` on a repeat; `country` changes result domains; `language=es` changes the wording.

Errors (stable English `code`, `message` translated by `Accept-Language`):

```sh
curl -i -H "Accept-Language: es" -H "Authorization: Bearer $KEY" "http://localhost:3100/v1/results?source=yahoo&query=x"   # 400 invalid_parameter, in Spanish
curl -i "http://localhost:3100/v1/results?source=google&query=x"                                                          # 401 unauthorized
curl -i -H "Authorization: Bearer $KEY" http://localhost:3100/v1/nope                                                     # 404 not_found (JSON)
```

Rate limits (local values from `envs/local.env`: 60 requests per minute per key, 300 per organization, 600 per IP):

```sh
for i in $(seq 1 70); do curl -s -o /dev/null -w "%{http_code} " -H "Authorization: Bearer $KEY" \
  "http://localhost:3100/v1/results?source=google&query=load+$i"; done; echo
# 200 ... 200 429 429 ...   the 429 body has code rate_limited and a Retry-After header
```

Quota: the free plan has a hard cap of 250 searches a month (429 `quota_exceeded`); Demo Org starts on free, so about 250 of your requests will succeed until you upgrade (section 9). The playground and API share this counter.

Where: `app/controllers/v1/`, `app/models/serp/` (generator, markup, parsers, query), `app/models/serp/execution.rb`, `app/models/usage.rb`, `app/models/rate_limit_store.rb`, `app/models/search.rb`, `docs/openapi.yaml` (checked against real responses by a test). ADRs: [0024](adr/0024-serp-pages-generated-locally-and-parsed.md), [0025](adr/0025-usage-metering-in-redis-per-organization-per-month.md), [0026](adr/0026-serp-cache-shared-across-tenants-usage-counted-per-request.md), [0027](adr/0027-json-errors-with-a-stable-code-and-a-translated-message.md), [0028](adr/0028-search-log-retention-and-no-raw-queries-in-request-logs.md).

## 6. Playground

1. Open http://localhost:3100/playground, choose a source, query, country and language and run it.
2. You get rendered results, the raw JSON and a `curl` command to copy (pick one of your keys for the command).
3. The request goes through the same pipeline as the API (limits, quota, cache, search log) and counts against the same monthly quota, but uses an internal key with the `playground` scope that does not work on the API.

Where: `app/controllers/playgrounds_controller.rb`, `app/views/playgrounds/`, `app/models/serp/execution.rb`. ADR: [0034](adr/0034-playground-calls-the-search-pipeline-in-process-and-is-billed-like-the-api.md).

## 7. Live dashboard

1. Sign in as `demo@example.com`; the landing page is http://localhost:3100/dashboard: month quota progress, plan and status, today's searches, a 14-day chart (server-rendered SVG) and the latest 10 requests.
2. Keep it open. In a terminal send a search (section 5) or run one in the playground in another window.
3. Within 1 to 5 seconds the counters, chart and rows update without a reload (Turbo Streams over Action Cable; refreshes are throttled to one a second, so a burst collapses into one update).
4. Switch language with EN/ES in the header: the live block re-renders per language.

Where: `app/controllers/dashboards_controller.rb`, `app/jobs/dashboard_refresh_job.rb`, `app/channels/organization_stream_channel.rb`, `app/views/dashboards/`, system test `test/system/dashboard_test.rb`. ADR: [0033](adr/0033-live-dashboard-through-turbo-streams-with-organization-scoped-signed-streams.md).

## 8. Audit log

1. As an owner or admin open http://localhost:3100/audit-log: 40 seeded events on two pages, plus the ones your actions created (sign-ins, role changes, key creation, billing, SSO).
2. Filter by action, actor and date range; paginate (no total count is computed, which keeps it fast on millions of rows).
3. Append-only proof, from `make sh` then `bin/rails dbconsole`: `DELETE FROM audit_events;` fails with the trigger's error.

Where: `app/controllers/audit_events_controller.rb`, `app/models/audit_event.rb`, `db/migrate/20261128040002_make_audit_events_append_only.rb` (the trigger), `db/structure.sql`, `test/system/audit_log_test.rb`. ADR: [0040](adr/0040-audit-log-pagination-without-a-total-count.md).

## 9. Billing

Stripe is replaced by `stripe-mock` (no payment pages, no webhooks), and `make stripe-event` plays Stripe's part. Background: [stripe.md](stripe.md).

1. Sign in as `demo@example.com`, open http://localhost:3100/billing: plan Free, usage against 250.
2. Click "Upgrade to Pro": the app creates a customer and a Checkout Session in stripe-mock and redirects (303) to a fake `checkout.stripe.com` URL. That page does not exist; go back.
3. Send what Stripe would send after payment, then reload `/billing`:

```sh
make stripe-event TYPE=checkout.session.completed ORG=demo-org
make stripe-event TYPE=customer.subscription.updated ORG=demo-org
# /billing: plan Pro, status Active, usage against 10,000 included
make stripe-event TYPE=invoice.payment_failed ORG=demo-org                          # past due: grace-period banner
make stripe-event TYPE=customer.subscription.updated ORG=demo-org STATUS=active     # back to active
make stripe-event TYPE=customer.subscription.deleted ORG=demo-org                   # canceled: Free again
```

4. The worker applies each event within a second (`make logs`). Every change is in `/audit-log` as `billing.*`, and each webhook is a `stripe_events` row. Send the same event twice: the duplicate is acknowledged but not reprocessed.
5. Usage reporting: in `make console` run `ReportUsageJob.perform_now`, or wait for the 5-minute schedule. Meter events go to stripe-mock, which accepts and forgets them.

Where: `app/controllers/billings_controller.rb`, `app/controllers/billing/`, `app/controllers/stripe_webhooks_controller.rb`, `app/models/stripe_event.rb`, `app/models/usage_report.rb`, `app/models/organization/billable.rb`, `app/jobs/process_stripe_event_job.rb`, `app/jobs/report_usage_job.rb`, `lib/tasks/stripe.rake`. ADRs: [0029](adr/0029-hosted-stripe-checkout-and-customer-portal.md), [0030](adr/0030-stripe-webhooks-stored-and-processed-idempotently.md), [0031](adr/0031-usage-reported-to-stripe-billing-meters.md), [0032](adr/0032-stripe-mock-and-a-signed-event-simulator-for-local-billing.md).

## 10. Single sign-on

`make seed` starts a mock SAML IdP (`boxyhq/mock-saml`) at http://localhost:4100 and connects Demo Org to it with the verified domain `acme.test` and just-in-time provisioning.

1. Open http://localhost:3100/sso/new (or click "Sign in with SSO" on `/session/new`).
2. Enter `anyone@acme.test`. The browser goes to the mock IdP at http://localhost:4100; pick any user name.
3. You return to the app signed in as a new member of Demo Org. In `/audit-log` see `sso.jit_provisioned` and `sso.login`.
4. Try `someone@other.test`: no organization claims that domain, so SSO is unavailable.
5. Owners configure it at http://localhost:3100/settings/sso: IdP metadata URL, domain, "Require single sign-on", JIT, default role. SP values for an IdP: metadata `http://localhost:3100/sso/demo-org/metadata`, ACS `http://localhost:3100/sso/demo-org/acs`. With "Require single sign-on" on, passwords are refused for the domain except for organization owners.

Where: `app/controllers/sso/`, `app/controllers/sso_connections_controller.rb`, `app/models/sso_connection.rb` and `app/models/sso_connection/`. Tests sign SAML responses with a key generated at test time and never call the mock IdP. ADRs: [0035](adr/0035-saml-2-service-provider-with-ruby-saml-and-a-connection-per-organization.md), [0038](adr/0038-mock-saml-idp-container-for-local-sso.md).

## 11. SCIM

SCIM 2.0 at `/scim/v2`, authenticated by the organization's token (shown once on `/settings/sso`, owners only, and printed by `make seed`).

```sh
curl -s -H "Authorization: Bearer $TOKEN" http://localhost:3100/scim/v2/Users
curl -s -H "Authorization: Bearer $TOKEN" 'http://localhost:3100/scim/v2/Users?filter=userName%20eq%20%22anna@acme.test%22'

curl -s -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/scim+json' \
  -d '{"schemas":["urn:ietf:params:scim:schemas:core:2.0:User"],"userName":"anna@acme.test","externalId":"idp-1","name":{"givenName":"Anna","familyName":"Acme"},"active":true}' \
  http://localhost:3100/scim/v2/Users          # 201; note the "id"

# deactivate (Okta shape; Entra sends {"op":"Replace","path":"active","value":"False"}); put the id in ID
curl -s -X PATCH -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/scim+json' \
  -d '{"schemas":["urn:ietf:params:scim:api:messages:2.0:PatchOp"],"Operations":[{"op":"replace","value":{"active":false}}]}' \
  http://localhost:3100/scim/v2/Users/ID
```

What to see: the user appears in `/members` and the audit log (actor "SCIM"); after deactivation the user's sessions and live pages end at once. Users outside the verified domain are refused (400), and the last owner cannot be removed. Discovery endpoints: `/scim/v2/ServiceProviderConfig`, `/ResourceTypes`, `/Schemas`.

Where: `app/controllers/scim/v2/`, `app/models/sso_connection/scim.rb`, `app/models/membership/scim_resource.rb`, `app/models/scim/user_attributes.rb`. ADR: [0037](adr/0037-scim-2-with-a-per-organization-token-and-immediate-deactivation.md).

## 12. Staff domain verification

An SSO domain works only after platform staff verify it (in production this would be a DNS TXT check).

1. Sign in as `admin@example.com` and open http://localhost:3100/admin/sso-connections: the pending domain claims of all organizations, each with a verify button. Other users get no access.
2. As the Demo Org owner change the domain on `/settings/sso`: verification and "Require single sign-on" reset; verify again here (or in `make sh`: `bin/rails sso:verify_domain ORG=demo-org`).

Where: `app/controllers/admin/sso_connections_controller.rb`, `lib/tasks/sso.rake`. ADR: [0036](adr/0036-sso-email-domains-are-verified-and-assertions-are-bound-to-the-domain.md).

## 13. Ops pages

Available in the development stack (the default) to signed-in platform admins only.

1. Sign in as `admin@example.com`.
2. http://localhost:3100/sidekiq: queues, the cron schedule (usage reporting, pruning), retries.
3. http://localhost:3100/pghero: slow queries, index and table sizes.
4. As any other user both return 404. The routes are defined only in development (`config/routes.rb`, `AdminConstraint`).

Also in development: the rack-mini-profiler badge on pages and the Bullet footer (N+1 detection).

## 14. Quality gates

```sh
make lint    # RuboCop, erb_lint, i18n-tasks, Brakeman, bundler-audit, database_consistency
make test    # unit, integration and system tests in the test stack, with coverage
```

`make test` runs 634 tests and 19 system tests at 96.5% line coverage (SimpleCov minimum 90%). CI (`.github/workflows/ci.yml`) runs the same on `ENV=test` without secrets. `make check-env` proves env-file precedence and that mock keys cannot reach staging or production. ADR: [0018](adr/0018-code-quality-gates.md). Details: [make.md](make.md#quality).

## 15. Performance

Everything is written to `tmp/perf/`. Details and measured results: [performance.md](performance.md).

```sh
make seed-volume     # 2,000,000 audit_events and searches for the load-test organization
make bench           # tmp/perf/bench.txt, bench_full.txt: benchmark-ips and EXPLAIN ANALYZE
make profile         # tmp/perf/profile.txt, memory.txt, stackprof.json
make load            # k6 against the prod image: tmp/perf/load.txt, k6_summary.json, docker_stats.txt
make down ENV=load   # stop the load stack
rm tmp/perf/keys.*   # plaintext throwaway load-test keys
```

Flame graph: drop `tmp/perf/stackprof.json` onto https://www.speedscope.app, or in `make sh` run `bundle exec stackprof --d3-flamegraph tmp/perf/stackprof_wall.dump > tmp/perf/flamegraph.html` and open that file. Headline results (laptop, 200 req/s for 60 s): about 196 RPS, p50 4.7 ms, p95 11.1 ms, p99 19.6 ms, 0% errors; the audit-log page on 2 million rows went from 76.8 ms to 0.034 ms after removing `COUNT(*)`. ADR: [0039](adr/0039-performance-methodology-benchmarks-profiles-and-constant-arrival-rate-load.md).

## 16. Terraform

```sh
make terraform-validate   # fmt -check, init -backend=false, validate in a pinned image; no AWS credentials
```

Expect it to finish without errors. Read `infra/terraform/` (modules `network`, `data`, `app`) and [infra/terraform/README.md](../infra/terraform/README.md). The layout is validated only, never applied. ADR: [0041](adr/0041-terraform-for-aws-ecs-fargate-validated-only.md).

## Technology and feature map

Details per technology: [stack.md](stack.md). Details per feature: [features/](features/).

| Topic | Where to look |
|---|---|
| Rails 8.1 / Ruby 3.4 | `Gemfile`, `Gemfile.lock` (Rails 8.1.4.1), `Dockerfile`, [ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md), Rails 8 `rate_limit` in `app/controllers/v1/` |
| Hotwire | Turbo Streams dashboard (`app/channels/organization_stream_channel.rb`, `app/jobs/dashboard_refresh_job.rb`), Turbo Frames (modals, `/about`), Stimulus in `app/javascript/controllers/`; http://localhost:3100/dashboard |
| Tailwind | `tailwindcss-rails` 4.7, `app/assets/tailwind/`, views in `app/views/`; the `css` compose service |
| PostgreSQL | `db/structure.sql` (trigger, partial indexes, jsonb), `strong_migrations`, `database_consistency` in `make lint`, `/pghero`, `EXPLAIN` in `make bench` |
| Redis | usage counters and Lua quota in `app/models/usage.rb`, shared SERP cache in `app/models/serp.rb`, `app/models/rate_limit_store.rb`, Action Cable |
| Sidekiq | `app/jobs/`, `config/schedule.yml` (sidekiq-cron), `/sidekiq`, [ADR 0013](adr/0013-sidekiq-and-redis-instead-of-solid-stack.md) |
| Stripe | [stripe.md](stripe.md), `app/controllers/billing/`, `app/controllers/stripe_webhooks_controller.rb`, `make stripe-event`, section 9 |
| Terraform / AWS | `infra/terraform/`, `make terraform-validate`, [architecture.md](architecture.md#6-deployment-on-aws) |
| SAML / SCIM / audit / permissions | `app/controllers/sso/`, `app/controllers/scim/v2/`, `app/models/audit_event.rb`, `app/controllers/concerns/role_authorization.rb`; sections 3, 8, 10, 11, 12 |
| Usage-based billing | `app/jobs/report_usage_job.rb`, `app/models/usage_report.rb`, `/billing`, [ADR 0031](adr/0031-usage-reported-to-stripe-billing-meters.md) |
| API playground and dashboard | http://localhost:3100/playground, http://localhost:3100/dashboard, `app/controllers/playgrounds_controller.rb` |
| Core algorithms | `app/models/serp/` (page generator, per-engine markup, Nokogiri parsers), Lua quota reserve in `app/models/usage.rb`, SAML flow state in `app/models/sso_connection/` |
| Performance profiling | `perf/` (`bench.rb`, `profile.rb`, `k6/search.js`), [performance.md](performance.md), section 15 |
| Native gems (arm64 and x86_64) | `Gemfile.lock` platform entries (`aarch64-linux`, `arm64-darwin`: nokogiri, pg), dev image with Chromium and `postgresql-client-18` running on arm64 (`Dockerfile`) |
| Security | `make lint` (Brakeman, bundler-audit), CSP in `config/initializers/`, hashed keys and tokens, SSRF guards in `app/models/sso_connection/idp_metadata.rb`, [ADRs 0004 to 0011](adr/) on secrets handling |

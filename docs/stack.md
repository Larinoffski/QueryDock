# Technology stack

One section per technology the project uses. Every section has the same four parts: **Where it is used** (files and classes), **Why this and not the alternative** (decision records), **How to see it working** (a URL or a command and what to expect) and **Notes** (versions, gotchas). Versions come from `Gemfile.lock`, `compose.yaml` and the `Dockerfile`; the stack is started with `make up` (see [make.md](make.md)) and the demo accounts are listed in [walkthrough.md](walkthrough.md#demo-accounts).

| Technology | Role | Section |
|---|---|---|
| Ruby 3.4 | Language and runtime | [Ruby](#ruby-34) |
| Rails 8.1 | Application framework (monolith) | [Rails](#rails-81) |
| PostgreSQL 18 | Durable data | [PostgreSQL](#postgresql-18) |
| Redis 8 | Cache, limits, billing counters, SSO state, pub/sub, job queues | [Redis](#redis-8) |
| Sidekiq 8 and sidekiq-cron | Background jobs and schedules | [Sidekiq](#sidekiq-8-and-sidekiq-cron) |
| Turbo (Drive, Frames, Streams) | Page navigation, partial updates, live updates | [Turbo](#hotwire-turbo-drive-turbo-frames-turbo-streams) |
| Stimulus | Small JavaScript behaviours | [Stimulus](#hotwire-stimulus) |
| importmap and Propshaft | Assets without Node | [Assets](#importmap-and-propshaft-no-node) |
| Tailwind CSS 4 | Styling | [Tailwind](#tailwind-css-4) |
| Action Cable | WebSocket transport of the live dashboard | [Action Cable](#action-cable) |
| Stripe | Subscriptions and usage billing | [Stripe](#stripe) |
| ruby-saml, SAML 2.0, SCIM 2.0 | Enterprise sign-in and provisioning | [SAML and SCIM](#ruby-saml-saml-20-and-scim-20) |
| Nokogiri | Result page generation and parsing | [Nokogiri](#nokogiri) |
| Docker, Compose, Make | Build, run and operate everything | [Docker and Make](#docker-compose-and-make) |
| Terraform and AWS | Deployment layout, validated only | [Terraform](#terraform-and-aws) |
| RuboCop, erb_lint, Brakeman and more | Quality gates | [Quality tools](#quality-tools) |
| Minitest, Capybara, json_schemer | Tests | [Testing](#testing) |
| benchmark-ips, stackprof, k6 and more | Performance measurement | [Performance tools](#performance-tools) |
| lograge, `/up`, Sidekiq Web, PgHero | Logging and operations | [Logging and ops](#logging-and-ops) |
| rails-i18n, `Localizable` | English and Spanish | [I18n](#i18n) |

## Ruby 3.4

**Where it is used.** `.ruby-version` (`ruby-3.4.13`) and `ARG RUBY_VERSION=3.4` in the `Dockerfile` (base image `ruby:3.4-slim`). The code uses `Data.define` for value objects (`Serp::Execution::Result`, `Organization::Activity::Stats`). The runtime preloads jemalloc (`LD_PRELOAD` in the `Dockerfile`).

**Why this and not the alternative.** Rails 8.1 on Ruby 3.4 is the stack of the project, chosen as one monolith without a separate front end or Node toolchain ([ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md)).

**How to see it working.** `make sh`, then `ruby -v` prints `ruby 3.4.13`.

**Notes.** The host needs no Ruby: gems are baked into the Docker image, so run `make build` again after any `Gemfile` change. The CI and the local stack use the same image.

## Rails 8.1

**Where it is used.** Everywhere under `app/`. Rails is `rails 8.1.4.1` (`Gemfile.lock`), `config.load_defaults 8.1` in `config/application.rb`, Puma 8.1.3 as the server.

- **Monolith** ([ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md)): one application serves the UI (`app/controllers/*`), the JSON API (`app/controllers/v1/`), SCIM (`app/controllers/scim/v2/`), SSO (`app/controllers/sso/`) and the Stripe webhook. No service-object layer and no policy gem.
- **Concerns.** Controller concerns `Authentication`, `OrganizationContext`, `RoleAuthorization` and `Localizable` (all included by `ApplicationController`); model concerns `Organization::Billable`, `Organization::Activity`, `Membership::ScimResource` and `SsoConnection::{IdpMetadata, Saml, Scim, Provisioning}`.
- **`Current`** (`app/models/current.rb`): `ActiveSupport::CurrentAttributes` with `session`, `organization`, `membership`, `api_key`, `ip_address`, `user_agent` (and `user` through the session). Tenant records are reached through `Current.organization.<association>`, never a global `find` ([ADR 0020](adr/0020-organizations-as-tenants-with-row-level-organization-id.md)).
- **Built-in authentication generator** ([ADR 0021](adr/0021-rails-built-in-authentication-instead-of-devise.md)): `User` with `has_secure_password`, a `Session` row per sign-in, the signed `session_id` cookie, `SessionsController`, `PasswordsController`, `PasswordsMailer`. Registration (`RegistrationsController`) is hand-written.
- **`rate_limit`**: `SessionsController`, `RegistrationsController`, `PasswordsController`, `Sso::SessionsController`, `Sso::AssertionsController`, `V1::BaseController`, `V1::ResultsController`, `PlaygroundsController`, `StripeWebhooksController`, `Scim::V2::BaseController`. All use `RateLimitStore` (`app/models/rate_limit_store.rb`), which decides fail-open or fail-closed when Redis fails ([ADR 0027](adr/0027-json-errors-with-a-stable-code-and-a-translated-message.md)).
- **`params.expect`**: strong parameters in `RegistrationsController`, `MembershipsController`, `InvitationsController`, `OrganizationsController`, `SettingsController`, `ApiKeysController` and `SsoConnectionsController`.
- **`normalizes`**: `User` (`email_address`, `name`, `locale`), `Organization` (`name`, `country`), `Invitation#email`, `ApiKey#name`, `SsoConnection` (`email_domain`, `idp_metadata_url`).
- **`generates_token_for`**: `Invitation` (`:acceptance`, 7 days, invalid once `accepted_at` is set, so a link works once). Password reset links use the token that `has_secure_password` provides (`User.find_by_password_reset_token!`).
- Also used: `allow_browser versions: :modern` and `stale_when_importmap_changes` in `ApplicationController`, `Rails.error.report` for handled failures, `with_lock` for row locks.

**Why this and not the alternative.** The monolith keeps one codebase and one deploy ([ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md)). Built-in authentication instead of Devise: less code to read, and SAML and SCIM need custom flows anyway ([ADR 0021](adr/0021-rails-built-in-authentication-instead-of-devise.md)). Roles in `Membership` instead of Pundit: three fixed roles ([ADR 0022](adr/0022-roles-in-membership-without-a-policy-gem.md)). Row-level `organization_id` tenancy instead of schema or database per tenant ([ADR 0020](adr/0020-organizations-as-tenants-with-row-level-organization-id.md)). Configuration through environment variables instead of Rails credentials ([ADR 0014](adr/0014-configuration-through-environment-variables.md)): `config/credentials.yml.enc` and the master key are not used.

**How to see it working.** `make console`, then `Rails.version` returns `"8.1.4.1"`. Throttling: send more than 60 requests a minute with one key (loop in [walkthrough.md](walkthrough.md#5-search-api)) and the 61st answers `429` with `code: rate_limited` and a `Retry-After` header. Tenancy: `test/integration/tenancy_test.rb`.

**Notes.** Only the frameworks that are used are loaded (`config/application.rb`): Active Storage is loaded but unused (variants disabled), Action Mailbox and Action Text are not. Production forces SSL (`force_ssl`, `assume_ssl`) and restricts hosts to `APP_HOSTS` (`/up` is exempt). Puma threads come from `RAILS_MAX_THREADS` (`config/puma.rb`), which also sizes the database pool and the Redis pool for `Usage`.

## PostgreSQL 18

**Where it is used.** `db/structure.sql` (schema), `db/migrate/`, `config/database.yml` (one connection from `DB_*` variables), image `postgres:18-alpine` in `compose.yaml` (data volume `postgres-data` at `/var/lib/postgresql`). The dev image carries `postgresql-client-18` because `pg_dump` refuses to dump a newer server.

- **`structure.sql`, not `schema.rb`**: `config.active_record.schema_format = :sql` in `config/application.rb`, because the append-only trigger and partial indexes cannot be expressed in `schema.rb`.
- **Append-only trigger**: `db/migrate/20261128040002_make_audit_events_append_only.rb` creates `audit_events_append_only()` and a `BEFORE UPDATE OR DELETE` row trigger on `audit_events`. It refuses every `DELETE` and every `UPDATE` except the foreign keys nulling `organization_id` or `actor_id` when an organization or user is deleted. `AuditEvent#readonly?` adds the same rule in Ruby.
- **Partial unique indexes**: one active playground key per organization (`api_keys`, where `revoked_at IS NULL` and `scopes = '{playground}'`); one pending invitation per organization and email (`invitations`, where `accepted_at IS NULL`); unique SCIM external id per organization (`memberships`, where not null); unique email domain among verified connections (`sso_connections`, where `verified_at IS NOT NULL`).
- **Row locks**: `Organization#with_lock` in `Organization::Billable` (`stripe_customer!`, `checkout_session`, every webhook sync), `Invitation#lock!` in `accept!`, `Organization.where(id:).lock` in `Membership#sole_owner?`, `with_lock` in `StripeEvent#process!` and `UsageReport#claim`.
- **`jsonb` and arrays**: `audit_events.metadata`, `searches.params`, `stripe_events.payload` (jsonb); `sso_connections.idp_certificates` and `api_keys.scopes` (arrays).
- **strong_migrations**: `config/initializers/strong_migrations.rb` sets `StrongMigrations.target_version = 18`; deliberate exceptions use `safety_assured` (as in the trigger migration).

**Why this and not the alternative.** PostgreSQL is part of the base stack ([ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md)). Durable state stays in PostgreSQL while Redis holds only counters, cache and queues ([ADR 0013](adr/0013-sidekiq-and-redis-instead-of-solid-stack.md)). Quotas are counted in Redis rather than in PostgreSQL, to avoid a hot row or a `COUNT` per request ([ADR 0025](adr/0025-usage-metering-in-redis-per-organization-per-month.md)). Stripe events are stored in a table that doubles as a dead letter queue ([ADR 0030](adr/0030-stripe-webhooks-stored-and-processed-idempotently.md)). The audit log is paginated without a total count ([ADR 0040](adr/0040-audit-log-pagination-without-a-total-count.md)). The append-only guarantee is enforced by the database so that no code path can bypass it ([ADR 0039](adr/0039-performance-methodology-benchmarks-profiles-and-constant-arrival-rate-load.md) explains why even the load-test seeding toggles the trigger inside one transaction).

**How to see it working.** `make sh`, then `bin/rails dbconsole` and `DELETE FROM audit_events;` fails with `audit_events is append-only: DELETE is not allowed`. Partial indexes: `\d api_keys` in the same console. Slow queries and index sizes: http://localhost:3100/pghero as `admin@example.com` (development only). `make lint` runs `database_consistency`, which compares models and schema.

**Notes.** Redis 8 locally and Valkey in the AWS layout are both used through the Redis protocol. A PostgreSQL major version change needs the dev image client, `StrongMigrations.target_version` and the Terraform engine version changed together. Tests use the database `querydock_test` and refuse any name that does not end in `_test` (`test/test_helper.rb`).

## Redis 8

**Where it is used.** Image `redis:8-alpine` with `--appendonly yes` and a volume (`compose.yaml`); `REDIS_URL` in `envs/<env>.env`. One instance serves six purposes:

| Purpose | Code | Keys |
|---|---|---|
| Cache store (`Rails.cache`) | `config.cache_store = :redis_cache_store` in development and production | SERP pages `serp:*` (`app/models/serp.rb`, one hour), dashboard chart `dashboard:chart:*` (`Organization::Activity`, 60 s) |
| Rate limits | `RateLimitStore` over `Rails.cache` | Rails' `rate_limit` counters |
| Quota and billable counters | `Usage` (`app/models/usage.rb`), Lua scripts `RESERVE`, `RELEASE`, `BILL` | `usage:org:<id>:<YYYY-MM>`, `usage:org:<id>:key:<key id>:<YYYY-MM>`, `billable:org:<id>:<YYYY-MM>`, all expiring after 45 days |
| SSO request state | `SsoConnection::Saml` | `sso:request:<sha256 of RelayState>` (10 minutes, read once with `GETDEL`), `sso:assertion:<sha256>` (replay guard) |
| Dashboard throttle lock | `DashboardRefreshJob.enqueue_throttled` | `dashboard:refresh:<organization id>` (`SET NX PX 1000`) |
| Action Cable and Sidekiq | `config/cable.yml`, `config/initializers/sidekiq.rb` | Pub/sub channels prefixed `query_dock_<env>`, Sidekiq queues |

**Why this and not the alternative.** Sidekiq, the Redis cache and the Redis cable adapter instead of Solid Queue, Solid Cache and Solid Cable: the product needs Redis anyway and it keeps load off PostgreSQL ([ADR 0013](adr/0013-sidekiq-and-redis-instead-of-solid-stack.md)). Lua scripts make the quota check and increment atomic ([ADR 0025](adr/0025-usage-metering-in-redis-per-organization-per-month.md)). The cache is shared across tenants because a result page is public data ([ADR 0026](adr/0026-serp-cache-shared-across-tenants-usage-counted-per-request.md)). The SSO state lives in Redis rather than the session because the IdP posts cross-site and a `Lax` cookie is not sent ([ADR 0035](adr/0035-saml-2-service-provider-with-ruby-saml-and-a-connection-per-organization.md)).

**How to see it working.** `make console`, then `Usage.count(Organization.find_by(slug: "demo-org"))` after a search returns the month's count. `Usage.redis.call("SCAN", "0", "MATCH", "usage:*")` in the same console lists counters, or `docker exec querydock-redis-1 redis-cli --scan --pattern 'usage:*'` from the host (database 0 locally; tests use database 1 and a `test<N>:` key prefix). A repeated search shows `search_metadata.cached: true`.

**Notes.**
- **Billing counters need persistence.** `billable:*` is what Stripe is billed from ([ADR 0031](adr/0031-usage-reported-to-stripe-billing-meters.md)); without append-only persistence a restart loses unreported usage. Compose runs Redis with `--appendonly yes`.
- **Do not share an eviction policy with the cache in production.** Today cache, rate limits, counters, SSO state, Cable and Sidekiq all use the same `REDIS_URL`. An `allkeys-lru` or `volatile-*` policy, which is normal for a cache, would evict billing counters and queued jobs under memory pressure. Use `noeviction` plus persistence on this instance, or split the cache onto its own instance (a configuration and code change, since `Rails.cache` and `Usage.redis` both read `REDIS_URL`). See [features/operations.md](features/operations.md#before-a-real-deployment).
- `sidekiq 8.1.7` needs the `redis-client` gem (0.31.0); the `redis` gem (6.1.1) serves the cache store.

## Sidekiq 8 and sidekiq-cron

**Where it is used.** `config.active_job.queue_adapter = :sidekiq` (`config/application.rb`; `:test` in `config/environments/test.rb`), `config/initializers/sidekiq.rb`, `config/schedule.yml` (loaded by `sidekiq-cron` 2.4.0 at server start), the `worker` compose service (`bundle exec sidekiq`). All jobs run on the `default` queue.

| Job | Schedule (`config/schedule.yml`) | What it does |
|---|---|---|
| `PruneStaleSessionsJob` | `17 3 * * *` | Deletes sessions idle for over 30 days and closes their live pages |
| `PruneSearchesJob` | `41 3 * * *` | Deletes `Search` rows older than `SEARCH_LOG_RETENTION_DAYS` (default 30) |
| `ReportUsageJob` | `*/5 * * * *` | Sends billable usage to Stripe Billing Meters |
| `PruneStripeEventsJob` | `53 3 * * *` | Deletes processed Stripe events older than `STRIPE_EVENT_RETENTION_DAYS` (default 90) |
| `ProcessStripeEventJob` | not scheduled | Enqueued by the webhook; up to 10 attempts with growing waits, then the event is marked processed with the reason |
| `DashboardRefreshJob` | not scheduled | Enqueued one second ahead by the first served search of a window; broadcasts the live dashboard |

**Why this and not the alternative.** Sidekiq on Redis instead of Solid Queue ([ADR 0013](adr/0013-sidekiq-and-redis-instead-of-solid-stack.md)). Webhooks are stored and processed in a job so the endpoint answers fast and Stripe retries are harmless ([ADR 0030](adr/0030-stripe-webhooks-stored-and-processed-idempotently.md)). Usage is reported on a schedule, not per search, to keep a network call off the hot path ([ADR 0031](adr/0031-usage-reported-to-stripe-billing-meters.md)). Retention jobs exist because stored client input must not live forever ([ADR 0028](adr/0028-search-log-retention-and-no-raw-queries-in-request-logs.md)).

**How to see it working.** In development sign in as `admin@example.com` and open http://localhost:3100/sidekiq: the Cron tab lists the four schedules, with queues and retries. `make console` then `ReportUsageJob.perform_now` runs one report; `make logs` shows the worker.

**Notes.** `/sidekiq` is mounted only in development (`config/routes.rb`), behind `AdminConstraint`; there is no Sidekiq Web in staging or production. Cron expressions are evaluated in the worker's time zone (the containers do not set one, so UTC).

## Hotwire: Turbo Drive, Turbo Frames, Turbo Streams

**Where it is used.** `turbo-rails` 2.0.23 (bundles Turbo 8.0.23), imported in `app/javascript/application.js`.

- **Turbo Drive**: all navigation and form submissions by default. Opt-outs: `data-turbo="false"` on the Stripe checkout and portal forms (`app/views/billings/show.html.erb`; Turbo cannot follow a cross-origin redirect) and on the SCIM token button (`sso_connections/show.html.erb`). `data-turbo-confirm` guards revoking a key, removing a member and rotating the SCIM token. The stylesheet carries `data-turbo-track="reload"`. Redirects after destructive actions (sign-out, revoke, remove) use status 303.
- **Turbo Frames**, by view:

  | Frame id | View | Purpose |
  |---|---|---|
  | `about` | `home/index.html.erb`, `home/about.html.erb` | Link that swaps in the about text without a reload |
  | `new_api_key` | `api_keys/index.html.erb`, `api_keys/new.html.erb` | Modal form to create a key, inside a `<dialog>` |
  | `audit_events` | `audit_events/index.html.erb` | Filters and pagination stay in the frame and advance the URL (`data-turbo-action="advance"`) |
  | `playground` | `playgrounds/show.html.erb` | The form and its result are replaced together |

- **Turbo Streams**:
  - Over HTTP (`format.turbo_stream` in `ApiKeysController`): `api_keys/create.turbo_stream.erb` updates `new_api_key` with the one-time key, removes `api_keys_empty` and prepends the row to `api_keys`; `api_keys/destroy.turbo_stream.erb` replaces the revoked row.
  - Broadcast over Action Cable: `DashboardRefreshJob` replaces `#dashboard_live` (`dashboards/_live.html.erb`) for everyone who has `/dashboard` open; the page subscribes with `organization_stream_from` (`ApplicationHelper`), which renders a `<turbo-cable-stream-source>` with a signed stream name ([ADR 0033](adr/0033-live-dashboard-through-turbo-streams-with-organization-scoped-signed-streams.md)).

**Why this and not the alternative.** Hotwire through importmap keeps the stack free of Node ([ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md)). The dashboard replaces the whole live block through a throttled job instead of prepending rows or polling ([ADR 0033](adr/0033-live-dashboard-through-turbo-streams-with-organization-scoped-signed-streams.md)). Stripe forms leave Turbo because it cannot follow the cross-origin redirect ([ADR 0029](adr/0029-hosted-stripe-checkout-and-customer-portal.md)).

**How to see it working.** Frames: http://localhost:3100/audit-log (as an owner or admin), change a filter: the URL changes and only the frame reloads. Streams over HTTP: http://localhost:3100/api-keys, create a key: the key appears in the modal once and the row is prepended without a reload. Broadcast: see [Action Cable](#action-cable).

**Notes.** The CSP forbids inline scripts and styles (nonces are added to script and style tags automatically), so views never use inline `style` attributes: the progress bar is an SVG (`ApplicationHelper#progress_bar`). Pages that reveal a secret clear it before Turbo caches the page (`dialog#clear` on `turbo:before-cache`).

## Hotwire: Stimulus

**Where it is used.** `stimulus-rails` 1.3.4; controllers are loaded by `eagerLoadControllersFrom("controllers", application)` (`app/javascript/controllers/index.js`) from `app/javascript/controllers/`:

| Controller | What it does | Used in |
|---|---|---|
| `auto-submit` | Submits its form when a field changes | Organization switcher (`layouts/_sidebar_nav.html.erb`) |
| `clipboard` | Copies a field to the clipboard, shows a "copied" state, falls back to a hidden textarea | New API key, playground `curl` command, SSO copy fields, invitation link |
| `dialog` | Opens and closes a native `<dialog>`; closing empties its Turbo Frame so a one-time key never stays in the page | API keys page |
| `disclosure` | Shows and hides a panel, keeps `aria-expanded` in sync, closes on outside click or Escape | User menu, mobile navigation, raw JSON in the playground |
| `flash` | A toast that removes itself after a delay or when dismissed | `layouts/_flash.html.erb` |
| `toasts` | Moves server-rendered toasts from `<template>` elements into a live region so assistive technology announces them | `layouts/_flash.html.erb` |
| `hello` | Toggles a greeting; proves the importmap and Stimulus pipeline | Landing page (`home/index.html.erb`) |

**Why this and not the alternative.** Small behaviours without a front-end build or a SPA ([ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md)). Texts reach the controllers as translated `data-*` values, so Stimulus code contains no strings.

**How to see it working.** Open http://localhost:3100/ and press the button: the greeting toggles (`hello`). On http://localhost:3100/api-keys create a key and press Copy: the label changes to the translated "copied" text for two seconds (`clipboard`).

**Notes.** A new controller file in `app/javascript/controllers/` is picked up by name (`foo_controller.js` becomes `foo`) with no registration.

## importmap and Propshaft (no Node)

**Where it is used.** `config/importmap.rb` pins `application`, `@hotwired/turbo-rails` (`turbo.min.js`), `@hotwired/stimulus`, `@hotwired/stimulus-loading` and everything in `app/javascript/controllers`; `<%= javascript_importmap_tags %>` in `layouts/application.html.erb`; `importmap-rails` 2.2.3 and `propshaft` 1.3.2 serve the files. `vendor/javascript/` is empty.

**Why this and not the alternative.** esbuild or Vite would put Node on the build path; importmap keeps the stack Node-free ([ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md)). Propshaft is the Rails 8 default asset pipeline (no separate decision record).

**How to see it working.** `curl -s http://localhost:3100/ | grep importmap` shows the generated import map with fingerprinted URLs. `make build` and the production image need no Node.

**Notes.** `stale_when_importmap_changes` invalidates cached HTML when the import map changes. In production `assets:precompile` runs in the `release` target of the `Dockerfile` with placeholder variables, because the task boots the app.

## Tailwind CSS 4

**Where it is used.** `tailwindcss-rails` 4.7.0 with `tailwindcss-ruby` 4.3.4 (a standalone binary, platform gems for Linux and macOS, so no Node). Source `app/assets/tailwind/application.css` (`@import "tailwindcss"` plus component classes `card`, `field-input`, `btn-primary`, `btn-secondary`, `btn-danger`, `link`); output `app/assets/builds/tailwind.css` (git-ignored); linked in `layouts/application.html.erb`. The compose service `css` runs `bin/rails tailwindcss:watch[always]`; the `app` command and `make test` run `tailwindcss:build` first.

**Why this and not the alternative.** Part of the base stack through `tailwindcss-rails` ([ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md)); the standalone binary avoids Node.

**How to see it working.** `make logs` shows the `css` service rebuilding when a view changes. Edit a class in any view and reload http://localhost:3100/.

**Notes.** The CSP allows only `'self'` and nonced styles, so styling is class-based; computed widths are drawn as SVG instead of inline `style`. ERB files are checked by `erb_lint` ([Quality tools](#quality-tools)).

## Action Cable

**Where it is used.** `app/channels/organization_stream_channel.rb` (`OrganizationStreamChannel`), `app/channels/application_cable/connection.rb` (identifies `current_user` from the signed `session_id` cookie), `config/cable.yml` (Redis adapter in development and production, `channel_prefix: query_dock_<env>`; `test` adapter in tests), `ApplicationHelper#organization_stream_from`, `DashboardRefreshJob`. It runs inside the Puma process.

- A page subscribes with a **signed stream name** (`Turbo.signed_stream_verifier`, purpose `organization_stream`, valid 12 hours) that holds the organization id, the stream and the minimum role.
- On every subscribe, including reconnects, the channel also checks that the user is a member now with at least that role.
- Streams are named `organization:<id>:dashboard:<locale>:<admin|member>`.
- `User#disconnect_cable_connections` closes a user's sockets when a session ends, a membership is removed or stale sessions are pruned.

**Why this and not the alternative.** A custom channel instead of the stock `Turbo::StreamsChannel`, because a signed name proves only that the page was rendered for a member, not that the user still is one ([ADR 0033](adr/0033-live-dashboard-through-turbo-streams-with-organization-scoped-signed-streams.md)). The Redis adapter instead of Solid Cable ([ADR 0013](adr/0013-sidekiq-and-redis-instead-of-solid-stack.md)).

**How to see it working.** Sign in as `demo@example.com`, open http://localhost:3100/dashboard, then in another window or with `curl` send a search ([walkthrough.md](walkthrough.md#7-live-dashboard)): within one to five seconds the counters, chart and latest requests change without a reload. Tests: `test/channels/dashboard_stream_test.rb`, `test/channels/connection_test.rb`, `test/system/dashboard_test.rb`.

**Notes.** The CSP `connect_src` allows `wss:` (and `ws:` in development). After 12 hours an open page stops updating until reloaded. Because the partial is rendered outside a request, it must not read `Current.user`.

## Stripe

**Where it is used.** Gem `stripe` 21.1.0. `config/initializers/stripe.rb` (`Stripe.api_key`, `Stripe.api_base`), `config/initializers/billing.rb`, `Organization::Billable` (customer, Checkout and Portal sessions, webhook syncs), `Billing::CheckoutsController`, `Billing::PortalsController`, `StripeWebhooksController`, `StripeEvent`, `ProcessStripeEventJob`, `UsageReport`, `ReportUsageJob`, `lib/stripe_event_simulator.rb`, `lib/tasks/stripe.rake`. Details of the flows: [features/billing.md](features/billing.md); Stripe configuration, going live and limitations: [stripe.md](stripe.md).

**Why this and not the alternative.** Hosted Checkout and Portal instead of our own card form: no card data touches the app ([ADR 0029](adr/0029-hosted-stripe-checkout-and-customer-portal.md)). Webhooks stored first and applied idempotently with ordering watermarks ([ADR 0030](adr/0030-stripe-webhooks-stored-and-processed-idempotently.md)). Billing Meters with idempotent identifiers instead of legacy usage records ([ADR 0031](adr/0031-usage-reported-to-stripe-billing-meters.md)). stripe-mock as the stub, plus a signed-event simulator, instead of hand-written stubs or Stripe test mode in CI ([ADR 0017](adr/0017-stripe-mock-as-the-stripe-stub.md), [ADR 0032](adr/0032-stripe-mock-and-a-signed-event-simulator-for-local-billing.md)).

**How to see it working.** Sign in as `demo@example.com`, open http://localhost:3100/billing and press "Upgrade to Pro": the browser is redirected (303) to a fake `checkout.stripe.com` URL created by stripe-mock. Then run `make stripe-event TYPE=checkout.session.completed ORG=demo-org` and `make stripe-event TYPE=customer.subscription.updated ORG=demo-org` and reload `/billing`: plan Pro, status Active.

**Notes.**
- **API version.** The gem pins the API version it was released with and sends it on every request: `Stripe::ApiVersion::CURRENT` is `2026-11-18.endive` for 21.1.0 (print it with `make console`, then `Stripe.api_version`). The app does not override it. Webhook payload shape follows the version of the webhook endpoint in the Stripe dashboard, so create the endpoint with the same version; the code reads both old and new field locations ([stripe.md](stripe.md#2-api-version)).
- **stripe-mock.** Image `stripe/stripe-mock:v0.206.0`; stateless, ignores `Stripe-Version`, returns fake Checkout and Portal URLs and sends no webhooks.
- Outside development and test, redirects are allowed only to `https://checkout.stripe.com` and `https://billing.stripe.com` (`Billing::BaseController`), and the CSP `form-action` lists the same hosts.

## ruby-saml, SAML 2.0 and SCIM 2.0

**Where it is used.** Gem `ruby-saml` 1.18.1 (`~> 1.18`, kept current because it has had serious CVEs). SAML: `app/controllers/sso/`, `SsoConnection` and its concerns `Saml` and `IdpMetadata`, `config/initializers/sso.rb`. SCIM 2.0: `app/controllers/scim/v2/`, `SsoConnection::Scim` and `SsoConnection::Provisioning`, `Membership::ScimResource`, `Scim::UserAttributes`. Staff domain verification: `Admin::SsoConnectionsController`, `lib/tasks/sso.rake`. The full flow, every check at the ACS and the SCIM semantics are in [features/sso-and-scim.md](features/sso-and-scim.md).

**Why this and not the alternative.** `ruby-saml` directly instead of `omniauth-saml` (per-tenant settings need dynamic setup anyway) or a broker such as WorkOS or BoxyHQ Jackson (a dependency and a per-connection fee), SAML instead of OIDC because customers asking for SSO ask for SAML ([ADR 0035](adr/0035-saml-2-service-provider-with-ruby-saml-and-a-connection-per-organization.md)). Verified domains and domain-bound assertions so an IdP can never sign in another domain's user ([ADR 0036](adr/0036-sso-email-domains-are-verified-and-assertions-are-bound-to-the-domain.md)). SCIM with a per-organization bearer token and immediate deactivation ([ADR 0037](adr/0037-scim-2-with-a-per-organization-token-and-immediate-deactivation.md)). A mock IdP container so the redirect flow can be tried locally ([ADR 0038](adr/0038-mock-saml-idp-container-for-local-sso.md)).

**How to see it working.** After `make up` and `make seed`, open http://localhost:3100/sso/new, enter `anyone@acme.test`, pick any user on the mock IdP at http://localhost:4100 and return signed in as a new member of Demo Org; `/audit-log` shows `sso.jit_provisioned` and `sso.login`. SCIM: `curl -H "Authorization: Bearer $TOKEN" http://localhost:3100/scim/v2/ServiceProviderConfig` ([walkthrough.md](walkthrough.md#11-scim)).

**Notes.** The mock IdP is `boxyhq/mock-saml:1.5.0` in the `local` and `test` overlays only; it signs in any address of `acme.test`, `example.com` and `example.org` without real authentication. `SSO_ALLOW_INTERNAL_METADATA_HOSTS=true` (local and test) lets the app fetch metadata over the compose network; it is `false` in staging and production, where the SSRF guard blocks private addresses.

## Nokogiri

**Where it is used.** Gem `nokogiri` 1.19.7. Page generation builds HTML with `Nokogiri::HTML::Builder` (`app/models/serp/markup/google.rb`, `bing.rb`, used by `Serp::PageGenerator`); `Serp::Parsers::Google` and `Serp::Parsers::Bing` (on `Serp::Parsers::Base`) parse the page with `Nokogiri::HTML` and CSS selectors into one normalized structure. `SsoConnection::Saml` also uses it to inspect SAML signature and digest algorithms before validation.

**Why this and not the alternative.** Result pages are generated locally and parsed back, because parsing is the point of the product and no live engine may be scraped ([ADR 0024](adr/0024-serp-pages-generated-locally-and-parsed.md)). Generating HTML and parsing it, rather than returning JSON built directly, keeps the parsing step real.

**How to see it working.** `curl -H "Authorization: Bearer $KEY" "http://localhost:3100/v1/results?source=bing&query=coffee"`: the response is parsed from Bing-like markup; `source=google` gives different markup and results. Tests: `test/models/serp/page_generator_test.rb`, `test/models/serp/parsers_test.rb`.

**Notes.** Nokogiri ships precompiled native gems, so no libxml2 build is needed. `Gemfile.lock` lists the platforms `aarch64-linux`, `aarch64-linux-gnu`, `aarch64-linux-musl`, `arm-linux-gnu`, `arm-linux-musl`, `arm64-darwin`, `x86_64-darwin`, `x86_64-linux`, `x86_64-linux-gnu` and `x86_64-linux-musl`; `tailwindcss-ruby` has precompiled variants for most of them and `pg` for a subset (the rest compile against `libpq-dev`, installed in the `build` target), so the image builds on Apple silicon and on x86_64 Linux alike. Pages are deterministic: the RNG is seeded from a digest of (source, query, page, country, language).

## Docker, Compose and Make

**Where it is used.**
- **Image targets** (`Dockerfile`): `base` (runtime libraries), `build` (compilers and all gems), `dev` (adds PostgreSQL 18 client, Chromium and its driver; the code is bind-mounted by Compose), `release` (production gems only, `assets:precompile`) and `prod` (non-root user `rails`, uid 1000).
- **Services** (`compose.yaml`): `app` (Puma on 127.0.0.1:3100), `css` (Tailwind watcher), `worker` (Sidekiq), `postgres`, `redis`, `stripe-mock`; `mock-saml` in the `local` and `test` overlays; `k6` in the `load` overlay (profile `k6`).
- **Overlays**: `compose.local.yaml` (adds `mock-saml`), `compose.test.yaml` (no published ports, `css` and `worker` disabled, `mock-saml` for manual checks), `compose.load.yaml` (prod image, `querydock:load`, no stripe-mock or css, k6), `compose.staging.yaml` and `compose.production.yaml` (prod image, no postgres, redis or stripe-mock: database and Redis are platform services).
- **Env-file loading** (`Makefile`): `envs/<ENV>.env`, then `envs/mock.env` (for `local`, `test` and `load`), then `envs/secrets/<ENV>.env` if present, later files winning. The Makefile passes them as `--env-file` and unsets those keys in the child environment, so a file value always beats a shell variable; `compose.yaml` hands variables to containers with `${VAR:?}`, so a missing one fails `make config`.
- **Make**: every operation is a target ([make.md](make.md)); `make help` lists them.

**Why this and not the alternative.** One base file plus an overlay per environment ([ADR 0002](adr/0002-compose-overlay-per-environment.md)); non-secret configuration committed per environment ([ADR 0003](adr/0003-committed-non-secret-configuration.md)), mock keys committed for local and test ([ADR 0016](adr/0016-mocked-keys-in-committed-mock-env.md)), secrets from the platform when deployed ([ADR 0006](adr/0006-deployed-secrets-from-the-platform.md)); CI runs the `test` environment instead of a copy ([ADR 0015](adr/0015-ci-runs-the-test-environment.md)). The performance-only `load` environment is described in [ADR 0039](adr/0039-performance-methodology-benchmarks-profiles-and-constant-arrival-rate-load.md).

**How to see it working.** `make config ENV=local CONFIG_FLAGS=` prints the resolved Compose file; `make ps` lists services; `make check-env` runs `test/scripts/env_precedence.sh` and `test/scripts/mock_keys_isolation.sh` (file values beat the shell, mock keys cannot reach staging or production). `make config ENV=production` fails unless the secret variables are exported (CI uses dummy values).

**Notes.** `make down ENV=test` also stops the local database because `local` and `test` share one PostgreSQL container. The dev image is large because it includes Chromium. `ENV=load` keeps its stack up after `make load`; stop it with `make down ENV=load`.

## Terraform and AWS

**Where it is used.** `infra/terraform/` (root module, `terraform.tfvars.example`, commented-out S3 backend in `backend.tf`) with local modules `network` (VPC, subnets, NAT, security groups), `data` (RDS PostgreSQL 18, ElastiCache Valkey, S3 bucket) and `app` (ECR, ECS cluster, Fargate services `web` and `worker`, one-off `migrate` task, ALB with HTTPS, CloudWatch, IAM, CPU autoscaling for `web`). `required_version >= 1.9`, AWS provider `~> 6.0`. See [infra/terraform/README.md](../infra/terraform/README.md) and [architecture.md](architecture.md#6-deployment-on-aws).

**Why this and not the alternative.** Terraform and ECS Fargate instead of EC2 with autoscaling, Kamal, a community module or Pulumi/CDK; code validated only, because no AWS account is available ([ADR 0041](adr/0041-terraform-for-aws-ecs-fargate-validated-only.md)).

**How to see it working.** `make terraform-validate` runs `terraform fmt -check -recursive`, `init -backend=false` and `validate` in the pinned `hashicorp/terraform:1.14` image and ends without errors; no AWS credentials are needed. CI runs the same in the `terraform` job.

**Notes.** Nothing was ever planned or applied; semantic errors (quotas, names, engine versions) only appear on a real `plan`. Migrations are a manual `aws ecs run-task` step before a deploy.

## Quality tools

**Where it is used.** `make lint` runs, in order, RuboCop, `erb_lint`, `i18n-tasks health`, Brakeman, `bundler-audit check --update` and `database_consistency`; the first failure stops it. `make fmt` autocorrects.

| Tool | Version | Configuration and notes |
|---|---|---|
| RuboCop | 1.93.0 | `.rubocop.yml`: `rubocop-rails-omakase` plus `rubocop-performance`, `rubocop-minitest`, `rubocop-capybara`; `NewCops: enable`; `Minitest/MultipleAssertions` max 8 |
| erb_lint | 0.9.0 | `.erb_lint.yml`; runs RuboCop on ERB too |
| i18n-tasks | 1.2.1 | `config/i18n-tasks.yml`; fails on missing or unused EN and ES keys |
| Brakeman | 8.1.1 | Static security scan (`bundle exec brakeman --no-pager -q`) |
| bundler-audit | 0.9.3 | Known vulnerable gems; ignore list in `config/bundler-audit.yml` |
| database_consistency | 3.1.3 | `.database_consistency.yml`; models versus schema, one reviewed exception |
| Bullet | 8.3.1 | `config/initializers/bullet.rb`: logs and footer in development, raises in tests (an N+1 fails a test) |
| strong_migrations | 2.8.0 | Unsafe migrations fail; target version 18 |
| SimpleCov | 1.3.2 | `test/test_helper.rb`: 90% line minimum on the unit run; unit and system reports merge into `coverage/` |
| WebMock | 3.42.0 | No external HTTP in tests; localhost and the stripe-mock host are allowed |
| gitleaks | CI action | `secrets` job in `.github/workflows/ci.yml`; `.gitleaks.toml` extends the defaults with one reviewed exception for the throwaway mock IdP key |
| pre-commit hook | n/a | `.githooks/pre-commit`, installed by `make hooks` (`git config core.hooksPath .githooks`): RuboCop on staged Ruby files, then `make lint` |

**Why this and not the alternative.** Gates that fail before review, not in it; a plain hook script instead of lefthook so the host needs no extra tool ([ADR 0018](adr/0018-code-quality-gates.md)).

**How to see it working.** `make lint` prints no offenses and ends with exit status 0; add an unused key to `config/locales/en.yml` and `i18n-tasks health` fails. In development Bullet shows a footer on pages with N+1 queries.

**Notes.** gitleaks runs in CI only; the pre-commit hook does not run it. A deliberate exception is written down next to the code (`safety_assured`, a RuboCop disable with a reason).

## Testing

**Where it is used.** `test/` with Minitest 6.1.0 (`rails/test_help`): `models`, `controllers`, `integration` (including `v1/`, `sso/`, `scim/`), `jobs`, `channels`, `lib`, `system`; shell checks in `test/scripts`. `make test` (test stack, database `querydock_test`) runs 629 tests and 18 system tests at 96.5% line coverage.

- **Fixtures**: `test/fixtures/{users,organizations,memberships,api_keys,sso_connections}.yml` (all loaded, `fixtures :all`); helpers in `test/test_helpers/` for sessions, API keys, Stripe and signed SAML responses.
- **Parallel runs**: `parallelize(workers: :number_of_processors)`; each worker gets a database and a Redis key namespace (`Usage.namespace = "test<N>:"`).
- **System tests**: Capybara 3.40.0 with Selenium 4.54.0 and headless Chromium from the dev image (`test/application_system_test_case.rb`), run as a second process with `SYSTEM_TESTS=1 bin/rails test:system`.
- **OpenAPI validation**: `test/integration/v1/openapi_test.rb` validates real responses against `docs/openapi.yaml` with json_schemer 2.5.0.
- **Stubs**: Stripe calls go to the stripe-mock container; SAML responses are signed in the test with a key generated at test time and never call the mock IdP.

**Why this and not the alternative.** Minitest and fixtures are the Rails defaults. stripe-mock instead of per-call stubs, which drift from the real API ([ADR 0017](adr/0017-stripe-mock-as-the-stripe-stub.md)); tests and CI run without secrets ([ADR 0005](adr/0005-test-and-ci-run-without-secrets.md)); quality gates in [ADR 0018](adr/0018-code-quality-gates.md).

**How to see it working.** `make test` ends with the coverage line and exit status 0; open `coverage/index.html`. `make test` always runs the whole suite in the test stack; CI runs the same command with `ENV=test`.

**Notes.** Minitest 6 no longer ships `Object#stub`, so `ActiveSupport::TestCase#with_class_method` in `test/test_helper.rb` replaces a class method for a block. The system tests do not exercise the mock IdP: the Chromium in the test container cannot reach the host-published port ([ADR 0038](adr/0038-mock-saml-idp-container-for-local-sso.md)).

## Performance tools

**Where it is used.** `perf/bench.rb`, `perf/profile.rb`, `perf/k6/search.js`, `lib/tasks/perf.rake`, `lib/perf/`, `Makefile` targets `seed-volume`, `bench`, `profile`, `load`; `docs/performance.md` has the procedure and measured results.

| Tool | Version | Used for |
|---|---|---|
| benchmark-ips | 2.15.1 | `make bench`: page generation, parsers, cache miss versus hit |
| stackprof | 0.2.28 | `make profile`: CPU profile (wall and cpu clock) |
| memory_profiler | 1.1.0 | `make profile`: allocation report |
| rack-mini-profiler | 5.0.0 | Timing badge on pages (development only) |
| k6 | `grafana/k6:0.57.0` | `make load`: constant-arrival-rate load against the prod image |
| PgHero | 4.1.0 | `/pghero` in development: slow queries, index and table sizes |

**Why this and not the alternative.** Benchmarks, profiles and a constant-arrival-rate load model, not fixed virtual users, which hide latency when the server slows down; results are relative to one machine ([ADR 0039](adr/0039-performance-methodology-benchmarks-profiles-and-constant-arrival-rate-load.md)). The audit-log page lost its `COUNT(*)` as a measured fix ([ADR 0040](adr/0040-audit-log-pagination-without-a-total-count.md)).

**How to see it working.** `make seed-volume`, then `make bench`; results land in `tmp/perf/bench.txt`. `make load` writes `tmp/perf/load.txt`. Details: [performance.md](performance.md).

**Notes.** The tools are development or test gems; the production image excludes them (`BUNDLE_WITHOUT="development:test"`). Delete `tmp/perf/keys.*` after a load run: it holds throwaway plaintext keys.

## Logging and ops

**Where it is used.**
- **lograge** 0.16.0 (`config/initializers/lograge.rb`): one JSON line per request with Rails' standard fields plus `request_id`, `path` (tokens in `/invitations/` and `/passwords/` paths and sensitive query parameters filtered by `lib/sensitive_path.rb`), `params` and `query_length`. Disabled in the test environment. `request_id` is added by `ApplicationController`; the `/up` line (served by Rails' own controller) has none.
- **Request id**: `ApplicationController#append_info_to_payload`; production tags the log with `request_id` and writes to STDOUT at `RAILS_LOG_LEVEL` (default `info`).
- **Parameter filtering**: `config/initializers/filter_parameter_logging.rb` filters `passw`, `email`, `query`, `secret`, `token`, `_key`, `crypt`, `salt`, `certificate`, `saml`, `otp`, `ssn`, `cvv`, `cvc`.
- **Health check**: `GET /up` (`rails/health#show`): 200 when the app boots. Excluded from host authorization and from the production log (`silence_healthcheck_path`); the compose healthcheck and the ALB use it.
- **Sidekiq Web** at `/sidekiq` and **PgHero** at `/pghero`: development only, behind `AdminConstraint` (a session of a user with `users.admin`; everyone else gets 404).

**Why this and not the alternative.** Raw search queries never appear in request logs: `query` is filtered and only its length is logged ([ADR 0028](adr/0028-search-log-retention-and-no-raw-queries-in-request-logs.md)). The ops dashboards are development gems, so the routes exist only there.

**How to see it working.** `curl -i http://localhost:3100/up` returns `200`. Send a search and run `make logs`: the line is JSON with `request_id`, `params` showing `query` as `[FILTERED]` and `query_length`. Sign in as `admin@example.com` and open http://localhost:3100/sidekiq and http://localhost:3100/pghero; as another user both return 404.

**Notes.** There is no metrics or tracing stack and no error tracker configured: handled failures go through `Rails.error.report` and the log. Production needs its own monitoring ([features/operations.md](features/operations.md)).

## I18n

**Where it is used.** `rails-i18n` 8.1.0 (Rails' own strings in Spanish), `config/application.rb` (`available_locales` `en` and `es`, default `en`, fallback `en`), `app/controllers/concerns/localizable.rb`, `config/locales/*.en.yml` and `*.es.yml` (one file per area), `config/i18n-tasks.yml`, `User#locale`. In development and tests a missing translation raises (`raise_on_missing_translations`).

- **Locale order** (`Localizable`): `?locale=` parameter, then the signed-in user's saved preference, then `Accept-Language` (parsed by quality value), then English. The locale is kept in generated URLs only when it came from the parameter; responses negotiated by header add `Vary: Accept-Language`.
- The JSON API has no saved preference, so it uses parameter, header, default; error `code` stays English, `message` is translated ([ADR 0027](adr/0027-json-errors-with-a-stable-code-and-a-translated-message.md)).

**Why this and not the alternative.** A locale per request through `I18n.with_locale` instead of a locale in the URL path, which would change every route and API URL; a ten-line `Accept-Language` parser instead of a gem ([ADR 0019](adr/0019-english-and-spanish-through-rails-i18n.md)).

**How to see it working.** Open http://localhost:3100/?locale=es: Spanish text and `<html lang="es">`. `curl -s -H "Accept-Language: es" http://localhost:3100/ | grep -i "<html"` shows `lang="es"`. API: `curl -H "Accept-Language: es" "http://localhost:3100/v1/results?source=yahoo&query=x" -H "Authorization: Bearer $KEY"` returns code `invalid_parameter` with a Spanish message.

**Notes.** Every new string needs both locales or `make lint` fails. Adding a locale: [walkthrough.md](walkthrough.md#1-home-and-i18n). `config/i18n-tasks.yml` lists keys looked up dynamically (`api.errors.*`, `audit_events.actions.*`, `billings.plans.*`, ...) that are exempt from the unused check.

## Other gems

| Gem | Version | Role |
|---|---|---|
| pagy | 43.8.8 | Pagination; `pagy(:countless)` in the audit log (page size 25) |
| bcrypt | 3.1.22 | Password hashing for `has_secure_password` |
| bootsnap | 1.26.2 | Boot caching; precompiled in the production image |
| puma | 8.1.3 | Web server |
| annotaterb | 4.26.0 | Schema comments on models and routes (`make annotate`) |
| faker | 3.8.0 | Seed data (development) |

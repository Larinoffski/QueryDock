# Dashboard and playground

## Purpose

The signed-in product: an app shell with an organization switcher, a live dashboard of usage and requests, API key management, a playground to try the search API from the browser, and an audit log viewer. Authentication, roles and the audit log itself are in [accounts-and-organizations.md](accounts-and-organizations.md); the search pipeline in [search-api.md](search-api.md).

## How it works

### App shell

`layouts/application.html.erb` renders `layouts/_shell.html.erb` for a signed-in user with a current organization (otherwise the plain `_nav`). The shell has a desktop sidebar and an off-canvas mobile menu (both `layouts/_sidebar_nav.html.erb`), a top bar with the EN/ES switch and the user menu, and toasts for flash messages. The sidebar switcher is a form that submits itself on change (`auto-submit` Stimulus controller) to `CurrentOrganizationsController`. Items shown depend on the role: the audit log, organization settings and SSO settings are for owners and admins; the SSO domain page is for platform staff (`users.admin`). A signed-in user without any organization is sent to `/organizations/new` (`require_organization`).

### Live dashboard

`GET /dashboard` (`DashboardsController`) renders `dashboards/_live.html.erb`: usage of the month against the limit of the effective plan (a progress bar drawn as SVG), plan and subscription status, today's searches, a 14-day chart and the latest 10 requests. The stats come from `Organization::Activity#dashboard_stats`: today is counted live, the previous 13 days come from one grouped query cached in `Rails.cache` for 60 seconds (key by organization and UTC day).

**Broadcast path.** A served search creates a `Search` row; its `after_create_commit` calls `DashboardRefreshJob.enqueue_throttled(organization_id)` ([ADR 0033](../adr/0033-live-dashboard-through-turbo-streams-with-organization-scoped-signed-streams.md)):

1. A Redis lock `dashboard:refresh:<organization id>` is taken with `SET NX PX 1000`. If it is already held, nothing more happens: the window already has a refresh scheduled.
2. Otherwise one `DashboardRefreshJob` is enqueued one second ahead. A failed enqueue deletes the lock; any Redis error is reported and swallowed, so a search never fails because the dashboard could not be notified.
3. The job deletes the lock first (so a search during the render schedules the next refresh), loads the organization, reads the usage counter, computes the stats once and, for every available locale and for both role variants (`admin` and `member`), broadcasts a Turbo Stream `replace` of `#dashboard_live` to `organization:<id>:dashboard:<locale>:<role>` using the `dashboards/live` partial. Admins and owners see an upgrade link, members do not, rendered on the server.

A burst of searches therefore collapses into one update. Because Sidekiq polls its scheduled set, the delay between a search and the page changing is roughly 1 to 5 seconds. The whole live block is replaced, not a row prepended, so the numbers always agree with each other.

**Stream authorization** (`OrganizationStreamChannel`, `ApplicationCable::Connection`). The WebSocket connection itself requires the signed `session_id` cookie of an active session. The page subscribes through `organization_stream_from`, which renders a `<turbo-cable-stream-source>` carrying a signed stream name (`Turbo.signed_stream_verifier`, purpose `organization_stream`, valid 12 hours) whose payload holds organization id, stream name and minimum role. On every subscribe, reconnects included, the channel verifies the signature and that the connected user is a member of that organization right now with at least that role; otherwise it rejects. A removed member, or someone who copied a name from another user's page, cannot subscribe. A user's sockets are also closed when a session ends, stale sessions are pruned or a membership is removed (`User#disconnect_cable_connections`).

### API keys UI

`/api-keys` (`ApiKeysController`) lists the organization's keys for everyone (`ApiKey.listed`: the internal playground key is hidden), with prefix, creator and last use. Owners and admins can create and revoke. Creating opens a modal (`dialog` Stimulus controller, Turbo Frame `new_api_key`); the create response is a Turbo Stream that shows the full key **once** with a copy button (`clipboard` controller), sends `Cache-Control: no-store`, and prepends the row to the list. Closing the dialog empties the frame, and the page is cleaned before Turbo caches it, so the plaintext never stays in the page. Revoking asks for confirmation and replaces the row. Creation and revocation are audited (`api_key.created`, `api_key.revoked`). Only the SHA-256 digest is stored ([ADR 0023](../adr/0023-api-keys-stored-as-sha-256-digests-with-a-visible-prefix.md)).

### Playground

`/playground` (`PlaygroundsController`) runs a search for the signed-in user through the same `Serp::Execution` as the API, in process ([ADR 0034](../adr/0034-playground-calls-the-search-pipeline-in-process-and-is-billed-like-the-api.md)). The form (engine, query, page, country, language, optional key) lives in the Turbo Frame `playground`; the result shows rendered organic results, ads and related questions, a `curl` command to copy and the raw JSON. It is billed like the API: it consumes the monthly quota, writes a `Search` row (so it appears on the dashboard), and shares the **organization** rate limit counter with the API (the same Rails rate-limit scope and name). Quota and rate-limit refusals are shown as messages in the form. The search is attributed to the key chosen from the organization's active search keys, or by default to an internal key named "Playground" with the `playground` scope, which cannot authenticate API requests and whose plaintext is discarded; it is created on first use (one active per organization, enforced by a partial unique index).

### Audit log

`/audit-log` (`AuditEventsController`, owners and admins) lists the organization's events newest first, with filters for action, actor and date range inside the Turbo Frame `audit_events`. Pagination uses `pagy(:countless)`: it fetches one extra row to know whether a next page exists, so no `COUNT(*)` is run and the cost does not grow with the log ([ADR 0040](../adr/0040-audit-log-pagination-without-a-total-count.md)). The query is served by the `(organization_id, created_at)` index and actors are preloaded. Metadata is summarized as short, escaped text. Action labels come from `config/locales/audit_events.*.yml` and `sso.*.yml`; an unknown action is shown raw.

## Data model touched

`searches` (the dashboard's source), `api_keys`, `audit_events` (read), `organizations` and `memberships`. Redis: the usage counter (read), `dashboard:refresh:<id>` lock, pub/sub through Action Cable.

## Security and tenancy invariants

- Every page reads through `Current.organization`; another organization's key, event or stream is not reachable (404 or rejected subscription).
- Streams are per organization, locale and role, signed, expiring, and re-checked against membership on every subscribe. Role-dependent content is rendered per audience on the server, never hidden by CSS ([ADR 0033](../adr/0033-live-dashboard-through-turbo-streams-with-organization-scoped-signed-streams.md)).
- The key plaintext appears only in the create response, with `no-store`.
- The audit log is append-only in the database and readable only by owners and admins.
- The Content Security Policy forbids inline scripts and style attributes, which is why charts and progress bars are SVG.

## Configuration

No variables of its own. Throttle (one second), signing lifetime (12 hours) and chart cache (60 seconds) are constants in `DashboardRefreshJob`, `OrganizationStreamChannel` and `Organization::Activity`. The worker must run (Sidekiq) or the dashboard does not update. `REDIS_URL` serves lock, cache and Action Cable.

## How to verify by hand

1. Sign in as `demo@example.com`; http://localhost:3100/dashboard shows usage, plan, 14-day chart and latest requests.
2. Keep it open; send a search from a terminal (`make api-key ORG=demo-org NAME=docs`, then the curl in [search-api.md](search-api.md#how-to-verify-by-hand)) or run one in http://localhost:3100/playground: within 1 to 5 seconds the numbers and rows change without a reload. Switch EN/ES: the block re-renders per language.
3. http://localhost:3100/api-keys: create a key (shown once), copy it, close the dialog, revoke it (a revoked key answers 401).
4. http://localhost:3100/audit-log as an owner: filter by action and date; sign in as `member2@example.com` and the page is 403.
5. Proof of the append-only rule: [stack.md](../stack.md#postgresql-18).

## Tests

`test/controllers/{dashboards,api_keys,playgrounds,audit_events}_controller_test.rb`, `test/jobs/dashboard_refresh_job_test.rb`, `test/channels/{dashboard_stream,connection}_test.rb`, `test/models/organization/activity_test.rb`, `test/models/cable_disconnect_test.rb`, system tests `test/system/{dashboard,api_keys,playground,audit_log}_test.rb` (headless Chromium; the system test runs the refresh job inline).

## Known limits

- Updates take 1 to 5 seconds and stop after 12 hours on an open page until reload (the signed name expires).
- Disconnecting is per user: a user's other browsers reconnect, since they still hold a valid session.
- The dashboard partial is rendered outside a request, so it cannot use request state such as `Current.user`.
- The audit log shows no total and no jump to the last page; deep pages still pay for the offset (about 14.5 ms at page 2,500 on 2 million rows).
- The playground does not exercise API authentication or the per-key limit, and creates one extra key row per organization.
- Search history covers at most `SEARCH_LOG_RETENTION_DAYS` (30 by default).

# Security

Cross-cutting security design: what protects tenants from each other, how people and programs authenticate, where secrets live and what is not done yet. Feature-specific details are in the other guides: [accounts](accounts-and-organizations.md), [search API](search-api.md), [billing](billing.md), [SSO and SCIM](sso-and-scim.md).

## Tenancy

- An `Organization` is the tenant; every tenant-owned table has an `organization_id` ([ADR 0020](../adr/0020-organizations-as-tenants-with-row-level-organization-id.md)). Controllers reach tenant records only through `Current.organization.<association>`, never a global `find`, so a record of another organization is a **404, not a 403** and nothing leaks.
- `Current` (`app/models/current.rb`) holds the acting session, organization, membership and API key for one request. `OrganizationContext` sets the current organization from the session only if the user is still a member.
- Redis keys carry the organization id (`usage:org:<id>:...`, `billable:org:<id>:...`); the shared SERP cache holds only public data, with no tenant data ([ADR 0026](../adr/0026-serp-cache-shared-across-tenants-usage-counted-per-request.md)).
- Live streams are per organization and re-checked against membership on every subscribe ([ADR 0033](../adr/0033-live-dashboard-through-turbo-streams-with-organization-scoped-signed-streams.md)).
- Enforced by `test/integration/tenancy_test.rb` and code review; there are no default scopes to forget in jobs.

## Authentication and authorization

- **People**: email and password (`has_secure_password`, bcrypt, minimum 12 characters), a `Session` row per sign-in, a signed `httponly` `SameSite=Lax` cookie, idle timeout 30 days, session reset on sign-in (fixation) and on sign-out. Production sets `force_ssl`, which also marks cookies secure. Browser forms have Rails CSRF protection; the JSON API, SCIM and the Stripe webhook inherit from `ActionController::API` and have no cookies or CSRF (they authenticate by key, token or signature). The SAML ACS skips CSRF because the response is verified cryptographically and tied to the browser by a signed cookie.
- **Programs**: API keys (search scope), per-organization SCIM bearer token, Stripe webhook signature.
- **Roles**: `member < admin < owner` in `Membership` (`require_role`), no policy gem ([ADR 0022](../adr/0022-roles-in-membership-without-a-policy-gem.md)). Platform staff are `users.admin` (separate from roles); they can verify SSO domains and, in development, open `/sidekiq` and `/pghero` (`AdminConstraint`, 404 for everyone else).
- **Browsers**: `allow_browser versions: :modern`; hosts restricted to `APP_HOSTS` in production.
- **SSO**: SAML with domain-bound assertions, single-use state, SHA-2 only and break-glass for owners ([sso-and-scim.md](sso-and-scim.md)).

## Tokens are stored as digests

| Secret | Stored as | Shown |
|---|---|---|
| API key (`sk_` + 8 + 32 base58 characters) | SHA-256 hex digest, unique index; the 8-character prefix is kept for display ([ADR 0023](../adr/0023-api-keys-stored-as-sha-256-digests-with-a-visible-prefix.md)) | Once, at creation |
| SCIM token (`scim_...`) | SHA-256 digest | Once, at generation or rotation |
| SAML `RelayState` and assertion ids | SHA-256 of the value inside the Redis key | Never |
| Invitation links, password reset links | Not stored: signed, expiring tokens (`generates_token_for` 7 days; `has_secure_password` reset token) | In the link |

A fast hash is safe for keys because they carry about 190 bits of entropy; it keeps authentication one indexed lookup. A leaked database does not leak working keys. A lost key can only be replaced.

## Rate limits: fail open and fail closed

All limits use `RateLimitStore` over `Rails.cache` (Redis), which logs and reports a failing cache instead of raising ([ADR 0027](../adr/0027-json-errors-with-a-stable-code-and-a-translated-message.md)).

| Where | Limit | If Redis fails |
|---|---|---|
| Sign-in, sign-up, password reset, SSO start | 10 per 3 minutes per IP; sign-in and reset also 10 per 15 minutes per email | **Closed**: refused as throttled, because these limits stop password guessing and mail floods |
| API: per IP (before auth), per key, per organization | `API_IP_RATE_LIMIT`, `API_RATE_LIMIT`, `API_ORG_RATE_LIMIT` | **Open**: refusing everyone would be an outage |
| Stripe webhook | `STRIPE_WEBHOOK_RATE_LIMIT` per IP, default 300 a minute | Open |
| SAML ACS | 30 per minute per IP | Open (the response is verified anyway) |
| SCIM | 300 a minute per IP and per token | Open |
| Playground | the organization limit, shared with the API | Open |

## Content Security Policy

`config/initializers/content_security_policy.rb`: `default-src 'self'`, `script-src` and `style-src` `'self'` plus per-request nonces, `object-src 'none'`, `base-uri 'self'`, `frame-ancestors 'none'`, `img-src` and `font-src` `'self'` and `data:`, `connect-src` `'self'` and `wss:` (`ws:` in development), `form-action` `'self'` plus `https://checkout.stripe.com` and `https://billing.stripe.com`. It is enforced in production and report-only in development. There are no inline styles or scripts; charts and progress bars are SVG. The SSO start page is an interstitial because `form-action` also covers redirects after a form submission.

## Logging filters

- Filtered parameters (`config/initializers/filter_parameter_logging.rb`): `passw`, `email`, `api_key`, `q`, `secret`, `token`, `_key`, `crypt`, `salt`, `certificate`, `saml`, `otp`, `ssn`, `cvv`, `cvc`.
- `lib/sensitive_path.rb` hides tokens in `/invitations/` and `/passwords/` paths and applies the same filter to query strings in the JSON log lines.
- Lograge writes `q_length`, never `q` ([ADR 0028](../adr/0028-search-log-retention-and-no-raw-queries-in-request-logs.md)). Stored `Search` rows hold raw queries and are pruned after `SEARCH_LOG_RETENTION_DAYS`; processed Stripe events (customer data) after `STRIPE_EVENT_RETENTION_DAYS`.
- Failed sign-ins log the typed email in the audit log, never the password.

## Webhook verification

`StripeWebhooksController` reads the raw body, refuses over 1 MB, verifies `Stripe-Signature` with `STRIPE_WEBHOOK_SECRET` and a 300 second tolerance, stores the event under a unique id and processes it later; events are applied idempotently, with ordering protection by watermarks ([billing.md](billing.md#webhooks-and-ordering)). Redirects to Stripe are limited to two hosts outside development and test.

## Audit trigger

`audit_events` is append-only inside PostgreSQL: a trigger refuses every `DELETE` and every `UPDATE` except the foreign keys nulling `organization_id` or `actor_id`; `AuditEvent#readonly?` says the same in Ruby. No code path, console command or migration helper bypasses it; the one maintenance exception (load-test seeding) toggles the trigger inside a single transaction in a task that refuses deployed environments ([ADR 0039](../adr/0039-performance-methodology-benchmarks-profiles-and-constant-arrival-rate-load.md)). Audit events record actor, IP, user agent and metadata; sign-in failures, SSO refusals and SCIM actions are included.

## Other protections

- **SSRF**: the SAML metadata fetch is https-only outside development and test, resolves and checks the address (no loopback, private, link-local or reserved ranges), pins the connection, forbids redirects and proxies and caps size and time ([sso-and-scim.md](sso-and-scim.md#metadata-fetch-and-the-ssrf-guard)).
- **Input**: `params.expect` strong parameters; strict `Serp::Query` validation (control characters, integer ranges, booleans); NUL bytes stripped before logging.
- **Dependencies**: `bundler-audit` and Brakeman in `make lint` and CI; `ruby-saml` kept current. Gitleaks scans history in CI.
- **Containers**: the production image runs as a non-root user (uid 1000) with development and test gems excluded.
- **Mass assignment of roles**: invitations offer only `member` and `admin`; SSO and SCIM never grant `owner`.

## Secrets handling

For humans:

- Configuration comes only from environment variables ([ADR 0014](../adr/0014-configuration-through-environment-variables.md)); Rails credentials and `config/master.key` are not used.
- Non-secret per-environment values are committed in `envs/<env>.env` ([ADR 0003](../adr/0003-committed-non-secret-configuration.md)). Fake keys for local and test are committed in `envs/mock.env` ([ADR 0016](../adr/0016-mocked-keys-in-committed-mock-env.md)); the Makefile never loads it for staging or production, and `make check-env` proves it.
- Real local secrets go in `envs/secrets/<env>.env`, git-ignored ([ADR 0004](../adr/0004-local-secrets-inside-the-repository.md)), and override the mocks. Staging and production secrets come from the platform secret store at deploy time, with no secret files on disk ([ADR 0006](../adr/0006-deployed-secrets-from-the-platform.md)). Test and CI run without secrets ([ADR 0005](../adr/0005-test-and-ci-run-without-secrets.md)).
- `.gitleaks.toml` extends the default rules with one reviewed exception: the throwaway mock IdP key in `envs/mock.env` ([ADR 0038](../adr/0038-mock-saml-idp-container-for-local-sso.md)).

For AI coding assistants working in the repository ([ADR 0007](../adr/0007-agents-do-not-read-secrets.md) to [ADR 0011](../adr/0011-claude-code-enforces-the-secrets-rules.md)): they never read, print or edit `envs/secrets/`, `.env*` or private keys; they may read the committed `envs/<env>.env` files and edit them only with the developer's explicit permission; the `*.example` templates list required keys and may be maintained. In Claude Code this is enforced by deny rules in `.claude/settings.json` and a `PreToolUse` hook that blocks secret paths ([ADR 0011](../adr/0011-claude-code-enforces-the-secrets-rules.md)).

## Known gaps

- **No email verification yet**: accounts can be opened for addresses the person does not own. Mitigated for SSO domains by verification, enforcement and account securing on first link ([ADR 0036](../adr/0036-sso-email-domains-are-verified-and-assertions-are-bound-to-the-domain.md)).
- **Sessions are not organization-scoped**: one session covers every organization of the user; the current organization is a session value. SCIM deactivation in one organization signs the user out of all.
- **Production mail delivery is not configured**: `config/environments/production.rb` sets no delivery method, so password reset mail would not be delivered until one is chosen ([operations.md](operations.md#before-a-real-deployment)).
- **Redis is a single instance for cache and counters**: one `REDIS_URL` serves the cache, rate limits, billing counters, SSO state, Action Cable and Sidekiq. It needs persistence and a no-eviction policy; a cache-style eviction policy would drop billing data. Splitting the cache onto its own instance needs a configuration and code change.
- API keys may be sent as a query parameter, which leaks into URLs and proxy logs; the header is preferred ([api.md](../api.md#authentication)).
- Domain verification for SSO is a manual staff step, not a DNS check.
- API keys of a deactivated user stay valid because keys belong to the organization ([ADR 0037](../adr/0037-scim-2-with-a-per-organization-token-and-immediate-deactivation.md)).
- No two-factor authentication, no per-key scopes beyond `search` and the internal `playground`, no WAF (left out of the Terraform layout, [ADR 0041](../adr/0041-terraform-for-aws-ecs-fargate-validated-only.md)).

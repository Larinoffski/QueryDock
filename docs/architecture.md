# Architecture

QueryDock is a Rails 8.1 monolith (Ruby 3.4) with one web process type (Puma) and one background process type (Sidekiq). PostgreSQL holds all durable data; Redis holds counters, the shared SERP cache, rate-limit state, Sidekiq queues and Action Cable pub/sub. Customers call a JSON search API with API keys; people use a Hotwire UI (Turbo, Stimulus, Tailwind) with session cookies. Billing goes through Stripe (stripe-mock locally), enterprise sign-in through SAML 2.0 and SCIM 2.0. The decisions behind each part are in [adr/](adr/); start with [ADR 0012](adr/0012-rails-8-1-on-ruby-3-4-monolith.md) and [ADR 0013](adr/0013-sidekiq-and-redis-instead-of-solid-stack.md).

Contents: [Containers](#1-containers) | [Search request](#2-search-api-request) | [Billing](#3-upgrade-webhook-and-usage-reporting) | [SSO and SCIM](#4-saml-login-and-scim) | [Data model](#5-data-model) | [Deployment](#6-deployment-on-aws)

## 1. Containers

```mermaid
flowchart LR
    Browser["Browser (Hotwire UI)"]
    Client["API client (curl, SDK)"]
    IdP["SAML IdP (mock-saml locally)"]
    Stripe["Stripe (stripe-mock locally)"]

    subgraph Stack["Compose stack or ECS services"]
        App["app: Puma + Rails"]
        Worker["worker: Sidekiq + cron"]
        Cable["Action Cable (in the app process)"]
        PG[("PostgreSQL")]
        Redis[("Redis")]
    end

    Browser -->|"HTML, Turbo"| App
    Browser <-->|"WebSocket, Turbo Streams"| Cable
    Client -->|"GET /api/v1/search"| App
    Browser -->|"SAML redirect and POST"| IdP
    IdP -->|"POST ACS, SCIM"| App
    App --> PG
    App -->|"cache, counters, limits"| Redis
    App -->|"Checkout, Portal, API calls"| Stripe
    Stripe -->|"webhooks"| App
    App -->|"enqueue"| Redis
    Redis -->|"jobs"| Worker
    Worker --> PG
    Worker -->|"meter events"| Stripe
    Worker -->|"broadcast"| Redis
    Redis -->|"pub/sub"| Cable
```

Notes:

- `app` and `worker` run the same image. The worker runs the jobs in `app/jobs/` and the sidekiq-cron schedule in `config/schedule.yml` (usage reporting every 5 minutes, daily pruning of searches, sessions and Stripe events).
- Action Cable runs inside the Puma process on Redis; the dashboard channel is `app/channels/organization_stream_channel.rb` ([ADR 0033](adr/0033-live-dashboard-through-turbo-streams-with-organization-scoped-signed-streams.md)).
- Locally, `stripe-mock` and `mock-saml` stand in for the external services ([ADR 0017](adr/0017-stripe-mock-as-the-stripe-stub.md), [ADR 0038](adr/0038-mock-saml-idp-container-for-local-sso.md)). Compose overlays per environment: [ADR 0002](adr/0002-compose-overlay-per-environment.md).

Key invariants:

- **Tenancy.** Every tenant row carries `organization_id` and is reached through `Current.organization`, set from the session (UI) or the API key (API) ([ADR 0020](adr/0020-organizations-as-tenants-with-row-level-organization-id.md)). Roles (owner, admin, member) live on `memberships` ([ADR 0022](adr/0022-roles-in-membership-without-a-policy-gem.md)).
- **Configuration** comes from environment variables only ([ADR 0014](adr/0014-configuration-through-environment-variables.md)); there are no Rails credentials.

## 2. Search API request

```mermaid
sequenceDiagram
    autonumber
    participant C as API client
    participant A as Api::V1::SearchController
    participant R as Redis
    participant S as Serp (generator and parser)
    participant P as PostgreSQL
    participant J as Sidekiq
    participant U as Dashboard (Turbo Stream)

    C->>A: GET /api/v1/search with Bearer key
    A->>R: IP rate limit (fail open)
    A->>P: authenticate key by SHA-256 digest
    A->>A: scope check (search)
    A->>R: key limit, then organization limit
    A->>A: validate parameters
    A->>R: reserve quota (Lua, atomic, plan limit)
    A->>R: read shared cache
    alt cache miss
        A->>S: generate page and parse with Nokogiri
        A->>R: write cache (1 hour)
    end
    A->>R: bill (billable counter, only after a served 200)
    A-->>C: 200 JSON
    A->>P: insert Search row (never fails the request)
    A->>J: enqueue throttled DashboardRefreshJob
    J->>U: broadcast re-rendered live block
```

Order of checks: IP limit, key (401), scope (403), key and organization limits (429 `rate_limited`), parameters (400), quota (429 `quota_exceeded`). Code: `app/controllers/api/`, `app/models/serp/execution.rb`, `app/models/serp.rb`, `app/models/usage.rb`.

Key invariants:

- **Fail-open vs fail-closed limits.** If Redis is unreachable, the API and the Stripe webhook limits let requests through; sign-in, sign-up and password-reset limits refuse ([ADR 0027](adr/0027-json-errors-with-a-stable-code-and-a-translated-message.md), `app/models/rate_limit_store.rb`).
- **Two counters.** The quota counter (reserve, release on failure) enforces plan limits; a separate `billable:` counter grows only after a served response and is what Stripe is billed from ([ADR 0025](adr/0025-usage-metering-in-redis-per-organization-per-month.md), [ADR 0031](adr/0031-usage-reported-to-stripe-billing-meters.md)).
- **Shared cache.** A results page is public data, so the cache is shared across tenants while usage is counted per request ([ADR 0026](adr/0026-serp-cache-shared-across-tenants-usage-counted-per-request.md)).
- **Keys** are stored as SHA-256 digests plus a visible prefix ([ADR 0023](adr/0023-api-keys-stored-as-sha-256-digests-with-a-visible-prefix.md)). Result pages are generated locally ([ADR 0024](adr/0024-serp-pages-generated-locally-and-parsed.md)). The search log is pruned and request logs never hold `q` ([ADR 0028](adr/0028-search-log-retention-and-no-raw-queries-in-request-logs.md)).
- The playground calls the same `Serp::Execution` in process and is billed like the API ([ADR 0034](adr/0034-playground-calls-the-search-pipeline-in-process-and-is-billed-like-the-api.md)).

## 3. Upgrade, webhook and usage reporting

```mermaid
sequenceDiagram
    autonumber
    participant O as Owner (browser)
    participant A as Rails app
    participant St as Stripe
    participant P as PostgreSQL
    participant J as Sidekiq
    participant R as Redis

    O->>A: POST /billing/checkout
    A->>St: create customer (idempotency key) and Checkout Session
    A-->>O: 303 to Stripe Checkout
    O->>St: pay
    St->>A: POST /stripe/webhooks (signed)
    A->>A: verify signature, size and IP limit
    A->>P: insert StripeEvent (unique event id)
    A->>J: enqueue ProcessStripeEventJob
    A-->>St: 200 (duplicates acknowledged, not reprocessed)
    J->>P: lock organization row, apply plan and status, audit billing.*

    loop every 5 minutes (sidekiq-cron)
        J->>R: read billable counter
        J->>P: commit pending_total in usage_reports
        J->>St: Billing Meter Event (identifier org-id-period-total)
        St-->>J: accepted
        J->>P: confirm, set reported_quantity
    end
```

The plan changes only when the webhook is processed, never on the redirect back from Checkout. If the meter call fails, the next run resends the same identifier and value, so Stripe deduplicates it. Code: `app/controllers/billing/`, `app/controllers/stripe_webhooks_controller.rb`, `app/jobs/process_stripe_event_job.rb`, `app/jobs/report_usage_job.rb`, `app/models/organization/billable.rb`. Integration guide: [stripe.md](stripe.md).

Key invariants:

- **Idempotency.** Customer creation uses `org-<id>-customer`, Checkout a per-minute key, webhooks the Stripe event id (`stripe_events.stripe_event_id` is unique), meter events the identifier `org-<id>-<period>-<total>` ([ADR 0029](adr/0029-hosted-stripe-checkout-and-customer-portal.md), [ADR 0030](adr/0030-stripe-webhooks-stored-and-processed-idempotently.md), [ADR 0031](adr/0031-usage-reported-to-stripe-billing-meters.md)).
- Stale events are ignored through separate subscription and invoice sync timestamps on `organizations`.
- Locally nothing sends webhooks; `make stripe-event` signs and posts them ([ADR 0032](adr/0032-stripe-mock-and-a-signed-event-simulator-for-local-billing.md)).

## 4. SAML login and SCIM

```mermaid
sequenceDiagram
    autonumber
    participant B as Browser
    participant A as Rails app
    participant R as Redis
    participant I as IdP
    participant D as IdP admin (SCIM client)

    B->>A: POST /sso with work email
    A->>A: find SsoConnection by verified email domain
    A->>R: store AuthnRequest id, RelayState and nonce
    A-->>B: signed sso_flow cookie holding the nonce
    A-->>B: redirect to IdP SSO URL
    B->>I: AuthnRequest, user signs in
    I-->>B: auto-submitting form with SAMLResponse
    B->>A: POST /sso/slug/acs (with sso_flow cookie)
    A->>R: match RelayState, nonce and InResponseTo, reject replays
    A->>A: validate signature, issuer, audience, destination, time
    A->>A: assertion email must be in the verified domain
    A->>A: find or JIT-provision member, start session
    A-->>B: redirect to dashboard

    D->>A: SCIM /scim/v2/Users with Bearer token
    A->>A: token digest identifies the organization
    A->>A: create, patch or deactivate membership
    A->>A: deactivation ends sessions and live streams, audit actor SCIM
```

Code: `app/controllers/sso/`, `app/controllers/scim/v2/`, `app/models/sso_connection/` (`saml.rb`, `idp_metadata.rb`, `provisioning.rb`, `scim.rb`). Domains become usable only after platform staff verify them (`/admin/sso-connections` or `bin/rails sso:verify_domain ORG=<slug>`, [ADR 0036](adr/0036-sso-email-domains-are-verified-and-assertions-are-bound-to-the-domain.md)).

Key invariants:

- **Domain binding.** The email asserted by the IdP must belong to the organization's verified domain; changing the domain or metadata URL drops verification and "require SSO".
- **Flow cookie.** The `sso_flow` cookie nonce must match the Redis record of the request, which closes login CSRF; `InResponseTo` and replay state live in Redis because the IdP's cross-site POST does not carry a `Lax` session cookie ([ADR 0035](adr/0035-saml-2-service-provider-with-ruby-saml-and-a-connection-per-organization.md)).
- **SCIM** uses a per-organization hashed token and deactivates immediately; the last owner cannot be removed ([ADR 0037](adr/0037-scim-2-with-a-per-organization-token-and-immediate-deactivation.md)).
- With "Require single sign-on" on, password sign-in is refused for the domain except for organization owners (break-glass).
- Sign-in, sign-up and SSO start limits fail closed.

## 5. Data model

```mermaid
erDiagram
    users ||--o{ memberships : has
    organizations ||--o{ memberships : has
    organizations ||--o{ invitations : issues
    users ||--o{ sessions : has
    organizations ||--o{ api_keys : owns
    organizations ||--o{ searches : logs
    api_keys ||--o{ searches : used_by
    organizations ||--o{ audit_events : records
    users ||--o{ audit_events : acts
    organizations ||--o{ stripe_events : receives
    organizations ||--o{ usage_reports : reports
    organizations ||--o| sso_connections : configures

    users {
        bigint id PK
        string email_address UK
        string password_digest
        string locale
        boolean admin
    }
    organizations {
        bigint id PK
        string slug UK
        string plan
        string stripe_customer_id
        string subscription_status
        datetime current_period_end
    }
    memberships {
        bigint user_id FK
        bigint organization_id FK
        string role
        datetime deactivated_at
        datetime sso_linked_at
    }
    invitations {
        bigint organization_id FK
        string email
        string role
        datetime accepted_at
    }
    sessions {
        bigint user_id FK
        string ip_address
        string user_agent
    }
    api_keys {
        bigint organization_id FK
        string prefix
        string token_digest
        string_array scopes
        datetime revoked_at
    }
    searches {
        bigint organization_id FK
        bigint api_key_id FK
        string engine
        string q
        jsonb params
        int http_status
        boolean cached
    }
    audit_events {
        bigint organization_id FK
        bigint actor_id FK
        string action
        jsonb metadata
        datetime created_at
    }
    stripe_events {
        string stripe_event_id UK
        string event_type
        jsonb payload
        datetime processed_at
    }
    usage_reports {
        bigint organization_id FK
        string period
        bigint reported_quantity
        bigint pending_total
    }
    sso_connections {
        bigint organization_id FK
        string email_domain
        datetime verified_at
        boolean enforce_sso
        boolean jit_enabled
        string scim_token_digest
    }
```

Source of truth: `db/structure.sql` (SQL format, because it contains a trigger) and `app/models/`. Only the main columns are shown.

Key invariants:

- **Append-only audit log.** A database trigger rejects `UPDATE` and `DELETE` on `audit_events` (apart from nulling the foreign keys when an organization or user is deleted), so events survive their subjects. Audit rows are written in the same transaction as the action.
- **Secrets are never stored in plaintext:** API keys and SCIM tokens as digests plus a prefix, passwords with `has_secure_password`.
- **Retention.** `searches` rows are pruned after `SEARCH_LOG_RETENTION_DAYS` (30), processed `stripe_events` after `STRIPE_EVENT_RETENTION_DAYS` (90).
- Audit-log pagination avoids `COUNT(*)` ([ADR 0040](adr/0040-audit-log-pagination-without-a-total-count.md)). Rails built-in authentication replaces Devise ([ADR 0021](adr/0021-rails-built-in-authentication-instead-of-devise.md)).

## 6. Deployment on AWS

```mermaid
flowchart TB
    Internet["Internet"] --> ALB["Application Load Balancer (HTTPS, health check /up)"]

    subgraph VPC["VPC, two availability zones"]
        subgraph Public["Public subnets"]
            ALB
            NAT["NAT gateway"]
        end
        subgraph Private["Private subnets"]
            Web["ECS Fargate service: web (Puma)"]
            Worker["ECS Fargate service: worker (Sidekiq)"]
            Migrate["one-off task: migrate"]
            RDS[("RDS PostgreSQL 18")]
            Cache[("ElastiCache Valkey")]
        end
    end

    ALB --> Web
    Web --> RDS
    Web --> Cache
    Worker --> RDS
    Worker --> Cache
    Migrate --> RDS
    Web --> S3[("S3 bucket for app files")]
    Worker --> S3
    SM["Secrets Manager"] -.->|"ECS secrets"| Web
    SM -.->|"ECS secrets"| Worker
    SM -.->|"RDS master password"| RDS
    ECR["ECR repository"] -.->|"image"| Web
    ECR -.->|"image"| Worker
    Web --> NAT
    Worker --> NAT
    NAT --> Ext["Stripe, IdPs"]
```

Defined in `infra/terraform` (modules `network`, `data`, `app`); see [infra/terraform/README.md](../infra/terraform/README.md) and [ADR 0041](adr/0041-terraform-for-aws-ecs-fargate-validated-only.md). It is validated only (`make terraform-validate`), never planned or applied.

Key invariants:

- Database and cache are private, encrypted, and reachable only from the app security group; the S3 bucket blocks public access.
- Secrets reach containers as ECS `secrets` from Secrets Manager; no secret value is in code or Terraform state. Non-secret configuration comes from `envs/production.env` ([ADR 0006](adr/0006-deployed-secrets-from-the-platform.md)).
- Redis must persist in production (usage counters), see [ADR 0031](adr/0031-usage-reported-to-stripe-billing-meters.md). Migrations run as a separate `migrate` task before the services serve traffic.

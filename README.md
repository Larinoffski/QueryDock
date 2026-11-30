# QueryDock

A multi-tenant search results (SERP) API built as a Rails 8.1 monolith: organizations sign up, create API keys, call a metered search endpoint and watch usage, billing and audit trails in a live Hotwire dashboard. Enterprise organizations sign in through SAML and provision users through SCIM. No real search engine is called: result pages are generated locally and parsed with Nokogiri. Everything runs in Docker through `make`, with fake keys and no secrets.

## Features

**Search API**
- `GET /api/v1/search` for Google-like and Bing-like pages, with country, language, pagination and JSON errors translated to EN/ES ([docs/api.md](docs/api.md), [OpenAPI 3.1](docs/openapi.yaml))
- API keys stored as SHA-256 digests, per-key, per-organization and per-IP rate limits, monthly quota reserved atomically in Redis (Lua), shared cache

**Billing**
- Free and Pro plans through Stripe Checkout and Customer Portal, idempotent webhooks, usage-based billing with Stripe Billing Meters ([docs/stripe.md](docs/stripe.md))
- Local billing without Stripe: stripe-mock plus a signed-event simulator (`make stripe-event`)

**Dashboard**
- Live dashboard over Turbo Streams (quota, 14-day chart, latest requests), API key management, playground billed like the API, audit log
- Organizations, roles (owner, admin, member), invitations, English and Spanish UI

**Enterprise**
- SAML 2.0 SP-initiated sign-in per organization with verified email domains, just-in-time provisioning and "require SSO"
- SCIM 2.0 user provisioning with immediate deactivation; append-only audit log enforced by a database trigger

**Quality, performance, infrastructure**
- RuboCop, ERB lint, i18n-tasks, Brakeman, bundler-audit, database_consistency, 96.5% line coverage
- Benchmarks, stackprof and memory profiles, k6 load runs with measured fixes ([docs/performance.md](docs/performance.md))
- Terraform layout for AWS ECS Fargate, RDS and ElastiCache, validated in CI ([infra/terraform](infra/terraform/README.md))

**Stack:** Ruby 3.4, Rails 8.1, PostgreSQL 18, Redis 8, Sidekiq 8, Stripe (stripe-mock locally), Hotwire (Turbo 2, Stimulus), Tailwind CSS 4, ruby-saml, Puma 8, Docker Compose. Exact versions: `Gemfile.lock`.

## Quick start

Prerequisites: Docker with Compose v2 and `make`. Nothing else is installed on the host.

```sh
make build     # build the image (once)
make up        # start app, css watcher, worker, postgres, redis, stripe-mock, mock SAML IdP
make seed      # demo data; prints the demo API keys and a SCIM token once
```

Open http://localhost:3100 and sign in at `/session/new` with `demo@example.com` / `Demo-Passw0rd`. Then try the API:

```sh
curl -H "Authorization: Bearer sk_..." "http://localhost:3100/api/v1/search?engine=google&q=coffee+beans"
```

Other demo accounts and a feature-by-feature tour: [docs/walkthrough.md](docs/walkthrough.md).

## Everything runs through `make`

| Target | What it does |
|---|---|
| `make build` / `make up` / `make down` | Build the image, start and stop the stack |
| `make seed` | Load demo data |
| `make test` | Unit, integration and system tests (test stack, `querydock_test`) |
| `make lint` | RuboCop, ERB lint, i18n, Brakeman, bundler-audit, database_consistency |
| `make api-key ORG=demo-org` | Create an API key |
| `make stripe-event TYPE=... ORG=...` | Send a signed Stripe event to the local app |
| `make seed-volume` / `bench` / `profile` / `load` | Performance tooling, results in `tmp/perf/` |
| `make terraform-validate` | Validate the AWS Terraform layout |

Every target, parameter and caveat: [docs/make.md](docs/make.md). `make help` lists them too.

## Documentation

| Document | Contents |
|---|---|
| [docs/walkthrough.md](docs/walkthrough.md) | Hands-on tour of every feature, with a technology and feature map |
| [docs/stack.md](docs/stack.md) | One section per technology: where it is used, why it was chosen, how to see it working |
| [docs/features/](docs/features/) | Feature guides: accounts, search API, billing, dashboard, SSO and SCIM, security, operations |
| [docs/architecture.md](docs/architecture.md) | Mermaid diagrams: containers, request flows, data model, AWS deployment |
| [docs/api.md](docs/api.md) and [docs/openapi.yaml](docs/openapi.yaml) | Search API reference and OpenAPI description |
| [docs/stripe.md](docs/stripe.md) | Stripe integration, stripe-mock, going live |
| [docs/performance.md](docs/performance.md) | Benchmarks, profiles, load tests and results |
| [docs/deployment.md](docs/deployment.md) | Environments and branches, AWS setup, release, hotfix and rollback steps |
| [docs/make.md](docs/make.md) | Make targets |
| [envs/README.md](envs/README.md) | Environments, variables, secrets, load order |
| [infra/terraform/README.md](infra/terraform/README.md) | AWS infrastructure as code |
| [docs/adr/](docs/adr/) | 41 architecture decision records |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Commit and branch conventions |

The index is in [docs/README.md](docs/README.md).

## Project layout

| Path | Contents |
|---|---|
| `app/` | Rails application: controllers (UI, `api/`, `scim/`, `sso/`), models (`serp/` pipeline, billing, SSO), jobs, channels, views, Stimulus |
| `config/`, `db/`, `lib/` | Configuration and locales (EN/ES), `structure.sql` and migrations, rake tasks |
| `test/` | Minitest unit, integration, system tests and shell checks (`test/scripts`) |
| `perf/` | Benchmark, profile and k6 scripts |
| `docs/` | Documentation and ADRs |
| `envs/` | Committed per-environment configuration (no secrets) |
| `infra/terraform/` | AWS ECS Fargate layout (network, data, app modules) |
| `compose*.yaml`, `Dockerfile` | Services and per-environment overlays; `dev` and `prod` image targets |
| `.github/workflows/` | CI: secret scan, compose validation, lint, tests, Terraform validation |

## Quality

- `make lint` enforces RuboCop (rails-omakase plus performance and minitest cops), ERB lint, i18n-tasks (no missing or unused EN/ES keys), Brakeman, bundler-audit and database_consistency.
- `make test` runs 628 tests and 18 system tests (headless Chromium) at 96.5% line coverage, with a 90% minimum enforced by SimpleCov. Responses are validated against the OpenAPI schema; tenant isolation has its own test.
- CI runs the same checks without secrets (`ENV=test`), secret scanning (gitleaks), compose validation for every environment and a Terraform validation.

Decisions and trade-offs are recorded in [docs/adr/](docs/adr/).

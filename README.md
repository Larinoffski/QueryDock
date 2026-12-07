# QueryDock

A small SaaS around a search results API. A team signs up, issues API keys and calls `GET /v1/results` to get a search results page as structured JSON; every request counts against the team's plan, paid usage goes to Stripe, and the team watches it all in a dashboard that updates live. Larger customers bring their own identity provider. The search engines are simulated — result pages are generated locally and parsed back — so the interesting parts are everything around them: metering, money, tenancy and access. One Rails 8.1 application, run entirely in Docker through `make`, with fake keys and no secrets.

## What is worth a look

**Usage that is counted once and billed once.** Each request reserves a unit of quota in Redis (Lua, atomic per organization and key) before any work and gives it back if the request fails; only served responses reach a separate billing counter. Usage goes to Stripe Billing Meters in two phases — the intended total is committed before the HTTP call and resent with the same identifier after any failure — so a crash can neither lose nor double a charge. Webhooks are verified, stored once and applied in order even when Stripe delivers them out of order. → [docs/features/billing.md](docs/features/billing.md)

**Teams that cannot see each other.** Every customer record belongs to an organization and is reached only through it; a dedicated test proves a member of one team gets 404 on another's data, including the live dashboard stream. Roles are owner, admin and member, without a policy gem. → [docs/features/accounts-and-organizations.md](docs/features/accounts-and-organizations.md)

**Sign-in for companies.** SAML 2.0 per organization, bound to an email domain that platform staff verified, so one company's identity provider can never sign in another company's people; SCIM 2.0 provisioning with immediate deactivation; an audit log the database itself refuses to alter. → [docs/features/sso-and-scim.md](docs/features/sso-and-scim.md)

**A server-rendered product UI.** Turbo Frames for in-place forms, Turbo Streams over Action Cable for the live usage view, a handful of Stimulus controllers, Tailwind, English and Spanish, a playground that runs the same code path as the API. → [docs/features/dashboard-and-playground.md](docs/features/dashboard-and-playground.md)

**Measured, not guessed.** Flame graphs, memory profiles, `EXPLAIN ANALYZE` on two million rows and k6 load runs against the production image; the fixes that mattered and the one that did not are both written down. → [docs/performance.md](docs/performance.md)

**Built to be checked.** Strict linters and security scanners, 96.5% line coverage, responses validated against the OpenAPI document, a Terraform layout for AWS validated in CI, and 42 decision records explaining the trade-offs. → [docs/stack.md](docs/stack.md)

**Stack:** Ruby 3.4, Rails 8.1, PostgreSQL 18, Redis 8, Sidekiq 8, Hotwire (Turbo, Stimulus), Tailwind CSS 4, Stripe (stripe-mock locally), ruby-saml, Docker Compose, Terraform. Exact versions: `Gemfile.lock`.

## Quick start

Prerequisites: Docker with Compose v2 and `make`. Nothing else is installed on the host.

```sh
make build     # build the image (once)
make up        # start app, css watcher, worker, postgres, redis, stripe-mock, mock SAML IdP
make seed      # demo data; prints the demo API keys and a SCIM token once
```

Open http://localhost:3100 and sign in at `/session/new` with `demo@example.com` / `Demo-Passw0rd`. Then try the API:

```sh
curl -H "Authorization: Bearer sk_..." "http://localhost:3100/v1/results?source=google&query=coffee+beans"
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
| [docs/api.md](docs/api.md) and [docs/openapi.yaml](docs/openapi.yaml) | Search API reference and OpenAPI description, browsable at `/docs` ([docs/api-docs.md](docs/api-docs.md)) |
| [docs/stripe.md](docs/stripe.md) | Stripe integration, stripe-mock, going live |
| [docs/performance.md](docs/performance.md) | Benchmarks, profiles, load tests and results |
| [docs/deployment.md](docs/deployment.md) | Environments and branches, AWS setup, release, hotfix and rollback steps |
| [docs/make.md](docs/make.md) | Make targets |
| [envs/README.md](envs/README.md) | Environments, variables, secrets, load order |
| [infra/terraform/README.md](infra/terraform/README.md) | AWS infrastructure as code |
| [docs/adr/](docs/adr/) | 42 architecture decision records |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Commit and branch conventions |

The index is in [docs/README.md](docs/README.md).

## Project layout

| Path | Contents |
|---|---|
| `app/` | Rails application: controllers (UI, `v1/` JSON API, `scim/`, `sso/`, `admin/`), models (`serp/` pipeline, billing, SSO), jobs, channels, views, Stimulus |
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
- `make test` runs 634 tests and 19 system tests (headless Chromium) at 96.5% line coverage, with a 90% minimum enforced by SimpleCov. Responses are validated against the OpenAPI schema; tenant isolation has its own test.
- CI runs the same checks without secrets (`ENV=test`), secret scanning (gitleaks), compose validation for every environment and a Terraform validation.

Decisions and trade-offs are recorded in [docs/adr/](docs/adr/).

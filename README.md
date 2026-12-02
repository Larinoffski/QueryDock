# QueryDock

A small SERP API: organizations sign up, create API keys, call a paid search endpoint and see usage and billing in a Hotwire dashboard. Enterprise organizations log in through SAML and provision users through SCIM. No real search engine is called: result pages are generated locally and parsed with Nokogiri.

Stack: Ruby 3.4, Rails 8.1, PostgreSQL 18, Redis 8, Sidekiq, Stripe (stripe-mock locally), Hotwire, Tailwind CSS. Everything runs in Docker.

## Getting started

Prerequisites: Docker with Compose v2, `make`. Nothing else is installed on the host.

```sh
make build && make up
```

Open http://localhost:3100. Health check: http://localhost:3100/up. `make logs` follows the logs, `make down` stops the stack.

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
- Development-only tools: `/sidekiq` (Sidekiq Web), `/pghero` (database health), the rack-mini-profiler badge on pages, the Bullet footer.

### Internationalization

English and Spanish through Rails I18n. The locale is chosen per request: `?locale=es`, then the signed-in user's saved preference, then the `Accept-Language` header, then English. Every user-facing string uses `t()`; keys live in `config/locales/en.yml` and `config/locales/es.yml` (split later as `config/locales/<area>.<locale>.yml`). `make lint` fails on missing or unused keys.

To add a locale (for example `fr`): add `config/locales/fr.yml` (and per-area files), add `:fr` to `config.i18n.available_locales` in `config/application.rb` and to `locales` in `config/i18n-tasks.yml`, run `make lint`.

JSON API errors carry a stable machine `code` in English (never translated) and a human `message` translated according to `Accept-Language`.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

TBD

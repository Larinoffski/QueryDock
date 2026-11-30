# envs/

Per-environment configuration. Files here are committed and contain no secrets.

| File | Purpose |
|---|---|
| `secrets.env.example` | Template for a secrets file in `secrets/` |
| `secrets/` | Local secrets, ignored by git (only `.gitkeep` is tracked) |
| `mock.env` | Fake keys (`mock`, `sk_test_mock`, `whsec_mock`) for `local`, `test` and the perf-only `load`, see ADR 0016 |
| `load.env` | Performance runs only (`make load`, ADR 0039); placeholders, never deployed |
| `local.env` | Local development (Rails `development`) |
| `test.env` | Test run (database `querydock_test`) |
| `staging.env`, `production.env` | Deployed environments (Rails `production`), non-secret keys only |

There is no `ci` environment: CI runs `ENV=test` (ADR 0015).

## Variables

The app reads only these (ADR 0014); all are required.

| Variable | Where it comes from |
|---|---|
| `DEPLOY_ENV`, `RAILS_ENV`, `APP_HOSTS`, `DB_PORT`, `DB_NAME`, `STRIPE_API_BASE`, `API_RATE_LIMIT` (requests per key per window), `API_RATE_WINDOW_SECONDS` (per key and per organization window), `API_ORG_RATE_LIMIT` (per organization, all keys), `API_IP_RATE_LIMIT`, `API_IP_RATE_WINDOW_SECONDS` (per client IP, before authentication). `STRIPE_PRICE_PRO_BASE`, `STRIPE_PRICE_PRO_METERED` (Stripe price ids of the pro plan), `STRIPE_METER_EVENT_NAME` (Billing Meter event name), `STRIPE_PAST_DUE_GRACE_DAYS` (days a past due subscription keeps pro limits). Optional: `SEARCH_LOG_RETENTION_DAYS` (default 30), `STRIPE_WEBHOOK_RATE_LIMIT` (webhook requests per IP and minute, default 300), `STRIPE_EVENT_RETENTION_DAYS` (processed webhook events kept, default 90) | `envs/<env>.env` |
| `SSO_ALLOW_INTERNAL_METADATA_HOSTS` (`true` only locally and in tests: lets the app fetch IdP metadata from the compose network, ADR 0035) | `envs/<env>.env` |
| `MOCK_SAML_PRIVATE_KEY`, `MOCK_SAML_PUBLIC_KEY` (throwaway key and certificate of the mock IdP, ADR 0038) | the mock keys file, local and test |
| `DB_HOST`, `REDIS_URL` | `envs/<env>.env` for local and test (compose services); platform for staging and production |
| `SECRET_KEY_BASE`, `DB_USER`, `DB_PASSWORD`, `STRIPE_API_KEY`, `STRIPE_WEBHOOK_SECRET` | `envs/mock.env` for local and test; platform for staging and production |

The Stripe ids in `staging.env` and `production.env` are placeholders (`price_replace_me`): set the real ones before deploying. `APP_HOSTS` in `staging.env` and `production.env` holds placeholder domains: set the real ones before deploying.

`config/credentials.yml.enc` and the Rails master key are not used.

## Load order

Files, later overriding earlier: `envs/<env>.env` → `envs/mock.env` (local, test and load only) → `$(SECRETS_DIR)/<env>.env` (if present). The Makefile passes them as `--env-file` to compose, and `compose.yaml` hands them to the containers through `environment:` with `${VAR:?}`: a missing variable fails `make config`.

**Precedence rule: a key defined in any of these files always wins over a shell variable of the same name.** The Makefile unsets exactly those keys in the environment of every compose call (Compose would otherwise let the shell win). The shell, CI or the orchestrator only fill keys that no file defines, such as the staging and production secrets.

The keys are extracted from lines of the form `KEY=value` at the start of a line (`KEY` is letters, digits and underscores, not starting with a digit). Comments, blank lines and `export KEY=value` are not keys: write `KEY=value`. `make check-env` (run once by the `compose` job) proves the rule.

## Secrets

- `local`, `test`: no secrets needed. A real value in `$(SECRETS_DIR)/local.env` overrides the mock. `SECRETS_DIR` defaults to `envs/secrets`.
- `staging`, `production`: injected at deploy time from the platform secret store. No secret files on disk. `make config ENV=staging` (or `production`) therefore fails unless the secret variables are exported. The `compose` job in `.github/workflows/ci.yml` exports dummy values for that validation only; nothing is deployed.

## Local setup

Nothing to do: `make build && make up`. To override a mock value, copy `secrets.env.example` to `envs/secrets/local.env` and set the keys.

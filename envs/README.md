# envs/

Per-environment configuration. Files here are committed and contain no secrets.

| File | Purpose |
|---|---|
| `secrets.env.example` | Template for a secrets file in `secrets/` |
| `secrets/` | Local secrets, ignored by git (only `.gitkeep` is tracked) |
| `mock.env` | Fake keys (`mock`, `sk_test_mock`, `whsec_mock`) for `local` and `test`, see ADR 0016 |
| `local.env` | Local development (Rails `development`) |
| `test.env` | Test run (database `querydock_test`) |
| `staging.env`, `production.env` | Deployed environments (Rails `production`), non-secret keys only |

There is no `ci` environment: CI runs `ENV=test` (ADR 0015).

## Variables

The app reads only these (ADR 0014); all are required.

| Variable | Where it comes from |
|---|---|
| `DEPLOY_ENV`, `RAILS_ENV`, `APP_HOSTS`, `DB_PORT`, `DB_NAME`, `STRIPE_API_BASE` | `envs/<env>.env` |
| `DB_HOST`, `REDIS_URL` | `envs/<env>.env` for local and test (compose services); platform for staging and production |
| `SECRET_KEY_BASE`, `DB_USER`, `DB_PASSWORD`, `STRIPE_API_KEY`, `STRIPE_WEBHOOK_SECRET` | `envs/mock.env` for local and test; platform for staging and production |

`APP_HOSTS` in `staging.env` and `production.env` holds placeholder domains: set the real ones before deploying.

`config/credentials.yml.enc` and the Rails master key are not used.

## Load order

`envs/<env>.env` → `envs/mock.env` (local and test only) → `$(SECRETS_DIR)/<env>.env` (if present) → environment variables of CI or the orchestrator (only for keys no file defines). A later source overrides an earlier one. For a key defined in any of the files, the file value always wins over a variable exported in your shell: the Makefile unsets exactly those keys in the environment of every compose call (Compose would otherwise let the shell win). The shell and CI only fill keys no file defines, such as the staging and production secrets. `make check-env` (run by the `compose` job) proves both. The Makefile passes these as `--env-file` to compose, and `compose.yaml` hands them to the containers through `environment:` with `${VAR:?}`: a missing variable fails `make config`.

## Secrets

- `local`, `test`: no secrets needed. A real value in `$(SECRETS_DIR)/local.env` overrides the mock. `SECRETS_DIR` defaults to `envs/secrets`.
- `staging`, `production`: injected at deploy time from the platform secret store. No secret files on disk. `make config ENV=staging` (or `production`) therefore fails unless the secret variables are exported. The `compose` job in `.github/workflows/ci.yml` exports dummy values for that validation only; nothing is deployed.

## Local setup

Nothing to do: `make build && make up`. To override a mock value, copy `secrets.env.example` to `envs/secrets/local.env` and set the keys.

# envs/

Per-environment configuration. Files here are committed and contain no secrets.

| File | Purpose |
|---|---|
| `secrets.env.example` | Template for a secrets file in `secrets/` |
| `secrets/` | Local secrets, ignored by git (only `.gitkeep` is tracked) |
| `local.env` | Local development |
| `test.env` | Test run |
| `ci.env` | GitHub Actions; same as `test` for now, diverges for CI-only services and caching |
| `staging.env`, `production.env` | Deployed environments |

## Secrets

- `local`: `$(SECRETS_DIR)/local.env`, inside the repo but ignored by git. `SECRETS_DIR` defaults to `envs/secrets`. Start from `secrets.env.example`.
- `test`, `ci`: no secrets; external services are stubbed. CI secrets, if needed, come from GitHub Secrets.
- `staging`, `production`: injected at deploy time from the platform secret store. No secret files on disk.

## Load order

`envs/<env>.env` → `$(SECRETS_DIR)/<env>.env` (if present) → environment variables of CI or the orchestrator. A later source overrides an earlier one.

TODO: wire files into containers via `env_file` in the compose overlays.

## Local setup

1. Copy the secrets template:
   ```sh
   cp envs/secrets.env.example envs/secrets/local.env
   ```
2. Fill in the keys listed in the template, if any. The stack has no secret keys yet.

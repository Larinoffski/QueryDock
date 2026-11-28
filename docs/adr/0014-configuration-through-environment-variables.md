# 0014. Configuration through environment variables, not Rails credentials

## Status

Accepted

## Date

2026-11-27

## Context

Rails encrypts secrets into `config/credentials.yml.enc` and a master key file. The project already keeps non-secret configuration in committed `envs/<env>.env` files and secrets outside the repository (ADR 0003, 0004, 0006).

## Decision

The app reads every setting from environment variables: `APP_HOSTS` (allowed hosts, comma-separated; the first is the mailer host), `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`, `REDIS_URL`, `STRIPE_API_KEY`, `STRIPE_API_BASE`, `STRIPE_WEBHOOK_SECRET`, `SECRET_KEY_BASE`. `config/credentials.yml.enc` and the master key are not used and not committed. Compose passes the variables through `environment:` with `${VAR:?}`, so a missing one fails `make config`.

## Alternatives considered

- Rails credentials: a second secret mechanism and a key to distribute; does not fit platform-injected secrets.

## Consequences

One mechanism for all environments. A missing variable fails at boot (`ENV.fetch`) instead of falling back silently.

# 0016. Mocked keys in a committed envs/mock.env

## Status

Accepted

## Date

2026-11-27

## Context

The app needs a database password, a Stripe key and webhook secret and a `SECRET_KEY_BASE` to boot, also in `local` and `test`, where nothing real exists. Without values, `make up` and `make test` would need a secrets file first (ADR 0005 wants test to run without secrets).

## Decision

`envs/mock.env` is committed and holds obviously fake values (`mock`, `sk_test_mock`, `whsec_mock`). The Makefile loads it for `local` and `test` only, after `envs/<env>.env` and before `envs/secrets/<env>.env`, so a real local value overrides a mock. `staging` and `production` never load it and must receive every secret from the platform.

## Alternatives considered

- Defaults inside the Rails code: hides required configuration and could leak into production.
- Secrets file required for local: the stack would not start after a fresh clone.

## Consequences

`make up` and `make test` work after a clone. Gitleaks must not flag the mock values; they are not real credentials.

# 0015. CI runs the test environment

## Status

Accepted

## Date

2026-11-27

## Context

The skeleton had a separate `ci` environment (`compose.ci.yaml`, `envs/ci.env`) identical to `test`. It would drift without adding anything.

## Decision

The `ci` environment is removed. `.github/workflows/ci.yml` runs `make lint ENV=test` and `make test ENV=test`, and the `compose` job validates `local`, `test`, `staging` and `production`. This supersedes the CI part of ADR 0005.

## Alternatives considered

- Keep `ci` as a copy of `test`: two files to keep equal.

## Consequences

CI and developers run the same stack. Anything CI needs beyond `test` has to be justified before a new environment is introduced.

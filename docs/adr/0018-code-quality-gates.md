# 0018. Code quality gates

## Status

Accepted

## Date

2026-11-27

## Context

Agents and humans commit quickly; style, N+1 queries, unsafe migrations and missing translations should fail before review, not in it.

## Decision

These gates block a commit (pre-commit hook installed by `make hooks`, plain script in `.githooks/`) and a merge (the `lint` and `test` jobs in `.github/workflows/ci.yml`):

- `make lint`: RuboCop (`rubocop-rails-omakase` plus `rubocop-performance`, `rubocop-minitest`, `rubocop-capybara`), `erb_lint`, `i18n-tasks health`, Brakeman, bundler-audit, `database_consistency`. Zero offenses and warnings.
- `make test`: Minitest with `bullet` (`Bullet.raise = true`, N+1 fails tests), `strong_migrations` (unsafe migrations fail), WebMock (no external HTTP), SimpleCov with a 90% line coverage minimum.

## Alternatives considered

- CI only: slow feedback and broken commits on branches.
- lefthook: a Go binary on the host; a plain script keeps the host free of tools and runs in Docker.

## Consequences

Every change passes the same checks locally and in CI. A deliberate exception is written down (`safety_assured`, a RuboCop disable with a reason).

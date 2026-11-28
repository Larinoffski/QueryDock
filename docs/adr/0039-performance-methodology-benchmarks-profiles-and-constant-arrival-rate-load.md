# 0039. Performance methodology: benchmarks, profiles and constant-arrival-rate load against the prod image

## Status

Accepted

## Date

2026-11-28

## Context

The MVP needs evidence about where time goes in a search and how much traffic one instance carries, not guesses. The data that makes the slow paths visible (the audit log and the dashboard read millions of rows) does not exist in a fresh database, and a load test against the dev image would measure code reloading and development settings rather than the product. All runs happen on one developer laptop with Docker, so absolute numbers say little.

## Decision

Four layers, each a `make` target that writes to `tmp/perf/` (git-ignored); procedure and file reference in `docs/performance.md`.

- Volume: `make seed-volume` fills `audit_events` and `searches` for one dedicated organization (`load-test`) with `generate_series`, one statement per table, spread over 90 days. Re-running clears only that organization's rows. Clearing `audit_events` runs `ALTER TABLE ... DISABLE TRIGGER audit_events_append_only`, the `DELETE` and `ENABLE TRIGGER` in one transaction: the lock is exclusive and the change transactional, so no other session sees the table unprotected and a failure leaves the trigger on. The task refuses `DEPLOY_ENV` values other than local, test and load.
- Micro level: `make bench` (benchmark-ips) for page generation, parsers and `Serp.search` miss versus hit, plus `EXPLAIN (ANALYZE, BUFFERS)` of the audit-log and dashboard queries on the seeded organization. `make profile` takes a `stackprof` CPU profile (wall and cpu clock) and a `memory_profiler` report of cache-miss searches.
- System level: `make load` runs the `prod` image (production mode, Puma workers and threads from `WEB_CONCURRENCY` and `RAILS_MAX_THREADS`, raised rate limits, own PostgreSQL and Redis, Sidekiq worker) on the compose network (`ENV=load`) and drives it with a pinned `grafana/k6` using the `constant-arrival-rate` executor: about 70% cache hits and 30% misses, thresholds on p95, p99 and error rate. `docker stats` is captured before and after.
- Numbers are relative to the developer's laptop: compare before and after a change on the same machine, never against other hardware or a deployment.

## Alternatives considered

- k6 with a closed model (fixed virtual users): the arrival rate then falls when the server slows down (coordinated omission), hiding the latency it should show. Rejected for constant arrival rate.
- Load against the dev image or `rails server` in development: measures reloading and debug settings. Rejected.
- Seeding through ActiveRecord or `insert_all` in Ruby: minutes for millions of rows. Rejected for server-side `generate_series`.
- Clearing with `TRUNCATE` or a migration-added maintenance function: `TRUNCATE` hits every organization; a function is a permanent bypass of the append-only guarantee in every environment. The transactional trigger toggle exists only in a rake task that refuses deployed environments.
- Hosted APM or load services: external accounts and data leaving the machine, out of scope for the MVP.

## Consequences

- Results are reproducible with five commands and comparable run to run on one machine; they do not predict production capacity.
- The seeding task needs table ownership (true for the compose database user); it takes a short exclusive lock on `audit_events`.
- `ENV=load` (`compose.load.yaml`, `envs/load.env` with placeholder values only) is a performance-only local environment, next to the four of ADR 0015 (local, test, staging, production): it is never a deploy target, has no secrets and loads `envs/mock.env` like local and test.
- `benchmark-ips` joins the development and test gems; `stackprof` and `memory_profiler` were already there.

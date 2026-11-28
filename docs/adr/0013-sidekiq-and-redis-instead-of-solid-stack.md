# 0013. Sidekiq and Redis instead of Solid Queue, Solid Cache and Solid Cable

## Status

Accepted

## Date

2026-11-27

## Context

Rails 8 defaults to database-backed Solid Queue, Solid Cache and Solid Cable. The product needs Redis anyway for usage counters and response caching.

## Decision

Active Job runs on Sidekiq (`sidekiq-cron` for schedules), the cache store is `:redis_cache_store`, and Action Cable uses the Redis adapter. All three read `REDIS_URL`. The generator is run with `--skip-solid`. The test environment uses the `:test` Active Job adapter, the null cache store and the test cable adapter.

## Alternatives considered

- Solid Queue, Cache and Cable: no extra service, but a second source of load on PostgreSQL.

## Consequences

Redis is a required service in every environment (`redis:8-alpine` locally). Jobs and cache are lost if Redis loses its data; durable state stays in PostgreSQL.

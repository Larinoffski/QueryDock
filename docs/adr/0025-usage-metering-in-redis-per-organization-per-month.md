# 0025. Usage metering in Redis per organization per month

## Status

Accepted

## Date

2026-11-28

## Context

Every search is metered for quotas and billing. The check runs on each API request, must be atomic under concurrency (a hard cap must not be exceeded by parallel requests), and must stay cheap.

## Decision

`Usage` keeps Redis counters `usage:org:<organization id>:<YYYY-MM>` (UTC month) and `usage:org:<organization id>:key:<api key id>:<YYYY-MM>`, expiring after 45 days so the billing flush can read the previous month. A request reserves quota with `INCR`; if the plan has a hard cap and the new value exceeds the limit, the increment is undone with `DECR` and the API answers 429 `quota_exceeded`. A reservation is released when the search fails after it, so only successful (200) searches count. Plan limits live in `Organization::PLANS` (free: 100, hard cap; pro: 5,000 included, overage allowed and billed). Every key and every job carries the organization id. Each request also leaves a `Search` row in PostgreSQL for history and the dashboard; the counters, not the rows, are the metering source.

## Alternatives considered

- Count `searches` rows per month: durable, but a `COUNT` on each request and no atomic cap without locks.
- A PostgreSQL counter row per organization and month: durable, but a hot row updated on every request.
- Lua script for check and increment: one round trip, but `INCR` then `DECR` is already atomic enough: the counter can briefly exceed the cap, never the number of allowed searches.

## Consequences

Cheap atomic enforcement. Counters are lost if Redis loses data; the `searches` table allows rebuilding them. Billing reads Redis through a flush job.

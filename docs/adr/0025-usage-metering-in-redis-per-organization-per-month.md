# 0025. Usage metering in Redis per organization per month

## Status

Accepted

## Date

2026-11-28

## Context

Every search is metered for quotas and billing. The check runs on each API request, must be atomic under concurrency (a hard cap must not be exceeded by parallel requests), and must stay cheap.

## Decision

`Usage` keeps Redis counters `usage:org:<organization id>:<YYYY-MM>` (UTC month) and `usage:org:<organization id>:key:<api key id>:<YYYY-MM>`, expiring after 45 days so the billing flush can read the previous month. A request reserves quota with one Lua script that checks the hard cap and, if there is room, increments the organization and key counters and sets both expiries; otherwise the API answers 429 `quota_exceeded`. A reservation is released, with the same month as the reserve (one timestamp per request), when the search fails after it, so only successful (200) searches count; the release script only decrements counters that exist, so no counter is ever left without an expiry. Plan limits live in `Organization::PLANS` (free: 250, hard cap; pro: 10,000 included, overage allowed and billed, ADR 0031). Every key and every job carries the organization id. Each request also leaves a `Search` row in PostgreSQL for history and the dashboard; the counters, not the rows, are the metering source.

## Alternatives considered

- Count `searches` rows per month: durable, but a `COUNT` on each request and no atomic cap without locks.
- A PostgreSQL counter row per organization and month: durable, but a hot row updated on every request.
- `INCR` then `DECR` when over the cap: simplest, but the counter is briefly above the cap, so a concurrent request just under it can be refused although the over-cap increment is about to be undone (a transient deny near the cap), and the key counters need separate commands. The Lua script avoids both.

## Consequences

Cheap atomic enforcement. Near the cap a request can still be refused while another in-flight request holds a reservation that is later released (it fails after reserving); that is a transient deny and a retry succeeds. Counters are lost if Redis loses data; the `searches` table allows rebuilding them. Billing reads Redis through `ReportUsageJob` (ADR 0031).

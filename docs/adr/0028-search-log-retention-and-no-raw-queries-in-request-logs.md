# 0028. Search log retention and no raw queries in request logs

## Status

Accepted

## Date

2026-11-28

## Context

Every search is stored as a `Search` row for the dashboard and the playground. A query can contain personal data, and rows grow with traffic. The request logs would otherwise repeat each query.

## Decision

`PruneSearchesJob` deletes `Search` rows older than `SEARCH_LOG_RETENTION_DAYS` (default 30) once a day through sidekiq-cron (`config/schedule.yml`). `engine` and `q` (the `source` and `query` parameters) live in their own columns and are not repeated in the `params` jsonb, which holds only the other parameters. Request logs never contain the query: `query` is a filtered parameter (also in the logged path) and Lograge logs `query_length` instead. The usage counters in Redis are not affected by pruning; they are the metering source (ADR 0025).

## Alternatives considered

- Keep rows forever: unbounded growth and indefinite retention of client input.
- Partitioned table dropped by month: cheaper deletes at high volume, more machinery than the MVP needs; revisit with the load-test data.
- Hash `query` in the logs: allows correlating repeated queries, but a hash of a short query is easy to reverse; the length is enough for diagnosis.

## Consequences

The dashboard history covers at most the retention window. Daily deletes run in batches; at very high volume they should move to partition drops.

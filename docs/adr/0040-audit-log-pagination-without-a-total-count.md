# 0040. Audit log pagination without a total count

## Status

Accepted

## Date

2026-11-28

## Context

The audit log paginated with an exact `COUNT(*)` per request to show page numbers. On an organization with 2 million events that count is a parallel sequential scan of 77 ms, 2,500 times the cost of the page itself (0.03 ms), and it grows with the log (`docs/performance.md`).

## Decision

Use `pagy(:countless, ...)`: it fetches one row more than the page size to know whether a next page exists. The log no longer shows a total or the number of pages, only previous, current and next page links; filters are kept in the links as before. Jumping to an arbitrary page by URL (`?page=N`) still works.

## Alternatives considered

- Keyset pagination on `(created_at, id)`: constant cost even for deep pages, but no page numbers or jump-to-page and a larger change to the filter links. Not needed while deep pages cost 15 ms at offset 50,000.
- Capped count (`LIMIT 10001`): keeps numbered links for small logs but two behaviours to explain and still a count per request.
- Cache the count: stale totals and an invalidation rule for an append-only table; rejected for simplicity.

## Consequences

- The cost of a list request no longer grows with the size of the log.
- Users cannot see how many events or pages exist, nor jump to the last page.
- Deep pages still pay for the offset (14.5 ms at page 2,500); keyset pagination is the next step if that matters.

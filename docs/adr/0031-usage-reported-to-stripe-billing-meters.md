# 0031. Usage reported to Stripe Billing Meters with idempotent identifiers, included volume through price tiers

## Status

Accepted

## Date

2026-11-28

## Context

Pro includes 5,000 searches a month and bills the overage. The authoritative count is the Redis counter (ADR 0025). Stripe must receive usage without losing or double-counting it across retries, crashes and month changes.

## Decision

`ReportUsageJob` runs every 5 minutes (sidekiq-cron, `config/schedule.yml`). For each organization with a Stripe customer whose effective plan is pro it handles the previous month first and then the current one: it reads the month counter, compares it with `usage_reports.reported_quantity` (unique per organization and `YYYY-MM`) and sends the difference as one `Stripe::Billing::MeterEvent` (`event_name` from `STRIPE_METER_EVENT_NAME`, payload `stripe_customer_id` and `value`, `identifier` = `org-<id>-<period>-<new total>`), then stores the new total, all in one transaction holding the row lock. A repeat of the same total carries the same identifier, so Stripe ignores it. A report for a finished month is timestamped inside that month. A counter below what was reported (Redis data loss) sends nothing. A Stripe error for one organization is reported and skipped; the next run retries. All usage is reported: the included 5,000 are free through the tiers of the metered price in Stripe (first 5,000 units at 0, then the overage rate, graduated), configured in the dashboard, so the app never needs to know the price.

## Alternatives considered

- Report only the part above 5,000: duplicates the plan in code and Stripe, and breaks if the included amount changes.
- Report on every search: a network call on the hot path.
- Report totals instead of deltas: meters sum events, so totals would double-count.
- Legacy usage records on the subscription item: deprecated by Stripe in favor of meters.

## Consequences

Billing lags usage by at most 5 minutes; usage after a subscription ends, within that window, is lost. If Stripe accepts an event and the database write then fails, the next delta is computed from the stale total, so one delta can be counted twice in that rare case; the identifier only protects a retry of the same total. Stripe subscription periods follow the subscription start while the counters follow the UTC calendar month, so the "included 5,000" in Stripe's invoice applies to Stripe's period; aligning them (billing cycle anchor on the first of the month) is future work. `usage_reports` has one small row per organization and month.

# 0031. Usage reported to Stripe Billing Meters with idempotent identifiers, included volume through price tiers

## Status

Accepted

## Date

2026-11-28

## Context

Pro includes 10,000 searches a month and bills the overage. The authoritative count is the Redis counter (ADR 0025). Stripe must receive usage without losing or double-counting it across retries, crashes and month changes.

## Decision

Billing has its own counter, `billable:org:<organization id>:<YYYY-MM>` in Redis (expiry 45 days), incremented atomically only when a search is served with 200 and never decremented. The quota counter of ADR 0025 (reserved and released, used for the hard cap) is not reported: a release after a report could otherwise bill a search that failed.

`ReportUsageJob` runs every 5 minutes (sidekiq-cron, `config/schedule.yml`). For each organization with a Stripe customer and a subscription start that is pro, or whose subscription changed in the last 45 days (so the usage of an ended subscription or an expired grace period is still sent), it handles the previous month first and then the current one. A month that ended before `subscription_started_at` is skipped. Each organization is processed in its own `rescue StandardError` with `Rails.error.report`; one failure does not stop the others.

Reporting a period is two-phase (`usage_reports`, unique per organization and `YYYY-MM`, with `reported_quantity` and `pending_total`): (a) if `pending_total` is set, a crash or failure left a send in doubt, so it is sent again with the identifier `org-<id>-<period>-<pending_total>` and value `pending_total - reported_quantity`; on success `reported_quantity = pending_total` and `pending_total` is cleared; (b) if the counter is above `reported_quantity`, `pending_total` is committed (a short transaction), the meter event is sent (`Stripe::Billing::MeterEvent`, `event_name` from `STRIPE_METER_EVENT_NAME`, payload `stripe_customer_id` and `value`, no database lock held during the request), then `reported_quantity` is committed and `pending_total` cleared by a conditional update. Any crash retries the same (identifier, value) pair, which Stripe ignores when it already has it, so Stripe's cumulative value converges to the counter. A report for a finished month is timestamped inside that month. A counter below what was reported (Redis data loss) sends nothing. Before `customer.subscription.deleted` is applied (ADR 0030) the organization's usage is flushed, and the event is retried if that fails.

All usage is reported: the included 10,000 are free through the tiers of the metered price in Stripe (first 10,000 units at 0, then the overage rate, graduated), configured in the dashboard, so the app never needs to know the price. Checkout sets `billing_cycle_anchor` to the first second of the next UTC month with `proration_behavior: create_prorations`, so Stripe's billing periods are the calendar months of the counters (the first period is prorated).

Redis persistence is a production requirement: the billable counters are billing data, so the Redis server must run with append-only persistence (the compose `redis` service uses `--appendonly yes` and a volume; a managed Redis needs AOF or equivalent).

## Alternatives considered

- Report only the part above 10,000: duplicates the plan in code and Stripe, and breaks if the included amount changes.
- Report on every search: a network call on the hot path.
- Report totals instead of deltas: meters sum events, so totals would double-count.
- Legacy usage records on the subscription item: deprecated by Stripe in favor of meters.

## Consequences

Billing lags usage by at most 5 minutes; usage after a subscription ended, within that window or after the final flush, is not billed. A crash between Stripe accepting an event and the database write is repaired by the next run without double counting, as long as the pending total is resent within Stripe's idempotency window for identifiers (about 24 hours, longer outages need a manual check). Two workers running the same period at once send identical pairs; the conditional write keeps one from undoing the other. Without Redis persistence a restart loses unreported usage. `usage_reports` has one small row per organization and month.

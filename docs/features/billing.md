# Billing

## Purpose

Organizations start on a free plan with a hard monthly cap, upgrade to Pro through Stripe-hosted Checkout, manage the subscription in the Stripe Customer Portal, and are billed for usage through Stripe Billing Meters. The app keeps the state of the subscription in sync from Stripe webhooks. Stripe account setup, API version, stripe-mock and going live are in [stripe.md](../stripe.md); this page explains how the code behaves.

## How it works

### Plans and the effective plan

`Organization::PLANS` (`app/models/organization.rb`): `free` has 250 searches a month with a hard cap, `pro` includes 10,000 and has no hard cap (overage is billed). Limits follow `effective_plan` (`Organization::Billable`): an organization is `pro` only if its plan is `pro` **and** the subscription is in good standing: status `active` or `trialing`, or `past_due` for less than `STRIPE_PAST_DUE_GRACE_DAYS` since `past_due_since`. Canceled, unpaid, or past due beyond the grace period means free limits again. The `billing` page, the dashboard, quota checks and the playground all use the effective plan.

### Checkout and Portal

- `POST /billing/checkout` (owners and admins, `Billing::CheckoutsController`): `Organization#checkout_session` locks the organization row, refuses if a subscription is already open (`AlreadySubscribed`), creates the Stripe customer if missing (idempotency key `org-<id>-customer`, so two clicks cannot create two) and a Checkout Session in `subscription` mode with the base price and the metered price, `client_reference_id` set to the organization id, billing anchored to the first of the next UTC month with prorations (so Stripe periods match the calendar-month counters), and an idempotency key per minute. The browser is redirected with status 303.
- `POST /billing/portal` (`Billing::PortalsController`): opens a Customer Portal session for the existing customer.
- Both forms disable Turbo (`data-turbo="false"`) because the redirect is cross-origin. Outside development and test the redirect target must be `https://checkout.stripe.com` or `https://billing.stripe.com`; the CSP `form-action` allows the same hosts ([ADR 0029](../adr/0029-hosted-stripe-checkout-and-customer-portal.md)).
- Returning from Checkout proves nothing: the plan changes only when the webhook is processed.

### Webhooks and ordering

`POST /stripe/webhooks` (`StripeWebhooksController`, an `ActionController::API`: no session or CSRF):

1. Refuses bodies over 1 MB (413), rate limits per IP (`STRIPE_WEBHOOK_RATE_LIMIT`, fail open).
2. Verifies the signature of the raw body with `STRIPE_WEBHOOK_SECRET` and a 300 second tolerance (`Stripe::Webhook.construct_event`); a bad signature, bad JSON or missing `id`/`type` is a 400.
3. Stores the event in `stripe_events` (`StripeEvent.receive`); the unique event id decides duplicates. A duplicate is acknowledged (200) and not stored again; it is re-enqueued only if its first job stalled for over a minute.
4. Enqueues `ProcessStripeEventJob` and answers 200.

`StripeEvent#process!` (in the job, up to 10 attempts with growing waits; then the event is marked processed with `gave up: ...` in `error`, so the table is the dead letter queue) locks the row and handles `checkout.session.completed`, `customer.subscription.created`, `.updated`, `.deleted`, `invoice.paid` and `invoice.payment_failed`; other types are stored and marked processed. The organization is resolved by Stripe customer id; without a match, the organization id the app itself put in the object is trusted only if that organization has no other Stripe customer, otherwise the event is rejected and audited as `billing.customer_mismatch`.

Out-of-order delivery is handled without re-fetching from Stripe ([ADR 0030](../adr/0030-stripe-webhooks-stored-and-processed-idempotently.md)): the organization keeps two watermarks, `subscription_synced_at` (checkout and subscription events) and `invoice_synced_at`, each the `created` time of the last applied event of its class. An older event changes nothing. In the same second the worse status wins (`canceled` over `unpaid` over `past_due` over `paused`), so a canceled subscription never returns to active. An invoice event moves the status only for the current subscription and not against a newer subscription event. Events for a different subscription id are ignored while the current one is not ended. Each applied change is audited (`billing.checkout_completed`, `billing.subscription_synced`, `billing.subscription_canceled`, `billing.invoice_paid`, `billing.payment_failed`) with what changed.

### Usage counters and reporting

Two Redis counters per organization and month ([search-api.md](search-api.md)): the quota counter (`usage:org:...`, reserved and released, enforces the hard cap) and the billing counter (`billable:org:<id>:<YYYY-MM>`, incremented only when a search was served, never decremented). Only the billing counter is reported, so a released search is never billed ([ADR 0031](../adr/0031-usage-reported-to-stripe-billing-meters.md)).

`ReportUsageJob` runs every 5 minutes and, for organizations with a Stripe customer and a subscription start that are pro, or whose subscription changed in the last 45 days, calls `Organization#flush_usage`: the previous month first, then the current one (`UsageReport.flush`). A month that ended before the subscription started is skipped. One organization failing is reported and does not stop the others.

Reporting a period is **two-phase** (`usage_reports`: `reported_quantity`, `pending_total`, unique per organization and period):

1. If `pending_total` is set (a crash left a send in doubt), send it again with the same identifier `org-<id>-<period>-<pending_total>` and value `pending_total - reported_quantity`; on success store `reported_quantity` and clear `pending_total`.
2. If the counter is above `reported_quantity`, commit `pending_total` in a short transaction, send the meter event (`Stripe::Billing::MeterEvent`, event name `STRIPE_METER_EVENT_NAME`, payload `stripe_customer_id` and `value`) with no database lock held, then commit `reported_quantity` with a conditional update.

Stripe ignores a repeated identifier, so any crash retries the same pair without double counting. All usage is reported; the included 10,000 are free through the graduated tiers of the metered price configured in Stripe, so the app never needs to know the price.

**Usage is reported before a cancellation is applied.** When `customer.subscription.deleted` arrives, `StripeEvent#process!` first calls `flush_usage` for the organization and only then applies the cancellation (`report_usage_before_cancellation`). If the report fails, the event stays unprocessed and the job retries. This runs **outside the event's transaction on purpose**: the two-phase report depends on its own short commits around the HTTP call, and inside an outer transaction a rollback would forget what Stripe already accepted, billing twice on the retry.

## Data model touched

`organizations` (`plan`, `stripe_customer_id` unique, `stripe_subscription_id`, `subscription_status`, `current_period_end`, `past_due_since`, `subscription_started_at`, `subscription_synced_at`, `invoice_synced_at`), `stripe_events` (unique `stripe_event_id`, jsonb `payload`, `processed_at`, `error`), `usage_reports`, `audit_events`. Redis counters as above.

## Security and tenancy invariants

- The webhook is authenticated only by the signature of the raw body; it never trusts the browser or the redirect.
- No card data touches the app; redirects are limited to Stripe hosts.
- Checkout and Portal are owner and admin only; the customer and the Checkout Session are created under a row lock with idempotency keys.
- An event can only change the organization its Stripe customer (or, failing that, the id the app wrote) names; a mismatch is rejected and audited.
- Stored webhook payloads contain customer data, so processed events are deleted after `STRIPE_EVENT_RETENTION_DAYS` (`PruneStripeEventsJob`, daily). Unprocessed events stay for inspection.
- The simulator behind `make stripe-event` refuses to run outside development and test or when `STRIPE_API_BASE` is not the stripe-mock host.

## Configuration

`STRIPE_API_KEY` and `STRIPE_WEBHOOK_SECRET` (secrets), `STRIPE_API_BASE`, `STRIPE_PRICE_PRO_BASE`, `STRIPE_PRICE_PRO_METERED`, `STRIPE_METER_EVENT_NAME`, `STRIPE_PAST_DUE_GRACE_DAYS`; optional `STRIPE_WEBHOOK_RATE_LIMIT` (default 300 a minute) and `STRIPE_EVENT_RETENTION_DAYS` (default 90). Meaning and per-environment values: [stripe.md](../stripe.md#4-configuration-reference), [operations.md](operations.md#configuration-variables). Redis must persist its data where usage is reported.

## How to verify by hand

Local billing needs no Stripe account ([ADR 0032](../adr/0032-stripe-mock-and-a-signed-event-simulator-for-local-billing.md)).

1. Sign in as `demo@example.com`, open http://localhost:3100/billing: plan Free.
2. Press "Upgrade to Pro": a 303 redirect to a fake `checkout.stripe.com` URL created by stripe-mock.
3. `make stripe-event TYPE=checkout.session.completed ORG=demo-org`, then `make stripe-event TYPE=customer.subscription.updated ORG=demo-org`; reload: plan Pro, status Active.
4. `make stripe-event TYPE=invoice.payment_failed ORG=demo-org` shows the past-due banner; `make stripe-event TYPE=customer.subscription.updated ORG=demo-org STATUS=active` clears it; `make stripe-event TYPE=customer.subscription.deleted ORG=demo-org` returns to Free.
5. Send the same event twice: the second is acknowledged but not reprocessed (`make logs`). Every change is an audit event (`/audit-log`, `billing.*`) and a `stripe_events` row.
6. Usage: send some searches, then `make console` and `ReportUsageJob.perform_now`; meter events go to stripe-mock, which accepts and forgets them. `UsageReport.all` shows the reported totals.

## Tests

`test/models/organization/billable_test.rb` (plans, ordering, watermarks), `test/models/stripe_event_test.rb`, `test/models/usage_report_test.rb` (two-phase, crash recovery), `test/jobs/{process_stripe_event_job,report_usage_job,prune_stripe_events_job}_test.rb`, `test/controllers/stripe_webhooks_controller_test.rb`, `billings_controller_test.rb`, `test/controllers/billing/{checkouts,portals}_controller_test.rb`, `test/integration/api/billing_quota_test.rb`, `test/lib/stripe_event_simulator_test.rb`. Stripe calls go to stripe-mock.

## Known limits

- No live re-fetch of the subscription on each event: ordering relies on watermarks because stripe-mock is stateless. A real account could add `Stripe::Subscription.retrieve` on top ([ADR 0030](../adr/0030-stripe-webhooks-stored-and-processed-idempotently.md)).
- Billing lags usage by up to 5 minutes. Usage arriving after Stripe finalizes the last invoice, or after the final flush of an ended subscription, is not billed ([ADR 0031](../adr/0031-usage-reported-to-stripe-billing-meters.md)).
- A crash between Stripe accepting an event and the database write is repaired by the next run only within Stripe's idempotency window for identifiers (about 24 hours); a longer outage needs a manual check.
- Without Redis persistence a restart loses unreported usage.
- stripe-mock does not validate price or customer ids and sends no webhooks; those mistakes show only against Stripe test mode.
- No dunning mail of our own, and no email verification.

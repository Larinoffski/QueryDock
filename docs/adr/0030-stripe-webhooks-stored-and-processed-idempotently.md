# 0030. Stripe webhooks stored and processed idempotently in Sidekiq, with out-of-order protection

## Status

Accepted

## Date

2026-11-28

## Context

Stripe delivers events at least once, retries on failures and does not guarantee order. The subscription state drives quotas, so a duplicate must not double-apply and an old event must not overwrite a newer state. The endpoint must answer fast.

## Decision

`POST /stripe/webhooks` (an `ActionController::API` controller: no session, no CSRF, no browser check) refuses bodies over 1 MB (413, before reading), is rate limited per client IP (`STRIPE_WEBHOOK_RATE_LIMIT`, default 300 a minute), verifies the raw body with `Stripe::Webhook.construct_event`, the `STRIPE_WEBHOOK_SECRET` and a 300 second tolerance; a bad or expired signature, an unparsable body or a signed payload without `id` or `type` is a 400. A verified event is stored in `stripe_events` (unique `stripe_event_id`, `event_type`, `payload` jsonb, `received_at`, `processed_at`, `error`; the unique index decides duplicates) and `ProcessStripeEventJob` is enqueued; the answer is 200. A duplicate id is answered 200 without storing or processing again (it is enqueued again only if the first job stalled for over a minute without processing). The job locks the row, skips a processed event and applies it. A failure keeps `error`, leaves `processed_at` empty and re-raises for Active Job's `retry_on` (growing waits, 10 attempts); when the attempts are exhausted the event is marked processed with `gave up: ...` and the job ends normally, so Sidekiq's own retries do not stack on top. Handled types: `checkout.session.completed`, `customer.subscription.created`/`updated`/`deleted`, `invoice.paid`, `invoice.payment_failed`. Every applied event is an `AuditEvent` (`billing.*`, no actor). Processed events older than `STRIPE_EVENT_RETENTION_DAYS` (default 90) are deleted daily by `PruneStripeEventsJob`.

Organization resolution: by the Stripe customer id first. Without a match, the organization id our app put into the object (`client_reference_id` for `checkout.session.completed`, else `metadata.organization_id`) is accepted only while that organization has no other Stripe customer; if it has one, the event is rejected (logged, audit `billing.customer_mismatch`, marked processed with an error). An event naming no organization raises and is retried (the customer id may be saved just after the event arrives) until the attempts run out.

Order, without re-fetching the object from Stripe (stripe-mock is stateless, so a live re-fetch would break every local flow; production could add it): the organization keeps one watermark per event class, `subscription_synced_at` (checkout and subscription events) and `invoice_synced_at`, the `created` time of the last applied event of that class. An older event changes nothing. In the same second the worse status wins by a rank (`canceled` > `unpaid` > `past_due` > `paused` > the rest), so a canceled subscription never goes back to active. An invoice event moves the status only for the organization's current subscription and not against a newer subscription event, and then advances the subscription watermark. A subscription event for another subscription id is ignored while the current one is not ended, and a `deleted` for a subscription that is no longer the current one is ignored. Before `customer.subscription.deleted` is applied, the usage still unreported is sent (ADR 0031). The effective plan is derived from the stored status (pro while `active`/`trialing`, or `past_due` inside `STRIPE_PAST_DUE_GRACE_DAYS`).

## Alternatives considered

- Process inside the request: slow, and a failure makes Stripe retry work that half-ran.
- Fetch the subscription from Stripe on each event (the "thin event" pattern): immune to ordering, but needs a network call per event and cannot work against stateless stripe-mock; production could add it on top of the watermarks.
- Deduplicate in Redis only: lost with Redis; the table is also the audit of what Stripe sent.

## Consequences

Redelivery and concurrency are safe. The `stripe_events` table grows and needs a retention policy later. `created` has a resolution of one second; the status rank settles ties between subscription events, invoice events in the same second are applied in arrival order. The stored payload contains customer data (ids, emails if Stripe sends them) and belongs to the personal data inventory; the retention job limits how long it is kept.

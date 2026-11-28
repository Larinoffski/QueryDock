# 0030. Stripe webhooks stored and processed idempotently in Sidekiq, with out-of-order protection

## Status

Accepted

## Date

2026-11-28

## Context

Stripe delivers events at least once, retries on failures and does not guarantee order. The subscription state drives quotas, so a duplicate must not double-apply and an old event must not overwrite a newer state. The endpoint must answer fast.

## Decision

`POST /stripe/webhooks` (an `ActionController::API` controller: no session, no CSRF, no browser check) verifies the raw body with `Stripe::Webhook.construct_event`, the `STRIPE_WEBHOOK_SECRET` and a 300 second tolerance; a bad or expired signature or an unparsable body is a 400. A verified event is stored in `stripe_events` (unique `stripe_event_id`, `event_type`, `payload` jsonb, `received_at`, `processed_at`, `error`) and `ProcessStripeEventJob` is enqueued; the answer is 200. A duplicate id is answered 200 without storing or processing again (it is enqueued again only if the first job stalled for over a minute without processing). The job locks the row, skips a processed event, resolves the organization (`client_reference_id`, then Stripe customer id, then `metadata.organization_id`) and applies the event; a failure keeps `error`, leaves `processed_at` empty and re-raises for Active Job's `retry_on` (growing waits, 10 attempts). Handled types: `checkout.session.completed`, `customer.subscription.created`/`updated`/`deleted`, `invoice.paid`, `invoice.payment_failed`. Every applied event is an `AuditEvent` (`billing.*`, no actor). Order: the organization keeps `billing_synced_at`, the `created` time of the last applied event, and an event older than it changes nothing; equal times are applied. A `customer.subscription.deleted` for a subscription that is no longer the organization's one is ignored. The effective plan is derived from the stored status (pro while `active`/`trialing`, or `past_due` inside `STRIPE_PAST_DUE_GRACE_DAYS`).

## Alternatives considered

- Process inside the request: slow, and a failure makes Stripe retry work that half-ran.
- Fetch the subscription from Stripe on each event (the "thin event" pattern): immune to ordering, but needs a network call per event and cannot be tested against stateless stripe-mock.
- Deduplicate in Redis only: lost with Redis; the table is also the audit of what Stripe sent.

## Consequences

Redelivery and concurrency are safe. The `stripe_events` table grows and needs a retention policy later. `created` has a resolution of one second, so two events in the same second are applied in arrival order. The stored payload contains customer data (ids, emails if Stripe sends them) and belongs to the personal data inventory.

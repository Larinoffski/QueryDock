# 0032. stripe-mock plus a signed-event simulator for local billing

## Status

Accepted

## Date

2026-11-28

## Context

ADR 0017 chose stripe-mock for local and test. stripe-mock validates requests against Stripe's OpenAPI spec and returns canned objects, but it is stateless, keeps no customers or subscriptions and never sends webhooks, so no Checkout page exists and no event follows an API call. The upgrade flow is driven by webhooks (ADR 0030) and would not be clickable locally.

## Decision

Tests call the `stripe-mock` container for customers, Checkout Sessions, Billing Portal sessions and Billing Meter Events (all supported by the pinned stripe-mock version; no call is stubbed) and assert on the requests with WebMock's request registry. `lib/stripe_event_simulator.rb` builds a realistic event (checkout completed, subscription created/updated/deleted, invoice paid/payment failed) for an organization, signs it with `STRIPE_WEBHOOK_SECRET` exactly like Stripe (`t=<time>,v1=<HMAC>`) and POSTs it to the running app; `make stripe-event TYPE=<type> ORG=<slug> [STATUS=<status>]` runs it. The app handles it through the same endpoint, signature check, `StripeEvent` table and job as a real event. Events not coming from a real Stripe object use `*_sim_*` ids.

## Alternatives considered

- Stripe CLI `stripe listen` / `trigger`: real events, but needs a Stripe account, the network and a secret, against ADR 0005.
- A stateful fake Stripe server: a second product to maintain.
- Calling the job directly from a console: skips the signature and the endpoint, the parts most worth exercising.

## Consequences

The whole flow works offline: click "Upgrade" (a redirect to a fake Checkout URL), then send the events with `make stripe-event`. stripe-mock does not check that price ids exist or that a meter event's customer exists, and returns fixed ids, so those mistakes are only caught against the real Stripe test mode. Simulated payloads follow the current API shape (for example the period end on the subscription item) and must be kept in step with the pinned `stripe` gem.

# 0017. stripe-mock as the Stripe stub locally and in tests

## Status

Accepted

## Date

2026-11-27

## Context

Billing uses the Stripe API. Tests and local development must not call Stripe (ADR 0005) and need realistic responses.

## Decision

The `stripe-mock` service (`stripe/stripe-mock`, pinned tag) runs in `compose.yaml` for local and test; `STRIPE_API_BASE` points the `stripe` gem at it (`http://stripe-mock:12111`), with `STRIPE_API_KEY=sk_test_mock`. WebMock blocks all other external HTTP in tests and allows only localhost and the `STRIPE_API_BASE` host. Staging and production set `STRIPE_API_BASE=https://api.stripe.com`, and stripe-mock is not part of those stacks.

## Alternatives considered

- Hand-written WebMock stubs per call: drift from the real API.
- Stripe test mode in CI: needs a secret and the network.

## Consequences

Responses follow Stripe's OpenAPI spec. stripe-mock is stateless, so flows that depend on stored state are tested with fixtures of events instead.

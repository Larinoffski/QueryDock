# 0029. Hosted Stripe Checkout and Customer Portal instead of our own payment UI

## Status

Accepted

## Date

2026-11-28

## Context

Organizations upgrade to the pro plan, update their card, read invoices and cancel. Card data, SCA/3-D Secure, tax and invoicing screens are heavy to build and put the application in PCI scope.

## Decision

The app has no card form. `POST /billing/checkout` (owners and admins) creates the Stripe customer if missing (metadata `organization_id`, `address.country` from `Organization#country`), then a Checkout Session with `mode: subscription`, the base price and the metered price, `client_reference_id` = organization id, subscription metadata with the organization id and success/cancel URLs back to `/billing`, and redirects to `session.url`. `POST /billing/portal` creates a Billing Portal session and redirects to it. Both forms use `data-turbo="false"` (Turbo cannot follow a cross-origin redirect) and the Content Security Policy allows `form-action` to `checkout.stripe.com` and `billing.stripe.com`. The page `GET /billing` only shows plan, status, period end and usage. The browser returning from Checkout proves nothing: the plan changes only when the webhook is processed (ADR 0030). The price ids come from `STRIPE_PRICE_PRO_BASE` and `STRIPE_PRICE_PRO_METERED` (ADR 0014).

## Alternatives considered

- Stripe Elements / Payment Element in our own page: more control over the UI, but card forms, 3-D Secure flows, tax and invoice screens become ours.
- Payment Links: no per-organization customer or `client_reference_id` control without extra work.
- Deciding the plan on the success redirect: a closed tab or a forged URL would give the wrong plan.

## Consequences

No card data touches the app. The checkout and portal look is Stripe's (branding is configured in the Stripe dashboard). The upgrade is asynchronous: right after Checkout the page may still show the free plan for a few seconds. Locally the Stripe pages are not available (stripe-mock returns fake URLs), see ADR 0032.

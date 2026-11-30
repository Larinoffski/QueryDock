# Stripe integration

How billing talks to Stripe today, what runs locally instead of Stripe, and what it takes to switch to a real Stripe account — a sandbox (test mode) first, then live.

Decisions behind this document: ADR 0029 (hosted Checkout and Customer Portal), ADR 0030 (webhooks stored and processed idempotently), ADR 0031 (usage reported to Billing Meters), ADR 0032 (stripe-mock and the signed-event simulator), ADR 0016 (mocked keys), ADR 0017 (stripe-mock as the Stripe stub).

## 1. What the app does with Stripe

| Flow | Code | Stripe API |
|---|---|---|
| Upgrade to Pro | `POST /billing/checkout` (owner/admin) → `Organization::Billable` | creates a Customer (idempotency key `org-<id>-customer`), a Checkout Session in `subscription` mode with the base and the metered price, `client_reference_id` = organization id, `billing_cycle_anchor` = first second of the next UTC month, `proration_behavior: create_prorations` |
| Manage billing | `POST /billing/portal` | creates a Customer Portal session |
| Subscription state | `POST /stripe/webhooks` → `StripeEvent` → `ProcessStripeEventJob` | receives `checkout.session.completed`, `customer.subscription.created`, `customer.subscription.updated`, `customer.subscription.deleted`, `invoice.paid`, `invoice.payment_failed` |
| Usage-based billing | `ReportUsageJob` every 5 minutes (sidekiq-cron) | sends Billing Meter Events: event name `STRIPE_METER_EVENT_NAME`, payload `stripe_customer_id` + `value`, identifier `org-<id>-<YYYY-MM>-<total>` |

Plans: **free** — 250 searches per month, hard cap; **pro** — base subscription with 10,000 searches included and metered overage. The effective plan is pro while the subscription is `active` or `trialing`, or `past_due` within `STRIPE_PAST_DUE_GRACE_DAYS`; otherwise free limits apply.

Webhook handling: signature verified on the raw body with a 300 s tolerance; bodies over 1 MB → 413; per-IP rate limit (`STRIPE_WEBHOOK_RATE_LIMIT`); duplicate event ids are acknowledged without reprocessing; subscription and invoice events carry separate ordering watermarks so an older event never overwrites a newer state; processed events are pruned after `STRIPE_EVENT_RETENTION_DAYS` (default 90).

Usage reporting is two-phase (`usage_reports.pending_total` is committed before the HTTP call and resent with the same identifier after any failure) and reads a separate `billable:` Redis counter that grows only on served (HTTP 200) searches. Redis must persist its data (AOF) in every environment that reports usage.

## 2. API version

- The `stripe` gem (currently 21.1.0, `Gemfile.lock`) pins the Stripe API version it was released with: `Stripe::ApiVersion::CURRENT` = `2026-11-18.endive`. Every request sends it in the `Stripe-Version` header. Check the current value with `make console` → `Stripe.api_version`.
- Webhook payloads are shaped by the **API version of the webhook endpoint** configured in Stripe, not by the gem. Create the endpoint with the same version as the gem (or the account default if they match).
- Field locations changed in recent API versions: `current_period_end` lives on the subscription item, and an invoice's subscription lives under `parent.subscription_details`. The code reads both the new and the old locations, so a version mismatch during an upgrade does not break event processing.
- Upgrading: bump the gem, read its changelog for API-version changes, run the suite, then update the webhook endpoint's API version in Stripe. Do not change the account's default API version without checking other integrations on the same account.

## 3. Local development and tests: stripe-mock

- The `stripe-mock` compose service (`stripe/stripe-mock:v0.206.0`, image built 2026-10-01) is the official Stripe API emulator. It answers from the OpenAPI specification bundled in that release, so response shapes are real.
- It reports `Stripe-Mock-Version: 0.206.0` and ignores the requested `Stripe-Version`; its bundled specification may lag slightly behind the gem's version (see section 2 for the fields that differ).
- Keys are checked by format only: any `sk_test_…` string is accepted. The committed `envs/mock.env` holds `STRIPE_API_KEY=sk_test_mock` and `STRIPE_WEBHOOK_SECRET=whsec_mock`; `envs/local.env` and `envs/test.env` point `STRIPE_API_BASE` at `http://stripe-mock:12111` and use placeholder price ids (`price_mock_pro_base`, `price_mock_pro_metered`).
- Limitations: no webhooks are sent; no state is kept (a created customer does not exist on the next call); price and customer ids are not validated; Checkout and Portal URLs are fake (the portal URL contains a literal `{SESSION_SECRET}`), there are no real payment pages.
- Webhooks locally: `make stripe-event TYPE=<event type> ORG=<organization slug> [STATUS=<subscription status>]` builds a realistic event, signs it with the mock secret and posts it to the running app. The simulator refuses to run outside development/test or when `STRIPE_API_BASE` does not point at the `stripe-mock` host.

Click-through: sign in, open `/billing`, click "Upgrade to Pro" (redirects to a fake Checkout URL), then run `make stripe-event TYPE=checkout.session.completed ORG=demo-org` and `make stripe-event TYPE=customer.subscription.updated ORG=demo-org`, reload `/billing`. Try `invoice.payment_failed`, `customer.subscription.updated STATUS=<status>` and `customer.subscription.deleted`.

## 4. Configuration reference

| Variable | Secret | Where | Meaning |
|---|---|---|---|
| `STRIPE_API_KEY` | yes | `envs/mock.env` (local/test), `envs/secrets/<env>.env`, platform secret store | Secret or restricted API key |
| `STRIPE_WEBHOOK_SECRET` | yes | same as above | Signing secret of the webhook endpoint (`whsec_…`) |
| `STRIPE_API_BASE` | no | `envs/<env>.env` | `http://stripe-mock:12111` locally, `https://api.stripe.com` for a real account |
| `STRIPE_PRICE_PRO_BASE` | no | `envs/<env>.env` | Price id of the monthly base price |
| `STRIPE_PRICE_PRO_METERED` | no | `envs/<env>.env` | Price id of the metered overage price |
| `STRIPE_METER_EVENT_NAME` | no | `envs/<env>.env` | Event name of the Billing Meter (default `querydock_searches`) |
| `STRIPE_PAST_DUE_GRACE_DAYS` | no | `envs/<env>.env` | Days a `past_due` subscription keeps pro limits |
| `STRIPE_WEBHOOK_RATE_LIMIT` | no | optional, default 300/min | Per-IP limit on `/stripe/webhooks` |
| `STRIPE_EVENT_RETENTION_DAYS` | no | optional, default 90 | Retention of processed `StripeEvent` rows |

A value in `envs/secrets/<env>.env` overrides the mock value from `envs/mock.env` (load order in `envs/README.md`).

## 5. Switching to a Stripe sandbox (test mode)

No code changes; configuration only. Names of dashboard screens change over time — follow the current Stripe docs where they differ.

1. **Account.** Create a Stripe account and work in a sandbox / test mode. Test keys start with `sk_test_`.
2. **Billing Meter.** Create a meter with event name `querydock_searches` (or set `STRIPE_METER_EVENT_NAME` to yours), aggregation **sum**, customer mapping by payload key `stripe_customer_id`, value key `value` — the job sends exactly these keys.
3. **Product and prices.** Product "Pro" with two monthly prices:
   - base: flat recurring price;
   - metered: usage-based price attached to the meter, **graduated tiers** — first 10,000 units at 0, then the overage unit price. The included volume lives in the tiers, the app reports all usage.
4. **Customer Portal.** Configure it in the dashboard: allow payment-method updates, invoice history and cancellation; disable switching to prices other than the Pro ones.
5. **Env files.** In `envs/local.env`: `STRIPE_API_BASE=https://api.stripe.com`, `STRIPE_PRICE_PRO_BASE=price_…`, `STRIPE_PRICE_PRO_METERED=price_…`.
6. **Secrets.** Create `envs/secrets/local.env` from `envs/secrets.env.example` with `STRIPE_API_KEY=sk_test_…`.
7. **Webhooks locally.** Install the Stripe CLI and run `stripe listen --forward-to localhost:3100/stripe/webhooks --events checkout.session.completed,customer.subscription.created,customer.subscription.updated,customer.subscription.deleted,invoice.paid,invoice.payment_failed`. It prints a `whsec_…` signing secret — put it into `envs/secrets/local.env` as `STRIPE_WEBHOOK_SECRET`.
8. **Restart:** `make up`.
9. **Test.** Upgrade from `/billing` and pay with test card `4242 4242 4242 4242` (any future date, any CVC); try a declining card (e.g. `4000 0000 0000 0341`, fails after attaching) for `invoice.payment_failed`. Use Stripe **test clocks** to move a subscription through renewals, past-due and cancellation without waiting.
10. **Check:** the subscription and meter events appear in the dashboard; `/billing` shows Pro/Active; meter event totals match the `usage_reports` table.

`make stripe-event` stops working on purpose once `STRIPE_API_BASE` is not the stripe-mock host; use the Stripe CLI (`stripe trigger …` or real Checkout) instead. Redirects are allowed only to `https://checkout.stripe.com` and `https://billing.stripe.com` outside development/test.

## 6. Going live (staging and production)

1. **Live mode objects.** Recreate the meter, product, prices and portal configuration in live mode (sandbox objects are not copied). Put the live price ids into `envs/production.env` (replace the `price_replace_me` placeholders); staging uses sandbox ids in `envs/staging.env`.
2. **Keys.** Prefer a **restricted key** (`rk_live_…`) limited to what the app calls: customers, Checkout Sessions, Customer Portal sessions, Billing Meter Events, read access to subscriptions and invoices. Store it in the platform secret store as `STRIPE_API_KEY` (ADR 0006) — never in a file on disk. For CI config validation use GitHub Environments secrets.
3. **Webhook endpoint.** In the dashboard add `https://<APP_HOSTS host>/stripe/webhooks`, subscribe to the six events listed in section 1, set its API version to the gem's (section 2), and store its signing secret as `STRIPE_WEBHOOK_SECRET` in the platform secret store. Each endpoint (staging, production) has its own secret.
4. **Infrastructure requirements.** Redis with persistence (AOF) — the `billable:` counter is the billing source; Sidekiq workers and sidekiq-cron running (`ReportUsageJob`, `PruneStripeEventsJob`); TLS-only with HSTS at the edge.
5. **Before the first real customer.** Run the full flow once in live mode with a real card and refund it; verify the first invoice includes base + metered usage with the 10,000 free tier; confirm the billing cycle is anchored to the first of the month.
6. **Rotation.** Rotate `STRIPE_API_KEY` by creating a new key, deploying it, then revoking the old one; rotate the webhook signing secret through the endpoint's "roll secret" option, which keeps the old secret valid for a grace window.

## 7. Known limitations

- No live re-fetch of the subscription on webhook events: ordering is protected by watermarks because stripe-mock is stateless. With a real account, `Stripe::Subscription.retrieve` on each subscription event would make ordering irrelevant (ADR 0030).
- Usage served in the last minutes before a cancellation is flushed before the cancellation is applied; anything arriving after Stripe finalizes the last invoice is not billed (ADR 0031).
- No email verification or dunning emails of our own; Stripe's customer emails cover receipts and failed payments when enabled in the dashboard.

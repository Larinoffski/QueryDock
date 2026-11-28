# 0033. Live dashboard through Turbo Streams with organization-scoped signed streams

## Status

Accepted

## Date

2026-11-28

## Context

The dashboard shows this month's usage, today's searches, a 14-day chart and the latest requests, and it should move when a search is served, without polling. The stack already has Action Cable on Redis (ADR 0013) and Turbo. Searches are served by the API, not by the browser session, so the push must come from the server, and it must never reach another organization's users. A burst of API calls must not become a burst of broadcasts and renders. Members read the dashboard in different languages.

## Decision

- The dashboard page subscribes with `turbo_stream_from organization, :dashboard, locale`. Turbo signs the stream name (`Turbo.signed_stream_verifier`, an HMAC of the name with the app secret), and `Turbo::StreamsChannel` refuses a subscription whose name is not signed or was tampered with. A client therefore gets a valid name only from a page the server rendered for an organization it belongs to. The Action Cable connection itself requires the signed-in session cookie (`ApplicationCable::Connection`).
- `Search` has `after_create_commit` for served searches (`status: "success"`), so the API and the playground share one trigger. It calls `DashboardRefreshJob.enqueue_throttled`, which takes a per-organization Redis lock (`SET NX PX`, one second) and enqueues one job delayed by the same second. Searches inside the window add nothing; the job renders the state when it runs, so the last search of a burst is always included.
- The job renders the `dashboards/live` partial once per available locale and broadcasts a `replace` of `#dashboard_live` to `[organization, :dashboard, locale]`. One stream per locale keeps every viewer's language right with one render per locale, not per viewer.
- The whole live block (counters, progress bar, chart, latest searches) is replaced, not the new row prepended: a burst then needs no per-row bookkeeping and the numbers are always consistent with each other.
- Redis trouble in the throttle or the enqueue is reported and swallowed: a served search must never fail because the dashboard could not be notified.

## Alternatives considered

- Broadcast straight from the request with `broadcast_*_later_to` per search: simple, but a burst of N searches means N jobs, N renders and N frames per viewer.
- Prepend each new row and update the counter separately: closer to the literal event, but gaps and reorderings appear when messages are dropped or coalesced.
- Polling with a Turbo Frame `src` and `refresh`: no Cable, but constant load and a delay.
- A custom channel with authorization on every subscription (membership check): stricter after a member is removed, but it duplicates what the signed stream name already guarantees for the MVP.

## Consequences

Updates arrive about a second (the job delay, plus Sidekiq's scheduled-set polling) after a search. A user removed from an organization keeps an already open page subscribed until it is reloaded, because the signed name has no expiry; sessions and new pages are checked as before. The dashboard partial is rendered outside a request (`ApplicationController.render`), so it must not use request state such as `Current.user`. In tests the `:test` cable adapter delivers in-process and the system test runs the job inline.

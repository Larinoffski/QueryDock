# 0033. Live dashboard through Turbo Streams with organization-scoped signed streams

## Status

Accepted

## Date

2026-11-28

## Context

The dashboard shows this month's usage, today's searches, a 14-day chart and the latest requests, and it should move when a search is served, without polling. The stack already has Action Cable on Redis (ADR 0013) and Turbo. Searches are served by the API, not by the browser session, so the push must come from the server, and it must never reach another organization's users. A burst of API calls must not become a burst of broadcasts and renders. Members read the dashboard in different languages.

## Decision

- The dashboard page subscribes through its own channel, `OrganizationStreamChannel`, not the stock `Turbo::StreamsChannel`. The page carries a signed name (`Turbo.signed_stream_verifier`, purpose `organization_stream`, expiring after 12 hours) whose payload holds the organization id, the stream and the minimum role. On every subscribe, including the automatic reconnects, the channel verifies the signature and that the connected user currently has a membership in that organization with at least that role; otherwise it rejects. A removed member, or someone holding a name copied from another user's page, cannot (re)subscribe. The Action Cable connection itself requires the signed-in session cookie (`ApplicationCable::Connection`).
- The user's open connections are closed (`ActionCable.server.remote_connections.where(current_user:).disconnect`) when a session is destroyed (sign-out, password reset), when stale sessions are pruned and when a membership is removed. They reconnect only with a valid session and subscribe only to organizations they still belong to.
- `Search` has `after_create_commit` for served searches (`status: "success"`), so the API and the playground share one trigger. It calls `DashboardRefreshJob.enqueue_throttled`, which takes a per-organization Redis lock (`SET NX PX`, one second) and enqueues one job delayed by the same second. Searches inside the window add nothing; the job deletes the lock first and renders the state when it runs, so the last search of a burst is always included. A failed enqueue deletes the lock.
- The job renders the `dashboards/live` partial once per available locale and per role variant (admins and owners see an upgrade link, members do not) and broadcasts a `replace` of `#dashboard_live` to `organization:<id>:dashboard:<locale>:<admin|member>`. One stream per variant keeps every viewer's language and role right with a few renders, not one per viewer.
- The whole live block (counters, progress bar, chart, latest searches) is replaced, not the new row prepended: a burst then needs no per-row bookkeeping and the numbers are always consistent with each other.
- Redis trouble in the throttle or the enqueue is reported and swallowed: a served search must never fail because the dashboard could not be notified.

## Alternatives considered

- Broadcast straight from the request with `broadcast_*_later_to` per search: simple, but a burst of N searches means N jobs, N renders and N frames per viewer.
- Prepend each new row and update the counter separately: closer to the literal event, but gaps and reorderings appear when messages are dropped or coalesced.
- Polling with a Turbo Frame `src` and `refresh`: no Cable, but constant load and a delay.
- The stock `Turbo::StreamsChannel` with a signed name only: the name proves the page was rendered for a member but not that the user still is one, so a removed member or a copied name would keep working.

## Consequences

Updates arrive 1 to 5 seconds after a search (the job delay plus Sidekiq's scheduled-set polling). A removed member's open page is disconnected at once and cannot resubscribe; the signed names expire after 12 hours, after which a page that stays open stops updating until reloaded. Disconnecting is per user, so a user's other browsers reconnect (they still have a valid session). The dashboard partial is rendered outside a request (`ApplicationController.render`), so it must not use request state such as `Current.user`. In tests the `:test` cable adapter delivers in-process and the system test runs the job inline.

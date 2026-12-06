# Accounts and organizations

## Purpose

People sign up with an email and a password, belong to one or more organizations (the tenants) with a role in each, invite colleagues, and every important change is written to an append-only audit log. Single sign-on for enterprise organizations is a separate feature: [sso-and-scim.md](sso-and-scim.md).

## How it works

**Sessions.** `Authentication` (`app/controllers/concerns/authentication.rb`) is included by `ApplicationController` and requires a session on every action unless it calls `allow_unauthenticated_access`. Signing in creates a `Session` row (user agent, IP) and sets the signed, `httponly`, `SameSite=Lax` cookie `session_id`. The Rails session is reset first (session fixation), keeping only the return-to URL. A session is valid while its `updated_at` is within `Session::IDLE_TIMEOUT` (30 days); activity is recorded at most once an hour (`TOUCH_INTERVAL`) and renews the cookie. Signing out destroys the row. Destroying a session also closes the user's open Action Cable connections (`Session` `after_destroy_commit`).

**Sign-up** (`RegistrationsController`, `User.sign_up`). One transaction creates the user, an `Organization` named by the form (slug generated from the name), an owner `Membership` and two audit events (`user.signed_up`, `organization.created`). With an invitation token the user joins the invited organization instead and the email is fixed to the invited address. Passwords need at least 12 characters (`User` validation).

**Sign-in** (`SessionsController#create`). `User.authenticate_by` checks the password. Failures are audited (`user.sign_in_failed`) with the typed email, never the password. If the email's domain belongs to an organization that enforces SSO, the password is not checked and the browser is sent to `/sso/new` (see [sso-and-scim.md](sso-and-scim.md#enforce-sso-and-owner-break-glass)).

**Password reset** (`PasswordsController`). `POST /passwords` always answers the same way, whether or not the address exists, and sends the mail only when password sign-in is allowed for that user (`PasswordsMailer`, token from `has_secure_password`). `PATCH /passwords/:token` sets the new password, destroys every session of the user and audits `user.password_reset_completed`. In development the mail is written to `tmp/mails/`.

**Organizations.** `Organization` has `name`, a unique `slug`, optional ISO country (used for billing) and a plan (see [billing.md](billing.md)). A user can create more organizations (`OrganizationsController#create`) and switch between those they belong to with the sidebar switcher (`CurrentOrganizationsController`). `OrganizationContext` sets `Current.organization` and `Current.membership` on each request: the organization kept in the Rails session if the user is still a member, otherwise their oldest membership. Owners and admins edit the name and country (`/organization/edit`).

**Memberships and roles.** `Membership#role` is `member`, `admin` or `owner` (ascending). `require_role :admin` (`RoleAuthorization`) allows admins and owners and answers 403 otherwise. Admins manage members and admins; only owners touch owners or grant ownership (`Membership#manageable_by?`). An organization always keeps one owner: demoting or removing the last one is refused, serialized by a row lock on the organization (`Membership#sole_owner?`). A user who is the sole owner of an organization cannot be deleted.

**Invitations** (`InvitationsController`, `InvitationAcceptancesController`, `Invitation`). Owners and admins invite an email with the role `member` or `admin`. Nothing is emailed: the signed link is shown on `/members`. The link is a `generates_token_for :acceptance` token (7 days, invalid once `accepted_at` is set). It works only for the invited address and only once; accepting locks the row, creates the membership and audits `invitation.accepted`. A membership deactivated through SCIM is not restored by an invitation.

**Settings.** `/settings/edit` lets a user change their name and language (`SettingsController`; the language is the `User#locale` preference used by `Localizable`).

**Audit log.** `AuditEvent.record(action, subject:, metadata:)` writes who did what, from which IP and user agent, taking organization and actor from `Current` unless given. The audit trigger makes rows append-only in the database. Actions written by this feature: `user.signed_up`, `user.signed_in`, `user.signed_out`, `user.sign_in_failed`, `user.password_reset_requested`, `user.password_reset_completed`, `user.settings_updated`, `organization.created`, `organization.updated`, `membership.role_changed`, `membership.removed`, `invitation.created`, `invitation.accepted`. The viewer is described in [dashboard-and-playground.md](dashboard-and-playground.md#audit-log).

## Data model touched

`users` (`email_address` unique, `password_digest`, `locale`, `admin` for platform staff), `sessions`, `organizations`, `memberships` (unique per user and organization; `deactivated_at`, `scim_external_id`, `sso_linked_at` belong to SSO), `invitations` (partial unique index: one pending invitation per organization and email), `audit_events` (append-only, `organization_id` and `actor_id` may only be nulled by their foreign keys). Diagram: [architecture.md](../architecture.md#5-data-model).

## Security and tenancy invariants

- Tenant records are reached only through `Current.organization.<association>` (`Current.user.organizations.find` for the switcher), so another organization's record is a 404, not a 403 ([ADR 0020](../adr/0020-organizations-as-tenants-with-row-level-organization-id.md)). `test/integration/tenancy_test.rb` enforces it.
- Sign-in, sign-up and password reset are rate limited (10 per 3 minutes per IP; sign-in and reset also 10 per 15 minutes per email) and **fail closed** if Redis is down ([ADR 0027](../adr/0027-json-errors-with-a-stable-code-and-a-translated-message.md)).
- Password reset does not reveal whether an address exists; sign-out everywhere on reset.
- Invitation tokens and password reset tokens are signed and expiring, and are filtered from request logs (`lib/sensitive_path.rb`).
- Roles live in `Membership` without a policy gem; a member has no way to reach admin actions ([ADR 0022](../adr/0022-roles-in-membership-without-a-policy-gem.md)).
- Removing a member or ending a session closes their live pages at once.

## Configuration

No environment variables are specific to this feature. Hosts and mail links come from `APP_HOSTS` (the first host builds links in mail). Rate limits for sign-in are fixed in the controllers.

## How to verify by hand

1. http://localhost:3100/registration/new: sign up; you land on the dashboard as owner of a new organization.
2. http://localhost:3100/session/new: sign in as `demo@example.com`; a wrong password five times in a row still shows the same message, the eleventh attempt within three minutes shows the throttle message.
3. http://localhost:3100/passwords/new: request a reset; open the newest file in `tmp/mails/` and follow its link.
4. http://localhost:3100/members as `demo@example.com`: invite an email, copy the link, open it in a private window.
5. Sign in as `member2@example.com` (password `Member-Passw0rd`): no audit log, no key creation, 403 on admin URLs.
6. http://localhost:3100/audit-log as an owner: your own actions appear.

More steps: [walkthrough.md](../walkthrough.md#2-sign-up-sign-in-and-password-reset).

## Tests

`test/controllers/{sessions,registrations,passwords,memberships,invitations,invitation_acceptances,organizations,current_organizations,settings,audit_events}_controller_test.rb`, `session_fixation_test.rb`, `forged_session_test.rb`, `test/integration/tenancy_test.rb`, `test/models/{user,membership,membership_deactivation,invitation,audit_event,cable_disconnect}_test.rb`, `test/jobs/prune_stale_sessions_job_test.rb`, `test/system/accounts_test.rb`, `test/system/audit_log_test.rb`.

## Known limits

- **No email verification yet.** Anyone can open an account for an address they do not own. Enforced SSO and the account-securing step on first SSO link exist because of this ([ADR 0036](../adr/0036-sso-email-domains-are-verified-and-assertions-are-bound-to-the-domain.md)).
- **Sessions are not organization-scoped.** A session belongs to the user; the current organization is a value in the Rails session. Deactivating a user in one organization through SCIM signs them out everywhere ([ADR 0037](../adr/0037-scim-2-with-a-per-organization-token-and-immediate-deactivation.md)).
- **No outgoing mail in production is configured** (password reset mail is the only mail the app sends); invitations are links shown in the page. See [operations.md](operations.md#before-a-real-deployment).
- No account deletion or email change screen; no two-factor authentication.
- Per-country tenancy and data residency are deferred ([ADR 0020](../adr/0020-organizations-as-tenants-with-row-level-organization-id.md)).

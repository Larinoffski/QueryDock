# Single sign-on and SCIM

## Purpose

Enterprise organizations let their people sign in through their own SAML 2.0 identity provider (IdP) and keep the member list in step with it through SCIM 2.0. The app is the service provider (SP). Only SP-initiated sign-in is supported. Decisions: [ADR 0035](../adr/0035-saml-2-service-provider-with-ruby-saml-and-a-connection-per-organization.md) (SAML), [ADR 0036](../adr/0036-sso-email-domains-are-verified-and-assertions-are-bound-to-the-domain.md) (domains and enforcement), [ADR 0037](../adr/0037-scim-2-with-a-per-organization-token-and-immediate-deactivation.md) (SCIM), [ADR 0038](../adr/0038-mock-saml-idp-container-for-local-sso.md) (mock IdP). The flow as a diagram: [architecture.md](../architecture.md#4-saml-login-and-scim).

## How it works

### Connection

Each organization has at most one `SsoConnection` (`app/models/sso_connection.rb`): the `email_domain` its people use, the `idp_metadata_url`, cached IdP data (entity id, SSO URL, signing certificates, fetched at), the policy (`enforce_sso`, `jit_enabled`, `new_member_role`: `member` or `admin`, never `owner`) and the SCIM token digest. Owners edit it at `/settings/sso` (`SsoConnectionsController`); admins can read it. Saving with a new metadata URL fetches the metadata at once ("refresh metadata" repeats it); the connection is kept even if the fetch fails, with a message. The page shows the SP values for the IdP administrator: entity id and metadata `http://localhost:3100/sso/<slug>/metadata`, ACS `http://localhost:3100/sso/<slug>/acs` (the SP metadata is public, like any SAML metadata).

### Domain verification

An email domain is used only after platform staff verify it. Staff (`users.admin`) open `/admin/sso-connections` (`Admin::SsoConnectionsController`), which lists the pending claims of all organizations and a verify button; or run `bin/rails sso:verify_domain ORG=<slug>` (`lib/tasks/sso.rake`). Both audit `sso.domain_verified`. In production this step would be a DNS TXT check; `verified_at` and everything that reads it stay the same. Changing the domain or the metadata URL resets verification and turns enforcement off. Public mailbox domains (gmail.com, outlook.com and others in `SsoConnection::PUBLIC_DOMAINS`) cannot be claimed. A domain is exclusive only once verified (partial unique index), so an unverified claim cannot block its real owner.

### SAML flow

1. `GET /sso/new` asks for an email; `POST /sso` (`Sso::SessionsController`, 10 per 3 minutes per IP, fail closed) looks up the **verified** connection by domain (`SsoConnection.for_email`). Not found or not ready (`ready?` needs verification, an SSO URL and certificates): back to the form with a generic message.
2. The controller picks a random `nonce`, stores it in the **flow cookie** `sso_flow` (signed, `httponly`; over HTTPS `SameSite=None; Secure` so it travels with the IdP's cross-site POST; over plain HTTP `Lax`, enough locally) and builds the `AuthnRequest`. A random `RelayState` is the key of a Redis record `sso:request:<sha256>` holding the request id, connection id and nonce, valid 10 minutes. The browser reaches the IdP through an interstitial page, not a redirect, because the CSP `form-action` directive also covers redirects after a form submission.
3. The IdP posts the response to `POST /sso/:organization_slug/acs` (`Sso::AssertionsController`; no CSRF token, the response is authenticated cryptographically; 30 per minute per IP, fail open).

**Every check at the ACS**, in order:

| Check | On failure |
|---|---|
| The organization slug has a connection | rejected silently (no audit row) |
| `RelayState` is a string up to 128 characters, still in Redis (read once with `GETDEL`) and belongs to this connection | rejected silently |
| The `sso_flow` cookie equals the nonce stored with the request (constant-time compare; closes login CSRF) | `sso.login_failed` reason `browser_mismatch` |
| The connection is still ready | `not_ready` |
| Every signature and digest algorithm named in the message is SHA-256, 384 or 512 (SHA-1 refused before validation) | `weak_signature` |
| `ruby-saml` validates: assertion signed and signature matches the stored certificates (certificate expiry checked), issuer, audience equals our SP entity id (strict), destination, `InResponseTo` equals the stored request id, time conditions with 5 seconds of clock drift, subject confirmation, NameID present | `invalid_response` (first three errors recorded) |
| An email is asserted: NameID if it looks like an address, else an `email`, `mail`, `emailAddress` or claims-schema attribute | `no_email` |
| The email ends with `@<verified domain>` (even if the IdP signed it) | `domain_mismatch` |
| The assertion id was never seen (`sso:assertion:<sha256>`, `SET NX`, kept until the assertion would expire plus drift) | `replay` |
| Redis, XML parsing or other malformed-input errors | `state_unavailable` or `malformed_response` |

Failures are audited as `sso.login_failed` only once a valid, unused `RelayState` was presented, so unauthenticated junk cannot fill an organization's audit log. The person only sees "sign-in failed"; the reason is in the audit metadata.

After the checks: the user is found by email. With an active membership in this organization they are signed in. Otherwise, if a deactivated membership exists the login fails (`deactivated`); if JIT is off it fails (`not_a_member`); if JIT is on the user (and a membership with `new_member_role`, `sso_linked_at` set) is created (`sso.jit_provisioned`). A session is started (the Rails session is reset first), the organization becomes current and `sso.login` is audited.

### Account securing on first link

A password account can exist for an address nobody verified (sign-up does not verify email). The first time SSO (or SCIM) links an existing account to the organization (`memberships.sso_linked_at` is empty), `User#secure_for_sso!` replaces the password with a random one, destroys all the user's sessions (live pages included) and audits `sso.account_secured`. Accounts created by JIT or SCIM have nothing to secure. An owner's break-glass password is replaced the same way at their first SSO login and comes back through a password reset.

### Enforce SSO and owner break-glass

With `enforce_sso` on a **verified** connection (`enforcing?`), password sign-in, password reset (also for links issued earlier) and sign-up are refused for addresses in the domain, and the refusal is audited (`sso.password_sign_in_refused`). The exception is the organization's **owners**: they keep the password as break-glass access for an IdP outage (`User#password_sign_in_allowed?`). Enabling enforcement ends the sessions of the domain's members, owners excepted. Enforcement needs a working connection and ends when verification is reset.

### Metadata fetch and the SSRF guard

The metadata URL is typed by an owner and fetched by the server (`SsoConnection::IdpMetadata`), so it is a server-side request forgery vector. Guards: https only (http where `SSO_ALLOW_INTERNAL_METADATA_HOSTS=true`), no redirects, no proxy from the environment, 5 second timeouts, a 1 MB limit enforced while streaming, and, outside development and test, resolution of the host and refusal if any address is loopback, private, link-local, shared, reserved or a transition-mechanism range; the connection is pinned to the checked address. The parsed SSO URL must also be acceptable, and at least one signing certificate is required. Errors show translated, specific messages (`sso_connections.metadata_errors.*`).

### SCIM 2.0

`/scim/v2` (`Scim::V2::UsersController`, `DiscoveryController`) implements Users only, with `application/scim+json` and the SCIM error schema.

- **Authentication.** `Authorization: Bearer scim_...`. The token is per organization, generated or rotated by an owner on `/settings/sso` (shown once, `Cache-Control: no-store`; rotation ends the old token at once, audited `sso.scim_token_rotated`). Only the SHA-256 digest is stored. Unknown token: 401 with `WWW-Authenticate`; unverified domain: 403. Rate limit: 300 a minute per IP and per token (429, `Retry-After: 60`).
- **Endpoints.** `GET /Users` with `filter` `userName eq "..."` or `externalId eq "..."` (anything else: 400 `invalidFilter`), `startIndex` and `count` (default 100, max 200); `POST /Users`; `GET`, `PUT`, `PATCH`, `DELETE /Users/:id`; `ServiceProviderConfig`, `ResourceTypes`, `Schemas`. No groups, bulk, sorting or ETags.
- **Identity.** The SCIM `id` is the membership id, so a token cannot name another organization's users. `userName` must be an address in the verified domain (400 otherwise).
- **Create.** Existing `userName` or `externalId` in the organization: 409 `uniqueness`. An existing account elsewhere is linked and secured (see above); a new user gets a random password nobody knows. The membership has `new_member_role`; `active: false` creates it deactivated.
- **Update.** `PATCH` accepts Okta's shape (no path, hash value) and Entra's (paths, capitalized operations, booleans as strings, unknown attributes ignored); only given attributes change. Changing the email or name of a member whose email is outside the domain is refused (`mutability`): the IdP owns only identities in its domain.
- **Deactivate and delete.** `active: false` sets `deactivated_at`: the membership stops granting access everywhere, all the user's sessions are destroyed (their live pages close) and it can be reactivated, `externalId` kept. `DELETE` removes the membership and sessions and keeps the account. The last owner can be neither deactivated nor deleted (400 `mutability`).
- **Audit.** `scim.user_created`, `scim.user_updated`, `scim.user_deactivated`, `scim.user_deleted`, actor "SCIM".

### Mock IdP (local)

`boxyhq/mock-saml:1.5.0`, service `mock-saml` in the `local` and `test` overlays, at http://localhost:4100, configured with a throwaway key from `envs/mock.env`. It signs in any address of `acme.test`, `example.com` and `example.org` with no real authentication and is never part of staging or production. `make seed` connects Demo Org to it (verified domain `acme.test`, JIT on) and prints a SCIM token once.

## Data model touched

`sso_connections` (unique per organization; partial unique index on verified `email_domain`; `idp_certificates` text array; `scim_token_digest` unique), `memberships` (`sso_linked_at`, `deactivated_at`, `scim_external_id` with a partial unique index per organization), `users`, `sessions`, `audit_events`. Redis: `sso:request:*`, `sso:assertion:*`.

## Security and tenancy invariants

- **Domain binding.** The asserted email must belong to the connection's verified domain; an IdP can never sign in another domain's user. Only verified connections are looked up by email, start a sign-in, authenticate at the ACS or serve SCIM.
- Responses are bound to the browser that started the flow (nonce in Redis and in the signed cookie), to the request they answer (`InResponseTo`) and used once (`RelayState` and assertion id); algorithms are SHA-2 only.
- Every SCIM query goes through the token's organization; the user id is the membership id.
- Tokens and request state are stored as SHA-256 digests; the SCIM token is shown once.
- Only owners change the connection (the IdP decides who can sign in as whom); verification is staff-only.
- The metadata fetch cannot reach internal networks outside development and test.

## Configuration

| Variable | Meaning |
|---|---|
| `SSO_ALLOW_INTERNAL_METADATA_HOSTS` | `true` only locally and in tests (http and the compose network allowed); `false` in staging and production |
| `APP_HOSTS` | Hosts the app answers to; the SP entity id and ACS URL are built from the request host |
| `MOCK_SAML_PRIVATE_KEY`, `MOCK_SAML_PUBLIC_KEY` | Throwaway keys of the mock IdP (`envs/mock.env`, local and test only) |

Constants in `config/initializers/sso.rb`: clock drift 5 seconds, request lifetime 10 minutes, SCIM rate limit 300 a minute.

## How to verify by hand

1. `make up && make seed`. Open http://localhost:3100/sso/new, enter `anyone@acme.test`; pick any user at http://localhost:4100; you return signed in as a new member of Demo Org. `/audit-log` shows `sso.jit_provisioned` and `sso.login`. `someone@other.test` reports SSO unavailable.
2. As `demo@example.com` open http://localhost:3100/settings/sso: turn on "Require single sign-on"; password sign-in for `@acme.test` addresses is now refused, except for owners.
3. Change the domain: verification and enforcement reset. As `admin@example.com` open http://localhost:3100/admin/sso-connections and verify it (or `make sh`, then `bin/rails sso:verify_domain ORG=demo-org`).
4. SCIM, with the token printed by `make seed` (or rotated on `/settings/sso`):

```sh
curl -s -H "Authorization: Bearer $TOKEN" http://localhost:3100/scim/v2/ServiceProviderConfig
curl -s -H "Authorization: Bearer $TOKEN" http://localhost:3100/scim/v2/Users
```

   Creating and deactivating users: [walkthrough.md](../walkthrough.md#11-scim).

## Tests

`test/integration/sso/login_test.rb` (the full flow with responses signed in the test by a key generated at test time, `test/test_helpers/saml_test_helper.rb`; the mock IdP is not called), `test/integration/scim/users_test.rb`, `test/models/sso_connection_test.rb`, `test/controllers/sso_connections_controller_test.rb`, `sso_enforcement_test.rb`, `test/controllers/admin/sso_connections_controller_test.rb`, `test/models/membership_deactivation_test.rb`, `test/lib/sso_task_test.rb`, `test/integration/admin_constraint_test.rb`.

## Known limits

- One connection per organization; no group or attribute mapping to roles; no IdP-initiated sign-in; no OIDC.
- Domain verification is a manual staff step, not DNS.
- `GET /sso/:slug/metadata` answers 404 for an unknown slug, which reveals which slugs have a connection; accepted because SAML metadata is public and slugs are visible ([ADR 0035](../adr/0035-saml-2-service-provider-with-ruby-saml-and-a-connection-per-organization.md)).
- A person at a verified domain can be signed in by that organization's IdP even if the account also belongs to other organizations.
- API keys created by a deactivated user stay valid: keys belong to the organization ([ADR 0037](../adr/0037-scim-2-with-a-per-organization-token-and-immediate-deactivation.md)).
- Sessions are not organization-scoped, so SCIM deactivation signs the user out of every organization.
- A browser system test against the mock IdP is not part of `make test`: the test container's Chromium cannot reach the host-published port ([ADR 0038](../adr/0038-mock-saml-idp-container-for-local-sso.md)).

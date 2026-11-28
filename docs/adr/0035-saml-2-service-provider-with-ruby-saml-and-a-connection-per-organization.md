# 0035. SAML 2.0 service provider with ruby-saml and a connection per organization

## Status

Accepted

## Date

2026-11-28

## Context

Enterprise customers expect their members to sign in through their own identity provider (Okta, Microsoft Entra ID, Google Workspace). SAML 2.0 is the protocol they ask for first. Hand-written SAML has a long history of signature-wrapping and validation bugs, and the gem we would use has had serious CVEs. Organizations are the tenants (ADR 0020), so the identity provider (IdP) belongs to an organization, not to the app.

## Decision

The app is a SAML 2.0 service provider (SP) built on `ruby-saml` (`~> 1.18`, kept current; `bundler-audit` runs in `make lint`). Each organization has at most one `SsoConnection` (`email_domain`, `idp_metadata_url`, cached IdP entity id, SSO URL and signing certificates, `enforce_sso`, `jit_enabled`, `new_member_role`). Only SP-initiated sign-in is supported: `GET /sso/new` asks for the email address, the verified domain selects the connection (ADR 0036), and the browser is sent to the IdP with an `AuthnRequest`. SP values are per organization: entity id and metadata at `/sso/:organization_slug/metadata`, assertion consumer service (ACS) at `/sso/:organization_slug/acs`.

The ACS lets `ruby-saml` check the signature against the stored certificates, issuer, `Audience` (our SP entity id), `Destination`, `InResponseTo`, time conditions (5 seconds of clock skew) and subject confirmation, and requires a NameID. Around that the app adds: the `InResponseTo` request id is kept in Redis under the SAML `RelayState` (used once, 10 minutes), because the IdP posts the response cross-site and a `SameSite=Lax` session cookie is not sent on that request, together with a nonce that is also in a short-lived signed `sso_flow` cookie set at `POST /sso`: the ACS requires both, so a response cannot be posted into a browser that did not start the flow (login CSRF). Over HTTPS the cookie is `SameSite=None; Secure` (it has to travel with the IdP's cross-site POST); over plain HTTP, i.e. local development, it is `Lax`, which works because `localhost` ports are the same site; the assertion id is kept in Redis until it would have expired, so a response cannot be replayed; the assertion must be signed (`want_assertions_signed`; Okta, Entra and the mock IdP all sign it, the Response may be signed too) and every signature and digest algorithm must be SHA-2 (a pre-check rejects SHA-1, which ruby-saml would verify); a session is created only if the user has a membership in this organization or JIT is enabled, in which case a membership with `new_member_role` (member or admin, never owner) is created. An existing password account that is linked to the organization for the first time is secured first (ADR 0036). Failures answer with a generic message and are recorded as `sso.login_failed` with a reason, but only once a valid, unused RelayState was presented, so unauthenticated junk cannot fill the audit log (it is logged and rate limited); successes are `sso.login` and `sso.jit_provisioned`. IdP metadata is fetched by the server from the typed URL: https only (the metadata URL and the SSO URL in the metadata), no redirects, no environment proxy, the body streamed and cut off at 1 MB, timeouts and, outside development and test, a refusal of loopback, private, link-local, shared (100.64.0.0/10), benchmarking, multicast, reserved and IPv6 transition addresses (SSRF), with the request pinned to the checked address. Only organization owners can change the connection (admins read it): the IdP decides who can sign in as whom.

## Alternatives considered

- `omniauth-saml`: adds OmniAuth middleware and a global strategy configured at boot; per-tenant settings need dynamic setup anyway. `ruby-saml` directly is less code for one flow.
- OIDC instead of SAML: simpler, but the customers who ask for SSO ask for SAML. Can be added as a second kind of connection.
- A broker (WorkOS, BoxyHQ Jackson): faster and well tested, at the price of a dependency and a per-connection fee; recorded as the buy option.
- Request id in the Rails session: simpler, but the Lax session cookie is not sent on the IdP's cross-site POST.
- IdP-initiated sign-in: no `InResponseTo`, weaker replay protection; left out.

## Consequences

Sign-in through an IdP is one controller (`Sso::AssertionsController`) over a model concern; certificates roll with "refresh metadata". The flow is tied to the browser that started it, so login CSRF is closed. `GET /sso/:slug/metadata` is public and answers 404 for an unknown slug, which reveals which slugs have a connection; SAML metadata is public by design and slugs are already visible, so this is accepted. One connection per organization and no group or attribute mapping to roles.

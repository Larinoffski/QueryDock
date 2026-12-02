# 0037. SCIM 2.0 with a per-organization token and immediate deactivation

## Status

Accepted

## Date

2026-11-28

## Context

SSO controls who can sign in, not who has an account: a person removed from the IdP keeps their membership, sessions and live pages. Enterprise customers need provisioning and, above all, deprovisioning that takes effect at once. Okta and Microsoft Entra ID both speak SCIM 2.0 but send PATCH differently.

## Decision

`/scim/v2` implements SCIM 2.0 Users (`GET /Users` with `userName eq` and `externalId eq` filters and `startIndex`/`count`, `GET/PUT/PATCH/DELETE /Users/:id`, `POST /Users`) and the minimal `ServiceProviderConfig`, `ResourceTypes` and `Schemas`, with `application/scim+json` and the SCIM error schema. A request is authenticated by a per-organization bearer token (`SsoConnection#scim_token_digest`, SHA-256, shown once when generated or rotated, rotation ends the old token at once) and is rate limited per IP and per token. Every query goes through the token's organization; a SCIM user id is the membership id, so a token cannot name another organization's users. The domain must be verified (ADR 0036) and `userName` must be an address in it. `POST` of an existing `userName` or `externalId` is a 409 (`uniqueness`). PATCH accepts Okta (no path, hash value) and Entra (path per operation, capitalized `op`, string booleans) shapes and ignores attributes it does not use. The identity provider's id is stored in `memberships.scim_external_id`. `PUT` replaces the user: an absent `externalId` is cleared and an absent `active` means true. Linking an existing password account through `POST` secures it like a first SSO login (ADR 0036). Every failure, rate limiting (429 with `Retry-After`) and unexpected errors (500) included, unknown paths (404) and `/Schemas/:id`, `/ResourceTypes/:id` answer in SCIM format; `startIndex` and `count` are clamped; `201` carries a `Location` header.

`active: false` sets `memberships.deactivated_at`: the membership stops granting access everywhere (`User#memberships` and `Organization#memberships` list active ones), all sessions of the user are destroyed (which closes their live pages through Action Cable) and the change is audited. `DELETE` removes the membership and the sessions and keeps the account. The last-owner guard applies to both and answers a SCIM error. Events are `scim.user_created/updated/deactivated/deleted` with the actor "SCIM". Sessions are not scoped to an organization, so a deactivated user is signed out of every organization and signs back in to the others.

## Alternatives considered

- OAuth client credentials for SCIM: what some IdPs prefer, but both Okta and Entra support a bearer token and it is simpler to rotate.
- SCIM user id = user id: leaks the existence of users across organizations.
- Delete the membership on deactivation: the IdP could not reactivate it and `externalId` would be lost.
- Groups, bulk and sorting: not needed for the MVP.

## Consequences

Deprovisioning is immediate and tested end to end. API keys created by a deactivated user stay valid because keys belong to the organization. A SCIM-created user has a random password nobody knows; sign-in is through SSO (or a password reset where SSO is not enforced).

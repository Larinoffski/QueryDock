# 0036. SSO email domains are verified and assertions are bound to the verified domain

## Status

Accepted

## Date

2026-11-28

## Context

A user is global (email is unique) and a session gives access to every organization the user belongs to. If any organization could claim any email domain and its IdP could assert any address, one organization's IdP could sign in as a member of another organization, and anyone could claim `bigcorp.com`. This is the usual multi-tenant SSO vulnerability.

## Decision

An email domain belongs to one organization (unique) and is used only after it is verified. In the MVP platform staff (`users.admin`) verify it on a staff-only page, `/admin/sso-connections`, which lists the pending claims of every organization, or with `bin/rails sso:verify_domain ORG=<slug>`; the verification is audited. Only owners of the organization edit the connection. In production the verification is a DNS TXT record the app checks; the `verified_at` column and every consumer stay the same. Changing the domain, or the IdP metadata URL (a new IdP decides who can sign in as whom), resets the verification and the "enforce SSO" setting: staff verify again. Public mailbox domains (gmail.com, outlook.com, ...) cannot be claimed. A domain is exclusive only once verified (partial unique index on verified connections), so an unverified squatting claim cannot block the real owner, and a second claim cannot be verified while the first stands.

Assertions are bound to the verified domain: the asserted email must end with `@<email_domain>`, otherwise the sign-in fails with `domain_mismatch`, even if the IdP signed it. The user is found by email; a session is created only with a membership in this organization or through JIT. Only verified connections are looked up by email, start a sign-in, authenticate at the ACS and receive SCIM requests. "Enforce SSO" applies only to a verified domain: password sign-in and password reset are refused for its addresses (also for reset links issued earlier), except for owners of that organization, who keep the password as break-glass access when the IdP is down. The refusal is audited as `sso.password_sign_in_refused`. Enforcement applies everywhere a password could be set: sign-up and invitation sign-up for such an address are refused (a new account cannot be an owner), password reset answers like for an unknown address and silently sends nothing (no enumeration), and turning enforcement on ends the sessions of the domain's non-owner members at once. SCIM may change the email or name only of users whose address is inside the domain.

Pre-hijack defence: a password account can exist for an address nobody verified (sign-up does not verify email). When SSO or SCIM links such an account to the organization for the first time (`memberships.sso_linked_at`), its password is replaced by a random one and all its sessions end (live pages too) before the new session is created, audited as `sso.account_secured`. Accounts created by JIT or SCIM have nothing to secure. An owner's break-glass password is replaced the same way at their first SSO login and comes back through a password reset, which owners are allowed.

## Alternatives considered

- Trust the domain without verification: lets anyone claim a domain.
- Self-service DNS TXT verification now: the right production path, but needs DNS lookups and a retry flow; the platform admin step is enough for the MVP and keeps the data model the same.
- Bind assertions to the user's existing membership only (no domain check): an IdP could assert any member's address.
- No break-glass for owners: an IdP outage or misconfiguration would lock the organization out.
- A per-organization "Verify domain" button for staff: staff are not members of the organizations they verify; a cross-organization page is the honest shape.

## Consequences

A domain is useless until staff approves it, which is a support step in the MVP. A person whose address is at a verified domain can be signed in by that organization's IdP even if the account also belongs to other organizations: owning the domain means owning the identity, as in every SSO product. Owners keep a password path that bypasses the policy.

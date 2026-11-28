# 0036. SSO email domains are verified and assertions are bound to the verified domain

## Status

Accepted

## Date

2026-11-28

## Context

A user is global (email is unique) and a session gives access to every organization the user belongs to. If any organization could claim any email domain and its IdP could assert any address, one organization's IdP could sign in as a member of another organization, and anyone could claim `bigcorp.com`. This is the usual multi-tenant SSO vulnerability.

## Decision

An email domain belongs to one organization (unique) and is used only after it is verified. In the MVP a platform admin verifies it (the "Verify domain" button in the SSO settings, or `bin/rails sso:verify_domain ORG=<slug>`); the verification is audited. In production the verification is a DNS TXT record the app checks; the `verified_at` column and every consumer stay the same. Changing the domain resets the verification and the "enforce SSO" setting.

Assertions are bound to the verified domain: the asserted email must end with `@<email_domain>`, otherwise the sign-in fails with `domain_mismatch`, even if the IdP signed it. The user is found by email; a session is created only with a membership in this organization or through JIT. Only verified connections are looked up by email, start a sign-in, authenticate at the ACS and receive SCIM requests. "Enforce SSO" applies only to a verified domain: password sign-in and password reset are refused for its addresses (also for reset links issued earlier), except for owners of that organization, who keep the password as break-glass access when the IdP is down. The refusal is audited as `sso.password_sign_in_refused`. SCIM may change the email or name only of users whose address is inside the domain.

## Alternatives considered

- Trust the domain without verification: lets anyone claim a domain.
- Self-service DNS TXT verification now: the right production path, but needs DNS lookups and a retry flow; the platform admin step is enough for the MVP and keeps the data model the same.
- Bind assertions to the user's existing membership only (no domain check): an IdP could assert any member's address.
- No break-glass for owners: an IdP outage or misconfiguration would lock the organization out.

## Consequences

A domain is useless until staff approves it, which is a support step in the MVP. A person whose address is at a verified domain can be signed in by that organization's IdP even if the account also belongs to other organizations: owning the domain means owning the identity, as in every SSO product. Owners keep a password path that bypasses the policy.

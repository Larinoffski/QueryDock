# 0021. Rails 8 built-in authentication instead of Devise

## Status

Accepted

## Date

2026-11-28

## Context

The app needs email and password sign-in, sessions, and password reset. Enterprise organizations later need SAML login and SCIM provisioning for enterprise organizations.

## Decision

Use the Rails 8 authentication generator (`has_secure_password`, a `Session` record per sign-in, a signed cookie that expires after 30 idle days, `Authentication` controller concern, password reset mailer) plus a sign-up controller written by hand. The code lives in the app and is ours to change. Mail delivery in development writes files to `tmp/mails` (no external SMTP); production mail delivery is not configured yet.

## Alternatives considered

- Devise: feature-rich, but a large dependency with its own conventions and magic; SAML and SCIM need custom flows anyway.
- A hand-written solution without the generator: the generator is the Rails default and small.

## Consequences

Few lines of auth code to read and own; features Devise gives for free (lockable, confirmable, OmniAuth) are written when needed. Throttling uses Rails `rate_limit` on sessions.

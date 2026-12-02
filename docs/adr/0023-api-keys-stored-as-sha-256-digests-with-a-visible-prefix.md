# 0023. API keys stored as SHA-256 digests with a visible prefix

## Status

Accepted

## Date

2026-11-28

## Context

Customers call the search API with a key. A leaked database must not leak working keys, the dashboard must still let a user tell keys apart, and authentication runs on every request, so it must be a cheap indexed lookup.

## Decision

An `ApiKey` plaintext is `sk_` plus 8 random base58 characters (the visible `prefix`, shown in the dashboard and in audit events) plus 32 more random base58 characters from `SecureRandom`. Only `token_digest`, the SHA-256 hex digest of the whole plaintext, is stored, under a unique index; authentication hashes the presented token and looks it up by digest among keys with no `revoked_at`. The plaintext is available once, on the record returned by `ApiKey.issue!`, and is never persisted or logged (`api_key` is a filtered parameter). Creation and revocation write `api_key.created` and `api_key.revoked` audit events. Keys have `scopes` (default `["search"]`), `last_used_at` (written at most once a minute) and are revoked, never deleted by the app.

## Alternatives considered

- Store the plaintext or an encrypted copy: lets the dashboard show keys again, but a database leak exposes every key.
- bcrypt or another slow hash: protects low-entropy passwords; the key has about 190 bits of entropy, so a fast hash is safe and a slow one would cost CPU on every API request and prevents a lookup by digest.
- HMAC with a server secret: protects against offline guessing of low-entropy tokens only; unneeded at this entropy and adds a secret to rotate.

## Consequences

Authentication is one indexed query. A lost key cannot be recovered, only replaced. The prefix is safe to display and to log.

# 0038. Mock SAML IdP container for local SSO

## Status

Accepted

## Date

2026-11-28

## Context

SSO needs an identity provider. A real one (Okta, Entra) needs an account and the network, against ADR 0005, and tests must run offline. The development stack should show the whole redirect flow.

## Decision

The `local` and `test` compose overlays run `boxyhq/mock-saml:1.5.0` (multi-arch image, runs natively on arm64) as `mock-saml`, published on `127.0.0.1:4100`. It is configured with `APP_URL=http://localhost:4100`, so the URLs in its metadata are reachable from the browser, and a throwaway key and certificate committed in `envs/mock.env` as `MOCK_SAML_PRIVATE_KEY` and `MOCK_SAML_PUBLIC_KEY` (base64; fake values, like the other mock keys, ADR 0016). The app fetches the metadata over the compose network from `http://mock-saml:4000/api/saml/metadata` (allowed by `SSO_ALLOW_INTERNAL_METADATA_HOSTS=true`, `false` in staging and production). `ALLOWED_EMAIL_DOMAINS` lets it sign in `acme.test`. `make seed` connects the demo organization to it with the verified domain `acme.test` and JIT on. `.gitleaks.toml` allowlists exactly this file for the `private-key` rule, and `make check-env` (run by CI) fails if any mock key name or long mock value shows up in the staging or production env files. The automated tests do not call it: they sign responses with a key generated in Ruby at test time (`test/test_helpers/saml_test_helper.rb`), so the suite needs no container and no key file.

## Alternatives considered

- Keycloak or Authentik as the IdP: realistic but heavy to run and configure for a demo.
- SimpleSAMLphp or a hand-written IdP page: more to maintain.
- Only signed fixtures in tests, no container: fast but nobody could try the redirect flow.

## Consequences

`make up` gives a working SSO demo: Sign in with SSO, enter `anyone@acme.test`, pick the user on the mock page, return as a JIT member. The mock IdP signs every address of the allowed domains and does no real authentication; it is never part of staging or production. A browser system test against it is not part of `make test`, because the Chromium in the test container cannot reach the host-published port.

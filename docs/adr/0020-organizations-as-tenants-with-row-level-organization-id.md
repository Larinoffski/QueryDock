# 0020. Organizations as tenants with a row-level organization_id

## Status

Accepted

## Date

2026-11-28

## Context

Customers are organizations with several users. Their data (API keys, usage, billing, audit events) must be isolated from each other. Some customers may later require data residency in a given country.

## Decision

An `Organization` is the tenant. Every tenant-owned table has an `organization_id` foreign key, and controllers reach tenant records only through `Current.organization.<association>` (never a global `find`), so a record of another organization is a 404. Users belong to organizations through `Membership` and may belong to several; the current organization is kept in the session. `Organization#country` (ISO 3166 alpha-2) is for billing only.

Per-country tenancy and data residency are deferred. When required, the options are regional deployments of the whole app or Rails horizontal sharding keyed by organization; the `organization_id` discipline keeps both open.

## Alternatives considered

- Schema per tenant (Apartment-style): strong isolation, but migrations, pooling and cross-tenant admin queries get harder; not justified now.
- Database per tenant or region from day one: needed only for residency, which no customer asks for yet.
- Default scopes on `organization_id`: implicit and easy to bypass or forget in jobs; explicit association access is simpler to review and test.

## Consequences

Simple operations and one schema. Isolation depends on discipline, enforced by a test that a member of organization A gets 404 on organization B's records, and by code review. Residency work later means sharding or regional deploys, not a data model rewrite.

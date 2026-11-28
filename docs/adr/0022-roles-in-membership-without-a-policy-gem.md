# 0022. Roles in membership without a policy gem

## Status

Accepted

## Date

2026-11-28

## Context

Members of an organization have different powers: owners and admins manage members and settings; members use the product. The platform staff flag (`User#admin`) is separate and only gates ops dashboards.

## Decision

`Membership#role` is an enum (`owner`, `admin`, `member`) with predicates such as `admin_or_owner?`. Controllers use a small concern with `require_role :admin` that checks the current user's membership in `Current.organization` and answers 403 otherwise. An organization always keeps at least one owner: demoting or removing the last owner is rejected by the model. No Pundit or CanCan.

## Alternatives considered

- Pundit: policy objects for three roles and a handful of actions are more files than rules.
- Role tables with permissions: not needed for three fixed roles.

## Consequences

Authorization is readable next to the controllers. If rules grow (per-resource permissions), revisit with a new ADR.

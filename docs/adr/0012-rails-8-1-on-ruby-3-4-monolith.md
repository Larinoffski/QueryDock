# 0012. Rails 8.1 on Ruby 3.4 as a majestic monolith

## Status

Accepted

## Date

2026-11-27

## Context

The product is a small SERP API with a Hotwire dashboard, billing and enterprise SSO. The team is small and the job description it mirrors is a Rails stack.

## Decision

One Rails 8.1 application on Ruby 3.4, PostgreSQL 18, Hotwire (Turbo and Stimulus through importmap, no Node) and Tailwind through `tailwindcss-rails`. Vanilla Rails: models with concerns, no service-object layer for its own sake, no Pundit. The Rails app module is `QueryDock`. Everything runs in Docker (`Dockerfile`, `compose.yaml`).

## Alternatives considered

- Separate API and SPA front end: two deployables and a Node toolchain; rejected for the MVP.
- Rails with esbuild or Vite: needs Node on the build path; importmap keeps the stack Node-free.

## Consequences

One codebase, one deploy, no JavaScript build step. Heavy front-end interactions are limited to what Turbo and Stimulus offer.

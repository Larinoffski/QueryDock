# Documentation index

## Start here

| Document | Read it to |
|---|---|
| [../README.md](../README.md) | Get the overview and the quick start |
| [walkthrough.md](walkthrough.md) | See every feature working, step by step, and find the code behind each topic |
| [architecture.md](architecture.md) | Understand containers, request flows (search, billing, SSO and SCIM), the data model and the AWS deployment |
| [deployment.md](deployment.md) | Know which branch feeds which environment, set up AWS, release, hotfix and roll back step by step |

## Stack

| Document | Read it to |
|---|---|
| [stack.md](stack.md) | Find, for each technology, where it is used, why it was chosen, how to see it working and what to watch for |

## Features

| Document | Read it to |
|---|---|
| [features/accounts-and-organizations.md](features/accounts-and-organizations.md) | Understand sign-up, sessions, password reset, organizations, roles, invitations and the audit log |
| [features/search-api.md](features/search-api.md) | Follow a search request through limits, quota, cache, generator and parsers, billing counter and search log |
| [features/billing.md](features/billing.md) | Understand plans, Checkout and Portal, webhooks and ordering, and two-phase usage reporting |
| [features/dashboard-and-playground.md](features/dashboard-and-playground.md) | Understand the live dashboard, stream authorization, API keys, playground and audit log pages |
| [features/sso-and-scim.md](features/sso-and-scim.md) | Understand SAML sign-in, every check at the ACS, enforcement, SCIM and domain verification |
| [features/security.md](features/security.md) | See tenancy, authentication, tokens, rate limits, CSP, logging filters, secrets handling and known gaps |
| [features/operations.md](features/operations.md) | Know the environments, variables, scheduled jobs, health check and what to configure before deploying |

## Reference

| Document | Read it to |
|---|---|
| [api.md](api.md) | Call the Search API: authentication, parameters, errors, limits, quota, cache |
| [openapi.yaml](openapi.yaml) | Machine-readable API description (OpenAPI 3.1) |
| [api-docs.md](api-docs.md) | Browse and try the API in Swagger UI at `/docs`; how the page is built and updated |
| [stripe.md](stripe.md) | Configure Stripe, use stripe-mock, and switch to a real account |
| [make.md](make.md) | Look up every `make` target, its parameters, outputs and caveats |
| [performance.md](performance.md) | Run benchmarks, profiles and load tests; read the results |

## Operations

| Document | Read it to |
|---|---|
| [features/operations.md](features/operations.md) | Run and configure the environments |
| [../envs/README.md](../envs/README.md) | Look up environment files, variables, secrets and the load order |
| [../infra/terraform/README.md](../infra/terraform/README.md) | Read the AWS infrastructure as code (validated only) |
| [../CONTRIBUTING.md](../CONTRIBUTING.md) | Follow commit and branch conventions |

## Decisions

[adr/](adr/) holds the 42 architecture decision records; start with [0001](adr/0001-record-architecture-decisions.md). [stack.md](stack.md) links the decisions behind each technology.

# Deployment

How code moves from a laptop to production: the environments, which branch feeds which environment, and numbered step-by-step procedures for the first setup, a regular release, a hotfix and a rollback.

**Status.** The AWS layout in [`infra/terraform/`](../infra/terraform/README.md) is validated in CI but has never been planned or applied ([ADR 0041](adr/0041-terraform-for-aws-ecs-fargate-validated-only.md)), and there is no deployment pipeline yet: the release steps below are run by hand. They are written so that each one can later become a CI job.

## 1. Environments and branches

| Environment | `ENV` / `DEPLOY_ENV` | Runs where | Fed by | Stripe | Data |
|---|---|---|---|---|---|
| Development | `local` | Your machine, `make up` (http://localhost:3100) | Any branch you have checked out | stripe-mock | Seeds (`make seed`), disposable |
| Test | `test` | Your machine (`make test`) and GitHub Actions on every push and PR | The commit under test | stripe-mock | Created per run, `querydock_test` |
| Performance | `load` | Your machine, `make load` only ([ADR 0039](adr/0039-performance-methodology-benchmarks-profiles-and-constant-arrival-rate-load.md)) | Any branch | stripe-mock | Synthetic (`make seed-volume`) |
| Staging | `staging` | AWS, its own Terraform state | Branch **`stage`** | Stripe **test mode** (sandbox) | Test data only, never real customers |
| Production | `production` | AWS, its own Terraform state | Branch **`main`** (release tags `v*`) | Stripe **live mode** | Real customers |

Branch flow ([`CONTRIBUTING.md`](../CONTRIBUTING.md)):

```
feat/... fix/... ──PR, squash──▶ stage ──▶ deployed to staging
                                   │
                                   └──release PR──▶ main ──▶ deployed to production (tag v*)
fix/... (hotfix, from main) ──PR──▶ main ──▶ production, then main is merged back into stage
```

- Work branches start from `stage` and are merged into `stage` through a squash PR.
- Whatever is on `stage` is what staging runs. Production only ever runs a commit of `main`.
- `main` is protected (`scripts/github/ruleset-main.json`): pull requests only, squash only, required checks `secrets`, `pr-title`, `compose (local|test|staging|production)`, `lint`, `test`, `terraform`.

How the environments differ in the repository:

| | Development / test / load | Staging / production |
|---|---|---|
| Compose overlay | `compose.local.yaml`, `compose.test.yaml`, `compose.load.yaml` | `compose.staging.yaml`, `compose.production.yaml` (local runs of the prod image only) |
| Image target | `dev` (code bind-mounted) | `prod` (precompiled assets, no dev/test gems, non-root user) |
| Non-secret configuration | `envs/<env>.env` | `envs/staging.env`, `envs/production.env` → Terraform `app_environment` |
| Secrets | `envs/mock.env` (fake values) | AWS Secrets Manager, referenced by ARN; never in files or Terraform state |
| PostgreSQL, Redis | Compose services | RDS PostgreSQL 18, ElastiCache |
| SSO metadata hosts | Internal hosts allowed (mock IdP) | `SSO_ALLOW_INTERNAL_METADATA_HOSTS=false` (SSRF guard on) |

Variables and their load order: [`envs/README.md`](../envs/README.md), [`docs/features/operations.md`](features/operations.md).

## 2. Development (local)

1. Install Docker with Compose v2 and `make`. Nothing else goes on the host.
2. Clone the repository and create the secrets directory placeholder once: `mkdir -p envs/secrets && touch envs/secrets/.gitkeep` (optional real keys go into `envs/secrets/local.env`, see [`envs/README.md`](../envs/README.md)).
3. `make build` — builds the `dev` image (again after any `Gemfile` change).
4. `make up` — starts app, worker, css watcher, PostgreSQL, Redis, stripe-mock and the mock SAML IdP; the app runs `db:prepare` on start.
5. `make seed` — demo organizations and users; prints a demo API key and a SCIM token once.
6. Open http://localhost:3100, sign in as `demo@example.com` / `Demo-Passw0rd`.
7. `make hooks` — installs the pre-commit hook (once per clone).
8. Before pushing: `make test` and `make lint`.

Feature tour: [`docs/walkthrough.md`](walkthrough.md). All targets: [`docs/make.md`](make.md).

## 3. One-time setup of an AWS environment

Do this once for staging and once for production. Use **separate AWS accounts** (or at least separate state, secrets and Stripe modes) so staging can never touch production data. Below, `<env>` is `staging` or `production`.

### 3.1 Prerequisites

1. AWS account and a deployment role with permissions for VPC, ECS, ECR, RDS, ElastiCache, S3, IAM, CloudWatch, Secrets Manager and ACM; AWS CLI configured for it.
2. A domain name for the app (`APP_HOSTS`), e.g. `staging.example.com`, `app.example.com`.
3. Terraform via the repository's container: `make terraform-validate` must pass on the commit you deploy.
4. Production mail delivery is **not configured** in `config/environments/production.rb` yet: configure SMTP or SES through environment variables before real users depend on password reset mail.

### 3.2 Remote state

5. Create a private, versioned S3 bucket for Terraform state (one per account).
6. In `infra/terraform/backend.tf` uncomment the S3 backend (`bucket`, `region`, `use_lockfile = true`) and leave `key` out, so each environment passes its own key:
   ```sh
   cd infra/terraform
   terraform init -reconfigure -backend-config="key=querydock/<env>/terraform.tfstate"
   ```
   Re-run this `init` whenever you switch between environments, so a plan can never be applied to the wrong state.

### 3.3 Secrets and certificates

7. Create plain-string secrets in Secrets Manager for this environment (prefix them with the environment, e.g. `querydock/<env>/...`):
   - `SECRET_KEY_BASE` — generate with `make sh` → `bin/rails secret`;
   - `STRIPE_API_KEY` — staging: a test-mode key (`sk_test_...`); production: a live **restricted** key (`rk_live_...`), see [`docs/stripe.md`](stripe.md);
   - `STRIPE_WEBHOOK_SECRET` — filled in at step 18, create the secret now with a placeholder.
8. Request an ACM certificate for the host name in the same region and validate it (DNS validation).

### 3.4 Variables

9. Create a git-ignored variable file per environment from the example:
   ```sh
   cp terraform.tfvars.example <env>.tfvars
   ```
10. Fill it in:
    - `environment = "<env>"` (resource names become `querydock-<env>`);
    - `region`, `certificate_arn`, `app_hosts`, `files_bucket_name` (globally unique);
    - `secret_arns` — the three ARNs from step 7;
    - `app_environment` — the non-secret values of `envs/<env>.env` (Stripe price ids from the Stripe dashboard of that mode, rate limits, `STRIPE_METER_EVENT_NAME`, `SSO_ALLOW_INTERNAL_METADATA_HOSTS=false`, and optional ones like `SEARCH_LOG_RETENTION_DAYS`);
    - sizes: staging can use the defaults; production: `db_multi_az = true`, `deletion_protection = true`, larger `db_instance_class` and `web_desired_count` as needed.
11. Replace the placeholders in `envs/<env>.env` (`APP_HOSTS`, `price_replace_me`) in a PR, so the repository documents the real non-secret configuration.

### 3.5 Infrastructure

12. Plan and review:
    ```sh
    terraform plan -var-file=<env>.tfvars -out=<env>.tfplan
    ```
    Read the plan: nothing should be destroyed on a first apply.
13. Apply: `terraform apply <env>.tfplan`.
14. Note the outputs: `terraform output` — `ecr_repository_url`, `ecs_cluster_name`, `migrate_task_definition`, `private_subnet_ids`, `app_security_group_id`, `alb_dns_name`, `rds_endpoint`, `redis_endpoint`, `files_bucket_name`.
15. Point the DNS record of the host name at `alb_dns_name` (CNAME or alias).

### 3.6 Redis for billing data

16. The billable usage counters live in Redis and are billing data ([ADR 0031](adr/0031-usage-reported-to-stripe-billing-meters.md)): make sure the ElastiCache parameter group does not evict keys (`maxmemory-policy noeviction`) and that persistence/backups are on. Better still, run a separate cluster for the cache. Check the parameter group Terraform uses before production traffic.

### 3.7 Stripe

17. In the Stripe dashboard of the right mode (test for staging, live for production) create the meter, the Pro product with its base and metered prices, and the Customer Portal configuration ([`docs/stripe.md`](stripe.md), section "Switching to a Stripe sandbox" / "Going live"). Put the price ids into `app_environment` and `envs/<env>.env`.
18. Add a webhook endpoint `https://<host>/stripe/webhooks` subscribed to `checkout.session.completed`, `customer.subscription.created`, `customer.subscription.updated`, `customer.subscription.deleted`, `invoice.paid`, `invoice.payment_failed`, with the same API version as the `stripe` gem (`Stripe::ApiVersion::CURRENT`). Store its signing secret in the `STRIPE_WEBHOOK_SECRET` secret from step 7.

### 3.8 First deploy

19. Run the release procedure of section 4 with the commit you want to start from. After it, create the first organization by signing up, then make yourself a platform admin with a one-off task on the migrate task definition (same variables as steps 7–8 of section 4; ECS Exec is not enabled in the layout):
    ```sh
    aws ecs run-task --cluster "$CLUSTER" --launch-type FARGATE --task-definition "$TASK_DEF" \
      --network-configuration "awsvpcConfiguration={subnets=[$SUBNETS],securityGroups=[$SG]}" \
      --overrides '{"containerOverrides":[{"name":"migrate","command":["bin/rails","runner","User.find_by!(email_address: \"you@example.com\").update!(admin: true)"]}]}'
    ```

## 4. Regular release

Staging and production use the same steps; only the branch, the variable file and the state key differ.

| | Staging | Production |
|---|---|---|
| Source commit | Head of `stage` | Head of `main` after the release PR (tag `vX.Y.Z`) |
| State key / variable file | `querydock/staging/...`, `staging.tfvars` | `querydock/production/...`, `production.tfvars` |
| Approval | Whoever merged to `stage` | Release PR reviewed and merged |

### 4.1 Prepare

1. Staging: merge the work PRs into `stage` (squash). Production: open a release PR `stage` → `main`, list the changes, migrations, new variables and secrets, get it reviewed and merged; tag it:
   ```sh
   git switch main && git pull
   git tag v1.4.0 && git push origin v1.4.0
   ```
2. Check out exactly the commit you deploy and record its short SHA — it becomes the image tag:
   ```sh
   git switch <stage|main> && git pull
   export TAG=$(git rev-parse --short HEAD)
   ```
3. Confirm CI is green for this commit (GitHub Actions: `lint`, `test`, `compose`, `terraform`, `secrets`).
4. Read the diff since the last deployed tag for:
   - **migrations** — they must be compatible with the code that is still running (the old version keeps serving while migrations run); destructive changes go over several releases (add → write both → switch reads → remove);
   - **new environment variables** — add them to `<env>.tfvars` (`app_environment`) or create the secret and add it to `extra_secret_arns`;
   - **Terraform changes** under `infra/terraform/`.

### 4.2 Build and push the image

5. Select the environment's state and read the outputs:
   ```sh
   cd infra/terraform
   terraform init -reconfigure -backend-config="key=querydock/<env>/terraform.tfstate"
   export ECR=$(terraform output -raw ecr_repository_url)
   cd ../..
   ```
6. Log in to ECR, build the production image and push it:
   ```sh
   aws ecr get-login-password --region <region> | docker login --username AWS --password-stdin "${ECR%%/*}"
   docker build --target prod --platform linux/amd64 -t "$ECR:$TAG" .
   docker push "$ECR:$TAG"
   ```
   `--platform linux/amd64` matches the Fargate tasks, whose `cpu_architecture` defaults to `X86_64` (`infra/terraform/modules/app/variables.tf`; the root module does not override it). Without it, a build on an arm64 laptop produces an image Fargate cannot start. To run on Graviton instead, pass `cpu_architecture = "ARM64"` through the root module and build with `--platform linux/arm64`. Image tags are mutable in ECR, so always deploy a commit SHA, never `latest`.

### 4.3 Migrate

7. Register the migration task definition for the new image only:
   ```sh
   cd infra/terraform
   terraform apply -var-file=<env>.tfvars -var="image_tag=$TAG" \
     -target='module.app.aws_ecs_task_definition.this["migrate"]'
   ```
8. Run the migration task and wait for it:
   ```sh
   CLUSTER=$(terraform output -raw ecs_cluster_name)
   TASK_DEF=$(terraform output -raw migrate_task_definition)
   SUBNETS=$(terraform output -json private_subnet_ids | tr -d '[] "')
   SG=$(terraform output -raw app_security_group_id)
   TASK=$(aws ecs run-task --cluster "$CLUSTER" --launch-type FARGATE --task-definition "$TASK_DEF" \
     --network-configuration "awsvpcConfiguration={subnets=[$SUBNETS],securityGroups=[$SG]}" \
     --query 'tasks[0].taskArn' --output text)
   aws ecs wait tasks-stopped --cluster "$CLUSTER" --tasks "$TASK"
   aws ecs describe-tasks --cluster "$CLUSTER" --tasks "$TASK" --query 'tasks[0].containers[0].exitCode'
   ```
9. The exit code must be `0`. Otherwise stop here: the running version is untouched; read the task's CloudWatch log group, fix forward, start again from step 1.

### 4.4 Roll out

10. Apply everything with the new tag (task definitions for `web` and `worker`, plus any infrastructure change in this release):
    ```sh
    terraform plan -var-file=<env>.tfvars -var="image_tag=$TAG" -out=<env>.tfplan
    terraform apply <env>.tfplan
    ```
    Review the plan: expect new task definition revisions and service updates; anything else must be an intended infrastructure change.
11. ECS replaces tasks one by one; the load balancer only routes to tasks whose `/up` health check passes. Wait until both services are stable:
    ```sh
    aws ecs wait services-stable --cluster "$CLUSTER" --services web worker
    ```

### 4.5 Verify

12. `curl -fsS https://<host>/up` returns 200.
13. Smoke test: sign in, open the dashboard, run one search through the playground (or `curl` with a test key), open the billing page.
14. Logs (CloudWatch, JSON lines with `request_id`): no new errors; Sidekiq jobs are processed (no growing retry set); webhooks from Stripe are answered with 200 (Stripe dashboard → webhook endpoint → recent deliveries).
15. Staging only: run the parts of [`docs/walkthrough.md`](walkthrough.md) the release touches (Stripe test cards, SSO against a test IdP).
16. Record the deployment: tag, time, who, what changed (release notes or the release PR).

## 5. Hotfix (production)

1. Branch from `main`: `git switch main && git pull && git switch -c fix/<id>-<short>`.
2. Failing test → minimal fix → `make test && make lint`.
3. PR into `main`, review, green CI, squash merge, tag `vX.Y.Z+1`.
4. Release it with section 4 using `main`.
5. Merge `main` back into `stage` (PR `main` → `stage`, or cherry-pick into a branch from `stage`), otherwise the next release from `stage` reverts the fix.

## 6. Rollback

1. Find the previous good tag (`git tag --sort=-creatordate | head`) and its image `$ECR:<previous sha>` (still in ECR; the lifecycle policy keeps the recent images).
2. Re-apply with the previous tag:
   ```sh
   terraform apply -var-file=<env>.tfvars -var="image_tag=<previous sha>"
   aws ecs wait services-stable --cluster "$CLUSTER" --services web worker
   ```
3. Migrations are **not** rolled back automatically. Because every migration is compatible with the previous code (step 4.1/4), the old version runs on the new schema. Roll a migration back only if it is reversible and no data would be lost, with a one-off task running `bin/rails db:rollback STEP=n` on the old image.
4. Verify as in 4.5, then fix forward on a branch.

## 7. Environment-specific rules

- **Staging never gets production data**, live Stripe keys or the production IdP. Use Stripe test mode, test IdP tenants (Okta developer, Entra test tenant) and seeded organizations.
- **Production secrets** live only in Secrets Manager of the production account; rotate `STRIPE_API_KEY` by creating a new key, deploying (the task reads the secret at start), then revoking the old one; roll the webhook secret through the Stripe endpoint ("roll secret" keeps the old one valid for a while).
- **Scheduled jobs** (`config/schedule.yml`) run in the `worker` service of every environment: usage reporting every 5 minutes, nightly pruning of sessions, search logs and Stripe events. Before raising `worker_desired_count` above 1, check that each scheduled job is enqueued once per tick with several Sidekiq processes (sidekiq-cron coordinates through Redis) and that the jobs tolerate concurrent runs; usage reporting is idempotent by design, the pruning jobs are plain deletes.
- **Database changes on large tables** follow `strong_migrations` (concurrent indexes, unvalidated foreign keys validated later); run `EXPLAIN` on staging data of a realistic size first.
- **Infrastructure changes** go through a PR like code; `terraform plan` output belongs in the PR description for production.

## 8. What a pipeline would automate

The manual steps map one-to-one onto CI jobs to add later:

| Step | Trigger | Job |
|---|---|---|
| 4.2 build and push | Push to `stage` / tag `v*` on `main` | Build `prod` image, push `$ECR:<sha>` |
| 4.3 migrate | After the push | Targeted apply of the migrate task definition, `run-task`, fail on non-zero exit |
| 4.4 roll out | After migrate | `terraform apply -var image_tag=<sha>`, `wait services-stable` |
| 4.5 verify | After roll out | `/up` and an API smoke test with a dedicated key |
| Approval | Production only | GitHub Environment `production` with required reviewers |

Credentials for such a pipeline should come from GitHub OIDC to an AWS role (no long-lived keys), and production deploys from the `production` GitHub Environment with protection rules.

## See also

- [`infra/terraform/README.md`](../infra/terraform/README.md) — what the layout creates, cost drivers, state
- [`docs/features/operations.md`](features/operations.md) — variables, scheduled jobs, retention, health check, logs
- [`docs/stripe.md`](stripe.md) — Stripe sandbox and live setup
- [`envs/README.md`](../envs/README.md) — environment files and secrets
- [`CONTRIBUTING.md`](../CONTRIBUTING.md) — branches, commits, pull requests

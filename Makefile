ENV = local
SECRETS_DIR ?= envs/secrets
SECRETS_FILE = $(SECRETS_DIR)/$(ENV).env
export SECRETS_DIR

# Files loaded for ENV, in load order (later wins): envs/<env>.env, envs/mock.env (local and test only), then the secrets file if present.
ENV_FILES = envs/$(ENV).env $(if $(filter local test load,$(ENV)),envs/mock.env) $(wildcard $(SECRETS_FILE))
# Keys defined in those files. Compose gives shell variables precedence over --env-file, so these keys are
# unset in the child environment: file values always win. Keys no file defines (CI secrets) pass through.
ENV_FILE_KEYS = $(shell sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' $(ENV_FILES))

# Recursive (=) so that a target-specific ENV (see test) applies.
COMPOSE = env $(addprefix -u ,$(ENV_FILE_KEYS)) docker compose -f compose.yaml -f compose.$(ENV).yaml \
	$(addprefix --env-file ,$(ENV_FILES))

# One-off app container without starting the whole stack (postgres and redis come up as dependencies).
RUN = $(COMPOSE) run --rm app

.DEFAULT_GOAL := help
.PHONY: help check-env config build up down rebuild ps logs sh console db-prepare seed api-key stripe-event test lint lint-staged fmt annotate hooks seed-volume bench profile load terraform-validate terraform-fmt

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

CONFIG_FLAGS ?= -q
config: ## Validate compose files for ENV
	$(COMPOSE) config $(CONFIG_FLAGS)

check-env: ## Check that env file values beat shell variables and mock keys stay out of staging and production
	sh test/scripts/env_precedence.sh
	sh test/scripts/mock_keys_isolation.sh

build: ## Build the app image
	$(COMPOSE) build

up: ## Start services in the background (app on http://localhost:3100)
	$(COMPOSE) up -d

down: ## Stop services
	$(COMPOSE) down

# Destroys the local data (database, Redis): refuses to run without CONFIRM=yes and outside local.
rebuild: ## Rebuild the local stack from scratch, DELETES local data: make rebuild CONFIRM=yes
	@test "$(ENV)" = local || { echo "rebuild: only for ENV=local" >&2; exit 1; }
	@test "$(CONFIRM)" = yes || { echo "rebuild: deletes the local database and Redis data; run: make rebuild CONFIRM=yes" >&2; exit 1; }
	$(COMPOSE) down --volumes --remove-orphans
	$(COMPOSE) build --pull --no-cache
	$(COMPOSE) up -d --wait
	$(RUN) bin/rails db:seed

ps: ## List services
	$(COMPOSE) ps

logs: ## Follow service logs
	$(COMPOSE) logs -f

sh: ## Open a shell in the app container
	$(COMPOSE) exec app sh

console: ## Open a Rails console in the app container
	$(COMPOSE) exec app bin/rails console

db-prepare: ## Create and migrate the database
	$(RUN) bin/rails db:prepare

seed: ## Load seed data
	$(RUN) bin/rails db:seed

# Single-quotes a value for the shell inside the recipe.
shell-quote = '$(subst ','\'',$(1))'

api-key: ## Create an API key: make api-key ORG=<organization slug> [NAME=<key name>] (prints it once)
	$(RUN) bin/rails api_keys:create ORG=$(call shell-quote,$(ORG)) $(if $(NAME),NAME=$(call shell-quote,$(NAME)))

stripe-event: ## Send a signed Stripe event to the running app: make stripe-event TYPE=checkout.session.completed ORG=<organization slug> [STATUS=<subscription status>]
	$(RUN) bin/rails stripe:event TYPE=$(call shell-quote,$(TYPE)) ORG=$(call shell-quote,$(ORG)) $(if $(STATUS),STATUS=$(call shell-quote,$(STATUS)))

test: ENV = test
test: ## Run tests in the test stack (database querydock_test)
	$(RUN) sh -c 'bin/rails tailwindcss:build db:prepare && bin/rails test && { [ ! -d test/system ] || SYSTEM_TESTS=1 bin/rails test:system; }'

lint: ## Run linters and static analysis (RuboCop, ERB, i18n, Brakeman, bundler-audit, database_consistency)
	$(RUN) sh -c 'bundle exec rubocop && bundle exec erb_lint --lint-all && bundle exec i18n-tasks health && bundle exec brakeman --no-pager -q && bundle exec bundler-audit check --update && bin/rails db:prepare && bundle exec database_consistency'

lint-staged: ## RuboCop on FILES (used by the pre-commit hook)
	$(RUN) bundle exec rubocop $(FILES)

fmt: ## Format code (RuboCop autocorrect, ERB, i18n files)
	$(RUN) sh -c 'bundle exec rubocop -A; bundle exec erb_lint --lint-all -a; bundle exec i18n-tasks normalize'

annotate: ## Annotate models, fixtures and routes with schema comments
	$(RUN) sh -c 'bin/rails db:prepare && bundle exec annotaterb models && bundle exec annotaterb routes'

hooks: ## Install the git pre-commit hook (RuboCop on staged files + make lint)
	git config core.hooksPath .githooks

# Performance (ADR 0039, docs/performance.md). Results land in tmp/perf/ (git-ignored).
ROWS ?= 2000000
RATE ?= 200
DURATION ?= 60s
PROFILE_N ?= 500

seed-volume: ## Load-test data: make seed-volume [ROWS=2000000] audit_events and searches for the load-test organization (idempotent)
	$(RUN) bin/rails perf:seed_volume ROWS=$(ROWS)

bench: ## Benchmarks (benchmark-ips) and EXPLAIN ANALYZE of the heavy queries; writes tmp/perf/bench.txt (run seed-volume first)
	mkdir -p tmp/perf
	$(RUN) bin/rails runner perf/bench.rb

profile: ## CPU (stackprof) and memory profiles of N searches: make profile [PROFILE_N=500]; writes tmp/perf/
	mkdir -p tmp/perf
	$(RUN) env PROFILE_N=$(PROFILE_N) bin/rails runner perf/profile.rb

# Compose and k6 read RATE, DURATION, WEB_CONCURRENCY and RAILS_MAX_THREADS from the environment (make exports command-line variables).
load: ENV = load
load: export RATE := $(RATE)
load: export DURATION := $(DURATION)
load: ## k6 against the prod image: make load [RATE=200 DURATION=60s WEB_CONCURRENCY=2 RAILS_MAX_THREADS=5]; the stack stays up (make down ENV=load)
	mkdir -p tmp/perf
	$(COMPOSE) up -d --build --wait app worker
	$(COMPOSE) exec -T app bin/rails perf:load_org KEYS=20 > tmp/perf/keys.raw
	sed -n 's/^KEY=//p' tmp/perf/keys.raw > tmp/perf/keys.txt && test -s tmp/perf/keys.txt
	{ echo "== before the run"; docker stats --no-stream $$($(COMPOSE) ps -q); } > tmp/perf/docker_stats.txt
	rc=0; $(COMPOSE) run --rm --no-deps -T k6 run /scripts/search.js || rc=$$?; \
	{ echo; echo "== after the run"; docker stats --no-stream $$($(COMPOSE) ps -q); } >> tmp/perf/docker_stats.txt; \
	cat tmp/perf/load.txt; exit $$rc

# Infrastructure as code (ADR 0041). Validate only: nothing here plans or applies, and no AWS credentials are needed.
TERRAFORM_IMAGE ?= hashicorp/terraform:1.14
TERRAFORM = docker run --rm -v "$(CURDIR):/workspace" -w /workspace/infra/terraform --entrypoint sh $(TERRAFORM_IMAGE) -c

terraform-validate: ## Check formatting and validate infra/terraform (pinned hashicorp/terraform image, no backend, no credentials)
	$(TERRAFORM) 'terraform fmt -check -recursive && terraform init -backend=false -input=false && terraform validate'

terraform-fmt: ## Format infra/terraform
	$(TERRAFORM) 'terraform fmt -recursive'

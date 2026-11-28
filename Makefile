ENV = local
SECRETS_DIR ?= envs/secrets
SECRETS_FILE = $(SECRETS_DIR)/$(ENV).env
export SECRETS_DIR

# Recursive (=) so that a target-specific ENV (see test) applies. Later --env-file wins: envs/<env>.env, then envs/mock.env (local and test only), then secrets.
COMPOSE = docker compose -f compose.yaml -f compose.$(ENV).yaml \
	--env-file envs/$(ENV).env \
	$(if $(filter local test,$(ENV)),--env-file envs/mock.env) \
	$(if $(wildcard $(SECRETS_FILE)),--env-file $(SECRETS_FILE))

# One-off app container without starting the whole stack (postgres and redis come up as dependencies).
RUN = $(COMPOSE) run --rm app

.DEFAULT_GOAL := help
.PHONY: help config build up down ps logs sh console db-prepare seed test lint lint-staged fmt annotate hooks

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

config: ## Validate compose files for ENV
	$(COMPOSE) config -q

build: ## Build the app image
	$(COMPOSE) build

up: ## Start services in the background (app on http://localhost:3100)
	$(COMPOSE) up -d

down: ## Stop services
	$(COMPOSE) down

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

#!/bin/sh
# Env files must beat shell variables for the keys they define; shell variables still fill the keys
# no file defines (CI secrets). Run through `make check-env`, which CI also runs.
set -eu

env_name=staging
file_value=$(sed -n 's/^DB_NAME=//p' "envs/${env_name}.env")
[ -n "$file_value" ] || { echo "DB_NAME missing from the ${env_name} env file" >&2; exit 1; }

# An empty secrets directory: a developer's own secrets file must not affect the check.
SECRETS_DIR=$(mktemp -d)
export SECRETS_DIR

rendered=$(
  DB_NAME=wrong \
  DB_HOST=shell-only-db-host \
  SECRET_KEY_BASE=dummy DB_USER=dummy DB_PASSWORD=dummy REDIS_URL=redis://dummy:6379/0 \
  STRIPE_API_KEY=dummy STRIPE_WEBHOOK_SECRET=dummy \
  make --no-print-directory config ENV="$env_name" CONFIG_FLAGS=
)

echo "$rendered" | grep -q "DB_NAME: ${file_value}$" || { echo "FAIL: shell DB_NAME overrode the file value" >&2; exit 1; }
if echo "$rendered" | grep -q "DB_NAME: wrong"; then echo "FAIL: shell DB_NAME leaked" >&2; exit 1; fi
echo "$rendered" | grep -q "DB_HOST: shell-only-db-host$" || { echo "FAIL: shell-only key did not pass through" >&2; exit 1; }
echo "env precedence OK"

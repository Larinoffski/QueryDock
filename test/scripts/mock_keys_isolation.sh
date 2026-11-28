#!/bin/sh
# The mocked keys (ADR 0016, 0038) are for local and test only: no variable name from the mock keys
# file and none of its values may appear in the staging or production env files. Run through
# `make check-env`, which CI also runs.
set -eu

mock_file="envs/mock.env"
status=0

# Variable names defined in the mock keys file.
names=$(sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' "$mock_file")
[ -n "$names" ] || { echo "no variables found in the mock keys file" >&2; exit 1; }

for env_name in staging production; do
  target="envs/${env_name}.env"
  for name in $names; do
    if grep -q "^${name}=" "$target"; then
      echo "FAIL: ${name} (a mock key) is set in ${target}" >&2
      status=1
    fi
    # The value itself, as the whole value of any variable (long values only: short ones such as
    # "mock" are ordinary words; their names are checked above).
    value=$(sed -n "s/^${name}=//p" "$mock_file")
    if [ "${#value}" -ge 16 ] && awk -v v="$value" '{ sub(/^[^=]*=/, "") } $0 == v { found = 1 } END { exit !found }' "$target"; then
      echo "FAIL: the mock value of ${name} appears in ${target}" >&2
      status=1
    fi
  done
done

[ "$status" -eq 0 ] && echo "mock keys isolation OK"
exit "$status"

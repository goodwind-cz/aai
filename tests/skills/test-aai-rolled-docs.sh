#!/usr/bin/env bash
# Executes the repository documentation assertions in the normal skill suite.
set -euo pipefail

case "$0" in */*) suite_dir="${0%/*}" ;; *) suite_dir=. ;; esac
test_file="$suite_dir/lib/rolled-docs.test.mjs"
if [[ $# -eq 1 && "$1" =~ ^TEST-[0-9]+$ ]]; then
  id="$1"
  output="$(node --test --test-reporter=tap --test-name-pattern "^$id " "$test_file")" \
    || { printf '%s\n' "$output" >&2; exit 1; }
  printf '%s\n' "$output"
  if ! grep -q "^ok 1 - $id " <<< "$output" || ! grep -qxF '# pass 1' <<< "$output"; then
    printf 'FAIL: expected one passing case for %s\n' "$id" >&2
    exit 1
  fi
  exit 0
fi
exec node --test "$@" "$test_file"

#!/usr/bin/env bash
# Executes the repository documentation assertions in the normal skill suite.
set -euo pipefail

case "$0" in */*) suite_dir="${0%/*}" ;; *) suite_dir=. ;; esac
exec node --test "$suite_dir/lib/rolled-docs.test.mjs" "$@"

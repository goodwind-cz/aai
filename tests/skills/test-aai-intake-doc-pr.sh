#!/usr/bin/env bash
set -euo pipefail
SUITE_DIR="$(dirname "${BASH_SOURCE[0]}")"
node --test "$SUITE_DIR/lib/intake-doc-pr.test.mjs"

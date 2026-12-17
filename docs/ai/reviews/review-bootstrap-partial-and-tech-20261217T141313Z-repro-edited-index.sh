#!/usr/bin/env bash
# Repro for review-bootstrap-partial-and-tech-20261217T141313Z BLOCKING B1.
# The new docs (docs/product/bootstrap.md, CHANGELOG.md, docs/USER_GUIDE.md) promise that a hand-edited
# skills.local/README.md index "is kept and listed like any other unmarked file". For an index in the CURRENT
# layout (the one this generator writes today) that promise does not hold: its heading "# AAI Dynamic Skills (Codex)"
# matches MANAGED_MARKS ('AAI Dynamic Skills'), so conflictPaths never asks isGeneratedIndex and the run overwrites
# the edit with exit 0 -- with or without the marker line.
# Usage: bash <this file> [repo-root]   (exit 1 = defect reproduced, exit 0 = fixed)
set -euo pipefail
REPO="${1:-$(cd "$(dirname "$0")/../../.." && pwd)}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/aai-review-repro.XXXXXX")"
trap 'rm -rf "${TMP:?}"' EXIT
cd "$TMP"
printf '{"name":"x","scripts":{"test":"node --test"}}\n' > package.json
# first run writes the current-layout index
env -u AAI_ROLE node "$REPO/.aai/scripts/aai-bootstrap.mjs" "$TMP" > /dev/null 2>&1 || true
idx="$TMP/.codex/skills.local/README.md"
[[ -f "$idx" ]] || { echo "setup failed: no index written"; exit 2; }
reproduced=0
for variant in with-marker without-marker; do
  if [[ "$variant" == without-marker ]]; then
    grep -v 'AAI-DYNAMIC-FILE:START' "$idx" > "$idx.new"; mv "$idx.new" "$idx"
  fi
  printf 'MY OWN NOTE - keep me\n' >> "$idx"
  rc=0; env -u AAI_ROLE node "$REPO/.aai/scripts/aai-bootstrap.mjs" "$TMP" > "$TMP/out.txt" 2> "$TMP/err.txt" || rc=$?
  if grep -qF 'MY OWN NOTE - keep me' "$idx"; then
    echo "$variant: edit kept (exit $rc)"
  else
    echo "$variant: DEFECT - hand edit overwritten, exit $rc, Not written block: $(grep -c 'Not written' "$TMP/out.txt" || true)"
    reproduced=1
  fi
done
exit "$reproduced"

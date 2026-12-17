#!/usr/bin/env bash
# Repro for review-bootstrap-partial-and-tech-20261217T141313Z NON-BLOCKING N1.
# After a partial write the generated manifest, both discovery indexes and the summary's "Ready-to-use commands"
# list a KEPT hand-written skill with the command bootstrap planned for it, not the one the kept file runs.
# Usage: bash <this file> [repo-root]   (exit 1 = reproduced, exit 0 = fixed)
set -euo pipefail
REPO="${1:-$(cd "$(dirname "$0")/../../.." && pwd)}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/aai-review-repro.XXXXXX")"
trap 'rm -rf "${TMP:?}"' EXIT
cd "$TMP"
mkdir -p .claude/skills/aai-test-unit
printf '{"name":"x","scripts":{"test":"node --test"}}\n' > package.json
printf 'my own unit skill: runs pytest -k smoke\n' > .claude/skills/aai-test-unit/SKILL.md
rc=0; env -u AAI_ROLE node "$REPO/.aai/scripts/aai-bootstrap.mjs" "$TMP" > out.txt 2> err.txt || rc=$?
echo "exit $rc"
hits=0
for f in .claude/skills/AAI_DYNAMIC_SKILLS.md .codex/skills.local/README.md .gemini/skills.local/README.md out.txt; do
  if grep -q 'aai-test-unit.*npm test' "$f"; then echo "$f claims aai-test-unit runs npm test"; hits=$((hits + 1)); fi
done
grep -qF 'my own unit skill' .claude/skills/aai-test-unit/SKILL.md && echo "the kept skill itself still runs pytest"
[[ "$hits" -eq 0 ]]

#!/usr/bin/env bash
# Repro for code-review finding B1 of silent-loss-in-cleanup-hooks-and-sweep.
# With core.ignoreStat=true git writes every entry of the temporary index as assume-unchanged,
# so hiddenEdits() compares nothing and merge-cleanup removes a worktree with a hidden edit.
# Runs the real engine on the merge-cleanup suite's own disposable fixture (a patched COPY of the suite).
# Usage: env -u AAI_ROLE bash repro-silent-loss-ignorestat.sh [checkout-root]
# Exit 1 while the defect is present, 0 once the worktree is kept, 2 when the setup fails.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="${1:-$HERE/../../..}"
TREE="$(cd "$TREE" && pwd)"
[[ -n "$TREE" && "$TREE" = /* && -f "$TREE/.aai/scripts/merge-cleanup.mjs" ]] || { echo "SETUP: no checkout at $TREE" >&2; exit 2; }
TMP="$(mktemp -d "${TMPDIR:-/tmp}/aai-ignorestat-repro.XXXXXX")"
[[ -n "$TMP" && "$TMP" = /* && -d "$TMP" ]] || { echo 'SETUP: no temp dir' >&2; exit 2; }
trap 'rm -rf "${TMP:?}"' EXIT
node -e '
  const fs = require("fs"); const [src, dst, here] = process.argv.slice(1);
  const t = fs.readFileSync(src, "utf8");
  const cut = t.lastIndexOf("\ncase \"$SELECTED\" in");
  const at = "ROOT=\"$HERE/../..\"\n";
  if (cut < 0 || !t.includes(at)) process.exit(2);
  const body = t.slice(0, cut).replace(at, () => "HERE=" + JSON.stringify(here) + "\n" + at);
  fs.writeFileSync(dst, body + "\n" + fs.readFileSync(0, "utf8"));
' "$TREE/tests/skills/test-aai-merge-cleanup.sh" "$TMP/suite.sh" "$TREE/tests/skills" <<'CASE'
build_world ignorestat
run git -C "$RIDE" config core.ignoreStat true
hide_edit "$RIDE" --assume-unchanged UNRELATED.txt
[[ "$(git -C "$RIDE" ls-files -v UNRELATED.txt)" == 'h UNRELATED.txt' ]] || { echo 'SETUP: flag missing' >&2; exit 2; }
run_engine apply --pr "$PR" --pid 4242
printf '%s\n' "$ENG_OUT" | grep -E 'remove-worktree|worktree_dirty|Cleanup:' || true
if [[ -e "$RIDE/UNRELATED.txt" ]]; then echo "KEPT: the worktree and the hidden edit are still there (engine exit $ENG_RC)"; exit 0; fi
echo "LOST: the ride worktree was removed with the hidden edit (engine exit $ENG_RC)"
exit 1
CASE
rc=0; bash "$TMP/suite.sh" || rc=$?
exit "$rc"

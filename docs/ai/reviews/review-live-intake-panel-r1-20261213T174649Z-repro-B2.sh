#!/usr/bin/env bash
# Repro for code review B2 (live-intake-panel r1): the test named "TEST-7725 PASS ... and
# /intake-doc serves listed documents only" claims a universal negative but asserts it with one
# made-up key (0123456789abcdef) that names no file at all. A mutant reader whose doc(key) also
# serves ANY intake-shaped working-tree file by its key -- i.e. serves unlisted documents -- still
# passes that test. The script (1) applies that mutant to a COPY of the .aai tree, (2) runs the
# TEST-7725 cases against the copy (they pass), (3) shows the same mutant serving a confirmed,
# therefore unlisted, draft. No port 7331/7332, no network (the cases use a stub gh).
# Usage: bash <this file> [<repo root holding .aai/>]  -- exits 1 when the defect is present.
set -euo pipefail
SRC="${1:-$(git -C "$(dirname "$0")" rev-parse --show-toplevel)}"
[[ -n "$SRC" && "$SRC" == /* && -f "$SRC/.aai/scripts/lib/live-intake-queue.mjs" && -f "$SRC/tests/skills/lib/live-intake-queue.test.mjs" ]] || { echo "bad source root: $SRC" >&2; exit 2; }
FX="$(mktemp -d "${TMPDIR:-/tmp}/rev-live-b2.XXXXXX")"
[[ -n "$FX" && "$FX" == /* ]] || exit 2
trap 'rm -rf "${FX:?}"' EXIT
mkdir -p "$FX/tree/tests/skills/lib"
cp -R "$SRC/.aai" "$FX/tree/.aai"
cp "$SRC/tests/skills/lib/live-intake-queue.test.mjs" "$FX/tree/tests/skills/lib/"
MOD="$FX/tree/.aai/scripts/lib/live-intake-queue.mjs"
node - "$MOD" <<'JS'
const fs = require('fs'); const file = process.argv[2];
let s = fs.readFileSync(file, 'utf8');
const anchor = 'const entry = docs.get(key);';
if (!s.includes(anchor)) { console.error('anchor missing'); process.exit(2); }
s = s.replace(anchor, () => 'const entry = docs.get(key) || anyIntakeDoc(key);');
s += `
// MUTANT (review B2): serve any intake-shaped working-tree file whose key matches, listed or not.
function anyIntakeDoc(key) {
  const root = process.env.B2_ROOT || process.cwd();
  for (const dir of ['docs/issues', 'docs/rfc', 'docs/requirements']) {
    let names = []; try { names = fs.readdirSync(path.join(root, dir)); } catch {}
    for (const name of names) { const rel = dir + '/' + name; if (intakeShape(rel) && docKey(null, rel) === key) return { ref: null, path: rel }; }
  }
  return null;
}
`;
fs.writeFileSync(file, s);
JS
rc=0; (cd "$FX/tree" && env -u AAI_ROLE node --test --test-name-pattern TEST-7725 tests/skills/lib/live-intake-queue.test.mjs > "$FX/t.log" 2>&1) || rc=$?
echo "TEST-7725 against the mutant: rc=$rc ($(grep -E '^# (pass|fail) ' "$FX/t.log" | tr '\n' ' '))"
# The mutant does serve an unlisted document: a confirmed draft is not in scope_pending, yet its key answers.
mkdir -p "$FX/fx/docs/issues"
printf -- '---\nid: done\ntype: change\n---\n# done\n\n## Confirmed Scope\nConfirmed by: owner, 2026-12-13\n\nUNLISTED-BODY\n' > "$FX/fx/docs/issues/CHANGE-DRAFT-scope-done.md"
served="$(cd "$FX/fx" && B2_ROOT="$FX/fx" node --input-type=module -e '
import crypto from "node:crypto";
const { createIntakeQueue } = await import(process.argv[1]);
const q = createIntakeQueue({ root: process.cwd(), readPrs: false });
const s = q.read();
const rel = "docs/issues/CHANGE-DRAFT-scope-done.md";
const key = crypto.createHash("sha256").update("\0" + rel).digest("hex").slice(0, 16);
const listed = s.scope_pending.some(i => i.path === rel) || s.stranded.some(i => i.path === rel);
const doc = q.doc(key);
console.log("listed=" + listed + " served=" + Boolean(doc && /UNLISTED-BODY/.test(doc.text)));
' "$MOD")"
echo "mutant on an unlisted confirmed draft: $served"
if [[ "$rc" == 0 && "$served" == "listed=false served=true" ]]; then
  echo "DEFECT B2 present: the mutant serves an unlisted document and TEST-7725 ('serves listed documents only') still passes"
  exit 1
fi
echo "B2 not reproduced"

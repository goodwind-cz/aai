#!/usr/bin/env bash
# Repro for review-tests-audit-first-batch: each pair below holds two DIFFERENT
# tests that the duplicate rule still reports as identical, except "missed",
# a real duplicate that it does not report.
# Usage: repro.sh <repo root> B1|B2|NB2|NB3   (exit 1 = defect present, 0 = gone, 2 = usage)
set -euo pipefail
[[ $# -eq 2 && -f "$1/.aai/scripts/lib/tests-audit-core.mjs" ]] || { echo "usage: repro.sh <repo root> B1|B2|NB2|NB3" >&2; exit 2; }
FX="$(mktemp -d "${TMPDIR:-/tmp}/dup-repro.XXXXXX")"
trap 'rm -rf "${FX:?}"' EXIT
FX="$FX" node --input-type=module - "$1" "$2" <<'JS'
import fs from 'node:fs'; import path from 'node:path'; import { pathToFileURL } from 'node:url';
const [root, which] = process.argv.slice(2);
const { scan } = await import(pathToFileURL(path.resolve(root, '.aai/scripts/lib/tests-audit-core.mjs')));
const pair = (f) => [1, 2].map(f);
const cases = {
  B1: {
    'id in a continued pipe': pair((i) => ['', `  local rc=0\n  echo "PASS TEST-${i}" \\\n    | node tool.mjs || rc=$?\n  [ "$rc" -eq 0 ]\n  log_pass "ok"`]),
    'id in a piped group': pair((i) => ['', `  local rc=0\n  {\n    echo "PASS TEST-${i}"\n    echo "INFO: done"\n  } | node tool.mjs || rc=$?\n  [ "$rc" -eq 0 ]`]),
    'id in a group written to a file': pair((i) => ['', `  local f=out\n  {\n    echo "FAIL TEST-${i}"\n    echo "INFO: done"\n  } > "$f"\n  node tool.mjs "$f"`]),
  },
  B2: {
    'value read in arithmetic': pair((i) => [`LIMIT=${i}00`, '  local n\n  n=$(wc -l < FILE)\n  (( n <= LIMIT )) || return 1\n  log_pass "ok"']),
    'name used as a word in a local line': pair((i) => [`TOOL=t${i}.mjs`, '  local n=$(grep -c TOOL README)\n  node "$TOOL"\n  [ "$n" -le 5 ]\n  log_pass "ok"']),
    'value given by := default': pair((i) => [`: "\${GATE_FILE:=g${i}.md}"`, '  local n\n  n=$(wc -l < "$GATE_FILE")\n  [ "$n" -le 5 ]\n  log_pass "ok"']),
  },
  NB2: { 'same-named suite helper with another body': pair((i) => [`run_tool() {\n  node "tool${i}.mjs" "$@"\n}`, '  local out\n  out="$(run_tool a)"\n  [ "$out" = ok ]\n  log_pass "ok"']) },
  NB3: { 'missed': pair((i) => [`TOOL=tool.mjs # don't rename\nOTHER=${i}`, '  local out\n  out="$(node "$TOOL")"\n  [ "$out" = ok ]\n  log_pass "ok"']) },
};
if (!cases[which]) process.exit(2);
let bad = 0;
Object.entries(cases[which]).forEach(([name, suites], c) => {
  const dir = path.join(process.env.FX, String(c), 'tests/skills'); fs.mkdirSync(dir, { recursive: true });
  suites.forEach(([head, body], i) => fs.writeFileSync(path.join(dir, `test-aai-p${i}.sh`), `#!/usr/bin/env bash\n${head}\ntest_00${i + 1}_x() {\n${body}\n}\ntest_00${i + 1}_x\n`));
  const hit = scan(path.join(process.env.FX, String(c)), {}).findings.some((f) => f.class === 'duplicate');
  const wrong = which === 'NB3' ? !hit : hit;
  if (wrong) bad += 1;
  console.log(`${wrong ? 'DEFECT' : 'ok'}: ${name}: ${hit ? 'reported as duplicate' : 'not reported'}`);
});
process.exit(bad ? 1 : 0);
JS

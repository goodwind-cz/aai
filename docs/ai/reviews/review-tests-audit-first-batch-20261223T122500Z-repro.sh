#!/usr/bin/env bash
# Repro for review-tests-audit-first-batch round 2: each pair holds two
# DIFFERENT tests that the duplicate rule still reports as identical.
# Usage: repro.sh <repo root> B1|B2|NB1|NB2   (exit 1 = defect present, 0 = gone, 2 = usage)
set -euo pipefail
[[ $# -eq 2 && -f "$1/.aai/scripts/lib/tests-audit-core.mjs" ]] || { echo "usage: repro.sh <repo root> B1|B2|NB1|NB2" >&2; exit 2; }
FX="$(mktemp -d "${TMPDIR:-/tmp}/dup-repro.XXXXXX")"
trap 'rm -rf "${FX:?}"' EXIT
FX="$FX" node --input-type=module - "$1" "$2" <<'JS'
import fs from 'node:fs'; import path from 'node:path'; import { pathToFileURL } from 'node:url';
const [root, which] = process.argv.slice(2);
const { scan } = await import(pathToFileURL(path.resolve(root, '.aai/scripts/lib/tests-audit-core.mjs')));
const tail = '\n  local rc=0\n  [ "$rc" -eq 0 ] || return 1\n  log_pass "ok"';
const cases = {
  B1: {
    'id in a one-line substitution': (i) => ['', `  out="$(echo "INFO: x"; echo "FAIL TEST-${i}")"\n  node tool.mjs "$out"`],
    'id in a one-line process substitution': (i) => ['', `  node tool.mjs <(true; echo "PASS TEST-${i}")`],
    'id in a quoted argument': (i) => ['', `  add_suite foo 'true || log_fail "TEST-${i} x"'`],
  },
  B2: {
    'path under a mktemp directory': (i) => [`F="$(mktemp -d)/case${i}.json"`, '  node tool.mjs "$F"'],
    'assignment after local on one line': (i) => [`setup() {\n  local d; TOOL=t${i}.mjs\n}`, '  node "$TOOL"'],
    'quoted export': (i) => [`export "TOOL=t${i}.mjs"`, '  node "$TOOL"'],
    'hash inside a nested quote': (i) => [`T="$(grep "x # g${i}" f)"`, '  node tool.mjs "$T"'],
  },
  NB1: { 'same helper text over another TOOL': (i) => [`TOOL=t${i}.mjs\nrun_tool() {\n  node "$TOOL" "$@"\n}`, '  out="$(run_tool --help)"\n  [ "$out" = ok ]'] },
  NB2: { 'suite value from a heredoc': (i) => [`EXP="$(cat <<'EOF'\nvalue ${i}\nEOF\n)"`, '  node tool.mjs "$EXP"'] },
};
if (!cases[which]) process.exit(2);
let bad = 0;
Object.entries(cases[which]).forEach(([name, f], c) => {
  const top = path.join(process.env.FX, String(c)); const dir = path.join(top, 'tests/skills'); fs.mkdirSync(dir, { recursive: true });
  for (const i of [1, 2]) { const [head, body] = f(i); fs.writeFileSync(path.join(dir, `test-aai-p${i}.sh`), `#!/usr/bin/env bash\n${head}\ntest_00${i}_x() {\n${body}${tail}\n}\ntest_00${i}_x\n`); }
  const hit = scan(top, {}).findings.some((x) => x.class === 'duplicate');
  if (hit) bad += 1;
  console.log(`${hit ? 'DEFECT' : 'ok'}: ${name}: ${hit ? 'reported as duplicate' : 'not reported'}`);
});
process.exit(bad ? 1 : 0);
JS

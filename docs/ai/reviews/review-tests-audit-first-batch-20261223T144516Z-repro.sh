#!/usr/bin/env bash
# Repro for review-tests-audit-first-batch round 3: each pair holds two
# DIFFERENT tests in a form that D5 lists, still reported as identical.
# Usage: repro.sh <repo root> B1|B2|NB1   (exit 1 = defect present, 0 = gone, 2 = usage)
set -euo pipefail
[[ $# -eq 2 && -f "$1/.aai/scripts/tests-audit.mjs" ]] || { echo "usage: repro.sh <repo root> B1|B2|NB1" >&2; exit 2; }
FX="$(mktemp -d "${TMPDIR:-/tmp}/dup-repro.XXXXXX")"
trap 'rm -rf "${FX:?}"' EXIT
FX="$FX" node --input-type=module - "$1" "$2" <<'JS'
import fs from 'node:fs'; import path from 'node:path'; import { pathToFileURL } from 'node:url';
const [root, which] = process.argv.slice(2);
const { scan } = await import(pathToFileURL(path.resolve(root, '.aai/scripts/lib/tests-audit-core.mjs')));
const tail = '\n  local rc=0\n  [ "$rc" -eq 0 ] || return 1\n  log_pass "ok"';
const cases = {
  B1: {
    'id on a # line of a quoted argument': (i) => ['', `  node tool.mjs '\n# TEST-${i} title\n'`],
    'id on a # line of a quoted program': (i) => ['', `  node -e 'parse(String.raw\`\n# TEST-${i} title\n\`)'`],
    'other text on a # line of a quoted argument': (i) => ['', `  node tool.mjs "\n### MODIFIED REQ-${i}\n"`],
  },
  B2: {
    'export "NAME=value" with a # in the value': (i) => [`export "T=build #${i}"`, '  node tool.mjs "$T"'],
    'export "NAME=value" over two lines': (i) => [`export "T=a\n${i}"`, '  node tool.mjs "$T"'],
    'NAME[i]=value with an append index': (i) => [`T=()\nT[\${#T[@]}]=a${i}.mjs`, '  node "${T[0]}"'],
    'name in (( )) after an inner ))': (i) => [`LIMIT=${i}00`, '  local n=5\n  (( ((n)) <= LIMIT-1 ))'],
  },
  NB1: {
    'exec to a file after &&': (i) => ['', `  mkdir -p d && exec > d/f\n  echo "PASS TEST-${i}"`],
    'heredoc with <<\\EOF': (i) => ['', `  node tool.mjs <<\\EOF\nok TEST-${i}\nEOF`],
    'heredoc on a line with (( ))': (i) => ['', `  node tool.mjs $((1+1)) <<EOF\nok TEST-${i}\nEOF`],
    'name in (( )) over two lines': (i) => [`LIMIT=${i}00`, '  local n=5\n  (( n >= 1 &&\n     n <= LIMIT-1 ))'],
    'printf -v with a quoted name': (i) => [`printf -v "T" %s a${i}.mjs`, '  node "$T"'],
    'escaped space before #': (i) => [`T=build\\ #${i}`, '  node tool.mjs "$T"'],
  },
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

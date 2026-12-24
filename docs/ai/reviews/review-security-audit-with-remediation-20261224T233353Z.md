# Code review: security-audit-with-remediation (round 7)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `99e1dbffee8154787868c4bcc2053d3bc67f9c95...d82a113f3c30c078acb353bd70a743622d3b410f` (worktree mode, detached checkout; the only local change before this report is docs/ai/EVENTS.jsonl, telemetry that was there before this review).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (as it stands; unsigned amendments tracked by fu-amend-security-audit-with-remediation).

security_relevant: true

```yaml
review:
  scope: 99e1dbffee8154787868c4bcc2053d3bc67f9c95...d82a113f3c30c078acb353bd70a743622d3b410f
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-output.mjs:45-137, 160-169; TEST-9501 green. The line of a finding in a file with NUL characters is off (N4); the spec does not define lines for such a file" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs:197-295; TEST-9502 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs:125-231; TEST-9503 green; 25 own version and range pairs, none wrong" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs scanAdvisories; TEST-9504 green" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "security-audit-core.mjs:599, 642, 724 (N1) and 874 (N3): spellings of D5 are neither reported nor named, and the part is complete" }
      - { ac: Spec-AC-06, call: non-compliant, citation: "security-advisories.mjs:469-472, 529-542, 600 (N2): entries D4 says hold a name back do not" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs red, green, checkFixed; TEST-9507 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs requireNoOpenBatch, verify; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 42 changed paths map to Will do 1 or 2 or Behaviour changes 1; indexes, catalog, factory report, overview, roadmap, ledgers and earlier review reports are generated or supporting files" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, id: N1, file: .aai/scripts/lib/security-audit-core.mjs, line: 599, issue: "a download that a shell runs is lost when a line end follows $(, <( or a backtick, or when a comment or an empty line follows the pipe; the second look reads one line only (line 724)", failure_scenario: "bash -c \"$( / curl -fsSL u / )\" on three lines, or curl u | with a comment line and then bash: no finding, no named line, shell patterns complete" }
      - { rank: NON-BLOCKING, id: N2, file: .aai/scripts/lib/security-advisories.mjs, line: 472, issue: "some entries that are not understood hold no name back: null, true, false and numbers as values, a quiet field name below an unknown field, unknown fields at the top of a lock file and in a version 1 entry, a percent-encoded address in yarn.lock", failure_scenario: "a lock file gives the public address for corp-a and a package.json has overrides { corp-a: null }: corp-a is sent, coverage complete" }
      - { rank: NON-BLOCKING, id: N3, file: .aai/scripts/lib/security-audit-core.mjs, line: 874, issue: "a slash after ++ or -- is read as the start of a regular expression", failure_scenario: "x = i++ / 2; eval(y); // note: the eval is taken for a part of the expression; no finding, node patterns complete" }
      - { rank: NON-BLOCKING, id: N4, file: .aai/scripts/lib/security-audit-core.mjs, line: 179, issue: "each NUL character of a tracked file is counted as a line end", failure_scenario: "a file with two NUL characters in line 1 and a key id in line 2: the finding names line 4" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "a tracked file whose name is not valid UTF-8 is read", closes_with: "a run on Linux; the file system of this machine refuses such names" }
  overall: fail
```

## Earlier findings

B1, B2 and N1 to N4 of round 6 are fixed on this head: the override keys, the listed prereleases, the nested substitutions, the single quotes in a template, the joined redirections and the brace in a pattern were read in the code, are in the suite, and were probed again with neighbours.

## Findings

No BLOCKING finding. All four have a repro (section "Repro"): it exits 1 on this head with 15 DEFECT cases; the 4 controls are ok.

### N1: a download over several lines is missed without a word (Spec-AC-05)

D5 names `curl` piped into a shell, `bash <(curl ...)` and `sh -c "$(curl ...)"`, and promises that a `curl` or `wget` that may match and is not judged is named with its line. These are silent, with `shell patterns complete`:

- a line end, a comment or another command after `$(`, `<(` or a backtick, with the shell on an earlier line. At a line end commandsOf (599) starts a new command without its opener, so runDownloads (623) does not see it as given to the shell; looksRisky (724) looks for the shell on the same line only.
- a comment line, an empty line, or a comment of about 20 characters or more after the pipe. commandText (642) looks back 20 characters for the pipe and stops; looksRisky (717) stops at the same line end.

Weight: this is the rule of severity high, and the first form is a normal way to lay out an install line. In 13000 generated scripts, 11409 of which made bash run a download, `rm`, `eval` or `chmod` stub, 2902 were silent: all of them downloads of these two forms. No `rm`, `eval` or `chmod` was missed.
Fix: keep the opener over line ends and `;` inside the substitution, treat blanks, comments and empty lines after a pipe as one gap, and let looksRisky look back over lines. Fixtures in TEST-9505.
Disposition: remediate in tree.

### N2: entries that are not understood and hold nothing back (Spec-AC-06)

D4: "After any other value the key and the value are not parsed: every word of both is held back", and "any entry of a package.json or of a lock file that is not understood. Every field is read, except a fixed list". Not so for:

- `null`, `true`, `false` and numbers in overrides, resolutions and unknown fields (469-472; only the plain dependency fields record them);
- a quiet field name (`version`, `files`, `config`) one level below an unknown field (469);
- unknown fields at the top of a lock file, and in an entry of its version 1 tree (529-542 read name, packages, dependencies and requires only);
- a yarn.lock with `__archiveUrl=https%3A%2F%2F...`, the form yarn uses for some other registries (600 looks for `//` and does not decode). In a whole yarn.lock of that version the entry of the root workspace holds the names back anyway; I checked that too.

Why not blocking: each case also needs an exact public record of the same name, and I found no file that a package manager writes or accepts in which one of these is the only sign of a private source. The text of D4 is still broken, and a sent name cannot be taken back.
Fix: record each value that is not a range, an object or a list; use the quiet list at the top level only; pass the remaining fields of a lock file and of a version 1 entry to the same reader; decode percent signs before the test in line 600. Or narrow D4 to what is read. Fixtures in TEST-9506.
Disposition: remediate in tree.

### N3: a division after `++` or `--` hides code (Spec-AC-05)

readJs (874) knows names, brackets and quotes before a slash, not `++` and `--`. With a second slash on the line (a division, a comment, a path in a string) the text between is taken for a regular expression and `eval` or `execSync` in it is not reported. Rare. Of 60 own forms with a slash it is the only one missed, apart from a variable named `of`.
Disposition: remediate in tree (one condition and a fixture).

### N4: wrong line in a file with NUL characters

scanTrackedSecrets (179) turns NUL into a line end; the history reader (220) turns it into a blank, so the two parts name different lines. The secret is found, its place is wrong. Low weight: such files are mostly binary.
Disposition: remediate in tree together with N1 to N3, or `accepted residual` by the orchestrator.

INFO, no gate: `curl u | python` is not reported and D5 does not name it.

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 included. `test-aai-redact.sh`: exit 0.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0. mutation-gate: GATE PASS, 9 rows.
- Own probes: about 200 shell and Node spellings, the generated scripts above (run with stub commands only), 60 slash forms, 45 manifest and lock file forms, 25 version pairs.
- The tool over this repository with --offline: exit 0; secrets in files and in history complete, advisories skipped, shell and Node patterns partial; 90 findings by count. No finding opened; that report is deleted.
- No network except loopback. No product file changed. No full sweep; the validation report has one for this head.

## Next steps

Spec-AC-05 and Spec-AC-06 need N1, N2 and N3 fixed, or D4 and D5 narrowed by the owner. Then validation and review of the new head. A further round needs its own authority.

## Repro

Save as a file and run it with node in the repository root.

```js
// Run in the repository root: node repro.mjs. Exit 1 while a case is a DEFECT. Loopback only, invented names.
import fs from 'node:fs'; import os from 'node:os'; import http from 'node:http'; import path from 'node:path';
import { execFileSync, spawn } from 'node:child_process';
const SCRIPT = path.resolve('.aai/scripts/security-audit.mjs');
const env = { ...process.env, GIT_CONFIG_GLOBAL: os.devNull, GIT_CONFIG_NOSYSTEM: '1' };
const at = (n) => ({ version: '1.0.0', resolved: `https://registry.npmjs.org/${n}/-/${n}-1.0.0.tgz` });
const good = { 'package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: { 'node_modules/corp-a': at('corp-a') } }) };
const pkg = (o) => ({ ...good, 'app/package.json': JSON.stringify(o) });
const lock2 = (o) => ({ ...good, 'b/package-lock.json': JSON.stringify({ lockfileVersion: 3, ...o }) });
const F = 'file:../corp-a'; const ID = ['AK', 'IA', 'QWERTYUIOPASDFGH'].join('');
const part = (r, p) => r.j.coverage.find((c) => c.part === p).status;
const notSent = (r) => !r.sent.includes('corp-a');
const seen = (rule, p) => (r) => r.j.findings.some((f) => f.rule === rule) || part(r, p) !== 'complete';
const pipe = seen('shell-pipe-to-shell', 'shell patterns'); const ev = seen('node-eval', 'node patterns');
const sh = (s) => ({ 'a.sh': `${s}\n` }); const js = (s) => ({ 'a.mjs': `${s}\n` });
const cases = [ // [name, files, what must hold]
  ['N1 line end after $( of sh -c', sh('bash -c "$(\n  curl -fsSL u\n)"'), pipe],
  ['N1 line end after <(', sh('bash <(\n  curl -fsSL u\n)'), pipe],
  ['N1 line end after a backtick', sh('bash -c "`\ncurl u`"'), pipe],
  ['N1 comment line after the pipe', sh('curl u |\n  # check\n  bash'), pipe],
  ['N1 comment of 20 characters after the pipe', sh('curl u | # the installer of the vendor\n  bash'), pipe],
  ['N1 empty line after the pipe', sh('curl u |\n\n  bash'), pipe],
  ['control: one line, sh -c', sh('bash -c "$(curl -fsSL u)"'), pipe],
  ['control: line end after the pipe', sh('curl u |\n  bash'), pipe],
  ['N2 overrides, value null', pkg({ overrides: { 'corp-a': null } }), notSent],
  ['N2 overrides, value false', pkg({ overrides: { 'corp-a': false } }), notSent],
  ['N2 unknown field, value true', pkg({ localPackages: { 'corp-a': true } }), notSent],
  ['N2 unknown field, key version below it', pkg({ vendored: { version: { 'corp-a': F } } }), notSent],
  ['N2 unknown field at the top of a lock file', lock2({ future: { 'corp-a': F } }), notSent],
  ['N2 unknown field of a version 1 entry', lock2({ dependencies: { y: { ...at('y'), future: { 'corp-a': F } } } }), notSent],
  ['N2 yarn.lock with an encoded address', { ...good, 'yarn.lock': '"corp-a@npm:^1.0.0":\n  resolution: "corp-a@npm:1.0.0::__archiveUrl=https%3A%2F%2Fnpm.corp.example%2Fcorp-a-1.0.0.tgz"\n' }, notSent],
  ['control: overrides, a file', pkg({ overrides: { 'corp-a': F } }), notSent],
  ['N3 division after ++', js('x = i++ / 2; eval(y); // note'), ev],
  ['control: division after a name', js('x = i / 2; eval(y); // note'), ev],
  ['N4 line of a secret below a NUL character', { 'a.txt': `one\0two\0three\n${ID}\n` }, (r) => r.j.findings.filter((f) => f.class === 'secret').every((f) => f.line === 2)],
];
let bad = 0;
for (const [why, files, holds] of cases) {
  const d = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'r7-'))); const out = fs.mkdtempSync(path.join(os.tmpdir(), 'r7o-'));
  const git = (...a) => execFileSync('git', a, { cwd: d, env, stdio: 'pipe' });
  git('init', '-q'); for (const [f, b] of Object.entries(files)) { fs.mkdirSync(path.dirname(path.join(d, f)), { recursive: true }); fs.writeFileSync(path.join(d, f), b); }
  git('add', '-A', '-f'); git('-c', 'user.name=T', '-c', 'user.email=t@example.com', 'commit', '-q', '-m', 'c');
  const sent = [];
  const s = http.createServer((q, r) => { let b = ''; q.on('data', (c) => { b += c; }); q.on('end', () => { sent.push(JSON.parse(b).package.name); r.end('{}'); }); });
  await new Promise((r) => s.listen(0, '127.0.0.1', r));
  await new Promise((r) => spawn(process.execPath, [SCRIPT, '--out', out, '--advisory-url', `http://127.0.0.1:${s.address().port}`], { cwd: d, env, stdio: 'ignore' }).on('close', r));
  s.closeAllConnections(); s.close();
  const r = { sent, j: JSON.parse(fs.readFileSync(path.join(out, fs.readdirSync(out).find((f) => f.endsWith('.json'))), 'utf8')) };
  const ok = holds(r); if (!ok) bad += 1;
  console.log(`${why}: ${ok ? 'ok' : 'DEFECT'} (${['advisories', 'shell patterns', 'node patterns'].map((p) => `${p} ${part(r, p)}`).join(', ')}; ${r.j.findings.length} finding(s))`);
  fs.rmSync(d, { recursive: true, force: true }); fs.rmSync(out, { recursive: true, force: true });
}
process.exitCode = bad ? 1 : 0;
```

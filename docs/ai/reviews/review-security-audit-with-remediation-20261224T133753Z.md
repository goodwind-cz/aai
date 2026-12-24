# Code review: security-audit-with-remediation (round 4)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `311e3dcf166ab0311d5209df9c4662f2cff4419c...2ef77b3194e30726c637faa51244246307effa04` (worktree mode, detached checkout; the only local change is docs/ai/EVENTS.jsonl, telemetry that was there before this review).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (D4 as amended by the owner decision; unsigned amendments tracked by fu-amend-security-audit-with-remediation).

security_relevant: true

```yaml
review:
  scope: 311e3dcf166ab0311d5209df9c4662f2cff4419c...2ef77b3194e30726c637faa51244246307effa04
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: non-compliant, citation: "security-advisories.mjs:290-292, 308, 373 (B1): a secret value reaches the report through a component name, a version or an image note" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs scanHistorySecrets; TEST-9502 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs versionSet, affectedOf, inRange; TEST-9503 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs:144 and coverage states; TEST-9504 green; gap N3" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "security-audit-core.mjs:426, 427, 500 (N2): a leading backslash before eval and long env or sudo options with a separate value, both named by D5, are not reported" }
      - { ac: Spec-AC-06, call: non-compliant, citation: "security-advisories.mjs:277 (B2), 340-344 (N1): names that D4 holds back are sent" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs approvedBatch, red, green, checkFixed; TEST-9507 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs requireNoOpenBatch, verify; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 38 changed paths map to Will do 1 or 2 or Behaviour changes 1; indexes, catalog, factory-report, overview, roadmap, ledgers and the earlier review reports are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/lib/security-advisories.mjs, line: 373, issue: "text of a tracked line is copied into the report as a package name, a version or an image note without asking whether the line holds a secret", failure_scenario: "a keyed credential in a file named secrets/requirements.txt is reported as credential_value, and the same report shows its value as the version of a package" }
      - { rank: BLOCKING, id: B2, file: .aai/scripts/lib/security-advisories.mjs, line: 277, issue: "any text that looks like src= or href= before a CDN address counts as a page attribute", failure_scenario: "a tracked page has const src = \"https://unpkg.com/corp-a@1.0.0/x.js\" in a script, or the same in a paragraph: corp-a is sent, coverage complete" }
      - { rank: NON-BLOCKING, id: N1, file: .aai/scripts/lib/security-advisories.mjs, line: 344, issue: "a contrary record is not seen in a version 1 lock file, where the address is in version and not in resolved", failure_scenario: "corp-a is recorded as public by a page and as git+ssh, tarball URL or file: in a version 1 lock file: it is sent, although D4 holds it back" }
      - { rank: NON-BLOCKING, id: N2, file: .aai/scripts/lib/security-audit-core.mjs, line: 426, issue: "spellings D5 names are missed", failure_scenario: "backslash eval $x; sudo --user bob rm $x; env --unset FOO rm $x; env -C d rm $x: no finding" }
      - { rank: NON-BLOCKING, id: N3, file: .aai/scripts/lib/security-advisories.mjs, line: 301, issue: "the image map is a plain object, so an inherited key counts as an entry", failure_scenario: "FROM constructor:1.2.3: a request with an empty package is sent and the image is not named as a gap; coverage complete" }
      - { rank: NON-BLOCKING, id: N4, file: .aai/scripts/lib/security-audit-core.mjs, line: 426, issue: "the sudo expression has two ways to read an option followed by an assignment, so its time doubles or more per pair", failure_scenario: "a script line with sudo and 24 times -p A=1 takes 5.6 seconds, two more pairs about four times that: a tracked file can stall the audit" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape, including last_known_affected_version_range", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "no other text of a tracked file that holds a secret reaches the report", closes_with: "a rule at one place for every name, version and note (see B1), tested over all component sources" }
  overall: fail
```

## Earlier findings

The round 3 repro was run on this head: 9 of 9 cases are ok. The turned-around rule ends that class: a private registry setting no longer matters. The round 3 non-blocking cases for `--private`, `COPY --from`, offline, moved versions and the listed shell spellings are fixed (code read, TEST-9503 to 9508 pass, own probes for the shell spellings), except what N2 names.

The validation report says that a CDN address "in text, in a script" records nothing. That holds for the spellings it tried, not for the ones in B2.

## Blocking findings

One repro covers B1, B2 and N1 with a loopback server and invented values. On this head it exits 1, 10 of 10 cases are DEFECT:
backed-by: repro docs/ai/reviews/review-security-audit-with-remediation-20261224T133753Z.md (section "Repro" at the end).

- B1 breaks Spec-AC-01 and the owner limit that no secret value is printed. It is older than this round; the earlier reviews did not catch it. Three ways:
  - The last output filter knows only `SECRET_PATTERNS`. A keyed credential (`credential_value`) has no such shape, so its value passes. In a file read as requirements the line `NAME=value` becomes package `name`, version `=value`, in the Components table and in the JSON.
  - A PyPI name is changed to lower case before the check for the shape of a secret (line 373, then 291). An AWS key id on a line of its own is then no longer recognised, and is shown in lower case in the note, on the terminal and in the report. Upper case restores it in full.
  - An image reference is quoted in a note as it stands (line 308), with user and password when it has them.
  In the first two the audit has itself reported the line as a secret in the same run. In an ordinary `requirements.txt` the pre-commit detector does not judge keyed values, so there the value is shown and nothing warns about it.
  Fix: test the raw text before it is normalised; show a version only when it reads as a version of its ecosystem, and an image only when it reads as an image reference; show nothing from a line that is a secret finding. A fixture per component source.
- B2 breaks Spec-AC-06 and this sentence of D4: "The same address in text, in a script or inside another address records nothing." The test looks only at the characters before the address, not at whether they are in a tag. The harm is small in practice, because a name in such an address is mostly public, but the rule is the one the owner chose and a sent name cannot be taken back.
  Fix: set aside comments and the contents of script and style, then read `src` and `href` only inside a tag, from its real start. This also closes the 200-character case of the validation report (NB-1).

## Non-blocking findings and recommended disposition

The orchestrator records the disposition.

- N1 remediate in tree: in a version 1 entry treat a `version` with `:` or `/` as a contrary record. The name must be recorded as public elsewhere for this to bite, so the exposure is small.
- N2 remediate in tree, or narrow the D5 sentence to the spellings that are read.
- N3 remediate in tree: `Object.hasOwn`, also for `GO_IMAGES` and `CDNJS`.
- N4 remediate in tree: do not let the option argument be an assignment, or bound the count lower.

## Information

- CHANGELOG.md:36 has a broken sentence ("OSV database; The lookup sends ...") that says the same thing twice.
- A requirements line that is neither an option nor a name (line 371) is dropped without a note.

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: all pass, TEST-9501 to TEST-9509 included. `test-aai-redact.sh`: exit 0.
- spec-lint: LINT PASS. spec-amend list --strict: unsigned amendments are tracked.
- The tool over this repository with --offline: exit 0; all local parts complete. Counts only, no finding opened, that report deleted.
- No network except loopback. No product file changed. No full sweep; the validation report has one for this head.

## Next steps

Fix B1 and B2 with fixtures in TEST-9501 and TEST-9506, take N1 to N4 with them, then validate and review the new head. A further round needs its own authority.

## Repro

Save as a file and run it with node in the repository root.

```js
// Run in the repository root: node repro.mjs. Exit 1 while a case is a DEFECT. Loopback only, invented values.
import fs from 'node:fs'; import os from 'node:os'; import http from 'node:http'; import path from 'node:path';
import { execFileSync, spawn } from 'node:child_process';
const SCRIPT = path.resolve('.aai/scripts/security-audit.mjs');
const env = { ...process.env, GIT_CONFIG_GLOBAL: os.devNull, GIT_CONFIG_NOSYSTEM: '1' };
const V = ['Xk29', 'fj3k', 'd9Qz', '71Lm'].join(''); const A = ['AK', 'IA', 'Q7ZP4MNB', '2XKD8WTR'].join('');
const U = 'https://unpkg.com/corp-a@1.0.0/x.js'; const page = { 'p.html': `<script src="${U}"></script>` };
const v1 = (version) => ({ 'package-lock.json': JSON.stringify({ lockfileVersion: 1, dependencies: { 'corp-a': { version } } }) });
const cases = [ // [name, files, value that must not be shown | null when corp-a must not be sent]
  ['B1 AWS id line in requirements.txt', { 'requirements.txt': `${A}\n` }, A],
  ['B1 keyed value in secrets/requirements.txt', { 'secrets/requirements.txt': `DB_PASSWORD=${V}\n` }, V],
  ['B1 keyed value in requirements.txt', { 'requirements.txt': `DB_PASSWORD=${V}\n` }, V],
  ['B1 image address in credentials/Dockerfile', { 'credentials/Dockerfile': `FROM https://bob:${V}@registry.example/x:1\n` }, V],
  ['B2 variable in a script', { 'p.html': `<script>\nconst src = "${U}";\n</script>` }, null],
  ['B2 text of a paragraph', { 'p.html': `<p>set src = ${U} here</p>` }, null],
  ['B2 escaped example', { 'p.html': `<pre>&lt;script src="${U}"&gt;</pre>` }, null],
  ['B3 v1 lock, git address', { ...page, ...v1('git+ssh://git@git.corp.example/corp-a.git#abc') }, null],
  ['B3 v1 lock, tarball address', { ...page, ...v1('https://npm.corp.example/corp-a.tgz') }, null],
  ['B3 v1 lock, path', { ...page, ...v1('file:../corp-a') }, null],
];
let bad = 0;
for (const [why, files, value] of cases) {
  const d = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'r4-'))); const out = fs.mkdtempSync(path.join(os.tmpdir(), 'r4o-'));
  const git = (...a) => execFileSync('git', a, { cwd: d, env, stdio: 'pipe' });
  git('init', '-q');
  for (const [f, b] of Object.entries(files)) { fs.mkdirSync(path.dirname(path.join(d, f)), { recursive: true }); fs.writeFileSync(path.join(d, f), b); }
  git('add', '-A', '-f'); git('-c', 'user.name=T', '-c', 'user.email=t@example.com', 'commit', '-q', '-m', 'c');
  const sent = []; let text = '';
  const s = http.createServer((q, r) => { let b = ''; q.on('data', (c) => { b += c; }); q.on('end', () => { sent.push(JSON.parse(b).package.name); r.end('{}'); }); });
  await new Promise((r) => s.listen(0, '127.0.0.1', r));
  await new Promise((r) => { const p = spawn(process.execPath, [SCRIPT, '--out', out, '--advisory-url', `http://127.0.0.1:${s.address().port}`], { cwd: d, env }); p.stdout.on('data', (c) => { text += c; }); p.stderr.on('data', (c) => { text += c; }); p.on('close', r); });
  s.closeAllConnections(); s.close();
  const reports = fs.readdirSync(out).map((f) => fs.readFileSync(path.join(out, f), 'utf8')); text += reports.join('');
  const secret = JSON.parse(reports.find((x) => x.startsWith('{'))).findings.filter((f) => f.class === 'secret').map((f) => f.rule);
  const defect = value ? text.toLowerCase().includes(value.toLowerCase()) : sent.includes('corp-a');
  if (defect) bad += 1;
  console.log(`${why}: ${defect ? 'DEFECT' : 'ok'}${value ? ` (${text.includes(value) ? 'value shown unchanged' : 'value shown in lower case'}; secret finding: ${secret.join() || 'none'})` : ''}`);
  fs.rmSync(d, { recursive: true, force: true }); fs.rmSync(out, { recursive: true, force: true });
}
process.exitCode = bad ? 1 : 0;
```

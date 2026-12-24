# Code review: security-audit-with-remediation (round 6)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `99e1dbffee8154787868c4bcc2053d3bc67f9c95...39ce947c893f0f1bc00954d8ca2378167a074bcc` (worktree mode, detached checkout; the only local change before this report is docs/ai/EVENTS.jsonl, telemetry that was there before this review).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (as it stands; unsigned amendments tracked by fu-amend-security-audit-with-remediation).

security_relevant: true

```yaml
review:
  scope: 99e1dbffee8154787868c4bcc2053d3bc67f9c95...39ce947c893f0f1bc00954d8ca2378167a074bcc
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-output.mjs:45-137, 160-169; TEST-9501 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs:197-295; TEST-9502 green" }
      - { ac: Spec-AC-03, call: non-compliant, citation: "security-advisories.mjs:186 (B2): a version that the advisory lists is reported as not in range" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs:132-192; TEST-9504 green" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "security-audit-core.mjs:430 (N1), 697 (N2), 545 (N3), 411 (N4): spellings D5 names are not reported and the part is complete" }
      - { ac: Spec-AC-06, call: non-compliant, citation: "security-advisories.mjs:247 (B1): a name that an override in a package.json speaks against is sent" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs:342-423; TEST-9507 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs:278-286, 425-447; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 41 changed paths map to Will do 1 or 2 or Behaviour changes 1; indexes, catalog, factory-report, overview, roadmap, ledgers and the earlier review reports are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/lib/security-advisories.mjs, line: 247, issue: "keyName takes the > of a version range in an override key for the parent>child sign, so the record against the name is filed under a wrong name", failure_scenario: "a package.json has overrides, resolutions or pnpm.overrides with the key corp-a@>=1.0.0 and the value file:../corp-a, and a lock file gives the public address for corp-a: corp-a is sent, coverage complete" }
      - { rank: BLOCKING, id: B2, file: .aai/scripts/lib/security-advisories.mjs, line: 186, issue: "an npm or action version with a prerelease never equals the same version in an advisory's version list, because the list is parsed by the Python rules", failure_scenario: "the lock file holds 1.0.0-beta.1 and the advisory lists versions [1.0.0-beta.1]: in_range no, status false-positive, reason 'the version in use is not in the affected range'" }
      - { rank: NON-BLOCKING, id: N1, file: .aai/scripts/lib/security-audit-core.mjs, line: 430, issue: "everything inside ${ } and $(( )) is blanked, also a command substitution in it (line 427 for arithmetic)", failure_scenario: "H=\"${H:-$(eval echo $x)}\" or : \"${H:=$(rm -rf $x)}\": no finding, part complete" }
      - { rank: NON-BLOCKING, id: N2, file: .aai/scripts/lib/security-audit-core.mjs, line: 697, issue: "an interpolation inside single quotes of the shell text is dropped, although JavaScript still fills it in", failure_scenario: "execSync(`rm -rf '${dir}'`): no finding, part complete; a quote in dir ends the quoting" }
      - { rank: NON-BLOCKING, id: N3, file: .aai/scripts/lib/security-audit-core.mjs, line: 545, issue: "a redirection joined to the command name is read as a part of the name", failure_scenario: "curl -s u | sh>/dev/null, or rm>/dev/null -rf $x: no finding, part complete" }
      - { rank: NON-BLOCKING, id: N4, file: .aai/scripts/lib/security-audit-core.mjs, line: 411, issue: "a { in a pattern of ${ } opens a level that bash does not have, and an expansion that never closes does not make the file unbalanced", failure_scenario: "n=${line%%{*} is valid bash; the rest of the file is blanked, an rm $x below it is not reported, part complete" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape, and how often it lists prerelease versions without a range", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "a tracked file whose name is not valid UTF-8 is read (security-audit-core.mjs:41 decodes the name before it opens the file)", closes_with: "a run on Linux; the file system of this machine refuses such names" }
  overall: fail
```

## Earlier findings

B1, N1, N4 and N5 of round 5: the code that caused them is gone or replaced (exact comparison of `resolved`, no reading of page markup, whole image form, contrary records from every package.json). N2 and N3 of round 5: the new word reader and the key blocks were read, and the round 5 spellings are in the suite, which is green. The validation report has the run of the round 5 repro (15 of 15 ok); I ran it again on this head with the same result.

## Blocking findings

backed-by: repro docs/ai/reviews/review-security-audit-with-remediation-20261224T204738Z.md (section "Repro" at the end). It exits 1 on this head: 3 B1 cases, 2 B2 cases, 3 N1, 1 N2, 2 N3 and 1 N4 case are DEFECT, the 4 controls are ok.

### B1: an override with a `>` in its key does not hold a name back

D4: "a value that is neither a range of versions nor the tag latest or next, for the name in ... overrides, resolutions or pnpm.overrides of any package.json" holds the name back. For `corp-a@>=1.0.0` keyName returns `=1.0.0`, so the record goes to a name nobody uses. `corp-a@^1.0.0` and `corp-a@<2` work; `corp-a@>1`, `x>corp-a@>=1` and `corp-a@npm:>=1.0.0` do not.
How likely: low. It needs a public record of the same name in some lock file and a private source in an override. A key with `>=` is ordinary package manager syntax, not a crafted one. I rank it as blocking because the spec names this record, this is the only guard on what leaves the machine, the coverage reads `complete`, and a sent name cannot be taken back.
Fix: take the name from the start of the last part before its `@`, and split at `>` only where a package name follows. Safer: when a key has an unclear form, record it against every name it holds. Fixture: the existing override cases of TEST-9506 with `>=`, `>` and `npm:>=` keys.

### B2: an affected prerelease version is called not affected

inRange compares the version text only for pip (`set.text`). For npm and actions it parses each listed version with `{ py: true }`: `-beta.1` becomes one opaque word that cannot be compared, `-canary.3` does not parse. No match is found, there is no range, and the answer is `no`. The report then puts the finding under "False positives and advisories that do not apply".
How likely: it needs a prerelease in use and an advisory that names it only in its version list, as reports of malicious packages can do. I rank it as blocking because the tool states the opposite of what the advisory says. D4 allows `no` only when none of the reference is affected.
Same place, same fix: `==1.0.rc1` against a listed `1.0rc1` is also `no`, and so is `^2.0.0` when the advisory has a range below 2 and also lists 2.1.0.
Fix: compare the text first for every ecosystem, parse the list by the rules of its own ecosystem, and answer `unknown` when a listed version cannot be compared or when a list stands beside the ranges of a floating reference. Fixtures in TEST-9503.

## Non-blocking findings and recommended disposition

The orchestrator records the disposition. Together N1 to N4 make Spec-AC-05 non-compliant as the spec is written, so each needs a fix or a narrower sentence in D5 and in the printed limits. None is named in the report's section "What this audit cannot see".

- N1 remediate in tree. This one has practical weight: a default value with a command substitution is a common form (30 lines in this repository's own shell files have it), and D5 says that text inside `$( )` is a command of its own.
- N2 remediate in tree. D5 names "a template with rm and an interpolation after it" without an exception, and single quotes around the value are the usual way to write it. The pipe rule already sees through them.
- N3 remediate in tree. Rare in scripts, but the miss is silent. The same holds for `chmod 2>/dev/null 777 f`, where the redirection is taken for the mode.
- N4 remediate in tree. Rare. The least that is needed: skipParam at the end of the text makes the file `partial`, as D5 says for a file that is not read to a balanced end.

INFO, no gate: `coproc NAME { rm $x; }`, `(curl u) | sh` and `chmod a+x+w f` are not reported either. D5 does not name these forms.

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 included. `test-aai-redact.sh`: exit 0.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0. mutation-gate: GATE PASS, 9 rows.
- More than 200 own probes of shell, Node, version and override spellings (probe.mjs and probe2.mjs in the reviewer's scratch folder); probe2 checks each shell text with `bash -n` and runs none.
- The tool over this repository with --offline: exit 0, the four local parts complete, advisories skipped, 98 findings by count. No finding opened; that report is deleted.
- No network except loopback. No product file changed. No full sweep; the validation report has one for this head.

## Next steps

Fix B1 and B2 with fixtures in TEST-9506 and TEST-9503, take N1 to N4 with them (TEST-9505), then validate and review the new head. A further round needs its own authority.

## Repro

Save as a file and run it with node in the repository root.

```js
// Run in the repository root: node repro.mjs. Exit 1 while a case is a DEFECT. Loopback only, invented names.
import fs from 'node:fs'; import os from 'node:os'; import http from 'node:http'; import path from 'node:path';
import { execFileSync, spawn } from 'node:child_process';
const SCRIPT = path.resolve('.aai/scripts/security-audit.mjs');
const env = { ...process.env, GIT_CONFIG_GLOBAL: os.devNull, GIT_CONFIG_NOSYSTEM: '1' };
const lock = (version) => JSON.stringify({ lockfileVersion: 3, packages: { 'node_modules/corp-a': { version, resolved: `https://registry.npmjs.org/corp-a/-/corp-a-${version}.tgz` } } });
const pkg = (o) => ({ 'package-lock.json': lock('1.0.0'), 'app/package.json': JSON.stringify(o) });
const F = 'file:../corp-a';
const notSent = (r) => !r.sent.includes('corp-a');
const inRange = (want) => (r) => r.j.findings.find((f) => f.advisory === 'MAL-2026-1')?.in_range === want;
const rule = (name) => (r) => r.j.findings.some((f) => f.rule === name);
const notComplete = (r) => r.j.coverage.find((c) => c.part === 'shell patterns').status !== 'complete';
const cases = [ // [name, files, what must hold, versions the advisory lists]
  ['B1 overrides, key corp-a@>=1.0.0', pkg({ overrides: { 'corp-a@>=1.0.0': F } }), notSent],
  ['B1 pnpm.overrides, key corp-a@>=1.0.0 <2', pkg({ pnpm: { overrides: { 'corp-a@>=1.0.0 <2': F } } }), notSent],
  ['B1 resolutions, key corp-a@npm:>=1.0.0', pkg({ resolutions: { 'corp-a@npm:>=1.0.0': F } }), notSent],
  ['control: overrides, key corp-a@^1.0.0', pkg({ overrides: { 'corp-a@^1.0.0': F } }), notSent],
  ['B2 1.0.0-beta.1 in use and listed', { 'package-lock.json': lock('1.0.0-beta.1') }, inRange('yes'), ['1.0.0-beta.1']],
  ['B2 1.0.0-canary.3 in use and listed', { 'package-lock.json': lock('1.0.0-canary.3') }, inRange('yes'), ['1.0.0-canary.3']],
  ['control: 1.0.1 in use and listed', { 'package-lock.json': lock('1.0.1') }, inRange('yes'), ['1.0.1']],
  ['N1 $( ) in a default value, eval', { 'a.sh': 'H="${H:-$(eval echo $x)}"\n' }, rule('shell-eval')],
  ['N1 $( ) in a default value, rm', { 'a.sh': ': "${H:=$(rm -rf $x)}"\n' }, rule('shell-rm-unquoted')],
  ['N1 $( ) in arithmetic, eval', { 'a.sh': 'n=$(( $(eval echo $x) + 1 ))\n' }, rule('shell-eval')],
  ['control: $( ) in quotes, rm', { 'a.sh': 'H="$(rm -rf $x)"\n' }, rule('shell-rm-unquoted')],
  ['N2 single quotes in a template', { 'a.mjs': "execSync(`rm -rf '${dir}'`);\n" }, rule('node-rm-interpolated')],
  ['control: double quotes in a template', { 'a.mjs': 'execSync(`rm -rf "${dir}"`);\n' }, rule('node-rm-interpolated')],
  ['N3 redirection joined to sh', { 'a.sh': 'curl -s u | sh>/dev/null\n' }, rule('shell-pipe-to-shell')],
  ['N3 redirection joined to rm', { 'a.sh': 'rm>/dev/null -rf $x\n' }, rule('shell-rm-unquoted')],
  ['N4 { in a pattern: found or named', { 'a.sh': 'n=${line%%{*}\nrm -rf $x\n' }, (r) => rule('shell-rm-unquoted')(r) || notComplete(r)],
];
let bad = 0;
for (const [why, files, holds, versions = []] of cases) {
  const d = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'r6-'))); const out = fs.mkdtempSync(path.join(os.tmpdir(), 'r6o-'));
  const git = (...a) => execFileSync('git', a, { cwd: d, env, stdio: 'pipe' });
  git('init', '-q'); for (const [f, b] of Object.entries(files)) { fs.mkdirSync(path.dirname(path.join(d, f)), { recursive: true }); fs.writeFileSync(path.join(d, f), b); }
  git('add', '-A', '-f'); git('-c', 'user.name=T', '-c', 'user.email=t@example.com', 'commit', '-q', '-m', 'c');
  const sent = []; const answer = JSON.stringify(versions.length ? { vulns: [{ id: 'MAL-2026-1', affected: [{ package: { ecosystem: 'npm', name: 'corp-a' }, versions }] }] } : {});
  const s = http.createServer((q, r) => { let b = ''; q.on('data', (c) => { b += c; }); q.on('end', () => { sent.push(JSON.parse(b).package.name); r.end(answer); }); });
  await new Promise((r) => s.listen(0, '127.0.0.1', r));
  await new Promise((r) => spawn(process.execPath, [SCRIPT, '--out', out, '--advisory-url', `http://127.0.0.1:${s.address().port}`], { cwd: d, env, stdio: 'ignore' }).on('close', r));
  s.closeAllConnections(); s.close();
  const j = JSON.parse(fs.readFileSync(path.join(out, fs.readdirSync(out).find((f) => f.endsWith('.json'))), 'utf8'));
  const ok = holds({ j, sent }); if (!ok) bad += 1;
  const f = j.findings.find((x) => x.advisory);
  console.log(`${why}: ${ok ? 'ok' : 'DEFECT'} (${j.coverage.filter((c) => /advis|patterns/.test(c.part)).map((c) => `${c.part} ${c.status}`).join(', ')}${f ? `; in range ${f.in_range}, ${f.status}` : ''})`);
  fs.rmSync(d, { recursive: true, force: true }); fs.rmSync(out, { recursive: true, force: true });
}
process.exitCode = bad ? 1 : 0;
```

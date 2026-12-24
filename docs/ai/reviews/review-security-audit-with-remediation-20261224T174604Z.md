# Code review: security-audit-with-remediation (round 5)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `11ca81f055d3afaf5a4c11d8bd6c6cf7f09f9ff7...836396920b6f4e0506b488b3d7532de2dac960e0` (worktree mode, detached checkout; the only local change is docs/ai/EVENTS.jsonl, telemetry that was there before this review).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (as it stands; unsigned amendments tracked by fu-amend-security-audit-with-remediation).

security_relevant: true

```yaml
review:
  scope: 11ca81f055d3afaf5a4c11d8bd6c6cf7f09f9ff7...836396920b6f4e0506b488b3d7532de2dac960e0
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-output.mjs:45-160 (T, shapes, publish); TEST-9501 green; round 4 repro 10 of 10 ok" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs:174-237; TEST-9502 green; 14 git settings tried; gap N3" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs versionSet, affectedOf, inRange; TEST-9503 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs scanAdvisories; TEST-9504 green; gap N4" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "security-audit-core.mjs:475 (N2): a command after an assignment or a sudo user that holds a quoted command substitution is not reported, and the part is complete" }
      - { ac: Spec-AC-06, call: non-compliant, citation: "security-advisories.mjs:447 (B1), 284-306 (N1): names without an origin D4 defines are sent" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs approvedBatch, red, green, checkFixed; TEST-9507 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs requireNoOpenBatch, verify; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 40 changed paths map to Will do 1 or 2 or Behaviour changes 1; indexes, catalog, factory-report, overview, roadmap, ledgers and the earlier review reports are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/lib/security-advisories.mjs, line: 447, issue: "the removal of a user name and password runs past ? and #, so it also deletes the real host of an address and leaves a public one", failure_scenario: "a lock file entry resolved to https://npm.corp.example?@registry.npmjs.org/corp-a/-/corp-a-1.0.0.tgz, or a script src of the same form with unpkg.com: corp-a is sent, coverage complete" }
      - { rank: NON-BLOCKING, id: N1, file: .aai/scripts/lib/security-advisories.mjs, line: 306, issue: "a comment, script or plaintext element ends at another place than in a browser (also lines 284 and 289)", failure_scenario: "a textarea after a comment closed with --!> or <!-->, script text after </script and a no-break space, or text after </plaintext> holds a CDN script tag: the name is sent" }
      - { rank: NON-BLOCKING, id: N2, file: .aai/scripts/lib/security-audit-core.mjs, line: 475, issue: "the word that goes on after a quoted command substitution is taken for the command, and a wholly quoted assignment is not seen as one", failure_scenario: "A=\"$(date)\" rm -rf $x; sudo -u \"$(id -un)\" rm $x; curl u | sudo env \"PATH=$PATH\" bash: no finding, part complete" }
      - { rank: NON-BLOCKING, id: N3, file: .aai/scripts/lib/security-audit-core.mjs, line: 236, issue: "a private key in the history is taken for the tracked one because only the header line is compared", failure_scenario: "a key file is replaced in place by a new key: the old key, still in the history, is not reported; part complete" }
      - { rank: NON-BLOCKING, id: N4, file: .aai/scripts/lib/security-advisories.mjs, line: 447, issue: "the same removal eats the image name in a docker:// step with a digest", failure_scenario: "uses: docker://nginx:1.19.0@sha256:<digest>: a gap with a withheld image instead of nginx 1.19.0, which the same line without the digest gives" }
      - { rank: NON-BLOCKING, id: N5, file: .aai/scripts/lib/security-advisories.mjs, line: 549, issue: "a contrary record in a package.json beside a lock file is not used, although the file is read", failure_scenario: "package.json gives corp-a a git+ssh address while a stale lock file still names the public registry: corp-a is sent, coverage complete" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape, including last_known_affected_version_range", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "the page tokenizer agrees with a browser on every input", closes_with: "a comparison with a reference HTML parser over a corpus, or a rule that refuses pages with unusual markup" }
  overall: fail
```

## Earlier findings

The round 4 repro exits 0 on this head, 10 of 10 ok. Its B1, B2, N1 and N3 are fixed. For N2 and N4 the code was read; the validation report has the probes. The output module closes the B1 class: a value without a shape is withheld by default.

The validation report says that no case differs from the browser rules in the direction of sending a name. N1 shows four that do. B1 is a look-alike form its probes did not hold.

## Blocking finding

backed-by: repro docs/ai/reviews/review-security-audit-with-remediation-20261224T174604Z.md (section "Repro" at the end). It exits 1 on this head; the five B1 cases are DEFECT.

B1 breaks Spec-AC-06 and two sentences of D4: the `resolved` address must start with exactly the registry address, and an address inside another address records nothing. Line 447 rewrites the whole file before anything is judged. Its pattern stops at a slash, a backslash, white space, quotes and angle brackets, but not at `?` or `#`, which also end the host part of an address. The exact comparison then runs on the rewritten text. It came in with commit 34de2f78.
How likely: low. No package client writes such an address, and a page would need a proxy address with no slash before its query. I rank it as blocking because this is the one guard on what leaves the machine, the file plainly names another host, the coverage reads `complete`, and a sent name cannot be taken back.
Fix: add `?` and `#` to the excluded characters, with a page and a lock file fixture. Safer: judge the origin on the address as the file has it.

## Non-blocking findings and recommended disposition

The orchestrator records the disposition. N1 and N2 make their criteria non-compliant as the spec is written, so each needs a fix or a narrower sentence in the spec.

- N1 remediate in tree. All four inputs are crafted or obsolete markup. End a comment also at `--!>`, `<!-->` and `<!--->`; use the white space of HTML in place of `\s` in line 289; let plaintext never end. Refusing the page in these cases is enough.
- N2 remediate in tree. This is the one with practical weight: the spelling is common in real scripts, D5 names it ("after variable assignments", "sudo" with -u), and the miss is silent. The unquoted form `A=$(date) rm $x` is reported.
- N3 remediate in tree or promote to a follow-up. The letter of D2 allows it (the header line is the same line), but the reader is told that the history is complete while an old key is still there. Compare the header together with the next line.
- N4 remediate in tree, with B1. D4 does not promise docker:// steps, and the gap is named, so nothing reads as clean.
- N5 remediate in tree or state in D4 that a package.json beside a lock file gives no contrary record. The name is on the public registry by the lock file, so the exposure is small.

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 included. `test-aai-redact.sh`: exit 0.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0, unsigned amendments are tracked. mutation-gate: GATE PASS, 9 rows.
- The tool over this repository with --offline: exit 0, the four local parts complete, advisories skipped. No finding opened; that report is deleted.
- N3, N4 and N5 were seen with own probes (hist.mjs, shell.mjs and probe.mjs in the reviewer's scratch folder).
- No network except loopback. No product file changed. No full sweep; the validation report has one for this head.

## Next steps

Fix B1 and N2 with fixtures in TEST-9506 and TEST-9505, take N1 and N4 with them, decide N3 and N5, then validate and review the new head. A further round needs its own authority.

## Repro

Save as a file and run it with node in the repository root.

```js
// Run in the repository root: node repro.mjs. Exit 1 while a case is a DEFECT. Loopback only, invented names.
import fs from 'node:fs'; import os from 'node:os'; import http from 'node:http'; import path from 'node:path';
import { execFileSync, spawn } from 'node:child_process';
const SCRIPT = path.resolve('.aai/scripts/security-audit.mjs');
const env = { ...process.env, GIT_CONFIG_GLOBAL: os.devNull, GIT_CONFIG_NOSYSTEM: '1' };
const src = (a) => ({ 'p.html': `<script src="${a}"></script>` }); const page = src('https://unpkg.com/corp-a@1.0.0/x.js')['p.html'];
const lock = (resolved) => ({ 'package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: { 'node_modules/corp-a': { version: '1.0.0', resolved } } }) });
const T = 'registry.npmjs.org/corp-a/-/corp-a-1.0.0.tgz'; const X = 'unpkg.com/corp-a@1.0.0/x.js';
const cases = [ // [name, files, shell rule that must be found | undefined when corp-a must not be sent]
  ['B1 page, other host with ?@', src(`https://npm.corp.example?@${X}`)],
  ['B1 page, other host with ?u=x@', src(`//npm.corp.example?u=x@${X}`)],
  ['B1 page, other host with #@', src(`https://npm.corp.example#@${X}`)],
  ['B1 lock file, other host with ?@', lock(`https://npm.corp.example?@${T}`)],
  ['B1 lock file, other host with #@', lock(`https://npm.corp.example#@${T}`)],
  ['control: lock file, other host', lock('https://npm.corp.example/corp-a.tgz')],
  ['N1 script, </script + U+00A0', { 'p.html': `<script>var a = "</script\u00a0>"; var b = '${page.replace('</script>', '')}';</script>` }],
  ['N1 textarea after <!-- a --!>', { 'p.html': `<!-- a --!><textarea>--> ${page}</textarea>` }],
  ['N1 textarea after <!-->', { 'p.html': `<!--><textarea>--> ${page}</textarea>` }],
  ['N1 text after </plaintext>', { 'p.html': `<plaintext>a</plaintext>${page}` }],
  ['N2 quoted $( ) in an assignment, rm', { 'a.sh': 'A="$(date)" rm -rf $x\n' }, 'shell-rm-unquoted'],
  ['N2 quoted $( ) in an assignment, pipe', { 'a.sh': 'curl u | A="$(date)" bash\n' }, 'shell-pipe-to-shell'],
  ['N2 quoted $( ) as sudo user', { 'a.sh': 'sudo -u "$(id -un)" rm $x\n' }, 'shell-rm-unquoted'],
  ['N2 whole assignment quoted', { 'a.sh': 'curl u | sudo env "PATH=$PATH" bash\n' }, 'shell-pipe-to-shell'],
  ['control: plain assignment', { 'a.sh': 'A=1 rm -rf $x\n' }, 'shell-rm-unquoted'],
];
let bad = 0;
for (const [why, files, rule] of cases) {
  const d = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'r5-'))); const out = fs.mkdtempSync(path.join(os.tmpdir(), 'r5o-'));
  const git = (...a) => execFileSync('git', a, { cwd: d, env, stdio: 'pipe' });
  git('init', '-q'); for (const [f, b] of Object.entries(files)) fs.writeFileSync(path.join(d, f), b);
  git('add', '-A', '-f'); git('-c', 'user.name=T', '-c', 'user.email=t@example.com', 'commit', '-q', '-m', 'c');
  const sent = [];
  const s = http.createServer((q, r) => { let b = ''; q.on('data', (c) => { b += c; }); q.on('end', () => { sent.push(JSON.parse(b).package.name); r.end('{}'); }); });
  await new Promise((r) => s.listen(0, '127.0.0.1', r));
  await new Promise((r) => spawn(process.execPath, [SCRIPT, '--out', out, '--advisory-url', `http://127.0.0.1:${s.address().port}`], { cwd: d, env, stdio: 'ignore' }).on('close', r));
  s.closeAllConnections(); s.close();
  const j = JSON.parse(fs.readFileSync(path.join(out, fs.readdirSync(out).find((f) => f.endsWith('.json'))), 'utf8'));
  const defect = rule ? !j.findings.some((f) => f.rule === rule) : sent.includes('corp-a');
  if (defect) bad += 1;
  const state = j.coverage.find((c) => c.part === (rule ? 'shell patterns' : 'advisories')).status;
  console.log(`${why}: ${defect ? 'DEFECT' : 'ok'} (${rule ? 'shell patterns' : 'advisories'} ${state})`);
  fs.rmSync(d, { recursive: true, force: true }); fs.rmSync(out, { recursive: true, force: true });
}
process.exitCode = bad ? 1 : 0;
```

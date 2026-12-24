# Code review: security-audit-with-remediation (round 3)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `311e3dcf166ab0311d5209df9c4662f2cff4419c...b28eb089251da45b62b14065a858e17b94c715cc` (worktree mode, detached checkout, clean tree).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (frozen; two unsigned amendments, tracked by fu-amend-security-audit-with-remediation).

security_relevant: true

```yaml
review:
  scope: 311e3dcf166ab0311d5209df9c4662f2cff4419c...b28eb089251da45b62b14065a858e17b94c715cc
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-audit-core.mjs:172-183, 290-306; TEST-9501 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs:194-247; TEST-9502 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs:112-192; TEST-9503 green; gap N3" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs:157-168; TEST-9504 green; gaps N3 and N6" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "security-audit-core.mjs:493 (N4): D5 allows the command to be written with a path; curl by path inside sh -c or <( ) is not reported" }
      - { ac: Spec-AC-06, call: non-compliant, citation: "security-advisories.mjs:245-265; security-audit.mjs:144, 160 (B1, B2, B3): names D4 holds back are sent" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs:385-430; TEST-9507 green; gap N5" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs:297-305, 432-453; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 37 changed paths map to Will do 1 or 2 or Behaviour changes 1; indexes, catalog, factory-report, overview, roadmap, ledgers and the two earlier review reports are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/lib/security-advisories.mjs, line: 252, issue: "a private source in a Dockerfile, compose file or workflow counts only when one line holds both the tool and the option, in that order", failure_scenario: "a workflow step writes @corp:registry=<url> to .npmrc with echo, or npm ci has --registry on the next line: the private name is sent, coverage complete" }
      - { rank: BLOCKING, id: B2, file: .aai/scripts/lib/security-advisories.mjs, line: 254, issue: "valid spellings in requirements, pip.conf and bunfig.toml are missed", failure_scenario: "--trusted-host h --index-url <url> on one requirements line: the private name is sent, coverage complete" }
      - { rank: BLOCKING, id: B3, file: .aai/scripts/security-audit.mjs, line: 144, issue: "a tracked settings file that is not on disk is taken as absent", failure_scenario: "a sparse checkout without .npmrc: the private name is sent, coverage complete" }
      - { rank: NON-BLOCKING, id: N1, file: .aai/scripts/security-audit.mjs, line: 87, issue: "an empty --private value is accepted", failure_scenario: "--private with an unset shell variable: every name is sent, no note" }
      - { rank: NON-BLOCKING, id: N2, file: .aai/scripts/lib/security-advisories.mjs, line: 275, issue: "some valid spellings of an own Python package name are missed", failure_scenario: "setup.cfg with name: corp-a, pyproject.toml with project.name = ..., or a computed name in setup.py next to another name= string: corp-a is sent" }
      - { rank: NON-BLOCKING, id: N3, file: .aai/scripts/lib/security-advisories.mjs, line: 393, issue: "an image named in COPY --from is neither read nor named as a gap", failure_scenario: "COPY --from=nginx:1.19.0: no component, coverage complete" }
      - { rank: NON-BLOCKING, id: N4, file: .aai/scripts/lib/security-audit-core.mjs, line: 493, issue: "spellings of the shell rules are missed", failure_scenario: "sh -c with /usr/bin/curl in a command substitution, sudo -u bob rm -rf $x, or curl piped into env A=1 bash: no finding" }
      - { rank: NON-BLOCKING, id: N5, file: .aai/scripts/security-audit.mjs, line: 314, issue: "a vulnerable version that moves to a new lock file counts as fixed", failure_scenario: "package.json has p ^1.0.0; a new package-lock.json beside it pins the vulnerable 1.0.0: GREEN" }
      - { rank: NON-BLOCKING, id: N6, file: .aai/scripts/security-audit.mjs, line: 160, issue: "--offline with an unmatched --private entry is failed, not skipped", failure_scenario: "--offline --private zzz: exit 4, although D7 says --offline is skipped" }
      - { rank: NON-BLOCKING, id: N7, file: .aai/scripts/security-audit.mjs, line: 127, issue: "a separate push address of a remote is not read for owners", failure_scenario: "fetch from me/a, push to acme/a: acme/priv is sent, although D4 says the address of any remote" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape, including last_known_affected_version_range", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "the full sweep is green at this head", closes_with: "the validation round that follows; the last recorded sweep is on an earlier head with rc 1" }
    - { claim: "no other spelling of a private source is missed", closes_with: "a rule that does not depend on a list of spellings; see the next steps" }
  overall: fail
```

## Earlier findings

Round 1 B1 to B4 and round 2 B1 to B3 were replayed on this head: all fixed. Round 1 B5 is fixed (code read). The round 2 non-blocking findings are fixed for the cases they named (code read; TEST-9503, 9506, 9507 and 9508 pass).

## Blocking findings

One repro shows all three with a loopback server and invented names: 9 of 9 cases send a private name, and in each one the advisories part is `complete`. It exits 1:
backed-by: repro docs/ai/reviews/review-security-audit-with-remediation-20261224T113000Z.md (section "Repro for B1 to B3" at the end).
All three break Spec-AC-06 and this sentence of D4: one package source in the read files that is not known to be public holds back every name of that ecosystem. A sent name cannot be taken back.

- B1, `security-advisories.mjs:252, 257`. The test runs on single lines. Missed: a workflow step that writes the registry to `.npmrc` with `echo` or a heredoc; `npm ci` or `pip install` with `--registry` or `-i` on a continuation line; `uv` with `--default-index` or `--index`. These are ordinary ways to set a private source in CI.
- B2, `security-advisories.mjs:251, 254, 257`. Missed: a requirements line where another option comes first (pip's own line parser reads the index from it); a second `extra-index-url` line in `pip.conf` after a public one (`pip config list` shows both); `corp = "<url>"` under `[install.scopes]` in `bunfig.toml`.
- B3, `security-audit.mjs:144, 160` and `security-audit-core.mjs:66`. ENOENT is read as "no such setting", also for a file git tracks. The report only says that the file is not on disk. D4 says that nothing is looked up when a settings file cannot be read. Fix: read the content from the index, or block the lookup.

## Non-blocking findings and recommended disposition

Seen with /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev-r3/leaks.mjs and /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev-r3/misc.mjs. The orchestrator records the disposition.

- N1 remediate in tree: exit 2 when the value holds no name.
- N2 remediate in tree. It is the same harm as B1 to B3; I rank it lower because these spellings are rare.
- N3 remediate in tree: read `COPY --from=` and `RUN --mount=...from=`, or name them as gaps.
- N4 remediate in tree: the path form is promised by D5. Read `sudo -u <user>` and assignments before the shell, or name them in the limits.
- N5 remediate in tree: refuse GREEN when the same package and advisory is reported in a component file that was not there at RED.
- N6 remediate in tree: with --offline keep `skipped` and add the note.
- N7 remediate in tree: also read `git remote get-url --push --all`.

## Information

- With a `yarn.lock` that resolves a package from a private registry, the name in `package.json` is still sent. D4 does not list that file as a source, and the report names it as not read. The product doc could say so.
- One HTML line of 160 KB made of repeated `<script ` takes about 1.2 seconds.

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 pass. `test-aai-redact.sh`: exit 0.
- spec-lint, spec-amend list --strict and product-doc-check: exit 0. mutation-gate: GATE PASS, 9 rows.
- The tool was not run over this repository. No network was used except loopback. No product file was changed.

## Next steps

This is the third round in which a private name reached the lookup through a spelling that the code did not list. More patterns will not end that. Two options for the owner or the orchestrator:

1. Turn the rule around: send a name only when its public origin is recorded (a lock entry from the public registry, a CDN page, a workflow action), and hold back every other name unless the user says with an option that the repository uses only public sources. This changes D4.
2. Keep the list, but judge whole files: a recipe or settings file that mentions a registry or an index and any address that is not public holds back the ecosystem. This is a smaller change and still a list.

I recommend option 1. Then fix B3, decide N1 to N7, and review again before the full validation round.

## Repro for B1 to B3

Save as a file and run it with node in the repository root. On this head it exits 1 with 9 DEFECT lines.

```js
// Run in the repository root: node repro.mjs. Exit 1 when a private name reaches the loopback server.
import fs from 'node:fs'; import os from 'node:os'; import http from 'node:http'; import path from 'node:path';
import { execFileSync, spawn } from 'node:child_process';
const SCRIPT = path.resolve('.aai/scripts/security-audit.mjs');
const env = { ...process.env, GIT_CONFIG_GLOBAL: os.devNull, GIT_CONFIG_NOSYSTEM: '1' };
const N = 'https://npm.corp.example/'; const I = 'https://pypi.corp.example/simple'; const W = '.github/workflows/c.yml';
const pkg = (n) => ({ 'web/package.json': JSON.stringify({ dependencies: { [n]: '1.0.0' } }) });
const py = { 'svc/requirements.txt': 'corp-a==1.0\n' };
const cases = [
  ['B1 echo to .npmrc', { ...pkg('@corp/a'), [W]: `steps:\n  - run: echo "@corp:registry=${N}" >> .npmrc\n` }],
  ['B1 heredoc .npmrc', { ...pkg('corp-a'), [W]: `steps:\n  - run: |\n      cat > .npmrc <<EOF\n      registry=${N}\n      EOF\n` }],
  ['B1 npm --registry on the next line', { ...pkg('corp-a'), Dockerfile: `FROM scratch\nRUN npm ci \\\n    --registry=${N}\n` }],
  ['B1 pip -i on the next line', { ...py, Dockerfile: `FROM scratch\nRUN pip install \\\n    -i ${I} \\\n    -r svc/requirements.txt\n` }],
  ['B1 uv --default-index', { ...py, Dockerfile: `FROM scratch\nRUN uv pip install --default-index ${I} -r svc/requirements.txt\n` }],
  ['B2 requirements, option not first', { 'requirements.txt': `--trusted-host pypi.corp.example --index-url ${I}\ncorp-a==1.0\n` }],
  ['B2 pip.conf second line', { ...py, 'pip.conf': `[global]\nextra-index-url = https://pypi.org/simple\n    ${I}\n` }],
  ['B2 bunfig.toml scope', { ...pkg('@corp/a'), 'bunfig.toml': `[install.scopes]\ncorp = "${N}"\n` }],
  ['B3 sparse checkout without .npmrc', { ...pkg('corp-a'), '.npmrc': `registry=${N}\n` }, '.npmrc'],
];
let bad = 0;
for (const [why, files, absent] of cases) {
  const d = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'r3-'))); const out = fs.mkdtempSync(path.join(os.tmpdir(), 'r3o-'));
  const git = (...a) => execFileSync('git', a, { cwd: d, env, stdio: 'pipe' });
  git('init', '-q');
  for (const [f, b] of Object.entries(files)) { fs.mkdirSync(path.dirname(path.join(d, f)), { recursive: true }); fs.writeFileSync(path.join(d, f), b); }
  git('add', '-A', '-f'); git('-c', 'user.name=T', '-c', 'user.email=t@example.com', 'commit', '-q', '-m', 'c');
  if (absent) { git('update-index', '--skip-worktree', absent); fs.rmSync(path.join(d, absent)); }
  const sent = [];
  const s = http.createServer((q, r) => { let b = ''; q.on('data', (c) => { b += c; }); q.on('end', () => { sent.push(JSON.parse(b).package.name); r.end('{}'); }); });
  await new Promise((r) => s.listen(0, '127.0.0.1', r));
  await new Promise((r) => spawn(process.execPath, [SCRIPT, '--out', out, '--advisory-url', `http://127.0.0.1:${s.address().port}`], { cwd: d, env, stdio: 'ignore' }).on('close', r));
  s.closeAllConnections(); s.close();
  if (sent.length) bad += 1;
  console.log(`${why}: ${sent.length ? `DEFECT, sent ${sent}` : 'ok'}`);
  fs.rmSync(d, { recursive: true, force: true }); fs.rmSync(out, { recursive: true, force: true });
}
process.exitCode = bad ? 1 : 0;
```

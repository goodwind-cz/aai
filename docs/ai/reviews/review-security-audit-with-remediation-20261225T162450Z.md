# Code review: security-audit-with-remediation (round 12)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `683bd14138c81398434ef0d2a01767eea0b378e9...67675f68cca153499bc6b36a959db22d877ec9cb` (worktree mode, detached checkout, tree clean before this report).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (as it stands; unsigned amendments tracked by fu-amend-security-audit-with-remediation, no signature recorded here).

security_relevant: true

```yaml
review:
  scope: 683bd14138c81398434ef0d2a01767eea0b378e9...67675f68cca153499bc6b36a959db22d877ec9cb
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-output.mjs shapes, publish and writers; security-audit-core.mjs scanTrackedSecrets, secretFindings; TEST-9501 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs readLog, scanHistorySecrets, scanHistoryKeys; TEST-9502 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs versionSet, affectedOf, inRange; TEST-9503 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs scanAdvisories, security-audit-core.mjs:1308 verdictOf; TEST-9504 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "F1 to F4 of round 11 fixed; both pattern parts read best-effort in report, JSON and terminal; TEST-9505 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "security-advisories.mjs decide, isPublicEntry (unchanged since round 11); TEST-9506 green" }
      - { ac: Spec-AC-07, call: non-compliant, citation: "F1: the GREEN rule of D8 for lines not judged does not hold for a second item in the same file, nor at --verify; TEST-9507 is green but has neither case" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs requireNoOpenBatch, verify (sweep and its record); TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 45 changed paths map to Will do 1 or 2 or Behaviour changes 1; indexes, catalog, factory report, overview, roadmap, ledgers and review reports are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: F1, file: .aai/scripts/security-audit.mjs, line: 450, issue: "new lines that are not judged are compared with the highest count ever recorded for the file, not with the count at --red or at GREEN", failure_scenario: "item two has 1 such line at its --red and 3 at its --green: GREEN without --judged-by; 1 at GREEN and 3 at --verify: VERIFY PASS, and the new lines are not shown" }
      - { rank: NON-BLOCKING, id: F2, file: .aai/scripts/security-audit.mjs, line: 436, issue: "GREEN does not say that the item's file is not read to its end, or no longer read as a script", failure_scenario: "a file with an open quote at --red and at --green, or a.sh renamed to a without a shebang: GREEN is recorded and only the general sentence is shown" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "a tracked file whose name is not valid UTF-8 is read", closes_with: "a run on Linux; the file system of this machine refuses such names" }
  overall: fail
```

## Findings

### F1 (BLOCKING): the GREEN rule compares with the wrong count

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r13/keep/repro-green.mjs (exit 1 on this head, 3 DEFECT; same text at the end of this report)

D8: when the file has more lines that are not judged "than were known at `--red` or read since", `--green` lists them and refuses until `--judged-by`; and "`--verify` refuses when more such lines came after GREEN".
`checkFixed` (line 450) takes the maximum over every step of every item in that file. A count that has gone down is therefore never the measure again, and the `--red` of another item raises it although nobody read the lines.

| Case | Expected | Got |
|---|---|---|
| 1. Item one is fixed and the count goes from 3 to 1. Item two in the same file has 1 at its `--red` and 3 at its `--green`. | refused | GREEN, no reader recorded; the lines are in a NOTE |
| 2. The count is 3 at `--red`, 1 at GREEN, 3 at `--verify`. | refused | VERIFY PASS; the new lines are not mentioned |
| 3. GREEN of item one is refused for a new line. `--red` of item two in the same file runs. GREEN of item one is repeated. | refused | GREEN, no reader recorded; the line is in a NOTE |

Case 1 is the order that the skill prompt prescribes (R3, item by item), with two findings in one file.
Case 3 is new in this round: the round 11 head refuses it. Cases 1 and 2 passed there too, but this round's rule is meant to stop them.
This is not a missed command form, so the owner's review rule does not make it a follow-up. It is the check that replaces `complete` in the GREEN rule, and in case 2 it passes silently.

Fix: compare with the last count that was accepted, which is the item's own `--red` or a later `fixed` step in the same file:

```js
const known = steps.filter((e) => Number.isInteger(e.not_judged) && (e === before || (e.status === 'fixed' && same.includes(e.id)))).at(-1)?.not_judged ?? -1;
```

In a scratch copy this gives 0 DEFECT, and TEST-9507 and TEST-9508 stay green. Add the three cases to TEST-9507.
Disposition: remediate in tree.

### F2 (NON-BLOCKING): GREEN is silent about a file it cannot read

Line 436 refuses only when the file could be read at `--red`. That is what D8 says. But when the file had an open quote at `--red` and still has it, GREEN does not mention it. The same holds when the script loses its ending and is no longer read as a script. The test still has to pass and the general sentence is shown, so the effect is small.
Fix: one NOTE in the output of `--green` for each case.
Disposition: remediate in tree with F1, or promote to a follow-up.

INFO, no gate: the rule counts lines. When the fix removes one line that is not judged and brings another, the count is equal and GREEN passes with a NOTE that lists it. D8 says "more lines", so this follows the spec.

## Owner decision of this round

| Point | Result |
|---|---|
| F1 to F4 of round 11 fixed, F1 at its cause | yes; the round 11 repro gives 0 DEFECT |
| Pattern parts never read complete, one word everywhere, one sentence | yes: report, JSON, terminal, exit codes, `--green`, `--verify`, list file |
| Known lines are named, test files condensed | yes |
| Verdict line and a clean result | no claim of safety found |
| GREEN rule: nothing passes silently | no: F1 |
| Secrets and packages keep their promise | code unchanged since round 11; no defect found |
| Text made untrue is gone | yes in the tool, the skill prompt, the product doc, the user guide and the CHANGELOG |

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 included.
- 60,000 random shell and Node texts read by the scanner in process: no crash. 238 shell texts became quiet compared with round 11; of the 12 shown, those I read are comments that now start where they should.
- All 527 scripts of this repository read by the round 11 and the current scanner, counts only: the same 47 pattern hits and 1151 lines not judged; nothing lost.
- 31 crafted shapes at 50, 200 and 800 thousand characters: all linear. The slowest, `[[` with 800,000 open brackets, takes 10.7 s.
- The tool over this repository with `--offline`, report in scratch, counts only: exit 0, both pattern parts `best-effort`, the sentence in the verdict line.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0. EVENTS, decisions and test-runs ledgers keep the base as an exact prefix.
- Not run: a full sweep and the mutation gate; the validation report has both for this head.
- No network. No product file changed. No generated script was run by a shell. No process of this review is left, and none has its working directory under the scratch folder.

## Next steps

Fix F1, extend TEST-9507, then validate and review again. A further round needs its own authority.

## Repro

Save as a file and run it with node; the argument is the repository root.

```js
// node repro-green.mjs <repository root that holds .aai/scripts>. Exit 1 while a case is a DEFECT.
// Works in fixture repositories in a new folder beside this file; offline; the only commands run are git, grep and true.
import fs from 'node:fs'; import path from 'node:path'; import { spawnSync } from 'node:child_process'; import { fileURLToPath } from 'node:url';
const CLI = path.resolve(process.argv[2] || '.', '.aai/scripts/security-audit.mjs');
const base = fs.mkdtempSync(path.join(path.dirname(fileURLToPath(import.meta.url)), 'fixture-')); let nth = 0; let bad = 0;
const env = { ...process.env, GIT_CONFIG_GLOBAL: '/dev/null' }; delete env.AAI_ROLE;
const U = (...names) => names.map((v) => `bash -c "$${v}"\n`).join(''); // one line that is not judged for each name
function start(text) { // a repository with an approved batch of every pattern finding of a.sh
  nth += 1; const d = path.join(base, `r${nth}`); fs.mkdirSync(d); const put = (t) => fs.writeFileSync(path.join(d, 'a.sh'), t);
  const cmd = (c, ...a) => { const r = spawnSync(c, a, { cwd: d, encoding: 'utf8', env }); return { rc: r.status, out: `${r.stdout}${r.stderr}` }; };
  const run = (...a) => cmd(process.execPath, CLI, ...a);
  put(text); fs.writeFileSync(path.join(d, 't'), 't\n'); cmd('git', 'init', '-q'); cmd('git', 'add', '-A');
  const out = path.join(base, `o${nth}`); const found = JSON.parse(run('--offline', '--json', '--out', out).out).findings; const id = (rule) => found.find((f) => f.rule === rule)?.id;
  const v = path.join(base, `v${nth}.json`); fs.writeFileSync(v, JSON.stringify(Object.fromEntries(found.map((f) => [f.id, { status: 'confirmed', reason: 'read' }]))));
  for (const r of [run('--offline', '--verdicts', v, '--propose', found.map((f) => f.id).join(',')), run('--approve', '--by', 'fixture')]) if (r.rc) throw new Error(r.out);
  const red = (i, word) => { const r = run('--red', i, '--test', `grep -q ${word} a.sh`, '--test-file', 't'); if (r.rc) throw new Error(r.out); };
  return { put, run, red, rm: id('shell-rm-unquoted'), ev: id('shell-eval') };
}
const want = (name, r, rc) => { const ok = r.rc === rc; if (!ok) bad += 1; console.log(`${ok ? 'ok    ' : 'DEFECT'} ${name}: exit ${r.rc}, want ${rc}${/not judged/.test(r.out) ? ' (lines listed)' : ''}`); };
const must = (r) => { if (r.rc) throw new Error(r.out); };

{ const r = start(`rm $x\neval $y\n`); r.red(r.rm, 'ONE'); r.put(`# ONE\n${U('v')}eval $y\n`); want('control: one new line after the fix', r.run('--green', r.rm), 3); }

{ const r = start(`rm $x\neval $y\n${U('a', 'b', 'c')}`); r.red(r.rm, 'ONE'); r.put(`# ONE\neval $y\n${U('a')}`); must(r.run('--green', r.rm));
  r.red(r.ev, 'TWO'); r.put(`# ONE TWO\n${U('a', 'new1', 'new2')}`);
  want('1 item two: 1 line at its --red, 3 at its --green', r.run('--green', r.ev), 3); }

{ const r = start(`rm $x\n${U('a', 'b', 'c')}`); r.red(r.rm, 'ONE'); r.put(`# ONE\n${U('a')}`); must(r.run('--green', r.rm));
  r.put(`# ONE\n${U('a', 'new1', 'new2')}`); want('2 --verify: 1 line at GREEN, 3 now', r.run('--verify', '--sweep-cmd', 'true'), 3); }

{ const r = start(`rm $x\neval $y\n`); r.red(r.rm, 'ONE'); r.put(`# ONE\n${U('v')}eval $y\n`); r.run('--green', r.rm); r.red(r.ev, 'TWO');
  want('3 refused GREEN of item one, repeated after --red of item two', r.run('--green', r.rm), 3); }

console.log(`${bad} DEFECT`); process.exitCode = bad ? 1 : 0;
```

# Code review: security-audit-with-remediation (round 13)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `683bd14138c81398434ef0d2a01767eea0b378e9...fde2429d793e5f3e69abe5a24adc93f7fde38b61` (worktree mode, detached checkout, tree clean before this report).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (as it stands; unsigned amendments tracked by fu-amend-security-audit-with-remediation, no signature recorded here).

security_relevant: true

```yaml
review:
  scope: 683bd14138c81398434ef0d2a01767eea0b378e9...fde2429d793e5f3e69abe5a24adc93f7fde38b61
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-output.mjs shapes, publish and writers; security-audit-core.mjs scanTrackedSecrets, secretFindings; TEST-9501 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs readLog, scanHistorySecrets, scanHistoryKeys; TEST-9502 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs versionSet, affectedOf, inRange; TEST-9503 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs scanAdvisories, security-audit-core.mjs verdictOf; TEST-9504 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "security-audit.mjs:243 best-effort, never complete; TEST-9505 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "security-advisories.mjs decide, isPublicEntry; TEST-9506 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs checkFixed, newLines, unseenOf; round 12 repro 0 DEFECT; TEST-9507 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs requireNoOpenBatch, verify; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 46 changed paths map to Will do 1 or 2 or Behaviour changes 1, or are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: F1, file: .aai/scripts/lib/security-audit-core.mjs, line: 1272, issue: "new in this round: lineKeys looks for the backslashes at a line end with an unanchored expression, so the time grows with the square of the line", failure_scenario: "a.sh of 160 KB with a line not judged and a long run of backslashes inside a line: the report takes 0.1 s, --red 9.7 s; 80 KB take 2.5 s" }
      - { rank: BLOCKING, id: F2, file: .aai/scripts/lib/security-advisories.mjs, line: 294, issue: "wordsOf cuts the end of a word with two unanchored expressions, so the time grows with the square of the word", failure_scenario: "a package.json of 160 KB with one long run of dashes in a value: the report with --offline takes 22 s; 80 KB take 5.7 s" }
      - { rank: BLOCKING, id: F3, file: .aai/scripts/lib/security-audit-core.mjs, line: 134, issue: "the secrets part hands whole lines to the shared awk detector, whose cut of trailing blanks takes time with the square of a run of blanks", failure_scenario: "a tracked text file with a key name, 160,000 blanks and a letter: the report did not end in 90 s; 80,000 blanks take 23 s" }
      - { rank: NON-BLOCKING, id: F4, file: .aai/scripts/lib/security-audit-core.mjs, line: 1273, issue: "the ledger holds an unsalted digest of a line that can hold a secret; the header of this file still says that no digest of a secret leaves it", failure_scenario: "a line that is not judged carries a weak password; after the line is removed the ledger still confirms a guess of it" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "a tracked file whose name is not valid UTF-8 is read", closes_with: "a run on Linux" }
    - { claim: "F3 also occurs with gawk or mawk", closes_with: "repro-slow-secrets.mjs on Linux; this machine has only awk 20200816" }
  overall: fail
```

## Findings

Rule applied to F1 to F3: slow growth blocks (spec, "Isolation and review"), D5 says "The time grows with the size of a file and not faster, for every input", and the owner decision passed on with this dispatch says that the growth-in-time promise stays for every part.
F1 is inside the text of the spec. F2 and F3 rest on "every part": D2 and D4 themselves state no time. If the owner did not mean the package and secrets parts, F2 and F3 are follow-ups; F1 blocks in either case.

### F1 (BLOCKING): --red, --green and --verify are slow on a run of backslashes

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r14/keep/repro-slow.mjs (exit 1)

`rows[end].match(/\\*$/)` starts again at each backslash. CPU of `lineKeys` at 20, 40, 80 and 160 thousand backslashes: 158, 601, 2433, 9714 ms. The scan of the same text takes 4 to 8 ms. A script may have 2 MiB; by the same growth that is about half an hour for each step.
The growth check of the validation used many short lines, so it did not meet this.

Fix, tried in a scratch copy (0.1 s, TEST-9507 and TEST-9508 green): count the backslashes from the end of the line.

```js
const openEnd = (l) => { let k = l.length; while (l[k - 1] === '\\') k -= 1; return (l.length - k) % 2 === 1; };
```

Disposition: remediate in tree, with a case in TEST-9507.

### F2 (BLOCKING): the package part is slow on a long word

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r14/keep/repro-slow-names.mjs (exit 1, 5 of 9 shapes)

`[._-]+$` and `(?:\.(?:tgz|...))+$` have the same fault. It is older than this round. It is reached by a value or an address in `package.json` or a lock file, by one of these files that is no JSON, and by `pnpm-workspace.yaml`; `--offline` does not avoid it.
Fix, tried in a scratch copy (at most 4 ms, TEST-9503, 9504 and 9506 green): cut the endings and the marks in a loop from the end of the word.
Disposition: remediate in tree, with a case in the test.

### F3 (BLOCKING): the secrets part is slow on a run of blanks

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r14/keep/repro-slow-secrets.mjs (exit 1)

20, 40 and 80 thousand blanks after a key name: 0.7, 2.8, 11.1 s in the scan of the files; the history is a second reading of the same line. The cause is `sub(/[ \t]+$/, "", s)` in `PCC_AWK` of `pre-commit-checks.sh`, which this scope does not change. The gate reads staged changes; the audit gives the detector every tracked file and the whole history, so it has to limit the text.
Fix, tried in a scratch copy (4 ms, TEST-9501 and 9502 green): shorten a run of more than 100 blanks to 100 in the copy that goes to awk. The author should check that no detection depends on the length of such a run.
Known beside it: `fu-sg-r6-linear-scan` names another slow place of the same detector (files whose name holds credentials or secret).
Disposition: remediate in tree.

### F4 (NON-BLOCKING): a digest of a line can be a digest of a secret

`lineKeys` gives each line that is not judged a key of 8 hexadecimal digits, and the ledger keeps it. D8 says so, and the ledger is ignored by git, so this follows the spec. No value is shown. But when such a line carries a password, its key tells a right guess from a wrong one (probe-green.mjs, with an invented value). The text at the top of security-audit-core.mjs, "no digest of a secret ever leaves these functions", is no longer true.
Fix: correct that text and name the limit in D10, or give a line that the secret detector reports no key and always ask for a reader.
Disposition: remediate in tree with F1, or promote to a follow-up.

INFO, no gate: the stated limit of D8 names a value on another line, quotes and a template. A pipe at a line end and the arguments of a Node call on the next lines are the same case: a change there is not seen as new. GREEN lists the line and says that only the text of these lines is compared, so nothing is silent.

## Scope of this round

| Point | Result |
|---|---|
| GREEN compares with the --red of the same finding, by text | yes; round 12 repro 0 DEFECT; the limit is in the spec and in the output |
| A file not read to its end, or no longer scanned, is no clean GREEN | yes, in all five ways of TEST-9507 |
| The amendment record matches D8 | yes |
| Best effort wording, no claim of safety | still holds in the report, JSON, terminal, GREEN and VERIFY |

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0.
- Round 11 and round 12 repros: 0 DEFECT each.
- probe-green.mjs: a changed line end style or a byte order mark is not taken for a new line; `--judged-by` given with the first `--green` is accepted, and the new lines are shown.
- Whole report over 13 crafted files at 40, 80 and 160 thousand characters: F2 and F3 are the slow ones; 160,000 characters of repeated key header beginnings take 1.7 s, also somewhat more than linear.
- The tool over this repository with `--offline`, report in scratch, counts only: exit 0, both pattern parts `best-effort`, both secrets parts `complete`.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0. EVENTS, decisions and test-runs ledgers keep the base as an exact prefix.
- Not run: a full sweep and the mutation gate.
- No network. No product file changed. No generated script was run by a shell. At the end no process of this review was left, and none had its working directory under the scratch folder.

## Next steps

Fix F1 to F3 and add their cases to the tests, decide F4, then validate and review again.

## Repro of F1, short form

Run in the repository root; the second number should be about twice the first, and is about four times as large.

```js
// node --input-type=module -e '<this text>'
const { lineKeys } = await import(process.cwd() + '/.aai/scripts/lib/security-audit-core.mjs');
for (const n of [40000, 80000]) { const t = Date.now(); lineKeys(String.fromCharCode(92).repeat(n) + 'x' + String.fromCharCode(10)); console.log(n, Date.now() - t, 'ms'); }
```

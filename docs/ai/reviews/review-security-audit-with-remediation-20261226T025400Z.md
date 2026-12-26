# Code review: security-audit-with-remediation (round 16)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `066fbdb18dc031ef414bbe0a63188f6a797f6a69...d1f7008d3e1cf77fe7abcaa082f795820e3364e4` (worktree mode, detached checkout, tree clean before this report). The changes since the last reviewed head 82f34b8e were read line by line. Of the older code I read the output, runner, part, CLI and advisory modules and the secrets and report code of the core module; the shell and Node readers rest on the earlier rounds and the tests.
Spec: docs/specs/SPEC-0410-spec-security-audit-with-remediation.md (as it stands; unsigned amendments tracked by fu-amend-security-audit-with-remediation, no signature recorded here).

security_relevant: true

```yaml
review:
  scope: 066fbdb18dc031ef414bbe0a63188f6a797f6a69...d1f7008d3e1cf77fe7abcaa082f795820e3364e4
  spec: docs/specs/SPEC-0410-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-output.mjs:287 textReader, security-audit-runner.mjs:96 answerReader, security-audit-part.mjs:104; TEST-9501 green; round 15 repro-alias exit 0" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs readLog, scanHistorySecrets; TEST-9502 green; 80,000 commits with 15 files each read complete" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs:165 affectedOf, :226 inRange; TEST-9503 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit-part.mjs:80-87, verdictOf; TEST-9504 green; names without a shape are not told apart, F1" }
      - { ac: Spec-AC-05, call: compliant, citation: "security-audit-part.mjs:134, best-effort in every report; TEST-9505 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "security-output.mjs:233 ask, security-advisories.mjs:360 decide; TEST-9506 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs:203 rescan, :340 checkFixed; TEST-9507 green; round 12 repro 0 DEFECT" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs:193 requireNoOpenBatch, :381 verify; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "wrappers, PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 51 changed paths map to Will do 1 or 2 or Behaviour changes 1, or are generated or supporting files" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, id: F1, file: .aai/scripts/security-audit.mjs, line: 170, issue: "the terminal line counts different note texts, not names, so for names without a shape its number is wrong", failure_scenario: "a package.json with five held names that have no shape of a name: the terminal says 1 package name held back, the Coverage row beside it says 5" }
      - { rank: NON-BLOCKING, id: F2, file: docs/specs/SPEC-0410-spec-security-audit-with-remediation.md, line: 143, issue: "D11 says that a message has one of seven kinds; the code has six", failure_scenario: "a reader who checks the closed schema against the spec looks for a kind that does not exist" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape, and regular advisories do not count as odd", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "on Windows the process tree is ended (taskkill) and the default sweep command works", closes_with: "a run of TEST-9504 and of --verify on Windows" }
    - { claim: "the limit of 10 minutes ends a part at that time", closes_with: "one run of the real limit; the tests replace it by a short one" }
    - { claim: "the containment behaves the same on Linux", closes_with: "a green CI run on this head; this review ran on macOS only" }
  overall: pass
```

## Findings

No BLOCKING finding.

### F1 (NON-BLOCKING): the number of names held back can be wrong on the terminal

Probe: /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r17/keep/probe-held.mjs <root> (exit 1)

| Case | Terminal line | Coverage row | Notes in the report |
|---|---|---|---|
| five plain names | 5 | 5 | 5 |
| five names without a shape, one file | 1 | 5 | 1 |
| one name without a shape, in three files | 3 | 1 | 3 |

A name without a shape is shown as "(withheld)" with its place, so equal texts become one note. D7 asks for one line with the number of names. The verdict stays INCOMPLETE, the part stays partial, nothing is sent, and the right number stands in the Coverage row. The merged notes are older than this round; the terminal line that counts them is new.
Fix: take the number that the part already counts for its Coverage row.
Disposition: promote to a follow-up (suggested: fu-security-audit-held-count, P3), or remediate with the next change to this file.

### F2 (NON-BLOCKING): the spec counts one message kind too many

security-audit-runner.mjs:104 has words, at, found, row, stopped and done. The spec says seven.
Disposition: correct the word with the next edit of the spec, under the same follow-up.

## Findings of round 15

| Finding | At this head |
|---|---|
| F1, a text of the source marked as checked | fixed at the cause. The parent takes no marker: it accepts only sentences found in the audit's own source and puts each raw value through its shape. repro-alias exit 0 |
| F2, progress counted as an answer | fixed; 80,000 commits with 15 files each: complete in 18 s |
| F3, an odd entry skipped in silence | fixed; unknown, named in a note, part partial. probe-eco as expected |
| F4, a deep alias ended the part | fixed with F1 |

The new message form adds a risk of its own: a sentence or shape the parent does not accept would cost a whole part. I looked for that in two ways and found none:

- keep/probe-roundtrip.mjs: all 167 sentences of the four modules are accepted, and 20,000 random texts read the same on both sides.
- keep/probe-errors.mjs: 11 runs through the rarer messages (unreadable, missing and oversized files, gaps of most kinds, wrong marks, five kinds of bad answer, a closed port). No part was lost, and each reason was the right one.

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 passed.
- Repros of rounds 11 to 15: no defect.
- A loop put into a copy of the scripts with a limit of 3 s (the validator's probe-fault.mjs): exit 4, report written, no process left.
- The tool over this repository with `--offline`, report in scratch, counts only: exit 0, 90 findings, both secrets parts `complete`, both pattern parts `best-effort`.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0. EVENTS, decisions and test-runs ledgers keep the base as an exact prefix.
- Not run: a full sweep and the mutation gate; for both I rely on the validation report.
- No external network, only loopback servers. No product file changed. No generated script was run by a shell. At the end no process had its working directory under the scratch folder of this review, and no audit process was left.

## Next steps

Record the disposition of F1 and F2, then go on to the pull request. CI on Linux closes one of the open points above.

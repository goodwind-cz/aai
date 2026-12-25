# Code review: security-audit-with-remediation (round 15)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `066fbdb18dc031ef414bbe0a63188f6a797f6a69...82f34b8e041131cb4e2c80cc778ca865f74f939e` (worktree mode, detached checkout, tree clean before this report). The changes since the last reviewed head 4dc13819 were read line by line; the older code was read where they touch it and otherwise rests on the earlier rounds and the tests.
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (as it stands; unsigned amendments tracked by fu-amend-security-audit-with-remediation, no signature recorded here).

security_relevant: true

```yaml
review:
  scope: 066fbdb18dc031ef414bbe0a63188f6a797f6a69...82f34b8e041131cb4e2c80cc778ca865f74f939e
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: non-compliant, citation: "F1: an alias of an advisory answer is shown without its D10 shape; security-output.mjs:253, security-audit-part.mjs:103. The rest holds, TEST-9501 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs readLog, scanHistorySecrets; TEST-9502 green; a very large history reads not completed, F2" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs affectedOf, inRange; TEST-9503 green; limit F3" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit-runner.mjs runPart; TEST-9504 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "best-effort in every report, never complete; TEST-9505 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "security-output.mjs ask, security-advisories.mjs decide; TEST-9506 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs rescan, checkFixed; TEST-9507 green; round 12 repro 0 DEFECT" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs requireNoOpenBatch, verify; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "wrappers, PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 50 changed paths map to Will do 1 or 2 or Behaviour changes 1, or are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: F1, file: .aai/scripts/lib/security-output.mjs, line: 253, issue: "any object with the key $text in a message of a part becomes a Text, and a Text passes every shape; the raw aliases of an advisory answer go through that message", failure_scenario: "the advisory source answers aliases [{\"$text\": \"<any text>\"}]: that text stands in the .json report and in the --json output" }
      - { rank: NON-BLOCKING, id: F2, file: .aai/scripts/lib/security-audit-runner.mjs, line: 119, issue: "the progress messages (the name of each file that is read) count toward the 64 million characters of an answer", failure_scenario: "a history of 80,000 commits with 15 files each: secrets in history reads not completed after 15 s, with the false reason that it found more than one report can hold; the previous head read it complete in 17 s" }
      - { rank: NON-BLOCKING, id: F3, file: .aai/scripts/lib/security-advisories.mjs, line: 169, issue: "an affected entry whose package or ecosystem has an odd type is skipped in silence when another entry matches", failure_scenario: "a second entry with ecosystem {\"a\":1} and the range from 0: version 1.0.0 reads no (false positive) instead of unknown" }
      - { rank: NON-BLOCKING, id: F4, file: .aai/scripts/lib/security-audit-part.mjs, line: 103, issue: "raw aliases of any depth are turned into JSON", failure_scenario: "an alias that is a list 5,000 deep ends the part: exit 4, advisories not completed, its findings lost; contained" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "on Windows the process tree is ended (taskkill) and the default sweep command works", closes_with: "a run of TEST-9504 and of --verify on Windows" }
    - { claim: "the limit of 10 minutes ends a part at that time", closes_with: "one run of the real limit; the tests replace it by a short one" }
    - { claim: "the containment behaves the same on Linux", closes_with: "a green CI run on this head; this review ran on macOS only" }
  overall: fail
```

Repro files are in /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r16/keep/. Each takes the repository root as its first argument.

## Findings

### F1 (BLOCKING): text of an advisory answer is shown without its shape

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r16/keep/repro-alias.mjs (exit 1 on this head, exit 0 on 4dc13819)

A part sends a Text to the parent as `{ "$text": ... }`, and `told()` turns every object with that key back into a Text. `publish()` lets a Text through every shape. The parts check most values for being plain strings, but `aliases` is passed on as the source gave it, and the runner only checks that it is a list. So the source decides that its own text is trusted.

| Alias in the answer | 4dc13819 | This head |
|---|---|---|
| a plain text without the shape of an id | not shown | not shown |
| the same text in `{ "$text": ... }` | not shown | shown in the .json report and with --json |

Only texts that match SECRET_PATTERNS are still withheld. The repro plants an invented value that the shapes withhold but SECRET_PATTERNS does not know.

Reach: only the advisory source can do this, not a file of the repository. The Markdown report does not show aliases. I found no other field with this path: names, versions, files and the advisory id must be plain strings.
Why it blocks: D10 gives an advisory id a shape, D4 says that parsed JSON from the source is not trusted, and TEST-9501 counts the advisory answers among the places where a secret must not come out. Spec-AC-01 itself says "text read from a file"; I read it with D10 and the Test Plan. The guard worked before this round.

Fix, tried in a scratch copy (repro exit 0): keep only aliases that are strings in the part, and require a list of strings in the runner. It fixes F4 as well.
Disposition: remediate in tree, with this case in TEST-9501.

### F2 (NON-BLOCKING): a very large history can no longer be read

Repro: /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r16/keep/repro-big-history.mjs <root> 80000 15 (exit 1 on this head, exit 0 on 4dc13819)

| Commits x files | 4dc13819 | This head |
|---|---|---|
| 20,000 x 10 | not run | complete, 4 s |
| 60,000 x 12 | not run | complete, 12 s |
| 80,000 x 15 | complete, 17 s | not completed, 15 s |

Each file of each commit sends its name, about 70 characters here. The limit is reached at roughly 900,000 file changes, or fewer with longer paths. This repository has about 18,000. The result is contained: the report is written, the part says so, exit 4. I do not count such a size as a normal repository; if the orchestrator does, this blocks as well. The reason given is false, and a repeated run cannot help.
Fix, tried in the same copy (complete in 18 s): count only the other messages.
Disposition: remediate in tree with F1.

### F3 (NON-BLOCKING): an odd entry is skipped in silence

Probe: /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r16/keep/probe-eco.mjs. A package name of an odd type gives `unknown`, as D4 says. An ecosystem or a package of an odd type gives `no` when another entry of the advisory matches and does not cover the version. D4 says that such a value is never skipped in silence. An entry without a package can be regular (commit ranges only), so that case needs a decision, not only a check.
Disposition: remediate in tree, or promote to a follow-up.

### F4 (NON-BLOCKING): a deeply nested alias ends the advisory part

Third case of repro-alias.mjs. On 4dc13819 the same answer gave a complete part with its finding.
Disposition: remediate in tree, solved by the fix of F1.

## Scope of this round

| Point | Result |
|---|---|
| F1 to F4 of round 14 | fixed; all repros exit 0. F2 of that round leaves F3 and F4 above |
| Shortening hides no detector match | yes in 36,000 comparisons: 12,000 random lines of 1,100 to 4,100 characters or more, each under three file names, given to the detector whole and to the audit; none missed |
| Containment | holds: report written, findings kept, steps refused, nothing left after SIGHUP, SIGTERM, SIGINT and SIGKILL to the audit |
| No switch leads to a fault | yes; code read |
| "1 line" wording | yes |
| No new detections | none seen |

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 passed.
- Repros of rounds 11 to 14: no defect.
- The tool over this repository with `--offline`, report in scratch, counts only: exit 0, 90 findings, both secrets parts `complete`, both pattern parts `best-effort`.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0. EVENTS, decisions and test-runs ledgers keep the base as an exact prefix.
- Not run: a full sweep and the mutation gate.
- No external network. No product file changed. No generated script was run by a shell. At the end no process had its working directory under the scratch folder of this review, and none of the probe processes was left.

## Next steps

Fix F1, and F2 and F4 with it; decide F3. Then validate and review again.

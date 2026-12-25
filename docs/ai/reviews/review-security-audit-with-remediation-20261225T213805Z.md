# Code review: security-audit-with-remediation (round 14)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `066fbdb18dc031ef414bbe0a63188f6a797f6a69...4dc13819509df0cf17b91ac230adeabf4ccfb5d4` (worktree mode, detached checkout, tree clean before this report).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (as it stands; unsigned amendments tracked by fu-amend-security-audit-with-remediation, no signature recorded here).

security_relevant: true

```yaml
review:
  scope: 066fbdb18dc031ef414bbe0a63188f6a797f6a69...4dc13819509df0cf17b91ac230adeabf4ccfb5d4
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-audit-core.mjs piecesOf, SecretScanner, scanTrackedSecrets; TEST-9501 green; limit F4" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs readLog, scanHistorySecrets, scanHistoryKeys; TEST-9502 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs versionSet, affectedOf, inRange; TEST-9503 green; a malformed advisory is F2" }
      - { ac: Spec-AC-04, call: non-compliant, citation: "F2: a malformed advisory answer, or an odd value in a package file, ends the run with no report; security-advisories.mjs:79, 131, 180, 530, 562" }
      - { ac: Spec-AC-05, call: compliant, citation: "best-effort in every report, never complete; TEST-9505 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "security-advisories.mjs decide, isPublicEntry; TEST-9506 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs notJudged, checkFixed; core secretLines, lineKeys; round 12 repro 0 DEFECT; TEST-9507 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs requireNoOpenBatch, verify; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "wrappers, PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 47 changed paths map to Will do 1 or 2 or Behaviour changes 1, or are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: F1, file: .aai/scripts/lib/security-advisories.mjs, line: 477, issue: "each value below a key searches the words of all keys above it again, so the time grows with keys times values", failure_scenario: "a package.json of 40 KB with one long key above a list: the report with --offline takes 19 s; the limit for this file is 8 MiB" }
      - { rank: BLOCKING, id: F2, file: .aai/scripts/lib/security-advisories.mjs, line: 562, issue: "String() of a value that is no text can throw, and nothing catches it", failure_scenario: "a dependency, lock version or advisory event whose value is {\"toString\":1}: the audit stops with exit 4 and writes no report, also not for secrets" }
      - { rank: NON-BLOCKING, id: F3, file: .aai/scripts/lib/security-audit-core.mjs, line: 116, issue: "lines up to 2048 characters reach the detector as they are, and its time grows with the square of the line", failure_scenario: "a 4 MiB file named secrets.txt with crafted lines of 2,040 characters takes 21 s; ordinary text of that size 0.7 s" }
      - { rank: NON-BLOCKING, id: F4, file: .aai/scripts/lib/security-audit-core.mjs, line: 120, issue: "on a line above 2048 characters the middle of a run of more than 512 word characters is dropped before the detector reads it", failure_scenario: "a session key id (ASIA) or a server token (ghs_) in such a run is not reported, and the part reads complete" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "a tracked file whose name is not valid UTF-8 is read", closes_with: "a run on Linux" }
    - { claim: "the secrets part is as fast with gawk or mawk", closes_with: "keep/rate.mjs on Linux; this machine has only the macOS awk" }
  overall: fail
```

Repro files are in /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r15/keep/. Each takes the repository root as its argument.

## Findings

### F1 (BLOCKING): the package part is slow on a long key or on deep nesting

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r15/keep/repro-slow-manifest.mjs (exit 1)

`installs` calls `everyWord` with the text of all keys above a value, once for each value. Whole report with `--offline`:

| File | 20 KB | 40 KB | 80 KB | 160 KB |
|---|---|---|---|---|
| package.json, unknown field, deep nesting | 0.4 s | 1.2 s | 4.5 s | 22.4 s |
| package.json, unknown field, long key above a list | 5.2 s | 19.3 s | | |
| package.json, overrides, long key above a list | 3.4 s | 12.8 s | | |
| package-lock.json, unknown field, deep nesting | 0.4 s | 1.2 s | 4.7 s | 17.5 s |
| control, many short entries | 0.1 s | 0.1 s | 0.1 s | 0.1 s |

This meets the rule of the spec: more than 10 s, far inside the limit of 8 MiB, and growth faster than the size. The input is crafted, not one that occurs by itself. The code is older than this round. D5 promises linear time "also in the secrets and package parts". The growth test in TEST-9503 repeats one unit at a time, so it has no long key together with many values, and its nested cases hold no value at each level.

Fix, tried in a scratch copy (keep/tryfix.mjs; every shape 0.1 s, TEST-9503, 9504 and 9506 green): keep the keys as a chain and search the words of each key once.
Disposition: remediate in tree, with these shapes in TEST-9503.

### F2 (BLOCKING): a value of an odd form ends the audit without a report

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r15/keep/repro-crash.mjs (exit 1)
Second repro, for the advisory answers, over a server on 127.0.0.1: /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r15/keep/repro-crash-osv.mjs (exit 1).

`String(x)` throws when x is an object with its own `toString` field, or a list nested some 20,000 deep. Places seen: lines 79, 530 and 562 (files), 131 and 180 (advisory answers); line 234 (severity) throws in a direct call.
The run stops with exit 4 and no report, so the results of the secrets part are lost too. The spec says otherwise three times: exit 4 means "report written, but a part failed" (D6), a malformed advisory source is `failed` (D7), and an event or a field of another form gives `unknown` (D4). It fails loudly, so nothing reads as clean. The code is older than this round.

Fix for the files, tried in the same scratch copy (repro-crash.mjs exit 0): read such a value as an address when it is no text. The advisory side needs the same check and was not tried. A guard around the package part that turns any unexpected error into `failed` would keep the report in every case.
Disposition: remediate in tree, with cases in TEST-9503 and TEST-9504.

### F3 (NON-BLOCKING): crafted lines just below 2048 characters are slow

Only lines above 2048 characters are shortened. Secrets part, lines of 2,040 characters, 1, 2 and 4 MiB:

- secrets.txt, a run of key id beginnings: 5.1, 10.6, 21.2 s
- any .txt, a key name and a run of blanks: 3.7, 7.6, 15.4 s
- ordinary text in secrets.txt: 0.2, 0.3, 0.7 s

The time follows the size of the file, so I do not count this as slow growth; only the rate is bad. If the orchestrator reads the 10 s of the rule as a plain limit for one file, this blocks as well.
Fix: shorten runs of blanks on every line and lower LONG_LINE. Not tried.
Disposition: remediate in tree with F1, or promote to a follow-up.

### F4 (NON-BLOCKING): two token shapes can be missed inside a very long run

ASIA key ids and ghs_, ghu_ and ghr_ tokens are known only to the detector, not to SECRET_PATTERNS. In a run of more than 512 letters, digits and `_.+/-` on a line above 2048 characters, the middle is dropped before the detector reads it. Probe with invented values (keep/probe-crash.mjs): reported on a short line, not reported inside the run, coverage `complete`. D2 states the shortening; the text in LIMITS names only key names, not these tokens.
Fix: look for these shapes in the whole line, or name them in LIMITS.
Disposition: remediate in tree, or promote to a follow-up.

## Scope of this round

| Point | Result |
|---|---|
| F1 to F3 of round 13 fixed | yes; all three repros exit 0 |
| No slow growth in any part | no, F1 |
| Size limits: a file beyond them is named and never clean | yes; code read, TEST-9501 and TEST-9504 green |
| No digest for a line that the secrets part reports | yes; the word `reader`, and a named reader is needed; header, D8 and product doc agree |
| No new detections | none seen |

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 passed.
- Repros of rounds 11, 12 and 13: no defect.
- keep/rate.mjs: 2322 shapes for the secrets part at 128 KB each, slowest 0.7 s.
- The tool over this repository with `--offline`, report in scratch, counts only: exit 0, 90 findings, both secrets parts `complete`, both pattern parts `best-effort`.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0. EVENTS, decisions and test-runs ledgers keep the base as an exact prefix.
- Not run: a full sweep and the mutation gate.
- No external network. No product file changed. No generated script was run by a shell. At the end no process had its working directory under the scratch folder of this review.

## Next steps

Fix F1 and F2 with cases in the tests, decide F3 and F4, then validate and review again.

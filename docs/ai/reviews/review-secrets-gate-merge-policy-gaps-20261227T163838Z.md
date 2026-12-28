# Code review: secrets-gate-merge-policy-gaps

Scope: `git diff 7ec4d78c..HEAD` (HEAD a64170f8), worktree `secrets-gate-merge-policy-gaps`. Spec:
`docs/specs/SPEC-0416-spec-secrets-gate-merge-policy-gaps.md`, intake `docs/issues/ISSUE-0181-secrets-gate-merge-policy-gaps.md`.
The dispatch prompt did not characterise findings. The validation reports were read after this view was formed.

```yaml
review:
  scope: "git diff 7ec4d78c..HEAD"
  spec: docs/specs/SPEC-0416-spec-secrets-gate-merge-policy-gaps.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "pre-commit-checks.sh:764-767 table, csv() ; security-audit-core.mjs pathRules; TEST-9805 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "pre-commit-checks.sh xml(), ak==5; TEST-9806 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "pre-commit-checks.sh armor(), pkscan, pend branch; TEST-9807 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "pre-commit-checks.sh pcc_max block (~690-712); audit nearCatchAll; TEST-9808 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "scan()/PIECE/CTX/VMAX; 0.5 MB one-line json 0.24 s, 1 MB of one word 11 s, linear at 125k/250k/500k/1M; TEST-9809 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "R1NEW + strong(); TEST-9810 green; tracked-tree run flags exactly the 5 lines allowlisted" }
      - { ac: Spec-AC-07, call: compliant, citation: "TEST-4093; own differential: 4000 short + 300 long lines, new gains only under the four keys, loses nothing" }
      - { ac: Spec-AC-08, call: cannot-verify, citation: "only the macOS awk is on PATH here; TEST-4101 passes under it; gawk/mawk legs not run" }
      - { ac: Spec-AC-09, call: compliant, citation: "merge-policy.mjs runCheck unbound/stateOfRide, readStateStatus; TEST-9801 green" }
      - { ac: Spec-AC-10, call: compliant, citation: "rideOfPr, linkedPrs; TEST-9802 green (all reasons, both list forms, CRLF)" }
      - { ac: Spec-AC-11, call: compliant, citation: "NO_RIDE passed to runSweepCheck; TEST-9803 green; real lane-gate takes the absent path as ceremony 3 (rc 0)" }
      - { ac: Spec-AC-12, call: compliant, citation: "globToRegExp flags 'su'; TEST-9804 green" }
      - { ac: confirmed-scope, call: compliant, citation: "every path maps: gate/audit/policy/allowlist/tests/docs to Will do 1-7; spec-lint.mjs and validation-waiver.mjs renames to item 5 (the new rule would flag the constants); hooks-overlay fixtures to item 6; INDEX/overview/EVENTS/decisions are generated or ledger. Nothing from Won't do (no entropy, no new vendor token, no merger change, no CI gate)." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/merge-policy.mjs, line: 1337, issue: "a last_validation.ref_id or code_review.scope_ref_id that joins several refs (a/b) never equals the intake id, so the status is ignored", failure_scenario: "a ride validated under a joined ref_id is denied by every lane with validation_pass/review_pass; fails closed, but is not in the doc" }
      - { rank: NON-BLOCKING, file: .aai/scripts/merge-policy.mjs, line: 1778, issue: "a ride with a spec but no intake (--spec only, or focus without primary_path) has intakeMeta.ref null, so STATE validation/review never count", failure_scenario: "a lane with validation_pass and no intake_types denies a legitimately bound spec-only ride; the product doc says nothing of it" }
      - { rank: NON-BLOCKING, file: .aai/scripts/merge-policy.mjs, line: 1128, issue: "an intake id written with quotes (id: \"x\") is not unquoted by readIntakeMeta, so it never equals the unquoted focus ref", failure_scenario: "STATE of a ride with a quoted intake id is not counted; fails closed" }
      - { rank: NON-BLOCKING, file: .aai/scripts/pre-commit-checks.sh, line: 330, issue: "speed cliffs on crafted one-line input (validation N6/N7): 125 KB of repeated PGP marker+Comment takes ~15 s, 1 MB of one word ~11 s on the macOS awk", failure_scenario: "a minified or base64 one-liner of 1 MB makes each commit take about 10 s; linear, no secret missed; recommended disposition: accepted residual (P3 cost)" }
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-0416-spec-secrets-gate-merge-policy-gaps.md, line: 109, issue: "Acceptance Criteria Status rows are still 'planned' with no evidence and Test Plan rows 'pending', although the tests exist and pass", failure_scenario: "close ceremony or docs audit reads an unfinished spec; update at close" }
      - { rank: NON-BLOCKING, file: docs/ai/EVENTS.jsonl, line: 6558, issue: "two identical doc_lifecycle draft->implementing events for the spec", failure_scenario: "harmless duplicate telemetry; recommended disposition: leave" }
  cannot_verify:
    - { claim: "the gate gives the same CHECK 2 output under gawk and mawk (Spec-AC-08)", closes_with: "run test-aai-pre-commit-checks.sh on a host with gawk and mawk on PATH (the validator reports it did)" }
    - { claim: "the live flow: close ceremony stamps links.pr in a commit that is pushed, and the pr_sweep record stays valid for that head", closes_with: "one real ride after merge: close, push, then merge-policy --check against the real PR" }
    - { claim: "mutation cells of TEST-9801..9810 and 4093/4101 each redden their test", closes_with: "node .aai/scripts/mutation-gate.mjs --spec <spec> (not rerun; evidence is local-only)" }
    - { claim: "Windows/CI behaviour of the three suites", closes_with: "CI run of the PR" }
    - { claim: "owner sign-off on the three post-freeze amendments (SPEC-0316, SPEC-0207, D4 of this spec)", closes_with: "fu-amend-* follow-ups signed by the owner" }
  overall: pass
```

security_relevant: true

## Evidence

- Suites run in the worktree under `env -u AAI_ROLE`: test-aai-merge-policy.sh (rc 0), test-aai-pre-commit-checks.sh (rc 0, 447 s), test-aai-hooks-overlay.sh (rc 0).
- Differential of the awk program of origin/main (7ec4d78c) against HEAD: 4000 generated short lines and 300 long lines (1-21 KB, a credential inserted at a random offset), modes nh/ak 0:1, 1:1, 1:2 (plus 1:3, 1:5 on long lines): the new program loses no finding. It gains only lines under token/secret/pwd/access_key keys in ordinary mode (ak=1, nh=0), as D5 says; in name-hit data mode (1:2) it gains nothing.
- The new gate over all 2859 tracked files in ordinary mode flags 5 lines beyond the old one: exactly the 5 fingerprints added to docs/ai/secrets-allowlist.txt (made-up constants and one shell path under PWD). The allowlist entries are content fingerprints, so they exempt only those lines.
- Gate and audit: ak mapping (`pcc_anykey*(1+pcc_anydata)` -> 2..5) matches pathRules codes 12..15; the template-suffix rule, `.env.*` precedence and the prefilter (`.` for tables and XML) agree. Remaining divergences on rare globs are the filed follow-up fu-sg-allowlist-gate-audit-parity.
- Bash 3.2: `${pcc_g//\\/\\\\}` checked under /bin/bash 3.2.57; the new loop uses only POSIX tests and `case`. Awk: only POSIX features (no gensub/strtonum), recursion in scan() is plain.
- Timing, macOS awk: 0.5 MB one-line credentials.json 0.24 s (CHANGELOG says under one second: true); "A" x 125k/250k/500k/1M = 1/3/6/11 s (linear).
- Merge policy: legitimate close output (`links:\n  pr:\n    - 800`) is read by linkedPrs; `TBD`, empty, `commits:` lists, 210 vs 21 deny. No path allows with another ride's inputs: with the ride unbound, spec = nonexistent path, intake = null, state = nonexistent path for the sweep, and readStateStatus returns null when the intake id is null.
- Docs and CHANGELOG: each statement checked against the code (four keys and the digit-or-symbol rule, catch-all wording, `ride=not_bound` codes, `max_ceremony: 3` consequence). Nothing explains a bypass beyond the already documented fingerprint allowlist. The "plain word under the four keys passes in ordinary files" lines are stated as limits of an owner decision (SPEC D5 / Superseded criteria).
- Needless code: none found. The two constant renames are required by the new rule itself.

## Warning dispositions (H6)

- N-merge-1/2/3 (joined ref, spec-only ride, quoted id): promote to one follow-up ref or add a sentence to the policy product doc; fail closed, no false record.
- N-speed: accepted residual P3 (no secret missed, linear, validation N6/N7).
- N-spec-table, N-events: remediate at close (status rows) / leave.

## Next steps

PR may open. Owner to see the three unsigned post-freeze amendments (fu-amend-*).

## Review of the fixes after the pull request was opened

Two findings of the review bot on pull request 808, both real, both fixed with a test that failed first:

- `merge-policy.mjs`: the path that stands for "no ride of this pull request" lies below `.git` now, where git tracks nothing (TEST-9803).
- `security-audit-core.mjs`: a tag and its value reach the detector in one piece, also in a long line; no piece got longer (TEST-9806, TEST-9501).

Independent review of this delta (claude-sonnet-5-5): pass, twice, no BLOCKING finding. The second round judged the final form of the audit fix; the first form was slower and was replaced. Each new assertion was seen red without its fix.
Not verified: other awks than the one of macOS for the audit fix, and a run in a git worktree.

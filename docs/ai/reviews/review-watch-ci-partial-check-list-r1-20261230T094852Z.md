# Code review r1: watch-ci-partial-check-list

```yaml
review:
  scope: "git diff cb0919e0...d993a577 (whole diff, branch fix/watch-ci-partial-check-list)"
  spec: docs/specs/SPEC-0426-spec-watch-ci-partial-check-list.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "watch-ci.mjs hold block (incomplete -> degrade exit 3); github-checks.mjs unreported filter; TEST-8701, TEST-8707 pass" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-8702 (7 holds, 4 first-poll settles); live PR 821/824/825 each settle on the first poll" }
      - { ac: Spec-AC-03, call: compliant, citation: "watch-ci.mjs QUIET_POLLS=3, samePolls; TEST-8703" }
      - { ac: Spec-AC-04, call: compliant, citation: "github-checks.mjs context sources, 403/404 -> unreadable, others fail; TEST-8704" }
      - { ac: Spec-AC-05, call: compliant, citation: "completeness:!reportedOnly in watch-ci.mjs, release-finish.mjs passes --required-reported; TEST-8705" }
      - { ac: Spec-AC-06, call: compliant, citation: "failed branch precedes the hold in watch-ci.mjs; TEST-8706" }
      - { ac: Spec-AC-07, call: compliant, citation: "azurePoll untouched, prRun/incomplete undefined there; TEST-9881 PASS (run by reviewer)" }
      - { ac: Spec-AC-08, call: compliant, citation: "docs/product/release-command-finish.md, CHANGELOG.md single [unreleased] entry; TEST-8708" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path supports the one Will do item (reader, watch, release caller, docs, tests, fixture, suite-map, ledgers/INDEX); Behaviour changes line matches the 30 s delay" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/github-checks.mjs, line: 296, issue: "a transient 5xx or rate-limit answer from the two context endpoints is an immediate exit 3, with no retry", failure_scenario: "a watch that waited most of its hour on a pending suite gets one 502 from the branch endpoint on the poll that would have passed and exits 3 instead of polling again" }
    
  cannot_verify:
    - { claim: "the 30 s settling delay (3 polls) is long enough for a repository whose first pull request run appears later than 9 s after the push", closes_with: "run-creation latency over more repositories than this one (spec names this as residual risk)" }
    - { claim: "behaviour on a head whose required context comes from a non-Actions app with a different name than the stored context", closes_with: "a live PR on such a repository" }
    - { claim: "the full sweep and CI on Linux/Windows", closes_with: "the separate sweep clone and the PR checks" }
  overall: pass
```

security_relevant: false

## Scope and method

Whole diff read, with callers (`watch-ci.mjs`, `release-finish.mjs`, azure reader unchanged). Run by the reviewer: `test-aai-current-head-ci.sh` (rc 0, all TEST-87xx PASS), `test-aai-platform-adapter.sh TEST-9881` (PASS), `spec-amend list --strict` (rc 0). Own probes against the live API, read-only: `watch-ci.mjs` on merged PRs 821, 824 and 825 in all three modes (default, `--required`, `--required-reported`) each settled on the first poll with exit 0. PR 821 contains the cancelled and replaced run of the original defect, so the replaced-cancelled case is not a false hold in practice. The repository's three required contexts all exist by name on a PR head, so D2 does not hold forever here.

## Checks that found nothing

- Operator precedence of the `unreported` filter (`A || (B && C && D)`) matches D1 as amended.
- Run list read before check runs (D1 ordering), once more after the cancelled-run re-read; the release reads do not fetch it without a cancelled run (`completeness` off).
- Rules pages from `--paginate --slurp` flatten correctly, including the empty `[[]]` answer seen live.
- Context names deduplicate across `contexts` and `checks`.
- Amendments: D1 change and the TEST-8706 mutation are recorded unsigned with follow-up `fu-amend-watch-ci-partial-check-list` (open), as the additive-with-disclosure convention requires; the owner sign-off stays owed.

## Finding disposition (H6)

NON-BLOCKING 1 (no retry on a transient context-read failure): recommended disposition promote-to-follow-up (P3) or `accepted residual: it fails closed to exit 3, the spec states any other failed read is exit 3, and a rerun costs one command`. The orchestrator records it.

## Next steps

Pass on both verdicts. Owner sign-off on the D1 amendment remains open under `fu-amend-watch-ci-partial-check-list`; the full sweep and CI are outside this review.

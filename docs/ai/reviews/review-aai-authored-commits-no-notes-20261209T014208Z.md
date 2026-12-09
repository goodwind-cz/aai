```yaml
review:
  scope: "git show c79c30b1 (branch fix/aai-commits-no-notes; merge b3422a8c brings origin/main only and leaves every reviewed file unchanged)"
  spec: docs/specs/SPEC-0350-spec-aai-authored-commits-no-notes.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: "tests/skills/lib/release-notes-docs.test.mjs:169-230 TEST-6431 (inventory, one entry per site, no-notes literal through hasNoNotesReason, unlisted fake site named file:line); green" }
      - { ac: Spec-AC-02, call: compliant,
          citation: ".aai/scripts/aai-release.mjs:218, .aai/scripts/release-finish.mjs:727; TEST-6432 (subject unchanged, body accepted) + TEST-6431 static pin of release-finish; DB-07 TEST-3522 green with widened regex" }
      - { ac: Spec-AC-03, call: compliant,
          citation: ".aai/scripts/intake-doc-submit.mjs:254; TEST-6433 in tests/skills/lib/intake-doc-pr.test.mjs (reads pushed branch head on the bare remote); green" }
      - { ac: Spec-AC-04, call: compliant,
          citation: ".aai/scripts/release-notes-gate.mjs:23-44, single call .aai/scripts/release-finish.mjs:245 after hasNoNotesReason; TEST-6434 all 9 shapes as specified; green" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/lib/release-notes-docs.test.mjs, line: 253,
          issue: "TEST-6434 does not pin the `paths.includes('.aai/system/AAI_PIN.md')` conjunct of rule (a), the conjunct that stops a false exemption",
          failure_scenario: "Mutation run by the reviewer: drop that conjunct in a scratch copy, then TEST-6434 still passes (pass 1 fail 0). With the conjunct gone, any downstream commit with a hand edit only under .aai/ (pin unchanged but stamped by an earlier sync) would be exempted silently. No fixture commit is layer-only without changing the pin." }
      - { rank: NON-BLOCKING, file: tests/skills/lib/release-notes-docs.test.mjs, line: 187,
          issue: "The TEST-6431 detector only sees single-line argv forms in JS files. A multi-line argv element (`'commit',` alone on a line), a JS shell string (execSync(`git commit -m x`)) and `\"$GIT\" commit` in sh all go undetected. The test name claims 'every commit call site'.",
          failure_scenario: "A future script adds `execSync(`git commit -m ${m}`)` or a multi-line spawn array. The inventory test stays green and the release audit later lists that commit as missing notes (the #636 class comes back). Reviewer probe confirmed all three forms return false. An independent broad grep of .aai/scripts today finds no missed site, so the current claim holds; only the ratchet is weak." }
      - { rank: NON-BLOCKING, file: .aai/scripts/release-notes-gate.mjs, line: 38,
          issue: "Rule (a) witness assumes the pin is tracked; current aai-sync appends `.aai/` to the downstream .gitignore (.aai/scripts/lib/gitignore-block.mjs:135)",
          failure_scenario: "In a downstream that installed with a current sync, .aai/system/AAI_PIN.md is never committed. Its vendored-update commits (root shims, .claude/.codex non-skill files, .github) do not change the pin, so they stay listed. This fails safe (a false listing, not a false exemption), but the #636 relief does not reach these downstreams. The spec residual-risk line names only older syncs." }
  cannot_verify:
    - { claim: "Rule (a) actually exempts the reporter's (#636) historical vendored-update commits",
        closes_with: "Run release-finish.mjs --audit on the reporting downstream (or a scratch aai-sync install that tracks .aai/) and confirm those commits leave the missing list" }
    - { claim: "TEST-6432 / TEST-6434 behave the same on Windows (Git for Windows paths, --launcher sh, CRLF checkout)",
        closes_with: "A Windows CI leg running tests/skills/test-aai-release-notes.sh. Paths come from git -z (forward slashes), and STAMPED_PIN tolerates CRLF because JS /m `$` treats \\r as a line terminator (reviewer probe), but no Windows run was observed" }
    - { claim: "Product doc (docs/product/release-notes-gate.md) and CHANGELOG entry listed in the inline review scope",
        closes_with: "Not in c79c30b1. Expected in the ship step after LOOP COMPLETE; re-review delta when they land" }
  overall: pass
```

security_relevant: false

# Code review: aai-authored-commits-no-notes

## Scope and spec
- Scope: `git show c79c30b1`. `git diff c79c30b1 HEAD` over release-finish.mjs, release-notes-gate.mjs and the test file is empty, so merge b3422a8c changes nothing reviewed.
- Spec: docs/specs/SPEC-0350-spec-aai-authored-commits-no-notes.md (frozen, D1-D5); intake docs/issues/ISSUE-0140-aai-authored-commits-no-notes.md.
- Dispatch note: the dispatch named areas to "look hard at" but did not pre-rate severity or exclude areas. I reviewed the full commit regardless.

## AC table walk
See the YAML block. All four rows are compliant. Tests the reviewer ran (`env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/<suite>`):
- test-aai-release-notes.sh, rc=0. PASS TEST-6431, 6432, 6433, 6434 and the existing 2706-2935.
- test-aai-intake-doc-pr.sh, rc=0. 19 pass, TEST-6433 included.
- test-aai-release-cut.sh, rc=0. TEST-3522 DB-07 passes with the widened regex.

Deviations from the intake (decided in the spec, not implementation defects): intake Expected Behaviour 2 asks that the aai-update output suggest a `no-notes:` commit message. The intake Verification also lists this. Spec D3 drops it deliberately (the SPEC-0307 byte pin on the `## Next` block) and replaces it with D4 content recognition. The AC mapping covers EB 1, 3 and 4 only. D5 defers prompt-guided commits.

## Correctness notes (no finding)
- aaiAuthoredExemption runs only in the unnumbered branch, after the existing no-notes check. It fails closed on malformed raw records ('' and not exempt). It reads the pin lazily and only when the path conditions hold. A deleted or unreadable pin gives '' and the commit stays listed. A subject alone never exempts: rule (b) also requires every shipped path to be docs/USER_GUIDE.md or under docs/product/. A root script, .aai code or README keeps the commit listed (probe and TEST-6434 'sneak').
- The source repo pin keeps the `<set by sync script>` placeholder, so rule (a) cannot fire here. renderPin writes `- Template commit: <sha>` (LF), which matches STAMPED_PIN. An `UNKNOWN` commit does not match and fails safe.
- Rule (a) accepts residual spoofing by design (D4): a downstream commit that touches the pin plus its own `.github/workflows/*` is exempt (probe: 'feat: deploy' gives 'vendored layer update'). Rule (b) likewise exempts a hand edit to docs/product under a `chore(close): ` subject. Both cover shipped docs or CI only, never shipped code outside the layer. INFO, spec-sanctioned.
- The new no-notes paragraph does not break subject-based identity checks: release-finish.mjs:430/710 and aai-release.mjs:191 compare `%s` only. INFO: release-cut.mjs:97 plan text still shows "Commit message: chore(release): <v>" without the paragraph. This is display only.
- Selector wiring is correct. INFO (pre-existing pattern): `node --test --test-name-pattern` exits 0 when no test matches, so a renamed test would turn the selector green silently.

## Warning dispositions (H6), recommended
1. TEST-6434 conjunct gap: remediate-in-tree (P2). Add a fixture commit with a stamped pin from an earlier commit and a layer-only `.aai/` edit that leaves the pin untouched, expected listed=true. Then add the mutation `sed:s/paths.includes('.aai\/system\/AAI_PIN.md') && //` to the Test Plan.
2. Detector blind spots: promote-to-follow-up-ref (P2), e.g. `fu-release-commit-detector-forms`. Either extend the detection to JS shell strings and multi-line argv (with exempt entries for message strings such as allocate-doc-number.mjs:483), or rename TEST-6431 to "every detected single-line commit call site".
3. Untracked-pin downstreams: promote-to-follow-up-ref (P3), e.g. `fu-vendored-update-untracked-pin`. Either a witness that works when `.aai/` is gitignored, or aai-update `## Next` guidance under a registry re-pin. Also widen the spec residual-risk line.

## Next steps
Orchestrator: record dispositions 1-3 (decisions/follow-ups). If 1 is remediated in-tree, run a delta re-review of the test only.

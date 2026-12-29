# Code review: azure-watch-ci

```yaml
review:
  scope: git diff origin/main...ba91bb20 (branch change/azure-watch-ci, 17 files)
  spec: docs/specs/SPEC-0421-spec-azure-watch-ci.md (intake docs/issues/CHANGE-0319-azure-watch-ci.md)
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/azure-checks.mjs:88-138,160-166; watch-ci.mjs:196-235; TEST-9881 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "azure-checks.mjs:157,160; TEST-9882 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "azure-checks.mjs:69-79,108-121,143-148,167; TEST-9883 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "azure-checks.mjs:101-102,154-156; TEST-9884 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "azure-checks.mjs:17-35,55-66; watch-ci.mjs:141-157; TEST-9885 green" }
      - { ac: Spec-AC-06, call: compliant, citation: "watch-ci.mjs:141-143,158-165; platform-adapter.mjs:527-549; TEST-9886, TEST-9887 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "watch-ci.mjs:158-165 (GitHub branch unchanged); TEST-9888 green; current-head-ci suite green" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/SKILL_PR.prompt.md:379; docs/product/platform-portable-pr.md 'CI watch on Azure DevOps'; CHANGELOG.md one heading; prompt-diet-ledger.sh +9; TEST-9889, TEST-076 green" }
      - { ac: confirmed-scope, call: compliant, citation: "every path maps to Will do 1 (azure-checks.mjs, platform-adapter.mjs, watch-ci.mjs, PROFILES.yaml, tests) or Will do 2 (SKILL_PR, product doc, CHANGELOG, ledger and pins); docs/INDEX.md, EVENTS.jsonl, decisions.jsonl and the spec itself are ceremony files. No unmapped path." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: tests/skills/lib/azure-watch-ci.test.mjs, line: 186, issue: "test names claim a universal negative: TEST-9883 'a verdict of an older push never reads as the current head' and TEST-9885 (line 226) 'anything that cannot be read is exit 3, never a pass'", failure_scenario: "both assert an enumerated list of cases (and one mutation each), not every path; a new unread path could be added with no test failing and the name would still claim coverage" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/azure-checks.mjs, line: 140, issue: "any transient az failure during the up-to-one-hour wait is exit 3 at once; the poll has no retry", failure_scenario: "one network blip at minute 30 abandons the wait, and /aai-pr then has no CI verdict. Same behaviour as the GitHub path (watch-ci.mjs res.error -> degrade), so a parity choice, not a regression" }
  cannot_verify:
    - { claim: "the shapes of Azure answers (policy evaluations, builds, statuses, iterations, `az repos pr policy list --top/--skip` paging) match a real organization", closes_with: "a live run on a real Azure DevOps project (open follow-up fu-azure-live-proof-on-adoption); the spec says simulated answers only" }
    - { claim: "the Status policy type id cbdc66da-9728-4af8-aada-9a5a32e4a226 and settings.statusName/statusGenre are real (not in Microsoft's reference)", closes_with: "a configuration list from a real project with a status check policy" }
    - { claim: "a pull request build's Build.SourceVersion is a merge commit whose parents hold the source head, via commits/get", closes_with: "a real PR build; documented in S6 but not observed" }
    - { claim: "Windows launcher behaviour of the new az calls on a real Windows host", closes_with: "Windows CI leg of the platform-adapter suite (TEST-9887 uses an injected runner)" }
    - { claim: "evidence files docs/ai/tdd/spec-azure-watch-ci/*.txt cited by the AC table", closes_with: "present in the checkout but gitignored; not part of the diff, so not re-verified beyond rerunning the suites myself" }
  overall: pass
```

security_relevant: false

## Preflight and scope

Scope `origin/main...ba91bb20`, checkout clean, branch change/azure-watch-ci at ba91bb20. No dispatch coaching in the prompt. No real Azure organization was called, nobody signed in; one public documentation page was read.

Documentation check: `az repos pr policy list` has `--id`, `--top`, `--skip`, `--org`, `--detect`; `scope()` passes only `--org` and `--detect`, so the call is valid. This matches spec S2.

## Method

Read the full diff, traced D1-D7 against `azure-checks.mjs` and `watch-ci.mjs` (state mapping, head proof by merge-commit parents, iteration filtering of statuses, pagination, order of fail 5 over unverified 3, GitHub path untouched), and reran the suites.

No BLOCKING defect found. Walked in particular: a status posted to an older iteration is dropped before the newest is chosen; a status policy and a build policy that disagree with their proof keep waiting; unverified only surfaces after nothing is pending or failed; the head is re-read after the checks.

## Warning dispositions (recommended; the orchestrator records them)

1. Test names with universal negatives (TEST-9883, TEST-9885): remediate in tree by renaming to what is asserted (e.g. "an older push's verdict is not read as current in the listed cases"). Cheap, no behaviour change. If left, it is P3 assurance-strength with no bite, so `accepted residual: names claim more than the enumerated cases prove; mutation rows in the spec back the main paths` is admissible.
2. No retry on a transient read failure: `accepted residual: parity with the GitHub path, exit 3 is the documented outcome and the ceremony degrades visibly`. Promote to a follow-up only if adoption shows it biting.

Also noted, already recorded in the ledger: `fu-amend-dispatch-state-sweep-202-fe27d9` (P2) owes owner sign-off on the Spec-AC-09 amendment; `fu-azure-live-proof-on-adoption` stays open.

## Commands run (checkout ba91bb20)

- `env -u AAI_ROLE bash tests/skills/test-aai-platform-adapter.sh` rc=0
- `env -u AAI_ROLE bash tests/skills/test-aai-current-head-ci.sh` rc=0
- `env -u AAI_ROLE bash tests/skills/test-aai-prompt-diet.sh` rc=0
- `env -u AAI_ROLE bash tests/skills/test-aai-pr-preflight.sh` rc=0
- `env -u AAI_ROLE bash tests/skills/test-aai-layer-profiles.sh` rc=0
- Not run: test-aai-orchestration-dispatch.sh, the full sweep (as instructed / out of scope).

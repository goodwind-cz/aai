```yaml
review:
  scope: "1f3975da8db00bdd1a8db45878461944dc05cf4b..c28b86a6217445f8039d63cea4f0e8b694aa7fe6 (22 files); publication tree matches except later EVENTS.jsonl append"
  spec: docs/specs/SPEC-0342-spec-release-azure-remote-finish.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-5401; tests/skills/lib/aai-release.test.mjs:1118" }
      - { ac: Spec-AC-02, call: non-compliant, citation: ".aai/scripts/release-finish.mjs:143-153; B-01" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-5403; .aai/scripts/lib/release-submodule-pins.mjs:14-90" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-5404; tests/skills/lib/aai-release.test.mjs:1198" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-5405; .aai/scripts/release-finish.mjs:603-659" }
      - { ac: Spec-AC-06, call: compliant, citation: "tests/skills/test-aai-release-cut.sh and test-aai-release.sh; validation report" }
  code_quality:
    verdict: fail
    findings:
      - rank: BLOCKING
        file: .aai/scripts/release-finish.mjs
        line: 149
        issue: "B-01: Azure origin guard accepts identical rewritten fetch and push URLs even if neither identifies the bound Azure repository. backed-by: repro tests/skills/lib/aai-release.test.mjs"
        failure_scenario: "An insteadOf rewrite changes the recorded Azure origin to the same unrelated reachable Git peer for both fetch and push; confirmation passes identity checking and pushes the release branch to that peer before Azure PR creation fails."
  cannot_verify:
    - { claim: "Live Azure DevOps CLI and PR Update API response, policy, and authorization behavior", closes_with: "A disposable authorized Azure project round trip with real branch policy and annotated tag read-back" }
  overall: fail
```

# Review — release-azure-remote-finish

security_relevant: true

## Scope and evidence

Reviewed the frozen spec, intake, and full 22-file diff from `1f3975da8db00bdd1a8db45878461944dc05cf4b` to immutable proof `c28b86a6217445f8039d63cea4f0e8b694aa7fe6`. The publication checkout contains the same scoped file bytes except a later append to `docs/ai/EVENTS.jsonl`; that append does not alter implementation. The independent validation report `docs/ai/reports/VALIDATION-20261204-release-azure-remote-finish.md` records a full-suite pass (146 green, one optional Hermes skip) and targeted Azure fixtures. Live Azure publication was not exercised.

## Spec compliance

| AC | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | Compliant | TEST-5401 runs the Node CLI and checks plan text, checkout, refs, journal absence, and no `gh` call (`tests/skills/lib/aai-release.test.mjs:1118`). |
| Spec-AC-02 | Non-compliant | The effective Git destination need not match the repository bound through the Azure API. `verifyAzureGitOrigin` permits both resolved URLs when equal even if neither parses as the bound Azure repository (`.aai/scripts/release-finish.mjs:143-153`). TEST-5402 covers differing push URLs but exercises a same-URL rewrite as its success fixture (`tests/skills/lib/aai-release.test.mjs:1063-1069,1136-1183`). |
| Spec-AC-03 | Compliant | The helper reads gitlinks from the merge tree, resolves path URLs in fresh repositories, and descends into nested pins (`.aai/scripts/lib/release-submodule-pins.mjs:14-90`); TEST-5403 passes. |
| Spec-AC-04 | Compliant | TEST-5404 checks unavailable, unconfigured, and nested pins and absence of local and remote tags (`tests/skills/lib/aai-release.test.mjs:1198-1219`). |
| Spec-AC-05 | Compliant | Tag publication uses an absent-ref lease, checks annotated object and peeled SHA, and resumes matching tags while rejecting conflicts (`.aai/scripts/release-finish.mjs:603-659`); TEST-5405 passes. |
| Spec-AC-06 | Compliant | Existing GitHub, unsupported-host, and local-only regression suites passed in independent validation. |

TEST-5401 through TEST-5405 exist as named Node tests and passed both targeted and full-suite runs. TEST-5406 is specified as a Bash suite and its GitHub/local regression cases executed, but there is no literal `TEST-5406` test or direct filtered Node command in `tests/skills/test-aai-release-cut.sh`; the validation digest explicitly records `id_in_file=no`. This is a Test Plan labeling deviation, while the behavioral AC has passing suite evidence. The AC table in the frozen spec remains `planned`; implementation evidence has not yet been reconciled into the rows.

## Code quality

**B-01 — BLOCKING, `.aai/scripts/release-finish.mjs:149`.** The identity check rejects a resolved URL only when it parses to a *different* Azure repository, and rejects two unparseable URLs only when they differ. If `url.<other-peer>.insteadOf` rewrites the raw Azure `remote.origin.url` to the same unrelated peer for fetch and push, `fetchRepo` and `pushRepo` are both `null`, so the condition allows confirmation. The bound Azure repository comes from the raw URL (`.aai/scripts/lib/platform-adapter.mjs:278-291`), while `git push origin` uses the rewritten URL (`.aai/scripts/release-finish.mjs:514-520`). This can publish a release branch to an unintended peer before the Azure PR step fails. A tag push is subject to the same guard at lines 654-655.

**Backed by repro file:** `tests/skills/lib/aai-release.test.mjs:1063-1069,1139-1144` sets an `insteadOf` rewrite to a file peer for both directions and completes the Azure flow. The differing-push-URL negative at lines 1171-1182 covers only one rewrite direction. A direct evaluation of the guard with `raw=https://dev.azure.com/org/project/_git/repo`, `fetch=push=file:///private/tmp/unrelated.git`, and `repo=org/project/repo` produced `fetchRepo=null`, `pushRepo=null`, `refuses=false` (command exit 0). The fixture's target is intentionally controlled; changing that destination to an unrelated writable peer exposes the failure scenario.

Remediate in tree: require the effective fetch and push destination to identify the bound Azure repository, or use an explicit equivalence proof for a rewritten transport. Add a negative case with identical rewritten destinations that target an unrelated peer and assert no Git or host mutation.

## Cannot verify

The fixture proves the request shape and local Git behavior, but it does not prove that the real Azure CLI and PR Update API complete a PR under a live project's branch policy or return the same response shape. A disposable authorized Azure project, with policy denial and successful completion followed by remote tag read-back, would close this gap. It is not a separate blocker under the review policy.

## Next step

Fix B-01 and rerun the targeted Azure release case and review. Reconcile TEST-5406 labeling and AC evidence while preparing the PR.

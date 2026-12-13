```yaml
review:
  scope: "git diff ca113e6eac92fd15cc3e0aa686ee875cfdddebc6 HEAD (HEAD 1a4bc7e7, branch fix/overview-project-identity), limited to the spec's inline review scope paths"
  spec: docs/specs/SPEC-0374-spec-overview-project-identity-from-folder.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/project-identity.mjs:129-131; generate-overview.mjs:274-275,411; TEST-6750 PASS (run test-20261212-034818)" }
      - { ac: Spec-AC-02, call: compliant, citation: "project-identity.mjs:40-45,61-85,88-96,133-142; TEST-6751 (16 forms + userinfo matrix + e2e), TEST-6752 PASS" }
      - { ac: Spec-AC-03, call: compliant, citation: "project-identity.mjs:50-56,100-107; TEST-6753, TEST-6754 PASS" }
      - { ac: Spec-AC-04, call: compliant, citation: "project-identity.mjs:111-119,151-153; TEST-6755 and test_008_project_name_from_main_worktree PASS" }
      - { ac: Spec-AC-05, call: compliant, citation: "project-identity.mjs:130; project-config.mjs:300-301; TEST-6756 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "generate-overview.mjs:25; generate-factory-report.mjs:50,61-65; TEST-6758, TEST-6759 PASS; aai-factory-report PASS" }
      - { ac: Spec-AC-07, call: compliant, citation: "project-config.mjs:104-134,180-192,240-243,300-319; TEST-6757 PASS; attribution/doctor suites PASS in full sweep test-20261212-030941 (same tree 9bf0be52, per VALIDATION-20261212T034115Z)" }
      - { ac: Spec-AC-08, call: compliant, citation: "TEST-6760 PASS (generator leg unconditional; helper leg conditional, see NB-2)" }
      - { ac: Spec-AC-09, call: compliant, citation: "docs/product/consumer-config.md:65-79; CHANGELOG.md:33-49; TEST-6761 PASS" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/project-identity.mjs, line: 76,
          issue: "Only '?' and '#' are cut from the path; a ';' matrix parameter or a percent-encoded segment stays in name and slug.",
          failure_scenario: "origin 'https://github.com/org/demo.git;tok=s3cr3t' makes parseRemoteUrl return name 'demo.git;tok=s3cr3t', slug 'org/demo.git;tok=s3cr3t'; the overview and factory report publish it into the committed data files (probe in scratch review2/probe.mjs)." }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-overview.sh, line: 1262,
          issue: "TEST-6760 helper leg compares values only when the root resolves via 'committed' or remote slug goodwind-cz/aai; for any other source the value assertion is skipped and the test still logs PASS.",
          failure_scenario: "a checkout whose origin is a fork or whose helper resolves via 'folder' passes TEST-6760 without the identity being checked; a regression that made the root resolve to the folder would not redden this leg (the generator leg still guards the scratch checkout)." }
  cannot_verify:
    - { claim: "Real Windows checkouts (drive or UNC origin) resolve via the committed/folder steps", closes_with: "a Windows CI leg running test-aai-overview.sh; coverage today is parseRemoteUrl-level only" }
    - { claim: "insteadOf-rewritten URLs and several hosted non-origin remotes resolve in git's order as described", closes_with: "a fixture with url.<base>.insteadOf and two hosted non-origin remotes (spec's declared untested risk)" }
    - { claim: "Downstream callers that capture the generators' stderr are unaffected by the new NOTE lines", closes_with: "a downstream sweep; in this repo every in-tree caller uses stdio ignore or checks only the exit code (close-work-item.mjs:853,912, metrics-flush.mjs:148, allocate-doc-number.mjs, intake-doc-submit.mjs helper)" }
  overall: pass
```

# Code review (re-review after remediation): overview-project-identity-from-folder (ISSUE-0154)

security_relevant: true

- Scope: `git diff ca113e6eac92fd15cc3e0aa686ee875cfdddebc6 HEAD` on `fix/overview-project-identity`, HEAD `1a4bc7e7`. Only the spec's inline review scope paths are in scope; merges from main are not. Working tree: only `docs/ai/EVENTS.jsonl` and `docs/ai/tests/test-runs.jsonl` are dirty, both telemetry.
- Spec: `docs/specs/SPEC-0374-spec-overview-project-identity-from-folder.md` (frozen). Intake: `docs/issues/ISSUE-0154-overview-project-identity-from-folder.md`. I read the quoted issue text as data only.
- Reviewer: claude-opus-5-5, dispatched, read-only on implementation files.
- Dispatch note (anti-gaming): the dispatch named the prior FAIL (B-1) and said remediation had happened. It did not pre-rate any findings or exclude any area. I reviewed the whole scope, not only the remediated area.

## AC table walk

| Spec-AC | Call | Citation |
|---------|------|----------|
| Spec-AC-01 | compliant | The config step runs first, returns early and emits no NOTE (`project-identity.mjs:129-131`). TEST-6750 PASS. |
| Spec-AC-02 | compliant | `stripUserinfo` cuts at the last `@` for both URL forms (`:40-45`). Residue guard at `:83`. Remotes are tried origin first (`:95`). TEST-6751 covers 16 forms, the userinfo matrix and 3 e2e credential remotes. TEST-6752 PASS. |
| Spec-AC-03 | compliant | `isLocalPath` (`:50-56`) and the HEAD blob read (`:100-107`). TEST-6753 and TEST-6754 PASS. |
| Spec-AC-04 | compliant | Folder step plus NOTE (`:151-153`). TEST-6755 PASS and TEST-008 PASS. |
| Spec-AC-05 | compliant | Malformed config gives a NOTE and the remote rule continues (`:130`). TEST-6756 PASS. |
| Spec-AC-06 | compliant | Both generators import the helper and no longer contain their own `get-url` or `--git-common-dir` logic. TEST-6758 and TEST-6759 PASS. |
| Spec-AC-07 | compliant | New scalar tenant (`project-config.mjs:104-134, 180-192, 240-243`). `projectName` is null on every malformed or absent path. TEST-6757 PASS. Attribution and doctor suites PASS in full sweep `test-20261212-030941` (same tree). |
| Spec-AC-08 | compliant | TEST-6760 PASS. Its helper leg is conditional (NB-2). |
| Spec-AC-09 | compliant | The doc gives the order. CHANGELOG has a per-entry `## [unreleased] — ` heading. TEST-6761 PASS. |

Deviations from the frozen spec: none found in this round.
- D2 says "userinfo removed before anything else". This now holds because `stripUserinfo` runs before both the classifier and the parser.
- The residue guard is stricter than D2: a path containing `@`, `:`, whitespace or `%40` reads as not hosted. This is documented in the code comment and fails safe to the committed or folder step, which prints a NOTE.
- The status table still reads `planned` on every row. The close ceremony flips it, so this is not a finding.

Mutation anchors: I checked every anchor substring the spec names. Each occurs exactly once in its file. `resolveProjectIdentity` appears in `generate-factory-report.mjs` only on the import line (50) and the call line (62).

## Prior findings

- **B-1 (BLOCKING, prior round): closed.** `bash docs/ai/reviews/repro-overview-identity-userinfo-pathless-remote.sh <root>` now prints `OK: no userinfo in published identity`. TEST-6751 pins the four path-less shapes as not hosted.
- **NB-1 (query and fragment): closed.** Fixed at `project-identity.mjs:76` and pinned by the TEST-6751 cases `?token=s3cr3t` and `#frag`.
- **NB-2 (TEST-6760 depends on the checkout's origin): partly closed.** The fork failure is gone, but the leg now skips silently. It is carried forward as NB-2 below and is already filed as `fu-test6760-env-conditional-assert`.

## Findings

### NB-1 NON-BLOCKING: `;` parameters and percent-encoded pieces reach name and slug

`.aai/scripts/lib/project-identity.mjs:76`. Only `?` and `#` are cut. A scratch probe gives:
- `https://github.com/org/demo.git;tok=s3cr3t` → name `demo.git;tok=s3cr3t`, slug `org/demo.git;tok=s3cr3t`
- `…/demo%2Fx` → `demo%2Fx`

Both generators then publish that value. This is not userinfo, and git does not authenticate through a `;` parameter, so the reach is low. The finding matches validation NB-6.

Recommended disposition: **(b) promote to a follow-up**, `fu-identity-nonuserinfo-url-params`, P3. A token in a `;` parameter would leave a false record in a committed file, so (d) does not apply. The orchestrator files it; I did not.

### NB-2 NON-BLOCKING: TEST-6760 helper leg can pass without asserting

`tests/skills/test-aai-overview.sh:1262`. The value check runs only when `src_kind` is `committed` or `remote|goodwind-cz/aai`. For any other source the leg logs PASS without asserting anything. The generator leg (a scratch checkout with a literal hosted origin) still asserts unconditionally, so Spec-AC-08's main claim stays guarded.

Recommended disposition: **(c) existing tracked follow-up `fu-test6760-env-conditional-assert`** (already filed by the orchestrator).

### INFO (no gating failure scenario)

- `project_name: "a" "b"` yields `a" "b`: `unquote` strips the outer pair. An unbalanced `"demo` yields `"demo` (validation NB-4). Both follow the same `unquote` precedent as `attribution:`.
- C1 control characters (for example U+0085) pass `projectNameProblem`. The `attribution:` range is the same.
- `codecommit::us-east-1://repo` (remote-helper form) is classified hosted, and the factory report would publish slug `us-east-1/repo`. It is rare, and no credential is involved.
- `https://github.com/org/demo/tree/main` (a browser URL pasted as a remote) gives `main`. That remote cannot fetch, so it does not occur in a working checkout.
- Names are HTML-escaped (`esc()`) in both titles and headings, so a configured `<script>` value cannot inject.
- `folderName` for a submodule checkout returns `modules`. This predates the change: it is the same `--git-common-dir` rule as PR #376.

## cannot_verify

1. Real Windows checkouts (drive or UNC origin). Would close with a Windows CI leg of `test-aai-overview.sh`.
2. `insteadOf` rewriting and several hosted non-origin remotes. Would close with a dedicated fixture. The spec declares both as untested risk.
3. Downstream callers that parse the generators' stderr. Would close with a downstream sweep. Every in-tree caller either ignores stdio or checks only the exit code.

## Evidence

| Command | Result |
|---------|--------|
| `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-overview --skill aai-factory-report --skill aai-project-config --skill aai-layer-profiles` | 4/4 PASS, tripwire 4/4 clean (`tests/skills/results/test-20261212-034818`) |
| `node .aai/scripts/check-vendored-script-deps.mjs` | CLEAN, 0 violations, 143 sites |
| `node .aai/scripts/spec-lint.mjs --path <spec>` | LINT PASS |
| B-1 repro | `OK: no userinfo in published identity` |
| Scratch probe of 25 remote shapes and 11 `project_name` values (`/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/review2/probe.mjs`) | Only the NB-1 and INFO shapes above |

Not re-run, cited instead: full sweep `test-20261212-030941`, which ran on the same tree `9bf0be52` and is cited by `VALIDATION-20261212T034115Z`.

## Warning dispositions (H6)

- NB-1: (b) follow-up `fu-identity-nonuserinfo-url-params` (P3), suggested and not yet filed. The orchestrator files it.
- NB-2: (c) tracked follow-up `fu-test6760-env-conditional-assert` (already filed).

## Next steps

Review PASS. The orchestrator should:
1. File NB-1's follow-up.
2. Record the dispositions.
3. Proceed to PR.

---
id: spec-live-index-status
type: spec
number: 347
status: done
frozen_sha256: 1ccb3245992a4677c1e040be3c8fb26bf0ab0334ce516a7809cc4645a1d0d9eb
ceremony_level: 2
links:
  requirement: local-project-control-dashboard
  intake: docs/issues/ISSUE-0138-live-index-status.md
  rfc: null
  pr: []
  commits: []
---

# Align live and overview status with the project index

SPEC-FROZEN: true

## Links

- Requirement: docs/requirements/PRD-0002-local-project-control-dashboard.md, proposed follow-up AC-021 and AC-022
- Intake: docs/issues/ISSUE-0138-live-index-status.md
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy

- Strategy: direct
- Rationale: The existing dashboard and overview suites support targeted regression cases at the real index-to-consumer boundary. The isolated checkout and full validation lane supply the broader check. Observe each new regression fail on the pre-change implementation before accepting its green result; direct strategy does not require stored RED artifacts.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: The orchestrator already provided an isolated checkout on a dedicated branch for this PR-bound scope.
- User decision: undecided
- Base ref: main
- Worktree branch/path: codex/live-index-status in the orchestrator's isolated checkout
- Inline review scope: .aai/scripts/generate-docs-index.mjs, .aai/scripts/generate-overview.mjs, .aai/scripts/lib/docs-model.mjs, .aai/scripts/lib/live-project-inventory.mjs, .aai/scripts/lib/live-project-routes.mjs, .aai/scripts/lib/live-project-panel.js, a shared index placement reader under .aai/scripts/lib/, .aai/system/PROFILES.yaml, tests/skills/live-project-control.test.mjs, tests/skills/test-aai-overview.sh, tests/skills/test-aai-docs-content.sh, tests/skills/test-aai-layer-profiles.sh, docs/requirements/PRD-0002-local-project-control-dashboard.md, docs/product/live-agent-dashboard-served-locally.md, CHANGELOG.md, and this spec
- Code review: required; review the explicit path scope above against main after implementation.

## Acceptance Criteria Mapping

- Maps to: PRD-0002 AC-021. Spec-AC-01 verifies the index producer and both consumers agree on exact eligible intake path sets in Drafts, Active/In progress and Done, including research documents under docs/specs.
- Maps to: PRD-0002 AC-021. Spec-AC-02 verifies runtime and attention signals do not change document placement or fabricate current agent activity.
- Maps to: PRD-0002 AC-022. Spec-AC-03 verifies unindexed local draft lifecycle and duplicate-free promotion.
- Maps to: PRD-0002 AC-022. Spec-AC-04 verifies missing, invalid and provably stale index health and an explicit fallback origin.
- Maps to: PRD-0002 AC-021 and AC-022. Spec-AC-05 verifies checkout-bound actions, passive-copy handling and nonmutating reads.
- Maps to: PRD-0002 AC-021. Spec-AC-06 verifies overview delivery history and current focus survive status alignment.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a valid generated index is read for a checkout, the system SHALL place each eligible indexed intake path exactly once in the matching Drafts, Active/In progress or Done group in both Live and the overview, with zero path-set differences against the three index sections. | done | TEST-6410, TEST-6411, `docs/ai/reports/VALIDATION-20261206-1542-live-index-status.md` | — | Include RES and legacy RESEARCH intakes in docs/specs; exclude SPEC detail docs, release-only grouping and non-work-item index sections. |
| Spec-AC-02 | WHEN an indexed Active item lacks a current run, the system SHALL keep it In progress without claiming an active agent; WHEN an indexed Done item has stale in_progress STATE or old run evidence, the system SHALL keep it Done while retaining phase, attention and PR evidence separately. | done | TEST-6412, `docs/ai/reports/VALIDATION-20261206-1542-live-index-status.md` | — | Neither STATE, events, metrics nor PR status promotes a document between index groups. |
| Spec-AC-03 | WHEN a locally saved eligible draft is absent from the valid index, the system SHALL show it only in Local drafts and keep it reopenable; WHEN the index first includes the path, the system SHALL show one regular Drafts entry and no Local drafts copy. | done | TEST-6413, `docs/ai/reports/VALIDATION-20261206-1542-live-index-status.md` | — | Do not stage a draft merely to view it. |
| Spec-AC-04 | WHEN docs/INDEX.md is missing, structurally invalid or demonstrably stale against tracked working-tree document placement, the system SHALL expose that health and status origin without silently dropping eligible items or writing input files. | done | TEST-6414, `docs/ai/reports/VALIDATION-20261206-1542-live-index-status.md` | — | Staleness requires an observed path/group mismatch, never a STATE mismatch or guessed age. A valid stale index retains its indexed placements for existing paths and labels any fallback data explicitly; missing or invalid index uses a labeled document fallback. |
| Spec-AC-05 | WHEN equivalent intake documents exist in linked checkouts, the system SHALL avoid a passive duplicate on the project-wide board, keep independently active runs distinguishable and route draft, run, decision and PR actions to the selected checkout; a read SHALL leave input bytes and Git staging unchanged. | done | TEST-6413, TEST-6415, `docs/ai/reports/VALIDATION-20261206-1542-live-index-status.md` | — | The remote PR cache may change PR signals but never group membership. A completed intake run keeps Continue with aai-ship on its Drafts, Local drafts or In progress card; pending decision, merge and retry remain available by checkout. |
| Spec-AC-06 | WHEN overview grouping changes, the system SHALL retain releases, delivered close dates, per-item elapsed time and tokens, and genuine current focus while separating Drafts from In progress. | done | TEST-6411, TEST-6416, `docs/ai/reports/VALIDATION-20261206-1542-live-index-status.md` | — | Indexed Done membership is independent of historical effort records. |

## Implementation plan

- Centralize the document placement decision and generated-index section reader in a shared Node stdlib module. The index generator uses the shared placement contract without changing docs/INDEX.md bytes, section names or row shape. Live inventory and overview consume the same reader for selected-checkout path membership. Treat paths, not display IDs or slug aliases, as the section set key; validate unique, in-checkout Markdown paths and the required section/table structure.
- Compare the parsed index projection with an independently observed projection of eligible tracked working-tree sources using that shared placement contract. Reuse one tracked-path enumeration per checkout per board poll or equivalent cache; avoid one Git subprocess per document. A path/group difference is positive stale evidence; STATE divergence alone is not. A valid stale index retains indexed placements while surfacing a stale warning and explicitly labeled fallback only where an indexed path cannot be read. For missing or invalid index data, use a clearly labeled document fallback from current local files. Keep generated index and project inputs read-only during board and overview reads.
- Give each task a document group and independent runtime/attention/PR fields. Keep Live's distinct attention and PR actions visible without replacing the document group, including when the remote PR cache refreshes. Represent active-without-run as In progress with unknown or recorded activity. Preserve per-checkout task identity and collapse only passive copies on the project-wide board. Keep Continue with aai-ship on an eligible draft or active card after its intake run finishes; preserve decision, merge and retry controls.
- Keep saved unindexed drafts in a separate Local drafts group, removing them from it on index inclusion by path. Update the overview's model and rendered HTML to expose Drafts separately; preserve existing release grouping and metrics fields. Include research intake prefixes RES and RESEARCH under docs/specs while keeping SPEC documents as details only.
- Update the numbered PRD only for the lifecycle follow-up AC-021/022, the relevant product documentation and CHANGELOG.md. Classify any new shared `.aai/**` module in `.aai/system/PROFILES.yaml` and verify the profile suite. Creator provenance, styling and other PRD follow-ups remain outside this scope. Registry items closed by this scope: none. The open overview attribution and unflushed-time follow-ups concern evidence attribution/time and remain open.

## Test Plan

For each new case, first run the named test against the pre-change code and record the failing assertion and exit code in the implementation handoff; then run the same case after the change. Existing green cases remain regression checks. Tests use disposable checkout fixtures and a disposable copy of actual AAI main Markdown, STATE and event data. No test writes to the shipping checkout.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-6410 | Spec-AC-01 | integration | tests/skills/live-project-control.test.mjs | Node test named TEST-6410 generates the index from tracked fixture docs, reads it through Live and compares eligible path sets for each group; includes Active RFC with no run and RES plus RESEARCH research intakes. Assert generator bytes and section/row shape match a pre-change snapshot. | — | green |
| TEST-6411 | Spec-AC-01, Spec-AC-06 | integration | tests/skills/test-aai-overview.sh | Shell case labeled TEST-6411 generates index then overview from one disposable checkout and compares its three eligible path sets to the index; Drafts is absent from In progress. | — | green |
| TEST-6412 | Spec-AC-02 | integration | tests/skills/live-project-control.test.mjs | Node test named TEST-6412 uses RFC-0012 Active and CHANGE-0169 indexed Done with historical in_progress STATE plus old run; asserts group membership, separate attention/PR metadata and no false active-agent indicator. | — | green |
| TEST-6413 | Spec-AC-03, Spec-AC-05 | integration | tests/skills/live-project-control.test.mjs | Node test named TEST-6413 saves an untracked local draft through the real draft route, reopens it, then adds/regenerates index and asserts one regular Drafts entry, zero Local drafts copies, unchanged checkout binding and no passive duplicate. | — | green |
| TEST-6414 | Spec-AC-04 | integration | tests/skills/live-project-control.test.mjs | Node test named TEST-6414 exercises missing index, malformed or duplicate-path row, and tracked document group changed after generation; asserts visible health, indexed placement retained on valid stale data, labeled fallback origin where used, and zero input or Git-index mutation. | — | green |
| TEST-6415 | Spec-AC-05 | integration | tests/skills/live-project-control.test.mjs | Node test named TEST-6415 uses linked worktrees for assigned draft, continuation, decision and PR lookup; refreshes cached OPEN/MERGED PR without membership change; renders a completed intake run on a Drafts or Local drafts card with Continue with aai-ship and checkout-bound decision, merge and retry affordances. | — | green |
| TEST-6416 | Spec-AC-06 | integration | tests/skills/test-aai-overview.sh | Shell case labeled TEST-6416 feeds release membership, close EVENTS and METRICS through real overview generation; asserts release grouping, close date, minutes, tokens and focused item equal baseline while Drafts separates. | — | green |

## Verification

- `bash .aai/scripts/aai-run-tests.sh node --test tests/skills/live-project-control.test.mjs` exits 0 and establishes TEST-6410 and TEST-6412 through TEST-6415.
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-overview.sh` exits 0 and establishes TEST-6411 and TEST-6416.
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-docs-content.sh` exits 0 and confirms index generator compatibility.
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-layer-profiles.sh` exits 0 and confirms new shared module classification through that suite's existing TEST-001.
- Full canonical validation for the L2 lane, plus a recorded real-data three-section path diff from a disposable main snapshot, is required before a completion claim. Expected difference count is 0 for each group after the change; the pre-change eligible index baseline is Drafts 4, Active 2 and Done 422 against old inventory 5, 54 and 367. The existing Windows board latency fixture must remain green.
- Evidence: targeted test exit codes, the scoped diff, and the independent validation report. No claim is made here that implementation tests have passed.

## Evidence contract

- Implementation records ref_id, Spec-AC/TEST links, each targeted command and exit code, pre-change failing observables, the scoped diff and evidence paths. The direct strategy requires green targeted regression exits, not stored RED artifacts or a TDD matrix.
- Validation independently checks the Test Plan, the real-data path-set comparison and nonmutating reads, citing one authoritative validation report. Code review covers the scoped diff and this spec.
- Remaining risk: a source document that changes only non-placement content after index generation may not be detectably stale by path/group comparison. Such changes do not alter the queue membership demanded here; the panel may show newer detail text than the index snapshot.

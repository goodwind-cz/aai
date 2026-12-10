---
id: spec-release-promote-target
type: spec
number: 353
status: done
frozen_sha256: 0ed172d58cf9398cab46a5fd2343f63b7207823b5e2cf21f1459f15486390130
ceremony_level: 2
created: 2026-12-08
updated: 2026-12-08
links:
  requirement: release-promote-target
  intake: docs/issues/CHANGE-0289-release-promote-target.md
  rfc: null
  pr: []
  commits: []
---

# Promote a finished release to a configurable target branch

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0289-release-promote-target.md` (GitHub issue #637).
- Technology contract: `docs/TECHNOLOGY.md`.
- Release adapter contract: `docs/specs/SPEC-0282-spec-release-publish-on-node.md`.
- Azure finish, the pin gate and the tag publication this builds on: `docs/specs/SPEC-0342-spec-release-azure-remote-finish.md`.
- Owner directions, verbatim (Czech), from 2026-12-08:
  - "mozna by to melo byt konfigurovatelne kam se ten release ma nasadit"
  - "defaultne treba main, ale jsou projekty co maji treba master nebo develop jak hlavni vetve"

## Implementation strategy

- Strategy: loop
- Rationale: The release finish is one coherent transaction across real Git repos. A single focused pass with integration tests against scratch bare remotes proves it best, through the existing `aai-release.test.mjs` harness and its Azure host fixture, the same shape as SPEC-0342. Each targeted test must be observed failing on the pre-change tree before production code changes. The RED output is recorded under `docs/ai/tdd/release-promote-target/`.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: The change is multi-surface and PR-bound, and it touches the remote-writing release finish. Two parallel rides (issues #635 and #636) edit the same files, so it must not share a checkout with them.
- User decision: worktree (autopilot default, recorded in STATE)
- Base ref: main
- Worktree branch/path: `change/release-promote-target` at `/Users/ales/Projects/aai-worktrees/release-promote-target`
- Inline review scope: `origin/main...change/release-promote-target`. In scope:
  - `.aai/scripts/release-finish.mjs`, `.aai/scripts/aai-release.mjs`, `.aai/scripts/release-cut.mjs`
  - `.aai/scripts/lib/release-promotion.mjs` (new), `.aai/scripts/lib/release-submodule-pins.mjs`
  - `.aai/SKILL_RELEASE.prompt.md`, `.aai/system/PROFILES.yaml`
  - `tests/skills/lib/aai-release.test.mjs`, `tests/skills/lib/prompt-diet-ledger.sh`
  - `docs/product/release-command-finish.md`, `CHANGELOG.md`
  - this spec and its intake

## Design decisions

### Config shape (D1)

The setting lives in a new project-owned file, `docs/ai/release-config.yaml`. It sits alongside `pr-config.yaml` and `update-config.yaml` and is parsed the same way: a scan of column-0 lines, not a general YAML file.

- No AAI script writes the file. `/aai-update` never seeds it or touches it.
- An absent file, or `promote: off`, means today's behaviour, byte for byte.
- `release-finish.mjs` reads no project config today. The existing `docs/ai/project-config.yaml` was rejected as the home for this setting: its parser is all-or-nothing and errors on any unknown section, so a promotion block there would void the consumer's routing overrides and price rows, and vice versa.

The file has four keys, all at column 0:

```yaml
promote: off              # off | on            (default off)
promote_target: main      # any valid branch name (default main)
promote_source:           # empty = the release base branch (the branch the release PR merges into)
promote_submodules: on    # on | off            (default on; only read when promote: on)
```

Rules:
- `promote_target` accepts any name that passes `git check-ref-format --branch`, for example main, master or develop.
- `promote_source` defaults to the branch the release is cut from. It is resolved the way `releaseBase()` resolves it today, and is never hardcoded to develop.
- In the workspace, `promote_source` must equal the release base, because the released commit lands on the base. A different value is a config error. The key exists to name the branch in submodules, and to state the model explicitly.
- The following are refused with cause `promotion-config`:
  - an unknown key;
  - a repeated key;
  - an unknown value;
  - an invalid branch name;
  - `promote_source` different from the release base.
- Source equal to target is NOT an error (owner correction 2026-12-08: "zdrojova vetev muze byt i stejna jako cilova, proc by ne, nekde udrzujeme jen jednu vetev ... release se oznaci tagem, ne? proc by to mela bych chyba?"). Single-branch projects exist, and the release tag already marks the release on that branch. When the resolved source equals the target, promotion is a no-op:
  - the dry-run prints `promotion: target <branch> is the release branch — nothing to promote (tag <version> already on it)`;
  - a confirmed run prints the same line, exits 0, pushes nothing and records no promoted stage;
  - submodules likewise skip, because their source equals their target.
- A `promote_target` that does not exist on origin is refused with cause `promotion-target-missing`.
- Both refusals happen before any write. In the dry-run they appear as a BLOCKED promotion line. On `--confirm` they exit 20 before the journal, the release branch or any ref is written.

No CLI flag is added, so `aai-release.sh` and `aai-release.ps1` stay unchanged and in parity.

### Where promotion runs (D2)

Promotion is a new journal stage, `promoted`. It runs after the release is merged and published (stage `verified`), and before the release-branch cleanup and the base-checkout sync. The GitHub path without `release.yml` runs it before its early return.

As a result, a promotion refusal never touches the release that was already merged and tagged on the source branch. Rerunning the same version resumes at promotion.

### Tag placement (D3)

The release tag keeps peeling to the release merge commit. That is the GitHub `release.yml` behaviour and the Azure tag publication, both unchanged. Promotion guarantees that the tagged commit is reachable from the target branch:
- With a fast-forward, the target head is the tagged commit.
- With a merge, the target head is a promotion merge whose second parent is the tagged commit.

"main equals the last release" therefore holds exactly whenever the target has no commits of its own. A hotfix on the target that never reached the source makes it a merge, and the report says so.

### Promotion of one repository (D4)

The promoted commit differs per repository:
- In the workspace, it is the release merge commit.
- In a submodule, it is the pin from the tree of the new workspace target head.

The mode follows from how the remote target head relates to the promoted commit:
- **up-to-date**: the target already contains the commit; nothing is pushed.
- **fast-forward**: the target is an ancestor of the commit.
- **merge**: anything else. A merge commit is built without a checkout: `git merge-tree --write-tree` produces the tree, then `git commit-tree` with parents [old target, promoted commit].
  - The message is `chore(release): promote <version> to <target>`, then a blank line, then `no-notes: release promotion merge of <version>`.
  - Any conflict is refused with cause `promotion-conflict`, naming the conflicting paths.

### Submodule matching (D5)

Only direct submodules of the new workspace target tree are considered. Nested modules remain covered by the existing pin availability gate.

A submodule matches when its remote advertises both `refs/heads/<source>` and `refs/heads/<target>`:
- A submodule with neither branch, or only one of them, is reported `skipped (no <source>/<target> branch)`.
- For a matching submodule, the pin must be reachable from its remote source branch. Otherwise the run refuses with cause `promotion-pin-off-source`.
- With `promote_submodules: on`, matching submodules are promoted per D4.
- With `promote_submodules: off`, they are only verified.

The submodule work happens in isolated scratch repositories. They reuse the URL resolution and transport isolation of `release-submodule-pins.mjs`, including relative URLs, and never check out or run submodule content.

### Ordered leased pushes and resume (D6)

Neither platform has a cross-repository atomic push, and Azure Repos has no atomic multi-ref push at all. Both platforms therefore use one sequence:

1. Observe every remote target head.
2. Compute every plan, including all merge commits. Any conflict or off-source pin refuses here, before anything is pushed in any repository.
3. Push each matching submodule target in path order, one ref per push, with `git push --force-with-lease=refs/heads/<target>:<observed> <url> <sha>:refs/heads/<target>`.
4. Re-read each submodule target and verify every matching pin is an ancestor of it. Otherwise refuse with cause `promotion-pin-unreachable`, before the workspace push.
5. Push the workspace target the same way.
6. Re-read the workspace target and verify that it contains the release merge, and that the tag peels to the release merge.
7. Record stage `promoted`.

Failure handling:
- A rejected lease or a host rejection, such as branch protection or an Azure policy, refuses with cause `promotion-push`. It names the ref and the first line of the git error.
- The refusal lists the completed and pending refs, and prints the existing `Resume:` line.
- The journal records per-ref progress: repository, URL, ref, observed head, pushed head and mode.
- Resume re-reads the remote facts. A ref whose remote already contains the promoted commit is skipped, and every other ref is recomputed from its current head. A ref is never force-overwritten.
- An earlier submodule push that completed before a later failure is safe to leave in place: it only advanced the target to a commit already reachable from that repository's source branch.

### Dry-run plan (D7)

With promotion on, the plan gains one block:
- the source and target branches, and the config path;
- one line per repository (workspace and each direct submodule) with its mode: up-to-date, fast-forward, merge or unknown;
- the push order;
- the tag line.

The block is computed from objects and refs already available locally: the remote-tracking refs, and the submodule checkouts or `.git/modules`. A repository whose objects are not local reports `unknown until --confirm (no fetch in preview)`.

Amended 2026-12-10 (spec-release-promotion-followups, disclosed with `spec-amend.mjs add`):
- The dry-run makes exactly one remote read: a read-only `git ls-remote --heads origin refs/heads/<target>` in the workspace. An absent target prints `- Promotion: BLOCKED (promotion-target-missing — …)`. A failed probe falls back to local data. The probe writes no ref, object or FETCH_HEAD.
- The preview never reports `skipped`. A submodule checkout with no local `origin/<source>` or `origin/<target>` ref reads `unknown until --confirm (no fetch in preview)`, because a missing local ref does not show that the remote lacks the branch. `skipped` (D5) is decided at `--confirm` from the remote's branch list.

Conflicts in a merge are checked at `--confirm`, because the preview writes no objects. The dry-run says so on the merge line.

With promotion off, no line is added.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01 and Spec-AC-02.
- Intake AC-002 maps to Spec-AC-03.
- Intake AC-003 maps to Spec-AC-04, Spec-AC-05 and Spec-AC-07.
- Intake AC-004 maps to Spec-AC-06.
- Documentation and parity: Spec-AC-08.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `docs/ai/release-config.yaml` is absent or sets `promote: off`, the dry-run output SHALL be byte-identical to the pre-change output and a confirmed GitHub and Azure finish SHALL push no ref other than those it pushes today and record no `promoted` stage. | done | `docs/ai/tdd/release-promote-target/GREEN-node.txt`; `docs/ai/reports/VALIDATION-release-promote-target-20261209T152412Z.md` | — | Off by default (D1). |
| Spec-AC-02 | WHEN promotion is on, the finish SHALL default the target to main and the source to the release base, accept any valid branch name such as master or develop, and treat source equal to target as a no-op that prints the nothing-to-promote line, pushes nothing and exits 0, and refuse with `promotion-config` (invalid key, value or branch name, source different from the release base) or `promotion-target-missing` (target absent on origin) before any journal, branch or ref write, exit 20. | done | `docs/ai/tdd/release-promote-target/GREEN-node.txt`; `docs/ai/reports/VALIDATION-release-promote-target-20261209T152412Z.md` | — | Dry-run shows the same causes as a BLOCKED promotion line (D1). |
| Spec-AC-03 | WHEN promotion is on, `aai-release --dry-run` SHALL print the promotion block with source, target, a mode per repository (up-to-date, fast-forward, merge or unknown; skipped is decided only at `--confirm`, amended 2026-12-10), the push order with the workspace last, and the tag line, and SHALL leave refs, objects, index and FETCH_HEAD unchanged. | done | `docs/ai/tdd/release-promote-target/GREEN-node.txt`; `docs/ai/reports/VALIDATION-release-promote-target-20261209T152412Z.md` | — | D7. |
| Spec-AC-04 | WHEN a confirmed release finishes with promotion on, the remote workspace target SHALL equal the release merge when it was an ancestor, otherwise SHALL be a new commit with parents old target and release merge whose message carries a `no-notes:` line, and a content conflict SHALL refuse `promotion-conflict` naming the path with no promotion ref pushed in any repository and the merged release and tag unchanged. | done | `docs/ai/tdd/release-promote-target/GREEN-node.txt`; `docs/ai/reports/VALIDATION-release-promote-target-20261209T152412Z.md` | — | D2, D4. |
| Spec-AC-05 | WHEN the new workspace target tree pins direct submodules, each submodule whose remote has both branches SHALL have its target promoted to the pin before the workspace push, every such pin SHALL be verified an ancestor of its remote target before the workspace push, a pin not on the submodule source SHALL refuse `promotion-pin-off-source` before any push, `promote_submodules: off` SHALL push no submodule ref and refuse `promotion-pin-unreachable` when a pin is not on its target, and a submodule lacking either branch SHALL be reported skipped. | done | `docs/ai/tdd/release-promote-target/GREEN-node.txt`; `docs/ai/reports/VALIDATION-release-promote-target-20261209T152412Z.md` | — | D5. |
| Spec-AC-06 | WHEN promotion pushes, each push SHALL carry one ref with `--force-with-lease=refs/heads/<target>:<observed>`, a target moved after observation SHALL refuse `promotion-push` without overwriting it, and a failure injected at the second push SHALL report completed and pending refs plus the Resume line, after which rerunning the same version SHALL finish with the same final refs as an uninterrupted run and no ref pushed twice, on the GitHub and the Azure fixture. | done | `docs/ai/tdd/release-promote-target/GREEN-node.txt`; `docs/ai/reports/VALIDATION-release-promote-target-20261209T152412Z.md` | — | D6. |
| Spec-AC-07 | WHEN promotion completes, the release tag SHALL peel to the release merge, the release merge SHALL be an ancestor of the remote workspace target, and the completion report SHALL name the target, its mode, its new head and the tag reachability. | done | `docs/ai/tdd/release-promote-target/GREEN-node.txt`; `docs/ai/reports/VALIDATION-release-promote-target-20261209T152412Z.md` | — | D3. |
| Spec-AC-08 | The release skill and product doc SHALL document the four keys with their defaults and refusals, CHANGELOG SHALL carry its own unreleased heading for this change, the launchers SHALL stay unchanged, and the prompt-diet ledger and PROFILES classification SHALL cover the new bytes and the new lib file. | done | `docs/ai/tdd/release-promote-target/GREEN-node.txt`; `docs/ai/reports/VALIDATION-release-promote-target-20261209T152412Z.md` | — | Companion obligations. |

## Implementation plan

- **New `.aai/scripts/lib/release-promotion.mjs`** (stdlib only):
  - `readPromotionConfig(root)` returns `{on:false}`, `{on:true, source, target, submodules}`, or a named error.
  - `planPromotion(...)` returns the per-repository plan: mode, observed head, promoted commit, and the prepared merge commit when the mode is merge.
  - `pushPromotion(...)` runs the ordered leased pushes, the post-push verification and the journal updates through a callback.
  - `previewPromotion(...)` returns the dry-run lines with no writes.
- **`.aai/scripts/lib/release-submodule-pins.mjs`**: export the per-module URL resolution (relative URLs, transport isolation) so promotion reuses it. Its behaviour for the existing pin gate stays unchanged.
- **`.aai/scripts/release-finish.mjs`**:
  - Read and validate the config in the preflight, before the journal is created (D1).
  - Add stage `promoted` after `verified`, including before the no-`release.yml` early return.
  - Extend the journal shape check with an optional `promotion` record.
  - Add the report lines.
  - The exact touch points are decided after rebasing onto the #635/#636 changes.
- **`.aai/scripts/aai-release.mjs` and `release-cut.mjs`**: pass the promotion preview lines into the plan rendering. With promotion off nothing is passed.
- **Docs**:
  - `.aai/SKILL_RELEASE.prompt.md`: one short section on the config and the new refusal causes.
  - `docs/product/release-command-finish.md`: the full key reference.
  - `CHANGELOG.md`: a `## [unreleased] — Promote a release to a configurable target branch` heading.
  - `.aai/system/PROFILES.yaml`: an entry for the new lib file.
  - `tests/skills/lib/prompt-diet-ledger.sh`: a JUSTIFIED_ADDITIONS entry and the TEST-012 bump.
- **Edge cases**:
  - The target equals the release merge already (resume after full success): up-to-date everywhere.
  - A submodule's pin changed only on the target side of a workspace merge: verify that pin, do not promote it from source.
  - SHA-256 repositories.
  - The commit identity of the promotion merge is the workspace's configured identity. If none is configured, the run refuses before any push.

## Test Plan

All cases live in `tests/skills/lib/aai-release.test.mjs`, which `tests/skills/test-aai-release-cut.sh` already runs. They use scratch bare repositories for the workspace and two submodule remotes (one matching, one without the branches) and the existing Azure host fixture. No test touches a real remote. Each TEST-645x case runs alone with `node --test --test-name-pattern TEST-645x tests/skills/lib/aai-release.test.mjs` and must report at least one passing assertion-bearing test.

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
|---------|---------|------|----------------------|-------------|--------|
| TEST-6450 | Spec-AC-01 | integration | tests/skills/lib/aai-release.test.mjs | With no config file and with promote off, capture the dry-run stdout and the full GitHub and Azure finish ref log. Assert stdout byte-equal to the baseline, the remote target ref unchanged, and no promoted stage in the journal history. | green |
| TEST-6451 | Spec-AC-02 | integration | tests/skills/lib/aai-release.test.mjs | One representative per invalid class (unknown key, bad value, bad branch name, source not the base, missing remote target) refuses with the named cause, exit 20, and no journal, branch or ref change. A target named master and one named develop are accepted. Defaults resolve to main and the base. | green |
| TEST-6458 | Spec-AC-02 | integration | tests/skills/lib/aai-release.test.mjs | Single-branch project: promote on with target equal to the release base (main). The dry-run prints the nothing-to-promote line with the tag and exits 0. A confirmed GitHub and Azure finish exits 0, pushes no ref beyond today's set, records no promoted stage and prints the same line. Submodules are skipped. | green |
| TEST-6452 | Spec-AC-03 | integration | tests/skills/lib/aai-release.test.mjs | Dry-run with promotion on over a fast-forward workspace, a merge-needing submodule, a submodule whose remote lacks the target (unknown in the preview, amended 2026-12-10) and a submodule without local objects. Assert each mode line, the push order with the workspace last, the tag line, and unchanged refs, objects, index and FETCH_HEAD. | green |
| TEST-6453 | Spec-AC-04 | integration | tests/skills/lib/aai-release.test.mjs | Three runs. Target is an ancestor: the remote target equals the merge. Target has its own commit: a two-parent merge with a `no-notes:` line. Conflicting edit on the target: refuses promotion-conflict naming the path, no promotion ref pushed anywhere, tag and base unchanged. | green |
| TEST-6454 | Spec-AC-05 | integration | tests/skills/lib/aai-release.test.mjs | A matching submodule is promoted before the workspace (push order recorded). A pin absent from the submodule source refuses before any push. Submodules off with the pin not on the target refuses promotion-pin-unreachable with the workspace target unchanged. A submodule without the branches is reported skipped. | green |
| TEST-6455 | Spec-AC-06 | integration | tests/skills/lib/aai-release.test.mjs | Record the push argv: one ref per push, each with its lease. Move the target between observation and push: promotion-push, target not overwritten. Fail the second push through a pre-receive hook on the scratch remote: report lists completed and pending refs and the Resume line, and a rerun reaches the uninterrupted final refs with no ref pushed twice. Run on the GitHub and the Azure fixture. | green |
| TEST-6456 | Spec-AC-07 | integration | tests/skills/lib/aai-release.test.mjs | After a promoted release on both fixtures, ls-remote shows the tag peeling to the merge, merge-base proves the merge is an ancestor of the target, and the report carries the promotion and tag lines. | green |
| TEST-6457 | Spec-AC-08 | integration | tests/skills/test-aai-release-cut.sh | Run the release-cut suite (launcher parity included), the prompt-diet ledger suite and the profiles check. Grep SKILL_RELEASE and the product doc for the four keys, and CHANGELOG for its own unreleased heading. | green |

Seams crossed:
- `release-finish.mjs` writes the target branch that `aai-release` reads back on the next release (base detection). TEST-6453 asserts that the base resolution is unchanged after promotion.
- The `no-notes:` line written here is read by `release-notes-gate.mjs` (issue #636). TEST-6453 runs the gate's classifier on the promotion commit and asserts that it is exempt.
- The pin gate in `release-submodule-pins.mjs` is shared with the Azure tag publication. TEST-6450 and the SPEC-0342 TEST-5403 and TEST-5404 cases are re-run unchanged.

Residual risk:
- A live host branch-protection or Azure policy rejection of a direct push is only simulated, by a pre-receive hook on the scratch remote.
- Real credential helpers pushing to submodule hosts are not exercised.
- Both are reported as the evidence boundary.

## Verification

- For each of TEST-6450 to TEST-6456, run `node --test --test-name-pattern TEST-645x tests/skills/lib/aai-release.test.mjs`. Each must exit 0 with a nonzero pass count, and must have been observed failing on the pre-change tree, with the RED output stored under `docs/ai/tdd/release-promote-target/`.
- For TEST-6457, run `bash tests/skills/test-aai-release-cut.sh`, `bash tests/skills/test-aai-release.sh` and the prompt-diet ledger suite. Run the full sweep once with `AAI_TEST_TIMEOUT=3600` before close.
- PASS: all TEST rows green and every Spec-AC in a terminal status.

## Evidence contract

- **Implementation**: per-TEST green runs and their RED proof, the changed files, and the reconciled AC and Test Plan tables.
- **Validation**: independently re-run the targeted cases and the release suites, and inspect the scratch remote refs across the seams. Return an admissible `aai-outcome-v1` report.
- **Review**: walk every AC. Look in particular at:
  - the interleavings of a partial push and its resume;
  - lease correctness;
  - that the default-off path is byte-identical;
  - secret-free error output;
  - unintended writes in the dry-run.

Registry items closed by this scope: none.

---
id: spec-product-doc-on-every-path
type: spec
number: 382
status: done
mutation_gate: v1
frozen_sha256: 1f6278b90b7970f5dc9e0a8abcd5fc814c53df7bc493bf4e60100a4fa943335c
ceremony_level: 2
user_visible: true
product_doc: docs/product/product-docs-enforced.md
links:
  requirement: product-doc-on-every-path
  intake: docs/issues/CHANGE-0306-product-doc-on-every-path.md
  rfc: null
  pr:
    - 725
  commits:
    - f18b3f2567d9
---

# A user-visible scope cannot close without a product doc or a recorded skip, whichever path shipped it

SPEC-FROZEN: true

## Links

- Intake: `docs/issues/CHANGE-0306-product-doc-on-every-path.md` (ref `product-doc-on-every-path`). Its `## Confirmed Scope` is owner-confirmed (owner, 2026-12-16) and is copied below unchanged.
- Code read: `.aai/scripts/close-work-item.mjs` (`evaluateProductDocGate`, `resolveCapability`, `main()` pre-write gates, the `work_item_closed` emit), `.aai/scripts/lib/product-doc.mjs` (`missingProductSections`), `.aai/scripts/lib/guard-config.mjs` (`product_doc_gate`, shipped `report-only`), `.aai/scripts/append-event.mjs` (`work_item_closed` payload), `.aai/scripts/lib/project-config.mjs` (`parseProjectConfig`, strict sections), `.aai/scripts/docs-audit.mjs` (`parseArgs`), `.aai/scripts/generate-overview.mjs` (`buildModel`, `renderHtml`), `.aai/SKILL_SHIP.prompt.md` step 4, `.aai/SKILL_PR.prompt.md` steps 1 to 4c, `.aai/INTAKE_COMMON.md`, `.aai/PLANNING.prompt.md`, `.aai/templates/SPEC_TEMPLATE.md`, `.aai/templates/PRODUCT_TEMPLATE.md`, `.aai/templates/BRIEF_TEMPLATE.md`.
- Prior specs: SPEC-0092 (`spec-product-docs-enforced`, the close-time product-doc gate), SPEC-0105 (`spec-product-docs-capability-model`, capability-keyed product docs).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites, git CLI).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about the product-doc decision, the close path or product-doc coverage (the product-doc items it lists concern single product docs' wording).

## Confirmed Scope

Copied unchanged from the intake.

Confirmed by: owner, 2026-12-16

### Will do
- Intake and Planning always record `user_visible` and, for user-visible scopes, `product_doc: <path>` or `product_doc: skip — <reason>` in the spec frontmatter.
- Move the product-doc step from `/aai-ship` step 4 into the shared close path (SKILL_PR close ceremony and `close-work-item.mjs`); ship calls the shared step.
- A deterministic pre-PR check: a user-visible scope with no `docs/product/**` change and no skip reason fails, naming capability and template, on every entrypoint.
- An opt-in `product_docs.user_visible_paths` glob list in `docs/ai/project-config.yaml` that flags a diff touching user-visible paths on a work item not marked user-visible (off when unset).
- Close events record `product_doc_path` or `product_doc_skip_reason`; overview shows coverage; `docs-audit --product-coverage` lists delivered capabilities without a product doc.
- AGENTS.md / PLAYBOOK: a delegated role brief must carry the product-doc obligation.

### Won't do
- Product-doc translations (separate intake `product-doc-translations`).
- The id-collision report (separate intake `product-doc-id-collision-close`).
- Writing missing product docs for already-closed work.
- Any change to the release-notes gate.

### Behaviour changes
- For new work items, a user-visible scope without a product doc or skip reason is refused before the PR (today: a warning only, and only when `user_visible` was hand-set). Existing docs without the new fields stay ungated.
- Intake and Planning ask/record one more decision; spec frontmatter gains `product_doc`.
- `/aai-ship` step 4 becomes a call to the shared step.
- New config key `product_docs.user_visible_paths` (default unset = off); new close-event fields; a new coverage section in the overview and docs-audit.

## Design decisions

D1 (the decision fields). A work item carries two frontmatter fields.
- `user_visible`: `true` or `false`. The intake templates (`CHANGE_TEMPLATE.md`, `ISSUE_TEMPLATE.md`, `REQUIREMENT_TEMPLATE.md`, `TECHDEBT_TEMPLATE.md`) and `SPEC_TEMPLATE.md` seed `user_visible: undecided`. The intake sets it (with `capability: <slug>` when true) and Planning copies it into the spec frontmatter.
- `product_doc`: in the spec frontmatter, for a user-visible scope: a path `docs/product/<capability>.md`, or `skip — <reason>` (the separators `—`, `–`, `-` and `:` after `skip` are all accepted; the reason must be non-empty). `SPEC_TEMPLATE.md` seeds `product_doc: undecided`. A user-visible: false scope may leave it undecided.
- Reading order: for each field the spec's value wins when it is decided, else the primary work-item doc's. The capability is the primary doc's `capability`, else the spec's `capability`, else the primary doc's `id` (SPEC-0105's resolution, unchanged).
- Classification: `legacy` when neither doc has a `user_visible` key; `undecided` when a `user_visible` key exists but neither value is `true` or `false`; else `decided`.

D2 (the verdict, one shared module). A new module `.aai/scripts/lib/product-doc-decision.mjs` holds the only implementation. `evaluateDecision({ ref, primaryFm, specFm, diff, userVisiblePaths, root })` returns `{ verdict, state, userVisible, capability, productDocPath, skipReason, findings }` where `verdict` is `pass` or `refuse` and each finding is `{ level, text }` with level `REFUSE`, `WARN`, `FLAG` or `NOTE`.
- `legacy`: verdict pass and no REFUSE or WARN finding (the existing SPEC-0092 gate in `close-work-item.mjs` keeps its behaviour for such docs, including a hand-set `user_visible: true` doc closed by an older layer: see D4 for the one change).
- `undecided`: verdict pass plus one WARN `product-doc decision missing: <ref> records no user_visible decision (set user_visible: true or false in its frontmatter; see .aai/INTAKE_COMMON.md)`. This is the AC-004 "reported" case.
- `decided`, user_visible false: verdict pass.
- `decided`, user_visible true, a skip reason: verdict pass, `skipReason` set.
- `decided`, user_visible true, no skip reason: the diff decides. `touched` is the set of changed paths matching `^docs/product/[^/]+\.md$`. Non-empty: pass, `productDocPath` = the declared `product_doc` path when it is in `touched`, else `docs/product/<capability>.md` when in `touched`, else the first of `touched` sorted; a WARN when `product_doc` was not decided. Empty: REFUSE with the text `user-visible scope "<ref>" (capability "<capability>") has no docs/product/** change and no recorded skip reason: write docs/product/<capability>.md from .aai/templates/PRODUCT_TEMPLATE.md, or record product_doc: skip — <reason> in the spec frontmatter`.
- Diff unavailable (D3): instead of `touched`, pass when `docs/product/<capability>.md` (or the declared path) exists in the working tree, with one NOTE naming why the diff was unavailable; else the same REFUSE.
- Flag (D5): independent of the verdict, one FLAG when `userVisiblePaths` is non-empty, the item is not user_visible true, and changed paths match: `user-visible path(s) changed but <ref> is not marked user_visible: true: <paths> (product_docs.user_visible_paths)`.
The following exact lines are a contract (indentation free):
- `if (decision.skipReason) return pass(decision, findings);`
- `if (touched.length === 0) return refuse(decision, findings, refuseText(ref, decision.capability));`
- `if (decision.state === 'undecided') findings.push(warn(missingDecisionText(ref)));`
- `const flagged = decision.userVisible === true ? [] : diff.files.filter((f) => globs.some((re) => re.test(f)));`

D3 (the diff). `changedFiles(root, base)` returns `{ files, note }`. The base is the explicit `--base` value, else `refs/remotes/origin/HEAD`'s target, else `origin/main`. With a resolvable base it takes `git merge-base HEAD <base>` and lists `git diff --name-only <merge-base>` (working tree and index against the merge base) plus `git ls-files --others --exclude-standard` (new untracked files), every call with `-c core.quotePath=false`. `files` is null with a `note` when git is absent, the root is not a work tree, no base resolves, or the list is empty (an already-merged branch); the verdict then takes D2's diff-unavailable branch. Nothing throws.

Amendment (2026-12-16, code review round 1 B1; ACs unchanged, D3 narrowed). When HEAD is already contained in the base (the merge base equals HEAD: an already-merged branch, a manual close after merge, `close-reconcile --apply`, or a re-run on a closed item), `changedFiles` returns `files` null with the note `HEAD is already contained in <base> (an already-merged branch); working-tree changes do not decide`, so the verdict takes D2's existence fallback and unrelated dirty or untracked files (including a stray untracked `docs/product/*.md`) never decide the verdict. The following exact line is a contract (indentation free):
- `if (mb === head) return { files: null, note: mergedNote(resolved) };`
SKILL_PR step 3c also stages the product doc it writes and re-runs the step 3 staged-vs-scope audit before the check; SKILL_SHIP step 4 says the decision (doc or recorded skip) is made at Planning and that a level-0 or internal scope records `product_doc: skip — <reason>` there.

Amendment 2 (2026-12-16, owner decision after validation round 4 V4-B1; supersedes the merge-base rule of D3 and of Amendment 1, ACs unchanged). The check never infers the scope from git-wide state: no merge base, no HEAD comparison, no working-tree or untracked listing. `scopeFiles({ root, ref, commits })` replaces `changedFiles` and returns `{ files, note, sources }` where `files` is the union of the scope's own file lists:
- the delivery commits' own file lists (`git show --name-only --format= <sha>` per sha): the `--commit` values passed to `close-work-item.mjs` or `product-doc-check.mjs`, plus every sha in the primary and spec docs' `links.commits` (a sha that does not resolve is skipped with a NOTE);
- the STATE `code_review.scope` of `docs/ai/STATE.yaml` when its `current_focus.ref_id` equals the ref: each whitespace-separated token that is a repo-relative path counts as a file, a token shaped `A..B` or `A...B` counts as that range's `git diff --name-only`, any other token (a glob, a note) is ignored;
- the staged in-scope list SKILL_PR builds before the delivery commit (`git diff --cached --name-only`).
`touched` is then only the capability path `docs/product/<capability>.md` or the declared `product_doc` path, when it is in `files`; any other `docs/product/*.md` never counts, and an untracked or unstaged file never counts because no source lists it. `productDocPath` is that path. The `user_visible_paths` FLAG reads the same `files`. When `files` is empty the verdict takes D2's existence fallback with the NOTE `no scope file list is determinable (no delivery commit, no STATE scope for <ref>, nothing staged); falling back to whether the product doc exists`. The `--base` option of `product-doc-check.mjs` is replaced by a repeatable `--commit <sha>`; `close-work-item.mjs` passes its `--commit`. The following exact lines are a contract (indentation free):
- `const staged = git(root, ['diff', '--cached', '--name-only']).split('\n');`
- `const committed = commits.flatMap((sha) => commitFiles(root, sha, notes));`
- `const touched = diff.files.filter((f) => f === capabilityPath || f === declaredPath);`
SKILL_PR step 3c writes the doc, adds it to the in-scope list, stages it and re-runs the step 3 audit before the check.

D4 (the shared close path, `close-work-item.mjs`). Before any write, after the existing pre-write gates, `main()` resolves the primary doc and the `--spec` doc, calls `changedFiles` and `evaluateDecision`, and:
- `refuse` (not `--dry-run`): stderr `close-work-item: REFUSED (product-doc decision) — <text>`, exit 3, nothing written. Exit 3 keeps its meaning "product-doc gate refused"; its trigger widens from the `product_doc_gate: enforce` dial alone to also this decision refusal, which is not governed by the dial.
- every WARN, FLAG and NOTE: one stderr line `close-work-item: WARNING (product-doc decision) — <text>`; the exit code is unchanged.
- `--dry-run`: the verdict appears in the JSON as `productDocDecision` and never changes the exit code.
- a skip reason silences the existing SPEC-0092 section gate for that close (no product doc is expected).
- the primary doc's `work_item_closed` event gains `--product-doc-path <path>` or `--product-doc-skip-reason <reason>` when the verdict set one; `append-event.mjs` stores them as `payload.product_doc_path` and `payload.product_doc_skip_reason`. Legacy, undecided and user_visible false closes add neither field.
- `tests/skills/lib/close-work-item-pin.sh` gains a re-pinned hash entry stating that the exit contract keeps its codes and that exit 3's trigger widened as above, and re-affirming the D6 snapshot and rollback transaction.
The following exact line is a contract (indentation free):
- `if (!args.dryRun && decisionVerdict.verdict === 'refuse') {`

D5 (the pre-PR check). A new CLI `.aai/scripts/product-doc-check.mjs --ref <slug> [--spec <slug>] [--base <ref>] [--json]` (Amendment 2: `--base` is replaced by a repeatable `--commit <sha>`) resolves both docs by frontmatter `id` (exactly one match each, else exit 2 naming the candidates), reads `product_docs.user_visible_paths` from `docs/ai/project-config.yaml`, calls the same `changedFiles` and `evaluateDecision`, prints one line per finding (`REFUSE <text>`, `WARN <text>`, `FLAG <text>`, `NOTE <text>`) and a last line `PASS <ref> <product doc path, skip reason, or state>` on pass. Exit 0 pass, 3 refuse, 2 usage. `close-work-item.mjs` reads the same config key, so the check and the close give the same verdict for the same tree.

D6 (the config key). `lib/project-config.mjs` accepts a top-level `product_docs:` section with one row key `user_visible_paths`, given as an inline list (`  user_visible_paths: [src/ui/**, docs/public/*.md]`) or a block list (`  user_visible_paths:` then `    - <glob>` lines). Globs: `**` matches any number of path segments, `*` any characters within one segment, `?` one character; everything else is literal. It returns `productDocs: { userVisiblePaths: [...] }` (empty when absent). An unknown key under `product_docs:` or a malformed row is a config error like any other (the file reads as malformed). In the decision module a malformed config degrades to no globs plus one NOTE. No list, no FLAG: nothing changes.

D7 (coverage). `productCoverage(root)` in the same module scans the audit docs for non-spec, non-product work items with `status: done` and `user_visible: true`, plus any item whose `work_item_closed` event carries `product_doc_path` or `product_doc_skip_reason`. Rows group by capability: `{ capability, refs, status, path, reason }` with status `documented` (the event's path or `docs/product/<capability>.md` exists), `skipped` (a skip reason, no doc), or `missing`. `docs-audit.mjs --product-coverage` prints a Markdown table (`| Capability | Status | Product doc or reason | Delivered by |`) and a summary line `product coverage: <n> capabilities, <d> documented, <s> skipped, <m> missing`, exit 0. `generate-overview.mjs` adds `productCoverage` to the model (so to `docs/ai/overview-data.json`) and a "Product doc coverage" section to `docs/ai/overview.html` listing the same rows, with an empty-state line when there are none. The following exact lines are a contract (indentation free):
- `const status = docExists ? 'documented' : skipReason ? 'skipped' : 'missing';`
- `if (args.productCoverage) runProductCoverage();`

D8 (canon wiring).
- `.aai/INTAKE_COMMON.md`: a PRODUCT-DOC DECISION block: every work-item intake sets `user_visible: true|false` (true when a user of the product sees or does something new or different), and `capability: <slug>` when true (an existing `docs/product/<slug>.md` that covers it wins), shown with the Confirmed Scope lists.
- `.aai/PLANNING.prompt.md`: the ordered tail records `user_visible` (copied from the intake) and, when true, `product_doc` in the spec frontmatter.
- `.aai/SKILL_PR.prompt.md`: a new step `3c. PRODUCT DOCS` between 3b and 4c owns the product-doc work moved from SKILL_SHIP step 4 (resolve capability, create-else-update from `PRODUCT_TEMPLATE.md`, update an existing doc in place, stage it as an expected companion), then runs `node .aai/scripts/product-doc-check.mjs --ref <slug> [--spec <spec-slug>]`: exit 3 STOP and print it; a FLAG line means re-check the decision. Step 4c's close repeats the same verdict.
- `.aai/SKILL_SHIP.prompt.md` step 4 becomes a pointer: SKILL_PR step 3c (the shared step) writes the product doc or records the skip; ship carries its result into step 6.
- `.aai/AGENTS.md` (Closeout paragraph) and `.aai/PLAYBOOK.md` (Lifecycle step 3): a delegated role brief carries the product-doc obligation, naming the decision and the check. `.aai/templates/BRIEF_TEMPLATE.md` gains a `Product doc:` line under Constraints & Canon Pointers.
- `.aai/templates/PRODUCT_TEMPLATE.md`'s convention comment names the new decision and the refusal.
- Prompt corpus governance: a JUSTIFIED_ADDITIONS entry in `tests/skills/lib/prompt-diet-ledger.sh` and the bumped TEST-012 pin in `tests/skills/test-aai-prompt-diet.sh`; PROFILES classification of the two new `.aai/scripts` files (core, because `close-work-item.mjs` imports the module).

Non-goals: product-doc translations; the id-collision report; writing product docs for closed work; any change to the release-notes gate or to `lib/guard-config.mjs` (the `product_doc_gate` dial keeps governing only the SPEC-0092 section check).

## Surface list (every path this scope may change, mapped to Will do)

Anything outside this list is an unannounced extra under the confirmed-scope rule.

| Path | Will do | Why |
|------|---------|-----|
| `.aai/scripts/lib/product-doc-decision.mjs` (new) | 3, 4, 5 | D1, D2, D3, D7: the one decision, diff, verdict and coverage implementation. |
| `.aai/scripts/product-doc-check.mjs` (new) | 3 | D5: the pre-PR check. |
| `.aai/scripts/close-work-item.mjs` | 2, 3, 5 | D4: the refusal, the warnings and the close-event fields. |
| `.aai/scripts/append-event.mjs` | 5 | D4: two optional `work_item_closed` payload fields. |
| `.aai/scripts/lib/project-config.mjs` | 4 | D6: the `product_docs:` section. |
| `.aai/scripts/docs-audit.mjs` | 5 | D7: `--product-coverage`. |
| `.aai/scripts/generate-overview.mjs` | 5 | D7: the coverage section. |
| `.aai/system/PROFILES.yaml` | governance | Classify the two new files. |
| `.aai/templates/CHANGE_TEMPLATE.md`, `ISSUE_TEMPLATE.md`, `REQUIREMENT_TEMPLATE.md`, `TECHDEBT_TEMPLATE.md`, `SPEC_TEMPLATE.md` | 1 | D1: seeded fields. |
| `.aai/templates/PRODUCT_TEMPLATE.md`, `.aai/templates/BRIEF_TEMPLATE.md` | 2, 6 | D8. |
| `.aai/INTAKE_COMMON.md`, `.aai/PLANNING.prompt.md` | 1 | D8. |
| `.aai/SKILL_PR.prompt.md`, `.aai/SKILL_SHIP.prompt.md` | 2 | D8. |
| `.aai/AGENTS.md`, `.aai/PLAYBOOK.md` | 6 | D8. |
| `tests/skills/test-aai-product-docs.sh`, `tests/skills/lib/product-doc-decision-cases.sh` (new), `tests/skills/suite-map.yaml` | 1 to 6 | The tests of this scope. |
| `tests/skills/test-aai-close-work-item.sh`, `tests/skills/test-aai-product-docs.sh`, other suites whose existing assertions encode the old warn-only behaviour or the old prompt text | 3 | Expected output changes named by the behaviour change; each edit is listed in the implementation return. |
| `tests/skills/lib/close-work-item-pin.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh` | governance | Hash re-pin and the diet ledger. |
| `docs/product/product-docs-enforced.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md` | 6 | Product doc (this scope is user-visible), user docs, one `## [unreleased] — <title>` heading. |
| Ride records (`docs/specs/` this spec, `docs/issues/` the intake's `user_visible` and `capability`, `docs/ai/` ledgers, reports, generated index and overview pages) | — | The factory's own ride bookkeeping. |

Not changed: `.aai/scripts/lib/guard-config.mjs`, `.aai/scripts/release-notes-gate.mjs`, `.aai/scripts/lib/product-doc.mjs`'s section predicate, every product doc other than `product-docs-enforced.md`.

## Implementation strategy

- Strategy: tdd
- Rationale: the change turns a warning into a refusal on the close path every ride takes, in this repository and downstream. A wrong verdict either blocks valid closes or lets the original gap through silently, so each case is written first and observed failing on the unchanged tree, and every Test Plan row gets a mutation record from `mutation-run.mjs`. Fixtures are scratch git repositories with a bare `origin` (with `symbolic-ref HEAD` and a local `user.email`/`user.name`); no test touches the real tree or a Git host.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: a PR-bound, multi-surface change to the shared close path. The ride already runs in its own worktree.
- User decision: worktree (made by the dispatching orchestrator before the ride; autopilot default)
- Base ref: origin/main
- Worktree branch/path: `change/product-doc-on-every-path` at `/Users/ales/Projects/aai-worktrees/product-doc-on-every-path`
- Inline review scope: `.aai/scripts/lib/product-doc-decision.mjs`, `.aai/scripts/product-doc-check.mjs`, `.aai/scripts/close-work-item.mjs`, `.aai/scripts/append-event.mjs`, `.aai/scripts/lib/project-config.mjs`, `.aai/scripts/docs-audit.mjs`, `.aai/scripts/generate-overview.mjs`, `.aai/system/PROFILES.yaml`, `.aai/templates/CHANGE_TEMPLATE.md`, `.aai/templates/ISSUE_TEMPLATE.md`, `.aai/templates/REQUIREMENT_TEMPLATE.md`, `.aai/templates/TECHDEBT_TEMPLATE.md`, `.aai/templates/SPEC_TEMPLATE.md`, `.aai/templates/PRODUCT_TEMPLATE.md`, `.aai/templates/BRIEF_TEMPLATE.md`, `.aai/INTAKE_COMMON.md`, `.aai/PLANNING.prompt.md`, `.aai/SKILL_PR.prompt.md`, `.aai/SKILL_SHIP.prompt.md`, `.aai/AGENTS.md`, `.aai/PLAYBOOK.md`, `tests/skills/lib/product-doc-decision-cases.sh`, `tests/skills/suite-map.yaml`, `tests/skills/test-aai-close-work-item.sh`, `tests/skills/test-aai-product-docs.sh`, `tests/skills/lib/close-work-item-pin.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`
- Code review required: true

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01 (Will do 3). Verification: TEST-7900, TEST-7910, TEST-7912.
- Intake AC-002 maps to Spec-AC-02 (Will do 3, 5). Verification: TEST-7901, TEST-7902.
- Intake AC-003 maps to Spec-AC-03 (Will do 2, 3). Verification: TEST-7903, TEST-7904, TEST-7909.
- Intake AC-004 maps to Spec-AC-04 (Will do 1). Verification: TEST-7905.
- Intake AC-005 maps to Spec-AC-05 (Will do 4). Verification: TEST-7906, TEST-7911.
- Intake AC-006 maps to Spec-AC-06 (Will do 5). Verification: TEST-7907.
- Will do 6 (no intake AC) maps to Spec-AC-07. Verification: TEST-7908.

## Constitution deviations

None.

Article 5 (additive first) is met by disclosure: the one breaking change (a refusal where a warning was) is the owner-confirmed behaviour change, scoped to docs that carry the new fields or a hand-set `user_visible: true`, and it is stated in CHANGELOG and the product doc.

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a work item has `user_visible: true`, its diff against the base has no `docs/product/` change and no skip reason is recorded the system SHALL make `product-doc-check.mjs` exit 3 with a REFUSE line naming the capability and `.aai/templates/PRODUCT_TEMPLATE.md`, and `close-work-item.mjs` exit 3 with the same text and no file or EVENTS byte changed. | done | docs/ai/tdd/product-doc-on-every-path/green/TEST-7912-r5-green.log | — | D2, D4, D5 |
| Spec-AC-02 | WHEN the same work item's spec records `product_doc: skip — internal refactor` the system SHALL make the check exit 0 and the close exit 0 with the `work_item_closed` event payload `product_doc_skip_reason` equal to `internal refactor`; WHEN instead the diff adds `docs/product/<capability>.md` the close event SHALL carry `product_doc_path` equal to that path. | done | docs/ai/tdd/product-doc-on-every-path/green/TEST-7902-green.log | — | D2, D4 |
| Spec-AC-03 | WHEN the same fixture tree is checked by `product-doc-check.mjs` (the step SKILL_PR 3c runs for `/aai-ship` and for `/aai-loop` plus `/aai-pr`) and closed by `close-work-item.mjs` (a manual close) the system SHALL give the same verdict and the same refusal text in each of the refuse, skip and documented states; SKILL_PR SHALL own the product-doc step and SKILL_SHIP step 4 SHALL point to it instead of writing the doc. | done | docs/ai/tdd/product-doc-on-every-path/green/TEST-7909-r5-green.log | — | D4, D5, D8 |
| Spec-AC-04 | The intake templates and SPEC_TEMPLATE SHALL seed the decision fields and INTAKE_COMMON and PLANNING SHALL instruct recording them; WHEN a work item's `user_visible` is undecided the system SHALL report one WARN `product-doc decision missing` and exit 0; WHEN neither doc has a `user_visible` key the system SHALL report no product-doc decision finding, refuse nothing and add no close-event field. | done | docs/ai/tdd/product-doc-on-every-path/green/TEST-7905-green.log | — | D1, D2, D8 |
| Spec-AC-05 | WHEN `docs/ai/project-config.yaml` lists `product_docs.user_visible_paths` and the diff touches a matching path on a work item not marked `user_visible: true` the system SHALL print one FLAG line naming the path and keep the verdict; WHEN no list is configured the system SHALL print no FLAG; the config parser SHALL accept the inline and the block list and reject an unknown `product_docs` key. | done | docs/ai/tdd/product-doc-on-every-path/green/TEST-7911-r5-green.log | — | D2, D6 |
| Spec-AC-06 | WHEN delivered user-visible work items exist with a product doc, with a recorded skip and with neither the system SHALL list each capability as documented, skipped or missing in `docs-audit.mjs --product-coverage` and in the overview's `productCoverage` data and its "Product doc coverage" section, with matching counts. | done | docs/ai/tdd/product-doc-on-every-path/green/TEST-7907-remediation2-green.log | — | D7 |
| Spec-AC-07 | `.aai/AGENTS.md`, `.aai/PLAYBOOK.md` and `.aai/templates/BRIEF_TEMPLATE.md` SHALL state that a delegated role brief carries the product-doc obligation, and the prompt-corpus governance suites (`test-aai-prompt-diet.sh`, `test-aai-layer-profiles.sh`) SHALL pass with the new ledger entry and classifications. | done | docs/ai/tdd/product-doc-on-every-path/green/TEST-7908-green.log | — | D8 |

## Implementation plan

- `lib/product-doc-decision.mjs`: `readDecision(primaryFm, specFm)`, `parseProductDoc(raw)`, `changedFiles(root, base)`, `globToRegExp(glob)`, `evaluateDecision(...)`, `productCoverage(root)`, `PRODUCT_TEMPLATE_PATH`. Frontmatter values may arrive quoted; strip quotes before matching. The capability must match the existing `DOMAIN_SLUG_RE` before it is joined into a path (an invalid slug refuses, as SPEC-0092 does).
- `product-doc-check.mjs`: thin CLI over the module; doc resolution by frontmatter `id` over `scanAuditDocs`.
- `close-work-item.mjs`: one import, one evaluation block next to the existing product-doc gate, one stderr loop, the dry-run JSON field, the skip-silences-section-gate condition, the two close-event flags, the header EXIT CONTRACT text for exit 3. Keep the edit minimal: a parallel ride (ISSUE-0159, `fix/product-doc-id-collision-close`) may also touch this file.
- `append-event.mjs`: two optional payload fields on `work_item_closed`.
- `lib/project-config.mjs`: the `product_docs:` section, returned as `productDocs`.
- `docs-audit.mjs`: the flag and `runProductCoverage()` (exits 0 after printing).
- `generate-overview.mjs`: model field and HTML section.
- Edge cases: `skip` with an empty reason (undecided, so refuse when user-visible), a quoted value, `product_doc` pointing outside `docs/product/` (treated as undecided), a deleted product doc in the diff (`git diff --name-only` lists it; it counts as touched only when the file still exists), a renamed doc, no `origin` (diff unavailable, existence fallback), an already-merged branch (empty diff, existence fallback), a malformed project-config (NOTE, no globs).

## Test Plan

| Test ID  | Spec-AC    | Type        | File path (expected) | Description | Mutation | Status  |
|----------|------------|-------------|----------------------|-------------|----------|---------|
| TEST-7900 | Spec-AC-01 | integration | tests/skills/test-aai-product-docs.sh | `test_7900_refuse_without_doc_or_skip`: a scratch repo with a bare origin; branch adds a code file; the intake has `user_visible: true`, `capability: widget-board`; the spec has `user_visible: true` and `product_doc: undecided`. The check exits 3 and stdout has a REFUSE line naming `widget-board` and `.aai/templates/PRODUCT_TEMPLATE.md`; `close-work-item.mjs --ref <id> --spec <id> --pr TBD --commit HEAD` exits 3, stderr has `REFUSED (product-doc decision)`, both docs and EVENTS are byte-identical. RED pre-change: no check script, the close exits 0. | target `.aai/scripts/lib/product-doc-decision.mjs`; `sed:s/if \(touched\.length === 0\) return refuse/if (false) return refuse/` and the refusal must disappear | green |
| TEST-7901 | Spec-AC-02 | integration | tests/skills/test-aai-product-docs.sh | `test_7901_skip_passes_and_is_recorded`: the TEST-7900 fixture with the spec's `product_doc: skip — internal refactor`. The check exits 0 with `PASS`; the close exits 0 and the last `work_item_closed` event for the intake id has `payload.product_doc_skip_reason` == `internal refactor`; a second arm with `skip: internal refactor` passes the same way and an arm with `skip — ` (empty reason) refuses. RED pre-change: no field. | target `.aai/scripts/append-event.mjs`; `sed:s/entry\.payload\.product_doc_skip_reason = args\.product_doc_skip_reason;/void 0;/` and the payload assertion must fail | green |
| TEST-7902 | Spec-AC-02 | integration | tests/skills/test-aai-product-docs.sh | `test_7902_doc_change_passes_and_is_recorded`: the TEST-7900 fixture plus an untracked `docs/product/widget-board.md` written from the template with every required section filled. The check exits 0; the close exits 0 and the event has `payload.product_doc_path` == `docs/product/widget-board.md`. RED pre-change: no field. | target `.aai/scripts/append-event.mjs`; `sed:s/entry\.payload\.product_doc_path = args\.product_doc_path;/void 0;/` and the payload assertion must fail | green |
| TEST-7903 | Spec-AC-03 | integration | tests/skills/test-aai-product-docs.sh | `test_7903_same_verdict_check_and_close`: for each of three states of one fixture (refuse, skip, documented) the check's exit code equals the close's (3, 0, 0), and in the refuse state the REFUSE text after its prefix is identical in both outputs; `close-work-item.mjs --dry-run` in the refuse state exits 0 and its JSON `productDocDecision.verdict` is `refuse`. RED pre-change: the close passes the refuse state. | target `.aai/scripts/close-work-item.mjs`; `sed:s/decisionVerdict\.verdict === 'refuse'/decisionVerdict.verdict === 'never'/` and the close must stop refusing | green |
| TEST-7904 | Spec-AC-03 | unit | tests/skills/test-aai-product-docs.sh | `test_7904_prompts_share_one_step`: `.aai/SKILL_PR.prompt.md` has a `3c. PRODUCT DOCS` step that names `PRODUCT_TEMPLATE.md` and runs `node .aai/scripts/product-doc-check.mjs`; `.aai/SKILL_SHIP.prompt.md` step 4 names SKILL_PR step 3c and no longer contains `create-else-update`. RED pre-change: neither holds. | target `.aai/SKILL_PR.prompt.md`; `sed:s/product-doc-check\.mjs --ref/product-doc-gate.mjs --ref/g` and the wiring assertion must fail | green |
| TEST-7905 | Spec-AC-04 | integration | tests/skills/test-aai-product-docs.sh | `test_7905_undecided_reported_legacy_ungated`: the four intake templates and SPEC_TEMPLATE seed `user_visible: undecided` (and SPEC_TEMPLATE `product_doc: undecided`); INTAKE_COMMON and PLANNING name both fields. A fixture intake with `user_visible: undecided`: the check exits 0 with one WARN `product-doc decision missing`, the close exits 0 with that warning on stderr. A legacy fixture with neither key: the check exits 0 with no WARN or REFUSE line, the close exits 0, and the close event has neither new field. RED pre-change: no seeded fields, no warning. | target `.aai/scripts/lib/product-doc-decision.mjs`; `sed:s/if \(decision\.state === 'undecided'\) findings\.push/if (false) findings.push/` and the warning assertion must fail | green |
| TEST-7906 | Spec-AC-05 | integration | tests/skills/test-aai-product-docs.sh | `test_7906_user_visible_paths_flag`: the fixture's `docs/ai/project-config.yaml` has `product_docs:` with a block list `src/ui/**`; the branch changes `src/ui/board/view.js` on an item with `user_visible: false`: the check exits 0 with one FLAG naming `src/ui/board/view.js`; the inline list form gives the same FLAG; without the config no FLAG; the same diff on a `user_visible: true` item with a product doc gives no FLAG; `node -e` over `loadProjectConfig` returns status ok for both list forms and malformed for an unknown `product_docs` key. RED pre-change: unknown section, no FLAG. | target `.aai/scripts/lib/product-doc-decision.mjs`; `sed:s/decision\.userVisible === true \? \[\] : diff\.files\.filter/decision.userVisible === true ? [] : [].filter/` and the FLAG must disappear | green |
| TEST-7907 | Spec-AC-06 | integration | tests/skills/test-aai-product-docs.sh | `test_7907_coverage_report_and_overview`: a fixture with three done user-visible items (capability `alpha` with `docs/product/alpha.md`, `beta` with a close event carrying a skip reason, `gamma` with neither) and one done item with `user_visible: false`. `docs-audit.mjs --product-coverage` exits 0, lists alpha documented, beta skipped with its reason, gamma missing, not the false item, and prints `product coverage: 3 capabilities, 1 documented, 1 skipped, 1 missing`; `generate-overview.mjs` writes `productCoverage` with the same three rows and the HTML has a `Product doc coverage` section naming gamma. RED pre-change: unknown flag, no field. | target `.aai/scripts/lib/product-doc-decision.mjs`; `sed:s/const status = docExists \? 'documented'/const status = true ? 'documented'/` and gamma must stop reading missing | green |
| TEST-7908 | Spec-AC-07 | unit | tests/skills/test-aai-product-docs.sh | `test_7908_delegated_brief_carries_obligation`: AGENTS.md, PLAYBOOK.md and BRIEF_TEMPLATE.md each contain the phrase `product-doc obligation` in a sentence naming the delegated brief, and BRIEF_TEMPLATE names `product-doc-check.mjs`; the governance suites `test-aai-prompt-diet.sh` and `test-aai-layer-profiles.sh` exit 0 (run in Validation). RED pre-change: no phrase. | target `.aai/AGENTS.md`; `sed:s/product-doc obligation/product-doc note/` and the AGENTS assertion must fail | green |
| TEST-7909 | Spec-AC-03 | integration | tests/skills/test-aai-product-docs.sh | `test_7909_merged_head_ignores_worktree_noise` (redefined by Amendment 2): a branch that adds and updates `docs/product/widget-board.md` is merged into origin/main; on that main with one unrelated untracked file and one modified tracked file, the check with `--commit <merge sha>` and the close with `--commit <merge sha>` exit 0; a second scope whose delivery commit changed only code while an older `docs/product/<capability>.md` exists is refused with exit 3 by both. RED pre-change: the noisy arm exits 3 on the original merge-base code. | target `.aai/scripts/lib/product-doc-decision.mjs`; `sed:s/const committed = commits\.flatMap/const committed = [].flatMap/` and the second scope must stop refusing | green |
| TEST-7910 | Spec-AC-01 | integration | tests/skills/test-aai-product-docs.sh | `test_7910_uncommitted_existing_doc_not_updated`: a branch cut from origin/main, work NOT committed but staged as SKILL_PR does (a code file), the capability `docs/product/widget-board.md` already exists on main and is not changed: the check and the close exit 3 with the REFUSE text; the same with the doc updated and staged exits 0 and records it. RED pre-change (fae04e4c): the first arm passes with the already-merged NOTE. | target `.aai/scripts/lib/product-doc-decision.mjs`; `sed:s/const staged = git\(root, \['diff', '--cached', '--name-only'\]\)\.split\('\\n'\);/const staged = [];/` and the first arm must pass again | green |
| TEST-7911 | Spec-AC-05 | integration | tests/skills/test-aai-product-docs.sh | `test_7911_uncommitted_user_visible_path_flagged`: the TEST-7910 setup with `user_visible: false`, `product_docs.user_visible_paths` listing `src/ui/**` and a staged uncommitted `src/ui/v2.js`: the check prints one FLAG naming `src/ui/v2.js` and exits 0; an unstaged untracked `src/ui/other.js` is not named. RED pre-change (fae04e4c): no FLAG. | target `.aai/scripts/lib/product-doc-decision.mjs`; `sed:s/decision\.userVisible === true \? \[\] : diff\.files\.filter/decision.userVisible === true ? [] : [].filter/` and the FLAG must disappear | green |
| TEST-7912 | Spec-AC-01 | integration | tests/skills/test-aai-product-docs.sh | `test_7912_stray_product_doc_not_counted`: an uncommitted staged scope without the capability doc plus (a) an untracked `docs/product/stray.md` and (b) a staged `docs/product/stray.md` that is not the capability or declared path: both arms are refused with exit 3 by the check and the close. RED pre-change (fae04e4c on a branch at origin/main): the stray arm passes. | target `.aai/scripts/lib/product-doc-decision.mjs`; `sed:s/const touched = diff\.files\.filter\(\(f\) => f === capabilityPath/const touched = diff.files.filter((f) => PRODUCT_DOC_PATH_RE.test(f)/` and arm (b) must pass again | green |

Residual risks:
- The check reads the diff against a merge base; a product doc touched only by whitespace counts as a change. The refusal targets a missing decision, not doc quality; SPEC-0092's section check keeps judging content under its dial.
- Running the check after `close-work-item.mjs` stamped `delivered_by` into an existing product doc counts that stamp as a change. SKILL_PR orders the check before the close, and the close evaluates before it writes, so the gate itself is not fooled.
- Without an `origin` remote or on an already-merged branch the verdict falls back to the product doc's existence, which an older doc for the same capability satisfies. The NOTE names the fallback.
- An agent can record `user_visible: false` for a visible change. The opt-in globs are the only automated counter; without them the decision is trusted.
- Downstream projects with hand-set `user_visible: true` docs and no product doc now get a refusal at close instead of a warning; the skip line is the documented one-line way out.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-product-docs.sh` exits 0 (it sources `tests/skills/lib/product-doc-decision-cases.sh`, which holds TEST-7900 to TEST-7908).
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-close-work-item.sh`, `test-aai-product-docs.sh`, `test-aai-docs-audit.sh`, `test-aai-overview.sh`, `test-aai-prompt-diet.sh`, `test-aai-layer-profiles.sh`, `test-aai-doc-numbering.sh`, `test-aai-follow-ups.sh` exit 0.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- On this repository: `node .aai/scripts/docs-audit.mjs --product-coverage` exits 0 and prints the summary line; on a scratch downstream install (`aai-sync`) the same command and `product-doc-check.mjs` run.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal, and the delivery matches the surface list.

## Evidence contract

Per artifact: ref_id `product-doc-on-every-path`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/product-doc-on-every-path/` (RED and GREEN logs) and the mutation records, and the commit SHA once committed. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block.

### Evidence by strategy

Strategy `tdd`: a stored RED artifact per AC-gating test under `docs/ai/tdd/`, the GREEN runs, a mutation record per Test Plan row, and the verification matrix above.

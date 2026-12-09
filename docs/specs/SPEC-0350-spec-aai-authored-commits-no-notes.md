---
id: spec-aai-authored-commits-no-notes
type: spec
number: 350
status: done
frozen_sha256: 535da454324926e4a1378818fab8c4c8d2eb096b144d28d66b716f95d93d397c
ceremony_level: 2
mutation_gate: v1
links:
  requirement: null
  intake: docs/issues/ISSUE-0140-aai-authored-commits-no-notes.md
  rfc: null
  pr: []
  commits: []
---

# Commits AAI authors itself carry a no-notes reason the release audit recognises

SPEC-FROZEN: true

## Links

- Intake: docs/issues/ISSUE-0140-aai-authored-commits-no-notes.md (source: https://github.com/goodwind-cz/aai/issues/636)
- Product page: docs/product/release-notes-gate.md
- Technology contract: docs/TECHNOLOGY.md
- Registry items closed by this scope: none.

## Implementation strategy

- Strategy: tdd
- Rationale: The change alters what a release audit accepts and what three scripts write into history; each behaviour is observable in a disposable Git fixture, so every TEST row is observed failing on the pre-change tree first and the RED output is recorded in the implementation handoff.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: PR-bound change to release tooling while a parallel ride edits the same audit; the orchestrator already isolated it.
- User decision: worktree
- Base ref: origin/main
- Worktree branch/path: fix/aai-commits-no-notes at /Users/ales/Projects/aai-worktrees/aai-commits-no-notes
- Inline review scope: .aai/scripts/release-notes-gate.mjs, .aai/scripts/release-finish.mjs, .aai/scripts/aai-release.mjs, .aai/scripts/intake-doc-submit.mjs, tests/skills/lib/release-notes-docs.test.mjs, tests/skills/test-aai-release-notes.sh, tests/skills/lib/intake-doc-pr.test.mjs, tests/skills/lib/aai-release.test.mjs, docs/product/release-notes-gate.md, CHANGELOG.md, this spec and its intake
- Code review: required.

## Decisions

- D1 Inventory. A commit path is any call site under `.aai/scripts` that runs `git commit`, `git commit-tree` or a merge with a message. Each is either `no-notes` (writes a `no-notes: <reason>` paragraph) or `exempt` with a stated reason. Measured inventory at origin/main 29271bfd: `intake-doc-submit.mjs` (`docs: submit intake`), `aai-release.mjs` and `release-finish.mjs` (`chore(release)`) are no-notes paths; `allocate-doc-number.mjs` (reservation objects on no branch), `release-dry-run.mjs` (disposable rehearsal snapshot), `golden-flow.mjs` (commits inside its own fixture repository) are exempt; `hook-gate.mjs` gate-name list and the `release-finish.mjs` worker `send('commit', ...)` protocol message match the detector but are not git invocations.
- D2 Format. The line is its own message paragraph passed as a second `-m`, matching `hasNoNotesReason` in `.aai/scripts/release-notes-gate.mjs` (`^no-notes:[ \t]*\S[^\r\n]*$`, multiline). Subjects stay byte-identical. The DB-07 refusal contract of SPEC-0282 (`REFUSED: git-command — git <args>: <first stderr line>`) is unchanged; its test regex is widened to the new argv.
- D3 `close-work-item.mjs` never commits (no commit call in the file), so it is not changed and its hash pin is untouched. `aai-update.mjs` never commits either; its `## Next` block is pinned byte-for-byte against the frozen reference by the SPEC-0307 rewrite registry, so it is left unchanged and the vendored update commit an operator makes is recognised by content instead (D4).
- D4 History. `aaiAuthoredExemption(subject, raw, readPin)` in `release-notes-gate.mjs` decides by changed paths, never by subject alone, and is called once in the unnumbered branch of `release-finish.mjs` `audit()`, after the existing `no-notes:` check. Exempt: (a) a vendored layer update: it changes `.aai/system/AAI_PIN.md`, the pin at that commit carries a sync-stamped `- Template commit: <hex>` line, and every shipped path lies under `.aai/`, `.claude/`, `.codex/`, `.agents/`, `.gemini/`, `.github/` or is a root shim (`AGENTS.md`, `CLAUDE.md`, `CODEX.md`, `GEMINI.md`, `SKILLS.md`); (b) an AAI ceremony commit: subject starts `chore(close): `, `chore(autogen): ` or `docs: submit intake `, and every shipped path is `docs/USER_GUIDE.md` or under `docs/product/`. The source repository's own pin keeps the `<set by sync script>` placeholder, so rule (a) never fires there.
- D6 Amendment after code review (additive, disclosed; orchestrator direction 2026-12-09). Read-only evidence from the #636 reporter's own history: the downstream gitignores `.aai/`, so the pin is never committed and rule (a) of D4 is inert there; its vendored update commit touches `.claude/skills/**`, `.codex/skills.local/**`, `.gemini/skills.local/**`, `SKILLS.md` plus non-shipped files; its close commits are agent-written `chore(<slug>): close <ID> / <SPEC> (close-work-item)` commits whose only shipped paths are `docs/product/**` and `docs/USER_GUIDE.md` and which add `work_item_closed` events to `docs/ai/EVENTS.jsonl`. `close-work-item.mjs` itself never commits (no commit call; TEST-6431 scans it). Added: (a2) when the pin is not tracked at the commit, the audited checkout's working-tree pin is sync-stamped and every shipped path is one aai-sync or aai-bootstrap writes, the commit is a vendored layer update (the path set is narrowed by D7); (b) also exempts a generated-docs-only commit that adds a `work_item_closed` event, whatever its subject. Rule (a) is now (a1), unchanged, and TEST-6434 pins its pin-changed conjunct (review NB-1).
- D7 Amendment after validation round 2 (additive, disclosed; orchestrator direction 2026-12-09). Rule (a2) exempts only paths the AAI writers themselves write: `.aai/**`; `.claude/skills/aai-*/**` and `.agents/skills/aai-*/**` (aai-sync `stepSkillTree`; every template skill and every aai-bootstrap skill is named `aai-*`); `.codex/skills/**` and `.gemini/skills/**` (aai-sync `stepIndex`); `.claude/skills/AAI_DYNAMIC_SKILLS.md`, `.codex/skills.local/README.md`, `.gemini/skills.local/README.md` (aai-bootstrap `OUTPUT_PATHS`); the generated `SKILLS.md` index. Any other shipped path in the commit keeps it listed, including the instruction shims `CLAUDE.md`, `AGENTS.md`, `CODEX.md`, `GEMINI.md` (sync writes them too, but they often carry project guidance, so a hand edit must not hide), harness settings such as `.claude/settings.json`, project-owned skills and `.github/`. TEST-6436 pins this and ratchets the set against the two writers' source. Disclosed after code review round 2 (BLOCKING-1): `aai-project-*` is the name AAI tells projects to give their own skills, so those folders are excluded from the `aai-*` skill set and TEST-6436 covers one.
- D8 Amendment after PR review (additive, disclosed; orchestrator direction 2026-12-09, Codex P1 on PR #640). Degrade-with-NOTE (.aai/AGENTS.md): every unnumbered commit the release audit skips without notes is named on stderr as `NOTE: excluded <sha12> <subject> (<reason>)`. That covers a previous release cut, a commit with a no-notes line (its reason), an AAI-authored commit (the classifier reason) and, online, a PR whose body carries a no-notes line (code review NB-1 on the D8 delta). The missing list on stdout is unchanged. release-cut.mjs relays those NOTE lines from a successful audit to aai-release plan and check, and keeps other audit stderr private. The PR-level gate CLI already prints a PASS line naming each exemption, so it is unchanged.
- D5 Out of scope: prompt-guided commits (SKILL_PR generic mode content commit with no PR body) — recorded as a follow-up; `parseSubject` and `--since` belong to the parallel ride for issue #635.

## Acceptance Criteria Mapping

- Maps to: intake Expected Behavior 1 and 3. Spec-AC-01 verifies the pinned inventory.
- Maps to: intake Expected Behavior 1. Spec-AC-02 verifies the release cut commit body, Spec-AC-03 the intake submission commit body.
- Maps to: intake Expected Behavior 4. Spec-AC-04 verifies the historical exemptions and their negative controls.
- Maps to: intake Expected Behavior 4 (D6). Spec-AC-05 verifies the gitignored-layer downstream shapes.
- Maps to: intake Constraints (exemption never hides a hand edit; D7). Spec-AC-06 verifies the narrowed sync-written path set.
- Maps to: AGENTS.md Degrade-with-NOTE (D8). Spec-AC-07 verifies that skipped commits are named, apart from the missing list.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN the commit-path detector scans every script under .aai/scripts the system SHALL match each detected call site to exactly one inventory entry, every no-notes entry SHALL carry a literal no-notes reason accepted by hasNoNotesReason on its call line, every entry SHALL match at least one site, and an unlisted site SHALL fail the test naming its file and line. | done | TEST-6431 PASS in full sweep test-20261209-024122; mutation replay reddens; docs/ai/reports/VALIDATION-20261209T030604Z-aai-authored-commits-no-notes.md | — | Detector covers commit, commit-tree and merge with -m in JS argv arrays and git commit in sh/ps1, comment lines excluded. |
| Spec-AC-02 | WHEN aai-release cuts a local release the release branch head SHALL have subject chore(release): v9 unchanged and a message body accepted by hasNoNotesReason; the release-finish cut call SHALL pass the same paragraph. | done | TEST-6431 and TEST-6432 PASS; aai-release suites PASS in full sweep; docs/ai/reports/VALIDATION-20261209T030604Z-aai-authored-commits-no-notes.md | — | release-finish is pinned statically by TEST-6431; aai-release behaviourally. |
| Spec-AC-03 | WHEN intake-doc-submit publishes a draft the pushed branch head SHALL keep subject docs: submit intake plus the id and carry a message body accepted by hasNoNotesReason. | done | TEST-6433 PASS (aai-intake-doc-pr) in full sweep; docs/ai/reports/VALIDATION-20261209T030604Z-aai-authored-commits-no-notes.md | — | Its isolated checkout regenerates docs/USER_GUIDE.md, a shipped path. |
| Spec-AC-04 | WHEN the release audit walks unnumbered commits the system SHALL omit a vendored layer update with a stamped pin and an AAI ceremony commit touching only generated docs, and SHALL still list a ceremony subject that changes .aai code, a layer-only commit whose pin is the unstamped placeholder, a vendored update that also changes README.md, and a non-ceremony subject that changes docs/product. | done | TEST-6434 PASS in full sweep; mutation replay reddens; docs/ai/reports/VALIDATION-20261209T030604Z-aai-authored-commits-no-notes.md | — | Offline audit via release-finish.mjs --audit over a disposable tagged repository. |
| Spec-AC-05 | WHEN the release audit runs in a downstream checkout whose .aai/ is gitignored and whose working-tree pin is sync-stamped the system SHALL omit an unnumbered commit whose shipped paths are only paths aai-sync or aai-bootstrap write (D7) and an unnumbered generated-docs-only commit that adds a work_item_closed event, and SHALL still list a product-page edit without a close event, a close commit that also changes a harness skill, a .github-only commit, and the vendored commit once the checkout pin is the unstamped placeholder. | done | TEST-6435 PASS in full sweep; hostile-config e2e probe; docs/ai/reports/VALIDATION-20261209T030604Z-aai-authored-commits-no-notes.md | — | Added by D6 after code review; synthetic fixture mirroring the reporter's shapes. |
| Spec-AC-06 | WHEN a gitignored-layer downstream's unnumbered vendored update also changes .claude/settings.json, CLAUDE.md, AGENTS.md or a project-owned skill the system SHALL list it, while the same update without that edit SHALL be omitted; the exempt path set SHALL match the aai-sync skill and index steps and the aai-bootstrap output paths, and every template skill SHALL be named aai-*. | done | TEST-6436 PASS in full sweep; validator RED product_red r3; docs/ai/reports/VALIDATION-20261209T030604Z-aai-authored-commits-no-notes.md | — | Added by D7 after validation round 2. |
| Spec-AC-07 | WHEN the release audit skips an unnumbered shipped commit because it is AAI-authored, a previous release cut, or carries a no-notes line in its message or its PR body the system SHALL print NOTE: excluded with the short sha, the subject and the reason on stderr, SHALL keep it off the stdout missing list, and aai-release plan and check SHALL relay those NOTE lines. | done | TEST-6437 and TEST-6438 RED then GREEN; docs/ai/tdd/spec-aai-authored-commits-no-notes/red-TEST-6437.txt, red-TEST-6438.txt | — | Added by D8 after PR review. The PR-body path is pinned by the release-command-finish check TEST-004 in tests/skills/test-aai-release.sh (online audit against the fixture transport). |

## Test Plan

Every new case is first run against the pre-change tree and its failing assertion and exit code are recorded in the implementation handoff (RED); the same command is then run after the change (GREEN). Fixtures are disposable repositories under the OS temp directory; nothing pushes to a real remote.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-6431 | Spec-AC-01, Spec-AC-02 | unit | tests/skills/test-aai-release-notes.sh | Selector test_6431 runs the node test named TEST-6431 in tests/skills/lib/release-notes-docs.test.mjs: it scans .aai/scripts, matches sites against the pinned inventory and checks no-notes literals; a synthetic unlisted line is reported. | sed:s/,'-m','no-notes: [^']*'// on .aai/scripts/release-finish.mjs | green |
| TEST-6432 | Spec-AC-02 | integration | tests/skills/test-aai-release-notes.sh | Selector test_6432 runs the node test named TEST-6432 in tests/skills/lib/release-notes-docs.test.mjs: aai-release.mjs --confirm --no-remote --version v9 in a disposable repository, then reads the release branch head subject and body. | sed:s/no-notes: release/notes: release/ on .aai/scripts/aai-release.mjs | green |
| TEST-6433 | Spec-AC-03 | integration | tests/skills/test-aai-release-notes.sh | Selector test_6433 runs the node test named TEST-6433 in tests/skills/lib/intake-doc-pr.test.mjs: submits the fixture draft through the stub host and reads the pushed branch head subject and body from the bare remote. | sed:s/no-notes: intake/notes: intake/ on .aai/scripts/intake-doc-submit.mjs | green |
| TEST-6434 | Spec-AC-04 | integration | tests/skills/test-aai-release-notes.sh | Selector test_6434 runs the node test named TEST-6434 in tests/skills/lib/release-notes-docs.test.mjs: a tagged repository with the exempt and non-exempt shapes, asserting which subjects release-finish.mjs --audit lists. | sed:s/STAMPED_PIN.test\(readPin\(\)\)/true/ on .aai/scripts/release-notes-gate.mjs | green |
| TEST-6435 | Spec-AC-05 | integration | tests/skills/test-aai-release-notes.sh | Selector test_6435 runs the node test named TEST-6435 in tests/skills/lib/release-notes-docs.test.mjs: a repository that gitignores .aai/ with an untracked stamped pin, the vendored-update and close-work-item close shapes plus four listed controls, audited twice (stamped, then placeholder checkout pin). | sed:s/STAMPED_PIN.test\(read.pinInCheckout\(\)\)/false/ on .aai/scripts/release-notes-gate.mjs | green |
| TEST-6436 | Spec-AC-06 | integration | tests/skills/test-aai-release-notes.sh | Selector test_6436 runs the node test named TEST-6436 in tests/skills/lib/release-notes-docs.test.mjs: one clean vendored update and four that add a settings, CLAUDE.md, AGENTS.md or project-skill edit, audited in a gitignored-layer repository; plus a source ratchet over aai-sync.mjs, aai-bootstrap.mjs and the template skill names. | sed:s/const SYNC_ROOT_FILES = \['SKILLS.md'\];/const SYNC_ROOT_FILES = ['SKILLS.md', 'CLAUDE.md'];/ on .aai/scripts/release-notes-gate.mjs | green |
| TEST-6437 | Spec-AC-07 | integration | tests/skills/test-aai-release-notes.sh | Selector test_6437 runs the node test named TEST-6437 in tests/skills/lib/release-notes-docs.test.mjs: a chore(close) product-page commit, a no-notes product-page commit, a listed README commit and a chore(release) cut that makes CHANGELOG.md executable, audited offline; asserts each NOTE line and the unchanged missing list. | sed:s/if\(aai\)\{excluded\(commit,subject,aai\);continue;\}/if(aai){continue;}/ on .aai/scripts/release-finish.mjs | green |
| TEST-6438 | Spec-AC-07 | unit | tests/skills/test-aai-release-notes.sh | Selector test_6438 runs the node test named TEST-6438 in tests/skills/lib/release-notes-docs.test.mjs: release-cut plan and check with a fake audit whose stderr has one NOTE line and one other line. | sed:s/if \(l\.startsWith\('NOTE: '\)\) deps\.err\(l\);/if (l.startsWith('NOTE: ')) void l;/g on .aai/scripts/release-cut.mjs | green |

## Verification

- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-release-notes.sh` exits 0 (TEST-6431, TEST-6432, TEST-6434 to TEST-6436 plus the existing cases).
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh` exits 0 (TEST-6433 plus the existing cases).
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-release-cut.sh` exits 0 (TEST-3522 DB-07 with the widened argv).
- `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-release.sh` exits 0 (TEST-050 unnumbered-commit audit unchanged).

## Evidence contract

- Implementation records each TEST id with its RED failing assertion and exit code on the pre-change tree and its GREEN exit, plus the scoped diff.
- Validation reruns the Verification commands and the selected suites, citing one validation report. Code review covers the inline review scope.
- Residual risk: a downstream vendored update made with an older sync that wrote no `Template commit` line stays listed; the operator adds a `no-notes:` line as before.

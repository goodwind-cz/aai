---
id: spec-update-prunes-stale-remote-branches
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: ca132558cf4864556599bf84bd68f27156187f555cf584625a1845b9b5b0bbbf
ceremony_level: 2
capability: aai-update
user_visible: true
product_doc: docs/product/aai-update.md
links:
  requirement: update-prunes-stale-remote-branches
  intake: docs/issues/CHANGE-0310-update-prunes-stale-remote-branches.md
  rfc: null
  pr: []
  commits: []
---

# /aai-update prunes stale origin remote-tracking refs and lists gone local branches

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0310-update-prunes-stale-remote-branches.md` (id `update-prunes-stale-remote-branches`).
- Code: `.aai/scripts/aai-update.mjs` (`syncStep`, new `pruneOrigin` and `renderPrune`); launchers `.aai/scripts/aai-update.sh` and `.aai/scripts/aai-update.ps1` delegate to it unchanged; relay text `.aai/SKILL_UPDATE.prompt.md`.
- Tests: `tests/skills/lib/aai-update.test.mjs` (node:test cases), selected by `tests/skills/test-aai-update-node.sh`; corpus comparison `compareRuns` in the same file; parity driver `tests/skills/lib/install-parity.mjs` (UP-01..03, via TEST-3975).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only; Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `follow-ups.mjs list` has no open item about stale remote-tracking refs or gone branches.

## Confirmed Scope
Confirmed by: owner, 2026-12-19 (menu answer "Prune + report")

### Will do
- `git fetch --prune origin` during a real `/aai-update` run, with a count of removed stale remote-tracking refs.
- A list of local branches with a gone upstream, plus the delete command for each; nothing deleted.
- Tests, CHANGELOG, USER_GUIDE.

### Won't do
- Deleting local branches.
- Setting `fetch.prune` or any other persistent git configuration.
- Deleting or changing anything on the remote host, or changing repository settings.
- Azure DevOps branch policies or settings.

### Behaviour changes
- `/aai-update` performs one extra network fetch with `--prune` and prints a short cleanup section. Local remote-tracking refs of deleted branches disappear.

## Frontmatter status values
- draft: spec being written, not yet ready for implementation
- implementing: spec frozen, work in flight
- done: all Spec-AC reached terminal status; validation PASS recorded

## Implementation strategy

- Strategy: tdd
- Rationale: every outcome is a deterministic property of git refs and updater output over local bare-repository fixtures (refs present or absent, stdout lines, exit code, config bytes). Each case is written first and observed failing on the pre-change tree (no cleanup section, refs kept), and each Test Plan row carries a mutation that must turn it red.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/update-prune` on branch `change/update-prunes-stale-remote-branches`; no protected L3 path is touched.
- User decision: worktree
- Base ref: origin/main
- Inline review scope: `.aai/scripts/aai-update.mjs`, `.aai/SKILL_UPDATE.prompt.md`, `tests/skills/lib/aai-update.test.mjs`, `tests/skills/test-aai-update-node.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `CHANGELOG.md`, `docs/USER_GUIDE.md`, `docs/product/aai-update.md`, the intake and this spec, against origin/main.
- Code review required: true

## Scope

D1 (when). The cleanup step runs once per real update, inside `syncStep`, after a successful sync, after the doctor field report and before the `## Next` block. A dry-run returns before `syncStep`, so it runs no git command of this step and prints nothing new. A failed or signalled sync ends the run before it, as today.

D2 (what is fetched). `pruneOrigin(target, { child, env })` reads `remote.origin.url` (absent: skip `no origin remote`) and every `remote.origin.fetch` refspec of the target. It keeps only refspecs whose destination starts with `refs/remotes/origin/` (plus any negative `^` refspec), and passes them explicitly, so `--prune` can only remove refs under `refs/remotes/origin/`; a configured refspec into `refs/aai/*`, `refs/heads/*`, `refs/tags/*` or any other namespace is never fetched or pruned by this step. No usable refspec: skip `origin has no refs/remotes/origin/ fetch refspec`. The fetch is
`git -C <target> -c gc.auto=0 -c maintenance.auto=false fetch --prune --refmap= --no-recurse-submodules --no-tags --quiet origin <refspecs>`
with standard input closed, output discarded, `GIT_TERMINAL_PROMPT=0`, the inherited `GIT_DIR`, `GIT_WORK_TREE` and `GIT_COMMON_DIR` removed, and a 120 s timeout. The `-c` settings are per-invocation only (no config file is written); they keep a fetch-triggered auto gc from packing refs (the ref-guard hook refuses a `pack-refs` rewrite of `refs/heads/main`). `--no-tags` keeps tags untouched. `--refmap=` stops git from also applying configured refspecs that map a fetched branch into another namespace (without it a configured `+refs/heads/keep:refs/heads/keep` would rewrite a local branch); `--no-recurse-submodules` keeps `--prune` away from a submodule's own unfiltered refspecs (amendment after code review B1/N1).
The following exact line prefixes are a contract with the mutation column (indentation free):
- `const args = ['-C', target, '-c', 'gc.auto=0', '-c', 'maintenance.auto=false', 'fetch', '--prune', '--refmap=', '--no-recurse-submodules', '--no-tags', '--quiet', 'origin'];`
- `const tracking = specs.filter((s) => s.startsWith('^') ? false : destOf(s).startsWith(ORIGIN_TRACKING));`
- `if (!fetched) return { skip: 'fetch from origin failed (offline or no access?)' };`

D3 (count). The refs under `refs/remotes/origin/` are listed before and after the fetch; the count is the number listed before and absent after.

D4 (gone branches). Local branches (`refs/heads/*`) whose `%(upstream:track)` is `[gone]` are listed, each as `git branch -d <name>` (a name outside `[A-Za-z0-9._/@+-]` is single-quoted). Nothing is deleted.

D5 (output, stdout). Success:

```
(blank line)
## Remote branch cleanup
- Stale remote-tracking refs removed: <n> (git fetch --prune origin)
- Local branches with a gone upstream: none
```

or, with gone branches, the last line becomes `- Local branches with a gone upstream (<k>, none deleted; delete each one you no longer need):` followed by one `  git branch -d <name>` line per branch. Skip (no origin, no usable refspec, a failing fetch, a timeout, or any internal error): exactly one line `REMOTE-PRUNE SKIP <reason> - update unaffected`. The step never changes the exit code and never throws.

D6 (launchers). `aai-update.sh` and `aai-update.ps1` already run `aai-update.mjs` and stay byte-unchanged; the same output and ref effect is pinned through both.

D7 (companions). `.aai/SKILL_UPDATE.prompt.md` step 2 names the cleanup lines among what the agent relays and says the agent deletes no branch; this adds prompt-corpus bytes, so a prompt-diet ledger entry and a bumped TEST-012 checkpoint are folded in (`tests/skills/lib/prompt-diet-ledger.sh`). No new `.aai/**` file. CHANGELOG `## [unreleased] — feat: <title>` heading entry; a USER_GUIDE paragraph under `/aai-update`; the product doc `docs/product/aai-update.md` gains the cleanup section. The frozen reference corpus (`compareRuns`) and the parity driver absorb the new line as an expected, registered difference.

Non-goals: deleting local branches; `fetch.prune` or any persistent git config; anything on the remote host; Azure DevOps settings; a dry-run preview of what would be pruned.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Intake AC-001, Will do 1 | Spec-AC-01 | `bash tests/skills/test-aai-update-node.sh test_9441_prune_removes_stale_refs` | Exit 0; stale `refs/remotes/origin/*` gone, live ones kept, count line `2`. RED: refs kept, no section. |
| Intake AC-002, Will do 2 | Spec-AC-02 | `bash tests/skills/test-aai-update-node.sh test_9442_prune_keeps_local_state` | Gone branch listed with `git branch -d`, still present; refs outside `refs/remotes/origin/`, origin refs and `.git/config` bytes unchanged. RED: no listing. |
| Intake AC-003 | Spec-AC-03 | `bash tests/skills/test-aai-update-node.sh test_9443_dry_run_prunes_nothing` | Dry-run: every ref unchanged, stdout byte-equal to the unchanged dry-run block. |
| Intake AC-004 | Spec-AC-04 | `bash tests/skills/test-aai-update-node.sh test_9444_prune_failure_is_a_note` | Exit 0 and exactly one `REMOTE-PRUNE SKIP` line for no origin, a missing origin path, a blocked https origin, a timeout and a throwing child. |
| Intake AC-005 | Spec-AC-05 | `bash tests/skills/test-aai-update-node.sh test_9445_prune_through_launchers` plus the whole suite | Both launchers give the same section and ref effect; corpus, parity and Pester cases stay green. |
| Will do 3, D7 | Spec-AC-06 | `bash tests/skills/test-aai-update-node.sh test_9446_skill_relays_cleanup` | The skill names the cleanup section and the delete-nothing rule. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a real update runs in a target whose origin lost two of its branches THEN the run SHALL exit 0, remove exactly those two `refs/remotes/origin/*` refs, keep the refs of branches still on origin, and print `- Stale remote-tracking refs removed: 2 (git fetch --prune origin)` under `## Remote branch cleanup`. | done | TEST-9441 green; docs/ai/tdd/update-prunes-stale-remote-branches/red/test_9441_prune_removes_stale_refs.log, docs/ai/tdd/update-prunes-stale-remote-branches/green/test_9441_prune_removes_stale_refs.log, docs/ai/tdd/spec-update-prunes-stale-remote-branches/mutation-TEST-9441.txt | — | D1, D2, D3, D5 |
| Spec-AC-02 | WHEN that target also has a local branch whose upstream is gone, a local branch with a live upstream, a tag, a `refs/aai/*` ref and a configured `refs/aai/*` fetch refspec THEN the run SHALL list exactly the gone branch as `git branch -d <name>`, delete no local branch, leave every ref outside `refs/remotes/origin/` and every origin ref unchanged, and leave `.git/config` byte-identical. | done | TEST-9442 green; docs/ai/tdd/update-prunes-stale-remote-branches/red/test_9442_prune_keeps_local_state.log, docs/ai/tdd/update-prunes-stale-remote-branches/green/test_9442_prune_keeps_local_state.log, docs/ai/tdd/spec-update-prunes-stale-remote-branches/mutation-TEST-9442.txt; TEST-9447 and TEST-9448 green (review B1/N1): docs/ai/tdd/update-prunes-stale-remote-branches/red/test_9447_refspecs_not_applied.log, docs/ai/tdd/update-prunes-stale-remote-branches/green/test_9447_refspecs_not_applied.log, docs/ai/tdd/spec-update-prunes-stale-remote-branches/mutation-TEST-9447.txt, docs/ai/tdd/update-prunes-stale-remote-branches/red/test_9448_no_submodule_recursion.log, docs/ai/tdd/update-prunes-stale-remote-branches/green/test_9448_no_submodule_recursion.log, docs/ai/tdd/spec-update-prunes-stale-remote-branches/mutation-TEST-9448.txt | — | D2, D4 |
| Spec-AC-03 | WHEN the same target is updated with `--dry-run` THEN every ref SHALL stay unchanged and stdout SHALL equal the dry-run block of `renderDryRun` with no cleanup line. | done | TEST-9443 green; docs/ai/tdd/update-prunes-stale-remote-branches/red/test_9443_dry_run_prunes_nothing.log, docs/ai/tdd/update-prunes-stale-remote-branches/green/test_9443_dry_run_prunes_nothing.log, docs/ai/tdd/spec-update-prunes-stale-remote-branches/mutation-TEST-9443.txt | — | D1 |
| Spec-AC-04 | WHEN the target has no origin, an origin path that does not exist, an https origin the environment forbids, a fetch that times out, or a git child that throws THEN the run SHALL exit 0 with exactly one `REMOTE-PRUNE SKIP <reason> - update unaffected` line and no cleanup section, and the rest of the output SHALL be unchanged. | done | TEST-9444 green; docs/ai/tdd/update-prunes-stale-remote-branches/red/test_9444_prune_failure_is_a_note.log, docs/ai/tdd/update-prunes-stale-remote-branches/green/test_9444_prune_failure_is_a_note.log, docs/ai/tdd/spec-update-prunes-stale-remote-branches/mutation-TEST-9444.txt | — | D5 |
| Spec-AC-05 | WHEN the Spec-AC-01 fixture is updated through `aai-update.sh` and through `aai-update.ps1` THEN both SHALL print the same cleanup section and remove the same refs; the existing update suites, the frozen-reference corpus and the parity driver SHALL stay green. | done | TEST-9445 green; docs/ai/tdd/update-prunes-stale-remote-branches/red/test_9445_prune_through_launchers.log, docs/ai/tdd/update-prunes-stale-remote-branches/green/test_9445_prune_through_launchers.log, docs/ai/tdd/spec-update-prunes-stale-remote-branches/mutation-TEST-9445.txt | — | D6, D7 |
| Spec-AC-06 | WHEN the agent reads `.aai/SKILL_UPDATE.prompt.md` THEN its relay step SHALL name the remote branch cleanup lines and SHALL say that no branch is deleted. | done | TEST-9446 green; docs/ai/tdd/update-prunes-stale-remote-branches/red/test_9446_skill_relays_cleanup.log, docs/ai/tdd/update-prunes-stale-remote-branches/green/test_9446_skill_relays_cleanup.log, docs/ai/tdd/spec-update-prunes-stale-remote-branches/mutation-TEST-9446.txt | — | D7 |

## Implementation plan

- `aai-update.mjs`: constants `ORIGIN_TRACKING` and `PRUNE_TIMEOUT_MS`; exported `pruneOrigin` (D2 to D4, try/catch around the whole body) and `renderPrune` (D5); one call in `syncStep` after `doctorReport` and its signal check, followed by a signal check. All git runs go through the existing `child` (the one `spawnSync` call stays the only one).
- Tests: node:test cases TEST-9441..9446 in `tests/skills/lib/aai-update.test.mjs` with a fixture builder that makes a local bare origin, a clone as the target and the stub source of `aai-update-fixtures.mjs`; bash selectors `test_9441_*`..`test_9446_*` in `tests/skills/test-aai-update-node.sh`, registered in `main`.
- Corpus: `compareRuns` inserts the expected `REMOTE-PRUNE SKIP` line (blocked https origin, or no origin for the non-repository case U14) into the reference stdout of every real-run case before `## Next`.
- Edge cases: refspecs into other namespaces; negative refspecs; a fetch that never returns; a non-repository target.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9441 | Spec-AC-01 | integration | tests/skills/test-aai-update-node.sh | `test_9441_prune_removes_stale_refs`: a bare origin with branches main, keep, gone-a, gone-b; the target is a clone; gone-a and gone-b are deleted on origin; a real module update with the stub source exits 0, `refs/remotes/origin/gone-a` and `gone-b` are absent, `main` and `keep` are present, stdout holds the D5 section with count 2. RED pre-change: refs kept, no section. | target .aai/scripts/aai-update.mjs; `sed:s/'fetch', '--prune', /'fetch', /` drops the prune and the absence assertion must fail | green |
| TEST-9442 | Spec-AC-02 | integration | tests/skills/test-aai-update-node.sh | `test_9442_prune_keeps_local_state`: the TEST-9441 fixture plus local branches local-gone (upstream origin/gone-a) and local-keep (upstream origin/keep), tag v1, ref refs/aai/marker and fetch refspec `+refs/aai/*:refs/aai/*`; after the run stdout lists exactly `  git branch -d local-gone`, every ref outside `refs/remotes/origin/` and every origin ref equals its pre-run value, and `.git/config` is byte-identical. RED pre-change: no listing. | target .aai/scripts/aai-update.mjs; `sed:s/destOf\(s\)\.startsWith\(ORIGIN_TRACKING\)/true/` lets the refs/aai refspec through, refs/aai/marker is pruned and the unchanged-refs assertion must fail | green |
| TEST-9443 | Spec-AC-03 | integration | tests/skills/test-aai-update-node.sh | `test_9443_dry_run_prunes_nothing`: the TEST-9441 fixture with `--dry-run`; every ref of target and origin is unchanged and stdout equals `renderDryRun` for the target and source. | target .aai/scripts/aai-update.mjs; `sed:s/if \(args\.dryRun\) \{/if (false) {/` makes a dry-run sync and prune, and the unchanged-refs assertion must fail | green |
| TEST-9444 | Spec-AC-04 | integration | tests/skills/test-aai-update-node.sh | `test_9444_prune_failure_is_a_note`: real runs with no origin, an origin path that does not exist and an https origin under `GIT_ALLOW_PROTOCOL=file` each exit 0 with exactly one SKIP line naming the reason and no section, and stdout without that line equals the run output shape (evidence, doctor, Next); `run()` with an injected child whose fetch times out and one whose fetch throws gives the timed-out and the internal-error SKIP line with exit 0. | target .aai/scripts/aai-update.mjs; `sed:s/if \(!fetched\) return/if (false) return/` turns a failing fetch into a zero-count section and the single-SKIP-line assertion must fail | green |
| TEST-9445 | Spec-AC-05 | integration | tests/skills/test-aai-update-node.sh | `test_9445_prune_through_launchers`: the TEST-9441 fixture rebuilt for `aai-update.sh` (bash) and for `aai-update.ps1` (pwsh; a named SKIP-CASE where pwsh is absent off CI); each exits 0, prints the same D5 section and removes gone-a and gone-b. | target .aai/scripts/aai-update.mjs; `sed:s/'fetch', '--prune', /'fetch', /` drops the prune and the launcher absence assertion must fail | green |
| TEST-9446 | Spec-AC-06 | unit | tests/skills/test-aai-update-node.sh | `test_9446_skill_relays_cleanup`: `.aai/SKILL_UPDATE.prompt.md` names `Remote branch cleanup` and `REMOTE-PRUNE SKIP` in its relay step and says the agent deletes no branch. | target .aai/SKILL_UPDATE.prompt.md; `sed:s/Remote branch cleanup/Remote cleanup/` and the relay assertion must fail | green |
| TEST-9447 | Spec-AC-02 | integration | tests/skills/test-aai-update-node.sh | `test_9447_refspecs_not_applied`: the TEST-9442 fixture, whose config also maps `+refs/heads/keep:refs/heads/local-keep` (local-keep carries an unpushed commit) and `+refs/heads/*:refs/remotes/mirror/*`; after the run local-keep still points at its unpushed commit, no `refs/remotes/mirror/*` exists, and the D5 section lists local-gone. RED pre-fix: local-keep reset to origin. | target .aai/scripts/aai-update.mjs; `sed:s/'--refmap=', //` lets git apply the configured refspecs and the local-keep assertion must fail | green |
| TEST-9448 | Spec-AC-02 | integration | tests/skills/test-aai-update-node.sh | `test_9448_no_submodule_recursion`: the TEST-9441 fixture plus a file-transport submodule whose config fetches `+refs/aai/*:refs/aai/*` and holds `refs/aai/marker`, with `submodule.recurse=true` in the target; after the run the submodule marker still exists and the D5 section counts 2. RED pre-fix: the marker is pruned. | target .aai/scripts/aai-update.mjs; `sed:s/'--no-recurse-submodules', //` lets the fetch recurse and the marker assertion must fail | green |
Seams crossed: the updater to the target repository's refs and config (TEST-9441..9443 read the real refs and the real config file); the updater to a real bare origin over the file transport (no mock of git); the launchers to the module (TEST-9445 runs the shipped launchers); the updater output to the frozen-reference corpus and the parity driver (existing TEST-3969, TEST-3970, TEST-3975 run with the new line registered).

Residual risks and why the cases suffice:
- A real network fetch (https or ssh to a host) is never exercised: the fixtures use the file transport only (zero network). The fetch arguments are transport-independent; the blocked-https arm proves the failure path.
- An ssh passphrase or host-key prompt reads the terminal directly and could wait until the 120 s timeout; the timeout arm proves the run still finishes with exit 0.
- Windows `git` path handling is exercised only through the existing Pester and CI legs; the step passes the target path as one argv element like `changedFiles`.

## Verification

- RED: each Test Plan selector exits non-zero on the pre-change tree; logs under `docs/ai/tdd/update-prunes-stale-remote-branches/red/`.
- GREEN: each selector exits 0, logs under `docs/ai/tdd/update-prunes-stale-remote-branches/green/`.
- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-update-node.sh` exits 0; `tests/skills/test-aai-update.sh` and `tests/skills/test-aai-update-docs.sh` exit 0; the prompt-diet suite exits 0.
- `node .aai/scripts/mutation-run.mjs` once per Test Plan row with its declared mutation, then `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- One full sweep before the PR with `AAI_TEST_TIMEOUT=3600`, under a machine sweep slot.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- PASS criteria: all TEST-xxx green, every Spec-AC terminal.

## Evidence contract

Per artifact: ref_id `update-prunes-stale-remote-branches`, Spec-AC and TEST-xxx, command, exit code, evidence path under `docs/ai/tdd/update-prunes-stale-remote-branches/` (RED and GREEN logs) and the mutation records. Validation: one authoritative `VALIDATION-*.md` report with an admissible `aai-outcome-v1` block. Code review: one dual-verdict review over the inline review scope.

### Evidence by strategy

| Strategy     | Evidence this spec may demand                                   |
|--------------|-----------------------------------------------------------------|
| tdd / hybrid | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the full verification matrix — unchanged |
| loop         | per-TEST-xxx green runs; RED-proof observed, storage optional    |
| direct       | targeted regression tests green (exit codes) plus the scoped diff — NO stored RED artifact, NO matrix beyond the declared versions |
| untested     | the recorded strategy rationale plus the scoped diff — no test suites demanded for the scope itself |

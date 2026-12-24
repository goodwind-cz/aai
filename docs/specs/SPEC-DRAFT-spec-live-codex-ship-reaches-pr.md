---
id: spec-live-codex-ship-reaches-pr
type: spec
number: null
status: implementing
mutation_gate: v1
frozen_sha256: 94a3e264e15c1d4524482f5400dd8c2577be6e06f1e90e83431e540e5a7cf44d
ceremony_level: 2
user_visible: true
product_doc: docs/product/live-agent-dashboard-served-locally.md
links:
  requirement: live-codex-ship-reaches-pr
  rfc: null
  pr: []
  commits: []
---

# A Codex ship from AAI Live runs in its own clone and reaches a pull request

SPEC-FROZEN: true

## Links

- Requirement: live-codex-ship-reaches-pr (docs/issues/ISSUE-0172-live-codex-ship-reaches-pr.md)
- Builds on: SPEC-0357 (ship permissions, worktree, cancel), SPEC-0399 (ride-bound worktree decision)
- Technology contract: docs/TECHNOLOGY.md

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (chat answer "1" to the first scope table; then the menu option "Vlastní kopie repa", relayed by the coordinating agent, which replaces the linked-worktree part. The lists below restate that decision.)

### Will do
- Give each Codex ship run from AAI Live its own clone, with write access to that clone and to the network.
- Prepare, resume, end and explain that clone in AAI Live, treating everything the run wrote as untrusted.
- Prove it by one live run up to a pull request.
- Say plainly in the product doc what such a run can reach.

### Won't do
- Turn the sandbox off, or write to the user's Codex configuration.
- Change intake turns or Claude Code runs.
- Give a run write access to the main repository's git directory.
- Merge anything from the live run.
- Delete a clone that may hold unpushed work.

### Behaviour changes
- An autonomous Codex ship can reach the whole internet and use the signed-in GitHub account, so it can change other remote branches.
- A Codex ship no longer runs in a linked worktree. A ride that already has its own worktree is not continued by a Codex ship.
- Each Codex ship leaves a clone beside the project until the operator deletes it.

## Measurements (2026-12-24, codex-cli 0.172.0, macOS 27, git 2.54.0)

- M1 Clone recipe on this repository: `git init`, then `git fetch <checkout>` of HEAD and `refs/remotes/origin/*`, then checkout: 2.6 s, 88 MB, no alternates file, no file with a link count above 1, one local branch, the source path in no config line.
- M2 In that clone under `workspace-write` with `<clone>/.git` as the one extra writable root and network on: commit, `branch -D`, fetch, `push --dry-run` over https and the create-attempt record all succeed. Writes to the main `.git` (root, refs, hooks, objects), a sibling checkout, the clone's parent and the home directory are denied, and so are `.codex` and `.agents` in the clone, present or absent. The run can read the main `.git` and the user's files.
- M3 The Codex process itself runs outside its sandbox. With `core.fsmonitor`, `core.hooksPath` and hooks planted in the clone, `codex exec resume` executed none of them (fake local model server, empty `CODEX_HOME`); `git status` in the same clone executed both.
- M4 `git fetch <clone> <branch>` from another repository executed nothing with each of the attacks planted (config with fsmonitor, hooksPath, sshCommand and packObjectsHook; `config.worktree`; `.git/commondir`; a reflog symlink).

## Design

- D1 New library `lib/live-ship-clone.mjs` holds the clone path, preparation, sandbox options and the untrusted reader. Path: `<repo>-codex-<ref>` beside the primary checkout; branch `feature/<ref>`.
- D2 Preparation runs before any agent, so git there is still trusted. `git init`; fetch HEAD and `refs/remotes/origin/*` from the starting checkout by path (a pack transfer, no network, no credentials, no other local branch); a local branch named as the checkout's current one plus `feature/<ref>`, both at its HEAD; `origin` set to the checkout's own origin URL; its `user.name` and `user.email` copied. Uncommitted changes are not carried, as with the linked worktree.
- D3 Then: `worktree-seed.mjs --clone` copies an ignored AAI layer; the intake file is copied; a fresh STATE gets the focus and the decision `worktree` with path, branch and base, bound to the ride as SPEC-0399 requires, so the dispatcher does not ask again; the AAI hooks are installed. A failed hook installation does not stop the run: it is recorded in the run's progress and told to the agent.
- D4 Refused before an agent starts, naming the reason: an existing path, an existing `origin/feature/<ref>`, no `origin`, a checkout already dedicated to this ride, a ride whose STATE already has a spec or a phase after planning. A preparation that fails removes only the directory it created itself.
- D5 Options for the run only: `-a never -s workspace-write` plus `-c sandbox_workspace_write.writable_roots=["<clone>/.git"]` and `-c sandbox_workspace_write.network_access=true`. Intake and edit turns of Codex and all Claude Code turns keep their arguments.
- D6 The run row stays in the starting checkout's own database, with the clone path in a new column. The clone's sandbox cannot write it. There is no `moved` row and the clone is not a board checkout. A clone run does not occupy the starting checkout.
- D7 After preparation Live starts one process in the clone: Codex. It reads one file, `docs/ai/STATE.yaml`, without following a symlink in any component, non-blocking, only when it is a regular file of at most 1 MiB, and parses it with its own code in linear time.
- D8 A parked question is copied to the run row under a token unique to that turn. The answer goes into the resumed turn's prompt; Live writes nothing into the clone. A stale token is refused.
- D9 A pull request counts only when GitHub, asked from the starting checkout, confirms it in the project's own repository, open, with a head branch that has the ride's ref as one whole path segment. Up to five links of the agent's text are tried. Otherwise the run ends blocked and says why. Links in the text of a parked turn are not recorded.
- D10 Life cycle. Pause and resume keep clone and session. Cancel and hand over stop the process group and keep the clone; the card shows its path. Starting the same task again is refused while the clone exists. Live never deletes a clone after its agent has started: only the operator knows whether it holds unpushed work. The card and the product doc say when and how to delete it.
- D11 Continuing by hand: `git fetch` the branch from the clone into a normal checkout (M4) and review it there. The doc warns against running git, a git-aware shell prompt or an editor in the clone.

## Implementation strategy

- Strategy: tdd
- Rationale: a security boundary and a life cycle; each rule needs an observed RED first.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: PR-bound change while other rides are in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: fix/live-codex-ship-reaches-pr in /Users/ales/Projects/aai-worktrees/codex-ship
- Inline review scope: branch diff against origin/main

## Acceptance Criteria Mapping

All fixture rows run with `bash tests/skills/test-aai-live-serve.sh <selector>`, exit 0.

- Maps to: AC-001 (Will do 1)
  - Spec-AC-01: independent clone, exact options, starting checkout untouched.
  - Verification: TEST-001, TEST-002; M1 and M2 repeated with `codex sandbox`.
- Maps to: AC-002 (Will do 2)
  - Spec-AC-02: planted attacks execute nothing through Live and no symlink is followed.
  - Verification: TEST-003.
- Maps to: AC-003 (Won't do 2)
  - Spec-AC-03: other turns unchanged.
  - Verification: TEST-002 and the unchanged Claude rows of the same suite.
- Maps to: AC-004 (Will do 2)
  - Spec-AC-04: a ready clone, or no agent and a reason.
  - Verification: TEST-004, TEST-005, TEST-009.
- Maps to: AC-005 (Will do 2)
  - Spec-AC-05: parked answer, pause, resume, cancel, restart, pull-request check, card text.
  - Verification: TEST-006, TEST-007, TEST-008, TEST-010.
- Maps to: AC-006 (Will do 3)
  - Spec-AC-06: one live run.
  - Verification: TEST-002 pins the options; the live run's commit, PR, options, close and branch deletion are recorded in the validation report.
- Maps to: AC-007 (Will do 4)
  - Spec-AC-07: the product doc states reach, limits and the safe way to continue.
  - Verification: TEST-011, which runs the documented command against an attacked clone.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a Codex ship starts the system SHALL run it in its own clone with no shared objects, no alternates and the project's origin URL, with only that clone's git directory added as writable and network enabled, and SHALL leave the starting checkout unchanged. | done | TEST-001, TEST-002 | — | — |
| Spec-AC-02 | WHEN a run has planted git config, hooks, a commondir, a reflog symlink or a symlinked STATE in its clone the system SHALL execute none of it and SHALL surface no content from outside the clone. | done | TEST-003 | — | — |
| Spec-AC-03 | Codex intake turns and all Claude Code turns SHALL keep their arguments and checkout rules. | done | TEST-002 | — | — |
| Spec-AC-04 | WHEN a clone is prepared it SHALL hold the intake, the AAI layer, a valid STATE whose worktree decision is bound to the ride, and hooks or a recorded reason for their absence; WHEN it cannot be prepared the system SHALL start no agent, name the reason and leave existing files alone. | done | TEST-004, TEST-005, TEST-009 | — | — |
| Spec-AC-05 | Pause, resume, a parked answer, cancel, hand over, restart and the pull request check SHALL behave as D8 to D10 state, and no clone an agent has worked in SHALL be deleted. | done | TEST-006, TEST-007, TEST-008, TEST-010 | — | — |
| Spec-AC-06 | One live Codex ship from a private AAI Live instance SHALL open a pull request with the options of D5; the PR SHALL then be closed unmerged and its branch deleted. | done | PR 777, head 3ef0d3ce, closed unmerged, branch deleted (first attempt) | — | — |
| Spec-AC-07 | The product doc SHALL state what a Codex ship can reach, that single commands cannot be denied, the unproven platforms, when to delete a clone, and a hand-over command that executes nothing the run planted. | done | TEST-011 | — | — |

## Implementation plan

- New: `.aai/scripts/lib/live-ship-clone.mjs` (classified in `.aai/system/PROFILES.yaml`, mapped in `tests/skills/suite-map.yaml`).
- Changed: `lib/live-project-runs.mjs`, `lib/live-project-routes.mjs`, `lib/live-project-inventory.mjs`, `lib/live-project-platform.mjs` (head branch in the read result), `lib/live-waiting.mjs` (parse text), `lib/live-project-panel.js`, `worktree-seed.mjs` (`--clone`).
- Tests that used Codex as the stand-in for linked-worktree ships move to Claude Code, whose behaviour they describe.
- Docs: the product doc, `docs/USER_GUIDE.md` line on Codex ships, `CHANGELOG.md`.

Seams: state.mjs in the clone writes what Live reads (TEST-006); Live's preparation writes what the dispatcher reads (TEST-004); platform-adapter returns what the run row records (TEST-008); the clone records what `lib/pr-resume.mjs` claims (TEST-004).

Registry items closed by this scope: fu-live-codex-ship-reaches-pr.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | tests/skills/test-aai-live-serve.sh | a Codex ship runs in a clone with its own git directory, no alternates, no hardlinked object, only its two branches and the project origin; status, HEAD and branches of the starting checkout stay byte-identical and a second ship starts from it meanwhile | live-ship-clone.mjs `sed:s/'remote', 'add', 'origin', origin/'remote', 'add', 'origin', root/` | green |
| TEST-002 | Spec-AC-01, Spec-AC-03, Spec-AC-06 | integration | tests/skills/test-aai-live-serve.sh | the ship turn and its resume carry exactly the D5 options; a Codex intake turn carries none of them | live-ship-clone.mjs `sed:s/join\(clone, '\.git'\)/clone/` | green |
| TEST-003 | Spec-AC-02 | integration | tests/skills/test-aai-live-serve.sh | the agent plants fsmonitor and hooks in config, config.worktree and commondir, a reflog symlink, and swaps docs/ai for a symlink to a directory outside holding a parked STATE; board reads, resume, a pull request check, a parked question, a STATE built to be slow to read and cancel leave no marker, surface no outside text or unconfirmed link, leave the reflog target unchanged and do not hold the server; a control git status does create the marker | live-ship-clone.mjs `sed:s/stat\.isSymbolicLink\(\)/false/` | green |
| TEST-004 | Spec-AC-04 | integration | tests/skills/test-aai-live-serve.sh | the prepared clone passes check-state, holds the intake bytes, the seeded layer, identity and a decision the dispatcher counts for this ride, accepts a create-attempt record, has the hooks when their templates exist and a recorded note when they do not | live-ship-clone.mjs `sed:s/'--user-decision', 'worktree'/'--recommendation', 'optional'/` | green |
| TEST-005 | Spec-AC-04 | integration | tests/skills/test-aai-live-serve.sh | an existing path, a missing origin, an existing remote branch, a checkout dedicated to the ride and a ride with a spec each start no agent, name the reason and change nothing; a failed preparation leaves no directory | live-ship-clone.mjs `sed:s/if \(existsSync\(path\)\) throw/if (false) throw/` | green |
| TEST-006 | Spec-AC-05 | integration | tests/skills/test-aai-live-serve.sh | a question parked by state.mjs in the clone shows with its options, a stale token is refused, the answer resumes the same session with the label in the prompt, and nothing is written into the clone by Live | live-project-routes.mjs `sed:s/item\.parked\?\.token === token/item.parked/` | green |
| TEST-007 | Spec-AC-05 | integration | tests/skills/test-aai-live-serve.sh | pause and resume keep clone and session; cancel and hand over keep the clone and its files; a new start of the task is refused while the clone exists and accepted after it is moved away; resume of a run whose clone is gone is refused | live-project-runs.mjs `sed:s/cloneExists\(current\.clone\)/true/` | green |
| TEST-008 | Spec-AC-05 | integration | tests/skills/test-aai-live-serve.sh | an open PR of the project on the ride's branch ends the run as pull-request; a PR of another branch or of a longer ref, a merged PR, a foreign repository and a failing gh each end it blocked with the reason | live-project-runs.mjs `sed:s/found\.headRef\?\.split\('\/'\)\.includes\(ref\)/true/` | green |
| TEST-009 | Spec-AC-04 | integration | tests/skills/test-aai-worktree-seed.sh | `--clone` seeds an independent clone at the same commit and refuses a linked worktree and a clone at another commit; without the flag a clone stays refused | worktree-seed.mjs `sed:s/refuse\('CLONE_HEAD'/void ('CLONE_HEAD'/` | green |
| TEST-010 | Spec-AC-05 | unit | tests/skills/test-aai-live-serve.sh | the card of a clone run shows the path, the warning against running git there and, once ended, that Live does not delete it; a run without a clone shows none of it | live-project-panel.js `sed:s/if \(run\?\.clone\)/if (false)/` | green |
| TEST-011 | Spec-AC-07 | integration | tests/skills/test-aai-live-serve.sh | the product doc names internet, readable files, GitHub account and merging, no per-command denial, the unproven platforms and deletion; its documented fetch command, run against a clone with every planted attack, brings the commit over and executes nothing | docs/product/live-agent-dashboard-served-locally.md `sed:s/refs\/heads\/review\//refs\/heads\/elsewhere\//` | green |

Residual risks:
- The sandbox itself is proven by M1 to M4 and the live run, not by CI: suites use fixtures only.
- Only macOS was tried. On other platforms the same options are passed and their effect is unproven.
- M3 holds for codex-cli 0.172.0. A later Codex that runs plain git in its working directory on resume would execute planted config outside the sandbox.
- A process that escapes the agent's process group could still change the clone while Live reads one file. The read is bounded and symlink-free per component, not atomic.
- The run can read the user's files and has the network, so it can disclose them. That is the granted access, stated in the product doc.

## Verification

- Commands: the two suites above, `node .aai/scripts/spec-lint.mjs`, one full sweep, one live run.
- Evidence artifacts: docs/ai/tdd logs and mutation records (local, gitignored).
- PASS criteria: all TEST-xxx green and all Spec-AC in a terminal status.

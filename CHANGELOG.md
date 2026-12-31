# Changelog

All notable changes to AAI are documented in this file. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). AAI does not yet
follow semantic versioning — entries are grouped by date or release event.

For target projects: run `/aai-update` to pull the latest layer. After
updating, run `/aai-doctor` to surface any migration actions specific to
your project (for example, the STATE-to-local migration introduced in
RFC-0001).

Every entry heading follows `## [unreleased] — <type>: <title>` (Keep-a-
Changelog style: type is feat/fix/docs/chore/ci/..., title a short summary).
Every release path (the plan, `--dry-run`, the local cut and the remote
finish) rolls through one transform. The plan, `--dry-run` and the local cut
refuse with exit 12: a bare `## [unreleased]` scaffold with body text, a
`## [unreleased]` heading with other trailing text than the `— ` form, an
entry whose title or body is empty, and a file that is not valid UTF-8. The
remote finish refuses the same headings and empty entries with exit 20 and
does not check the encoding. A cut with zero rollable entries is refused too
(exit 13). The `<type>: <title>` shape beyond the prefix is a house
convention this preamble states, not a rule the parser checks. A bare, EMPTY
`## [unreleased]` scaffold is fine — it is the marker a cut leaves on top.

The release-notes gate treats user-facing documentation as shipped: a change
to `README.md`, `AGENTS.md`, `CLAUDE.md`, `CODEX.md`, `GEMINI.md`, `SKILLS.md`,
`docs/USER_GUIDE.md` or anything under `docs/product/` needs a new unreleased
entry or a `no-notes: <reason>` line. Other docs paths stay exempt, as do
`CHANGELOG.md`, `tests/` and evidence under `docs/ai/`.

## [unreleased]

## [v2027.01.01] — fix: Seven scripts no longer cut long output on a pipe (console-log-then-exit-across-41-clis)

- Fixed: `check-cd-subshell-leak.mjs`, `check-base-ref-pins.mjs`, `check-committed-scope.mjs`, `tracked-ignored.mjs`, `unattended-gate.mjs`, `roadmap-propose.mjs` and `ride-sweep.mjs` lost everything after the first 64 KiB when their output went to a program that read slowly. The output now arrives whole. Exit codes and text are unchanged.

## [v2027.01.01] — fix: A feedback report no longer shows a local document path (close-feedback-and-node-rfcs)

- Fixed: a report sent to the public AAI repository could show the path of a document in your project, and the file name can tell what the project is about. New reports leave such a path out. An AAI document number stays.
- The path remains in your local record. Nothing else about capture or the confirmation before sending changed. Reports already published are not edited.
- Limits: a file name without a folder, or a document name written as plain words, is not recognised in any field, and a comment you write by hand is not checked. The guidance no longer asks for paths in such a comment.
- Sending reports without your confirmation is no longer planned. The refusal of `mode: auto` now says it is not available.

## [v2027.01.01] — fix: Reservation failures name their cause, and the PR stamp works on the first run (pr-ceremony-errors-and-stamp)

- When a document number cannot be reserved on the server, the warning now says what was attempted and why it failed: unsupported by the server, permission, connection (or timeout), or unknown. Each cause has its own next step. Before, every failure advised to run the same command again, which cannot help without the right permission.
- A cause that is not recognised is called unknown, with Git's own text.
- With a translated Git, a number already taken by somebody else could be mistaken for a failed push. The allocator now asks Git for English on every push.
- `close-work-item.mjs --stamp-pr <N>` fills the empty PR field the close leaves. Before, it refused, and the close had to run a second time. A field that holds another number is still refused.
- Exit codes, retries and the provisional number are unchanged. Not tried against a live Azure server.

## [v2027.01.01] — ci: the release dry-run and the Node 22 tests run on several runners (ci-dry-run-shards)

- Changed: the release dry-run job runs on three runners and the Node 22 tests on two, in a job of their own. The required check keeps its name and is red when a part is red, cancelled or missing, and when a release-note reader ran twice or not at all.
- Changed: all suite weights are measured again from five main runs.
- Estimate from a replay of 23 recorded pull requests that change behaviour: about 15 minutes to the required check instead of 26, for about 9 more runner minutes per run.

## [v2027.01.01] — fix: five wrong answers of the AAI checks (five-old-follow-ups)

- Fixed: the docs audit no longer reports a reopened document as `probable-false-open` because a later commit talks about it. After a reopen, a commit that changes only records (governed documents, `docs/ai/` except its `.yaml` files, the `docs/INDEX*.md` pages) does not count as delivery. A document whose work was delivered in any other file is still reported.
- Fixed: `lane-gate.mjs --sweep-check` prints `outcome=no-record` instead of `outcome=live` when a pull request has no `pr_sweep` record, and says that it looked nothing up. The CI job no longer claims a consistent record then. What is allowed or denied is unchanged.
- Fixed: the loop no longer dispatches a Metrics Flush again and again for a closed focus without a work item whose runs the flush refuses. It names `state.mjs clear-focus`; the runs stay in STATE.
- Changed: `autonomy: high` keeps a recorded worktree decision and no longer replaces it with `inline`. When STATE records a worktree at another path and names no ride, the stop stays with you.
- Changed: `/aai-tests-audit` never proposes a non-shell test file (`.test.mjs`, `.Tests.ps1`) for removal. It stays `suspect`.

## [v2027.01.01] — fix: an idle Codex sub-agent no longer stops an unattended ride (codex-idle-descendant-false-park)

- Fixed: with a token budget on Codex, one sub-agent that had not made a model call yet (just started, never used, or started before the run) made the usage of the whole run unknown. An unattended ride stopped, and an attended ride had no token budget. The budget now counts the other threads and names the sub-agent: `enforcement=degraded no_model_call=<id>`.
- Unchanged: a sub-agent that shows work but has no readable usage still gives `token budget NOT enforced` (exit 4). If its log is still growing, the budget first waits up to 25 seconds for the usage, because Codex writes it a few seconds after the work.

## [v2027.01.01] — feat: Claude Code agents cannot run pkill or killall (kill-by-name-guard)

- New: the optional AAI checks for Claude Code block `pkill` and `killall` for the agent and its sub-agents. Both can end your applications or the work of another agent. The agent is told to end only a process it started itself, by its exact PID.
- Where the checks are on, the two commands never pass. `kill <pid>` still does, and so does a mere mention, for example in a commit message.
- To switch it on, run `bash .aai/scripts/aai-bootstrap.sh --with-claude-hooks`. A project that has the older checks needs the same command once more after the update.
- It is a guard against habit. A script file that calls `pkill` still runs. Codex is not covered.

## [v2026.12.31] — fix: A test run started through the wrapper reuses an earlier pass (wrapper-run-reuses-earlier-pass)

- Fixed: a suite started through `aai-run-tests.sh` never reused its earlier pass, because the comparison held the run id, start time and temp directory the wrapper makes new for every run. These now count only as present. A second run on unchanged content reports the suite as REUSED, as a direct framework run did before.
- Unchanged: every other variable, for example the timeout or the ride, is compared by its value. CI, the full sweep and `AAI_SUITE_REUSE=0` still run everything. A wrapper run and a direct run do not reuse each other.

## [v2026.12.31] — fix: a core install has no skill whose script it lacks (ISSUE-0187 / SPEC-0425)

- Changed: `/aai-overview` and `/aai-factory-report` are gone from an install with `--profile core`. The core profile never had their scripts, so they failed when called. The next core update removes them and names each.
- Only a text AAI shipped is removed. A copy you edited, or one with a file of yours next to it, stays.
- The skill lists of a core install leave out the same two. The full profile is unchanged. `--profile extended` brings both back.

## [v2026.12.31] — fix: every shown start command exists (ISSUE-0187 / SPEC-0425)

- Changed: a routine emitted for Gemini now runs `cat "<prompt file>" | gemini`. The old one used `gemini --prompt-file`, which Gemini CLI does not have, so it only printed the usage text. If you installed such a routine, emit it again.
- The generic routine line shows the same pipe and says what to do with a CLI that reads no standard input.
- `SKILLS.md`, `.aai/AGENTS.md`, `.aai/SUBAGENT_PROTOCOL.md` and the `/aai-issues` page show `codex "Read .aai/SKILL_INTAKE.prompt.md and follow it"` and the like instead of the same flag.

## [v2026.12.31] — fix: watch-ci no longer passes on an incomplete check list (watch-ci-partial-check-list)

- Fixed: `watch-ci` could report "all passed" while a workflow run of the same commit had not registered its checks yet, for example right after a push and an edit of the pull request body. It now waits for every workflow run of the head and for every check the base branch requires, names what it waits for, and exits 3 at its deadline instead of 0.
- Changed: while no workflow run of a pull request event exists (a repository without workflows, path-filtered workflows, push workflows only), success takes 30 seconds longer.
- Changed: with `--required` a required check that has not reported holds the wait; an optional check still cannot. The new `--required-reported` is the old meaning, for the release command, which waits for missing required checks itself and behaves as before.
- Azure DevOps is not affected.

## [v2026.12.31] — feat: AAI Live shows the steps of an agent run in the task detail (CHANGE-0320 / SPEC-0424)

- New: the task detail has a part **Agent steps**. It lists the latest 200 steps AAI Live keeps for the task: tool calls, messages, denials and the result, each up to 500 characters. Before, they were stored but no page showed them.
- The list refreshes itself while the agent works, keeps your place and text selection, and stays readable after the run ends.
- Steps are stored per task, so older ones can come from an earlier run of the same task. Tool output and runs started outside AAI Live are not included.

## [v2026.12.30] — fix: a test run on Windows no longer ends processes of other programs (ISSUE-0186)

- What could happen before: on Windows with Git Bash, the test wrapper could force-end an unrelated Windows process, together with all processes it had started, after any test run. A program could close without a warning and lose unsaved work. With administrator rights it could also be a Windows system process; in the worst case the machine was unusable until a restart.
- Affected: every release from v2026.07.20 to v2026.12.29, when a run went through Git Bash. That is `aai-run-tests.ps1` on a machine without a working WSL, and `aai-run-tests.sh` started from Git Bash. `/aai-doctor` and `/aai-update` start a short test run and were affected too. macOS, Linux and runs inside WSL were not. Run `/aai-update` to get the fix.
- Cause: after each run the wrapper passed a process number of Git Bash to `taskkill`. Windows numbers its processes separately, so nothing happened unless another process had that number. A test run itself could also return a wrong exit code or never finish.
- Now: without a Windows process number the wrapper does not call `taskkill`. Exit codes and the time limit do not change.
- CI: the Windows wrapper checks count the `taskkill` calls on a real Windows machine, and three steps stop after 5 minutes when they hang.

## [v2026.12.30] — fix: stopping AAI Live on Windows ends its agents too (CHANGE-0318 / SPEC-0422)

- Changed: on Windows `/aai-live stop` and `restart` first ask the server to stop. It ends the agents it started and then itself, as it does on macOS and Linux. Before, the server was ended by force and its agents kept running.
- If the server does not answer within 30 seconds, or does not exit within 15 seconds after that, it is still ended by force, and the stop says that agents may still run. This also happens with a server that was started before you updated: cancel its running tasks on the page before you stop it.
- New: `node .aai/scripts/aai-live-serve.mjs --stop <pid>` sends this request. It works only from the checkout the server runs in, not over HTTP, and never ends a process itself.

## [v2026.12.30] — feat: watch-ci waits for the checks of an Azure DevOps pull request (CHANGE-0319)

- Changed: `/aai-pr` on Azure DevOps waits for CI after the pull request is open, up to one hour, as it does on GitHub. Before, `watch-ci` exited 3 there at once and the ceremony did not run it.
- `watch-ci` returns the same results as on GitHub: 0 passed, 5 failed with the names of the failing checks, 3 could not tell, 2 wrong arguments. It reads the build validation and status check policies and the pull request statuses. `--required` keeps the policies marked Required.
- A missing reviewer approval, an open comment or a missing work item neither holds the wait nor fails it. A result of an older push does not count.
- Tested only against simulated answers, not against a real Azure DevOps project. GitHub works as before.

## [v2026.12.29] — chore: the launchers retired in v2026.11.11 are deleted (DEBT-0017 / SPEC-0420)

- Deleted: `.aai/scripts/autonomous-loop.sh` and `.ps1`, `aai-canonicalize.sh` and `.ps1`, `migrate-yaml-to-jsonl.sh` and `.ps1`, `pre-commit-checks.ps1`, and the `/aai-canonicalize` skill. Since v2026.11.11 they only printed a notice that they would go. Running one in a new install now ends in "file not found" (delete-retired-launchers).
- Use `/aai-loop` instead of `autonomous-loop` and `bash .aai/scripts/pre-commit-checks.sh` instead of `pre-commit-checks.ps1`. The other two have no replacement.
- `/aai-update` removes the skill and its prompt from your project. It leaves the old scripts in `.aai/scripts/` and names each in a `PRESERVE target-only script` line, because it cannot tell them from your own. You can delete them. If you update from a release older than v2026.11.11, these copies are the full old scripts and still run; delete them, because nothing maintains them.
- If the `protected_paths_l3` list in your `docs/ai/docs-audit.yaml` names `pre-commit-checks.ps1`, you can remove that line. It has no effect any more.

## [v2026.12.29] — fix: triage no longer calls a crashed docs audit clean (ISSUE-0184 / SPEC-0419)

- Changed: when the docs audit exits with an error and prints no verdict, `triage` says so and reads NEEDS-ATTENTION, and `triage --check` exits 1. Before, it read CLEAN and exited 0. A scheduled `triage --check` can therefore start to fail where the audit has been crashing unnoticed.
- The word `NEEDS-TRIAGE` counts only in the verdict line of the audit, no longer anywhere in its output.
- In a folder where `git status` fails, for example one without Git, the working tree reads `unknown` instead of `clean`.

## [v2026.12.29] — fix: the overview, the factory report and the close record state only what was recorded (ISSUE-0184 / SPEC-0419)

- The overview shows "agent time not measured" for a delivered item without a measured time. Before, it showed 0 minutes or nothing. In `overview-data.json` the value is `null`.
- The overview links only a review report (`review*.md`) as the code review, no longer a log or a script that lies beside it.
- The factory report no longer says that a waived ride ran no validation. One may have run and failed.
- Changed: a new `work_item_closed` event carries the validation result that `docs/ai/STATE.yaml` proves: `pass`, `waived`, `fail`, `not_run` or `unknown`. Before, every close recorded `pass`. Events already written stay as they are, and the value never stops a close.

## [v2026.12.29] — fix: metrics count only what they name (ISSUE-0184 / SPEC-0419)

- The metrics report has no empty `n/a` rows for typed records such as `pr_ci` any more. One line names how many it left out.
- The CI record of a pull request counts only the workflow runs of that pull request. Runs of another one that used the same branch name, also from another repository, no longer count. Records already written stay as they are.
- `ride-status` counts only the current mutation records, not the archived ones.
- `state.mjs append-run` and `amend-run` no longer end an open stall. The next real step of the ride does.

## [v2026.12.29] — fix: the evidence digest and the tests audit name what they could not check (ISSUE-0184 / SPEC-0419)

- The evidence digest is not clean when a gate script is absent. Its `DIGEST` line has a new field, `gates_absent`.
- `/aai-tests-audit` prints a NOTE with the file and line when a word that looks like a heredoc hides the rest of a test file.

## [v2026.12.29] — fix: stopping AAI Live ends the agents it started (ISSUE-0185 / SPEC-0418)

- Closing the terminal of `aai-live` ends the agents started from its page. Until now they kept running with nobody watching them.
- Every way of stopping the server (Ctrl-C, `/aai-live stop`, a closed terminal) now kills an agent that ignores the first request after 4 seconds. Without a running agent the stop is as fast as before.
- Agents started elsewhere, audits and the AAI update keep running.
- On Windows Ctrl-C ends the agents with `taskkill`, as before. `/aai-live stop` ends the server by force there and does not reach them; cancel running tasks on the page first.

## [v2026.12.29] — fix: AAI Live no longer refuses starts for a wrong reason (ISSUE-0185 / SPEC-0418)

- An agent that could not be started does not block its checkout until a server restart.
- A stopped agent that never disappears blocks its checkout for at most 30 seconds. The server then prints one warning.
- A run of a server that is gone is no longer refused because another program got the same pid. This works on macOS and Linux and for runs started from this version on. In any doubt the refusal stays.

## [v2026.12.29] — fix: the AAI Live page stays responsive during long work (ISSUE-0185 / SPEC-0418)

- The worktree of a Claude Code ship is prepared in the background. The page stays usable and the run can be cancelled meanwhile.
- When that preparation fails, Live removes the path and the branch it created, so the next start is not refused. It keeps them once the task's state was handed over to the worktree.
- Stranded intakes are looked up in the background. After a start the page can say for a moment that it is still checking.
- Stopping an agent on Windows no longer freezes the page.

## [v2026.12.29] — fix: AAI Live keeps the clone path, the late merge and the finished answer (ISSUE-0185 / SPEC-0418)

- When a task from a Codex ship is started again with another agent, the card keeps naming the clone of the earlier run as long as it exists.
- A merge that GitHub confirms only later is recorded in the CI metrics once, when the page next reads the pull request.
- The intake decision page recovers from a failed read after your answer and shows that the rule was saved. After about 30 seconds without contact it points to the original chat.

## [v2026.12.29] — fix: test runs no longer fill the temp directory (ISSUE-0183 / SPEC-0417)

- The AAI suite runner gives every suite a temp directory of its own and removes it when the suite ends, whatever the result. Suites that left directories behind when started directly now remove them too.
- The next run removes the temp directory of a run that was killed. It does so only when the directory names its owner process, that process is gone, the directory belongs to you and nothing has it open. In any doubt it stays.
- When a run leaves new `aai-*` entries in the shared temp directories, the runner prints one warning. The result of the run does not change.
- `aai-live` removes at start the index caches of checkouts that no longer exist. Restart a running board to get this.
- What is already in your temp directory from earlier runs stays. It names no owner, so AAI does not remove it.

## [v2026.12.29] — fix: the secrets gate and the merge policy judge what they are meant to judge

- Changed: in every file the pre-commit secrets gate now also judges quoted values under keys that end in `token`, `secret`, `pwd` or `access_key`. It blocks when the value looks like a credential and holds a digit or a symbol. A harmless constant that is now flagged can be exempted with a reviewed `fingerprint` line in `docs/ai/secrets-allowlist.txt` (ISSUE-0181).
- Changed: an allowlist `path` glob that is almost a catch-all (a `*` and nowhere three literal characters in a row) is refused and blocks the commit, as a complete catch-all does. If your allowlist has one, name the folder or file it is meant for.
- In files whose name says credentials the gate now also reads `.hcl`, `.config`, `.cnf`, `.jsonc`, `.json5`, `.csv`, `.tsv` and templated config files, the values of XML elements, and `key:value` lines of `.properties` files.
- More private key layouts are found: with armor header lines, and with a continuation or a closing quote behind the first body line.
- A large file on one line is scanned in time linear in its size: 0.5 MB took 33 seconds, now under one.
- Changed: `merge-policy.mjs --check` judges a pull request only by its own ride. When the spec and intake do not name the pull request, or the validation or review belongs to other work, lanes with ride conditions deny, and a line `ride=not_bound reason=<code>` says why. Who may merge is unchanged.
- `?` in a merge policy glob matches one character, also an emoji.

## [v2026.12.29] — fix: a state file with Windows line endings is read and kept

- With CRLF line endings in `docs/ai/STATE.yaml`, the live page did not find the ride or the parked question, the project overview showed no focus, phase or verdicts, the validation report check did not find the documents in focus, the test container labels named no ride, and the close reported a recorded token usage as missing. All of them now read the file as with LF (ISSUE-0180 / SPEC-0414).
- A `state.mjs` write keeps CRLF. Before, a normal write turned the file into LF. A file that mixes both is still stored with LF, or refused by the writes that change only single entries. Existing files are not converted.

## [v2026.12.29] — fix: a fresh install no longer offers skills and commands that do not work (ISSUE-0182 / SPEC-0415)

- The core profile no longer installs skills that lead to a missing file. `aai-sync --profile core` left out the prompts of 22 skills but still installed their wrappers for Claude Code, Codex, Gemini and `.agents`. A re-sync also removes such wrappers from an older core install and names each one. The lists in `SKILLS.md` and the two `skills/README.md` files leave out the same skills. A skill the project wrote itself is kept, and `--profile extended` brings all skills back.
- `CODEX.md` and `GEMINI.md` show a start command that exists, for example `codex "Read .aai/SKILL_INTAKE.prompt.md and follow it"`. The `--prompt-file` flag they named is in neither vendor's command reference.
- The skill catalog shows the prompt file of `aai-tech` instead of calling it a script-only skill.
- The `aai-ship` description says that one scope question comes before the ride.
- `README.md` and the skill protocol name the product Grok Build (formerly Cursor).
- The Docker build command that bootstrap writes for a project with only a Dockerfile no longer ends its tag with a dash. A directory name without any usable character gives the tag `app`.

## [v2026.12.29] — fix: the way to a pull request no longer stops where nothing is wrong

- A second push into your own pull request is no longer reported as a conflict with itself. The own pull request is recognised by its head branch and head repository; any other open pull request that changes the same generated page still stops the push (ISSUE-0178).
- Numbering an intake document no longer asks the owner for a signature on the spec that names it by its slug. `spec-amend.mjs restamp` undoes exactly that rename and compares the frozen hash; if anything else changed, the signature is still asked for.
- The audit part of the check before the push (`nothing-left-behind.mjs`) uses the default branch of the remote when no base is recorded, so projects without a branch `main` are no longer stopped by findings that are not theirs. It also no longer lists stranded intakes, which are for information only, as findings to fix.
- The same check now sees more in one case: when the base branch already contains the current commit, every audit finding stops the push. Until now it looked only at uncommitted files then and could pass. This also applies to a branch that has no commit of its own yet.
- The validation report of a level 0 change, whose spec is a part of the change document, is accepted with that one document as both sources. At every other level two different documents are still needed.
- `follow-ups.mjs verify-closures` no longer reads a list below "Registry items closed by this scope: none." as items that were closed.

## [v2026.12.29] — fix: commands that write the ride record no longer do the wrong thing silently

- `reconcile-telemetry.mjs` no longer deletes committed ledger lines when the ledger is given under another name than Git knows, for example `docs/ai/events.jsonl` on macOS or Windows. It recognises the file and moves only its uncommitted lines.
- `state.mjs reset-block last_validation --force code_review` resets both blocks. Before, `--force` took the next word as its value and the failed review stayed in the record.
- `state.mjs set-worktree --user-decision` no longer presents the branch, path and review scope of the previous ride as those of the new one. It removes what the call does not name and prints what it removed. The base stays, because planning writes it before the decision; the note names it.
- `state.mjs clear-focus` closes a work item that had no `phase` or `status`, and says so when there is no work item to close.
- `state.mjs append-run` prints a warning when a run starts before the previous run of the same ride ended. The run is still recorded, because roles may run side by side.
- New refusals, nothing written (exit 2, the last one exit 3):
  - `state.mjs set-focus --type technology_extraction` while a ride is in focus. Go on without the step; the ride keeps its focus.
  - `state.mjs set-strategy --ref` with an empty or malformed ride. Give a display id such as `ISSUE-0179` or a slug.
  - `state.mjs reset-block <block> --force <word>` when the word is not a block name. Before, the word was ignored.
  - `reconcile-telemetry.mjs` with a ledger name that Git does not track, on a file system that reports no file numbers. Pass the name Git uses.

## [v2026.12.29] — feat: files that were uncommitted before the work started no longer stop the pull request

- When AAI starts work, it records which files are already uncommitted and a fingerprint of each. The check before the push (`nothing-left-behind.mjs`) lists such a file under `files_inherited` instead of stopping, if it did not change and does not belong to the pull request (CHANGE-0317 / SPEC-0411, RFC-0016 phase D).
- Still stopping the push: a file that appeared or changed during the work, belongs to the pull request, is staged, cannot be read, or is used by AAI or its generated pages (documents under `docs/`, everything under `docs/ai/`, `.aai/` and `.claude/skills/`) or by Git itself (such as `.gitattributes`, `.gitignore`, hooks and included config files). Each one is now printed with its reason. All other checks are unchanged.
- The record is made by the first step of the AAI loop and stays in the Git directory of that checkout. It is never committed. Without it every uncommitted file stops the push as before, and a NOTE says why; this includes work that was already under way when you updated. The base branch is the one recorded for the work, else the remote's default branch as Git knows it locally (`origin/HEAD`), else `main`.
- Projects with symbolic links get no benefit from this change: one committed link anywhere, or any link in the folders the generated pages are made from, and every uncommitted file stops the push as before.
- The check compares files with that record and does not know who changed them, nor does it find every way in which a listed file can influence what is committed, for example through a script, a tool or a Git setting. The new code may also depend on a listed file, so tests can pass locally and fail in a clean checkout; the check prints a hint about this. See Limits in `docs/product/ride-completion.md`.

## [v2026.12.26] — feat: /aai-security-audit reports secrets, known vulnerabilities and risky scripts, and fixes only approved batches

- New manual skill `/aai-security-audit` (`.aai/scripts/security-audit.mjs`) reports committed secrets in tracked files and in the git history (rule and place only, never the value), known vulnerabilities for the CI actions, npm and pip packages, proxy and server images and frontend libraries in use (advisory, affected range, and whether your version is in it), and risky shell and Node patterns. It writes only its report, and shows a name, version, image or path only when it has the shape of one; anything else reads `(withheld)` with its place.
- The advisory lookup sends package names only, to the public OSV database, and only names for which an npm lock file gives exactly the public address, a short fixed list of well-known actions, images and page libraries, or names which `--public` marks; `--private` always wins, `--offline` sends nothing, and the report names every package that was not looked up. A part that could not be checked makes the verdict `INCOMPLETE`; the report never says that there are no vulnerabilities, and it lists what it cannot see. The shell and Node pattern parts are a check for orientation: they always read `best-effort`, never `complete`, because an ordinary command can be missed too. Secrets, packages and patterns are each read by a process of its own for at most 10 minutes; one that hangs or crashes reads `not completed`, and the report is still written.
- Fixes run only on a batch you approve. Each one needs the same test recorded failing before it and passing after it, and `--verify` runs the full sweep; a red sweep stops every later batch. Secrets are never changed: their owner rotates them.

## [v2026.12.26] — feat: review scopes for file names with spaces and commas, and a command for validation waivers

- `state.mjs set-code-review --scope-path <path>` (one flag per path) stores the review scope as a list. Names with spaces, commas, semicolons and accented letters come back unchanged in every reader (CHANGE-0314, RFC-0016 phase C).
- `--scope` still takes plain paths and diff ranges. A text that can be read in two ways is now refused when it is written, exit 2, and the message names `--scope-path`. Existing STATE files are not rewritten, and a scope that `state.mjs` wrote is read as before. A scope edited by hand into another shape is now reported as not readable instead of being read in part. In a STATE file that only the AAI tools wrote, a scope write changes nothing else. Many hand edits that make this unsafe are refused, exit 1, but not all: on a STATE file edited by hand a scope write can still damage the file and exit 0 (see Limits in `docs/product/typed-review-scope-and-waiver.md`). A file with CRLF line endings keeps them in these two writes.
- `check-committed-scope.mjs` and the product documentation check now read a text scope the same way; the second one used to miss comma-separated and accented paths.
- `validation-waiver.mjs write` writes a validation waiver. It needs the actor, the ride, the time, the reason and, for an owner waiver, the text that says where the owner decided. It refuses while a pass or fail is recorded last or for this ride, and when `last_validation` or `metrics` in STATE is not in the exact form the AAI tools write; the message names the line to correct. A STATE file edited by hand may need that correction first. The rules for who may waive are unchanged.
- `state.mjs append-run` leaves out an empty `--note` instead of writing a note without text, and a bare carriage return in a free text counts as a line break instead of breaking the file.
- The RFC-0016 status of phase B now says what was delivered and what is open.

## [v2026.12.26] — feat: a question written as a numbered list is sent back once to become a menu

- The operator rule now says what a dismissed menu means: only that question is
  postponed, and the next one is a menu again. Options in text are for tools
  without a menu.
- A new optional check for Claude Code and Codex: when an answer ends in a
  numbered list to choose from, the agent is sent back once and asks with the
  menu. In Claude Code you see its notice under the heading "Stop hook reported
  a problem". It knows common Czech and English wordings, so some questions
  pass, and now and then it costs a needless short turn.
- Claude Code: run `bash .aai/scripts/aai-bootstrap.sh --with-claude-hooks`
  (again, if you use the AAI hooks already). Codex: projects that already
  registered `codex-hook.mjs` for `Stop` get the check with this update.
- It is not active in subagents, `claude -p`, the Agent SDK or `codex exec`.
  See `docs/product/question-is-a-menu-guard.md`.

## [v2026.12.26] — feat: the PR ceremony records how long each of its steps takes

Every `/aai-pr` run now records the start, end and outcome of its steps: preconditions, numbering, staging, close, push, PR creation and PR stamping. `node .aai/scripts/loop-digest.mjs --ref <ride slug>` shows them, one table per run, and `/aai-profile` uses the same digest. An interrupted step, human waiting, tokens and cost read `unknown`, never zero. The record is `aai/pr-steps.jsonl` inside the project's git directory: it is never committed, it stays on the machine that ran the ceremony, and all worktrees share it. `git add` and `git push` stay plain commands, so your permission rules for them still apply; the new `.aai/scripts/pr-step.mjs` only notes the time before and after them, and a project with an allowlist needs to allow it. Tests started through the AAI test runners or `node --test` add nothing to the record. If a time cannot be written, a NOTE says so and the pull request goes on. Pull requests opened before the update have no times.

## [v2026.12.26] — fix: a check that hangs no longer lets a merge through the hook gate

- The merge gate for Claude Code started `gh`, `git` and its own checks with
  no time limit. Claude Code stops a hook after 600 seconds and then runs the
  command, so a `gh` that hung long enough let a merge pass unchecked. All
  checks of one merge command together now have 45 seconds. When one does not
  finish, the merge is denied with a message that names the check and says to
  try again. A normal check takes less than 2 seconds.
- A check that ran out of time is ended with the programs it started. On
  Windows only the check itself is ended; programs it started may run on until
  they end by themselves.
- Nothing changes when `gh` is missing or answers with an error, nor for the
  commit, STATE and stop hooks. Hook settings are not changed.

## [v2026.12.26] — fix(tests): tests that failed only on a busy machine judge the code again

Internal, nothing changes for users. Nine tests in seven suites failed when the
machine was slow or a day turned between two calls, and twice turned main red.
They now compare with a reference measured at the same moment, wait for a
condition, or read a fixed clock. Each still fails when the code it guards is
broken (`docs/issues/ISSUE-0175-load-flaky-tests.md`).

## [v2026.12.26] — fix: a Codex ship from AAI Live opens its pull request

A Codex ship started in AAI Live could change files but not commit, push or open a pull request. It now runs in its own clone beside the repository, `<repo>-codex-<ref>`, with network access. It cannot write the main repository or other worktrees. It can read your files, use the whole internet and use your signed-in GitHub account, merging included. Live runs no git and no project scripts in the clone after the agent starts, checks the pull request with GitHub before it counts it, and never deletes a clone. Do not run git inside a clone; the product page gives a safe command for taking over its branch. Claude Code ships and all intake turns are unchanged. The sandbox was verified only on macOS.

## [v2026.12.24] — fix: the pull request ceremony no longer deletes committed ledger lines past 1 MiB

- `.aai/scripts/reconcile-telemetry.mjs` (step 2b of `/aai-pr`) read a sibling worktree's committed ledger through a 1 MiB limit. Past that size it took every line for uncommitted: it copied the ride's lines into the current branch and deleted them, committed ones included, from the sibling's working tree. It now moves only lines after the committed bytes and never writes those bytes.
- A ledger it cannot read, one whose committed content changed, and one in the middle of a merge or commit are named as `REFUSED <worktree>` and left as they are. The other worktrees are processed and the run exits 3.
- Four more readers mistook a large or unreadable committed file for a missing one: the EVENTS shrink warning of `metrics-flush.mjs`, `ride-status.mjs probe --branch`, the delta re-check decision and the intake documentation guard. The first now prints `NOT CHECKED`; the others stop or fall back to the full check.
- To look for past loss in a project whose `docs/ai/EVENTS.jsonl` or `docs/ai/METRICS.jsonl` is over 1 MiB, run `git diff HEAD --numstat -- docs/ai/EVENTS.jsonl docs/ai/METRICS.jsonl` in every worktree, before committing there. Deleted lines are the damage and are still in git. For loss already committed, `git log --numstat -- docs/ai/EVENTS.jsonl docs/ai/METRICS.jsonl` shows the commits that deleted lines.

## [v2026.12.24] — fix: /aai-tests-audit reports tests that check nothing and says how many it could not judge

- A shell test function whose every line only logs, echoes or does nothing is now reported as never-failing, without a mutation record. The rule names only the plain forms in its test fixtures and stays silent in doubt; `docs/product/tests-audit.md` names the limits.
- The digest says next to the never-failing count how many shell test functions have no conclusive mutation record, so a zero is not read as proof. A NOTE names the tests that the report read but the new rule could not judge.
- Tests only: seven retired tests that printed a pass line and checked nothing are removed. A comment in their suites names the spec that retired each one.

## [v2026.12.24] — fix: a worktree decision counts only for the ride it was recorded for

- `state.mjs set-worktree --user-decision` now records the ride in `worktree.ref_id` (from the new `--ref`, else the ride in focus) and refuses a decision it cannot tie to a ride. The dispatcher no longer lets one ride's decision skip the worktree question of the next ride, protected (L3) rides included; its reasons name the ride the old decision belongs to.
- After the update, a ride in progress whose recorded worktree decision names no ride is asked the worktree question once more where that question applies (a recommended or required worktree, or an L3 ride). No state file is rewritten.
- `ride-status.mjs` reports the real binding (`ref_binding=focus`, `other` or `none`), the overview shows only the current ride's decision, and an AAI Live ship run no longer stays in a checkout whose worktree decision names another ride.

## [v2026.12.24] — fix: merge cleanup, the hooks merge and the review-sweep check report a file they could not prove safe

- `/aai-merge` cleanup keeps a ride worktree, as `worktree_dirty` with the file named, when a file marked `skip-worktree` or `assume-unchanged` differs from the index. `git status` hides such an edit, so the worktree was removed with it. Files a sparse checkout leaves out do not block.
- An AAI update no longer deletes a hook matcher group that carries a key AAI did not ship (or whose value you changed). The hook stays where it is and is reported as left as-is.
- The review-sweep check no longer reads a ledger blob missing from the object store as an absent file, so a rewritten ledger does not pass as an append. A partial clone still works while its remote can be reached.

## [v2026.12.24] — fix: /aai-tests-audit no longer reports different tests as duplicates

- Two test functions with the same text are now reported as duplicates only when they also test the same thing. A `TEST-<n>` id passed to a command counts as a difference (before, every id was ignored), and so does a suite variable that holds another value, such as another prompt file. The rule reads shell as text and promises only the spellings in its test fixtures; `docs/product/tests-audit.md` names the limits.
- First batch from the report, tests only: five identical repository-wide strict docs audits are one test, and two copies of a helper with a test each are one shared library with one test. What the removed tests covered and caught is recorded in the spec. A change of only that library now runs both suites that use it in CI.

## [v2026.12.24] — feat: /aai-tests-audit reports redundant tests and archives them only with proof

- New manual skill `/aai-tests-audit` (`.aai/scripts/tests-audit.mjs`) reports orphan, duplicate, stale, never-failing and always-skipping tests with their evidence. It reads the test-canon Phase 1 matrix, the spec Test Plans, the mutation records and the recorded suite runs, and writes only its report under `docs/ai/reports/`.
- Each finding says whether removing it is proven safe: every criterion and every caught mutation must stay covered by a remaining test, otherwise the test is suspect and kept; a test no criterion describes is never touched.
- The remediation mode works on batches the operator approves: `--propose`, `--approve --by`, `--apply` (moves files with `git mv` into `tests/_archive/` with a reason and back-link, removes only the suite-map, weight and pin rows the move needs) and `--verify` (full sweep and mutation gate, recorded in `docs/ai/tests-audit/ledger.jsonl`; a red result stops further batches). Nothing is deleted.

## [v2026.12.22] — fix: Resume an interrupted pull request safely

- AAI verifies the repository and both branch names before reusing a pull request.
  Resumption can fill in a missing PR number, and an uncertain create stops until
  a matching PR can be verified.

## [v2026.12.22] — fix: Show actionable documentation lifecycle reviews

- The documentation index and audit surface deferred review dates and RFCs that need roadmap reconciliation. Audit totals distinguish open work items from current product documents.

## [v2026.12.20] — feat: stalls of rides outside AAI Live, and CI records after an AAI Live merge

A ride run outside AAI Live now records its stall. The new `ride-stall.mjs record --root
<checkout>` appends `ride_stalled` when the ride's own STATE has a focus, no parked question, a
next step the factory owns and no recorded pull request; `.aai/SUBAGENT_PROTOCOL.md` has a
coordinator run it when a ride reports that it finished with no PR URL, no HITL block and no
refusal. The ride's next `state.mjs` write appends `ride_stall_ended` (`resumed`; `closed` on
`clear-focus` or a switch to another ref). The one flow event writer now refuses a second open
stall of a ref and an end with no open stall, for the AAI Live writers too. A merge confirmed
in the AAI Live panel starts `ci-metrics.mjs record` without waiting for it; a recorder that
fails prints one `aai-live: WARNING` line and never changes the merge result.
Product doc: `docs/product/flow-metrics-chat-stalls-live-merge.md`.

## [v2026.12.20] — feat: flow metrics for owner waits, stalled rides and CI time per PR

The metrics now record three waits that lived only in chat history. `state.mjs set-human-input`
appends `hitl_raised` and `hitl_answered` events when a question for the owner is parked and
cleared, and an answer given in the AAI Live panel appends its own `hitl_answered`; an AAI Live
ship run that ends without a pull request and without a question appends `ride_stalled`, and
resuming or cancelling it appends `ride_stall_ended`. Each new ride record in `METRICS.jsonl`
ends with `flow: { hitl_wait_seconds, hitl_questions, stalled_seconds, stalls }`. The new
`ci-metrics.mjs record --pr <n> --ref <ref>`, run by `/aai-merge` after the cleanup, reads a
merged PR's checks through `gh` and appends a `pr_ci` record with its CI wall time, rerun count
and rerun job names. The factory report gains a Flow section with the most-rerun jobs over
`--ci-window-days <n>` (default 30). A boundary that was never recorded is `unknown`, never a
guessed number. How CI jobs are selected did not change.
Product doc: `docs/product/flow-metrics-waits-stalls-ci.md`.

## [v2026.12.19] — fix: intake numbering no longer slows down with the branch count

Numbering a draft (on its own or inside `intake-doc-submit.mjs`) read the `docs/` folders of
every `origin/*` branch with a separate `git ls-tree` per branch and folder: about 2,500 Git
processes in a repository with 493 branches, which takes minutes on Windows. It now reads them
through a few `git cat-file` batches (measured on a 493-branch fixture: 2,491 Git calls and
36.7 s before, 20 calls and 0.6 s after, same number). Its fetches skip tags and submodules, a
failed or timed-out fetch prints a `WARNING` instead of passing silently, and
`intake-doc-submit.mjs` no longer regenerates the index, overview and user-guide pages twice
(new allocator flag `--no-page-regen`). The numbers chosen are unchanged.
Also in this change: the test wrapper `aai-run-tests.sh` no longer prints a bash 3.2
`run_pending_traps` warning when a wrapped command exits at once (it signals its watchdog only
after the watchdog has its own TERM trap).
Product doc: `docs/product/intake-numbering-slow-many-branches.md`.

## [v2026.12.19] — feat: /aai-update prunes stale origin branch copies and lists gone local branches

After a host deletes merged branches, every clone keeps its copies under `refs/remotes/origin/*`
until it fetches with `--prune`. A real `/aai-update` run now does that fetch in your project,
limited to `refs/remotes/origin/*`, and prints `## Remote branch cleanup` with the number of
stale refs it removed and the local branches whose upstream is gone, each with its
`git branch -d <name>` command. It deletes no local branch and never changes tags, `refs/aai/*`,
the remote or your git config (`fetch.prune` is not set). `--dry-run` prunes nothing. No
`origin`, no network or a failing fetch prints one `REMOTE-PRUNE SKIP <reason>` line and leaves
the update result unchanged.

## [v2026.12.18] — fix: the docs index warns about a doc without a status key

A scanned doc whose frontmatter has no `status` key used to be listed under Drafts with no
word about it, so release notes or other non-lifecycle files looked like open work. The index
generator now prints a warning naming the file and the allowed status values (with and without
`--strict`) and lists the file in `docs/INDEX.violations.md` under `Missing frontmatter status
(indexed as draft)`. Placement, the default status and exit codes are unchanged; `--strict` does
not fail on it. Fix it by adding a `status:` line.

## [v2026.12.17] — fix: a retry after a landed intake push reports the intake already on main

When the caller of `intake-doc-submit.mjs` lost the result of a push that landed (for
example aai-live stopped), a retry stopped with exit 3 and `--recover` knew only PRs. Now
a retry, or a `--recover` with no PR receipt, finds the intake already on `main` (same id
and the saved draft's content), prints `INTAKE PUSHED main <main> <path>` and pushes
nothing. A PR flow keeps `--recover`'s `INTAKE PR <url>`. aai-live shows such a recovered
submission as pushed instead of keeping the first run's error.

## [v2026.12.17] — feat: bootstrap writes what it can and recommends /aai-tech

A conflict no longer stops the whole bootstrap. When a planned file exists without the AAI marker
(for example a hand-written `aai-test-unit` skill), bootstrap writes every other file, leaves that
one untouched and lists it under `Not written (unmarked files kept)` with the two choices: keep it,
or rerun with `--force` to replace exactly those files. The run still exits 1 so an agent notices,
and `--dry-run` reports the same split. The Codex and Gemini skill indexes
(`.codex/skills.local/README.md`, `.gemini/skills.local/README.md`) are regenerated without `--force`
when their content is exactly the older agent-written `<Agent> local skills index` layout; an
edited index of that layout stays a conflict, while an index with the AAI heading or marker is
rewritten as before (hand edits in it are replaced). A new `/aai-tech`
skill (Claude, Codex, Gemini and `.agents`) runs `.aai/TECH_EXTRACT.prompt.md`; when
`docs/TECHNOLOGY.md` is still the template seed the bootstrap summary recommends it, and
`/aai-bootstrap` ends with a menu: run `/aai-tech` now (recommended) or later.

## [v2026.12.17] — feat: intake is pushed straight to main, with a non-blocking PR fallback

`/aai-intake` now pushes the intake-only commit (the numbered intake plus its generated
index and overview pages) straight to `main` with a plain push (`intake.merge: push`, the
new default): seconds, no pull request. If someone pushed meanwhile it numbers the intake
again and retries once. Where `main` refuses the push (branch protection, rulesets,
permission) it opens the documentation PR as before, and when the host refuses auto-merge
a background process waits for the checks and merges, so the agent no longer waits up to
`merge_wait_minutes`. It never forces a push and never reads the protection API. The
AAI:REF-GUARD hook lets a local `main` fast-forward onto one intake-only commit without
`AAI_GIT_WRITE=1` where `.aai/` is tracked and unchanged (not where it is gitignored); every
other `main` update is still refused. `intake.merge: auto` keeps
the previous PR-first behaviour. In a project with an unprotected `main` the intake reaches
`main` without CI, so run `docs-audit` and the doc-numbering guards on `main`. See
`docs/product/intake-documentation-pr.md`.

## [v2026.12.16] — fix: the product-doc check ignores a deleted doc and finds a doc committed earlier on the branch

The product-doc decision shared by `product-doc-check.mjs` and `close-work-item.mjs` no longer
counts a product doc that the scope deletes (a staged `git rm --cached`, or a delivery commit that
deleted it) while a copy is still on disk: the scope is refused as for a missing doc unless a skip
reason is recorded. When the STATE review scope is a list of paths, the branch's own commits since
its fork point from the main ref are now part of the scope, so a product doc committed earlier on
the branch counts. Unstaged and untracked files still never count.

## [v2026.12.16] — fix: /aai-doctor reports a missing or unauthenticated GitHub CLI, and the intake refusal names it

`/aai-doctor` has a new category, CAT-23 Host CLI. In a GitHub project (the platform comes from
`lib/platform-adapter.mjs`), a missing `gh` or a failing `gh auth status` is a WARN, so the doctor
reports DEGRADED. The WARN names the fix (install the GitHub CLI, then `gh auth login`) and the
features that need `gh`: intake submission and merge, `/aai-pr`, `/aai-issues`, `/aai-release` and
`/aai-merge`. Azure DevOps projects get the same check for `az` through the adapter's existing
probe. A probe that does not finish within 5 seconds, or a layer without the adapter, gives a SKIP
line, never a crash. Other hosts are not reported. `intake-doc-submit` now refuses (exit 3) with the
same cause and remedy instead of `host authentication cli_missing`.

## [v2026.12.16] — feat: configurable product-doc translations kept in step with the original

- New optional `product_docs` keys in `docs/ai/project-config.yaml`:
  `canonical_lang`, `translations`, `sibling_pattern`, `translations_gate`.
  With `translations` unset nothing changes.
- With translations on, the product-doc step (SKILL_PR step 3c) writes every
  language's copy in the same change with `translation_of`, `lang` and
  `source_sha256` frontmatter; `product-doc-check.mjs` and `close-work-item.mjs`
  refuse a change whose touched product doc has a missing, stale or invalid
  translation (warn only under `translations_gate: report-only`, the mode for
  projects turning it on over existing docs).
- `source_sha256` is the SHA-256 of the original's body below its frontmatter
  (not the whole file), so the close's `delivered_by`/`updated` stamp never
  makes a translation stale; `product-doc-check.mjs --source-hash <path>`
  prints it. The check reads the git index (the config too); the coverage
  report reads the working tree. A malformed config that names translations
  refuses a product-doc change instead of switching the check off, and
  `sibling_pattern` needs `.` or `_` on both sides of each placeholder.
- Translation files are skipped by the docs index, the docs audit scan, the
  USER_GUIDE rollup and the coverage rows; `docs-audit --product-coverage` and
  the overview gain per-language coverage.

## [v2026.12.16] — feat: product-doc decision on every path

Intake and Planning now record whether a scope is user-visible and, in the spec frontmatter, either
`product_doc: <path>` or `product_doc: skip — <reason>` (templates seed `undecided`). A new pre-PR
check, `product-doc-check.mjs`, refuses (exit 3) a user-visible scope whose own file list (staged
index, STATE review scope, delivery commits) has no product-doc change and no skip reason, naming the
capability and `.aai/templates/PRODUCT_TEMPLATE.md`. SKILL_PR step 3c owns the step for `/aai-ship`,
`/aai-loop` plus `/aai-pr`; `close-work-item.mjs` repeats the same verdict and refuses with exit 3
before writing anything. Behaviour change: this refusal was a warning before, and applies to new work
items carrying the decision fields or a hand-set `user_visible: true`; older docs stay ungated. Close
events gain `product_doc_path` / `product_doc_skip_reason`; `docs-audit.mjs --product-coverage` and
the overview's new "Product doc coverage" section list documented, skipped and missing capabilities.
An opt-in `product_docs.user_visible_paths` glob list in `docs/ai/project-config.yaml` flags
user-visible paths changed by a scope not marked user-visible. See
`docs/product/product-docs-enforced.md`.

## [v2026.12.16] — feat: show how long open work has been open

`/aai-overview` cards now show when each item was created and how many days it has been open, or when
it was realized and how many days that took. The dates come from git history only: the first commit
that added the document (a rename keeps the date), the first commit whose frontmatter reads
`status: done`, and the merge of a pull request the document lists for this repository. "Open for"
counts to the HEAD commit date (UTC), never today's date. The local `docs/INDEX.audit.md` gains a
`Work age` section; the committed `docs/INDEX.md` is unchanged. Every new intake records one
`doc_lifecycle` none-to-draft event, and the intake guard accepts that one line as the only
`docs/ai/EVENTS.jsonl` change. Each new `docs/ai/METRICS.jsonl` record carries `lead_time` (waiting,
work, merge wait). Work and merge wait read `unknown` until pull-request times are recorded. See
`docs/product/open-work-age.md`.

## [v2026.12.16] — fix: an intake with a recorded decision is no longer listed as stranded

`intake-stranded.mjs`, the full `/aai-docs-audit` report and the aai-live "waits on you" panel no
longer list an intake that `docs/ai/decisions.jsonl` already decided: a `type: "decision"` record
whose `source_path` and `source_branch` match the intake's path and branch (for a pull request, its
head branch). `--json` lists those intakes under `acknowledged` with their verdict. A malformed
decisions line is skipped. See `docs/product/intake-documentation-pr.md`.

## [v2026.12.13] — fix: the dashboard's intake submit waits as long as the intake merge may, and says why a PR did not merge

**Submit to project** on the aai-live dashboard now lets a submission run for the project's
`intake.merge_wait_minutes` (30 by default) plus 10 minutes, instead of stopping it after 10 minutes
while it still waited for the PR's checks. When the PR stays open, the card shows why: auto-merge
was not enabled, the merge did not complete (for example `checks failed: ...`), or, after a recovered
submission, the intake's pending reason. "Nothing waits on you." no longer shows above intake items
that do wait. `.aai/AGENTS.md` and `docs/product/consumer-config.md` describe the intake merge setting
as it is. See `docs/product/live-agent-dashboard-served-locally.md`.

## [v2026.12.13] — fix: an intake PR that carries a regenerated user guide merges by itself again

The intake PR body now carries the same `no-notes:` line as the intake commit.
The CI release-notes gate reads the PR body, so an intake PR that also carried
a regenerated `docs/USER_GUIDE.md` failed the gate, and the intake helper's
self-merge stopped with exit 4. The user guide on main is regenerated too: it
had fallen behind its generator, so every intake dragged a guide change along.

## [v2026.12.13] — fix: the release dry-run works when a pull request's base is behind main

The release dry-run copies the checkout into a disposable clone and names
main's commit there. In CI main exists only as `origin/main`, which the clone
did not copy, so when main had moved since the pull request was opened the
job failed with "nonexistent object". The clone now fetches that commit from
the checkout first. It still never pushes and never reaches the network.

## [v2026.12.13] — feat: the dashboard shows intakes that wait on you

The **Waits on you** section of `/aai-live` now lists intake pull requests waiting to merge (open
`codex/intake/*` PRs), stranded intakes (as `intake-stranded.mjs --prs` reports them) and intakes whose scope
still reads `Confirmed by: pending`, each linked to its PR or document. Display only. The PRs are read with
`gh pr list` in the background at most once per live-status interval; without `gh` or on a failure the section
says why. CI: the `skills-selected-sharded` job timeout is 33 minutes (was 32). See
`docs/product/live-agent-dashboard-served-locally.md`.

## [v2026.12.13] — fix: Codex Stop continuation works when the project path has a symlink

`ride-status stop` now compares the Codex event `cwd` with the hook's root as
real paths. Before, a project reached through a symlink (macOS `/var` and
`/tmp`, a symlinked `~/Projects`) always yielded `cwd_mismatch`, and the
authorized ship ride stopped silently. A different or missing directory still
yields. This was also why TEST-5108 failed on macOS while CI passed.

## [v2026.12.13] — feat: intake PR merges itself after its checks when auto-merge is off

Most projects that use AAI do not have GitHub's "Allow auto-merge" setting on.
There every `/aai-intake` stopped with exit 4 and its documentation PR waited for
a human. Now no repository setting is needed.

- When GitHub refuses auto-merge, `intake-doc-submit.mjs` waits for the PR's
  checks itself. When they all pass, it merges the PR with
  `gh pr merge --squash --match-head-commit <submitted commit>`. It never uses
  `--admin`, and it merges only a PR that GitHub reports as mergeable (never a
  `BLOCKED` one), so branch protection still decides. Only the intake-only PR
  that passed the existing file-list check is merged this way.
- `INTAKE MERGED` means GitHub reports the PR as merged. On a repository with a
  merge queue, a PR that is only queued and still open at the wait cap ends with
  exit 4, and its pending marker is kept.
- A failed check, a required review, a refused merge, a PR that stays blocked
  or cannot merge, or checks that do not finish in time still end with exit 4,
  the reason and the pending marker. The marker is written before the wait, so
  a run stopped while waiting still shows the intake as pending.
- New `intake:` section in `docs/ai/project-config.yaml`: `merge: auto` (the
  default: auto-merge, else wait and merge), `merge: wait` (open the PR only and
  leave it to a human) or `merge: local` (same as `/aai-intake --local`), and
  `merge_wait_minutes` (default 30). An invalid value refuses the submission.
- `/aai-intake` can take longer while it waits for the checks.

## [v2026.12.13] — feat: every intake ends with a scope you confirm, and delivery is held to it

Every intake now ends by showing what it will do, what it won't do and what will behave differently, and
waits for you to confirm that scope before the intake is final or any ride starts. The scope is copied into the
spec, and Validation and Code Review block the pull request on anything delivered beyond it without being
announced; in both, tests, evidence and generated files count toward the item they support. A ride
that needs an extra stops and asks you. Older intakes and specs are unchanged. CI: the
`skills-selected-sharded` job timeout is 32 minutes (was 31). See `docs/product/intake-confirmed-scope.md`.

## [v2026.12.13] — feat: every intake lands on main at once

Intakes written on a side branch or in a worktree used to stay on that branch.
They never reached `main` or `docs/INDEX.md`, so nobody found them. `/aai-intake`
now submits every intake by default, and planning and implementation happen
afterwards in their own branch or worktree.

- After the usual checks, `/aai-intake` runs `intake-doc-submit.mjs`. It opens a
  pull request that holds only the numbered intake and the regenerated index and
  overview pages, then enables GitHub auto-merge
  (`gh pr merge --auto --squash --match-head-commit <head>`). The PR merges by
  itself once `main`'s required checks pass. Branch protection is never bypassed.
- This intake-only PR is the one sanctioned exception to "merging is an operator
  action" (`.aai/AGENTS.md`). The helper reads the PR's file list from the host
  and refuses auto-merge when it holds any other path.
- Honest degradation. Exit 0 means the PR is open and auto-merge is enabled.
  Exit 4 means the PR is open but auto-merge is not enabled: the repository does
  not allow auto-merge, the host refused, the PR holds other paths, or the
  project is on Azure Repos.
  Exit 3 means no PR was opened (no remote, `gh`, authentication or network).
  Exits 3 and 4 print the reason and leave a pending marker in
  `.git/aai/intake-pending/`.
- Opt-out: `/aai-intake --local` keeps the intake offline. It saves and indexes
  the intake locally and leaves the pending marker.
- New read-only detector: `node .aai/scripts/intake-stranded.mjs [--prs] [--json]`
  lists intakes that exist on a remote branch, in an open or closed-unmerged
  pull request, or only as a pending marker, but not on `main`. The full
  `/aai-docs-audit` report shows the same list (branches and markers) under
  `### Stranded intakes (not on main)`. The list is report-only and never
  changes the verdict.
- The retained local DRAFT copy of a submitted intake is never committed on a
  work branch. A ride that started before the merge rebases onto `main` and
  deletes the copy.

Migration: enable "Allow auto-merge" in the GitHub repository settings, or
intake PRs stop at exit 4 and wait for a human merge. Offline and host-less
projects use `/aai-intake --local`.

## [v2026.12.13] — feat: project hard rules rendered into every agent shim and kept across syncs

After a context compaction some harnesses re-inject only the root shim
(`AGENTS.md` and friends), so the canonical guide and `LEARNED.md` drop out of
context and later ad-hoc requests bypass the workflow. A project can now keep
its few non-negotiable rules in one project-owned file,
`docs/ai/project-overrides/hard-rules.md` (at most 3072 bytes).

- `aai-sync` (install and `/aai-update`) renders the file into a marked region
  between `<!-- AAI-HARD-RULES:START ... -->` and `<!-- AAI-HARD-RULES:END -->`
  right after the title of `AGENTS.md`, `CLAUDE.md`, `CODEX.md`, `GEMINI.md`,
  `.github/copilot-instructions.md` and `.cursor/rules/aai.mdc`, under three
  generic lines: re-read `.aai/AGENTS.md` and `LEARNED.md` after a compaction or
  a new ad-hoc request, route every repository change through the AAI path, and
  carry the block into sub-agent briefs.
- The region is rebuilt on every sync and is not reported as a local change;
  the Copilot project-overrides region keeps working beside it.
- A file over 3072 bytes, a file that is not a regular UTF-8 text file, or one
  that holds a NUL byte or a marker line stops the sync before it writes
  anything, with one ERROR line.
  An empty file renders nothing and prints a NOTE.
- Without the file the shims stay exactly as shipped. A region left from an
  earlier sync is removed with a NOTE.
- `.aai/AGENTS.md` states the re-read and AAI-path rules for every project, and
  `.aai/SUBAGENT_PROTOCOL.md` tells dispatchers to put the hard rules at the top
  of every sub-agent brief.

Migration: a project that pasted rules into its shims by hand moves them into
`docs/ai/project-overrides/hard-rules.md` (without its own copy of the three
generic lines) and runs `/aai-update`. In `AGENTS.md`, `CLAUDE.md`, `CODEX.md`
and `GEMINI.md` the next sync replaces the hand-pasted blocks and records them
once as local changes in the sync advisory. In the Copilot shim, hand-pasted
text is a Copilot project override, which the sync keeps: delete it from
`docs/ai/project-overrides/copilot-instructions.project.md` and from the
`AAI-PROJECT-OVERRIDES` region of the shim, or the rules appear twice.

## [v2026.12.12] — fix: the test cleaner never kills a running container the run did not provably start

With `AAI_TEST_DOCKER=1` the test wrapper's cleanup used `docker rm -f` on
every container labelled with the run id. Containers inherit their image's
labels, so a container started by hand from an image the test run built was
killed and removed while it ran.

- A stopped container of the run is removed with plain `docker rm <id>`; the
  daemon refuses one that started running meanwhile (reported as FAILED).
- A running container is removed only when its image does not carry the run
  label, which proves the label was set when the container was created.
  Otherwise, or when its state or image cannot be read, it is skipped and
  reported with the reason, never stopped.
- The ride sweep's running-container guard and its plain `rm` are now
  mutation-tested (no behaviour change there).

## [v2026.12.12] — feat: a ride removes only the Docker objects and temp folders labelled with its ref, when it is merged or abandoned

Tests label what they create with `aai.ride=$AAI_RIDE_REF` (the wrapper now
exports it), and the end of a ride sweeps exactly those objects.

- New `node .aai/scripts/ride-sweep.mjs --ref <ref>` (dry run by default,
  `--apply` removes, `--json`): containers, volumes, networks and images
  labelled for the ride, plus temp folders whose marker names it; one object
  at a time, re-inspected by id, at most 50, never a prune or bulk verb.
- Safety: an empty or malformed ref refuses before any Docker call (exit 2);
  a test context without the AAI stub refuses (exit 3); over the cap refuses
  (exit 4). A running container is never removed, and containers are removed
  without `-f`.
- A listing the daemon does not answer is named in a NOTE and in the JSON
  (`list_failed`), and `/aai-merge` reports the step as retained, never as a
  clean sweep.
- `/aai-merge` runs it as the step `ride-sweep`; `/aai-worktree cleanup` runs
  it as sub-step 3b. See `docs/product/ride-cleanup-labelled-resources.md`.

## [v2026.12.12] — fix: the generated pages name the project from `project_name`, a hosted remote or the committed page, not from the checkout folder

The overview and the factory report now share one resolver
(`.aai/scripts/lib/project-identity.mjs`) and name the project in this order:
`project_name:` in `docs/ai/project-config.yaml`, the first hosted git remote,
the `project` already committed in the page's data file, then the checkout
folder.

- New optional key `project_name:` in `docs/ai/project-config.yaml` (see
  `docs/product/consumer-config.md`); a project whose folder name differs from
  its repository name sets it once.
- Behaviour change: a local-path `origin` no longer names the project (it used
  to publish the path's last segment); another hosted remote is used instead,
  else the committed name is kept. A folder-derived name now prints a
  `NOTE project name` line on stderr.
- Hosted remotes keep their forms: the overview publishes `repo`, the factory
  report `owner/repo`; a configured name is published identically by both.

## [v2026.12.12] — feat: ride start lists STATE work items untouched for N days, with a one-step close or park

Work items in `docs/ai/STATE.yaml` could stay `in_progress` for months, and a
later `/aai-pr` ride had to reset its scope by hand so it would not package an
old item (GitHub issue #676; CHANGE-0300).

- `node .aai/scripts/check-state.mjs --stale` lists every open work item with
  no `docs/ai/EVENTS.jsonl` or `docs/ai/METRICS.jsonl` activity for 14 days
  (or none at all) as `WARN [INV-15]`, with a recommended action and the
  command for it. It never writes.
- `check-state.mjs --repair --close-stale <ref>` closes one item and
  `--park-stale <ref>` parks it (`blocked`); each writes one `work_item_stale`
  EVENTS line. A parked item is skipped by the orchestration tick (new rule
  `4p`), the next-intake choice and the `/aai-pr` scope check until resumed.
- The orchestration tick (`--human`) prints the list on the ride's first tick,
  and `/aai-pr` relays it as a close, park or keep menu; neither stops.
- Set `stale_work_item_days: <n>` in `docs/ai/project-config.yaml` to change
  the threshold. Nothing else to do in your project.

## [v2026.12.12] — feat: aai-feedback-upsert --propose: the agent drafts the issue description, the owner approves it

Filing a friction issue no longer needs the owner to type the one-line
description by hand. For a record marked `blocked_no_description`, the agent
drafts the line and runs `node .aai/scripts/aai-feedback-upsert.mjs --propose
<fingerprint> --description <file>`. The engine certifies the line with the
same fail-closed redactor (unchanged, ASCII allow-list kept), stores it next to
the draft as `<draft>.description.txt`, and prints it verbatim with the exact
approve command. It makes no GitHub call. The owner approves by running
`--publish <fingerprint> --confirm --description <file>`, edits the file first,
or deletes it to reject the line.

- A refused line prints only its redactor reason class; the record stays
  `blocked_no_description` and nothing is written.
- A plain prepare run shows a stored proposal as `awaiting_approval` with the
  same approval block; an owner edit the redactor refuses is shown with its
  reason class.
- The upsert ledger's `issue_created` line gains `description_provenance`:
  `agent-drafted-owner-approved` for an unchanged agent line, `owner-written`
  otherwise. Proposals do not count against the 7-day budget.
- `.aai/SKILL_FEEDBACK_UPSERT.prompt.md` no longer forbids an agent from writing
  the line; only the human approves it, through `--confirm`.

## [v2026.12.12] — feat: an autonomy setting under which routine stops take the recommended option and log it

`docs/ai/project-config.yaml` takes two new keys. `autonomy: high` lets three
routine stops take the option they already mark as recommended instead of
waiting for the owner: the review round cap (the ride is split), the worktree
decision of a ceremony level 3 ride (unless the recommendation is
`required`), and the optional closing questions of an intake. `round_budget:`
(1 to 10, default 2) sets the base of the review round cap; `round_extension`
events still add to it. The merge, the release, the level 3 checkpoint before
merge and the level 3 review waiver stay with the owner at every setting.

- New `.aai/scripts/autonomy.mjs` (`status`, `decide`, `list`): the one writer
  of auto-picked decisions. Each pick appends one `autonomy_decision` line to
  `docs/ai/decisions.jsonl` and prints one `AUTO-PICKED` line; a stop outside
  the closed set exits 2.
- Dispatch at the round cap under `autonomy: high` adds the reason
  `autonomy_high_split` and returns the `autonomy.mjs decide` command instead
  of `set-human-input`; a second arrival at the same cap stops for the owner.
- `ride-status.mjs` prints an `auto-picked:` line when the ride has picks.
- An invalid value falls back to the defaults with one NOTE naming the key.

## [v2026.12.12] — feat: a lean pull-request path for one existing, tested commit, and a stated lane for every ride

`/aai-pr` on a checkout with no STATE now asks `lane-gate.mjs --existing-commit`
whether the change is one commit ahead of the base, clean, small, free of
protected paths and backed by a passing test-framework run for exactly its
tree. If so the ride records ceremony level 1 with a generated
`Ceremony justification:` line and takes the level-1 path (validation still
re-runs the tests on the PR head, one review still runs); otherwise nothing
changes.

- Test-framework run records in `docs/ai/tests/test-runs.jsonl` gain a `tree`
  field (`null` when the run started on a dirty checkout).
- The lane gate prints `ceremony_source=<declared|existing-commit|fail-closed-default> level=<n>`,
  and `--record --ref <slug>` appends one `lane_decision` line to
  `docs/ai/EVENTS.jsonl`; the PR body `## Lane` section names lane, level and
  source.
- Nothing to do in your project. Without the AAI test framework and a suite
  map the qualification answers `DOES-NOT-QUALIFY`, so rides keep level 2.

## [v2026.12.12] — fix: a pull request no longer stops for audit findings already on the base branch

`/aai-pr`'s nothing-left-behind gate ran the docs audit over the whole
repository and stopped the push for every finding, including ones that were
already on the base branch in documents the pull request never touched
(GitHub issue #670; ISSUE-0152, SPEC-0368).

- The gate's `audit_findings` now counts only findings in documents the ride
  changed against its base: committed on the branch since the merge base,
  modified, or untracked. A renamed document counts under its new path.
- Every other finding is listed under `audit_findings_outside_diff
  (non-blocking)` and never changes the exit code. `--json` adds
  `audit_findings_outside_diff`, its items, `audit_base_ref` and
  `audit_scope_note`; `audit_findings` keeps its meaning.
- The base is `worktree.base_ref` from STATE (default `main`), tried as
  `origin/<base>` then `<base>`; `--base-ref <ref>` overrides it. With no
  resolvable base, no merge base, or HEAD on the base branch itself, every
  finding blocks as before and one NOTE line names the reason.
- `docs-audit.mjs --changed-from <ref>` does the split. Without the flag its
  output is unchanged. CI's repository-wide audit is unchanged.
- Nothing to do in your project: run `/aai-update`.

## [v2026.12.12] — fix: PR descriptions are fitted to the host limit (Azure 4000 characters) and moved sections go to one PR thread

A PR description that Azure Repos would reject (over 4000 characters) is no
longer sent as is and shortened by hand. Every PR create and description edit
through the platform adapter is fitted to the host limit first (Azure 4000,
GitHub 65536 characters): the Summary, Review status, Lane, Links and the
attribution footer stay, and the Test evidence, Spec-AC / TEST evidence and
Scope sections move, whole and in that order, to one PR thread (Azure) or
comment (GitHub) that the description names. A body that cannot fit is
refused before any host call. `/aai-pr` on Azure now creates and edits the PR
with `node .aai/scripts/platform.mjs pr-create` and `pr-edit`
(GitHub issue #674).

## [v2026.12.11] — docs: Cursor is now Grok Build

Cursor's desktop app was renamed Grok Build on 2026-11-30, and the old
`cursor.com/docs` pages redirect to `docs.grok.com`.

- The ROUTING_REFRESH routine and the `.aai/system/PRICING.yaml` comments now
  cite `https://docs.grok.com/build/agents-window/models-and-pricing` and
  `https://docs.grok.com/developers/models`.
- The Cursor rule (`.cursor/rules/aai.mdc`), the product docs and the pricing
  notes say "Grok Build (formerly Cursor)".
- Nothing to do in your project: the harness value `cursor`, the
  `routing_override@cursor` section and the `.cursor/` paths stay the same,
  because the Grok Build Agents Window still sets `CURSOR_AGENT`. The `grok`
  Terminal UI documents only `GROK_*` variables, so it most likely reports
  the harness as `unknown`; a live check is pending.

## [v2026.12.11] — chore: owner rebinds of the Gemini mechanical and Codex premium models (2026-12)

Two routing changes in `.aai/system/MODEL_ROUTING.yaml`, both decided by the
owner on 2026-12-10. No list price changed.

- Gemini mechanical tier and Metrics Flush move from `gemini-3.8-flash` to
  `gemini-3.5-flash-lite` ($0.30/$2.50). `gemini-3.8-flash` rises to
  $1.50/$7.50 on 2027-01-01. The standard tier stays `gemini-3.8-flash`.
- Codex premium tier, Planning and Code Review move from `gpt-6-sol` to
  `gpt-6.2-sol` (same $2/$10), because `gpt-6-sol` is now older than the
  standard-tier model. The validator alternate stays `gpt-6-sol`, so a
  Codex validator still runs on a different model from the standard tier.

## [v2026.12.11] — chore: refresh model routing and pricing tables (2026-12)

Every row of `.aai/system/PRICING.yaml` was re-read against the vendors' own
pricing and deprecation pages on 2026-12-10 and both tables were re-stamped.

Routing changes:

- Gemini mechanical, standard and Metrics Flush move from `gemini-3.6-flash`
  to `gemini-3.8-flash`. Google now calls 3.6 Flash its previous-generation
  Flash model. Both cost $0.75/$3.75 per 1M tokens until 2026-12-31 and
  $1.50/$7.50 from 2027-01-01.
- Codex standard moves from `gpt-6.1-sol` to `gpt-6.2-sol` (GA 2026-11-17,
  same $2/$10). OpenAI now names `gpt-6.2-sol` as the replacement for its
  retiring models.
- Claude bindings are unchanged.

Price changes that affect routed or recorded costs:

- `gemini-4-carbon`, the Gemini premium, Planning and Code Review model, and
  `gemini-4-argon` go from $2/$10 to $4/$20. Google's scheduled increase took
  effect on 2026-12-01. `gemini-4-argon` is deprecated and routes to carbon
  from 2026-12-15.
- `gpt-5.6-sol` goes from $4/$20 to $5/$30 (OpenAI pricing page).
- New rows: `gemini-4-neon` ($3/$15), `gemini-3.5-flash-lite` ($0.30/$2.50),
  `gpt-6.2-sol` ($2/$10) and `gpt-6.2-astra` ($8/$40). Runs of `gpt-6.2-sol`
  already in the metrics were costed as unknown.
- `gemini-2.5-pro` and `gemini-2.5-flash` shut down on 2026-12-01, and
  `claude-sonnet-4-5` retired on 2026-11-30. These rows keep their last rates
  and are marked `unverified_utc`.
- The xAI and Cursor price sources moved to `docs.grok.com`. The old URLs
  redirect there.

## [v2026.12.11] — feat: commits, PR bodies and issue comments carry an AAI attribution, set per project

Commits, pull request bodies and issue write-back comments that AAI writes now
end with `Powered by AAI (<model>, <harness>)`, or the commit trailer
`Powered-by: AAI (<model>, <harness>)`. This replaces the harness default
"Generated with Claude Code" footer and the `Co-Authored-By: Claude` and
`Claude-Session` trailers. The new `.aai/scripts/attribution.mjs`
(`line`, `trailer`, `footer --body-file`, `commit-msg --message-file`) renders
it. The canon (AGENTS.md, SKILL_PR, SKILL_SHIP, SKILL_ISSUES) and the scripts
that commit or open a pull request themselves (`intake-doc-submit.mjs`,
`aai-release.mjs`, `release-finish.mjs`) use it. A project changes the text with
`attribution: "<template with {model} and {harness}>"` in
`docs/ai/project-config.yaml`, or turns it off with `attribution: none`. Scripts
take the model from `AAI_MODEL`; an unknown model or harness is left out, never
guessed.

## [v2026.12.11] — fix: the merge gates read a ledger over 1 MiB instead of refusing every PR that carries its sweep record

`lib/pr-sweep.mjs` (the stale-head check behind `lane-gate.mjs --sweep-check`
and the hook gate) and `merge-policy.mjs` read committed ledgers with
`git show` at Node's default 1 MiB buffer. `docs/ai/EVENTS.jsonl` and
`docs/ai/decisions.jsonl` are now larger, so the read overflowed: every PR
whose sweep record was committed after the sweep was refused as stale-head,
and every merge-policy lane was denied as `policy_invalid`. Both modules now
read with a 256 MiB buffer. A read that still fails is a failure, never an
absent file: the stale-head check denies and `merge-policy.mjs` denies with
`base_unavailable`. An unknown base commit now also denies as
`base_unavailable` instead of reading as "no policy".

## [v2026.12.11] — fix: Azure release PRs are created, edited and completed through the repository-scoped REST endpoint

On Azure Repos, `/aai-release --confirm` refused at PR creation with
`REFUSED: azure-command — az devops invoke --area did not succeed` (GitHub
issue #656), and the intake documentation PR failed the same way. The
`az devops invoke --resource pullRequests` call could resolve to the
project-level Pull Requests location, which serves GET only. The release now
creates, edits and completes its PR with `az rest` on
`https://dev.azure.com/<org>/<project id>/_apis/git/repositories/<repository id>/pullrequests`,
built only from the bound repository's ids. The completion still names the
exact approved source commit (`lastMergeSourceCommit`) and uses squash without
a policy bypass. Writes use the `az login` session; with only an
`az devops login` token the write refuses `azure-command`, and the refusal
now names `az login`. Reads and repository discovery are unchanged.


## [v2026.12.11] — fix: the release promotion dry-run says unknown, not skipped, when it cannot tell

With `promote: on` in `docs/ai/release-config.yaml`, the release dry-run said
a submodule was `skipped (no <source>/<target> branch)` when its checkout only
lacked a local remote-tracking ref, as in a single-branch clone. Its remote could
still have both branches, and `--confirm` then promoted it. The dry-run now says
`unknown until --confirm (no fetch in preview)` whenever local data cannot show
the mode; only `--confirm`, which reads the remote's branches, reports a
submodule as skipped. The product doc and the release skill now name all ten
promotion refusal causes (adding `promotion-identity`,
`promotion-submodule-config`, `promotion-git` and `promotion-verify`), and the
doc states the dry-run's one read-only `git ls-remote` of the target branch. A
promotion merge still refuses without a configured Git identity rather than
using Git's auto-detected one.

## [v2026.12.11] — fix: a tripwire FAIL line from the test wrapper now always means a non-zero exit

`aai-run-tests.sh` reports a write to the shipping repository but keeps the
wrapped command's own exit code (report-only by design). It still printed
`AAI-TRIPWIRE FAIL:`, the same marker the test framework uses when it fails a
run, so a green sweep in a fresh checkout read as red. The report-only block
now says `AAI-TRIPWIRE WARNING:`. `AAI-TRIPWIRE FAIL:` appears only where the
run exits non-zero: in the framework's own tripwire, and in the wrapper when
`AAI_SHIPPING_WRITE_FATAL=1` makes an ad-hoc write exit 12. No exit code changed.
The spec-amend suite's TEST-008 now compares the ledger against the branch's
merge-base, resolved once at suite start, instead of the moving `origin/main`.

## [v2026.12.11] — fix: a dispatched role waits for its own sweep in the foreground

The foreground-wait rule of `SUBAGENT_PROTOCOL.md` "Nested dispatch" reached
only the orchestrator, so a dispatched Validation role could put its full sweep
in the background and end its turn, stalling the ride. `SUBAGENT_CONTRACT.md`,
which every dispatched role receives, now carries one line: run every sweep and
long command in the foreground and wait within the turn, using bounded polls
for a sweep that can take 70 minutes. The Validation full-sweep step points at
it, and the suite map runs the autopilot suite when either file changes.

## [v2026.12.11] — feat: a parked decision carries its options as a list, and AAI Live renders buttons only from it

`state.mjs set-human-input` takes a repeatable `--option "<label>"` and one
`--recommended <n>`, and stores them as a `human_input.options` list in STATE,
in argument order. It refuses before writing when options come without a
question, more than 10 options, an empty, duplicate or over-500-character
label, or a second or out-of-range `--recommended`. A new question without
options, or an unblock, clears an old list. AAI Live's classic page and
project panel render one button per stored option, mark at most one as
recommended, and keep the free-text box under them; the question text is
never parsed for options, so prose stays prose. ORCHESTRATION_HITL,
SKILL_SHIP, SKILL_LOOP and ORCHESTRATION_PARALLEL tell a parking role to pass
options this way, and SKILL_HITL lists them. Migration: a question that ends in
the older `AAI_OPTIONS [json]` marker is still read for one release and shown
without the marker; Live no longer asks agents for that marker. The widening of
the protected `state.mjs` was approved by the owner (CHANGE-0176 / SPEC-0361).

## [v2026.12.10] — fix: AAI Live ship runs use a narrow Claude allowlist and their own worktree

A ship started from the AAI Live panel with Claude Code used to stop on the
first shell command the host denied, and two ships from one primary checkout
could collide. The panel now runs a Claude ship or edit with an explicit
allowlist, records the commands the host denied and shows up to five of them
under the error, and prepares a dedicated linked worktree for every ship.
A task card offers Cancel run and Hand over for a live ship, which end the run
as cancelled or handed over, and each run keeps a bounded progress record.
A new start in that checkout is refused until the cancelled agent has exited,
and on Windows cancel ends the agent's whole process tree.
Codex ship under workspace-write still cannot write `.git` or reach the
network, so it does not open a pull request (tracked as
fu-live-codex-ship-reaches-pr).

## [v2026.12.10] — fix: a full sweep in a detached validation proof no longer dirties the proof

A test-framework run in a checkout whose `HEAD` is detached, such as the
Validation proof checkout or a CI pull-request checkout, now writes its run
record to the ignored `tests/skills/results/detached-runs.jsonl`. It no longer
appends to the tracked `docs/ai/tests/test-runs.jsonl`. The detached proof
handoff (`check-role-output.mjs --proof-root`) no longer refuses a proof
because of the sweep it requires. Apart from the long-standing
`docs/ai/EVENTS.jsonl` append, the checker still refuses any change to a
tracked file in the proof. In publication, where suites run on a
branch after the proof is cut, the tracked run ledger may differ from the
proof only by whole appended lines. A rewritten, partial or shortened ledger
still refuses. The merge protocol in `.aai/SUBAGENT_PROTOCOL.md`
now carries that run line from the proof into publication's
`docs/ai/tests/test-runs.jsonl`. A run on a branch records exactly as before.
The follow-ups suite's TEST-443 also reads the registry once and names a
failed read by its exit status and stderr. It used to parse 78 unchecked
reads, and under load one of them failed as a JSON `SyntaxError`.

## [v2026.12.10] — fix: release promotion accepts a submodule pin that is already on the target branch

Release promotion no longer refuses `promotion-pin-off-source` when the
workspace promotion merge keeps a submodule pin that a hotfix on the target
branch introduced. Such a pin is already on the submodule's target branch, so
it is only verified, never pushed, and the workspace target advances. This also
holds with `promote_submodules: off`. A pin on neither the submodule's source
nor its target branch still refuses before any push. Leases, push order and
resume are unchanged.

## [v2026.12.10] — fix: the PR ceremony checks its branch before every git write

Two agent sessions in one checkout share one HEAD, so one session's branch
switch could send the other's staging, commit or push to the wrong branch.
The PR ceremony now runs `branch-guard.mjs --verify-pin --expect-branch
<branch>` in the same command as each git write, and a moved, detached or
renamed HEAD stops the write before it happens. A solo ceremony sees no new
step or prompt. `follow-ups.mjs close --correct --why` corrects the recorded
decision of a closed follow-up through one appended record; it now records the
established cause of `fu-head-moved-between-commands` (CHANGE-0180).

## [v2026.12.10] — fix: a ride dispatched as a subagent waits for its own children in the foreground

A ride that runs as a dispatched subagent, for example one of several rides a
coordinator started from `/aai-issues`, now waits for its Validation, Code
Review and test sweeps in the same turn instead of ending its turn while they
run. Nothing resumed such a ride when its child finished, so it stopped short
of its pull request. Only the top-level session may still end its turn while a
dispatch is in flight. A coordinator that gets "finished" from a ride without a
PR URL, a HITL block or a refusal treats the ride as stalled, reads its worktree
STATE and resumes it. The rule lives in `.aai/SUBAGENT_PROTOCOL.md` "Nested
dispatch" and applies to every harness (ISSUE-0142, SPEC-0352).

## [v2026.12.09] — feat: promote a release to a configurable target branch

- `aai-release` can promote a finished release to a target branch that you set in `docs/ai/release-config.yaml` (default `main`; any name, such as `master` or `develop`). It covers the workspace and each submodule that has both branches. The target is fast-forwarded, or a merge commit with a `no-notes:` line is added. A conflict refuses with nothing pushed. Pushes go one branch at a time with a lease, submodules first, and an interrupted run resumes. The dry-run shows the plan. When the target is the release branch itself, nothing happens. Off by default (GitHub issue #637).

## [v2026.12.09] — fix: release notes audit no longer lists commits AAI wrote itself

`aai-release` no longer refuses a release because of AAI's own commits. Release
cut and intake submission commits now carry a `no-notes:` line. The audit also
recognises older vendored AAI updates and close-work-item close commits by
what they change, including in projects that gitignore `.aai/`. Commits that
change code or other shipped documents are still listed, and every commit the
audit skips is named in a `NOTE: excluded` line (ISSUE-0140, SPEC-0350; issue 636).

## [v2026.12.09] — fix: detached validation proof accepts clean, uninitialized submodules

A detached Validation PASS no longer fails on a tracked submodule that is not initialized. The proof and publication checkouts must pin the same commit and both hold an empty directory there. Initialized submodules, differing pins, populated directories and every other wrong shape still refuse.

## [v2026.12.09] — fix: Azure merge-commit PR numbers and a --since baseline for /aai-release

On Azure DevOps the release notes audit now reads the merge-commit subject
`Merge pull request <N> from <source> into <target>` as PR N, so the commits a
merge-commit PR brings in no longer count as unnumbered work. New
`--since <ref>` (PowerShell `-Since <ref>`) sets an audit baseline: a first
release on a repository with existing history audits only commits after it. A
baseline that does not resolve, or is not on the released history, refuses
with exit 20 and changes nothing; the remote finish keeps the baseline for
resume.

## [v2026.12.06] — feat: submit local drafts from AAI Live

Use **Submit to project** on a local draft to open a documentation pull
request. AAI Live restores the original pull request link after an interrupted
submission. After merge and checkout sync, the numbered draft appears once in
**Drafts**.

## [v2026.12.06] — fix: align Live and overview document status with the project index

Live and the project overview follow the generated index's Drafts, Active and
Done placements, including research intakes. Saved local drafts remain reopenable
until indexed. Runtime, decision and PR signals stay separate from document
status; a completed intake keeps its continuation action on the task card.
Missing, invalid or stale indexes show their health and any document fallback. The
overview lists tracked drafts awaiting indexing under Local drafts.

## [v2026.12.06] — feat: check and run AAI updates from AAI Live

See when an AAI layer update is available, review the checked revisions and
run the installed updater from the catalog. Run history keeps the result
and output after refresh and shows when to restart the panel. The catalog
honors the updater's primary-checkout and canonical-repository rules.

## [v2026.12.05] — feat: submit an intake as a documentation pull request

Use `/aai-intake --submit` to publish a numbered draft in a documentation PR
against the latest remote main. AAI prepares it separately from the author's
checkout. Directed merge preflight refuses submodule pin changes and any files
outside the intake and its generated documentation.

## [v2026.12.05] — feat: add the installed skill catalog to AAI Live

Find installed AAI skills with compact descriptions and favorite stars. Open
an individual skill for its actions and formatted instructions. Run a read-only
documentation audit from its selected checkout and follow the result in a
separate history that preserves one run across a controller restart. Settings
show command-line and desktop detections separately.

## [v2026.12.05] — feat: finish aai-release on Azure DevOps

`aai-release` can complete an Azure Repos release PR under branch policies.
It verifies the merged release’s submodule pins against their remotes, then
publishes and verifies an annotated tag on the merge commit.

## [v2026.12.05] — feat: operate AAI work from the local project dashboard

The local dashboard groups drafts, active work, decisions, pull requests, and
completed work across linked checkouts. Open a card for its formatted intake
and specification, criteria, evidence, and test plan. Create and assign drafts,
start intake or ship on an available agent, and answer decisions in place.
The GitHub merge action uses the reviewed commit and reports post-merge CI
separately. The header switches between English and Czech and between system,
light and dark appearance, with preferences remembered in the browser.

## [v2026.12.05] — fix: install update hooks before the Doctor report

The first Doctor report after `aai-update` now sees the hooks installed by
that update. A hook installation refusal remains advisory.

## [v2026.12.05] — feat: show workflow progress in the AAI panels

The local live panel shows the focused work item, reached steps and recorded
check results. It shows running when a recent role signal matches the current
phase. CSV and form decision panels show when a choice or specification write
is pending and when the write completes.

## [v2026.12.05] — fix: show ignored files changed by aai-update

- Report added, modified, and removed files under `.aai/` even when Git
  ignores the directory.

## [v2026.12.05] — perf: shorten AAI verification on the CI critical path

Release rehearsal checks the affected documentation in one small reader.
Recent test timings improve how the full suite is distributed across runners.
The documentation contract has a focused Linux, macOS and Windows check.
Native Git for Windows uses the portable Git null path for global config.

## [v2026.12.05] — feat: select specification tests by risk

Planning picks representative invalid and boundary inputs and reuses relevant
coverage. Validation checks the observable result and stored state. The CSV
and form examples exercise the selected cases and their data effects.

## [v2026.12.05] — feat: check project rules before asking during intake

AAI checks the request and current project rules before asking. An unresolved
decision gets one menu with a recommendation. CSV and form intake share the
recommendation across chat and panel. Intake metrics and implementation mode
prompts are available on request.

## [v2026.12.05] — fix: finish cleanup after inline squash merges

- Return a clean primary checkout on the merged pull request's exact source tip to its synchronized base, then compare-and-delete the local branch, including after squash merges.
- Preserve local edits, moved source tips and blocked destinations. Report local retention independently of origin deletion and safely resume interrupted cleanup.
- Keep an inline checkout on its source branch when either checkout transition would change an initialized submodule pointer.

## [v2026.12.05] — feat: check intake crash recovery with one command

Run `node .aai/scripts/intake-crash-check.mjs` in an AAI project to verify both
form intake crash boundaries in private temporary fixtures. `--interactive`
uses one real chat or panel decision for the same check in Codex Desktop or
Claude Code.

## [v2026.12.05] — feat: carry intake decisions from chat or a local panel

- Reuse applicable project rules for CSV row errors and repeated form submissions. Ask once when a decision is missing or sources disagree.
- Save the first accepted reply in the original specification and continue Planning. Recover an interrupted write without adding a second rule.

## [v2026.12.05] — fix: direct aai-update to the primary checkout

- `aai-update` stops in a linked Git worktree before fetching or syncing. It shows the primary checkout path when available and leaves both checkouts untouched.

## [v2026.12.02] — fix: audit partial delivery and retain upstream decision citations

- Documentation audits recognize explicitly pending obligations on partially delivered work and still report genuine false-open drift and overdue reviews.
- Synced installations resolve required owner-decision citations against their pinned upstream ledger. Missing or altered proof is refused, and native shallow checkouts can verify the signed decisions from their committed sources.

## [v2026.12.02] — fix: explain GitHub Actions billing blocks in the CI watcher

- `watch-ci` identifies current-head checks whose jobs GitHub blocked before execution because of billing or a spending limit. It reports the billing remedy before a retry and keeps the failed CI verdict.

## [v2026.12.02] — feat: continue AAI rides in Codex with clear operator decisions

- Ship and directed merge use native choices when available and a numbered menu otherwise. Progress highlights the last verified result, the current action, and whether the operator needs to decide.
- An unavailable PR lookup keeps the current ride selected. A submitted merge waits for the judged head to settle before cleanup. An optional project-local Codex Stop hook can recover one premature turn completion.
- Required full validation starts from a scoped test commit so evidence can name the exact tested tree.

## [v2026.12.02] — fix: bound document-number reservation network calls

Document numbering now uses plain create-only pushes for single refs and keeps
atomic pushes for default coupled families. Every reservation push, lookup and
fetch has a 30-second per-call deadline, configurable with
`AAI_DOCNUM_NETWORK_TIMEOUT_MS` (1..300000). Timed-out pushes are reconciled by
the attempt's unique commit before success or retry. Azure rollback checks
ownership before leased deletion and stops retrying when cleanup is uncertain;
diagnostics name unresolved refs and redact credentials.

## [v2026.12.02] — fix: document checks handle backlog aging and deferral

- Live repository tests still detect documentation drift when backlog drafts age past the review threshold. With `--stale-open-advisory`, the docs audit reports those drafts separately from its verdict. The default audit still includes them in triage.
- The close gate accepts a deferred document when its latest lifecycle record confirms the deferral. Completed work still requires delivery evidence.

## [v2026.12.02] — fix: the CI flakes of the run ledger, the release cut and the close gate, fixed at their cause

- Run directory and append lock: on hosted ubuntu-26.04 runners the `mkdir` command exited 0 in both of two processes racing on one directory, so two test-framework runs started in the same second shared one results directory and one `run_id`, and two writers held the run-ledger lock at once. `tests/skills/test-framework.sh` and `.aai/scripts/lib/append-lock.sh` now take the directory and decide its owner with an exclusive create of an owner file under noclobber, whatever `mkdir` reports.
- Release cut interrupted by a process-group signal: when SIGINT or SIGTERM kills a git step of the local cut, `aai-release` reports `REFUSED: interrupted (<SIG>)` and exits 130 or 143 even when node has not run its own handler yet, instead of the git-command refusal with exit 20. A git step killed by any other signal is still a git-command refusal.
- Close gate: `close-reconcile.mjs` reports `reason=id-mention-unpaired` only for an open doc that a delivered doc claims, by its path or its whole id, under a `Paired ... half:` or `Paired ... ride:` label or a `Carried ...:` label at the head of a list item. A doc that is only mentioned, disclosed as not absorbed, or named inside a follow-up id is no longer reported.
- Test runner cache fallback: when `aai-run-tests.sh` can make neither its temp root nor a temporary directory for the private `XDG_CACHE_HOME`, it now prints `AAI-XDG: REFUSED` and exits 125 without running the command, instead of pointing the command at the fixed shared path `/nonexistent/aai-test-no-xdg-cache`. The test framework falls back to a per-suite directory inside its own run directory.

## [v2026.11.26] — ci: the release dry-run gives each reader 900 seconds

`release-dry-run.mjs` now defaults to a 900-second per-reader timeout and an 1800-second executor budget, up from 540 and 1080 seconds. On hosted CI the slowest reader, `tests/skills/test-aai-release-cut.sh`, grew: it passed in 346 to 517 seconds and timed out at 540 seconds in 4 of 19 recent pull-request runs (one more ran out of budget), each time failing the job. A hung reader is still killed at the bound and reported as a timeout; one that hangs on both the rolled and the ordinary payload can now end as budget-exhausted instead of classified, and the job still fails. The `aai-release-cut` scheduling weight is re-measured from five recent main-push runs, from 116 to 408, so the dry-run starts that reader in its first wave. Pass `--timeout-seconds` or `--budget-seconds` to keep the old bounds.

## [v2026.11.26] — fix: doc-number reservation works on Azure Repos

Azure Repos does not advertise atomic push, so every reservation push the doc-number allocator sent there stopped in the git client with `fatal: the receiving end does not support --atomic push`: each numbered doc was stamped `number_reserved: false`, `--reserve` kept failing and the merge guard blocked the pull request. The git-lfs line `Locking support detected on remote` shown above that error is an advisory, not the cause. When the platform resolves to Azure (`platform: azure` in `docs/ai/pr-config.yaml`, or an Azure DevOps origin URL), `allocate-doc-number.mjs` now reserves with one create-only push per ref and no `--atomic`; a coupled family that collides part-way releases the refs it already claimed and retries at the next number. A refused Azure push quotes the remote's own reason with the git-lfs advisory left out and URL credentials masked. Docs already stamped `number_reserved: false` complete with `allocate-doc-number.mjs --reserve --path <doc>`. GitHub and every other platform keep the existing transport.

## [v2026.11.26] — Test infrastructure: the nine P2 follow-ups

Nine open test-infrastructure follow-ups are closed. Two of them change what a caller of the test runner sees, and the rest make suites easier to select, attribute and trust.

- Private cache: `aai-run-tests.sh` always overrides `XDG_CACHE_HOME` for the command it runs, with no opt-out, so a suite can no longer write into your real PowerShell startup cache (`~/.cache/powershell`). The directory is made per run and removed afterwards. `tests/skills/test-framework.sh` gives every suite its own cache in the same way, which is the half that covers CI. A build that relied on a warm cache under the old `XDG_CACHE_HOME` runs cold. On Linux, a Playwright run through the wrapper still finds the browsers you installed: with `PLAYWRIGHT_BROWSERS_PATH` unset the wrapper points it at your own `$XDG_CACHE_HOME/ms-playwright` (or `~/.cache/ms-playwright`), reading it only, and a value you set is kept. Other tools that keep installed artefacts under `XDG_CACHE_HOME` need their own path variable.
- A missing suite fails the run: `test-framework.sh --skill <name>` for a suite that does not exist (or an empty `--skill`) now exits 2 with `Test file not found` and runs nothing, where it used to print the message and report a green run.
- Friction recorded only for a stall: `aai-run-tests.sh` no longer writes a friction observation for an ordinary non-zero exit of the wrapped command, which is the test's own verdict (this includes every deliberate TDD red run). A watchdog stall is still recorded, now with confidence `medium` and impact `low`, so one stall is retained and a repeat of the same command reaches `review_candidate` in the feedback triage.
- Vanished documents: `docs-audit.mjs` skips a scanned document that disappears between the scan and its read and prints `NOTE: vanished during the scan (not audited): <path>`; the exit code is the one the run gives when the file was never there. The prompt-diet dry run writes its draft only in a scratch root, never in the project.
- Single-arm selector: `bash tests/skills/test-aai-docs-audit.sh <function>` runs that function after its setup steps and declared producer arms, so fixture-dependent arms run alone. An unknown name exits 2 with `unknown test function`.
- Suite attribution and one-world scan: the failure wrappers of the intake, share, tdd and worktree suites print `FAIL`, so a mutation run can attribute a failure to its test id, and a corpus guard keeps every `log_fail` and `fail` wrapper that way. A new scan in the hygiene pack flags assertions that hold in only one checkout (a moving `origin/main` blob, the last line of a run ledger, the bare unreleased changelog heading); a line is exempt with `one-world-ok: <reason>`.

## [v2026.11.26] — Skill wrappers name their canonical source; /aai-ship never ends a turn silently

Harnesses list only a skill's one-line `description` before they load it, so the pointer to the canonical prompt that lived only in the wrapper body was invisible to them (GitHub #594). Every one of the 42 shipped wrappers now ends its description with `Run by reading .aai/SKILL_<NAME>.prompt.md first.`, or, for the two wrappers that run a generator (`aai-overview`, `aai-factory-report`), `Run via node .aai/scripts/<name>.mjs.`; the trigger phrase stays first. Each description is a YAML-safe one-line scalar of at most 1024 characters, so `aai-debug`, `aai-deslop` and `aai-loop` are now double-quoted and `aai-wrap-up` single-quoted. The new opt-in `pointer:` section of `.aai/system/HARNESS_SKILLS.yaml` turns on a check in `sync-harness-skills.mjs --check` that names each offending wrapper (`DIVERGE pointer <skill>: <reason>`) and prints `OK: <n> wrapper description(s) name their canonical source`; a malformed section exits 2 in both modes before any write. A core-profile consumer whose pointer target is listed under `extended` in `PROFILES.yaml` is not reported, a project wrapper generated by `/aai-bootstrap` is skipped by name, and only `aai-` wrappers other than the project-owned `aai-project-*` are checked: every other skill is named in a `SKIPPED pointer <skill>: not an AAI wrapper` line and left alone. A wrapper that declares `description:` twice is refused as `DIVERGE pointer <skill>: description is declared <n> times, want exactly one`. An `/aai-ship` ride that stopped before freeze with no PR and no decision block (GitHub #593) had two silent-stop paths besides the missing pointer: the required or L3 worktree branch and a turn that ends mid-ride. `.aai/SKILL_SHIP.prompt.md` now parks the first as `[HITL-7]` through `state.mjs set-human-input` and adds an END-OF-TURN INVARIANT: a turn ends only on the step 6 summary, the HITL block, a printed STOP, the question asking for the need, or while waiting for an in-flight dispatch (which is never dispatched twice), and otherwise the agent runs `ride-status.mjs` and either continues or parks.

## [v2026.11.26] — fix: the pre-commit secrets gate judges values instead of file names and reads a reviewed allowlist

The pre-commit secrets check (CHECK 2 of `.aai/scripts/pre-commit-checks.sh`) no longer blocks a commit because of a file name or a word, which forced downstream projects to `git commit --no-verify` and so switch off every other check (GitHub #585 and #576). It now judges the value of a keyed assignment by shape and lets a project exempt reviewed false positives.

- Values, not words: a keyed assignment (`password`, `api_key`, `secret_key`, `access_token`, `private_key` and the like) is a finding only when its value is credential-shaped: at least 8 bytes, no space or tab, not a variable or template reference (`${X}`, `$X`, `{{x}}`, `%X%`, `process.env.X`), not a placeholder (`<your-key>`, `changeme`, `xxxx`, `your-...-here`), not a plain word (a letters-only value passes under a keyword key such as `password` or `api_key` only as a short capitalised label: `Passwort`, `Heslo`, `Přihlášení`; `correcthorsebattery` or a 26-letter run blocks), not a URL and not a relative path. A translated label or a `.env.example` token URL commits.
- Name hits are scanned, not blocked: a path containing `.env`, `credentials` or `secret` is now read, with two extra rules (an unquoted `KEY=value` whose key names a secret, and `scheme://user:password@host` URL credentials). Only a key file (`.key`, `.pem`, `.p12`, `.pfx`, `.jks`, `.keystore`) or a blob holding a NUL byte still blocks by name.
- New detection in every file: an AWS access key id, a GitHub token (`ghp_`, `gho_`, `ghu_`, `ghs_`, `ghr_`, `github_pat_`) and a private key block are findings whatever the file or key name. A commit that passed before can now block on one of these; a placeholder token (ending in `EXAMPLE`, or made of x characters) passes.
- Any key in name-hit files: in a name hit that is not a dotenv template and is a data or config file (a dotenv file, `.yaml`, `.json`, `.toml`, `.ini`, `.txt`, `.envrc`, `credentials`, a Kubernetes Secret manifest), a `key = value` or `key: value` pair (`export KEY=value`, YAML, JSON, TOML, a commented `# KEY=value`) blocks when its value is credential-shaped, whatever the key is called; labels with spaces, references, placeholders, plain words under a key that names no secret, URLs and empty values pass. In any other name hit (code, shell, documentation) only an `export KEY=value` line is judged this way. Plain settings with a credential-shaped value (`HOST=127.0.0.1`, `TZ=Europe/Prague`, a date) block in the data and config files too: add a `path` or `fingerprint` allowlist entry.
- A private key written inline in a quoted value (`private_key: "-----BEGIN PRIVATE KEY-----\n..."` in JS, Terraform, Python, YAML, JSON, `.env`) blocks, as before this change.
- Real `.env` files judge every key: in `.env`, `.env.<name>` and `<name>.env` (not the template forms `.env.example`, `.env.sample`, `.env.template`, `.env.dist`, `.env.defaults`) any `KEY=value` line whose value is credential-shaped blocks, whatever the key is called (`DB_PASS`, `ENCRYPTION_KEY`, `STRIPE_KEY`); plain settings such as `NODE_ENV=production`, `PORT=3000` and a URL without credentials still commit. A blob with a NUL byte is scanned past the NUL.
- A reviewed allowlist: the project-owned, committed file `docs/ai/secrets-allowlist.txt` holds one entry per line, `path <glob>` (a bash pattern over the repo-relative path) or `fingerprint <hex>` (the one finding with that fingerprint). It is read from the index, so an untracked or unstaged file has no effect; sync and update never write it. A catch-all `path` glob (`*`, `**`, `*.*`, `?*`, `[a-z]*`, `[!z]*`, `[!]z]*`) or any malformed line blocks the commit with an error, and allowed findings are counted in one printed line.
- Every finding prints `line <n>, fingerprint <hex>` (never the value); the fingerprint is `printf '%s\n%s' <path> <line> | git hash-object --stdin`, so editing the line or moving the file needs a new review. See `docs/product/pre-commit-secrets-gate.md`.

## [v2026.11.26] — fix: onboarding points to TECH_EXTRACT and generates a working lint skill

Three first-run fixes for a freshly synced project. `/aai-doctor` CAT-05 now reports WARN when `docs/TECHNOLOGY.md` still carries `Status: template-seed` in its header, with a line telling you to run TECH_EXTRACT (`.aai/TECH_EXTRACT.prompt.md`); a filled contract keeps the same PASS line as before. `/aai-bootstrap` ends its summary with a `Technology contract:` pointer to the same prompt in that case, in normal and dry-run mode. Bootstrap's lint command keeps `<pm exec> eslint .` for a flat config (`eslint.config.*`) and for a legacy `.eslintrc*` when eslint is a dependency or in `node_modules/.bin`; for a legacy `.eslintrc*` with no local eslint it now generates `npx eslint@8 .` with a note in the skill, because ESLint 9 and later ignore eslintrc. TECH_EXTRACT now says what to do when `docs/ai/STATE.yaml` does not exist yet: create it with `node .aai/scripts/check-state.mjs --repair docs/ai/STATE.yaml`, or skip the STATE steps with a note if that fails; STATE is never written by hand. Fixes GitHub #588, #589 and #590.

## [v2026.11.26] — Mutation tooling: the ten P2 follow-ups

The mutation tooling closes ten open follow-ups, each visible to a user of the tools. `mutation-run.mjs` refuses a `--target` that is a symlink or outside the repository, and `--sed` now honours its regular-expression flags. A mutation that breaks the target's syntax is refused at exit 2 instead of being recorded as a false RED. A `--patch` re-recorded from its own canonical copy no longer consumes its own source. Rotated record names use a Windows-valid stamp (`2026-11-25T10-49-06Z`); old local records with colon-stamped rotated names are not renamed. Tracked deletions are reproduced in the clone. `mutation-gate.mjs --require-evidence` makes an absent evidence tree a failure, and the pre-merge `close-work-item.mjs` close passes it. `spec-lint.mjs` reports `mutation-cell-undeclared` for an unusable Mutation cell, and `spec-freeze.mjs` refuses on it. `mutation-run.mjs --check` dry-runs one Mutation cell. Two suite dispatchers now accept the full `test_*` selector, with a corpus guard. Every `git apply` the tool spawns now has its stdin closed and a timeout (default 120 s, override with `AAI_MUTATION_GIT_TIMEOUT_MS`), so a run can no longer hang on an apply; a timeout is a named failure, and a timed-out overlay apply is fatal.

## [v2026.11.26] — fix: a doc dropped from the docs index is reported last and coverage gaps are summarised

When `generate-docs-index.mjs` drops a document for a schema violation (for example an unknown frontmatter `status`), it now prints that as the last block on stderr: a `DROPPED from docs/INDEX.md` header, one line per document with its reason, and a `Fix:` line naming the allowed status values, the Review-By forms and `docs/INDEX.violations.md`. The standing coverage-gap warning is one summary line by default; the new `--verbose` flag lists each document, and the full list stays under "Coverage gaps" in `docs/INDEX.md`. Exit codes, `--strict` and the bytes of `docs/INDEX.md` and `docs/INDEX.violations.md` are unchanged. Projects get it with `/aai-update`.

## [v2026.11.26] — Node-first cleanup: measured suite weights, release preflight isolation and guard fixes

The skill-suite weights are measured from hosted runs (the selected-sharded leg keeps its 25-minute bound: every-suite selection models a 933 s shard); four guards changed in ways a consumer can see.

- The release preflight now runs each CHANGELOG-reading test in a throwaway clone with no remote and a scrubbed environment (its own HOME and cache, no system git config, so no OS credential helper, and no git prompt), so a developer's remotes, tokens, stored git credentials and PowerShell cache no longer change a release verdict, and the clone is removed afterwards.
- The release dry-run report records a crashed or version-less PowerShell as null with `interpreterErrors` naming the failure, instead of passing it off as a version.
- The pre-commit index hook close-gates and body-lints a doc renamed in the commit: the staged name lists are read with `--no-renames`, so a draft renamed to its numbered name that adds `status: done` is gated like any added file under `close_gate: enforce` and `body_lint: enforce`. A pure rename of an already-done doc counts as an added doc too, so under `close_gate: enforce` it is gated as a new doc and is refused when it fails the gate.
- `merge-cleanup apply` refuses `write_outside_checkout` (exit 3, before any write) when its archive root, which holds the journal, choices and archive files, resolves outside the checkout (for example a `docs/ai` that is a link to another directory); sync-base and the resume of an interrupted sync also keep the step when a path they would write resolves outside. The check compares the resolved archive root directory and the sync paths; a file-level link placed inside an in-checkout archive root is not checked.

## [v2026.11.26] — Node-first leftovers: share echo, launcher arguments, sync output and guard config fixes

Small defects the Node-first migration left open are fixed. Nothing here changes a flag or a file a target project holds, and the one erratum at the end only documents an exit code.

- The share echo: `cloudflare-share.mjs` redacts a gapped window too. A run of 8 echo characters that appears in order inside any 10 consecutive characters of `CLOUDFLARE_API_TOKEN` or `CLOUDFLARE_API_KEY` (a secret with up to two characters eaten by the failure text) prints as one `[REDACTED]`, so the echo no longer leaks a secret that lost a character on the way.
- Update launcher: `aai-update.ps1` marshals its arguments like `aai-sync.ps1`: `-DryRun:$false` and `-DryRun:$true` stop reaching Node as a bare boolean word, a `-Repo:` token loses its trailing colon and an array value is joined with commas. `aai-update.mjs` reads the same module grammar as `aai-release.mjs`: `-Flag:value` as one token, a switch followed by the word `true` or `false` (also `$true` and `$false`, any case), and `-Switch:true` and `-Switch:false`.
- A trailing backslash: under Windows PowerShell 5.1, `aai-sync.ps1` and `aai-update.ps1` double a trailing backslash of an argument that holds a space, so `-TargetRoot 'C:\My Projects\app\'` reaches Node unchanged. The hosted Windows PowerShell 5.1 leg proves it.
- Sync refusal line (DR-33): a source inside a target directory the sync manages now reads `ERROR: the source <src> lies inside <entry> of the target <target>, which the sync manages; nothing was written.` (it said `which the sync replaces`). `.claude` and `.codex/skills` are covered by test.
- Sync output: `aai-sync.mjs` survives a non-blocking stdout or stderr pipe. A partial write continues from the offset and `EAGAIN` waits 5 ms and retries (giving up after 30 s without progress), where it used to abort the run with an internal error.
- Guard dials: `docs/ai/docs-audit.yaml` that starts with a byte order mark (BOM) is read as the editor meant it. `readGuardConfig` drops one leading BOM before it reads the dials, and the shell mirrors in `pre-commit-checks.sh` (`doc_number_guard`), the pre-commit hook body (`close_gate`, `body_lint`) and the pre-push hook body (`close_gate`) accept an optional leading BOM, so a first-line dial no longer reads as report-only.
- Doubled-key warning: the installer warning for more than one `ref_guard:` line now reads `the first one with a value wins (line <n>)` and names the line the policy reader takes; a valueless first line is not the winner.
- Hook installer docs: a `PWD` with a leading `//` collapses to `/` in the module's messages and the hook lands in the same place (a clause of DR-20 in SPEC-0308).
- Erratum to the v2026.11.24 installer entry: --hooks together with --print also exits 2 (DR-5), like the other modifiers that have no effect on a mode.

## [v2026.11.24] — Node-first phase 5 closeout

Every shipped script under `.aai/scripts` is now either a thin launcher or listed on purpose as kept native: the RFC-0017 kept-native table gains five rows (the Claude hook gate pre-filter and four bash libraries sourced by the bash test runner and suite framework), and a strict check in the always-on hygiene corpus fails on any script that is neither. Consumer-visible changes:

- `aai-release.ps1` is a thin launcher of 20 code lines or fewer, like `aai-sync.ps1`: it passes its raw arguments to `aai-release.mjs`, which now reads the PowerShell flag forms (`-Version v`, `-Version:v`, `-DryRun`, `-Confirm`, `-Yes`, `-NoRemote`, in any letter case, and a switch with a `:$true` or `:$false` suffix). Behaviour is the same for every documented form and for an abbreviated parameter name (`-Ver`, `-Dry`), which the module binds when it is an unambiguous prefix of a documented flag, as PowerShell did; three forms change at the public boundary: a common parameter such as `-Verbose` or `-ErrorAction` is refused as an unknown argument (it was silently accepted); a bare positional version is accepted only as the first bare word and only without `-Version`, a second bare word is refused as an unknown argument; `-Version` without a value prints `REFUSED: --version needs a value.` and exits 1. One more form is accepted that the previous launcher refused: a switch followed by a space-separated boolean word now takes it as its value (`-DryRun false`, `-Confirm $true`; the Windows PowerShell 5.1 `-File` workaround), where the previous launcher refused it as an unknown argument. The module still refuses with exit 20 without node.
- `cloudflare-share.mjs`: the failure echo of a failed share deploy no longer prints a run of 8 or more consecutive characters of `CLOUDFLARE_API_TOKEN` or `CLOUDFLARE_API_KEY` or a raw ESC byte, whatever escape sequence splits or precedes the secret (an unterminated CSI, nF and Fp escapes such as `ESC ( B` and `ESC 7`, OSC); characters an unterminated escape consumes can still leave shorter fragments (fu-cfshare-redact-eaten-chars); closes fu-cfshare-redact-escape-robust.
- The parity harness runs the shipped `aai-sync.sh` and `aai-update.sh` as a fourth `launcher` twin and reports named host checks (`AAI-HOST-CHECK`). The recorded Windows sync source path is not changed by this entry; the harness now checks that the node and launcher twins record the drive-letter spelling on the native Windows job, and the hosted result is recorded with the closing of fu-parity-win-source-path. No claim is made here about the odd empty root directories of the Windows update (fu-parity-win-odd-root-dirs) until the hosted diagnostic names a cause.

## [v2026.11.24] — feat: the AAI layer sync runs on Node behind sh and ps1 launchers

Syncing the AAI layer, and so `/aai-update`, `install.sh` and `install.ps1`, now requires Node.js 22 or later: `aai-sync.sh` and `aai-sync.ps1` are thin launchers of one Node module, `aai-sync.mjs`, which holds the argument, profile, copy, prune and gitignore rules, and both launchers refuse without Node (exit 1, one line on stderr, nothing changed). The synced files are the same as before; the module is compared with frozen copies of both old twins, and each behaviour that differs from them is on a reviewed list. The ones that matter to a project: a usage problem (an unknown option, a bad `--profile` value, a missing target) is one error line plus the usage line on stderr with exit 2 instead of a message on stdout or a binding error, and `-h` prints the help and exits 0 (DR-2); a target equal to the source, inside it or at a link to it is refused before any write instead of copying the source over itself (DR-5); a managed path in the target that is a symbolic link leaving the target refuses the whole run before any write instead of writing and pruning through it (DR-7), and so does a `.gitignore` that is such a link (DR-29); the managed `.gitignore` blocks are written in one order and one marker text on both entries (DR-11); the Session-start hook files are copied with the same modes on both entries and the library-missing branches are gone (DR-18); the advisory report and the pin are written in one shape, name stamped from one UTC clock read, LF line endings and no BOM (DR-20, DR-21). The moves of a pre-2026-03 layout are dropped (DR-13): the sync no longer removes `ai/`, `scripts/<name>` for a name the source ships, `scripts/ai-os-*` and an emptied `scripts/`, the root `PLAYBOOK.md`, the contents of `docs/workflow`, `docs/roles` and `docs/templates`, `docs/ai/AUTONOMOUS_LOOP.md`, `docs/ai/SUPERPOWERS_INTEGRATION.md`, `docs/ai/DYNAMIC_SKILLS.md`, `docs/ai/PRICING.yaml`, `docs/ai/AAI_PIN.md`, `docs/ai/LOCKS.md` or `docs/knowledge/PATTERNS_UNIVERSAL.md`, and prints no `MIGRATE` or `Legacy paths migrated` line; a project that still has that old layout removes those paths by hand (they are all superseded by files under `.aai/` and have been unused since 2026-03). A core-profile target keeps a leftover `.aai/scripts/lib/gitignore-block.sh` as an unused target-only script; an extended target loses it with the next sync. The sync also never writes through a link out of the project: a link at the shipped hook snapshot path `.aai/cache/hooks-shipped/<name>` or at a merge temp name is replaced by a regular file (DR-31); a target that names the source with other letter case or through a link is refused before any write, because the roots are compared by file identity, not spelling (DR-32); and a source inside a managed entry of the target (for example `<target>/.aai/upstream`) is refused before any write instead of being deleted by the stale clean (DR-33). The seed `docs-audit.template.yaml` and WORKFLOW.md now also list `.aai/scripts/lib/guard-config.mjs` under `protected_paths_l3`; an existing `docs/ai/docs-audit.yaml` is project-owned, so add that path to your `protected_paths_l3` by hand. Re-run `/aai-update` to pick up the new launchers and module.

## [v2026.11.24] — chore: the git hook installer and its hook body templates are L3 protected surfaces

The seed `docs-audit.template.yaml` now lists the hook installer (`.aai/scripts/install-pre-commit-hook.mjs`, `.sh` and `.ps1`) and the four hook bodies it installs (`.aai/templates/git-hooks/pre-commit-index.sh`, `pre-commit-guard-checks.sh`, `reference-transaction.sh`, `pre-push.sh`) under `protected_paths_l3`, and the WORKFLOW.md "Ceremony levels" protected surfaces name them: a spec touching any of them declares ceremony level 3, the CI impact selector runs the full suite for such a PR, and the delta re-check refuses a slim round for it. Only new installs get the seeded list; an existing `docs/ai/docs-audit.yaml` is project-owned and is not rewritten, so add the seven paths to your `protected_paths_l3` by hand to get the same protection.

## [v2026.11.24] — feat: the git hook installer runs on Node behind sh and ps1 launchers

Installing the AAI git hooks, and so step 4 of `/aai-update`, now requires Node.js 22 or later: `install-pre-commit-hook.sh` and `install-pre-commit-hook.ps1` are thin launchers of one Node module, `install-pre-commit-hook.mjs`, and both refuse without it (exit 1, one line on stderr, nothing changed). The hooks written are byte for byte the same as before. The module differs from the old twins in 23 numbered places (most of them where it differs from both, not only where the two twins differed from each other); the behaviour changes you can notice: (DR-4) two mode flags such as `--uninstall --decline-ref-guard` now exit 2 as contradictory instead of running the first one; (DR-6) the `--hooks` list is trimmed and case-sensitive, and any empty item, `index,` included, is refused; (DR-11) a ref-guard slot you declined is neither checked nor written, so a foreign hook there no longer refuses the whole run; (DR-12) every planned slot is checked before anything is written, so a refusal writes nothing, not even the hooks directory; (DR-15) the policy file `docs/ai/docs-audit.yaml` is written through a symlink with its mode, each line ending and a leading BOM kept; (DR-16) the installer and the doctor read `ref_guard` through one reader, the first key wins and a leading BOM is ignored, which also changes `aai-doctor` CAT-17 for a BOM-prefixed file; (DR-17) a doubled `ref_guard` key is repaired by `--arm-ref-guard` and `--decline-ref-guard` and named by a plain run; (DR-23) `--decline-ref-guard` on a directory, a dangling symbolic link or a symbolic link to a directory at the reference-transaction slot now exits 1 with nothing written, where it used to record `declined` and exit 0; `--force` together with `--uninstall`, `--print` or `--decline-ref-guard` now exits 2 (it used to exit 0 and ignore the flag); under PowerShell `-F` and `-Verbose` now exit 2, and an unknown argument to `install-pre-commit-hook.ps1` now exits 2 instead of 1. Re-run `/aai-update` to pick up the new launchers and module.

## [v2026.11.24] — feat: the AAI layer updater runs on Node behind sh and ps1 launchers

`/aai-update` now requires Node.js 22 or later: `aai-update.sh` and `aai-update.ps1` are thin launchers of one Node module, `aai-update.mjs`, which holds the argument, source, sync and report policy, and both launchers refuse without Node (exit 1, one line on stderr, nothing changed). Each launcher keeps running the sync twin it ran before (`aai-sync.sh` under the shell launcher, `aai-sync.ps1` under PowerShell). Behaviour that differs from the old twins, each on a reviewed list: an unknown argument is an error with the usage and exit 1 instead of a warning (DR-2); a flag without a value says `<flag> needs a value` and exits 1 instead of being ignored or silently doing nothing (DR-3); the canonical-repo guard is case-insensitive on the host and the `.git` suffix and reads the last `github.com` (DR-5); a dry-run starts no git command in a local source checkout (DR-7); and a failing sync ends the run with its exit code under PowerShell too, instead of continuing to post-sync evidence (DR-12). Re-run `/aai-update` to pick up the new launchers and module.

## [v2026.11.24] — feat: project bootstrap runs on Node with a native Windows launcher

`aai-bootstrap.sh` is now a thin launcher of one Node module, `aai-bootstrap.mjs`, which holds the detection, command choice, skill rendering, writes, `.gitignore` seeding, hooks overlay and platform record; the new `aai-bootstrap.ps1` launches the same module, so Windows gets a native bootstrap without Git Bash. Downstream bootstrap now requires Node.js 22 or later: both launchers refuse without Node, print an install hint, exit 1 and write nothing. Arguments, exit codes and every generated byte stay as they were (one exception, DR-11 below), proven against a frozen copy of the bash script in the install-path parity harness; the recorded differences are DR-1 (the help text no longer prints the script's own `set -euo pipefail` line and names the PowerShell launcher), DR-2 (a bad target prints `aai-bootstrap: target not found: <arg>` instead of bash's `cd` error, exit 1 either way), DR-4 (the runtime-sidecar `.gitignore` block no longer depends on `lib/gitignore-block.sh`), DR-5 (the auth search is one walk that skips `node_modules`, `.git`, `dist` and `build`, searches hidden files and ignores `.gitignore`, on every host), DR-9 (on Windows the marker records the native target path), DR-10 (an `.env.*` file without a credential name no longer ends the bash run silently with exit 1 and nothing written; it is skipped and the bootstrap completes) and DR-11 (a target of `--`, `-P` or `-L` is now refused with exit 1 and nothing written; the bash script read it as a `cd` option and bootstrapped `$HOME`). Re-run `/aai-update` to pick up the new launcher and module.

## [v2026.11.24] — feat: test runs remove the temp root and leftover processes they provably created

The wrapper that owns a test run (`aai-run-tests.sh` with no inherited `AAI_TEST_OWNER`) now gives its command a private temp root, `$TMPDIR/aai-tr-<8 hex>` (mode 700), as `TMPDIR`, plus `AAI_TEST_OWNER`, `AAI_TEST_OWNER_START` and a marker file opened on descriptor 9. When the command ends (pass, failure, watchdog or signal), and after the process-group reap, the wrapper terminates the processes that still hold that marker on descriptor 9. It lists them through `lsof -a -d 9` and re-checks each one by pid right before each signal: same uid, started at or after the run start, not the wrapper or an ancestor, still holding the marker, same start time. It sends TERM, then KILL; more than 25 candidates, or an `lsof` listing that fails or stops part-way, signals none. It then names in one NOTE line any temp entry created in the base outside the root (never removed), and removes the root only when its exact name and the marker inside it prove this run made it. A symlinked, foreign, unmarked, or old root, one with another filesystem mounted inside it (or whose mount table cannot be read), or one under `/`, `$HOME` or a relative base, is kept with the reason. `AAI_TEST_TMPDIR=keep` leaves the command's `TMPDIR` unchanged (for a cache keyed on it); the root, the marker and the process check stay. `AAI_RESIDUE_DRY_RUN=1` reports only; the exit code never changes. Inside a test none of this runs unless the test names a sandbox (`AAI_RESIDUE_SANDBOX`), and then only the sandbox and the pids the test listed in it can be touched. Git Bash on Windows runs none of it, and a host without `lsof` skips the process check silently. A process that closed descriptor 9 cannot be proven to belong to the run and is left alone. Touches `.aai/scripts/aai-run-tests.sh` and `.aai/scripts/lib/test-residue.sh`, which ship downstream; re-run `/aai-update` to pick them up.

## [v2026.11.24] — fix: commit-time guards skip a deleted linked spec, gate docs whose names git quotes, absorb an index race and keep their report under a full descriptor table

`docs-audit.mjs --gate-file <file> --staged` no longer reads a linked spec that the commit deletes (`git rm`, or `git rm --cached`): it used to pass the done-flip of an intake on HEAD's copy of the removed spec, and now fails it with the `no linked spec` reason. A doc absent from the index that the commit does not delete still falls back to HEAD, and the gate's own configuration still falls back to HEAD's `docs/ai/docs-audit.yaml`. The index hook template reads its staged name lists NUL-separated, so a governed doc whose name git quotes (non-ASCII, for example) is close-gated and body-linted instead of skipped; when it was the only staged docs file the hook used to exit before it regenerated the index. `pre-commit-checks.sh` re-reads both staged lists once when another process changes the index between its two reads, instead of blocking with `staged list count mismatch`; a list that still disagrees on the re-read blocks as before. Its checks no longer use a here-string, a here-document or a redirection on a builtin: with a nearly full descriptor table (descriptors 10 to 254 inherited at the 256 limit) bash 3.2 sent the rest of the report, including the reason for a block and the summary, to `/dev/null`. Touches `.aai/scripts/pre-commit-checks.sh` (an L3 protected surface), `.aai/scripts/lib/docs-audit-core.mjs` and `.aai/templates/git-hooks/pre-commit-index.sh`, all of which ship downstream; re-run `/aai-update` and reinstall the hook (`install-pre-commit-hook.sh`) to pick up the hook change.

## [v2026.11.24] — feat: test runs clean up their own container residue and cannot reach a daemon unless they opt in

`aai-run-tests.sh` now points every wrapped command at container daemon addresses that do not exist (`DOCKER_HOST` and `CONTAINER_HOST` = `unix:///nonexistent/aai-test-no-docker.sock`, `CONTAINERD_ADDRESS` = `/nonexistent/aai-test-no-containerd.sock`, `DOCKER_CONTEXT=default`), so the docker, podman (remote) and nerdctl CLIs cannot reach a daemon from a test. **A downstream project whose tests need a daemon must now set `AAI_TEST_DOCKER=1`.** With that opt-in the outermost wrapper exports `AAI_TEST_RUN_ID` and `AAI_TEST_RUN_START`; tests label the containers, volumes and networks they create `aai.test.run=$AAI_TEST_RUN_ID`, and after the command (also after a watchdog kill or a signal) the wrapper removes them through `.aai/scripts/lib/test-residue.sh`. Each listed object is re-inspected by id and removed only when its label equals the run id exactly and it was created at or after the run start; anything else is skipped and reported with the reason. Only `rm -f <id>`, `volume rm <name>` and `network rm <id>` on single verified objects are used, never a prune or a bulk verb; more than 25 candidates removes nothing; an empty or malformed run id is refused, never read as "all". `AAI_RESIDUE_DRY_RUN=1` reports what would be removed. No CLI, or a daemon that does not answer, is a no-op with one note. Every wrapped command also gets `AAI_RESIDUE_IN_TEST=1`, and inside a test the cleanup refuses any CLI but the AAI test stub; a refusal of the cleanup itself turns the command's exit 0 into 13. `tests/skills/test-framework.sh` and `mutation-run.mjs` isolate every suite the same way, with no opt-in. On Windows, `aai-run-tests.ps1` forwards `AAI_TEST_DOCKER=1` and `AAI_RESIDUE_DRY_RUN=1` into its WSL delegation. This replaces an earlier, never-merged draft whose mutation test deleted the containers and volumes of a real daemon. Touches `.aai/scripts/aai-run-tests.sh`, the new `.aai/scripts/lib/test-residue.sh` and `.aai/scripts/mutation-run.mjs`, all of which ship downstream; re-run `/aai-update` to pick them up.

## [v2026.11.24] — perf: pre-commit checks read the staged content in one batched index read

`pre-commit-checks.sh` reads the staged list with one `git diff --cached --raw -z` and every staged blob with one `git cat-file --batch`, asked by object id, instead of starting a `git cat-file -e` and a `git show` per staged file and per check; the git process count no longer grows with the number of staged files (6 for 5 and for 40 staged files, against 33 and 243), and 600 staged files take a few seconds instead of about half a minute. Each response is checked against its declared size before CHECKs 2-4 scan the copy. The checks, patterns and output are otherwise unchanged. A staged path whose blob is absent or unreadable now blocks the commit instead of being skipped or read as empty, and so does any short, extra, misaligned or failed read (a truncated batch, a full scratch disk, a failing `git diff --cached` inside a work tree, a staged list or copy count that disagrees with an independent count, a scratch copy that cannot be opened at scan time, or a nearly full descriptor table that stops the staged list after its first record); the commit is blocked with one line, `Staged content could not be read completely: <reason> — commit blocked`, and no summary. A gitlink is skipped by its mode rather than by whether its commit object happens to be in the superproject. A staged file whose name is 253 bytes or longer used to be scanned as empty (the old per-file `git show` failed on the long name and the failure was swallowed); it is now read by object id and scanned, so a secret in such a file is caught. Wherever a git directory exists (a work tree, a cwd inside `.git`, GIT_DIR set) every scratch or read failure blocks, so a staged secret is still caught from a cwd inside `.git`, and an unusable `TMPDIR` blocks even with nothing staged (it passed before, as no scratch was needed); a plain non-repository directory still reports no staged files and needs no scratch directory. Touches `.aai/scripts/pre-commit-checks.sh` (an L3 protected surface), which ships downstream; re-run `/aai-update` to pick it up.

## [v2026.11.24] — fix: commit-time guards judge the staged content of every staged file

The pre-commit close gate now decides a staged intake done-flip on the linked spec the commit records: `docs-audit.mjs --gate-file <file> --staged` reads the docs the gate resolves (the linked specs and the doc's own identity) from the index, falling back to HEAD's committed blob for a doc absent from the index (a doc the commit renames is read under its new path only), and never reads a file that exists only in the working tree; the gate's own `scan_exclude` and `review_by_methods` come from the staged `docs/ai/docs-audit.yaml` (else HEAD's) in that mode too. The hook passes `--staged`, so an unstaged edit of a linked spec no longer decides the verdict; without the flag `--gate-file` behaves as before, `--staged` alone is a usage error (exit 2), and outside a git work tree the staged gate exits 2. `pre-commit-checks.sh` reads the staged list NUL-separated, so a staged name git would quote (non-ASCII, for example) is checked under its real path instead of being skipped; a staged file is checked whenever the index holds a blob for it, so a secret staged and then deleted from the working tree is still caught, and the debug-statement and TODO scans read the staged blob too. Inside the four evidence folders a basename ending in `.env` (for example `docs/ai/tdd/prod.env`) is blocked by name like `.env` and `.env.*`. Re-run `/aai-update` and reinstall the hook (`install-pre-commit-hook.sh`) to pick up the hook change; a hook installed before the update keeps the working-tree read until then. Touches `.aai/scripts/pre-commit-checks.sh` (an L3 protected surface), `.aai/scripts/lib/docs-audit-core.mjs`, `.aai/scripts/docs-audit.mjs` and `.aai/templates/git-hooks/pre-commit-index.sh`, all of which ship downstream.

## [v2026.11.24] — feat: merge lanes accept a chat-relayed approval from delegated approvers

A merge lane may now list `delegated_approvers`, a subset of its `requester_logins`, for requesters who approve in chat rather than on GitHub (a gateway submits the approval with its own bot credential). A delegated login's APPROVED review at the PR head satisfies the requester check only when its body carries exactly one `AAI-RELAY chat=<platform>:<message-id> requester=<platform>:<user-id>` line; otherwise the lane is denied `relay_reference_missing` or `relay_reference_malformed`, and the lane line names the login. `--validate` rejects an empty, duplicated or non-requester `delegated_approvers` list, and `--canonical` places the key right after `requester_logins`. A lane without the key behaves exactly as before and the `MERGE-POLICY allowed` line is unchanged. The product doc `docs/product/configurable-merge-policy-lanes.md` describes the pattern and its trust assumption. Touches `.aai/scripts/merge-policy.mjs`, which ships downstream.

## [v2026.11.24] — fix: evidence files are judged by content in the pre-commit secrets check, and the PR ceremony refuses to sync with base on an uncommitted tree

`pre-commit-checks.sh` CHECK 2 no longer blocks a file under `docs/ai/reports/`, `docs/ai/tdd/`, `docs/ai/validation/` or `docs/ai/reviews/` only because its name contains `secret` or `credentials` (a Validation log named `worker-env-and-secrets` stopped a close commit, GitHub #565); those files are judged by the content scan alone. A dotenv file (`.env`, `.env.*`) is still blocked in every folder, and every other path keeps the name check unchanged. The content scan now reads the staged blob, so a secret that is staged and then rewritten in the working tree is still caught. `branch-guard.mjs --sync-ready [--pre-commit-head <sha>]` is a new read-only check: exit 9 while `git diff --cached` names a path, exit 10 while HEAD still equals the head noted before the commit step, exit 4 on a usage error; `SKILL_PR` step 5b runs it before any merge of base and stops on non-zero, and step 4 notes the pre-commit head (GitHub #566). `VALIDATION` step 6 asks for evidence file names without `secret`, `credential` or `.env`. Touches `.aai/scripts/pre-commit-checks.sh` (an L3 protected surface), `.aai/scripts/branch-guard.mjs`, `.aai/SKILL_PR.prompt.md` and `.aai/VALIDATION.prompt.md`, all of which ship downstream.

## [v2026.11.24] — fix: the doc-number allocator accepts research and hotfix, and runs through a symlinked checkout

`allocate-doc-number.mjs --type research` and `--type hotfix` no longer exit 2 as unknown types: research drafts number as `RES-NNNN` under `docs/specs/` and hotfix drafts as `ISSUE-NNNN` under `docs/issues/`, matching the type table in `.aai/INTAKE_COMMON.md`.

Run through a symlinked checkout, the allocator used to exit 0 and print nothing; it now resolves its own path and behaves as it does through the real path.

## [v2026.11.24] — fix: the docs close gate reads an intake doc's verdict from its linked spec (issue-gate-via-spec)

`docs-audit.mjs --gate <DOC-ID>` (and `--gate-file`) failed every issue, change or other intake doc with `missing AC Status table`, because the acceptance table of an intake lives in the spec that implements it: 344 of 349 closed issue docs in this repository failed the documented close gate, and a project with `close_gate: enforce` could not close an issue through it. A non-spec doc that has no AC table of its own now gates through its linked spec(s) (its own `links.spec`, or any spec whose `links.requirement` or `links.rfc` names it by id or display id): every linked spec must pass, the PASS line names the deciding spec, and a failure prefixes each reason with the spec id and adds a `Decided by linked spec(s)` line. A `links.spec` may name the spec by id or by its repository path. A doc whose own `## Rollout Status` still lists an unfinished phase (an umbrella RFC or PRD) keeps failing even when the specs written so far pass. A doc with neither a table nor a linked spec still fails, now with a `no linked spec` reason naming the link to add. Specs, and docs that carry their own table (even a malformed one), gate exactly as before; a `SPEC-` file, or a doc whose `type` is missing or unknown, never delegates. The opt-in pre-commit hook's close-gate block now gates staged done-flips under `docs/issues/`, `docs/rfc/` and `docs/requirements/` as well as `docs/specs/` (release plans under `docs/releases/` stay ungated), so the intake doc flipped in a close commit is checked with the same predicate; under the default report-only dial this only adds warnings, under `close_gate: enforce` it blocks an intake done-flip with no table and no linked spec. Re-run `/aai-update` and reinstall the hook (`install-pre-commit-hook.sh`) to pick up the hook change. Touches `.aai/scripts/lib/docs-audit-core.mjs`, `.aai/scripts/docs-audit.mjs` and `.aai/templates/git-hooks/pre-commit-index.sh`.

## [v2026.11.24] — fix: an unreadable base ledger or temp file keeps the archive step, and the outcome check reads docs/ai/STATE.yaml (metrics-integrity-fixes)

`merge-cleanup.mjs` (step `archive-runtime`) now tells a base-branch ledger that is absent (nothing held, the recovery runs) from one that exists but cannot be read (a removed object, a git failure): an unreadable base ledger keeps the step as `ledger_runs_unchecked` with the exact command to run from the main checkout and writes nothing, so a run already merged on the base is not written twice. An unwritable temporary copy no longer throws out of the recovery; it keeps the step the same way. `validation-outcome-check.mjs` binds scope sources (`--intake`, `--spec`) from `docs/ai/STATE.yaml`, the path every other script reads, instead of `.aai/STATE.yaml`, so a valid standing PASS is no longer refused for unbound sources. Test-only: TEST-026 in the merge-cleanup suite proves the spec-amend fold over its own fixture repository and ledger instead of this repository's live ledger and `origin/main`. Touches `.aai/scripts/lib/metrics-flush-record.mjs` and `.aai/scripts/validation-outcome-check.mjs`, both of which ship downstream.

## [v2026.11.24] — fix: a directly executed role records how its effort was applied

A role run directly (the loop's no-subagent fallback, or a role prompt run by hand) used to append its run through the shared command in `.aai/ROLE_COMMON.md` with no effort fields, so `metrics-report --by-effort` showed it as `unset` together with runs recorded before per-role effort existed. The shared command now passes `--effort-applied direct` and, when the dispatch named one, `--requested-effort`; `state.mjs append-run` accepts the new value `direct`, and `SKILL_LOOP` step 4 lists it. The `--by-effort` table (and the Before and From tables of `--split`) gains an `applied` column and one row per role, requested effort and applied value, so `param`, `overridden`, `not_supported` and `direct` runs no longer share a row with history, which reads `unset` in both columns. Readers that parse the table must expect the extra column. Existing ledger lines are not rewritten.

## [v2026.11.24] — fix: archiving a ride's STATE copy writes the role runs the ledger lacks

`/aai-merge` cleanup (`merge-cleanup.mjs`, step `archive-runtime`) no longer archives a ride worktree's STATE without checking its role runs: it runs `metrics-flush.mjs --recover-archives --include-focus` over the archived copy, writes the runs the ride's `docs/ai/METRICS.jsonl` lacks (for example review or CI-fix rounds recorded after the flush) as a recovery line, and the cleanup carries that line to the main checkout's ledger, uncommitted, like the ride's other appended ledger lines. Runs already in the ride's ledger, the main checkout's or the base branch's (`--held-in`, also new) are left alone, `plan` writes nothing, and a second run changes nothing. When it cannot write (the worktree is not at the merged head, it has no ledger, or the check fails) the step is kept as `ledger_runs_unchecked` and prints the exact command to run. `--include-focus` is new: it stops the recovery from skipping the `--state` focus ref when that ride has ended. The manual worktree cleanup in `SKILL_WORKTREE` runs the same command after it copies STATE.

## [v2026.11.24] — fix: role runs held only by archived STATE copies are written to the ledger

`metrics-flush.mjs --recover-archives` reads archived copies of STATE (handoff and merge-cleanup archives, report copies, checkpoints) and appends one line per ref for the role runs the ledger never received. Each line is marked `reconstructed` with its sources and a reason, carries no verdict and is never read as a PASS, a delivery or a flush by the PR gate, the dispatcher, the docs audit or the readers. A run already in the ledger is not written again; a run that is also in the live STATE is written from its live fields and a later flush treats it as held; the ref in focus is skipped and a second run appends nothing. This repository's ledger gained 65 lines (280 runs) recovered this way; earlier lines are unchanged. `docs/product/telemetry.md` describes the command and the line shape.

## [v2026.11.24] — chore(routing): bind gemini-3.6-flash, gemini-4-carbon and gpt-5.6-luna (owner decision 2026-11-14)

Routed models change on two harnesses, so a dispatch on them suggests a
different model and its runs cost differently:

- Gemini mechanical, standard and Metrics Flush: `gemini-3-flash-preview` ->
  `gemini-3.6-flash` (the replacement Google names; $0.75/$3.75 per 1M through
  2026-12-31, $1.50/$7.50 from 2027-01-01).
- Gemini premium, Planning, Code Review and the validator alternate:
  `gemini-3.1-pro-preview` -> `gemini-4-carbon` (GA; $2/$10 per 1M through
  2026-11-30, $4/$20 from 2026-12-01). `gemini-4-argon` and
  `gemini-4-hydrogen` are priced but not bound.
- Codex mechanical and Metrics Flush: `gpt-6.1-terra` -> `gpt-5.6-luna`
  ($0.20/$1.20 per 1M, was $1/$5).
- `composer-2.5` ($0.50/$2.50) and `muse-spark-1.3` ($1.25/$4.25) are now
  priced from Cursor's rate card; the xAI source moved to
  `docs.x.ai/developers/models`.
- The ROUTING_REFRESH routine now states its rules for shut-down models,
  named-successor moves (a pricier successor of a still-served model is
  flagged for the owner, not moved), newly published prices, metrics ids
  costed through a shorter prefix, current source URLs and its CHANGELOG title.

A project that pinned another model keeps it through `routing_override@<harness>:`
in `docs/ai/project-config.yaml`.

## [v2026.11.24] — fix: a flush after a reopen keeps the new runs instead of dropping them

- Flush: `metrics-flush.mjs` used to treat any ride that already had a line in `docs/ai/METRICS.jsonl` as an interrupted flush, so runs recorded after a reopen were deleted from STATE without ever reaching the ledger. It now compares runs: a ride whose STATE runs are all in the ledger is still only cleaned up, and new runs go through the normal gates and are appended as one continuation line (`flush_segment` 2 or higher) that holds only those runs. If the gates refuse them, nothing is appended, STATE keeps the runs and the output prints a `SKIP` line that names how many runs were kept and why.
- PR gate: `validation-waiver.mjs` counts one passing archive line per `flush_segment`, so a ride flushed, reopened and flushed again on the same day still opens; two same-day pass lines with the same segment still refuse as `archive_ledger_ambiguous`.
- Ledger: the 11 runs of `consumer-config-routing-override` lost to this defect are restored as one appended line marked `reconstructed`. Earlier lines are unchanged.
- Readers: the factory report, `metrics-report.mjs`, the dashboard work-item count and the golden-flow token median now show a reopened ride (several summary lines for one ref, a continuation or a reconstructed line) as one ride, with agent time, tokens and cost summed and human time taken once. A ref with one line renders as before.
- Docs: `docs/product/telemetry.md` describes the run-level resume, the continuation line, the SKIP and the PR-gate rule.

## [v2026.11.24] — chore: refresh model routing and pricing tables (2026-11)

Every row of `.aai/system/PRICING.yaml` was re-read against the vendors' own
pricing and deprecation pages on 2026-11-14 and both tables were re-stamped.
Routed costs change for anyone whose metrics hold these models:

- `o3` corrected from $10/$40 to $2/$8 per 1M tokens (OpenAI pricing page).
- `cursor-grok-4.6` is now priced at $2/$6 per 1M from Cursor's own rate card
  (it was unpriced), so Cursor Grok runs are costed.
- `gpt-5.5` gets its own row at $5/$30; runs of it were costed at the `gpt-5`
  rate ($1.25/$10) through the longest-prefix match.
- `gemini-2.0-flash`, `gemini-2.0-flash-lite`, `gemini-1.5-pro`,
  `gemini-3-pro-preview` and `o4-mini` are shut down and no longer on the
  vendor pricing pages: they keep their last rates and are marked
  `unverified_utc`.
- Deprecation and shutdown dates are noted on `gpt-4o`, `gpt-4o-mini`,
  `gpt-5`, `gpt-5-mini`, `gpt-5.3-codex`, `o3`, `gemini-2.5-pro` and
  `gemini-2.5-flash`.

No routed model id changed: every bound id on claude, codex and gemini is
still current. Newer models (Gemini 4, `gemini-3.6-flash`, `gpt-5.6-luna`,
`deepseek-v4-pro`) are not bound; choosing them is a cost decision for the
owner.

## [v2026.11.24] — feat(config): a project-owned consumer config keeps a routing exception that /aai-update never overwrites (CHANGE-0257 / SPEC-0290)

- New file `docs/ai/project-config.yaml`, owned by the consuming project and outside `.aai/`, so no sync or update writes, seeds or deletes it. Its first tenant is a per-harness routing override: a section `routing_override@<harness>:` with rows `  <Role>: <model-id>` for the harnesses claude, codex, gemini and cursor. `orchestration-dispatch.mjs` applies a matching row on top of the shipped `MODEL_ROUTING.yaml` for the running harness only and reports it in an additive `model_override` key; effort is not overridable and a project without the file sees byte-identical dispatch output.
- A malformed file is applied all-or-nothing (nothing), a harness-less or out-of-set section is ignored with one stderr NOTE, and an override whose model id is not priced in `PRICING.yaml` is applied with a NOTE that metrics cannot cost the run.
- Doctor: new `CAT-22 Project Config` category, WARN-only, silent when the file is absent; it names every active override and every ignored section or error.
- Project prices: the same file takes a `pricing:` section, one entry per model id with `input_usd_per_m`, `output_usd_per_m`, `source_url`, `last_verified_utc` and optional `provider` and `unverified_utc`. Every cost reader (metrics-flush, metrics-report, the dispatch unpriced NOTE, doctor CAT-22) uses it with one lookup order: shipped exact id, project exact id, shipped longest prefix, project longest prefix. The shipped `PRICING.yaml` wins an exact id, so a project price never changes the cost of a model the shipped table prices exactly, but an exact project price (for example `gpt-5-nano`) beats a shipped prefix row (`gpt-5`). CAT-22 adds a project price freshness WARN (age over the `PRICING.yaml` cadence, or `AAI_TABLES_HORIZON_DAYS`), names shadowed (shipped exact match only) and unverified rows, and `--json` carries `detail.prices` and per-override `price_source`.
- Cross-vendor overrides: an override naming a model of another vendor than the running harness (for example a Claude model on codex) is applied with exactly one dispatch NOTE and named `cross-vendor` by CAT-22; same-vendor, cursor and unknown-vendor overrides print no such NOTE. A validator-independence backstop swap no longer prints an unpriced NOTE for the replaced override, and the id `null` is read case-insensitively.
- Routine: `ROUTING_REFRESH` now refreshes the whole `PRICING.yaml` upstream (every row re-verified or marked `unverified_utc`, every provider under `sources:` covered, gated by the new read-only `table-freshness.mjs priced --since <date>`), and gains a downstream mode: in a project whose `.aai/` is not tracked (a fresh clone with no `.aai/` on disk first installs the AAI core for the run, uncommitted) it prices only the override ids the shipped table lacks, edits only the `pricing:` section of `docs/ai/project-config.yaml` and opens a pull request on `chore/project-prices-<YYYY-MM>`; it never merges and never edits `.aai/` beyond that uncommitted install.
- The UPGRADING note in `MODEL_ROUTING.yaml` no longer tells consumers to re-apply edits after an update. Example:

```yaml
routing_override@claude:
  Code Review: claude-sonnet-5-5
```

## [v2026.11.13] — feat(routing): routing-table freshness has an owner, CAT-21 reports a lapsed table, a stamp guard blocks a silent edit and the Claude routing bindings are refreshed

- Freshness marker: `.aai/system/MODEL_ROUTING.yaml` and `.aai/system/PRICING.yaml` each carry a `last_updated_utc` stamp and a cadence. `node .aai/scripts/table-freshness.mjs check` prints FRESH, LAPSED or INVALID per table; `AAI_TABLES_HORIZON_DAYS` overrides the horizon for one run.
- Doctor: new `CAT-21 Routing Tables` category, WARN-only (never FAIL), reports a lapsed or invalid table and names `/aai-update` as the remedy. It ships in the core profile with `table-freshness.mjs`, so a synced project's own doctor prints it.
- Stamp guard and routed check: `table-freshness.mjs stamp-guard --base <rev>` fails when a routed or priced line changed without a later stamp; `table-freshness.mjs routed --since <date>` fails when a routed id is unpriced, missing or verified before the date. MODEL_ROUTING.yaml carries the stamp in a new `routing_meta` block.
- Routine: `.aai/routines/ROUTING_REFRESH.routine.md` (extended profile) is the monthly refresh contract: primary vendor sources only, both tables and stamps together, the guard and pricing suites, a pull request, never a merge. Nothing instantiates it automatically; the owner command is in `docs/product/universal-routines.md`.
- First refresh (2026-11-13, primary vendor pages): claude now routes premium/standard/mechanical to claude-opus-5-5 ($4/$20 per 1M), claude-sonnet-5-5 ($2/$10) and claude-haiku-5-5 ($0.10/$0.50 up to 100k-token prompts). codex moves each bound id to the vendor's named replacement: gpt-6-sol ($2/$10, was gpt-5.3-codex), gpt-6.1-sol ($2/$10, was gpt-5) and gpt-6.1-terra ($1/$5, was gpt-5-mini); codex premium and standard now cost the same. gemini premium moves from the shut-down gemini-3-pro-preview to gemini-3.1-pro-preview ($2/$12); gemini mechanical/standard stay gemini-3-flash-preview. PRICING corrects claude-opus-5-5 (was $5/$25), claude-sonnet-5-5 and claude-sonnet-5 (were $3/$15) and adds claude-haiku-5-5, claude-fable-5-2, gpt-6.1-terra and gemini-3.1-pro-preview. Routed costs reported by metrics change accordingly.
- User guide: the new product page `docs/product/routing-table-freshness.md` (rolled into `docs/USER_GUIDE.md`) explains the stamp, the CAT-21 doctor line, the three `table-freshness.mjs` commands and their exit codes, and the monthly refresh. Keeping the tables current stays a central upstream job delivered by `/aai-update`; a consumer-owned override file is a planned follow-up.

## [v2026.11.13] — feat(effort): every dispatch carries a per-role effort tier, its token effect is recorded, and a deterministic evidence digest is measured in shadow

- Effort per role: `.aai/system/MODEL_ROUTING.yaml` now carries an effort row per role (high for Planning, Validation and Code Review, medium for Implementation, TDD Implementation and Remediation, low for the mechanical roles) and `orchestration-dispatch.mjs` emits `suggested_effort` plus a new `harness_effort`, the same tier translated for the running harness through `effort_params@<harness>` sections (Claude, Codex and Gemini; Cursor and unknown harnesses get null). The value `default` resolves null silently; any other value outside low, medium and high resolves null with one stderr NOTE. When `CLAUDE_CODE_EFFORT_LEVEL` is set under Claude the JSON names it as `effort_override` (never its value), because the harness applies it over any per-invocation effort. The loop, parallel and ship prompts tell the orchestrator to pass `harness_effort` to its Agent or spawn knob.
- Recorded fields: `state.mjs append-run` accepts `--requested-effort`, `--effort-applied`, `--cache-read` and `--cache-creation`, and `log-tick` gains `--cache-creation` (a negative cache count is refused); `metrics-flush.mjs` carries them into METRICS runs as `requested_effort`, `effort_applied`, `cache_read_tokens` and `cache_creation_tokens`, so a run that did not receive the effort is visible later.
- Report: `node .aai/scripts/metrics-report.mjs --by-effort [--split <YYYY-MM-DD>]` groups runs by requested effort (an `unset` row holds the history) and with `--split` prints Before, From and Delta tables; without `--by-effort` the output is unchanged. Whether the tiers lower tokens or only move them is read from this report after enough rides; nothing here claims a saving yet.
- Shadow digest: `.aai/scripts/evidence-digest.mjs run|score` computes a deterministic digest of a spec's AC, test, gate and sweep state, and VALIDATION records it after the round's sweep and before the verdict (`--record` appends one `evidence_digest` event). The `evidence_digest` dial in `docs/ai/docs-audit.yaml` is `off` in code, so a downstream project changes nothing until it opts in; this repository sets `shadow`. The digest does not count a spec's rows that are still `planned` while the spec is draft or implementing, nor a gate failing only on them. Promotion to `on` needs 20 clean digests paired with validation verdicts over 5 rides and no clean_fail (flagged digests never count), measured by `evidence-digest.mjs score`.

## [v2026.11.13] — fix(review): round-cap hardening, an unreadable ledger fails closed, one remediation is one round, the owner menu runs

- A round ledger that exists but cannot be read (a directory, a permission error) no longer counts as zero rounds. The consumers fail closed: `state.mjs reset-block` exits 5 with a `REFUSED review-round-cap: cannot read <path> (<CODE>)` line and writes nothing, a standing-a `append-event --event round_extension` exits 1 and appends nothing, `round-budget.mjs status` exits 1, `sweep-plan` answers `SWEEP full reason=events-unreadable`, and a Validation PASS is rejected with `E-SWEEP-OWED`. An absent ledger still counts 0.
- `state.mjs reset-block last_validation code_review` resets both failed blocks in one STATE write and counts one round (the second `round_reset` line carries `same_round`), so the one-call form can no longer half-reset at cap minus one (two separate single-block `reset-block` calls still can). Refused calls leave both blocks and the ledger untouched. Dispatch rules 10 and 12 now check the cap before the missing-reset case, so a Remediation run at the cap stops with `review_round_cap`.
- Option (2) of the owner menu is the runnable command `node .aai/scripts/append-event.mjs --event round_extension --ref <ref> --authority owner --reason <why>`; REMEDIATION and ORCHESTRATION name the one-call reset and the exit 5 stop.

## [v2026.11.12] — feat(review): a ride's re-check loop stops at a counted round cap and the full sweep is paid once

- The two-round cap is now counted, not remembered: `state.mjs reset-block` appends one `round_reset` line per block it changes and exits 5 with a `REFUSED review-round-cap` line and a three-option owner menu when the cap is met; orchestration dispatch rules 10 and 12 stop with `review_round_cap` and one `set-human-input` command instead of sending Remediation. Owner decision (a) is one `append-event --event round_extension --authority standing-a` per ride, an owner extension is one more line; `node .aai/scripts/round-budget.mjs status --ref <ref>` prints rounds, extensions, resets and sweeps from EVENTS.
- A Validation or Code Review FAIL needs a BLOCKING finding backed by a failing check (nonzero exit) or a reproduction file, otherwise `check-role-output.mjs` rejects it with `E-FAIL-UNBACKED`; an unbacked concern is NON-BLOCKING and goes to `follow-ups.mjs add`.
- `round-budget.mjs sweep-plan` answers full, reuse or not-applicable for the ride's one full skills sweep; test, docs, `.github/**` workflow and other text-only deltas reuse the recorded sweep, and a Validation PASS while a sweep is owed is rejected with `E-SWEEP-OWED`. Downstream projects without `tests/skills/test-framework.sh` get not-applicable with a NOTE.
- The canon prompts (VALIDATION c2, REMEDIATION, SKILL_CODE_REVIEW, SKILL_VERIFY, AGENTS rule 3) state the same rules and no longer demand an intermediate full sweep or a whole-suite re-run.
- Measured on the recorded ride 8 round history, replayed through the real CLIs: 5 resets and 3 sweeps (about 165 min) become 3 automatic resets, an owner menu at R2 and 1 sweep (about 55 min).

## [v2026.11.11] — fix(update): aai-update.ps1 no longer ends at its first git stderr line on Windows PowerShell 5.1

- On Windows PowerShell 5.1 the updater ran with `$ErrorActionPreference = 'Stop'` and redirected the output of its `git fetch`, `checkout` and `pull` (and of the clone attempts and `git status`) with `*> $null`; 5.1 turns any line a native command writes to stderr into a terminating `NativeCommandError`, so `/aai-update` from a local `-Repo` checkout without an `origin` exited 1 before syncing anything, where the bash twin exited 0. The same happened on pwsh 7.3+ when the caller had `$PSNativeCommandUseErrorActionPreference` on.
- Every git and gh call of `.aai/scripts/aai-update.ps1` that discards its output now goes through one best-effort helper that scopes `$ErrorActionPreference = 'Continue'` and `$PSNativeCommandUseErrorActionPreference = $false` inside itself, discards stderr and returns the exit code. The clone cascade and the post-sync `git status` decide by exit code; the canonical-repo guard decides on the origin URL it captured, so git stderr cannot change its answer. A non-git target and a failing clone (exit 3 with the `ERROR: could not fetch` line) behave as the bash twin does. With git missing from PATH, a local `-Repo` now syncs and a failing clone exits 3 with the ERROR line, as `aai-update.sh` does, instead of exiting 1.
- The install-parity harness no longer sets `GIT_REDIRECT_STDERR` for the ps1 update twin on 5.1 hosts and prints no 5.1 NOTE.

## [v2026.11.11] — refactor(hooks): the Claude hook gate decides in one Node module behind a bash pre-filter, and gates the Azure merge command

- `.aai/scripts/claude-hook-gate.sh` keeps its name, usage and the four gate names (the hooks overlay template is unchanged), but the commit, merge (lane path and gate 2b), state-dump and stop-nudge decisions now run in `.aai/scripts/hook-gate.mjs`; the deny texts are the old script's bytes, and a parity corpus of more than 60 payloads checks exit code and stderr against the previous script.
- DG-01, the Azure merge forms: `node .aai/scripts/platform.mjs merge ...` and `az repos pr update ... --status completed` were allowed without the operator marker. They now get the constitution article 7 deny; with `AAI_OPERATOR_MERGE=1` in the hook environment gate 2b checks the review sweep record for the `--pr` or `--id` number, and a command with no number is denied. A lane marker never unlocks an Azure form. Closes the P1 follow-up `fu-platform-adapter-hook-gate`.
- DG-02: with `pipefail` or `errexit` exported through `SHELLOPTS`, a merge or state-dump command followed by thousands of lines was allowed (an early-closing pipe reader under pipefail, an aborted script under errexit). The module decides on the whole command text with no pipe, so the decision no longer depends on shell options; the launcher also switches an inherited `errexit` and `ERR` trap (`SHELLOPTS`, `BASH_ENV`) off, so a deny stays exit 2 and a module that crashes with a status other than 0 or 2 still reaches the lane guard instead of ending the script with an allow. The module reads an empty `PATH` entry as the current directory when it looks for `gh`, as `command -v` did. DG-06: white space such as U+00A0 between the words of `gh pr merge` is denied under every locale (it was allowed under `LC_ALL=C`).
- DG-14, linear-time scans: a megabyte command made of one repeated shape (`git -a ` or `az repos pr update ` before `gh pr merge 5`, a commit or an Azure completion) took 51 s to 2 minutes to decide because the git and az command-shape patterns backtracked in quadratic time, and a hook that times out is an allow. The git shape is now one token scan, the Azure shape two simple patterns per segment, the trailing-newline trim is a loop (a newline run inside a command made it quadratic), the Azure numbers are read with a cursor, and each distinct merge target is looked up once; every decision is unchanged and a command just under the ceiling below is decided in under 2 s. One new deny: a command naming more than 16 distinct merge targets, counted as distinct PR numbers or names over the gh and Azure forms (another spacing of the same PR counts once).
- DG-15, a size ceiling: a command longer than 262144 characters (256 KiB) that could concern the merge, commit or state-dump gate (it holds the gate's words, found by linear substring checks) is denied before any scan, with a text that names the ceiling, with or without the operator marker. A new deny only, never an allow; a long command that cannot concern a gate is untouched. Put long text in a file that a short command reads.
- The launcher matches the payload byte-wise (`LC_ALL=C` for its own glob matches, the caller's `LC_ALL` put back, or unset, before node runs): under a UTF-8 locale the macOS bash 3.2 matched a 64 MiB merge command in 57 to 63 s, past the hook time limit (an allow), where it now takes 3 to 4 s; no decision changes and the module sees the caller's locale exactly.
- The launcher starts no Node process for a payload that cannot concern its gate (a case on the raw payload: `commit`, `merge` or `completed`, `dump`, a STATE.yaml for the nudge; any backslash-u escape always continues) and exactly one for a delegated payload. Measured on the reference host, interleaved against the old script (n=60): a pre-filtered command takes 5.5 to 5.8 ms p50 and 6.2 to 7.1 ms p95 instead of 35.0 to 36.2 ms p50, and a delegated one 32.2 to 33.3 ms p50 instead of 34.3 to 41.4 ms.
- DG-16, a crashed module denies a merge (owner decision, when in doubt deny): when the module ran and exited with neither 0 nor 2 (an exception, an out-of-memory kill, SIGKILL, a syntax error on an old node), the merge gate used to run the lane guard and otherwise allow the command. It now denies, with exit 2, a payload that holds `merge`, `completed` in any letter case or a backslash-u escape (the pre-filter's own test), with a text that says the gate could not decide, that the decision module crashed, that it refuses by constitution article 7, and that the operator fixes node or the module or runs the merge outside the agent. It applies with or without `AAI_OPERATOR_MERGE=1`, because the crashed module cannot run the sweep check; a lane marker keeps its own lane-guard text. A new deny only: the commit, state-dump and stop-nudge gates still fail open on a crash, and so do a missing node or module and every decision when the module exits 0 or 2.
- `.aai/scripts/claude-hook-gate.sh` and `.aai/scripts/hook-gate.mjs` are L3 protected surfaces (docs-audit.yaml and its template, WORKFLOW.md) and the module is a merge-policy guard path, so a lane merge of a PR touching it is refused.
- Code lines (non-blank, non-comment, `grep -cvE '^[[:space:]]*(#|$)'`): 341 before in the script, 63 after in the launcher (278 removed); the module, a JavaScript file, holds 504 (non-blank lines not starting with `//`).

## [v2026.11.11] — refactor(release): the whole aai-release command runs in one Node module; the release host calls run on the platform adapter

- `.aai/scripts/aai-release.sh` and `.aai/scripts/aai-release.ps1` stay, permanently, as thin launchers (7 and 25 code lines) of the new `.aai/scripts/aai-release.mjs`, which now holds the arguments, repository and CHANGELOG checks, version, remote hand-off, platform check, release-branch reuse, temporary worktree, `AAI_VERSION.md`, commit and cut report that both scripts used to carry twice. Names, modes, flags (`--version`, `--dry-run`, `--confirm`, `--yes`, `--no-remote`; `-Version`, `-DryRun`, `-Confirm`, `-Yes`, `-NoRemote`), the environment variables `AAI_RELEASE_DATE` and `AAI_RELEASE_NO_REMOTE` and the `Resume:` lines are unchanged. Code lines (non-blank, non-comment): 319 before over the two scripts (119 sh, 200 ps1), 32 after (7 sh, 25 ps1), 287 removed; the module holds 217 (JavaScript, non-blank lines not starting with `//`).
- The release host calls of `release-finish.mjs` (`gh auth status`, `repo view`, `pr list/view/create/edit/merge`, `api`, `run list`, `release view`, and the checks reader) now go through a new `release` group of the GitHub adapter in `.aai/scripts/lib/platform-adapter.mjs`, with exactly the command lines, options and refusal lines they had. A remote `--confirm` on a repository whose platform is Azure DevOps, recorded `unknown` or `none`, or whose `docs/ai/pr-config.yaml` record disagrees with the origin, now refuses before any host call, journal or push: `REFUSED: release-platform — the remote release finish runs on GitHub only (platform <p>); cut locally with --no-remote and open the release PR on your host`, or `REFUSED: platform-mismatch — recorded=<r> detected=<d>; re-record: node .aai/scripts/platform.mjs record --force`, exit 20 (DB-17, DB-18). The plan names the same two cases as a blocked publish path and no longer probes `gh` there (DB-15, DB-16). `--confirm --no-remote` cuts locally on every platform. An Azure release finish is tracked as `fu-release-azure-remote-finish`.
- Behaviour that changed and that a caller can see, identical on both launchers: a release branch that exists with unmerged commits exits 14 instead of 12 with the same line (DB-06; 12 stays the malformed-CHANGELOG code, and `.aai/SKILL_RELEASE.prompt.md` now documents exit 14 in place of the unused exit 16). A failing git step of the local cut prints `REFUSED: git-command — git <args>: <first stderr line>` and exits 20, with the temporary worktree removed (DB-07). An unknown argument prints `Unknown argument: <a>` and `Run with --help for usage.` on stderr only, exit 1 (DB-01); `-h` and `--help` print the usage on both launchers, exit 0 (DB-02); `--version=<v>` is accepted on both (DB-03); `--version` without a value, or followed by a flag, prints `REFUSED: --version needs a value.`, exit 1 (DB-04); a version that is not a valid tag and branch name prints `REFUSED: invalid version '<V>' — not a valid git tag or branch name.`, exit 1, before any git write, in every mode (DB-05). The cut report uses the em dash header and names the release SHA on the Remote line on both launchers, and `AAI_VERSION.md` is LF with a final newline on every engine (DB-08, DB-09, DB-11). Without Node, every mode prints the one missing-node line and exits 20, with no `Resume:` line (DB-12). The `cwd=` of the not-a-repository refusal is the process working directory (DB-13). SIGINT or SIGTERM during the local cut removes the temporary worktree, prints `REFUSED: interrupted (<SIG>) — the temporary worktree was removed.` and exits 130 or 143, also when the signal reaches the whole process group and kills the git child (DB-14, POSIX only; through `aai-release.sh` — under pwsh the PowerShell launcher's own exit on a group SIGINT is 0, as before, though the worktree is still removed). A repository with no origin and no `docs/ai/pr-config.yaml` record resolves to platform `none`: the plan now names it as a blocked publish path where it used to print no block, and a remote `--confirm` refuses `release-platform` where it used to refuse `github-command` (both exit 20; `--no-remote` is unaffected) (DB-20). `aai-release.ps1 -Version` with no value keeps PowerShell's own `Missing an argument for parameter 'Version'` error, exit 1: the parameter binder runs before the script, so the DB-04 line is not reachable there (DB-21).
- `aai-release.ps1` no longer defines `Invoke-NativeChecked`, `Invoke-Quiet` or `Select-CapturedValue`, sets no `$ErrorActionPreference = 'Stop'` and does not redirect the stderr of node, so a refusal keeps its exit code under Windows PowerShell 5.1 when a caller captures stderr (DB-19: dot-sourcing it defines nothing and runs nothing). The remote finish runs in the node process the launcher starts: `aai-release.sh` execs node, so ending it ends the release, as before; killing the PowerShell launcher leaves the node process running, as it did before.

## [v2026.11.11] — refactor(release): the CHANGELOG rollup and unlogged-PR check of aai-release run in one Node module

- `.aai/scripts/aai-release.sh` and `.aai/scripts/aai-release.ps1` keep their names, flags, environment variables and exit codes, but the CHANGELOG rollup, the tag check, the unlogged-PR audit call and the plan now run in one new module, `.aai/scripts/release-cut.mjs`, which rolls through the same transform the remote finish (`release-finish.mjs`) already uses. A plan, a local cut (`--confirm --no-remote`) and the remote finish now roll the same bytes; before, a plan could preview a release that `--confirm` refused or cut differently. Both scripts print `REFUSED: missing-node — Node.js 22 or later is required for /aai-release (https://nodejs.org/); nothing was changed.` on stderr and exit 20 when Node is missing from the plan or the local cut.
- Input the scripts used to accept as is is now refused at the plan, with exit 12 (the remote finish refuses the same headings and empty entries with exit 20): an entry heading with an empty title or an entry with a blank body exits 12, a file that is one entry heading line exits 12, and a file that is not valid UTF-8 exits 12 with `REFUSED: CHANGELOG.md is not valid UTF-8 — never guessing its encoding.` (DR-01, DR-02, DR-06, DR-07). Entries interleaved with an older section now move, in order, under the fresh `## [unreleased]` scaffold, ahead of every other section (DR-03). A CRLF file is rolled with every byte outside the rolled headings kept (the `.sh` refused it, the `.ps1` rewrote every line ending to LF) and a byte order mark is kept (the `.ps1` dropped it) (DR-04, DR-05). A file without a final newline stays without one on the plan and the cut (DR-08).
- Refusals are one `REFUSED:` line on stderr, with no bare `MALFORMED` or `ABSENT` token before it, and the em dash is used on both scripts (the `.ps1` printed an ASCII dash); the missing-notes refusal is one line joined with `; ` followed by the `Resume:` line (DR-09, DR-10, DR-17). A refusal on the base branch's CHANGELOG.md during the cut now exits 12 or 13 with the specific line instead of `rc=N` (DR-11).
- Plan output: the unlogged-PR block has one wording on both scripts (a count line, the PRs, an advice line), the preconditions come in the order tag, gh, NAMED, and `confirm will refuse until the NAMED missing release notes are resolved` is printed whenever PRs are named, also when another precondition blocks (DR-12, DR-13, DR-14). An audit failure now prints no plan line and returns the audit's exit code (DR-15). In the local cut the tag refusal (15) comes before the audit, so an audit failure no longer hides it (DR-16). Rolled headings are listed only at a line start, without a carriage return (DR-18). A plan no longer writes `.aai-release-changelog.*` into the repository (DR-19). The `.ps1` plan now reaches the success stream, so a caller that assigns the script's output captures it (DR-22).
- The CHANGELOG.md preamble now states the four conditions that the plan, `--dry-run` and the local cut refuse with exit 12: a bare `[unreleased]` scaffold with body text, other trailing text than the `— ` form, an entry whose title or body is empty, and a file that is not valid UTF-8 (the remote `--confirm` finish refuses the first three with exit 20 and does not check the encoding).
- Code lines (non-blank, non-comment, `grep -cvE '^[[:space:]]*(#|$)'`): 641 before over the two scripts (290 sh, 351 ps1), 319 after (119 sh, 200 ps1), 322 removed; the module, a JavaScript file, holds 178 (non-blank lines not starting with `//`; 193 by the `#` pattern, which counts its `//` comment lines). Slice (b), which moves the tag, publish and PR steps to the platform adapter and deletes the twins, is tracked as `fu-release-slice-b-delete-twins`.

## [v2026.11.11] — refactor(guards): retire the uncalled PowerShell pre-commit checks; the bash checks stop misfiring on large input

- `.aai/scripts/pre-commit-checks.ps1` is retired in this release. It now prints one retirement line on stderr naming `bash .aai/scripts/pre-commit-checks.sh`, ignores every argument, checks nothing and exits 1; the launcher is deleted in the next release (follow-up `fu-delete-retired-pre-commit-checks-ps1`). Breaking for downstream: a caller that wired the `.ps1` into its own tooling must switch to `bash .aai/scripts/pre-commit-checks.sh`; exit 1 is deliberate, so a secrets guard is never passed silently. No shipped AAI hook, installer or gate called the `.ps1`; the installed git hooks and the Claude hook gate already ran the `.sh`.
- Fixed: seven pipes in `.aai/scripts/pre-commit-checks.sh` (six into `grep -q`/`grep -qE`, one into `head -3`) closed their reader early, so under `set -o pipefail` the producer took SIGPIPE on a large input. They are now here-strings. Four checks could misfire, 3 of 3 runs each in the reproduction: CHECK 1 (TDD evidence) and CHECK 5 (validation report) silently decided "no active phase" instead of warning on a 384042-byte `STATE.yaml`; CHECK 6 (code review gate) printed nothing instead of its result on a 380 KB `code_review` block; CHECK 3 (debug statements) exited 141 on a staged file of 20000 `console.log` lines, so checks 4 to 9 never ran and the commit was refused. This repository's own `docs/ai/STATE.yaml` is 111876 bytes. Every message, exit code and check order is otherwise unchanged (seven small fixtures give the old script's stdout, stderr and exit code).
- The pipe-safe ratchet no longer defers `pre-commit-checks.sh`; `aai-hygiene-pack` test_128 gates it at zero like the other shipping scripts. The doc-numbering and tracked-ignored suites no longer run the `.ps1` as a twin; a new suite `aai-pre-commit-checks` and a Pester file cover the launcher (Windows PowerShell 5.1 and pwsh 7) and the large-input cases.
- Code lines (non-blank, non-comment, `grep -cvE '^[[:space:]]*(#|$)'`): `pre-commit-checks.ps1` 221 before (281 lines), 2 after (3 lines); `pre-commit-checks.sh` unchanged at 239 (323 lines), 7 lines edited. The two twin test cells (44 and 9 code lines) are removed.

## [v2026.11.11] — refactor(hooks): both hook installers write one shared set of hook bodies

- The four git hook bodies (the pre-commit guard block and index body, the reference-transaction guard and the pre-push close gate) now live once, as plain files in `.aai/templates/git-hooks/`; `install-pre-commit-hook.sh` and `install-pre-commit-hook.ps1` read them from their own location and write the same bytes. `--print` emits the template bytes. The templates ship in the core profile, and an install that finds one missing refuses by name (`ERROR: AAI hook template missing: <path>`, exit 1) before it writes any hook, and an index template without a second line refuses the same way (`ERROR: AAI hook template malformed (needs a first line and a second line): <path>`); the sh installer resolves its own directory with `CDPATH` cleared, so an exported `CDPATH` no longer breaks the install; `--uninstall` and `--decline-ref-guard` need no template.
- Fixed: a pre-commit hook written by the PowerShell installer piped the staged file names, the dial reads, the staged diff and the spec id into `grep -q` or `head -1` under `set -o pipefail`; on a large staged set (230940 bytes of names in the reproduction) the reader closed early, the producer took SIGPIPE and the hook exited 0 without regenerating `docs/INDEX.md`, 3 of 3 runs. The shared body uses here-strings at all five sites, as the sh installer did since PR #381.
- Every written hook is now LF-only, ASCII and ends with a final newline from either installer; the PowerShell installer used `Set-Content -NoNewline`, which left no final newline and encoded nine em dashes in the ANSI code page under Windows PowerShell 5.1. The two installers' hooks are byte-identical (cmp), and a template that arrives with CRLF is read with every CR removed.
- The reference-transaction refusal is one message for every shell: it gives the POSIX and the PowerShell form of the `AAI_GIT_WRITE=1` escape and both uninstall commands, because the hook fires for a ref update from any shell on the machine. The `AAI:REF-GUARD` line that `aai-doctor` CAT-17 probes is unchanged.
- Other changed bytes of the pre-commit hook: the AAI:INDEX-AUTOGEN header dash is `--`, the "Installed by" line of the three hooks names both installers, and the PowerShell copy's `NOTE (CHANGE-0009 D8)` comment joined the shared body. The guard block bytes are unchanged.
- A hook already installed keeps its old bytes, including the early-closing pipes of a PowerShell-written pre-commit hook, until `--force` (or `-Force`) re-installs it: a plain run leaves an AAI-managed hook alone by design, and refreshing a known old body in place is left to a later ride.
- Code lines (non-blank, non-comment): the sh installer 749 before, 547 after (1313 lines before, 1017 after); the PowerShell installer 749 before, 557 after (1097 lines before, 819 after); the four templates hold 317 lines together (the embedded bodies were 312 lines in the sh installer and 308 in the PowerShell one). Tests vendor an installer through `tests/skills/lib/vendor-hook-installer.sh`, and a new suite `aai-git-hook-templates` plus a Pester file cover both installers.

## [v2026.11.11] — refactor(scripts): the Cloudflare share script pair moves to one Node module

- `.aai/scripts/cloudflare-share.sh` and `.aai/scripts/cloudflare-share.ps1` are now thin launchers over `.aai/scripts/cloudflare-share.mjs` (the publishing behind `/aai-share`); the happy path is unchanged: same stdout lines, same history record location, same cleanup of `.cloudflare-publish`. The module ships under the `extended` profile like the launchers did.
- Error and usage lines now go to stderr (they went to stdout). Failure behaviours follow the spec's drift table: DR-01 a missing document prints the usage line and exits 1 without prompting (`-h`/`--help` print it on stdout, exit 0); DR-05 a failed conversion exits 1 and removes the publish directory; DR-06 a missing `wrangler` is checked before conversion and prints three stderr lines with exit 1; DR-08 outside a git repository the branch is the current directory name; DR-10 a non-zero `wrangler` exit is now a failure even when its output holds a pages.dev URL (nothing is recorded); DR-19 extra arguments are refused with the usage line.
- `size_kb` in the history record is now the byte sum of the published files divided by 1024 (DR-13), and the record is valid JSON with the fixed key order `timestamp`, `document`, `url`, `size_kb` even when the path holds a double quote or backslash (DR-14).
- Credentials are redacted in the echo of a failed deploy: `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_API_KEY` values are replaced with `[REDACTED]` on stderr.
- Fixed: on macOS the old `grep -oP` URL extraction failed (BSD grep has no `-P`) and the publish reported no URL; the module has no grep dependency.
- The launchers refuse with one stderr line and exit 1 when Node is not on PATH. The PowerShell launcher still rejects `-h`/`--help` and extra arguments as PowerShell binding errors rather than the module's usage line (follow-up `fu-cfshare-ps1-help-args`).
- Code lines (non-blank, non-comment): 98 before over the two launchers, 15 after (6 sh, 9 ps1); the module holds 148. Redaction hardening for escape sequences split mid-credential is tracked as `fu-cfshare-redact-escape-robust`.

## [v2026.11.11] — refactor(scripts): the shell loop runner is retired in favour of /aai-loop

- `.aai/scripts/autonomous-loop.sh` and `.aai/scripts/autonomous-loop.ps1` are retired in this release. Each now prints one retirement line naming `/aai-loop`, ignores every argument, changes nothing and exits 1; both launchers are deleted in the next release (follow-up `fu-delete-retired-shell-loop-runner`). Replacement: `/aai-loop` in an agent session; for an unattended ride with a declared run budget, `/aai-ship` with `unattended=true` and an existing intake.
- Breaking for downstream: a cron job, CI step or wrapper that calls either runner now fails with exit 1. No shipped AAI hook, launcher, routine or skill called them.
- `--propose-only` / `-ProposeOnly` (the dedicated branch plus a temporary pre-push hook that blocked pushes) has no replacement and is not ported: `/aai-loop` never merges, and `/aai-ship` with `unattended=true` refuses to start without a declared run budget.
- `--max-run-seconds` / `-MaxRunSeconds` (the runner's wall-clock cap) is not ported either: the run budget is tokens/USD only, so an unattended ride has no time limit.
- `AGENTS.md`, `SKILL_LOOP`, `BOOTSTRAP_DIFF`, `.aai/system/AUTONOMOUS_LOOP.md` section 8, the user guide, `README.md` and `docs/TECHNOLOGY.md` no longer tell anyone to run the runner. `loop-digest.mjs` stays: `/aai-loop` and `/aai-profile --last-run` use it.
- Code lines (non-blank, non-comment, `grep -cvE '^[[:space:]]*(#|$)'`): 793 before over the two scripts (409 sh, 384 ps1), 4 after (2 each). The shipped prompt corpus shrinks by 67 bytes.

## [v2026.11.11] — refactor(scripts): legacy migrations retired, migrate-state-to-local moves to Node

- `/aai-canonicalize`, the `aai-canonicalize` script and the `migrate-yaml-to-jsonl` script are retired in this release. Each now prints a deprecation notice and changes nothing; the notice launchers, the prompt and the skill wrappers are deleted in the next release. Replacement: none.
- `migrate-state-to-local` now runs on Node (Node is required, as for the other AAI scripts); the `.sh` and `.ps1` launchers only start it. It is safe for hostile file names (spaces, quotes, newlines, leading dashes) and for monorepo subdirectory targets, and it leaves the git index unchanged when git skips a planned path.
- Downstream, `aai-sync` prunes the retired `aai-canonicalize` skill wrappers from `.claude` and `.agents`.
- Behaviour changes of `migrate-state-to-local` (spec drift table, RFC-0017 phase 5): POSIX users gain 10 ignore entries, so the script now adds the same 16 as the PowerShell copy instead of 6 (M-1: validation, locks, hitl-channel, briefs, reports, friction, archive, two sidecars and `docs/INDEX.audit.md`); a failing `git rm` now stops with exit 1 and writes neither `.gitignore` nor `EVENTS.jsonl` instead of aborting mid-way or counting the file as untracked (M-3); hostile file names no longer reach a shell (M-2); the final line reads `Nothing to do - already migrated.` with an ASCII hyphen (M-6); the dry-run lines use `  [dry-run] git rm --cached <file>` and close with `Dry-run only. Re-run without the dry-run flag to apply.` (M-7, M-8); appended entries use CRLF when the existing `.gitignore` holds a CRLF, else LF (M-9). Node is a hard prerequisite (D-NODE): without it the launchers print a refusal with an install hint and exit 1.
- Code lines (non-blank, non-comment, `grep -cvE '^[[:space:]]*(#|$)'`, `//` for the module): 893 before over the six scripts, 183 after over the seven files (four retirement launchers at 2 each, the two migrate-state launchers at 6 and 10, the module at 159).

## [v2026.11.11] — test: the hygiene pack and the Windows fallback suite are split so their fixture halves are reused after an ordinary edit (reuse-split-corpus-cases)

- `aai-hygiene-pack` keeps its 66 fixture cases and `aai-win-fallback` its 27; the cases that read the git index or whole trees moved to two new suites, `aai-hygiene-corpus` (29 cases) and `aai-win-fallback-corpus` (5 cases). Every case runs in exactly one half, and the suite tests pin the partition. `aai-hygiene-corpus` joins the always-on CI core (five suites).
- Both fixture halves read a small fixed set of files, so a local rerun after an ordinary edit reuses them. Measured on the five-suite re-check: a median of about 106 s with reuse off against about 71 s with it on, for both a script edit and a document edit.
- Admission follows definition files: a manifest entry may list `sources`, and `lint --admit --changed-since` re-admits a suite when one of them changed, so an edit to a case in `test-aai-hygiene-pack.sh` or `test-aai-win-fallback.sh` also re-admits the corpus suite that sources it. `lint` fails on a missing `sources` path (follow-up `fu-admit-corpus-def-file-changed`).
- Known gap: TEST-3307 and TEST-3337 fail on a branch where local admission admits only other manifest suites; filed as `fu-admit-tests-red-on-other-suites`.

## [v2026.11.11] — feat: suite reuse survives the framework's own run-ledger append for index-reading suites (reuse-local-ledger-append)

- A local rerun with nothing edited is now reused for the suites that read the git index. The framework's own append to the tracked `docs/ai/tests/test-runs.jsonl` no longer makes them miss: for those suites the ledger is compared by the bytes it held when the passing run started, so appended lines are tolerated and any other change to it still misses. Suites that did not read the index compare the ledger exactly.
- `suite-reuse.mjs lint --admit` runs each index-reading suite once more at local admission with one non-JSON line appended to the ledger, and the suite must still pass (`ADMIT-PROBE ... appended ... PASS`). It catches a suite that parses the ledger strictly, not a lenient reader that skips unparsable lines, and it is not repeated on every run.

## [v2026.11.11] — feat: suite reuse keys on what a suite actually read (access-time trace of its checkout); 11 suites admitted (reuse-for-docs-reading-suites)

- Reuse of a suite's earlier pass now compares what the suite really read, found from file access times in its disposable checkout (bytes and executable bit of files read, replaced or deleted; HEAD and refs when it read `.git`; every file when it read the git index), instead of reading the suite's source text. Files outside the checkout or read without an access-time change, such as stat-only checks, are not compared.
- `suite-reuse.mjs lint --admit` is the new admission gate (it probes a read and an unread file and rejects a suite whose trace misses a read); only suites that pass it are declared in `tests/skills/suite-reuse.json`, which now lists 11. It replaces `lint --minimal-tree`, which is retired and now exits 2 with a pointer to `--admit`.
- Honest measurement: no saving yet. On eight suites only aai-ride-status was reused and wall time did not move (107 s off, 110 s on; 109 s and 121 s after a one-line edit); the five large suites read every tracked file, so any edit reruns them. Follow-ups `fu-reuse-split-corpus-cases` and `fu-reuse-local-ledger-append` would change that.

## [v2026.11.11] — refactor: aai-reap-tests runs on Node; .sh and .ps1 are thin launchers (node-first-reap-tests)

- `aai-reap-tests` now has one implementation, in one Node module; `aai-reap-tests.sh` and `.ps1` are thin launchers. The pair went from 787 to 274 lines.
- The launchers refuse with exit 1 when Node is absent.
- The WSL leg now requires Node inside the distro.
- Git Bash path matching is unchanged and stays fail-safe: a `/c/...` or `C:/...` workspace that does not match a node.exe command line reaps nothing, as before.

## [v2026.11.11] — feat: local test runs reuse a suite's earlier pass when its complete input identity is unchanged (precise-suite-evidence-reuse)

- `tests/skills/test-framework.sh` now reports a declared suite as REUSED, naming the earlier run and its log, instead of executing it, when the suite's input identity is unchanged: the bytes of the files it reads, relevant environment, arguments, runtime (Node, platform, CPU architecture, git and bash versions), runner policy and history. `AAI_SUITE_REUSE=0` turns it off.
- Only suites listed in `tests/skills/suite-reuse.json` qualify (three reuse today: aai-feedback-status, aai-pricing, aai-redact). `node .aai/scripts/suite-reuse.mjs lint --minimal-tree` is the admission gate; `explain <suite>` shows what a suite's identity covers.
- A reused suite is never counted as executed: the summary prints `Reused:` separately and the run ledger keeps `total` as the executed count. The full sweep before close, CI, main, nightly, release, TDD RED and mutation runs always execute. SKILL_VERIFY and VALIDATION state when a role may cite reused evidence.

## [v2026.11.11] — refactor: validate-skills and aai-live run on Node; pre-compact-save retired (node-first-small-pairs)

- `validate-skills` and `aai-live` now have one implementation each, in `.aai/scripts/validate-skills.mjs` and `.aai/scripts/aai-live.mjs`; the `.sh` and `.ps1` files are thin launchers with the same arguments and exit codes. The three pairs went from 481 to 158 lines.
- `validate-skills` follows the bash copy everywhere: a directory where a required file should be counts as missing, warnings print `WARN:` on stdout, and a missing target prints `ERROR: Target not found`.
- `aai-live`: `AAI_LIVE_OPENER` now works on Windows too, the default Windows opener is `explorer.exe`, and under `--watch` a stopped launcher (SIGINT or SIGTERM) also stops the generator.
- `pre-compact-save.sh` and `.ps1` are removed: no shipped install wired the PreCompact hook and nothing read its output. Existing installs keep their copy, since `aai-sync` preserves target-only scripts. `aai-doctor` CAT-09 now warns only when `.claude/settings.json` or `.claude/settings.local.json` names `pre-compact-save` and no copy of the script exists.

## [v2026.11.11] — feat: ride status view and resume without repeated effects (ride-status-and-resume)

- New `node .aai/scripts/ride-status.mjs` prints where the current ride stands in six lines (ride, current action, evidence, blocker, next decision, recorded decisions), or one JSON object with `--json`. The current action comes from the dispatcher itself. It writes nothing.
- `ride-status.mjs probe` reports whether the branch is pushed at its head, a pull request is open, the item is closed and metrics are flushed; it performs none of them. Its last line `resume: merge pr=<n> | pr_step5 ref=<slug> | loop | none` tells a resumed ride what to do next.
- `/aai-ship` with no argument now follows that line instead of always picking the next roadmap item: it continues a ride in progress, re-runs the pull request step (all gates included) for a closed ride whose branch or pull request is not out yet, stops at `/aai-merge <n>` when the pull request is open and pushed, and stops on a damaged state file. The pull request step skips a push or a create the probe reports done. The loop prints the status after its summary.

## [v2026.11.11] — fix: SKILLS.md lists every skill, CRLF Copilot overrides survive aai-sync, amendment signatures bind to merge time (provider-adapter-surfaces-closing-slice)

- `SKILLS.md` Quick Reference now lists all 42 skills; it was missing aai-factory-report, aai-live, aai-merge, aai-release and aai-roadmap. `node .aai/scripts/sync-harness-skills.mjs --check` (already run by the hygiene suite) fails on a skill with no row or a row with no skill, and `--write` fills missing rows from each skill's own description without touching existing rows.
- `aai-sync.sh` no longer loses a project's Copilot override block when `.github/copilot-instructions.md` has CRLF line endings; it reads the block as `aai-sync.ps1` always did.
- `spec-amend list` (and the `signs on merge:` line, `follow-ups`) no longer shows a contract amendment as signed by a merge that happened before the amendment was written. **Behaviour change:** in a shallow clone (`fetch-depth: 1`) no amendment reads signed by merge, including rides with a non-empty `links.pr` that read signed before; use full history (`fetch-depth: 0`) where the signed state matters. One existing record (`a90cdce977d5`, written after its ride merged) now reads unsigned until the owner classifies it.

## [v2026.11.11] — fix: watch-ci re-read refreshes workflow state; SKILL_PR names user-facing docs as shipped (watch-ci-reread-refresh-and-p3-cleanup)

- The shared required-check reader `.aai/scripts/lib/github-checks.mjs` (used by `watch-ci` and the release finish) now refreshes each workflow run's state on its snapshot-skew re-read instead of reusing the first read. A run cancelled between the two reads is judged like any other cancellation: superseded by a newer run of the same workflow and event it stays pending, otherwise the reader refuses (degraded) rather than reporting a failure it cannot prove; a run whose creation time, workflow or event changes between reads refuses. No path to a false pass was added. `SKILL_PR` step 3b now says user-facing docs (the list in `docs/product/release-notes-gate.md`) are shipped and only internal docs, tests and evidence are exempt, matching the release-notes gate.

## [v2026.11.11] — fix: superseded cancelled CI runs and user-facing docs in the release-notes gate (watch-ci-cancelled-runs-and-release-gate-docs)

- `watch-ci` and the release required-check read no longer report a failure from a workflow run that GitHub cancelled because a newer run of the same workflow and event started on the same head (for example after a PR body edit): the check stays pending until the newer run registers it, and refuses closed if the newer run completes without it. The fix is in the shared reader `.aai/scripts/lib/github-checks.mjs`. The release-notes gate now also counts the user guide, the product pages and the root files aai-sync installs as shipped (the exact list is in `docs/product/release-notes-gate.md`), so `aai-release` audits them and a pull request touching them needs notes or a `no-notes:` line; the CHANGELOG preamble and `docs/product/release-notes-gate.md` list them.

## [v2026.11.11] — test(ci): split always-on document-content checks from docs-audit engine regression (docs-audit-content-engine-split)

- A document-only pull request now runs the new always-on `aai-docs-content` suite (the 24 docs-audit cases that read the repository's own `docs/` corpus, 40.7 s median) instead of the whole `aai-docs-audit` suite (144.8 s median, Content ratio 0.28); `aai-docs-audit` runs when an audit input changes. Five `--gate`-only cases moved to `node:test` over `gateDoc` (Gate ratio 0.07). Measurement note: `docs/analysis/docs-audit-content-engine-split.md`; intake: `docs/issues/CHANGE-0235-docs-audit-content-engine-split.md`. No production code changed; RFC-0017 phase 2 is done.

## [v2026.11.11] — docs(hermes): AAI skills in Hermes Agent (hermes-agent-skill-discovery)

- Hermes Agent discovers the existing `.agents/skills` catalog of an extended AAI installation; no new installer or catalog. **Action required:** run `hermes skills trust /path/to/your-project` once per project and Hermes profile, then `/reload-skills` — without trust Hermes does not load the skills even after `/aai-update`. Verified on macOS with Hermes revision `bf0203a7`; setup in `docs/USER_GUIDE.md#hermes-agent`. Shipped in v2026.10.29 (#513) without a note; the release description was corrected.

## [v2026.10.29] — feat(usage): Codex usage reaches run accounting and the run-budget gate (codex-usage-missing-from-run-budgets)

- Adds a read-only Codex rollout-log adapter (`.aai/scripts/codex-usage.mjs` with `observe`, `attribute`, `budget`, `probe`, backed by `.aai/scripts/lib/codex-rollout.mjs`). It turns Codex's authoritative per-response usage records into exact `state.mjs append-run` and `log-tick` argument lists with provenance in the run note, and gives SKILL_LOOP step 2f a deterministic run-budget verdict with an explicit `token budget NOT enforced` state when the source is unreadable. `live-parsers/codex.mjs` now shares the CODEX_HOME lookup. No change to `state.mjs`, `metrics-flush.mjs` or the Claude capture path.

## [v2026.10.29] — feat(release): CHANGELOG dry-run on every PR (release-rollup-dry-run)

- PR skill-suite runs a read-only production rollup rehearsal across Node, shell and PowerShell CHANGELOG readers, and refuses report destinations inside Git metadata before any checkpoint write.

## [v2026.10.29] — fix: ignore superseded CI failures on the current head (current-head-ci-reader)

- CI watch and release required-check observations bind the current PR head and choose the newest run per check name and app identity from all API pages. An older cancelled or failed run cannot override a newer pending or successful run; moved heads, same-name foreign apps and ambiguous data refuse.

## [v2026.10.26] — feat(release): a failed release is repaired and finished under its own version (release-same-version-recovery)

- When the remote base has moved and the journal-bound release PR is still open, `/aai-release --version <v> --confirm` no longer
  refuses `base-moved`: it re-audits the new base, rebuilds the rollup on a commit whose only parent is the new base and force-updates
  the same release branch with a lease on the journaled head. The same PR is kept and gains a `Re-cut:` line. Guards refuse by name:
  `head-moved`, `identity` (PR closed), `tag-exists`, `base-rewritten`. A merged PR is never re-cut; a pending re-cut on a PR that
  was merged meanwhile is dropped and the merged head is published.
- A release preflight runs before every push of a release head: each tracked `tests/**/*.test.mjs` that reads `CHANGELOG` runs on the
  release commit, and a file that fails there but passes on the base refuses `release-preflight`, naming the file. This is the check
  that would have stopped release PR #504.
- No refusal, prompt or product doc tells the operator to cut a new `--version` for a release that can still be finished.

## [v2026.10.26] — fix(spec-amend): a directed merge signs a ride closed before its PR existed (implied-signing-without-links-pr)

- The merge-implied signature (SPEC-0226) required a PR number in the ride doc's `links.pr`, which the canonical `/aai-pr` flow never
  fills because `close-work-item.mjs` runs before `gh pr create`. Every directed merge therefore left its contract amendments unsigned
  (6 after PR #501, 4 after PR #502). Now, when the ride doc on the base ref is `done` and `links.pr` is empty, `spec-amend.mjs` reads
  the subject of the newest first-parent base commit that touched the doc and treats the ride as merged only when that subject ends in
  ` (#N)`. In a shallow clone (`git rev-parse --is-shallow-repository` not exactly `false`) it reads unmerged, so a partial history
  never implies a signature.
- The four PR #502 amendments are also signed explicitly from the owner's recorded merge direction.

## [v2026.10.26] — feat(shims): the six root instruction shims are generated from one registry (provider-adapter-registry-slice)

- `CLAUDE.md`, `AGENTS.md`, `CODEX.md`, `GEMINI.md`, `.github/copilot-instructions.md` and `.cursor/rules/aai.mdc` are rendered by
  `sync-harness-skills.mjs` from the new `shims:` section of `.aai/system/HARNESS_SKILLS.yaml` and the fragments in
  `.aai/system/HARNESS_SHIMS.md` (RFC-0017 phase 4). `--check` compares each rendered shim byte for byte with the file and prints
  `DIVERGE shim <path>` per difference; it runs in hygiene test_111 and the new `test-aai-harness-shims.sh` suite.
- Five shims keep their bytes. The Copilot shim drops its hand-kept list of 20 skills and points at the skill trees like `CODEX.md`
  and `GEMINI.md`.
- `aai-sync` (bash and PowerShell) replaces a project's Copilot shim whose extra text is an older shipped version (hashes in
  `.aai/system/COPILOT_SHIM_SHIPPED.list`) instead of keeping it as a project override, and installs the root `AGENTS.md` instead of
  deleting a project's own copy; a differing copy is named in the conflict advisory.
- `.gitattributes` pins the six shims and `HARNESS_SHIMS.md` to LF.
- `--write` and `--check` exit 2 before any write when a shim path, one of its parent directories or the shipped list is a symbolic
  link, a parent is not a directory or a shim is not a regular file.
- The six contract amendments of PR #501 are signed from the owner's recorded merge direction.

## [v2026.10.26] — feat(merge): the merge cleanup resolves its own friction (merge-cleanup-resolves-framework-friction)

- `/aai-merge` no longer hands raw refusals back to you. The cleanup engine sorts every refusal or stopped step into one of five
  outcomes with one table (`.aai/scripts/lib/merge-outcomes.mjs`) and prints an `OUTCOME <json>` line for each: fixed by the cleanup
  (archived first), kept (your uncommitted work, a main checkout on another branch or with its own commits, a staged roadmap change or
  a moved branch stay as they are, reported as `Kept:`, and the other steps finish), retried (apply only, at most twice in a row),
  a question with a recommended option (one menu; answers go back through `AAI_DECIDE` or `--decide`), or needs you (a `Needs you:`
  line with the exact action).
- New exit 6: the run reached the end and a decision is still owed. Exit 3 now carries an `OUTCOME` line; several cases that used to
  refuse with "nothing changed" now finish (the PR #485 roadmap clash and the PR #500 leftover draft replay to exit 0).
- The run ends with a plain report: `Merge:`, `Cleanup:`, `Kept:`, `Decision:` and `Needs you:` lines. `.aai/AGENTS.md` rule 2 states
  that the framework recovers its own friction before asking.
- Contract amendments on SPEC-0218, SPEC-0221, SPEC-0223 and this spec are signed by the owner's merge direction.

## [v2026.10.26] — feat(recheck): bind each judged re-check verdict to STATE (recheck-verdict-binding)

- A delta re-check round no longer reads the `check_verdict` stamps of `docs/ai/EVENTS.jsonl` to learn which round was judged. The
  `--confirm` tick now runs the new `state.mjs bind-check` (refused under any non-empty `AAI_ROLE`), which writes a `check_binding` block into
  the gitignored `docs/ai/STATE.yaml`: the head of the first dispatch, the verdict, the sha256 of each report and the `security_relevant`
  marker. `recheckMode` compares that block, so a stamp rewrite or a hand-appended stamp changes nothing it reads. Git reads run without
  inherited `GIT_*` variables and without replace objects, and `refs/replace/` or `info/grafts` gives `full`.
- A second STATE block, `check_sticky`, keeps one record per ref (the `security_relevant` flag and every spec path the ref was recorded with). Two commands
  write it: `state.mjs bind-check` (for the ref it binds) and `ride-handoff.mjs out` (it copies the origin entry of its ref into the worktree STATE). Both
  set the flag to the OR of the recorded and the given value and add paths; a bind over a record that has an item it cannot parse keeps that line as it was
  and merges two items of one ref to the highest flag. Replacing the `check_binding` block (a focus switch to another ref and back, a `git worktree move`),
  a metrics flush, `reset-block` and `check-state` contain no code that opens the record. `recheckMode` compares the entry for the ref in the STATE file of the
  tree being decided: it must exist (`sticky_record_absent:binding`), parse (`sticky_record_ambiguous`) and hold `security` other than `true`. The record is
  per STATE file, so a STATE file without a raised entry for the ref starts unraised and its first bind writes `security` false: a worktree STATE that
  `ride-handoff.mjs out` did not write, a STATE deleted and recreated in the same checkout, and the origin STATE after a worktree raised the flag (nothing
  carries a record back from a worktree). An edit of the record outside `state.mjs` is the residual below.
- Two more cases give `full` (owner decision 2026-10-24): a `security_relevant: false` line inside a fenced code block no longer counts as
  the report marker, and the ceremony level is the stricter of the spec the binding recorded and the spec STATE names now.
- `check-role-output.mjs` takes `--recheck-mode <delta|full>` and prints `RECHECK-ESCALATION` only for a delta round; the prompts say an
  escalated round merges nothing (`run none of its state_update_commands`).
- The delta re-check is now ON by default: a Validation or Code Review round that follows a judged round and whose delta is
  non-production runs on the slim payload when every comparison holds, and `AAI_RECHECK_MODE=full` turns it off for a run (any value
  other than unset, empty, blank or `delta` also gives `full`). Downstream impact: a repository without a `check_binding` block gives `first_round` and stays full, so a ride already in flight when
  `/aai-update` lands runs its first re-check round full; only a round that follows a round bound after the update can run on the slim payload.
- Residual: the comparisons read `docs/ai/STATE.yaml` and the bound report files as they are on disk, so an edit to either made outside
  `state.mjs` before the tick that binds or reads it, and a verdict the orchestrator itself records for the dispatched role with a new report,
  are taken as written; no shape outside the D5 table is claimed.

## [v2026.10.26] — feat(recheck): an opt-in slim payload for a re-check round with a non-production delta

- With `AAI_RECHECK_MODE=delta` set (the default then was full; the entry above turned it on), a Validation or Code Review round that follows an already-judged round can run
  on a slim payload (the contract, the new `.aai/RECHECK_DELTA.prompt.md` and a
  scope listing the base, the head, the changed paths and the prior reports)
  instead of the full role prompt and `LEARNED.md`, when the delta since that
  round touches only tests, specs, intakes, RFCs, analysis, product docs,
  reports and ledgers. The dispatch JSON carries a new `recheck` object;
  `canon.mjs build --recheck delta` builds the slim payload and refuses an
  ineligible tree with exit 11. Never at ceremony level 3, never for a
  production, protected or security-relevant delta, never on a first round. A
  checker that cannot judge the delta returns `needs_full_recheck` (never a human
  stop: `check-role-output.mjs` flags it and the tick re-runs full) and the full
  role runs. The `prompt_hash` of a delta dispatch covers only the layers the
  payload sends (the re-check prompt and the contract, not `LEARNED.md`). As shipped by this entry the mode was OPT-IN (it applied only when `AAI_RECHECK_MODE`
  normalised to `delta`); the entry above changes the default: unset, empty, blank and `delta` now enable it, and `full` and every other value give full with the
  reason `recheck_disabled`. It first shipped off because, with delta opted in, the `check_*`
  stamps in `EVENTS.jsonl` are not tamper-proof: any stamp rewrite that `ledger_rewritten` does
  not see (an uncommitted rewrite, one committed before the base, `commit --amend`, a rebase that
  drops it, a squash resolved to ours, `git replace` in any form, any history rewrite) and a hand-appended
  forged stamp can yield delta, and only the verdict-to-STATE binding
  (`fu-recheck-verdict-not-bound-to-check`) closes that. `append-event.mjs` refuses the
  two stamp events under `AAI_ROLE`, and a delta is refused with
  `ledger_rewritten` unless `EVENTS.jsonl` is append-only across the range (it compares only the base and HEAD
  blobs, the live file and the commits of `base..HEAD`) and with `merge_in_range` when
  `base..HEAD` holds a merge commit (only merges still visible there). The verdict base is the head the
  checker was handed, the stricter of the base and live spec level decides, a
  prior report that existed at the base is read from the base, and gate inputs
  under `tests/` (suite map, weights, baselines, ratchets, the diet ledger)
  count as production. A delta dispatch carries `recheck.fallback`, the full
  identity to record when canon refuses. Per dispatch the payload is 11.4 KB
  instead of 32.7 KB (Code Review) or 45.5 KB (Validation); the token effect is
  not measured yet.
- Downstream impact as delivered here (the entry above turned the default on): delta re-check was available with
  `AAI_RECHECK_MODE=delta` and every re-check round stayed full by default. The full Code Review and Validation reports now carry one
  `security_relevant: true` or `security_relevant: false` line, and the dispatch
  tick appends two new EVENTS types, `check_dispatched` and `check_verdict`.

## [v2026.10.26] — refactor(expert-fetch): one Node module owns the expert prompt fetcher

- The expert prompt fetcher is now one Node module,
  `.aai/scripts/expert-fetch.mjs`; `expert-fetch.sh` and `expert-fetch.ps1` are
  thin launchers (the pair went from 444 to 230 lines). Third and last slice of
  RFC-0017 phase 3, which is now done; the RFC lists the 15 paired scripts that
  stay and where each goes. Visible changes:
  - D-1: an expert in a blocked category is refused (exit 1) on every platform,
    and `gh` is never called. The Bash copy did not apply the check at all. The
    list is read fail-closed: a `blocked_categories:` heading with no readable
    item refuses every fetch. `--body` applies the same check.
  - D-2: fetching works on macOS (the Bash copy failed after the network call
    on BSD `sed -i`).
  - D-4: `max_prompt_bytes` counts UTF-8 bytes on both platforms.
  - D-7: an unknown key exits 2 on both platforms (the PowerShell copy exited
    1).
  - D-18: without Node, or without `expert-fetch.mjs`, each launcher prints
    `ERROR: expert-fetch needs node (expert-fetch.mjs unavailable)` and exits 1.
  - D-22: `--body` refuses an argument that is not a plain registry key, such
    as `../x`.

## [v2026.10.26] — refactor(triage): one Node module owns the L1 triage snapshot

- The L1 triage snapshot is now one Node module, `.aai/scripts/triage.mjs`;
  `triage.sh` and `triage.ps1` are thin launchers (the pair went from 140 to
  129 lines). Second slice of RFC-0017 phase 3. Visible changes:
  - D-1: the report header and the state-absent separator use an ASCII hyphen
    on both platforms (the Bash copy printed an em dash).
  - D-4: the docs-audit verdict and mode markers are matched case-sensitively
    on both platforms, as docs-audit prints them (the PowerShell copy matched
    any case and could report NEEDS-ATTENTION and exit 1 under `-Check`).
  - D-8: without Node, or without `triage.mjs`, each launcher prints only
    `### Triage verdict: UNKNOWN (node or triage.mjs unavailable)` and exits 0,
    also under `--check`; the old copies printed a CLEAN report over a skipped
    docs-audit.
  - D-14: `--check` is honoured in any argument position, so
    `triage.sh x --check` and an in-session `& triage.ps1 --check` now gate
    (exit 1 on a finding) where they used to exit 0.

## [v2026.10.26] — refactor(live): one Node module owns the live-status spool

- The live-status spool writer is now one Node module,
  `.aai/scripts/live-spool.mjs`; `live-spool.sh` and `live-spool.ps1` are thin
  launchers (the pair went from 133 to 116 lines). First slice of RFC-0017
  phase 3. Behaviour changes, all toward the old Bash copy: timestamps have 3
  fractional digits on Windows too, an array or scalar payload writes no
  line, a leading UTF-8 BOM on the payload is ignored (a .NET Framework stdin
  writer, such as the Windows PowerShell 5.1 Pester harness, adds one), and a host without Node writes no spool line (the statusline still
  prints `(aai-live tap active)`). If Node is present but the module is
  missing or broken, the launchers fall back the same way and always exit 0.

## [v2026.10.26] — ci: Node 24 baseline and a published Node floor

- CI runs on Node 24 (Node 20, end-of-life, is gone from every workflow). The
  `self-hosting-smoke` job also runs a short Node 22 compatibility step, with
  no extra runner. docs/TECHNOLOGY.md now states the floor: Node 24 baseline,
  Node 22 minimum downstream, Node 20 unsupported.
- `/aai-doctor` reports a new advisory `CAT-20 Node Runtime` WARN when Node
  is below 22; it never fails and is silent on Node 22 or newer.

## [v2026.10.26] — perf: share real-corpus work across the always-on docs-audit suite

- The docs-audit suite runs each distinct full real-corpus audit once and the
  real index pair once, shards the history oracle across worker threads and
  moves the closeout cases to `node:test`; ordinary local median 116.5 s to
  79.3 s. Every assertion is kept; production code is unchanged.
- A stale committed `docs/INDEX.md` now fails the staleness check in suite
  order (a prior arm used to leave a regenerated index behind).

## [v2026.10.26] — feat: hand one ride's STATE to its worktree and reconcile after merge

- New `.aai/scripts/ride-handoff.mjs out` moves only the ride's own focus,
  work item, agent runs and verdict blocks (plus untracked drafts) into a
  fresh worktree STATE, archiving first and resuming after interruption; a
  whole-STATE copy no longer leaks other rides' runs into the worktree flush.
- `ride-handoff.mjs reconcile` and a new `reconcile-origin` merge-cleanup step
  clear the merged ride's stale focus from the main checkout, removing runs
  only when the METRICS ledger already holds them (otherwise retained).
- `/aai-worktree` and `/aai-ship` name the handoff for a worktree decided
  after Planning.

## [v2026.10.26] — perf: load only standing lessons into every role prompt

- Lessons whose guard already ships, or that are resolved, move verbatim from
  `docs/knowledge/LEARNED.md` to `docs/knowledge/history/LEARNED-HISTORY.md`;
  every role prompt shrinks by about 14 KB (Validation about 24% smaller).
- A new `learned-standing` lint keeps such lessons out of the always-loaded
  file; replay also searches the history file. Downstream projects are
  unaffected: sync never seeds `history/`, and an unsplit LEARNED.md loads as
  before.

## [v2026.10.26] — ci: reuse proven source checks on body-only PR edits

- Require same-head, base, checkout, workflow and complete successful attempt
  evidence before skipping unchanged skill, Windows and smoke jobs on a
  body-only edit. Unknown evidence falls back to normal source validation.
- Keep release notes, tracked-ignored and the required skill aggregate current
  on every edit; the aggregate fails when the current body violates notes rules.
- Local regression evidence is prepared; hosted H1/H2 source and repeated
  body-edit runs remain required before delivery.

## [v2026.10.26] — ci: conditionally shard selected skill suites

- Plan one or two four-worker selected runners from measured suite weights,
  expanding only when the conservative wall-time and runner-budget thresholds
  are met; missing or invalid weights retain one runner.
- Independently check selected membership and runnable shards before each
  framework invocation, and require the active selected path to pass the
  existing aggregate gate. Full-mode and carry-forward anchors stay scoped
  to their previous paths.
- Five paired local runs of one fixed nine-suite set measured a 38.086% lower
  median wall time with two runners and 17.894% more total runner time; hosted
  selected and full/platform checks remain pending before merge-readiness.

## [v2026.10.26] — ci: schedule selected suites longest first

- Refresh all 109 suite weights from five successful full CI observations,
  explicitly using a maximum-weight fallback for skipped `aai-state`.
- Order the existing selected set longest first on one runner with four workers;
  validate names before dispatch and preserve membership when weights fail.
- Configure cancellation of superseded read-only checks for the same PR. Hosted
  cancellation and candidate full/platform regression remain pre-merge checks.

## [v2026.10.26] — fix(intake): ask the closing questions as one menu

- Interactive intake now ends with ONE closing menu, before it reports completion, asking both how many minutes the intake took and how to implement it (GitHub #480). Agents use the harness's question tool (AskUserQuestion, request_user_input, Gemini equivalent) or a numbered text menu; an empty answer keeps the defaults. `/aai-ship` still skips it.

## [v2026.10.26] — fix(gates): main red after #482 — Cursor model id pricing and product-doc close check

- `PRICING.yaml` gains a null-priced `cursor-grok-4.6` key (per its own on_unknown_model rule) now that a run of that Cursor model is in METRICS history; the pricing test allows an omitted family a key only once it is in history, and only null-priced.
- `close-reconcile.mjs` no longer treats an updated `docs/product/` capability doc as an unclosed work item (close-work-item never closes product docs, so the check could not be satisfied).

## [v2026.10.26] — fix(sync): remove retired template skill wrappers downstream

- `aai-sync.sh` and `aai-sync.ps1` now remove a `.claude/skills/` or `.agents/skills/` entry that is a retired template wrapper (for example `aai-decapod`), which previously stayed in the skill menu and answered "SKILL_<NAME> not found".
- Only an `aai-*` single-file shim whose prompt the source no longer ships is removed, compared byte-exactly in both engines; project skills, hand-edited wrappers and anything unusual are kept. Each removal prints `CLEAN removed retired skill wrapper: <path>`.

## [v2026.10.18] — fix(release): finish in one run, awaiting every required context and reporting policy holds as pending

- `/aai-release --confirm` no longer merges before every required status check has reported: the engine reads the base branch's required contexts (classic protection and rulesets, read access only), waits bounded until each has passed, and degrades with a named `- Required contexts:` line when a source is unreadable.
- GitHub's "base branch policy prohibits the merge" refusal now ends as `PENDING: merge-policy` (exit 8, resumable) instead of a generic `github-command` refusal.
- The final base sync passes `AAI_GIT_WRITE=1` to its single `git update-ref --stdin` transaction only, so the ref-guard hook no longer stops a confirmed release after merge.
- A closed release PR now refuses with the PR number and the remedy.
- Traceability: release-one-shot-finish / spec-release-one-shot-finish; closes fu-release-required-contexts-unreported.

## [v2026.10.17.3] — fix(release): roll the CHANGELOG byte-exactly and resume only on exact bytes

- The release finish read the base CHANGELOG through a trimming helper, so a rolled file lost its final newline, a leading BOM and its CRLF line endings, which failed the CI released-region guard (EOF state differs) on the release PR. The base is now read as exact bytes: the rollup keeps the BOM, each line's own ending and the presence or absence of the final newline, and the inserted scaffold lines follow the first heading's line ending.
- Resume now adopts a prepared release branch only when its CHANGELOG blob equals the journal content byte for byte, and refuses (`identity`) a journal without a PR whose content differs from the rollup of the exact base blob at its recorded base, so a journal written by the earlier engine is not resumed.
- Traceability: release-changelog-eol / spec-release-changelog-eol.

## [v2026.10.17.3] — fix(release): wait a bounded grace for required checks to register

- The release finish re-reads required checks before the empty refusal for `AAI_RELEASE_CHECKS_GRACE_SECONDS` (default 60), so the first `/aai-release --confirm` no longer refuses when GitHub has not registered checks yet; it recognizes an empty list and gh's exit-1 "no (required) checks reported" shape, and still refuses `required-checks` after the grace. Failed or skipped checks refuse at once and the post-watch read stays strict.
- Traceability: release-checks-registration-grace / spec-release-checks-registration-grace.

## [v2026.10.17.3] — feat(release): finish a confirmed release with safe resume

- Confirmation audits the authoritative remote base before preparing its bound release PR, waits for required checks, merges that head, and verifies CI publication of every rolled notes section before leased cleanup and safe base synchronization.
- A durable version-specific journal resumes missing steps while identity or observed base changes refuse conservatively. The final base observation and GitHub merge still have an external race; offline cuts and repositories without the publication workflow keep their explicit compatibility skips.
- Native output must contain the required SHA or URL before reuse.
- The audit also classifies commits without a PR number by their changed paths (covered by notes the commit added or a `no-notes:` line in its message); CI waiting considers required checks only; a PR parked in a merge queue ends with a named `PENDING: merge-queue` (exit 8) and the resume command instead of a refusal; an exited-but-unreaped worker no longer reads as a live base-sync owner.
- Traceability: release-command-finish / spec-release-command-finish.

## [v2026.10.17] — feat(platform): bootstrap records the git platform and /aai-merge works on Azure DevOps (git-platform-detected-at-bootstrap)

- `aai-bootstrap` records `platform: github|azure|unknown|none` in `docs/ai/pr-config.yaml` (via the new `.aai/scripts/platform.mjs record`) and reports whether the host's CLI is signed in. An existing value is never overwritten silently; `record --force` replaces it.
- `/aai-merge` goes through one platform adapter (`.aai/scripts/lib/platform-adapter.mjs`). On Azure DevOps the preflight, the directed merge (`platform.mjs merge`, head checked before and after completion, exit 5 `head_race_lost`) and the cleanup run without any `gh` call. Fixes goodwind-cz/aai#468.
- A recorded platform that no longer matches `origin` refuses `platform_mismatch` before any write; a recorded `unknown`/`none` refuses `platform_generic`. Projects with no recorded platform keep today's behaviour.
- On Windows the Azure CLI runs through `cmd.exe` with a strict argument allow-list and without searching the checkout for `az`.
- Not yet moved to the adapter: CI watching, merge lanes, PR preflight, close ceremony, release and the merge hook (tracked as follow-ups).

## [v2026.10.17] — fix: ignore cosmetic replacements when checking release notes

- Trailing spaces/tabs and LF/CRLF-only edits to existing notes no longer satisfy the shipped-change gate. New words, new notes and interior inline-code spacing still count as content changes.
- Traceability: notes-content-and-merged-links / spec-notes-content-and-merged-links.

## [v2026.10.17] — feat(pr): shipped changes need new notes or an explicit exemption (release-notes-gate)

- A pull request that changes a shipped surface must add a nonempty rollable `## [unreleased]` entry, or carry `no-notes: <reason>` in the PR body. Docs, tests, and evidence-only diffs are exempt.
- `/aai-pr` runs the same check on the staged patch and the final proposed body. CI runs it on the pull request range and body. The body is data and is never executed.
- The pull request range is the patch since the merge base. A later commit on the base is not part of the pull request, and a note removed on the base does not count as a note the pull request added.
- After the commit, the check uses that same range on the body that will be submitted, including its Lane section. Re-running the staged check against an empty index is not that check.
- Ignore headings and note text hidden inside HTML comments, including comments that start outside the active entry; visible notes after a closing comment and literal delimiters inside matching inline-code spans remain valid (SPEC-0229).
- Traceability: release-notes-gate, CHANGE-0211, SPEC-0229.

## [v2026.10.12] — chore(release): a release is a PR, and CI tags and publishes it after the merge (release-tagged-by-ci-after-merge)

- `/aai-release --confirm` builds the release commit on `chore/release-<version>` in its own temporary worktree from the target branch on origin (`origin/main` here), pushes that branch and opens a release PR. With `--no-remote` it stops after the local release branch, without push or PR. The caller's checkout is never touched, so a detached HEAD or a dirty main checkout no longer matters.
- The script no longer pushes to the target branch, creates a local tag or calls `gh release create`. The protected-branch fallback, the pre-cut reset and exits 17 and 18 are gone.
- `.github/workflows/release.yml` also runs on a push to `main`. For a `chore(release): <version>` commit it creates the annotated tag on the merge commit and publishes the GitHub release from that version's CHANGELOG sections. Re-runs are idempotent. Downstream projects without this workflow tag and publish after the merge, or vendor `release.yml`.
- The golden-flow coupling and its release-time warning are dropped. The missing-notes check now recognises `(#N)`, `#N` and `goodwind-cz/aai#N`.
- Traceability: DEBT-0015 / SPEC-0228, goodwind-cz/aai#462.

## [v2026.10.12] — chore(pr): the PR ceremony stops adding commits after the content commit (pr-ceremony-fewer-commits)

- `close-work-item.mjs` closes once, without the `--pr TBD|NONE` sentinel or the separate `--stamp-pr` commit.
- `pr_sweep` records are no longer committed. The merge preflight inspects the PR's live review threads instead, and `lane-gate` no longer requires a committed sweep record. This also removes the stale-head rule that a later ledger commit used to trip.
- `docs/INDEX.md` no longer carries a clock line, so a commit never dirties it on its own.
- `close-before-push-guard.mjs` is deleted (`nothing-left-behind` already covers it).
- Traceability: DEBT-0014 / SPEC-0227, goodwind-cz/aai#461.

## [v2026.10.12] — chore(spec-amend): a contract amendment is signed by the merge of its ride (amendment-signoff-implied-by-merge)

- `spec-amend.mjs` folds a contract amendment as signed at read time when its ride's doc is `done` and its PR is merged into the base. No overlay record is written after the merge.
- `/aai-merge` no longer writes `directed_merge` or signature records into the main checkout, so it leaves no uncommitted `decisions.jsonl` lines behind. The `sign-amendments` step, `sign-merged` and the preflight "signs on merge" lines are removed.
- Existing signature overlays stay valid; nothing is rewritten.
- Traceability: DEBT-0013 / SPEC-0226, goodwind-cz/aai#460.

## [v2026.10.12] — chore(merge-cleanup): delete dead cleanup steps, consolidate branch deletion, and prune redundant gates (merge-cleanup-dead-steps)

- Deleted 4 unexercised steps (`archive-drafts`, `state`, `index-audit`, `reexec`) from `.aai/scripts/merge-cleanup.mjs` execution pipeline.
- Consolidated branch deletion into a single `delete-branch` step that removes the local branch and deletes the remote branch by lease.
- Pruned redundant preflight check gates (`checks_failing`, `not_mergeable`) delegated to GitHub branch protection and `--match-head-commit`.
- Narrowed `archive-runtime` to copy only `worktree:docs/ai/STATE.yaml`, eliminating copying of large gitignored runtime evidence directories.
- Streamlined report generation to output exclusively to stdout without writing duplicate markdown reports to disk.
- Historical journal reader tolerates obsolete step IDs without failure or regression.
- Codebase reduced by 280 lines in `merge-cleanup.mjs` with full test suite passing 100% green.
- Traceability: DEBT-0012 / SPEC-0225 (`merge-cleanup-dead-steps`), goodwind-cz/aai#459.

## [v2026.10.11] — fix: a closed ride with no flushable telemetry no longer wedges the focus (done-work-item-stays-in-current-focus)

- `metrics-flush.mjs --release <ref>` is the sanctioned exit for a closed ride with no flushable telemetry: one `work_item_released` event (`telemetry: absent`), no fabricated METRICS line, the focus released, and only the ref's own validation and review blocks reset. It refuses an incomplete close (no committed close event, a close superseded by a reopen, an item not done, recorded runs, or a fail verdict it does not own) before any write.
- Rule 4b of `orchestration-dispatch.mjs` no longer dispatches a Metrics Flush that cannot act: a zero-run closed focus returns `needs_llm` with the command that releases it (`--release`, or `state.mjs clear-focus` when no work item exists), and a reopened close never reaches rule 4b.
- `metrics-flush.mjs --ref <ref>` on a non-candidate ref exits 1 naming why, instead of an empty-success `flush: []`.

## [v2026.10.11] — fix: /aai-merge cleans up the ride's own leftovers instead of refusing (merge-cleanup-ride-leftovers)

- A main-checkout `roadmap.yaml` change that touches only the merged ride's own entry (written by `/aai-ship`'s ship-append) is archived and the merged file taken, instead of `REFUSE overlap`. Any other local roadmap change still refuses.
- A ride worktree that differs from its HEAD only by lines appended to append-only ledgers (`test-runs.jsonl`, `EVENTS.jsonl`, `decisions.jsonl`) no longer refuses `worktree_dirty`. The lines move byte-exact to the main checkout's ledgers through a journaled append intent, are archived, and the worktree is removed. Any other edit still refuses.
- When the merged pull request changes `merge-cleanup.mjs` itself, apply re-executes the new engine once after the base sync, so its new steps run in the same invocation. A failing child stops with `STOPPED reexec_child_exit_<n|signal>` (exit 4).

## [v2026.10.11] — feat: /aai-merge deletes the merged remote branch itself, and its block passes the agent's safety check (merge-cleanup-delete-remote-branch)

- `merge-cleanup.mjs apply` gains a `delete-remote-branch` step: it deletes the merged pull request's head branch on origin by compare-and-swap (`--force-with-lease` against the merged head), so the owner no longer runs `git push origin --delete` by hand.
- The branch is kept, with a named reason on a `remaining:` line, when it moved after the merge, came from a fork, is the base or default branch, has another open pull request based on it or opened from it, is refused by the server, or cannot be read. A kept branch never stops the rest of the cleanup, and a re-run is idempotent.
- The branch is also kept (`remote_unknown`) when the push URL of `origin` differs from its fetch URL (`remote.origin.pushurl`, `pushInsteadOf`) or either side lists more than one URL, because the proofs read the fetch repository while the deletion pushes to the push URL.
- SKILL_MERGE: run the cleanup block as the command itself, never through `bash -c`, `sh -c` or `eval`. The PowerShell block clears `AAI_GIT_WRITE` with `$env:AAI_GIT_WRITE = $null`. Neither block contains a removal command.

## [v2026.10.11] — fix: /aai-merge cleans up a ride worktree with submodules, and never by hand (merge-cleanup-submodule-worktree)

- `/aai-merge` cleanup used to stop at `remove-worktree` for every ride worktree with initialized git submodules: git refuses a plain `git worktree remove` for them, even when they are clean. In a downstream project the agent then finished the step by hand with `git worktree remove --force`. That deletes the submodules' git directories, including commits never pushed.
- The engine now removes such a worktree itself, but only after proving that every submodule, nested ones included, is clean, has a remote, has its HEAD, local branches and local tags on that remote, and has no stash. It proves this before any write (`plan`/`apply` exit 3) and again right before the removal (exit 4). Reasons: `submodule_dirty`, `submodule_unpushed`, `submodule_stash`, `submodule_no_remote`, `submodule_unverifiable`, each naming the submodule path. The main checkout's submodule configuration is left untouched.
- Ignored single files inside a submodule are archived under `worktree-submodules/` first. Wholly ignored directories are removed but named in the plan, the report and `removed.jsonl`. Each submodule's local tags are archived there too (`.aai-submodule-tags/tags.txt` plus the raw object of every annotated tag, restore commands in SPEC-0221 D4b), so a tag that exists only locally is not lost with the submodule's git directory.
- Preflight prints `cleanup blocked: <reason> <detail>` before the merge command (`cleanup_blockers` in `--json`) and still lets you merge.
- `SKILL_MERGE`: on exit 3 or 4 the agent relays the line verbatim and stops; it never finishes a step by hand.
- Refs: ISSUE-0097 / SPEC-0221.

## [v2026.10.11] — feat: your /aai-merge direction signs the ride's contract amendments (merge-direction-signs-amendments)

- `/aai-merge` preflight lists every unsigned contract-class amendment of the ride under `signs on merge:` before it prints the merge command, so the merge direction is informed. After the merge, `apply` signs exactly those records through `spec-amend classify --record` and closes the `fu-amend-*` trackers they fully discharge. Its authority is the human `directed_merge` for that PR and head, carrying your verbatim words.
- No human direction for that PR and head, as with a lane or autonomous merge, means nothing is signed. Measurement records, already-signed records, unclassified records and other rides' records are never touched. A re-run or a run resumed after a crash appends nothing twice.
- New `merge-cleanup.mjs sign-merged --authority-ts <ts>` signs the backlog of already-merged rides, but only on an explicit owner `hitl_decision` (a single PR's merge direction is refused). It cites each ride's merge commit. Used once, on the owner's answer of 2026-10-10: 202 records signed and 34 trackers closed. Two trackers stay open: one ride is unmerged, and one belongs to another session's in-flight work.
- The canon (ROLE_COMMON, SKILL_MERGE, SKILL_SHIP, SKILL_PR, AUTONOMOUS_LOOP) no longer asks for a separate signature menu before the merge. The merge direction is the signature.
- Refs: CHANGE-0208 / SPEC-0220.

## [v2026.10.10.2] — fix: spec-amend classify can sign one record of a same-timestamp amendment pair (classify-same-ts-pair)

- Every spec_amendment record now has a 12-hex record key (sha256 of the record); `spec-amend list --json` shows it as `record_key`. `classify --record <key>` writes an overlay addressed to exactly that record, so an owner signature can land on a contract record even when a measurement record shares its `(ts, ref_id)`.
- A shared pair without `--record` is still refused as ambiguous, now with one `record=` line per candidate and the runnable `--record` form. Every overlay already on the ledger folds exactly as before (checked against the cf39c58f engine on the live ledger).
- `add` and `restamp` stay fail-open on a same-second collision, prove the record they actually wrote, and print its `--record` key. Printed `list --strict` remedies add `--record` only for a shared pair.
- Used once: the PR #448 contract amendment of 2026-10-10T11:35:07Z now reads signed (the owner's "Podepsat" at the merge checkpoint).
- Known limit: an older spec-amend engine reading this ledger cannot see record-addressed overlays, so its `list --strict` reports that record as unsigned and untracked. Update the AAI layer rather than mixing versions.
- Refs: CHANGE-0207 / SPEC-0219.

## [v2026.10.10.2] — feat: /aai-merge merges the PR you name and cleans up after it (directed-merge-and-post-merge-cleanup)

- New `/aai-merge <PR>` skill (all four skill trees) over a deterministic engine, `.aai/scripts/merge-cleanup.mjs`. On an open PR it runs the read-only gates (state, draft, judged head, checks, mergeability, sweep record) and prints the one `gh pr merge --squash --match-head-commit <sha>` line; the engine itself never merges, and the prompt runs that line only on your explicit invocation for that PR.
- On a merged PR it proves the merge commit is on the base branch, archives superseded draft copies by content identity, fast-forwards the base checkout while preserving dirty files and append-only ledgers, clears the focus only for the work item the PR delivered (an intake the merge leaves done and stamped with that PR number; STATE is archived first), regenerates the index, archives the ride's runtime evidence, removes the worktree without force and deletes the local branch by compare-and-swap. Re-runs resume or report named no-ops, including after a kill inside the base sync. Your verbatim merge direction and the merged head are kept in the run report and as one `directed_merge` decision.
- `/aai-pr`, `/aai-ship` and `/aai-worktree cleanup` point to it as the completion procedure. Closes `fu-seeded-copies-lesson-no-guard`; overlaps, does not close, ISSUE-0091.
- Refs: CHANGE-0206 / SPEC-0218.

## [v2026.10.10.2] — test: aai-win-fallback TEST-028 is green on a host whose bash is older than 4 (win-fallback-test028-red-on-bash-3)

- On a bash older than 4 (macOS ships 3.2), TEST-028 still checks the Windows-to-Git-Bash path translation, then reports its execution arm as a named skip with the bash version: that arm relies on `command_not_found_handle`, which bash only has from 4.0. Git Bash and CI run bash 5, so they still run the arm unchanged.
- The version is read from the `bash` the test wrapper invokes, not from the test's own shell; an empty or unreadable version runs the arm rather than skipping it. The new test_042 pins the gate against versions 3, 4, 5 and empty.
- A local full sweep on macOS no longer carries one permanently red suite.
- Refs: ISSUE-0096 / SPEC-0217.

## [v2026.10.10] — ci: the slowest suites lose their hot spots; the slowest CI leg drops from 309 s to 171 s (slowest-suite-hot-spots)

- `tests/skills/lib/no-nul-guard.sh`: the No-NUL scan runs as one `git ls-files`, one `git check-attr` and one `node` process instead of one process pair per file; output and exit code are unchanged on every completed scan, and an internal failure now fails closed (`--check` exits 2 with a "could not scan" line) instead of reading as a clean tree.
- `aai-hygiene-pack`: test_094 runs in one isolated checkout and TEST-562 scans the live tree once (294 s -> about 60 s locally, CI weight 311 -> 93).
- `aai-sync-seed`: 19 first syncs come from a read-only golden copy per key (`_sync_cached`); every re-sync and every asserted first sync stays a real engine call.
- `aai-run-tests`: fixed settle sleeps became bounded polls (`wait_gone`, `wait_marker_gone`) and TEST-018 ages its fixtures in one shared wait (133 s -> 89 s).
- `.aai/scripts/aai-run-tests.sh`: the one-second POSIX grace before the group kill is skipped when the group is already gone, so every wrapped run ends about a second sooner.
- `tests/skills/suite-weights.tsv` re-seeded from a full-mode CI run; the four legs now take 146/160/159/171 s (slowest at most 1.25 times the mean, pinned by a test).
- Refs: DEBT-0011 / SPEC-0216.

## [v2026.10.10] — ci: suites stop re-running other whole suites; the selector picks declared companions instead (nested-suite-reruns-duplicate-sweep-time)

- `tests/skills/suite-map.yaml` rows can declare `companions:`; `select-suites.mjs` selects them with the suite that names them, transitively and cycle-safe. A malformed entry (unknown row, self, bad name, inline `[x]` form) fails open to a full run (`internal-error`), and a map without companions selects exactly as before.
- 32 test functions in 26 suites no longer run another whole suite to prove it stays green; each now checks with `assert_companions` (`tests/skills/lib/companion-assert.sh`) that the selector picks the companion. 36 edges are declared and pinned. Three nested runs that prove something a companion cannot stay on `tests/skills/lib/nested-suite-allowlist.tsv`.
- A new lint (`tests/skills/lib/nested-suite-lint.mjs`, run by hygiene-pack) refuses any new nested whole-suite run; the allowlist can only shrink.
- `tests/skills/suite-weights.tsv` re-seeded from a full-mode CI run of the branch.
- Measured: full local sweep summed suite time 4,379 s -> 2,378 s (wall 799 s -> 490 s); `aai-learned-append` 446 s -> 1 s, `aai-delta-stage3` 200 s -> 3 s. The CI leg-balance bound moved to slowest-suite-hot-spots by owner amendment (`aai-hygiene-pack` alone floors the slowest leg).
- Refs: DEBT-0010 / SPEC-0215.

## [v2026.10.10] — fix: the Windows test wrapper reaps the whole process tree on timeout; ps1-quality runs only for files PowerShell reads (ci-windows-leg-waits-and-ps1-path-filter)

- On native Windows, `aai-run-tests.ps1` now starts Git Bash inside a Job Object (suspended, assigned, resumed, in the PowerShell location), so a timeout ends every descendant. Before, MSYS fork+exec broke the Windows parent chain and `taskkill /T` could not reach exec'd grandchildren: the 2 s timeout smoke waited 300 s for an orphaned `sleep`. If no job can be created, one `AAI-DEGRADED-MODE` line names it and the old launch is used.
- The Git-Bash branch of `aai-run-tests.sh` translates the MSYS pid to its Windows pid and does one forced tree kill first.
- The ps1-quality smoke harness no longer uses `Start-Process -Wait`; it fails a timeout arm that runs past 20 s or leaves a survivor, with a started marker so the check cannot pass vacuously.
- The ps1-quality `paths:` filter lists only the `tests/skills/lib` files PowerShell reads (derived from the sources and pinned by a test) instead of `tests/skills/lib/**`; `prompt-diet-ledger.sh` is exempt by owner decision. `windows-5_1` gets `timeout-minutes: 30`.
- Measured: smoke steps 306/305 s -> 16/13 s; `windows-5_1` about 18 min -> 9m45s (owner-accepted target p50 <= 10 min; the remaining Pester time is slowest-suite-hot-spots).
- Refs: DEBT-0009 / SPEC-0214, PR #442.

## [v2026.10.08] — feat: pre-commit CHECK 9 blocks staging a gitignored path (post-validation-pushes-reuse-test-results)

- New blocking pre-commit check (CHECK 9, `pre-commit-checks.sh` and `.ps1`): a path matched by the repository `.gitignore` that is staged as ADDED (`git add -f`, a copy, or a rename into an ignored directory) is refused, naming the path, the rule and the remedy. Downstream projects that deliberately track an ignored path must add a reviewable `!<path>` re-include; there is no env bypass.
- A MODIFIED already-tracked ignored path only warns (blocks under `--strict`); a deletion passes; untouched legacy hits are one count line. A check that cannot run (script error) warns "could not run" and is never reported as PASS.
- `check-committed-scope.mjs` labels an in-scope tracked ignored path `(tracked-ignored)` in plain, `--strict` and `--rev` modes.
- Only repository `.gitignore` rules count; `core.excludesFile` and `.git/info/exclude` do not (one predicate, `tracked-ignored.mjs`).
- Refs: CHANGE-0205 / SPEC-0213, PR #435.

## [v2026.10.08] — ci: a required tracked-ignored job fails a PR that tracks an ignored path (post-validation-pushes-reuse-test-results)

- New unconditional `tracked-ignored` job in `skill-suite.yml`, wired into the required gate: `tracked-ignored.mjs --all` fails when the tree tracks a path the repository `.gitignore` ignores.
- The delivered tree is clean: 86 previously tracked `docs/ai/tdd` logs were untracked (files stay on disk).
- Refs: CHANGE-0205 / SPEC-0213, PR #435.

## [v2026.10.08] — ci: ledger-only pushes after a full-green head reuse the test results (post-validation-pushes-reuse-test-results)

- New inert path class (`inert_globs` in `tests/skills/suite-map.yaml`, each a gitignored `<dir>/**`) and `carry_forward_globs` (ledger and generated pages): such paths select no suite beyond CORE and never yield `FULL_RUN reason=unmapped`. Protected-l3 and shared-lib paths still win over the inert class.
- Carry-forward: on a PR `synchronize`, `ci-select.mjs` finds the newest earlier head with a successful full-mode run (same branch and repo, ancestor of the head) and, when the delta since it holds only inert, ledger and generated-page paths, selects from the delta and prints `CARRY_FORWARD sha=... run=...`. Every uncertainty falls back to the whole-PR selection with a named reason. The select job gains `actions: read`.
- A `.gitignore`-only change stays unmapped (full run).
- Refs: CHANGE-0205 / SPEC-0213, PR #435.

## [v2026.10.08] — feat: close rescues ignored, worktree-only evidence into the main checkout (post-validation-pushes-reuse-test-results)

- `close-work-item.mjs` run from a linked worktree copies cited evidence under the gitignored runtime folders (`docs/ai/reports`, `docs/ai/tdd`, `docs/ai/validation`) that exists only in the worktree into the main checkout (no clobber, no symlinks, nothing staged or committed) instead of warning that it will not survive. Only paths ignored by the repository `.gitignore` in both trees are rescued; a path ignored only by `.git/info/exclude`, a non-ignored path, or a directory holding a `!`-re-included member still warns as before. `--dry-run` lists the rescue and copies nothing.
- VALIDATION, SKILL_TDD and SKILL_PR carry a one-line LOCAL EVIDENCE rule: that evidence is local, cite it, never `git add -f` it.
- Refs: CHANGE-0205 / SPEC-0213, PR #435.

## [v2026.10.08] — feat: check PR provider readiness before ceremony writes (pr-capability-preflight)

- Check repository identity and provider read access before PR numbering, staging, commit and push.
- Bound noninteractive probes and return safe, named refusal remedies.
- Preserve GitHub and generic/local routes; future PR create permission stays unknown.
- CHANGE-0204 / SPEC-0210, phase A1 of RFC-0016.

## [v2026.10.08] — fix: seed the installed AAI layer into linked worktrees

- Worktree setup copies the origin checkout's installed AAI engine, skills, profile, and pin before running the target's state initializer. It refuses unsafe or conflicting destinations and preserves tracked branch files.
- Each worktree owns its snapshot. Updating the origin does not update an existing worktree; run `/aai-update` in that worktree to update it explicitly.
- ISSUE-0093 / SPEC-0209.

## [v2026.10.08] — feat: an advisory roadmap budget proposes maintenance instead of requiring it (CHANGE-0203)

- **Third budget posture.** `docs/ai/roadmap.yaml` accepts `budget: { mode: advisory, maintenance_threshold: <n> }` next to the 1:1 `maintenance_per_capability: 1` (on) and no block (off). Advisory never requires a maintenance half and never blocks: `gate` answers exactly as off.
- **Proposals, not obligations.** In advisory, `ride-select next` returns `propose_maintenance` when open P1/P2 follow-ups plus open DEBT/ISSUE intakes reach the threshold, or when an open P1/P2 follow-up names the most recently closed capability; otherwise it returns the off answer. P3 follow-ups never count.
- **Strict shape.** Any unknown key, quoted or leading-zero number, threshold above `Number.MAX_SAFE_INTEGER`, unknown mode, duplicate key or a mix with `maintenance_per_capability` is invalid (exit 2), never defaulted. On and off behave byte-for-byte as before.
- **Tools.** New read-only `ride-select.mjs waiting` reports the counts and a recommended threshold; `roadmap-edit.mjs budget advisory --threshold <n>`; `/aai-roadmap budget` offers on / advisory / off; `/aai-ship` relays a proposal as one two-option menu. `nothing-left-behind` now reads the roadmap through the shared parser.
- This repository's live roadmap runs the advisory posture with threshold 95 (owner decision 2026-10-06, PR #432). roadmap-maintenance-budget-advisory / CHANGE-0203.

## [v2026.10.08] — feat: an owner-signed merge policy replaces the prose standing merge authorization (breaking, goodwind-cz/aai#429)

- **Breaking for a downstream project that relied on the prose STANDING AUTHORIZATION.** `docs/ai/merge-policy.yaml` (`node .aai/scripts/merge-policy.mjs --validate` must print `VALID lanes=N`) is now the one source of truth for which pull requests the agent may merge; the merge hook, `SKILL_PR` and `SKILL_SHIP` all defer to `.aai/scripts/merge-policy.mjs --check --pr <n>` instead of the prose exception, which is removed. A project with no `docs/ai/merge-policy.yaml` keeps today's operator-only behaviour unchanged.
- **Migration step:** author a `docs/ai/merge-policy.yaml` lane bound to an owner-signed `hitl_decision` (`decision_ref: <ref_id>@<ts>`, `decision_match` naming the record) that lists the kinds, requester logins and conditions the lane allows; `aai-doctor` CAT-19 warns on an orphaned prose STANDING AUTHORIZATION record with no matching lane and names the remedy. The file must be in one canonical spelling (fixed key order, two-space indentation, one quoting rule; comments and blank lines are free): any other spelling of the same content is `noncanonical line=<n>`, and `node .aai/scripts/merge-policy.mjs --canonical` prints the form to copy.
- This repository's own `docs/ai/merge-policy.yaml` migrates the 2026-09-12 standing authorization (`ref_id: wave-2-roadmap`) into lane `internal-standing`, with the same conditions (internal ride, ceremony <= 2, validation and review pass, CI green, the sweep check, residuals disclosed) plus the tightening that a ride touching the merge-policy machinery itself (`GUARD_PATHS`) now goes to the operator.
- `docs/CONSTITUTION.md` article 7 (operator-only merge) is amended to v2, 2026-10-03: the sole sanctioned exception is now a lane merge that `.aai/scripts/merge-policy.mjs` allows under an owner-signed policy.
- configurable-merge-policy-lanes / SPEC-0207-spec-configurable-merge-policy-lanes.md.

## [v2026.10.08] — perf: the full skill-suite sweep runs on four runners in parallel (#428)

- **The full sweep is sharded.** It ran as one job on one runner (median 1120 s on `main`) and runs on every push to `main`, every nightly and 17 of the last 40 PRs. `select-suites.mjs --shards 4` now emits a deterministic, weight-balanced plan (`tests/skills/suite-weights.tsv`) and `skills-full` runs it as a 4-leg matrix. First live runs: longest leg 427 s and 331 s.
- **Coverage cannot shrink silently.** `tests/skills/lib/shard-plan-check.sh` re-derives the plan in `select` and in every leg and fails the build, naming the suite, if any suite is missing, duplicated, extra, or not runnable by the leg (a suite moved into a subdirectory would otherwise have been skipped together with every suite after it in its shard, behind a green gate — caught in code review).
- The required `gate` check, its name, `fetch-depth: 0`, the `ci-full` label and "non-PR events always run full" are unchanged; selected mode is untouched.
- Deferred by owner decision: narrowing the shared-lib FULL_RUN rule (`fu-lib-graph-narrowing-after-sharding`, next) and an inert-path class (`fu-inert-path-class`). Found on the way: `test-framework.sh --skill` loses its own exit 2 on a missing test file (`fu-framework-discover-exit-swallowed`).
- DEBT-0008-ci-test-selection-narrowing-and-sharding / SPEC-0206.

## [v2026.10.02] — fix: a check says what it observed, or says it could not (goodwind-cz/aai#421) (#421)

- **CAT-17 no longer calls an armed ref guard unarmed.** On Windows the probe resolved `bash` to WSL, which never receives `AAI_GIT_WRITE`, so both arms refused and a non-zero exit read as a refusal. `--force` reinstalled a byte-identical hook and the warning came back, so the advice the doctor printed could not clear it. The probe now has a control arm on a non-main ref, requires the literal `AAI:REF-GUARD` on the refuse arm's stderr, and has a five-state verdict map: three states lead OUT of "NOT armed" (`control-arm-nonzero`, `no-refusal-marker`, `permit-arm-refused`, the last naming `AAI_GIT_WRITE`) and none leads in. The Git-for-Windows interpreter lookup is a pure injectable `resolveRefGuardLaunchers()` unit-tested on any OS; its behaviour is proven by a step in the `windows-wsl1` CI job, which printed `CAT-17 PASS armed` on PowerShell 5.1 with WSL usable — the exact environment the report came from.
- **`docs-audit`'s verdict stops being silent about what it could not read.** A delivered spec sat at `draft` for days while `--check` said CLEAN. Measurement corrected the premise: the near-miss detector already existed and already fired (8 findings on the live corpus); what was silent was the digest headline and the `Verdict: CLEAN` line, 35 lines above the findings. Both now name the count, and the literal `Verdict: CLEAN` substring is preserved because four live suites match on it. A blocking near-miss is never labelled report-only — under `--strict` the qualifier names the split.
- One genuine detector widening: a bare-`AC` table's rows were never vocabulary-checked. It lit up 15 findings across 7 legacy documents, every one the word `pending`, which is in no AC status vocabulary and no shipped template. `ISSUE-0010`..`0016` are corrected to `done`, restating each document's own frontmatter and merged PR links.
- Two riders of the same defect class: `runGh`'s swallowed GitHub rate limit made `blocked_dedup_unavailable` indistinguishable from genuine no-access, and `EVIDENCE_REF_RE` now accepts 3-digit doc ids (`SPEC-080`) for downstream projects whose numbering is 3-digit.
- ISSUE-0092-a-check-cannot-tell-silence-from-a-verdict / SPEC-0204.

## [v2026.10.02] — feat: an amendment that only changes how a claim is measured asks nobody (goodwind-cz/aai#422) (#422)

- **BEHAVIOUR CHANGE: a post-freeze amendment now declares a class.** `contract` changes what the spec promises and still owes the owner a signature; `measurement` changes only how a claim is measured — a corrected mutation cell, a renumbered TEST id, an allocator restamp — and is disclosed to the ledger while asking nobody. Before this, every post-freeze change created an owner obligation whatever it was, and 190 were backed up, the oldest since 2026-09-04.
- The class is a structured field the writer stamps, never a phrase matched out of prose. `add` defaults to `contract`, so only the lighter lane needs an affirmative flag; a reader seeing a class-absent legacy record reads `contract`, because reading absent as `measurement` would discharge obligations nobody decided. `--class measurement --signoff owner` is a usage error in both `add` and `classify`, and the refusal is evaluated against the class the fold projects, not the caller's declaration.
- **`restamp` measures its allocator cause instead of asserting it.** It reverse-applies the allocator's own substitution over the spec's own id plus its frontmatter links and requires the stored anchor to reappear byte for byte; an unverified drift takes the contract lane with a `what`/`why` that says the cause is unexplained. Two residual shapes (an intake the frontmatter does not name; a collision-suffixed basename) fail closed, asking an owner where none was owed rather than the reverse.
- **12 historical records migrated, not 25.** The first pass selected on the restamp shape and was wrong: the old writer emitted that exact shape after any post-freeze edit, so the shape never proved a cause. All 26 were re-verified individually against the git object store — 13 proven, 13 not — and the unprovable returned to the contract lane. One of them is decisively a human prose edit the old writer filed as an allocator rename. `signed` and the total are unchanged throughout; an independent re-derivation over all 12,283 blobs reproduced the split byte for byte.
- Printed remedy commands are shell-quoted and valid in both POSIX sh and PowerShell, after measuring all four candidate quote forms in both shells — two of them fail silently in one.
- CHANGE-0202 / SPEC-0205. The amendments on this spec are themselves unsigned and tracked by `fu-amend-amendment-signature-asks-cf289a`.

## [v2026.10.02] — docs: the README's portable onboarding, and a guard that forbade what its name exempts (goodwind-cz/aai#424) (#424)

- README rewritten so the portable path is the one a reader can follow: repository-local skills across Claude Code, Codex, Cursor and Antigravity, with the workflow and project knowledge staying with the code. Adds a hero image and refreshes the overview page.
- **`docs/USER_GUIDE.md` gains an "Agent harnesses and models" section**, which the README already linked to and promised. It carries the harness table (skill discovery and model routing per harness, and the Gemini CLI eligibility split) and the thing the README assumed a reader could find: a slash command only tells the agent to read a prompt file under `.aai/`, so naming that file directly does identical work. It also states the limit — an agent that cannot read repository files on request cannot run this workflow.
- **The no-NUL guard no longer forbids binary files.** Its title said "no tracked TEXT file" and its scan walked every tracked path, so the first binary asset this repository has carried failed it. The exemption is DECLARED in `.gitattributes`, never inferred: asking git whether a blob is binary is circular, because git's definition of binary IS "carries a NUL", and that version was measured to let a planted NUL walk through. `TEST-562` now covers both directions, including the undeclared-file arm that catches a return to inference.
- CHANGE-0199.

## [v2026.10.02] — fix: a test baseline must be a fixed point, not a moving ref (goodwind-cz/aai#423) (#423)

- `TEST-1363` read its "pre-migration ledger" from `origin/main`, which was a true baseline only while its own ride was unmerged; merging made `origin/main` be the migration and the arm could never pass again. It now resolves the commit the ride branched from, and asserts nothing on a shallow clone where that commit is absent rather than asserting against whatever ref is to hand. Same class as the last-index ledger pin relaxed in SPEC-0202.

## [v2026.10.02] — chore: intake and pricing housekeeping (goodwind-cz/aai#418, #413) (#418) (#413)

- Intake filed for a merged ride leaving its worktree and branch behind (`ISSUE-0091`).
- `PRICING.yaml` gains the GPT-6 `astra`, `sol` and `luna` keys (CHANGE-0198).

## [v2026.10.02] — fix: a friction issue carries a description (`--publish --description <file>`) or is not filed (goodwind-cz/aai#339)

- **BEHAVIOUR CHANGE on the next `/aai-update`: `aai-feedback-upsert.mjs --publish <fp> --confirm` of a record with no certified description is REFUSED** (exit 2, before any `gh` call, naming the missing field and the new flag); it used to file a metadata-only body nobody could act on (#339 sat 25 days untriageable). The description is ONE certified human-written line (1..500 chars, same fail-closed redactor): the record's own `record --promote` summary, or the new publish-time `--description <file>` (lines joined by one space, argv-only; the on-disk draft is still never read). A description the redactor refuses is refused naming its reason class.
- **prepare lists such clusters as `blocked_no_description`** with `not offered: no description — write one line (expected, observed, where) and pass --description <file> to --publish`, and offers them no publish line.
- **The summary cap rises 200 -> 500** (`MAX_SUMMARY_LEN`, one constant consumed by both the capture pass of `record --promote` and the transmit pass); a realistic one-line "expected; observed; where" runs 238-246 chars and was refused as `over_length`. Newlines stay refused. No redaction rule changes.
- **`/aai-issues` excerpts the first comment when the body is metadata-only** (`(from comment 1 of N) ...`, same sanitizer, authors never printed), so issues whose analysis lives in a hand-posted comment (#369, #370) no longer read as prose-free during triage. `buildGhArgs()` now fetches `comments`.
- **`representative()` prefers a summary-carrying member** of a fingerprint, so a promoted record is never shadowed by a prose-free sibling with higher signal.
- **NO default flips:** `capture.summary_enabled` stays `false` (owner decision 2026-09-05); the posture and its trade-off are now written next to the flag in `.aai/feedback.yaml`.

## [v2026.10.02] — feat: the roadmap is an ordered capability list with an opt-in maintenance budget, and /aai-roadmap manages it (goodwind-cz/aai#419)

- **The maintenance budget is now opt-in.** A `docs/ai/roadmap.yaml` without a `budget:` block is an ordered list of capabilities: fix, chore, test and techdebt rides are always admitted, `next` never insists on binding maintenance, and an explicitly requested item is admitted even when earlier items are unfinished (order drives `next`, not refusals). A roadmap with `budget.maintenance_per_capability: 1` keeps today's 1:1 pairing, ordering and refusals byte-for-byte; this repository's roadmap is unchanged.
- **New `/aai-roadmap` skill** (`.aai/SKILL_ROADMAP.prompt.md`, mirrored to every harness): `show`, `add`, `reorder`, `harvest "<direction>"`, `done`, `drop`, `budget on|off`, `off`. Every action is a menu with a recommended default and maps to one deterministic script call; the user never types `node`.
- **New `roadmap-edit.mjs`** owns every roadmap write (add, move, done, drop, budget on/off, off, ship-append, advance) with certify-by-validate and byte-exact restore on refusal; the shared parser moves to `.aai/scripts/lib/roadmap-model.mjs`; `ride-select.mjs show` is new.
- **`/aai-ship` follows the roadmap.** With no argument it rides the next roadmap item, filing its intake under the roadmap name when the item has no document yet; a new capability not yet listed is appended with one reported line. **The close ceremony advances the roadmap** (`roadmap-edit.mjs advance` in SKILL_PR step 4c), so a delivered capability is marked done without a hand edit. `close-work-item.mjs` is untouched.
- **Docs:** "Roadmap: when and how" in `docs/USER_GUIDE.md` with three worked examples (no roadmap, roadmap without budget, roadmap with budget), each replayed literally by a test; README pointer; `docs/product/roadmap.md`; AGENTS.md rule 4 restated (roadmap = order, budget = opt-in).
- 40 tests (TEST-1301..1340, new suite `tests/skills/test-aai-roadmap.sh`), mutation gate 40/40. Disclosed unsigned amendment D16 tracked by `fu-amend-roadmap-serves-downstrea-bc77da`; follow-up `fu-roadmap-docstatus-two-parsers` (P3).

## [v2026.10.02] — fix: shipped guards get an installed caller — pre-commit-checks.sh runs on every commit, a pre-push close gate, Azure merge subjects (goodwind-cz/aai#390, #391, #392)

- **BEHAVIOUR CHANGE on the next `/aai-update`: the installed pre-commit hook now runs `.aai/scripts/pre-commit-checks.sh` on every commit.** The hook the installer wrote never reached that script, so its secrets detection and the doc-numbering guard were dead downstream. A commit carrying a detected secret is now **refused** (it used to go through); roughly four seconds are added per commit. The block is marker-scoped (`# AAI:GUARD-CHECKS BEGIN` … `END`); an AAI hook installed before this ride is upgraded in place by inserting the block after its shebang, every other byte untouched, and a later block revision replaces only the bytes between the markers (both installers work on bytes, so non-UTF-8 bytes outside the block survive). A foreign hook, a symlinked slot, a CRLF hook, a byte-order mark, or inverted, unpaired or duplicated markers are refused by name and left byte-identical — never overwritten (the #414 class). Ownership is a marker OPENING a line: a hook that merely mentions `# AAI:INDEX-AUTOGEN` in a comment is foreign and is never deleted by `--uninstall`.
- **New `pre-push` hook (`--hooks close-gate`, marker `AAI:CLOSE-GATE`)** runs `close-reconcile.mjs --check` over every pushed range — the first trigger the close gate has in a project with no CI. Report-only by default; `close_gate: enforce` (read from the pushed commit) refuses a push to the default branch only. Degrades to a named NOTE when `node` or the script is absent.
- **`doc_number_guard: enforce` is now merge-point-aware** in `pre-commit-checks.sh` and `.ps1`: it blocks on the default branch only and reports elsewhere with one line (`enforce applies on <default> only; on <branch> this is report-only`). The shipped default stays `report-only`.
- **`close-reconcile.mjs` resolves Azure DevOps merge subjects** (`Merged PR <n>:`) beside GitHub's `(#n)`, selected by `--platform` or by the origin URL via `pr-platform.mjs`; an unrecognised host refuses naming the grammars tried.
- **`/aai-doctor` gains CAT-18 Guard Wiring**, reporting a shipped guard whose hook git would run is missing, unmarked or not executable.
- Installer: `--print guard-checks`, `--print pre-push`, and `--help` now describes the hook set and the decline-honouring plain run.

## [v2026.10.02] — feat: downstream rides ask no roadmap or amendment sign-off questions (goodwind-cz/aai#416)

- **`ride-select.mjs gate` treats the roadmap file as the posture switch.** With no `docs/ai/roadmap.yaml` the gate admits with one `roadmap absent ... gate not consulted` line, exit 0, and writes nothing (no override event even under `--override --events`). A roadmap that is present but unreadable, empty, a directory or malformed still refuses (exit 1). `validate` and `next` are unchanged. This closes the contradiction between AGENTS.md operator-contract rule 4 ("roadmap discipline is opt-in downstream") and the script's old deny-on-absent behavior, which stopped every downstream `/aai-ship` at step 1a.
- **Usage errors run before the posture check** in either posture: a missing or non-slug `--ref`, an empty `--override`, or an `--intake` whose id disagrees with `--ref` exit 2 even when the roadmap is absent.
- **Post-freeze spec amendments never ask the owner mid-ride.** `SKILL_SHIP` (autopilot default 5 + STRICT RULES carve), `SKILL_PR` amendment gate, `AUTONOMOUS_LOOP` 6a and `ROLE_COMMON` all state that `spec-amend.mjs add --signoff none` is the autonomous default; owed sign-offs appear once, as the `owed sign-offs:` line of the `/aai-ship` merge checkpoint, next to a new `ride gate:` line.
- **New guard suite** `tests/skills/test-aai-downstream-autopilot.sh` runs the real gate and amendment scripts in a fixture project with no roadmap at default paths and asserts zero question text before the merge checkpoint, plus a malformed-roadmap negative control and the dispatch/CLI gate seam; `test-aai-ride-select.sh` TEST-005 flips to the new contract. Suite-map row and prompt-diet credit (826 B) included.
- Product doc: `docs/product/downstream-autopilot.md`. Spec: spec-downstream-rides-ask-no-governance-questions. Two disclosed, unsigned (`--signoff none`) amendments reconcile Test Plan mutation cells only; tracked by `fu-amend-downstream-rides-ask-no-d8106d`.

## [v2026.10.02] — fix: aai-sync preserves target-only hooks and reports its deletions (goodwind-cz/aai#414)

- **`hooks/` is now a file-by-file merge**, not a wholesale `copy_replace` (`rm -rf` then `cp -a`). A target-only file under `hooks/` — most notably a downstream project's own `hooks/merge-guard.{sh,ps1,py}` safety control — used to be deleted on every sync; it now survives and is named on stdout as `PRESERVE target-only hook: hooks/<name>`.
- **Source-owned hook files still overwrite** and `hooks/session-start.sh` keeps its executable bit.
- **`hooks/hooks.json` and `hooks/hooks.windows.json` are now ADDITIVELY MERGED, not overwritten** (owner amendment): a target-added registration — the reporter's own `PreToolUse -> merge-guard.sh` hook — now survives a sync. Reuses the same algorithm `aai-bootstrap.sh`'s `--with-claude-hooks` overlay already shipped, extracted into a new shared `.aai/scripts/lib/merge-hooks-json.mjs`. A merge refusal (the target file doesn't parse as the expected JSON shape) or a missing `node` interpreter leaves the target file untouched and is named in the advisory — never a silent skip, never a destructive fallback.
- **The conflict advisory gained a `## Deleted items` section** and is now written whenever a sync deletes anything (`CLEAN removed stale`, `PROFILE prune`, or a hooks merge refusal/degrade), even when the overwrite list is empty — a purely destructive run used to write no advisory at all.
- **A source-owned registration the source EDITS is updated in place, never duplicated** (owner-directed extension): hooks are paired by the script path inside the command, and the engine records what it last shipped under `<target>/.aai/cache/hooks-shipped/` (gitignored runtime state). An entry whose WHOLE registration — the hook object in every field (`command`, `timeout`, `async`, …) and its enclosing `matcher` — equals that record is provably unmodified engine output and is rewritten to the source's new command; any same-path entry the engine cannot prove it wrote — a different command, a user-narrowed matcher, a user-added `timeout`, or no record yet (fresh clone, pre-#414 target) — is **left as-is, not added beside, and named in the advisory** with both commands quoted and the differing field or matcher named. A user-modified hook is never rewritten; a target-added hook is never touched. Summary line is now `<n> hook(s) added, <u> updated, <m> already present, <k> left as-is`.
- **Retirement is now out of scope**: because the merge never removes anything, a target's existing registration for a hook the source has since retired now survives indefinitely (previously disarmed via wholesale overwrite), and so does the hook's file. A deliberate, accepted tradeoff for never destroying a target's own modification (the shipped record now makes safe retirement provable; not applied here).
- A merge whose shipped snapshot cannot then be written (a directory in its place, EACCES) is reported as what it is — merge applied, snapshot not recorded, next sync can only report — never as "refused (target left untouched)" for a file that was written; dotfiles under `hooks/` are synced and preserved by the bash engine exactly as by `cp -a` and the `.ps1` engine.
- A fresh target's `hooks/hooks.json` is the source's bytes verbatim (not a re-serialisation); the node-unavailable / merge-refused WARN lines are on stdout in both engines; advisory text names paths relative to the target and source roots; `aai-bootstrap.sh --with-claude-hooks` now FAILS (exit 3) when the shared merge library is missing instead of warn-and-succeeding.
- `.aai/scripts/aai-sync.sh`, `.aai/scripts/aai-sync.ps1` and `.aai/scripts/aai-bootstrap.sh` (which now calls the same shared merge library) all changed; a quiet run (no deletion, no hook-JSON divergence) produces a byte-identical advisory to before.
- ISSUE-0089-sync-deletes-target-only-hooks / SPEC-0199-spec-sync-deletes-target-only-hooks.

## [v2026.09.30] — feat(pricing): the price table knows this year's models again (CHANGE-0197 / SPEC-0197)

`.aai/system/PRICING.yaml` was past the freshness contract it sets for itself
(`cadence_days: 30`, last stamped 2026-07-15), and the cost figures in the
metrics ledger were wrong in two ways that nothing reported.

- **Newer models were billed as older ones.** Longest-prefix lookup resolved
  `claude-fable-5-1` to `claude-fable-5`, `claude-opus-5-5` to `claude-opus-5`
  and `gpt-5.6-sol` to `gpt-5`, because each new id starts with an existing key.
  Each now has its own priced entry.
- **Whole families billed as nothing.** `gemini-3.8-flash`, `grok-4.7` and the
  rest matched no key at all, fell through to `unknown`, and contributed zero
  cost to every run that used them.
- Every pre-existing rate was re-read from its `source_ref` page and carries a
  `last_verified_utc`; a family whose vendor page publishes no list price is
  named in the file notes with the URL checked, never stored as a null-priced
  key (the prune rule and FAIL-008 already forbid that shape).

## [v2026.09.30] — fix: let a Windows mutation clone reach the mutated test (ISSUE-0088 / SPEC-0195)

- **Local clone protection no longer stops the Git LFS hook.** `buildIsolatedClone` sets `GIT_CLONE_PROTECTION_ACTIVE=false` on the `git clone --local` spawn only.
- **A gitignored test wrapper is copied into the isolated clone.** Only `.aai/scripts/aai-run-tests.sh` and `.aai/scripts/aai-run-tests.ps1`, after clone-fidelity matches. Local settings files are not copied.
- **Windows Python paths translate in-process.** PowerShell and the MSYS branch convert `C:\` and `C:/` to a Git Bash path without calling `cygpath` or `wslpath`. A backslash path inside a child bash is recovered by `command_not_found_handle`.
- The new lib is classified in `.aai/system/PROFILES.yaml`. SPEC-0193 clone-fidelity behavior is unchanged.
- ISSUE-0088 / SPEC-0195.

## [v2026.09.30] — feat: keep Antigravity CLI skills in the project mirror (CHANGE-0196 / SPEC-0194)

- **Antigravity CLI reads project skills from `.agents/skills/{skill_name}/SKILL.md`.** That mirror already exists and stays generated by `sync-harness-skills.mjs` from `.claude/skills`.
- **No install into `$HOME`.** `~/.gemini/antigravity-cli/skills/` and `~/.gemini/skills/` are CLI lookup locations, not publish targets. `publish-home-skills.mjs` is not part of this repo.
- **The in-repo `.gemini/skills` tree is unchanged.** It is the Gemini CLI project mirror, not a user-home directory.
- CHANGE-0196 / SPEC-0194.

## [v2026.09.30] — fix: overlay working-tree bytes for mutation clone-fidelity (ISSUE-0087 / SPEC-0193)

- **Mutation clone-fidelity overlays working-tree bytes.** `buildIsolatedClone`
  copies tracked working-tree files into the clone after checkout so mixed
  EOL (`core.autocrlf`) no longer trips clone-fidelity. Root-level untracked
  files are copied and hashed (omitting them false-REDs). Overlay walks
  leftover clone symlink ancestors and unlinks the leaf so copy cannot write
  through into ROOT. Overlay also preserves a working-tree
  directory symlink instead of flattening it when `git ls-files` still lists
  deleted tracked descendants. Mismatch messages name `EOL-only difference`
  plus the path. ISSUE-0087 / SPEC-0193.

## [v2026.09.30] — fix: bind implementation_strategy to the live focus (ISSUE-0086 / SPEC-0192)

- **Strategy is stamped with a work-item `ref_id`.** `set-strategy` writes
  `implementation_strategy.ref_id` from `--ref` or `current_focus.ref_id`.
  A mismatch is refused (`disagrees`); an unbound write is refused (`--ref`
  required). Leftover `untested` from another item can no longer choose the
  fast lane or skip TDD.
- **Intake records `--ref` before Planning `set-focus`.** CHANGE-0100's
  mode-choice path now passes `--ref <this intake's ref_id>` so a post-close
  `clear-focus` checkout does not lose the user's choice. A live other focus
  still `disagrees`; Notes fallback plus Planning re-record cover it.
- **Readers treat a disagreeing stamp as stale.** lane-gate is HEAVY,
  dispatch is `undecided`, and the TDD / Implementation / Validation /
  parallel-orchestration prompts follow. Missing `ref_id` stays legacy honor.

## [v2026.09.30] — fix: skill prompts must not tell Windows to invoke bash (ISSUE-0085 / SPEC-0191)

- Skill prompts (TDD, Verify, Loop, Validation, Test-Skills, Bootstrap, Deslop) now name the Windows `.ps1` wrapper beside the POSIX `.sh` wrapper.
- TEST-024 rejects bash-only and host `bash tests/` instructions so a blocked WSL shim is not the documented path.
- Prompt-diet ledger credits the measured corpus growth (802 + 492 + 633 B).
- Bootstrap-generated `aai-test-*` skills emit both Windows `.ps1` and POSIX `.sh` wrapper lines (no host-OS pick).
- Loop/Validation/Bootstrap reap-and-epoch instructions name `aai-reap-tests.ps1` and the PowerShell step-start epoch beside the POSIX reaper.

## [v2026.09.30] — fix: triage creates missing report parent (ISSUE-0084 / SPEC-0190)

- `/aai-feedback-triage` no longer dies with ENOENT when `docs/ai/friction` is absent.
- The engine creates the `--out` parent directory before writing the local report.
- A clean project with no spool still exits 0 with a zero-observation report (TEST-652).


## [v2026.09.28] — feat: original-request outcome backcheck

- **Validation PASS carries an outcome backcheck.** Reports use one
  `aai-outcome-v1` block that links original-request constraints to observed
  evidence.
- **The stdlib-only checker refuses invalid evidence.** Missing, contradictory,
  stale, changed, preview-only, and wrong-target evidence cannot support a
  dispatched Validation PASS; code-only validation stays concise.
- **Loop resume invalidates a refused standing PASS.** It resets the status to
  `not_run` before fresh Validation dispatches, preventing stale routing to
  Metrics Flush.

## [v2026.09.28] — fix(tests): a ride's own growth pin stops walling every ride after it (CHANGE-0195 / SPEC-0189)

Four arms in `tests/skills/test-aai-prompt-diet.sh` asserted that a prompt
file's CURRENT on-disk size equals the `after` figure recorded in one PAST
ride's diet-ledger entry. Any later ride that changed the file by a single byte
failed the arm — and the only repair the arm accepted, editing that past entry,
is forbidden by name in `test-aai-git-ref-guard.sh` ("credit must be paid by
ADDING an entry, never by editing history"). The two were mutually
unsatisfiable, so `.aai/VALIDATION.prompt.md`, `.aai/SKILL_UPDATE.prompt.md`
and `.aai/AGENTS.md` were unmergeable.

Three of the four walls were built by this factory in the preceding three days.
PR #388 was already stuck behind one.

- The equalities are now FLOORS, routed through one helper so all four arms
  share the decision, and each arm proves itself against a fabricated
  off-by-one credit and a fabricated below-floor size in the same run.
- `.aai/AGENTS.md` sits in neither the prompt glob nor the corpus ratchet's
  extra set, so the equality was its only on-disk control; it gains a declared
  ceiling instead.
- A corpus scan refuses the wall shape so the next ride cannot rebuild it.

**Honestly reduced:** a single uncredited byte in the `.aai/*.prompt.md` glob no
longer reddens on its own. Cover now begins once the corpus ratchet's headroom
(2042 B when measured) is exhausted. The trade is deliberate — the equality it
replaces made three canon files permanently unmergeable.

## [v2026.09.28] — feat(roadmap): the roadmap takes a direction from the owner instead of only refusing rides (CHANGE-0194 / SPEC-0188)

`docs/ai/roadmap.yaml` was read by three scripts and **written by none**, so the
roadmap could say no and could not take yes. Its only input was "the owner sits
down, ranks candidates in a session doc, and someone hand-writes YAML". When it
ran out it did not ask — it refused, and after wave 3 completed every new ride
ran on `--override`.

That is half a cure. The gate was built because *"guards begot guards and the
six fix chains consumed the month"*; it stops fix-chasing and never carried the
owner's direction in. Downstream, a project switching roadmap discipline on got
exactly that half, which is why it read as overhead.

- `roadmap-propose.mjs harvest` collects candidates from the three places intent
  already lands — open draft intakes, unpaired `wave_2` slugs, and friction
  review-candidates — and prints **numbered rows with the reason for each rank**
  (direction match, observation count, what blocks it, age). Not a hidden score.
- Ranking takes **one sentence of direction** and survives ordinary word forms,
  so "decisions as menus" matches `decision-menu-options-parser`. The fold is
  conservative by design: it can miss, it cannot invent a match.
- `write --pick N` writes the row the owner saw — it **refuses without the
  sentence that produced the ranking**, so a pick can never resolve against a
  re-ranking nobody read. It certifies by spawning the real `ride-select.mjs
  validate` and restores the original bytes if the result would not validate.
- `bind` fills a maintenance half at ride time, deciding by the candidate's
  **role in the roadmap** rather than its document type, and `maintenance:`
  became optional so a pair no longer has to predict months ahead which fix an
  unbuilt capability will need.
- An exhausted roadmap now offers the harvest, and `next` never proposes a ref
  its own gate would refuse.
- A project that never opts in is untouched: no file, no gate, no prompt.

## [v2026.09.28] — fix(gate): the mutation gate checks that the recorded run is the mutation the row declares (CHANGE-0193 / SPEC-0187)

`mutation-gate.mjs` checked only that a Test Plan row's Mutation cell was
non-empty. It never compared that cell to what the stored record actually
mutated, so a record produced by a DIFFERENT mutation satisfied the row — and
`GATE PASS` meant "some mutation reddened something", not "the declared
mutation reddens this test".

The damage was measured before anything was built: of the 95 comparable rows
across the 5 governed specs, 86 carry a record and only **34 match**. The other
52 declare something other than what ran.

- A row whose declaration is machine-readable is now compared to its record, and
  a mismatch is OFFENDING with BOTH values printed — what was declared and what
  was found.
- A row that cannot be compared is counted and NAMED in its own class, in the
  gate's summary and at the close, so a pass can no longer mean "we did not
  look". That count is a drain-only ratchet declared in each spec's own
  frontmatter, and it holds on a checkout with no evidence tree at all.
- Comparison is exact after whitespace canonicalization only: backslashes and
  backticks stay significant, because an escape-insensitive compare would accept
  a record that ran a regex which could not have matched.

## [v2026.09.25] — feat(canon): the rules that bind agents are assembled and asserted, not pasted (CHANGE-0191 / SPEC-0186)

The dispatch payload a role receives was assembled by an orchestrator reading
four canonical files, and the only guard on what actually arrived was a byte
budget. The contract's prefix order lived as prose, an allowlist count was a log
string, and a rule against backgrounding sweeps existed only in dispatch text.

- `canon.mjs build` assembles the payload from `CANON.yaml` in a DECLARED order
  and fails closed with a named token — `canon-section-absent`,
  `canon-count-mismatch`, `canon-duplicate-rule`, `canon-over-budget` — instead
  of shipping a quietly wrong prefix. A dispatched role can no longer receive a
  payload missing its own role section.
- Every order, count and uniqueness assertion parses the ASSEMBLED OUTPUT, never
  the declaration it came from, so a manifest that disagrees with the payload is
  a failure rather than a self-consistent lie.
- `.aai/ORCHESTRATION.prompt.md` now carries the build command as one executable
  line, and a test EXTRACTS and RUNS it — a prompt is no longer checked by
  asserting it contains a string.
- `canon.mjs claims` drives the withdrawn-claim sweep from a declared claim list
  that reaches the repository root and covers tense and voice, replacing a
  hand-written grep that missed whatever nobody thought of.
- `canon.mjs check` renders the operator-waiver grammar from
  `validation-waiver.mjs`'s own exports and pins it byte-identical to that
  file's header, and resolves every `owner decision` citation in the prompt
  corpus against `decisions.jsonl` — refusing one that is unsigned.
- `SPEC-0148`'s hand-counted enumeration of corrected documents (it claimed 2
  specs + 3 intakes where the diff had corrected 3 + 4) is now generated.

## [v2026.09.25] — fix(friction): the friction channel is alive, and its surface reports the backlog instead of the inbox (CHANGE-0190 / SPEC-0185)

The channel that turns AAI's own failures into tracked work had been silent for
twenty days: 824 observations spooled, 759 never triaged, 0 issues filed — while
the status surface reported it healthy, because it read the inbox rather than the
backlog. The one signal that could have promoted anything, the owner's signed
`RECURRENCE_CAP`, had been retired by an unrelated change.

- Recurrence now PROMOTES a scored cluster instead of manufacturing one, and a
  hand-authored observation carries its own signal, so a single real report is no
  longer invisible beside 819 automated ones.
- Prose enters by an explicit human act, is redacted twice, and the write is
  positively proved; a dropped summary is named to the caller instead of vanishing.
- The channel files the analysis comment it can certify, and every `gh` refusal
  names its true cause and its true exit status.
- `ledger-merge.mjs` makes the append-only ledger merge a command rather than a
  procedure someone has to remember; the LEARNED append gate writes the style the
  house reads, and every Session lesson declares where its enforcement lives.
- The discovery surface reports the backlog, and the close ceremony surfaces it to
  the owner by default.

## [v2026.09.25] — fix(update): the ref-guard is disclosed before it is installed, and can be declined (ISSUE-0083 / SPEC-0184)

- **`/aai-update` no longer arms a git hook without saying so.** Since
  v2026.08.29 the hook installer managed two hooks: the docs-index convenience
  hook and an `AAI:REF-GUARD` reference-transaction hook that refuses every
  `refs/heads/main` update unless `AAI_GIT_WRITE=1` is set on that command. The
  update prompt's ask-nothing licence was written when there was one hook and
  was never revised, so a consumer refreshing documentation tooling met the
  guard for the first time as a refused commit. The install now discloses the
  guard and what it does to `refs/heads/main`.
- **Per-hook selection.** `install-pre-commit-hook.sh --hooks index` or
  `--hooks ref-guard` (and `-Hooks` on the PowerShell twin) installs or
  uninstalls one hook without the other. `--print <hook>` emits either hook's
  body for a manual merge; previously only the docs-index body could be
  printed, so a consumer with a foreign pre-commit hook could not hand-merge
  the guard at all.
- **A decline that survives an update.** `--decline-ref-guard` removes the
  guard and records `ref_guard: declined` in `docs/ai/docs-audit.yaml`, which
  `/aai-update` does not overwrite. A later plain install honours that
  declaration and says why it skipped; `--arm-ref-guard` and `--force` both
  still install. The reader fails closed: absent, indented, commented or
  invalid all mean armed.
- **`/aai-doctor` CAT-17 tells three states apart** — armed, deliberately
  declined, and unarmed by accident. A project that declines is no longer
  counted as an issue forever. An actually-installed or foreign hook still
  outranks the declaration.
- **Consumer-visible side effect, stated rather than hidden:** declining
  creates `docs/ai/docs-audit.yaml` if it is absent, and the existence of that
  file switches `docs-audit --check` from report-only to enforced. The install
  now seeds it from the shipped template and prints the same disclosure the
  sync path prints.
- **The release fallback reports its own failure.** `aai-release.sh`'s fallback
  ran `git branch` and `git reset --hard` with no return-code check under
  `set -euo pipefail`; the PowerShell twin threw past its own incomplete flag.
  Both were silent; both now report.
- Spec: SPEC-0184, ceremony 2, TDD, 41 Test Plan rows each holding a mutation
  that reddens it, six amendments, three validation rounds and two code review
  rounds.


## [v2026.09.21] — feat(ceremony): the close ceremony, docs audit and generated pages agree with git (CHANGE-0188-close-ceremony-sweep / SPEC-0182-spec-close-ceremony-sweep)

- **`ride-select.mjs`'s roadmap gate now admits only the FIRST unfinished
  capability pair** (previously any capability anywhere on the roadmap
  passed) — a vendoring project may see a `gate`/`validate` refusal it did
  not see before; re-run against your own `docs/ai/roadmap.yaml` after
  updating.
- **`docs-audit.mjs --check --strict` now hard-fails a near-miss
  (present-but-unparseable) AC table for any NON-terminal document** —
  draft/proposed/accepted/implementing/frozen only; a done/deferred/
  rejected/superseded/legacy/current document with the same shape stays
  report-only.
- **New hard gate `check-vendored-script-deps.mjs`** (`core:`,
  `aai-hygiene-pack`) refuses a test fixture that vendors an AAI engine
  script without also vendoring its real, transitive dependencies — closes
  the class of bug behind a `ride-select.mjs`-vendoring regression this
  ride hit twice on its own fixtures.
- **The post-open bot-review sweep is now a recorded, machine-checked
  claim**: `append-event.mjs --event pr_sweep` writes a validated record,
  `lane-gate.mjs --sweep-check` reads it back, and `claude-hook-gate.sh`'s
  `merge` gate denies (fail-open on an unreadable ledger) a merge with no
  matching, consistent record for that PR and lane.
- **`close-work-item.mjs` gains `--paired <doc>`**, closing a second,
  paired document in the same transaction as `--ref` (mutually exclusive
  with `--stamp-pr`).
- **`follow-ups.mjs verify-closures`** now refuses a blind run (no `--ref`)
  and an over-cap run instead of silently truncating.
- **`spec-amend.mjs`**: a renumbered frozen spec now restamps its own
  cross-references atomically instead of refusing the amendment outright.
- New CI workflow `.github/workflows/docs-numbering.yml`; new refusal
  `pr-platform.mjs --check-shared-page-conflicts` names the open PRs a push
  regenerating a shared generated page (INDEX.md, the overview, the
  factory report, ...) would turn CONFLICTING.
- `docs-audit` now reports a present-but-unparseable AC table instead of
  silently reading it as absent, and reconciles duplicate document ids by
  multiplicity; `docs-canon.mjs` stages its own writes and both sides of
  every move; INDEX and the overview page now derive from git-tracked
  content only, so an untracked draft can no longer leak into a committed
  index.

## [v2026.09.21] — feat(gate): a test is admitted only with the mutation that reddens it (CHANGE-0187 / SPEC-0181)

- **`mutation-run.mjs`** applies a named mutation (`--sed`, a JavaScript RegExp,
  or `--patch`) in an isolated clone of the dirty working tree, runs ONE selected
  test, and writes `docs/ai/tdd/<spec-id>/mutation-<TEST-id>.txt` with a fixed
  header and one of three verdicts: `RED`, `STAYED GREEN`, `INCONCLUSIVE`. It
  refuses an unknown selector and a no-op mutation, proves the shipping tree
  untouched with a tree hash, stores patches beside their records, rotates and
  never deletes, and `--replay` re-runs every record (exit 4 = inconclusive,
  never conflated with a regression).
- **`mutation-gate.mjs`** refuses a TDD spec (marker `mutation_gate: v1`) whose
  Test Plan has a row without a `RED` record whose commit is an ancestor of
  HEAD and whose `target_sha256` still matches the live target (`STALE`
  otherwise); it names every offending row, exempts deferred rows by name,
  and degrades by name where evidence cannot exist (CI, pre-marker specs).
- **The close ceremony runs the gate** (`close-work-item.mjs`, new exit 8, dial
  `mutation_gate`: core ships `enforce`, an absent key is `report-only`);
  spec-lint checks the new Test Plan `Mutation` column (columns resolved by
  name); SKILL_TDD, VALIDATION and ROLE_COMMON name the runner and the replay
  (+1023 B, ledger trued up).
- **CHANGE-0181 closed in the same ride**: a frozen spec carries
  `frozen_sha256` over its contract projection, and `spec-amend list --strict`
  refuses an undisclosed post-freeze edit with the runnable `add` line that
  clears it; legacy specs degrade by name (174 today), a missing specs dir is
  refused. It bit on its first ride: the PR-ceremony allocator rewrote this
  spec's own paths and the gate made us disclose it.
- **Every suite refuses an unknown test name**: a corpus guard scans the tree
  for the positional-dispatch idiom (50 suites), 15 fail-open suites fixed.
- **Found on the way**: branch-guard TEST-408 pinned one pre-change blob and a
  moving ref (red in every isolated clone since PR #381) — now one pinned
  tree; the gate's own suite skipped itself in clones; a rotated patch archive
  could be overwritten.
- **The close-time usage-capture gate knows the field its canon writes**:
  `tokens_total` (SPEC-0178) counts as usage capture; the gate had refused all
  21 runs of this ride.
- Spec: SPEC-0181 (spec-mutation-gate-for-tests), ceremony 2, TDD, 50 Test
  Plan rows each RED-recorded by the runner and replayed 50/50, twelve
  validation rounds (1, 6, 10 and 11 FAIL — the last two forged a RED through
  the `--patch` seam, which now has two guards and seven test arms), two
  review rounds, seven remediation rounds (the seventh for six PR-bot
  findings, Codex four / Copilot two). Registry: 4 closed, 19 left open under
  this ref (P2: `fu-writerecord-rotates-before-patch-copy`,
  `fu-numbering-rewrites-frozen-spec-body`, `fu-mutation-target-symlink-unchecked`);
  12 candidates weighed in the spec and left open with a reason each.
  Wave 3 ride 4, paired with CHANGE-0181.

## [v2026.09.21] — feat(tests): the test framework is fast, hermetic and honest about what it ran

- **Refilling queue instead of wave barriers** in `tests/skills/test-framework.sh`
  with a rolling attribution window: a suite that writes the shipping repository
  is still caught, re-run serially and named, siblings are never blamed. Full
  sweep 1632 s → 897 s (93/93, width 8, 55 %). CHANGE-0166 closed; intake CHANGE-0185.
- **CHANGE-0180 (P1)**: `branch-guard.mjs --pin` / `--verify-pin` (detached /
  renamed / concurrent = exit 5 / 6 / 7), re-checked by `check-committed-scope`,
  `close-before-push-guard` and `close-work-item --expect-branch`; a per-worktree
  session lock keyed on pid liveness (`lib/session-lock.mjs`). Armed in the
  ceremony: SKILL_PR pins at step 0 and passes `--expect-branch` at 4a/4c/5,
  SKILL_WORKTREE acquires and releases the lock. A project that never pinned
  sees a NOTE, never a refusal.
- **The "CI-load-only" layer-profiles failure has a cause and a fix**: under
  `pipefail`, `aai-sync.sh` tested core membership with `printf | grep -q`;
  `grep -q` closes the pipe on the first match, printf dies with SIGPIPE, and
  a core-listed file is pruned as "not core" (the MISSING / non-idempotent
  reds on PR #376 and this PR). Membership tests are here-strings now, no
  `| head -n1` decisions remain, and three tests (a core list larger than the
  pipe buffer, a 200 KB `.gitignore`, a static ratchet) redden on any restored
  pipe. Round 8's `cp -a` retry was a false cause and is withdrawn. The CI runner ignores SIGPIPE, so there the same class shows as EPIPE; the
  doctor's CAT-17 probe now hands a hook its input as a file and judges it by
  its exit status (a hook that never reads its input was reported
  "unverifiable (EPIPE)" instead of "not a guard").
- **Honest gates**: pipe-into-early-closing-reader (`grep -q`/`-m`/`--quiet`/
  `--silent`, any spelling, or `head`) drained to zero — the narrow copied
  echo/printf idiom (202 → 0, DEBT-0006) was drained in the original ride;
  round 10 found the FULL class (273 `grep -q`/`-m` sites + 116 `head` sites,
  any producer) still live in the suites (CI reds on 1aab60bb) and drained
  it too, behind new `qgrep`/`qhead` drop-ins (`tests/skills/lib/pipe-
  safe.sh`) with the ratchet's gated pattern widened to match (superset, not
  just the narrow idiom, now at zero); 8 shipping scripts (19 sites) fixed, `pre-commit-checks.sh` (7 sites, an L3 surface) deferred by name under `fu-pre-commit-checks-pipe-grep-q`
  the same way `aai-sync.sh` was in round 9 (here-strings, no suite library
  sourced); nine self-comparing guards got negative controls and fail closed
  (DEBT-0004); six brittle pins assert the property; a degenerate-pass ratchet
  (26) and six LEARNED-guard lints (bash-3.2 local, cd-to-underived, immutable
  pin, deny-by-default mocks, absence without control, external runner) at
  zero on the live corpus; 22 of 23 CLI `main()` guards resolve via realpath
  (`allocate-doc-number.mjs` is L3, filed).
- **Isolation, seeding, tripwire**: bases forgotten per entry, INT reaps the
  group before cleanup, partial seeding reported, hidden suite runs noted,
  tripwire pre-dirty accounting and degrade-on-suite-line, fixture dirs
  registered in a file; four withdrawn claims corrected in place.
- **Wrapper default timeout 300 → 3000 s** on `.sh` and both `.ps1` paths, with
  a named watchdog line; TDD and VALIDATION prompts select suites the way CI
  does; validation and TDD suite selection wired to `select-suites.mjs`.
- **Registry**: 48 follow-ups closed with a test each, 36 dropped with a
  recorded reason; ISSUE-0039/0041/0043/0044 and DEBT-0004/0006 resolved;
  GitHub #368 rejected (prose-free friction issue, CHANGE-0179 owns the class).
- Spec: SPEC-0179 (test-framework-sweep), ceremony 2, TDD, 60 numbered tests
  (401–466), one mutation per test, seven validation rounds (rounds 6–7 as
  `--force` re-validations), two review rounds, nine remediation rounds.
  Wave 3 sweep 2.
  Merged by the orchestrator under the wave-3 mandate of 2026-09-13.
## [v2026.09.21] — fix(dispatch): the dispatch loop and STATE say the truth about the ride they are running

- **A stale pass routes to Validation by rule** (rule 11s): a verdict whose tree
  hash moved is no longer an advisory the LLM may ignore; the tick names the
  rule and carries `restamp_requires_confirm` without `--confirm`.
- **`set-focus` leaves nothing of the previous scope**; **`clear-focus`** plus a
  terminal phase `closed`, run by the close ceremony (SKILL_PR step 4c), so a
  closed ride never publishes as in flight on the overview.
- **The single-writer guard asks WHICH file**: a role's own scratch `--state`
  is writable under `AAI_ROLE=subagent`, the shipping STATE (by real path, so
  a directory symlink into `docs/ai` is refused) and any other project's STATE
  are not. The three CORE suites pass under the marker with no scrub.
- **`append-run` derives `usage_basis` (field / note / absent)** and prints one
  line on absent, never silently costless; **`amend-run`** fills a missing
  token total once and refuses to change a recorded one.
- **One clock**: `lib/iso-time.mjs` at second precision for STATE, EVENTS,
  follow-ups, spec-amend and update-check (the validation-waiver round trip
  forces seconds).
- **Heartbeat**: liveness probe by `--max-age-seconds`, slot collisions named,
  GC on read, `writer_pid`; the orchestrator's liveness check no longer uses
  GNU `find` syntax.
- **`watch-ci.mjs`** watches a PR's checks after push with a deadline and an
  honest empty-checks state; **`check-dispatch-text.mjs`** refuses a dispatch
  that pre-rates findings; every `state.mjs` subcommand prints its own usage
  grammar on a bad call; the partial flush keeps the review gate; the
  committed-blob check distinguishes an append from a divergence on ledgers;
  `effort_*@` headers get a NOTE.
- **Registry**: 18 follow-ups closed with a test each, 13 rejected with a
  recorded reason (seven are owner sign-offs on old amendments); ISSUE-0040
  resolved except its third item, rejected.
- Spec: SPEC-0180 (dispatch-state-sweep), ceremony 3 (`state.mjs` is a
  protected surface), TDD, 25 tests, 44 mutations, six validation rounds
  (rounds 4–6 as `--force` re-validations). Wave 3 sweep 3. Merged by the
  orchestrator under the wave-3 mandate.
- Merge condition met in the same merge: sweep 2's `close-work-item` fixture
  gains a sibling `state.mjs` so its guard arm still fires (see the spec's
  Amendment "cross-sweep reconciliation").

## [v2026.09.21] — chore(roadmap): the mutation gate rides before the remaining wave-3 sweeps

- Owner decision (menu answer A, 2026-09-14): sweeps 1 to 3 each needed three
  to five validation rounds, mostly on controls that claimed a property they
  did not test. `mutation-gate-for-tests` now rides immediately after sweeps 2
  and 3, so the close-ceremony, ref-guard and friction sweeps run under a
  structural guard (spec-lint mutation section, one recorded mutation per
  TEST, dispatch text that pre-rates findings refused). `canon-is-a-build-artifact` moves to the end of
  wave 3. `hitl_decision` appended.

## [v2026.09.21] — chore(ledger): owner signs off seven post-freeze amendment follow-ups

- The owner accepted the fourteen amendment records tracked by seven
  `fu-amend-*` follow-ups as they stand (menu answer A, 2026-09-14): every
  one was additive-with-disclosure on a spec that has since shipped and been
  validated against the amended text. Records classified `--signoff owner`,
  the seven follow-ups closed, one `hitl_decision` appended. Amendments filed
  by the wave-3 sweeps stay unsigned-tracked for a later menu.

## [v2026.09.21] — fix(telemetry): run telemetry is recorded as fields, so cost and reliability stop depending on prose

- **`state.mjs append-run` takes fields** — `--harness`, `--tokens-total`,
  `--verdict pass|fail|none`, `--requested-model`, `--actual-model` — written
  on the `agent_runs` entry; `note` stays free text. `--harness` defaults to
  the detected harness. **BREAKING for hand-written role prompts:** a
  `Validation` or `Code Review` run appended without `--verdict` is refused
  (exit 2, named reason, STATE byte-identical). Every caller in this
  repository is wired (`SUBAGENT_PROTOCOL.md`, `ROLE_COMMON.md`); a downstream
  project with its own prompts must add the flag.
- **`metrics-flush` derives cost, model and reliability from fields first**,
  and from the old note markers only as a labelled fallback (`basis: field` /
  `basis: note`, one NOTE when they disagree). Cost is blended from the
  harness total with a declared `cost_blend.input_share` in `PRICING.yaml`
  and carries `cost_bounds_usd`. A downstream ledger's first flush after
  `/aai-update` turns `cost_usd` from null into a number for legacy rides, so
  pre- and post-update cost totals are not comparable (R8, disclosed).
- **The flush window no longer strands rides.** A ref is flushed on the
  latest of three sources — its per-ref verdict field, `last_validation`, or a
  durable `validation_verdict` pass event — and a stale pass event is refused
  whenever a newer fail exists anywhere for that ref (ts tie counts as
  contradicting; missing ts is fail-closed). 29 refs were stranded; the fix
  recovers 3 more than `--sweep` did, the other 24 carry no durable pass and
  stay stranded, disclosed. Closes `fu-flush-window-closes-on-verdict-reset`,
  `fu-reliability-marker-is-freetext`, `fu-flush-nulls-review-scope-before-pr`
  (the partial reset keeps `code_review.scope` and stamps `scope_ref_id`).
- **`harness` on friction observations** — derived from the environment,
  never taken from the caller, allowlisted through record, triage and upsert
  (nine persisted keys now; `FRICTION_PROTOCOL.md` D6 table derived-checked).
- Factory and metrics reports show which basis each number came from.
- Measured before: 135 of 138 ledger lines had null cost, 5 `VERDICT FAIL`
  notes without the colon were invisible, `validation_fails` 2 against
  `remediation_runs` 69.
- **Post-review (PR #378 bots)**: a per-ref `pass` stamp is vetoed by a newer
  same-ref global `fail`; `requested_model` / `actual_model` reach the ledger
  run entry; the preserved review scope binds to the current-focus ref when
  several refs flush together.
- Spec: SPEC-0178 (telemetry-fields-not-prose), ceremony 3 (`state.mjs` is a
  protected surface), TDD, 18 + 6 tests, 25 + 12 mutations, four validation
  rounds, two review rounds. Wave 3 sweep 1 (CHANGE-0183). Merged by the
  orchestrator under the wave-3 mandate of 2026-09-13.

## [v2026.09.21] — chore(roadmap): wave 3 — subsystem sweeps under the owner's "resolve everything" mandate

- **Roadmap re-cut as seven subsystem sweeps** (telemetry fields, test
  framework, dispatch/state, close ceremony, ref-guard + sync, friction
  channel, canon as artifact + mutation gate). One ride closes a whole
  registry bucket instead of one item; every item ends fixed-with-a-test or
  rejected-with-a-reason in the ledger. The 1:1 shape and `ride-select` are
  unchanged; each sweep is the capability of a pair.
- **Two `hitl_decision` records**: the one-off owner merge of PR #376
  (capability ride, CI green on the final head), and the wave-3 mandate
  ("bez ohledu na limity") extending the standing merge authorization to
  internal sweep rides; `update-installs-ref-guard-undisclosed` stays
  owner-merged.
- **24 machine-clustered `P2 backlog cluster` ISSUE drafts superseded**: they
  index the follow-up registry, they are not work; the items keep their own
  records and are closed by the sweeps that own them.
- Session record: `docs/project-sessions/2026-09-13-wave-3-subsystem-sweeps.md`.

## [v2026.09.21] — feat(routing): the dispatcher knows its harness, and MODEL_ROUTING binds tiers per harness

- **Every dispatch verdict carries `harness`** (`claude` / `codex` / `gemini` /
  `cursor` / `unknown`), detected once per process by a pure environment
  ladder in `.aai/scripts/lib/harness.mjs`: `AAI_HARNESS` override first, then
  the harness-specific markers, then `unknown`. The `--confirm` record-failure
  fallback verdict carries the same value (round-1 blocker, fixed at cause,
  revert reddens TEST-038).
- **`MODEL_ROUTING.yaml` is now harness-scoped (Mode B).** `tiers@<harness>:`,
  `roles@<harness>:` and `validation_alternate@<harness>:` bind each harness to
  its own vendor's ids, so a Codex loop is no longer handed
  `claude-opus-4-8` to ignore. Resolution order is documented (D4: the
  independence alternate is taken at or above the routed tier). A file with no
  `@<harness>` section (Mode A) is read exactly as before: byte-identical
  verdicts proved against the pinned pre-change script across six environment
  shapes, the additive `harness` key excepted (Spec-AC-06).
- **Validator independence resolves within the harness.** The alternate model
  is chosen from the same harness's map, never cross-vendor.
- **Claude premium is `claude-opus-5`** (the Fable id is absent from PRICING;
  longest-prefix would double recorded premium cost).
- **`--human` says truthfully why a model is unbound**: file absent, or file
  present with no section for the detected harness (review NB-4).
- **A malformed `@suffix` degrades loudly, never crashes** (Codex review on
  PR #376): the harness map is a null-prototype dictionary, so
  `tiers@constructor:` no longer throws and blocks every tick, and a suffix
  outside the closed set is ignored with one stderr NOTE, does not select
  Mode B, and leaves stdout and the exit code unchanged. `effort_*@` headers
  still fall through silently (`fu-routing-effort-suffix-unnoted`).
- **`generate-overview.mjs` names the main worktree, not the cwd** (Copilot
  review on PR #376): `project` in `overview-data.json` no longer churns to
  the sibling-worktree name (it had, in #326 and #337). Companion fix outside
  the frozen scope, disclosed in the spec's Amendment.
- **Known limits, filed**: the
  file is core-vendored, so `/aai-update` overwrites a consumer's copy — the
  header now says so (`fu-routing-file-overwritten-on-update`). Cross-harness
  behaviour is proved by environment simulation only; a live Codex/Gemini
  proof is `cross-harness-universality-proof` on the wave-2 list.
- Spec: SPEC-0177 (harness-universal-routing), ceremony 2, TDD; 13 tests
  (TEST-048..060), 35+ mutations, three validation rounds, one review round.
  Roadmap wave 2 pair 1, capability half (CHANGE-0182).

## [v2026.09.21] — fix(friction): the publish flow says what it filed, and what still needs doing

- **The confirmed-publish success line now names the issue URL** and states
  plainly that the record is prose-free by design and an analysis comment is
  required, with a runnable `gh issue comment` line. It is PRINTED, never run —
  proved by call log across ~20 publish runs (ISSUE-0082 / SPEC-0176).
- **The printed URL is certified before display.** Userinfo is refused raw and
  percent-decoded, the host is pinned to an exact `github.com`, the issue-number
  digit run is capped, and the owner/repo must equal the configured destination.
  Each refusal is named and distinct. This closed a leak the URL printing itself
  introduced: a credentialed or foreign-host URL was being echoed verbatim.
- **`runGh` surfaces why a call was refused** — one sanitizer, truncate-then-redact,
  first stderr line only. A GitHub rate-limit refusal now carries a hint saying
  `gh api rate_limit` does not reliably report this class, which is what actually
  misled the reporter.
- **The prepared draft carries an inert `## Analysis (reporter follow-up)`
  skeleton**, and the prompt and `--help` state the convention, so a first-time
  reporter is not left to infer it from having seen one.
- `evidence_ref` is kept but labelled reporter-local: it can point at a path no
  maintainer can open, which the source issue demonstrated on itself.
- Closes `fu-friction-issue-body-is-prose-free` and its correction: the source
  issue answers their complaint and refuses the remedy they imply.
- Upstream: `goodwind-cz/aai#371`. ISSUE-0082 / SPEC-0176.

## [v2026.09.21] — fix(close): the close ceremony fires from the merge, not only from /aai-pr

- **New `.aai/scripts/close-reconcile.mjs --range A..B`** reconciles a
  skipped close ceremony from the MERGE itself — git-only, no PR API, no
  `--ref`, so it works for a ride that never invoked `/aai-pr`. `--apply`
  SPAWNS `close-work-item.mjs`, never re-implements it.
- **`.github/workflows/close-gate.yml`** runs it on every push to `main` and
  FAILS loud. The existing docs-numbering job already ran a check here, but
  under `continue-on-error: true` — a warning on a green job was the reported
  silence (ISSUE-0081).
- **One arm, deliberately.** A two-arm design measured 1 true / 7 false over
  40 real pushes and was dropped on an owner decision; the shipped
  `frozen_work_merged` arm measured 4 true / 0 false over 200 pushes, firing
  on 1.0% of them.
- **`--apply` closes the spec+intake PAIR in one invocation**, and `--check`
  can no longer report CLEAN over a half-closed pair — the half-close left an
  intake `draft` with empty `links.pr`, verbatim the corruption this issue
  reports.
- **`umbrella: true` parents are exempt**, using `docs-audit-core.mjs`'s own
  predicate, so a live multi-phase parent is never closed by a child delivery.
- Known and disclosed: recall is 2 of 8 measured escapes (R9); the pairing
  keys on the `spec-<primary id>` convention, which 2 of 161 spec ids break
  (R8, `fu-close-reconcile-pair-id-convention`).
- ISSUE-0081 / SPEC-0175.

## [v2026.09.09] — fix(sync): identical files stay identical when a hash tool hiccups

- **`aai-sync.sh` no longer treats a failed content hash as "different".**
  Under `set -o pipefail` a transient `sha256sum | awk` fork failure
  (`|| return 0`) flipped the copilot shim from copy into merge and planted
  `docs/ai/project-overrides/` — the nested `aai-release` TEST-020 /
  `aai-layer-profiles` TEST-004 failure on selected CI (`core sync not
  idempotent`). Compare with `cmp`; an error is fail-closed. PowerShell
  `Test-FileContentDifferent` matches.

## [v2026.09.09] — ci(tests): selected suites share one concurrent sweep; ceremony leftovers stay selected

- **Selected CI is one framework invocation, not a serial `--skill` loop.**
  `skills-selected` accumulates `--skill <name>` flags and runs
  `test-framework.sh` once, so isolation clones ride the bounded-width wave
  path instead of paying a fresh clone-and-teardown per suite.
  `AAI_TEST_PARALLEL=4` is pinned on both skills jobs: a 4-core GitHub
  runner otherwise lands at `cpus - 2 = 2`, which is what made the nightly
  full sweep ~28 minutes.
- **Close-ceremony files no longer force FULL_RUN.** `.codex/skills/README.md`,
  `.gemini/skills/README.md` and `docs/ai/reviews/**` were unmapped, so a
  reviewed PR that only rewrote a generated skill index or dropped a review
  report paid the 90-suite sweep. They now map to `aai-hygiene-pack` (which
  already asserts on those paths) and, for reviews, also `aai-overview`
  (`generate-overview.mjs` reads the tree).

## [v2026.09.09] — fix(ship): the human gate moves to the merge, and an opted-in unattended ride answers its own quality questions

- **The consent gate moves from before the pull request to the merge, for every ride** (RFC-0014 D2). `/aai-ship` now opens the pull request on validation PASS with the review gate satisfied, with no question asked — a PR is reversible (closable, force-pushable, left unmerged), so consent belongs at the merge, the first genuinely irreversible step. `.aai/SKILL_PR.prompt.md`'s precondition and `.aai/AGENTS.md`'s commit gating policy both name validation PASS plus the satisfied review gate as the authority to commit, push and open the PR. Merging stays operator-only; `docs/CONSTITUTION.md` Article 7 is unchanged.
- **A new deterministic engine, `.aai/scripts/unattended-gate.mjs`, decides auto-versus-park for an opted-in unattended ride** (RFC-0014 D1) — never a role's self-assessment. It reads the mechanically stamped `[HITL-<n>]` trigger token against a frozen 13-row table: a QUALITY question (HITL-5, HITL-7 except `required`/ceremony 3, HITL-8, HITL-9) resolves autonomously and is recorded to `docs/ai/decisions.jsonl` before any verdict prints; a SCOPE, COST, IRREVERSIBILITY or GUARD question always parks for a human. `waived` is unreachable on every code path — HITL-9 always resolves `fail`, routing to Remediation.
- **Unattended never authors an intake and never starts without a declared run budget.** `unattended-gate.mjs preflight` refuses to admit a ride whose `max_run_tokens` and `max_run_cost_usd` are both zero (the guard the RFC called load-bearing but was not actually armed), refuses a raised `max_ticks`/`stagnation_limit`, refuses `max_prs` outside 1-5, and refuses a missing or nonexistent `--intake` path. `.aai/SKILL_LOOP.prompt.md` gains the `unattended`/`max_prs` parameters, an unattended branch on stop condition (b) that classifies-and-continues instead of exiting on an auto verdict, and a chaining branch on stop condition (c) that adopts the next roadmap ride only when its intake already exists on disk.
- **A morning summary, not a new artifact.** `unattended-gate.mjs summary --since <ISO>` renders the ledger's auto/parked decisions since a cutoff and names `gh pr list` for the pull requests, writing nothing.
- Refs: RFC-0014, SPEC-0174.

## [v2026.09.09] — ci(release): publish a GitHub release from a pushed tag

- **A tag-triggered release publisher.** `.github/workflows/release.yml` runs on
  every pushed `v*` tag and creates the GitHub Release using the built-in
  `GITHUB_TOKEN` (`permissions: contents: write`). This is the automation path
  that lets a release be published without any agent holding gh write
  permissions: an operator (or `aai-release.sh`) creates and pushes the
  annotated tag, and CI turns it into a published Release.
- **Notes come from the CHANGELOG, fail-closed.** The job extracts the matching
  `## [<tag>]` section(s) from `CHANGELOG.md` — the same source
  `aai-release.sh --notes-file` uses — and falls back to auto-generated notes
  only when that section is genuinely absent. A missing CHANGELOG or an awk/IO
  failure fails the job instead of publishing truncated notes.
- **Create is the idempotency gate.** A pre-check of `gh release view` skips
  work when the release already exists; a failed `gh release create` is still
  treated as success when the release is then visible, so a concurrent
  `aai-release.sh --confirm` publish cannot flake the workflow.

## [v2026.09.08] — feat(factory): a ride that finishes, measurably

- **A ride leaves nothing behind.** Before a push, a gate checks four things:
  no uncommitted files, no document still open for work that shipped, no
  outstanding audit finding, and no follow-up the ride filed about its own
  ceremony. If any holds, the push stops and names what is left. It runs on the
  real path, not only in tests.
- **The whole journey is scripted and timed.** One command drives a throwaway
  project from intake through freeze, commit, merge, close and audit with input
  closed, and reports steps run, failures, and how many times something asked a
  question. Current answer: 40 steps, 0 failures, 0 questions.
- **Documentation changes stop paying for a full test run.** Two file families
  were missing from the suite-selection map, so any change touching them
  escalated to the ~25-minute full sweep. They now map to the suites that
  actually read them; replaying two real past pull requests selects real suites
  and never escalates.
- Refs: PRD-0001, SPEC-0172, PR #355.

## [v2026.09.08] — fix(harness): aai-sync manages the .agents/skills mirror

- **`.agents/skills` is now synced and gitignored like every other mirror.**
  `aai-sync.(sh|ps1)` propagated only `.claude/.codex/.gemini` skills, yet
  `.agents/skills` is the mirror modern Gemini CLI (v0.24+) and Cursor read as
  their PRIMARY discovery path. A downstream project left with a stale,
  sync-unmanaged `.agents/skills/` shadowed the freshly-synced per-harness
  copies — old skills won and newer skills (for example `aai-pr`) never
  surfaced in `/skills list`.
- **Both engines fixed at parity.** `.agents/skills` is created, copied
  wholesale (with the same overwrite-conflict advisory as the other mirrors),
  and added once to the managed `.gitignore` block and its de-dup list, in the
  bash and PowerShell sync paths alike. A stale target mirror is refreshed on
  the next `/aai-update`.
- **Guarded.** `tests/skills/test-aai-sync-seed.sh` TEST-022 asserts the mirror
  is propagated, gitignored exactly once, skill-set-equal to `.gemini/skills`,
  refreshed from a stale copy on re-sync, and handled by the `.ps1` engine.

## [v2026.09.08] — docs(research): where the factory's tokens actually go, measured

- **A reproducible measurement of this repo's own token spend.** A new
  `docs/analysis/mechanical-context-offload/ledger-token-attribution.mjs`
  re-derives the whole baseline from `docs/ai/METRICS.jsonl` and reconciles
  every grouping against the total, so the numbers in the findings can be
  re-run rather than trusted.
- **The honest bound is 0% to 21% of runs, or 29.4% of tokens.** No per-tool
  attribution exists anywhere in the ledger, so the mechanical share is stated
  as a proxy upper bound with its method, over a denominator of 611 runs — not
  the 384 that carry a usage marker. The 227 uncovered runs are reported, not
  dropped.
- **The pre-tool-block pattern is available-with-cost, not free.** Read from
  the published `shunt` plugin source rather than from an article: the
  mechanism is a mid-session model flip by construction, which conflicts with
  this repo's own no-mid-session-flip prompt-cache rule, and it is
  Claude-Code-only rather than harness-universal.
- **Harness-universal routing is a contract already violated in practice.**
  `MODEL_ROUTING.yaml` binds Anthropic ids only and no `--harness` reaches
  dispatch, while cross-vendor runs already sit in the ledger. The
  suffix-key proposal is recorded as `undecided`, not upheld — only one of its
  three named falsifiers was genuinely tested.
- **Five sized follow-ups, none filed.** Every recommendation is labelled
  `suggested:` and verified absent from the registry, so nothing claims a
  tracking id it does not have.
- Refs: RES-0002, SPEC-0173.

## [v2026.09.08] — fix(live): the page shows what is running, not what once ran

- **The Agents table stopped being a graveyard.** It listed heartbeat slots
  whose processes had exited days earlier — on 2026-09-06 three rows dated
  2026-09-03/04. Slots older than an hour are now withheld and reported as a
  count with the age of the newest, so nothing is hidden silently. The 120 s
  stale mark still only MARKS: a role that pauses to think for ten minutes never
  disappears, because hiding is more destructive than marking.
- **A Live sessions table.** The page already loaded harness, project and state
  per session and threw them away to render the sentence "N active of M". It now
  renders a row per running session with the scan time they came from, and keeps
  finished ones as a count.
- **`heartbeat.mjs read` names a prefixed entry it cannot interpret**, instead of
  ignoring a file the GC beside it is free to delete. In-flight `atomicWrite`
  temps are excluded — the page reads every five seconds while roles write, so
  reporting those would flag healthy writes — and the list is capped.
- Recorded, because it cost a design: the `pid` in a slot is the pid of the
  short-lived process that WROTE it, not of the agent. The first implementation
  probed it, measured "0 live, 3 dead" against the real repository, and that
  looked exactly like success while being total blindness. A heartbeat's
  liveness signal is that a working role refreshes it.

## [v2026.09.08] — fix(canon): a lesson that must hold downstream is a guard, not a note

- **Operator contract rule 5** (`.aai/AGENTS.md`, vendored by `/aai-update`):
  anything that must behave correctly *wherever AAI is installed* is implemented
  as a guard in the vendored layer. `docs/knowledge/LEARNED.md` records only what
  is local to this repository and its environment. The split was not theoretical:
  the file has said since 2026-07-03 that a content check must read the staged
  blob, and the same mistake shipped twice on 2026-09-06 (PR #346, PR #347).
- **NEW `check-committed-scope.mjs`** — for every in-scope path, what the commit
  carries must equal the worktree. `git add` handed a path something already
  renamed aborts the WHOLE add, and the commit still looks plausible because
  other steps stage files of their own; `git status` cannot tell that apart from
  a later edit, only the blob can. Wired into `SKILL_PR` as step 4a, after the
  commit and before the push, with `--strict` so a path missing from the commit
  fails rather than degrading to a pass. The comparison is `git diff`'s, not a
  hand-rolled byte compare: git knows its own CRLF filters, file modes and
  symlinks, so the guard does not STOP every PR on a Windows checkout.
- **The release cut names an omitted PR.** `aai-release.sh` lists, under
  `## Preconditions` and on the real `--confirm` cut too, every PR merged since
  the previous tag with no matching rolled-up section. It NAMES and never blocks
  — a release has one shot. `v2026.09.06` would have shipped notes omitting the
  three things an operator would have noticed.
- **`LEARNED.md` triaged**: all 15 dated entries now carry `[local]` or
  `[guard → <id>]`, every guard pointer resolves to an open follow-up or a
  shipped script, and no entry text was removed — asserted against an immutable
  pin, not promised.
- **The dashboard can see the test sweep.** `/aai-live` reports the run on disk:
  suites started, done and failed, the newest one and its age, whether the run
  is still going, and whether it has finished. It reads the `<suite>.log` and
  `<suite>.result` markers the framework already writes, so the longest job in
  the factory stopped being the one thing the page could not show. No expected
  total is published, because nothing on disk states one while a run is in
  flight — the counts are measured, not estimated.

## [v2026.09.06] — feat(live): a locally served live page of agents, waits and ages

- `/aai-live` starts a loopback-only, Node-stdlib-only, zero-token HTTP server
  and prints one URL. The page shows, in this order: what waits on the owner
  (the pending `human_input` question and how long STATE has carried it), every
  role with a live heartbeat (ride, role, last message, age; stale after 120 s
  and marked, never hidden), then sessions and spend. It polls itself every 5 s
  and keeps the last data when the server dies.
- Sources are reused through their own CLIs, never re-parsed: `heartbeat.mjs
  read --json`, STATE's `human_input` block, and `generate-live-status.mjs
  --data-only` with its index cache redirected to `os.tmpdir()`.
- `--host` beyond loopback exits 2; a busy port exits 1 naming the port.
- CHANGE-0173 / SPEC-0167 (#344).

## [v2026.09.06] — feat(roadmap): rides come from the roadmap, and every maintenance ride is paired with a capability

- `docs/ai/roadmap.yaml` is the machine form of the owner-ranked roadmap, in a
  closed shape: duplicate keys, duplicate sections and a budget other than 1 all
  refuse.
- `ride-select.mjs` adds `validate`, `next` (capability first unless it has
  already started, then the maintenance half) and `gate`, which denies by
  default: a maintenance ride whose paired capability has not started, an
  off-roadmap fix (with the exact `follow-ups.mjs add` remedy), a ref already
  done, and an unreadable roadmap. `--override "<reason>"` is logged to
  `EVENTS.jsonl` with the git actor slug, never silent.
- The gate sits in `orchestration-dispatch.mjs` rule 4a, where the AUTONOMOUS
  path picks rides — prompt wiring alone gated only the first ride of a loop. A
  project with no `roadmap.yaml` is not gated (opt-in downstream); a present but
  invalid roadmap fails closed.
- `.aai/AGENTS.md` gains `### Operator contract`: internal work without asking,
  questions as menus, two review rounds max, roadmap-driven rides 1:1.
  `VALIDATION.prompt.md` c2 carries the two-round STOP.
- CHANGE-0174 / SPEC-0168 (#345).

## [v2026.09.06] — feat(live): answer a pending decision from the dashboard

- The page gains a write surface: a pending `human_input` can be answered from
  the browser. It is a SECOND TRANSPORT for the existing async-HITL channel, not
  a second resolution path — the answer is appended to the gitignored
  `docs/ai/hitl-answers.jsonl`, and `hitl-channel.mjs poll` surfaces it in the
  same `{status:'reply'}` shape a GitHub reply produces, so SKILL_HITL is
  unchanged. When both transports answered, the EARLIER wins and `source` names
  which; a local answer also survives GitHub being unreachable.
- **Loopback is not a CSRF control.** Any page the operator has open can POST to
  `127.0.0.1`, and a CORS-safelisted `text/plain` body needs no preflight — two
  independent reviews proved a cross-origin write. The surface now checks
  content-type, `Origin`, `Sec-Fetch-Site` and `Host`, routes only POST, caps
  the body, requires a string answer and a token that can be polled back, and
  answers 409 when nothing is pending.
- `resolve` now APPENDS a resolution marker instead of rewriting the ledger: the
  rewrite lost an answer appended during it, returning 200 while the decision
  never reached `poll`.
- Parsed option BUTTONS are deliberately NOT in this release — the parser both
  invented options from prose and dropped real ones phrased as questions, so it
  was split out as CHANGE-0176. The page ships the free-text box.
- CHANGE-0175 / SPEC-0169 (#346).

## [v2026.09.06] — fix(feedback): the friction upsert channel can actually file an issue

- `.aai/scripts/aai-feedback-upsert.mjs` passed `--state all` to `gh search
  issues`, a value the CLI rejects (`{open|closed}`). The dedup search failed on
  every invocation, the fail-closed guard correctly refused every create, and the
  sanctioned upstream feedback channel (RFC-0012 Phase 2c) had never been able to
  file a single issue. The flag is dropped; omitting it searches all states.
- `gh issue create` refuses an unknown label, and the configured `aai-friction`
  label does not exist in the destination. Labels are now checked against the
  destination and the missing ones DROPPED with a named reason, so a cosmetic
  label can never cost an observation. The dedup keeps failing CLOSED — a
  duplicate issue is a real harm, an unlabelled issue is not.
- A repeat confirmed publish of the same fingerprint could file a duplicate,
  because GitHub's search index lags a freshly created issue. A local-ledger gate
  now precedes the network dedup.
- The suite's `gh` mock exit-0'd for every argv, so it could attest that `gh` was
  called but never anything about the call itself. It now pins the EXACT argv the
  engine may emit — four flag skeletons, including the `auth status` preflight —
  and refuses everything else, while the mutating create's destination, title,
  filed body and redaction are pinned by their own case. Four successive
  allowlist versions were each escaped through a door they did not enumerate.
- `.aai/feedback.yaml` sets `triage.mode: review`, enabling the approval-gated
  channel. A publish still requires an explicit `--publish <fp> --confirm`.

## [v2026.09.06] — feat(canon): an unsigned post-freeze spec amendment files a tracked item, not just a sentence

- NEW `.aai/scripts/spec-amend.mjs` — a fail-OPEN writer plus a fail-CLOSED
  detector for post-freeze spec amendments. `add --signoff none` appends the
  `spec_amendment` record AND manufactures the `fu-amend-…` follow-up naming the
  sign-off still owed, in one invocation; it never refuses for a missing tracked
  item, so it cannot strand an autonomous ride at the moment a frozen spec
  proves incomplete. The item's id keys on the spec's frontmatter `id`, fitted
  to the registry's 40-char grammar (so it may be shortened or hashed — let the
  script derive it). `list --strict` exits 1 on any untracked or unclassified
  amendment and runs at the PR/close gate.
- `classify --signoff none` co-creates the tracked item too, so ONE call takes a
  record from `unsigned-untracked` or `unclassified` to `unsigned-tracked` and
  the gate to exit 0 — and the refusal PRINTS that runnable line per offending
  record, already carrying its `--ts`/`--ref`. A fail-closed gate whose named
  remedy leaves it refusing is the same defect as an amendment whose disclosure
  has no outflow, one level up, so the refusal now also names `spec-amend add`
  and `follow-ups.mjs add` as the two commands that do NOT clear it.
- The classifier is the `owner_signoff` FIELD, never heading text and never
  prose: three buckets, with an absent key landing in its own `unclassified`
  bucket rather than being guessed either way. Every query parses JSON per
  line — a tight grep for `"type":"spec_amendment"` counted 4 of the 10 records
  on the live ledger, because six serialize the key with a space.
- `.aai/system/AUTONOMOUS_LOOP.md` section 6a states the additive-with-disclosure
  convention for the first time (it had zero hits anywhere under `.aai/`) and
  names SPEC-0132's amendment as a genuine OWNER decision, citing its
  `hitl_decision` record — explicitly NOT precedent for proceeding unsigned.
  A deny-by-default sweep over `.aai/**`, matched on repo-relative paths, keeps
  the precedent chain from re-forming.
- Back-classified the ten standing `spec_amendment` records and surfaced the
  nine unsigned ones (SPEC-0153, SPEC-0161, SPEC-0162, SPEC-0163, SPEC-0164) as
  five open owner obligations. Done purely by APPEND — the existing records are
  untouched, no amendment is reversed, and no frozen `status: done` spec body
  was edited.
- FIX `follow-ups.mjs verify-closures` — the `none` sentinel existed only for
  the heading claim shape, so "Registry items closed by this scope: none."
  followed by prose naming OPEN items read as four false closure claims through
  the inline shape. Both shapes now share one sentinel predicate.
- CHANGE unsigned-spec-amendment-has-no-outflow / SPEC
  spec-unsigned-spec-amendment-has-no-outflow.

## [v2026.09.06] — feat(heartbeat): a long-running role writes progress the observer can read without asking the orchestrator

- NEW `.aai/scripts/heartbeat.mjs` — an advisory, machine-written progress
  signal a dispatched role emits at its own checkpoints, readable from a
  second terminal with one command. `write --ref <R> --role <Role> --message
  <text>` stores one JSON file per slot; `read [--json] [--ref <R>]` prints
  them. Node stdlib only, zero deps, built on `.aai/scripts/lib/runtime-file.mjs`
  (`atomicWrite`, `loadOrDegrade`, `reapAsides`) per that library's CONVENTION
  PIN, and on `lib/cli-pipe-guard.mjs` so the output survives a pipe.
- Storage is `<git-common-dir>/aai/heartbeat/hb-<slot>.json`, resolved from the
  script's own location so the caller's cwd is irrelevant. That location is
  worktree-independent BY CONSTRUCTION: `git rev-parse --git-common-dir`
  prints `.git` from a main checkout, `../.git` from a subdirectory and an
  ABSOLUTE path from a linked worktree, and all three `path.resolve` to one
  place — so a role writing inside its worktree and an operator reading from
  the main checkout hit the same file. (`path.join` does NOT: it glues the
  absolute spelling onto the worktree root. `tests/skills/test-aai-heartbeat.sh`
  TEST-001/002 cross that seam with a real `git worktree add`.) It is also
  structurally uncommittable — nothing under `.git/` can enter the index — so
  this change adds no `.gitignore`, `RUNTIME_IGNORE.list` or
  `DOCS_AI_CANON.list` entry. `AAI_HEARTBEAT_DIR` (or `--dir`) overrides the
  directory; an EMPTY value is refused at usage grade, because `path.resolve("")`
  is the current directory and silently aiming the write — and its 24-hour GC —
  at the caller's cwd is not an override anyone asked for. Every file this
  script writes carries the `hb-` prefix, and both the GC sweep and the `read`
  listing are bounded to THAT PREFIX — not to ownership. A caller-named
  directory keeps everything that does not start with `hb-`; a stale file that
  does start with `hb-` is reaped even if this script never wrote it, so a
  shared directory has to leave that prefix free. The two bounds are not
  identical: `read` additionally requires a `.json` suffix, so a prefixed
  NON-json file is reaped without ever having been listable. Filed as
  `fu-heartbeat-read-narrower-than-gc` (P3) rather than closed here —
  narrowing the sweep to `.json` instead would strand the abandoned
  `.tmp.<pid>.<seq>` temps forever, so the fix widens `read` and wants its
  own RED. (Shape-gating the reap was
  considered and rejected: it cannot cover the abandoned `.tmp.<pid>.<seq>`
  temps the sweep exists to collect.) The window is symmetric, so a
  future-dated `hb-` file is stale too — a far-future mtime must never wedge a
  GC.
- What it proves, stated honestly: SOME process existed, ran in worktree `<w>`
  at pid `<p>`, and wrote at time `<t>`. That POSITIVE half is what the
  mechanism surfaces. What it does NOT prove: WHICH process. `pid` and
  `worktree` identify a writer, not the dispatched one; nothing stops the
  orchestrator writing a slot itself, so a present slot is corroboration rather
  than proof. And it proves NOTHING BY ITS ABSENCE, by construction: a missing
  slot is produced identically by an announced-but-never-made dispatch, by a
  role that has not reached a round boundary yet, by a role in a separate clone,
  and by any role whose write hit a degrade — every degrade exits 0 and writes
  nothing. Absence is the one observable this design refuses to interpret; an
  absent heartbeat is silence, never a finding. Nor does it prove the `message`
  text is accurate — the timestamp is the trustworthy field, the prose is the
  role's own self-report.
- Two failure grades, deliberately separated. A caller that cannot identify
  itself is a WIRING bug and REFUSES loudly (exit 2, its own literal message);
  every runtime condition — no git, unwritable directory, failed sweep —
  exits 0 with `heartbeat: degraded — <reason>` and writes nothing, so a role's
  own outcome can never move because of a heartbeat. A cold `read` prints
  exactly `heartbeat: none recorded`; a corrupt slot is NAMED and the readable
  slots beside it still print.
- Deliberately absent: no `clear`, no lease, and NO stale/stuck verdict.
  `read` prints `age_seconds`, a fact, and defines no threshold — inventing one
  would be the first step toward something a gate could learn to read.
  `test-aai-heartbeat.sh` TEST-012 makes "no gate reads this" MECHANICAL, and
  DENY-BY-DEFAULT: it sweeps every `.mjs`/`.sh`/`.ps1` under `.aai/scripts/`
  (118 files) and allowlists exactly one — `heartbeat.mjs` itself. An enumerated
  list of gates was the first shape, and its forgotten member was the hole: a
  planted reference in `lane-gate.mjs` left it green.
  `generate-live-status.mjs` was allowlisted in the first deny-by-default round
  and has been removed from the allowlist: it carries zero heartbeat references,
  the panel seam is explicitly not built here, and pre-authorising an unbuilt
  seam only costs the coverage that would catch it.
- `.aai/VALIDATION.prompt.md` step 5 gains one sub-item, `c3 PROGRESS
  HEARTBEAT`, at the per-round boundary — the only role prompt wired in this
  scope, since its full-sweep rounds are the most reproducibly long operation
  observed. The other long roles stay silent until separately priced.
- Lives BESIDE `.aai/scripts/generate-live-status.mjs`, not inside it: that
  generator observes the harness from outside and answers "what is running now
  and what did it cost", while this is written by the role about its own ride
  semantics. `read --json` emits `{slots, degraded}` using that generator's own
  `degraded`-array convention, as a cheap future seam only.

## [v2026.09.06] — fix(pr-gate): let the PR gate read the proof the metrics flush archived

- `.aai/scripts/metrics-flush.mjs` `applyPartialReset` now APPENDS one durable
  archive record per ARCHIVE-ELIGIBLE reset ref to the reset note it already
  writes: `[AAI-VALIDATION-ARCHIVED v1 ref=<REF> at=<ISO>]`. The instant is the
  same `nowIso` already stamped into `last_validation.run_at_utc` and sliced
  into the ledger entry's `date_utc` — one instant, three places, one
  transaction. The existing `reset after flush of <refs>` prose and the
  preserved-waiver clause stay first and unchanged.
- ARCHIVE ELIGIBILITY IS NOT RESET ELIGIBILITY. A record claims a validation
  PASS existed and merely MOVED to the ledger, and only the flush's DEFAULT
  gate establishes that. Eligibility is therefore an ALLOWLIST: the default
  predicate (a live `pass` naming the ref, a pass-or-waived `code_review` where
  required, a recorded agent run) is evaluated for EVERY ref the flush
  completes, and only the refs that satisfy it get a record — whichever lane
  completed them. The two lanes that do not establish a PASS both archive
  nothing: `--sweep` substitutes a durable `work_item_closed` event plus
  `status: done` for the PASS, and the RESUME branch (`inLedger.has(ref)`,
  which short-circuits BEFORE either gate) completes the reset for any ref that
  merely already has a ledger line — a swept line, or any earlier same-day one.
  Those refs reset byte-identically and archive NOTHING, while a ref that does
  satisfy the default gate still archives, including when it is being resumed
  after an interrupted flush. Without this, a sweep — or a plain re-flush after
  a crash, or a plain flush over a pre-existing same-day ledger line — would
  have handed a ride that never validated an opening it never had, and since
  the same reset zeroes `code_review.required`, both `aai-pr` preconditions
  would have read satisfied for a ride that satisfied neither.
- `.aai/scripts/validation-waiver.mjs` gains an ARCHIVE LANE inside the one
  `evaluateGate` predicate, plus the `formatArchive` / `parseArchive` /
  `readArchiveLedger` trio and a `--metrics <path>` flag (defaulting to
  `METRICS.jsonl` beside `--state`, never the CWD). On `not_run` the lane opens
  the gate only when the record's ref matches the scope in hand, its `at` is
  BYTE-EQUAL to `last_validation.run_at_utc`, and `docs/ai/METRICS.jsonl` holds
  exactly one `verdict: PASS` entry for that scope on that day.
- THE BUG THIS CLOSES: the flush archives a ride's PASS and resets the live
  fields, and `.aai/SKILL_PR.prompt.md`'s VALIDATION precondition read those
  same live fields — so a flush that ran before SKILL_PR blocked the ship path
  with `validation_not_run_no_waiver`, i.e. "this ride never validated", while
  the durable PASS sat in the ledger. Confirmed once in the wild; the operator
  had to restore the verdict by hand.
- The lane may only ever OPEN. When it does not, the waiver lane runs
  byte-for-byte as before, every existing refusal token included; the archive's
  own named refusal appears ONLY where the generic
  `validation_not_run_no_waiver` would have. This is load-bearing, not
  cosmetic: the flush preserves an unflushed waiver into the very note it
  writes archive records to, and that waiver names a ref that was NOT flushed.
  That ordering is about the refusal side; on the OPEN side the archive decides
  first, so a hand-edited note holding both a valid archive record and a
  malformed waiver record opens. No flush can write such a note — the
  preservation path only ever carries a waiver that already parsed `ok`.
- Fail-closed on eight named refusal shapes, each with its own token and its
  own RED observation: `archive_malformed`, `archive_obsolete_version`,
  `archive_ambiguous`, `archive_ref_mismatch`, `archive_stale`,
  `archive_no_ledger_pass`, `archive_ledger_ambiguous`,
  `archive_scope_unknown`. The recency binding is what makes an INHERITED
  record go stale: `state.mjs set-validation` re-stamps `run_at_utc` on any
  `--status` call while preserving notes, so a record a previous ride left
  behind stops matching the moment a later ride writes a status. That is the
  whole guarantee — `set-validation --clear <field> --notes` writes notes
  WITHOUT re-stamping, so a record can still be hand-authored against a live
  instant, which is worthless without a matching ledger PASS for that scope on
  that day and is strictly harder than the single hand-written record the
  waiver lane has always accepted.
- NOT a second decider: one predicate, one call site, one exit-code contract —
  a second EVIDENCE SOURCE inside `evaluateGate`, and one writer / one parser
  for the grammar in the same file as the reader, the discipline
  `formatWaiver` / `parseWaiver` already established there.
- `.aai/SKILL_PR.prompt.md`'s VALIDATION precondition bullet names the archive
  record beside the waiver record and delegates the grammars, actors and
  bindings to the script header (+154 B, credited 1:1 in the prompt-diet
  ledger; the TEST-012 pin moves 9791 -> 9945).
- `tests/skills/test-aai-prompt-diet.sh` TEST-023 now checks the ledger PREFIX
  through its own entry instead of the whole running total, which had pinned
  `JUSTIFIED_GROWTH_BYTES` to one scope's arithmetic and would have failed on
  every later legitimate append.
- Out of scope by design and recorded: the FULL-reset branch (it nulls
  `current_focus`, so `branch-guard.mjs` refuses before the gate is reached),
  the manual `STATE_FALLBACK.md` reset path (it mints no record and blocks as
  today), and rides flushed BEFORE this change (a second grammar for legacy
  prose would be exactly the duplicated heuristic this design refuses).

## [v2026.09.06] — fix(docs-audit): guard the premature AC-table flip at the Implementation hand-off

- New `node .aai/scripts/docs-audit.mjs --ac-flip-check <DOC-ID>` predicate:
  exit 1 when a doc whose frontmatter `status` is still open (`draft` /
  `implementing` / `accepted`) carries a fully terminal `## Acceptance Criteria
  Status` table that already reads as DELIVERED. A `done` row fails EITHER
  way: its Evidence carries no `docs/ai/tdd/` proof-log path at all (a bare
  RUN_ID or a suite-output path is not one), OR it cites DELIVERY — a
  git-verified commit hash or a PR reference — instead of the proof artifact.
  Exit 0 clean, exit 2 on an id that resolves to no scanned doc or to more than
  one, mirroring `--gate`'s contract and reusing its two-pass id resolution.
  The output names the doc, each offending row with which of the two it hit,
  and the close flip as the citation's proper home.
- The predicate is NOT a second heuristic: `falseOpenEvidence`'s D2(c) arm is
  extracted verbatim into one exported `acTableDeliverySignal(root, ac)` in
  `.aai/scripts/lib/docs-audit-core.mjs`, and both the audit arm and the new
  `acFlipCheckDoc(root, docId)` call it. One definition, two consumers, so the
  guard and `docs-audit --check` cannot drift apart. `--gate`, `--check` and
  every existing caller keep byte-identical behavior.
- What it deliberately does NOT forbid: a terminal AC table on an open doc
  whose Evidence cites only a `docs/ai/tdd/` proof path. That is the legitimate
  mid-flight state `--check --strict` calls CLEAN, and `--gate` — required by
  the same pre-handoff step — demands every row terminal, so a stricter guard
  would deadlock against its own caller. The close ceremony's own
  `status: done` end state is excluded structurally, before the table is read.
- `.aai/ROLE_COMMON.md` PRE-HANDOFF AC-TABLE RECONCILIATION — the single block
  `.aai/IMPLEMENTATION.prompt.md` step 9b and `.aai/SKILL_TDD.prompt.md` Phase 4
  step 1b both inherit — stops naming a commit SHA as an acceptable pre-handoff
  Evidence citation (it was instructing the exact state
  `.aai/VALIDATION.prompt.md` step 8a forbids) and gains the new self-check next
  to the existing `--gate` invocation.
- The shape it names is one the guard ACCEPTS: the Evidence cell must carry a
  `docs/ai/tdd/*.log` path, which a RUN_ID or a suite output path may accompany
  but never replace. The guard's own `Remediation:` line says the same. Naming
  those two as usable INSTEAD of the proof path leaves an agent with no move —
  the guard rejects a cell without a `docs/ai/tdd/` path — so the boundary is
  pinned by test: a RUN_ID-only cell and a suite-output-path-only cell exit 1,
  the same RUN_ID alongside a proof-log path exits 0. `.aai/SKILL_TDD.prompt.md`
  Phase 4 step 1b no longer restates the evidence shape locally; it inherits it.

## [v2026.09.06] — fix(release): fall back to a PR when the target branch is protected

- `.aai/scripts/aai-release.sh` and `.aai/scripts/aai-release.ps1` now push the
  target branch with `--no-follow-tags`. With `push.followTags=true` set in the
  repo's or the operator's global git config, the branch push itself carried
  `refs/tags/<version>` — so a GH006-rejected branch push still published the
  tag, leaving it pointing at a commit the remote's default branch never
  received (the `v2026.09.01` / PR #329 incident). The tag push stays strictly
  after a successful branch push and never runs on the fallback path.
- When that push is rejected as a protected-branch / required-status-checks
  failure (GitHub's `GH006`, or `protected branch` plus `status check`,
  case-insensitively), both engines now recover instead of leaving a half-cut
  release: they create `chore/release-<version>` at the release commit, reset
  the target branch to its pre-cut SHA, push the release branch, open a PR with
  `gh pr create`, and stop at the new exit code **17**. If the fallback engages
  but cannot finish (branch name taken, branch push failed, `gh pr create`
  failed), they stop at the new exit code **18** and print the exact commands
  to finish by hand.
- The fallback never publishes and never merges: `gh release create` and
  `gh pr merge` are not called on that path (Constitution article 7), and the
  annotated tag stays LOCAL. The report names the PR URL and the literal
  post-merge `git tag -d` / `git tag -a` / `git push origin refs/tags/<version>`
  / `gh release create` sequence for the operator to run once the PR lands.
- Any other push failure (auth, network, non-fast-forward) is unchanged: git's
  own output is re-emitted and the script exits with git's own code. On an
  unprotected branch the cut's stdout, exit code and pushed refs are
  byte-identical to before.
- `.aai/SKILL_RELEASE.prompt.md` documents exit codes 1, 17 and 18 and the
  never-merge/never-publish rule.

## [v2026.09.06] — fix(harness): reconcile the AC Status table before the close gate trusts it

- `docs-audit.mjs --gate` and `--check` could report `GATE PASS: AC Status
  table complete` while the shared markdown table parser (`parseAcTable`)
  had silently dropped one or more declared rows — including the only
  non-terminal one — because a cell held an escaped pipe (`\|`) the parser
  didn't honour as an escape, throwing off the cell count against the
  header. `spec-lint.mjs` already caught this shape
  (`ac-row-unparseable`); the gate did not share that detection and asserted
  completeness only over the rows that happened to survive parsing.
- Both the canonical and lean-volunteered table shapes now reconcile
  `declaredIds` against the parsed rows before `checkRows` runs, and the
  `status: done` drift check mirrors the same reconciliation, so a
  pipe-dropped row FAILS the gate (or reports `NEEDS-TRIAGE` on a `done`
  drift check) naming the row, across plain/escaped/indented pipes and
  absent/L2/L3 ceremony levels. A clean table is byte-identical.
- Filed from GitHub issue #330; ISSUE-0077-gate-ac-row-escaped-pipe-blind /
  SPEC-0160-spec-gate-ac-row-escaped-pipe-blind.

## [v2026.09.01] — fix(harness): name an ad-hoc shipping-repo write and check a spec's own closure claims

- `.aai/scripts/aai-run-tests.sh` now classifies every invocation as
  `suite`, `framework`, or `ad-hoc` (read-only; the isolation SET is
  unchanged). When an ad-hoc command dirties the shipping repository, the
  wrapper prints exactly one `AAI-ADHOC:` line naming it as the command's
  working tree, and the tripwire's trailing remediation line names the
  real ad-hoc remedy instead of the suite/fixture sentence — a suite run
  and `test-framework.sh` keep byte-identical output. `AAI_SHIPPING_WRITE_FATAL=1`
  opts an ad-hoc dirty success into exit 12 (a real failure's own status
  still wins); unset (the default), the exit-code contract is unchanged.
- `.aai/scripts/follow-ups.mjs` gained a `verify-closures` subcommand: it
  parses a spec's or issue's own "Registry items closed by this scope"
  claim (both a labelled `##` heading section and the inline label shape)
  and folds every claimed id against the decision ledger, reporting a MISS
  (not `done`) or a report-only ATTRIBUTION note (`done`, but `resolved_by`
  is textually unrelated). Report-only by default; `--strict` exits 1 on a
  MISS. A subset ratchet in `tests/skills/test-aai-follow-ups.sh` runs the
  real corpus on every sweep; at delivery it named three real unverified
  claims that predate this scope and are not this scope's to close.
- ISSUE-0046 / SPEC-0159-spec-adhoc-probes-unisolated-report-only, closing
  `fu-adhoc-probes-unisolated-report-only` and
  `fu-spec-closes-claim-unverified`.

## [v2026.09.01] — feat(intake): read-only staleness preflight on the shared intake entry point

- Every `.aai/INTAKE_*.prompt.md` now runs a bounded, silent-by-default
  staleness check (`.aai/scripts/intake-staleness-check.mjs`) before the
  first intake question: a read-only `git fetch` (never mutates the working
  tree, index, or local branch refs) compares the current branch against its
  upstream and every initialized submodule against its remote.
- Soft warning, never a hard gate: prints one named `AAI-STALE:` line per
  behind branch/submodule and still proceeds to the first question — the
  operator decides whether to update first or continue. Silent on the common
  case (nothing behind) and on any failure (offline, no upstream, detached
  HEAD, no submodules, git unavailable, or a bounded fetch timeout) — a
  connectivity failure is never confused with genuine staleness.
- CHANGE-0168 / SPEC-0158.

## [v2026.09.01] — fix(update): aai-update reconciles the runtime .gitignore block on every sync engine

- `aai-sync.ps1` gained the runtime-sidecar `.gitignore` reconcile it never
  had -- the actual root cause of ISSUE-0076: a project synced only from
  Windows, or pinned before the bash-side fix (PR #223), kept seeing
  per-developer AAI spool paths (`docs/ai/STATE.yaml`,
  `docs/ai/{briefs,reports,tdd,validation,friction,archive,locks,loop}/**`,
  etc.) show up as untracked on every `/aai-update`.
- Collapsed the bash-side fork: `.aai/scripts/lib/gitignore-block.sh` (new)
  is now the single shared reconcile both `aai-bootstrap.sh` and
  `aai-sync.sh` source, replacing two independent copies that used different
  marker text and could double-marker a target synced by both paths.
  `.aai/system/RUNTIME_IGNORE.list` is the one data file all three engines
  read; its header now names its real consumers.
- Idempotent, marker-prefix-based (never full-string) duplicate detection,
  preserves every pre-existing user `.gitignore` entry verbatim, and
  degrades to a named skip (never a hard failure) when the shared list or
  library is missing.
- `.aai/scripts/lib/gitignore-block.sh` classified in `PROFILES.yaml` core.
- ISSUE-0076 / SPEC-0157.

## [v2026.09.01] — fix(tests): the intake opening-line pin defends the actual claim, and the table-parser strictness asymmetry is closed [L1]

- `fu-intake-dir-pin-is-set-not-opening`: `tests/skills/test-aai-intake.sh`
  TEST-013 pinned the file-wide SET of `docs/<dir>` mentions across each
  per-type intake prompt, which was wrong in both directions — deleting the
  real opening-section directory statement and naming the directory only in
  a footnote stayed green, and the first legitimate fenced example or
  cross-reference added anywhere in a prompt would have reddened it for a
  non-defect. TEST-013 now scopes a new `intake_opening_dirs` helper to the
  prompt's own OPENING section (the `Goal:` paragraph, up to `RULES`,
  fence-blind), matching Spec-AC-02's actual claim and D3's rationale (a role
  reading the prompt in isolation has to be told where to write). Both
  directions are proven to bite with synthetic fixtures (never the tracked
  files): a footnote-only mention now reads empty and fails the pin; a
  fenced cross-reference inside the opening section is ignored and the pin
  stays green.
- `fu-intake-table-parser-asymmetry`: the shipped `parseIntakeTypeTable`
  (`.aai/scripts/docs-audit.mjs`) accepted `\s*` around every table cell
  while TEST-013's own independent awk reader required exactly one space, so
  a double-spaced row was live in the real `--intake-file` gate and
  invisible to the test's row-count/prefix/directory pins. Tightened the
  shipped parser to the same exactly-one-space rule (verified against every
  existing row in `.aai/INTAKE_COMMON.md` — all eight already single-spaced,
  so this is a same-behavior tightening, not a change) rather than loosening
  the awk, since loosening the awk would also have required loosening
  TEST-014's `grep -v` table-removal fixture to keep stripping every real
  row — one edit instead of two, for strictly more safety. The prior
  two-readings-agree cross-check is retargeted at a mutated (deliberately
  re-loosened) scratch copy of the parser to prove it still catches a future
  regression, since the double-spaced fixture no longer diverges on the
  fixed, shipped script.
- `fu-intake-common-fallback-numbers-doc`: `.aai/INTAKE_COMMON.md`'s legacy
  FALLBACK sentence triggered on "allocator absent" and unconditionally
  scan-and-minted a NUMBERED filename — exactly the shape the newer
  `--intake-file` predicate rejects regardless of the allocator. On a layer
  with `docs-audit.mjs` present but the allocator absent, following it wrote
  a numbered file, hit "fix the FILENAME and re-run", and looped with no
  reachable fixed point. Retargeted the fallback's trigger to
  "`docs-audit.mjs` absent" (matching the POST-SAVE CHECK's own escape
  hatch) and added one sentence covering the docs-audit-present/allocator-
  absent case: save the normal DRAFT-shaped file, the number just awaits a
  human or an upgraded layer. Hand-walked on a scratch fixture with
  `docs-audit.mjs` present and the allocator absent: both POST-SAVE CHECK
  invocations now exit 0 on the first save.
- `fu-intake-dir-unanchored-research-hotfix` and
  `fu-ceremony-test016-blanket-byte-pin` are explicitly OUT OF SCOPE for
  this ride (protected-path-adjacent, need an L3-ceremony spec and owner
  sign-off) and remain open.

## [v2026.09.01] — fix(harness): close ceremony ordering is now enforced, not remembered [L2]

- The PR ceremony's close-before-push ordering (`.aai/SKILL_PR.prompt.md`)
  was prose an agent had to remember: validation round 4 of
  `deslop-corpus-honesty` measured that 5 `tests/skills/test-framework.sh`
  reds are ride-caused and clear only once `close-work-item.mjs` has run, so
  pushing first cost a whole diagnostic round every ride
  (`fu-close-before-push-ordering`).
- The correct order (close before push) collided with a genuine paradox:
  `close-work-item.mjs --pr <N>` needs a PR number that does not exist until
  after the push it must precede — the historical fix was a guessed
  N+1 that happened to be right by luck (`fu-close-requires-pr-before-it-exists`).
- Both are fixed together by splitting the transaction, never by guessing:
  `close-work-item.mjs` now accepts the literal sentinel `--pr TBD` for the
  close itself (status flip + event set + self-verify, unchanged otherwise),
  and a new, separate `--stamp-pr <N>` mode replaces the placeholder once the
  PR exists — a narrow transaction that never re-runs the status flip or
  re-emits the close event set.
- A stale, unstamped `TBD` can never go quietly unfilled: every later
  `close-work-item.mjs` invocation anywhere in the repo prints a named
  stderr `WARNING` for it, and the new `close-before-push-guard.mjs` fails
  closed (before the push line in `SKILL_PR.prompt.md` step 5) when the
  current ref's work-item doc is not yet `status: done`.
- `.aai/SKILL_PR.prompt.md` gains step 4c (CLOSE BEFORE PUSH, runs before any
  push) and a rewritten, lighter step 5c (STAMP THE PR NUMBER, runs after
  the PR exists); `VALIDATION.prompt.md` / `METRICS_FLUSH.prompt.md` cross-
  references move with it.

## [v2026.09.01] — fix(harness): a tripwire failure no longer hides why a suite also failed on its own [L1]

Ceremony justification: one additive conditional block in `suite_report`
(guarded by the suite's own exit code, no new schema, no protected path),
one dead `.gitignore` line removed, and two canon-prose clarifications added
outside the diet-governed prompt glob at zero ledger cost. The whole cluster
is a re-triage of ISSUE-0071 (`test-runs-jsonl-tracked-ignored`), a 7-item P2
backlog measured 2026-08-19 against a `tests/skills/test-framework.sh` that
has since been rewritten twice (ISSUE-0045/SPEC-0155 disposable-worktree
isolation; CHANGE-0166/PR #307 parallel-sweep waves) — most items turned out
already-fixed or fixed here as small, focused changes.

- **`fu-tripwire-fail-hides-suite-log-tail` (P2, real, re-derived against
  current code and fixed).** `suite_report`'s outcome switch still forced a
  dirty suite straight to the `tripwire)` case regardless of its own exit
  code, and that case never ran the failure-lines(whole log)+tail(30 lines)
  dump the `*` (plain failure) case runs — so a suite that BOTH failed on its
  own exit code AND dirtied the shipping repository left a reader with only
  the tripwire violation report and no idea why the suite itself exited
  non-zero. Fixed: the `tripwire)` case now also runs that dump when the
  suite's own exit code is a genuine failure (not 0, not 42 — a dirty-but-
  exit-0 suite still gets only the tripwire report, correctly). New
  `tests/skills/test-aai-repo-tripwire.sh` TEST-016 reproduces the old
  bug RED, is GREEN after the fix, and a mutation inverting the exit-code
  guard turns it red again.
- **`fu-test-runs-jsonl-tracked-ignored` (P2, real, fixed).** `docs/ai/tests/test-runs.jsonl`
  is TRACKED on purpose (SPEC-0137 D2/AC-02, HAZ-LEDGER) and was ALSO listed
  in `.gitignore`, which has no effect on an already-tracked path and reads
  as a claim the repository does not act on. Removed the dead entry; the
  file stays tracked exactly as designed.
- **`fu-parallel-roles-dirty-the-tree` (P2, real, fixed via orchestration
  guidance).** CHANGE-0166's wave/re-run concurrency only arbitrates
  suite-vs-suite contention inside ONE framework process; it has no
  visibility into a separately-dispatched report-writing role's writes
  landing mid-sweep. Added an explicit bullet to `.aai/SUBAGENT_PROTOCOL.md`
  "When to decompose" naming this as the same pre-existing mutable-state
  rule, not a new one.
- **`fu-suggested-ids-read-as-filed` (P2, real, fixed).** No canon prompt
  distinguished a follow-up id a role only SUGGESTED from one it actually
  FILED via `follow-ups.mjs add`. Added a "Follow-up honesty" clause to
  `.aai/SUBAGENT_CONTRACT.md` (binds every dispatched role, not only
  Validation).
- **`fu-acgate-vs-falseopen-catch22` (P2, already fixed, closed with
  evidence).** SPEC-0151/`spec-validation-defers-the-ac-flip-to-close`
  (PR #285, done) already added the AC-FLIP DEFERRAL carve to
  `.aai/VALIDATION.prompt.md`'s AC STATUS GATE: a still-open frontmatter
  status with only Rule-1 non-terminal rows no longer blocks PASS, so the
  terminal-AC-table-plus-open-frontmatter shape that tripped docs-audit's
  false-open heuristic never exists at ceremony-1 validation time.
- **`fu-framework-rundir-same-second` (P2, already fixed, closed with
  evidence).** CHANGE-0166/PR #307 (commit `12112e4`) replaced the plain
  `mkdir -p "$RUN_DIR"` with an atomic `mkdir` test-and-set plus a
  PID-suffixed fallback on collision. Reproduced the OLD bug against
  `12112e4^` (two same-second callers silently share one `RUN_DIR`) and
  confirmed the current code creates two distinct directories for the same
  scenario.
- **`fu-tripwire-allowed-ignores-pre-dirty` (P2, left OPEN, description
  corrected).** Its own "mooted by the disposable-worktree successor" hedge
  is stale — `SPEC-0137` already carries a `CORRECTION (2026-08-23)`
  withdrawing that framing, and independent re-derivation here agrees: a
  ratchet-allowlisted suite's production script still writes `$PROJECT_ROOT`
  regardless of isolation (open P1 `fu-isolated-suite-reaches-shipping-repo`),
  so cross-suite pre-dirt within one run is still possible. Not fixed here —
  closing it needs the framework to diff each suite's own before-snapshot,
  a real framework change out of proportion to this ride's ceremony budget.
## [v2026.09.01] — fix(scripts): CLI exit no longer truncates piped output [L2]

Ceremony justification: a broad mechanical change across ~38 `.aai/scripts/*.mjs`
CLIs (extracting one shared exit-discipline library and applying it file by
file), even though each individual file's diff is small and the library's
behavior is byte-identical to the two hand-rolled copies it replaces; no
protected L3 surface is touched (`state.mjs`/`lib/state-engine.mjs`/
`allocate-doc-number.mjs` are explicitly deferred, unmodified).

- **`fu-cli-exit-truncates-pipe-sweep` (P2): 41 of the `.aai/scripts/*.mjs` CLIs
  printed with `console.log` and then called `process.exit()` directly** — the
  exact shape that truncated `follow-ups.mjs list --json` at 65536 bytes on a
  pipe (the incident `cli-output-survives-a-pipe` fixed for that one file).
  `follow-ups.mjs` and `sync-harness-skills.mjs` had each independently
  hand-rolled the same `ExitSignal`-throwing `installPipeGuard`/`runMain` fix;
  both are now deduplicated onto one new `.aai/scripts/lib/cli-pipe-guard.mjs`.
  36 more CLIs (the four largest — `docs-audit.mjs`, `test-canon.mjs`,
  `docs-canon.mjs`, `metrics-flush.mjs` — plus 32 others) now import it too;
  `check-role-output.mjs` and `update-doctor-report.mjs` carry an inlined,
  byte-identical copy instead, since each has its own tested zero-dependency
  (node: imports only) contract. Reproduced the real truncation on
  `metrics-flush.mjs --dry-run` pre-fix (a slow pipe reader received exactly
  65536 of 381230 bytes, corrupt JSON, exit 0) and confirmed the post-fix
  version delivers all 381230 bytes, byte-identical to a file redirect, on
  3-of-3 runs each way. `state.mjs`, `lib/state-engine.mjs` and
  `allocate-doc-number.mjs` are protected L3 surfaces
  (`docs/ai/docs-audit.yaml`) requiring a frozen `ceremony_level: 3` spec —
  out of scope here and left unmodified; `generate-live-status.mjs` (a
  long-running watch process with different exit semantics) is also deferred.
- **`fu-test021c-precondition-unasserted` (P2): TEST-021(c) in
  `tests/skills/test-aai-follow-ups.sh` never asserted its own precondition
  that the reader was gone before the write**, so the arm reached the same
  observable pass/fail outcome whether or not `installPipeGuard` was actually
  invoked. Rewritten to use a FIFO-backed reader whose exit is confirmed via
  `wait` before the writer ever touches the pipe, so "reader gone before
  write" is a proven fact, not a race. Mutation-proved: with
  `installPipeGuard` removed in a scratch copy, this arm now fails (exit 1,
  not the expected 2); restored, it passes.
- **`fu-orchestrator-mutated-real-file` (P2): closed, no code change.** Its
  scar is already the cited incident behind `HAZ-RESTORE` in
  `.aai/SUBAGENT_CONTRACT.md` — every dispatch's mandatory first read —
  verified still accurate and present.
- **`fu-main-push-conflicts-open-pr` (P2): left open, narrowed.** The
  RESOLUTION mechanics already exist (`.aai/SKILL_PR.prompt.md` step 5b:
  regenerate `docs/INDEX.md`, stack both `[unreleased]` blocks, union-merge
  `EVENTS.jsonl`), but no PREVENTION guidance exists anywhere in
  `.aai/ORCHESTRATION.prompt.md` to stop the orchestrator from pushing to
  `main` while an open PR touches the same generated file — that gap still
  stands as filed and belongs to a separate, larger ride about orchestrator
  push discipline.
## [v2026.09.01] — fix(tests): drain 187 pipe-into-grep-q sites and close the argstrlen/SIGPIPE cluster [L2]

Ceremony justification: touches 27 `tests/skills/*.sh` files plus a shared
generated baseline; no CI selection mechanism change was needed (the
selection fix already shipped) and no protected-surface or engine change.

- **`fu-drain-pipe-grep-q-ratchet` (P2, partial):** converted 187 of the 389
  baselined `printf|echo "$var" | grep -q... "needle"` sites (175 by an
  automated, per-site-verified transform plus 12 hand-reviewed edge cases —
  `if`-wrapped forms and command-substitution payloads) to the pipe-free
  `assert_payload_contains`/`assert_payload_not_contains` helpers
  (`tests/skills/lib/assert-payload.sh`), across 27 files; 7 files
  (`test-aai-role-output.sh`, `test-aai-constitution.sh`,
  `test-aai-docs-hub.sh`, `test-aai-feedback-triage.sh`,
  `test-aai-overview.sh`, `test-aai-prune-stale-briefs.sh`,
  `test-aai-worktree.sh`) are now fully drained (0 occurrences).
  `tests/skills/lib/pipe-grep-q-baseline.tsv` re-recorded at 202
  occurrences across 31 files. The remaining 202 are deliberately
  UNCONVERTED because the helper library only does case-sensitive fixed-
  string containment: `grep -qi` (case-insensitive), `grep -qE`/anchored
  `^...$` (real regex/exact-line semantics), and `grep -qx` sites would
  change what the assertion checks if swapped in as-is — draining them
  needs either a library extension or per-site regex analysis, out of
  scope for this ride. Left open; see the issue for the residual-scope note.
- **`fu-ceremony-levels-nearest-miss-30kb` (P2, done):** the three
  `test-aai-ceremony-levels.sh` TEST-019 sites (the largest real payload in
  the framework, 30048 B) converted to `assert_payload_contains`, verified
  against the real on-disk `*validation-cost-calibration.md` spec.
- **`fu-ratchet-not-selected-on-rise` (P2, done, no new code):** already
  fixed by commit `5a30648` ("a ratchet must run on the change it exists to
  catch"), which promoted `aai-hygiene-pack` to `core:` in
  `tests/skills/suite-map.yaml` — landed before this backlog was filed.
  Reproduced the pre-fix miss against that commit's parent
  (`select-suites.mjs --files-from` a single changed suite file dropped
  `aai-hygiene-pack` among 77 others) and confirmed the current tree selects
  it as CORE for the same input.
- **`fu-fixture-arg-exceeds-linux-argstrlen` (P2, done, no new code):**
  searched the repo for any oversize (>128 KB) payload passed as a single
  argv entry; found none beyond the already-fixed `test_100(c)` in
  `test-aai-hygiene-pack.sh` (which reads the payload from a file via
  `--payload-file`).
- **`fu-sigpipe-code-differs-by-platform` (P2, done, no new code):** the one
  arm in the repo that pins a SIGPIPE-class exit code (`test_101` CONTROL A
  in `test-aai-hygiene-pack.sh`) already accepts both 141 and 1 and already
  runs a small-payload CONTROL B first to keep the two failure modes
  distinguishable; no other exit-141 assertion exists in the tree.

## [v2026.09.01] — fix(hygiene): a hygiene-pack check catches a leaked cd inside a command substitution [L1]

Ceremony justification: single new detection script plus its wiring into the
already-CORE hygiene pack; no protected surface, no engine change, no change
to what any existing guard refuses.

- **`fu-subagent-probe-hits-real-repo` (P1, 2026-08-15): a validator probe
  `cd`-ed into a fixture inside a command substitution — `$(cd fixture && git
  ...)` — which runs in a SUBSHELL, so the `cd` never affected the parent
  shell.** Every git command that followed ran against the real shipping
  repository, creating two commits on `main`. `HAZ-SCRATCH` named the scar in
  prose; nothing detected the shape itself. `.aai/scripts/check-cd-subshell-leak.mjs`
  now does: a quote-aware, paren-depth-tracking scan of tracked `.sh` files
  under `tests/skills/` and `.aai/scripts/` (recursively, including `lib/`)
  for a `cd` inside `$( ... )`/backtick substitution followed, within 5 lines
  after the substitution closes, by a top-level `git` command with no real
  `cd` in between — the exact incident shape, named by file:line. A real
  top-level `cd` cancels a pending leak (a deliberate re-scoping, not an
  accident); `git -C <path>` is never flagged (it names its own working
  directory and never reads the parent shell's cwd — a real false positive
  found in triage on `.aai/scripts/aai-update.sh`).
- A ratchet baseline (`tests/skills/lib/cd-subshell-leak-baseline.tsv`)
  tracks the raw "cd inside a substitution" surface per file — including
  entirely SAFE occurrences like `dir="$(cd "$dir" && pwd)"` — separately
  from the never-baselined hard gate: a NEW file or a risen count fails, a
  shrink is reported but never silently lowers the bar. Triage found 373 SAFE
  pre-existing occurrences across 100 files and zero UNSAFE ones — no live
  incident — now recorded as the starting baseline, not fixed as scope creep.
- Wired into `tests/skills/test-aai-hygiene-pack.sh` as `test_108`/`test_109`
  (CORE, always-selected): live-gate + bite proofs (exact historical shape,
  legitimate use, `-C` guard, cancelling `cd`, anti-no-op) plus two mutation
  proofs (inverting the hard gate's UNSAFE label, and the ratchet's NEW
  label) showing each assertion is load-bearing, not decorative.
- Does not extend `#302`'s `reference-transaction` ref-guard hook install
  footprint to CI or fresh clones — verified independently that no workflow
  installs it and a fresh clone carries no `.git/hooks/`; that gap is
  SPEC-0156's own deliberate, owner-level scope boundary and stays out of
  this ride.

## [v2026.08.29] — fix(harness): the STATE bootstrap route now names itself when it fails [L1]

Ceremony justification: single surface region (two non-protected guard
scripts plus their documentation), no new mechanism, no engine change.
Corrects the premise of `fu-no-state-no-route-to-pr` (dropped, see below).

- **The absent-STATE bootstrap route already existed and worked — it was just
  undiscoverable from the failure itself.** `check-state.mjs --repair` has
  created `docs/ai/STATE.yaml` from the tracked template since CHANGE-0099,
  and the full route (`check-state.mjs --repair` -> `state.mjs set-focus`)
  reaches `branch-guard: OK` and the correct `validation_not_run_no_waiver`
  block, verified end to end on a clean repo. But `branch-guard.mjs` and
  `validation-waiver.mjs` printed the SAME message for "STATE.yaml does not
  exist" as for "STATE.yaml exists but is corrupt/unreadable" — a message
  that is false for the absent case ("ref_id is not set" implies a file that
  is not there) and a `git checkout -b ...` remediation that fixes nothing
  (it never creates the file), so the operator hit the identical failure
  again on the next run.
- Both guards now distinguish the two cases via `fs.existsSync`: the absent
  case names the real fix (`node .aai/scripts/check-state.mjs --repair` then
  `node .aai/scripts/state.mjs set-focus ...`); the corrupt-but-present case
  keeps today's cautious fail-closed text unchanged and never suggests
  `--repair` (which only creates a file that does not already exist, and
  would silently do nothing to one that does).
- `.aai/SKILL_PR.prompt.md`'s step 0 (BRANCH HYGIENE) and `docs/USER_GUIDE.md`
  now document the two-command bootstrap sequence for an operator not
  running the full ride.
- Registry: `fu-no-state-no-route-to-pr` (P1) was filed on the wrong premise
  (that no route existed at all); dropped with a note pointing at this ride
  and the corrected facts. No residual defect — no new follow-up filed.
## [v2026.08.29] — perf(harness): the sweep runs suites concurrently, and a round stops paying for a full one [L2]

Ceremony justification: L2. It changes the execution model of the funnel every
suite and all of CI enters through, and it touches two guarantees that are load-
bearing rather than cosmetic — who a tripwire detection is attributed to, and
whether the append-only run ledger stays whole. A new mechanism, a new shared
library and a new suite, on a surface whose failure mode is a green run that
tested less.

- **The sweep was strictly sequential, and the reason it had to be is gone.**
  Every suite now gets its own `git clone --local --no-hardlinks`
  (spec-isolation-shares-the-shipping-git), so the shared `.git` that forced one
  suite at a time no longer exists. `tests/skills/test-framework.sh` runs suites
  at a bounded width — `min(8, cpus - 2)`, overridable with `AAI_TEST_PARALLEL`,
  where 1 selects the pre-existing serial path unchanged. The bound is not a
  guess: the critical path of a concurrent sweep is `max(longest suite, total/W)`,
  and at W=8 those two terms are already level on this corpus, so a wider run
  buys nothing while every extra slot holds another full clone on disk.

- **A concurrent tripwire window says what it can justify, and nothing more.**
  Serially the window belongs to one suite; concurrently it belongs to all of
  them, and a HEAD move by one would otherwise be reported against every sibling
  in the wave — which was observed once. A wave is now judged as one window: if
  it is clean, every member gets the answer it would have got alone; if it is
  not, the wave's results are discarded and its suites are re-run one at a time,
  each with its own exact window, and those verdicts are what the run reports.
  Detection is unchanged — the concurrent window is what notices, the serial
  re-run is what attributes.

- **Appends to `docs/ai/tests/test-runs.jsonl` are serialised.** New shared
  library `.aai/scripts/lib/append-lock.sh` takes a cross-process `mkdir` mutex
  beside the ledger. Today's single short line would survive contention on the
  kernel's `O_APPEND` atomicity alone — that is a property of the current
  payload, not of the file, and the first two-part or oversized append would
  interleave with nothing failing until a reader hit the broken line. A lock
  that cannot be taken is reported and nothing is written unlocked.

- **`RUN_ID` collisions are resolved atomically.** Two runs starting in the same
  second used to share a `RUN_DIR` and overwrite each other's per-suite
  artifacts. `mkdir` on the run directory is now the test-and-set; the loser
  takes a suffixed id (`fu-framework-rundir-same-second`).

- **An intermediate round no longer owes a full sweep.**
  `.aai/VALIDATION.prompt.md` states which suites a round runs: an intermediate
  validation or remediation round runs the SELECTED plus CORE suites named by
  `select-suites.mjs`, and ONE full sweep runs before the close ceremony and is
  the sweep the TEST rows cite.

- New suite `tests/skills/test-aai-sweep-parallel.sh` proves the above by
  behaviour: width is measured on the clock against sleeping suites, attribution
  is proven by producing real contention and reading who gets blamed, and append
  serialisation is proven with concurrent multi-line writers, not by asserting
  that a lock exists.
## [v2026.08.29] — fix(tests): three checks that asserted less than they claimed [L2]

Ceremony justification: L2, not L1. Item 2 changes a suite's exit semantics and
therefore every caller that reads them, which is past what L1's "single surface"
covers. Not L3: no protected path, no spec change, no new runtime contract.

The defect class: an assertion reads a weaker signal than the sentence it
prints, so it stays green while its claim is false. ISSUE-0038, three of its
five registry items (the two ceremony-sequencing ones are deferred to a batched
successor that also owns the content-hash-pinned `close-work-item.mjs`).

- **`test-aai-deslop.sh` TEST-028 called docs-audit "clean" from an exit code
  that is 0 either way.** `docs-audit.mjs` is report-not-block (RFC-0002): it
  prints `### Verdict: NEEDS-TRIAGE (n items)` and still exits 0, turning
  non-zero only on the hard-fail subset. Measured live at filing time, this arm
  was GREEN on a tree where `test-aai-doc-numbering.sh` TEST-013 was RED for
  exactly this reason. The arm now asserts the `### Verdict: CLEAN` token — the
  same signal the sibling arm reads — and keeps the exit code as an independent
  second condition. Proved by A/B on one real NEEDS-TRIAGE tree: the old arm
  PASSes there, the fixed arm FAILs and prints the verdict it saw.
- **`test-aai-doc-numbering.sh` aborted the whole suite at the first failed
  assertion.** `log_fail` ended the process, so every later arm silently never
  ran and the coverage loss was invisible in the output — on the 2026-08-19
  measurement the suite stopped at TEST-013 and TEST-014..031 never executed.
  Each arm now runs in a `( )` subshell (the shape `test-aai-test-canon.sh`
  already uses), so a failed assertion still stops ITS arm while the suite runs
  every remaining arm, names each failure, and exits non-zero overall. The exit
  contract at the caller boundary is unchanged: 0 / 42 / non-zero. Measured on
  one failing tree: 14 arm verdicts before, 31 after.
- **Nothing stopped a new test or script from pinning a bare `main` ref.** On a
  GitHub `pull_request` checkout (detached HEAD, only remote-tracking refs
  fetched) `main` does not resolve, the error is swallowed, and the guard above
  it degrades to PASS. Fourth occurrence of that class; every one was caught by
  a human, never by a check. `.aai/scripts/check-base-ref-pins.mjs` is the
  check: a hard gate on a ref resolved against the real repository with no
  `origin/main` attempt within the eight lines above it, plus an explicitly
  recorded per-file ratchet (`tests/skills/lib/base-ref-pin-baseline.tsv`) over
  the wider shape, because a repo-wide rewrite of the legitimate fixture-local
  refs is out of scope and a recorded baseline is the honest instrument for
  them. It fails closed on every state in which it cannot read its source of
  truth — no files scanned, zero occurrences, an unreadable file, a missing
  baseline — because degrading to PASS is the very failure being fixed.
- **Two live instances of that class, found by the new guard, fixed.**
  `test-aai-hitl-propagation.sh` TEST-014 and `test-aai-tdd-evidence.sh`
  TEST-005 both read committed history through `git diff --name-only
  main...HEAD 2>/dev/null` inside `$PROJECT_ROOT`, so on CI their
  protected-path/authorization scans quietly ran on working-tree data alone.
  Both now resolve `origin/main` first, fall back to a local `main`, and fail
  closed when neither resolves.

## [v2026.08.29] — fix(harness): the ref-guard installs where git actually looks, and the guide documents it [L1]

Ceremony justification: opened as an L0 docs-only ride and re-classified UPWARD
to L1 by review (WORKFLOW.md "Ceremony levels" — review may re-classify a level
upward as a recorded finding). Writing the documentation surfaced that one of
its claims was not true of the code, and the honest fix was to the code, not to
the sentence. The change is an S fix on a single surface — the hook installer
(`.sh` + `.ps1` twins) and its own suite — so L1, not L2: no spec change, no new
mechanism, and the existing SPEC-0156 acceptance criteria are unchanged.

- **The installer reported success while installing a guard git would never
  run.** Both twins wrote to `$GIT_COMMON_DIR/hooks`, but git executes whatever
  `core.hooksPath` resolves to. Reproduced before the fix: in a scratch repo with
  `core.hooksPath=.custom-hooks` the installer printed "Installed" and exited 0,
  and a marker-less commit then moved `refs/heads/main`. `/aai-update` reads that
  zero exit as proof of protection, so the operator was told they were guarded
  when they were not.
- Both twins now resolve the write target with
  `git rev-parse --git-path hooks/<name>` — the resolution git itself performs,
  which is also what doctor CAT-17 already attested against, so installer and
  attestor can no longer disagree. Measured across six configurations rather than
  assumed: hooksPath unset / relative / absolute, from a repo subdirectory (git
  answers relative to the CURRENT DIRECTORY, not the repo root — the reason the
  result is resolved against `$PWD`), and in a linked worktree with hooksPath
  both unset and set. The PR #302 worktree fix still holds.
- Exit 0 now means "git will run this". The installer re-asks git where it would
  look and verifies the file there is AAI-managed and executable; if it cannot
  leave an active hook — an unusable hooks path, or an existing hook whose
  executable bit is gone — it says so and exits non-zero. A false success on a
  guard is worse than no guard.
- TEST-315 pins this BEHAVIOURALLY, because file-presence assertions are exactly
  what missed the bug: with `core.hooksPath` set relative and absolute, and from
  a linked worktree, it asserts a marker-less commit is refused and `main` does
  not move (and that `AAI_GIT_WRITE=1` still passes, so a wholly broken fixture
  cannot pass by refusing everything). Bite-proved against four mutations,
  including a single-character logic inversion that keeps every word.
- The guide no longer names a fixed `.git/hooks/reference-transaction` location
  — that stopped being accurate when PR #302 moved to the git common directory,
  and `core.hooksPath` can move it again. It describes the effective hooks path
  and gives the operator the command that reports theirs.
- The one-command escape was POSIX-only. PowerShell has no `VAR=value command`
  prefix, so the guide and the `.ps1` twin's own refusal message now carry
  `pwsh -NoProfile -Command '$env:AAI_GIT_WRITE=1; git commit ...'`, verified by
  execution on pwsh 7.6.3: the bare command is refused, that form commits, and
  the variable does not leak to the next command.
- `/aai-update` installs the `main` ref-guard for the operator without asking,
  but the guide described only the docs-index hook — so the first refusal on
  `main` would arrive with no explanation anywhere in the documentation.
- Adds what the guard refuses, the exact message it prints, the one-command
  `AAI_GIT_WRITE=1` escape, that `--uninstall` removes BOTH hooks (verified in
  the installer), the PowerShell `-Uninstall` twin (verified as a real switch),
  and that `/aai-doctor` CAT-17 reports a present-but-inert hook as NOT armed
  (verified in the doctor's own strings).
- Also records the limit that surprises people: the refusal stops the ref
  update, not the worktree half git already performed. Measured on the live
  guard — `reset --hard` left `main` unmoved while the file content reverted
  and stayed staged.
## [v2026.08.29] — an operator who validated a change themselves can reach a PR without lying [L1]

- `aai-pr` refused unless `last_validation.status` was `pass`, and the state engine accepts only `pass | fail | not_run` there — so an operator who had validated the change themselves either bought a validation round they did not need or recorded a `pass` for a run that never happened. The ledger could not tell that record from an honest one afterwards. `code_review.status` has accepted `waived` for a long time; validation never got the same exit.
- The exit added here changes nothing in the state engine (a protected L3 surface). The status keeps saying what happened — `not_run`, because nothing ran — and a structured waiver record in `last_validation.notes`, a field `state.mjs` already accepts, says what was decided about it: `[AAI-VALIDATION-WAIVER v2 by=<operator|agent> ref=<REF-ID> at=<ISO-8601 UTC> reason="<text>"]`. Four required keys in a fixed order behind a bracketed sentinel, so a sentence someone types cannot become a waiver; a missing, empty or whitespace-only reason is REFUSED, and so is a second record. A bare `not_run` blocks exactly as it did.
- The precondition was PROSE ONLY before this — no script backed it — so it is now `.aai/scripts/validation-waiver.mjs`, which `.aai/SKILL_PR.prompt.md` calls and a test can reach. WHO waived is read from the record and never from the environment (`AAI_ROLE` was measured unset live here on a dispatch that mandated it).
- The factory report surfaces waived rides in their own `validation-waivers` section, counting self-waived (agent) ones separately from operator waivers, and counting a malformed record as a visible hole rather than dropping it. Report-only: nothing starts blocking because of a waiver.
- Pinned by `tests/skills/test-aai-pr-waiver.sh` (TEST-01..04) and `tests/skills/test-aai-factory-report.sh` TEST-041. Every arm was bite-proved by mutation, including mutations that keep every expected word and break only the logic: an inverted verdict that still prints `validation_not_run_no_waiver`, an empty-reason check that drops only its `.trim()`, an agent waiver reported as an operator one, and self-waived rides folded into the operator total.
- **Bot review of PR #303, remediated before merge.** The grammar was v1 and carried no scope, and `set-validation --status not_run --ref <other>` PRESERVES the previous `notes` — so once ride A was waived, ride B's bare `not_run` inherited A's waiver and opened the gate on a decision nobody made for B. `ref=` is now part of the record and the gate refuses a waiver that does not name the scope in hand, by the named reason `waiver_ref_mismatch`; a waiver with no scope to check against is refused too (`waiver_scope_unknown`). A v1 record found in the wild is refused LOUDLY and BY ITS OWN NAME (`waiver_obsolete_version`) — never honoured, and never blurred into "somebody mistyped a record".
- The record is now DURABLE. It lived only in `last_validation.notes`, which the metrics flush resets — nothing copied it anywhere, so the report's waiver section was structurally always zero. `metrics-flush.mjs` copies it into the ride's own `validation_waiver` ledger field before the reset (scope-bound, so another ride's waiver can never be attributed to a flushed one), and the report reads that field, re-checked through the one grammar. A waiver that reaches no ledger entry is not dropped either: it is preserved verbatim in the reset note and the flush prints a WARNING naming it.
- Two consumers, one verdict. `scanWaivers()` accepted multiple records with `rejected` still 0, so the report would have counted as valid exactly the ambiguous shape the gate refuses; it now delegates to `parseWaiver()`. A ride carrying BOTH an agent and an operator record counted as zero agent self-waivers, because the count and the rendered row both derived from `by` — both now derive from independent `self_waived` / `operator_waived` facts, and the row names both actors. `parseWaiver()`'s documented no-sentinel return shape matched the code (it did not), and is pinned by an assertion rather than a comment.
- Four new arms: TEST-05 (two records BLOCK as `waiver_ambiguous` in both consumers), TEST-06 (the cross-ride leak, driven through the real `state.mjs` sequence that causes it), TEST-07 (a v1 record refused by name), TEST-08 (END-TO-END durability: the real state CLI, the real flush, the real report) and TEST-09 (an unplaceable waiver is loud and preserved). Every arm was bite-proved by nine mutations, each shown failing, including word-preserving ones: a scope compared against itself, an ambiguity threshold moved by one digit, ternary arms swapped, `&&` turned into `||`. One assertion did NOT bite — a page-wide `grep` for the mixed-actor label survived a label function that returned it for every row — and was rewritten to compare each ride's own rendered cell.
- The blanket byte-identity pin TEST-040 held on `generate-factory-report.mjs` against a MOVING base ref, so it asserted a past ride's property and reddened on the first unrelated edit of the file. It is retargeted to the claim it protects: no changed CODE line in the generator may touch the follow-up registry path.

## [v2026.08.29] — fix(harness): a git ref-guard refuses writes to main from an agent shell (ISSUE-0037) [L2]

- A `reference-transaction` hook (marker `AAI:REF-GUARD`) refuses any update to
  `refs/heads/main` unless `AAI_GIT_WRITE=1` is set for that one command. It
  survives nesting, subshells and `--no-verify`, because a reference-transaction
  hook runs where the ref is actually written rather than at the porcelain that
  asked. `core.hooksPath` remains the deliberate way out.
- Installed by both installer twins (`install-pre-commit-hook.sh` / `.ps1`) and
  attested by doctor CAT-17. Uninstall: `bash .aai/scripts/install-pre-commit-hook.sh --uninstall` (or `pwsh .aai/scripts/install-pre-commit-hook.ps1 -Uninstall` on Windows).
- Scope narrowed by owner decision from all of `refs/heads/` to `refs/heads/main`
  alone: feature branches and tags stay free, so the guard costs nothing in
  normal work and only bites where the damage would be shared.
- Known limit, deferred deliberately: the refusal stops the ref write, not the
  worktree half that git has already performed — `reset --hard` and `stash push`
  complete their file-level work before being refused. Recorded as a successor
  rather than papered over.
- New suite `tests/skills/test-aai-git-ref-guard.sh` (TEST-301..313), including a
  live arm that proves the guard is armed in this checkout. TEST-309 pins the
  Windows twin against logic-inverting mutations, not merely against text that
  mentions the guard — Windows has no live arm, so that static check is its
  only cover.
## [v2026.08.29] — branch-guard relays git's own refusal message

- `.aai/scripts/branch-guard.mjs` no longer answers every git failure with "not inside a git work tree". When git refuses to read the repository — a `safe.directory` ownership refusal, a dangling gitdir link, a permission error — its own message is relayed verbatim, because that is the only text that names the cause and carries the fix. Standing outside any repository is a different failure and keeps the plain sentence: git writes a fatal there too, so the two are told apart structurally (is there a `.git` above the caller at all) rather than by matching git's wording, and calling that case a refusal would only swap one false diagnosis for another.
- Reported from a downstream Codex run on Windows, where the false diagnosis cost the operator time before they identified `safe.directory` themselves.
- Pinned by TEST-013 in `tests/skills/test-aai-branch-guard.sh`, bite-proved against the pre-fix guard, and its control pins the no-repository
  case so neither branch can silently take the other's message. It asserts the PROPERTY — whatever git said reaches the operator — not git's wording, which differs by platform: macOS names the missing gitdir where the Linux CI runner prints "(null)".

## [v2026.08.29] — fix(harness): suite isolation stops sharing the shipping repository's git (ISSUE-0045 / SPEC-0155) [L2]

- "Isolated" meant a moved working directory, not removed reach. Measured before the
  ride: from inside a disposable `git worktree`, `git rev-parse --git-common-dir`
  returned the shipping `.git` and `git config --local` written there was read back by
  the shipping checkout immediately. Refs, config and hooks of the live repository were
  writable from every "isolated" suite.
- Each suite now gets its own repository via `git clone --local --no-hardlinks`, so its
  git administrative surface is genuinely separate. `--shared` was rejected on evidence
  (it plants an `objects/info/alternates` path back into the shipping `.git`) and
  `GIT_COMMON_DIR` was rejected because git refuses it on a linked worktree.
- The gate MEASURES the property rather than assuming it: a checkout whose common dir
  still resolves into the shipping tree is counted degraded with a named reason, in both
  the bash and the POSIX funnel, and it now runs BEFORE the commands that could reach the
  source repository — under the old ordering a regressed mechanism wrote the operator's
  `.git/config` once per suite before the gate fired.
- Cost, measured on the real repository rather than a fixture: 1.008-1.123 s per suite
  against a standing 2000 ms bound, about +0.75 s over the worktree it replaces, plus
  19.3 ms added by the gate reordering. The bound was not raised.
- Four validation and review rounds found, in order: the gate not fail-closed on an
  unresolvable probe (`cd ""` is a silent no-op — the repository's own HAZ-CD, biting
  inside the function written to prevent it), a gate that ran after the writes it
  guards, an inert arm whose PASS line claimed a proof it never made, an arm that could
  not tell a real result from a vacuous one, and a precondition that failed spuriously on
  hosts keeping git config outside HOME. All are fixed and bite-proved.
- Bot review then found a fourth escape the ride had left open: `git clone --local` points
  the disposable checkout's `origin` at the source, so one `git push origin` wrote refs into
  the shipping repository despite the separate common directory. Reproduced on a scratch
  source, closed by repointing `origin` at a nonexistent path after the gate (removing the
  remote outright was rejected on measurement: it prunes the `refs/remotes/origin/*` six
  suites read), and pinned by TEST-213.
- Registry: closes `fu-worktree-shares-git-admin-surface` and
  `fu-worktree-hook-disarms-later-suites`; closes `fu-isolated-suite-reaches-shipping-repo`
  QUALIFIED (a suite hardcoding an absolute path is still unpreventable — ISSUE-0041).

## [v2026.08.29] — docs(user-guide): the Quick Reference lists every skill, and the guard now covers both lists [L1]

- The owner found `/aai-ship` missing from *Essential Skills (Use Daily)* — the
  second time the same defect surfaced, and the worse of the two: a quick
  reference is where a reader looks first, so an absence there reads as "this
  skill does not exist".
- Measured: 16 of 39 skills were absent from the Quick Reference tables entirely.
  `/aai-ship` and `/aai-hitl` now sit in *Use Daily* (the end-to-end entry point,
  and the one you need the moment the loop stops for you), `/aai-overview` and
  `/aai-issues` in *Discovery*, the situational ones in *Advanced*, and the two
  gates plus three advisories got their own table instead of living only in prose.
- The catalog guard shipped one PR earlier did NOT cover this list — it only
  checked the Skills Catalog section. `test_120` now asserts BOTH lists, so a
  skill added without a Quick Reference row fails the always-selected suite.
  Against `main` the extended arm reports the 16; after the fix, none.

## [v2026.08.29] — docs(user-guide): the Skills Catalog names every skill, and a guard keeps it that way [L1]

- The owner found `/aai-ship` missing from the USER_GUIDE Skills Catalog. Measured:
  six skills had shipped with no entry at all — `aai-ship`, `aai-issues`,
  `aai-overview`, `aai-routine`, `aai-feedback-triage`, `aai-feedback-upsert`.
- Same root cause PR #292 closed for the harness skill mirrors: a hand-kept list
  that nothing ever compared against `.claude/skills`. The rollup generator governs
  only the marked Delivered-features region; the catalog itself was unguarded.
- `test_120` in the always-selected hygiene pack now asserts both directions: every
  skill directory appears in the catalog, and every `#### /aai-x` chapter names a
  real skill. Prose mentions are deliberately not checked — the catalog legitimately
  names bootstrap-generated shortcuts, a script and example URLs.
- Bot review caught three defects in the first cut, all real: the `/aai-feedback-upsert`
  publish example was not runnable (`--publish` takes a fingerprint argument), the
  guard matched substrings so `aai-pr` was vouched for by `aai-profile`, and the
  section scope was pinned to a successor heading by name. All three fixed and
  bite-proved.

## [v2026.08.27] — fix(harness): generate and guard skill mirrors across agent clients (ISSUE-0036 / SPEC-0154) [L2]

- Treat `.claude/skills` as the authored source and deterministically project it
  into `.agents`, `.codex`, and `.gemini`, with manifest-governed transforms,
  exclusions, and regenerated indexes.
- Add always-on parity, idempotence, manifest-refusal, registration, Cursor-rule,
  root-shim, and suite-selection coverage so cross-harness drift fails loudly.
- Normalize all tracked mirror trees to the same 39-skill set and document why
  `.cursor/skills` is not added despite Cursor's overlapping discovery paths.
- Harden the generator after review: undeclared trees and unreadable targets are
  named, absent live mirror trees fail closed, and missing `--root`/`--manifest`
  values can no longer produce a false-green check of the live repository.
- Contain generated writes across non-file and readable-symlink targets:
  `SKILL.md`, `README.md`, skill directories, and mirror roots are replaced or
  refused without modifying external sentinel files; close
  `fu-harness-sync-symlink-containment` with TEST-111 evidence.
- Validation and dual-verdict review pass; the committed broad sweep is 81/81,
  and the post-review parser delta passes its complete owning hygiene suite.

## [v2026.08.27] — fix(close-dispatch): the close ceremony tells STATE the truth, and the dispatcher stops planning a finished scope (ISSUE-0035 / SPEC-0153) [L2]

- After a successful close, `docs/ai/STATE.yaml` kept describing the finished
  work item as `in_progress` with `spec_path` pointing at the pre-allocation
  `*-DRAFT-*` file the allocator had already renamed. The next orchestration
  tick then dispatched Planning at the closed ref — three manual recoveries on
  one ride (2026-08-24/25) and four hand edits on 2026-08-14
  (`fu-dispatch-targets-closed-scope`).
- `close-work-item.mjs` now reconciles STATE after its self-verify audit
  passes: work item `done`, `spec_path`/`primary_path` pointed at the files
  that exist at close time, `current_focus` reconciled when it names the same
  scope. It writes only through the sanctioned `state.mjs` CLI — never a raw
  STATE byte — so Article 6 stays intact, and it runs outside the D6
  rollback scope by construction.
- Failure is named, never silent: nothing-written cases (STATE absent, the
  R-GUARD refusal, the first command failing) print one `WARN
  (state-reconcile)` line and exit 0; a genuine mid-apply partial prints
  `PARTIAL (state-reconcile)` and exits **6**, a deliberately widened exit
  contract re-affirmed in the shared content-hash allowlist. A repo whose docs
  are closed but whose STATE is stale now self-recovers on a re-run.
- `orchestration-dispatch.mjs` rules 5 and 6 no longer dispatch Planning at a
  focus ref carrying a committed close event; they return `needs_llm
  closed_focus_stale_state`. Rule order and every other verdict are unchanged
  (differential over 1,259,712 snapshots: zero drift outside the sanctioned
  shape). Re-opening stays possible — a new `close_event_superseded_by_reopen`
  snapshot field distinguishes a later re-open from a stale close.
- `SKILL_PR` step 5c's blanket "any non-zero exit → revert the AC flip" is
  carved for exit 6, the first non-zero exit where the close STOOD; reverting
  there would have corrupted the very record the ordering protects.
- Six new pinning arms across the two suites, each bite-proved by mutation
  with controls. One arm was deleted again after review proved it caught no
  inversion, rejected lawful rewording, and shipped a false justification.
- Prompt-diet: +108 B measured for the SKILL_PR carve, one ledger entry, pin
  2284 → 2392. The frozen spec's zero-byte claim was AMENDED in place with
  disclosure rather than quietly outgrown, with the trade-off recorded in
  `decisions.jsonl` — including that canon assigns scope changes to HITL and
  this one was taken under a standing autonomy mandate.
- Registry: closes `fu-dispatch-targets-closed-scope`; narrows (does not
  close) `fu-setfocus-keeps-stale-spec-path`; files
  `fu-closeworkitem-pin-tail-wording` (P3).

## [v2026.08.27] — fix(canon): dispatch decides who writes STATE, and the serial guard is finally armed (CHANGE-0165 / SPEC-0152) [L2]

- The single-writer rule existed in two contradictory renderings: SUBAGENT_CONTRACT
  (RFC-0004 D7) forbade dispatched-subagent STATE writes and `state.mjs` R-GUARD S1
  could refuse them, but the serial role prompts directed roles to run the mutators
  directly and the serial dispatch never exported `AAI_ROLE=subagent` — so the guard
  never fired on the pipeline every real ride uses. Two roles had independently
  tripped over the contradiction in one ride (registry
  `fu-subagent-state-write-contradiction`).
- Decision (option a): being dispatched decides who writes STATE, not which pipeline
  dispatched you. A dispatched subagent returns its `state.mjs` commands as
  `state_update_commands:` in the result block; the orchestrator, sole STATE writer,
  executes them at merge. A sole agent for the ride runs them itself.
- Carve clause added to PLANNING, IMPLEMENTATION, VALIDATION, REMEDIATION (steps 4-6,
  covering the set-human-input path a review round caught uncovered) and SKILL_TDD;
  ORCHESTRATION step 2 relays the ENV row and runs returned commands, including on
  the exit-4 staleness lane; SUBAGENT_PROTOCOL's merge step names the new key.
- The result-block template now ships a correctly indented `state_update_commands:`
  exemplar, and the contract's claim about the extension key is qualified to the
  truth — a flush-left YAML list IS refused by check-role-output.mjs
  (E-MALFORMED-LINE), proven by a new third TEST-RG-PIN-07 arm.
- New pins TEST-RG-PIN-04..07 bite-proved by mutation both directions, hardened
  against a demonstrated decoy that kept the suite green with the rule deleted;
  `aai-r-guard` suite-map globs extended so CI can select the arms on exactly the
  files they guard.
- Prompt-diet: +874 B measured across three ledger entries (657 + 206 + 11), every
  byte paid 1:1 at zero headroom; TEST-012 pin 1410 -> 2284. The frozen spec's own
  700 B / single-entry budget is exceeded by the fixes its validation demanded on an
  undeclared surface — recorded honestly in the AC evidence, not waved through.
- Registry: `fu-subagent-state-write-contradiction` closed QUALIFIED (three dispatch
  lanes remain uncarved); successor `fu-uncarved-dispatch-lanes` (P2) filed for
  SKILL_CODE_REVIEW / SKILL_WORKTREE / METRICS_FLUSH + STATE_FALLBACK.
- Stale record fixed en route: SPEC-0026 still described test_060's ceiling as 40
  lines after DEBT-0002 raised it to 45 (dated corrections, history intact).

## [v2026.08.23] — fix(intake): every intake type states the DRAFT rule it was silently skipping (ISSUE-0032 / SPEC-0140) [L1]

- The owner reported that a `techdebt` intake produced a numbered document
  instead of a `DEBT-DRAFT-<slug>.md`. The check found `research` and `release`
  doing the same, and a second defect: research documents carry TWO prefixes,
  `RES` and `RESEARCH`. Four documents sit in the corpus already numbered with
  no DRAFT predecessor — `DEBT-0001`, `DEBT-0002`, `RES-0001`, `RESEARCH-0001`.
- Cause, measured before planning began: **none of the eight
  `.aai/INTAKE_*.prompt.md` files contained the string `DRAFT` or
  `DURABLE DOC IDENTITY`** — zero hits in all eight. The rule lived only in
  `.aai/INTAKE_COMMON.md`, applied by one router step (`SKILL_INTAKE` STEP 2.4)
  that the per-type prompts neither stated nor reinforced. For the frequently
  exercised types the router applied it; for the rare ones the per-type prompt's
  own "suggested filename" instruction won and nothing caught it.
- The fix: one RULES bullet in each of the eight prompts naming the DRAFT shape
  and pointing INSIDE that same block at a new eight-row table in
  `.aai/INTAKE_COMMON.md` — the single source of the PREFIX and the authority
  for the directory — plus a new read-only `docs-audit.mjs --intake-file <f>`
  (exit 1 `numbered-at-intake`, 0 clean, 2 unreadable) wired into the POST-SAVE
  CHECK. **Nothing was renamed**: existing display ids are durable primary keys.
- `RES` was chosen on evidence, not taste: the research template already reads
  `id: RES-XXXX`, citations run 9 to 3 in its favour, and the allocator's
  `TYPE_MAP` — which has no research row at all — is consulted only when minting
  from `--type`, never on the numbering path.
- Residual, stated plainly: enforcement is prompt-level. Nothing automated runs
  `--intake-file`. The merge-point guard `allocate-doc-number.mjs --guard` is
  what actually blocks, and it already works — it turned `main` red on an
  unnumbered `ISSUE-DRAFT-` pushed on 2026-08-20.
- Four new arms TEST-012..TEST-015 in `tests/skills/test-aai-intake.sh`, each
  mutation-proved with an unmutated green control, plus
  `test_021_ledger_has_no_unescaped_backtick` in
  `tests/skills/test-aai-prompt-diet.sh`: the prompt-diet ledger carried
  unescaped backticks that ran `wc -c` at source time on every consumer and
  silently deleted a word from the entry's own text. Found, fixed, and now
  pinned by a test instead of a prose claim.

## [v2026.08.23] — fix(follow-ups): CLI output survives being piped (CHANGE-0153 / SPEC-0139) [L1]

- `.aai/scripts/follow-ups.mjs` printed with `console.log` and then called
  `process.exit(0)` at all ten of its exit sites. To a file that is correct —
  stdout is synchronous there. To a PIPE the write is asynchronous and
  `process.exit` discards whatever the pipe buffer has not yet accepted.
  Measured before the change: `list --json` wrote **87012 bytes** to a file and
  exactly **65536** through a pipe — one pipe buffer — with `JSON.parse`
  failing at position 65522. Every caller that piped the registry into a parser
  was silently reading a prefix and deriving wrong counts from it.
- The fix is structural rather than per-site: `exit(code)` throws an
  `ExitSignal` that `runMain()` catches and turns into `process.exitCode`, so
  Node exits by the ordinary route — after the event loop has drained stdout
  and stderr. All ten `process.exit` sites became `exit()`; no other statement
  on any of those paths moved. Verified live after the change: the same
  `list --json` parses whole through a pipe.
- The EPIPE guard is deliberately ASYMMETRIC and the spec says so. Node's
  global `console` is built with `ignoreErrors: true`, so the `console.log`
  branches already swallow EPIPE on their own; the guard is load-bearing only
  on the two `process.stderr.write` sites, where without it a usage error exits
  **1** instead of **2**. Measured 10/10 both ways.
- Five new suite arms, TEST-018 to TEST-022, each mutation-proved with an
  unmutated green control. TEST-019 and TEST-022 read through a deliberately
  SLOW (400 ms) reader, because through `cat` the human listing delivered its
  full byte count even on the unfixed tree — a fast-reader assertion there
  would have been vacuous.
- Honest limits, all filed rather than fixed: the same
  `console.log`-then-`process.exit` pattern is present in **41 of 51** scripts
  under `.aai/scripts/` (`fu-cli-exit-truncates-pipe-sweep`) — this ride fixed
  one file deliberately, since a repo-wide sweep needs its own per-CLI
  exit-code proof; TEST-021(c) does not assert its own precondition
  (`fu-test021c-precondition-unasserted`); the exit contract is unmeasured on
  Windows (`fu-pipe-exit-contract-windows-untested`); and the guard's
  non-EPIPE re-throw arm is read-verified only
  (`fu-pipeguard-nonepipe-arm-unproven`).
- A reader that neither drains nor closes now BLOCKS instead of truncating.
  That is correct POSIX behaviour for any well-behaved writer and is stated in
  the spec's D5 rather than hidden.

## [v2026.08.23] — feat(test-harness): every suite runs in a disposable worktree (CHANGE-0152 / SPEC-0138) [L1]

- Both suite funnels — `tests/skills/test-framework.sh` (what CI runs) and
  `.aai/scripts/aai-run-tests.sh` (what roles invoke ad hoc) — now run a suite
  in a throwaway `git worktree` seeded from the WORKING TREE: the tracked diff
  is replayed (`git diff HEAD --binary`, staged and unstaged), untracked-but-not
  -ignored files are copied, and the gitignored per-dev files suites read are
  seeded. Without that third step four assertion groups silently become passing
  skips, which is a greener run that tests less.
- Live full run 81/81, exit 0. The still-armed tripwire attests all 81 clean
  with ZERO ratchet-allowed writes, against four allowed with isolation off —
  the causal proof at scale. Matched pair measured +1.074 s per suite against
  the 2 s bound in AC-006.
- Honest limit: a `git worktree` shares one `.git`, so refs, `.git/config` and
  `.git/hooks` stay reachable from the copy. Measured (a tag, a branch, a config
  key and an executable `post-checkout` hook all landed with HEAD and the
  porcelain unmoved); filed as `fu-worktree-shares-git-admin-surface` and
  `fu-worktree-hook-disarms-later-suites`, documented in the spec's D7. The
  working TREE is protected from the ordinary path, and observably so.
- The tripwire, its ratchet and the ratchet-path hashing are deliberately LEFT
  IN PLACE. Deleting them is a follow-on change with a hard precondition now
  filed as P1 `fu-isolation-arm-failure-uncounted`: nothing counted a failure to
  ARM isolation, so a run where isolation never armed would stay green once the
  guard is gone. **UPDATED 2026-08-23**: that precondition was met
  (CHANGE-0156) and the deletion was still attempted and STOPPED by its own
  measurement — isolation relocates a suite but does not remove its reach to the
  shipping tree. The tripwire is now recorded as permanent, not pending
  deletion (CHANGE-0160 / SPEC-0148).
- A code review found the harness cleanup ran a repository-wide
  `git worktree prune` about 81 times per run, which irrecoverably destroys an
  operator's own worktree metadata when its directory is unreachable. Removed
  and replaced by a single-entry deregistration on the failure path only.
- `tests/skills/test-aai-suite-isolation.sh` (new, six arms) is the suite that
  gates this scope; `tests/skills/test-aai-repo-tripwire.sh` gained one
  `export AAI_TEST_ISOLATION=0` so its fixture suites can still dirty their own
  fixture repositories.

## [v2026.08.23] — feat(test-harness): a suite that writes to the shipping repository fails and names itself (CHANGE-0151 / SPEC-0137) [L1]

- A tripwire (`.aai/scripts/lib/repo-tripwire.sh`, new) compares
  `git rev-parse HEAD` plus `git status --porcelain=v1` around every suite at
  both invocation funnels — `tests/skills/test-framework.sh` (the one CI runs,
  which fails the run) and `.aai/scripts/aai-run-tests.sh` (report-only on
  stderr, exit codes untouched, because the canonical whole-suite invocation
  legitimately dirties the tracked-but-gitignored
  `docs/ai/tests/test-runs.jsonl` every run).
- A skipped, crashed, or unsnapshottable suite is reported NOT ATTESTED on its
  own progress line rather than clean; an unreadable after-snapshot fails the
  run closed. The aggregate and `metrics.jsonl` carry attested / not-attested
  counts per suite.
- Three offenders stopped writing to `PROJECT_ROOT`: TEST-013 in
  `tests/skills/test-aai-doc-numbering.sh`, TEST-014 in
  `tests/skills/test-aai-deslop.sh`, and TEST-011 in
  `tests/skills/test-aai-spec-lint.sh` (the third was found by the tripwire
  during this ride). Each now runs its generator over a mirror of its real
  inputs. The first two become runnable during validation again.
- The guard lands as a scoped ratchet, not a big-bang: a clean-tree census found
  four live writers, so the framework carries four allowlist entries, each bound
  to the registry item that owes its fix and scoped to the exact paths that
  suite already dirties. An allowlisted suite inside its paths warns and is
  counted separately; any other suite, any other path, or any HEAD move still
  fails. The list only shrinks and is drained by hand.
- The ratchet's own watched paths are content-hashed around every suite, listed
  or not — without it the ratchet's first write to a path masked every later
  write to that same path, manufacturing the blind spot it was exempted under.
  Found by code review after two validation rounds had passed the earlier form.
  Measured: no additional `git` calls (13 total over 3 suites, identical with
  the ratchet table emptied).
- Transitional by decision, not by omission: an `hitl_decision` in
  `docs/ai/decisions.jsonl` (2026-08-19) records that once suites run in a
  disposable worktree the tripwire, the ratchet and the hashing are deleted and
  their follow-ups closed as moot. **WITHDRAWN 2026-08-23** by a superseding
  `hitl_decision`: the disposable worktree landed and does NOT remove the
  reach — a suite inside one still names the shipping tree via
  `dirname $(git rev-parse --git-common-dir)`, because a worktree shares the
  common git dir. The tripwire is a PERMANENT layer. Exactly one registry item
  closed, and NOT as a defect that was fixed: `fu-tripwire-removal-needs-a-gate`
  was a precondition for a deletion that is no longer planned, and its
  requirement survives as one of the three reopening conditions. Fifteen
  tripwire defects stay open — audit that NAMED SET, not the raw count, which
  reads 16 both before and after. See CHANGE-0160 / SPEC-0148.
- Gated by a new suite, `tests/skills/test-aai-repo-tripwire.sh` (12 arms),
  registered in `tests/skills/suite-map.yaml`; the new library is classified
  `core` in `.aai/system/PROFILES.yaml`.
- Known limits, stated in the vendored library header and the spec rather than
  buried: `git status` reports a path's change class, not its content, outside
  the hashed ratchet paths; an unreadable watched path reverts to class-only; a
  no-hasher environment degrades open with a warning; `.git` internals are not
  observed. Closes `fu-subagent-probe-hits-real-repo` (P1),
  `fu-docnumbering-t013-writes-real-tree` (P2),
  `fu-deslop-test014-no-restore-trap` (P3) and four tripwire follow-ups.

## [v2026.08.23] — fix(deslop): the class-4 corpus tells the truth about what was requested (CHANGE-0150 / SPEC-0136) [L2]

- Three separately-filed registry defects in one function, `resolveAllCorpus`
  (`.aai/scripts/deslop-unrequested.mjs`): the `--all` requirement corpus was
  `docs/specs/**` with `type: spec` only, so a flag requested in a committed
  CHANGE or RFC document was reported as unrequested; an unreadable corpus
  document was skipped silently while `--diff` already named one; and the
  header's per-status counts did not account for every document the resolver
  examined.
- D1 — the corpus widens to `docs/specs`, `docs/issues` and `docs/rfc`,
  directory-independent of a closed five-type set (spec, change, issue,
  techdebt, rfc), on the unchanged three-status filter (accepted,
  implementing, done). `--worktree-guard`, `--worktree-baseline` and
  `--pr-config` — each requested in a committed CHANGE document
  (CHANGE-0125, CHANGE-0096) — are now suppressed. Measured on this
  repository after the change: candidates 65 → 56, suppressed 408 → 417,
  corpus 135 → 331 documents (examined 334).
- D2 — widening the corpus without a second move would have silently
  re-suppressed 7 of the adjudicated-indefensible-candidate rows the
  2026-08-15 remediation deliberately restored (`docs/issues/**` becoming
  part of its own suppression corpus again). The Adjudication Summary table
  in `docs/issues/CHANGE-0145-...md` moves verbatim to a new tracked
  document, `docs/analysis/deslop-candidate-adjudication-20260815.md`
  (`type: research`, outside the corpus on two independent grounds), with a
  pointer left behind. `.aai/SKILL_DESLOP.prompt.md` gains a durable
  convention: findings about this tool belong in `docs/analysis/`, never in
  a requirement document.
- D3 — an unreadable `--all` corpus document is now named with the exact
  sentence the `--diff` path already emits (`NOTE: requirement document(s)
  unreadable, skipped (not searched): <paths>.`); when every corpus document
  is unreadable, the EMPTY-corpus reason names the unreadable paths instead
  of falsely claiming no document matched the filter.
- D4 — exhaustive bucketing replaces the residue count: every document the
  resolver examines lands in exactly one of included, five named excluded
  statuses, `other_status`, `not_requirement_type` or `unparseable_frontmatter`
  (plus `unreadable`), and the header/`--json` print an `examined` count so
  the accounting is provably closed (`examined == count + sum(excluded)`)
  rather than hoped for. In BOTH scopes `examined` is measured before the
  partition — the directory walk's file count under `--all`, the number of
  distinct paths STATE names under `--diff` — rather than re-derived from the
  buckets it is checked against, so the equation is a check that can fail
  rather than an identity. Two `type: research` documents under `docs/specs`
  that previously vanished from every line of output now count as
  `not_requirement_type`. The `--diff` payload balances by the same equation:
  its STATE-sourced corpus can only exclude an unreadable path, and that
  bucket carries the measured count instead of a hardcoded zero.
- PR #265 review remediation (two Codex P2 findings, fixed on the branch
  before merge):
  - `walk()` wrapped `readdirSync` in a bare `try { ... } catch { return
    out; }`, so a corpus directory that could not be read hid every
    requirement inside it while the accounting still BALANCED — the residue
    was invisible by construction, and this scope had just widened the
    exposure by admitting `docs/issues` and `docs/rfc`. An unreadable corpus
    directory is now named in `notes`, in a new
    `requirement_corpus.unreadable_dirs` array, and in an `unreadable
    directories:` header line printed on every `--all` run (zero included, so
    a complete walk is distinguishable from a build that never checked). It is
    deliberately NOT bucketed: the number of documents it hides is unknown, so
    a bucket entry would force a fabricated `examined` increment; the header
    line says in as many words that the directory sits outside `examined` and
    outside every bucket. An ABSENT directory (`ENOENT`) is still not
    reported — that is a known zero. When an unwalkable directory is why the
    corpus came out empty, `empty_reason` names it instead of claiming no
    document matched the filter.
  - the `--all` header's EMPTY branch printed the reason alone and dropped the
    `dirs / types / statuses` clause, contradicting Spec-AC-01's own
    requirement that the header and the json state the same rule — in exactly
    the case where a reader most needs the filter stated. Both branches now
    render one shared rule expression. The `--json` payload already carried
    `dirs`, `types` and `statuses` in the empty case; that is now pinned too.
  - Both fixes are report-only: no gate, no exit-code change, one new JSON key.
    Two new suite pins (TEST-031, and an empty-corpus arm inside TEST-022),
    each proven to bite at full-suite level by an isolated mutation against an
    unmutated green control. Re-measured on this repository after the fixes:
    corpus 332 documents, examined 334, candidates 56, suppressed 417,
    unreadable directories 0 — unchanged from the figures above except the
    corpus count, which moved 331 → 332 when this scope's own CHANGE document
    flipped to `done` at close and thereby joined the corpus.
- Report-only and additive throughout: exit code is unchanged (0 for any
  scan, 2 only for a usage error), and every JSON change is a new key or a
  widened object — no key removed or retyped.
- Four registry follow-ups closed by this scope:
  `fu-deslop-all-corpus-specs-only`, `fu-deslop-allcorpus-unreadable-silent`,
  `fu-deslop-corpus-header-other-bucket`, `fu-deslop-adjudication-self-suppression`.
- NOT delivered, stated plainly: a suite-additivity guard for
  `tests/skills/test-aai-deslop.sh` was mechanized four times, failed
  independent validation four times, and was WITHDRAWN together with the
  suite-additivity clause of Spec-AC-06 — an in-file guard cannot verify its
  own file. The suite has no mechanical protection against an arm or an
  assertion being deleted, exactly as it had none before this scope. Carried
  as `fu-deslop-suite-additivity-guard` (P3).
- The ride surfaced nine separate "a check that could not fail" defects in
  work produced during it; each was filed to the registry rather than
  silently fixed.

## [v2026.08.23] — fix(follow-ups): CLI hardening — dashed flag values, unreadable-ledger refusal, malformed-id naming, understatement note (followups-cli-hardening) [L1]

- Four separately-filed registry defects in `.aai/scripts/follow-ups.mjs`,
  shipped as one scope because they share one file, one fold and one suite:
  the first of six planned cluster rides against a 54-item backlog that
  one-item-per-ride cannot drain.
- D1 — a flag value beginning with two dashes (`--what "--decisions is
  undocumented"`) is now accepted verbatim unless it is EXACTLY a token the
  subcommand knows; the `--flag=value` form is the escape hatch for the one
  residual case (a value that IS a known flag name, e.g. `--what=--why`). The
  same defect also silently swallowed a value equal to `--help` into a help
  print at exit 0 — fixed in the same change, since it is the same bug in the
  same function.
- D2 — **behaviour change**: `--ledger` naming a path that exists but is not
  a readable file (most notably a directory) now exits 2, naming the path and
  the reason, instead of exiting 0 and reporting "the registry is empty". The
  absent-ledger contract (ENOENT) is untouched on both the CLI (still exit 2)
  and the exported `loadRegistry` (still `missing: true`, exit 0 through the
  report). Every `--ledger` invocation in this repository was enumerated and
  none passes a directory, so nothing in-repo regresses; a downstream project
  that does would newly see exit 2 where it saw exit 0 before.
- D3 — a folded item whose id does not match the id grammar (or exceeds the
  40-char limit) is now named on all three surfaces — the `list` row carries
  `MALFORMED-ID`, the JSON item carries `id_malformed: true`, and
  `counts.malformed_ids` plus a NOTE record the count — and REMAINS in the
  open count, deliberately: excluding it would recreate, one layer down, the
  exact silent-undercount defect this scope exists to remove. A tool-derived
  legacy id (`fu-<slug>-<yyyymmddThhmm>`) is never marked malformed.
- D4 — the malformed-line exclusion note now states that every count above
  may therefore be UNDERSTATED, not just that lines were excluded; the
  existing note prefix is unchanged so pre-existing assertions on it keep
  matching.
- `.aai/scripts/generate-factory-report.mjs` is NOT edited: the report
  reaches this fold only through the exported `loadRegistry`, whose
  always-exit-0 contract is untouched by the D2 CLI-side exit-code change.

## [v2026.08.23] — feat(factory-report): per-scope cost readout — elapsed vs agent time, tokens with denominator, rework share (ride-cost-readout) [L1]

- The factory report never totalled one scope, so answering "how long did
  this take" or "how many tokens" meant reading `docs/ai/METRICS.jsonl` by
  hand — which happened four times on 2026-08-16/17. Adds one additive
  `scope_cost` block plus one `<section id="scope-cost">` to the existing
  factory report. Report-only: no gate, no exit-code change.
- Two distinctly-labelled time figures per scope — `Elapsed (wall clock)`
  (first run start to last run end) and `Agent time (summed)` (sum of each
  run's own duration) — because they diverge in both directions and neither
  bounds the other (measured 2026-08-17: 25.0h/17.7h on
  `deslop-scope-and-unrequested-engine`, 14.6h/11.1h on
  `role-verification-guards`; agent time exceeds elapsed on 23 of 124 rides
  where roles ran concurrently).
- Token totals come only from the canonical `extractUsageTotal`
  (`.aai/scripts/lib/usage-note.mjs`), every cell carries its own
  `runs_marked`/`runs_total` denominator, and a scope with zero marked runs
  renders a named `no usage marker (0/N runs)` line — never a zero.
- The rework figure counts `Remediation` runs structurally (never a role-prefix
  guess against `reliability`), shares only measured tokens, and is labelled
  for what it counts — remediation, never a failure rate: 18 of 32
  remediation-carrying rides record `validation_fails: 0`.
- Extends `.aai/scripts/generate-factory-report.mjs`'s existing ride/run loop
  (no new file, no second read of the ledger) and
  `tests/skills/test-aai-factory-report.sh` (TEST-031..037, TEST-039); the
  existing `test_026_role_consumption_backcompat` byte-stability pin is
  extended in place, its committed goldens untouched.

## [v2026.08.23] — fix(docs-model): two raw NUL bytes no longer make a shared library invisible to grep (CHANGE-0147) [L1]

- `.aai/scripts/lib/docs-model.mjs` carried two literal NUL bytes inside a
  template literal used as a duplicate-detection key, so `file` classified the
  whole file as binary data. POSIX and BSD `grep` skipped it without saying so;
  `git grep` and ripgrep still matched, so the failure landed exactly where it
  was least visible — this repo's own test suites, which use POSIX grep.
- Replaced the raw bytes with the escape form. Proven a runtime no-op: the key
  string is identical, its separator still has char code 0, and the rest of the
  file is byte-for-byte unchanged.
- The consequence was larger than a spelling fix: code review proved with a
  planted canary that the negative taxonomy guard at
  `tests/skills/test-aai-delta-stage2.sh:210` found nothing and logged PASS, so
  it had been silently inert. This change re-arms it and the suite stays green.
- Found by the 2026-08-17 registry triage, not by any test. Nothing in the repo
  checks for NUL bytes in tracked text (now fu-no-nul-guard, P2) — filed as fu-escape-literals-self-inflict
  after the same byte was accidentally reintroduced three times while writing
  this change up.

## [v2026.08.23] — fix(guards): four report-only verification guards close role-trust gaps (CHANGE-0146-role-verification-guards / SPEC-0133-spec-role-verification-guards) [L2]

- Four places where one role took another's word and nothing verified it,
  found on the CHANGE-0145 ride. Each fix is ONE warning on an existing
  surface — no new script, no new gate, no exit-code change.
- G1: `close-work-item.mjs` now warns on stderr (`post-merge-close`) when the
  delivery `--commit` is already an ancestor of the resolved upstream default
  ref — a `git merge-base --is-ancestor` predicate, never the PR API, so the
  close ceremony stays network-free. Fail-open on any git failure; emitted
  once per invocation, even on a pair-close.
- G2: `orchestration-dispatch.mjs` now stamps a `validation_verdict` event
  (new `append-event.mjs` type, `docs/ai/EVENTS.jsonl`, not `last_validation`
  — L3-protected `state.mjs` stays untouched) carrying the sha256 tree hash a
  recorded pass verdict was judged against, under the existing `--confirm`
  opt-in. The next tick's `decide()` compares it against the current tree
  hash and sets an additive `advisories: ["validation_verdict_stale"]` key
  plus one stderr line when the tracked tree moved under the verdict —
  report-only, rule/verdict/role/reasons/exit code unchanged.
- G3: `.aai/SKILL_TDD.prompt.md` Phase 4 now recommends the full framework
  sweep (`tests/skills/test-framework.sh`) before a done/complete claim at
  ceremony_level 2 and 3 (absent/unreadable level fails closed to 2; demoted
  from REQUIRED to RECOMMENDED at round-3 remediation, Q4 — see below); not
  recommended at 0/1, where the level itself is the sanctioned reason.
- G4: `.aai/SKILL_TEST_SKILLS.prompt.md` now teaches waiting on the disk
  artifact (`summary.txt`'s final content, the literal `AAI Skills Test
  Summary`), never a pattern in the process output stream — the framework
  writes `summary.txt` twice, so existence alone is not completion.
- Fixed at remediation (round 2, B4): G2's tree hash was blind to a content
  edit inside a tracked file that was ALREADY dirty — `git status
  --porcelain` carries only a path and a status letter, never bytes, so the
  dominant shape on a live ride (a file already modified when the pass
  verdict was judged) went undetected. `computeTreeHash` now also folds in
  `git diff HEAD`'s filtered patch text (same `TREE_HASH_EXCLUDE_PATHS`
  denylist applied to both inputs), closing the blind spot at roughly 20ms
  added cost per dispatch tick.
- Fixed at remediation (round 3): B-1 — the `validation_verdict` stamp was
  first-observation-per-REF, never per-VERDICT, so a re-validation after
  remediation never refreshed it and the staleness advisory latched
  permanently ON; the stamp now re-fires whenever a validation round has
  completed since the last stamp. Q4 — G3's REQUIRED sweep demoted to
  RECOMMENDED (see above): the break-even arithmetic behind REQUIRED was
  self-refuting, and the cost model ignored that `VALIDATION.prompt.md`
  already mandates the identical full sweep one role later at the same
  ceremony population. N-A — Spec-AC-07's universal-negative claim about the
  `OUTPUT_STREAM_WAIT_RE` regex narrowed to what its test arm actually
  verifies. N-B — the close-work-item content-hash pin's OK-status assertion
  hoisted into one shared, hoisted guard (`close_work_item_pin_assert`) both
  real callers now delegate to. N-C — `git diff HEAD`'s buffer raised
  16 → 64 MB and `TREE_HASH_EXCLUDE_PATHS` confirmed to filter it. NB-6 —
  `append-event.mjs`'s hash-description comment corrected for the B4 diff
  fold-in. NB-7 — `tests/skills/suite-map.yaml` now globs
  `close-work-item.mjs` and the new pin library from both suites that depend
  on them.
- Fixed at remediation (round 4): BLOCKING-1 — the re-stamp compared
  `last_validation.run_at_utc` against the stamped event's `ts` with
  lexicographic `>`; the two producers emit ISO 8601 at DIFFERENT precision
  by design (`append-event.mjs` keeps milliseconds, `state.mjs` truncates to
  the second), so a verdict recorded in the SAME wall-clock second as its own
  stamp compared as strictly newer than it, re-stamping (and silently
  healing a genuine staleness advisory) on ticks where nothing new was
  recorded. Both sides are now parsed via `Date.parse` and compared as
  instants. N-4 — the staleness advisory keyed off the stamped event's own
  `status`, never STATE's current `last_validation.status`, so after a
  verdict reset the advisory could still claim "the recorded pass verdict"
  about a pass verdict STATE no longer holds; it now requires both to agree.

## [v2026.08.16] — feat(deslop): scope becomes a parameter, class 4 gets a contract-surface engine (CHANGE-0145 / SPEC-0132) [L2]

- `/aai-deslop` was hardcoded to the current diff, and its class-4 row
  ("Unrequested features") was a table entry no code checked — class 4 only
  fired when the agent happened to notice. Scope is now an explicit
  parameter, and class 4 has a mechanical detector both scopes share.
- New `.aai/scripts/deslop-unrequested.mjs` (Node stdlib only, read-only,
  never writes a file): `--diff [--base <ref>] [--json]` walks the current
  diff (added lines only); `--all [--json]` walks `.aai/scripts/**` and
  `.aai/system/*.yaml` only, not the whole `.aai/` tree, for
  class 4 only. Invoked with neither flag (or both, an ambiguous scope) it
  performs no scan and exits 2 with a usage line — fail-closed, so the
  absence of a scope decision can never be silently resolved into one.
- Two closed, pattern-based extractor kinds: `cli-flag`, `yaml-key` — both
  CONTRACT SURFACES a requirement is expected to name (a flag a human types,
  a config key a human sets). Owner decision, 2026-08-15 (amends the frozen
  spec — see its Amendment note): the original five kinds included
  `mjs-export`, `sh-func` and `ps1-func`, which extracted INTERNAL symbols
  absent from every spec by design, so their absence carried no signal;
  those three were REMOVED (245 of 390 real-tree candidates, matching the
  code review's hand count of internal helpers). `cli-flag` also gained a
  precision fix (closed follow-up `fu-deslop-cliflag-kind-precision`): CSS
  custom properties and flags this code merely passes to an external
  subprocess (git, gh, or any other binary it shells out to) no longer
  misreport as this repo's own CLI surface (30 + 35 of the original 139
  cli-flag candidates). Real-tree `--all` candidate count: 390 → 75 → 70
  (round-5 remediation, next bullet). A symbol is suppressed only when its
  exact token appears as a whole word anywhere in the body text of the
  requirement corpus (`--diff`: `docs/ai/STATE.yaml` current_focus's
  `spec_path`/`primary_path`; `--all`: every `docs/specs/**/*.md` with
  `type: spec` and status accepted/implementing/done).
- Round-5 remediation (validation findings V5-1/V5-2): the `.sh`/`.ps1`
  external-tool exclusion was undocumented, unsound (a hardcoded 10-binary
  bare-word-anywhere-in-line test that fired inside comments/quoted strings
  and could sweep a script's OWN flag sitting before the external mention)
  and untested — now command-word- and position-based, documented in D3
  alongside the `.mjs` mechanism, and guarded by a mutation-proven TEST-015
  shell arm. `cli-flag` extraction now also excludes comment-only
  occurrences everywhere (not just external-tool comments) and resolves one
  level of local array indirection at `.mjs` external-call sites (`const
  ghArgs = [...]; runGh(ghArgs)`-shaped code). Every one of the resulting 70
  real-tree candidates is walked and adjudicated — a one-sentence defense or
  an explicit indefensible-and-why admission — in
  `docs/ai/reports/deslop-candidate-adjudication-20260815.md` (60 defensible,
  10 indefensible; the prior round's self-reported 5 indefensible rows were
  incomplete). That path is gitignored (`.gitignore:21`) and unavailable to
  readers of this changelog; the tracked summary of the 10 indefensible rows
  lives in `docs/issues/CHANGE-0145-deslop-scope-and-unrequested-engine.md`'s
  Adjudication Summary section.
- Every report — human and `--json` — carries a LIMITS block naming the
  detector's own upper bound on false negatives from prose suppression (the
  suppressed count) so a short candidate list is never mistaken for a clean
  bill of health.
- `.aai/SKILL_DESLOP.prompt.md` gained a `## Scope` section (ask-and-stop
  when no scope is given, offer `--all` on an empty diff) and its old
  absolute "diff-scoped only" rule now names the scope it binds.
- Governance: `PROFILES.yaml` extended entry for the new script,
  `tests/skills/suite-map.yaml` `suites.aai-deslop` row, and the prompt-diet
  ledger true-up (TEST-012 pin `-5262` → `-4052`, G=1210 B).

## [v2026.08.14] — feat(allocator): generated pages regenerate at the rename, by machine (CHANGE-0143) [L3]

- Twice in one day the ride shipped a link to a file that no longer existed.
  The allocator renames `SPEC-DRAFT-<slug>.md` to `SPEC-<NNNN>-<slug>.md` and
  rewrites the SOURCES, then regenerated exactly one PROJECTION of them
  (`docs/INDEX.md`) — leaving `docs/ai/overview.html`, `overview-data.json` and
  the `docs/USER_GUIDE.md` rollup holding the pre-rename path. Those bytes were
  committed, pushed and read by the review bots before the close ceremony's own
  regen ever fired, because close runs AFTER `gh pr create`.
- `.aai/scripts/allocate-doc-number.mjs` now regenerates the spec-path pages at
  the rename: `regenerateSpecPagesBestEffort()` runs `generate-overview.mjs`
  then `generate-userguide-rollup.mjs` immediately after the existing
  `regenerateIndex()`, on the success path of an allocation only. `--dry-run`
  returns before it; `--guard`, `--backfill` and `--reserve` never enter it.
  factory-report and dashboard are excluded on a measured survey (their
  artifacts embed bare ids, never a `docs/specs` path).
- Honest degradation, mirroring close-work-item's regen tail: an absent
  generator is skipped silently, a failing SPEC-PAGE generator costs exactly
  one `allocate-doc-number: INFO <generator> regen skipped (best-effort,
  non-fatal):` line on stderr, and no exit code changes. No new gate anywhere.
  The pre-existing `regenerateIndex()` still degrades SILENTLY — outside this
  scope's signed L3 surface, named in the file header and tracked as
  `fu-index-regen-silent-degrade`.
- The completion line now names every page it actually regenerated, and
  `.aai/SKILL_PR.prompt.md` step 1b names them in BOTH its what-it-regenerates
  line and its in-scope STAGING list — staging is scope-only, so an unstaged
  regenerated page ships a dead link and makes the whole fix inert.
- Detection, because prevention is one call site: `tests/skills/test-aai-doc-numbering.sh`
  gains a check over a CLOSED list of eight tracked generated pages that flags a
  `<TYPE>-DRAFT-<slug>` token only when its numbered counterpart exists (exact
  slug anchoring; the spec/test corpus and `docs/ai/STATE.yaml` are never read).
  RED-proven by byte-exact replays of both real incidents, from static fixtures
  and from git history.
- `.aai/scripts/close-work-item.mjs` is byte-unchanged and pinned so by a test.

## [v2026.08.14] — feat(spec-lint): mark it, do not assert it — a freeze-time gate on unverified claims (CHANGE-0144) [L1]

- Our spec vocabulary had no way to say "I could not verify this", so an
  unverified claim read exactly like a verified one. It now has one canonical
  marker, `[NEEDS-CLARIFICATION: <specific question>]` — hyphenated, uppercase,
  case-sensitive, matched on the OPENING token so a bare or unterminated marker
  still counts (fail closed). **Resolution is deletion**: answer the question,
  write the answer as the claim, remove the marker. Every resolution is a diff
  hunk a reviewer can read.
- `.aai/scripts/spec-lint.mjs` gains three rules in ONE block, guarded by the
  existing in-flight-status predicate (terminal docs are history and stay
  silent): `unresolved-clarification` (one finding per live marker with its
  1-based line and the question text), `clarification-cap-exceeded` (advisory —
  more than 3 markers in one document, reported once at the fourth, naming the
  cap and the trim order scope > security/privacy > UX > technical detail) and
  `ac-vague-term` (advisory forever — `scalable`, `secure`, `robust`,
  `quickly`, whole-word, in AC Status Description cells only).
- `.aai/scripts/spec-freeze.mjs` blocks by INHERITANCE: `unresolved-clarification`
  is one more string in the existing `PRECONDITION_RULES` array, so the existing
  precondition pass refuses at exit 3 writing nothing. The two advisory rules
  are deliberately absent from that array — a cap breach can never refuse a
  freeze.
- Specimens are exempt: a marker inside a fenced block or an inline code span is
  documentation, not an occurrence. The mask that produces the exemption
  replaces hidden characters with spaces but PRESERVES newlines and `|`, so no
  line number and no table cell count moves, and it feeds only the new rules.
- `fast` was measured OUT of the vague-word list: 12 table rows across 6 specs
  at origin/main, all 12 domain vocabulary ("fails fast", "fast path", "LANE
  fast") — a 12/12 false-positive rate. A control fixture derived from the real
  SPEC-0112 pins the exclusion.
- ZERO added ceremony, on purpose (RESEARCH-0001 F14: spec-driven ceremony cost
  33 min against 8 min of plain prompting with no measured quality gain). No new
  script, step, agent invocation, CLI flag or exit code — spec-lint still
  returns 0/1/2 and spec-freeze 0/1/2/3 — and the whole prompt-corpus delta is
  ONE 423 B sentence in `.aai/PLANNING.prompt.md`, credited 1:1 in the diet
  ledger.
- `docs/USER_GUIDE.md` documents the vocabulary, the cap, the priority order,
  the five DON'T-ASK defaults and the three rule ids — and states the limits
  plainly: a confident FALSE assertion carrying no marker (the CHANGE-0140
  shape) is NOT caught, deleting a marker without answering it satisfies the
  gate, a marker added after freeze blocks nothing, and intake documents are
  gated by nothing automatic. It is not a false-claim detector. The section's
  stale "never writes files or hard-gates" claim is replaced by the precise
  split (spec-lint never blocks; spec-freeze reads a named subset of its rules).

## [v2026.08.14] — feat(decisions): typed, queryable follow-up registry on the existing decision ledger (CHANGE-0142) [L2]

- Deferred work stops disappearing. `docs/ai/decisions.jsonl` gains two typed
  record shapes — `follow_up` (id, raising ref, severity, one-line finding,
  one-line rationale, source) and `follow_up_status` (done/dropped,
  resolved_by) — reusing the ledger's existing key vocabulary, so no existing
  consumer sees an alien shape. Resolution is ALWAYS a second appended line;
  nothing is ever rewritten.
- NEW `.aai/scripts/follow-ups.mjs` (`list` / `add` / `close`, PROFILES `core`):
  folds the registry as a projection on every read (first `follow_up` per id
  wins, statuses applied in `ts` order, latest wins), filters by `--ref`,
  `--status` and `--age-days`, emits `--json`, and degrades with a NAMED note
  for every hostile input — `#` comment lines, a malformed line, an id-less
  legacy entry (folded under a derived `fu-<ref-slug>-<yyyymmddThhmm>` id), a
  duplicate id (first wins), a dangling status, an unparseable or future
  timestamp. Ids are slugs (`^fu-[a-z0-9]+(-[a-z0-9]+)*$`, max 40), never
  renumbered, so a `closes fu-<slug>` citation stays true; dense sequential
  ids were rejected on the github/spec-kit#4065 renumbering lesson.
- `add` exists instead of a hand-authored JSON line for a SAFETY reason:
  `routine-emit.mjs` reads this ledger fail-closed over its whole contents, so
  one malformed hand-written line silently revokes merge authorization for
  every scheduled routine. Going through the tool makes that class unreachable
  (write-refuse at exit 2 on a bad id shape, an over-length id, a duplicate id,
  a missing flag or a bad severity — with the ledger byte-length unchanged;
  read-tolerate everywhere).
- `close --id --resolved-by` appends the status line and PROVES the flip: it
  re-reads the ledger from disk, re-folds it, prints the new status and exits 0
  only when the re-read confirms it (exit 1 when a later-dated status record
  shadows the append). Re-closing is idempotent with a note.
  `close-work-item.mjs` is deliberately NOT wired — its rollback arm truncates
  a telemetry ledger by byte length, and a bug in a second such arm would
  delete decision history.
- BACKFILL, pure append: 14 clause-derived lines (one per `FOLLOW-UP`
  occurrence across the 11 pre-change disposition entries, each citing its
  source line's `ts` as `source_ts`) plus 3 paired `follow_up_status` lines for
  clauses already resolved by shipped work (CHANGE-0135/e398686,
  CHANGE-0138, CHANGE-0139 at 16:05, CHANGE-0141/PR #256). Every pre-existing
  byte is untouched — pinned by a `git show main:` byte-prefix compare with a
  planted-rewrite mutation control.
- Factory report gains a read-only `follow_ups` block + `<section
  id="follow-ups">` (open count, oldest age in days, oldest-first items with
  id/ref/severity/age) and a `--decisions <path>` flag. The generator IMPORTS
  the CLI's fold rather than re-implementing it, so the report's `open_count`
  and `follow-ups.mjs list --json` can never disagree. Exit contract unchanged:
  always 0 on a readable or absent ledger.
- ONE prompt-corpus byte spend: `.aai/SKILL_CODE_REVIEW.prompt.md`'s WARNINGS
  POLICY clause (b) reworded from the abstract "decision id + rationale" (a
  thing this repo had no shape for) to the concrete typed follow_up and its
  `follow-ups.mjs add` invocation. Measured +200 B, exactly the spec's budget
  ceiling; diet ledger trued up and the TEST-012 pin moved -6044 -> -5844 with
  headroom unchanged at 1622/2048.
- NEW suite `tests/skills/test-aai-follow-ups.sh` (7 tests: schema/id
  discipline, query determinism and filters, degrade-with-NOTE + zero-network
  source pins, backfill accounting, history integrity with a mutation control,
  the close path, and the routine-emit fail-closed consumer seam with its own
  mutation control), plus two new arms in
  `tests/skills/test-aai-factory-report.sh`. New product doc
  `docs/product/aai-decisions.md`.

## [v2026.08.14] — fix(release+dashboard): released-region class pin, corruption-proof payload embed, link-form drift extraction (CHANGE-0141) [L1]

- Released-CHANGELOG class guard (third glued/damaged-heading incident,
  bc056cd): NEW test_025 in tests/skills/test-aai-release.sh byte-compares
  the live CHANGELOG's released region (first `^## [v` line to EOF) against
  the same region of `git show <tag>:CHANGELOG.md`, where the tag is the
  FIRST `v[0-9]*` version-sorted (`-v:refname`) tag that is an ancestor of
  HEAD — glue, deletion, retitle or reorder of ANY released heading at any
  age now FAILS naming the tag and the first divergence; unreleased-zone
  edits never trip it; tagless/unreachable-tag repos soft-skip with a NAMED
  reason and the pass message names the resolved tag (non-vacuity witness in
  every CI log). NEW test_026 drives the same helper through a scratch-repo
  matrix (bc056cd-shape glue FAILS, deep-history retitle FAILS,
  unreleased-only edit PASSES, tagless repo yields the named skip).
  RED-first: both mutations passed the ENTIRE pre-change suite
  (docs/ai/tdd/red-20260813T193830Z-*-released-region-pin.log).
- generate-dashboard.mjs payload embed made corruption-proof (review +
  Copilot both proved page death): the escape chain now runs
  backslash-doubling FIRST (the old `<`/backtick/backslash order re-exposed
  the backtick escape), escapes backticks and `${`, neutralizes `<` LAST,
  and all five `{{...}}` template substitutions take function-replacement
  form so `$&`-style replacement patterns in the payload are inert. NEW
  test_012 (hostile fixture: backtick, `${boom}`, backslash-before-backtick
  runs, `$&`, `</script>` — embedded script parses and the decoded payload
  deep-equals the sidecar dashboard-data.json) and test_013 (structural pin
  on chain order + function form; real-ledger embed round-trip) in
  tests/skills/test-aai-dashboard.sh. Real-ledger sidecar byte-identical
  pre/post fix (generatedAt-normalized cmp). RED-first: pre-change hostile
  page is a SyntaxError (docs/ai/tdd/red-20260813T193830Z-*-hostile-embed.log).
- userguide-drift forward extractor admits markdown-link-form mentions:
  `[` joins the MENTION_RE anchor class and the extractor self-check gains
  a `[/aai-probe-link](...)` positive control — a regressed extractor fails
  before ever touching the guide. RED-first: the pre-change regex extracted
  nothing from the planted link-form control
  (docs/ai/tdd/red-20260813T193830Z-*-linkform-extractor.log).

## [v2026.08.14] — fix(reporting): USER_GUIDE true-up, dashboard reads note-carried usage, named no-data panels (CHANGE-0140) [L1]

- USER_GUIDE truth (owner audit 2026-08-13): the two dead skill-alias
  comments (`# or /aai-feedback-triage`, `# or /aai-feedback-upsert`) are
  removed — the `.mjs` feedback engines are real and stay documented; only
  the slash aliases had no `.claude/skills/` counterpart. `/aai-factory-report`
  (shipped CHANGE-0130, previously unmentioned) gains a hand-authored section
  next to `/aai-dashboard` (four KPI families, per-ISO-week trend,
  auto-refresh at close, when-vs-dashboard comparison), a Monitoring &
  Analysis table row and a quick-reference entry — all outside the
  AAI:USERGUIDE-ROLLUP markers.
- NEW tests/skills/test-aai-userguide-drift.sh reconciles USER_GUIDE against
  `.claude/skills/` in BOTH directions with an anchored extractor (slash
  preceded by BOL/whitespace/backtick/paren/pipe — script paths and URLs are
  structurally excluded, no fuzzy allowlist) and in-test exception arrays
  (forward: the three bootstrap-generated examples; reverse: empty).
  RED-first: the pre-change run names both dead aliases and
  aai-factory-report (docs/ai/tdd/red-20260813T175818Z-*.log).
- generate-dashboard.mjs now parses note-carried usage: real `agent_runs[]`
  carry `tokens_in/out: null` with harness usage as an undecomposed
  `usage_total_tokens=<N>` note, so token charts rendered all-zero.
  The generator imports `extractUsageTotal` from the canonical
  `.aai/scripts/lib/usage-note.mjs` grammar (single-source contract intact)
  under a strict precedence rule: explicit finite in/out wins, else the
  marker's TOTAL (never fabricated into an in/out split), else no
  contribution. `tokensByTime` gains an additive per-day `total`; the
  template's token chart gains a Total series alongside Input/Output.
- Named no-data panels: a chart section whose source stat is absent across
  the whole dataset (tdd/worktree/publish on today's real ledger, or tokens
  with zero signal) renders a greppable
  `<div class="no-data" data-panel="...">No data recorded in this dataset</div>`
  in place of its canvas — never a bare empty axis; fixture-proven in both
  directions by the NEW tests/skills/test-aai-dashboard.sh.
- SKILL_DASHBOARD.prompt.md's "Tokens are mostly null ... known gap" caveat
  replaced by the truthful note-parse description (+598 B, diet-ledger entry,
  TEST-012 pin -6642 -> -6044); NEW docs/product/aai-dashboard.md product doc
  (capability aai-dashboard); suite-map rows for both new suites.

## [v2026.08.13.2] — docs(contract): canonical test invocation — one allowlist-stable command shape per platform, wrapper never bypassed (CHANGE-0139) [L1]

- Field evidence (downstream Codex on Windows) showed an agent bypassing the
  vendored dispatcher with `& 'C:\Program Files\Git\bin\bash.exe' ..\..\...`
  — no environment canonicalization, no watchdog, no exit contract, and a
  fresh approval dialog on every call because the command shape varied. The
  invocation shape is now a stated CONTRACT: Windows
  `powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 <command...>`,
  POSIX `bash .aai/scripts/aai-run-tests.sh <command...>`, always from the
  repository root (cd there first — never relativize the script path), and
  never direct `bash.exe`/`sh`/`wsl` for test runs.
- The contract lives verbatim on `docs/TECHNOLOGY.md` (authoritative),
  `.aai/templates/TECHNOLOGY_TEMPLATE.md` (downstream skeleton),
  `.aai/AGENTS.md` (agent-facing echo), both wrapper Usage headers
  (comment-only — the `.ps1` header's `pwsh -File` guidance is aligned to the
  5.1-safe `powershell` shape), the product doc, and six prompt invocation
  mentions plus `DYNAMIC_SKILLS.md` gain the `bash ` prefix.
- Operators allowlist exactly two stable prefixes once
  (`docs/USER_GUIDE.md` "Approval allowlist: two stable prefixes").
- aai-doctor CAT-16 detail gains `canonical_invocation` — a tri-state probe
  (`carried: true / false / 'UNKNOWN'` with named reasons and the
  `/aai-update` remedy) over the two prefix literals in `.aai/AGENTS.md`;
  CAT-16 stays PASS-only, detail under `--json` only, no new exit codes,
  zero network. Wrapper BEHAVIOR is unchanged (parity pins and both suites
  prove it); the prompt-diet ledger credits the measured corpus delta.

## [v2026.08.13] — fix(doctor/update): honesty batch — block-anchored codex exec probe, CLI tri-state, BOM parity, named config/prune degrades (CHANGE-0138) [L1]

- CAT-16's codex `exec` observation now parses `codex --help` anchored to
  its `Commands:`/`SUBCOMMANDS:` block (column-0 header, whitespace-indented
  block bounded by the next non-empty column-0 line, token exactly `exec`
  with tab / single-space / wider separators all accepted). Indented prose
  can no longer fabricate `available: true`, tab or single-space command
  lists no longer false-negative, and help output with no command-list block
  yields the honest `UNKNOWN` with a reason naming the missing block —
  proven by an 11-fixture battery through the real doctor.
- `resolveCliVersion` returns a tri-state record `{ present: true | false |
  'UNKNOWN', version, reason }`: a resolved executable whose `--version`
  yields no stdout is `present: true, version: null` with a named reason
  (the `stdout || stderr` fallback is deleted — a stderr diagnostic is never
  presented as a version), and a timed-out or non-ENOENT-failing probe is
  the literal `UNKNOWN` (the ad-hoc `unknown: true` flag is retired). The
  CAT-16 line distinguishes absent from unknown — `2/3 agent CLI(s) present
  (1 without version), 1 unknown` — with strict-equality counts; CAT-16
  stays PASS-only and the doctor exit map is unchanged.
- A UTF-8 BOM no longer hides a first-line config key from either column-0
  parser: `update-doctor-report.mjs` AND `update-check.mjs` strip exactly
  one BOM at index 0 via a byte-identical twin statement (SEAM-3 parity,
  pinned behaviorally on both parsers plus structurally across both files).
- `update-doctor-report.mjs` stops degrading silently: an
  exists-but-unreadable config (non-ENOENT) emits one named stderr WARNING
  with the path and error code and still defaults on; retention-prune
  failures emit at most one stderr line per run naming the first undeletable
  path and the count of additional failures. Stdout keeps its
  exactly-one-line contract and exit 0 in every arm.

## [v2026.08.13] — feat(update): every successful /aai-update ends with a doctor field report (CHANGE-0137) [L1]

- After a successful, non-dry-run sync, both update entrypoints now invoke
  the new `.aai/scripts/update-doctor-report.mjs` (one shared engine — never
  twin shell implementations): it runs the freshly vendored doctor with
  `--json` under a 240 s bound and writes a provenance-stamped field report
  to `docs/ai/reports/doctor-<UTC>-<machine>.md` (runtime-ignored; newest 10
  of exactly that name shape kept — sync-conflict and validation reports are
  untouchable by construction). The update tail prints one line with the
  DOCTOR verdict and the report path; a doctor exit 1 still writes the
  report (a FAIL-bearing machine is exactly the one the fleet wants a report
  from). Every failure anywhere in the path — node/doctor missing, timeout,
  usage error, unparseable output, helper crash — degrades to exactly one
  named `DOCTOR-REPORT SKIP <reason>` line and can never change the update's
  own exit code.
- New `post_update_doctor: on|off` dial in `docs/ai/update-config.yaml`
  (absent == on; `off` prints a named disabled-by-config line, never
  silence; an unknown value warns and behaves as on). The existing
  update-check parser is unaffected by the new key.
- Docs state the fleet loop — update → report → attach when filing an issue:
  USER_GUIDE `/aai-update` section, new docs/product/aai-update.md, pointer
  from docs/product/aai-doctor.md.

## [v2026.08.13] — ci(ps1-quality): functional-WSL1 leg, 5.1-only fallback proof, weekly image-drift canary (CHANGE-0136) [L1]

- The leg's first four live runs each caught a real latent defect no other
  platform could see — exactly the blind spot this change closes:
  `Start-WslProbeProcess`'s all-quoted argv broke wsl.exe's raw-token
  `-e` flag matching (probe 127 → silent Git Bash fallback on every
  WSL-functional host; quoting is now selective), `ConvertTo-WslPath`
  invoked wslpath through the distro's login shell which ate the Windows
  path's backslashes (delegation died 127 inside WSL; now execs via `-e`),
  setup-wsl@v7's catalog rejects unversioned distro names (Debian-12),
  and a non-ASCII em-dash in a 5.1-parsed step string mojibaked into a
  U+201D closing quote under the BOM-less ANSI read (ASCII-only rule
  pinned in a comment). Both wrapper fixes carry RED-proven Pester pins.
- New `windows-wsl1` job in `.github/workflows/ps1-quality.yml` installs a
  real WSL1 Debian distro (`Vampire/setup-wsl@v7`, major verified current at
  build time) and proves live, for the first time in CI: the wrapper's WSL
  branch (`AAI-BRANCH: WSL` on a real `aai-run-tests.ps1` invocation), the
  vendored selftest's three CAT-14 arms with WSL semantics (success exit 3
  with the marker written through the payload `wslpath` translation, timeout
  124, spawnfail 125 with the decoy reached because wsl.exe is hidden), CAT-15
  `wsl: functional`, and the full `tests/skills` Pester suite under Windows
  PowerShell 5.1 with the identical floor/ceiling/skip discipline. Three
  non-vacuous controls fail the leg loudly instead of degrading it into a
  duplicate Git Bash run: the exit-42 functional sentinel, `wsl -l -v`
  VERSION 1, and `wslpath` translating into `/mnt/c`.
- The existing `windows-5_1` job gains a 5.1-only step: `pwsh` is hidden from
  a doctored CHILD environment's PATH (nothing on the host is uninstalled or
  renamed), control-asserted in both directions (resolvable undoctored,
  unresolvable inside the child with a distinct exit code);
  `Resolve-SelfTestEngine` returns `powershell` and all three CAT-14 arms
  PASS under powershell.exe for real.
- Weekly cron `0 5 * * 1` plus a schedule-only canary run-name turn a GitHub
  runner-image update into a named scheduled failure instead of breaking the
  next unrelated PR.
- Honesty: GitHub-hosted runners cannot run WSL2 (no nested virtualization) —
  the new leg proves WSL1 only, and WSL2-specific failures (e.g. the
  E_ACCESSDENIED class) remain field-only; stated in the workflow header,
  `docs/product/windows-test-wrapper.md` and `docs/TECHNOLOGY.md` (the stale
  blanket "not verified by this repo's own CI" sentence replaced; the 5-row
  platform matrix byte-unchanged).
- New shape pins `test_019`..`test_023` in
  `tests/skills/test-aai-win-fallback.sh` (RED-proven on the pre-change
  tree); the `AAI_EXPECTED_WIN_SKIP_COUNT` declaration moved from job-level
  to workflow-level env — still declared exactly once, now consumed by both
  windows jobs (test_017's pin holds unchanged).

## [v2026.08.13] — feat(doctor): Windows self-test, environment and agent-CLI probe (CHANGE-0135) [L1]

- `/aai-doctor` (`.aai/scripts/aai-doctor.mjs`) gains three new categories:
  `CAT-14` Windows Self-Test runs the REAL `.aai/scripts/aai-run-tests.ps1`
  wrapper three times (success / timeout / induced spawn failure) on the
  machine `/aai-doctor` runs on, `CAT-15` Windows Environment reports
  case-colliding env var groups, PowerShell engines, Git Bash candidates and
  the WSL tri-state, and `CAT-16` Agent CLI Probe reports `claude`/`codex`/
  `gemini` presence and verbatim version, with the four
  `SUBAGENT_PROTOCOL` capability fields honestly reported `UNKNOWN` (never
  inferred from an installed CLI's name).
- New `.aai/scripts/aai-win-selftest.ps1` dot-sources the existing
  `.aai/scripts/aai-run-tests.ps1` for its probe functions (the wrapper's
  own header blesses dot-sourcing to define-without-run) — never a second
  implementation of WSL/Git-Bash resolution or the env-collision rule.
  CAT-14's induced spawn-failure arm doctors only a throwaway CHILD
  process's environment (a temp-directory decoy), never the host's real Git
  installation.
- `--strict` flag: exits 1 when any category is WARN or FAIL (0 when every
  category is PASS or SKIP); the pre-existing exit map (0 clean/WARN-only,
  1 on any FAIL) is unchanged without it. `CAT-14`/`CAT-15` cap at WARN and
  can never emit FAIL; `CAT-16` is always PASS. The SKIP exclusion applies
  to the `DOCTOR ISSUES(n)` count globally — any SKIP category, including
  pre-existing SKIP-capable ones such as `CAT-08` on a non-git repo, is
  never counted as an issue; `DOCTOR ISSUES(n)` and `--strict` both count
  WARN/FAIL only.
- Field catch on this change's own first real-Windows CI run: CAT-14
  exposed a live defect in `aai-run-tests.ps1` itself — `Start-GitBashProcess`
  passed `-ArgumentList` as a raw array, which is space-joined without
  quoting on at least one engine, so a `sh -c '<script>'` payload split into
  words and only the script's first word ever executed (a bare `echo` exited
  0 with no marker; `sleep: missing operand`). The spawn now pre-quotes the
  argument vector into one string — the same fix the file's own WSL probe
  already carries — with a RED-proven engine-independent Pester pin.
- `tests/skills/aai-win-dispatch.Tests.ps1` gains six new Pester contexts
  for the probe script's pure functions and its apostrophe-path escaping
  (plus the wrapper-quoting pin above);
  `tests/skills/test-aai-doctor.sh` gains twelve new cases (SKIP branch,
  structural REUSE/arm pins, fake-CLI and empty-PATH fixtures, output-shape
  growth, exit matrix, zero-network pin, hygiene set, documentation pin).
  `.aai/system/PROFILES.yaml` classifies the new script under `core`;
  `tests/skills/suite-map.yaml`'s `aai-doctor` row widens to cover it.
- New `docs/product/aai-doctor.md`; `docs/USER_GUIDE.md` documents the
  three new categories, `--strict`, and the UNKNOWN capability reporting.
- Spec-AC-01 (the Windows self-test itself) stays `planned` until the named
  `ps1-quality / windows-5_1` job has actually run green on this scope's PR
  with all three arms PASS — recorded honestly, not claimed.

## [v2026.08.13] — ci(ps1-quality): windows-5_1 runs the full Pester suite under both engines (CHANGE-0134) [L1]

- `.github/workflows/ps1-quality.yml` `windows-5_1` job gains a per-engine
  Pester 5 install-if-missing step (Windows PowerShell 5.1's TLS 1.2 + NuGet
  provider bootstrap, since 5.1 ships Pester 3.4.0 as a system module — a
  bare `Import-Module Pester -MinimumVersion 5.0` now fails loudly below
  major 5 rather than silently binding to it) and two `Invoke-Pester` steps —
  one under `shell: powershell`, one under `shell: pwsh` — discovering the
  `tests/skills` directory (not two hardcoded files), each printing
  `AAI-PESTER-VERSION`/`AAI-PESTER-ELAPSED`, asserting a 600s hard ceiling,
  and carrying `timeout-minutes: 15`. `workflow_dispatch` fast-iteration path
  (`gh workflow run ps1-quality.yml`) documented in the workflow header and
  `docs/product/windows-test-wrapper.md`.
- New `tests/skills/lib/pester-host-skip.ps1`: a shared, discovery-time
  `Test-IsWindowsHostFor` predicate (edition-aware — `$IsWindows` is
  undefined under Windows PowerShell 5.1), dot-sourced at file scope by both
  `.Tests.ps1` files so a `-Skip:` expression can read it during discovery.
  Four genuinely Windows-fragile tests now carry a named `PosixOnly` skip
  reason; CHANGE-0133 TEST-001 (PATH-collision union) is made portable
  instead of skipped ([IO.Path]::PathSeparator fixtures, not a hardcoded
  `:`). `tests/skills/test-ps1-quality.sh`'s POSIX Pester run now fails when
  `SkippedCount` is non-zero — mutation-proofed against a forced-true
  predicate.
- `.aai/scripts/aai-reap-tests.ps1` `Test-WslUsable` replaces its bare
  `wsl.exe -e true` exit-0 existence probe (the same pre-fix defect
  CHANGE-0133 closed in `aai-run-tests.ps1` — vacuously satisfied by a
  distro-less `wsl.exe`) with the identical functional sentinel probe,
  copied file-local (`Start-WslProbeProcess` + `Wait-ProcessWithTimeout`);
  a cross-file Pester pin keeps both dispatchers' sentinel value and probe
  argv from drifting apart again. TDD RED->GREEN (`docs/ai/tdd/`).
- `tests/skills/suite-map.yaml` `aai-win-fallback` entry widened to the
  workflow file, both `.Tests.ps1` files and `tests/skills/lib/**`, so a
  workflow-only or test-only edit still selects the suite that pins it.
- `docs/TECHNOLOGY.md` no longer claims Pester runs on Linux only.
- Spec-AC-01/Spec-AC-02 stay `planned` until the named `windows-5_1` job has
  actually run green on this scope's PR — recorded honestly, not claimed.

## [v2026.08.13] — fix(scripts): aai-run-tests.ps1 canonicalizes Path/PATH before every spawn, never fakes 124 (CHANGE-0133) [L2]

- `.aai/scripts/aai-run-tests.ps1`: new `Get-CanonicalEnvironmentMap` /
  `Set-CanonicalProcessEnvironment` collapse any OrdinalIgnoreCase-duplicate
  environment key (e.g. both `Path` and `PATH`) to one canonical survivor,
  applied once per dispatch before the WSL probe and before either launch
  primitive — closing the field defect where that duplicate crashed
  `Start-Process` and the wrapper silently reported a fake timeout (124) for
  a command that never ran. `Invoke-ViaGitBash` and `Invoke-ViaWsl` now wrap
  every spawn in `try`/`catch`/`finally`: a genuine spawn failure exits the
  new **125** (never 124), writes one `AAI-SPAWN-ERROR: [<branch>] <message>`
  line naming the real exception and the failing branch, and reaps a live
  process object if one exists — a spawn that produced no object never
  reaches `Stop-ProcessTree`. 124 keeps its exact prior meaning (a process
  that RAN and was killed at the deadline).
- `.aai/scripts/aai-run-tests.sh`: header documents the 124-vs-125 contract;
  one root-caused one-line fix in the perl `setsid`-fallback launch path so a
  non-executable file reports the shell's real 126 instead of being
  collapsed into 127 alongside a missing command (found via the new
  characterization guard, `tests/skills/test-aai-run-tests.sh` TEST-024,
  mutation-proofed against a stub that always returns 124).
- `.github/workflows/ps1-quality.yml` `windows-5_1` job gains a real
  end-to-end smoke step under both Windows PowerShell 5.1 and pwsh 7 —
  the first real-Windows execution of this dispatcher.
- New product doc `docs/product/windows-test-wrapper.md`; intake gains
  `capability: windows-test-wrapper`; `docs/TECHNOLOGY.md` and
  `docs/USER_GUIDE.md` document the 124/125/78 exit-code contract.
- Field fix from the first real Windows CI run (PR #247, run 31603532721):
  `Test-WslUsable` is now a REAL functional probe — it spawns `wsl.exe -e sh
  -c 'exit <sentinel>'` via the new mockable `Start-WslProbeProcess` and
  requires that exact sentinel exit code back, closing the hole where
  windows-latest's wsl.exe with zero installed distributions prints "Windows
  Subsystem for Linux has no installed distributions." and exits 0 —
  indistinguishable from real success under the prior bare
  `ExitCode -eq 0` check, which wrongly routed into WSL. Any non-sentinel
  result (no distro, timeout, error) now correctly falls through to Git Bash.
  `.github/workflows/ps1-quality.yml`'s hang fixture (`aai-smoke-hang.sh`)
  changes from `sleep 10` to `sleep 300` so the timeout arm hangs
  unconditionally with a duration that cannot plausibly elapse before the
  arm's `AAI_TEST_TIMEOUT=2` + outer watchdog grace fires.

## [v2026.08.13] — feat(validation): lane-scaled depth + capability-detected validator isolation (CHANGE-0132) [L2]

- `.aai/VALIDATION.prompt.md` CEREMONY LANE block: on the lightweight lane
  (ceremony_level 0/1) the validator now runs the declared test scope plus
  adversarial probes on the seams it touches and does NOT run a blanket
  full-suite re-execution — close-before-CI ordering is named as why the
  full-suite proof still lands on the same commit. L2/L3 depth and the
  fail-closed default are byte-unchanged.
- `.aai/SUBAGENT_PROTOCOL.md` gains a "Capability detection (runtime, never
  a harness table)" contract (`multi_agent_backend`, `spawn_agent_available`,
  `spawn_model_catalog`, `fork_turns_supported`, resolved at runtime,
  re-resolved on a refused spawn, fail-closed on unknown) and rewrites
  "Spawning a validator" as four ordered isolation tiers — native
  `spawn_agent` with a different model and `fork_turns="none"` → retry
  against an available `spawn_model_catalog` model → separate
  role-per-invocation process (`codex exec -m`, hard isolation) →
  in-parent-session execution as last resort with a recorded residual risk
  — replacing the vague "other in-session hosts" bullet, plus a
  verify-the-granted-model clause.
- `.aai/scripts/lib/usage-note.mjs` gains a `requested_model=`/
  `actual_model=` marker grammar (same boundary discipline as
  `USAGE_NOTE_RE`, bracketed context-window suffix tolerant so
  `claude-opus-4-8[1m]` parses) so a silently-dropped model override is
  visible in `METRICS.jsonl` instead of being read as independence that
  never happened; `append-run --model` keeps recording the granted model.
- New product doc `docs/product/validation-cost-calibration.md` and new
  suite `tests/skills/test-aai-validator-isolation.sh`.

## [v2026.08.12] — feat(close): evidence-path gate — cited evidence must resolve from the main tree (CHANGE-0131) [L1]

- New `.aai/scripts/lib/evidence-paths.mjs` (Node stdlib only): a measured
  six-rule extraction grammar (`extractEvidencePaths`) over an AC Status
  Evidence cell — strip surrounding markdown punctuation, require a `/`,
  reject an ellipsis (`...`/`…`), require a clean `[A-Za-z0-9._/-]` charset,
  reject an absolute path, reject a `..` segment, and require the first
  segment to name an existing directory at the repo root. Measured against
  the live `docs/specs/` + `docs/issues/` corpus before it was written: 752
  tokens extracted, zero false positives over 718 cells. `evidenceCitations`
  reads AC rows only through the shared `parseAcTable`/`parseLeanAcTable`
  readers (`lib/docs-model.mjs`) — no fourth table parser.
  `unresolvedCitations` filters to tokens that do not `fs.existsSync` from
  the repo root (existence, not git-tracking — `docs/ai/tdd/**` is
  gitignored by design and is the single most common evidence location).
- `.aai/scripts/lib/guard-config.mjs`: `evidence_path_gate` joins the
  closed `GUARD_DIALS` set, the defaults object, and the line-parser
  alternation (all three, together — a dial added to only one silently
  reads as its default forever).
- `.aai/scripts/close-work-item.mjs`: `evaluateEvidencePathGate(docs)` runs
  immediately after the usage-capture gate and BEFORE `readEvents`/the
  idempotency short-circuit's INDEX regeneration — a refusal never leaves
  `docs/INDEX.md` written. Report-only (shipped default) WARNs on stderr
  naming the doc, the Spec-AC row and the unresolvable path; `enforce`
  REFUSES pre-write with exit code 5 (documented in the EXIT CONTRACT
  header, after the existing 0-4). `--dry-run` reports the verdict under
  `evidencePathGate` in its JSON and never exits 5 or writes.
- `docs/ai/docs-audit.yaml` ships the documented `evidence_path_gate:
  report-only` key (fail-open default; the flip to enforce is a later,
  separately-evidenced KPI decision, same as `usage_capture_gate`).
- `.aai/system/PROFILES.yaml`: the new lib joins the core
  `.aai/scripts/lib/*` classification (layer-profiles UNCLASSIFIED check
  enforces this).
- `tests/skills/test-aai-close-work-item.sh` gains TEST-036 through
  TEST-043 (extraction grammar, shared-parser grep contract, guard-config
  dial, report-only warn, enforce pre-write refusal, existence-not-tracking,
  the prose-never-refuses negative control, and `--dry-run` no-op) plus a
  `set_evidence_path_gate_dial` fixture helper; the pre-existing TEST-001
  through TEST-035 continue registered and green.
- Fixes the CHANGE-0127 incident this scope exists to close: a spec's AC
  Status Evidence citing a `docs/ai/tdd/...` transcript that resolved only
  inside a deleted worktree, caught previously only by a validator's manual
  sweep.

## [v2026.08.12] — feat(factory-report): per-role token consumption + weekly trend (CHANGE-0130) [L1]

- `.aai/scripts/generate-factory-report.mjs` gains one additive block,
  `cost.role_consumption`, built inside the EXISTING ride/agent_run loop (one
  extra accumulation pass, no second read/parse — reuses `normalizeRole`,
  `extractUsageTotal`, `hasUsageSentinel` and `CANONICAL_ROLES` from
  `lib/usage-note.mjs`, and the existing `median()` helper): per role, the
  six canonical roles (plus `Other` only when populated) each carry three
  partitioning run buckets — `runs_marked`, `runs_sentinel`,
  `runs_unmarked` — and `tokens_total` / `median_tokens_per_run` /
  `share_pct`, computed ONLY from marker-carrying runs and `null` (never `0`)
  when a role has no marked run. A run whose note carries both the
  `usage_total_tokens=<N>` marker and the `usage_capture=none` sentinel
  counts as marked.
- `cost.role_consumption.by_week` BORROWS the existing `m.trend[].week`
  array verbatim (never recomputed), so the new per-role weekly-median
  series shares its x-axis exactly with the report's other four charts.
- New `<section id="role-consumption">` in `factory-report.html` — the ONLY
  element in the page carrying an `id` — with a per-role table, a weekly
  median table, and one sparkline SVG per role with at least one marked
  run; `n/a` renders for every null cell; no dollar-amount figure anywhere.
- `tests/skills/test-aai-factory-report.sh` gains TEST-022 through TEST-027:
  bucket partitioning + marker-beats-sentinel + never-marked all-null
  (TEST-022), cross-KPI identities re-summed against `capture_coverage`,
  `cost.tokens_total` and `cost.by_role` on a fixture AND on the real
  `docs/ai` ledgers (TEST-023), weekly-trend borrowing incl. even-count
  median rounding (TEST-024), HTML-versus-JSON rendering (TEST-025), a
  byte-stability backcompat pin against two new goldens
  (`tests/fixtures/factory-report/backcompat-sparse-{data.json,html}`,
  captured from the PRE-change generator and never regenerated) proven by a
  RED mutation pair (TEST-026), and the product-doc pins (TEST-027). All six
  observed RED pre-change (`cost.role_consumption` undefined); full suite:
  28 tests (IDs to 027), all green. Sibling suites over the shared
  `lib/usage-note.mjs` grammar and the close hook — `test-aai-metrics.sh`,
  `test-aai-overview.sh`, `test-aai-close-work-item.sh`,
  `test-aai-layer-profiles.sh` — all green, unchanged.
- `docs/product/factory-performance-report.md`: new "Role consumption"
  section documenting the three buckets, the marker-only rule, the
  never-imputed `n/a` rule, and the sparse-era caveat (usage-marker coverage
  is complete only since 2026-08-02); `delivered_by` gains `CHANGE-0130`.

## [v2026.08.11] — feat(routine): scryer template v2 — MCP-aware merge sweep + shallow-clone-honest health (CHANGE-0129) [L2]

- `.aai/routines/SCRYER.routine.md`: `## Step 0 — Prerequisite probes` gains
  the read-ladder statement — `gh` when its probe passed, otherwise the
  GitHub MCP read tools `list_pull_requests`, `get_pull_request`,
  `get_pull_request_status`, `get_pull_request_comments` — plus the rule
  that an unavailable named tool degrades that digest section, never an
  invented substitute. A failed `gh` probe alone no longer degrades the PR
  sections; only losing both rungs does.
- New `## Step 1 — Repository health`, outside the merge-gate markers: a
  shallow-clone probe (`git rev-parse --is-shallow-repository`), a
  best-effort `git fetch --unshallow` repair, a re-probe that branches on
  the RE-PROBED state (never the fetch's exit code), and — when history is
  still unavailable — the digest names the shallow-clone artifact in
  **Degradováno** and SKIPs the history-based classes (`false-done`,
  `false-open`, `stale`) instead of reporting them as findings. Never a
  crash, per the existing resilience contract.
- Inside `<!-- MERGE-GATES:START -->`/`<!-- MERGE-GATES:END -->`: the merge
  ladder — `gh pr merge` when its probe passed, otherwise the GitHub MCP
  `merge_pull_request` tool. The three merge gates are unchanged; the
  report-only render (no `routine_authorization` record) still carries
  none of `## Merge gates` / `gh pr merge` / `merge_pull_request` — proven
  on the RENDERED output, not just template text, since only
  `applyMergeGate`'s marker-stripping enforces that isolation.
- `## Digest shape (Czech)` gains **Cesta nástrojů**, naming which tool
  path served the run.
- `tests/fixtures/routines/scryer-claude-merge.golden.txt` regenerated
  byte-for-byte from the edited template via the TEST-003 emitter
  invocation (never hand-patched).
- `tests/skills/test-aai-routine.sh` gains TEST-035 (ladder literals pinned
  on the correct side of the MERGE-GATES markers, digest names the tool
  path), TEST-036 (report-only vs authorized merge-instruction isolation,
  asserted on both rendered branches of `applyMergeGate`), and TEST-037
  (shallow-honesty health pins present in both rendered variants) — all
  three observed RED against the pre-change template before the edit,
  stored under `docs/ai/tdd/`. Full suite: 34 tests (IDs to 037), all green.
- No `routine-emit.mjs` change (D3) and no new placeholder (D2): the ladder
  is unconditional prose the agent evaluates at run time, not a
  render-time branch.

## [v2026.08.08] — feat(routine): standing routines become a vendored, on-demand, agent-neutral template (CHANGE-0128) [L2]

- New `.aai/routines/SCRYER.routine.md` — the morning-scryer standing routine
  reconstructed as a git-diffable, agent-neutral contract with a closed
  four-placeholder set (`{{REPO}}`, `{{SCHEDULE}}`, `{{MERGE_ALLOWED}}`,
  `{{MODEL}}`), replacing the previous Anthropic-cloud-only trigger
  (`trig_01XpMxioptoJ7j32YKzzaKnR`) that had no repository evidence beyond a
  merge authorization line.
- New `node .aai/scripts/routine-emit.mjs` — zero-network, Node-stdlib,
  emit-only instantiator: `--harness claude|codex|gemini|generic` and
  `--os macos|linux|windows` print the matching installation payload
  (a `JSON.parse`-able Claude trigger definition, or a crontab line + bash
  runner + PowerShell `Register-ScheduledTask` twin for local schedulers);
  every emission ends with a `TEST AT CREATION` block naming an immediate
  fire command and three things to verify.
- Merge-rights guard (Spec-AC-04): `--merge` emits the merge-enabled variant
  ONLY when `docs/ai/decisions.jsonl` carries a machine-checked
  `routine_authorization` record (`type`, `ref`, `by: "human"`, `grants`
  including `"merge"`); otherwise it degrades to report-only and prints a
  loud `MERGE DISABLED` line on stderr. Fails closed on an absent, unreadable,
  or malformed ledger — never silently skips the check.
- `docs/ai/decisions.jsonl` gains one appended canonical `routine_authorization`
  record for `aai-morning-scryer`, transcribing the prior 2026-08-06 free-text
  authorization with `derived_from` provenance; the pre-existing line is
  byte-unchanged (append-only).
- New `/aai-routine` skill (`.aai/SKILL_ROUTINE.prompt.md` + wrappers in all
  four skill trees) — invocation-only, pinned never to run from bootstrap,
  sync, or any automatic path.
- Governance: `.aai/system/PROFILES.yaml`, `tests/skills/suite-map.yaml`,
  the prompt-diet ledger, and `SKILLS.md` all gained their required entries;
  new suite `tests/skills/test-aai-routine.sh` (TEST-001..022 plus
  input-hardening TEST-026..034, 31 tests, all green).
- Input-hardening batch: every free-text flag now rejects control
  characters (incl. Unicode U+2028/U+2029) at the parsing boundary, a
  markerless template or an unresolved `{{...}}` placeholder after render
  (new exit code `3`) fails closed instead of leaking, and Windows
  `-TaskName`/`-Description` are PowerShell single-quoted literals immune
  to `$(...)` subexpression injection.
- PR #237 bot-sweep remediation (Codex + Copilot, TEST-031..034): the merge
  guard now fails closed over the WHOLE ledger on any malformed non-comment
  line (a valid record no longer survives a corrupt line elsewhere);
  windows emissions install an honestly-recurring `Register-ScheduledTask`
  trigger mapped from the cron shape (daily/weekly/every-N-hours), refusing
  loudly (exit 2) instead of the previous always-`-Once` trigger; the
  codex runner now invokes the real CLI grammar (`codex exec`, prompt fed
  via stdin) instead of the non-existent `--prompt-file` flag; template
  substitution is single-pass so a value can never be re-interpreted as
  another placeholder token; and `isMain` compares realpaths so invoking
  the script through a symlinked path (e.g. macOS's own `/var` ->
  `/private/var` TMPDIR) no longer silently no-ops.

## [v2026.08.08] — feat(live-status): optional zero-token live-status dashboard — per-harness parser registry, statusline/hook tap, watch mode (CHANGE-0127) [L2]

- New, strictly OPTIONAL `node .aai/scripts/generate-live-status.mjs` answers
  what the existing three generators (dashboard, factory-report, overview)
  cannot: what is running NOW, what it has cost TODAY, and official
  plan-quota headroom — zero LLM tokens, zero network, node stdlib only,
  never coupled to ride ceremony (grepped: zero references in
  close-work-item.mjs, autonomous-loop.sh, session-start.sh, .github/workflows).
- A per-harness parser registry (`.aai/scripts/live-parsers/{registry,
  claude-code,codex,gemini-cli}.mjs`) normalizes Claude Code, Codex and
  Gemini CLI session transcripts into one model. The honesty-critical core
  is TDD'd: Claude Code dedups on `message.id`+`requestId`
  (`event_sum_dedup`) so a duplicated on-disk line counts once; Codex takes
  the LAST `token_count` event's cumulative total per session
  (`session_cumulative_last`) so summing never multiplies real spend;
  Gemini CLI carries no usage field and renders the literal `N/A`, never a
  fabricated zero. A malformed registry entry is refused with a named error
  instead of silently producing partial totals.
- An incremental cache (`.aai/cache/live-status-index.json`, keyed on
  path+mtime+size) means a re-run over an unchanged corpus re-reads zero
  session files; verified live against the owner's real ~755-file corpus
  (cold ~1.3s, warm ~0.1s with 754/755 files skipped).
- Official quotas render from an opt-in statusline-tap spool
  (`five_hour`/`seven_day` used% + `resets_at`) or a harness's own
  in-session server-authoritative rate limits (Codex), else a named `SKIP`
  with an install hint — never an estimated limit. Liveness renders
  `finished`/`waiting-on-approval` from an opt-in hooks spool
  (Stop/Notification), else an mtime-window heuristic labelled with the
  literal word `heuristic`. Both spools are written by
  `.aai/scripts/live-spool.sh` (+ `.ps1` twin), which projects a WHITELIST
  of fields only and always exits 0.
- One-shot and `--watch` invocation modes (matching meta-refresh interval,
  clean exit 0 on SIGINT, no leftover child process); convenience launcher
  `aai-live.sh` / `aai-live.ps1` generates and opens the page via the
  platform opener, refusing with a named error instead of hanging when none
  is found. The opt-in hook overlay
  (`.aai/templates/hooks/live-status-hooks.json`) and the product doc
  (`docs/product/live-status-dashboard.md`) document install and uninstall
  for both spools.
- Outputs (`docs/ai/live-status.html`, `live-status-data.json`) and the
  spool directory (`docs/ai/live/`) are pure runtime sidecars — unlike
  dashboard/factory-report/overview they are never regenerated-and-committed
  at close, so `.gitignore` and `RUNTIME_IGNORE.list` gitignore them and
  `DOCS_AI_CANON.list` classifies them (never leaking into git status or the
  docs-audit non-canonical class). New `.aai` files classified in
  `PROFILES.yaml` (extended); new suite `aai-live-status` gets its
  `suite-map.yaml` row.
- Two re-review findings closed: `aai-live.sh`'s bare `--watch` (no other
  flags) died with an unbound-variable error on bash < 4.4 (bash 3.2.57,
  stock macOS) because an empty `WARMUP_ARGS` array expansion is fatal under
  `set -u` on those versions — fixed with the
  `${WARMUP_ARGS[@]+"${WARMUP_ARGS[@]}"}` idiom, which is correct for both
  the empty and non-empty case (unlike `"${ARR[@]:-}"`, which still passes
  one stray empty-string argument through). The spend-rows table cell was
  the last unescaped foreign-data interpolation in `renderHtml()` (`na()`
  instead of `naEsc()`), and `claude-code.mjs`/`codex.mjs`'s `usageTotal()`
  summed harness token fields with no `Number()` coercion, so a non-numeric
  field turned `+` into string concatenation and a hostile value could reach
  the page as a live `<script>` tag — both layers fixed together.
- PR bot-sweep follow-ups: the one-shot (non-`--watch`) launcher branch of
  `aai-live.sh`/`aai-live.ps1` now resolves the opener target from the
  invocation's own `--output`, mirroring the `--watch` branch's existing
  `resolve_output_path`/`Resolve-OutputPath` logic, instead of always
  opening the hardcoded default `docs/ai/live-status.html`. The dead,
  non-escaping `na()` helper is removed (`naEsc()` is the only escaping path
  now, closing the maintainability footgun of a look-alike non-escaping
  twin). When an available harness's records ALL fail usage coercion,
  `usage_today`/`usage_7d` now report `null` (never a fabricated `0`) with a
  named `notes[]` entry; when only a subset is unknown, the real numeric sum
  from the known records is kept and the exclusion is still named. Stale
  `SPEC-DRAFT-spec-live-status-dashboard` references (pre-dating the
  allocator's rename to `SPEC-0114-spec-live-status-dashboard`) fixed in
  `.gitignore` and the hooks overlay's install comment.

## [v2026.08.07] — feat(planning): CHANGE-0113's D2 gate closes with five behavioral probes, and the altitude PLANNING prompt is adopted (CHANGE-0125-adopt-v2-planning) [L2]

- The altitude experiment's pre-registered decision rule had three of four
  conditions satisfied on 2026-08-05 (D1 quality non-regression: V2 beat the
  shipped prompt 6-2-1 on paired sign test, median Q 13 vs 11; D3 noise; D4
  cost, -32% bytes) and one **unmet by construction**: D2 asked whether
  compliance survives deletion, and the five prose rules the rewrite deletes had
  **no detector at all**. This ride builds the five detectors first, then adopts
  the prompt.
- **spec-lint** gains `ac-without-test` — the reverse of the existing
  TEST-to-AC check: a Spec-AC that no Test Plan row claims. Both AC-table shapes
  (canonical gate and L0/L1 lean) feed it. Scoped to in-flight specs
  (draft/proposed/accepted/implementing) because a `done` spec's Test Plan is
  history: twelve corpus specs are in that shape and flagging them would produce
  noise, not action. This is the exact hole the replay's worst task fell into —
  well-formed acceptance criteria whose test commands did not run.
- **spec-freeze** gains PRECONDITIONS. It checked frontmatter parse and status
  transition only; a spec with untested ACs or an undecided strategy froze
  happily while the prompt said it must not. It now refuses (exit 3, named
  reason, nothing written, `--dry-run` and `--json` included) when the
  would-be-frozen document carries `ac-without-test` or
  `frozen-without-strategy`. Both are read off spec-lint's own rules applied to
  the transform's RESULT, so the freeze and the lint cannot disagree about what
  a violation is — there is no second parser. AC MEASURABILITY is deliberately
  not claimed: no parser can decide it, and the header and `--help` say so
  instead of implying a complete gate.
- **check-role-output** gains `E-PLANNING-VERDICT` plus two opt-in Planning
  gates. The disposition's "do not claim PASS" is unimplementable as written —
  `status: PASS` is the CONTRACT's role-run outcome and every real Planning
  block uses it — so the checkable rule is the one the prose was written
  against: Planning may not record a VALIDATION verdict field. Separately,
  `--base-ref` catches a Planning run writing outside docs/specs/**,
  docs/ai/** and docs/INDEX.md (untracked files included) and
  `--worktree-baseline` / `--worktree-guard` catch a worktree created during
  one. Merge-protocol step 1 does not pass those two flags (it holds neither a
  base ref nor a pre-dispatch worktree capture), so the new
  `tests/skills/test-aai-planning-probes.sh` suite is what proves they bite —
  scripted fake-Planning runs that commit each violation on purpose. That
  wiring gap is written into `.aai/SUBAGENT_PROTOCOL.md` rather than assumed
  away.
- **`.aai/PLANNING.prompt.md` becomes the V2 altitude text**: four principles,
  one worked example and a "what already decides what" authority table, in place
  of twelve numbered steps restating what the scripts and templates already
  enforce. Steps 10-12 survive as the mechanical tail — six suites pin
  `^11) Emit the work-item brief`, `^12) Update docs/ai/STATE.yaml` and the
  freeze/brief/STATE line ORDER, and turning an adoption into a pin migration
  would destroy the very "nothing broke" oracle the experiment rests on. Every
  PLANNING pin suite is green with **zero assertion edits**. Measured 11526 ->
  10227 B; the 1299 B (not 3685 B) shrink and its reason are recorded in the
  diet ledger, TEST-012 pin -9957 -> -11256, headroom back at 1150/2048.
- Four lean/minimal test fixtures gained a Test Plan row or a strategy line.
  That is the probe working, not collateral: each had frozen a spec whose ACs
  had no tests. Not gated, and on the watchlist: the replay's recorded overreach
  regression (median 2 vs 1), and the fact that a Test Plan row naming an AC
  still does not prove its command runs.

## [v2026.08.07] — fix(tests): the state-suite "byte-identical write" flake was a second-boundary race, not CI load (CHANGE-0124-state-flake-rootcause) [L1]

- `test_063_rguard_marker_absent_bytewise` compared the files written by two
  separate `state.mjs` invocations with a raw `cmp` — including the
  `updated_at_utc` field every mutator self-stamps from the wall clock at
  one-second resolution. When the pair straddled a second boundary the arm
  failed on exactly one byte (the seconds digit; captured:
  `...T09:18:47Z` vs `...T09:18:48Z`, `cmp -l` offset 2671). Measured at
  1/30 locally with NO load, so the "CI-load-only, just re-run it" filing
  was wrong — load only widens the window between the two `node` starts.
  The arm now normalizes exactly that one field and compares every other
  byte verbatim, and separately asserts both writes carry exactly one
  well-formed ISO-8601 stamp bumped off the frozen fixture value — so the
  normalization cannot mask a suppressed bump. `state.mjs` and
  `state-engine.mjs` are untouched: two writes at two instants are supposed
  to stamp two times. 30x under saturating CPU load and 30x without: green
  (pre-fix 2/30 and 1/30 failures). The reaper arms in
  `test-aai-run-tests.sh` are a different mechanism (process liveness across
  an etime-derived epoch guard, no byte comparison anywhere in that suite)
  and are left alone.

## [v2026.08.07] — fix(quality): tests that lie get caught — registration guard, corpus-sweep rule, honest names (CHANGE-0123) [L1]

- From the CHANGE-0120 retrospective: three shapes of misleading-but-green
  tests now have deterministic teeth — hygiene test_093 catches
  defined-but-never-invoked test functions (check-test-registration.mjs,
  RED-proven; the exact #229 class), VALIDATION gains the corpus-sweep rule
  (parsers must sweep all real instances, not fixtures), and review treats
  universal-negative test names as BLOCKING unless proven. LEARNED.md
  records the correlated-blind-spots lesson.

## [v2026.08.05] — feat(orchestration): mechanical ticks stop respawning agents — confirm-by-script, scope edits without a re-plan, atomic freeze (CHANGE-0120) [L2]

- Live cost forensics on a one-line downstream fix found ~4 of 11 agent runs
  were process self-repair that needed no model judgment. Three deterministic
  fixes remove that class:
- CONFIRM-BY-SCRIPT (`orchestration-dispatch.mjs` rule 9x): when a re-plan
  bounces a scope back to the implementation phases but changes NOTHING in the
  frozen spec's AC/test contract, the tick confirms the phase and dispatches
  NO agent. The comparison is content-addressed over the FROZEN SPEC itself —
  parsed AC ids + statuses and Test Plan ids + AC mapping — so re-wording and
  whitespace are invisible while any real contract move still dispatches
  normally. Fail-closed throughout: a non-green AC table, a hash delta, or no
  proof of prior green all fall through to the unchanged 9a/9b/9c dispatch.
  The comparison snapshot is stored in the append-only `docs/ai/EVENTS.jsonl`
  ledger as a new `phase_confirmed` event (written only under the new opt-in
  `--confirm` flag, idempotently) — no new STATE field, and `state.mjs` is not
  touched.
- SCOPE EDITS ARE NOT A PLANNING DISPATCH (`.aai/scripts/spec-scope-edit.mjs`,
  new): includes/excludes ONE path in a frozen spec's review-scope list and
  REFUSES (exit 3) any path in the ride's own diff — committed, staged,
  unstaged or untracked — because moving a path the ride actually changed is a
  content decision, not bookkeeping. Edits only the review-scope bullet,
  appends a `spec_scope_edited` audit line, and is idempotent down to the
  ledger. A failed diff probe refuses rather than falling open.
- ATOMIC FREEZE (`.aai/scripts/spec-freeze.mjs`, new): writes `SPEC-FROZEN:
  true` AND frontmatter `status: implementing` in one write+rename, or writes
  nothing — the half-frozen paperwork state that bounced a live ride back to
  Planning now has no producer. spec-lint gains the matching `half-frozen`
  rule for half-states arriving by hand; PLANNING step 10 routes freeze
  through the tool.
- Also fixes a false-green in the CHANGE-0122 suite: `test-aai-spec-lint.sh`
  called `$SPEC_LINT`, an undefined name, so under `set -u` the lint never ran
  and the template-self-flag assertion was vacuously true.
- CORPUS-SHAPE HARDENING (independent validation, pre-merge): both editors were
  written against the SPEC_TEMPLATE shape and met a corpus that does not match
  it. `spec-freeze` corrupted every spec with no `# ` H1 — the marker was
  spliced INSIDE the frontmatter at a stale offset and truncated adjacent
  content, reporting success. It now re-derives the insertion point from the
  rewritten document and, before writing anything, re-parses its own OUTPUT and
  refuses (exit 1, nothing written) unless the result is provably frozen.
  `spec-scope-edit` read only the flat comma list, so the 30 nested and 24
  backticked corpus specs parsed as EMPTY — `--exclude` reported "already out
  of scope" without editing or auditing, `--include` wrote onto the label line.
  Nested child lists, backticked entries, `(annotation)` suffixes and wrapped
  child lines are now first-class, original spelling is preserved on rewrite,
  and a scope bullet that yields no parsable path REFUSES (exit 4) instead of
  reporting a no-op success. Path spellings (`./x`, `a/../x`, `.//x`, absolute,
  symlinked repo prefixes) now normalize to one key, closing a hole where a
  laundered spelling walked a ride-touched path past the exit-3 refusal.
- FAIL-CLOSED CONFIRM: when `--confirm` is requested and the `phase_confirmed`
  event cannot be recorded, the tick falls back to a real dispatch with a
  stderr note instead of reporting a clean no-action — an unrecorded
  confirmation is invisible to the next tick and would repeat forever.

## [v2026.08.05] — feat(spec-lint): evidence requirements scale with the recorded strategy — direct rides stop paying TDD ceremony (CHANGE-0122) [L1]

- A one-line downstream fix taken under the `direct` strategy still shipped a
  spec demanding a STORED pre-fix RED artifact; review refused without it and
  the ride paid two extra agent runs for evidence its own strategy never
  promised. spec-lint now emits `strategy-evidence-mismatch` when a
  direct/untested spec's evidence-bearing sections (AC Status, AC Mapping,
  Test Plan, Verification, Evidence contract) demand a stored RED artifact or
  TDD-cycle evidence. tdd/hybrid are byte-unchanged, per-strategy guidance
  rows and explicit waivers never fire, and an unknown or `undecided`
  strategy fails OPEN. The strategy is read from the document itself (the
  `- Strategy:` line SPEC_TEMPLATE writes) or supplied by a caller that knows
  STATE's value via the new enum-guarded `--strategy <v>` flag.
- SPEC_TEMPLATE gains an `### Evidence by strategy` table (tdd/hybrid: RED
  artifact + full matrix; loop: green runs, storage optional; direct:
  targeted regression green + scoped diff, no stored RED, no matrix beyond
  declared versions; untested: rationale + scoped diff) and lists
  direct/untested among the allowed strategy values; PLANNING step 7 points
  at it in three lines.

## [v2026.08.05] — fix(install): the fast lane stops being structurally dead downstream — the guard config is seeded (CHANGE-0121) [L1]

- Live cost forensics found the lightweight lane's exact target ride (1-line
  fix, direct strategy) computing `LANE heavy` downstream for one reason:
  `docs/ai/docs-audit.yaml` does not exist in target projects, so lane-gate
  fails closed on `protected_config_missing`. No downstream project could
  ever ride fast until someone hand-wrote the config.
- aai-sync (.sh + .ps1) now seeds a minimal `docs/ai/docs-audit.yaml` from a
  new vendored `.aai/templates/docs-audit.template.yaml` when — and only
  when — the file is missing, alongside the existing update-config and
  TECHNOLOGY seeds. An existing file is never overwritten (byte-identical
  across a re-sync) and the seed prints one operator-facing note.
- The seeded `protected_paths_l3` is the canonical vendored set, not a hand
  copy: test-aai-sync-seed TEST-006 pins the template's list to the AAI
  repo's own docs-audit.yaml, so editing one without the other turns the
  suite RED. Dials ship report-only (adoption never starts blocking commits
  or closes) and `docs_ai_canon_extra: []`. Fail-closed semantics are
  untouched — the config simply exists now.

## [v2026.08.04] — feat(docs-audit): docs/ai gets a canon registry — invented dirs are detected, not found by hand (CHANGE-0119) [L1]

- Downstream agents invented two ad-hoc dirs under docs/ai/ in two days
  (validation/, since canonicalized; hitl/, which is not canonical — HITL
  decisions belong in docs/decisions/). Both leaked as untracked noise and
  were found only by the operator, by hand. A vendored inventory
  .aai/system/DOCS_AI_CANON.list now names the allowed direct children of
  docs/ai/, projects extend it via docs_ai_canon_extra: in docs-audit.yaml,
  and docs-audit enumerates the real directory against both — naming every
  stray with a shape-derived remediation hint (hitl -> docs/decisions;
  run-output dir -> tdd/validation/reports). Report-only WARN: the summary
  line and detail section appear only when N > 0 (clean repos stay
  byte-identical), the verdict and exit codes are untouched, and --quick
  detects it too (pure fs).

## [v2026.08.04] — fix(install): docs/ai/validation joins the runtime-ignore class (CHANGE-0118) [L1]

- Downstream Validation runs leaked logs as untracked noise via a
  self-invented docs/ai/validation/ (no canonical ignored home existed).
  The dir is now canonicalized-and-ignored like tdd/**, across AAI
  .gitignore, the bootstrap seed and the ps1 migrate parity. Verdicts stay
  committed (EVENTS/AC tables); curated reviews stay committed (H4); raw
  run output never does.

## [v2026.08.03.2] — fix(release): downstream pins stop saying UNKNOWN — releases stamp AAI_VERSION.md (CHANGE-0117) [L1]

- aai-sync reads docs/ai/AAI_VERSION.md from the source, but the file never
  existed and no cut wrote it — every downstream AAI_PIN said Template
  version: UNKNOWN (operator-found). Both release engines now stamp it in
  the release commit; the file is seeded at v2026.08.03; sync falls back to
  the newest release tag for older checkouts.

## [v2026.08.03.2] — fix(release): the roll consumes the pre-existing scaffold — duplicate-heading class fixed at its root (CHANGE-0116) [L1]

- 4th occurrence traced to the engine itself: every cut copied the old bare
  scaffold into the versioned region while inserting a fresh one. The roll
  now consumes pre-existing scaffolds (TEST-023, RED-proven: pre-fix engine
  leaves 2); the fixture gap (no scaffold+entries kind) is closed; the live
  duplicate from the v2026.08.03 cut is cleaned in the same diff.

## [v2026.08.03] — fix(install): bootstrap seeds runtime-sidecar gitignore block into target projects (CHANGE-0115) [L1]

- Operator-found pre-deployment gap: target projects got no ignore entries
  for AAI runtime sidecars — a git add -A could commit docs/ai/STATE.yaml
  and break the per-dev single-writer model. ensure_gitignore now seeds the
  full runtime block (idempotent, marker-commented, user entries respected);
  dashboards/reports stay tracked by design.

## [v2026.08.03] — chore(diet): the role prompts stop shipping a git tutorial and 26 rows of self-argument (CHANGE-0114) [L1]

- Executed the zero-pin "safe immediate wins" of the Phase 0 unhobbling audit
  (docs/analysis/unhobbling-audit.md, CHANGE-0113): -12,873 B measured across
  SKILL_WORKTREE (-6019), VALIDATION (-2098), SKILL_TDD (-1860), PLANNING
  (-1699) and SKILL_LOOP (-1197). Deleted content was derivable from a script
  or `git --help`, a verbatim second copy of a rule that lives elsewhere, or a
  checklist restating the numbered steps above it — including the drifted
  inline STATE.yaml heredoc (now seeded from STATE_TEMPLATE.yaml) and the
  VALIDATION/PLANNING rationalization tables, 19 rows of pre-emptive rebuttals
  a current-gen model does not need. Every `needs-gate-first` rule and every
  pinned sentence survives verbatim; the ledger retires the freed credit
  (TEST-012 pin 1305 -> -11568), headroom unchanged at 1530/2048.

## [v2026.08.03] — feat(pr): fast lane opens to spec-less rides — intake frontmatter as the ceremony source (CHANGE-0112) [L1]

- Measured 2026-08-02: 8 rides, 0 fast — the lane's exact target class
  (small test+docs rides on an intake with no spec) could never qualify,
  because ceremony_level was read only from spec frontmatter. lane-gate
  --intake now reads the intake doc as a fail-closed fallback (source
  labeled; a present spec always wins — no downgrade shopping). SKILL_PR
  documents the flag; +189 B ledger-credited.

## [v2026.08.03] — chore(quality): CHANGELOG scaffold invariants get a PR-time guard (CHANGE-0111) [L1]

- 3rd recurrence of the duplicate-bare-scaffold class this week (bot-caught on
  #211, rolled into the released section, cleaned by #214): aai-release
  TEST-022 now asserts on the live file — exactly one bare scaffold, above all
  versioned sections — at PR time, not just at release-cut time.

## [v2026.08.02] — chore(diet): buy back prompt-budget headroom so the corpus stops running a zero-headroom treadmill (CHANGE-0110) [L1]

- The prompt-diet floor (`tests/skills/test-aai-prompt-diet.sh` TEST-010) had
  been pinned at `headroom 0/2048` since CHANGE-0090. At zero headroom every
  prompt byte any ride adds breaches the floor on the spot and forces a ledger
  true-up in the same commit — six of them in the week of 2026-07-27 (196, 238,
  551, 262, 349 and 73 B entries), none of which were about whether the growth
  was justified.
- Trimmed 1530 B of genuinely dead weight out of the three largest corpus
  prompts, moving headroom 0 -> 1530: `.aai/SKILL_LOOP.prompt.md` -1297 (six
  full-width U+2500 box-drawing rules in the CHECKPOINT GATE templates replaced
  by the `---` separator the same file already uses for its HITL block — `─` is
  3 bytes each; plus the `LOOP PARAMETERS` `stop_conditions:` list, a verbatim
  second copy of step 2 a-f, collapsed to a pointer at that single definition),
  `.aai/VALIDATION.prompt.md` -209 (the AC STATUS GATE paragraph and the
  `Detection:` bullets stated the same `Review-By` opt-in rule twice — merged),
  `.aai/SKILL_PR.prompt.md` -24 (step 5 re-invoked `pr-platform.mjs` a second
  time after the PLATFORM GATE had already run it).
- Zero semantic rule loss and no credit change: `JUSTIFIED_GROWTH_BYTES` stays
  1116 (TEST-012 pin untouched) because the ledger only lowers credit when a
  shrink would push headroom ABOVE the 2048 cap. 23 grep-pin suites covering the
  three files — every suite `grep -l` finds for them — plus layer-profiles and
  a strict docs audit are green.

## [v2026.08.02] — feat(r-guard): runtime single-writer guard + flush-time forensic backstop (SPEC-0113) [L3]

- Closes the highest-blast-radius gap between "the prompt says so" and "the
  machine ensures so": the single-writer rule (a subagent MUST NOT write
  `docs/ai/STATE.yaml`; the orchestrator is the sole writer — Constitution
  Art. 6) was prose pinned only by grep. Stage 1 adds ONE additive guard clause
  to the protected `.aai/scripts/state.mjs` (L3): when `AAI_ROLE=subagent` is
  set, every STATE-mutating subcommand (the nine mutators plus `reset-block`)
  refuses with a NEW dedicated exit code 3 and writes NOTHING — the file is
  never opened. `log-tick` (LOOP_TICKS) and the separate `append-event.mjs`
  (EVENTS.jsonl) stay allowed. Purely additive: byte-for-byte identical when the
  marker is absent (the full existing state suite passes unchanged).
- Orchestrator wiring: `.aai/SUBAGENT_PROTOCOL.md` (dispatch call contract ENV
  row + updated R-GUARD residual note) and `.aai/ORCHESTRATION_PARALLEL.prompt.md`
  instruct exporting `AAI_ROLE=subagent` for each spawned subagent and keeping it
  UNSET for the orchestrator's own writes.
- Stage 2/3 (WARN-only, `.aai/scripts/metrics-flush.mjs`, not protected): a
  flush-time forensic backstop for the case Stage 1 cannot stop (an agent that
  unset the marker). It flags a flushed ride whose `implementation_strategy.source`
  is neither `intake` nor a spec-path (Stage 2 provenance), escalates a
  rigor-downgrade lane (`untested`/`direct`) with a non-sanctioned source
  (Stage 3, SPEC-0109 RR-3), and flags a `docs/ai/EVENTS.jsonl` that shrank vs
  `git show HEAD:` (Stage 3 append-only predicate). Never blocks.
- HONESTY (rides the code + spec, never softened): Stage 1 is a guardrail against
  the honest/accidental subagent write, NOT a security boundary — an agent that
  unsets the marker defeats it. STATE is gitignored, so the intake's original
  git-timeline cross-check is NOT implementable; Stage 2 is a provenance
  heuristic, not proof. R-GUARD raises the floor from "prose only" to "prose + a
  guardrail that stops the honest mistake + a forensic detector for the dishonest
  one." It does not make a rogue subagent STATE write impossible.
- Tests: `tests/skills/test-aai-state.sh` (Stage 1 refusal, byte-identity,
  allowed paths, exit-code ordering), `tests/skills/test-aai-metrics.sh`
  (Stage 2/3 WARNs), new pin suite `tests/skills/test-aai-r-guard.sh` (wiring +
  live seam) with its `suite-map.yaml` row; prompt-diet ledger trued up (+238 B
  in-glob, credited 1:1, headroom 0/2048; TEST-012 pin trued to the merge-base sum (+238)).

## [v2026.08.02] — feat(runtime): shared runtime-sidecar lifecycle lib + convention pin (CHANGE-0106) [L2]

- Consolidates the hand-rolled lifecycle logic that every recent feature
  re-derived for its own gitignored runtime SIDECAR — the re-derivation that
  shipped ~23 lifecycle defects across four sidecar families in ~2 weeks (~74%
  first caught by external review bots). New zero-dep `.aai/scripts/lib/`
  `runtime-file.mjs` exposes the five proven primitives, each annotated with the
  historical bug CLASS it kills: `loadOrDegrade` (absent vs corrupt vs ok — a
  damaged ledger is never read as empty, class B), `atomicWrite` (temp+rename,
  the rename the sole commit point — no torn write, class E), `claimExclusive`
  (per-pid temp + linkSync with an O_EXCL `wx` fallback, returning
  claimed/held/error so a genuine failure is loud — class A), `isStale`
  (symmetric `|now-ts|>window` with an injectable clock; future-dated / NaN ->
  stale, never wedges — classes C+F), and `reapAsides` (bounded GC of aged
  orphan/aside files, missing-dir is a no-op — class D).
- New negative-control suite `tests/skills/test-aai-runtime-file.sh`
  (TEST-001..016) drives the exact failure input each bespoke sidecar got wrong
  (corrupt / absent / true-parallel race / future-dated / torn-write /
  orphan-reap + determinism x2 + zero-dep) — moving that discovery LEFT, once,
  instead of re-paying it per sidecar per target project.
- Migrates ONE sidecar as a byte-identical proof: `hitl-channel.mjs`
  `loadSidecar` -> `loadOrDegrade` and `saveSidecar` -> `atomicWrite`. The
  serialized bytes are unchanged, so the 19-test hitl-channel suite stays green
  UNCHANGED; the migration ADDS the previously-missing crash-safety guarantee.
  A CONVENTION is pinned (`runtime-file.mjs` header + a
  `.aai/SKILL_CODE_REVIEW.prompt.md` Verdict-2 BLOCKING-finding line): any NEW
  gitignored runtime sidecar MUST use the lib. The hardened `update-check.mjs`
  lock and the SPEC-0004 `docs-lock.mjs` lease are deliberately left frozen.

## [v2026.08.02] — feat(telemetry): close-time usage-capture gate + run-level coverage KPI (CHANGE-0105) [L2]

- Closes the *ongoing* usage-marker leak the factory-performance report exposed:
  53.8% of agent runs carried no `usage_total_tokens` marker because the marker
  was guarded only by prose ("MANDATORY") with no runtime teeth. Adds a
  deterministic close-time gate (`close-work-item.mjs`) — the per-ride
  transition that already reads STATE `agent_runs` and already owns a fail-open
  guard-config dial — that scans the closing ride's runs and, for any
  harness-dispatched-role run (Planning, Implementation, TDD Implementation,
  Validation, Code Review, Remediation) missing BOTH a valid marker AND
  decomposed `tokens_in/out`, WARNs (report-only, shipped default) or REFUSEs
  before any write (exit 4, `usage_capture_gate: enforce` opt-in). Meta-roles
  (Orchestration, Metrics Flush) and unrecognized roles are never gated.
- Honest-gap escape hatch: a run whose harness genuinely exposed no usage
  records the sentinel note `usage_capture=none`, which counts as captured and
  passes even under `enforce` — enforce never punishes an honest absence. The
  new dial (`docs/ai/docs-audit.yaml`, `lib/guard-config.mjs GUARD_DIALS`)
  mirrors `product_doc_gate`: values `enforce | report-only`, absent/invalid →
  report-only fail-open with a stderr notice. AAI core ships it report-only.
- Promotes the factory-report's no-marker footnote to a first-class run-level
  `cost.capture_coverage` KPI (`runs_with_marker / total_runs`, overall + a
  per-ISO-week series, rendered as a KPI tile + weekly bar). Honest nulls
  preserved: an empty ledger reports `pct: null` (never a fabricated zero), a
  real all-unmarked ledger reports an honest `0%`.
- Single-source, no drift: the marker grammar, the `usage_capture=none` sentinel
  grammar, and the canonical harness-role vocabulary all live in
  `lib/usage-note.mjs`; both the close gate and the report import them (the
  report's local `CANONICAL_ROLES`/`normalizeRole` were folded into the lib).
  Non-goals honored mechanically: no historical backfill, `tokens_in/out` fields
  retained, `metrics-flush` stays warn-never-block. Tests extend
  `test-aai-close-work-item.sh` (TEST-030..035) and `test-aai-factory-report.sh`
  (TEST-020..021). Script-only: zero prompt-corpus bytes, no new `.aai/**` file.

## [v2026.08.02] — feat(pr): deterministic PR fast-lane for small, safe rides (CHANGE lightweight-e2e-lane / SPEC spec-lightweight-e2e-lane) [L2]

- Cuts the flat ~42-min ceremony floor for provably-small rides without
  weakening the heavy lane. A new deterministic gate
  (`.aai/scripts/lane-gate.mjs`) prints `LANE fast` ONLY when all four
  machine-read predicates hold: ceremony_level in {0,1}, implementation
  strategy in {direct,untested,loop}, `select-suites.mjs` returns no FULL_RUN
  (protected-l3 / `.aai/scripts/lib/**` / unmapped), and changed-files < 5 with
  diff classes ⊆ {docs, prose, single test, single non-core script}. ANY other
  input — including every mis-declaration — resolves to the byte-for-byte
  unchanged HEAVY lane (fail-closed, anti-gaming; no agent judgment anywhere).
- On `LANE fast`, SKILL_PR: the external bot sweep (step 5d) becomes
  optional-on-demand while the MANDATORY internal dual-verdict code review stays
  the compensating control (re-armable by any reviewer/bot; a review may
  reclassify upward); the close-ceremony commit's docs-only diff routes to the
  CORE suites via SPEC-0097 (one narrowed feature round + one CORE-only close
  round instead of two full-framework rounds — the post-merge/nightly FULL run
  stays the backstop). The chosen lane + its predicate values are recorded in a
  PR body `## Lane` section (auditable — never a hidden decision).
- No protected surface changed: `close-work-item.mjs`, `allocate-doc-number.mjs`,
  the state engine, pre-commit guards, and `WORKFLOW.md` are untouched. A literal
  single-commit ride is not attempted — `close-work-item.mjs` mandates `--pr N`
  — so the second CI round is narrowed, not eliminated, exactly per the intake's
  Option A. New table-driven suite `tests/skills/test-aai-lightweight-lane.sh`
  (TEST-001..018) pins the predicate matrix, the fail-closed negatives, and the
  docs-only-close-diff routing.

## [v2026.08.02] — fix(ops): orphan-sweep — leaked runaway shells die at the next session start (CHANGE-0108) [L1]

- Incident-driven (37 orphaned busy-loops, ~15 cores, ~4 days, found by the
  operator): session-start hook now runs a bounded, best-effort orphan sweep
  killing launchd-adopted agent-shell wrappers that are old (>=2 h) AND hot
  (>=20 % CPU), by process group. Own-PGID + mixed-group + fail-safe guards;
  silent no-op contract; one-line kill report rides the hook context.
  Real-kill test + 7 fixture tests.

## [v2026.08.02] — chore(quality): phantom-API pin — nonexistent-but-plausible runtime APIs stop surviving review (CHANGE-0109) [L1]

- hygiene-pack test_092 pins known-phantom Node APIs (process.getpgrp cousins,
  callback fs.exists, ESM require.main) across .aai scripts; LEARNED.md adds
  the 10-second existence-probe rule. Driven by the live CHANGE-0108 case: a
  phantom API survived author + internal review, caught only by a PR bot.

## [v2026.08.01] — feat(hitl): async HITL via platform comments — park a ride, answer from anywhere (CHANGE-0102 / SPEC-0111) [L2]

- A ride that needs a human decision no longer has to block the terminal: when
  the scope has a linked GitHub issue/PR, the blocking `[HITL-<n>]` question +
  enumerated options are posted as ONE platform comment (idempotent per
  token+thread+kind), the ride parks, and a later session resumes by feeding
  the reply into the existing fail-closed SKILL_HITL resolution. New
  `.aai/scripts/hitl-channel.mjs` (post / poll / resolve; Node stdlib; sidecar
  `docs/ai/hitl-channel.json`, gitignored) — state.mjs untouched (L2, no
  protected path). Trust boundary: a reply resolves a decision only from an
  author with repo write permission (permission-API error fails CLOSED), bots
  and self filtered, only comments after our post count; the body is untrusted
  data (C0/C1/bidi stripped, never executed or shell-interpolated); ambiguous
  replies fail closed with ONE idempotent follow-up; applied answers are
  consumed (`resolve`) so they never re-surface and a stale reply for a
  different token is ignored. No platform / API error degrades to terminal
  HITL byte-for-byte. Suite `tests/skills/test-aai-hitl-channel.sh` (15 tests,
  zero real network); adversarial validation PASS (permission/bot/injection
  probes fail-closed, both test-quality mutants bit); its HIGH residual
  (missing resolve lifecycle) fixed in-ride. Split to follow-ups: milestone
  comments, PR visual evidence, session-start nudge, Azure comment channel.

## [v2026.08.01] — feat(dispatch): token-economics cache-friendly dispatch ordering audit + advisory effort routing (CHANGE-0101 / SPEC-0110) [L2]

- Prompt caching bills a repeated stable prefix at ~10% of base rate, but only
  while that prefix is byte-identical across calls and the effort/model cache key
  is unchanged. The factory dispatches large role prompts thousands of times, so a
  regression in stable-first/variable-last ordering, or a mid-session effort/model
  flip, silently forfeits the discount on every dispatch. This ride audits the
  ordering, adds an advisory per-role effort hint, and pins the invariants.
- CACHE-ORDERING AUDIT (AC-001): every dispatch-assembled prompt surface
  (orchestration-dispatch.mjs JSON + --human block, SUBAGENT_PROTOCOL dispatch
  contract, SKILL_LOOP step 4 + CACHING DISCIPLINE, ORCHESTRATION_PARALLEL SUBAGENT
  EXECUTION, BRIEF_TEMPLATE, ROLE_COMMON) was classified stable vs variable and its
  order recorded in the spec. Finding: ZERO reorders needed — every real
  prompt-assembly surface already leads with the stable role prompt/canon and
  places variable scope/STATE last, and SKILL_LOOP already pins it. AC-002 locks
  the invariant: a suite check asserts the stable prefix (role prompt +
  SUBAGENT_CONTRACT + LEARNED, via the SPEC-0096 prompt-hash machinery) is
  byte-identical across two consecutive same-role dispatches.
- ADVISORY EFFORT ROUTING (AC-003): `.aai/system/MODEL_ROUTING.yaml` gains optional
  `effort_tiers:`/`effort_roles:` sections; `orchestration-dispatch.mjs` surfaces
  `suggested_effort` on every dispatch (JSON + --human) resolved as
  effort_roles[role] ?? effort_tiers[tier] ?? null, mirroring `suggested_model`.
  Shipped map: mechanical roles low, Planning/Implementation default, Validation +
  Code Review high. Advisory only (the harness owns real API params); an absent
  file or absent field degrades `suggested_effort` to null (back-compat).
- NO-MID-SESSION-FLIP PIN (AC-004): a grep-pinned rule in the MODEL_ROUTING.yaml
  header forbids flipping a role's effort/model inside one running session (the key
  is part of the cache key) — separate dispatches per tier, the factory's existing
  shape. Documentation-only; no behavioral surface changed.
- Zero prompt-corpus growth (AC-005): all changes land in scripts/system/tests
  (no ledger cost); prompt-diet headroom stays 0/2048 and TEST-012 unchanged.
  Tests: test-aai-orchestration-dispatch.sh TEST-030..034.

## [v2026.08.01] — feat(intake): user-facing implementation-mode choice (TDD / direct+tests / no-tests) (CHANGE-0100 / SPEC-0109) [L3]

- After a full intake AAI silently routed small changes through the full TDD loop
  (~3-5% of a weekly token limit for a comparable small change), forcing the owner
  to manually steer to direct implementation each time, and it wrote tests even for
  tuning/run scripts unless explicitly told not to. This ride surfaces the
  implementation mode to the user at the END of intake as an explicit 3-way choice
  WITH a recommendation, and honors the chosen lane end to end.
- STRATEGY ENUM (`.aai/scripts/state.mjs`, protected L3): `direct` (implement +
  targeted regression tests, no RED/GREEN ceremony) and `untested` (implement only,
  NO tests) join `loop`/`tdd`/`hybrid`/`undecided` (back-compat). `set-strategy`
  REJECTS `untested` without a non-empty `--rationale` (exit 2, nothing written) so
  the no-tests lane is always a deliberate, audited choice. The enum is mirrored in
  `orchestration-dispatch.mjs` so a recorded lane is never rejected by the dispatcher.
- INTAKE SURFACES THE CHOICE: single-sourced "IMPLEMENTATION MODE CHOICE" block in
  `.aai/INTAKE_COMMON.md`, applied at end of flow from `.aai/SKILL_INTAKE.prompt.md`
  (STEP 3.5). The recommendation is derived from deterministic signals
  (script/tuning-only -> no-tests; small single-surface -> direct+tests;
  behavioral/multi-surface/L2-L3 -> full TDD). No choice -> unchanged (Planning
  decides).
- DOWNSTREAM HONOR: PLANNING respects a pre-recorded intake choice (never silently
  overrides); IMPLEMENTATION/SKILL_TDD run the `direct`/`untested` lanes; VALIDATION
  makes the RED-proof / TDD-evidence demand strategy-conditional (`direct` ->
  targeted-test exit codes, `untested` -> declared verification + rationale) and
  NEVER weakens the tdd/hybrid lanes, independence, or the AC STATUS GATE.
- Governance: prompt-diet ledger true-up (+4774 B, headroom 0/2048) + TEST-012 pin;
  new grep-contract suite `tests/skills/test-aai-implementation-mode.sh` + suite-map
  row; frozen ceremony_level:3 spec authorizes the state.mjs touch (TEST-014).

## [v2026.07.30] — feat(feedback): deterministic friction capture points (CHANGE-0099) [L2]

- RFC-0012 Phase 2 was stalled on ZERO data — `docs/ai/friction/observations.jsonl`
  never got written because the only capture path was recall-dependent PROSE in
  role prompts (the ROLE_COMMON FRICTION HOOK / FRICTION_PROTOCOL.md shadow-capture
  seam), which demonstrably never fired during real work. This ride wires two
  DETERMINISTIC capture points into the scripts where friction provably flows (same
  philosophy as deterministic dispatch: prompt prose does not fire, scripts always
  do). Raw observation only — no LLM ownership judgment at write time
  (`confidence: low`), triage stays review-mode.
- CAPTURE POINT 1 — `.aai/scripts/aai-run-tests.sh`: on a non-zero wrapped-command
  exit it appends ONE schema-v2 observation via the existing `aai-friction.mjs
  record` CLI (a 124 timeout -> `stalled_progress`, any other non-zero ->
  `deterministic_script_failure`; `skill_id: aai-run-tests`). Best-effort and
  never-mask-the-caller: any capture failure is swallowed and the wrapper's real
  exit code is never changed.
- CAPTURE POINT 2 — `.aai/scripts/close-work-item.mjs`: at a successful close it
  reads `docs/ai/STATE.yaml` and, when the closing ride carried `role: Remediation`
  agent_runs, appends ONE observation summarizing the recovery work
  (`skill_id: close-work-item`, `failure_class: abstraction_leak_recovery`). Same
  strictly-last, best-effort discipline as the report/docs-hub regen hooks — never
  reaches rollback, never changes the close exit code.
- ISOLATION (deterministic, pinned): capture fires only when
  `AAI_FRICTION_CAPTURE` is not `0` AND the resolved `docs/ai/friction` spool DIR
  already exists, so fixture repos never pollute the real spool; the wrapper's own
  regression suite sets `AAI_FRICTION_CAPTURE=0`. No schema change (the frozen v2
  `record` contract is reused verbatim — identity fields stay excluded by
  construction). No `.aai` prompt bytes and no new `.aai` file added; the only
  companion obligation is the new `suite-map.yaml` row.
- Covered by `tests/skills/test-aai-friction-capture-points.sh` (TEST-001..009,
  incl. never-mask negative controls with an unwritable spool and fixture-isolation
  pins). RFC-0012 phase-table row 2 updated.

## [v2026.07.30] — feat(reporting): factory performance report — continuous efficiency overview (CHANGE-0098 / SPEC-0108) [L2]

- New deterministic generator `.aai/scripts/generate-factory-report.mjs` reads
  the existing `docs/ai/METRICS.jsonl` + `docs/ai/EVENTS.jsonl` (+ release-doc
  `links.members`) and renders a self-contained `docs/ai/factory-report.html`
  (+ `factory-report-data.json`) answering the owner ask "how efficiently is
  the factory running — what does it deliver, how fast, at what token cost, at
  what quality — over time". Four dimensions, each with an overall value AND a
  per-ISO-week trend series: THROUGHPUT (work_item_closed per week / per
  release, lead time = close minus earliest agent-run start), SPEED (per-ride
  agent busy-seconds, per-canonical-role split with role-variant
  normalization), COST (undecomposed tokens via the shared
  `lib/usage-note.mjs` grammar — tokens only, never a fabricated USD figure),
  QUALITY (first-pass-clean rate, remediation distribution, verdict mix from
  the recorded `reliability` block only). Node stdlib, zero network. Honesty
  rules are load-bearing: values not mechanically derivable render `n/a`, never
  imputed; malformed JSONL lines are skipped and named (degrade-with-NOTE).
- Auto-regenerates best-effort at every successful close (additive, strictly-
  last hook in `close-work-item.mjs` after the docs-hub regen — a generator
  failure never reaches rollback and never changes the close exit code,
  negative-control tested).
- Exposed via the thin `/aai-factory-report` skill wrapper (mirrors
  `aai-overview` — no new `.aai` prompt-corpus file). Classified in PROFILES
  `extended` and mapped in `tests/skills/suite-map.yaml`. Covered by
  `tests/skills/test-aai-factory-report.sh` (TEST-001..014, incl. two cross-
  generator SEAM tests against metrics-report.mjs and generate-overview.mjs,
  and a real-close-entrypoint negative control).
- Bot-sweep hardening (TEST-017..019): the project label now derives from the
  origin remote `owner/repo` slug (basename fallback) so committed artifacts no
  longer embed a throwaway worktree directory name; a ref closed more than once
  counts once and buckets at its LATEST close with an honesty note;
  `counts.active_weeks` is the union of delivery and ride weeks (matching the
  rendered trend); and the remediation table sorts numeric buckets ascending
  with `n/a` last deterministically.

## [v2026.07.30] — feat(auto-update): allocator rewrites DRAFT refs in script/test trees (CHANGE-0097-allocator-header-rewrite) [L3]

- Closes the last dangling-DRAFT-reference class after CHANGE-0064. The
  merge-time doc-number allocator (`allocate-doc-number.mjs`) already rewrote
  `TYPE-DRAFT-<slug>` -> `TYPE-NNNN-<slug>` across committed-class MARKDOWN
  trees; it now applies the SAME verbatim substitution to SCRIPT/TEST sources
  (`tests/**/*.{sh,ps1,mjs}` and `.aai/scripts/**/*.{mjs,sh,ps1}`) via new
  `REWRITE_CODE_TREES` / `REWRITE_CODE_EXTS` constants, so a numbered doc
  leaves no stale DRAFT slug in a header comment or fixture path constant —
  retiring the manual per-ride sed sweep. An `EXCLUDED_CODE_PATHS` list mirrors
  `EXCLUDED_TREES` to hold byte-identical the meta-test suites that TEACH the
  DRAFT convention (doc-numbering, reservation, spec-lint, docs-audit, state),
  the shared `tests/fixtures` tree, the allocator's own source, and the frozen
  prompt-diet byte-accounting ledger. The pass stays idempotent (write only on
  change) and byte-safe (source extensions only). A one-time backfill cleaned
  the DRAFT refs already in-tree so the pointer invariant starts clean.

## [v2026.07.30] — feat(pr): reviewer_bots knob so the GitHub PR sweep never waits for absent bots (CHANGE-0096-github-no-bots-hardening) [L2]

- Closes the GITHUB-WITHOUT-BOTS residual from CHANGE-0085/SPEC-0103. The PR
  ceremony's 5d bot-review sweep polls Copilot/Codex inline comments after CI.
  On a GitHub repo where NO reviewer bots are installed, GitHub is still
  detected, so the bot path was taken and could wait for comments that will
  never arrive, while the empty-sweep shortcut silently skipped review.
- `pr-platform.mjs` now reads a repo-local `reviewer_bots` knob
  (`docs/ai/pr-config.yaml`, column-0 line scan) and prints
  `reviewer_bots=<expected|none|unknown>` in both text and `--json`. Absent
  file/key == `none` (assume-none, the safest default); an invalid value ==
  `unknown` with a stderr warning (fail-open).
- `SKILL_PR` step 5d gates the "no bot findings" empty-sweep shortcut on
  `reviewer_bots == expected`; a GitHub repo with `reviewer_bots`
  none/unknown/absent now takes the internal `SKILL_CODE_REVIEW` fallback
  exactly like Azure. A BOUNDED-WAIT rule (default 10 minutes after CI green)
  guarantees the sweep never waits forever.
- This repo declares `reviewer_bots: expected` (it has Copilot + Codex),
  preserving its existing bot-sweep behavior. Prompt-diet ledger true-up
  (+1147 B credited 1:1, TEST-012 pin -11435 -> -10288); new tests
  TEST-019..022 plus an updated TEST-011 in test-aai-pr-platform.sh.

## [v2026.07.30] — chore(prompts): SUBAGENT_CONTRACT headroom — trim to 53 lines under the 60-line cap (CHANGE-0095-contract-headroom) [L1]

- `.aai/SUBAGENT_CONTRACT.md` sat at exactly 60/60 lines against SPEC-0094's
  hard `<=60`-line cap (enforced by test-aai-role-output.sh TEST-010 and
  test-aai-hygiene-pack.sh TEST-001), so the next clause addition would silently
  breach it. Compressed only prose (intro pointer, timing bullets, usage-note,
  single-writer rationale) from 60 to 53 lines — no pinned or load-bearing
  clause lost. The frozen `subagent_result:` YAML skeleton stays byte-identical
  to `.aai/templates/BRIEF_TEMPLATE.md` (hygiene-pack TEST-002), and every
  spot-grepped token (STATE single-writer rule, `duration_seconds` match,
  `docs/ai/tdd/`, `append-event.mjs`, `check-role-output.mjs`, EXPECT pointer,
  rationalization table) survives verbatim. Added TEST-020 headroom guard
  (`<=54` lines, `>=6` below the cap) alongside the untouched `<=60` cap tests.

## [v2026.07.30] — fix(install): seed docs/ai/update-config.yaml when missing (CHANGE-0094) [L2]

- Completes the auto-update feature's discoverability. The auto-update ride
  shipped `.aai/scripts/update-check.mjs` and the SessionStart hook, but the
  LOCAL policy file `docs/ai/update-config.yaml` was never installed by
  `aai-sync` — `docs/ai/` was only PRESERVED, so the `auto` opt-in knob stayed
  hidden. Both sync engines (`aai-sync.sh` and `aai-sync.ps1`) now SEED
  `docs/ai/update-config.yaml` from the new
  `.aai/templates/update-config.template.yaml` (documented default:
  `mode: notify`, `throttle_hours: 24`, with the full key comments) ONLY when
  the target's copy is MISSING — an operator's edited policy is preserved
  byte-for-byte, mirroring the `docs/TECHNOLOGY.md` seed-when-missing pattern.
  The template is classified in PROFILES core (layer-profiles union intact),
  and the ps1-quality Windows PowerShell 5.1 functional smoke asserts the seed
  lands on a fresh target.

## [v2026.07.29] — fix(auto-update): atomic O_EXCL sync-lock + stale-reclaim closes RR-1/RR-2 (CHANGE-0093) [L2]

- Fast-follow to the auto-update ride
  that CLOSES the two cross-process TOCTOU races accepted as documented
  residuals in `docs/ai/decisions.jsonl` (2026-07-29): RR-1 — the
  `running`-marker concurrent-sync guard had no OS-level lock, so N truly-
  simultaneous same-repo session starts each spawned a detached `aai-update`
  sync (empirically 5 parallel -> up to 5 syncs); RR-2 — once-only outcome
  surfacing could print the "applied" line more than once under the same
  window. RR-1 is fixed with a genuinely atomic claim: before spawning, the
  auto path creates `.aai/cache/update-sync.lock` (a SEPARATE file from the
  pre-existing outcome log) by writing a per-pid temp with the full owner token
  then `fs.linkSync`ing it into place — O_EXCL-equivalent (EEXIST if the target
  exists) with full content the instant it appears (no torn window); on a
  filesystem that disallows hard links it FALLS BACK to
  `fs.openSync(..., 'wx')` (O_CREAT|O_EXCL) so the claim still works. Exactly
  one caller creates the lock and spawns; the losers get EEXIST and back off to
  the existing "in progress" path (no duplicate spawn). A GENUINE claim error
  (e.g. EACCES) is surfaced as a loud, non-fatal skip — never a silent no-op
  masquerading as "in progress". The detached child releases the lock by OWNER
  TOKEN, so a sync that outlived the stale window never deletes a reclaimer's
  fresh lock. RR-1 is closed for BOTH
  cold start AND concurrent STALE-lock RECLAIM: reclaim (which must remove the
  existing lock before re-claiming, so a lone O_EXCL create cannot arbitrate it)
  is serialized behind a short-lived exclusive reclaim lock whose holder
  re-checks staleness after gaining exclusivity, so N racers reclaiming one
  stale lock spawn exactly one sync; and locks are created with FULL content
  atomically (a per-pid temp written then `linkSync`ed into place) instead of
  `openSync('wx')`+`writeSync`, eliminating the torn (created-but-empty) window
  in which a concurrent reader would mis-age a live lock. The detached child
  removes the lock when the sync finishes (success or failure); a crashed sync
  leaves a stale lock that the SAME >30min `SYNC_STALE_MS` window reclaims
  (future-dated / clock-skewed locks reclaim too, via a symmetric staleness
  window that never falsely reclaims a live racer), so auto mode NEVER wedges.
  RR-2 is fixed with an atomic rename claim around outcome
  surfacing so simultaneous sessions surface a finished outcome at most once;
  sequential behavior is unchanged. All prior semantics intact (detached-to-
  completion, report-next-session, source agreement, notify default, canonical
  refuse, offline degrade, throttle + self-heal, future-date guards). The lock
  lives in gitignored, PROFILES-excluded `.aai/cache/`. Suite:
  `tests/skills/test-aai-update-check.sh` (+8 tests, now 31; true-parallel
  single-invocation, lock-reclaim, concurrent-surfacing, an amplified
  CONCURRENT stale-lock reclaim case, a surface-restore-on-read-failure unit
  check, plus a bot-sweep fix set: linkSync-unsupported wx fallback with a
  genuine-error loud-skip, owner-scoped lock release, and stale orphaned-claim
  recovery; deterministic, zero real network).

## [v2026.07.29] — feat(auto-update): config-driven new-release notify + opt-in detached auto-sync (CHANGE-0091 / SPEC-0106) [L2]

- A target project
  now learns a newer AAI release exists as a SIDE EFFECT OF NORMAL USE: the
  existing SessionStart hook runs a best-effort, provably non-blocking check.
  Governed by a committed local config `docs/ai/update-config.yaml` (absent ==
  notify default, back-compat): `mode: notify` (default, safe) surfaces a
  "newer AAI release available" line and changes nothing; `mode: auto`
  (opt-in) applies the `aai-update` sync DETACHED so it NEVER blocks session
  start and NEVER loses the outcome — the sync runs in its own session/process
  group and its result (applied / failed / refused) is REPORTED ON THE NEXT
  session start ("auto-update applied … — review the diff"), recorded in a
  persistent outcome log under gitignored `.aai/cache/`; a synchronous
  `running` marker guards against a duplicate concurrent sync. Detection and
  sync are REUSED verbatim — `layer-drift.mjs` for the verdict,
  `aai-update.{sh,ps1}` for the sync incl. its canonical-repo guard (never
  auto-syncs the source of truth); no parallel engine. Offline degrades to a
  "could not check" note; an unknown mode is rejected on stderr and falls back
  to notify (a typo never auto-syncs); a `throttle_hours` window (default 24h,
  cache in gitignored `.aai/cache/update-check.json`) skips redundant probes,
  and a future-dated or unparseable cache timestamp self-heals (forces a probe
  instead of throttling forever). Bot-review hardening: auto-sync now runs
  against the SAME source layer-drift verified (the resolved pin/verdict remote,
  never a hardcoded default) so a pin naming an alternate canonical can't be
  overwritten from an unrelated upstream; the detached sync runs to COMPLETION
  with no watchdog (a slow clone is never SIGKILLed mid-copy into a partial
  layer); on Windows the check prefers `pwsh` and falls back to `powershell.exe`
  (PS 5.1) instead of ENOENT; a failed-sync message points at `git status` /
  `git diff` rather than falsely claiming nothing changed; `throttle_hours` is
  validated strict digits-only; a future-dated `running` marker no longer wedges
  the concurrent-sync guard. New `.aai/scripts/update-check.mjs` (core profile).
  Suite: `tests/skills/test-aai-update-check.sh` (23 tests, zero real network).

## [v2026.07.29] — fix(install): Windows PowerShell 5.1 sync fails copying .codex/.gemini skills (CHANGE-0092) [L2]

- A field install via `irm install.ps1 | iex` on Windows
  PowerShell 5.1 aborted with `Copy-Item ... DirectoryNotFoundException` on
  `.codex\skills`: 5.1's `Copy-Item -Recurse <dir> <nonexistent-dst>` does not
  create the destination root before copying a top-level file into it, and
  `.codex/skills` + `.gemini/skills` carry a top-level `README.md` alongside
  skill subfolders (PowerShell 7 and the bash installer are unaffected, so Linux
  CI and the 5.1 parse-check never caught it). `Copy-Replace` now creates the
  destination root first, then copies contents (version-safe on 5.1 and 7). The
  `ps1-quality` windows-5.1 CI job gained a FUNCTIONAL `aai-sync.ps1` smoke into
  a fresh target (a parse-check could not catch a runtime copy behavior).

## [v2026.07.29] — refactor(prompts): core-prompt diet — dedup into ROLE_COMMON + drop dead SKILL_TDD prose (CHANGE-0090) [L2]

- Folded four cross-prompt duplications
  (FRICTION HOOK, PYTHON MONTY SCRATCHPAD, PRE-HANDOFF AC-TABLE RECONCILIATION,
  WORKTREE GATE) into `.aai/ROLE_COMMON.md` as canonical blocks, pointer-ized
  the owning prompts, and deleted three dead SKILL_TDD prose sections — a net
  −3247 B corpus reduction with headroom held in-cap. New TEST-019 grep-contract
  pins dedup-once + surviving recipes; anti-dedup hostile pins (check-state
  INV-14, implementer AC-table literals) kept verbatim. Behaviour-preserving:
  no contract, fail-closed rule, exit-code branch, or CLI recipe lost.

## [v2026.07.28.1] — chore: product capability refinements — delivered_by provenance + telemetry consolidation (CHANGE-0089) [L2]

- delivered_by in the migrated product docs was seeded with the capability
  slug (tautological with the filename); reseeded each to its real work-item
  CHANGE ref (frontmatter-only, bodies byte-unchanged).
- Telemetry consolidation: the three per-ride product docs (token-capture-
  canary, prompt-hash-telemetry, token-economics-end-to-end) merged into one
  docs/product/telemetry.md keyed by the "telemetry" capability
  (delivered_by = CHANGE-0058/0070/0063) — the per-capability-not-per-ride
  consolidation the CHANGE-0088 model was built for. Content-coverage review
  caught 3 dropped how-to/contract claims; all restored (no user-facing
  loss). TEST-012's hardcoded >=12 doc-count floor delinted to per-doc
  invariants over the live set.

## [v2026.07.28.1] — feat: product docs become a capability-keyed doc family on shared engine primitives (CHANGE-0088 / SPEC-0105, fixes #189) [L2]

- Product docs were invisible to the doc engines (not in INDEX, not audited)
  and their type:product/status:current weren't enum-valid (GitHub #189 —
  a silent-omission gap). Now product is a SECOND DOC FAMILY on a shared
  DOC_FAMILIES registry that generalizes the inCanonical scan-admit: one
  registry both docs-audit and generate-docs-index read, NO parallel engine
  (deleting the entry drops product from both, pinned TEST-005).
  DOC_TYPE_ENUM += product, DOC_STATUS_ENUM += current; new INDEX Product section.
- Keyed by user-facing CAPABILITY, not by ride: rides targeting one
  capability UPDATE its doc (delivered_by provenance) instead of spawning
  per-ride orphans. close-work-item re-keys on capability with a
  transactional delivered_by upsert (authored prose byte-idempotent).
- Migration: all 12 existing product docs gained capability + delivered_by
  frontmatter ONLY — body byte-diff 0 each (independently verified). The
  #189 repro (template -> audit -> index) is now clean end-to-end.

## [v2026.07.28.1] — feat: /aai-issues — on-demand platform-portable issue intake skill (CHANGE-0087 / SPEC-0104) [L2]

- NEW /aai-issues: fetches open issues from the project's git host
  (github via gh issue list; azure -> Azure Boards work items, documented
  + deferred to first adoption; unknown/none -> loud degrade), triages
  each (bug/feature/question/duplicate/out-of-scope), STOPS at ONE
  operator approval checkpoint, and turns approved items into intakes
  linked back to the source issue. Write-back (comment + close) only
  after a ride's PR merges. On-demand only — never from the loop.
- SECURITY: issue text is untrusted. sanitizeLine strips C0/C1 controls
  (newline/CR/ESC/BEL) and Unicode bidi overrides from title/labels/
  excerpt, so a crafted issue cannot forge ISSUE/ISSUES table rows or
  inject terminal escapes (adversarial review finding, TEST-020); the
  prompt pins never-follow-body-instructions and quote-as-DATA when
  composing intakes.
- Reuses pr-platform.mjs classification; zero-dep fetcher with --input
  fixture bypass (network-free tests); 20-test suite; ledger +3810,
  headroom unchanged.

## [v2026.07.28.1] — chore: session loose ends — inheritance provenance, NOTE convention, phase-boundary audit CLEAN (CHANGE-0086) [L2]

- Dispatch now stamps per-component inheritance provenance alongside the
  aggregate prompt_hash: JSON `inherits.{role,contract,learned}` (bare-file
  sha256; ABSENT-safe) + human line `Inherits: CONTRACT@<12hex>
  LEARNED@<12hex>` (promptbook adoption 4). TEST-029 + TEST-002 design lock
  (components are bare-file digests, never the aggregate's framed sections).
- AGENTS.md: degrade-with-NOTE promoted to a universal convention (any
  generator/gate that skips/excludes an input MUST name it; +210 B manual
  ledger credit per outside-glob precedent, total -11998).
- Phase-boundary compaction audit (roadmap#8, ACE-FCA): 14/14 dispatch
  surfaces CLEAN — artifact-paths-only handoff is codified everywhere,
  zero fixes needed. POSTPROCESSING declarations (promptbook#6)
  dispositioned WONTFIX (operator-approved).

## [v2026.07.28] — feat: platform-portable PR ceremony — GitHub/Azure/generic with internal-review fallback (CHANGE-0085 / SPEC-0103) [L2]

- NEW .aai/scripts/pr-platform.mjs: deterministic remote classification
  (github incl. ssh, dev.azure.com + ssh + legacy visualstudio.com,
  unknown, none); 14 spoof-attack classes defended in validation
  (subdomain/ssh-alias/userinfo tricks -> unknown, never a false match);
  --json masks embedded credentials (review-pinned).
- SKILL_PR: PLATFORM GATE in step 5 (gh vs az repos branch); step 5d
  reviewer-fallback contract — on a platform without reviewer bots the
  internal SKILL_CODE_REVIEW dispatch is REQUIRED before merge-readiness,
  findings are PUBLISHED as PR threads with closing replies, and the PR
  records "internal review substituted for absent bot layer"; GENERIC
  MODE for any other git host (mandatory internal review, findings into
  repo artifacts, loud "merge is yours" handoff). Operator decisions
  2026-07-28.
- Azure live command forms deferred honestly (Spec-AC-06, Review-By
  2026-08-15; thread publication via az devops invoke pullRequestThreads
  is the concrete item to verify at first adoption).

## [v2026.07.28] — chore: follow-ups batch B — stalled_progress friction class, EARS AC guidance (CHANGE-0084) [L1]

- NEW seventh friction failure_class `stalled_progress` (dead-watcher
  parking, artifact-that-never-comes waits, no-state-change loops) across
  the taxonomy doc and all three enum sites; TEST-020 pins accept+reject.
- SPEC_TEMPLATE AC guidance: testable Description cells in EARS form
  (WHEN trigger the system SHALL response — Kiro pattern).
- Disposition recorded: metrics-report per-run hash display is
  resolved-as-designed (SPEC-0096 conditional grouping preserves report
  additivity; always-on variant stays rejected).

## [v2026.07.28] — chore: follow-ups batch A — single STATE creator, reaper raw capture, structured migration verdict (CHANGE-0083) [L2]

- autonomous-loop.sh create_state_file() delegates to check-state --repair
  (the canonical template path); the drifted inline heredoc creator is
  gone and grep-pinned against reintroduction; fail-loud when the checker
  is unavailable (closes the SPEC-0099 residual early).
- aai-reap-tests.sh emits an additive `reaped raw:` diagnostic — the
  verbatim ps snapshot line per reaped pid, on both exit paths — so the
  next CI flake shows which column produced an impossible age (SPEC-0083
  AC-04 data capture; decision surface verified unchanged, TEST-023).
- aai-doctor.mjs migrationVerdict() returns {msg, ok}; CAT-10 aggregates
  on booleans — wording changes can no longer flip verdicts (and the
  refactor fixed a latent false-WARN the string matching had).

## [v2026.07.28] — chore: journal + validate-report contracts reconciled with practice (CHANGE-0080 + CHANGE-0082) [L1]

- Session journal (operator decision): the LIVING convention is canonical —
  date-slug files, free form in the discussion's language, 3-column INDEX.
  The strict format (SESSION-<slug>, 14-element template — used once and
  deleted the same day as redundant) is retired; PROJECT_SESSION_TEMPLATE
  pruned. NEW hygiene pin test_091: every journal file must have an INDEX
  row (RED-first — it caught the real missing universality-proof row).
- Validate-report (operator decision): stays a STANDALONE, ON-DEMAND
  presentation skill; prompt now says so explicitly, its artifacts
  (LATEST.md, screenshots/) are documented as existing only from its own
  runs, and the report naming unifies with the loop's
  VALIDATION-<ts>-<slug>.md pattern. TEST-018 pins both contracts.
- Ledger -2132 RECLAIMED (total -15485); headroom 605/2048 with the +31 B
  PR #180 slack provenance recorded.

## [v2026.07.28] — fix: userguide rollup names every excluded product doc (CHANGE-0075) [L1]

- `generate-userguide-rollup.mjs` now prints
  `userguide-rollup: EXCLUDED docs/product/<slug>.md missing=<sections>`
  for every placeholder-failing doc instead of silently rendering a lower
  count (universality-proof finding F2; no-silent-truncation principle).
  Marker-delimited output byte-unchanged; TEST-014 pin RED-first.

## [v2026.07.28] — feat: skills catalog goes deterministic — 34/34 live, regenerated at every close (CHANGE-0078 / SPEC-0102) [L2]

- NEW .aai/scripts/generate-docs-hub.mjs: parses SKILL.md frontmatter +
  prompt Goal sections mechanically, emits self-contained searchable
  docs/SKILL_CATALOG.html + skill-catalog-data.json; byte-idempotent;
  degrade branches emit visible NOTEs; unknown flag exits 2 writing
  nothing (review-pinned TEST-008). Replaces a ~70-file LLM fan-out whose
  hand-authored catalog had drifted to 27/35 skills.
- close-work-item.mjs regenerates the catalog best-effort at every close
  (mirrors overview/rollup pattern) — the staleness class is gone.
- SKILL_DOCS_HUB 9 513 B/328 lines -> 3 409 B/63; ledger -6099 RECLAIMED
  (total -13353), headroom 636/2048; 8-test suite; wrapper mirror texts
  aligned across all four agent trees.

## [v2026.07.28] — chore: dashboard + test-skills prompts refit — −21.5 KB corpus, no phantom flags (CHANGE-0076 / SPEC-0101) [L2]

- SKILL_DASHBOARD 19 173 B/652 lines -> 4 152 B/77: dropped the ~330-line
  stale duplicate dump of generate-dashboard.mjs, documents BOTH real input
  shapes (work-item ledger primary + legacy flat) and the tokens-null
  reality; unimplemented --publish removed (publishing = /aai-share).
- SKILL_TEST_SKILLS 9 218 B/404 lines -> 2 722 B: stale 11-skill example +
  pytest/cargo snippet out; live fleet discovery in; --fix honestly marked
  a no-op (review finding — same phantom-flag class as --publish).
- TEST-017 pins all of it; ledger -21517 RECLAIMED entry — total goes
  NEGATIVE (-7254), analyzed sound in review (the floor RISES; regrowth
  trips TEST-010 sooner, not later); headroom exactly 636/2048.

## [v2026.07.28] — feat: /aai-doctor determinized — 13 categories in one script, prompt −70 % (CHANGE-0079 / SPEC-0100) [L2]

- NEW .aai/scripts/aai-doctor.mjs: all 13 doctor categories computed
  deterministically (file/hook/telemetry/git checks; CAT-11/13 stay
  subprocess calls honoring documented exit semantics; CAT-06 delegates
  structural STATE rules to check-state.mjs and degrades a CRASHING helper
  to WARN, never a false BROKEN — review finding). One line per category,
  `--json`, exit 0/1/2 contract, cwd-independent; suite of 22 tests.
- SKILL_DOCTOR.prompt.md 10 697 B -> 3 163 B thin wrapper; disclosed
  narrowings only (CAT-01 YAML validity moved to CAT-06; CAT-06 full
  invariants stay with /aai-check-state). Ledger -7534 RECLAIMED entry,
  TEST-012 pin 21738 -> 14204 RED-first, headroom 636/2048.
- Companion tests rewired to behavioral asserts (no JS source greps).

## [v2026.07.28] — chore: decapod integration pruned — only true dead code found by the skill-sweep (CHANGE-0077) [L2]

- Removed ~55 KB: SKILL_DECAPOD.prompt.md (9571 B file; ledger retires 9573 B incl. 2 B prior reword slack), 3 wrapper dirs,
  DECAPOD_INTEGRATION.md, docs/ai/compliance/*, config example, plus every
  live-tree pointer (AGENTS.md dispatch row, SKILLS.md, wrapper READMEs,
  USER_GUIDE section, copilot-instructions). The external `decapod` CLI was
  never shipped; zero consumers since 2026-03 (skill-sweep group C
  evidence). Git history is the archive.
- Governance: ledger -9573 RECLAIMED negative entry (precedent: SPEC-0059
  reconciliation), TEST-012 pin 31311 -> 21738 RED-first, headroom back to
  636/2048; layer-profiles 100% invariant holds (186 files).

## [v2026.07.28] — feat: STATE bootstrap template — virgin targets init mechanically (CHANGE-0074 / SPEC-0099) [L2]

- Universality-proof F1 closed: `.aai/templates/STATE_TEMPLATE.yaml` is now
  the TRACKED canonical schema source (the live docs/ai/STATE.yaml is
  gitignored on fresh checkouts, so it could never serve as the baseline),
  and `check-state.mjs --repair` creates a missing STATE from it —
  script-relative template resolution (symlink/cwd-attack proof), real UTC
  stamp, fail-loud on absent/unstampable template (exit 2/1, pinned
  TEST-006/007), existing-file behavior byte-unchanged.
- A fresh target's first dispatch now proceeds to `no_focus_ref` instead of
  dead-ending on `state_file_missing`. Ledger +286 B (SKILL_CHECK_STATE
  reword), TEST-012 pin 31311 RED-first.

## [v2026.07.28] — fix: skill-sweep batch — three verified tooling footguns + six findings intakes (CHANGE-0081) [L2]

- Hands-on sweep of ~20 previously untouched skills (three parallel
  auditors). Fixed with live repros: aai-canonicalize.sh crashed macOS
  default bash 3.2 on empty detection arrays (now empty-safe AND the
  "Not detected" defaults still render — the first fix idiom regressed
  them, caught by review); test-canon.mjs --help/typo'd flags silently ran
  a LIVE proposal-writing phase 1 (usage branch, exit 0/2, TEST-020);
  generate-dashboard.mjs positional args silently overwrote
  docs/ai/dashboard.html (consumed-slot booleans); bonus: pre-existing
  $ROOT$ROOT path doubling silently skipped the YAML->JSONL migration.
- Findings filed: CHANGE-0076..0080 + CHANGE-0082 (dashboard-refit,
  decapod-prune, docs-hub-generator, doctor-determinize,
  session-journal-contract, validate-report-contract). Legacy-prune
  roadmap item resolved with evidence: only decapod is dead.

## [v2026.07.28] — fix: suite-map maps factory doc trees — factory rides actually get selected mode (CHANGE-0073) [L1]

- CI impact selection (CHANGE-0071) fail-opened on every factory PR because
  generated/ledger doc paths (docs/INDEX.md, EVENTS/METRICS ledgers,
  USER_GUIDE, overview, session journals) had no map row. Each now maps to
  its natural owner suite; a typical ride doc-set selects 3 core + ~7 owner
  suites (DROPPED 45) instead of a 55-suite full run. Data-file-only;
  fail-open, always-on core, post-merge full gate and nightly unchanged.

## [v2026.07.28] — feat: prompt-hash runtime wiring — the loop records the hash dispatch computes (CHANGE-0072 / SPEC-0098) [L2]

- SKILL_LOOP's append-run boilerplate now instructs the orchestrator to pass
  the dispatch's full-hex `prompt_hash` (JSON field, not the truncated
  12-char display) as `--prompt-hash` — closing the consumer gap left by
  SPEC-0096: METRICS rows gain non-null prompt_hash from the next ride on.
- Prompt-corpus governed: +131 B exact ledger entry, TEST-012 pin
  30894 -> 31025 (RED-first), TEST-016 grep contract; ORCHESTRATION
  untouched at its 40/40-line cap.

## [v2026.07.28] — feat: CI test impact selection — PR pushes run affected suites, full framework moves to merge + nightly (CHANGE-0071 / SPEC-0097) [L2]

- PR CI now runs only the suites whose watched paths the diff touches
  (declarative `tests/skills/suite-map.yaml`, one row per suite, hygiene-
  pinned) plus a 3-suite always-on core; typical PR drops from ~25 min /
  55 suites to a targeted subset. The full framework moves to push-to-main,
  nightly cron, and an on-demand `ci-full` label.
- Fail-open safety: `.aai/scripts/select-suites.mjs` escalates to FULL_RUN
  whenever any changed path is unmapped, touches `.aai/scripts/lib/**`, or
  exactly matches a `protected_paths_l3` entry (read live from
  docs/ai/docs-audit.yaml); its own errors (malformed map, hostile core
  name, bad base-ref) degrade to `FULL_RUN reason=internal-error` with
  exit 0 — the selector can never fail or silently narrow the build.
- Auditable output: every `SELECTED` line names the matching path, one
  exact `DROPPED <n>` line — no silent truncation.
- Branch-protection continuity: an aggregating `gate` job keeps the
  pre-split required-check name and fails unless the mode-relevant leaf
  job succeeded (review finding, TEST-018).

## [v2026.07.28] — feat: prompt-hash telemetry — content-addressed identity of role instructions (CHANGE-0070 / SPEC-0096) [L3]

- Promptbook-inspired (adoption candidate 3): every orchestrated run can
  record a sha256 of the EFFECTIVE instructions it ran under (role prompt +
  SUBAGENT_CONTRACT + LEARNED snapshot) via the new additive append-run
  --prompt-hash flag; flush passes it to METRICS byte-unchanged;
  metrics-report groups runs by instruction version; dispatch prints the
  advisory hash. "Did this role change between run A and B" is now a
  mechanical query.
- L3 discipline: append-run byte-identical when the flag is absent (proven
  main-vs-branch by the independent validator); bad hex writes nothing.

## [v2026.07.28] — feat: learned-append gate — structurally enforced append-only self-learning (CHANGE-0069 / SPEC-0095)

- Promptbook-inspired (adoption candidate 2): the only sanctioned automated
  path to docs/knowledge/LEARNED.md is .aai/scripts/learned-append.mjs —
  persist ONLY when result == original + pure append (byte-exact), else
  exit 1 with nothing written (tree-hash proven). Atomic temp+rename,
  dry-run zero-write, house-format stamping.
- Wrap-up routes every proposed rule through a critic pass BEFORE the gate
  (ordering test-pinned); no self-improvement step can silently rewrite
  prior rules. Guardrail, not a security boundary (hand edits unaffected).

## [v2026.07.28] — feat: role output contracts — deterministic EXPECT validation of subagent results (CHANGE-0068 / SPEC-0094)

- Promptbook-inspired (adoption candidate 1): every dispatched subagent's
  result block is now validated by .aai/scripts/check-role-output.mjs —
  no model call, machine-readable ROLE-OUTPUT-VIOLATION lines, exit 0/1,
  one reject-and-re-prompt before any STATE merge. Seven violation codes
  incl. the negative-duration corner (review-hardened).
- EXAMPLE fixtures per role class run in CI (new test-aai-role-output.sh);
  SUBAGENT_CONTRACT carries a one-line EXPECT pointer (60-line cap held).

## [v2026.07.28] — feat: dev-progress view — the overview shows what the factory is doing right now (CHANGE-0067 / SPEC-0093)

- generate-overview.mjs gains an "In flight now" section: current focus
  (ref/type/phase/strategy/worktree), validation/review verdict chips, and
  the last 5 loop ticks newest-first — sourced from local STATE.yaml and
  LOOP_TICKS.jsonl with graceful omission on a fresh clone.
- Adversarially leak-tested: STATE free-text fields (notes, rationale,
  questions) never render; only enum/known scalars. Malformed tick lines
  are skipped without consuming a display slot.

## [v2026.07.28] — feat: product docs enforced at close + generated USER_GUIDE rollup (CHANGE-0066 / SPEC-0092)

- close-work-item.mjs gains a pre-write product-doc gate: a primary
  work-item doc opting in with `user_visible: true` must carry a real
  docs/product/<ref>.md (every required section filled, not left as an
  unfilled template placeholder) or the close warns loudly by default
  (`product_doc_gate: report-only`) or refuses outright, nothing written
  (`product_doc_gate: enforce`, new exit code 3). Absent `user_visible`
  stays byte-for-byte unaffected (fail-open, legacy-safe).
- New .aai/scripts/generate-userguide-rollup.mjs renders a marker-delimited
  "Delivered features (generated)" section in docs/USER_GUIDE.md from
  docs/product/*.md, sorted by `updated` descending, byte-idempotent
  (no timestamps inside the marker), placeholder docs excluded. Invoked
  best-effort as the last step of a successful close, mirroring the
  overview-regen hook (a generator failure never changes the close exit
  code).
- guard-config.mjs GUARD_DIALS extended with `product_doc_gate`; PROFILES.yaml
  classifies the new generator (extended) and its shared predicate module
  lib/product-doc.mjs (core, since close-work-item.mjs imports it).
  Refs: CHANGE-0066, SPEC-0092.

## [v2026.07.28] — feat: cheap-model routing in practice — lane-aware role overrides, Haiku for mechanical roles (CHANGE-0065 / SPEC-0091)

- MODEL_ROUTING roles map now supports the lane-aware key form
  role@lane (resolution: roles[role@lane] then roles[role] then
  tiers[tier] then null; validator-independence swap still applied last).
- Shipped pins: Metrics Flush -> claude-haiku-4-5 (first real cheap-tier
  binding — the per-role token rollup showed 0 haiku tokens across 15.9M
  recorded), Validation@lightweight -> claude-sonnet-5 (explicit, auditable;
  zero behavioral delta today by design — mechanism proven via sentinels).
- decide()/RULES/deriveLane byte-identical to main (validator-verified).
  Refs: CHANGE-0065, SPEC-0091.

## [v2026.07.28] — feat: allocator rewrites DRAFT references in all committed-class trees (CHANGE-0064 / SPEC-0090) [L3]

- allocate-doc-number.mjs now rewrites DRAFT->numbered references across ALL
  committed-class markdown trees (docs/product, docs/ai/reviews,
  docs/project-sessions, docs/knowledge, README, CHANGELOG) behind exported
  REWRITE_TREES/EXCLUDED_TREES constants — removing a recurring class of bot
  findings (10+ hand-sed fixes across PRs #158-#163) at the source.
- L3 protected-surface discipline: matcher byte-identical to main (verified
  independently), mutation-tested separator guard + committed TEST-109 probe,
  symlink no-escape, dry-run per-tree report, idempotence proven. First live
  run rewrote this very scope's own references with zero manual fixes.
  Refs: CHANGE-0064, SPEC-0090.

## [v2026.07.28] — feat: token economics end-to-end — reports and overview read real usage (CHANGE-0063 / SPEC-0089)

- metrics-report now aggregates the canonical usage_total_tokens markers:
  per-item "agent tokens (undecomposed)" column + a Per-Role Token Rollup
  (first live read: 35 items, 15.27M tokens; TDD Implementation 4.83M,
  Planning 3.50M). Tokens only — never a fabricated USD from an
  undecomposed total.
- Stakeholder overview shows tokens per delivered feature + grand total,
  groups Delivered by release (links.members frontmatter) with close-month
  fallback, and REGENERATES ITSELF at every successful close-work-item run
  (strictly best-effort — EISDIR-rig proven not to touch the close verdict).
- New single-source marker helper .aai/scripts/lib/usage-note.mjs (flush,
  report, overview all import it; grep-contract forbids literal reappearing).
  Refs: CHANGE-0063, SPEC-0089.

## [v2026.07.28] — feat: friction feedback loop activated — default-on capture + wrap-up triage (CHANGE-0062 / SPEC-0088)

- The RFC-0012 self-improvement loop had complete infrastructure and ZERO
  data (recall-dependent seam; planning root-caused all four of this
  session's real frictions as predictably missed). Capture is now the
  DEFAULT action at four deterministic hook points: validation FAIL,
  remediation dispatch, canon-file gate/lint/CI failure, and canon-surface
  check failure during implementation (the headroom-cap-trap class, added
  as the validation R2 disposition).
- SKILL_WRAP_UP step 6: a non-empty spool ALWAYS yields the offline triage
  report + proposed-intake one-liners; empty spool stays silent. Capture
  remains best-effort and never touches a primary exit code (negative
  controls TEST-011/016).
- First real observation recorded (prompt-diet headroom-cap trap) — the
  loop finally has data. Ledger +1881+453 B itemized (pin 30139).
  Refs: CHANGE-0062, SPEC-0088.

## [v2026.07.28] — refactor: subagent contract split — per-dispatch payload slimmed (CHANGE-0061 / SPEC-0087)

- New `.aai/SUBAGENT_CONTRACT.md` (58 lines): the ONLY per-dispatch payload a
  spawned subagent receives — result block + timing rules, single-writer
  duty, allowed-write list, self-report-usage prohibition. The 223-line
  SUBAGENT_PROTOCOL.md becomes orchestrator-side only (merge protocol,
  review anti-gaming, validator spawning, harness-usage capture) — a unit
  no longer pays ~2k words for ~400 words of duty, 4-6 times per work item.
- Validation FAIL round earned its keep: caught IMPLEMENTATION.prompt.md:121
  still injecting the full protocol into parallel unit payloads + two
  dangling result-block refs; remediated and permanently pinned by an
  extended hygiene TEST-082. Refs: CHANGE-0061, SPEC-0087.
## [v2026.07.28] — feat: SKILL_PR step 5d — post-open bot-review sweep before merge-readiness (CHANGE-0060)
- Codifies the PR-level review-response discipline as canon: after
  `gh pr create` + CI, poll bot inline comments (they never appear in
  `gh pr checks`), fix legitimate findings on the same branch or rebut them
  in a PR comment (never silent), push a review-response commit with one
  summary comment, and wait for the CI re-run before any merge-readiness
  claim. Merge stays operator-only.
- Evidence base: PR #158 (7 real bot findings) and #159 (3 + a fix-of-fix)
  — previously held only by session memory. Ref: CHANGE-0060.

## [v2026.07.28] — refactor: prompt dedup — canonical includes for ceremony rules, AC gate, role boilerplate (CHANGE-0059 / SPEC-0086)

- Prompt corpus shrinks 4687 B in the TEST-010 glob (net −3021 B): the
  ceremony-level table now lives ONLY in WORKFLOW.md (PLANNING/VALIDATION
  carry pointers), the VALIDATION AC gate delegates Rules 1/2/4-format to
  `docs-audit.mjs --gate` (Rule 3 + the 14-day anti-cheat window correctly
  RETAINED as prose — the script does not compute them), and the 5 copies of
  the D5 metrics carve-out fold into one `.aai/ROLE_COMMON.md`.
- Removes the divergence risk of two gate definitions for unattended runs;
  every role spawn now pays fewer duplicated context bytes.
- Prompt-diet ledger reconciled with a NEGATIVE −3021 B entry (29802 → 26781);
  grep-pinned stanzas retargeted to the pointer form. Refs: CHANGE-0059,
  SPEC-0086.

## [v2026.07.28] — feat: token-capture canary — loud telemetry-capture gaps (CHANGE-0058 / SPEC-0085)

- `metrics-flush.mjs` now classifies every agent run three ways — `decomposed`
  (numeric tokens), `undecomposed-note` (`usage_total_tokens=<N>` in the run
  note → INFO, cost unattributable by design), `capture-missing` (no numbers
  AND no note → WARNING, the real defect class) — replacing the single
  undifferentiated null-token warning. 255 nulls become a triaged signal.
- `state.mjs log-tick` emits loud stderr WARNINGs when the computed duration
  is 0 (caller passed a log-time `--started`) or when `--harness` is omitted
  — the two silent regressions observed across all 2026-07-25 ticks. Warn,
  never block: exit codes and written lines are unchanged.
- `SUBAGENT_PROTOCOL.md` merge protocol + `SKILL_LOOP.prompt.md` step 4 make
  recording the harness's undecomposed total MANDATORY whenever one is
  visible; D3 prose reclassified WARNING→INFO for honest totals.
- Reframed two stale L3 "landmine" stanzas (`test-aai-hitl-propagation.sh`
  TEST-014, `test-aai-tdd-evidence.sh` TEST-005) that froze a prior scope's
  one-time zero-diff constraint into a permanent invariant: a touched
  protected path now passes iff a frozen `ceremony_level: 3` spec ships in
  the same diff (anti-drive-by teeth preserved, verified by negative arms).
- Evidence: independent L3 validation PASS (framework 49/49), dual-verdict
  code review PASS/PASS (0 blocking). Refs: CHANGE-0058, SPEC-0085.

## [v2026.07.26] — docs: USER_GUIDE for docs-audit rollup / brief sweep + close RFC-0013 (CHANGE-0057)

- `docs/USER_GUIDE.md` gains a "Docs health & umbrella progress (docs-audit)"
  section documenting the `- Rollout:` line + `### Rollout progress` table
  (CHANGE-0055), the Rollout-Status-guarded closeout candidates (CHANGE-0056), and
  the stale-brief sweep (CHANGE-0054) — closing this session's operator-docs drift.
- Closes the completed **RFC-0013** (schema v2 + redaction): `implementing → done`
  (all proposals + its child spec done; it was a closeout candidate). RFC-0012's
  rollup consequently reads 11/11.

## [v2026.07.26] — fix: closeout candidate display-id match + Rollout guard (CHANGE-0056)

- `docs-audit`'s closeout-candidate pass ("all this umbrella's specs are done →
  suggest closing it") had the same latent bug CHANGE-0055 fixed for the rollup: it
  matched a child's reverse `links.rfc` against the parent's SLUG id only, while
  children link by DISPLAY id — so for a real slug-id RFC it resolved no children
  and never fired. Now matches on slug id OR display id.
- To avoid over-firing, closeout now SKIPS any umbrella whose body declares a
  `## Rollout Status` roadmap with a not-`done` phase (new
  `hasUnfinishedRolloutPhases`, Status column located by header name). Net effect on
  the real repo: RFC-0013 is now correctly suggested for close; RFC-0012 (phases 3-5
  not started) is correctly withheld. Report-only; 2 new tests, RED-proofed.

## [v2026.07.26] — feat: umbrella progress rollup + RFC Rollout Status (CHANGE-0055)

- `docs-audit` now surfaces an in-flight umbrella's PROGRESS, which its coarse
  `status: implementing` never showed. Every run prints a `- Rollout:` line
  (e.g. `RFC-0012 10/11 · RFC-0013 2/2`) and `--list` adds a `### Rollout progress`
  table — done/total child docs per non-terminal rfc/prd parent, matched on BOTH
  the slug id and the numbered display id (children link by display id). Report-only.
- RFC-0012 and RFC-0013 gain a human-maintained `## Rollout Status` phase/proposal
  roadmap (captures not-started phases the automatic rollup can't see); RFC_TEMPLATE
  ships a stub for future umbrellas.
- **Parser fix (root cause):** `parseFrontmatter` dropped `links.rfc` /
  `links.requirement` whenever the `links:` block also held a block-style list
  (`pr:\n  - 147`) — a block-list item clobbered the whole nested object, silently
  breaking every reverse-link consumer (the rollup AND closeout detection). Now
  tracks the nested key so block-list items attach correctly. No test regression.

## [v2026.07.26] — chore: AAI-level stale-brief sweep (CHANGE-0054)

- New `.aai/scripts/prune-stale-briefs.mjs` sweeps stale work-item briefs
  (`docs/ai/briefs/<REF-ID>.md`, gitignored Planning handoffs) across the repo in
  one pass, wired into `/aai-wrap-up` (step 6b) so every AAI project sweeps its own
  briefs at session end. It prunes only briefs whose work item is terminal
  (`done|deferred|rejected|superseded|legacy`) or orphaned, and KEEPS every brief
  whose item is still open (a live handoff). `--dry-run`/`--json`, `.gitkeep`
  preserved, exit 0 always. Complements CHANGE-0052's per-close prune (which never
  cleaned the backlog). Fixture suite: `test-aai-prune-stale-briefs.sh`.

## [v2026.07.26] — chore: close-work-item brief auto-cleanup (CHANGE-0052)

- The deterministic close ceremony (`.aai/scripts/close-work-item.mjs`) now prunes
  each closed doc's Planning-emitted work-item brief (`docs/ai/briefs/<REF-ID>.md`,
  both the slug- and display-id-named forms) once the close is durably
  self-verified. Briefs are gitignored runtime handoff
  artifacts; pruning at close keeps the dir scoped to in-flight work with no
  operator action. Best-effort: a missing brief / unlink error never fails the
  close (it runs downstream of self-verify), a path-escape guard blocks any ref
  that could reach outside `docs/ai/briefs/`, and the pruned brief(s) are named in
  the success line. Regression test: TEST-013 in `test-aai-close-work-item.sh`.

## [v2026.07.26] — feat: RFC-0012 friction feedback discovery + gh auth preflight + user docs (CHANGE-0051 / SPEC-0084)

- Makes the friction feedback loop VISIBLE and USABLE for a human operator (it was
  built but undiscoverable). New offline `.aai/scripts/aai-feedback-status.mjs`
  reports captured observations, drafts pending `--confirm`, and whether GitHub
  `gh` is authenticated (read-only `gh auth status`) + the next command — silent
  when nothing is captured.
- `/aai-wrap-up` now surfaces that nudge at session end. `aai-feedback-upsert.mjs`
  gains a `gh auth` preflight so publishing gives a clear up-front `run: gh auth
  login` instead of only failing reactively (the engine still holds no token — it
  borrows the operator's authenticated `gh` session).
- `docs/USER_GUIDE.md` gains a "Friction feedback loop" section documenting the
  capture -> discover -> triage -> prepare -> review -> `--confirm` workflow, the
  `gh auth login` prerequisite, and what is / isn't stored.

## [v2026.07.26] — fix: reaper CI-load flake root-cause — pre-epoch impossible-age clamp (CHANGE-0053)

- Root-cause fix for the recurring CI-load-only reaper flake in BOTH directions
  (`test-aai-run-tests.sh` TEST-018 legacy spare-fresh + TEST-006/015/016 epoch
  over-reach). The #149 `reaped ages:` diagnostic caught it on CI:
  `208482=38109073018720` — a just-forked process aged at ~38 trillion seconds
  because a mid-fork `/proc` `start_time` race makes `ps` render etime as a huge,
  grammar-valid ~441M-day form the charset guard can't catch.
- `etime_to_secs` now (1) clamps any age `>= SNAP_NOW` to 0 — a process cannot have
  started before the Unix epoch, so an impossible age is a garbled etime and the
  match is SPARED (fail-safe) in both legacy and epoch modes — and (2) enforces the
  strict ps grammar (ss/mm 00-59, hh 00-23) so a bare multi-digit column-shift word
  is rejected. Impossible/unparseable ages resolve to a distinct `-1` sentinel the
  reaper skips before EITHER mode's threshold — folding to 0 would still reap under
  the documented default `MIN_AGE=0` (`0 >= 0`). Both only ever spare more, never
  reap more. TEST-022 extended (RED-proofed against the pre-change parser). This is
  the root-cause fix SPEC-0083 AC-04 tracks; its closure stays CI-authoritative
  (Review-By 2026-08-15) — the flake must stay gone across subsequent PRs.

## [v2026.07.26] — feat: RFC-0012 Phase 2c / Slice C — review-mode GitHub upsert (CHANGE feedback-upsert-review / SPEC spec-feedback-upsert-review)

- The first network slice, approval-gated. New `/aai-feedback-upsert` +
  `.aai/scripts/aai-feedback-upsert.mjs` turns the triage report's
  `review_candidate` clusters into transmit-redacted, deduplicated, budget-checked
  GitHub issue drafts. **A plain run writes NOTHING to GitHub** — it prepares
  drafts to `docs/ai/friction/pending-issues/` and prints the exact command.
- A GitHub issue is filed ONLY via an explicit human `--publish <fp> --confirm`,
  which re-runs the transmit redaction + budget check immediately before the write
  — the single mutating `gh` call site. `auto` is refused (locked); `local`
  prepares nothing.
- Transmit-pass redaction reuses `.aai/scripts/lib/aai-redact.mjs` (the second half
  of RFC-0013's double redaction); dedup via a `<!-- aai-friction:<fp> -->` marker;
  budget `max_new_issues_per_7d` (default 3, local ledger); pinned `destination`
  repo. The engine holds no token — it shells to an authenticated `gh`; missing gh
  degrades to prepare-nothing. Tests mock `gh` (no real network call).

## [v2026.07.26] — feat: RFC-0012 Phase 2 / Slice B — offline friction triage (CHANGE-0048 / SPEC-0081)

- The offline triage core, now that schema v2 gives it real signal. New
  `/aai-feedback-triage` + `.aai/scripts/aai-feedback-triage.mjs`: reads the local
  spool, applies hard gates (schema, AAI-ownership taxonomy, sanitization), scores
  each observation from its v2 structured signals (impact + confidence +
  reproducible) with a v1 recurrence fallback, clusters by fingerprint, and writes
  a LOCAL triage report — offline, no GitHub token, no network, no issue writes.
- Per cluster the report records `failure_class`, `recurrence`, a composite
  `score`, a `decision` (`review_candidate` at/above the configured threshold, else
  `retain`), and `auto_publishable` — **always `false`** in this slice (auto is
  locked until a later slice). `review`/`auto` config modes are parsed but have no
  network effect here; config is fail-closed to `local`.
- Adds a `triage` section to `.aai/feedback.yaml`, a thin
  `.aai/SKILL_FEEDBACK_TRIAGE.prompt.md` wrapper, PROFILES.yaml classification,
  and a prompt-diet ledger true-up. The review-mode upsert that consumes this
  report is the next slice (Slice C).

## [v2026.07.26] — feat: RFC-0013 Slice A — friction schema v2 + hard redactor (CHANGE-0047 / SPEC-0080)

- First code slice of RFC-0013: extends the offline capture CLI to persist
  **schema v2 structured signal fields** and adds the **hard, fail-closed
  redactor** for the opt-in `summary`. Unblocks meaningful triage (Phase 2)
  while keeping the default record prose-free.
- `.aai/scripts/aai-friction.mjs`: accepts `schema_version` 1 or 2 (v1 records
  stay byte-identical). For v2 it persists `reproducible` (bool), `impact`,
  `confidence`, `workaround` (enums), and `evidence_ref` (a shape-restricted safe
  pointer — repo-relative `docs/…` path or AAI doc id; URLs/abs paths/free text
  rejected). All leak-free by construction and never redacted.
- `.aai/scripts/lib/aai-redact.mjs` (new): a pure, deny-by-default, fail-closed
  redactor. The opt-in free-text `summary` (schema v2, off by default via
  `.aai/feedback.yaml` `capture.summary_enabled`) is persisted only if the
  redactor certifies it clean; any secret/path/identity/host/ip/token/long-digit/
  control/over-length match DROPS the field (never kept class-redacted in the
  capture pass), recording `redaction_status: capture_dropped_fields`. This is
  the capture half of RFC-0013's double redaction; the transmit pass reuses it.
- `.aai/feedback.yaml` (new, minimal): `capture.summary_enabled: false` default.
  Companion: both new `.aai/**` files classified in PROFILES.yaml.

## [v2026.07.26] — feat: RFC-0012 Phase 1 — local shadow-mode friction capture wiring (CHANGE-0046 / SPEC-0079)

- Second implementation slice of RFC-0012 (shadow mode): wires the dormant
  Phase-0 capture CLI into the skill surface as ONE canonical seam, inherited by
  every universal skill via the shared guide — capture-only, no triage, no
  upstream, no network (all Phase 2+ still deferred).
- Adds a "Skill wiring (shadow capture)" section to `.aai/system/FRICTION_PROTOCOL.md`
  (when/how to record, by reference to the taxonomy; the offline
  `node .aai/scripts/aai-friction.mjs record --input <path|->` command; and the
  shadow best-effort / never-mask / swallow contract) and ONE thin inheriting
  pointer in `.aai/AGENTS.md` (`### Friction capture (shadow)`) — the protocol
  body is never duplicated per prompt (DRY).
- Enforced by a new skill-suite guard `tests/skills/test-aai-friction-wiring.sh`
  (7 tests) with a negative control proving the guard fails when either side of
  the seam is removed, and an end-to-end test crossing the prose→CLI seam.
- Companion prompt-diet ledger true-up: +488 B AGENTS.md pointer credited
  (TEST-012 checkpoint 20358 → 20846, headroom 488/2048). No new `.aai/**` file,
  so PROFILES.yaml is unaffected.
- Shadow observation window (>= 2 weeks) and Phase 2 (review mode + threshold
  calibration) remain tracked against RFC-0012 — this slice delivers only the
  code that enables shadow capture.

## [v2026.07.26] — feat: RFC-0012 Phase 0 — offline friction capture foundation (CHANGE-0045 / SPEC-0078)

- First implementation slice of the accepted RFC-0012 (AAI self-improvement /
  friction feedback loop): the OFFLINE local-capture foundation. Everything
  downstream of capture (triage/upsert, the maintainer skill, any GitHub/network
  write, `.aai/feedback.yaml` modes, budgets) is DEFERRED to later phases.
- Adds `.aai/system/FRICTION_PROTOCOL.md` (the canonical contract: failure-class
  taxonomy + exclusions, versioned observation schema v1, the D6 field allowlist,
  the v1 deterministic fingerprint, and the redaction/atomic-append policy) and a
  dependency-free `.aai/scripts/aai-friction.mjs record` CLI that writes one JSONL
  line per observation to a gitignored project-local spool (`docs/ai/friction/`).
  Node stdlib only; no npm; cross-platform.
- Privacy by construction (RFC-0012 D6): the persisted record is built by copying
  ONLY the 8 allowlisted keys (OS family, AAI pin, Node major, skill id + phase,
  failure class, fingerprint) into a fresh object — a DENY-BY-DEFAULT allowlist,
  not a denylist — so forbidden identity fields (hostnames, absolute paths, repo
  remotes, usernames, project ids) and any novel caller key are structurally
  dropped, and the derived fields use REAL local values (a caller cannot forge
  them). Capture performs NO network I/O and holds NO token. Both properties are
  skill-suite-enforced.
- Concurrency + integrity: appends via `appendFileSync` (O_APPEND) so parallel
  agents' captures don't lose lines; the atomic-append guarantee is made true by
  construction with 128-char caps on the free identifier fields plus an
  unconditional pre-append guard that rejects any serialized line reaching
  PIPE_BUF (4096 B). 19 skill-suite tests incl. a 20/30-way concurrent-writer
  test. Ceremony L2, no protected path, no prompt-corpus edit; the two new
  `.aai/**` files are classified in PROFILES.yaml.

## [v2026.07.24] — fix: test-canon TEST-006 asserts on phase2's drift report, not a first-file proxy (ISSUE-0031 / SPEC-0077)

- `test-aai-test-canon.sh` TEST-006 flaked on Ubuntu CI (`Phase 2 silently
  overwrote canonical tests despite drift`) on unrelated PRs; it does not
  reproduce locally (0/40 under load). It derived pass/fail from
  `sha256sum tests/canonical/* | head -c 40` before/after a post-drift Phase 2 —
  the first 40 chars of the FIRST canonical file's hash only, ignoring every other
  file and conflating "any canonical byte changed" with "the DRIFTED domain was
  overwritten" (Phase 2 legitimately rewrites the non-drifted domains every run).
  The canonical render is deterministic (no timestamp), so a spurious CI-load diff
  was reported as a phase2 data-loss bug the local model never exhibits.
- Rewrote TEST-006's assertion (test-only — the phase2 comparator in
  `test-canon-core.mjs` is UNCHANGED; no race was proven): it now asserts on Phase
  2's OWN authoritative report (`DRIFT (changed since synthesis, NOT rewritten): N
  (<domain>)` names the drifted domain), isolates the DRIFTED domain's canonical
  file and checks it byte-identical before/after (separate from the rewritten
  non-drifted domains), replaces `head -c 40` with a complete order-stable digest
  that dumps which file changed on mismatch, and pins a discriminating `--resync`
  case (which DOES change the drifted file + reports `Re-synced`). A mutation test
  proves the isolation assertion still fails on a genuine un-flagged overwrite —
  the de-flake does not weaken the test.
- HONEST SCOPE: does NOT claim to fix the underlying (non-reproducible) mechanism —
  de-flakes by attribution + complete measurement + instrumentation. CI is the sole
  authoritative validator; Spec-AC-06 (repeated green CI) is deferred (Review-By
  2026-08-10). Same family as the TEST-018 reaper attribution fix (SPEC-0076).
  Ceremony L1, no protected path, test-canon core untouched.

## [v2026.07.24] — fix: TEST-018 spare-fresh attributes the kill to the reaper (ISSUE-0030 / SPEC-0076)

- `test-aai-run-tests.sh` TEST-018 spare-fresh direction flaked on Ubuntu CI
  (`legacy MIN_AGE=60 must still spare the fresh match (reaper output: reaped: 1)`)
  and recurred AFTER both prior fixes — PR #123 (split-direction margins) and
  PR #128 (per-case workspace isolation). The failure is not derivable from the
  local model: legacy mode reaps iff `etime >= 60`, the fresh proc is ~0s old, and
  a 180-iteration load repro on macOS produced 0/180. The test blamed the reaper
  from a pure liveness proxy (`! alive fresh_pid`), but the reaper only reported a
  COUNT — so a fresh proc killed by ANY cause (a Linux `ps etime` read-race inside
  the reaper, an unrelated runner process it matched, external interference) was
  mis-attributed to a reaper spare-failure.
- The reaper now prints an ADDITIVE `reaped pids: <list>` line (echoing the pids it
  already decided to reap — its epoch/legacy DECISION is byte-behaviour-identical;
  TEST-006/013/015/016/017 unchanged-green, diff has zero removed/modified lines).
  TEST-018 spare-fresh now asserts `fresh_pid` is NOT in that list — attributable,
  immune to an external kill of fresh_pid — and dumps the `ps` snapshot + parsed
  etimes on any `reaped > 0`, so a recurrence in CI is captured with evidence
  instead of a bare `reaped: 1`.
- HONEST SCOPE: this does NOT claim to fix the underlying (non-reproducible)
  mechanism — it de-flakes by ATTRIBUTION and instruments for evidence. CI (Ubuntu,
  under load) is the sole authoritative validator; Spec-AC-06 (repeated green CI)
  is deferred (Review-By 2026-08-10). No margin widened, no retry added. Ceremony
  L1, no protected path (reaper decision logic untouched).

## [v2026.07.24] — fix: metrics-flush can retire a stranded non-work-item entry (ISSUE-0029 / SPEC-0075)

- `metrics-flush.mjs` had exactly two dispositions per `metrics.work_items` entry:
  flush (truth-gated) or SKIP. A post-merge review mis-recorded as a work item
  (`pr-67-post-merge-review`, a fable-5 dual-verdict review of PR #67) satisfies
  NEITHER flush predicate — no `last_validation` PASS names it, no committed
  `work_item_closed` event — so it printed a misleading `SKIP` on every flush
  forever, with no cleanup path, training operators to ignore SKIP.
- Added a fail-closed `--retire <ref> [--reason "..."]` mode: it REFUSES (no
  mutation) any ref that would flush by EITHER existing predicate — reusing those
  exact predicates so it can only over-refuse, never bypass the truth-gate — and
  refuses a ref absent from `metrics.work_items`. On a genuinely-stranded ref it
  appends a durable `metric_retired` audit event to `EVENTS.jsonl` (carrying the
  reason + a compact `discarded_runs` summary so the telemetry is preserved, not
  dropped) BEFORE removing the STATE entry (ledger-before-STATE, same
  refusal/rollback shape as flush). `--dry-run` reports the plan without writing
  and still refuses a flushable ref; the default no-`--retire` path is
  byte-unchanged. Documented in the script's own `--help`, NOT in
  `METRICS_FLUSH.prompt.md` (SPEC-0054 invariant).
- Dogfooded: retired `pr-67-post-merge-review` in this PR — the standing SKIP is
  gone and the `metric_retired` record preserves the discarded review's telemetry.
  Covered by TEST-001..008 in `test-aai-metrics.sh` incl. a 5-vector truth-gate
  bypass hunt. Ceremony L1, no protected path.

## [v2026.07.24] — fix: branch-guard passes recognized non-work-item branches (ISSUE-0028 / SPEC-0074, closes #135)

- `branch-guard.mjs` (the SKILL_PR "0. BRANCH HYGIENE" precondition, shipped in
  SPEC-0070) matched the current branch against `current_focus.ref_id` and assumed
  EVERY branch belongs to a work item. Branches that legitimately do not —
  `chore/*` (telemetry/cleanup), `release/v*` (the `/aai-release` cut), `docs/*` —
  hit the ref_id-mismatch check and exited 3 (or 4 on a cleared focus), so the
  precondition blocked them. Hit live committing post-merge telemetry on
  `chore/metrics-flush-telemetry` (PR #132).
- Added a closed, path-segment PREFIX allowlist (`chore/`, `release/`, `docs/`),
  checked AFTER the base-branch guard and BEFORE the ref_id checks: a matching
  branch exits 0 with a distinct "recognized non-work-item branch" message (no
  remediation line). The base check still fires first (a chore is never committed
  straight to `main`), and the #129 anti-drift guarantee is untouched — a
  work-item-type branch (`feat/`/`fix/`) whose name lacks the current ref_id still
  exits 3. Matching is a path-segment prefix (`startsWith('chore/')`), not a
  substring, so `documentation-foo`/`choreography/x`/`release-notes` do NOT leak
  through. STATE handling splits Tier A (unreadable/unparseable -> still exit 4,
  the allowlist never rescues a broken STATE) from Tier B (readable, empty ref_id
  -> allowlisted branch passes). Covered by TEST-009..012 in
  `test-aai-branch-guard.sh` (full suite 42/42 on CI). Ceremony L1, no protected
  path. Closes GitHub #135.

## [v2026.07.24] — fix: docs-audit false-open now reads METRICS + orders its signals (ISSUE-0027 / SPEC-0073, closes #133 #134)

- `docs-audit-core.mjs` `falseOpenEvidence()` decided drift from four evidence
  arms, all pure existence checks with no time ordering. Two reported defects, same
  function, opposite directions: (#133) it never read `docs/ai/METRICS.jsonl`, so a
  flushed intake doc — whose AC table lives in its spec and whose delivery commits
  name the spec, not the intake — matched no arm and sat "open" forever
  (downstream: 18 of 19 flushed docs invisible); (#134) because the arms were
  existence-only, delivery evidence was permanent, so a legitimately reopened doc
  (`done -> implementing`) still read as false-open and reddened the required
  `test-aai-docs-audit.sh` CI check.
- Added a fifth **METRICS arm** (`readMetricsFlushes()`: reads the JSONL ledger,
  skips the `#` header and unparseable lines, never throws; a flush whose `ref_id`
  matches `doc.id`/`doc.fileId` is delivery evidence) and a **supersession** rule:
  the latest `doc_lifecycle` transition to an open status suppresses the false-open
  verdict only when it is provably newer than delivery.
- Correctness took three review rounds and converged on one principle. Supersession
  must compare the reopen against `deliveryTs` = the MAX over EVERY dateable arm —
  `work_item_closed`/`ac_evidence` event ts, delivery-commit committer dates
  (`git show %cI`, normalized to UTC Z, fail-closed), AND the METRICS flush date —
  and it supersedes ONLY when `deliveryTs` is non-empty and strictly older than the
  reopen. The earlier "supersede when delivery time is unknown" fallback was
  backwards for a governance audit and blinded it for commit-only and
  AC-table-only docs; it is now fail-closed (unknown delivery time -> keep
  flagging). Covered by 12 synthetic sub-cases (a-k + a same-day boundary) in
  `test-aai-docs-audit.sh`; the real corpus proves nothing here (0 open docs), so
  every case builds its own fixture. Ceremony L1, no protected path touched.
  Closes GitHub #133 and #134.

## [v2026.07.24] — fix: move TEST-017 off the reaper's epoch ambiguity boundary (ISSUE-0026 / SPEC-0072)

- `tests/skills/test-aai-run-tests.sh` TEST-017 flaked intermittently on CI
  (`epoch mode failed to reap a genuine pre-step survivor … reaped: 0`), reddening
  unrelated PRs (hit on #129, whose diff never touches the reaper).
- Root cause was NOT a reaper defect: the reaper reaps iff
  `start_epoch < STEP_START - GRACE` with `GRACE=2` (documented as 1s `etime`
  truncation + 1s snapshot skew), and `start_epoch = SNAP_NOW - floor(etime)` can
  read up to ~1s LATER than the true start. TEST-017 gave the survivor a nominal
  **3s** pre-step gap — exactly `GRACE(2) + 1s truncation`, the minimum reapable
  gap with **zero slack** — so the outcome hinged on sub-second phase alignment and
  CI load flipped it. The test was asserting INSIDE the contract's resolution limit.
- Widened `test_017`'s gap to 6s with the arithmetic spelled out and an explicit
  anti-tuning note, and added **`test_021`**, which pins the spare/reap boundary
  DETERMINISTICALLY via an injected `AAI_REAP_STEP_START_EPOCH` (SPARE at
  `ref+GRACE`, REAP at `ref+GRACE+2`) — the property is now proven by arithmetic
  instead of wall-clock racing. Offsets were empirically confirmed against the real
  reaper (20 samples: k=0 SPARE 5/5, k≥1 REAP 5/5).
- **`.aai/scripts/aai-reap-tests.sh` is byte-unchanged** — `GRACE` stays 2.
  Raising it was explicitly rejected: GRACE is the truncation/skew budget, and
  widening it would make the reaper spare genuinely-leaked processes. No
  retry/loop-until-pass either — the boundary is removed, not masked. Cost: +10.2s
  suite runtime. Ceremony L1, no protected path touched.

## [v2026.07.24] — fix: Planning surfaces companion obligations (prompt-diet ledger + PROFILES) (ISSUE-0025 / SPEC-0071)

- Two repo invariants were enforced only at the CI trailing edge, so a scope that
  looked "done" at planning time shipped incomplete and reddened CI: (1) any edit
  that grows the prompt corpus (`.aai/*.prompt.md`, `.aai/AGENTS.md`) needs a
  `JUSTIFIED_ADDITIONS` true-up in `tests/skills/lib/prompt-diet-ledger.sh` or the
  byte-floor test cascades through half the suite; (2) any new `.aai/**` file needs
  a `.aai/system/PROFILES.yaml` classification or the layer-profiles manifest gate
  (and `aai-release` TEST-020) fails. Both were tripped repeatedly (three PRs in
  one session); rule (1) was already definition-of-done in `LEARNED.md` but lived
  nowhere the planner actually reads.
- Added a closed, two-entry **"3a) COMPANION OBLIGATIONS CHECK"** to
  `.aai/PLANNING.prompt.md`: each trigger → its required companion → the concrete
  file to edit, so the planner folds the companion into the spec's scope BEFORE
  freezing. It is a planner-facing checklist, not an auto-detection script.
- Self-demonstrating: because the change edits `.aai/PLANNING.prompt.md`, its own
  scope includes the prompt-diet ledger true-up (566 B measured, credited at 0 B
  headroom; TEST-012 checkpoint 19792 → 20358) — the fix obeys the rule it
  introduces. Verified by `tests/skills/test-aai-hygiene-pack.sh`
  (`test_070_companion_obligations`) + the byte-floor/manifest suites green on
  macOS + Linux CI. Ceremony L1, no protected path touched. Propagates downstream
  via `/aai-update`.

## [v2026.07.24] — fix: enforce one dedicated git branch per work item (ISSUE-0024 / SPEC-0070)

- The loop had NO deterministic step that creates or verifies a per-work-item
  branch on the INLINE strategy (the common L0-L2 path): `SKILL_PR` step 5 pushed
  *"the current branch"* whatever it was — branch creation existed only in
  `SKILL_WORKTREE` (the L3 path) and `AGENTS.md` gave no branch guidance at all.
  A downstream agent consequently piled successive work items onto one long-lived,
  misleadingly-named branch (`feat/change-158-…`) with nothing to catch that the
  branch did not correspond to the current `current_focus.ref_id`.
- Added `.aai/scripts/branch-guard.mjs` — a READ-ONLY guard (imports the same
  `lib/state-core` helpers `orchestration-dispatch.mjs` uses; never writes STATE)
  that FAILS CLOSED with a closed exit-code set: 0 pass; 1 on the base branch;
  2 detached HEAD; 3 branch name does not map to `current_focus.ref_id`; 4
  config-error (STATE/ref unresolvable — defaults closed). Every non-zero exit
  prints a copy-pasteable `git checkout -b <type>/<ref-id> origin/<base>`
  remediation; `--suggest` prints the canonical branch name for the current ref.
- Wired it as an additive **"0. BRANCH HYGIENE"** precondition in
  `.aai/SKILL_PR.prompt.md` (runs the guard, STOPS before any push on failure) and
  documented the one-branch-per-work-item rule in `.aai/AGENTS.md`. Fail-closed by
  design: it never rewrites history or force-pushes a mis-branched commit — it
  stops and tells the operator to re-branch. Covered by
  `tests/skills/test-aai-branch-guard.sh` (8 tests, all fail classes + `--suggest`,
  green on macOS + Linux CI).
- Design note: kept at ceremony **L1** by living entirely in a NEW non-protected
  script + prompt + docs — no `protected_paths_l3` file touched (no forced L3
  worktree). Propagates to every downstream project via `/aai-update`.

## [v2026.07.24] — fix: TEST-018 fresh per-case workspace removes residual reaper flake (ISSUE-0023 / SPEC-0069)

- `tests/skills/test-aai-run-tests.sh` TEST-018 (reaper legacy fail-safe) still
  flaked intermittently on CI **after** the SPEC-0064 split-direction margin fix
  (PR #123) — it blocked the release rollup PR #127 and other merges. Root cause of
  the RESIDUAL flake was NOT the margins: all six invalid-epoch cases
  (UNSET/EMPTY/abc/-5/0/future) shared **one** workspace `$ws` (a single `mktemp -d`
  above the `for invalid` loop). The reaper matches by `AAI_REAP_WORKSPACE`, so a
  `spare-fresh` reap in a later case could match/reap a process leaked from an
  earlier case's `reap-old` direction → the observed "must still spare the fresh
  match (reaper output: reaped: 1)".
- Fix is **state isolation, not another widened margin**: moved the `mktemp -d`
  workspace **inside** the loop (fresh `$ws` per case, so the reaper can only ever
  match that case's own two procs) and made teardown kill **both** `old_pid` and
  `fresh_pid` every iteration (previously only the fresh one), so a `reap-old` that
  missed under load cannot leak into a later case. The split-direction margins
  (MIN_AGE=1 reap-old / 60 spare-fresh) are **preserved unchanged**.
- **Test-only change**: the production reaper `.aai/scripts/aai-reap-tests.sh` is
  untouched (its epoch guard is correct and deterministically covered by
  TEST-006/016/017). Honest note: the flake is load-related and reproduces only
  under Linux CI — verified green on `skill-suite` across **two** runs at the same
  HEAD, the load-authoritative environment; the fix removes the shared-state
  MECHANISM rather than out-margining the race.

## [v2026.07.22] — feat: metrics-flush `--sweep` clears stranded completed refs (ISSUE-0022 / SPEC-0068)

- `metrics-flush` moved only the ref named by the transient `last_validation`
  singleton to the committed `METRICS.jsonl`, so a completed item that is not the
  CURRENT validation ref **strands** in `STATE.metrics.work_items` and never
  reaches the ledger the dashboard reads. Reported downstream (19 stranded);
  confirmed here (12 `done` items + `pr-67` SKIPPED on every tick this session).
- Added opt-in `--sweep` (default flush **byte-unchanged**): flushes every
  stranded entry whose ref carries **durable completion provenance** — a committed
  work-item close event in `docs/ai/EVENTS.jsonl` (the record `close-work-item.mjs`
  stamps only after its self-verify audit) **AND** `active_work_items` status
  `done`. **STRICT / fail-closed:** a `done`-without-close ref is reported, never
  flushed — the truth-scoring guarantee is preserved, re-anchored on durable proof
  instead of the transient singleton. `--sweep --ref <id>` targets one ref.
  EVENTS.jsonl is read-only; idempotent; reuses the existing integrity
  refusal / rollback / ledger-before-STATE ordering.
- Design note: deliberately kept ENTIRELY in `metrics-flush.mjs` (no STATE schema
  field → no `state.mjs` → no forced L3 worktree, the gate this class of fix keeps
  hitting) by using durable proof that already exists rather than a new field.

## [v2026.07.22] — fix: aai-release.ps1 native git/gh guarded against stderr-as-error on Windows PS 5.1 (ISSUE-0021 / SPEC-0067)

- `aai-release.ps1` ran `git push` (and `gh release create`) unguarded under
  `$ErrorActionPreference='Stop'`. On **Windows PowerShell 5.1**, `git push`'s
  normal `To <remote>…` **stderr** progress is promoted to a terminating
  `NativeCommandError`, so `/aai-release --confirm` aborted **after** the local
  commit+tag even though the push succeeded — a half-done release. (Same class as
  a downstream `aai-update.ps1` `git clone` report; that one was already guarded on
  `main`, their copy was stale.)
- Added `Invoke-NativeChecked`: localizes `$ErrorActionPreference='Continue'`, runs
  `& exe args 2>&1`, captures `$LASTEXITCODE`, returns on 0 (never throws on
  success-stderr), and **throws WITH the captured stderr on non-zero exit** —
  diagnostics-preserving on purpose (not a blanket `*> $null`, which would hide a
  real rejected/auth/network failure on an outward-facing publish). Routed the
  cut-path `add`/`commit`/`tag`/`push`/`push-tag`/`gh release` through it.
- Honest limit: the defect is Windows-PS-5.1-specific; pwsh 7 (CI's runtime) does
  not reproduce it and CI only parse-checks 5.1. The Pester tests prove the
  helper's logic; the actual 5.1 runtime fix is covered by a documented manual
  smoke, not CI.

## [v2026.07.22] — fix: HITL answers now reach the STATE field they gate (ISSUE-0020 / SPEC-0066)

- **Reported from a downstream AAI deployment, reproduced twice here.** Resolving a
  human-in-the-loop block was a **no-op for the loop**: `SKILL_HITL` was forbidden
  from writing anything but `human_input`, while dispatch **rule 8** gates on
  `worktree.user_decision`. An answered worktree question therefore stayed
  `undecided` — the question re-fired and the anti-stagnation guard halted the loop.
  The decision *looked* recorded (decision artifact + `decisions.jsonl`); only the
  loop's non-progress revealed it.
- Fix (prompt-only, deliberately avoiding a `protected_paths_l3` `state.mjs` schema
  change that would have forced L3 — whose mandatory-worktree rule would route this
  fix through the very gate it repairs):
  - `SKILL_HITL` gained an explicit **9-row trigger→target mapping** applied via the
    EXISTING typed `state.mjs` setters (`[HITL-7]` → `set-worktree --user-decision`,
    `[HITL-8]` → `set-code-review --scope`, `[HITL-9]` → `set-code-review --status`).
    `[HITL-6]` maps to `none` **deliberately** — `last_validation` has no waiver enum,
    so forcing `pass` would forge evidence.
  - The guardrail is **narrowed, not deleted**: `human_input` plus the ONE declared
    target field, via the typed CLI — nothing else.
  - **Write ordering:** the target setter runs BEFORE clearing `human_input`, so a
    crash leaves the block re-askable instead of silently losing the decision.
  - **Fail-closed:** free-text answers normalize to the setter enum; unmappable
    answers never guess (scoped to enum targets, so the no-gate triggers still resolve).
  - `ORCHESTRATION_HITL` stamps `[HITL-<n>]` into `blocking_reason` so the target is
    unambiguous rather than inferred.
- New `tests/skills/test-aai-hitl-propagation.sh` (15 tests) including a **seam test**
  that extracts the `[HITL-7]` command from the prompt, runs it against a fixture
  STATE, re-dispatches, and asserts rule 8 stops firing.

## [v2026.07.22] — fix: GNU-first `stat` for mtime in test-aai-test-canon.sh (ISSUE-0019 / SPEC-0065)

- `tests/skills/test-aai-test-canon.sh` read file mtimes at four sites via
  `stat -f %m … || stat -c %Y …` — the RC4 bug class: on GNU/Linux `stat -f`
  succeeds (it means `--file-system`), so the `stat -c` fallback never ran and the
  suite read a wrong value on the Linux runner. Swapped to GNU-first
  `stat -c %Y … || stat -f %m …`, matching the already-shipped
  `tests/skills/test-aai-update.sh`. Behavior-preserving on macOS. This finishes
  cleaning the RC4 class repo-wide; it is correctness hygiene and does NOT claim to
  fix the (separate, still-undiagnosed) intermittent test-canon flake.

## [v2026.07.22] — fix: deterministic reaper age guard — remove aai-run-tests CI flake (ISSUE-0018 / SPEC-0064)

- The test-process reaper (`.aai/scripts/aai-reap-tests.sh`) decided
  fresh-sibling-vs-survivor by comparing an overhead-inflated `ps etime` against a
  FIXED `AAI_REAP_MIN_AGE_SECS`, so on a loaded Linux CI runner a genuinely-fresh
  sibling could be sampled past the constant and wrongly reaped — flaking the
  `aai-run-tests` suite (a required check that blocked PR #118/#119). The prior
  2s→5s margin widen (CHANGE-0043) only lowered the probability.
- Fix: a **step-start-epoch-relative** decision that is invariant to reaper
  overhead — capture `SNAP_NOW=$(date +%s)` at the `ps` snapshot instant, compute
  `start_epoch = SNAP_NOW − etime`, and reap iff `start_epoch < STEP_START − GRACE`
  (both terms move together, so overhead cancels). `AAI_REAP_STEP_START_EPOCH`
  (valid: digits, >0, ≤ now) + `AAI_REAP_GRACE_SECS` (default 2); unset/invalid/
  future **fails safe to the exact legacy `MIN_AGE` behavior** — never a global
  kill, and Guards 1 (token) & 2 (workspace) are untouched.
- Producer wiring documented in `SKILL_LOOP` / `VALIDATION` (the step owner
  captures the epoch); PowerShell twin gains `-StepStart` contract parity. Portable
  (`ps etime` + `date +%s` only). RED-proofed: the old reaper flips spare→reap
  under an injected 7s delay; the new one is delay-invariant. Verified by two
  consecutive green Ubuntu `skill-suite` CI runs.

## [v2026.07.20] — feat: portable `/aai-release` skill — deterministic release-cut engine (CHANGE-0044 / SPEC-0063)

- Added `.aai/scripts/aai-release.{sh,ps1}` — a deterministic release-cut engine
  behind the new `/aai-release` skill (`.aai/SKILL_RELEASE.prompt.md` +
  `.claude/.codex/.gemini` wrappers). Rolls the root `CHANGELOG.md`'s
  `[unreleased]` blocks into a versioned section (line-surgical, idempotent,
  content byte-preserved), commits `chore(release): <version>` staging only
  `CHANGELOG.md`, creates an annotated git tag, publishes a GitHub release with
  notes derived from that same rolled section (SEAM-1: single source of truth),
  and pushes — behind an operator gate (`--confirm`/`--yes`) with a safe
  default plan-only mode (bare invocation and `--dry-run` behave identically:
  zero writes, exit 0).
- Fail-closed precondition matrix (zero writes on refusal): dirty working
  tree; missing/empty/malformed `[unreleased]` region; an existing tag for the
  resolved version; `gh` absent/unauthenticated on the publish path only (the
  plan path works fully offline). Version resolves from `--version <v>`
  verbatim (any scheme, incl. SemVer) or defaults to CalVer `vYYYY.MM.DD`
  (pinnable via `AAI_RELEASE_DATE` for deterministic tests/CI). A `--no-remote`
  flag / `AAI_RELEASE_NO_REMOTE=1` env twin skips `git push` + `gh release
  create` for local-only cuts and test safety.
- Generic by construction — the only inputs are the repo root, its
  `CHANGELOG.md`, and its git/`gh` remote, so it runs identically releasing AAI
  itself or a downstream project that has the AAI layer deployed.
- `tests/skills/test-aai-release.sh` (21 tests) exercises the rollup transform,
  the precondition matrix, the remote seam (stubbed `gh` + local `file://`
  bare remote — never a real publish/push), and portability, entirely in
  throwaway scratch repos.

## [v2026.07.20] — fix: make the skill test suites pass on the Linux CI runner (CHANGE-0043 / SPEC-0062)

- The new `skill-suite` CI gate (CHANGE-0042) was red on Ubuntu while every suite
  passed on macOS. Root-cause analysis (enabled by making `test-framework.sh`
  always dump failing-suite tails, not only under `--verbose`) reduced ~15
  failing suites to four causes, fixed here so the gate is green (39/39, 100%)
  and can be enforced:
  - **RC2 (BSD/GNU `mktemp`)** — `mktemp -t <bare-prefix>` errors "too few X's"
    on GNU; switched to a full `…​.XXXXXX` template (identical on both). This one
    line unblocked seven suites that run prompt-diet as a sub-check.
  - **RC1 (gitignored runtime files absent on a fresh checkout)** —
    `docs/ai/STATE.yaml` and a tdd fixture log are gitignored (per-dev) so they
    do not exist on CI; the suites that touched them now self-seed / soft-skip
    when absent (orchestration-mode, orchestration-dispatch, tdd-evidence).
  - **RC3 (`--base-ref main` on a detached checkout)** — the suites' own temp
    repos now `git init -b main` so the allocator's base ref resolves.
  - **RC4 (BSD/GNU `stat`)** — `stat -f` succeeds on GNU as `--file-system`
    (wrong data); try `stat -c` first, `stat -f` fallback.
  - **aai-run-tests reaper** — a CI-only timing race (not an `etime`-format bug);
    widened the age margins for runner-jitter headroom.
- `test-framework.sh` now always surfaces a failing suite's output tail, so a CI
  log alone explains a failure (previously diagnosable only with `--verbose`).

## [v2026.07.20] — fix: three hidden test-infra reds + gate the skill suite in CI (CHANGE-0042 / SPEC-0061)

- A serialized full-suite run (honoring each suite's shebang, not forced `sh`)
  surfaced three real reds on `main` that had accumulated invisibly because the
  skill test suites were not run in CI:
  - **`test-aai-layer-profiles`** — `.aai/system/PROFILES.yaml` did not classify
    six vendored files (`close-work-item.mjs`, `reconcile-telemetry.mjs`,
    `secrets-preflight.mjs`, `tdd-evidence-check.mjs`, `aai-reap-tests.ps1`,
    `aai-run-tests.ps1`); all six added to `core`.
  - **`test-aai-worktree`** — a `set -o pipefail` + `git log --oneline | grep -q`
    SIGPIPE false-failure (grep -q closes the pipe on the newest-commit match,
    `git log` gets SIGPIPE 141, pipefail propagates it, `if !` inverts to a false
    FAIL). Fixed by capturing `git log` to a variable first; both isolation
    assertions stay meaningful.
  - **`test-self-hosting-smoke`** — `aai-sync.sh` (and its companion
    `validate-skills.sh`, both invoked directly by the smoke) were committed
    non-executable (100644); restored to 100755.
- **Structural prevention:** added `.github/workflows/skill-suite.yml` — runs the
  skill suite on push/PR honoring each suite's shebang and failing the job on any
  red suite, with the slow self-hosting smoke in a separate timeboxed job. This
  closes the CI gap that let these reds (and the earlier verify-gate red) ship
  unseen.

## [v2026.07.20] — fix: unify the two prompt-diet byte floors into a shared ledger (ISSUE-0017 / SPEC-0060)

- Fixed a real red on `main`: `tests/skills/test-aai-verify-gate.sh` TEST-006
  failed (net reduction 20455 < 28672) because it applied the same
  `BASELINE_PROMPT_BYTES`/`REQUIRED_REDUCTION_BYTES` as
  `tests/skills/test-aai-prompt-diet.sh` TEST-010 but **without** the
  `JUSTIFIED_GROWTH_BYTES` credit (=9239) that TEST-010 gained during this
  session's ledger true-ups (CHANGE-0038/0039/0040) — the credited prompt
  growth double-counted as a floor violation in the second copy.
- Extracted the diet-floor constants, the `JUSTIFIED_ADDITIONS` ledger (3
  entries, sum 9239, verbatim), and the two pure helpers into a single
  sourceable `tests/skills/lib/prompt-diet-ledger.sh`; both suites now `source`
  it, so the two floors can never drift apart again — the structural fix for the
  recurring "two copies of one gate, only one maintained" pattern
  (docs/knowledge/LEARNED.md, DEBT-0002).
- `test-aai-verify-gate.sh` TEST-006 now uses the credited formula
  (`29694 >= 28672`, headroom 1022/2048); `test-aai-prompt-diet.sh`
  TEST-010/012/013 stay green (ledger sum unchanged); the third consumer
  `test-aai-ceremony-levels.sh` stays green. Test-infra only; no runtime change.

## [v2026.07.20] — docs: user-facing docs for the workflow-hardening + collision-guard changes (CHANGE-0041)

- `docs/USER_GUIDE.md` now documents five previously-undocumented user-visible
  features shipped this session, each described against the actual shipped
  behavior:
  - **Deterministic close ceremony** (`close-work-item.mjs`, CHANGE-0037 /
    SPEC-0053) — resolve-by-slug, status flip, `links` + close-event stamping,
    self-verify against the real docs-audit, byte-exact rollback on drift,
    idempotent, fail-closed on ambiguous/duplicate id; the loop's Validation/PR
    ceremonies run it automatically (no more hand-closing).
  - **Lightweight lane** (`ceremony_level` 0/1, SPEC-0041) — how to declare the
    level and what L0–L3 mean; L0/L1 run a leaner pipeline, L2/L3 (and any
    absent/invalid level, fail-closed) run the full one.
  - **docs-audit `duplicate-doc-id`** (SPEC-0057) — two docs sharing one
    frontmatter id; verdict-only NEEDS-TRIAGE, `--check`/CI exit unchanged; how
    to remediate.
  - **spec-lint `spec-id-shape`** + the **`spec-<slug>` id convention**
    (SPEC-0058) — a spec id must be `spec-<change-slug>` (or legacy `SPEC-NNNN`),
    never a bare slug that collides with its change.
  - **secrets-preflight** (`secrets-preflight.mjs`, SPEC-0045) — the
    `--env` / `--file`+`--key` grammar, the `exists|empty|missing` output, and
    the never-echo guarantee.
- Updated the affected skill descriptions: `aai-pr` (close step), `aai-docs-audit`
  (duplicate-doc-id), `aai-intake` (secrets preflight), `aai-loop` (lightweight
  lane). Docs-only change — no code/behavior change.

## [v2026.07.20] — feat: delta-spec lifecycle — close-time delta merge + provenance drift (CHANGE-0026 / SPEC-0038)

- Final stage of the RFC-0011 delta-spec lifecycle. New `delta-merge.mjs` applies
  a merging spec's `## Deltas` into `docs/canonical/<domain>.md` at PR ceremony:
  ADDED gets the next unused per-domain NNN, MODIFIED replaces the requirement's
  body, REMOVED retires it (a `<!-- RETIRED … -->` tombstone reserves the NNN so
  it is never reused). Line-surgical (untouched lines byte-identical), byte-
  idempotent, all-or-nothing fail-closed (zero writes on any delta violation,
  missing canonical doc, absent MODIFIED/REMOVED id, or ADDED title collision),
  deterministic (no LLM in the write path). Reuses the stage-1/2 parsers as the
  single grammar source.
- docs-audit `--check` gains a provenance drift check: every canonical
  requirement must trace to a merging spec (`untraced-canonical-requirement` /
  `broken-canonical-provenance`); a no-op with no false positives when
  `docs/canonical/` is empty. This is also the gate that resolves the NB-1
  obligation SPEC-0034 promoted.
- The PR ceremony (SKILL_PR) runs delta-merge after number allocation so the
  canonical diff is in the PR and reviewable (the RFC's chosen merge trigger);
  fail-closed STOP on any merge error; documented no-op when a spec has no
  `## Deltas` or the repo has no canonical layer. `docs/canonical/` is empty in
  this repo, so merge + drift are no-ops here — the engine ships fixture-tested
  and ready. Independent validation caught and drove remediation of a tombstone-
  deletion bug (retired-NNN reuse) before this passed; dual-verdict review PASS.

## [v2026.07.20] — feat: delta-spec lifecycle — SPEC `## Deltas` section + shape validation (CHANGE-0025 / SPEC-0037)

- Second stage of the RFC-0011 delta-spec lifecycle (builds on SPEC-0034's
  canonical Requirements contract): a SPEC may carry an optional `## Deltas`
  section declaring `### ADDED REQ-<DOMAIN> — …` (no number; assigned at merge),
  `### MODIFIED REQ-<DOMAIN>-NNN — …`, and `### REMOVED REQ-<DOMAIN>-NNN` blocks
  against named canonical domains. The target domain derives from the id
  (`reqDomainToSlug`, the reversible inverse of `domainToReqDomain`).
- spec-lint validates the section SHAPE only (operation keyword, id grammar per
  op, domain derivability, one-SHALL for ADDED/MODIFIED, empty body for REMOVED,
  no duplicate/conflicting ops) with precise `delta-*` finding codes. A spec with
  no `## Deltas` section is unaffected. One shared reader (`parseDeltasSection` in
  docs-model.mjs) that the close-time merge will reuse; grammar defined once.
  Commented content (the template ships the example commented) parses inert.
- Cross-doc resolution and the actual merge into `docs/canonical/` are the next
  stage. Independent validation PASS; dual-verdict review PASS after remediating
  a phantom-delta trap (template comment stripping), a weak test assertion, and
  a fail-closed consumption contract for the merge consumer.

## [v2026.07.20] — feat: level-aware close gate for L0/L1 lean specs (CHANGE-0024 / SPEC-0036)

- docs-audit's close gate and done-drift check become ceremony-level aware: a
  validly declared ceremony_level 0/1 "lean" spec (a `## Acceptance Criteria`
  table with Spec-AC + Status columns + a `Ceremony justification:` line) can
  now pass `--gate`/`--gate-file` and close CLEAN, instead of being blocked by
  the canonical `## Acceptance Criteria Status` table requirement. L2/absent
  specs keep byte-identical gate reasons and drift verdicts; a garbage
  ceremony_level fails closed to full canonical requirements. Surfaced by the
  first live L1 spec (SPEC-0032), whose own AC table is brought to the
  canonical lean shape here so it is genuinely gate-closeable.
- Silent-drop hardening: the shared lean parser splits rows on a naive `|`, so
  a row whose cell holds a literal pipe (plain or escaped) was dropped and the
  gate could PASS while a declared AC went unchecked. parseLeanAcTable now
  returns `declaredIds` from the same line set it parses; both the close gate
  and the done-drift check reconcile declared-vs-parsed and fail/flag naming
  any unparseable row (immune to indentation — one source of truth, no sibling
  regex to drift). spec-lint accepts the lean shape at L1 in step with the gate.
- Independent validation PASS; dual-verdict review PASS after remediating two
  reviewer-found silent-drop escapes (indented row; drift check not mirroring
  the gate). Regression tests: TEST-001..008 in test-aai-docs-audit.sh.

## [v2026.07.20] — feat: core/extended profiles for the vendored layer (CHANGE-0023 / SPEC-0035)

- aai-sync gains --profile core|extended (default extended = byte-identical
  for existing consumers): core = the workflow engine (orchestration, roles,
  intake, state/docs/gates scripts), extended = everything (dashboards, share,
  decapod, session tooling). PROFILES.yaml classifies 100% of the vendored
  tree (106 core / 41 extended / 147 total; a conformance test fails on any
  unclassified addition). Profile is sticky via an AAI_PIN 'Profile:' line and
  shown by /aai-doctor; layer-drift is profile-agnostic. OpenSpec pattern,
  RES-0001 P3.
- Review caught a real BLOCKING defect: an unquoted prefix-strip glob-
  interpreted the target path, mass-deleting the whole core layer on a target
  whose path contained [ ] * ? (only the pin survived, exit 0). Fixed
  (quoted strip) with a RED-proven bracket-path regression test; two sh↔ps1
  parser-parity drifts (F2/F3, trailing whitespace) fixed in the same pass.

## [v2026.07.20] — feat: delta-spec lifecycle stage 1 — canonical requirements contract (RFC-0011 / SPEC-0034)

- RFC-0011 stage 1 of 3: the canonical layer gains a Requirements contract —
  `### REQ-<DOMAIN>-NNN — <title>` + one SHALL + optional Scenario +
  Provenance line; ids stable (never renumbered/reused, gaps legal); domain =
  uppercase snake of the canonical doc's slug (digit-boundary unambiguous by
  construction). Grammar exported as REQ_ID_RE/REQ_HEADING_RE/
  domainToReqDomain/parseRequirementsSection for stages 2-3 to import (single
  source). docs-canon emits the (empty-valid) skeleton; CANONICAL_TEMPLATE.md
  documents it. Stages 2 (Deltas section + spec-lint) and 3 (delta-merge at PR
  ceremony) seam-noted in D6/D7.
- Review NB-2 remediated: validatePhase2Plan rejects an invalid domain slug at
  pre-flight, before archiveSource, so a bad key can't half-mutate the tree.
  NB-1 (old-shape migration re-render) promoted to a stage-2 obligation.

## [v2026.07.20] — feat: spec-lint — deterministic spec-structure validation (CHANGE-0022 / SPEC-0033)

- New .aai/scripts/spec-lint.mjs (report-only, exit 0/1/2, --json): AC-id
  uniqueness/sequence, done-needs-evidence, Test-Plan-to-AC mapping (list +
  NN..MM ranges), SPEC-FROZEN/strategy consistency, ceremony_level enum, and
  the new ac-row-unparseable class — rows silently DROPPED by the shared
  table parser (escaped pipes) are now loud. Boundary vs docs-audit written
  as a normative table (structure vs lifecycle, no duplication; shared
  parsers imported, not reimplemented).
- Paid for itself at birth: found SPEC-0012's Spec-AC-08 row invisible to
  docs-audit, the index AND the close gate since June (escaped-pipe Evidence
  cell) — fixed; corpus now 31 specs / 0 findings. Review F1 (compact-row
  false positive) remediated in-tree with a negative control; F2 promoted.
- 2-line advisory wiring in PLANNING + VALIDATION with degrade clauses.

## [v2026.07.20] — feat: truth-scoring on the metrics ledger (CHANGE-0021 / SPEC-0032)

- Flushed ledger entries gain reliability{validation_fails, review_fails,
  remediation_runs, first_pass_clean} + a strategy stamp — derived ONLY from
  recorded runs (normative rules R1-R6; R6 documents what is honestly NOT
  derivable: an unmarked FAIL is invisible to the marker counts but
  structurally witnessed by remediation_runs). metrics-report renders a
  Per-Strategy Reliability table; legacy lines render n/a.
- FIRST live ceremony_level: 1 scope — the lean L1 spec reviewed cleaner
  than a typical L2 (reviewer: "mechanical code-to-rule diff"), and its
  validation found the L1 close-gate machinery gap (gateContent demands the
  canonical AC-Status table regardless of level) — fixed in the companion
  l1-close-gate scope. Review: zero findings.

## [v2026.07.20] — feat: three optional advisory skills (CHANGE-0020 / SPEC-0031)

- SKILL_SCOUT (pre-implementation readiness 0-100 over 5 dimensions, GO/HOLD
  advisory at 70), SKILL_DESLOP (diff-scoped AI-slop removal with behavior-
  unchanged suite rule), SKILL_INTERROGATE (one-question decision walk with
  recommended answers and planning_decision ledger lines). pro-workflow
  patterns per RES-0001 P3, fidelity validated against the upstream source.
- Strictly ADVISORY: shared disclaimer literal, zero references from any
  gate/dispatch/workflow surface (negatively asserted by the suite).
  Validation NB (ledger key ref->ref_id) + review NB (pin the key in the
  test) both remediated.

## [v2026.07.20] — feat: scale-adaptive ceremony levels (RFC-0009 / SPEC-0030)

- Specs declare ceremony_level 0-3 at freeze (justified in-doc); the gate
  table prunes EXPLICITLY by level, never silently: L0 (typo-class) skips the
  frozen-SPEC form (tech-note in the CHANGE doc; justification line required
  at close); L1 lean; L2 = today's default (legacy specs implicitly L2, zero
  migration); L3 (protected surfaces via protected_paths_l3 config) ADDS
  protection — recorded worktree decision mandatory, review coerced required,
  waived review at L3 escalates to an operator checkpoint.
- Dispatch reads the level from spec frontmatter FAIL-CLOSED (absent/garbage
  -> L2; proven on a 9-value garbage matrix + bit-identical L2 legacy
  comparison against pre-change dispatch). Validation is never pruned at any
  level (constitution article 1 held by construction).
- Also fixes a latent loadConfig regex bug (digit-bearing config keys).
  Review NB-1/NB-2 remediated (real idempotence probe; L3 worktree cell
  aligned to house 'required' semantics).

## [v2026.07.20] — feat: hook-enforced gates overlay for Claude Code (RFC-0010 / SPEC-0029)

- Opt-in PreToolUse/Stop hooks template mirroring EXISTING script gates
  (zero new logic in hooks): git commit -> pre-commit-checks; git/gh merge ->
  ratified article-7 deny with the AAI_OPERATOR_MERGE ceremony escape;
  yaml.dump on STATE.yaml -> state.mjs pointer; Stop wrap-up nudge (never
  blocks). Fail-open everywhere; absence = unchanged behavior; Codex/Gemini
  unaffected (scripts remain the floor). Install via aai-bootstrap
  --with-claude-hooks (idempotent merge; refuses loud on unmergeable
  settings.json and now FAILS the run when the requested overlay cannot land
  — review NB-1 follow-through).
- Review caught two real edges pre-merge: hooks:[] silent false success and
  the 'git -C <worktree> merge' matcher bypass — both remediated with
  regression stanzas. Hooks schema verified against live docs by validation
  (one harmless assumption corrected).

## [v2026.07.20] — feat: project constitution with justified-exception tracking (CHANGE-0019 / SPEC-0028)

- docs/CONSTITUTION.md: 7 one-sentence articles distilled from scattered canon
  (evidence-before-claims, KISS/YAGNI, tri-platform portability,
  degrade-and-report, additive-first, single-writer STATE, operator-only
  merge), each pointing at its authoritative source. Merge of the introducing
  PR = ratification (header softened per validation axis-e finding — the
  original "Ratified by" overclaimed a review that had not happened).
- PLANNING freeze step checks the articles; specs carry a "Constitution
  deviations" section (required for new, optional for legacy — spec-kit
  accountable-deviation pattern, RES-0001 P2). This scope dogfoods it.
- Review NB: Article 7 carve-out question (strict operator-only vs
  operator-DIRECTED agent merges) promoted to the ratification decision;
  the session merge-direction practice is now recorded in decisions.jsonl.

## [v2026.07.20] — feat: systematic-debugging gate for remediation (CHANGE-0018 / SPEC-0027)

- New .aai/SKILL_DEBUG.prompt.md (68 lines): root-cause-first protocol —
  READ (full error, never tail-only) -> REPRODUCE (before any edit) ->
  ISOLATE (recent changes, boundary instrumentation, backward trace) ->
  FIX-AT-CAUSE (the fix must make the reproduction pass); 6-row
  rationalization table citing this repo's own fieldSpan near-miss as the
  motivating example; SKILL_VERIFY cross-link (DEBUG governs before-fix,
  VERIFY before-claim). Superpowers pattern, RES-0001 P2.
- REMEDIATION wires the gate in 2 purely additive lines before its fix step;
  wrappers x3; 8-test suite. Review NB (unbounded awk) fixed — and the fix
  itself exposed a second bug (prose-anchored pattern), root-caused via the
  new SKILL_DEBUG discipline; both landed anchored+bounded.
- Validation PASS (byte-for-byte RED reconstruction); dual-verdict review
  PASS.

## [v2026.07.20] — feat: work-item brief as subagent handoff (CHANGE-0017 / SPEC-0026)

- Planning now emits a self-contained brief per work item (BMAD story
  pattern, RES-0001 P2): Scope & why / AC-task map / canon POINTERS (never
  copies) / evidence contract / Return Record — the Record embeds the
  SUBAGENT_PROTOCOL result block byte-identical (mechanically diffed by the
  test). Briefs live in gitignored docs/ai/briefs/; SUBAGENT_PROTOCOL makes
  them the DEFAULT dispatch input with an explicit never-block degrade to
  spec paths. ORCHESTRATION wrapper untouched (40/40 cap).
- Validation PASS (functional probe: generated brief stands alone);
  dual-verdict review PASS (verbatim proof re-diffed independently; one
  accepted disposition on SPEC-0012's dated step citations).

## [v2026.07.20] — chore: dual-verdict measurement gate evaluated — KEEP (SPEC-0021 closed)

- 5/5 reviewed scopes collected; wall-clock parity-or-better vs the two-stage
  era (median -5%, mean -11%, spec-backed subset -27%); catch quality
  maintained incl. on operator code merged outside the pipeline (PR #67
  post-merge review: agent-hang risk + temp-path TOCTOU found). Token axis
  honestly UNMEASURABLE (null usage both eras) — the -50% claim stays
  imported, not demonstrated. Verdict: KEEP; revert path unexercised.
- PR #67 review NB-1 remediated here: anonymous clone attempt now sets
  GIT_TERMINAL_PROMPT=0 in both twins (a private canonical repo would hang an
  agent session on a username prompt); ps1 pin evidence grep gains the
  SPEC-0020 'canonical' widening (INFO-2). NB-2 (TOCTOU) promoted with
  disposition in decisions.jsonl.
- Ledger completed for CHANGE-0014/0015 review runs (archive recovery) so the
  gate had all five data points; pricing suite green.

## [v2026.07.20] — feat: verification-before-completion gate skill (CHANGE-0016 / SPEC-0025)

- New .aai/SKILL_VERIFY.prompt.md (71 lines): the Iron Law gate — IDENTIFY the
  claim -> RUN the check -> READ the output -> VERIFY it matches -> only then
  CLAIM; 7-row rationalization table (stale runs, partial checks, "passed
  earlier", trusting subagent self-reports, ...); subagent reports verified
  via git status/diff, never taken as evidence. Superpowers pattern, RES-0001
  P2 rec 7a.
- Wired into IMPLEMENTATION (replaces its 6-line rule block — move-not-loss
  validated), VALIDATION step 7b and SKILL_TDD Phase 4; wrappers in all three
  agent trees; 8-test grep suite.
- Delivered by the FIRST full /aai-loop run on the mechanized stack: 5 ticks
  (Planning->Implementation->Validation->Review->script Flush), dispatch by
  orchestration-dispatch.mjs (zero LLM orchestration ticks), tier-routed
  models per dispatch (implementation on Sonnet), validator independence
  enforced mechanically, tick telemetry in LOOP_TICKS. Validation PASS;
  dual-verdict review PASS (gate applied to its own review — measurement-gate
  data point #4).

## [v2026.07.20] — chore: orchestration surfaces aligned to the dual-verdict taxonomy (CHANGE-0014 / SPEC-0024)

- 15+2 occurrences of the retired Stage-1/Stage-2 + ERROR/WARNING review
  vocabulary reworded across REMEDIATION, SKILL_TDD, WORKFLOW,
  ORCHESTRATION_HITL, orchestration-dispatch (display string), AUTONOMOUS_LOOP
  and SUPERPOWERS_INTEGRATION. REMEDIATION's finding intake now names the
  dual-verdict report schema fields exactly (spec_compliance/ac_walk,
  BLOCKING/NON-BLOCKING/failure_scenario, cannot_verify as evidence gaps) —
  a review-FAIL dispatch buckets without guessing.
- New hygiene sweep test_043 keeps the old taxonomy from creeping back
  (whitelist anchored to the hit path prefix — review NB-1 remediated
  in-tree).
- Validation PASS (independent inventory MATCH; adversarial probe proved the
  sweep non-tautological); dual-verdict review PASS (measurement-gate data
  point #3).

## [v2026.07.20] — chore: session lessons promoted into the vendored layer (CHANGE-0015 / SPEC-0023)

- Universal workflow lessons from the 2026-07-15/16 sessions now live in the
  sync-managed layer (LEARNED.md never syncs — project-owned): SKILL_PR gains
  a MERGE-CONFLICT RESOLUTION step (INDEX regenerate / CHANGELOG stack both /
  EVENTS union / conflict-marker grep before git add), verify-the-merge-
  happened (MERGE_HEAD/2-parents — a dirty tree makes git merge abort
  silently) and cleanup-only-after-PR-reads-MERGED; INTAKE_COMMON + SKILL_PR
  carry never-predict-a-number-before-allocation.
- doc_number_guard default flipped to ENFORCE (template): staged DRAFT docs
  now block the commit; safe for the dev flow because drafts stay untracked
  until the ceremony allocates before staging (proven on the real hook incl.
  adversarial CRLF-config and number:null probes).
- SKILL_LOOP preflight runs layer-drift.mjs as one informational line (silent
  when absent) — vendored projects see layer drift at session start.
- Validation PASS (independent; enforce flip reproduced from scratch); dual-
  verdict review PASS (measurement-gate data point #2; one accepted
  disposition recorded in decisions.jsonl).

## [v2026.07.20] — fix: STATE list-field integrity (ISSUE-0007 / SPEC-0022)

- Three corruption sightings in one day traced to two engine defects:
  appendListItems hardcoded sibling indent at key+2 (mis-indented siblings on
  deeper lists), and fieldSpan's strict `>` excluded 0-relative block
  sequences under a bare key (whole-field rewrites -> orphaned `- ` lines =
  invalid YAML). Both fixed in lib/state-engine.mjs; 2-/4-relative behavior
  byte-invariant (golden-diffed).
- check-state gains structural lints that make this class fail LOUD:
  listIndentViolations (mixed item indents) + orphanItemViolations (orphan
  item after an inline-valued key) — no YAML dependency, wired into check and
  post-repair paths. Previously check-state passed on corrupted files while
  PyYAML crashed.
- metrics-flush ephemeral cleanup keeps dotfile keepers (.gitkeep swept in
  its first production run); STATE_FALLBACK gains last_validation.ref_id
  parity.
- Full gate history: validation FAIL (independent probe found the fieldSpan
  gap beyond the original scope) -> remediation -> fresh validation PASS
  (6/6) -> dual-verdict review PASS (first post-merge run of the new review
  contract; one accepted detection boundary recorded in decisions.jsonl).

## [v2026.07.20] — feat: single dual-verdict code review (RFC-0008 / SPEC-0021)

- Two-stage review replaced by ONE read-only pass returning two verdicts —
  spec_compliance (AC-table walk with per-AC citations) and code_quality
  (BLOCKING/NON-BLOCKING with file:line + failure scenario) — plus a MANDATORY
  cannot_verify list (silent gaps become named ones). SKILL_CODE_REVIEW
  766 -> 213 lines; H6 warnings policy and H3 external-review-response kept
  verbatim.
- Anti-gaming contract in SUBAGENT_PROTOCOL: no coaching, no pre-rating, no
  scope-exclusions by the dispatcher; diff handoff by path list; STATE write
  only when the dispatch grants it (single-writer in parallel mode).
- Measurement gate: deferred Spec-AC-05 row — compare review tokens/duration/
  remediation cycles over the next 5 reviewed scopes vs two-stage history in
  METRICS.jsonl; revert = git restore of the prior prompt.
- Dogfooded on its own delivery: first dual-verdict review returned PASS with
  2 NON-BLOCKING findings (NB-2 STATE-authority ambiguity remediated in-tree;
  NB-1 old-taxonomy drift filed as CHANGE-0014) and a meta-note feeding the
  measurement gate. Evidence base: RES-0001 F4 + Superpowers v6.0 evals
  (equal quality, ~50% tokens, 2x speed) + own telemetry (review+remediation
  ~= 88% of implementation wall-clock).

## [v2026.07.20] — feat: doctor reports vendored-layer drift (CHANGE-0013 / SPEC-0020)

- A target project's vendored .aai/ layer silently ages — fixes land in canon
  and nobody is told (operator hit this twice with ISSUE-0006/0008). New
  .aai/scripts/layer-drift.mjs compares the AAI_PIN commit against canonical
  main with honest tiers: local repo -> exact "BEHIND by N", ls-remote ->
  inequality only, offline/no pin -> unverifiable info (never a failure).
  Doctor gains CAT-13 wiring; exit 0/3/4/2 + --json.
- AAI_PIN contract extended with a "Canonical repo:" line stamped by both
  aai-sync.sh and aai-sync.ps1 (fork-safe: NO hardcoded upstream fallback).
- Review B1 caught pre-merge: the CLI main-guard never fired from paths with
  spaces (percent-encoding) or through symlinks (macOS /tmp) — silently exit
  0, which doctor would read as green. Fixed with decoded+realpath guard +
  TEST-014 regression; follow-up noted for the same latent pattern in other
  script guards.
- 14 fixture tests, zero real network; validation PASS (A/B hardening repro);
  re-review PASS.

## [v2026.07.20] — fix: empty-type width follows the project's dominant convention (ISSUE-0008)

- Operator follow-up to ISSUE-0006: the empty-type width defaults encoded this
  template repo's practice, so a vendored project with an ALL-3-digit
  convention would still get 4-digit for the first doc of a new type. Width
  cascade now: type's own docs -> project-dominant width (mode across all
  numbered governed docs) -> greenfield per-type defaults.
- TDD TEST-017 RED->GREEN (3-digit project mints RFC-001; type-own 4-digit
  inheritance still wins over dominant 3); SPEC-0015 amendment + INTAKE_COMMON
  wording extended same-day.

## [v2026.07.20] — feat: mechanize deterministic ticks (CHANGE-0009 / SPEC-0019)

- The orchestrator's 14-rule dispatch decision, metrics flush arithmetic, and
  metrics report aggregation were LLM ticks doing switch-statement work
  (RES-0001 F2). Now scripts: orchestration-dispatch.mjs (pure decide() over a
  read-only STATE snapshot; JSON dispatch block; exit 0 dispatch / 3 no-action
  / 4 needs-LLM fail-closed), metrics-flush.mjs (line-surgical STATE cleanup —
  never yaml.dump, header byte-preserved; ledger-before-reset; H5 partial
  reset; idempotent resume; --dry-run), metrics-report.mjs (byte-deterministic
  golden-testable).
- state.mjs line engine extracted to lib/state-engine.mjs (verbatim; 54-test
  suite guarded the refactor); shared lib/guard-config.mjs is now the single
  parser of docs-audit.yaml (hooks' greps anchored to column 0 to match —
  review W2; glued-comment token aligned); lib/pricing.mjs shares the
  lookup_rules resolver.
- Prompts shrunk to wrappers: ORCHESTRATION 181->40, METRICS_FLUSH 113->31,
  METRICS_REPORT 49->15 lines.
- docs-audit suite restored to a full green run (92 PASS): the CHANGE-0012
  regression stanza builds its own DRAFT fixture (the hardcoded repo path
  aborted the suite after allocation renamed it); self-containment guard
  de-vacuoused (review W1).
- TDD 19/19 RED->GREEN; independent validation PASS (sha256 zero-write proofs,
  header byte-diff, resume idempotence); review PASS (rule-fidelity FAITHFUL
  vs the old prose, flush-reset field diff complete, extraction VERBATIM;
  W1/W2 remediated, W3/W4 promoted with operational note).
- Dogfood: the dispatch script's first real decision (rule 11 -> Validation,
  must_differ on model) was executed as this scope's own validation run.

## [v2026.07.20] — fix: number width follows the type's convention (ISSUE-0006)

- SPEC-0015's allocator and the index generator hardcoded 4-digit padding,
  clashing with the pre-existing 3-digit PRD convention (PRD-001 examples
  across the canon). Reported by the operator. Parsing was already
  width-agnostic (no guard blindness — render-only bug).
- Allocator now inherits the display width from the type's highest-numbered
  existing doc (base ref preferred), with per-type defaults for empty types
  (PRD: 3-digit; everything else 4-digit). Width is stable within a batch.
- Index display id for a numbered file is taken from the FILENAME verbatim
  (PRD-001-x.md -> PRD-001, never re-padded to PRD-0001).
- Cross-padding duplicates (PRD-001 vs PRD-0001) still flagged (numeric key).
- TDD: TEST-016 RED->GREEN; doc-numbering + prompt-diet suites green; audit
  CLEAN; existing 4-digit sequences unchanged (regression-tested).

## [v2026.07.20] — feat: model tiering with teeth (CHANGE-0010 / SPEC-0018)

- The MODEL SELECTION tiering contract existed in one prompt and was enforced
  nowhere (RES-0001 F2). Now: MODEL is a required dispatch-contract field
  (SUBAGENT_PROTOCOL + ORCHESTRATION_PARALLEL gains the full tiering text);
  `state.mjs set-validation --model` mechanically checks validator vs
  implementer (normalized base id, [1m]-suffix aware; report-only default,
  `independence: enforce` refuses the write exit 1; invalid config value fails
  open WITH a stderr notice — review W1).
- PRICING.yaml refreshed: current Claude family prices, lookup_rules
  (strip-suffix -> aliases -> exact -> longest-prefix -> unknown), stale
  entries pruned, last_verified_utc stamped — every model id in METRICS.jsonl
  history now resolves.
- append-run warns (once, stderr) when tokens are omitted, so the never-fed
  cost pipeline becomes visible; 4 mechanical skill wrappers pinned to
  `model: haiku`.
- Hybrid TDD 11/11 RED->GREEN; independent validation PASS (probes reproduced,
  write-ordering verified); review PASS (W1 remediated, W2 promoted;
  cross-stream merge with CHANGE-0011 simulated clean).

## [v2026.07.20] — chore: prompt-layer diet phase 1 (CHANGE-0011 / SPEC-0017)

- Prompt corpus cut by ~35 KB (~10%): the 4 intake boilerplate blocks moved to
  one shared .aai/INTAKE_COMMON.md (8 files -> 1 pointer each; fixed the
  INTAKE_CHANGE metrics-question typo drift the duplication predicted);
  SKILL_PROFILE rewritten 737 -> 79 lines over real data sources (fictional
  Profiler deleted); ~22 state.mjs-absent FALLBACK blocks + 5 STATE-WRITE
  SAFETY footers consolidated into .aai/STATE_FALLBACK.md with 2-line pointers.
- SKILL_LOOP caching guidance fixed (frozen canon first, volatile STATE last —
  was inverted, guaranteeing a per-tick cache break) and the orchestrator
  payload switched to the ~1KB loop-digest.mjs --json summary instead of the
  full 27KB STATE.yaml (orchestrator reads STATE from disk itself).
- New suite tests/skills/test-aai-prompt-diet.sh (10 tests, grep-RED evidence).
- Loop validation PASS (independent, Sonnet; KB delta re-measured via stash);
  review PASS (digest-sufficiency analyzed SAFE; N1/N2 remediated, N3/N4
  promoted). RES-0001 finding F3, phase 1.

## [v2026.07.20] — fix: slug refs across the tooling family (CHANGE-0012 / SPEC-0016)

- SPEC-0015 made docs slug-first until merge, but `state.mjs` rejected slug refs
  (`REF_RE ^[A-Z]+-\d+$`) and DRAFT basenames were invisible to the whole
  docs-audit scan — so `--gate <slug>` missed them and `--check --path <DRAFT>`
  passed vacuously ("Scanned: 0 docs", exit 0). Root cause was the scan set,
  not gate resolution (found by Planning's code-reading, probe-verified).
- `state.mjs`: refFlag accepts the disjoint slug shape
  (`^(?=[a-z0-9-]{3,53}$)...`) beside TYPE-000N; bare YAML-keyword slugs
  (null/true/false/yes/off) refused pre-write (review W1 — unquoted they
  silently re-type as YAML booleans/null).
- `docs-audit-core.mjs`: `<TYPE>-DRAFT-<slug>.md` admitted to the scan;
  `gateDoc` two-pass resolution (frontmatter-id first, display-id second) with
  fail-closed ambiguity (exit 2 listing candidates — replaces silent
  first-file-wins).
- RES-0001 closeout metadata completed (links.pr/commits + ac_evidence event),
  clearing the pre-existing probable-false-done drift that blocked 5 real-repo
  CLEAN test assertions across suites.
- TDD 11/11 RED→GREEN; independent validation PASS (7/7 AC re-verified,
  stash-proofed pre-existing failures); code review PASS (W1 remediated,
  W2 promoted as documented limitation, W3 remediated).

## [v2026.07.20] — feat: collision-free doc numbering across parallel clones (RFC-0007 / SPEC-0015 / PR #48)

- Doc IDs were minted by a working-tree scan at intake, so two clones off the
  same `main` both minted the same `TYPE-000N` and collided at merge. New model:
  intake assigns a stable slug (`id: <slug>`, `number: null`,
  `<TYPE>-DRAFT-<slug>.md`); the sequential `TYPE-000N` is allocated at the merge
  serialization point — collision-proof by construction (merges to `main` are
  serialized, so the second brancher re-derives the next number).
- New `.aai/scripts/allocate-doc-number.mjs`: computes the next number from the
  BASE REF via `git ls-tree` (never the working tree), renames DRAFT→numbered,
  stamps `number`, rewrites references, regenerates the index. `--all`, `--path`,
  `--dry-run`, `--backfill`, `--guard`; exit codes 0/2/3/4.
- Guards in `pre-commit-checks.{sh,ps1}` (CHECK 8): no-DRAFT-at-merge and
  duplicate-number, report-only by default, flippable via
  `doc_number_guard: enforce` in `docs/ai/docs-audit.yaml`.
- `generate-docs-index.mjs` derives the display id from `number` and surfaces
  unnumbered drafts distinctly; backward compatible — legacy docs without a
  `number` field render byte-identically.
- Wiring: `SKILL_INTAKE` + all 8 `INTAKE_*` create DRAFT+slug; `SKILL_PR` runs the
  allocator before staging; RFC/SPEC templates carry `number` + a
  slug-as-primary-key note. Additive + degrade-and-report: allocator absent →
  intake falls back to scan-and-mint, the guard is the backstop.
- Realizes the cross-developer coordination RFC-0004 explicitly deferred;
  complementary to the machine-local `docs-lock.mjs`, not a replacement.
- Verification: 13/13 new tests green (TEST-006 concurrency centerpiece
  RED-proofed against a working-tree-only stub); `docs-audit --check --strict`
  CLEAN; existing suites unaffected.

## [v2026.07.20] — state/hygiene: post-release follow-ups (CHANGE-0008 / SPEC-0014)

- `state.mjs --clear <fields>` on set-worktree/set-code-review/set-validation/
  set-focus: closed per-subcommand whitelists (verdict/status fields excluded —
  reset-block owns them), scalars→null, lists→[], idempotent, atomic. Closes the
  "stale fields leak across scopes and need hand edits" gap observed in three
  consecutive loop runs.
- `set-phase --spec-path` now places `spec_path` inside the work-item block
  (was: spliced after the trailing blank line).
- `aai-auto-trigger` DEPRECATED: the .claude/triggers.json mechanism it
  configured has no runtime consumer (SPEC-0013 D8 grep-proof); prompt is now a
  deprecation notice, wrappers/USER_GUIDE/AGENTS/catalog aligned.
- Review hardening: E1 prototype-chain whitelist bypass (--clear toString wrote
  junk with exit 0) fixed via Object.hasOwn; repeated --clear accumulates
  (MULTI_FLAGS); fieldSpan handles blank-line paragraphs in block scalars.
  First live exercise of the SPEC-0012 review-FAIL reset-block transition.

## [v2026.07.20] — docs: canonical-surfaces refresh (TECHNOLOGY contract, PLAYBOOK, AGENTS, shims, catalogs)

- **docs/TECHNOLOGY.md** rewritten from the March auto-generated stub
  ("Unknown / Not detected") into an evidence-based contract following
  `.aai/templates/TECHNOLOGY_TEMPLATE.md`: dependency-free Node ESM tooling,
  bash-3.2 test compatibility, PowerShell 5.1/7 mirrors, ps1-quality CI,
  `state.mjs` STATE discipline, append-only JSONL ledgers.
- **.aai/PLAYBOOK.md** updated from the legacy four-role model to the six-phase
  loop (adds Implementation Preparation / worktree gate and Code Review) with a
  current lifecycle: intake, loop, `/aai-pr` (agent opens the PR, never merges),
  operator merge, closeout; names `state.mjs` as the only sanctioned STATE writer.
- **.aai/AGENTS.md** fixed stale paths (`ai/*.prompt.md`, bare `PLAYBOOK.md`),
  added `state.mjs` to canonical sources, added the missing skill prompt entries
  to the catalog, documented the docs-audit close gate / body lint hook keys
  under Quality Gates, and named `/aai-pr` as the closeout step.
- **SKILLS.md**, **docs/SKILL_CATALOG.html**, **CODEX.md**, **GEMINI.md**
  catalogs refreshed: missing skills (pr, docs-audit, docs-canon, test-canon)
  added as rows and detail blocks, catalog data regenerated to the full wrapper
  set with Code Review and Pull Request flow stages, and the shims' inline skill
  enumerations replaced with a deferral to SKILLS.md / USER_GUIDE (no hard-coded
  skill counts anywhere).
- **.aai/workflow/WORKFLOW.md**, **.aai/system/AUTONOMOUS_LOOP.md**,
  **docs/TODO.md** touched up: PR-ceremony gate line and `close_gate`/`body_lint`
  key names in the workflow, six-phase entity naming in the loop doc, and a
  "Shipped since" record (RFC-0002/0003/0006, SPEC-0011/0012/0013, v2026.07.04)
  in the TODO.

## [v2026.07.20] — docs: entry-point restructure (README/docs-README/USER_GUIDE)

- **README.md** rewritten as a lean landing page (~600 → ~250 lines): hero,
  install/sync surface, and a new Orientation section (six-phase loop with the
  worktree gate and Code Review, corrected repository map, runtime log catalog,
  intake language policy) plus a pointer block to canonical sources. Stale
  content removed: hard-coded skill counts, four-phase loop descriptions,
  duplicated skills overview/table, and stale common flows.
- **docs/README.md** rewritten as a thin index of the `docs/` tree (one line
  per subdir, correct set incl. requirements/roles/templates/workflow/ai),
  deferring to the root README for install and USER_GUIDE for usage.
- **docs/USER_GUIDE.md** gains the content moved out of README: shell loop
  runner reference (`autonomous-loop.sh/.ps1`) under Workflows, the
  self-hosting contract + smoke tests under Maintenance & Testing, and a FAQ
  subsection under Troubleshooting.
- Skill counts are no longer hard-coded anywhere in the entry-point docs —
  they defer to the USER_GUIDE Skills Catalog.

## [v2026.07.04] — hygiene: workflow hygiene pack (CHANGE-0007 / SPEC-0013)

Eight workflow-hygiene gaps closed in one pack (PR #36, closeout #37):
- **Body lint (H1):** `docs-audit.mjs --lint-body` / `--lint-body-file` — flags
  stray tool markup (`</content>`, `<result>`), unbalanced code fences, and
  leftover template placeholders in governed docs; fenced blocks and inline code
  spans are never flagged. Report-only by default, `--strict` promotes; wired
  into intake POST-SAVE and the pre-commit hook (`body_lint` config key,
  staged-blob discipline). First corpus scan caught a real legacy escape in
  SPEC-0007.
- **PR ceremony (H2):** new `/aai-pr` skill — scope-only staging (no `git add
  -A`), a mandatory staged-vs-scope audit, conventional commits, PR body
  template, and a hard NEVER-merge boundary (merging is operator-only).
- **Review-response flow + warnings policy (H3/H4/H6):** SKILL_CODE_REVIEW now
  codifies the external-PR-comment workflow (fetch → triage → RED-proofed fix →
  inline reply → push), mandates staging review reports with the scope commit,
  and requires every WARNING on a PASS to be remediated or recorded
  (decisions.jsonl / follow-up ref); wrap-up surfaces unrecorded ones.
- **Partial-flush verdict reset (H5):** METRICS_FLUSH resets
  `last_validation`/`code_review` when the flushed item was the current focus
  (ledger-before-reset), so verdicts no longer leak into the next scope.
- **Fixture diversity (H7):** SKILL_TDD + SKILL_TEST_CANON require degenerate
  fixtures (empty, fully-covered, multi-source, mid-operation failure).
- **Wrapper/trigger cleanup (H8):** consumer-less `triggers.json` promise
  removed; SUBAGENT-STOP added to aai-wrap-up/aai-flush; invoke lines unified;
  SKILL_META documented as the session-start-injected prompt.
- Post-review hardening: hooks read gate config from the staged/HEAD blob (both
  `body_lint` and `close_gate` — same TOCTOU class as SPEC-0011 F2), staged-file
  loops are space-safe, lint masking handles multi-line inline spans.

## [v2026.07.04] — loops: transactional STATE CLI + transition fixes (CHANGE-0006 / SPEC-0012)

Closes the root cause of repeated STATE.yaml corruption: runtime state edited
as free-text YAML by LLMs with no transactional primitive (PR #34, closeout #35).
- **`.aai/scripts/state.mjs`** — 11 subcommands (`set-focus/phase/validation/
  code-review/strategy/worktree/tdd-cycle/human-input`, `append-run`,
  `log-tick`, `reset-block`): closed-set enums (exit 2), integrity refusal on a
  corrupt STATE (exit 1), atomic tmp+rename writes with a crash-injection test
  hook, self-stamped timestamps, comment/key-order-preserving edits, optimistic
  concurrency check, strict per-subcommand flags (a misspelled `--flag` fails
  loud instead of silently dropping data).
- **`lib/state-core.mjs`** shared with `check-state.mjs` (CLI contract
  unchanged); inline-header conflict detection in both writer and validator.
- **Nine prompts migrated** (PLANNING, IMPLEMENTATION, VALIDATION, REMEDIATION,
  SKILL_TDD, ORCHESTRATION ×2, METRICS_FLUSH, SKILL_LOOP) to the CLI as the
  primary path, with a `state.mjs is absent` fallback for vendored repos.
- **Transition fixes:** REMEDIATION resets only failed verdict blocks and never
  writes its own verdict; ORCHESTRATION re-dispatches an independent
  Validation/Review after remediation (no more self-validation / rule-10 loop).
- **Implementer AC-table reconciliation:** IMPLEMENTATION step 9b / SKILL_TDD
  Phase 4 reconcile the spec's AC-Status table and run `docs-audit --gate`
  before handoff — validated live (first-try Validation PASS on both loops that
  ran after this landed).

## [v2026.07.04] — docs-audit: close-time guardrails (CHANGE-0005 / SPEC-0011)

Prevents "git-closed but AAI-unreconciled" specs (PR #27, closeout #28; evidence
from downstream fh-workspace):
- **G1 close gate:** `docs-audit.mjs --gate <DOC-ID>` — offline structural
  predicate (missing AC-Status table / non-terminal row / done row with empty
  Evidence / invalid Review-By ⇒ exit 1). Wired into the VALIDATION done-flip,
  METRICS_FLUSH, and wrap-up (advisory).
- **G2 close telemetry:** new `work_item_closed` + `code_review_completed`
  events; report-only missing-close-telemetry check for done docs without a
  close event.
- **G3 truthfulness:** `Review-By: code-review` claims without a corroborating
  event/artifact yield the report-only verdict `review-claim-unbacked`.
- **G4 near-miss detection:** almost-canonical AC tables (`Evidence (TEST)`
  columns, non-canonical headings) emit an explicit WARNING instead of being
  silently misread.
- **G5 pre-commit block (opt-in):** a staged `status: done` flip that fails the
  gate aborts the commit under `close_gate: enforce` (report-only default);
  the hook gates the STAGED blob (`--gate-file`), not the worktree.
- Post-review fixes: `work_item_closed` requires validation+code_review fields;
  digit-boundary artifact-id matching (SPEC-001 vs SPEC-0011).

## [v2026.07.04] — tests: canonicalization skill `aai-test-canon` (RFC-0006 / SPEC-0008) + engine fixes

Two-phase test-side twin of `aai-docs-canon` (PR #22): Phase 1 builds a
traceability matrix + coverage-gap report and proposes a per-domain test map
(HITL gate); Phase 2 consolidates tests into `tests/canonical/`, archives
originals with back-links, and scaffolds RED stubs for uncovered criteria
(hand-off to `aai-tdd`), with idempotent re-runs and `--drift`/`--resync`.
Post-merge review fixes (PR #29, #31): Phase 2 preserves source test logic (runs
archived copies instead of replacing them with all-RED stubs; stubs only for
genuinely uncovered criteria), verifyRunner gates on GREEN before archiving and
re-verifies after the rewrite to archived paths, native runners per test type
(.sh/.ps1/.py/.mjs), per-criterion Phase-1 coverage, atomic multi-source archive
with rollback, zero-stub domains generate valid bash.

## [v2026.07.04] — chore: test portability + repo hygiene

- `test_index_continue_on_error` realigned with the generator's
  degrade-and-report default (`--strict` is the gate) — the stale hard-fail
  expectation failed on every run (issue #30, PR #32).
- `test-aai-intake.sh` made bash-3.2 portable (`${var^^}` removed) — the suite
  errored on macOS default bash (PR #33).
- 11 orphaned code-review reports from prior sessions committed to
  `docs/ai/reviews/` (PR #33).

## [v2026.07.04] — ci: ps1-quality GitHub Actions workflow

First CI for the repo (`.github/workflows/ps1-quality.yml`), wiring the
PowerShell quality gate so the parse-error class that broke /aai-update is caught
on every PR/push that touches a `.ps1` (path-filtered, so unrelated changes do
not trigger it). Two jobs:
- **gate** (ubuntu, pwsh 7): runs `tests/skills/test-ps1-quality.sh` — parse-check
  every `.ps1` + PSScriptAnalyzer `PSUseCompatibleSyntax` (5.1 + 7.0) + the Pester
  smoke tests. Installs PSScriptAnalyzer + Pester (cached).
- **windows-5_1** (windows): parse-checks every `.ps1` under **real Windows
  PowerShell 5.1** (the environment that actually broke) and under pwsh 7.

## [v2026.07.04] — chore: PowerShell test infrastructure (lint + Pester + pre-commit parse gate)

Adds a real verification harness for the vendored `.ps1` scripts so the class of
failure that broke /aai-update (a PowerShell PARSE error that only surfaces when
a user runs the script) cannot reach `main`.

- **`tests/skills/test-ps1-quality.sh`** — bash gate (skip-42 if `pwsh` absent):
  (1) parse-checks every `.aai/scripts/*.ps1`; (2) PSScriptAnalyzer
  `PSUseCompatibleSyntax` against **Windows PowerShell 5.1 + pwsh 7.0** (blocking)
  plus parse-level Errors; (3) runs the Pester smoke tests. Quality warnings are
  reported but non-blocking. Result on the current tree: all `.ps1` parse,
  5.1+7.0 compatible, Pester 6/6.
- **`tests/skills/aai-update.Tests.ps1`** — Pester v5 smoke tests for
  `aai-update.ps1`: parses; the dry-run "Would run" line prints; native `-DryRun`
  and bash `--dry-run`/`--repo=`/`--ref` both work (flag parity from PR #16); the
  canonical-repo guard refuses (exit 2); unknown args warn without crashing.
- **`.aai/scripts/PSScriptAnalyzerSettings.psd1`** — codifies signal-vs-noise
  (CLI scripts intentionally use Write-Host etc.).
- **Pre-commit parse gate** — `pre-commit-checks.{sh,ps1}` gain CHECK 7:
  parse-check staged `.ps1` and block the commit on a parse error (no-op when
  `pwsh` is unavailable). RED-proofed (a deliberately broken staged `.ps1`
  blocks with exit 1).
- Fixed a real latent bug surfaced by the scan: `pre-commit-checks.ps1` assigned
  to the automatic variable `$matches` (renamed to `$hits`).

## [v2026.07.04] — fix(aai-update.ps1): PowerShell parse + flag parity

Fixes `/aai-update` failing under PowerShell. Two issues in
`.aai/scripts/aai-update.ps1`:

- **Parse error on the dry-run line.** The `-DryRun` "Would run:" message used a
  fragile nested doubled-quote literal (`"... -TargetRoot ""$Target"""`). While
  this parses in a pristine file, it is the kind of construct that gets mangled
  in the field (a dropped quote yields `The '<' operator is reserved for future
  use` / `The string is missing the terminator` and the script fails to parse
  before doing anything). Rewritten with a single-quoted format string —
  `('- Would run: SOURCE/...-TargetRoot "{0}"' -f $Target)` — which has no nested
  quoting and cannot be corrupted by an encoding/CRLF/ASCII sweep.
- **Flag-style mismatch.** The `/aai-update` skill forwards the user's flags
  verbatim in bash long-flag form (`--dry-run`, `--repo`, `--ref`, `--keep-temp`,
  `--force`), but the script only bound the native `-DryRun`/`-Repo`/... params,
  so any forwarded `--flag` raised a binding error. The script now also accepts
  the bash long-flag spellings (via a remaining-args normalizer), matching the
  bash twin's contract.

To unblock a project whose vendored copy already has the broken dry-run line:
replace that one `Write-Host "- Would run: ... -TargetRoot ""$Target"""` line
with `Write-Host ('- Would run: SOURCE/.aai/scripts/aai-sync.ps1 -TargetRoot "{0}"' -f $Target)`,
then re-run `/aai-update` to pull the rest.

## [v2026.07.04] — loops: automatic parallel-mode detection (RFC-0005)

Makes the existing parallel scheduler (`ORCHESTRATION_PARALLEL.prompt.md`, shipped
with RFC-0004's locks) actually reachable. Previously `SKILL_LOOP`'s "RUN
ORCHESTRATION" step hard-dispatched the single-agent orchestrator every tick, so
the parallel capability was operationally dead. RFC-0005
([SPEC-0005](docs/specs/SPEC-0005-automatic-parallel-mode-detection.md)) adds
**automatic, fail-closed detection** of when a tick may safely fan out, and the
wiring that routes the loop to the single or parallel orchestrator.

### Added
- **`.aai/scripts/orchestration-mode.mjs`** — a deterministic, unit-testable
  selector CLI (ESM, `docs-lock.mjs` conventions). Pure decision function over a
  normalized JSON input (stdin or `--input <file>`); prints `{mode,k,groups,reasons}`
  (exit 0; bad input/flag exit 2). Independence is computed by **path-overlap +
  fail-closed**: two scopes are independent only if their declared review-scope
  paths do not overlap (boundary-prefix test) and neither is the other's
  parent/child; a missing, empty, or bare-glob path is **uncertain -> sequential**
  (never co-scheduled). `mode=auto` goes parallel iff >=2 mutually independent
  scopes, `K = min(k_max, count, budget)`; `k_max` default 2. `effective_cap =
  min(k_max, max_k_budget, locks_available ? inf : 1)` — **docs-lock.mjs absent
  degrades to K=1**. Read roles parallelize across disjoint scopes; write roles
  need provably-disjoint inline paths or `isolation=worktree`. Override
  `orchestration_mode` in {auto,single,parallel}: `single` forces single,
  `parallel` is a safety-gated opt-in (still respects the overlap test).
- **`tests/skills/test-aai-orchestration-mode.sh`** — TEST-001..017. The SAFETY
  pair (disjoint -> parallel; overlapping -> never co-scheduled) is RED-proofed
  against a deliberately overlap-BLIND stub (the rejected Option C) via
  `DOCS_SELECTOR_SCRIPT`, mirroring SPEC-0004's non-O_EXCL stub.

### Changed
- **`SKILL_LOOP.prompt.md`** "RUN ORCHESTRATION" is now MODE-AWARE: it discovers
  actionable scopes, gathers their declared paths + `role_kind`/`isolation` +
  docs-lock presence, invokes the selector, dispatches `ORCHESTRATION.prompt.md`
  (single, the default) or `ORCHESTRATION_PARALLEL.prompt.md` (parallel), and
  records `orchestration.mode`/`k`/`groups` in STATE + the tick log.
- **`ORCHESTRATION.prompt.md`** and **`ORCHESTRATION_PARALLEL.prompt.md`** each
  cross-reference the selector as the upstream mode decision.
- **`docs/ai/STATE.yaml`** schema header documents the optional, non-breaking
  `orchestration.mode|k|groups` block (absent == `auto`).
- **`docs/USER_GUIDE.md`**: new "Parallel multi-agent orchestration" how-to
  (auto/single/parallel, the independence rule, `k_max=2`, the docs-lock
  degrade-to-single, and how to override).

### Note (retroactive — RFC-0004)
- The **`.aai/scripts/docs-lock.mjs`** atomic scope-lock primitive and the
  single-writer protocol shipped with RFC-0004
  ([SPEC-0004](docs/specs/SPEC-0004-enforced-multi-agent-state-locking.md)) but
  never received a CHANGELOG entry. Recorded here: `docs-lock` provides O_EXCL
  atomic per-scope leases (`acquire`/`release`/`list`/`reap`, TTL self-heal) under
  `docs/ai/locks/` (gitignored), and is the enforcement floor RFC-0005's selector
  degrades to single without.

## [v2026.07.04] — docs: canonicalization skill (`aai-docs-canon`, RFC-0003)

New re-runnable skill that consolidates **layered** documentation — an original
intake plus its chain of specs, sub-specs, addendums, and corrections — into a
single **canonical "current state" layer** categorized by functional domain,
while preserving the originals as an auditable history. Addresses the failure
mode where a doc set is exhaustive for audit but unusable as a working reference
(no single final view of what a feature does today).

- **Two-phase pipeline with a human gate** (`.aai/scripts/docs-canon.mjs`,
  `.aai/scripts/lib/docs-canon-core.mjs`): Phase 1 builds a supersession/
  dependency graph and proposes an AI domain map that the operator approves;
  Phase 2 auto-synthesizes one canonical doc per domain in `docs/canonical/`
  with five fixed layer sections (Overview/Intent · UI · Processes · Data model
  · Superseded decisions), moves originals to `docs/_archive/` with
  `status: archived` + a `canonical:` back-pointer, and harvests superseded docs
  into an audit trail. Re-runs report **drift** and never silently overwrite;
  `--phase2 --resync` re-synthesizes a drifted domain from current sources.
- **Safety**: an unsafe approved map (one source in two domains, archive
  destination collision, pre-existing destination) aborts before any file move
  (`validatePhase2Plan` pre-flight + `archiveSource` overwrite guard) — no
  partial mutation.
- **Shared-infra integration** (`docs-model.mjs`, `docs-audit-core.mjs`,
  `generate-docs-index.mjs`): new `canonical`/`archived` doc types and
  provenance frontmatter; `docs/canonical/` surfaced in `docs/INDEX.md`;
  `docs/_archive/` excluded from the active docs-audit scan so archived docs are
  not mis-flagged as orphans (the `_archive` vs `archive` EXCLUDE_DIRS
  reconciliation).
- Documented in `.aai/AGENTS.md` (Universal Skills) and `docs/USER_GUIDE.md`;
  contract in `docs/specs/SPEC-0002`, decision in `docs/rfc/RFC-0003`. Test
  suite `tests/skills/test-aai-docs-canon.sh` (RED-proofed TDD).

## [v2026.07.04] — loops: validator independence (separate context, not just a role)

Strengthens the anti-self-evaluation work below with the structural fix the
plan/build/judge demo actually relies on: the judge runs INDEPENDENTLY. An
adversarial prompt stance is hollow if the validator executes in the implementer's
own context — it inherits the builder's assumptions and rubber-stamps them.

- **Hard rule, validator independence** (`SKILL_LOOP.prompt.md` step 4,
  `VALIDATION.prompt.md`, `system/AUTONOMOUS_LOOP.md` §5): the Validation role must
  run in a context that did NOT produce the implementation — a dedicated validator
  subagent fed only the artifacts (spec, diff/paths, evidence, SUBAGENT_PROTOCOL),
  never the implementer's accumulated working context. Prefer a different model than
  the implementer (less likely to share blind spots). If true isolation is
  impossible, validate from a cleared/fresh context and record "validator shared
  context with implementer" as a residual risk — never silently self-validate.
  Previously dispatch only "preferred" a subagent and allowed an in-session
  fallback, which let the judge legally run inside the builder. New rationalization row.
- **Concrete "how to run the validator in another agent"**: `ORCHESTRATION.prompt.md`
  now emits a validator dispatch that requires an independent context AND a model
  different from the implementer (a separate axis from complexity right-sizing), and
  `SUBAGENT_PROTOCOL.md` gains a "Spawning a validator in a separate agent" recipe
  with the per-host mechanism (in-session agent/task tool with a model override;
  separate `claude -p`/CLI process headless; cleared-context fallback) — all sharing
  one INPUT contract (spec, diff/paths, evidence, STATE.yaml; never the builder's
  conversation).

## [v2026.07.04] — loops: anti self-evaluation (RED-proof + adversarial validation) + run-budget stop

Three guards drawn from loop-engineering practice (the Anthropic plan/build/judge
demo + "loops explained" guide): a loop must not grade itself, and its per-iteration
cost must be bounded.

- **RED-proof for AC-gating tests, any strategy** (`PLANNING.prompt.md`,
  `VALIDATION.prompt.md`): every test that gates a Spec-AC must be observed FAILING
  without the change before its passing counts — even under `loop`/`hybrid`, not
  just `tdd`. A test never seen failing may be tautological; requiring a real RED
  state stops the loop from rubber-stamping criteria it authored itself. Validation
  records missing RED-proof as a residual risk, or FAIL for security/data-integrity/
  bug-fix ACs. New rationalization rows on both sides.
- **Adversarial validation stance** (`VALIDATION.prompt.md`): the validator now
  defaults to FAIL and actively tries to REFUTE each done-claim. Self-evaluation is
  a trap — only reproducible external evidence (real exit codes, real-DB integration)
  counts; builder/self assertions are unmet claims. New invariant + rationalization rows.
- **Run-budget stop condition**: bound a loop's compounding cost. Runners
  (`autonomous-loop.{sh,ps1}`) gain `--max-run-seconds` / `-MaxRunSeconds`
  (cumulative wall-clock); the in-session loop (`SKILL_LOOP.prompt.md`) gains
  `max_run_tokens` / `max_run_cost_usd`, summed from best-effort usage telemetry
  (no-op when usage is absent — never fabricated). On exceed → escalate to HITL
  before starting another, costlier tick. Recorded as a `human_pause` stop reason.

## [v2026.07.04] — chore: make /aai-update deterministic (script, not narration)

`/aai-update` was a 113-line procedure the agent executed by narrating each of
seven steps (echoing clone/sync commands, reasoning per step) — slow and chatty.
The flow is fully deterministic, so it is now a script and the prompt is a thin
delegator:

- **New `.aai/scripts/aai-update.{sh,ps1}`**: one command does the whole update —
  auth-aware materialize of `main` (gh → git fallback, or a local checkout),
  canonical-repo guard (refuses to sync the AAI repo into itself; `--force`/`-Force`
  to override), runs `aai-sync`, prints concise post-sync evidence (changed files,
  AAI_PIN, conflict advisory), and cleans up the temp clone. `--dry-run` prints the
  plan without touching files; distinct exit codes (2 refused / 3 fetch failed /
  4 malformed source). The bash twin self-relocates to a temp copy so the sync
  overwriting `.aai/scripts/` mid-run can't pull the script out from under it.
- **`SKILL_UPDATE.prompt.md` slimmed** from ~113 to ~45 lines: run the one script,
  relay a short report, don't narrate steps or paste the full sync log. The agent
  now makes a single tool call instead of orchestrating seven by hand.

## [v2026.07.04] — unattended-safe loops: fresh-context recovery, propose-don't-ship, wake-up digest

Builds on the loop-hardening below to make an overnight/scheduled run genuinely
safe to leave alone — the gap between "a loop you babysit in chat" and "a loop
that works while you sleep". All three land in
`.aai/scripts/autonomous-loop.{sh,ps1}` (and the recovery semantics in
`SKILL_LOOP.prompt.md` / `system/AUTONOMOUS_LOOP.md`):

- **Fresh-context recovery before HITL**: on stagnation the loop now attempts ONE
  recovery tick in a clean context (a fresh agent process for the runners; a
  fresh subagent for the in-session loop) that re-derives state from the
  filesystem and is told via `AAI_RECOVERY=1` that it is stuck. A stuck loop is
  usually context rot, not an impossible task — re-introducing
  fresh-context-per-iteration (the Ralph Wiggum robustness trick we traded away
  for cache warmth) surgically unsticks it. Only if recovery also makes no
  progress does it escalate to HITL. Disable with `--no-recovery` / `-NoRecovery`.
  Logged as a `type: recovery` line in `LOOP_TICKS.jsonl`.
- **Propose, don't ship** (`--propose-only` / `-ProposeOnly`, optional
  `--propose-branch`): isolates all work on a dedicated `aai/loop-<timestamp>`
  branch, installs a temporary `pre-push` hook that HARD-blocks any push for the
  run (neither runner nor agent can ship), and prints a review summary at the
  end. The hook is restored on exit (success, error, or interrupt).
- **Wake-up digest** (`.aai/scripts/loop-digest.mjs`): turns `LOOP_TICKS.jsonl`
  into one human-readable summary (ticks, scopes, recovery outcome, stop reason,
  branch left for review, cost if recorded). Runners call it at the end and write
  `docs/ai/reports/loop-digest-<stamp>.md`; also runnable standalone
  (`--write`, `--json`). The chat/log becomes a status dashboard, not a babysit.

## [v2026.07.04] — loop hardening: stagnation guard, version + cost telemetry, L1 triage

Loop-engineering hardening informed by the Ralph Wiggum / loop-engineering
prior art (Huntley, Osmani, Anthropic "Building Effective Agents"). The AAI
loop already covered the core best practices (filesystem-as-memory, hard stop
conditions, maker≠checker, evidence-gated PASS); these close the remaining gaps:

- **Stagnation guard** (`SKILL_LOOP.prompt.md`, `system/AUTONOMOUS_LOOP.md`,
  `scripts/autonomous-loop.{sh,ps1}`): new `stagnation_limit` (default 3, also a
  `--stagnation-limit` / `-StagnationLimit` flag on the runners). When
  `focus_ref_id` and `validation_status` stay unchanged for that many
  consecutive ticks, the loop escalates to HITL (recording a `human_pause`)
  instead of spinning the remaining tick budget. Computed from existing
  `LOOP_TICKS.jsonl` fields — no new state.
- **Version drift telemetry**: each tick line now records `harness_version`
  (captured once at loop start, in both the in-session loop and the
  `autonomous-loop.{sh,ps1}` runners) so a behavior regression can be correlated
  with a harness upgrade. The runners also emit a per-tick `stagnation_count`.
- **Cost observability + caching discipline**: tick lines may carry optional,
  best-effort `input_tokens` / `output_tokens` / `cache_read_tokens` /
  `est_cost_usd` (only when the runtime exposes real usage — never fabricated).
  A new CACHING DISCIPLINE note codifies keeping the loop session-resident (not
  cron-per-tick) and a stable cacheable prefix, to stay inside the ~5 min cache
  TTL.
- **L1 triage** (`.aai/scripts/triage.{sh,ps1}`): cheapest rung of autonomy —
  a read-only health snapshot (docs drift via `docs-audit --quick`, state
  presence, working-tree, last tick). Writes nothing, safe to `/schedule`;
  `--check` exits 1 on real docs drift for use as a CI/daily alarm.

## [v2026.07.04] — chore: gitignore TDD evidence logs

`docs/ai/tdd/**` (red/green/refactor test-output logs) is now gitignored
with a `.gitkeep` placeholder — same policy as `docs/ai/reports/**`:
per-dev runtime evidence, pruned by METRICS_FLUSH after 7 days; durable
evidence lives in AC Status tables and EVENTS.jsonl.
`migrate-state-to-local.{sh,ps1}` additionally untracks any already
committed TDD logs and injects the ignore patterns in downstream projects.
Same treatment for `docs/ai/loop/` — ad-hoc per-tick scratch some loop
runs create; canonical loop state lives in STATE.yaml/LOOP_TICKS.jsonl
(local) and EVENTS.jsonl/METRICS.jsonl (committed). The migrate scripts'
gitignore checks are now CR-tolerant (CRLF downstream gitignores).

## [v2026.07.04] — CHANGE-0003: docs-audit verify mode

Adds the third skill mode
([CHANGE-0003](docs/issues/CHANGE-0003-docs-audit-verify-mode.md)):
semantic docs-vs-code reconciliation. The audit checks claims against
traces (commits, events); `verify` checks them against the code itself.

### Added
- `/aai-docs-audit verify <DOC-ID>`: the agent reads each acceptance
  criterion, probes the codebase (search, read, run existing tests —
  never writes code), and proposes per-AC verdicts (`implemented` with
  path:line or test evidence / `not-implemented` / `cannot-determine`).
  Operator approves per item; approved updates write the AC Status table
  and emit `ac_status`/`ac_evidence`/`doc_lifecycle` events, after which
  the standard gate and drift audit guard the doc. Expensive by design:
  one doc (or named small batch) per invocation.
- Guard test pinning that the skill prompt documents all three modes
  (audit / remediate / verify).
- USER_GUIDE: "three modes, three questions" overview and verify step in
  the retro-cleanup workflow.

## [v2026.07.04] — CHANGE-0002: docs-audit engine improvements, round 2

Triage and fixes for six further deficiencies from the downstream second
remediation pass
([CHANGE-0002](docs/issues/CHANGE-0002-docs-audit-engine-improvements-2.md)).
All six accepted (D11 partly already worked; verifying it exposed and
fixed a real prefix-match bug).

### Added
- Review-By accepts `<actor> <method>` composition: Claude model ids
  (`claude-sonnet-4-6`, ...) or `human`/`operator`(`:<name>`) plus a
  method from the label set, extended methods (`PlaywrightSuites`,
  `Validation`, `TDD-snapshot-scripts`; extensible via
  `review_by_methods` config), or `method:date`. Bare actor without a
  method stays invalid (D10).
- `PARENT-ID/<sub-item>` EVENTS refs documented (SKILL_LOOP,
  append-event header); engine evidence lookup now boundary-safe —
  `CHANGE-0045` events no longer count for `CHANGE-004` (D11).
- `plan_scan_mode` config (default `lenient`): `docs/plans/**` files
  without frontmatter inventory as operator plan files instead of
  orphans; `strict` restores the old behavior (D12).
- Index generator auto-demotes schema violations in legacy-classified
  docs (first commit before `legacy_until_date`) to the Skipped section,
  tagged `[legacy — auto-skipped]`; non-legacy violations still fail (D13).
- Suggested ID lists every ID shape in multi-ID filenames
  (`PRD-022 (primary) + PRD-024 + PRD-025`; `PRD-022 (primary) +
  TEST-021`) (D14).
- `category_prefixes` config (default `PHASE`, `MILESTONE`, `EPIC`):
  category-scoped filenames get unique slug IDs plus a Scope shown in
  `--list` (`DECISION-PHASE-0-scope` / scope `PHASE-0`) (D15).

### Fixed
- `firstCommitDate` no longer uses `git log --follow`, whose rename
  detection mis-attributed a file's add commit to an unrelated commit
  adding similar content — legacy/new classification could be wrong for
  similar-looking docs (found by the D13 fixture).

## [v2026.07.04] — CHANGE-0001: docs-audit engine improvements

Triage and fixes for nine deficiencies reported from the first real
downstream remediation run
([CHANGE-0001](docs/issues/CHANGE-0001-docs-audit-engine-improvements.md)).
All changes are relaxations or additive, default-off validators —
no breaking change for existing projects.

### Added
- Compound doc IDs (`SPEC-CHANGE-027`, `DECISION-RFC-002`,
  `SPEC-PROC-10`, `DECISION-SPEC-FE-13`, `SPEC-PRD-022`, ...) are now
  scanned: shared `DOC_ID_RE` allows letter segments between prefix and
  a 1-5 digit tail; the `→ DOC-ID` broken-ref matcher loosened
  identically (D1).
- Legacy `SPEC-FROZEN: true` body markers (bare, `**bold-key:**`,
  `**bold**: `, emoji-prefixed) make a `status: draft` doc effectively
  frozen — no more false probable-stale-open on frozen-in-body specs (D2).
- `amendment_note` / `amended_by` / `superseded_by` frontmatter fields
  recognized and surfaced in the digest Annotations section; enum
  unchanged (D3, option a).
- Review-By accepts skill literals (`TDD`, `Loop`, `code-review`,
  `manual`, `deferred`) and `label:YYYY-MM-DD` combos in both the audit
  and the INDEX generator; only dated forms feed overdue checks (D4).
- Drift digest gains a per-doc Triage commands block (`git log --grep`,
  `head -50 <path>`) (D5).
- Digest "Pending commit" notice lists scanned docs with uncommitted
  changes; regression test pins that verdicts always reflect the working
  tree, so adding frontmatter clears an orphan without committing (D6).
- `DOC_TYPE_ENUM` validation: unknown `type:` warns by default,
  `--strict-types` promotes it to a hard failure (D7).
- Orphan table gains a Suggested ID column inferred from the filename (D8).
- `generate-docs-index.mjs --continue-on-error`: renders a partial INDEX
  plus a "Skipped (schema violations)" section instead of hard-aborting;
  default CI behavior unchanged (D9).

## [v2026.07.04] — RFC-0002: docs hygiene and drift audit

Implements [RFC-0002](docs/rfc/RFC-0002-docs-hygiene-and-drift-audit.md)
([SPEC-0001](docs/specs/SPEC-0001-docs-hygiene-and-drift-audit.md)) in
response to a downstream triage brief documenting four drift classes:
orphan docs, false-done, stale-open, bulk frontmatter drift. The audit
REPORTS; the operator DECIDES — nothing is auto-fixed.

### Added
- `.aai/scripts/docs-audit.mjs`: classifies every prefixed doc under
  `docs/` (orphan / superseded / drifted / tracked-done / obsolete /
  tracked-open) and derives drift verdicts (`probable-false-done`,
  `probable-partial`, `probable-stale-open`) from frontmatter, AC tables,
  EVENTS.jsonl, and git evidence. Flags: `--check` (CI gate via exit
  code), `--quick` (counts only, no git probes), `--path`, `--strict`
  (enforce without config; intake post-save gate), `--no-event`.
- `.aai/scripts/lib/docs-model.mjs` + `lib/docs-audit-core.mjs`: shared
  doc-model parsers (extracted from the INDEX generator) and audit core.
- Optional committed config `docs/ai/docs-audit.yaml`
  (`legacy_until_date`, `stale_after_days`, `scan_exclude`,
  `backlog_globs`). Absent config means report-only — first runs never
  hard-fail legacy backlogs.
- `/aai-docs-audit` skill (`.aai/SKILL_DOCS_AUDIT.prompt.md` +
  `.claude/skills/aai-docs-audit/SKILL.md`) with an operator-approved
  interactive remediation mode for retroactive backfill.
- `docs/INDEX.md` sections: `Orphans (need triage)` and `Drift report`.
- `docs_audit` event type in `append-event.mjs` (counts payload), emitted
  best-effort by every non-quick engine run.
- `.aai/templates/DOCS_AUDIT_TEST_TEMPLATE.md`: portable CI gate wrappers
  (plain CI step, vitest, pytest).
- `tests/skills/test-aai-docs-audit.sh`: fixture-per-drift-class suite.

### Changed
- `SKILL_INTAKE.prompt.md` + all eight `INTAKE_*.prompt.md`: post-save
  template-compliance check (`--check --strict --path <artifact>`); an
  artifact cannot be reported saved while non-compliant.
- `SKILL_LOOP.prompt.md`: cheap `--quick` docs hygiene check once per
  tick, surfaced in the tick summary (never blocks).
- `VALIDATION.prompt.md`: step 8b done-transition assertion — a spec
  cannot move to `done` without a fully terminal, evidenced AC table.
- `SKILL_DOCTOR.prompt.md`: new CAT-11 Docs Hygiene category.
- `generate-docs-index.mjs`: now consumes the shared parser lib.

## [v2026.07.04] — RFC-0001: AC-level tracking and multi-dev STATE

Implements [RFC-0001](docs/rfc/RFC-0001-ac-tracking-and-multi-dev-state.md)
in three sequential PRs. Designed for zero breaking change in target
projects: the validation gate auto-detects opt-in by spec column, legacy
specs continue to behave exactly as before, and the STATE relocation
requires an explicit per-project migration step.

### Added
- Minimal frontmatter (`id`, `type`, `status`, `links`) on document
  templates: ISSUE, RFC, SPEC, REQUIREMENT, RELEASE, CHANGE, TECHDEBT,
  RESEARCH. Status enum: `draft | implementing | done | deferred | rejected | superseded`.
- SPEC_TEMPLATE: new "Acceptance Criteria Status" table with columns
  `Spec-AC | Description | Status | Evidence | Review-By | Notes`.
  Separate from the existing per-`TEST-xxx` lifecycle table.
- VALIDATION.prompt.md: AC STATUS GATE section with four rules
  (no silent partials, no unsubstantiated done, overdue Review-By blocks
  any PASS in the repo, anti-cheat minimum +14 days on Review-By).
- `.aai/scripts/generate-docs-index.mjs`: generates `docs/INDEX.md` with
  sections for Overdue / Active / Done / Drafts / Deferred / Blocked /
  Broken references / Rejected / Legacy. Tolerant to legacy docs. Marker
  discipline prevents overwriting hand-maintained INDEX.md.
- `.aai/scripts/append-event.mjs`: helper that appends a single audit
  event to `docs/ai/EVENTS.jsonl`. Event types: `ac_status`,
  `ac_evidence`, `defer_extended`, `doc_lifecycle`. Auto-fills `v`,
  `ts`, `actor`.
- `.aai/scripts/migrate-state-to-local.{sh,ps1}`: target-project
  migration helper. Untracks STATE.yaml + LOOP_TICKS.jsonl, adds
  gitignore entries, creates EVENTS.jsonl. Idempotent, dry-run flag,
  refuses dirty working tree, never auto-commits.
- `docs/ai/EVENTS.jsonl`: new shared append-only audit log.
- `.aai/scripts/install-pre-commit-hook.{sh,ps1}`: opt-in helper that
  installs a `.git/hooks/pre-commit` to auto-regenerate `docs/INDEX.md`
  when `docs/` changes.
- `SKILL_DOCTOR.prompt.md`: new CAT-10 health check for STATE migration
  consistency (gitignored vs tracked, missing EVENTS.jsonl).
- `aai-sync.{sh,ps1}`: auto-injects STATE.yaml and LOOP_TICKS.jsonl
  gitignore entries into the target `.gitignore` on every sync.

### Changed
- `docs/ai/STATE.yaml` and `docs/ai/LOOP_TICKS.jsonl` are now per-developer
  local (gitignored). Previously committed to git, this caused
  multi-developer merge conflicts. Cross-developer visibility moves to
  `docs/ai/EVENTS.jsonl` (committed, append-only).
- `SKILL_LOOP.prompt.md`, `VALIDATION.prompt.md`, `METRICS_FLUSH.prompt.md`:
  emit `ac_status`, `ac_evidence`, and `doc_lifecycle` events to
  `docs/ai/EVENTS.jsonl` via `append-event.mjs`. Emissions are best-effort;
  failure does not abort the primary operation.
- README.md: documented per-dev STATE policy, EVENTS.jsonl, and migration
  pointer; updated sync exclusion list to include `docs/rfc/`.
- `aai-sync.{sh,ps1}`: `docs/rfc/**` added to the documented project-owned
  exclusion list (implementation already never synced it).

### Migration (per target project)
1. `/aai-update` — pulls the new layer; gitignore entries auto-added.
2. `bash .aai/scripts/migrate-state-to-local.sh --dry-run` — preview.
3. `bash .aai/scripts/migrate-state-to-local.sh` — untrack STATE files.
4. Commit the resulting `.gitignore` change and the new `EVENTS.jsonl`.
5. `/aai-doctor` — verify migration completed cleanly.
6. (Optional) `bash .aai/scripts/install-pre-commit-hook.sh` to auto-regen
   `docs/INDEX.md` on every commit touching `docs/`.

Existing specs continue to validate exactly as before. The new AC STATUS
GATE activates only when a spec opts in by including a `Review-By` column
in its Acceptance Criteria Status table.

### Removed
- Nothing was removed. RFC-0001 is purely additive on the canonical layer.
- `docs/ai/STATE.yaml` and `docs/ai/LOOP_TICKS.jsonl` were untracked from
  the canonical repo (`git rm --cached`); the files remain on disk and
  continue to function as per-developer runtime state.

---

## Prior history

Earlier changes are recorded in `git log`. This CHANGELOG starts with
RFC-0001 — earlier features were tracked only in commit messages.

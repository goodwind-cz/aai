# Worktree Skill - Git Worktree Management

## Goal
Manage git worktrees for parallel isolated development without branch switching overhead.
Also provide the implementation-preparation gate that recommends worktree usage,
asks the user before creating one, and records an explicit inline override when
the user chooses to continue in the current working tree.

## Instructions

### Command: Recommendation Gate

Evaluate whether the current scope should use a worktree, then ask before any
worktree is created.

**Usage:**
```bash
/aai-worktree gate
```

**When invoked by orchestration:**
- Use this command when `worktree.recommendation` is `recommended` or `required`
  and `worktree.user_decision` is `undecided` (so is one whose `worktree.ref_id` is not this ride).
- `required` means strongly recommended for safety. The user may still explicitly
  override to inline mode, but the decision and risk must be recorded.
- A worktree is not required for code review. Review operates on a clean diff
  scope.

**Steps:**

1. **Read scope and recommendation**
   - Read `docs/ai/STATE.yaml`.
   - Read the linked frozen spec.
   - Capture:
     - `worktree.recommendation`
     - `worktree.rationale`
     - `implementation_strategy.selected`
     - target `ref_id`
     - base ref, defaulting to the current branch's upstream or `main`/`master`.

2. **If no blocking decision is needed**
   - If recommendation is `not_needed`: set `worktree.user_decision: inline`
     and keep `inline_review_scope` explicit if known.
   - If recommendation is `optional`: continue inline by default unless the user
     explicitly requested a worktree.
   - Update `docs/ai/STATE.yaml` and return.

3. **Ask the user for recommended/required isolation**

   Output exactly:

   ```text
   WORKTREE DECISION REQUIRED
   Scope: <ref_id>
   Recommendation: <recommended|required>
   Reason: <worktree.rationale>

   Options:
   w - Create a git worktree and continue there
   i - Continue inline in the current working tree
   p - Pause before implementation

   Question: Use a worktree for this scope?
   ```

   Stop and wait for the answer.

4. **If the user chooses worktree**
   - Run Setup Worktree using the current scope name and chosen base branch.
   - Ride already in the origin STATE (chosen after Planning): run `ride-handoff.mjs out` (see Setup Worktree) instead of `set-focus`; never copy STATE.yaml whole.
   - Update `docs/ai/STATE.yaml`:
     ```yaml
     worktree:
       user_decision: worktree
       ref_id: <ref_id>
       base_ref: <base>
       branch: <branch>
       path: <worktree_path>
       inline_review_scope: null
     ```
   - Append a `worktree_create` line to `docs/ai/METRICS.jsonl`.

5. **If the user chooses inline**
   - Run `git status --porcelain`.
   - Establish an explicit review scope:
     - Prefer the active spec's changed paths when known.
     - Otherwise use `git diff --name-only <base>...HEAD` for branch work.
     - Otherwise use `git diff --name-only` plus `git diff --staged --name-only`
       for local inline work.
   - If unrelated or ambiguous changes are present, ask one concise follow-up
     question for the exact paths/range to review. Do not implement until the
     review scope is clean.
   - Update `docs/ai/STATE.yaml`:
     ```yaml
     worktree:
       user_decision: inline
       ref_id: <ref_id>
       base_ref: <base-or-null>
       branch: null
       path: null
       inline_review_scope: <paths-or-diff-range>
     ```
   - Record a decision in `docs/ai/decisions.jsonl` with:
     `ref_id`, recommendation, rationale, user decision, review scope, and UTC timestamp.

6. **If the user chooses pause**
   - Set `project_status: paused`.
   - Keep `worktree.user_decision: undecided`.
   - Update `updated_at_utc`.
   - Stop.

**Strict rules:**
- Never create a worktree without explicit user confirmation.
- Never block code review only because no worktree exists.
- Inline mode is valid only with a clean explicit review scope.
- If protected paths are touched inline after a `required` recommendation, record
  the user's override before implementation starts.

### Command: Setup Worktree

Create a new worktree for a feature/task.

**Usage:**
```bash
/aai-worktree setup <task-name> [base-branch]
```

**Steps:**

1. **Validate Environment**
   ```bash
   # Check if in git repository
   git rev-parse --git-dir >/dev/null 2>&1

   # Check for uncommitted changes in current directory
   git status --porcelain
   ```

2. **Determine Base Branch**
   - Default: `main` or `master`
   - User can specify custom base: `develop`, `staging`, etc.

3. **Create Worktree**
   ```bash
   # Sanitize task name for branch
   task_name="feature/[sanitized-task-name]"

   # Determine worktree path (sibling directory)
   repo_name=$(basename $(git rev-parse --show-toplevel))
   worktree_path="$(git rev-parse --show-toplevel)/../${repo_name}-${task_name//\//-}"

   # Create worktree
   git worktree add "$worktree_path" -b "$task_name" "$base_branch"
   ```

4. **Seed the installed layer, then initialize AAI State in Worktree**

   Capture the absolute origin and linked-worktree paths before changing
   directories. The shared Node command copies this checkout's installed
   version/profile and skills. A failure stops setup before STATE, the
   registry/success report, or any role dispatch. Both bash and PowerShell
   invoke the same helper; neither runs sync or fetch here.

   Bash, after `git worktree add` succeeds:
   ```bash
   AAI_SOURCE_ROOT="$(git rev-parse --show-toplevel)"
   [[ -n "$worktree_path" && "$worktree_path" = /* ]] || exit 1
   AAI_TARGET_ROOT="$(cd "$worktree_path" && pwd -P)"
   # AAI_WORKTREE_SEED_GATE_BEGIN
   set -e
   if ! node "$AAI_SOURCE_ROOT/.aai/scripts/worktree-seed.mjs" --source "$AAI_SOURCE_ROOT" --target "$AAI_TARGET_ROOT"; then
     echo "WORKTREE SETUP STOPPED: installed AAI seed failed" >&2
     exit 1
   fi
   [[ -n "$AAI_TARGET_ROOT" && "$AAI_TARGET_ROOT" = /* ]] || exit 1
   cd "$AAI_TARGET_ROOT"
   mkdir -p docs/ai
   [ -f docs/ai/STATE.yaml ] && mv docs/ai/STATE.yaml docs/ai/STATE.yaml.pre-worktree
   node .aai/scripts/check-state.mjs --repair
   # AAI_WORKTREE_SEED_GATE_END
   # Mid-ride (origin STATE holds the ref), instead of set-focus below:
   # node "$AAI_SOURCE_ROOT"/.aai/scripts/ride-handoff.mjs out --ref "$ref_id" --worktree "$AAI_TARGET_ROOT" --state "$AAI_SOURCE_ROOT"/docs/ai/STATE.yaml
   ```

   PowerShell, after `git worktree add` succeeds (Windows PowerShell 5.1 and
   pwsh 7; quote paths containing spaces):
   ```powershell
   $AaiSourceRoot = (Resolve-Path -LiteralPath (& git rev-parse --show-toplevel)).Path
   $AaiTargetRoot = (Resolve-Path $worktree_path).Path
   # AAI_WORKTREE_PS_SEED_GATE_BEGIN
   & node (Join-Path $AaiSourceRoot '.aai/scripts/worktree-seed.mjs') --source $AaiSourceRoot --target $AaiTargetRoot
   if ($LASTEXITCODE -ne 0) { throw 'WORKTREE SETUP STOPPED: installed AAI seed failed' }
   Set-Location -LiteralPath $AaiTargetRoot
   New-Item -ItemType Directory -Force -Path 'docs/ai' | Out-Null
   if (Test-Path 'docs/ai/STATE.yaml') { Move-Item -LiteralPath 'docs/ai/STATE.yaml' -Destination 'docs/ai/STATE.yaml.pre-worktree' }
   & node '.aai/scripts/check-state.mjs' --repair
   if ($LASTEXITCODE -ne 0) { throw 'WORKTREE SETUP STOPPED: state initializer failed' }
   # AAI_WORKTREE_PS_SEED_GATE_END
   # Mid-ride: & node $AaiSourceRoot/.aai/scripts/ride-handoff.mjs out --ref $ref_id --worktree $AaiTargetRoot --state $AaiSourceRoot/docs/ai/STATE.yaml
   ```

   Run `/aai-update` in the primary checkout. Linked worktrees keep their
   installed snapshot. Reseeding from a changed origin refuses conflicts.
   In a linked worktree, the updater reports the primary path and changes no files.

   Initialize via the CANONICAL INITIALIZER — never `cp` the template by hand (a raw
   copy ships `updated_at_utc: TEMPLATE_PLACEHOLDER` and an empty work item —
   an invalid STATE that only fails later, at first dispatch).
   ```bash
   # The prior block has already seeded the layer, moved into the worktree,
   # and run check-state --repair to stamp a fresh STATE.
   # These writes target the NEW worktree's OWN docs/ai/STATE.yaml (the `cd`
   # above), never the originating tree's — a distinct file, so this is not
   # the D1 sole-agent carve (no dispatch, AAI_ROLE unset). Running this
   # whole skill INLINE, in the ORIGINATING tree, still needs D1
   # (.aai/SUBAGENT_CONTRACT.md) for any `docs/ai/STATE.yaml` write elsewhere
   # in this file; a dispatched subagent returns such a command under
   # `state_update_commands:` instead.
   # Worktree-specific fields via the canonical mutators (single-writer path):
   node .aai/scripts/state.mjs set-focus --type <type> --ref "$ref_id" --path "docs/issues/<intake>.md"
   node .aai/scripts/state.mjs set-worktree --user-decision worktree \
     --base-ref "$base_branch" --branch "$task_name" --path "$worktree_path"
   node .aai/scripts/check-state.mjs        # MUST pass before first dispatch
   node .aai/scripts/lib/session-lock.mjs acquire --pid "$PPID" --ref "$ref_id"  # CHANGE-0180 D5, round 8
   ```
   The final `check-state` is the gate: an incomplete init fails LOUDLY here,
   not silently at dispatch time. Set any field it still reports via the
   matching `state.mjs` mutator — never by hand-editing the file.
   `--pid "$PPID"` (round 8 / Codex P1, replaces the earlier `--pid "$$"`):
   an agent runs each of these commands as a SEPARATE one-shot shell, so
   `$$` inside that shell is a NEW pid that exits the instant the command
   returns — a lock keyed on it is already reclaimable by the time the next
   command runs, making the control inert in the real execution model.
   `$PPID` is that one-shot shell's PARENT — the harness process itself
   (Claude Code / Codex / Gemini CLI) — which lives for the WHOLE session,
   across every later one-shot `node` call, so the lock stays held until
   this session actually ends. HONEST LIMIT: on a harness whose one-shot
   command shell has no stable session-lived parent, this degrades to the
   same advisory-only liveness `$$` had. `acquire` claims this worktree for
   THIS session; exit 3 means a live session already holds it (named pid) —
   do not proceed in the same worktree. Released by Cleanup Worktree step 3
   below.

5. **Update Worktree Registry**
   - Create/update `.git/worktrees-registry.jsonl` in main repo
   ```jsonl
   {"timestamp":"2026-03-02T09:00:00Z","action":"create","task":"feature/login","path":"../repo-feature-login","branch":"feature/login"}
   ```

6. **Report Success**
   ```
   ✅ Worktree created:
   Path: $worktree_path
   Branch: $task_name
   Base: $base_branch

   Next steps:
   1. cd $worktree_path
   2. /aai-intake [your task description]
   3. Start development

   Or use: /aai-worktree switch $task_name
   ```

### Command: Switch / List Worktrees

- `/aai-worktree switch <task-name>` — resolve the path with `git worktree list`,
  then `cd` into it. If the name matches more than one path, ask which one.
- `/aai-worktree list` — `git worktree list --porcelain`. Flag any worktree
  untouched for 7+ days as a cleanup candidate.

### Command: Cleanup Worktree

Remove a completed or abandoned worktree. A merged ride: `/aai-merge <n>`
(archive-first, no force); the steps below serve abandoned worktrees.

**Usage:**
```bash
/aai-worktree cleanup <task-name>
```

**Steps:**

1. **Validate Cleanup**
   - Check if worktree has uncommitted changes
   - Check if branch has been merged
   - Ask for confirmation if unmerged

2. **Save Final State**
   ```bash
   # Archive STATE.yaml, then write the runs it holds that METRICS lacks
   # (merged branch: pull main first, or the runs it flushed are written twice)
   mkdir -p docs/ai/archive/worktrees
   a=docs/ai/archive/worktrees/STATE-[task-name]-[timestamp].yaml
   cp [worktree-path]/docs/ai/STATE.yaml "$a"
   node .aai/scripts/metrics-flush.mjs --recover-archives --include-focus --state "$a" --archive "$a"
   ```

3. **Remove Worktree**
   ```bash
   # Release the session lock BEFORE removal (CHANGE-0180 D5) — the lock
   # file lives under the worktree's own .git dir, so it must go first.
   # --pid must match the acquiring session's $PPID (Setup Worktree step 4,
   # round 8); a cleanup run from a DIFFERENT session passes that recorded
   # pid instead (see `session-lock.mjs status` for the currently-held pid).
   ( cd [worktree-path] && node .aai/scripts/lib/session-lock.mjs release --pid "$PPID" )

   git worktree remove [worktree-path]

   # Or force if needed (after confirmation)
   git worktree remove --force [worktree-path]
   ```

3b. **Sweep Ride Resources** (dry run first; a null ref refuses)
   ```bash
   a=docs/ai/archive/worktrees/STATE-[task-name]-[timestamp].yaml
   ref=$(awk '/^current_focus:/{b=1;next} b&&/^[^ \t#]/{exit} b&&/^[ \t]+ref_id:/{gsub(/^[ \t]+ref_id:[ \t]*|["\047]|[ \t]*$/,"");print;exit}' "$a")
   node .aai/scripts/ride-sweep.mjs --ref "$ref"
   node .aai/scripts/ride-sweep.mjs --ref "$ref" --apply
   ```

4. **Delete Branch (Optional)**
   ```bash
   # Ask user if they want to delete branch
   git branch -d [branch-name]

   # Or force delete
   git branch -D [branch-name]
   ```

5. **Update Registry**
   ```jsonl
   {"timestamp":"2026-03-02T10:00:00Z","action":"cleanup","task":"feature/login","path":"../repo-feature-login","merged":true}
   ```

6. **Report**
   ```
   ✅ Worktree cleaned up:
   Task: feature/login
   Branch: [deleted/kept]
   Archived state: docs/ai/archive/worktrees/STATE-feature-login-20260302.yaml
   ```

### Command: Sync Worktree

`/aai-worktree sync` — `git fetch origin`, then
`git rebase origin/<base-branch>` (base from `worktree.base_ref` in
`docs/ai/STATE.yaml`, else `main`). On conflict, report the conflicting paths
and block until they are resolved; never auto-resolve.

## Token Optimization

### Benefits

1. **No Context Pollution**
   - Each worktree has clean STATE.yaml
   - No need to track "which branch am I on?"
   - Reduced cognitive load

2. **Parallel Development**
   - Multiple agents can work simultaneously
   - No waiting for others to finish

3. **Quick Switching**
   - `cd` vs `git stash && git checkout && git stash pop`
   - Faster iteration

## Best Practices

The recommendation levels (`required` / `recommended` / `optional` /
`not_needed`) and the criteria that select them have ONE home:
`.aai/PLANNING.prompt.md` step 8. Read them there; do not restate them here.
Branch-to-path naming is the sibling-path convention in Setup Worktree step 3.

## Safety & Error Handling

`git worktree remove` refuses on a dirty tree and `git branch -d` refuses on an
unmerged branch, so let git do the checking. What git does NOT protect:

- **Archive `STATE.yaml` BEFORE `git worktree remove`** (Cleanup step 2 before
  step 3), with its `metrics-flush.mjs` line. Doing it in the other order destroyed
  unrecoverable metrics (`docs/knowledge/LEARNED.md` 2026-07-16/17); nothing enforces the ordering.
- Never pass `--force` to `git worktree remove` or `-D` to `git branch` without
  an explicit user confirmation naming what will be lost.

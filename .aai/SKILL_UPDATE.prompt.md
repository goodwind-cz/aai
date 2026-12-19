# Update AAI Layer

## Goal
Refresh the current project's vendored AAI layer from the canonical repo's `main`,
then report what changed and the recommended follow-up — in one deterministic run.

## Usage
```bash
/aai-update                      # sync from goodwind-cz/aai@main
/aai-update --dry-run            # show the plan, change nothing
/aai-update --repo OWNER/NAME    # alternate upstream (slug, URL, or local checkout path)
/aai-update --ref BRANCH         # non-default ref
```

## Instructions

The whole update flow is scripted. Do NOT re-implement clone/sync/cleanup by hand
and do NOT narrate the steps — run the one script and relay its output.

1. From the target project root, run the script for the current OS, forwarding the
   user's flags verbatim (`--dry-run`, `--repo <slug|url|path>`, `--ref <branch>`,
   `--keep-temp`, `--force`):

   ```bash
   .aai/scripts/aai-update.sh            # bash / macOS / Linux
   ```
   ```powershell
   .aai/scripts/aai-update.ps1           # PowerShell / Windows
   ```

   Both launchers run .aai/scripts/aai-update.mjs and need Node.js 22 or later.

   The script handles everything: auth-aware clone of `main` (gh → git fallback),
   the canonical-repo guard, running `aai-sync`, post-sync evidence (changed files,
   AAI_PIN, conflict advisory), and temp cleanup.

2. Relay the script's output as a SHORT report — do not paste the full sync log.
   Surface only: target path, upstream + ref, sync vs dry-run, changed-file count
   (and notable paths), any conflict-advisory path, the DOCTOR verdict (or
   DOCTOR-REPORT SKIP) line + report path, the Remote branch cleanup lines (stale
   origin refs removed, gone branches with their `git branch -d` commands) or the
   REMOTE-PRUNE SKIP line, and the recommended next command. You never delete a branch for the user.

3. If the script exits non-zero, report the cause plainly and stop:
   - exit 2 = refused (this looks like the canonical AAI repo; use normal git, or `--force`)
   - exit 3 = upstream fetch failed (auth/network — an access issue, not a missing repo)
   - exit 4 = source is malformed (sync script missing in the fetched source)
   - exit 1 = an unknown argument, a missing flag value, or Node.js missing (the message says which)

4. After a successful sync, the updater installs the AAI Git hook set before running Doctor.
   Relay any installer warning with the Doctor result.
   The updater runs Doctor even if Git hook installation fails.
   Both launchers run .aai/scripts/install-pre-commit-hook.mjs and need Node.js 22 or later.
   It installs THREE hooks into the directory git resolves: the docs-index
   pre-commit hook (AAI:INDEX-AUTOGEN), a reference-transaction hook
   (AAI:REF-GUARD) that refuses any refs/heads/main update in this
   repository unless AAI_GIT_WRITE=1 is set on that command, and a pre-push
   hook (AAI:CLOSE-GATE). A recorded `ref_guard: declined` in
   docs/ai/docs-audit.yaml is honoured: the ref-guard is skipped, not
   re-armed. The installer is idempotent per hook, checks every slot before
   writing any, and WITHOUT `--force` refuses to overwrite a foreign hook
   in any slot, so a refusal installs nothing. Therefore:
   - installed / already present → report one line naming the hooks: "AAI
     git hooks installed (docs-index pre-commit, AAI:REF-GUARD reference-
     transaction, AAI:CLOSE-GATE pre-push). Decline the ref-guard:
     install-pre-commit-hook.sh --decline-ref-guard."
   - non-zero exit (a foreign hook exists in a slot) → treat as NON-FATAL; do
     not pass `--force`, do not clobber. Report once, naming the slot(s):
     "Existing non-AAI hook left untouched — merge manually or re-run with --force."
   Skip this step entirely on --dry-run.

## Safety
- Never auto-commit. Stop after reporting the diff and next steps; the user commits.
- If a conflict advisory was written, tell the user to review it before committing.
- The script preserves project-specific files via aai-sync's rules — never hand-copy
  or hand-overwrite vendored files to "fix" an update.

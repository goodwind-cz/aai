---
id: aai-update
type: product
capability: aai-update
status: current
delivered_by:
  - CHANGE-0137
  - update-doctor-field-report
  - CHANGE-0138
  - spec-doctor-honesty-batch
  - doctor-honesty-batch
  - aai-update-gitignore-drift-reconcile
  - sync-prune-retired-skill-wrappers
  - update-prunes-stale-remote-branches
  - first-impression-after-install
  - core-install-script-skills-and-prompt-flag
spec: docs/specs/SPEC-0124-spec-update-doctor-field-report.md
updated: 2026-12-30
---

# `/aai-update` refreshes the vendored AAI layer and ends with a doctor field report

## What it does

`/aai-update` is the one-command refresh of a project's vendored AAI layer:
it materializes the canonical AAI repository's `main` (or a chosen ref),
runs the layer sync into the current project, and prints concise post-sync
evidence with changed files, the updated AAI pin, and any conflict advisory.
The summary compares the contents of `.aai/` before and after the sync, including
files excluded by Git. It lists added, modified, and removed files. An update that
only refreshes the pin's timestamp or temporary source path leaves the vendored
change list empty. For other project paths, the summary shows Git's working-tree
status. The summary identifies any scope it could not verify. The updater
leaves commits to the user.

As of CHANGE-0137, every successful update also closes the fleet-evidence
loop: after the sync, the update runs the freshly vendored environment
doctor and persists a provenance-stamped **doctor field report** on the
machine where the update ran. CI can never cover every platform — the
downstream fleet is the real test bed, and the update is the one moment
every fleet machine reliably passes through. The report is an ordinary
markdown file the user can attach when filing an issue, so "what exactly
does this machine look like" is a file, not a debugging session.

## How to use it

```bash
/aai-update                      # sync from the canonical repo's main
/aai-update --dry-run            # print the plan, change nothing
/aai-update --repo OWNER/NAME    # alternate upstream (slug, URL, or local path)
/aai-update --ref BRANCH         # non-default ref
```

Under the hood the skill runs `.aai/scripts/aai-update.sh` (bash/macOS/Linux)
or `.aai/scripts/aai-update.ps1` (Windows). After a successful sync, the
updater runs the freshly synced AAI Git hook installer. The installer preserves
foreign hooks and honors a recorded ref-guard opt-out. If installation fails,
the update reports it and continues to Doctor, which inspects the resulting
hook state. A dry-run skips both steps.

The update tail prints a `## Doctor field report` section with exactly one
line giving the verdict and report path:

```
DOCTOR CLEAN - full report: docs/ai/reports/doctor-20260813T101500Z-myhost.md
```

or a named skip (`DOCTOR-REPORT SKIP <reason> - update unaffected`). When
filing an issue about a broken or odd environment, attach the newest
`docs/ai/reports/doctor-*.md` file.

The dial lives in `docs/ai/update-config.yaml`:

```yaml
post_update_doctor: on   # default; "off" prints a named disabled-by-config line
```

An absent file or key means on. An unknown value warns on stderr and behaves
as on. A dry-run never runs the doctor.

As of CHANGE-0138 the config handling is honest about degraded shapes:

- **BOM tolerance.** A UTF-8 byte-order mark (BOM) at the very start of
  `docs/ai/update-config.yaml` no longer hides a first-line key from the
  column-0 parsers — both `update-doctor-report.mjs` and `update-check.mjs`
  strip exactly one BOM at index 0 (a BOM byte sequence on any later line is
  ordinary content, not a BOM). The two parsers carry a byte-identical strip
  and are pinned together — neither side can be fixed or reverted alone.
- **Exists-but-unreadable config.** A config path that exists but cannot be
  read (any read error other than not-found, e.g. a directory at the config
  path) emits exactly one named stderr `WARNING` carrying the path and the
  error code, and still behaves as on — never a silent default. An absent
  file stays silent (that is the documented default, not a degradation).
- **Prune failures.** When retention pruning cannot delete one or more
  shaped reports, the run emits at most ONE stderr line —
  `update-doctor-report: WARNING retention prune failed for <path> (<code>)`
  with ` and <n> more` appended when several failed — never one line per
  file and never silence. The budget is one prune line plus one config line
  per run, so a fully degraded run adds at most two stderr lines while
  stdout keeps its exactly-one-line contract and the exit code stays 0.

## Runtime `.gitignore` reconciliation

Every sync now reconciles the runtime-sidecar `.gitignore` block — the
per-developer AAI spool paths (`docs/ai/STATE.yaml`, `docs/ai/LOOP_TICKS.jsonl`,
`docs/ai/{briefs,reports,tdd,validation,friction,archive,locks,loop}/**`, and
related agent-skill entries) — the same block CHANGE-0115 already seeded at
bootstrap time. Previously this only happened on the bash sync path
(`aai-sync.sh`); the PowerShell path (`aai-sync.ps1`) had no equivalent, so a
project pinned before that sync-side fix, or synced only from Windows, could
run `/aai-update` repeatedly and still see per-developer runtime files show up
as untracked in `git status`. Both engines now read the same single data file,
`.aai/system/RUNTIME_IGNORE.list`, through one shared reconcile per language
(`.aai/scripts/lib/gitignore-block.sh` for both bash entrypoints; an
equivalent PowerShell-5.1-safe block in `aai-sync.ps1`), so the two engines
cannot drift apart again. The reconcile is idempotent (a pattern already
present is never duplicated), preserves every pre-existing user entry in the
target `.gitignore` verbatim, and degrades to a named skip (never a hard
failure) when the shared list or library file is missing.

## Retired template skill wrappers are removed

The sync copies `.claude/skills/` and `.agents/skills/` entry by entry and
keeps every entry the target has on its own, so a project's own skills
survive. Before this change that also kept a template skill that upstream
had retired (for example `aai-decapod`): its `.aai/SKILL_<NAME>.prompt.md`
was removed, but the wrapper stayed in the skill menu and answered
`SKILL_<NAME> not found` when invoked.

Both engines (`aai-sync.sh` and `aai-sync.ps1`) now remove such an entry,
and only when every condition holds:

- the name is absent from the source tree and matches `^aai-[a-z0-9-]+$`
  (never `aai-project-*`);
- the entry is a real directory (not a symlink) holding exactly one regular
  file named `SKILL.md`, 1 to 65536 bytes, with no NUL byte;
- that file has the template shim shape: frontmatter `name:` equal to the
  directory name, optional `<SUBAGENT-STOP>` block, the single "Read the file
  `.aai/SKILL_<X>.prompt.md` ..." line and the matching "not found" line,
  compared byte-exactly (only CR bytes and trailing blank lines are ignored);
- the referenced `.aai/SKILL_<X>.prompt.md` does not exist in the source layer.

Each removal prints `CLEAN removed retired skill wrapper: <path>` and is
listed with the other sync deletions in the advisory. Anything else —
project skills, hand-edited wrappers, multi-file skill directories, entries
whose prompt is still shipped, hidden or non-ASCII names — is kept exactly as
before.

## The core profile installs only skills that work

`--profile core` leaves out the prompts of the extended set. It now also leaves
out the skill wrappers that would only point at such a prompt, in all four skill
directories (`.claude`, `.codex`, `.gemini`, `.agents`). A core re-sync over an
older install removes the wrappers left from before, prints
`PROFILE prune (its prompt is not in core): <path>` for each and lists them with
the other deletions in the advisory.

- Only a template wrapper is removed: the shape described above, naming the same
  prompt as the shipped one. Its description may be an older one.
- Anything else under a shipped name is the project's: another text, another
  prompt, or a file next to `SKILL.md` that differs from the shipped one. It is
  not changed, and one `PRESERVE project skill` line names it.
- A wrapper of exactly the template shape in which the project changed only the
  frontmatter, such as the description, cannot be told from an older template
  and is removed. Until now the sync overwrote it.
- The lists of skills in `SKILLS.md`, `.codex/skills/README.md` and
  `.gemini/skills/README.md` leave out the same skills.
- `--profile extended` installs every wrapper again.
- `aai-overview` and `aai-factory-report` run a script, not a prompt, and the
  core profile leaves out their scripts. So it leaves out these two as well and
  prints `PROFILE prune (its script is not in core): <path>` when it removes one.
  Only a text AAI shipped is removed, line ends aside. A copy with any edit, the
  description included, or with another file next to it stays.

## Remote branch cleanup

After the doctor report, a real (non-preview) update cleans up the target
project's copies of branches that were deleted on `origin`. It runs
`git -c gc.auto=0 -c maintenance.auto=false fetch --prune --refmap= --no-recurse-submodules --no-tags --quiet origin`
with only the configured fetch refspecs whose destination is under
`refs/remotes/origin/`, so it can remove nothing outside that namespace; `--refmap=` keeps git from
also applying configured refspecs that point elsewhere (a local branch is never
rewritten) and submodules are not fetched. It prints:

```
## Remote branch cleanup
- Stale remote-tracking refs removed: <n> (git fetch --prune origin)
- Local branches with a gone upstream: none
```

When local branches track an upstream that no longer exists, the last line
counts them and one `  git branch -d <name>` line follows per branch. The
updater deletes no local branch, never touches tags, `refs/aai/*`, the remote
host or the git config (no `fetch.prune`). A dry-run prunes nothing. Without
an `origin`, without a usable refspec, when the fetch fails or exceeds 120 s,
or on any internal error, the step prints exactly one
`REMOTE-PRUNE SKIP <reason> - update unaffected` line and the update result
and exit code stay unchanged.

## Data model

- `docs/ai/reports/doctor-<yyyymmdd>T<HHMMSS>Z-<machine>.md` — the field
  report: a provenance header (UTC timestamp; AAI version and commit from
  `.aai/system/AAI_PIN.md`, falling back to `docs/ai/AAI_VERSION.md`, else
  the literal `UNKNOWN`; platform string with the node version; sanitized
  hostname tag; the doctor's exit code, verdict and issue count) followed by
  the doctor's full `--json` document verbatim in one fenced block, so
  reports from multiple machines are directly comparable. The directory is
  runtime-ignored by the vendored `.gitignore` — a report never dirties the
  project tree. Retention: only the newest 10 files of exactly that name
  shape are kept; sync-conflict advisories and validation reports in the
  same directory are never touched.
- `docs/ai/update-config.yaml` gains the `post_update_doctor: on|off` key
  (column-0 scan, same discipline as the existing `mode:`/`throttle_hours:`
  keys, which are unaffected).
- `.aai/system/RUNTIME_IGNORE.list` — the single data file both engines read
  to seed/reconcile the runtime-sidecar `.gitignore` block. Its header names
  every script that actually reads it; edits should keep header and reality
  in sync.

## Interfaces and contracts

- `.aai/scripts/aai-update.sh` / `.aai/scripts/aai-update.ps1` — exit codes
  unchanged by this feature (0 success, 2 refused inside the canonical repo,
  3 upstream fetch failed, 4 malformed source). The doctor postamble can
  never change the update's exit code: any failure in it degrades to exactly
  one named `DOCTOR-REPORT SKIP <reason>` line.
- `node .aai/scripts/update-doctor-report.mjs [--root <path>] [--config
  <path>] [--doctor <path>] [--timeout-ms <n>] [--max-reports <n>]` — the
  one shared engine both entrypoints call. Exit 0 for every runtime outcome,
  2 only for a CLI usage error. Prints exactly one stdout line per run. The
  doctor spawn is bounded (default 240 s); a doctor exit 1 (FAIL findings)
  still writes the report — that is exactly the machine the fleet wants a
  report from.
- Zero network, zero LLM calls, no dependency beyond node (which the doctor
  itself already requires).
- `.aai/scripts/lib/gitignore-block.sh` — the shared bash reconcile function
  both `aai-bootstrap.sh` and `aai-sync.sh` source; marker detection is by
  prefix (`# AAI runtime sidecars`) so legacy marker text never produces a
  duplicate. Exit 0 always; a missing list or library degrades to a named
  skip line, never a hard failure.

## Limits and non-goals

- The remote branch cleanup fetches over the network the project's `origin`
  already uses; an ssh passphrase or host-key prompt can hold it until the
  120 s timeout. It lists gone branches but never deletes them.
- Rollout lag is inherent: the update executes the pre-update copy of the
  entrypoint, so the first update that vendors this feature does not yet run
  it — the first report appears on that machine's second update.
- The report captures the machine at update time; a machine that breaks
  later is invisible until its next update.
- Nothing is uploaded anywhere: the report is a local file, and attaching it
  to an issue is a deliberate human act.
- Two updates within the same second on one machine overwrite one report
  file (whole-file write, no interleaving).
- The reconcile stops the runtime-ignore block from growing further; it does
  not collapse marker lines a project already accumulated from past syncs
  before this fix.
- Real Windows PowerShell 5.1 semantics for the new `aai-sync.ps1` block are
  covered by the `windows-5_1` CI job, not by local development (which runs
  pwsh 7).

## Links

- Request: docs/issues/CHANGE-0137-update-doctor-field-report.md
- Spec: docs/specs/SPEC-0124-spec-update-doctor-field-report.md
- Request (gitignore reconciliation): docs/issues/ISSUE-0076-aai-update-gitignore-drift-reconcile.md
- Spec (gitignore reconciliation): docs/specs/SPEC-0157-spec-aai-update-gitignore-drift-reconcile.md
- Validation evidence: docs/ai/reports/ (gitignored runtime directory —
  evidence lands per ride, not committed)
- Request (retired wrappers): docs/issues/ISSUE-0104-sync-prune-retired-skill-wrappers.md
- Spec (retired wrappers): docs/specs/SPEC-0237-spec-sync-prune-retired-skill-wrappers.md
- Doctor engine: docs/product/aai-doctor.md

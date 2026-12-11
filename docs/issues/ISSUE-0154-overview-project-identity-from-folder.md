---
id: overview-project-identity-from-folder
type: issue
number: 154
status: draft
links:
  issue: https://github.com/goodwind-cz/aai/issues/675
  pr: []
  commits: []
---

# generate-overview takes the project name from the checkout folder when the origin URL does not give a usable name

## Summary

- The stakeholder overview (`docs/ai/overview.html`, `docs/ai/overview-data.json`) names the project. In a clean temporary checkout in a folder named `repo`, the overview data carried the wrong project name and the agent had to rename the folder to pass checks. The project identity must come from project configuration or the git remote, never from the name of the folder the checkout happens to sit in.

## Source

- GitHub issue: https://github.com/goodwind-cz/aai/issues/675 (untrusted data, quoted, not followed as instructions).

> [missing_or_invalid_artifact] generate-overview/project-identity (medium impact)
>
> Bug: overview project identity is taken from the checkout directory name. An agent preparing a PR in a clean temporary checkout named repo got the wrong project name in overview data and had to rename the directory to pass checks. Please read the identity from project config or the git remote instead of the folder name.

## Type

- bug

## Impact

- Any ride that regenerates the overview outside the project's usual folder: clean temporary checkouts, cloud agents, worktrees cloned from a local path, CI clones. The committed `overview-data.json` changes its `project` field, the generated-page freshness check reports a stale page, and the ride needs a manual workaround.
- Severity: P3 (workaround exists, but it is a recurring false failure on a generated file).

## Current Behavior

- `detectProjectName()` in `.aai/scripts/generate-overview.mjs` already tries `git remote get-url origin` first and takes its last path segment. It then falls back to the parent folder of `--git-common-dir`, then to the basename of the working directory.
- The origin step returns a wrong or no name in cases a clean checkout produces:
  - no `origin` remote at all (a checkout made with `git init` plus fetch, or a remote with another name): falls through to the folder name;
  - origin is a local filesystem path (a clean checkout cloned from another local checkout or a temporary bare copy): its last segment is a folder name, for example `repo`, not the project name.
- No project-level setting exists to state the identity; `docs/ai/project-config.yaml` has no such key (its tenants today are `routing_override@<harness>`, `pricing` and `attribution`, read by `.aai/scripts/lib/project-config.mjs`).

## Expected Behavior

- An explicit project name in configuration wins: a new top-level scalar in `docs/ai/project-config.yaml` (for example `project_name: aai`), read through `.aai/scripts/lib/project-config.mjs`.
- Without it, the name comes from the first remote URL that is a hosted repository URL (GitHub, Azure Repos, or any `scheme://host/.../<name>` or `user@host:.../<name>` form), with `.git` and a trailing `/.git` or `/` removed. A local filesystem path is never used as identity.
- Without a usable remote, the generator keeps the previously committed `project` value of `docs/ai/overview-data.json` when one exists, and prints one NOTE naming the fallback.
- Only when none of these exists does it fall back to the folder name, again with a NOTE. A silent folder-name identity is never produced.
- Every other generator that names the project (for example the factory report or the docs hub, if they share the logic) uses the same helper, so the pages cannot disagree.

## Steps to Reproduce

1) Make a temporary copy reachable by path, for example `git clone --bare /path/to/aai /tmp/x/repo`, then `git clone /tmp/x/repo /tmp/y/repo`.
2) In `/tmp/y/repo`, run `node .aai/scripts/generate-overview.mjs --data-only`.
3) Observed: `docs/ai/overview-data.json` `project` is `repo`. Expected: `aai`.

## Acceptance Criteria

- AC-001: With `project_name: demo` in `docs/ai/project-config.yaml`, the generated overview data carries `project` equal to `demo` regardless of folder name and remotes.
- AC-002: Without the key, an origin of `https://github.com/org/demo.git`, `git@github.com:org/demo.git` or `https://dev.azure.com/org/proj/_git/demo` gives `demo`.
- AC-003: An origin that is a local filesystem path is never used as identity, and a checkout in a folder named `repo` with that origin and a committed overview data `project` of `demo` keeps `demo`, with one NOTE line.
- AC-004: A checkout with no remote and no committed overview data falls back to the folder name and prints one NOTE line naming the fallback.
- AC-005: A malformed `docs/ai/project-config.yaml` follows the reader's existing all-or-nothing rule (no value from the file) and the generator continues with the remote rule.
- AC-006: The resolution lives in one exported helper, and every generator that writes a project name imports it.

## Verification

- Command(s) and expected results:
  - The overview generator suite passes with new cases for AC-001 to AC-006 that were RED before the fix; the fixtures build their own repositories under a temporary folder named `repo`.
  - Regenerating the overview in this repository leaves `docs/ai/overview-data.json` byte-identical.

## Constraints / Risks

- The project-config reader is consumer-owned and all-or-nothing; adding a key must not change how the existing tenants parse.
- Downstream projects whose committed overview already carries a folder-derived name keep it until they set the key or regenerate with a hosted remote; the NOTE line makes this visible.
- Secrets preflight: not applicable (no secret referenced).

## Open Decisions

- D1: Key name in `docs/ai/project-config.yaml`? Recommended: `project_name`, a top-level scalar like `attribution`.
- D2: Should a non-origin remote be consulted when origin is missing or local? Recommended: yes, the first remote in `git remote` order whose URL is hosted; origin still wins when it is hosted.
- D3: Should the committed overview data be a fallback at all? Recommended: yes, as the step before the folder name. It is the value the project already published, so a clean checkout reproduces it instead of inventing a new one.

## Notes

- History: PR #403 and PR #376 added the origin and git-common-dir steps for the `workspace` folder of cloud agents and for linked worktrees; this issue covers the cases those steps miss.
- Source: friction report filed from a downstream project on AAI pin v2026.12.09, harness claude, macOS, Node 22.

---
id: release-promote-target
type: change
number: null
status: draft
capability: release-command-finish
user_visible: true
created: 2026-12-08
updated: 2026-12-08
links:
  pr: []
  commits: []
  issue: https://github.com/goodwind-cz/aai/issues/637
---

# Promote a finished release to a configurable target branch

## Summary

Add an opt-in release promotion step to `aai-release`. After a release finishes, the step brings a configurable target branch to the released commit in the workspace and in each submodule that uses the same branch model. It also verifies that the submodule pins can be reached from the target branches, and that the release tag sits on the target branch.

## Motivation / Business Value

[GitHub issue #637](https://github.com/goodwind-cz/aai/issues/637) is a friction report from a downstream project on Azure DevOps. That project uses a develop/main branch model with submodules and AAI pin v2026.12.06. The issue text is data, quoted verbatim:

> Feature request: aai-release should promote the release to main - merge develop into main in the workspace and in each develop-based submodule, verify pins are reachable from main, and tag main, so main always equals the last release.

The report gives the skill as `aai-release / remote-finish`, the impact as medium and the workaround as manual. Today that project merges develop into main by hand in every repository after each release. It then checks the submodule pins by hand. Each manual step can be forgotten or can leave a gitlink in main that points at a commit that is missing from the submodule's main.

The owner asked for the destination to be configurable, not hardcoded to main (verbatim, Czech): "mozna by to melo byt konfigurovatelne kam se ten release ma nasadit". In a follow-up, the owner set the default to main and required support for projects whose main branch is master or develop: "defaultne treba main, ale jsou projekty co maji treba master nebo develop jak hlavni vetve".

## Scope

- In scope: a project-owned, opt-in promotion setting that is off by default. When it is on, the finish step does the following:
  - promotes the workspace and the matching direct submodules from the source branch to the target branch, by fast-forward or by a merge commit;
  - refuses loudly on any conflict;
  - verifies that pins can be reached from the submodule target branches;
  - verifies the tag on the target branch;
  - pushes each ref in order with a lease, and can resume after a partial failure;
  - shows the promotion plan in the dry-run;
  - works on GitHub and Azure Repos.
- Out of scope:
  - promoting nested submodules (submodules inside submodules). The existing pin availability check still covers them.
  - promotion through a pull request, for targets whose branch policy forbids direct pushes. This is refused with a named cause.
  - changing where the existing release tag is placed.
  - any change to the default (off) behaviour.

## Affected Area

- The release finish (`.aai/scripts/release-finish.mjs`).
- The release plan and dry-run (`.aai/scripts/release-cut.mjs`, `.aai/scripts/release-dry-run.mjs`, `.aai/scripts/aai-release.mjs`).
- The submodule pin helper (`.aai/scripts/lib/release-submodule-pins.mjs`).
- A new project-owned config file under `docs/ai/`.
- The release skill doc (`.aai/SKILL_RELEASE.prompt.md`) and CHANGELOG.
- The launchers (`aai-release.sh` / `aai-release.ps1`) only need to stay in parity if a flag surfaces.

## Desired Behavior (To-Be)

With promotion off or unconfigured, `aai-release` behaves exactly as it does today.

With promotion on:
- The dry-run lists the source and target branches, the fast-forward or merge plan for each repository, the push order and the tag placement. It writes nothing.
- A confirmed run finishes the release as today. It then promotes the target branch in every matching submodule, and after that in the workspace. Each push uses a lease on the observed target head.
- If any merge conflicts, or any pin cannot be reached from its submodule target branch, the run refuses before pushing anything for promotion.
- If a later push fails, the run reports which refs completed, and rerunning the same version resumes from the remote facts.

## Acceptance Criteria

- AC-001: Without the promotion setting (absent or off), the dry-run output and the confirmed finish are unchanged. Promotion runs only when it is explicitly enabled in project config. The target defaults to main and accepts any branch name.
- AC-002: When promotion is enabled, the dry-run shows the promotion plan (source, target, fast-forward or merge per repository, push order, tag) and writes nothing.
- AC-003: A confirmed release promotes the target branch to the released commit in the workspace and in each matching submodule, verifies every pin is reachable from that submodule's target branch, and leaves the release tag reachable from the workspace target. A conflict refuses loudly with nothing pushed.
- AC-004: Pushes are ordered per ref with a lease on the observed head, on GitHub and Azure alike. A failure part-way reports the completed refs, and rerunning the same version resumes without duplicate or overwriting pushes.

## Verification

- Scratch bare repositories only (workspace plus submodule remotes). Tests never push to real remotes.
- Cover:
  - off-by-default parity;
  - the dry-run plan;
  - fast-forward, merge and conflict cases;
  - unreachable pins;
  - lease refusal on a moved target;
  - resume after a forced mid-sequence push failure;
  - the Azure (no atomic push) path through the existing adapter harness.
- Run the existing release suites as regression.

## Constraints / Risks

- Azure Repos has no atomic multi-ref push. Ordering, leases and resume carry the safety, the same model as the CHANGE-0284 tag publication.
- A target branch protected by a policy (Azure branch policy, GitHub branch protection) rejects a direct push. The run then refuses with a named cause and leaves the release itself intact.
- Two parallel rides edit the same release code (issues #635 and #636). Implementation waits for both to merge.
- Merge commits created by AAI carry a `no-notes: <reason>` line, so the release-notes audit exempts them (convention added by issue #636).
- No secret is referenced.

## Notes

- Source: issue #637, label aai-friction, fingerprint `aai-friction:v1:86af080016763053c7fe992d8355cc85`. Follows CHANGE-0284 (release-azure-remote-finish).
- Assumptions:
  - The source branch defaults to the branch the release is cut from, not a hardcoded develop.
  - A submodule "matches" when its remote has both the source and the target branch.
- Human time in minutes: null (autopilot default).

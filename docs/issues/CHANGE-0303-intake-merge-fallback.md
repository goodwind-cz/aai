---
id: intake-merge-fallback
type: change
number: 303
status: done
links:
  pr:
    - 708
  commits:
    - 78aeee00
---

# Intake PR merges itself without the "Allow auto-merge" setting

## Summary
- When GitHub auto-merge cannot be enabled on an intake-only documentation PR, `intake-doc-submit.mjs` waits for the PR's checks itself and merges the PR with a pinned squash merge once they pass. It never uses `--admin` and never bypasses branch protection.
- A per-project setting `intake.merge` (`auto`, `wait`, `local`) chooses the merge behaviour, and a second setting in the same section caps how long the helper waits for checks.

## Motivation / Business Value
- Current rule (context): SPEC-0377 D1/D3 (`docs/specs/SPEC-0377-spec-intake-lands-on-main.md`, lines 26-38) makes every `/aai-intake` open an intake-only PR and request `gh pr merge --auto --squash`. When the host refuses auto-merge, the helper exits 4 and the PR waits for a human (`.aai/scripts/intake-doc-submit.mjs` lines 357-366).
- Most downstream projects where AAI is installed do not have "Allow auto-merge" enabled. There every intake exits 4 and waits for a human, which defeats the goal that every intake lands on `main` at once. The owner does not want every project to need a repository setting.

## Scope
- In scope:
  - A wait-and-merge fallback in `intake-doc-submit.mjs` when auto-merge cannot be enabled: wait for the PR's checks, then `gh pr merge --squash --match-head-commit <submitted head>`.
  - The same host-side file-list guard as the auto-merge path, reused, before any merge.
  - The project setting `intake.merge` with `auto` (default), `wait` and `local`, and a configurable wait cap in the same section, in `docs/ai/project-config.yaml` read by `.aai/scripts/lib/project-config.mjs`.
  - Product doc, user docs, the SKILL_INTAKE/INTAKE_COMMON wording that describes exit 4 or auto-merge, and a CHANGELOG `## [unreleased]` heading.
- Out of scope:
  - Changing any repository's settings.
  - The aai-live dashboard (a separate ride follows).
  - Azure Repos behaviour beyond keeping today's exit 4.
  - Any refactor noticed on the way (recorded as a follow-up instead).

## Affected Area
- `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/lib/project-config.mjs`, `.aai/scripts/lib/platform-adapter.mjs` (GitHub release adapter, read-only use of existing methods where possible).
- `.aai/SKILL_INTAKE.prompt.md`, `.aai/INTAKE_COMMON.md` (exit 4 and auto-merge wording only), `docs/product/intake-documentation-pr.md`, user docs, `CHANGELOG.md`.

## Desired Behavior (To-Be)
- `intake.merge: auto` (the default, also when the file or key is absent): request auto-merge as today. If the host refuses it, wait for the PR's checks. When every check passes, merge the PR with `--squash --match-head-commit <submitted head>`, remove the pending marker and exit 0. If a check fails, protection requires a review, the host refuses the merge, or the checks do not finish within the cap, exit 4 with the reason and keep the pending marker.
- `intake.merge: wait`: open the PR only and leave it to a human. Exit 4 with a clear reason and a pending marker. No auto-merge request and no merge call.
- `intake.merge: local`: behave exactly as `--local`.
- An invalid `intake.merge` or wait-cap value is an error naming the key and the allowed values, never a silent default.
- On timeout the reason reads "checks did not finish within N min".

## Acceptance Criteria
- AC-001: With auto-merge accepted by the host, the run is unchanged: one `gh pr merge --auto --squash --match-head-commit <head>` call, exit 0.
- AC-002: With auto-merge refused, the helper waits for the PR's checks and, once they all pass, calls `gh pr merge <n> --squash --match-head-commit <submitted head>` exactly once (never `--admin`, never `--auto`), removes the marker and exits 0.
- AC-003: A failed check, a required review, or a refused merge ends with exit 4, the reason printed and the pending marker kept, and no further merge call.
- AC-004: When the checks do not finish within the configured cap, the run exits 4 with the reason "checks did not finish within N min" and keeps the marker.
- AC-005: A PR whose host file list holds any path besides the intake and the allowed generated pages is never merged by either path (exit 4, marker kept), through the one existing guard.
- AC-006: `intake.merge: wait` opens the PR only and exits 4 with a clear reason and a marker; `intake.merge: local` behaves as `--local` with no network call; an invalid value for either setting is an error.
- AC-007: The product doc, user docs, SKILL_INTAKE/INTAKE_COMMON wording and a CHANGELOG `## [unreleased]` heading describe the fallback, both settings and their defaults.

## Verification
- Command(s) and expected results: `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-intake-doc-pr.sh` exits 0 with the new cases. Every test stubs `gh` entirely: no test calls real GitHub or merges a real PR. One full skills sweep passes before the PR.

## Constraints / Risks
- Merging is otherwise an operator action (`.aai/AGENTS.md`). The fallback only extends the existing intake-only exception from host auto-merge to a helper-side merge of the same PR, under the same file-list guard, and it never bypasses branch protection.
- `/aai-intake` can take longer while it waits for checks (bounded by the cap).
- Secrets preflight: no secret is referenced.

## Notes
- Assumption: the wait cap is named `intake.merge_wait_minutes` and lives in the same `intake:` section of `docs/ai/project-config.yaml`; Planning confirms the default and documents both.
- Assumption: Azure Repos keeps today's exit 4 in every mode except `local`.
- Parallel ride `change/intake-confirmed-scope` edits SKILL_INTAKE, INTAKE_COMMON, the intake templates and the governance pins; this ride merges `origin/main` when that lands and keeps both intents.

## Will do / Won't do / Behaviour changes

Confirmed by the owner on 2026-12-13.

Will do:
1. When GitHub auto-merge cannot be enabled, `intake-doc-submit.mjs` waits for the PR's checks and, when they pass, merges with `--squash --match-head-commit <submitted head>`. Never `--admin`, never a branch-protection bypass. A required review or a refused merge exits 4 with the reason and keeps the pending marker. The same host file-list guard as the auto-merge path applies, reused rather than duplicated.
2. A per-project setting `intake.merge`: `auto` (default: auto-merge, else wait-and-merge), `wait` (open the PR only, exit 4 with a clear reason and a marker), `local` (same as `--local`). It lives in the existing AAI project config and follows its reader's convention. An invalid value is an error, not a silent default.
3. A configurable wait cap in the same config section, with a documented name and default. On timeout: exit 4, reason "checks did not finish within N min", marker kept.
4. Disclosed behaviour changes listed below.
5. Update the product doc (`docs/product/intake-documentation-pr.md`), SKILL_INTAKE/INTAKE_COMMON wording only where it describes exit 4 or auto-merge, the user docs, and a CHANGELOG `## [unreleased] — <title>` heading.

Won't do:
- Change any repository's settings.
- The aai-live dashboard (a separate ride follows).
- Azure Repos behaviour beyond keeping today's exit 4.
- Any refactor noticed on the way (recorded as a follow-up).

Behaviour changes (disclosed, allowed):
- `/aai-intake` can take longer while it waits for checks.
- If the new test suite needs it, a one-minute bump of the skills-selected-sharded `timeout-minutes` in `.github/workflows/skill-suite.yml` (TEST-4039).
- Governance pins: hygiene-pack row count, suite-weights, the suite-select fallback list, the merge-cleanup growth term, the prompt diet ledger, TEST-012, PROFILES.

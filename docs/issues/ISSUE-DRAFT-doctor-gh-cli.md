---
id: doctor-gh-cli
type: issue
number: null
status: draft
user_visible: true
capability: aai-doctor
links:
  pr: []
  commits: []
---

# Issue: /aai-doctor is silent when a GitHub project has no working GitHub CLI

## Summary
- In a GitHub-hosted project without the GitHub CLI (`gh`), or with `gh` not authenticated, intake submission, pull requests, issue triage, release and merge cannot work. `/aai-doctor` reports nothing, and `intake-doc-submit` refuses with a token (`host authentication cli_missing`) instead of naming the cause and the fix.

## Type
- bug

## Impact
- Downstream GitHub projects without `gh`: every `/aai-intake --submit` refuses with exit 3. In the observed case the agent then bundled 11 intakes into one hand-made PR.
- Severity/priority: medium. Nothing is lost, but the failure is diagnosed late and the agent works around it by hand.

## Current Behavior
- Real downstream case: a GitHub-hosted project had no GitHub CLI installed. `/aai-intake --submit` could not open or merge intake PRs (`intake-doc-submit` exits 3, "no PR"). The agent improvised by bundling 11 intakes into one hand-made PR.
- The only hint was a side note from `intake-stranded`: "Kontrola otevřených PR byla přeskočena, protože chybí GitHub CLI (gh)" (the open-PR check was skipped because the GitHub CLI is missing).
- `/aai-doctor` (`.aai/scripts/aai-doctor.mjs`) has no category for the host CLI and stays CLEAN.

## Expected Behavior
- `/aai-doctor` reports DEGRADED in a GitHub project whose `gh` is missing or not authenticated, names the one-line remedy (install the GitHub CLI; `gh auth login`) and lists the AAI features that need it.
- `intake-doc-submit` exit 3 names the missing or unauthenticated `gh` and prints the same remedy line.

## Steps to Reproduce (if applicable)
1) GitHub-hosted AAI project, `gh` not on PATH.
2) `node .aai/scripts/aai-doctor.mjs`: no finding about `gh`.
3) `node .aai/scripts/intake-doc-submit.mjs --path <draft>`: `INTAKE SUBMIT REFUSE host authentication cli_missing; install and authenticate gh`, exit 3.

## Verification
- Tests with a stubbed PATH: `gh` absent; `gh` present but `gh auth status` fails; `gh` ok; a non-GitHub remote.
- Doctor reports WARN (DEGRADED) in the first two cases, PASS in the third, and no finding in the fourth.

## Constraints / Risks
- The check makes no network call beyond `gh auth status`, uses a short timeout, and degrades to an info line when it cannot run.
- The platform comes from the existing classifier (`.aai/scripts/pr-platform.mjs` through `.aai/scripts/lib/platform-adapter.mjs`), never re-derived.
- No secret referenced; secrets preflight skipped.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-16

### Will do
- /aai-doctor (.aai/scripts/aai-doctor.mjs and its SKILL_DOCTOR prompt wording if needed) gains a check: when the project's platform is GitHub (use the existing classifier, .aai/scripts/pr-platform.mjs / lib/platform-adapter.mjs — do not re-derive), report `gh` missing, or present but not authenticated (`gh auth status` non-zero), as DEGRADED with the one-line remedy (install GitHub CLI; `gh auth login`) and the list of AAI features that need it (intake submission/merge, aai-pr, aai-issues, release, merge). Azure: the analogous `az` check only if the adapter already has an equivalent seam; otherwise leave Azure untouched and say so. Non-GitHub/unknown platform: no finding.
- The check never makes a network call beyond `gh auth status`, has a short timeout, and degrades to an info line if it cannot run.
- intake-doc-submit's exit-3 message names the missing/unauthenticated gh explicitly when that is the cause, with the same remedy line.
- Tests (RED first) with a stubbed PATH: gh absent; gh present but auth fails; gh ok; non-GitHub remote.

### Won't do
- Installing gh, any auth handling, changes to how intakes are submitted, Azure work beyond an existing seam.

### Behaviour changes
- Doctor can report DEGRADED in GitHub projects without a working gh; intake-doc-submit exit-3 text changes.

## Notes
- This is a fix; the orchestrator confirms its scope under the owner's standing grant of 2026-12-13.
- Azure seam: `authStatus('azure')` in `.aai/scripts/lib/platform-adapter.mjs` already probes `az account show` and the `azure-devops` extension and returns `ok`, `cli_missing`, `unauthenticated` or `extension_missing`. That is an equivalent seam, so the doctor check covers Azure through it with no new Azure code.

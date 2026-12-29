---
id: win-test-run-kills-foreign-process
type: issue
number: 186
status: done
user_visible: true
capability: windows-test-wrapper
links:
  pr:
    - 823
  commits: []
---

# A test run on Windows sometimes hangs for good

## Summary
- `.aai/scripts/aai-run-tests.ps1` sometimes never returns on Windows although it has its own watchdog. The cause is not proven yet; this ride finds it and fixes it there (fu-win-real-wrapper-smoke-hang).

## Type
- bug

## Impact
- Windows users with Git Bash and no WSL, and every pull request that runs `ps1-quality`.
- Severity: high until the cause is known. The CI job is lost at its time limit (about 35 minutes) and has to be rerun by hand; a rerun passes in about 13 minutes.

## Current Behavior
- The job "parse-check + functional sync smoke + full Pester suite (both engines)" hung in "Real-wrapper smoke ... Windows PowerShell 5.1" (run 52583912642), "Real-wrapper smoke ... pwsh 7" (run 52103415632) and "5.1-only fallback proof in a doctored child" (runs 52110844375 and 52037752849).
- In run 52284896213 the 5.1 smoke step failed with "The handle is invalid" from `Write-Host` right after the success arm, later `sh` calls printed `lsa_open_policy(NULL) failed`, every step was recorded as finished, and the job still ran to its limit.
- In run 52202988724 the timeout arm returned 1 instead of 124.
- The parity job hung in "Install-path parity Pester" (runs 52112699018 and 51789463690) past that step's own `timeout-minutes: 10`.
- A step limit that does not fire, a lost console and a broken system service do not look like one unbounded wait. They look like the end of a process the wrapper does not own.

## Expected Behavior
- A test run ends within its limit with its documented exit code.
- It never ends a process it did not start.
- A hang of this kind in CI ends in minutes and names the place.

## Steps to Reproduce (if applicable)
1) On `windows-latest` run `powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 sh <script>` many times.
2) Some runs lose the console, return a wrong code or never finish.

## Verification
- A temporary workflow on the ride branch reproduces the fault with the old wrapper and passes the same number of runs with the fixed one. It is removed before the pull request.
- `bash tests/skills/test-aai-win-fallback.sh`, the `ps1-quality` workflow and the full sweep pass.

## Constraints / Risks
- The exit codes (0/N, 2, 78, 124, 125) and the WSL routing stay as they are.
- Project rules: `docs/TECHNOLOGY.md` platform matrix, SPEC-0214 (timeout reaps the child tree), SPEC-0120 (exit codes).
- If the fault cannot be reproduced, only bounded waits and diagnostics are delivered, the cause is not called found, and the follow-up stays open.
- Secrets preflight: no secret is referenced.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-29

### Will do
- Find the root cause and fix it at that cause.
- A hang of this kind ends in a bounded time with a message that names where it was.
- The affected CI steps get their own short time limit and diagnostics where that helps to find or limit a recurrence.

### Won't do
- Rewrite the wrapper or add options.
- A longer job limit.
- Automatic reruns that hide the hang.

### Behaviour changes
- A test run on Windows no longer hangs in this way. Exit codes and WSL routing do not change.
- The affected steps of `ps1-quality` stop earlier when they hang.

## Notes
- Follow-up addressed: fu-win-real-wrapper-smoke-hang.

---
id: codex-idle-descendant-false-park
type: issue
number: 191
status: done
user_visible: true
capability: telemetry
links:
  pr:
    - 839
  commits: []
---

# A Codex sub-agent that has not made a model call yet parks an unattended ride

## Summary
- `codex-usage.mjs budget` answers "NOT enforced" (exit 4) as soon as one sub-agent of the run has no recorded usage. An unattended ride then stops, although nothing is wrong.

## Type
- bug

## Impact
- Every unattended ride on Codex with a token budget. Some sub-agents are created and never used. They never write usage, so the ride stops again at every resume, and an attended ride has no token budget until it ends. Measured on one machine: 54 of 857 real sub-agents.
- Severity: P2. The failure is visible and safe (no overspending).

## Current Behavior
- Reproduced on main `80225254` with a synthetic log tree: a parent with 150 tokens, limit 1000, and one sub-agent whose log holds only its `session_meta` line (real unused ones add an inherited `compaction` and a `thread_settings_applied` line). `budget` exits 4 with `descendant_unavailable` in all three cases:
  1. the sub-agent was just started;
  2. its start was aborted and it never writes anything more;
  3. it was started before `--since`.

## Expected Behavior
- A sub-agent that has made no model call does not make the usage of the run unknown. The budget is decided on the other threads, and the output names the sub-agent.
- A sub-agent that did work whose usage cannot be read still gives exit 4.

## Steps to Reproduce (if applicable)
1) Build a `CODEX_HOME` with a parent log (one `token_usage_record`) and a child log with only a `session_meta` line that names the parent.
2) Run `node .aai/scripts/codex-usage.mjs budget --thread <parent> --since <start> --max-run-tokens 1000`.

## Verification
- One test per case fails before the fix and passes after it.
- `bash tests/skills/test-aai-codex-usage.sh`; one full sweep before close.

## Constraints / Risks
- Current rule (context): decision D5 of `docs/specs/SPEC-0258-spec-codex-usage-missing-from-run-budgets.md`, "missing is not zero". Unknown usage is never counted as zero toward "within budget".
- Main risk: a log without usage lines is taken for an idle sub-agent although it worked. Real logs of that kind exist, so the absence of usage alone proves nothing.
- Fixtures are synthetic; no content of a real log enters the repository.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-30

### Will do
- A Codex sub-agent that has recorded no usage yet no longer stops an unattended ride by itself.

### Won't do
- Change budget limits.
- Change the Claude side.
- Fix `fu-codex-thread-id-unverified` (stays open).

### Behaviour changes
- Such a ride goes on instead of parking.

## Notes
- Follow-up addressed: fu-codex-idle-descendant-false-park.

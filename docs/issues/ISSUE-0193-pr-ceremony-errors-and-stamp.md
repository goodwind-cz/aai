---
id: pr-ceremony-errors-and-stamp
type: issue
number: 193
status: done
user_visible: true
capability: pr-ceremony-errors-and-stamp
links:
  rfc: downstream-pr-ceremony-reliability
  pr:
    - 843
  commits: []
---

# Reservation failures give advice that cannot help, and the PR stamp refuses its own ceremony

## Summary
- Two defects in the pull request ceremony, both reproduced on main `9616057a` on 2026-12-31. They are the last open parts of `RFC-0016` (phase B diagnostics, phase E measurement).

## Type
- bug

## Impact
- Everybody who opens a pull request with AAI, in this repository and in projects with AAI installed.
- Severity: P2. Nothing is lost, but the advice misleads and every ride runs the close twice.

## Current Behavior
1. When the push that reserves a document number fails, every cause gives the same `reservation push failed` warning and the same advice, "Complete later: ... --reserve". For a missing permission, or a server that cannot create two numbers together, repeating the command cannot succeed. The warning does not say what was attempted. Collision detection also reads Git's English words `stale info`, while Git may print in another language.
2. The close step leaves `links.pr: []`. `close-work-item.mjs --stamp-pr <N>` accepts only a `TBD` placeholder and refuses with exit 2. In the recorded ceremonies it failed in 21 of 23 attempts, and the rides ran the full close again to record the number.

## Expected Behavior
1. The warning names the attempted operation and one cause: unsupported server capability, permission refusal, connection failure (or timeout), or unknown. Each cause has a next step that can help. An unrecognised cause is called unknown and shows Git's own text.
2. The stamp fills an empty PR field on a closed document. A field that already holds another PR number is refused and stays as it is.

## Steps to Reproduce (if applicable)
1) Point `origin` at a server that refuses the ref, at a closed port, and (with a coupled family) at a server without atomic push. Run `allocate-doc-number.mjs --path <draft>`. All three print the same advice.
2) Run `close-work-item.mjs --ref <slug> --review none` on a document with `pr: []`, then `--stamp-pr 77`. The stamp exits 2.

## Verification
- One new test per behaviour that fails before the fix, using local fixtures only.
- `tests/skills/test-aai-doc-number-reservation.sh` and `tests/skills/test-aai-close-work-item.sh`, then one full sweep before close.

## Constraints / Risks
- Current rules (context): `docs/product/azure-rejects-doc-number-reservation-push.md` "Interfaces and contracts" (Git's text stays verbatim, credentials masked), `.aai/SKILL_PR.prompt.md` steps 4c and 5.
- Main risk of item 1: naming a wrong cause. Only texts whose meaning is certain are classified; text written by the server counts only where it carries a known code.
- Main risk of item 2: overwriting a recorded number. Only a field that is certainly empty is filled.
- `close-work-item.mjs` is pinned by content hash in the shared test allowlist.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, in chat, 2026-12-31 (resolve all open intakes)

### Will do
- When a document number reservation push fails, the message names the attempted operation and tells an unsupported server capability, a permission refusal and a connection failure (or timeout) apart, each with a next step that can actually help. A cause that cannot be recognised is reported as unknown with Git's own text. Git's message language is fixed for the calls whose text is classified.
- The PR-stamp step accepts the empty PR field the close step leaves, so rides no longer have to run the close twice. A field that already holds another PR number is still never overwritten silently.
- `RFC-0016`: record phase B as done and the first measured baseline of step times for phase E, saying plainly that no before/after comparison is possible, then close the RFC and its roadmap entry. The live Azure proof stays an open separate follow-up (`fu-azure-live-proof-on-adoption`).

### Won't do
- Change exit codes, retries or collision handling of the reservation.
- Test against live Azure.
- Promise a speedup.

### Behaviour changes
- Clearer warnings when a reservation fails.
- The stamp works on the first run.

## Notes
- RFC: `docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md`.

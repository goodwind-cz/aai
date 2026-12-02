---
id: implementation-mode-choice
type: product
capability: implementation-mode-choice
status: current
delivered_by:
  - CHANGE-0100
  - intake-closing-questions-as-one-menu
spec: docs/specs/SPEC-0109-spec-implementation-mode-choice.md
updated: 2026-07-31
---

# Choosing how much rigor an implementation gets

## What it does

At the end of every intake, AAI now **asks you how to implement** — with a
recommendation — instead of silently defaulting to the full TDD loop:

1. **Full TDD loop** — RED/GREEN ceremony, full evidence chain. For
   behavioral, multi-surface, or core/state/security changes.
2. **Direct + targeted tests** — implement first, then a few narrow
   regression tests. For small, single-surface, low-risk changes. Saves the
   bulk of the TDD loop's token cost.
3. **Direct without tests** — implement only, no test files. For tuning
   scripts, config knobs, run-scripts — the cases where generated tests are
   pure overhead. Requires a recorded rationale.

The recommendation is derived from stated signals (scope risk, surface count,
script-only vs behavioral). If you do not choose, nothing changes — the
planner decides exactly as before.

## How to use it

- State your preferred implementation mode or the time spent in the intake
  request to record it. For example, “bez TDD, jen cílené testy” records the
  direct mode using your words as the rationale.
- Ask for the closing menu if you want to choose during intake. It includes
  the requested fields in one menu before intake completes. Codex, Claude Code,
  and Gemini use their built-in question tool when available, with a numbered
  text menu as the fallback. Planning handles the implementation mode when
  you leave it open.
- Change your mind later: Planning respects a recorded intake choice and will
  not override it without telling you.
- The chosen lane is visible in `docs/ai/STATE.yaml`
  (`implementation_strategy.selected` + `rationale`).

## Data model

- `implementation_strategy.selected` gains two values: `direct` and
  `untested` (alongside `loop`/`tdd`/`hybrid`/`undecided` — back-compatible).
- `untested` cannot be recorded without `--rationale` (the CLI exits 2 and
  writes nothing).

## Interfaces and contracts

- The cheap lane is **never self-selected by an agent**: only your intake
  choice (recorded with your words) or Planning with an explicit
  told-the-user clause can set it. Validation keys off the **recorded**
  strategy in STATE — an implementer who skips RED while the record says
  `tdd` still fails the evidence gate.
- Evidence demanded scales with the lane: `tdd`/`hybrid` unchanged (full
  RED-proof); `direct` = targeted-test exit codes; `untested` = the declared
  smoke/manual check plus the recorded rationale.
- The TDD lane is byte-for-byte unweakened — pinned by hostile-mutation
  tests.

## Limits and non-goals

- The recommendation is advisory prose, not a hard block — you may choose
  `untested` even where TDD is recommended (with a rationale on record).
- Automatic scope-size detection is out of scope (future work).

## Links

- Request: docs/issues/CHANGE-0100-implementation-mode-choice.md
- Spec: docs/specs/SPEC-0109-spec-implementation-mode-choice.md
- Request (closing menu): docs/issues/ISSUE-0105-intake-closing-questions-as-one-menu.md (GitHub #480)
- Spec (closing menu): docs/specs/SPEC-0238-spec-intake-closing-questions-as-one-menu.md

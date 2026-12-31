#!/usr/bin/env bash
# claude-hook-gate.sh — thin Claude Code hook launcher (RFC-0010 /
# spec-hook-enforced-gates). Bridges Claude Code PreToolUse/Stop hook payloads
# (JSON on stdin) to the gate decisions in .aai/scripts/hook-gate.mjs, which
# mirror EXISTING gates and never reimplement one: .aai/scripts/pre-commit-checks.sh
# (commit), docs/CONSTITUTION.md article 7 plus .aai/scripts/merge-policy.mjs
# and lane-gate.mjs (merge), article 6 / .aai/scripts/state.mjs (state-dump).
#
# Usage: claude-hook-gate.sh <gate>
#   commit      PreToolUse Bash(git commit*)             -> run pre-commit-checks.sh
#   merge       PreToolUse Bash(git merge*, gh pr merge*, the Azure merge forms)
#                                                         -> deny unless AAI_OPERATOR_MERGE=1,
#               or a merge-policy lane marker is set and merge-policy.mjs allows it
#   state-dump  PreToolUse Bash(yaml.dump/safe_dump writes touching STATE.yaml)
#                                                         -> deny, point to state.mjs
#   kill-by-name  PreToolUse Bash(pkill, killall)       -> deny, point to kill <pid>
#   stop-nudge  Stop event                               -> wrap-up reminder, NEVER blocks
#
# Exit codes (Claude Code hook contract): 0 allow, 2 block (stderr is shown to
# the model). Every internal failure -- node or the module missing, unreadable
# stdin, an unknown gate -- exits 0: FAIL-OPEN BY DESIGN (RFC-0010: a broken hook
# must not brick the session; every mirrored gate still runs at its original
# call site). TWO exceptions: with a merge-policy lane marker set in the
# environment, a merge-shaped payload that cannot be decided (no node, no
# module, a module that exits with neither 0 nor 2) is denied -- the lane path may only ever add an allow;
# and the merge gate, when the module ran and crashed (exit other than 0 and 2), denies a payload
# holding the merge trigger (owner decision NB2: when in doubt, deny; the other gates fail open).
#
# HONESTY NOTE: a guardrail against habit, not a security boundary.
#
# Payload contract (Claude Code 2.x hooks): stdin JSON with the invoked Bash
# command at .tool_input.command; $CLAUDE_PROJECT_DIR points at the project root.

set -u  # deliberately NOT -e / pipefail: unexpected failures must fall through to exit 0
set +e; trap - ERR  # an inherited errexit or ERR trap (SHELLOPTS, BASH_ENV) is switched off: a deny stays exit 2 and a crashed module reaches the lane guard

GATE="${1:-}"
ROOT="${CLAUDE_PROJECT_DIR:-.}"
case "${BASH_SOURCE[0]}" in
  */*) HERE="${BASH_SOURCE[0]%/*}" ;;
  *) HERE="." ;;
esac
PAYLOAD="$(cat 2>/dev/null || true)"
# Every glob match of the payload below runs byte-wise: a UTF-8 locale makes macOS
# bash 3.2 match a huge payload in superlinear time (the hook timeout is an allow).
# All trigger words are ASCII, so no decision changes. The caller's LC_ALL is put
# back, set or unset, before node runs: the module sees the original locale.
LOCALE_SET="${LC_ALL+x}"; LOCALE_WAS="${LC_ALL-}"
LC_ALL=C

# Pre-filter, no process started: a payload that cannot concern its gate exits 0
# here. The triggers are substrings of the raw payload; a backslash-u escape
# (the JSON-escaped command, DG-05) always continues, `completed` is matched in
# any letter case (az takes `--status Completed`), and stop-nudge needs a STATE.
case "$GATE:$PAYLOAD" in
  *\\u*) ;;
  commit:*commit*) ;;
  merge:*merge*) ;;
  merge:*[Cc][Oo][Mm][Pp][Ll][Ee][Tt][Ee][Dd]*) ;;
  state-dump:*dump*) ;;
  kill-by-name:*pkill*) ;;
  kill-by-name:*killall*) ;;
  stop-nudge:*) [ -f "$ROOT/docs/ai/STATE.yaml" ] || exit 0 ;;
  *) exit 0 ;;
esac

# The no-node lane guard: a lane marker (AAI_*_MERGE=1, never AAI_OPERATOR_MERGE)
# in the environment plus a merge-shaped payload is denied when the decision
# cannot be made.
lane_guard() {
  local n
  [ "$GATE" = merge ] || return 0
  LC_ALL=C
  case "$PAYLOAD" in *merge*) ;; *) return 0 ;; esac
  for n in $(compgen -e 2>/dev/null); do
    [[ $n =~ ^AAI_[A-Z0-9_]+_MERGE$ ]] || continue
    [ "$n" != "AAI_OPERATOR_MERGE" ] || continue
    [ "${!n:-}" = "1" ] || continue
    {
      echo "Merge denied: constitution article 7 (operator-only merge) — the agent never merges;"
      echo "the PR ceremony ends at 'gh pr create' (.aai/SKILL_PR.prompt.md step 6)."
      echo "If the OPERATOR explicitly directed this merge, run it with AAI_OPERATOR_MERGE=1."
      echo "(Guardrail, not a security boundary — setting the marker without operator direction"
      echo "is a constitution violation.)"
      echo "merge-policy: evaluator unavailable: node not found (the command could not be read)"
    } >&2
    exit 2
  done
  return 0
}

# The crash guard (owner decision NB2, "when in doubt, deny"): a merge gate whose module ran
# and exited with neither 0 nor 2 could not decide, so a payload that could concern a merge
# (the pre-filter's triggers) is denied, with or without AAI_OPERATOR_MERGE (the sweep check
# did not run). Reached only after the lane guard; the other gates fail open.
crash_guard() {
  [ "$GATE" = merge ] || return 0
  LC_ALL=C
  case "$PAYLOAD" in *\\u*) ;; *merge*) ;; *[Cc][Oo][Mm][Pp][Ll][Ee][Tt][Ee][Dd]*) ;; *) return 0 ;; esac
  {
    echo "Merge denied: the hook gate could not decide, so it refuses (constitution article 7, operator-only merge: when in doubt, deny)."
    echo "This is a crash of the gate's decision module (.aai/scripts/hook-gate.mjs exited with status $1, neither 0 nor 2), not a verdict on this command."
    echo "Fix node or the module and run the command again, or have the OPERATOR run the merge outside the agent."
    echo "AAI_OPERATOR_MERGE=1 does not help here: the gate cannot run its sweep check."
  } >&2
  exit 2
}

if ! command -v node >/dev/null 2>&1 || [ ! -s "$HERE/hook-gate.mjs" ]; then
  lane_guard
  exit 0
fi
{ if [ -n "$LOCALE_SET" ]; then LC_ALL="$LOCALE_WAS"; else unset LC_ALL; fi; } 2>/dev/null
node "$HERE/hook-gate.mjs" "$GATE" <<<"$PAYLOAD"
rc=$?
[ "$rc" -eq 2 ] && exit 2
[ "$rc" -eq 0 ] || { lane_guard; crash_guard "$rc"; }  # a module that crashed: the lane guard, then the merge gate denies, else fail open
exit 0

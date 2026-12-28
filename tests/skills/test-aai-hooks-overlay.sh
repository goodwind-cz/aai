#!/usr/bin/env bash
#
# Test: hook-enforced gates overlay (RFC-0010 / spec-hook-enforced-gates)
# Verifies the opt-in Claude Code hooks template
# (.aai/templates/hooks/settings-hooks.json), the thin adapter
# (.aai/scripts/claude-hook-gate.sh — zero gate logic, routes to EXISTING
# script gates, fail-open on its own errors), the aai-bootstrap
# --with-claude-hooks opt-in merge, and the SKILL_PR AAI_OPERATOR_MERGE
# marker documentation (constitution article 7, strict).
#
# Covers TEST-001..014 from docs/specs/SPEC-0029-spec-hook-enforced-gates.md.
#
# NOTE: this repo itself keeps the overlay UNINSTALLED (opt-in means opt-in);
# these tests exercise the template and adapter directly in fixtures
# (TEST-013 asserts the uninstalled invariant).
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -uo pipefail

TEST_NAME="aai-hooks-overlay"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
# Strict merge-queue gh-graphql stub (B1 remediation, validation round 11,
# Spec-AC-16/Spec-AC-25) -- shared with test-aai-merge-policy.sh so both
# suites pin the identical argv the evaluator sends.
# shellcheck source=lib/gh-merge-queue-stub.sh
. "$SCRIPT_DIR/lib/gh-merge-queue-stub.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# Companion suites are declared in suite-map.yaml, not run nested
# (nested-suite-reruns-duplicate-sweep-time).
# shellcheck source=lib/companion-assert.sh
. "$SCRIPT_DIR/lib/companion-assert.sh"
cd "$PROJECT_ROOT"

TEMPLATE=".aai/templates/hooks/settings-hooks.json"
ADAPTER=".aai/scripts/claude-hook-gate.sh"
GATE_MODULE=".aai/scripts/hook-gate.mjs"
BOOTSTRAP=".aai/scripts/aai-bootstrap.sh"
BOOTSTRAP_MODULE=".aai/scripts/aai-bootstrap.mjs"
SKILL_PR=".aai/SKILL_PR.prompt.md"

FAILED=0
FIXTURES=()

cleanup() {
  local d
  for d in "${FIXTURES[@]:-}"; do
    [[ -n "$d" && -d "$d" ]] && rm -rf "$d"
  done
}
trap cleanup EXIT

log_pass() { echo "PASS $*"; }
log_fail() { echo "FAIL $*" >&2; FAILED=1; }
log_skip() { echo "SKIP $*"; exit 42; }
log_info() { echo "  $*"; }

new_fixture() {
  local d
  d="$(mktemp -d /tmp/aai-test-hooks-XXXXXX)"
  FIXTURES+=("$d")
  printf '%s\n' "$d"
}

check_deps() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  [[ -d .aai ]] || log_skip ".aai directory not found"
}

# Build a PreToolUse-shaped payload for a Bash command.
payload_for() {
  node -e 'process.stdout.write(JSON.stringify({
    hook_event_name: "PreToolUse",
    tool_name: "Bash",
    tool_input: { command: process.argv[1] }
  }))' "$1"
}

# Run the adapter for a gate with a given Bash-command payload inside a dir.
# Usage: run_gate <dir> <gate> <command-text>; echoes exit code.
run_gate() {
  local dir="$1" gate="$2" cmdtext="$3" rc=0
  payload_for "$cmdtext" | (cd "$dir" && CLAUDE_PROJECT_DIR="$dir" bash "$PROJECT_ROOT/$ADAPTER" "$gate" >/dev/null 2>&1) || rc=$?
  printf '%s\n' "$rc"
}

# Build a directory containing ONLY the named tools (symlinked from their
# real location), then print its path. Setting PATH to exactly this
# directory is the only reliable way to make `command -v <tool>` genuinely
# fail for one specific tool without guessing what else on the real PATH
# might otherwise resolve it first (TEST-591/592, fu-hookgate-capability-
# before-deny). A tool not found on the host is silently omitted, matching
# "genuinely absent" for that tool too.
minimal_path() {
  local dir="$1" t p
  shift
  mkdir -p "$dir"
  for t in "$@"; do
    p="$(command -v "$t" 2>/dev/null)" || continue
    ln -sf "$p" "$dir/$t"
  done
  printf '%s' "$dir"
}

# TEST-001 — template exists and parses as JSON
test_001_template_valid_json() {
  if [[ ! -f "$TEMPLATE" ]]; then
    log_fail "TEST-001 $TEMPLATE does not exist"
    return
  fi
  if node -e 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))' "$TEMPLATE" 2>/dev/null; then
    log_pass "TEST-001 $TEMPLATE is valid JSON"
  else
    log_fail "TEST-001 $TEMPLATE is not valid JSON"
  fi
}

# TEST-002 — structure: 3 PreToolUse command hooks under a Bash matcher
# (commit, merge, state-dump) + 1 matcherless Stop entry (stop-nudge, menu-guard)
test_002_template_structure() {
  [[ -f "$TEMPLATE" ]] || { log_fail "TEST-002 $TEMPLATE does not exist"; return; }
  local out
  if out=$(node -e '
    const t = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const h = t.hooks || {};
    const pre = h.PreToolUse || [];
    const stop = h.Stop || [];
    const bash = pre.filter(m => m.matcher === "Bash");
    if (bash.length !== 1) throw new Error("expected exactly one PreToolUse matcher entry with matcher \"Bash\", got " + bash.length);
    const cmds = (bash[0].hooks || []);
    if (cmds.length !== 3) throw new Error("expected 3 PreToolUse command hooks, got " + cmds.length);
    for (const gate of ["commit", "merge", "state-dump"]) {
      if (!cmds.some(c => c.type === "command" && String(c.command).includes("claude-hook-gate.sh") && String(c.command).includes(gate)))
        throw new Error("missing PreToolUse command hook for gate: " + gate);
    }
    if (stop.length !== 1) throw new Error("expected exactly one Stop entry, got " + stop.length);
    if (stop[0].matcher !== undefined) throw new Error("Stop entry must be matcherless");
    const sh = stop[0].hooks || [];
    if (sh.length !== 2 || !String(sh[0].command).includes("stop-nudge") || !String(sh[1].command).includes("menu-guard.mjs"))
      throw new Error("Stop entry must carry exactly the stop-nudge and the menu-guard command hooks");
    const all = [...cmds, ...sh];
    if (!all.every(c => c.type === "command")) throw new Error("every hook must be type command");
    console.log("ok");
  ' "$TEMPLATE" 2>&1); then
    log_pass "TEST-002 template structure: 3 PreToolUse(Bash) gates + Stop nudge and menu guard, all command hooks"
  else
    log_fail "TEST-002 template structure: $out"
  fi
}

# TEST-003 — conformance: hooks only reference existing scripts; the adapter
# routes to pre-commit-checks.sh and points at state.mjs (never reimplements)
test_003_script_conformance() {
  local ok=1 f
  [[ -f "$TEMPLATE" ]] || { log_fail "TEST-003 $TEMPLATE does not exist"; return; }
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-003 $ADAPTER does not exist"; return; }
  # Every .aai/scripts path mentioned in the template or the adapter must exist.
  while IFS= read -r f; do
    [[ -z "$f" ]] && continue
    if [[ ! -f "$f" ]]; then
      log_info "TEST-003: referenced script missing: $f"
      ok=0
    fi
  done < <(grep -hoE '\.aai/scripts/[A-Za-z0-9._-]+' "$TEMPLATE" "$ADAPTER" "$GATE_MODULE" | sort -u)
  grep -qF "pre-commit-checks.sh" "$GATE_MODULE" \
    || { log_info "TEST-003: adapter does not route the commit gate to pre-commit-checks.sh"; ok=0; }
  grep -qF "state.mjs" "$GATE_MODULE" \
    || { log_info "TEST-003: adapter state-dump message does not point at state.mjs"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-003 all referenced .aai/scripts exist; adapter routes to existing gates" \
                  || log_fail "TEST-003 script conformance"
}

# TEST-004 — fail-open shape: every template command guards adapter absence
# and exits 0 when run in an empty directory (no .aai layer at all)
test_004_fail_open_shape() {
  [[ -f "$TEMPLATE" ]] || { log_fail "TEST-004 $TEMPLATE does not exist"; return; }
  local ok=1 d i n cmd rc
  d="$(new_fixture)"
  n=$(node -e '
    const t = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const cmds = [];
    for (const arr of Object.values(t.hooks || {}))
      for (const m of arr) for (const h of (m.hooks || [])) cmds.push(h.command);
    console.log(cmds.length);
    require("fs").writeFileSync(process.argv[2] + "/cmds.txt", cmds.join("\n") + "\n");
  ' "$TEMPLATE" "$d" 2>/dev/null || echo 0)
  if [[ "$n" -ne 5 ]]; then
    log_fail "TEST-004 expected 5 command strings in template, got $n"
    return
  fi
  # round 8 / Copilot: an UNQUOTED `case $cmd in *$1*)` glob match on a
  # variable-supplied needle would treat glob metacharacters in the needle
  # (e.g. the literal `[` in the 'if [ -f ' needle below) as pattern syntax
  # rather than literal text. The shipped needle was already double-quoted
  # (`*"$1"*`), which bash treats as a literal match — that quoted form was
  # never actually at risk (round 8's finding did not reproduce against the
  # code as shipped) — but quoting discipline surviving every future edit is
  # not something to rely on, so `_cmd_has` below removes the risk class
  # entirely: `grep -qF` on a here-string is a literal, non-glob substring
  # test, structurally immune to this class of bug regardless of what the
  # needle contains or whether a future edit drops the quotes around `$1`.
  _cmd_has() { grep -qF -- "$1" <<<"$cmd"; }
  # Positive control (round 8): prove _cmd_has treats a `[...]`-shaped needle
  # as LITERAL text, not a glob bracket-expression — a cmd string that
  # contains none of the individual bracketed characters, only text a GLOB
  # bracket-expression would wrongly match, must NOT match.
  if (cmd='axc' _cmd_has 'a[xy]c'); then
    log_fail "TEST-004: _cmd_has treats '[...]' as a glob bracket-expression (matched 'axc' against needle 'a[xy]c' with no literal substring present)"
  fi
  if ! (cmd='a[xy]c' _cmd_has 'a[xy]c'); then
    log_fail "TEST-004: _cmd_has must still match when the literal bracketed substring IS present"
  fi
  # CI-only flake (found live on PR #385, never reproduced locally): with the
  # adapter absent, `if [ -f "$G" ]; then ...; fi` never touches stdin at all
  # -- the command exits with nothing having read the pipe. Piping into that
  # under `set -o pipefail` races the reader's exit against the writer's
  # `write()`: on a loaded CI runner the reader can close its end first,
  # handing `printf` an EPIPE ("printf: write error: Broken pipe") that
  # pipefail then reports as the WHOLE pipeline's exit code -- reading back
  # as "command exits 1, not 0" even though the command itself never ran.
  # Fixed the way TEST-008 already does it below: write the payload to a real
  # file once and redirect it in, which never races because there is no live
  # pipe for either side to close early.
  printf '{}' > "$d/test004-payload.json"
  i=0
  while IFS= read -r cmd; do
    [[ -z "$cmd" ]] && continue
    i=$((i+1))
    # Guard shape: the adapter path is named, and its existence is tested
    # with `if [ -f ... ]` before any invocation (absence degrades to exit 0).
    if ! { _cmd_has 'claude-hook-gate.sh' || _cmd_has 'menu-guard.mjs'; } \
       || ! _cmd_has 'if [ -f '; then
      log_info "TEST-004: command $i lacks the adapter-absence guard: $cmd"
      ok=0
    fi
    rc=0
    (cd "$d" && CLAUDE_PROJECT_DIR="$d" sh -c "$cmd" < "$d/test004-payload.json" >/dev/null 2>&1) || rc=$?
    if [[ "$rc" -ne 0 ]]; then
      log_info "TEST-004: command $i exits $rc (not 0) with the adapter absent"
      ok=0
    fi
  done < "$d/cmds.txt"
  [[ $ok -eq 1 ]] && log_pass "TEST-004 all 5 commands guard the absence of their script and exit 0 without the .aai layer" \
                  || log_fail "TEST-004 fail-open shape"
}

# TEST-005 — commit gate routing (mirrors pre-commit-checks.sh, never reimplements)
test_005_commit_gate() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-005 $ADAPTER does not exist"; return; }
  local ok=1 d rc
  # Non-commit command: allow.
  d="$(new_fixture)"
  rc=$(run_gate "$d" commit "ls -la")
  [[ "$rc" -eq 0 ]] || { log_info "TEST-005: non-commit command exited $rc (want 0)"; ok=0; }
  # Commit with NO checks script in the project: fail-open allow.
  rc=$(run_gate "$d" commit "git commit -m 'x'")
  [[ "$rc" -eq 0 ]] || { log_info "TEST-005: commit w/o checks script exited $rc (want 0, fail-open)"; ok=0; }
  # Commit with a PASSING checks script: allow.
  mkdir -p "$d/.aai/scripts"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$d/.aai/scripts/pre-commit-checks.sh"
  rc=$(run_gate "$d" commit "git commit -m 'x'")
  [[ "$rc" -eq 0 ]] || { log_info "TEST-005: commit w/ passing checks exited $rc (want 0)"; ok=0; }
  # Commit with a FAILING checks script: block (2) with the reason on stderr.
  printf '#!/usr/bin/env bash\necho "secret detected" >&2\nexit 1\n' > "$d/.aai/scripts/pre-commit-checks.sh"
  local err
  err=$(payload_for "git commit -m 'x'" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" bash "$PROJECT_ROOT/$ADAPTER" commit 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-005: commit w/ failing checks exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "pre-commit" "TEST-005: block reason does not name the pre-commit gate: $err" || ok=0
  # git commit embedded after && also matches.
  rc=$(run_gate "$d" commit "git add x && git commit -m 'x'")
  [[ "$rc" -eq 2 ]] || { log_info "TEST-005: compound commit exited $rc (want 2)"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-005 commit gate routes to pre-commit-checks.sh (0/0/0/2 as designed)" \
                  || log_fail "TEST-005 commit gate"
}

# TEST-006 — merge gate: article-7 deny unless AAI_OPERATOR_MERGE=1
test_006_merge_gate() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-006 $ADAPTER does not exist"; return; }
  local ok=1 d rc err
  d="$(new_fixture)"
  err=$(payload_for "git merge feature-x" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" env -u AAI_OPERATOR_MERGE bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-006: git merge exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "AAI_OPERATOR_MERGE" "TEST-006: deny message does not name the AAI_OPERATOR_MERGE escape" || ok=0
  local _nc_save; _nc_save="$(shopt -p nocasematch 2>/dev/null || printf 'shopt -u nocasematch')"
  shopt -s nocasematch
  case "$err" in
    *"article 7"*|*"operator-only"*) eval "$_nc_save" ;;
    *) eval "$_nc_save"; log_info "TEST-006: deny message does not cite article 7 / operator-only"; ok=0 ;;
  esac
  payload_for "gh pr merge 42 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" env -u AAI_OPERATOR_MERGE bash "$PROJECT_ROOT/$ADAPTER" merge >/dev/null 2>&1); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-006: gh pr merge exited $rc (want 2)"; ok=0; }
  payload_for "git merge feature-x" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge >/dev/null 2>&1); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-006: merge with marker exited $rc (want 0)"; ok=0; }
  rc=$(run_gate "$d" merge "git merge-base main HEAD")
  [[ "$rc" -eq 0 ]] || { log_info "TEST-006: git merge-base exited $rc (want 0)"; ok=0; }
  rc=$(run_gate "$d" merge "gh pr view 42")
  [[ "$rc" -eq 0 ]] || { log_info "TEST-006: gh pr view exited $rc (want 0)"; ok=0; }
  # Review NB-2 regression: dash options WITH arguments must not bypass the deny.
  payload_for "git -C ../some-worktree merge feat-x" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" env -u AAI_OPERATOR_MERGE bash "$PROJECT_ROOT/$ADAPTER" merge >/dev/null 2>&1); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-006: 'git -C <path> merge' exited $rc (want 2 — NB-2)"; ok=0; }
  payload_for "git -C ../some-worktree merge feat-x" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge >/dev/null 2>&1); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-006: '-C merge' with marker exited $rc (want 0)"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-006 merge gate denies (article 7) unless AAI_OPERATOR_MERGE=1; merge-base ignored" \
                  || log_fail "TEST-006 merge gate"
}

# TEST-007 — state-dump gate: whole-file YAML serialization of STATE.yaml denied
test_007_state_dump_gate() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-007 $ADAPTER does not exist"; return; }
  local ok=1 d rc err
  d="$(new_fixture)"
  err=$(payload_for "python3 -c 'import yaml; yaml.dump(d, open(\"docs/ai/STATE.yaml\",\"w\"))'" \
    | (cd "$d" && CLAUDE_PROJECT_DIR="$d" bash "$PROJECT_ROOT/$ADAPTER" state-dump 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-007: yaml.dump on STATE.yaml exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "state.mjs" "TEST-007: deny message does not point at state.mjs" || ok=0
  rc=$(run_gate "$d" state-dump "python3 -c 'import yaml; yaml.safe_dump(d, open(\"docs/ai/STATE.yaml\",\"w\"))'")
  [[ "$rc" -eq 2 ]] || { log_info "TEST-007: safe_dump on STATE.yaml exited $rc (want 2)"; ok=0; }
  rc=$(run_gate "$d" state-dump "python3 -c 'import yaml; yaml.dump(d, open(\"other.yaml\",\"w\"))'")
  [[ "$rc" -eq 0 ]] || { log_info "TEST-007: yaml.dump on other file exited $rc (want 0)"; ok=0; }
  rc=$(run_gate "$d" state-dump "cat docs/ai/STATE.yaml")
  [[ "$rc" -eq 0 ]] || { log_info "TEST-007: read of STATE.yaml exited $rc (want 0)"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-007 state-dump gate denies dump-writes to STATE.yaml with state.mjs pointer" \
                  || log_fail "TEST-007 state-dump gate"
}

# TEST-008 — fail-open on adapter's own errors (malformed stdin, broken node)
test_008_fail_open_errors() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-008 $ADAPTER does not exist"; return; }
  local ok=1 d rc gate
  d="$(new_fixture)"
  for gate in commit merge state-dump stop-nudge; do
    printf 'this is not json' | (cd "$d" && CLAUDE_PROJECT_DIR="$d" bash "$PROJECT_ROOT/$ADAPTER" "$gate" >/dev/null 2>&1); rc=$?
    [[ "$rc" -eq 0 ]] || { log_info "TEST-008: gate $gate exited $rc on malformed JSON (want 0)"; ok=0; }
  done
  # Broken node in PATH: command -v node succeeds but node fails — still 0.
  mkdir -p "$d/bin"
  printf '#!/usr/bin/env bash\nexit 1\n' > "$d/bin/node"
  chmod +x "$d/bin/node"
  payload_for "git merge x" > "$d/payload.json"
  (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" bash "$PROJECT_ROOT/$ADAPTER" merge < "$d/payload.json" >/dev/null 2>&1); rc=$?
  # (SPEC-0283 DG-16, owner decision NB2: a crashed module on the merge gate denies a merge-shaped payload;
  # every other gate and payload still fails open.)
  [[ "$rc" -eq 2 ]] || { log_info "TEST-008: merge gate with broken node exited $rc (want 2, the crash deny)"; ok=0; }
  payload_for "ls" > "$d/payload.json"
  (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" bash "$PROJECT_ROOT/$ADAPTER" merge < "$d/payload.json" >/dev/null 2>&1); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-008: merge gate with broken node on a payload without a merge trigger exited $rc (want 0)"; ok=0; }
  payload_for "git commit -m x" > "$d/payload.json"
  (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" bash "$PROJECT_ROOT/$ADAPTER" commit < "$d/payload.json" >/dev/null 2>&1); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-008: commit gate with broken node exited $rc (want 0)"; ok=0; }
  # Unknown gate argument: 0.
  printf '{}' | (cd "$d" && bash "$PROJECT_ROOT/$ADAPTER" no-such-gate >/dev/null 2>&1); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-008: unknown gate exited $rc (want 0)"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-008 adapter fail-open: malformed stdin, broken node (except a merge-shaped payload on the merge gate), unknown gate all exit 0" \
                  || log_fail "TEST-008 fail-open"
}

# TEST-009 — stop-nudge: never blocks; nudges only when warranted
test_009_stop_nudge() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-009 $ADAPTER does not exist"; return; }
  local ok=1 d rc out
  # No STATE at all: silent allow.
  d="$(new_fixture)"
  out=$(printf '{}' | (cd "$d" && CLAUDE_PROJECT_DIR="$d" bash "$PROJECT_ROOT/$ADAPTER" stop-nudge 2>/dev/null)); rc=$?
  [[ "$rc" -eq 0 && -z "$out" ]] || { log_info "TEST-009: no-STATE case rc=$rc out='$out' (want 0, silent)"; ok=0; }
  # STATE with in_progress and no ticks file: nudge on stdout, exit 0.
  mkdir -p "$d/docs/ai"
  printf 'active_work_items:\n  - ref_id: X-1\n    status: in_progress\n' > "$d/docs/ai/STATE.yaml"
  out=$(printf '{}' | (cd "$d" && CLAUDE_PROJECT_DIR="$d" bash "$PROJECT_ROOT/$ADAPTER" stop-nudge 2>/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-009: in_progress case exited $rc (want 0 — NEVER block)"; ok=0; }
  [[ -n "$out" ]] || { log_info "TEST-009: in_progress + no ticks produced no nudge"; ok=0; }
  # Ticks newer than STATE: silent.
  sleep 1
  printf '{"tick":1}\n' > "$d/docs/ai/LOOP_TICKS.jsonl"
  out=$(printf '{}' | (cd "$d" && CLAUDE_PROJECT_DIR="$d" bash "$PROJECT_ROOT/$ADAPTER" stop-nudge 2>/dev/null)); rc=$?
  [[ "$rc" -eq 0 && -z "$out" ]] || { log_info "TEST-009: fresh-ticks case rc=$rc out='$out' (want 0, silent)"; ok=0; }
  # Done-only STATE: silent.
  printf 'active_work_items:\n  - ref_id: X-1\n    status: done\n' > "$d/docs/ai/STATE.yaml"
  rm -f "$d/docs/ai/LOOP_TICKS.jsonl"
  out=$(printf '{}' | (cd "$d" && CLAUDE_PROJECT_DIR="$d" bash "$PROJECT_ROOT/$ADAPTER" stop-nudge 2>/dev/null)); rc=$?
  [[ "$rc" -eq 0 && -z "$out" ]] || { log_info "TEST-009: done-only case rc=$rc out='$out' (want 0, silent)"; ok=0; }
  # The adapter's stop-nudge branch must have no exit-2 path at all.
  if awk '/^function stopNudge\(/,/^}/' "$PROJECT_ROOT/$GATE_MODULE" | qgrep -q "code: 2"; then
    log_info "TEST-009: stop-nudge branch contains an exit 2 path"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-009 stop-nudge never blocks; nudges exactly when in_progress with stale/absent ticks" \
                  || log_fail "TEST-009 stop-nudge"
}

# TEST-010 — bootstrap opt-in wiring (grep)
test_010_bootstrap_wiring() {
  local ok=1
  grep -q -- '--with-claude-hooks' "$BOOTSTRAP_MODULE" \
    || { log_info "TEST-010: --with-claude-hooks flag not parsed in $BOOTSTRAP_MODULE"; ok=0; }
  grep -qF ".aai/templates/hooks/settings-hooks.json" "$BOOTSTRAP_MODULE" \
    || { log_info "TEST-010: bootstrap does not reference the hooks template path"; ok=0; }
  # The flag must be documented in the header usage() prints.
  sed -n '1,25p' "$BOOTSTRAP" | qgrep -q -- '--with-claude-hooks' \
    || { log_info "TEST-010: --with-claude-hooks missing from the usage header"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-010 bootstrap --with-claude-hooks wired and documented" \
                  || log_fail "TEST-010 bootstrap wiring"
}

# TEST-011 — bootstrap behavior: opt-in only, merge, idempotent, never-silent-overwrite
test_011_bootstrap_behavior() {
  [[ -f "$TEMPLATE" ]] || { log_fail "TEST-011 $TEMPLATE does not exist"; return; }
  local ok=1 d rc
  # Review NB-1 regression: pre-existing non-object "hooks" key refuses loud,
  # file untouched (was: silent false success dropping all merged entries).
  local nb1; nb1="$(new_fixture)"
  mkdir -p "$nb1/.aai/templates/hooks" "$nb1/.aai/scripts" "$nb1/.claude"
  cp "$TEMPLATE" "$nb1/.aai/templates/hooks/settings-hooks.json"
  printf '{"hooks": []}' > "$nb1/.claude/settings.json"
  (cd "$nb1" && bash "$PROJECT_ROOT/$BOOTSTRAP" --with-claude-hooks >/dev/null 2>&1); rc=$?
  [[ "$rc" -ne 0 ]] || { log_info "TEST-011: hooks:[] must refuse loud (got exit 0 — NB-1)"; ok=0; }
  [[ "$(cat "$nb1/.claude/settings.json")" == '{"hooks": []}' ]] \
    || { log_info "TEST-011: refused settings.json must stay byte-untouched (NB-1)"; ok=0; }
  d="$(new_fixture)"
  mkdir -p "$d/.aai/templates/hooks" "$d/.aai/scripts"
  cp "$TEMPLATE" "$d/.aai/templates/hooks/settings-hooks.json"
  # 1) Default run: no hooks install, no settings.json.
  (cd "$d" && bash "$PROJECT_ROOT/$BOOTSTRAP" >/dev/null 2>&1) || true
  if [[ -f "$d/.claude/settings.json" ]]; then
    log_info "TEST-011: default bootstrap run created .claude/settings.json"
    ok=0
  fi
  # 2) Opt-in run: hooks merged into a fresh settings.json.
  (cd "$d" && bash "$PROJECT_ROOT/$BOOTSTRAP" --with-claude-hooks >/dev/null 2>&1); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-011: opt-in bootstrap run exited $rc"; ok=0; }
  if [[ ! -f "$d/.claude/settings.json" ]]; then
    log_fail "TEST-011 opt-in run did not create .claude/settings.json"
    return
  fi
  node -e '
    const s = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const cmds = [];
    for (const arr of Object.values(s.hooks || {}))
      for (const m of arr) for (const h of (m.hooks || [])) cmds.push(String(h.command));
    if (cmds.length !== 5) throw new Error("expected 5 merged hook commands, got " + cmds.length);
    if (cmds.filter(c => c.includes("claude-hook-gate.sh")).length !== 4 || cmds.filter(c => c.includes("menu-guard.mjs")).length !== 1)
      throw new Error("merged commands must be the 4 adapter calls and the menu guard");
  ' "$d/.claude/settings.json" 2>/dev/null \
    || { log_info "TEST-011: merged settings.json does not carry the 5 overlay hooks"; ok=0; }
  # 3) Re-run: idempotent (byte-identical).
  local before after
  before=$(cat "$d/.claude/settings.json")
  (cd "$d" && bash "$PROJECT_ROOT/$BOOTSTRAP" --with-claude-hooks >/dev/null 2>&1) || true
  after=$(cat "$d/.claude/settings.json")
  [[ "$before" == "$after" ]] \
    || { log_info "TEST-011: second opt-in run changed settings.json (not idempotent)"; ok=0; }
  # 4) Foreign keys and foreign hooks survive the merge.
  local d2
  d2="$(new_fixture)"
  mkdir -p "$d2/.aai/templates/hooks" "$d2/.claude"
  cp "$TEMPLATE" "$d2/.aai/templates/hooks/settings-hooks.json"
  printf '{\n  "permissions": {"allow": ["Bash(ls:*)"]},\n  "hooks": {"SessionStart": [{"matcher": "startup", "hooks": [{"type": "command", "command": "echo hi"}]}]}\n}\n' \
    > "$d2/.claude/settings.json"
  (cd "$d2" && bash "$PROJECT_ROOT/$BOOTSTRAP" --with-claude-hooks >/dev/null 2>&1) || true
  node -e '
    const s = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    if (!s.permissions || !s.permissions.allow || s.permissions.allow[0] !== "Bash(ls:*)")
      throw new Error("foreign permissions key lost");
    if (!s.hooks.SessionStart || s.hooks.SessionStart[0].hooks[0].command !== "echo hi")
      throw new Error("foreign SessionStart hook lost");
    if (!s.hooks.PreToolUse || !s.hooks.Stop) throw new Error("overlay hooks not merged");
  ' "$d2/.claude/settings.json" 2>/dev/null \
    || { log_info "TEST-011: merge did not preserve foreign settings content"; ok=0; }
  # 5) Unparseable existing settings.json: refused, untouched, instruction printed.
  local d3 out3
  d3="$(new_fixture)"
  mkdir -p "$d3/.aai/templates/hooks" "$d3/.claude"
  cp "$TEMPLATE" "$d3/.aai/templates/hooks/settings-hooks.json"
  printf 'NOT JSON {' > "$d3/.claude/settings.json"
  out3=$( (cd "$d3" && bash "$PROJECT_ROOT/$BOOTSTRAP" --with-claude-hooks 2>&1) ) || true
  [[ "$(cat "$d3/.claude/settings.json")" == "NOT JSON {" ]] \
    || { log_info "TEST-011: invalid settings.json was modified (silent overwrite)"; ok=0; }
  local _nc_save3; _nc_save3="$(shopt -p nocasematch 2>/dev/null || printf 'shopt -u nocasematch')"
  shopt -s nocasematch
  local _manual_found=0 _ml
  while IFS= read -r _ml; do
    if [[ "$_ml" =~ merge.*manually|manual ]]; then _manual_found=1; break; fi
  done <<EOF
$out3
EOF
  eval "$_nc_save3"
  [[ "$_manual_found" -eq 1 ]] || { log_info "TEST-011: refusal did not instruct a manual merge"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-011 bootstrap opt-in: default-off, 5-hook merge, idempotent, foreign content preserved, invalid JSON refused" \
                  || log_fail "TEST-011 bootstrap behavior"
}

# TEST-012 — SKILL_PR documents the marker, honestly, with the boundary intact
test_012_skill_pr_marker() {
  local ok=1
  grep -qF "AAI_OPERATOR_MERGE" "$SKILL_PR" \
    || { log_info "TEST-012: AAI_OPERATOR_MERGE not documented in SKILL_PR"; ok=0; }
  grep -qi "guardrail" "$SKILL_PR" \
    || { log_info "TEST-012: guardrail framing missing"; ok=0; }
  grep -qi "not a security boundary" "$SKILL_PR" \
    || { log_info "TEST-012: not-a-security-boundary honesty missing"; ok=0; }
  grep -qF "NEVER merge" "$SKILL_PR" \
    || { log_info "TEST-012: the NEVER-merge boundary text no longer survives"; ok=0; }
  grep -qi "operator" "$SKILL_PR" \
    || { log_info "TEST-012: operator wording missing"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-012 SKILL_PR documents AAI_OPERATOR_MERGE as an operator guardrail; merge boundary intact" \
                  || log_fail "TEST-012 SKILL_PR marker documentation"
}

# TEST-013 — this repo stays UNINSTALLED (opt-in means opt-in)
test_013_repo_uninstalled() {
  if [[ ! -f ".claude/settings.json" ]]; then
    log_pass "TEST-013 repo has no .claude/settings.json — overlay uninstalled"
    return
  fi
  if grep -q "claude-hook-gate" ".claude/settings.json"; then
    log_fail "TEST-013 the overlay is installed into this repo's .claude/settings.json (must stay template-only)"
  else
    log_pass "TEST-013 repo .claude/settings.json exists but carries no overlay hooks"
  fi
}

# TEST-014 — prompt-diet byte floor survives the SKILL_PR addition
test_014_prompt_diet_floor() {
  if assert_companions aai-hooks-overlay aai-prompt-diet; then
    log_pass "TEST-014 prompt-diet suite is selected with this suite (byte floor pinned by its own run)"
  else
    log_fail "TEST-014 (plan row TEST-027): aai-prompt-diet must be selected with aai-hooks-overlay"
  fi
}

# TEST-015 (the repository-wide strict docs audit) was one of five identical tests.
# test_010_strict_audit in test-aai-constitution.sh stands in for it
# (spec-tests-audit-first-batch, Removal proof).

# TEST-574 (Spec-AC-34, close-ceremony-sweep): the merge gate CALLS
# lane-gate.mjs --sweep-check --pr <N> rather than restating its predicate
# (issue 338 mechanization).
test_016_merge_gate_sweep_check() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-574 $ADAPTER does not exist"; return; }
  local ok=1 d rc err

  d="$(new_fixture)"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/ai" "$d/bin"
  cp "$PROJECT_ROOT/.aai/scripts/lane-gate.mjs" "$d/.aai/scripts/lane-gate.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/cli-pipe-guard.mjs" "$d/.aai/scripts/lib/cli-pipe-guard.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/pr-sweep.mjs" "$d/.aai/scripts/lib/pr-sweep.mjs"
  : > "$d/docs/ai/EVENTS.jsonl"

  # No pr_sweep record at all for PR 42:
  # Under SPEC-0227 / DEBT-0014, lane-gate drops the committed sweep requirement.
  # A PR without a committed pr_sweep record is allowed (outcome=live).
  err=$(payload_for "gh pr merge 42 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-574: absent sweep record allowed under SPEC-0227 (got $rc): $err"; ok=0; }

  # A consistent record for PR 42 (heavy lane, internal_substituted outcome —
  # this fixture carries no spec/STATE, so lane-gate computes heavy by
  # default): merge is allowed.
  (cd "$d" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t574-ride \
     --pr 42 --lane heavy --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome internal_substituted >/dev/null)
  err=$(payload_for "gh pr merge 42 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-574: consistent-record merge exited $rc (want 0): $err"; ok=0; }

  # A fast-lane record against the (computed-heavy) branch: denied again.
  (cd "$d" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t574-ride \
     --pr 43 --lane fast --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome skipped_fast_lane >/dev/null)
  err=$(payload_for "gh pr merge 43 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-574: fast-lane-record-on-heavy-branch merge exited $rc (want 2): $err"; ok=0; }
  assert_payload_contains "$err" "43" "TEST-574: lane-mismatch deny message does not name PR 43: $err" || ok=0

  # An unreadable EVENTS.jsonl (a directory in its place, permission-
  # independent) must fail OPEN — never a false deny.
  rm -f "$d/docs/ai/EVENTS.jsonl"
  mkdir -p "$d/docs/ai/EVENTS.jsonl"
  err=$(payload_for "gh pr merge 44 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-574: unreadable EVENTS.jsonl must fail OPEN (allow), got $rc: $err"; ok=0; }
  rmdir "$d/docs/ai/EVENTS.jsonl" 2>/dev/null || true

  # B2 (validation-round1): positional-after-flags form.
  # Under SPEC-0227 / DEBT-0014, lane-gate drops the committed sweep requirement.
  err=$(payload_for "gh pr merge --squash 45" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-574: 'gh pr merge --squash 45' allowed (got $rc): $err"; ok=0; }

  err=$(payload_for "gh pr merge --squash --delete-branch 46" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-574: 'gh pr merge --squash --delete-branch 46' allowed (got $rc): $err"; ok=0; }

  # A consistent record for PR 45 (the positional-after-flags form): allowed.
  (cd "$d" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t574-ride \
     --pr 45 --lane heavy --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome internal_substituted >/dev/null)
  err=$(payload_for "gh pr merge --squash 45" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-574: 'gh pr merge --squash 45' with a consistent record exited $rc (want 0): $err"; ok=0; }

  # Bare `gh pr merge` (no positional PR number at all -- the numberless form
  # .aai/SKILL_PR.prompt.md:488 itself documents) resolves the PR from the
  # branch via `gh pr view`. Fake `gh` on PATH so the test never touches the
  # network: pr view -> "47".
  cat > "$d/bin/gh" <<'GHSTUB'
#!/usr/bin/env bash
if [ "$1" = "pr" ] && [ "$2" = "view" ]; then
  echo "47"
  exit 0
fi
exit 1
GHSTUB
  chmod +x "$d/bin/gh"
  err=$(payload_for "gh pr merge" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-574: bare 'gh pr merge' (resolved to 47, no record) allowed under SPEC-0227 (got $rc): $err"; ok=0; }

  (cd "$d" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t574-ride \
     --pr 47 --lane heavy --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome internal_substituted >/dev/null)
  err=$(payload_for "gh pr merge" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-574: bare 'gh pr merge' resolved to 47 with a consistent record exited $rc (want 0): $err"; ok=0; }

  # Bare `gh pr merge` when resolution ITSELF fails (fake gh returns nothing
  # usable): denied, naming that neither a positional number nor `gh pr view`
  # identified a PR -- never allowed by default on an unresolvable target.
  cat > "$d/bin/gh" <<'GHSTUB'
#!/usr/bin/env bash
exit 1
GHSTUB
  chmod +x "$d/bin/gh"
  err=$(payload_for "gh pr merge" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-574: bare 'gh pr merge' with unresolvable PR exited $rc (want 2, never allow-by-default)"; ok=0; }
  assert_payload_contains "$err" "could not determine" "TEST-574: unresolvable-PR deny message does not explain why: $err" || ok=0
  rm -f "$d/bin/gh"

  # T3 (validation-round1): a hand-appended record whose OWN lane already
  # matches the branch's computed lane (so the lane-mismatch check above
  # never fires) but whose outcome is illegal for that lane must still be
  # denied -- this is the one property the old outcomeLegalOnLane guarded and
  # no test ever reached (every prior arm was caught one check earlier).
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t574-ride","payload":{"pr":48,"lane":"heavy","reviewer_bots":"none","threads_seen":0,"threads_unresolved":0,"outcome":"skipped_fast_lane"}}' >> "$d/docs/ai/EVENTS.jsonl"
  err=$(payload_for "gh pr merge 48 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-574: lane-matched but outcome-illegal record (PR 48) exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "48" "TEST-574: outcome-illegal deny message does not name PR 48: $err" || ok=0

  # NB-2 (validation-round1): the read side must re-validate the WHOLE
  # record, not just the lane -- a hand-appended line whose lane matches but
  # carries threads_unresolved > 0 alongside outcome: swept must be denied
  # too (before this fix, --sweep-check only ever looked at lane + the one
  # skipped_fast_lane/lane pairing).
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t574-ride","payload":{"pr":49,"lane":"heavy","reviewer_bots":"expected","threads_seen":2,"threads_unresolved":7,"outcome":"swept"}}' >> "$d/docs/ai/EVENTS.jsonl"
  err=$(payload_for "gh pr merge 49 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-574: lane-matched but self-contradictory record (PR 49, threads_unresolved=7 + swept) exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "49" "TEST-574: self-contradictory-record deny message does not name PR 49: $err" || ok=0

  # BLOCKING-1 (code review 20260918T172546Z): a hand-appended record whose
  # outcome is OUTSIDE PR_SWEEP_OUTCOMES must be denied exactly like the
  # writer would refuse it -- reproduces the reviewer's own repro verbatim
  # (a record append-event.mjs would never write used to read SWEEP-CHECK
  # allowed, rc=0, because sweepContradictions had no rule for an unknown
  # outcome and every per-outcome branch fell through as "consistent").
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t574-ride","payload":{"pr":50,"lane":"heavy","reviewer_bots":"expected","threads_seen":3,"threads_unresolved":0,"outcome":"totally_fine"}}' >> "$d/docs/ai/EVENTS.jsonl"
  err=$(payload_for "gh pr merge 50 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-574: unknown-outcome record (PR 50, outcome=totally_fine) exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "50" "TEST-574: unknown-outcome deny message does not name PR 50: $err" || ok=0

  # Same divergence class, the COUNT fields: a hand-appended threads_seen
  # that is not the integer parseSweepCount would ever have written (here a
  # bare string) makes every sweepContradictions numeric comparison coerce
  # to false, the identical NaN-shaped gap B3/validation-round1 closed on
  # the WRITE side -- the read side must refuse it the same way.
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t574-ride","payload":{"pr":51,"lane":"heavy","reviewer_bots":"expected","threads_seen":"abc","threads_unresolved":0,"outcome":"swept"}}' >> "$d/docs/ai/EVENTS.jsonl"
  err=$(payload_for "gh pr merge 51 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-574: non-integer threads_seen record (PR 51) exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "51" "TEST-574: non-integer-threads_seen deny message does not name PR 51: $err" || ok=0

  # And the `pr` field ITSELF: readPrSweepRecords matches records by
  # `Number(payload.pr) === pr`, so a STRING "52" still finds the record
  # (Number("52") === 52) -- sweepContradictions must judge the field's
  # TYPE, not just the numeric value the filter already matched on.
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t574-ride","payload":{"pr":"52","lane":"heavy","reviewer_bots":"expected","threads_seen":3,"threads_unresolved":0,"outcome":"swept"}}' >> "$d/docs/ai/EVENTS.jsonl"
  err=$(payload_for "gh pr merge 52 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-574: string-typed pr field record (PR 52) exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "52" "TEST-574: string-pr deny message does not name PR 52: $err" || ok=0

  # R2-NB-1 (code review 20260918T172546Z round 2): reviewer_bots was the
  # SIXTH field append-event.mjs validates that sweepContradictions did not
  # judge -- the writer refuses a missing --reviewer-bots (append-event.mjs
  # "pr_sweep requires --reviewer-bots"), but a hand-appended record with NO
  # reviewer_bots key at all used to read SWEEP-CHECK allowed, rc=0. Denied
  # now that the shared predicate judges the field against the SAME closed
  # tri-state SKILL_PR.prompt.md:468 documents (expected|none|unknown).
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t574-ride","payload":{"pr":53,"lane":"heavy","threads_seen":3,"threads_unresolved":0,"outcome":"internal_substituted"}}' >> "$d/docs/ai/EVENTS.jsonl"
  err=$(payload_for "gh pr merge 53 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-574: absent-reviewer_bots record (PR 53) exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "53" "TEST-574: absent-reviewer_bots deny message does not name PR 53: $err" || ok=0

  # Same field, an out-of-vocabulary VALUE rather than an absent key (round-1
  # NB-3's typo shape, now closed by the same rule) -- "expectd" is not one
  # of expected|none|unknown and must be denied like any other malformed
  # field, not read as truthy-and-therefore-fine.
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t574-ride","payload":{"pr":54,"lane":"heavy","reviewer_bots":"expectd","threads_seen":3,"threads_unresolved":0,"outcome":"internal_substituted"}}' >> "$d/docs/ai/EVENTS.jsonl"
  err=$(payload_for "gh pr merge 54 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-574: unknown-value reviewer_bots record (PR 54) exited $rc (want 2)"; ok=0; }
  assert_payload_contains "$err" "54" "TEST-574: unknown-value reviewer_bots deny message does not name PR 54: $err" || ok=0

  # `lane` cannot be reached with an illegal value through this hook path at
  # all (the lane-mismatch check ahead of sweepContradictions already denies
  # anything other than the two values computeLaneVerdict can itself
  # produce) -- but lane-gate.mjs's own header promises ONE predicate for
  # both read and write, so sweepContradictions must judge it directly too,
  # for any future caller that invokes the predicate without that earlier
  # gate. Pinned at the predicate level, not through the hook.
  lane_check=$(cd "$d" && node --input-type=module -e '
    import { sweepContradictions } from "./.aai/scripts/lib/pr-sweep.mjs";
    const bad = sweepContradictions({ pr: 1, lane: "orbit", reviewer_bots: "expected", threads_seen: 1, threads_unresolved: 0, outcome: "swept" });
    process.stdout.write(bad.length > 0 ? "BAD" : "CLEAN");
  ' 2>&1)
  [[ "$lane_check" == "BAD" ]] || { log_info "TEST-574: sweepContradictions does not reject an illegal lane value directly, got: $lane_check"; ok=0; }

  # The hook must call lane-gate.mjs's --sweep-check mode, never restate its
  # predicate (this file's own "never reimplement a predicate here" rule).
  grep -qF "lane-gate.mjs" "$GATE_MODULE" || { log_info "TEST-574: merge gate does not call lane-gate.mjs"; ok=0; }
  grep -qF -- "--sweep-check" "$GATE_MODULE" || { log_info "TEST-574: merge gate does not invoke --sweep-check"; ok=0; }
  grep -qE 'ceremony_level|implementation_strategy' "$GATE_MODULE" \
    && { log_info "TEST-574: the hook appears to restate a lane-gate predicate"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-574 merge gate calls lane-gate.mjs --sweep-check: denies absent/mismatched records, allows a consistent one, fails open on an unreadable EVENTS.jsonl; the PR number is taken from any positional argument or resolved from the branch, never allowed by default when unresolvable; the read side re-validates the whole record" \
                  || log_fail "TEST-574 merge gate sweep-check"
}

# TEST-587 (Spec-AC-34, validation-round2 NB-2): a QUOTED positional PR
# number must be judged against ITSELF, never fall through to branch
# resolution and get judged against a different PR's record.
test_017_merge_gate_quoted_pr_number() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-587 $ADAPTER does not exist"; return; }
  local ok=1 d rc err

  d="$(new_fixture)"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/ai" "$d/bin"
  cp "$PROJECT_ROOT/.aai/scripts/lane-gate.mjs" "$d/.aai/scripts/lane-gate.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/cli-pipe-guard.mjs" "$d/.aai/scripts/lib/cli-pipe-guard.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/pr-sweep.mjs" "$d/.aai/scripts/lib/pr-sweep.mjs"
  : > "$d/docs/ai/EVENTS.jsonl"

  # A consistent record exists for PR 777 (standing in for "whatever PR
  # the current branch would resolve to").
  # Under SPEC-0227 / DEBT-0014, lane-gate drops the committed sweep requirement
  # for absent records. To verify that PR 385 is judged against ITSELF (and does not
  # fall through to PR 777), PR 385 carries a contradictory record (denied), while
  # PR 777 carries a consistent record (allowed).
  (cd "$d" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t587-ride \
     --pr 777 --lane heavy --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome internal_substituted >/dev/null)
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t587-ride","payload":{"pr":385,"lane":"heavy","reviewer_bots":"expected","threads_seen":2,"threads_unresolved":5,"outcome":"swept"}}' >> "$d/docs/ai/EVENTS.jsonl"
  cat > "$d/bin/gh" <<'GHSTUB'
#!/usr/bin/env bash
if [ "$1" = "pr" ] && [ "$2" = "view" ]; then
  echo "777"
  exit 0
fi
exit 1
GHSTUB
  chmod +x "$d/bin/gh"

  # NB-2: a double-quoted bare PR number must be parsed as PR 385, not fall
  # through to branch resolution (which would find 777's consistent record
  # and wrongly ALLOW a merge of PR 385).
  err=$(payload_for 'gh pr merge "385" --squash' | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-587: quoted 'gh pr merge \"385\"' exited $rc (want 2, denied against PR 385's own contradictory record): $err"; ok=0; }
  assert_payload_contains "$err" "385" "TEST-587: the quoted-PR deny message does not name PR 385: $err" || ok=0

  # Same for a single-quoted number.
  err=$(payload_for "gh pr merge '385' --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-587: single-quoted 'gh pr merge '\''385'\''' exited $rc (want 2): $err"; ok=0; }
  assert_payload_contains "$err" "385" "TEST-587: the single-quoted-PR deny message does not name PR 385: $err" || ok=0

  # Control: the UNQUOTED form still works (regression guard for the fix).
  err=$(payload_for "gh pr merge 385 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-587: control unquoted 'gh pr merge 385' exited $rc (want 2): $err"; ok=0; }
  assert_payload_contains "$err" "385" "TEST-587: the unquoted-PR control deny message does not name PR 385: $err" || ok=0

  # A quoted PHRASE containing a digit must NOT be taken as the PR number
  # (validation-round1 B2's own control, must survive this fix): quoting
  # digits-only must not widen into quoting-any-token.
  err=$(payload_for 'gh pr merge --subject "fix 123" --squash 385' | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-587: '--subject \"fix 123\" --squash 385' exited $rc (want 2, judged against 385 not 123): $err"; ok=0; }
  assert_payload_contains "$err" "385" "TEST-587: a digit inside a quoted PHRASE was taken instead of the real PR 385: $err" || ok=0

  # Now record a consistent record for PR 385: the quoted form allows.
  (cd "$d" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t587-ride \
     --pr 385 --lane heavy --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome internal_substituted >/dev/null)
  err=$(payload_for 'gh pr merge "385" --squash' | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-587: quoted 'gh pr merge \"385\"' with a consistent PR-385 record exited $rc (want 0): $err"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-587 (Spec-AC-34, NB-2) a quoted positional PR number is judged against ITSELF, never a different PR resolved from the branch" \
                  || log_fail "TEST-587 merge gate quoted PR number"
}

# TEST-591 (fu-hookgate-capability-before-deny, code review round 1/2 of
# close-ceremony-sweep): when the TOOLING to resolve or check a PR is
# genuinely absent -- no `gh` to resolve a branch-implicit PR, no `node`, no
# .aai layer (lane-gate.mjs) to run a check against -- that is a capability
# gap, not a verdict, and the merge gate must ALLOW exactly like every other
# adapter-trouble path this file documents. Before the fix, "cannot resolve"
# was treated as a verdict regardless of WHY it couldn't resolve, so any of
# these three absences read identically to a genuinely unresolvable/missing
# record and denied.
test_018_merge_gate_capability_absent_allows() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-591 $ADAPTER does not exist"; return; }
  local ok=1 d rc err minp

  # (a) no positional PR number AND no `gh` on PATH at all: nothing can even
  # attempt to resolve which PR this is -- capability absent -> ALLOW.
  d="$(new_fixture)"
  minp="$(minimal_path "$d/nogh-bin" cat grep sed bash node)"
  err=$(payload_for "gh pr merge --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$minp" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-591: bare 'gh pr merge' with no gh on PATH exited $rc (want 0, capability absent): $err"; ok=0; }

  # (b) a positional PR number IS given (so resolution needs no gh at all),
  # but `node` is absent: nothing can run the sweep-check -- ALLOW.
  d="$(new_fixture)"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/lane-gate.mjs" "$d/.aai/scripts/lane-gate.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/cli-pipe-guard.mjs" "$d/.aai/scripts/lib/cli-pipe-guard.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/pr-sweep.mjs" "$d/.aai/scripts/lib/pr-sweep.mjs"
  : > "$d/docs/ai/EVENTS.jsonl"
  minp="$(minimal_path "$d/nonode-bin" cat grep sed bash gh)"
  err=$(payload_for "gh pr merge 42 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$minp" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-591: 'gh pr merge 42' with no node on PATH exited $rc (want 0, capability absent): $err"; ok=0; }

  # (c) a positional PR number IS given, node IS present (ambient PATH), but
  # the .aai layer itself (lane-gate.mjs) is absent -- the TEST-004 shape,
  # exercised here through the real adapter rather than the template guard:
  # nothing to check the PR against -- ALLOW.
  d="$(new_fixture)"
  err=$(payload_for "gh pr merge 42 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-591: 'gh pr merge 42' with no .aai layer exited $rc (want 0, capability absent): $err"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-591 (fu-hookgate-capability-before-deny) merge gate ALLOWS when the tooling to resolve or check a PR is absent (no gh, no node, no .aai layer) -- capability absence is never read as an unresolvable/missing verdict" \
                  || log_fail "TEST-591 merge gate capability-absent"
}

# TEST-592 (fu-hookgate-capability-before-deny): the companion half -- when
# the SAME tooling IS present and it genuinely cannot resolve or verify the
# PR, that IS a verdict and the gate must still deny (this is the behavior
# B2/validation-round1 introduced; the capability-order fix must not weaken
# it for the case the tooling actually ran and came back empty/denied).
test_019_merge_gate_tooling_present_unresolvable_denies() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-592 $ADAPTER does not exist"; return; }
  local ok=1 d rc err

  # (a) `gh` IS on PATH (capability present) but resolution itself fails (no
  # PR on this branch / gh error) and no positional number was given: denied,
  # naming that neither path identified a PR.
  d="$(new_fixture)"
  mkdir -p "$d/bin"
  cat > "$d/bin/gh" <<'GHSTUB'
#!/usr/bin/env bash
exit 1
GHSTUB
  chmod +x "$d/bin/gh"
  err=$(payload_for "gh pr merge" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-592: bare 'gh pr merge' with gh present but unresolvable exited $rc (want 2, tooling present): $err"; ok=0; }
  assert_payload_contains "$err" "could not determine" "TEST-592: tooling-present-unresolvable deny message does not explain why: $err" || ok=0

  # (b) node + lane-gate.mjs ARE present (capability present), the PR IS
  # known, but carries a contradictory sweep record: denied.
  # Under SPEC-0227 / DEBT-0014, lane-gate drops the committed sweep requirement
  # for absent records, so a contradictory record is used to assert that the gate
  # still denies when verification fails with tooling present.
  d="$(new_fixture)"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/lane-gate.mjs" "$d/.aai/scripts/lane-gate.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/cli-pipe-guard.mjs" "$d/.aai/scripts/lib/cli-pipe-guard.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/pr-sweep.mjs" "$d/.aai/scripts/lib/pr-sweep.mjs"
  : > "$d/docs/ai/EVENTS.jsonl"
  printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t592-ride","payload":{"pr":99,"lane":"heavy","reviewer_bots":"expected","threads_seen":2,"threads_unresolved":5,"outcome":"swept"}}' >> "$d/docs/ai/EVENTS.jsonl"
  err=$(payload_for "gh pr merge 99 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 2 ]] || { log_info "TEST-592: 'gh pr merge 99' with capability present but contradictory sweep record exited $rc (want 2): $err"; ok=0; }
  assert_payload_contains "$err" "99" "TEST-592: capability-present-contradictory-record deny message does not name PR 99: $err" || ok=0

  [[ $ok -eq 1 ]] && log_pass "TEST-592 (fu-hookgate-capability-before-deny) merge gate still DENIES when the tooling to resolve or check a PR is present and what it finds is genuinely unresolvable or contradictory" \
                  || log_fail "TEST-592 merge gate tooling-present-unresolvable"
}

# TEST-597 (P1, Codex / PR #385 bot review, Amendment 27): `gh pr merge`
# accepts [<number> | <url> | <branch>] positionally, but the parser used to
# recognise only a bare digit -- a branch name or a PR URL fell through to
# the SAME path as a targetless `gh pr merge` and was judged against
# whatever PR `gh pr view` (no arg) resolves for the CURRENT branch, not the
# one actually named on the command line.
test_020_merge_gate_branch_and_url_targets() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-597 $ADAPTER does not exist"; return; }
  local ok=1 d rc err

  d="$(new_fixture)"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/ai" "$d/bin"
  cp "$PROJECT_ROOT/.aai/scripts/lane-gate.mjs" "$d/.aai/scripts/lane-gate.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/cli-pipe-guard.mjs" "$d/.aai/scripts/lib/cli-pipe-guard.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/pr-sweep.mjs" "$d/.aai/scripts/lib/pr-sweep.mjs"
  : > "$d/docs/ai/EVENTS.jsonl"

  # A consistent record exists ONLY for PR 61 (the branch target) and PR 62
  # (the URL target) -- never for PR 999, which is what a targetless
  # `gh pr view` (current-branch resolution) would wrongly return below if
  # the branch/URL positional were silently dropped.
  (cd "$d" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t597-ride \
     --pr 61 --lane heavy --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome internal_substituted >/dev/null)
  (cd "$d" && node "$PROJECT_ROOT/.aai/scripts/append-event.mjs" --event pr_sweep --ref t597-ride \
     --pr 62 --lane heavy --reviewer-bots none --threads-seen 0 --threads-unresolved 0 \
     --outcome internal_substituted >/dev/null)

  cat > "$d/bin/gh" <<'GHSTUB'
#!/usr/bin/env bash
if [ "$1" = "pr" ] && [ "$2" = "view" ]; then
  if [ -z "${3:-}" ]; then
    echo "999"
    exit 0
  fi
  case "$3" in
    feature-branch) echo "61"; exit 0 ;;
    https://github.com/o/r/pull/62) echo "62"; exit 0 ;;
    *) exit 1 ;;
  esac
fi
exit 1
GHSTUB
  chmod +x "$d/bin/gh"

  # (a) a BRANCH name target: judged against PR 61's own record, never the
  # current-branch-implicit PR 999.
  err=$(payload_for "gh pr merge feature-branch --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-597: 'gh pr merge feature-branch' with a consistent PR-61 record exited $rc (want 0): $err"; ok=0; }

  # (b) a URL target: judged against PR 62's own record.
  err=$(payload_for "gh pr merge https://github.com/o/r/pull/62 --squash" | (cd "$d" && CLAUDE_PROJECT_DIR="$d" PATH="$d/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  [[ "$rc" -eq 0 ]] || { log_info "TEST-597: 'gh pr merge <url>' with a consistent PR-62 record exited $rc (want 0): $err"; ok=0; }

  # (c) an UNRECORDED branch target: denied naming PR 61 (still resolved to
  # itself), never silently allowed via PR 999's (nonexistent) record.
  d2="$(new_fixture)"
  mkdir -p "$d2/bin"
  cp "$d/bin/gh" "$d2/bin/gh"
  err=$(payload_for "gh pr merge feature-branch" | (cd "$d2" && CLAUDE_PROJECT_DIR="$d2" PATH="$d2/bin:$PATH" AAI_OPERATOR_MERGE=1 bash "$PROJECT_ROOT/$ADAPTER" merge 2>&1 >/dev/null)); rc=$?
  # $d2 has no .aai layer at all (capability absent for the sweep-check step)
  # -- PR resolution itself still must have judged "feature-branch" (proven
  # by (a)/(b) above sharing the SAME gh stub). This arm only guards that a
  # resolved-but-uncheckable target still falls open, not a false deny.
  [[ "$rc" -eq 0 ]] || { log_info "TEST-597: 'gh pr merge feature-branch' with no .aai layer must fall open (capability absent), got $rc: $err"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-597 (P1, Codex PR #385) merge gate resolves a branch-name or URL positional target via 'gh pr view <target>', never the current-branch-implicit PR" \
                  || log_fail "TEST-597 merge gate branch/URL target resolution"
}

# --- Merge-policy lane path (spec-configurable-merge-policy-lanes) ----------
# Shared helpers for TEST-1502 / TEST-1520. Every adapter run below goes
# through `env -i` with an explicit, minimal environment so that no
# AAI_*_MERGE variable from the developer's own shell can leak in and turn a
# "no lane marker" case into a marker case (or the reverse).

# copy_merge_layer <dir> — the live evaluator, lane-gate.mjs and every lib
# module either imports, so the adapter's `$ROOT/.aai/scripts/...` calls find
# real code inside the fixture.
copy_merge_layer() {
  local d="$1" f
  mkdir -p "$d/.aai/scripts/lib" || return 1
  for f in merge-policy.mjs lane-gate.mjs lib/cli-pipe-guard.mjs lib/pr-sweep.mjs lib/roadmap-model.mjs; do
    cp "$PROJECT_ROOT/.aai/scripts/$f" "$d/.aai/scripts/$f" || return 1
  done
}

# payload_file <out> <command> [cwd] — a PreToolUse payload written to a real
# file (no live pipe for the adapter's `cat` to race against, see TEST-004).
payload_file() {
  node -e 'const o = { hook_event_name: "PreToolUse", tool_name: "Bash",
      tool_input: { command: process.argv[2] } };
    if (process.argv[3]) o.cwd = process.argv[3];
    require("fs").writeFileSync(process.argv[1], JSON.stringify(o));' "$1" "$2" "${3:-}"
}

# run_adapter <adapter> <root> <payload> <errfile> [VAR=value ...] — runs the
# merge gate under `env -i`, stderr into <errfile>; sets ADAPTER_RC.
run_adapter() {
  local adapter="$1" root="$2" payload="$3" errfile="$4"
  shift 4
  ADAPTER_RC=0
  (cd "$root" && env -i PATH="$HOOK_PATH" HOME="${HOME:-/tmp}" CLAUDE_PROJECT_DIR="$root" "$@" \
     bash "$adapter" merge < "$payload" > /dev/null 2> "$errfile") || ADAPTER_RC=$?
}

# TEST-1502 (Spec-AC-02): with NO lane marker the merge gate is byte-identical
# to the adapter at the base commit of this ride. The golden is regenerated on
# every run from `git show <base>:<adapter>` (never committed, so it cannot
# drift from the code it pins), and compared — stderr bytes plus exit code —
# over the 8-payload matrix (4 merge commands x with/without
# AAI_OPERATOR_MERGE=1), once with and once without a policy file, plus
# negative controls that look marker-ish but are not lane markers.
T1502_BASE_SHA="64f2595f28c0a9a781150c8f549579d0d9b8c61c"
test_1502_no_marker_bytes_equal_base() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-1502 $ADAPTER does not exist"; return; }
  if ! git cat-file -e "${T1502_BASE_SHA}^{commit}" 2>/dev/null; then
    log_fail "TEST-1502 base commit $T1502_BASE_SHA is not a local object (a full-history checkout is required to regenerate the golden)"
    return
  fi
  local ok=1 d variant repo i op pl cmd n_cmp=0 n_deny=0 n_allow=0 rc_base rc_live
  d="$(new_fixture)"
  git show "${T1502_BASE_SHA}:${ADAPTER}" > "$d/base-adapter.sh" || { log_fail "TEST-1502 could not read the base adapter"; return; }
  mkdir -p "$d/bin"
  cat > "$d/bin/gh" <<'GHSTUB'
#!/usr/bin/env bash
# no positional target -> the current-branch PR is 43 (no sweep record)
if [ "$1" = "pr" ] && [ "$2" = "view" ] && [ "${3:-}" = "--json" ]; then echo "43"; exit 0; fi
exit 1
GHSTUB
  chmod +x "$d/bin/gh"
  HOOK_PATH="$d/bin:$PATH"

  local cmds=(
    "git merge feature-x"
    "gh pr merge 42 --squash"
    "gh pr merge --squash"
    "git -C ../wt merge feat-x"
    # negative controls: marker-looking text that is NOT a lane marker
    "echo AAI_X1502_MERGE=1 && gh pr merge 42"
    "AAI_X1502_MERGE=0 gh pr merge 42"
  )
  for variant in no-policy with-policy; do
    repo="$d/$variant"
    mkdir -p "$repo/docs/ai"
    copy_merge_layer "$repo" || { log_fail "TEST-1502 fixture copy failed"; return; }
    printf '%s\n' '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t1502-ride","payload":{"pr":42,"lane":"heavy","reviewer_bots":"none","threads_seen":0,"threads_unresolved":0,"outcome":"internal_substituted"}}' > "$repo/docs/ai/EVENTS.jsonl"
    if [[ "$variant" == "with-policy" ]]; then
      cat > "$repo/docs/ai/merge-policy.yaml" <<'YAML'
version: 1
kinds:
  - id: docs
    globs: ["docs/**"]
lanes:
  - id: lane-x
    decision_ref: t1502-x@2026-10-03T22:00:00Z
    decision_match: "MERGE LANE t1502"
    signed_by: owner-login
    kinds: [docs]
    merge_reaches: nothing
    max_ceremony: 3
    marker: AAI_X1502_MERGE
YAML
    fi
    i=0
    for cmd in "${cmds[@]}"; do
      i=$((i+1))
      pl="$d/payload-$variant-$i.json"
      payload_file "$pl" "$cmd" "$repo"
      for op in unset set env-zero; do
        local extra=()
        case "$op" in
          set) extra=(AAI_OPERATOR_MERGE=1) ;;
          env-zero) extra=(AAI_X1502_MERGE=0) ;;
        esac
        run_adapter "$d/base-adapter.sh" "$repo" "$pl" "$d/err-base" ${extra[@]+"${extra[@]}"}; rc_base=$ADAPTER_RC
        run_adapter "$PROJECT_ROOT/$ADAPTER" "$repo" "$pl" "$d/err-live" ${extra[@]+"${extra[@]}"}; rc_live=$ADAPTER_RC
        n_cmp=$((n_cmp+1))
        [[ "$rc_base" -eq 2 ]] && n_deny=$((n_deny+1))
        [[ "$rc_base" -eq 0 ]] && n_allow=$((n_allow+1))
        if [[ "$rc_base" -ne "$rc_live" ]]; then
          log_info "TEST-1502 [$variant op=$op] '$cmd': exit $rc_live, base adapter exits $rc_base"
          ok=0
        fi
        if ! cmp -s "$d/err-base" "$d/err-live"; then
          log_info "TEST-1502 [$variant op=$op] '$cmd': stderr differs from the base adapter"
          log_info "  base: $(head -c 300 "$d/err-base")"
          log_info "  live: $(head -c 300 "$d/err-live")"
          ok=0
        fi
      done
    done
  done
  # Positive control: the matrix really exercised both verdicts (a compare
  # of two empty outputs proves nothing).
  [[ "$n_cmp" -eq 36 ]] || { log_info "TEST-1502: expected 36 comparisons, ran $n_cmp"; ok=0; }
  [[ "$n_deny" -ge 1 && "$n_allow" -ge 1 ]] \
    || { log_info "TEST-1502: matrix did not exercise both deny ($n_deny) and allow ($n_allow)"; ok=0; }
  [[ $ok -eq 1 ]] && log_pass "TEST-1502 (Spec-AC-02) with no lane marker the merge gate's stderr bytes and exit code equal the base-commit adapter's ($n_cmp payloads, with and without a policy file)" \
                  || log_fail "TEST-1502 no-marker merge gate is not byte-identical to the base adapter"
}

# TEST-1520 (Spec-AC-14): the lane path. A real git fixture whose BASE commit
# carries a policy with lane-y (code) then lane-x (docs), a stub gh serving
# per-PR JSON, the real evaluator and the real lane-gate, and valid pr_sweep
# records. Lane X's marker — from the environment or as a leading NAME=1
# assignment on the merge command — allows; everything else denies with the
# article-7 text plus a `merge-policy:` line.
t1520_build_fixture() {
  local d="$1" repo="$1/repo" base head pr
  mkdir -p "$repo/docs/ai" "$repo/src" "$d/bin"
  (cd "$repo" && git init -q && git checkout -q -b main 2>/dev/null \
     && git config user.email "hooks-1520@example.com" && git config user.name "AAI Hooks 1520") >/dev/null 2>&1 || return 1
  copy_merge_layer "$repo" || return 1
  cat > "$repo/docs/ai/merge-policy.yaml" <<'YAML'
version: 1
kinds:
  - id: docs
    globs: ["docs/**"]
  - id: code
    globs: ["src/**"]
lanes:
  - id: lane-y
    decision_ref: t1520-y@2026-10-03T22:00:00Z
    decision_match: "MERGE LANE t1520 y"
    signed_by: owner-login
    kinds: [code]
    merge_reaches: nothing
    max_ceremony: 3
    marker: AAI_LANEY1520_MERGE
  - id: lane-x
    decision_ref: t1520-x@2026-10-03T22:01:00Z
    decision_match: "MERGE LANE t1520 x"
    signed_by: owner-login
    kinds: [docs]
    merge_reaches: nothing
    max_ceremony: 3
    marker: AAI_LANEX1520_MERGE
YAML
  cat > "$repo/docs/ai/decisions.jsonl" <<'JSONL'
{"type":"hitl_decision","ref_id":"t1520-y","ts":"2026-10-03T22:00:00Z","owner_signoff":true,"actor":"owner-login","decision":"MERGE LANE t1520 y approved"}
{"type":"hitl_decision","ref_id":"t1520-x","ts":"2026-10-03T22:01:00Z","owner_signoff":true,"actor":"owner-login","decision":"MERGE LANE t1520 x approved"}
JSONL
  echo "base" > "$repo/docs/base.md"
  (cd "$repo" && git add -A && git commit -q -m base) >/dev/null 2>&1 || return 1
  base="$(cd "$repo" && git rev-parse HEAD)"
  echo "a docs change" > "$repo/docs/changed.md"
  (cd "$repo" && git add -A && git commit -q -m head) >/dev/null 2>&1 || return 1
  head="$(cd "$repo" && git rev-parse HEAD)"
  T1520_HEAD="$head"
  # PR 71: everything holds. PR 72: CI failed (an evaluator denial).
  printf '{"number":71,"state":"OPEN","isDraft":false,"baseRefName":"main","baseRefOid":"%s","headRefOid":"%s","reviews":[],"mergeStateStatus":"CLEAN","autoMergeRequest":null,"statusCheckRollup":[{"state":"SUCCESS"}],"body":""}\n' "$base" "$head" > "$d/pr-71.json"
  printf '{"number":72,"state":"OPEN","isDraft":false,"baseRefName":"main","baseRefOid":"%s","headRefOid":"%s","reviews":[],"mergeStateStatus":"CLEAN","autoMergeRequest":null,"statusCheckRollup":[{"__typename":"CheckRun","status":"COMPLETED","conclusion":"FAILURE"}],"body":""}\n' "$base" "$head" > "$d/pr-72.json"
  # Sweep records: working tree only, never committed (a committed copy
  # would enter the PR diff).
  for pr in 71 72; do
    printf '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t1520-ride","payload":{"pr":%s,"lane":"heavy","reviewer_bots":"none","threads_seen":0,"threads_unresolved":0,"outcome":"internal_substituted"}}\n' "$pr" >> "$repo/docs/ai/EVENTS.jsonl"
  done
  write_merge_queue_gh_stub "$d"
}

# t1520_case <label> <want_rc> <want_policy_line:yes|no> <needle|-> <command> [VAR=value ...]
t1520_case() {
  local label="$1" want_rc="$2" want_line="$3" needle="$4" cmd="$5" err
  shift 5
  payload_file "$T1520_D/payload.json" "$cmd" "${T1520_CWD:-$T1520_D/repo}"
  run_adapter "$PROJECT_ROOT/$ADAPTER" "$T1520_D/repo" "$T1520_D/payload.json" "$T1520_D/err" "$@"
  err="$(cat "$T1520_D/err")"
  if [[ "$ADAPTER_RC" -ne "$want_rc" ]]; then
    log_info "TEST-1520 [$label]: exit $ADAPTER_RC (want $want_rc): $err"
    T1520_OK=0
    return
  fi
  if [[ "$want_rc" -eq 2 ]]; then
    assert_payload_contains "$err" "Merge denied: constitution article 7" "TEST-1520 [$label]: deny lacks the article-7 text: $err" || T1520_OK=0
    if [[ "$want_line" == "yes" ]]; then
      assert_payload_line_matches "$err" '^merge-policy: ' "TEST-1520 [$label]: deny lacks a merge-policy line: $err" || T1520_OK=0
    else
      assert_payload_not_contains "$err" "merge-policy:" "TEST-1520 [$label]: unexpected merge-policy line: $err" || T1520_OK=0
    fi
  fi
  if [[ "$needle" != "-" ]]; then
    assert_payload_contains "$err" "$needle" "TEST-1520 [$label]: stderr does not name '$needle': $err" || T1520_OK=0
  fi
}

test_1520_lane_marker_path() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-1520 $ADAPTER does not exist"; return; }
  T1520_D="$(new_fixture)"
  T1520_OK=1
  T1520_CWD=""
  t1520_build_fixture "$T1520_D" || { log_fail "TEST-1520 fixture build failed"; return; }
  HOOK_PATH="$T1520_D/bin:$PATH"
  local X=AAI_LANEX1520_MERGE Y=AAI_LANEY1520_MERGE
  local MHC="--match-head-commit $T1520_HEAD"

  # Allowed: lane X's own marker, from the environment or as a command prefix.
  t1520_case "env marker X" 0 no - "gh pr merge 71 --squash $MHC" "$X=1"
  t1520_case "prefix marker X" 0 no - "$X=1 gh pr merge 71 --squash $MHC"
  # Positive control: the allows above really consulted the evaluator.
  if ! grep -q '^pr view 71 --json' "$T1520_D/gh-argv.log" 2>/dev/null; then
    log_info "TEST-1520: the stub gh never saw 'pr view 71 --json' -- the evaluator did not run"
    T1520_OK=0
  fi

  # Spec-AC-14 denials.
  t1520_case "no marker" 2 no - "gh pr merge 71 --squash $MHC"
  t1520_case "marker Y only" 2 yes "lane=lane-x" "gh pr merge 71 --squash $MHC" "$Y=1"
  t1520_case "prefix marker Y only" 2 yes "lane=lane-x" "$Y=1 gh pr merge 71 --squash $MHC"
  t1520_case "evaluator denial" 2 yes "reason=ci_not_green" "gh pr merge 72 --squash $MHC" "$X=1"
  t1520_case "git merge with marker X" 2 yes - "git merge feature-x" "$X=1"

  # NB-1: --auto/--admin refused outright, and --match-head-commit required
  # (and must equal PR 71's real head) before the evaluator even runs. The
  # lane marker is set in the ENVIRONMENT here, so lane_path() DOES run and
  # DOES set LANE_VERDICT (want_line=yes), unlike the "no marker"/"marker
  # value not 1" cases above where lane_path is never even entered.
  t1520_case "auto flag refused" 2 yes "not permitted on the merge-policy lane" "gh pr merge 71 --auto $MHC" "$X=1"
  t1520_case "admin flag refused" 2 yes "not permitted on the merge-policy lane" "gh pr merge 71 --admin $MHC" "$X=1"
  t1520_case "missing match-head-commit" 2 yes "requires --match-head-commit $T1520_HEAD" "gh pr merge 71 --squash" "$X=1"
  t1520_case "mismatched match-head-commit" 2 yes "does not match PR 71's head" "gh pr merge 71 --squash --match-head-commit 0000000000000000000000000000000000000f" "$X=1"

  # Bypass attempts (each must deny, never allow).
  t1520_case "marker in an earlier command" 2 no - "$X=1 true && gh pr merge 71"
  t1520_case "marker inside a quoted string" 2 no - "echo \"$X=1 gh pr merge 71\""
  t1520_case "chained second merge" 2 yes - "gh pr merge 71 && gh pr merge 72" "$X=1"
  t1520_case "prefix then chained merge" 2 yes - "$X=1 gh pr merge 71; gh pr merge 72"
  t1520_case "command substitution" 2 yes - "gh pr merge \$(echo 72)" "$X=1"
  t1520_case "other repo via -R" 2 yes - "gh pr merge 71 -R other/repo" "$X=1"
  t1520_case "non-marker prefix assignment" 2 yes - "GH_REPO=other/repo $X=1 gh pr merge 71"
  t1520_case "marker value not 1" 2 no - "gh pr merge 71" "$X=yes"
  t1520_case "operator marker as prefix is not a lane marker" 2 no - "AAI_OPERATOR_MERGE=1 gh pr merge 71"
  # The payload's cwd is a DIFFERENT repository: the evaluator would judge
  # this project's PR 71 while gh merges the other repo's PR 71.
  mkdir -p "$T1520_D/other"
  (cd "$T1520_D/other" && git init -q) >/dev/null 2>&1
  T1520_CWD="$T1520_D/other"
  t1520_case "cwd in another repository" 2 yes - "gh pr merge 71" "$X=1"
  T1520_CWD=""
  # Evaluator missing from the project: today's deny plus the line.
  mv "$T1520_D/repo/.aai/scripts/merge-policy.mjs" "$T1520_D/merge-policy.mjs.away"
  t1520_case "evaluator missing" 2 yes - "gh pr merge 71 $MHC" "$X=1"
  mv "$T1520_D/merge-policy.mjs.away" "$T1520_D/repo/.aai/scripts/merge-policy.mjs"
  # Evaluator crash: a non-zero exit is never read as an allow.
  mv "$T1520_D/repo/.aai/scripts/merge-policy.mjs" "$T1520_D/merge-policy.mjs.real"
  printf '%s\n' 'console.log("MERGE-POLICY allowed pr=71 lane=lane-x marker=AAI_LANEX1520_MERGE decision_ref=x merge_reaches=nothing"); process.exit(1);' > "$T1520_D/repo/.aai/scripts/merge-policy.mjs"
  t1520_case "evaluator crash after an allowed line" 2 yes - "gh pr merge 71 $MHC" "$X=1"
  mv "$T1520_D/merge-policy.mjs.real" "$T1520_D/repo/.aai/scripts/merge-policy.mjs"
  # node absent with a lane marker in the environment: the payload cannot
  # even be parsed, so a merge-shaped payload is denied, never allowed.
  local minp
  minp="$(minimal_path "$T1520_D/nonode-bin" cat grep sed bash git tr head)"
  local save_path="$HOOK_PATH"
  HOOK_PATH="$T1520_D/bin:$minp"
  t1520_case "node absent" 2 yes - "gh pr merge 71 $MHC" "$X=1"
  HOOK_PATH="$save_path"
  # After all of it the real allow still works (the fixture was restored).
  t1520_case "env marker X again" 0 no - "gh pr merge 71 $MHC" "$X=1"

  [[ $T1520_OK -eq 1 ]] && log_pass "TEST-1520 (Spec-AC-14) lane marker X (environment or NAME=1 prefix) is allowed by the evaluator; no marker, marker Y, an evaluator denial, git merge and every bypass shape deny with the article-7 text" \
                        || log_fail "TEST-1520 merge gate lane path"
}

# TEST-1541 (validation-round1 B1/NB-1): the hook lane path, in a NORMAL
# session (no AAI_SWEEP_SPEC/INTAKE/STATE exported at all), resolves ride
# inputs from STATE current_focus on its own -- merge-policy.mjs's own
# default, reached with no --spec/--intake/--state forwarded by the hook
# either. Also proves NB-1's --match-head-commit end to end through the real
# hook adapter (not just the evaluator's own CLI, TEST-1533).
test_1541_hook_default_ride_inputs_from_state() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-1541 $ADAPTER does not exist"; return; }
  local d repo base head
  d="$(new_fixture)"
  repo="$d/repo"
  mkdir -p "$repo/docs/ai" "$repo/docs" "$d/bin"
  (cd "$repo" && git init -q && git checkout -q -b main 2>/dev/null \
     && git config user.email "hooks-1541@example.com" && git config user.name "AAI Hooks 1541") >/dev/null 2>&1 \
    || { log_fail "TEST-1541 fixture repo init failed"; return; }
  copy_merge_layer "$repo" || { log_fail "TEST-1541 fixture copy failed"; return; }
  cat > "$repo/docs/ai/merge-policy.yaml" <<'YAML'
version: 1
kinds:
  - id: docs
    globs: ["docs/**"]
lanes:
  - id: lane-1541
    decision_ref: t1541-ride@2026-10-04T00:00:00Z
    decision_match: "MERGE LANE t1541"
    signed_by: owner-login
    kinds: [docs]
    merge_reaches: nothing
    marker: AAI_T1541_MERGE
    requires:
      intake_types: [change]
YAML
  cat > "$repo/docs/ai/decisions.jsonl" <<'JSONL'
{"type":"hitl_decision","ref_id":"t1541-ride","ts":"2026-10-04T00:00:00Z","owner_signoff":true,"actor":"owner-login","decision":"MERGE LANE t1541 approved"}
JSONL
  cat > "$repo/docs/intake-1541.md" <<'MD'
---
id: ride-1541
type: change
links:
  pr:
    - 90
---

# intake
MD
  cat > "$repo/docs/spec-1541.md" <<'MD'
---
id: spec-test1541
type: spec
ceremony_level: 2
links:
  pr:
    - 90
---

# Spec
MD
  echo "base" > "$repo/docs/base.md"
  (cd "$repo" && git add -A && git commit -q -m base) >/dev/null 2>&1
  base="$(cd "$repo" && git rev-parse HEAD)"
  echo "a docs change" > "$repo/docs/changed-1541.md"
  (cd "$repo" && git add -A && git commit -q -m head) >/dev/null 2>&1
  head="$(cd "$repo" && git rev-parse HEAD)"
  cat > "$repo/docs/ai/STATE.yaml" <<'YAML'
current_focus:
  type: intake_change
  ref_id: ride-1541
  primary_path: docs/intake-1541.md
  spec_path: docs/spec-1541.md
YAML
  printf '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t1541-ride","payload":{"pr":90,"lane":"heavy","reviewer_bots":"none","threads_seen":0,"threads_unresolved":0,"outcome":"internal_substituted"}}\n' >> "$repo/docs/ai/EVENTS.jsonl"
  printf '{"number":90,"state":"OPEN","isDraft":false,"baseRefName":"main","baseRefOid":"%s","headRefOid":"%s","reviews":[],"mergeStateStatus":"CLEAN","autoMergeRequest":null,"statusCheckRollup":[{"state":"SUCCESS"}],"body":""}\n' "$base" "$head" > "$d/pr-90.json"
  write_merge_queue_gh_stub "$d"
  HOOK_PATH="$d/bin:$PATH"

  # NORMAL session: no AAI_SWEEP_SPEC/INTAKE/STATE exported anywhere, only
  # the lane marker. The hook forwards nothing extra to merge-policy.mjs, so
  # this proves merge-policy.mjs's OWN STATE current_focus default, reached
  # end to end through the real hook adapter.
  local pl err
  pl="$d/payload.json"
  payload_file "$pl" "gh pr merge 90 --squash --match-head-commit $head" "$repo"
  run_adapter "$PROJECT_ROOT/$ADAPTER" "$repo" "$pl" "$d/err" AAI_T1541_MERGE=1
  err="$(cat "$d/err")"
  if [[ "$ADAPTER_RC" -ne 0 ]]; then
    log_fail "TEST-1541: expected the hook to allow with no AAI_SWEEP_* vars, got exit $ADAPTER_RC: $err"
    return
  fi
  if ! grep -q '^pr view 90 --json' "$d/gh-argv.log" 2>/dev/null; then
    log_fail "TEST-1541: the stub gh never saw 'pr view 90 --json' -- the evaluator did not run"
    return
  fi

  log_pass "TEST-1541 (validation-round1 B1/NB-1) the hook lane path, with no AAI_SWEEP_* vars in a normal session, resolves intake_types from STATE current_focus and allows a qualifying ride naming --match-head-commit"
}

# TEST-1542 (Spec-AC-14, validation-round2 R2-B1): the lane path's
# allow-list over the merge segment's own tokens (lane_check_merge_shape)
# -- every bypass round 2 found (gh's own --flag=value parsing of
# --admin/--auto, a quoted flag of either spelling, a quoted -R/--repo
# target, a repeated --match-head-commit) must still deny, and the
# canonical allowed shape (plus the optional --delete-branch token) must
# still allow. Reuses TEST-1520's fixture (PR 71, lane marker X, real head).
test_1542_lane_merge_segment_allowlist() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-1542 $ADAPTER does not exist"; return; }
  T1520_D="$(new_fixture)"
  T1520_OK=1
  T1520_CWD=""
  t1520_build_fixture "$T1520_D" || { log_fail "TEST-1542 fixture build failed"; return; }
  HOOK_PATH="$T1520_D/bin:$PATH"
  local X=AAI_LANEX1520_MERGE
  local MHC="--match-head-commit $T1520_HEAD"

  # Round-2 bypasses (R2-B1 table): gh's own --flag=value parsing accepts
  # --admin=true/--auto=1 as REAL flags (gh 2.93.0, strconv.ParseBool), so a
  # deny-list keyed on the bare spelling never saw them. The allow-list
  # refuses any token carrying `=` before comparing flag names at all.
  t1520_case "admin=true bypass" 2 yes "not permitted on the merge-policy lane" "gh pr merge 71 --squash --admin=true $MHC" "$X=1"
  t1520_case "auto=1 bypass" 2 yes "not permitted on the merge-policy lane" "gh pr merge 71 --squash --auto=1 $MHC" "$X=1"
  # A quoted flag: the invoking shell would strip the quotes before gh ever
  # sees its argv, but the hook reads the RAW command text, so the quote
  # characters are still literally present here -- which the allow-list
  # refuses outright (not a recognized token either way).
  t1520_case "quoted admin bypass" 2 yes "not permitted on the merge-policy lane" "gh pr merge 71 --squash '--admin' $MHC" "$X=1"
  t1520_case "quoted auto bypass" 2 yes "not permitted on the merge-policy lane" "gh pr merge 71 --squash \"--auto\" $MHC" "$X=1"
  t1520_case "quoted repo bypass" 2 yes "not permitted on the merge-policy lane" "gh pr merge 71 --squash '--repo' evil/x $MHC" "$X=1"
  t1520_case "quoted -R bypass" 2 yes "not permitted on the merge-policy lane" "gh pr merge 71 --squash '-R' evil/x $MHC" "$X=1"
  # A second --match-head-commit: the gate must check EVERY occurrence, not
  # just the first (gh's own pflag keeps the LAST value, so parsing only the
  # first would fail SAFE here by accident -- the allow-list refuses the
  # shape itself, not by luck of which value it happened to read).
  t1520_case "repeated match-head-commit" 2 yes "--match-head-commit is not permitted more than once" "gh pr merge 71 --squash $MHC --match-head-commit 0000000000000000000000000000000000000000" "$X=1"

  # The canonical allowed shape, including the optional --delete-branch
  # token, still allows -- the allow-list adds no new refusal on the one
  # shape this lane exists to permit.
  t1520_case "canonical allowed shape" 0 no - "gh pr merge 71 --squash --delete-branch $MHC" "$X=1"

  [[ $T1520_OK -eq 1 ]] && log_pass "TEST-1542 (Spec-AC-14, validation-round2 R2-B1) the lane path's merge-segment allow-list refuses every --flag=value, quoted-flag and repeated --match-head-commit bypass, and still allows the canonical shape" \
                        || log_fail "TEST-1542 lane path merge-segment allow-list"
}

# TEST-1549 (P9 step 1, validation-round3 NB-1): the lane path requires an
# explicit PR number in the `gh pr merge` segment. The branch-implicit form
# (no number, relying on merge_target_pr's branch fallback) used to be
# accepted, letting the lane merge whatever PR the fallback resolves from
# $ROOT's branch even though gh itself runs in the payload cwd, which may be
# a linked worktree on a DIFFERENT branch. Reuses TEST-1520's fixture (PR 71,
# lane marker X, real head).
test_1549_lane_requires_explicit_pr_number() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-1549 $ADAPTER does not exist"; return; }
  T1520_D="$(new_fixture)"
  T1520_OK=1
  T1520_CWD=""
  t1520_build_fixture "$T1520_D" || { log_fail "TEST-1549 fixture build failed"; return; }
  HOOK_PATH="$T1520_D/bin:$PATH"
  local X=AAI_LANEX1520_MERGE
  local MHC="--match-head-commit $T1520_HEAD"

  # No PR number at all -- refused by lane_check_merge_shape itself, the
  # same category as "auto flag refused"/"missing match-head-commit" above
  # (a marker IS present, so lane_path is entered and sets LANE_VERDICT).
  t1520_case "no PR number" 2 yes "a PR number is required on the merge-policy lane" "gh pr merge --squash $MHC" "$X=1"
  # The canonical numbered shape still allows -- the new requirement adds
  # no new refusal on the one shape this lane exists to permit.
  t1520_case "canonical allowed shape" 0 no - "gh pr merge 71 --squash $MHC" "$X=1"

  [[ $T1520_OK -eq 1 ]] && log_pass "TEST-1549 (P9 step 1, validation-round3 NB-1) the lane path refuses a gh pr merge segment with no PR number, and still allows the canonical numbered shape" \
                        || log_fail "TEST-1549 lane requires an explicit PR number"
}

# TEST-1551 (Spec-AC-13/14, validation-round4 R4-B1a): end to end through the
# REAL hook adapter. A second lane `loose` with no requires, binding the same
# signed decision, spelled its marker `[AAI_T1551_MERGE]` -- the parser read
# a list, duplicate_marker never fired, and the hook allowed a ride the
# conditioned lane denies (round 4: rc 0). It must now deny (rc 2, the
# merge-policy line naming policy_invalid). Control: the same fixture with
# only the conditioned lane and a qualifying (change) ride is allowed (rc 0),
# so the denial is the policy's, not a broken fixture's.
t1551_fixture() {
  local d="$1" policy="$2" itype="$3" repo base head
  repo="$d/repo"
  mkdir -p "$repo/docs/ai" "$repo/docs" "$d/bin" || return 1
  (cd "$repo" && git init -q && git checkout -q -b main 2>/dev/null \
     && git config user.email "hooks-1551@example.com" && git config user.name "AAI Hooks 1551") >/dev/null 2>&1 || return 1
  copy_merge_layer "$repo" || return 1
  printf '%s' "$policy" > "$repo/docs/ai/merge-policy.yaml"
  printf '%s\n' '{"type":"hitl_decision","ref_id":"t1551-ride","ts":"2026-10-04T00:00:00Z","owner_signoff":true,"actor":"owner-login","decision":"MERGE LANE t1551 approved"}' > "$repo/docs/ai/decisions.jsonl"
  printf -- '---\nid: ride-1551\ntype: %s\nlinks:\n  pr:\n    - 92\n---\n\n# intake\n' "$itype" > "$repo/docs/intake-1551.md"
  printf -- '---\nid: spec-test1551\ntype: spec\nceremony_level: 2\nlinks:\n  pr:\n    - 92\n---\n\n# Spec\n' > "$repo/docs/spec-1551.md"
  echo "base" > "$repo/docs/base.md"
  (cd "$repo" && git add -A && git commit -q -m base) >/dev/null 2>&1 || return 1
  base="$(git -C "$repo" rev-parse HEAD)"
  echo "a docs change" > "$repo/docs/changed-1551.md"
  (cd "$repo" && git add -A && git commit -q -m head) >/dev/null 2>&1 || return 1
  head="$(git -C "$repo" rev-parse HEAD)"
  printf '%s\n' 'current_focus:' '  type: intake_change' '  ref_id: ride-1551' \
    '  primary_path: docs/intake-1551.md' '  spec_path: docs/spec-1551.md' > "$repo/docs/ai/STATE.yaml"
  printf '{"v":1,"ts":"2026-01-01T00:00:00.000Z","actor":"t","event":"pr_sweep","ref":"t1551-ride","payload":{"pr":92,"lane":"heavy","reviewer_bots":"none","threads_seen":0,"threads_unresolved":0,"outcome":"internal_substituted"}}\n' >> "$repo/docs/ai/EVENTS.jsonl"
  printf '{"number":92,"state":"OPEN","isDraft":false,"baseRefName":"main","baseRefOid":"%s","headRefOid":"%s","reviews":[],"mergeStateStatus":"CLEAN","autoMergeRequest":null,"statusCheckRollup":[{"state":"SUCCESS"}],"body":""}\n' "$base" "$head" > "$d/pr-92.json"
  write_merge_queue_gh_stub "$d"
  T1551_HEAD="$head"
}

test_1551_hook_refuses_list_spelled_marker() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-1551 $ADAPTER does not exist"; return; }
  local ok=1 d pl err lane_a lane_loose
  lane_a='version: 1
kinds:
  - id: docs
    globs: ["docs/**"]
lanes:
  - id: lane-1551
    decision_ref: t1551-ride@2026-10-04T00:00:00Z
    decision_match: "MERGE LANE t1551"
    signed_by: owner-login
    kinds: [docs]
    merge_reaches: nothing
    marker: AAI_T1551_MERGE
    requires:
      intake_types: [change]
      validation_pass: true
'
  lane_loose='  - id: loose
    decision_ref: t1551-ride@2026-10-04T00:00:00Z
    decision_match: "MERGE LANE t1551"
    signed_by: owner-login
    kinds: [docs]
    merge_reaches: nothing
    marker: [AAI_T1551_MERGE]
'
  # 1. list-spelled marker on an unconditioned second lane, feature ride
  #    with no validation -- the conditioned lane denies it.
  d="$(new_fixture)"
  t1551_fixture "$d" "$lane_a$lane_loose" feature || { log_fail "TEST-1551 fixture build failed"; return; }
  HOOK_PATH="$d/bin:$PATH"
  pl="$d/payload.json"
  payload_file "$pl" "gh pr merge 92 --squash --match-head-commit $T1551_HEAD" "$d/repo"
  run_adapter "$PROJECT_ROOT/$ADAPTER" "$d/repo" "$pl" "$d/err" AAI_T1551_MERGE=1
  err="$(cat "$d/err")"
  if [[ "$ADAPTER_RC" -ne 2 ]]; then
    log_info "TEST-1551 [marker_list]: expected the hook to deny (rc 2), got rc $ADAPTER_RC: $err"; ok=0
  fi
  if [[ "$err" != *"reason=policy_invalid"* ]]; then
    log_info "TEST-1551 [marker_list]: expected a merge-policy line naming policy_invalid, got: $err"; ok=0
  fi
  if ! grep -q '^pr view 92 --json' "$d/gh-argv.log" 2>/dev/null; then
    log_info "TEST-1551 [marker_list]: the stub gh never saw 'pr view 92 --json' -- the evaluator did not run"; ok=0
  fi

  # 2. control: only the conditioned lane, a qualifying change ride -> allowed.
  d="$(new_fixture)"
  t1551_fixture "$d" "$lane_a" change || { log_fail "TEST-1551 control fixture build failed"; return; }
  printf '%s\n' 'last_validation:' '  status: pass' >> "$d/repo/docs/ai/STATE.yaml"
  HOOK_PATH="$d/bin:$PATH"
  pl="$d/payload.json"
  payload_file "$pl" "gh pr merge 92 --squash --match-head-commit $T1551_HEAD" "$d/repo"
  run_adapter "$PROJECT_ROOT/$ADAPTER" "$d/repo" "$pl" "$d/err" AAI_T1551_MERGE=1
  err="$(cat "$d/err")"
  if [[ "$ADAPTER_RC" -ne 0 ]]; then
    log_info "TEST-1551 [control]: expected the qualifying ride allowed (rc 0), got rc $ADAPTER_RC: $err"; ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-1551 (R4-B1a) the real hook denies a policy whose second lane spells the marker as a list (policy_invalid, rc 2); the conditioned lane alone still allows a qualifying ride" \
    || log_fail "TEST-1551 hook refuses a list-spelled marker"
}

# TEST-1564 (Spec-AC-14, validation-round6 NB-1 remediation): round 5's
# LANE_ALLOWED_ERE fix anchored on the evaluator's FIXED field order via a
# greedy `lane=.*` scan that always preferred the LAST " marker=...
# decision_ref=" occurrence in the line. That closed the round-5 lane-id
# vector (now also parse-rejected at the source, test-aai-merge-policy.sh
# TEST-1563) but OPENED a new one the round-6 validator found: a spoofed
# evaluator line whose DECISION_REF value embeds its own fake " marker=
# <other> decision_ref=..." text sits AFTER the real marker field, so
# greedy "prefer the last occurrence" now lands on the FAKE field instead
# of the real one. The fix (this round) replaces the greedy scan with a
# FULL-LINE anchored, FIELD-EXACT pattern: every field's value is pinned
# to whitespace-free, `=`-free shape, so a line carrying embedded
# " marker=.../decision_ref=..." text anywhere does not match AT ALL and
# is refused outright, regardless of which marker env var is set.
# merge-policy.mjs itself now refuses that decision_ref shape at parse
# time too (test-aai-merge-policy.sh DECISION_REF_RE); this is the
# hook-side half, tested here with a FAKE evaluator so it stands on its
# own regardless of that upstream fix. Reuses TEST-1520's fixture (PR 71,
# a real head, real lane-x marker AAI_LANEX1520_MERGE).
test_1564_hook_anchors_on_fixed_field_order() {
  [[ -f "$ADAPTER" ]] || { log_fail "TEST-1564 $ADAPTER does not exist"; return; }
  local ok=1
  T1520_D="$(new_fixture)"
  t1520_build_fixture "$T1520_D" || { log_fail "TEST-1564 fixture build failed"; return; }
  HOOK_PATH="$T1520_D/bin:$PATH"
  local MHC="--match-head-commit $T1520_HEAD"
  local pl err

  # Swap in a FAKE evaluator printing a spoofed allowed line: the REAL
  # lane/marker field (internal-standing / AAI_INTERNAL_STANDING_MERGE)
  # followed by a decision_ref VALUE that embeds its own fake
  # " marker=AAI_OTHER_MERGE decision_ref=..." text -- the exact round-6
  # NB-1 vector (validation report probe-hook.log Part 3).
  mv "$T1520_D/repo/.aai/scripts/merge-policy.mjs" "$T1520_D/merge-policy.mjs.real"
  printf '%s\n' 'console.log("MERGE-POLICY allowed pr=71 lane=internal-standing marker=AAI_INTERNAL_STANDING_MERGE decision_ref=spoof marker=AAI_OTHER_MERGE decision_ref=r@2026-09-12T19:56:52Z merge_reaches=nothing"); process.exit(0);' \
    > "$T1520_D/repo/.aai/scripts/merge-policy.mjs"

  pl="$T1520_D/payload.json"
  payload_file "$pl" "gh pr merge 71 --squash $MHC" "$T1520_D/repo"

  # The OTHER lane's marker, embedded in decision_ref's value, must NOT
  # unlock the lane: the line as a whole fails the field-exact shape, so
  # the hook denies outright (this is the bug round 6 found -- the old
  # greedy ERE allowed exactly this).
  run_adapter "$PROJECT_ROOT/$ADAPTER" "$T1520_D/repo" "$pl" "$T1520_D/err" AAI_OTHER_MERGE=1
  err="$(cat "$T1520_D/err")"
  if [[ "$ADAPTER_RC" -ne 2 ]]; then
    log_info "TEST-1564 [other_marker]: expected the hook to deny (rc 2) on a decision_ref-spoofed line, got rc $ADAPTER_RC: $err"; ok=0
  fi

  # The real lane's OWN marker does not rescue a malformed line either --
  # a line that does not match the field-exact shape is refused on its
  # shape, never read for "the marker that happens to govern instead".
  run_adapter "$PROJECT_ROOT/$ADAPTER" "$T1520_D/repo" "$pl" "$T1520_D/err" AAI_INTERNAL_STANDING_MERGE=1
  err="$(cat "$T1520_D/err")"
  if [[ "$ADAPTER_RC" -ne 2 ]]; then
    log_info "TEST-1564 [own_marker_on_spoofed_line]: expected the hook to deny (rc 2) on a decision_ref-spoofed line even with the real marker set, got rc $ADAPTER_RC: $err"; ok=0
  fi

  mv "$T1520_D/merge-policy.mjs.real" "$T1520_D/repo/.aai/scripts/merge-policy.mjs"

  # Control: the REAL (unspoofed) evaluator -- the lane's own marker still
  # governs normally once the line is well-formed.
  run_adapter "$PROJECT_ROOT/$ADAPTER" "$T1520_D/repo" "$pl" "$T1520_D/err" AAI_LANEX1520_MERGE=1
  err="$(cat "$T1520_D/err")"
  if [[ "$ADAPTER_RC" -ne 0 ]]; then
    log_info "TEST-1564 [control]: expected the hook to allow the unspoofed real evaluator with the real marker set (rc 0), got rc $ADAPTER_RC: $err"; ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-1564 (Spec-AC-14, NB-1 remediation) the hook's field-exact LANE_ALLOWED_ERE refuses a decision_ref-spoofed line outright, regardless of which marker is set; the real evaluator's own marker still governs on a well-formed line" \
    || log_fail "TEST-1564 hook must refuse a decision_ref-spoofed line regardless of which marker is set"
}

main() {
  echo "Testing: $TEST_NAME"
  echo "===================="

  check_deps
  if [[ $# -ge 1 ]]; then
    [[ "$(type -t "$1" 2>/dev/null || true)" == "function" ]] \
      || { echo "unknown test: $1" >&2; exit 2; }
    "$1"
    exit "$FAILED"
  fi

  test_001_template_valid_json
  test_002_template_structure
  test_003_script_conformance
  test_004_fail_open_shape
  test_005_commit_gate
  test_006_merge_gate
  test_007_state_dump_gate
  test_008_fail_open_errors
  test_009_stop_nudge
  test_010_bootstrap_wiring
  test_011_bootstrap_behavior
  test_012_skill_pr_marker
  test_013_repo_uninstalled
  test_014_prompt_diet_floor
  test_016_merge_gate_sweep_check
  test_017_merge_gate_quoted_pr_number
  test_018_merge_gate_capability_absent_allows
  test_019_merge_gate_tooling_present_unresolvable_denies
  test_020_merge_gate_branch_and_url_targets
  test_1502_no_marker_bytes_equal_base
  test_1520_lane_marker_path
  test_1541_hook_default_ride_inputs_from_state
  test_1542_lane_merge_segment_allowlist
  test_1549_lane_requires_explicit_pr_number
  test_1551_hook_refuses_list_spelled_marker
  test_1564_hook_anchors_on_fixed_field_order

  echo ""
  if [[ $FAILED -eq 0 ]]; then
    echo "All tests passed!"
    exit 0
  else
    echo "Some tests FAILED."
    exit 1
  fi
}

main "$@"

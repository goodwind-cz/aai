#!/usr/bin/env bash
#
# Test: branch-per-work-item hygiene guard (SPEC-0070-spec-branch-per-work-item-hygiene)
# Verifies .aai/scripts/branch-guard.mjs — a deterministic, READ-ONLY guard that
# fails closed when the current git branch does not correspond to
# current_focus.ref_id. Implements TEST-001..008 from the frozen spec.
#
# Behavioral tests run the guard inside throwaway git repos (one per condition),
# each carrying its own minimal docs/ai/STATE.yaml, and assert the guard's exit
# code + stderr/stdout. TEST-001 crosses the STATE seam for real: it sets
# current_focus via the REAL writer (state.mjs set-focus), then the guard reads
# it back — producer and consumer both exercised, neither mocked.
#
# The GUARD script under test is overridable so the RED phase can prove the
# tests genuinely discriminate (the guard does not exist pre-fix, so every
# invocation fails ENOENT/non-zero before branch-guard.mjs is implemented):
#   AAI_BRANCH_GUARD   guard under test (default .aai/scripts/branch-guard.mjs)
#
# Usage:
#   bash tests/skills/test-aai-branch-guard.sh            # run all (TEST-001..008)
#   bash tests/skills/test-aai-branch-guard.sh 001 006    # run only selected tests
#
# Exit codes:
#   0  - All selected tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -uo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-branch-guard"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

GUARD="${AAI_BRANCH_GUARD:-$PROJECT_ROOT/.aai/scripts/branch-guard.mjs}"
STATE_CLI="$PROJECT_ROOT/.aai/scripts/state.mjs"

# CHANGE-0180 D4 — the two ceremony scripts that re-check the HEAD pin via
# --expect-branch (TEST-405..408). Overridable so a RED phase can point at a
# pre-change (flag-less) copy and observe the genuine failure.
CCS_SCRIPT="${AAI_CHECK_COMMITTED_SCOPE:-$PROJECT_ROOT/.aai/scripts/check-committed-scope.mjs}"
CWI_SCRIPT="${AAI_CLOSE_WORK_ITEM:-$PROJECT_ROOT/.aai/scripts/close-work-item.mjs}"

# Wiring targets (grep asserts).
SKILL_PR_DOC="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
AGENTS_DOC="$PROJECT_ROOT/.aai/AGENTS.md"

# NON-BLOCKING (validation round 2): TEST-408's pre-change branch-guard.mjs
# used to be extracted from the MOVING ref origin/main — the same
# fu-test031-self-neutralizes-post-merge shape test-aai-release.sh:74 fixed
# for TEST-031 by pinning a fixed blob sha. Pinned instead: the blob sha of
# origin/main's branch-guard.mjs as measured when this pin was recorded,
# genuinely pre-change (166 insertions in the ride's diff).
#
# mutation-gate-for-tests (2026-09-14): pinning ONE file and extracting its
# importers from the moving $base_ref is the same class inverted — once
# CHANGE-0180 merged (PR #381), origin/main's check-committed-scope.mjs
# imported `checkBranchPin`, which the pinned pre-change branch-guard.mjs
# does not export, and this arm died on a module error instead of comparing
# anything. The pre-change TREE is pinned now: the last main commit before
# PR #381 merged. Every one of the four ceremony scripts and every lib they
# import is extracted from that commit, so the "pre-change" side is one
# consistent tree, and the arm keeps proving that a fixture with no pin file
# behaves exactly as it did before the pin existed.
PRE_CHANGE_0180_COMMIT="e6aae10b18aad49eeb2ceb1f3e1de6c4bd1b215f"
BRANCH_GUARD_PIN_SHA="3ea27c8e75f4c6d3cd13c3e504202fe3c782e318"  # == $PRE_CHANGE_0180_COMMIT:.aai/scripts/branch-guard.mjs

TMP_ROOT=""

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

cleanup() {
  if [[ -n "${TMP_ROOT:-}" && -d "$TMP_ROOT" ]]; then
    rm -rf "$TMP_ROOT"
  fi
}
trap cleanup EXIT

# Create a throwaway git repo with an initial commit on `main` and print its
# path. Full mktemp template (LEARNED 2026-07-19); `git init -b main` (never
# assume a default local main). An initial commit makes HEAD born so
# `git rev-parse --abbrev-ref HEAD` returns a real branch name.
make_repo() {  # make_repo <slug>
  local repo
  repo="$(mktemp -d "$TMP_ROOT/${1}.XXXXXX")"
  git init -b main "$repo" >/dev/null 2>&1
  ( cd "$repo" \
    && git -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit \
         --allow-empty -m init >/dev/null 2>&1 )
  echo "$repo"
}

# make_nonrepo <slug> — a throwaway directory with NO .git anywhere up its
# chain (TEST-451: the "not inside a git work tree" arm). TMP_ROOT itself was
# resolved from $TMPDIR/tmp (never under PROJECT_ROOT), so a plain mktemp
# child carries no repo marker.
make_nonrepo() {  # make_nonrepo <slug>
  mktemp -d "$TMP_ROOT/${1}.XXXXXX"
}

# Write a minimal STATE.yaml carrying a current_focus block. A `null` ref_id or
# type is written literally (the degenerate / broken-STATE fixture).
write_state() {  # write_state <repo> <type> <ref_id>
  mkdir -p "$1/docs/ai"
  cat > "$1/docs/ai/STATE.yaml" <<EOF
project_status: active
current_focus:
  type: $2
  ref_id: $3
  primary_path: docs/issues/ISSUE-DRAFT-$3.md
updated_at_utc: 2026-07-22T00:00:00Z
EOF
}

# Run the guard inside <repo>; capture stdout to the OUT global, stderr to ERR,
# and return the guard's real exit code in RC.
OUT=""; ERR=""; RC=0
run_guard() {  # run_guard <repo> [guard-args...]
  local repo="$1"; shift
  local errf
  errf="$(mktemp "$TMP_ROOT/err.XXXXXX")"
  OUT="$( cd "$repo" && node "$GUARD" "$@" 2>"$errf" )"; RC=$?
  ERR="$(cat "$errf")"
  rm -f "$errf"
}

# run_out <repo> <cmd...> — run <cmd...> inside <repo> via a REAL subshell and
# print what it printed. Every NEW call site added in this scope goes through
# this helper instead of a bare `$( cd "$repo" && ... )`: the `cd` then lives
# textually inside a function body, never inside a command substitution — the
# exact raw shape tests/skills/lib/cd-subshell-leak-baseline.tsv ratchets per
# file (check-cd-subshell-leak.mjs), which this file's TEST-403+ additions
# would otherwise have risen against (4 -> 20). Trailing redirections on the
# call (`run_out "$repo" cmd 2>&1`) still apply to the whole invocation, same
# as they did on the bare `cd && cmd` form.
run_out() {
  local repo="$1"; shift
  ( cd "$repo" && "$@" )
}

check_deps() {
  log_info "Checking dependencies..."
  command -v bash >/dev/null 2>&1 || log_skip "bash not found"
  command -v git  >/dev/null 2>&1 || log_skip "git not found"
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v mktemp >/dev/null 2>&1 || log_skip "mktemp not found"
  TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aai-branch-guard-test.XXXXXX")"
  # Resolve through any $TMPDIR symlink (macOS: /tmp, /var -> /private/...) ONCE,
  # here. TEST-408 invokes a script copy under this root directly as node's
  # entry point; node's own module resolution realpaths import.meta.url, and
  # comparing that against an UNRESOLVED process.argv[1] is exactly the
  # fu-ismain-symlink-realpath defect (Spec-AC-22, a later AC in this same
  # scope, not fixed here) — every isMain guard in this repo has it today.
  # Building every fixture path from an already-resolved root sidesteps it for
  # THIS suite without touching that shared guard shape out of turn.
  TMP_ROOT="$(run_out "$TMP_ROOT" pwd -P)"
  log_pass "Dependencies checked"
}

# --- TEST-001 — correct branch passes; STATE seam crossed for real (Spec-AC-01) ---
test_001() {
  log_info "TEST-001: real state.mjs writer sets ref_id; correct fix/<ref> branch -> guard exit 0..."
  [[ -f "$STATE_CLI" ]] || log_fail "state.mjs writer not found: $STATE_CLI"
  local repo ref="my-feature"
  repo="$(make_repo t001)"
  write_state "$repo" intake_issue "placeholder"
  # Producer: the REAL writer sets current_focus (not a hand-edited fixture).
  ( cd "$repo" && node "$STATE_CLI" set-focus --type intake_issue --ref "$ref" \
      --path "docs/issues/ISSUE-DRAFT-$ref.md" ) >/dev/null 2>&1 \
    || log_fail "fixture setup: state.mjs set-focus failed"
  grep -q "ref_id: $ref" "$repo/docs/ai/STATE.yaml" \
    || log_fail "fixture setup: writer did not persist ref_id=$ref"
  ( cd "$repo" && git checkout -b "fix/$ref" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create fix/$ref"
  run_guard "$repo" --base main
  [[ "$RC" -eq 0 ]] || log_fail "correct branch fix/$ref must exit 0 (got $RC; stderr: $ERR)"
  assert_payload_contains "$OUT" "fix/$ref" "stdout must name the matching branch fix/$ref (got: $OUT)"
  assert_payload_contains "$OUT" "$ref" "stdout must name the ref_id $ref (got: $OUT)"
  log_pass "consumer reads back the writer's ref_id; correct branch exits 0 naming branch+ref_id"
}

# --- TEST-002 — on the base branch -> exit 1 + exact remediation (Spec-AC-02) ------
test_002() {
  log_info "TEST-002: on the base branch -> guard exit 1 with exact 'git checkout -b fix/<ref> origin/main' remediation..."
  local repo ref="my-feature"
  repo="$(make_repo t002)"
  write_state "$repo" intake_issue "$ref"
  # Still on `main` (the base) — the ambient-branch trap the issue describes.
  run_guard "$repo" --base main
  [[ "$RC" -eq 1 ]] || log_fail "on the base branch the guard must exit 1 (got $RC; stderr: $ERR)"
  assert_payload_contains "$ERR" "git checkout -b fix/$ref origin/main" "stderr must carry the exact remediation 'git checkout -b fix/$ref origin/main' (got: $ERR)"
  # Negative control / base-precedence: a base branch that COINCIDENTALLY contains
  # the ref_id substring must STILL be reported as exit 1 (base check wins over
  # the containment check), never a false exit-0 pass.
  local repo2
  repo2="$(make_repo t002b)"
  write_state "$repo2" intake_issue "$ref"
  ( cd "$repo2" && git checkout -b "release-$ref" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create release-$ref"
  run_guard "$repo2" --base "release-$ref"
  [[ "$RC" -eq 1 ]] \
    || log_fail "a base branch coincidentally containing the ref_id must still exit 1, never 0 (got $RC)"
  log_pass "base branch -> exit 1 with exact remediation; base precedence beats coincidental containment"
}

# --- TEST-003 — detached HEAD -> exit 2, precedes STATE read (Spec-AC-02) ----------
test_003() {
  log_info "TEST-003: detached HEAD -> guard exit 2 (with readable AND with broken STATE, proving detached precedes the STATE read)..."
  local repo ref="my-feature"
  repo="$(make_repo t003)"
  write_state "$repo" intake_issue "$ref"
  ( cd "$repo" && git checkout --detach >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not detach HEAD"
  run_guard "$repo" --base main
  [[ "$RC" -eq 2 ]] || log_fail "detached HEAD must exit 2 (got $RC; stderr: $ERR)"
  assert_payload_line_matches "$ERR" "git checkout -b .+ origin/main" \
    "detached exit must still print a copy-pasteable remediation (got: $ERR)"
  # Sub-case: detached AND STATE unreadable -> STILL exit 2 (detached check at
  # order item 2 precedes the STATE read at item 3).
  rm -f "$repo/docs/ai/STATE.yaml"
  run_guard "$repo" --base main
  [[ "$RC" -eq 2 ]] \
    || log_fail "detached HEAD must exit 2 even when STATE is unreadable (got $RC) — detached must precede the STATE read"
  log_pass "detached HEAD -> exit 2 with remediation; detached check precedes the STATE read"
}

# --- TEST-004 — branch not containing the ref_id slug -> exit 3 (Spec-AC-02) -------
test_004() {
  log_info "TEST-004: a branch name that does not contain the ref_id slug -> guard exit 3 + remediation..."
  local repo ref="my-feature"
  repo="$(make_repo t004)"
  write_state "$repo" intake_issue "$ref"
  ( cd "$repo" && git checkout -b "feat/unrelated-name" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create feat/unrelated-name"
  run_guard "$repo" --base main
  [[ "$RC" -eq 3 ]] || log_fail "a mismatched branch must exit 3 (got $RC; stderr: $ERR)"
  assert_payload_contains "$ERR" "git checkout -b fix/$ref origin/main" "mismatched exit must print the remediation 'git checkout -b fix/$ref origin/main' (got: $ERR)"
  log_pass "mismatched branch -> exit 3 with remediation"
}

# --- TEST-005 — STATE/ref_id unresolvable -> exit 4, fail-closed + precedence (Spec-AC-03) --
test_005() {
  log_info "TEST-005: empty ref_id / unreadable STATE -> exit 4 (guard AND --suggest); precedence sub-cases..."
  local repo ref
  # Case A — ref_id empty/null: guard mode exit 4 (never a silent pass).
  repo="$(make_repo t005a)"
  write_state "$repo" intake_issue "null"
  ( cd "$repo" && git checkout -b "fix/whatever" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create fix/whatever"
  run_guard "$repo" --base main
  [[ "$RC" -eq 4 ]] || log_fail "empty/null ref_id must exit 4 in guard mode (got $RC; stderr: $ERR)"
  assert_payload_contains_i "$ERR" "ref_id" \
    "exit-4 stderr must name the missing piece (ref_id) (got: $ERR)"
  # Case A' — --suggest with the same broken STATE also exits 4 (never a silent pass).
  run_guard "$repo" --suggest
  [[ "$RC" -eq 4 ]] || log_fail "empty/null ref_id must exit 4 in --suggest mode too (got $RC; stderr: $ERR)"
  # Case B — unreadable STATE (file absent) on a valid branch -> exit 4.
  local repo2
  repo2="$(make_repo t005b)"
  ( cd "$repo2" && git checkout -b "fix/anything" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create fix/anything"
  # no STATE.yaml written at all
  run_guard "$repo2" --base main
  [[ "$RC" -eq 4 ]] || log_fail "unreadable (absent) STATE must exit 4 (got $RC; stderr: $ERR)"
  # Case C — PRECEDENCE: on the base branch WITH broken STATE -> exit 4, NOT 1
  # (the STATE read at order item 3 wins over the base-branch check at item 4).
  local repo3
  repo3="$(make_repo t005c)"
  write_state "$repo3" intake_issue "null"
  # stay on main (the base)
  run_guard "$repo3" --base main
  [[ "$RC" -eq 4 ]] \
    || log_fail "base branch + broken STATE must exit 4 (not 1): STATE read precedes the base-branch check (got $RC)"
  # Case D — PRECEDENCE: detached WITH broken STATE -> exit 2, NOT 4 (detached at
  # item 2 precedes the STATE read at item 3).
  local repo4
  repo4="$(make_repo t005d)"
  ( cd "$repo4" && git checkout --detach >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not detach HEAD"
  # no STATE.yaml
  run_guard "$repo4" --base main
  [[ "$RC" -eq 2 ]] \
    || log_fail "detached + broken STATE must exit 2 (not 4): detached check precedes the STATE read (got $RC)"
  log_pass "empty/unreadable STATE -> exit 4 fail-closed (guard + --suggest); base<-STATE and detached<-STATE precedence hold"
}

# --- TEST-006 — --suggest prints canonical <type-token>/<ref-id> for all 10 types (Spec-AC-04) --
test_006() {
  log_info "TEST-006: --suggest prints exactly <type-token>/<ref-id> to stdout for each of the 10 mapped types, exit 0..."
  local ref="demo-ref" pair type token repo
  for pair in \
      intake_issue:fix intake_hotfix:fix \
      intake_change:feat intake_prd:feat intake_rfc:feat \
      intake_release:chore intake_research:chore \
      technology_extraction:chore maintenance:chore none:chore; do
    type="${pair%%:*}"; token="${pair##*:}"
    repo="$(make_repo "t006-$token")"
    write_state "$repo" "$type" "$ref"
    # Run --suggest from the BASE branch (main): --suggest performs no git-branch
    # check, so it must print identically regardless of the current branch.
    run_guard "$repo" --suggest
    [[ "$RC" -eq 0 ]] || log_fail "--suggest for type=$type must exit 0 (got $RC; stderr: $ERR)"
    [[ "$OUT" == "$token/$ref" ]] \
      || log_fail "--suggest for type=$type must print exactly '$token/$ref' to stdout (got: '$OUT')"
    # stderr must stay empty on the success path (stdout-only contract).
    [[ -z "$ERR" ]] || log_fail "--suggest must print to stdout ONLY; stderr should be empty (got: $ERR)"
  done
  log_pass "--suggest prints exactly <type-token>/<ref-id> for all 10 mapped types, stdout-only, exit 0"
}

# --- TEST-007 — SKILL_PR gains the '0. BRANCH HYGIENE' precondition (Spec-AC-05) ---
test_007() {
  log_info "TEST-007: SKILL_PR.prompt.md carries a '0. BRANCH HYGIENE' precondition naming branch-guard.mjs, before the PUSH step..."
  [[ -f "$SKILL_PR_DOC" ]] || log_fail "missing $SKILL_PR_DOC"
  grep -qF "BRANCH HYGIENE" "$SKILL_PR_DOC" \
    || log_fail "SKILL_PR must contain a '0. BRANCH HYGIENE' precondition (grep -c BRANCH HYGIENE = 0 — RED pre-fix)"
  grep -qF "branch-guard.mjs" "$SKILL_PR_DOC" \
    || log_fail "the BRANCH HYGIENE precondition must name branch-guard.mjs"
  grep -qiE "STOP|do not (stage|push)|non-zero" "$SKILL_PR_DOC" \
    || log_fail "the precondition must instruct STOP on non-zero exit before any push"
  # Ordering: the BRANCH HYGIENE line must appear BEFORE the '5. PUSH + PR' step
  # so it gates staging and push alike.
  local hy_line push_line
  hy_line="$(grep -nF "BRANCH HYGIENE" "$SKILL_PR_DOC" | qhead -1 | cut -d: -f1)"
  push_line="$(grep -nE "PUSH \+ PR|Push the branch" "$SKILL_PR_DOC" | qhead -1 | cut -d: -f1)"
  [[ -n "$hy_line" && -n "$push_line" ]] \
    || log_fail "could not locate both the BRANCH HYGIENE line ($hy_line) and the PUSH line ($push_line)"
  [[ "$hy_line" -lt "$push_line" ]] \
    || log_fail "BRANCH HYGIENE (line $hy_line) must precede the PUSH step (line $push_line)"
  log_pass "SKILL_PR carries the '0. BRANCH HYGIENE' precondition naming branch-guard.mjs before the PUSH step"
}

# --- TEST-008 — AGENTS.md documents the one-branch-per-work-item rule (Spec-AC-06) --
test_008() {
  log_info "TEST-008: AGENTS.md carries a one-branch-per-work-item note naming branch-guard.mjs..."
  [[ -f "$AGENTS_DOC" ]] || log_fail "missing $AGENTS_DOC"
  grep -qF "branch-guard.mjs" "$AGENTS_DOC" \
    || log_fail "AGENTS.md must name branch-guard.mjs (grep -c = 0 — RED pre-fix)"
  grep -qiE "one branch per work item|one-branch-per-work-item|branch per work item|dedicated branch" "$AGENTS_DOC" \
    || log_fail "AGENTS.md must document the one-branch-per-work-item rule"
  log_pass "AGENTS.md documents the one-branch-per-work-item rule naming branch-guard.mjs"
}

# --- TEST-009 — allowlisted non-work-item prefix, set-but-unrelated ref_id -> exit 0 (Spec-AC-01) --
test_009() {
  log_info "TEST-009: chore/, release/, docs/ prefixed branches with a set-but-unrelated ref_id -> guard exit 0 naming the matched prefix..."
  local pair prefix branch repo ref="unrelated-work-item" _bg_nc_restore
  for pair in \
      "chore/:chore/tenant-cleanup" \
      "release/:release/v1.2.3" \
      "docs/:docs/typo-fix"; do
    prefix="${pair%%:*}"; branch="${pair##*:}"
    repo="$(make_repo "t009-${prefix%/}")"
    # ref_id is SET to a value the allowlisted branch name does NOT contain, so the
    # pre-fix guard would fall through to the containment check and exit 3 (RED).
    write_state "$repo" intake_issue "$ref"
    ( cd "$repo" && git checkout -b "$branch" >/dev/null 2>&1 ) \
      || log_fail "fixture setup: could not create $branch"
    run_guard "$repo" --base main
    [[ "$RC" -eq 0 ]] \
      || log_fail "allowlisted branch $branch with an unrelated ref_id must exit 0 (got $RC; stderr: $ERR)"
    assert_payload_contains "$OUT" "$prefix" "stdout must name the matched prefix $prefix (got: $OUT)"
    # Distinct from the ref_id-match pass message — it must NOT claim a ref_id match.
    # Pipe-free, case-insensitive substring NEGATIVE check (spec-assertions-must-not-die-
    # on-their-own-payload): assert_payload_contains_i always auto-fails on a MISS, so it
    # cannot be wrapped in `if ... ; then log_fail` for a negative (found => fail) shape —
    # that would call log_fail on the expected/success (not-found) path instead.
    _bg_nc_restore="$(shopt -p nocasematch 2>/dev/null || printf 'shopt -u nocasematch')"
    shopt -s nocasematch
    case "$OUT" in
      *"matches current_focus.ref_id"*)
        eval "$_bg_nc_restore"
        log_fail "allowlist pass must use a DISTINCT message, not the ref_id-match line (got: $OUT)"
        ;;
    esac
    eval "$_bg_nc_restore"
  done
  log_pass "chore//release//docs/ branches with an unrelated ref_id -> exit 0 with a distinct prefix-naming message"
}

# --- TEST-010 — allowlisted prefix with a CLEARED ref_id (Tier B, STATE readable) -> exit 0 (Spec-AC-01) --
test_010() {
  log_info "TEST-010: chore/ branch with a cleared/empty ref_id (STATE readable) -> guard exit 0 (Tier B)..."
  local repo
  repo="$(make_repo t010)"
  # STATE opens fine but carries no focus (ref_id null) — Tier B. Pre-fix this
  # exited 4 via the combined item-3 check; post-fix the allowlist lets it pass.
  write_state "$repo" intake_issue "null"
  ( cd "$repo" && git checkout -b "chore/tenant-cleanup" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create chore/tenant-cleanup"
  run_guard "$repo" --base main
  [[ "$RC" -eq 0 ]] \
    || log_fail "allowlisted branch with a cleared ref_id (Tier B) must exit 0 (got $RC; stderr: $ERR)"
  assert_payload_contains "$OUT" "chore/" "stdout must name the matched prefix chore/ (got: $OUT)"
  log_pass "allowlisted branch + cleared ref_id (Tier B) -> exit 0"
}

# --- TEST-011 — allowlisted prefix but STATE FILE ABSENT (Tier A) -> exit 4 (Spec-AC-04) --
# NON-DISCRIMINATING BY DESIGN: exit 4 both before and after this change. Pins that
# a genuinely unreadable STATE still fails closed even on an allowlisted branch.
test_011() {
  log_info "TEST-011: chore/ branch with STATE.yaml absent (Tier A) -> guard exit 4 (allowlist never overrides an unreadable file)..."
  local repo
  repo="$(make_repo t011)"
  # No write_state — STATE.yaml is genuinely absent (Tier A), not merely empty.
  ( cd "$repo" && git checkout -b "chore/tenant-cleanup" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create chore/tenant-cleanup"
  run_guard "$repo" --base main
  [[ "$RC" -eq 4 ]] \
    || log_fail "allowlisted branch with an absent STATE (Tier A) must exit 4 (got $RC; stderr: $ERR)"
  log_pass "allowlisted branch + absent STATE (Tier A) -> exit 4, fail-closed"
}

# --- TEST-012 — base-vs-allowlist collision -> exit 1, base wins (Spec-AC-02) --
# NON-DISCRIMINATING BY DESIGN: exit 1 both before and after. Pins that the
# base-branch check always precedes the allowlist check.
test_012() {
  log_info "TEST-012: branch AND --base both 'chore/legacy-main' -> guard exit 1 (base check precedes the allowlist)..."
  local repo ref="valid-unrelated-ref"
  repo="$(make_repo t012)"
  write_state "$repo" intake_issue "$ref"
  ( cd "$repo" && git checkout -b "chore/legacy-main" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create chore/legacy-main"
  run_guard "$repo" --base "chore/legacy-main"
  [[ "$RC" -eq 1 ]] \
    || log_fail "a branch that is simultaneously the base AND allowlist-shaped must exit 1, never 0 (got $RC; stderr: $ERR)"
  log_pass "base-vs-allowlist collision -> exit 1 (base check wins over the allowlist)"
}

# --- TEST-013 — git REFUSES to read the repo -> relay git's own message ---
# Bites the real downstream failure: a Windows Codex run hit a safe.directory
# ownership refusal and the guard answered "not inside a git work tree", which
# is both false (the caller IS in a work tree) and useless (it drops the exact
# `git config --global --add safe.directory ...` line git had just printed).
# safe.directory itself needs a foreign owner, so this arm reproduces the same
# CLASS with a portable fixture: a .git file pointing at a gitdir that is not
# there. What is asserted is the PROPERTY — whatever git said reaches the
# operator — never git's exact wording, which differs by version and platform
# (macOS names the missing gitdir; the Linux CI runner prints "(null)").
test_013() {
  log_info "TEST-013: git refuses the repo -> guard relays git stderr, never the false work-tree claim..."
  local repo="$TMP_ROOT/t013" missing="$TMP_ROOT/t013-absent-gitdir"
  mkdir -p "$repo" || log_fail "fixture setup: could not create $repo"
  printf 'gitdir: %s\n' "$missing" > "$repo/.git" \
    || log_fail "fixture setup: could not write the dangling .git link"

  # Precondition: git really refuses this fixture, and says something. Take
  # git's FIRST line as the thing that must survive to the operator.
  local git_said
  git_said="$( cd "$repo" && git rev-parse --is-inside-work-tree 2>&1 >/dev/null | qhead -1 )"
  [[ -n "$git_said" ]] \
    || log_fail "fixture is not exercising a git refusal (git printed nothing)"
  [[ "$git_said" == fatal:* ]] \
    || log_fail "fixture did not produce a git refusal (git said: $git_said)"

  run_guard "$repo"
  [[ "$RC" -eq 4 ]] || log_fail "a git refusal must still exit 4 (got $RC; stderr: $ERR)"
  # 1. git's own diagnosis reaches the operator, verbatim. This is the whole
  #    point: for safe.directory that line carries the remediation.
  [[ "$ERR" == *"$git_said"* ]] \
    || log_fail "guard did not relay git's own message (git said: $git_said; guard said: $ERR)"
  # 2. and the false claim must NOT be what the operator is told instead.
  [[ "$ERR" != *"not inside a git work tree"* ]] \
    || log_fail "guard still asserts 'not inside a git work tree' for a git refusal (stderr: $ERR)"

  # The OTHER failure that lands here: no repository at all. git writes a fatal
  # for that too, so stderr alone cannot separate the two — and telling someone
  # standing in an empty directory that git "refused to read this repository"
  # is just a second false diagnosis replacing the first. This control pins the
  # discrimination, not merely the exit code.
  local bare="$TMP_ROOT/t013-no-repo"
  mkdir -p "$bare" || log_fail "fixture setup: could not create $bare"
  run_guard "$bare"
  [[ "$RC" -eq 4 ]] || log_fail "a directory outside any repo must exit 4 (got $RC; stderr: $ERR)"
  [[ "$ERR" == *"not inside a git work tree"* ]] \
    || log_fail "outside any repository the plain sentence is the TRUE one and must be used (stderr: $ERR)"
  [[ "$ERR" != *"refused to read this repository"* ]] \
    || log_fail "no repository is not a refusal; the guard must not report one (stderr: $ERR)"

  log_pass "git refusal -> git's own message relayed verbatim, false work-tree claim withheld"
}

# --- TEST-014 — absent-vs-corrupt STATE discrimination (state-route-exists-but-is-undiscoverable) --
# Tier A (fileReadable:false) collapsed "does not exist" and "exists but
# unreadable" into one false message ("ref_id is not set in STATE.yaml" is a
# lie when there is no STATE.yaml at all) plus a remediation that fixes
# nothing for the absent case (`git checkout -b ...` never creates the file).
# Three fixtures: genuinely ABSENT (no file at all), genuinely UNREADABLE-BUT-
# PRESENT (a directory sits where the file should be — a real fs-level read
# failure, not a parse failure), and genuinely MALFORMED CONTENT (a file that
# exists and reads fine but contains no parseable YAML at all, per the issue's
# own "deliberately corrupted YAML" fixture). Only the first may name
# check-state.mjs --repair; the other two must keep today's cautious text
# UNCHANGED and must NOT suggest --repair, which would silently do nothing to
# a file `check-state.mjs`'s own `createFromTemplate` skips (it only fires
# `if (!fs.existsSync(abs))`).
test_014() {
  log_info "TEST-014: absent STATE names the real bootstrap route; a present-but-unreadable/malformed STATE keeps today's cautious text and never suggests --repair..."
  local repo

  # Case A — genuinely absent: no docs/ai/STATE.yaml at all.
  repo="$(make_repo t014a)"
  ( cd "$repo" && git checkout -b "fix/whatever" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create fix/whatever"
  run_guard "$repo" --base main
  [[ "$RC" -eq 4 ]] || log_fail "absent STATE must exit 4 (got $RC; stderr: $ERR)"
  [[ "$ERR" == *"does not exist"* ]] \
    || log_fail "absent STATE must say the file does not exist (got: $ERR)"
  [[ "$ERR" == *"check-state.mjs --repair"* ]] \
    || log_fail "absent STATE must name check-state.mjs --repair (got: $ERR)"
  [[ "$ERR" == *"state.mjs set-focus"* ]] \
    || log_fail "absent STATE must name state.mjs set-focus (got: $ERR)"
  [[ "$ERR" != *"ref_id is not set in STATE.yaml"* ]] \
    || log_fail "absent STATE must NOT claim a field 'is not set' in a file that does not exist (got: $ERR)"
  [[ "$ERR" != *"git checkout -b chore/<ref-id>"* ]] \
    || log_fail "absent STATE must NOT print the checkout remediation, which fixes nothing here (got: $ERR)"

  # Case B — present but genuinely unreadable at the fs level: a directory
  # sits where STATE.yaml should be, so fs.readFileSync fails even though
  # fs.existsSync is true. This is the real "exists but corrupt" branch of the
  # fix, distinct from Case A only via existsSync, per the ride's own
  # instruction ("fs.existsSync is enough").
  repo="$(make_repo t014b)"
  mkdir -p "$repo/docs/ai/STATE.yaml" \
    || log_fail "fixture setup: could not create the directory-as-STATE.yaml fixture"
  ( cd "$repo" && git checkout -b "fix/whatever" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create fix/whatever"
  run_guard "$repo" --base main
  [[ "$RC" -eq 4 ]] || log_fail "unreadable-but-present STATE must exit 4 (got $RC; stderr: $ERR)"
  [[ "$ERR" == *"ref_id is not set in STATE.yaml"* ]] \
    || log_fail "unreadable-but-present STATE must keep today's cautious text (got: $ERR)"
  [[ "$ERR" != *"check-state.mjs --repair"* ]] \
    || log_fail "unreadable-but-present STATE must NOT suggest --repair (it would silently do nothing) (got: $ERR)"
  [[ "$ERR" != *"does not exist"* ]] \
    || log_fail "unreadable-but-present STATE must NOT be reported as absent (got: $ERR)"

  # Case C — present, reads fine, but the content is not parseable YAML at
  # all (the issue's own "deliberately corrupted YAML" fixture). readScalar
  # simply finds no ref_id in it, landing on the SAME cautious Tier-B message
  # as "STATE exists but no focus was ever set" — correct, since that message
  # is still true of this file (no ref_id IS found in it).
  repo="$(make_repo t014c)"
  mkdir -p "$repo/docs/ai" \
    || log_fail "fixture setup: could not create $repo/docs/ai"
  printf ': : : garbage {{{ not yaml at all\n' > "$repo/docs/ai/STATE.yaml"
  ( cd "$repo" && git checkout -b "fix/whatever" >/dev/null 2>&1 ) \
    || log_fail "fixture setup: could not create fix/whatever"
  run_guard "$repo" --base main
  [[ "$RC" -eq 4 ]] || log_fail "malformed-content STATE must exit 4 (got $RC; stderr: $ERR)"
  [[ "$ERR" == *"ref_id is not set in STATE.yaml"* ]] \
    || log_fail "malformed-content STATE must keep today's cautious text (got: $ERR)"
  [[ "$ERR" != *"check-state.mjs --repair"* ]] \
    || log_fail "malformed-content STATE must NOT suggest --repair (got: $ERR)"
  [[ "$ERR" != *"does not exist"* ]] \
    || log_fail "malformed-content STATE must NOT be reported as absent (got: $ERR)"

  log_pass "absent STATE names the real bootstrap route; unreadable-but-present and malformed-content STATE both keep today's cautious text with no --repair suggestion"
}

# --- TEST-405 — --pin + a plain checkout of another branch -> --verify-pin
#     exits non-zero, naming expected/actual and citing a concurrent session
#     (CHANGE-0180 AC-001/AC-003, Spec-AC-03) --------------------------------
test_405() {
  log_info "TEST-405: --pin then a plain checkout of another branch -> --verify-pin refuses, citing a concurrent session..."
  local repo; repo="$(make_repo t405)"
  ( cd "$repo" && git checkout -qb feat/pinned ) \
    || log_fail "fixture setup: could not create feat/pinned"
  ( cd "$repo" && git checkout -qb other/session main ) \
    || log_fail "fixture setup: could not create other/session"
  ( cd "$repo" && git checkout -q feat/pinned ) \
    || log_fail "fixture setup: could not return to feat/pinned"

  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "--pin on a clean branch must exit 0 (got $RC; stderr: $ERR)"

  # A plain `git checkout` of another EXISTING branch — the real shape of a
  # second live session in the same worktree moving HEAD (the P1 scar).
  ( cd "$repo" && git checkout -q other/session ) \
    || log_fail "fixture setup: could not simulate the concurrent checkout"

  run_guard "$repo" --verify-pin
  [[ "$RC" -ne 0 ]] || log_fail "--verify-pin after a concurrent checkout must exit non-zero (got 0)"
  assert_payload_contains "$ERR" "feat/pinned" "refusal must name the EXPECTED branch"
  assert_payload_contains "$ERR" "other/session" "refusal must name the ACTUAL branch"
  assert_payload_contains "$ERR" "concurrent session" "refusal must cite a concurrent session"

  # SAME branch name, DIFFERENT sha (a concurrent session resetting/rebasing
  # this exact branch, or a later commit landing under the ceremony) must
  # ALSO refuse — the pin compares the SHA, not merely the branch name. A
  # guard that dropped the sha half of the comparison would pass this.
  ( cd "$repo" && git checkout -q feat/pinned ) \
    || log_fail "fixture setup: could not return to feat/pinned for the same-branch/new-sha case"
  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "--pin (second round) must exit 0 (got $RC; stderr: $ERR)"
  ( cd "$repo" && git -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit --allow-empty -qm "concurrent commit on the same branch" ) \
    || log_fail "fixture setup: could not add a new commit on feat/pinned"
  run_guard "$repo" --verify-pin
  [[ "$RC" -ne 0 ]] || log_fail "--verify-pin must refuse a SAME-branch, DIFFERENT-sha move (got exit 0) — the sha half of the comparison is not being checked"
  assert_payload_contains "$ERR" "feat/pinned" "same-branch/new-sha refusal must still name the branch"

  log_pass "--verify-pin refuses a plain concurrent checkout, naming expected/actual and citing a concurrent session; a same-branch new-sha move also refuses"
}

# --- TEST-406 — detached HEAD and a renamed branch produce DISTINCT
#     messages/exit codes, neither the concurrent-session text (Spec-AC-03) --
test_406() {
  log_info "TEST-406: detached HEAD and a renamed pinned branch each get a distinct message and exit code, neither the concurrent-session text..."
  local repo; repo="$(make_repo t406)"

  # (a) detached HEAD under the pin.
  ( cd "$repo" && git checkout -qb feat/detach-me ) \
    || log_fail "fixture setup: could not create feat/detach-me"
  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "--pin must exit 0 (got $RC; stderr: $ERR)"
  ( cd "$repo" && git checkout -q --detach HEAD ) \
    || log_fail "fixture setup: could not detach HEAD"
  run_guard "$repo" --verify-pin
  local detached_rc="$RC" detached_err="$ERR"
  [[ "$detached_rc" -ne 0 ]] || log_fail "--verify-pin under detached HEAD must exit non-zero (got 0)"
  assert_payload_contains "$detached_err" "detach" "detached-HEAD message must say so"
  assert_payload_not_contains "$detached_err" "concurrent session" "detached HEAD must NOT read as the concurrent-session cause"

  # (b) branch renamed under the pin (still on it, same sha, new name).
  repo="$(make_repo t406b)"
  ( cd "$repo" && git checkout -qb feat/rename-me ) \
    || log_fail "fixture setup: could not create feat/rename-me"
  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "--pin must exit 0 (got $RC; stderr: $ERR)"
  ( cd "$repo" && git branch -m feat/rename-me feat/renamed-under-pin ) \
    || log_fail "fixture setup: could not rename the pinned branch"
  run_guard "$repo" --verify-pin
  local renamed_rc="$RC" renamed_err="$ERR"
  [[ "$renamed_rc" -ne 0 ]] || log_fail "--verify-pin after a rename must exit non-zero (got 0)"
  assert_payload_contains "$renamed_err" "renamed" "renamed-branch message must say so"
  assert_payload_not_contains "$renamed_err" "concurrent session" "a rename must NOT read as the concurrent-session cause"

  [[ "$detached_rc" -ne "$renamed_rc" ]] \
    || log_fail "detached HEAD and a renamed branch must produce DISTINCT exit codes (both were $detached_rc)"

  log_pass "detached HEAD and a renamed pinned branch each report distinctly, never as a concurrent session, with distinct exit codes ($detached_rc vs $renamed_rc)"
}

# --- TEST-407 — a pin in place + HEAD moved -> both ceremony scripts
#     refuse BEFORE writing (CHANGE-0180 D4, Spec-AC-03) ---------------------
test_407() {
  log_info "TEST-407: pin + moved HEAD -> check-committed-scope and close-work-item both refuse before writing..."
  local repo; repo="$(make_repo t407)"
  ( cd "$repo" && git checkout -qb feat/ceremony ) \
    || log_fail "fixture setup: could not create feat/ceremony"
  ( cd "$repo" && git checkout -qb other/concurrent main ) \
    || log_fail "fixture setup: could not create other/concurrent"
  ( cd "$repo" && git checkout -q feat/ceremony ) \
    || log_fail "fixture setup: could not return to feat/ceremony"
  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "--pin must exit 0 (got $RC; stderr: $ERR)"

  local before_log before_status
  before_log="$(run_out "$repo" git log --format=%H --all)"
  before_status="$(run_out "$repo" git status --porcelain)"

  # A second session moves HEAD in this same worktree.
  ( cd "$repo" && git checkout -q other/concurrent ) \
    || log_fail "fixture setup: could not simulate the concurrent checkout"

  local rc out
  out="$(run_out "$repo" node "$CCS_SCRIPT" --expect-branch feat/ceremony --from-state 2>&1)"; rc=$?
  [[ "$rc" -ne 0 ]] || log_fail "check-committed-scope.mjs must refuse when HEAD moved under the pin (got exit 0; output: $out)"
  assert_payload_contains "$out" "REFUSED" "check-committed-scope.mjs must name the refusal"

  out="$(run_out "$repo" node "$CWI_SCRIPT" --ref whatever-slug --pr TBD --commit deadbeef --expect-branch feat/ceremony 2>&1)"; rc=$?
  [[ "$rc" -ne 0 ]] || log_fail "close-work-item.mjs must refuse when HEAD moved under the pin (got exit 0; output: $out)"
  assert_payload_contains "$out" "REFUSED" "close-work-item.mjs must name the refusal"

  local after_log after_status
  after_log="$(run_out "$repo" git log --format=%H --all)"
  after_status="$(run_out "$repo" git status --porcelain)"
  [[ "$after_log" == "$before_log" ]] \
    || log_fail "no commit must have been created by any of the two refused invocations"
  [[ "$after_status" == "$before_status" ]] \
    || log_fail "no path must have been staged/modified by any of the two refused invocations (before: [$before_status] after: [$after_status])"

  log_pass "both ceremony scripts refuse before writing when HEAD moved under the pin; git log/status unchanged"
}

# --- TEST-408 — no pin file -> both scripts + branch-guard.mjs are
#     byte-identical to their pre-change selves (CHANGE-0180 AC-004) --------
test_408() {
  log_info "TEST-408: with no pin file, --expect-branch/--verify-pin are no-ops — stdout+exit identical to the pre-change scripts..."
  # Validation round 1 BLOCKING-2: `git show HEAD:<path>` is NOT the
  # pre-change script — the CHANGE-0180 edit to these four files is already
  # COMMITTED on this ride's branch (`git show HEAD:.aai/scripts/branch-guard.mjs
  # | grep -c verify-pin` = 8), so that extraction compared the working tree
  # against its own post-change HEAD: an identity check, not a regression
  # check. The genuine pre-change blob is `origin/main` (falling back to
  # `main` for a checkout with no remote), resolved once and FAILED CLOSED
  # (never soft-skipped) if neither ref resolves — this arm's whole claim is
  # unverifiable without a real base, and a false PASS there would be the
  # exact DEBT-0004 shape this scope's other fixes remove. Every one of the
  # four has relative `./lib/...` imports, so the extracted copies must sit
  # BESIDE an extracted lib/ directory, not as flat mktemp files, or node's
  # module resolution fails before the script's own logic ever runs.
  # The pre-change side is ONE consistent tree: see PRE_CHANGE_0180_COMMIT
  # above (no moving ref is consulted).
  local oldroot oldccs oldcbpg oldcwi oldguard libfile libname pre_ref
  pre_ref="$PRE_CHANGE_0180_COMMIT"
  git -C "$PROJECT_ROOT" cat-file -e "$pre_ref^{commit}" 2>/dev/null \
    || log_fail "TEST-408 UNCOVERED — the pinned pre-change commit $pre_ref is not present in this clone (shallow?)"
  oldroot="$(mktemp -d "$TMP_ROOT/old-scripts.XXXXXX")"
  mkdir -p "$oldroot/lib"
  for libfile in "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs; do
    libname="$(basename "$libfile")"
    # A lib that did not exist at the pinned commit is simply absent on the
    # pre-change side (never an empty file that would shadow a module error).
    if git -C "$PROJECT_ROOT" cat-file -e "$pre_ref:.aai/scripts/lib/$libname" 2>/dev/null; then
      ( cd "$PROJECT_ROOT" && git show "$pre_ref:.aai/scripts/lib/$libname" ) > "$oldroot/lib/$libname"
    fi
  done
  oldccs="$oldroot/check-committed-scope.mjs"
  oldcwi="$oldroot/close-work-item.mjs"
  oldguard="$oldroot/branch-guard.mjs"
  ( cd "$PROJECT_ROOT" && git show "$pre_ref:.aai/scripts/check-committed-scope.mjs" ) > "$oldccs" \
    || log_fail "could not extract pre-change check-committed-scope.mjs from $pre_ref"
  ( cd "$PROJECT_ROOT" && git show "$pre_ref:.aai/scripts/close-work-item.mjs" ) > "$oldcwi" \
    || log_fail "could not extract pre-change close-work-item.mjs from $pre_ref"
  ( cd "$PROJECT_ROOT" && git show "$pre_ref:.aai/scripts/branch-guard.mjs" ) > "$oldguard" \
    || log_fail "could not extract pre-change branch-guard.mjs from $pre_ref"
  [[ "$(git -C "$PROJECT_ROOT" rev-parse "$pre_ref:.aai/scripts/branch-guard.mjs")" == "$BRANCH_GUARD_PIN_SHA" ]] \
    || log_fail "TEST-408: the pinned pre-change commit's branch-guard.mjs is not the pinned blob $BRANCH_GUARD_PIN_SHA — one of the two pins moved"

  local repo; repo="$(make_repo t408)"
  # No --pin was ever run in this fixture — Spec-AC-04's absence branch.

  local new_out new_rc old_out old_rc

  new_out="$(run_out "$repo" node "$CCS_SCRIPT" --from-state 2>&1)"; new_rc=$?
  old_out="$(run_out "$repo" node "$oldccs" --from-state 2>&1)"; old_rc=$?
  [[ "$new_rc" -eq "$old_rc" ]] || log_fail "check-committed-scope.mjs exit code changed with no pin (old $old_rc, new $new_rc)"
  [[ "$new_out" == "$old_out" ]] || log_fail "check-committed-scope.mjs stdout changed with no pin (old: [$old_out] new: [$new_out])"

  new_out="$(run_out "$repo" node "$CWI_SCRIPT" --ref bogus-slug --pr TBD --commit deadbeef 2>&1)"; new_rc=$?
  old_out="$(run_out "$repo" node "$oldcwi" --ref bogus-slug --pr TBD --commit deadbeef 2>&1)"; old_rc=$?
  [[ "$new_rc" -eq "$old_rc" ]] || log_fail "close-work-item.mjs exit code changed with no pin (old $old_rc, new $new_rc)"
  [[ "$new_out" == "$old_out" ]] || log_fail "close-work-item.mjs stdout changed with no pin (old: [$old_out] new: [$new_out])"

  # branch-guard.mjs itself, with NO new flag at all, on a real guard-mode run.
  ( cd "$repo" && git checkout -qb fix/whatever ) \
    || log_fail "fixture setup: could not create fix/whatever"
  new_out="$(run_out "$repo" node "$GUARD" --base main 2>&1)"; new_rc=$?
  old_out="$(run_out "$repo" node "$oldguard" --base main 2>&1)"; old_rc=$?
  [[ "$new_rc" -eq "$old_rc" ]] || log_fail "branch-guard.mjs exit code changed with no new flag (old $old_rc, new $new_rc)"
  [[ "$new_out" == "$old_out" ]] || log_fail "branch-guard.mjs stdout changed with no new flag (old: [$old_out] new: [$new_out])"

  # And the absence branch itself: --verify-pin with no pin file costs one
  # stat and exits 0.
  run_guard "$repo" --verify-pin
  [[ "$RC" -eq 0 ]] || log_fail "--verify-pin with no pin file must exit 0 (got $RC; stderr: $ERR)"
  # The no-pin path is a single `stat` and nothing else (Spec-AC-04): no git
  # call, no diagnostic. A mutation that runs the pin check before the
  # existence test (mutation-408) pays an extra git call here and prints
  # something — this is the assertion that mutation must redden.
  [[ -z "$ERR" ]] || log_fail "--verify-pin with no pin file must print nothing to stderr (got: $ERR)"
  [[ -z "$OUT" ]] || log_fail "--verify-pin with no pin file must print nothing to stdout (got: $OUT)"

  # CHANGE-0180 Spec-AC-04 (TEST-004): count the git subprocesses of the
  # absent-pin verification through a PATH shim — zero, not merely silent.
  local shim count
  shim="$(mktemp -d "$TMP_ROOT/gitshim.XXXXXX")"
  printf '#!/bin/sh\necho x >> "%s/calls"\nexec %s "$@"\n' "$shim" "$(command -v git)" > "$shim/git"
  chmod +x "$shim/git"
  : > "$shim/calls"
  ( cd "$repo" && PATH="$shim:$PATH" node "$GUARD" --verify-pin ) || log_fail "--verify-pin with no pin file must exit 0 under the git shim"
  count="$(wc -l < "$shim/calls" | tr -d ' ')"
  [[ "$count" == 0 ]] || log_fail "TEST-004: --verify-pin with no pin file ran $count git subprocess(es), want 0"

  log_pass "no pin file -> both ceremony scripts and branch-guard.mjs are byte-identical to their pre-change selves"
}

# --- TEST-450 — a missing --expect-branch VALUE must REFUSE (usage), never
#     silently disable the HEAD-pin re-check (review NB-1) ------------------
test_450() {
  log_info "TEST-450: --expect-branch with no value must be a usage error, not a fail-open no-op..."
  local repo; repo="$(make_repo t450)"
  ( cd "$repo" && git checkout -qb feat/ceremony ) \
    || log_fail "fixture setup: could not create feat/ceremony"
  ( cd "$repo" && git checkout -qb other/concurrent main ) \
    || log_fail "fixture setup: could not create other/concurrent"
  ( cd "$repo" && git checkout -q feat/ceremony ) \
    || log_fail "fixture setup: could not return to feat/ceremony"
  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "--pin must exit 0 (got $RC; stderr: $ERR)"
  # A second session moves HEAD, same as TEST-407 — so a fail-open bug here
  # (the missing value silently disabling the re-check) would let the push
  # guard pass straight through despite the moved HEAD.
  ( cd "$repo" && git checkout -q other/concurrent ) \
    || log_fail "fixture setup: could not simulate the concurrent checkout"

  local rc out
  # --expect-branch as the LAST token: argv[++i] reads past the end.
  out="$(run_out "$repo" node "$CWI_SCRIPT" --ref whatever-slug --pr TBD --commit deadbeef --expect-branch 2>&1)"; rc=$?
  [[ "$rc" -ne 0 ]] || log_fail "close-work-item.mjs: --expect-branch with no value must not silently pass (got exit 0; output: $out)"
  assert_payload_contains "$out" "requires a value" "close-work-item.mjs must name the missing-value usage error (got: $out)"

  log_pass "a missing --expect-branch value is a named usage refusal, never a silent fail-open"
}

# --- TEST-451 — outside a git work tree, --verify-pin/--expect-branch REFUSE
#     with a named message, never an uncaught exception (review NB-2) -------
test_451() {
  log_info "TEST-451: --verify-pin and --expect-branch outside a git work tree must refuse cleanly, never crash..."
  local nonrepo; nonrepo="$(make_nonrepo t451)"

  # Each script's own DOCUMENTED exit code for this refusal — not merely
  # "non-zero": a raw uncaught-exception crash exits 1, which is ALSO
  # non-zero, so a loose rc!=0 check would not distinguish a named refusal
  # from the very crash this test exists to catch. A Node stack trace always
  # carries a "    at " frame line; asserting its absence is the second,
  # independent signal.
  run_guard "$nonrepo" --verify-pin
  [[ "$RC" -eq 4 ]] || log_fail "branch-guard.mjs --verify-pin outside a work tree must exit 4 (got $RC; stderr: $ERR)"
  assert_payload_not_contains "$ERR" "    at " "branch-guard.mjs must not print a raw Node stack trace (got: $ERR)"
  assert_payload_contains "$ERR" "not inside a git work tree" "branch-guard.mjs must name the refusal"

  # F-1 (validation round 4): --pin itself, not only --verify-pin, must take
  # the SAME named refusal outside a work tree — main()'s work-tree probe
  # gates `opts.pin || opts.verifyPin` together, but until this assertion
  # only the --verify-pin arm was ever exercised here (mutation M-B: deleting
  # that probe left every existing test green while `--pin` outside a work
  # tree crashed with a raw Node stack trace, rc 1).
  run_guard "$nonrepo" --pin
  [[ "$RC" -eq 4 ]] || log_fail "branch-guard.mjs --pin outside a work tree must exit 4 (got $RC; stderr: $ERR)"
  assert_payload_not_contains "$ERR" "    at " "branch-guard.mjs --pin must not print a raw Node stack trace (got: $ERR)"
  assert_payload_contains "$ERR" "not inside a git work tree" "branch-guard.mjs --pin must name the refusal"

  local rc out
  out="$(run_out "$nonrepo" node "$CCS_SCRIPT" --expect-branch feat/ceremony /tmp/does-not-matter 2>&1)"; rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "check-committed-scope.mjs --expect-branch outside a work tree must exit 3 (got $rc; output: $out)"
  assert_payload_not_contains "$out" "    at " "check-committed-scope.mjs must not print a raw Node stack trace (got: $out)"
  assert_payload_contains "$out" "not inside a git work tree" "check-committed-scope.mjs must name the refusal"

  out="$(run_out "$nonrepo" node "$CWI_SCRIPT" --ref whatever-slug --pr TBD --commit deadbeef --expect-branch feat/ceremony 2>&1)"; rc=$?
  [[ "$rc" -eq 7 ]] || log_fail "close-work-item.mjs --expect-branch outside a work tree must exit 7 (got $rc; output: $out)"
  assert_payload_not_contains "$out" "    at " "close-work-item.mjs must not print a raw Node stack trace (got: $out)"
  assert_payload_contains "$out" "not inside a git work tree" "close-work-item.mjs must name the refusal"

  log_pass "branch-guard.mjs --verify-pin and both ceremony scripts' --expect-branch refuse with a named message and their own documented exit code outside a git work tree, never a raw crash"
}

# --- TEST-452 — --expect-branch GIVEN but no pin file yet is still a no-op
#     (Spec-AC-04's additive promise holds even when a caller actively opts
#     in, e.g. a freshly-wired SKILL_PR step run before step 0's own --pin,
#     or a downstream consumer whose SKILL_WORKTREE was not yet updated to
#     call session-lock/--pin) ------------------------------------------
test_452() {
  log_info "TEST-452: --expect-branch given but no pin file yet must still pass through, never refuse..."
  local repo; repo="$(make_repo t452)"
  ( cd "$repo" && git checkout -qb feat/never-pinned ) \
    || log_fail "fixture setup: could not create feat/never-pinned"
  # No --pin was ever run in this fixture.

  local with_out with_rc without_out without_rc

  with_out="$(run_out "$repo" node "$CCS_SCRIPT" --from-state --expect-branch feat/never-pinned 2>&1)"; with_rc=$?
  without_out="$(run_out "$repo" node "$CCS_SCRIPT" --from-state 2>&1)"; without_rc=$?
  [[ "$with_rc" -eq "$without_rc" ]] || log_fail "check-committed-scope.mjs: --expect-branch with no pin changed the exit code (with=$with_rc without=$without_rc)"
  [[ "$with_out" == "$without_out" ]] || log_fail "check-committed-scope.mjs: --expect-branch with no pin changed stdout (with: [$with_out] without: [$without_out])"

  with_out="$(run_out "$repo" node "$CWI_SCRIPT" --ref bogus-slug --pr TBD --commit deadbeef --expect-branch feat/never-pinned 2>&1)"; with_rc=$?
  without_out="$(run_out "$repo" node "$CWI_SCRIPT" --ref bogus-slug --pr TBD --commit deadbeef 2>&1)"; without_rc=$?
  [[ "$with_rc" -eq "$without_rc" ]] || log_fail "close-work-item.mjs: --expect-branch with no pin changed the exit code (with=$with_rc without=$without_rc)"
  [[ "$with_out" == "$without_out" ]] || log_fail "close-work-item.mjs: --expect-branch with no pin changed stdout (with: [$with_out] without: [$without_out])"

  log_pass "--expect-branch actively passed with no pin file yet is a byte-identical no-op in both ceremony scripts"
}

# --- TEST-453 — the CHANGE-0180 mechanism is ARMED: SKILL_PR.prompt.md and
#     SKILL_WORKTREE.prompt.md actually wire --pin/--expect-branch/session-lock
#     (review NB-10: was built, tested and vendored, but nothing called it) --
test_453() {
  log_info "TEST-453: SKILL_PR/SKILL_WORKTREE wire the CHANGE-0180 D4/D5 mechanism..."
  local pr_doc="$SKILL_PR_DOC" wt_doc="$PROJECT_ROOT/.aai/SKILL_WORKTREE.prompt.md"
  [[ -f "$pr_doc" ]] || log_fail "missing $pr_doc"
  [[ -f "$wt_doc" ]] || log_fail "missing $wt_doc"

  grep -qF 'branch-guard.mjs --pin' "$pr_doc" \
    || log_fail "SKILL_PR.prompt.md step 0 must run branch-guard.mjs --pin (got no match)"
  grep -qF -- '--expect-branch' "$pr_doc" \
    || log_fail "SKILL_PR.prompt.md must pass --expect-branch somewhere"
  # F-2 (validation round 4): the PER-STEP greps run BEFORE the generic count
  # below, so losing the flag at ONE specific step names THAT step rather
  # than falling through to the count assertion's step-agnostic message.
  # -A1 context: close-work-item.mjs's own invocation line-continues onto the
  # next line, so the flag is checked in a 2-line window rather than requiring
  # both on one grep line (portable across BSD/GNU grep, no -P/-z).
  #
  # F-2 REMAINDER (validation round 5): 4a's command sits on ONE line, with
  # `--expect-branch <branch>` at its end — the very next line is PROSE that
  # explains the flag ("`--expect-branch` re-checks step 0's pin…") and also
  # contains the literal substring "--expect-branch". An -A1 window here
  # would still pass with the flag deleted from the command line, because the
  # prose line satisfies the inner grep on its own — vacuous. Anchor on the
  # COMMAND LINE ITSELF (one grep, no window) so only the actual invocation
  # can satisfy it.
  grep -qF -- 'check-committed-scope.mjs --from-state --strict --rev HEAD --expect-branch' "$pr_doc" \
    || log_fail "SKILL_PR.prompt.md step 4a must pass --expect-branch to check-committed-scope.mjs (on the command line itself, not adjacent prose)"
  grep -A1 -- 'close-work-item.mjs --ref <slug>' "$pr_doc" | qgrep -q -- '--expect-branch' \
    || log_fail "SKILL_PR.prompt.md step 4c must pass --expect-branch to close-work-item.mjs"
  local expect_branch_sites
  expect_branch_sites="$(grep -c -- '--expect-branch <branch>' "$pr_doc")"
  [[ "$expect_branch_sites" -ge 2 ]] \
    || log_fail "SKILL_PR.prompt.md must pass --expect-branch <branch> at steps 4a/4c (found $expect_branch_sites site(s), want >= 2)"

  grep -qF 'session-lock.mjs acquire' "$wt_doc" \
    || log_fail "SKILL_WORKTREE.prompt.md must acquire the session lock (session-lock.mjs acquire)"
  grep -qF 'session-lock.mjs release' "$wt_doc" \
    || log_fail "SKILL_WORKTREE.prompt.md must release the session lock at cleanup (session-lock.mjs release)"

  # F-7 (validation round 4): Setup Worktree's acquire only covers a
  # freshly-created worktree — the 2026-09-06 incident CHANGE-0180 was filed
  # for was two sessions sharing an EXISTING checkout, which never runs Setup
  # Worktree at all. SKILL_PR step 0 must claim the lock too, and step 5 must
  # release it.
  grep -qF 'session-lock.mjs acquire' "$pr_doc" \
    || log_fail "SKILL_PR.prompt.md step 0 must acquire the session lock for a shared-existing checkout (session-lock.mjs acquire)"
  grep -qF 'session-lock.mjs release' "$pr_doc" \
    || log_fail "SKILL_PR.prompt.md step 5 must release the session lock (session-lock.mjs release)"

  log_pass "SKILL_PR.prompt.md and SKILL_WORKTREE.prompt.md both wire the CHANGE-0180 mechanism"
}

# --- TEST-454 — END TO END: pin -> the ceremony's OWN commit -> both
#     --expect-branch call sites pass; a GENUINE concurrent HEAD move at each
#     still refuses with its documented code (remediation round 4 BLOCKING-1:
#     the wired mechanism used to refuse the ceremony that armed it) --------
test_454() {
  log_info "TEST-454: pin -> commit -> check-committed-scope and close-work-item both pass; a genuinely concurrent HEAD move at each still refuses..."
  local repo; repo="$(make_repo t454)"
  mkdir -p "$repo/docs/ai" "$repo/docs/issues"
  : > "$repo/docs/ai/EVENTS.jsonl"
  cat > "$repo/docs/ai/docs-audit.yaml" <<'YAML'
legacy_until_date: 2020-01-01
stale_after_days: 90
scan_exclude: []
backlog_globs: []
close_gate: report-only
doc_number_guard: report-only
protected_paths_l3: []
YAML
  ( cd "$repo" && git add -A && git -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q -m "fixture scaffolding" ) \
    || log_fail "fixture setup: could not commit scaffolding"
  ( cd "$repo" && git checkout -qb feat/e2e-ceremony ) \
    || log_fail "fixture setup: could not create feat/e2e-ceremony"

  # step 0.
  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "step 0 --pin must exit 0 (got $RC; stderr: $ERR)"

  # A real, already-closed work-item doc for the committed-scope check at 4a.
  cat > "$repo/docs/issues/CHANGE-0001-t454.md" <<'EOF'
---
id: t454-slug
type: change
status: done
links:
  pr: []
  commits: []
---

# Change — Fixture t454-slug
EOF

  # step 4 — the ceremony's OWN commit. This is exactly what BLOCKING-1
  # named: the pin's sha is now stale by the ceremony's own write.
  ( cd "$repo" && git add -A && git -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q -m "feat: scope commit" ) \
    || log_fail "fixture setup: could not make the ceremony's own commit"

  local out rc
  # step 4a.
  out="$(run_out "$repo" node "$CCS_SCRIPT" docs/issues/CHANGE-0001-t454.md --strict --rev HEAD --expect-branch feat/e2e-ceremony 2>&1)"; rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "step 4a check-committed-scope.mjs must pass after the ceremony's own commit (got $rc; output: $out)"

  # step 4c — close-work-item.mjs's OWN shared guard function (branch-guard's
  # exported checkBranchPin, exactly what verifyExpectedBranch calls and maps
  # to exit 7), not the full close ceremony: that needs a live
  # STATE.yaml/active_work_items entry this narrow end-to-end probe does not
  # set up. Both ceremony scripts share ONE implementation, so this
  # exercises the identical code path close-work-item.mjs's CLI would.
  out="$(run_out "$repo" node --input-type=module -e "
    import { checkBranchPin } from '$GUARD';
    const r = checkBranchPin(process.cwd(), 'feat/e2e-ceremony');
    if (r.ok) process.exit(0);
    process.stderr.write('close-work-item: REFUSED (HEAD moved) — ' + r.message + '\n');
    process.exit(7);
  " 2>&1)"; rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "step 4c close-work-item.mjs's guard function must pass after the ceremony's own commit (got $rc; output: $out)"

  # Now a GENUINE concurrent session: reset this same branch back to an
  # OLDER commit — a non-descendant of the pin — the "someone reset/switched
  # me" case the advance-only sha arm must still catch.
  ( cd "$repo" && git reset --hard -q HEAD~2 ) \
    || log_fail "fixture setup: could not simulate the concurrent reset"

  out="$(run_out "$repo" node "$CCS_SCRIPT" docs/issues/CHANGE-0001-t454.md --strict --rev HEAD --expect-branch feat/e2e-ceremony 2>&1)"; rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "step 4a must refuse (exit 3) after a genuine concurrent reset (got $rc; output: $out)"

  out="$(run_out "$repo" node --input-type=module -e "
    import { checkBranchPin } from '$GUARD';
    const r = checkBranchPin(process.cwd(), 'feat/e2e-ceremony');
    if (r.ok) process.exit(0);
    process.stderr.write('close-work-item: REFUSED (HEAD moved) — ' + r.message + '\n');
    process.exit(7);
  " 2>&1)"; rc=$?
  [[ "$rc" -eq 7 ]] || log_fail "step 4c's guard function must refuse (exit 7) after a genuine concurrent reset (got $rc; output: $out)"

  log_pass "pin -> the ceremony's own commit -> --expect-branch call sites pass; a genuine concurrent reset afterward still refuses at each, with its documented code"
}

# --- TEST-455 — the NB-3 branch COMPARE itself is crossing-tested: a pin on
#     branch A, staying on A, but naming a DIFFERENT --expect-branch must
#     refuse (validation round 5 BLOCKING-1: `wantBranch = expectBranch ||
#     pin.branch` reverted to `= pin.branch` left the WHOLE suite green,
#     because every OTHER --expect-branch in this file names the SAME branch
#     it pinned — TEST-451's `feat/ceremony` on a non-repo fixture never
#     reaches the compare either, code 4 exits first) -----------------------
test_455() {
  log_info "TEST-455: --expect-branch naming a branch OTHER than the pin's own must refuse, not silently pass on pin.branch..."
  local repo; repo="$(make_repo t455)"

  # feat/a and feat/b are SIBLINGS off the same init commit — neither is an
  # ancestor of the other, so the advance-only sha arm (TEST-454) cannot
  # rescue a mismatch here; this arm is about the BRANCH compare itself.
  ( cd "$repo" && git checkout -qb feat/a \
      && echo a > a.txt && git add a.txt \
      && git -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q -m "on feat/a" ) \
    || log_fail "fixture setup: could not create/commit feat/a"
  ( cd "$repo" && git checkout -q main \
      && git checkout -qb feat/b \
      && echo b > b.txt && git add b.txt \
      && git -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q -m "on feat/b" \
      && git checkout -q feat/a ) \
    || log_fail "fixture setup: could not create/commit feat/b, or return to feat/a"

  # step 0 — the pin is taken ON feat/a.
  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "step 0 --pin on feat/a must exit 0 (got $RC; stderr: $ERR)"

  # --- arm 1 (dispatch): STAY on feat/a (the pinned branch); name a
  #     DIFFERENT, EXISTING branch as --expect-branch. Correct behaviour
  #     refuses, naming feat/a as the ACTUAL branch. Under M-2
  #     (`wantBranch = pin.branch`, ignoring the argument entirely),
  #     `pin.branch` IS "feat/a" — the branch HEAD is genuinely still on — so
  #     the check would wrongly report ok, at both call sites.
  local out rc
  out="$(run_out "$repo" node "$CCS_SCRIPT" --from-state --strict --rev HEAD --expect-branch feat/b 2>&1)"; rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "check-committed-scope.mjs: staying on the pinned branch feat/a but naming --expect-branch feat/b must refuse (exit 3; got $rc; output: $out)"
  assert_payload_contains "$out" 'actual branch "feat/a"' \
    "check-committed-scope.mjs must name the ACTUAL branch (feat/a) in its refusal, not silently accept pin.branch"

  out="$(run_out "$repo" node "$CWI_SCRIPT" --ref whatever-slug --pr TBD --commit deadbeef --expect-branch feat/b 2>&1)"; rc=$?
  [[ "$rc" -eq 7 ]] || log_fail "close-work-item.mjs: staying on the pinned branch feat/a but naming --expect-branch feat/b must refuse (exit 7; got $rc; output: $out)"
  assert_payload_contains "$out" 'actual branch "feat/a"' \
    "close-work-item.mjs must name the ACTUAL branch (feat/a) in its refusal, not silently accept pin.branch"

  # A NONEXISTENT --expect-branch name must refuse too, with the code-6
  # "renamed or removed" wording (the exit code stays each script's own
  # documented 3/7/3 — only the message distinguishes cause 6 from cause 7).
  out="$(run_out "$repo" node "$CCS_SCRIPT" --from-state --strict --rev HEAD --expect-branch zzz-does-not-exist 2>&1)"; rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "check-committed-scope.mjs: a nonexistent --expect-branch name must refuse (exit 3; got $rc; output: $out)"
  assert_payload_contains "$out" 'was renamed or removed' \
    "check-committed-scope.mjs must use the renamed/removed wording for a nonexistent --expect-branch name"

  # --- arm 2 (dispatch): SWITCH to feat/b (a real, existing, DIVERGED
  #     branch) and name --expect-branch feat/b — the branch NAME now
  #     matches HEAD, but the pin was taken on feat/a at a DIFFERENT,
  #     non-ancestor sha ("the pin says a"). Must still refuse: a matching
  #     branch NAME is not enough, the pin's own sha still governs, and the
  #     refusal must cite that pin sha — proving the compare is "does HEAD
  #     still match what was PINNED", not merely "did HEAD reach
  #     expectBranch".
  ( cd "$repo" && git checkout -q feat/b ) \
    || log_fail "fixture setup: could not switch to feat/b for arm 2"
  local pin_sha
  pin_sha="$(git -C "$repo" rev-parse feat/a)"

  out="$(run_out "$repo" node "$CCS_SCRIPT" --from-state --strict --rev HEAD --expect-branch feat/b 2>&1)"; rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "check-committed-scope.mjs: pinned on feat/a but now on feat/b (even naming --expect-branch feat/b) must refuse — the pin says feat/a's sha (exit 3; got $rc; output: $out)"
  assert_payload_contains "$out" "$pin_sha" \
    "check-committed-scope.mjs's refusal must cite the PIN's own sha ($pin_sha), not just a branch-name match"

  out="$(run_out "$repo" node "$CWI_SCRIPT" --ref whatever-slug --pr TBD --commit deadbeef --expect-branch feat/b 2>&1)"; rc=$?
  [[ "$rc" -eq 7 ]] || log_fail "close-work-item.mjs: pinned on feat/a but now on feat/b must refuse (exit 7; got $rc; output: $out)"

  log_pass "a --expect-branch naming a DIFFERENT branch than the pin's own refuses at both call sites, whether HEAD stayed on the pinned branch or moved to the named one — the NB-3 compare crossing is proven, not merely wired"
}

# --- TEST-459 (round 8, Codex P1) — SKILL_WORKTREE/SKILL_PR wire the
#     session-lock owner on $PPID, never the acquiring one-shot shell's own
#     $$ (fu-session-lock-oneshot-pid; test-aai-session-lock.sh TEST-458
#     proves the underlying $PPID-vs-$$ liveness difference for real; this
#     test proves the PROMPTS actually call it that way) --------------------
test_459() {
  log_info "TEST-459: SKILL_WORKTREE/SKILL_PR key the session lock on \$PPID, never the acquiring shell's own \$\$..."
  local pr_doc="$SKILL_PR_DOC" wt_doc="$PROJECT_ROOT/.aai/SKILL_WORKTREE.prompt.md"
  [[ -f "$pr_doc" ]] || log_fail "missing $pr_doc"
  [[ -f "$wt_doc" ]] || log_fail "missing $wt_doc"

  grep -qF -- 'session-lock.mjs acquire --pid "$PPID"' "$wt_doc" \
    || log_fail "SKILL_WORKTREE.prompt.md's acquire must pass --pid \"\$PPID\" (got no match)"
  grep -qF -- 'session-lock.mjs release --pid "$PPID"' "$wt_doc" \
    || log_fail "SKILL_WORKTREE.prompt.md's cleanup release must pass --pid \"\$PPID\" (got no match)"
  grep -qF -- 'session-lock.mjs acquire --pid "$PPID"' "$pr_doc" \
    || log_fail "SKILL_PR.prompt.md's step-0 acquire must pass --pid \"\$PPID\" (got no match)"
  grep -qF -- 'session-lock.mjs release --pid "$PPID"' "$pr_doc" \
    || log_fail "SKILL_PR.prompt.md's step-5 release must pass --pid \"\$PPID\" (got no match)"

  # Negative half: no LIVE command-line invocation of session-lock.mjs may
  # still key on the bare one-shot-shell $$ — a literal `--pid "$$"` command
  # line is the exact regression this round fixed (prose ABOUT the old flag,
  # e.g. "replaces the earlier `--pid \"\$\$\"`", is fine and expected; only
  # an actual `session-lock.mjs ... --pid "$$"` invocation line is checked).
  if grep -nF -- 'session-lock.mjs' "$wt_doc" "$pr_doc" | qgrep -qF -- '--pid "$$"'; then
    log_fail "a session-lock.mjs command line still keys the lock on the acquiring one-shot shell's own \$\$ (SKILL_WORKTREE.prompt.md / SKILL_PR.prompt.md)"
  fi

  log_pass "SKILL_WORKTREE.prompt.md and SKILL_PR.prompt.md key every session-lock.mjs acquire/release on \$PPID, never the acquiring shell's own \$\$"
}

# --- TEST-460 (round 8, Codex P1) — a present-but-unreadable/malformed HEAD
#     pin REFUSES (never silently reads as "no pin"); ENOENT (no pin file at
#     all) stays the documented Spec-AC-04 no-op ---------------------------
test_460() {
  log_info "TEST-460: a malformed/unreadable HEAD pin refuses (code 8) at branch-guard.mjs and at both --expect-branch ceremony call sites; ENOENT stays a no-op..."
  local repo; repo="$(make_repo t460)"
  ( cd "$repo" && git checkout -qb feat/malformed ) \
    || log_fail "fixture setup: could not create feat/malformed"

  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "--pin must exit 0 before corrupting it (got $RC; stderr: $ERR)"
  local pin_path="$repo/.git/aai/branch-pin.json"
  [[ -f "$pin_path" ]] || log_fail "pin file not found at the expected location: $pin_path"
  # Half-written: valid JSON opening, no closing brace — the exact shape an
  # interrupted (non-atomic, pre-fix) writeFileSync could leave behind.
  printf '{"branch":"feat/malformed","sha":"' > "$pin_path"

  run_guard "$repo" --verify-pin
  [[ "$RC" -eq 8 ]] || log_fail "bare --verify-pin against a malformed pin must exit 8 (got $RC; stderr: $ERR)"
  assert_payload_not_contains "$ERR" "    at " "branch-guard.mjs must not print a raw Node stack trace on a malformed pin (got: $ERR)"
  assert_payload_contains "$ERR" "not valid JSON" "the refusal must name the pin as malformed/corrupted, not merely 'HEAD moved' (got: $ERR)"
  # round 9 (F-5): a malformed pin never actually "moved" -- doVerifyPin's
  # own refusal prefix must say so, not the generic "HEAD moved" label every
  # other cause (renamed/concurrent) legitimately uses.
  assert_payload_contains "$ERR" "malformed pin" "branch-guard.mjs --verify-pin refusal must label a malformed pin as 'malformed pin', not just cite the JSON error (got: $ERR)"
  assert_payload_not_contains "$ERR" "HEAD moved" "branch-guard.mjs --verify-pin refusal for a malformed pin must NOT say 'HEAD moved' -- a pin file that was never successfully written did not move (got: $ERR)"

  local out rc
  out="$(run_out "$repo" node "$CCS_SCRIPT" --from-state --strict --rev HEAD --expect-branch feat/malformed 2>&1)"; rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "check-committed-scope.mjs must refuse (exit 3) against a malformed pin, never silently pass (got $rc; output: $out)"
  assert_payload_contains "$out" "not valid JSON" "check-committed-scope.mjs's refusal must cite the malformed/corrupted pin (got: $out)"

  out="$(run_out "$repo" node "$CWI_SCRIPT" --ref whatever-slug --pr TBD --commit deadbeef --expect-branch feat/malformed 2>&1)"; rc=$?
  [[ "$rc" -eq 7 ]] || log_fail "close-work-item.mjs must refuse (exit 7) against a malformed pin, never silently pass (got $rc; output: $out)"
  assert_payload_contains "$out" "not valid JSON" "close-work-item.mjs's refusal must cite the malformed/corrupted pin (got: $out)"

  # round 9 (NB-4): the missing-fields arm — valid JSON, but without the
  # required `branch`/`sha` keys (e.g. a pin written by an older/foreign
  # format). checkBranchPin's THIRD malformed-pin branch, previously only
  # driven by hand, not regression-protected.
  printf '{"note":"not a real pin"}' > "$pin_path"
  run_guard "$repo" --verify-pin
  [[ "$RC" -eq 8 ]] || log_fail "bare --verify-pin against a pin missing branch/sha must exit 8 (got $RC; stderr: $ERR)"
  assert_payload_not_contains "$ERR" "    at " "branch-guard.mjs must not print a raw Node stack trace on a fields-missing pin (got: $ERR)"
  assert_payload_contains "$ERR" "missing required fields" "the refusal must name the pin as missing required fields, not merely 'HEAD moved' (got: $ERR)"
  assert_payload_contains "$ERR" "malformed pin" "branch-guard.mjs --verify-pin refusal for a fields-missing pin must also use the 'malformed pin' label (got: $ERR)"
  assert_payload_not_contains "$ERR" "HEAD moved" "branch-guard.mjs --verify-pin refusal for a fields-missing pin must NOT say 'HEAD moved' (got: $ERR)"

  out="$(run_out "$repo" node "$CCS_SCRIPT" --from-state --strict --rev HEAD --expect-branch feat/malformed 2>&1)"; rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "check-committed-scope.mjs must refuse (exit 3) against a fields-missing pin, never silently pass (got $rc; output: $out)"
  assert_payload_contains "$out" "missing required fields" "check-committed-scope.mjs's refusal must cite the fields-missing pin (got: $out)"

  out="$(run_out "$repo" node "$CWI_SCRIPT" --ref whatever-slug --pr TBD --commit deadbeef --expect-branch feat/malformed 2>&1)"; rc=$?
  [[ "$rc" -eq 7 ]] || log_fail "close-work-item.mjs must refuse (exit 7) against a fields-missing pin, never silently pass (got $rc; output: $out)"
  assert_payload_contains "$out" "missing required fields" "close-work-item.mjs's refusal must cite the fields-missing pin (got: $out)"

  # ENOENT contrast: removing the pin entirely reverts to the documented
  # Spec-AC-04 no-op (exit 0) — proving code 8 is genuinely conditioned on
  # the file's PRESENCE-but-unreadable, not on --expect-branch/--verify-pin
  # refusing unconditionally now.
  rm -f "$pin_path"
  run_guard "$repo" --verify-pin
  [[ "$RC" -eq 0 ]] || log_fail "--verify-pin with NO pin file at all must stay a no-op (exit 0), got $RC; stderr: $ERR"

  log_pass "a malformed/unreadable pin (invalid JSON, and valid JSON missing branch/sha) refuses (code 8) at branch-guard.mjs and at both ceremony call sites; a genuinely absent pin (ENOENT) stays the Spec-AC-04 no-op"
}

# --- TEST-461 (round 8, Copilot) — an EXPLICIT empty --expect-branch value
#     ('') is a missing value (usage error), never a silent fail-open no-op,
#     at close-work-item.mjs ---------------------------------------------
test_461() {
  log_info "TEST-461: --expect-branch '' (explicit empty string) is a usage error, not a silent disable, at close-work-item.mjs..."
  local repo; repo="$(make_repo t461)"
  ( cd "$repo" && git checkout -qb feat/empty-expect ) \
    || log_fail "fixture setup: could not create feat/empty-expect"

  # round 9 (NB-3): a throwaway --ref that resolves to NO doc already exits
  # non-zero (rc=2, "no scanned doc resolves") for BOTH scripts with or
  # without --expect-branch, so a bare `rc -ne 0` check on that fixture is
  # vacuous — it would pass even if the val==='' usage check were deleted.
  # Resolve to a REAL, already-closed ("status: done") doc instead: with the
  # fix, `--expect-branch ''` is refused at ARG-PARSE time (exit 2) before
  # the doc is ever read; WITHOUT the fix, `verifyExpectedBranch('')` no-ops
  # (falsy) and the run reaches the real ref/status check and genuinely
  # SUCCEEDS (exit 0) — the fixture proves that difference, not just "some
  # nonzero code from an unrelated bad-ref path".
  mkdir -p "$repo/docs/ai" "$repo/docs/issues"
  : > "$repo/docs/ai/EVENTS.jsonl"
  cat > "$repo/docs/ai/docs-audit.yaml" <<'YAML'
legacy_until_date: 2020-01-01
stale_after_days: 90
scan_exclude: []
backlog_globs: []
close_gate: report-only
doc_number_guard: report-only
protected_paths_l3: []
YAML
  cat > "$repo/docs/issues/CHANGE-0001-t461.md" <<'EOF'
---
id: t461-slug
type: change
status: done
links:
  pr: []
  commits: []
---

# Change — Fixture t461-slug
EOF
  ( cd "$repo" && git add -A && git -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q -m "fixture scaffolding" ) \
    || log_fail "fixture setup: could not commit scaffolding"

  local out rc

  # Baseline proof for close-work-item.mjs, via --dry-run (resolves and
  # validates the doc exactly like a real close, writes nothing).
  out="$(run_out "$repo" node "$CWI_SCRIPT" --ref t461-slug --pr TBD --commit deadbeef --dry-run 2>&1)"; rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "fixture precondition broken: close-work-item.mjs --ref t461-slug --dry-run (no --expect-branch) must exit 0 (got $rc; output: $out)"

  out="$(run_out "$repo" node "$CWI_SCRIPT" --ref t461-slug --pr TBD --commit deadbeef --dry-run --expect-branch '' 2>&1)"; rc=$?
  [[ "$rc" -eq 2 ]] || log_fail "close-work-item.mjs: --expect-branch '' must refuse at usage-parse time (exit 2), never silently pass through to the real (otherwise-succeeding) ref check (got $rc; output: $out)"
  assert_payload_contains "$out" "requires a value" "close-work-item.mjs must name the missing-value usage error for an empty --expect-branch (got: $out)"

  log_pass "an explicit empty --expect-branch value is a named usage refusal in close-work-item.mjs, never a silent fail-open — proven against a ref that would otherwise genuinely succeed"
}

# --- pr-ceremony-friction-fixes (GitHub #566): --sync-ready refuses a base sync on an uncommitted tree ---
VALIDATION_DOC="$PROJECT_ROOT/.aai/VALIDATION.prompt.md"

# commit_all <repo> <message>: commits everything staged with a throwaway identity.
commit_all() {
  run_out "$1" git -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q -m "$2" >/dev/null 2>&1
}

test_3834() {
  log_info "TEST-3834: --sync-ready refuses (exit 9) while the index holds a staged change, and writes nothing..."
  local repo head_before idx_before
  repo="$(make_repo t3834)"
  printf 'a\n' > "$repo/a.txt"
  run_out "$repo" git add a.txt
  head_before="$(run_out "$repo" git rev-parse HEAD)"
  idx_before="$(run_out "$repo" git diff --cached --name-only)"
  run_guard "$repo" --sync-ready
  [[ "$RC" -eq 9 ]] || log_fail "TEST-3834: --sync-ready with a staged a.txt exited $RC, expected 9; stderr: $ERR"
  assert_payload_contains "$ERR" "a.txt" "TEST-3834: stderr must name the staged path (got: $ERR)"
  [[ "$(run_out "$repo" git rev-parse HEAD)" == "$head_before" ]] || log_fail "TEST-3834: HEAD moved"
  [[ "$(run_out "$repo" git diff --cached --name-only)" == "$idx_before" ]] || log_fail "TEST-3834: the index changed"
  log_pass "TEST-3834: a staged change refuses the sync with exit 9 naming the path; HEAD and index untouched"
}

test_3835() {
  log_info "TEST-3835: --pre-commit-head equal to HEAD refuses (exit 10); an advanced HEAD, no flag, and a bad sha behave as specified..."
  local repo pre
  repo="$(make_repo t3835)"
  pre="$(run_out "$repo" git rev-parse HEAD)"
  run_guard "$repo" --sync-ready --pre-commit-head "$pre"
  [[ "$RC" -eq 10 ]] || log_fail "TEST-3835: HEAD == --pre-commit-head exited $RC, expected 10; stderr: $ERR"
  run_guard "$repo" --sync-ready
  [[ "$RC" -eq 0 ]] || log_fail "TEST-3835: a clean index without the flag exited $RC, expected 0; stderr: $ERR"
  printf 'b\n' > "$repo/b.txt"
  run_out "$repo" git add b.txt
  commit_all "$repo" advance
  run_guard "$repo" --sync-ready --pre-commit-head "$pre"
  [[ "$RC" -eq 0 ]] || log_fail "TEST-3835: an advanced HEAD exited $RC, expected 0; stderr: $ERR"
  run_guard "$repo" --sync-ready --pre-commit-head deadbeef
  [[ "$RC" -eq 4 ]] || log_fail "TEST-3835: an unresolvable --pre-commit-head exited $RC, expected 4; stderr: $ERR"
  run_guard "$repo" --verify-pin --pre-commit-head "$pre"
  [[ "$RC" -eq 4 ]] || log_fail "TEST-3835: --pre-commit-head without --sync-ready (here with --verify-pin) exited $RC, expected 4; stderr: $ERR"
  printf 'c\n' > "$repo/c.txt"
  run_out "$repo" git add c.txt
  local mode
  for mode in --pin --verify-pin --suggest; do
    run_guard "$repo" --sync-ready "$mode"
    [[ "$RC" -eq 4 ]] || log_fail "TEST-3835: --sync-ready $mode with a staged c.txt exited $RC, expected 4 (the readiness check must never be bypassed); stderr: $ERR"
  done
  run_out "$repo" git reset -q c.txt
  log_pass "TEST-3835: unadvanced HEAD exit 10, advanced HEAD exit 0, no flag exit 0, unresolvable sha exit 4, --pre-commit-head outside --sync-ready exit 4, --sync-ready with --pin/--verify-pin/--suggest exit 4"
}

test_3836() {
  log_info "TEST-3836: SKILL_PR step 4 notes the pre-commit head, step 5b runs --sync-ready before its first git merge; VALIDATION names the evidence-name rule..."
  local step4 step5b i_guard i_merge
  step4="$(awk '/^4\. COMMIT/{f=1} /^4a\. /{f=0} f' "$SKILL_PR_DOC")"
  assert_payload_contains "$step4" 'git rev-parse HEAD' "TEST-3836: SKILL_PR step 4 does not note git rev-parse HEAD"
  assert_payload_contains "$step4" '<pre-commit-head>' "TEST-3836: SKILL_PR step 4 does not name <pre-commit-head>"
  step5b="$(awk '/^5b\. /{f=1} /^5d\. /{f=0} f' "$SKILL_PR_DOC")"
  i_guard="$(awk '/branch-guard\.mjs --sync-ready --pre-commit-head <pre-commit-head>/{print NR; exit}' <<<"$step5b")"
  i_merge="$(awk '/git merge/{print NR; exit}' <<<"$step5b")"
  [[ -n "$i_guard" ]] || log_fail "TEST-3836: SKILL_PR step 5b does not run branch-guard.mjs --sync-ready --pre-commit-head <pre-commit-head>"
  [[ -n "$i_merge" && "$i_guard" -le "$i_merge" ]] || log_fail "TEST-3836: --sync-ready (line $i_guard) does not come before the first git merge mention (line $i_merge) in step 5b"
  assert_payload_contains "$step5b" 'non-zero: STOP' "TEST-3836: SKILL_PR step 5b does not stop on a non-zero --sync-ready"
  grep -qF 'Evidence file names never carry `secret`, `credential` or `.env`' "$VALIDATION_DOC" \
    || log_fail "TEST-3836: VALIDATION.prompt.md lacks the evidence-name sentence"
  log_pass "TEST-3836: SKILL_PR steps 4 and 5b wire --sync-ready before any merge; VALIDATION carries the evidence-name rule"
}

# --- CHANGE-0180 residual (spec-shared-worktree-moves-another-agents-head):
#     every git write of the PR ceremony runs behind the pin check ----------
#
# pr_writes_helper — writes the node helper both arms below use and prints its
# path. `audit <doc>` prints OK, or one UNGUARDED/MISSING/DEFINITION line per
# defect: a git write (or a helper that stages or pushes) may not START a code
# span or a command line; it must follow `<pin-guard> && ` at the head of its
# span. Bare verbs in prose (`git merge`) and the forbidden forms the prompt
# names (`git add -A`, `git add .`, `git commit -a`, `git add -f`) are not commands.
# `cmd <doc> <kind> <branch> <path> <msgfile>` prints the prompt's own guarded
# command for <kind> (stage|commit|push), placeholders substituted, with
# <pin-guard> expanded to "$GUARD" — the command form the arms then execute.
PIN_GUARD_DEF='`<pin-guard>` means `node .aai/scripts/branch-guard.mjs --verify-pin --expect-branch <branch>`'
pr_writes_helper() {
  local h="$TMP_ROOT/pr-writes.mjs"
  [[ -f "$h" ]] && { echo "$h"; return 0; }
  cat > "$h" <<'JS'
import fs from 'node:fs';
const [mode, doc, ...rest] = process.argv.slice(2);
const text = fs.readFileSync(doc, 'utf8');
const lines = text.split('\n');
const DEF = process.env.PIN_GUARD_DEF;
const GUARD = '<pin-guard> && ';
// The step timer may run in front, as a command of its own.
const untimed = (body) => body.replace(/^node \.aai\/scripts\/pr-step\.mjs start (staging|push); /, '');
const WRITE = /git (add|commit|push|reset|merge|rm|mv|stash|rebase|cherry-pick|checkout|switch|tag)\b|node \.aai\/scripts\/(reconcile-telemetry|allocate-doc-number)\.mjs/g;
const FORBIDDEN = new Set(['git add -A', 'git add .', 'git commit -a', 'git add -f']);
function spanAt(line, i) {
  const open = line.lastIndexOf('`', i - 1);
  const ticks = (line.slice(0, i).match(/`/g) || []).length;
  if (ticks % 2 === 1) {
    const close = line.indexOf('`', i);
    return { inSpan: true, head: line.slice(open + 1, i), body: line.slice(open + 1, close < 0 ? line.length : close) };
  }
  return { inSpan: false, head: line.slice(0, i).trimStart(), body: line.trimStart() };
}
if (mode === 'audit') {
  const out = [];
  if (text.split(DEF).length !== 2) out.push('DEFINITION the <pin-guard> definition must appear exactly once');
  const seen = new Set();
  lines.forEach((line, n) => {
    for (const m of line.matchAll(WRITE)) {
      const i = m.index;
      const s = spanAt(line, i);
      const cmd = s.body.slice(s.head.length);
      if (!s.inSpan && s.head !== '' && !s.head.startsWith(GUARD)) continue;   // prose
      if (s.inSpan && (cmd === m[0] || FORBIDDEN.has(cmd))) continue;          // bare verb / forbidden form
      if (!s.inSpan && !/^\s/.test(line) && s.head === '') continue;          // unindented prose line
      if (s.head === '' || !untimed(s.body).startsWith(GUARD)) { out.push(`UNGUARDED ${n + 1}: ${s.body}`); continue; }
      seen.add(cmd.startsWith('git ') ? cmd.split(' ').slice(0, 2).join(' ') : m[0]);
      if (/^git commit --amend/.test(cmd) || /&& git commit --amend/.test(s.body)) seen.add('git commit --amend');
      if (cmd.startsWith('git push -u origin <branch>')) seen.add('push-branch');
    }
  });
  for (const k of ['git add', 'git commit', 'git commit --amend', 'git reset', 'git merge', 'push-branch',
    'node .aai/scripts/reconcile-telemetry.mjs', 'node .aai/scripts/allocate-doc-number.mjs']) {
    if (!seen.has(k)) out.push(`MISSING no guarded ${k}`);
  }
  console.log(out.length ? out.join('\n') : 'OK');
} else if (mode === 'cmd') {
  const [kind, branch, p, msg, guard] = rest;
  const want = { stage: GUARD + 'git add <path>', commit: GUARD + 'git commit -F <message-file>', push: GUARD + 'git push -u origin <branch>', amend: GUARD + 'git add <path> && git commit --amend' }[kind];
  const alt = { stage: 'git add <path>', commit: 'git commit -F <message-file>', push: 'git push -u origin <branch>', amend: 'git add <path> && git commit --amend' }[kind];
  let found = null;
  for (const line of lines) {
    for (const span of line.match(/`[^`]+`/g) || []) {
      const whole = span.slice(1, -1);
      const b = untimed(whole);
      if (b.startsWith(want) || (found === null && b.startsWith(alt))) { found = whole; if (b.startsWith(want)) break; }
    }
    if (found && untimed(found).startsWith(want)) break;
  }
  if (!found) { console.error(`no ${kind} command in ${doc}`); process.exit(3); }
  console.log(found.replaceAll('<pin-guard>', 'node .aai/scripts/branch-guard.mjs --verify-pin --expect-branch <branch>')
    .replaceAll('node .aai/scripts/branch-guard.mjs', `node ${JSON.stringify(guard)}`)
    .replaceAll('node .aai/scripts/pr-step.mjs', `node ${JSON.stringify(guard.replace(/branch-guard\.mjs$/, 'pr-step.mjs'))}`)
    .replaceAll('<branch>', branch).replaceAll('<path>', p).replaceAll('<message-file>', msg));
}
JS
  echo "$h"
}

# pr_fixture <slug> — a repo on feat/ceremony with a local bare scratch remote
# carrying main and feat/ceremony, plus a live other/session branch. Prints the
# repo path; the remote is <repo>.remote.git.
pr_fixture() {
  local repo; repo="$(make_repo "$1")"
  git init -q --bare -b main "$repo.remote.git" || return 1
  git -C "$repo.remote.git" symbolic-ref HEAD refs/heads/main || return 1
  git -C "$repo" config user.email t@t && git -C "$repo" config user.name t \
    && git -C "$repo" config commit.gpgsign false && git -C "$repo" config core.hooksPath "$repo.nohooks" || return 1
  git -C "$repo" remote add origin "$repo.remote.git" && git -C "$repo" push -q origin main 2>/dev/null || return 1
  git -C "$repo" checkout -qb other/session && git -C "$repo" checkout -qb feat/ceremony main || return 1
  printf 'base\n' > "$repo/tracked.txt"
  git -C "$repo" add tracked.txt && git -C "$repo" commit -qm base && git -C "$repo" push -q origin feat/ceremony 2>/dev/null || return 1
  printf 'msg\n' > "$repo.msg"
  echo "$repo"
}

# pr_storage <repo> — index bytes, local heads and scratch-remote refs.
pr_storage() {
  printf 'index=%s\n' "$(cksum < "$1/.git/index")"
  git -C "$1" for-each-ref --format='%(refname) %(objectname)' refs/heads
  git -C "$1.remote.git" for-each-ref --format='remote %(refname) %(objectname)' refs/heads
}

# pr_switch_then <doc> <kind> <repo> — pin on feat/ceremony, a concurrent
# checkout to other/session, then the prompt's guarded <kind> command. Sets
# SW_RC, SW_ERR, SW_BEFORE (storage right after the switch) and SW_AFTER.
SW_RC=0; SW_ERR=""; SW_BEFORE=""; SW_AFTER=""
pr_switch_then() {
  local doc="$1" kind="$2" repo="$3" h cmd
  h="$(pr_writes_helper)"
  cmd="$(PIN_GUARD_DEF="$PIN_GUARD_DEF" node "$h" cmd "$doc" "$kind" feat/ceremony work.txt "$repo.msg" "$GUARD")" \
    || log_fail "TEST-002: the PR prompt has no $kind command form"
  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "TEST-002 fixture: --pin exited $RC: $ERR"
  printf 'work\n' > "$repo/work.txt"
  # The commit case carries a STAGED change across the checkout, so an
  # unguarded commit would land on the wrong branch.
  [[ "$kind" == commit ]] && { git -C "$repo" add work.txt || log_fail "TEST-002 fixture: could not stage work.txt"; }
  [[ "$kind" == push ]] && { git -C "$repo" add work.txt && git -C "$repo" commit -qm local || log_fail "TEST-002 fixture: local commit"; }
  git -C "$repo" checkout -q other/session || log_fail "TEST-002 fixture: the concurrent checkout failed"
  SW_BEFORE="$(pr_storage "$repo")"
  local errf; errf="$(mktemp "$TMP_ROOT/err.XXXXXX")"
  run_out "$repo" bash -c "$cmd" >/dev/null 2>"$errf"; SW_RC=$?
  SW_ERR="$(cat "$errf")"
  SW_AFTER="$(pr_storage "$repo")"
}

# --- TEST-462 (TEST-002, Spec-AC-02) — a branch switch between ceremony steps:
#     the prompt's own guarded stage, commit and push refuse before writing --
test_462() {
  log_info "TEST-462: SKILL_PR guards every write; after a concurrent checkout its guarded stage, commit and push refuse with storage unchanged..."
  local h audit kind repo
  h="$(pr_writes_helper)"
  audit="$(PIN_GUARD_DEF="$PIN_GUARD_DEF" node "$h" audit "$SKILL_PR_DOC")"
  [[ "$audit" == OK ]] || log_fail "TEST-002: SKILL_PR write order: $audit"
  for kind in stage commit push; do
    repo="$(pr_fixture "t462$kind")" || log_fail "TEST-002 fixture setup failed ($kind)"
    pr_switch_then "$SKILL_PR_DOC" "$kind" "$repo"
    [[ "$SW_RC" -ne 0 ]] || log_fail "TEST-002: the guarded $kind ran after a concurrent checkout (exit 0)"
    assert_payload_contains "$SW_ERR" "feat/ceremony" "TEST-002: the $kind refusal must name the expected branch"
    assert_payload_contains "$SW_ERR" "other/session" "TEST-002: the $kind refusal must name the actual branch"
    [[ "$SW_AFTER" == "$SW_BEFORE" ]] || log_fail "TEST-002: the refused $kind changed storage (before: [$SW_BEFORE] after: [$SW_AFTER])"
  done

  # Mutation witnesses, on fixture copies of the prompt. A guard placed AFTER
  # the push reddens the ordering audit; a commit with its guard removed lands
  # on the wrong branch and reddens the storage assertion.
  local mut="$TMP_ROOT/SKILL_PR.mutated.md"
  sed 's/<pin-guard> \&\& git push -u origin <branch>;/git push -u origin <branch> \&\& <pin-guard>;/' "$SKILL_PR_DOC" > "$mut"
  audit="$(PIN_GUARD_DEF="$PIN_GUARD_DEF" node "$h" audit "$mut")"
  [[ "$audit" == *UNGUARDED* ]] || log_fail "TEST-002 mutation: a guard after the push must redden the order audit (got: $audit)"
  sed 's/<pin-guard> \&\& git commit -F <message-file>/git commit -F <message-file>/g' "$SKILL_PR_DOC" > "$mut"
  repo="$(pr_fixture t462mut)" || log_fail "TEST-002 fixture setup failed (mutation)"
  pr_switch_then "$mut" commit "$repo"
  [[ "$SW_RC" -eq 0 && "$SW_AFTER" != "$SW_BEFORE" ]] \
    || log_fail "TEST-002 mutation: an unguarded commit must land on other/session and change storage (rc $SW_RC)"
  log_pass "TEST-462: every SKILL_PR write is guarded; a concurrent checkout refuses stage, commit and push with index, heads and remote refs unchanged; both mutations redden"
}

# --- TEST-463 (TEST-005, Spec-AC-04) — the solo ceremony: guarded stage, a
#     genuine same-branch commit, then the guarded push all pass -------------
test_463() {
  log_info "TEST-463: a solo pinned stage, commit and push pass every guard and the scratch remote equals the new local commit..."
  local repo h kind cmd before_head after_head
  h="$(pr_writes_helper)"
  repo="$(pr_fixture t463)" || log_fail "TEST-005 fixture setup failed"
  run_guard "$repo" --pin
  [[ "$RC" -eq 0 ]] || log_fail "TEST-005: --pin exited $RC: $ERR"
  before_head="$(git -C "$repo" rev-parse HEAD)"
  printf 'work\n' > "$repo/work.txt"
  for kind in stage commit push; do
    cmd="$(PIN_GUARD_DEF="$PIN_GUARD_DEF" node "$h" cmd "$SKILL_PR_DOC" "$kind" feat/ceremony work.txt "$repo.msg" "$GUARD")" \
      || log_fail "TEST-005: the PR prompt has no $kind command form"
    run_out "$repo" bash -c "$cmd" >/dev/null 2>"$TMP_ROOT/t463.err" \
      || log_fail "TEST-005: the solo guarded $kind refused: $(cat "$TMP_ROOT/t463.err")"
  done
  after_head="$(git -C "$repo" rev-parse HEAD)"
  [[ "$after_head" != "$before_head" ]] || log_fail "TEST-005: the solo commit did not advance feat/ceremony"
  [[ "$(git -C "$repo.remote.git" rev-parse refs/heads/feat/ceremony)" == "$after_head" ]] \
    || log_fail "TEST-005: the scratch remote feat/ceremony is not the new local commit"

  # A ride resumed after its content commit re-pins there (step 0); the
  # step-4a remedy then amends that commit. The prompt's amend re-pins, so the
  # push guard passes (without the re-pin it would exit 7).
  local rr; rr="$(pr_fixture t463r)" || log_fail "TEST-005 fixture setup failed (resume)"
  printf 'work\n' > "$rr/work.txt"
  git -C "$rr" add work.txt && git -C "$rr" commit -qm content || log_fail "TEST-005 fixture: content commit"
  run_guard "$rr" --pin
  printf 'fix\n' > "$rr/work.txt"
  for kind in amend push; do
    cmd="$(PIN_GUARD_DEF="$PIN_GUARD_DEF" node "$h" cmd "$SKILL_PR_DOC" "$kind" feat/ceremony work.txt "$rr.msg" "$GUARD")" \
      || log_fail "TEST-005: the PR prompt has no $kind command form"
    run_out "$rr" bash -c "$cmd" >/dev/null 2>"$TMP_ROOT/t463.err" \
      || log_fail "TEST-005: the resumed guarded $kind refused: $(cat "$TMP_ROOT/t463.err")"
  done
  [[ "$(git -C "$rr.remote.git" rev-parse refs/heads/feat/ceremony)" == "$(git -C "$rr" rev-parse HEAD)" ]] \
    || log_fail "TEST-005: after the resumed amend the remote is not the amended commit"

  # The opt-in ceremony form refuses a missing pin and a pin of another branch.
  local nopin; nopin="$(make_repo t463b)"
  git -C "$nopin" checkout -qb feat/ceremony || log_fail "TEST-005 fixture: feat/ceremony"
  run_guard "$nopin" --verify-pin --expect-branch feat/ceremony
  [[ "$RC" -ne 0 ]] || log_fail "TEST-005: --verify-pin --expect-branch with no pin must refuse (got 0)"
  assert_payload_contains "$ERR" "no HEAD pin" "TEST-005: the missing-pin refusal must say so"
  run_guard "$nopin" --pin
  run_guard "$nopin" --verify-pin --expect-branch feat/other
  [[ "$RC" -ne 0 ]] || log_fail "TEST-005: an --expect-branch that is not the pinned branch must refuse (got 0)"
  assert_payload_contains "$ERR" "feat/other" "TEST-005: the mismatch refusal must name the expected branch"
  # A concurrent session re-pinned this checkout on another branch at the
  # same sha and the ceremony's branch is checked out again: HEAD and sha both
  # match, so only the pin's own branch can expose it.
  git -C "$nopin" branch other/repin || log_fail "TEST-005 fixture: other/repin"
  git -C "$nopin" checkout -q other/repin && run_guard "$nopin" --pin && git -C "$nopin" checkout -q feat/ceremony \
    || log_fail "TEST-005 fixture: the re-pin on other/repin failed"
  run_guard "$nopin" --verify-pin --expect-branch feat/ceremony
  [[ "$RC" -eq 7 ]] || log_fail "TEST-005: a pin re-taken on another branch must refuse with exit 7 (got $RC; stderr: $ERR)"
  assert_payload_contains "$ERR" "other/repin" "TEST-005: the re-pin refusal must name the pinned branch"
  run_guard "$nopin" --verify-pin --expect-branch ''
  [[ "$RC" -eq 4 ]] || log_fail "TEST-005: an empty --expect-branch must be a usage error (got $RC)"
  log_pass "TEST-463: solo stage, commit and push pass with no refusal and the remote equals HEAD; missing, mismatched and empty pins refuse"
}

ALL_TESTS="001 002 003 004 005 006 007 008 009 010 011 012 013 014 405 406 407 408 450 451 452 453 454 455 459 460 461 462 463 3834 3835 3836"

main() {
  echo "Testing $TEST_NAME (deterministic branch-per-work-item hygiene guard)"
  check_deps
  local selected="$*"
  [[ -n "$selected" ]] || selected="$ALL_TESTS"
  local t
  for t in $selected; do
    t="${t#TEST-}"; t="${t#test_}"   # test_NNN is the mutation-run selector form
    declare -F "test_${t}" >/dev/null || { echo "Unknown test: $t" >&2; exit 2; }
    "test_${t}"
  done
  echo ""
  log_pass "All selected $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi

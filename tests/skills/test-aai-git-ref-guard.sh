#!/usr/bin/env bash
#
# Test: git reference-transaction ref-guard
# (docs/specs/SPEC-0156-spec-agent-shell-can-write-the-shipping-repo.md)
#
# Verifies the AAI:REF-GUARD reference-transaction hook written by
# .aai/scripts/install-pre-commit-hook.{sh,ps1}: a marker-less refs/heads/main
# ref update is refused (Spec-AC-01), AAI_GIT_WRITE=1 allows it exactly as an
# unguarded repository would (Spec-AC-02), reads and non-main ref writes are
# unaffected (Spec-AC-03, including the allocate-doc-number.mjs seam), a
# disposable clone of a guarded checkout carries no guard (Spec-AC-04), the
# installer contract (Spec-AC-05), the aai-doctor category (Spec-AC-06), the
# live dogfood arm on this repository (Spec-AC-07), this suite's own
# byte-unchanged .git/hooks pin (Spec-AC-08), and the canon-surface pin
# (Spec-AC-09).
#
# HAZ-SCRATCH: every installer invocation below targets a path under this
# suite's own mktemp -d ($TMP_ROOT), EXCEPT the deliberate, spec-sanctioned
# TEST-313 live probe against $PROJECT_ROOT, which never installs or removes
# anything — it only attempts a no-op (old-value == new-value) ref-transaction
# against refs/heads/main so a refusal (or an absent-guard skip) is provably
# side-effect-free either way. TEST-311 independently pins that
# $PROJECT_ROOT/.git/hooks is byte-unchanged across the whole suite run.
#
# Covers TEST-301..313 from
# docs/specs/SPEC-0156-spec-agent-shell-can-write-the-shipping-repo.md.
#
# Covers TEST-606..617 (Spec-AC-01..06) from
# docs/specs/SPEC-0184-spec-update-installs-ref-guard-undisclosed.md: the
# installer's --hooks <csv> per-hook selection (index/ref-guard/all, TEST-606,
# TEST-607, TEST-608 .ps1 static twin), selection-scoped foreign-hook checks
# and attestation (TEST-609, TEST-610), the --print <hook> manual-merge
# path (TEST-611, TEST-612), the fresh-install disclosure and --help surface
# (TEST-613, TEST-614), the --decline-ref-guard / --arm-ref-guard config
# writer (TEST-615, TEST-616), and lib/guard-config.mjs's fail-CLOSED
# readRefGuardPolicy (TEST-617; TEST-618's shell/JS conformance arm lives in
# test-aai-hygiene-pack.sh), .aai/SKILL_UPDATE.prompt.md step 4 naming both
# hooks (TEST-621, Spec-AC-08), and the PowerShell twin of the decline/arm
# surface (TEST-631..633, Spec-AC-05/06 moved into scope by Amendment 1).
#
# Covers TEST-634..639 (Spec-AC-01/05/09), added remediating validation
# round 1's findings against the same spec: the write action agreeing with
# its own gate on a CRLF docs-audit.yaml (TEST-634, B1), the decline writing
# its declaration BEFORE removing the guard so a write failure never leaves
# the repo disarmed-and-silent (TEST-635, B1b), a plain no-flag re-install
# (the exact shape /aai-update's SKILL_UPDATE step 4 runs) honouring a
# declared decline with --force/--arm-ref-guard as the explicit overrides
# (TEST-636 .sh, TEST-637 .ps1 static twin, N1), --hooks '' rejected by both
# twins (TEST-638, N2), and MODEL_ROUTING.yaml's UPGRADING note citing the
# amendment that actually re-dispositions Spec-AC-09 (TEST-639, N3).
#
# Covers TEST-640..641 (Spec-AC-05), added remediating validation round 2's
# blocking finding against the same spec: write_ref_guard_policy's replace
# GATE now recognises ANY existing column-0 ref_guard: line (the same
# any-token grammar lib/guard-config.mjs's readRefGuardPolicy uses to decide
# a line IS the key), not just an armed|declined one, so a pre-existing
# out-of-vocabulary value is corrected in place instead of appended behind
# (TEST-640 .sh, TEST-641 .ps1 twin, B2). TEST-637's second assertion was
# also re-cut this round (NB2): it now anchors on the skip's own call site
# instead of a bare literal that also occurs, unrelated, at the file's
# selection-boolean initializer.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -uo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-git-ref-guard"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
. "$SCRIPT_DIR/lib/vendor-hook-installer.sh"
# shellcheck source=lib/git-env-scrub.sh
. "$SCRIPT_DIR/lib/git-env-scrub.sh"
# Companion suites are declared in suite-map.yaml, not run nested
# (nested-suite-reruns-duplicate-sweep-time).
# shellcheck source=lib/companion-assert.sh
. "$SCRIPT_DIR/lib/companion-assert.sh"
INSTALLER="$PROJECT_ROOT/.aai/scripts/install-pre-commit-hook.sh"
INSTALLER_PS1="$PROJECT_ROOT/.aai/scripts/install-pre-commit-hook.ps1"
INSTALLER_MJS="$PROJECT_ROOT/.aai/scripts/install-pre-commit-hook.mjs"
DOCTOR="$PROJECT_ROOT/.aai/scripts/aai-doctor.mjs"
UPDATE_PROMPT="$PROJECT_ROOT/.aai/SKILL_UPDATE.prompt.md"
MODEL_ROUTING="$PROJECT_ROOT/.aai/system/MODEL_ROUTING.yaml"

TMP_ROOT=""
FAILED=0
HOOKS_DIGEST_BEFORE=""

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then
    echo "INFO: keeping fixtures under $TMP_ROOT"
    return 0
  fi
  [[ -n "${TMP_ROOT:-}" && -d "$TMP_ROOT" ]] && rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; FAILED=1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }
# A NAMED, per-test skip (TEST-313 only): reported, never silent, never
# treated as a failure and never exits the whole suite.
log_named_skip() { echo "SKIP: $*"; }

check_deps() {
  command -v bash >/dev/null 2>&1 || log_skip "bash not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  [[ -f "$INSTALLER" ]] || log_skip "installer not found: $INSTALLER"
  [[ -f "$DOCTOR" ]] || log_skip "aai-doctor.mjs not found: $DOCTOR"
  TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aai-git-ref-guard.XXXXXX")"
}

sha_cmd() {
  if command -v shasum >/dev/null 2>&1; then
    echo "shasum -a 256"
  else
    echo "sha256sum"
  fi
}

# manifest_of <dir> — sorted "<hash>  <relpath>" lines for every file, or the
# literal string "ABSENT" when the directory does not exist (a hookless
# checkout is a valid state, never a fixture bug).
manifest_of() {
  local dir="$1"
  if [[ ! -d "$dir" ]]; then
    echo "ABSENT"
    return 0
  fi
  (cd "$dir" && find . -type f | LC_ALL=C sort | xargs $(sha_cmd) 2>/dev/null)
}

# --- fixture builders --------------------------------------------------------

# new_repo <name> — an isolated git repo on branch "main" with one seed
# commit, deterministic identity+date (so two independently-built fixtures
# hash-match commit-for-commit; needed by TEST-304's log comparison). Echoes
# the absolute path under $TMP_ROOT (HAZ-SCRATCH).
new_repo() {
  local name="$1"
  local d="$TMP_ROOT/$name"
  rm -rf "$d"
  mkdir -p "$d"
  git -C "$d" init -q -b main
  git -C "$d" config user.email "test@example.invalid"
  git -C "$d" config user.name "AAI Test"
  echo "seed" > "$d/seed.txt"
  git -C "$d" add seed.txt
  (cd "$d" && env \
      GIT_AUTHOR_NAME="AAI Test" GIT_AUTHOR_EMAIL="test@example.invalid" \
      GIT_COMMITTER_NAME="AAI Test" GIT_COMMITTER_EMAIL="test@example.invalid" \
      GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z" \
      git commit -q -m "seed")
  printf '%s' "$d"
}

# install_guard <dir> [installer args...] — runs the REAL installer against
# ONLY <dir> (HAZ-SCRATCH / Spec-AC-08: never $PROJECT_ROOT).
install_guard() {
  local d="$1"; shift
  aai_assert_hooks_under "$d" "$TMP_ROOT" || return 1
  (cd "$d" && aai_git_scrubbed bash "$INSTALLER" "$@")
}

# git_isolated <cmd...> — runs the command through aai_git_scrubbed (lib/git-env-scrub.sh): every GIT_ variable of the
# caller removed, the system git config off and the global one an empty file under $TMP_ROOT. Setting only
# GIT_CONFIG_NOSYSTEM and GIT_CONFIG_GLOBAL is not enough: a core.hooksPath that arrives through GIT_CONFIG_COUNT,
# GIT_CONFIG_KEY_n and GIT_CONFIG_VALUE_n or through GIT_CONFIG_PARAMETERS still redirects an installer run (D-GITENV).
git_isolated() {
  aai_git_scrubbed "$@"
}

# install_module <dir> [installer args...] — the Node module itself, run against ONLY <dir>.
install_module() {
  local d="$1"; shift
  [[ -n "$d" && "$d" == /* ]] || { echo "install_module: fixture path must be absolute" >&2; return 1; }
  aai_assert_hooks_under "$d" "$TMP_ROOT" || return 1
  (cd "$d" && aai_git_scrubbed node "$INSTALLER_MJS" "$@")
}

# install_ps1 <dir> [installer args...] — the .ps1 launcher under pwsh against ONLY <dir>; callers check pwsh first.
install_ps1() {
  local d="$1"; shift
  [[ -n "$d" && "$d" == /* ]] || { echo "install_ps1: fixture path must be absolute" >&2; return 1; }
  aai_assert_hooks_under "$d" "$TMP_ROOT" || return 1
  (cd "$d" && aai_git_scrubbed pwsh -NoProfile -File "$INSTALLER_PS1" "$@")
}

# commit_det <dir> <msg> [extra env "NAME=value" pairs...] — a deterministic,
# reproducible-hash commit (fixed identity+date; see new_repo). Extra args are
# passed through to `env` before `git commit`, e.g. AAI_GIT_WRITE=1.
commit_det() {
  local d="$1" msg="$2"; shift 2
  (cd "$d" && env "$@" \
      GIT_AUTHOR_NAME="AAI Test" GIT_AUTHOR_EMAIL="test@example.invalid" \
      GIT_COMMITTER_NAME="AAI Test" GIT_COMMITTER_EMAIL="test@example.invalid" \
      GIT_AUTHOR_DATE="2026-01-01T00:00:00Z" GIT_COMMITTER_DATE="2026-01-01T00:00:00Z" \
      git commit -q --allow-empty -m "$msg")
}

# require_guard_installed <label> <dir> — hard precondition: <dir> must carry
# an AAI:REF-GUARD-marked reference-transaction hook. Several ACs (reads stay
# unaffected; a clone never inherits ANY hook) hold TRUE whether or not this
# mechanism exists at all, so without this precondition those tests would be
# tautologically green pre-change instead of a genuine RED (RED-first list,
# ## Test Plan). FAILs (loudly, naming the missing file) and returns 1 when
# the precondition is not met; returns 0 otherwise.
require_guard_installed() {
  local label="$1" dir="$2"
  if [[ ! -f "$dir/.git/hooks/reference-transaction" ]] || ! grep -qF "AAI:REF-GUARD" "$dir/.git/hooks/reference-transaction"; then
    log_fail "$label: setup precondition failed — reference-transaction hook (AAI:REF-GUARD) not installed in $dir"
    return 1
  fi
  return 0
}

# assert_clean_op <label> <dir> <cmd...> — runs cmd in dir; FAILs (via
# log_fail) and returns 1 if it exits non-zero or leaks the refusal text.
# Returns 0 on success. Callers aggregate the return values themselves (bash
# 3.2 has no nameref, so this cannot mutate a caller-named flag directly).
assert_clean_op() {
  local label="$1" dir="$2"; shift 2
  local out rc
  out="$(cd "$dir" && "$@" 2>&1)"; rc=$?
  if [[ $rc -ne 0 ]]; then
    log_fail "TEST-305 $label: expected exit 0, got $rc: $out"
    return 1
  fi
  if grep -q "AAI:REF-GUARD" <<<"$out"; then
    log_fail "TEST-305 $label: unexpected refusal text leaked: $out"
    return 1
  fi
  return 0
}

# --- TEST-301 (Spec-AC-01) ---------------------------------------------------
# commit / branch-force-main / branch-delete-main / reset --hard each refused;
# refs/heads listing + HEAD commit count byte-identical before/after each
# attempt; stderr names AAI_GIT_WRITE. Per the 2026-08-28 amendment, "branch"
# and "branch -D" are exercised AGAINST refs/heads/main specifically (a
# same-branch force-move / a delete from another branch) — creating or
# deleting a NON-main branch is now the amended ALLOWED case, covered by
# TEST-305's reads-and-non-main-writes arm instead.
test_301_guarded_refusal() {
  local d; d="$(new_repo t301)"
  install_guard "$d" >/dev/null 2>&1
  # A marked second commit so 'reset --hard HEAD~1' has something to reset to
  # — the marker here is the deliberate, legitimate ride's-own-commit case.
  commit_det "$d" "second" AAI_GIT_WRITE=1 >/dev/null 2>&1

  local ok=1 rc out before_c before_r after_c after_r

  # -- commit --
  before_c="$(git -C "$d" rev-list --count HEAD)"
  before_r="$(git -C "$d" for-each-ref refs/heads)"
  out="$(cd "$d" && git commit -q --allow-empty -m x 2>&1)"; rc=$?
  after_c="$(git -C "$d" rev-list --count HEAD)"
  after_r="$(git -C "$d" for-each-ref refs/heads)"
  if [[ $rc -eq 0 ]]; then log_fail "TEST-301 commit: expected non-zero, got 0"; ok=0; fi
  if [[ "$before_c" != "$after_c" || "$before_r" != "$after_r" ]]; then
    log_fail "TEST-301 commit: ref state changed on refusal"; ok=0
  fi
  if ! grep -q "AAI_GIT_WRITE" <<<"$out"; then
    log_fail "TEST-301 commit: stderr does not name AAI_GIT_WRITE: $out"; ok=0
  fi

  # move off main so the next two operations exercise OUR hook rather than
  # git's own "cannot force-update the branch used by this worktree" guard.
  (cd "$d" && git checkout -q -b t301-other) >/dev/null 2>&1

  # -- branch -f main <sha> (force-move main while it is NOT checked out) --
  # PR #302 Copilot: using `rev-parse HEAD` here (== main's own current tip,
  # since t301-other was just branched off it) makes old==new — a no-op ref
  # update whose refusal proof would depend on whether THIS git version even
  # runs a reference-transaction for a no-op. HEAD~1 (the "seed" commit,
  # distinct from main's "second"-commit tip) forces a REAL ref movement so
  # the hook must actually fire and refuse it.
  before_r="$(git -C "$d" for-each-ref refs/heads)"
  local newsha; newsha="$(git -C "$d" rev-parse HEAD~1)"
  if [[ "$newsha" == "$(git -C "$d" rev-parse refs/heads/main)" ]]; then
    log_fail "TEST-301 branch -f main: fixture precondition broken — HEAD~1 equals main's current tip, so this would still be a no-op"
    ok=0
  fi
  out="$(cd "$d" && git branch -f main "$newsha" 2>&1)"; rc=$?
  after_r="$(git -C "$d" for-each-ref refs/heads)"
  if [[ $rc -eq 0 ]]; then log_fail "TEST-301 branch -f main: expected non-zero, got 0"; ok=0; fi
  if [[ "$before_r" != "$after_r" ]]; then
    log_fail "TEST-301 branch -f main: refs/heads changed on refusal"; ok=0
  fi

  # -- branch -D main (from another branch) --
  before_r="$(git -C "$d" for-each-ref refs/heads)"
  out="$(cd "$d" && git branch -D main 2>&1)"; rc=$?
  after_r="$(git -C "$d" for-each-ref refs/heads)"
  if [[ $rc -eq 0 ]]; then log_fail "TEST-301 branch -D main: expected non-zero, got 0"; ok=0; fi
  if [[ "$before_r" != "$after_r" ]]; then
    log_fail "TEST-301 branch -D main: refs/heads changed on refusal"; ok=0
  fi

  (cd "$d" && git checkout -q main) >/dev/null 2>&1

  # -- reset --hard --
  before_c="$(git -C "$d" rev-list --count HEAD)"
  before_r="$(git -C "$d" for-each-ref refs/heads)"
  out="$(cd "$d" && git reset --hard HEAD~1 2>&1)"; rc=$?
  after_c="$(git -C "$d" rev-list --count HEAD)"
  after_r="$(git -C "$d" for-each-ref refs/heads)"
  if [[ $rc -eq 0 ]]; then log_fail "TEST-301 reset --hard: expected non-zero, got 0"; ok=0; fi
  if [[ "$before_c" != "$after_c" || "$before_r" != "$after_r" ]]; then
    log_fail "TEST-301 reset --hard: ref state changed on refusal"; ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-301 commit / branch -f main / branch -D main / reset --hard each refused, refs byte-identical before/after, stderr names AAI_GIT_WRITE"
}

# --- TEST-302 (Spec-AC-01) — THE MUTATION PROOF ------------------------------
# HAZ-RESTORE: the mutation lands on the fixture's OWN byte copy of the
# installed hook, never on .aai/scripts/install-pre-commit-hook.sh and never
# on a hook under $PROJECT_ROOT/.git.
test_302_mutation_proof() {
  local base; base="$(new_repo t302base)"
  install_guard "$base" >/dev/null 2>&1
  local mutant="$TMP_ROOT/t302-mutant"
  rm -rf "$mutant"
  cp -R "$base" "$mutant"

  cat > "$mutant/.git/hooks/reference-transaction" <<'EOF'
#!/bin/sh
exit 0
EOF
  chmod +x "$mutant/.git/hooks/reference-transaction"

  local before_c out rc after_c
  before_c="$(git -C "$mutant" rev-list --count HEAD)"
  out="$(cd "$mutant" && git commit -q --allow-empty -m mutated 2>&1)"; rc=$?
  after_c="$(git -C "$mutant" rev-list --count HEAD)"

  if [[ $rc -eq 0 && "$after_c" -eq $((before_c + 1)) ]]; then
    log_pass "TEST-302 mutation proof: a broken guard (unconditional exit 0) lets the marker-less commit through — proves TEST-301/303's refusal assertions actually discriminate a working guard from a broken one"
  else
    log_fail "TEST-302 mutation proof: expected the mutated guard to let the commit through (rc=0, count+1); got rc=$rc before=$before_c after=$after_c ($out)"
  fi
}

# --- TEST-303 (Spec-AC-01) — THE UNMUTATED CONTROL ---------------------------
test_303_unmutated_control() {
  local d; d="$(new_repo t303)"
  install_guard "$d" >/dev/null 2>&1

  local before_c before_r out rc after_c after_r
  before_c="$(git -C "$d" rev-list --count HEAD)"
  before_r="$(git -C "$d" for-each-ref refs/heads)"
  out="$(cd "$d" && git commit -q --allow-empty -m x 2>&1)"; rc=$?
  after_c="$(git -C "$d" rev-list --count HEAD)"
  after_r="$(git -C "$d" for-each-ref refs/heads)"

  if [[ $rc -ne 0 && "$before_c" == "$after_c" && "$before_r" == "$after_r" ]]; then
    log_pass "TEST-303 unmutated control: same fixture shape as TEST-302, hook unmutated, refuses with zero ref movement (rc=$rc)"
  else
    log_fail "TEST-303 unmutated control: expected refusal + zero ref movement; got rc=$rc before=$before_c/$before_r after=$after_c/$after_r ($out)"
  fi
}

# --- TEST-304 (Spec-AC-02) ----------------------------------------------------
# AAI_GIT_WRITE=1 makes the guarded fixture behave EXACTLY like an unguarded
# control: same four operations exit 0, and git log --format=%T%P%s matches
# byte-for-byte after the commit+reset round trip (deterministic identity+date
# from new_repo/commit_det makes the comparison meaningful, not coincidental).
test_304_marker_allows() {
  local g u
  g="$(new_repo t304g)"; install_guard "$g" >/dev/null 2>&1
  require_guard_installed "TEST-304" "$g" || return
  u="$(new_repo t304u)"

  local ok=1 rc

  commit_det "$g" "op-commit" AAI_GIT_WRITE=1; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 commit (guarded+marker) expected 0, got $rc"; ok=0; }
  commit_det "$u" "op-commit"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 commit (unguarded control) expected 0, got $rc"; ok=0; }

  (cd "$g" && AAI_GIT_WRITE=1 git reset -q --hard HEAD~1); rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 reset --hard (guarded+marker) expected 0, got $rc"; ok=0; }
  (cd "$u" && git reset -q --hard HEAD~1); rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 reset --hard (unguarded control) expected 0, got $rc"; ok=0; }

  local glog ulog
  glog="$(git -C "$g" log --format='%T%P%s')"
  ulog="$(git -C "$u" log --format='%T%P%s')"
  if [[ "$glog" != "$ulog" ]]; then
    log_fail "TEST-304 git log --format=%T%P%s diverged from the unguarded control: guarded=[$glog] control=[$ulog]"
    ok=0
  fi

  (cd "$g" && git checkout -q -b t304-other); rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 checkout -b (guarded, non-main, no marker needed) expected 0, got $rc"; ok=0; }
  (cd "$u" && git checkout -q -b t304-other); rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 checkout -b (unguarded control) expected 0, got $rc"; ok=0; }

  local gsha usha
  gsha="$(git -C "$g" rev-parse HEAD)"
  (cd "$g" && AAI_GIT_WRITE=1 git branch -f main "$gsha"); rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 branch -f main (guarded+marker) expected 0, got $rc"; ok=0; }
  usha="$(git -C "$u" rev-parse HEAD)"
  (cd "$u" && git branch -f main "$usha"); rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 branch -f main (unguarded control) expected 0, got $rc"; ok=0; }

  (cd "$g" && AAI_GIT_WRITE=1 git branch -D main) >/dev/null 2>&1; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 branch -D main (guarded+marker) expected 0, got $rc"; ok=0; }
  (cd "$u" && git branch -D main) >/dev/null 2>&1; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-304 branch -D main (unguarded control) expected 0, got $rc"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-304 all four operations exit 0 with AAI_GIT_WRITE=1, and git log --format=%T%P%s matches an unguarded control fixture byte-for-byte"
}

# --- TEST-305 (Spec-AC-03) ----------------------------------------------------
test_305_reads_unaffected() {
  local d; d="$(new_repo t305)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-305" "$d" || return
  local bare="$TMP_ROOT/t305-origin.git"
  git init -q --bare "$bare"
  (cd "$d" && git push -q "$bare" main)
  (cd "$d" && git remote add origin "$bare")
  (cd "$d" && git checkout -q -b other) >/dev/null 2>&1
  local wt="$TMP_ROOT/t305-wt"
  rm -rf "$wt"

  local ok=1
  assert_clean_op "status"                "$d" git status || ok=0
  assert_clean_op "log"                   "$d" git log --oneline || ok=0
  assert_clean_op "rev-parse"             "$d" git rev-parse HEAD || ok=0
  assert_clean_op "diff"                  "$d" git diff || ok=0
  assert_clean_op "checkout existing branch" "$d" git checkout -q main || ok=0
  assert_clean_op "worktree add --detach" "$d" git worktree add --detach -q "$wt" HEAD || ok=0
  assert_clean_op "fetch"                 "$d" git fetch origin || ok=0
  assert_clean_op "tag"                   "$d" git tag t305tag || ok=0

  (cd "$d" && git worktree remove --force "$wt") >/dev/null 2>&1
  rm -rf "$wt"

  [[ $ok -eq 1 ]] && log_pass "TEST-305 status/log/rev-parse/diff/checkout/worktree-add/fetch/tag all exit 0 with no refusal text"
}

# --- TEST-306 (Spec-AC-03) — SEAM: allocate-doc-number.mjs ------------------
# The guard is armed AFTER repo setup so only the allocator's own writes
# (commit-tree + push to origin refs/aai/docnums/*, no local refs/heads write)
# are under test.
test_306_allocator_seam() {
  local d="$TMP_ROOT/t306"
  local bare="$TMP_ROOT/t306-origin.git"
  rm -rf "$d" "$bare"
  mkdir -p "$d/.aai/scripts/lib" "$d/docs/rfc"
  local f
  for f in allocate-doc-number.mjs generate-docs-index.mjs docs-audit.mjs \
           append-event.mjs spec-lint.mjs pre-commit-checks.sh; do
    cp "$PROJECT_ROOT/.aai/scripts/$f" "$d/.aai/scripts/$f" 2>/dev/null || true
  done
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/" 2>/dev/null || true

  git -C "$d" init -q -b main
  git -C "$d" config user.email "test@example.invalid"
  git -C "$d" config user.name "AAI Test"
  printf 'docs/INDEX.audit.md\n' > "$d/.gitignore"
  (cd "$d" && git add -A && git commit -qm "chore: vendor scripts")
  git init -q --bare "$bare"
  (cd "$d" && git remote add origin "$bare")

  cat > "$d/docs/rfc/RFC-DRAFT-t306.md" <<'MD'
---
id: t306
type: rfc
number: null
status: draft
links:
  pr: []
---
# Draft t306
MD
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft t306")

  install_guard "$d" >/dev/null 2>&1

  local out rc
  out="$(cd "$d" && node .aai/scripts/allocate-doc-number.mjs --path docs/rfc/RFC-DRAFT-t306.md --base-ref main 2>&1)"; rc=$?
  if [[ $rc -ne 0 ]]; then
    log_fail "TEST-306 allocator seam: expected exit 0, got $rc: $out"
    return
  fi
  if ! git -C "$bare" for-each-ref refs/aai/docnums 2>/dev/null | qgrep -q "RFC-0001"; then
    log_fail "TEST-306 allocator seam: refs/aai/docnums/RFC-0001 not found in bare origin"
    return
  fi
  log_pass "TEST-306 allocator seam: allocate-doc-number.mjs exits 0 and reserves refs/aai/docnums under an armed guard"
}

# --- TEST-307 (Spec-AC-04) — SEAM: SPEC-0155 disposable clone ---------------
test_307_clone_seam() {
  local d; d="$(new_repo t307)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-307" "$d" || return
  local clone="$TMP_ROOT/t307-clone"
  rm -rf "$clone"

  local out rc
  out="$(git clone --local --no-hardlinks --quiet "$d" "$clone" 2>&1)"; rc=$?
  if [[ $rc -ne 0 || -n "$out" ]]; then
    log_fail "TEST-307 clone: expected exit 0 with empty stderr, got rc=$rc out=[$out]"
    return
  fi
  if [[ -f "$clone/.git/hooks/reference-transaction" ]]; then
    log_fail "TEST-307 clone: the clone inherited the reference-transaction hook"
    return
  fi
  local crc
  # A fresh clone inherits no local identity, and CI runners have no global
  # one either — without this the commit fails 128 for a reason that has
  # nothing to do with the guard. It passed locally only because this machine
  # has a global user.email; the arm was measuring the developer's config.
  git -C "$clone" config user.email "test@aai.local"
  git -C "$clone" config user.name "AAI Test"
  (cd "$clone" && git commit -q --allow-empty -m "clone commit no marker"); crc=$?
  if [[ $crc -ne 0 ]]; then
    log_fail "TEST-307 clone: marker-less commit inside the clone expected exit 0, got $crc"
    return
  fi
  log_pass "TEST-307 git clone --local --no-hardlinks from a guarded source exits 0 with empty stderr; the clone carries no guard and a marker-less commit inside it succeeds"
}

# --- TEST-308 (Spec-AC-05) — installer contract ------------------------------
# Regression pin: sha256 of the AAI:INDEX-AUTOGEN pre-commit hook body BEFORE
# this scope added the reference-transaction hook, measured against
# `git show HEAD:.aai/scripts/install-pre-commit-hook.sh` (the pre-change
# installer, still committed history at RED-authoring time) run through the
# same fixture technique used below. Pinned as a literal so the check stays
# meaningful after this scope's own commit rewrites HEAD.
#
# Re-pinned round 10 (PR #381 remediation): install-pre-commit-hook.sh's
# AAI:INDEX-AUTOGEN section itself carried five pipe-into-`grep -q` sites
# (the early-closing-reader SIGPIPE class) rewritten to here-strings —
# an intentional, in-scope byte change to the exact bytes this pin covers,
# not drift. New hash measured with this file's own `sha_cmd`/`new_repo`/
# `install_guard` fixture (bash -c reproduction, verified byte-for-byte
# against the installed hook).
#
# Re-pinned by shipped-guards-have-no-downstream-trigger (Spec-AC-01/D6): a
# fresh install now composes <shebang> + the AAI:GUARD-CHECKS block + the
# unchanged AAI:INDEX-AUTOGEN body, so the installed file's bytes moved by
# exactly that block — an intentional, in-scope change, not drift. The
# INDEX-AUTOGEN body itself is byte-identical (bare `--print` still emits it
# unchanged). New hash measured with the same fixture technique.
#
# Re-pinned by spec-git-hook-bodies-single-source (D-TPL/D-PIPE): the body is
# now the composition of two templates and moved by the listed content edits
# (ASCII header dash, one "Installed by" line, the NOTE (CHANGE-0009 D8)
# comment) -- an intentional, in-scope change, not drift. New hash measured
# with this file's own fixture (a fresh install, sha_cmd over the hook).
#
# Re-pinned by issue-gate-via-spec (D4): the AAI:INDEX-AUTOGEN close-gate
# block now gates staged done-flips under docs/issues, docs/rfc and
# docs/requirements as well as docs/specs (the filter line, the variable
# name and two comments changed) -- an intentional, in-scope change, not
# drift. New hash measured by the full sweep's own run of this test at
# a4678ac7 (the "got" value of TEST-308).
#
# Re-pinned by hook-gate-staged-content (D3): the AAI:INDEX-AUTOGEN
# close-gate call passes --staged so linked specs are read from the index
# (one flag on the call plus a three-line comment) -- an intentional,
# in-scope change, not drift. New hash measured by the full sweep's own run
# of this test at 3aad8989 (the "got" value of TEST-308).
# Re-pinned by precommit-residual-defects (D2): the hook reads its staged name
# lists NUL-separated (-z) into a scratch directory -- an intentional, in-scope
# change, measured by VALIDATION r1's run of this test (its "got" value).
# Re-pinned by node-first-leftovers (D-BOM): the close_gate and body_lint dial greps accept an optional leading
# byte order mark (one line each) -- an intentional, in-scope change, measured by this test's own "got" value.
# Re-pinned by node-first-cleanup (D-RENAME): the staged-doc lists and the per-file hunk read pass --no-renames
# -- an intentional, in-scope change, measured by this test's own "got" value.
# Re-pinned again by node-first-cleanup (remediation r1): a two-line comment in the hook states what the check compares (comment-only); measured "got" value.
# Re-measured on the merged template (both rides' edits): measured "got" value.
PRECOMMIT_SHA256_BASELINE="b8352cc13524ad588d5bbcfa97b5ae86d47828a9ceda151a6db58a60bf7f33e8"

test_308_installer_contract() {
  local ok=1

  # 1. first run installs both
  local d; d="$(new_repo t308)"
  install_guard "$d" >/dev/null 2>&1
  [[ -f "$d/.git/hooks/pre-commit" ]] || { log_fail "TEST-308: pre-commit not installed"; ok=0; }
  [[ -f "$d/.git/hooks/reference-transaction" ]] || { log_fail "TEST-308: reference-transaction not installed"; ok=0; }

  # 1b. installed pre-commit matches the pre-change installer's own product.
  local pc_hash
  pc_hash="$($(sha_cmd) "$d/.git/hooks/pre-commit" | awk '{print $1}')"
  if [[ "$pc_hash" != "$PRECOMMIT_SHA256_BASELINE" ]]; then
    log_fail "TEST-308: installed pre-commit hook body changed (got $pc_hash, want $PRECOMMIT_SHA256_BASELINE) — the ref-guard addition must not touch AAI:INDEX-AUTOGEN's bytes"
    ok=0
  fi

  # 2. byte-identical re-run
  cp "$d/.git/hooks/pre-commit" "$TMP_ROOT/t308-pc.snap"
  cp "$d/.git/hooks/reference-transaction" "$TMP_ROOT/t308-rt.snap"
  install_guard "$d" >/dev/null 2>&1
  cmp -s "$TMP_ROOT/t308-pc.snap" "$d/.git/hooks/pre-commit" || { log_fail "TEST-308: re-run changed pre-commit bytes"; ok=0; }
  cmp -s "$TMP_ROOT/t308-rt.snap" "$d/.git/hooks/reference-transaction" || { log_fail "TEST-308: re-run changed reference-transaction bytes"; ok=0; }

  # 3. a foreign reference-transaction hook refuses ATOMICALLY (neither hook
  #    is written), and leaves the foreign file untouched.
  local d2; d2="$(new_repo t308f)"
  mkdir -p "$d2/.git/hooks"
  printf '#!/bin/sh\necho foreign\n' > "$d2/.git/hooks/reference-transaction"
  cp "$d2/.git/hooks/reference-transaction" "$TMP_ROOT/t308-foreign.snap"
  local rc
  install_guard "$d2" >/dev/null 2>&1; rc=$?
  [[ $rc -ne 0 ]] || { log_fail "TEST-308: foreign hook install expected non-zero, got 0"; ok=0; }
  cmp -s "$TMP_ROOT/t308-foreign.snap" "$d2/.git/hooks/reference-transaction" || { log_fail "TEST-308: foreign reference-transaction file was modified"; ok=0; }
  [[ -f "$d2/.git/hooks/pre-commit" ]] && { log_fail "TEST-308: pre-commit was installed despite the foreign reference-transaction refusal (must be atomic)"; ok=0; }

  # 4. --force overwrites
  install_guard "$d2" --force >/dev/null 2>&1; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-308: --force expected 0, got $rc"; ok=0; }
  grep -qF "AAI:REF-GUARD" "$d2/.git/hooks/reference-transaction" || { log_fail "TEST-308: --force did not install the AAI reference-transaction hook"; ok=0; }

  # 5. --uninstall removes only the AAI-managed hook, leaves a foreign one.
  local d3; d3="$(new_repo t308u)"
  install_guard "$d3" >/dev/null 2>&1
  printf '#!/bin/sh\necho foreign-pc\n' > "$d3/.git/hooks/pre-commit"
  install_guard "$d3" --uninstall >/dev/null 2>&1
  [[ -f "$d3/.git/hooks/pre-commit" ]] || { log_fail "TEST-308: uninstall removed a foreign pre-commit hook (must leave non-AAI hooks alone)"; ok=0; }
  [[ -f "$d3/.git/hooks/reference-transaction" ]] && { log_fail "TEST-308: uninstall left the AAI-managed reference-transaction hook in place"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-308 installer contract: install / byte-identical re-run / atomic foreign-hook refusal / --force / --uninstall, pre-commit byte-pinned to the pre-change installer's product"
}

# --- TEST-314 (PR #302 Copilot P2) — --print does what the error path says --
# The foreign-hook refusal (both slots) tells the operator to run
# `install-pre-commit-hook.sh --print` to get a mergeable snippet. Before
# this fix that flag did not exist — the arg parser's catch-all rejected it
# (exit 2, "unexpected argument"), so the operator's only guidance was a
# dead end. --print now emits the pre-commit hook body (extracted from the
# installer's own heredoc, so it can never drift from what --force installs)
# and exits 0 WITHOUT touching any repo/hook state.
test_314_print_flag() {
  local ok=1

  # --print succeeds and emits the real snippet — repo-independent (a
  # foreign-hook operator calling this from inside their OWN repo is exactly
  # the case this exists for, but the flag itself needs no repo at all).
  local out rc
  out="$(bash "$INSTALLER" --print 2>&1)"; rc=$?
  if [[ $rc -ne 0 ]]; then
    log_fail "TEST-314: --print expected exit 0, got $rc"; ok=0
  fi
  if ! grep -qF "AAI:INDEX-AUTOGEN" <<<"$out"; then
    log_fail "TEST-314: --print output does not contain the AAI:INDEX-AUTOGEN hook body: $out"; ok=0
  fi
  if ! grep -qF '#!/usr/bin/env bash' <<<"$out"; then
    log_fail "TEST-314: --print output does not look like the hook's own shebang-first body"; ok=0
  fi

  # --print never writes anything: no repo touched, no hook installed
  # anywhere reachable from cwd.
  local d; d="$(new_repo t314)"
  (cd "$d" && bash "$INSTALLER" --print >/dev/null 2>&1)
  [[ -f "$d/.git/hooks/pre-commit" ]] && { log_fail "TEST-314: --print installed a pre-commit hook (must be read-only)"; ok=0; }
  [[ -f "$d/.git/hooks/reference-transaction" ]] && { log_fail "TEST-314: --print installed a reference-transaction hook (must be read-only)"; ok=0; }

  # Mutation proof: --print is a NAMED flag, not "accept anything now" — a
  # genuinely unknown flag must still be rejected exit 2, same as before.
  local rc2
  bash "$INSTALLER" --this-flag-does-not-exist >/dev/null 2>&1; rc2=$?
  if [[ $rc2 -ne 2 ]]; then
    log_fail "TEST-314: an actually-unknown flag stopped being rejected (got $rc2, want 2) — --print was wired as a catch-all, not a specific case"; ok=0
  fi

  # (pre-commit-installer-on-node, TEST-314 re-homed) The text pin on the .sh is gone - the .sh is a launcher
  # that names no flag outside its comments. The property it stood for, that the guidance names a flag which
  # exists, is the behaviour above: --print exits 0 and prints the body, an unknown flag exits 2.

  [[ $ok -eq 1 ]] && log_pass "TEST-314 --print emits the real pre-commit hook body read-only (exit 0, no writes), an unknown flag still exits 2" \
    || log_fail "TEST-314 --print flag"
}

# --- TEST-315 (PR #304 Codex P1) — installed where GIT resolves, not where ---
# --- the installer guessed ---------------------------------------------------
# Every assertion here is BEHAVIOURAL on purpose. The defect this arm exists
# for was invisible to file-presence checks: with core.hooksPath set, the
# installer wrote .git/hooks/reference-transaction, exited 0, and TEST-308's
# `[[ -f ... ]]` was perfectly happy — while git executed a different path and
# a marker-less commit moved refs/heads/main. So the question asked below is
# never "is a file there" but "does main actually refuse to move", which is
# the only thing the operator was promised.
test_315_effective_hooks_path() {
  local ok=1

  # assert_refuses <label> <dir> — a marker-less commit must be refused, main
  # must not move, and stderr must name the escape hatch; then the SAME commit
  # with AAI_GIT_WRITE=1 must succeed, so a wholly broken repo cannot pass this
  # by refusing everything.
  assert_refuses() {
    local label="$1" d="$2"
    local before after rc out sub=1
    before="$(git -C "$d" rev-parse refs/heads/main)"
    out="$(cd "$d" && git commit -q --allow-empty -m "t315 unmarked" 2>&1)"; rc=$?
    after="$(git -C "$d" rev-parse refs/heads/main)"
    if [[ $rc -eq 0 ]]; then
      log_fail "TEST-315 $label: marker-less commit to main expected non-zero, got 0 — the installed guard is INERT"; sub=0
    fi
    if [[ "$before" != "$after" ]]; then
      log_fail "TEST-315 $label: refs/heads/main MOVED ($before -> $after) despite an installer exit 0"; sub=0
    fi
    if [[ "$out" != *AAI_GIT_WRITE* ]]; then
      log_fail "TEST-315 $label: refusal text does not name AAI_GIT_WRITE: $out"; sub=0
    fi
    before="$(git -C "$d" rev-parse refs/heads/main)"
    commit_det "$d" "t315 marked" AAI_GIT_WRITE=1 >/dev/null 2>&1
    after="$(git -C "$d" rev-parse refs/heads/main)"
    if [[ "$before" == "$after" ]]; then
      log_fail "TEST-315 $label: AAI_GIT_WRITE=1 commit did NOT move main — this fixture refuses everything, so its refusal above proves nothing"; sub=0
    fi
    return $((1 - sub))
  }

  # A. core.hooksPath RELATIVE — the exact reproduction from the PR #304 report.
  local d; d="$(new_repo t315rel)"
  git -C "$d" config core.hooksPath .custom-hooks
  local irc; install_guard "$d" >/dev/null 2>&1; irc=$?
  [[ $irc -eq 0 ]] || { log_fail "TEST-315 relative-hooksPath: installer expected exit 0, got $irc"; ok=0; }
  assert_refuses "relative-hooksPath" "$d" || ok=0

  # B. core.hooksPath ABSOLUTE — a different code path in both twins (the
  #    resolver must NOT prepend the cwd to an already-rooted answer).
  local d2; d2="$(new_repo t315abs)"
  git -C "$d2" config core.hooksPath "$d2/abs-hooks"
  install_guard "$d2" >/dev/null 2>&1; irc=$?
  [[ $irc -eq 0 ]] || { log_fail "TEST-315 absolute-hooksPath: installer expected exit 0, got $irc"; ok=0; }
  assert_refuses "absolute-hooksPath" "$d2" || ok=0

  # C. LINKED WORKTREE, no hooksPath — the PR #302 fix must survive this
  #    change: git resolves to the SHARED common dir there, and installing
  #    from inside the worktree must still arm the guard for the whole repo.
  local d3; d3="$(new_repo t315wt)"
  local wt="$TMP_ROOT/t315wt-linked"
  if git -C "$d3" worktree add -q "$wt" -b t315branch >/dev/null 2>&1; then
    (cd "$wt" && aai_git_scrubbed bash "$INSTALLER") >/dev/null 2>&1; irc=$?
    [[ $irc -eq 0 ]] || { log_fail "TEST-315 linked-worktree: installer expected exit 0, got $irc"; ok=0; }
    assert_refuses "linked-worktree (installed from the worktree, main lives in the parent)" "$d3" || ok=0
    (cd "$d3" && git worktree remove --force "$wt") >/dev/null 2>&1
  else
    log_fail "TEST-315 linked-worktree: could not create the fixture worktree"
    ok=0
  fi

  # D. The refusal case. When the effective hooks path cannot be installed into,
  #    the installer must SAY SO and exit non-zero — a false success on a guard
  #    is worse than no guard, which is the whole point of this fix.
  local d4; d4="$(new_repo t315bad)"
  printf 'not a directory\n' > "$d4/hooks-as-a-file"
  git -C "$d4" config core.hooksPath "$d4/hooks-as-a-file"
  local out4 rc4
  out4="$(cd "$d4" && aai_git_scrubbed bash "$INSTALLER" 2>&1)"; rc4=$?
  if [[ $rc4 -eq 0 ]]; then
    log_fail "TEST-315 unusable-hooksPath: installer exited 0 on a hooks path it cannot install into (a false success on a guard)"; ok=0
  fi
  if [[ "$out4" != *"$d4/hooks-as-a-file"* ]]; then
    log_fail "TEST-315 unusable-hooksPath: the refusal does not name the effective hooks path it could not use: $out4"; ok=0
  fi

  # E. The other way a zero exit lies: the hook is at the right path but git
  #    silently skips it because it is not executable. The idempotent "already
  #    installed" branch does not rewrite or re-chmod it, so without a
  #    post-condition the installer reports success on a guard that is inert.
  #    Proven inert FIRST (the commit goes through), so the required non-zero
  #    exit below is measured against a real hole, not asserted about a string.
  local d5; d5="$(new_repo t315nx)"
  install_guard "$d5" >/dev/null 2>&1
  chmod -x "$d5/.git/hooks/reference-transaction"
  local before5 after5
  before5="$(git -C "$d5" rev-parse refs/heads/main)"
  (cd "$d5" && git commit -q --allow-empty -m "t315 nonexec") >/dev/null 2>&1
  after5="$(git -C "$d5" rev-parse refs/heads/main)"
  if [[ "$before5" == "$after5" ]]; then
    log_fail "TEST-315 non-executable: fixture precondition failed — git still refused, so this arm is not measuring a real hole"; ok=0
  else
    local out5 rc5
    out5="$(cd "$d5" && aai_git_scrubbed bash "$INSTALLER" 2>&1)"; rc5=$?
    if [[ $rc5 -eq 0 ]]; then
      log_fail "TEST-315 non-executable: installer exited 0 while the hook git resolves is not executable (git skips it) — a false success on a guard"; ok=0
    fi
    if [[ "$out5" != *"not executable"* ]]; then
      log_fail "TEST-315 non-executable: the installer does not tell the operator the resolved hook is not executable: $out5"; ok=0
    fi
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-315 with core.hooksPath relative/absolute and from a linked worktree, the installer exits 0 AND a marker-less commit to refs/heads/main is refused with main unmoved (AAI_GIT_WRITE=1 still passes); an unusable hooks path, and an already-present but non-executable hook, each exit non-zero naming the problem" \
    || log_fail "TEST-315 effective hooks path"
}

# --- TEST-309 (Spec-AC-05) — .ps1 twin, static -------------------------------
# F-R3 (code review 20260828T144437Z): the arm must assert on the hook BODY,
# not the whole installer file (every pattern also occurs in comments outside
# the body). The body is now a template, .aai/templates/git-hooks/
# reference-transaction.sh, shared by both installers (spec-git-hook-bodies-
# single-source, D-MSG), so the body pins read the template and the
# effective-path proof runs the .ps1 launcher (pre-commit-installer-on-node). One refusal message serves every
# shell, so it names BOTH the POSIX and the PowerShell commands.
test_309_ps1_twin_static() {
  local tpl="$PROJECT_ROOT/.aai/templates/git-hooks/reference-transaction.sh"
  local ok=1
  local reftx_body
  reftx_body="$(cat "$tpl" 2>/dev/null || true)"
  if [[ -z "$reftx_body" ]]; then
    log_fail "TEST-309: could not read the reference-transaction template $tpl"
    ok=0
  fi
  # The marker is a comment by design, so it is asserted against the whole body.
  grep -qF "AAI:REF-GUARD" <<<"$reftx_body" || { log_fail "TEST-309: the reference-transaction template is missing the AAI:REF-GUARD marker"; ok=0; }

  # Everything below must be pinned to the CODE, not to prose that merely
  # mentions it: the body carries a comment and a refusal message that spell
  # out "refs/heads/main" and "AAI_GIT_WRITE" in full, so a bare substring grep
  # passes even when the guard watches the wrong ref or tests the variable
  # backwards.
  local reftx_code
  reftx_code="$(printf '%s\n' "$reftx_body" \
    | awk '/<<'"'"'AAI_REF_GUARD_MSG'"'"'/ { inmsg=1 } inmsg { if ($0 ~ /^AAI_REF_GUARD_MSG$/) inmsg=0; next } { print }' \
    | grep -v '^[[:space:]]*#')"
  [[ -n "$reftx_code" ]] || { log_fail "TEST-309: stripping comments and the refusal message left no code (extraction shape moved)"; ok=0; }

  # The guarded ref is compared, not merely named.
  grep -qF 'if [ "$aai_ref" = "refs/heads/main" ]; then' <<<"$reftx_code" \
    || { log_fail "TEST-309: the template does not COMPARE the updated ref against refs/heads/main (a mention in a comment is not a predicate)"; ok=0; }
  # ...and the escape hatch opens on equality with 1, not on anything else.
  grep -qF 'if [ "$AAI_GIT_WRITE" = "1" ]; then' <<<"$reftx_code" \
    || { log_fail "TEST-309: the template does not gate on AAI_GIT_WRITE = 1 (an inverted or absent comparison would ship a guard that is backwards)"; ok=0; }

  # The hook's OWN refusal message is read wherever the update happens (any
  # shell on the machine), so it names both uninstall commands and both forms
  # of the AAI_GIT_WRITE escape.
  grep -qF 'Uninstall this guard: bash .aai/scripts/install-pre-commit-hook.sh --uninstall' <<<"$reftx_body" \
    || { log_fail "TEST-309: the refusal message does not give the POSIX uninstall command"; ok=0; }
  grep -qF '(PowerShell: pwsh .aai/scripts/install-pre-commit-hook.ps1 -Uninstall)' <<<"$reftx_body" \
    || { log_fail "TEST-309: the refusal message does not give the pwsh uninstall command"; ok=0; }
  grep -qF "PowerShell:   pwsh -NoProfile -Command '\$env:AAI_GIT_WRITE=1; git commit ...'" <<<"$reftx_body" \
    || { log_fail "TEST-309: the refusal message gives no PowerShell-valid form of the AAI_GIT_WRITE escape (the POSIX VAR=value prefix does not exist in PowerShell)"; ok=0; }
  grep -qF 'POSIX shell:  AAI_GIT_WRITE=1 git commit ...' <<<"$reftx_body" \
    || { log_fail "TEST-309: the refusal message gives no POSIX form of the AAI_GIT_WRITE escape"; ok=0; }

  # pre-commit-installer-on-node (D-REHOME run 6): the .ps1 is a launcher, so the write target is proved by behaviour.
  # The effective hooks path is what git resolves (core.hooksPath), never <git-common-dir>/hooks, and a run from a
  # subdirectory writes the hook there too.
  if command -v pwsh >/dev/null 2>&1; then
    local d; d="$(new_repo t309ps1)"
    git -C "$d" config core.hooksPath custom-hooks
    mkdir -p "$d/sub/dir"
    local out rc
    out="$(cd "$d/sub/dir" && aai_git_scrubbed pwsh -NoProfile -File "$INSTALLER_PS1" 2>&1)"; rc=$?
    [[ $rc -eq 0 ]] || { log_fail "TEST-309: the .ps1 launcher from a subdirectory expected exit 0, got $rc: $out"; ok=0; }
    [[ -f "$d/custom-hooks/reference-transaction" ]] \
      || { log_fail "TEST-309: the .ps1 did not write the reference-transaction hook into the core.hooksPath directory: $out"; ok=0; }
    grep -qF "AAI:REF-GUARD" "$d/custom-hooks/reference-transaction" 2>/dev/null \
      || { log_fail "TEST-309: the hook in core.hooksPath does not carry the AAI:REF-GUARD marker"; ok=0; }
    [[ ! -e "$d/.git/hooks/reference-transaction" ]] \
      || { log_fail "TEST-309: the .ps1 also wrote to the git-common-dir hooks directory, which ignores core.hooksPath"; ok=0; }
  else
    log_info "TEST-309: pwsh not available on this host -- the .ps1 launcher's effective-hooks-path behaviour not exercised this run"
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-309 the shared reference-transaction template carries the AAI:REF-GUARD marker, the refs/heads/main predicate, the AAI_GIT_WRITE check and a refusal naming both uninstall commands and both escape forms; the .ps1 launcher writes to the EFFECTIVE hooks path git resolves from a subdirectory (never the git-common-dir hooks)"
}

# --- TEST-310 (Spec-AC-06) — aai-doctor category -----------------------------
test_310_doctor_category() {
  local d; d="$(new_repo t310)"
  mkdir -p "$d/.aai/scripts"
  vendor_hook_installer "$d" sh
  local ok=1

  local out
  out="$(node "$DOCTOR" --root "$d" 2>&1)"
  if ! echo "$out" | grep "^CAT-17" | qgrep -q "install-pre-commit-hook"; then
    log_fail "TEST-310: not-armed CAT-17 line missing the literal install-pre-commit-hook: $(echo "$out" | grep '^CAT-17')"
    ok=0
  fi
  if echo "$out" | grep "^CAT-17" | qgrep -qi "PASS"; then
    log_fail "TEST-310: hookless fixture unexpectedly reports CAT-17 as armed/PASS"
    ok=0
  fi

  install_guard "$d" >/dev/null 2>&1
  local out2
  out2="$(node "$DOCTOR" --root "$d" 2>&1)"
  if ! echo "$out2" | grep "^CAT-17" | qgrep -qi "PASS"; then
    log_fail "TEST-310: guarded fixture does not report CAT-17 armed/PASS: $(echo "$out2" | grep '^CAT-17')"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-310 aai-doctor CAT-17 reports not-armed (naming install-pre-commit-hook) on a hookless fixture and armed/PASS once installed"
}

# --- TEST-311 (Spec-AC-08) — this suite leaves $PROJECT_ROOT/.git/hooks alone
# Digest captured once at suite start (main(), before any test runs) and
# compared here at the end.
test_311_hooks_dir_unchanged() {
  local after
  after="$(manifest_of "$PROJECT_ROOT/.git/hooks")"
  if [[ "$after" == "$HOOKS_DIGEST_BEFORE" ]]; then
    log_pass "TEST-311 \$PROJECT_ROOT/.git/hooks is byte-unchanged across the whole suite run"
  else
    log_fail "TEST-311 \$PROJECT_ROOT/.git/hooks CHANGED during this suite run — every installer invocation above must target its own mktemp fixture"
  fi
}

# --- TEST-312 (Spec-AC-09) — canon surface + prompt-diet ---------------------
test_312_contract_and_diet() {
  local sc="$PROJECT_ROOT/.aai/SUBAGENT_CONTRACT.md"
  local ok=1
  if [[ ! -f "$sc" ]]; then
    log_fail "TEST-312: $sc not found"
    return
  fi
  grep -qF "AAI_GIT_WRITE" "$sc" || { log_fail "TEST-312: SUBAGENT_CONTRACT.md missing AAI_GIT_WRITE"; ok=0; }
  grep -qF "AAI:REF-GUARD" "$sc" || { log_fail "TEST-312: SUBAGENT_CONTRACT.md missing AAI:REF-GUARD"; ok=0; }

  local tok
  for tok in HAZ-RESTORE HAZ-SCRATCH HAZ-CD HAZ-LEDGER HAZ-WORKTREE; do
    grep -qF "$tok" "$sc" || { log_fail "TEST-312: SUBAGENT_CONTRACT.md missing hazard anchor $tok"; ok=0; }
  done
  for tok in fu-orchestrator-mutated-real-file fu-subagent-probe-hits-real-repo \
             fu-empty-path-cd-stays-in-shipping-repo fu-append-only-merge-needs-prefix-order \
             fu-prune-repair-error-string-misquoted; do
    grep -qF "$tok" "$sc" || { log_fail "TEST-312: SUBAGENT_CONTRACT.md missing scar citation $tok"; ok=0; }
  done

  # prompt-diet is a declared companion of this suite (selected with it, run on
  # its own), not run nested. The live credit it used to report is read from the
  # live ledger below with the same summation the base side uses.
  if ! assert_companions aai-git-ref-guard aai-prompt-diet; then
    log_fail "TEST-312 (plan row TEST-025): aai-prompt-diet must be selected with aai-git-ref-guard"
    ok=0
  fi
  # The claim is "THIS ride did not move the corpus credit", not "the credit is
  # forever 2392". A literal turns every OTHER ride's honestly-paid growth into
  # a red arm here: merging the operator-waiver ride (2392 -> 2631, itemised in
  # the ledger) reddened this suite while nothing in this ride touched a prompt.
  # So the expectation is derived from the base branch's ledger instead.
  local base_pin live_pin base_ledger
  base_ledger="$TMP_ROOT/t312-base-ledger.sh"
  # one-world-ok: a base-versus-live comparison (origin/main ledger against the checkout ledger), which holds whether or not a ride moved the ledger; an unreadable base fails closed below
  if (cd "$PROJECT_ROOT" && git show origin/main:tests/skills/lib/prompt-diet-ledger.sh) > "$base_ledger" 2>/dev/null \
     && [[ -s "$base_ledger" ]]; then
    # Derive the base credit with the ledger's OWN summation rather than a
    # reimplementation here: a second copy of that arithmetic would drift from
    # the real one and this arm would then be pinning its own bug.
    # Every sourcing below clears the positional parameters first (`set --`):
    # `. file` inherits them, and a ledger entry that quotes "$@" or
    # ${VAR:+...} literally inside its double-quoted string would otherwise
    # expand to the ledger's own path — a different string per side, which
    # reads as a rewritten base entry although no byte of it changed.
    base_pin="$(bash -c 'f=$1; set --; set -e; . "$f" >/dev/null 2>&1; printf "%s" "$JUSTIFIED_GROWTH_BYTES"' _ "$base_ledger" 2>/dev/null)"
  fi
  live_pin="$(bash -c 'f=$1; set --; set -e; . "$f" >/dev/null 2>&1; printf "%s" "${JUSTIFIED_GROWTH_BYTES:-}"' _ "$PROJECT_ROOT/tests/skills/lib/prompt-diet-ledger.sh" 2>/dev/null)"
  if [[ -z "$live_pin" ]]; then
    log_fail "TEST-312: the live prompt-diet ledger does not define JUSTIFIED_GROWTH_BYTES at all"
    ok=0
  elif [[ -z "${base_pin:-}" ]]; then
    # Spec-AC-12 (TEST-446): an unreadable base used to soft-skip this arm
    # (log_info, ok left at 1) — a guard that degrades to "not checked" on
    # exactly the input a shallow clone or a detached CI checkout produces is
    # the DEBT-0004 shape (green for a reason that has nothing to do with
    # correctness). Fails closed instead: the corpus-credit drift claim
    # cannot be made at all without the base ledger, so it is refused, named,
    # rather than silently passed.
    log_fail "TEST-446/TEST-312: origin/main's tests/skills/lib/prompt-diet-ledger.sh is unreadable here — the corpus-credit drift arm cannot be evaluated and must FAIL rather than silently skip (Spec-AC-12, fails closed on an unreadable base)"
    ok=0
  elif [[ "$live_pin" -ne "$base_pin" ]]; then
    # A MOVED credit is not by itself a defect, and asserting equality made it
    # one: the credit is the SUM of JUSTIFIED_ADDITIONS, so demanding it never
    # move forbids every honestly-paid prompt edit for ever — the exact thing
    # the ledger's itemised-entry mechanism exists to permit. This arm's own
    # wording ("a prompt edit needs its own itemised ledger entry") is what is
    # enforced instead: the move must be ACCOUNTED FOR by entries this branch
    # ADDED, and no entry that origin/main carries may have been deleted or
    # rewritten. An unaccounted move — a rewritten entry, a deleted one, a
    # credit that does not match what was added — still fails exactly as before.
    local base_entries live_entries added_sum=0 missing _e
    base_entries="$TMP_ROOT/t312-base-entries.txt"
    live_entries="$TMP_ROOT/t312-live-entries.txt"
    bash -c 'f=$1; set --; set -e; . "$f" >/dev/null 2>&1; printf "%s\n" "${JUSTIFIED_ADDITIONS[@]}"' _ "$base_ledger" 2>/dev/null | LC_ALL=C sort > "$base_entries"
    bash -c 'f=$1; set --; set -e; . "$f" >/dev/null 2>&1; printf "%s\n" "${JUSTIFIED_ADDITIONS[@]}"' _ "$PROJECT_ROOT/tests/skills/lib/prompt-diet-ledger.sh" 2>/dev/null | LC_ALL=C sort > "$live_entries"
    missing="$(comm -23 "$base_entries" "$live_entries" | qhead -3)"
    if [[ -n "$missing" ]]; then
      log_fail "TEST-312: the corpus credit moved ($base_pin -> $live_pin) AND a ledger entry that origin/main carries is gone or rewritten here — credit must be paid by ADDING an entry, never by editing history: $missing"
      ok=0
    else
      while IFS= read -r _e; do
        [[ -n "$_e" ]] || continue
        added_sum=$(( added_sum + ${_e%% *} ))
      done < <(comm -13 "$base_entries" "$live_entries")
      if [[ $(( base_pin + added_sum )) -ne "$live_pin" ]]; then
        log_fail "TEST-312: the corpus credit moved ($base_pin -> $live_pin) by an amount the newly added ledger entries do not account for (they sum to $added_sum) — a prompt edit needs its own itemised ledger entry"
        ok=0
      fi
    fi
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-312 SUBAGENT_CONTRACT.md names AAI_GIT_WRITE + AAI:REF-GUARD, all 5 HAZ anchors + 5 scar citations survive, and test-aai-prompt-diet.sh is selected with this suite, with any corpus-credit move fully accounted for by ledger entries this branch added (and none of origin/main's entries deleted or rewritten)"
}

# --- TEST-313 (Spec-AC-07) — LIVE, degrade-and-report ------------------------
# A safe, side-effect-free probe against $PROJECT_ROOT REGARDLESS of whether
# the guard is armed: `git update-ref refs/heads/main <sha> <sha>` names
# refs/heads/main at the 'prepared' state (measured) but is a true no-op
# (old value == new value), so even a bug that let it through moves nothing.
# We deliberately do NOT `git commit`/checkout main here — this ride stays on
# its own feature branch throughout (HARD boundary), and a feature-branch
# commit is the amended ALLOWED case anyway, which would prove nothing.
test_313_live_degrade_and_report() {
  local common
  common="$(git -C "$PROJECT_ROOT" rev-parse --git-common-dir 2>/dev/null)"
  if [[ -z "$common" ]]; then
    log_named_skip "TEST-313 could not resolve \$PROJECT_ROOT's git common dir"
    return
  fi
  local gitdir="$common"
  [[ "$gitdir" = /* ]] || gitdir="$PROJECT_ROOT/$gitdir"
  local hook="$gitdir/hooks/reference-transaction"

  if [[ ! -f "$hook" ]] || ! grep -qF "AAI:REF-GUARD" "$hook"; then
    log_named_skip "TEST-313 ref-guard not armed on this checkout"
    return
  fi

  local mainsha; mainsha="$(git -C "$PROJECT_ROOT" rev-parse refs/heads/main 2>/dev/null)"
  if [[ -z "$mainsha" ]]; then
    log_named_skip "TEST-313 refs/heads/main not present on this checkout"
    return
  fi

  local before_head before_status
  before_head="$(git -C "$PROJECT_ROOT" rev-parse HEAD)"
  before_status="$(git -C "$PROJECT_ROOT" status --porcelain=v1)"

  local out rc
  out="$(cd "$PROJECT_ROOT" && git update-ref refs/heads/main "$mainsha" "$mainsha" 2>&1)"; rc=$?

  local after_head after_status
  after_head="$(git -C "$PROJECT_ROOT" rev-parse HEAD)"
  after_status="$(git -C "$PROJECT_ROOT" status --porcelain=v1)"

  local ok=1
  if [[ $rc -eq 0 ]]; then
    log_fail "TEST-313 LIVE: refs/heads/main no-op update expected non-zero (guard armed), got 0"
    ok=0
  fi
  if ! grep -q "AAI_GIT_WRITE" <<<"$out"; then
    log_fail "TEST-313 LIVE: stderr does not name AAI_GIT_WRITE: $out"
    ok=0
  fi
  if [[ "$before_head" != "$after_head" || "$before_status" != "$after_status" ]]; then
    log_fail "TEST-313 LIVE: HEAD or working-tree status changed by the refused probe"
    ok=0
  fi
  if [[ $ok -eq 1 ]]; then
    log_pass "TEST-313 LIVE degrade-and-report: the armed guard refuses a refs/heads/main update on \$PROJECT_ROOT; HEAD and status are byte-unchanged"
    mkdir -p "$PROJECT_ROOT/docs/ai/tdd"
    {
      echo "TEST-313 live transcript ($(date -u +%Y-%m-%dT%H:%M:%SZ))"
      echo "hook: $hook"
      echo "command: git update-ref refs/heads/main $mainsha $mainsha"
      echo "exit: $rc"
      echo "--- stderr/stdout ---"
      echo "$out"
    } > "$PROJECT_ROOT/docs/ai/tdd/test-313-live-$(date -u +%Y%m%dT%H%M%SZ).log"
  fi
}

# --- TEST-316 - the .ps1 must stay ASCII outside its here-strings -------------
# Windows PowerShell 5.1 reads a UTF-8 file with no BOM in the SYSTEM CODE PAGE,
# so a multi-byte character inside a double-quoted string decodes into bytes that
# can close the quote early. Everything after it is then parsed as code - which
# is how a single em dash in one Write-Host message made 5.1 read the shell hook
# body as PowerShell and report "the token '||' is not a valid statement
# separator". pwsh 7 parses the same file cleanly, so this NEVER reproduces
# locally; CI's 5.1 leg is the only thing that sees it, and by then the errors
# point at the wrong lines entirely.
# Here-string CONTENT is exempt on purpose: it is data, never parsed, and it has
# to stay byte-identical to the .sh twin's hook body.
test_316_ps1_ascii_outside_here_strings() {
  local code
  code="$(awk '
    /^\$[A-Za-z]+ = @'"'"'$/ { inhere = 1; next }
    inhere && /^'"'"'@$/       { inhere = 0; next }
    inhere                     { next }
    { print }
  ' "$INSTALLER_PS1")"
  if [[ -z "$code" ]]; then
    log_fail "TEST-316: stripping here-strings left no code (the extraction shape moved)"
    return
  fi
  local offenders
  offenders="$(printf '%s\n' "$code" | LC_ALL=C grep -n '[^ -~\t]')" || offenders=""
  if [[ -n "$offenders" ]]; then
    log_fail "TEST-316: non-ASCII outside a here-string in $INSTALLER_PS1 - PowerShell 5.1 decodes it in the system code page and can end a string early: $offenders"
    return
  fi
  log_pass "TEST-316 .ps1 carries no non-ASCII outside its here-strings (5.1 code-page safe)"
}

# --- TEST-606 (Spec-AC-01) — --hooks <csv> selection ------------------------
test_606_hooks_selection() {
  local ok=1

  # --hooks index installs only the index hook
  local d1; d1="$(new_repo t606idx)"
  install_guard "$d1" --hooks index >/dev/null 2>&1
  [[ -f "$d1/.git/hooks/pre-commit" ]] || { log_fail "TEST-606: --hooks index did not install the pre-commit hook"; ok=0; }
  [[ -f "$d1/.git/hooks/reference-transaction" ]] && { log_fail "TEST-606: --hooks index also installed the reference-transaction hook"; ok=0; }

  # --hooks ref-guard installs only the guard
  local d2; d2="$(new_repo t606rg)"
  install_guard "$d2" --hooks ref-guard >/dev/null 2>&1
  [[ -f "$d2/.git/hooks/reference-transaction" ]] || { log_fail "TEST-606: --hooks ref-guard did not install the reference-transaction hook"; ok=0; }
  [[ -f "$d2/.git/hooks/pre-commit" ]] && { log_fail "TEST-606: --hooks ref-guard also installed the pre-commit hook"; ok=0; }

  # no flag installs both
  local d3; d3="$(new_repo t606both)"
  install_guard "$d3" >/dev/null 2>&1
  [[ -f "$d3/.git/hooks/pre-commit" ]] || { log_fail "TEST-606: no-flag run did not install pre-commit"; ok=0; }
  [[ -f "$d3/.git/hooks/reference-transaction" ]] || { log_fail "TEST-606: no-flag run did not install reference-transaction"; ok=0; }

  # --hooks all installs both
  local d4; d4="$(new_repo t606all)"
  install_guard "$d4" --hooks all >/dev/null 2>&1
  [[ -f "$d4/.git/hooks/pre-commit" ]] || { log_fail "TEST-606: --hooks all did not install pre-commit"; ok=0; }
  [[ -f "$d4/.git/hooks/reference-transaction" ]] || { log_fail "TEST-606: --hooks all did not install reference-transaction"; ok=0; }

  # an unknown token exits 2 naming the closed set, and writes nothing
  local d5; d5="$(new_repo t606bad)"
  local out5 rc5
  out5="$(install_guard "$d5" --hooks bogus 2>&1)"; rc5=$?
  if [[ $rc5 -ne 2 ]]; then
    log_fail "TEST-606: --hooks bogus expected exit 2, got $rc5"; ok=0
  fi
  if [[ "$out5" != *"index"* || "$out5" != *"ref-guard"* || "$out5" != *"all"* ]]; then
    log_fail "TEST-606: --hooks bogus refusal does not name the closed set (index, ref-guard, all): $out5"; ok=0
  fi
  [[ -f "$d5/.git/hooks/pre-commit" ]] && { log_fail "TEST-606: --hooks bogus wrote a pre-commit hook despite exiting 2"; ok=0; }
  [[ -f "$d5/.git/hooks/reference-transaction" ]] && { log_fail "TEST-606: --hooks bogus wrote a reference-transaction hook despite exiting 2"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-606 --hooks index/ref-guard/all/no-flag select the right hook(s); an unknown token exits 2 naming the closed set and writes nothing"
}

# --- TEST-607 (Spec-AC-01) — --uninstall --hooks <csv> selection ------------
test_607_uninstall_selection() {
  local ok=1
  local d; d="$(new_repo t607)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-607" "$d" || return
  [[ -f "$d/.git/hooks/pre-commit" ]] || { log_fail "TEST-607: setup precondition failed — pre-commit hook missing"; return; }
  local pc_before; pc_before="$(cat "$d/.git/hooks/pre-commit")"

  install_guard "$d" --uninstall --hooks ref-guard >/dev/null 2>&1
  [[ -f "$d/.git/hooks/reference-transaction" ]] && { log_fail "TEST-607: --uninstall --hooks ref-guard left the guard installed"; ok=0; }
  [[ -f "$d/.git/hooks/pre-commit" ]] || { log_fail "TEST-607: --uninstall --hooks ref-guard removed the pre-commit hook too"; ok=0; }
  local pc_after; pc_after="$(cat "$d/.git/hooks/pre-commit" 2>/dev/null)"
  if [[ "$pc_before" != "$pc_after" ]]; then
    log_fail "TEST-607: pre-commit hook bytes changed by a guard-only uninstall"; ok=0
  fi

  # --uninstall with no selection still removes both
  local d2; d2="$(new_repo t607both)"
  install_guard "$d2" >/dev/null 2>&1
  require_guard_installed "TEST-607 (both)" "$d2" || return
  install_guard "$d2" --uninstall >/dev/null 2>&1
  [[ -f "$d2/.git/hooks/pre-commit" ]] && { log_fail "TEST-607: unselected --uninstall left the pre-commit hook"; ok=0; }
  [[ -f "$d2/.git/hooks/reference-transaction" ]] && { log_fail "TEST-607: unselected --uninstall left the reference-transaction hook"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-607 --uninstall --hooks ref-guard removes only the guard and leaves pre-commit byte-identical; an unselected --uninstall still removes both"
}

# --- TEST-608 (Spec-AC-01) — .ps1 twin, static (mirrors TEST-309) -----------
test_608_ps1_hooks_static() {
  # pre-commit-installer-on-node (D-REHOME run 6): the .ps1 is a launcher of the Node module, so the -Hooks selection is
  # proved by running it under pwsh: `-Hooks index` writes pre-commit only, `-Hooks bogus` exits 2 naming the closed set
  # and writes nothing, and the default selection writes every hook.
  if ! command -v pwsh >/dev/null 2>&1; then
    log_info "TEST-608: pwsh not available on this host -- the .ps1 launcher's -Hooks selection not exercised this run"
    return 0
  fi
  local ok=1 d out rc
  d="$(new_repo t608a)"
  out="$(install_ps1 "$d" -Hooks index 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-608: -Hooks index expected exit 0, got $rc: $out"; ok=0; }
  [[ -f "$d/.git/hooks/pre-commit" ]] || { log_fail "TEST-608: -Hooks index did not write pre-commit"; ok=0; }
  [[ ! -e "$d/.git/hooks/reference-transaction" ]] || { log_fail "TEST-608: -Hooks index also wrote reference-transaction"; ok=0; }
  [[ ! -e "$d/.git/hooks/pre-push" ]] || { log_fail "TEST-608: -Hooks index also wrote pre-push"; ok=0; }

  local d2; d2="$(new_repo t608b)"
  out="$(install_ps1 "$d2" -Hooks bogus 2>&1)"; rc=$?
  [[ $rc -eq 2 ]] || { log_fail "TEST-608: -Hooks bogus expected exit 2, got $rc: $out"; ok=0; }
  grep -qF 'closed set: index, ref-guard, close-gate, all' <<<"$out" \
    || { log_fail "TEST-608: -Hooks bogus does not name the closed set: $out"; ok=0; }
  local f
  for f in pre-commit reference-transaction pre-push; do
    [[ ! -e "$d2/.git/hooks/$f" ]] || { log_fail "TEST-608: -Hooks bogus wrote $f"; ok=0; }
  done

  local d3; d3="$(new_repo t608c)"
  out="$(install_ps1 "$d3" -Hooks ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 0 && -f "$d3/.git/hooks/reference-transaction" && ! -e "$d3/.git/hooks/pre-commit" ]] \
    || { log_fail "TEST-608: -Hooks ref-guard did not write reference-transaction alone (rc=$rc): $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-608 the .ps1 launcher's -Hooks index writes pre-commit only, -Hooks ref-guard the reference-transaction hook only, and -Hooks bogus exits 2 naming the closed set and writing nothing"
}

# --- TEST-609 (Spec-AC-02) — foreign file in an UNSELECTED slot -------------
test_609_unselected_foreign_slot() {
  local ok=1
  local d; d="$(new_repo t609)"
  mkdir -p "$d/.git/hooks"
  printf '#!/bin/sh\necho foreign-reftx\n' > "$d/.git/hooks/reference-transaction"
  local foreign_before; foreign_before="$(cat "$d/.git/hooks/reference-transaction")"

  local out rc
  out="$(install_guard "$d" --hooks index 2>&1)"; rc=$?
  if [[ $rc -ne 0 ]]; then
    log_fail "TEST-609: --hooks index with a foreign guard slot expected exit 0, got $rc: $out"
    ok=0
  fi
  [[ -f "$d/.git/hooks/pre-commit" ]] || { log_fail "TEST-609: --hooks index did not install pre-commit despite the unselected foreign slot"; ok=0; }
  local foreign_after; foreign_after="$(cat "$d/.git/hooks/reference-transaction" 2>/dev/null)"
  if [[ "$foreign_before" != "$foreign_after" ]]; then
    log_fail "TEST-609: the unselected foreign reference-transaction file was modified"; ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-609 a foreign file in an UNSELECTED slot does not stop --hooks index from installing and exiting 0, and the foreign file is byte-identical afterward"
}

# --- TEST-610 (Spec-AC-02) — foreign file in a SELECTED slot ----------------
test_610_selected_foreign_slot_writes_nothing() {
  local ok=1
  local d; d="$(new_repo t610)"
  mkdir -p "$d/.git/hooks"
  printf '#!/bin/sh\necho foreign-reftx\n' > "$d/.git/hooks/reference-transaction"
  local foreign_before; foreign_before="$(cat "$d/.git/hooks/reference-transaction")"

  local out rc
  out="$(install_guard "$d" --hooks all 2>&1)"; rc=$?
  if [[ $rc -eq 0 ]]; then
    log_fail "TEST-610: a foreign file in a SELECTED slot expected non-zero, got 0: $out"; ok=0
  fi
  [[ -f "$d/.git/hooks/pre-commit" ]] && { log_fail "TEST-610: a refused install still wrote the pre-commit hook (must be atomic across the selected set)"; ok=0; }
  local foreign_after; foreign_after="$(cat "$d/.git/hooks/reference-transaction" 2>/dev/null)"
  if [[ "$foreign_before" != "$foreign_after" ]]; then
    log_fail "TEST-610: the SELECTED foreign reference-transaction file was modified"; ok=0
  fi

  # Attestation covers exactly the selected set: an index-only install must
  # succeed even though no reference-transaction hook exists anywhere in this
  # SECOND, clean fixture — if attestation were not scoped to the selection,
  # it would try (and fail) to attest an absent reference-transaction hook.
  local d2; d2="$(new_repo t610b)"
  local out2 rc2
  out2="$(install_guard "$d2" --hooks index 2>&1)"; rc2=$?
  if [[ $rc2 -ne 0 ]]; then
    log_fail "TEST-610: --hooks index on a clean fixture expected exit 0 (attestation must not cover the unselected reference-transaction hook), got $rc2: $out2"
    ok=0
  fi
  [[ -f "$d2/.git/hooks/reference-transaction" ]] && { log_fail "TEST-610: --hooks index on a clean fixture unexpectedly installed the reference-transaction hook"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-610 a foreign file in a SELECTED slot exits non-zero and leaves both slots byte-identical to their pre-run state; an index-only install on a hookless fixture exits 0, proving attestation covers exactly the selected set"
}

# --- TEST-611 (Spec-AC-03) — --print <hook> emits the right body -----------
test_611_print_ref_guard_body() {
  local ok=1
  local d; d="$(new_repo t611)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-611" "$d" || return

  local out rc
  out="$(bash "$INSTALLER" --print ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-611: --print ref-guard expected exit 0, got $rc"; ok=0; }
  local installed; installed="$(cat "$d/.git/hooks/reference-transaction")"
  if [[ "$out" != "$installed" ]]; then
    log_fail "TEST-611: --print ref-guard is not byte-identical to the installed reference-transaction hook"
    ok=0
  fi
  grep -qF "AAI:REF-GUARD" <<<"$out" || { log_fail "TEST-611: --print ref-guard output does not carry the AAI:REF-GUARD marker: $out"; ok=0; }

  local out_index rc_index
  out_index="$(bash "$INSTALLER" --print index 2>&1)"; rc_index=$?
  [[ $rc_index -eq 0 ]] || { log_fail "TEST-611: --print index expected exit 0, got $rc_index"; ok=0; }
  grep -qF "AAI:INDEX-AUTOGEN" <<<"$out_index" || { log_fail "TEST-611: --print index does not carry the AAI:INDEX-AUTOGEN marker"; ok=0; }

  local out_bare rc_bare
  out_bare="$(bash "$INSTALLER" --print 2>&1)"; rc_bare=$?
  [[ $rc_bare -eq 0 ]] || { log_fail "TEST-611: bare --print expected exit 0, got $rc_bare"; ok=0; }
  if [[ "$out_bare" != "$out_index" ]]; then
    log_fail "TEST-611: bare --print does not match --print index byte-for-byte"
    ok=0
  fi

  # None of the three writes anything.
  local d2; d2="$(new_repo t611w)"
  (cd "$d2" && bash "$INSTALLER" --print ref-guard >/dev/null 2>&1)
  (cd "$d2" && bash "$INSTALLER" --print index >/dev/null 2>&1)
  (cd "$d2" && bash "$INSTALLER" --print >/dev/null 2>&1)
  [[ -f "$d2/.git/hooks/pre-commit" ]] && { log_fail "TEST-611: --print installed a pre-commit hook (must be read-only)"; ok=0; }
  [[ -f "$d2/.git/hooks/reference-transaction" ]] && { log_fail "TEST-611: --print installed a reference-transaction hook (must be read-only)"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-611 --print ref-guard is byte-identical to the installed AAI:REF-GUARD hook; --print index and bare --print emit the index body; none of the three writes anything"
}

# --- TEST-612 (Spec-AC-03) — the foreign refusal names a REAL command ------
test_612_foreign_reftx_names_a_real_command() {
  local ok=1
  local d; d="$(new_repo t612)"
  mkdir -p "$d/.git/hooks"
  printf '#!/bin/sh\necho foreign-reftx\n' > "$d/.git/hooks/reference-transaction"

  local out rc
  out="$(install_guard "$d" 2>&1)"; rc=$?
  [[ $rc -ne 0 ]] || { log_fail "TEST-612: foreign reference-transaction slot expected a refusal, got exit 0"; ok=0; }
  if ! grep -qF "install-pre-commit-hook.sh --print ref-guard" <<<"$out"; then
    log_fail "TEST-612: the foreign reference-transaction refusal does not name install-pre-commit-hook.sh --print ref-guard: $out"
    ok=0
  fi

  local out2 rc2
  out2="$(bash "$INSTALLER" --print ref-guard 2>&1)"; rc2=$?
  [[ $rc2 -eq 0 ]] || { log_fail "TEST-612: the named command --print ref-guard expected exit 0, got $rc2"; ok=0; }
  grep -qF "AAI:REF-GUARD" <<<"$out2" || { log_fail "TEST-612: the named command's output does not carry the AAI:REF-GUARD marker"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-612 the foreign reference-transaction refusal names install-pre-commit-hook.sh --print ref-guard, and running that exact command exits 0 emitting the AAI:REF-GUARD body"
}

# --- TEST-613 (Spec-AC-04) — a fresh ref-guard install discloses its effect -
test_613_install_discloses_ref_guard() {
  local ok=1
  local d; d="$(new_repo t613)"
  local out
  out="$(install_guard "$d" --hooks ref-guard 2>&1)"
  grep -qF "refs/heads/main" <<<"$out" || { log_fail "TEST-613: fresh ref-guard install does not name refs/heads/main: $out"; ok=0; }
  grep -qF "AAI_GIT_WRITE=1" <<<"$out" || { log_fail "TEST-613: fresh ref-guard install does not name AAI_GIT_WRITE=1: $out"; ok=0; }
  grep -qF -- "--decline-ref-guard" <<<"$out" || { log_fail "TEST-613: fresh ref-guard install does not name the --decline-ref-guard command: $out"; ok=0; }

  local d2; d2="$(new_repo t613idx)"
  local out2
  out2="$(install_guard "$d2" --hooks index 2>&1)"
  if grep -qF "refs/heads/main" <<<"$out2" || grep -qF "AAI_GIT_WRITE=1" <<<"$out2" || grep -qF -- "--decline-ref-guard" <<<"$out2"; then
    log_fail "TEST-613: an index-only install printed ref-guard disclosure text: $out2"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-613 a fresh ref-guard install discloses refs/heads/main, AAI_GIT_WRITE=1 and the --decline-ref-guard command; an index-only install prints none of them"
}

# --- TEST-614 (Spec-AC-04) — --help documents the new surface --------------
test_614_help_documents_the_new_surface() {
  local ok=1
  local out
  out="$(bash "$INSTALLER" --help 2>&1)"
  grep -qF -- "--hooks" <<<"$out" || { log_fail "TEST-614: --help does not mention --hooks"; ok=0; }
  # shipped-guards-have-no-downstream-trigger D7: the closed set gained close-gate
  # and --print gained guard-checks|pre-push; both pins moved with it.
  grep -qF "index, ref-guard, close-gate, all" <<<"$out" || { log_fail "TEST-614: --help does not name the closed set index, ref-guard, close-gate, all"; ok=0; }
  grep -qF -- "--print [index|ref-guard|guard-checks|pre-push]" <<<"$out" || { log_fail "TEST-614: --help does not document --print with a hook argument"; ok=0; }
  grep -qF -- "--decline-ref-guard" <<<"$out" || { log_fail "TEST-614: --help does not mention --decline-ref-guard"; ok=0; }
  grep -qF -- "--arm-ref-guard" <<<"$out" || { log_fail "TEST-614: --help does not mention --arm-ref-guard"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-614 --help names --hooks with its closed set, --print with a hook argument, --decline-ref-guard and --arm-ref-guard"
}

# --- TEST-615 (Spec-AC-05) — --decline-ref-guard writes one committed line -
test_615_decline_writes_one_line() {
  local ok=1
  local d; d="$(new_repo t615)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-615" "$d" || return

  local out rc
  out="$(install_guard "$d" --decline-ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-615: --decline-ref-guard expected exit 0, got $rc: $out"; ok=0; }
  [[ -f "$d/.git/hooks/reference-transaction" ]] && { log_fail "TEST-615: --decline-ref-guard left the guard installed"; ok=0; }
  local cfg="$d/docs/ai/docs-audit.yaml"
  [[ -f "$cfg" ]] || { log_fail "TEST-615: --decline-ref-guard did not create $cfg"; ok=0; }
  grep -qE '^ref_guard: declined$' "$cfg" || { log_fail "TEST-615: $cfg does not carry a column-0 ref_guard: declined line: $(cat "$cfg" 2>/dev/null)"; ok=0; }

  local before; before="$(cat "$cfg")"
  local out2 rc2
  out2="$(install_guard "$d" --decline-ref-guard 2>&1)"; rc2=$?
  [[ $rc2 -eq 0 ]] || { log_fail "TEST-615: second --decline-ref-guard run expected exit 0, got $rc2: $out2"; ok=0; }
  local after; after="$(cat "$cfg")"
  [[ "$before" == "$after" ]] || { log_fail "TEST-615: second --decline-ref-guard run changed $cfg bytes"; ok=0; }
  local count; count="$(grep -c '^ref_guard:' "$cfg")"
  [[ "$count" -eq 1 ]] || { log_fail "TEST-615: $cfg carries $count ref_guard: lines, want 1"; ok=0; }

  # Absent-file case: a fresh repo with no docs-audit.yaml at all.
  local d3; d3="$(new_repo t615fresh)"
  install_guard "$d3" --decline-ref-guard >/dev/null 2>&1
  [[ -f "$d3/docs/ai/docs-audit.yaml" ]] || { log_fail "TEST-615: --decline-ref-guard on an absent config did not create one"; ok=0; }
  grep -qE '^ref_guard: declined$' "$d3/docs/ai/docs-audit.yaml" \
    || { log_fail "TEST-615: freshly created config does not carry ref_guard: declined"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-615 --decline-ref-guard writes a column-0 ref_guard: declined into docs/ai/docs-audit.yaml (creating it when absent), removes an AAI-managed guard, exits 0, and is idempotent (byte-identical second run, exactly one key line)"
}

# --- TEST-616 (Spec-AC-05) — decline refuses a foreign hook; arm reverses --
test_616_decline_respects_a_foreign_hook() {
  local ok=1
  local d; d="$(new_repo t616)"
  mkdir -p "$d/.git/hooks"
  printf '#!/bin/sh\necho foreign-reftx\n' > "$d/.git/hooks/reference-transaction"
  local foreign_before; foreign_before="$(cat "$d/.git/hooks/reference-transaction")"

  local out rc
  out="$(install_guard "$d" --decline-ref-guard 2>&1)"; rc=$?
  [[ $rc -ne 0 ]] || { log_fail "TEST-616: --decline-ref-guard against a foreign hook expected non-zero, got 0: $out"; ok=0; }
  local foreign_after; foreign_after="$(cat "$d/.git/hooks/reference-transaction" 2>/dev/null)"
  [[ "$foreign_before" == "$foreign_after" ]] || { log_fail "TEST-616: the foreign reference-transaction file was modified"; ok=0; }
  local cfg="$d/docs/ai/docs-audit.yaml"
  [[ -f "$cfg" ]] && { log_fail "TEST-616: --decline-ref-guard wrote $cfg despite refusing"; ok=0; }

  # --arm-ref-guard after a real decline restores armed + the guard, one line.
  local d2; d2="$(new_repo t616arm)"
  install_guard "$d2" >/dev/null 2>&1
  require_guard_installed "TEST-616 (setup)" "$d2" || return
  install_guard "$d2" --decline-ref-guard >/dev/null 2>&1
  [[ -f "$d2/.git/hooks/reference-transaction" ]] && { log_fail "TEST-616: setup decline did not remove the guard"; ok=0; }
  local out2 rc2
  out2="$(install_guard "$d2" --arm-ref-guard 2>&1)"; rc2=$?
  [[ $rc2 -eq 0 ]] || { log_fail "TEST-616: --arm-ref-guard expected exit 0, got $rc2: $out2"; ok=0; }
  require_guard_installed "TEST-616 (armed)" "$d2" || return
  local cfg2="$d2/docs/ai/docs-audit.yaml"
  grep -qE '^ref_guard: armed$' "$cfg2" || { log_fail "TEST-616: $cfg2 does not carry ref_guard: armed after --arm-ref-guard"; ok=0; }
  local count2; count2="$(grep -c '^ref_guard:' "$cfg2")"
  [[ "$count2" -eq 1 ]] || { log_fail "TEST-616: $cfg2 carries $count2 ref_guard: lines after arm, want 1"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-616 --decline-ref-guard refuses a foreign reference-transaction hook (exit non-zero, foreign file byte-identical, no config written); --arm-ref-guard after a decline restores armed plus the guard with exactly one ref_guard line"
}

# --- TEST-617 (Spec-AC-06) — readRefGuardPolicy fails CLOSED ---------------
test_617_policy_reader_fails_closed() {
  local ok=1
  local lib="$PROJECT_ROOT/.aai/scripts/lib/guard-config.mjs"
  [[ -f "$lib" ]] || { log_fail "TEST-617: missing $lib"; return; }

  local d; d="$TMP_ROOT/t617"
  mkdir -p "$d"

  reader_verdict_617() {  # $1 dir -> stdout policy, stderr warnings on fd passed by caller
    (cd "$PROJECT_ROOT" && node --input-type=module -e '
      import { readRefGuardPolicy } from "./.aai/scripts/lib/guard-config.mjs";
      console.log(readRefGuardPolicy(process.argv[1]));
    ' "$1")
  }

  # absent file
  rm -rf "$d"; mkdir -p "$d"
  [[ "$(reader_verdict_617 "$d" 2>/dev/null)" == "armed" ]] || { log_fail "TEST-617: absent file did not read as armed"; ok=0; }

  # absent key
  printf 'legacy_until_date: 2026-06-12\n' > "$d/docs-audit.yaml"
  [[ "$(reader_verdict_617 "$d" 2>/dev/null)" == "armed" ]] || { log_fail "TEST-617: absent key did not read as armed"; ok=0; }

  # indented key
  printf '  ref_guard: declined\n' > "$d/docs-audit.yaml"
  [[ "$(reader_verdict_617 "$d" 2>/dev/null)" == "armed" ]] || { log_fail "TEST-617: an indented key was read as declined"; ok=0; }

  # commented key
  printf '# ref_guard: declined\n' > "$d/docs-audit.yaml"
  [[ "$(reader_verdict_617 "$d" 2>/dev/null)" == "armed" ]] || { log_fail "TEST-617: a commented-out key was read as declined"; ok=0; }

  # invalid value ('decline', not 'declined'), named on stderr
  printf 'ref_guard: decline\n' > "$d/docs-audit.yaml"
  local out617 err617
  out617="$(reader_verdict_617 "$d" 2>"$TMP_ROOT/t617.stderr")"
  err617="$(cat "$TMP_ROOT/t617.stderr")"
  [[ "$out617" == "armed" ]] || { log_fail "TEST-617: the invalid value 'decline' was not read as armed"; ok=0; }
  grep -qF "decline" <<<"$err617" || { log_fail "TEST-617: the invalid value was not named on stderr: $err617"; ok=0; }

  # valid: column-0 declined
  printf 'ref_guard: declined\n' > "$d/docs-audit.yaml"
  [[ "$(reader_verdict_617 "$d" 2>/dev/null)" == "declined" ]] || { log_fail "TEST-617: a column-0 ref_guard: declined line was not read as declined"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-617 readRefGuardPolicy returns armed for an absent file, an absent key, an indented key, a commented key and the invalid value 'decline' (naming it on stderr), and declined only for a column-0 ref_guard: declined"
}

# --- TEST-621 (Spec-AC-08) — SKILL_UPDATE step 4 names both hooks ----------
test_621_update_prompt_names_both_hooks() {
  local ok=1
  [[ -f "$UPDATE_PROMPT" ]] || { log_fail "TEST-621: missing $UPDATE_PROMPT"; return; }

  grep -qF "AAI:REF-GUARD" "$UPDATE_PROMPT" || { log_fail "TEST-621: step 4 does not name AAI:REF-GUARD"; ok=0; }
  grep -qF "refs/heads/main" "$UPDATE_PROMPT" || { log_fail "TEST-621: step 4 does not name refs/heads/main"; ok=0; }
  grep -qF "AAI_GIT_WRITE=1" "$UPDATE_PROMPT" || { log_fail "TEST-621: step 4 does not name AAI_GIT_WRITE=1"; ok=0; }
  grep -qF -- "--decline-ref-guard" "$UPDATE_PROMPT" || { log_fail "TEST-621: step 4 does not name the --decline-ref-guard command"; ok=0; }

  # fact 4: the inaccurate contract is the sentence scoping the installer's
  # safety property to the pre-commit hook alone -- it must be gone, replaced
  # by wording that covers both hooks.
  if grep -qF "refuses to overwrite a foreign pre-commit hook" "$UPDATE_PROMPT"; then
    log_fail "TEST-621: step 4 still carries the pre-commit-only safety sentence verbatim"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-621 SKILL_UPDATE step 4 names AAI:REF-GUARD, refs/heads/main, AAI_GIT_WRITE=1 and --decline-ref-guard, and no longer states the pre-commit-only safety sentence" \
    || log_fail "TEST-621 SKILL_UPDATE step 4 names both hooks"
}

# --- TEST-631 (Spec-AC-05, Amendment 1) — .ps1 declares the decline/arm
# surface and dispatches it before the -Hooks flow (static parse, mirroring
# TEST-608/624/627's discipline: the Windows CI leg is the only real
# behavioural check on this twin; this suite verified the SAME assertions
# behaviourally via a local pwsh 7.6.3 run, per the TDD run's own report). --
test_631_ps1_decline_arm_params_static() {
  # pre-commit-installer-on-node (D-REHOME run 6): proved by behaviour through the .ps1 launcher under pwsh.
  if ! command -v pwsh >/dev/null 2>&1; then
    log_info "TEST-631: pwsh not available on this host -- the .ps1 launcher's decline/arm surface not exercised this run"
    return 0
  fi
  local ok=1 d out rc
  d="$(new_repo t631)"
  install_ps1 "$d" >/dev/null 2>&1
  require_guard_installed "TEST-631 (setup)" "$d" || return
  out="$(install_ps1 "$d" -DeclineRefGuard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-631: -DeclineRefGuard expected exit 0, got $rc: $out"; ok=0; }
  [[ ! -e "$d/.git/hooks/reference-transaction" ]] || { log_fail "TEST-631: -DeclineRefGuard left the guard installed"; ok=0; }
  /usr/bin/grep -qE '^ref_guard: declined$' "$d/docs/ai/docs-audit.yaml" 2>/dev/null || { log_fail "TEST-631: -DeclineRefGuard did not record declined"; ok=0; }
  out="$(install_ps1 "$d" -ArmRefGuard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-631: -ArmRefGuard expected exit 0, got $rc: $out"; ok=0; }
  [[ -f "$d/.git/hooks/reference-transaction" ]] || { log_fail "TEST-631: -ArmRefGuard did not install the guard"; ok=0; }
  /usr/bin/grep -qE '^ref_guard: armed$' "$d/docs/ai/docs-audit.yaml" 2>/dev/null || { log_fail "TEST-631: -ArmRefGuard did not record armed"; ok=0; }
  # the contradiction exits 2 naming it, and changes nothing
  local before after
  before="$(manifest_of "$d")"
  out="$(install_ps1 "$d" -DeclineRefGuard -ArmRefGuard 2>&1)"; rc=$?
  after="$(manifest_of "$d")"
  [[ $rc -eq 2 ]] || { log_fail "TEST-631: -DeclineRefGuard -ArmRefGuard expected exit 2, got $rc: $out"; ok=0; }
  grep -qF 'contradictory' <<<"$out" || { log_fail "TEST-631: the contradiction refusal does not name it: $out"; ok=0; }
  [[ "$before" == "$after" ]] || { log_fail "TEST-631: the contradiction changed the repository"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-631 the .ps1 launcher's -DeclineRefGuard and -ArmRefGuard each exit 0 and record their policy, and both together exit 2 naming the contradiction and changing nothing" \
    || log_fail "TEST-631 .ps1 decline/arm"
}

# --- TEST-632 (Spec-AC-06, Amendment 1) — .ps1's reader fails CLOSED over
# the SAME key the .sh twin reads/writes (static parse) --------------------
test_632_ps1_policy_reader_fails_closed_static() {
  local ok=1
  # pre-commit-installer-on-node (D-REHOME run 6): both installers are the one Node module, which imports the shared
  # reader and holds no ref_guard regex of its own; the reader's fail-closed cases are exercised through it.
  grep -qF 'readRefGuardPolicy' "$INSTALLER_MJS" \
    || { log_fail "TEST-632: the installer module does not import readRefGuardPolicy"; ok=0; }
  if /usr/bin/grep -qE '\^ref_guard|ref_guard:\\s|ref_guard:\[' "$INSTALLER_MJS"; then
    log_fail "TEST-632: the installer module holds a ref_guard regex of its own"; ok=0
  fi
  grep -qF 'writeRefGuardPolicy' "$INSTALLER_MJS" \
    || { log_fail "TEST-632: the installer module does not write the key through writeRefGuardPolicy"; ok=0; }
  # the key one config serves on either platform: the shared writer spells the column-0 literal
  grep -qF 'ref_guard: ${value}' "$PROJECT_ROOT/.aai/scripts/lib/guard-config.mjs" \
    || { log_fail "TEST-632: guard-config's writer no longer spells the key 'ref_guard: <value>'"; ok=0; }

  local verdict
  verdict="$(GC="$PROJECT_ROOT/.aai/scripts/lib/guard-config.mjs" node --input-type=module -e '
    import fs from "node:fs";
    import os from "node:os";
    import path from "node:path";
    const { readRefGuardPolicy } = await import(process.env.GC);
    const root = fs.mkdtempSync(path.join(os.tmpdir(), "aai-t632."));
    const bad = [];
    try {
      const read = (text) => {
        const d = fs.mkdtempSync(path.join(root, "c."));
        if (text !== null) fs.writeFileSync(path.join(d, "docs-audit.yaml"), text);
        return readRefGuardPolicy(d, { warn: () => {} });
      };
      const cases = [
        ["an absent file", null, "armed"], ["an empty file", "", "armed"], ["declined at column 0", "ref_guard: declined\n", "declined"],
        ["an indented key", "  ref_guard: declined\n", "armed"], ["a commented key", "# ref_guard: declined\n", "armed"],
        ["a typo value", "ref_guard: decline\n", "armed"], ["a mixed-case value", "ref_guard: Declined\n", "armed"],
        ["the key inside another key", "x_ref_guard: declined\n", "armed"], ["no key at all", "close_gate: enforce\n", "armed"],
      ];
      for (const [what, text, want] of cases) { const got = read(text); if (got !== want) bad.push(what + " read " + got + ", want " + want); }
    } finally { fs.rmSync(root, { recursive: true, force: true }); }
    process.stdout.write(bad.length ? bad.join("; ") : "ok");
  ' 2>&1)" || verdict="the reader probe failed: $verdict"
  [[ "$verdict" == ok ]] || { log_fail "TEST-632: the fail-closed reader: $verdict"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-632 the installer module imports readRefGuardPolicy and writeRefGuardPolicy and holds no ref_guard regex of its own; the shared reader returns armed for an absent file and for every line that is not column-0 declined, and declined only for that" \
    || log_fail "TEST-632 policy reader fails closed"
}

# --- TEST-633 (Amendment 1 hazard) — the foreign-reftx refusal text lives
# in exactly ONE place in the .ps1, never a second literal copy a recorded
# mutation could miss (the fu-duplicate-message-collides-mutation class) ---
test_633_ps1_foreign_refusal_shared_helper() {
  local ok=1
  # pre-commit-installer-on-node (D-REHOME run 6): the foreign reference-transaction refusal sentence lives in exactly one
  # place of the Node module (never a second literal copy a recorded mutation could miss, the
  # fu-duplicate-message-collides-mutation class), and both entry points still print it.
  local n
  n="$(/usr/bin/grep -cF "ERROR: \${repo.paths['ref-guard']} already exists and is not AAI-managed" "$INSTALLER_MJS" || true)"
  if [[ "$n" != "1" ]]; then
    log_fail "TEST-633: the module carries $n literal copies of the reference-transaction refusal sentence (want exactly 1)"
    ok=0
  fi
  local d; d="$(new_repo t633)"
  mkdir -p "$d/.git/hooks"
  printf '#!/bin/sh\necho foreign-reftx\n' > "$d/.git/hooks/reference-transaction"
  local before; before="$(cat "$d/.git/hooks/reference-transaction")"
  local out rc
  out="$(install_module "$d" 2>&1)"; rc=$?
  [[ $rc -eq 1 ]] || { log_fail "TEST-633: a plain install over a foreign reference-transaction expected exit 1, got $rc: $out"; ok=0; }
  grep -qF ".git/hooks/reference-transaction already exists and is not AAI-managed" <<<"$out" \
    || { log_fail "TEST-633: the plain install does not name the foreign hook: $out"; ok=0; }
  out="$(install_module "$d" --decline-ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 1 ]] || { log_fail "TEST-633: --decline-ref-guard over a foreign reference-transaction expected exit 1, got $rc: $out"; ok=0; }
  grep -qF ".git/hooks/reference-transaction already exists and is not AAI-managed" <<<"$out" \
    || { log_fail "TEST-633: the decline path does not name the foreign hook: $out"; ok=0; }
  [[ "$(cat "$d/.git/hooks/reference-transaction")" == "$before" ]] || { log_fail "TEST-633: the foreign hook was modified"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-633 the foreign-reftx refusal sentence lives once in the module and both the plain install and the decline path refuse a foreign hook by name without touching it" \
    || log_fail "TEST-633 foreign refusal"
}

# --- TEST-634 (Spec-AC-05, validation round 1 B1) — write_ref_guard_policy's
# replace ACTION agrees with its own GATE on a CRLF docs-audit.yaml. Before
# the fix, grep's [[:space:]] gate matched a CRLF line the awk's [ \t] action
# could not, so the gate said "replaceable key present", the awk replaced
# nothing, and the run fell through to a loud read-back failure -- but only
# AFTER decline_ref_guard had already removed the guard (TEST-635 covers that
# half). Both directions here: decline on an armed CRLF config, arm on a
# declined CRLF config -----------------------------------------------------
test_634_decline_arm_crlf_write() {
  local ok=1
  local d; d="$(new_repo t634)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-634 (setup)" "$d" || return
  local cfg="$d/docs/ai/docs-audit.yaml"
  mkdir -p "$(dirname "$cfg")"
  printf 'close_gate: enforce\r\nref_guard: armed\r\n' > "$cfg"

  local out rc
  out="$(install_guard "$d" --decline-ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-634: --decline-ref-guard on a CRLF config expected exit 0, got $rc: $out"; ok=0; }
  [[ -f "$d/.git/hooks/reference-transaction" ]] && { log_fail "TEST-634: --decline-ref-guard on a CRLF config left the guard installed"; ok=0; }
  /usr/bin/grep -qE '^ref_guard:[[:space:]]*declined([[:space:]]|$)' "$cfg" \
    || { log_fail "TEST-634: CRLF config does not read back as declined: $(od -c "$cfg" 2>/dev/null)"; ok=0; }
  local count; count="$(/usr/bin/grep -c '^ref_guard:' "$cfg")"
  [[ "$count" -eq 1 ]] || { log_fail "TEST-634: CRLF config carries $count ref_guard: lines after decline, want 1"; ok=0; }
  grep -qF 'close_gate: enforce' "$cfg" \
    || { log_fail "TEST-634: decline on a CRLF config disturbed the unrelated close_gate line"; ok=0; }

  # Mirror: --arm-ref-guard on a CRLF config declaring declined.
  local d2; d2="$(new_repo t634arm)"
  local cfg2="$d2/docs/ai/docs-audit.yaml"
  mkdir -p "$(dirname "$cfg2")"
  printf 'ref_guard: declined\r\n' > "$cfg2"
  local out2 rc2
  out2="$(install_guard "$d2" --arm-ref-guard 2>&1)"; rc2=$?
  [[ $rc2 -eq 0 ]] || { log_fail "TEST-634: --arm-ref-guard on a CRLF config expected exit 0, got $rc2: $out2"; ok=0; }
  require_guard_installed "TEST-634 (armed)" "$d2" || return
  /usr/bin/grep -qE '^ref_guard:[[:space:]]*armed([[:space:]]|$)' "$cfg2" \
    || { log_fail "TEST-634: CRLF config does not read back as armed after --arm-ref-guard"; ok=0; }
  local count2; count2="$(/usr/bin/grep -c '^ref_guard:' "$cfg2")"
  [[ "$count2" -eq 1 ]] || { log_fail "TEST-634: CRLF config carries $count2 ref_guard: lines after arm, want 1"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-634 write_ref_guard_policy's replace action agrees with its own gate on a CRLF docs-audit.yaml: --decline-ref-guard and --arm-ref-guard both exit 0 and leave exactly one correctly-valued column-0 ref_guard line" \
    || log_fail "TEST-634 CRLF decline/arm write"
}

# --- TEST-635 (Spec-AC-05, validation round 1 B1b) — decline_ref_guard
# writes the declaration BEFORE removing the guard, so a write failure
# (unwritable config -- reproduced with chmod 444, taking the APPEND branch
# since no ref_guard key exists yet) leaves the guard installed and armed
# rather than a disarmed repo with no record of the decline ----------------
test_635_decline_orders_write_before_removal() {
  local ok=1
  local d; d="$(new_repo t635)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-635 (setup)" "$d" || return
  local cfg="$d/docs/ai/docs-audit.yaml"
  mkdir -p "$(dirname "$cfg")"
  printf 'close_gate: enforce\n' > "$cfg"
  chmod 444 "$cfg"

  local out rc
  out="$(install_guard "$d" --decline-ref-guard 2>&1)"; rc=$?
  chmod 644 "$cfg"
  [[ $rc -ne 0 ]] || { log_fail "TEST-635: --decline-ref-guard against an unwritable config expected non-zero, got 0: $out"; ok=0; }
  [[ -f "$d/.git/hooks/reference-transaction" ]] \
    || { log_fail "TEST-635: a failed decline write left the guard removed (disarmed with no record) -- $out"; ok=0; }
  /usr/bin/grep -qE '^ref_guard:[[:space:]]*declined([[:space:]]|$)' "$cfg" \
    && { log_fail "TEST-635: the config claims declined despite the write failing"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-635 --decline-ref-guard writes the declaration BEFORE removing the guard, so a write failure leaves the guard installed and armed rather than disarmed with no record" \
    || log_fail "TEST-635 decline write-before-removal ordering"
}

# --- TEST-636 (Spec-AC-05, validation round 1 N1) — a plain, no-flag
# re-install (the exact shape /aai-update's SKILL_UPDATE step 4 runs on every
# successful sync) honours a declared decline instead of silently re-arming
# it; --force and --arm-ref-guard are the two explicit overrides -----------
test_636_plain_reinstall_honours_decline() {
  local ok=1
  local d; d="$(new_repo t636)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-636 (setup)" "$d" || return
  install_guard "$d" --decline-ref-guard >/dev/null 2>&1
  [[ -f "$d/.git/hooks/reference-transaction" ]] && { log_fail "TEST-636: setup decline did not remove the guard"; ok=0; }

  local out rc
  out="$(install_guard "$d" 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-636: a plain no-flag re-install after a decline expected exit 0, got $rc: $out"; ok=0; }
  [[ -f "$d/.git/hooks/reference-transaction" ]] \
    && { log_fail "TEST-636: a plain, no-flag re-install silently re-armed a declared decline"; ok=0; }
  grep -qiF 'declined' <<<"$out" || { log_fail "TEST-636: the skip was not disclosed on stdout: $out"; ok=0; }
  local cfg="$d/docs/ai/docs-audit.yaml"
  /usr/bin/grep -qE '^ref_guard:[[:space:]]*declined([[:space:]]|$)' "$cfg" \
    || { log_fail "TEST-636: the declaration was disturbed by the skip"; ok=0; }

  # --force overrides the decline.
  local out2 rc2
  out2="$(install_guard "$d" --force 2>&1)"; rc2=$?
  [[ $rc2 -eq 0 ]] || { log_fail "TEST-636: --force after a decline expected exit 0, got $rc2: $out2"; ok=0; }
  require_guard_installed "TEST-636 (--force override)" "$d" || return

  # --arm-ref-guard overrides the decline too (a separate dispatch above the
  # whole --hooks flow that never consults the policy at all -- re-decline
  # first so this arm is genuinely exercised, not just inherited state).
  install_guard "$d" --decline-ref-guard >/dev/null 2>&1
  local out3 rc3
  out3="$(install_guard "$d" --arm-ref-guard 2>&1)"; rc3=$?
  [[ $rc3 -eq 0 ]] || { log_fail "TEST-636: --arm-ref-guard after a decline expected exit 0, got $rc3: $out3"; ok=0; }
  require_guard_installed "TEST-636 (--arm-ref-guard override)" "$d" || return

  [[ $ok -eq 1 ]] && log_pass "TEST-636 a plain, no-flag re-install honours a declared decline (skips the ref-guard hook, discloses why on stdout, leaves the declaration untouched); --force and --arm-ref-guard both override it" \
    || log_fail "TEST-636 plain reinstall honours decline"
}

# --- TEST-637 (Spec-AC-05, validation round 1 N1; second assertion re-cut
# validation round 2 NB2) — the .ps1 twin of TEST-636 (static parse,
# mirroring TEST-608/624/627/631-633's discipline: the Windows CI leg is the
# only real behavioural check on this twin; round 2 verified the SAME
# assertion behaviourally by hand on pwsh 7.6.3) ---------------------------
test_637_ps1_plain_reinstall_honours_decline_static() {
  # pre-commit-installer-on-node (D-REHOME run 6): the .ps1 twin of TEST-636 by behaviour through the launcher under pwsh.
  if ! command -v pwsh >/dev/null 2>&1; then
    log_info "TEST-637: pwsh not available on this host -- the .ps1 launcher's honouring of a declined policy not exercised this run"
    return 0
  fi
  local ok=1 d out rc
  d="$(new_repo t637)"
  mkdir -p "$d/docs/ai"
  printf 'ref_guard: declined\n' > "$d/docs/ai/docs-audit.yaml"
  out="$(install_ps1 "$d" 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-637: a plain .ps1 run on a declined config expected exit 0, got $rc: $out"; ok=0; }
  [[ -f "$d/.git/hooks/pre-commit" ]] || { log_fail "TEST-637: the plain run did not install the other hooks"; ok=0; }
  [[ ! -e "$d/.git/hooks/reference-transaction" ]] || { log_fail "TEST-637: a plain .ps1 run installed the guard despite a declared decline"; ok=0; }
  grep -qF 'ref_guard: declined' <<<"$out" || { log_fail "TEST-637: the skip is not disclosed on stdout: $out"; ok=0; }
  [[ "$(cat "$d/docs/ai/docs-audit.yaml")" == 'ref_guard: declined' ]] || { log_fail "TEST-637: the plain run touched the declaration"; ok=0; }
  # -Force overrides for the run only
  out="$(install_ps1 "$d" -Force 2>&1)"; rc=$?
  [[ $rc -eq 0 && -f "$d/.git/hooks/reference-transaction" ]] || { log_fail "TEST-637: -Force did not install the guard over a declared decline (rc=$rc): $out"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-637 a plain .ps1 launcher run skips the ref-guard hook when the declared policy is declined, discloses it and leaves the declaration; -Force installs it for the run" \
    || log_fail "TEST-637 .ps1 plain reinstall honours decline"
}

# --- TEST-638 (Spec-AC-01, validation round 1 N2) — --hooks '' is rejected
# by BOTH twins (exit 2, nothing installed); the .sh used to accept it (the
# csv loop never iterates on an empty string, so both selection booleans
# stayed 0 and the run exited 0 having installed nothing) while the .ps1
# already rejected it (its foreach over -split ',' yields one empty token,
# which hits the same closed-set default branch as any unknown value) ------
test_638_hooks_empty_rejected() {
  local ok=1
  local d; d="$(new_repo t638)"

  local out rc
  out="$(install_guard "$d" --hooks "" 2>&1)"; rc=$?
  [[ $rc -eq 2 ]] || { log_fail "TEST-638: --hooks '' expected exit 2, got $rc: $out"; ok=0; }
  [[ -f "$d/.git/hooks/reference-transaction" ]] && { log_fail "TEST-638: --hooks '' installed a guard despite rejecting"; ok=0; }
  [[ -f "$d/.git/hooks/pre-commit" ]] && { log_fail "TEST-638: --hooks '' installed the index hook despite rejecting"; ok=0; }

  if command -v pwsh >/dev/null 2>&1 && [[ -f "$INSTALLER_PS1" ]]; then
    local d2; d2="$(new_repo t638ps1)"
    local out2 rc2
    out2="$(cd "$d2" && aai_git_scrubbed pwsh -NoProfile -File "$INSTALLER_PS1" -Hooks "" 2>&1)"; rc2=$?
    [[ $rc2 -eq 2 ]] || { log_fail "TEST-638: .ps1 -Hooks '' expected exit 2, got $rc2: $out2"; ok=0; }
  else
    log_info "TEST-638: pwsh not available on this host -- .ps1 twin's -Hooks '' behaviour not re-verified this run (its rejection is pinned statically by TEST-608's closed-set assertion)"
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-638 --hooks '' is rejected by the .sh (exit 2, nothing installed), matching the .ps1 twin's -Hooks '' rejection" \
    || log_fail "TEST-638 --hooks '' rejected"
}

# --- TEST-639 (Spec-AC-09, validation round 1 N3) — MODEL_ROUTING.yaml's
# UPGRADING note cites Amendment 2 (the owner's 2026-09-24 re-disposition of
# Spec-AC-09), not Amendment 1 (which bound the decline surface to the .ps1
# twin and has nothing to do with the routing table) ------------------------
test_639_model_routing_note_cites_amendment_2() {
  local ok=1
  [[ -f "$MODEL_ROUTING" ]] || { log_fail "TEST-639: missing $MODEL_ROUTING"; return; }

  grep -qF 'spec-update-installs-ref-guard-undisclosed Amendment 2' "$MODEL_ROUTING" \
    || { log_fail "TEST-639: UPGRADING note does not cite Amendment 2"; ok=0; }
  grep -qF 'spec-update-installs-ref-guard-undisclosed Amendment 1)' "$MODEL_ROUTING" \
    && { log_fail "TEST-639: UPGRADING note still cites Amendment 1"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-639 MODEL_ROUTING.yaml's UPGRADING note cites Amendment 2 (Spec-AC-09's owner re-disposition), not Amendment 1 (the decline-surface twin binding)" \
    || log_fail "TEST-639 MODEL_ROUTING amendment citation"
}

# --- TEST-640 (Spec-AC-05, validation round 2 B2) — --arm-ref-guard and
# --decline-ref-guard each CORRECT a pre-existing out-of-vocabulary
# `ref_guard:` value in place, rather than appending a second line behind
# it. Before this fix, write_ref_guard_policy's replace GATE recognised only
# an existing armed|declined line, so a config already carrying a typo fell
# to the APPEND branch: --arm-ref-guard then violated Spec-AC-05's "leaving
# exactly one ref_guard: line" outright (grep -c == 2), and in the decline
# direction the canonical JS reader (first-occurrence-wins) kept reading the
# STALE first line while this file's own shell mirror found the freshly
# appended second one — a disagreement that, because the plain-install skip
# (TEST-636) consults that same mirror, reached a consumer as a silent,
# permanent disarm: ISSUE-0083's complaint, restored through a success path.
# Both directions here, both readers checked after each, and the plain
# re-install property re-proven on the corrected file ----------------------
test_640_decline_arm_corrects_stray_value() {
  local ok=1

  # --arm-ref-guard direction (validation's Reproduction A).
  local d; d="$(new_repo t640arm)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-640 (arm setup)" "$d" || return
  local cfg="$d/docs/ai/docs-audit.yaml"
  mkdir -p "$(dirname "$cfg")"
  printf 'ref_guard: bogus\n' > "$cfg"

  local out rc
  out="$(install_guard "$d" --arm-ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-640: --arm-ref-guard on a pre-existing invalid value expected exit 0, got $rc: $out"; ok=0; }
  local count; count="$(/usr/bin/grep -c '^ref_guard:' "$cfg")"
  [[ "$count" -eq 1 ]] || { log_fail "TEST-640: $cfg carries $count ref_guard: lines after arming a typoed value, want 1"; ok=0; }
  /usr/bin/grep -qE '^ref_guard: armed$' "$cfg" \
    || { log_fail "TEST-640: $cfg does not read back as armed after correcting a typo: $(cat "$cfg" 2>/dev/null)"; ok=0; }
  local js_arm; js_arm="$(cd "$PROJECT_ROOT" && node --input-type=module -e '
    import { readRefGuardPolicy } from "./.aai/scripts/lib/guard-config.mjs";
    console.log(readRefGuardPolicy(process.argv[1]));
  ' "$d/docs/ai" 2>/dev/null)"
  [[ "$js_arm" == "armed" ]] || { log_fail "TEST-640: readRefGuardPolicy disagrees after arm-correcting a typo: got '$js_arm', want armed"; ok=0; }

  # --decline-ref-guard direction (validation's Reproduction B): the sharper
  # half, because the plain-install skip trusts the SHELL mirror, not the JS
  # reader — both must land on the same value for the guard to stay
  # recoverable by a plain run.
  local d2; d2="$(new_repo t640decline)"
  local cfg2="$d2/docs/ai/docs-audit.yaml"
  mkdir -p "$(dirname "$cfg2")"
  printf 'close_gate: enforce\nref_guard: bogus\n' > "$cfg2"

  local out2 rc2
  out2="$(install_guard "$d2" --decline-ref-guard 2>&1)"; rc2=$?
  [[ $rc2 -eq 0 ]] || { log_fail "TEST-640: --decline-ref-guard on a pre-existing invalid value expected exit 0, got $rc2: $out2"; ok=0; }
  local count2; count2="$(/usr/bin/grep -c '^ref_guard:' "$cfg2")"
  [[ "$count2" -eq 1 ]] || { log_fail "TEST-640: $cfg2 carries $count2 ref_guard: lines after declining a typoed value, want 1"; ok=0; }
  grep -qF 'close_gate: enforce' "$cfg2" \
    || { log_fail "TEST-640: declining a typoed value disturbed the unrelated close_gate line"; ok=0; }
  local js_decline; js_decline="$(cd "$PROJECT_ROOT" && node --input-type=module -e '
    import { readRefGuardPolicy } from "./.aai/scripts/lib/guard-config.mjs";
    console.log(readRefGuardPolicy(process.argv[1]));
  ' "$d2/docs/ai" 2>/dev/null)"
  [[ "$js_decline" == "declined" ]] || { log_fail "TEST-640: readRefGuardPolicy disagrees after decline-correcting a typo: got '$js_decline', want declined"; ok=0; }

  # The property that made this blocking: a PLAIN re-install after the
  # decline must actually skip — not silently re-arm because the two
  # readers disagreed about what the file says.
  local out3 rc3
  out3="$(install_guard "$d2" 2>&1)"; rc3=$?
  [[ $rc3 -eq 0 ]] || { log_fail "TEST-640: plain re-install after correcting-and-declining expected exit 0, got $rc3: $out3"; ok=0; }
  [[ -f "$d2/.git/hooks/reference-transaction" ]] \
    && { log_fail "TEST-640: a plain re-install silently re-armed a decline recorded over a typo -- the exact B2 disarm"; ok=0; }
  grep -qiF 'declined' <<<"$out3" || { log_fail "TEST-640: the plain re-install's skip was not disclosed on stdout: $out3"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-640 --arm-ref-guard and --decline-ref-guard each correct a pre-existing out-of-vocabulary ref_guard: value in place (exactly one line, the shell mirror and lib/guard-config.mjs agreeing), and a plain re-install after such a decline still honours it" \
    || log_fail "TEST-640 decline/arm corrects a stray value"
}

# --- TEST-641 (Spec-AC-05, validation round 2 B2, .ps1 twin) — the .ps1
# twin of TEST-640: Write-RefGuardPolicy's replace match is the SAME
# any-token grammar as the .sh gate (static parse, mirroring
# TEST-608/624/627/631-633's discipline), behaviourally re-verified with
# pwsh when available on this host, exactly as TEST-638 already does for
# --hooks '' -----------------------------------------------------------------
test_641_ps1_write_policy_corrects_stray_value() {
  local ok=1
  # pre-commit-installer-on-node (D-REHOME run 6): the correction is proved on the Node module under node, always, so it
  # no longer depends on pwsh being installed (closes fu-test641-passes-without-pwsh); the launcher arm runs when pwsh is.
  local d; d="$(new_repo t641)"
  local cfg="$d/docs/ai/docs-audit.yaml"
  mkdir -p "$(dirname "$cfg")"
  printf 'ref_guard: bogus\n' > "$cfg"
  local out rc
  out="$(install_module "$d" --arm-ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-641: the module --arm-ref-guard on a pre-existing invalid value expected exit 0, got $rc: $out"; ok=0; }
  local count; count="$(/usr/bin/grep -c '^ref_guard:' "$cfg")"
  [[ "$count" -eq 1 ]] || { log_fail "TEST-641: $cfg carries $count ref_guard: lines after the module arms a typoed value, want 1"; ok=0; }
  /usr/bin/grep -qE '^ref_guard: armed$' "$cfg" \
    || { log_fail "TEST-641: $cfg does not read back as armed after the module corrects a typo"; ok=0; }

  if command -v pwsh >/dev/null 2>&1; then
    local d2; d2="$(new_repo t641ps1)"
    local cfg2="$d2/docs/ai/docs-audit.yaml"
    mkdir -p "$(dirname "$cfg2")"
    printf 'ref_guard: bogus\n' > "$cfg2"
    out="$(install_ps1 "$d2" -ArmRefGuard 2>&1)"; rc=$?
    [[ $rc -eq 0 ]] || { log_fail "TEST-641: pwsh -ArmRefGuard on a pre-existing invalid value expected exit 0, got $rc: $out"; ok=0; }
    count="$(/usr/bin/grep -c '^ref_guard:' "$cfg2")"
    [[ "$count" -eq 1 ]] || { log_fail "TEST-641: $cfg2 carries $count ref_guard: lines after the launcher arms a typoed value, want 1"; ok=0; }
    /usr/bin/grep -qE '^ref_guard: armed$' "$cfg2" \
      || { log_fail "TEST-641: $cfg2 does not read back as armed after the launcher corrects a typo"; ok=0; }
  else
    log_info "TEST-641: pwsh not available on this host -- the launcher arm not exercised; the module arm above proves the correction"
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-641 a pre-existing invalid ref_guard value is corrected in place by the Node module (always) and by the .ps1 launcher (when pwsh is present), never appended behind" \
    || log_fail "TEST-641 write policy corrects a stray value"
}

# --- TEST-642 (Spec-AC-05, code review 20260924T124304Z B1) — the .ps1
# twin of TEST-635: Disable-RefGuard writes the declaration BEFORE removing
# the hook, so a write failure leaves the guard installed and armed rather
# than a disarmed repo with no record of the decline. Round 1's B1b fix
# reordered the .sh only (TEST-635); the .ps1 never got it, and Amendment 3
# recorded the fix as covering "the declaration" with no twin qualifier.
# Reproduced by the code review under pwsh 7.6.3 with a read-only
# docs-audit.yaml. Static source-order check (mirroring TEST-608/631-633's
# discipline, catching the regression even with no pwsh on the host) PLUS a
# pwsh-conditional behavioural reproduction of the review's own repro, per
# TEST-638/641's pattern ------------------------------------------------
test_642_ps1_decline_orders_write_before_removal() {
  local ok=1
  # pre-commit-installer-on-node (D-REHOME run 6): proved on the Node module (POSIX, non-root: permission bits are the
  # unwritable condition). The declaration is written BEFORE the hook is removed, so a write failure keeps the guard.
  if [[ "$(uname -s)" == MINGW* || "$(uname -s)" == MSYS* || "$(id -u)" == 0 ]]; then
    log_info "TEST-642: skipped on Windows or as root -- the unwritable-directory condition needs POSIX permission bits"
    return 0
  fi
  local d; d="$(new_repo t642)"
  install_module "$d" >/dev/null 2>&1
  require_guard_installed "TEST-642 (setup)" "$d" || return
  local cfgdir="$d/docs/ai" cfg="$d/docs/ai/docs-audit.yaml"
  mkdir -p "$cfgdir"
  printf 'close_gate: enforce\n' > "$cfg"
  chmod 555 "$cfgdir"
  chmod 444 "$cfg"

  local out rc
  out="$(install_module "$d" --decline-ref-guard 2>&1)"; rc=$?
  chmod 755 "$cfgdir"
  chmod 644 "$cfg"
  [[ $rc -eq 1 ]] || { log_fail "TEST-642: the module --decline-ref-guard against an unwritable config directory expected exit 1, got $rc: $out"; ok=0; }
  [[ -f "$d/.git/hooks/reference-transaction" ]] \
    || { log_fail "TEST-642: a failed decline write left the guard removed (disarmed with no record) -- $out"; ok=0; }
  /usr/bin/grep -qE '^ref_guard:[[:space:]]*declined([[:space:]]|$)' "$cfg" \
    && { log_fail "TEST-642: the config claims declined despite the write failing"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-642 the module's decline against an unwritable config directory exits 1 and keeps the guard installed and armed, with no declared decline on record" \
    || log_fail "TEST-642 decline write-before-removal ordering"
}

# --- TEST-643 (Spec-AC-05, code review 20260924T124304Z B2) — the mere
# EXISTENCE of docs/ai/docs-audit.yaml flips docs-audit from report-only to
# enforced mode (lib/docs-audit-core.mjs); write_ref_guard_policy used to
# create that file silently on a first --decline-ref-guard/--arm-ref-guard.
# Now it SEEDs from .aai/templates/docs-audit.template.yaml (the same
# object aai-sync would have created, every OTHER dial report-only) and
# discloses the same consequence aai-sync already prints, when the template
# is present in the fixture; and falls back to a NOTE naming the same
# consequence when it is not. Both branches here, both leaving exactly one
# ref_guard: line -----------------------------------------------------------
test_643_decline_seeds_or_discloses_new_config() {
  local ok=1

  # Branch A: template present in the fixture (the normal vendored shape).
  local d; d="$(new_repo t643template)"
  install_guard "$d" >/dev/null 2>&1
  require_guard_installed "TEST-643 (setup A)" "$d" || return
  mkdir -p "$d/.aai/templates"
  cp "$PROJECT_ROOT/.aai/templates/docs-audit.template.yaml" "$d/.aai/templates/docs-audit.template.yaml"
  [[ -f "$d/docs/ai/docs-audit.yaml" ]] && { log_fail "TEST-643: fixture precondition broken -- docs-audit.yaml already exists before the decline"; ok=0; }

  local out rc
  out="$(install_guard "$d" --decline-ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-643: --decline-ref-guard on an absent config with a template present expected exit 0, got $rc: $out"; ok=0; }
  grep -qF 'SEED docs/ai/docs-audit.yaml from .aai/templates/docs-audit.template.yaml' <<<"$out" \
    || { log_fail "TEST-643: no SEED disclosure line on stdout: $out"; ok=0; }
  grep -qiF 'enforced' <<<"$out" \
    || { log_fail "TEST-643: the SEED disclosure does not name the enforced-mode consequence: $out"; ok=0; }
  local cfg="$d/docs/ai/docs-audit.yaml"
  grep -qF 'CHANGE-0121' "$cfg" \
    || { log_fail "TEST-643: the created config does not carry the template's own content (not seeded, still a bare stub)"; ok=0; }
  local count; count="$(/usr/bin/grep -c '^ref_guard:' "$cfg")"
  [[ "$count" -eq 1 ]] || { log_fail "TEST-643: seeded config carries $count ref_guard: lines, want 1"; ok=0; }
  /usr/bin/grep -qE '^ref_guard:[[:space:]]*declined([[:space:]]|$)' "$cfg" \
    || { log_fail "TEST-643: seeded config does not read back as declined"; ok=0; }

  # Branch B: no template in the fixture (a pre-CHANGE-0121 vendored tree) --
  # never create the file silently: a NOTE names the same consequence.
  local d2; d2="$(new_repo t643notemplate)"
  install_guard "$d2" >/dev/null 2>&1
  require_guard_installed "TEST-643 (setup B)" "$d2" || return
  [[ -d "$d2/.aai/templates" ]] && rm -rf "$d2/.aai/templates"
  local out2 rc2
  out2="$(install_guard "$d2" --decline-ref-guard 2>&1)"; rc2=$?
  [[ $rc2 -eq 0 ]] || { log_fail "TEST-643: --decline-ref-guard on an absent config with no template expected exit 0, got $rc2: $out2"; ok=0; }
  grep -qF 'NOTE: creating docs/ai/docs-audit.yaml' <<<"$out2" \
    || { log_fail "TEST-643: no NOTE disclosure when the template is absent: $out2"; ok=0; }
  grep -qiF 'enforced' <<<"$out2" \
    || { log_fail "TEST-643: the NOTE does not name the enforced-mode consequence: $out2"; ok=0; }
  local cfg2="$d2/docs/ai/docs-audit.yaml"
  local count2; count2="$(/usr/bin/grep -c '^ref_guard:' "$cfg2")"
  [[ "$count2" -eq 1 ]] || { log_fail "TEST-643: no-template config carries $count2 ref_guard: lines, want 1"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-643 --decline-ref-guard on an absent docs/ai/docs-audit.yaml seeds it from .aai/templates/docs-audit.template.yaml and prints the same enforced-mode disclosure aai-sync prints when the template is present, and prints an equivalent NOTE when it is not -- never a silent, undisclosed creation" \
    || log_fail "TEST-643 decline seeds or discloses a new config"
}

# --- TEST-644 (Spec-AC-05, code review 20260924T124304Z B2) — the .ps1
# twin of TEST-643: static assertion that Write-RefGuardPolicy carries the
# same seed-or-disclose branch (mirroring TEST-608/631-633's discipline),
# plus a pwsh-conditional behavioural run of Branch A (template present),
# per TEST-638/641's pattern -------------------------------------------
test_644_ps1_decline_seeds_or_discloses_new_config() {
  local ok=1
  # pre-commit-installer-on-node (D-REHOME run 6): the module, run directly under node, seeds an absent config from the
  # template and prints SEED, or prints NOTE when the template is absent -- never a silent creation.
  local d; d="$(new_repo t644)"
  install_module "$d" >/dev/null 2>&1
  require_guard_installed "TEST-644 (setup)" "$d" || return
  mkdir -p "$d/.aai/templates"
  cp "$PROJECT_ROOT/.aai/templates/docs-audit.template.yaml" "$d/.aai/templates/docs-audit.template.yaml"
  local out rc
  out="$(install_module "$d" --decline-ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-644: the module --decline-ref-guard on an absent config with a template present expected exit 0, got $rc: $out"; ok=0; }
  grep -qF 'SEED docs/ai/docs-audit.yaml from .aai/templates/docs-audit.template.yaml' <<<"$out" \
    || { log_fail "TEST-644: the module printed no SEED disclosure: $out"; ok=0; }
  local cfg="$d/docs/ai/docs-audit.yaml"
  grep -qF 'CHANGE-0121' "$cfg" \
    || { log_fail "TEST-644: the created config does not carry the template's own content"; ok=0; }
  local count; count="$(/usr/bin/grep -c '^ref_guard:' "$cfg")"
  [[ "$count" -eq 1 ]] || { log_fail "TEST-644: $cfg carries $count ref_guard: lines after the module seeds it, want 1"; ok=0; }

  local d2; d2="$(new_repo t644notpl)"
  install_module "$d2" >/dev/null 2>&1
  require_guard_installed "TEST-644 (setup, no template)" "$d2" || return
  [[ -d "$d2/.aai/templates" ]] && rm -rf "$d2/.aai/templates/docs-audit.template.yaml"
  local out2 rc2
  out2="$(install_module "$d2" --decline-ref-guard 2>&1)"; rc2=$?
  [[ $rc2 -eq 0 ]] || { log_fail "TEST-644: the module --decline-ref-guard with no template expected exit 0, got $rc2: $out2"; ok=0; }
  grep -qF 'NOTE: creating docs/ai/docs-audit.yaml' <<<"$out2" \
    || { log_fail "TEST-644: the module printed no NOTE when the template is absent: $out2"; ok=0; }
  [[ -f "$d2/docs/ai/docs-audit.yaml" ]] || { log_fail "TEST-644: no config was created without a template"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-644 the Node module's decline on an absent config seeds it from the template and prints SEED, or prints NOTE when the template is absent, with exactly one ref_guard: line" \
    || log_fail "TEST-644 decline seeds or discloses a new config"
}

# --- TEST-645 (Spec-AC-01/05, code review 20260924T124304Z D-1) — the
# frozen Implementation plan's edge case ("--decline-ref-guard combined
# with --hooks ref-guard is contradictory and exits 2 naming the
# contradiction") was undelivered; measured exit 0 with --hooks silently
# ignored. --decline-ref-guard/--arm-ref-guard dispatch-and-exit before the
# --hooks-selected flow is ever reached, so an EXPLICIT --hooks on the same
# command line can never do anything -- now refused. A bare
# --decline-ref-guard (the unconsulted "all" default) is unaffected --------
test_645_hooks_contradicts_decline_arm() {
  local ok=1
  local d; d="$(new_repo t645)"

  local out rc
  out="$(install_guard "$d" --decline-ref-guard --hooks ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 2 ]] || { log_fail "TEST-645: --decline-ref-guard --hooks ref-guard expected exit 2, got $rc: $out"; ok=0; }
  [[ -f "$d/docs/ai/docs-audit.yaml" ]] && { log_fail "TEST-645: the contradiction still wrote a config"; ok=0; }

  local out2 rc2
  out2="$(install_guard "$d" --hooks index --arm-ref-guard 2>&1)"; rc2=$?
  [[ $rc2 -eq 2 ]] || { log_fail "TEST-645: --hooks index --arm-ref-guard expected exit 2, got $rc2: $out2"; ok=0; }

  # A bare --decline-ref-guard (no explicit --hooks) is NOT a contradiction.
  local out3 rc3
  out3="$(install_guard "$d" --decline-ref-guard 2>&1)"; rc3=$?
  [[ $rc3 -eq 0 ]] || { log_fail "TEST-645: a bare --decline-ref-guard (no explicit --hooks) expected exit 0, got $rc3: $out3"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-645 --hooks combined with --decline-ref-guard or --arm-ref-guard exits 2 naming the contradiction (the frozen plan's edge case), while a bare --decline-ref-guard/--arm-ref-guard (no explicit --hooks) is unaffected" \
    || log_fail "TEST-645 --hooks contradicts decline/arm"
}

# --- TEST-646 (Spec-AC-01/05, code review 20260924T124304Z D-1) — the .ps1
# twin of TEST-645: static assertion that the contradiction check consults
# $PSBoundParameters (mirroring TEST-608/631-633's discipline), plus a
# pwsh-conditional behavioural run, per TEST-638/641's pattern -------------
test_646_ps1_hooks_contradicts_decline_arm() {
  # pre-commit-installer-on-node (D-REHOME run 6): the text pins on the .ps1 are gone; the behaviour arm runs the launcher.
  if ! command -v pwsh >/dev/null 2>&1; then
    log_info "TEST-646: pwsh not available on this host -- the .ps1 launcher's contradiction refusal not exercised this run"
    return 0
  fi
  local ok=1
  local d; d="$(new_repo t646)"
  local out rc
  out="$(install_ps1 "$d" -DeclineRefGuard -Hooks ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 2 ]] || { log_fail "TEST-646: pwsh -DeclineRefGuard -Hooks ref-guard expected exit 2, got $rc: $out"; ok=0; }
  [[ -f "$d/docs/ai/docs-audit.yaml" ]] && { log_fail "TEST-646: the .ps1 contradiction still wrote a config"; ok=0; }

  local out2 rc2
  out2="$(install_ps1 "$d" -DeclineRefGuard 2>&1)"; rc2=$?
  [[ $rc2 -eq 0 ]] || { log_fail "TEST-646: a bare pwsh -DeclineRefGuard (no explicit -Hooks) expected exit 0, got $rc2: $out2"; ok=0; }

  [[ $ok -eq 1 ]] && log_pass "TEST-646 the .ps1 launcher's -Hooks contradiction check exits 2 when -Hooks is explicit alongside -DeclineRefGuard and writes nothing, and a bare -DeclineRefGuard exits 0" \
    || log_fail "TEST-646 .ps1 -Hooks contradicts decline/arm"
}

# --- TEST-647 (code review 20260924, P2) — --arm-ref-guard/-ArmRefGuard must
# create (or validate) the EFFECTIVE git hooks directory before writing into
# it: `core.hooksPath` can name a directory that does not exist yet, reached
# BEFORE the normal --hooks install path's own mkdir (the early
# --arm-ref-guard/--decline-ref-guard dispatch exits before that point). The
# .sh twin's worse failure mode: `set -e` is suspended for a function called
# as `f || exit 1` (arm_ref_guard() is), so write_refguard_hook's failing
# `cat`/`chmod` never aborted the function and its final, unconditional echo
# ran regardless — the command PRINTED "Installed ..." and still exited 1,
# with no policy written. Both twins now call ensure_hooks_dir/Confirm-
# HooksDir first, and write_refguard_hook/Enable-RefGuard no longer print
# "Installed" unless the write actually happened. -------------------------
test_647_arm_ref_guard_creates_missing_hooks_dir() {
  local ok=1

  # (a) .sh: core.hooksPath names a directory that does not exist yet —
  # --arm-ref-guard must create it, write the hook there, and record the
  # policy (behavioural).
  local d; d="$(new_repo t647)"
  git -C "$d" config core.hooksPath missing-hooks-dir
  local out rc
  out="$(install_guard "$d" --arm-ref-guard 2>&1)"; rc=$?
  [[ $rc -eq 0 ]] || { log_fail "TEST-647: --arm-ref-guard against a missing core.hooksPath dir expected exit 0, got $rc: $out"; ok=0; }
  [[ -f "$d/missing-hooks-dir/reference-transaction" ]] \
    || { log_fail "TEST-647: the effective hook was not written to missing-hooks-dir: $out"; ok=0; }
  [[ -x "$d/missing-hooks-dir/reference-transaction" ]] \
    || { log_fail "TEST-647: the written hook is not executable"; ok=0; }
  grep -qF "ref_guard: armed" "$d/docs/ai/docs-audit.yaml" 2>/dev/null \
    || { log_fail "TEST-647: ref_guard: armed was not recorded: $(cat "$d/docs/ai/docs-audit.yaml" 2>&1)"; ok=0; }

  # (b) .sh: the worse half of the finding — on a genuinely UNWRITABLE but
  # EXISTING hooks dir (mkdir -p is a silent no-op there), the "Installed"
  # line must never print alongside a failed write (behavioural).
  local d2; d2="$(new_repo t647b)"
  chmod 555 "$d2/.git/hooks"
  local out2 rc2
  out2="$(install_guard "$d2" --arm-ref-guard 2>&1)"; rc2=$?
  chmod 755 "$d2/.git/hooks"
  [[ $rc2 -ne 0 ]] || { log_fail "TEST-647: --arm-ref-guard against an unwritable (existing) hooks dir expected non-zero, got 0: $out2"; ok=0; }
  if grep -qF "Installed AAI reference-transaction hook" <<<"$out2"; then
    log_fail "TEST-647: the misleading 'Installed' line printed even though the write failed: $out2"; ok=0
  fi

  # (c) .ps1 twin, through the launcher under pwsh (pre-commit-installer-on-node, D-REHOME run 6: the text pins on the
  # .ps1 are gone; the behaviour arm stays).
  if command -v pwsh >/dev/null 2>&1; then
    local d3; d3="$(new_repo t647c)"
    git -C "$d3" config core.hooksPath missing-hooks-dir
    local out3 rc3
    out3="$(install_ps1 "$d3" -ArmRefGuard 2>&1)"; rc3=$?
    [[ $rc3 -eq 0 ]] || { log_fail "TEST-647: .ps1 -ArmRefGuard against a missing core.hooksPath dir expected exit 0, got $rc3: $out3"; ok=0; }
    [[ -f "$d3/missing-hooks-dir/reference-transaction" ]] \
      || { log_fail "TEST-647: .ps1 did not write the effective hook to missing-hooks-dir: $out3"; ok=0; }
  else
    log_info "TEST-647: pwsh not available on this host -- the .ps1 launcher's directory-creation behaviour not exercised this run"
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-647 --arm-ref-guard/-ArmRefGuard create the effective hooks directory before writing (core.hooksPath naming a missing dir), and a write failure never prints the 'Installed' line (both twins)" \
    || log_fail "TEST-647 arm-ref-guard missing hooks dir"
}

main() {
  check_deps
  HOOKS_DIGEST_BEFORE="$(manifest_of "$PROJECT_ROOT/.git/hooks")"

  if [[ "${1:-}" != "" ]]; then
    local t="$1"
    # Accept BOTH the short suffix (bash test-aai-git-ref-guard.sh 606_...,
    # this suite's own long-standing manual-invocation convention) AND the
    # full test_* function name (mutation-run.mjs's --selector convention,
    # which always passes the FULL name it extracted from this file's own
    # `test_*() {` definitions — TEST-606 RED-authoring discovered this
    # mismatch: passing the full name through the OLD single-form lookup
    # produced "Unknown test" for every row in this suite, never a genuine
    # mutation redden).
    local fn="test_${t}"
    if ! declare -f "test_${t}" >/dev/null 2>&1 && declare -f "$1" >/dev/null 2>&1; then
      fn="$1"
    fi
    if declare -f "$fn" >/dev/null 2>&1; then
      "$fn"
    else
      echo "Unknown test: $t" >&2
      exit 2
    fi
    echo ""
    if [[ $FAILED -eq 0 ]]; then
      echo "Selected test passed."
      exit 0
    else
      echo "Selected test FAILED."
      exit 1
    fi
  fi

  test_301_guarded_refusal
  test_302_mutation_proof
  test_303_unmutated_control
  test_304_marker_allows
  test_305_reads_unaffected
  test_306_allocator_seam
  test_307_clone_seam
  test_308_installer_contract
  test_315_effective_hooks_path
  test_314_print_flag
  test_309_ps1_twin_static
  test_310_doctor_category
  test_312_contract_and_diet
  test_313_live_degrade_and_report
  test_316_ps1_ascii_outside_here_strings
  test_606_hooks_selection
  test_607_uninstall_selection
  test_608_ps1_hooks_static
  test_609_unselected_foreign_slot
  test_610_selected_foreign_slot_writes_nothing
  test_611_print_ref_guard_body
  test_612_foreign_reftx_names_a_real_command
  test_613_install_discloses_ref_guard
  test_614_help_documents_the_new_surface
  test_615_decline_writes_one_line
  test_616_decline_respects_a_foreign_hook
  test_617_policy_reader_fails_closed
  test_621_update_prompt_names_both_hooks
  test_631_ps1_decline_arm_params_static
  test_632_ps1_policy_reader_fails_closed_static
  test_633_ps1_foreign_refusal_shared_helper
  test_634_decline_arm_crlf_write
  test_635_decline_orders_write_before_removal
  test_636_plain_reinstall_honours_decline
  test_637_ps1_plain_reinstall_honours_decline_static
  test_638_hooks_empty_rejected
  test_639_model_routing_note_cites_amendment_2
  test_640_decline_arm_corrects_stray_value
  test_641_ps1_write_policy_corrects_stray_value
  test_642_ps1_decline_orders_write_before_removal
  test_643_decline_seeds_or_discloses_new_config
  test_644_ps1_decline_seeds_or_discloses_new_config
  test_645_hooks_contradicts_decline_arm
  test_646_ps1_hooks_contradicts_decline_arm
  test_647_arm_ref_guard_creates_missing_hooks_dir
  test_311_hooks_dir_unchanged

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

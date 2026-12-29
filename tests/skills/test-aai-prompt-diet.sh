#!/usr/bin/env bash
#
# Test: prompt-layer diet, phase 1 (CHANGE-0011 / spec-prompt-layer-diet-phase-1)
# Grep-wiring suite for the shared intake include, SKILL_PROFILE de-fiction,
# STATE fallback dedup, and SKILL_LOOP caching/digest fixes.
#
# Covers TEST-001..010 from docs/specs/SPEC-0017-spec-prompt-layer-diet-phase-1.md.
# TEST-004 is a real e2e dry-run (constructs a DRAFT artifact per the moved
# instructions and audits it). TEST-010 asserts the repo-wide strict audit and
# the measured byte reduction; the "existing suites green" half of TEST-010 is
# owned by the full tests/skills run (validation evidence), not re-run here.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -uo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-prompt-diet"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$PROJECT_ROOT"

# Diet-floor constants, JUSTIFIED_ADDITIONS ledger, and the two pure helpers
# are single-sourced from the shared library (prompt-diet-floor-credit-drift /
# SPEC-0060-spec-prompt-diet-floor-credit-drift.md) so this suite and
# tests/skills/test-aai-verify-gate.sh can never drift from each other again
# (DEBT-0002 "two copies of one gate" pattern). Sourced at top level (not
# inside a function) so JUSTIFIED_ADDITIONS stays a global visible to
# `declare -p` in TEST-012/013 below.
source "$SCRIPT_DIR/lib/prompt-diet-ledger.sh"

E2E_DRAFT="docs/issues/CHANGE-DRAFT-prompt-diet-e2e-dry-run.md"

# The repo-relative paths one `docs-audit.mjs --check --strict --path <draft>`
# run reads (test-infra-p2-fixes D5). TEST-004 copies them into a throwaway
# root and writes its draft only there, so nothing under $PROJECT_ROOT is ever
# created or removed (the old real-root draft raced a concurrent docs-audit
# walk over the same tree).
E2E_FIXTURE_FILES=(
  .aai/scripts/docs-audit.mjs
  .aai/scripts/lib
  .aai/INTAKE_COMMON.md
  docs/ai/docs-audit.yaml
  .aai/system/DOCS_AI_CANON.list
)
E2E_FIXTURE_ROOTS=()

FAILED=0

cleanup() {
  local r
  for r in ${E2E_FIXTURE_ROOTS[@]+"${E2E_FIXTURE_ROOTS[@]}"}; do
    [[ -n "$r" && -d "$r" ]] && rm -rf "$r"
  done
}
trap cleanup EXIT

# Copy E2E_FIXTURE_FILES from the working tree into a fresh mktemp root and
# leave its path in the global E2E_ROOT. Never call this inside a command
# substitution: the registration with the EXIT cleanup above would happen in a
# subshell and be lost, leaking the root.
E2E_ROOT=""
e2e_fixture_root() {
  local root rel
  root="$(mktemp -d "${TMPDIR:-/tmp}/aai-prompt-diet-e2e.XXXXXX")" || return 1
  E2E_FIXTURE_ROOTS+=("$root")
  for rel in "${E2E_FIXTURE_FILES[@]}"; do
    if [[ -e "$PROJECT_ROOT/$rel" ]]; then
      mkdir -p "$root/$(dirname "$rel")"
      cp -R "$PROJECT_ROOT/$rel" "$root/$rel"
    fi
  done
  E2E_ROOT="$root"
}

log_pass() { echo "PASS $*"; }
log_fail() { echo "FAIL $*" >&2; FAILED=1; }
log_skip() { echo "SKIP $*"; exit 42; }
log_info() { echo "  $*"; }

# Spec-AC-05 (spec-growth-pins-dont-wall-the-corpus): the exact inequality
# operator text a WALLED equality pin uses against a live on-disk .aai/**
# byte count. Declared here, at the very top of the file, deliberately ahead
# of every OTHER occurrence of that same operator text below -- this suite's
# own pre-existing count checks, and unrelated prose elsewhere in the file --
# so that a first-occurrence-only mutation of this exact operator text lands
# on THIS declaration rather than on one of those, which (for a real `[[ ]]`
# comparison) would crash the WHOLE script at parse time under plain bash
# (an unrecognized `[[ ]]` binary operator is a parse-time error, not a
# runtime one), turning a RED into an INCONCLUSIVE. See
# test_770_corpus_scan_no_equality_pins near the bottom, which scans
# tests/skills/*.sh for this shape using the pattern below.
WALL_OPERATOR_PATTERN='-ne|!='

INTAKE_FILES=(
  .aai/INTAKE_CHANGE.prompt.md
  .aai/INTAKE_HOTFIX.prompt.md
  .aai/INTAKE_ISSUE.prompt.md
  .aai/INTAKE_PRD.prompt.md
  .aai/INTAKE_RELEASE.prompt.md
  .aai/INTAKE_RESEARCH.prompt.md
  .aai/INTAKE_RFC.prompt.md
  .aai/INTAKE_TECHDEBT.prompt.md
)

# The 10 prompts whose FALLBACK/STATE-WRITE footers were single-sourced (D4).
FALLBACK_PROMPTS=(
  .aai/PLANNING.prompt.md
  .aai/IMPLEMENTATION.prompt.md
  .aai/VALIDATION.prompt.md
  .aai/REMEDIATION.prompt.md
  .aai/SKILL_TDD.prompt.md
  .aai/ORCHESTRATION.prompt.md
  .aai/ORCHESTRATION_PARALLEL.prompt.md
  .aai/METRICS_FLUSH.prompt.md
  .aai/SKILL_LOOP.prompt.md
  .aai/SKILL_INTAKE.prompt.md
)

check_deps() {
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  [[ -d .aai ]] || log_skip ".aai directory not found"
}

# TEST-001 — each of the 8 INTAKE_* files references INTAKE_COMMON.md exactly once
test_001_include_reference() {
  local ok=1 f n
  for f in "${INTAKE_FILES[@]}"; do
    n=$(grep -cF "Read .aai/INTAKE_COMMON.md" "$f" 2>/dev/null || true)
    if [[ "$n" != "1" ]]; then
      log_info "TEST-001: $f has $n INTAKE_COMMON.md reference lines (want 1)"
      ok=0
    fi
  done
  [[ $ok -eq 1 ]] && log_pass "TEST-001 include reference x8" || log_fail "TEST-001 include reference x8"
}

# TEST-002 — INTAKE_COMMON.md exists; each block heading exactly once there, zero in INTAKE_*
test_002_common_blocks() {
  local ok=1
  if [[ ! -f .aai/INTAKE_COMMON.md ]]; then
    log_fail "TEST-002 .aai/INTAKE_COMMON.md does not exist"
    return
  fi
  local headings=(
    "## LANGUAGE POLICY"
    "## DURABLE DOC IDENTITY (SPEC-0015 / RFC-0007)"
    "## POST-SAVE CHECK (RFC-0002)"
    "## METRICS (after saving the document)"
  )
  local h n f
  for h in "${headings[@]}"; do
    n=$(grep -cF "$h" .aai/INTAKE_COMMON.md || true)
    if [[ "$n" != "1" ]]; then
      log_info "TEST-002: heading '$h' appears $n times in INTAKE_COMMON.md (want 1)"
      ok=0
    fi
  done
  # Block bodies / headings must be gone from the 8 intake prompts
  local markers=(
    "DURABLE DOC IDENTITY (SPEC-0015 / RFC-0007)"
    "POST-SAVE CHECK (RFC-0002)"
    "METRICS (after saving the document)"
    "Output the final saved markdown in English only"
  )
  local m
  for f in "${INTAKE_FILES[@]}"; do
    for m in "${markers[@]}"; do
      if grep -qF "$m" "$f" 2>/dev/null; then
        log_info "TEST-002: block marker '$m' still present in $f"
        ok=0
      fi
    done
  done
  [[ $ok -eq 1 ]] && log_pass "TEST-002 shared blocks single-sourced" || log_fail "TEST-002 shared blocks single-sourced"
}

# TEST-003 — combined line count of the 8 INTAKE_* files <= 240 (50% of 480 baseline)
test_003_intake_line_budget() {
  local total
  total=$(cat "${INTAKE_FILES[@]}" | wc -l | tr -d ' ')
  if [[ "$total" -le 240 ]]; then
    log_pass "TEST-003 intake line budget ($total <= 240)"
  else
    log_fail "TEST-003 intake line budget ($total > 240)"
  fi
}

# TEST-004 — e2e dry-run: DRAFT artifact per the moved instructions passes strict audit
test_004_intake_dry_run() {
  if [[ ! -f .aai/INTAKE_COMMON.md ]]; then
    log_fail "TEST-004 cannot dry-run: INTAKE_COMMON.md missing"
    return
  fi
  local e2e_root
  E2E_ROOT=""
  e2e_fixture_root || true
  e2e_root="$E2E_ROOT"
  if [[ -z "$e2e_root" || ! -d "$e2e_root" ]]; then
    log_fail "TEST-004 cannot create its fixture root"
    return
  fi
  mkdir -p "$e2e_root/docs/issues"
  # Construct the artifact exactly per INTAKE_COMMON.md DURABLE DOC IDENTITY:
  # docs/<type>/<TYPE>-DRAFT-<slug>.md, frontmatter id/number/status.
  cat > "$e2e_root/$E2E_DRAFT" <<'EOF'
---
id: prompt-diet-e2e-dry-run
type: change
number: null
status: draft
links:
  pr: []
  commits: []
---

# Change — Prompt diet e2e dry-run artifact (TEST-004)

## Summary
- Synthetic intake artifact produced per .aai/INTAKE_COMMON.md instructions.

## Motivation / Business Value
- Proves the relocated intake blocks still yield a template-compliant DRAFT.

## Scope
- In scope: this test artifact only.
- Out of scope: everything else.

## Affected Area
- tests/skills/test-aai-prompt-diet.sh (TEST-004 fixture).

## Desired Behavior (To-Be)
- The strict docs audit accepts this artifact.

## Acceptance Criteria
- AC-001: docs-audit --check --strict --no-event --path exits 0 on this file.

## Verification
- node .aai/scripts/docs-audit.mjs --check --strict --no-event --path <this file>

## Constraints / Risks
- None; deleted by the test on exit.

## Notes
- Ephemeral fixture; never committed.
EOF
  if (cd "$e2e_root" && node .aai/scripts/docs-audit.mjs --check --strict --no-event --path "$E2E_DRAFT") >/dev/null 2>&1; then
    log_pass "TEST-004 intake dry-run artifact passes strict audit"
  else
    log_fail "TEST-004 intake dry-run artifact fails strict audit"
  fi
}

# TEST-4135 — the dry run never writes the project root (test-infra-p2-fixes D5).
# A scratch "project" holds a copy of this suite, the libs it sources and the
# files one docs-audit run of the draft reads, plus a sentinel at the old
# real-root draft path. Running the COPIED suite's TEST-004 there must pass,
# leave the sentinel byte-identical and change nothing else under the scratch.
test_4135_dry_run_never_writes_project_root() {
  local scratch rel rc=0 out before after child_path="$PATH" resolved_git fixtures=()
  # Apple's /usr/bin/git shim writes xcrun_db in TMPDIR before invoking Git.
  # Resolve that shim before entering the empty-temp fixture; the child uses
  # the same Git executable directly, so every leftover still fails below.
  if [[ "$(uname -s)" == Darwin && "$(command -v git)" == /usr/bin/git ]]; then
    resolved_git="$(xcrun --find git)" || { log_fail "TEST-4135 cannot resolve the Apple Git shim"; return; }
    [[ "$resolved_git" == /* && -x "$resolved_git" && "$resolved_git" != /usr/bin/git ]] || {
      log_fail "TEST-4135 xcrun returned no direct Git executable: $resolved_git"; return;
    }
    child_path="$(dirname "$resolved_git"):$PATH"
  fi
  scratch="$(mktemp -d "${TMPDIR:-/tmp}/aai-prompt-diet-4135.XXXXXX")" || { log_fail "TEST-4135 cannot create a scratch project"; return; }
  E2E_FIXTURE_ROOTS+=("$scratch")
  mkdir -p "$scratch/tests/skills/lib"
  cp "$SCRIPT_DIR/test-aai-prompt-diet.sh" "$scratch/tests/skills/"
  cp "$SCRIPT_DIR"/lib/pipe-safe.sh "$SCRIPT_DIR"/lib/prompt-diet-ledger.sh "$scratch/tests/skills/lib/"
  # The paths one docs-audit run of a draft reads (the same set as E2E_FIXTURE_FILES).
  fixtures=(.aai/scripts/docs-audit.mjs .aai/scripts/lib .aai/INTAKE_COMMON.md docs/ai/docs-audit.yaml .aai/system/DOCS_AI_CANON.list)
  for rel in "${fixtures[@]}"; do
    mkdir -p "$scratch/$(dirname "$rel")"
    cp -R "$PROJECT_ROOT/$rel" "$scratch/$rel"
  done
  mkdir -p "$scratch/$(dirname "$E2E_DRAFT")" "$scratch/tmp"
  printf 'SENTINEL-4135 do not touch\n' > "$scratch/$E2E_DRAFT"
  cp "$scratch/$E2E_DRAFT" "$scratch/sentinel.orig"
  before="$(find "$scratch" ! -name sentinel.orig | LC_ALL=C sort | cksum)"
  (cd "$scratch" && env -u AAI_ROLE PATH="$child_path" TMPDIR="$scratch/tmp" bash tests/skills/test-aai-prompt-diet.sh test_004_intake_dry_run) > "$scratch.out" 2>&1 || rc=$?
  out="$(<"$scratch.out")"
  rm -f "$scratch.out"
  [[ "$rc" == "0" ]] || { log_fail "TEST-4135 the copied suite's TEST-004 must exit 0 (got $rc): ${out:0:400}"; return; }
  if ! cmp -s "$scratch/$E2E_DRAFT" "$scratch/sentinel.orig"; then
    log_fail "TEST-4135 the sentinel at the real-root draft path was changed or removed"
    return
  fi
  # The copied suite's own fixture root lived under the fake TMPDIR; its EXIT
  # cleanup must have removed it (a root registered inside a command
  # substitution never reaches that cleanup and leaks here).
  if [[ -n "$(ls -A "$scratch/tmp")" ]]; then
    log_fail "TEST-4135 the copied suite left a fixture root in its TMPDIR: $(ls -A "$scratch/tmp" | tr '\n' ' ')"
    return
  fi
  after="$(find "$scratch" ! -name sentinel.orig | LC_ALL=C sort | cksum)"
  if [[ "$after" != "$before" ]]; then
    log_fail "TEST-4135 the scratch project tree listing changed during the dry run"
    return
  fi
  log_pass "TEST-4135 the dry run left the scratch project root untouched and removed its fixture root from TMPDIR"
}

# TEST-005 — SKILL_PROFILE contains no fiction and is <= 8988 bytes
test_005_profile_defictioned() {
  local ok=1 f=.aai/SKILL_PROFILE.prompt.md
  local markers=("profiler.mjs" ".aai/lib/" "docs/ai/profiles/" "class Profiler" '```javascript')
  local m
  for m in "${markers[@]}"; do
    if grep -qF "$m" "$f"; then
      log_info "TEST-005: fictional marker '$m' present in $f"
      ok=0
    fi
  done
  local bytes
  bytes=$(wc -c < "$f" | tr -d ' ')
  if [[ "$bytes" -gt 8988 ]]; then
    log_info "TEST-005: $f is $bytes bytes (> 8988)"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-005 SKILL_PROFILE de-fictioned ($bytes bytes)" || log_fail "TEST-005 SKILL_PROFILE de-fictioned"
}

# TEST-006 — STATE_FALLBACK.md holds the body markers; markers absent from all prompts
test_006_fallback_single_source() {
  local ok=1
  if [[ ! -f .aai/STATE_FALLBACK.md ]]; then
    log_fail "TEST-006 .aai/STATE_FALLBACK.md does not exist"
    return
  fi
  local markers=("Legacy field list" "never emit a second top-level" "STATE-WRITE SAFETY")
  local m
  for m in "${markers[@]}"; do
    if ! grep -qF "$m" .aai/STATE_FALLBACK.md; then
      log_info "TEST-006: body marker '$m' missing from STATE_FALLBACK.md"
      ok=0
    fi
    if grep -lF "$m" .aai/*.prompt.md >/dev/null 2>&1; then
      log_info "TEST-006: body marker '$m' still present in: $(grep -lF "$m" .aai/*.prompt.md | tr '\n' ' ')"
      ok=0
    fi
  done
  [[ $ok -eq 1 ]] && log_pass "TEST-006 fallback/safety single-sourced" || log_fail "TEST-006 fallback/safety single-sourced"
}

# TEST-007 — every 'state.mjs is absent' occurrence in the 10 prompts is the
# <=2-line pointer form naming .aai/STATE_FALLBACK.md
test_007_pointer_form() {
  local ok=1 f bad
  for f in "${FALLBACK_PROMPTS[@]}"; do
    bad=$(awk '
      /state\.mjs is absent/ { pending = NR; line = $0; next }
      pending && NR == pending + 1 {
        if (line !~ /STATE_FALLBACK\.md/ && $0 !~ /STATE_FALLBACK\.md/) print pending ": " line
        pending = 0
      }
      END { if (pending && line !~ /STATE_FALLBACK\.md/) print pending ": " line }
    ' "$f")
    if [[ -n "$bad" ]]; then
      log_info "TEST-007: $f has non-pointer fallback occurrence(s):"
      log_info "$bad"
      ok=0
    fi
  done
  [[ $ok -eq 1 ]] && log_pass "TEST-007 fallback occurrences are pointers" || log_fail "TEST-007 fallback occurrences are pointers"
}

# TEST-008 — SKILL_LOOP caching order + digest payload wiring
test_008_loop_caching_and_payload() {
  local ok=1 f=.aai/SKILL_LOOP.prompt.md
  # (a) the stable-prefix sentence must not place STATE.yaml in the prefix
  if grep -i "stable prefix" "$f" | qgrep -q "STATE.yaml"; then
    log_info "TEST-008: a 'stable prefix' line still names STATE.yaml"
    ok=0
  fi
  if ! grep -qi "stable prefix" "$f"; then
    log_info "TEST-008: no 'stable prefix' sentence found"
    ok=0
  fi
  # (b) a volatile-last sentence must place STATE.yaml last
  if ! grep -i "volatile" "$f" | qgrep -q "STATE.yaml"; then
    log_info "TEST-008: no volatile-last sentence naming STATE.yaml"
    ok=0
  fi
  # (c) step-3 payload names the digest script + JSON mode
  if ! grep -qF "loop-digest.mjs --json" "$f"; then
    log_info "TEST-008: step-3 payload does not name loop-digest.mjs --json"
    ok=0
  fi
  # (d) documented degradation clause
  if ! grep -qi "DEGRADATION" "$f"; then
    log_info "TEST-008: no degradation clause found"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-008 SKILL_LOOP caching + digest payload" || log_fail "TEST-008 SKILL_LOOP caching + digest payload"
}

# TEST-009 — loop-digest.mjs --json runs and emits exactly the documented keys
test_009_digest_contract() {
  local out
  if ! out=$(node .aai/scripts/loop-digest.mjs --json 2>/dev/null); then
    log_fail "TEST-009 loop-digest.mjs --json exited non-zero"
    return
  fi
  local keys expected
  keys=$(printf '%s' "$out" | node -e '
    let d = "";
    process.stdin.on("data", c => d += c);
    process.stdin.on("end", () => {
      console.log(Object.keys(JSON.parse(d)).sort().join(","));
    });
  ')
  expected="cost,durationSeconds,endedUtc,finalValidation,git,harnessVersion,recoveries,recoveryOutcomes,scopes,startedUtc,stopReason,ticks"
  if [[ "$keys" == "$expected" ]]; then
    log_pass "TEST-009 digest emits exactly the documented keys"
  else
    log_info "TEST-009: got keys: $keys"
    log_info "TEST-009: expected:  $expected"
    log_fail "TEST-009 digest key contract"
  fi
}

# TEST-010 — repo-wide strict audit clean + measured byte reduction >= 28KB
test_010_audit_and_reduction() {
  local ok=1
  if ! node .aai/scripts/docs-audit.mjs --check --strict --no-event >/dev/null 2>&1; then
    log_info "TEST-010: repo-wide docs-audit --check --strict failed"
    ok=0
  fi
  local after extra reduction headroom
  after=$(cat .aai/*.prompt.md | wc -c | tr -d ' ')
  extra=0
  [[ -f .aai/INTAKE_COMMON.md ]] && extra=$((extra + $(wc -c < .aai/INTAKE_COMMON.md)))
  [[ -f .aai/STATE_FALLBACK.md ]] && extra=$((extra + $(wc -c < .aai/STATE_FALLBACK.md)))
  [[ -f .aai/ROLE_COMMON.md ]] && extra=$((extra + $(wc -c < .aai/ROLE_COMMON.md)))
  read -r reduction headroom <<<"$(compute_reduction_headroom "$BASELINE_PROMPT_BYTES" "$after" "$extra" "$JUSTIFIED_GROWTH_BYTES" "$REQUIRED_REDUCTION_BYTES")"
  if [[ "$headroom" -lt 0 ]]; then
    log_info "TEST-010: net reduction $reduction bytes (< $REQUIRED_REDUCTION_BYTES; after=$after, new files=$extra, credit=$JUSTIFIED_GROWTH_BYTES)"
    log_info "  $(justified_growth_breach_suggestion "$reduction" "$REQUIRED_REDUCTION_BYTES")"
    ok=0
  elif [[ "$headroom" -gt "$HEADROOM_CAP" ]]; then
    log_info "TEST-010: headroom $headroom bytes exceeds cap $HEADROOM_CAP (reduction=$reduction, required=$REQUIRED_REDUCTION_BYTES, credit=$JUSTIFIED_GROWTH_BYTES) -- either the credit is padded above what the ledger justifies, OR the corpus legitimately shrank below the credit: LOWER JUSTIFIED_GROWTH_BYTES to match the real deficit (a shrink means you no longer need the old credit), or add an itemized ledger line for genuine new growth"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-010 strict audit clean, net reduction $reduction bytes (headroom $headroom/$HEADROOM_CAP)" || log_fail "TEST-010 audit + byte reduction"
}

# TEST-011 (CHANGE-0009 spec-local TEST-015) — the three deterministic-tick
# prompts are thin wrappers: <=WRAPPER_LINE_CEILING lines each, each names
# its script path and carries a degrade instruction for the script-absent
# vendored layer.
#
# Ceiling raised 40->45 (DEBT-0002/SPEC-0048 Spec-AC-03): the original
# SPEC-0017 40-line cap left .aai/ORCHESTRATION.prompt.md at exactly 40/40
# (zero headroom) and broke live on a single canon-mandated line addition
# (LEARNED 2026-07-17). +5 gives deterministic-tick wrappers headroom for
# one more small addition while still rejecting anything that stops being
# "thin" (>45 lines) -- see the synthetic over-ceiling fixture below.
WRAPPER_LINE_CEILING=45

test_011_tick_wrappers() {
  local ok=1 pair f s n
  local pairs=(
    ".aai/ORCHESTRATION.prompt.md|.aai/scripts/orchestration-dispatch.mjs"
    ".aai/METRICS_FLUSH.prompt.md|.aai/scripts/metrics-flush.mjs"
    ".aai/METRICS_REPORT.prompt.md|.aai/scripts/metrics-report.mjs"
  )
  for pair in "${pairs[@]}"; do
    f="${pair%%|*}"
    s="${pair##*|}"
    if [[ ! -f "$f" ]]; then
      log_info "TEST-011: missing prompt $f"
      ok=0
      continue
    fi
    n=$(wc -l < "$f" | tr -d ' ')
    if [[ "$n" -gt "$WRAPPER_LINE_CEILING" ]]; then
      log_info "TEST-011: $f is $n lines (> $WRAPPER_LINE_CEILING — not a thin wrapper)"
      ok=0
    fi
    if ! grep -qF "$s" "$f"; then
      log_info "TEST-011: $f does not name its script $s"
      ok=0
    fi
    if ! grep -qiE "degrade|DEGRADED" "$f"; then
      log_info "TEST-011: $f carries no degrade instruction (script-absent path)"
      ok=0
    fi
  done

  # Anti-bloat proof (DEBT-0002 Spec-AC-03 / spec TEST-003): the ceiling must
  # actually bite, not just document a number. Build a synthetic fixture at
  # ceiling+1 (46) lines that otherwise satisfies the script-path + degrade
  # markers, and confirm the SAME comparison the real wrappers are checked
  # against correctly rejects it on line count alone.
  local fixture i
  fixture="$(mktemp "${TMPDIR:-/tmp}/aai-wrapper-ceiling-fixture.XXXXXX")"
  {
    echo "# synthetic oversize wrapper fixture (DEBT-0002 TEST-011 proof)"
    echo "Run .aai/scripts/orchestration-dispatch.mjs"
    echo "DEGRADED: script absent"
    for i in $(seq 1 43); do echo "# padding line $i"; done
  } > "$fixture"
  n=$(wc -l < "$fixture" | tr -d ' ')
  if [[ "$n" -le "$WRAPPER_LINE_CEILING" ]]; then
    log_info "TEST-011: synthetic fixture is $n lines (want > $WRAPPER_LINE_CEILING to prove the ceiling bites)"
    ok=0
  fi
  if ! grep -qF ".aai/scripts/orchestration-dispatch.mjs" "$fixture" || ! grep -qiE "degrade|DEGRADED" "$fixture"; then
    log_info "TEST-011: synthetic fixture missing required markers (test bug, not a real finding)"
    ok=0
  fi
  rm -f "$fixture"

  [[ $ok -eq 1 ]] && log_pass "TEST-011 deterministic-tick wrappers <=$WRAPPER_LINE_CEILING lines + script path + degrade, ceiling guard proven to bite (CHANGE-0009 TEST-015 / DEBT-0002 Spec-AC-03)" \
    || log_fail "TEST-011 deterministic-tick wrappers (CHANGE-0009 TEST-015 / DEBT-0002 Spec-AC-03)"
}

# TEST-012 (spec TEST-001, SPEC-0059 Spec-AC-01) — JUSTIFIED_GROWTH_BYTES ==
# 2846 (2026-08-29, state-route-exists-but-is-undiscoverable:
# .aai/SKILL_PR.prompt.md step 0 BRANCH HYGIENE gains one sentence naming the
# absent-STATE bootstrap route (check-state.mjs --repair then state.mjs
# set-focus); the branch-guard.mjs/validation-waiver.mjs absent-vs-corrupt fix
# and the docs/USER_GUIDE.md note are outside the live glob. Measured 216 B at
# zero headroom, credited 1:1, pin moved 2631 -> 2846 (215 B, after a one-byte formatting fix).
# 2631 (2026-08-28, operator-waiver-unblocks-pr: .aai/SKILL_PR.prompt.md's
# validation precondition becomes a runnable gate call and names the waiver
# opening; the gate engine, the report surfacing and the new suite are all
# outside the live glob. Measured 239 B at zero headroom, credited 1:1, pin
# moved 2392 -> 2631.
# 2392 (2026-08-25, close-leaves-state-stale F-1 remediation: .aai/SKILL_PR.prompt.md
# step 5c's blanket "If close-work-item.mjs then exits non-zero, REVERT the
# flip" rule is carved to exclude exit 6 (spec-close-leaves-state-stale D3's
# new PARTIAL-but-stood exit) — the close-work-item.mjs consumer whose F-1
# finding named this gap. Measured 108 B at zero headroom, credited 1:1, pin
# moved 2284 -> 2392.
# 2284 (2026-08-24, round-2 code-review P2-1 remediation:
# single-writer-canon-contradiction-remediation pays +11 B — ORCHESTRATION's
# exit-4 needs_llm staleness lane dispatched Validation/Code Review without
# naming that the dispatched role returns state_update_commands per step 2,
# so a role dispatched via that lane could return commands nobody runs;
# appended "per step 2." to the one sentence. Measured 11 B at zero headroom,
# credited 1:1, pin moved 2273 -> 2284.
# 2273 (2026-08-24, round-1 validation F2 remediation:
# single-writer-canon-contradiction-remediation pays +206 B — .aai/SKILL_TDD.prompt.md
# still directed a dispatched subagent to run state.mjs set-tdd-cycle
# unconditionally in all four TDD phases (RED/GREEN/REFACTOR_COMPLETE/IDLE),
# the same contradiction fixed elsewhere by commit a3e6412 but missed in this
# file; ONE Dispatched/Sole-agent pointer clause added once after
# Prerequisites Check governs all four occurrences. Measured 206 B at zero
# headroom, credited 1:1, pin moved 2067 -> 2273.
# 2067 (2026-08-24: single-writer-canon-contradiction pays +657 B — the
# serial ORCHESTRATION.prompt.md never relayed AAI_ROLE=subagent and four role
# prompts told a dispatched subagent to run state.mjs directly, contradicting
# SUBAGENT_CONTRACT.md's single-writer rule; ORCHESTRATION step 2 now points
# at the call contract's ENV row and runs any returned state_update_commands
# (40 -> 42/45 lines, keeping the 'harness-reported usage per
# SUBAGENT_PROTOCOL.md' phrase test-aai-token-capture.sh TEST-003 pins on one
# line), and PLANNING/IMPLEMENTATION/VALIDATION/REMEDIATION each gain one
# short pointer clause at .aai/SUBAGENT_CONTRACT.md's new D1 statement.
# Measured 657 B at zero headroom, credited 1:1, pin moved 1410 -> 2067.
# 1410 (2026-08-24, bot sweep): +374 B — Codex found the round-1 contradiction
# surviving in two MORE restatements of the blocking rule (the per-file hole:
# one carve placed, later occurrences left standing), plus the 5c transactional
# revert clause for a failed close. Credited 1:1 at zero headroom.
# 1036 (2026-08-24): validation-defers-the-ac-flip-to-close pays +177 B for the
# MECHANICAL CHECKS carve — validation round 1 proved the narrative Timing
# parenthetical contradicted the gate's blocking sentence (P1
# fu-ac-flip-gate-timing-contradiction); the operational carve costs 177 B at
# 137 B headroom, credited 1:1 in the ledger.
# 859 (true-up: feedback-pipeline-discoverability added a +1187 B itemized
# entry — two prompt discoverability sentences (+172 B each) + the AGENTS.md
# upstream-reporting subsection with the --repo-pinned fallback (+843 B) —
# plus a -461 B stale-credit reclaim (TEST-010 cap-guard: corpus had shrunk
# below the standing credit), so the TEST-012 pin moved 133 -> 859, then 859 -> 1036, over the prior
# 133 (true-up: intake-numbers-some-doc-types-immediately added a +2697 B
# itemized entry — the DRAFT naming rule moved to where the intake router
# actually reads it: one RULES bullet in each of the eight
# .aai/INTAKE_*.prompt.md files (none of which contained the string DRAFT
# before this scope) at a measured +1624 B across the live glob, plus the
# eight-row single-source type table, the research=RES decision and the
# --intake-file POST-SAVE CHECK invocation in .aai/INTAKE_COMMON.md at a
# measured +1073 B inside TEST-010 extra accounting (920 B at implementation,
# +153 B at remediation to correct the block's false "ONLY statement of <TYPE>
# and its directory" claim to the prefix-only claim that is actually pinned,
# validation round 1 F4); credited 1:1 so the
# TEST-012 pin moves -2564 -> 133, over the prior
# -2564 (true-up: deslop-corpus-honesty added a +354 B itemized entry —
# .aai/SKILL_DESLOP.prompt.md's --all suppression-corpus sentence corrected
# from the false "docs/specs/** type spec only" claim (fu-deslop-all-corpus-
# specs-only, now closed) to the widened three-directory five-type rule, plus
# one new CONVENTION line naming docs/analysis/ as the durable home for
# findings about this tool (spec-deslop-corpus-honesty D7/D8); measured
# 4405 -> 4759 B (wc -c), inside the 1665 B headroom-bites-both-ways budget,
# credited 1:1 so the TEST-012 pin moves -2918 -> -2564, over the prior
# -2918 (true-up: role-verification-guards added an +829 B itemized entry —
# .aai/SKILL_TDD.prompt.md Phase 4 step 0 full-framework-sweep (G3,
# RECOMMENDED at ceremony_level 2 and 3, NOT recommended at 0 and 1, absent/
# unreadable level treated as 2; measured growth 485 B; corrected at
# remediation Q4 from REQUIRED to RECOMMENDED — see spec D3) + .aai/SKILL_TEST_
# SKILLS.prompt.md "Waiting for a Background Run" disk-artifact-poll teaching
# (G4, the literal AAI Skills Test Summary is the completion token, existence
# alone is not completion; measured growth 344 B); the close-work-item.mjs
# post-merge-close advisory (G1) and the orchestration-dispatch.mjs/
# append-event.mjs validation-verdict staleness advisory (G2) are both
# script-only (.aai/scripts/, no ledger cost); measured combined growth
# 829 B, inside the spec's 900 B ceiling, credited 1:1 so the TEST-012 pin
# moves -3747 -> -2918, over the prior
# -3747 (true-up: deslop-scope-and-unrequested-engine-remediation round-7
# code-review added a +305 B itemized entry — .aai/SKILL_DESLOP.prompt.md's
# --all bullet corrected from the false "whole .aai/ tree" claim (NB-1: only
# 112 of 223 .aai/ files are actually scanned) to the engine's real scanned
# surface (.aai/scripts/**, .aai/system/*.yaml), plus one new sentence
# disclosing the --all suppression corpus is docs/specs/** only and naming
# the follow-up that tracks widening it (NB-2, fu-deslop-all-corpus-specs-
# only); the seven sibling NB-1 wording fixes (four wrapper SKILL.md files,
# SKILLS.md, USER_GUIDE.md, CHANGELOG.md, plus the regenerated docs hub
# catalog), the two engine comment fixes (NB-6, no code change) and the
# spec/intake text fixes (NB-3/NB-4/NB-5) all live outside the
# .aai/*.prompt.md glob (no ledger cost); measured 4100 -> 4405 B, inside
# the spec's 1900 B D8 budget (1210 + 305 = 1515), credited 1:1, over the
# prior
# -4052 (true-up: deslop-scope-and-unrequested-engine added a +1210 B
# itemized entry, in two increments. Initial (+1140 B): .aai/SKILL_DESLOP.
# prompt.md's new Scope section (two scopes, ask-and-stop rule, empty-diff
# --all offer), the class-4 row now pointing at the new
# .aai/scripts/deslop-unrequested.mjs engine invocation, and the
# "Diff-scoped only" rule rewritten to name the scope it binds (measured
# growth 1119 B, 2933 -> 4052 B) + .aai/AGENTS.md's line-115 Follow-line
# losing its "diff-scoped" claim (measured +21 B, 19640 -> 19661, outside the
# glob, credited manually at the exact delta per the
# friction-shadow-capture-wiring precedent). Round-4 code-review remediation
# (+70 B): SKILL_DESLOP's suppressed-count claim corrected from an inverted
# "false-negative floor" to an upper bound, and the Scope bullet's
# "--diff (default)" wording dropped to match the engine's fail-closed
# no-default (+48 B, 4052 -> 4100 B) + AGENTS.md line-115 reworded to drop
# the same false "(default)" claim (+22 B, 19661 -> 19683, credited
# manually). Combined: SKILL_DESLOP 2933 -> 4100 B (inside TEST-010's live
# .aai/*.prompt.md glob), AGENTS.md +43 B total (19640 -> 19683, outside the
# glob); the engine itself lives in .aai/scripts/ (no ledger cost); credited
# at the true +1210 B combined growth, inside the spec's 1900 B budget
# (spec-deslop-scope-and-unrequested-engine D8); measured headroom across
# the WHOLE ledger is 1665/2048 (V4-3: the spec's D8 prediction of 1622 was
# stale, corrected here), over the prior
# -5262 (true-up: close-regenerate-order added a +159 B itemized entry —
# .aai/SKILL_PR.prompt.md step 1b's two load-bearing lines: what the allocator
# regenerates (INDEX + overview.html/-data.json + USER_GUIDE) and the in-scope
# STAGING bullet that must ADD those pages, because staging is scope-only and
# an unstaged regenerated page ships a dead link; the allocator header/stdout
# contract, the detection predicate, the incident-replay fixtures and the
# suite-map row live outside the .aai/*.prompt.md glob, so they carry no
# ledger cost (CHANGE-0143 / spec-close-regenerate-order Spec-AC-07); measured
# 21333 -> 21492 B, inside the spec's 200 B budget, credited 1:1 so headroom
# stays 1622/2048, over the prior
# -5421 (true-up: spec-vagueness-gate added a +423 B itemized entry —
# .aai/PLANNING.prompt.md PRINCIPLE 1 gains ONE sentence: the DON'T-GUESS twin
# of "you have written a wish", carrying the canonical marker spelling, the
# blocking rule id `unresolved-clarification`, the cap of 3, the trim order and
# the five DON'T-ASK defaults; the three spec-lint rules, the specimen mask and
# the spec-freeze PRECONDITION_RULES entry live in .aai/scripts/ and the
# USER_GUIDE section outside the glob, so they carry no ledger cost
# (CHANGE-0144 / spec-vagueness-gate Spec-AC-05); measured 10227 -> 10650 B,
# inside the spec's 450 B ceiling, credited 1:1 so headroom stays 1622/2048,
# over the prior
# -5844 (true-up: followup-registry added a +200 B itemized entry —
# .aai/SKILL_CODE_REVIEW.prompt.md's WARNINGS POLICY clause (b) reworded from
# the abstract "decision id + rationale" to the concrete typed follow_up and
# its `node .aai/scripts/follow-ups.mjs add` invocation; the engine, the
# generator block, the ledger backfill and the product doc all live outside
# the .aai/*.prompt.md glob, so they carry no ledger cost (CHANGE-0142 /
# spec-followup-registry Spec-AC-07); measured 10812 -> 11012 B, exactly the
# spec D7 budget ceiling, credited 1:1 so headroom stays 1622/2048, over the
# prior
# -6044 (true-up: reporting-docs-true-up added a +598 B itemized entry —
# .aai/SKILL_DASHBOARD.prompt.md's stale 'Tokens are mostly null ... known
# gap' caveat replaced by the truthful note-parse description (shared
# usage-note.mjs grammar, D3 precedence, marker-as-TOTAL, named no-data
# panel state) + two truthful troubleshooting rows; the generator/template/
# product-doc/USER_GUIDE edits live outside the .aai/*.prompt.md glob, so
# they carry no ledger cost (CHANGE-0140 / spec-reporting-docs-true-up
# Spec-AC-05); measured 4157 -> 4755 B, credited 1:1 so headroom stays
# 1622/2048, over the prior
# -6642 (true-up: canonical-test-invocation added a +502 B itemized entry —
# .aai/AGENTS.md '### Canonical test invocation' echo subsection (+472 B
# measured, outside the live glob, credited manually at the exact delta per
# the friction-shadow-capture-wiring precedent) + six in-glob prompt
# invocation mentions gaining the canonical 'bash ' prefix (+5 B each =
# +30 B measured); the contract BODY lives on non-ledgered surfaces
# (TECHNOLOGY.md, TECHNOLOGY_TEMPLATE.md, USER_GUIDE, product doc, wrapper
# headers) and the doctor probe is script-only (CHANGE-0139 /
# spec-canonical-test-invocation Spec-AC-04); headroom 1150 -> 1622 within
# the 2048 cap, over the prior
# -7144 (true-up: update-doctor-field-report added a +66 B itemized entry for
# the SKILL_UPDATE.prompt.md step 2 relay clause — the agent surfaces the
# DOCTOR verdict (or DOCTOR-REPORT SKIP) line + report path in the short
# update report (CHANGE-0137 / spec-update-doctor-field-report Spec-AC-05);
# the update-doctor-report.mjs engine and both update-script postambles live
# outside the .aai/*.prompt.md glob, so they carry no ledger cost; measured
# 2949 -> 3015 B, inside the spec's 120 B budget, credited 1:1 so headroom
# stays 1150/2048, over the prior
# -7210 (true-up: doctor-win-selftest-f8-remediation added a +216 B itemized
# entry for the CHANGE-0135 validation F8 fix — .aai/SKILL_DOCTOR.prompt.md
# said "The 13 health-check categories" and listed only CAT-01..13 after the
# same scope grew the engine to 16 (CAT-14/15/16); corrected the count and
# category list, 3222 -> 3438 B, credited 1:1 so headroom stays 1150/2048,
# over the prior
# -8487 (true-up: universal-routines added a +2769 B itemized entry for the
# new .aai/SKILL_ROUTINE.prompt.md thin wrapper documenting the on-demand
# /aai-routine standing-routine instantiation skill
# (CHANGE-0128-universal-routines / SPEC-0115-spec-universal-routines.md
# Spec-AC-06); the routine-emit.mjs engine + the SCRYER.routine.md template
# live outside the .aai/*.prompt.md glob, so they carry no ledger cost; the
# measured deficit was 1619 B (headroom was -1619, below the required floor),
# but the credit is the file's MEASURED size (`wc -c` = 2769 B), not rounded
# down to the deficit (review-20260808T132824Z-CHANGE-0128-universal-routines.md
# NB-4: the ledger's sole purpose is an accurate credit audit trail, and
# crediting less than the true growth pins headroom artificially low);
# headroom 1150/2048, over the prior
# -11256 (true-up: CHANGE-0120-cheap-ticks added an +889 B itemized entry for
# the three deterministic-tick wirings — ORCHESTRATION --confirm + the rule-9x
# advance exception (+186, file held at 40 lines), PLANNING step 10 routed
# through spec-freeze.mjs (+237), ORCHESTRATION_PARALLEL's spec-scope-edit.mjs
# pointer (+466); the rule-9x engine, both new scripts, the docs-model content-
# hash helpers and the spec-lint half-frozen rule all live in .aai/scripts/,
# outside the live glob, so they carry no ledger cost; credited 1:1 so headroom
# stays 1150/2048, over the prior
# -11352 (true-up: CHANGE-0122-strategy-scaled-evidence added a +216 B itemized
# entry for the PLANNING step 7 evidence-by-strategy pointer, 11073 -> 11289;
# the per-strategy evidence TABLE lives in .aai/templates/SPEC_TEMPLATE.md,
# outside the live glob and the extra accounting, so it carries no ledger cost;
# credited 1:1 so headroom stays 1150/2048, over the prior
# -11568 (true-up: prompt-diet-2-safe-wins appended a -12873 B NEGATIVE
# RECLAIMED entry executing the zero-pin "safe immediate wins" rows of
# docs/analysis/unhobbling-audit.md — SKILL_WORKTREE -6019, VALIDATION -2098,
# SKILL_TDD -1860, PLANNING -1699, SKILL_LOOP -1197, no new .aai/** file and no
# extra-accounting growth — dropping the total from 1305; headroom stays
# 1530/2048. Prior lineage: 1305 after lane-intake-ceremony +189 over
# 1116; before that
# 878 (true-up: runtime-state-consolidation added a +196 B itemized entry for
# the SKILL_CODE_REVIEW.prompt.md Verdict 2 SIDECAR LIFECYCLE convention pin —
# the CONVENTION half of the shared runtime-file.mjs sidecar-lib change; the lib
# + its negative-control suite + the hitl-channel.mjs migration are script/test
# only, no ledger cost — over the prior 682 B total).
# NOTE: this branch (feat/async-hitl-platform-comments) carries THREE
# async-HITL ledger true-ups — async-hitl-platform-comments +1281, async-hitl-
# resolve-lifecycle +262, and the PR #205 5d bot-sweep async-hitl-botfix +551
# (--ref token-reuse trust guard + bracket/bare token-form clarifier); the
# earlier -2835 figure was a transplant artifact from before the resolve-
# lifecycle/botfix true-ups landed on this branch.
# Prior lineage (true-up: async-hitl-platform-comments added a +1281 B itemized entry
# for the ORCHESTRATION_HITL ASYNC CHANNEL post bullet + SKILL_HITL STEP 0
# RESUME FROM PLATFORM poll block, credited 1:1 so headroom stays 0/2048, over
# the prior -4378 total after implementation-mode-choice +854/+4774; before
# that -10006 (true-up: github-no-bots-hardening +1147 B, then +282 B bot-sweep P1 reword; itemized entries for
# the SKILL_PR.prompt.md step 5/5d reviewer_bots-gated bot sweep + bounded-wait
# rule, 16740 -> 17887 B, credited 1:1 so headroom stays 106/2048, over the
# prior -11435 total; before that core-prompt-diet retired -3247 B via a NEGATIVE RECLAIMED
# entry — folding 4 cross-prompt duplications (FRICTION HOOK, PYTHON MONTY
# SCRATCHPAD, PRE-HANDOFF AC-TABLE RECONCILIATION, WORKTREE GATE) into
# .aai/ROLE_COMMON.md as canonical blocks (the 4 FRICTION HOOK sites also
# keep their own literal FRICTION_PROTOCOL.md + best-effort wording per
# test-aai-friction-wiring.sh's hostile-mutation pins), deleting SKILL_TDD's
# 3 dead prose sections, trimming SKILL_LOOP's VALIDATOR INDEPENDENCE
# rationale tail to a SUBAGENT_PROTOCOL.md pointer (the CONTRACT-naming
# dispatch-payload sentence stayed verbatim per hygiene-pack TEST-082), and
# pointing 4 more script-restating sections (SKILL_LOOP POST-TICK REAP,
# SKILL_CHECK_STATE INV-14, SKILL_PR RECONCILE WORKTREE TELEMETRY, VALIDATION
# LEAK-SAFE EXECUTION, ORCHESTRATION_PARALLEL SCOPE LOCKING) at their
# scripts' headers while keeping every operative recipe/gate/exit-code line
# verbatim — shrank the live .aai/*.prompt.md glob by a measured 6442 B while
# .aai/ROLE_COMMON.md (already inside TEST-010's extra accounting) grew
# 3195 B, a net 3247 B reduction, dropping the total from -8188; before that
# (true-up: issues-skill new .aai/SKILL_ISSUES.prompt.md thin wrapper
# (3810 B) documenting the on-demand /aai-issues fetch+triage skill, credited
# at its exact size, headroom back to 815/2048 (CHANGE-0087-issues-skill);
# before that, platform-portable-pr SKILL_PR.prompt.md step 5 PLATFORM
# GATE (pr-platform.mjs) + az command set + step 5d REVIEWER-FALLBACK
# CONTRACT + GENERIC MODE loud line added +3277 B (13767 -> 17044), credited
# 1:1, headroom unchanged at 605/2048 (operator direction 2026-07-28); before
# that, journal-report-contracts retired -2132 B net (journal relax -2715, report scope-note +583; operator decisions 2026-07-28); before that, docs-hub-generator retired -6099 B via a NEGATIVE RECLAIMED
# entry — rewriting .aai/SKILL_DOCS_HUB.prompt.md (9513 B, a ~70-file LLM
# fan-out prompt that hand-authored docs/SKILL_CATALOG.html per run, drifted
# to 27/35 skills stale) down to a 3409 B script-first thin wrapper around
# the new deterministic .aai/scripts/generate-docs-hub.mjs — dropping the
# total -7254 -> -13353; before that, dashboard-refit retired -21517 B (21565 initial minus 48 B review remediation) via a NEGATIVE RECLAIMED
# entry — rewriting .aai/SKILL_DASHBOARD.prompt.md (19173 B, ~330 of 652 lines
# a stale duplicate implementation dump of generate-dashboard.mjs, plus an
# unimplemented --publish flag) down to a 4152 B script-first thin wrapper,
# and .aai/SKILL_TEST_SKILLS.prompt.md (9218 B, stale hardcoded 11-skill
# Example Output + a pytest/cargo CI snippet) down to a 2674 B wrapper around
# the real tests/skills/test-framework.sh — dropping the total from 14263 (a
# negative total is expected: the corpus has shrunk enough that no positive
# credit is owed); before that, doctor-determinize retired -7534 B via a
# NEGATIVE RECLAIMED entry — rewriting .aai/SKILL_DOCTOR.prompt.md from a
# 10697 B prose file (11 of 13 health-check categories were hand-computed
# file-existence/line-count/git-status prose) to a 3163 B thin wrapper around
# the new deterministic .aai/scripts/aai-doctor.mjs — dropping the total from
# 21738; before that, decapod-prune retired -9573 B via a NEGATIVE RECLAIMED
# entry — the deleted SKILL_DECAPOD.prompt.md's 9571 B plus 2 B residual
# reword slack — dropping the total from 31311; before that,
# state-bootstrap-template added a +286 B itemized entry for
# the SKILL_CHECK_STATE.prompt.md AUTHORITATIVE SCHEMA reword naming the new
# .aai/templates/STATE_TEMPLATE.yaml as the canonical schema source, over the
# prior 31025 B total after prompt-hash-runtime-wiring added a +131 B itemized
# entry for the SKILL_LOOP.prompt.md step 4 --prompt-hash pass-through pointer, over the
# prior 30894 B total after learned-append-gate added a +755 B itemized entry
# for the SKILL_WRAP_UP.prompt.md step 3 critic-then-gate rewrite + step 6
# cross-reference, over the prior 30139 B total after friction-capture-
# default-on added a +1881 B itemized entry for the thin FRICTION HOOK
# pointers wired into VALIDATION/REMEDIATION/SKILL_PR/SKILL_WRAP_UP naming
# FRICTION_PROTOCOL.md's new "Deterministic hook points" subsection, over the
# prior 27805 B total after pr-post-open-review-sweep added a +992 B itemized
# entry for SKILL_PR step 5d POST-OPEN REVIEW SWEEP, over the prior 26781 B
# total after prompt-dedup-canonical-includes appended a -3021 B NEGATIVE
# entry that reclaims credit no longer needed once the D5/ceremony/AC-gate
# dedup genuinely shrank the corpus, over the prior 29802 B total from
# token-capture-canary) AND equals an independent re-sum of
# JUSTIFIED_ADDITIONS. This expected total is bumped, never recomputed
# silently, each time a scope legitimately appends a ledger entry
# (LEARNED.md 2026-07-17: the true-up is definition-of-done for
# prompt-touching scopes).
test_012_growth_sum_matches_ledger() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-012 (spec TEST-001) JUSTIFIED_ADDITIONS array does not exist yet"
    return
  fi
  local ok=1 independent_sum=0 _e
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    independent_sum=$(( independent_sum + ${_e%% *} ))
  done
  # The wanted value lives in ONE shell variable; the messages interpolate it.
  # Validation round 2 of validation-defers-the-ac-flip-to-close caught the
  # PASS line still printing 859 after the pin moved to 1036 — the second time
  # this message drifted from the check. A number retyped in prose goes stale;
  # a number printed from the constant cannot.
  # intake-staleness-preflight-warning: +787 B itemized entry (staleness
  # preflight block + nine-file wiring), pin moves 7340 -> 8127.
  # release-protected-branch-fallback: +1192 B itemized entry (SKILL_RELEASE
  # exit codes 1/17/18 + the never-merge/never-publish Safety bullet), pin
  # moves 8127 -> 9319.
  # ac-table-premature-flip-recurs: +472 B itemized entry (ROLE_COMMON
  # PRE-HANDOFF AC-TABLE RECONCILIATION evidence-shape correction + the
  # --ac-flip-check self-check line), pin moves 9319 -> 9791. The entry was
  # 418 B until validation round 1 F1: the first correction named a shape the
  # guard rejects, so the bullet grew the conjunction clause (+54 B).
  # .aai/SKILL_TDD.prompt.md shrank 4 B in the same round (F2, its local
  # restatement of the evidence shape deleted) — a shrink owes no ledger line,
  # it moves TEST-010 headroom 0 -> 4/2048.
  # metrics-flush-invalidates-pr-precondition: +154 B itemized entry (the
  # SKILL_PR VALIDATION precondition bullet gains the archive-record clause
  # beside the waiver clause it already carried), pin moves 9791 -> 9945.
  # role-progress-heartbeat: +379 B itemized entry (VALIDATION.prompt.md step 5
  # gains the c3 PROGRESS HEARTBEAT sub-item -- the runnable heartbeat.mjs write
  # invocation plus its never-changes-the-verdict wording), pin moves
  # 9945 -> 10324. Headroom is unchanged at 4/2048.
  # unsigned-spec-amendment-has-no-outflow: +1621 B itemized entry, the sum of
  # the ONLY two in-glob-or-extra pointers this scope adds — .aai/ROLE_COMMON.md
  # POST-FREEZE SPEC AMENDMENT (+977 B, extra-file accounting) and
  # .aai/SKILL_PR.prompt.md step 4c AMENDMENT GATE (+644 B, the live glob). The
  # convention BODY is .aai/system/AUTONOMOUS_LOOP.md section 6a, which is
  # system/ and not corpus, so it carries no ledger cost; neither do
  # .aai/scripts/spec-amend.mjs or the new suite. Both figures were REMEASURED
  # at remediation round 1 (validation F1: the gate's own refusal named
  # remedies that leave it refusing, so both pointers were rewritten), moving
  # the credit 1129 -> 1621. Pin moves 10324 -> 11945, headroom unchanged at
  # 4/2048. Then 11945 -> 12647: live-agent-dashboard adds .aai/SKILL_LIVE.prompt.md
  # (+702 B measured, credited 1:1), headroom unchanged. Then 12647 -> 15084:
  # roadmap-driven-ride-selection, +976 B in-glob wiring + 1461 B AGENTS contract (re-measured).
  # Then 15084 -> 15657: decisions-as-menus adds the SKILL_LIVE Answering/Refusals
  # sections (+717 B measured, re-measured after the bot review).
  # Then 17581 -> 18159: simple-and-friendly-to-use adds the SKILL_PR step 5
  # NOTHING-LEFT-BEHIND GATE bullet (+578 B, measured 28320 -> 28898 with
  # /usr/bin/wc -c under plain bash), the only in-glob edit of that ride.
  # Then 18159 -> 23777: unattended-rides-human-gate-at-merge adds the D2 gate
  # move (SKILL_SHIP +1862, SKILL_LOOP +3512, SKILL_PR +244 -- sum +5618 B,
  # measured with /usr/bin/wc -c against base commit 19fe6cf8), the only
  # in-glob edits; the new unattended-gate.mjs engine + its test suite +
  # AGENTS.md's commit-gating sentence all sit outside the live glob.
  # Then 23777 -> 24559: unattended-rides-bot-review-365 (+782 B, SKILL_LOOP
  # +668, SKILL_SHIP +114) opens each chained PR before the next ref.
  # Then 24559 -> 25283: friction-publish-hides-required-followup (+724 B,
  # SKILL_FEEDBACK_UPSERT.prompt.md new "After a confirmed publish" section)
  # states the required-followup convention; headroom was already positive
  # (2046/2048) before this entry, so it is credited for accounting truth,
  # not to rescue TEST-010.
  # Then 25283 -> 26515: standing-merge-authorization-in-canon (+1232 B,
  # SKILL_PR step 6 + SKILL_SHIP step 6 standing-authorization clauses, PR #375).
  # Then 26515 -> 26731: standing-merge / ROLE_COMMON --verdict (+216 B, SPEC-0178).
  # Then 26731 -> 26928: test-framework-sweep-select-suites-truing (+197 B,
  # SKILL_TDD.prompt.md Phase 4 step 0 names select-suites.mjs, Spec-AC-16).
  # Then 26928 -> 29362: change-0180-mechanism-armed (+2434 B, review NB-10 --
  # SKILL_PR.prompt.md --pin/--expect-branch wiring + SKILL_WORKTREE.prompt.md
  # session-lock acquire/release; validation round 4 F-7 folded in: SKILL_PR
  # step 0 also claims the session lock for a shared-EXISTING checkout and
  # step 5's true end releases it, +789 B over the round-3 measurement).
  # Then 29362 -> 30394: round-8-session-lock-ppid-owner (+1032 B, PR #381
  # Codex P1 fu-session-lock-oneshot-pid -- every session-lock.mjs
  # acquire/release in SKILL_WORKTREE.prompt.md and SKILL_PR.prompt.md
  # rekeyed from --pid "$$" to --pid "$PPID", plus the honest degrade-to-
  # advisory limit explained at each site).
  # Then 30394 -> 31620: dispatch-state-sweep D9/D10 (+1226 B, merged from main) -- SKILL_PR
  # step 5 post-push watch-ci.mjs pointer (+173), the three uncarved-lane
  # files reconciled to the D1 sole-agent carve (SKILL_CODE_REVIEW +145,
  # SKILL_WORKTREE +480, METRICS_FLUSH +107 net after folding onto the
  # FALLBACK line to hold TEST-011's 45-line wrapper ceiling without losing
  # TEST-013's "state.mjs is absent" pin), and STATE_FALLBACK.md's hand-edit
  # path reconciled as never a subagent's second door (+321, one of the
  # three extras). check-dispatch-text.mjs, watch-ci.mjs and the
  # SUBAGENT_PROTOCOL.md rule additions sit outside the live glob and its
  # extras, no ledger cost.
  # Then 31620 -> 31803: dispatch-state-sweep validation-round1 B2 remediation
  # (+183 B) -- SKILL_PR step 4c actually gains the clear-focus --ref <slug>
  # line after close-work-item.mjs (D3's own non-inertness clause, missing
  # in round 1), credited 1:1, headroom unchanged at 2046/2048.
  # Then 31803 -> 32826: mutation-gate-for-tests D13 (+1023 B) -- SKILL_TDD
  # GREEN step 3 + BLOCK line name the mutation-run.mjs RED obligation,
  # VALIDATION step 5g gains the --replay re-run sentence, ROLE_COMMON's
  # evidence rule names the record path shape plus its own runnable
  # mutation-run.mjs --replay command, SKILL_PR's AMENDMENT GATE bullet is
  # corrected for D11's second violation class, credited 1:1, headroom
  # returns to 2046/2048.
  # Then 32826 -> 35185: close-ceremony-sweep Spec-AC-32 ride-wide true-up
  # (+2359 B, ONE entry for the whole 12-run ride) -- VALIDATION.prompt.md
  # +277 B (run 5, Spec-AC-16 Evidence-shape wording), SKILL_PR.prompt.md
  # +1962 B net across three runs (run 7 +836 Spec-AC-20 restamp invocation,
  # run 10 +717 Spec-AC-30 commit verification + shared-page push check, run
  # 12 +409 Spec-AC-33/34 step 5d sweep-record commands), SKILL_INTAKE.prompt.md
  # +120 B net (run 9, Spec-AC-25 -- a duplicate invocation line removed but
  # replaced by a longer non-repeating sentence). Credited 1:1, headroom
  # returns to 2046/2048.
  # Then 35185 -> 35417: close-ceremony-sweep validation-round1 B2b
  # remediation (+232 B) -- SKILL_PR.prompt.md step 6 gains a SWEEP CHECK
  # bullet naming lane-gate.mjs --sweep-check --pr <n> as an explicit
  # pre-merge command so Spec-AC-34's gate runs whether or not the Claude
  # hooks overlay is installed. Credited 1:1, headroom stays 2046/2048.
  # Then 35417 -> 36633: original-request-outcome-backcheck D1-D3; then
  # 36633 -> 37073: its resume-routing remediation; then 37073 -> 37090:
  # required text-pin remediation; then 37090 -> 38157: its final-head
  # pre-completion tree-staleness gate remediation (+1067 B); then
  # 38157 -> 38887: validation-handoff remediation (+730 B).
  # Rebased onto main 2026-09-28: the seven entries below were recorded
  # against 35417 on main and are restated here from 38887, the total
  # this branch's own five entries left behind.
  # Then 38887 -> 39290: update-installs-ref-guard-undisclosed Spec-AC-08
  # (+403 B, TEST-622) -- .aai/SKILL_UPDATE.prompt.md step 4 rewritten to
  # name both installed hooks (AAI:INDEX-AUTOGEN, AAI:REF-GUARD), the
  # ref-guard's refs/heads/main + AAI_GIT_WRITE=1 effect and the
  # --decline-ref-guard escape, replacing the pre-commit-only safety
  # sentence fact 4 named as the stale contract. Credited 1:1, headroom
  # stays 2046/2048.
  # friction-channel-sweep validation-round1 B2 remediation: 39290 -> 40312
  # (+1022 B) crediting .aai/SKILL_FEEDBACK_UPSERT.prompt.md's Safety model /
  # "After a confirmed publish" rewrite so the prompt states the certified-
  # prose analysis-comment write Spec-AC-06 actually ships, instead of the
  # prior "only prints, never runs" text. Credited 1:1, headroom stays
  # 1942/2048 (TEST-010).
  # friction-channel-sweep code-review remediation3 BLOCKING fix: 40312 ->
  # 40508 (+196 B) crediting .aai/SKILL_WRAP_UP.prompt.md step 3's new
  # session-marker self-mark / --guard override sentence (learned-append.mjs
  # now emits a conforming [local]/[guard -> <id>] marker when its default
  # EOF insertion lands under the file's last "## Session ..." heading, so
  # the writer this ride ships can satisfy the lint this ride ships).
  # Credited 1:1, headroom stays 1942/2048 (TEST-010).
  # Then 40508 -> 40682: friction-channel-sweep PR #394 bot review remediation
  # F4 (+174 B) -- .aai/SKILL_FEEDBACK_TRIAGE.prompt.md's Report section states
  # the SIGNAL_FLOOR gate on the recurrence bonus (a zero-signal cluster
  # scores 0 no matter how often it recurs) instead of the flat
  # impact+confidence+reproducible+recurrence sum the code no longer
  # implements. Credited 1:1, headroom stays 1942/2048 (TEST-010).
  # Then 40682 -> 40814: canon-is-a-build-artifact run 2 (Spec-AC-07/D8)
  # (+132 B) -- .aai/ORCHESTRATION.prompt.md step 2's one runnable
  # canon.mjs build command line TEST-684 extracts and executes. Credited
  # 1:1, headroom stays 1942/2048 (TEST-010).
  # Then 40814 -> 41232: canon-is-a-build-artifact run 3 (Spec-AC-13)
  # (+418 B) -- .aai/VALIDATION.prompt.md's round-cap rule gains STANDING
  # DECISION (a) (owner decision wave-2-roadmap, 2026-09-12), the citation
  # canon.mjs check --section decision_citations now resolves. Credited
  # 1:1, headroom stays 1942/2048 (TEST-010).
  # Then 41232 -> 41332: roadmap-takes-direction run 3 (Spec-AC-16) (+100 B)
  # -- .aai/AGENTS.md Operator contract rule 4 gains one sentence naming
  # `roadmap-propose.mjs bind` and `roadmap-propose.mjs harvest`, kept to
  # the tight 106 B of remaining headroom (AGENTS.md sits outside TEST-010's
  # live glob, so this credit adds to headroom with no offsetting shrink).
  # Credited 1:1, headroom moves 1942 -> 2042/2048 (TEST-010).
  # Then 41332 -> 42134: prompts-invoke-wsl-bash-on-windows (+802 B) —
  # Windows `.ps1` literal beside POSIX bash in the listed skill prompts.
  # Then 42134 -> 42626: same ride review B1 (+492 B) — SKILL_TEST_SKILLS
  # Usage fence and VALIDATION c2 sweep routed through the wrapper pair.
  # Then 42626 -> 43259: same ride Codex P1 reap pair (+633 B) — LOOP /
  # VALIDATION / BOOTSTRAP name aai-reap-tests.ps1 plus the PowerShell epoch.
  # Then 43259 -> 43990: strategy-unscoped-from-current-focus SPEC-0192
  # (+731 B) -- STALE BINDING bullets on SKILL_TDD / IMPLEMENTATION /
  # VALIDATION (Spec-AC-06). Credited 1:1 at the measured 731 B.
  # Then 43990 -> 44246: same ride Spec-AC-07 intake bind (+256 B) --
  # PLANNING skip-only-when-matching-ref (+227) and SKILL_INTAKE --ref (+29).
  # Then 44246 -> 44405: TEST-010 independently measured a 159 B floor
  # remainder (after=351864, new-files=19399, credit=42319, net=28513).
  # Then 44405 -> 44763: Codex P2 parallel stale-binding (+358 B) —
  # ORCHESTRATION_PARALLEL applies the same non-null ref mismatch → undecided.
  # Then 44763 -> 44861: rebase onto merged 403+404 TEST-010 floor remainder
  # (+98 B) — independent deficit after=354247 extra=19399 credit=44763.
  # Then 44861 -> 45687: downstream-rides-ask-no-governance-questions
  # (+826 B) -- SKILL_SHIP 1a/AUTOPILOT DEFAULT 5/step 6/STRICT RULES lines (+659),
  # SKILL_PR AMENDMENT GATE sentence (+84), ROLE_COMMON POST-FREEZE clause
  # (+83). AUTONOMOUS_LOOP 6a and AGENTS rule 4 are outside the glob.
  # Measured under bash with /usr/bin/wc against HEAD, credited 1:1 at zero
  # headroom (TEST-010).
  # Then 45687 -> 50036: roadmap-serves-downstream-projects (+4349 B, validation-round remediation +545 B over the first 3804) --
  # new SKILL_ROADMAP.prompt.md plus SKILL_SHIP INPUT/1a/step 6 and SKILL_PR
  # step 4c lines; AGENTS rule 4 is outside the glob. Measured under bash with
  # /usr/bin/wc against the merge-base, credited 1:1 (TEST-1336).
  # Then 50036 -> 50333: amendment-class-partition (+297 B) -- .aai/ROLE_COMMON.md
  # 6843 -> 7140, the POST-FREEZE block naming --class contract|measurement.
  # ROLE_COMMON.md is inside TEST-010's extra accounting, so the growth is a
  # MEASURED cost; AUTONOMOUS_LOOP 6a (the convention body) and spec-amend.mjs
  # are outside both the glob and the accounting, and SKILL_PR is untouched.
  # Measured under plain bash with /usr/bin/wc -c against 1ffc03de, credited
  # 1:1 (TEST-1372). configurable-merge-policy-lanes (TEST-1531, Spec-AC-22)
  # adds +90 B (SKILL_PR.prompt.md +72, SKILL_SHIP.prompt.md +18), measured
  # against base 64f2595f, credited 1:1 so the pin moves 50333 -> 50423.
  # Then 50423 -> 50633: configurable-merge-policy-lanes validation-round1
  # remediation NB-1/NB-4 (+354 B, SKILL_PR.prompt.md 35467 -> 35821); the
  # pre-scope 144 B headroom absorbs 144 of it, 210 B credited 1:1.
  # Then 50633 -> 50754: configurable-merge-policy-lanes code review round 7
  # N7 remediation (+121 B, SKILL_PR.prompt.md 35821 -> 35942, the lane-merge
  # command gains its required PR number); zero headroom standing, credited
  # 1:1 (ledger key configurable-merge-policy-lanes-r7).
  # Then 50754 -> 50976: configurable-merge-policy-lanes external review
  # response (Codex, PR #430 P1) (+222 B, SKILL_PR.prompt.md 35942 -> 36164,
  # the lane-merge paragraph names the new mergeStateStatus/autoMergeRequest
  # gate); zero headroom standing, credited 1:1 (ledger key
  # configurable-merge-policy-lanes-codex-p1).
  # Then 50976 -> 51184: configurable-merge-policy-lanes validation round 10
  # B1 remediation, the merge-queue half of Codex P1 (+208 B,
  # SKILL_PR.prompt.md 36164 -> 36372, the lane-merge paragraph now states
  # precisely what an allowed verdict proves instead of the round-9
  # overclaim); zero headroom standing, credited 1:1 (ledger key
  # configurable-merge-policy-lanes-round10).
  # Then 51184 -> 51242: configurable-merge-policy-lanes validation round 11
  # NB-1 remediation (+58 B, SKILL_PR.prompt.md 36372 -> 36430, the "proves
  # exactly three things" sentence scoped to the auto-merge/merge-queue
  # concern); zero headroom standing, credited 1:1 (ledger key
  # configurable-merge-policy-lanes-round11-b1).
  # Then 51242 -> 51978: roadmap-maintenance-budget-advisory Spec-AC-14/15
  # D12 (+736 B: SKILL_ROADMAP.prompt.md 3020 -> 3434, +414 B, the advisory
  # budget pick; SKILL_SHIP.prompt.md 7714 -> 8036, +322 B, the
  # propose_maintenance one-menu relay); zero headroom standing, credited 1:1
  # (ledger key roadmap-maintenance-budget-advisory).
  # Then 51978 -> 52109: roadmap-maintenance-budget-advisory validation
  # round 1 B1 remediation (+131 B, SKILL_SHIP.prompt.md 8036 -> 8167) --
  # option (2)'s `alternative` routing is corrected to say it is handled
  # exactly as if `next --json` had answered it directly, instead of the
  # ambiguous "any other answer below" link that fell through to the
  # printed-verbatim/stop catch-all; zero headroom standing, credited 1:1
  # (ledger key roadmap-maintenance-budget-advisory-round1-b1).
  # Then 52109 -> 52988: post-validation-pushes-reuse-test-results
  # Spec-AC-11 / D6 (+879 B: one LOCAL EVIDENCE: line in each of
  # VALIDATION.prompt.md, SKILL_TDD.prompt.md and SKILL_PR.prompt.md, 293 B
  # each); zero headroom standing, credited 1:1 (ledger key
  # post-validation-pushes-reuse-test-results).
  # Then 56418 -> 59467: directed-merge-and-post-merge-cleanup Spec-AC-10
  # (+3049 B: the new SKILL_MERGE.prompt.md 0 -> 2909 plus the SKILL_PR step 6,
  # SKILL_SHIP step 6 and SKILL_WORKTREE cleanup pointers, -50 + 88 + 102 B);
  # zero headroom standing, credited 1:1 (ledger key
  # directed-merge-and-post-merge-cleanup).
  # Then 59467 -> 59970: directed-merge-and-post-merge-cleanup round 1
  # remediation (+503 B: SKILL_MERGE.prompt.md 2909 -> 3412, the owner's
  # direction forwarded to the engine and the PowerShell lock pid); zero
  # headroom standing, credited 1:1 (ledger key
  # directed-merge-and-post-merge-cleanup-round1).
  # Then 59970 -> 60008: directed-merge-and-post-merge-cleanup round 2
  # remediation (+38 B: SKILL_MERGE.prompt.md 3412 -> 3450, the bash block
  # builds the --direction pair with set -- so it is two words under zsh too);
  # zero headroom standing, credited 1:1 (ledger key
  # directed-merge-and-post-merge-cleanup-round2).
  # Then 60008 -> 60568: merge-direction-signs-amendments Spec-AC-06 / D10
  # (+560 B: ROLE_COMMON +141, SKILL_MERGE +161, SKILL_SHIP +95, SKILL_PR +163;
  # the owner's merge direction signs the ride's contract amendments); zero
  # headroom standing, credited 1:1 (ledger key merge-direction-signs-amendments).
  # Then 60568 -> 60907: merge-cleanup-submodule-worktree Spec-AC-07 / D6
  # (+339 B: SKILL_MERGE.prompt.md 3611 -> 3950, relay the cleanup blocked: and
  # REFUSE/STOPPED lines verbatim, never finish a step by hand); zero headroom
  # standing, credited 1:1 (ledger key merge-cleanup-submodule-worktree).
  # Then 60907 -> 61186: merge-cleanup-delete-remote-branch Spec-AC-07 / D10
  # (+279 B: SKILL_MERGE.prompt.md 3950 -> 4229, run the block unwrapped, remote
  # branch deleted by lease or relayed, $env:AAI_GIT_WRITE = $null); zero headroom
  # standing, credited 1:1 (ledger key merge-cleanup-delete-remote-branch).
  # Then 61186 -> 55605: pr-ceremony-fewer-commits DEBT-0014 / SPEC-0227
  # (-5581 B: SKILL_PR.prompt.md 38075 -> 32494, prompt diet eliminates ceremony loops);
  # retired credit reclaimed 1:1, headroom returns to 340/2048.
  # Then 55605 -> 55864: release-notes-gate Spec-AC-03
  # (SKILL_PR.prompt.md 32494 -> 32753, +259 B), credited 1:1.
  # Then 55864 -> 55944: release-notes-gate-merge-base
  # (SKILL_PR.prompt.md 32753 -> 32833, +80 B), credited 1:1.
  # Then 55944 -> 56836: git-platform-detected-at-bootstrap (SKILL_BOOTSTRAP +442 B,
  # SKILL_MERGE +450 B incl. the NB-1 exit outcomes and r2-NB-1 re-run wording), credited 1:1 (cap 900 B).
  # Then 56836 -> 57083: release-command-finish (+247 B SKILL_RELEASE, c9a04429 base).
  # Then 57083 -> 57344: intake-closing-questions-as-one-menu (+261 B SKILL_INTAKE/INTAKE_COMMON, cap 900 B).
  # Then 57344 -> 57793: intake-closing-questions-as-one-menu-round1 (+449 B option cap + six-block per-type pointers, Codex PR #483).
  # Then 57793 -> 57901: slim-standing-role-context (+108 B SKILL_REPLAY step 3a history search, measured against 01de2119).
  # Then 57901 -> 58478: ride-state-handoff-to-worktree (+577 B SKILL_WORKTREE step 4 and setup comments, SKILL_SHIP default 2; cap 900 B).
  # Then 58478 -> 62478: cheap-transitions-slice (RECHECK_DELTA.prompt.md 0 -> 3498 B with the output contracts, the
  # security_relevant marker line in VALIDATION and SKILL_CODE_REVIEW, the --recheck delta and ref_id clause in ORCHESTRATION,
  # the canon pointer in ORCHESTRATION_PARALLEL, the recheck.fallback clause at the SKILL_LOOP capture step; measured deficit
  # 4000 B by TEST-010 (2518 B at delivery plus 1361, 60 and 61 B of remediation rounds 1 to 3), credited 1:1; SUBAGENT_PROTOCOL.md is outside TEST-010's glob and
  # carries no credit, so the round 4 and 5 SUBAGENT_PROTOCOL credits are withdrawn, review r6 NB-15).
  # Then 62478 -> 62785: cheap-transitions-slice-round6 (+307 B: the needs_full_recheck exception in ORCHESTRATION and the
  # matching RECHECK_DELTA sentence, measured deficit by TEST-010 against ba552b89, credited 1:1).
  # Then 62785 -> 63094: recheck-verdict-binding (+309 B: check-role-output.mjs --recheck-mode and the merge-nothing clause in
  # ORCHESTRATION (+77 B) and ORCHESTRATION_PARALLEL (+230 B) plus 1 B each from the default-on rewording, measured against 59ee0ff2, credited 1:1).
  # Then 63094 -> 63917: merge-cleanup-resolves-framework-friction (+823 B: SKILL_MERGE step 1 and 2 route OUTCOME lines, step 3 relays the
  # plain-language lines, both blocks pass AAI_DECIDE; measured against fb171891, credited 1:1; AGENTS.md rule 2 is outside the glob, no credit).
  # Then 63917 -> 64324: codex-usage-missing-from-run-budgets (+407 B: SKILL_LOOP step 2f Codex budget paragraph; measured against f8614f67, credited 1:1).
  # Then 64324 -> 64396: watch-ci-reread-refresh-and-p3-cleanup (+72 B: SKILL_PR step 3b names user-facing docs as shipped; measured against 7d38415a, credited 1:1).
  # Then 64396 -> 65249: ride-status-and-resume (+853 B: SKILL_SHIP INPUT acts on the probe resume: line and step 5, SKILL_PR step 5, SKILL_LOOP summary name ride-status.mjs, SHIP INPUT stops on state_invalid; measured against 51840bde, credited 1:1).
  # Then 65249 -> 65792: precise-suite-evidence-reuse (+543 B: SKILL_VERIFY Reuse exception paragraph, VALIDATION step 5 c2 sentence; measured against 773557ee, credited 1:1).
  # Then 65792 -> 64288: retire-legacy-migrations (-1504 B: SKILL_CANONICALIZE.prompt.md 1950 -> 446 B retirement notice; measured against 1519b8d0, RECLAIMED 1:1).
  # Then 64288 -> 64221: retire-shell-loop-runner (-67 B: SKILL_LOOP.prompt.md line 4 -28 B and BOOTSTRAP_DIFF.prompt.md line 7 -39 B stop naming the retired shell runner; measured against 8293605d, RECLAIMED 1:1).
  # Then 64221 -> 64584: factory-round-cap ORCHESTRATION step 3 (+363 B: review_round_cap relay and the standing-a round_extension command; one existing line grown, 45 lines kept; measured at headroom 0, credited 1:1).
  # Then 64584 -> 65064: factory-round-cap D-CANON (+480 B: VALIDATION c2, REMEDIATION, SKILL_CODE_REVIEW, SKILL_VERIFY name the counted cap, the backed bar and the sweep-plan; measured at headroom 0, credited 1:1; AGENTS.md is outside the .aai/*.prompt.md glob and is not part of this sum).
  # Then 65064 -> 65274: factory-round-cap remediation (+210 B: VALIDATION c2 names the append-event full_sweep flags +60 B, SKILL_TDD step 0 defers the one full sweep to final validation +150 B; credited 1:1).
  # Then 65274 -> 65355: factory-round-cap review fold (+81 B: VALIDATION c2 full append-event commands +77 B, SKILL_TDD step 0 contradiction removed +4 B; credited 1:1).
  # Then 65355 -> 65502: round-cap-hardening (+147 B: REMEDIATION step 4 one-call two-block reset and the exit 5 stop +129 B, ORCHESTRATION step 4 one reset-block call per failed block +18 B; 45 lines kept; credited 1:1).
  # Then 65502 -> 65945: model-effort-routing (+443 B: SKILL_LOOP, ORCHESTRATION_PARALLEL, SKILL_SHIP effort wiring; credited 1:1; AC-13 true-up adds the rest).
  # Then 65945 -> 66423: model-effort-routing Spec-AC-12 (+478 B: VALIDATION evidence-digest dial rule; credited 1:1).
  # Then 66423 -> 66523: model-effort-routing digest-clean remediation (+100 B: VALIDATION +29, SKILL_LOOP +71; credited 1:1).
  # Then 66523 -> 66791: archive-ledger-check (+268 B: SKILL_WORKTREE Cleanup step 2 metrics-flush --recover-archives --include-focus line, its pull-main-first comment and the Safety bullet naming it; credited 1:1).
  # Then 66791 -> 67057: effort-direct-append (+266 B: ROLE_COMMON direct-append --effort-applied direct and --requested-effort, SKILL_LOOP step 4 direct value and its precedence; credited 1:1).
  # Then 67057 -> 67480: pr-ceremony-friction-fixes (+423 B: SKILL_PR steps 4 and 5b --sync-ready wiring +284 B, VALIDATION step 6 evidence-name sentence +139 B; credited 1:1).
  # Then 67480 -> 67702: bootstrap-on-node (+222 B: SKILL_BOOTSTRAP Default Path gains the two PowerShell launcher lines and the Node.js 22 sentence; measured against 34fad51b; credited 1:1).
  # Then 67702 -> 67884: update-on-node (+182 B: SKILL_UPDATE step 1 launcher/Node.js 22 sentence and step 3 exit 1 bullet; measured against 30c983ef; credited 1:1).
  # Then 67884 -> 68174: pre-commit-installer-on-node (+290 B: SKILL_UPDATE step 4 paragraph names the installer module, Node.js 22, the three hooks and the check-every-slot refusal; measured against bf0148d6; credited 1:1).
  # Then 68174 -> 68749: onboarding-tech-contract-and-lint-gaps (+575 B: TECH_EXTRACT steps 1 and 8 fresh-project path +318 B, SKILL_BOOTSTRAP ESLint 8 pin sentence and Technology contract report bullet +257 B; measured against 5f02b0e5; credited 1:1).
  # Then 68749 -> 69585: skill-description-canonical-prompt-pointer (+836 B: SKILL_SHIP default 2 HITL-7 park and the END-OF-TURN INVARIANT rule; measured against 5f02b0e5; credited 1:1).
  # Then 73984 -> 74549: codex-ship-operator-experience-pr-remediation (+565 B, credited 1:1).
  # Then 74549 -> 75408: codex-ship-operator-experience-handoff-remediation (+859 B, credited 1:1).
  # CSV intake and draft reuse add 2205 B over 75408: prompts +379 B and
  # the shared INTAKE_COMMON.md extra surface +1826 B.
  # Form resubmission adds 9 B net (prompt glob -97 B, INTAKE_COMMON.md +106 B).
  # Evidence-first intake adds 471 B net.
  # The intake router fallback pointer adds 25 B.
  # The risk-based test plan adds 926 B.
  # Then 80448 -> 80899: nested-ride-stalls-on-background-child (+451 B: SKILL_SHIP +139, SKILL_LOOP +116, SKILL_ISSUES +115, ROLE_COMMON +81; measured against e19768e3; credited 1:1).
  # Then 80899 -> 81635: shared-worktree-moves-another-agents-head (+736 B SKILL_PR write guard, credited 1:1).
  # Then 81635 -> 81689: nested-wait-in-subagent-contract (+54 B VALIDATION step 5 c2 foreground-wait pointer, credited 1:1; SUBAGENT_CONTRACT +282 B is outside the glob).
  # Then 81689 -> 82093: decision-menu-options-parser (+404 B: HITL parks pass --option; measured against 19a4cd7b; credited 1:1).
  # Then 82093 -> 82182: release-promotion-followups (+89 B SKILL_RELEASE Promotion refusal list: four causes the code already raises; credited 1:1).
  # Then 82182 -> 82624: aai-attribution-footer (+442 B: SKILL_PR +302, SKILL_ISSUES +95, SKILL_SHIP +45; measured against 2814cad3; credited 1:1).
  # Then 82624 -> 82844: pr-docs-audit-blocks-on-base-findings (+220 B SKILL_PR NOTHING-LEFT-BEHIND GATE outside-diff sentence; measured against f32ab4cd; credited 1:1).
  # Then 82844 -> 83597: pr-fast-lane-existing-commit (+753 B SKILL_PR existing-commit qualification, --record, ## Lane level source and the step-5 LANE timing wording; measured against f32ab4cd; credited 1:1).
  # Then 83597 -> 83830: azure-pr-description-over-limit (+233 B SKILL_PR step 5 Azure create and body edit through platform.mjs pr-create/pr-edit; measured against f32ab4cd; credited 1:1).
  # Then 83830 -> 85127: autonomy-setting-auto-picks-recommended (+1297 B: SKILL_SHIP +226, SKILL_INTAKE +178, SKILL_LOOP +191, SKILL_HITL +702; measured against 93d428f4; credited 1:1).
  # Then 85127 -> 85208: autonomy-setting-auto-picks-recommended ORCHESTRATION step 3 autonomy_high_split relay (+81 B; one line grown, 45 lines kept; credited 1:1).
  # Then 85208 -> 85835: feedback-upsert-agent-drafted-description (+627 B SKILL_FEEDBACK_UPSERT Safety model --propose agent-draft rule and Run block; measured against ebf67230; credited 1:1).
  # Then 85835 -> 86848: stale-state-work-items-warning (+1013 B: SKILL_CHECK_STATE +737 INV-15 and report row, SKILL_PR +276 STALE WORK ITEMS precondition; measured against ca113e6e; credited 1:1).
  # Then 86848 -> 87253: ride-cleanup-labelled-resources (+405 B SKILL_WORKTREE Cleanup Worktree sub-step 3b, block-bounded ref read after review NB-3; measured against 93d428f4 with /usr/bin/wc -c; credited 1:1).
  # Then 87253 -> 88230: intake-lands-on-main (+977 B: SKILL_INTAKE +972 default submission with auto-merge and --local, INTAKE_COMMON +5; measured against 015e130a with /usr/bin/wc -c; credited 1:1; the AGENTS.md +232 B exception is outside the TEST-010 accounting and uncredited, keeping headroom 0).
  # Then 88230 -> 92130: intake-confirmed-scope (+3900 B: PR #705 review adds the grandfathered sentence to ROLE_COMMON, IMPLEMENTATION and REMEDIATION (+82 each, +246); eight INTAKE_*.prompt.md SHARED POLICY lines +20 each (+160, measured against f5242b5d), INTAKE_COMMON +953, SKILL_INTAKE +153, SKILL_SHIP +405, PLANNING +350, VALIDATION +386, SKILL_CODE_REVIEW +313, ROLE_COMMON +526, IMPLEMENTATION +168, REMEDIATION +240; AUTONOMOUS_LOOP +173 is outside the glob; measured against a8f4b65c with /usr/bin/wc -c; credited 1:1).
  # Then 92130 -> 92222: review-scope-generated-paths (+92 B SKILL_CODE_REVIEW confirmed-scope row mirrors VALIDATION step 3b's test, evidence or generated file allowance; measured against 92ded295 with /usr/bin/wc -c; credited 1:1).
  # Then 92222 -> 92472: intake-merge-fallback (+250 B: SKILL_INTAKE STEP 2.65 wait-and-merge fallback and the intake.merge setting; measured against f5242b5d with /usr/bin/wc -c; credited 1:1).
  # Then 92472 -> 93738: product-doc-on-every-path (+1266 B: SKILL_PR +1028, SKILL_SHIP -419, PLANNING +168, INTAKE_COMMON +489; measured against c1e427ac with /usr/bin/wc -c; credited 1:1; the AGENTS.md +109 B is outside the TEST-010 accounting and uncredited, as intake-followups).
  # No move for intake-followups: its .aai/AGENTS.md +98 B (24774 -> 24872, the intake PR sentence matches the merge fallback and intake.merge; measured against b5c6e917 with /usr/bin/wc -c) is outside the TEST-010 accounting and uncredited, as intake-lands-on-main's +232 B, keeping headroom 0 (TEST-2824); TEST-769's AGENTS.md ceiling still bounds it.
  # Then 93738 -> 94175: product-doc-translations (+437 B SKILL_PR step 3c translation sentence; measured against f18b3f25 with /usr/bin/wc -c; credited 1:1).
  # Then 94175 -> 94427: intake-push-to-main (+252 B SKILL_INTAKE STEP 2.65 push first, renumbered retry, non-blocking PR fallback and intake.merge push; measured against d55a98da with /usr/bin/wc -c; credited 1:1; the AGENTS.md +15 B is outside the TEST-010 accounting and uncredited, as intake-followups).
  # Then 94427 -> 94767: bootstrap-partial-and-tech (+340 B SKILL_BOOTSTRAP: partial-write safety rule, Not written report bullet, closing /aai-tech menu; measured against 2a76165f with /usr/bin/wc -c; credited 1:1).
  # Then 94767 -> 94955: update-prunes-stale-remote-branches (+188 B SKILL_UPDATE step 2 relays the Remote branch cleanup lines or the REMOTE-PRUNE SKIP line and says no branch is deleted; measured against d0ea9a01 with /usr/bin/wc -c; credited 1:1).
  # Then 94955 -> 95176: flow-metrics-waits-stalls-ci (+221 B SKILL_MERGE step 2 records the merged PR's CI metrics with ci-metrics.mjs; measured against 8d02fa63 with /usr/bin/wc -c; credited 1:1).
  # Then 95176 -> 95683: pr-resume-identity (+382 B SKILL_PR and +125 B SKILL_SHIP).
  # Then 95683 -> 98755: tests-audit-with-remediation (+3072 B, new SKILL_TESTS_AUDIT.prompt.md; measured against cbddc657 with /usr/bin/wc -c; credited 1:1).
  # Then 98755 -> 99107: worktree-decision-bound-to-ride (+352 B: ROLE_COMMON +107, SKILL_WORKTREE +101, SKILL_CODE_REVIEW +56, SKILL_CHECK_STATE +54, STATE_FALLBACK +34; measured against a5f92176 with /usr/bin/wc -c; credited 1:1).
  # Then 99107 -> 99257: large-ledger-loses-committed-lines (+150 B SKILL_PR step 2b exit 3 bullet; measured against 16457c03 with /usr/bin/wc -c; credited 1:1).
  # Then 99993 -> 100145: question-is-a-menu-guard (+152 B ROLE_COMMON OPERATOR INTERACTION; measured against 683bd141 with /usr/bin/wc -c; credited 1:1).
  # Then 100145 -> 100397: typed-scope-and-waiver-writes (+252 B: SKILL_HITL +84, SKILL_PR +81, STATE_FALLBACK +72, PLANNING +15; measured against e5437af3 with /usr/bin/wc -c; credited 1:1).
  # Then 100397 -> 103962: security-audit-with-remediation (+3565 B, new SKILL_SECURITY_AUDIT.prompt.md; measured against a3fd3f8a with /usr/bin/wc -c; credited 1:1).
  # Then 103962 -> 104091: inherited-workspace-files (+129 B SKILL_PR step 5 files_inherited sentence; measured against 7a95189f with /usr/bin/wc -c; credited 1:1).
  # Then 104091 -> 104298: state-commands-silent-harm (+207 B: TECH_EXTRACT +118, STATE_FALLBACK +89; measured against 4ad446f1 with /usr/bin/wc -c; credited 1:1).
  # Then 104298 -> 104320: first-impression-after-install (+22 B SKILL_META names Grok Build (formerly Cursor); measured against 8069f8e7 with /usr/bin/wc -c; credited 1:1).
  # Then 104320 -> 103874: delete-retired-launchers (-446 B SKILL_CANONICALIZE.prompt.md deleted; measured against bf894a3c with /usr/bin/wc -c; RECLAIMED 1:1).
  # Then 103874 -> 103883: azure-watch-ci (+9 B SKILL_PR step 5 names Azure in the watch line; measured against ca24ef64 with /usr/bin/wc -c; credited 1:1).
  local want_growth=103883
  if [[ "$JUSTIFIED_GROWTH_BYTES" -ne "$want_growth" ]]; then
    log_info "TEST-012 (spec TEST-001): JUSTIFIED_GROWTH_BYTES=$JUSTIFIED_GROWTH_BYTES (want $want_growth)"
    ok=0
  fi
  if [[ "$independent_sum" -ne "$JUSTIFIED_GROWTH_BYTES" ]]; then
    log_info "TEST-012 (spec TEST-001): independent re-sum=$independent_sum != JUSTIFIED_GROWTH_BYTES=$JUSTIFIED_GROWTH_BYTES"
    ok=0
  fi
  # spec-slim-standing-role-context TEST-010 (Spec-AC-07): the SKILL_REPLAY step
  # 3a growth (history path search) is credited by exactly one ledger entry whose
  # byte value equals the MEASURED growth over the base blob at 01de2119.
  local replay_base_sha="01de211960bf3df94c70da2d98d3a6fb81f50528" replay_entry="" replay_now replay_then
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    case "$_e" in *" slim-standing-role-context "*) replay_entry="${_e%% *}" ;; esac
  done
  if git -C "$PROJECT_ROOT" cat-file -e "$replay_base_sha:.aai/SKILL_REPLAY.prompt.md" 2>/dev/null; then
    replay_then="$(git -C "$PROJECT_ROOT" show "$replay_base_sha:.aai/SKILL_REPLAY.prompt.md" | wc -c | tr -d ' ')"
    replay_now="$(wc -c < "$PROJECT_ROOT/.aai/SKILL_REPLAY.prompt.md" | tr -d ' ')"
    if [[ -z "$replay_entry" ]]; then
      log_info "TEST-012 (slim-standing-role-context TEST-010): no slim-standing-role-context ledger entry (SKILL_REPLAY grew $(( replay_now - replay_then )) B)"
      ok=0
    elif [[ "$replay_entry" -ne $(( replay_now - replay_then )) ]]; then
      log_info "TEST-012 (slim-standing-role-context TEST-010): ledger entry $replay_entry != measured SKILL_REPLAY growth $(( replay_now - replay_then ))"
      ok=0
    fi
  else
    log_info "TEST-012 (slim TEST-010): base commit $replay_base_sha not present (shallow clone) - SKIPPED, not silently passed"
  fi
  # spec-ride-state-handoff-to-worktree TEST-013 (Spec-AC-13): the SKILL_WORKTREE + SKILL_SHIP growth is
  # credited by exactly one ledger entry equal to the MEASURED growth over the base blob, and stays <= 900 B.
  local rh_base_sha="d28244196e8d4b9e78b03b181f7dfc3dfde34bf2" rh_entry="" rh_then=0 rh_now=0 rh_f
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    case "$_e" in *" ride-state-handoff-to-worktree "*) rh_entry="${_e%% *}" ;; esac
  done
  if git -C "$PROJECT_ROOT" cat-file -e "$rh_base_sha:.aai/SKILL_WORKTREE.prompt.md" 2>/dev/null; then
    for rh_f in SKILL_WORKTREE SKILL_SHIP; do
      rh_then=$(( rh_then + $(git -C "$PROJECT_ROOT" show "$rh_base_sha:.aai/$rh_f.prompt.md" | wc -c | tr -d ' ') ))
      rh_now=$(( rh_now + $(wc -c < "$PROJECT_ROOT/.aai/$rh_f.prompt.md" | tr -d ' ') ))
    done
    # ride-status-and-resume adds 550 B to SKILL_SHIP under its own ledger entry; excluded so this entry stays its own.
    rh_now=$(( rh_now - 550 - 19 ))   # model-effort-routing adds 19 B to SKILL_SHIP step 2 under its own entry
    rh_now=$(( rh_now - 268 ))   # archive-ledger-check adds 268 B to SKILL_WORKTREE Cleanup under its own entry
    rh_now=$(( rh_now - 1118 ))   # codex-ship-operator-experience credits the +1118 B ship delta separately
    rh_now=$(( rh_now - 836 ))   # skill-description-canonical-prompt-pointer adds 836 B to SKILL_SHIP default 2 and STRICT RULES under its own entry
    rh_now=$(( rh_now - 139 ))   # nested-ride-stalls-on-background-child adds 139 B to SKILL_SHIP exception (e) under its own entry
    rh_now=$(( rh_now - 79 ))   # decision-menu-options-parser adds 79 B to SKILL_SHIP (HITL-7 and END-OF-TURN parks pass --option) under its own entry
    rh_now=$(( rh_now - 45 ))   # aai-attribution-footer adds 45 B to SKILL_SHIP step 6 (attribution line last) under its own entry
    rh_now=$(( rh_now - 226 ))   # autonomy-setting-auto-picks-recommended adds 226 B to SKILL_SHIP default 2 under its own entry
    rh_now=$(( rh_now - 405 ))   # ride-cleanup-labelled-resources adds 405 B to SKILL_WORKTREE Cleanup sub-step 3b under its own entry
    rh_now=$(( rh_now - 405 ))   # intake-confirmed-scope adds 405 B to SKILL_SHIP defaults 1 and 5 under its own entry
    rh_now=$(( rh_now + 419 ))   # product-doc-on-every-path shrinks SKILL_SHIP step 4 by 419 B (Planning-decision note plus pointer at SKILL_PR 3c) under its own entry
    rh_now=$(( rh_now - 125 ))   # pr-resume-identity accounts for its SKILL_SHIP delta separately
    rh_now=$(( rh_now - 101 ))   # worktree-decision-bound-to-ride adds 101 B to SKILL_WORKTREE (gate condition, ref_id examples) under its own entry
    if [[ -z "$rh_entry" ]]; then
      log_info "TEST-012 (ride-state-handoff TEST-013): no ride-state-handoff-to-worktree ledger entry (prompts grew $(( rh_now - rh_then )) B)"
      ok=0
    elif [[ "$rh_entry" -ne $(( rh_now - rh_then )) || "$rh_entry" -gt 900 ]]; then
      log_info "TEST-012 (ride-state-handoff TEST-013): ledger entry $rh_entry != measured growth $(( rh_now - rh_then )) (cap 900)"
      ok=0
    fi
  else
    log_info "TEST-012 (ride-state-handoff TEST-013): base commit $rh_base_sha not present (shallow clone) - SKIPPED, not silently passed"
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-012 (spec TEST-001) JUSTIFIED_GROWTH_BYTES == $want_growth == independent re-sum" \
    || log_fail "TEST-012 (spec TEST-001; intake-closing-questions-as-one-menu TEST-006; slim-standing-role-context TEST-010; ride-state-handoff-to-worktree TEST-013) growth sum mismatch"
}

# TEST-013 (spec TEST-002, SPEC-0059 Spec-AC-01) — array has >=3 entries;
# each entry's leading field is numeric bytes.
test_013_ledger_entry_shape() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-013 (spec TEST-002) JUSTIFIED_ADDITIONS array does not exist yet"
    return
  fi
  local ok=1 _e lead
  if [[ "${#JUSTIFIED_ADDITIONS[@]}" -lt 3 ]]; then
    log_info "TEST-013 (spec TEST-002): JUSTIFIED_ADDITIONS has ${#JUSTIFIED_ADDITIONS[@]} entries (want >=3)"
    ok=0
  fi
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    lead="${_e%% *}"
    # A leading '-' is allowed (prompt-dedup-canonical-includes): a NEGATIVE
    # entry reclaims credit when the corpus genuinely shrank below what the
    # ledger justified (see TEST-010's own remediation message).
    if ! [[ "$lead" =~ ^-?[0-9]+$ ]]; then
      log_info "TEST-013 (spec TEST-002): entry '$_e' has non-numeric leading bytes field '$lead'"
      ok=0
    fi
  done
  [[ $ok -eq 1 ]] && log_pass "TEST-013 (spec TEST-002) ledger entries >=3, numeric leading bytes field" \
    || log_fail "TEST-013 (spec TEST-002) ledger entry shape"
}

# TEST-014 (spec TEST-003, SPEC-0059 Spec-AC-02) — synthetic breach input
# prints a paste-ready JUSTIFIED_ADDITIONS+=( "..." ) line with the correct
# computed deficit, WITHOUT touching the real ledger.
test_014_breach_suggestion_deficit() {
  if ! declare -f justified_growth_breach_suggestion >/dev/null 2>&1; then
    log_fail "TEST-014 (spec TEST-003) justified_growth_breach_suggestion() does not exist yet"
    return
  fi
  local out expected_deficit=1234
  local synth_required=$REQUIRED_REDUCTION_BYTES
  local synth_reduction=$(( synth_required - expected_deficit ))
  out=$(justified_growth_breach_suggestion "$synth_reduction" "$synth_required")
  case "$out" in
    *'JUSTIFIED_ADDITIONS+=( "'"$expected_deficit"' '*)
      log_pass "TEST-014 (spec TEST-003) synthetic breach -> deficit=$expected_deficit paste-ready entry" ;;
    *)
      log_info "TEST-014 (spec TEST-003): got '$out' (want deficit=$expected_deficit paste-ready entry)"
      log_fail "TEST-014 (spec TEST-003) breach suggestion deficit" ;;
  esac
}

# TEST-015 (spec TEST-004, SPEC-0059 Spec-AC-02) — synthetic over-padded
# credit is still detected as headroom > HEADROOM_CAP (cap guard still
# bites), driven through the SAME formula TEST-010 uses, without touching
# the real corpus or ledger.
test_015_headroom_cap_still_bites() {
  if ! declare -f compute_reduction_headroom >/dev/null 2>&1; then
    log_fail "TEST-015 (spec TEST-004) compute_reduction_headroom() does not exist yet"
    return
  fi
  local reduction headroom
  local synth_baseline=$REQUIRED_REDUCTION_BYTES
  local synth_credit=$(( HEADROOM_CAP + 1 ))
  read -r reduction headroom <<<"$(compute_reduction_headroom "$synth_baseline" 0 0 "$synth_credit" "$REQUIRED_REDUCTION_BYTES")"
  if [[ "$headroom" -gt "$HEADROOM_CAP" ]]; then
    log_pass "TEST-015 (spec TEST-004) over-padded synthetic credit ($synth_credit) -> headroom($headroom) > CAP($HEADROOM_CAP), cap guard still bites"
  else
    log_info "TEST-015 (spec TEST-004): synthetic headroom=$headroom not > cap=$HEADROOM_CAP (credit=$synth_credit)"
    log_fail "TEST-015 (spec TEST-004) cap-bite guard"
  fi
}

# TEST-016 (prompt-hash-runtime-wiring, Spec-AC-01) — SKILL_LOOP.prompt.md
# names a --prompt-hash pass-through from the dispatch `Prompt hash:` line so
# an orchestrator following the loop verbatim records prompt_hash on the
# dispatched role's append-run (the producer side, PR #170, was otherwise
# never consumed).
test_016_skill_loop_prompt_hash_pointer() {
  local ok=1 f=.aai/SKILL_LOOP.prompt.md
  if ! grep -qF "Prompt hash:" "$f"; then
    log_info "TEST-016: $f does not reference the dispatch 'Prompt hash:' line"
    ok=0
  fi
  if ! grep -qF -- "--prompt-hash" "$f"; then
    log_info "TEST-016: $f does not name the --prompt-hash append-run flag"
    ok=0
  fi
  # Both layers must carry the pass-through: SKILL_LOOP for the parent-loop
  # path AND SUBAGENT_PROTOCOL for the single-mode orchestration agent that
  # actually executes append-run at merge time (PR #172 Codex P1 — the
  # parent-loop pointer alone never reaches the appending component).
  local p=.aai/SUBAGENT_PROTOCOL.md
  if ! grep -qF -- "--prompt-hash" "$p"; then
    log_info "TEST-016: $p does not name the --prompt-hash append-run pass-through"
    ok=0
  fi
  if ! grep -qF "prompt_hash" "$p"; then
    log_info "TEST-016: $p does not reference the dispatch JSON prompt_hash field"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-016 prompt-hash pass-through pointer (SKILL_LOOP + SUBAGENT_PROTOCOL)" \
    || log_fail "TEST-016 prompt-hash pass-through pointer (SKILL_LOOP + SUBAGENT_PROTOCOL)"
}

# TEST-017 (dashboard-refit, CHANGE-0076 AC-001/AC-002) — the two rewritten
# thin-wrapper prompts pin their script-first / stale-content-dropped shape
# so a future edit cannot silently regress back to a source dump or reinstate
# unimplemented/unused examples:
#   - SKILL_DASHBOARD.prompt.md names the real engine (generate-dashboard.mjs)
#     and never mentions the documented-but-unimplemented --publish flag
#     (publishing is /aai-share's job, per CHANGE-0076 decision).
#   - SKILL_TEST_SKILLS.prompt.md never mentions pytest or cargo (the stale
#     CI snippet this project does not use).
test_017_dashboard_test_skills_pins() {
  local ok=1 d=.aai/SKILL_DASHBOARD.prompt.md t=.aai/SKILL_TEST_SKILLS.prompt.md
  if [[ ! -f "$d" ]]; then
    log_info "TEST-017: $d does not exist"
    ok=0
  else
    if ! grep -qF "generate-dashboard.mjs" "$d"; then
      log_info "TEST-017: $d does not name generate-dashboard.mjs"
      ok=0
    fi
    if grep -qF -- "--publish" "$d"; then
      log_info "TEST-017: $d still mentions --publish (unimplemented; publishing is /aai-share's job)"
      ok=0
    fi
  fi
  if [[ ! -f "$t" ]]; then
    log_info "TEST-017: $t does not exist"
    ok=0
  else
    if grep -qi "pytest" "$t"; then
      log_info "TEST-017: $t still mentions pytest (stale CI snippet)"
      ok=0
    fi
    if grep -qi "cargo" "$t"; then
      log_info "TEST-017: $t still mentions cargo (stale CI snippet)"
      ok=0
    fi
  fi
  if [[ -f "$t" ]] && grep -qE "attempts common repairs|auto-fix common issues" "$t"; then
    log_info "TEST-017: $t claims --fix performs repairs (AUTO_FIX is a no-op in test-framework.sh)"
    ok=0
  fi
  if [[ $ok -eq 1 ]]; then
    log_pass "TEST-017 SKILL_DASHBOARD/SKILL_TEST_SKILLS content pins (CHANGE-0076)"
  else
    log_fail "TEST-017 SKILL_DASHBOARD/SKILL_TEST_SKILLS content pins (CHANGE-0076)"
  fi
}

test_018_journal_report_contract_pins() {  # CHANGE-0080/0082 content pins
  local ok=1 j=.aai/SKILL_SESSION_JOURNAL.prompt.md v=.aai/SKILL_VALIDATE_REPORT.prompt.md
  grep -qF "<YYYY-MM-DD>-<slug>.md" "$j" || { log_info "TEST-018: $j lacks the date-slug naming contract"; ok=0; }
  grep -qF "| Date | Session | Focus |" "$j" || { log_info "TEST-018: $j lacks the 3-column INDEX contract"; ok=0; }
  grep -qF "SESSION-<slug>" "$j" && { log_info "TEST-018: $j still mandates the retired SESSION-<slug> naming"; ok=0; }
  grep -qF "PROJECT_SESSION_TEMPLATE" "$j" && { log_info "TEST-018: $j still references the pruned template"; ok=0; }
  grep -qF "STANDALONE, ON-DEMAND" "$v" || { log_info "TEST-018: $v lacks the opt-in scope note"; ok=0; }
  grep -qF "VALIDATION-<YYYYMMDD-HHMMSSZ>-<slug>.md" "$v" || { log_info "TEST-018: $v lacks the unified report naming"; ok=0; }
  grep -qE "reports/validation-<" "$v" && { log_info "TEST-018: $v still carries the retired lowercase naming"; ok=0; }
  if [[ $ok -eq 1 ]]; then
    log_pass "TEST-018 journal/report contract pins (CHANGE-0080/0082)"
  else
    log_fail "TEST-018 journal/report contract pins (CHANGE-0080/0082)"
  fi
}

# TEST-019 (core-prompt-diet) — the 4 dedup targets now have exactly ONE
# canonical copy each (in .aai/ROLE_COMMON.md) and every former site is a
# pointer, not a restatement; and the surviving MEDIUM-RISK recipes/gates
# survive verbatim (leak-safe exec, scope-lock acquire/exit-code lines,
# INV-14 pointer + WRITER RULE, RECONCILE WORKTREE TELEMETRY exit codes).
test_019_core_prompt_diet_dedup() {
  local ok=1

  # (a) each moved block's distinctive body text appears in ROLE_COMMON.md
  # exactly once, and NOWHERE else across the live .aai/*.prompt.md glob.
  local markers=(
    'Skill wiring (shadow capture)'
    'Do not use it for project imports, third-party libraries'
    '--event ac_status --ref <SPEC-ID>/<Spec-AC-ID> --from planned --to done'
    'Action: dispatch `.aai/SKILL_WORKTREE.prompt.md` operation `recommendation gate`'
  )
  local m n_common n_glob
  for m in "${markers[@]}"; do
    n_common=$(grep -cF -- "$m" .aai/ROLE_COMMON.md || true)
    if [[ "$n_common" != "1" ]]; then
      log_info "TEST-019: marker '$m' appears $n_common times in ROLE_COMMON.md (want 1)"
      ok=0
    fi
    n_glob=$(grep -lF -- "$m" .aai/*.prompt.md 2>/dev/null | wc -l | tr -d ' ')
    if [[ "$n_glob" != "0" ]]; then
      log_info "TEST-019: marker '$m' still present in $(grep -lF -- "$m" .aai/*.prompt.md | tr '\n' ' ') (want 0 — should be a pointer)"
      ok=0
    fi
  done

  # (b) each former site now carries a pointer to its ROLE_COMMON.md block
  local pointer_sites=(
    ".aai/IMPLEMENTATION.prompt.md|FRICTION HOOK"
    ".aai/VALIDATION.prompt.md|FRICTION HOOK"
    ".aai/REMEDIATION.prompt.md|FRICTION HOOK"
    ".aai/IMPLEMENTATION.prompt.md|PYTHON MONTY SCRATCHPAD"
    ".aai/SKILL_TDD.prompt.md|PYTHON MONTY SCRATCHPAD"
    ".aai/IMPLEMENTATION.prompt.md|PRE-HANDOFF AC-TABLE RECONCILIATION"
    ".aai/SKILL_TDD.prompt.md|PRE-HANDOFF AC-TABLE RECONCILIATION"
    ".aai/ORCHESTRATION_PARALLEL.prompt.md|WORKTREE GATE"
    ".aai/IMPLEMENTATION.prompt.md|WORKTREE GATE"
    ".aai/SKILL_TDD.prompt.md|WORKTREE GATE"
  )
  local pair f label squashed
  for pair in "${pointer_sites[@]}"; do
    f="${pair%%|*}"
    label="${pair##*|}"
    # Squash newlines so a pointer phrase wrapped across a line break (prose
    # word-wrap) still matches a single-line substring check.
    squashed=$(tr '\n' ' ' < "$f" | tr -s ' ')
    case "$squashed" in
      *"ROLE_COMMON.md $label"*) : ;;
      *)
        log_info "TEST-019: $f has no pointer to ROLE_COMMON.md $label"
        ok=0
        ;;
    esac
  done

  # (b2) VALIDATION has TWO FRICTION HOOK sites (discovery-gate + FAIL-verdict);
  # the at-least-one check above would miss a regression that drops one of them.
  # Pin both explicitly.
  local val_friction_n
  val_friction_n=$(grep -cF "ROLE_COMMON.md FRICTION HOOK" .aai/VALIDATION.prompt.md)
  if [[ "$val_friction_n" -lt 2 ]]; then
    log_info "TEST-019: VALIDATION.prompt.md must carry the FRICTION HOOK pointer at BOTH sites (found $val_friction_n, want >=2)"
    ok=0
  fi

  # (c) SKILL_TDD dead sections gone; troubleshooting pointer present
  if grep -qF '## Token Optimization' .aai/SKILL_TDD.prompt.md || \
     grep -qF '## Example Complete Cycle' .aai/SKILL_TDD.prompt.md; then
    log_info "TEST-019: SKILL_TDD.prompt.md still carries a dead prose section"
    ok=0
  fi
  if ! grep -qF 'SKILL_DEBUG.prompt.md' .aai/SKILL_TDD.prompt.md; then
    log_info "TEST-019: SKILL_TDD.prompt.md Troubleshooting has no pointer to SKILL_DEBUG.prompt.md"
    ok=0
  fi

  # (d) SKILL_LOOP VALIDATOR INDEPENDENCE points at SUBAGENT_PROTOCOL.md
  if ! grep -qF 'SUBAGENT_PROTOCOL.md' .aai/SKILL_LOOP.prompt.md; then
    log_info "TEST-019: SKILL_LOOP.prompt.md VALIDATOR INDEPENDENCE has no SUBAGENT_PROTOCOL.md pointer"
    ok=0
  fi
  if grep -qF 'Prefer a different model_id than the implementer when the platform' .aai/SKILL_LOOP.prompt.md; then
    log_info "TEST-019: SKILL_LOOP.prompt.md still restates VALIDATOR INDEPENDENCE prose"
    ok=0
  fi

  # (e) leak-safe exec recipe (VALIDATION) survives verbatim
  if ! grep -qF 'AAI_REAP_STEP_START_EPOCH=$(date +%s)' .aai/VALIDATION.prompt.md || \
     ! grep -qF '.aai/scripts/aai-run-tests.sh <cmd>' .aai/VALIDATION.prompt.md || \
     ! grep -qF '.aai/scripts/aai-reap-tests.sh' .aai/VALIDATION.prompt.md; then
    log_info "TEST-019: VALIDATION.prompt.md LEAK-SAFE EXECUTION recipe regressed"
    ok=0
  fi

  # (f) scope-lock acquire/exit-code lines (ORCHESTRATION_PARALLEL) survive
  if ! grep -qF 'docs-lock.mjs acquire <scope> <owner>' .aai/ORCHESTRATION_PARALLEL.prompt.md || \
     ! grep -qF 'exit 3 => scope is held by a live lock' .aai/ORCHESTRATION_PARALLEL.prompt.md || \
     ! grep -qF 'docs-lock.mjs release <scope> <owner>' .aai/ORCHESTRATION_PARALLEL.prompt.md || \
     ! grep -qF 'exit 4 => lock is owned by someone else' .aai/ORCHESTRATION_PARALLEL.prompt.md; then
    log_info "TEST-019: ORCHESTRATION_PARALLEL.prompt.md SCOPE LOCKING acquire/exit-code lines regressed"
    ok=0
  fi

  # (g) INV-14 pointer + WRITER RULE both present (SKILL_CHECK_STATE)
  if ! grep -qF 'check-state.mjs` header' .aai/SKILL_CHECK_STATE.prompt.md || \
     ! grep -qF 'WRITER RULE: always append into the EXISTING metrics.work_items.<ref>.agent_runs' .aai/SKILL_CHECK_STATE.prompt.md; then
    log_info "TEST-019: SKILL_CHECK_STATE.prompt.md INV-14 pointer + WRITER RULE regressed"
    ok=0
  fi

  # (h) RECONCILE WORKTREE TELEMETRY exit-code branching + FALLBACK survive
  if ! grep -qF 'node .aai/scripts/reconcile-telemetry.mjs --ref <ref>' .aai/SKILL_PR.prompt.md || \
     ! grep -qF 'Exit 0 (carried or no-op)' .aai/SKILL_PR.prompt.md || \
     ! grep -qF 'Exit 1 (write happened, post-write verify failed)' .aai/SKILL_PR.prompt.md; then
    log_info "TEST-019: SKILL_PR.prompt.md RECONCILE WORKTREE TELEMETRY recipe regressed"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-019 core-prompt-diet dedup + surviving recipes intact" \
    || log_fail "TEST-019 core-prompt-diet dedup + surviving recipes"
}

# TEST-020 (spec TEST-009, Spec-AC-07, role-verification-guards G4) —
# .aai/SKILL_TEST_SKILLS.prompt.md teaches the disk-artifact poll (never an
# output-stream pattern match); a corpus-wide scan of .aai/** for
# output-stream-wait phrasing returns zero hits on the real corpus, and a
# synthetic fixture carrying that phrasing makes the SAME scan return
# non-zero (proving the scan can actually bite, not just pass vacuously).
OUTPUT_STREAM_WAIT_RE='wait(ing)?[[:space:]]+(for|on)[^.]*output[[:space:]]+stream'

test_020_g4_disk_artifact_poll_contract() {
  local ok=1
  local skill_test_skills=".aai/SKILL_TEST_SKILLS.prompt.md"

  if [[ ! -f "$skill_test_skills" ]]; then
    log_info "TEST-020: $skill_test_skills not found"
    ok=0
  else
    grep -qF 'summary.txt' "$skill_test_skills" \
      || { log_info "TEST-020: $skill_test_skills does not name summary.txt"; ok=0; }
    grep -qF 'AAI Skills Test Summary' "$skill_test_skills" \
      || { log_info "TEST-020: $skill_test_skills does not name the completion literal 'AAI Skills Test Summary'"; ok=0; }
    grep -qi 'EXISTENCE is NOT completion' "$skill_test_skills" \
      || { log_info "TEST-020: $skill_test_skills does not state that existence is not completion"; ok=0; }
  fi

  # Real-corpus scan: zero output-stream-wait hits anywhere under .aai/**.
  local hits
  hits=$(grep -r -l -i -I -E "$OUTPUT_STREAM_WAIT_RE" "$PROJECT_ROOT/.aai" 2>/dev/null | wc -l | tr -d ' ')
  if [[ "$hits" -ne 0 ]]; then
    log_info "TEST-020: corpus scan expected 0 output-stream-wait hits under .aai/**, got $hits"
    ok=0
  fi

  # Bite check: apply the SAME regex to a synthetic fixture carrying the
  # forbidden phrasing, built in a throwaway temp dir (NEVER inside the real
  # .aai tree -- fixtures never mutate this repository) -- must flip
  # non-zero, proving the zero-hit result above is not vacuous.
  local fixture
  fixture="$(mktemp "${TMPDIR:-/tmp}/aai-g4-bite-fixture.XXXXXX")"
  echo "Wait for the colour-coded PASS pattern in the process output stream." > "$fixture"
  local bite_hits
  bite_hits=$(grep -l -i -I -E "$OUTPUT_STREAM_WAIT_RE" "$fixture" 2>/dev/null | wc -l | tr -d ' ')
  rm -f "$fixture"
  if [[ "$bite_hits" -eq 0 ]]; then
    log_info "TEST-020: synthetic forbidden-phrasing fixture did not trip the scan (test bug, not a real finding)"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-020 G4 disk-artifact-poll teaching present, corpus scan clean, bite check proven (spec TEST-009 / Spec-AC-07)" \
    || log_fail "TEST-020 G4 disk-artifact-poll contract (spec TEST-009 / Spec-AC-07)"
}

# TEST-021 (intake-numbers-some-doc-types-immediately remediation, review
# NB-1/NB-2) — no UNESCAPED backtick survives anywhere in the shared ledger
# library. The library is sourced by five suites, so every unescaped backtick
# inside a double-quoted array element runs as a command substitution at source
# time: from the repo root `wc -c <prompt>` succeeded and pasted its output into
# the ledger prose; from any other cwd it wrote to stderr and deleted the claim
# from the entry. JUSTIFIED_GROWTH_BYTES is untouched either way (the leading
# field survives), so no existing arm could ever redden. The class was "fixed"
# twice by editing the one instance that happened to be in the diff; this arm
# replaces the prose claim with a sweep of the WHOLE file.
#
# The invariant is no UNESCAPED backtick, not no backtick: \` inside a
# double-quoted string is inert and legal, and the library already carries
# such pairs. Both directions are proven with synthetic fixtures below so a
# green result here can never be vacuous.
LEDGER_LIB="tests/skills/lib/prompt-diet-ledger.sh"

# Echo "<line>:<text>" for every non-comment line carrying an unescaped
# backtick; exit 1 when any was found, 0 when clean. Walks characters and skips
# the character AFTER a backslash, which is exactly bash's own rule inside a
# double-quoted string.
scan_unescaped_backticks() {
  awk '
    /^[[:space:]]*#/ { next }
    {
      n = length($0)
      for (i = 1; i <= n; i++) {
        c = substr($0, i, 1)
        if (c == "\\") { i++; continue }
        if (c == "`") { printf "%d:%s\n", FNR, substr($0, 1, 120); found = 1; next }
      }
    }
    END { exit found ? 1 : 0 }
  ' "$1"
}

test_021_ledger_has_no_unescaped_backtick() {
  local ok=1 out rc fixture

  if [[ ! -f "$PROJECT_ROOT/$LEDGER_LIB" ]]; then
    log_fail "TEST-021 $LEDGER_LIB not found"
    return
  fi

  # (a) the real library: zero unescaped backticks, file-wide.
  out=$(scan_unescaped_backticks "$PROJECT_ROOT/$LEDGER_LIB") && rc=0 || rc=$?
  if [[ "$rc" -ne 0 ]]; then
    log_info "TEST-021: $LEDGER_LIB carries unescaped backtick(s) — they execute on every source:"
    while IFS= read -r l; do [[ -n "$l" ]] && log_info "    $l"; done <<< "$out"
    ok=0
  fi

  # (b) sourcing is measurably silent, from a cwd that is NOT the repo root —
  # the direction in which the substituted text vanished. A command
  # substitution left in the file writes to stderr here even when it is
  # harmless from the root.
  local stderr_out
  stderr_out=$( (cd "${TMPDIR:-/tmp}" && bash -c 'source "$1" 2>&1 1>/dev/null' _ "$PROJECT_ROOT/$LEDGER_LIB") )
  if [[ -n "$stderr_out" ]]; then
    log_info "TEST-021: sourcing $LEDGER_LIB from $(cd "${TMPDIR:-/tmp}" && pwd) wrote to stderr: $stderr_out"
    ok=0
  fi

  # (c) bite check — a synthetic entry with an UNESCAPED backtick must trip the
  # same scanner, proving (a) is not vacuous.
  fixture="$(mktemp "${TMPDIR:-/tmp}/aai-ledger-backtick-bite.XXXXXX")"
  printf '%s\n' '# a comment with `backticks` is ignored' \
                'X_ADDITIONS+=( "42 demo measured via `wc -c file.md`" )' > "$fixture"
  out=$(scan_unescaped_backticks "$fixture") && rc=0 || rc=$?
  rm -f "$fixture"
  if [[ "$rc" -eq 0 ]]; then
    log_info "TEST-021: synthetic UNESCAPED-backtick fixture did not trip the scan (test bug, not a real finding)"
    ok=0
  fi

  # (d) negative control — escaped pairs are legal and must NOT trip it, or the
  # arm would just be banning a character instead of enforcing the invariant.
  fixture="$(mktemp "${TMPDIR:-/tmp}/aai-ledger-backtick-control.XXXXXX")"
  printf '%s\n' 'X_ADDITIONS+=( "42 demo printed \`Prompt hash: <hex>\` verbatim" )' > "$fixture"
  out=$(scan_unescaped_backticks "$fixture") && rc=0 || rc=$?
  rm -f "$fixture"
  if [[ "$rc" -ne 0 ]]; then
    log_info "TEST-021: escaped-backtick control tripped the scan ($out) — the invariant is UNESCAPED, not absent"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-021 no unescaped backtick in $LEDGER_LIB, silent source from a foreign cwd, bite + escaped-control both proven" \
    || log_fail "TEST-021 ledger library unescaped-backtick sweep"
}

# TEST-022 (spec-ac-table-premature-flip-recurs TEST-006 / Spec-AC-06) — the
# canon that INSTRUCTED the premature AC flip is corrected at its single
# source, and the correction did not break the two prompts that inherit it.
#
# SPEC-0151 rewrote the Validation end and the close end of the AC-flip rule
# and left the Implementation end saying "concrete Evidence (commit SHA,
# RUN_ID, or log path)" — and a commit SHA is exactly the delivery-grade
# citation docs-audit's D2(c) arm reads as probable-false-open. An agent
# following the old bullet to the letter manufactured the state VALIDATION
# step 8a forbids.
#
# SEAM S3 is asserted in ONE stanza on purpose: .aai/ROLE_COMMON.md is a
# producer for two prompt consumers that test-aai-state.sh TEST-017 pins by
# literal. Checking only the ROLE_COMMON side would let an edit satisfy this
# pin by breaking that one.
AC_FLIP_COMMAND='node .aai/scripts/docs-audit.mjs --ac-flip-check'
RETIRED_SHA_CITATION='concrete Evidence (commit SHA, RUN_ID, or log path)'
# Round-1 validation F1: the FIRST correction of this bullet replaced one
# unreachable instruction with another. It offered a RUN_ID or a suite output
# path as citations usable INSTEAD of the proof-log path, and
# acTableDeliverySignal accepts a cell only when it carries a docs/ai/tdd/
# path — so an agent obeying the bullet produced exactly what the guard the
# same block tells it to run then refuses, with no fixed point in between.
# The behavioural half (both shapes exit 1, the accompanied shape exits 0, and
# the guard's own printed Remediation line names the accompanied shape) is
# TEST-008 in tests/skills/test-aai-docs-audit.sh. This pin is deliberately
# NOT a duplicate of it: suite-map selects THIS suite on .aai/ROLE_COMMON.md
# and that one on the audit engine, so each surface's regression has to be
# catchable by the suite its own file selects.
RETIRED_ALT_CITATION='a RUN_ID, or a suite output path'
ACCOMPANY_CLAUSE='never replace it'
RETIRED_TDD_CITATION='commit SHA, RUN_ID, or the docs/ai/tdd/*.log paths'

# Echo the PRE-HANDOFF AC-TABLE RECONCILIATION block of .aai/ROLE_COMMON.md
# (heading through the line before the next `## ` heading), so an assertion
# about "the block" cannot pass on text living somewhere else in the file.
ac_flip_prehandoff_block() {
  awk '/^## PRE-HANDOFF AC-TABLE RECONCILIATION/{f=1; print; next} f && /^## /{exit} f{print}' \
    .aai/ROLE_COMMON.md
}

test_022_ac_flip_guard_canon_wiring() {
  local ok=1 block n f

  block="$(ac_flip_prehandoff_block)"
  if [[ -z "$block" ]]; then
    log_fail "TEST-022 .aai/ROLE_COMMON.md has no PRE-HANDOFF AC-TABLE RECONCILIATION block"
    return
  fi

  # (a) the block names the guard command.
  case "$block" in
    *"$AC_FLIP_COMMAND"*) : ;;
    *) log_info "TEST-022: the PRE-HANDOFF block does not name '$AC_FLIP_COMMAND'"; ok=0 ;;
  esac

  # (b) the block no longer offers a commit SHA as a PRE-HANDOFF citation.
  # Pinned as the retired literal, not as the substring "commit SHA": the
  # corrected bullet legitimately says a commit SHA is NOT acceptable yet.
  case "$block" in
    *"$RETIRED_SHA_CITATION"*)
      log_info "TEST-022: the PRE-HANDOFF block still offers '$RETIRED_SHA_CITATION'"; ok=0 ;;
    *) : ;;
  esac

  # (c) the block names the PROOF-artifact shape that IS acceptable pre-handoff
  # and names where the delivery citation belongs, or the correction tells the
  # agent what is wrong without telling it which legitimate shape to move to.
  case "$block" in
    *"docs/ai/tdd/"*) : ;;
    *) log_info "TEST-022: the PRE-HANDOFF block does not name the docs/ai/tdd/ proof-artifact shape"; ok=0 ;;
  esac
  case "$block" in
    *"SKILL_PR.prompt.md"*) : ;;
    *) log_info "TEST-022: the PRE-HANDOFF block does not name the close flip as the delivery citation's home"; ok=0 ;;
  esac

  # (c2) and the shape it names must be one the guard in the same block
  # ACCEPTS: the cell carries a docs/ai/tdd/ path, with a RUN_ID or a suite
  # output path allowed only alongside it. "Contains docs/ai/tdd/" alone is
  # satisfied by the unreachable wording too, so the clause is pinned.
  case "$block" in
    *"$RETIRED_ALT_CITATION"*)
      log_info "TEST-022: the PRE-HANDOFF block offers '$RETIRED_ALT_CITATION', which docs-audit.mjs --ac-flip-check rejects"; ok=0 ;;
    *) : ;;
  esac
  case "$block" in
    *"$ACCOMPANY_CLAUSE"*) : ;;
    *) log_info "TEST-022: the PRE-HANDOFF block does not say the RUN_ID / suite output path may not replace the proof-log path"; ok=0 ;;
  esac

  # (d) the command string exists exactly ONCE across the prompt corpus
  # (SPEC-0151 D3 anti-duplication: one canonical block, pointers elsewhere).
  n=$(grep -lF -- "$AC_FLIP_COMMAND" .aai/*.prompt.md .aai/AGENTS.md .aai/ROLE_COMMON.md 2>/dev/null | wc -l | tr -d ' ')
  if [[ "$n" != "1" ]]; then
    log_info "TEST-022: '$AC_FLIP_COMMAND' appears in $n corpus files (want exactly 1, .aai/ROLE_COMMON.md)"
    ok=0
  fi
  n=$(grep -cF -- "$AC_FLIP_COMMAND" .aai/ROLE_COMMON.md || true)
  if [[ "$n" != "1" ]]; then
    log_info "TEST-022: '$AC_FLIP_COMMAND' appears $n times in .aai/ROLE_COMMON.md (want 1)"
    ok=0
  fi

  # (e) SEAM S3, the other side: test-aai-state.sh TEST-017's three pinned
  # literals must still be true in BOTH implementer prompts — this scope fixes
  # the shared block precisely so those two files stay untouched.
  for f in .aai/IMPLEMENTATION.prompt.md .aai/SKILL_TDD.prompt.md; do
    grep -qF "Acceptance Criteria Status" "$f" || { log_info "TEST-022: $f lost the Acceptance Criteria Status literal (TEST-017 pin)"; ok=0; }
    grep -qF "docs-audit.mjs --gate" "$f" || { log_info "TEST-022: $f lost the docs-audit.mjs --gate literal (TEST-017 pin)"; ok=0; }
    grep -qF "exit 0 before reporting complete" "$f" || { log_info "TEST-022: $f lost the exit-0 literal (TEST-017 pin)"; ok=0; }
    # Round-1 validation F2: pointing at the shared block and then RESTATING
    # the evidence shape locally reintroduces the defect the shared block was
    # corrected to remove — a reader stops at the nearer sentence. Neither
    # implementer prompt may carry its own evidence-shape list.
    if grep -qF "$RETIRED_TDD_CITATION" "$f"; then
      log_info "TEST-022: $f restates the evidence shape as '$RETIRED_TDD_CITATION' below its own ROLE_COMMON pointer"
      ok=0
    fi
  done

  [[ $ok -eq 1 ]] && log_pass "TEST-022 (spec TEST-006) PRE-HANDOFF block names the AC-flip guard, drops the commit-SHA citation, appears once, TEST-017 pins intact" \
    || log_fail "TEST-022 (spec TEST-006) AC-flip guard canon wiring"
}

# TEST-023 (spec-ac-table-premature-flip-recurs TEST-007 / Spec-AC-07) — the
# .aai/ROLE_COMMON.md growth this scope pays for is credited 1:1, measured
# rather than rounded. .aai/ROLE_COMMON.md sits in TEST-010's extra-file
# accounting (not the .aai/*.prompt.md glob), so it is credited at the same
# exact delta.
#
# The pin the scope moved FROM. Recorded here, not re-derived, so a later
# scope cannot quietly absorb this credit into its own arithmetic.
AC_FLIP_LEDGER_KEY='ac-table-premature-flip-recurs'
AC_FLIP_ROLE_COMMON_BEFORE=4863
AC_FLIP_PIN_BEFORE=9319

test_023_ac_flip_growth_credited() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-023 (spec TEST-007) JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 lead after now
  # The ledger PREFIX through this scope's own entry — every entry up to and
  # including it. Checking the prefix rather than JUSTIFIED_GROWTH_BYTES is
  # what keeps the assertion about THIS scope's arithmetic: pinning the whole
  # running total would have made the test fail on the next legitimate append
  # by an unrelated ride, which is exactly what happened to
  # metrics-flush-invalidates-pr-precondition, the first scope after it.
  local prefix=0 prefix_closed=0
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    if [[ "$prefix_closed" -eq 0 ]]; then
      prefix=$(( prefix + ${_e%% *} ))
    fi
    case "$_e" in
      *"$AC_FLIP_LEDGER_KEY"*) entry="$_e"; n=$((n + 1)); prefix_closed=1 ;;
    esac
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-023 (spec TEST-007) JUSTIFIED_ADDITIONS carries $n entries naming $AC_FLIP_LEDGER_KEY (want exactly 1)"
    return
  fi

  # Spec-AC-03 anti-vacuity bite check, BEFORE the real check below: the
  # shared credit-verdict helper (declared near the bottom of this file,
  # after every arm — see the block comment there for why) must still
  # reject a fabricated off-by-one credit and a fabricated below-floor disk
  # size, in the SAME run as this arm's own real check — a relaxed/no-op
  # helper has nowhere to hide. The call two lines down is also,
  # deliberately, this file's FIRST call to it (Test Plan TEST-768's
  # mutation targets the first call, not the real check that already
  # passes today).
  if diet_credit_verdict "TEST-023-bite-lead" 99 1000 1100 1100 >/dev/null 2>&1; then
    log_fail "TEST-768 (Spec-AC-03) TEST-023 bite check: fabricated off-by-one credit (99, want 100) was ACCEPTED by diet_credit_verdict"
    ok=0
  fi
  if diet_credit_verdict "TEST-023-bite-floor" 100 1000 1100 1099 >/dev/null 2>&1; then
    log_fail "TEST-768 (Spec-AC-03) TEST-023 bite check: fabricated below-floor disk (1099 B, credited 1100 B) was ACCEPTED by diet_credit_verdict"
    ok=0
  fi

  lead="${entry%% *}"
  # The entry states its own measurement as "<before> -> <after>"; a credit
  # whose arithmetic is only in the prose is a credit nobody can re-check.
  after="$(printf '%s' "$entry" | sed -n "s/.*${AC_FLIP_ROLE_COMMON_BEFORE} -> \([0-9][0-9]*\).*/\1/p" | qhead -1)"
  if [[ -z "$after" ]]; then
    log_info "TEST-023: the ledger entry does not record its measurement as '$AC_FLIP_ROLE_COMMON_BEFORE -> <after>'"
    ok=0
  else
    # diet_credit_verdict() owns exactly two decisions (Spec-AC-01/02): the
    # entry's own arithmetic, and a FLOOR (not equality) against the file's
    # current on-disk size — unsigned-spec-amendment-has-no-outflow was the
    # first later scope to legitimately grow this same file past this
    # entry's credit (+977 B, itemized in its own ledger entry), which is
    # exactly what a floor permits and an equality would still wall.
    now=$(wc -c < .aai/ROLE_COMMON.md | tr -d ' ')
    local verdict_msg
    if verdict_msg=$(diet_credit_verdict "TEST-023" "$lead" "$AC_FLIP_ROLE_COMMON_BEFORE" "$after" "$now"); then
      [[ -n "$verdict_msg" ]] && log_info "$verdict_msg"
    else
      log_info "$verdict_msg"
      ok=0
    fi
  fi

  # The pin moved by exactly the credited amount — not rounded, not absorbed
  # into headroom (headroom was 0, so a rounded number breaks the cap). Read
  # off the ledger prefix through this entry, so a LATER scope's own itemized
  # append never disturbs it and never absorbs this credit either.
  if [[ "$prefix" -ne $(( AC_FLIP_PIN_BEFORE + lead )) ]]; then
    log_info "TEST-023: ledger prefix through this entry=$prefix (want $AC_FLIP_PIN_BEFORE + $lead = $(( AC_FLIP_PIN_BEFORE + lead )))"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-023 (spec TEST-007) ROLE_COMMON growth $lead B credited 1:1, pin $AC_FLIP_PIN_BEFORE -> $prefix" \
    || log_fail "TEST-023 (spec TEST-007) AC-flip growth credit"
}


# TEST-429 (spec-test-framework-sweep Spec-AC-16) — both implementer-facing
# prompts name the selector for an intermediate round, and the ledger carries
# a dedicated entry for this ride's SKILL_TDD.prompt.md growth (not folded
# into an unrelated one, which would leave the true cause unauditable).
test_429_select_suites_named_in_both_prompts() {
  local ok=1
  if ! grep -qF 'select-suites.mjs' "$PROJECT_ROOT/.aai/SKILL_TDD.prompt.md"; then
    log_info "TEST-429: .aai/SKILL_TDD.prompt.md does not name select-suites.mjs"
    ok=0
  fi
  if ! grep -qF 'select-suites.mjs' "$PROJECT_ROOT/.aai/VALIDATION.prompt.md"; then
    log_info "TEST-429: .aai/VALIDATION.prompt.md does not name select-suites.mjs"
    ok=0
  fi
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-429 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local n=0 _e
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    case "$_e" in
      *"test-framework-sweep-select-suites-truing"*) n=$((n + 1)) ;;
    esac
  done
  if [[ "$n" -ne 1 ]]; then
    log_info "TEST-429: ledger carries $n entries naming test-framework-sweep-select-suites-truing (want exactly 1)"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-429 both prompts name select-suites.mjs, ledger entry present" \
    || log_fail "TEST-429 select-suites.mjs prompt-corpus truing"
}

# TEST-622 (spec-update-installs-ref-guard-undisclosed Spec-AC-08) — this
# ride's SKILL_UPDATE.prompt.md growth is measured, not guessed: the ledger
# entry's own "<before> -> <after>" measurement matches its leading credited
# byte count, the file on disk still carries that many bytes, and the ledger
# prefix through this entry moved by exactly the credited amount over the
# ride's own inherited pin (35417, TEST-012's prior want_growth) — TEST-023/
# TEST-429's discipline, scoped to this ride's own entry.
test_622_diet_true_up() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-622 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 lead before after now
  local ledger_key='update-installs-ref-guard-undisclosed Spec-AC-08'
  local prefix=0 prefix_closed=0
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    if [[ "$prefix_closed" -eq 0 ]]; then
      prefix=$(( prefix + ${_e%% *} ))
    fi
    case "$_e" in
      *"$ledger_key"*) entry="$_e"; n=$((n + 1)); prefix_closed=1 ;;
    esac
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-622: JUSTIFIED_ADDITIONS carries $n entries naming '$ledger_key' (want exactly 1)"
    return
  fi

  # Spec-AC-03 anti-vacuity bite check (see TEST-023 above for the full
  # rationale): the shared diet_credit_verdict() helper must still reject a
  # fabricated off-by-one credit and a fabricated below-floor disk size, in
  # the SAME run as this arm's own real check below.
  if diet_credit_verdict "TEST-622-bite-lead" 99 1000 1100 1100 >/dev/null 2>&1; then
    log_fail "TEST-768 (Spec-AC-03) TEST-622 bite check: fabricated off-by-one credit (99, want 100) was ACCEPTED by diet_credit_verdict"
    ok=0
  fi
  if diet_credit_verdict "TEST-622-bite-floor" 100 1000 1100 1099 >/dev/null 2>&1; then
    log_fail "TEST-768 (Spec-AC-03) TEST-622 bite check: fabricated below-floor disk (1099 B, credited 1100 B) was ACCEPTED by diet_credit_verdict"
    ok=0
  fi

  lead="${entry%% *}"
  # The entry states its own measurement as "SKILL_UPDATE.prompt.md <before>
  # -> <after>"; a credit whose arithmetic is only in the prose is a credit
  # nobody can re-check.
  before="$(printf '%s' "$entry" | sed -n 's/.*SKILL_UPDATE\.prompt\.md \([0-9][0-9]*\) -> [0-9][0-9]*.*/\1/p' | qhead -1)"
  after="$(printf '%s' "$entry" | sed -n 's/.*SKILL_UPDATE\.prompt\.md [0-9][0-9]* -> \([0-9][0-9]*\).*/\1/p' | qhead -1)"
  if [[ -z "$before" || -z "$after" ]]; then
    log_info "TEST-622: the ledger entry does not record its measurement as 'SKILL_UPDATE.prompt.md <before> -> <after>'"
    ok=0
  else
    now=$(/usr/bin/wc -c < .aai/SKILL_UPDATE.prompt.md | tr -d ' ')
    local verdict_msg
    if verdict_msg=$(diet_credit_verdict "TEST-622" "$lead" "$before" "$after" "$now"); then
      [[ -n "$verdict_msg" ]] && log_info "$verdict_msg"
    else
      log_info "$verdict_msg"
      ok=0
    fi
  fi

  # The pin moved by exactly the credited amount over the ride's own
  # inherited 35417 — read off the ledger prefix through this entry, so a
  # LATER scope's own itemized append never disturbs it.
  if [[ "$prefix" -ne $(( 35417 + lead )) ]]; then
    log_info "TEST-622: ledger prefix through this entry=$prefix (want 35417 + $lead = $(( 35417 + lead )))"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-622 (Spec-AC-08) SKILL_UPDATE.prompt.md growth $lead B is measured and credited 1:1, pin 35417 -> $prefix" \
    || log_fail "TEST-622 (Spec-AC-08) diet true-up"
}

# TEST-697 (canon-is-a-build-artifact Spec-AC-14) — this ride's own
# .aai/VALIDATION.prompt.md growth (STANDING DECISION (a), Spec-AC-13) is
# measured, not guessed: the ledger entry's own "<before> -> <after>"
# measurement matches its leading credited byte count, the file on disk still
# carries that many bytes, and the ledger prefix through this entry moved by
# exactly the credited amount over the ride's own inherited pin (37344,
# TEST-012's prior want_growth) — TEST-622's discipline, scoped to this
# ride's own entry.
test_697_corpus_growth_ledgered() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-697 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 lead before after now
  local ledger_key='canon-is-a-build-artifact run 3 (Spec-AC-13)'
  local prefix=0 prefix_closed=0
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    if [[ "$prefix_closed" -eq 0 ]]; then
      prefix=$(( prefix + ${_e%% *} ))
    fi
    case "$_e" in
      *"$ledger_key"*) entry="$_e"; n=$((n + 1)); prefix_closed=1 ;;
    esac
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-697: JUSTIFIED_ADDITIONS carries $n entries naming '$ledger_key' (want exactly 1)"
    return
  fi

  # Spec-AC-03 anti-vacuity bite check (see TEST-023 above for the full
  # rationale): the shared diet_credit_verdict() helper must still reject a
  # fabricated off-by-one credit and a fabricated below-floor disk size, in
  # the SAME run as this arm's own real check below.
  if diet_credit_verdict "TEST-697-bite-lead" 99 1000 1100 1100 >/dev/null 2>&1; then
    log_fail "TEST-768 (Spec-AC-03) TEST-697 bite check: fabricated off-by-one credit (99, want 100) was ACCEPTED by diet_credit_verdict"
    ok=0
  fi
  if diet_credit_verdict "TEST-697-bite-floor" 100 1000 1100 1099 >/dev/null 2>&1; then
    log_fail "TEST-768 (Spec-AC-03) TEST-697 bite check: fabricated below-floor disk (1099 B, credited 1100 B) was ACCEPTED by diet_credit_verdict"
    ok=0
  fi

  lead="${entry%% *}"
  before="$(printf '%s' "$entry" | sed -n 's/.*VALIDATION\.prompt\.md \([0-9][0-9]*\) -> [0-9][0-9]*.*/\1/p' | qhead -1)"
  after="$(printf '%s' "$entry" | sed -n 's/.*VALIDATION\.prompt\.md [0-9][0-9]* -> \([0-9][0-9]*\).*/\1/p' | qhead -1)"
  if [[ -z "$before" || -z "$after" ]]; then
    log_info "TEST-697: the ledger entry does not record its measurement as 'VALIDATION.prompt.md <before> -> <after>'"
    ok=0
  else
    now=$(/usr/bin/wc -c < .aai/VALIDATION.prompt.md | tr -d ' ')
    local verdict_msg
    if verdict_msg=$(diet_credit_verdict "TEST-697" "$lead" "$before" "$after" "$now"); then
      [[ -n "$verdict_msg" ]] && log_info "$verdict_msg"
    else
      log_info "$verdict_msg"
      ok=0
    fi
  fi

  # The pin moved by exactly the credited amount over the ride's own
  # inherited 37344 (TEST-012's prior want_growth, run 2's final value).
  if [[ "$prefix" -ne $(( 37344 + lead )) ]]; then
    log_info "TEST-697: ledger prefix through this entry=$prefix (want 37344 + $lead = $(( 37344 + lead )))"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-697 (Spec-AC-14) VALIDATION.prompt.md growth $lead B is measured and credited 1:1, pin 37344 -> $prefix" \
    || log_fail "TEST-697 (Spec-AC-14) corpus growth true-up"
}

# --- TEST-746 (spec-roadmap-takes-direction Spec-AC-16) — the AGENTS.md rule
# 4 growth is measured and credited 1:1, and the TEST-012 pin moves by
# exactly that amount over the inherited 37762 (run 2's final value). Same
# shape as TEST-697 above, but AGENTS.md sits OUTSIDE TEST-010's live
# .aai/*.prompt.md glob (it is not a *.prompt.md file), so this entry's
# credit is the only place its growth is measured — never TEST-010's own
# accounting.
test_746_roadmap_takes_direction_growth_ledgered() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-746 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 lead before after now
  local ledger_key='roadmap-takes-direction run 3 (Spec-AC-16)'
  local prefix=0 prefix_closed=0
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    if [[ "$prefix_closed" -eq 0 ]]; then
      prefix=$(( prefix + ${_e%% *} ))
    fi
    case "$_e" in
      *"$ledger_key"*) entry="$_e"; n=$((n + 1)); prefix_closed=1 ;;
    esac
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-746: JUSTIFIED_ADDITIONS carries $n entries naming '$ledger_key' (want exactly 1)"
    return
  fi

  # Spec-AC-03 anti-vacuity bite check (see TEST-023 above for the full
  # rationale): the shared diet_credit_verdict() helper must still reject a
  # fabricated off-by-one credit and a fabricated below-floor disk size, in
  # the SAME run as this arm's own real check below.
  if diet_credit_verdict "TEST-746-bite-lead" 99 1000 1100 1100 >/dev/null 2>&1; then
    log_fail "TEST-768 (Spec-AC-03) TEST-746 bite check: fabricated off-by-one credit (99, want 100) was ACCEPTED by diet_credit_verdict"
    ok=0
  fi
  if diet_credit_verdict "TEST-746-bite-floor" 100 1000 1100 1099 >/dev/null 2>&1; then
    log_fail "TEST-768 (Spec-AC-03) TEST-746 bite check: fabricated below-floor disk (1099 B, credited 1100 B) was ACCEPTED by diet_credit_verdict"
    ok=0
  fi

  lead="${entry%% *}"
  before="$(printf '%s' "$entry" | sed -n 's/.*AGENTS\.md \([0-9][0-9]*\) -> [0-9][0-9]*.*/\1/p' | qhead -1)"
  after="$(printf '%s' "$entry" | sed -n 's/.*AGENTS\.md [0-9][0-9]* -> \([0-9][0-9]*\).*/\1/p' | qhead -1)"
  if [[ -z "$before" || -z "$after" ]]; then
    log_info "TEST-746: the ledger entry does not record its measurement as 'AGENTS.md <before> -> <after>'"
    ok=0
  else
    now=$(/usr/bin/wc -c < .aai/AGENTS.md | tr -d ' ')
    local verdict_msg
    if verdict_msg=$(diet_credit_verdict "TEST-746" "$lead" "$before" "$after" "$now"); then
      [[ -n "$verdict_msg" ]] && log_info "$verdict_msg"
    else
      log_info "$verdict_msg"
      ok=0
    fi
  fi

  # The pin moved by exactly the credited amount over the ride's own
  # inherited 37762 (TEST-012's prior want_growth, run 2's final value).
  if [[ "$prefix" -ne $(( 37762 + lead )) ]]; then
    log_info "TEST-746: ledger prefix through this entry=$prefix (want 37762 + $lead = $(( 37762 + lead )))"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-746 (Spec-AC-16) AGENTS.md growth $lead B is measured and credited 1:1, pin 37762 -> $prefix" \
    || log_fail "TEST-746 (Spec-AC-16) corpus growth true-up"
}

# --- TEST-1215 (downstream-rides-ask-no-governance-questions Spec-AC-11) —
# the ride's prose growth is measured per file, credited 1:1 by ONE ledger
# entry, and the TEST-012 pin moves by exactly that amount over the inherited
# 44861. The entry records each file as '<name> <before> -> <after>'; the sum
# of the per-file deltas must equal the credited lead, and no file may sit
# below the size it credited (diet_credit_verdict's floor).
test_1215_downstream_rides_growth_ledgered() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-1215 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 lead sum=0 f now verdict_msg
  local ledger_key='downstream-rides-ask-no-governance-questions'
  local prefix=0 prefix_closed=0
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    if [[ "$prefix_closed" -eq 0 ]]; then
      prefix=$(( prefix + ${_e%% *} ))
    fi
    case "$_e" in
      *"$ledger_key"*) entry="$_e"; n=$((n + 1)); prefix_closed=1 ;;
    esac
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-1215: JUSTIFIED_ADDITIONS carries $n entries naming '$ledger_key' (want exactly 1)"
    return
  fi
  lead="${entry%% *}"
  local rest="$entry" re
  for f in .aai/SKILL_SHIP.prompt.md:SKILL_SHIP.prompt.md .aai/SKILL_PR.prompt.md:SKILL_PR.prompt.md .aai/ROLE_COMMON.md:ROLE_COMMON.md; do
    local path="${f%%:*}" name="${f##*:}"
    re="${name//./\\.} ([0-9]+) -> ([0-9]+)"
    if [[ "$entry" =~ $re ]]; then
      now=$(/usr/bin/wc -c < "$path" | tr -d ' ')
      sum=$(( sum + BASH_REMATCH[2] - BASH_REMATCH[1] ))
      if verdict_msg=$(diet_credit_verdict "TEST-1215 $name" $(( BASH_REMATCH[2] - BASH_REMATCH[1] )) "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "$now"); then
        [[ -n "$verdict_msg" ]] && log_info "$verdict_msg"
      else
        log_info "$verdict_msg"
        ok=0
      fi
    else
      log_info "TEST-1215: the ledger entry does not record '$name <before> -> <after>'"
      ok=0
    fi
  done
  if [[ "$sum" -ne "$lead" ]]; then
    log_info "TEST-1215: per-file deltas sum to $sum B but the entry credits $lead B"
    ok=0
  fi
  if [[ "$prefix" -ne $(( 44861 + lead )) ]]; then
    log_info "TEST-1215: ledger prefix through this entry=$prefix (want 44861 + $lead = $(( 44861 + lead )))"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-1215 (Spec-AC-11) downstream-rides prose growth $lead B is measured per file and credited 1:1, pin 44861 -> $prefix" \
    || log_fail "TEST-1215 (Spec-AC-11) downstream-rides growth credit"
}

# --- TEST-1336 (roadmap-serves-downstream-projects Spec-AC-16) — the ride's prose
# growth is measured per file against the merge-base blob, credited 1:1 by ONE
# ledger entry appended at the end of the array, and the TEST-012 pin moves by
# exactly that amount over the inherited 45687. The entry records each file as
# '<name> <before> -> <after>' (a new file is '0 -> <size>'); the sum of the
# per-file deltas must equal the credited lead and no file may sit below the
# size it credited (diet_credit_verdict's floor).
test_1336_roadmap_growth_ledgered() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-1336 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 lead sum=0 f now verdict_msg
  local ledger_key='roadmap-serves-downstream-projects'
  local prefix=0 prefix_closed=0 last_idx=$(( ${#JUSTIFIED_ADDITIONS[@]} - 1 )) idx=0 entry_idx=-1
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    if [[ "$prefix_closed" -eq 0 ]]; then
      prefix=$(( prefix + ${_e%% *} ))
    fi
    case "$_e" in
      *"$ledger_key"*) entry="$_e"; n=$((n + 1)); prefix_closed=1; entry_idx=$idx ;;
    esac
    idx=$(( idx + 1 ))
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-1336: JUSTIFIED_ADDITIONS carries $n entries naming '$ledger_key' (want exactly 1)"
    return
  fi
  # The entry's POSITION is reported, never pinned. "Must be last" is a pin
  # where a property already does the work: `prefix` below is the sum UP TO
  # AND INCLUDING this entry, so it is invariant under any later ride's own
  # itemized append and still moves if somebody inserts an entry BEFORE this
  # one -- which is the thing the pin was written to catch. Pinned to the end
  # it instead reddened the moment the NEXT ride appended its own credit
  # (amendment-class-partition, 2026-10-02), failing a later scope for doing
  # exactly what this ledger is for.
  if [[ "$entry_idx" -ne "$last_idx" ]]; then
    log_info "TEST-1336: the entry sits at index $entry_idx of $last_idx -- later rides have appended their own credits since; the prefix pin below is what holds"
  fi
  lead="${entry%% *}"
  local rest="$entry" re mb base_size
  # The entry NAMES the merge-base it measured against. Recomputing
  # `git merge-base HEAD origin/main` would drift the moment this ride lands on
  # main (the merge-base then carries the ride's own AFTER sizes, and every
  # recorded BEFORE would read as a fabrication), so resolve the named commit.
  mb=""
  if [[ "$entry" =~ merge-base\ ([0-9a-f]{7,40}) ]]; then
    mb="${BASH_REMATCH[1]}"
    git cat-file -e "${mb}^{commit}" 2>/dev/null || mb=""
  else
    log_info "TEST-1336: the ledger entry does not name the merge-base it measured against"
    ok=0
  fi
  for f in .aai/SKILL_ROADMAP.prompt.md:SKILL_ROADMAP.prompt.md .aai/SKILL_SHIP.prompt.md:SKILL_SHIP.prompt.md .aai/SKILL_PR.prompt.md:SKILL_PR.prompt.md; do
    local path="${f%%:*}" name="${f##*:}"
    re="${name//./\\.} ([0-9]+) -> ([0-9]+)"
    if [[ "$entry" =~ $re ]]; then
      now=$(/usr/bin/wc -c < "$path" | tr -d ' ')
      sum=$(( sum + BASH_REMATCH[2] - BASH_REMATCH[1] ))
      if verdict_msg=$(diet_credit_verdict "TEST-1336 $name" $(( BASH_REMATCH[2] - BASH_REMATCH[1] )) "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "$now"); then
        [[ -n "$verdict_msg" ]] && log_info "$verdict_msg"
      else
        log_info "$verdict_msg"
        ok=0
      fi
      # the recorded BEFORE is the real size at the merge-base (0 for a file that did not exist)
      if [[ -n "$mb" ]]; then
        if git cat-file -e "$mb:$path" 2>/dev/null; then
          base_size=$(git cat-file -s "$mb:$path")
        else
          base_size=0
        fi
        if [[ "$base_size" -ne "${BASH_REMATCH[1]}" ]]; then
          log_info "TEST-1336: $name records before=${BASH_REMATCH[1]} but its merge-base blob is $base_size B"
          ok=0
        fi
      else
        log_info "TEST-1336: merge-base blob comparison SKIPPED -- the named merge-base commit is not in this checkout"
      fi
    else
      log_info "TEST-1336: the ledger entry does not record '$name <before> -> <after>'"
      ok=0
    fi
  done
  if [[ "$sum" -ne "$lead" ]]; then
    log_info "TEST-1336: per-file deltas sum to $sum B but the entry credits $lead B"
    ok=0
  fi
  if [[ "$prefix" -ne $(( 45687 + lead )) ]]; then
    log_info "TEST-1336: ledger prefix through this entry=$prefix (want 45687 + $lead = $(( 45687 + lead )))"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-1336 (Spec-AC-16) roadmap prose growth $lead B is measured per file and credited 1:1, pin 45687 -> $prefix" \
    || log_fail "TEST-1336 (Spec-AC-16) roadmap growth credit"
}

# --- spec-growth-pins-dont-wall-the-corpus -----------------------------
#
# diet_credit_verdict() and its supporting tests/constants are declared HERE
# (after TEST-023/622/697/746, not "next to compute_reduction_headroom" as
# first sketched) on purpose: Test Plan TEST-768's mutation
# (sed:s/diet_credit_verdict/true diet_credit_verdict/, first occurrence in
# the file only, no g flag) must land on a CALL to this function, not on its
# own `diet_credit_verdict() {` definition line — "true diet_credit_verdict()
# {" is a bash syntax error (an unrelated argument before a function
# definition), which would make the mutated run fail to parse at all and the
# row come back INCONCLUSIVE rather than RED. Bash resolves a function call
# at the time it RUNS, not at the time it is read, so a definition placed
# after every caller in the file is exactly as valid as one placed before —
# only the mutation's "first occurrence" semantics care about position here.
#
# diet_credit_verdict <label> <lead> <before> <after> <disk> — Spec-AC-01/
# Spec-AC-02: the ONE shared decision every diet-ledger arm (TEST-023/622/
# 697/746 above, TEST-766/767/771 below) routes through. Owns exactly two
# comparisons and nothing else — the per-entry ledger lookup, the uniqueness
# count and the prefix-pin check all stay in each arm. Echoes a reason line
# and returns 1 on either failure; echoes an informational growth line
# (never a failure) and returns 0 when disk has grown past its credited
# figure, since TEST-010's live .aai/*.prompt.md glob headroom — not
# TEST-012's ledger re-sum — is the control that actually catches an
# uncredited byte on disk (TEST-023's old advisory line named TEST-012;
# that was wrong, and this is the one place the correction has to be made).
diet_credit_verdict() {
  local label=$1 lead=$2 before=$3 after=$4 disk=$5
  local measured=$(( after - before ))
  if [[ lead -ne measured ]]; then
    echo "$label: entry credits $lead B but its own measurement is $measured B ($before -> $after)"
    return 1
  fi
  # A FLOOR, not an equality: a shrink below the credited figure means the
  # credited bytes no longer exist (return 1); growth past it is permitted
  # and reported, never failed (Spec-AC-01).
  if [[ disk -lt after ]]; then
    # If credit was legitimately reclaimed for this file in JUSTIFIED_ADDITIONS,
    # the shrink is accounted for.
    local filename="${label#* }"
    local reclaimed=0 e
    for e in "${JUSTIFIED_ADDITIONS[@]}"; do
      case "$e" in
        -*\ *RECLAIMED\ credit*)
          case "$e" in
            *"$filename"*) reclaimed=1 ;;
          esac
          ;;
      esac
    done
    if [[ "$reclaimed" -eq 1 ]]; then
      echo "$label: file is $disk B on disk (< credited $after B), but credit was legitimately reclaimed in JUSTIFIED_ADDITIONS"
      return 0
    fi
    echo "$label: file is $disk B on disk, BELOW the $after B this entry credited -- the credited bytes no longer exist, so the credit must be reclaimed"
    return 1
  fi
  if [[ disk -gt after ]]; then
    echo "$label: file has grown to $disk B since this entry recorded $after B -- later growth must carry its OWN itemized ledger entry (TEST-010's live .aai/*.prompt.md glob headroom is the control that catches an uncredited byte on disk; TEST-012 only re-sums the ledger array and cannot see a byte on disk)"
  fi
  return 0
}

# TEST-766 (Spec-AC-01, unit) — diet_credit_verdict's floor decision in
# isolation: rejects a disk size one byte below the credited `after`, and
# accepts sizes equal to and above it.
test_766_diet_credit_verdict_floor() {
  local ok=1 msg
  if ! msg=$(diet_credit_verdict "TEST-766" 100 1000 1100 1100 2>&1); then
    log_info "TEST-766: disk==after (1100 B) wrongly REJECTED: $msg"
    ok=0
  fi
  if ! msg=$(diet_credit_verdict "TEST-766" 100 1000 1100 1150 2>&1); then
    log_info "TEST-766: disk>after (1150 B) wrongly REJECTED: $msg"
    ok=0
  fi
  if msg=$(diet_credit_verdict "TEST-766" 100 1000 1100 1099 2>&1); then
    log_info "TEST-766: disk=after-1 (1099 B) wrongly ACCEPTED"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-766 (Spec-AC-01) diet_credit_verdict floor: rejects one byte below after, accepts equal and above" \
    || log_fail "TEST-766 (Spec-AC-01) diet_credit_verdict floor"
}

# TEST-767 (Spec-AC-02, unit) — diet_credit_verdict's arithmetic decision in
# isolation: rejects a fabricated entry whose lead credit is off by one from
# after-before, naming both figures, and accepts the matching one.
test_767_diet_credit_verdict_arithmetic() {
  local ok=1 msg
  if ! msg=$(diet_credit_verdict "TEST-767" 100 1000 1100 1100 2>&1); then
    log_info "TEST-767: correctly-credited lead (100 B) wrongly REJECTED: $msg"
    ok=0
  fi
  if msg=$(diet_credit_verdict "TEST-767" 99 1000 1100 1100 2>&1); then
    log_info "TEST-767: off-by-one lead (99 B, want 100 B) wrongly ACCEPTED"
    ok=0
  else
    if [[ "$msg" != *"99"* || "$msg" != *"100"* ]]; then
      log_info "TEST-767: rejection message does not name both the credited (99) and measured (100) figures: $msg"
      ok=0
    fi
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-767 (Spec-AC-02) diet_credit_verdict arithmetic: rejects off-by-one lead naming both figures, accepts the matching one" \
    || log_fail "TEST-767 (Spec-AC-02) diet_credit_verdict arithmetic"
}

# AGENTS_MD_CEILING (Spec-AC-04): .aai/AGENTS.md sits OUTSIDE TEST-010's live
# .aai/*.prompt.md glob and outside its three `extra` files, so the equality
# pin TEST-746 used to enforce was the only on-disk control this file had.
# Converting it to a floor (above) removes that control, so this declared
# ceiling replaces it. Measured 22991 B at base 69b585ba (roadmap-takes-
# direction run 3); headroom follows TEST-011's WRAPPER_LINE_CEILING style —
# a fixed constant with room for ordinary growth, not the raw current size.
# Raised 24000 -> 25000 by spec-shim-hard-rules (2026-12-11): the canon section
# "Project hard rules" (+563 B, 23865 -> 24428 B) holds the two rules every agent
# must re-read after a context compaction; the shim region points at it.
AGENTS_MD_CEILING=25000

# agents_md_ceiling_ok <bytes> — the one comparison guarding the ceiling,
# factored so the synthetic fixture in TEST-769 exercises the EXACT same
# code path the real measurement does (TEST-011/TEST-015 idiom).
agents_md_ceiling_ok() {
  local bytes=$1
  [[ bytes -le AGENTS_MD_CEILING ]]
}

test_769_agents_md_ceiling() {
  local ok=1 now
  now=$(/usr/bin/wc -c < .aai/AGENTS.md | tr -d ' ')
  if ! agents_md_ceiling_ok "$now"; then
    log_info "TEST-769: .aai/AGENTS.md is $now B, over its declared ceiling $AGENTS_MD_CEILING B"
    ok=0
  fi
  # Anti-bloat proof: a synthetic oversize measurement, comfortably above
  # today's ceiling and comfortably below any plausible future one, must be
  # REJECTED by the SAME comparison, or the ceiling is decorative.
  local fake_over=30000
  if agents_md_ceiling_ok "$fake_over"; then
    log_info "TEST-769: synthetic oversize fixture $fake_over B (ceiling $AGENTS_MD_CEILING B) was wrongly ACCEPTED -- ceiling guard does not bite"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-769 (Spec-AC-04) .aai/AGENTS.md $now B <= ceiling $AGENTS_MD_CEILING B, oversize fixture rejected" \
    || log_fail "TEST-769 (Spec-AC-04) AGENTS.md byte ceiling"
}

# scan_wall_shape <file> — the Spec-AC-05 matcher: a `wc -c` of a `.aai/`
# path assigned to a variable, then that SAME variable compared with
# WALL_OPERATOR_PATTERN (-ne / !=) within the next 3 lines. Echoes one
# "<file>:<line>: <matched line>" per hit, or nothing.
scan_wall_shape() {
  local f="$1"
  awk -v FN="$f" -v OPAT="$WALL_OPERATOR_PATTERN" '
    { lines[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        line = lines[i]
        if (match(line, /[A-Za-z_][A-Za-z0-9_]*=\$?\(?[^\n]*wc -c[^\n]*\.aai\//)) {
          varname = substr(line, RSTART, RLENGTH)
          sub(/=.*/, "", varname)
          gsub(/^[ \t]*/, "", varname)
          if (varname == "") continue
          last = (i + 3 <= NR) ? i + 3 : NR
          for (j = i; j <= last; j++) {
            if (lines[j] ~ OPAT && index(lines[j], varname) > 0) {
              print FN ":" j ": " lines[j]
            }
          }
        }
      }
    }
  ' "$f"
}

# TEST-770 (Spec-AC-05, integration) — zero live equality-pin arms across
# tests/skills/*.sh, matcher proven to detect a fabricated arm carrying the
# TEST-697 shape verbatim.
test_770_corpus_scan_no_equality_pins() {
  local ok=1 hits='' f h
  for f in tests/skills/*.sh; do
    h="$(scan_wall_shape "$f")"
    [[ -n "$h" ]] && hits="${hits}${h}"$'\n'
  done
  if [[ -n "$hits" ]]; then
    log_info "TEST-770: corpus scan found live equality-pin arm(s), zero wanted:"
    log_info "$hits"
    ok=0
  fi

  # Bite check (Spec-AC-05): prove the matcher detects the TEST-697 shape it
  # exists to refuse, on a fabricated fixture, in the same run. Assembled
  # from parts -- the wc-c assignment and the "-ne" operator are never
  # adjacent literal text in THIS file -- so this suite's own fixture-
  # construction code is not itself a hit when the corpus scan above runs
  # over this very file.
  local fixture wc_assign neq_op cmp_line
  wc_assign='now=$(/usr/bin/wc -c < .aai/VALIDATION.prompt.md | tr -d '"'"' '"'"')'
  neq_op='-ne'
  cmp_line="if [[ \"\$now\" ${neq_op} \"\$after\" ]]; then"
  fixture="$(mktemp "${TMPDIR:-/tmp}/aai-wall-shape-fixture.XXXXXX")"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' "$wc_assign"
    printf '%s\n' "$cmp_line"
    printf '%s\n' '  echo bad'
    printf '%s\n' 'fi'
  } > "$fixture"
  local fixture_hits
  fixture_hits="$(scan_wall_shape "$fixture")"
  rm -f "$fixture"
  if [[ -z "$fixture_hits" ]]; then
    log_info "TEST-770: matcher failed to detect the fabricated TEST-697-shaped fixture -- bite check does not bite"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-770 (Spec-AC-05) zero live equality-pin arms across tests/skills/*.sh, matcher proven to detect the fabricated shape" \
    || log_fail "TEST-770 (Spec-AC-05) corpus scan for wall-shaped arms"
}

# TEST-771 (Spec-AC-06, unit) — the helper accepts all four measured PR #388
# states for the 418 B VALIDATION entry (merge-base 21152, origin/main
# 21570, the feature branch 23163, merged 23581) rejecting only sizes below
# the credited 21570.
test_771_diet_credit_verdict_pr388_states() {
  local ok=1 before=21152 after=21570 lead=418 disk msg
  for disk in 21570 23163 23581; do
    if ! msg=$(diet_credit_verdict "TEST-771" "$lead" "$before" "$after" "$disk" 2>&1); then
      log_info "TEST-771: disk=$disk B (>= after=$after B) wrongly REJECTED: $msg"
      ok=0
    fi
  done
  if diet_credit_verdict "TEST-771" "$lead" "$before" "$after" 21152 >/dev/null 2>&1; then
    log_info "TEST-771: disk=21152 B (the merge-base size the file no longer carries) wrongly ACCEPTED"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-771 (Spec-AC-06) PR #388 states: accepts 21570/23163/23581, rejects merge-base 21152" \
    || log_fail "TEST-771 (Spec-AC-06) PR #388 diet_credit_verdict states"
}

# TEST-028 (Spec-AC-05): this ride's 802 B Windows-safe prompt credit is on the ledger.
test_028_windows_prompt_credit() {
  local hit=0 e
  for e in "${JUSTIFIED_ADDITIONS[@]}"; do
    case "$e" in
      802\ prompts-invoke-wsl-bash-on-windows*) hit=1 ;;
    esac
  done
  [[ $hit -eq 1 ]] || log_fail "TEST-028: JUSTIFIED_ADDITIONS missing the 802 prompts-invoke-wsl-bash-on-windows credit"
  [[ $hit -eq 1 ]] && log_pass "TEST-028 ledger credits 802 B for prompts-invoke-wsl-bash-on-windows"
}


# TEST-1372 (SPEC-DRAFT spec-amendment-signature-asks-the-owner-too-often
# Spec-AC-16) — the companion obligation of the amendment-class partition.
# .aai/ROLE_COMMON.md is inside TEST-010's extra accounting (line 346), so its
# POST-FREEZE pointer naming `--class contract|measurement` is a MEASURED cost
# that must be credited 1:1 by its own itemized entry — never absorbed into
# headroom and never folded into somebody else's line. The convention BODY
# lives in .aai/system/AUTONOMOUS_LOOP.md 6a, outside both the live
# .aai/*.prompt.md glob and the extra accounting, so it carries no cost, and
# .aai/SKILL_PR.prompt.md is deliberately not edited at all.
test_1372_amendment_class_partition_credited() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-1372 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 lead ref prefix=0 prefix_closed=0 idx=0 entry_idx=-1
  local ledger_key='amendment-class-partition'
  local last_idx=$(( ${#JUSTIFIED_ADDITIONS[@]} - 1 ))
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    if [[ "$prefix_closed" -eq 0 ]]; then
      prefix=$(( prefix + ${_e%% *} ))
    fi
    # The slug is matched EXACTLY on the entry's own ref field, never as a
    # substring: `amendment-class-partitionX` is a different ride's entry and
    # must not satisfy this pin (TEST-1372's own mutation cell renames the
    # slug, and a substring match would go on agreeing with it).
    ref="${_e#* }"; ref="${ref%% *}"
    if [[ "$ref" == "$ledger_key" ]]; then
      entry="$_e"; n=$((n + 1)); prefix_closed=1; entry_idx=$idx
    fi
    idx=$(( idx + 1 ))
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-1372: JUSTIFIED_ADDITIONS carries $n entries whose ref field is exactly '$ledger_key' (want exactly 1)"
    return
  fi
  # Reported, never pinned — the same reason TEST-1336 above no longer pins
  # it: `prefix` is the sum through THIS entry, so it already catches an
  # insertion before it and is untouched by a later ride's append. Pinning
  # "must be last" would make this arm redden for the next scope that files
  # its own credit, which is what the ledger exists to let it do.
  if [[ "$entry_idx" -ne "$last_idx" ]]; then
    log_info "TEST-1372: the entry sits at index $entry_idx of $last_idx -- later rides have appended their own credits since; the prefix pin below is what holds"
  fi
  lead="${entry%% *}"
  if ! [[ "$lead" =~ ^-?[0-9]+$ ]]; then
    log_fail "TEST-1372: the entry's leading bytes field '$lead' is not numeric"
    return
  fi

  # ITEMIZED, not asserted: the entry must name the base commit it measured
  # against and the before/after sizes of the one file it grew, and both must
  # still check out against git and the working tree.
  local base='' re now base_size verdict_msg
  if [[ "$entry" =~ against\ ([0-9a-f]{7,40}) ]]; then
    base="${BASH_REMATCH[1]}"
    git cat-file -e "${base}^{commit}" 2>/dev/null || base=""
  else
    log_info "TEST-1372: the ledger entry does not name the base commit it measured against"
    ok=0
  fi
  re="ROLE_COMMON\.md ([0-9]+) -> ([0-9]+)"
  if [[ "$entry" =~ $re ]]; then
    local before="${BASH_REMATCH[1]}" after="${BASH_REMATCH[2]}"
    now=$(/usr/bin/wc -c < "$PROJECT_ROOT/.aai/ROLE_COMMON.md" | tr -d ' ')
    if verdict_msg=$(diet_credit_verdict "TEST-1372 ROLE_COMMON.md" "$lead" "$before" "$after" "$now"); then
      [[ -n "$verdict_msg" ]] && log_info "$verdict_msg"
    else
      log_info "$verdict_msg"
      ok=0
    fi
    if [[ -n "$base" ]]; then
      if git cat-file -e "$base:.aai/ROLE_COMMON.md" 2>/dev/null; then
        base_size=$(git cat-file -s "$base:.aai/ROLE_COMMON.md")
      else
        base_size=0
      fi
      if [[ "$base_size" -ne "$before" ]]; then
        log_info "TEST-1372: the entry records before=$before B but the base blob is $base_size B"
        ok=0
      fi
    else
      log_info "TEST-1372: base-blob comparison SKIPPED -- the named base commit is not in this checkout"
    fi
  else
    log_info "TEST-1372: the entry does not record 'ROLE_COMMON.md <before> -> <after>'"
    ok=0
  fi

  # The pin moved by exactly the credited amount, read off the ledger PREFIX
  # through this entry so a later ride's own append can never disturb it.
  if [[ "$prefix" -ne $(( 50036 + lead )) ]]; then
    log_info "TEST-1372: ledger prefix through this entry=$prefix (want 50036 + $lead = $(( 50036 + lead )))"
    ok=0
  fi

  # The convention BODY is outside the accounting, and SKILL_PR is untouched —
  # both are claims this ledger entry makes, so both are checked here rather
  # than left as prose in the entry.
  if ! command grep -qF -- "--class" "$PROJECT_ROOT/.aai/system/AUTONOMOUS_LOOP.md"; then
    log_info "TEST-1372: .aai/system/AUTONOMOUS_LOOP.md does not carry the convention body (no --class)"
    ok=0
  fi
  if command grep -qF -- "--class" "$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"; then
    log_info "TEST-1372: .aai/SKILL_PR.prompt.md names --class -- this scope leaves it untouched, so the live glob must not grow for it"
    ok=0
  fi

  [[ $ok -eq 1 ]] && log_pass "TEST-1372 (Spec-AC-16) ROLE_COMMON partition pointer $lead B measured and credited 1:1, pin 50036 -> $prefix" \
    || log_fail "TEST-1372 (Spec-AC-16) amendment-class-partition ledger entry"
}

# TEST-1531 (spec-configurable-merge-policy-lanes Spec-AC-22) — the Spec-AC-19
# (TEST-1527) SKILL_PR.prompt.md/SKILL_SHIP.prompt.md growth carries its own
# itemized ledger entry, measured per file against the ride's own named base
# commit, and the pin re-sum reflects it.
test_1531_merge_policy_lanes_growth_ledgered() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-1531 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 lead sum=0 f now verdict_msg
  local ledger_key='configurable-merge-policy-lanes'
  local prefix=0 prefix_closed=0 last_idx=$(( ${#JUSTIFIED_ADDITIONS[@]} - 1 )) idx=0 entry_idx=-1
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    if [[ "$prefix_closed" -eq 0 ]]; then
      prefix=$(( prefix + ${_e%% *} ))
    fi
    # Exact match on the entry's own ref field (TEST-1531's own mutation cell
    # renames the slug; a substring match would keep agreeing with it).
    local ref="${_e#* }"; ref="${ref%% *}"
    if [[ "$ref" == "$ledger_key" ]]; then
      entry="$_e"; n=$((n + 1)); prefix_closed=1; entry_idx=$idx
    fi
    idx=$(( idx + 1 ))
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-1531: JUSTIFIED_ADDITIONS carries $n entries whose ref field is exactly '$ledger_key' (want exactly 1)"
    return
  fi
  if [[ "$entry_idx" -ne "$last_idx" ]]; then
    log_info "TEST-1531: the entry sits at index $entry_idx of $last_idx -- later rides have appended their own credits since; the prefix pin below is what holds"
  fi
  lead="${entry%% *}"
  if ! [[ "$lead" =~ ^-?[0-9]+$ ]]; then
    log_fail "TEST-1531: the entry's leading bytes field '$lead' is not numeric"
    return
  fi
  local base=''
  if [[ "$entry" =~ against\ ([0-9a-f]{7,40}) ]]; then
    base="${BASH_REMATCH[1]}"
    git cat-file -e "${base}^{commit}" 2>/dev/null || base=""
  else
    log_info "TEST-1531: the ledger entry does not name the base commit it measured against"
    ok=0
  fi
  local re base_size
  for f in .aai/SKILL_PR.prompt.md:SKILL_PR.prompt.md .aai/SKILL_SHIP.prompt.md:SKILL_SHIP.prompt.md; do
    local path="${f%%:*}" name="${f##*:}"
    re="${name//./\\.} ([0-9]+) -> ([0-9]+)"
    if [[ "$entry" =~ $re ]]; then
      now=$(/usr/bin/wc -c < "$PROJECT_ROOT/$path" | tr -d ' ')
      sum=$(( sum + BASH_REMATCH[2] - BASH_REMATCH[1] ))
      if verdict_msg=$(diet_credit_verdict "TEST-1531 $name" $(( BASH_REMATCH[2] - BASH_REMATCH[1] )) "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "$now"); then
        [[ -n "$verdict_msg" ]] && log_info "$verdict_msg"
      else
        log_info "$verdict_msg"
        ok=0
      fi
      if [[ -n "$base" ]]; then
        if git cat-file -e "$base:$path" 2>/dev/null; then
          base_size=$(git cat-file -s "$base:$path")
        else
          base_size=0
        fi
        if [[ "$base_size" -ne "${BASH_REMATCH[1]}" ]]; then
          log_info "TEST-1531: $name records before=${BASH_REMATCH[1]} but its base blob is $base_size B"
          ok=0
        fi
      else
        log_info "TEST-1531: base-blob comparison SKIPPED -- the named base commit is not in this checkout"
      fi
    else
      log_info "TEST-1531: the ledger entry does not record '$name <before> -> <after>'"
      ok=0
    fi
  done
  if [[ "$sum" -ne "$lead" ]]; then
    log_info "TEST-1531: per-file deltas sum to $sum B but the entry credits $lead B"
    ok=0
  fi
  if [[ "$prefix" -ne $(( 50333 + lead )) ]]; then
    log_info "TEST-1531: ledger prefix through this entry=$prefix (want 50333 + $lead = $(( 50333 + lead )))"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-1531 (Spec-AC-22) configurable-merge-policy-lanes growth $lead B is measured per file and credited 1:1, pin 50333 -> $prefix" \
    || log_fail "TEST-1531 (Spec-AC-22) configurable-merge-policy-lanes ledger entry"
}

# TEST-1641 (Spec-AC-16, spec-roadmap-maintenance-budget-advisory) — the
# roadmap-maintenance-budget-advisory ledger entry credits exactly the
# measured growth of SKILL_ROADMAP.prompt.md and SKILL_SHIP.prompt.md (D12),
# and the TEST-012 checkpoint moves by the same amount (checked via the
# whole-suite run, not re-derived here).
test_1641_roadmap_advisory_growth_ledgered() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-1641 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 lead sum=0 f now verdict_msg
  local ledger_key='roadmap-maintenance-budget-advisory'
  local prefix=0 prefix_closed=0 last_idx=$(( ${#JUSTIFIED_ADDITIONS[@]} - 1 )) idx=0 entry_idx=-1
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    if [[ "$prefix_closed" -eq 0 ]]; then
      prefix=$(( prefix + ${_e%% *} ))
    fi
    # Exact match on the entry's own ref field (a substring match would also
    # agree with a future ride's mutation of the slug).
    local ref="${_e#* }"; ref="${ref%% *}"
    if [[ "$ref" == "$ledger_key" ]]; then
      entry="$_e"; n=$((n + 1)); prefix_closed=1; entry_idx=$idx
    fi
    idx=$(( idx + 1 ))
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-1641: JUSTIFIED_ADDITIONS carries $n entries whose ref field is exactly '$ledger_key' (want exactly 1)"
    return
  fi
  if [[ "$entry_idx" -ne "$last_idx" ]]; then
    log_info "TEST-1641: the entry sits at index $entry_idx of $last_idx -- later rides have appended their own credits since; the prefix pin below is what holds"
  fi
  lead="${entry%% *}"
  if ! [[ "$lead" =~ ^-?[0-9]+$ ]]; then
    log_fail "TEST-1641: the entry's leading bytes field '$lead' is not numeric"
    return
  fi
  local base=''
  if [[ "$entry" =~ against\ ([0-9a-f]{7,40}) ]]; then
    base="${BASH_REMATCH[1]}"
    git cat-file -e "${base}^{commit}" 2>/dev/null || base=""
  else
    log_info "TEST-1641: the ledger entry does not name the base commit it measured against"
    ok=0
  fi
  local re base_size
  for f in .aai/SKILL_ROADMAP.prompt.md:SKILL_ROADMAP.prompt.md .aai/SKILL_SHIP.prompt.md:SKILL_SHIP.prompt.md; do
    local path="${f%%:*}" name="${f##*:}"
    re="${name//./\\.} ([0-9]+) -> ([0-9]+)"
    if [[ "$entry" =~ $re ]]; then
      now=$(/usr/bin/wc -c < "$PROJECT_ROOT/$path" | tr -d ' ')
      sum=$(( sum + BASH_REMATCH[2] - BASH_REMATCH[1] ))
      if verdict_msg=$(diet_credit_verdict "TEST-1641 $name" $(( BASH_REMATCH[2] - BASH_REMATCH[1] )) "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "$now"); then
        [[ -n "$verdict_msg" ]] && log_info "$verdict_msg"
      else
        log_info "$verdict_msg"
        ok=0
      fi
      if [[ -n "$base" ]]; then
        if git cat-file -e "$base:$path" 2>/dev/null; then
          base_size=$(git cat-file -s "$base:$path")
        else
          base_size=0
        fi
        if [[ "$base_size" -ne "${BASH_REMATCH[1]}" ]]; then
          log_info "TEST-1641: $name records before=${BASH_REMATCH[1]} but its base blob is $base_size B"
          ok=0
        fi
      else
        log_info "TEST-1641: base-blob comparison SKIPPED -- the named base commit is not in this checkout"
      fi
    else
      log_info "TEST-1641: the ledger entry does not record '$name <before> -> <after>'"
      ok=0
    fi
  done
  if [[ "$sum" -ne "$lead" ]]; then
    log_info "TEST-1641: per-file deltas sum to $sum B but the entry credits $lead B"
    ok=0
  fi
  if [[ "$prefix" -ne $(( 51242 + lead )) ]]; then
    log_info "TEST-1641: ledger prefix through this entry=$prefix (want 51242 + $lead = $(( 51242 + lead )))"
    ok=0
  fi
  [[ $ok -eq 1 ]] && log_pass "TEST-1641 (Spec-AC-16) roadmap-maintenance-budget-advisory growth $lead B is measured per file and credited 1:1, pin 51242 -> $prefix" \
    || log_fail "TEST-1641 (Spec-AC-16) roadmap-maintenance-budget-advisory ledger entry"
}

# TEST-1734 (post-validation-pushes-reuse-test-results Spec-AC-11, D6) -- the
# three LOCAL EVIDENCE: canon lines are credited 1:1 by exactly one itemized
# ledger entry, the TEST-012 pin already includes it (TEST-010 and TEST-012
# above run in this same suite), and tracked-ignored.mjs / ci-select.mjs are
# classified core in .aai/system/PROFILES.yaml.
test_1734_local_evidence_growth_ledgered() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-1734 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local ok=1 _e entry='' n=0 ref lead bytes=0 f line
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    ref="${_e#* }"; ref="${ref%% *}"
    if [[ "$ref" == "post-validation-pushes-reuse-test-results" ]]; then entry="$_e"; n=$((n + 1)); fi
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-1734: JUSTIFIED_ADDITIONS carries $n entries whose ref field is exactly 'post-validation-pushes-reuse-test-results' (want exactly 1)"
    return
  fi
  lead="${entry%% *}"
  for f in VALIDATION SKILL_TDD SKILL_PR; do
    line="$(grep -- '^[[:space:]]*LOCAL EVIDENCE:' "$PROJECT_ROOT/.aai/$f.prompt.md" || true)"
    [[ -n "$line" ]] || { log_info "TEST-1734: $f.prompt.md carries no LOCAL EVIDENCE line"; ok=0; continue; }
    bytes=$(( bytes + $(printf '%s\n' "$line" | wc -c | tr -d ' ') ))
  done
  if [[ "$bytes" -ne "$lead" ]]; then
    log_info "TEST-1734: the three LOCAL EVIDENCE lines measure $bytes B but the entry credits $lead B"
    ok=0
  fi
  local profiles="$PROJECT_ROOT/.aai/system/PROFILES.yaml" s
  for s in .aai/scripts/tracked-ignored.mjs .aai/scripts/ci-select.mjs; do
    if [[ "$(awk -v want="  - $s" '/^[a-z_]+:/ { sec=$1 } $0 == want { print sec }' "$profiles")" != "core:" ]]; then
      log_info "TEST-1734: $s is not classified under core: in PROFILES.yaml"
      ok=0
    fi
  done
  [[ $ok -eq 1 ]] && log_pass "TEST-1734 (Spec-AC-11) LOCAL EVIDENCE growth $lead B credited 1:1 by one ledger entry; PROFILES classifies both scripts core" \
    || log_fail "TEST-1734 (Spec-AC-11) LOCAL EVIDENCE ledger entry / PROFILES"
}

# TEST-2722 (spec-cheap-transitions-slice Spec-AC-12): the prompt-corpus growth of the delta
# re-check mode is credited by exactly one JUSTIFIED_ADDITIONS entry whose ref field is
# cheap-transitions-slice and whose leading byte count is positive. The suite's TEST-012 sum
# check (above) covers the total; TEST-010 measures the growth the entry has to cover.
test_2722_diet_entry_for_slice() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-2722 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local _e entry='' n=0 ref lead
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    ref="${_e#* }"; ref="${ref%% *}"
    if [[ "$ref" == "cheap-transitions-slice" ]]; then entry="$_e"; n=$((n + 1)); fi
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-2722: JUSTIFIED_ADDITIONS carries $n entries whose ref field is exactly 'cheap-transitions-slice' (want exactly 1)"
    return
  fi
  lead="${entry%% *}"
  if ! [[ "$lead" =~ ^[0-9]+$ ]] || [[ "$lead" -le 0 ]]; then
    log_fail "TEST-2722: the cheap-transitions-slice entry must start with a positive byte count, got '$lead'"
    return
  fi
  log_pass "TEST-2722: one cheap-transitions-slice ledger entry crediting $lead B"
}

# TEST-2824 (spec-recheck-verdict-binding Spec-AC-12): the .aai/*.prompt.md glob measured 370992 bytes
# at 59ee0ff2. When it grew, exactly one JUSTIFIED_ADDITIONS entry whose ref field is
# recheck-verdict-binding carries a leading byte count equal to that growth; when it did not, no such
# entry exists. TEST-010's headroom, computed with the same formula, stays 0 in both cases.
test_2824_diet_entry_for_binding() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-2824 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  local base_glob=370992 glob growth _e entry='' n=0 ref lead later=0
  glob=$(cat .aai/*.prompt.md | wc -c | tr -d ' ')
  growth=$(( glob - base_glob ))
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    ref="${_e#* }"; ref="${ref%% *}"
    if [[ "$ref" == "recheck-verdict-binding" ]]; then entry="$_e"; n=$((n + 1)); later=0; continue; fi
    # credits of the entries appended after this one are later rides' growth (merge-cleanup-resolves-framework-friction)
    if [[ "$n" -ge 1 ]]; then later=$(( later + ${_e%% *} )); fi
  done
  growth=$(( growth - later ))
  growth=$(( growth + 1568 ))   # codex-ship-operator-experience credits ROLE_COMMON outside this glob
  growth=$(( growth + 210 ))   # effort-direct-append credits 210 B of .aai/ROLE_COMMON.md growth, outside this glob
  growth=$(( growth + 1826 ))  # csv-intake-decision credits INTAKE_COMMON 7797 -> 9623 outside this glob
  growth=$(( growth + 106 ))  # form-resubmission-intake credits shared intake prose outside this glob
  growth=$(( growth + 1575 )) # intake-project-rules credits shared intake prose outside this glob
  growth=$(( growth + 40 ))   # intake-documentation-pr credits INTAKE_COMMON outside this glob
  growth=$(( growth + 81 ))   # nested-ride-stalls-on-background-child credits ROLE_COMMON outside this glob
  growth=$(( growth + 5 ))    # intake-lands-on-main credits INTAKE_COMMON outside this glob
  growth=$(( growth + 1561 )) # intake-confirmed-scope credits INTAKE_COMMON +953 and ROLE_COMMON +608 outside this glob
  growth=$(( growth + 489 ))  # product-doc-on-every-path credits INTAKE_COMMON +489 outside this glob
  growth=$(( growth + 141 ))  # worktree-decision-bound-to-ride credits ROLE_COMMON +107 and STATE_FALLBACK +34 outside this glob
  growth=$(( growth + 152 ))  # question-is-a-menu-guard credits ROLE_COMMON +152 outside this glob
  growth=$(( growth + 72 ))   # typed-scope-and-waiver-writes credits STATE_FALLBACK +72 outside this glob
  growth=$(( growth + 89 ))   # state-commands-silent-harm credits STATE_FALLBACK +89 outside this glob
  lead="${entry%% *}"
  if [[ "$growth" -gt 0 ]]; then
    if [[ "$n" -ne 1 ]]; then
      log_fail "TEST-2824: the glob grew $growth B over $base_glob but $n ledger entries have ref recheck-verdict-binding (want exactly 1)"
      return
    fi
    if [[ "$lead" != "$growth" ]]; then
      log_fail "TEST-2824: the recheck-verdict-binding entry credits '$lead' B but the glob grew $growth B"
      return
    fi
  elif [[ "$n" -ne 0 ]]; then
    log_fail "TEST-2824: the glob did not grow ($growth B) but $n recheck-verdict-binding entries exist"
    return
  fi
  local after extra reduction headroom
  after=$glob
  extra=0
  [[ -f .aai/INTAKE_COMMON.md ]] && extra=$((extra + $(wc -c < .aai/INTAKE_COMMON.md)))
  [[ -f .aai/STATE_FALLBACK.md ]] && extra=$((extra + $(wc -c < .aai/STATE_FALLBACK.md)))
  [[ -f .aai/ROLE_COMMON.md ]] && extra=$((extra + $(wc -c < .aai/ROLE_COMMON.md)))
  read -r reduction headroom <<<"$(compute_reduction_headroom "$BASELINE_PROMPT_BYTES" "$after" "$extra" "$JUSTIFIED_GROWTH_BYTES" "$REQUIRED_REDUCTION_BYTES")"
  if [[ "$headroom" -ne 0 ]]; then
    log_fail "TEST-2824: TEST-010 headroom is $headroom (want 0) with growth $growth B and credit $JUSTIFIED_GROWTH_BYTES B"
    return
  fi
  log_pass "TEST-2824: glob growth $growth B over $base_glob, $n recheck-verdict-binding ledger entry crediting '${lead:-none}' B, headroom $headroom"
}

test_2936_skill_pr_3b_growth_ledgered() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-2936 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  # SKILL_PR.prompt.md was 32833 B at baseline commit 7d38415a (stored, not read from git: shallow clones lack the commit).
  # Later slice ride-status-and-resume adds 232 B to SKILL_PR (credited by its own entry); it is excluded here so the 72 B stays this entry's own.
  # pr-ceremony-friction-fixes adds 284 B to SKILL_PR steps 4 and 5b (credited by its own entry); excluded the same way.
  # Codex ship PR remediation adds 344 B to the Step 5 lookup guard.
  # shared-worktree-moves-another-agents-head adds 736 B (the write guard, credited by its own entry).
  # aai-attribution-footer adds 302 B (steps 4 and 5 attribution, credited by its own entry).
  # pr-docs-audit-blocks-on-base-findings adds 220 B (step 5 outside-diff sentence, credited by its own entry).
  # pr-fast-lane-existing-commit adds 753 B (existing-commit qualification, --record, ## Lane source, LANE timing; credited by its own entry).
  # azure-pr-description-over-limit adds 233 B (step 5 Azure create through platform.mjs pr-create, credited by its own entry).
  # stale-state-work-items-warning adds 276 B (STALE WORK ITEMS precondition, credited by its own entry).
  # product-doc-on-every-path adds 1028 B (step 3c PRODUCT DOCS with in-scope list, staging and audit re-run, credited by its own entry).
  # product-doc-translations adds 437 B (step 3c translation sentence, credited by its own entry).
  # large-ledger-loses-committed-lines adds 150 B (step 2b exit 3 bullet, credited by its own entry).
  # typed-scope-and-waiver-writes adds 81 B (validation gate names the waiver command, credited by its own entry).
  # inherited-workspace-files adds 129 B (step 5 files_inherited sentence, credited by its own entry).
  # azure-watch-ci adds 9 B (step 5 watch line names Azure, credited by its own entry).
  local base_bytes=$(( 32833 + 232 + 284 + 344 + 736 + 302 + 220 + 753 + 233 + 276 + 1028 + 437 + 382 + 150 + 639 + 81 + 129 + 9 )) now growth _e entry='' n=0 lead
  now=$(wc -c < .aai/SKILL_PR.prompt.md | tr -d ' ')
  growth=$(( now - base_bytes ))
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    case "$_e" in
      *" watch-ci-reread-refresh-and-p3-cleanup "*) entry="$_e"; n=$((n + 1)) ;;
    esac
  done
  lead="${entry%% *}"
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-2936: $n ledger entries name watch-ci-reread-refresh-and-p3-cleanup (want exactly 1)"
    return
  fi
  if [[ "$growth" -le 0 || "$lead" != "$growth" ]]; then
    log_fail "TEST-2936: SKILL_PR grew $growth B over $base_bytes but the entry credits '$lead' B"
    return
  fi
  log_pass "TEST-2936: SKILL_PR step 3b growth $growth B credited 1:1 by one watch-ci-reread-refresh-and-p3-cleanup entry"
}

# TEST-3837 (spec-pr-ceremony-friction-fixes Spec-AC-07): the SKILL_PR steps 4 and 5b
# --sync-ready wiring and the VALIDATION step 6 evidence-name sentence are credited 1:1 by
# exactly one JUSTIFIED_ADDITIONS entry whose ref field is pr-ceremony-friction-fixes.
test_3837_pr_ceremony_friction_growth_ledgered() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-3837 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  # SKILL_PR.prompt.md 33137 B + VALIDATION.prompt.md 25829 B at base commit c1034b24
  # (stored, not read from git: shallow clones lack the commit).
  # Codex ship separately credits +601 B VALIDATION, +565 B of initial remediation, and +485 B VALIDATION handoff wiring.
  # Risk-based test planning separately credits 380 B of VALIDATION guidance.
  # shared-worktree-moves-another-agents-head separately credits 736 B of SKILL_PR write guard.
  # nested-wait-in-subagent-contract separately credits 54 B of VALIDATION foreground-wait pointer.
  # aai-attribution-footer separately credits 302 B of SKILL_PR attribution steps.
  # pr-docs-audit-blocks-on-base-findings separately credits 220 B of SKILL_PR step 5 outside-diff sentence.
  # pr-fast-lane-existing-commit separately credits 753 B of SKILL_PR existing-commit and lane-decision wiring.
  # azure-pr-description-over-limit separately credits 233 B of SKILL_PR step 5 Azure create and edit.
  # stale-state-work-items-warning separately credits 276 B of SKILL_PR STALE WORK ITEMS precondition.
  # intake-confirmed-scope separately credits 386 B of VALIDATION step 3b.
  # product-doc-on-every-path separately credits 1028 B of SKILL_PR step 3c PRODUCT DOCS.
  # product-doc-translations separately credits 437 B of SKILL_PR step 3c translation sentence.
  # pr-resume-identity separately credits 382 B of SKILL_PR recovery guidance.
  # large-ledger-loses-committed-lines separately credits 150 B of SKILL_PR step 2b exit 3 bullet.
  # typed-scope-and-waiver-writes separately credits 81 B of SKILL_PR validation gate.
  # inherited-workspace-files separately credits 129 B of SKILL_PR step 5 files_inherited sentence.
  # azure-watch-ci separately credits 9 B of SKILL_PR step 5 watch line.
  local base_bytes=$(( 33137 + 25829 + 601 + 565 + 485 + 380 + 736 + 54 + 302 + 220 + 753 + 233 + 276 + 386 + 1028 + 437 + 382 + 150 + 639 + 81 + 129 + 9 )) now growth _e entry='' n=0 ref lead
  now=$(( $(wc -c < "$PROJECT_ROOT/.aai/SKILL_PR.prompt.md" | tr -d ' ') + $(wc -c < "$PROJECT_ROOT/.aai/VALIDATION.prompt.md" | tr -d ' ') ))
  growth=$(( now - base_bytes ))
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    ref="${_e#* }"; ref="${ref%% *}"
    if [[ "$ref" == "pr-ceremony-friction-fixes" ]]; then entry="$_e"; n=$((n + 1)); fi
  done
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-3837: $n ledger entries have the ref field pr-ceremony-friction-fixes (want exactly 1)"
    return
  fi
  lead="${entry%% *}"
  if [[ "$growth" -le 0 || "$lead" != "$growth" ]]; then
    log_fail "TEST-3837: SKILL_PR + VALIDATION grew $growth B over $base_bytes but the entry credits '$lead' B"
    return
  fi
  log_pass "TEST-3837: SKILL_PR + VALIDATION growth $growth B credited 1:1 by one pr-ceremony-friction-fixes entry"
}

test_4134_onboarding_ledger_entry() {
  if ! declare -p JUSTIFIED_ADDITIONS >/dev/null 2>&1; then
    log_fail "TEST-4134 JUSTIFIED_ADDITIONS array does not exist"
    return
  fi
  # The prompt corpus at base commit 5f02b0e5 (stored, not read from git: shallow clones lack the commit).
  local base_bytes=376171 now growth _e entry='' n=0 ref lead before_failed later=0
  now=$(cat "$PROJECT_ROOT"/.aai/*.prompt.md | wc -c | tr -d ' ')
  growth=$(( now - base_bytes ))
  for _e in "${JUSTIFIED_ADDITIONS[@]}"; do
    ref="${_e#* }"; ref="${ref%% *}"
    if [[ "$ref" == "onboarding-tech-contract-and-lint-gaps" ]]; then entry="$_e"; n=$((n + 1)); later=0; continue; fi
    # Entries appended after this one credit later rides' growth (the TEST-2824 pattern).
    if [[ "$n" -ge 1 ]]; then later=$(( later + ${_e%% *} )); fi
  done
  growth=$(( growth - later + 1568 ))  # this ride credits ROLE_COMMON outside the prompt glob
  growth=$(( growth + 1826 ))  # csv-intake-decision credits INTAKE_COMMON outside the prompt glob
  growth=$(( growth + 106 ))  # form-resubmission-intake credits shared intake prose outside this glob
  growth=$(( growth + 1575 )) # intake-project-rules credits shared intake prose outside this glob
  growth=$(( growth + 40 ))   # intake-documentation-pr credits INTAKE_COMMON outside this glob
  growth=$(( growth + 81 ))   # nested-ride-stalls-on-background-child credits ROLE_COMMON outside this glob
  growth=$(( growth + 5 ))    # intake-lands-on-main credits INTAKE_COMMON outside this glob
  growth=$(( growth + 1561 )) # intake-confirmed-scope credits INTAKE_COMMON +953 and ROLE_COMMON +608 outside this glob
  growth=$(( growth + 489 ))  # product-doc-on-every-path credits INTAKE_COMMON +489 outside this glob
  growth=$(( growth + 141 ))  # worktree-decision-bound-to-ride credits ROLE_COMMON +107 and STATE_FALLBACK +34 outside this glob
  growth=$(( growth + 152 ))  # question-is-a-menu-guard credits ROLE_COMMON +152 outside this glob
  growth=$(( growth + 72 ))   # typed-scope-and-waiver-writes credits STATE_FALLBACK +72 outside this glob
  growth=$(( growth + 89 ))   # state-commands-silent-harm credits STATE_FALLBACK +89 outside this glob
  if [[ "$n" -ne 1 ]]; then
    log_fail "TEST-4134: $n ledger entries have the ref field onboarding-tech-contract-and-lint-gaps (want exactly 1)"
    return
  fi
  lead="${entry%% *}"
  if [[ ! "$lead" =~ ^[1-9][0-9]*$ || "$lead" != "$growth" ]]; then
    log_fail "TEST-4134: the corpus grew $growth B over $base_bytes but the entry credits '$lead' B"
    return
  fi
  # TEST-010 and TEST-012 of this suite hold on the same tree (their failures are folded into this verdict).
  before_failed="$FAILED"
  FAILED=0
  test_010_audit_and_reduction
  test_012_growth_sum_matches_ledger
  if [[ "$FAILED" -ne 0 ]]; then
    FAILED=1
    log_fail "TEST-4134: TEST-010 or TEST-012 failed on this tree"
    return
  fi
  FAILED="$before_failed"
  log_pass "TEST-4134: corpus growth $growth B credited 1:1 by one onboarding-tech-contract-and-lint-gaps entry; TEST-010 and TEST-012 pass"
}

main() {
  echo "Testing: $TEST_NAME"
  echo "===================="

  check_deps

  if [[ $# -gt 0 ]]; then
    declare -F "$1" >/dev/null || { echo "Unknown test: $1" >&2; exit 2; }
    "$1"
    echo ""
    if [[ $FAILED -eq 0 ]]; then
      echo "All tests passed!"
      exit 0
    fi
    echo "Some tests FAILED." >&2
    exit 1
  fi

  test_001_include_reference
  test_002_common_blocks
  test_003_intake_line_budget
  test_004_intake_dry_run
  test_005_profile_defictioned
  test_006_fallback_single_source
  test_007_pointer_form
  test_008_loop_caching_and_payload
  test_009_digest_contract
  test_010_audit_and_reduction
  test_011_tick_wrappers
  test_012_growth_sum_matches_ledger
  test_013_ledger_entry_shape
  test_014_breach_suggestion_deficit
  test_015_headroom_cap_still_bites
  test_016_skill_loop_prompt_hash_pointer
  test_017_dashboard_test_skills_pins
  test_018_journal_report_contract_pins
  test_019_core_prompt_diet_dedup
  test_020_g4_disk_artifact_poll_contract
  test_021_ledger_has_no_unescaped_backtick
  test_022_ac_flip_guard_canon_wiring
  test_023_ac_flip_growth_credited
  test_429_select_suites_named_in_both_prompts
  test_622_diet_true_up
  test_697_corpus_growth_ledgered
  test_746_roadmap_takes_direction_growth_ledgered
  test_1215_downstream_rides_growth_ledgered
  test_1336_roadmap_growth_ledgered
  test_766_diet_credit_verdict_floor
  test_767_diet_credit_verdict_arithmetic
  test_769_agents_md_ceiling
  test_770_corpus_scan_no_equality_pins
  test_771_diet_credit_verdict_pr388_states
  test_028_windows_prompt_credit
  test_1372_amendment_class_partition_credited
  test_1531_merge_policy_lanes_growth_ledgered
  test_1641_roadmap_advisory_growth_ledgered
  test_1734_local_evidence_growth_ledgered
  test_2722_diet_entry_for_slice
  test_2824_diet_entry_for_binding
  test_2936_skill_pr_3b_growth_ledgered
  test_3837_pr_ceremony_friction_growth_ledgered
  test_4135_dry_run_never_writes_project_root
  test_4134_onboarding_ledger_entry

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

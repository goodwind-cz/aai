#!/usr/bin/env bash
#
# Test: RFC-0012 Phase 2c / Slice C — review-mode GitHub upsert (approval-gated)
# (.aai/scripts/aai-feedback-upsert.mjs), TEST-001..035 (ids 003 and 009 fold
# into 002 and the profiles case respectively; there is no TEST-003 function).
#
# `gh` is MOCKED via a stub on AAI_GH_BIN that RECORDS every invocation AND
# PINS THE EXACT ARGV — the suite makes no real network call. Two invariants are
# under test: a plain run performs NO mutating GitHub call and a write happens
# ONLY under --publish --confirm; and the engine emits only the four `gh` call
# SKELETONS pinned in the stub. Stated precisely, because a looser wording is
# what four review rounds kept escaping: the stub pins the exact FLAG SKELETON
# — which flags, in which order, how many tokens — and SHAPE-CHECKS the variable
# values (`--repo` must be owner/name, the marker must start `aai-friction:v1:`,
# `--title`/`--body` must be non-empty). It does NOT pin those values, and it is
# not a gh emulator. The values that matter on the mutating path — the actual
# destination, the templated title, the marker in the filed body, and the absence
# of an un-redacted summary — are pinned by TEST-032 instead.

set -u
TEST_NAME="test-aai-feedback-upsert"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# Companion suites are declared in suite-map.yaml, not run nested
# (nested-suite-reruns-duplicate-sweep-time).
# shellcheck source=lib/companion-assert.sh
. "$SCRIPT_DIR/lib/companion-assert.sh"
# shellcheck source=lib/nested-suite-fail.sh
. "$SCRIPT_DIR/lib/nested-suite-fail.sh"
cd "$PROJECT_ROOT"
SCRIPT="$PROJECT_ROOT/.aai/scripts/aai-feedback-upsert.mjs"
FRICTION_SCRIPT="$PROJECT_ROOT/.aai/scripts/aai-friction.mjs"

cleanup() { [ -n "${TEST_DIR:-}" ] && [ -z "${KEEP_TEST_DIR:-}" ] && rm -rf "$TEST_DIR"; }
trap cleanup EXIT
log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_info() { echo "INFO: $*"; }
log_skip() { echo "SKIP: $*"; exit 42; }

command -v node >/dev/null 2>&1 || log_skip "node not found"

# Mock gh: $1 records calls; SEARCH_RESULT controls the search response.
setup() {
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-upsert-test.XXXXXX")"
  GH_CALLS="$TEST_DIR/gh_calls"; : > "$GH_CALLS"
  mkdir -p "$TEST_DIR/bin" "$TEST_DIR/friction"
  cat > "$TEST_DIR/bin/gh" <<'SH'
#!/usr/bin/env bash
# ONE LINE PER INVOCATION. `echo "$@"` used to spill an issue body's newlines into
# $GH_CALLS, so the recording could not be read back as a list of calls and no
# test could assert "every call matches a pinned shape".
{ printf '%s' "$*" | tr '\n' ' '; printf '\n'; } >> "$GH_CALLS"
# CONTRACT-FAITHFUL STUB. The previous stub exit-0'd for EVERY argv, so it could
# only ever attest "gh was called" — never "the call is one gh would accept".
# That permissiveness is what let `--state all` (a value real `gh search issues`
# rejects) ship green while the channel was dead. Every branch below mirrors a
# refusal the real CLI makes and this engine depends on.
# ARGV CONTRACT — EXACT MATCH, DENY BY DEFAULT.
#
# Four consecutive review rounds broke the previous shape of this gate, each in a
# new place: prefix-only matching, then unknown-flag-only checking, then a
# `--[a-z]*` detector blind to `--Force` and `-Z`, then unvalidated `--match`,
# `--sort`, `--order` values and stray positionals. Every fix added another
# entry to another table, and every round found the entry that was missing.
# An enumerated allowlist's forgotten member IS the hole.
#
# So this stub no longer enumerates what is FORBIDDEN or even what is ALLOWED.
# It pins the EXACT argv this engine is permitted to emit, positionally, and
# refuses everything else. A renamed flag, a bad value, a stray positional, a
# reordering, a duplicate, an alias (`-R`), an `=`-form, an extra argument —
# all fail by construction, because none of them IS the pinned shape. Widening
# what the engine may call now requires editing this list, which is the point.
gh_reject() { echo "gh(stub) rejects: $*" >&2; exit 2; }
is_repo()   { case "$1" in ?*/?*) return 0 ;; *) return 1 ;; esac; }

case "$1 $2" in
  "auth status")
    [ "$#" -eq 2 ] || gh_reject "auth status takes no arguments, got: $*"
    exit 0 ;;

  "search issues")
    # search issues --repo <o/r> --match body aai-friction:<fp> --json number --limit 1
    [ "$#" -eq 11 ] || gh_reject "search argv must be exactly 11 tokens, got $#: $*"
    [ "$3" = "--repo" ] && is_repo "$4" || gh_reject "expected --repo <owner/name>, got: $3 $4"
    [ "$5" = "--match" ] && [ "$6" = "body" ] || gh_reject "expected --match body, got: $5 $6"
    case "$7" in aai-friction:v1:*) ;; *) gh_reject "expected the aai-friction:<fp> marker, got: $7" ;; esac
    [ "$8" = "--json" ] && [ "$9" = "number" ] || gh_reject "expected --json number, got: $8 $9"
    [ "${10}" = "--limit" ] && [ "${11}" = "1" ] || gh_reject "expected --limit 1, got: ${10} ${11}"
    if [ "${SEARCH_FAIL:-0}" = "1" ]; then
      # SEARCH_STDERR_EMPTY forces a GENUINELY empty stderr: `${SEARCH_STDERR:-search failed}`
      # cannot express that on its own (unset AND empty both fall to the default), so
      # the spec's own edge case -- "stderr empty on a non-zero exit prints the exit
      # status alone" -- had no reachable fixture (remediation F2 / mutation U-08).
      # SEARCH_STDERR_FILE (Amendment 6 / TEST-063) sources stderr from a FILE
      # instead of the SEARCH_STDERR env var: a multi-megabyte payload cannot
      # travel through `export` + exec without risking "Argument list too
      # long" (ARG_MAX), which the stub's own reachability, not the engine
      # under test, would then fail on.
      if [ "${SEARCH_STDERR_EMPTY:-0}" != "1" ]; then
        if [ -n "${SEARCH_STDERR_FILE:-}" ]; then cat "$SEARCH_STDERR_FILE" >&2
        else printf '%s\n' "${SEARCH_STDERR:-search failed}" >&2; fi
      fi
      exit "${SEARCH_FAIL_CODE:-1}"
    fi
    cat "${SEARCH_RESULT:-/dev/null}" 2>/dev/null || echo "[]"
    exit 0 ;;

  "label list")
    # label list --repo <o/r> --json name --limit 500
    [ "$#" -eq 8 ] || gh_reject "label list argv must be exactly 8 tokens, got $#: $*"
    [ "$3" = "--repo" ] && is_repo "$4" || gh_reject "expected --repo <owner/name>, got: $3 $4"
    [ "$5" = "--json" ] && [ "$6" = "name" ] || gh_reject "expected --json name, got: $5 $6"
    [ "$7" = "--limit" ] && [ "$8" = "500" ] || gh_reject "expected --limit 500, got: $7 $8"
    if [ "${LABEL_LIST_FAIL:-0}" = "1" ]; then
      printf '%s\n' "${LABEL_LIST_STDERR:-could not list labels}" >&2
      exit "${LABEL_LIST_FAIL_CODE:-1}"
    fi
    cat "${LABEL_RESULT:-/dev/null}" 2>/dev/null || echo "[]"
    exit 0 ;;

  "issue create")
    # issue create --repo <o/r> --title <t> --body <b> [--label <l>]...
    [ "$#" -ge 8 ] || gh_reject "issue create argv too short ($#): $*"
    [ "$3" = "--repo" ] && is_repo "$4" || gh_reject "expected --repo <owner/name>, got: $3 $4"
    [ "$5" = "--title" ] && [ -n "$6" ] || gh_reject "expected --title <non-empty>, got: $5"
    [ "$7" = "--body" ] && [ -n "$8" ] || gh_reject "expected --body <non-empty>, got: $7"
    create_dest="$4"
    if [ "${CREATE_FAIL:-0}" = "1" ]; then
      if [ "${CREATE_STDERR_EMPTY:-0}" != "1" ]; then printf '%s\n' "${CREATE_STDERR:-create failed}" >&2; fi
      exit "${CREATE_FAIL_CODE:-1}"
    fi
    shift 8
    while [ "$#" -gt 0 ]; do
      [ "$1" = "--label" ] || gh_reject "only --label may follow --body, got: $1"
      [ "$#" -ge 2 ] || gh_reject "--label needs an argument"
      lc="$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')"
      lc_labels="$(tr '[:upper:]' '[:lower:]' < "${LABEL_RESULT:-/dev/null}" 2>/dev/null)"
      grep -qF "\"$lc\"" <<<"$lc_labels" \
        || { echo "could not add label: '$2' not found" >&2; exit 1; }
      shift 2
    done
    # A non-1 issue number (Spec-AC-01, spec-friction-publish-hides-required-followup):
    # a hardcoded constant issue number must not be able to satisfy the printed
    # gh issue comment command, so the stub's number is deliberately non-trivial.
    # A genuinely EMPTY stdout (some gh configurations print nothing on
    # success) has to be its own knob, not the absence of an override: an
    # empty CREATE_STDOUT_OVERRIDE is indistinguishable from "unset" under
    # `[ -n ]`, so it always fell through to the default URL below and the
    # post-loop `unparseable` return in parseIssueUrl() could never be
    # reached by any fixture (remediation of NB-1, mirrors CREATE_STDERR_EMPTY).
    if [ "${CREATE_STDOUT_EMPTY:-0}" = "1" ]; then exit 0; fi
    if [ -n "${CREATE_STDOUT_OVERRIDE:-}" ]; then printf '%s\n' "$CREATE_STDOUT_OVERRIDE"; exit 0; fi
    # The default (non-override) response echoes back the REAL --repo the
    # engine passed, the way real `gh issue create` does -- a stub URL that
    # names an unrelated repo (the previous literal x/y) cannot exercise URL
    # certification (remediation F6/F7): every "happy path" case would then
    # look identical to a foreign-host mismatch.
    echo "https://github.com/${create_dest}/issues/4271"
    exit 0 ;;

  "issue comment")
    # issue comment <n> --repo <o/r> --body <text> -- Spec-AC-06's second
    # mutating call. A distinct skeleton from "issue create", so a call site
    # that tried to hide inside the create shape (or vice versa) is refused.
    [ "$#" -eq 7 ] || gh_reject "issue comment argv must be exactly 7 tokens, got $#: $*"
    case "$3" in ''|*[!0-9]*) gh_reject "expected a numeric issue number, got: $3" ;; esac
    [ "$4" = "--repo" ] && is_repo "$5" || gh_reject "expected --repo <owner/name>, got: $4 $5"
    [ "$6" = "--body" ] && [ -n "$7" ] || gh_reject "expected --body <non-empty>, got: $6"
    if [ "${COMMENT_FAIL:-0}" = "1" ]; then
      printf '%s\n' "${COMMENT_STDERR:-comment failed}" >&2
      exit "${COMMENT_FAIL_CODE:-1}"
    fi
    exit 0 ;;
esac
gh_reject "unpinned command: $*"
SH
  chmod +x "$TEST_DIR/bin/gh"
  export GH_CALLS
  printf '[]' > "$TEST_DIR/empty.json"; SEARCH_RESULT="$TEST_DIR/empty.json"; export SEARCH_RESULT
  # destination label set the stub answers `gh label list` from; default: the
  # configured label EXISTS, so pre-existing cases keep their original meaning.
  printf '[{"name":"aai-friction"}]' > "$TEST_DIR/labels.json"; LABEL_RESULT="$TEST_DIR/labels.json"; export LABEL_RESULT
  printf '[]' > "$TEST_DIR/nolabels.json"
  LABEL_LIST_FAIL=0; export LABEL_LIST_FAIL
  LABEL_LIST_FAIL_CODE=1; export LABEL_LIST_FAIL_CODE
  LABEL_LIST_STDERR=""; export LABEL_LIST_STDERR
  COMMENT_FAIL=0; export COMMENT_FAIL
  COMMENT_FAIL_CODE=1; export COMMENT_FAIL_CODE
  COMMENT_STDERR=""; export COMMENT_STDERR
  SEARCH_FAIL=0; export SEARCH_FAIL
  SEARCH_FAIL_CODE=1; export SEARCH_FAIL_CODE
  SEARCH_STDERR=""; export SEARCH_STDERR
  SEARCH_STDERR_EMPTY=0; export SEARCH_STDERR_EMPTY
  SEARCH_STDERR_FILE=""; export SEARCH_STDERR_FILE
  CREATE_FAIL=0; export CREATE_FAIL
  CREATE_STDERR=""; export CREATE_STDERR
  CREATE_STDERR_EMPTY=0; export CREATE_STDERR_EMPTY
  CREATE_STDOUT_OVERRIDE=""; export CREATE_STDOUT_OVERRIDE
  CREATE_STDOUT_EMPTY=0; export CREATE_STDOUT_EMPTY
  # a review-mode config WITH a labels list, created here rather than inside one
  # test: cases 016..020 each need it, and building it in 016 made every later
  # case silently depend on 016 having run. In selected-case mode that dependency
  # turned real REDs into "mode=local (no destination)" — a pass/fail for the
  # wrong reason, which is worthless as TDD evidence.
  printf 'triage:\n  mode: review\nupsert:\n  destination: goodwind-cz/aai   # pin\n  labels:\n    - aai-friction\n' > "$TEST_DIR/fblab.yaml"
  # a review-mode config
  printf 'triage:\n  mode: review\nupsert:\n  destination: goodwind-cz/aai   # pinned (RFC-0012 D1)\n  budget:\n    max_new_issues_per_7d: 3\n' > "$TEST_DIR/fb.yaml"
  # a spool + report with one review_candidate. The record carries a certified
  # summary (spec-friction-issues-arrive-without-a-description R6): a record
  # with no certified description is no longer filed, so every create-asserting
  # case keeps its meaning only if the shared fixture carries one. The
  # description-less shape is seed_prose_free_candidate() below.
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","confidence":"high","reproducible":true,"summary":"the transition script exited four on a clean tree"}
JSONL
  cat > "$TEST_DIR/friction/triage-report.json" <<'JSON'
{"schema":"aai-triage/v1","clusters":[{"fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","failure_class":"contract_violation","recurrence":2,"score":9,"decision":"review_candidate","auto_publishable":false}]}
JSON
}

# run the engine with the mock gh + isolated friction dir
RUN() {
  AAI_GH_BIN="$TEST_DIR/bin/gh" AAI_FRICTION_DIR="$TEST_DIR/friction" AAI_NOW_MS=1000000000000 \
    node "$SCRIPT" --report "$TEST_DIR/friction/triage-report.json" \
      --spool "$TEST_DIR/friction/observations.jsonl" --config "${1:-$TEST_DIR/fb.yaml}" "${@:2}" \
      > "$TEST_DIR/out" 2> "$TEST_DIR/err"; echo $?
}
creates() { local n; n="$(grep -c "^issue create" "$GH_CALLS" 2>/dev/null)"; echo "${n:-0}"; }
comments() { local n; n="$(grep -c "^issue comment" "$GH_CALLS" 2>/dev/null)"; echo "${n:-0}"; }
# One valid review_candidate, spool + report, and a clean budget ledger. Every
# case that needs it calls this, so no case inherits another case's fixture.
# The record carries a certified summary (spec-friction-issues-arrive-without-
# a-description R6, see setup()); SEED_SUMMARY is its exact text so a case can
# assert on or against it.
SEED_SUMMARY="the transition script exited four on a clean tree"
seed_single_candidate() {
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"the transition script exited four on a clean tree"}
JSONL
  cat > "$TEST_DIR/friction/triage-report.json" <<'JSON'
{"clusters":[{"fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","failure_class":"contract_violation","recurrence":2,"score":9,"decision":"review_candidate","auto_publishable":false}]}
JSON
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"
  SEARCH_RESULT="$TEST_DIR/empty.json"
}
reset_calls() { : > "$GH_CALLS"; }

# --- TEST-001: plain run makes NO mutating gh call --------------------------
test_001_prepare_no_write() {
  log_info "Test: a plain review-mode run performs no mutating gh call (TEST-001)..."
  reset_calls
  local code; code="$(RUN)"
  [ "$code" = "0" ] || log_fail "TEST-001: plain run must exit 0 ($(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "0" ] || log_fail "TEST-001: plain run must make ZERO issue-create calls (made $(creates))"
  [ -f "$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md" ] || log_fail "TEST-001: a draft must be written"
  log_pass "plain run is prepare-only: no mutating gh call, draft written (TEST-001)"
}

# --- TEST-002/003: template + transmit redaction ----------------------------
test_002_template_and_redaction() {
  log_info "Test: title/body templated; poisoned summary dropped by transmit redaction (TEST-002/003)..."
  # add a poisoned summary to the observation
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"failed at /Users/ales/.ssh/id_rsa"}
JSONL
  reset_calls; RUN >/dev/null
  local draft="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"
  grep -qF "[contract_violation] SKILL_TDD/impl (high impact)" "$draft" || log_fail "TEST-002: title must be templated from structured fields"
  grep -qF "aai-friction:v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" "$draft" || log_fail "TEST-002: body must carry the dedup marker"
  grep -qF "id_rsa" "$draft" && log_fail "TEST-003: a poisoned summary must be DROPPED (transmit redaction), never in the draft"
  grep -qF "transmit_dropped" "$draft" || log_fail "TEST-003: redaction_status must record the drop"
  log_pass "title/body templated; poisoned summary dropped by transmit redaction (TEST-002/003)"
}

# --- TEST-004: dedup ---------------------------------------------------------
test_004_dedup() {
  log_info "Test: an existing marker -> no duplicate NEW issue (TEST-004)..."
  # re-pinned by spec-friction-issues-arrive-without-a-description: own fixture
  # (TEST-002 leaves a poisoned-summary spool behind, which the description
  # gate now refuses before dedup -- creates=0 for the wrong reason)
  seed_single_candidate
  printf '[{"number":42}]' > "$TEST_DIR/existing.json"; SEARCH_RESULT="$TEST_DIR/existing.json"
  reset_calls; RUN >/dev/null
  local draft="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"
  grep -qF "status: update_existing" "$draft" || log_fail "TEST-004: existing marker -> draft marked update_existing"
  # confirmed publish must NOT create when one already exists
  reset_calls; RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "0" ] || log_fail "TEST-004: must not create a duplicate when an issue already carries the marker"
  SEARCH_RESULT="$TEST_DIR/empty.json"
  log_pass "existing marker deduped: draft=update_existing, no duplicate create (TEST-004)"
}

# --- TEST-005: budget --------------------------------------------------------
test_005_budget() {
  log_info "Test: budget met -> prepared-deferred, not filed (TEST-005)..."
  # re-pinned by spec-friction-issues-arrive-without-a-description: own
  # (summary-carrying) fixture, so the budget gate -- not the description
  # gate -- is what refuses here
  seed_single_candidate
  # seed the ledger with max_new_issues_per_7d recent creates
  local led="$TEST_DIR/friction/upsert-ledger.jsonl"
  for i in 1 2 3; do echo "{\"event\":\"issue_created\",\"fingerprint\":\"v1:old$i\",\"ts_ms\":999999999999}" >> "$led"; done
  reset_calls; local out; RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null; out="$(cat "$TEST_DIR/out")"
  [ "$(creates)" = "0" ] || log_fail "TEST-005: over-budget publish must NOT create an issue"
  assert_payload_contains_i "$out" "budget" "TEST-005: must report the budget deferral"
  log_pass "budget met -> deferred, no create (TEST-005)"
}

# --- TEST-006: config pin / auto refused / degrade --------------------------
test_006_config() {
  log_info "Test: destination pin; auto refused; local/missing-dest -> prepare-none (TEST-006)..."
  # auto refused
  printf 'triage:\n  mode: auto\nupsert:\n  destination: goodwind-cz/aai   # pinned (RFC-0012 D1)\n' > "$TEST_DIR/fbauto.yaml"
  RUN "$TEST_DIR/fbauto.yaml" >/dev/null; local code=$?
  grep -qi "auto is refused\|mode=auto" "$TEST_DIR/err" || log_fail "TEST-006: auto mode must be refused"
  # local mode -> prepare nothing
  printf 'triage:\n  mode: local\nupsert:\n  destination: goodwind-cz/aai   # pinned (RFC-0012 D1)\n' > "$TEST_DIR/fblocal.yaml"
  reset_calls; RUN "$TEST_DIR/fblocal.yaml" >/dev/null
  [ "$(creates)" = "0" ] || log_fail "TEST-006: local mode must make no gh call"
  grep -qi "prepare-none\|nothing prepared" "$TEST_DIR/out" || log_fail "TEST-006: local mode must prepare nothing"
  log_pass "destination pin; auto refused; local -> prepare-none (TEST-006)"
}

# --- TEST-007: confirmed publish is the only write + ledger append ----------
test_007_confirm_only_write() {
  log_info "Test: --publish needs --confirm; confirmed -> one create + ledger append (TEST-007)..."
  # re-pinned by spec-friction-issues-arrive-without-a-description R6: the fixture carries a certified summary
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"the transition script exited four on a clean tree"}
JSONL
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"
  # without --confirm: no write
  reset_calls; RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa >/dev/null
  [ "$(creates)" = "0" ] || log_fail "TEST-007: --publish without --confirm must NOT write"
  grep -qi "without --confirm" "$TEST_DIR/out" || log_fail "TEST-007: must state it refuses without --confirm"
  # with --confirm: exactly one create + ledger append
  reset_calls; RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "1" ] || log_fail "TEST-007: confirmed publish must make exactly one create (made $(creates))"
  grep -qF "issue_created" "$TEST_DIR/friction/upsert-ledger.jsonl" || log_fail "TEST-007: confirmed publish must append to the ledger"
  log_pass "confirmed publish is the only write; ledger appended (TEST-007)"
}

# --- TEST-008: static — mutating gh only in the confirmed path --------------
test_008_static_write_gate() {
  log_info "Test: static — 'issue create' appears only guarded by --confirm (TEST-008)..."
  [ -f "$SCRIPT" ] || log_fail "TEST-008: engine missing"
  # exactly one 'issue', 'create' mutating invocation in the source, inside the publish/confirm branch
  local n; n="$(grep -c "'issue', 'create'" "$SCRIPT")"
  [ "$n" = "1" ] || log_fail "TEST-008: expected exactly one issue-create call site (got $n)"
  # the create call site must be preceded by an args.confirm gate in the file
  grep -q "args.confirm" "$SCRIPT" || log_fail "TEST-008: the write path must be gated by args.confirm"
  log_pass "single issue-create call site, gated by --confirm (TEST-008)"
}

# --- TEST-010 (Spec-AC-03): EVERY interpolated field is transmit-sanitized -----
# Regression: only `summary` was redacted; hostile skill_id/skill_phase/impact/
# evidence_ref reached the gh argv verbatim. Now every field is re-validated.
test_010_field_sanitization() {
  log_info "Test: hostile non-summary fields never reach a gh argument (TEST-010)..."
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"  # the local-ledger gate refuses a fingerprint already filed in this run
  # Hostile content with DISALLOWED chars (paths/spaces/@/invalid-enum) — caught by
  # the charset/enum gate. (Token-shaped fixtures below are assembled from fragments
  # so no scannable provider-secret literal is committed to this file.)
  # re-pinned by spec-friction-issues-arrive-without-a-description R6: both arms carry a certified summary so they still FILE
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos-attacker@evil.com","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD_/Users/ales/.ssh/id_rsa","skill_phase":"impl with spaces","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high) not-an-enum (","evidence_ref":"/Users/ales/.ssh/id_rsa","summary":"the hostile field arm carries a certified description"}
JSONL
  reset_calls; RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "1" ] || log_fail "TEST-010: the hostile-field arm must actually FILE, or it proves nothing (creates=$(creates))"
  local leak; leak="$( { cat "$GH_CALLS"; cat "$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md" 2>/dev/null; } | grep -oE 'id_rsa|/Users/|@evil|not-an-enum' || true)"
  [ -z "$leak" ] || log_fail "TEST-010: a hostile field leaked into the gh argv or draft: $leak"
  grep -qF "<redacted>" "$GH_CALLS" || log_fail "TEST-010: hostile identifier fields must be redacted in the payload"
  # CLEAN-TOKEN case (regression): a secret that is itself identifier-shaped
  # (gh PAT / Stripe / AWS prefixes, no disallowed char) must ALSO be caught by the
  # deny-list, not sail through the charset gate — the blind spot re-validation found.
  # Prefixes are fragment-assembled so no contiguous provider-secret literal is
  # committed (GitHub push-protection); the runtime string still trips the detector.
  # The local-ledger gate this scope added made this arm VACUOUS: the first half
  # above already published this fingerprint, so the publish below short-circuited
  # and `tleak` grepped an empty recording. A redaction bypass shipped green.
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"
  local GHP="gh""p_" SKL="sk""_live_" AKIA="AKI""A"
  printf '{"schema_version":2,"os_family":"macos","aai_pin":"%sABCDEFGHIJKLMNOP","node_major":22,"skill_id":"%s1234567890abcdefghijklmnopqrstuvwxyzAB","skill_phase":"%s51ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"the token arm carries a certified description"}\n' \
    "$AKIA" "$GHP" "$SKL" > "$TEST_DIR/friction/observations.jsonl"
  reset_calls; RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "1" ] || log_fail "TEST-010: the secret-token arm must actually FILE, or it proves nothing about redaction (creates=$(creates))"
  local tleak; tleak="$(grep -oE "${GHP}[A-Za-z0-9]+|${SKL}[A-Za-z0-9]+|${AKIA}[A-Z0-9]{16}" "$GH_CALLS" || true)"
  [ -z "$tleak" ] || log_fail "TEST-010: a charset-clean secret token leaked into the gh argv: $tleak"
  log_pass "every non-summary field re-sanitized incl. charset-clean secret tokens (TEST-010)"
}

# --- TEST-011 (Spec-AC-04): dedup fail-CLOSED on an unverifiable search ---------
test_011_dedup_failclosed() {
  log_info "Test: confirm-publish refuses to create when dedup search is unverifiable (TEST-011)..."
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"  # exercise the fail-closed, not the local-ledger short-circuit that precedes it
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high"}
JSONL
  # mock gh returns malformed (unparseable) search output
  printf 'not json {[' > "$TEST_DIR/garbage.json"; SEARCH_RESULT="$TEST_DIR/garbage.json"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$(creates)" = "0" ] || log_fail "TEST-011: must NOT create when dedup cannot be verified"
  [ "$code" != "0" ] || log_fail "TEST-011: an unverifiable dedup must fail (non-zero), not silently create"
  SEARCH_RESULT="$TEST_DIR/empty.json"
  log_pass "dedup fail-closed: unverifiable search refuses the create (TEST-011)"
}

# --- TEST-012 (PR review): fingerprint validation + labels applied ------------
test_012_fingerprint_and_labels() {
  log_info "Test: off-shape fingerprint skipped; configured labels applied on create (TEST-012)..."
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"  # the local-ledger gate refuses a fingerprint already filed in this run
  # a report with a POISONED (off-shape) fingerprint alongside a valid one
  # (re-pinned by spec-friction-issues-arrive-without-a-description R6: the valid record carries a certified summary)
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"the transition script exited four on a clean tree"}
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"X","skill_phase":"y","failure_class":"contract_violation","fingerprint":"v1:POISON_/Users/x/.ssh","impact":"high"}
JSONL
  cat > "$TEST_DIR/friction/triage-report.json" <<'JSON'
{"clusters":[{"fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","failure_class":"contract_violation","recurrence":2,"score":9,"decision":"review_candidate","auto_publishable":false},{"fingerprint":"v1:POISON_/Users/x/.ssh","failure_class":"contract_violation","recurrence":2,"score":9,"decision":"review_candidate","auto_publishable":false}]}
JSON
  # config WITH a labels list
  printf 'triage:\n  mode: review\nupsert:\n  destination: goodwind-cz/aai   # pin\n  labels:\n    - aai-friction\n' > "$TEST_DIR/fblab.yaml"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  # only the valid fingerprint gets a draft; the poisoned one is skipped (never a file / never a gh call carrying it)
  [ -f "$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md" ] || log_fail "TEST-012: valid fingerprint must be prepared"
  ls "$TEST_DIR/friction/pending-issues/" | qgrep -qi "POISON\|ssh\|Users" && log_fail "TEST-012: an off-shape fingerprint must be skipped (no draft)"
  grep -qi "POISON\|/Users/\|\.ssh" "$GH_CALLS" && log_fail "TEST-012: an off-shape fingerprint must never reach a gh call" || true
  # poisoned fingerprint publish is rejected (RUN echoes the node exit code)
  local pc; pc="$(RUN "$TEST_DIR/fblab.yaml" --publish "v1:POISON_/Users/x/.ssh" --confirm)"
  [ "$pc" != "0" ] || log_fail "TEST-012: publishing an off-shape fingerprint must be rejected"
  # labels applied on a valid confirmed create (clear the shared ledger so an
  # earlier test's budget does not defer this create)
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  grep -qF "label aai-friction" "$GH_CALLS" || log_fail "TEST-012: configured labels must be applied on create ($(cat "$TEST_DIR/out"))"
  log_pass "off-shape fingerprint skipped/rejected; configured labels applied (TEST-012)"
}

# --- TEST-013 (Spec-AC-01): the dedup search argv is one real gh accepts -------
# Asserted on the RECORDED ARGV, not on an exit code: the whole defect was that
# an exit code from a permissive stub said "fine" about a call the CLI rejects.
test_013_search_argv() {
  log_info "Test: dedup search argv carries no --state and matches the gh contract (TEST-013)..."
  reset_calls; RUN >/dev/null
  local line; line="$(grep '^search issues' "$GH_CALLS" | qhead -1)"
  [ -n "$line" ] || log_fail "TEST-013: no 'search issues' call was recorded"
  case "$line" in *--state*) log_fail "TEST-013: argv must NOT carry --state (gh accepts only open|closed): $line";; esac
  case "$line" in *"--repo goodwind-cz/aai"*) ;; *) log_fail "TEST-013: argv must pin --repo: $line";; esac
  case "$line" in *"--match body"*) ;; *) log_fail "TEST-013: argv must restrict the match to the body: $line";; esac
  case "$line" in *"aai-friction:v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"*) ;; *) log_fail "TEST-013: argv must carry the fingerprint marker: $line";; esac
  case "$line" in *"--json number"*) ;; *) log_fail "TEST-013: argv must request --json number: $line";; esac
  case "$line" in *"--limit 1"*) ;; *) log_fail "TEST-013: argv must cap --limit 1: $line";; esac
  log_pass "dedup search argv is contract-shaped and free of --state (TEST-013)"
}

# --- TEST-014 (Spec-AC-03): the stub can FAIL, so its green means something ----
# Under the exact-argv model the question is no longer "is this flag allowed"
# but "is this THE pinned call". Both arms are asserted: the exact shape passes,
# and the shape that shipped the original defect does not.
test_014_stub_pins_the_exact_search_argv() {
  log_info "Test: the gh stub accepts only the exact pinned search argv (TEST-014)..."
  local c
  "$TEST_DIR/bin/gh" search issues --repo o/r --match body aai-friction:v1:x --json number --limit 1 >/dev/null 2>&1; c=$?
  [ "$c" = "0" ] || log_fail "TEST-014: the stub must ACCEPT the exact pinned search argv"
  "$TEST_DIR/bin/gh" search issues --repo o/r --match body aai-friction:v1:x --state all --json number --limit 1 >/dev/null 2>&1; c=$?
  [ "$c" != "0" ] || log_fail "TEST-014: the stub must REJECT the --state-carrying shape that started this"
  reset_calls
  log_pass "the stub pins the exact search argv in both directions (TEST-014)"
}

# --- TEST-015 (Spec-AC-01): no QUOTED --state argv literal in the engine -------
# The static half of the RED. Scope, stated precisely because an overstated test
# name is the same defect this ride exists to fix: the predicate matches the
# single-quoted argv literal `'--state'` ONLY. The engine legitimately contains
# the characters `--state` in an explanatory comment, and a double-quoted variant
# would not be caught. This is a regression guard against the rejected CALL
# SHAPE, not a proof that the string is absent from the file.
test_015_no_quoted_state_argv_literal() {
  log_info "Test: the engine passes no quoted '--state' argv literal to gh search (TEST-015)..."
  grep -qF -- "'--state'" "$SCRIPT" && log_fail "TEST-015: the engine must not pass a quoted '--state' argv literal to gh search issues"
  log_pass "no quoted '--state' argv literal in the engine (TEST-015)"
}

# --- TEST-016 (Spec-AC-04): a missing label DEGRADES, it never fails the write --
test_016_label_degrade_missing() {
  log_info "Test: a label absent from the destination is dropped, the issue is still filed (TEST-016)..."
  seed_single_candidate
  LABEL_RESULT="$TEST_DIR/nolabels.json"
  local rc; reset_calls; rc="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$rc" = "0" ] || log_fail "test_016_label_degrade_missing: the engine must exit 0, not merely attempt a create (rc=$rc, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-016: a missing label must NOT block the write (creates=$(creates), err=$(cat "$TEST_DIR/err"))"
  grep -qF "label aai-friction" "$GH_CALLS" && log_fail "TEST-016: a label the destination lacks must not be passed to gh issue create"
  grep -qF 'label "aai-friction" does not exist' "$TEST_DIR/err" || log_fail "TEST-016: the dropped label must be NAMED on stderr, not silently swallowed"
  LABEL_RESULT="$TEST_DIR/labels.json"
  log_pass "missing label dropped and named; issue still filed (TEST-016)"
}

# --- TEST-017 (Spec-AC-04): the other arm — an existing label IS passed --------
test_017_label_kept_when_present() {
  log_info "Test: a label that exists in the destination is passed on create (TEST-017)..."
  seed_single_candidate
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"
  LABEL_RESULT="$TEST_DIR/labels.json"
  local rc; reset_calls; rc="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$rc" = "0" ] || log_fail "test_017_label_kept_when_present: the engine must exit 0, not merely attempt a create (rc=$rc, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-017: the create must happen (creates=$(creates))"
  grep -qF "label aai-friction" "$GH_CALLS" || log_fail "TEST-017: an existing label MUST be applied"
  log_pass "existing label applied (TEST-017)"
}

# --- TEST-018 (Spec-AC-05): an unreadable label set drops ALL labels and files --
# Deliberately the OPPOSITE degrade from the dedup's fail-closed: a duplicate
# issue is a real harm, an unlabelled issue is not.
test_018_label_read_failure_degrades_open() {
  log_info "Test: an unreadable label set drops all labels and still files (TEST-018)..."
  seed_single_candidate
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"
  LABEL_LIST_FAIL=1
  local rc; reset_calls; rc="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$rc" = "0" ] || log_fail "test_018_label_read_failure_degrades_open: the engine must exit 0, not merely attempt a create (rc=$rc, err=$(cat "$TEST_DIR/err"))"
  LABEL_LIST_FAIL=0
  [ "$(creates)" = "1" ] || log_fail "TEST-018: an unreadable label set must not block the write (creates=$(creates), err=$(cat "$TEST_DIR/err"))"
  grep -qF "label aai-friction" "$GH_CALLS" && log_fail "TEST-018: no label may be passed when the label set could not be read"
  grep -qF "could not read the label set" "$TEST_DIR/err" || log_fail "TEST-018: the degrade must be reported on stderr"
  log_pass "unreadable label set degrades open, and says so (TEST-018)"
}

# --- TEST-019 (Spec-AC-06): EVERY gh shape the engine emits is asserted --------
# Closes the class rather than the one instance: an unrecognised subcommand is a
# call nobody pinned, which is exactly how --state all survived.
test_019_argv_coverage() {
  log_info "Test: every recorded gh invocation matches a pinned shape (TEST-019)..."
  seed_single_candidate
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"
  reset_calls
  RUN "$TEST_DIR/fblab.yaml" >/dev/null
  RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  local unknown=""
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    case "$l" in
      "auth status"*) ;;
      "search issues "*) ;;
      "label list "*) ;;
      "issue create "*) ;;
      # re-pinned by spec-friction-issues-arrive-without-a-description R6: the
      # shared fixture now carries a certified summary, so the SPEC-0176
      # Spec-AC-06 comment call (its own pinned skeleton below) fires here too.
      "issue comment "*) ;;
      *) unknown="$unknown
$l" ;;
    esac
  done < "$GH_CALLS"
  [ -z "$unknown" ] || log_fail "TEST-019: unpinned gh invocation(s):$unknown"
  # DENY-BY-DEFAULT CONTROLS. Four review rounds each escaped an enumerated
  # allowlist through a door it did not list. These assert the property that
  # replaced it: anything that is not THE pinned argv is refused, whatever the
  # reason. Each line below shipped a fully green suite under some earlier
  # version of this gate.
  local c
  probe_rejects() { # $1=description, rest=argv
    local d="$1"; shift
    "$TEST_DIR/bin/gh" "$@" >/dev/null 2>&1
    [ "$?" != "0" ] || log_fail "TEST-019: the stub must reject $d"
  }
  probe_rejects "a renamed --match value (--state all one flag over)" \
    search issues --repo o/r --match bodyy aai-friction:v1:x --json number --limit 1
  probe_rejects "a --sort flag on search (values differ per subcommand)" \
    search issues --repo o/r --match body aai-friction:v1:x --json number --limit 1 --sort comments
  probe_rejects "a --sort flag on label list" \
    label list --repo o/r --json name --limit 500 --sort comments
  probe_rejects "an --order flag nobody pinned" \
    search issues --repo o/r --match body aai-friction:v1:x --json number --limit 1 --order asc
  probe_rejects "an unknown --json field" label list --repo o/r --json bogus --limit 500
  probe_rejects "an UPPERCASE long flag" issue create --repo o/r --title t --body b --Force
  probe_rejects "a short flag" issue create --repo o/r --title t --body b -Z
  probe_rejects "the -R alias for --repo" issue create -R o/r --title t --body b
  probe_rejects "a stray positional on the MUTATING path" issue create --repo o/r --title t --body b STRAY
  probe_rejects "a duplicate --repo (gh is last-wins, so it retargets the write)" \
    issue create --repo o/r --repo attacker/evil --title t --body b
  probe_rejects "an empty --repo (gh falls back to the LOCAL repository)" \
    issue create --repo "" --title t --body b
  probe_rejects "the --flag=value form" issue create --repo o/r --title t --body=b
  probe_rejects "a reordered argv" issue create --title t --repo o/r --body b
  probe_rejects "a create without --body" issue create --repo o/r --title t
  probe_rejects "a --label with no argument" issue create --repo o/r --title t --body b --label
  probe_rejects "a flag left without its argument on the preflight" auth status --hostname
  probe_rejects "a subcommand nobody pinned" pr merge 1
  probe_rejects "--body-file instead of --body" issue create --repo o/r --title t --body-file f
  # and the exact shapes MUST still pass, or the gate is merely broken
  "$TEST_DIR/bin/gh" auth status >/dev/null 2>&1; c=$?
  [ "$c" = "0" ] || log_fail "TEST-019: the stub must ACCEPT the exact auth preflight"
  "$TEST_DIR/bin/gh" issue create --repo o/r --title t --body b >/dev/null 2>&1; c=$?
  [ "$c" = "0" ] || log_fail "TEST-019: the stub must ACCEPT the exact create shape"
  "$TEST_DIR/bin/gh" label list --repo o/r --json name --limit 500 >/dev/null 2>&1; c=$?
  [ "$c" = "0" ] || log_fail "TEST-019: the stub must ACCEPT the exact label-list shape"
  reset_calls
  log_pass "every gh invocation matches a pinned shape, and drift is refused (TEST-019)"
}

# --- TEST-020 (Spec-AC-07): prepare offers a command only when it will work ----
test_020_prepare_offers_only_runnable() {
  log_info "Test: a cleared cluster is offered a --publish command, a blocked one is not (TEST-020)..."
  # cleared
  seed_single_candidate
  SEARCH_RESULT="$TEST_DIR/empty.json"
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  grep -q -- "--publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm" "$TEST_DIR/out" \
    || log_fail "TEST-020: a cleared cluster must be offered a runnable publish command ($(cat "$TEST_DIR/out"))"
  # blocked: unparseable search output -> the create would refuse
  printf 'not json {[' > "$TEST_DIR/garbage.json"; SEARCH_RESULT="$TEST_DIR/garbage.json"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  grep -q -- "--publish" "$TEST_DIR/out" \
    && log_fail "TEST-020: a blocked cluster must NOT be offered a command the tool will refuse ($(cat "$TEST_DIR/out"))"
  grep -qF "not offered:" "$TEST_DIR/out" || log_fail "TEST-020: a blocked cluster must state why it is not offered"
  grep -qF "fail-closed" "$TEST_DIR/out" || log_fail "TEST-020: the blocking reason must name the fail-closed dedup"
  SEARCH_RESULT="$TEST_DIR/empty.json"
  log_pass "prepare offers a command only when it will actually run (TEST-020)"
}

# --- TEST-021 (Spec-AC-08): the SHIPPED config actually turns the channel on ---
# D5's own stated hazard: a mode left uncommitted silently reverts to `local` on
# the next checkout, and the channel is dead again with every suite still green.
test_021_shipped_config_is_review() {
  log_info "Test: the shipped .aai/feedback.yaml enables review mode (TEST-021)..."
  local cfg="$PROJECT_ROOT/.aai/feedback.yaml"
  [ -f "$cfg" ] || log_fail "TEST-021: shipped config missing: $cfg"
  grep -qE '^[[:space:]]+mode:[[:space:]]*review[[:space:]]*$' "$cfg" \
    || log_fail "TEST-021: the shipped config must set triage.mode: review (got: $(grep -E '^[[:space:]]+mode:' "$cfg" | qhead -1))"
  log_pass "shipped config enables review mode (TEST-021)"
}

# --- TEST-022: a repeat confirmed publish never files a second issue ----------
# Newly live because of this fix: before it, nothing could file at all. The
# remote search is authoritative but GitHub's index lags a fresh issue, so two
# confirmed publishes in a row can both see an empty search. The local ledger
# closes that window.
test_022_repeat_publish_is_not_a_duplicate() {
  log_info "Test: publishing the same fingerprint twice files exactly once (TEST-022)..."
  seed_single_candidate
  reset_calls
  RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "1" ] || log_fail "TEST-022: the first publish must file exactly once (got $(creates))"
  # the search index has not caught up yet: it still returns empty
  SEARCH_RESULT="$TEST_DIR/empty.json"
  reset_calls
  RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "0" ] || log_fail "TEST-022: a repeat publish must NOT file a second issue (made $(creates))"
  grep -qi "already filed" "$TEST_DIR/out" || log_fail "TEST-022: the skip must say the fingerprint was already filed"
  log_pass "repeat publish is refused by the local ledger (TEST-022)"
}

# --- TEST-023: label matching is case-insensitive, like GitHub ----------------
test_023_label_case_insensitive() {
  log_info "Test: a label differing only in case is treated as existing (TEST-023)..."
  seed_single_candidate
  printf '[{"name":"AAI-Friction"}]' > "$TEST_DIR/mixedlabels.json"
  LABEL_RESULT="$TEST_DIR/mixedlabels.json"
  reset_calls
  RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "1" ] || log_fail "TEST-023: the create must happen (got $(creates), err=$(cat "$TEST_DIR/err"))"
  grep -qF "label aai-friction" "$GH_CALLS" || log_fail "TEST-023: a case-differing label exists on GitHub and must be applied, not reported missing"
  grep -qi "does not exist" "$TEST_DIR/err" && log_fail "TEST-023: must not claim a label is missing when it exists in another case"
  LABEL_RESULT="$TEST_DIR/labels.json"
  log_pass "label matching is case-insensitive (TEST-023)"
}

# --- TEST-024 (Spec-AC-07, other arm): update_existing is not offered either ---
test_024_update_existing_not_offered() {
  log_info "Test: an already-filed cluster is not offered a publish command (TEST-024)..."
  seed_single_candidate
  printf '[{"number":42}]' > "$TEST_DIR/existing.json"; SEARCH_RESULT="$TEST_DIR/existing.json"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  grep -q -- "--publish" "$TEST_DIR/out" && log_fail "TEST-024: an existing issue must not be offered a publish command ($(cat "$TEST_DIR/out"))"
  grep -qF "already carries this fingerprint marker" "$TEST_DIR/out" || log_fail "TEST-024: the reason must name the existing marker"
  SEARCH_RESULT="$TEST_DIR/empty.json"
  log_pass "an already-filed cluster is not offered a command (TEST-024)"
}

# --- TEST-025 (Spec-AC-02): the fail-closed refusal NAMES the fingerprint -----
test_025_refusal_text() {
  log_info "Test: the fail-closed refusal names the fingerprint (TEST-025)..."
  seed_single_candidate
  printf 'not json {[' > "$TEST_DIR/garbage.json"; SEARCH_RESULT="$TEST_DIR/garbage.json"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$code" != "0" ] || log_fail "TEST-025: an unverifiable dedup must exit non-zero"
  grep -qF "could not verify dedup for v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" "$TEST_DIR/err" \
    || log_fail "TEST-025: the refusal must name the fingerprint it refused ($(cat "$TEST_DIR/err"))"
  SEARCH_RESULT="$TEST_DIR/empty.json"
  log_pass "the fail-closed refusal names the fingerprint (TEST-025)"
}

# --- TEST-026 (Spec-AC-02): the fail-closed branch the DEFECT actually took ----
# Every other unverifiable-dedup case feeds garbage on stdout at exit 0. The real
# defect made `gh search issues` EXIT NON-ZERO, and nothing covered that branch:
# flipping `dedupSearch`'s !r.ok arm to fail-OPEN shipped ALL TESTS PASSED.
test_026_search_exits_nonzero_fails_closed() {
  log_info "Test: a search that EXITS non-zero refuses the create (TEST-026)..."
  seed_single_candidate
  SEARCH_FAIL=1
  reset_calls; local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  SEARCH_FAIL=0
  [ "$(creates)" = "0" ] || log_fail "TEST-026: a failing search must NOT create (made $(creates))"
  [ "$code" != "0" ] || log_fail "TEST-026: a failing search must exit non-zero, not silently create"
  grep -qF "could not verify dedup" "$TEST_DIR/err" || log_fail "TEST-026: the refusal must name the unverifiable dedup"
  log_pass "a search that exits non-zero fails closed (TEST-026)"
}

# --- TEST-027: the truncation message fires only on a genuinely full page ------
test_027_label_truncation_message() {
  log_info "Test: 'not among the first N' only when the label page is full (TEST-027)..."
  seed_single_candidate
  # a FULL page (500 names, none of them the configured label)
  awk 'BEGIN{printf "["; for(i=1;i<=500;i++){printf "%s{\"name\":\"l%d\"}", (i>1?",":""), i}; printf "]"}' > "$TEST_DIR/full.json"
  LABEL_RESULT="$TEST_DIR/full.json"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "1" ] || log_fail "TEST-027: a full label page must not block the write"
  grep -qF "not among the first 500" "$TEST_DIR/err" || log_fail "TEST-027: a full page must NOT assert absence, it must say 'not among the first N' ($(cat "$TEST_DIR/err"))"
  # a SHORT page: absence is knowable, so the message must assert it
  seed_single_candidate
  LABEL_RESULT="$TEST_DIR/nolabels.json"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  grep -qF "does not exist" "$TEST_DIR/err" || log_fail "TEST-027: a short page makes absence knowable and must say so"
  grep -qF "not among the first" "$TEST_DIR/err" && log_fail "TEST-027: a short page must NOT hedge"
  LABEL_RESULT="$TEST_DIR/labels.json"
  log_pass "the truncation message tracks whether absence is actually knowable (TEST-027)"
}

# --- TEST-028 (E6): the SHIPPED destination is pinned, not just the mode -------
# TEST-021 pinned `mode` only. Repointing the shipped destination to another
# repository kept the whole suite green — and a wrong destination is worse than
# a dead channel: it publishes the operator's friction somewhere else.
test_028_shipped_destination_is_pinned() {
  log_info "Test: the shipped .aai/feedback.yaml pins the destination (TEST-028)..."
  local cfg="$PROJECT_ROOT/.aai/feedback.yaml"
  grep -qE '^[[:space:]]+destination:[[:space:]]*goodwind-cz/aai([[:space:]]|#|$)' "$cfg" \
    || log_fail "TEST-028: the shipped destination must be goodwind-cz/aai (got: $(grep -E '^[[:space:]]+destination:' "$cfg" | qhead -1))"
  log_pass "shipped destination is pinned (TEST-028)"
}

# --- TEST-029 (E7 + round 3 non-escape): an unreadable ledger refuses LOUDLY ---
# It first crashed with an unhandled EISDIR; the first fix reported "budget
# reached" and exited 0, silently blocking a legitimate publish under a false
# reason. Both local gates depend on this file, so neither may proceed.
test_029_unreadable_ledger_refuses_loudly() {
  log_info "Test: an unreadable local ledger refuses loudly and non-zero (TEST-029)..."
  seed_single_candidate
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl"
  mkdir -p "$TEST_DIR/friction/upsert-ledger.jsonl"   # a DIRECTORY at the ledger path
  reset_calls; local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  rmdir "$TEST_DIR/friction/upsert-ledger.jsonl"
  [ "$(creates)" = "0" ] || log_fail "TEST-029: an unreadable ledger must not file (made $(creates))"
  [ "$code" != "0" ] || log_fail "TEST-029: an unreadable ledger must exit non-zero, not report a false budget stop"
  grep -qF "cannot read the local upsert ledger" "$TEST_DIR/err" \
    || log_fail "TEST-029: the refusal must name the unreadable ledger ($(cat "$TEST_DIR/err"))"
  grep -qi "budget" "$TEST_DIR/out" && log_fail "TEST-029: an unreadable ledger must NOT be reported as a budget stop"
  log_pass "an unreadable ledger refuses loudly (TEST-029)"
}

# --- TEST-030 (E8): the duplicate gate scans the WHOLE ledger -----------------
# With only one entry present, narrowing the scan to the last few lines shipped
# green. The matching record is placed FIRST, behind many later ones.
test_030_duplicate_gate_scans_whole_ledger() {
  log_info "Test: the duplicate gate finds a match anywhere in the ledger (TEST-030)..."
  seed_single_candidate
  local led="$TEST_DIR/friction/upsert-ledger.jsonl"
  echo '{"event":"issue_created","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","ts_ms":1,"destination":"goodwind-cz/aai"}' > "$led"
  local i=1
  while [ "$i" -le 40 ]; do echo "{\"event\":\"noise\",\"fingerprint\":\"v1:pad$i\",\"ts_ms\":1}" >> "$led"; i=$((i+1)); done
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "0" ] || log_fail "TEST-030: a match early in the ledger must still refuse (made $(creates))"
  grep -qi "already filed" "$TEST_DIR/out" || log_fail "TEST-030: the skip must name the already-filed fingerprint"
  log_pass "the duplicate gate scans the whole ledger (TEST-030)"
}

# --- TEST-031 (E9): the auth preflight actually gates the publish -------------
test_031_auth_preflight_gates_publish() {
  log_info "Test: a failing gh auth preflight stops the publish (TEST-031)..."
  seed_single_candidate
  # a gh that fails ONLY `auth status`
  cat > "$TEST_DIR/bin/gh-noauth" <<'SH'
#!/usr/bin/env bash
if [ "$1" = "auth" ]; then exit 1; fi
exec "$GH_REAL" "$@"
SH
  chmod +x "$TEST_DIR/bin/gh-noauth"
  GH_REAL="$TEST_DIR/bin/gh"; export GH_REAL
  reset_calls
  local code
  code="$(AAI_GH_BIN="$TEST_DIR/bin/gh-noauth" AAI_FRICTION_DIR="$TEST_DIR/friction" AAI_NOW_MS=1000000000000 \
    node "$SCRIPT" --report "$TEST_DIR/friction/triage-report.json" --spool "$TEST_DIR/friction/observations.jsonl" \
    --config "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm \
    > "$TEST_DIR/out" 2> "$TEST_DIR/err"; echo $?)"
  [ "$(creates)" = "0" ] || log_fail "TEST-031: an unauthenticated gh must not file (made $(creates))"
  [ "$code" != "0" ] || log_fail "TEST-031: an unauthenticated gh must exit non-zero"
  grep -qi "gh auth login" "$TEST_DIR/err" || log_fail "TEST-031: the refusal must tell the operator how to fix it ($(cat "$TEST_DIR/err"))"
  log_pass "a failing auth preflight stops the publish with an actionable message (TEST-031)"
}

# --- TEST-032 (B2/B3): the MUTATING create's destination and content ----------
# The stub shape-checks `--repo` (`?*/?*`) but pins no value, and every content
# assertion in this suite was against the DRAFT file, never the filed argv. So
# `--repo attacker/evil`, a raw un-redacted summary as the title, and a body with
# the dedup marker stripped all shipped green — on the write path.
test_032_create_argv_destination_and_content() {
  log_info "Test: the filed create argv carries the right destination and content (TEST-032)..."
  seed_single_candidate
  # a poisoned spool summary plus a clean --description: re-pinned by
  # spec-friction-issues-arrive-without-a-description -- a poisoned summary
  # alone no longer files (TEST-657/1304 pin that); the --description is what
  # lets this arm FILE, and the poisoned text must still never reach the argv.
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"failed at /Users/ales/.ssh/id_rsa"}
JSONL
  printf 'the configured destination gets a templated title\n' > "$TEST_DIR/desc032.txt"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm --description "$TEST_DIR/desc032.txt" >/dev/null
  [ "$(creates)" = "1" ] || log_fail "TEST-032: the create must happen (made $(creates), err=$(cat "$TEST_DIR/err"))"
  local line; line="$(grep '^issue create' "$GH_CALLS" | qhead -1)"
  case "$line" in *"--repo goodwind-cz/aai"*) ;; *) log_fail "TEST-032: the create must target the CONFIGURED destination: $line";; esac
  case "$line" in *"[contract_violation] SKILL_TDD/impl (high impact)"*) ;; *) log_fail "TEST-032: the title must be templated from structured fields: $line";; esac
  case "$line" in *"aai-friction:v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"*) ;; *) log_fail "TEST-032: the FILED body must carry the dedup marker, or the remote dedup can never match: $line";; esac
  case "$line" in *id_rsa*|*"/Users/"*) log_fail "TEST-032: an un-redacted summary reached the FILED argv: $line";; esac
  log_pass "the filed create argv is correctly targeted and redacted (TEST-032)"
}

# --- TEST-657 (Spec-AC-04): transmit redaction is independent, positive control
# D3: the transmit-time redactor is a SECOND, independent certification of a
# promoted summary — TEST-032 above already proves the drop side once; this
# row is the Spec-AC-04 row itself, with a POSITIVE CONTROL (creates == 1) in
# BOTH arms, plus the clean arm this file had never exercised on the FILED
# argv before (TEST-002/003 only ever checked the PREPARE-path draft).
test_657_transmit_redaction_independent() {
  log_info "Test: a poisoned summary is REFUSED before any gh call (never filed prose-free); a clean one appears as the blockquote; POSITIVE CONTROL creates==1 on the clean arm (TEST-657)..."

  # (a) poisoned: re-pinned by spec-friction-issues-arrive-without-a-description
  # Spec-AC-04 -- the transmit pass refuses it and the record is NOT filed
  # (it used to file prose-free). The secret must reach no gh call at all.
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"leaked AKIAABCDEFGHIJKLMNOP in the log"}
JSONL
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$code" = "2" ] || log_fail "TEST-657 (a): a poisoned summary must be refused with exit 2, never filed prose-free (exit $code, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "0" ] || log_fail "TEST-657 (a): a poisoned summary must never be filed (creates=$(creates))"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-657 (a): the refusal must happen before any gh call (calls=$(cat "$GH_CALLS"))"
  [ "$(comments)" = "0" ] \
    || log_fail "TEST-657 (a): a poisoned summary must never trigger the analysis comment call (comments=$(comments), calls=$(cat "$GH_CALLS"))"
  grep -qF 'AKIAABCDEFGHIJKLMNOP' "$GH_CALLS" \
    && log_fail "TEST-657 (a): a poisoned summary must never reach ANY gh call, not just issue create (calls=$(cat "$GH_CALLS"))"
  grep -qF 'AKIAABCDEFGHIJKLMNOP' "$TEST_DIR/err" \
    && log_fail "TEST-657 (a): the refusal must never echo the secret (err=$(cat "$TEST_DIR/err"))"

  # (b) clean: persists verbatim as the blockquote in the FILED body (the
  # POSITIVE CONTROL for arm (a)'s absence: the same path, a certified text, files).
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"the gate threw on a missing transition"}
JSONL
  reset_calls; RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "1" ] \
    || log_fail "TEST-657 (b) POSITIVE CONTROL: the clean arm must actually FILE, or it proves nothing about redaction (creates=$(creates), err=$(cat "$TEST_DIR/err"))"
  line="$(grep '^issue create' "$GH_CALLS")"
  case "$line" in
    *"> the gate threw on a missing transition"*) ;;
    *) log_fail "TEST-657 (b): a clean summary must appear as the blockquote in the FILED body: $line" ;;
  esac
  # POSITIVE CONTROL (B1): a certified summary must also reach the analysis
  # COMMENT call, not merely the create body -- both mutating calls exist.
  [ "$(comments)" = "1" ] \
    || log_fail "TEST-657 (b): a certified clean summary must trigger exactly one analysis comment (comments=$(comments), calls=$(cat "$GH_CALLS"))"
  local cline; cline="$(grep '^issue comment' "$GH_CALLS")"
  case "$cline" in
    *"the gate threw on a missing transition"*) ;;
    *) log_fail "TEST-657 (b): the analysis comment must carry the certified summary verbatim: $cline" ;;
  esac

  log_pass "transmit redaction certifies independently both ways: a poisoned summary refuses before any gh call, a clean one is the filed blockquote (TEST-657)"
}

# --- TEST-672 (Spec-AC-06/B1 remediation): the comment body is STRUCTURALLY
# tied to the certified blockquote, never a second, independent read ---------
# Validation round 1 proved a mutation (`payload.certifiedSummary` -> the raw
# `rep.summary`, both occurrences -- the comment gate AND its --body) left the
# whole suite green: TEST-657's assertions only ever looked at the
# `issue create` line. This row does not grep for one known secret string; it
# asserts the INVARIANT that must hold regardless of what the summary text is
# -- a comment call fires IFF the filed body already carries a certified
# blockquote, and when it does, the comment's --body is byte-identical to
# that blockquote. A gate/body sourced from anywhere else (the raw record,
# a re-read of the spool, a differently-redacted copy) breaks one half of
# that invariant even when the two values happen to coincide on a clean arm.
test_672_comment_body_is_the_certified_blockquote() {
  log_info "Test: the analysis comment fires iff the filed body carries a certified blockquote, and its --body is byte-identical to that blockquote (TEST-672)..."

  extract_create_blockquote() { # $1 = raw "issue create ..." line -> sets HAS_BQ, BQ
    local sq; sq="$(printf '%s' "$1" | tr -s ' ')"
    case "$sq" in
      *"--body > "*)
        HAS_BQ=1
        BQ="${sq#*--body > }"
        BQ="${BQ%% - failure_class:*}"
        ;;
      *) HAS_BQ=0; BQ="" ;;
    esac
  }
  extract_comment_body() { # $1 = raw "issue comment ..." line -> sets CB
    local sq; sq="$(printf '%s' "$1" | tr -s ' ')"
    CB="${sq#*--body }"
  }

  # (a) poisoned: no certified blockquote can exist, so nothing is filed and
  # no comment may fire. Re-pinned by spec-friction-issues-arrive-without-a-
  # description Spec-AC-04 (as TEST-657 (a)): the poisoned arm used to FILE
  # prose-free; it is now refused before any gh call -- the iff-invariant
  # holds with zero creates and zero comments, and arm (b) below is the
  # positive control that the same path does file and comment when certified.
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"leaked AKIAABCDEFGHIJKLMNOP in the log"}
JSONL
  reset_calls
  local code_a; code_a="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$code_a" = "2" ] || log_fail "TEST-672 (a): the poisoned arm must be refused with exit 2 (got $code_a, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "0" ] || log_fail "TEST-672 (a): a poisoned summary must not be filed (creates=$(creates))"
  local n_comments; n_comments="$(comments)"
  [ "$n_comments" = "0" ] || log_fail "TEST-672 (a): with nothing filed there is no blockquote, so no analysis comment may fire (comments=$n_comments)"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-672 (a): the refusal must precede every gh call (calls=$(cat "$GH_CALLS"))"

  # (b) clean: a certified blockquote exists and the comment must repeat it
  # verbatim -- structural equality, not a match against a fixed string.
  # EVERY optional field the CREATE body may carry -- evidence_ref,
  # confidence, workaround, reproducible, harness -- is populated here with a
  # distinctive, non-empty value on purpose (validation round 2 O-R2-4;
  # widened again code-review remediation3 N3
  # (fu-comment-guard-blind-to-fields): a fixture leaving any one of them
  # EMPTY cannot distinguish a comment body built from certifiedSummary alone
  # from one built as certifiedSummary + <that raw field>, because
  # concatenating "" changes nothing). A
  # populated, non-blockquote value that leaks into CB makes that mutation
  # shape redden this row instead of hiding behind it -- proven for
  # evidence_ref and (code-review remediation3 N3) confidence, both recorded
  # under docs/ai/tdd/spec-friction-channel-sweep/mutation-TEST-672*.
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"the gate threw on a missing transition","evidence_ref":"/Users/ales/.ssh/id_rsa AKIAABCDEFGHIJKLMNOP","confidence":"high","workaround":"automatic","reproducible":true,"harness":"codex"}
JSONL
  reset_calls; RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "1" ] || log_fail "TEST-672 (b) POSITIVE CONTROL: the clean arm must actually FILE (creates=$(creates))"
  cline="$(grep '^issue create' "$GH_CALLS")"
  extract_create_blockquote "$cline"
  [ "$HAS_BQ" = "1" ] || log_fail "TEST-672 (b): the clean arm's filed body must carry a certified blockquote: $cline"
  n_comments="$(comments)"
  [ "$n_comments" = "1" ] || log_fail "TEST-672 (b): a certified blockquote must trigger exactly one analysis comment (comments=$n_comments)"
  local ccline; ccline="$(grep '^issue comment' "$GH_CALLS")"
  extract_comment_body "$ccline"
  # Exact equality (never a substring/prefix check): the populated evidence_ref
  # above means a comment body of certifiedSummary + evidence_ref would only be
  # caught here because CB is compared to BQ IN FULL, not merely checked to
  # start with or contain BQ (TEST-672: assertion must name it for attribution).
  [ "$BQ" = "$CB" ] \
    || log_fail "TEST-672 (b): the comment's --body must be byte-identical to the certified blockquote (blockquote='$BQ' comment='$CB')"
  case "$CB" in
    *id_rsa*|*AKIAABCDEFGHIJKLMNOP*) log_fail "TEST-672 (b): the comment's --body must never carry evidence_ref content (comment='$CB')" ;;
  esac

  log_pass "the analysis comment's presence and content are structurally tied to the certified blockquote, in both arms (TEST-672)"
}

# --- TEST-033: a failed post-create ledger append is loud and non-zero --------
# The issue EXISTS at that point; a silent success would leave the duplicate
# guard blind to a fingerprint that is already public.
test_033_ledger_append_failure_is_loud() {
  log_info "Test: a failed ledger append after a successful create exits non-zero (TEST-033)..."
  seed_single_candidate
  rm -rf "$TEST_DIR/friction/upsert-ledger.jsonl"
  mkdir -p "$TEST_DIR/friction/upsert-ledger.jsonl.d"
  # make the ledger path unwritable by making its PARENT read-only after seeding
  local roDir="$TEST_DIR/ro-friction"
  rm -rf "$roDir"; mkdir -p "$roDir"
  cp "$TEST_DIR/friction/observations.jsonl" "$TEST_DIR/friction/triage-report.json" "$roDir/" 2>/dev/null
  chmod 500 "$roDir"
  reset_calls
  local code
  code="$(AAI_GH_BIN="$TEST_DIR/bin/gh" AAI_FRICTION_DIR="$roDir" AAI_NOW_MS=1000000000000 \
    node "$SCRIPT" --report "$roDir/triage-report.json" --spool "$roDir/observations.jsonl" \
    --config "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm \
    > "$TEST_DIR/out" 2> "$TEST_DIR/err"; echo $?)"
  chmod 700 "$roDir"
  if [ "$(creates)" = "1" ]; then
    [ "$code" != "0" ] || log_fail "TEST-033: a failed ledger append after a create must exit non-zero"
    grep -qF "could not record it" "$TEST_DIR/err" || log_fail "TEST-033: the message must say the issue WAS filed but not recorded ($(cat "$TEST_DIR/err"))"
    log_pass "a failed post-create ledger append is loud and non-zero (TEST-033)"
  else
    log_skip "TEST-033: could not stage an unwritable ledger in this environment (create did not happen)"
  fi
}

# --- TEST-034: a label dropped at CONFIG PARSE is named too -------------------
# D2 promised "every dropped label is named on stderr". A label refused by the
# charset gate was dropped before the destination was ever consulted, silently —
# and GitHub label names may contain spaces ("good first issue").
test_034_config_parse_label_drop_is_named() {
  log_info "Test: a label dropped by the config charset gate is named (TEST-034)..."
  seed_single_candidate
  printf 'triage:\n  mode: review\nupsert:\n  destination: goodwind-cz/aai   # pin\n  labels:\n    - good first issue\n' > "$TEST_DIR/fbspace.yaml"
  reset_calls; RUN "$TEST_DIR/fbspace.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  grep -qF "was dropped before the destination was consulted" "$TEST_DIR/err" \
    || log_fail "TEST-034: a config-parse label drop must be named, not silent ($(cat "$TEST_DIR/err"))"
  log_pass "a label dropped at config parse is named (TEST-034)"
}

# --- TEST-035 (PR #337 Copilot): the duplicate gate is per DESTINATION ---------
# Matching on the fingerprint alone would make the first destination this machine
# ever published to the only one it can publish to.
test_035_duplicate_gate_is_per_destination() {
  log_info "Test: a fingerprint filed to another destination does not block this one (TEST-035)..."
  seed_single_candidate
  local led="$TEST_DIR/friction/upsert-ledger.jsonl"
  echo '{"event":"issue_created","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","ts_ms":1,"destination":"someone-else/other-repo"}' > "$led"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "1" ] || log_fail "TEST-035: a record for a DIFFERENT destination must not block this one (made $(creates), out=$(cat "$TEST_DIR/out"))"
  # the same destination still blocks
  seed_single_candidate
  echo '{"event":"issue_created","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","ts_ms":1,"destination":"goodwind-cz/aai"}' > "$led"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "0" ] || log_fail "TEST-035: a record for the SAME destination must still block (made $(creates))"
  # a record with no destination at all predates the field and blocks conservatively
  seed_single_candidate
  echo '{"event":"issue_created","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","ts_ms":1}' > "$led"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  [ "$(creates)" = "0" ] || log_fail "TEST-035: a legacy record with no destination must block conservatively (made $(creates))"
  log_pass "the duplicate gate is per destination, and unattributable records still block (TEST-035)"
}

# --- TEST-036 (Spec-AC-01): success line carries URL, prose-free statement, --
# the printed (never run) gh issue comment command ---------------------------
test_036_success_line_url_and_followup() {
  log_info "Test: confirmed publish stdout carries the URL and names the posted comment; no prose-free claim; the manual command is printed only when no certified prose was posted (TEST-036)..."
  # re-pinned by spec-friction-issues-arrive-without-a-description: every filed
  # issue now carries a certified description, so the success line no longer
  # states "prose-free"; the comment is POSTED (Spec-AC-06 of SPEC-0176) and the
  # manual gh issue comment command is printed only when it could not be.
  seed_single_candidate
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$code" = "0" ] || log_fail "TEST-036: confirmed publish must exit 0 (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "https://github.com/goodwind-cz/aai/issues/4271" "TEST-036: stdout must carry the filed issue URL"
  assert_payload_not_contains "$out" "prose-free" "TEST-036: the success line must no longer describe the record as prose-free"
  assert_payload_contains "$out" "posted as a comment" "TEST-036: stdout must state the certified description was posted as the comment"
  assert_payload_not_contains "$out" "--body-file" "TEST-036: no manual comment command when the comment was posted"
  [ "$(comments)" = "1" ] || log_fail "TEST-036: the certified description must be posted exactly once (ran $(comments))"
  # the manual command is printed exactly when the comment could NOT be posted
  # (an uncertified URL), with the configured destination and a placeholder.
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="https://evil.example.com/goodwind-cz/aai/issues/4271"
  reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-036 (uncertified URL): must still degrade to exit 0 (err=$(cat "$TEST_DIR/err"))"
  out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "gh issue comment <issue-number> --repo goodwind-cz/aai --body-file" "TEST-036 (uncertified URL): stdout must carry the runnable manual comment command with the configured destination"
  [ "$(comments)" = "0" ] || log_fail "TEST-036 (uncertified URL): the advertised command must never actually run (ran $(comments))"
  log_pass "success line carries URL and the posted comment; manual command only when no certified prose was posted (TEST-036)"
}

# --- TEST-037 (Spec-AC-02): unparseable create stdout degrades cleanly ------
test_037_unparseable_create_stdout_degrades() {
  log_info "Test: unparseable create stdout degrades with NOTE + placeholder, exit 0, never echoes raw stdout (TEST-037)..."
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="not-a-github-url-marker-XYZ"
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-037: must still exit 0 when the issue number cannot be parsed (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "NOTE" "TEST-037: stdout must carry a NOTE naming the unparseable number"
  assert_payload_contains "$out" "<issue-number>" "TEST-037: stdout must carry the literal placeholder in the command"
  assert_payload_not_contains "$out" "not-a-github-url-marker-XYZ" "TEST-037: the raw unparsed gh stdout must never be echoed"
  log_pass "unparseable create stdout degrades with a NOTE and the placeholder command (TEST-037)"
}

# --- TEST-038 (Spec-AC-03): the prepared draft carries the commented-out ----
# Analysis skeleton, with the opener and closer ADJACENT to the heading, not -
# merely somewhere-before/somewhere-after it (remediation F4 / kills mutation -
# U-02) -----------------------------------------------------------------------
test_038_draft_skeleton_present() {
  log_info "Test: prepare-only draft carries the commented-out Analysis skeleton (TEST-038)..."
  seed_single_candidate
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  local draft="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"
  [ -f "$draft" ] || log_fail "TEST-038: draft must exist"
  local body; body="$(cat "$draft")"
  # The body ALSO carries an unrelated `<!-- aai-friction:<fp> --> ` marker
  # comment, earlier in the file, that is not the skeleton's own opener/closer.
  # A line-order check ("some <!-- before the heading, some --> after it") was
  # satisfied by THAT marker even when the skeleton's own opener was deleted
  # (U-02: opener removed, closer left) -- the marker's `<!--` stood in for it.
  # Pinning the EXACT, byte-contiguous block below cannot be satisfied by any
  # other comment in the file, so it is not fooled the same way.
  local expected_skeleton
  expected_skeleton="$(printf '<!--\n## Analysis (reporter follow-up)\n(operator: fill in after filing -- what happened, how to reproduce, and the\nsuggested fix. This skeleton is inert: it is never read by the publish path.)\n-->')"
  assert_payload_contains "$body" "$expected_skeleton" "TEST-038: draft must carry the exact commented-out Analysis skeleton, opener and closer immediately wrapping the heading"
  log_pass "draft carries the commented-out Analysis (reporter follow-up) skeleton (TEST-038)"
}

# --- TEST-039 (Spec-AC-04, seam S1): the skeleton never reaches the filed ---
# body. CANNOT go RED on the pre-change tree (nothing prints the heading text
# anywhere yet, so "zero occurrences" is vacuously true) -- its evidence is the
# mutation control recorded separately, not a RED log (dispatch instruction).
test_039_skeleton_never_reaches_filed_body() {
  log_info "Test: seam S1 -- the draft skeleton never reaches the filed gh issue create argv (TEST-039)..."
  seed_single_candidate
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  local line; line="$(grep '^issue create' "$GH_CALLS" | qhead -1)"
  [ -n "$line" ] || log_fail "TEST-039: no issue create call was recorded"
  assert_payload_not_contains "$line" "Analysis (reporter follow-up)" "TEST-039: the filed argv must not carry the draft skeleton heading"
  assert_payload_contains "$line" "aai-friction:v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" "TEST-039: the filed argv must still carry the dedup marker"
  log_pass "the draft skeleton never reaches the filed argv (TEST-039)"
}

# --- TEST-040 (Spec-AC-05, seam S1 mechanism): a poisoned draft cannot change -
# one byte of the filed argv. CANNOT go RED (today's publish already ignores
# the draft) -- evidence is the mutation control, not a RED log.
test_040_poisoned_draft_does_not_change_filed_argv() {
  log_info "Test: seam S1 mechanism -- a poisoned on-disk draft changes nothing in the filed argv (TEST-040)..."
  seed_single_candidate
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  local clean; clean="$(grep '^issue create' "$GH_CALLS" | qhead -1)"
  # a second, matched fixture: same candidate, draft overwritten with prose plus
  # a token-shaped string before the publish
  seed_single_candidate
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  local draft="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"
  local GHTOK="gh""p_POISONEDTOKEN1234567890"
  printf 'unredacted prose at /Users/ales/.ssh/id_rsa and a token %s\n' "$GHTOK" > "$draft"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  local poisoned; poisoned="$(grep '^issue create' "$GH_CALLS" | qhead -1)"
  [ "$clean" = "$poisoned" ] || log_fail "TEST-040: the filed argv must be byte-identical whether or not the on-disk draft was poisoned (clean=[$clean] poisoned=[$poisoned])"
  log_pass "a poisoned on-disk draft cannot change the filed argv (TEST-040)"
}

# --- TEST-041 (Spec-AC-08): a failed dedup search names the exit status and --
# the certified first stderr line -------------------------------------------
test_041_dedup_search_failure_named() {
  log_info "Test: search stub exit 1 -> refusal names the exit status and stderr line (TEST-041)..."
  seed_single_candidate
  SEARCH_FAIL=1; SEARCH_STDERR="dedup probe exploded"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  SEARCH_FAIL=0; SEARCH_STDERR=""
  [ "$code" != "0" ] || log_fail "TEST-041: an exit-1 search must fail the publish"
  [ "$(creates)" = "0" ] || log_fail "TEST-041: must not create when the search failed (made $(creates))"
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "exit 1" "TEST-041: the refusal must name the exit status"
  assert_payload_contains "$err" "dedup probe exploded" "TEST-041: the refusal must carry the certified first stderr line"
  # Negative direction (remediation F1 / kills mutation U-07): an ordinary
  # non-rate-limit refusal must carry NO rate-limit hint at all. Without this,
  # a mutation that prints the hint on EVERY refusal (unconditionally) leaves
  # the whole suite green, because no other test asserts its ABSENCE.
  assert_payload_not_contains "$err" "rate limit" "TEST-041: an ordinary refusal must carry no rate-limit hint"
  assert_payload_not_contains "$err" "gh api rate_limit" "TEST-041: an ordinary refusal must not point at gh api rate_limit"
  log_pass "a failed dedup search names the exit status and stderr line, with no rate-limit hint (TEST-041)"
}

# --- TEST-042 (Spec-AC-09): a rate-limit-shaped signature adds a fixed hint -
# naming gh api rate_limit and secondary (remediation F1: the fixture is the
# reporter's own LITERAL line from goodwind-cz/aai#371's "Aside" section, not
# a string shaped to satisfy the regex -- the original fixture used GitHub's
# literal "secondary rate limit" wording, which is exactly what the original
# signature matched, so it could never prove the signature covers what the
# reporter actually observed) ------------------------------------------------
test_042_secondary_rate_limit_hint() {
  log_info "Test: the reporter's own 403 line adds the fixed rate-limit hint (TEST-042)..."
  seed_single_candidate
  SEARCH_FAIL=1
  # Verbatim from #371's "Aside": `gh search issues` returned this while
  # `gh api rate_limit` read 30/30 (primary quota full and unused) -- the
  # wording the original signature MISSED.
  SEARCH_STDERR="HTTP 403: API rate limit exceeded for user ID 1234567. (https://api.github.com/search/issues)"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  SEARCH_FAIL=0; SEARCH_STDERR=""
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "secondary" "TEST-042: the refusal must name secondary (word required by Spec-AC-09)"
  assert_payload_contains "$err" "gh api rate_limit" "TEST-042: the refusal must point at gh api rate_limit"
  # GitHub's own literal secondary-limit wording must ALSO still fire the hint
  # (the original fixture, kept here as a second case so both real wordings
  # stay covered).
  SEARCH_FAIL=1
  SEARCH_STDERR="HTTP 403: You have exceeded a secondary rate limit. See https://docs.github.com/rest/rate-limits for details."
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  SEARCH_FAIL=0; SEARCH_STDERR=""
  local err2; err2="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err2" "secondary" "TEST-042: GitHub's own secondary-limit wording must also name secondary"
  assert_payload_contains "$err2" "gh api rate_limit" "TEST-042: GitHub's own secondary-limit wording must also point at gh api rate_limit"
  log_pass "the reporter's own rate-limit line, and GitHub's literal secondary wording, both add the fixed hint (TEST-042)"
}

# --- TEST-1352 (Spec-AC-12): a dedup search that could not run says WHY ------
# The PUBLISH path has named the real refusal since #371 (exit status +
# certified stderr + the rate-limit hint). The PREPARE path did not: every
# unavailable dedup rendered the same status-free sentence, so an operator
# reading `not offered:` could not tell a 60-second rate limit from a
# permanently unreadable repository -- this ride's own defect class, inside
# this ride's own tooling.
#
# So the assertion here is DISCRIMINATION, not presence. A test that only
# checked "some text appears" would stay green on the very bug being fixed,
# because the status-free sentence IS some text. Two arms differing ONLY in
# what `gh` did must produce operator-visible text that differs, in BOTH
# surfaces prepare writes: the console line and the draft on disk.
test_1352_dedup_unavailable_is_discriminated() {
  log_info "Test: prepare and the draft name the gh exit status, the certified stderr and the rate-limit hint, and a rate limit reads differently from no access (TEST-1352)..."
  local draft="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"
  local rl_stderr="HTTP 403: API rate limit exceeded for user ID 1234567."
  local na_stderr="gh: Resource not accessible by integration"

  # --- arm A: rate-limited (the reporter's own wording from #371) ----------
  seed_single_candidate
  rm -f "$draft"
  SEARCH_FAIL=1; SEARCH_FAIL_CODE=1; SEARCH_STDERR="$rl_stderr"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  local out_rl draft_rl
  out_rl="$(cat "$TEST_DIR/out")"
  [ -f "$draft" ] || log_fail "TEST-1352: a blocked candidate must still be written as a draft (arm A)"
  draft_rl="$(cat "$draft")"

  # --- arm B: no access (same exit path, different cause, different code) --
  seed_single_candidate
  rm -f "$draft"
  SEARCH_FAIL=1; SEARCH_FAIL_CODE=4; SEARCH_STDERR="$na_stderr"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  local out_na draft_na
  out_na="$(cat "$TEST_DIR/out")"
  [ -f "$draft" ] || log_fail "TEST-1352: a blocked candidate must still be written as a draft (arm B)"
  draft_na="$(cat "$draft")"
  SEARCH_FAIL=0; SEARCH_FAIL_CODE=1; SEARCH_STDERR=""

  # Both arms still state the status and the fail-closed reason -- the
  # widening ADDS to what was said, it does not replace it.
  local name text
  for name in out_rl out_na draft_rl draft_na; do
    eval "text=\"\$$name\""
    assert_payload_contains "$text" "blocked_dedup_unavailable" "TEST-1352: $name must still carry the status"
    assert_payload_contains "$text" "fail-closed" "TEST-1352: $name must still name the fail-closed refusal"
  done

  # Arm A: exit status, the certified stderr line, and the rate-limit hint.
  for name in out_rl draft_rl; do
    eval "text=\"\$$name\""
    assert_payload_contains "$text" "exit 1" "TEST-1352: $name must name the gh exit status"
    assert_payload_contains "$text" "$rl_stderr" "TEST-1352: $name must carry the certified stderr detail"
    assert_payload_contains "$text" "gh api rate_limit" "TEST-1352: $name must carry the rate-limit hint"
    assert_payload_not_contains "$text" "exit 4" "TEST-1352: $name must not name another run's exit status"
  done

  # Arm B: the OTHER exit status, its own detail, and NO hint. Without this
  # negative direction a mutation that printed the hint unconditionally would
  # leave the discrimination unproven while every positive assertion passed.
  for name in out_na draft_na; do
    eval "text=\"\$$name\""
    assert_payload_contains "$text" "exit 4" "TEST-1352: $name must name the gh exit status"
    assert_payload_contains "$text" "$na_stderr" "TEST-1352: $name must carry the certified stderr detail"
    assert_payload_not_contains "$text" "rate limit" "TEST-1352: a no-access refusal must carry no rate-limit hint in $name"
    assert_payload_not_contains "$text" "gh api rate_limit" "TEST-1352: a no-access refusal must not point at gh api rate_limit in $name"
    assert_payload_not_contains "$text" "exit 1" "TEST-1352: $name must not name another run's exit status"
  done

  # THE row's own claim, stated as one comparison: the two causes are not the
  # same sentence. This is what a status-free BLOCK_REASON could never satisfy.
  [ "$out_rl" != "$out_na" ] \
    || log_fail "TEST-1352: a rate-limited and a no-access dedup print IDENTICAL prepare output ($(payload_preview "$out_rl"))"
  [ "$draft_rl" != "$draft_na" ] \
    || log_fail "TEST-1352: a rate-limited and a no-access dedup write IDENTICAL drafts ($(payload_preview "$draft_rl"))"

  # Negative control: an UNPARSEABLE search (gh exited 0) must NOT be rendered
  # as "(exit 0)" -- a status that reads as "gh said everything is fine" is
  # the same class of lie this row exists to remove.
  seed_single_candidate
  rm -f "$draft"
  printf 'not json {[' > "$TEST_DIR/garbage1352.json"; SEARCH_RESULT="$TEST_DIR/garbage1352.json"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  local out_pf; out_pf="$(cat "$TEST_DIR/out")"
  SEARCH_RESULT="$TEST_DIR/empty.json"
  assert_payload_contains "$out_pf" "blocked_dedup_unavailable" "TEST-1352: a parse failure is still a blocked dedup"
  assert_payload_not_contains "$out_pf" "exit 0" "TEST-1352: a parse failure must never be rendered as exit 0"
  assert_payload_not_contains "$out_pf" "gh api rate_limit" "TEST-1352: a parse failure carries no rate-limit hint"

  log_pass "an unavailable dedup names the exit status, the certified stderr and the hint, and the three causes read differently (TEST-1352)"
}

# --- TEST-043 (Spec-AC-10): a hostile multi-line stderr is capped to the ----
# certified first line, never leaking a token or a URL -----------------------
test_043_hostile_stderr_is_capped_and_redacted() {
  log_info "Test: a hostile multi-line stderr with a token+URL is capped to the certified first line (TEST-043)..."
  seed_single_candidate
  local GHTOK="gh""p_1234567890ABCDEFGHIJ"
  local many="leaked token ${GHTOK} at https://evil.example.com/x"
  local i=1
  while [ "$i" -le 50 ]; do many="$many
extra line $i"; i=$((i+1)); done
  SEARCH_FAIL=1; SEARCH_STDERR="$many"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  SEARCH_FAIL=0; SEARCH_STDERR=""
  [ "$code" != "0" ] || log_fail "TEST-043: a hostile search failure must still fail the publish"
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_not_contains "$err" "$GHTOK" "TEST-043: the token must never appear in the refusal"
  assert_payload_not_contains "$err" "evil.example.com" "TEST-043: the URL must never appear in the refusal"
  assert_payload_not_contains "$err" "extra line" "TEST-043: at most one gh-stderr-derived line may appear in the refusal"
  assert_payload_contains "$err" "suppressed" "TEST-043: the refusal must carry the suppression placeholder"
  assert_payload_contains "$err" "exit 1" "TEST-043: the refusal must still name the exit status"
  # A second, matched fixture where the FIRST line is safe prose and the hostile
  # content is on a LATER line. This is the boundary "only the first line" must
  # actually enforce: printing every line (joined) would ALSO get suppressed
  # here (the joined string still contains the token/URL), so that mutation
  # would otherwise pass invisibly. The correct engine prints the safe first
  # line VERBATIM, uncorrupted by anything after it.
  local safe_first="dedup probe hit a transient error"
  local many2="$safe_first
leaked token ${GHTOK} at https://evil.example.com/x"
  SEARCH_FAIL=1; SEARCH_STDERR="$many2"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  SEARCH_FAIL=0; SEARCH_STDERR=""
  local err2; err2="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err2" "$safe_first" "TEST-043: a safe FIRST line must print verbatim, proving only the first line is considered (not every line joined)"
  assert_payload_not_contains "$err2" "$GHTOK" "TEST-043: a token on a LATER line must never leak even when the first line is safe"
  assert_payload_not_contains "$err2" "evil.example.com" "TEST-043: a URL on a LATER line must never leak even when the first line is safe"
  log_pass "hostile multi-line stderr is capped and redacted (TEST-043)"
}

# --- TEST-044 (Spec-AC-11): a failed gh issue create is diagnosable and -----
# appends nothing to the ledger -----------------------------------------------
test_044_create_failure_named_and_no_ledger() {
  log_info "Test: gh issue create exit 1 -> refusal names exit status + stderr line; no ledger append (TEST-044)..."
  seed_single_candidate
  CREATE_FAIL=1; CREATE_STDERR="create exploded on the far side"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_FAIL=0; CREATE_STDERR=""
  [ "$code" != "0" ] || log_fail "TEST-044: a failed create must exit non-zero"
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "exit 1" "TEST-044: the refusal must name the exit status"
  assert_payload_contains "$err" "create exploded on the far side" "TEST-044: the refusal must carry the certified first stderr line"
  if [ -f "$TEST_DIR/friction/upsert-ledger.jsonl" ]; then
    grep -qF "issue_created" "$TEST_DIR/friction/upsert-ledger.jsonl" && log_fail "TEST-044: a failed create must append nothing to the ledger"
  fi
  log_pass "a failed gh issue create is diagnosable and appends nothing to the ledger (TEST-044)"
}

# --- TEST-045 (Spec-AC-07): --help mentions the comment command and prose- --
# free ------------------------------------------------------------------------
test_045_help_mentions_comment_and_prose_free() {
  log_info "Test: --help mentions gh issue comment, --description and the no-description refusal (TEST-045)..."
  # re-pinned by spec-friction-issues-arrive-without-a-description Spec-AC-10:
  # the "prose-free" token is replaced by the new contract's tokens.
  local out code; out="$(node "$SCRIPT" --help)"; code=$?
  [ "$code" = "0" ] || log_fail "TEST-045: --help must exit 0"
  assert_payload_contains "$out" "gh issue comment" "TEST-045: --help must mention gh issue comment"
  assert_payload_contains "$out" "--description" "TEST-045: --help must mention --description"
  assert_payload_contains "$out" "no description" "TEST-045: --help must state the no-description refusal"
  log_pass "--help documents the description contract and the follow-up convention (TEST-045)"
}

# --- TEST-046 (Spec-AC-06, seam S4): three surfaces agree on one command ---
# skeleton ---------------------------------------------------------------------
test_046_drift_guard_three_surfaces() {
  log_info "Test: seam S4 -- gh issue comment / --repo / --body-file agree across stdout, --help, and the prompt (TEST-046)..."
  # re-pinned by spec-friction-issues-arrive-without-a-description: the manual
  # comment command is printed only when the certified prose could NOT be
  # posted (an uncertified URL), so that is the arm whose stdout is compared.
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="https://evil.example.com/goodwind-cz/aai/issues/4271"
  reset_calls; RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  CREATE_STDOUT_OVERRIDE=""
  local pub; pub="$(cat "$TEST_DIR/out")"
  local help; help="$(node "$SCRIPT" --help)"
  local prompt; prompt="$(cat "$PROJECT_ROOT/.aai/SKILL_FEEDBACK_UPSERT.prompt.md")"
  local tok
  for tok in "gh issue comment" "--repo" "--body-file"; do
    assert_payload_contains "$pub" "$tok" "TEST-046: publish stdout must carry '$tok'"
    assert_payload_contains "$help" "$tok" "TEST-046: --help must carry '$tok'"
    assert_payload_contains "$prompt" "$tok" "TEST-046: the prompt must carry '$tok'"
  done
  log_pass "the three surfaces agree on the command skeleton tokens (TEST-046)"
}

# --- TEST-047 (Spec-AC-06): the prompt states the work is not finished at --
# filed ------------------------------------------------------------------------
test_047_prompt_states_not_finished() {
  log_info "Test: the prompt carries the heading and states that a record without a description is not filed (TEST-047)..."
  # re-pinned by spec-friction-issues-arrive-without-a-description Spec-AC-10:
  # "not finished at filed" is replaced by the new contract's tokens.
  local prompt="$PROJECT_ROOT/.aai/SKILL_FEEDBACK_UPSERT.prompt.md"
  grep -qF "Analysis (reporter follow-up)" "$prompt" || log_fail "TEST-047: the prompt must carry the heading text"
  grep -qF "no description" "$prompt" || log_fail "TEST-047: the prompt must state the no-description refusal"
  grep -qF -- "--description" "$prompt" || log_fail "TEST-047: the prompt must name --description"
  log_pass "the prompt states the heading convention and the description contract (TEST-047)"
}

# --- TEST-048 (Spec-AC-08, seam S2): tri-state REGRESSION guard. Already ----
# true today -- CANNOT go RED -- evidence is the mutation control, not a RED.
test_048_tristate_regression_search_and_labels() {
  log_info "Test: seam S2 regression -- search failure still fails closed, label failure still degrades open (TEST-048)..."
  seed_single_candidate
  SEARCH_FAIL=1
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  SEARCH_FAIL=0
  [ "$(creates)" = "0" ] || log_fail "TEST-048: a failing search must still fail closed (created $(creates))"
  seed_single_candidate
  LABEL_LIST_FAIL=1
  reset_calls; RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null
  LABEL_LIST_FAIL=0
  [ "$(creates)" = "1" ] || log_fail "TEST-048: a failing label list must still degrade open and file (created $(creates))"
  grep -qF -- "--label" "$GH_CALLS" && log_fail "TEST-048: no --label token may reach the argv when the label list could not be read"
  # An UNREADABLE label set must be reported as UNREADABLE, not silently
  # relabelled as "does not exist" -- a label-read failure that comes back
  # read:true with an empty list would still file unlabelled (same observable
  # creates/--label outcome above) while telling the operator the wrong story.
  grep -qF "could not read the label set" "$TEST_DIR/err" \
    || log_fail "TEST-048: an unreadable label set must say so, not 'does not exist' ($(cat "$TEST_DIR/err"))"
  log_pass "tri-states unchanged: dedup fail-closed, labels degrade-open (TEST-048)"
}

# --- TEST-049 (Spec-AC-03, seam S5): status still reports one pending draft -
# after the skeleton is appended. CANNOT go RED -- evidence is the mutation --
# control, not a RED.
test_049_status_still_reports_one_pending() {
  log_info "Test: seam S5 -- after a prepare with the skeleton, status still reports one pending draft (TEST-049)..."
  seed_single_candidate
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  local out; out="$(AAI_FRICTION_DIR="$TEST_DIR/friction" node "$PROJECT_ROOT/.aai/scripts/aai-feedback-status.mjs" --json)"
  assert_payload_contains "$out" '"drafts": 1' "TEST-049: expected exactly one pending draft"
  log_pass "status still reports one pending draft after the skeleton is appended (TEST-049)"
}

# --- TEST-051 (Spec-AC-13, Amendment): evidence_ref is labelled reporter-local -
# 2026-09-12 owner hitl_decision against fu-evidence-ref-cannot-travel (P3):
# keep the field, but label it so a maintainer does not try to follow a path
# that cannot travel out of the reporter's own checkout.
test_051_evidence_ref_labelled_reporter_local() {
  log_info "Test: a present evidence_ref is labelled reporter-local in the templated body (TEST-051)..."
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","evidence_ref":"SPEC-0113"}
JSONL
  reset_calls; RUN "$TEST_DIR/fb.yaml" >/dev/null
  local draft="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"
  local body; body="$(cat "$draft")"
  assert_payload_contains "$body" "reporter-local" "TEST-051: a present evidence_ref must be labelled reporter-local"
  assert_payload_contains "$body" "evidence_ref" "TEST-051: the evidence_ref value itself must still be present"
  assert_payload_contains "$body" "SPEC-0113" "TEST-051: the evidence_ref value itself must still be present"
  # Validation round 3 V-M8: a grep on the bare token "reporter-local" alone
  # survives the label prose being reworded around it. Pin the exact,
  # byte-contiguous line so a wording/punctuation drift reddens this test.
  assert_payload_contains "$body" "- evidence_ref (reporter-local, may not resolve for a maintainer): SPEC-0113" "TEST-051: the exact labelled line must be present, byte-for-byte -- a reworded label that still contains the token 'reporter-local' must not pass silently"
  log_pass "evidence_ref is labelled reporter-local when present (TEST-051)"
}

# --- TEST-052 (Spec-AC-14, Amendment 2, remediation F6/F7): a gh-reported ---
# issue URL carrying embedded userinfo (a credential shape) is CERTIFIED and
# refused, never printed -------------------------------------------------------
test_052_untrusted_url_credentials_not_printed() {
  log_info "Test: a gh-reported URL with embedded credentials is never printed (TEST-052)..."
  seed_single_candidate
  local TOK="gh""p_ABCDEFGHIJ1234567890"
  CREATE_STDOUT_OVERRIDE="https://aleho:${TOK}@github.com/goodwind-cz/aai/issues/4271"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-052: the issue is already filed, so publish must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_not_contains "$out" "$TOK" "TEST-052: the embedded credential must never be printed"
  assert_payload_not_contains "$out" "aleho:" "TEST-052: the userinfo prefix must never be printed"
  assert_payload_contains "$out" "NOTE" "TEST-052: a failed certification must be a NAMED refusal, not a silent drop"
  # Validation round 3: this fixture's host (aleho:TOKEN@github.com) also
  # fails the round-3 host pin (it is not the literal string "github.com"),
  # so a refusal alone no longer proves the DEDICATED userinfo detector fired
  # -- pin the reason text so removing that detector (leaving only the host
  # pin) still reddens this test on its own named property.
  assert_payload_contains "$out" "userinfo" "TEST-052: the refusal must specifically name the embedded-userinfo/credential-shape reason, not a generic host mismatch"
  assert_payload_contains "$out" "<issue-number>" "TEST-052: the command must fall back to the literal placeholder"
  assert_payload_not_contains "$out" "could not read the issue number" "TEST-052: this is a certification refusal, distinct from the generic unparseable degrade"
  log_pass "a gh-reported URL with embedded credentials is never printed (TEST-052)"
}

# --- TEST-053 (Spec-AC-14, Amendment 2, remediation F6/F7): a gh-reported ---
# issue URL naming a repo other than the CONFIGURED destination is CERTIFIED
# and refused, never printed ---------------------------------------------------
test_053_untrusted_url_foreign_host_not_printed() {
  log_info "Test: a gh-reported URL naming a foreign repo is never printed (TEST-053)..."
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="https://evil.example.com/attacker/repo/issues/9"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-053: the issue is already filed, so publish must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_not_contains "$out" "evil.example.com" "TEST-053: a foreign host must never be printed as the filed issue"
  assert_payload_not_contains "$out" "attacker/repo" "TEST-053: a foreign repo must never be printed as the filed issue"
  assert_payload_contains "$out" "NOTE" "TEST-053: a failed certification must be a NAMED refusal, not a silent drop"
  assert_payload_contains "$out" "gh issue comment <issue-number> --repo goodwind-cz/aai --body-file" "TEST-053: the printed command must still target the CONFIGURED destination, never the foreign one"
  log_pass "a gh-reported URL naming a foreign repo is never printed (TEST-053)"
}

# --- TEST-054 (Spec-AC-11 edge case, remediation F2): a genuinely empty ------
# stderr on a non-zero exit prints the exit status ALONE, no suppression -----
# placeholder (kills mutation U-08; unreachable before the stub gained the ---
# *_STDERR_EMPTY knob) ---------------------------------------------------------
test_054_empty_stderr_prints_status_alone() {
  log_info "Test: an empty stderr on a non-zero create exit prints the exit status alone (TEST-054)..."
  seed_single_candidate
  CREATE_FAIL=1; CREATE_STDERR_EMPTY=1
  reset_calls; local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_FAIL=0; CREATE_STDERR_EMPTY=0
  [ "$code" != "0" ] || log_fail "TEST-054: a failed create must exit non-zero"
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "exit 1" "TEST-054: the refusal must name the exit status"
  assert_payload_not_contains "$err" "suppressed" "TEST-054: a truly empty stderr must print NO suppression placeholder"
  assert_payload_not_contains "$err" "(exit 1):" "TEST-054: no colon-detail may follow the status when stderr was empty"
  log_pass "an empty stderr on a non-zero exit prints the exit status alone (TEST-054)"
}

# --- TEST-055 (Spec-AC-01 edge case, remediation F3): D1 -- only the FIRST --
# non-empty line of gh's stdout is ever parsed; a URL on a LATER line is -----
# never extracted (kills mutation U-05) ----------------------------------------
test_055_first_line_only_url() {
  log_info "Test: D1 -- a non-matching FIRST line makes a later URL unusable (TEST-055)..."
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE='Warning: a new release of gh is available
https://github.com/goodwind-cz/aai/issues/4271'
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-055: must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_not_contains "$out" "https://github.com/goodwind-cz/aai/issues/4271" "TEST-055: D1 says only the FIRST non-empty line is parsed -- a URL on a LATER line must not be extracted"
  assert_payload_contains "$out" "NOTE" "TEST-055: must degrade with a NOTE"
  assert_payload_contains "$out" "<issue-number>" "TEST-055: must fall back to the literal placeholder"
  log_pass "only the first non-empty line is ever parsed for the issue URL (TEST-055)"
}

# --- TEST-056 (Spec-AC-01 edge case, remediation F3): D1 -- the issue-URL ---
# shape is anchored at the tail; trailing junk after the number is never -----
# accepted (kills mutation U-12) -----------------------------------------------
test_056_url_shape_rejects_trailing_junk() {
  log_info "Test: D1 -- trailing junk after the issue number is never accepted (TEST-056)..."
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="https://github.com/goodwind-cz/aai/issues/4271-and-more-junk"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-056: must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_not_contains "$out" "4271-and-more-junk" "TEST-056: a URL with trailing junk after the number must never be printed as the parsed URL"
  assert_payload_contains "$out" "NOTE" "TEST-056: must degrade with a NOTE"
  assert_payload_contains "$out" "<issue-number>" "TEST-056: must fall back to the literal placeholder"
  log_pass "trailing junk after the issue number is never accepted (TEST-056)"
}

# --- TEST-057 (Spec-AC-10 edge case, remediation F5): stderr is truncated ---
# to 200 chars BEFORE certification, never after (kills mutation U-06) --------
test_057_truncate_before_redact() {
  log_info "Test: a safe first line over 200 chars is truncated before certification, not redacted-then-truncated (TEST-057)..."
  seed_single_candidate
  local phrase="dedup probe safe message marker padding words continue onward further still more "
  local safe_long="" k=1
  while [ "$k" -le 4 ]; do safe_long="$safe_long$phrase"; k=$((k+1)); done
  SEARCH_FAIL=1; SEARCH_STDERR="$safe_long"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  SEARCH_FAIL=0; SEARCH_STDERR=""
  [ "$code" != "0" ] || log_fail "TEST-057: a failed search must still fail the publish"
  local err; err="$(cat "$TEST_DIR/err")"
  # A safe line merely OVER LENGTH (no secret anywhere in it) must still print
  # its truncated, certified prefix. If truncation happened AFTER redaction,
  # the full 324-char line would fail redactSummary's own length cap on its
  # own and ALWAYS suppress, regardless of content -- that is exactly what
  # distinguishes the two orders here.
  assert_payload_not_contains "$err" "suppressed" "TEST-057: truncation must happen BEFORE certification, never after"
  assert_payload_contains "$err" "dedup probe safe message marker" "TEST-057: the certified, truncated prefix must print verbatim"
  log_pass "a long safe first line is truncated before certification, not redacted-then-truncated (TEST-057)"
}

# --- TEST-058 (Spec-AC-14, validation round 3 B1): a gh-reported URL naming -
# a FOREIGN HOST but a MATCHING owner/repo is never printed -- this is the ---
# exact gap round-1 probe P8 and TEST-053's own fixture could not tell apart
# from a plain destination mismatch, because TEST-053's foreign-host fixture
# ALSO mismatched the repo (kills the mutation removing the host pin) --------
test_058_untrusted_url_foreign_host_matching_repo_not_printed() {
  log_info "Test: a gh-reported URL on a foreign host but matching owner/repo is never printed (TEST-058)..."
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="https://evil.example.com/goodwind-cz/aai/issues/9"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-058: the issue is already filed, so publish must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_not_contains "$out" "evil.example.com" "TEST-058: a foreign host must never be printed as the filed issue, even when the owner/repo it names matches the configured destination"
  assert_payload_contains "$out" "NOTE" "TEST-058: a failed certification must be a NAMED refusal, not a silent drop"
  assert_payload_contains "$out" "<issue-number>" "TEST-058: the command must fall back to the literal placeholder"
  assert_payload_contains "$out" "gh issue comment <issue-number> --repo goodwind-cz/aai --body-file" "TEST-058: the printed command must still target the CONFIGURED destination"
  # F-1 remediation (validation round 3 survivor): the fixture above only
  # proves the host pin EXISTS -- evil.example.com shares no suffix with
  # github.com at all, so it would refuse the same way under an EXACT
  # equality check or a weakened `.endsWith(TRUSTED_ISSUE_HOST)` check alike.
  # This second fixture targets exactness itself: evilgithub.com ENDS WITH
  # github.com, so `.endsWith()` would wrongly certify it while `!==` refuses
  # it. Re-seed so the same fingerprint can publish a second time in this
  # fixture (seed_single_candidate clears the upsert-ledger dedup gate).
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="https://evilgithub.com/goodwind-cz/aai/issues/9"
  reset_calls; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-058: the issue is already filed, so publish must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  out="$(cat "$TEST_DIR/out")"
  assert_payload_not_contains "$out" "evilgithub.com" "TEST-058: a host that merely ENDS WITH github.com (suffix match) must never be printed as the filed issue -- the host pin must be EXACT equality, not endsWith"
  assert_payload_contains "$out" "the reported URL host is not github.com and was not printed" "TEST-058: the refusal must name the host-pin reason specifically (not a generic/destination reason), so a suffix-match weakening cannot pass by reddening the wrong check"
  log_pass "a gh-reported URL on a foreign host with a matching owner/repo is never printed (TEST-058)"
}

# --- TEST-059 (Spec-AC-14, validation round 3 length bound): a certified ----
# host/owner/repo with an implausibly long, padded issue number is never -----
# printed (kills the mutation removing MAX_ISSUE_NUMBER_DIGITS; the anchored
# URL shape leaves the digit run as the one piece host/destination pinning
# does not already bound) ------------------------------------------------------
test_059_untrusted_url_oversized_issue_number_not_printed() {
  log_info "Test: a certified host/repo with an oversized padded issue number is never printed (TEST-059)..."
  seed_single_candidate
  local padded_number="" k=1
  while [ "$k" -le 60 ]; do padded_number="${padded_number}9"; k=$((k+1)); done
  CREATE_STDOUT_OVERRIDE="https://github.com/goodwind-cz/aai/issues/${padded_number}"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-059: the issue is already filed, so publish must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_not_contains "$out" "$padded_number" "TEST-059: an implausibly long issue number must never be printed even when host and destination both certify"
  assert_payload_contains "$out" "NOTE" "TEST-059: a failed certification must be a NAMED refusal, not a silent drop"
  assert_payload_contains "$out" "<issue-number>" "TEST-059: the command must fall back to the literal placeholder"
  log_pass "an oversized issue number never certifies even with a legitimate host/repo (TEST-059)"
}

# --- TEST-060 (Spec-AC-14/D3, validation round 3 V-M10/V-M2): a certified ---
# URL whose owner/repo differs from the CONFIGURED destination only in CASE -
# must still print (case-insensitive match, V-M2), and the advertised ------
# gh issue comment command must name the CONFIGURED destination's own ------
# casing, never the URL's (V-M10). The collateral stub fix (default -------
# issue-create echoes the real --repo it was given) made every prior green -
# fixture's certified URL owner/repo BYTE-IDENTICAL to cfg.destination, so --
# nothing before this test could tell the two sources apart -----------------
test_060_case_differing_url_uses_configured_destination_casing() {
  log_info "Test: a case-differing certified URL still prints, and --repo names the CONFIGURED casing, not the URL's (TEST-060)..."
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="https://github.com/GoodWind-CZ/AAI/issues/4321"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-060: the issue is already filed, so publish must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "https://github.com/GoodWind-CZ/AAI/issues/4321" "TEST-060: destination comparison is deliberately case-insensitive -- a case-differing but otherwise legitimate URL must still certify and print"
  # re-pinned by spec-friction-issues-arrive-without-a-description: a certified
  # URL now POSTS the comment (the fixture carries a certified description), so
  # D3 -- the configured destination's own casing, never the URL's -- is
  # proven on the recorded comment argv, which the printed command used to carry.
  [ "$(comments)" = "1" ] || log_fail "TEST-060: a certified case-differing URL must receive the posted comment exactly once (comments=$(comments))"
  local ccline; ccline="$(grep '^issue comment' "$GH_CALLS" | qhead -1)"
  case "$ccline" in "issue comment 4321 --repo goodwind-cz/aai --body "*) ;; \
    *) log_fail "TEST-060: the comment call must name the parsed number and the CONFIGURED destination's own casing, never a value read out of the URL (D3): $ccline" ;; esac
  assert_payload_not_contains "$(cat "$GH_CALLS")" "--repo GoodWind-CZ/AAI" "TEST-060: the URL's own casing must never be substituted for the configured destination in any gh call"
  assert_payload_not_contains "$out" "--repo GoodWind-CZ/AAI" "TEST-060: the URL's own casing must never be substituted for the configured destination in the printed output"
  # F-2 remediation (validation round 3 survivor): the case-differing fixture
  # above proves the destination comparison is case-INSENSITIVE (an exact
  # match once lower-cased); it does not prove the match is still EXACT and
  # not a PREFIX match. This second fixture targets that: goodwind-cz/aai-evil
  # STARTS WITH the configured destination goodwind-cz/aai, so a weakened
  # `!ownerRepo.startsWith(destination)` check would wrongly certify it while
  # `!==` (after lower-casing) refuses it. Distinct from TEST-053's
  # attacker/repo fixture, which shares no prefix with the destination at all
  # and so cannot distinguish exact-match from prefix-match refusal. Re-seed
  # so the same fingerprint can publish a second time in this fixture.
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="https://github.com/goodwind-cz/aai-evil/issues/9"
  reset_calls; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-060: the issue is already filed, so publish must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  out="$(cat "$TEST_DIR/out")"
  assert_payload_not_contains "$out" "aai-evil" "TEST-060: an owner/repo that merely STARTS WITH the configured destination must never be printed as the filed issue -- the destination match must be EXACT equality, not startsWith"
  assert_payload_contains "$out" "the reported URL does not match the configured destination and was not printed" "TEST-060: the refusal must name the destination-match reason specifically (not a generic/host reason), so a prefix-match weakening cannot pass by reddening the wrong check"
  log_pass "a case-differing certified URL still prints, with the command naming the configured destination casing (TEST-060)"
}

# --- TEST-061 (Spec-AC-01, validation round 3 V-M4): the printed URL is the -
# CERTIFIED, TRIMMED match, never the raw stdout line -- trailing whitespace
# after an otherwise-legitimate line must not survive into what is printed --
test_061_certified_url_is_trimmed_not_raw() {
  log_info "Test: the printed URL is the trimmed, certified match -- no trailing whitespace survives (TEST-061)..."
  seed_single_candidate
  CREATE_STDOUT_OVERRIDE="https://github.com/goodwind-cz/aai/issues/4271   "
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-061: the issue is already filed, so publish must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_not_contains "$out" "4271   " "TEST-061: trailing whitespace after the certified URL must never survive into the printed line"
  # next line re-pinned by spec-friction-issues-arrive-without-a-description:
  # the record now carries a certified description, which the engine posts.
  assert_payload_contains "$out" "https://github.com/goodwind-cz/aai/issues/4271
the certified description was posted as a comment" "TEST-061: the printed URL must be immediately followed by the next followup line with nothing else between -- proves the CERTIFIED trimmed value is printed, not the raw stdout line"
  log_pass "the printed URL is the trimmed, certified match, never the raw stdout line (TEST-061)"
}

# --- TEST-062 (Spec-AC-02, remediation of NB-1): a genuinely EMPTY create ---
# stdout (some gh configurations print nothing on success) can only reach the
# POST-LOOP `unparseable` return in parseIssueUrl() -- TEST-037's fixture is a
# non-empty line that fails to MATCH the URL shape, which hits the IN-LOOP
# return instead and never exercises the post-loop path at all. Before the
# CREATE_STDOUT_EMPTY knob existed, an empty CREATE_STDOUT_OVERRIDE was
# indistinguishable from "unset" under `[ -n ]` and silently fell through to
# the stub's default URL, so the post-loop return had no reachable fixture and
# no mutation control (kills mutation M-A: replacing that return with a
# fabricated `certified: true` URL, which left TEST-001..TEST-061 all green).
test_062_empty_create_stdout_degrades() {
  log_info "Test: genuinely empty create stdout hits the post-loop unparseable return and degrades with the exact NOTE (TEST-062)..."
  seed_single_candidate
  CREATE_STDOUT_EMPTY=1
  reset_calls; local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_EMPTY=0
  [ "$code" = "0" ] || log_fail "TEST-062: must still exit 0 when create's stdout is genuinely empty (err=$(cat "$TEST_DIR/err"))"
  local out; out="$(cat "$TEST_DIR/out")"
  # The specific reason text, not merely the substring "NOTE" or the URL's
  # absence -- a mutation that fabricates a certified URL would drop this
  # exact sentence entirely, which a bare "URL not printed" check would miss.
  assert_payload_contains "$out" "NOTE: could not read the issue number from gh's output -- fill in <issue-number> below by hand." "TEST-062: the exact unparseable-NOTE sentence must appear"
  assert_payload_contains "$out" "gh issue comment <issue-number> --repo goodwind-cz/aai --body-file <file>" "TEST-062: the printed command must fall back to the literal placeholder and still name the configured destination"
  assert_payload_not_contains "$out" "https://github.com/goodwind-cz/aai/issues/" "TEST-062: no fabricated or default certified URL may be printed when gh's create stdout was genuinely empty"
  log_pass "genuinely empty create stdout hits the post-loop return and degrades with the exact NOTE text (TEST-062)"
}

# --- TEST-063 (Spec-AC-08, Amendment 6 remediation of PR review F1) ----------
# `runGh`'s single execFileSync call relied on Node's 1 MiB default maxBuffer;
# a gh stderr sized past that threw (ENOBUFS-shaped) before e.status/e.stderr
# could ever be read as real values, so the refusal degraded to a generic
# "exit status unknown" -- destroying the exact diagnosis this whole scope
# exists to provide. This fixture pads well past the OLD 1 MiB default (and
# stays well under the new 64 MiB maxBuffer) and proves the refusal still
# names the real exit status and the certified opening text of the first
# stderr line.
test_063_large_stderr_does_not_lose_exit_status() {
  log_info "Test: a stderr sized past the old 1 MiB execFileSync default still names the exit status (TEST-063)..."
  seed_single_candidate
  local marker="TEST-063 dedup probe padded past the default execFileSync buffer"
  local big="$TEST_DIR/big_search_stderr.txt"
  # The marker sits alone on the FIRST line (what runGh's stderrFirst reads,
  # and what the redactor certifies) so the assertion below is on clean text,
  # never redactor-suppressed. The padding -- 2,000,000 'a' bytes, comfortably
  # past the OLD 1 MiB execFileSync default (1,048,576 bytes) and comfortably
  # under the NEW 64 MiB maxBuffer -- lives on a SECOND line: it is what makes
  # the TOTAL buffered stderr exceed the old limit (execFileSync buffers the
  # whole stream, not just the first line), without ever becoming the "first
  # non-empty line" the engine reads.
  printf '%s\n' "$marker" > "$big"
  head -c 2000000 /dev/zero | tr '\0' 'a' >> "$big"
  SEARCH_FAIL=1; SEARCH_STDERR_FILE="$big"
  reset_calls; local code
  code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  SEARCH_FAIL=0; SEARCH_STDERR_FILE=""
  [ "$code" != "0" ] || log_fail "TEST-063: an exit-1 search with oversized stderr must still fail the publish"
  [ "$(creates)" = "0" ] || log_fail "TEST-063: must not create when the search failed (made $(creates))"
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "exit 1" "TEST-063: the refusal must still name the real exit status, not degrade past a thrown execFileSync"
  assert_payload_not_contains "$err" "exit status unknown" "TEST-063: an oversized stderr must never fall back to the generic exit-status-unknown refusal"
  assert_payload_contains "$err" "$marker" "TEST-063: the refusal must still carry the certified opening text of the first stderr line"
  log_pass "a stderr sized past the old 1 MiB execFileSync default still names the exit status and a certified line (TEST-063)"
}

# --- TEST-064 (Spec-AC-11): harness in the payload ---------------------------
test_064_harness_in_payload() {
  log_info "Test: harness in the payload — a spool line with harness codex renders it on the facts line; an off-set value and an absent key both render unknown (TEST-064)..."
  local draft="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"

  # (a) harness codex -> renders on the facts line beside os_family.
  # The spool line is produced by a REAL `aai-friction.mjs record` call, not a
  # hand-written heredoc (Seams preamble: "Two unit tests that mock the
  # boundary would test the mock"; validation round 2 NON-BLOCKING-1). Only
  # os_family/aai_pin/node_major/fingerprint are DERIVED by the real CLI, so
  # they are read back from its own output rather than assumed.
  cat > "$TEST_DIR/rec064.json" <<'JSON'
{"schema_version":2,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","expected_behavior":"the marker validates","observed_behavior":"the marker was accepted as prose","impact":"high"}
JSON
  rm -f "$TEST_DIR/friction/observations.jsonl"
  local rec_code=0
  AAI_HARNESS=codex AAI_FRICTION_SPOOL_DIR="$TEST_DIR/friction" \
    node "$FRICTION_SCRIPT" record --input "$TEST_DIR/rec064.json" \
    > "$TEST_DIR/rec064.out" 2> "$TEST_DIR/rec064.err" || rec_code=$?
  [ "$rec_code" = "0" ] || log_fail "(a) real record call must exit 0: $(cat "$TEST_DIR/rec064.err")"
  local real_os real_fp draft_a
  real_os="$(node -e 'const l=require("fs").readFileSync(process.argv[1],"utf8").trim();process.stdout.write(JSON.parse(l).os_family)' "$TEST_DIR/friction/observations.jsonl")"
  real_fp="$(node -e 'const l=require("fs").readFileSync(process.argv[1],"utf8").trim();process.stdout.write(JSON.parse(l).fingerprint)' "$TEST_DIR/friction/observations.jsonl")"
  draft_a="$TEST_DIR/friction/pending-issues/$(printf '%s' "$real_fp" | tr -c 'A-Za-z0-9' '_').md"
  cat > "$TEST_DIR/friction/triage-report.json" <<JSON
{"clusters":[{"fingerprint":"$real_fp","failure_class":"contract_violation","recurrence":2,"score":9,"decision":"review_candidate","auto_publishable":false}]}
JSON
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl" "$draft_a"
  local code; code="$(RUN)"
  [ "$code" = "0" ] || log_fail "(a) plain run must exit 0: $(cat "$TEST_DIR/err")"
  [ -f "$draft_a" ] || log_fail "(a) a draft must be written"
  grep -qE 'harness: codex' "$draft_a" || log_fail "(a) the facts line must render harness: codex: $(cat "$draft_a")"
  grep -qE "os_family: $real_os" "$draft_a" || log_fail "(a) harness must render beside the real record-derived os_family ($real_os) on the same facts line: $(cat "$draft_a")"

  # (b) an off-set harness value -> renders unknown (closed-set sanitizer).
  # triage-report.json must be rewritten back to the static fingerprint here:
  # arm (a) above left it pointing at the real record's own computed
  # fingerprint, which does not match this arm's fixture fingerprint.
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"harness":"not-a-real-harness","skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high"}
JSONL
  cat > "$TEST_DIR/friction/triage-report.json" <<'JSON'
{"clusters":[{"fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","failure_class":"contract_violation","recurrence":2,"score":9,"decision":"review_candidate","auto_publishable":false}]}
JSON
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl" "$draft"
  code="$(RUN)"
  [ "$code" = "0" ] || log_fail "(b) plain run must exit 0: $(cat "$TEST_DIR/err")"
  grep -qE 'harness: unknown' "$draft" || log_fail "(b) an off-set harness value must render unknown: $(cat "$draft")"

  # (c) no harness key at all (legacy spool line) -> renders unknown.
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high"}
JSONL
  rm -f "$TEST_DIR/friction/upsert-ledger.jsonl" "$draft"
  code="$(RUN)"
  [ "$code" = "0" ] || log_fail "(c) plain run must exit 0: $(cat "$TEST_DIR/err")"
  grep -qE 'harness: unknown' "$draft" || log_fail "(c) a legacy line with no harness key must render unknown: $(cat "$draft")"

  log_pass "harness renders on the facts line; off-set and absent both degrade to unknown (TEST-064)"
}

# --- TEST-652 (Spec-AC-01): the delivered harness field on the issue facts
# line closes on its existing pin (TEST-064), proven to redden under
# mutation, never on a reading of the source. Wraps test_064_harness_in_payload
# rather than duplicating its fixture -- running the real pin IS the proof.
# The inner call runs in a command substitution (a real subshell), so its own
# log_fail (which calls exit 1) only ends that subshell; this wrapper
# re-raises with its OWN TEST-652 id, because mutation-run.mjs attributes a
# redden by finding that literal id in a FAIL line, and the wrapped pin's
# failure only ever says TEST-064. ------------------------------------------
test_652_harness_payload_pin_still_bites() {
  log_info "TEST-652: replaying the existing payload harness pin (test_064_harness_in_payload / TEST-064) under mutation -- the harness field on the issue facts line closes on this proof, not a reading..."
  local out rc=0
  out="$(test_064_harness_in_payload 2>&1)" || rc=$?
  [ "$rc" -eq 0 ] || \
    log_fail "TEST-652: the existing payload harness pin (test_064_harness_in_payload) failed under mutation:"$'\n'"$out"
  log_pass "TEST-652 the existing payload harness pin still bites under mutation"
}

# --- TEST-660 (Spec-AC-06): a certified prose summary + a certified URL -----
# issues exactly ONE additional mutating `gh issue comment` call, argv pinned -
test_660_certified_prose_is_commented() {
  log_info "Test: a certified-prose publish issues exactly two mutating calls, create then comment, both pinned (TEST-660)..."
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"the gate threw on a missing transition"}
JSONL
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$code" = "0" ] || log_fail "TEST-660: a successful certified-prose publish must exit 0 (err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-660: the issue create must happen exactly once (made $(creates))"
  [ "$(comments)" = "1" ] || log_fail "TEST-660: the comment call must happen exactly once (made $(comments), err=$(cat "$TEST_DIR/err"))"
  # GH_CALLS also records the non-mutating auth/search preflight, so the
  # ORDER of the two MUTATING calls is proven by their own line numbers, not
  # by absolute line 1/2 of the whole recording.
  local create_ln comment_ln
  create_ln="$(grep -n '^issue create' "$GH_CALLS" | cut -d: -f1 | qhead -1)"
  comment_ln="$(grep -n '^issue comment' "$GH_CALLS" | cut -d: -f1 | qhead -1)"
  [ -n "$create_ln" ] && [ -n "$comment_ln" ] || log_fail "TEST-660: both an issue create and an issue comment call must be recorded (calls: $(cat "$GH_CALLS"))"
  [ "$create_ln" -lt "$comment_ln" ] || log_fail "TEST-660: issue create must precede issue comment (create at line $create_ln, comment at line $comment_ln)"
  local second; second="$(grep '^issue comment' "$GH_CALLS" | qhead -1)"
  case "$second" in "issue comment 4271 --repo goodwind-cz/aai --body the gate threw on a missing transition") ;; \
    *) log_fail "TEST-660: the comment argv must be issue comment <parsed-number> --repo <destination> --body <certified prose>, got: $second" ;; esac
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "https://github.com/goodwind-cz/aai/issues/4271" "TEST-660: stdout must still carry the filed issue URL"
  log_pass "certified prose is commented exactly once, argv pinned (TEST-660)"
}

# --- TEST-661 (Spec-AC-06): (a) a prose-free record only PRINTS the comment -
# command; (b) a comment call that FAILS still leaves the issue filed and the -
# ledger written, names the real exit status, and exits non-zero -----------
test_661_prose_free_and_failed_comment() {
  log_info "Test: a prose-free record is refused (no file, no comment, exit 2); a failed comment leaves the issue filed and named (TEST-661)..."

  # (a) prose-free: no summary field at all. Re-pinned by
  # spec-friction-issues-arrive-without-a-description Spec-AC-01: it used to
  # file one issue and print the comment command; it now refuses before any
  # gh call (creates=0, comments=0, exit 2, the missing field named).
  seed_prose_free_candidate
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$code" = "2" ] || log_fail "TEST-661 (a): a prose-free publish must exit 2 (got $code, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "0" ] || log_fail "TEST-661 (a): a prose-free record must not be filed (made $(creates))"
  [ "$(comments)" = "0" ] || log_fail "TEST-661 (a): a prose-free record must never trigger a comment call (made $(comments))"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-661 (a): the refusal must happen before any gh call (calls=$(cat "$GH_CALLS"))"
  assert_payload_contains "$(cat "$TEST_DIR/err")" "no description" "TEST-661 (a): the refusal must name the missing description"

  # (b) certified prose present, but the comment call itself fails.
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"the transmit pass certified this text"}
JSONL
  reset_calls
  COMMENT_FAIL=1; COMMENT_FAIL_CODE=7; COMMENT_STDERR="comment endpoint exploded"
  code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  COMMENT_FAIL=0; COMMENT_FAIL_CODE=1; COMMENT_STDERR=""
  [ "$code" != "0" ] || log_fail "TEST-661 (b): a failed comment call must exit non-zero"
  [ "$(creates)" = "1" ] || log_fail "TEST-661 (b): the issue must remain FILED even though the comment failed (made $(creates))"
  [ "$(comments)" = "1" ] || log_fail "TEST-661 (b): the comment call must actually have been attempted (made $(comments))"
  local led; led="$(cat "$TEST_DIR/friction/upsert-ledger.jsonl" 2>/dev/null)"
  case "$led" in *'"fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"'*) ;; \
    *) log_fail "TEST-661 (b): the ledger entry must still be written when the comment fails: $led" ;; esac
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "exit 7" "TEST-661 (b): the refusal must name the comment call's real exit status"
  assert_payload_contains "$err" "comment endpoint exploded" "TEST-661 (b): the refusal must name the certified stderr detail"
  log_pass "a prose-free record is refused before any gh call; a failed comment leaves the issue filed and is named (TEST-661)"
}

# --- TEST-662 (Spec-AC-06): an uncertified URL (foreign host, or garbled ----
# stdout) never triggers the comment call even when certified prose exists --
test_662_uncertified_url_never_commented() {
  log_info "Test: a foreign-host URL and a garbled create stdout each keep the existing manual NOTE and issue no comment call (TEST-662)..."

  # (a) shape-matching but foreign-host URL: parseIssueUrl can extract a raw
  # number (parsed.rawNumber) but MUST NOT certify it.
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"certified prose that must never be sent to an uncertified URL"}
JSONL
  CREATE_STDOUT_OVERRIDE="https://evil.example.com/goodwind-cz/aai/issues/4271"
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-662 (a): a foreign-host create must still degrade to exit 0 (err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-662 (a): the issue must still be filed (made $(creates))"
  [ "$(comments)" = "0" ] || log_fail "TEST-662 (a): an uncertified foreign-host URL must never trigger a comment call (made $(comments))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "NOTE" "TEST-662 (a): stdout must still carry the existing manual NOTE"

  # (b) garbled create stdout: no URL shape at all, so parseIssueUrl returns
  # 'unparseable' with no number of any kind.
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"certified prose that must never be sent when the URL is unparseable"}
JSONL
  CREATE_STDOUT_OVERRIDE="not-a-github-url-marker-XYZ"
  reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  CREATE_STDOUT_OVERRIDE=""
  [ "$code" = "0" ] || log_fail "TEST-662 (b): a garbled create stdout must still degrade to exit 0 (err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-662 (b): the issue must still be filed (made $(creates))"
  [ "$(comments)" = "0" ] || log_fail "TEST-662 (b): an unparseable create stdout must never trigger a comment call (made $(comments))"
  out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "NOTE" "TEST-662 (b): stdout must still carry the existing manual NOTE"
  log_pass "an uncertified URL, shape-matched or garbled, never triggers a comment call (TEST-662)"
}

# --- TEST-663 (Spec-AC-07): existingLabels' runGh result names the real ------
# refusal — exit status and certified stderr detail — the issue still files --
test_663_label_refusal_names_status() {
  log_info "Test: a failing label list names its real exit status and stderr detail; the issue still files unlabelled (TEST-663)..."
  seed_single_candidate
  LABEL_LIST_FAIL=1; LABEL_LIST_FAIL_CODE=4; LABEL_LIST_STDERR="label endpoint refused"
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  LABEL_LIST_FAIL=0; LABEL_LIST_FAIL_CODE=1; LABEL_LIST_STDERR=""
  [ "$code" = "0" ] || log_fail "TEST-663: a failing label read must not block the write (err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-663: the issue must still be filed, unlabelled, when the label read fails (made $(creates))"
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "exit 4" "TEST-663: the refusal must name the real exit status"
  assert_payload_contains "$err" "label endpoint refused" "TEST-663: the refusal must name the certified stderr detail"
  local line; line="$(grep '^issue create' "$GH_CALLS" | qhead -1)"
  case "$line" in *"--label"*) log_fail "TEST-663: the filed issue must carry no label when the label read failed: $line" ;; esac
  log_pass "a failing label read names its exit status and stderr detail; issue still filed unlabelled (TEST-663)"
}

# --- TEST-664 (Spec-AC-07): a dedup search exiting 0 with unparseable stdout -
# refuses as a PARSE failure (never "exit 0"); a real process failure still --
# names its own exit status --------------------------------------------------
test_664_parse_failure_is_not_exit_zero() {
  log_info "Test: a parse failure never prints exit 0; a real process failure still names its status (TEST-664)..."

  # (a) gh exits 0 but the stdout is not the expected JSON shape.
  seed_single_candidate
  printf 'not-json-at-all' > "$TEST_DIR/garbled-search.json"
  SEARCH_RESULT="$TEST_DIR/garbled-search.json"
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  SEARCH_RESULT="$TEST_DIR/empty.json"
  [ "$code" != "0" ] || log_fail "TEST-664 (a): an unparseable dedup search must refuse the publish"
  [ "$(creates)" = "0" ] || log_fail "TEST-664 (a): must not create when the dedup search could not be parsed (made $(creates))"
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_not_contains "$err" "exit 0" "TEST-664 (a): a parse failure must never print exit 0: $err"
  assert_payload_contains "$err" "parse failure" "TEST-664 (a): the refusal must name the parse failure"

  # (b) a genuine process failure (gh exits 4) still names its real status.
  seed_single_candidate
  SEARCH_FAIL=1; SEARCH_FAIL_CODE=4; SEARCH_STDERR="dedup probe exploded again"
  reset_calls
  code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  SEARCH_FAIL=0; SEARCH_FAIL_CODE=1; SEARCH_STDERR=""
  [ "$code" != "0" ] || log_fail "TEST-664 (b): a real process failure must still refuse the publish"
  [ "$(creates)" = "0" ] || log_fail "TEST-664 (b): must not create when the dedup search process failed (made $(creates))"
  err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "exit 4" "TEST-664 (b): a real process failure must still name its real exit status"
  log_pass "a parse failure never claims exit 0; a real process failure still names its status (TEST-664)"
}

test_009_profiles() {
  log_info "Test: layer-profiles is a declared companion (TEST-009)..."
  assert_companions aai-feedback-upsert aai-layer-profiles || log_fail "TEST-009 (plan row TEST-014): aai-layer-profiles must be selected with aai-feedback-upsert"
  log_pass "layer-profiles is selected with this suite; it classifies the new .aai files in its own run (TEST-009)"
}

# --- TEST-404 (Spec-AC-28): nesting wrapper names a file + line count, and
# preserves more than the nested failure's first line -----------------------
test_404_nested_failure_names_file_with_linecount() {
  log_info "Test: nested_suite_fail writes the full nested output to a named file with its line count (TEST-404)..."
  # A synthetic nested failure whose FAIL line is the LAST line of the
  # output (the real shape: the nested suite's own log_fail exits
  # immediately) — this is exactly the case where the OLD `grep -A40 "FAIL"`
  # rendering degenerated to one line, since there is nothing AFTER it.
  local payload
  payload="$(printf 'INFO: step one\nPASS: step one ok\nINFO: step two\nPASS: step two ok\nINFO: step three\nFAIL: the real cause of the failure')"
  local msg rc
  set +e
  msg="$(nested_suite_fail "probe label" "$payload" "1" 2>&1)"; rc=$?
  set -e
  [ "$rc" -ne 0 ] || log_fail "TEST-404: nested_suite_fail must exit non-zero"

  local nfile
  nfile="$(printf '%s\n' "$msg" | grep -oE "$TEST_DIR/nested-[^ ]*\.log" | qhead -1)"
  [ -n "$nfile" ] || log_fail "TEST-404: message must name the nested-output file, got: $msg"
  [ -f "$nfile" ] || log_fail "TEST-404: named file must actually exist: $nfile"

  local file_lines stated_n
  file_lines="$(wc -l < "$nfile" | tr -d ' ')"
  stated_n="$(printf '%s\n' "$msg" | grep -oE '\([0-9]+ lines\)' | grep -oE '[0-9]+' | qhead -1)"
  [ -n "$stated_n" ] || log_fail "TEST-404: message must state the file's line count, got: $msg"
  [ "$stated_n" = "$file_lines" ] || log_fail "TEST-404: stated line count ($stated_n) must match the file's actual line count ($file_lines)"

  # The file preserves the WHOLE nested payload, not just its first line.
  grep -qF "step one ok" "$nfile" || log_fail "TEST-404: nested file lost early context lines: $(cat "$nfile")"
  grep -qF "the real cause of the failure" "$nfile" || log_fail "TEST-404: nested file lost the actual FAIL line"

  # The framework's own whole-log FAIL/ERROR/not-ok/✗ extraction, applied to
  # the wrapper's OWN message (what actually lands in the outer suite's
  # log_file), must now see MORE than one matching line — the residual this
  # AC exists to close.
  local matched
  matched="$(printf '%s\n' "$msg" | grep -cE '(^|[[:space:]])(FAIL|ERROR|not ok|✗)' || true)"
  [ "$matched" -gt 1 ] || log_fail "TEST-404: framework-style extraction over the wrapper's message must show more than one line, got $matched: $msg"

  log_pass "nesting wrapper names a file + line count and survives whole-log extraction (TEST-404, Spec-AC-28)"
}

# ============================================================================
# spec-friction-issues-arrive-without-a-description (TEST-1301..1305, 1311,
# 1312): a friction issue carries a certified human-written description or is
# NOT filed. Every refusal below is an ABSENCE (no gh call), so each test
# carries a POSITIVE CONTROL in the same function (LEARNED 2026-09-05
# fu-learned-positive-control-for-absence) and the stub stays deny-by-default.
# ============================================================================

# A spool line with NO summary at all -- the prose-free record every automatic
# capture point produces. Shared by the refusal arms below so the shape is
# written once.
seed_prose_free_candidate() {
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high"}
JSONL
}

# --- TEST-1301 (Spec-AC-01): a description-less record is refused BEFORE any -
# gh call -- not after auth, not after the dedup search, not after the label -
# read. The stub's whole recording must be EMPTY, and the same fixture plus --
# --description must file exactly once (positive control). --------------------
test_1301_publish_refuses_without_description() {
  log_info "Test: publish of a description-less record refuses with zero gh calls; the same fixture plus --description files once (TEST-1301)..."
  seed_prose_free_candidate
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$code" = "2" ] || log_fail "TEST-1301: a description-less publish must exit 2 (got $code, err=$(cat "$TEST_DIR/err"), calls=$(cat "$GH_CALLS"))"
  local err; err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "refusing to file v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" "TEST-1301: the refusal must name the fingerprint it refused"
  assert_payload_contains "$err" "no description" "TEST-1301: the refusal must name the missing field"
  assert_payload_contains "$err" "--description" "TEST-1301: the refusal must name the --description flag that supplies it"
  # ABSENCE: the recording is EMPTY -- no auth status, no search, no label
  # list, no create. `-s` is "exists and is non-empty"; reset_calls truncated it.
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-1301: the refusal must happen BEFORE any gh call; recorded: $(cat "$GH_CALLS")"
  [ "$(creates)" = "0" ] || log_fail "TEST-1301: a description-less publish must never create (made $(creates))"
  # POSITIVE CONTROL: the identical fixture, plus a one-line description, files
  # exactly once -- proving the refusal arm above is reachable, not a dead stub.
  printf 'expected the gate to refuse; observed it passed on a clean tree\n' > "$TEST_DIR/desc1301.txt"
  reset_calls
  code="$(RUN "$TEST_DIR/fblab.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm --description "$TEST_DIR/desc1301.txt")"
  [ "$code" = "0" ] || log_fail "TEST-1301 POSITIVE CONTROL: the same fixture plus --description must file (exit $code, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-1301 POSITIVE CONTROL: exactly one issue create expected (made $(creates))"
  log_pass "a description-less publish refuses with an empty gh call log; --description makes the same fixture file once (TEST-1301)"
}

# --- TEST-1302 (Spec-AC-02): prepare marks a description-less cluster --------
# blocked_no_description and offers it NO --publish line; a summary-carrying --
# cluster is offered the runnable command as today. --------------------------
test_1302_prepare_blocks_without_description() {
  log_info "Test: prepare marks a description-less cluster blocked_no_description and offers no --publish; a summary-carrying one is offered (TEST-1302)..."
  local draft="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"
  seed_prose_free_candidate
  rm -f "$draft"
  reset_calls; local code; code="$(RUN "$TEST_DIR/fblab.yaml")"
  [ "$code" = "0" ] || log_fail "TEST-1302: prepare must still exit 0 (err=$(cat "$TEST_DIR/err"))"
  [ -f "$draft" ] || log_fail "TEST-1302: a draft must still be written for a blocked cluster (so the operator can read what is missing)"
  grep -qF "status: blocked_no_description" "$draft" || log_fail "TEST-1302: the draft header must read status: blocked_no_description ($(head -3 "$draft"))"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "blocked_no_description" "TEST-1302: stdout must carry the blocked status"
  assert_payload_contains "$out" "not offered: no description" "TEST-1302: stdout must say why the cluster is not offered"
  assert_payload_contains "$out" "--description" "TEST-1302: stdout must name the --description flag that unblocks it"
  assert_payload_not_contains "$out" "--publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" "TEST-1302: a description-less cluster must NOT be offered a --publish line the tool would refuse"
  [ "$(creates)" = "0" ] || log_fail "TEST-1302: prepare must never create (made $(creates))"
  # POSITIVE CONTROL: the summary-carrying fixture is offered the runnable line.
  seed_single_candidate
  rm -f "$draft"
  reset_calls; RUN "$TEST_DIR/fblab.yaml" >/dev/null
  out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "--publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm" "TEST-1302 POSITIVE CONTROL: a summary-carrying cluster must be offered the runnable publish command"
  grep -qF "status: new" "$draft" || log_fail "TEST-1302 POSITIVE CONTROL: the summary-carrying draft must read status: new ($(head -3 "$draft"))"
  log_pass "prepare blocks a description-less cluster by name and offers a summary-carrying one (TEST-1302)"
}

# --- TEST-1303 (Spec-AC-03): the --description file becomes the leading -----
# blockquote of the FILED body (lines joined by one space), takes precedence --
# over the spool summary, never reads the draft, and misuse of the flag exits -
# 2 naming the flag or the path. ----------------------------------------------
test_1303_description_file_becomes_blockquote() {
  log_info "Test: a two-line --description file renders as the leading blockquote in the recorded create argv; flag misuse exits 2 (TEST-1303)..."
  seed_single_candidate
  printf 'expected the gate to refuse\nobserved it passed\n' > "$TEST_DIR/desc1303.txt"
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm --description "$TEST_DIR/desc1303.txt")"
  [ "$code" = "0" ] || log_fail "TEST-1303: a publish with a clean --description must file (exit $code, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-1303: exactly one create expected (made $(creates))"
  local line; line="$(grep '^issue create' "$GH_CALLS" | qhead -1)"
  # The stub records the body with newlines collapsed to spaces, so the leading
  # "\n> text\n\n- failure_class" renders as " > text  - failure_class".
  case "$line" in
    *" > expected the gate to refuse observed it passed "*"- failure_class: contract_violation"*"aai-friction:v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"*) ;;
    *) log_fail "TEST-1303: the recorded --body must begin with the joined blockquote, then the facts, then the marker: $line" ;;
  esac
  # precedence: the fixture's own spool summary is NOT appended beside it
  assert_payload_not_contains "$line" "$SEED_SUMMARY" "TEST-1303: --description must take precedence over the spool summary, which must not be appended"
  # CRLF file: \r stripped by the join
  printf 'expected the gate to refuse\r\nobserved it passed\r\n' > "$TEST_DIR/desc1303crlf.txt"
  seed_single_candidate; reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm --description "$TEST_DIR/desc1303crlf.txt")"
  [ "$code" = "0" ] || log_fail "TEST-1303 (CRLF): must file (exit $code, err=$(cat "$TEST_DIR/err"))"
  line="$(grep '^issue create' "$GH_CALLS" | qhead -1)"
  case "$line" in *" > expected the gate to refuse observed it passed "*) ;; *) log_fail "TEST-1303 (CRLF): a CRLF description must join identically: $line" ;; esac
  # --description without --publish: usage error naming the flag, no gh call
  reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --description "$TEST_DIR/desc1303.txt")"
  [ "$code" = "2" ] || log_fail "TEST-1303: --description without --publish must exit 2 (got $code)"
  assert_payload_contains "$(cat "$TEST_DIR/err")" "--description" "TEST-1303: the usage error must name the flag"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-1303: a usage error must make no gh call: $(cat "$GH_CALLS")"
  # an unreadable path: exit 2 naming the path, no gh call
  seed_single_candidate; reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm --description "$TEST_DIR/does-not-exist-1303.txt")"
  [ "$code" = "2" ] || log_fail "TEST-1303: an unreadable --description path must exit 2 (got $code, err=$(cat "$TEST_DIR/err"))"
  assert_payload_contains "$(cat "$TEST_DIR/err")" "does-not-exist-1303.txt" "TEST-1303: the refusal must name the unreadable path"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-1303: an unreadable path must be refused before any gh call: $(cat "$GH_CALLS")"
  # SPEC-0176 D5 stays intact: the draft is never read by the publish path.
  # TEST-040 is re-run here in a subshell (its own log_fail exits only that
  # subshell) and re-raised under this id.
  local out rc=0
  out="$(test_040_poisoned_draft_does_not_change_filed_argv 2>&1)" || rc=$?
  [ "$rc" -eq 0 ] || log_fail "TEST-1303: TEST-040's poisoned-draft invariance must stay green under the new description path:"$'\n'"$out"
  log_pass "the --description file is the leading blockquote of the filed body; precedence, CRLF, usage and unreadable-path arms hold; TEST-040 unchanged (TEST-1303)"
}

# --- TEST-1304 (Spec-AC-04): a description the redactor refuses is refused ---
# naming the class, with zero gh calls; a poisoned spool summary with no -------
# --description refuses per Spec-AC-01 (it used to file prose-free). ----------
test_1304_poisoned_description_refused() {
  log_info "Test: a redactor-refused --description is refused naming the class with zero gh calls; a poisoned spool summary no longer files prose-free (TEST-1304)..."
  local code err
  # (a) unsafe_char: an absolute path
  seed_single_candidate
  printf '/Users/ales/.ssh/id_rsa\n' > "$TEST_DIR/desc1304a.txt"
  reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm --description "$TEST_DIR/desc1304a.txt")"
  [ "$code" = "2" ] || log_fail "TEST-1304 (a): a path-carrying description must exit 2 (got $code, calls=$(cat "$GH_CALLS"))"
  err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "refused by the redactor" "TEST-1304 (a): the refusal must say the redactor refused it"
  assert_payload_contains "$err" "unsafe_char" "TEST-1304 (a): the refusal must name the redactor's reason class"
  assert_payload_not_contains "$err" "id_rsa" "TEST-1304 (a): the refused text itself must never be echoed"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-1304 (a): a refused description must make no gh call: $(cat "$GH_CALLS")"
  # (b) secret_aws: an AWS key shape (charset-clean, caught by the deny-list)
  seed_single_candidate
  printf 'leaked AKIAABCDEFGHIJKLMNOP in the log\n' > "$TEST_DIR/desc1304b.txt"
  reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm --description "$TEST_DIR/desc1304b.txt")"
  [ "$code" = "2" ] || log_fail "TEST-1304 (b): a secret-shaped description must exit 2 (got $code, calls=$(cat "$GH_CALLS"))"
  err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "refused by the redactor" "TEST-1304 (b): the refusal must say the redactor refused it"
  assert_payload_contains "$err" "secret_aws" "TEST-1304 (b): the refusal must name secret_aws"
  assert_payload_not_contains "$err" "AKIAABCDEFGHIJKLMNOP" "TEST-1304 (b): the secret must never be echoed"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-1304 (b): a refused description must make no gh call: $(cat "$GH_CALLS")"
  # (c) a poisoned SPOOL summary and no --description: refuses per Spec-AC-01
  # (the record carries no CERTIFIED summary) -- it used to file prose-free.
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","summary":"leaked AKIAABCDEFGHIJKLMNOP in the log"}
JSONL
  reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$code" = "2" ] || log_fail "TEST-1304 (c): a poisoned spool summary with no --description must refuse (exit $code, calls=$(cat "$GH_CALLS"))"
  [ "$(creates)" = "0" ] || log_fail "TEST-1304 (c): must never file prose-free (made $(creates))"
  err="$(cat "$TEST_DIR/err")"
  assert_payload_contains "$err" "no description" "TEST-1304 (c): the refusal must be the Spec-AC-01 no-description refusal"
  assert_payload_contains "$err" "secret_aws" "TEST-1304 (c): the refusal must still name why the spool summary did not certify"
  assert_payload_not_contains "$err" "AKIAABCDEFGHIJKLMNOP" "TEST-1304 (c): the secret must never be echoed"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-1304 (c): must refuse before any gh call: $(cat "$GH_CALLS")"
  # POSITIVE CONTROL: a clean description on the same fixture files once.
  seed_single_candidate
  printf 'expected the gate to refuse; observed it passed\n' > "$TEST_DIR/desc1304d.txt"
  reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm --description "$TEST_DIR/desc1304d.txt")"
  [ "$code" = "0" ] || log_fail "TEST-1304 POSITIVE CONTROL: a clean description must file (exit $code, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-1304 POSITIVE CONTROL: exactly one create expected (made $(creates))"
  log_pass "a redactor-refused description is refused by class with zero gh calls; a poisoned spool summary refuses; a clean one files (TEST-1304)"
}

# --- TEST-1305 (Spec-AC-05): representative() prefers a summary-carrying -----
# member, so a promoted record is never shadowed by a prose-free sibling with -
# higher signal. ---------------------------------------------------------------
test_1305_representative_prefers_summary() {
  log_info "Test: among one fingerprint's members, the summary-carrying one is the representative even with lower signal (TEST-1305)..."
  seed_single_candidate
  cat > "$TEST_DIR/friction/observations.jsonl" <<'JSONL'
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"high","confidence":"high","reproducible":true}
{"schema_version":2,"os_family":"macos","aai_pin":"unknown","node_major":22,"skill_id":"SKILL_TDD","skill_phase":"impl","failure_class":"contract_violation","fingerprint":"v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","impact":"low","summary":"the low signal member carries the only description"}
JSONL
  local draft="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"
  rm -f "$draft"
  reset_calls; RUN "$TEST_DIR/fb.yaml" >/dev/null
  grep -qF "> the low signal member carries the only description" "$draft" \
    || log_fail "TEST-1305: the prepared draft must carry member B's blockquote ($(cat "$draft"))"
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm)"
  [ "$code" = "0" ] || log_fail "TEST-1305: the publish must file without --description because member B carries a summary (exit $code, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-1305: exactly one create expected (made $(creates))"
  local line; line="$(grep '^issue create' "$GH_CALLS" | qhead -1)"
  case "$line" in *"> the low signal member carries the only description"*) ;; *) log_fail "TEST-1305: the FILED body must carry member B's text: $line" ;; esac
  log_pass "a summary-carrying member is the representative and its text is what is filed (TEST-1305)"
}

# --- TEST-1311 (Spec-AC-09): the spec's Disposition table pins the four live -
# issues with their states, each with a reason; the #339 close evidence file --
# is checked when present. The live close is an ORCHESTRATOR action (spec D4),
# so an absent evidence file is a NAMED skip of that arm only -- never log_skip
# (exit 42 voids the whole suite). ---------------------------------------------
test_1311_disposition_table_pinned() {
  log_info "Test: the Disposition table carries the four exact GitHub #NNN cells with reasons; #339 close evidence checked when present (TEST-1311)..."
  local spec="$PROJECT_ROOT/docs/specs/SPEC-0203-spec-friction-issues-arrive-without-a-description.md"
  [ -f "$spec" ] || log_fail "TEST-1311: spec missing: $spec"
  local table; table="$(awk '/^## Disposition of the live queue/{f=1;next} /^## /{f=0} f && /^\|/' "$spec")"
  local cell n
  for cell in "GitHub #338 - CLOSED by the owner 2026-09-30" "GitHub #339 - CLOSED by this scope" "GitHub #369 - OPEN" "GitHub #370 - OPEN"; do
    assert_payload_contains "$table" "| $cell |" "TEST-1311: the Disposition table must carry the exact cell '$cell'"
    # the reason cell (third column) of that row is non-empty
    local reason; reason="$(printf '%s\n' "$table" | awk -F'|' -v c="| $cell |" 'index($0, c) == 1 { r=$4; gsub(/^[ \t]+|[ \t]+$/, "", r); print r }')"
    [ -n "$reason" ] || log_fail "TEST-1311: the row for '$cell' must carry a non-empty reason cell"
  done
  n="$(printf '%s\n' "$table" | awk '/^\| GitHub #/ { c++ } END { print c+0 }')"
  [ "$n" = "4" ] || log_fail "TEST-1311: exactly four GitHub #NNN rows expected, found $n"
  # Consistency pin: the spec's PROSE nowhere states #339 as OPEN -- D4,
  # Spec-AC-09 and the table all say CLOSED by this scope. (The Mutation
  # cell's first match is D4's sentence, before the table; this pin is what
  # reddens it. The Test Plan section is excluded because that very cell
  # spells the mutant text.)
  local prose; prose="$(awk '/^## Test Plan/{f=1;next} /^## /{f=0} !f' "$spec")"
  assert_payload_not_contains "$prose" "#339 - OPEN" "TEST-1311: the spec must never describe #339 as OPEN"
  local ev="$PROJECT_ROOT/docs/ai/tdd/spec-friction-issues-arrive-without-a-description/issue-339-close.txt"
  if [ -f "$ev" ]; then
    local evtext; evtext="$(cat "$ev")"
    assert_payload_contains "$evtext" "CLOSED" "TEST-1311: the #339 close evidence must show state CLOSED"
    assert_payload_contains "$evtext" "spec-friction-issues-arrive-without-a-description" "TEST-1311: the #339 close comment must name this spec"
  else
    log_info "TEST-1311: evidence-file arm SKIPPED (named): $ev is absent -- the live close of #339 is an orchestrator action after the PR ceremony (spec D4); the table pins above still ran"
  fi
  log_pass "the Disposition table pins the four live issues with reasons; #339 nowhere OPEN (TEST-1311)"
}

# --- TEST-1312 (Spec-AC-10): the four prose surfaces and the CHANGELOG state -
# the new contract; the stale prose-free-after-filing sentence is gone; the ---
# summary cap reads 500; the prompt-diet suite stays green. --------------------
test_1312_surfaces_state_the_contract() {
  log_info "Test: --help, the prompt, USER_GUIDE and FRICTION_PROTOCOL state --description / no description; CHANGELOG heading; prompt-diet green (TEST-1312)..."
  local help prompt ug fp cl
  help="$(node "$SCRIPT" --help)" || log_fail "TEST-1312: --help must exit 0"
  prompt="$(cat "$PROJECT_ROOT/.aai/SKILL_FEEDBACK_UPSERT.prompt.md")"
  ug="$(awk '/^## Friction feedback loop \(RFC-0012\)/{f=1;next} /^## /{f=0} f' "$PROJECT_ROOT/docs/USER_GUIDE.md")"
  fp="$(cat "$PROJECT_ROOT/.aai/system/FRICTION_PROTOCOL.md")"
  cl="$(cat "$PROJECT_ROOT/CHANGELOG.md")"
  [ -n "$ug" ] || log_fail "TEST-1312: USER_GUIDE's 'Friction feedback loop (RFC-0012)' section not found"
  local name text
  for name in help prompt ug fp; do
    eval "text=\"\$$name\""
    assert_payload_contains "$text" "--description" "TEST-1312: $name must name --description"
    assert_payload_contains "$text" "no description" "TEST-1312: $name must state the no-description refusal"
  done
  # the stale contract sentence: "prose-free by design" paired with "after filing"
  for name in help prompt; do
    eval "text=\"\$$name\""
    case "$text" in
      *"prose-free by design"*"after filing"*|*"after filing"*"prose-free by design"*)
        log_fail "TEST-1312: $name still describes the record as prose-free by design with the description written after filing" ;;
    esac
  done
  # every mention of the flag in the prompt is spelled in full (one per line)
  local l
  while IFS= read -r l; do
    case "$l" in *"--descri"*) case "$l" in *"--description"*) ;; *) log_fail "TEST-1312: the prompt spells the flag incompletely: $l" ;; esac ;; esac
  done <<<"$prompt"
  assert_payload_contains "$fp" "<= 500" "TEST-1312: FRICTION_PROTOCOL must state the 500-character summary cap"
  assert_payload_not_contains "$fp" "<= 200" "TEST-1312: FRICTION_PROTOCOL must no longer state the 200-character cap"
  # The entry must BE in the CHANGELOG, not still be unreleased. A release
  # rolls '## [unreleased] — ' into '## [vYYYY.MM.DD] — ', so pinning the
  # unreleased state made this assertion survive only until the first cut
  # after this ride — and the v2026.10.02 cut is exactly where it broke. The
  # robust form is already this repo's convention (test-aai-doctor.sh:1188,
  # test-aai-win-fallback.sh:608 and :769 all accept either heading state);
  # this row simply did not follow it.
  local found=0
  while IFS= read -r l; do
    case "$l" in
      "## [unreleased] — fix: "*"--description"*) found=1 ;;
      "## [v"*"] — fix: "*"--description"*) found=1 ;;
    esac
  done <<<"$cl"
  [ "$found" = "1" ] || log_fail "TEST-1312: CHANGELOG carries no 'fix:' heading naming --description, unreleased or released"
  assert_companions aai-feedback-upsert aai-prompt-diet || log_fail "TEST-1312 (plan row TEST-014): aai-prompt-diet must be selected with aai-feedback-upsert"
  log_pass "the four surfaces and the CHANGELOG state the contract; stale sentence gone; cap 500; prompt-diet is a companion (TEST-1312)"
}

# ---------------------------------------------------------------------------
# CHANGE-0301 / spec-feedback-upsert-agent-drafted-description: the agent
# drafts the one-line description with --propose, the unchanged redactor
# certifies it, and the owner approves it with --publish <fp> --confirm
# --description <file>. Every case runs against the stub gh above.
# ---------------------------------------------------------------------------
FP7320="v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
PROPOSAL7320_LINE="expected the gate to refuse a dirty tree; observed it passed and the ride went on"
# The engine prints the path node's join() built, which collapses the `//` a
# trailing-slash TMPDIR leaves in $TEST_DIR, so the expected path does too.
proposal_path() { local p="$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.description.txt"; printf '%s' "$p" | tr -s '/'; }
draft_path() { printf '%s' "$TEST_DIR/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md"; }
# A prose-free candidate, its blocked draft written by a plain prepare, and the
# agent's two-line draft in a scratch file. No proposal file, a clean ledger.
seed_blocked_with_agent_draft() {
  seed_prose_free_candidate
  # earlier cases leave drafts for other fingerprints behind; start empty
  rm -rf "${TEST_DIR:?}/friction/pending-issues"
  reset_calls; RUN "$TEST_DIR/fb.yaml" >/dev/null
  printf 'expected the gate to refuse a dirty tree;\nobserved it passed and the ride went on\n' > "$TEST_DIR/agent-draft.txt"
  reset_calls
}
ledger_lines() { local n; n="$(grep -c "$1" "$TEST_DIR/friction/upsert-ledger.jsonl" 2>/dev/null)"; echo "${n:-0}"; }

# --- TEST-7320 (Spec-AC-01): --propose writes the certified proposal file ----
test_7320_propose_writes_certified_file() {
  log_info "Test: --propose stores the certified joined line next to the draft, re-renders the blocked draft, makes no gh call (TEST-7320)..."
  seed_blocked_with_agent_draft
  grep -qF "status: blocked_no_description" "$(draft_path)" || log_fail "TEST-7320 precondition: the plain prepare must leave the draft blocked_no_description"
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt")"
  [ "$code" = "0" ] || log_fail "TEST-7320: --propose with a clean draft must exit 0 (got $code, err=$(cat "$TEST_DIR/err"))"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-7320: --propose must make no gh call at all; recorded: $(cat "$GH_CALLS")"
  local pf; pf="$(proposal_path)"
  [ -f "$pf" ] || log_fail "TEST-7320: the proposal file must be written next to the draft: $pf"
  [ "$(cat "$pf")" = "$PROPOSAL7320_LINE" ] || log_fail "TEST-7320: the proposal file must hold exactly the joined line, got: $(cat "$pf")"
  [ "$(wc -l < "$pf" | tr -d ' ')" = "1" ] || log_fail "TEST-7320: the proposal file must be one line"
  # certified by the REAL redactor module, 1..500 characters
  PF="$pf" node --input-type=module -e "
    import { redactSummary } from '$PROJECT_ROOT/.aai/scripts/lib/aai-redact.mjs';
    import { readFileSync } from 'node:fs';
    const t = readFileSync(process.env.PF, 'utf8').replace(/\n$/, '');
    const r = redactSummary(t);
    if (!r.ok || r.value !== t || t.length < 1 || t.length > 500) process.exit(1);
  " || log_fail "TEST-7320: the stored line must certify under redactSummary unchanged and be 1..500 characters"
  local draft; draft="$(cat "$(draft_path)")"
  assert_payload_contains "$draft" "status: awaiting_approval" "TEST-7320: the blocked draft must be re-rendered as awaiting_approval"
  assert_payload_contains "$draft" "description: agent-drafted, awaiting owner approval" "TEST-7320: the draft header must name the provenance"
  assert_payload_contains "$draft" "> $PROPOSAL7320_LINE" "TEST-7320: the draft must carry the proposal as its blockquote"
  [ "$(ledger_lines '"event":"description_proposed"')" = "1" ] || log_fail "TEST-7320: exactly one description_proposed ledger line expected"
  # a second proposal replaces the first in the draft too (review NB-1): the
  # draft must never show a line other than the one the approve command files
  printf 'expected the second draft line to replace the first\n' > "$TEST_DIR/agent-draft2.txt"
  reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft2.txt")"
  [ "$code" = "0" ] || log_fail "TEST-7320: a second --propose must exit 0 (got $code, err=$(cat "$TEST_DIR/err"))"
  draft="$(cat "$(draft_path)")"
  assert_payload_contains "$draft" "> expected the second draft line to replace the first" "TEST-7320: a second proposal must replace the draft's blockquote"
  assert_payload_not_contains "$draft" "$PROPOSAL7320_LINE" "TEST-7320: the draft must not keep the first proposal"
  assert_payload_contains "$draft" "status: awaiting_approval" "TEST-7320: the re-rendered draft must still read awaiting_approval"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-7320: the second --propose must make no gh call; recorded: $(cat "$GH_CALLS")"
  # seam: aai-feedback-status counts drafts by *.md, so the .txt is not a second draft
  local st; st="$(AAI_GH_BIN="$TEST_DIR/bin/gh" AAI_FRICTION_DIR="$TEST_DIR/friction" node "$PROJECT_ROOT/.aai/scripts/aai-feedback-status.mjs" --json)"
  assert_payload_contains "$st" '"drafts": 1' "TEST-7320: aai-feedback-status must still count exactly one pending draft"
  log_pass "--propose stores the certified line, re-renders the draft, logs the proposal, no gh call; status counts one draft (TEST-7320)"
}

# --- TEST-7321 (Spec-AC-02): the approval block, on propose and on prepare ----
test_7321_approval_block_and_prepare() {
  log_info "Test: the approval block shows the certified line verbatim and the exact approve command, on propose and on a later prepare (TEST-7321)..."
  seed_blocked_with_agent_draft
  RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt" >/dev/null
  local pf; pf="$(proposal_path)"
  # The engine carries --report/--spool into the command only when the argv
  # string differs from its default (join() of AAI_FRICTION_DIR), which it
  # does exactly when $TEST_DIR holds a `//` (a TMPDIR with a trailing slash).
  local rep="$TEST_DIR/friction/triage-report.json" spl="$TEST_DIR/friction/observations.jsonl" ov="--config $TEST_DIR/fb.yaml"
  [ "$rep" = "$(printf '%s' "$rep" | tr -s '/')" ] || ov="$ov --report $rep"
  [ "$spl" = "$(printf '%s' "$spl" | tr -s '/')" ] || ov="$ov --spool $spl"
  local want_cmd="node .aai/scripts/aai-feedback-upsert.mjs $ov --publish $FP7320 --confirm --description $pf"
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_has_line "$out" "  > $PROPOSAL7320_LINE" "TEST-7321: the propose stdout must show the certified line verbatim"
  assert_payload_has_line "$out" "  $want_cmd" "TEST-7321: the propose stdout must carry the exact approve command"
  reset_calls; RUN "$TEST_DIR/fb.yaml" >/dev/null
  out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "awaiting_approval" "TEST-7321: a plain prepare must report the cluster awaiting_approval"
  assert_payload_has_line "$out" "  > $PROPOSAL7320_LINE" "TEST-7321: a plain prepare must show the certified line verbatim"
  assert_payload_has_line "$out" "  $want_cmd" "TEST-7321: a plain prepare must carry the exact approve command"
  grep -qF "status: awaiting_approval" "$(draft_path)" || log_fail "TEST-7321: the prepared draft must read awaiting_approval"
  # The printed approve command must run as printed when the friction dir
  # path holds a space (PR #694 review): copy the store under "spaced dir",
  # propose there, then execute the printed line verbatim against the stub gh.
  local sp="$TEST_DIR/spaced dir" cmd rc
  rm -rf "$TEST_DIR/spaced dir"; mkdir -p "$sp"; cp -R "$TEST_DIR/friction" "$sp/friction"
  rm -f "$sp/friction/pending-issues/v1_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.description.txt"
  (cd "$PROJECT_ROOT" && AAI_GH_BIN="$TEST_DIR/bin/gh" AAI_FRICTION_DIR="$sp/friction" AAI_NOW_MS=1000000000000 \
    node "$SCRIPT" --config "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt") > "$TEST_DIR/out" 2> "$TEST_DIR/err" \
    || log_fail "TEST-7321: --propose under a spaced friction dir must exit 0 (err=$(cat "$TEST_DIR/err"))"
  cmd="$(awk '/^  node \.aai\/scripts\/aai-feedback-upsert\.mjs /{sub(/^  /, ""); print; exit}' "$TEST_DIR/out")"
  [ -n "$cmd" ] || log_fail "TEST-7321: the spaced propose printed no approve command: $(cat "$TEST_DIR/out")"
  reset_calls
  rc=0; (cd "$PROJECT_ROOT" && AAI_GH_BIN="$TEST_DIR/bin/gh" AAI_FRICTION_DIR="$sp/friction" AAI_NOW_MS=1000000000000 \
    eval "$cmd") > "$TEST_DIR/out" 2> "$TEST_DIR/err" || rc=$?
  [ "$rc" = "0" ] || log_fail "TEST-7321: the printed approve command must run as printed under a spaced path (rc=$rc, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-7321: the printed approve command must file exactly one issue (creates=$(creates))"
  rm -rf "$TEST_DIR/spaced dir"
  # without a proposal: still no --publish line, and the reason names --propose
  seed_blocked_with_agent_draft
  reset_calls; RUN "$TEST_DIR/fb.yaml" >/dev/null
  out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "blocked_no_description" "TEST-7321: no proposal keeps blocked_no_description"
  assert_payload_contains "$out" "--propose" "TEST-7321: the blocked reason must name --propose"
  assert_payload_not_contains "$out" "--publish $FP7320" "TEST-7321: a cluster with no proposal must not be offered a --publish line"
  log_pass "approval block on propose and on prepare; a blocked cluster names --propose and is offered no publish (TEST-7321)"
}

# --- TEST-7322 (Spec-AC-03): a refused proposal stays blocked ----------------
test_7322_refused_proposal_stays_blocked() {
  log_info "Test: a proposal the redactor refuses exits 2 with its class, writes nothing, stays blocked_no_description (TEST-7322)..."
  local bad cls code err draft_before
  for bad in "nonascii" "path" "secret"; do
    seed_blocked_with_agent_draft
    case "$bad" in
      nonascii) printf 'the gate p\303\241ssed on a dirty tree\n' > "$TEST_DIR/bad.txt"; cls="unsafe_char" ;;
      path) printf 'the gate passed under a/b/c on a dirty tree\n' > "$TEST_DIR/bad.txt"; cls="unsafe_char" ;;
      secret) printf 'leaked AKIAABCDEFGHIJKLMNOP in the log\n' > "$TEST_DIR/bad.txt"; cls="secret_aws" ;;
    esac
    draft_before="$(cat "$(draft_path)")"
    code="$(RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/bad.txt")"
    [ "$code" = "2" ] || log_fail "TEST-7322 ($bad): a refused proposal must exit 2 (got $code, out=$(cat "$TEST_DIR/out"))"
    err="$(cat "$TEST_DIR/err")"
    assert_payload_contains "$err" "refused by the redactor (reason: $cls)" "TEST-7322 ($bad): the refusal must name the reason class"
    assert_payload_contains "$err" "blocked_no_description" "TEST-7322 ($bad): the refusal must say the record stays blocked_no_description"
    assert_payload_not_contains "$err$(cat "$TEST_DIR/out")" "dirty tree" "TEST-7322 ($bad): the refused text must never be echoed"
    assert_payload_not_contains "$err$(cat "$TEST_DIR/out")" "AKIA" "TEST-7322 ($bad): the refused text must never be echoed"
    [ ! -f "$(proposal_path)" ] || log_fail "TEST-7322 ($bad): no proposal file may be written"
    [ "$(ledger_lines description_proposed)" = "0" ] || log_fail "TEST-7322 ($bad): nothing may be appended to the ledger"
    [ "$(cat "$(draft_path)")" = "$draft_before" ] || log_fail "TEST-7322 ($bad): the draft must be left untouched"
    grep -qF "status: blocked_no_description" "$(draft_path)" || log_fail "TEST-7322 ($bad): the draft must still read blocked_no_description"
    [ ! -s "$GH_CALLS" ] || log_fail "TEST-7322 ($bad): no gh call; recorded: $(cat "$GH_CALLS")"
  done
  # POSITIVE CONTROL: a clean line on the same fixture is accepted
  seed_blocked_with_agent_draft
  code="$(RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt")"
  [ "$code" = "0" ] || log_fail "TEST-7322 POSITIVE CONTROL: a clean line must be accepted (got $code, err=$(cat "$TEST_DIR/err"))"
  # an owner edit of the stored proposal that the redactor refuses: prepare shows the class
  printf 'the gate p\303\241ssed\n' > "$(proposal_path)"
  reset_calls; RUN "$TEST_DIR/fb.yaml" >/dev/null
  local out; out="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$out" "blocked_no_description" "TEST-7322 (edited): a refused proposal file keeps blocked_no_description"
  assert_payload_contains "$out" "$(proposal_path)" "TEST-7322 (edited): prepare must name the refused proposal file"
  assert_payload_contains "$out" "reason: unsafe_char" "TEST-7322 (edited): prepare must name the reason class"
  assert_payload_not_contains "$out" "--publish $FP7320" "TEST-7322 (edited): a refused proposal is not offered for publish"
  grep -qF "status: blocked_no_description" "$(draft_path)" || log_fail "TEST-7322 (edited): the draft must read blocked_no_description"
  log_pass "refused proposals exit 2 by class, write nothing and stay blocked; an edited refused proposal is shown with its class (TEST-7322)"
}

# --- TEST-7323 (Spec-AC-04): the approved line is filed byte for byte --------
test_7323_approved_line_filed_byte_for_byte() {
  log_info "Test: running the printed approve command files the proposal line byte for byte (TEST-7323)..."
  seed_blocked_with_agent_draft
  RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt" >/dev/null
  local pf; pf="$(proposal_path)"
  local approved; approved="$(cat "$pf")"
  reset_calls
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --publish "$FP7320" --confirm --description "$pf")"
  [ "$code" = "0" ] || log_fail "TEST-7323: the approve command must file (exit $code, err=$(cat "$TEST_DIR/err"))"
  [ "$(creates)" = "1" ] || log_fail "TEST-7323: exactly one create expected (made $(creates))"
  local line; line="$(grep '^issue create' "$GH_CALLS" | qhead -1)"
  case "$line" in
    *"--body  > $approved  - failure_class: "*) ;;
    *) log_fail "TEST-7323: the filed body must open with the approved line as its blockquote: $line" ;;
  esac
  local cline; cline="$(grep '^issue comment' "$GH_CALLS" | qhead -1)"
  local body="${cline#*--body }"
  [ "$body" = "$approved" ] || log_fail "TEST-7323: the posted comment body must equal the approved line byte for byte (got '$body')"
  log_pass "the approved proposal line is the filed blockquote and the comment body, byte for byte (TEST-7323)"
}

# --- TEST-7324 (Spec-AC-05): description_provenance in the ledger ------------
test_7324_ledger_provenance() {
  log_info "Test: the issue_created ledger line names description_provenance; proposals do not spend the budget (TEST-7324)..."
  local led="$TEST_DIR/friction/upsert-ledger.jsonl" code
  # (a) unchanged proposal
  seed_blocked_with_agent_draft
  RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt" >/dev/null
  code="$(RUN "$TEST_DIR/fb.yaml" --publish "$FP7320" --confirm --description "$(proposal_path)")"
  [ "$code" = "0" ] || log_fail "TEST-7324 (a): publish must file (err=$(cat "$TEST_DIR/err"))"
  assert_payload_contains "$(grep '"event":"issue_created"' "$led" || true)" '"description_provenance":"agent-drafted-owner-approved"' "TEST-7324 (a): an unchanged proposal must record agent-drafted-owner-approved"
  assert_payload_contains "$(cat "$TEST_DIR/out")" "description_provenance: agent-drafted-owner-approved" "TEST-7324 (a): stdout must name the provenance"
  # (b) a hand-written --description file
  seed_blocked_with_agent_draft
  printf 'the owner wrote this line by hand\n' > "$TEST_DIR/own.txt"
  code="$(RUN "$TEST_DIR/fb.yaml" --publish "$FP7320" --confirm --description "$TEST_DIR/own.txt")"
  [ "$code" = "0" ] || log_fail "TEST-7324 (b): publish must file (err=$(cat "$TEST_DIR/err"))"
  assert_payload_contains "$(grep '"event":"issue_created"' "$led" || true)" '"description_provenance":"owner-written"' "TEST-7324 (b): a hand-written file must record owner-written"
  # (c) an edited proposal
  seed_blocked_with_agent_draft
  RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt" >/dev/null
  printf 'the owner rewrote the agent line\n' > "$(proposal_path)"
  code="$(RUN "$TEST_DIR/fb.yaml" --publish "$FP7320" --confirm --description "$(proposal_path)")"
  [ "$code" = "0" ] || log_fail "TEST-7324 (c): publish must file (err=$(cat "$TEST_DIR/err"))"
  assert_payload_contains "$(grep '"event":"issue_created"' "$led" || true)" '"description_provenance":"owner-written"' "TEST-7324 (c): an edited proposal must record owner-written"
  # (d) the record's own summary
  seed_single_candidate
  code="$(RUN "$TEST_DIR/fb.yaml" --publish "$FP7320" --confirm)"
  [ "$code" = "0" ] || log_fail "TEST-7324 (d): publish must file (err=$(cat "$TEST_DIR/err"))"
  assert_payload_contains "$(grep '"event":"issue_created"' "$led" || true)" '"description_provenance":"owner-written"' "TEST-7324 (d): the record's own summary must record owner-written"
  # (e) budget seam: three proposals under a budget of 3 do not spend it
  seed_blocked_with_agent_draft
  local i
  for i in 1 2 3; do
    RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt" >/dev/null
  done
  [ "$(ledger_lines description_proposed)" = "3" ] || log_fail "TEST-7324 (e): three description_proposed lines expected"
  reset_calls
  code="$(RUN "$TEST_DIR/fb.yaml" --publish "$FP7320" --confirm --description "$(proposal_path)")"
  [ "$code" = "0" ] && [ "$(creates)" = "1" ] || log_fail "TEST-7324 (e): proposals must not spend the 7-day budget (exit $code, creates $(creates), out=$(cat "$TEST_DIR/out"))"
  log_pass "provenance agent-drafted-owner-approved only for an unchanged proposal; owner-written otherwise; proposals do not spend the budget (TEST-7324)"
}

# --- TEST-7325 (Spec-AC-06): nothing publishes without --confirm -------------
test_7325_no_publish_without_confirm() {
  log_info "Test: an agent-drafted line is never published without --confirm; --propose refuses --confirm and --publish (TEST-7325)..."
  seed_blocked_with_agent_draft
  local code; code="$(RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt")"
  [ "$code" = "0" ] || log_fail "TEST-7325 precondition: --propose must accept the clean draft (err=$(cat "$TEST_DIR/err"))"
  reset_calls
  RUN "$TEST_DIR/fb.yaml" --publish "$FP7320" --description "$(proposal_path)" >/dev/null
  assert_payload_contains "$(cat "$TEST_DIR/out")" "refusing to publish $FP7320 without --confirm" "TEST-7325: the existing no-confirm refusal must print"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-7325: no gh call without --confirm; recorded: $(cat "$GH_CALLS")"
  [ "$(ledger_lines issue_created)" = "0" ] || log_fail "TEST-7325: no issue_created line without --confirm"
  code="$(RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt" --confirm)"
  [ "$code" = "2" ] || log_fail "TEST-7325: --propose with --confirm must be a usage error (got $code)"
  code="$(RUN "$TEST_DIR/fb.yaml" --propose "$FP7320" --description "$TEST_DIR/agent-draft.txt" --publish "$FP7320")"
  [ "$code" = "2" ] || log_fail "TEST-7325: --propose with --publish must be a usage error (got $code)"
  [ ! -s "$GH_CALLS" ] || log_fail "TEST-7325: the usage errors must make no gh call; recorded: $(cat "$GH_CALLS")"
  log_pass "no publish without --confirm; --propose cannot be combined with --confirm or --publish (TEST-7325)"
}

# --- TEST-7326 (Spec-AC-07): the prompt states the new authorship rule -------
test_7326_prompt_agent_drafts_human_approves() {
  log_info "Test: the prompt lets the agent draft, keeps the human approval; help, CHANGELOG, prompt-diet companion (TEST-7326)..."
  local prompt help cl
  prompt="$(cat "$PROJECT_ROOT/.aai/SKILL_FEEDBACK_UPSERT.prompt.md")"
  help="$(node "$SCRIPT" --help)" || log_fail "TEST-7326: --help must exit 0"
  cl="$(cat "$PROJECT_ROOT/CHANGELOG.md")"
  assert_payload_not_contains "$prompt" "Never ask an agent to write that line" "TEST-7326: the old authorship prohibition must be gone"
  assert_payload_contains "$prompt" "--propose" "TEST-7326: the prompt must name --propose"
  assert_payload_contains "$prompt" "only the human approves" "TEST-7326: the prompt must state that only the human approves the line"
  assert_payload_contains "$prompt" "--publish <fingerprint> --confirm --description <file>" "TEST-7326: the prompt must name the approval command"
  assert_payload_contains "$help" "--propose" "TEST-7326: --help must name --propose"
  local l found=0
  while IFS= read -r l; do
    case "$l" in
      "## [unreleased] — "*"--propose"*|"## [v"*"] — "*"--propose"*) found=1 ;;
    esac
  done <<<"$cl"
  [ "$found" = "1" ] || log_fail "TEST-7326: CHANGELOG carries no heading naming --propose"
  assert_companions aai-feedback-upsert aai-prompt-diet || log_fail "TEST-7326: aai-prompt-diet must stay a companion of aai-feedback-upsert"
  log_pass "the prompt lets the agent draft and only the human approves via --confirm; help, CHANGELOG and companion pinned (TEST-7326)"
}

# --- close-feedback-and-node-rfcs: no local document path in a public report ---
# One spool record as JSON, with the given fields over the shared candidate.
seed_with() {  # $1: a JS object literal
  seed_single_candidate
  node -e '
    const fs = require("fs"), f = process.argv[1];
    const over = Function("return (" + process.argv[2] + ")")();
    fs.writeFileSync(f, JSON.stringify({ ...JSON.parse(fs.readFileSync(f, "utf8")), ...over }) + "\n");
  ' "$TEST_DIR/friction/observations.jsonl" "$1" || log_fail "seed_with: could not seed $1"
}
# gh arguments, drafts, the ledger and the output of the last run.
everything_shown() { cat "$GH_CALLS" "$TEST_DIR/friction/pending-issues/"* "$TEST_DIR/friction/upsert-ledger.jsonl" "$TEST_DIR/out" "$TEST_DIR/err" 2>/dev/null; }

test_9040_no_document_path_in_report() {  # Spec-AC-01
  log_info "Test: a document path in evidence_ref reaches no draft and no gh argument; a document number stays (TEST-9040)..."
  local ref shown fp=v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  for ref in docs/plans/zebra-launch.md docs/specs/SPEC-0113-zebra-launch.md docs/zebra; do
    rm -rf "$TEST_DIR/friction/pending-issues"
    seed_with "{ evidence_ref: '$ref' }"
    reset_calls
    [ "$(RUN "$TEST_DIR/fb.yaml")" = "0" ] || log_fail "TEST-9040 ($ref): prepare failed ($(cat "$TEST_DIR/err"))"
    [ "$(RUN "$TEST_DIR/fb.yaml" --publish "$fp" --confirm)" = "0" ] || log_fail "TEST-9040 ($ref): publish failed ($(cat "$TEST_DIR/err"))"
    [ "$(creates)/$(comments)" = "1/1" ] || log_fail "TEST-9040 ($ref): expected one issue and one comment, got $(creates)/$(comments)"
    shown="$(everything_shown)"
    assert_payload_contains "$shown" "- skill: SKILL_TDD / impl" "TEST-9040 ($ref): the other facts must stay"
    assert_payload_not_contains "$shown" "zebra" "TEST-9040 ($ref): the document name leaked"
    assert_payload_not_contains "$shown" "docs/" "TEST-9040 ($ref): a document path leaked"
    assert_payload_not_contains "$shown" "evidence_ref" "TEST-9040 ($ref): the line must be left out as a whole"
  done
  seed_with "{ evidence_ref: 'SPEC-0113' }"
  reset_calls; RUN "$TEST_DIR/fb.yaml" --publish "$fp" --confirm >/dev/null
  assert_payload_contains "$(cat "$GH_CALLS")" "- evidence_ref (reporter-local, may not resolve for a maintainer): SPEC-0113" "TEST-9040: a document number must stay in the filed issue"
  log_pass "a document path never reaches a draft, an issue or a comment; a document number stays (TEST-9040)"
}

test_9041_no_path_through_other_fields() {  # Spec-AC-02
  log_info "Test: a path in any other field, a summary, a description or a proposal reaches no draft and no gh argument (TEST-9041)..."
  local field p shown fp=v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa rc
  # One slash only: the detector for longer paths must not be what saves these.
  for p in docs/zebra.md 'docs\\zebra.md'; do
    for field in skill_id skill_phase aai_pin os_family harness failure_class impact confidence workaround node_major reproducible; do
      rm -rf "$TEST_DIR/friction/pending-issues"
      seed_with "{ $field: '$p' }"
      reset_calls
      RUN "$TEST_DIR/fb.yaml" >/dev/null
      [ "$(RUN "$TEST_DIR/fb.yaml" --publish "$fp" --confirm)" = "0" ] || log_fail "TEST-9041 ($field): publish failed, so the case proves nothing ($(cat "$TEST_DIR/err"))"
      [ "$(creates)" = "1" ] || log_fail "TEST-9041 ($field): no issue was created"
      assert_payload_not_contains "$(everything_shown)" "zebra" "TEST-9041 ($field, $p): the path leaked"
    done
    # The record's own summary.
    rm -rf "$TEST_DIR/friction/pending-issues"
    seed_with "{ summary: 'expected a clean run; observed a failure in $p' }"
    reset_calls; RUN "$TEST_DIR/fb.yaml" >/dev/null
    rc="$(RUN "$TEST_DIR/fb.yaml" --publish "$fp" --confirm)"
    [ "$rc/$(creates)" = "2/0" ] || log_fail "TEST-9041 (summary, $p): expected a refusal and no issue, got $rc/$(creates)"
    assert_payload_not_contains "$(everything_shown)" "zebra" "TEST-9041 (summary, $p): the path leaked"
    # A description given at publish time, and a proposal.
    node -e 'require("fs").writeFileSync(process.argv[1], "observed a failure in " + Function("return \u0027" + process.argv[2] + "\u0027")() + "\n")' "$TEST_DIR/line.txt" "$p"
    reset_calls; rc="$(RUN "$TEST_DIR/fb.yaml" --publish "$fp" --confirm --description "$TEST_DIR/line.txt")"
    [ "$rc" = "2" ] && [ ! -s "$GH_CALLS" ] || log_fail "TEST-9041 (description, $p): expected exit 2 before any gh call, got $rc: $(cat "$GH_CALLS")"
    seed_with "{ summary: undefined }"
    rc="$(RUN "$TEST_DIR/fb.yaml" --propose "$fp" --description "$TEST_DIR/line.txt")"
    [ "$rc" = "2" ] || log_fail "TEST-9041 (proposal, $p): expected exit 2, got $rc"
    assert_payload_not_contains "$(everything_shown)" "zebra" "TEST-9041 (proposal, $p): the path was stored"
  done
  log_pass "a path in any other field, a summary, a description or a proposal stays local (TEST-9041)"
}

test_9042_guidance_asks_for_no_path() {  # Spec-AC-03
  log_info "Test: no guidance asks for a path in a public comment, and the limits are stated (TEST-9042)..."
  local want="name no document of your project" text f
  RUN "$TEST_DIR/fb.yaml" --help >/dev/null; text="$(tr '\n' ' ' < "$TEST_DIR/out")"
  assert_payload_contains "$text" "$want" "TEST-9042: the help"
  assert_payload_not_contains "$text" "naming a path" "TEST-9042: the help"
  seed_single_candidate; reset_calls
  RUN "$TEST_DIR/fb.yaml" --publish v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --confirm >/dev/null; text="$(cat "$TEST_DIR/out")"
  assert_payload_contains "$text" "$want" "TEST-9042: the text after a publish"
  assert_payload_not_contains "$text" "naming a path" "TEST-9042: the text after a publish"
  for f in .aai/SKILL_FEEDBACK_UPSERT.prompt.md .aai/system/FRICTION_PROTOCOL.md; do
    text="$(tr '\n' ' ' < "$PROJECT_ROOT/$f")"
    assert_payload_contains "$text" "$want" "TEST-9042: $f"
    assert_payload_not_contains "$text" "naming a path" "TEST-9042: $f"
  done
  text="$(tr '\n' ' ' < "$PROJECT_ROOT/docs/product/feedback-upsert-agent-drafted-description.md")"
  for f in "never shows a local document path" "document number stays" "file name without a folder" "A comment written by hand is not checked"; do
    assert_payload_contains "$text" "$f" "TEST-9042: the product page must say: $f"
  done
  log_pass "no guidance asks for a path, and the product page states the limits (TEST-9042)"
}

test_9043_rfc0012_closed_as_shipped() {  # Spec-AC-04
  log_info "Test: RFC-0012 is done, its phases carry their outcome, and it names the shipped threshold and mode (TEST-9043)..."
  local out
  out="$(node -e '
    const fs = require("fs"), root = process.argv[1], bad = [];
    const rfc = fs.readFileSync(root + "/docs/rfc/RFC-0012-aai-self-improvement-feedback-loop.md", "utf8");
    const cfg = fs.readFileSync(root + "/.aai/feedback.yaml", "utf8");
    if (!/^status: done$/m.test(rfc.split("\n---\n")[0])) bad.push("status is not done");
    const rows = Object.fromEntries(rfc.split("\n").filter((l) => /^\| \d \|/.test(l)).map((l) => l.split("|").map((c) => c.trim())).map((c) => [c[1], c[3]]));
    for (const [n, want] of [["0", "done"], ["1", "done"], ["2", "done"], ["3", "done"], ["4", "dropped"], ["5", "dropped"]]) if (rows[n] !== want) bad.push("phase " + n + " is " + rows[n] + ", want " + want);
    const threshold = /^    review_candidate: (\d+)$/m.exec(cfg)[1], mode = /^  mode: (\w+)$/m.exec(cfg)[1];
    if (!rfc.includes("The threshold stays at " + threshold + ".")) bad.push("the shipped threshold " + threshold + " is not named");
    if (!rfc.includes("`mode: " + mode + "`")) bad.push("the shipped mode " + mode + " is not named");
    if (!/\*\*D3[^\n]*\n(?:  .*\n)*?  .*Withdrawn 2026-12-31/.test(rfc)) bad.push("D3 is not marked withdrawn");
    process.stdout.write(bad.join("; "));
  ' "$PROJECT_ROOT")" || log_fail "TEST-9043: the reader failed"
  [ -z "$out" ] || log_fail "TEST-9043: $out"
  log_pass "RFC-0012 is closed as shipped (TEST-9043)"
}

main() {
  echo "=== $TEST_NAME ==="
  [ -f "$SCRIPT" ] || log_fail "engine missing: $SCRIPT"
  setup
  if [ $# -gt 0 ]; then
    declare -F "$1" >/dev/null || { echo "Unknown test: $1" >&2; exit 2; }
    "$1"; echo "=== $TEST_NAME: SELECTED PASSED ($1) ==="; return
  fi
  test_1352_dedup_unavailable_is_discriminated
  test_001_prepare_no_write
  test_002_template_and_redaction
  test_004_dedup
  test_005_budget
  test_006_config
  test_007_confirm_only_write
  test_008_static_write_gate
  test_010_field_sanitization
  test_011_dedup_failclosed
  test_012_fingerprint_and_labels
  test_013_search_argv
  test_014_stub_pins_the_exact_search_argv
  test_015_no_quoted_state_argv_literal
  test_016_label_degrade_missing
  test_017_label_kept_when_present
  test_018_label_read_failure_degrades_open
  test_019_argv_coverage
  test_020_prepare_offers_only_runnable
  test_021_shipped_config_is_review
  test_022_repeat_publish_is_not_a_duplicate
  test_023_label_case_insensitive
  test_024_update_existing_not_offered
  test_025_refusal_text
  test_026_search_exits_nonzero_fails_closed
  test_027_label_truncation_message
  test_028_shipped_destination_is_pinned
  test_029_unreadable_ledger_refuses_loudly
  test_030_duplicate_gate_scans_whole_ledger
  test_031_auth_preflight_gates_publish
  test_032_create_argv_destination_and_content
  test_657_transmit_redaction_independent
  test_672_comment_body_is_the_certified_blockquote
  test_033_ledger_append_failure_is_loud
  test_034_config_parse_label_drop_is_named
  test_035_duplicate_gate_is_per_destination
  test_036_success_line_url_and_followup
  test_037_unparseable_create_stdout_degrades
  test_038_draft_skeleton_present
  test_039_skeleton_never_reaches_filed_body
  test_040_poisoned_draft_does_not_change_filed_argv
  test_041_dedup_search_failure_named
  test_042_secondary_rate_limit_hint
  test_043_hostile_stderr_is_capped_and_redacted
  test_044_create_failure_named_and_no_ledger
  test_045_help_mentions_comment_and_prose_free
  test_046_drift_guard_three_surfaces
  test_047_prompt_states_not_finished
  test_048_tristate_regression_search_and_labels
  test_049_status_still_reports_one_pending
  test_051_evidence_ref_labelled_reporter_local
  test_052_untrusted_url_credentials_not_printed
  test_053_untrusted_url_foreign_host_not_printed
  test_054_empty_stderr_prints_status_alone
  test_055_first_line_only_url
  test_056_url_shape_rejects_trailing_junk
  test_057_truncate_before_redact
  test_058_untrusted_url_foreign_host_matching_repo_not_printed
  test_059_untrusted_url_oversized_issue_number_not_printed
  test_060_case_differing_url_uses_configured_destination_casing
  test_061_certified_url_is_trimmed_not_raw
  test_062_empty_create_stdout_degrades
  test_063_large_stderr_does_not_lose_exit_status
  test_064_harness_in_payload
  test_652_harness_payload_pin_still_bites
  test_660_certified_prose_is_commented
  test_661_prose_free_and_failed_comment
  test_662_uncertified_url_never_commented
  test_663_label_refusal_names_status
  test_664_parse_failure_is_not_exit_zero
  test_1301_publish_refuses_without_description
  test_1302_prepare_blocks_without_description
  test_1303_description_file_becomes_blockquote
  test_1304_poisoned_description_refused
  test_1305_representative_prefers_summary
  test_1311_disposition_table_pinned
  test_1312_surfaces_state_the_contract
  test_7320_propose_writes_certified_file
  test_7321_approval_block_and_prepare
  test_7322_refused_proposal_stays_blocked
  test_7323_approved_line_filed_byte_for_byte
  test_7324_ledger_provenance
  test_7325_no_publish_without_confirm
  test_7326_prompt_agent_drafts_human_approves
  test_9040_no_document_path_in_report
  test_9041_no_path_through_other_fields
  test_9042_guidance_asks_for_no_path
  test_9043_rfc0012_closed_as_shipped
  test_009_profiles
  test_404_nested_failure_names_file_with_linecount
  echo "=== $TEST_NAME: ALL TESTS PASSED ==="
}
main "$@"

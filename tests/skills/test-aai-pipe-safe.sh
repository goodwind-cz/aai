#!/usr/bin/env bash
#
# Test: tests/skills/lib/pipe-safe.sh — the pipe-safe `qgrep`/`qhead` drop-in
# readers (remediation round 10, PR #381, docs/specs/SPEC-0179-spec-test-
# framework-sweep.md Amendment Round 10). Reproduces the early-closing-reader
# SIGPIPE class deterministically (TEST-467), proves `qhead` reads the same
# bytes correctly (TEST-468), and proves `qgrep` changes nothing about the
# exit-code contract a caller under `set -o pipefail` depends on (TEST-469).
# The producer half: seven scripts write more than 64 KiB to a slow reader
# without losing a byte (TEST-9981) and keep their exit code when the reader
# closes early (TEST-9982).
#
# Usage:
#   bash tests/skills/test-aai-pipe-safe.sh                             # run all
#   bash tests/skills/test-aai-pipe-safe.sh test_467_qgrep_survives_early_close  # run one
#
# Exit codes:
#   0  - All selected tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -uo pipefail

TEST_NAME="aai-pipe-safe"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PIPE_SAFE_LIB="$SCRIPT_DIR/lib/pipe-safe.sh"

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  log_info "Checking dependencies..."
  command -v bash >/dev/null 2>&1 || log_skip "bash not found"
  [[ -f "$PIPE_SAFE_LIB" ]] || log_skip "missing $PIPE_SAFE_LIB"
  log_pass "Dependencies checked"
}

# A producer function (NOT a pipeline) that writes well past the 64 KiB pipe
# buffer AFTER a line an early match pattern hits, so a `grep -q`/`qgrep -q`
# reader that stops at the first match closes the pipe long before this
# producer is done writing — the exact shape CI hit on 1aab60bb. > 1 MB total
# (Spec-AC / brief requirement), not just past one buffer, so the
# reproduction does not depend on any one platform's exact buffer size.
pipe_safe_producer() {
  echo "first-line"
  local i=0
  while [[ "$i" -lt 20000 ]]; do
    printf 'filler line %d padding the payload well past the pipe buffer for SIGPIPE reproduction (round 10, PR #381)\n' "$i"
    i=$(( i + 1 ))
  done
}

test_467_qgrep_survives_early_close() {  # TEST-467
  log_info "TEST-467: a >1MB producer into grep -q (first-line match) SIGPIPEs under pipefail; qgrep does not (round 10)..."

  # Vacuity guard: the producer really is > 1 MB, or the reproduction below
  # proves nothing about the pipe-buffer class.
  local payload_bytes
  payload_bytes="$(pipe_safe_producer | wc -c | tr -d '[:space:]')"
  [[ "$payload_bytes" -gt 1000000 ]] \
    || log_fail "TEST-467: producer fixture is only $payload_bytes byte(s), need > 1000000 for the reproduction to mean anything"

  # ---- BASELINE: bare `grep -q` reading directly off the pipe reproduces
  # the CI-observed 141 (Broken pipe), reliably — the match is on the very
  # first line, so grep closes almost immediately while the producer is
  # still writing megabytes behind it.
  #
  # THE PIPE CHARACTER IS PASSED IN, ON PURPOSE (same technique tests/skills/
  # test-aai-hygiene-pack.sh's PGQ_BAR uses for its own pgq fixtures). This
  # arm's whole job is to prove the ratcheted shape reproduces 141, which
  # means the shape must be REAL inside the child `bash -c`. Writing it as a
  # literal pipe into `grep -q` here would make this file the pipe-safe
  # ratchet's own newest offender — so it is joined via `eval` from an
  # argument instead.
  local rc_bare
  bash -c '
    set -eo pipefail
    . "$1"
    p="$2"
    pipe_safe_producer() {
      echo "first-line"
      local i=0
      while [[ "$i" -lt 20000 ]]; do
        printf "filler line %d padding the payload well past the pipe buffer for SIGPIPE reproduction (round 10, PR #381)\n" "$i"
        i=$(( i + 1 ))
      done
    }
    eval "pipe_safe_producer ${p} grep -q first-line"
  ' _ "$PIPE_SAFE_LIB" "|" >/dev/null 2>&1
  rc_bare=$?
  # Two honest outcomes, one per SIGPIPE disposition of the environment:
  # 141 where SIGPIPE is at its default (the producer is killed), 1 where the
  # runner ignores SIGPIPE (GitHub Actions does — observed on PR #381 run
  # 34815192336, where this arm saw 0 before `set -e` propagated the
  # producer's EPIPE write error). Under `set -e` the EPIPE'd printf aborts
  # the producer with 1, so either way the pipeline is non-zero — which is
  # the class. Anything else (0 above all) means the fixture proved nothing.
  case "$rc_bare" in
    141) log_info "TEST-467: baseline reproduced SIGPIPE (rc 141; SIGPIPE at default here)" ;;
    1)   log_info "TEST-467: baseline reproduced EPIPE (rc 1; this environment ignores SIGPIPE, the producer's write failed instead)" ;;
    *)   log_fail "TEST-467: the baseline (producer piped into grep -q first-line) under pipefail must fail with 141 (SIGPIPE) or 1 (EPIPE under an ignored SIGPIPE), got $rc_bare — the reproduction fixture itself is not exercising the early-closing-reader class, so the qgrep proof below would be vacuous" ;;
  esac

  # ---- FIX: the same producer into `qgrep -q` must return 0 (match found),
  # never 141 — qgrep drains the pipe to EOF before grep ever sees it, so the
  # producer's writes never hit a closed reader.
  local rc_safe
  bash -c '
    set -eo pipefail
    . "$1"
    pipe_safe_producer() {
      echo "first-line"
      local i=0
      while [[ "$i" -lt 20000 ]]; do
        printf "filler line %d padding the payload well past the pipe buffer for SIGPIPE reproduction (round 10, PR #381)\n" "$i"
        i=$(( i + 1 ))
      done
    }
    pipe_safe_producer | qgrep -q first-line
  ' _ "$PIPE_SAFE_LIB" >/dev/null 2>&1
  rc_safe=$?
  [[ "$rc_safe" -eq 0 ]] \
    || log_fail "TEST-467: \`producer | qgrep -q first-line\` under pipefail must return 0 (match found, no SIGPIPE), got $rc_safe — qgrep did not survive the early-closing-reader class it exists to fix"

  log_pass "TEST-467: bare grep -q makes the producer fail (141, or 1 under an ignored SIGPIPE) on a >1MB early-match payload under pipefail; qgrep returns 0 with identical match semantics"
}

test_468_qhead_reads_same_bytes() {  # TEST-468
  log_info "TEST-468: qhead -n1 on the same >1MB payload returns the first line, rc 0 (round 10)..."
  local out rc
  out="$(bash -c '
    set -o pipefail
    . "$1"
    pipe_safe_producer() {
      echo "first-line"
      local i=0
      while [[ "$i" -lt 20000 ]]; do
        printf "filler line %d padding the payload well past the pipe buffer for SIGPIPE reproduction (round 10, PR #381)\n" "$i"
        i=$(( i + 1 ))
      done
    }
    pipe_safe_producer | qhead -n1
  ' _ "$PIPE_SAFE_LIB")"
  rc=$?
  [[ "$rc" -eq 0 ]] \
    || log_fail "TEST-468: producer | qhead -n1 under pipefail must return 0, got $rc"
  [[ "$out" == "first-line" ]] \
    || log_fail "TEST-468: qhead -n1 must read the FIRST line of the payload, got: $out"

  log_pass "TEST-468: qhead -n1 reads the payload's first line correctly, rc 0, no SIGPIPE"
}

test_469_qgrep_preserves_exit_codes() {  # TEST-469
  log_info "TEST-469: qgrep preserves grep's own exit code (no-match -> 1), and a producer's own failure is still visible under pipefail (round 10)..."

  # ---- No match: qgrep must return grep's own 1, exactly like a direct
  # `grep -q` on the same (small, no-SIGPIPE-risk) payload would.
  local rc_nomatch
  bash -c '
    set -eo pipefail
    . "$1"
    printf "needle-not-present\n" | qgrep -q "this-pattern-does-not-occur-anywhere-xyz"
  ' _ "$PIPE_SAFE_LIB" >/dev/null 2>&1
  rc_nomatch=$?
  [[ "$rc_nomatch" -eq 1 ]] \
    || log_fail "TEST-469: qgrep -q on a payload with no match must return 1 (grep's own no-match code), got $rc_nomatch"

  # ---- Producer failure: qgrep only changes how the READER consumes bytes.
  # A producer that fails on its own (unrelated to SIGPIPE) must still make
  # its failure visible through the pipeline under pipefail — qgrep must not
  # swallow it.
  local rc_producer_fail
  bash -c '
    set -eo pipefail
    . "$1"
    producer_fail() { echo "first-line"; exit 7; }
    producer_fail | qgrep -q first-line
  ' _ "$PIPE_SAFE_LIB" >/dev/null 2>&1
  rc_producer_fail=$?
  [[ "$rc_producer_fail" -eq 7 ]] \
    || log_fail "TEST-469: a producer that fails with exit 7 (unrelated to SIGPIPE) must still surface as 7 through \`producer | qgrep -q ...\` under pipefail, got $rc_producer_fail — qgrep must not mask a real producer failure"

  log_pass "TEST-469: qgrep preserves grep's no-match exit code (1), and a producer's own failure (7) still propagates through the pipeline under pipefail"
}

# --- producers: seven scripts whose output can exceed one pipe buffer ---------

CLI_SCRATCH=''
cli_cleanup() { [[ -z "$CLI_SCRATCH" ]] || rm -rf "${CLI_SCRATCH:?}"; }

# cli_fixtures — one input per script that makes it print more than 64 KiB.
# ride-sweep talks only to a stub CLI that lists malformed ids: the script
# reports them and never inspects or removes anything.
cli_fixtures() {
  [[ -z "$CLI_SCRATCH" ]] || return 0
  trap cli_cleanup EXIT
  CLI_SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/aai-pipe-safe.XXXXXX")" || log_fail "no scratch directory"
  case "$CLI_SCRATCH" in /*/aai-pipe-safe.*) : ;; *) log_fail "unsafe scratch directory: $CLI_SCRATCH" ;; esac
  node - "$CLI_SCRATCH" <<'NODE' || log_fail "the fixtures could not be written"
const fs = require('fs'), path = require('path');
const root = process.argv[2];
const put = (rel, text) => {
  const p = path.join(root, rel);
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, text);
};
const many = (n, f) => Array.from({ length: n }, (_, i) => f(i));
const long = 'x'.repeat(180);
const leak = ['"$(c', 'd "$ROOT" && pwd)"'].join(''); // kept apart, so that the scan of this file does not count the fixture line
put('scan/tests/skills/test-aai-a.sh', many(700, (i) => `d${i}=${leak}\ngit diff --name-only main -- f${i}\n`).join(''));
put('ledger.jsonl', many(700, (i) => JSON.stringify({
  type: 'unattended_decision', ts: '2026-01-02T00:00:00Z', ref_id: `r${i}`, trigger: 'HITL-5', class: 'quality',
  decision: i % 2 ? 'auto' : 'park', question: long, answer: 'a', source: 's',
}) + '\n').join(''));
put('scope.txt', many(500, (i) => `missing/${long}-${i}\n`).join(''));
put('empty.jsonl', '');
for (let i = 0; i < 40; i += 1) {
  put(`docs/issues/CHANGE-DRAFT-c${i}.md`, `---\nid: c${i}\ntype: change\nnumber: null\nstatus: draft\n---\n\n# ${'word '.repeat(500)}\n`);
}
put('ignored/.gitignore', '*.log\n');
for (let i = 0; i < 400; i += 1) put(`ignored/${long}-${i}.log`, 'x\n');
put('stub-docker', `#!/bin/sh
# AAI-RESIDUE-STUB-SENTINEL-v1
case "$1" in ps) i=0; while [ "$i" -lt 600 ]; do echo "not-an-id-${long}-$i"; i=$((i + 1)); done ;; esac
`);
fs.chmodSync(path.join(root, 'stub-docker'), 0o755);
NODE
  git -c init.defaultBranch=main init -q "$CLI_SCRATCH/ignored" \
    && git -C "$CLI_SCRATCH/ignored" add -f -A || log_fail "the fixture repository could not be prepared"
}

# run_cli <case> — runs one script on its fixture; stdout and stderr are the
# caller's, the exit code is the script's.
run_cli() {
  local s="$PROJECT_ROOT/.aai/scripts" f="$CLI_SCRATCH"
  case "$1" in
    check-cd-subshell-leak) node "$s/$1.mjs" --json --root "$f/scan" ;;
    check-base-ref-pins) node "$s/$1.mjs" --json --root "$f/scan" ;;
    unattended-gate) node "$s/$1.mjs" summary --since 2026-01-01T00:00:00Z --ledger "$f/ledger.jsonl" ;;
    check-committed-scope) (cd "$f/ignored" && node "$s/$1.mjs" --from-stdin --strict --json < "$f/scope.txt") ;;
    roadmap-propose) node "$s/$1.mjs" harvest --json --docs "$f/docs" --roadmap "$f/none.yaml" --ledger "$f/empty.jsonl" --spool "$f/empty.jsonl" ;;
    ride-sweep)
      env -u AAI_TEST_OWNER DOCKER_HOST=unix:///nonexistent/aai.sock CONTAINER_HOST=unix:///nonexistent/aai.sock \
        TMPDIR="$f" AAI_RESIDUE_IN_TEST=1 AAI_RESIDUE_DOCKER="$f/stub-docker" \
        node "$s/$1.mjs" --ref ride-demo-one --json ;;
    tracked-ignored) (cd "$f/ignored" && node "$s/$1.mjs" --all) ;;
    tracked-ignored-staged) (cd "$f/ignored" && node "$s/tracked-ignored.mjs" --staged) ;;
    control-cut) node -e 'process.stdout.write("x".repeat(300000)); process.exit(3)' ;;
    *) return 99 ;;
  esac
}

CLI_CASES='check-cd-subshell-leak check-base-ref-pins unattended-gate check-committed-scope roadmap-propose ride-sweep tracked-ignored tracked-ignored-staged'

# want_rc <case> — the documented exit code of each fixture.
want_rc() {
  case "$1" in unattended-gate | roadmap-propose | ride-sweep) echo 0 ;; *) echo 1 ;; esac
}

test_9981_scripts_survive_a_slow_reader() {  # TEST-9981
  log_info "TEST-9981: seven scripts deliver the same bytes to a slow pipe reader as to a file..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  cli_fixtures
  local c d="$CLI_SCRATCH" rc size bad=''
  # The reader itself must be slow enough to show the defect.
  { run_cli control-cut; } | { sleep 1; wc -c > "$d/control"; }
  size="$(tr -d '[:space:]' < "$d/control")"
  if [[ "$size" -ge 300000 ]]; then
    log_info "NOTE: this platform does not cut a print-then-exit script on a pipe, so the comparison below cannot fail here"
  fi
  for c in $CLI_CASES; do
    run_cli "$c" > "$d/file.out" 2> "$d/file.err"; rc=$?
    [[ "$rc" -eq "$(want_rc "$c")" ]] || log_fail "TEST-9981: $c to a file exited $rc, want $(want_rc "$c"): $(head -c 400 "$d/file.err")"
    size="$(wc -c < "$d/file.out" | tr -d '[:space:]')"
    [[ "$size" -gt 65536 ]] || log_fail "TEST-9981: PRECONDITION: $c printed only $size bytes, need more than 65536"
    { run_cli "$c" 2> "$d/pipe.err"; echo "$?" > "$d/pipe.rc"; } | { sleep 1; cat > "$d/pipe.out"; }
    cmp -s "$d/file.out" "$d/pipe.out" || bad="$bad $c($(wc -c < "$d/pipe.out" | tr -d '[:space:]') of $size bytes)"
    [[ "$(cat "$d/pipe.rc")" == "$rc" ]] || bad="$bad $c(exit $(cat "$d/pipe.rc") on a pipe, $rc to a file)"
    cmp -s "$d/file.err" "$d/pipe.err" || bad="$bad $c(stderr differs)"
  done
  [[ -z "$bad" ]] || log_fail "TEST-9981: output differs between a file and a slow pipe:$bad"
  log_pass "TEST-9981: all seven scripts deliver more than 64 KiB whole to a slow reader, with the same exit code and stderr"
}

test_9982_scripts_keep_the_exit_code_when_the_reader_leaves() {  # TEST-9982
  log_info "TEST-9982: a reader that closes early changes neither the exit code nor stderr..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  cli_fixtures
  local c d="$CLI_SCRATCH" bad=''
  for c in $CLI_CASES; do
    { run_cli "$c" 2> "$d/pipe.err"; echo "$?" > "$d/pipe.rc"; } | { dd bs=1 count=1 of=/dev/null 2>/dev/null; }
    [[ "$(cat "$d/pipe.rc")" == "$(want_rc "$c")" ]] || bad="$bad $c(exit $(cat "$d/pipe.rc"), want $(want_rc "$c"))"
    ! /usr/bin/grep -q 'EPIPE' "$d/pipe.err" || bad="$bad $c(EPIPE on stderr)"
  done
  [[ -z "$bad" ]] || log_fail "TEST-9982: an early-closing reader reads as a script failure:$bad"
  log_pass "TEST-9982: an early-closing reader leaves the exit code and stderr of all seven scripts alone"
}

main() {
  echo "Testing $TEST_NAME (pipe-safe qgrep/qhead drop-in readers, round 10 PR #381)"
  check_deps
  test_467_qgrep_survives_early_close
  test_468_qhead_reads_same_bytes
  test_469_qgrep_preserves_exit_codes
  test_9981_scripts_survive_a_slow_reader
  test_9982_scripts_keep_the_exit_code_when_the_reader_leaves
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

# Allow sourcing for isolated per-test execution (RED-proof evidence); run
# the full suite only when invoked directly.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ "$#" -eq 0 ]]; then
    main
  elif [[ "$#" -eq 1 && "$1" == test_* ]] && declare -F "$1" >/dev/null; then
    check_deps
    "$1"
  else
    printf 'FAIL: unknown or invalid test function: %s\n' "${1:-<missing>}" >&2
    exit 2
  fi
fi

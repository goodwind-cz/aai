# nested_suite_fail — how a suite reports the failure of a suite it ran nested.
#
# Spec-AC-28 / D3: a nested suite's failure used to be rendered into ONE
# log_fail argument via `grep -n -A40 "FAIL"` piped into `head -60`. Since the nested
# suite's own `log_fail` exits immediately, its FAIL line is almost always
# the LAST line of its output, so `-A40` (context AFTER the match) captures
# nothing beyond that single line — the framework's own whole-log
# failure-line extraction (test-framework.sh) then shows only that first
# line, and every line of real diagnostic context (the nested suite's own
# INFO/PASS progress up to the failure) is lost. This writes the complete
# nested output to a file, names that file and its line count, and surfaces
# the actual matched failure lines (prefixed so the outer FAIL/ERROR
# extraction keeps more than one of them) instead of a single truncated line.
#
# USAGE (sourced): nested_suite_fail <label> <nested output> <exit code>
# The sourcing suite provides log_fail (which may exit), TEST_DIR (an existing
# directory) and qhead (lib/pipe-safe.sh). Tested by TEST-404 in
# test-aai-feedback-upsert.sh.
#
# PURE library: no shell options, no `cd`, no test execution. bash-3.2 safe.

nested_suite_fail() {
  local label="$1" out="$2" code="$3"
  local nfile="$TEST_DIR/nested-${label// /_}.log"
  printf '%s\n' "$out" > "$nfile"
  local n; n="$(wc -l < "$nfile" | tr -d ' ')"
  local ctx
  ctx="$(grep -nE '(^|[[:space:]])(FAIL|ERROR|not ok|✗)' "$nfile" 2>/dev/null | qhead -n 25 | sed 's/^/FAIL-CTX: /' || true)"
  log_fail "$label failed (exit $code); nested output: $nfile ($n lines)"$'\n'"$ctx"
}

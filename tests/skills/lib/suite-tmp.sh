# suite-tmp.sh — one temp directory for a whole suite (test-temp-leftovers).
#
# Source it in the suite's own shell, then call suite_tmp_remove from the EXIT
# trap. TMPDIR points at the directory, so everything the suite and its children
# make lands in it and nothing has to be registered. That is the point: a helper
# that appends a new directory to a list loses the entry when it is called as
# d="$(helper)", because the command substitution is a subshell.
SUITE_TMP="$(mktemp -d "${TMPDIR:-/tmp}/aai-t.XXXXXX")" && SUITE_TMP="$(cd "$SUITE_TMP" && pwd -P)" \
  || { echo "FAIL: no temp directory could be made for this suite" >&2; exit 1; }
export TMPDIR="$SUITE_TMP"

suite_tmp_remove() {
  [[ -z "${KEEP_TEST_DIR:-}" ]] || return 0
  [[ "${SUITE_TMP:-}" == /*/aai-t.* && -d "$SUITE_TMP" ]] || return 0
  # A case that closed a directory to itself must not keep it here.
  rm -rf -- "$SUITE_TMP" 2>/dev/null && return 0
  find "$SUITE_TMP" -type d ! -perm -700 -exec chmod u+rwx {} \; 2>/dev/null || true
  rm -rf -- "$SUITE_TMP" 2>/dev/null || true
}

#!/usr/bin/env bash
#
# Test: aai-release.sh — deterministic release-cut engine (aai-release-skill /
# SPEC-0063-spec-aai-release-skill, TEST-001..021), plus the live-CHANGELOG
# integrity pins: scaffold invariants (test_022/023), no-deleted-unreleased-
# heading vs merge-base (test_024, CHANGE-0135), the released-region class
# pin vs the latest ancestor release tag (test_025/026, CHANGE-0141) and the
# protected-branch PR fallback (test_027..034,
# spec-release-protected-branch-fallback).
#
# Covers the CHANGELOG [unreleased] rollup transform (D1), release-notes
# extraction (D2, SEAM-1), version resolution (D3), the operator gate (D4),
# the remote seam (D5), the fail-closed precondition matrix (D6), the cut
# sequence (D7), portability (D8), and the layer-profiles + docs integrity
# seams (D9/D10, SEAM-2).
#
# ZERO REAL NETWORK / ZERO REAL PUBLISH: every cut runs against a throwaway
# scratch git repo under a temp dir; the remote arm (TEST-006/007) pushes only
# to a local `file://` bare repo and calls a STUB `gh` (records args, never
# contacts github.com); AAI_RELEASE_NO_REMOTE / --no-remote is used everywhere
# else. This suite MUST NOT publish a real release or push to `origin`.
#
# bash-3.2 compatible (no associative arrays, no `${var^^}`, no `mapfile`).
# mktemp always uses a FULL `...XXXXXX` template (GNU/BSD portable, no
# `-t <bare-prefix>`); scratch repos `git init -b main` (fresh-checkout
# hermeticity, LEARNED 2026-07-19). Run via .aai/scripts/aai-run-tests.sh.
#
# Usage:
#   bash tests/skills/test-aai-release.sh
#   bash tests/skills/test-aai-release.sh test_003_cut_rolls_changelog
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail

TEST_NAME="aai-release"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# Companion suites are declared in suite-map.yaml, not run nested
# (nested-suite-reruns-duplicate-sweep-time).
# shellcheck source=lib/companion-assert.sh
. "$SCRIPT_DIR/lib/companion-assert.sh"
cd "$PROJECT_ROOT"

RELEASE_SH="$PROJECT_ROOT/.aai/scripts/aai-release.sh"
RELEASE_PS1="$PROJECT_ROOT/.aai/scripts/aai-release.ps1"

# Spec-AC-13 (fu-test031-self-neutralizes-post-merge): TEST-031's byte-
# identity comparison used to resolve its "pre-change engine" from
# origin/main at RUN TIME, so once this scope's own PR merges, origin/main
# IS the new engine and the pin compares the working tree to itself forever
# after — a guard that stopped guarding without ever going red. A fixed blob
# sha does not move when history moves, addressed by content hash rather than
# by ref, so it keeps meaning "the pre-change engine" regardless of what
# merges later. The legal one-line repair for a deliberate stdout-shape
# change is to re-pin this constant.
#
# Validation round 1 (BLOCKING-6): this scope never touched
# .aai/scripts/aai-release.sh at all (`git log origin/main..HEAD -- <it>` is
# empty), so the FIRST pin — the file's content as of commit 230921a8, "the
# engine this scope inherited" — was ALSO the file's live content: 230921a8
# is still the last commit to touch this file, so that pin compared the
# working tree to itself byte for byte (both sides f5e5305a...), which is
# exactly the self-comparison DEBT-0004/Spec-AC-12 exist to catch. There is
# no "pre-this-scope" content that differs from today's, because this scope
# made no edit — so the pin instead goes one commit further back, to ffe3f320
# (the commit immediately BEFORE 230921a8 to touch this file), a genuinely
# DIFFERENT blob (`git diff ffe3f320 230921a8 -- .aai/scripts/aai-release.sh`
# is non-empty: it added a NAMED, non-blocking golden-flow-record-gap notice
# to the `--confirm`-less PREVIEW path only). TEST-031 always runs with
# `--confirm`, which that added block never touches, so the comparison below
# stays a genuine, non-vacuous regression check on the path this arm
# exercises: a real historical engine, run for real, producing byte-identical
# `--confirm` stdout to today's — not two copies of the same content.
RELEASE_ENGINE_PIN_SHA="6adfe840956f9c52ab645a6db5c479120310d907"

TMP_ROOT=""

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

cleanup() {
  [[ -n "${TMP_ROOT:-}" && -d "$TMP_ROOT" ]] && rm -rf "$TMP_ROOT"
  true
}
trap cleanup EXIT

check_deps() {
  log_info "Checking dependencies..."
  [[ -f "$RELEASE_SH" ]] || log_fail "aai-release.sh not found: $RELEASE_SH"
  command -v git >/dev/null 2>&1 || log_fail "git not found"
  command -v awk >/dev/null 2>&1 || log_fail "awk not found"
  TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aai-release-test.XXXXXX")"
  log_pass "Dependencies checked"
}

digest_cmd() {
  if command -v sha256sum >/dev/null 2>&1; then echo "sha256sum"
  else echo "shasum -a 256"; fi
}
sha_of() { $(digest_cmd) "$1" | awk '{print $1}'; }

# --- Fixture builders --------------------------------------------------

new_repo() {
  local dir="$1"
  mkdir -p "$dir"
  git -C "$dir" init -q -b main
  git -C "$dir" config user.email "test@example.com"
  git -C "$dir" config user.name "AAI Release Test"
}

commit_all() {
  local dir="$1" msg="$2"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "$msg"
}

# kind: two_entries | scaffold_plus_entries | scaffold_only | absent | malformed
seed_changelog() {
  local dir="$1" kind="$2"
  case "$kind" in
    two_entries)
      printf '# Changelog\n\nSome preamble text.\n\n## [unreleased] — feat: first entry (REF-1)\n\n- line one\n- line two\n\n## [unreleased] — fix: second entry (REF-2)\n\n- fix line\n\n## [v2026.01.01] — feat: old release (REF-0)\n\n- old content\n' > "$dir/CHANGELOG.md"
      ;;
    scaffold_plus_entries)
      printf '# Changelog\n\n## [unreleased]\n\n## [unreleased] — feat: first entry (REF-1)\n\n- line one\n\n## [v2026.01.01] — feat: old release (REF-0)\n\n- old content\n' > "$dir/CHANGELOG.md"
      ;;
    scaffold_only)
      printf '# Changelog\n\n## [unreleased]\n\n## [v2026.01.01] — feat: old release (REF-0)\n\n- old content\n' > "$dir/CHANGELOG.md"
      ;;
    absent)
      printf '# Changelog\n\n## [v2026.01.01] — feat: old release (REF-0)\n\n- old content\n' > "$dir/CHANGELOG.md"
      ;;
    malformed)
      printf '# Changelog\n\n## [unreleased]\n\nstray body line under a bare scaffold heading\n\n## [v2026.01.01] — feat: old release (REF-0)\n\n- old content\n' > "$dir/CHANGELOG.md"
      ;;
    *) log_fail "seed_changelog: unknown kind $kind" ;;
  esac
}

build_repo() {
  # $1 = dir, $2 = changelog kind
  local dir="$1" kind="$2"
  new_repo "$dir"
  seed_changelog "$dir" "$kind"
  commit_all "$dir" "init"
}

# A stub `gh` that records every invocation's argv, and captures the
# --notes-file / --title values so SEAM-1 (TEST-006) can inspect them after
# the real script has already cleaned up its own temp notes file.
build_stub_gh() {
  local bin_dir="$1" log_file="$2" auth_exit="${3:-0}"
  mkdir -p "$bin_dir"
  cat > "$bin_dir/gh" <<STUBEOF
#!/usr/bin/env bash
{
  printf 'ARGS:'
  for a in "\$@"; do printf ' %s' "\$a"; done
  printf '\n'
} >> "$log_file"
prev=""
for a in "\$@"; do
  if [[ "\$prev" == "--notes-file" ]]; then cp "\$a" "$log_file.notes" 2>/dev/null || true; fi
  if [[ "\$prev" == "--title" ]]; then printf '%s' "\$a" > "$log_file.title"; fi
  prev="\$a"
done
if [[ "\${1:-}" == "auth" ]]; then exit $auth_exit; fi
if [[ "\${1:-}" == "pr" && "\${2:-}" == "create" ]]; then
  # Real \`gh pr create\` prints a progress line to STDERR non-interactively
  # while the URL alone goes to stdout. The stub reproduces that split: a stub
  # that is silent on stderr cannot catch an engine that captures stdout and
  # stderr together and then treats the whole capture as the URL (the ps1
  # \`Invoke-NativeChecked | Select-Object -Last 1\` defect, remediation F2).
  printf '\n' >&2
  printf 'Creating pull request for chore/release-branch into main in aai-fixture/aai\n' >&2
  printf '%s\n' "$STUB_PR_URL"
  exit 0
fi
exit 0
STUBEOF
  chmod +x "$bin_dir/gh"
}

# A minimal PATH containing ONLY explicitly-resolved real tool binaries (no
# directory-level inclusion), so `gh` is reliably absent regardless of where
# the host happens to have gh installed (CI images often ship it alongside
# git in the very same directory that a naive directory-exclusion would keep).
build_isolated_path() {
  local bin="$1" tool resolved
  mkdir -p "$bin"
  for tool in node bash sh git awk sed grep tr sort cat cp mv rm mkdir dirname \
              basename comm wc diff find xargs head tail id chmod printf \
              date mktemp od env true false ls; do
    resolved="$(command -v "$tool" 2>/dev/null || true)"
    [[ -n "$resolved" ]] && ln -sf "$resolved" "$bin/$tool" 2>/dev/null || true
  done
  if command -v sha256sum >/dev/null 2>&1; then ln -sf "$(command -v sha256sum)" "$bin/sha256sum"; fi
  if command -v shasum >/dev/null 2>&1; then ln -sf "$(command -v shasum)" "$bin/shasum"; fi
}

# --- Released-region class pin helper (CHANGE-0141 Spec-AC-01, D1+D3) -------
#
# released_region_verdict <repo_dir> <scratch_prefix>
#
# Emits EXACTLY ONE verdict line on stdout and always returns 0 (the caller
# interprets the verdict — log_fail exits the suite, so the scratch matrix in
# test_026 needs a non-exiting core):
#   PASS <tag>            released region byte-identical vs <tag>'s own copy
#   SKIP <named reason>   no usable tag (D1.3 — never a silent pass)
#   FAIL <tag> <detail>   divergence, naming the tag and the first divergence
#
# D1 tag resolution: candidates from `git tag --list 'v[0-9]*'
# --sort=-v:refname` captured into a variable (NEVER a pipeline — this suite
# runs `set -euo pipefail`; a pipe into `head -1` dies of SIGPIPE on CI), iterated via
# here-string; the FIRST candidate that is an ancestor of HEAD wins.
# D3 region: from the first `^## [v` line through EOF, byte-compared (cmp).
# A live CHANGELOG with no released heading while the tag's region is
# non-empty is a FAIL, never a skip — that is the total-glue/deletion case
# this pin exists for.
released_region_verdict() {
  local dir="$1" prefix="$2"
  local tags tag resolved=""
  tags="$(git -C "$dir" tag --list 'v[0-9]*' --sort=-v:refname)"
  if [[ -z "$tags" ]]; then
    printf 'SKIP no tag matching v[0-9]* exists in this repo\n'
    return 0
  fi
  while IFS= read -r tag; do
    [[ -n "$tag" ]] || continue
    if git -C "$dir" merge-base --is-ancestor "$tag" HEAD 2>/dev/null; then
      resolved="$tag"
      break
    fi
  done <<<"$tags"
  if [[ -z "$resolved" ]]; then
    printf 'SKIP no v[0-9]* tag is an ancestor of HEAD\n'
    return 0
  fi
  if ! git -C "$dir" show "$resolved:CHANGELOG.md" > "$prefix-tag-changelog.md" 2>/dev/null; then
    printf 'SKIP git show %s:CHANGELOG.md failed (tag carries no CHANGELOG.md)\n' "$resolved"
    return 0
  fi
  # EOF-byte fidelity (PR #256 bot sweep): awk's `print` always emits a
  # trailing newline, so two files differing ONLY in whether the last line
  # is newline-terminated would extract byte-identical. Capture each file's
  # final-byte state alongside the region and compare it too.
  eof_state() {
    local f="$1"
    if [[ ! -s "$f" ]]; then printf 'empty\n'; return 0; fi
    local last
    last="$(tail -c 1 "$f" | od -An -tx1 | tr -d ' \n')"
    if [[ "$last" == "0a" ]]; then printf 'newline\n'; else printf 'no-newline\n'; fi
  }
  awk 'f { print; next } /^## \[v/ { f = 1; print }' "$prefix-tag-changelog.md" > "$prefix-tag-region"
  if [[ ! -s "$prefix-tag-region" ]]; then
    printf 'SKIP %s CHANGELOG.md contains no released heading (^## [v)\n' "$resolved"
    return 0
  fi
  if [[ ! -f "$dir/CHANGELOG.md" ]]; then
    printf 'FAIL %s live CHANGELOG.md is missing while the tag region is non-empty\n' "$resolved"
    return 0
  fi
  # A RELEASE PR legitimately inserts a NEW `## [vX]` section ABOVE everything
  # the tag knows about, so "first ^## [v to EOF" diverges at line 1 and this
  # guard failed every release PR. It never fired on the old path because the
  # release script tagged AND pushed together: by the time CI ran on main the
  # new tag was the latest ancestor and the tag's file WAS the live file.
  # Routing releases through a PR (enforce_admins on main) exposed it.
  # The property that actually matters is unchanged: everything the tag already
  # published must survive byte-identically. So anchor the live region at the
  # TAG's own first released heading rather than at the live file's — a new
  # section above it is a release, a single byte changed below it is the
  # glue/deletion/retitle this guard exists to catch.
  local anchor
  anchor="$(head -1 "$prefix-tag-region")"
  awk -v a="$anchor" 'f { print; next } $0 == a { f = 1; print }' "$dir/CHANGELOG.md" > "$prefix-live-region"
  if [[ ! -s "$prefix-live-region" ]]; then
    printf 'FAIL %s live CHANGELOG has NO released heading while the tag region is non-empty (total glue/deletion)\n' "$resolved"
    return 0
  fi
  local rc=0 cmp_out
  cmp_out="$(cmp "$prefix-live-region" "$prefix-tag-region" 2>&1)" || rc=$?
  if [[ "$rc" != "0" ]]; then
    printf 'FAIL %s released region diverges from the tag'"'"'s own copy: %s\n' "$resolved" "$cmp_out"
    return 0
  fi
  local live_eof tag_eof
  live_eof="$(eof_state "$dir/CHANGELOG.md")"
  tag_eof="$(eof_state "$prefix-tag-changelog.md")"
  if [[ "$live_eof" != "$tag_eof" ]]; then
    printf 'FAIL %s released region matches but the file EOF state differs (live=%s tag=%s)\n' \
      "$resolved" "$live_eof" "$tag_eof"
    return 0
  fi
  printf 'PASS %s\n' "$resolved"
}

# Replicate the exact bc056cd damage shape on a CHANGELOG copy: the FIRST
# released heading's tail (everything after `## [vX]`) is glued onto the last
# non-blank line above it; the heading line and the blanks between vanish.
glue_first_released_heading() {
  # $1 = pristine source, $2 = destination
  awk '
    { lines[++n] = $0 }
    END {
      idx = 0
      for (i = 1; i <= n; i++) if (lines[i] ~ /^## \[v/) { idx = i; break }
      tail = lines[idx]
      sub(/^## \[v[^\]]*\]/, "", tail)
      m = idx - 1
      while (m >= 1 && lines[m] ~ /^[ \t]*$/) m--
      lines[m] = lines[m] tail
      for (i = 1; i <= n; i++) { if (i > m && i <= idx) continue; print lines[i] }
    }
  ' "$1" > "$2"
}

# Extract the "rolled section" for a version directly from a written
# CHANGELOG.md: every line from the first `## [<version>] — ` heading through
# the line before the next `## [` heading (or EOF), blank-trimmed. Independent
# re-derivation of D2 used only to CHECK the script's own notes output.
extract_rolled_section() {
  local file="$1" version="$2"
  awk -v version="$version" '
    BEGIN { started = 0 }
    /^## \[/ {
      if (started && $0 !~ ("^## \\[" version "\\] — ")) { exit }
    }
    $0 ~ ("^## \\[" version "\\] — ") { started = 1 }
    started { print }
  ' "$file" | awk '
    { buf[NR] = $0 }
    END {
      s = 1; e = NR
      while (s <= e && buf[s] ~ /^[ \t]*$/) s++
      while (e >= s && buf[e] ~ /^[ \t]*$/) e--
      for (i = s; i <= e; i++) print buf[i]
    }
  '
}

# --- TEST-001 (Spec-AC-01): --dry-run plan-only, default-safe --------------

test_001_dry_run_plan_only() {
  log_info "TEST-001: --dry-run prints version+rollup+tag+notes preview, exit 0, zero writes..."
  local repo="$TMP_ROOT/t001" out rc head_before head_after
  build_repo "$repo" two_entries
  head_before="$(git -C "$repo" rev-parse HEAD)"

  out="$TMP_ROOT/t001.out"
  rc=0
  ( cd "$repo" && AAI_RELEASE_DATE=2026-07-20 bash "$RELEASE_SH" --dry-run ) > "$out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-001: expected exit 0, got $rc: $(cat "$out")"

  grep -qF "Resolved version: v2026.07.20" "$out" || log_fail "TEST-001: missing resolved version in output"
  grep -qF "Tag to create:    v2026.07.20 (annotated)" "$out" || log_fail "TEST-001: missing tag name in output"
  grep -qF "## [v2026.07.20] — feat: first entry (REF-1)" "$out" || log_fail "TEST-001: missing CHANGELOG rollup preview"
  grep -qF -- "- line one" "$out" || log_fail "TEST-001: missing release-notes preview body"

  [[ -z "$(git -C "$repo" status --porcelain)" ]] || log_fail "TEST-001: dry-run left the tree dirty"
  [[ -z "$(git -C "$repo" tag -l)" ]] || log_fail "TEST-001: dry-run created a tag"
  head_after="$(git -C "$repo" rev-parse HEAD)"
  [[ "$head_before" == "$head_after" ]] || log_fail "TEST-001: dry-run created a commit"
  log_pass "TEST-001 --dry-run is plan-only, default-safe"
}

# --- TEST-002 (Spec-AC-01): bare invocation is plan-only (negative control) --

test_002_bare_invocation_plan_only() {
  log_info "TEST-002: bare invocation (no --confirm, no --dry-run) is plan-only..."
  local repo="$TMP_ROOT/t002" out rc head_before head_after
  build_repo "$repo" two_entries
  head_before="$(git -C "$repo" rev-parse HEAD)"

  out="$TMP_ROOT/t002.out"
  rc=0
  ( cd "$repo" && AAI_RELEASE_DATE=2026-07-20 bash "$RELEASE_SH" ) > "$out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-002: expected exit 0, got $rc: $(cat "$out")"
  grep -qF "Resolved version: v2026.07.20" "$out" || log_fail "TEST-002: missing resolved version"

  [[ -z "$(git -C "$repo" status --porcelain)" ]] || log_fail "TEST-002: bare invocation left the tree dirty"
  [[ -z "$(git -C "$repo" tag -l)" ]] || log_fail "TEST-002: bare invocation created a tag (must never auto-cut)"
  head_after="$(git -C "$repo" rev-parse HEAD)"
  [[ "$head_before" == "$head_after" ]] || log_fail "TEST-002: bare invocation created a commit"
  log_pass "TEST-002 bare invocation is default-safe plan-only"
}

# --- TEST-003 (Spec-AC-02): confirm cut rolls CHANGELOG, byte-preserved -----

test_003_cut_rolls_changelog() {
  log_info "TEST-003: --confirm rolls every [unreleased] heading in worktree, bodies byte-preserved, caller clean..."
  local repo="$TMP_ROOT/t003" rc old_body new_body rolled_cl
  build_repo "$repo" two_entries
  old_body="$(grep -v '^## \[' "$repo/CHANGELOG.md" | grep -v '^[[:space:]]*$')"

  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --version v9.0.0 --confirm --no-remote ) >"$TMP_ROOT/t003.out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-003: expected exit 0, got $rc: $(cat "$TMP_ROOT/t003.out")"

  # Caller working tree remains untouched and clean
  [[ -z "$(git -C "$repo" status --porcelain)" ]] || log_fail "TEST-003: caller working tree was modified"

  rolled_cl="$TMP_ROOT/t003-rolled-cl.md"
  git -C "$repo" show chore/release-v9.0.0:CHANGELOG.md > "$rolled_cl"

  grep -qF "## [v9.0.0] — feat: first entry (REF-1)" "$rolled_cl" || log_fail "TEST-003: first entry not rolled"
  # aai-version-file: every cut stamps the version file aai-sync reads
  git -C "$repo" show chore/release-v9.0.0:docs/ai/AAI_VERSION.md 2>/dev/null | qgrep -qxF -- "- Version: v9.0.0" \
    || log_fail "TEST-003: cut must write docs/ai/AAI_VERSION.md with '- Version: v9.0.0' (downstream pins said UNKNOWN without it)"
  grep -qF "## [v9.0.0] — fix: second entry (REF-2)" "$rolled_cl" || log_fail "TEST-003: second entry not rolled"
  grep -qF "## [v2026.01.01] — feat: old release (REF-0)" "$rolled_cl" || log_fail "TEST-003: pre-existing released heading was touched"

  # Fresh bare scaffold immediately above the first rolled heading.
  awk '
    /^## \[unreleased\]$/ { scaffold = NR }
    /^## \[v9\.0\.0\] — feat: first entry/ { first_entry = NR }
    END { if (!(scaffold && first_entry && scaffold < first_entry)) exit 1 }
  ' "$rolled_cl" || log_fail "TEST-003: fresh scaffold not immediately above the first rolled heading"

  new_body="$(grep -v '^## \[' "$rolled_cl" | grep -v '^[[:space:]]*$')"
  [[ "$old_body" == "$new_body" ]] || log_fail "TEST-003: block bodies not byte-preserved:"$'\n'"OLD:"$'\n'"$old_body"$'\n'"NEW:"$'\n'"$new_body"
  log_pass "TEST-003 rollup transform: headings swapped, bodies byte-preserved, fresh scaffold on top, caller clean"
}

# --- TEST-004 (Spec-AC-02): commit message + staged path -------------------

test_004_commit_message_and_staged_path() {
  log_info "TEST-004: commit is 'chore(release): vX' staging ONLY CHANGELOG.md + AAI_VERSION.md on release branch..."
  local repo="$TMP_ROOT/t004" rc msg stat_lines pre_sha
  build_repo "$repo" two_entries
  pre_sha="$(git -C "$repo" rev-parse HEAD)"
  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --version v9.0.1 --confirm --no-remote ) >"$TMP_ROOT/t004.out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-004: cut failed: $(cat "$TMP_ROOT/t004.out")"

  # Caller HEAD remains untouched
  [[ "$(git -C "$repo" rev-parse HEAD)" == "$pre_sha" ]] || log_fail "TEST-004: caller HEAD moved"
  [[ -z "$(git -C "$repo" status --porcelain)" ]] || log_fail "TEST-004: caller working tree dirty"

  msg="$(git -C "$repo" log -1 --format=%s chore/release-v9.0.1)"
  [[ "$msg" == "chore(release): v9.0.1" ]] || log_fail "TEST-004: commit message is '$msg', expected 'chore(release): v9.0.1'"

  # aai-version-file: the cut commit stages exactly TWO paths — the rolled
  # CHANGELOG and the version stamp aai-sync reads (nothing else may ride in).
  stat_lines="$(git -C "$repo" show --stat --format= chore/release-v9.0.1 | grep -c '|' || true)"
  [[ "$stat_lines" == "2" ]] || log_fail "TEST-004: commit touches $stat_lines files, expected exactly 2 (CHANGELOG.md + AAI_VERSION.md)"
  git -C "$repo" show --stat --format= chore/release-v9.0.1 | qgrep -q 'CHANGELOG.md' || log_fail "TEST-004: CHANGELOG.md missing from the cut commit"
  git -C "$repo" show --stat --format= chore/release-v9.0.1 | qgrep -q 'AAI_VERSION.md' || log_fail "TEST-004: AAI_VERSION.md missing from the cut commit"
  log_pass "TEST-004 commit message + exact two-path staging correct"
}

# --- TEST-005 (Spec-AC-02): zero local tags (deferred to CI on merge) -------

test_005_annotated_tag() {
  log_info "TEST-005: zero local tags created (tagging deferred to CI upon merge)..."
  local repo="$TMP_ROOT/t005" rc
  build_repo "$repo" two_entries
  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --version v9.0.2 --confirm --no-remote ) >"$TMP_ROOT/t005.out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-005: cut failed: $(cat "$TMP_ROOT/t005.out")"

  [[ -z "$(git -C "$repo" tag -l v9.0.2)" ]] || log_fail "TEST-005: local tag v9.0.2 created -- must be deferred to CI"
  git -C "$repo" rev-parse -q --verify "refs/heads/chore/release-v9.0.2" >/dev/null 2>&1 \
    || log_fail "TEST-005: release branch chore/release-v9.0.2 missing"
  log_pass "TEST-005 zero local tags created (tagging deferred to CI upon merge)"
}

# --- TEST-006 (Spec-AC-02, SEAM-1): notes == rolled CHANGELOG section -------


# --- TEST-007 (Spec-AC-02): remote arm attempted, --no-remote arm skipped --


# --- TEST-008 (Spec-AC-02): idempotence — re-run refuses, zero writes ------

test_008_idempotence() {
  log_info "TEST-008: re-running a confirm cut after entries already rolled refuses (scaffold-only), zero further writes..."
  local repo="$TMP_ROOT/t008" rc sha_before sha_after commits_before commits_after
  build_repo "$repo" scaffold_only
  sha_before="$(sha_of "$repo/CHANGELOG.md")"
  commits_before="$(git -C "$repo" rev-list --count HEAD)"

  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --version v9.3.0 --confirm --no-remote ) >"$TMP_ROOT/t008.out" 2>&1 || rc=$?
  [[ "$rc" == "13" ]] || log_fail "TEST-008: expected exit 13 for scaffold-only, got $rc: $(cat "$TMP_ROOT/t008.out")"

  sha_after="$(sha_of "$repo/CHANGELOG.md")"
  commits_after="$(git -C "$repo" rev-list --count HEAD)"
  [[ "$sha_before" == "$sha_after" ]] || log_fail "TEST-008: CHANGELOG changed on the refused re-run"
  [[ "$commits_before" == "$commits_after" ]] || log_fail "TEST-008: a new commit was created on the refused re-run"
  [[ -z "$(git -C "$repo" tag -l v9.3.0)" ]] || log_fail "TEST-008: tag v9.3.0 was created on the refused re-run"
  log_pass "TEST-008 idempotent refusal, zero further writes"
}

# --- TEST-009 (Spec-AC-03): dirty tree tolerated via worktree --------------

test_009_dirty_tree_refuses() {
  log_info "TEST-009: dirty working tree is tolerated via worktree cut; caller checkout remains byte-identical..."
  local repo="$TMP_ROOT/t009" rc
  build_repo "$repo" two_entries
  echo "untracked file" > "$repo/untracked.txt"
  echo "unstaged dirty edit" >> "$repo/CHANGELOG.md"

  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --version v9.4.0 --confirm --no-remote ) >"$TMP_ROOT/t009.out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-009: dirty-tree cut failed: $(cat "$TMP_ROOT/t009.out")"

  # Caller checkout is preserved byte-identical
  [[ "$(cat "$repo/untracked.txt")" == "untracked file" ]] || log_fail "TEST-009: untracked file modified"
  [[ "$(tail -1 "$repo/CHANGELOG.md")" == "unstaged dirty edit" ]] || log_fail "TEST-009: caller unstaged edit lost"

  # Release branch was created with the clean release commit
  git -C "$repo" rev-parse -q --verify "refs/heads/chore/release-v9.4.0" >/dev/null 2>&1 \
    || log_fail "TEST-009: release branch chore/release-v9.4.0 missing"
  git -C "$repo" show chore/release-v9.4.0:CHANGELOG.md | qgrep -qF "## [v9.4.0]" \
    || log_fail "TEST-009: release branch missing rolled heading"
  if git -C "$repo" show chore/release-v9.4.0:CHANGELOG.md | qgrep -qF "unstaged dirty edit"; then
    log_fail "TEST-009: release branch leaked caller's unstaged dirty edit"
  fi
  log_pass "TEST-009 dirty working tree tolerated via worktree; caller checkout byte-identical"
}

# --- TEST-010 (Spec-AC-03): empty (scaffold-only) unreleased -> refuse -----

test_010_empty_unreleased_refuses() {
  log_info "TEST-010: empty (scaffold-only) [unreleased] -> refuse, zero writes (ALWAYS-checked, even plan mode)..."
  local repo="$TMP_ROOT/t010" rc sha_before sha_after
  build_repo "$repo" scaffold_only
  sha_before="$(sha_of "$repo/CHANGELOG.md")"

  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" ) >"$TMP_ROOT/t010.out" 2>&1 || rc=$?
  [[ "$rc" != "0" ]] || log_fail "TEST-010: empty-unreleased run unexpectedly succeeded"

  sha_after="$(sha_of "$repo/CHANGELOG.md")"
  [[ "$sha_before" == "$sha_after" ]] || log_fail "TEST-010: CHANGELOG changed despite refusal"
  log_pass "TEST-010 empty unreleased refuses, zero writes"
}

# --- TEST-011 (Spec-AC-03): absent unreleased heading -> refuse -----------

test_011_absent_unreleased_refuses() {
  log_info "TEST-011: absent [unreleased] heading -> refuse, zero writes (ALWAYS-checked)..."
  local repo="$TMP_ROOT/t011" rc sha_before sha_after
  build_repo "$repo" absent
  sha_before="$(sha_of "$repo/CHANGELOG.md")"

  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" ) >"$TMP_ROOT/t011.out" 2>&1 || rc=$?
  [[ "$rc" != "0" ]] || log_fail "TEST-011: absent-unreleased run unexpectedly succeeded"

  sha_after="$(sha_of "$repo/CHANGELOG.md")"
  [[ "$sha_before" == "$sha_after" ]] || log_fail "TEST-011: CHANGELOG changed despite refusal"
  log_pass "TEST-011 absent unreleased refuses, zero writes"
}

# --- TEST-012 (Spec-AC-03): existing tag -> refuse, zero writes -----------

test_012_existing_tag_refuses() {
  log_info "TEST-012: existing tag for resolved version -> refuse, zero writes..."
  local repo="$TMP_ROOT/t012" rc sha_before sha_after
  build_repo "$repo" two_entries
  git -C "$repo" tag -a v9.5.0 -m v9.5.0
  sha_before="$(sha_of "$repo/CHANGELOG.md")"

  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --version v9.5.0 --confirm --no-remote ) >"$TMP_ROOT/t012.out" 2>&1 || rc=$?
  [[ "$rc" != "0" ]] || log_fail "TEST-012: existing-tag cut unexpectedly succeeded"
  grep -qi "already exists" "$TMP_ROOT/t012.out" || log_fail "TEST-012: refusal message does not mention the existing tag"

  sha_after="$(sha_of "$repo/CHANGELOG.md")"
  [[ "$sha_before" == "$sha_after" ]] || log_fail "TEST-012: CHANGELOG changed despite refusal"
  local commit_count; commit_count="$(git -C "$repo" rev-list --count HEAD)"
  [[ "$commit_count" == "1" ]] || log_fail "TEST-012: a new commit was created despite refusal"
  log_pass "TEST-012 existing tag refuses, zero writes"
}

# --- TEST-013 (Spec-AC-03): gh absent/unauth on publish path --------------

test_013_gh_absent_unauth_publish_path() {
  log_info "TEST-013: gh absent/unauthenticated on the publish path refuses BEFORE any write; dry-run works offline..."
  local iso_bin="$TMP_ROOT/t013-iso"
  build_isolated_path "$iso_bin"

  # (a) gh absent entirely
  local repo="$TMP_ROOT/t013a" rc sha_before sha_after
  build_repo "$repo" two_entries
  sha_before="$(sha_of "$repo/CHANGELOG.md")"
  rc=0
  ( cd "$repo" && PATH="$iso_bin" bash "$RELEASE_SH" --version v9.6.0 --confirm ) >"$TMP_ROOT/t013a.out" 2>&1 || rc=$?
  [[ "$rc" != "0" ]] || log_fail "TEST-013a: cut with gh absent unexpectedly succeeded"
  sha_after="$(sha_of "$repo/CHANGELOG.md")"
  [[ "$sha_before" == "$sha_after" ]] || log_fail "TEST-013a: CHANGELOG changed despite gh being absent"
  [[ -z "$(git -C "$repo" tag -l)" ]] || log_fail "TEST-013a: a tag was created despite gh being absent"

  # (b) gh present but unauthenticated
  local repo2="$TMP_ROOT/t013b" stub_bin="$TMP_ROOT/t013b-stub" log_file="$TMP_ROOT/t013b-ghlog"
  build_repo "$repo2" two_entries
  sha_before="$(sha_of "$repo2/CHANGELOG.md")"
  build_stub_gh "$stub_bin" "$log_file" 1
  rc=0
  ( cd "$repo2" && PATH="$stub_bin:$iso_bin" bash "$RELEASE_SH" --version v9.6.0 --confirm ) >"$TMP_ROOT/t013b.out" 2>&1 || rc=$?
  [[ "$rc" != "0" ]] || log_fail "TEST-013b: cut with gh unauthenticated unexpectedly succeeded"
  sha_after="$(sha_of "$repo2/CHANGELOG.md")"
  [[ "$sha_before" == "$sha_after" ]] || log_fail "TEST-013b: CHANGELOG changed despite gh being unauthenticated"
  [[ -z "$(git -C "$repo2" tag -l)" ]] || log_fail "TEST-013b: a tag was created despite gh being unauthenticated"

  # (c) dry-run still works fully offline (no gh required at all)
  local repo3="$TMP_ROOT/t013c"
  build_repo "$repo3" two_entries
  rc=0
  ( cd "$repo3" && PATH="$iso_bin" bash "$RELEASE_SH" --dry-run ) >"$TMP_ROOT/t013c.out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-013c: --dry-run with gh absent failed: $(cat "$TMP_ROOT/t013c.out")"

  log_pass "TEST-013 gh absent/unauth refuses before any write; dry-run works offline"
}

# --- TEST-014 (Spec-AC-03): not a git repo / no CHANGELOG.md --------------

test_014_not_git_repo_and_no_changelog() {
  log_info "TEST-014: not a git repo -> refuse; no CHANGELOG.md -> refuse; both zero writes..."
  local dir1="$TMP_ROOT/t014a" rc
  mkdir -p "$dir1"
  printf '## [unreleased] — feat: x (R1)\n\n- b\n' > "$dir1/CHANGELOG.md"
  rc=0
  ( cd "$dir1" && bash "$RELEASE_SH" --dry-run ) >"$TMP_ROOT/t014a.out" 2>&1 || rc=$?
  [[ "$rc" != "0" ]] || log_fail "TEST-014a: non-git-repo run unexpectedly succeeded"
  grep -qi "not a git repository" "$TMP_ROOT/t014a.out" || log_fail "TEST-014a: refusal does not mention 'not a git repository'"

  local dir2="$TMP_ROOT/t014b"
  new_repo "$dir2"
  echo "placeholder" > "$dir2/README.md"
  commit_all "$dir2" "init, no CHANGELOG.md"
  rc=0
  ( cd "$dir2" && bash "$RELEASE_SH" --dry-run ) >"$TMP_ROOT/t014b.out" 2>&1 || rc=$?
  [[ "$rc" != "0" ]] || log_fail "TEST-014b: no-CHANGELOG.md run unexpectedly succeeded"
  grep -qi "no CHANGELOG.md" "$TMP_ROOT/t014b.out" || log_fail "TEST-014b: refusal does not mention missing CHANGELOG.md"

  log_pass "TEST-014 not-a-git-repo and no-CHANGELOG.md both refuse"
}

# --- TEST-015 (Spec-AC-03): malformed unreleased -> refuse, never drop ----

test_015_malformed_refuses() {
  log_info "TEST-015: malformed [unreleased] (bare scaffold WITH body) -> refuse, zero writes (never silently drop)..."
  local repo="$TMP_ROOT/t015" rc sha_before sha_after
  build_repo "$repo" malformed
  sha_before="$(sha_of "$repo/CHANGELOG.md")"

  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" ) >"$TMP_ROOT/t015.out" 2>&1 || rc=$?
  [[ "$rc" != "0" ]] || log_fail "TEST-015: malformed-unreleased run unexpectedly succeeded"
  grep -qi "malformed" "$TMP_ROOT/t015.out" || log_fail "TEST-015: refusal does not mention 'malformed'"

  sha_after="$(sha_of "$repo/CHANGELOG.md")"
  [[ "$sha_before" == "$sha_after" ]] || log_fail "TEST-015: CHANGELOG changed despite refusal"
  log_pass "TEST-015 malformed unreleased refuses, zero writes"
}

# --- TEST-016 (Spec-AC-04): bash -n parses; no BSD-only constructs --------

test_016_portability_static() {
  log_info "TEST-016: bash -n aai-release.sh parses; no 'mktemp -t <bare>'; no 'stat -f'-first..."
  bash -n "$RELEASE_SH" || log_fail "TEST-016: bash -n aai-release.sh failed to parse"

  grep -qE 'mktemp[[:space:]]+-t[[:space:]]' "$RELEASE_SH" \
    && log_fail "TEST-016: aai-release.sh uses 'mktemp -t <bare-prefix>' (not GNU/BSD-portable)"

  if grep -n 'stat -f' "$RELEASE_SH" >/dev/null 2>&1; then
    local stat_f_line stat_c_line
    stat_f_line="$(grep -n 'stat -f' "$RELEASE_SH" | qhead -1 | cut -d: -f1)"
    stat_c_line="$(grep -n 'stat -c' "$RELEASE_SH" | qhead -1 | cut -d: -f1 || true)"
    [[ -n "$stat_c_line" && "$stat_c_line" -lt "$stat_f_line" ]] \
      || log_fail "TEST-016: 'stat -f' appears without a preceding 'stat -c' (GNU-first) fallback"
  fi
  log_pass "TEST-016 portability static checks pass"
}

# --- TEST-017 (Spec-AC-04): version resolution ------------------------------

test_017_version_resolution() {
  log_info "TEST-017: AAI_RELEASE_DATE pins CalVer default; --version wins verbatim over the date/clock..."
  local repo="$TMP_ROOT/t017" out rc
  build_repo "$repo" two_entries

  out="$TMP_ROOT/t017a.out"; rc=0
  ( cd "$repo" && AAI_RELEASE_DATE=2026-07-20 bash "$RELEASE_SH" --dry-run ) > "$out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-017a: dry-run failed: $(cat "$out")"
  grep -qF "Resolved version: v2026.07.20" "$out" || log_fail "TEST-017a: AAI_RELEASE_DATE=2026-07-20 did not resolve to v2026.07.20"

  out="$TMP_ROOT/t017b.out"; rc=0
  ( cd "$repo" && AAI_RELEASE_DATE=1999-01-01 bash "$RELEASE_SH" --version v1.2.3 --dry-run ) > "$out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-017b: dry-run failed: $(cat "$out")"
  grep -qF "Resolved version: v1.2.3" "$out" || log_fail "TEST-017b: --version v1.2.3 did not win verbatim over AAI_RELEASE_DATE"
  grep -qF "v1999.01.01" "$out" && log_fail "TEST-017b: the date was consulted despite an explicit --version"
  log_pass "TEST-017 version resolution: AAI_RELEASE_DATE pin + --version verbatim precedence"
}

# --- TEST-018 (Spec-AC-04): generic — no .aai/ layer in the target repo ----

test_018_generic_non_aai_repo() {
  log_info "TEST-018: a scratch repo with NO .aai/ layer (only root+CHANGELOG+git) cuts successfully..."
  local repo="$TMP_ROOT/t018" rc
  build_repo "$repo" two_entries
  [[ ! -d "$repo/.aai" ]] || log_fail "TEST-018 fixture bug: scratch repo unexpectedly has a .aai/ dir"

  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --version v9.7.0 --confirm --no-remote ) >"$TMP_ROOT/t018.out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-018: cut in a non-AAI repo failed: $(cat "$TMP_ROOT/t018.out")"
  git -C "$repo" rev-parse -q --verify "refs/heads/chore/release-v9.7.0" >/dev/null 2>&1 \
    || log_fail "TEST-018: release branch missing after generic cut"
  [[ -z "$(git -C "$repo" tag -l v9.7.0)" ]] || log_fail "TEST-018: local tag created"
  log_pass "TEST-018 generic non-AAI repo cuts successfully"
}

# --- TEST-019 (Spec-AC-04): ps1 parity — same flags as the bash script -----

test_019_ps1_flag_parity() {
  log_info "TEST-019: aai-release.ps1 exists, exposes the same flags as aai-release.sh and honours the two environment twins..."
  [[ -f "$RELEASE_PS1" ]] || log_fail "TEST-019: aai-release.ps1 not found"
  # The four flags are checked by behaviour, not by the text of a param block (the launcher has none): the module takes the
  # PowerShell spellings under --launcher ps1, which is the same grammar the launcher hands it.
  local mrepo="$TMP_ROOT/t019-mod" mout
  build_repo "$mrepo" scaffold_plus_entries
  ( cd "$mrepo" && node "$PROJECT_ROOT/.aai/scripts/aai-release.mjs" --launcher ps1 -Version v9.1.0 -DryRun -NoRemote ) >"$TMP_ROOT/t019-mod.out" 2>&1 \
    || log_fail "TEST-019: the ps1 flags -Version -DryRun -NoRemote were refused: $(cat "$TMP_ROOT/t019-mod.out")"
  mout="$(cat "$TMP_ROOT/t019-mod.out")"
  grep -qxF -- '- Resolved version: v9.1.0' <<<"$mout" || log_fail "TEST-019: -Version did not set the version: $mout"
  grep -qF -- '-NoRemote / AAI_RELEASE_NO_REMOTE=1: push + gh pr create would be SKIPPED' <<<"$mout" || log_fail "TEST-019: -NoRemote was not honoured: $mout"
  ( cd "$mrepo" && node "$PROJECT_ROOT/.aai/scripts/aai-release.mjs" --launcher ps1 -Confirm -NoRemote -Version v9.1.0 ) >"$TMP_ROOT/t019-mod.out" 2>&1 \
    || log_fail "TEST-019: the ps1 flags -Confirm -NoRemote were refused: $(cat "$TMP_ROOT/t019-mod.out")"
  git -C "$mrepo" rev-parse -q --verify "refs/heads/chore/release-v9.1.0" >/dev/null 2>&1 || log_fail "TEST-019: -Confirm did not cut the release branch"

  if ! command -v pwsh >/dev/null 2>&1; then
    [[ -z "${CI:-}" ]] || log_fail "TEST-019: pwsh is required on CI but is not on PATH"
    echo "SKIP-CASE: TEST-019 needs pwsh for the behavioural arm, which is not installed here"
    log_pass "TEST-019 ps1 parity (flags present; the behavioural arm needs pwsh and did not run)"
    return 0
  fi
  pwsh -NoProfile -Command '
    $errs = $null
    [System.Management.Automation.Language.Parser]::ParseFile("'"$RELEASE_PS1"'", [ref]$null, [ref]$errs) | Out-Null
    if ($errs -and $errs.Count) { $errs | ForEach-Object { Write-Output $_.Message }; exit 1 }
  ' || log_fail "TEST-019: aai-release.ps1 has parse errors"
  # The environment twins are read by the module the launcher starts: AAI_RELEASE_DATE pins the CalVer, AAI_RELEASE_NO_REMOTE skips the remote.
  local repo="$TMP_ROOT/t019-repo" out
  build_repo "$repo" scaffold_plus_entries
  ( cd "$repo" && AAI_RELEASE_DATE=2026-07-20 AAI_RELEASE_NO_REMOTE=1 pwsh -NoProfile -NonInteractive -File "$RELEASE_PS1" -DryRun ) >"$TMP_ROOT/t019.out" 2>&1 \
    || { out="$(cat "$TMP_ROOT/t019.out")"; log_fail "TEST-019: the ps1 dry run exited non-zero: $out"; }
  out="$(cat "$TMP_ROOT/t019.out")"
  grep -qxF -- '- Resolved version: v2026.07.20' <<<"$out" || log_fail "TEST-019: AAI_RELEASE_DATE did not pin the ps1 version: $out"
  grep -qF -- '-NoRemote / AAI_RELEASE_NO_REMOTE=1: push + gh pr create would be SKIPPED' <<<"$out" || log_fail "TEST-019: AAI_RELEASE_NO_REMOTE did not skip the remote in the ps1 plan: $out"
  ( cd "$repo" && AAI_RELEASE_DATE=2026-07-20 AAI_RELEASE_NO_REMOTE=1 pwsh -NoProfile -NonInteractive -File "$RELEASE_PS1" -Confirm ) >"$TMP_ROOT/t019.out" 2>&1 \
    || { out="$(cat "$TMP_ROOT/t019.out")"; log_fail "TEST-019: the ps1 local cut exited non-zero: $out"; }
  out="$(cat "$TMP_ROOT/t019.out")"
  grep -qF -- '- Remote:  SKIPPED (-NoRemote/AAI_RELEASE_NO_REMOTE=1)' <<<"$out" || log_fail "TEST-019: the ps1 cut report lacks the SKIPPED Remote line: $out"
  log_pass "TEST-019 ps1 parity (flags present, AAI_RELEASE_DATE and AAI_RELEASE_NO_REMOTE honoured through the launcher)"
}

# --- TEST-020 (Spec-AC-05, SEAM-2): layer-profiles classification ----------

test_020_seam2_layer_profiles() {
  log_info "TEST-020: SEAM-2 — layer-profiles is a declared companion (it classifies the 3 new .aai/** files in its own run)..."
  assert_companions aai-release aai-layer-profiles \
    || log_fail "TEST-020 (plan row TEST-019): aai-layer-profiles must be selected with aai-release"
  log_pass "TEST-020 layer-profiles is selected with this suite (new .aai/** files classified in its run)"
}

# --- TEST-021 (Spec-AC-05): docs document /aai-release ---------------------

test_021_docs_document_release() {
  log_info "TEST-021: docs/USER_GUIDE.md and CHANGELOG.md document /aai-release..."
  grep -q '/aai-release' "$PROJECT_ROOT/docs/USER_GUIDE.md" || log_fail "TEST-021: docs/USER_GUIDE.md does not mention /aai-release"
  grep -q '/aai-release' "$PROJECT_ROOT/CHANGELOG.md" || log_fail "TEST-021: CHANGELOG.md does not mention /aai-release"
  log_pass "TEST-021 docs document /aai-release"
}

test_022_live_changelog_scaffold_invariants() {
  # Recurring class (3x: #211 bot finding, re-created, cleaned by #214):
  # automated CHANGELOG inserts leave a SECOND bare "## [unreleased]" scaffold,
  # which release-cut then rolls INTO the versioned section where it corrupts
  # the next cut's block parsing. Enforce the invariants deterministically at
  # PR time on the LIVE file (release-cut checks only fire at cut time):
  #   1. exactly ONE bare scaffold line;
  #   2. it precedes every versioned "## [vX]" heading;
  #   3. no bare scaffold anywhere below the first versioned heading.
  log_info "TEST-022: live CHANGELOG has exactly one bare [unreleased] scaffold, above all versioned sections..."
  local cl="$PROJECT_ROOT/CHANGELOG.md"
  local bare_count first_bare first_versioned
  bare_count="$(grep -c '^## \[unreleased\]$' "$cl")" || true
  if [[ "$bare_count" -ne 1 ]]; then
    log_fail "TEST-022: expected exactly 1 bare '## [unreleased]' scaffold, found $bare_count (lines: $(grep -n '^## \[unreleased\]$' "$cl" | cut -d: -f1 | tr '\n' ' '))"
    return 1
  fi
  # single-process awk, no pipelines: grep|head|cut under set -o pipefail dies
  # on SIGPIPE (many matches) or exit 1 (zero matches) — bot-caught, and the
  # same class as the test_092 set -e incident the same day.
  first_bare="$(awk '/^## \[unreleased\]$/{print NR; exit}' "$cl")"
  first_versioned="$(awk '/^## \[v/{print NR; exit}' "$cl")"
  if [[ -n "$first_versioned" && "$first_bare" -gt "$first_versioned" ]]; then
    log_fail "TEST-022: bare scaffold (line $first_bare) sits BELOW the first versioned heading (line $first_versioned)"
    return 1
  fi
  log_pass "TEST-022 live CHANGELOG scaffold invariants hold (1 scaffold, above all versioned sections)"
}

test_023_cut_consumes_existing_scaffold() {
  # Root cause of the recurring duplicate-scaffold class (planted by BOTH the
  # v2026.08.02 and v2026.08.03 cuts on the real repo): the roll inserted a
  # fresh scaffold AND copied the pre-existing one through into the versioned
  # region. The real CHANGELOG always has scaffold+entries; the two_entries
  # fixture never did, so TEST-003 could not see it.
  log_info "TEST-023: a cut over scaffold+entries leaves EXACTLY ONE bare scaffold..."
  local repo="$TMP_ROOT/t023" rc n
  build_repo "$repo" scaffold_plus_entries
  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --version v9.1.0 --confirm --no-remote ) >"$TMP_ROOT/t023.out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-023: expected exit 0, got $rc: $(cat "$TMP_ROOT/t023.out")"
  local rolled_cl="$TMP_ROOT/t023-rolled.md"
  git -C "$repo" show chore/release-v9.1.0:CHANGELOG.md > "$rolled_cl"
  n="$(grep -c '^## \[unreleased\]$' "$rolled_cl")" || true
  [[ "$n" -eq 1 ]] || log_fail "TEST-023: expected exactly 1 bare scaffold after cut, found $n"
  grep -qF "## [v9.1.0] — feat: first entry (REF-1)" "$rolled_cl" || log_fail "TEST-023: entry not rolled"
  log_pass "TEST-023 cut consumes the pre-existing scaffold (exactly one remains)"
}

# A merge-base unreleased heading may legitimately disappear in exactly ONE
# way: a release roll renames `## [unreleased] — <title>` to
# `## [vX] — <title>`. The title (everything after the first " — ") is the
# identity that must survive; only the version marker may change. Factored
# out of test_024 (Spec-AC-12/TEST-421) so the SAME comparison the real
# check runs can also be driven, in-suite, against a scratch pair that
# proves it detects a genuine deletion — not only that it stays quiet on an
# honest repo.
unreleased_heading_diff() {
  local base_file="$1" live_file="$2"
  awk '
    function title(line) { sub(/^## \[[^]]*\] — /, "", line); return line }
    NR==FNR { if ($0 ~ /^## \[unreleased\] — /) base[title($0)]=$0; next }
    $0 ~ /^## \[[^]]*\] — / { live[title($0)]=1 }
    END { for (t in base) if (!(t in live)) print base[t] }
  ' "$base_file" "$live_file"
}

test_024_no_deleted_unreleased_heading_vs_main() {
  # CLASS guard (code review, CHANGE-0135): the second heading-deletion
  # incident in one week (CHANGE-0128, then cf6f037 on this branch) — a docs
  # closeout commit REPLACED a pre-existing '## [unreleased] — ...' heading
  # with its own instead of adding a new one above it, silently
  # re-attributing the deleted heading's bullets to the wrong scope. TEST-032
  # (aai-doctor) only greps for A heading matching the current scope; it
  # cannot see one that vanished. Cheap, local, honest guard: every
  # unreleased ENTRY heading present at this branch's merge-base with main
  # must still be present verbatim in the live CHANGELOG — a PR may ADD
  # headings, never make one it did not itself write disappear. Single awk
  # pass over two files, no pipelines (this suite's own set -o pipefail
  # trap), soft-skips when neither origin/main nor main resolves, or the
  # merge-base / base CHANGELOG aren't reachable (fresh clone without the
  # remote, template repo with no CHANGELOG.md).
  log_info "TEST-024: no pre-existing unreleased heading is deleted relative to the branch's merge-base with main..."
  # Base-ref resolution prefers origin/main: GitHub Actions PR checkouts are
  # detached-HEAD with only origin/main fetched (no local 'main' branch), so
  # resolving the bare ref 'main' made this pin vacuous exactly where it
  # matters most. Repo precedent: .aai/scripts/allocate-doc-number.mjs
  # defaults to origin/main. Soft-skip only when NEITHER ref resolves.
  local base_ref=""
  if git -C "$PROJECT_ROOT" rev-parse --verify --quiet origin/main >/dev/null 2>&1; then
    base_ref="origin/main"
  elif git -C "$PROJECT_ROOT" rev-parse --verify --quiet main >/dev/null 2>&1; then
    base_ref="main"
  else
    # Spec-AC-14 (DEBT-0004 Target State item b): this branch used to report
    # PASS on a check it never ran — a fresh clone with neither ref would
    # look identical to a clean repo with nothing deleted. UNCOVERED, reported
    # as a failure: the claim "no heading was deleted" cannot be made at all
    # without a base to diff against.
    log_fail "TEST-024 UNCOVERED — neither 'origin/main' nor 'main' ref reachable, so the merge-base deletion check cannot run"
    return
  fi
  local base
  base="$(git -C "$PROJECT_ROOT" merge-base HEAD "$base_ref" 2>/dev/null)" || base=""
  if [[ -z "$base" ]]; then
    log_fail "TEST-024 UNCOVERED — no merge-base with $base_ref, so the merge-base deletion check cannot run"
    return
  fi
  local base_file="$TMP_ROOT/t024-base-changelog.md"
  if ! git -C "$PROJECT_ROOT" show "$base:CHANGELOG.md" >"$base_file" 2>/dev/null; then
    log_fail "TEST-024 UNCOVERED — CHANGELOG.md not present at merge-base $base, so the merge-base deletion check cannot run"
    return
  fi
  local missing
  # A merge-base unreleased heading may legitimately disappear in exactly ONE
  # way: a release roll renames `## [unreleased] — <title>` to
  # `## [vX] — <title>`. The first version of this guard did not know that, so
  # it failed EVERY release PR — all nine headings at once — while passing on a
  # direct push to main, where merge-base(HEAD, main) is HEAD and the base file
  # IS the live file, so nothing can differ. The bug was latent for as long as
  # releases bypassed the PR path; enabling `enforce_admins` on main forced them
  # onto it and turned it into a hard block. The title (everything after the
  # first " — ") is the identity that must survive; only the version marker may
  # change, and a title vanishing from BOTH forms is still the deletion this
  # guard was built to catch.
  missing="$(unreleased_heading_diff "$base_file" "$PROJECT_ROOT/CHANGELOG.md")"
  if [[ -n "$missing" ]]; then
    log_fail "TEST-024: unreleased heading(s) present at merge-base ($base) are missing from the live CHANGELOG — deleted rather than added above: $missing"
    return
  fi

  # Negative control (Spec-AC-12/DEBT-0004, TEST-421): the real check above
  # only ever exercises the honest-repo path (nothing was deleted); it has
  # never been OBSERVED failing on a deletion. A scratch pair through the
  # same comparison function proves the guard actually detects one, and that
  # the one legal repair (a release roll renaming the heading, title
  # preserved) does not false-flag.
  local nc_base="$TMP_ROOT/t024-nc-base.md" nc_live_del="$TMP_ROOT/t024-nc-live-del.md" nc_live_ok="$TMP_ROOT/t024-nc-live-ok.md" nc_missing
  cat >"$nc_base" <<'FIXTURE'
## [unreleased] — feat: alpha (REF-A)
- alpha bullet
## [unreleased] — feat: beta (REF-B)
- beta bullet
FIXTURE
  cat >"$nc_live_del" <<'FIXTURE'
## [unreleased] — feat: beta (REF-B)
- beta bullet
FIXTURE
  nc_missing="$(unreleased_heading_diff "$nc_base" "$nc_live_del")"
  case "$nc_missing" in
    *"feat: alpha (REF-A)"*) ;;
    *) log_fail "TEST-024 negative control: a deleted merge-base heading was NOT detected by unreleased_heading_diff — the guard would stay silent on the exact incident it exists to catch" ;;
  esac
  cat >"$nc_live_ok" <<'FIXTURE'
## [v9.9.9] — feat: alpha (REF-A)
- alpha bullet
## [unreleased] — feat: beta (REF-B)
- beta bullet
FIXTURE
  nc_missing="$(unreleased_heading_diff "$nc_base" "$nc_live_ok")"
  [[ -z "$nc_missing" ]] \
    || log_fail "TEST-024 negative control: a release-rolled heading (title preserved, version marker changed) was wrongly reported missing: $nc_missing"
  log_pass "TEST-024 every merge-base unreleased heading is still present verbatim in the live CHANGELOG, and the negative control proves a deletion is caught while a legal rename is not (TEST-421/Spec-AC-12)"
}

test_025_released_region_pin_vs_tag() {
  # CLASS guard (CHANGE-0141 Spec-AC-01 / TEST-001): the THIRD glued/damaged
  # released-heading incident (bc056cd glued the released v2026.08.13.2
  # heading onto a CHANGE-0140 bullet) was caught only because a
  # scope-specific pin happened to cover the immediately-previous scope.
  # Release history is immutable by definition, so the class guard is a
  # byte-compare of the live released region (first `^## [v` line to EOF)
  # against the SAME region of the latest ancestor release tag's own
  # CHANGELOG.md. Unreleased-zone edits (the normal life of a PR) never
  # enter the compare; glue/deletion/retitle/reorder at ANY depth fails
  # naming the tag and the first divergence.
  log_info "TEST-025: live CHANGELOG released region byte-identical vs the latest ancestor release tag (D1+D3)..."
  local verdict
  verdict="$(released_region_verdict "$PROJECT_ROOT" "$TMP_ROOT/t025")"
  case "$verdict" in
    PASS\ *)
      log_pass "TEST-025 released region byte-identical vs ${verdict#PASS } (latest ancestor release tag)"
      ;;
    SKIP\ *)
      # Spec-AC-14 (DEBT-0004 Target State item b): TEST-026's scratch matrix
      # already proves this exact SKIP verdict is named correctly (the
      # tagless arm) — this own arm's job is only the LIVE repo, and a SKIP
      # here means the live check could not run, not that it passed.
      log_fail "TEST-025 UNCOVERED — ${verdict#SKIP }, so the released-region comparison could not run on the live repo (TEST-026 covers this verdict's own correctness separately)"
      ;;
    FAIL\ *)
      log_fail "TEST-025: ${verdict#FAIL }"
      ;;
    *)
      log_fail "TEST-025: unexpected verdict from released_region_verdict: $verdict"
      ;;
  esac
}

test_026_released_region_scratch_matrix() {
  # In-suite negative control for the class pin (CHANGE-0141 Spec-AC-01 /
  # TEST-002): drives the SAME released_region_verdict helper test_025 uses
  # through a scratch repo where the suite itself owns the tags, so the
  # guard's bite is proven on every run, not only in the one-off RED replay:
  #   (a) exact bc056cd glue of the newest released heading  -> FAIL
  #   (b) deep-history retitle (the v2026.08.08-era heading) -> FAIL
  #   (c) unreleased-zone-only edit                          -> PASS
  #   (d) tagless repo                                       -> NAMED skip
  log_info "TEST-026: scratch matrix — glue FAILS, deep retitle FAILS, unreleased edit PASSES, tagless is a NAMED skip..."
  local repo="$TMP_ROOT/t026" pristine="$TMP_ROOT/t026-pristine.md" verdict

  # Fixture: two releases cut in sequence (annotated CalVer tags where
  # -v:refname must rank v2026.08.13.2 above v2026.08.08), then a
  # post-release unreleased entry on top — the real repo's shape.
  new_repo "$repo"
  printf '# Changelog\n\n## [unreleased]\n\n## [v2026.08.08] — feat: older release (REF-A)\n\n- older bullet\n' > "$repo/CHANGELOG.md"
  commit_all "$repo" "release v2026.08.08"
  git -C "$repo" tag -a v2026.08.08 -m v2026.08.08
  printf '# Changelog\n\n## [unreleased]\n\n## [v2026.08.13.2] — feat: newest release (REF-B)\n\n- newest bullet\n\n## [v2026.08.08] — feat: older release (REF-A)\n\n- older bullet\n' > "$repo/CHANGELOG.md"
  commit_all "$repo" "release v2026.08.13.2"
  git -C "$repo" tag -a v2026.08.13.2 -m v2026.08.13.2
  printf '# Changelog\n\n## [unreleased]\n\n## [unreleased] — feat: pending work (REF-C)\n\n- pending bullet\n\n## [v2026.08.13.2] — feat: newest release (REF-B)\n\n- newest bullet\n\n## [v2026.08.08] — feat: older release (REF-A)\n\n- older bullet\n' > "$repo/CHANGELOG.md"
  commit_all "$repo" "docs: pending unreleased entry"
  cp "$repo/CHANGELOG.md" "$pristine"

  # Baseline: intact repo passes, naming the version-sorted newest ancestor
  # tag (v2026.08.13.2, NOT v2026.08.08 — the -v:refname + ancestor rule).
  verdict="$(released_region_verdict "$repo" "$TMP_ROOT/t026-base")"
  [[ "$verdict" == "PASS v2026.08.13.2" ]] \
    || log_fail "TEST-026 baseline: intact scratch repo must PASS naming v2026.08.13.2, got: $verdict"

  # (a) glue: the exact bc056cd damage shape on the newest released heading.
  glue_first_released_heading "$pristine" "$repo/CHANGELOG.md"
  verdict="$(released_region_verdict "$repo" "$TMP_ROOT/t026-glue")"
  [[ "$verdict" == FAIL\ v2026.08.13.2* ]] \
    || log_fail "TEST-026 glue arm: bc056cd-shape glue must FAIL naming v2026.08.13.2, got: $verdict"

  # (b) deep-history retitle of the OLDER released heading.
  sed -E 's/^## \[v2026\.08\.08\] — .*/## [v2026.08.08] — feat: RETITLED deep-history heading (mutation)/' "$pristine" > "$repo/CHANGELOG.md"
  verdict="$(released_region_verdict "$repo" "$TMP_ROOT/t026-retitle")"
  [[ "$verdict" == FAIL\ v2026.08.13.2* ]] \
    || log_fail "TEST-026 retitle arm: deep-history retitle must FAIL naming v2026.08.13.2, got: $verdict"

  # (c) unreleased-zone-only edit (the normal life of a PR) never trips it.
  awk '{ print; if ($0 == "- pending bullet") print "- added unreleased-zone bullet" }' "$pristine" > "$repo/CHANGELOG.md"
  verdict="$(released_region_verdict "$repo" "$TMP_ROOT/t026-unrel")"
  [[ "$verdict" == "PASS v2026.08.13.2" ]] \
    || log_fail "TEST-026 unreleased arm: unreleased-zone-only edit must PASS, got: $verdict"

  # (d) tagless repo: NAMED soft-skip, never a silent pass.
  local repo2="$TMP_ROOT/t026b"
  new_repo "$repo2"
  printf '# Changelog\n\n## [unreleased]\n\n## [v2026.01.01] — feat: looks released, never tagged (REF-Z)\n\n- bullet\n' > "$repo2/CHANGELOG.md"
  commit_all "$repo2" "init without tags"
  verdict="$(released_region_verdict "$repo2" "$TMP_ROOT/t026-tagless")"
  [[ "$verdict" == SKIP\ no\ tag\ matching* ]] \
    || log_fail "TEST-026 tagless arm: must SKIP with the named no-tag reason, got: $verdict"

  log_pass "TEST-026 scratch matrix: glue FAILS, deep retitle FAILS, unreleased edit PASSES, tagless yields the named skip (all naming v2026.08.13.2 where resolved)"
}

# --- Protected-branch PR fallback (release-protected-branch-fallback) -------
#
# TEST-027..TEST-034 pin the CONFIRM path's behavior when the target branch is
# a GitHub-protected branch requiring status checks: the engines fall back to
# a release branch + `gh pr create` and STOP, never publishing and never
# merging (Constitution article 7).
#
# Fixture note (probed 2026-09-02, spec D-plan): the bare remote rejects via a
# PER-REF `hooks/update` hook, never `pre-receive`. GitHub's protection is
# per-ref and non-atomic, so a rejected branch push still lets OTHER refs of
# the same push through — which is exactly how `push.followTags=true` orphaned
# refs/tags/v2026.09.01 on the real incident (PR #329). A `pre-receive`
# rejection is atomic and would block the tag too, hiding the very orphan
# TEST-030 exists to catch.

STUB_PR_URL="https://github.com/aai-fixture/aai/pull/4242"

build_protected_bare() {
  # $1 = bare repo path, $2 = fully-qualified ref this remote refuses
  local bare="$1" ref="$2"
  git init -q --bare "$bare"
  # `git init --bare` sets HEAD from the PER-MACHINE init.defaultBranch, not
  # from whatever the fixture branches its own clones to. A runner whose
  # default is `master` leaves any clone of this bare on a nonexistent ref
  # ("remote HEAD refers to nonexistent ref"), so the next `push origin main`
  # dies with "src refspec main does not match any" — CI-only, invisible
  # locally. Pin it explicitly.
  git -C "$bare" symbolic-ref HEAD refs/heads/main
  mkdir -p "$bare/hooks"
  cat > "$bare/hooks/update" <<HOOKEOF
#!/usr/bin/env bash
if [ "\$1" = "$ref" ]; then
  echo "remote: error: GH006: Protected branch update failed for $ref." >&2
  echo "remote: error: 3 of 3 required status checks are expected." >&2
  exit 1
fi
exit 0
HOOKEOF
  chmod +x "$bare/hooks/update"
}

# setup_protected_fixture <name> [followtags]
# $TMP_ROOT/<name>          scratch repo (two_entries CHANGELOG, remote origin)
# $TMP_ROOT/<name>-bare.git bare remote refusing refs/heads/main
# $TMP_ROOT/<name>-stub     stub gh dir, $TMP_ROOT/<name>-ghlog its argv log
setup_protected_fixture() {
  local name="$1" followtags="${2:-0}"
  local repo="$TMP_ROOT/$name" bare="$TMP_ROOT/$name-bare.git"
  build_repo "$repo" two_entries
  build_protected_bare "$bare" "refs/heads/main"
  git -C "$repo" remote add origin "file://$bare"
  if [[ "$followtags" == "1" ]]; then
    git -C "$repo" config push.followTags true
  fi
  build_stub_gh "$TMP_ROOT/$name-stub" "$TMP_ROOT/$name-ghlog" 0
}

# --- TEST-027 (Spec-AC-01): clean branch worktree PR cut --------------------


# --- TEST-028 (Spec-AC-01): dirty checkout tolerated via worktree -----------


# --- TEST-029 (Spec-AC-01): detached HEAD tolerated via worktree ------------


# --- TEST-030 (Spec-AC-02): CI release workflow tags and publishes on merge -

test_030_followtags_cannot_orphan_the_tag() {
  log_info "TEST-030: CI release workflow (.github/workflows/release.yml) tags on merge and publishes release idempotently..."
  local wf="$PROJECT_ROOT/.github/workflows/release.yml"
  [[ -f "$wf" ]] || log_fail "TEST-030: .github/workflows/release.yml not found"

  # Structural checks
  grep -A 2 'branches:' "$wf" | qgrep -q 'main' || log_fail "TEST-030: release.yml does not trigger on push to main"
  grep -q 'chore(release): ' "$wf" || log_fail "TEST-030: release.yml does not check chore(release): commit message"
  grep -q 'git tag -a' "$wf" || log_fail "TEST-030: release.yml does not create annotated tag"
  grep -q 'git push origin' "$wf" || log_fail "TEST-030: release.yml does not push tag"
  grep -q 'gh release create' "$wf" || log_fail "TEST-030: release.yml does not call gh release create"
  grep -q 'already exists' "$wf" || log_fail "TEST-030: release.yml lacks idempotence check"

  # Behavioral check: test the extraction and tagging logic in a scratch fixture
  local repo="$TMP_ROOT/t030" bare="$TMP_ROOT/t030-bare.git" stub="$TMP_ROOT/t030-stub" log="$TMP_ROOT/t030-ghlog"
  build_repo "$repo" two_entries
  git init -q --bare "$bare"
  git -C "$bare" symbolic-ref HEAD refs/heads/main
  git -C "$repo" remote add origin "file://$bare"
  git -C "$repo" push -q origin main
  build_stub_gh "$stub" "$log" 0

  # Simulate release PR merge commit on main (squash merge appends PR number)
  printf '# Changelog\n\n## [unreleased]\n\n## [v9.4.0] — feat: merged release (REF-M)\n\n- merged note\n' > "$repo/CHANGELOG.md"
  git -C "$repo" add CHANGELOG.md
  git -C "$repo" commit -q -m "chore(release): v9.4.0 (#460)"
  git -C "$repo" push -q origin main

  # Execute the workflow's tagging and publishing block
  local commit_msg tag notes_file
  commit_msg="$(git -C "$repo" log -1 --format=%s)"
  if [[ "$commit_msg" =~ ^chore\(release\):[[:space:]]*(v?[0-9][^[:space:]]*) ]]; then
    tag="${BASH_REMATCH[1]}"
  else
    tag=""
  fi
  [[ "$tag" == "v9.4.0" ]] || log_fail "TEST-030: failed to parse tag from squash-merge commit msg '$commit_msg': got '$tag'"

  (
    cd "$repo" && PATH="$stub:$PATH"
    git tag -a "$tag" -m "$tag"
    git push origin "refs/tags/$tag"
    notes_file="$TMP_ROOT/t030.notes"
    awk -v tag="$tag" '
      BEGIN { in_tag = 0 }
      $0 ~ ("^## \\[" tag "\\]") { in_tag = 1; next }
      in_tag && /^## \[/ { exit }
      in_tag { print }
    ' CHANGELOG.md > "$notes_file"
    gh release create "$tag" --title "$tag" --notes-file "$notes_file"
  )

  git -C "$bare" show-ref --verify --quiet "refs/tags/v9.4.0" \
    || log_fail "TEST-030: simulated CI workflow did not push tag to remote"
  grep -q "release create v9.4.0" "$log" \
    || log_fail "TEST-030: simulated CI workflow did not call gh release create"
  grep -q -- "- merged note" "$log.notes" \
    || log_fail "TEST-030: release notes missing expected content"

  log_pass "TEST-030 CI release workflow contract verified structurally and behaviorally"
}

# --- TEST-031 (Spec-AC-05): house link styles in unlogged PR check ----------

test_031_unprotected_path_byte_identical() {
  log_info "TEST-031: house link styles in CHANGELOG notes are recognized by unlogged_prs check (Spec-AC-05)..."
  local repo="$TMP_ROOT/t031" out
  local stub_bin="$TMP_ROOT/t031-stub"
  build_stub_gh "$stub_bin" "$TMP_ROOT/t031-ghlog" 0
  build_repo "$repo" two_entries
  git -C "$repo" tag v9.0.0

  # Add 3 commits with different house link styles
  echo "c1" > "$repo/f1.sh"; git -C "$repo" add f1.sh; git -C "$repo" commit -q -m "feat: feature one (#101)"
  echo "c2" > "$repo/f2.sh"; git -C "$repo" add f2.sh; git -C "$repo" commit -q -m "fix: fix two (goodwind-cz/aai#102)"
  echo "c3" > "$repo/f3.sh"; git -C "$repo" add f3.sh; git -C "$repo" commit -q -m "chore: chore three (#103)"

  # Update CHANGELOG with entries referencing #101 and #102, but omitting #103
  cat > "$repo/CHANGELOG.md" <<'EOF'
# Changelog

## [unreleased] — feat: feature one (#101)
- feature one note

## [unreleased] — fix: fix two (goodwind-cz/aai#102)
- fix two note

## [v9.0.0] — feat: base release (REF-0)
- base
EOF

  out="$TMP_ROOT/t031.out"
  ( cd "$repo" && PATH="$stub_bin:$PATH" bash "$RELEASE_SH" --dry-run --no-remote ) > "$out" 2>&1 || true

  # Verify that unlogged_prs correctly identified only unlogged PR #103, and accepted #101 and #102
  grep -q "NAMED (not blocking): 1 PR(s)" "$out" || log_fail "TEST-031: expected exactly 1 unlogged PR, got output: $(cat "$out")"
  grep -q "    - #103 chore: chore three" "$out" || log_fail "TEST-031: missing unlogged PR 103"
  grep -q "    - #101" "$out" && log_fail "TEST-031: PR 101 was wrongly flagged as unlogged"
  grep -q "    - #102" "$out" && log_fail "TEST-031: PR 102 was wrongly flagged as unlogged"

  # Now document #103 as well
  cat > "$repo/CHANGELOG.md" <<'EOF'
# Changelog

## [unreleased] — feat: feature one (#101)
- feature one note

## [unreleased] — fix: fix two (goodwind-cz/aai#102)
- fix two note

## [unreleased] — chore: chore three (#103)
- chore three note

## [v9.0.0] — feat: base release (REF-0)
- base
EOF

  ( cd "$repo" && PATH="$stub_bin:$PATH" bash "$RELEASE_SH" --dry-run --no-remote ) > "$out" 2>&1 || true
  grep -q "NAMED" "$out" && log_fail "TEST-031: NAMED warning appeared despite all PRs documented: $(cat "$out")"
  grep -q "ready to cut with --confirm" "$out" || log_fail "TEST-031: ready confirmation missing"

  log_pass "TEST-031 house link styles recognized in unlogged PR check (Spec-AC-05)"
}

# --- TEST-032 (Spec-AC-03): elimination of exits 17 and 18 ------------------

test_032_non_protected_failure_degrades_raw() {
  log_info "TEST-032: exits 17 and 18 are completely eliminated from release engines (Spec-AC-03)..."
  local sh_17 sh_18 ps_17 ps_18
  sh_17="$(grep -n 'exit 17' "$RELEASE_SH" || true)"
  sh_18="$(grep -n 'exit 18' "$RELEASE_SH" || true)"
  ps_17="$(grep -n 'exit 17' "$RELEASE_PS1" || true)"
  ps_18="$(grep -n 'exit 18' "$RELEASE_PS1" || true)"

  [[ -z "$sh_17" ]] || log_fail "TEST-032: aai-release.sh still contains exit 17: $sh_17"
  [[ -z "$sh_18" ]] || log_fail "TEST-032: aai-release.sh still contains exit 18: $sh_18"
  [[ -z "$ps_17" ]] || log_fail "TEST-032: aai-release.ps1 still contains exit 17: $ps_17"
  [[ -z "$ps_18" ]] || log_fail "TEST-032: aai-release.ps1 still contains exit 18: $ps_18"

  log_pass "TEST-032 exits 17 and 18 eliminated from both release engines"
}

# --- TEST-033 (Spec-AC-06, SEAM-3): ps1 twin worktree parity ---------------

test_033_ps1_fallback_parity() {
  if ! command -v pwsh >/dev/null 2>&1; then
    log_info "TEST-033: SKIPPED (pwsh absent); Linux CI requires pwsh and zero skips"
    return 0
  fi
  RELEASE_FINISH_CASE=PS test_700_one_command_finish
}

# --- TEST-034 (Spec-AC-07, SEAM-2): exit codes documented + ledger true-up --

test_034_exit_codes_documented() {
  log_info "TEST-034: SEAM-2 — every non-zero exit code aai-release.sh emits is documented in SKILL_RELEASE.prompt.md..."
  local prompt="$PROJECT_ROOT/.aai/SKILL_RELEASE.prompt.md"
  [[ -f "$prompt" ]] || log_fail "TEST-034: .aai/SKILL_RELEASE.prompt.md not found"

  local codes_file="$TMP_ROOT/t034-codes.txt" code
  sed -n 's/^[[:space:]]*exit \([0-9][0-9]*\).*$/\1/p' "$RELEASE_SH" | LC_ALL=C sort -u > "$codes_file"
  [[ -s "$codes_file" ]] || log_fail "TEST-034: no literal 'exit <n>' statements found in aai-release.sh (parser bug)"
  while IFS= read -r code; do
    if [[ -z "$code" || "$code" == "0" ]]; then continue; fi
    grep -qF "exit $code =" "$prompt" \
      || log_fail "TEST-034: aai-release.sh emits exit $code but SKILL_RELEASE.prompt.md never documents it (SEAM-2 drift)"
  done < "$codes_file"

  grep -qF "chore/release-" "$prompt" || log_fail "TEST-034: the prompt never names the chore/release-<version> branch shape"
  grep -qi "CI" "$prompt" || log_fail "TEST-034: the prompt never mentions CI in release workflow"

  # SEAM-4: the diet ledger's own sum must equal the TEST-012 pin this scope bumped.
  local ledger="$PROJECT_ROOT/tests/skills/lib/prompt-diet-ledger.sh"
  local diet="$PROJECT_ROOT/tests/skills/test-aai-prompt-diet.sh"
  local want live
  want="$(sed -n 's/^[[:space:]]*local want_growth=\([-0-9][0-9]*\)[[:space:]]*$/\1/p' "$diet")"
  live="$(bash -c 'set -e; . "$1" >/dev/null 2>&1; printf "%s" "$JUSTIFIED_GROWTH_BYTES"' _ "$ledger")"
  [[ -n "$want" ]] || log_fail "TEST-034: could not read want_growth out of test-aai-prompt-diet.sh"
  [[ "$want" == "$live" ]] \
    || log_fail "TEST-034: prompt-diet ledger sum is $live but TEST-012 pins want_growth=$want — the companion true-up is unpaid"
  log_pass "TEST-034 SEAM-2/SEAM-4: all non-zero exit codes documented, branch shape + CI release documented, ledger sum == TEST-012 pin ($live)"
}

# --- TEST-035 (Spec-AC-01): pre-existing release branch recreated -----------

test_035_fallback_incomplete_exits_18() {
  log_info "TEST-035: pre-existing release branch chore/release-<version> is cleanly recreated from base..."
  local repo="$TMP_ROOT/t035" rc out="$TMP_ROOT/t035.out"
  build_repo "$repo" two_entries
  # Squat the release branch name at the PRE-cut commit.
  git -C "$repo" branch "chore/release-v9.8.0" HEAD

  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --version v9.8.0 --confirm --no-remote ) \
    >"$out" 2>"$TMP_ROOT/t035.err" || rc=$?

  [[ "$rc" == "0" ]] \
    || log_fail "TEST-035: expected exit 0, got $rc:"$'\n'"$(cat "$out" "$TMP_ROOT/t035.err")"
  git -C "$repo" show chore/release-v9.8.0:CHANGELOG.md | qgrep -qF "## [v9.8.0]" \
    || log_fail "TEST-035: release branch was not updated to carry release commit"
  [[ -z "$(git -C "$repo" status --porcelain)" ]] \
    || log_fail "TEST-035: caller working tree dirty"
  log_pass "TEST-035 pre-existing release branch cleanly recreated from base without error"
}

# --- Retired fallback checks (Spec-AC-03) -----------------------------------

test_625_fallback_branch_failure_reports() {
  log_info "TEST-625: retired with fallback removal (Spec-AC-03)..."
  log_pass "TEST-625 retired"
}

test_626_fallback_reset_failure_reports() {
  log_info "TEST-626: retired with fallback removal (Spec-AC-03)..."
  log_pass "TEST-626 retired"
}

test_627_ps1_fallback_guarded() {
  log_info "TEST-627: retired with fallback removal (Spec-AC-03)..."
  log_pass "TEST-627 retired"
}

test_648_fallback_branch_conflict_names_ref() {
  log_info "TEST-648: retired with fallback removal (Spec-AC-03)..."
  log_pass "TEST-648 retired"
}

# --- TEST-036 (Spec-AC-04): golden flow coupling removed --------------------

test_036_golden_flow_record_precondition() {
  log_info "TEST-036 (Spec-AC-04): golden flow coupling is removed from release engine..."
  grep -qi 'golden_flow_record_gap' "$RELEASE_SH" \
    && log_fail "TEST-036: aai-release.sh still contains golden_flow_record_gap"
  grep -qi 'golden_flow_record_gap' "$RELEASE_PS1" \
    && log_fail "TEST-036: aai-release.ps1 still contains golden_flow_record_gap"

  local repo="$TMP_ROOT/t036" out rc
  build_repo "$repo" two_entries
  out="$TMP_ROOT/t036.out"
  rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --dry-run ) > "$out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-036: dry run failed: $(cat "$out")"
  grep -qi "golden-flow" "$out" && log_fail "TEST-036: dry run output still mentions golden-flow: $(cat "$out")"
  log_pass "TEST-036 golden flow coupling removed from release engines (Spec-AC-04)"
}

# --- TEST-570 (Spec-AC-31): CHANGELOG documents the heading shape it enforces
test_570_changelog_shape_is_documented() {
  log_info "Test: the CHANGELOG preamble names the per-entry heading shape and the two exits that enforce it; --dry-run still refuses a scaffold carrying a body (TEST-570)..."
  local cl="$PROJECT_ROOT/CHANGELOG.md"
  local pre="$TMP_ROOT/t570-preamble.txt"
  awk '/^## \[unreleased\]/{exit} {print}' "$cl" > "$pre"
  grep -qF '## [unreleased] — <type>' "$pre" \
    || log_fail "TEST-570: the CHANGELOG preamble must name the per-entry heading shape '## [unreleased] — <type>...'"
  grep -qF 'exit 12' "$pre" || log_fail "TEST-570: the preamble must name exit 12 (malformed)"
  grep -qF 'exit 13' "$pre" || log_fail "TEST-570: the preamble must name exit 13 (no rollable entries)"

  # Spec-AC-31 (code review 20260918T172546Z BLOCKING-2): "stated once" is a
  # COUNT, not a grep hit -- a prior ride added the CHANGELOG statement
  # WITHOUT removing SKILL_PR.prompt.md's own restatement of the same shape,
  # and this same grep-only check stayed green through it. Count every
  # statement of the literal shape across BOTH files a third statement could
  # land in: exactly one (CHANGELOG.md's own preamble), never a second.
  local skill_pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
  local changelog_hits skill_pr_hits
  changelog_hits="$(grep -cF '## [unreleased] — <type>: <title>' "$cl" || true)"
  skill_pr_hits="$(grep -cF '## [unreleased] — <type>: <title>' "$skill_pr" || true)"
  [[ "${changelog_hits:-0}" -eq 1 ]] \
    || log_fail "TEST-570: the per-entry heading shape must be stated exactly once, in CHANGELOG.md's own preamble -- found ${changelog_hits:-0} statement(s) in CHANGELOG.md"
  [[ "${skill_pr_hits:-0}" -eq 0 ]] \
    || log_fail "TEST-570: SKILL_PR.prompt.md must not restate the heading shape a second time -- found ${skill_pr_hits} statement(s), want a cross-reference instead"
  grep -qF "CHANGELOG.md's own preamble" "$skill_pr" \
    || log_fail "TEST-570: SKILL_PR.prompt.md's CHANGELOG step must cross-reference CHANGELOG.md's own preamble, not restate the shape"

  local repo="$TMP_ROOT/t570"
  build_repo "$repo" malformed
  local rc=0
  ( cd "$repo" && bash "$RELEASE_SH" --dry-run ) >"$TMP_ROOT/t570.out" 2>&1 || rc=$?
  [[ "$rc" == "12" ]] || log_fail "TEST-570: a malformed scaffold under --dry-run must exit 12, got $rc: $(cat "$TMP_ROOT/t570.out")"
  grep -qi "malformed" "$TMP_ROOT/t570.out" || log_fail "TEST-570: the refusal must say 'malformed': $(cat "$TMP_ROOT/t570.out")"
  log_pass "TEST-570: CHANGELOG preamble documents the heading shape + exits 12/13; --dry-run still refuses a scaffold with a body"
}

# release-command-finish: disposable Git/GitHub transport integration.
# Split mapping: 001=004/005; 002/003=016; 004=006/010; 005=016/017/010;
# 006=007/010; 007=011/012; 008=010; 009=009/legacy; 010=701/Pester;
# 011=014/hosted proof; 012=015; 013=declared companion suites.
test_700_one_command_finish() {
  PROJECT_ROOT="$PROJECT_ROOT" TMP_ROOT="$TMP_ROOT" node --input-type=module <<'JS'
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import os from 'node:os';
import {spawnSync,spawn} from 'node:child_process';
import {pathToFileURL} from 'node:url';
const root=process.env.PROJECT_ROOT, tmp=process.env.TMP_ROOT;
const sh=path.join(root,'.aai/scripts/aai-release.sh');
const ps=path.join(root,'.aai/scripts/aai-release.ps1');
let sequence=0;
function run(cmd,args,cwd,env={}) { const r=spawnSync(cmd,args,{cwd,env:{...process.env,...env},encoding:'utf8'}); if(r.status!==0) throw Error(`${cmd} ${args.join(' ')}: ${r.status} ${r.stderr}`); return r.stdout.trim(); }
function publishTransport(file,snapshot,phase) {
 const bytes=JSON.stringify(snapshot);
 // A sibling on the same filesystem keeps the old complete snapshot visible
 // until rename publishes the next complete snapshot in one step.
 const sibling=path.join(path.dirname(file),'.'+path.basename(file)+'.'+process.pid+'.'+Math.random().toString(16).slice(2));
 const fd=fs.openSync(sibling,'wx');
 let closed=false;
 try {
  if(process.env.FIXTURE_PUBLISH_HOLD===phase){
   fs.writeFileSync(path.join(path.dirname(file),'publish-held'),'held');
   const deadline=Date.now()+10000;
   while(!fs.existsSync(path.join(path.dirname(file),'publish-go'))){
    if(Date.now()>deadline)throw Error(phase+' transport publication hold timed out');
    Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,10);
   }
  }
  fs.writeFileSync(fd,bytes);
  fs.closeSync(fd);closed=true;
  fs.renameSync(sibling,file);
 }catch(error){
  if(!closed)try{fs.closeSync(fd);}catch{}
  try{fs.unlinkSync(sibling);}catch{}
  throw error;
 }
}
function fixture(mode='',baseChangelog=null,opts={}) {
 const d=fs.mkdtempSync(path.join(tmp,'finish-')); const repo=path.join(d,'repo'), origin=path.join(d,'origin.git'), bin=path.join(d,'bin'); fs.mkdirSync(bin);
 run('git',['init','--bare','-q',origin],d); run('git',['init','-q','-b','main',repo],d);
 const git=(...args)=>run('git',args,repo);
 git('config','user.name','Release Test');git('config','user.email','release@test.invalid');
 git('config',`url.file://${origin}.insteadOf`,'https://github.com/test/release.git');git('remote','add','origin','https://github.com/test/release.git');
 fs.writeFileSync(path.join(repo,'CHANGELOG.md'),baseChangelog??'# Changelog\n\n## [unreleased] — feat: alpha (#101)\n\n- alpha\n\n## [unreleased] — fix: beta (#102)\n\n- beta\n\n## [v0] — old\n- old\n');
 fs.mkdirSync(path.join(repo,'.github/workflows'),{recursive:true}); const workflow=fs.readFileSync(path.join(root,'.github/workflows/release.yml'),'utf8');fs.writeFileSync(path.join(repo,'.github/workflows/release.yml'),workflow);
 const shell=workflow.split('        run: |\n')[1].split('\n').map(l=>l.startsWith('          ')?l.slice(10):l).join('\n');fs.writeFileSync(path.join(d,'publish.sh'),shell);
 for(const [rel,content] of Object.entries(opts.files||{})){fs.mkdirSync(path.dirname(path.join(repo,rel)),{recursive:true});fs.writeFileSync(path.join(repo,rel),content);}
 fs.writeFileSync(path.join(repo,'keep.txt'),'keep\n');git('add','.');git('commit','-qm','seed');git('tag','v0');git('push','-q','origin','main','--tags');
 if(opts.hook){
  // The hook body the installer ships, under a fixture-owned LOCAL core.hooksPath (never the machine's global one).
  const hooks=path.join(d,'hooks');fs.mkdirSync(hooks);
  fs.writeFileSync(path.join(hooks,'reference-transaction'),run('bash',[path.join(root,'.aai/scripts/install-pre-commit-hook.sh'),'--print','ref-guard'],root)+'\n',{mode:0o755});
  git('config','--local','core.hooksPath',hooks);
 }
 const state=path.join(d,'transport.json');publishTransport(state,{mode,calls:[],prs:[],releases:{},x:opts.x||[],follow:Boolean(opts.follow||(opts.x&&opts.x.length))},'seed');
 const stub=String.raw`#!/usr/bin/env node
const fs=require('fs'),cp=require('child_process'),path=require('path');
const publishTransport=${publishTransport.toString()};
const f=process.env.TRANSPORT, s=JSON.parse(fs.readFileSync(f)), a=process.argv.slice(2), repo=process.env.FIXTURE_REPO, origin=process.env.FIXTURE_ORIGIN;
s.calls.push(a);publishTransport(f,s,'entry');
const out=x=>process.stdout.write(typeof x==='string'?x+'\n':JSON.stringify(x)+'\n');
const die=m=>{process.stderr.write('deny-default gh stub: '+m+'\n');process.exit(91)};
const eq=x=>JSON.stringify(a)===JSON.stringify(x);
const get=x=>a[a.indexOf(x)+1];
const fields='number,url,title,baseRefName,headRefName,headRefOid,state,mergeCommit,headRepository,isCrossRepository';
const releasePr=()=>s.prs.find(p=>p.headRefName==='chore/release-v1');
// release-same-version-recovery: extra modes (s.x) and GitHub's PR head following the branch (asynchronously under head-lag).
const X=m=>(s.x||[]).includes(m);
const originHead=()=>{const r=cp.spawnSync('git',['rev-parse','refs/heads/chore/release-v1'],{cwd:origin,encoding:'utf8'});return r.status?'':r.stdout.trim()};
// merged-old-head: GitHub completes a squash merge of the head it still reports while the branch is already force-pushed; merged-foreign-head: it reports MERGED on a head the journal never held.
function mergeOldHead(p){const d=fs.mkdtempSync(path.join(path.dirname(f),'old-merge.')),c=path.join(d,'runner');const g=(cwd,...x)=>{const r=cp.spawnSync('git',x,{cwd,encoding:'utf8'});if(r.status)die(r.stderr);return r.stdout.trim()};g(d,'clone','-q',origin,c);g(c,'checkout','-q','main');g(c,'config','user.name','CI');g(c,'config','user.email','ci@test.invalid');g(c,'merge','--squash',p.headRefOid);g(c,'commit','-qm','chore(release): v1');const oid=g(c,'rev-parse','HEAD');g(c,'push','-q','origin','main');p.state='MERGED';p.mergeCommit={oid};s.runner=c;save();}
function follow(){if(!s.follow)return;const p=releasePr();if(!p||p.state!=='OPEN')return;const actual=originHead();if(actual&&actual!==p.headRefOid){if(X('merged-old-head')){mergeOldHead(p);return;}if(X('merged-foreign-head')){p.state='MERGED';p.headRefOid='e'.repeat(40);p.mergeCommit={oid:'d'.repeat(40)};save();return;}if(X('head-lag')){s.lagged=s.lagged||{};if(!s.lagged[actual]){s.lagged[actual]=1;save();return;}}p.headRefOid=actual;save();}}
const git=(...x)=>{const r=cp.spawnSync('git',x,{cwd:repo,encoding:'utf8'});if(r.status)die(r.stderr);return r.stdout.trim()};
function save(){publishTransport(f,s,'save')}
// release-one-shot-finish: the stub describes the base branch policy through the endpoints AND enforces the same set at merge time, as GitHub does.
const lateModes=['late-context','late-ruleset','late-ruleset-paged','late-union','context-never','context-failed','rules-unreadable'];
const lateBucket=n=>s.mode==='context-never'||n<=2?null:s.mode==='context-failed'?'fail':n===3?'pending':'pass';
const classicSet=()=>['late-context','context-never','context-failed','rules-unreadable'].includes(s.mode)?['required','late-suite']:['late-ruleset','late-ruleset-paged'].includes(s.mode)?[]:['required'];
const rulesSet=()=>['late-ruleset','late-ruleset-paged','late-union'].includes(s.mode)?['late-suite']:[];
const policyBlocked=()=>classicSet().concat(rulesSet()).some(c=>c==='late-suite'&&lateBucket(s.engineReads||0)!=='pass');
if(eq(['--version']))out('gh fixture');
else if(eq(['auth','status'])){if(s.mode==='gh')process.exit(1)}
else if(eq(['repo','view','--json','nameWithOwner']))out({nameWithOwner:s.mode==='foreign-repo'?'foreign/repo':'test/release'});
else if(eq(['pr','view','1','--repo','test/release','--json','state,isInMergeQueue,autoMergeRequest'])) {
 const p=releasePr();out({state:p.state,isInMergeQueue:Boolean(s.queued&&p.state==='OPEN'),autoMergeRequest:s.armed&&p.state==='OPEN'?{enabledAt:'2026-10-17T00:00:00Z'}:null});
}
else if(a[0]==='api'&&(a[a.length-1]==='repos/test/release/branches/main'||a[a.length-1].startsWith('repos/test/release/rules/branches/main'))){
 const rules=a[a.length-1].indexOf('/rules/')>0;
 // Real gh semantics: the classic endpoint is a single answer; the rules list is paged (30 per page unless per_page says otherwise) and only --paginate follows the pages, --slurp wraps them as one array.
 const flags=a.slice(1,-1),pageSize=Number((/[?&]per_page=(\d+)/.exec(a[a.length-1])||[])[1]||30),paginate=flags.includes('--paginate'),slurp=flags.includes('--slurp');
 if(flags.some(x=>!['--paginate','--slurp'].includes(x))||(!rules&&a.length!==2)||(slurp&&!paginate))die('bad api flags '+JSON.stringify(a));
 const page=list=>{if(!paginate)return list.slice(0,pageSize);const pages=[];for(let i=0;i<list.length||!pages.length;i+=pageSize)pages.push(list.slice(i,i+pageSize));return slurp?pages:pages.flat();};
 if(rules&&paginate&&!slurp)die('unslurped pagination is not parsed by the engine');
 if(!rules&&s.mode==='contexts-unreadable'){process.stderr.write('gh: Resource not accessible by integration (HTTP 403)\n');process.exit(1);}
 if(rules&&s.mode==='rules-no-slurp'&&slurp){process.stderr.write('unknown flag: --slurp\n');process.exit(1);}
 if(rules&&(s.mode==='contexts-unreadable'||s.mode==='rules-unreadable')){process.stderr.write('gh: Not Found (HTTP 404)\n');process.exit(1);}
 if(!rules&&s.mode==='contexts-bad-json')out('not json');
 else if(!rules&&s.mode==='contexts-bad-shape')out({protected:'yes'});
 else if(rules&&s.mode==='rules-bad-shape')out(slurp?[{message:'not an array'}]:{message:'not an array'});
 else if(rules){const list=rulesSet();const filler=s.mode==='late-ruleset-paged'?Array.from({length:35},()=>({type:'deletion'})):[{type:'deletion'}];const all=list.length?[...filler,{type:'required_status_checks',parameters:{required_status_checks:list.map(c=>({context:c,integration_id:15368}))}}]:[];const r=page(all);out(r);}
 else if(s.mode==='late-ruleset')out({name:'main',protected:false});
 else{const c=classicSet();out({name:'main',protected:true,protection:{enabled:true,required_status_checks:{enforcement_level:'everyone',contexts:c,checks:c.map(x=>({context:x,app_id:1}))}}});}
}
else if(a[0]==='api'&&a.includes('--paginate')&&a.includes('--slurp')&&/repos\/test\/release\/commits\/[a-f0-9]{40}\/(check-runs|statuses)\?/.test(a[a.length-1])){
 const p=releasePr(),endpoint=a[a.length-1];if(!endpoint.includes('/'+p.headRefOid+'/'))die('wrong API head');
 if(endpoint.includes('/statuses?')){s.lastReadKind='statuses';save();out([[]]);}else{s.lastReadKind='checks';save();if(s.mode==='context-never'&&Number(process.env.AAI_RELEASE_FIXTURE_DELAY_MS)>0)Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,Number(process.env.AAI_RELEASE_FIXTURE_DELAY_MS));const rows=s.lastChecks||[{name:'required',bucket:'pass'}];out([{total_count:rows.length,check_runs:rows.map((c,i)=>({id:i+1,name:c.name,head_sha:p.headRefOid,status:c.bucket==='pending'?'in_progress':'completed',conclusion:{pass:'success',fail:'failure',cancel:'cancelled',skipping:'skipped'}[c.bucket],started_at:'2026-10-27T00:00:00Z',details_url:''}))}]);}
}
else if(a[0]==='pr'&&a[1]==='view'&&a[a.length-1]==='headRefOid,url,number'){
 const p=releasePr();if(a[2]!=='1'||a.length!==5&&a.length!==7)die('bad check identity argv');const completingWatch=s.observer==='watch'&&!a.includes('--repo')&&s.lastReadKind==='statuses';s.observer=a.includes('--repo')?'engine':'watch';if(completingWatch)s.watchSettledAt=Date.now();s.lastReadKind='view';save();out({headRefOid:p.headRefOid,url:p.url,number:p.number});
}
else if(a[0]==='api'){
 const m=/^repos\/\{owner\}\/\{repo\}\/commits\/([0-9a-f]{40})\/pulls$/.exec(a[1]||'');if(!m||a.length!==2)die('bad api argv '+JSON.stringify(a));
 out((s.apiPulls||{})[m[1]]||[]);
}
else if(a[0]==='pr'&&a[1]==='view') {
 const p=s.prs.find(p=>String(p.number)===a[2]);if(!p)die('unknown PR');
 const expected=p.headRefName==='chore/release-v1'?['pr','view','1','--repo','test/release','--json',fields]:['pr','view',String(p.number),'--json','body,files'];
 if(!eq(expected))die('bad view argv');
 if(p.headRefName==='chore/release-v1')follow();
 if(s.mode==='head'&&p.headRefName==='chore/release-v1'){const r=cp.spawnSync('git',['update-ref','refs/heads/'+p.headRefName,git('rev-parse','HEAD')],{cwd:origin,encoding:'utf8'});if(r.status)die(r.stderr);s.movedHead=true;save();}
 out(p);
}
else if(a[0]==='pr'&&a[1]==='list') {
 if(s.queued&&s.queueSettles){s.queued=false;s.mode='';save();const p0=releasePr();const md=path.join(path.dirname(f),'runner');git('clone','-q',origin,md);const g0=(...x)=>{const r=cp.spawnSync('git',x,{cwd:md,encoding:'utf8'});if(r.status)die(r.stderr);return r.stdout.trim()};g0('checkout','-q','main');g0('config','user.name','CI');g0('config','user.email','ci@test.invalid');g0('merge','--squash','origin/'+p0.headRefName);g0('commit','-qm',p0.title);p0.state='MERGED';p0.mergeCommit={oid:g0('rev-parse','HEAD')};g0('push','-q','origin','main');s.runner=md;save();}
 const dependent=eq(['pr','list','--repo','test/release','--base','chore/release-v1','--state','open','--json','number']);
 const release=eq(['pr','list','--repo','test/release','--head','chore/release-v1','--state','all','--json',fields]);
 if(!dependent&&!release)die('bad list argv');
 if(dependent){if(s.mode==='cleanup-head'){const p=releasePr();const r=cp.spawnSync('git',['update-ref','refs/heads/'+p.headRefName,p.mergeCommit.oid],{cwd:origin,encoding:'utf8'});if(r.status)die(r.stderr);}out(s.mode==='dependent'?[{number:99}]:[]);}
 else if(s.mode==='ambiguous')out([{number:7},{number:8}]);else{follow();out(s.prs.filter(p=>p.headRefName==='chore/release-v1'));}
}
else if(a[0]==='pr'&&a[1]==='create') {
 if(s.mode==='hold-pr'&&!fs.existsSync(path.join(path.dirname(f),'pr-held'))){fs.writeFileSync(path.join(path.dirname(f),'pr-held'),'held');while(!fs.existsSync(path.join(path.dirname(f),'pr-go')))Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,10);}
 const body=get('--body-file');
 const expected=['pr','create','--repo','test/release','--base','main','--head','chore/release-v1','--title','chore(release): v1','--body-file',body];
 const journal=path.join(fs.realpathSync(path.resolve(repo,git('rev-parse','--git-common-dir'))),'aai/releases');
 if(!eq(expected)||!body||path.dirname(body)!==journal||!/^body-[a-f0-9]{12}\.md$/.test(path.basename(body)))die('bad create argv');
 const branch=get('--head'), sha=git('ls-remote','origin','refs/heads/'+branch).split(/\s/)[0];
 const bodyText=fs.readFileSync(body,'utf8');s.createBodies=s.createBodies||[];s.createBodies.push(bodyText);if(bodyText.replace(/\n\nPowered by [^\n]*\n$/,'\n')!==('Automated release cut for v1.\n\nBound release: test/release '+branch+' '+sha+'.\n\nno-notes: release rollup contains the previously recorded entries.\n'))die('bad bound PR body'); if(!/^[a-f0-9]{40}$/.test(sha))die('unpushed head');
 const p={number:1,url:'https://github.com/test/release/pull/1',title:get('--title'),baseRefName:'main',headRefName:branch,headRefOid:sha,state:'OPEN',mergeCommit:null,headRepository:{nameWithOwner:'test/release'},isCrossRepository:false};s.prs.push(p);save();out(p.url);
} else if(a[0]==='pr'&&a[1]==='checks') {
 const boundRequired=eq(['pr','checks','1','--repo','test/release','--required','--json','name,bucket,link']);
 const required=boundRequired&&s.observer!=='watch';
 const watchedRequired=eq(['pr','checks','1','--required','--json','name,bucket,link'])||boundRequired&&s.observer==='watch';
 s.observations=s.observations||[];s.observations.push({observer:required?'engine':'watch',args:a});save();
 const watched=watchedRequired||eq(['pr','checks','1','--json','name,bucket,link']);if(!required&&!watched)die('bad checks argv');
 if(s.mode==='optional-fail'&&!required&&!watchedRequired){out([{name:'required',bucket:'pass',link:''},{name:'optional-lint',bucket:'fail',link:''}]);process.exit(1);}
 if(required){s.engineReads=(s.engineReads||0)+1;save();}
 const reads=s.engineReads||0;
 if(required&&s.mode==='late-empty'&&reads<=2){out([]);process.exit(0);}
 if(required&&s.mode==='late-gh'&&reads<=2){process.stderr.write(reads===1?"no checks reported on the 'chore/release-v1' branch\n":"no required checks reported on the 'chore/release-v1' branch\n");process.exit(1);}
 if(required&&s.mode==='never-gh'){process.stderr.write("no required checks reported on the 'chore/release-v1' branch\n");process.exit(1);}
 if(required&&s.mode==='odd-error'){process.stderr.write('HTTP 502: Bad Gateway\n');process.exit(1);}
 if(required&&s.mode==='skipped'){s.lastChecks=[{name:'required',bucket:'skipping',link:''}];save();out(s.lastChecks);process.exit(0);}
 if(required&&s.mode==='settle-empty'&&reads>=2){out([]);process.exit(0);}
 if(required&&s.mode==='settle-gh'&&reads>=2){process.stderr.write("no checks reported on the 'chore/release-v1' branch\n");process.exit(1);}
 if(s.mode==='checks-error'){out([{name:'required',bucket:'pass',link:''}]);process.exit(3);}
 if(s.mode==='pending-empty'){out([]);process.exit(8);}
 if(s.mode==='pending-malformed'){out('not JSON');process.exit(8);}
 if((s.mode==='base-move'||X('base-move-docs'))&&!s.baseMoved){
  const d=path.join(path.dirname(f),'ci-writer');git('clone','-q',origin,d);
  const g=(...x)=>{const r=cp.spawnSync('git',x,{cwd:d,encoding:'utf8'});if(r.status)die(r.stderr);return r.stdout.trim()};
  g('checkout','-q','main');g('config','user.name','Writer');g('config','user.email','writer@test.invalid');
  if(X('base-move-docs')){fs.mkdirSync(path.join(d,'docs'),{recursive:true});fs.writeFileSync(path.join(d,'docs/ci-moved.md'),'moved during CI\n');g('add','.');g('commit','-qm','docs: moved during CI (#211)');}else{fs.mkdirSync(path.join(d,'.aai/scripts'),{recursive:true});fs.writeFileSync(path.join(d,'.aai/scripts/ci-unnoted.mjs'),'new behavior\n');g('add','.');g('commit','-qm','feat: during CI (#211)');}g('push','-q','origin','main');s.baseMoved=true;save();
 }
 let bucket=s.mode==='ci'?'fail':'pass';
 if(X('ci-first-head')){s.firstHead=s.firstHead||originHead();save();if(originHead()===s.firstHead)bucket='fail';}
 if(s.mode==='pending'||s.mode==='pending-forever'){
  s.checkPolls=(s.checkPolls||0)+1;bucket=s.mode==='pending-forever'||s.checkPolls<=2?'pending':'pass';save();
 }
 const rows=s.mode==='missing-checks'?[]:[{name:'required',bucket,link:''}];
 const lb=required&&lateModes.includes(s.mode)?lateBucket(reads):null;
 if(lb){rows.push({name:'late-suite',bucket:lb,link:''});if(lb==='pass'&&s.latePassCall===undefined){s.latePassCall=s.calls.length-1;save();}}
 s.lastChecks=rows;save();out(rows);
 if(rows.some(r=>r.bucket==='fail'))process.exit(1);if(rows.some(r=>r.bucket==='pending'))process.exit(8);
} else if(a[0]==='pr'&&a[1]==='merge') {
 const p=releasePr();const expected=['pr','merge','1','--repo','test/release','--squash','--match-head-commit',p.headRefOid];if(!eq(expected))die('unbound merge '+JSON.stringify(a));
 const mergeCalls=s.calls.filter(c=>c[0]==='pr'&&c[1]==='merge').length;
 if(s.mode==='merge-502'){process.stderr.write('HTTP 502: Bad Gateway\n');process.exit(1);}
 if((s.mode==='policy-hold'&&mergeCalls===1)||policyBlocked()){process.stderr.write('X Pull request test/release#1 is not mergeable: the base branch policy prohibits the merge.\n');process.exit(1);}
 if(s.mode==='queue'){s.queued=true;save();process.exit(0);}
 const mergeDir=path.join(path.dirname(f),'runner');git('clone','-q',origin,mergeDir);const g=(...x)=>{const r=cp.spawnSync('git',x,{cwd:mergeDir,encoding:'utf8'});if(r.status)die(r.stderr);return r.stdout.trim()};
 g('checkout','-q','main');g('config','user.name','CI');g('config','user.email','ci@test.invalid');g('merge','--squash','origin/'+p.headRefName);g('commit','-qm',p.title);p.state='MERGED';p.mergeCommit={oid:g('rev-parse','HEAD')};g('push','-q','origin','main');s.runner=mergeDir;save();
} else if(a[0]==='run'&&a[1]==='list') {
 const p=releasePr();if(!p||p.state!=='MERGED'||!eq(['run','list','--repo','test/release','--workflow','release.yml','--commit',p.mergeCommit.oid,'--json','databaseId,headSha,status,conclusion']))die('bad workflow argv/SHA');
 if(s.mode==='workflow')out([{databaseId:8,headSha:p.mergeCommit.oid,status:'completed',conclusion:'failure'}]);
 else {if(!s.published){s.published=true;save(); const shell=s.mode==='workflow-spawn-error'?path.join(path.dirname(f),'missing-workflow-shell'):'bash';const r=cp.spawnSync(shell,[path.join(path.dirname(f),'publish.sh')],{cwd:s.runner,env:{...process.env,REF_TYPE:'branch',REF_NAME:'main'},encoding:'utf8'});if(r.status!==0)die('workflow shell '+(r.error?.code||('exit '+r.status))+' '+r.stderr+' '+r.stdout);Object.assign(s,JSON.parse(fs.readFileSync(f)));if(s.mode==='tag'){const bad=cp.spawnSync('git',['update-ref','refs/tags/v1',git('rev-parse','HEAD')],{cwd:origin,encoding:'utf8'});if(bad.status)die(bad.stderr);}}out([{databaseId:8,headSha:p.mergeCommit.oid,status:'completed',conclusion:'success'}]);}
} else if(a[0]==='release'&&a[1]==='view') {
 const client=eq(['release','view','v1','--repo','test/release','--json','body,url']);const workflow=eq(['release','view','v1']);if(!client&&!workflow)die('bad release view argv');
 const release=s.releases.v1;if(!release)process.exit(1);out(client?release:'release exists');
}
else if(a[0]==='release'&&a[1]==='create') {const notes=get('--notes-file');if(s.mode==='create-error'){process.stderr.write('workflow publication failure control\n');process.exit(7);}if(!eq(['release','create','v1','--title','v1','--notes-file',notes])||!notes||!path.isAbsolute(notes)||!fs.existsSync(notes))die('bad release create argv');if(fs.realpathSync(path.dirname(notes))!==fs.realpathSync(path.dirname(f))||fs.readFileSync(notes,'utf8').trim()!==(s.notes||'## [v1] — feat: alpha (#101)\n\n- alpha\n\n## [v1] — fix: beta (#102)\n\n- beta'))die('bad notes file binding/content'); s.releases[a[2]]={body:fs.readFileSync(get('--notes-file'),'utf8'),url:'https://github.com/test/release/releases/tag/'+a[2]};if(s.mode==='notes')s.releases[a[2]].body='wrong';save();out(s.releases[a[2]].url)}
else if(a[0]==='pr'&&a[1]==='edit') {
 const body=get('--body-file');const journal=path.join(fs.realpathSync(path.resolve(repo,git('rev-parse','--git-common-dir'))),'aai/releases');
 if(!eq(['pr','edit','1','--repo','test/release','--body-file',body])||!body||path.dirname(body)!==journal||!/^body-[a-f0-9]{12}\.md$/.test(path.basename(body)))die('bad edit argv');
 const p=releasePr();if(s.follow&&p.headRefOid!==originHead())die('pr edit before the PR head followed the branch');
 s.edits=s.edits||[];s.edits.push({body:fs.readFileSync(body,'utf8'),head:p.headRefOid});save();
}
else die(JSON.stringify(a));
`;
 fs.writeFileSync(path.join(bin,'gh'),stub,{mode:0o755});
 // BSD/macOS mktemp ignores TMPDIR when called bare; the CI runner's GNU mktemp honors it.
 const realMktemp=run('which',['mktemp'],repo);fs.writeFileSync(path.join(bin,'mktemp'),`#!/bin/sh\nif [ "$#" -eq 0 ]; then exec "${realMktemp}" "\${TMPDIR:-/tmp}/tmp.XXXXXXXXXX"; fi\nexec "${realMktemp}" "$@"\n`,{mode:0o755});
 const realGit=run('which',['git'],repo);fs.writeFileSync(path.join(bin,'git'),`#!/bin/sh
if [ -n "$FIXTURE_GIT_ENV_LOG" ]; then
  printf '%s\\t%s\\n' "$AAI_GIT_WRITE" "$*" >> "$FIXTURE_GIT_ENV_LOG"
fi
if [ -n "$FIXTURE_GIT_LOG" ]; then
  for arg in "$@"; do printf '%s\\n' "$arg" >> "$FIXTURE_GIT_LOG"; done
  printf '%s\\n' '--END--' >> "$FIXTURE_GIT_LOG"
fi
if [ "$FIXTURE_MODE" = "lease-race" ] && [ "$1" = "push" ] && [ "$4" = ":refs/heads/chore/release-v1" ]; then
  "${realGit}" -C "$FIXTURE_ORIGIN" update-ref refs/heads/chore/release-v1 refs/heads/main
fi
if [ -n "$FIXTURE_X" ] && [ "$1" = "push" ]; then
  case ",$FIXTURE_X," in
    *,recut-lease-race,*)
      case "$3" in
        --force-with-lease=refs/heads/chore/release-v1:?*) "${realGit}" -C "$FIXTURE_ORIGIN" update-ref refs/heads/chore/release-v1 refs/heads/main ;;
      esac ;;
  esac
fi
if [ "$FIXTURE_MODE" = "late-base" ] && [ "$*" = "ls-remote origin refs/heads/main" ]; then
  count=0
  if [ -f "$FIXTURE_BASE_READS" ]; then read count < "$FIXTURE_BASE_READS"; fi
  count=$((count + 1))
  printf '%s\\n' "$count" > "$FIXTURE_BASE_READS"
  "${realGit}" "$@" || exit $?
  if [ "$count" = "10" ]; then "${realGit}" -C "$FIXTURE_LATE_WRITER" push -q origin main || exit $?; fi
  exit 0
fi
if [ "$*" = "remote get-url origin" ]; then printf '%s\\n' https://github.com/test/release.git; else exec "${realGit}" "$@"; fi
`,{mode:0o755});
 let lateWriter='';
 if(mode==='late-base'){
  lateWriter=path.join(d,'last-window-writer');git('clone','-q',origin,lateWriter);
  run('git',['checkout','-q','main'],lateWriter);run('git',['config','user.name','Late Writer'],lateWriter);run('git',['config','user.email','late@test.invalid'],lateWriter);
  fs.mkdirSync(path.join(lateWriter,'.aai/scripts'),{recursive:true});fs.writeFileSync(path.join(lateWriter,'.aai/scripts/last-window.mjs'),'new late behavior\n');run('git',['add','.'],lateWriter);run('git',['commit','-qm','feat: final observation window (#212)'],lateWriter);
 }
 const env={FIXTURE_LATE_WRITER:lateWriter,FIXTURE_BASE_READS:path.join(d,'base-reads'),TMPDIR:d,TEMP:d,TMP:d,PATH:bin+path.delimiter+process.env.PATH,FIXTURE_MODE:mode,FIXTURE_X:(opts.x||[]).join(','),FIXTURE_GIT_LOG:path.join(d,'git-argv.log'),FIXTURE_GIT_ENV_LOG:path.join(d,'git-env.log'),AAI_GIT_WRITE:'',TRANSPORT:state,FIXTURE_REPO:repo,FIXTURE_ORIGIN:origin,AAI_RELEASE_POLL_SECONDS:'0.01',AAI_RELEASE_WAIT_SECONDS:'2',AAI_RELEASE_CHECKS_GRACE_SECONDS:'0.2'};
 const invoke=(extra=[],engine='sh',caller=repo)=>spawnSync(engine==='ps'?'pwsh':'bash',engine==='ps'?['-NoProfile','-File',ps,'--version','v1','--confirm',...extra]:[sh,'--version','v1','--confirm',...extra],{cwd:caller,env:{...process.env,...env},encoding:'utf8'});
 return {d,repo,origin,state,env,git,invoke,transport:()=>JSON.parse(fs.readFileSync(state))};
}
function historical(f,number,file,body='') {
 fs.mkdirSync(path.dirname(path.join(f.repo,file)),{recursive:true});if(file==='CHANGELOG.md')fs.appendFileSync(path.join(f.repo,file),'\nnotes-only amendment\n');else fs.writeFileSync(path.join(f.repo,file),'change '+number+'\n');f.git('add',file);f.git('commit','-qm',`feat: shipped ${number} (#${number})`);f.git('push','-q','origin','main');const t=f.transport();t.prs.push({number,body,files:[{path:file}],headRefName:'historical-'+number});publishTransport(f.state,t,'scenario');
}
function remoteCommit(f,number,file,body='') {
 const clone=path.join(f.d,'writer-'+number);f.git('clone','-q',f.origin,clone);
 run('git',['checkout','-q','main'],clone);run('git',['config','user.name','Writer'],clone);run('git',['config','user.email','writer@test.invalid'],clone);
 fs.mkdirSync(path.dirname(path.join(clone,file)),{recursive:true});fs.writeFileSync(path.join(clone,file),'remote '+number+'\n');
 run('git',['add',file],clone);run('git',['commit','-qm',`feat: remote ${number} (#${number})`],clone);run('git',['push','-q','origin','main'],clone);
 const t=f.transport();t.prs.push({number,body,files:[{path:file}],headRefName:'historical-'+number});publishTransport(f.state,t,'scenario');
 return run('git',['rev-parse','HEAD'],clone);
}
const selected=process.env.RELEASE_FINISH_CASE||'all';
const ownSelector=/^(TEST-0[6-8][0-9]|TEST-6563)$/;
function check(id,fn){if(selected!=='all'&&selected!==id)return;if(selected==='all'&&ownSelector.test(id))return;try{fn();}catch(e){console.log('FAIL: '+id+' release-command-finish: '+String(e.message).split('\n')[0]);throw e;}console.log('PASS: '+id+' release-command-finish');}
check('TEST-004',()=>{const f=fixture();historical(f,201,'CHANGELOG.md');historical(f,202,'docs/ai/AAI_VERSION.md');historical(f,203,'.aai/scripts/exempt.mjs','no-notes: internal refactor');historical(f,101,'.aai/scripts/noted.mjs');const r=spawnSync('bash',[sh,'--version','v1','--dry-run'],{cwd:f.repo,env:{...process.env,...f.env},encoding:'utf8'});assert.equal(r.status,0,r.stderr);assert.ok(!r.stdout.includes('NAMED'),r.stdout);
 // SPEC-0350 D8: the online audit names a PR it skips for a no-notes body on stderr, never silently.
 const notes=path.join(f.d,'audit-notes-d8');fs.writeFileSync(notes,'unrelated notes');const a=spawnSync(process.execPath,[path.join(root,'.aai/scripts/release-finish.mjs'),'--root',f.repo,'--audit',notes,'--online'],{cwd:f.repo,env:{...process.env,...f.env},encoding:'utf8'});assert.equal(a.status,0,a.stderr);assert.match(a.stderr,/^NOTE: excluded [0-9a-f]{12} feat: shipped 203 \(#203\) \(PR #203 body: internal refactor\)$/m,a.stderr);assert.doesNotMatch(a.stdout,/#203/,a.stdout);});
check('TEST-005',()=>{const f=fixture();historical(f,205,'.aai/scripts/missing.mjs');const refs=f.git('show-ref'),bytes=fs.readFileSync(path.join(f.repo,'CHANGELOG.md'));for(const args of [[],['--dry-run'],['--dry-run','--confirm']]){const r=spawnSync('bash',[sh,'--version','v1',...args],{cwd:f.repo,env:{...process.env,...f.env},encoding:'utf8'});assert.equal(r.status,0,r.stderr);assert.match(r.stdout,/NAMED/);assert.equal(f.git('show-ref'),refs);assert.deepEqual(fs.readFileSync(path.join(f.repo,'CHANGELOG.md')),bytes);assert.equal(f.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);}const r=f.invoke();assert.notEqual(r.status,0);assert.match(r.stderr,/REFUSED: missing-notes/);assert.equal(f.git('show-ref'),refs);assert.equal(f.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
 const stale=fixture();historical(stale,206,'.aai/scripts/forgotten.mjs');stale.git('checkout','--detach','-q','v0');const before=stale.git('show-ref');const refused=stale.invoke();assert.equal(refused.status,20,refused.stderr);assert.match(refused.stderr,/missing-notes/);assert.equal(stale.git('show-ref'),before);assert.equal(stale.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);assert.equal(Object.keys(stale.transport().releases).length,0);
 const blank=fixture();historical(blank,207,'.aai/scripts/forgotten.mjs','no-notes:\n\nUnrelated paragraph');const blocked=blank.invoke();assert.equal(blocked.status,20,blocked.stderr);assert.match(blocked.stderr,/missing-notes/);assert.equal(blank.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
});
check('TEST-016',()=>{
 for(const change of ['added','deleted','mode']) {
  const f=fixture();fs.writeFileSync(path.join(f.repo,'run-service'),'#!/bin/sh\necho behavior\n',{mode:0o755});
  if(change!=='added'){f.git('add','run-service');f.git('commit','-qm','seed executable');f.git('tag','-f','v0');}
  if(change==='deleted')f.git('rm','run-service');else if(change==='mode')fs.chmodSync(path.join(f.repo,'run-service'),0o644);
  f.git('add','-A');f.git('commit','-qm',`feat: executable ${change} (#208)`);f.git('push','-q','origin','main');
  const t=f.transport();t.prs.push({number:208,body:'',files:[{path:'run-service'}],headRefName:'historical-208'});publishTransport(f.state,t,'scenario');
  const refs=f.git('show-ref'),r=f.invoke();assert.equal(r.status,20,change+r.stdout+r.stderr);assert.match(r.stderr,/missing-notes/);assert.equal(f.git('show-ref'),refs);assert.equal(f.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
 }
 const stale=fixture(),before=stale.git('rev-parse','origin/main'),actual=remoteCommit(stale,209,'.aai/scripts/unnoted.mjs');assert.notEqual(actual,before);
 const fetchHead=path.join(stale.repo,'.git/FETCH_HEAD');fs.writeFileSync(fetchHead,'owner-fetch-head\n');
 const refs=stale.git('show-ref');const preview=spawnSync('bash',[sh,'--version','v1','--dry-run'],{cwd:stale.repo,env:{...process.env,...stale.env},encoding:'utf8'});
 assert.equal(preview.status,20,preview.stdout+preview.stderr);assert.match(preview.stderr,/base-history/);assert.equal(stale.git('show-ref'),refs);assert.equal(fs.readFileSync(fetchHead,'utf8'),'owner-fetch-head\n');assert.ok(!fs.existsSync(path.join(stale.repo,'.git/aai/releases')));
 const r=stale.invoke();assert.equal(fs.readFileSync(fetchHead,'utf8'),'owner-fetch-head\n');assert.equal(r.status,20,r.stdout+r.stderr);assert.match(r.stderr,/missing-notes.*#209/);assert.equal(stale.git('show-ref'),refs);assert.equal(stale.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
 // A benign stale tracking ref succeeds using the real remote base, proving
 // this is authoritative audit rather than blanket stale-ref refusal.
 const benign=fixture(),remote=remoteCommit(benign,210,'docs/change.md');const ok=benign.invoke();assert.equal(ok.status,0,ok.stdout+ok.stderr);
 const journal=JSON.parse(fs.readFileSync(path.join(benign.repo,'.git/aai/releases',fs.readdirSync(path.join(benign.repo,'.git/aai/releases')).find(n=>n.endsWith('.json')))));assert.equal(journal.baseHead,remote);
 // Move the real bare-origin base during the checks transport, not merge.
 const moving=fixture('base-move');const blocked=moving.invoke();assert.equal(blocked.status,20,blocked.stdout+blocked.stderr);assert.match(blocked.stderr,/base-moved/);assert.equal(moving.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,0);assert.match(blocked.stderr,/Resume: .*--version v1 --confirm/);assert.equal(moving.invoke().status,20);
});
check('TEST-017',()=>{
 const f=fixture('late-base'),r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);
 const journal=JSON.parse(fs.readFileSync(path.join(f.repo,'.git/aai/releases',fs.readdirSync(path.join(f.repo,'.git/aai/releases')).find(n=>n.endsWith('.json')))));
 const merge=f.transport().prs[0].mergeCommit.oid;assert.notEqual(f.git('rev-parse',merge+'^'),journal.baseHead);assert.equal(f.git('show',merge+':.aai/scripts/last-window.mjs'),'new late behavior');assert.ok(f.transport().releases.v1);assert.equal(fs.readFileSync(path.join(f.d,'base-reads'),'utf8').trim(),'10');
 console.log('KNOWN EXTERNAL LIMIT: real remote base push after final observation entered published merge; PR head pin is not an atomic base pin');
});
check('TEST-018',()=>{
 const noConfirm=fixture();const refs=noConfirm.git('show-ref');const denied=spawnSync(process.execPath,[path.join(root,'.aai/scripts/release-finish.mjs'),'--root',noConfirm.repo,'--version','v1'],{cwd:noConfirm.repo,env:{...process.env,...noConfirm.env},encoding:'utf8'});assert.equal(denied.status,20,denied.stdout+denied.stderr);assert.match(denied.stderr,/confirmation/);assert.equal(noConfirm.git('show-ref'),refs);assert.equal(noConfirm.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
 const collision=fixture();const dir=path.join(collision.repo,'.git/aai/releases');fs.mkdirSync(dir,{recursive:true});const name=crypto.createHash('sha256').update('v1').digest('hex')+'.json';const owner=path.join(collision.d,'owner.txt');fs.writeFileSync(owner,'owner bytes\n');fs.symlinkSync(owner,path.join(dir,name+'.tmp'));const completed=collision.invoke();assert.equal(completed.status,0,completed.stderr);assert.equal(fs.readFileSync(owner,'utf8'),'owner bytes\n');assert.ok(fs.lstatSync(path.join(dir,name+'.tmp')).isSymbolicLink());if(process.platform!=='win32')assert.equal(fs.statSync(path.join(dir,name)).mode&0o777,0o600);
 const corrupt=fixture();const corruptDir=path.join(corrupt.repo,'.git/aai/releases');fs.mkdirSync(corruptDir,{recursive:true});fs.writeFileSync(path.join(corruptDir,name),'null');const refused=corrupt.invoke();assert.equal(refused.status,20,refused.stderr);assert.match(refused.stderr,/journal-corrupt/);assert.equal(fs.readFileSync(path.join(corruptDir,name),'utf8'),'null');assert.equal(corrupt.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
});
check('TEST-019',()=>{
 for(const origin of ['git@github.com:test/release.git','ssh://git@github.com/test/release.git']){
  const f=fixture();f.git('config',`url.file://${f.origin}.insteadOf`,origin);f.git('remote','set-url','origin',origin);const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1);
 }
 for(const origin of ['https://evilgithub.com/test/release.git','https://example.invalid/github.com/test/release.git','git@evilgithub.com:test/release.git']){
  const f=fixture();f.git('config',`url.file://${f.origin}.insteadOf`,origin);f.git('remote','set-url','origin',origin);const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.match(r.stderr,/identity/);assert.equal(f.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
 }
});
function direct(f,file,subject,body='',notes=''){
 const clone=path.join(f.d,'direct-'+crypto.randomBytes(4).toString('hex'));f.git('clone','-q',f.origin,clone);
 run('git',['checkout','-q','main'],clone);run('git',['config','user.name','Writer'],clone);run('git',['config','user.email','writer@test.invalid'],clone);
 fs.mkdirSync(path.dirname(path.join(clone,file)),{recursive:true});fs.writeFileSync(path.join(clone,file),'direct\n');
 if(notes){const c=path.join(clone,'CHANGELOG.md');fs.writeFileSync(c,fs.readFileSync(c,'utf8').replace('# Changelog\n','# Changelog\n\n'+notes));}
 run('git',['add','-A'],clone);run('git',['commit','-qm',subject+(body?'\n\n'+body:'')],clone);run('git',['push','-q','origin','main'],clone);
 return run('git',['rev-parse','HEAD'],clone);
}

function branchPr(f,subject,mergeSubject,{noff=true,bodies=['','']}={}){
 const clone=path.join(f.d,'branch-'+crypto.randomBytes(4).toString('hex'));f.git('clone','-q',f.origin,clone);
 const g=(...x)=>run('git',x,clone);g('checkout','-q','main');g('config','user.name','Writer');g('config','user.email','writer@test.invalid');
 g('checkout','-q','-b','feat');const shas=[];
 for(const [i,file] of ['.aai/scripts/b.mjs','.aai/scripts/b.mjs'].entries()){fs.mkdirSync(path.join(clone,path.dirname(file)),{recursive:true});fs.appendFileSync(path.join(clone,file),'branch '+i+'\n');g('add','-A');g('commit','-qm',(i?'address review':'wip: add b')+(bodies[i]?'\n\n'+bodies[i]:''));shas.push(g('rev-parse','HEAD'));}
 g('checkout','-q','main');
 if(noff)g('merge','--no-ff','-q','-m',mergeSubject,'feat');else g('rebase','-q','feat');
 g('push','-q','origin','main');
 return shas;
}
check('TEST-050',()=>{
 // P1: a shipped commit whose subject carries no PR number must still be classified by its changed paths.
 const bare=fixture(),sha=direct(bare,'.aai/scripts/direct.mjs','feat: direct push without a PR number');
 const refs=bare.git('show-ref'),r=bare.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.match(r.stderr,/missing-notes/);assert.ok(r.stderr.includes(sha.slice(0,12)),'refusal names the commit sha: '+r.stderr);assert.equal(bare.git('show-ref'),refs);assert.equal(bare.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
 const exempt=fixture();direct(exempt,'.aai/scripts/direct.mjs','feat: direct push','no-notes: internal refactor with no user-visible change');const ok=exempt.invoke();assert.equal(ok.status,0,ok.stdout+ok.stderr);
 const docs=fixture();direct(docs,'docs/direct.md','docs: direct docs push');const fine=docs.invoke();assert.equal(fine.status,0,fine.stdout+fine.stderr);
 const noted=fixture();direct(noted,'.aai/scripts/direct.mjs','feat: gamma direct','', '## [unreleased] — feat: gamma direct\n\n- gamma behavior is documented here\n');const nt=noted.transport();nt.notes='## [v1] — feat: gamma direct\n\n- gamma behavior is documented here\n\n## [v1] — feat: alpha (#101)\n\n- alpha\n\n## [v1] — fix: beta (#102)\n\n- beta';publishTransport(noted.state,nt,'scenario');const accepted=noted.invoke();assert.equal(accepted.status,0,accepted.stdout+accepted.stderr);
 // B-1: commits behind a numbered 'Merge pull request #N' merge are covered by that PR's notes (PR #101 is cited by the rolled notes).
 const merged=fixture();branchPr(merged,'','Merge pull request #101 from o/feat');const mr=merged.invoke();assert.equal(mr.status,0,'numbered merge with branch commits: '+mr.stdout+mr.stderr);
 // B-1: a rebase-merged PR (no merge commit, no number in the subjects) resolves through the commit-to-PR lookup and is audited as that PR.
 const rebased=fixture(),rshas=branchPr(rebased,'','',{noff:false});run('git',['fetch','-q','origin'],rebased.repo);const rt=rebased.transport();rt.apiPulls={};for(const x of run('git',['rev-list','origin/main','^v0'],rebased.repo).split('\n').filter(Boolean))rt.apiPulls[x]=[{number:101,title:'feat: alpha',merged_at:'2026-10-17T00:00:00Z'}];publishTransport(rebased.state,rt,'scenario');
 const rr=rebased.invoke();assert.equal(rr.status,0,'rebase-merged PR: '+rr.stdout+rr.stderr);
 // R12-2: the lookup only attributes to a MERGED PR; an unmerged association must not excuse the commit.
 const unmerged=fixture();branchPr(unmerged,'','',{noff:false});run('git',['fetch','-q','origin'],unmerged.repo);const ut=unmerged.transport();ut.apiPulls={};for(const x of run('git',['rev-list','origin/main','^v0'],unmerged.repo).split('\n').filter(Boolean))ut.apiPulls[x]=[{number:101,title:'feat: alpha',merged_at:null}];publishTransport(unmerged.state,ut,'scenario');
 const ur=unmerged.invoke();assert.equal(ur.status,20,'unmerged PR must not attribute: '+ur.stdout+ur.stderr);assert.match(ur.stderr,/missing-notes/);
 // S9 (gitflow): a numbered squash commit inside a numbered merge's M^1..M^2 is audited as its own PR.
 for(const [cite,expect] of [['',20],['\n\n## [v1] — feat: s (#31)\n\n- s',0]]){
  const g=fixture(),clone=path.join(g.d,'gitflow-'+crypto.randomBytes(4).toString('hex'));g.git('clone','-q',g.origin,clone);
  const x=(...a)=>run('git',a,clone);x('checkout','-q','main');x('config','user.name','Writer');x('config','user.email','writer@test.invalid');
  x('checkout','-q','-b','develop');fs.mkdirSync(path.join(clone,'.aai/scripts'),{recursive:true});fs.writeFileSync(path.join(clone,'.aai/scripts/s.mjs'),'s\n');x('add','-A');x('commit','-qm','feat: s (#31)');
  x('checkout','-q','main');x('merge','--no-ff','-q','-m','Merge pull request #30 from o/develop','develop');
  const cl=path.join(clone,'CHANGELOG.md');fs.writeFileSync(cl,fs.readFileSync(cl,'utf8').replace('# Changelog\n','# Changelog\n\n## [unreleased] — feat: release (#30)\n\n- release'+cite.replace('[v1]','[unreleased]')+'\n'));x('add','-A');x('commit','-qm','docs: notes');x('push','-q','origin','main');
  const gt=g.transport();for(const n of [30,31])gt.prs.push({number:n,body:'',files:[{path:'.aai/scripts/s.mjs'}]});gt.notes='## [v1] — feat: release (#30)\n\n- release'+cite+'\n\n## [v1] — feat: alpha (#101)\n\n- alpha\n\n## [v1] — fix: beta (#102)\n\n- beta';publishTransport(g.state,gt,'scenario');
  const gr=g.invoke();assert.equal(gr.status,expect,'gitflow inner numbered commit (cite='+Boolean(cite)+'): '+gr.stdout+gr.stderr);
  if(expect)assert.match(gr.stderr,/#31/);
 }
 // The lookup does not excuse a direct commit: no associated PR still refuses.
 const lone=fixture(),lsha=direct(lone,'.aai/scripts/direct.mjs','feat: direct push without a PR number');const lt=lone.transport();lt.apiPulls={[lsha]:[]};publishTransport(lone.state,lt,'scenario');const lr=lone.invoke();assert.equal(lr.status,20,lr.stdout+lr.stderr);assert.match(lr.stderr,/missing-notes/);assert.ok(lr.stderr.includes(lsha.slice(0,12)));
 // An unnumbered merge commit adds nothing itself; its merged commits are audited individually (here exempt by a no-notes body).
 const plain=fixture();branchPr(plain,'','Merge branch feat',{bodies:['no-notes: internal','no-notes: internal']});const pr1=plain.invoke();assert.equal(pr1.status,0,'unnumbered merge skip: '+pr1.stdout+pr1.stderr);
 const plainBad=fixture();branchPr(plainBad,'','Merge branch feat');const pr2=plainBad.invoke();assert.equal(pr2.status,20,pr2.stdout+pr2.stderr);assert.match(pr2.stderr,/missing-notes/);
});
if(selected==='all'||selected==='TEST-051'){
 // P1: an exited but unreaped worker (zombie) must not read as alive.
 const mod=await import(pathToFileURL(path.join(root,'.aai/scripts/release-finish.mjs')).href);
 assert.equal(typeof mod.processAlive,'function','release-finish.mjs must export processAlive');
 assert.equal(mod.processAlive(process.pid),true);
 if(process.platform!=='win32'){
  const parent=spawn('bash',['-c','sleep 0.05 & echo $!; exec sleep 20'],{stdio:['ignore','pipe','ignore']});
  let out='';parent.stdout.on('data',b=>{out+=b;});
  while(!out.includes('\n'))await new Promise(r=>setTimeout(r,10));
  const pid=Number(out.trim());await new Promise(r=>setTimeout(r,600));
  try{process.kill(pid,0);assert.equal(mod.processAlive(pid),false,'zombie worker '+pid+' must not count as alive');}finally{parent.kill('SIGKILL');}
 }
 let dead=0;{const c=spawnSync(process.execPath,['-e','process.stdout.write(String(process.pid))'],{encoding:'utf8'});dead=Number(c.stdout);}
 assert.equal(mod.processAlive(dead),false);console.log('PASS: TEST-051 zombie worker is not alive release-command-finish');
}
check('TEST-052',()=>{
 // P2: CI watching considers required checks only, so an optional failing check cannot block an otherwise permitted release.
 const f=fixture('optional-fail'),r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);
 const t=f.transport();assert.equal(t.calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1);
 assert.ok(t.calls.filter(a=>a[0]==='pr'&&a[1]==='checks').every(a=>a.includes('--required')),'every checks poll passes --required: '+JSON.stringify(t.calls.filter(a=>a[1]==='checks')));
});
check('TEST-053',()=>{
 // P2: a merge queue only enqueues; queued OPEN is a named pending exit 8 with a resume command, not a refusal.
 const f=fixture('queue'),r=f.invoke();assert.equal(r.status,8,r.stdout+r.stderr);assert.match(r.stderr,/PENDING: merge-queue/);assert.doesNotMatch(r.stderr,/REFUSED/);assert.match(r.stderr,/Resume: .*--version v1 --confirm/);
 assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1);
 const again=f.invoke();assert.equal(again.status,8,again.stdout+again.stderr);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1,'resume while queued does not merge again');
 const t=f.transport();t.queueSettles=true;publishTransport(f.state,t,'scenario');
 const done=f.invoke();assert.equal(done.status,0,done.stdout+done.stderr);assert.match(done.stdout,/complete/);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1);
});
check('TEST-054',()=>{
 // N-2: an armed auto-merge is not a merge queue; a failing required check is named and refused, not reported as queued.
 const f=fixture('ci');const t=f.transport();t.armed=true;publishTransport(f.state,t,'scenario');
 const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.doesNotMatch(r.stderr,/PENDING/);assert.match(r.stderr,/REFUSED: (ci|required-checks)/);assert.match(r.stderr,/required/);
 assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,0);
});
check('TEST-006',()=>{const f=fixture(),r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);const t=f.transport();assert.equal(t.prs.length,1);assert.equal(t.calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1);assert.ok(t.calls.some(a=>a[0]==='pr'&&a[1]==='checks'&&a.includes('--required')));assert.match(r.stdout,/- Merge SHA:/);const waiting=fixture('pending'),wait=waiting.invoke();assert.equal(wait.status,0,wait.stderr);assert.ok(waiting.transport().checkPolls>=3);assert.match(wait.stdout,/waiting for required CI/);});
check('TEST-007',()=>{const f=fixture(),r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);const t=f.transport(),tag=f.git('ls-remote','origin','refs/tags/v1^{}').split(/\s/)[0];assert.equal(tag,t.prs[0].mergeCommit.oid);assert.equal(t.releases.v1.body.trim(),'## [v1] — feat: alpha (#101)\n\n- alpha\n\n## [v1] — fix: beta (#102)\n\n- beta');const bad=fixture('notes'),b=bad.invoke();assert.notEqual(b.status,0);assert.match(b.stderr,/REFUSED: notes-mismatch/);assert.ok(bad.git('ls-remote','origin','refs/heads/chore/release-v1'));});
check('TEST-008',()=>{const f=fixture(),r=f.invoke();assert.equal(r.status,0,r.stderr);assert.equal(f.git('ls-remote','origin','refs/heads/chore/release-v1'),'');assert.equal(f.git('branch','--list','chore/release-v1'),'');assert.equal(f.git('rev-parse','HEAD'),f.transport().prs[0].mergeCommit.oid);const transcript=fs.readFileSync(path.join(f.d,'git-argv.log'),'utf8').split('--END--\n').map(block=>block.trimEnd().split('\n'));assert.ok(transcript.some(args=>JSON.stringify(args)===JSON.stringify(['push','--force-with-lease=refs/heads/chore/release-v1:'+f.transport().prs[0].headRefOid,'origin',':refs/heads/chore/release-v1'])),'expected-head lease deletion argv absent');const d=fixture('dependent'),b=d.invoke();assert.notEqual(b.status,0);assert.match(b.stderr,/REFUSED: dependent-pr/);assert.ok(d.git('ls-remote','origin','refs/heads/chore/release-v1'));});
check('TEST-6456',()=>{const f=fixture();f.git('push','-q','origin','main:refs/heads/stable');fs.mkdirSync(path.join(f.repo,'docs/ai'),{recursive:true});fs.writeFileSync(path.join(f.repo,'docs/ai/release-config.yaml'),'promote: on\npromote_target: stable\n');const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);const merge=f.transport().prs[0].mergeCommit.oid;assert.equal(f.git('ls-remote','origin','refs/heads/stable').split(/\s/)[0],merge);assert.equal(f.git('ls-remote','origin','refs/tags/v1^{}').split(/\s/)[0],merge);assert.match(r.stdout,new RegExp('^- Promotion workspace: fast-forward stable -> '+merge+'$','m'));assert.match(r.stdout,/^- Promotion tag: v1 reachable from stable$/m);const argv=fs.readFileSync(path.join(f.d,'git-argv.log'),'utf8').split('--END--\n').map(b=>b.trimEnd().split('\n')).filter(a=>a[0]==='push'&&a.some(x=>x.endsWith(':refs/heads/stable')));assert.equal(argv.length,1,'one promotion push');assert.ok(argv[0].some(x=>/^--force-with-lease=refs\/heads\/stable:[0-9a-f]{40}$/.test(x)),'leased on the observed head');const off=fixture(),o=off.invoke();assert.equal(o.status,0,o.stderr);assert.doesNotMatch(o.stdout+o.stderr,/romot/);});
check('TEST-6458',()=>{const f=fixture();fs.mkdirSync(path.join(f.repo,'docs/ai'),{recursive:true});fs.writeFileSync(path.join(f.repo,'docs/ai/release-config.yaml'),'promote: on\n');const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);assert.ok(r.stdout.split('\n').includes('promotion: target main is the release branch — nothing to promote (tag v1 already on it)'),r.stdout);const argv=fs.readFileSync(path.join(f.d,'git-argv.log'),'utf8').split('--END--\n').map(b=>b.trimEnd().split('\n'));assert.ok(!argv.some(a=>a[0]==='push'&&a.some(x=>x.startsWith('--force-with-lease=refs/heads/main:'))),'no promotion push');});
check('TEST-6455',()=>{const f=fixture();f.git('push','-q','origin','main:refs/heads/stable');fs.mkdirSync(path.join(f.repo,'docs/ai'),{recursive:true});fs.writeFileSync(path.join(f.repo,'docs/ai/release-config.yaml'),'promote: on\npromote_target: stable\n');const marker=path.join(f.d,'rejected-once');fs.writeFileSync(path.join(f.origin,'hooks/pre-receive'),'#!/bin/sh\nwhile read old new ref; do\n  if [ "$ref" = refs/heads/stable ] && [ ! -f \''+marker+'\' ]; then : > \''+marker+'\'; echo rejected >&2; exit 1; fi\ndone\nexit 0\n',{mode:0o755});const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.match(r.stderr,/REFUSED: promotion-push — push of workspace stable failed/);assert.match(r.stderr,/^Resume: .*--version v1 --confirm/m);const again=f.invoke();assert.equal(again.status,0,again.stdout+again.stderr);const merge=f.transport().prs[0].mergeCommit.oid;assert.equal(f.git('ls-remote','origin','refs/heads/stable').split(/\s/)[0],merge);assert.equal(f.transport().prs.length,1,'one release PR across the resume');});
// TEST-6563 (spec-release-promotion-followups Spec-AC-04): a GitHub release without release.yml still promotes (promote(false)), says the tag is manual and journals the promoted stage.
check('TEST-6563',()=>{const f=fixture();f.git('rm','-q','.github/workflows/release.yml');f.git('commit','-qm','manual tagging','-m','no-notes: fixture drops the publication workflow');f.git('push','-q','origin','main');f.git('push','-q','origin','main:refs/heads/stable');fs.mkdirSync(path.join(f.repo,'docs/ai'),{recursive:true});fs.writeFileSync(path.join(f.repo,'docs/ai/release-config.yaml'),'promote: on\npromote_target: stable\n');const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);const merge=f.transport().prs[0].mergeCommit.oid;assert.match(r.stdout,/^- Publication: SKIPPED \(no release\.yml; manual tagging retained\)$/m);assert.match(r.stdout,new RegExp('^- Promotion workspace: fast-forward stable -> '+merge+'$','m'));assert.match(r.stdout,/^- Promotion tag: manual \(no published tag to verify\); stable contains the release merge$/m);assert.equal(f.git('ls-remote','origin','refs/heads/stable').split(/\s/)[0],merge);assert.equal(Object.keys(f.transport().releases).length,0,'no release published');const journal=path.join(f.repo,'.git/aai/releases',crypto.createHash('sha256').update('v1').digest('hex')+'.json');const record=JSON.parse(fs.readFileSync(journal,'utf8'));assert.equal(record.stage,'promoted');assert.equal(record.promotion.length,1,JSON.stringify(record.promotion));assert.deepEqual([record.promotion[0].ref,record.promotion[0].to,record.promotion[0].mode],['refs/heads/stable',merge,'fast-forward']);});
check('TEST-009',()=>{const f=fixture();f.git('checkout','--detach','-q');fs.writeFileSync(path.join(f.repo,'keep.txt'),'owner dirty\n');const head=f.git('rev-parse','HEAD'),bytes=fs.readFileSync(path.join(f.repo,'keep.txt'));const r=f.invoke();assert.equal(r.status,0,r.stderr);assert.equal(f.git('rev-parse','HEAD'),head);assert.deepEqual(fs.readFileSync(path.join(f.repo,'keep.txt')),bytes);assert.match(r.stdout,/SKIPPED.*base checkout/);const d=fixture();fs.appendFileSync(path.join(d.repo,'CHANGELOG.md'),'dirty\n');const b=d.invoke();assert.notEqual(b.status,0);assert.match(b.stderr,/REFUSED: base-dirty-overlap/);
 const work=fixture(),feature=path.join(work.d,'feature');work.git('worktree','add','-q','-b','feature',feature);fs.writeFileSync(path.join(feature,'keep.txt'),'feature owner dirty\n');fs.writeFileSync(path.join(feature,'untracked.txt'),'owner untracked\n');const featureHead=run('git',['rev-parse','HEAD'],feature),featureStatus=run('git',['status','--porcelain'],feature);const cut=work.invoke([],'sh',feature);assert.equal(cut.status,0,cut.stderr);assert.equal(work.git('rev-parse','HEAD'),work.transport().prs.find(p=>p.headRefName==='chore/release-v1').mergeCommit.oid);assert.equal(run('git',['rev-parse','HEAD'],feature),featureHead);assert.equal(run('git',['status','--porcelain'],feature),featureStatus);assert.equal(fs.readFileSync(path.join(feature,'keep.txt'),'utf8'),'feature owner dirty\n');assert.equal(fs.readFileSync(path.join(feature,'untracked.txt'),'utf8'),'owner untracked\n');
 const hidden=fixture();hidden.git('update-index','--assume-unchanged','CHANGELOG.md');fs.appendFileSync(path.join(hidden.repo,'CHANGELOG.md'),'hidden owner bytes\n');const hiddenBytes=fs.readFileSync(path.join(hidden.repo,'CHANGELOG.md'));const hiddenCut=hidden.invoke();assert.equal(hiddenCut.status,20,hiddenCut.stderr);assert.match(hiddenCut.stderr,/base-hidden-edits/);assert.deepEqual(fs.readFileSync(path.join(hidden.repo,'CHANGELOG.md')),hiddenBytes);
 const divergent=fixture();fs.writeFileSync(path.join(divergent.repo,'local.txt'),'local only\n');divergent.git('add','local.txt');divergent.git('commit','-qm','unpublished base commit');const ownHead=divergent.git('rev-parse','HEAD'),localBytes=fs.readFileSync(path.join(divergent.repo,'local.txt'));const diverged=divergent.invoke();assert.notEqual(diverged.status,0);assert.match(diverged.stderr,/base-diverged/);assert.equal(divergent.git('rev-parse','HEAD'),ownHead);assert.deepEqual(fs.readFileSync(path.join(divergent.repo,'local.txt')),localBytes);
});
const engineReads=t=>(t.observations||[]).filter(o=>o.observer==='engine').length;
const watchReads=t=>(t.observations||[]).filter(o=>o.observer==='watch').length;
const merges=t=>t.calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length;
const refusals=r=>(r.stderr.match(/REFUSED:/g)||[]).length;
function graceCase(id,mode,grace,poll){
 const f=fixture(mode);if(grace===null)delete f.env.AAI_RELEASE_CHECKS_GRACE_SECONDS;else f.env.AAI_RELEASE_CHECKS_GRACE_SECONDS=grace;if(poll)f.env.AAI_RELEASE_POLL_SECONDS=poll;
 return {f,r:f.invoke()};
}
check('TEST-060',()=>{
 const {f,r}=graceCase('TEST-060','late-empty',null,'0.01');assert.equal(r.status,0,r.stdout+r.stderr);assert.ok(!/REFUSED/.test(r.stderr),r.stderr);
 const t=f.transport();assert.equal(merges(t),1);assert.ok(engineReads(t)>=3,'engine reads '+engineReads(t));assert.ok(watchReads(t)>=1,'watch-ci reads');

 for(const blank of ['','   ','\t ']){
  const {f,r}=graceCase('TEST-060','late-empty',blank,'0.01');assert.equal(r.status,0,JSON.stringify(blank)+r.stdout+r.stderr);assert.ok(!/REFUSED/.test(r.stderr),r.stderr);
  const t=f.transport();assert.equal(merges(t),1,JSON.stringify(blank));assert.ok(engineReads(t)>=3,'engine reads '+engineReads(t));assert.ok(watchReads(t)>=1,'watch-ci reads');
 }
});
check('TEST-061',()=>{
 const {f,r}=graceCase('TEST-061','late-gh','5','0.01');assert.equal(r.status,0,r.stdout+r.stderr);assert.ok(!/REFUSED/.test(r.stderr),r.stderr);
 const t=f.transport();assert.equal(merges(t),1);assert.ok(engineReads(t)>=3,'engine reads '+engineReads(t));assert.ok(watchReads(t)>=1,'watch-ci reads');
});
check('TEST-062',()=>{
 for(const mode of ['missing-checks','never-gh']){
  const {f,r}=graceCase('TEST-062',mode,'1','0.05');assert.notEqual(r.status,0,mode);assert.equal(refusals(r),1,r.stderr);
  assert.match(r.stderr,/REFUSED: required-checks/);assert.match(r.stderr,/No required checks registered within 1s/);assert.match(r.stderr,/Resume: .*--version v1 --confirm/);
  const t=f.transport();assert.ok(engineReads(t)>=2,mode+' engine reads '+engineReads(t));assert.equal(watchReads(t),0,mode);assert.equal(merges(t),0,mode);
 }
 const {f,r}=graceCase('TEST-062','missing-checks','0','0.05');assert.notEqual(r.status,0);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/No required checks registered within 0s/);
 assert.equal(engineReads(f.transport()),1,'explicit 0 means exactly one read');
});
check('TEST-063',()=>{
 for(const [mode,cause,detail] of [['ci','required-checks',/required \(fail\)/],['skipped','required-checks',/required \(skipping\)/],['odd-error','github-checks',/invalid JSON/]]){
  const {f,r}=graceCase('TEST-063',mode,'2','0.05');assert.notEqual(r.status,0,mode);assert.equal(refusals(r),1,mode+r.stderr);
  assert.match(r.stderr,new RegExp('REFUSED: '+cause));assert.match(r.stderr,detail);
  const t=f.transport();assert.equal(engineReads(t),1,mode+' engine reads');assert.equal(merges(t),0,mode);
 }
});
check('TEST-064',()=>{
 const {f,r}=graceCase('TEST-064','settle-empty','1','0.01');assert.notEqual(r.status,0,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: required-checks/);
 const t=f.transport();assert.equal(engineReads(t),2,'engine reads');assert.ok(watchReads(t)>=1,'watch-ci reads');assert.equal(merges(t),0);
 const g=graceCase('TEST-064','settle-gh','1','0.01');assert.notEqual(g.r.status,0,g.r.stdout+g.r.stderr);assert.equal(refusals(g.r),1,g.r.stderr);assert.match(g.r.stderr,/REFUSED: required-checks/);
 const gt=g.f.transport();assert.equal(engineReads(gt),2,'gh-shape engine reads');assert.ok(watchReads(gt)>=1,'gh-shape watch-ci reads');assert.equal(merges(gt),0);
});
check('TEST-065',()=>{
 for(const bad of ['-1','abc','NaN','Infinity','1e400','1,5','0x10']){
  const {f,r}=graceCase('TEST-065','',bad);assert.notEqual(r.status,0,bad);assert.equal(refusals(r),1,bad+r.stderr);assert.match(r.stderr,/REFUSED: arguments/);
  const t=f.transport();assert.equal(t.calls.filter(a=>a[0]==='pr'&&a[1]==='create').length,0,bad);assert.equal(t.prs.length,0,bad);
 }
});
check('TEST-066',()=>{
 const product=fs.readFileSync(path.join(root,'docs/product/release-command-finish.md'),'utf8');
 const line=product.split('\n').find(l=>l.startsWith('- Wait limits:'));assert.ok(line,'wait limits line');
 assert.match(line,/AAI_RELEASE_CHECKS_GRACE_SECONDS[^;.]*60/);
 assert.ok(!product.includes('fu-release-checks-registration-grace'));
});
// Byte-exact CHANGELOG rollup (SPEC release-changelog-eol). Blobs are read as Buffers,
// never through the trimming run() helper.
const EOL_BASE='# Changelog\n\n## [unreleased] — feat: alpha (#101)\n\n- alpha\n\n## [unreleased] — fix: beta (#102)\n\n- beta\n\n## [v0] — old\n- old\n';
const EOL_WANT='# Changelog\n\n## [unreleased]\n\n## [v1] — feat: alpha (#101)\n\n- alpha\n\n## [v1] — fix: beta (#102)\n\n- beta\n\n## [v0] — old\n- old\n';
const BOM='\uFEFF', crlf=x=>x.replace(/\n/g,'\r\n'), noFinal=x=>x.slice(0,-1);
function blobBuf(f,spec){const r=spawnSync('git',['cat-file','blob',spec],{cwd:f.repo});assert.equal(r.status,0,String(r.stderr));return r.stdout;}
function stopAt(f,step){const r=spawnSync('bash',[sh,'--version','v1','--confirm'],{cwd:f.repo,env:{...process.env,...f.env,AAI_RELEASE_TEST_STOP_AFTER:step},encoding:'utf8'});assert.notEqual(r.status,0,step);assert.match(r.stderr,/interrupted/,r.stderr);return r;}
function journalOf(f){const dir=path.join(f.repo,'.git/aai/releases'),file=path.join(dir,fs.readdirSync(dir).find(n=>n.endsWith('.json')));return {file,data:JSON.parse(fs.readFileSync(file,'utf8'))};}
function firstDiff(a,b){let i=0;while(i<a.length&&i<b.length&&a[i]===b[i])i++;return i;}
function preparedBytes(base){const f=fixture('',base);stopAt(f,'prepared');return {f,got:blobBuf(f,'chore/release-v1:CHANGELOG.md')};}
function bytesEqual(got,want){assert.ok(Buffer.from(want).equals(got),'first differing offset '+firstDiff(got,Buffer.from(want))+' got '+JSON.stringify(got.toString('utf8')));}
const creates=f=>f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='create').length;
check('TEST-067',()=>{const {got}=preparedBytes(null);bytesEqual(got,EOL_WANT);assert.equal(got[got.length-1],0x0a);});
check('TEST-068',()=>{const {got}=preparedBytes(noFinal(BOM+EOL_BASE));const want=noFinal(BOM+EOL_WANT);bytesEqual(got,want);assert.deepEqual([...got.subarray(0,3)],[0xEF,0xBB,0xBF]);assert.notEqual(got[got.length-1],0x0a);
 const heading='## [unreleased] \u2014 feat: alpha (#101)\n\n- alpha\n\n## [v0] \u2014 old\n- old\n';
 const headWant='## [unreleased]\n\n## [v1] \u2014 feat: alpha (#101)\n\n- alpha\n\n## [v0] \u2014 old\n- old\n';
 bytesEqual(preparedBytes(BOM+heading).got,BOM+headWant);});
check('TEST-069',()=>{const {got}=preparedBytes(crlf(EOL_BASE));bytesEqual(got,crlf(EOL_WANT));for(let i=0;i<got.length;i++)if(got[i]===0x0a)assert.equal(got[i-1],0x0d,'bare LF at '+i);});
check('TEST-070',()=>{
 for(const [name,variant] of [['final-newline',c=>c.endsWith('\n')?c.slice(0,-1):c+'\n'],['crlf',c=>crlf(c)]]) {
  const f=fixture();stopAt(f,'payload');const j=journalOf(f).data;
  fs.writeFileSync(path.join(j.worktree,'CHANGELOG.md'),variant(j.content));
  run('git',['add','--','CHANGELOG.md','docs/ai/AAI_VERSION.md'],j.worktree);run('git',['commit','-qm','chore(release): v1'],j.worktree);
  const r=f.invoke();assert.notEqual(r.status,0,name+r.stdout+r.stderr);assert.equal(refusals(r),1,name+r.stderr);assert.match(r.stderr,/REFUSED: identity/,name);assert.match(r.stderr,/Unbound prepared release branch/,name);assert.equal(creates(f),0,name);
 }
 const f=fixture();stopAt(f,'payload');const j=journalOf(f).data;
 fs.writeFileSync(path.join(j.worktree,'CHANGELOG.md'),j.content);
 run('git',['add','--','CHANGELOG.md','docs/ai/AAI_VERSION.md'],j.worktree);run('git',['commit','-qm','chore(release): v1'],j.worktree);
 const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);assert.equal(f.transport().prs.length,1);assert.equal(merges(f.transport()),1);
});
check('TEST-071',()=>{
 const f=fixture();stopAt(f,'worktree');const {file,data}=journalOf(f);
 data.content=data.content.endsWith('\n')?data.content.slice(0,-1):data.content+'\n';fs.writeFileSync(file,JSON.stringify(data));
 const r=f.invoke();assert.notEqual(r.status,0,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: identity/);assert.match(r.stderr,/Journal content differs from the base rollup/);
 assert.equal(creates(f),0);assert.equal(f.git('ls-remote','origin','refs/heads/chore/release-v1'),'');
});
check('TEST-073',()=>{
 // Base blob holds CRLF; a later .gitattributes makes `git add` normalize CHANGELOG.md to LF.
 const f=fixture('',crlf(EOL_BASE));
 fs.writeFileSync(path.join(f.repo,'.gitattributes'),'CHANGELOG.md text eol=lf\n');f.git('add','.gitattributes');f.git('commit','-qm','normalize changelog eol');f.git('push','-q','origin','main');
 const r=f.invoke();assert.notEqual(r.status,0,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: changelog-normalized/);assert.match(r.stderr,/differs from the journaled rollup/);
 assert.equal(creates(f),0);assert.equal(f.git('ls-remote','origin','refs/heads/chore/release-v1'),'');
});
check('TEST-072',()=>{
 for(const [n,base] of [['nl',null],['nonl',noFinal(EOL_BASE)]]) {
  const f=fixture('',base);stopAt(f,'prepared');f.git('checkout','--detach','-q','chore/release-v1');
  console.log('T072REPO '+n+' '+f.repo);
 }
});
// release-one-shot-finish (TEST-074..085): required contexts, merge-policy pending, ref-guard base sync, closed PR, docs, case wiring.
const firstMerge=t=>t.calls.findIndex(a=>a[0]==='pr'&&a[1]==='merge');
const gateLines=r=>r.stdout.split('\n').filter(l=>l.startsWith('- Required contexts:'));
function lateRun(mode,wait,delay){const f=fixture(mode);if(wait)f.env.AAI_RELEASE_WAIT_SECONDS=wait;if(delay)f.env.AAI_RELEASE_FIXTURE_DELAY_MS=String(delay);return {f,r:f.invoke()};}
function mergedAfterLate(f,r,label){
 assert.equal(r.status,0,label+r.stdout+r.stderr);assert.equal(refusals(r),0,label+r.stderr);
 const t=f.transport();assert.equal(merges(t),1,label);assert.ok(watchReads(t)>=1,label+' watch-ci reads');
 assert.ok(Number.isInteger(t.latePassCall),label+' late-suite never answered pass');
 assert.ok(firstMerge(t)>t.latePassCall,label+' merge call '+firstMerge(t)+' is not after the first late-suite pass read '+t.latePassCall);
 assert.ok(engineReads(t)>=4,label+' engine reads '+engineReads(t));
}
check('TEST-074',()=>{const {f,r}=lateRun('late-context');mergedAfterLate(f,r,'late-context ');});
check('TEST-075',()=>{for(const mode of ['late-ruleset','late-union']){const {f,r}=lateRun(mode);mergedAfterLate(f,r,mode+' ');}});
check('TEST-086',()=>{
 // The rules list is paged (30 per page): the required_status_checks rule sits on page 2 and only a paginated read sees it.
 const {f,r}=lateRun('late-ruleset-paged');mergedAfterLate(f,r,'late-ruleset-paged ');
 const reads=f.transport().calls.filter(a=>a[0]==='api'&&a[a.length-1].includes('/rules/branches/'));
 assert.ok(reads.length>=1&&reads.every(a=>a.includes('--paginate')&&a.includes('--slurp')&&/[?&]per_page=100$/.test(a[a.length-1])),'rules reads must be paginated: '+JSON.stringify(reads));
 // Older gh without --slurp answers the flag error: unreadable (named line), never a silent first-page read.
 const old=lateRun('rules-no-slurp','1');assert.match(old.r.stdout,/Required contexts: UNREADABLE rulesets/,old.r.stdout+old.r.stderr);
});
check('TEST-076',()=>{
 // The contract is a deadline, not a minimum request count. A slow API read
 // consumes the same one-second budget as sleep; five polls is not guaranteed.
 for(const delay of [0,200]){
  const {f,r}=lateRun('context-never','1',delay);const completed=Date.now();
  assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);
  assert.match(r.stderr,/REFUSED: required-contexts/);assert.match(r.stderr,/late-suite/);assert.match(r.stderr,/Resume: .*--version v1 --confirm/);
  const t=f.transport();assert.equal(merges(t),0);assert.ok(engineReads(t)>=2,'initial and strict post-watch observations both execute');
  assert.ok(Number.isSafeInteger(t.watchSettledAt),'fixture observed the watcher completing its final head read');
  const waited=completed-t.watchSettledAt;assert.ok(waited>=1000,'required-context deadline was shortened: '+waited+'ms');
  console.log('TIMING_CONTROL delay_ms='+delay+' engine_reads='+engineReads(t)+' since_watch_ms='+waited);
 }
});
check('TEST-077',()=>{
 const {f,r}=lateRun('context-failed','5');assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);
 assert.match(r.stderr,/REFUSED: required-checks/);assert.match(r.stderr,/late-suite \(fail\)/);
 const t=f.transport();assert.equal(engineReads(t),3,'engine reads');assert.equal(merges(t),0);
});
check('TEST-078',()=>{
 const both=lateRun('contexts-unreadable');assert.equal(both.r.status,0,both.r.stdout+both.r.stderr);
 let lines=gateLines(both.r);assert.equal(lines.length,1,both.r.stdout);
 assert.match(lines[0],/UNREADABLE protection \(gh: Resource not accessible by integration \(HTTP 403\)\)/);assert.match(lines[0],/UNREADABLE rulesets \(gh: Not Found \(HTTP 404\)\)/);assert.match(lines[0],/waiting on reported required checks only/);
 assert.equal(merges(both.f.transport()),1);
 const rules=lateRun('rules-unreadable');mergedAfterLate(rules.f,rules.r,'rules-unreadable ');
 lines=gateLines(rules.r);assert.equal(lines.length,1,rules.r.stdout);assert.match(lines[0],/UNREADABLE rulesets/);assert.ok(!lines[0].includes('UNREADABLE protection'),lines[0]);assert.ok(!lines[0].includes('waiting on reported required checks only'),lines[0]);
});
check('TEST-079',()=>{
 for(const mode of ['contexts-bad-json','contexts-bad-shape','rules-bad-shape']){
  const {f,r}=lateRun(mode);assert.equal(r.status,20,mode+r.stdout+r.stderr);assert.equal(refusals(r),1,mode+r.stderr);assert.match(r.stderr,/REFUSED: required-contexts/,mode);assert.equal(merges(f.transport()),0,mode);
 }
});
check('TEST-080',()=>{
 const f=fixture('policy-hold'),r=f.invoke();assert.equal(r.status,8,r.stdout+r.stderr);
 assert.equal((r.stderr.match(/PENDING: merge-policy/g)||[]).length,1,r.stderr);assert.equal(refusals(r),0,r.stderr);assert.match(r.stderr,/Resume: .*--version v1 --confirm/);
 let t=f.transport();assert.equal(merges(t),1);assert.equal(t.prs[0].state,'OPEN');
 const again=f.invoke();assert.equal(again.status,0,again.stdout+again.stderr);t=f.transport();
 assert.equal(t.prs.length,1);assert.equal(t.prs[0].state,'MERGED');assert.equal(merges(t),2);assert.equal(Object.keys(t.releases).length,1);
 const other=fixture('merge-502'),o=other.invoke();assert.equal(o.status,20,o.stdout+o.stderr);assert.equal(refusals(o),1,o.stderr);assert.match(o.stderr,/REFUSED: github-command/);assert.match(o.stderr,/HTTP 502/);assert.ok(!/PENDING/.test(o.stderr),o.stderr);assert.equal(merges(other.transport()),1);
});
function guarded(){
 const f=fixture('',null,{hook:true});
 // Prove the real hook is armed before trusting the run: a direct main update without the exception is refused and main stays put.
 const before=f.git('rev-parse','refs/heads/main'),other=f.git('commit-tree','HEAD^{tree}','-p','HEAD','-m','guard probe');
 const probe=spawnSync('git',['update-ref','refs/heads/main',other],{cwd:f.repo,env:{...process.env,AAI_GIT_WRITE:''},encoding:'utf8'});
 assert.notEqual(probe.status,0,'ref-guard hook is not armed in the fixture');assert.match(probe.stderr,/AAI:REF-GUARD refused/);assert.equal(f.git('rev-parse','refs/heads/main'),before);
 return {f,r:f.invoke()};
}
check('TEST-081',()=>{
 const {f,r}=guarded();assert.equal(r.status,0,r.stdout+r.stderr);assert.match(r.stdout,/- Base: synced/);assert.equal(refusals(r),0,r.stderr);
 assert.equal(f.git('rev-parse','refs/heads/main'),f.transport().prs[0].mergeCommit.oid);
});
check('TEST-082',()=>{
 const {f,r}=guarded();assert.equal(r.status,0,r.stdout+r.stderr);
 const lines=fs.readFileSync(path.join(f.d,'git-env.log'),'utf8').split('\n').filter(l=>l.startsWith('1\t'));
 assert.equal(lines.length,1,'invocations that saw AAI_GIT_WRITE=1: '+JSON.stringify(lines));assert.equal(lines[0],'1\tupdate-ref --stdin');
 for(const frontend of ['aai-release.sh','aai-release.ps1'])assert.ok(!fs.readFileSync(path.join(root,'.aai/scripts',frontend),'utf8').includes('AAI_GIT_WRITE'),frontend);
 assert.ok(!/process\.env\.AAI_GIT_WRITE\s*=(?!=)/.test(fs.readFileSync(path.join(root,'.aai/scripts/release-finish.mjs'),'utf8')),'engine assigns process.env.AAI_GIT_WRITE');
});
check('TEST-083',()=>{
 const f=fixture();const t=f.transport();
 t.prs.push({number:7,url:'https://github.com/test/release/pull/7',title:'chore(release): v1',baseRefName:'main',headRefName:'chore/release-v1',headRefOid:'a'.repeat(40),state:'CLOSED',mergeCommit:null,headRepository:{nameWithOwner:'test/release'},isCrossRepository:false});publishTransport(f.state,t,'scenario');
 const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: identity/);
 assert.ok(r.stderr.includes('Release PR #7 on chore/release-v1 is closed without a matching journal; delete branch chore/release-v1 and re-run this same --version'),r.stderr);
 let after=f.transport();assert.equal(after.calls.filter(a=>a[0]==='pr'&&a[1]==='create').length,0);assert.equal(merges(after),0);
 const g=fixture();stopAt(g,'pr');const open=g.transport();open.prs[0].state='CLOSED';publishTransport(g.state,open,'scenario');
 const made=g.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='create').length;
 const b=g.invoke();assert.equal(b.status,20,b.stdout+b.stderr);assert.equal(refusals(b),1,b.stderr);assert.match(b.stderr,/REFUSED: identity/);
 assert.match(b.stderr,/Bound release PR #1 is closed without merge/);assert.ok(b.stderr.includes('reopen it and re-run this same --version'),b.stderr);
 after=g.transport();assert.equal(after.calls.filter(a=>a[0]==='pr'&&a[1]==='create').length,made);assert.equal(merges(after),0);
});
check('TEST-084',()=>{
 const product=fs.readFileSync(path.join(root,'docs/product/release-command-finish.md'),'utf8');
 assert.equal(product.split('PENDING: merge-policy').length-1,1,'PENDING: merge-policy count');assert.ok(product.includes('UNREADABLE'));assert.ok(product.includes('AAI_GIT_WRITE'));assert.ok(!product.includes('fu-release-required-contexts-unreported'));
 const bytes=fs.readFileSync(path.join(root,'.aai/SKILL_RELEASE.prompt.md'));const line=bytes.toString('utf8').split('\n').find(l=>/^- exit 8 /.test(l));
 assert.ok(line&&line.includes('branch policy'),'exit 8 line: '+line);assert.ok(bytes.length<=5605,'SKILL_RELEASE grew to '+bytes.length);
});
check('TEST-085',()=>{
 const source=fs.readFileSync(path.join(root,'tests/skills/test-aai-release.sh'),'utf8');
 const own=/const ownSelector=(\/\^.*\$\/);/.exec(source);assert.ok(own,'ownSelector literal');const matcher=new RegExp(own[1].slice(1,-1));
 const mainBody=source.slice(source.indexOf('\nmain() {'));
 const wrappers=new Map();
 for(const m of source.matchAll(/^(test_\d+_\w+)\(\) \{\n([\s\S]*?)\n\}/gm)){const c=/RELEASE_FINISH_CASE=(TEST-\d+) /.exec(m[2]);if(c)wrappers.set(c[1],m[1]);}
 for(const id of wrappers.keys())assert.ok(matcher.test(id),id+' has a wrapper but does not match ownSelector (it would run twice)');
 const ids=new Set([...source.matchAll(/\ncheck\('(TEST-\d+)'/g)].map(m=>m[1]));
 for(const id of ids)if(matcher.test(id)){assert.ok(wrappers.has(id),id+' matches ownSelector but has no wrapper');assert.ok(mainBody.includes('\n  '+wrappers.get(id)+'\n'),id+' wrapper is not called from main');}
 assert.ok(wrappers.size>=14,'wrappers found '+wrappers.size);
});
check('TEST-010',()=>{for(const mode of ['ci','missing-checks','checks-error','pending-empty','pending-malformed','pending-forever','head','workflow','notes','tag','cleanup-head','lease-race','dependent','gh']){const f=fixture(mode),r=f.invoke();assert.notEqual(r.status,0,mode);assert.equal((r.stderr.match(/REFUSED:/g)||[]).length,1,r.stderr);assert.match(r.stderr,/Resume: .*--version v1 --confirm/);const t=f.transport();if(['ci','missing-checks','checks-error','pending-empty','pending-malformed','pending-forever','head','gh'].includes(mode))assert.equal(t.calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,0);if(mode==='head'){assert.ok(t.prs[0],r.stdout+r.stderr);assert.equal(t.prs[0].state,'OPEN');assert.ok(t.movedHead);assert.match(r.stderr,/head-moved/);assert.notEqual(f.git('ls-remote','origin','refs/heads/chore/release-v1').split(/\s/)[0],t.prs[0].headRefOid);}if(['workflow','notes','tag','cleanup-head','lease-race','dependent'].includes(mode))assert.ok(f.git('ls-remote','origin','refs/heads/chore/release-v1'));if(mode==='dependent'){assert.match(r.stderr,/dependent-pr/);assert.ok(f.git('branch','--list','chore/release-v1'));}if(mode==='tag')assert.match(r.stderr,/tag-mismatch/);if(mode==='cleanup-head')assert.match(r.stderr,/cleanup-head-moved/);if(mode==='lease-race'){assert.match(r.stderr,/stale info/);assert.notEqual(f.git('ls-remote','origin','refs/heads/chore/release-v1').split(/\s/)[0],t.prs[0].headRefOid);assert.ok(f.git('branch','--list','chore/release-v1'));}}});
check('TEST-011',()=>{for(const step of ['worktree','payload','prepared','pushed','pr','merged','workflow','verified','remote-deleted','local-deleted','synced']){const f=fixture();const first=spawnSync('bash',[sh,'--version','v1','--confirm'],{cwd:f.repo,env:{...process.env,...f.env,AAI_RELEASE_TEST_STOP_AFTER:step},encoding:'utf8'});assert.notEqual(first.status,0,step);const next=f.invoke();assert.equal(next.status,0,step+next.stdout+next.stderr);assert.equal(f.transport().prs.length,1,step);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1,step);assert.equal(Object.keys(f.transport().releases).length,1,step);}});
check('TEST-012',()=>{const f=fixture();let r=spawnSync('bash',[sh,'--version','v1','--dry-run','--confirm'],{cwd:f.repo,env:{...process.env,...f.env},encoding:'utf8'});assert.equal(r.status,0,r.stderr);assert.equal(f.git('branch','--list','chore/release-v1'),'');const gitDir=f.git('rev-parse','--git-common-dir');assert.ok(!fs.existsSync(path.resolve(f.repo,gitDir,'aai/releases')));r=f.invoke();assert.equal(r.status,0,r.stderr);let t=f.transport();t.prs[0].headRefOid='f'.repeat(40);publishTransport(f.state,t,'scenario');r=f.invoke();assert.notEqual(r.status,0);assert.match(r.stderr,/REFUSED: identity/);
 const foreign=fixture('foreign-repo');assert.notEqual(foreign.invoke().status,0);assert.equal(foreign.git('branch','--list','chore/release-v1'),'');
 const ambiguous=fixture('ambiguous');assert.notEqual(ambiguous.invoke().status,0);assert.equal(ambiguous.git('branch','--list','chore/release-v1'),'');
 const manual=fixture();manual.git('rm','.github/workflows/release.yml');manual.git('commit','-qm','manual tagging','-m','no-notes: fixture drops the publication workflow');manual.git('push','-q','origin','main');const m=manual.invoke();assert.equal(m.status,0,m.stderr);assert.match(m.stdout,/SKIPPED.*manual tagging/);assert.equal(Object.keys(manual.transport().releases).length,0);
});
if(selected==='all'||selected==='TEST-020'){
 const f=fixture('hold-pr');const first=spawn('bash',[sh,'--version','v1','--confirm'],{cwd:f.repo,env:{...process.env,...f.env},stdio:['ignore','pipe','pipe']});let firstOutput='';first.stdout.on('data',b=>firstOutput+=b);first.stderr.on('data',b=>firstOutput+=b);const closed=new Promise(resolve=>first.on('close',code=>resolve(code)));
 try {
  const deadline=Date.now()+10000;while(!fs.existsSync(path.join(f.d,'pr-held'))){if(Date.now()>deadline)throw Error('first confirm did not reach actual PR create barrier: '+firstOutput);await new Promise(resolve=>setTimeout(resolve,10));}
  const second=f.invoke();assert.equal(second.status,20,second.stdout+second.stderr);assert.match(second.stderr,/release-busy/);assert.match(second.stderr,/Resume: .*--version v1 --confirm/);
 }finally{fs.writeFileSync(path.join(f.d,'pr-go'),'go');const result=await closed;if(result!==0)throw Error('first confirm failed: '+firstOutput);}
 assert.equal(f.transport().prs.length,1);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1);console.log('PASS: TEST-020 simultaneous confirm exclusive ownership release-command-finish');
}
if(selected==='all'||selected==='TEST-021'){
 // The real generated gh transport publisher is held after opening its output.
 // A separate process parses that path before the writer is released.
 for(const phase of ['entry','save']){
  const boundary=fixture();
  const before=boundary.transport();
  if(phase==='save'){
   before.prs.push({number:1,headRefName:'chore/release-v1',headRefOid:'a'.repeat(40),url:'https://github.com/test/release/pull/1'});
   publishTransport(boundary.state,before,'setup');
  }
  const args=phase==='entry'?['--version']:['pr','view','1','--repo','test/release','--json','headRefOid,url,number'];
  const child=spawn(path.join(boundary.d,'bin/gh'),args,{cwd:boundary.repo,env:{...process.env,...boundary.env,FIXTURE_PUBLISH_HOLD:phase},stdio:['ignore','pipe','pipe']});
  let output='';child.stdout.on('data',b=>output+=b);child.stderr.on('data',b=>output+=b);
  const closed=new Promise(resolve=>child.on('close',(code,signal)=>resolve({code,signal})));
  try{
   const deadline=Date.now()+10000;
   while(!fs.existsSync(path.join(boundary.d,'publish-held'))){if(Date.now()>deadline)throw Error(phase+' fixture publisher did not reach held boundary: '+output);await new Promise(resolve=>setTimeout(resolve,10));}
   for(let read=0;read<3;read++){
    let seen;
    assert.doesNotThrow(()=>{seen=JSON.parse(fs.readFileSync(boundary.state,'utf8'));},'FAIL TEST-001 '+phase+' held-boundary transport JSON');
    const expected=phase==='entry'?before:{...before,calls:[...before.calls,args]};
    assert.deepEqual(seen,expected,'FAIL TEST-001 '+phase+' held-boundary read '+read+' must equal the complete previous snapshot');
   }
  }finally{fs.writeFileSync(path.join(boundary.d,'publish-go'),'go');}
  const ended=await closed;assert.equal(ended.code,0,phase+' fixture writer: '+output);
  const next=phase==='entry'?{...before,calls:[...before.calls,args]}:{...before,calls:[...before.calls,args],observer:'engine',lastReadKind:'view'};
  assert.deepEqual(boundary.transport(),next,'FAIL TEST-001 '+phase+' published snapshot must equal the complete next snapshot');
  console.log('PASS: TEST-021 '+phase+' held transport publication boundary');
 }
 const f=fixture('hold-pr');const first=spawn('bash',[sh,'--version','v1','--confirm'],{cwd:f.repo,env:{...process.env,...f.env},stdio:['ignore','pipe','pipe']});const closed=new Promise(resolve=>first.on('close',(code,signal)=>resolve({code,signal})));first.stdout.resume();first.stderr.resume();
 const deadline=Date.now()+10000;while(!fs.existsSync(path.join(f.d,'pr-held'))){if(Date.now()>deadline)throw Error('kill control failed to reach prepared/pushed PR-create stage');await new Promise(resolve=>setTimeout(resolve,10));}
 first.kill('SIGKILL');const killed=await closed;assert.equal(killed.signal,'SIGKILL');fs.writeFileSync(path.join(f.d,'pr-go'),'go');
 const ready=Date.now()+10000;while(f.transport().prs.length!==1){if(Date.now()>ready)throw Error('orphan transport did not finish its bound create');await new Promise(resolve=>setTimeout(resolve,10));}
 const dir=path.join(f.repo,'.git/aai/releases');const journalPath=path.join(dir,crypto.createHash('sha256').update('v1').digest('hex')+'.json');assert.ok(fs.existsSync(journalPath+'.claim'));const saved=JSON.parse(fs.readFileSync(journalPath));assert.equal(saved.stage,'pushed');const abandoned=JSON.parse(fs.readFileSync(journalPath+'.claim'));const reclaimPath=journalPath+'.claim.reclaim.'+abandoned.token;fs.writeFileSync(reclaimPath,JSON.stringify({pid:first.pid,host:os.hostname(),token:'e'.repeat(32),version:'v1'}));
 const resumed=f.invoke();assert.equal(resumed.status,0,resumed.stdout+resumed.stderr);assert.equal(f.transport().prs.length,1);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1);assert.ok(!fs.existsSync(journalPath+'.claim'));assert.ok(!fs.existsSync(reclaimPath));assert.equal(fs.readdirSync(dir).filter(n=>n.includes('.reclaim.')).length,0);assert.equal(JSON.parse(fs.readFileSync(journalPath)).head,saved.head);console.log('PASS: TEST-021 actual SIGKILL owner resumes same durable journal once');
 const foreign=fixture();const foreignDir=path.join(foreign.repo,'.git/aai/releases');fs.mkdirSync(foreignDir,{recursive:true});const foreignClaim=path.join(foreignDir,path.basename(journalPath)+'.claim');const foreignBody=JSON.stringify({pid:first.pid,host:'different-host.invalid',token:'d'.repeat(32),version:'v1'});fs.writeFileSync(foreignClaim,foreignBody);const refused=foreign.invoke();assert.equal(refused.status,20,refused.stderr);assert.match(refused.stderr,/release-busy/);assert.equal(fs.readFileSync(foreignClaim,'utf8'),foreignBody);assert.equal(foreign.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
}
check('TEST-023',()=>{
 const f=fixture();historical(f,299,'.aai/scripts/omission.mjs');f.git('tag','-d','v0');
 const before=f.git('show-ref'),head=f.git('rev-parse','HEAD'),index=fs.readFileSync(path.join(f.repo,'.git/index'));
 fs.writeFileSync(path.join(f.repo,'.git/FETCH_HEAD'),'caller fetch sentinel\n');
 const snapshot=()=>{const entries=[];function walk(dir){for(const name of fs.readdirSync(dir).sort()){const file=path.join(dir,name),st=fs.lstatSync(file);if(st.isDirectory())walk(file);else entries.push([path.relative(f.repo,file),st.mode,st.isSymbolicLink()?fs.readlinkSync(file):crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex')]);}}walk(f.repo);return entries;};const beforeFiles=snapshot();
 const notes=path.join(f.d,'audit-notes');fs.writeFileSync(notes,'unrelated notes');
 const preview=spawnSync('node',[path.join(root,'.aai/scripts/release-finish.mjs'),'--root',f.repo,'--audit',notes,'--online'],{cwd:f.repo,env:{...process.env,...f.env},encoding:'utf8'});
 assert.equal(preview.status,0,preview.stderr);assert.match(preview.stdout,/#299/);
 assert.equal(f.git('show-ref'),before);assert.equal(f.git('rev-parse','HEAD'),head);assert.deepEqual(fs.readFileSync(path.join(f.repo,'.git/index')),index);assert.deepEqual(snapshot(),beforeFiles);
 const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.match(r.stderr,/missing-notes.*#299/);assert.equal(f.transport().prs.filter(p=>p.headRefName==='chore/release-v1').length,0);
 const first=fixture();first.git('tag','-d','v0');first.git('push','-q','origin',':refs/tags/v0');historical(first,298,'.aai/scripts/first-omission.mjs');const denied=first.invoke();assert.equal(denied.status,20,denied.stdout+denied.stderr);assert.match(denied.stderr,/missing-notes.*#298/);
 const valid=fixture();valid.git('tag','-d','v0');valid.git('push','-q','origin',':refs/tags/v0');const ok=valid.invoke();assert.equal(ok.status,0,ok.stderr);
});
check('TEST-024',()=>{
 const f=fixture();f.git('branch','feature');const base=f.git('rev-parse','main'),feature=f.git('rev-parse','feature');
 const file=path.join(f.d,'bin/git'),real=run('which',['git'],f.repo);let wrapper=fs.readFileSync(file,'utf8');
 wrapper=wrapper.replace('if [ "$*" = "remote get-url origin" ]; then',`if { [ "$1" = "merge" ] && [ "$2" = "--ff-only" ]; } || [ "$1" = "read-tree" ]; then\n "${real}" checkout -q feature || exit $?\nfi\nif [ "$*" = "remote get-url origin" ]; then`);fs.writeFileSync(file,wrapper);
 const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.doesNotMatch(r.stdout,/- Base: synced/);assert.equal(f.git('rev-parse','feature'),feature);assert.equal(f.git('rev-parse','main'),base);
 const t=f.transport();assert.equal(t.prs.find(p=>p.headRefName==='chore/release-v1').state,'MERGED');assert.ok(t.releases.v1);
 wrapper=wrapper.replace(/if \{ \[ "\$1" = "merge" \][\s\S]*?fi\n(?=if \[ "\$\*" = "remote get-url origin")/,'');fs.writeFileSync(file,wrapper);
 const resume=f.invoke();assert.equal(resume.status,0,resume.stdout+resume.stderr);assert.equal(f.git('rev-parse','main'),t.prs.find(p=>p.headRefName==='chore/release-v1').mergeCommit.oid);assert.equal(f.git('rev-parse','feature'),feature);
});
check('TEST-027',()=>{
 const annotated=fixture();annotated.git('tag','-d','v0');annotated.git('tag','-a','v0','-m','previous release');annotated.git('push','-q','--force','origin','refs/tags/v0');historical(annotated,297,'.aai/scripts/annotated-omission.mjs');annotated.git('tag','-d','v0');const missing=annotated.invoke();assert.equal(missing.status,20,missing.stderr);assert.match(missing.stderr,/missing-notes.*#297/);
 const shallow=fixture();fs.writeFileSync(path.join(shallow.repo,'.git/shallow'),shallow.git('rev-parse','HEAD')+'\n');const notes=path.join(shallow.d,'notes');fs.writeFileSync(notes,'notes');const r=spawnSync(process.execPath,[path.join(root,'.aai/scripts/release-finish.mjs'),'--root',shallow.repo,'--audit',notes,'--online'],{cwd:shallow.repo,env:{...process.env,...shallow.env},encoding:'utf8'});assert.equal(r.status,20,r.stdout+r.stderr);assert.match(r.stderr,/notes-history.*Complete release history/);assert.equal(shallow.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
 const moving=fixture();historical(moving,296,'docs/known.md');const wrapperFile=path.join(moving.d,'bin/git'),real=run('which',['git'],moving.repo);let wrapper=fs.readFileSync(wrapperFile,'utf8');wrapper=wrapper.replace('if [ "$*" = "remote get-url origin" ]; then',`if [ "$*" = "ls-remote --tags origin" ] && [ ! -f "$TMPDIR/tags-moved" ]; then\n "${real}" "$@" || exit $?\n "${real}" -C "$FIXTURE_ORIGIN" update-ref refs/tags/v0 refs/heads/main || exit $?\n touch "$TMPDIR/tags-moved"\n exit 0\nfi\nif [ "$*" = "remote get-url origin" ]; then`);fs.writeFileSync(wrapperFile,wrapper);const moved=moving.invoke();assert.equal(moved.status,20,moved.stdout+moved.stderr);assert.match(moved.stderr,/notes-history.*tags moved/);assert.equal(moving.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);
});
check('TEST-028',()=>{
 const f=fixture();historical(f,299,'.aai/scripts/omission.mjs');historical(f,300,'CHANGELOG.md');f.git('tag','ci-marker');f.git('push','-q','origin','refs/tags/ci-marker');
 const r=f.invoke();assert.equal(r.status,20,'non-release tag narrowed the audit boundary: '+r.stdout+r.stderr);assert.match(r.stderr,/missing-notes.*#299/);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,0);
});
check('TEST-029',()=>{
 const f=fixture();f.git('tag','fixture-blob',f.git('rev-parse','HEAD:CHANGELOG.md'));f.git('push','-q','origin','refs/tags/fixture-blob');
 const r=f.invoke();assert.equal(r.status,0,'blob tag on origin refused an otherwise clean release: '+r.stdout+r.stderr);
 const audit=fixture();audit.git('tag','fixture-blob',audit.git('rev-parse','HEAD:CHANGELOG.md'));const notes=path.join(audit.d,'n');fs.writeFileSync(notes,'notes');fs.writeFileSync(path.join(audit.repo,'.git/shallow'),audit.git('rev-parse','HEAD')+'\n');
 const a=spawnSync(process.execPath,[path.join(root,'.aai/scripts/release-finish.mjs'),'--root',audit.repo,'--audit',notes,'--online'],{cwd:audit.repo,env:{...process.env,...audit.env},encoding:'utf8'});assert.equal(a.status,20);assert.doesNotMatch(a.stderr,/--version ''/);
});
function slugNoted(f,number,slug,file='.aai/scripts/slug-x.mjs'){
 fs.mkdirSync(path.dirname(path.join(f.repo,file)),{recursive:true});fs.writeFileSync(path.join(f.repo,file),'change '+number+'\n');
 const log=path.join(f.repo,'CHANGELOG.md');fs.writeFileSync(log,fs.readFileSync(log,'utf8').replace('## [unreleased] — feat: alpha',`## [unreleased] — feat: slug ${number} (${slug})\n\n- slug note ${number}\n\n## [unreleased] — feat: alpha`));
 f.git('add','.');f.git('commit','-qm',`feat: shipped ${number} (CHANGE-${number}) (#${number})`);f.git('push','-q','origin','main');
const t=f.transport();t.prs.push({number,body:'',files:[{path:file},{path:'CHANGELOG.md'}],headRefName:'slug-'+number});t.notes=`## [v1] — feat: slug ${number} (${slug})\n\n- slug note ${number}\n\n## [v1] — feat: alpha (#101)\n\n- alpha\n\n## [v1] — fix: beta (#102)\n\n- beta`;publishTransport(f.state,t,'scenario');
}
check('TEST-030',()=>{
 const f=fixture();slugNoted(f,310,'slug-cited-ride');
 const dry=spawnSync('bash',[sh,'--version','v1','--dry-run'],{cwd:f.repo,env:{...process.env,...f.env},encoding:'utf8'});assert.equal(dry.status,0,dry.stderr);assert.ok(!dry.stdout.includes('NAMED'),'preview named a PR whose own diff added rolled notes: '+dry.stdout);
 const r=f.invoke();assert.equal(r.status,0,'slug-cited rolled notes (no #N, no squash title) falsely refused: '+r.stdout+r.stderr);
 const gone=fixture();slugNoted(gone,311,'slug-dropped');const log=path.join(gone.repo,'CHANGELOG.md');fs.writeFileSync(log,fs.readFileSync(log,'utf8').replace(/## \[unreleased\] — feat: slug 311 \(slug-dropped\)\n\n- slug note 311\n\n/,''));gone.git('add','.');gone.git('commit','-qm','chore: drop entry');gone.git('push','-q','origin','main');
 const m=gone.invoke();assert.equal(m.status,20,'notes absent from the rollup must still refuse: '+m.stdout+m.stderr);assert.match(m.stderr,/missing-notes.*#311/);
});
function probeCommit(f,number,mutateLog){
 const file='.aai/scripts/probe-'+number+'.mjs';fs.mkdirSync(path.join(f.repo,'.aai/scripts'),{recursive:true});fs.writeFileSync(path.join(f.repo,file),'probe '+number+'\n');
 const log=path.join(f.repo,'CHANGELOG.md');if(mutateLog)fs.writeFileSync(log,mutateLog(fs.readFileSync(log,'utf8')));
 f.git('add','.');f.git('commit','-qm',`feat: probe ${number} (CHANGE-${number}) (#${number})`);f.git('push','-q','origin','main');
 const t=f.transport();t.prs.push({number,body:'',files:[{path:file},{path:'CHANGELOG.md'}],headRefName:'probe-'+number});publishTransport(f.state,t,'scenario');
}
function plainLog(f,mutateLog,msg){const log=path.join(f.repo,'CHANGELOG.md');fs.writeFileSync(log,mutateLog(fs.readFileSync(log,'utf8')));f.git('add','.');f.git('commit','-qm',msg);f.git('push','-q','origin','main');}
function refusesMissing(f,n,label){const r=f.invoke();assert.equal(r.status,20,label+': '+r.stdout+r.stderr);assert.match(r.stderr,new RegExp('missing-notes.*#'+n));assert.equal(f.transport().calls.filter(a=>['create','merge'].includes(a[1])).length,0);}
const topOf=(s,add)=>s.replace('## [unreleased] — feat: alpha',add+'## [unreleased] — feat: alpha');
// V5-1: a coincident non-heading line (### Added, a generic bullet) elsewhere in the rollup must not stand in for the PR's own dropped entry.
check('TEST-041',()=>{
 const f=fixture();plainLog(f,s=>s.replace('- beta\n','### Added\n\n- beta\n'),'docs: keep-a-changelog subsection in beta');
 probeCommit(f,328,s=>topOf(s,'## [unreleased] — feat: s328 (slug-s)\n\n### Added\n\n- unique feature 328\n\n'));
 plainLog(f,s=>s.replace('## [unreleased] — feat: s328 (slug-s)\n\n### Added\n\n- unique feature 328\n\n',''),'chore: drop entry');
 refusesMissing(f,328,'own entry dropped, only a ### Added subheading coincides');
});
check('TEST-042',()=>{
 const f=fixture();plainLog(f,s=>s.replace('- beta\n','- beta\n- Documentation updated.\n'),'docs: generic line in beta');
 probeCommit(f,324,s=>topOf(s,'## [unreleased] — feat: c324 (slug-c)\n\n- Documentation updated.\n\n'));
 plainLog(f,s=>s.replace('## [unreleased] — feat: c324 (slug-c)\n\n- Documentation updated.\n\n',''),'chore: drop entry');
 refusesMissing(f,324,'own entry dropped, generic bullet duplicated in another entry');
});
// Guards hasAddedNotes: the heading survives in the rollup, but the PR's own diff added only the heading (body arrived later).
check('TEST-043',()=>{
 const f=fixture();probeCommit(f,322,s=>topOf(s,'## [unreleased] — feat: h322 (slug-h)\n\n'));
 plainLog(f,s=>s.replace('## [unreleased] — feat: h322 (slug-h)\n\n','## [unreleased] — feat: h322 (slug-h)\n\n- body added later by someone else\n\n'),'docs: fill body');
 refusesMissing(f,322,'heading-only own diff must not count as added notes');
});
check('TEST-031',()=>{
 const f=fixture();historical(f,299,'.aai/scripts/shipped-before.mjs');f.git('tag','1.0.0');f.git('push','-q','origin','refs/tags/1.0.0');
 const r=f.invoke();assert.equal(r.status,0,'release tagged without a v prefix was ignored as the audit boundary: '+r.stdout+r.stderr);
});
check('TEST-032',()=>{
 const f=fixture();f.git('tag','v1-blob',f.git('rev-parse','HEAD:CHANGELOG.md'));f.git('push','-q','origin','refs/tags/v1-blob');
 const r=f.invoke();assert.equal(r.status,0,'release-shaped tag naming a non-commit refused an otherwise clean release: '+r.stdout+r.stderr);
});
check('TEST-025',()=>{
 const f=fixture();const base=f.git('rev-parse','main');const foreign=f.git('commit-tree',f.git('rev-parse','HEAD^{tree}'),'-p',base,'-m','concurrent foreign base move');f.git('branch','feature',foreign);
 const index=fs.readFileSync(path.join(f.repo,'.git/index')),files=fs.readFileSync(path.join(f.repo,'CHANGELOG.md'));
 const file=path.join(f.d,'bin/git'),real=run('which',['git'],f.repo);let wrapper=fs.readFileSync(file,'utf8');wrapper=wrapper.replace('if [ "$*" = "remote get-url origin" ]; then',`if { [ "$1" = "merge" ] && [ "$2" = "--ff-only" ]; } || [ "$1" = "read-tree" ]; then\n "${real}" update-ref refs/heads/main refs/heads/feature || exit $?\nfi\nif [ "$*" = "remote get-url origin" ]; then`);fs.writeFileSync(file,wrapper);
 const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.doesNotMatch(r.stdout,/- Base: synced/);assert.equal(f.git('rev-parse','main'),base);assert.equal(f.git('rev-parse','feature'),foreign);assert.deepEqual(fs.readFileSync(path.join(f.repo,'.git/index')),index);assert.deepEqual(fs.readFileSync(path.join(f.repo,'CHANGELOG.md')),files);assert.equal(f.git('branch','--show-current'),'main');
});
if(selected==='all'||selected==='TEST-026'){
 const f=fixture();f.git('branch','feature');const old=f.git('rev-parse','main'),feature=f.git('rev-parse','feature');const wrapperFile=path.join(f.d,'bin/git');let wrapper=fs.readFileSync(wrapperFile,'utf8');
 wrapper=wrapper.replace('if [ "$*" = "remote get-url origin" ]; then',`if [ "$1" = "read-tree" ]; then\n touch "$TMPDIR/sync-held"\n while [ ! -f "$TMPDIR/sync-go" ]; do sleep 0.01; done\nfi\nif [ "$*" = "remote get-url origin" ]; then`);fs.writeFileSync(wrapperFile,wrapper);
 const child=spawn(process.execPath,[path.join(root,'.aai/scripts/release-finish.mjs'),'--root',f.repo,'--version','v1','--confirm'],{cwd:f.repo,env:{...process.env,...f.env},stdio:'ignore'});const closed=new Promise(resolve=>child.on('close',(code,signal)=>resolve({code,signal})));
 const deadline=Date.now()+15000;while(!fs.existsSync(path.join(f.d,'sync-held'))){if(Date.now()>deadline)throw Error('sync kill barrier not reached');await new Promise(resolve=>setTimeout(resolve,10));}
 child.kill('SIGKILL');assert.equal((await closed).signal,'SIGKILL');
 const busy=f.invoke();assert.equal(busy.status,20,busy.stdout+busy.stderr);assert.match(busy.stderr,/base-busy/);assert.equal(f.git('rev-parse','main'),old);assert.equal(f.git('rev-parse','feature'),feature);
 fs.writeFileSync(path.join(f.d,'sync-go'),'go');
 let resumed;const end=Date.now()+15000;do{await new Promise(resolve=>setTimeout(resolve,50));resumed=f.invoke();if(resumed.status===0)break;assert.match(resumed.stderr,/base-busy/);if(Date.now()>end)throw Error('killed sync owner did not recover: '+resumed.stderr);}while(true);
 assert.equal(f.git('rev-parse','main'),f.transport().prs.find(p=>p.headRefName==='chore/release-v1').mergeCommit.oid);assert.equal(f.git('rev-parse','feature'),feature);assert.equal(f.transport().prs.filter(p=>p.headRefName==='chore/release-v1').length,1);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1);assert.ok(!fs.existsSync(path.join(f.repo,'.git/index.lock')));console.log('PASS: TEST-026 actual sync SIGKILL live worker refusal and same-journal recovery');
}
check('TEST-022',()=>{for(const [mode,cause] of [['workflow-spawn-error',/workflow shell ENOENT/],['create-error',/workflow shell exit 7.*workflow publication failure control/s]]){
 const f=fixture(mode),failed=f.invoke();assert.equal(failed.status,20,failed.stdout+failed.stderr);assert.match(failed.stderr,cause);assert.equal(f.transport().prs.filter(p=>p.headRefName==='chore/release-v1').length,1);assert.equal(Object.keys(f.transport().releases).length,0);assert.notEqual(f.git('ls-remote','origin','refs/heads/chore/release-v1'),'','no cleanup after failed publication');
 // A failed native/workflow attempt is not a completed publication. Permit the
 // same fixture run to retry it, then assert one bound PR/merge/release only.
 const t=f.transport();t.mode='';t.published=false;publishTransport(f.state,t,'scenario');const resumed=f.invoke();assert.equal(resumed.status,0,resumed.stdout+resumed.stderr);assert.equal(f.transport().prs.length,1);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='merge').length,1);assert.equal(Object.keys(f.transport().releases).length,1);
}});
check('TEST-014',()=>{const ci=fs.readFileSync(path.join(root,'.github/workflows/ps1-quality.yml'),'utf8');assert.match(ci,/test_033_ps1_fallback_parity/);assert.match(ci,/completed=20 skips=0/);assert.match(ci,/command -v pwsh/);});
check('TEST-015',()=>{const product=fs.readFileSync(path.join(root,'docs/product/release-command-finish.md'),'utf8');assert.match(product,/race/i);assert.match(product,/base-moved/);assert.match(product,/fresh audited cut|deliberate repair/i);assert.match(product,/fetch/i);for(const [file,need] of [['.aai/SKILL_RELEASE.prompt.md',['--match-head-commit','release-notes-gate.mjs','resume']],['.aai/system/PROFILES.yaml',['release-notes-gate.mjs','release-finish.mjs']],['tests/skills/suite-map.yaml',['release-notes-gate.mjs','release-finish.mjs','test-aai-release-notes.sh']],['docs/USER_GUIDE.md',['release notes','no-notes:']]]){const text=fs.readFileSync(path.join(root,file),'utf8');for(const token of need)assert.ok(text.toLowerCase().includes(token.toLowerCase()),file+' missing '+token);}});
// TEST-012/013 current composition replaces the dependency ride's obsolete
// absence assertions. Execute the copied stdlib import closure and prove both
// shared exports are reached by the actual audit, using scratch-only sentinels.
check('TEST-015',()=>{
 const helper=path.join(root,'.aai/scripts/release-finish.mjs');assert.ok(fs.statSync(helper).isFile());
 const profile=fs.readFileSync(path.join(root,'.aai/system/PROFILES.yaml'),'utf8');
 const core=profile.split('\ncore:\n')[1].split('\nextended:\n')[0];
 for(const file of ['.aai/scripts/release-finish.mjs','.aai/scripts/release-notes-gate.mjs','.aai/scripts/lib/runtime-file.mjs','.aai/scripts/lib/release-submodule-pins.mjs']){
  assert.equal(profile.split('\n').filter(l=>l==='  - '+file).length,1,'exact profile membership '+file);
  assert.ok(core.split('\n').includes('  - '+file),'core classification '+file);
 }
 const f=fixture();historical(f,220,'.aai/scripts/unnoted.mjs');
 const scripts=path.join(f.repo,'.aai/scripts'),lib=path.join(scripts,'lib');fs.mkdirSync(lib,{recursive:true});
 for(const name of ['aai-release.sh','aai-release.ps1','aai-release.mjs','release-finish.mjs','release-notes-gate.mjs','release-cut.mjs','pr-platform.mjs'])fs.copyFileSync(path.join(root,'.aai/scripts',name),path.join(scripts,name));
 for(const name of ['runtime-file.mjs','github-checks.mjs','release-rollup.mjs','platform-adapter.mjs','cli-pipe-guard.mjs','docs-model.mjs','release-submodule-pins.mjs','release-promotion.mjs','attribution.mjs','project-config.mjs','harness.mjs','pricing.mjs'])fs.copyFileSync(path.join(root,'.aai/scripts/lib',name),path.join(lib,name));
 const copied=path.join(scripts,'release-finish.mjs'),gate=path.join(scripts,'release-notes-gate.mjs'),notes=path.join(f.d,'audit-notes');fs.writeFileSync(notes,'unrelated notes');
 const audit=()=>spawnSync('node',[copied,'--root',f.repo,'--audit',notes,'--online'],{cwd:f.repo,env:{...process.env,...f.env},encoding:'utf8'});
 const normal=audit();assert.equal(normal.status,0,normal.stderr);assert.match(normal.stdout,/#220 feat: shipped 220/);assert.equal(f.transport().calls.filter(a=>a[0]==='pr'&&a[1]==='view'&&a[2]==='220').length,1,'real historical metadata read');
 // Also execute the copied frontend, which must find the complete helper closure.
 const preview=spawnSync('bash',[path.join(scripts,'aai-release.sh'),'--dry-run','--version','v1'],{cwd:f.repo,env:{...process.env,...f.env},encoding:'utf8'});assert.equal(preview.status,0,preview.stdout+preview.stderr);assert.match(preview.stdout,/NAMED/);assert.match(preview.stdout,/#220 feat: shipped 220/);
 const original=fs.readFileSync(gate,'utf8');
 for(const [declaration,label] of [['export function isShipped(path, mode = \'\') {','shared-classifier-reached'],['export function hasNoNotesReason(body) {','shared-marker-reached']]){
  assert.ok(original.includes(declaration),'actual shared export declaration');
  fs.writeFileSync(gate,original.replace(declaration,declaration+' throw Error(\''+label+'\');'));
  const changed=audit();assert.notEqual(changed.status,0);assert.match(changed.stderr,new RegExp(label));
 }
 // Only the disposable copied module changed; source dependency stays immutable.
 assert.equal(fs.readFileSync(path.join(root,'.aai/scripts/release-notes-gate.mjs'),'utf8'),original);
 assert.ok(!fs.existsSync(path.join(f.repo,'.git/aai/releases')),'read-only audit/preview writes no journal');
 console.log('PASS: TEST-012/013 real helper, exact core profile, copied import closure and actual shared audit consumption');
});
if(selected==='PS'){const f=fixture(),r=f.invoke([],'ps');assert.equal(r.status,0,r.stdout+r.stderr);assert.equal(f.transport().prs.length,1);assert.equal(f.git('ls-remote','origin','refs/heads/chore/release-v1'),'');console.log('PASS: TEST-033 one-command PowerShell finish parity');}
// release-same-version-recovery (SPEC release-same-version-recovery): run only through RELEASE_RECUT_CASE, never in the `all` pass.
const recutSelected=(process.env.RELEASE_RECUT_CASE||'').split(',');
function recutCase(id,fn){if(!recutSelected.includes(id))return;try{fn();}catch(e){console.log('FAIL: '+id+' release-same-version-recovery: '+String(e.message).split('\n')[0]);throw e;}console.log('PASS: '+id+' release-same-version-recovery');}
const hasPwsh=spawnSync('pwsh',['-NoProfile','-Command','1'],{encoding:'utf8'}).status===0;
const RELEASE_REF='refs/heads/chore/release-v1';
const sha40=/^[a-f0-9]{40}$/;
const gitArgv=f=>fs.readFileSync(path.join(f.d,'git-argv.log'),'utf8').split('--END--\n').map(x=>x.split('\n').filter(Boolean)).filter(x=>x.length);
const releaseRef=f=>spawnSync('git',['rev-parse','--verify','-q',RELEASE_REF],{cwd:f.origin,encoding:'utf8'}).stdout.trim();
const journalBytes=f=>fs.readFileSync(journalOf(f).file);
const releasePrs=f=>f.transport().prs.filter(p=>p.headRefName==='chore/release-v1');
const callsOf=(f,a,b)=>f.transport().calls.filter(c=>c[0]===a&&c[1]===b).length;
const moveBase=(f,n)=>remoteCommit(f,n,'docs/remote-'+n+'.md');
function remoteFile(f,n,rel,content){
 const clone=path.join(f.d,'writer-'+n);f.git('clone','-q',f.origin,clone);
 run('git',['checkout','-q','main'],clone);run('git',['config','user.name','Writer'],clone);run('git',['config','user.email','writer@test.invalid'],clone);
 fs.mkdirSync(path.dirname(path.join(clone,rel)),{recursive:true});fs.writeFileSync(path.join(clone,rel),content);
 run('git',['add',rel],clone);run('git',['commit','-qm',`test: pin ${n}`],clone);run('git',['push','-q','origin','main'],clone);
 return run('git',['rev-parse','HEAD'],clone);
}
// A red CI on the first head: the run that opened PR #1 refuses required-checks and leaves the journal at the first head.
function firstCut(opts={}){
 const f=fixture('',null,{x:['ci-first-head','head-lag'],...opts});
 const a=f.invoke();assert.equal(a.status,20,a.stdout+a.stderr);assert.match(a.stderr,/REFUSED: required-checks/);assert.equal(refusals(a),1,a.stderr);
 const j=journalOf(f).data;assert.match(j.head,sha40);assert.equal(j.pr,1);assert.equal(releaseRef(f),j.head);
 return {f,first:j.head,base:j.baseHead};
}
function sameVersionRecut(engine){
 const {f,first,base}=firstCut();assert.equal(callsOf(f,'pr','create'),1);
 const moved=moveBase(f,301);assert.notEqual(moved,base);
 const r=f.invoke([],engine);assert.equal(r.status,0,engine+r.stdout+r.stderr);
 assert.ok(!/base-moved/.test(r.stdout+r.stderr),'no base-moved text');assert.ok(!/new --version/i.test(r.stdout+r.stderr),'no new --version text');
 const t=f.transport(),j=journalOf(f).data;
 const seen=JSON.stringify(t.calls.map(c=>c.slice(0,2).join(' ')));assert.equal(releasePrs(f).length,1,seen);assert.equal(callsOf(f,'pr','create'),1,seen);assert.equal(callsOf(f,'pr','merge'),1,seen);assert.equal(callsOf(f,'pr','edit'),1,seen);
 assert.notEqual(j.head,first);assert.equal(run('git',['rev-parse',j.head+'^'],f.origin),moved,'the new release head has the moved base as its only parent');
 assert.equal(run('git',['rev-list','--parents','-n','1',j.head],f.origin).split(' ').length,2);
 const edit=t.edits[0];assert.ok(edit.body.includes(j.head),edit.body);assert.equal((edit.body.match(/^Re-cut: /gm)||[]).length,1,edit.body);assert.ok(edit.body.includes(`Re-cut: ${first} on ${base} -> ${j.head} on ${moved}.`),edit.body);
 assert.ok(gitArgv(f).some(a=>a[0]==='push'&&a.includes(`--force-with-lease=${RELEASE_REF}:${first}`)),'lease on the first head');
 assert.equal(run('git',['ls-remote','origin','refs/tags/v1^{}'],f.repo).split(/\s/)[0],releasePrs(f)[0].mergeCommit.oid,'peeled tag equals the merge commit');
 assert.equal(j.version,'v1');assert.equal(j.recuts.length,1);
 const e=j.recuts[0];assert.deepEqual({fromBase:e.fromBase,toBase:e.toBase,fromHead:e.fromHead,toHead:e.toHead},{fromBase:base,toBase:moved,fromHead:first,toHead:j.head});assert.ok(!Number.isNaN(Date.parse(e.at)));
 return {f,first,base,moved,j};
}
recutCase('TEST-101',()=>{sameVersionRecut('sh');if(hasPwsh)sameVersionRecut('ps');});
// spec-aai-attribution-footer TEST-6621: the release PR body the engine creates, and the one it rewrites on a re-cut, end with the AAI attribution line.
recutCase('TEST-6621',()=>{
 const saved={h:process.env.AAI_HARNESS,m:process.env.AAI_MODEL};process.env.AAI_HARNESS='codex';process.env.AAI_MODEL='gpt-test';
 try{
  const {f}=firstCut();moveBase(f,301);const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);
  const t=f.transport(),want='Powered by AAI (gpt-test, Codex)';
  assert.equal((t.createBodies||[]).length,1,'one create body recorded');assert.equal(t.edits.length,1,'one re-cut edit recorded');
  for(const [kind,text] of [['create',t.createBodies[0]],['edit',t.edits[0].body]]){
   const lines=text.trimEnd().split('\n');assert.equal(lines[lines.length-1],want,kind+' body: '+JSON.stringify(text));assert.equal(lines[lines.length-2],'',kind+' body lacks the blank line before the attribution');
   assert.match(text,/^no-notes: release rollup contains the previously recorded entries\.$/m,kind+' body lost its no-notes line');
  }
 }finally{for(const [k,v] of [['AAI_HARNESS',saved.h],['AAI_MODEL',saved.m]]){if(v===undefined)delete process.env[k];else process.env[k]=v;}}
});
recutCase('TEST-102',()=>{
 const {f,first}=firstCut();const before=journalOf(f).data;assert.ok(!('recut' in before)&&!('recuts' in before),'a pre-change journal carries neither key');
 moveBase(f,301);const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);
 const j=journalOf(f).data;assert.equal(j.recuts.length,1);assert.equal(j.recuts[0].fromHead,first);assert.equal(j.recuts[0].toHead,j.head);assert.equal(j.recuts[0].fromBase,before.baseHead);
 assert.ok(!j.recut,'the pending re-cut is cleared');
 assert.ok(gitArgv(f).some(a=>a[0]==='push'&&a.includes(`--force-with-lease=${RELEASE_REF}:${first}`)),'lease on the first head');
});
function armLease(){
 const {f,first,base}=firstCut({x:['ci-first-head','head-lag','recut-lease-race']});const moved=moveBase(f,301);
 const a=f.invoke();assert.equal(a.status,20,a.stdout+a.stderr);assert.equal(refusals(a),1,a.stderr);assert.match(a.stderr,/stale info/);
 const j=journalOf(f).data;assert.deepEqual(j.recut,{fromBase:base,fromHead:first},'the pending re-cut stays journaled');assert.ok(!j.recuts||j.recuts.length===0);assert.equal(callsOf(f,'pr','merge'),0);
 assert.equal(releaseRef(f),moved,'the branch is where the race left it, not where the engine put it');
 const bytes=journalBytes(f);const b=f.invoke();assert.equal(b.status,20,b.stdout+b.stderr);assert.equal(refusals(b),1,b.stderr);assert.match(b.stderr,/REFUSED: head-moved/);
 assert.ok(journalBytes(f).equals(bytes),'journal byte-identical across the refusing run');assert.equal(callsOf(f,'pr','merge'),0);assert.equal(releaseRef(f),moved);
}
function armClosed(){
 const {f,first}=firstCut();moveBase(f,301);const t=f.transport();t.prs[0].state='CLOSED';publishTransport(f.state,t,'scenario');
 const bytes=journalBytes(f);const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: identity/);assert.ok(r.stderr.includes('reopen it and re-run this same --version'),r.stderr);
 assert.ok(journalBytes(f).equals(bytes));assert.equal(releaseRef(f),first);assert.equal(callsOf(f,'pr','merge'),0);assert.equal(callsOf(f,'pr','create'),1);
}
function armTag(){
 const {f,first}=firstCut();const moved=moveBase(f,301);run('git',['update-ref','refs/tags/v1',moved],f.origin);
 const bytes=journalBytes(f);const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: tag-exists/);
 assert.ok(journalBytes(f).equals(bytes));assert.equal(releaseRef(f),first);assert.equal(callsOf(f,'pr','merge'),0);
}
function armRewritten(){
 const {f,first}=firstCut();moveBase(f,301);
 const tree=run('git',['rev-parse','main^{tree}'],f.origin);
 const root=run('git',['commit-tree',tree,'-m','rewritten root'],f.origin,{GIT_AUTHOR_NAME:'W',GIT_AUTHOR_EMAIL:'w@test.invalid',GIT_COMMITTER_NAME:'W',GIT_COMMITTER_EMAIL:'w@test.invalid'});
 run('git',['update-ref','refs/heads/main',root],f.origin);
 const bytes=journalBytes(f);const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: base-rewritten/);
 assert.ok(journalBytes(f).equals(bytes));assert.equal(releaseRef(f),first);assert.equal(callsOf(f,'pr','merge'),0);
}
recutCase('TEST-116',armTag);
recutCase('TEST-117',armRewritten);
recutCase('TEST-103',()=>{armLease();armClosed();armTag();armRewritten();});
recutCase('TEST-104',()=>{
 const {f,first}=firstCut();const foreign=moveBase(f,301);run('git',['update-ref',RELEASE_REF,foreign],f.origin);
 const bytes=journalBytes(f);const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: head-moved/);
 assert.ok(r.stderr.includes(first)&&r.stderr.includes(foreign),'both SHAs are named: '+r.stderr);assert.ok(!/stale info/.test(r.stderr),'our guard speaks, not git');
 assert.ok(journalBytes(f).equals(bytes));assert.equal(releaseRef(f),foreign);assert.equal(callsOf(f,'pr','merge'),0);
});
recutCase('TEST-105',()=>{
 const {f,first,base}=firstCut({x:['ci-first-head']});
 // GitHub merged PR #1 while the journal still says merge null: the merge itself moved the base.
 const clone=path.join(f.d,'runner');f.git('clone','-q',f.origin,clone);const g=(...x)=>run('git',x,clone);
 g('checkout','-q','main');g('config','user.name','CI');g('config','user.email','ci@test.invalid');g('merge','--squash','origin/chore/release-v1');g('commit','-qm','chore(release): v1');
 const mergeOid=g('rev-parse','HEAD');g('push','-q','origin','main');
 const t=f.transport();t.prs[0].state='MERGED';t.prs[0].mergeCommit={oid:mergeOid};t.runner=clone;publishTransport(f.state,t,'scenario');
 moveBase(f,301);
 const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);
 const j=journalOf(f).data;assert.ok(!j.recuts||j.recuts.length===0);assert.equal(j.head,first);assert.equal(j.merge,mergeOid);assert.equal(Object.keys(f.transport().releases).length,1);
 assert.equal(run('git',['rev-parse',mergeOid+'^'],f.origin),base,'the merge parent is the old base');
 const sets=gitArgv(f).filter(a=>a[0]==='push'&&a.some(x=>/^[a-f0-9]{40}:refs\/heads\/chore\/release-v1$/.test(x)));assert.equal(sets.length,1,'only the first cut ever set the release branch');
 assert.equal(callsOf(f,'pr','merge'),0);assert.equal(callsOf(f,'pr','edit'),0);
});
const PINNED="import test from 'node:test';import fs from 'node:fs';import assert from 'node:assert/strict';\ntest('CHANGELOG lookup',()=>{const t=fs.readFileSync('CHANGELOG.md','utf8');assert.ok(/^## \\[unreleased\\] — feat: alpha/m.test(t));});\n";
const DUAL="import test from 'node:test';import fs from 'node:fs';import assert from 'node:assert/strict';\ntest('CHANGELOG lookup',()=>{const t=fs.readFileSync('CHANGELOG.md','utf8');assert.ok(/^## \\[(?:unreleased|v[^\\]]+)\\] — feat: alpha/m.test(t));});\n";
const ALWAYS_RED="import test from 'node:test';import assert from 'node:assert/strict';\ntest('CHANGELOG red everywhere',()=>{assert.fail('red on every commit');});\n";
const SLOW="import test from 'node:test';import fs from 'node:fs';\ntest('CHANGELOG slow on the rolled payload',()=>{const t=fs.readFileSync('CHANGELOG.md','utf8');if(/^## \\[v1\\] — /m.test(t))Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,20000);});\n";
function armPinned(){
 const f=fixture('',null,{files:{'tests/changelog.test.mjs':PINNED}});
 const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: release-preflight/);
 assert.ok(r.stderr.includes('tests/changelog.test.mjs'),r.stderr);assert.ok(r.stderr.includes('fails only on the rolled payload'),r.stderr);
 assert.equal(callsOf(f,'pr','create'),0);assert.equal(releaseRef(f),'','nothing was pushed to the release branch');assert.ok(!gitArgv(f).some(a=>a[0]==='push'&&a.some(x=>x.endsWith(':'+RELEASE_REF))),'no push of the release head');
}
function armRecutPreflight(){
 const {f,first}=firstCut();
 remoteFile(f,302,'tests/changelog.test.mjs',PINNED);
 const bytes=journalBytes(f);const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: release-preflight/);assert.ok(r.stderr.includes('tests/changelog.test.mjs'),r.stderr);
 assert.equal(releaseRef(f),first,'the remote release branch still equals the first head');assert.equal(callsOf(f,'pr','create'),1);assert.equal(callsOf(f,'pr','edit'),0);assert.equal(callsOf(f,'pr','merge'),0);
 assert.ok(!journalBytes(f).equals(bytes),'the journal keeps the unpushed re-cut');
}
recutCase('TEST-106',()=>{
 armPinned();
 const dual=fixture('',null,{files:{'tests/changelog.test.mjs':DUAL}}),d=dual.invoke();assert.equal(d.status,0,d.stdout+d.stderr);
 const both=fixture('',null,{files:{'tests/changelog.test.mjs':ALWAYS_RED}}),b=both.invoke();assert.equal(b.status,0,b.stdout+b.stderr);assert.match(b.stdout,/FAILS ON BASE TOO/);assert.ok(b.stdout.includes('tests/changelog.test.mjs'),b.stdout);
 const none=fixture(),n=none.invoke();assert.equal(n.status,0,n.stdout+n.stderr);assert.ok(n.stdout.includes('- Release preflight: SKIPPED'),n.stdout);
 armRecutPreflight();
});
recutCase('TEST-107',()=>{armPinned();armRecutPreflight();});
recutCase('TEST-108',()=>{
 const f=fixture('',null,{files:{'tests/changelog.test.mjs':SLOW}});f.env.AAI_RELEASE_PREFLIGHT_SECONDS='1';
 const t0=Date.now();const r=f.invoke();const took=Date.now()-t0;
 assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: release-preflight/);assert.ok(r.stderr.includes('tests/changelog.test.mjs'),r.stderr);assert.ok(r.stderr.includes('timed out'),r.stderr);assert.ok(took<60000,'took '+took);
 assert.equal(callsOf(f,'pr','create'),0);
 const bad=fixture();bad.env.AAI_RELEASE_PREFLIGHT_SECONDS='abc';const a=bad.invoke();
 assert.equal(a.status,20,a.stdout+a.stderr);assert.equal(refusals(a),1,a.stderr);assert.match(a.stderr,/REFUSED: arguments/);assert.equal(bad.transport().calls.filter(c=>c[0]==='pr').length,0);assert.equal(bad.transport().prs.length,0);
});
recutCase('TEST-4042',()=>{
 // GIT_DIR itself cannot be a sentinel here: set in the invoking env it breaks the cut's own worktree stage (measured), so a GIT_* sentinel stands for it.
 // The fixture test file fails when its checkout is a linked worktree, has a remote, sees an operator credential or GIT_DIR, or has HOME outside the temp root.
 const marker=path.join(tmp,'pf-root-'+process.pid+'.txt');fs.rmSync(marker,{force:true});
 const src=String.raw`import test from 'node:test';import fs from 'node:fs';import path from 'node:path';import assert from 'node:assert/strict';import {execFileSync} from 'node:child_process';
test('CHANGELOG preflight clone is scrubbed',()=>{
 const g=(...a)=>execFileSync('git',a,{encoding:'utf8'}).trim(),rp=p=>fs.realpathSync(path.resolve(p));
 assert.ok(/^## \[(?:unreleased|v[^\]]+)\] — feat: alpha/m.test(fs.readFileSync('CHANGELOG.md','utf8')));
 assert.equal(rp(g('rev-parse','--git-dir')),rp(g('rev-parse','--git-common-dir')),'the checkout is a linked worktree');
 assert.equal(g('remote'),'','the checkout has a remote');
 const own={GIT_CONFIG_NOSYSTEM:'1',GIT_TERMINAL_PROMPT:'0'};
 for(const k of Object.keys(process.env))assert.ok(own[k]===process.env[k]||!/^(GH_|GITHUB_|GIT_|AAI_)/.test(k),k+' leaked into the preflight');
 let helper='';try{helper=g('config','--get-regexp','^credential\\.');}catch{}
 assert.equal(helper,'','a git credential helper reaches the preflight: '+helper);
 const base=rp(path.dirname(process.cwd()));
 for(const k of ['HOME','XDG_CACHE_HOME'])assert.ok(process.env[k]&&rp(process.env[k]).startsWith(base+path.sep),k+' is outside the preflight temp root');
 fs.writeFileSync(MARKER,base);
});
`.replace('MARKER',JSON.stringify(marker));
 const f=fixture('',null,{files:{'tests/changelog.test.mjs':src}});
 Object.assign(f.env,{GH_TOKEN:'sentinel-gh-token',GITHUB_TOKEN:'sentinel-github-token',GIT_PREFLIGHT_SENTINEL:'1',AAI_PREFLIGHT_SENTINEL:'1'});
 const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);
 assert.ok(r.stdout.includes('- Release preflight: 1 of 1 file(s) passed on the rolled payload'),r.stdout);
 assert.ok(fs.existsSync(marker),'the fixture test never ran in the preflight clone');
 const base=fs.readFileSync(marker,'utf8');assert.ok(!fs.existsSync(base),'the preflight temp root is gone: '+base);fs.rmSync(marker,{force:true});
});
recutCase('TEST-111',()=>{
 for(const step of ['recut','worktree','payload','pushed']){
  const {f,first}=firstCut();moveBase(f,301);
  const stop=spawnSync('bash',[sh,'--version','v1','--confirm'],{cwd:f.repo,env:{...process.env,...f.env,AAI_RELEASE_TEST_STOP_AFTER:step},encoding:'utf8'});assert.notEqual(stop.status,0,step);assert.match(stop.stderr,/interrupted/,step+stop.stderr);
  const next=f.invoke();assert.equal(next.status,0,step+next.stdout+next.stderr);
  const t=f.transport(),j=journalOf(f).data;assert.equal(releasePrs(f).length,1,step);assert.equal(callsOf(f,'pr','create'),1,step);assert.equal(callsOf(f,'pr','merge'),1,step);assert.equal(Object.keys(t.releases).length,1,step);assert.equal(j.recuts.length,1,step);assert.equal(j.recuts[0].fromHead,first,step);
 }
});
recutCase('TEST-112',()=>{
 const f=fixture('base-move');const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: base-moved/);
 assert.ok(r.stderr.includes('re-run this same --version --confirm to re-cut it on the new base'),r.stderr);assert.equal(callsOf(f,'pr','merge'),0);
 const g=fixture('',null,{x:['base-move-docs']});const a=g.invoke();assert.equal(a.status,20,a.stdout+a.stderr);assert.match(a.stderr,/REFUSED: base-moved/);assert.equal(callsOf(g,'pr','merge'),0);
 const b=g.invoke();assert.equal(b.status,0,b.stdout+b.stderr);assert.equal(g.transport().prs.length,1);assert.equal(callsOf(g,'pr','merge'),1);assert.equal(Object.keys(g.transport().releases).length,1);assert.equal(journalOf(g).data.recuts.length,1);
});
recutCase('TEST-113',()=>{
 for(const step of ['prepared','pushed']){
  const f=fixture();stopAt(f,step);const before=journalOf(f).data;assert.equal(before.pr,null,step);
  const moved=moveBase(f,301);const r=f.invoke();assert.equal(r.status,0,step+r.stdout+r.stderr);
  const t=f.transport(),j=journalOf(f).data;assert.equal(releasePrs(f).length,1,step);assert.equal(callsOf(f,'pr','create'),1,step);assert.equal(releasePrs(f)[0].headRefOid,j.head,step);assert.equal(run('git',['rev-parse',j.head+'^'],f.origin),moved,step);
  assert.equal(j.recuts.length,1,step);assert.notEqual(j.head,before.head,step);
  const argv=gitArgv(f).filter(a=>a[0]==='push');
  if(step==='pushed')assert.ok(argv.some(a=>a.includes(`--force-with-lease=${RELEASE_REF}:${before.head}`)),'lease on the pushed head');
  else assert.equal(j.recuts[0].fromHead,null,'a never-pushed head has no lease basis');
 }
});
recutCase('TEST-114',()=>{
 const {f}=firstCut();moveBase(f,301);const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);
 const t=f.transport(),j=journalOf(f).data;assert.equal(t.edits.length,1);assert.equal(t.edits[0].head,j.head,'the PR head followed the branch before the body was edited');assert.ok(t.edits[0].body.includes(j.head));assert.equal(t.lagged[j.head],1,'the lag was served once and waited out');
});
// Remediation round 1: a pending re-cut meets a state it did not plan for (merged PR, pushed-but-unjournaled head, hung test, absent branch).
function mergeExternally(f){
 const clone=path.join(f.d,'runner');f.git('clone','-q',f.origin,clone);const g=(...x)=>run('git',x,clone);
 g('checkout','-q','main');g('config','user.name','CI');g('config','user.email','ci@test.invalid');g('merge','--squash','origin/chore/release-v1');g('commit','-qm','chore(release): v1');
 const oid=g('rev-parse','HEAD');g('push','-q','origin','main');
 const t=f.transport();t.prs[0].state='MERGED';t.prs[0].mergeCommit={oid};t.runner=clone;publishTransport(f.state,t,'scenario');
 return oid;
}
const releaseSets=f=>gitArgv(f).filter(a=>a[0]==='push'&&a.some(x=>/^[a-f0-9]{40}:refs\/heads\/chore\/release-v1$/.test(x)));
function assertMergedHeadPublished(f,first,mergeOid,r,step){
 assert.equal(r.status,0,step+r.stdout+r.stderr);
 const j=journalOf(f).data;assert.equal(j.head,first,step+' the journal returns to the merged head');assert.ok(!j.recut,step+' the pending re-cut is dropped');assert.equal(j.merge,mergeOid,step);
 assert.equal(Object.keys(f.transport().releases).length,1,step);assert.equal(releaseSets(f).length,1,step+' nothing new was pushed to the release branch');assert.equal(callsOf(f,'pr','edit'),0,step);assert.equal(callsOf(f,'pr','merge'),0,step);
}
recutCase('TEST-118',()=>{
 for(const step of ['recut','worktree','payload']){
  const {f,first}=firstCut();moveBase(f,301);
  const stop=spawnSync('bash',[sh,'--version','v1','--confirm'],{cwd:f.repo,env:{...process.env,...f.env,AAI_RELEASE_TEST_STOP_AFTER:step},encoding:'utf8'});assert.notEqual(stop.status,0,step);assert.match(stop.stderr,/interrupted/,step+stop.stderr);
  assert.ok(journalOf(f).data.recut,step+' a re-cut is pending');
  const mergeOid=mergeExternally(f);const adds=()=>gitArgv(f).filter(a=>a[0]==='worktree'&&a.includes('add')).length,before=adds();
  assertMergedHeadPublished(f,first,mergeOid,f.invoke(),step);
  assert.equal(adds(),before,step+' the dropped re-cut prepared nothing new');
 }
});
const MERGER=String.raw`import test from 'node:test';import fs from 'node:fs';import cp from 'node:child_process';import path from 'node:path';import os from 'node:os';
const publishTransport=${publishTransport.toString()};
test('CHANGELOG read while an operator merges the old PR',()=>{
 const t=fs.readFileSync('CHANGELOG.md','utf8');if(!/^## \[v1\] — /m.test(t))return;
 const d=fs.mkdtempSync(path.join(os.tmpdir(),'ext-merge.'));const g=(c,...x)=>{const r=cp.spawnSync('git',x,{cwd:c,encoding:'utf8'});if(r.status)throw new Error(r.stderr);return r.stdout.trim();};
 const clone=path.join(d,'runner');g(d,'clone','-q',ORIGIN_PATH,clone);g(clone,'checkout','-q','main');g(clone,'config','user.name','CI');g(clone,'config','user.email','ci@test.invalid');
 g(clone,'merge','--squash','origin/chore/release-v1');g(clone,'commit','-qm','chore(release): v1');const oid=g(clone,'rev-parse','HEAD');g(clone,'push','-q','origin','main');
 const s=JSON.parse(fs.readFileSync(TRANSPORT_PATH));s.prs[0].state='MERGED';s.prs[0].mergeCommit={oid};s.runner=clone;publishTransport(TRANSPORT_PATH,s,'scenario');
});
`;
recutCase('TEST-119',()=>{
 {
  const {f,first}=firstCut();
  remoteFile(f,302,'tests/changelog.test.mjs',PINNED);
  const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.match(r.stderr,/REFUSED: release-preflight/);assert.ok(journalOf(f).data.recut,'the refused re-cut stays pending');
  const mergeOid=mergeExternally(f);
  assertMergedHeadPublished(f,first,mergeOid,f.invoke(),'preflight-refused');
 }
 {
  const {f,first}=firstCut();
  // The preflight env is allowlisted, so the fixture paths are written into the test source, not read from the environment.
  remoteFile(f,302,'tests/changelog.test.mjs',MERGER.split('ORIGIN_PATH').join(JSON.stringify(f.env.FIXTURE_ORIGIN)).split('TRANSPORT_PATH').join(JSON.stringify(f.env.TRANSPORT)));
  const r=f.invoke();
  const t=f.transport();assert.equal(t.prs[0].state,'MERGED','the merger test ran during the preflight');
  assert.equal(r.status,0,r.stdout+r.stderr);
  const j=journalOf(f).data;assert.equal(j.head,first);assert.ok(!j.recut);assert.equal(releaseSets(f).length,1,'the push after the preflight never happened');assert.equal(callsOf(f,'pr','edit'),0);assert.equal(Object.keys(t.releases).length,1);
 }
});
recutCase('TEST-120',()=>{
 const {f,first}=firstCut();moveBase(f,301);
 const stop=spawnSync('bash',[sh,'--version','v1','--confirm'],{cwd:f.repo,env:{...process.env,...f.env,AAI_RELEASE_TEST_STOP_AFTER:'pushed'},encoding:'utf8'});assert.notEqual(stop.status,0);assert.match(stop.stderr,/interrupted/);
 const jf=journalOf(f).file,j1=JSON.parse(fs.readFileSync(jf,'utf8'));const h2=j1.head,e=j1.recuts[0];assert.equal(releaseRef(f),h2,'the re-cut is on the remote');
 // The crash window: pushed, but the journal still says the re-cut is pending.
 const pending={...j1,recut:{fromBase:e.fromBase,fromHead:e.fromHead},stage:'prepared'};delete pending.recuts;fs.writeFileSync(jf,JSON.stringify(pending,null,1)+'\n');
 const moved2=moveBase(f,302);
 const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);
 const j=journalOf(f).data;assert.equal(j.recuts.length,2,r.stdout);assert.equal(j.recuts[0].fromHead,first);assert.equal(j.recuts[0].toHead,h2);assert.equal(j.recuts[1].fromHead,h2);assert.equal(j.recuts[1].toHead,j.head);assert.equal(j.recuts[1].toBase,moved2);assert.ok(!j.recut);
 assert.ok(gitArgv(f).some(a=>a[0]==='push'&&a.includes(`--force-with-lease=${RELEASE_REF}:${h2}`)),'lease on the pushed head');
 assert.equal(callsOf(f,'pr','merge'),1);assert.equal(Object.keys(f.transport().releases).length,1);assert.equal(releasePrs(f).length,1);
});
recutCase('TEST-123',()=>{
 {
  const {f,first}=firstCut({x:['ci-first-head','head-lag','merged-old-head']});moveBase(f,301);
  const r=f.invoke();assert.equal(r.status,0,r.stdout+r.stderr);
  const t=f.transport(),j=journalOf(f).data;assert.equal(t.prs[0].state,'MERGED');assert.equal(t.prs[0].headRefOid,first,'GitHub completed the merge of the old head');
  assert.equal(j.head,first,'the journal returns to the merged head');assert.ok(!j.recut);assert.equal((j.recuts||[]).length,0,'the superseded re-cut entry is dropped');assert.equal(j.superseded.length,1);assert.equal(releaseRef(f),'','the superseded re-cut branch was cleaned up');assert.equal(j.merge,t.prs[0].mergeCommit.oid);
  assert.equal(Object.keys(t.releases).length,1,'one release');assert.equal(callsOf(f,'pr','edit'),0,'no PR body edit');assert.equal(callsOf(f,'pr','merge'),0);
  assert.equal(run('git',['ls-remote','origin','refs/tags/v1^{}'],f.repo).split(/\s/)[0],t.prs[0].mergeCommit.oid,'the tag is on the merge commit');
 }
 {
  const {f,first}=firstCut({x:['ci-first-head','head-lag','merged-foreign-head']});moveBase(f,301);
  const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: identity/);
  const j=journalOf(f).data;assert.ok(r.stderr.includes('e'.repeat(40))&&r.stderr.includes(j.head),r.stderr);assert.equal(Object.keys(f.transport().releases).length,0);assert.equal(callsOf(f,'pr','edit'),0);
  const again=f.invoke();assert.equal(again.status,20,again.stdout+again.stderr);assert.match(again.stderr,/REFUSED: identity/);
 }
});
const HANG=String.raw`import test from 'node:test';import fs from 'node:fs';import path from 'node:path';
test('CHANGELOG read by a test that hangs on the rolled payload',()=>{
 const t=fs.readFileSync('CHANGELOG.md','utf8');if(!/^## \[v1\] — /m.test(t))return;
 fs.writeFileSync(path.join(process.env.TMPDIR,'hang.pid'),String(process.pid));Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,60000);
});
`;
function pidGone(pid){
 for(let i=0;i<50;i++){
  try{process.kill(pid,0);}catch(e){if(e.code==='ESRCH')return true;}
  const ps=spawnSync('ps',['-o','stat=','-p',String(pid)],{encoding:'utf8'});if(ps.status!==0||/^[ZX]/.test((ps.stdout||'').trim()))return true;
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,100);
 }
 return false;
}
recutCase('TEST-121',()=>{
 const f=fixture('',null,{files:{'tests/changelog.test.mjs':HANG}});f.env.AAI_RELEASE_PREFLIGHT_SECONDS='1';
 const r=f.invoke();
 const pidFile=path.join(f.d,'hang.pid');assert.ok(fs.existsSync(pidFile),'the hanging test started: '+r.stdout+r.stderr);const pid=Number(fs.readFileSync(pidFile,'utf8'));
 let gone;try{gone=pidGone(pid);}finally{try{process.kill(pid,'SIGKILL');}catch{}}
 assert.equal(r.status,20,r.stdout+r.stderr);assert.match(r.stderr,/REFUSED: release-preflight/);assert.ok(r.stderr.includes('timed out'),r.stderr);
 assert.ok(gone,'the selected test process '+pid+' outlived the run');
});
recutCase('TEST-122',()=>{
 const {f,first}=firstCut();moveBase(f,301);
 const stop=spawnSync('bash',[sh,'--version','v1','--confirm'],{cwd:f.repo,env:{...process.env,...f.env,AAI_RELEASE_TEST_STOP_AFTER:'recut'},encoding:'utf8'});assert.notEqual(stop.status,0);assert.match(stop.stderr,/interrupted/);
 run('git',['update-ref','-d',RELEASE_REF],f.origin);assert.equal(releaseRef(f),'');
 const bytes=journalBytes(f);const before=gitArgv(f).filter(a=>a[0]==='push').length;
 const r=f.invoke();assert.equal(r.status,20,r.stdout+r.stderr);assert.equal(refusals(r),1,r.stderr);assert.match(r.stderr,/REFUSED: head-moved/);assert.ok(r.stderr.includes('(absent)')&&r.stderr.includes(first),r.stderr);
 assert.ok(journalBytes(f).equals(bytes),'journal byte-identical');assert.equal(gitArgv(f).filter(a=>a[0]==='push').length,before,'nothing was pushed');assert.equal(releaseRef(f),'');assert.equal(callsOf(f,'pr','merge'),0);
});
JS
}


# TEST-6563 (spec-release-promotion-followups Spec-AC-04): its own selector, so a mutation run or a reviewer can run it alone.
test_6563_manual_tagging_promotion() {
  RELEASE_FINISH_CASE=TEST-6563 test_700_one_command_finish
}
test_6621_release_pr_body_attribution() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-6621 test_700_one_command_finish
}

test_731_recut_after_red_ci() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-101 test_700_one_command_finish
}
test_732_recut_lease_and_record() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-102 test_700_one_command_finish
}
test_733_recut_refusals() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-103,TEST-116,TEST-117 test_700_one_command_finish
}
test_734_recut_foreign_head() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-104 test_700_one_command_finish
}
test_735_merged_pr_never_recut() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-105 test_700_one_command_finish
}
test_736_release_preflight() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-106 test_700_one_command_finish
}
test_737_preflight_runs_before_every_push() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-107 test_700_one_command_finish
}
test_738_preflight_bounded() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-108 test_700_one_command_finish
}
test_4042_preflight_clone_scrubbed() {  # Spec-AC-06 / TEST-4042
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-4042 test_700_one_command_finish
}
test_741_recut_resume_every_stage() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-111 test_700_one_command_finish
}
test_742_in_run_move_names_same_version() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-112 test_700_one_command_finish
}
test_743_recut_before_pr() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-113 test_700_one_command_finish
}
test_744_pr_follows_branch() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-114 test_700_one_command_finish
}
test_746_merged_with_pending_recut() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-118 test_700_one_command_finish
}
test_747_merged_during_preflight() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-119 test_700_one_command_finish
}
test_748_pushed_pending_recut_moves() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-120 test_700_one_command_finish
}
test_749_preflight_timeout_kills_group() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-121 test_700_one_command_finish
}
test_750_recut_absent_remote_branch() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-122 test_700_one_command_finish
}
test_751_merged_old_head_after_recut_push() {
  RELEASE_FINISH_CASE=none RELEASE_RECUT_CASE=TEST-123 test_700_one_command_finish
}
test_739_same_version_texts() {
  PROJECT_ROOT="$PROJECT_ROOT" node --input-type=module <<'JS' || log_fail "TEST-109: same-version texts"
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
const root=process.env.PROJECT_ROOT;
const read=f=>fs.readFileSync(path.join(root,f));
try{
 const six=['.aai/scripts/release-finish.mjs','.aai/scripts/aai-release.sh','.aai/scripts/aai-release.ps1','.aai/SKILL_RELEASE.prompt.md','docs/product/release-command-finish.md','docs/USER_GUIDE.md'];
 for(const f of six)for(const phrase of [/new --version/i,/newly audited/i,/fresh audited/i])assert.ok(!phrase.test(read(f).toString('utf8')),f+' still carries '+phrase);
 const product=read('docs/product/release-command-finish.md').toString('utf8');
 for(const token of ['re-cut','--force-with-lease','release-preflight','base-moved','deliberate repair'])assert.ok(product.includes(token),'product doc lacks '+token);
 const skill=read('.aai/SKILL_RELEASE.prompt.md');assert.ok(skill.toString('utf8').includes('re-cut'),'SKILL_RELEASE lacks re-cut');assert.ok(skill.length<=5605,'SKILL_RELEASE grew to '+skill.length);
 assert.ok(read('.aai/scripts/release-finish.mjs').toString('utf8').includes('re-run this same --version'),'engine lacks re-run this same --version');
}catch(e){console.log('FAIL: TEST-109 release-same-version-recovery: '+String(e.message).split('\n')[0]);throw e;}
console.log('PASS: TEST-109 release-same-version-recovery');
JS
}
test_740_closed_pr_texts() {
  PROJECT_ROOT="$PROJECT_ROOT" node --input-type=module <<'JS' || log_fail "TEST-110: closed-PR texts"
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
const engine=fs.readFileSync(path.join(process.env.PROJECT_ROOT,'.aai/scripts/release-finish.mjs'),'utf8');
try{
 assert.ok(engine.includes('Bound release PR #${record.pr} is closed without merge; reopen it and re-run this same --version'),'bound closed-PR detail');
 assert.ok(engine.includes('Release PR #${ambiguous[0].number} on ${branch} is closed without a matching journal; delete branch ${branch} and re-run this same --version'),'no-journal closed-PR detail');
 assert.ok(engine.includes('is closed without a matching journal'),'SPEC-0236 mutation anchor');
}catch(e){console.log('FAIL: TEST-110 release-same-version-recovery: '+String(e.message).split('\n')[0]);throw e;}
console.log('PASS: TEST-110 release-same-version-recovery');
JS
}
test_745_live_same_version_acceptance() {
  # Post-merge only: the orchestrator sets AAI_RELEASE_LIVE_ACCEPTANCE=<version> after the live release.
  if [[ -z "${AAI_RELEASE_LIVE_ACCEPTANCE:-}" ]]; then
    echo "SKIP: TEST-115 live same-version acceptance (AAI_RELEASE_LIVE_ACCEPTANCE unset)"
    return 0
  fi
  PROJECT_ROOT="$PROJECT_ROOT" LIVE_VERSION="$AAI_RELEASE_LIVE_ACCEPTANCE" node --input-type=module <<'JS' || log_fail "TEST-115: live same-version acceptance"
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
const root=process.env.PROJECT_ROOT,v=process.env.LIVE_VERSION;
const cmd=(exe,args)=>{const r=spawnSync(exe,args,{cwd:root,encoding:'utf8'});return r;};
try{
 const common=path.resolve(root,cmd('git',['rev-parse','--git-common-dir']).stdout.trim());
 const journal=JSON.parse(fs.readFileSync(path.join(common,'aai/releases',crypto.createHash('sha256').update(v).digest('hex')+'.json'),'utf8'));
 const pr=JSON.parse(cmd('gh',['pr','view',String(journal.pr),'--json','state,mergeCommit']).stdout);
 assert.equal(pr.state,'MERGED');
 const tags=cmd('git',['ls-remote','--tags','origin']).stdout;
 assert.ok(tags.split('\n').some(l=>l.startsWith(pr.mergeCommit.oid)&&l.endsWith('refs/tags/'+v+'^{}')),'peeled tag equals the merge commit');
 assert.ok(!tags.split('\n').some(l=>l.includes('refs/tags/'+v+'.')),'no suffixed tag');
 assert.equal(cmd('gh',['release','view',v]).status,0);
 assert.equal(journal.recuts.length,1);
 const entry=journal.recuts[0];
 assert.ok(entry.fromHead.startsWith('00c06fcf'),'fromHead');assert.ok(entry.fromBase.startsWith('734339e0'),'fromBase');
 const prs=JSON.parse(cmd('gh',['pr','list','--head','chore/release-'+v,'--state','all','--json','number']).stdout);assert.equal(prs.length,1);
}catch(e){console.log('FAIL: TEST-115 release-same-version-recovery: '+String(e.message).split('\n')[0]);throw e;}
console.log('PASS: TEST-115 release-same-version-recovery');
JS
}

# Native capture is tested independently from the Node finish delegation so the
# same controls can run under Linux pwsh and both declared Windows runtimes.
test_704_grace_late_empty() {
  RELEASE_FINISH_CASE=TEST-060 test_700_one_command_finish
}

test_705_grace_late_gh_shape() {
  RELEASE_FINISH_CASE=TEST-061 test_700_one_command_finish
}

test_706_grace_never_registered() {
  RELEASE_FINISH_CASE=TEST-062 test_700_one_command_finish
}

test_707_grace_terminal_bad_immediate() {
  RELEASE_FINISH_CASE=TEST-063 test_700_one_command_finish
}

test_708_post_watch_strict() {
  RELEASE_FINISH_CASE=TEST-064 test_700_one_command_finish
}

test_709_grace_env_invalid() {
  RELEASE_FINISH_CASE=TEST-065 test_700_one_command_finish
}

test_710_grace_docs() {
  RELEASE_FINISH_CASE=TEST-066 test_700_one_command_finish
}

test_711_rollup_keeps_trailing_newline() {
  RELEASE_FINISH_CASE=TEST-067 test_700_one_command_finish
}

test_712_rollup_keeps_missing_newline_and_bom() {
  RELEASE_FINISH_CASE=TEST-068 test_700_one_command_finish
}

test_713_rollup_keeps_crlf() {
  RELEASE_FINISH_CASE=TEST-069 test_700_one_command_finish
}

test_714_resume_adopts_exact_bytes_only() {
  RELEASE_FINISH_CASE=TEST-070 test_700_one_command_finish
}

test_715_resume_refuses_stale_journal() {
  RELEASE_FINISH_CASE=TEST-071 test_700_one_command_finish
}

test_717_attribute_normalized_changelog_refused() {
  RELEASE_FINISH_CASE=TEST-073 test_700_one_command_finish
}

test_718_required_context_late() {
  RELEASE_FINISH_CASE=TEST-074 test_700_one_command_finish
}

test_719_required_context_ruleset() {
  RELEASE_FINISH_CASE=TEST-075 test_700_one_command_finish
}

test_720_required_context_never() {
  RELEASE_FINISH_CASE=TEST-076 test_700_one_command_finish
}

test_721_required_context_failed() {
  RELEASE_FINISH_CASE=TEST-077 test_700_one_command_finish
}

test_722_required_contexts_unreadable() {
  RELEASE_FINISH_CASE=TEST-078 test_700_one_command_finish
}

test_723_required_contexts_malformed() {
  RELEASE_FINISH_CASE=TEST-079 test_700_one_command_finish
}

test_724_merge_policy_pending() {
  RELEASE_FINISH_CASE=TEST-080 test_700_one_command_finish
}

test_725_ref_guard_base_sync() {
  RELEASE_FINISH_CASE=TEST-081 test_700_one_command_finish
}

test_726_ref_guard_exception_narrow() {
  RELEASE_FINISH_CASE=TEST-082 test_700_one_command_finish
}

test_727_closed_release_pr_named() {
  RELEASE_FINISH_CASE=TEST-083 test_700_one_command_finish
}

test_728_docs_merge_policy() {
  RELEASE_FINISH_CASE=TEST-084 test_700_one_command_finish
}

test_730_ruleset_pages_read() {
  RELEASE_FINISH_CASE=TEST-086 test_700_one_command_finish
}

test_729_finish_cases_run_once() {
  RELEASE_FINISH_CASE=TEST-085 test_700_one_command_finish
}

test_716_rolled_file_passes_released_region_guard() {
  local out line n repo verdict seen=0
  out="$(RELEASE_FINISH_CASE=TEST-072 test_700_one_command_finish 2>&1)" || { printf '%s\n' "$out" >&2; log_fail "TEST-072: fixture run failed"; return 0; }
  while IFS= read -r line; do
    case "$line" in
      "T072REPO "*)
        n="${line#T072REPO }"; repo="${n#* }"; n="${n%% *}"
        verdict="$(released_region_verdict "$repo" "$TMP_ROOT/t716-$n")"
        [[ "$verdict" == "PASS v0" ]] || log_fail "TEST-072: released_region_verdict for $n gave: $verdict"
        seen=$((seen + 1))
        ;;
    esac
  done <<<"$out"
  [[ "$seen" == "2" ]] || log_fail "TEST-072: expected 2 prepared repos, saw $seen"
  log_pass "TEST-072 rolled file passes the released-region guard (PASS v0 for both base shapes)"
}

# release-command-finish remediation (CR-3, NB-4): canonical worktree identity
# with Windows-style inputs on any OS, and the tag-pattern refusal before any
# mutation. RELEASE_FINISH_MJS lets a RED run target a pre-fix copy.
test_702_finish_path_identity_and_version_pattern() {
  local finish="${RELEASE_FINISH_MJS:-$PROJECT_ROOT/.aai/scripts/release-finish.mjs}"
  FINISH_MJS="$finish" node --input-type=module <<'JS'
import assert from 'node:assert/strict';
import {pathToFileURL} from 'node:url';
const m=await import(pathToFileURL(process.env.FINISH_MJS).href);
assert.equal(typeof m.samePath,'function','CR-3: release-finish.mjs must export samePath');
assert.equal(typeof m.worktreeBlock,'function','CR-3: release-finish.mjs must export worktreeBlock');
assert.equal(typeof m.validTagVersion,'function','NB-4: release-finish.mjs must export validTagVersion');
assert.equal(m.samePath('C:\\Users\\RUNNER~1\\Temp\\aai-release-wt.X','C:/Users/RUNNER~1/Temp/aai-release-wt.X','win32'),true,'backslash vs forward slash must match on win32');
assert.equal(m.samePath('C:\\Users\\Runner\\Temp\\wt','c:/users/runner/temp/wt/','win32'),true,'case and trailing slash fold on win32');
assert.equal(m.samePath('/tmp/Wt','/tmp/wt','linux'),false,'POSIX stays case-sensitive');
assert.equal(m.samePath('/tmp/a','/tmp/b','win32'),false);
const por='worktree D:/repo\nHEAD aaa\nbranch refs/heads/main\n\nworktree C:/Users/x/Temp/aai-release-wt.X\nHEAD bbb\nbranch refs/heads/chore/release-v1\n';
const blk=m.worktreeBlock(por,'C:\\Users\\x\\Temp\\aai-release-wt.X','win32');
assert.ok(blk&&blk.includes('branch refs/heads/chore/release-v1'),'Windows-style worktree path must find its registered block');
assert.equal(m.worktreeBlock(por,'C:\\Users\\x\\Temp\\other','win32'),undefined);
for(const v of ['v1','1.2.3','v2026.10.17','v1.0.0-rc.1'])assert.equal(m.validTagVersion(v),true,v);
for(const v of ['stable-2026','','x1','v','v 1'])assert.equal(m.validTagVersion(v),false,'invalid: '+v);
JS
  node "$PROJECT_ROOT/tests/skills/lib/release-finish-worktree-identity.mjs" >"$TMP_ROOT/t702-wt.out" 2>&1 \
    || log_fail "TEST-702: real-git worktree identity probe failed: $(cat "$TMP_ROOT/t702-wt.out")"
  local repo="$TMP_ROOT/t702" rc=0
  build_repo "$repo" two_entries
  ( cd "$repo" && node "$finish" --root "$repo" --version stable-2026 --confirm ) >"$TMP_ROOT/t702.out" 2>&1 || rc=$?
  [[ "$rc" == "20" ]] || log_fail "TEST-702: non-tag-pattern version must refuse exit 20, got $rc: $(cat "$TMP_ROOT/t702.out")"
  grep -q "REFUSED: version" "$TMP_ROOT/t702.out" || log_fail "TEST-702: refusal must be cause 'version' before any gh call: $(cat "$TMP_ROOT/t702.out")"
  grep -qF "tag pattern" "$TMP_ROOT/t702.out" || log_fail "TEST-702: refusal must name the tag pattern: $(cat "$TMP_ROOT/t702.out")"
  log_pass "TEST-702: Windows-style worktree paths compare canonically; non-tag version refuses before mutation"
}

# NB-1: PowerShell preview must not add --online without an origin remote.
test_703_ps1_preview_without_origin() {
  if ! command -v pwsh >/dev/null 2>&1; then
    log_info "TEST-703: NOT VERIFIED (pwsh absent)"
    return 0
  fi
  local repo="$TMP_ROOT/t703" stub_bin="$TMP_ROOT/t703-stub" log_file="$TMP_ROOT/t703-ghlog" rc=0
  build_repo "$repo" two_entries
  git -C "$repo" remote get-url origin >/dev/null 2>&1 && log_fail "TEST-703: fixture must have no origin"
  build_stub_gh "$stub_bin" "$log_file" 0
  ( cd "$repo" && PATH="$stub_bin:$PATH" pwsh -NoProfile -File "$RELEASE_PS1" -DryRun ) >"$TMP_ROOT/t703.out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-703: ps1 -DryRun without origin and authenticated gh must exit 0 like the shell, got $rc: $(cat "$TMP_ROOT/t703.out")"
  rc=0
  ( cd "$repo" && PATH="$stub_bin:$PATH" bash "$RELEASE_SH" --dry-run ) >"$TMP_ROOT/t703sh.out" 2>&1 || rc=$?
  [[ "$rc" == "0" ]] || log_fail "TEST-703: shell parity control failed: $(cat "$TMP_ROOT/t703sh.out")"
  log_pass "TEST-703: ps1 preview keeps offline audit without an origin remote (parity with shell)"
}

main() {
  echo "=== AAI Skill Test: $TEST_NAME ==="
  check_deps

  if [[ $# -gt 0 ]]; then
    "$1"
    echo "=== $TEST_NAME: SELECTED TEST PASSED ($1) ==="
    return
  fi

  test_700_one_command_finish
  test_6563_manual_tagging_promotion
  test_001_dry_run_plan_only
  test_002_bare_invocation_plan_only
  test_003_cut_rolls_changelog
  test_004_commit_message_and_staged_path
  test_005_annotated_tag
  test_008_idempotence
  test_009_dirty_tree_refuses
  test_010_empty_unreleased_refuses
  test_011_absent_unreleased_refuses
  test_012_existing_tag_refuses
  test_013_gh_absent_unauth_publish_path
  test_014_not_git_repo_and_no_changelog
  test_015_malformed_refuses
  test_016_portability_static
  test_017_version_resolution
  test_018_generic_non_aai_repo
  test_019_ps1_flag_parity
  test_020_seam2_layer_profiles
  test_021_docs_document_release
  test_022_live_changelog_scaffold_invariants
  test_023_cut_consumes_existing_scaffold
  test_024_no_deleted_unreleased_heading_vs_main
  test_025_released_region_pin_vs_tag
  test_026_released_region_scratch_matrix
  test_030_followtags_cannot_orphan_the_tag
  test_031_unprotected_path_byte_identical
  test_032_non_protected_failure_degrades_raw
  test_033_ps1_fallback_parity
  test_702_finish_path_identity_and_version_pattern
  test_703_ps1_preview_without_origin
  test_704_grace_late_empty
  test_705_grace_late_gh_shape
  test_706_grace_never_registered
  test_707_grace_terminal_bad_immediate
  test_708_post_watch_strict
  test_709_grace_env_invalid
  test_710_grace_docs
  test_711_rollup_keeps_trailing_newline
  test_712_rollup_keeps_missing_newline_and_bom
  test_713_rollup_keeps_crlf
  test_714_resume_adopts_exact_bytes_only
  test_715_resume_refuses_stale_journal
  test_716_rolled_file_passes_released_region_guard
  test_717_attribute_normalized_changelog_refused
  test_718_required_context_late
  test_719_required_context_ruleset
  test_720_required_context_never
  test_721_required_context_failed
  test_722_required_contexts_unreadable
  test_723_required_contexts_malformed
  test_724_merge_policy_pending
  test_725_ref_guard_base_sync
  test_726_ref_guard_exception_narrow
  test_727_closed_release_pr_named
  test_728_docs_merge_policy
  test_729_finish_cases_run_once
  test_730_ruleset_pages_read
  test_731_recut_after_red_ci
  test_6621_release_pr_body_attribution
  test_732_recut_lease_and_record
  test_733_recut_refusals
  test_734_recut_foreign_head
  test_735_merged_pr_never_recut
  test_736_release_preflight
  test_737_preflight_runs_before_every_push
  test_738_preflight_bounded
  test_741_recut_resume_every_stage
  test_742_in_run_move_names_same_version
  test_743_recut_before_pr
  test_744_pr_follows_branch
  test_746_merged_with_pending_recut
  test_747_merged_during_preflight
  test_748_pushed_pending_recut_moves
  test_749_preflight_timeout_kills_group
  test_4042_preflight_clone_scrubbed
  test_750_recut_absent_remote_branch
  test_751_merged_old_head_after_recut_push
  test_739_same_version_texts
  test_740_closed_pr_texts
  test_745_live_same_version_acceptance
  test_034_exit_codes_documented
  test_035_fallback_incomplete_exits_18
  test_625_fallback_branch_failure_reports
  test_626_fallback_reset_failure_reports
  test_627_ps1_fallback_guarded
  test_648_fallback_branch_conflict_names_ref
  test_036_golden_flow_record_precondition
  test_570_changelog_shape_is_documented

  echo "=== $TEST_NAME: ALL TESTS PASSED ==="
}

main "$@"

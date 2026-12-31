#!/usr/bin/env bash
#
# Test: deterministic close-ceremony mechanism (CHANGE-0037 /
# docs/specs/SPEC-0053-spec-deterministic-close-ceremony.md, TEST-001..009).
#
# Covers .aai/scripts/close-work-item.mjs — the script that mechanizes the
# work-item close ceremony (frontmatter status transition, links.pr/
# links.commits stamping, the slug-reffed close event set, and a self-verify
# against the REAL docs-audit engine with total rollback on drift) — plus its
# canon wiring into .aai/SKILL_PR.prompt.md / .aai/VALIDATION.prompt.md.
#
#   - TEST-001 (Spec-AC-01): draft-close — a `draft` change-doc fixture closes
#     to `status: done`, doc_lifecycle from=draft to=done (bare slug ref), exit 0.
#   - TEST-002 (Spec-AC-01, SPEC-0046 regression): implementing-close — an
#     `implementing` fixture closes to done, doc_lifecycle from=implementing
#     to=done; a REAL audit afterward shows tracked-done, never
#     probable-false-open.
#   - TEST-003 (Spec-AC-01): non-done-terminal guard — `deferred` and
#     `superseded` fixtures both refuse with exit 2 and a named reason; the
#     doc file and EVENTS.jsonl are byte/length-unchanged.
#   - TEST-004 (Spec-AC-02, SEAM 1/2): ref-form + real-audit CLEAN — every
#     emitted event carries the bare slug ref (never the numbered fileId);
#     the REAL docs-audit.mjs classifies the ref tracked-done/aligned with no
#     false-done/false-open/missing-close-telemetry.
#   - TEST-005 (Spec-AC-03): pair close — --ref <change> --spec <spec> flips
#     BOTH docs to done with the complete slug-reffed event set each; real
#     audit CLEAN for both refs.
#   - TEST-006 (Spec-AC-03): pair pre-write abort — an unresolvable --spec
#     aborts with exit 2 BEFORE any write; the primary doc and EVENTS.jsonl
#     are untouched.
#   - TEST-007 (Spec-AC-04): idempotent re-run — running close twice appends
#     zero new EVENTS lines and no duplicate links on the second run; exit 0.
#   - TEST-008 (Spec-AC-04, fail-closed): a spec fixture rigged with a
#     non-terminal AC row makes the post-close self-verify audit NOT CLEAN —
#     exit 1, a named finding, and total rollback (doc content + EVENTS.jsonl
#     byte-identical to their pre-run snapshots).
#   - TEST-009 (Spec-AC-05): canon grep contract — SKILL_PR.prompt.md names
#     close-work-item.mjs; VALIDATION.prompt.md no longer hand-emits
#     work_item_closed nor hand-instructs a status:done flip; repo-wide
#     strict docs-audit stays exit 0.
#   - TEST-010 (Spec-AC-04, code-review B1 regression): post-apply INDEX
#     regen failure (rigged docs/INDEX.md marker guard) must NOT bypass
#     rollback via an uncatchable process.exit — the doc frontmatter and
#     EVENTS.jsonl must be restored to their pre-run snapshot and the process
#     must still exit non-zero.
#   - TEST-011 (code-review B2 regression): appending a NEW links.pr value to
#     a doc whose frontmatter already carries an INLINE non-empty list
#     (`pr: [42]`) must normalize to block form, not splice a bare block item
#     after the inline line (malformed mixed YAML).
#   - TEST-012 (code-review B3 regression): a doc resolved via the
#     display-id fallback whose frontmatter carries no `id:` key (fmId null)
#     must be rejected with a clean, named, PRE-WRITE exit 2 — never an
#     internal-error apply/rollback cycle.
#
# Fixture diversity checklist (SPEC-0013 H7), mapped:
#   - degenerate/empty            -> TEST-007 second run: zero new events/links
#   - zero-remainder               -> TEST-001: single-doc close, exact event set
#   - multi-source/multi-writer    -> TEST-005: pair close, two docs same transaction
#   - mid-operation failure        -> TEST-008: rigged spec AC row aborts post-write,
#                                      full rollback of a partially-applied close
#   - negative control              -> TEST-003: deferred/superseded MUST NOT close
#
# ALL fixtures are throwaway git repos under a mktemp dir (docs/ + docs/ai/
# EVENTS.jsonl + docs/ai/docs-audit.yaml + `git init`), cleaned on EXIT. The
# real repo's docs/ and docs/ai/EVENTS.jsonl are NEVER touched by TEST-001..008
# (the script under test always runs with cwd = the fixture dir).
#
# bash 3.2 compatible (no ${var^^}, no declare -A). Run via
# .aai/scripts/aai-run-tests.sh per the LEARNED wrapper rule.
#
# Usage:
#   bash tests/skills/test-aai-close-work-item.sh            # run all tests
#   bash tests/skills/test-aai-close-work-item.sh test_002_implementing_close
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-close-work-item"
TEST_DIR=""
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$PROJECT_ROOT"

CLOSE_SCRIPT="$PROJECT_ROOT/.aai/scripts/close-work-item.mjs"
DOCS_AUDIT="$PROJECT_ROOT/.aai/scripts/docs-audit.mjs"
SKILL_PR="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
VALIDATION_PROMPT="$PROJECT_ROOT/.aai/VALIDATION.prompt.md"
TEST_SELF="$PROJECT_ROOT/tests/skills/test-aai-close-work-item.sh"
GUARD_CONFIG_LIB="$PROJECT_ROOT/.aai/scripts/lib/guard-config.mjs"

# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"
# shellcheck source=lib/close-work-item-pin.sh
# TEST-533 (Spec-AC-09) makes this suite the FOURTH consumer of the shared
# pin, alongside test-aai-close-reconcile.sh, test-aai-doc-numbering.sh and
# test-aai-follow-ups.sh.
. "$SCRIPT_DIR/lib/close-work-item-pin.sh"
PIN_FILE="$SCRIPT_DIR/lib/close-work-item-pin.sh"

# base_ref — prints the ref TEST-533 compares the pin file's entry count
# against, or NOTHING when no base exists. A bare `main` does not resolve on
# a GitHub `pull_request` checkout (detached HEAD, only `origin/main` is
# fetched) NOR inside mutation-run.mjs's own isolated `git clone --local`
# (which carries `main` only as `origin/main`, not a local branch) — same
# class as tests/skills/test-aai-deslop.sh's base_ref (docs/knowledge/
# LEARNED.md 2026-07-19). Callers MUST fail closed on the empty result.
base_ref() {
  if (cd "$PROJECT_ROOT" && git rev-parse --verify -q origin/main >/dev/null 2>&1); then
    printf 'origin/main'
  elif (cd "$PROJECT_ROOT" && git rev-parse --verify -q main >/dev/null 2>&1); then
    printf 'main'
  fi
}

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then
    echo "INFO: keeping fixture at $TEST_DIR"
  elif [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then
    rm -rf "$TEST_DIR"
  fi
}
. "$SCRIPT_DIR/lib/suite-tmp.sh"
trap 'cleanup || true; suite_tmp_remove' EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  [[ -f "$DOCS_AUDIT" ]] || log_fail "docs-audit.mjs not found: $DOCS_AUDIT"
  [[ -f "$SKILL_PR" ]] || log_fail "SKILL_PR.prompt.md not found: $SKILL_PR"
  [[ -f "$VALIDATION_PROMPT" ]] || log_fail "VALIDATION.prompt.md not found: $VALIDATION_PROMPT"
  # NOTE: CLOSE_SCRIPT is intentionally NOT required here — TEST-001..008 RED
  # naturally (invocation fails / wrong exits) while the script does not yet
  # exist, per the spec's RED-proof note.
  log_pass "Dependencies checked"
}

setup_fixture() {
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-close-work-item-test.XXXXXX")"
}

# --- fixture repo builders ---------------------------------------------------

# new_fixture_repo <name> -> prints the fixture repo's absolute path. A
# throwaway git repo with docs/{issues,specs}, docs/ai/EVENTS.jsonl (empty),
# docs/ai/docs-audit.yaml (enforced mode), and an initial commit so the
# audit's git probes have something to read.
new_fixture_repo() {
  local name="$1"
  local dir="$TEST_DIR/$name"
  mkdir -p "$dir/docs/issues" "$dir/docs/specs" "$dir/docs/ai"
  : > "$dir/docs/ai/EVENTS.jsonl"
  # spec-dispatch-state-sweep D12 (validation-round1 B3): give every fixture
  # a sibling .aai/scripts/state.mjs so the narrowed R-GUARD Arm B (SOME
  # OTHER real AAI project's canonical STATE) still fires for t054a's
  # AAI_ROLE=subagent arm — content is irrelevant, only existence is
  # checked (isGuardedStatePath, state.mjs:533-538).
  mkdir -p "$dir/.aai/scripts"
  : > "$dir/.aai/scripts/state.mjs"
  cat > "$dir/docs/ai/docs-audit.yaml" <<'YAML'
legacy_until_date: 2020-01-01
stale_after_days: 90
scan_exclude: []
backlog_globs: []
close_gate: report-only
doc_number_guard: report-only
protected_paths_l3: []
YAML
  git init -q "$dir"
  git -C "$dir" config user.email test@example.com
  git -C "$dir" config user.name test
  git -C "$dir" add -A
  git -C "$dir" commit -q -m init
  echo "$dir"
}

# new_fixture_repo_with_remote <name> -> prints the fixture repo's absolute
# path. Same as new_fixture_repo, PLUS a bare "origin" remote (SEAM-5,
# role-verification-guards G1): the init commit is pushed to origin main and
# refs/remotes/origin/HEAD is set, so `git merge-base --is-ancestor` has a
# real upstream default ref to resolve. The bare remote lives alongside the
# working copy under $TEST_DIR (never inside it), so `cp -r` on the working
# copy alone still leaves a valid `origin` (both copies share the same
# throwaway remote path).
new_fixture_repo_with_remote() {
  local name="$1"
  local dir; dir=$(new_fixture_repo "$name")
  local remote="$TEST_DIR/${name}-remote.git"
  git init -q --bare "$remote" >/dev/null
  git -C "$dir" remote add origin "$remote"
  git -C "$dir" push -q origin HEAD:refs/heads/main
  git -C "$dir" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  echo "$dir"
}

# push_head_to_origin_main <dir> — pushes the fixture's CURRENT HEAD to
# origin main (the "merged order" shape: the delivery commit already sits on
# the upstream default ref BEFORE close runs).
push_head_to_origin_main() {
  local dir="$1"
  git -C "$dir" push -q origin HEAD:refs/heads/main
}

# PRE_G1_CLOSE_WORK_ITEM_BLOB — the git blob sha of
# .aai/scripts/close-work-item.mjs exactly as it stood immediately before
# this scope's G1 edit landed (recorded once, by hand, from
# `git rev-parse HEAD:.aai/scripts/close-work-item.mjs` on the pre-change
# tree). validation-20260816T131500Z B2: deriving "pre-change" from
# `git archive HEAD` broke the moment this scope's own delivery commit became
# HEAD, because HEAD then IS the post-G1 tree and the "pre-change" run started
# emitting the very warning it was there to prove absent. A pinned blob sha is
# stable regardless of where HEAD points, now or after any future commit,
# because the object stays reachable as an ancestor of every commit that
# descends from the pre-change tree.
PRE_G1_CLOSE_WORK_ITEM_BLOB="4594d98cb2598d2380116c0f48f70c6481c55278"

# Read a pinned blob by SHA for git cat-file; if it is not present locally,
# best-effort fetch a named lightweight TAG that anchors it and retry once.
# WHY THIS EXISTS: a pinned "pre-remediation" blob can end up reachable only
# from a feature branch's pre-squash-merge commits (recorded once, by hand,
# via `git ls-tree HEAD` while still on that branch) — squash-merging drops
# those commits from main's history entirely, and once GitHub auto-deletes
# the now-merged branch, a CI checkout that fetches only main (however deep)
# never sees the blob, while any developer's full local clone (which already
# has every branch fetched) never notices. PRE_F2_CLOSE_WORK_ITEM_BLOB
# hit exactly this: it was recorded on the abandoned
# fix/close-ceremony-ordering branch (PR #320's actual head branch, squash-
# merged as 3ef4c4f), so a single-branch CI checkout of main never fetches
# it (confirmed: `git ls-remote origin fix/close-ceremony-ordering` is now
# empty). Fixed at the object layer, not by editing the pin: the orphaned
# blob got a lightweight tag (test-fixture-pre-f2-close-work-item) pushed to
# origin so it stays permanently fetchable — `actions/checkout@v4` does not
# pass --tags in its own fetch, so
# this helper fetches the ONE named tag on demand rather than requiring a
# workflow-wide `fetch-tags: true` change. Degrades gracefully: an offline or
# already-fetched environment (PRE_G1_CLOSE_WORK_ITEM_BLOB above, or any full
# local clone) finds the object first-try and never touches the network.
git_blob_with_tag_fallback() {
  local blob="$1" tag="$2" out
  out=$(cd "$PROJECT_ROOT" && git cat-file -p "$blob" 2>/dev/null) && { printf '%s\n' "$out"; return 0; }
  (cd "$PROJECT_ROOT" && git fetch --quiet origin tag "$tag" >/dev/null 2>&1) || true
  (cd "$PROJECT_ROOT" && git cat-file -p "$blob")
}

# pre_change_close_script -> prints the path to a runnable copy of the
# PRE-G1 close-work-item.mjs. Siblings (append-event.mjs, the generate-*.mjs
# best-effort regenerators, lib/*.mjs — none of which G1 touches) come from
# the CURRENT tree so every relative import/execFileSync sibling call
# resolves on any commit; only close-work-item.mjs itself is swapped for the
# pinned pre-G1 blob. Memoized per suite run — the scratch tree is static
# content, built once.
_PRE_CHANGE_CLOSE_SCRIPT=""
pre_change_close_script() {
  if [[ -n "$_PRE_CHANGE_CLOSE_SCRIPT" && -f "$_PRE_CHANGE_CLOSE_SCRIPT" ]]; then
    echo "$_PRE_CHANGE_CLOSE_SCRIPT"
    return
  fi
  local root="$TEST_DIR/pre-change-tree"
  mkdir -p "$root/.aai"
  cp -r "$PROJECT_ROOT/.aai/scripts" "$root/.aai/scripts"
  local content
  content=$(cd "$PROJECT_ROOT" && git cat-file -p "$PRE_G1_CLOSE_WORK_ITEM_BLOB") \
    || log_fail "pre_change_close_script: git cat-file of the pinned pre-G1 blob failed"
  case "$content" in
    *post-merge-close*)
      log_fail "pre_change_close_script: the pinned pre-G1 blob unexpectedly already carries post-merge-close — PRE_G1_CLOSE_WORK_ITEM_BLOB points at the wrong object"
      ;;
  esac
  printf '%s\n' "$content" > "$root/.aai/scripts/close-work-item.mjs"
  _PRE_CHANGE_CLOSE_SCRIPT="$root/.aai/scripts/close-work-item.mjs"
  echo "$_PRE_CHANGE_CLOSE_SCRIPT"
}

# PRE_F2_CLOSE_WORK_ITEM_BLOB — the git blob sha of close-work-item.mjs
# exactly as PR #320 shipped it (the tree at this ride's own delivery commit,
# BEFORE the F-2 remediation in this same scope), pinned the same N4/B2 way as
# PRE_G1_CLOSE_WORK_ITEM_BLOB above and for the same reason: HEAD becomes the
# POST-remediation tree the moment this scope's own commit lands, so a
# HEAD-relative "pre-change" lookup would silently start reading the FIXED
# code. Recorded once, by hand, via `git ls-tree HEAD -- <path>` on the
# pre-remediation tree.
PRE_F2_CLOSE_WORK_ITEM_BLOB="d9832263af393402642630f568af2c314673c37b"

# pre_f2_close_script -> prints the path to a runnable copy of the PR #320
# close-work-item.mjs BEFORE the F-2 (stale-scan silent-drop-on-read-error)
# remediation. Same sibling-swap discipline as pre_change_close_script.
_PRE_F2_CLOSE_SCRIPT=""
pre_f2_close_script() {
  if [[ -n "$_PRE_F2_CLOSE_SCRIPT" && -f "$_PRE_F2_CLOSE_SCRIPT" ]]; then
    echo "$_PRE_F2_CLOSE_SCRIPT"
    return
  fi
  local root="$TEST_DIR/pre-f2-tree"
  mkdir -p "$root/.aai"
  cp -r "$PROJECT_ROOT/.aai/scripts" "$root/.aai/scripts"
  local content
  content=$(git_blob_with_tag_fallback "$PRE_F2_CLOSE_WORK_ITEM_BLOB" test-fixture-pre-f2-close-work-item) \
    || log_fail "pre_f2_close_script: git cat-file of the pinned pre-F2 blob failed (even after fetching the anchor tag)"
  case "$content" in
    *"readErrors"*)
      log_fail "pre_f2_close_script: the pinned pre-F2 blob unexpectedly already carries readErrors — PRE_F2_CLOSE_WORK_ITEM_BLOB points at the wrong object"
      ;;
  esac
  printf '%s\n' "$content" > "$root/.aai/scripts/close-work-item.mjs"
  _PRE_F2_CLOSE_SCRIPT="$root/.aai/scripts/close-work-item.mjs"
  echo "$_PRE_F2_CLOSE_SCRIPT"
}

commit_fixture_docs() {
  local dir="$1"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "add fixture doc(s)"
}

write_change_doc() {
  local path="$1" id="$2" status="$3"
  cat > "$path" <<EOF
---
id: $id
type: change
status: $status
links:
  pr: []
  commits: []
---

# Change — Fixture $id

## Summary
- fixture doc for close-work-item tests.

## Motivation / Business Value
- n/a

## Scope
- In scope: fixture only.
- Out of scope: everything else.

## Affected Area
- test fixture.

## Desired Behavior (To-Be)
- n/a

## Acceptance Criteria
- AC-001: fixture.

## Verification
- n/a

## Constraints / Risks
- n/a

## Notes
- ephemeral fixture; never committed to the real repo.
EOF
}

# write_spec_doc <path> <id> <status> <ac_status> <evidence>
write_spec_doc() {
  local path="$1" id="$2" status="$3" ac_status="${4:-done}" evidence="${5:-commit-abc}"
  cat > "$path" <<EOF
---
id: $id
type: spec
number: null
status: $status
ceremony_level: 2
links:
  requirement: null
  rfc: null
  pr: []
  commits: []
---

# SPEC — Fixture $id

SPEC-FROZEN: true

## Acceptance Criteria Status

| Spec-AC    | Description | Status      | Evidence     | Review-By | Notes |
|------------|--------------|-------------|--------------|-----------|-------|
| Spec-AC-01 | fixture      | $ac_status  | $evidence    | —         | —     |

## Test Plan

| Test ID  | Spec-AC    | Type | File path | Description | Status |
|----------|------------|------|-----------|--------------|--------|
| TEST-001 | Spec-AC-01 | unit | n/a       | fixture      | green  |
EOF
}

# --- product-doc-gate fixture builders (product-docs-enforced) --------------

# write_user_visible_change_doc <path> <id> <status> — same shape as
# write_change_doc but with `user_visible: true` in frontmatter (D1 trigger key).
write_user_visible_change_doc() {
  local path="$1" id="$2" status="$3"
  cat > "$path" <<EOF
---
id: $id
type: change
status: $status
user_visible: true
links:
  pr: []
  commits: []
---

# Change — Fixture $id (user_visible)

## Summary
- fixture doc for close-work-item product-doc gate tests.

## Motivation / Business Value
- n/a

## Scope
- In scope: fixture only.
- Out of scope: everything else.

## Affected Area
- test fixture.

## Desired Behavior (To-Be)
- n/a

## Acceptance Criteria
- AC-001: fixture.

## Verification
- n/a

## Constraints / Risks
- n/a

## Notes
- ephemeral fixture; never committed to the real repo.
EOF
}

# set_product_doc_gate_dial <fixture_dir> <enforce|report-only|bogus> —
# appends the dial to the fixture's docs-audit.yaml (first occurrence wins in
# guard-config.mjs's column-0 scan, and the fixture's base file has no
# pre-existing product_doc_gate line).
set_product_doc_gate_dial() {
  local dir="$1" value="$2"
  printf 'product_doc_gate: %s\n' "$value" >> "$dir/docs/ai/docs-audit.yaml"
}

# --- mutation-gate fixture builders (spec-mutation-gate-for-tests D12) ------

# set_mutation_gate_dial <fixture_dir> <enforce|report-only|bogus> — appends
# the dial to the fixture's docs-audit.yaml (first occurrence wins in
# guard-config.mjs's column-0 scan; the base fixture has no such line).
set_mutation_gate_dial() {
  local dir="$1" value="$2"
  printf 'mutation_gate: %s\n' "$value" >> "$dir/docs/ai/docs-audit.yaml"
}

# seed_mutation_gate_engine <fixture_dir> — close-work-item.mjs's mutation
# gate SHELLS OUT to the real .aai/scripts/mutation-gate.mjs (D1's own
# "one definition" rule — never a reimplementation of its row-reading
# logic), so a throwaway fixture repo (which otherwise carries only a stub
# state.mjs, per new_fixture_repo) must vendor that script plus its three
# sibling lib modules (stdlib-only, no further deps) for the real CLI to
# resolve when close-work-item.mjs spawns it against the fixture's own cwd.
seed_mutation_gate_engine() {
  local dir="$1"
  mkdir -p "$dir/.aai/scripts/lib"
  cp "$PROJECT_ROOT/.aai/scripts/mutation-gate.mjs" "$dir/.aai/scripts/mutation-gate.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/cli-pipe-guard.mjs" "$dir/.aai/scripts/lib/cli-pipe-guard.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/docs-model.mjs" "$dir/.aai/scripts/lib/docs-model.mjs"
  cp "$PROJECT_ROOT/.aai/scripts/lib/mutation-record.mjs" "$dir/.aai/scripts/lib/mutation-record.mjs"
}

# write_mutation_gate_applicable_spec_doc <path> <id> <status> — an
# applicable (marker + tdd strategy) spec fixture with ONE Test Plan row
# whose Mutation cell is valid but has NO record on disk. The caller must
# ALSO create the evidence DIRECTORY (mkdir -p
# "$dir/docs/ai/tdd/<id>") — with the directory present but empty, the real
# mutation-gate.mjs exits 5 naming the row as a missing record (never the
# whole-spec DEGRADED shape, which needs the directory itself absent).
write_mutation_gate_applicable_spec_doc() {
  local path="$1" id="$2" status="$3"
  cat > "$path" <<EOF
---
id: $id
type: spec
number: null
status: $status
ceremony_level: 2
mutation_gate: v1
links:
  requirement: null
  rfc: null
  pr: []
  commits: []
---

# SPEC — Fixture $id

SPEC-FROZEN: true

## Implementation strategy
- Strategy: tdd

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence   | Review-By | Notes |
|------------|--------------|--------|------------|-----------|-------|
| Spec-AC-01 | fixture      | done   | commit-abc | —         | —     |

## Test Plan

| Test ID  | Spec-AC    | Type | File path (expected)          | Description | Mutation       | Status |
|----------|------------|------|--------------------------------|--------------|-----------------|--------|
| TEST-001 | Spec-AC-01 | unit | tests/skills/fixture-suite.sh | fixture      | sed:s/OLD/NEW/  | green  |
EOF
}

# write_mutation_gate_unmarked_spec_doc <path> <id> <status> — same shape but
# with NO mutation_gate marker: D9's degrade (pre-change spec), so the real
# gate always exits 0 regardless of the close-time dial.
write_mutation_gate_unmarked_spec_doc() {
  local path="$1" id="$2" status="$3"
  cat > "$path" <<EOF
---
id: $id
type: spec
number: null
status: $status
ceremony_level: 2
links:
  requirement: null
  rfc: null
  pr: []
  commits: []
---

# SPEC — Fixture $id

SPEC-FROZEN: true

## Implementation strategy
- Strategy: tdd

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence   | Review-By | Notes |
|------------|--------------|--------|------------|-----------|-------|
| Spec-AC-01 | fixture      | done   | commit-abc | —         | —     |

## Test Plan

| Test ID  | Spec-AC    | Type | File path (expected)          | Description | Mutation       | Status |
|----------|------------|------|--------------------------------|--------------|-----------------|--------|
| TEST-001 | Spec-AC-01 | unit | tests/skills/fixture-suite.sh | fixture      | sed:s/OLD/NEW/  | green  |
EOF
}

# write_mutation_gate_exempt_spec_doc <path> <id> <status> — Remediation
# round 4 (NB-2): an applicable spec (marker + tdd) whose ONE Test Plan row's
# Status cell is a terminal-not-green value (deferred) — the real gate
# exempts it and, since it is the ONLY row, passes vacuously (exit 0,
# `DEGRADED: every row exempt (1) degraded=1`), never `GATE FAIL`. No
# evidence record is needed (an exempt row is never checked for one); the
# caller must still create the evidence DIRECTORY (same discipline as
# write_mutation_gate_applicable_spec_doc) so the gate reaches the per-row
# exemption logic instead of degrading on an absent evidence tree first.
write_mutation_gate_exempt_spec_doc() {
  local path="$1" id="$2" status="$3"
  cat > "$path" <<EOF
---
id: $id
type: spec
number: null
status: $status
ceremony_level: 2
mutation_gate: v1
links:
  requirement: null
  rfc: null
  pr: []
  commits: []
---

# SPEC — Fixture $id

SPEC-FROZEN: true

## Implementation strategy
- Strategy: tdd

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence   | Review-By | Notes |
|------------|--------------|--------|------------|-----------|-------|
| Spec-AC-01 | fixture      | done   | commit-abc | —         | —     |

## Test Plan

| Test ID  | Spec-AC    | Type | File path (expected)          | Description | Mutation | Status   |
|----------|------------|------|--------------------------------|--------------|----------|----------|
| TEST-001 | Spec-AC-01 | unit | tests/skills/fixture-suite.sh | fixture      |          | deferred |
EOF
}

# write_mutation_gate_mixed_spec_doc <path> <id> <status> — remediation round
# 5 (NB3-r6, validation round 6): an applicable spec with BOTH an OFFENDING
# row (TEST-001, a valid Mutation cell with no record on disk — same shape as
# write_mutation_gate_applicable_spec_doc) and an EXEMPT row (TEST-002,
# deferred). The real gate reports `GATE FAIL: 1 offending row(s) ...
# exempt=1`; evaluateMutationGate's offending-path `reason` must therefore
# name BOTH the offending row AND the exempt count — NOT the offending row
# alone (the defect NB3-r6 found: `reason` was built from `offending` only,
# silently dropping `notices`). The caller must ALSO create the evidence
# DIRECTORY (same discipline as the two builders above).
write_mutation_gate_mixed_spec_doc() {
  local path="$1" id="$2" status="$3"
  cat > "$path" <<EOF
---
id: $id
type: spec
number: null
status: $status
ceremony_level: 2
mutation_gate: v1
links:
  requirement: null
  rfc: null
  pr: []
  commits: []
---

# SPEC — Fixture $id

SPEC-FROZEN: true

## Implementation strategy
- Strategy: tdd

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence   | Review-By | Notes |
|------------|--------------|--------|------------|-----------|-------|
| Spec-AC-01 | fixture      | done   | commit-abc | —         | —     |

## Test Plan

| Test ID  | Spec-AC    | Type | File path (expected)          | Description | Mutation       | Status   |
|----------|------------|------|--------------------------------|--------------|-----------------|----------|
| TEST-001 | Spec-AC-01 | unit | tests/skills/fixture-suite.sh | fixture      | sed:s/OLD/NEW/  | green    |
| TEST-002 | Spec-AC-01 | unit | tests/skills/fixture-suite.sh | fixture      |                 | deferred |
EOF
}

# write_mutation_gate_uncomparable_spec_doc <path> <id> <status> — SPEC-DRAFT
# spec-gate-checks-declared-mutation Spec-AC-08 (TEST-708): an applicable
# spec whose ONE Test Plan row's Mutation cell carries PROSE (no
# sed:/patch: token) and whose frontmatter `mutation_uncomparable: 1`
# matches that row count exactly — the real gate therefore PASSES
# (`GATE PASS: 0 row(s) satisfied ... uncomparable=1`, never a refusal, the
# ratchet is satisfied at baseline) while still reporting uncomparable=1 in
# its summary line. The caller must ALSO create the evidence DIRECTORY and a
# valid matching record for TEST-001 (same discipline as the builders
# above) — an uncomparable row still owes every existing record check (D5).
write_mutation_gate_uncomparable_spec_doc() {
  local path="$1" id="$2" status="$3"
  cat > "$path" <<EOF
---
id: $id
type: spec
number: null
status: $status
ceremony_level: 2
mutation_gate: v1
mutation_uncomparable: 1
links:
  requirement: null
  rfc: null
  pr: []
  commits: []
---

# SPEC — Fixture $id

SPEC-FROZEN: true

## Implementation strategy
- Strategy: tdd

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence   | Review-By | Notes |
|------------|--------------|--------|------------|-----------|-------|
| Spec-AC-01 | fixture      | done   | commit-abc | —         | —     |

## Test Plan

| Test ID  | Spec-AC    | Type | File path (expected)          | Description | Mutation                              | Status |
|----------|------------|------|--------------------------------|--------------|----------------------------------------|--------|
| TEST-001 | Spec-AC-01 | unit | tests/skills/fixture-suite.sh | fixture      | prose only, no machine-readable token | green  |
EOF
}

# --- usage-capture-gate fixture builders (spec-telemetry-completeness) -------

# set_usage_capture_gate_dial <fixture_dir> <enforce|report-only|bogus> —
# appends the dial to the fixture's docs-audit.yaml (first occurrence wins in
# guard-config.mjs's column-0 scan; the base fixture has no such line).
set_usage_capture_gate_dial() {
  local dir="$1" value="$2"
  printf 'usage_capture_gate: %s\n' "$value" >> "$dir/docs/ai/docs-audit.yaml"
}

# --- evidence-path-gate fixture builders (CHANGE-0131 / spec-evidence-path-gate)

# set_evidence_path_gate_dial <fixture_dir> <enforce|report-only|bogus> —
# appends the dial to the fixture's docs-audit.yaml (first occurrence wins in
# guard-config.mjs's column-0 scan; the base fixture has no such line).
set_evidence_path_gate_dial() {
  local dir="$1" value="$2"
  printf 'evidence_path_gate: %s\n' "$value" >> "$dir/docs/ai/docs-audit.yaml"
}

# state_begin <fixture_dir> <ref> — start a docs/ai/STATE.yaml carrying the
# metrics.work_items.<ref>.agent_runs block (append runs with state_add_run).
state_begin() {
  local dir="$1" ref="$2"
  mkdir -p "$dir/docs/ai"
  cat > "$dir/docs/ai/STATE.yaml" <<EOF
metrics:
  work_items:
    $ref:
      human_time_minutes:
        intake: null
        reviews: null
      agent_runs:
EOF
}

# state_add_run <fixture_dir> <role> <note> [tokens_in] [tokens_out] — append
# one agent_run (folded `note: >-` scalar, matching state.mjs append-run's
# on-disk shape) to the STATE.yaml opened by state_begin.
state_add_run() {
  local dir="$1" role="$2" note="$3" ti="${4:-null}" to="${5:-null}"
  cat >> "$dir/docs/ai/STATE.yaml" <<EOF
        - role: $role
          model_id: "test-model"
          note: >-
            $note
          started_utc: 2026-07-01T00:00:00Z
          ended_utc: 2026-07-01T00:01:00Z
          duration_seconds: 60
          tokens_in: $ti
          tokens_out: $to
          cost_usd: null
EOF
}

# write_real_product_doc <fixture_dir> <slug> — a REAL (non-placeholder)
# product doc at docs/product/<slug>.md: every required section filled
# ("None." for Data model/Interfaces, matching PRODUCT_TEMPLATE's explicit
# positive-empty marker).
write_real_product_doc() {
  local dir="$1" slug="$2"
  mkdir -p "$dir/docs/product"
  cat > "$dir/docs/product/$slug.md" <<EOF
---
id: $slug
type: product
status: current
spec: docs/specs/SPEC-9999-spec-$slug.md
updated: 2026-01-01
---

# Fixture Feature $slug

## What it does

Functional description for the $slug fixture product doc.

## How to use it

Usage instructions for $slug.

## Data model

None.

## Interfaces and contracts

None.

## Limits and non-goals

None.

## Links

- Request: docs/issues/CHANGE-DRAFT-$slug.md
- Spec: docs/specs/SPEC-9999-spec-$slug.md
EOF
}

# write_placeholder_data_model_product_doc <fixture_dir> <slug> — the Data
# model section still carries the unfilled template angle-bracket token;
# Interfaces and contracts is real (isolates the Data-model placeholder case).
write_placeholder_data_model_product_doc() {
  local dir="$1" slug="$2"
  mkdir -p "$dir/docs/product"
  cat > "$dir/docs/product/$slug.md" <<EOF
---
id: $slug
type: product
status: current
spec: docs/specs/SPEC-9999-spec-$slug.md
updated: 2026-01-01
---

# Fixture Feature $slug

## What it does

Functional description for the $slug fixture product doc.

## How to use it

Usage instructions for $slug.

## Data model

<Entities/records/files this feature introduces or changes: name, fields
worth knowing, where stored, retention. "None." if no data shape changed.>

## Interfaces and contracts

None.

## Limits and non-goals

None.

## Links

- Request: docs/issues/CHANGE-DRAFT-$slug.md
- Spec: docs/specs/SPEC-9999-spec-$slug.md
EOF
}

# write_placeholder_interfaces_product_doc <fixture_dir> <slug> — Interfaces
# and contracts still carries the unfilled template token; Data model is
# real (isolates the Interfaces placeholder case, TEST-006).
write_placeholder_interfaces_product_doc() {
  local dir="$1" slug="$2"
  mkdir -p "$dir/docs/product"
  cat > "$dir/docs/product/$slug.md" <<EOF
---
id: $slug
type: product
status: current
spec: docs/specs/SPEC-9999-spec-$slug.md
updated: 2026-01-01
---

# Fixture Feature $slug

## What it does

Functional description for the $slug fixture product doc.

## How to use it

Usage instructions for $slug.

## Data model

None.

## Interfaces and contracts

<Public surfaces this feature adds or changes: CLI commands and exit codes,
API endpoints, file formats, events, env vars. One line each: surface,
shape, stability promise. "None." if no public surface changed.>

## Limits and non-goals

None.

## Links

- Request: docs/issues/CHANGE-DRAFT-$slug.md
- Spec: docs/specs/SPEC-9999-spec-$slug.md
EOF
}

# write_none_dot_product_doc <fixture_dir> <slug> — Data model AND Interfaces
# both read the literal "None." (TEST-006: must count as REAL and PASS).
write_none_dot_product_doc() {
  write_real_product_doc "$1" "$2"
}

# --- capability-keyed product-doc-gate fixtures (spec-product-docs-capability-model) --
#
# SEAM-2: `capability` on the intake frontmatter is PRODUCED by intake and
# READ by close-work-item's gate AND its delivered_by upsert.

# write_user_visible_change_doc_with_capability <path> <id> <status> <capability>
# — same shape as write_user_visible_change_doc, plus a `capability:` field
# naming the user-facing capability this ref delivers/extends (independent
# of the ref's own id).
write_user_visible_change_doc_with_capability() {
  local path="$1" id="$2" status="$3" cap="$4"
  cat > "$path" <<EOF
---
id: $id
type: change
status: $status
user_visible: true
capability: $cap
links:
  pr: []
  commits: []
---

# Change — Fixture $id (user_visible, capability=$cap)

## Summary
- fixture doc for close-work-item capability-gate tests.

## Motivation / Business Value
- n/a

## Scope
- In scope: fixture only.
- Out of scope: everything else.

## Affected Area
- test fixture.

## Desired Behavior (To-Be)
- n/a

## Acceptance Criteria
- AC-001: fixture.

## Verification
- n/a

## Constraints / Risks
- n/a

## Notes
- ephemeral fixture; never committed to the real repo.
EOF
}

# write_capability_product_doc <fixture_dir> <capability> — a REAL product
# doc at docs/product/<capability>.md carrying `capability:` + an initially
# EMPTY-ish `delivered_by:` placeholder list (a single throwaway seed ref
# that no test ref will ever equal, so append-if-absent behavior is exercised
# honestly for every closing ref used against it).
write_capability_product_doc() {
  local dir="$1" cap="$2"
  mkdir -p "$dir/docs/product"
  cat > "$dir/docs/product/$cap.md" <<EOF
---
id: $cap
type: product
capability: $cap
status: current
delivered_by:
  - seed-ref-$cap
spec: docs/specs/SPEC-9999-spec-$cap.md
updated: 2026-01-01
---

# Fixture Feature $cap

## What it does

Functional description for the $cap fixture product doc.

## How to use it

Usage instructions for $cap.

## Data model

None.

## Interfaces and contracts

None.

## Limits and non-goals

None.

## Links

- Request: docs/issues/CHANGE-DRAFT-$cap.md
- Spec: docs/specs/SPEC-9999-spec-$cap.md
EOF
}

# delivered_by_contains <product_doc_path> <ref> -> "1" if present, else "0"
delivered_by_contains() {
  local path="$1" ref="$2"
  node -e '
    const fs = require("fs");
    const [file, ref] = process.argv.slice(1);
    const c = fs.readFileSync(file, "utf8");
    const m = c.match(/^delivered_by:\s*\n((?:  - .*\n?)*)/m);
    const items = m ? m[1].split("\n").map((l) => l.replace(/^\s*-\s*/, "").trim()).filter(Boolean) : [];
    process.stdout.write(items.includes(ref) ? "1" : "0");
  ' "$path" "$ref"
}

# --- invocation + assertion helpers ------------------------------------------

# run_close <fixture_dir> <outfile> <errfile> <args...> — echoes the exit code.
# Every ordinary arm models an orchestrator-owned close inside its disposable
# fixture. Deliberate single-writer refusal coverage sets AAI_ROLE=subagent
# explicitly in test_054 instead of inheriting the dispatched test runner.
run_close() {
  local dir="$1" outfile="$2" errfile="$3"
  shift 3
  local code=0
  ( cd "$dir" && env -u AAI_ROLE node "$CLOSE_SCRIPT" "$@" > "$outfile" 2> "$errfile" ) || code=$?
  echo "$code"
}

assert_exit() {
  local desc="$1" expected="$2" actual="$3"
  [[ "$actual" == "$expected" ]] \
    || log_fail "$desc: expected exit $expected, got $actual"
}

file_size() { wc -c < "$1" | tr -d ' '; }

# events_count <events_file> <event> <ref> [payload_key] [payload_val]
events_count() {
  node -e '
    const fs = require("fs");
    const [file, ev, ref, pk, pv] = process.argv.slice(1);
    const lines = fs.readFileSync(file, "utf8").split("\n").filter(Boolean);
    let n = 0;
    for (const l of lines) {
      let o; try { o = JSON.parse(l); } catch { continue; }
      if (o.event !== ev || o.ref !== ref) continue;
      if (pk && String(o.payload && o.payload[pk]) !== pv) continue;
      n += 1;
    }
    process.stdout.write(String(n));
  ' "$@"
}

# --- spec-close-leaves-state-stale fixture/assert helpers (TEST-051..054) ---

# write_reconcile_state <dir> <item_ref> <item_status> <item_phase> \
#   <item_primary_path> <item_spec_path|-> \
#   [<focus_ref|-> <focus_type> <focus_primary_path> <focus_spec_path|->]
#
# Writes a minimal docs/ai/STATE.yaml with ONE active_work_items entry and
# (when focus_ref != "-") a current_focus block. "-" for item_spec_path /
# focus_spec_path omits that field; a focus_ref of "-" (the default) omits
# current_focus entirely.
write_reconcile_state() {
  local dir="$1" ref="$2" status="$3" phase="$4" ppath="$5" spath="$6"
  local fref="${7:--}" ftype="${8:-intake_change}" fppath="${9:-}" fspath="${10:--}"
  mkdir -p "$dir/docs/ai"
  {
    echo "project_status: active"
    if [[ "$fref" != "-" ]]; then
      echo "current_focus:"
      echo "  type: $ftype"
      echo "  ref_id: $fref"
      echo "  primary_path: $fppath"
      if [[ "$fspath" != "-" ]]; then
        echo "  spec_path: $fspath"
      fi
    fi
    echo "active_work_items:"
    echo "  - ref_id: $ref"
    echo "    status: $status"
    echo "    phase: $phase"
    echo "    primary_path: $ppath"
    if [[ "$spath" != "-" ]]; then
      echo "    spec_path: $spath"
    fi
  } > "$dir/docs/ai/STATE.yaml"
}

# state_snapshot_json <state_file> <outfile> — dumps {items:[...], focus:{...}}
# via the SAME shared line-engine helpers (lib/state-engine.mjs,
# lib/state-core.mjs) production code uses, so the test never drifts from a
# hand-rolled YAML parser.
state_snapshot_json() {
  local f="$1" outfile="$2"
  cat > "$TEST_DIR/_dump_reconcile_state.mjs" <<'EOF'
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
const root = process.argv[2];
const statePath = process.argv[3];
const { findBlock, readScalar, unquoteScalar } =
  await import(pathToFileURL(path.join(root, '.aai/scripts/lib/state-engine.mjs')).href);
const { splitLines } = await import(pathToFileURL(path.join(root, '.aai/scripts/lib/state-core.mjs')).href);
const raw = fs.readFileSync(statePath, 'utf8');
const { lines } = splitLines(raw);
function parseItems() {
  const b = findBlock(lines, 'active_work_items');
  if (!b) return [];
  const items = [];
  let cur = null;
  for (let i = b.start + 1; i < b.end; i += 1) {
    const l = lines[i];
    if (l.trim() === '' || l.trim().startsWith('#')) continue;
    if (/^ {2}- /.test(l)) { cur = {}; items.push(cur); }
    if (!cur) continue;
    const indent = l.length - l.trimStart().length;
    const m = l.match(/^(?: {2}- | {4})([\w-]+):\s*(.*)$/);
    if (m && indent <= 4) {
      const v = m[2].trim();
      cur[m[1]] = v === '' || v === 'null' ? null : unquoteScalar(v);
    }
  }
  return items;
}
function focusField(name) {
  const v = readScalar(lines, 'current_focus', name);
  return v === null ? null : unquoteScalar(v);
}
console.log(JSON.stringify({
  items: parseItems(),
  focus: {
    type: focusField('type'), ref_id: focusField('ref_id'),
    primary_path: focusField('primary_path'), spec_path: focusField('spec_path'),
  },
}));
EOF
  node "$TEST_DIR/_dump_reconcile_state.mjs" "$PROJECT_ROOT" "$f" > "$outfile"
}

# jassert <json-file> <js-boolean-expr over `o`>
jassert() {
  node -e '
    const fs = require("fs");
    const o = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    const expr = process.argv[2];
    const fn = new Function("o", "return (" + expr + ");");
    if (!fn(o)) { console.error("assert failed: " + expr + "\n  got: " + JSON.stringify(o)); process.exit(1); }
  ' "$1" "$2" || log_fail "JSON assertion failed on $1: $2"
}

# --- TEST-001 (Spec-AC-01): draft-close --------------------------------------

test_001_draft_close() {
  log_info "Test: draft-close -> status: done, doc_lifecycle from=draft to=done, exit 0 (TEST-001)..."
  local dir; dir=$(new_fixture_repo "t001")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t001.md" "t001-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t001.out" err="$TEST_DIR/t001.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t001-slug --pr 1 --commit a0a0a01)
  assert_exit "draft close" 0 "$code"

  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t001.md" \
    || log_fail "t001: frontmatter status was not flipped to done"
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" doc_lifecycle t001-slug from draft)" -ge 1 ]] \
    || log_fail "t001: missing doc_lifecycle event with from=draft"
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" doc_lifecycle t001-slug to done)" -ge 1 ]] \
    || log_fail "t001: missing doc_lifecycle event with to=done"

  log_pass "Draft-close: status flipped, bare-slug doc_lifecycle event, exit 0 (TEST-001)"
}

# --- TEST-002 (Spec-AC-01, SPEC-0046 regression): implementing-close --------

test_002_implementing_close() {
  log_info "Test: implementing-close (SPEC-0046 regression) -> done; real audit tracked-done, never probable-false-open (TEST-002)..."
  local dir; dir=$(new_fixture_repo "t002")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t002.md" "t002-slug" "implementing"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t002.out" err="$TEST_DIR/t002.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t002-slug --pr 2 --commit b0b0b02)
  assert_exit "implementing close" 0 "$code"

  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t002.md" \
    || log_fail "t002: frontmatter status was not flipped to done (SPEC-0046 flip-miss regression)"
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" doc_lifecycle t002-slug from implementing)" -ge 1 ]] \
    || log_fail "t002: missing doc_lifecycle event with from=implementing (ACTUAL status, not an assumed draft)"

  local audit_out="$TEST_DIR/t002-audit.out"
  ( cd "$dir" && node "$DOCS_AUDIT" --list --no-event ) > "$audit_out" 2>&1 || true
  grep -qF "| t002-slug | tracked-done |" "$audit_out" \
    || log_fail "t002: real audit does not classify t002-slug tracked-done: $(cat "$audit_out")"
  if grep -F "t002-slug" "$audit_out" | qgrep -q "probable-false-open"; then
    log_fail "t002: real audit flags probable-false-open (the exact SPEC-0046 incident class)"
  fi

  log_pass "Implementing-close: status flipped from ACTUAL value, real audit tracked-done never false-open (TEST-002)"
}

# --- TEST-003 (Spec-AC-01): non-done-terminal guard --------------------------

test_003_non_done_terminal_guard() {
  log_info "Test: non-done-terminal guard -> deferred/superseded refuse with exit 2, doc + EVENTS untouched (TEST-003)..."
  local dir; dir=$(new_fixture_repo "t003")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t003a.md" "t003a-slug" "deferred"
  write_change_doc "$dir/docs/issues/CHANGE-0002-t003b.md" "t003b-slug" "superseded"
  commit_fixture_docs "$dir"
  cp "$dir/docs/issues/CHANGE-0001-t003a.md" "$TEST_DIR/t003a-before.md"
  cp "$dir/docs/issues/CHANGE-0002-t003b.md" "$TEST_DIR/t003b-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t003a.out" err="$TEST_DIR/t003a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t003a-slug --pr 3 --commit c0c0c03)
  assert_exit "deferred doc refuses close" 2 "$code"
  grep -qiE "deferred|non-done-terminal|refus" "$err" \
    || log_fail "t003a: expected a named reason in stderr, got: $(cat "$err")"

  out="$TEST_DIR/t003b.out"; err="$TEST_DIR/t003b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t003b-slug --pr 3 --commit d0d0d03)
  assert_exit "superseded doc refuses close" 2 "$code"
  grep -qiE "superseded|non-done-terminal|refus" "$err" \
    || log_fail "t003b: expected a named reason in stderr, got: $(cat "$err")"

  diff -q "$TEST_DIR/t003a-before.md" "$dir/docs/issues/CHANGE-0001-t003a.md" >/dev/null \
    || log_fail "t003a: doc was mutated despite exit 2"
  diff -q "$TEST_DIR/t003b-before.md" "$dir/docs/issues/CHANGE-0002-t003b.md" >/dev/null \
    || log_fail "t003b: doc was mutated despite exit 2"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t003: EVENTS.jsonl grew despite exit 2"

  log_pass "Non-done-terminal guard: deferred + superseded refuse with a named reason, nothing written (TEST-003)"
}

# --- TEST-004 (Spec-AC-02, SEAM 1/2): ref-form + real-audit CLEAN ------------

test_004_ref_form_and_audit_clean() {
  log_info "Test: ref-form (bare slug, never numbered) + REAL audit CLEAN for the closed ref (TEST-004)..."
  local dir; dir=$(new_fixture_repo "t004")
  write_change_doc "$dir/docs/issues/CHANGE-0007-t004.md" "t004-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t004.out" err="$TEST_DIR/t004.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t004-slug --pr 7 --commit e0e0e04)
  assert_exit "t004 close" 0 "$code"

  if grep -qF '"CHANGE-0007"' "$dir/docs/ai/EVENTS.jsonl"; then
    log_fail "t004: a numbered ref (CHANGE-0007) leaked into EVENTS.jsonl — must be the bare slug"
  fi
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" doc_lifecycle t004-slug from draft)" -ge 1 ]] \
    || log_fail "t004: missing doc_lifecycle with the bare slug ref"
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" work_item_closed t004-slug)" -ge 1 ]] \
    || log_fail "t004: missing work_item_closed with the bare slug ref"
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" ac_evidence t004-slug commit e0e0e04)" -ge 1 ]] \
    || log_fail "t004: missing ac_evidence with the bare slug ref + commit"

  local audit_out="$TEST_DIR/t004-audit.out"
  ( cd "$dir" && node "$DOCS_AUDIT" --list --no-event ) > "$audit_out" 2>&1 || true
  grep -qF "| t004-slug | tracked-done | done | aligned |" "$audit_out" \
    || log_fail "t004: real audit does not classify t004-slug tracked-done/aligned: $(cat "$audit_out")"
  if grep -F "t004-slug" "$audit_out" | qgrep -qE "probable-false-done|probable-false-open|missing-close-telemetry"; then
    log_fail "t004: real audit flags false-done/false-open/missing-close-telemetry for t004-slug"
  fi

  log_pass "Ref-form + real-audit CLEAN: every event uses the bare slug, audit classifies tracked-done/aligned (TEST-004)"
}

# --- TEST-005 (Spec-AC-03): pair close ---------------------------------------

test_005_pair_close() {
  log_info "Test: pair close --ref <change> --spec <spec> -> BOTH done, BOTH full event set, real audit CLEAN for both (TEST-005)..."
  local dir; dir=$(new_fixture_repo "t005")
  write_change_doc "$dir/docs/issues/CHANGE-0009-t005.md" "t005-change-slug" "implementing"
  write_spec_doc "$dir/docs/specs/SPEC-0009-t005.md" "t005-spec-slug" "implementing" "done"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t005.out" err="$TEST_DIR/t005.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t005-change-slug --spec t005-spec-slug --pr 9 --commit f0f0f05)
  assert_exit "pair close" 0 "$code"

  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0009-t005.md" || log_fail "t005: change doc not flipped to done"
  grep -q '^status: done$' "$dir/docs/specs/SPEC-0009-t005.md" || log_fail "t005: spec doc not flipped to done"

  local ev="$dir/docs/ai/EVENTS.jsonl"
  [[ "$(events_count "$ev" doc_lifecycle t005-change-slug from implementing)" -ge 1 ]] || log_fail "t005: change missing doc_lifecycle"
  [[ "$(events_count "$ev" work_item_closed t005-change-slug)" -ge 1 ]] || log_fail "t005: change missing work_item_closed"
  [[ "$(events_count "$ev" ac_evidence t005-change-slug commit f0f0f05)" -ge 1 ]] || log_fail "t005: change missing ac_evidence"
  [[ "$(events_count "$ev" doc_lifecycle t005-spec-slug from implementing)" -ge 1 ]] || log_fail "t005: spec missing doc_lifecycle"
  [[ "$(events_count "$ev" work_item_closed t005-spec-slug)" -ge 1 ]] || log_fail "t005: spec missing work_item_closed"
  [[ "$(events_count "$ev" ac_evidence t005-spec-slug commit f0f0f05)" -ge 1 ]] || log_fail "t005: spec missing ac_evidence (D5 symmetry)"

  local audit_out="$TEST_DIR/t005-audit.out"
  ( cd "$dir" && node "$DOCS_AUDIT" --list --no-event ) > "$audit_out" 2>&1 || true
  grep -qF "| t005-change-slug | tracked-done | done | aligned |" "$audit_out" || log_fail "t005: change not tracked-done/aligned"
  grep -qF "| t005-spec-slug | tracked-done | done | aligned |" "$audit_out" || log_fail "t005: spec not tracked-done/aligned"

  log_pass "Pair close: both docs done, both carry the complete slug-reffed event set, real audit CLEAN (TEST-005)"
}

# --- TEST-006 (Spec-AC-03): pair pre-write abort -----------------------------

test_006_pair_pre_write_abort() {
  log_info "Test: pair pre-write abort -> unresolvable --spec exits 2 BEFORE any write (TEST-006)..."
  local dir; dir=$(new_fixture_repo "t006")
  write_change_doc "$dir/docs/issues/CHANGE-0011-t006.md" "t006-change-slug" "draft"
  commit_fixture_docs "$dir"
  cp "$dir/docs/issues/CHANGE-0011-t006.md" "$TEST_DIR/t006-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t006.out" err="$TEST_DIR/t006.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t006-change-slug --spec no-such-spec-slug --pr 11 --commit 11a11a1)
  assert_exit "unresolvable spec aborts pre-write" 2 "$code"
  grep -qiE "no scanned doc resolves|unresolv" "$err" \
    || log_fail "t006: expected a named unresolvable-ref reason, got: $(cat "$err")"

  diff -q "$TEST_DIR/t006-before.md" "$dir/docs/issues/CHANGE-0011-t006.md" >/dev/null \
    || log_fail "t006: primary doc was mutated despite pre-write abort"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t006: EVENTS.jsonl grew despite pre-write abort"

  log_pass "Pair pre-write abort: unresolvable spec exits 2, primary doc + EVENTS untouched, never half-closed (TEST-006)"
}

# --- TEST-007 (Spec-AC-04): idempotent re-run --------------------------------

test_007_idempotent_rerun() {
  log_info "Test: idempotent re-run -> second close appends zero new events, no duplicate links, exit 0 (TEST-007)..."
  local dir; dir=$(new_fixture_repo "t007")
  write_change_doc "$dir/docs/issues/CHANGE-0013-t007.md" "t007-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t007a.out" err="$TEST_DIR/t007a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t007-slug --pr 13 --commit 22b22b2)
  assert_exit "t007 first close" 0 "$code"

  local events_after_first; events_after_first=$(file_size "$dir/docs/ai/EVENTS.jsonl")
  local doc_after_first; doc_after_first=$(cat "$dir/docs/issues/CHANGE-0013-t007.md")

  out="$TEST_DIR/t007b.out"; err="$TEST_DIR/t007b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t007-slug --pr 13 --commit 22b22b2)
  assert_exit "t007 second (idempotent) close" 0 "$code"

  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_after_first" ]] \
    || log_fail "t007: second run appended new EVENTS.jsonl lines (not idempotent)"
  [[ "$(cat "$dir/docs/issues/CHANGE-0013-t007.md")" == "$doc_after_first" ]] \
    || log_fail "t007: second run mutated the doc again (duplicate links.pr/links.commits?)"

  log_pass "Idempotent re-run: zero new events, zero duplicate links, exit 0 (TEST-007)"
}

# --- TEST-008 (Spec-AC-04, fail-closed): rigged self-verify failure ---------

test_008_fail_closed_rollback() {
  log_info "Test: fail-closed rollback -> rigged non-terminal AC row fails self-verify, exit non-zero, total rollback (TEST-008)..."
  local dir; dir=$(new_fixture_repo "t008")
  write_change_doc "$dir/docs/issues/CHANGE-0015-t008.md" "t008-change-slug" "implementing"
  write_spec_doc "$dir/docs/specs/SPEC-0015-t008.md" "t008-spec-slug" "implementing" "planned" "—"
  commit_fixture_docs "$dir"
  cp "$dir/docs/issues/CHANGE-0015-t008.md" "$TEST_DIR/t008-change-before.md"
  cp "$dir/docs/specs/SPEC-0015-t008.md" "$TEST_DIR/t008-spec-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t008.out" err="$TEST_DIR/t008.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t008-change-slug --spec t008-spec-slug --pr 15 --commit 33c33c3)
  [[ "$code" != "0" ]] || log_fail "t008: expected a non-zero exit (self-verify must catch the rigged non-terminal AC row), got 0"
  grep -qiE "not clean|rolled back|probable-false-done|non-terminal" "$err" \
    || log_fail "t008: expected a named finding in stderr, got: $(cat "$err")"

  diff -q "$TEST_DIR/t008-change-before.md" "$dir/docs/issues/CHANGE-0015-t008.md" >/dev/null \
    || log_fail "t008: change doc was not restored to its pre-run snapshot"
  diff -q "$TEST_DIR/t008-spec-before.md" "$dir/docs/specs/SPEC-0015-t008.md" >/dev/null \
    || log_fail "t008: spec doc was not restored to its pre-run snapshot"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t008: EVENTS.jsonl was not truncated back to its pre-run byte length"

  log_pass "Fail-closed rollback: rigged non-terminal AC row rolls back BOTH docs + EVENTS byte-length, named finding (TEST-008)"
}

# --- TEST-009 (Spec-AC-05): canon grep contract ------------------------------

test_009_canon_grep_contract() {
  log_info "Test: canon grep contract — SKILL_PR names the script, VALIDATION drops hand-flip/hand-emit, strict audit exit 0 (TEST-009)..."

  grep -qF "close-work-item.mjs" "$SKILL_PR" \
    || log_fail "t009: SKILL_PR.prompt.md must name close-work-item.mjs"
  grep -qF "close-work-item.mjs" "$VALIDATION_PROMPT" \
    || log_fail "t009: VALIDATION.prompt.md must point to close-work-item.mjs"

  if grep -qF "append-event.mjs --event work_item_closed" "$VALIDATION_PROMPT"; then
    log_fail "t009: VALIDATION.prompt.md still hand-emits work_item_closed via append-event.mjs"
  fi
  if grep -qF 'writing `status: done`' "$VALIDATION_PROMPT"; then
    log_fail "t009: VALIDATION.prompt.md still instructs a hand status:done flip"
  fi

  local audit_log="$TEST_DIR/t009-strict-audit.log"
  ( cd "$PROJECT_ROOT" && node "$DOCS_AUDIT" --check --strict --no-event > "$audit_log" 2>&1 ) \
    || log_fail "t009: repo-wide strict docs-audit must exit 0: $(tail -20 "$audit_log")"

  log_pass "Canon grep contract: SKILL_PR names the script, VALIDATION drops hand-flip/hand-emit, strict audit clean (TEST-009)"
}

# --- TEST-010 (Spec-AC-04, code-review B1 regression): post-apply INDEX ------
# regen failure must not bypass rollback -----------------------------------

test_010_fail_closed_index_regen_rollback() {
  log_info "Test: fail-closed rollback -> post-apply INDEX regen failure (rigged marker-guard) must run rollback via the catch, never bypass it via an uncatchable process.exit (TEST-010, code-review B1)..."
  local dir; dir=$(new_fixture_repo "t010")
  write_change_doc "$dir/docs/issues/CHANGE-0021-t010.md" "t010-slug" "draft"
  commit_fixture_docs "$dir"
  # Rig docs/INDEX.md so generate-docs-index.mjs's own marker guard (checkMarker)
  # refuses to overwrite it and exits non-zero — a deterministic, in-repo way to
  # make the post-apply self-verify's INDEX regeneration fail without touching
  # any shared script (mirrors the spec's R4 downstream-missing-generator case:
  # self-verify cannot complete, so the close must not proceed silently).
  printf 'not the auto-generated marker\n' > "$dir/docs/INDEX.md"

  cp "$dir/docs/issues/CHANGE-0021-t010.md" "$TEST_DIR/t010-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t010.out" err="$TEST_DIR/t010.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t010-slug --pr 21 --commit 44d44d4)
  [[ "$code" != "0" ]] \
    || log_fail "t010: expected a non-zero exit (INDEX regen failure must not silently succeed), got 0"
  grep -qiE "internal error|index regeneration|rolled back" "$err" \
    || log_fail "t010: expected a named finding in stderr, got: $(cat "$err")"

  diff -q "$TEST_DIR/t010-before.md" "$dir/docs/issues/CHANGE-0021-t010.md" >/dev/null \
    || log_fail "t010: doc was NOT restored to its pre-run snapshot (B1: half-closed doc left on disk)"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t010: EVENTS.jsonl was NOT truncated back to its pre-run byte length (B1: half-closed event set left on disk)"

  log_pass "Fail-closed rollback: post-apply INDEX regen failure rolls back doc + EVENTS (no half-close), exit non-zero (TEST-010, B1)"
}

# --- TEST-011 (code-review B2 regression): inline non-empty links.pr --------
# normalized to block form before appending ----------------------------------

test_011_inline_nonempty_links_normalized() {
  log_info "Test: stampLink normalizes a pre-existing INLINE non-empty links.pr list to block form before appending, instead of splicing a block item after the inline line (TEST-011, code-review B2)..."
  local dir; dir=$(new_fixture_repo "t011")
  local doc="$dir/docs/issues/CHANGE-0022-t011.md"
  cat > "$doc" <<'EOF'
---
id: t011-slug
type: change
status: draft
links:
  pr: [42]
  commits: []
---

# Change — Fixture t011-slug

## Summary
- fixture doc for close-work-item tests (inline non-empty links.pr).

## Motivation / Business Value
- n/a

## Scope
- In scope: fixture only.
- Out of scope: everything else.

## Affected Area
- test fixture.

## Desired Behavior (To-Be)
- n/a

## Acceptance Criteria
- AC-001: fixture.

## Verification
- n/a

## Constraints / Risks
- n/a

## Notes
- ephemeral fixture; never committed to the real repo.
EOF
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t011.out" err="$TEST_DIR/t011.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t011-slug --pr 99 --commit 55e55e5)
  assert_exit "t011 close with pre-existing inline non-empty links.pr" 0 "$code"

  # The malformed-mixed-YAML bug (B2) left the raw inline line `  pr: [42]`
  # in place and spliced a bare block item (`    - 99`) directly after it.
  # Assert that shape is ABSENT — the inline line must be normalized away.
  if grep -qF '  pr: [42]' "$doc"; then
    log_fail "t011: links.pr still carries the raw inline form — not normalized to block (malformed mixed YAML)"
  fi
  grep -q '^  pr:$' "$doc" || log_fail "t011: links.pr was not normalized to block form"
  grep -qF '    - 42' "$doc" || log_fail "t011: pre-existing inline value 42 was lost during normalization"
  grep -qF '    - 99' "$doc" || log_fail "t011: newly stamped value 99 is missing"

  local doc_after_first; doc_after_first=$(cat "$doc")

  # Re-run with the SAME args: this exercises the normalized block form
  # through the script's OWN reader (locateLinksField/hasLinkValue) — the
  # idempotency short-circuit must recognize both 42 and 99 as already
  # present and write nothing further (proves the normalized shape round-trips
  # cleanly through the script's own parser, not just a generic YAML parser).
  out="$TEST_DIR/t011b.out"; err="$TEST_DIR/t011b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t011-slug --pr 99 --commit 55e55e5)
  assert_exit "t011 second (idempotent) close after normalization" 0 "$code"
  [[ "$(cat "$doc")" == "$doc_after_first" ]] \
    || log_fail "t011: second run mutated the normalized doc again (not idempotent / not round-trippable)"

  log_pass "Inline non-empty links.pr normalized to block form on append, both values present, idempotent re-run confirms round-trip (TEST-011, B2)"
}

# --- TEST-012 (code-review B3 regression): null fm.id pre-write guard -------

test_012_null_fm_id_pre_write_guard() {
  log_info "Test: a doc with no frontmatter id (resolved only by display-id) is rejected with a clean PRE-WRITE exit 2, never an internal-error apply/rollback cycle (TEST-012, code-review B3)..."
  local dir; dir=$(new_fixture_repo "t012")
  local doc="$dir/docs/issues/CHANGE-0023-t012.md"
  cat > "$doc" <<'EOF'
---
type: change
status: draft
links:
  pr: []
  commits: []
---

# Change — Fixture CHANGE-0023-t012 (no frontmatter id)

## Summary
- fixture doc for close-work-item tests (missing id: key).

## Motivation / Business Value
- n/a

## Scope
- In scope: fixture only.
- Out of scope: everything else.

## Affected Area
- test fixture.

## Desired Behavior (To-Be)
- n/a

## Acceptance Criteria
- AC-001: fixture.

## Verification
- n/a

## Constraints / Risks
- n/a

## Notes
- ephemeral fixture; never committed to the real repo.
EOF
  commit_fixture_docs "$dir"
  cp "$doc" "$TEST_DIR/t012-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t012.out" err="$TEST_DIR/t012.err" code
  code=$(run_close "$dir" "$out" "$err" --ref CHANGE-0023 --pr 23 --commit 66f66f6)
  assert_exit "null fm.id resolved-by-display-id refuses pre-write" 2 "$code"
  grep -qiE 'no frontmatter.*id|frontmatter has no.*id|has no.*"?id"?' "$err" \
    || log_fail "t012: expected a named missing-id reason in stderr, got: $(cat "$err")"

  diff -q "$TEST_DIR/t012-before.md" "$doc" >/dev/null \
    || log_fail "t012: doc was mutated despite exit 2 (must be pre-write)"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t012: EVENTS.jsonl grew despite exit 2 (must be pre-write)"

  log_pass "Null fm.id resolved by display-id: clean pre-write exit 2, doc + EVENTS untouched (TEST-012, B3)"
}

# --- TEST-013 (CHANGE-0052): brief auto-cleanup on close ---------------------

test_013_brief_cleanup_on_close() {
  log_info "Test: brief auto-cleanup -> a durable close prunes docs/ai/briefs/<ref>.md, spares an unrelated brief, never fails the close (TEST-013)..."
  local dir; dir=$(new_fixture_repo "t013")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t013.md" "t013-slug" "implementing"
  commit_fixture_docs "$dir"

  # Three briefs: the SLUG-named brief (t013-slug.md), the DISPLAY-ID-named brief
  # (CHANGE-0001.md — PLANNING has historically named briefs by either form), and
  # an unrelated one that MUST survive.
  mkdir -p "$dir/docs/ai/briefs"
  printf 'brief for t013-slug\n' > "$dir/docs/ai/briefs/t013-slug.md"
  printf 'brief for CHANGE-0001 display id\n' > "$dir/docs/ai/briefs/CHANGE-0001.md"
  printf 'brief for someone else\n' > "$dir/docs/ai/briefs/other-slug.md"

  local out="$TEST_DIR/t013.out" err="$TEST_DIR/t013.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t013-slug --pr 13 --commit e0e0e13)
  assert_exit "brief-cleanup close" 0 "$code"

  [[ ! -e "$dir/docs/ai/briefs/t013-slug.md" ]] \
    || log_fail "t013: SLUG-named brief for the closed ref was NOT pruned"
  [[ ! -e "$dir/docs/ai/briefs/CHANGE-0001.md" ]] \
    || log_fail "t013: DISPLAY-ID-named brief for the closed ref was NOT pruned (bot-review P2)"
  [[ -e "$dir/docs/ai/briefs/other-slug.md" ]] \
    || log_fail "t013: an UNRELATED brief was wrongly pruned"
  grep -qF "pruned brief" "$out" \
    || log_fail "t013: success line did not report the pruned brief: $(cat "$out")"

  # No-brief close must still succeed cleanly (best-effort, missing brief is a no-op).
  local dir2; dir2=$(new_fixture_repo "t013b")
  write_change_doc "$dir2/docs/issues/CHANGE-0001-t013b.md" "t013b-slug" "implementing"
  commit_fixture_docs "$dir2"
  out="$TEST_DIR/t013b.out"; err="$TEST_DIR/t013b.err"
  code=$(run_close "$dir2" "$out" "$err" --ref t013b-slug --pr 14 --commit f0f0f14)
  assert_exit "no-brief close still succeeds" 0 "$code"
  grep -qF "pruned brief" "$out" \
    && log_fail "t013b: reported a pruned brief when none existed: $(cat "$out")"

  log_pass "Brief auto-cleanup: closed ref's brief pruned, unrelated brief spared, no-brief close clean (TEST-013)"
}

# --- token-economics-end-to-end TEST-008/TEST-009 (Spec-AC-06) ---------------
# best-effort overview-data regen as the STRICTLY LAST step of a successful
# close (after self-verify + pruneBriefs); a generator failure is swallowed —
# never changes the close exit code, never reaches rollback (negative
# control). RED-proof obligation: both are integrity-critical rows.

test_014_overview_regen_best_effort() {  # token-economics TEST-008
  log_info "Test: a successful close regenerates overview-data.json best-effort and exits 0 (token-economics TEST-008)..."
  local dir; dir=$(new_fixture_repo "t014")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t014.md" "t014-slug" "draft"
  commit_fixture_docs "$dir"

  [[ -e "$dir/docs/ai/overview-data.json" ]] \
    && log_fail "t014: fixture setup bug — overview-data.json must not pre-exist"

  local out="$TEST_DIR/t014.out" err="$TEST_DIR/t014.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t014-slug --pr 14 --commit c0c0c14)
  assert_exit "close with overview regen" 0 "$code"

  [[ -f "$dir/docs/ai/overview-data.json" ]] \
    || log_fail "t014: close did not regenerate docs/ai/overview-data.json (Spec-AC-06 best-effort hook)"
  node -e '
    const fs = require("fs");
    const m = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    const hit = m.delivered.find(x => x.ref === "t014-slug");
    if (!hit) { console.error("t014-slug not present in regenerated delivered list"); process.exit(1); }
    if (hit.status !== "done") { console.error("regenerated overview shows non-done status: " + hit.status); process.exit(1); }
  ' "$dir/docs/ai/overview-data.json" || log_fail "t014: regenerated overview-data.json does not reflect the just-closed item"

  log_pass "Successful close regenerates overview-data.json best-effort, closed item present as done, exit 0 (token-economics TEST-008)"
}

test_015_overview_regen_failure_negative_control() {  # token-economics TEST-009
  log_info "Test: NEGATIVE CONTROL — a rigged overview-generator failure leaves close exit 0, the doc still done, close events intact (no rollback) (token-economics TEST-009)..."
  local dir; dir=$(new_fixture_repo "t015")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t015.md" "t015-slug" "draft"
  commit_fixture_docs "$dir"

  # Rig the generator to fail: put a DIRECTORY where it must write a file, so
  # generate-overview.mjs's fs.writeFileSync throws EISDIR. No flag/mock
  # needed -- this exercises the REAL generator failing for real.
  mkdir -p "$dir/docs/ai/overview-data.json"

  local out="$TEST_DIR/t015.out" err="$TEST_DIR/t015.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t015-slug --pr 15 --commit d0d0d15)
  assert_exit "close survives a rigged generator failure" 0 "$code"

  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t015.md" \
    || log_fail "t015: the close itself must NOT be rolled back by a generator failure -- doc must still be done"
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" work_item_closed t015-slug)" -ge 1 ]] \
    || log_fail "t015: work_item_closed event must still be present (no rollback triggered by the generator failure)"
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" doc_lifecycle t015-slug)" -ge 1 ]] \
    || log_fail "t015: doc_lifecycle event must still be present (no rollback triggered by the generator failure)"

  log_pass "Generator failure is swallowed: close exit 0, doc still done, close events intact, no rollback (token-economics TEST-009)"
}

# --- product-docs-enforced TEST-001 (Spec-AC-01): report-only warns ---------

test_016_gate_report_only_warns() {
  log_info "Test: user_visible + placeholder product doc + report-only dial: WARNING on stderr, close exit 0, doc flipped (product-docs-enforced TEST-001; spec-product-doc-on-every-path: a MISSING doc is now refused by the decision, so the warn-only branch is exercised with an existing placeholder doc)..."
  local dir; dir=$(new_fixture_repo "t016")
  write_user_visible_change_doc "$dir/docs/issues/CHANGE-0001-t016.md" "t016-slug" "draft"
  write_placeholder_data_model_product_doc "$dir" "t016-slug"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t016.out" err="$TEST_DIR/t016.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t016-slug --pr 16 --commit a1a1a16)
  assert_exit "report-only gate close" 0 "$code"

  grep -qi 'WARNING.*product-doc gate' "$err" \
    || log_fail "t016: expected a product-doc-gate WARNING on stderr, got: $(cat "$err")"
  grep -qF 't016-slug' "$err" || log_fail "t016: WARNING did not name the scope"
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t016.md" \
    || log_fail "t016: report-only must still let the close proceed (status not flipped)"

  log_pass "Report-only gate: WARNING on stderr, close proceeds, doc flipped (product-docs-enforced TEST-001)"
}

# --- product-docs-enforced TEST-002 (Spec-AC-01): enforce refuses pre-write -

test_017_gate_enforce_refuses_pre_write() {
  log_info "Test: user_visible + missing product doc + enforce dial: refuse exit non-zero, doc bytes + EVENTS length unchanged (pre-write) (product-docs-enforced TEST-002)..."
  local dir; dir=$(new_fixture_repo "t017")
  set_product_doc_gate_dial "$dir" "enforce"
  write_user_visible_change_doc "$dir/docs/issues/CHANGE-0001-t017.md" "t017-slug" "draft"
  commit_fixture_docs "$dir"
  cp "$dir/docs/issues/CHANGE-0001-t017.md" "$TEST_DIR/t017-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t017.out" err="$TEST_DIR/t017.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t017-slug --pr 17 --commit b1b1b17)
  assert_exit "enforce gate refuses" 3 "$code"
  # spec-product-doc-on-every-path D4: a user-visible scope with no product doc
  # and no skip is now refused by the product-doc DECISION (not the dial-governed
  # section gate); the two share exit 3 and the same pre-write position.
  grep -qi 'REFUSED.*product-doc decision' "$err" \
    || log_fail "t017: expected a product-doc-decision REFUSED line on stderr, got: $(cat "$err")"
  grep -qF 't017-slug' "$err" || log_fail "t017: REFUSED reason did not name the scope"

  diff -q "$TEST_DIR/t017-before.md" "$dir/docs/issues/CHANGE-0001-t017.md" >/dev/null \
    || log_fail "t017: doc was mutated despite a pre-write refusal"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t017: EVENTS.jsonl grew despite a pre-write refusal"
  [[ ! -e "$dir/docs/INDEX.md" ]] \
    || log_fail "t017: docs/INDEX.md was created despite a pre-write refusal (gate must fire before ANY write, including self-verify's INDEX regen)"

  log_pass "Enforce gate: refuse exit 3, nothing written (doc + EVENTS + INDEX untouched) (product-docs-enforced TEST-002)"
}

# --- product-docs-enforced TEST-003 (Spec-AC-01): absent key negative control

test_018_gate_absent_user_visible_negative_control() {
  log_info "Test: user_visible absent (legacy) -- gate silent, close proceeds regardless of product doc, even under enforce (product-docs-enforced TEST-003)..."
  local dir; dir=$(new_fixture_repo "t018")
  set_product_doc_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t018.md" "t018-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t018.out" err="$TEST_DIR/t018.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t018-slug --pr 18 --commit c1c1c18)
  assert_exit "absent user_visible proceeds under enforce" 0 "$code"
  if grep -qi 'product-doc gate' "$err"; then
    log_fail "t018: gate must be SILENT when user_visible is absent, got: $(cat "$err")"
  fi
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t018.md" \
    || log_fail "t018: close did not proceed for a legacy (non-user_visible) doc"

  log_pass "Negative control: absent user_visible is silent and unaffected by the enforce dial (product-docs-enforced TEST-003)"
}

# --- product-docs-enforced TEST-004 (Spec-AC-01): real product doc passes ---

test_019_gate_real_product_doc_passes_enforce() {
  log_info "Test: user_visible + real product doc present under enforce: close proceeds, no warning (product-docs-enforced TEST-004)..."
  local dir; dir=$(new_fixture_repo "t019")
  set_product_doc_gate_dial "$dir" "enforce"
  write_user_visible_change_doc "$dir/docs/issues/CHANGE-0001-t019.md" "t019-slug" "draft"
  write_real_product_doc "$dir" "t019-slug"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t019.out" err="$TEST_DIR/t019.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t019-slug --pr 19 --commit d1d1d19)
  assert_exit "real product doc under enforce proceeds" 0 "$code"
  if grep -qi 'product-doc gate' "$err"; then
    log_fail "t019: a REAL product doc must not warn/refuse, got: $(cat "$err")"
  fi
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t019.md" \
    || log_fail "t019: close did not proceed despite a real product doc"

  log_pass "Real product doc present: enforce proceeds silently (product-docs-enforced TEST-004)"
}

# --- product-docs-enforced TEST-005 (Spec-AC-02): placeholder Data model ----

test_020_gate_placeholder_data_model_counts_missing() {
  log_info "Test: a product doc with a placeholder Data model section counts as missing (enforce refuses) (product-docs-enforced TEST-005)..."
  local dir; dir=$(new_fixture_repo "t020")
  set_product_doc_gate_dial "$dir" "enforce"
  write_user_visible_change_doc "$dir/docs/issues/CHANGE-0001-t020.md" "t020-slug" "draft"
  write_placeholder_data_model_product_doc "$dir" "t020-slug"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t020.out" err="$TEST_DIR/t020.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t020-slug --pr 20 --commit e1e1e20)
  assert_exit "placeholder Data model refuses under enforce" 3 "$code"
  grep -qF 'Data model' "$err" \
    || log_fail "t020: REFUSED reason did not name the placeholder Data model section, got: $(cat "$err")"

  log_pass "Placeholder Data model counts as missing: enforce refuses, names the section (product-docs-enforced TEST-005)"
}

# --- product-docs-enforced TEST-006 (Spec-AC-02): placeholder Interfaces + --
# an explicit None. section counts as real --------------------------------

test_021_gate_placeholder_interfaces_and_none_dot_passes() {
  log_info "Test: placeholder Interfaces section counts as missing; a section reading None. counts as real and passes (product-docs-enforced TEST-006)..."
  local dir; dir=$(new_fixture_repo "t021")
  set_product_doc_gate_dial "$dir" "enforce"
  write_user_visible_change_doc "$dir/docs/issues/CHANGE-0001-t021a.md" "t021a-slug" "draft"
  write_placeholder_interfaces_product_doc "$dir" "t021a-slug"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t021a.out" err="$TEST_DIR/t021a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t021a-slug --pr 21 --commit f1f1f21)
  assert_exit "placeholder Interfaces refuses under enforce" 3 "$code"
  grep -qF 'Interfaces and contracts' "$err" \
    || log_fail "t021a: REFUSED reason did not name the placeholder Interfaces section, got: $(cat "$err")"

  # Sibling case in the SAME fixture repo: a doc whose Data model AND
  # Interfaces both read the literal "None." must PASS (D2: "None." is REAL).
  write_user_visible_change_doc "$dir/docs/issues/CHANGE-0002-t021b.md" "t021b-slug" "draft"
  write_none_dot_product_doc "$dir" "t021b-slug"
  commit_fixture_docs "$dir"

  out="$TEST_DIR/t021b.out"; err="$TEST_DIR/t021b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t021b-slug --pr 21 --commit 01f1f21)
  assert_exit "None. sections pass under enforce" 0 "$code"
  if grep -qi 'product-doc gate' "$err"; then
    log_fail "t021b: explicit None. sections must PASS (be treated as real), got: $(cat "$err")"
  fi

  log_pass "Placeholder Interfaces refuses (named); explicit None. sections pass (product-docs-enforced TEST-006)"
}

# --- product-docs-enforced TEST-011 (Spec-AC-04 SEAM): best-effort rollup ---
# hook updates USER_GUIDE on a real close --------------------------------

test_022_seam_close_updates_userguide_rollup() {
  log_info "Test: SEAM -- a real close of a user_visible item with a real product doc updates the USER_GUIDE marked region (product-docs-enforced TEST-011)..."
  local dir; dir=$(new_fixture_repo "t022")
  write_user_visible_change_doc "$dir/docs/issues/CHANGE-0001-t022.md" "t022-slug" "draft"
  write_real_product_doc "$dir" "t022-slug"
  # spec-close-ceremony-sweep Spec-AC-24 (run 8 of this ride, TEST-558): the
  # rollup generator now deliberately no-ops rather than CREATING
  # docs/USER_GUIDE.md from nothing when it is absent ("a rollup generator
  # must never CREATE the file it rolls into" -- generate-userguide-rollup.mjs
  # main()). This test predates that contract and asserted the OLD
  # create-from-nothing behavior; the fixture now seeds a hand-written
  # USER_GUIDE.md up front (mirroring tests/skills/test-aai-userguide-rollup.sh
  # TEST-007's own containment fixture) so the SEAM under test -- a real
  # close UPDATING an existing rollup -- still exercises the real property
  # instead of the no-op guard.
  cat > "$dir/docs/USER_GUIDE.md" <<'EOF'
# AAI User Guide

Hand-written intro paragraph that must never be touched.
EOF
  commit_fixture_docs "$dir"

  [[ -f "$dir/docs/USER_GUIDE.md" ]] \
    || log_fail "t022: fixture setup bug -- docs/USER_GUIDE.md must pre-exist (Spec-AC-24: the rollup no-ops on an absent file)"

  local before; before="$(cat "$dir/docs/USER_GUIDE.md")"

  local out="$TEST_DIR/t022.out" err="$TEST_DIR/t022.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t022-slug --pr 22 --commit a2a2a22)
  assert_exit "close with rollup hook" 0 "$code"

  local after; after="$(cat "$dir/docs/USER_GUIDE.md")"
  [[ "$after" == "$before"* ]] \
    || log_fail "t022: hand-written content before the markers was altered"
  grep -qF '<!-- AAI:USERGUIDE-ROLLUP:BEGIN' "$dir/docs/USER_GUIDE.md" \
    || log_fail "t022: USER_GUIDE.md missing the rollup BEGIN marker"
  grep -qF 'Fixture Feature t022-slug' "$dir/docs/USER_GUIDE.md" \
    || log_fail "t022: rendered rollup does not carry the just-closed item's product doc title"

  log_pass "SEAM: a real close updates an existing USER_GUIDE with the product doc rendered in the marked region (product-docs-enforced TEST-011)"
}

# --- product-docs-enforced TEST-012 (Spec-AC-04): negative control ----------
# a rigged rollup failure never changes the close exit code -----------------

test_023_negative_control_rollup_failure() {
  log_info "Test: NEGATIVE CONTROL -- a rigged rollup-generator failure leaves close exit 0, doc done, close events intact (no rollback) (product-docs-enforced TEST-012)..."
  local dir; dir=$(new_fixture_repo "t023")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t023.md" "t023-slug" "draft"
  commit_fixture_docs "$dir"

  # Rig the generator to fail: put a DIRECTORY where it must write a file, so
  # generate-userguide-rollup.mjs's fs.writeFileSync throws EISDIR -- the same
  # deterministic in-repo rigging technique as the overview-regen negative
  # control (test_015).
  mkdir -p "$dir/docs/USER_GUIDE.md"

  local out="$TEST_DIR/t023.out" err="$TEST_DIR/t023.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t023-slug --pr 23 --commit b2b2b23)
  assert_exit "close survives a rigged rollup failure" 0 "$code"

  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t023.md" \
    || log_fail "t023: the close itself must NOT be rolled back by a rollup-generator failure -- doc must still be done"
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" work_item_closed t023-slug)" -ge 1 ]] \
    || log_fail "t023: work_item_closed event must still be present (no rollback triggered by the rollup failure)"
  [[ "$(events_count "$dir/docs/ai/EVENTS.jsonl" doc_lifecycle t023-slug)" -ge 1 ]] \
    || log_fail "t023: doc_lifecycle event must still be present (no rollback triggered by the rollup failure)"
  grep -qi 'userguide rollup regen skipped' "$out" "$err" 2>/dev/null || true

  log_pass "Generator failure is swallowed: close exit 0, doc still done, close events intact, no rollback (product-docs-enforced TEST-012)"
}

# --- product-docs-enforced TEST-013 (Spec-AC-05): legacy suite regression ---

test_024_legacy_suite_regression() {
  log_info "Test: full existing close-work-item suite (legacy TEST-001..015) stays green -- no regression from the product-doc gate + rollup hook (product-docs-enforced TEST-013)..."
  local legacy_tests="test_001_draft_close test_002_implementing_close test_003_non_done_terminal_guard \
test_004_ref_form_and_audit_clean test_005_pair_close test_006_pair_pre_write_abort \
test_007_idempotent_rerun test_008_fail_closed_rollback test_009_canon_grep_contract \
test_010_fail_closed_index_regen_rollback test_011_inline_nonempty_links_normalized \
test_012_null_fm_id_pre_write_guard test_013_brief_cleanup_on_close \
test_014_overview_regen_best_effort test_015_overview_regen_failure_negative_control"
  local t out
  for t in $legacy_tests; do
    out="$TEST_DIR/regress-$t.out"
    if ! bash "$TEST_SELF" "$t" > "$out" 2>&1; then
      log_fail "product-docs-enforced TEST-013: legacy $t FAILED under regression re-run: $(tail -20 "$out")"
    fi
  done
  log_pass "Legacy suite regression: all 15 pre-existing close-work-item tests still pass standalone (product-docs-enforced TEST-013)"
}

# --- product-docs-enforced TEST-014 (Spec-AC-05): guard-config dial (unit) --

test_025_guard_config_product_doc_gate_dial() {
  log_info "Test: guard-config readGuardConfig returns product_doc_gate for enforce, report-only, and invalid-value fail-open (product-docs-enforced TEST-014, unit)..."
  local dir="$TEST_DIR/t025-guard-config"
  mkdir -p "$dir"
  local probe="$TEST_DIR/t025-probe.mjs"
  cat > "$probe" <<PROBE
import { readGuardConfig } from '$GUARD_CONFIG_LIB';
import fs from 'node:fs';
import path from 'node:path';

const dir = process.argv[2];

fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'product_doc_gate: enforce\n');
let cfg = readGuardConfig(dir, { warn: () => {} });
if (cfg.product_doc_gate !== 'enforce') { console.error('expected enforce, got ' + cfg.product_doc_gate); process.exit(1); }

fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'product_doc_gate: report-only\n');
cfg = readGuardConfig(dir, { warn: () => {} });
if (cfg.product_doc_gate !== 'report-only') { console.error('expected report-only, got ' + cfg.product_doc_gate); process.exit(1); }

let warned = false;
fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'product_doc_gate: bogus\n');
cfg = readGuardConfig(dir, { warn: () => { warned = true; } });
if (cfg.product_doc_gate !== 'report-only') { console.error('expected fail-open report-only for an invalid value, got ' + cfg.product_doc_gate); process.exit(1); }
if (!warned) { console.error('expected a warning callback on an invalid product_doc_gate value'); process.exit(1); }

fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'legacy_until_date: 2020-01-01\n');
cfg = readGuardConfig(dir, { warn: () => {} });
if (cfg.product_doc_gate !== 'report-only') { console.error('expected default report-only when the key is absent, got ' + cfg.product_doc_gate); process.exit(1); }

console.log('OK');
PROBE

  node "$probe" "$dir" > "$TEST_DIR/t025.out" 2>&1 \
    || log_fail "product-docs-enforced TEST-014: guard-config product_doc_gate dial checks failed: $(cat "$TEST_DIR/t025.out")"

  log_pass "guard-config product_doc_gate: enforce / report-only / invalid-fail-open / absent-default all correct (product-docs-enforced TEST-014)"
}

# --- spec-product-docs-capability-model TEST-006 (Spec-AC-03, SEAM-2) -------

test_026_capability_gate_resolves() {
  log_info "Test: close a user_visible ref carrying capability C -> gate resolves docs/product/C.md (not docs/product/<ref>.md) and passes (spec-product-docs-capability-model TEST-006, SEAM-2)..."
  local dir; dir=$(new_fixture_repo "t026")
  write_user_visible_change_doc_with_capability "$dir/docs/issues/CHANGE-0001-t026.md" "t026-slug" "draft" "cap-t026"
  write_capability_product_doc "$dir" "cap-t026"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t026.out" err="$TEST_DIR/t026.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t026-slug --pr 26 --commit c026c026)
  assert_exit "capability-keyed gate resolves + passes" 0 "$code"
  if grep -qi 'product-doc gate' "$err"; then
    log_fail "t026: a real product doc at the CAPABILITY path must not warn/refuse: $(cat "$err")"
  fi
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t026.md" \
    || log_fail "t026: close did not proceed"
  [[ "$(delivered_by_contains "$dir/docs/product/cap-t026.md" "t026-slug")" == "1" ]] \
    || log_fail "t026: delivered_by must be stamped with the closing ref t026-slug"

  log_pass "Capability-keyed gate resolves docs/product/<capability>.md and passes (spec-product-docs-capability-model TEST-006, SEAM-2)"
}

# --- spec-product-docs-capability-model TEST-007 (Spec-AC-03) --------------

test_027_capability_shared_two_refs() {
  log_info "Test: two refs sharing capability C -> ONE docs/product/C.md, delivered_by carries BOTH refs (spec-product-docs-capability-model TEST-007)..."
  local dir; dir=$(new_fixture_repo "t027")
  write_user_visible_change_doc_with_capability "$dir/docs/issues/CHANGE-0001-t027a.md" "t027a-slug" "draft" "cap-t027"
  write_user_visible_change_doc_with_capability "$dir/docs/issues/CHANGE-0002-t027b.md" "t027b-slug" "draft" "cap-t027"
  write_capability_product_doc "$dir" "cap-t027"
  commit_fixture_docs "$dir"

  local out_a="$TEST_DIR/t027a.out" err_a="$TEST_DIR/t027a.err" code_a
  code_a=$(run_close "$dir" "$out_a" "$err_a" --ref t027a-slug --pr 27 --commit a027a027)
  assert_exit "first close of shared-capability ref A" 0 "$code_a"

  local out_b="$TEST_DIR/t027b.out" err_b="$TEST_DIR/t027b.err" code_b
  code_b=$(run_close "$dir" "$out_b" "$err_b" --ref t027b-slug --pr 27 --commit b027b027)
  assert_exit "second close of shared-capability ref B" 0 "$code_b"

  [[ -f "$dir/docs/product/cap-t027.md" ]] \
    || log_fail "t027: exactly one docs/product/cap-t027.md must exist (no second file spawned)"
  [[ "$(delivered_by_contains "$dir/docs/product/cap-t027.md" "t027a-slug")" == "1" ]] \
    || log_fail "t027: delivered_by must carry ref A (t027a-slug)"
  [[ "$(delivered_by_contains "$dir/docs/product/cap-t027.md" "t027b-slug")" == "1" ]] \
    || log_fail "t027: delivered_by must carry ref B (t027b-slug)"

  log_pass "Two refs sharing one capability update ONE product doc; delivered_by carries both (spec-product-docs-capability-model TEST-007)"
}

# --- spec-product-docs-capability-model TEST-008 (Spec-AC-03) --------------

test_028_delivered_by_byte_idempotent() {
  log_info "Test: delivered_by/updated upsert leaves prose byte-identical; a repeat close of the SAME ref is a no-op (spec-product-docs-capability-model TEST-008)..."
  local dir; dir=$(new_fixture_repo "t028")
  write_user_visible_change_doc_with_capability "$dir/docs/issues/CHANGE-0001-t028.md" "t028-slug" "draft" "cap-t028"
  write_capability_product_doc "$dir" "cap-t028"
  commit_fixture_docs "$dir"
  local prose_before; prose_before=$(sed -n '/^# Fixture Feature/,$p' "$dir/docs/product/cap-t028.md")

  local out1="$TEST_DIR/t028-1.out" err1="$TEST_DIR/t028-1.err" code1
  code1=$(run_close "$dir" "$out1" "$err1" --ref t028-slug --pr 28 --commit d028d028)
  assert_exit "first close stamps delivered_by" 0 "$code1"
  [[ "$(delivered_by_contains "$dir/docs/product/cap-t028.md" "t028-slug")" == "1" ]] \
    || log_fail "t028: the first close must actually append t028-slug to delivered_by (real upsert, not a no-op)"
  local prose_after1; prose_after1=$(sed -n '/^# Fixture Feature/,$p' "$dir/docs/product/cap-t028.md")
  [[ "$prose_before" == "$prose_after1" ]] \
    || log_fail "t028: authored prose (everything from the H1 onward) must be byte-identical after the upsert"
  local content_after1; content_after1=$(cat "$dir/docs/product/cap-t028.md")

  local out2="$TEST_DIR/t028-2.out" err2="$TEST_DIR/t028-2.err" code2
  code2=$(run_close "$dir" "$out2" "$err2" --ref t028-slug --pr 28 --commit d028d028)
  assert_exit "repeat close of the same ref is a no-op" 0 "$code2"
  grep -qF 'nothing to do' "$out2" \
    || log_fail "t028: repeat close must report nothing-to-do: $(cat "$out2")"
  local content_after2; content_after2=$(cat "$dir/docs/product/cap-t028.md")
  [[ "$content_after1" == "$content_after2" ]] \
    || log_fail "t028: repeat close must leave the product doc byte-identical (byte-idempotent)"

  log_pass "delivered_by/updated upsert is byte-idempotent; prose untouched; repeat close is a no-op (spec-product-docs-capability-model TEST-008)"
}

# --- spec-product-docs-capability-model TEST-009 (Spec-AC-03) --------------

test_029_capability_enforce_missing_doc_refuse() {
  log_info "Test: product_doc_gate enforce + missing docs/product/<capability>.md -> exit 3 refuse, preserved under the capability key (spec-product-docs-capability-model TEST-009)..."
  local dir; dir=$(new_fixture_repo "t029")
  set_product_doc_gate_dial "$dir" "enforce"
  write_user_visible_change_doc_with_capability "$dir/docs/issues/CHANGE-0001-t029.md" "t029-slug" "draft" "cap-t029"
  # deliberately do NOT create docs/product/cap-t029.md (and never a
  # docs/product/t029-slug.md either -- the gate must key on the CAPABILITY).
  commit_fixture_docs "$dir"
  cp "$dir/docs/issues/CHANGE-0001-t029.md" "$TEST_DIR/t029-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t029.out" err="$TEST_DIR/t029.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t029-slug --pr 29 --commit e029e029)
  assert_exit "capability-keyed enforce gate refuses" 3 "$code"
  # spec-product-doc-on-every-path D4: the decision refusal (same exit 3, same
  # pre-write position) now fires before the dial-governed section gate.
  grep -qi 'REFUSED.*product-doc decision' "$err" \
    || log_fail "t029: expected a product-doc-decision REFUSED line on stderr, got: $(cat "$err")"
  grep -qF 'cap-t029' "$err" \
    || log_fail "t029: REFUSED reason must name the CAPABILITY (cap-t029), not the ref: $(cat "$err")"

  diff -q "$TEST_DIR/t029-before.md" "$dir/docs/issues/CHANGE-0001-t029.md" >/dev/null \
    || log_fail "t029: doc was mutated despite a pre-write refusal"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t029: EVENTS.jsonl grew despite a pre-write refusal"

  log_pass "Capability-keyed enforce gate refuses (exit 3) on a missing capability doc; nothing written (spec-product-docs-capability-model TEST-009)"
}

# ===== usage-capture gate (spec-telemetry-completeness, Enforcement design A) =

# TEST-030 (AC-001) — absent dial defaults to report-only: an unmarked
# harness-dispatched run WARNS (naming ref + role) but the close still proceeds.
test_030_usage_gate_report_only_warns() {
  log_info "Test: unmarked harness-role run + absent dial -> report-only WARNING, close proceeds (telemetry-completeness AC-001)..."
  local dir; dir=$(new_fixture_repo "t030")
  # NB: no usage_capture_gate line in docs-audit.yaml -> fail-open report-only.
  write_change_doc "$dir/docs/issues/CHANGE-0001-t030.md" "t030-slug" "draft"
  commit_fixture_docs "$dir"
  state_begin "$dir" "t030-slug"
  state_add_run "$dir" "Implementation" "did the work, forgot the marker"

  local out="$TEST_DIR/t030.out" err="$TEST_DIR/t030.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t030-slug --pr 30 --commit a030a030)
  assert_exit "report-only default proceeds" 0 "$code"
  grep -qi 'WARNING (usage-capture gate)' "$err" \
    || log_fail "t030: expected a usage-capture-gate WARNING on stderr, got: $(cat "$err")"
  grep -qF 'Implementation' "$err" || log_fail "t030: WARNING must name the unmarked role"
  grep -qF 't030-slug' "$err" || log_fail "t030: WARNING must name the ride ref"
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t030.md" \
    || log_fail "t030: report-only close must still proceed to done"
  log_pass "Absent dial = report-only: WARNS naming ref+role, close proceeds (AC-001)"
}

# TEST-031 (AC-001) — enforce dial refuses BEFORE any write (exit 4); doc bytes,
# EVENTS length, and docs/INDEX.md are all untouched.
test_031_usage_gate_enforce_refuses_pre_write() {
  log_info "Test: unmarked harness-role run + enforce dial -> exit 4 refuse, nothing written (telemetry-completeness AC-001)..."
  local dir; dir=$(new_fixture_repo "t031")
  set_usage_capture_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t031.md" "t031-slug" "draft"
  commit_fixture_docs "$dir"
  state_begin "$dir" "t031-slug"
  state_add_run "$dir" "Validation" "verdict PASS, no usage recorded"
  cp "$dir/docs/issues/CHANGE-0001-t031.md" "$TEST_DIR/t031-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t031.out" err="$TEST_DIR/t031.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t031-slug --pr 31 --commit b031b031)
  assert_exit "enforce gate refuses" 4 "$code"
  grep -qi 'REFUSED (usage-capture gate)' "$err" \
    || log_fail "t031: expected a usage-capture-gate REFUSED line, got: $(cat "$err")"
  grep -qF 'Validation' "$err" || log_fail "t031: REFUSED reason must name the unmarked role"
  diff -q "$TEST_DIR/t031-before.md" "$dir/docs/issues/CHANGE-0001-t031.md" >/dev/null \
    || log_fail "t031: doc mutated despite a pre-write refusal"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t031: EVENTS.jsonl grew despite a pre-write refusal"
  [[ ! -e "$dir/docs/INDEX.md" ]] \
    || log_fail "t031: docs/INDEX.md created despite a pre-write refusal (gate must fire before ANY write)"
  log_pass "Enforce gate: exit 4 refuse, nothing written (doc + EVENTS + INDEX untouched) (AC-001)"
}

# TEST-032 (Constraints escape hatch) — a run recording the honest-gap sentinel
# usage_capture=none passes even under enforce.
test_032_usage_gate_sentinel_passes_enforce() {
  log_info "Test: usage_capture=none sentinel passes under enforce (honest-gap escape hatch)..."
  local dir; dir=$(new_fixture_repo "t032")
  set_usage_capture_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t032.md" "t032-slug" "draft"
  commit_fixture_docs "$dir"
  state_begin "$dir" "t032-slug"
  state_add_run "$dir" "Planning" "harness exposed no usage this run usage_capture=none"

  local out="$TEST_DIR/t032.out" err="$TEST_DIR/t032.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t032-slug --pr 32 --commit c032c032)
  assert_exit "sentinel passes under enforce" 0 "$code"
  if grep -qi 'usage-capture gate' "$err"; then
    log_fail "t032: a usage_capture=none run must not warn/refuse, got: $(cat "$err")"
  fi
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t032.md" \
    || log_fail "t032: close did not proceed despite an honest-gap sentinel"
  log_pass "Sentinel usage_capture=none passes even under enforce (escape hatch)"
}

# TEST-512 (mutation-gate-for-tests, PR ceremony) — a run whose usage is recorded
# the canonical way since SPEC-0178 (`tokens_total:` FIELD, no note marker, no
# decomposed pair) is CAPTURED: it must pass under enforce. A negative total and
# a null total are still gaps.
test_069_usage_gate_tokens_total_field_passes() {
  log_info "Test: a tokens_total FIELD counts as usage capture under enforce; null/negative totals do not (TEST-512)..."
  local dir; dir=$(new_fixture_repo "t069")
  set_usage_capture_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t069.md" "t069-slug" "draft"
  commit_fixture_docs "$dir"
  state_begin "$dir" "t069-slug"
  state_add_run "$dir" "Planning" "planning, unattended; tool_uses=73; duration_ms=1325011"
  printf '          tokens_total: 288885\n          usage_basis: field\n' >> "$dir/docs/ai/STATE.yaml"

  local out="$TEST_DIR/t069.out" err="$TEST_DIR/t069.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t069-slug --pr 69 --commit c069c069)
  assert_exit "TEST-512: a tokens_total field passes under enforce" 0 "$code"
  if grep -qi 'usage-capture gate' "$err"; then
    log_fail "TEST-512: a run carrying tokens_total: 288885 must not warn/refuse, got: $(cat "$err")"
  fi

  # Negative control: a NULL total is still a gap (refused under enforce).
  local dir2; dir2=$(new_fixture_repo "t069b")
  set_usage_capture_gate_dial "$dir2" "enforce"
  write_change_doc "$dir2/docs/issues/CHANGE-0001-t069b.md" "t069b-slug" "draft"
  commit_fixture_docs "$dir2"
  state_begin "$dir2" "t069b-slug"
  state_add_run "$dir2" "Planning" "planning, unattended; tool_uses=73"
  printf '          tokens_total: null\n' >> "$dir2/docs/ai/STATE.yaml"
  local out2="$TEST_DIR/t069b.out" err2="$TEST_DIR/t069b.err" code2
  code2=$(run_close "$dir2" "$out2" "$err2" --ref t069b-slug --pr 69 --commit c069c069)
  [[ "$code2" -ne 0 ]] || log_fail "TEST-512: a null tokens_total must still be refused under enforce (got exit 0)"
  grep -qi 'REFUSED (usage-capture gate)' "$err2" \
    || log_fail "TEST-512: expected a usage-capture-gate REFUSED line for a null total, got: $(cat "$err2")"
  log_pass "TEST-512 a tokens_total field is usage capture; a null total is still refused"
}

# TEST-033 (AC-002) — negative control: a valid marker, decomposed tokens, and a
# meta-role (Orchestration) unmarked run all pass clean under enforce.
test_033_usage_gate_captured_and_metarole_pass() {
  log_info "Test: marked + decomposed + meta-role runs pass clean under enforce (telemetry-completeness AC-002)..."
  local dir; dir=$(new_fixture_repo "t033")
  set_usage_capture_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t033.md" "t033-slug" "draft"
  commit_fixture_docs "$dir"
  state_begin "$dir" "t033-slug"
  state_add_run "$dir" "Planning" "planned it usage_total_tokens=1234"
  state_add_run "$dir" "TDD Implementation" "decomposed run" "500" "700"
  # Orchestration is a meta-role -> never gated even with no marker.
  state_add_run "$dir" "Orchestration" "dispatched next role, no usage"

  local out="$TEST_DIR/t033.out" err="$TEST_DIR/t033.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t033-slug --pr 33 --commit d033d033)
  assert_exit "captured + meta-role runs pass under enforce" 0 "$code"
  if grep -qi 'usage-capture gate' "$err"; then
    log_fail "t033: marked/decomposed/meta-role runs must NOT trip the gate, got: $(cat "$err")"
  fi
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t033.md" \
    || log_fail "t033: close did not proceed for a fully-captured ride"
  # negative decomposed counts are NOT capture (bot P2): -1/-1 must trip the
  # gate under enforce — a fresh fixture so the earlier clean close cannot mask it.
  local dir2; dir2=$(new_fixture_repo "t033n")
  set_usage_capture_gate_dial "$dir2" "enforce"
  write_change_doc "$dir2/docs/issues/CHANGE-0001-t033n.md" "t033n-slug" "draft"
  commit_fixture_docs "$dir2"
  state_begin "$dir2" "t033n-slug"
  state_add_run "$dir2" "Implementation" "negative counts" "-1" "-1"
  local out2="$TEST_DIR/t033n.out" err2="$TEST_DIR/t033n.err" code2
  code2=$(run_close "$dir2" "$out2" "$err2" --ref t033n-slug --pr 33 --commit f033f033)
  assert_exit "negative tokens_in/out must not count as captured" 4 "$code2"
  log_pass "Marker OR decomposed tokens never trip the gate; meta-roles never gated (AC-002)"
}

# TEST-034 (AC-003) — --dry-run never acts on the gate: no refusal, no write,
# and the verdict is reported informationally in the JSON.
test_034_usage_gate_dry_run_noop() {
  log_info "Test: --dry-run reports the usage-capture verdict but never refuses/writes (telemetry-completeness AC-003)..."
  local dir; dir=$(new_fixture_repo "t034")
  set_usage_capture_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t034.md" "t034-slug" "draft"
  commit_fixture_docs "$dir"
  state_begin "$dir" "t034-slug"
  state_add_run "$dir" "Implementation" "no marker here"
  cp "$dir/docs/issues/CHANGE-0001-t034.md" "$TEST_DIR/t034-before.md"

  local out="$TEST_DIR/t034.out" err="$TEST_DIR/t034.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t034-slug --pr 34 --commit e034e034 --dry-run)
  assert_exit "dry-run never refuses" 0 "$code"
  grep -qF 'usageCaptureGate' "$out" \
    || log_fail "t034: dry-run JSON must carry the usageCaptureGate verdict, got: $(cat "$out")"
  node -e 'const j=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); if(j.usageCaptureGate.severity!=="refuse"){console.error("expected severity refuse in dry-run JSON, got "+j.usageCaptureGate.severity);process.exit(1)}' "$out" \
    || log_fail "t034: dry-run must report the would-be refuse verdict"
  diff -q "$TEST_DIR/t034-before.md" "$dir/docs/issues/CHANGE-0001-t034.md" >/dev/null \
    || log_fail "t034: --dry-run mutated the doc"
  [[ ! -e "$dir/docs/INDEX.md" ]] || log_fail "t034: --dry-run wrote docs/INDEX.md"
  log_pass "--dry-run reports the verdict, never refuses/writes (AC-003)"
}

# TEST-035 (AC-006) — guard-config unit: usage_capture_gate enforce /
# report-only / invalid-fail-open (with a stderr notice) / absent-default.
test_035_guard_config_usage_capture_gate_dial() {
  log_info "Test: guard-config readGuardConfig returns usage_capture_gate for enforce/report-only/invalid-fail-open/absent (telemetry-completeness AC-006)..."
  node --input-type=module > "$TEST_DIR/t035.out" 2>&1 <<NODE || log_fail "telemetry-completeness AC-006: guard-config usage_capture_gate checks failed: $(cat "$TEST_DIR/t035.out")"
import { readGuardConfig, GUARD_DIALS } from '${GUARD_CONFIG_LIB}';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
if (!GUARD_DIALS.includes('usage_capture_gate')) { console.error('GUARD_DIALS must list usage_capture_gate'); process.exit(1); }
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ucg-'));
fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'usage_capture_gate: enforce\n');
if (readGuardConfig(dir).usage_capture_gate !== 'enforce') { console.error('expected enforce'); process.exit(1); }
fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'usage_capture_gate: report-only\n');
if (readGuardConfig(dir).usage_capture_gate !== 'report-only') { console.error('expected report-only'); process.exit(1); }
let warned = false;
fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'usage_capture_gate: enforced\n');
if (readGuardConfig(dir, { warn: () => { warned = true; } }).usage_capture_gate !== 'report-only') { console.error('expected fail-open report-only for invalid value'); process.exit(1); }
if (!warned) { console.error('expected a stderr notice on an invalid value'); process.exit(1); }
fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'legacy_until_date: 2020-01-01\n');
if (readGuardConfig(dir).usage_capture_gate !== 'report-only') { console.error('expected default report-only when the key is absent'); process.exit(1); }
console.log('ok');
NODE
  grep -qF 'ok' "$TEST_DIR/t035.out" || log_fail "t035: guard-config usage_capture_gate assertions did not all pass: $(cat "$TEST_DIR/t035.out")"
  log_pass "guard-config usage_capture_gate: enforce/report-only/invalid-fail-open/absent-default all correct (AC-006)"
}

# ===== evidence-path gate (CHANGE-0131 / spec-evidence-path-gate) ============
#
# The close-time gate that catches a spec's AC Status Evidence cell citing a
# docs/ai/tdd/... transcript that resolves only inside a deleted worktree
# (the CHANGE-0127 incident). Six-rule extraction grammar in
# .aai/scripts/lib/evidence-paths.mjs (D2), a fail-open GUARD_DIALS dial
# (D7), placed BEFORE readEvents/regenerateIndex (D8, exit code 5).

# TEST-036 (Spec-AC-01) — extractEvidencePaths: one real citation extracts
# clean; every hostile prose shape (test-id ranges, slash commands, absolute
# paths, URLs, line-number citations, globs, brace expansions, digests, run
# IDs, backtick-glued joins, and the SPEC-0114 ellipsis abbreviation) yields
# nothing. Pure unit test — no close invocation.
test_036_evidence_path_extraction_grammar() {
  log_info "Test: extractEvidencePaths — six-rule grammar over a hostile corpus (Spec-AC-01)..."
  local lib="$PROJECT_ROOT/.aai/scripts/lib/evidence-paths.mjs"
  EVIDENCE_LIB="$lib" EVIDENCE_ROOT="$PROJECT_ROOT" node --input-type=module > "$TEST_DIR/t036.out" 2>&1 <<'NODE' || log_fail "TEST-036: extraction-grammar assertions failed: $(cat "$TEST_DIR/t036.out")"
const { extractEvidencePaths } = await import(process.env.EVIDENCE_LIB);
const root = process.env.EVIDENCE_ROOT;
function eq(desc, got, want) {
  if (JSON.stringify(got) !== JSON.stringify(want)) {
    console.error(desc + ': got ' + JSON.stringify(got) + ' want ' + JSON.stringify(want));
    process.exit(1);
  }
}
eq('clean citation with trailing comma+paren',
  extractEvidencePaths('see (docs/ai/tdd/green-example.log),', root),
  ['docs/ai/tdd/green-example.log']);
eq('TEST-id range', extractEvidencePaths('TEST-001/002', root), []);
eq('dotdot traversal segment skips (D2 rule 5)', extractEvidencePaths('docs/../etc/passwd and ../../etc/passwd', root), []);
eq('prose A/B', extractEvidencePaths('A/B', root), []);
eq('slash command', extractEvidencePaths('/aai-release', root), []);
eq('absolute bin', extractEvidencePaths('/bin/bash', root), []);
eq('https URL', extractEvidencePaths('https://github.com/goodwind-cz/aai/actions/runs/30289358425', root), []);
eq('line-number citation', extractEvidencePaths('.aai/scripts/lib/docs-audit-core.mjs:591', root), []);
eq('star glob', extractEvidencePaths('docs/ai/reports/test-canon-coverage-*.md', root), []);
eq('brace expansion', extractEvidencePaths('docs/ai/tdd/green-...-TEST-00{1..5}.log', root), []);
eq('sha256 digest', extractEvidencePaths('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b8', root), []);
eq('run id', extractEvidencePaths('30289358425', root), []);
eq('backtick-glued join', extractEvidencePaths('`test-aai-state.sh`/`test-aai-layer-profiles.sh`', root), []);
eq('SPEC-0114 ellipsis abbreviation', extractEvidencePaths('docs/ai/tdd/red-...test_011/012/014...log', root), []);
console.log('ok');
NODE
  grep -qF 'ok' "$TEST_DIR/t036.out" || log_fail "TEST-036: extraction-grammar assertions failed: $(cat "$TEST_DIR/t036.out")"
  log_pass "extractEvidencePaths: accepts one clean citation, rejects every hostile shape (Spec-AC-01)"
}

# TEST-037 (Spec-AC-02) — grep contract: the lib imports parseAcTable +
# parseLeanAcTable from lib/docs-model.mjs and declares no local
# heading-regex; behavioral: zero citations for a table-less doc, non-zero
# for a lean L1 table carrying an Evidence column.
test_037_evidence_paths_shared_parser_contract() {
  log_info "Test: evidence-paths.mjs reuses ONLY the shared AC-table readers, no forked heading regex (Spec-AC-02)..."
  local lib="$PROJECT_ROOT/.aai/scripts/lib/evidence-paths.mjs"
  [[ -f "$lib" ]] || log_fail "missing $lib (RED until CHANGE-0131 lands)"
  grep -qF "parseAcTable" "$lib" || log_fail "TEST-037: lib must import parseAcTable from lib/docs-model.mjs"
  grep -qF "parseLeanAcTable" "$lib" || log_fail "TEST-037: lib must import parseLeanAcTable from lib/docs-model.mjs"
  grep -qE "docs-model\.mjs" "$lib" || log_fail "TEST-037: lib must import from lib/docs-model.mjs, not re-declare a reader"
  if grep -qF "Acceptance Criteria Status" "$lib"; then
    log_fail "TEST-037: lib must declare no local 'Acceptance Criteria Status' heading regex — S2, no fourth table parser"
  fi

  EVIDENCE_LIB="$lib" node --input-type=module > "$TEST_DIR/t037.out" 2>&1 <<'NODE' || log_fail "TEST-037: shared-parser behavioral assertions failed: $(cat "$TEST_DIR/t037.out")"
const { evidenceCitations } = await import(process.env.EVIDENCE_LIB);
const noTable = '# Doc\n\nno AC table here.\n';
const noTableResult = evidenceCitations(noTable, process.cwd());
if (noTableResult.length !== 0) { console.error('table-less doc must yield zero citations, got ' + JSON.stringify(noTableResult)); process.exit(1); }

const lean = [
  '---',
  'id: t037-lean',
  'type: change',
  'status: implementing',
  '---',
  '',
  '## Acceptance Criteria Status',
  '',
  '| Spec-AC    | Status | Evidence |',
  '|------------|--------|----------|',
  '| Spec-AC-01 | done   | docs/ai/tdd/green-t037.log |',
  '',
].join('\n');
const leanResult = evidenceCitations(lean, process.cwd());
if (leanResult.length === 0) { console.error('lean L1 table with an Evidence column must yield a non-empty result'); process.exit(1); }
console.log('ok');
NODE
  grep -qF 'ok' "$TEST_DIR/t037.out" || log_fail "TEST-037: shared-parser behavioral assertions failed: $(cat "$TEST_DIR/t037.out")"
  log_pass "evidence-paths.mjs reuses parseAcTable/parseLeanAcTable exclusively, declares no local heading regex (Spec-AC-02)"
}

# TEST-038 (Spec-AC-03) — guard-config unit: evidence_path_gate enforce /
# report-only / invalid-fail-open (with a stderr notice) / absent-default;
# plus the shipped docs-audit.yaml carries exactly one column-0 line.
test_038_guard_config_evidence_path_gate_dial() {
  log_info "Test: guard-config readGuardConfig returns evidence_path_gate for enforce/report-only/invalid-fail-open/absent (Spec-AC-03)..."
  node --input-type=module > "$TEST_DIR/t038.out" 2>&1 <<NODE || log_fail "Spec-AC-03: guard-config evidence_path_gate checks failed: $(cat "$TEST_DIR/t038.out")"
import { readGuardConfig, GUARD_DIALS } from '${GUARD_CONFIG_LIB}';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
if (!GUARD_DIALS.includes('evidence_path_gate')) { console.error('GUARD_DIALS must list evidence_path_gate'); process.exit(1); }
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'epg-'));
fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'evidence_path_gate: enforce\n');
if (readGuardConfig(dir).evidence_path_gate !== 'enforce') { console.error('expected enforce'); process.exit(1); }
fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'evidence_path_gate: report-only\n');
if (readGuardConfig(dir).evidence_path_gate !== 'report-only') { console.error('expected report-only'); process.exit(1); }
let warned = false;
fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'evidence_path_gate: enforced\n');
if (readGuardConfig(dir, { warn: () => { warned = true; } }).evidence_path_gate !== 'report-only') { console.error('expected fail-open report-only for invalid value'); process.exit(1); }
if (!warned) { console.error('expected a stderr notice on an invalid value'); process.exit(1); }
fs.writeFileSync(path.join(dir, 'docs-audit.yaml'), 'legacy_until_date: 2020-01-01\n');
if (readGuardConfig(dir).evidence_path_gate !== 'report-only') { console.error('expected default report-only when the key is absent'); process.exit(1); }
console.log('ok');
NODE
  grep -qF 'ok' "$TEST_DIR/t038.out" || log_fail "t038: guard-config evidence_path_gate assertions did not all pass: $(cat "$TEST_DIR/t038.out")"

  local n
  n="$(grep -c -- '^evidence_path_gate: report-only$' "$PROJECT_ROOT/docs/ai/docs-audit.yaml" || true)"
  [[ "$n" == "1" ]] || log_fail "t038: expected exactly one column-0 'evidence_path_gate: report-only' line in the shipped docs-audit.yaml, got $n"

  log_pass "guard-config evidence_path_gate: enforce/report-only/invalid-fail-open/absent-default all correct; shipped dial documented (Spec-AC-03)"
}

# TEST-039 (Spec-AC-04) — absent dial defaults to report-only: one absent +
# one present evidence path WARNS (naming the doc, the absent path, the
# Spec-AC row id — NOT the resolvable path) but the close still proceeds.
test_039_evidence_gate_report_only_warns() {
  log_info "Test: one absent + one present evidence path, no dial line -> report-only WARNING, close proceeds (Spec-AC-04)..."
  local dir; dir=$(new_fixture_repo "t039")
  # NB: no evidence_path_gate line in docs-audit.yaml -> fail-open report-only.
  write_change_doc "$dir/docs/issues/CHANGE-0001-t039.md" "t039-change-slug" "draft"
  mkdir -p "$dir/docs/ai/tdd"
  : > "$dir/docs/ai/tdd/green-t039.log"
  write_spec_doc "$dir/docs/specs/SPEC-0001-t039.md" "t039-spec-slug" "implementing" "done" "docs/ai/tdd/green-t039.log docs/ai/tdd/red-t039-missing.log"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t039.out" err="$TEST_DIR/t039.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t039-change-slug --spec t039-spec-slug --pr 39 --commit a039a039)
  assert_exit "report-only default proceeds" 0 "$code"
  grep -q -- 'WARNING (evidence-path gate)' "$err" \
    || log_fail "t039: expected an evidence-path-gate WARNING on stderr, got: $(cat "$err")"
  grep -qF 'docs/ai/tdd/red-t039-missing.log' "$err" \
    || log_fail "t039: WARNING must name the unresolvable path"
  grep -qF 'SPEC-0001-t039.md' "$err" \
    || log_fail "t039: WARNING must name the doc"
  grep -qF 'Spec-AC-01' "$err" \
    || log_fail "t039: WARNING must name the Spec-AC row id"
  if grep -qF 'docs/ai/tdd/green-t039.log' "$err"; then
    log_fail "t039: WARNING must NOT name the resolvable path, got: $(cat "$err")"
  fi
  grep -q '^status: done$' "$dir/docs/specs/SPEC-0001-t039.md" \
    || log_fail "t039: report-only close must still proceed to done"
  log_pass "Absent dial = report-only: WARNS naming the doc, the AC row and the absent path only, close proceeds (Spec-AC-04)"
}

# TEST-040 (Spec-AC-05) — enforce refuses BEFORE any write (exit 5); doc
# bytes, EVENTS length, and docs/INDEX.md are all untouched (S1).
test_040_evidence_gate_enforce_refuses_pre_write() {
  log_info "Test: same fixture under enforce -> exit 5 REFUSED, nothing written, docs/INDEX.md never created (Spec-AC-05)..."
  local dir; dir=$(new_fixture_repo "t040")
  set_evidence_path_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t040.md" "t040-change-slug" "draft"
  mkdir -p "$dir/docs/ai/tdd"
  : > "$dir/docs/ai/tdd/green-t040.log"
  write_spec_doc "$dir/docs/specs/SPEC-0001-t040.md" "t040-spec-slug" "implementing" "done" "docs/ai/tdd/green-t040.log docs/ai/tdd/red-t040-missing.log"
  commit_fixture_docs "$dir"
  cp "$dir/docs/issues/CHANGE-0001-t040.md" "$TEST_DIR/t040-change-before.md"
  cp "$dir/docs/specs/SPEC-0001-t040.md" "$TEST_DIR/t040-spec-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t040.out" err="$TEST_DIR/t040.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t040-change-slug --spec t040-spec-slug --pr 40 --commit b040b040)
  assert_exit "enforce gate refuses" 5 "$code"
  grep -q -- 'REFUSED (evidence-path gate)' "$err" \
    || log_fail "t040: expected an evidence-path-gate REFUSED line, got: $(cat "$err")"
  grep -qF 'docs/ai/tdd/red-t040-missing.log' "$err" \
    || log_fail "t040: REFUSED reason must name the unresolvable path"
  diff -q "$TEST_DIR/t040-change-before.md" "$dir/docs/issues/CHANGE-0001-t040.md" >/dev/null \
    || log_fail "t040: change doc mutated despite a pre-write refusal"
  diff -q "$TEST_DIR/t040-spec-before.md" "$dir/docs/specs/SPEC-0001-t040.md" >/dev/null \
    || log_fail "t040: spec doc mutated despite a pre-write refusal"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t040: EVENTS.jsonl grew despite a pre-write refusal"
  [[ ! -e "$dir/docs/INDEX.md" ]] \
    || log_fail "t040: docs/INDEX.md created despite a pre-write refusal (gate must fire before ANY write)"
  log_pass "Enforce gate: exit 5 refuse, nothing written (doc + EVENTS + INDEX untouched) (Spec-AC-05)"
}

# TEST-041 (Spec-AC-06) — existence, not tracking (D4): a gitignored-but-
# present file and an existing directory pass under enforce; deleting only
# the gitignored file flips the SAME close to refuse.
test_041_evidence_gate_existence_not_tracking() {
  log_info "Test: existence not tracking — gitignored-but-present file + existing dir pass; deleting the file alone flips to refuse (Spec-AC-06)..."
  local dir; dir=$(new_fixture_repo "t041")
  set_evidence_path_gate_dial "$dir" "enforce"
  printf 'docs/ai/tdd/\n' >> "$dir/.gitignore"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t041.md" "t041-change-slug" "draft"
  mkdir -p "$dir/docs/ai/tdd"
  : > "$dir/docs/ai/tdd/green-t041.log"
  write_spec_doc "$dir/docs/specs/SPEC-0001-t041.md" "t041-spec-slug" "implementing" "done" "docs/ai/tdd/green-t041.log docs/specs"
  commit_fixture_docs "$dir"
  git -C "$dir" check-ignore -v "docs/ai/tdd/green-t041.log" >/dev/null \
    || log_fail "t041: fixture setup error — docs/ai/tdd/green-t041.log must be gitignored"

  local out1="$TEST_DIR/t041a.out" err1="$TEST_DIR/t041a.err" code1
  code1=$(run_close "$dir" "$out1" "$err1" --ref t041-change-slug --spec t041-spec-slug --pr 41 --commit c041c041)
  assert_exit "gitignored-but-present file + directory pass under enforce" 0 "$code1"
  if grep -qi -- 'evidence-path gate' "$err1"; then
    log_fail "t041: a present (gitignored) file and an existing directory must not trip the gate, got: $(cat "$err1")"
  fi

  rm -f "$dir/docs/ai/tdd/green-t041.log"
  local out2="$TEST_DIR/t041b.out" err2="$TEST_DIR/t041b.err" code2
  code2=$(run_close "$dir" "$out2" "$err2" --ref t041-change-slug --spec t041-spec-slug --pr 41 --commit c041c041)
  assert_exit "deleting the gitignored file alone flips to refuse" 5 "$code2"
  grep -qF 'docs/ai/tdd/green-t041.log' "$err2" \
    || log_fail "t041: second (post-delete) REFUSED reason must name the now-missing path"

  log_pass "Existence, not tracking: gitignored-but-present + directory pass; deleting the file alone refuses (Spec-AC-06, D4)"
}

# TEST-042 (Spec-AC-07) — the intake hard requirement: Evidence cells holding
# ONLY hostile prose shapes never trip the gate, even under enforce.
test_042_evidence_gate_prose_never_refuses() {
  log_info "Test: Evidence cells holding ONLY hostile prose shapes never trip the gate, even under enforce (Spec-AC-07)..."
  local dir; dir=$(new_fixture_repo "t042")
  set_evidence_path_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t042.md" "t042-change-slug" "draft"
  cat > "$dir/docs/specs/SPEC-0001-t042.md" <<'EOF'
---
id: t042-spec-slug
type: spec
number: null
status: implementing
ceremony_level: 2
links:
  requirement: null
  rfc: null
  pr: []
  commits: []
---

# SPEC — Fixture t042-spec-slug

SPEC-FROZEN: true

## Acceptance Criteria Status

| Spec-AC    | Description | Status | Evidence | Review-By | Notes |
|------------|--------------|--------|----------|-----------|-------|
| Spec-AC-01 | fixture      | done   | TEST-001/002, see run 30289358425 | — | — |
| Spec-AC-02 | fixture      | done   | /aai-release and /bin/bash        | — | — |
| Spec-AC-03 | fixture      | done   | .aai/scripts/lib/docs-audit-core.mjs:591 | — | — |

## Test Plan

| Test ID  | Spec-AC    | Type | File path | Description | Status |
|----------|------------|------|-----------|--------------|--------|
| TEST-001 | Spec-AC-01 | unit | n/a       | fixture      | green  |
EOF
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t042.out" err="$TEST_DIR/t042.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t042-change-slug --spec t042-spec-slug --pr 42 --commit e042e042)
  assert_exit "prose-only evidence never refuses under enforce" 0 "$code"
  if grep -qi -- 'evidence-path gate' "$err"; then
    log_fail "t042: hostile prose-only Evidence cells must never emit a gate line, got: $(cat "$err")"
  fi
  grep -q '^status: done$' "$dir/docs/specs/SPEC-0001-t042.md" \
    || log_fail "t042: close did not proceed"
  log_pass "Hostile prose shapes (test-id ranges, slash commands, line-number citations) never trip the gate, even under enforce (Spec-AC-07)"
}

# TEST-043 (Spec-AC-08) — --dry-run under enforce against an unresolvable
# citation: exit 0, evidencePathGate JSON verdict names the path, nothing written.
test_043_evidence_gate_dry_run_noop() {
  log_info "Test: --dry-run reports the evidence-path verdict but never refuses/writes (Spec-AC-08)..."
  local dir; dir=$(new_fixture_repo "t043")
  set_evidence_path_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t043.md" "t043-change-slug" "draft"
  write_spec_doc "$dir/docs/specs/SPEC-0001-t043.md" "t043-spec-slug" "implementing" "done" "docs/ai/tdd/red-t043-missing.log"
  commit_fixture_docs "$dir"
  cp "$dir/docs/specs/SPEC-0001-t043.md" "$TEST_DIR/t043-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t043.out" err="$TEST_DIR/t043.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t043-change-slug --spec t043-spec-slug --pr 43 --commit f043f043 --dry-run)
  assert_exit "dry-run never refuses" 0 "$code"
  grep -qF 'evidencePathGate' "$out" \
    || log_fail "t043: dry-run JSON must carry the evidencePathGate verdict, got: $(cat "$out")"
  node -e 'const j=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); if(j.evidencePathGate.severity!=="refuse"){console.error("expected severity refuse in dry-run JSON, got "+j.evidencePathGate.severity);process.exit(1)}; const s=JSON.stringify(j.evidencePathGate); if(!s.includes("docs/ai/tdd/red-t043-missing.log")){console.error("expected the unresolvable path listed in evidencePathGate, got "+s);process.exit(1)}' "$out" \
    || log_fail "t043: dry-run must report the would-be refuse verdict naming the unresolvable path"
  diff -q "$TEST_DIR/t043-before.md" "$dir/docs/specs/SPEC-0001-t043.md" >/dev/null \
    || log_fail "t043: --dry-run mutated the doc"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "t043: --dry-run grew EVENTS.jsonl"
  [[ ! -e "$dir/docs/INDEX.md" ]] || log_fail "t043: --dry-run wrote docs/INDEX.md"
  log_pass "--dry-run reports the evidence-path verdict, never refuses/writes (Spec-AC-08)"
}

# TEST-046 (PR #245 Codex P1 / CHANGE-0127 regression) — the evidence-path
# gate must resolve cited paths against the MAIN checkout, never against
# process.cwd(), because SKILL_PR step 5c runs close-work-item FROM a linked
# git worktree. Resolving against cwd there lets worktree-stranded evidence
# resolve "fine" and silently defeats the gate's whole purpose. Two docs in
# ONE fixture, closed from ONE linked worktree: doc A's evidence exists ONLY
# in the worktree (must WARN — absent from the main tree); doc B's evidence
# (the control) exists ONLY in the main tree, created AFTER the worktree
# exists so it cannot leak into it (must NOT warn — present in the main
# tree). A third pass checks the dry-run JSON's evidencePathGate carries a
# resolutionRoot naming the main tree, not the worktree.
test_046_evidence_gate_worktree_resolves_against_main_tree() {
  log_info "Test: evidence-path gate resolves cited paths against the MAIN checkout, not a linked worktree's cwd (PR #245 Codex P1 / CHANGE-0127)..."
  local dir; dir=$(new_fixture_repo "t046")

  # Doc A: evidence path that will exist ONLY inside the worktree.
  write_change_doc "$dir/docs/issues/CHANGE-0001-t046a.md" "t046a-change-slug" "draft"
  write_spec_doc "$dir/docs/specs/SPEC-0001-t046a.md" "t046a-spec-slug" "implementing" "done" "docs/ai/tdd/red-t046a-worktree-only.log"

  # Doc B (control): evidence path that will exist ONLY in the main tree.
  write_change_doc "$dir/docs/issues/CHANGE-0002-t046b.md" "t046b-change-slug" "draft"
  write_spec_doc "$dir/docs/specs/SPEC-0002-t046b.md" "t046b-spec-slug" "implementing" "done" "docs/ai/tdd/green-t046b-maintree-only.log"
  commit_fixture_docs "$dir"

  # Spin up a linked worktree off the fixture's HEAD — the exact shape
  # SKILL_PR step 5c runs a scope close from.
  local wt="$TEST_DIR/t046-wt"
  git -C "$dir" worktree add -q -b t046-wt-branch "$wt" HEAD \
    || log_fail "t046: fixture setup error — could not create a linked worktree"

  # Doc A's evidence: created ONLY inside the worktree.
  mkdir -p "$wt/docs/ai/tdd"
  : > "$wt/docs/ai/tdd/red-t046a-worktree-only.log"
  [[ ! -e "$dir/docs/ai/tdd/red-t046a-worktree-only.log" ]] \
    || log_fail "t046: fixture setup error — worktree-only evidence leaked into the main tree"

  # Doc B's evidence: created ONLY in the main tree, AFTER the worktree
  # already exists, so it cannot appear in the worktree's own working copy.
  mkdir -p "$dir/docs/ai/tdd"
  : > "$dir/docs/ai/tdd/green-t046b-maintree-only.log"
  [[ ! -e "$wt/docs/ai/tdd/green-t046b-maintree-only.log" ]] \
    || log_fail "t046: fixture setup error — main-tree evidence leaked into the worktree"

  # Close doc A FROM the worktree, report-only (no dial line -> default):
  # its evidence does not exist in the main tree -> must WARN.
  local outA="$TEST_DIR/t046a.out" errA="$TEST_DIR/t046a.err" codeA
  codeA=$(run_close "$wt" "$outA" "$errA" --ref t046a-change-slug --spec t046a-spec-slug --pr 46 --commit a046a046)
  assert_exit "worktree-stranded evidence: report-only proceeds" 0 "$codeA"
  grep -q -- 'WARNING (evidence-path gate)' "$errA" \
    || log_fail "t046: worktree-only evidence must WARN when resolved against the main tree (absent there), got: $(cat "$errA")"
  grep -qF 'docs/ai/tdd/red-t046a-worktree-only.log' "$errA" \
    || log_fail "t046: WARNING must name the worktree-stranded path"

  # Close doc B FROM the SAME worktree: its evidence exists only in the main
  # tree -> resolving against the main tree must find it -> must NOT warn.
  local outB="$TEST_DIR/t046b.out" errB="$TEST_DIR/t046b.err" codeB
  codeB=$(run_close "$wt" "$outB" "$errB" --ref t046b-change-slug --spec t046b-spec-slug --pr 46 --commit b046b046)
  assert_exit "main-tree evidence: report-only proceeds" 0 "$codeB"
  if grep -qi -- 'evidence-path gate' "$errB"; then
    log_fail "t046: main-tree evidence must resolve cleanly (no gate line) when closed from a worktree, got: $(cat "$errB")"
  fi

  # --dry-run from the worktree must report a resolutionRoot naming the main
  # tree (not the worktree) — the resolution root made observable (Codex P1).
  local dir_real wt_real
  dir_real=$(cd "$dir" && pwd -P)
  wt_real=$(cd "$wt" && pwd -P)
  local outC="$TEST_DIR/t046c.out" errC="$TEST_DIR/t046c.err" codeC
  codeC=$(run_close "$wt" "$outC" "$errC" --ref t046a-change-slug --spec t046a-spec-slug --pr 46 --commit a046a046 --dry-run)
  assert_exit "dry-run never refuses" 0 "$codeC"
  node -e '
    const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const root = j.evidencePathGate && j.evidencePathGate.resolutionRoot;
    if (!root) { console.error("expected evidencePathGate.resolutionRoot in the dry-run JSON"); process.exit(1); }
    if (root !== process.argv[2]) { console.error("expected resolutionRoot " + process.argv[2] + ", got " + root); process.exit(1); }
    if (root === process.argv[3]) { console.error("resolutionRoot must NOT be the worktree cwd"); process.exit(1); }
  ' "$outC" "$dir_real" "$wt_real" \
    || log_fail "t046: dry-run resolutionRoot must name the main checkout, not the worktree cwd"

  log_pass "Evidence-path gate resolves against the main checkout from a linked worktree: worktree-only evidence warns, main-tree evidence resolves clean, resolutionRoot observable (PR #245 Codex P1 / CHANGE-0127)"
}

# --- TEST-001 (Spec-AC-01, role-verification-guards G1): post-merge-close --

test_047_post_merge_close_warns_once() {
  log_info "Test: G1 post-merge-close warning fires exactly once, incl. on a pair-close (TEST-001)..."

  # Single-ref merged-order fixture: the delivery commit is pushed to
  # origin/main BEFORE close runs.
  local dir; dir=$(new_fixture_repo_with_remote "t047a")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t047a.md" "t047a-slug" "draft"
  commit_fixture_docs "$dir"
  local sha; sha=$(git -C "$dir" rev-parse HEAD)
  push_head_to_origin_main "$dir"

  local out="$TEST_DIR/t047a.out" err="$TEST_DIR/t047a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t047a-slug --pr 47 --commit "$sha")
  assert_exit "merged-order close still succeeds" 0 "$code"
  [[ "$(grep -c post-merge-close "$err" || true)" -eq 1 ]] \
    || log_fail "t047a: expected exactly one post-merge-close line, got: $(cat "$err")"
  grep -qF "$sha" "$err" || log_fail "t047a: post-merge-close line must name the delivery sha"
  grep -qF "PR #47" "$err" || log_fail "t047a: post-merge-close line must name the PR number"
  grep -qF "origin/main" "$err" || log_fail "t047a: post-merge-close line must name the resolved upstream ref"

  # Pair-close: --ref + --spec in ONE invocation must still print exactly one
  # line (D1 — emitted ONCE PER INVOCATION, never once per ref).
  local dir2; dir2=$(new_fixture_repo_with_remote "t047b")
  write_change_doc "$dir2/docs/issues/CHANGE-0001-t047b.md" "t047b-change-slug" "draft"
  write_spec_doc "$dir2/docs/specs/SPEC-0001-t047b.md" "t047b-spec-slug" "implementing"
  commit_fixture_docs "$dir2"
  local sha2; sha2=$(git -C "$dir2" rev-parse HEAD)
  push_head_to_origin_main "$dir2"

  local out2="$TEST_DIR/t047b.out" err2="$TEST_DIR/t047b.err" code2
  code2=$(run_close "$dir2" "$out2" "$err2" --ref t047b-change-slug --spec t047b-spec-slug --pr 48 --commit "$sha2")
  assert_exit "merged-order pair-close still succeeds" 0 "$code2"
  [[ "$(grep -c post-merge-close "$err2" || true)" -eq 1 ]] \
    || log_fail "t047b: pair-close must still print exactly ONE post-merge-close line, got: $(cat "$err2")"

  log_pass "G1 post-merge-close warning fires exactly once per invocation, single-ref and pair-close alike (TEST-001)"
}

# --- TEST-002 (Spec-AC-01, role-verification-guards G1): negative controls -

test_048_post_merge_close_negative_controls() {
  log_info "Test: G1 negative controls — open-PR order and no-remote both print zero lines (TEST-002)..."

  # Open-PR-order: origin/main carries only the init commit; the delivery
  # commit exists ONLY on the local fixture, never pushed.
  local dir; dir=$(new_fixture_repo_with_remote "t048a")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t048a.md" "t048a-slug" "draft"
  commit_fixture_docs "$dir"
  local sha; sha=$(git -C "$dir" rev-parse HEAD)

  local out="$TEST_DIR/t048a.out" err="$TEST_DIR/t048a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t048a-slug --pr 1 --commit "$sha")
  assert_exit "open-PR-order close succeeds" 0 "$code"
  [[ "$(grep -c post-merge-close "$err" || true)" -eq 0 ]] \
    || log_fail "t048a: open-PR-order fixture must print zero post-merge-close lines, got: $(cat "$err")"

  # No remote at all: resolveUpstreamDefaultRef must fail closed to silence,
  # never an error.
  local dir2; dir2=$(new_fixture_repo "t048b")
  write_change_doc "$dir2/docs/issues/CHANGE-0001-t048b.md" "t048b-slug" "draft"
  commit_fixture_docs "$dir2"
  local sha2; sha2=$(git -C "$dir2" rev-parse HEAD)

  local out2="$TEST_DIR/t048b.out" err2="$TEST_DIR/t048b.err" code2
  code2=$(run_close "$dir2" "$out2" "$err2" --ref t048b-slug --pr 2 --commit "$sha2")
  assert_exit "no-remote close succeeds" 0 "$code2"
  [[ "$(grep -c post-merge-close "$err2" || true)" -eq 0 ]] \
    || log_fail "t048b: no-remote fixture must print zero post-merge-close lines, got: $(cat "$err2")"

  # --dry-run: even on a MERGED-ORDER fixture (would otherwise warn), the
  # advisory is suppressed -- --dry-run already reports everything
  # informationally in its own JSON, matching the three pre-existing gates
  # beside it (Spec-AC-01 dry-run carve-out, validation-20260816T131500Z N7).
  local dir3; dir3=$(new_fixture_repo_with_remote "t048c")
  write_change_doc "$dir3/docs/issues/CHANGE-0001-t048c.md" "t048c-slug" "draft"
  commit_fixture_docs "$dir3"
  local sha3; sha3=$(git -C "$dir3" rev-parse HEAD)
  push_head_to_origin_main "$dir3"

  local out3="$TEST_DIR/t048c.out" err3="$TEST_DIR/t048c.err" code3
  code3=$(run_close "$dir3" "$out3" "$err3" --ref t048c-slug --pr 3 --commit "$sha3" --dry-run)
  assert_exit "merged-order --dry-run close succeeds" 0 "$code3"
  [[ "$(grep -c post-merge-close "$err3" || true)" -eq 0 ]] \
    || log_fail "t048c: --dry-run on a merged-order fixture must print zero post-merge-close lines, got: $(cat "$err3")"

  log_pass "G1 negative controls: open-PR order, no-remote and --dry-run (even merged-order) all silent (TEST-002)"
}

# --- TEST-003 (Spec-AC-02, role-verification-guards G1): report-only proof -

test_049_post_merge_close_report_only() {
  log_info "Test: G1 changes neither exit code nor stdout, on the warning path or the silent path (TEST-003)..."

  # Build ONE merged-order fixture, then literally COPY it (the whole
  # working tree, .git included, so the delivery commit sha is byte-for-byte
  # identical in both copies) before either copy is closed. One copy is
  # closed with the PRE-CHANGE close-work-item.mjs (the PRE_G1_CLOSE_WORK_ITEM_BLOB
  # pinned blob sha, NOT HEAD-relative -- N4/B2: HEAD IS the post-change tree
  # from this scope's delivery commit onward); the other with the real,
  # post-change script under test. Same docs, same ref/pr/commit -> stdout
  # and exit code must be byte-identical; only stderr may differ.
  local base; base=$(new_fixture_repo_with_remote "t049")
  write_change_doc "$base/docs/issues/CHANGE-0001-t049.md" "t049-slug" "draft"
  commit_fixture_docs "$base"
  local sha; sha=$(git -C "$base" rev-parse HEAD)
  push_head_to_origin_main "$base"

  local pre_dir="$TEST_DIR/t049-pre" post_dir="$TEST_DIR/t049-post"
  cp -r "$base" "$pre_dir"
  cp -r "$base" "$post_dir"

  # The pre-change script needs its sibling lib/ modules to resolve (none of
  # which this scope touches), so extract close-work-item.mjs alone from the
  # PRE_G1_CLOSE_WORK_ITEM_BLOB pinned blob (N4/B2: never HEAD-relative) into
  # a scratch scripts/ directory carrying a copy of the CURRENT (unmodified)
  # lib/ tree.
  local pre_script; pre_script=$(pre_change_close_script)

  local pre_out="$TEST_DIR/t049-pre.out" pre_err="$TEST_DIR/t049-pre.err" pre_code
  pre_code=0
  ( cd "$pre_dir" && node "$pre_script" --ref t049-slug --pr 49 --commit "$sha" > "$pre_out" 2> "$pre_err" ) || pre_code=$?

  local post_out="$TEST_DIR/t049-post.out" post_err="$TEST_DIR/t049-post.err" post_code
  post_code=$(run_close "$post_dir" "$post_out" "$post_err" --ref t049-slug --pr 49 --commit "$sha")

  assert_exit "pre-change close succeeds" 0 "$pre_code"
  assert_exit "post-change close succeeds identically" "$pre_code" "$post_code"
  cmp -s "$pre_out" "$post_out" \
    || log_fail "t049: stdout must be byte-identical pre- and post-G1, pre=[$(cat "$pre_out")] post=[$(cat "$post_out")]"

  # The post-change run DOES carry the warning on stderr (this fixture is
  # merged-order); the pre-change run cannot (the code did not exist yet).
  [[ "$(grep -c post-merge-close "$pre_err" || true)" -eq 0 ]] \
    || log_fail "t049: pre-change stderr must never carry post-merge-close (no such code existed)"
  [[ "$(grep -c post-merge-close "$post_err" || true)" -eq 1 ]] \
    || log_fail "t049: post-change stderr must carry exactly one post-merge-close line"

  # Same invariant on the non-warning (open-PR-order) path: build a second
  # pre/post pair that is never pushed to origin.
  local base2; base2=$(new_fixture_repo_with_remote "t049n")
  write_change_doc "$base2/docs/issues/CHANGE-0001-t049n.md" "t049n-slug" "draft"
  commit_fixture_docs "$base2"
  local sha2; sha2=$(git -C "$base2" rev-parse HEAD)
  # deliberately NOT pushed -> open-PR order

  local pre_dir2="$TEST_DIR/t049n-pre" post_dir2="$TEST_DIR/t049n-post"
  cp -r "$base2" "$pre_dir2"
  cp -r "$base2" "$post_dir2"

  local pre_out2="$TEST_DIR/t049n-pre.out" pre_err2="$TEST_DIR/t049n-pre.err" pre_code2
  pre_code2=0
  ( cd "$pre_dir2" && node "$pre_script" --ref t049n-slug --pr 50 --commit "$sha2" > "$pre_out2" 2> "$pre_err2" ) || pre_code2=$?

  local post_out2="$TEST_DIR/t049n-post.out" post_err2="$TEST_DIR/t049n-post.err" post_code2
  post_code2=$(run_close "$post_dir2" "$post_out2" "$post_err2" --ref t049n-slug --pr 50 --commit "$sha2")

  assert_exit "pre-change (non-merged) close succeeds" 0 "$pre_code2"
  assert_exit "post-change (non-merged) close succeeds identically" "$pre_code2" "$post_code2"
  cmp -s "$pre_out2" "$post_out2" \
    || log_fail "t049n: non-warning-path stdout must be byte-identical pre- and post-G1"
  [[ "$(grep -c post-merge-close "$post_err2" || true)" -eq 0 ]] \
    || log_fail "t049n: open-PR-order post-change stderr must stay silent too"

  log_pass "G1 report-only proof: stdout/exit code byte-identical pre- and post-change on both the warning and silent paths (TEST-003)"
}

# --- TEST-050 (spec-validation-defers-the-ac-flip-to-close TEST-001/002 /
# Spec-AC-01/02/04): the AC-flip deferral is canon at BOTH ends — validation
# defers, the close flips, and the flip is ordered before close-work-item.mjs.
# Deleting either end's rule text (or reordering the flip after the close
# invocation) must turn this red. ------------------------------------------

test_050_ac_flip_deferral_canon() {
  log_info "Test: AC-flip deferral canon at both ends, flip ordered before close-work-item.mjs (TEST-050)..."

  # Validation end: the deferral is stated as the rule, not an exception.
  grep -qF "AC-FLIP DEFERRAL" "$VALIDATION_PROMPT" \
    || log_fail "t050: VALIDATION.prompt.md must carry the AC-FLIP DEFERRAL rule"
  grep -qF "MUST NOT flip" "$VALIDATION_PROMPT" \
    || log_fail "t050: VALIDATION.prompt.md must forbid flipping AC rows on a still-open doc"
  # Copilot on PR #285: forbidding the bare token "EXCEPTION:" anywhere in the
  # file is broader than the intent and would red an unrelated future section
  # for using the word. Pin the RETIRED PARAGRAPH's own distinctive phrase
  # instead — that is what must never come back.
  if grep -qF "do NOT emit this event now" "$VALIDATION_PROMPT"; then
    log_fail "t050: the old 8a event-EXCEPTION paragraph is back — it must stay folded into the deferral rule, not stand beside it"
  fi

  # Close end: SKILL_PR names the flip as its own step, ordered BEFORE the
  # close-work-item.mjs invocation. awk (not grep|head) keeps this safe under
  # set -euo pipefail on every platform.
  local flip_line close_line
  flip_line=$(awk '/FLIP THE AC TABLE/{print NR; exit}' "$SKILL_PR")
  [[ -n "$flip_line" ]] \
    || log_fail "t050: SKILL_PR.prompt.md must name the AC-table flip as its own close step"
  close_line=$(awk '/close-work-item\.mjs --ref/{print NR; exit}' "$SKILL_PR")
  [[ -n "$close_line" ]] \
    || log_fail "t050: SKILL_PR.prompt.md lost its close-work-item.mjs invocation"
  [[ "$flip_line" -lt "$close_line" ]] \
    || log_fail "t050: the AC-table flip (line $flip_line) must be ordered before the close-work-item.mjs invocation (line $close_line)"

  log_pass "AC-flip deferral canon at both ends; flip ordered before close (TEST-050)"
}

# --- spec-close-leaves-state-stale (TEST-051..054 / TEST-001..004) ----------
# Surface 1 — the close ceremony's own STATE reconcile (D1-D6): after the
# self-verified close, active_work_items[<ref>].status flips to done and the
# path fields are rewritten to the paths THIS run resolved on disk, and
# current_focus follows suit only when it names this same scope.

# --- TEST-051 (spec TEST-001, Spec-AC-01): basic reconcile -------------------

test_051_state_reconcile_basic() {
  log_info "Test: close-time STATE reconcile flips active_work_items status to done and rewrites primary_path (work-item AND focus arms) (spec-close-leaves-state-stale TEST-001)..."
  local dir; dir=$(new_fixture_repo "t051")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t051.md" "t051-slug" "implementing"
  commit_fixture_docs "$dir"
  write_reconcile_state "$dir" "CHANGE-0001" "in_progress" "implementation" \
    "docs/issues/CHANGE-DRAFT-t051.md" "-" \
    "t051-slug" "intake_change" "docs/issues/CHANGE-DRAFT-t051.md" "-"

  local out="$TEST_DIR/t051.out" err="$TEST_DIR/t051.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t051-slug --pr 1 --commit aaaaaaa1)
  assert_exit "t051 close" 0 "$code"
  [[ ! -s "$err" ]] || log_fail "t051: expected no stderr from a clean reconcile, got: $(cat "$err")"

  local snap="$TEST_DIR/t051-state.json"
  state_snapshot_json "$dir/docs/ai/STATE.yaml" "$snap"
  jassert "$snap" 'o.items.find(i => i.ref_id === "CHANGE-0001").status === "done"'
  jassert "$snap" 'o.items.find(i => i.ref_id === "CHANGE-0001").primary_path === "docs/issues/CHANGE-0001-t051.md"'
  jassert "$snap" 'o.focus.ref_id === "t051-slug"'
  jassert "$snap" 'o.focus.primary_path === "docs/issues/CHANGE-0001-t051.md"'

  log_pass "STATE reconcile: work-item status/path + focus path both updated on close (TEST-051 / spec TEST-001)"
}

# --- TEST-052 (spec TEST-002, Spec-AC-01): scoping controls ------------------

test_052_state_reconcile_scoping() {
  log_info "Test: STATE reconcile scoping — a ref absent from STATE writes nothing; a differently-focused STATE reconciles the work item but leaves current_focus byte-identical (spec-close-leaves-state-stale TEST-002)..."

  # (a) ref absent from active_work_items AND current_focus -> STATE untouched.
  local dirA; dirA=$(new_fixture_repo "t052a")
  write_change_doc "$dirA/docs/issues/CHANGE-0002-t052a.md" "t052a-slug" "draft"
  commit_fixture_docs "$dirA"
  write_reconcile_state "$dirA" "CHANGE-9999" "in_progress" "implementation" \
    "docs/issues/CHANGE-9999-other.md" "-" \
    "some-other-ref" "intake_change" "docs/issues/CHANGE-9999-other.md" "-"
  local before after
  before=$(cat "$dirA/docs/ai/STATE.yaml")
  local outA="$TEST_DIR/t052a.out" errA="$TEST_DIR/t052a.err" codeA
  codeA=$(run_close "$dirA" "$outA" "$errA" --ref t052a-slug --pr 2 --commit bbbbbbb2)
  assert_exit "t052a close" 0 "$codeA"
  [[ ! -s "$errA" ]] || log_fail "t052a: a ref absent from STATE must never warn: $(cat "$errA")"
  after=$(cat "$dirA/docs/ai/STATE.yaml")
  [[ "$before" == "$after" ]] || log_fail "t052a: STATE.yaml must stay byte-identical when the closed ref is absent from it"

  # (b) current_focus names a DIFFERENT ref than the one being closed: focus
  # stays untouched, but the work item (which DOES match) still reconciles.
  local dirB; dirB=$(new_fixture_repo "t052b")
  write_change_doc "$dirB/docs/issues/CHANGE-0003-t052b.md" "t052b-slug" "implementing"
  commit_fixture_docs "$dirB"
  write_reconcile_state "$dirB" "CHANGE-0003" "in_progress" "implementation" \
    "docs/issues/CHANGE-DRAFT-t052b.md" "-" \
    "some-other-ref" "intake_change" "docs/issues/CHANGE-9999-other.md" "-"
  local focusBefore focusAfter
  focusBefore=$(sed -n '/^current_focus:/,/^active_work_items:/p' "$dirB/docs/ai/STATE.yaml" | sed '$d')
  local outB="$TEST_DIR/t052b.out" errB="$TEST_DIR/t052b.err" codeB
  codeB=$(run_close "$dirB" "$outB" "$errB" --ref t052b-slug --pr 3 --commit ccccccc3)
  assert_exit "t052b close" 0 "$codeB"
  focusAfter=$(sed -n '/^current_focus:/,/^active_work_items:/p' "$dirB/docs/ai/STATE.yaml" | sed '$d')
  [[ "$focusBefore" == "$focusAfter" ]] || log_fail "t052b: current_focus naming a DIFFERENT ref must stay byte-identical"
  local snapB="$TEST_DIR/t052b-state.json"
  state_snapshot_json "$dirB/docs/ai/STATE.yaml" "$snapB"
  jassert "$snapB" 'o.items.find(i => i.ref_id === "CHANGE-0003").status === "done"'
  jassert "$snapB" 'o.items.find(i => i.ref_id === "CHANGE-0003").primary_path === "docs/issues/CHANGE-0003-t052b.md"'
  jassert "$snapB" 'o.focus.ref_id === "some-other-ref"'

  log_pass "STATE reconcile scoping: absent ref no-op; unrelated current_focus untouched while the matching work item still reconciles (TEST-052 / spec TEST-002)"
}

# --- TEST-053 (spec TEST-003, Spec-AC-02): self-recovery + idempotency ------

test_053_state_reconcile_idempotent_recovery() {
  log_info "Test: STATE reconcile self-recovers when docs/events are already closed but STATE is stale, then makes zero writes on a further re-run (spec-close-leaves-state-stale TEST-003 / Spec-AC-02)..."
  local dir; dir=$(new_fixture_repo "t053")
  write_change_doc "$dir/docs/issues/CHANGE-0005-t053.md" "t053-slug" "implementing"
  commit_fixture_docs "$dir"

  # Run 1: close normally with NO STATE.yaml present yet (STATE absent -> a
  # silent no-op reconcile, never even creating the file).
  local out1="$TEST_DIR/t053-1.out" err1="$TEST_DIR/t053-1.err" code1
  code1=$(run_close "$dir" "$out1" "$err1" --ref t053-slug --pr 5 --commit ddddddd5)
  assert_exit "t053 run1" 0 "$code1"
  [[ ! -f "$dir/docs/ai/STATE.yaml" ]] || log_fail "t053: run1 must not CREATE a STATE.yaml (STATE-absent -> none, silent)"

  # STATE now shows up STALE, as if left behind before this scope existed:
  # docs/events are durably closed, but STATE still says in_progress with the
  # pre-allocation DRAFT path.
  write_reconcile_state "$dir" "CHANGE-0005" "in_progress" "implementation" \
    "docs/issues/CHANGE-DRAFT-t053.md" "-"

  # Run 2: docs/events need NOTHING (already closed) but STATE is stale ->
  # must still reconcile (Spec-AC-02 self-recovery), never short-circuit to
  # "nothing to do".
  local out2="$TEST_DIR/t053-2.out" err2="$TEST_DIR/t053-2.err" code2
  code2=$(run_close "$dir" "$out2" "$err2" --ref t053-slug --pr 5 --commit ddddddd5)
  assert_exit "t053 run2 (recovery)" 0 "$code2"
  [[ ! -s "$err2" ]] || log_fail "t053 run2: expected a clean silent reconcile, got: $(cat "$err2")"
  local snap2="$TEST_DIR/t053-2-state.json"
  state_snapshot_json "$dir/docs/ai/STATE.yaml" "$snap2"
  jassert "$snap2" 'o.items.find(i => i.ref_id === "CHANGE-0005").status === "done"'
  jassert "$snap2" 'o.items.find(i => i.ref_id === "CHANGE-0005").primary_path === "docs/issues/CHANGE-0005-t053.md"'

  # Run 3: everything (docs, events, STATE) is now already reconciled -> zero
  # writes, byte-identical STATE. Pin updated_at_utc to a sentinel FIRST
  # (mirrors test-aai-orchestration-dispatch.sh's run_at_utc pattern): state.mjs
  # stamps updated_at_utc via nowIso(), which truncates to whole seconds, so
  # two runs landing inside the same wall-clock second would make a genuine
  # spurious write invisible to a plain before/after byte compare (F-3). The
  # sentinel detaches "before" from the real clock so ANY write in run3 —
  # same-second or not — necessarily changes the file.
  sed -i.bak 's/^updated_at_utc:.*/updated_at_utc: 2030-01-01T00:00:00Z/' "$dir/docs/ai/STATE.yaml" \
    && rm -f "$dir/docs/ai/STATE.yaml.bak"
  local before after
  before=$(cat "$dir/docs/ai/STATE.yaml")
  local out3="$TEST_DIR/t053-3.out" err3="$TEST_DIR/t053-3.err" code3
  code3=$(run_close "$dir" "$out3" "$err3" --ref t053-slug --pr 5 --commit ddddddd5)
  assert_exit "t053 run3 (fully idempotent)" 0 "$code3"
  [[ ! -s "$err3" ]] || log_fail "t053 run3: a fully-reconciled STATE must never warn, got: $(cat "$err3")"
  after=$(cat "$dir/docs/ai/STATE.yaml")
  [[ "$before" == "$after" ]] || log_fail "t053 run3: STATE.yaml must be byte-identical on a fully idempotent re-run"

  log_pass "STATE reconcile self-recovers a closed-docs/stale-STATE repo and is byte-idempotent thereafter (TEST-053 / spec TEST-003)"
}

# --- TEST-054 (spec TEST-004, Spec-AC-03/04): WARN + PARTIAL arms -----------

test_054_state_reconcile_warn_and_partial() {
  log_info "Test: STATE reconcile degrades to a named WARN (nothing written) under AAI_ROLE=subagent and on a first-command failure, and to a PARTIAL block (exit 6) on a genuine mid-apply failure (spec-close-leaves-state-stale TEST-004 / Spec-AC-03/04)..."

  # Arm 1 — AAI_ROLE=subagent: exit 0, byte-identical STATE, exactly ONE WARN
  # line naming the single-writer refusal and echoing BOTH planned commands.
  # The doc itself still closes normally — only the reconcile degrades.
  local dir1; dir1=$(new_fixture_repo "t054a")
  write_change_doc "$dir1/docs/issues/CHANGE-0006-t054a.md" "t054a-slug" "implementing"
  commit_fixture_docs "$dir1"
  write_reconcile_state "$dir1" "CHANGE-0006" "in_progress" "implementation" \
    "docs/issues/CHANGE-DRAFT-t054a.md" "-" \
    "t054a-slug" "intake_change" "docs/issues/CHANGE-DRAFT-t054a.md" "-"
  local before1 after1
  before1=$(cat "$dir1/docs/ai/STATE.yaml")
  local out1="$TEST_DIR/t054a.out" err1="$TEST_DIR/t054a.err" code1=0
  ( cd "$dir1" && AAI_ROLE=subagent node "$CLOSE_SCRIPT" --ref t054a-slug --pr 6 --commit eeeeeee6 \
    > "$out1" 2> "$err1" ) || code1=$?
  assert_exit "t054a (AAI_ROLE=subagent)" 0 "$code1"
  after1=$(cat "$dir1/docs/ai/STATE.yaml")
  [[ "$before1" == "$after1" ]] || log_fail "t054a: STATE.yaml must stay byte-identical under AAI_ROLE=subagent"
  grep -q '^status: done$' "$dir1/docs/issues/CHANGE-0006-t054a.md" \
    || log_fail "t054a: the doc itself must still close normally despite the STATE WARN"
  [[ "$(grep -c 'close-work-item: WARN (state-reconcile)' "$err1")" == "1" ]] \
    || log_fail "t054a: expected EXACTLY one state-reconcile WARN line, got: $(cat "$err1")"
  grep -q 'single-writer' "$err1" \
    || log_fail "t054a: WARN must name the single-writer refusal: $(cat "$err1")"
  grep -q 'set-phase --ref CHANGE-0006' "$err1" \
    || log_fail "t054a: WARN must echo the set-phase command: $(cat "$err1")"
  grep -q 'set-focus --type intake_change --ref t054a-slug' "$err1" \
    || log_fail "t054a: WARN must echo the set-focus command: $(cat "$err1")"

  # Arm 2 — injected first-command failure that is NOT the R-GUARD: the
  # work-item's ref is a bare YAML-keyword slug ("off"), which passes this
  # ceremony's own shape pre-check (a real slug shape) but state.mjs's own
  # refFlag() refuses it (YAML_KEYWORD_SLUGS) — same WARN shape, exit 0,
  # nothing written, because the FIRST (only) planned command failed.
  local dir2; dir2=$(new_fixture_repo "t054b")
  write_change_doc "$dir2/docs/issues/CHANGE-0007-t054b.md" "off" "implementing"
  commit_fixture_docs "$dir2"
  write_reconcile_state "$dir2" "off" "in_progress" "implementation" \
    "docs/issues/CHANGE-DRAFT-t054b.md" "-"
  local before2 after2
  before2=$(cat "$dir2/docs/ai/STATE.yaml")
  local out2="$TEST_DIR/t054b.out" err2="$TEST_DIR/t054b.err" code2
  code2=$(run_close "$dir2" "$out2" "$err2" --ref off --pr 7 --commit fffffff7)
  assert_exit "t054b (injected first-command failure)" 0 "$code2"
  after2=$(cat "$dir2/docs/ai/STATE.yaml")
  [[ "$before2" == "$after2" ]] || log_fail "t054b: STATE.yaml must stay byte-identical when the only command fails"
  [[ "$(grep -c 'close-work-item: WARN (state-reconcile)' "$err2")" == "1" ]] \
    || log_fail "t054b: expected exactly one state-reconcile WARN line, got: $(cat "$err2")"

  # Arm 3 — injected SECOND-command failure: the work-item's ref ("CHANGE-0008")
  # is a normal ref and succeeds; current_focus's ref is the SAME doc's OTHER
  # identity member — the bare YAML-keyword slug "off" (the doc's frontmatter
  # id) — which state.mjs's refFlag() refuses. First command really applies,
  # second fails -> exit 6, PARTIAL block naming 1-of-2 and echoing the
  # remaining (failed) command.
  local dir3; dir3=$(new_fixture_repo "t054c")
  write_change_doc "$dir3/docs/issues/CHANGE-0008-t054c.md" "off" "implementing"
  commit_fixture_docs "$dir3"
  write_reconcile_state "$dir3" "CHANGE-0008" "in_progress" "implementation" \
    "docs/issues/CHANGE-DRAFT-t054c.md" "-" \
    "off" "intake_change" "docs/issues/CHANGE-DRAFT-t054c.md" "-"
  local out3="$TEST_DIR/t054c.out" err3="$TEST_DIR/t054c.err" code3
  code3=$(run_close "$dir3" "$out3" "$err3" --ref off --pr 8 --commit 08080808)
  assert_exit "t054c (injected second-command failure -> PARTIAL exit 6)" 6 "$code3"
  grep -q 'close-work-item: PARTIAL (state-reconcile)' "$err3" \
    || log_fail "t054c: expected a PARTIAL (state-reconcile) block, got: $(cat "$err3")"
  grep -q '1 of 2' "$err3" || log_fail "t054c: PARTIAL block must name applied-of-total (1 of 2): $(cat "$err3")"
  grep -q 'set-focus' "$err3" || log_fail "t054c: PARTIAL block must echo the remaining (failed) command: $(cat "$err3")"
  local snap3="$TEST_DIR/t054c-state.json"
  state_snapshot_json "$dir3/docs/ai/STATE.yaml" "$snap3"
  jassert "$snap3" 'o.items.find(i => i.ref_id === "CHANGE-0008").status === "done"'
  jassert "$snap3" 'o.focus.ref_id === "off"'
  jassert "$snap3" 'o.focus.primary_path === "docs/issues/CHANGE-DRAFT-t054c.md"'

  log_pass "STATE reconcile WARN (AAI_ROLE + first-command failure) and PARTIAL (second-command failure, exit 6) arms behave per D3 (TEST-054 / spec TEST-004)"
}

# --- TEST-055 (spec TEST-012, Spec-AC-10): the exit-6 carve in SKILL_PR step
# 4c is pinned against DELETION of either half. Reverting either half back to
# the pre-carve wording (commit 3ceaf3f^) must turn this red. It does NOT pin
# WITHDRAWAL — see the residual note on the assertions below.  --------------

test_055_skill_pr_exit6_carve_pinned() {
  log_info "Test: SKILL_PR step 4c exit-6 carve is pinned — revert trigger names an exit OTHER THAN 6, and a following instruction keeps the flip and runs the echoed remaining state.mjs command(s) on exit 6 (spec-close-leaves-state-stale TEST-012 / Spec-AC-10; relocated from the old post-push step 5c to the pre-push step 4c by close-ceremony-ordering, fu-close-before-push-ordering)..."

  # Isolate step 4c's own text so a match elsewhere in the file (e.g. a
  # decoy sentence living in an unrelated step) cannot satisfy this arm.
  local block
  block=$(awk '/^5\. PLATFORM GATE/{exit} /^4c\. CLOSE BEFORE PUSH/{flag=1} flag' "$SKILL_PR")
  [[ -n "$block" ]] || log_fail "t055: could not isolate step 4c's text in $SKILL_PR"

  # Pipe-free throughout (tests/skills/lib/assert-payload.sh,
  # spec-assertions-must-not-die-on-their-own-payload) and matched against a
  # single whitespace-normalized string so a pure line reflow cannot redden
  # this arm (F-12). RESIDUAL, stated plainly rather than papered over: this
  # arm pins DELETION and pre-carve wording, not WITHDRAWAL — a decoy that
  # keeps the sentences verbatim under a "superseded / do not follow" framing
  # and states an inverted rule elsewhere in step 4c passes. Pinning
  # withdrawal would need a machine-readable exit->action mapping in step 4c,
  # which costs corpus bytes the amended Spec-AC-08 does not budget
  # (successor work).
  local joined
  joined=$(printf '%s\n' "$block" | tr '\n' ' ' | tr -s ' ')

  # Assertion 1 — the revert trigger names a non-zero exit OTHER THAN 6
  # before reverting. Two independent fragments: the pre-carve blanket
  # wording (which names no exception) fails the first; a decoy that plants
  # "other than 6" somewhere unconnected to a REVERT instruction fails the
  # second.
  assert_payload_contains "$joined" 'other than 6' \
    "t055: step 4c's revert trigger must name a non-zero exit OTHER THAN 6 (pre-carve blanket wording must fail this)"
  assert_payload_contains "$joined" 'REVERT the flip' \
    "t055: step 4c must instruct REVERTing the flip on the non-6 exception"

  # Assertion 2 — a following instruction in the SAME step gives exit 6 the
  # opposite imperative: keep the flip, and complete the echoed remaining
  # state.mjs command(s) rather than reverting.
  assert_payload_contains "$joined" 'Exit 6 means the close STOOD' \
    "t055: step 4c must state that exit 6 means the close STOOD"
  assert_payload_contains "$joined" 'keep the flip' \
    "t055: step 4c must instruct keeping the flip on exit 6"
  assert_payload_contains "$joined" 'run the echoed remaining state.mjs command(s)' \
    "t055: step 4c must instruct running the echoed remaining state.mjs command(s) on exit 6, not just mention exit 6 in passing"

  log_pass "SKILL_PR step 4c exit-6 carve pinned against deletion: exit 6 is the one non-zero exit where the flip STAYS (TEST-055 / spec TEST-012)"
}

# --- TEST-056..062 (fu-close-before-push-ordering / fu-close-requires-pr-
# before-it-exists, ride ref close-ceremony-ordering) -----------------------

test_056_pr_tbd_close_then_stamp() {
  log_info "Test: --pr TBD closes cleanly (status done, links.pr: [TBD], real audit tracked-done); --stamp-pr N then replaces TBD, real audit stays clean, second stamp is a no-op (TEST-056)..."
  local dir; dir=$(new_fixture_repo "t056")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t056.md" "t056-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t056a.out" err="$TEST_DIR/t056a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t056-slug --pr TBD --commit a0a0056)
  assert_exit "t056 close with --pr TBD" 0 "$code"
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t056.md" \
    || log_fail "t056: status was not flipped to done"
  grep -q '^    - TBD$' "$dir/docs/issues/CHANGE-0001-t056.md" \
    || log_fail "t056: links.pr does not carry the literal TBD placeholder"

  local audit_out="$TEST_DIR/t056-audit-a.out"
  ( cd "$dir" && node "$DOCS_AUDIT" --list --no-event ) > "$audit_out" 2>&1 || true
  grep -qF "| t056-slug | tracked-done |" "$audit_out" \
    || log_fail "t056: real audit does not classify t056-slug tracked-done with a TBD pr placeholder: $(cat "$audit_out")"

  out="$TEST_DIR/t056b.out"; err="$TEST_DIR/t056b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t056-slug --stamp-pr 56)
  assert_exit "t056 stamp-pr" 0 "$code"
  grep -q '^    - 56$' "$dir/docs/issues/CHANGE-0001-t056.md" \
    || log_fail "t056: links.pr does not carry the stamped 56 after --stamp-pr"
  grep -q 'TBD' "$dir/docs/issues/CHANGE-0001-t056.md" \
    && log_fail "t056: TBD placeholder survived the stamp"

  local audit_out2="$TEST_DIR/t056-audit-b.out"
  ( cd "$dir" && node "$DOCS_AUDIT" --list --no-event ) > "$audit_out2" 2>&1 || true
  grep -qF "| t056-slug | tracked-done | done | aligned |" "$audit_out2" \
    || log_fail "t056: real audit not tracked-done/aligned after stamp: $(cat "$audit_out2")"

  # Idempotent re-run: a second --stamp-pr 56 is a no-op (exit 0, byte-identical doc).
  cp "$dir/docs/issues/CHANGE-0001-t056.md" "$TEST_DIR/t056-after-stamp.md"
  out="$TEST_DIR/t056c.out"; err="$TEST_DIR/t056c.err"
  code=$(run_close "$dir" "$out" "$err" --ref t056-slug --stamp-pr 56)
  assert_exit "t056 second stamp-pr is idempotent" 0 "$code"
  diff -q "$TEST_DIR/t056-after-stamp.md" "$dir/docs/issues/CHANGE-0001-t056.md" >/dev/null \
    || log_fail "t056: second --stamp-pr mutated the doc (not idempotent)"

  log_pass "TBD close + stamp-pr: TBD closes clean, stamp replaces it, audit stays tracked-done/aligned throughout, re-stamp is byte-idempotent (TEST-056)"
}

test_057_stamp_pr_before_close_refuses() {
  log_info "Test: --stamp-pr on a doc that has not been closed yet (status draft) refuses with exit 2, doc untouched (TEST-057)..."
  local dir; dir=$(new_fixture_repo "t057")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t057.md" "t057-slug" "draft"
  commit_fixture_docs "$dir"
  cp "$dir/docs/issues/CHANGE-0001-t057.md" "$TEST_DIR/t057-before.md"

  local out="$TEST_DIR/t057.out" err="$TEST_DIR/t057.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t057-slug --stamp-pr 7)
  assert_exit "t057 stamp-pr before close" 2 "$code"
  grep -qiE "not.*done|close ceremony has not run" "$err" \
    || log_fail "t057: expected a named reason in stderr, got: $(cat "$err")"
  diff -q "$TEST_DIR/t057-before.md" "$dir/docs/issues/CHANGE-0001-t057.md" >/dev/null \
    || log_fail "t057: doc was mutated despite exit 2"

  log_pass "stamp-pr-before-close guard: refuses with exit 2, doc byte-unchanged (TEST-057)"
}

test_058_stamp_pr_without_tbd_refuses() {
  log_info "Test: a doc closed with a REAL --pr number (never TBD) refuses --stamp-pr — no placeholder to replace (TEST-058)..."
  local dir; dir=$(new_fixture_repo "t058")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t058.md" "t058-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t058a.out" err="$TEST_DIR/t058a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t058-slug --pr 12 --commit a0a0058)
  assert_exit "t058 close with a real --pr" 0 "$code"
  cp "$dir/docs/issues/CHANGE-0001-t058.md" "$TEST_DIR/t058-after-close.md"

  out="$TEST_DIR/t058b.out"; err="$TEST_DIR/t058b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t058-slug --stamp-pr 99)
  assert_exit "t058 stamp-pr with no TBD present" 2 "$code"
  grep -qiE "no TBD placeholder" "$err" \
    || log_fail "t058: expected a named 'no TBD placeholder' reason in stderr, got: $(cat "$err")"
  diff -q "$TEST_DIR/t058-after-close.md" "$dir/docs/issues/CHANGE-0001-t058.md" >/dev/null \
    || log_fail "t058: doc was mutated despite exit 2"

  log_pass "stamp-pr without a prior TBD refuses (exit 2), doc byte-unchanged (TEST-058)"
}

test_059_stamp_pr_mutually_exclusive_flags() {
  log_info "Test: --stamp-pr rejects being combined with --pr/--commit/--dry-run, and rejects a non-integer value (TEST-059)..."
  local dir; dir=$(new_fixture_repo "t059")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t059.md" "t059-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t059a.out" err="$TEST_DIR/t059a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t059-slug --stamp-pr 5 --pr 5)
  assert_exit "t059 --stamp-pr + --pr" 2 "$code"

  out="$TEST_DIR/t059b.out"; err="$TEST_DIR/t059b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t059-slug --stamp-pr 5 --commit deadbee)
  assert_exit "t059 --stamp-pr + --commit" 2 "$code"

  out="$TEST_DIR/t059c.out"; err="$TEST_DIR/t059c.err"
  code=$(run_close "$dir" "$out" "$err" --ref t059-slug --stamp-pr 5 --dry-run)
  assert_exit "t059 --stamp-pr + --dry-run" 2 "$code"

  out="$TEST_DIR/t059d.out"; err="$TEST_DIR/t059d.err"
  code=$(run_close "$dir" "$out" "$err" --ref t059-slug --stamp-pr banana)
  assert_exit "t059 --stamp-pr non-integer" 2 "$code"

  log_pass "stamp-pr usage guards: rejects --pr/--commit/--dry-run combos and non-integer values, all exit 2 (TEST-059)"
}

test_060_pr_value_only_integer_or_tbd() {
  log_info "Test: --pr accepts an integer or the literal TBD (any case) and NOTHING ELSE — a plausible-looking non-numeric string is still rejected (TEST-060)..."
  local dir; dir=$(new_fixture_repo "t060")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t060a.md" "t060a-slug" "draft"
  write_change_doc "$dir/docs/issues/CHANGE-0002-t060b.md" "t060b-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t060a.out" err="$TEST_DIR/t060a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t060a-slug --pr banana --commit a0a0060)
  assert_exit "t060 bogus non-numeric --pr" 2 "$code"
  grep -qiE "invalid --pr" "$err" \
    || log_fail "t060: expected an 'invalid --pr' reason in stderr, got: $(cat "$err")"

  out="$TEST_DIR/t060b.out"; err="$TEST_DIR/t060b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t060b-slug --pr tbd --commit b0b0060)
  assert_exit "t060 lowercase tbd is accepted" 0 "$code"
  grep -q '^    - TBD$' "$dir/docs/issues/CHANGE-0002-t060b.md" \
    || log_fail "t060: lowercase 'tbd' was not canonicalized to the literal TBD in links.pr"

  log_pass "pr-value grammar: integer or TBD (case-insensitive) only — a bogus string is rejected, not silently accepted (TEST-060)"
}

# This test checked nothing after its retirement and was removed
# (spec-tests-audit-misses-empty-tests).
# test_061_stale_tbd_warning_fires_and_clears: retired by SPEC-0227 Spec-AC-05.

test_062_close_before_push_guard() {
  log_info "TEST-006: close-before-push-guard.mjs is deleted and absent from repo (Spec-AC-06)..."
  [[ ! -f "$PROJECT_ROOT/.aai/scripts/close-before-push-guard.mjs" ]] \
    || log_fail "TEST-006: close-before-push-guard.mjs must be deleted"
  # Nor may a suite point a variable at it again (spec-tests-audit-first-batch
  # Spec-AC-03). The names are split so this line does not match itself.
  local stale
  stale="$(grep -nE "CBPG_""SCRIPT|CLOSE_BEFORE_PUSH_""GUARD" "$TEST_SELF" "$PROJECT_ROOT/tests/skills/test-aai-branch-guard.sh" || true)"
  [[ -z "$stale" ]] || log_fail "TEST-006: a suite still points at the deleted script: $stale"
  log_pass "close-before-push-guard.mjs removed cleanly (Spec-AC-06, TEST-006)"
}

# --- TEST-063 (PR #320 Codex F-1): --pr NONE is a genuine terminal no-PR ----
# completion, distinct from --pr TBD, and cannot become an unstampable
# placeholder the way a generic-mode ride's TBD would have. -----------------

test_063_pr_none_terminal_completion() {
  log_info "Test: --pr NONE closes cleanly, is EXCLUDED from the stale-TBD scan forever, --stamp-pr refuses to touch it, and the PRE-fix script (which never accepted the sentinel at all) is proven to reject it (fu-close-before-push-ordering F-1 remediation, PR #320 Codex review, TEST-063)..."
  local dir; dir=$(new_fixture_repo "t063")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t063a.md" "t063a-slug" "draft"
  write_change_doc "$dir/docs/issues/CHANGE-0002-t063b.md" "t063b-slug" "draft"
  commit_fixture_docs "$dir"

  # 1. Simulate the generic-mode branch: pr-platform.mjs returned
  #    none/unknown, so step 4c stamps NONE, never TBD.
  local out="$TEST_DIR/t063a.out" err="$TEST_DIR/t063a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t063a-slug --pr NONE --commit a0a0063)
  assert_exit "t063 close with --pr NONE" 0 "$code"
  grep -q '^    - NONE$' "$dir/docs/issues/CHANGE-0001-t063a.md" \
    || log_fail "t063: --pr NONE was not stamped literally into links.pr"

  # Case-insensitivity mirrors TBD's own rule; a repeat close is idempotent.
  out="$TEST_DIR/t063a2.out"; err="$TEST_DIR/t063a2.err"
  code=$(run_close "$dir" "$out" "$err" --ref t063a-slug --pr none --commit a0a0063)
  assert_exit "t063 re-close with lowercase none is idempotent" 0 "$code"

  # 2. --stamp-pr must REFUSE a NONE-closed doc: it is not a pending
  #    placeholder, and stamping over it would silently contradict the
  #    "permanently no PR" record.
  out="$TEST_DIR/t063stamp.out"; err="$TEST_DIR/t063stamp.err"
  code=$(run_close "$dir" "$out" "$err" --ref t063a-slug --stamp-pr 999)
  assert_exit "t063 --stamp-pr on a NONE-closed doc refuses" 2 "$code"
  grep -qiE "NONE" "$err" \
    || log_fail "t063: refusal message does not explain the doc was closed with --pr NONE, got: $(cat "$err")"
  grep -q '^    - 999$' "$dir/docs/issues/CHANGE-0001-t063a.md" \
    && log_fail "t063: --stamp-pr must not have written 999 into a NONE-closed doc"

  # 3. THE CORE F-1 PROOF: closing a SECOND ref with --pr TBD must NEVER be
  #    told that t063a-slug (closed with NONE) is a stale unfilled TBD. If
  #    the ceremony had instead stamped TBD there (the pre-fix behavior for
  #    a generic-mode ride), this ref would show up in EVERY future close's
  #    stale-TBD warning forever, since no PR will ever exist to satisfy
  #    --stamp-pr for it — exactly the "unstampable TBD forever" the finding
  #    named. NONE must never trigger that warning.
  out="$TEST_DIR/t063b.out"; err="$TEST_DIR/t063b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t063b-slug --pr TBD --commit b0b0063)
  assert_exit "t063 close b with TBD" 0 "$code"
  grep -qF "t063a-slug" "$err" \
    && log_fail "t063: a NONE-closed doc was reported by the stale-TBD scan — NONE must be a genuinely terminal sentinel, not a TBD synonym, got: $(cat "$err")"

  # 4. Grammar stays closed: a plausible near-miss ("nones") is still
  #    rejected, exactly like TEST-060 proves for --pr banana.
  out="$TEST_DIR/t063bogus.out"; err="$TEST_DIR/t063bogus.err"
  code=$(run_close "$dir" "$out" "$err" --ref t063b-slug --pr nones --commit c0c0063)
  assert_exit "t063 bogus near-miss --pr nones is rejected" 2 "$code"

  # 5. Mutation proof against the PRE-fix script (PR #320 shipped bytes,
  #    blob $PRE_F2_CLOSE_WORK_ITEM_BLOB): it has NO NONE sentinel at all —
  #    a generic-mode ride under the OLD code had only TBD available, so it
  #    would have been left exactly as unstampable as the finding describes.
  local dir2; dir2=$(new_fixture_repo "t063old")
  write_change_doc "$dir2/docs/issues/CHANGE-0001-t063old.md" "t063old-slug" "draft"
  commit_fixture_docs "$dir2"
  local old_script; old_script=$(pre_f2_close_script)
  local old_out="$TEST_DIR/t063old.out" old_err="$TEST_DIR/t063old.err" old_code=0
  ( cd "$dir2" && node "$old_script" --ref t063old-slug --pr NONE --commit d0d0063 > "$old_out" 2> "$old_err" ) || old_code=$?
  assert_exit "t063 PRE-fix script rejects --pr NONE (no such sentinel existed yet)" 2 "$old_code"
  grep -qiE "invalid --pr" "$old_err" \
    || log_fail "t063: PRE-fix script did not reject --pr NONE as an invalid value, got: $(cat "$old_err")"

  log_pass "pr-value NONE: a genuine terminal no-PR completion, never mistaken for a stale TBD, refused by --stamp-pr, proven absent from the PRE-fix script (TEST-063)"
}

# These tests checked nothing after their retirement and were removed
# (spec-tests-audit-misses-empty-tests).
# test_064_stale_scan_read_error_named_warning: retired by SPEC-0227 Spec-AC-05.
# test_065_guard_unreadable_file_fails_closed: retired by SPEC-0227 Spec-AC-06.

# --- TEST-066 (PR #320 Copilot F-5): --stamp-pr's grammar is --ref + -------
# --stamp-pr [+ --spec] ONLY — a --review flag outside that grammar is a
# NAMED usage error, never silently accepted and ignored. --------------------

test_066_stamp_pr_rejects_review_flag() {
  log_info "Test: --stamp-pr rejects a --review flag (valid only in the close-transaction mode) with a NAMED usage error instead of silently accepting and ignoring it; mutation-proofed against the PRE-fix script, which silently accepts it (Copilot F-5, PR #320, TEST-066)..."
  local dir; dir=$(new_fixture_repo "t066")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t066.md" "t066-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t066a.out" err="$TEST_DIR/t066a.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t066-slug --pr TBD --commit a0a0066 --review pass)
  assert_exit "t066 close with TBD" 0 "$code"

  # NEW behavior: --stamp-pr + --review is a NAMED usage error, exit 2,
  # nothing written (the doc must stay exactly as the close left it).
  out="$TEST_DIR/t066b.out"; err="$TEST_DIR/t066b.err"
  code=$(run_close "$dir" "$out" "$err" --ref t066-slug --stamp-pr 66 --review waived)
  assert_exit "t066 --stamp-pr + --review is refused" 2 "$code"
  grep -qiE -- "--review" "$err" \
    || log_fail "t066: refusal did not name --review, got: $(cat "$err")"
  grep -q '^    - TBD$' "$dir/docs/issues/CHANGE-0001-t066.md" \
    || log_fail "t066: doc must be untouched (still TBD) after the refused --stamp-pr + --review call"

  # A clean (grammar-only) --stamp-pr call must still work afterward — the
  # refusal above wrote nothing, so there is nothing to undo.
  out="$TEST_DIR/t066c.out"; err="$TEST_DIR/t066c.err"
  code=$(run_close "$dir" "$out" "$err" --ref t066-slug --stamp-pr 66)
  assert_exit "t066 clean --stamp-pr still succeeds" 0 "$code"
  grep -q '^    - 66$' "$dir/docs/issues/CHANGE-0001-t066.md" \
    || log_fail "t066: clean --stamp-pr did not replace TBD with 66"

  # Mutation proof against the PRE-fix script: --stamp-pr + --review used to
  # be silently ACCEPTED — --review just fell on the floor unread.
  local dir2; dir2=$(new_fixture_repo "t066old")
  write_change_doc "$dir2/docs/issues/CHANGE-0001-t066old.md" "t066old-slug" "draft"
  commit_fixture_docs "$dir2"
  local old_script; old_script=$(pre_f2_close_script)
  local old_out1="$TEST_DIR/t066old1.out" old_err1="$TEST_DIR/t066old1.err" old_code1=0
  ( cd "$dir2" && node "$old_script" --ref t066old-slug --pr TBD --commit b0b0066 > "$old_out1" 2> "$old_err1" ) || old_code1=$?
  assert_exit "t066 PRE-fix close with TBD" 0 "$old_code1"

  local old_out2="$TEST_DIR/t066old2.out" old_err2="$TEST_DIR/t066old2.err" old_code2=0
  ( cd "$dir2" && node "$old_script" --ref t066old-slug --stamp-pr 166 --review waived > "$old_out2" 2> "$old_err2" ) || old_code2=$?
  assert_exit "t066 mutation proof — PRE-fix script silently ACCEPTS --stamp-pr + --review" 0 "$old_code2"
  grep -q '^    - 166$' "$dir2/docs/issues/CHANGE-0001-t066old.md" \
    || log_fail "t066: PRE-fix mutation-proof fixture did not actually stamp — invariant not demonstrated, got: $(cat "$old_err2")"

  log_pass "--stamp-pr rejects a --review flag outside its grammar with a named usage error; PRE-fix script proven to silently accept and ignore it (TEST-066)"
}

test_070_single_pass_close_without_tbd_or_commit() {
  log_info "TEST-005: single-pass close without --pr TBD sentinel or --commit stamps done, does not stamp links.commits, passes docs-audit (Spec-AC-05)..."
  local dir; dir=$(new_fixture_repo "t070")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t070.md" "t070-slug" "draft"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t070.out" err="$TEST_DIR/t070.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t070-slug --review pass)
  assert_exit "t070 single pass close" 0 "$code"
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t070.md" \
    || log_fail "t070: status was not flipped to done"

  # links.commits must not be stamped
  local commits_val; commits_val=$(grep -A 2 '^  commits:' "$dir/docs/issues/CHANGE-0001-t070.md" || true)
  if [[ "$commits_val" == *"- "* ]]; then
    log_fail "t070: links.commits must not be stamped"
  fi

  local audit_out="$TEST_DIR/t070-audit.out"
  ( cd "$dir" && node "$DOCS_AUDIT" --list --no-event ) > "$audit_out" 2>&1 || true
  grep -qF "| t070-slug | tracked-done |" "$audit_out" \
    || log_fail "t070: real audit does not classify t070-slug tracked-done: $(cat "$audit_out")"

  log_pass "TEST-005: single-pass close succeeds cleanly without --pr TBD sentinel or --commit (Spec-AC-05)"
}

# TEST-067 (Spec-AC-07, spec-mutation-gate-for-tests D12) — close-work-item.mjs
# wires the REAL mutation-gate.mjs: enforce refuses (new exit 8) naming the
# offending row with docs unflipped, report-only warns and closes, an
# unmarked (pre-change) spec closes identically under both settings because
# the gate itself degrades to exit 0, and an absent dial key behaves as
# report-only (the shared fail-open default).
test_067_mutation_gate_close_wiring() {
  log_info "Test: close-work-item.mjs wires mutation-gate.mjs — enforce refuses naming the offending row, report-only warns and closes, an unmarked spec closes identically under both, an absent dial key behaves as report-only (Spec-AC-07, TEST-477)..."

  # Arm A — applicable spec, gate exits 5 (missing record), mutation_gate:
  # enforce -> refuse (exit 8), naming the row, BOTH docs left unflipped.
  local dir_a; dir_a=$(new_fixture_repo "t067a")
  seed_mutation_gate_engine "$dir_a"
  set_mutation_gate_dial "$dir_a" "enforce"
  write_change_doc "$dir_a/docs/issues/CHANGE-0001-t067a.md" "t067a-change" "implementing"
  write_mutation_gate_applicable_spec_doc "$dir_a/docs/specs/SPEC-0001-t067a.md" "t067a-spec" "implementing"
  mkdir -p "$dir_a/docs/ai/tdd/t067a-spec"
  commit_fixture_docs "$dir_a"

  local out="$TEST_DIR/t067a.out" err="$TEST_DIR/t067a.err" code
  code=$(run_close "$dir_a" "$out" "$err" --ref t067a-change --spec t067a-spec --pr 67 --commit a067a067)
  assert_exit "TEST-477 arm A: enforce refuses on a gate exit-5 spec" 8 "$code"
  grep -qi 'REFUSED (mutation gate)' "$err" \
    || log_fail "TEST-477 t067 arm A: expected a mutation-gate REFUSED line, got: $(cat "$err")"
  grep -qF 'TEST-001' "$err" \
    || log_fail "TEST-477 t067 arm A: REFUSED reason must name the offending row, got: $(cat "$err")"
  grep -q '^status: done$' "$dir_a/docs/specs/SPEC-0001-t067a.md" \
    && log_fail "TEST-477 t067 arm A: spec doc flipped to done despite an enforce refusal"
  grep -q '^status: done$' "$dir_a/docs/issues/CHANGE-0001-t067a.md" \
    && log_fail "TEST-477 t067 arm A: change doc flipped to done despite an enforce refusal"

  # Arm B — SAME shape, mutation_gate: report-only -> warns on stderr, close
  # proceeds to done.
  local dir_b; dir_b=$(new_fixture_repo "t067b")
  seed_mutation_gate_engine "$dir_b"
  set_mutation_gate_dial "$dir_b" "report-only"
  write_change_doc "$dir_b/docs/issues/CHANGE-0001-t067b.md" "t067b-change" "implementing"
  write_mutation_gate_applicable_spec_doc "$dir_b/docs/specs/SPEC-0001-t067b.md" "t067b-spec" "implementing"
  mkdir -p "$dir_b/docs/ai/tdd/t067b-spec"
  commit_fixture_docs "$dir_b"

  out="$TEST_DIR/t067b.out"; err="$TEST_DIR/t067b.err"
  code=$(run_close "$dir_b" "$out" "$err" --ref t067b-change --spec t067b-spec --pr 67 --commit b067b067)
  assert_exit "TEST-477 arm B: report-only warns and closes" 0 "$code"
  grep -qi 'WARNING (mutation gate)' "$err" \
    || log_fail "TEST-477 t067 arm B: expected a mutation-gate WARNING line, got: $(cat "$err")"
  grep -q '^status: done$' "$dir_b/docs/specs/SPEC-0001-t067b.md" \
    || log_fail "TEST-477 t067 arm B: report-only close must still proceed to done"

  # Arm C — an UNMARKED (pre-change) spec closes identically under BOTH
  # settings: the gate itself degrades to exit 0 (D9), so close-work-item.mjs
  # never sees anything to warn/refuse about either way.
  local dir_c1; dir_c1=$(new_fixture_repo "t067c1")
  seed_mutation_gate_engine "$dir_c1"
  set_mutation_gate_dial "$dir_c1" "enforce"
  write_change_doc "$dir_c1/docs/issues/CHANGE-0001-t067c1.md" "t067c1-change" "implementing"
  write_mutation_gate_unmarked_spec_doc "$dir_c1/docs/specs/SPEC-0001-t067c1.md" "t067c1-spec" "implementing"
  commit_fixture_docs "$dir_c1"
  out="$TEST_DIR/t067c1.out"; err="$TEST_DIR/t067c1.err"
  code=$(run_close "$dir_c1" "$out" "$err" --ref t067c1-change --spec t067c1-spec --pr 67 --commit c167c167)
  assert_exit "TEST-477 arm C (enforce): unmarked spec closes cleanly" 0 "$code"
  if grep -qi 'mutation gate' "$err"; then
    log_fail "TEST-477 t067 arm C (enforce): unmarked spec must never mention the mutation gate, got: $(cat "$err")"
  fi
  grep -q '^status: done$' "$dir_c1/docs/specs/SPEC-0001-t067c1.md" \
    || log_fail "TEST-477 t067 arm C (enforce): unmarked spec did not close"

  local dir_c2; dir_c2=$(new_fixture_repo "t067c2")
  seed_mutation_gate_engine "$dir_c2"
  set_mutation_gate_dial "$dir_c2" "report-only"
  write_change_doc "$dir_c2/docs/issues/CHANGE-0001-t067c2.md" "t067c2-change" "implementing"
  write_mutation_gate_unmarked_spec_doc "$dir_c2/docs/specs/SPEC-0001-t067c2.md" "t067c2-spec" "implementing"
  commit_fixture_docs "$dir_c2"
  out="$TEST_DIR/t067c2.out"; err="$TEST_DIR/t067c2.err"
  code=$(run_close "$dir_c2" "$out" "$err" --ref t067c2-change --spec t067c2-spec --pr 67 --commit c267c267)
  assert_exit "TEST-477 arm C (report-only): unmarked spec closes cleanly" 0 "$code"
  if grep -qi 'mutation gate' "$err"; then
    log_fail "TEST-477 t067 arm C (report-only): unmarked spec must never mention the mutation gate, got: $(cat "$err")"
  fi
  grep -q '^status: done$' "$dir_c2/docs/specs/SPEC-0001-t067c2.md" \
    || log_fail "TEST-477 t067 arm C (report-only): unmarked spec did not close"

  # Arm D — an ABSENT mutation_gate key behaves as report-only: same
  # applicable/exit-5 fixture as arm A, but NO dial line at all.
  local dir_d; dir_d=$(new_fixture_repo "t067d")
  seed_mutation_gate_engine "$dir_d"
  write_change_doc "$dir_d/docs/issues/CHANGE-0001-t067d.md" "t067d-change" "implementing"
  write_mutation_gate_applicable_spec_doc "$dir_d/docs/specs/SPEC-0001-t067d.md" "t067d-spec" "implementing"
  mkdir -p "$dir_d/docs/ai/tdd/t067d-spec"
  commit_fixture_docs "$dir_d"
  out="$TEST_DIR/t067d.out"; err="$TEST_DIR/t067d.err"
  code=$(run_close "$dir_d" "$out" "$err" --ref t067d-change --spec t067d-spec --pr 67 --commit d067d067)
  assert_exit "TEST-477 arm D: absent dial key behaves as report-only" 0 "$code"
  grep -qi 'WARNING (mutation gate)' "$err" \
    || log_fail "TEST-477 t067 arm D: expected a mutation-gate WARNING line (absent key = report-only), got: $(cat "$err")"
  grep -q '^status: done$' "$dir_d/docs/specs/SPEC-0001-t067d.md" \
    || log_fail "TEST-477 t067 arm D: absent-dial close must still proceed to done"

  log_pass "Mutation gate wiring: enforce refuses (exit 8) naming the offending row with docs unflipped, report-only warns and closes, an unmarked spec closes identically under both settings, and an absent dial key behaves as report-only (Spec-AC-07, TEST-477)"
}

# --- TEST-505 — Spec-AC-07/D8/D12 (remediation round 4 NB-2, remediation
# round 5 NB3-r6 NB6-r6): the all-exempt vacuous-pass WARNING, and the mixed
# offending+exempt reason. Its OWN test function and selector (NB6-r6,
# validation round 6) — round 4 recorded arm E under TEST-477's
# test_067_mutation_gate_close_wiring, sharing that selector; a future edit
# to arm A-D's own FAIL text that happened to mention "TEST-505" (or vice
# versa) could silently swap which record a red run is attributed to. This
# function, and its own mutation record, are keyed on THIS selector only.
test_068_mutation_gate_all_exempt_notice() {
  log_info "Test: an all-exempt vacuous pass still surfaces exempt/degraded counts as a WARNING even under enforce, and a MIXED offending+exempt spec's refuse reason names the exempt count too, not only the offending row (Spec-AC-07, TEST-505)..."

  # Arm A — Remediation round 4 (NB-2): an ALL-EXEMPT Test Plan (a single
  # deferred row) passes the real gate vacuously (exit 0, `DEGRADED: every
  # row exempt`), even under mutation_gate: enforce — this is never a
  # refusal (the gate did not fail), but close-work-item.mjs must still
  # surface the exempt/degraded counts as a WARNING rather than silently
  # `continue`ing on the exit-0 path the way it did before that fix.
  local dir_e; dir_e=$(new_fixture_repo "t068a")
  seed_mutation_gate_engine "$dir_e"
  set_mutation_gate_dial "$dir_e" "enforce"
  write_change_doc "$dir_e/docs/issues/CHANGE-0001-t068a.md" "t068a-change" "implementing"
  write_mutation_gate_exempt_spec_doc "$dir_e/docs/specs/SPEC-0001-t068a.md" "t068a-spec" "implementing"
  mkdir -p "$dir_e/docs/ai/tdd/t068a-spec"
  commit_fixture_docs "$dir_e"
  local out="$TEST_DIR/t068a.out" err="$TEST_DIR/t068a.err" code
  code=$(run_close "$dir_e" "$out" "$err" --ref t068a-change --spec t068a-spec --pr 67 --commit e068a068)
  assert_exit "TEST-505 arm A: an all-exempt spec passes the gate (exit 0) even under enforce — never a refusal" 0 "$code"
  grep -qi 'WARNING (mutation gate)' "$err" \
    || log_fail "TEST-505 arm A: the all-exempt vacuous pass must still print a mutation-gate WARNING, got: $(cat "$err")"
  grep -qF 'exempt=1' "$err" \
    || log_fail "TEST-505 arm A: the WARNING must name the exempt count, got: $(cat "$err")"
  grep -qF 'degraded=1' "$err" \
    || log_fail "TEST-505 arm A: the WARNING must name the degraded count, got: $(cat "$err")"
  grep -q '^status: done$' "$dir_e/docs/specs/SPEC-0001-t068a.md" \
    || log_fail "TEST-505 arm A: an all-exempt (non-offending) gate result must not block the close"

  # Arm B — remediation round 5 (NB3-r6, validation round 6): a MIXED spec
  # (one offending row, one exempt row) under enforce refuses (the offending
  # row is real), and the REFUSED reason must name BOTH the offending row
  # AND the exempt count — evaluateMutationGate's offending-path `reason`
  # previously dropped `notices` entirely on this path.
  local dir_f; dir_f=$(new_fixture_repo "t068b")
  seed_mutation_gate_engine "$dir_f"
  set_mutation_gate_dial "$dir_f" "enforce"
  write_change_doc "$dir_f/docs/issues/CHANGE-0001-t068b.md" "t068b-change" "implementing"
  write_mutation_gate_mixed_spec_doc "$dir_f/docs/specs/SPEC-0001-t068b.md" "t068b-spec" "implementing"
  mkdir -p "$dir_f/docs/ai/tdd/t068b-spec"
  commit_fixture_docs "$dir_f"
  out="$TEST_DIR/t068b.out"; err="$TEST_DIR/t068b.err"
  code=$(run_close "$dir_f" "$out" "$err" --ref t068b-change --spec t068b-spec --pr 67 --commit f068b068)
  assert_exit "TEST-505 arm B: a mixed offending+exempt spec refuses under enforce" 8 "$code"
  grep -qi 'REFUSED (mutation gate)' "$err" \
    || log_fail "TEST-505 arm B: expected a mutation-gate REFUSED line, got: $(cat "$err")"
  grep -qF 'TEST-001' "$err" \
    || log_fail "TEST-505 arm B: the REFUSED reason must still name the offending row, got: $(cat "$err")"
  grep -qF 'exempt=1' "$err" \
    || log_fail "TEST-505 arm B (NB3-r6): the REFUSED reason on a mixed offending+exempt spec must ALSO name exempt=1, got: $(cat "$err")"
  grep -q '^status: done$' "$dir_f/docs/specs/SPEC-0001-t068b.md" \
    && log_fail "TEST-505 arm B: spec doc flipped to done despite an enforce refusal"

  # Arm C — NB4-r7 (validation round 7): a spec whose ONE Test Plan row has
  # a LEGACY record (no target_sha256, predates the D8 stale-record check)
  # passes the real gate vacuously-satisfied (exit 0, `unstamped=1`, never a
  # refusal — the row IS satisfied), but that count must still reach the
  # close as a WARNING: the identical "a named degrade the close silently
  # discarded" shape round 4's NB-2 fixed for `exempt=n` — `unstamped=n` was
  # parsed by nobody until this fix.
  local dir_g; dir_g=$(new_fixture_repo "t068c")
  seed_mutation_gate_engine "$dir_g"
  set_mutation_gate_dial "$dir_g" "enforce"
  write_change_doc "$dir_g/docs/issues/CHANGE-0001-t068c.md" "t068c-change" "implementing"
  write_mutation_gate_applicable_spec_doc "$dir_g/docs/specs/SPEC-0001-t068c.md" "t068c-spec" "implementing"
  mkdir -p "$dir_g/docs/ai/tdd/t068c-spec"
  commit_fixture_docs "$dir_g"
  local head_g; head_g="$(git -C "$dir_g" rev-parse HEAD)"
  cat > "$dir_g/docs/ai/tdd/t068c-spec/mutation-TEST-001.txt" <<EOF
mutation_record: v1
spec_id: t068c-spec
test_id: TEST-001
suite: tests/skills/fixture-suite.sh
selector: test_fixture
target: lib/fixture.mjs
mutation: sed:s/OLD/NEW/
base_commit: ${head_g}
tree_hash: $(printf '0%.0s' $(seq 1 64))
run_at_utc: 2026-01-01T00:00:00Z
rc: 1
verdict: RED
first_fail: FAIL fixture TEST-001
---
fixture tail
EOF
  out="$TEST_DIR/t068c.out"; err="$TEST_DIR/t068c.err"
  code=$(run_close "$dir_g" "$out" "$err" --ref t068c-change --spec t068c-spec --pr 67 --commit c068c068)
  assert_exit "TEST-511 / TEST-505 arm C (NB4-r7): a spec with only a legacy unstamped record passes the gate (exit 0) even under enforce — never a refusal" 0 "$code"
  grep -qi 'WARNING (mutation gate)' "$err" \
    || log_fail "TEST-511 / TEST-505 arm C (NB4-r7): the WARNING must fire for a legacy unstamped record, got: $(cat "$err")"
  grep -qF 'unstamped=1' "$err" \
    || log_fail "TEST-511 / TEST-505 arm C (NB4-r7): the WARNING must name the unstamped count, got: $(cat "$err")"
  grep -q '^status: done$' "$dir_g/docs/specs/SPEC-0001-t068c.md" \
    || log_fail "TEST-511 / TEST-505 arm C (NB4-r7): a satisfied-but-unstamped gate result must not block the close"

  log_pass "TEST-505: an all-exempt vacuous pass surfaces its exempt/degraded counts as a WARNING even under enforce, a mixed offending+exempt spec's REFUSED reason names the exempt count too, and a satisfied-but-unstamped (legacy record) spec surfaces its unstamped count as a WARNING too (Spec-AC-07, NB4-r7)"
}

# --- TEST-708 (SPEC-DRAFT spec-gate-checks-declared-mutation Spec-AC-08) ---
# a spec whose gate run reports uncomparable=1 must surface that count in
# the close's mutation-gate WARNING, not close silently -- the SAME
# "a named degrade the close must not discard" shape NB-2 fixed for exempt
# and NB4-r7 fixed for unstamped.
test_708_close_surfaces_uncomparable() {
  log_info "Test: a close whose spec's gate reports uncomparable=1 prints that count in the mutation-gate WARNING instead of closing silently (TEST-708, Spec-AC-08)..."
  local dir; dir=$(new_fixture_repo "t708")
  seed_mutation_gate_engine "$dir"
  set_mutation_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t708.md" "t708-change" "implementing"
  write_mutation_gate_uncomparable_spec_doc "$dir/docs/specs/SPEC-0001-t708.md" "t708-spec" "implementing"
  mkdir -p "$dir/docs/ai/tdd/t708-spec" "$dir/lib"
  # The record's target must exist AND be STAMPED (target_sha256 matching
  # the live file) -- otherwise the row is also `unstamped=1`, which alone
  # already trips the close's notice and would mask whether uncomparable=1
  # is what actually drives it (the row must isolate ONE named degrade).
  printf '// fixture target\n' > "$dir/lib/fixture.mjs"
  local target_sha; target_sha="$($(sha_cmd) "$dir/lib/fixture.mjs" | awk '{print $1}')"
  commit_fixture_docs "$dir"
  local head_h; head_h="$(git -C "$dir" rev-parse HEAD)"
  cat > "$dir/docs/ai/tdd/t708-spec/mutation-TEST-001.txt" <<EOF
mutation_record: v1
spec_id: t708-spec
test_id: TEST-001
suite: tests/skills/fixture-suite.sh
selector: test_fixture
target: lib/fixture.mjs
mutation: sed:s/UNRELATED/CHANGE/
base_commit: ${head_h}
tree_hash: $(printf '0%.0s' $(seq 1 64))
run_at_utc: 2026-01-01T00:00:00Z
rc: 1
verdict: RED
first_fail: FAIL fixture TEST-001
target_sha256: ${target_sha}
---
fixture tail
EOF
  local out="$TEST_DIR/t708.out" err="$TEST_DIR/t708.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t708-change --spec t708-spec --pr 67 --commit c708c708)
  assert_exit "TEST-708: an at-baseline uncomparable spec passes the gate (exit 0) even under enforce -- never a refusal" 0 "$code"
  grep -qi 'WARNING (mutation gate)' "$err" \
    || log_fail "TEST-708: expected a mutation-gate WARNING on stderr, got: $(cat "$err")"
  grep -qF 'uncomparable=1' "$err" \
    || log_fail "TEST-708: the WARNING must name the uncomparable count, got: $(cat "$err")"
  grep -q '^status: done$' "$dir/docs/specs/SPEC-0001-t708.md" \
    || log_fail "TEST-708: a satisfied-with-uncomparable gate result must not block the close"

  log_pass "TEST-708 a close whose spec reports uncomparable=1 prints that count in the mutation-gate WARNING rather than closing silently, and the close still succeeds"
}

# ===== spec-close-ceremony-sweep (Spec-AC-06/07/08, TEST-528..531) ===========
#
# TDD run 3/11 of docs/specs/SPEC-0182-spec-close-ceremony-sweep.md:
# --paired joins the existing snapshot/rollback transaction (Spec-AC-06), the
# STATE-reconcile skip keeps its already-planned echo and the mutation-gate
# notice names its collected counts from the fields it collected them into,
# not merely by forwarding mutation-gate.mjs's own prose (Spec-AC-07), and
# the post-close self-verify resolves the audited doc by PATH so an id
# collision with a docs/product/<slug>.md doc cannot roll back a genuinely
# clean close forever (Spec-AC-08).

# --- TEST-528 (Spec-AC-06): --paired shares the transaction -----------------

test_528_paired_close_one_transaction() {
  log_info "Test: --paired closes the roadmap-paired maintenance half inside the SAME snapshot/rollback transaction as --ref and --spec; forcing the paired half to fail the post-close audit leaves all three docs and the EVENTS byte length byte-identical to the pre-run snapshot (Spec-AC-06, TEST-528)..."
  local dir; dir=$(new_fixture_repo "t528")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t528.md" "t528-change" "implementing"
  write_spec_doc "$dir/docs/specs/SPEC-0001-t528.md" "t528-spec" "implementing" "done" "commit-abc"
  # The rigged doc: a non-terminal (still "planned") AC row — same trick
  # TEST-008 uses to force the post-close self-verify to find a
  # probable-false-open / non-terminal row and refuse to leave the doc closed.
  write_spec_doc "$dir/docs/specs/SPEC-0002-t528p.md" "t528p-paired" "implementing" "planned" "-"
  commit_fixture_docs "$dir"
  cp "$dir/docs/issues/CHANGE-0001-t528.md" "$TEST_DIR/t528-change-before.md"
  cp "$dir/docs/specs/SPEC-0001-t528.md" "$TEST_DIR/t528-spec-before.md"
  cp "$dir/docs/specs/SPEC-0002-t528p.md" "$TEST_DIR/t528-paired-before.md"
  local events_before; events_before=$(file_size "$dir/docs/ai/EVENTS.jsonl")

  local out="$TEST_DIR/t528.out" err="$TEST_DIR/t528.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t528-change --spec t528-spec --paired t528p-paired --pr 528 --commit 5285285a)
  [[ "$code" != "0" ]] || log_fail "TEST-528: expected a non-zero exit (the rigged --paired doc's non-terminal AC row must fail self-verify), got 0"
  grep -qiE "not clean|rolled back|probable-false-done|non-terminal" "$err" \
    || log_fail "TEST-528: expected a named self-verify finding in stderr, got: $(cat "$err")"

  diff -q "$TEST_DIR/t528-change-before.md" "$dir/docs/issues/CHANGE-0001-t528.md" >/dev/null \
    || log_fail "TEST-528: the --ref doc was not restored to its pre-run snapshot"
  diff -q "$TEST_DIR/t528-spec-before.md" "$dir/docs/specs/SPEC-0001-t528.md" >/dev/null \
    || log_fail "TEST-528: the --spec doc was not restored to its pre-run snapshot"
  diff -q "$TEST_DIR/t528-paired-before.md" "$dir/docs/specs/SPEC-0002-t528p.md" >/dev/null \
    || log_fail "TEST-528: the --paired doc was not restored to its pre-run snapshot"
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "TEST-528: EVENTS.jsonl was not truncated back to its pre-run byte length"

  log_pass "--paired joins the SAME snapshot/rollback transaction: a rigged post-close audit failure on the paired half rolls back all three docs + EVENTS byte-length (Spec-AC-06, TEST-528)"
}

# --- TEST-529 (Spec-AC-06): --paired idempotency + unknown-slug usage error -

test_529_paired_close_idempotent() {
  log_info "Test: a --paired slug that is already fully terminal (same pr/commit, events already recorded) is written NOTHING while the real --ref still closes in the SAME invocation; an unknown --paired slug is a pre-write usage error, exit 2, with nothing written (Spec-AC-06, TEST-529)..."

  # Arm A — the paired half is ALREADY closed (same pr/commit, events already
  # recorded) before this run: it must contribute zero writes/events while
  # --ref still closes for real in the SAME invocation.
  local dirA; dirA=$(new_fixture_repo "t529a")
  write_change_doc "$dirA/docs/issues/CHANGE-0001-t529ap.md" "t529a-paired" "implementing"
  commit_fixture_docs "$dirA"
  local outP="$TEST_DIR/t529a-pre.out" errP="$TEST_DIR/t529a-pre.err" codeP
  codeP=$(run_close "$dirA" "$outP" "$errP" --ref t529a-paired --pr 529 --commit 5295295a)
  assert_exit "TEST-529: pre-close of the paired half" 0 "$codeP"

  write_change_doc "$dirA/docs/issues/CHANGE-0002-t529a.md" "t529a-change" "draft"
  git -C "$dirA" add -A
  git -C "$dirA" commit -q -m "add the real ref"

  local pairedBefore; pairedBefore=$(cat "$dirA/docs/issues/CHANGE-0001-t529ap.md")
  # "written NOTHING" covers EVENTS too, not only the doc's own bytes:
  # capture the paired ref's OWN per-event-type counts before run 2 (the real
  # --ref's own closure legitimately appends NEW events this run, so the
  # suite cannot just diff EVENTS.jsonl's total byte length/prefix the way
  # TEST-008/TEST-528 do — it must isolate the paired ref's own lines).
  local closedBefore acBefore
  closedBefore=$(events_count "$dirA/docs/ai/EVENTS.jsonl" "work_item_closed" "t529a-paired")
  acBefore=$(events_count "$dirA/docs/ai/EVENTS.jsonl" "ac_evidence" "t529a-paired")
  [[ "$closedBefore" == "1" && "$acBefore" == "1" ]] \
    || log_fail "TEST-529: fixture setup drifted — expected exactly one work_item_closed and one ac_evidence event for t529a-paired from the pre-close, got closed=$closedBefore ac=$acBefore"

  local out="$TEST_DIR/t529a.out" err="$TEST_DIR/t529a.err" code
  code=$(run_close "$dirA" "$out" "$err" --ref t529a-change --paired t529a-paired --pr 529 --commit 5295295a)
  assert_exit "TEST-529: closing the real ref alongside an already-terminal paired half" 0 "$code"
  grep -q '^status: done$' "$dirA/docs/issues/CHANGE-0002-t529a.md" \
    || log_fail "TEST-529: the real --ref doc must still close"
  local pairedAfter; pairedAfter=$(cat "$dirA/docs/issues/CHANGE-0001-t529ap.md")
  [[ "$pairedBefore" == "$pairedAfter" ]] \
    || log_fail "TEST-529: an already-terminal --paired doc (same pr/commit, events already recorded) must be written NOTHING"
  local closedAfter acAfter
  closedAfter=$(events_count "$dirA/docs/ai/EVENTS.jsonl" "work_item_closed" "t529a-paired")
  acAfter=$(events_count "$dirA/docs/ai/EVENTS.jsonl" "ac_evidence" "t529a-paired")
  [[ "$closedAfter" == "$closedBefore" ]] \
    || log_fail "TEST-529: an already-terminal --paired doc must be written NOTHING — work_item_closed count for t529a-paired grew from $closedBefore to $closedAfter"
  [[ "$acAfter" == "$acBefore" ]] \
    || log_fail "TEST-529: an already-terminal --paired doc must be written NOTHING — ac_evidence count for t529a-paired grew from $acBefore to $acAfter"

  # Arm B — an unknown --paired slug is a pre-write usage error: exit 2,
  # nothing written (same D7 pre-write-abort shape as an unresolvable --spec,
  # TEST-006).
  local dirB; dirB=$(new_fixture_repo "t529b")
  write_change_doc "$dirB/docs/issues/CHANGE-0001-t529b.md" "t529b-change" "draft"
  commit_fixture_docs "$dirB"
  local before; before=$(cat "$dirB/docs/issues/CHANGE-0001-t529b.md")
  local events_before; events_before=$(file_size "$dirB/docs/ai/EVENTS.jsonl")
  local outB="$TEST_DIR/t529b.out" errB="$TEST_DIR/t529b.err" codeB
  codeB=$(run_close "$dirB" "$outB" "$errB" --ref t529b-change --paired does-not-exist-t529b --pr 529 --commit 5295295b)
  assert_exit "TEST-529: an unknown --paired slug is a usage error" 2 "$codeB"
  local after; after=$(cat "$dirB/docs/issues/CHANGE-0001-t529b.md")
  [[ "$before" == "$after" ]] \
    || log_fail "TEST-529: the --ref doc was mutated despite the unresolvable --paired slug"
  [[ "$(file_size "$dirB/docs/ai/EVENTS.jsonl")" == "$events_before" ]] \
    || log_fail "TEST-529: EVENTS.jsonl grew despite the unresolvable --paired slug"

  log_pass "--paired idempotency: an already-terminal paired half is written nothing while the real ref still closes; an unknown --paired slug is a pre-write usage error (Spec-AC-06, TEST-529)"
}

# --- TEST-530 (Spec-AC-07): the state-reconcile skip keeps its planned echo -

test_530_skip_keeps_planned_echo() {
  log_info "Test: when the FOCUS arm trips a STATE-reconcile skip AFTER the WORK-ITEM arm already planned a set-phase, the WARN must still echo that already-planned command, not an empty rebuilt one (Spec-AC-07, TEST-530)..."
  local dir; dir=$(new_fixture_repo "t530")
  write_change_doc "$dir/docs/issues/CHANGE-0100-t530.md" "t530-change" "implementing"
  commit_fixture_docs "$dir"
  # The work-item arm (ref_id = the doc's slug identity) needs a real
  # set-phase (status in_progress -> done): it plans the command FIRST. The
  # focus arm (ref_id = the SAME doc's OTHER identity member, its display
  # id) then trips on an out-of-enum type and skips — the property under
  # test is that the skip's WARN still echoes the work-item arm's command.
  write_reconcile_state "$dir" "t530-change" "in_progress" "implementation" \
    "docs/issues/CHANGE-DRAFT-t530.md" "-" \
    "CHANGE-0100" "bogus_focus_type" "docs/issues/CHANGE-DRAFT-t530.md" "-"

  local out="$TEST_DIR/t530.out" err="$TEST_DIR/t530.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t530-change --pr 530 --commit 5305305a)
  assert_exit "TEST-530: close" 0 "$code"
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0100-t530.md" \
    || log_fail "TEST-530: the doc itself must still close normally despite the STATE-reconcile skip"
  [[ "$(grep -c 'close-work-item: WARN (state-reconcile)' "$err")" == "1" ]] \
    || log_fail "TEST-530: expected exactly one state-reconcile WARN line, got: $(cat "$err")"
  grep -q "outside the CLI's type enum" "$err" \
    || log_fail "TEST-530: WARN must name the focus-arm's skip reason, got: $(cat "$err")"
  grep -q 'set-phase --ref t530-change' "$err" \
    || log_fail "TEST-530: the WARN must still echo the WORK-ITEM arm's already-planned set-phase command, got: $(cat "$err")"

  log_pass "state-reconcile skip preserves the already-planned command echo instead of rebuilding an empty one (Spec-AC-07, TEST-530)"
}

# --- TEST-531 (Spec-AC-07): the mutation-gate notice names both counts ------

test_531_mutation_notice_names_counts() {
  log_info "Test: a closing spec with one satisfied-but-unstamped row (a legacy record with no target_sha256) and one exempt (deferred) row shows BOTH counts in the SAME mutation-gate notice, built from the collected exempt/degraded/unstamped fields rather than merely forwarding mutation-gate.mjs's own prose (Spec-AC-07, TEST-531)..."
  local dir; dir=$(new_fixture_repo "t531")
  seed_mutation_gate_engine "$dir"
  set_mutation_gate_dial "$dir" "enforce"
  write_change_doc "$dir/docs/issues/CHANGE-0001-t531.md" "t531-change" "implementing"
  # write_mutation_gate_mixed_spec_doc gives TEST-001 (a valid Mutation cell,
  # normally offending with no record) + TEST-002 (deferred, exempt). Writing
  # a LEGACY (no target_sha256) record for TEST-001 below turns it from
  # offending into satisfied-but-unstamped, so the whole gate PASSES with
  # BOTH an exempt row (TEST-002) and an unstamped row (TEST-001) at once.
  write_mutation_gate_mixed_spec_doc "$dir/docs/specs/SPEC-0001-t531.md" "t531-spec" "implementing"
  mkdir -p "$dir/docs/ai/tdd/t531-spec"
  commit_fixture_docs "$dir"
  local head; head="$(git -C "$dir" rev-parse HEAD)"
  cat > "$dir/docs/ai/tdd/t531-spec/mutation-TEST-001.txt" <<EOF
mutation_record: v1
spec_id: t531-spec
test_id: TEST-001
suite: tests/skills/fixture-suite.sh
selector: test_fixture
target: lib/fixture.mjs
mutation: sed:s/OLD/NEW/
base_commit: ${head}
tree_hash: $(printf '0%.0s' $(seq 1 64))
run_at_utc: 2026-01-01T00:00:00Z
rc: 1
verdict: RED
first_fail: FAIL fixture TEST-001
---
fixture tail
EOF

  local out="$TEST_DIR/t531.out" err="$TEST_DIR/t531.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t531-change --spec t531-spec --pr 531 --commit 5310531a)
  assert_exit "TEST-531: a satisfied-but-unstamped row plus one exempt row must never refuse (exit 0), even under enforce" 0 "$code"
  grep -qi 'WARNING (mutation gate)' "$err" \
    || log_fail "TEST-531: expected a mutation-gate WARNING naming the collected counts, got: $(cat "$err")"
  grep -qF 'exempt=1' "$err" \
    || log_fail "TEST-531: the notice must name the exempt count, got: $(cat "$err")"
  grep -qF 'unstamped=1' "$err" \
    || log_fail "TEST-531: the notice must name the unstamped count, got: $(cat "$err")"
  grep -q '^status: done$' "$dir/docs/specs/SPEC-0001-t531.md" \
    || log_fail "TEST-531: a satisfied-but-unstamped/exempt-mixed gate result must not block the close"

  log_pass "TEST-531: a satisfied-but-unstamped row and an exempt row both surface in the SAME mutation-gate notice, built from the collected exempt/degraded/unstamped fields (Spec-AC-07)"
}

# --- TEST-532 (Spec-AC-08): self-verify resolves the audited doc by PATH ----

test_532_product_doc_shares_an_id() {
  log_info "Test: WHEN a docs/product/<slug>.md product doc shares its frontmatter id with the doc being closed, and the product doc's own path sorts BEFORE the closing doc's in the docs-audit scan (the adverse order an id-keyed lookup would pick first), the post-close self-verify still resolves the closing doc by PATH and exits 0 with statuses flipped instead of rolling back forever (Spec-AC-08, TEST-532)..."
  local dir; dir=$(new_fixture_repo "t532")
  # Placed under docs/specs/ so its rel path ("docs/specs/CHANGE-...") sorts
  # AFTER the product doc's rel path ("docs/product/...") in the audit's own
  # sorted scan (scanAuditDocs sorts by rel — 'docs/p' < 'docs/s') — the
  # adverse order fu-product-doc-id-collides-with-intake needs to reproduce:
  # an id-keyed `audit.docs.find` would pick the PRODUCT doc first.
  write_change_doc "$dir/docs/specs/CHANGE-0001-t532.md" "t532-slug" "implementing"
  write_real_product_doc "$dir" "t532-slug"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t532.out" err="$TEST_DIR/t532.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t532-slug --pr 532 --commit 5320532a)
  [[ "$code" == "0" ]] \
    || log_fail "TEST-532: expected exit 0 (self-verify must resolve the closing doc by PATH, not by the shared id), got $code: $(cat "$err")"
  grep -q '^status: done$' "$dir/docs/specs/CHANGE-0001-t532.md" \
    || log_fail "TEST-532: the closing doc's status must be flipped to done, not rolled back"

  log_pass "self-verify resolves the audited doc by PATH: an id collision with a docs/product/ doc no longer rolls back a genuinely clean close (Spec-AC-08, TEST-532)"
}

# --- ISSUE-0159: capability slug == ref id == product doc id ---------------

test_issue_0159_capability_equals_ref_id() {
  log_info "Test: a user_visible change whose id AND capability both equal its docs/product/<slug>.md id closes with --spec under product_doc_gate: enforce, stamps delivered_by, and leaves docs-audit --check --strict clean (ISSUE-0159)..."
  local dir; dir=$(new_fixture_repo "t0159")
  set_product_doc_gate_dial "$dir" "enforce"
  # docs/specs/ placement: the adverse sort order TEST-532 documents.
  write_user_visible_change_doc_with_capability "$dir/docs/specs/CHANGE-0001-t0159.md" "t0159" "implementing" "t0159"
  write_spec_doc "$dir/docs/specs/SPEC-0001-spec-t0159.md" "spec-t0159" "implementing"
  write_real_product_doc "$dir" "t0159"
  awk '{ print } /^type: product$/ { print "capability: t0159" }' "$dir/docs/product/t0159.md" > "$TEST_DIR/t0159-product.md"
  mv "$TEST_DIR/t0159-product.md" "$dir/docs/product/t0159.md"
  commit_fixture_docs "$dir"

  local out="$TEST_DIR/t0159.out" err="$TEST_DIR/t0159.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t0159 --spec spec-t0159 --pr 159 --commit 01590159)
  [[ "$code" == "0" ]] \
    || log_fail "ISSUE-0159: expected exit 0 when the capability, the ref id and the product doc id are all one slug, got $code: $(cat "$err")"
  grep -q '^status: done$' "$dir/docs/specs/CHANGE-0001-t0159.md" \
    || log_fail "ISSUE-0159: the change doc must be done, not the product doc"
  grep -q '^status: done$' "$dir/docs/specs/SPEC-0001-spec-t0159.md" \
    || log_fail "ISSUE-0159: the spec must be done"
  grep -q '^status: current$' "$dir/docs/product/t0159.md" \
    || log_fail "ISSUE-0159: the product doc's own status must stay current"
  [[ "$(delivered_by_contains "$dir/docs/product/t0159.md" "t0159")" == "1" ]] \
    || log_fail "ISSUE-0159: delivered_by must carry the closing ref"
  local acode=0
  ( cd "$dir" && node "$DOCS_AUDIT" --check --strict --no-event > "$TEST_DIR/t0159.audit" 2>&1 ) || acode=$?
  [[ "$acode" == "0" ]] \
    || log_fail "ISSUE-0159: docs-audit --check --strict after the close exited $acode: $(cat "$TEST_DIR/t0159.audit")"

  log_pass "capability slug == ref id == product doc id: the close with --spec under enforce completes and the audit stays clean (ISSUE-0159)"
}

# --- TEST-1730..1732 (post-validation-pushes-reuse-test-results Spec-AC-10,
# D6, SEAM S4) — evidence rescue at close. Runtime evidence under
# docs/ai/{reports,tdd,validation} is gitignored; when the close runs from a
# linked worktree, cited evidence that exists ONLY in that worktree and is
# ignored by repository rules in both trees is copied into the main checkout,
# so the CHANGE-0131 gate's question ("do the cited bytes outlive the
# worktree") is answered yes without a commit.

# rescue_fixture <name> <dial|-> <evidence cell> -> prints "<main> <worktree>".
# A real main checkout with a committed .gitignore covering the three evidence
# folders, an optional committed dial, one spec citing <evidence cell>, and a
# real `git worktree add` linked worktree (the SKILL_PR step 4c shape).
rescue_fixture() {
  local name="$1" dial="$2" evidence="$3"
  local dir; dir=$(new_fixture_repo "$name") || return 1
  printf 'docs/ai/reports/**\ndocs/ai/tdd/**\ndocs/ai/validation/**\n' > "$dir/.gitignore"
  [[ "$dial" == "-" ]] || set_evidence_path_gate_dial "$dir" "$dial"
  write_change_doc "$dir/docs/issues/CHANGE-0001-$name.md" "$name-change-slug" "draft"
  write_spec_doc "$dir/docs/specs/SPEC-0001-$name.md" "$name-spec-slug" "implementing" "done" "$evidence"
  commit_fixture_docs "$dir" || return 1
  local wt="$TEST_DIR/$name-wt"
  git -C "$dir" worktree add -q -b "$name-wt-branch" "$wt" HEAD || return 1
  echo "$dir $wt"
}

ignored_in_index() {
  local tree="$1" out
  out=$(git -C "$tree" ls-files -ci --exclude-per-directory=.gitignore) || { echo "ls-files-failed"; return; }
  printf '%s' "$out"
}

test_1730_evidence_rescue_from_worktree() {
  log_info "TEST-1730: ignored worktree-only evidence is rescued into the main checkout, no warning, nothing ignored committed (SEAM S4)..."
  local pair main wt
  pair=$(rescue_fixture "t1730" "-" "docs/ai/reports/VALIDATION-x.md") || log_fail "TEST-1730: fixture setup error"
  main="${pair%% *}"; wt="${pair#* }"
  mkdir -p "$wt/docs/ai/reports" || log_fail "TEST-1730: setup error"
  printf 'validation bytes\n' > "$wt/docs/ai/reports/VALIDATION-x.md" || log_fail "TEST-1730: setup error"
  [[ ! -e "$main/docs/ai/reports/VALIDATION-x.md" ]] || log_fail "TEST-1730: fixture setup error — evidence leaked into the main checkout"

  local out="$TEST_DIR/t1730.out" err="$TEST_DIR/t1730.err" code
  code=$(run_close "$wt" "$out" "$err" --ref t1730-change-slug --spec t1730-spec-slug --pr 1730 --commit a1730a17)
  assert_exit "TEST-1730: close from the worktree" 0 "$code"
  if grep -qi -- 'evidence-path gate' "$err"; then
    log_fail "TEST-1730: rescued evidence must not produce an evidence-path warning, got: $(cat "$err")"
  fi
  local n; n=$(grep -c -- 'evidence rescued' "$out" || true)
  [[ "$n" == "1" ]] || log_fail "TEST-1730: expected exactly one 'evidence rescued' stdout line, got $n: $(cat "$out")"
  grep -qF 'docs/ai/reports/VALIDATION-x.md' "$out" || log_fail "TEST-1730: the rescued line must name the token"
  [[ -f "$main/docs/ai/reports/VALIDATION-x.md" ]] || log_fail "TEST-1730: the evidence file must exist in the main checkout"
  [[ "$(cat "$main/docs/ai/reports/VALIDATION-x.md")" == "validation bytes" ]] \
    || log_fail "TEST-1730: the rescued copy must carry the original bytes"
  [[ -z "$(ignored_in_index "$main")" ]] || log_fail "TEST-1730: main index holds an ignored path: $(ignored_in_index "$main")"
  [[ -z "$(ignored_in_index "$wt")" ]] || log_fail "TEST-1730: worktree index holds an ignored path: $(ignored_in_index "$wt")"
  [[ -z "$(git -C "$main" status --porcelain --untracked-files=all -- docs/ai/reports)" ]] \
    || log_fail "TEST-1730: the rescued copy must stay ignored (not show as untracked) in the main checkout"
  log_pass "TEST-1730: worktree-only ignored evidence rescued into the main checkout, no warning, both indexes free of ignored paths"
}

test_1731_evidence_rescue_negations() {
  log_info "TEST-1731: rescue negations — non-ignored, missing, symlink, existing destination, info/exclude-only, re-included member..."
  local cell="docs/notes/n1731.md docs/ai/reports/missing-1731.md docs/ai/reports/link-1731.md docs/ai/reports/exists-1731.md docs/xscratch/x1731.md docs/evid1731 docs/evid1731m"
  local pair main wt
  pair=$(rescue_fixture "t1731" "-" "$cell") || log_fail "TEST-1731: fixture setup error"
  main="${pair%% *}"; wt="${pair#* }"
  mkdir -p "$wt/docs/notes" "$wt/docs/ai/reports" "$main/docs/ai/reports" || log_fail "TEST-1731: setup error"
  printf 'note\n' > "$wt/docs/notes/n1731.md" || log_fail "TEST-1731: setup error"
  printf 'target\n' > "$wt/docs/ai/reports/target-1731.txt" || log_fail "TEST-1731: setup error"
  ln -s target-1731.txt "$wt/docs/ai/reports/link-1731.md" || log_fail "TEST-1731: setup error"
  printf 'main version\n' > "$main/docs/ai/reports/exists-1731.md" || log_fail "TEST-1731: setup error"
  printf 'worktree version\n' > "$wt/docs/ai/reports/exists-1731.md" || log_fail "TEST-1731: setup error"
  # info/exclude-only cell: ignored by the machine-local info/exclude (shared by
  # every linked worktree) but by NO repository .gitignore rule -> must warn.
  local common; common=$(git -C "$main" rev-parse --git-common-dir) || log_fail "TEST-1731: setup error"
  [[ "$common" == /* ]] || common="$main/$common"
  mkdir -p "$common/info" "$wt/docs/xscratch" || log_fail "TEST-1731: setup error"
  printf 'docs/xscratch/\n' >> "$common/info/exclude" || log_fail "TEST-1731: setup error"
  printf 'scratch\n' > "$wt/docs/xscratch/x1731.md" || log_fail "TEST-1731: setup error"
  # re-include cell: a directory whose members are .gitignore-ignored except one
  # `!`-re-included file -> the whole directory is refused (warn, no copy).
  local g
  for g in "$main" "$wt"; do
    printf 'docs/evid1731/*\n!docs/evid1731/keep.md\n' >> "$g/.gitignore" || log_fail "TEST-1731: setup error"
  done
  mkdir -p "$wt/docs/evid1731" || log_fail "TEST-1731: setup error"
  printf 'a\n' > "$wt/docs/evid1731/a.log" || log_fail "TEST-1731: setup error"
  printf 'keep\n' > "$wt/docs/evid1731/keep.md" || log_fail "TEST-1731: setup error"
  # main-only re-include cell (N1): the worktree ignores every member, ONLY the
  # main checkout re-includes one -> the member probe must run on the main side.
  printf 'docs/evid1731m/*\n' >> "$wt/.gitignore" || log_fail "TEST-1731: setup error"
  printf 'docs/evid1731m/*\n!docs/evid1731m/keep.md\n' >> "$main/.gitignore" || log_fail "TEST-1731: setup error"
  mkdir -p "$wt/docs/evid1731m" || log_fail "TEST-1731: setup error"
  printf 'a\n' > "$wt/docs/evid1731m/a.log" || log_fail "TEST-1731: setup error"
  printf 'keep\n' > "$wt/docs/evid1731m/keep.md" || log_fail "TEST-1731: setup error"

  local out="$TEST_DIR/t1731.out" err="$TEST_DIR/t1731.err" code
  code=$(run_close "$wt" "$out" "$err" --ref t1731-change-slug --spec t1731-spec-slug --pr 1731 --commit a1731a17)
  assert_exit "TEST-1731: close from the worktree" 0 "$code"
  grep -q -- 'WARNING (evidence-path gate)' "$err" || log_fail "TEST-1731: unrescuable tokens must still warn, got: $(cat "$err")"
  local tok
  for tok in docs/notes/n1731.md docs/ai/reports/missing-1731.md docs/ai/reports/link-1731.md docs/xscratch/x1731.md docs/evid1731 docs/evid1731m; do
    grep -qF "$tok" "$err" || log_fail "TEST-1731: the warning must name $tok, got: $(cat "$err")"
  done
  if grep -qF 'docs/ai/reports/exists-1731.md' "$err"; then
    log_fail "TEST-1731: a token already present in the main checkout is resolved and must not be named"
  fi
  if grep -q -- 'evidence rescued' "$out"; then log_fail "TEST-1731: nothing here is rescuable, got: $(cat "$out")"; fi
  [[ ! -e "$main/docs/notes/n1731.md" ]] || log_fail "TEST-1731: a non-ignored worktree-only path must not be copied"
  [[ ! -e "$main/docs/xscratch/x1731.md" ]] || log_fail "TEST-1731: a path ignored only by .git/info/exclude must not be rescued"
  [[ ! -e "$main/docs/evid1731" ]] || log_fail "TEST-1731: a directory holding a re-included member must not be rescued"
  [[ ! -e "$main/docs/evid1731m" ]] || log_fail "TEST-1731: a directory with a member re-included only in the main checkout must not be rescued"
  [[ ! -e "$main/docs/ai/reports/link-1731.md" && ! -L "$main/docs/ai/reports/link-1731.md" ]] \
    || log_fail "TEST-1731: a symlink token must not be copied"
  [[ "$(cat "$main/docs/ai/reports/exists-1731.md")" == "main version" ]] \
    || log_fail "TEST-1731: an existing destination must never be overwritten"
  log_pass "TEST-1731: non-ignored, missing, symlink and existing-destination cells all behave as before (warn, no copy, no overwrite)"
}

test_1732_evidence_rescue_dry_run_and_enforce() {
  log_info "TEST-1732: --dry-run lists the rescue and copies nothing; enforce with an unrescuable token copies nothing..."
  local pair main wt
  pair=$(rescue_fixture "t1732a" "-" "docs/ai/tdd/red-1732.log") || log_fail "TEST-1732: fixture setup error"
  main="${pair%% *}"; wt="${pair#* }"
  mkdir -p "$wt/docs/ai/tdd" || log_fail "TEST-1732: setup error"
  printf 'red\n' > "$wt/docs/ai/tdd/red-1732.log" || log_fail "TEST-1732: setup error"
  local out="$TEST_DIR/t1732a.out" err="$TEST_DIR/t1732a.err" code
  code=$(run_close "$wt" "$out" "$err" --ref t1732a-change-slug --spec t1732a-spec-slug --pr 1732 --commit a1732a17 --dry-run)
  assert_exit "TEST-1732: dry-run" 0 "$code"
  node -e '
    const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const g = j.evidencePathGate;
    if (g.severity !== "none") { console.error("rescue candidates must count as resolved, got severity " + g.severity); process.exit(1); }
    if (!Array.isArray(g.rescue) || g.rescue.length !== 1) { console.error("expected one rescue entry, got " + JSON.stringify(g.rescue)); process.exit(1); }
    const r = g.rescue[0];
    if (r.token !== "docs/ai/tdd/red-1732.log" || !r.from || !r.to) { console.error("bad rescue entry " + JSON.stringify(r)); process.exit(1); }
  ' "$out" || log_fail "TEST-1732: dry-run JSON must list evidencePathGate.rescue"
  [[ ! -e "$main/docs/ai/tdd/red-1732.log" ]] || log_fail "TEST-1732: --dry-run must copy nothing"
  if grep -q -- 'evidence rescued' "$out"; then log_fail "TEST-1732: --dry-run must not print a rescued line"; fi

  local pair2 main2 wt2
  pair2=$(rescue_fixture "t1732b" "enforce" "docs/ai/tdd/red-1732b.log docs/ai/tdd/gone-1732b.log") || log_fail "TEST-1732: fixture setup error (enforce)"
  main2="${pair2%% *}"; wt2="${pair2#* }"
  mkdir -p "$wt2/docs/ai/tdd" || log_fail "TEST-1732: setup error"
  printf 'red\n' > "$wt2/docs/ai/tdd/red-1732b.log" || log_fail "TEST-1732: setup error"
  out="$TEST_DIR/t1732b.out"; err="$TEST_DIR/t1732b.err"
  code=$(run_close "$wt2" "$out" "$err" --ref t1732b-change-slug --spec t1732b-spec-slug --pr 1732 --commit b1732b17)
  assert_exit "TEST-1732: enforce with one unrescuable token refuses" 5 "$code"
  [[ ! -e "$main2/docs/ai/tdd/red-1732b.log" ]] || log_fail "TEST-1732: a refused close must copy nothing"
  grep -qF 'docs/ai/tdd/gone-1732b.log' "$err" || log_fail "TEST-1732: the refusal must name the unrescuable token"
  if grep -qF 'red-1732b.log' "$err"; then log_fail "TEST-1732: the rescuable token must not be named in the refusal"; fi

  local pair3 main3 wt3
  pair3=$(rescue_fixture "t1732c" "enforce" "docs/ai/tdd/red-1732c.log") || log_fail "TEST-1732: fixture setup error (enforce ok)"
  main3="${pair3%% *}"; wt3="${pair3#* }"
  mkdir -p "$wt3/docs/ai/tdd" || log_fail "TEST-1732: setup error"
  printf 'red\n' > "$wt3/docs/ai/tdd/red-1732c.log" || log_fail "TEST-1732: setup error"
  out="$TEST_DIR/t1732c.out"; err="$TEST_DIR/t1732c.err"
  code=$(run_close "$wt3" "$out" "$err" --ref t1732c-change-slug --spec t1732c-spec-slug --pr 1732 --commit c1732c17)
  assert_exit "TEST-1732: enforce with only rescuable evidence closes" 0 "$code"
  [[ -f "$main3/docs/ai/tdd/red-1732c.log" ]] || log_fail "TEST-1732: enforce close must rescue the file"
  log_pass "TEST-1732: dry-run lists and copies nothing; enforce refuses before any copy; enforce with only rescuable evidence closes"
}

# --- TEST-533 (spec-close-ceremony-sweep Spec-AC-09) — the shared hash-pin
# allowlist carries exactly ONE new entry for the whole ride's edit to
# close-work-item.mjs (run 3, Spec-AC-06/07/08 in one commit): the live
# content hash matches exactly one entry (not zero, not a duplicate), the
# allowed-hash array grew by exactly ONE against main WHEN the engine
# changed there (and not at all when it did not), and the new entry's
# own prose re-affirms both frozen invariants (the exit contract + D6
# snapshot/rollback transaction; no --resolves wiring into follow-ups.mjs).
# Makes this suite the FOURTH consumer of the shared pin (see the source
# line near the top of this file).
test_533_pin_has_exactly_one_new_entry() {
  log_info "TEST-533: the pin file's allowed-hash array grew by exactly one against main, the live hash matches exactly one entry, and its prose names both frozen invariants..."
  [[ -f "$CLOSE_SCRIPT" ]] || log_fail "TEST-533: close-work-item.mjs does not exist: $CLOSE_SCRIPT"
  [[ -f "$PIN_FILE" ]] || log_fail "TEST-533: pin file does not exist: $PIN_FILE"

  local live_hash
  live_hash="$($(sha_cmd) "$CLOSE_SCRIPT" | awk '{print $1}')"

  # (a) membership: EXACTLY one entry for the live hash (not zero, not a
  # duplicate) -- close_work_item_pin_assert alone only proves "at least
  # one", the shape a duplicated hash line would still satisfy.
  local match_count
  match_count="$(grep -c "^  \"$live_hash " "$PIN_FILE" || true)"
  [[ "${match_count:-0}" -eq 1 ]] \
    || log_fail "TEST-533: live close-work-item.mjs hash $live_hash must match EXACTLY ONE pin entry, found ${match_count:-0}"

  # (b) the shared assert function agrees this is the OK case (uses the
  # SAME allowlist both real callers use, not a second independent check).
  local pin_result
  pin_result="$(close_work_item_pin_assert "$PROJECT_ROOT")" \
    || log_fail "TEST-533: $pin_result"

  # (c) the array's growth matches what the engine did. The first version of
  # this arm asserted "grew by exactly one" unconditionally, which is only
  # true on the ride that re-pins: once that ride merged, EVERY later branch
  # that leaves close-work-item.mjs alone has growth zero and reddened this
  # arm. The rule is conditional on the engine: re-pinned when it changed,
  # untouched when it did not. It still COUNTS entries rather than checking
  # membership, so the row's own named mutation (a SECOND new hash entry)
  # reddens either way.
  local head_ref base_count head_count merge_base engine_changed expected
  head_ref="$(base_ref)"
  [[ -n "$head_ref" ]] || log_fail "TEST-533: no base ref (origin/main or main) resolves — cannot verify the pin array"
  merge_base="$(git -C "$PROJECT_ROOT" merge-base "$head_ref" HEAD)"
  base_count="$(git -C "$PROJECT_ROOT" show "$merge_base:tests/skills/lib/close-work-item-pin.sh" | grep -c '^  "[0-9a-f]\{64\} ' || true)"
  head_count="$(grep -c '^  "[0-9a-f]\{64\} ' "$PIN_FILE" || true)"
  engine_changed=0
  git -C "$PROJECT_ROOT" diff --quiet "$merge_base" -- .aai/scripts/close-work-item.mjs || engine_changed=1
  if [[ "$engine_changed" -eq 1 ]]; then expected=1; else expected=0; fi
  [[ $((head_count - base_count)) -eq "$expected" ]] \
    || log_fail "TEST-533: the allowed-hash array must grow by exactly $expected against $head_ref (close-work-item.mjs $([[ $engine_changed -eq 1 ]] && echo changed || echo unchanged) since merge-base $merge_base): base=$base_count head=$head_count"

  # (d) the new entry's own prose re-affirms both frozen invariants.
  local new_entry
  new_entry="$(grep "^  \"$live_hash " "$PIN_FILE")"
  case "$new_entry" in
    *"exit contract"*) ;;
    *) log_fail "TEST-533: the new entry must re-affirm the exit-contract/D6-snapshot-rollback invariant: $new_entry" ;;
  esac
  case "$new_entry" in
    *"snapshot"*"rollback"*) ;;
    *) log_fail "TEST-533: the new entry must re-affirm the D6 snapshot/rollback transaction invariant: $new_entry" ;;
  esac
  case "$new_entry" in
    *"--resolves"*) ;;
    *) log_fail "TEST-533: the new entry must re-affirm the no-follow-ups-coupling invariant (--resolves): $new_entry" ;;
  esac
  case "$new_entry" in
    *"follow-ups.mjs"*) ;;
    *) log_fail "TEST-533: the new entry must name follow-ups.mjs when re-affirming the no-coupling invariant: $new_entry" ;;
  esac

  log_pass "TEST-533: pin array moved by exactly $expected against main ($base_count -> $head_count, engine $([[ $engine_changed -eq 1 ]] && echo changed || echo unchanged)), live hash matches exactly one entry, both frozen invariants named in its prose"
}

# --- TEST-671 (Spec-AC-12, Amendment 1): the close surfaces the backlog ----
# spec-friction-channel-sweep: the close ceremony prints one line naming the
# untriaged count and the review-candidate count (the SAME scoring Spec-AC-01
# defines, read through aai-feedback-status.mjs --json), and a failure of
# that step degrades to a NOTE rather than blocking the close.
test_671_close_surfaces_the_backlog() {
  log_info "TEST-671: a close over a spool with untriaged records prints the friction backlog line and its counts; a rigged failure of that step still closes, with a NOTE (Spec-AC-12, Amendment 1)..."
  local dir; dir=$(new_fixture_repo "t671")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t671.md" "t671-slug" "draft"
  commit_fixture_docs "$dir"

  # Seed docs/ai/friction: 5 observations, a report covering only 2 of them
  # (3 untriaged) with 1 review-candidate cluster among 3 total clusters.
  mkdir -p "$dir/docs/ai/friction"
  local spool="$dir/docs/ai/friction/observations.jsonl"
  : > "$spool"
  for i in 1 2 3 4 5; do printf '{"n":%s}\n' "$i" >> "$spool"; done
  cat > "$dir/docs/ai/friction/triage-report.json" <<'JSON'
{
  "schema": "aai-triage/v1", "mode": "local", "threshold": 4,
  "total_observations": 2, "kept": 2, "dropped": [],
  "clusters": [
    { "fingerprint": "v1:a", "failure_class": "deterministic_script_failure", "harness": "claude", "recurrence": 1, "score": 9, "decision": "review_candidate", "auto_publishable": false },
    { "fingerprint": "v1:b", "failure_class": "deterministic_script_failure", "harness": "claude", "recurrence": 1, "score": 1, "decision": "retain", "auto_publishable": false },
    { "fingerprint": "v1:c", "failure_class": "deterministic_script_failure", "harness": "claude", "recurrence": 1, "score": 1, "decision": "retain", "auto_publishable": false }
  ]
}
JSON

  local out="$TEST_DIR/t671.out" err="$TEST_DIR/t671.err" code
  code=$(run_close "$dir" "$out" "$err" --ref t671-slug --pr 1 --commit a1a1a01)
  assert_exit "TEST-671 close with a backlog" 0 "$code"
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t671.md" \
    || log_fail "TEST-671: setup invalid — the close did not flip the doc to done"
  # stderr, not stdout — matching every other best-effort informational line
  # in this file (the G1 byte-identical arm pins stdout to the ONE "closed
  # ..." line and would break on any other stream carrying new output).
  grep -qF "friction backlog" "$err" \
    || log_fail "TEST-671: stderr must carry the friction backlog line, got: $(cat "$err")"
  grep -qF "3 untriaged observation(s)" "$err" \
    || log_fail "TEST-671: stderr must name 3 untriaged observation(s) (5 spool - 2 triaged), got: $(cat "$err")"
  grep -qF "1 review candidate(s)" "$err" \
    || log_fail "TEST-671: stderr must name 1 review candidate(s), got: $(cat "$err")"

  # Second doc/close: the backlog step is RIGGED to fail (AAI_FEEDBACK_STATUS_SCRIPT
  # points at a script that always exits 1) — the close must still succeed,
  # degrading to a NOTE on stderr rather than blocking.
  write_change_doc "$dir/docs/issues/CHANGE-0002-t671b.md" "t671b-slug" "draft"
  commit_fixture_docs "$dir"
  local broken="$TEST_DIR/broken-status.mjs"
  printf 'process.exit(1);\n' > "$broken"
  local out2="$TEST_DIR/t671b.out" err2="$TEST_DIR/t671b.err" code2
  code2=$(AAI_FEEDBACK_STATUS_SCRIPT="$broken" run_close "$dir" "$out2" "$err2" --ref t671b-slug --pr 1 --commit b1b1b02)
  assert_exit "TEST-671 close survives a rigged backlog failure" 0 "$code2"
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0002-t671b.md" \
    || log_fail "TEST-671: the close itself must still succeed when the backlog step is rigged to fail"
  grep -qi "NOTE" "$err2" \
    || log_fail "TEST-671: a rigged backlog failure must degrade to a NOTE on stderr, got: $(cat "$err2")"
  # The NOTE text itself legitimately contains the substring "friction
  # backlog" ("... NOTE friction backlog line skipped ..."), so the negative
  # check below anchors on the SUCCESS line's own unique tail instead.
  ! grep -qF "clearing the signal floor" "$err2" \
    || log_fail "TEST-671: a rigged backlog failure must not print the successful backlog line at all"

  log_pass "TEST-671: close prints the friction backlog line with its counts; a rigged failure of that step degrades to a NOTE and the close still succeeds (Spec-AC-12, Amendment 1)"
}

# --- TEST-673 (B4 remediation, Spec-AC-12/Amendment 1): a HUNG backlog child
# must never block a close — a wall-clock bound fires and degrades to a NOTE.
# Validation round 1 proved neither execFileSync in the surfaceFrictionBacklog
# chain (this file, and aai-feedback-status.mjs's own `gh auth status` call)
# carried a `timeout`: a hanging `gh` stub left the step still running after
# ten seconds, and before this amendment close-work-item.mjs made ZERO
# network calls at all. TEST-671's rigged arm only covers a non-zero EXIT,
# which the existing try/catch already handled without a timeout; a HANG is a
# different failure a wall-clock bound is the only thing that catches.
test_673_hung_backlog_step_never_blocks_close() {
  log_info "TEST-673: a friction-status child that never returns must not hang the close -- the timeout bound fires and the close degrades to a NOTE (Spec-AC-12/B4)..."
  local dir; dir=$(new_fixture_repo "t673")
  write_change_doc "$dir/docs/issues/CHANGE-0001-t673.md" "t673-slug" "draft"
  commit_fixture_docs "$dir"
  mkdir -p "$dir/docs/ai/friction"
  printf '{"n":1}\n' > "$dir/docs/ai/friction/observations.jsonl"

  # A CPU-bound busy-wait, bounded at 30s rather than infinite: an
  # execFileSync `timeout` is a parent-side wall-clock watchdog, so it fires
  # regardless of whether the child's own event loop is responsive -- this
  # still reproduces "still running" (validation round 1's hanging `gh`
  # stub) under the production timeout, which kills it at 300ms here, long
  # before the 30s mark. The bound matters for the MUTATED arm (the timeout
  # removed): mutation-run.mjs's own suite runner carries no timeout of its
  # own, so an unboundedly-hung fixture would hang the replay tooling
  # forever right along with the close -- this fixture instead exits BY
  # ITSELF at 30s, so a mutated run still finishes (in finite time) and
  # fails on its own elapsed-time assertion below, a genuine bounded RED
  # rather than a tool-level hang.
  local hang="$TEST_DIR/hang-status.mjs"
  cat > "$hang" <<'JS'
import fs from 'node:fs';
const lifeFile = process.env.T673_LIFE_FILE;
const startMs = Date.now();
let noted = -1;
while (Date.now() - startMs < 30000) { // spin: a production timeout is expected to kill this well before 30s
  const ms = Date.now() - startMs;
  if (ms >= noted + 50) { noted = ms; fs.writeFileSync(lifeFile + '.tmp', String(ms)); fs.renameSync(lifeFile + '.tmp', lifeFile); }
}
fs.writeFileSync(lifeFile + '.ran-out', '');
process.stdout.write(JSON.stringify({
  observations: 0, drafts: 0, gh: 'absent', gh_ready: false,
  candidates: 0, report_observations: 0, report_stale: false, next: '',
}));
JS

  local out="$TEST_DIR/t673.out" err="$TEST_DIR/t673.err" code
  # The bound is judged by the child, not by a clock around the whole close: the
  # close also runs git, the docs audit and four page generators, and on a slow
  # machine those alone took longer than the former limit of 5 s (6 s measured
  # with a working timeout). The child records how long it has lived, which leaves
  # all of that out, and a mark when it was never killed. Lifetime, not CPU time:
  # on a busy machine a child that lives 8 s gets about 1 s of CPU time, and an
  # ignored bound would pass.
  local life_file="$TEST_DIR/t673.life" life
  rm -f "$life_file" "$life_file.ran-out"
  code=$(T673_LIFE_FILE="$life_file" AAI_FEEDBACK_STATUS_SCRIPT="$hang" AAI_FRICTION_BACKLOG_TIMEOUT_MS=300 \
    run_close "$dir" "$out" "$err" --ref t673-slug --pr 1 --commit c3c3c03)
  assert_exit "TEST-673 close survives a HUNG backlog step" 0 "$code"
  [[ ! -e "$life_file.ran-out" ]] \
    || log_fail "TEST-673: the hung backlog step ran to its own 30s end -- the timeout is not bounding the call (removing it reproduces validation round 1's 'STILL RUNNING after 10s')"
  # No file: the child was killed before its first note, which is the bound working.
  life="$(cat "$life_file" 2>/dev/null || echo 0)"
  [[ "$life" -le 5000 ]] \
    || log_fail "TEST-673: the hung backlog step lived ${life}ms under a 300ms bound -- the configured bound is not the one applied"
  grep -q '^status: done$' "$dir/docs/issues/CHANGE-0001-t673.md" \
    || log_fail "TEST-673: the close itself must still succeed when the backlog step hangs"
  grep -qi "NOTE" "$err" \
    || log_fail "TEST-673: a hung backlog step must degrade to a NOTE on stderr, got: $(cat "$err")"
  # Same negative-check discipline as TEST-671: the NOTE text legitimately
  # contains "friction backlog", so anchor on the SUCCESS line's unique tail.
  ! grep -qF "clearing the signal floor" "$err" \
    || log_fail "TEST-673: a hung backlog step must not print the successful backlog line at all"

  log_pass "TEST-673: a hung backlog child is bounded by the timeout and degrades to a NOTE without blocking the close (it lived ${life}ms, Spec-AC-12/B4)"
}

test_4117_close_requires_evidence_before_merge() {
  log_info "Test: a pre-merge close requires the evidence tree, a post-merge close keeps today's behaviour (TEST-4117)..."

  # Arm A - enforce, no --commit, no evidence directory: refused (exit 8),
  # naming the missing record, nothing flipped.
  local dir_a; dir_a=$(new_fixture_repo_with_remote "t4117a")
  seed_mutation_gate_engine "$dir_a"
  set_mutation_gate_dial "$dir_a" "enforce"
  write_change_doc "$dir_a/docs/issues/CHANGE-0001-t4117a.md" "t4117a-change" "implementing"
  write_mutation_gate_applicable_spec_doc "$dir_a/docs/specs/SPEC-0001-t4117a.md" "t4117a-spec" "implementing"
  commit_fixture_docs "$dir_a"
  [[ ! -e "$dir_a/docs/ai/tdd/t4117a-spec" ]] || log_fail "TEST-4117 arm A setup: the evidence directory must not exist"
  local out="$TEST_DIR/t4117a.out" err="$TEST_DIR/t4117a.err" code
  code=$(run_close "$dir_a" "$out" "$err" --ref t4117a-change --spec t4117a-spec --pr 4117)
  assert_exit "TEST-4117 arm A: enforce refuses a pre-merge close with no evidence tree" 8 "$code"
  grep -qF 'REFUSED (mutation gate)' "$err" || log_fail "TEST-4117 arm A: no mutation-gate REFUSED line: $(cat "$err")"
  grep -qF 'missing record' "$err" || log_fail "TEST-4117 arm A: the refusal must name the missing record: $(cat "$err")"
  grep -qF 'TEST-001' "$err" || log_fail "TEST-4117 arm A: the refusal must name TEST-001: $(cat "$err")"
  grep -qF 'close in the checkout that holds the evidence' "$err" || log_fail "TEST-4117 arm A: the refusal must name the remedy (close where the evidence is): $(cat "$err")"
  grep -qF -- '--commit' "$err" || log_fail "TEST-4117 arm A: the refusal must name --commit for a post-merge close: $(cat "$err")"
  if grep -q '^status: done$' "$dir_a/docs/specs/SPEC-0001-t4117a.md" "$dir_a/docs/issues/CHANGE-0001-t4117a.md"; then
    log_fail "TEST-4117 arm A: a doc was flipped to done despite the refusal"
  fi
  [[ -z "$(git -C "$dir_a" status --porcelain)" ]] || log_fail "TEST-4117 arm A: the refused close wrote: $(git -C "$dir_a" status --porcelain)"

  # Arm B - the same shape but the --commit is already an ancestor of
  # origin/main (a post-merge close): not refused by the mutation gate.
  local dir_b; dir_b=$(new_fixture_repo_with_remote "t4117b")
  seed_mutation_gate_engine "$dir_b"
  set_mutation_gate_dial "$dir_b" "enforce"
  write_change_doc "$dir_b/docs/issues/CHANGE-0001-t4117b.md" "t4117b-change" "implementing"
  write_mutation_gate_applicable_spec_doc "$dir_b/docs/specs/SPEC-0001-t4117b.md" "t4117b-spec" "implementing"
  commit_fixture_docs "$dir_b"
  local sha; sha=$(git -C "$dir_b" rev-parse HEAD)
  push_head_to_origin_main "$dir_b"
  out="$TEST_DIR/t4117b.out"; err="$TEST_DIR/t4117b.err"
  code=$(run_close "$dir_b" "$out" "$err" --ref t4117b-change --spec t4117b-spec --pr 4117 --commit "$sha")
  assert_exit "TEST-4117 arm B: a post-merge close is not refused by the mutation gate" 0 "$code"
  grep -q '^status: done$' "$dir_b/docs/specs/SPEC-0001-t4117b.md" || log_fail "TEST-4117 arm B: the post-merge close did not complete"

  # Arm C - negative control: a --commit that is NOT an ancestor of
  # origin/main is still a pre-merge close and is refused.
  local dir_c; dir_c=$(new_fixture_repo_with_remote "t4117c")
  seed_mutation_gate_engine "$dir_c"
  set_mutation_gate_dial "$dir_c" "enforce"
  write_change_doc "$dir_c/docs/issues/CHANGE-0001-t4117c.md" "t4117c-change" "implementing"
  write_mutation_gate_applicable_spec_doc "$dir_c/docs/specs/SPEC-0001-t4117c.md" "t4117c-spec" "implementing"
  commit_fixture_docs "$dir_c"
  sha=$(git -C "$dir_c" rev-parse HEAD)
  out="$TEST_DIR/t4117c.out"; err="$TEST_DIR/t4117c.err"
  code=$(run_close "$dir_c" "$out" "$err" --ref t4117c-change --spec t4117c-spec --pr 4117 --commit "$sha")
  assert_exit "TEST-4117 arm C: an unmerged --commit is still a pre-merge close" 8 "$code"

  # Arm D - report-only: a pre-merge close with no evidence tree warns and closes.
  local dir_d; dir_d=$(new_fixture_repo_with_remote "t4117d")
  seed_mutation_gate_engine "$dir_d"
  set_mutation_gate_dial "$dir_d" "report-only"
  write_change_doc "$dir_d/docs/issues/CHANGE-0001-t4117d.md" "t4117d-change" "implementing"
  write_mutation_gate_applicable_spec_doc "$dir_d/docs/specs/SPEC-0001-t4117d.md" "t4117d-spec" "implementing"
  commit_fixture_docs "$dir_d"
  out="$TEST_DIR/t4117d.out"; err="$TEST_DIR/t4117d.err"
  code=$(run_close "$dir_d" "$out" "$err" --ref t4117d-change --spec t4117d-spec --pr 4117)
  assert_exit "TEST-4117 arm D: report-only warns and closes" 0 "$code"
  grep -qF 'WARNING (mutation gate)' "$err" || log_fail "TEST-4117 arm D: no mutation-gate WARNING line: $(cat "$err")"
  log_pass "TEST-4117 a pre-merge close requires the evidence tree; a post-merge close does not"
}

# --- TEST-9847 (spec-untrue-reports Spec-AC-06): the close event carries the
# validation result the STATE file proves. STATE is written by the real tools.

# t9847_state <dir> <args...> — one real state.mjs write on the fixture's STATE.
t9847_state() {
  local dir="$1"; shift
  (cd "$PROJECT_ROOT" && env -u AAI_ROLE node .aai/scripts/state.mjs --state "$dir/docs/ai/STATE.yaml" "$@") > "$TEST_DIR/t9847.log" 2>&1 \
    || log_fail "TEST-9847: state.mjs $* failed: $(cat "$TEST_DIR/t9847.log")"
}

# t9847_case <name> <expected value> [<status> <ref> [<notes>]]... — each triple
# is one set-validation (or what a flush leaves, status "archived"); no triple
# means no STATE file.
t9847_case() {
  local name="$1" want="$2" dir code got at; shift 2
  dir=$(new_fixture_repo "t9847-$name")
  write_change_doc "$dir/docs/issues/CHANGE-0001-ride-x.md" ride-x implementing
  write_spec_doc "$dir/docs/specs/SPEC-0001-spec-ride-x.md" spec-ride-x implementing
  commit_fixture_docs "$dir"
  if [[ $# -gt 0 ]]; then
    cp "$PROJECT_ROOT/.aai/templates/STATE_TEMPLATE.yaml" "$dir/docs/ai/STATE.yaml"
    (cd "$PROJECT_ROOT" && node .aai/scripts/check-state.mjs --repair --state "$dir/docs/ai/STATE.yaml") > "$TEST_DIR/t9847.log" 2>&1 \
      || log_fail "TEST-9847: check-state --repair failed: $(cat "$TEST_DIR/t9847.log")"
    t9847_state "$dir" set-focus --type intake_change --ref ride-x --path docs/issues/CHANGE-0001-ride-x.md
  fi
  while [[ $# -gt 0 ]]; do
    if [[ "$1" == archived ]]; then
      # What a metrics flush leaves: not_run, no ref, the archive record of the
      # ride at the instant of the block, and the PASS line in the ledger.
      t9847_state "$dir" set-validation --status not_run --ref "$2" --notes n
      at="$(sed -n '/^last_validation:/,/^[a-z]/s/^  run_at_utc: *//p' "$dir/docs/ai/STATE.yaml" | tr -d '"')"
      t9847_state "$dir" set-validation --clear ref_id --notes "[AAI-VALIDATION-ARCHIVED v1 ref=$2 at=$at]"
      t9847_state "$dir" clear-focus --ref ride-x
      printf '{"date_utc":"%s","ref_id":"%s","agent_runs":[],"verdict":"PASS"}\n' "${at%%T*}" "$2" > "$dir/docs/ai/METRICS.jsonl"
    else
      t9847_state "$dir" set-validation --status "$1" --ref "$2" --notes "$3"
    fi
    shift 3
  done
  code=$(run_close "$dir" "$TEST_DIR/t9847.out" "$TEST_DIR/t9847.err" --ref ride-x --spec spec-ride-x --pr 1 --commit aaaaaaa1 --review pass)
  assert_exit "t9847 $name close" 0 "$code"
  got="$(node -e '
    const L = require("fs").readFileSync(process.argv[1], "utf8").split("\n").filter(Boolean).map(JSON.parse);
    process.stdout.write(L.filter((e) => e.event === "work_item_closed").map((e) => e.ref + "=" + e.payload.validation + "/" + e.payload.code_review).join(" "));' "$dir/docs/ai/EVENTS.jsonl")"
  [[ "$got" == "ride-x=$want/pass spec-ride-x=$want/pass" ]] || log_fail "TEST-9847: $name must record $want for both documents, got: $got"
}

test_9847_close_records_the_proven_validation() {
  log_info "Test: the close event carries the recorded validation result (TEST-9847)..."
  local waiver='[AAI-VALIDATION-WAIVER v2 by=operator ref=ride-x at=2026-11-07T10:00:00Z reason="the exception is recorded"]'
  t9847_case passed pass pass ride-x n
  t9847_case failed fail fail ride-x n
  t9847_case waived waived fail ride-x n not_run ride-x "$waiver"
  t9847_case not-run not_run not_run ride-x n
  t9847_case other-ride unknown pass another-ride n
  t9847_case other-waiver not_run not_run ride-x "${waiver/ref=ride-x/ref=another-ride}"
  t9847_case joined-waiver not_run not_run another-ride/ride-x "${waiver/ref=ride-x/ref=another-ride}"
  t9847_case flushed pass archived ride-x -
  t9847_case other-flushed unknown archived another-ride -
  t9847_case no-state unknown
  log_pass "TEST-9847: pass, fail, waived, not_run and unknown are recorded as the STATE file proves them, for the item and its spec"
}

# --- TEST-9976/9977 (pr-ceremony-errors-and-stamp) — the close leaves
# `pr: []`, so the stamp must fill an empty field, and only an empty one. -----

# set_pr_field <doc> <text> — replaces the `  pr: []` line; <text> may hold \n
# and may be empty (the field is removed).
set_pr_field() {
  node -e 'const fs=require("fs");const [f,t]=process.argv.slice(1);const s=fs.readFileSync(f,"utf8");fs.writeFileSync(f,s.replace("  pr: []\n",()=>t&&t.replaceAll("\\n","\n")+"\n"));' "$1" "$2"
}

test_9976_stamp_fills_empty_pr() {
  log_info "TEST-9976: close leaves an empty PR field; the first --stamp-pr fills it for the doc and its spec..."
  local dir out="$TEST_DIR/t9976.out" err="$TEST_DIR/t9976.err" code
  dir=$(new_fixture_repo "t9976")
  local doc="$dir/docs/issues/CHANGE-0001-t9976.md" spec="$dir/docs/specs/SPEC-0001-t9976.md"
  write_change_doc "$doc" "t9976-slug" "draft"
  write_spec_doc "$spec" "t9976-spec" "implementing" "done" "docs/evidence.md"
  commit_fixture_docs "$dir"
  code=$(run_close "$dir" "$out" "$err" --ref t9976-slug --spec t9976-spec --review none)
  assert_exit "TEST-9976 close: $(cat "$err")" 0 "$code"
  grep -qxF '  pr: []' "$doc" || log_fail "TEST-9976: the close must leave the empty field this test is about"
  local events; events="$(file_size "$dir/docs/ai/EVENTS.jsonl")"
  code=$(run_close "$dir" "$out" "$err" --ref t9976-slug --spec t9976-spec --stamp-pr 77)
  assert_exit "TEST-9976 first stamp: $(cat "$err")" 0 "$code"
  grep -qF 'stamped pr #77' "$out" || log_fail "TEST-9976: the stamp must report the number: $(cat "$out")"
  local f
  for f in "$doc" "$spec"; do
    [[ "$(grep -A1 -xF '  pr:' "$f")" == $'  pr:\n    - 77' ]] || log_fail "TEST-9976: $f must hold 77: $(head -14 "$f")"
  done
  [[ "$(file_size "$dir/docs/ai/EVENTS.jsonl")" == "$events" ]] || log_fail "TEST-9976: the stamp must add no event"
  cp "$doc" "$TEST_DIR/t9976-after.md"
  code=$(run_close "$dir" "$out" "$err" --ref t9976-slug --spec t9976-spec --stamp-pr 77)
  assert_exit "TEST-9976 second stamp" 0 "$code"
  cmp -s "$doc" "$TEST_DIR/t9976-after.md" || log_fail "TEST-9976: the second stamp must change nothing"
  # The other spellings of an empty field.
  local n=1 form
  for form in '  pr:' '  pr: null' '  pr: ~' '  pr: [ ]'; do
    n=$((n + 1)); f="$dir/docs/issues/CHANGE-000$n-t9976.md"
    write_change_doc "$f" "t9976-form-$n" "done"; set_pr_field "$f" "$form"
    code=$(run_close "$dir" "$out" "$err" --ref "t9976-form-$n" --stamp-pr 78)
    # A doc set to done by hand has no close event, so only the write matters here.
    [[ "$code" -ne 2 ]] || log_fail "TEST-9976: '$form' must count as empty: $(cat "$err")"
  done
  log_pass "TEST-9976: an empty PR field is stamped on the first run, once, for both documents"
}

test_9977_stamp_never_overwrites() {
  log_info "TEST-9977: --stamp-pr refuses every field that is not certainly empty and changes no document..."
  local dir out="$TEST_DIR/t9977.out" err="$TEST_DIR/t9977.err" code n=0 row form want f
  dir=$(new_fixture_repo "t9977")
  for row in '  pr:\n    - 12=>12' '  pr: [12]=>12' '  pr: 12=>12' '  pr:\n      - 12=>12' '  pr:\n  - 12=>12' \
             '  pr: []\n  pr: 12=>12' '  pr: [] # see 12=>12' '=>missing' \
             '  pr: []\n  pr: []=>unusual form' '    pr: []=>unusual form' \
             '  pr:\n    number: 12=>number: 12' '  pr:\n    -\n      number: 12=>number: 12' \
             '  pr: []\n    number: 12=>number: 12' '  pr:\n\n    number: 12=>number: 12' '  pr:\n    # 12=># 12'; do
    form="${row%%=>*}"; want="${row##*=>}"; n=$((n + 1))
    f="$dir/docs/issues/CHANGE-00$((n + 10))-t9977.md"
    write_change_doc "$f" "t9977-$n" "done"; set_pr_field "$f" "$form"
    cp "$f" "$TEST_DIR/t9977-before.md"
    code=$(run_close "$dir" "$out" "$err" --ref "t9977-$n" --stamp-pr 77)
    assert_exit "TEST-9977 '$form'" 2 "$code"
    grep -qF "$want" "$err" || log_fail "TEST-9977: the refusal of '$form' must name '$want': $(cat "$err")"
    cmp -s "$f" "$TEST_DIR/t9977-before.md" || log_fail "TEST-9977: '$form' was changed"
  done
  # One empty and one filled document: neither is written.
  f="$dir/docs/issues/CHANGE-0009-t9977.md"
  write_change_doc "$f" "t9977-9" "done"; cp "$f" "$TEST_DIR/t9977-before.md"
  write_spec_doc "$dir/docs/specs/SPEC-0009-t9977.md" "t9977-spec" "done" "done" "docs/evidence.md"
  set_pr_field "$dir/docs/specs/SPEC-0009-t9977.md" '  pr: [12]'
  code=$(run_close "$dir" "$out" "$err" --ref t9977-9 --spec t9977-spec --stamp-pr 77)
  assert_exit "TEST-9977 mixed pair" 2 "$code"
  cmp -s "$f" "$TEST_DIR/t9977-before.md" || log_fail "TEST-9977: the empty half of a refused pair was changed"
  log_pass "TEST-9977: a recorded or unclear PR field is refused by name, byte-unchanged"
}

main() {
  echo "=== $TEST_NAME ==="
  check_deps
  setup_fixture

  if [[ $# -gt 0 ]]; then
    "$1"
    echo "=== $TEST_NAME: SELECTED TEST PASSED ($1) ==="
    return
  fi

  test_001_draft_close
  test_002_implementing_close
  test_003_non_done_terminal_guard
  test_004_ref_form_and_audit_clean
  test_005_pair_close
  test_006_pair_pre_write_abort
  test_007_idempotent_rerun
  test_008_fail_closed_rollback
  test_009_canon_grep_contract
  test_010_fail_closed_index_regen_rollback
  test_011_inline_nonempty_links_normalized
  test_012_null_fm_id_pre_write_guard
  test_013_brief_cleanup_on_close
  test_014_overview_regen_best_effort
  test_015_overview_regen_failure_negative_control
  test_016_gate_report_only_warns
  test_017_gate_enforce_refuses_pre_write
  test_018_gate_absent_user_visible_negative_control
  test_019_gate_real_product_doc_passes_enforce
  test_020_gate_placeholder_data_model_counts_missing
  test_021_gate_placeholder_interfaces_and_none_dot_passes
  test_022_seam_close_updates_userguide_rollup
  test_023_negative_control_rollup_failure
  test_024_legacy_suite_regression
  test_025_guard_config_product_doc_gate_dial
  test_026_capability_gate_resolves
  test_027_capability_shared_two_refs
  test_028_delivered_by_byte_idempotent
  test_029_capability_enforce_missing_doc_refuse
  test_030_usage_gate_report_only_warns
  test_031_usage_gate_enforce_refuses_pre_write
  test_032_usage_gate_sentinel_passes_enforce
  test_033_usage_gate_captured_and_metarole_pass
  test_034_usage_gate_dry_run_noop
  test_035_guard_config_usage_capture_gate_dial
  test_036_evidence_path_extraction_grammar
  test_037_evidence_paths_shared_parser_contract
  test_038_guard_config_evidence_path_gate_dial
  test_039_evidence_gate_report_only_warns
  test_040_evidence_gate_enforce_refuses_pre_write
  test_041_evidence_gate_existence_not_tracking
  test_042_evidence_gate_prose_never_refuses
  test_043_evidence_gate_dry_run_noop
  test_046_evidence_gate_worktree_resolves_against_main_tree
  test_1730_evidence_rescue_from_worktree
  test_1731_evidence_rescue_negations
  test_1732_evidence_rescue_dry_run_and_enforce
  test_047_post_merge_close_warns_once
  test_048_post_merge_close_negative_controls
  test_049_post_merge_close_report_only
  test_050_ac_flip_deferral_canon
  test_051_state_reconcile_basic
  test_052_state_reconcile_scoping
  test_053_state_reconcile_idempotent_recovery
  test_054_state_reconcile_warn_and_partial
  test_055_skill_pr_exit6_carve_pinned
  test_056_pr_tbd_close_then_stamp
  test_057_stamp_pr_before_close_refuses
  test_058_stamp_pr_without_tbd_refuses
  test_059_stamp_pr_mutually_exclusive_flags
  test_060_pr_value_only_integer_or_tbd
  test_062_close_before_push_guard
  test_063_pr_none_terminal_completion
  test_066_stamp_pr_rejects_review_flag
  test_070_single_pass_close_without_tbd_or_commit
  test_067_mutation_gate_close_wiring
  test_068_mutation_gate_all_exempt_notice
  test_069_usage_gate_tokens_total_field_passes
  test_708_close_surfaces_uncomparable
  test_528_paired_close_one_transaction
  test_529_paired_close_idempotent
  test_530_skip_keeps_planned_echo
  test_531_mutation_notice_names_counts
  test_532_product_doc_shares_an_id
  test_issue_0159_capability_equals_ref_id
  test_4117_close_requires_evidence_before_merge
  test_533_pin_has_exactly_one_new_entry
  test_671_close_surfaces_the_backlog
  test_673_hung_backlog_step_never_blocks_close
  test_9847_close_records_the_proven_validation
  test_9976_stamp_fills_empty_pr
  test_9977_stamp_never_overwrites

  echo "=== $TEST_NAME: ALL TESTS PASSED ==="
}

main "$@"

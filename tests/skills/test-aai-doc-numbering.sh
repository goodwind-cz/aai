#!/usr/bin/env bash
#
# Test: parallel-safe doc numbering (SPEC-0015 / RFC-0007)
#
# Verifies slug-primary durable doc identity assigned at intake and the
# sequential TYPE-000N display number assigned at the MERGE serialization point
# by the allocator, with the CI/pre-commit no-DRAFT + duplicate-number guards as
# the backstop, and the index generator deriving the display id from `number`.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-doc-numbering"
TEST_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ALLOC_SCRIPT="$PROJECT_ROOT/.aai/scripts/allocate-doc-number.mjs"
# Shared close-work-item.mjs content-hash allowlist (role-verification-guards
# unification, see the lib header): TEST-029 below and
# test-aai-follow-ups.sh TEST-008 both consult this SAME list so their two
# independently frozen invariants on that one file can never silently
# disagree again.
source "$SCRIPT_DIR/lib/close-work-item-pin.sh"

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then
    echo "INFO: keeping fixture at $TEST_DIR"
    return 0
  fi
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then
    rm -rf "$TEST_DIR"
  fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
# `exit 1` here ends the ARM, not the suite: main() runs every arm inside a
# `( )` subshell (see its comment). Before that, this same line aborted the
# whole run at the FIRST failed assertion and every later arm silently never
# executed — the coverage loss was invisible in the output
# (fu-docnumbering-logfail-aborts-suite; measured 2026-08-19, a NEEDS-TRIAGE
# docs-audit stopped the suite at TEST-013 and TEST-014..031 never ran).
# Keep the `exit`: a failed assertion must still stop ITS arm rather than run
# on against fixture state the assertion just proved wrong.
log_fail() { echo "FAIL: $*" >&2; exit 1; }
# check_deps runs OUTSIDE the subshell loop, so a genuine dependency skip still
# ends the whole suite with the framework's 42 contract.
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

assert_file() { [[ -f "$1" ]] || log_fail "Missing file: $1"; }
assert_contains() { grep -qF "$2" "$1" || log_fail "Expected '$2' in $1"; }
assert_not_contains() {
  if grep -qF "$2" "$1"; then log_fail "Did not expect '$2' in $1"; fi
}

extract_section() {
  awk -v want="$2" '
    /^## / { insec = (index($0, want) == 1) }
    insec { print }
  ' "$1"
}

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  [[ -f "$ALLOC_SCRIPT" ]] || log_fail "Allocator script not found: $ALLOC_SCRIPT (RED: not implemented yet)"
  log_pass "Dependencies checked"
}

# Vendor the doc-numbering toolchain into an isolated git repo. Echoes the path.
# CHANGE-0035 / SPEC-0047 D9 back-compat: every fixture gets a REAL bare-repo
# origin (local, zero network) so the new reservation-before-rename step
# succeeds silently in every existing test — no fixture here observes the D4
# provisional-marker fallback, so every pre-existing assertion in this suite
# stays byte-for-byte unmodified (the marker/warning-observing exception in D9
# applies to NO stanza in this file).
setup_iso_repo() {
  local d="$TEST_DIR/iso-$1"
  local bare="$TEST_DIR/origin-$1.git"
  rm -rf "$d" "$bare"
  mkdir -p "$d/.aai/scripts/lib" \
           "$d/docs/rfc" "$d/docs/specs" "$d/docs/issues" \
           "$d/docs/requirements" "$d/docs/releases" "$d/docs/ai"
  cp "$PROJECT_ROOT/.aai/scripts/allocate-doc-number.mjs" "$d/.aai/scripts/" 2>/dev/null || true
  cp "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" "$d/.aai/scripts/"
  # CHANGE-0143: the two spec-path PROJECTION generators the allocator now
  # regenerates at the rename. Vendored into EVERY fixture (not just the new
  # stanzas) so the seam is crossed by the real generators, never a mock.
  cp "$PROJECT_ROOT/.aai/scripts/generate-overview.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/generate-userguide-rollup.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/docs-audit.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/append-event.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/round-budget.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" "$d/.aai/scripts/"
  cp "$PROJECT_ROOT/.aai/scripts/pre-commit-checks.sh" "$d/.aai/scripts/" 2>/dev/null || true
  cp "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs "$d/.aai/scripts/lib/"
  (cd "$d" && git init -q -b main \
     && git config user.email test@example.com \
     && git config user.name "AAI Test")
  printf 'docs/INDEX.audit.md\n' > "$d/.gitignore"
  (cd "$d" && git add .aai .gitignore && git commit -qm "chore: vendor scripts")
  git init -q --bare "$bare"
  (cd "$d" && git remote add origin "$bare")
  printf '%s' "$d"
}

# Seed docs/rfc with RFC-0001..RFC-000N (fully-numbered) and commit on the
# current branch. Arg2 = highest number to create.
seed_rfcs() {
  local d="$1" top="$2" i n
  for i in $(seq 1 "$top"); do
    n="$(printf '%04d' "$i")"
    cat > "$d/docs/rfc/RFC-$n-seed-$i.md" <<MD
---
id: rfc-seed-$i
type: rfc
number: $i
status: done
links:
  pr: []
---
# Seed RFC $i
MD
  done
  (cd "$d" && git add docs/rfc && git commit -qm "docs: seed RFCs up to $top")
}

write_draft() {
  # write_draft <repo> <dir> <PREFIX> <slug>
  local d="$1" dir="$2" prefix="$3" slug="$4"
  cat > "$d/docs/$dir/$prefix-DRAFT-$slug.md" <<MD
---
id: $slug
type: rfc
number: null
status: draft
links:
  pr: []
---
# Draft: $slug
MD
}

# --- TEST-001: deriveSlug + draftFilename -----------------------------------
test_001_slug_and_filename() {
  log_info "TEST-001: deriveSlug cases + draftFilename assembly..."
  local d; d="$(setup_iso_repo t001)"
  cat > "$d/probe.mjs" <<'EOF'
import { deriveSlug, draftFilename } from './.aai/scripts/allocate-doc-number.mjs';
import assert from 'node:assert';
assert.strictEqual(deriveSlug('Parallel-Safe Doc Numbering!'), 'parallel-safe-doc-numbering');
assert.strictEqual(deriveSlug('  Mixed   CASE, punctuation... '), 'mixed-case-punctuation');
assert.strictEqual(deriveSlug('Přílíš žluťoučký kůň'), 'prilis-zlutoucky-kun', 'transliterate to ASCII');
// oversized topic truncated <= 48 at a hyphen boundary (never mid-word)
const big = deriveSlug('one two three four five six seven eight nine ten eleven twelve');
assert.ok(big.length <= 48, `slug length ${big.length} must be <= 48`);
assert.ok(!big.endsWith('-'), 'no trailing hyphen');
assert.ok(!/twe$|elev$|twel$/.test(big), 'must not cut mid-word: ' + big);
// empty-reduced topic rejected (returns '')
assert.strictEqual(deriveSlug('!!! @@@ ###'), '');
assert.strictEqual(deriveSlug(''), '');
// draftFilename assembles docs/<type>/<TYPE>-DRAFT-<slug>.md
assert.strictEqual(draftFilename('rfc', 'my-topic'), 'docs/rfc/RFC-DRAFT-my-topic.md');
assert.strictEqual(draftFilename('spec', 'my-topic'), 'docs/specs/SPEC-DRAFT-my-topic.md');
assert.strictEqual(draftFilename('change', 'my-topic'), 'docs/issues/CHANGE-DRAFT-my-topic.md');
console.log('ok');
EOF
  (cd "$d" && node probe.mjs) > "$d/probe.log" 2>&1 \
    || log_fail "TEST-001 slug/filename helpers incorrect: $(cat "$d/probe.log")"
  rm -rf "$d"
  log_pass "TEST-001 deriveSlug + draftFilename correct"
}

# --- TEST-002: deterministic collision suffix -------------------------------
test_002_collision_suffix() {
  log_info "TEST-002: deterministic 4-char base36 collision suffix..."
  local d; d="$(setup_iso_repo t002)"
  cat > "$d/probe.mjs" <<'EOF'
import { collisionSuffix, draftFilename } from './.aai/scripts/allocate-doc-number.mjs';
import assert from 'node:assert';
const a1 = collisionSuffix('feature/parallel-safe-doc-numbering');
const a2 = collisionSuffix('feature/parallel-safe-doc-numbering');
const b1 = collisionSuffix('feature/other-branch');
assert.strictEqual(a1, a2, 'same seed must be deterministic');
assert.notStrictEqual(a1, b1, 'different branches must differ');
assert.ok(/^[a-z0-9]{4}$/.test(a1), `suffix must be 4-char lowercase base36, got "${a1}"`);
// suffix applied via draftFilename optional arg -> "-abcd" appended before .md
const fn = draftFilename('rfc', 'my-topic', a1);
assert.strictEqual(fn, `docs/rfc/RFC-DRAFT-my-topic-${a1}.md`);
console.log('ok');
EOF
  (cd "$d" && node probe.mjs) > "$d/probe.log" 2>&1 \
    || log_fail "TEST-002 collision suffix incorrect: $(cat "$d/probe.log")"
  rm -rf "$d"
  log_pass "TEST-002 collision suffix deterministic + applied"
}

# --- TEST-003: DRAFT frontmatter passes audit + index -----------------------
test_003_draft_passes_audit_and_index() {
  log_info "TEST-003: DRAFT (id=slug, number:null, status:draft) passes audit + index..."
  local d; d="$(setup_iso_repo t003)"
  write_draft "$d" rfc RFC parallel-safe-doc-numbering
  (cd "$d" && git add docs/rfc && git commit -qm "docs: add draft" >/dev/null)
  (cd "$d" && node .aai/scripts/docs-audit.mjs --check --strict --no-event \
      --path docs/rfc/RFC-DRAFT-parallel-safe-doc-numbering.md > audit.log 2>&1) \
    || log_fail "DRAFT doc must pass docs-audit --check --strict: $(cat "$d/audit.log")"
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs > gen.log 2>&1) \
    || log_fail "generate-docs-index must place a DRAFT without failing: $(cat "$d/gen.log")"
  local index="$d/docs/INDEX.md"
  extract_section "$index" "## Drafts" > "$d/drafts.txt"
  grep -qF "parallel-safe-doc-numbering" "$d/drafts.txt" \
    || log_fail "DRAFT must appear in the Drafts section under its slug"
  # No schema violation / coverage gap for the DRAFT.
  assert_not_contains "$index" "Coverage gaps"
  if [[ -f "$d/docs/INDEX.violations.md" ]]; then
    assert_not_contains "$d/docs/INDEX.violations.md" "RFC-DRAFT-parallel-safe-doc-numbering"
  fi
  rm -rf "$d"
  log_pass "TEST-003 DRAFT passes audit + placed in Drafts, no violation"
}

# --- TEST-004: allocator rename + stamp + index -----------------------------
test_004_allocator_renames() {
  log_info "TEST-004: allocator renames DRAFT->RFC-0007, stamps number, keeps slug, rewrites refs..."
  local d; d="$(setup_iso_repo t004)"
  seed_rfcs "$d" 6
  # A branch carrying an unnumbered draft, plus an in-branch reference to it.
  (cd "$d" && git checkout -q -b feature/alloc)
  write_draft "$d" rfc RFC parallel-safe-doc-numbering
  cat > "$d/docs/specs/SPEC-DRAFT-refers.md" <<'MD'
---
id: refers
type: spec
number: null
status: draft
links:
  pr: []
---
# Refers to RFC-DRAFT-parallel-safe-doc-numbering.md in its body
See docs/rfc/RFC-DRAFT-parallel-safe-doc-numbering.md for details.
MD
  (cd "$d" && git add docs && git commit -qm "docs: add draft + referrer" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-parallel-safe-doc-numbering.md --base-ref main \
      > alloc.log 2>&1) \
    || log_fail "allocator must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/rfc/RFC-0007-parallel-safe-doc-numbering.md"
  [[ ! -f "$d/docs/rfc/RFC-DRAFT-parallel-safe-doc-numbering.md" ]] \
    || log_fail "DRAFT file must be renamed away"
  local out="$d/docs/rfc/RFC-0007-parallel-safe-doc-numbering.md"
  grep -qE '^number:[[:space:]]*7[[:space:]]*$' "$out" \
    || log_fail "stamped number must be 7"
  grep -qE '^id:[[:space:]]*parallel-safe-doc-numbering[[:space:]]*$' "$out" \
    || log_fail "id must stay the slug (unchanged)"
  # reference rewritten in the referrer doc
  assert_contains "$d/docs/specs/SPEC-DRAFT-refers.md" "RFC-0007-parallel-safe-doc-numbering.md"
  assert_not_contains "$d/docs/specs/SPEC-DRAFT-refers.md" "RFC-DRAFT-parallel-safe-doc-numbering.md"
  # index regenerated shows the display id RFC-0007
  assert_file "$d/docs/INDEX.md"
  assert_contains "$d/docs/INDEX.md" "RFC-0007"
  rm -rf "$d"
  log_pass "TEST-004 allocator renamed, stamped, rewrote refs, regenerated index"
}

# --- TEST-005: exit codes 2/3/4 + dry-run -----------------------------------
test_005_exit_codes() {
  log_info "TEST-005: allocator exit codes (2 bad args, 3 unreachable, 4 malformed, dry-run 0)..."
  local d; d="$(setup_iso_repo t005)"
  seed_rfcs "$d" 6
  # bad args -> 2
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --bogus-flag > bad.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -eq 2 ]] || log_fail "unknown flag must exit 2 (got $rc)"
  # stray POSITIONAL arg -> 2, no writes (FIX 1: parseArgs _extra bug)
  local pos_before; pos_before="$(ls "$d/docs/rfc" | sort | tr '\n' ',')"
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs stray-positional > pos.log 2>&1)
  rc=$?
  set -e
  [[ "$rc" -eq 2 ]] || log_fail "stray positional arg must exit 2 (got $rc): $(cat "$d/pos.log")"
  local pos_after; pos_after="$(ls "$d/docs/rfc" | sort | tr '\n' ',')"
  [[ "$pos_before" == "$pos_after" ]] || log_fail "stray positional must not write (dir changed)"
  # neither --path nor --all -> 2 with guidance (FIX 4: --all semantics)
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --base-ref main > noselect.log 2>&1)
  rc=$?
  set -e
  [[ "$rc" -eq 2 ]] || log_fail "path-less call without --all must exit 2 (got $rc): $(cat "$d/noselect.log")"
  grep -qiE 'specify --path|--all' "$d/noselect.log" \
    || log_fail "no-selection error must guide toward --path/--all"
  # base ref unreachable -> 3, DRAFT byte-identical
  (cd "$d" && git checkout -q -b feature/x)
  write_draft "$d" rfc RFC unreachable-topic
  local before; before="$(shasum "$d/docs/rfc/RFC-DRAFT-unreachable-topic.md" | awk '{print $1}')"
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-unreachable-topic.md --base-ref origin/nonexistent \
      > unreach.log 2>&1)
  rc=$?
  set -e
  [[ "$rc" -eq 3 ]] || log_fail "unreachable base ref must exit 3 (got $rc): $(cat "$d/unreach.log")"
  local after; after="$(shasum "$d/docs/rfc/RFC-DRAFT-unreachable-topic.md" | awk '{print $1}')"
  [[ "$before" == "$after" ]] || log_fail "DRAFT must be byte-identical after exit 3"
  assert_file "$d/docs/rfc/RFC-DRAFT-unreachable-topic.md"
  # malformed DRAFT frontmatter (no slug id) -> 4
  cat > "$d/docs/rfc/RFC-DRAFT-noid.md" <<'MD'
---
type: rfc
number: null
status: draft
---
# No id
MD
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-noid.md --base-ref main > noid.log 2>&1)
  rc=$?
  set -e
  [[ "$rc" -eq 4 ]] || log_fail "malformed DRAFT (no id) must exit 4 (got $rc): $(cat "$d/noid.log")"
  assert_file "$d/docs/rfc/RFC-DRAFT-noid.md"
  [[ ! -f "$d/docs/rfc/RFC-0007-noid.md" ]] || log_fail "no partial rename on exit 4"
  # --dry-run prints plan, exits 0, writes nothing
  rm "$d/docs/rfc/RFC-DRAFT-noid.md"
  local sha_before; sha_before="$(shasum "$d/docs/rfc/RFC-DRAFT-unreachable-topic.md" | awk '{print $1}')"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-unreachable-topic.md --base-ref main --dry-run \
      > dry.log 2>&1) \
    || log_fail "--dry-run must exit 0: $(cat "$d/dry.log")"
  assert_contains "$d/dry.log" "RFC-0007-unreachable-topic.md"
  local sha_after; sha_after="$(shasum "$d/docs/rfc/RFC-DRAFT-unreachable-topic.md" | awk '{print $1}')"
  [[ "$sha_before" == "$sha_after" ]] || log_fail "--dry-run must write nothing"
  assert_file "$d/docs/rfc/RFC-DRAFT-unreachable-topic.md"
  rm -rf "$d"
  log_pass "TEST-005 exit codes 2/3/4 + dry-run correct"
}

# --- TEST-006: CONCURRENCY centerpiece --------------------------------------
test_006_concurrency() {
  log_info "TEST-006 (CONCURRENCY): two branches off one main serialize-merge without a duplicate..."
  local d; d="$(setup_iso_repo t006)"
  seed_rfcs "$d" 6   # main max = RFC-0006
  # branch A and branch B both off the SAME main.
  (cd "$d" && git checkout -q -b branchA main)
  write_draft "$d" rfc RFC topic-a
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft A" >/dev/null)
  (cd "$d" && git checkout -q -b branchB main)
  write_draft "$d" rfc RFC topic-b
  (cd "$d" && git add docs/rfc && git commit -qm "docs: draft B" >/dev/null)

  # A allocates against main (max 0006) -> RFC-0007, then merges to main.
  (cd "$d" && git checkout -q branchA \
     && node .aai/scripts/allocate-doc-number.mjs \
          --path docs/rfc/RFC-DRAFT-topic-a.md --base-ref main > allocA.log 2>&1) \
    || log_fail "A allocation failed: $(cat "$d/allocA.log")"
  assert_file "$d/docs/rfc/RFC-0007-topic-a.md"
  # Serialized merge to main. -X theirs auto-resolves the regenerated docs/INDEX.md
  # (a harness artifact both branches touch); the RFC files themselves never
  # conflict — that is the point being proven.
  (cd "$d" && git add -A && git commit -qm "docs: number A -> 0007" >/dev/null \
     && git checkout -q main && git merge -q --no-ff -X theirs branchA -m "merge A" >/dev/null)

  # B allocates against the UPDATED main (now max 0007) -> must re-derive 0008.
  (cd "$d" && git checkout -q branchB \
     && node .aai/scripts/allocate-doc-number.mjs \
          --path docs/rfc/RFC-DRAFT-topic-b.md --base-ref main > allocB.log 2>&1) \
    || log_fail "B allocation failed: $(cat "$d/allocB.log")"
  assert_file "$d/docs/rfc/RFC-0008-topic-b.md"
  [[ ! -f "$d/docs/rfc/RFC-0007-topic-b.md" ]] \
    || log_fail "B must NOT re-mint RFC-0007 (that is the RFC-0007 collision bug)"
  # merge B and assert main has exactly one RFC-0007 and one RFC-0008
  (cd "$d" && git add -A && git commit -qm "docs: number B -> 0008" >/dev/null \
     && git checkout -q main && git merge -q --no-ff -X theirs branchB -m "merge B" >/dev/null)
  local n7 n8
  n7="$(ls "$d/docs/rfc" | grep -c '^RFC-0007-' || true)"
  n8="$(ls "$d/docs/rfc" | grep -c '^RFC-0008-' || true)"
  [[ "$n7" -eq 1 ]] || log_fail "exactly one RFC-0007 must exist on main (got $n7)"
  [[ "$n8" -eq 1 ]] || log_fail "exactly one RFC-0008 must exist on main (got $n8)"
  rm -rf "$d"
  log_pass "TEST-006 concurrency: second branch re-derived RFC-0008, no duplicate 0007"
}

# --- TEST-007: no-DRAFT-at-merge guard --------------------------------------
test_007_no_draft_guard() {
  log_info "TEST-007: no-DRAFT-at-merge guard rejects a DRAFT tree, passes a numbered tree..."
  local d; d="$(setup_iso_repo t007)"
  seed_rfcs "$d" 6
  # clean numbered tree -> guard exit 0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-clean.log 2>&1) \
    || log_fail "guard must exit 0 on a fully-numbered tree: $(cat "$d/guard-clean.log")"
  # add a DRAFT -> guard exit non-zero naming the draft. The guard checks the
  # STAGED/MERGED tree (SPEC-0015 D6), so the draft must be git-added to be seen.
  write_draft "$d" rfc RFC still-a-draft
  (cd "$d" && git add docs/rfc/RFC-DRAFT-still-a-draft.md)
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-draft.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -ne 0 ]] || log_fail "guard must exit non-zero when a DRAFT is present"
  assert_contains "$d/guard-draft.log" "RFC-DRAFT-still-a-draft"
  rm -rf "$d"
  log_pass "TEST-007 no-DRAFT guard rejects DRAFT tree, passes numbered tree"
}

# --- TEST-008: duplicate-number guard ---------------------------------------
test_008_duplicate_guard() {
  log_info "TEST-008: duplicate-number guard rejects a colliding pair, passes unique numbers..."
  local d; d="$(setup_iso_repo t008)"
  seed_rfcs "$d" 6
  # unique numbers -> exit 0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-unique.log 2>&1) \
    || log_fail "guard must exit 0 with unique numbers: $(cat "$d/guard-unique.log")"
  # two RFC docs both resolving to RFC-0007 -> non-zero listing the pair
  cat > "$d/docs/rfc/RFC-0007-alpha.md" <<'MD'
---
id: alpha
type: rfc
number: 7
status: done
links:
  pr: []
---
# Alpha
MD
  cat > "$d/docs/rfc/RFC-0007-beta.md" <<'MD'
---
id: beta
type: rfc
number: 7
status: done
links:
  pr: []
---
# Beta
MD
  # guard checks the STAGED/MERGED tree (SPEC-0015 D6): stage the colliding pair.
  (cd "$d" && git add docs/rfc/RFC-0007-alpha.md docs/rfc/RFC-0007-beta.md)
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-dup.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -ne 0 ]] || log_fail "guard must exit non-zero on a duplicate number"
  assert_contains "$d/guard-dup.log" "RFC-0007"
  grep -qF "alpha" "$d/guard-dup.log" && grep -qF "beta" "$d/guard-dup.log" \
    || log_fail "guard must list the colliding pair (alpha + beta)"
  rm -rf "$d"
  log_pass "TEST-008 duplicate-number guard rejects colliding pair, passes unique"
}

# --- TEST-009: index display-id + unnumbered draft + idempotence ------------
test_009_index_display_id() {
  log_info "TEST-009: index renders TYPE-000N for numbered docs, slug for drafts, byte-idempotent..."
  local d; d="$(setup_iso_repo t009)"
  # A numbered doc whose SLUG deliberately shares no substring with its display
  # id, so the display id can only come from the `number` field (D5), not the
  # filename/path leaking into a weak assertion.
  cat > "$d/docs/rfc/RFC-0007-widget-pipeline.md" <<'MD'
---
id: widget-pipeline
type: rfc
number: 7
status: done
links:
  pr: []
---
# Numbered
MD
  # a number:null DRAFT whose slug does NOT contain the word "unnumbered"
  write_draft "$d" rfc RFC gadget-flow
  # Spec-AC-22: the tracked-only walk reads `git ls-files`, so both fixture
  # docs must be STAGED before the generator runs (no commit needed).
  (cd "$d" && git add -A docs)
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs > gen1.log 2>&1) \
    || log_fail "index gen failed: $(cat "$d/gen1.log")"
  local index="$d/docs/INDEX.md"
  # numbered doc's DONE row shows display id RFC-0007 in the ID column (derived
  # from number), and NOT its slug id.
  extract_section "$index" "## Done" > "$d/done.txt"
  grep -qE '^\|[[:space:]]*RFC-0007[[:space:]]*\|' "$d/done.txt" \
    || log_fail "Done row must render the display id RFC-0007 in the ID column (from number)"
  if grep -qF "| widget-pipeline " "$d/done.txt"; then
    log_fail "numbered doc must NOT render its slug id in the ID column"
  fi
  # the DRAFT shows its slug in a distinct unnumbered surface (annotation, not slug text)
  extract_section "$index" "## Drafts" > "$d/drafts.txt"
  grep -qF "gadget-flow" "$d/drafts.txt" \
    || log_fail "DRAFT slug must appear in Drafts"
  grep -qiF "unnumbered draft" "$d/drafts.txt" \
    || log_fail "DRAFT must be surfaced distinctly as an unnumbered draft"
  # byte-idempotent modulo Generated
  grep -v '^Generated:' "$index" > "$d/run1.snap"
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs > gen2.log 2>&1)
  grep -v '^Generated:' "$index" > "$d/run2.snap"
  diff -q "$d/run1.snap" "$d/run2.snap" >/dev/null \
    || log_fail "index must be byte-idempotent modulo the Generated line"
  rm -rf "$d"
  log_pass "TEST-009 display-id from number + distinct unnumbered draft + idempotent"
}

# --- TEST-010: allocator-absent degrade-and-report --------------------------
test_010_allocator_absent_fallback() {
  log_info "TEST-010: allocator-absent path degrades, guard still backstops a collision..."
  # (a) grep-wiring: the intake + PR prompts document the allocator-absent fallback.
  local intake="$PROJECT_ROOT/.aai/SKILL_INTAKE.prompt.md"
  local pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
  assert_file "$intake"; assert_file "$pr"
  grep -qiE "allocate-doc-number|allocator" "$pr" \
    || log_fail "SKILL_PR must reference the allocator"
  grep -qiE "absent|missing|does not exist|fall.?back|scan-and-mint" "$pr" \
    || log_fail "SKILL_PR must document the allocator-absent fallback"
  grep -qiF "scan-and-mint fallback" "$intake" \
    || log_fail "SKILL_INTAKE must document the scan-and-mint fallback"
  # (b) functional: with the allocator renamed away, the guard (independent tool)
  # still catches a resulting duplicate-number collision.
  local d; d="$(setup_iso_repo t010)"
  # keep the guard tool available under a different name to prove independence
  cp "$d/.aai/scripts/allocate-doc-number.mjs" "$d/.aai/scripts/guard-only.mjs"
  rm "$d/.aai/scripts/allocate-doc-number.mjs"
  cat > "$d/docs/rfc/RFC-0007-one.md" <<'MD'
---
id: one
type: rfc
number: 7
status: done
links:
  pr: []
---
# One
MD
  cat > "$d/docs/rfc/RFC-0007-two.md" <<'MD'
---
id: two
type: rfc
number: 7
status: done
links:
  pr: []
---
# Two
MD
  # guard checks the STAGED/MERGED tree (SPEC-0015 D6): stage the colliding pair.
  (cd "$d" && git add docs/rfc/RFC-0007-one.md docs/rfc/RFC-0007-two.md)
  set +e
  (cd "$d" && node .aai/scripts/guard-only.mjs --guard > guard.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -ne 0 ]] || log_fail "guard backstop must still catch the collision when the allocator is absent"
  assert_contains "$d/guard.log" "RFC-0007"
  rm -rf "$d"
  log_pass "TEST-010 allocator-absent documented + guard backstop still fires"
}

# --- TEST-011: backfill idempotence -----------------------------------------
test_011_backfill() {
  log_info "TEST-011: --backfill stamps number from filename, no rename, idempotent..."
  local d; d="$(setup_iso_repo t011)"
  # a legacy numbered doc WITHOUT a number field
  cat > "$d/docs/rfc/RFC-0006-legacy.md" <<'MD'
---
id: legacy-topic
type: rfc
status: done
links:
  pr: []
---
# Legacy numbered doc without a number field
MD
  local before; before="$(cat "$d/docs/rfc/RFC-0006-legacy.md")"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --backfill \
      --path docs/rfc/RFC-0006-legacy.md > bf1.log 2>&1) \
    || log_fail "--backfill must exit 0: $(cat "$d/bf1.log")"
  assert_file "$d/docs/rfc/RFC-0006-legacy.md"   # no rename
  grep -qE '^number:[[:space:]]*6[[:space:]]*$' "$d/docs/rfc/RFC-0006-legacy.md" \
    || log_fail "--backfill must stamp number: 6 from the filename"
  # body content byte-preserved (title line intact)
  assert_contains "$d/docs/rfc/RFC-0006-legacy.md" "# Legacy numbered doc without a number field"
  # second run byte-identical (idempotent)
  local snap1; snap1="$(shasum "$d/docs/rfc/RFC-0006-legacy.md" | awk '{print $1}')"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --backfill \
      --path docs/rfc/RFC-0006-legacy.md > bf2.log 2>&1) \
    || log_fail "second --backfill must exit 0"
  local snap2; snap2="$(shasum "$d/docs/rfc/RFC-0006-legacy.md" | awk '{print $1}')"
  [[ "$snap1" == "$snap2" ]] || log_fail "--backfill must be idempotent (byte-identical on re-run)"
  # a doc already carrying the correct number is untouched
  cat > "$d/docs/rfc/RFC-0005-already.md" <<'MD'
---
id: already
type: rfc
number: 5
status: done
links:
  pr: []
---
# Already numbered
MD
  local pre; pre="$(shasum "$d/docs/rfc/RFC-0005-already.md" | awk '{print $1}')"
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --backfill \
      --path docs/rfc/RFC-0005-already.md > bf3.log 2>&1) \
    || log_fail "--backfill on an already-correct doc must exit 0"
  local post; post="$(shasum "$d/docs/rfc/RFC-0005-already.md" | awk '{print $1}')"
  [[ "$pre" == "$post" ]] || log_fail "an already-correct doc must be byte-untouched by --backfill"
  rm -rf "$d"
  log_pass "TEST-011 backfill stamps from filename, no rename, idempotent"
}

# --- TEST-012: wiring grep ---------------------------------------------------
test_012_wiring() {
  log_info "TEST-012: SKILL_PR + SKILL_INTAKE + INTAKE_* + templates + pre-commit host wiring..."
  local pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
  local intake="$PROJECT_ROOT/.aai/SKILL_INTAKE.prompt.md"
  assert_file "$pr"; assert_file "$intake"
  # SKILL_PR invokes the allocator before staging, per in-scope --path (FIX 7):
  # a blanket --all would sweep in out-of-scope drafts left behind in inline mode.
  grep -qF "allocate-doc-number.mjs" "$pr" \
    || log_fail "SKILL_PR must invoke allocate-doc-number.mjs"
  grep -qE "allocate-doc-number\.mjs.*--path" "$pr" \
    || log_fail "SKILL_PR must invoke the allocator per in-scope --path"
  if grep -qE "allocate-doc-number\.mjs.*--all" "$pr"; then
    log_fail "SKILL_PR must NOT invoke the allocator with a blanket --all (out-of-scope sweep)"
  fi
  # SKILL_INTAKE (+ INTAKE_*) create *-DRAFT-* with number: null. Since
  # CHANGE-0011 the DURABLE DOC IDENTITY block is single-sourced in
  # .aai/INTAKE_COMMON.md and the intake prompts reference it.
  local common="$PROJECT_ROOT/.aai/INTAKE_COMMON.md"
  assert_file "$common"
  grep -qF "DRAFT" "$common" || log_fail "INTAKE_COMMON.md must reference the DRAFT filename convention"
  grep -qF "number: null" "$common" || log_fail "INTAKE_COMMON.md must set number: null on intake"
  grep -qF "INTAKE_COMMON.md" "$intake" \
    || log_fail "SKILL_INTAKE must reference INTAKE_COMMON.md (single-sourced DRAFT identity block)"
  local wired=0 f
  for f in "$PROJECT_ROOT"/.aai/INTAKE_*.prompt.md; do
    if grep -qF "INTAKE_COMMON.md" "$f"; then
      wired=$((wired+1))
    fi
  done
  [[ "$wired" -ge 1 ]] || log_fail "at least one INTAKE_*.prompt.md must reference INTAKE_COMMON.md"
  # templates carry a number field + slug-as-primary-key note
  local rfct="$PROJECT_ROOT/.aai/templates/RFC_TEMPLATE.md"
  local spect="$PROJECT_ROOT/.aai/templates/SPEC_TEMPLATE.md"
  assert_file "$rfct"; assert_file "$spect"
  grep -qE '^number:' "$rfct" || log_fail "RFC_TEMPLATE must carry a number field"
  grep -qE '^number:' "$spect" || log_fail "SPEC_TEMPLATE must carry a number field"
  grep -qiE "slug.*(primary key|canonical|stable id)|primary key" "$rfct" \
    || log_fail "RFC_TEMPLATE must note slug-as-primary-key"
  grep -qiE "slug.*(primary key|canonical|stable id)|primary key" "$spect" \
    || log_fail "SPEC_TEMPLATE must note slug-as-primary-key"
  # pre-commit host references both guards
  local host="$PROJECT_ROOT/.aai/scripts/pre-commit-checks.sh"
  assert_file "$host"
  grep -qiE "no-?draft|DRAFT" "$host" || log_fail "pre-commit host must reference the no-DRAFT guard"
  grep -qiE "duplicate.?number|--guard" "$host" || log_fail "pre-commit host must reference the duplicate-number guard"
  # CI mirror of the guards (FIX 8 / SPEC-0015 D6 "mirrored in CI")
  local wf="$PROJECT_ROOT/.github/workflows/docs-numbering.yml"
  assert_file "$wf"
  grep -qF "allocate-doc-number.mjs --guard" "$wf" \
    || log_fail "CI workflow must run the allocator --guard"
  grep -qF "docs-audit.mjs" "$wf" \
    || log_fail "CI workflow must run docs-audit --check"
  grep -qF "fetch-depth: 0" "$wf" \
    || log_fail "CI workflow must checkout full history (fetch-depth: 0)"
  grep -qiE "continue-on-error:[[:space:]]*true|report-only" "$wf" \
    || log_fail "CI workflow must be report-only by default (non-blocking)"
  log_pass "TEST-012 wiring present across PR/intake/templates/pre-commit host/CI mirror"
}

# --- TEST-013: regression backstop ------------------------------------------
test_013_regression() {
  log_info "TEST-013: repo docs-audit CLEAN + index byte-idempotent (regression backstop)..."
  # docs-audit --check --strict --no-event is READ-ONLY (--no-event suppresses
  # the EVENTS append), so it stays on the real tree: it IS the repo-level
  # regression this arm exists for.
  (cd "$PROJECT_ROOT" && node .aai/scripts/docs-audit.mjs --check --strict --no-event --stale-open-advisory \
      > "$TEST_DIR/repo-audit.log" 2>&1) \
    || log_fail "repo docs-audit --check --strict --no-event must be CLEAN (exit 0): $(tail -5 "$TEST_DIR/repo-audit.log")"
  assert_contains "$TEST_DIR/repo-audit.log" "CLEAN"
  # The index generator WRITES. Its output carries a `Generated: <timestamp>`
  # line, so running it in PROJECT_ROOT dirtied the tracked docs/INDEX.md on
  # EVERY run — which is why this suite was unrunnable during validation
  # (fu-docnumbering-t013-writes-real-tree). generate-docs-index.mjs takes its
  # root from process.cwd(), so a cwd holding a COPY of the real docs/ tree
  # runs the real generator over the real document corpus while the shipping
  # repository is never written to. Byte-idempotence is a property of two runs
  # over the same corpus; it does not need the corpus to be the live checkout.
  local mirror="$TEST_DIR/repo-index-mirror"
  rm -rf "$mirror"
  mkdir -p "$mirror"
  cp -R "$PROJECT_ROOT/docs" "$mirror/docs" \
    || log_fail "TEST-013 could not mirror docs/ into $mirror"
  (cd "$mirror" && node "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" \
      > "$TEST_DIR/repo-gen1.log" 2>&1) \
    || log_fail "repo index gen (run 1) failed: $(tail -5 "$TEST_DIR/repo-gen1.log")"
  grep -v '^Generated:' "$mirror/docs/INDEX.md" > "$TEST_DIR/repo-run1.snap"
  (cd "$mirror" && node "$PROJECT_ROOT/.aai/scripts/generate-docs-index.mjs" \
      > "$TEST_DIR/repo-gen2.log" 2>&1) \
    || log_fail "repo index gen (run 2) failed: $(tail -5 "$TEST_DIR/repo-gen2.log")"
  grep -v '^Generated:' "$mirror/docs/INDEX.md" > "$TEST_DIR/repo-run2.snap"
  diff -q "$TEST_DIR/repo-run1.snap" "$TEST_DIR/repo-run2.snap" >/dev/null \
    || log_fail "repo index must be byte-idempotent modulo Generated"
  rm -rf "$mirror"
  log_pass "TEST-013 repo docs-audit CLEAN + index byte-idempotent (generated in a docs/ mirror, PROJECT_ROOT untouched)"
}

# --- TEST-014: CRLF frontmatter preserved on stamp -------------------------
test_014_crlf_stamp() {
  log_info "TEST-014: a CRLF DRAFT is stamped and its \\r\\n endings preserved byte-for-byte..."
  local d; d="$(setup_iso_repo t014)"
  seed_rfcs "$d" 6
  (cd "$d" && git checkout -q -b feature/crlf)
  # Build a DRAFT with CRLF (\r\n) line endings byte-for-byte (%b interprets \r\n).
  printf '%b' '---\r\nid: crlf-topic\r\ntype: rfc\r\nnumber: null\r\nstatus: draft\r\nlinks:\r\n  pr: []\r\n---\r\n# CRLF draft body\r\nSecond line\r\n' \
    > "$d/docs/rfc/RFC-DRAFT-crlf-topic.md"
  # sanity: the fixture really is CRLF (equal \r and \n counts, both > 0)
  local cr0 lf0
  cr0="$(tr -cd '\r' < "$d/docs/rfc/RFC-DRAFT-crlf-topic.md" | wc -c | tr -d ' ')"
  lf0="$(tr -cd '\n' < "$d/docs/rfc/RFC-DRAFT-crlf-topic.md" | wc -c | tr -d ' ')"
  [[ "$cr0" == "$lf0" && "$cr0" -gt 0 ]] || log_fail "fixture must be CRLF (cr=$cr0 lf=$lf0)"
  (cd "$d" && git add docs/rfc && git commit -qm "docs: crlf draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-crlf-topic.md --base-ref main > crlf.log 2>&1) \
    || log_fail "allocator must stamp a CRLF draft (not silently skip): $(cat "$d/crlf.log")"
  local out="$d/docs/rfc/RFC-0007-crlf-topic.md"
  assert_file "$out"
  [[ ! -f "$d/docs/rfc/RFC-DRAFT-crlf-topic.md" ]] || log_fail "CRLF DRAFT must be renamed away"
  # number stamped (the bug: a CRLF file silently returned null -> no number)
  grep -qF "number: 7" "$out" || log_fail "CRLF draft must be stamped number: 7"
  grep -qF "id: crlf-topic" "$out" || log_fail "id must stay the slug"
  grep -qF "# CRLF draft body" "$out" || log_fail "body must be preserved"
  # CRLF preserved byte-for-byte: every \n still paired with a \r, none dropped.
  local cr1 lf1
  cr1="$(tr -cd '\r' < "$out" | wc -c | tr -d ' ')"
  lf1="$(tr -cd '\n' < "$out" | wc -c | tr -d ' ')"
  [[ "$cr1" == "$lf1" ]] || log_fail "CRLF must be preserved after stamp (cr=$cr1 lf=$lf1 — a bare LF leaked)"
  # the fixture already carried `number: null`, so stampNumber REPLACES that line
  # in place (no line added/removed): the CRLF count is unchanged byte-for-byte.
  [[ "$cr1" -eq "$cr0" ]] || log_fail "in-place number replace must not change line count (cr0=$cr0 cr1=$cr1)"
  # INSERT branch: a CRLF draft with NO `number` field -> number inserted after id
  # with a CRLF-terminated line (not a bare LF).
  printf '%b' '---\r\nid: crlf-insert\r\ntype: rfc\r\nstatus: draft\r\nlinks:\r\n  pr: []\r\n---\r\n# body\r\n' \
    > "$d/docs/rfc/RFC-DRAFT-crlf-insert.md"
  local cr2; cr2="$(tr -cd '\r' < "$d/docs/rfc/RFC-DRAFT-crlf-insert.md" | wc -c | tr -d ' ')"
  (cd "$d" && git add docs/rfc && git commit -qm "docs: crlf insert draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-crlf-insert.md --base-ref main > crlf2.log 2>&1) \
    || log_fail "allocator must stamp a CRLF draft with no number field: $(cat "$d/crlf2.log")"
  local out2="$d/docs/rfc/RFC-0008-crlf-insert.md"
  assert_file "$out2"
  grep -qF "number: 8" "$out2" || log_fail "inserted number must be 8"
  local cr3 lf3
  cr3="$(tr -cd '\r' < "$out2" | wc -c | tr -d ' ')"
  lf3="$(tr -cd '\n' < "$out2" | wc -c | tr -d ' ')"
  [[ "$cr3" == "$lf3" ]] || log_fail "inserted number line must be CRLF-terminated (cr=$cr3 lf=$lf3 — bare LF leaked)"
  [[ "$cr3" -eq $((cr2 + 1)) ]] || log_fail "insert must add exactly one CRLF line (cr2=$cr2 cr3=$cr3)"
  rm -rf "$d"
  log_pass "TEST-014 CRLF draft stamped (replace + insert), \\r\\n endings preserved byte-for-byte"
}

# --- TEST-015: guard honors the staged/merged tree --------------------------
test_015_guard_staged_only() {
  log_info "TEST-015: an UNTRACKED draft does NOT trip the guard; a STAGED draft does..."
  local d; d="$(setup_iso_repo t015)"
  seed_rfcs "$d" 6   # tracked + committed -> clean numbered tree
  # (a) a purely-untracked local draft must NOT trip the guard (SPEC-0015 D6:
  # the guard checks the staged/merged tree, not the raw working dir).
  write_draft "$d" rfc RFC untracked-draft
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-untracked.log 2>&1) \
    || log_fail "an UNTRACKED draft must NOT trip the guard: $(cat "$d/guard-untracked.log")"
  # (b) once STAGED, the same draft must trip the guard, naming it.
  (cd "$d" && git add docs/rfc/RFC-DRAFT-untracked-draft.md)
  set +e
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard-staged.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -ne 0 ]] || log_fail "a STAGED draft must trip the guard"
  assert_contains "$d/guard-staged.log" "RFC-DRAFT-untracked-draft"
  rm -rf "$d"
  log_pass "TEST-015 guard honors staged/merged tree (untracked ignored, staged caught)"
}

test_016_per_type_digit_width() {  # ISSUE per-type-digit-width AC-001..004
  log_info "TEST-016: number width follows the type's existing convention (PRD 3-digit)..."
  local d; d="$(setup_iso_repo t016)"

  # AC-001: existing PRD-001 -> next allocation is PRD-002 (3-digit inherited)
  mkdir -p "$d/docs/requirements"
  cat > "$d/docs/requirements/PRD-001-legacy-feature.md" <<'MD'
---
id: PRD-001
type: prd
status: done
links:
  pr: []
---
# Legacy 3-digit PRD
MD
  (cd "$d" && git add docs && git commit -qm "docs: legacy 3-digit PRD" >/dev/null)
  (cd "$d" && git checkout -q -b feature/prd-width)
  write_draft "$d" requirements PRD next-feature
  (cd "$d" && git add docs && git commit -qm "docs: PRD draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/requirements/PRD-DRAFT-next-feature.md --base-ref main \
      > alloc1.log 2>&1) \
    || log_fail "PRD allocation must exit 0: $(cat "$d/alloc1.log")"
  assert_file "$d/docs/requirements/PRD-002-next-feature.md"
  [[ ! -f "$d/docs/requirements/PRD-0002-next-feature.md" ]] \
    || log_fail "must inherit 3-digit width (PRD-002), not mint PRD-0002"

  # AC-003: index display id is filename-verbatim (PRD-001, never PRD-0001)
  (cd "$d" && node .aai/scripts/generate-docs-index.mjs >/dev/null 2>&1)
  assert_contains "$d/docs/INDEX.md" "PRD-001"
  assert_not_contains "$d/docs/INDEX.md" "PRD-0001"

  # AC-002a: empty PRD type defaults to 3-digit (PRD-001)
  local d2; d2="$(setup_iso_repo t016b)"
  (cd "$d2" && git checkout -q -b feature/prd-first)
  mkdir -p "$d2/docs/requirements"
  write_draft "$d2" requirements PRD first-ever
  (cd "$d2" && git add docs && git commit -qm "docs: first PRD draft" >/dev/null)
  (cd "$d2" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/requirements/PRD-DRAFT-first-ever.md --base-ref main \
      > alloc2.log 2>&1) \
    || log_fail "first-PRD allocation must exit 0: $(cat "$d2/alloc2.log")"
  assert_file "$d2/docs/requirements/PRD-001-first-ever.md"

  # AC-002b: regression — RFC keeps 4-digit inheritance (seeded RFC-0006 -> 0007)
  seed_rfcs "$d2" 6
  (cd "$d2" && git add docs && git commit -qm "docs: seed rfcs" >/dev/null)
  write_draft "$d2" rfc RFC four-digit-regression
  (cd "$d2" && git add docs && git commit -qm "docs: rfc draft" >/dev/null)
  (cd "$d2" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-four-digit-regression.md --base-ref feature/prd-first \
      > alloc3.log 2>&1) \
    || log_fail "RFC allocation must exit 0: $(cat "$d2/alloc3.log")"
  assert_file "$d2/docs/rfc/RFC-0007-four-digit-regression.md"

  # AC-004: duplicate guard still flags PRD-001 vs PRD-0001 (numeric equality)
  cat > "$d/docs/requirements/PRD-0001-imposter.md" <<'MD'
---
id: imposter
type: prd
number: 1
status: draft
links:
  pr: []
---
# Imposter with same numeric id, different padding
MD
  (cd "$d" && git add docs/requirements/PRD-0001-imposter.md)
  local ec=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard.log 2>&1) || ec=$?
  [[ "$ec" != 0 ]] || log_fail "duplicate guard must flag PRD-001 vs PRD-0001: $(cat "$d/guard.log")"
  grep -q "PRD-001-legacy-feature.md" "$d/guard.log" && grep -q "PRD-0001-imposter.md" "$d/guard.log" \
    || log_fail "guard message must name both offending files: $(cat "$d/guard.log")"

  rm -rf "$d" "$d2"
  log_pass "TEST-016 width inherited (PRD-002), empty-type default PRD-001, RFC stays 4-digit, cross-padding duplicate flagged"
}

test_017_project_dominant_width() {  # ISSUE project-dominant-width AC-001..004
  log_info "TEST-017: empty-type width falls back to the PROJECT's dominant width..."
  local d; d="$(setup_iso_repo t017)"

  # Fixture: an all-3-digit project (two types), no RFC docs at all.
  mkdir -p "$d/docs/requirements" "$d/docs/issues"
  cat > "$d/docs/requirements/PRD-001-legacy.md" <<'MD'
---
id: PRD-001
type: prd
status: done
links:
  pr: []
---
# 3-digit PRD
MD
  cat > "$d/docs/issues/ISSUE-042-legacy.md" <<'MD'
---
id: ISSUE-042
type: issue
status: done
links:
  pr: []
---
# 3-digit ISSUE
MD
  (cd "$d" && git add docs && git commit -qm "docs: all-3-digit project" >/dev/null)
  (cd "$d" && git checkout -q -b feature/first-rfc)
  write_draft "$d" rfc RFC first-rfc-ever
  (cd "$d" && git add docs && git commit -qm "docs: first RFC draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-first-rfc-ever.md --base-ref main \
      > alloc.log 2>&1) \
    || log_fail "first-RFC allocation must exit 0: $(cat "$d/alloc.log")"
  # AC-001: dominant project width (3) wins over the generic 4-digit default
  assert_file "$d/docs/rfc/RFC-001-first-rfc-ever.md"
  [[ ! -f "$d/docs/rfc/RFC-0001-first-rfc-ever.md" ]] \
    || log_fail "empty type in a 3-digit project must mint RFC-001, not RFC-0001"

  # AC-003: type-own inheritance beats project-dominant (4-digit SPEC type
  # in the same mostly-3-digit project keeps 4-digit).
  mkdir -p "$d/docs/specs"
  cat > "$d/docs/specs/SPEC-0009-legacy.md" <<'MD'
---
id: SPEC-0009
type: spec
status: done
links:
  pr: []
---
# 4-digit SPEC
MD
  (cd "$d" && git add docs && git commit -qm "docs: 4-digit spec" >/dev/null)
  write_draft "$d" specs SPEC next-spec
  (cd "$d" && git add docs && git commit -qm "docs: spec draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/specs/SPEC-DRAFT-next-spec.md --base-ref feature/first-rfc \
      > alloc2.log 2>&1) \
    || log_fail "SPEC allocation must exit 0: $(cat "$d/alloc2.log")"
  assert_file "$d/docs/specs/SPEC-0010-next-spec.md"

  # AC-002/AC-004 regression: this template repo's layout (t016 already covers
  # empty-PRD greenfield default 3 and RFC 4-digit inheritance).
  rm -rf "$d"
  log_pass "TEST-017 project-dominant width for empty types; type-own inheritance still wins"
}

# --- TEST-018: doc_number_guard enforce flip -----------------------------
# spec-learned-to-layer-promotion Spec-AC-03: the repo default is now enforce,
# and the enforce path is safe for the DRAFT-carrying development flow because
# the guard evaluates the STAGED/MERGED tree (git ls-files, SPEC-0015 D6 /
# CHANGE-0012 FIX 3) and /aai-pr allocates numbers BEFORE staging — so a
# staged tree is DRAFT-free by construction and untracked working-tree drafts
# never block a commit. Drives the REAL pre-commit host end-to-end.
test_018_enforce_flip() {
  log_info "TEST-018: repo dial = enforce; host passes numbered staged tree, blocks staged DRAFT loud..."
  # (a) the repo's committed default is enforce
  grep -Eq '^doc_number_guard:[[:space:]]*enforce([[:space:]]|$)' \
      "$PROJECT_ROOT/docs/ai/docs-audit.yaml" \
    || log_fail "docs/ai/docs-audit.yaml must set doc_number_guard: enforce (RED: still report-only)"
  local d; d="$(setup_iso_repo t018)"
  seed_rfcs "$d" 4
  mkdir -p "$d/docs/ai"
  printf 'doc_number_guard: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  # (b) enforce + fully-numbered STAGED tree -> host exits 0
  cat > "$d/docs/rfc/RFC-0005-numbered-scope.md" <<'MD'
---
id: numbered-scope
type: rfc
number: 5
status: draft
links:
  pr: []
---
# Numbered in-scope doc
MD
  (cd "$d" && git add docs/rfc/RFC-0005-numbered-scope.md docs/ai/docs-audit.yaml)
  (cd "$d" && bash .aai/scripts/pre-commit-checks.sh > pc-numbered.log 2>&1) \
    || log_fail "enforce + staged numbered tree must pass the host: $(tail -8 "$d/pc-numbered.log")"
  # (c) an UNTRACKED working-tree draft must NOT block (dev flow before allocation)
  write_draft "$d" rfc RFC in-flight-dev-draft
  (cd "$d" && bash .aai/scripts/pre-commit-checks.sh > pc-untracked.log 2>&1) \
    || log_fail "enforce + UNTRACKED draft must still pass (guard reads the staged tree): $(tail -8 "$d/pc-untracked.log")"
  # (d) enforce + STAGED draft -> host blocks loud (exit 1, names the draft + the dial)
  (cd "$d" && git add docs/rfc/RFC-DRAFT-in-flight-dev-draft.md)
  set +e
  (cd "$d" && bash .aai/scripts/pre-commit-checks.sh > pc-draft.log 2>&1)
  local rc=$?
  set -e
  [[ "$rc" -ne 0 ]] || log_fail "enforce + STAGED draft must block the commit (exit 1)"
  assert_contains "$d/pc-draft.log" "RFC-DRAFT-in-flight-dev-draft"
  assert_contains "$d/pc-draft.log" "doc_number_guard: enforce"
  rm -rf "$d"
  log_pass "TEST-018 enforce flip: numbered staged tree passes, untracked draft ignored, staged DRAFT blocks loud"
}

# --- TEST-019: allocator rewrites DRAFT refs in SCRIPT/TEST trees ------------
# allocator-header-rewrite: numbering a draft rewrites the DRAFT basename ->
# numbered basename in tests/**/*.{sh,ps1,mjs} and .aai/scripts/**/*.{mjs,sh,ps1}
# too (not just docs/*.md), while LEAVING byte-identical (a) the meta-test
# suites that teach the DRAFT convention / assert on DRAFT literals, and
# (b) non-source file extensions. Idempotent: a second, unrelated allocation
# does not re-touch an already-rewritten file.
test_019_code_tree_rewrite() {
  log_info "TEST-019: allocator rewrites DRAFT refs in script/test trees; exclusions + non-source exts untouched..."
  local d; d="$(setup_iso_repo t019)"
  seed_rfcs "$d" 6
  (cd "$d" && git checkout -q -b feature/hdr)
  write_draft "$d" rfc RFC header-demo
  # Consumer SOURCE files that reference the DRAFT basename (must be rewritten).
  mkdir -p "$d/tests/skills" "$d/tests/fixtures" "$d/tests/data" "$d/.aai/scripts"
  cat > "$d/tests/skills/consumer.sh" <<'SH'
#!/usr/bin/env bash
# Covers X from docs/rfc/RFC-DRAFT-header-demo.md (RFC-DRAFT-header-demo).
SH
  cat > "$d/.aai/scripts/consumer.mjs" <<'MJS'
// ref: docs/rfc/RFC-DRAFT-header-demo.md (RFC-DRAFT-header-demo)
MJS
  cat > "$d/tests/skills/consumer.ps1" <<'PS1'
# ref RFC-DRAFT-header-demo (docs/rfc/RFC-DRAFT-header-demo.md)
PS1
  # EXCLUDED: the allocator's own suite teaches the convention — never rewritten.
  cat > "$d/tests/skills/test-aai-doc-numbering.sh" <<'EXC'
# teaches: RFC-DRAFT-header-demo must stay verbatim in this meta-test.
EXC
  # EXCLUDED tree: tests/fixtures — fixture inputs teaching the DRAFT shape.
  cat > "$d/tests/fixtures/note.sh" <<'FIX'
# fixture: RFC-DRAFT-header-demo stays as-is.
FIX
  # Non-source extension — byte-safety: the pass only touches .sh/.ps1/.mjs.
  cat > "$d/tests/data/note.txt" <<'TXT'
plain data mentioning RFC-DRAFT-header-demo verbatim.
TXT
  (cd "$d" && git add docs tests .aai && git commit -qm "docs+code: draft + consumers" >/dev/null)

  # Dry-run must PLAN the code-tree rewrites without writing.
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-header-demo.md --base-ref main --dry-run \
      > dry.log 2>&1) || log_fail "dry-run must exit 0: $(cat "$d/dry.log")"
  assert_contains "$d/dry.log" "tests/skills/consumer.sh"
  assert_contains "$d/dry.log" ".aai/scripts/consumer.mjs"
  assert_contains "$d/tests/skills/consumer.sh" "RFC-DRAFT-header-demo"  # dry-run wrote nothing

  # Real allocation.
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-header-demo.md --base-ref main \
      > alloc.log 2>&1) || log_fail "allocator must exit 0: $(cat "$d/alloc.log")"

  # (a) source consumers rewritten to the numbered basename
  assert_contains "$d/tests/skills/consumer.sh" "RFC-0007-header-demo"
  assert_not_contains "$d/tests/skills/consumer.sh" "RFC-DRAFT-header-demo"
  assert_contains "$d/.aai/scripts/consumer.mjs" "RFC-0007-header-demo"
  assert_not_contains "$d/.aai/scripts/consumer.mjs" "RFC-DRAFT-header-demo"
  assert_contains "$d/tests/skills/consumer.ps1" "RFC-0007-header-demo"
  assert_not_contains "$d/tests/skills/consumer.ps1" "RFC-DRAFT-header-demo"
  # (b) excluded meta-test + fixtures tree stay byte-identical
  assert_contains "$d/tests/skills/test-aai-doc-numbering.sh" "RFC-DRAFT-header-demo"
  assert_contains "$d/tests/fixtures/note.sh" "RFC-DRAFT-header-demo"
  # (c) non-source extension untouched (byte-safety)
  assert_contains "$d/tests/data/note.txt" "RFC-DRAFT-header-demo"

  # Idempotence / byte-safety-elsewhere: a SECOND, unrelated allocation must
  # not re-touch the already-rewritten consumer file.
  local sha_before; sha_before="$(shasum "$d/tests/skills/consumer.sh" | awk '{print $1}')"
  write_draft "$d" rfc RFC second-demo
  (cd "$d" && git add docs && git commit -qm "docs: second draft" >/dev/null)
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/rfc/RFC-DRAFT-second-demo.md --base-ref main \
      > alloc2.log 2>&1) || log_fail "second allocation must exit 0: $(cat "$d/alloc2.log")"
  local sha_after; sha_after="$(shasum "$d/tests/skills/consumer.sh" | awk '{print $1}')"
  [[ "$sha_before" == "$sha_after" ]] \
    || log_fail "idempotence: an unrelated allocation must not re-touch consumer.sh"

  rm -rf "$d"
  log_pass "TEST-019 code-tree rewrite: sources rewritten, meta-test/fixtures/non-source untouched, idempotent"
}

# =============================================================================
# CHANGE-0143 / spec-close-regenerate-order — TEST-020..TEST-031
#
# The rename that invalidates the projections and the regeneration that repairs
# them are ONE operation (prevention, in the allocator), plus a detection check
# over a CLOSED list of tracked generated pages (compensating control, because
# prevention is a single call site and the pages have other writers).
#
# Spec-AC / spec TEST-xxx mapping is named per stanza. This suite is in the
# allocator's EXCLUDED_CODE_PATHS, so every DRAFT literal below stays verbatim.
# =============================================================================

# The CLOSED list (D3). NOT a repo-wide grep: `SPEC-DRAFT-` is legitimate,
# permanent prose in docs/specs/**, docs/issues/**, .aai/** and tests/**, and
# docs/ai/STATE.yaml legitimately records a point-in-time DRAFT path mid-ride.
# Only these PUBLISHED, GENERATED pages are read.
#
# Amendment 20 (validation-round4, B1-R4): this array used to be a THIRD
# hand-written copy of close-ceremony-sweep's shared-page membership
# (alongside lib/docs-model.mjs's SHARED_GENERATED_PAGES and
# orchestration-dispatch.mjs's TREE_HASH_EXCLUDE_PATHS), and it had drifted:
# it named docs/ai/factory-report-data.json (so it, alone of the three lists,
# already had that one right) but was MISSING docs/SKILL_CATALOG.html and
# docs/skill-catalog-data.json, the docs-hub pair Amendment 19 added to
# SHARED_GENERATED_PAGES. Nothing ever compared this list to that one, so the
# gap was as invisible as B1-R4's was. Fixed structurally: derived from
# SHARED_GENERATED_PAGES itself (the single authority) at suite load time,
# plus docs/ai/dashboard.html/-data.json named explicitly — generate-
# dashboard.mjs is NOT part of close-work-item.mjs's regen tail (so its pages
# are outside SHARED_GENERATED_PAGES by definition), but IS the same
# "published, generated page a DRAFT reference could go stale in" class this
# scan exists to catch, so it stays in this list's own scope even though it
# is not a close-ceremony shared page. A node failure here is fatal to the
# whole suite (not silently absorbed into an empty list, which would turn
# this D3 detection check into a silent no-op over nothing).
STALE_SCAN_PAGES=()
while IFS= read -r _stale_scan_page; do
  [[ -n "$_stale_scan_page" ]] && STALE_SCAN_PAGES+=("$_stale_scan_page")
done < <(node -e '
  import("'"$PROJECT_ROOT"'/.aai/scripts/lib/docs-model.mjs").then(m => {
    for (const p of m.SHARED_GENERATED_PAGES) console.log(p);
  }).catch((e) => { process.stderr.write(String(e && e.stack || e) + "\n"); process.exit(1); });
')
if [[ ${#STALE_SCAN_PAGES[@]} -eq 0 ]]; then
  echo "FATAL: could not derive STALE_SCAN_PAGES from lib/docs-model.mjs's SHARED_GENERATED_PAGES" >&2
  exit 1
fi
STALE_SCAN_PAGES+=("docs/ai/dashboard.html" "docs/ai/dashboard-data.json")
unset _stale_scan_page

# scan_stale_draft_refs <root>
#   The D3 predicate. For every closed-list page that EXISTS and is git-TRACKED
#   under <root>, extract each `<TYPE>-DRAFT-<slug>` token and report a
#   VIOLATION only when a numbered counterpart `docs/<dir>/<TYPE>-<digits>-
#   <slug>.md` exists on disk. A token whose DRAFT doc is still in flight (no
#   numbered counterpart) is NOT a violation. The slug match is EXACT and
#   anchored on the whole basename, so `SPEC-DRAFT-foo` is never satisfied by
#   `SPEC-0001-foobar.md`. Absent/untracked members are SKIPPED with a named
#   INFO line, never a failure.
#   Prints one line per violation / skip; returns 1 iff any violation was found.
#   No pipeline feeds any loop or counter here (here-strings only) and every rc
#   is captured explicitly, so the suite's `set -euo pipefail` can neither mask
#   a failure nor trip SIGPIPE.
scan_stale_draft_refs() {
  local root="$1"
  local page abs toks tok prefix slug dir cand base found=0
  for page in "${STALE_SCAN_PAGES[@]}"; do
    abs="$root/$page"
    if [[ ! -f "$abs" ]]; then
      echo "INFO: stale-draft scan: skipping absent page $page"
      continue
    fi
    if ! git -C "$root" ls-files --error-unmatch "$page" >/dev/null 2>&1; then
      echo "INFO: stale-draft scan: skipping untracked page $page"
      continue
    fi
    toks="$(grep -oE '[A-Z]+-DRAFT-[a-z0-9]+(-[a-z0-9]+)*' "$abs" || true)"
    [[ -n "$toks" ]] || continue
    toks="$(sort -u <<< "$toks")"
    while IFS= read -r tok; do
      [[ -n "$tok" ]] || continue
      prefix="${tok%%-DRAFT-*}"
      slug="${tok#*-DRAFT-}"
      for dir in rfc specs issues requirements releases; do
        for cand in "$root/docs/$dir/$prefix-"[0-9]*"-$slug.md"; do
          [[ -f "$cand" ]] || continue
          base="$(basename "$cand")"
          [[ "$base" =~ ^${prefix}-[0-9]+-${slug}\.md$ ]] || continue
          echo "VIOLATION: $page carries $tok while docs/$dir/$base exists"
          found=1
        done
      done
    done <<< "$toks"
  done
  [[ "$found" -eq 0 ]]
}

# count_lines_matching <pattern> <blob> — grep -c over a HERE-STRING (never a
# pipeline: `echo | grep` dies on SIGPIPE under pipefail) with the no-match
# exit 1 absorbed, so the caller gets a number and never a masked failure.
count_lines_matching() {
  local pat="$1" blob="$2" n=0
  n="$(grep -cE "$pat" <<< "$blob" || true)"
  printf '%s' "${n:-0}"
}

# Seed the PROJECTION SEAM in an iso repo: SOURCES (a change doc, a spec DRAFT,
# a product doc whose `spec:` frontmatter points at the DRAFT) plus the two
# PROJECTIONS generated FROM them, so both projections really carry the DRAFT
# path before the rename. Committed, so the scan's tracked filter sees them.
seed_projection_fixture() {
  local d="$1" slug="$2"
  mkdir -p "$d/docs/product" "$d/docs/ai"
  cat > "$d/docs/issues/CHANGE-0099-$slug.md" <<MD
---
id: $slug
type: change
number: 99
status: implementing
links:
  pr: []
---
# Change — $slug
MD
  cat > "$d/docs/specs/SPEC-DRAFT-$slug.md" <<MD
---
id: $slug
type: spec
number: null
status: implementing
links:
  pr: []
---
# Spec — $slug
MD
  cat > "$d/docs/product/$slug.md" <<MD
---
id: $slug
spec: docs/specs/SPEC-DRAFT-$slug.md
updated: 2026-08-14
---
# Product — $slug

## What it does

It projects a spec path into a generated page.

## Data model

None.

## Interfaces and contracts

None.
MD
  printf '# User Guide\n\nHand-written prose that must survive verbatim.\n' > "$d/docs/USER_GUIDE.md"
  # Spec-AC-22 (spec-close-ceremony-sweep): the generators now enumerate
  # through `git ls-files` (D3's tracked-only walk), so an UNSTAGED fixture
  # document is invisible to them — stage before generating, the way a real
  # intake would (no commit required here; the tracked walk reads staged
  # adds, and the commit below still lands for the allocator step that
  # follows).
  (cd "$d" && git add -A docs)
  (cd "$d" && node .aai/scripts/generate-overview.mjs >/dev/null 2>&1) \
    || log_fail "fixture seed: generate-overview.mjs failed"
  (cd "$d" && node .aai/scripts/generate-userguide-rollup.mjs >/dev/null 2>&1) \
    || log_fail "fixture seed: generate-userguide-rollup.mjs failed"
  # The fixture is worthless unless the seam is really crossed: all three
  # projections must carry the DRAFT path BEFORE the allocator runs.
  assert_contains "$d/docs/USER_GUIDE.md" "SPEC-DRAFT-$slug"
  assert_contains "$d/docs/ai/overview.html" "SPEC-DRAFT-$slug"
  assert_contains "$d/docs/ai/overview-data.json" "SPEC-DRAFT-$slug"
  (cd "$d" && git add -A docs && git commit -qm "docs: seed projection fixture" >/dev/null)
}

# --- TEST-020 (spec TEST-001, Spec-AC-01): the rename regenerates -----------
test_020_alloc_regenerates_spec_pages() {
  log_info "TEST-020: a real allocation leaves no projection holding the DRAFT path..."
  local d; d="$(setup_iso_repo t020)"
  seed_projection_fixture "$d" widget-projection
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/specs/SPEC-DRAFT-widget-projection.md --base-ref main \
      > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/docs/specs/SPEC-0001-widget-projection.md"
  local page
  for page in docs/USER_GUIDE.md docs/ai/overview.html docs/ai/overview-data.json; do
    assert_not_contains "$d/$page" "SPEC-DRAFT-widget-projection"
    assert_contains "$d/$page" "SPEC-0001-widget-projection"
  done
  # containment: the hand-written USER_GUIDE prose outside the markers survived
  assert_contains "$d/docs/USER_GUIDE.md" "Hand-written prose that must survive verbatim."
  # the D3 predicate agrees with the byte assertions
  local rc=0
  (cd "$d" && git add -A docs >/dev/null)
  scan_stale_draft_refs "$d" > "$d/scan.log" 2>&1 || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "post-allocation tree must be clean: $(cat "$d/scan.log")"
  # D4 point 2: the completion line names every page it regenerated, so the
  # stage-me list is carried on stdout rather than remembered.
  assert_contains "$d/alloc.log" "docs/INDEX.md"
  assert_contains "$d/alloc.log" "docs/ai/overview.html"
  assert_contains "$d/alloc.log" "docs/USER_GUIDE.md"
  rm -rf "$d"
  log_pass "TEST-020 allocation regenerated both projections; no stale DRAFT path survives"
}

# --- TEST-021 (spec TEST-002, Spec-AC-01): read-only modes regenerate nothing
test_021_readonly_modes_no_regen() {
  log_info "TEST-021: --dry-run/--guard/--backfill/--reserve leave every page byte-identical..."
  local d; d="$(setup_iso_repo t021)"
  seed_projection_fixture "$d" readonly-projection
  local pages=(docs/USER_GUIDE.md docs/ai/overview.html docs/ai/overview-data.json)
  local before after page rc
  before="$(cd "$d" && shasum -a 256 "${pages[@]}")"
  # --dry-run: exits 0, prints the plan, regenerates nothing
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/specs/SPEC-DRAFT-readonly-projection.md --base-ref main --dry-run \
      > dry.log 2>&1) || log_fail "--dry-run must exit 0: $(cat "$d/dry.log")"
  assert_contains "$d/dry.log" "SPEC-0001-readonly-projection.md"
  # --guard (the staged DRAFT trips it; the exit code is irrelevant here — the
  # invariant under test is that no guard run ever writes a page)
  rc=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard.log 2>&1) || rc=$?
  # --backfill over an already-correct numbered doc
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --backfill \
      --path docs/issues/CHANGE-0099-readonly-projection.md > bf.log 2>&1) \
    || log_fail "--backfill must exit 0: $(cat "$d/bf.log")"
  # --reserve on a doc carrying no provisional marker (usage error, no writes)
  rc=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --reserve \
      --path docs/issues/CHANGE-0099-readonly-projection.md > reserve.log 2>&1) || rc=$?
  after="$(cd "$d" && shasum -a 256 "${pages[@]}")"
  [[ "$before" == "$after" ]] \
    || log_fail "read-only modes must leave every page byte-identical:\nbefore:\n$before\nafter:\n$after"
  # the DRAFT itself is still a DRAFT (nothing was renamed by any of the four)
  assert_file "$d/docs/specs/SPEC-DRAFT-readonly-projection.md"
  rm -rf "$d"
  log_pass "TEST-021 dry-run/guard/backfill/reserve regenerate nothing (sha256 identical)"
}

# --- TEST-022 (spec TEST-003, Spec-AC-02): exactly two generators, in order --
test_022_generator_order_pin() {
  log_info "TEST-022: exactly generate-overview.mjs then generate-userguide-rollup.mjs..."
  local d; d="$(setup_iso_repo t022)"
  seed_projection_fixture "$d" order-projection
  # Replace every candidate generator with a stub that appends its own name to
  # an order file. The two EXCLUDED ones (factory-report, dashboard) and the
  # untracked-here docs-hub must never appear in that file.
  local g
  for g in generate-overview generate-userguide-rollup generate-factory-report \
           generate-dashboard generate-docs-hub; do
    cat > "$d/.aai/scripts/$g.mjs" <<MJS
import fs from 'node:fs';
fs.appendFileSync('genorder.txt', '$g.mjs\\n');
MJS
  done
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/specs/SPEC-DRAFT-order-projection.md --base-ref main \
      > alloc.log 2>&1) \
    || log_fail "allocation must exit 0: $(cat "$d/alloc.log")"
  assert_file "$d/genorder.txt"
  local got want
  got="$(cat "$d/genorder.txt")"
  want="$(printf 'generate-overview.mjs\ngenerate-userguide-rollup.mjs')"
  [[ "$got" == "$want" ]] \
    || log_fail "generator order must be overview then userguide-rollup, and nothing else. got:\n$got"
  rm -rf "$d"
  log_pass "TEST-022 order pinned (overview -> userguide-rollup); factory-report/dashboard/docs-hub never ran"
}

# --- TEST-023 (spec TEST-004, Spec-AC-02): the exclusion survey still holds --
test_023_excluded_generators_survey_pin() {
  log_info "TEST-023: factory-report + dashboard generators build no docs/specs path..."
  local g n
  for g in generate-factory-report.mjs generate-dashboard.mjs; do
    assert_file "$PROJECT_ROOT/.aai/scripts/$g"
    n="$(grep -cF 'docs/specs' "$PROJECT_ROOT/.aai/scripts/$g" || true)"
    [[ "${n:-0}" -eq 0 ]] \
      || log_fail "$g now builds a docs/specs path ($n occurrence(s)) — the D2 exclusion survey is stale, re-run it"
  done
  log_pass "TEST-023 excluded generators embed no spec PATH (D2 survey still true)"
}

# --- shared: materialize a historical/static tree into a scanned git repo ----
# The predicate only reads git-TRACKED pages, so a replay tree must be a real
# (local, zero-network) repo with the files added.
make_scan_repo() {
  local d="$1"
  rm -rf "$d"
  mkdir -p "$d/docs/ai" "$d/docs/specs"
  (cd "$d" && git init -q -b main \
     && git config user.email test@example.com \
     && git config user.name "AAI Test")
  printf '%s' "$d"
}

# --- TEST-024 (spec TEST-005, Spec-AC-03): byte-exact static replay ----------
test_024_static_incident_replay() {
  log_info "TEST-024: PR #255 replay flags 3 pages, PR #256 replay flags 2 (static fixture)..."
  local fx="$PROJECT_ROOT/tests/fixtures/close-regenerate-order"
  [[ -d "$fx" ]] || log_fail "missing byte-exact incident fixture tree: $fx"
  local rc out n
  # PR #255 (00bdd03): USER_GUIDE + overview.html + overview-data.json
  rc=0; out="$(scan_stale_draft_refs "$fx/pr255")" || rc=$?
  [[ "$rc" -eq 1 ]] || log_fail "PR #255 replay must FAIL the check (rc=$rc):\n$out"
  n="$(count_lines_matching '^VIOLATION:' "$out")"
  [[ "$n" -eq 3 ]] || log_fail "PR #255 replay must flag exactly 3 pages (got $n):\n$out"
  local page
  for page in "docs/USER_GUIDE.md" "docs/ai/overview.html" "docs/ai/overview-data.json"; do
    grep -qF "VIOLATION: $page" <<< "$out" || log_fail "PR #255 replay must name $page:\n$out"
  done
  grep -qF "SPEC-DRAFT-spec-reporting-docs-true-up" <<< "$out" \
    || log_fail "PR #255 replay must name the offending slug:\n$out"
  grep -qF "SPEC-0127-spec-reporting-docs-true-up.md" <<< "$out" \
    || log_fail "PR #255 replay must name the numbered counterpart:\n$out"
  # PR #256 (ff8208e): overview.html + overview-data.json only
  rc=0; out="$(scan_stale_draft_refs "$fx/pr256")" || rc=$?
  [[ "$rc" -eq 1 ]] || log_fail "PR #256 replay must FAIL the check (rc=$rc):\n$out"
  n="$(count_lines_matching '^VIOLATION:' "$out")"
  [[ "$n" -eq 2 ]] || log_fail "PR #256 replay must flag exactly 2 pages (got $n):\n$out"
  grep -qF "SPEC-DRAFT-spec-changelog-payload-hardening" <<< "$out" \
    || log_fail "PR #256 replay must name the offending slug:\n$out"
  log_pass "TEST-024 static replay: PR #255 -> 3 violations, PR #256 -> 2, both named"
}

# --- TEST-025 (spec TEST-006, Spec-AC-03): the same replay from real history -
test_025_history_incident_replay() {
  log_info "TEST-025: same two shapes read from git history at 00bdd03 / ff8208e..."
  local sha slug counterpart files f d rc out n want
  local reachable=0
  for sha in 00bdd03 ff8208e; do
    if ! git -C "$PROJECT_ROOT" cat-file -e "$sha^{commit}" 2>/dev/null; then
      log_info "TEST-025: history object $sha unreachable (shallow clone) — arm skipped, the static fixture in TEST-024 always runs"
      continue
    fi
    reachable=$((reachable + 1))
    if [[ "$sha" == "00bdd03" ]]; then
      slug="spec-reporting-docs-true-up"
      counterpart="docs/specs/SPEC-0127-$slug.md"
      files="docs/USER_GUIDE.md docs/ai/overview.html docs/ai/overview-data.json"
      want=3
    else
      slug="spec-changelog-payload-hardening"
      counterpart="docs/specs/SPEC-0128-$slug.md"
      files="docs/ai/overview.html docs/ai/overview-data.json"
      want=2
    fi
    d="$(make_scan_repo "$TEST_DIR/replay-$sha")"
    for f in $files $counterpart; do
      git -C "$PROJECT_ROOT" show "$sha:$f" > "$d/$f" \
        || log_fail "TEST-025: could not materialize $sha:$f"
    done
    (cd "$d" && git add -A >/dev/null)
    rc=0; out="$(scan_stale_draft_refs "$d")" || rc=$?
    [[ "$rc" -eq 1 ]] || log_fail "TEST-025: $sha tree must FAIL the check (rc=$rc):\n$out"
    n="$(count_lines_matching '^VIOLATION:' "$out")"
    [[ "$n" -eq "$want" ]] || log_fail "TEST-025: $sha must flag exactly $want page(s), got $n:\n$out"
    grep -qF "SPEC-DRAFT-$slug" <<< "$out" || log_fail "TEST-025: $sha output must name the slug:\n$out"
    rm -rf "$d"
  done
  log_pass "TEST-025 history replay ran for $reachable/2 incident commit(s) (absent objects degrade named)"
}

# --- TEST-026 (spec TEST-007, Spec-AC-04): precision -------------------------
test_026_detection_precision() {
  log_info "TEST-026: in-flight drafts pass, prefix collisions pass, absent members skip named, live tree passes..."
  local d rc out n
  # (a) in-flight draft: the DRAFT doc still exists and has NO numbered
  #     counterpart -> NOT a violation.
  d="$(make_scan_repo "$TEST_DIR/scan-inflight")"
  printf '<a href="../../docs/specs/SPEC-DRAFT-in-flight-topic.md">spec</a>\n' > "$d/docs/ai/overview.html"
  printf 'placeholder draft\n' > "$d/docs/specs/SPEC-DRAFT-in-flight-topic.md"
  (cd "$d" && git add -A >/dev/null)
  rc=0; out="$(scan_stale_draft_refs "$d")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "an in-flight draft must NOT be flagged:\n$out"
  # (a2) the positive twin — plant the numbered counterpart and the SAME tree
  #      must now be flagged exactly once (the negative control has teeth).
  printf 'numbered\n' > "$d/docs/specs/SPEC-0001-in-flight-topic.md"
  rc=0; out="$(scan_stale_draft_refs "$d")" || rc=$?
  [[ "$rc" -eq 1 ]] || log_fail "planting the numbered counterpart must flag the tree (rc=$rc):\n$out"
  n="$(count_lines_matching '^VIOLATION:' "$out")"
  [[ "$n" -eq 1 ]] || log_fail "planted counterpart must yield exactly 1 violation (got $n):\n$out"
  rm -rf "$d"
  # (b) prefix collision: SPEC-DRAFT-foo must NOT be satisfied by SPEC-0001-foobar.md
  d="$(make_scan_repo "$TEST_DIR/scan-prefix")"
  printf 'see SPEC-DRAFT-foo somewhere\n' > "$d/docs/ai/overview.html"
  printf 'unrelated\n' > "$d/docs/specs/SPEC-0001-foobar.md"
  (cd "$d" && git add -A >/dev/null)
  rc=0; out="$(scan_stale_draft_refs "$d")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "slug matching must be exact, not a prefix:\n$out"
  rm -rf "$d"
  # (b2) SUFFIX collision — the arm the review's mutation exposed as untested.
  #      The basename anchor `^prefix-[0-9]+-slug\.md$` is load-bearing here,
  #      not in (b): the glob `SPEC-*-foo.md` already excludes `foobar`, but it
  #      MATCHES `SPEC-0131-close-regenerate-order.md` for the draft slug
  #      `order`. Deleting the anchor left the whole suite green while
  #      false-positiving a legitimately in-flight draft (review NB-5).
  d="$(make_scan_repo "$TEST_DIR/scan-suffix")"
  printf 'see SPEC-DRAFT-order somewhere\n' > "$d/docs/ai/overview.html"
  printf 'in flight\n' > "$d/docs/specs/SPEC-DRAFT-order.md"
  printf 'unrelated numbered doc\n' > "$d/docs/specs/SPEC-0131-close-regenerate-order.md"
  (cd "$d" && git add -A >/dev/null)
  rc=0; out="$(scan_stale_draft_refs "$d")" || rc=$?
  [[ "$rc" -eq 0 ]] \
    || log_fail "slug matching must be exact on the WHOLE basename: a draft slug that is a SUFFIX of a numbered doc's slug must not fire:\n$out"
  rm -rf "$d"
  # (c) non-generated runtime state is never scanned: docs/ai/STATE.yaml may
  #     legitimately record a DRAFT path whose counterpart now exists.
  d="$(make_scan_repo "$TEST_DIR/scan-state")"
  printf '  source: docs/specs/SPEC-DRAFT-state-recorded.md\n' > "$d/docs/ai/STATE.yaml"
  printf 'numbered\n' > "$d/docs/specs/SPEC-0002-state-recorded.md"
  (cd "$d" && git add -A >/dev/null)
  rc=0; out="$(scan_stale_draft_refs "$d")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "docs/ai/STATE.yaml must never be scanned:\n$out"
  local p
  for p in "${STALE_SCAN_PAGES[@]}"; do
    [[ "$p" != "docs/ai/STATE.yaml" ]] || log_fail "docs/ai/STATE.yaml must not be in the closed list"
  done
  rm -rf "$d"
  # (d) an absent closed-list member is SKIPPED with a named INFO line, exit 0
  d="$(make_scan_repo "$TEST_DIR/scan-absent")"
  printf 'clean page\n' > "$d/docs/ai/overview.html"
  (cd "$d" && git add -A >/dev/null)
  rc=0; out="$(scan_stale_draft_refs "$d")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "absent closed-list members must not fail the check:\n$out"
  grep -qF "skipping absent page docs/USER_GUIDE.md" <<< "$out" \
    || log_fail "an absent member must be named, never silently dropped:\n$out"
  # an untracked page is skipped named too (a guard over an untracked file is theatre)
  printf 'SPEC-DRAFT-untracked-topic\n' > "$d/docs/ai/overview-data.json"
  printf 'numbered\n' > "$d/docs/specs/SPEC-0003-untracked-topic.md"
  rc=0; out="$(scan_stale_draft_refs "$d")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "an untracked page must be skipped, not flagged:\n$out"
  grep -qF "skipping untracked page docs/ai/overview-data.json" <<< "$out" \
    || log_fail "an untracked member must be named:\n$out"
  rm -rf "$d"
  # (e) the LIVE repository tree passes, despite the DRAFT literals all over the
  #     spec/test corpus and the DRAFT path recorded in docs/ai/STATE.yaml.
  rc=0; out="$(scan_stale_draft_refs "$PROJECT_ROOT")" || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "the live repository tree must be clean:\n$out"
  log_pass "TEST-026 precision: in-flight passes (planted counterpart fires), exact slug match, STATE/corpus never read, live tree clean"
}

# --- TEST-027 (spec TEST-008, Spec-AC-05): honest degradation ----------------
test_027_regen_degradation() {
  log_info "TEST-027: absent generator silent, failing generator one named INFO line, exit 0 either way..."
  local d rc out n
  # (a) BOTH generators absent -> silent skip, exit 0, rename still happened
  d="$(setup_iso_repo t027a)"
  seed_projection_fixture "$d" degrade-absent
  rm "$d/.aai/scripts/generate-overview.mjs" "$d/.aai/scripts/generate-userguide-rollup.mjs"
  rc=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/specs/SPEC-DRAFT-degrade-absent.md --base-ref main \
      > alloc.log 2> alloc.err) || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "absent generators must not change the exit code (got $rc): $(cat "$d/alloc.err")"
  assert_file "$d/docs/specs/SPEC-0001-degrade-absent.md"
  out="$(cat "$d/alloc.err")"
  n="$(count_lines_matching 'allocate-doc-number: INFO' "$out")"
  [[ "$n" -eq 0 ]] || log_fail "an ABSENT generator must degrade SILENTLY (got $n INFO line(s)):\n$out"
  rm -rf "$d"
  # (b) each generator, present but exiting 1 -> exactly ONE named INFO line
  local g
  for g in generate-overview generate-userguide-rollup; do
    d="$(setup_iso_repo "t027-$g")"
    seed_projection_fixture "$d" "degrade-$g"
    printf 'process.exit(1);\n' > "$d/.aai/scripts/$g.mjs"
    rc=0
    (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
        --path "docs/specs/SPEC-DRAFT-degrade-$g.md" --base-ref main \
        > alloc.log 2> alloc.err) || rc=$?
    [[ "$rc" -eq 0 ]] || log_fail "a FAILING $g must not change the exit code (got $rc): $(cat "$d/alloc.err")"
    assert_file "$d/docs/specs/SPEC-0001-degrade-$g.md"
    out="$(cat "$d/alloc.err")"
    n="$(count_lines_matching "^allocate-doc-number: INFO $g\.mjs regen skipped \(best-effort, non-fatal\):" "$out")"
    [[ "$n" -eq 1 ]] \
      || log_fail "a failing $g must emit EXACTLY ONE named INFO line (got $n):\n$out"
    rm -rf "$d"
  done
  log_pass "TEST-027 degradation: absent silent, failing named once, exit code never changes"
}

# --- TEST-028 (spec TEST-009, Spec-AC-05): pre-existing exit codes unchanged -
test_028_exit_contract_unchanged() {
  log_info "TEST-028: no-args 2, unreachable base ref 3, guard violation 4 — unchanged by the regen hook..."
  local d; d="$(setup_iso_repo t028)"
  seed_projection_fixture "$d" exit-contract
  local rc
  rc=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs > noargs.log 2>&1) || rc=$?
  [[ "$rc" -eq 2 ]] || log_fail "no-args must still exit 2 (got $rc): $(cat "$d/noargs.log")"
  rc=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs \
      --path docs/specs/SPEC-DRAFT-exit-contract.md --base-ref origin/nonexistent \
      > unreach.log 2>&1) || rc=$?
  [[ "$rc" -eq 3 ]] || log_fail "unreachable base ref must still exit 3 (got $rc): $(cat "$d/unreach.log")"
  assert_file "$d/docs/specs/SPEC-DRAFT-exit-contract.md"
  rc=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --guard > guard.log 2>&1) || rc=$?
  [[ "$rc" -eq 4 ]] || log_fail "a staged DRAFT must still trip --guard with exit 4 (got $rc): $(cat "$d/guard.log")"
  rm -rf "$d"
  log_pass "TEST-028 exit contract unchanged (2 / 3 / 4)"
}

# --- TEST-029 (spec TEST-010, Spec-AC-06): close-work-item.mjs is untouched --
# D5 pin: this scope deliberately does NOT touch the close ceremony (its
# snapshot/rollback transaction truncates EVENTS.jsonl by byte length, and both
# incidents happened WITH its regen tail already in place, because it runs after
# `gh pr create`). A future scope that legitimately edits close-work-item.mjs
# must update this pin in the same commit — that friction is the point.
#
# role-verification-guards unification: this WAS a base-ref byte-diff-empty
# check; it now shares the content-hash allowlist mechanism with
# test-aai-follow-ups.sh TEST-008 (tests/skills/lib/close-work-item-pin.sh) —
# see that file's header for why two independently frozen pins on the same
# file needed one shared mechanism. A useful side effect: hashing the file
# directly needs no reachable base ref at all, so the old
# base-ref-unreachable NOT-VERIFIED degrade path no longer applies here.
test_029_close_work_item_byte_unchanged() {
  log_info "TEST-029: close-work-item.mjs content hash is on the shared allowlist..."
  # OK-vs-ABSENT/MISMATCH/unrecognized-status assertion hoisted into
  # close_work_item_pin_assert (role-verification-guards remediation, N-B) —
  # one guard shared with test-aai-follow-ups.sh TEST-008, not a copy.
  local result hash
  result="$(close_work_item_pin_assert "$PROJECT_ROOT")" || log_fail "TEST-029: $result"
  hash="${result#OK }"
  log_pass "TEST-029 close-work-item.mjs content hash $hash is on the shared allowlist"
}

# --- TEST-030 (spec TEST-012, Spec-AC-07): the ordering is documented --------
test_030_ordering_documented() {
  log_info "TEST-030: SKILL_PR step 1b + allocator stdout + allocator header name the pages..."
  local pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
  local alloc="$ALLOC_SCRIPT"
  assert_file "$pr"; assert_file "$alloc"
  # (a) step 1b's what-it-regenerates line names all three pages.
  local sec; sec="$(awk '/^1b\. /{on=1} /^1c\. /{on=0} on' "$pr")"
  [[ -n "$sec" ]] || log_fail "could not extract SKILL_PR step 1b"
  local page
  for page in "docs/INDEX.md" "docs/ai/overview.html" "docs/USER_GUIDE.md"; do
    grep -qF "$page" <<< "$sec" \
      || log_fail "SKILL_PR step 1b must name $page as regenerated by the allocator"
  done
  # (b) the in-scope STAGING list is load-bearing: an unstaged regenerated page
  #     makes the whole prevention inert. It must name them too.
  local stage; stage="$(awk '/Update the in-scope list/{on=1} on&&/^   - Exit codes/{on=0} on' <<< "$sec")"
  [[ -n "$stage" ]] || log_fail "could not extract SKILL_PR step 1b's in-scope staging bullet"
  for page in "overview" "USER_GUIDE"; do
    grep -qF "$page" <<< "$stage" \
      || log_fail "SKILL_PR step 1b's in-scope staging list must ADD the regenerated $page page (unstaged pages make the fix inert)"
  done
  # (c) the allocator's header comment states the ordering contract.
  local hdr; hdr="$(awk 'NR<=60' "$alloc")"
  grep -qF "generate-overview.mjs" <<< "$hdr" \
    || log_fail "the allocator header must name generate-overview.mjs"
  grep -qF "generate-userguide-rollup.mjs" <<< "$hdr" \
    || log_fail "the allocator header must name generate-userguide-rollup.mjs"
  # (d) the completion stdout line names the regenerated pages (source pin; the
  #     runtime pin is TEST-020's assertion on alloc.log).
  grep -qF 'allocate complete:' "$alloc" \
    || log_fail "the allocator must still print a completion line"
  log_pass "TEST-030 ordering documented in SKILL_PR 1b (both lines) + allocator header + completion line"
}

# --- TEST-031 (spec TEST-013, Spec-AC-07): suite-map row widened -------------
test_031_suite_map_row() {
  log_info "TEST-031: the aai-doc-numbering suite-map row carries the closed-list pages..."
  local map="$PROJECT_ROOT/tests/skills/suite-map.yaml"
  assert_file "$map"
  local row; row="$(awk '/^  aai-doc-numbering:/{on=1;next} on&&/^  [a-z]/{on=0} on' "$map")"
  [[ -n "$row" ]] || log_fail "no aai-doc-numbering row in $map"
  local page
  for page in "${STALE_SCAN_PAGES[@]}"; do
    grep -qF "$page" <<< "$row" \
      || log_fail "suite-map aai-doc-numbering row must list $page so a page-touching diff re-selects the suite that owns the invariant"
  done
  grep -qF "tests/fixtures/close-regenerate-order" <<< "$row" \
    || log_fail "suite-map aai-doc-numbering row must list the incident-replay fixture tree"
  log_pass "TEST-031 suite-map aai-doc-numbering row carries every closed-list page + the replay fixtures"
}

# --- TEST-552 (spec-close-ceremony-sweep Spec-AC-20, D2) ---------------------
# SKILL_PR step 1b names the restamp invocation IMMEDIATELY AFTER the
# allocator's own invocation line, keyed on the allocator's own completion
# output (the `allocated ...` line), so a renumbered frozen spec is restamped
# in the SAME step that renumbered it rather than left to redden later.
test_552_skill_pr_runs_the_restamp() {
  log_info "TEST-552: SKILL_PR step 1b names the restamp invocation immediately after the allocator call, keyed on the allocator's own completion output..."
  local pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
  local alloc="$ALLOC_SCRIPT"
  assert_file "$pr"; assert_file "$alloc"

  local sec; sec="$(awk '/^1b\. /{on=1} /^1c\. /{on=0} on' "$pr")"
  [[ -n "$sec" ]] || log_fail "TEST-552: could not extract SKILL_PR step 1b"

  grep -qF 'spec-amend.mjs restamp' <<< "$sec" \
    || log_fail "TEST-552: SKILL_PR step 1b must name the spec-amend.mjs restamp invocation"

  # Ordering: the restamp line must sit AFTER the allocator's own invocation
  # line within step 1b — awk over the extracted section (a here-string, not
  # a pipe from a live producer, so no early-closing-reader risk under -o
  # pipefail).
  local alloc_line restamp_line
  alloc_line="$(awk 'index($0,"allocate-doc-number.mjs --path"){print NR; exit}' <<< "$sec")"
  restamp_line="$(awk 'index($0,"spec-amend.mjs restamp"){print NR; exit}' <<< "$sec")"
  [[ -n "$alloc_line" ]] \
    || log_fail "TEST-552: could not find the allocator's own invocation line inside step 1b"
  [[ -n "$restamp_line" ]] \
    || log_fail "TEST-552: could not find the restamp invocation line inside step 1b"
  [[ "$restamp_line" -gt "$alloc_line" ]] \
    || log_fail "TEST-552: the restamp invocation (line $restamp_line) must appear AFTER the allocator's own invocation (line $alloc_line) in step 1b"

  # Keyed on the allocator's own completion output: step 1b must reference
  # the `allocated ...` completion line's own leading word, and the allocator
  # itself must still print it (source pin, mirroring TEST-030's discipline).
  grep -qF 'allocated' <<< "$sec" \
    || log_fail "TEST-552: step 1b must key the restamp off the allocator's own completion output (the 'allocated ...' line)"
  grep -qF 'allocate complete:' "$alloc" \
    || log_fail "TEST-552: the allocator must still print a completion line"

  log_pass "TEST-552 SKILL_PR step 1b names the restamp invocation right after the allocator call, keyed on the allocator's own completion output"
}

# --- TEST-589 (Spec-AC-30, Amendment 20) -------------------------------------
# allocate-doc-number.mjs's SPEC_PAGE_GENERATORS is `protected_paths_l3` and
# cannot import lib/docs-model.mjs's SHARED_GENERATED_PAGES (D1) — the two
# lists are kept in sync BY HAND, and validation-round4 named this as exactly
# the same class of invisible drift as B1-R4: "no test reads
# SPEC_PAGE_GENERATORS at all... both lists would pass every check the ride
# has" if someone added a generator to the allocator whose page is not in the
# shared set, or renamed one of the three. This test PINS the agreement from
# the test side (the only side that CAN import both): it parses
# SPEC_PAGE_GENERATORS's own literal `pages: [...]` arrays straight out of
# allocate-doc-number.mjs's source text (never edits or imports that L3 file)
# and asserts every page it names is a member of SHARED_GENERATED_PAGES.
#
# validation-round5 NB-1 (non-blocking, fixed): the extraction regex only
# matched a SINGLE-quoted `'docs/...'` string, so a page string written with
# double quotes was silently not extracted — the NO-PAGES-EXTRACTED guard
# only fires at ZERO extractions, so the run still passed on the OTHER pages.
# Fixed: the extraction now matches either quote style.
#
# S1 (non-blocking, fixed): subset containment alone lets a DROPPED page pass
# silently — shrinking `pages: [...]` (even to empty) still satisfies "every
# extracted page is a member", so nothing reddened. `EXPECTED_ALLOCATOR_PAGES`
# below is the test-side pin of the allocator's CURRENT three pages (the only
# way to catch a drop without importing the protected_paths_l3 file itself,
# D1); extraction must equal it EXACTLY, in addition to the pre-existing
# subset-of-SHARED_GENERATED_PAGES check (that direction still catches an
# ADDED page the shared set does not recognize, membership or not).
test_589_allocator_pages_agree_with_shared_set() {
  log_info "TEST-589: allocate-doc-number.mjs's SPEC_PAGE_GENERATORS pages are all members of lib/docs-model.mjs's SHARED_GENERATED_PAGES, and match the pinned expected set exactly..."
  local -a EXPECTED_ALLOCATOR_PAGES=(
    "docs/ai/overview.html"
    "docs/ai/overview-data.json"
    "docs/USER_GUIDE.md"
  )
  local expected_sorted; expected_sorted="$(printf '%s\n' "${EXPECTED_ALLOCATOR_PAGES[@]}" | sort)"
  local out rc
  out="$(node -e '
    import("node:fs").then(async (fsMod) => {
      const fs = fsMod.default;
      const { SHARED_GENERATED_PAGES } = await import("'"$PROJECT_ROOT"'/.aai/scripts/lib/docs-model.mjs");
      const src = fs.readFileSync("'"$PROJECT_ROOT"'/.aai/scripts/allocate-doc-number.mjs", "utf8");
      const m = src.match(/const SPEC_PAGE_GENERATORS = \[([\s\S]*?)\n\];/);
      if (!m) { console.log("BLOCK-NOT-FOUND"); process.exit(2); }
      const pages = [...m[1].matchAll(/[\x27"]((?:docs)\/[^\x27"]+)[\x27"]/g)].map((x) => x[1]);
      if (pages.length === 0) { console.log("NO-PAGES-EXTRACTED"); process.exit(2); }
      const bad = pages.filter((p) => !SHARED_GENERATED_PAGES.has(p));
      console.log(`PAGES:${pages.join(",")}`);
      console.log(`BAD:${bad.join(",")}`);
      process.exit(bad.length ? 1 : 0);
    });
  ' 2>&1)"; rc=$?

  if [[ "$out" == *"BLOCK-NOT-FOUND"* ]]; then
    log_fail "TEST-589: could not locate SPEC_PAGE_GENERATORS in allocate-doc-number.mjs — the extraction regex needs updating for whatever shape it moved to"
    return
  fi
  if [[ "$out" == *"NO-PAGES-EXTRACTED"* ]]; then
    log_fail "TEST-589: SPEC_PAGE_GENERATORS block found but no docs/ page string was extracted from it — extraction regex is stale"
    return
  fi
  if [[ "$rc" -ne 0 ]]; then
    log_fail "TEST-589: allocate-doc-number.mjs's SPEC_PAGE_GENERATORS names a page SHARED_GENERATED_PAGES does not (both lists have drifted apart): $out"
    return
  fi
  local pages_line; pages_line="$(grep -oE '^PAGES:.*' <<<"$out" | cut -d: -f2-)"
  local extracted_sorted; extracted_sorted="$(tr ',' '\n' <<<"$pages_line" | sort)"
  [[ "$extracted_sorted" == "$expected_sorted" ]] \
    || log_fail "TEST-589: SPEC_PAGE_GENERATORS must extract EXACTLY the pinned expected set (extracted: $(tr '\n' ' ' <<<"$extracted_sorted") | expected: $(tr '\n' ' ' <<<"$expected_sorted")) — a page was dropped, added or renamed"
  log_pass "TEST-589: every SPEC_PAGE_GENERATORS page agrees with SHARED_GENERATED_PAGES and matches the pinned expected set exactly ($out)"
}

# --- TEST-808 / TEST-809 (shipped-guards-have-no-downstream-trigger, Spec-AC-05)
# CHECK 8's `enforce` arm is merge-point-aware: with doc_number_guard: enforce
# the host blocks a committed unnumbered draft on the DEFAULT branch (R1:
# refs/remotes/origin/HEAD, else main) and reports it elsewhere with one line
# `Doc-numbering guard: enforce applies on <default> only; on <branch> this is
# report-only`. Measured (spec M3): the AAI flow commits drafts on branches by
# design, so wiring the host into every commit without this refuses every
# intake commit. Fixture: setup_iso_repo's real allocator + host, a committed
# draft, the dial flipped per arm; no origin/HEAD is set (the fixture's bare
# origin is never fetched), so R1 assumes main and says so.
sg808_fixture() {
  local d; d="$(setup_iso_repo "$1")"
  seed_rfcs "$d" 3
  write_draft "$d" rfc RFC committed-on-branch
  (cd "$d" && git add docs/rfc/RFC-DRAFT-committed-on-branch.md && git commit -qm "intake: draft on a branch")
  printf '%s' "$d"
}

test_808_check8_enforce_is_merge_point_aware() {
  log_info "TEST-808: doc_number_guard: enforce blocks on the default branch only; a feature branch reports with the one NOTE line..."
  local d rc
  d="$(sg808_fixture t808)"
  printf 'doc_number_guard: enforce\n' > "$d/docs/ai/docs-audit.yaml"
  # feature branch: findings printed, ONE downgrade line, exit 0
  (cd "$d" && git checkout -q -b feature/x)
  set +e
  (cd "$d" && bash .aai/scripts/pre-commit-checks.sh > pc-feature.log 2>&1)
  rc=$?
  set -e
  [[ "$rc" -eq 0 ]] || log_fail "TEST-808: enforce on a feature branch must exit 0 (report-only), got $rc: $(tail -12 "$d/pc-feature.log")"
  grep -qF "RFC-DRAFT-committed-on-branch" "$d/pc-feature.log" || log_fail "TEST-808: expected 'RFC-DRAFT-committed-on-branch' in $d/pc-feature.log"
  grep -qF "enforce applies on main only" "$d/pc-feature.log" || log_fail "TEST-808: expected 'enforce applies on main only' in $d/pc-feature.log"
  grep -qF "on feature/x this is report-only" "$d/pc-feature.log" || log_fail "TEST-808: expected 'on feature/x this is report-only' in $d/pc-feature.log"
  grep -qF "default branch assumed main" "$d/pc-feature.log" || log_fail "TEST-808: expected 'default branch assumed main' in $d/pc-feature.log"
  [[ "$(grep -c 'enforce applies on main only' "$d/pc-feature.log")" -eq 1 ]] \
    || log_fail "TEST-808: the downgrade must be stated exactly once"
  if grep -qF "commit blocked" "$d/pc-feature.log"; then log_fail "TEST-808: did not expect 'commit blocked' in $d/pc-feature.log"; fi
  # default branch: blocked as today
  (cd "$d" && git checkout -q main)
  set +e
  (cd "$d" && bash .aai/scripts/pre-commit-checks.sh > pc-main.log 2>&1)
  rc=$?
  set -e
  [[ "$rc" -eq 1 ]] || log_fail "TEST-808: enforce on the default branch must exit 1, got $rc: $(tail -12 "$d/pc-main.log")"
  grep -qF "commit blocked" "$d/pc-main.log" || log_fail "TEST-808: expected 'commit blocked' in $d/pc-main.log"
  if grep -qF "enforce applies on main only" "$d/pc-main.log"; then log_fail "TEST-808: did not expect 'enforce applies on main only' in $d/pc-main.log"; fi
  # report-only: exit 0 on both, findings printed, no downgrade line
  printf 'doc_number_guard: report-only\n' > "$d/docs/ai/docs-audit.yaml"
  (cd "$d" && bash .aai/scripts/pre-commit-checks.sh > pc-ro-main.log 2>&1) \
    || log_fail "TEST-808: report-only on main must exit 0: $(tail -12 "$d/pc-ro-main.log")"
  grep -qF "RFC-DRAFT-committed-on-branch" "$d/pc-ro-main.log" || log_fail "TEST-808: expected 'RFC-DRAFT-committed-on-branch' in $d/pc-ro-main.log"
  if grep -qF "enforce applies on main only" "$d/pc-ro-main.log"; then log_fail "TEST-808: did not expect 'enforce applies on main only' in $d/pc-ro-main.log"; fi
  (cd "$d" && git checkout -q feature/x)
  (cd "$d" && bash .aai/scripts/pre-commit-checks.sh > pc-ro-feature.log 2>&1) \
    || log_fail "TEST-808: report-only on a feature branch must exit 0: $(tail -12 "$d/pc-ro-feature.log")"
  grep -qF "RFC-DRAFT-committed-on-branch" "$d/pc-ro-feature.log" || log_fail "TEST-808: expected 'RFC-DRAFT-committed-on-branch' in $d/pc-ro-feature.log"
  if grep -qF "enforce applies on main only" "$d/pc-ro-feature.log"; then log_fail "TEST-808: did not expect 'enforce applies on main only' in $d/pc-ro-feature.log"; fi
  rm -rf "$d"
  log_pass "TEST-808 CHECK 8 enforce is merge-point-aware: feature branch reports with one downgrade line (exit 0), default branch blocks (exit 1), report-only exits 0 on both"
}

# --- TEST-3794: research + hotfix are known allocator types ------------------
# allocator-research-hotfix-types Spec-AC-01. TYPE_MAP must carry the two rows
# the DURABLE DOC IDENTITY table in .aai/INTAKE_COMMON.md declares; the paths
# draftFilename builds must pass the real intake gate; a real allocation with
# each --type must number next to a seeded RES-0004 / ISSUE-0001.
test_3794_research_hotfix_types() {
  log_info "TEST-3794: --type research / hotfix build, pass the intake gate, and allocate..."
  local d; d="$(setup_iso_repo t3794)"
  cp "$PROJECT_ROOT/.aai/INTAKE_COMMON.md" "$d/.aai/INTAKE_COMMON.md"
  [[ -f "$PROJECT_ROOT/.aai/templates/RESEARCH_TEMPLATE.md" ]] || log_fail "TEST-3794: research template missing"

  # 1. draftFilename builds the two exact paths.
  local built
  built="$(ALLOC_MOD="$d/.aai/scripts/allocate-doc-number.mjs" node --input-type=module -e '
    import { pathToFileURL } from "node:url";
    const { draftFilename } = await import(pathToFileURL(process.env.ALLOC_MOD).href);
    console.log(draftFilename("research", "probe"));
    console.log(draftFilename("hotfix", "probe"));
  ' 2>&1)" || log_fail "TEST-3794: draftFilename must build research and hotfix paths: $built"
  local want_res="docs/specs/RES-DRAFT-probe.md" want_fix="docs/issues/ISSUE-DRAFT-probe.md"
  [[ "$built" == "$want_res"$'\n'"$want_fix" ]] \
    || log_fail "TEST-3794: draftFilename built unexpected paths: $built"

  # 2. each built path, holding template frontmatter, passes the REAL gate.
  cp "$PROJECT_ROOT/.aai/templates/RESEARCH_TEMPLATE.md" "$d/$want_res"
  cp "$PROJECT_ROOT/.aai/templates/ISSUE_TEMPLATE.md" "$d/$want_fix"
  local rel rc=0
  for rel in "$want_res" "$want_fix"; do
    rc=0
    (cd "$d" && node .aai/scripts/docs-audit.mjs --intake-file "$rel" > "gate.log" 2>&1) || rc=$?
    [[ "$rc" -eq 0 ]] || log_fail "TEST-3794: --intake-file must accept $rel (rc=$rc): $(cat "$d/gate.log")"
  done
  rm -f "$d/$want_res" "$d/$want_fix"

  # 3. a real allocation next to seeded RES-0004 and ISSUE-0001.
  cat > "$d/docs/specs/RES-0004-seed.md" <<'MD'
---
id: res-seed
type: research
number: 4
status: done
links:
  pr: []
---
# Seed research
MD
  cat > "$d/docs/issues/ISSUE-0001-seed.md" <<'MD'
---
id: issue-seed
type: issue
number: 1
status: done
links:
  pr: []
---
# Seed issue
MD
  (cd "$d" && git add docs && git commit -qm "docs: seed RES-0004 and ISSUE-0001")
  (cd "$d" && git checkout -q -b feature/t3794)
  cat > "$d/docs/specs/RES-DRAFT-spike.md" <<'MD'
---
id: spike
type: research
number: null
status: draft
links:
  pr: []
---
# Draft research
MD
  cat > "$d/docs/issues/ISSUE-DRAFT-patch.md" <<'MD'
---
id: patch
type: issue
number: null
status: draft
links:
  pr: []
---
# Draft hotfix
MD
  (cd "$d" && git add docs && git commit -qm "docs: add research and hotfix drafts")
  rc=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --type research \
      --path docs/specs/RES-DRAFT-spike.md --base-ref main > alloc-res.log 2>&1) || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-3794: --type research must exit 0 (rc=$rc): $(cat "$d/alloc-res.log")"
  assert_file "$d/docs/specs/RES-0005-spike.md"
  rc=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --type hotfix \
      --path docs/issues/ISSUE-DRAFT-patch.md --base-ref main > alloc-fix.log 2>&1) || rc=$?
  [[ "$rc" -eq 0 ]] || log_fail "TEST-3794: --type hotfix must exit 0 (rc=$rc): $(cat "$d/alloc-fix.log")"
  assert_file "$d/docs/issues/ISSUE-0002-patch.md"
  [[ ! -f "$d/docs/specs/RES-DRAFT-spike.md" && ! -f "$d/docs/issues/ISSUE-DRAFT-patch.md" ]] \
    || log_fail "TEST-3794: the DRAFT files must be renamed away"
  grep -qE '^number:[[:space:]]*5[[:space:]]*$' "$d/docs/specs/RES-0005-spike.md" || log_fail "TEST-3794: RES stamp must be 5"
  grep -qE '^number:[[:space:]]*2[[:space:]]*$' "$d/docs/issues/ISSUE-0002-patch.md" || log_fail "TEST-3794: ISSUE stamp must be 2"

  # 4. negative control: an unknown type is still refused, by name.
  rc=0
  (cd "$d" && node .aai/scripts/allocate-doc-number.mjs --type bogus > bogus.log 2>&1) || rc=$?
  [[ "$rc" -eq 2 ]] || log_fail "TEST-3794: --type bogus must exit 2 (rc=$rc)"
  grep -qF "bogus" "$d/bogus.log" || log_fail "TEST-3794: --type bogus must name the unknown type: $(cat "$d/bogus.log")"
  rm -rf "$d"
  log_pass "TEST-3794 research and hotfix build, pass the intake gate, allocate RES-0005 / ISSUE-0002; bogus still exits 2"
}

# --- TEST-3796: symlinked-checkout invocation runs main() --------------------
# allocator-research-hotfix-types Spec-AC-03 (D4): the guard resolves both sides
# through realpath. Unresolved, a run through a symlink exits 0 printing nothing.
test_3796_symlinked_invocation() {
  log_info "TEST-3796: the allocator behaves the same through a symlinked checkout..."
  local symdir; symdir="$(mktemp -d "${TMPDIR:-/tmp}/aai-alloc-symlink.XXXXXX")"
  ln -s "$PROJECT_ROOT" "$symdir/repo"
  local direct="$PROJECT_ROOT/.aai/scripts/allocate-doc-number.mjs"
  local viasym="$symdir/repo/.aai/scripts/allocate-doc-number.mjs"
  local d_out d_err s_out s_err d_rc s_rc
  d_rc=0; s_rc=0
  d_out="$(node "$direct" --type bogus 2>"$symdir/d.err")" || d_rc=$?
  s_out="$(node "$viasym" --type bogus 2>"$symdir/s.err")" || s_rc=$?
  d_err="$(cat "$symdir/d.err")"; s_err="$(cat "$symdir/s.err")"
  [[ "$d_rc" -eq 2 ]] || log_fail "TEST-3796: direct --type bogus must exit 2 (rc=$d_rc)"
  [[ "$s_rc" -eq 2 ]] || log_fail "TEST-3796: symlinked --type bogus must exit 2 (rc=$s_rc, stderr: $s_err)"
  grep -qF "bogus" <<<"$s_err" || log_fail "TEST-3796: symlinked --type bogus must name bogus on stderr: $s_err"
  [[ "$d_out" == "$s_out" && "$d_err" == "$s_err" ]] || log_fail "TEST-3796: --type bogus differs through the symlink"
  d_rc=0; s_rc=0
  d_out="$(node "$direct" --help 2>&1)" || d_rc=$?
  s_out="$(node "$viasym" --help 2>&1)" || s_rc=$?
  [[ "$d_rc" -eq 0 && "$s_rc" -eq 0 ]] || log_fail "TEST-3796: --help must exit 0 (direct $d_rc, symlink $s_rc)"
  grep -qF "Usage" <<<"$s_out" || log_fail "TEST-3796: symlinked --help must print the usage: $s_out"
  [[ "$d_out" == "$s_out" ]] || log_fail "TEST-3796: --help differs through the symlink"
  rm -rf "$symdir"
  log_pass "TEST-3796 symlinked and direct runs agree on stdout, stderr and exit code"
}

# --- TEST-3798: the consumer-visible CHANGELOG entry -------------------------
# allocator-research-hotfix-types Spec-AC-04.
test_3798_changelog_entry() {
  log_info "TEST-3798: CHANGELOG.md holds exactly one heading for the allocator fix..."
  local n=0
  n="$(/usr/bin/grep -cE '^## \[(unreleased|v[0-9]{4}\.[0-9]{2}\.[0-9]{2})\] — fix: the doc-number allocator accepts research and hotfix' "$PROJECT_ROOT/CHANGELOG.md")" || n=0
  [[ "$n" -eq 1 ]] || log_fail "TEST-3798: CHANGELOG.md must hold exactly one such heading (found $n)"
  log_pass "TEST-3798 CHANGELOG.md names research and hotfix in exactly one entry heading"
}

main() {
  echo ""
  echo "AAI Doc-Numbering Test Suite (SPEC-0015 / RFC-0007)"
  echo "==================================================="
  echo ""
  check_deps
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-doc-numbering-test.XXXXXX")"

  local tests=(
    test_001_slug_and_filename
    test_002_collision_suffix
    test_003_draft_passes_audit_and_index
    test_004_allocator_renames
    test_005_exit_codes
    test_006_concurrency
    test_007_no_draft_guard
    test_008_duplicate_guard
    test_009_index_display_id
    test_010_allocator_absent_fallback
    test_011_backfill
    test_012_wiring
    test_013_regression
    test_014_crlf_stamp
    test_015_guard_staged_only
    test_016_per_type_digit_width
    test_017_project_dominant_width
    test_018_enforce_flip
    test_019_code_tree_rewrite
    # CHANGE-0143 / spec-close-regenerate-order
    test_020_alloc_regenerates_spec_pages
    test_021_readonly_modes_no_regen
    test_022_generator_order_pin
    test_023_excluded_generators_survey_pin
    test_024_static_incident_replay
    test_025_history_incident_replay
    test_026_detection_precision
    test_027_regen_degradation
    test_028_exit_contract_unchanged
    test_029_close_work_item_byte_unchanged
    test_030_ordering_documented
    test_031_suite_map_row
    test_552_skill_pr_runs_the_restamp
    test_589_allocator_pages_agree_with_shared_set
    test_808_check8_enforce_is_merge_point_aware
    test_3794_research_hotfix_types
    test_3796_symlinked_invocation
    test_3798_changelog_entry
  )

  # Selector mode (shipped-guards-have-no-downstream-trigger): `bash <suite>
  # test_808_...` runs ONLY the named arm(s) — the shape mutation-run.mjs and the
  # TDD lane use to capture per-row RED/GREEN evidence without the whole suite.
  # An unknown name is refused (exit 2) rather than silently running nothing.
  # `declare -F "$1"` is the dispatch idiom mutation-run.mjs and hygiene-pack's
  # hp_scan_selector_suites recognise (POSITIONAL_DISPATCH_PATTERNS), so a
  # recorded mutation isolates ONE arm instead of re-running all of them.
  if [[ $# -gt 0 ]]; then
    declare -F "$1" >/dev/null || { echo "Unknown test: $1" >&2; exit 2; }
    local sel
    for sel in "$@"; do
      declare -F "$sel" >/dev/null || { echo "Unknown test: $sel" >&2; exit 2; }
    done
    tests=("$@")
  fi

  local t total=${#tests[@]} failed_names=()
  for t in "${tests[@]}"; do
    # THE SUBSHELL IS THE WHOLE MECHANISM (fu-docnumbering-logfail-aborts-suite).
    # `log_fail` still `exit 1`s — that is what aborts the ARM at the failed
    # assertion instead of letting it run on against invalid fixture state —
    # but inside `( )` that exit ends the subshell, not the suite, so every
    # later arm still runs and every arm's verdict is reported. Shape copied
    # verbatim from tests/skills/test-aai-test-canon.sh's `run_all` (same
    # helper set: `set -euo pipefail`, `log_fail(){ ...; exit 1; }`,
    # `assert_contains`), so nothing here is a new invention.
    # `trap cleanup EXIT` is NOT inherited by a `( )` subshell (bash resets
    # caught traps there), so a failing arm cannot delete $TEST_DIR out from
    # under the arms that follow it; cleanup still runs exactly once, when the
    # suite itself exits.
    # `trap - EXIT` is belt-and-braces, not decoration. Bash resets traps in a
    # ( ) subshell, so cleanup should not fire here and the shared TEST_DIR
    # should survive -- verified on bash 3.2 (macOS), where the fixture does
    # survive every arm. CI runs bash 5 and this machine has no bash 5 to check
    # on, and "passes locally, dies on CI" has already cost this repo a red run
    # today. If a cleanup ever did fire here it would rm -rf the fixture out
    # from under every later arm, and the damage would look like flaky tests
    # rather than like this line. Clearing it explicitly costs nothing.
    if ( trap - EXIT; "$t" ); then
      :
    else
      failed_names+=("$t")
      echo "FAIL: $t (arm failed; the suite continues)" >&2
    fi
  done

  echo ""
  local nfailed=${#failed_names[@]}
  echo "doc-numbering results: $((total - nfailed))/$total arms passed, $nfailed failed."
  if [[ $nfailed -gt 0 ]]; then
    local f
    for f in "${failed_names[@]}"; do echo "  FAILED ARM: $f" >&2; done
    # Exit contract UNCHANGED at the caller boundary (tests/skills/test-framework.sh
    # run_test, .aai/scripts/aai-run-tests.sh): 0 = every arm passed, 42 = deps
    # skip (log_skip, raised from check_deps outside the loop), anything else =
    # failure. Only WHICH failures reach it changed: previously the first one
    # ended the run and the arms behind it were never counted.
    exit 1
  fi
  echo "All doc-numbering tests passed."
}

main "$@"

#!/usr/bin/env bash
#
# Test: aai-bootstrap skill
# Verifies the real bootstrap generator against an isolated project fixture.
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-bootstrap"
TEST_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
BOOTSTRAP_SCRIPT="$PROJECT_ROOT/.aai/scripts/aai-bootstrap.sh"
BOOTSTRAP_MODULE="$PROJECT_ROOT/.aai/scripts/aai-bootstrap.mjs"

cleanup() {
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then
    rm -rf "$TEST_DIR"
  fi
}
. "$SCRIPT_DIR/lib/suite-tmp.sh"
trap 'cleanup || true; suite_tmp_remove' EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

assert_file() {
  local path="$1"
  [[ -f "$path" ]] || log_fail "Missing file: $path"
}

assert_not_file() {
  local path="$1"
  [[ ! -f "$path" ]] || log_fail "Unexpected file exists: $path"
}

assert_contains() {
  local path="$1"
  local text="$2"
  grep -qF "$text" "$path" || log_fail "Expected '$text' in $path"
}

assert_not_contains() {
  local path="$1"
  local text="$2"
  if grep -qF "$text" "$path"; then
    log_fail "Did not expect '$text' in $path"
  fi
}

check_deps() {
  log_info "Checking dependencies..."
  command -v bash >/dev/null 2>&1 || log_skip "bash not found"
  [[ -f "$BOOTSTRAP_SCRIPT" ]] || log_fail "Bootstrap script not found: $BOOTSTRAP_SCRIPT"
  bash -n "$BOOTSTRAP_SCRIPT" || log_fail "Bootstrap script has syntax errors"
  log_pass "Dependencies checked"
}

setup_fixture() {
  log_info "Setting up isolated fixture..."
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-test-bootstrap-XXXXXX")"
  cd "$TEST_DIR"

  cat > package.json <<'JSON'
{
  "name": "bootstrap-fixture",
  "version": "1.0.0",
  "scripts": {
    "test": "jest",
    "test:e2e": "playwright test",
    "build": "vite build",
    "lint": "eslint ."
  },
  "devDependencies": {
    "@playwright/test": "^1.40.0",
    "eslint": "^8.0.0",
    "jest": "^29.0.0",
    "vite": "^5.0.0"
  }
}
JSON

  cat > jest.config.js <<'JS'
module.exports = {
  testEnvironment: "node"
};
JS

  cat > playwright.config.js <<'JS'
module.exports = {
  testDir: "./e2e",
  use: { baseURL: "http://localhost:3000" }
};
JS

  cat > vite.config.js <<'JS'
export default {};
JS

  cat > eslint.config.js <<'JS'
export default [];
JS

  cat > pyproject.toml <<'TOML'
[project]
name = "bootstrap-fixture"
version = "1.0.0"

[project.optional-dependencies]
dev = [
  "pydantic-monty",
  "ruff"
]

[tool.ruff]
line-length = 100
TOML

  mkdir -p app e2e docs/knowledge
  cat > app/login.ts <<'TS'
export function requireAuth() {
  return true;
}
TS

  cat > .env.e2e <<'ENV'
E2E_EMAIL=user@example.test
E2E_PASSWORD=not-real
ENV

  log_pass "Fixture created: $TEST_DIR"
}

test_dry_run_has_no_writes() {
  log_info "Test: dry-run previews without writing..."
  bash "$BOOTSTRAP_SCRIPT" "$TEST_DIR" --dry-run > "$TEST_DIR/dry-run.log"

  assert_contains "$TEST_DIR/dry-run.log" "Mode: dry-run"
  assert_contains "$TEST_DIR/dry-run.log" "/aai-test-unit ->"
  assert_contains "$TEST_DIR/dry-run.log" "powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 npm test"
  assert_contains "$TEST_DIR/dry-run.log" "bash .aai/scripts/aai-run-tests.sh npm test"
  assert_contains "$TEST_DIR/dry-run.log" "/aai-test-e2e ->"
  assert_contains "$TEST_DIR/dry-run.log" "powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 npm run test:e2e"
  assert_contains "$TEST_DIR/dry-run.log" "bash .aai/scripts/aai-run-tests.sh npm run test:e2e"
  assert_contains "$TEST_DIR/dry-run.log" "/aai-python-monty ->"
  assert_contains "$TEST_DIR/dry-run.log" "Authentication detected"
  assert_not_file "$TEST_DIR/.claude/skills/aai-test-unit/SKILL.md"

  log_pass "Dry-run did not write files"
}

test_generate_dynamic_skills() {
  log_info "Test: generates dynamic skills from real detection..."
  bash "$BOOTSTRAP_SCRIPT" "$TEST_DIR" > "$TEST_DIR/apply.log"

  local unit="$TEST_DIR/.claude/skills/aai-test-unit/SKILL.md"
  local e2e="$TEST_DIR/.claude/skills/aai-test-e2e/SKILL.md"
  local build="$TEST_DIR/.claude/skills/aai-build/SKILL.md"
  local lint="$TEST_DIR/.claude/skills/aai-lint/SKILL.md"
  local monty="$TEST_DIR/.claude/skills/aai-python-monty/SKILL.md"
  local marker="$TEST_DIR/.claude/skills/AAI_DYNAMIC_SKILLS.md"
  local codex="$TEST_DIR/.codex/skills.local/README.md"
  local gemini="$TEST_DIR/.gemini/skills.local/README.md"

  for path in "$unit" "$e2e" "$build" "$lint" "$monty" "$marker" "$codex" "$gemini"; do
    assert_file "$path"
  done

  assert_contains "$unit" "AAI-DYNAMIC-SKILL:START"
  assert_contains "$unit" "npm test"
  assert_contains "$unit" "powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 npm test"
  assert_contains "$unit" "bash .aai/scripts/aai-run-tests.sh npm test"
  assert_contains "$e2e" "npm run test:e2e"
  assert_contains "$e2e" "powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 npm run test:e2e"
  assert_contains "$e2e" "bash .aai/scripts/aai-run-tests.sh npm run test:e2e"
  assert_contains "$e2e" "Authentication detected"
  assert_contains "$e2e" "E2E_EMAIL"
  assert_contains "$e2e" "E2E_PASSWORD"
  assert_not_contains "$e2e" "user@example.test"
  assert_not_contains "$e2e" "not-real"
  assert_contains "$build" "npm run build"
  assert_contains "$lint" "npm run lint"
  assert_contains "$monty" "pydantic-monty available"
  assert_contains "$monty" "Monty Scratchpad Workflow"
  assert_contains "$monty" "final validation evidence"
  assert_contains "$monty" "Never expose shell execution"
  assert_contains "$marker" "Python"
  assert_contains "$marker" "aai-python-monty"
  assert_contains "$marker" "Playwright"
  assert_contains "$marker" "Jest"
  assert_contains "$marker" "Vite"
  assert_contains "$codex" ".claude/skills/aai-test-unit/SKILL.md"
  assert_contains "$codex" ".claude/skills/aai-python-monty/SKILL.md"
  assert_contains "$gemini" ".claude/skills/aai-build/SKILL.md"
  assert_contains "$TEST_DIR/.gitignore" ".claude/skills/.cache"
  assert_contains "$TEST_DIR/.gitignore" ".codex/skills.local/.cache"
  assert_contains "$TEST_DIR/.gitignore" ".gemini/skills.local/.cache"
  # AAI runtime sidecars seeded (gitignore-seed): committed STATE breaks the
  # per-dev single-writer model in a target project
  assert_contains "$TEST_DIR/.gitignore" "docs/ai/STATE.yaml"
  assert_contains "$TEST_DIR/.gitignore" "docs/ai/hitl-channel.json"
  assert_contains "$TEST_DIR/.gitignore" "docs/ai/briefs/**"
  assert_contains "$TEST_DIR/.gitignore" "AAI runtime sidecars (seeded by aai-bootstrap"

  log_pass "Dynamic skills generated from fixture"
}

test_gitignore_seed_idempotent_and_respectful() {
  log_info "Test: runtime-sidecar gitignore seed — idempotent re-run, pre-existing entries respected, dashboards NOT ignored (gitignore-seed)..."
  setup_fixture
  # pre-existing user entry for one of our patterns must not be duplicated
  # a COMMENT mentioning a path must not suppress its seed (bot review)
  printf 'node_modules/\ndocs/ai/STATE.yaml\n# see docs/ai/briefs/** for handoffs\n' > "$TEST_DIR/.gitignore"
  bash "$BOOTSTRAP_SCRIPT" "$TEST_DIR" > "$TEST_DIR/seed1.log"
  bash "$BOOTSTRAP_SCRIPT" "$TEST_DIR" --force > "$TEST_DIR/seed2.log"  # re-run = idempotency probe
  local n_state n_marker
  n_state="$(grep -cxF 'docs/ai/STATE.yaml' "$TEST_DIR/.gitignore")"
  [[ "$n_state" -eq 1 ]] || log_fail "gitignore-seed: docs/ai/STATE.yaml duplicated ($n_state occurrences)"
  n_marker="$(grep -cF 'AAI runtime sidecars' "$TEST_DIR/.gitignore")"
  [[ "$n_marker" -eq 1 ]] || log_fail "gitignore-seed: marker comment must appear exactly once ($n_marker)"
  grep -qF 'node_modules/' "$TEST_DIR/.gitignore" || log_fail "gitignore-seed: pre-existing user entries must survive"
  grep -qxF 'docs/ai/briefs/**' "$TEST_DIR/.gitignore" || log_fail "gitignore-seed: comment mention must not suppress the real briefs seed"
  grep -qF 'docs/ai/hitl-channel.json' "$TEST_DIR/.gitignore" || log_fail "gitignore-seed: missing patterns must still be added"
  grep -qxF 'docs/ai/locks/' "$TEST_DIR/.gitignore" || log_fail "gitignore-seed: locks pattern must be seeded"
  grep -qxF 'docs/ai/validation/**' "$TEST_DIR/.gitignore" || log_fail "gitignore-seed: validation runtime pattern must be seeded"
  grep -qxF '!docs/ai/validation/.gitkeep' "$TEST_DIR/.gitignore" || log_fail "gitignore-seed: negation lines must ride along (gitkeep stays tracked)"
  # committed artifacts must NOT be ignored
  if grep -qE 'factory-report|overview\.html|dashboard\.html' "$TEST_DIR/.gitignore"; then
    log_fail "gitignore-seed: dashboard/report artifacts are committed files and must NOT be seeded as ignored"
  fi
  log_pass "gitignore seed idempotent, respectful of user entries, dashboards stay tracked"
}

# --- TEST-017 (spec-aai-update-gitignore-drift-reconcile) ---------------------
# The runtime-sidecar reconcile moved out of ensure_gitignore() into a shared
# library, since sync-on-node run 6 only the Node one (lib/gitignore-block.mjs,
# used by aai-sync.mjs); the bash library is gone and the bootstrap module reads
# the runtime list itself. This pins the observable behaviour: a --force re-run still yields exactly one
# marker-prefix line with pre-existing entries surviving (Spec-AC-04,
# Spec-AC-05). This exact scenario (a --force re-run once every pattern is
# already present) is what caught a `set -e` regression during development:
# the extraction's early-return path silently aborted the whole script.
test_gitignore_seed_uses_shared_library() {
  log_info "TEST-017: bootstrap's gitignore reconcile is backed by the shared library; marker count 1 and pre-existing entries survive extraction..."
  [[ ! -e "$PROJECT_ROOT/.aai/scripts/lib/gitignore-block.sh" ]] || log_fail "TEST-017: the shipped bash library is still there"
  assert_contains "$BOOTSTRAP_MODULE" "RUNTIME_IGNORE.list"
  assert_not_contains "$BOOTSTRAP_MODULE" "gitignore-block.sh"

  local dir="$TEST_DIR/test-017-fixture"
  mkdir -p "$dir"
  printf 'node_modules/\ndocs/ai/STATE.yaml\n# see docs/ai/briefs/** for handoffs\n' > "$dir/.gitignore"
  bash "$BOOTSTRAP_SCRIPT" "$dir" >/dev/null 2>&1 || log_fail "TEST-017: bootstrap failed on the fixture"
  # re-run once every pattern is already present — the extraction's early-return arm.
  bash "$BOOTSTRAP_SCRIPT" "$dir" --force >/dev/null 2>&1 || log_fail "TEST-017: bootstrap --force re-run failed"

  local n_state n_marker
  n_state="$(grep -cxF 'docs/ai/STATE.yaml' "$dir/.gitignore")"
  [[ "$n_state" -eq 1 ]] || log_fail "TEST-017: docs/ai/STATE.yaml duplicated ($n_state occurrences) after extraction"
  n_marker="$(grep -cF 'AAI runtime sidecars' "$dir/.gitignore")"
  [[ "$n_marker" -eq 1 ]] || log_fail "TEST-017: marker comment count is $n_marker after extraction, expected 1"
  assert_contains "$dir/.gitignore" "node_modules/"

  log_pass "TEST-017 the module reads the runtime list itself; marker count 1 and pre-existing entries survive the extraction"
}

test_managed_skill_is_stable() {
  log_info "Test: managed skill can be regenerated without content churn..."
  local unit="$TEST_DIR/.claude/skills/aai-test-unit/SKILL.md"
  local monty="$TEST_DIR/.claude/skills/aai-python-monty/SKILL.md"
  local before_unit before_monty
  before_unit="$(cksum "$unit")"
  before_monty="$(cksum "$monty")"

  bash "$BOOTSTRAP_SCRIPT" "$TEST_DIR" > "$TEST_DIR/reapply.log"

  local after_unit after_monty
  after_unit="$(cksum "$unit")"
  after_monty="$(cksum "$monty")"
  [[ "$before_unit" == "$after_unit" ]] || log_fail "Managed unit skill changed unexpectedly on re-run"
  [[ "$before_monty" == "$after_monty" ]] || log_fail "Managed Monty skill changed unexpectedly on re-run"
  assert_contains "$TEST_DIR/reapply.log" "Unchanged files:"

  log_pass "Managed skill stayed stable"
}

test_no_overwrite_without_force() {
  log_info "Test: unmarked skill is protected from overwrite..."
  local unit="$TEST_DIR/.claude/skills/aai-test-unit/SKILL.md"
  cat > "$unit" <<'MD'
# custom unit skill

CUSTOM CONTENT - DO NOT OVERWRITE
MD

  if bash "$BOOTSTRAP_SCRIPT" "$TEST_DIR" > "$TEST_DIR/conflict.out" 2> "$TEST_DIR/conflict.err"; then
    log_fail "Bootstrap unexpectedly overwrote an unmarked skill"
  fi

  assert_contains "$TEST_DIR/conflict.err" "left unmarked files untouched"
  assert_contains "$TEST_DIR/conflict.out" "Not written (unmarked files kept):"
  assert_contains "$unit" "CUSTOM CONTENT - DO NOT OVERWRITE"

  log_pass "Unmarked skill was preserved"
}

test_force_is_explicit_overwrite() {
  log_info "Test: --force explicitly replaces an unmarked dynamic path..."
  local unit="$TEST_DIR/.claude/skills/aai-test-unit/SKILL.md"

  bash "$BOOTSTRAP_SCRIPT" "$TEST_DIR" --force > "$TEST_DIR/force.log"

  assert_contains "$TEST_DIR/force.log" "Force: true"
  assert_contains "$unit" "AAI-DYNAMIC-SKILL:START"
  assert_contains "$unit" "npm test"
  assert_not_contains "$unit" "CUSTOM CONTENT - DO NOT OVERWRITE"

  log_pass "--force replaced the unmarked skill"
}

# Spec-AC-04 (TEST-065 / spec-git-platform-detected-at-bootstrap): bootstrap
# records the git platform, relays the RECORDED / MISMATCH / AUTH lines and
# never aborts on them; SKILL_BOOTSTRAP names the record command for POSIX and
# PowerShell; the PowerShell form writes the same bytes as the bash run.
test_065_bootstrap_records_platform() {
  log_info "Test: bootstrap records the git platform (TEST-065)..."
  local root="$TEST_DIR/platform-fixtures" stubs repo repo2 dry cfg saved
  [[ -n "$TEST_DIR" && "$TEST_DIR" = /* ]] || log_fail "TEST-065: scratch root not absolute"
  # Assertions name TEST-065 so a failure is attributable (mutation-run reads the FAIL line).
  t65_file() { [[ -f "$1" ]] || log_fail "TEST-065: missing file $1"; }
  t65_has() { grep -qF "$2" "$1" || log_fail "TEST-065: expected '$2' in $1"; }
  stubs="$root/stubs"
  mkdir -p "$stubs"
  # az and gh are stubs that accept anything and answer ok (auth lines only).
  printf '#!/bin/sh\nexit 0\n' > "$stubs/az"
  printf '#!/bin/sh\nexit 0\n' > "$stubs/gh"
  chmod +x "$stubs/az" "$stubs/gh"

  repo="$root/azure"; repo2="$root/azure-ps"; dry="$root/azure-dry"
  local d
  for d in "$repo" "$repo2" "$dry"; do
    [[ -n "$d" && "$d" = /* ]] || log_fail "TEST-065: fixture path not absolute"
    mkdir -p "$d"
    git -C "$d" init -q
    git -C "$d" remote add origin "https://dev.azure.com/acme/Proj/_git/foo"
  done
  cfg="$repo/docs/ai/pr-config.yaml"

  # run 1: records azure, exit 0, prints RECORDED and AUTH
  PATH="$stubs:$PATH" bash "$BOOTSTRAP_SCRIPT" "$repo" > "$root/run1.log" 2>&1 || log_fail "TEST-065: bootstrap exit non-zero on first run: $(cat "$root/run1.log")"
  t65_file "$cfg"
  t65_has "$cfg" "platform: azure"
  t65_has "$root/run1.log" "RECORDED platform=azure"
  t65_has "$root/run1.log" "AUTH azure ok"
  saved="$root/pr-config.after-run1"
  cp "$cfg" "$saved"

  # run 2 after origin moved to github: exit 0, MISMATCH relayed, file byte-identical
  git -C "$repo" remote set-url origin "https://github.com/acme/foo.git"
  PATH="$stubs:$PATH" bash "$BOOTSTRAP_SCRIPT" "$repo" > "$root/run2.log" 2>&1 || log_fail "TEST-065: a MISMATCH aborted bootstrap: $(cat "$root/run2.log")"
  t65_has "$root/run2.log" "MISMATCH recorded=azure detected=github"
  cmp -s "$cfg" "$saved" || log_fail "TEST-065: MISMATCH run changed pr-config.yaml"

  # dry-run creates no pr-config.yaml
  PATH="$stubs:$PATH" bash "$BOOTSTRAP_SCRIPT" "$dry" --dry-run > "$root/dry.log" 2>&1 || log_fail "TEST-065: dry-run exit non-zero"
  [[ ! -f "$dry/docs/ai/pr-config.yaml" ]] || log_fail "TEST-065: dry-run created pr-config.yaml"
  t65_has "$root/dry.log" "WOULD-RECORD platform=azure"

  # SKILL_BOOTSTRAP names the command for POSIX and PowerShell
  local skill="$PROJECT_ROOT/.aai/SKILL_BOOTSTRAP.prompt.md"
  t65_has "$skill" 'POSIX: `node .aai/scripts/platform.mjs record`'
  t65_has "$skill" 'PowerShell: `node .aai/scripts/platform.mjs record`'

  # PowerShell form, fresh copy of the fixture: same bytes as the bash run
  if command -v pwsh >/dev/null 2>&1; then
    (
      cd "$repo2" || exit 1
      PATH="$stubs:$PATH" pwsh -NoProfile -Command "& node '$PROJECT_ROOT/.aai/scripts/platform.mjs' record --repo-root '$repo2'" > "$root/ps.log" 2>&1
    ) || log_fail "TEST-065: PowerShell form failed: $(cat "$root/ps.log")"
    cmp -s "$repo2/docs/ai/pr-config.yaml" "$saved" || log_fail "TEST-065: PowerShell form wrote different bytes than the bash run"
  else
    log_info "SKIP (logged): TEST-065 pwsh arm, pwsh not on PATH"
  fi
  log_pass "Bootstrap records the git platform (TEST-065)"
}

main() {
  echo "Testing: $TEST_NAME"
  echo "===================="

  if [[ $# -gt 0 ]]; then
    # Positional selector (mutation-run.mjs): fixture plus the one named test.
    case "$1" in TEST-065) set -- test_065_bootstrap_records_platform ;; esac
    declare -F "$1" >/dev/null || log_fail "Unknown selector: $1"
    check_deps
    setup_fixture
    "$1"
    echo "Selected test passed"
    return 0
  fi

  check_deps
  setup_fixture
  test_dry_run_has_no_writes
  test_generate_dynamic_skills
  test_gitignore_seed_idempotent_and_respectful
  test_gitignore_seed_uses_shared_library
  test_managed_skill_is_stable
  test_no_overwrite_without_force
  test_force_is_explicit_overwrite
  test_065_bootstrap_records_platform

  echo
  echo "All tests passed!"
}

main "$@"

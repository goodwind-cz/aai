#!/usr/bin/env bash
#
# Test: aai-worktree skill
# Tests git worktree management functionality
#
# Exit codes:
#   0  - All tests passed
#   1  - Tests failed
#   42 - Tests skipped (missing dependencies)

set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/pipe-safe.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Pipe-free payload assertions (spec-assertions-must-not-die-on-their-own-payload).
# shellcheck source=lib/assert-payload.sh
. "$SCRIPT_DIR/lib/assert-payload.sh"

# Test metadata
TEST_NAME="aai-worktree"
TEST_DIR=""
WORKTREE_DIR=""

# Cleanup function
cleanup() {
  # Clean up worktrees first
  if [[ -n "${TEST_DIR:-}" ]] && [[ -d "$TEST_DIR" ]]; then
    cd "$TEST_DIR" 2>/dev/null || true

    # Remove any worktrees
    git worktree list --porcelain 2>/dev/null | grep '^worktree ' | cut -d' ' -f2 | while read -r wt; do
      if [[ "$wt" != "$TEST_DIR" ]]; then
        git worktree remove "$wt" --force 2>/dev/null || true
      fi
    done
  fi

  # Clean up directories
  if [[ -n "${WORKTREE_DIR:-}" ]] && [[ -d "$WORKTREE_DIR" ]]; then
    rm -rf "$WORKTREE_DIR"
  fi

  if [[ -n "${TEST_DIR:-}" ]] && [[ -d "$TEST_DIR" ]]; then
    rm -rf "$TEST_DIR"
  fi
}
trap cleanup EXIT

# Logging
log_pass() { echo "✓ $*"; }
log_fail() { echo "✗ FAIL: $*" >&2; return 1; }
log_skip() { echo "⊘ $*"; exit 42; }
log_info() { echo "  $*"; }

# Check dependencies
check_deps() {
  log_info "Checking dependencies..."

  if ! command -v git &> /dev/null; then
    log_skip "git not found"
  fi

  # Check git version supports worktrees (2.5+)
  local git_version
  git_version=$(git --version | grep -oE '[0-9]+\.[0-9]+' | qhead -n1)
  local major minor
  major=$(echo "$git_version" | cut -d. -f1)
  minor=$(echo "$git_version" | cut -d. -f2)

  if [[ $major -lt 2 ]] || { [[ $major -eq 2 ]] && [[ $minor -lt 5 ]]; }; then
    log_skip "git version too old (need 2.5+, have $git_version)"
  fi

  log_pass "Dependencies checked"
}

# Setup test environment
setup_test_env() {
  log_info "Setting up test environment..."

  # Create temporary directory for main repo
  TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/aai-test-worktree-XXXXXX")
  cd "$TEST_DIR"

  # Initialize git repository
  git init -q
  git config user.email "test@example.com"
  git config user.name "Test User"

  # Create initial commit
  echo "# Test Project" > README.md
  git add README.md
  git commit -q -m "Initial commit"

  # Create main branch (ensure it exists)
  git branch -M main

  # Create docs/ai directory structure
  mkdir -p docs/ai
  cat > docs/ai/STATE.yaml <<'EOF'
project_status: active
current_focus: null
active_work_items: []
EOF
  git add docs/ai/STATE.yaml
  git commit -q -m "Add STATE.yaml"

  log_pass "Test environment created: $TEST_DIR"
}

# Test 1: Create worktree
test_create_worktree() {
  log_info "Test 1: Create worktree..."

  local task_name="feature-login"
  local branch_name="feature/login"
  local repo_name
  repo_name=$(basename "$TEST_DIR")
  WORKTREE_DIR="$TEST_DIR/../${repo_name}-${task_name}"

  # Create worktree
  git worktree add "$WORKTREE_DIR" -b "$branch_name" main

  # Verify worktree was created
  if [[ ! -d "$WORKTREE_DIR" ]]; then
    log_fail "Worktree directory not created: $WORKTREE_DIR"
  fi

  # Verify branch was created
  if ! git branch | qgrep -q "$branch_name"; then
    log_fail "Branch not created: $branch_name"
  fi

  # Verify worktree is listed (use realpath to handle symlinks/relative paths)
  local worktree_realpath
  worktree_realpath=$(realpath "$WORKTREE_DIR" 2>/dev/null || readlink -f "$WORKTREE_DIR")
  if ! git worktree list | qgrep -qF "$worktree_realpath"; then
    # Fallback: check if branch is in list
    if ! git worktree list | qgrep -q "$branch_name"; then
      log_fail "Worktree not listed"
    fi
  fi

  log_pass "Worktree created successfully"
}

# Test 2: Initialize AAI state in worktree
test_initialize_state() {
  log_info "Test 2: Initialize AAI state in worktree..."

  cd "$WORKTREE_DIR"

  # Initialize STATE.yaml for this worktree
  local task_name="feature-login"
  local branch_name="feature/login"

  cat > docs/ai/STATE.yaml <<EOF
task: $task_name
status: in_progress
branch: $branch_name
worktree_path: $WORKTREE_DIR
created_at: $(date -u +"%Y-%m-%dT%H:%M:%SZ")
parent_worktree: $TEST_DIR
EOF

  if [[ ! -f docs/ai/STATE.yaml ]]; then
    log_fail "STATE.yaml not created in worktree"
  fi

  if ! grep -q "task: $task_name" docs/ai/STATE.yaml; then
    log_fail "STATE.yaml missing task name"
  fi

  log_pass "AAI state initialized in worktree"
}

# Test 3: List worktrees
test_list_worktrees() {
  log_info "Test 3: List worktrees..."

  cd "$TEST_DIR"

  # List worktrees
  local worktree_list
  worktree_list=$(git worktree list --porcelain)

  # Should have 2 worktrees: main and feature
  local worktree_count
  worktree_count=$(echo "$worktree_list" | grep -c '^worktree ' || true)

  if [[ $worktree_count -ne 2 ]]; then
    log_fail "Expected 2 worktrees, found $worktree_count"
  fi

  # Check if our worktree is listed (check for branch name as it's more reliable)
  assert_payload_contains "$worktree_list" "feature/login" "Feature worktree not in list"

  log_pass "Worktree list verified"
}

# Test 4: Switch to worktree (simulate cd)
test_switch_worktree() {
  log_info "Test 4: Switch to worktree..."

  # Switch to worktree
  cd "$WORKTREE_DIR"

  # Verify we're on the correct branch
  local current_branch
  current_branch=$(git branch --show-current)

  if [[ "$current_branch" != "feature/login" ]]; then
    log_fail "Not on expected branch: $current_branch"
  fi

  # Verify STATE.yaml is different from main
  if ! grep -q "task: feature-login" docs/ai/STATE.yaml; then
    log_fail "STATE.yaml not specific to this worktree"
  fi

  log_pass "Successfully switched to worktree"
}

# Test 5: Make changes in worktree
test_worktree_isolation() {
  log_info "Test 5: Test worktree isolation..."

  cd "$WORKTREE_DIR"

  # Make changes in worktree
  echo "Login feature" > login.js
  git add login.js
  git commit -q -m "Add login feature"

  # Verify commit is in feature branch
  # Capture output first, then grep the variable — grepping a live
  # `git log --oneline` piped into `grep -q ...` under `set -o pipefail` lets grep's
  # early exit (on first match) send SIGPIPE to git log, which pipefail then
  # propagates as a false failure. Capturing avoids any producer ever
  # receiving SIGPIPE from this grep.
  local feature_log
  feature_log="$(git log --oneline)"
  if ! grep -q "Add login feature" <<<"$feature_log"; then
    log_fail "Commit not found in feature branch"
  fi

  # Switch back to main worktree
  cd "$TEST_DIR"

  # Verify file doesn't exist in main
  if [[ -f login.js ]]; then
    log_fail "File from feature branch leaked to main"
  fi

  # Verify commit is not in main (same captured-variable pattern as above)
  local main_log
  main_log="$(git log --oneline)"
  if grep -q "Add login feature" <<<"$main_log"; then
    log_fail "Commit from feature branch leaked to main"
  fi

  log_pass "Worktree isolation verified"
}

# Test 6: Update worktree registry
test_registry_update() {
  log_info "Test 6: Update worktree registry..."

  cd "$TEST_DIR"

  # Create registry file
  mkdir -p .git
  local timestamp
  timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)

  echo "{\"timestamp\":\"$timestamp\",\"action\":\"create\",\"task\":\"feature/login\",\"path\":\"$WORKTREE_DIR\",\"branch\":\"feature/login\"}" >> .git/worktrees-registry.jsonl

  if [[ ! -f .git/worktrees-registry.jsonl ]]; then
    log_fail "Registry file not created"
  fi

  if ! grep -q "feature/login" .git/worktrees-registry.jsonl; then
    log_fail "Registry missing worktree entry"
  fi

  log_pass "Worktree registry updated"
}

# Test 7: Cleanup worktree
test_cleanup_worktree() {
  log_info "Test 7: Cleanup worktree..."

  cd "$TEST_DIR"

  # Commit any uncommitted changes in worktree first
  cd "$WORKTREE_DIR"
  if [[ -n "$(git status --porcelain)" ]]; then
    git add -A
    git commit -q -m "Final changes before cleanup" || true
  fi
  cd "$TEST_DIR"

  # Archive STATE.yaml before cleanup
  mkdir -p docs/ai/archive/worktrees
  local archive_name="STATE-feature-login-$(date +%Y%m%d).yaml"
  cp "$WORKTREE_DIR/docs/ai/STATE.yaml" \
     "docs/ai/archive/worktrees/$archive_name"

  if [[ ! -f "docs/ai/archive/worktrees/$archive_name" ]]; then
    log_fail "STATE.yaml not archived"
  fi

  # Remove worktree
  git worktree remove "$WORKTREE_DIR"

  # Verify worktree was removed
  if [[ -d "$WORKTREE_DIR" ]]; then
    log_fail "Worktree directory still exists after removal"
  fi

  # Verify worktree is not listed (check by branch name)
  if git worktree list | qgrep -q "feature/login"; then
    log_fail "Worktree still listed after removal"
  fi

  # Update registry
  local timestamp
  timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  echo "{\"timestamp\":\"$timestamp\",\"action\":\"cleanup\",\"task\":\"feature/login\",\"path\":\"$WORKTREE_DIR\",\"merged\":false}" >> .git/worktrees-registry.jsonl

  log_pass "Worktree cleanup successful"
}

# Test 8: Verify cleanup
test_verify_cleanup() {
  log_info "Test 8: Verify cleanup..."

  cd "$TEST_DIR"

  # Should only have main worktree now
  local worktree_count
  worktree_count=$(git worktree list --porcelain | grep -c '^worktree ' || true)

  if [[ $worktree_count -ne 1 ]]; then
    log_fail "Expected 1 worktree after cleanup, found $worktree_count"
  fi

  # Verify archived STATE.yaml exists
  if ! compgen -G "docs/ai/archive/worktrees/STATE-feature-login-*.yaml" > /dev/null; then
    log_fail "Archived STATE.yaml not found"
  fi

  log_pass "Cleanup verified"
}

# spec-archive-ledger-check TEST-3757 (Spec-AC-07): the Cleanup Worktree step 2
# block archives STATE and writes the runs the main METRICS lacks. The block is
# extracted from the prompt and run with its placeholders filled.
test_3757_cleanup_block_writes_missing_runs() {
  log_info "TEST-3757: Cleanup Worktree step 2 block writes the archived copy's missing runs..."
  local root prompt base main wt block
  root="${SCRIPT_DIR%/tests/skills}"
  prompt="$root/.aai/SKILL_WORKTREE.prompt.md"
  base="$(mktemp -d "${TMPDIR:-/tmp}/aai-wt-cleanup.XXXXXX")"
  main="$base/main"; wt="$base/wt"
  mkdir -p "$main/docs/ai" "$wt/docs/ai"
  printf '%s\n' '{"date_utc":"2026-10-10","ref_id":"bar","title":"bar","agent_runs":[{"role":"Planning","model_id":"m","started_utc":"2026-10-10T10:00:00Z","ended_utc":"2026-10-10T10:05:00Z"}],"verdict":"PASS"}' > "$main/docs/ai/METRICS.jsonl"
  printf 'project_status: active\ncurrent_focus:\n  type: intake_issue\n  ref_id: bar\nmetrics:\n  work_items:\n    bar:\n      agent_runs:\n        - role: Planning\n          model_id: m\n          started_utc: 2026-10-10T10:00:00Z\n          ended_utc: 2026-10-10T10:05:00Z\n        - role: Validation\n          model_id: m\n          started_utc: 2026-10-11T10:00:00Z\n          ended_utc: 2026-10-11T10:30:00Z\n' > "$wt/docs/ai/STATE.yaml"
  block="$(awk '/^### Command: Cleanup Worktree/ { s = 1 } s && /^2\. \*\*Save Final State\*\*/ { b = 1; next } b && /^   ```bash/ { c = 1; next } c && /^   ```/ { exit } c { print }' "$prompt")"
  [[ -n "$block" ]] || { rm -rf "$base"; log_fail "FAIL TEST-3757: step 2 bash block not found in the Cleanup Worktree section"; }
  assert_payload_contains "$block" "--include-focus" || { rm -rf "$base"; log_fail "FAIL TEST-3757: the step 2 block does not name --include-focus"; }
  block="${block//\[worktree-path\]/$wt}"
  block="${block//\[task-name\]/bar}"
  block="${block//\[timestamp\]/20261111}"
  block="${block//node .aai\/scripts\//node $root/.aai/scripts/}"
  ( cd "$main" && bash -c "set -e; $block" ) > "$base/out.log" 2>&1 || { cat "$base/out.log" >&2; rm -rf "$base"; log_fail "FAIL TEST-3757: the step 2 block failed"; }
  [[ -f "$main/docs/ai/archive/worktrees/STATE-bar-20261111.yaml" ]] || { rm -rf "$base"; log_fail "FAIL TEST-3757: the STATE copy was not archived"; }
  local got
  got="$(node -e 'let n=0,p=0;for(const l of require("fs").readFileSync(process.argv[1],"utf8").split("\n")){if(!l.startsWith("{"))continue;const o=JSON.parse(l);for(const r of o.agent_runs||[]){if(r.role==="Validation")n++;if(r.role==="Planning")p++}}console.log(n+":"+p)' "$main/docs/ai/METRICS.jsonl")"
  rm -rf "$base"
  [[ "$got" == "1:1" ]] || log_fail "FAIL TEST-3757: want the missing Validation run once and the held Planning run once in METRICS, got $got"
  log_pass "TEST-3757: the cleanup block archives STATE and writes its missing runs"
}

# Main test execution
main() {
  echo "Testing: $TEST_NAME"
  echo "===================="

  check_deps
  # positional selector: run one test (mutation-run, TDD evidence)
  if [[ $# -ge 1 ]]; then setup_test_env; "$1"; echo ""; echo "All tests passed!"; exit 0; fi
  setup_test_env

  # Run tests
  test_create_worktree
  test_initialize_state
  test_list_worktrees
  test_switch_worktree
  test_worktree_isolation
  test_registry_update
  test_cleanup_worktree
  test_verify_cleanup
  test_3757_cleanup_block_writes_missing_runs

  echo ""
  echo "All tests passed!"
  exit 0
}

main "$@"

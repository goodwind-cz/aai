#!/usr/bin/env bash
#
# Test: aai-attribution — the AAI attribution on PR bodies, issue comments and
# commit messages, rendered by .aai/scripts/attribution.mjs from the project's
# `attribution:` key in docs/ai/project-config.yaml (spec-aai-attribution-footer).
# TEST-6620, 6622..6626, 6629..6631 here; TEST-6621 lives in
# test-aai-release.sh, TEST-6627/6628 in test-aai-release-notes.sh.
# Fixtures are scratch temp dirs; the one real commit goes into a scratch repo
# with its own identity. bash 3.2 compatible.
#
# Exit codes: 0 pass, 1 fail, 42 skip.

set -euo pipefail
export AAI_RESIDUE_IN_TEST=1 # no PR step record from a test, see lib/pr-timing.mjs

TEST_NAME="aai-attribution"
TEST_DIR=""
SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$PWD/$SCRIPT_DIR"
PROJECT_ROOT="${SCRIPT_DIR%/tests/skills}"
CLI="$PROJECT_ROOT/.aai/scripts/attribution.mjs"
LIB="$PROJECT_ROOT/.aai/scripts/lib/attribution.mjs"
PCLIB="$PROJECT_ROOT/.aai/scripts/lib/project-config.mjs"
DISPATCH="$PROJECT_ROOT/.aai/scripts/orchestration-dispatch.mjs"
HARNESS_FOOTER_EMOJI=$'\xf0\x9f\xa4\x96 Generated with [Claude Code](https://claude.com/claude-code)'

cleanup() {
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then rm -rf "${TEST_DIR:?}"; fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aai-attribution.XXXXXX")"
}

# need_cli <TEST-id> — the CLI is the thing under test; RED until it lands.
need_cli() {
  [[ -f "$CLI" && -f "$LIB" ]] || log_fail "$1: .aai/scripts/attribution.mjs or lib/attribution.mjs missing"
}

# mk <name> [config-text] — scratch project root; config written only when given.
mk() {
  local d="$TEST_DIR/$1"
  rm -rf "${d:?}"
  mkdir -p "$d/docs/ai"
  if [[ $# -ge 2 ]]; then printf '%s\n' "$2" > "$d/docs/ai/project-config.yaml"; fi
  printf '%s' "$d"
}

OUT=""; ERR=""; EC=0
# att <root> <harness> <args...> — harness markers scrubbed, AAI_HARNESS forced;
# ATT_MODEL_ENV (when non-empty) is passed as AAI_MODEL.
att() {
  local d="$1" h="$2"
  shift 2
  OUT="$TEST_DIR/out.txt"; ERR="$TEST_DIR/err.txt"; EC=0
  env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u CODEX_HOME -u CODEX_SANDBOX \
    -u CURSOR_TRACE_ID -u CURSOR_AGENT -u GEMINI_HOME -u AAI_HARNESS -u AAI_MODEL \
    "AAI_HARNESS=$h" ${ATT_MODEL_ENV:+"AAI_MODEL=$ATT_MODEL_ENV"} \
    node "$CLI" "$@" --root "$d" > "$OUT" 2> "$ERR" || EC=$?
}

# expect_out <TEST-id> <want> — stdout (without its trailing newline) equals want.
expect_out() {
  local got
  got="$(cat "$OUT")"
  [[ "$EC" == 0 ]] || log_fail "$1: exit $EC (stderr: $(cat "$ERR"))"
  [[ "$got" == "$2" ]] || log_fail "$1: stdout '$got', want '$2'"
}

last_line() { tail -n 1 "$1"; }

# --- TEST-6620 (Spec-AC-01) ---------------------------------------------------
test_6620_footer_default_and_omission() {
  need_cli TEST-6620
  local d b want
  d="$(mk t6620)"
  b="$TEST_DIR/t6620-body.md"
  printf '## Summary\nWhat and why.\n\n## Links\nCHANGE-0001\n\n%s\n' "$HARNESS_FOOTER_EMOJI" > "$b"
  want="Powered by AAI (claude-opus-5-5, Claude Code)"
  att "$d" claude footer --body-file "$b" --model claude-opus-5-5
  [[ "$EC" == 0 ]] || log_fail "TEST-6620: footer exit $EC: $(cat "$ERR")"
  [[ "$(last_line "$b")" == "$want" ]] || log_fail "TEST-6620: last line '$(last_line "$b")', want '$want'"
  [[ -z "$(tail -n 2 "$b" | sed -n 1p)" ]] || log_fail "TEST-6620: no blank line before the attribution line"
  cp "$b" "$b.first"
  att "$d" claude footer --body-file "$b" --model claude-opus-5-5
  cmp -s "$b" "$b.first" || log_fail "TEST-6620: second footer run changed the body"

  att "$d" claude line
  expect_out TEST-6620 "Powered by AAI (Claude Code)"
  att "$d" unknown line --model claude-opus-5-5
  expect_out TEST-6620 "Powered by AAI (claude-opus-5-5)"
  att "$d" unknown line
  expect_out TEST-6620 "Powered by AAI"
  ATT_MODEL_ENV=gpt-test att "$d" codex line
  expect_out TEST-6620 "Powered by AAI (gpt-test, Codex)"
  att "$d" claude line --model 'bad id!'
  expect_out TEST-6620 "Powered by AAI (Claude Code)"
  grep -q 'NOTE' "$ERR" || log_fail "TEST-6620: an invalid model id gave no NOTE"
  log_pass "TEST-6620: default line, omission matrix, AAI_MODEL fallback, idempotent footer"
}

# --- TEST-6622 (Spec-AC-02) ---------------------------------------------------
test_6622_issue_comment_same_line() {
  need_cli TEST-6622
  local d c line step6 hits
  d="$(mk t6622)"
  c="$TEST_DIR/t6622-comment.md"
  printf 'Fixed by https://github.com/acme/project/pull/12, merged.\n' > "$c"
  att "$d" claude line --model claude-opus-5-5
  line="$(cat "$OUT")"
  [[ -n "$line" ]] || log_fail "TEST-6622: line printed nothing"
  att "$d" claude footer --body-file "$c" --model claude-opus-5-5
  [[ "$(last_line "$c")" == "$line" ]] || log_fail "TEST-6622: comment ends '$(last_line "$c")', want '$line'"
  step6="$(awk '/^6\. WRITE-BACK CONTRACT/{on=1} on&&/^## /{on=0} on' "$PROJECT_ROOT/.aai/SKILL_ISSUES.prompt.md")"
  [[ "$step6" == *"attribution.mjs footer --body-file"* ]] || log_fail "TEST-6622: SKILL_ISSUES step 6 does not name attribution.mjs footer --body-file"
  hits="$(grep -rlE "'issue', *'(comment|close)'|gh issue (comment|close)" "$PROJECT_ROOT/.aai/scripts" || true)"
  hits="${hits//$PROJECT_ROOT\//}"
  [[ "$hits" == ".aai/scripts/aai-feedback-upsert.mjs" ]] || log_fail "TEST-6622: issue comment/close call sites: ${hits:-none}"
  log_pass "TEST-6622: issue comment gets the PR line; SKILL_ISSUES names the helper"
}

# --- TEST-6623 (Spec-AC-03) ---------------------------------------------------
test_6623_config_values() {
  need_cli TEST-6623
  local d b long200 long201
  d="$(mk t6623a 'attribution: "ACME ({model})"')"
  att "$d" claude line --model m
  expect_out TEST-6623 "Powered by ACME (m)"

  for v in 'attribution: none' "attribution: 'none'" 'attribution: "none"'; do
    d="$(mk t6623b "$v")"
    att "$d" claude line --model m;    expect_out TEST-6623 ""
    att "$d" claude trailer --model m; expect_out TEST-6623 ""
    b="$TEST_DIR/t6623-body.md"
    printf 'Body.\n\n%s\n' "$HARNESS_FOOTER_EMOJI" > "$b"
    att "$d" claude footer --body-file "$b" --model m
    [[ "$EC" == 0 ]] || log_fail "TEST-6623: footer under none exit $EC"
    if grep -q 'Powered' "$b"; then log_fail "TEST-6623: footer under '$v' added a line"; fi
    if grep -q 'Generated with' "$b"; then log_fail "TEST-6623: footer under '$v' kept the harness footer"; fi
  done

  d="$(mk t6623c '# only a comment')"
  att "$d" claude line --model m
  expect_out TEST-6623 "Powered by AAI (m, Claude Code)"

  long200="$(printf 'x%.0s' $(seq 1 200))"
  long201="${long200}x"
  d="$(mk t6623d "attribution: $long200")"
  att "$d" claude line
  expect_out TEST-6623 "Powered by $long200"

  for v in 'attribution: ""' "attribution: $long201" 'attribution: "ACME ({modle})"' $'attribution: A\nattribution: B' 'attribution: none # licensing'; do
    d="$(mk t6623e "$v")"
    att "$d" claude line --model m
    expect_out TEST-6623 ""
    grep -q 'NOTE' "$ERR" || log_fail "TEST-6623: invalid value '$v' gave no NOTE"
  done
  log_pass "TEST-6623: custom, none (three spellings), absent, 200/201 boundary, invalid values fail closed"
}

# --- TEST-6624 (Spec-AC-03, seam) --------------------------------------------
mk_dispatch_root() {
  local d
  d="$(mk "$1" "$2")"
  mkdir -p "$d/docs/specs" "$d/docs/issues" "$d/.aai/workflow" "$d/.aai/system"
  echo "# Workflow fixture" > "$d/.aai/workflow/WORKFLOW.md"
  echo "# Technology fixture" > "$d/docs/TECHNOLOGY.md"
  cp "$PROJECT_ROOT/.aai/system/MODEL_ROUTING.yaml" "$d/.aai/system/MODEL_ROUTING.yaml"
  cp "$PROJECT_ROOT/.aai/system/PRICING.yaml" "$d/.aai/system/PRICING.yaml"
  printf -- '---\nid: SPEC-0001\ntype: spec\nnumber: 1\nstatus: draft\nlinks:\n  pr: []\n---\n\n# Fixture spec\n\nSPEC-FROZEN: true\n\n## Test Plan\n' > "$d/docs/specs/SPEC-0001-fx.md"
  cat > "$d/docs/ai/STATE.yaml" <<'YAML'
project_status: active
current_focus:
  type: intake_change
  ref_id: CHANGE-0001
  primary_path: docs/issues/CHANGE-0001-fixture.md
active_work_items:
  - ref_id: CHANGE-0001
    status: in_progress
    phase: implementation
    primary_path: docs/issues/CHANGE-0001-fixture.md
    spec_path: docs/specs/SPEC-0001-fx.md
implementation_strategy:
  selected: tdd
  source: docs/specs/SPEC-0001-fx.md
  rationale: null
worktree:
  recommendation: optional
  user_decision: inline
  base_ref: main
  branch: null
  path: null
  inline_review_scope: null
  rationale: null
code_review:
  required: true
  status: not_run
  scope: null
  base_ref: main
  head_ref: null
  pr: null
  report_paths: []
  notes: null
last_validation:
  status: pass
  run_at_utc: 2026-07-01T00:00:00Z
  ref_id: CHANGE-0001
  evidence_paths: []
  notes: null
human_input:
  required: false
  question: null
locks:
  implementation: true
tdd_cycle:
  status: IDLE
  test_id: null
updated_at_utc: 2026-07-01T00:00:00Z
YAML
  printf '%s' "$d"
}

# cfg_status <root> — "<status> <attribution.state>" from loadProjectConfig.
cfg_status() {
  node --input-type=module -e '
import { pathToFileURL } from "node:url";
const m = await import(pathToFileURL(process.argv[1]).href);
const c = m.loadProjectConfig(process.argv[2]);
process.stdout.write(c.status + " " + (c.attribution ? c.attribution.state : "missing"));
' "$PCLIB" "$1"
}

test_6624_shared_config_seam() {
  need_cli TEST-6624
  local d ec=0
  d="$(mk_dispatch_root t6624a $'routing_override@claude:\n  Code Review: claude-sonnet-5-5\nattribution: "ACME ({harness})"')"
  env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u CODEX_HOME -u CODEX_SANDBOX -u CURSOR_TRACE_ID \
    -u CURSOR_AGENT -u GEMINI_HOME -u AAI_HARNESS -u AAI_ROLE -u CLAUDE_CODE_EFFORT_LEVEL AAI_HARNESS=claude \
    node "$DISPATCH" --state "$d/docs/ai/STATE.yaml" --root "$d" > "$TEST_DIR/t6624.json" 2> "$TEST_DIR/t6624.err" || ec=$?
  node -e '
const o = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
if (!(o.role === "Code Review" && o.model_override && o.model_override.model === "claude-sonnet-5-5")) {
  console.error("got: " + JSON.stringify(o).slice(0, 500)); process.exit(1);
}' "$TEST_DIR/t6624.json" || log_fail "TEST-6624: dispatch (exit $ec) lost the routing override next to an attribution key: $(cat "$TEST_DIR/t6624.err")"
  [[ "$(cfg_status "$d")" == "ok template" ]] || log_fail "TEST-6624: loadProjectConfig '$(cfg_status "$d")', want 'ok template'"
  att "$d" claude line
  expect_out TEST-6624 "Powered by ACME (Claude Code)"

  d="$(mk t6624b $'routing_override@claude:\n  Code Review: claude-sonnet-5-5\nattribution: "{x}"')"
  [[ "$(cfg_status "$d")" == "malformed invalid" ]] || log_fail "TEST-6624: invalid attribution gave '$(cfg_status "$d")', want 'malformed invalid'"
  att "$d" claude line
  expect_out TEST-6624 ""

  d="$(mk t6624c $'pricing:\n  bogus-model:\n    input_usd_per_m: abc\nattribution: none')"
  [[ "$(cfg_status "$d")" == "malformed none" ]] || log_fail "TEST-6624: pricing error next to none gave '$(cfg_status "$d")', want 'malformed none'"
  att "$d" claude line
  expect_out TEST-6624 ""
  log_pass "TEST-6624: routing override survives the key; invalid key is malformed; none survives an unrelated error"
}

# --- TEST-6625 (Spec-AC-04) ---------------------------------------------------
test_6625_harness_footer_removed_and_inventory() {
  need_cli TEST-6625
  local d dn b form files f excl
  d="$(mk t6625a)"
  dn="$(mk t6625b 'attribution: none')"
  b="$TEST_DIR/t6625-body.md"
  for form in "$HARNESS_FOOTER_EMOJI" 'Generated with [Claude Code](https://claude.com/claude-code)' 'Generated with Claude Code'; do
    printf 'Body.\n\n%s\n' "$form" > "$b"
    att "$d" claude footer --body-file "$b"
    if grep -q 'Generated with' "$b"; then log_fail "TEST-6625: default kept harness footer form '$form'"; fi
    [[ "$(last_line "$b")" == "Powered by AAI (Claude Code)" ]] || log_fail "TEST-6625: default body ends '$(last_line "$b")'"
    printf 'Body.\n\n%s\n' "$form" > "$b"
    att "$dn" claude footer --body-file "$b"
    if grep -q 'Generated with' "$b"; then log_fail "TEST-6625: none kept harness footer form '$form'"; fi
    [[ "$(cat "$b")" == "Body." ]] || log_fail "TEST-6625: none left '$(cat "$b")'"
  done

  files="$(grep -rl 'Generated with' "$PROJECT_ROOT/.aai" || true)"
  files="${files//$PROJECT_ROOT\//}"
  [[ "$files" == ".aai/scripts/lib/attribution.mjs" ]] || log_fail "TEST-6625: files under .aai containing 'Generated with': ${files:-none}"

  # platform.mjs pr-create/pr-edit (spec-azure-pr-description-over-limit D6) send the caller's body file as is;
  # the caller has already ended it with `attribution.mjs footer` (SKILL_PR step 5), so it composes no text itself.
  excl=" .aai/scripts/platform.mjs .aai/scripts/golden-flow.mjs .aai/scripts/release-dry-run.mjs .aai/scripts/migrate-state-to-local.mjs .aai/scripts/allocate-doc-number.mjs .aai/scripts/aai-feedback-upsert.mjs .aai/scripts/hitl-channel.mjs "
  files="$(grep -lE "'commit', *'-| commit -m|\.pr(Create|Edit)\(|'issue', *'(comment|close)'|gh issue (comment|close)" "$PROJECT_ROOT"/.aai/scripts/*.mjs "$PROJECT_ROOT"/.aai/scripts/lib/*.mjs || true)"
  files="${files//$PROJECT_ROOT\//}"
  [[ -n "$files" ]] || log_fail "TEST-6625: inventory grep found no call site at all"
  for f in $files; do
    [[ "$excl" == *" $f "* ]] && continue
    grep -q "attribution.mjs'" "$PROJECT_ROOT/$f" || log_fail "TEST-6625: $f composes a commit, PR or issue text without lib/attribution.mjs"
  done
  log_pass "TEST-6625: harness footer forms removed; no hard-coded footer; every call site routed or excluded"
}

# --- TEST-6626 (Spec-AC-05) ---------------------------------------------------
test_6626_commit_msg_trailer() {
  need_cli TEST-6626
  local d m parsed repo want
  d="$(mk t6626)"
  want="Powered-by: AAI (claude-opus-5-5, Claude Code)"
  m="$TEST_DIR/t6626-msg.txt"
  printf 'feat(x): subject\n\nBody line.\n\nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>\nClaude-Session: https://claude.ai/code/session_x\n' > "$m"
  att "$d" claude commit-msg --message-file "$m" --model claude-opus-5-5
  [[ "$EC" == 0 ]] || log_fail "TEST-6626: commit-msg exit $EC: $(cat "$ERR")"
  parsed="$(git interpret-trailers --parse < "$m")"
  [[ "$parsed" == "$want" ]] || log_fail "TEST-6626: parsed trailers '$parsed', want '$want'"
  if grep -q 'Claude-Session\|noreply@anthropic.com' "$m"; then log_fail "TEST-6626: a Claude trailer survived"; fi
  cp "$m" "$m.first"
  att "$d" claude commit-msg --message-file "$m" --model claude-opus-5-5
  cmp -s "$m" "$m.first" || log_fail "TEST-6626: second commit-msg run changed the message"

  printf 'feat(x): subject\n\nBody.\n\nCo-Authored-By: Jane Doe <jane@example.test>\nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>\n' > "$m"
  att "$d" claude commit-msg --message-file "$m" --model claude-opus-5-5
  parsed="$(git interpret-trailers --parse < "$m")"
  [[ "$parsed" == "Co-Authored-By: Jane Doe <jane@example.test>"$'\n'"$want" ]] || log_fail "TEST-6626: human co-author case parsed '$parsed'"

  # A folded trailer (continuation line) still joins the block (PR #666 Codex review).
  printf 'feat(x): subject\n\nBody.\n\nCo-Authored-By: Jane Doe\n <jane@example.test>\nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>\n' > "$m"
  att "$d" claude commit-msg --message-file "$m" --model claude-opus-5-5
  parsed="$(git interpret-trailers --parse < "$m")"
  [[ "$parsed" == "Co-Authored-By: Jane Doe <jane@example.test>"$'\n'"$want" ]] || log_fail "TEST-6626: folded co-author case parsed '$parsed'"

  printf 'fix: thing\n' > "$m"
  att "$d" claude commit-msg --message-file "$m" --model claude-opus-5-5
  [[ "$(cat "$m")" == "fix: thing"$'\n\n'"$want" ]] || log_fail "TEST-6626: subject-only message became '$(cat "$m")'"
  parsed="$(git interpret-trailers --parse < "$m")"
  [[ "$parsed" == "$want" ]] || log_fail "TEST-6626: subject-only parsed '$parsed'"

  repo="$TEST_DIR/t6626-repo"
  git init -q "$repo"
  git -C "$repo" config user.email fixture@example.test
  git -C "$repo" config user.name Fixture
  git -C "$repo" config commit.gpgsign false
  git -C "$repo" commit -q --allow-empty --no-verify -F "$m"
  parsed="$(git -C "$repo" log -1 --format='%(trailers:key=Powered-by)')"
  [[ "$parsed" == "$want"* ]] || log_fail "TEST-6626: real commit trailers '$parsed'"
  log_pass "TEST-6626: Claude trailers replaced by a parseable Powered-by trailer; human co-author kept; idempotent"
}

# --- TEST-6629 (Spec-AC-05, canon) -------------------------------------------
test_6629_canon_names_the_helper() {
  local agents pr step4 ship6
  agents="$(grep -i 'attribution' "$PROJECT_ROOT/.aai/AGENTS.md" || true)"
  [[ "$agents" == *"attribution.mjs"* ]] || log_fail "TEST-6629: AGENTS.md does not name attribution.mjs"
  [[ "$agents" == *"replaces"* && "$agents" == *"Co-Authored-By"* && "$agents" == *"Claude-Session"* ]] \
    || log_fail "TEST-6629: AGENTS.md attribution policy lacks replaces / Co-Authored-By / Claude-Session"
  pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md"
  step4="$(awk '/^4\. COMMIT/{on=1} /^4a\./{on=0} on' "$pr")"
  [[ "$step4" == *"attribution.mjs commit-msg"* ]] || log_fail "TEST-6629: SKILL_PR step 4 does not name attribution.mjs commit-msg"
  grep -q 'attribution.mjs footer --body-file' "$pr" || log_fail "TEST-6629: SKILL_PR does not name attribution.mjs footer --body-file"
  ship6="$(awk '/^6\. MERGE CHECKPOINT/{on=1} /^STRICT RULES/{on=0} on' "$PROJECT_ROOT/.aai/SKILL_SHIP.prompt.md")"
  [[ "$ship6" == *"attribution"* ]] || log_fail "TEST-6629: SKILL_SHIP step 6 does not keep the attribution line"
  log_pass "TEST-6629: AGENTS.md policy, SKILL_PR steps 4 and 5, SKILL_SHIP step 6 name the helper"
}

# --- TEST-6630 (Spec-AC-06) ---------------------------------------------------
test_6630_config_drives_trailer() {
  need_cli TEST-6630
  local d m args
  d="$(mk t6630a 'attribution: "ACME ({model})"')"
  att "$d" claude trailer --model m
  expect_out TEST-6630 "Powered-by: ACME (m)"
  m="$TEST_DIR/t6630-msg.txt"
  printf 'chore: x\n\nBody.\n' > "$m"
  att "$d" claude commit-msg --message-file "$m" --model m
  [[ "$(git interpret-trailers --parse < "$m")" == "Powered-by: ACME (m)" ]] || log_fail "TEST-6630: custom commit-msg gave '$(cat "$m")'"

  d="$(mk t6630b 'attribution: none')"
  att "$d" claude trailer --model m
  expect_out TEST-6630 ""
  printf 'chore: x\n\nBody.\n\nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>\nClaude-Session: https://claude.ai/code/session_x\n' > "$m"
  att "$d" claude commit-msg --message-file "$m" --model m
  [[ "$(cat "$m")" == "chore: x"$'\n\n'"Body." ]] || log_fail "TEST-6630: none commit-msg left '$(cat "$m")'"
  args="$(node --input-type=module -e '
import { pathToFileURL } from "node:url";
const m = await import(pathToFileURL(process.argv[1]).href);
process.stdout.write(JSON.stringify(m.resolveAttribution({ root: process.argv[2], env: { AAI_HARNESS: "claude" }, model: "m" }).commitArgs));
' "$LIB" "$d")"
  [[ "$args" == "[]" ]] || log_fail "TEST-6630: commitArgs under none is $args"
  log_pass "TEST-6630: the key changes the trailer and none removes it"
}

# --- TEST-6631 (Spec-AC-07) ---------------------------------------------------
test_6631_corpus_obligations() {
  local profiles core n
  profiles="$PROJECT_ROOT/.aai/system/PROFILES.yaml"
  core="$(awk '/^core:/{on=1;next} /^extended:/{on=0} on' "$profiles")"
  for f in .aai/scripts/attribution.mjs .aai/scripts/lib/attribution.mjs; do
    [[ "$core" == *"  - $f"* ]] || log_fail "TEST-6631: PROFILES.yaml core does not list $f"
  done
  grep -q '"[0-9-]* aai-attribution-footer ' "$PROJECT_ROOT/tests/skills/lib/prompt-diet-ledger.sh" \
    || log_fail "TEST-6631: diet ledger has no aai-attribution-footer entry"
  n="$(wc -l < "$PROJECT_ROOT/.aai/ORCHESTRATION.prompt.md" | tr -d ' ')"
  [[ "$n" -le 45 ]] || log_fail "TEST-6631: ORCHESTRATION.prompt.md has $n lines (ceiling 45)"
  log_pass "TEST-6631: PROFILES classification, diet ledger entry, ORCHESTRATION $n lines"
}

main() {
  check_deps
  test_6620_footer_default_and_omission
  test_6622_issue_comment_same_line
  test_6623_config_values
  test_6624_shared_config_seam
  test_6625_harness_footer_removed_and_inventory
  test_6626_commit_msg_trailer
  test_6629_canon_names_the_helper
  test_6630_config_drives_trailer
  test_6631_corpus_obligations
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then check_deps; "$1"; else main; fi
fi

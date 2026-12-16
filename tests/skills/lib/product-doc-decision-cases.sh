#!/usr/bin/env bash
# Sourced library (no shebang execution, no top-level side effects): the
# product-doc-on-every-path cases TEST-7900..7912 (CHANGE-0306 /
# spec-product-doc-on-every-path). Sourced by tests/skills/test-aai-product-docs.sh,
# which owns log_pass/log_fail/log_info, FAILED, TEST_DIR and PROJECT_ROOT.
# Helpers are prefixed pdd_ to avoid collisions with that suite. bash 3.2.
#
#   - TEST-7900 (Spec-AC-01): no docs/product change and no skip -> the check
#     and the close both refuse (exit 3), the close writes nothing.
#   - TEST-7901 (Spec-AC-02): a recorded skip passes and lands in the close event.
#   - TEST-7902 (Spec-AC-02): a product doc in the diff passes and lands in the
#     close event.
#   - TEST-7903 (Spec-AC-03): the check and the close give the same verdict.
#   - TEST-7904 (Spec-AC-03): SKILL_PR step 3c owns the product-doc step.
#   - TEST-7905 (Spec-AC-04): seeded fields, undecided WARN, legacy ungated.
#   - TEST-7906 (Spec-AC-05): product_docs.user_visible_paths FLAG + parser.
#   - TEST-7907 (Spec-AC-06): product coverage report and overview section.
#   - TEST-7908 (Spec-AC-07): delegated briefs carry the product-doc obligation.
#   - TEST-7909 (Spec-AC-03): the scope's own delivery commit decides; a noisy
#     merged checkout passes, a code-only delivery with an older doc refuses.
#   - TEST-7910 (Spec-AC-01): an uncommitted staged ride whose existing doc is
#     not updated refuses on the check and the close.
#   - TEST-7911 (Spec-AC-05): an uncommitted staged user-visible path is FLAGged.
#   - TEST-7912 (Spec-AC-01): a stray docs/product file never counts.
#   - TEST-7930 (spec-product-doc-check-scope-edges Spec-AC-01): a doc the
#     scope deletes never counts, even with a copy left on disk.
#   - TEST-7931 (spec-product-doc-check-scope-edges Spec-AC-02): a doc
#     committed earlier on the branch counts under a path-list STATE scope.

PDD_GREP=/usr/bin/grep
[[ -x "$PDD_GREP" ]] || PDD_GREP=grep

# pdd_ensure_base: build the shared base fixture once per run.
pdd_ensure_base() {
  [[ -d "$TEST_DIR/base/.git" ]] && return 0
  pdd_make_base || { echo "FAIL: TEST-79xx: base fixture setup failed" >&2; return 1; }
}


# pdd_make_base -> builds $TEST_DIR/base (the vendored AAI layer, one initial commit
# pushed to a bare origin whose HEAD names main, origin/HEAD set locally).
pdd_make_base() {
  local base="$TEST_DIR/base" remote="$TEST_DIR/origin.git"
  mkdir -p "$base/.aai" "$base/docs/issues" "$base/docs/specs" "$base/docs/ai" "$base/docs/product" || return 1
  cp -R "$PROJECT_ROOT/.aai/scripts" "$base/.aai/scripts" || return 1
  cp -R "$PROJECT_ROOT/.aai/templates" "$base/.aai/templates" || return 1
  : > "$base/docs/ai/EVENTS.jsonl"
  : > "$base/docs/product/.gitkeep"
  cat > "$base/docs/ai/docs-audit.yaml" <<'YAML'
legacy_until_date: 2020-01-01
stale_after_days: 90
scan_exclude: []
backlog_globs: []
close_gate: report-only
doc_number_guard: report-only
protected_paths_l3: []
YAML
  git init -q --bare "$remote" || return 1
  git -C "$remote" symbolic-ref HEAD refs/heads/main || return 1
  git init -q "$base" || return 1
  git -C "$base" symbolic-ref HEAD refs/heads/main || return 1
  git -C "$base" config user.email test@example.com || return 1
  git -C "$base" config user.name test || return 1
  git -C "$base" add -A || return 1
  git -C "$base" commit -q -m init || return 1
  git -C "$base" remote add origin "$remote" || return 1
  git -C "$base" push -q origin main || return 1
  git -C "$base" fetch -q origin || return 1
  git -C "$base" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main || return 1
  return 0
}

# pdd_write_intake <path> <id> <user_visible> <capability|-> — a change doc.
pdd_write_intake() {
  local path="$1" id="$2" uv="$3" cap="$4"
  {
    echo "---"
    echo "id: $id"
    echo "type: change"
    echo "status: implementing"
    [[ "$uv" == "-" ]] || echo "user_visible: $uv"
    [[ "$cap" == "-" ]] || echo "capability: $cap"
    echo "links:"
    echo "  pr: []"
    echo "  commits: []"
    echo "---"
    echo
    echo "# Change - fixture $id"
    echo
    echo "## Summary"
    echo "- fixture"
  } > "$path"
}

# pdd_write_spec <path> <id> <user_visible|-> <product_doc|-> — a spec doc whose AC
# table is already terminal so the close ceremony accepts it.
pdd_write_spec() {
  local path="$1" id="$2" uv="$3" pd="$4"
  {
    echo "---"
    echo "id: $id"
    echo "type: spec"
    echo "number: null"
    echo "status: implementing"
    echo "ceremony_level: 2"
    [[ "$uv" == "-" ]] || echo "user_visible: $uv"
    [[ "$pd" == "-" ]] || echo "product_doc: $pd"
    echo "links:"
    echo "  requirement: null"
    echo "  rfc: null"
    echo "  pr: []"
    echo "  commits: []"
    echo "---"
    echo
    echo "# SPEC - fixture $id"
    echo
    echo "SPEC-FROZEN: true"
    echo
    echo "## Acceptance Criteria Status"
    echo
    echo "| Spec-AC    | Description | Status | Evidence   | Review-By | Notes |"
    echo "|------------|-------------|--------|------------|-----------|-------|"
    echo "| Spec-AC-01 | fixture     | done   | commit-abc | -         | -     |"
    echo
    echo "## Test Plan"
    echo
    echo "| Test ID  | Spec-AC    | Type | File path | Description | Status |"
    echo "|----------|------------|------|-----------|-------------|--------|"
    echo "| TEST-001 | Spec-AC-01 | unit | n/a       | fixture     | green  |"
  } > "$path"
}

# pdd_write_product_doc <path> <capability> — a product doc with every section.
pdd_write_product_doc() {
  local path="$1" cap="$2"
  cat > "$path" <<EOF
---
id: $cap
type: product
capability: $cap
status: current
delivered_by:
  - seed-ref
spec: docs/specs/SPEC-9999-spec-$cap.md
updated: 2026-01-01
---

# Fixture feature $cap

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

- Request: docs/issues/CHANGE-0001-$cap.md
- Spec: docs/specs/SPEC-9999-spec-$cap.md
EOF
}

# pdd_fixture <name> <intake_uv> <spec_uv> <spec_product_doc> [with_doc]
# Copies the base, branches off main, writes the intake (id widget-board, doc
# CHANGE-0001) and spec (id widget-board-spec), adds a code file, commits all
# but the optional product doc, which is left STAGED (uncommitted, as SKILL_PR
# 3c stages it). Prints the fixture path.
pdd_fixture() {
  local name="$1" iuv="$2" suv="$3" spd="$4" withdoc="${5:-}"
  local dir="$TEST_DIR/$name"
  [[ -n "$dir" && "$dir" == /* ]] || return 1
  pdd_ensure_base || return 1
  cp -R "$TEST_DIR/base" "$dir" || return 1
  git -C "$dir" checkout -q -b feature || return 1
  pdd_write_intake "$dir/docs/issues/CHANGE-0001-widget-board.md" "widget-board" "$iuv" "widget-board" || return 1
  pdd_write_spec "$dir/docs/specs/SPEC-0001-widget-board.md" "widget-board-spec" "$suv" "$spd" || return 1
  mkdir -p "$dir/src" || return 1
  echo "export const widget = 1;" > "$dir/src/widget.js" || return 1
  git -C "$dir" add -A || return 1
  git -C "$dir" commit -q -m "feature" || return 1
  if [[ -n "$withdoc" ]]; then
    pdd_write_product_doc "$dir/docs/product/widget-board.md" "widget-board" || return 1
    git -C "$dir" add docs/product/widget-board.md || return 1
  fi
  echo "$dir"
}

pdd_new_fixture() {
  local out
  out=$(pdd_fixture "$@") || { log_fail "fixture setup failed: $*"; return 1; }
  echo "$out"
}

pdd_run_check() {
  local dir="$1" out="$2" err="$3"; shift 3
  local code=0
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/product-doc-check.mjs "$@" > "$out" 2> "$err" ) || code=$?
  echo "$code"
}

pdd_run_close() {
  local dir="$1" out="$2" err="$3"; shift 3
  local code=0
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/close-work-item.mjs "$@" > "$out" 2> "$err" ) || code=$?
  echo "$code"
}

PDD_CHECK_ARGS_REF="--ref widget-board --spec widget-board-spec --commit HEAD"
PDD_CLOSE_ARGS_REF="--ref widget-board --spec widget-board-spec --pr TBD --commit HEAD"

# pdd_closed_payload <events> <ref> <key> -> prints payload[key] of the last
# work_item_closed event for ref, or the literal ABSENT.
pdd_closed_payload() {
  node -e '
    const fs = require("fs");
    const [file, ref, key] = process.argv.slice(1);
    let found;
    for (const l of fs.readFileSync(file, "utf8").split("\n")) {
      if (!l) continue;
      let o; try { o = JSON.parse(l); } catch { continue; }
      if (o.event === "work_item_closed" && o.ref === ref) found = o;
    }
    const v = found && found.payload ? found.payload[key] : undefined;
    process.stdout.write(v === undefined ? "ABSENT" : String(v));
  ' "$1" "$2" "$3"
}

# --- TEST-7900 (Spec-AC-01) --------------------------------------------------

pdd_case_7900_refuse_without_doc_or_skip() {
  log_info "Test: user-visible, no docs/product change, no skip -> check and close refuse (TEST-7900)..."
  local dir; dir=$(pdd_new_fixture t7900 true true undecided) || return
  local intake="$dir/docs/issues/CHANGE-0001-widget-board.md" spec="$dir/docs/specs/SPEC-0001-widget-board.md"
  cp "$intake" "$TEST_DIR/t7900-intake.before"; cp "$spec" "$TEST_DIR/t7900-spec.before"
  cp "$dir/docs/ai/EVENTS.jsonl" "$TEST_DIR/t7900-events.before"

  local out="$TEST_DIR/t7900.check.out" err="$TEST_DIR/t7900.check.err" code
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  [[ "$code" == "3" ]] || log_fail "TEST-7900: check expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -q '^REFUSE ' "$out" || log_fail "TEST-7900: check printed no REFUSE line: $(cat "$out")"
  "$PDD_GREP" -qF 'widget-board' "$out" || log_fail "TEST-7900: REFUSE does not name the capability"
  "$PDD_GREP" -qF '.aai/templates/PRODUCT_TEMPLATE.md' "$out" || log_fail "TEST-7900: REFUSE does not name the template"

  local cout="$TEST_DIR/t7900.close.out" cerr="$TEST_DIR/t7900.close.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$cout" "$cerr" $PDD_CLOSE_ARGS_REF)
  [[ "$code" == "3" ]] || log_fail "TEST-7900: close expected exit 3, got $code: $(cat "$cerr")"
  "$PDD_GREP" -qF 'REFUSED (product-doc decision)' "$cerr" || log_fail "TEST-7900: close stderr lacks the decision refusal: $(cat "$cerr")"
  cmp -s "$intake" "$TEST_DIR/t7900-intake.before" || log_fail "TEST-7900: intake changed despite a pre-write refusal"
  cmp -s "$spec" "$TEST_DIR/t7900-spec.before" || log_fail "TEST-7900: spec changed despite a pre-write refusal"
  cmp -s "$dir/docs/ai/EVENTS.jsonl" "$TEST_DIR/t7900-events.before" || log_fail "TEST-7900: EVENTS changed despite a pre-write refusal"
  log_pass "No doc and no skip: check and close refuse (exit 3), nothing written (TEST-7900)"
}

# --- TEST-7901 (Spec-AC-02) --------------------------------------------------

pdd_case_7901_skip_passes_and_is_recorded() {
  log_info "Test: a recorded skip passes and lands in the close event (TEST-7901)..."
  local dir; dir=$(pdd_new_fixture t7901 true true "skip — internal refactor") || return
  local out="$TEST_DIR/t7901.out" err="$TEST_DIR/t7901.err" code
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7901: check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -q '^PASS ' "$out" || log_fail "TEST-7901: no PASS line: $(cat "$out")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7901: close expected exit 0, got $code: $(cat "$err")"
  local got; got=$(pdd_closed_payload "$dir/docs/ai/EVENTS.jsonl" widget-board product_doc_skip_reason)
  [[ "$got" == "internal refactor" ]] || log_fail "TEST-7901: product_doc_skip_reason is '$got', expected 'internal refactor'"

  # second arm: the colon separator
  local dir2; dir2=$(pdd_new_fixture t7901b true true "skip: internal refactor") || return
  code=$(pdd_run_check "$dir2" "$out" "$err" --ref widget-board --spec widget-board-spec --commit HEAD)
  [[ "$code" == "0" ]] || log_fail "TEST-7901: colon-separated skip expected exit 0, got $code: $(cat "$out")"

  # third arm: an empty skip reason is undecided, so a user-visible scope refuses
  local dir3; dir3=$(pdd_new_fixture t7901c true true "skip — ") || return
  code=$(pdd_run_check "$dir3" "$out" "$err" --ref widget-board --spec widget-board-spec --commit HEAD)
  [[ "$code" == "3" ]] || log_fail "TEST-7901: empty skip reason expected exit 3, got $code: $(cat "$out")"
  log_pass "Skip passes (both separators), is recorded in the event; empty reason refuses (TEST-7901)"
}

# --- TEST-7902 (Spec-AC-02) --------------------------------------------------

pdd_case_7902_doc_change_passes_and_is_recorded() {
  log_info "Test: a product doc in the diff passes and lands in the close event (TEST-7902)..."
  local dir; dir=$(pdd_new_fixture t7902 true true undecided with_doc) || return
  local out="$TEST_DIR/t7902.out" err="$TEST_DIR/t7902.err" code
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7902: check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7902: close expected exit 0, got $code: $(cat "$err")"
  local got; got=$(pdd_closed_payload "$dir/docs/ai/EVENTS.jsonl" widget-board product_doc_path)
  [[ "$got" == "docs/product/widget-board.md" ]] || log_fail "TEST-7902: product_doc_path is '$got'"
  got=$(pdd_closed_payload "$dir/docs/ai/EVENTS.jsonl" widget-board product_doc_skip_reason)
  [[ "$got" == "ABSENT" ]] || log_fail "TEST-7902: a documented close must not carry a skip reason, got '$got'"
  log_pass "A product doc in the diff passes and is recorded as product_doc_path (TEST-7902)"
}

# --- TEST-7903 (Spec-AC-03) --------------------------------------------------

pdd_case_7903_same_verdict_check_and_close() {
  log_info "Test: check and close give the same verdict in refuse, skip and documented states (TEST-7903)..."
  local state spd withdoc want ccode kcode
  for state in refuse skip documented; do
    spd=undecided; withdoc=""; want=0
    case "$state" in
      refuse) want=3 ;;
      skip) spd="skip — internal refactor" ;;
      documented) withdoc=with_doc ;;
    esac
    local dir; dir=$(pdd_new_fixture "t7903-$state" true true "$spd" $withdoc) || return
    local cout="$TEST_DIR/t7903-$state.check.out" cerr="$TEST_DIR/t7903-$state.check.err"
    local kout="$TEST_DIR/t7903-$state.close.out" kerr="$TEST_DIR/t7903-$state.close.err"
    # shellcheck disable=SC2086
    ccode=$(pdd_run_check "$dir" "$cout" "$cerr" $PDD_CHECK_ARGS_REF)
    if [[ "$state" == "refuse" ]]; then
      # --dry-run never refuses and reports the verdict in its JSON
      local dout="$TEST_DIR/t7903-dry.out" derr="$TEST_DIR/t7903-dry.err" dcode
      dcode=$(pdd_run_close "$dir" "$dout" "$derr" --ref widget-board --spec widget-board-spec --pr TBD --commit HEAD --dry-run)
      [[ "$dcode" == "0" ]] || log_fail "TEST-7903: dry-run in the refuse state expected exit 0, got $dcode: $(cat "$derr")"
      local v; v=$(node -e 'const j=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); process.stdout.write(String(j.productDocDecision && j.productDocDecision.verdict))' "$dout" 2>/dev/null)
      [[ "$v" == "refuse" ]] || log_fail "TEST-7903: dry-run productDocDecision.verdict is '$v', expected refuse"
    fi
    # shellcheck disable=SC2086
    kcode=$(pdd_run_close "$dir" "$kout" "$kerr" $PDD_CLOSE_ARGS_REF)
    [[ "$ccode" == "$want" ]] || log_fail "TEST-7903[$state]: check exit $ccode, expected $want"
    [[ "$kcode" == "$want" ]] || log_fail "TEST-7903[$state]: close exit $kcode, expected $want"
    if [[ "$state" == "refuse" ]]; then
      local ctext ktext
      ctext=$("$PDD_GREP" '^REFUSE ' "$cout" | head -1 | sed 's/^REFUSE //')
      ktext=$("$PDD_GREP" 'REFUSED (product-doc decision)' "$kerr" | head -1 | sed 's/^.*REFUSED (product-doc decision) — //')
      [[ -n "$ctext" && "$ctext" == "$ktext" ]] || log_fail "TEST-7903: refusal texts differ: check='$ctext' close='$ktext'"
    fi
  done
  log_pass "Check and close agree in all three states, same refusal text (TEST-7903)"
}

# --- TEST-7905 (Spec-AC-04) --------------------------------------------------

pdd_case_7905_undecided_reported_legacy_ungated() {
  log_info "Test: seeds, undecided WARN, legacy ungated (TEST-7905)..."
  local t
  for t in CHANGE ISSUE REQUIREMENT TECHDEBT SPEC; do
    "$PDD_GREP" -q '^user_visible: undecided$' "$PROJECT_ROOT/.aai/templates/${t}_TEMPLATE.md" \
      || log_fail "TEST-7905: ${t}_TEMPLATE.md does not seed user_visible: undecided"
  done
  "$PDD_GREP" -q '^product_doc: undecided$' "$PROJECT_ROOT/.aai/templates/SPEC_TEMPLATE.md" \
    || log_fail "TEST-7905: SPEC_TEMPLATE.md does not seed product_doc: undecided"
  for t in INTAKE_COMMON.md PLANNING.prompt.md; do
    "$PDD_GREP" -qF 'user_visible' "$PROJECT_ROOT/.aai/$t" || log_fail "TEST-7905: $t does not name user_visible"
    "$PDD_GREP" -qF 'product_doc' "$PROJECT_ROOT/.aai/$t" || log_fail "TEST-7905: $t does not name product_doc"
  done

  # undecided: one WARN, exit 0 on both entrypoints
  local dir; dir=$(pdd_new_fixture t7905u undecided - -) || return
  local out="$TEST_DIR/t7905u.out" err="$TEST_DIR/t7905u.err" code n
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7905: undecided check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  n=$("$PDD_GREP" -c '^WARN product-doc decision missing' "$out")
  [[ "$n" == "1" ]] || log_fail "TEST-7905: expected exactly one WARN product-doc decision missing, got $n: $(cat "$out")"
  "$PDD_GREP" -q '^REFUSE ' "$out" && log_fail "TEST-7905: undecided must not refuse"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7905: undecided close expected exit 0, got $code: $(cat "$err")"
  "$PDD_GREP" -qF 'WARNING (product-doc decision) — product-doc decision missing' "$err" \
    || log_fail "TEST-7905: close stderr lacks the decision-missing warning: $(cat "$err")"

  # legacy: neither doc has a user_visible key -> no finding, no event field
  local ldir; ldir=$(pdd_new_fixture t7905l - - -) || return
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$ldir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7905: legacy check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -qE '^(WARN|REFUSE|FLAG) ' "$out" && log_fail "TEST-7905: legacy check printed a finding: $(cat "$out")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$ldir" "$out" "$err" $PDD_CLOSE_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7905: legacy close expected exit 0, got $code: $(cat "$err")"
  "$PDD_GREP" -qF 'product-doc decision' "$err" && log_fail "TEST-7905: legacy close printed a decision line: $(cat "$err")"
  local got
  for got in product_doc_path product_doc_skip_reason; do
    [[ "$(pdd_closed_payload "$ldir/docs/ai/EVENTS.jsonl" widget-board "$got")" == "ABSENT" ]] \
      || log_fail "TEST-7905: legacy close event carries $got"
  done
  log_pass "Seeds present; undecided warns once and exits 0; legacy is ungated (TEST-7905)"
}

# --- TEST-7906 (Spec-AC-05) --------------------------------------------------

# pdd_cfg_value <dir> -> prints "<status>|<globs joined by ,>" from loadProjectConfig.
pdd_cfg_value() {
  ( cd "$1" && node --input-type=module -e '
    import { loadProjectConfig, parseProjectConfig } from "./.aai/scripts/lib/project-config.mjs";
    const c = loadProjectConfig(process.cwd());
    const list = c.productDocs ? c.productDocs.userVisiblePaths : "NOFIELD";
    process.stdout.write(c.status + "|" + (Array.isArray(list) ? list.join(",") : list));
  ' 2>&1 )
}

pdd_case_7906_user_visible_paths_flag() {
  log_info "Test: product_docs.user_visible_paths FLAG and parser (TEST-7906)..."
  local out="$TEST_DIR/t7906.out" err="$TEST_DIR/t7906.err" code n
  local cfg_block=$'product_docs:\n  user_visible_paths:\n    - src/ui/**\n    - docs/public/*.md\n'
  local cfg_inline=$'product_docs:\n  user_visible_paths: [src/ui/**, docs/public/*.md]\n'

  # Block list: a change under src/ui on a user_visible: false item -> one FLAG.
  local dir; dir=$(pdd_new_fixture t7906b false false -) || return
  mkdir -p "$dir/src/ui/board" "$dir/docs/ai" || return
  echo "export const view = 1;" > "$dir/src/ui/board/view.js"
  printf '%s' "$cfg_block" > "$dir/docs/ai/project-config.yaml"
  git -C "$dir" add -A && git -C "$dir" commit -q -m ui || { log_fail "TEST-7906: fixture commit failed"; return; }
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7906: block-list check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  n=$("$PDD_GREP" -c '^FLAG ' "$out")
  [[ "$n" == "1" ]] || log_fail "TEST-7906: expected one FLAG line, got $n: $(cat "$out")"
  "$PDD_GREP" -qF 'src/ui/board/view.js' "$out" || log_fail "TEST-7906: FLAG does not name src/ui/board/view.js"
  "$PDD_GREP" -qF 'docs/public' "$out" && log_fail "TEST-7906: FLAG names an unchanged path"
  [[ "$(pdd_cfg_value "$dir")" == "ok|src/ui/**,docs/public/*.md" ]] || log_fail "TEST-7906: block list parsed as '$(pdd_cfg_value "$dir")'"
  # the close prints the FLAG as a warning and keeps its exit code
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7906: close with a FLAG expected exit 0, got $code: $(cat "$err")"
  "$PDD_GREP" -qF 'WARNING (product-doc decision) — user-visible path(s) changed' "$err" || log_fail "TEST-7906: close stderr lacks the FLAG: $(cat "$err")"

  # Inline list: same FLAG.
  printf '%s' "$cfg_inline" > "$dir/docs/ai/project-config.yaml"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  n=$("$PDD_GREP" -c '^FLAG .*src/ui/board/view.js' "$out")
  [[ "$code" == "0" && "$n" == "1" ]] || log_fail "TEST-7906: inline list expected exit 0 and one FLAG, got $code/$n: $(cat "$out")"
  [[ "$(pdd_cfg_value "$dir")" == "ok|src/ui/**,docs/public/*.md" ]] || log_fail "TEST-7906: inline list parsed as '$(pdd_cfg_value "$dir")'"

  # No config: no FLAG, empty list.
  rm -f "${dir:?}/docs/ai/project-config.yaml"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7906: no-config check expected exit 0, got $code"
  "$PDD_GREP" -q '^FLAG ' "$out" && log_fail "TEST-7906: a FLAG without any configured list: $(cat "$out")"
  [[ "$(pdd_cfg_value "$dir")" == "absent|" ]] || log_fail "TEST-7906: absent config parsed as '$(pdd_cfg_value "$dir")'"

  # Unknown product_docs key: config malformed, no FLAG, a NOTE, exit 0.
  printf 'product_docs:\n  bogus_key: [src/ui/**]\n' > "$dir/docs/ai/project-config.yaml"
  [[ "$(pdd_cfg_value "$dir")" == "malformed|" ]] || log_fail "TEST-7906: unknown key parsed as '$(pdd_cfg_value "$dir")'"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7906: malformed-config check expected exit 0, got $code: $(cat "$err")"
  "$PDD_GREP" -q '^FLAG ' "$out" && log_fail "TEST-7906: a FLAG from a malformed config"
  "$PDD_GREP" -q '^NOTE .*malformed' "$out" || log_fail "TEST-7906: malformed config gave no NOTE: $(cat "$out")"
  # a malformed row (not a list) is also a config error
  printf 'product_docs:\n  user_visible_paths: src/ui/**\n' > "$dir/docs/ai/project-config.yaml"
  [[ "$(pdd_cfg_value "$dir")" == "malformed|" ]] || log_fail "TEST-7906: scalar row parsed as '$(pdd_cfg_value "$dir")'"

  # Negative control: the same diff on a user_visible: true item with a product doc -> no FLAG.
  local ydir; ydir=$(pdd_new_fixture t7906y true true "docs/product/widget-board.md") || return
  mkdir -p "$ydir/src/ui/board" || return
  echo "export const view = 1;" > "$ydir/src/ui/board/view.js"
  printf '%s' "$cfg_block" > "$ydir/docs/ai/project-config.yaml"
  pdd_write_product_doc "$ydir/docs/product/widget-board.md" "widget-board" || return
  git -C "$ydir" add -A && git -C "$ydir" commit -q -m ui || { log_fail "TEST-7906: fixture commit failed"; return; }
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$ydir" "$out" "$err" $PDD_CHECK_ARGS_REF)
  [[ "$code" == "0" ]] || log_fail "TEST-7906: user-visible check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -q '^FLAG ' "$out" && log_fail "TEST-7906: a FLAG on a user_visible: true item: $(cat "$out")"
  log_pass "Block and inline lists FLAG a matching path; no list, user-visible and malformed give none (TEST-7906)"
}

# --- TEST-7907 (Spec-AC-06) --------------------------------------------------

pdd_case_7907_coverage_report_and_overview() {
  log_info "Test: product coverage report and overview section (TEST-7907)..."
  local dir="$TEST_DIR/t7907"
  [[ -n "$dir" && "$dir" == /* ]] || return
  pdd_ensure_base || { log_fail "TEST-7907: base fixture setup failed"; return; }
  cp -R "$TEST_DIR/base" "$dir" || { log_fail "TEST-7907: fixture copy failed"; return; }
  local id n=0
  for id in alpha beta gamma delta; do
    n=$((n + 1))
    local uv=true; [[ "$id" == "delta" ]] && uv=false
    pdd_write_intake "$dir/docs/issues/CHANGE-000$n-$id.md" "$id" "$uv" "$id" || return
    sed 's/^status: implementing$/status: done/' "$dir/docs/issues/CHANGE-000$n-$id.md" > "$dir/docs/issues/.tmp" \
      && mv "$dir/docs/issues/.tmp" "$dir/docs/issues/CHANGE-000$n-$id.md"
  done
  pdd_write_product_doc "$dir/docs/product/alpha.md" alpha || return
  printf '%s\n' '{"v":1,"ts":"2026-12-01T00:00:00Z","actor":"t","event":"work_item_closed","ref":"alpha","payload":{"product_doc_path":"docs/product/alpha.md"}}' \
    '{"v":1,"ts":"2026-12-01T00:00:01Z","actor":"t","event":"work_item_closed","ref":"beta","payload":{"product_doc_skip_reason":"internal refactor"}}' \
    '{"v":1,"ts":"2026-12-01T00:00:02Z","actor":"t","event":"work_item_closed","ref":"spec-eps","payload":{"product_doc_skip_reason":"spec-only internal"}}' \
    > "$dir/docs/ai/EVENTS.jsonl"
  # a done user_visible spec (no capability) is a spec, not a capability: it must not become a row
  mkdir -p "$dir/docs/specs"
  printf -- '---\nid: spec-alpha\ntype: spec\nnumber: 1\nstatus: done\nuser_visible: true\nlinks:\n  requirement: alpha\n---\n\n# Spec: alpha\n' > "$dir/docs/specs/SPEC-0001-spec-alpha.md"
  # a spec closed as the PRIMARY doc (its own close event carries a skip reason) IS a capability row
  printf -- '---\nid: spec-eps\ntype: spec\nnumber: 2\nstatus: done\nuser_visible: true\ncapability: epsilon\n---\n\n# Spec: epsilon\n' > "$dir/docs/specs/SPEC-0002-spec-eps.md"
  git -C "$dir" add -A && git -C "$dir" commit -q -m cov || { log_fail "TEST-7907: fixture commit failed"; return; }

  local out="$TEST_DIR/t7907.out" err="$TEST_DIR/t7907.err" code=0
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/docs-audit.mjs --product-coverage > "$out" 2> "$err" ) || code=$?
  [[ "$code" == "0" ]] || log_fail "TEST-7907: --product-coverage expected exit 0, got $code: $(cat "$err")"
  "$PDD_GREP" -qF '| Capability | Status | Product doc or reason | Delivered by |' "$out" || log_fail "TEST-7907: no table header: $(cat "$out")"
  "$PDD_GREP" -E '^\| alpha \| documented \| docs/product/alpha\.md \|' "$out" >/dev/null || log_fail "TEST-7907: alpha is not documented: $(cat "$out")"
  "$PDD_GREP" -E '^\| beta \| skipped \| internal refactor \|' "$out" >/dev/null || log_fail "TEST-7907: beta is not skipped with its reason: $(cat "$out")"
  "$PDD_GREP" -E '^\| gamma \| missing \|' "$out" >/dev/null || log_fail "TEST-7907: gamma is not missing: $(cat "$out")"
  "$PDD_GREP" -qF 'delta' "$out" && log_fail "TEST-7907: a user_visible: false item is listed"
  "$PDD_GREP" -qF 'spec-alpha' "$out" && log_fail "TEST-7907: a spec doc is listed as its own capability row"
  "$PDD_GREP" -E '^\| epsilon \| skipped \| spec-only internal \|' "$out" >/dev/null || log_fail "TEST-7907: a spec closed as the primary doc is not a skipped capability row: $(cat "$out")"
  "$PDD_GREP" -qxF 'product coverage: 4 capabilities, 1 documented, 2 skipped, 1 missing' "$out" \
    || log_fail "TEST-7907: summary line wrong: $(cat "$out")"

  code=0
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/generate-overview.mjs > "$out" 2> "$err" ) || code=$?
  [[ "$code" == "0" ]] || log_fail "TEST-7907: generate-overview expected exit 0, got $code: $(cat "$err")"
  local rows
  rows=$(node -e '
    const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const r = j.productCoverage || [];
    process.stdout.write(r.map((x) => x.capability + ":" + x.status).sort().join(","));
  ' "$dir/docs/ai/overview-data.json")
  [[ "$rows" == "alpha:documented,beta:skipped,epsilon:skipped,gamma:missing" ]] || log_fail "TEST-7907: productCoverage rows are '$rows'"
  "$PDD_GREP" -qF 'Product doc coverage' "$dir/docs/ai/overview.html" || log_fail "TEST-7907: overview.html has no Product doc coverage section"
  "$PDD_GREP" -qF 'gamma' "$dir/docs/ai/overview.html" || log_fail "TEST-7907: overview.html does not name gamma"

  # empty state: no user-visible items at all -> zero summary and an empty-state line
  local edir="$TEST_DIR/t7907e"
  cp -R "$TEST_DIR/base" "$edir" || { log_fail "TEST-7907: empty fixture copy failed"; return; }
  code=0
  ( cd "$edir" && env -u AAI_ROLE node .aai/scripts/docs-audit.mjs --product-coverage > "$out" 2> "$err" ) || code=$?
  [[ "$code" == "0" ]] || log_fail "TEST-7907: empty --product-coverage expected exit 0, got $code: $(cat "$err")"
  "$PDD_GREP" -qxF 'product coverage: 0 capabilities, 0 documented, 0 skipped, 0 missing' "$out" || log_fail "TEST-7907: empty summary wrong: $(cat "$out")"
  ( cd "$edir" && env -u AAI_ROLE node .aai/scripts/generate-overview.mjs > "$out" 2> "$err" ) || log_fail "TEST-7907: empty generate-overview failed: $(cat "$err")"
  "$PDD_GREP" -qF 'Product doc coverage' "$edir/docs/ai/overview.html" || log_fail "TEST-7907: empty overview lacks the section"
  "$PDD_GREP" -qF 'No delivered user-visible work' "$edir/docs/ai/overview.html" || log_fail "TEST-7907: empty overview lacks the empty-state line"
  log_pass "Coverage lists documented, skipped and missing with matching counts; overview carries the section (TEST-7907)"
}

# --- TEST-7904 (Spec-AC-03, prompt part) ------------------------------------

pdd_case_7904_prompts_share_one_step() {
  log_info "Test: SKILL_PR owns the product-doc step, SKILL_SHIP points to it (TEST-7904)..."
  local pr=".aai/SKILL_PR.prompt.md" ship=".aai/SKILL_SHIP.prompt.md"
  local l3b l3c l4c step ship4
  l3b=$("$PDD_GREP" -n '^3b\. RELEASE NOTES' "$pr" | head -n 1 | cut -d: -f1)
  l3c=$("$PDD_GREP" -n '^3c\. PRODUCT DOCS' "$pr" | head -n 1 | cut -d: -f1)
  l4c=$("$PDD_GREP" -n '^4c\. CLOSE BEFORE PUSH' "$pr" | head -n 1 | cut -d: -f1)
  if [[ -z "$l3c" ]]; then
    log_fail "TEST-7904: $pr has no '3c. PRODUCT DOCS' step"
  elif [[ -z "$l3b" || -z "$l4c" || "$l3c" -le "$l3b" || "$l3c" -ge "$l4c" ]]; then
    log_fail "TEST-7904: step 3c is not between 3b ($l3b) and 4c ($l4c): $l3c"
  else
    step=$(sed -n "${l3c},$((l4c - 1))p" "$pr")
    printf '%s\n' "$step" | "$PDD_GREP" -qF 'PRODUCT_TEMPLATE.md' || log_fail "TEST-7904: step 3c does not name PRODUCT_TEMPLATE.md"
    printf '%s\n' "$step" | "$PDD_GREP" -qF 'node .aai/scripts/product-doc-check.mjs' || log_fail "TEST-7904: step 3c does not run node .aai/scripts/product-doc-check.mjs"
  fi
  ship4=$(awk '/^4\. PRODUCT DOCS/{f=1} /^5\. OPEN THE PULL REQUEST/{f=0} f' "$ship")
  [[ -n "$ship4" ]] || log_fail "TEST-7904: $ship has no step 4 PRODUCT DOCS"
  printf '%s\n' "$ship4" | "$PDD_GREP" -qF 'SKILL_PR' || log_fail "TEST-7904: SKILL_SHIP step 4 does not name SKILL_PR"
  printf '%s\n' "$ship4" | "$PDD_GREP" -qF '3c' || log_fail "TEST-7904: SKILL_SHIP step 4 does not name step 3c"
  "$PDD_GREP" -qF 'create-else-update' "$ship" && log_fail "TEST-7904: SKILL_SHIP still contains create-else-update"
  log_pass "SKILL_PR 3c owns the product-doc step; SKILL_SHIP step 4 points to it (TEST-7904)"
}

# --- TEST-7908 (Spec-AC-07, brief part) --------------------------------------

pdd_case_7908_delegated_brief_carries_obligation() {
  log_info "Test: delegated briefs carry the product-doc obligation (TEST-7908)..."
  local f
  for f in .aai/AGENTS.md .aai/PLAYBOOK.md .aai/templates/BRIEF_TEMPLATE.md; do
    "$PDD_GREP" -i 'delegated' "$f" | "$PDD_GREP" -qF 'product-doc obligation' \
      || log_fail "TEST-7908: $f has no sentence naming the delegated brief and the product-doc obligation"
  done
  "$PDD_GREP" -qF 'product-doc-check.mjs' .aai/templates/BRIEF_TEMPLATE.md || log_fail "TEST-7908: BRIEF_TEMPLATE.md does not name product-doc-check.mjs"
  "$PDD_GREP" -q '^- Product doc:' .aai/templates/BRIEF_TEMPLATE.md || log_fail "TEST-7908: BRIEF_TEMPLATE.md has no 'Product doc:' line"
  "$PDD_GREP" -qF 'product-doc-check.mjs' .aai/AGENTS.md || log_fail "TEST-7908: AGENTS.md does not name product-doc-check.mjs"
  "$PDD_GREP" -qF 'product-doc-check.mjs' .aai/PLAYBOOK.md || log_fail "TEST-7908: PLAYBOOK.md does not name product-doc-check.mjs"
  log_pass "AGENTS, PLAYBOOK and BRIEF_TEMPLATE carry the product-doc obligation (TEST-7908)"
}


# --- TEST-7909 (Spec-AC-03, D3 Amendment 2) ---------------------------------

# pdd_private_origin <dir> <name> -> a private bare origin per fixture (the
# shared one moves between fixtures); main pushed, origin/HEAD set locally.
pdd_private_origin() {
  local dir="$1" remote="$TEST_DIR/$2-origin.git"
  [[ -n "$dir" && "$dir" == /* && -n "$remote" ]] || return 1
  git init -q --bare "$remote" || return 1
  git -C "$remote" symbolic-ref HEAD refs/heads/main || return 1
  git -C "$dir" remote set-url origin "$remote" || return 1
  git -C "$dir" push -q origin main || return 1
  git -C "$dir" fetch -q origin || return 1
  git -C "$dir" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main || return 1
}

# pdd_merged_fixture <name> <doc|code> -> a checkout at main whose feature
# branch is merged (a merge commit) and pushed. Mode doc: the branch adds and
# then updates docs/product/widget-board.md. Mode code: main already carries an
# older docs/product/widget-board.md and the branch changes only code.
pdd_merged_fixture() {
  local name="$1" mode="$2" dir="$TEST_DIR/$1"
  [[ -n "$dir" && "$dir" == /* ]] || return 1
  pdd_ensure_base || return 1
  cp -R "$TEST_DIR/base" "$dir" || return 1
  if [[ "$mode" == "code" ]]; then
    pdd_write_product_doc "$dir/docs/product/widget-board.md" "widget-board" || return 1
    git -C "$dir" add -A || return 1
    git -C "$dir" commit -q -m "prior delivery" || return 1
  fi
  git -C "$dir" checkout -q -b feature || return 1
  pdd_write_intake "$dir/docs/issues/CHANGE-0001-widget-board.md" "widget-board" true "widget-board" || return 1
  pdd_write_spec "$dir/docs/specs/SPEC-0001-widget-board.md" "widget-board-spec" true "docs/product/widget-board.md" || return 1
  mkdir -p "$dir/src" || return 1
  echo "export const widget = 1;" > "$dir/src/widget.js" || return 1
  git -C "$dir" add -A || return 1
  git -C "$dir" commit -q -m "feature" || return 1
  if [[ "$mode" == "doc" ]]; then
    pdd_write_product_doc "$dir/docs/product/widget-board.md" "widget-board" || return 1
    git -C "$dir" add -A || return 1
    git -C "$dir" commit -q -m "product doc" || return 1
    echo "Updated for the second delivery." >> "$dir/docs/product/widget-board.md" || return 1
    git -C "$dir" add -A || return 1
    git -C "$dir" commit -q -m "product doc update" || return 1
  fi
  git -C "$dir" checkout -q main || return 1
  git -C "$dir" merge -q --no-ff -m "merge feature" feature || return 1
  pdd_private_origin "$dir" "$name" || return 1
  echo "$dir"
}

pdd_case_7909_merged_head_ignores_worktree_noise() {
  log_info "Test: the delivery commit decides, working-tree noise does not (TEST-7909)..."
  local dir out err code merge
  dir=$(pdd_merged_fixture t7909-a doc) || { log_fail "TEST-7909: fixture setup failed (a)"; return; }
  merge=$(git -C "$dir" rev-parse HEAD)
  echo "scratch" > "$dir/notes.txt"
  echo "// edited" >> "$dir/src/widget.js"
  out="$TEST_DIR/t7909-a.out"; err="$TEST_DIR/t7909-a.err"
  code=$(pdd_run_check "$dir" "$out" "$err" --ref widget-board --spec widget-board-spec --commit "$merge")
  [[ "$code" == "0" ]] || log_fail "TEST-7909: noisy merged checkout, check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -q '^PASS widget-board docs/product/widget-board.md' "$out" || log_fail "TEST-7909: check did not pass on the capability doc: $(cat "$out")"
  code=$(pdd_run_close "$dir" "$out" "$err" --ref widget-board --spec widget-board-spec --pr TBD --commit "$merge")
  [[ "$code" == "0" ]] || log_fail "TEST-7909: noisy merged checkout, close expected exit 0, got $code: $(cat "$err")"
  # second scope: the delivery commit changed only code; an older doc exists on main
  dir=$(pdd_merged_fixture t7909-b code) || { log_fail "TEST-7909: fixture setup failed (b)"; return; }
  merge=$(git -C "$dir" rev-parse HEAD)
  echo "# stray" > "$dir/docs/product/stray.md"
  out="$TEST_DIR/t7909-b.out"; err="$TEST_DIR/t7909-b.err"
  code=$(pdd_run_check "$dir" "$out" "$err" --ref widget-board --spec widget-board-spec --commit "$merge")
  [[ "$code" == "3" ]] || log_fail "TEST-7909: code-only delivery with an older doc, check expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  code=$(pdd_run_close "$dir" "$out" "$err" --ref widget-board --spec widget-board-spec --pr TBD --commit "$merge")
  [[ "$code" == "3" ]] || log_fail "TEST-7909: code-only delivery with an older doc, close expected exit 3, got $code: $(cat "$err")"
  log_pass "The delivery commit decides: a noisy merged checkout passes, a code-only delivery with an older doc refuses (TEST-7909)"
}

# --- TEST-7910..7912 (Amendment 2: the staged in-scope list) -----------------

# pdd_uncommitted_fixture <name> <intake_uv> <spec_uv> <spec_product_doc> -> an
# inline ride: main carries a prior delivery of docs/product/widget-board.md,
# the feature branch sits AT origin/main and its work (intake, spec, a code
# file) is STAGED and not committed, as SKILL_PR 3c/4c see it.
pdd_uncommitted_fixture() {
  local name="$1" iuv="$2" suv="$3" spd="$4" dir="$TEST_DIR/$1"
  [[ -n "$dir" && "$dir" == /* ]] || return 1
  pdd_ensure_base || return 1
  cp -R "$TEST_DIR/base" "$dir" || return 1
  pdd_write_product_doc "$dir/docs/product/widget-board.md" "widget-board" || return 1
  git -C "$dir" add -A || return 1
  git -C "$dir" commit -q -m "prior delivery" || return 1
  pdd_private_origin "$dir" "$name" || return 1
  git -C "$dir" checkout -q -b feature || return 1
  pdd_write_intake "$dir/docs/issues/CHANGE-0001-widget-board.md" "widget-board" "$iuv" "widget-board" || return 1
  pdd_write_spec "$dir/docs/specs/SPEC-0001-widget-board.md" "widget-board-spec" "$suv" "$spd" || return 1
  mkdir -p "$dir/src" || return 1
  echo "export const widget = 1;" > "$dir/src/widget.js" || return 1
  git -C "$dir" add -A || return 1
  echo "$dir"
}

PDD_CLOSE_ARGS_STAGED="--ref widget-board --spec widget-board-spec --pr TBD"
PDD_CHECK_ARGS_STAGED="--ref widget-board --spec widget-board-spec"

pdd_case_7910_uncommitted_existing_doc_not_updated() {
  log_info "Test: an uncommitted ride that leaves the existing doc untouched refuses (TEST-7910)..."
  local dir; dir=$(pdd_uncommitted_fixture t7910 true true undecided) || { log_fail "TEST-7910: fixture setup failed"; return; }
  local intake="$dir/docs/issues/CHANGE-0001-widget-board.md" spec="$dir/docs/specs/SPEC-0001-widget-board.md"
  cp "$intake" "$TEST_DIR/t7910-intake.before"; cp "$spec" "$TEST_DIR/t7910-spec.before"
  cp "$dir/docs/ai/EVENTS.jsonl" "$TEST_DIR/t7910-events.before"
  local out="$TEST_DIR/t7910.out" err="$TEST_DIR/t7910.err" code
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED)
  [[ "$code" == "3" ]] || log_fail "TEST-7910: check expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -q '^REFUSE .*widget-board' "$out" || log_fail "TEST-7910: no REFUSE line naming the capability: $(cat "$out")"
  "$PDD_GREP" -qF '.aai/templates/PRODUCT_TEMPLATE.md' "$out" || log_fail "TEST-7910: REFUSE does not name the template"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_STAGED)
  [[ "$code" == "3" ]] || log_fail "TEST-7910: close expected exit 3, got $code: $(cat "$err")"
  "$PDD_GREP" -qF 'REFUSED (product-doc decision)' "$err" || log_fail "TEST-7910: close stderr lacks the decision refusal: $(cat "$err")"
  cmp -s "$intake" "$TEST_DIR/t7910-intake.before" || log_fail "TEST-7910: intake changed despite a pre-write refusal"
  cmp -s "$spec" "$TEST_DIR/t7910-spec.before" || log_fail "TEST-7910: spec changed despite a pre-write refusal"
  cmp -s "$dir/docs/ai/EVENTS.jsonl" "$TEST_DIR/t7910-events.before" || log_fail "TEST-7910: EVENTS changed despite a pre-write refusal"

  # second arm: the same ride with the existing doc updated and staged
  echo "Updated for the second delivery." >> "$dir/docs/product/widget-board.md" || { log_fail "TEST-7910: doc update failed"; return; }
  git -C "$dir" add docs/product/widget-board.md || { log_fail "TEST-7910: staging the doc failed"; return; }
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED)
  [[ "$code" == "0" ]] || log_fail "TEST-7910: updated-doc check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -q '^PASS widget-board docs/product/widget-board.md' "$out" || log_fail "TEST-7910: updated-doc check did not pass on the doc: $(cat "$out")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_STAGED)
  [[ "$code" == "0" ]] || log_fail "TEST-7910: updated-doc close expected exit 0, got $code: $(cat "$err")"
  local got; got=$(pdd_closed_payload "$dir/docs/ai/EVENTS.jsonl" widget-board product_doc_path)
  [[ "$got" == "docs/product/widget-board.md" ]] || log_fail "TEST-7910: product_doc_path is '$got'"
  log_pass "An uncommitted ride with the existing doc untouched refuses; with it updated it passes and is recorded (TEST-7910)"
}

pdd_case_7911_uncommitted_user_visible_path_flagged() {
  log_info "Test: a staged uncommitted user-visible path is FLAGged (TEST-7911)..."
  local dir; dir=$(pdd_uncommitted_fixture t7911 false false -) || { log_fail "TEST-7911: fixture setup failed"; return; }
  mkdir -p "$dir/src/ui" || return
  echo "export const v2 = 1;" > "$dir/src/ui/v2.js"
  git -C "$dir" add src/ui/v2.js || { log_fail "TEST-7911: staging failed"; return; }
  echo "export const other = 1;" > "$dir/src/ui/other.js"
  printf 'product_docs:\n  user_visible_paths:\n    - src/ui/**\n' > "$dir/docs/ai/project-config.yaml"
  local out="$TEST_DIR/t7911.out" err="$TEST_DIR/t7911.err" code n
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED)
  [[ "$code" == "0" ]] || log_fail "TEST-7911: check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  n=$("$PDD_GREP" -c '^FLAG ' "$out")
  [[ "$n" == "1" ]] || log_fail "TEST-7911: expected one FLAG line, got $n: $(cat "$out")"
  "$PDD_GREP" -qF 'src/ui/v2.js' "$out" || log_fail "TEST-7911: FLAG does not name src/ui/v2.js: $(cat "$out")"
  "$PDD_GREP" -qF 'src/ui/other.js' "$out" && log_fail "TEST-7911: FLAG names the unstaged untracked src/ui/other.js"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_STAGED)
  [[ "$code" == "0" ]] || log_fail "TEST-7911: close expected exit 0, got $code: $(cat "$err")"
  "$PDD_GREP" -qF 'WARNING (product-doc decision) — user-visible path(s) changed' "$err" || log_fail "TEST-7911: close stderr lacks the FLAG: $(cat "$err")"
  log_pass "The staged uncommitted src/ui/v2.js is FLAGged, the untracked src/ui/other.js is not (TEST-7911)"
}

pdd_case_7912_stray_product_doc_not_counted() {
  log_info "Test: a stray docs/product file never counts (TEST-7912)..."
  local arm dir out err code
  for arm in untracked staged; do
    dir=$(pdd_uncommitted_fixture "t7912-$arm" true true undecided) || { log_fail "TEST-7912: fixture setup failed ($arm)"; return; }
    pdd_write_product_doc "$dir/docs/product/stray.md" stray || { log_fail "TEST-7912: stray doc write failed"; return; }
    if [[ "$arm" == "staged" ]]; then
      git -C "$dir" add docs/product/stray.md || { log_fail "TEST-7912: staging the stray doc failed"; return; }
    fi
    out="$TEST_DIR/t7912-$arm.out"; err="$TEST_DIR/t7912-$arm.err"
    # shellcheck disable=SC2086
    code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED)
    [[ "$code" == "3" ]] || log_fail "TEST-7912[$arm]: check expected exit 3, got $code: $(cat "$out") $(cat "$err")"
    "$PDD_GREP" -qF 'docs/product/stray.md' "$out" && log_fail "TEST-7912[$arm]: the stray doc was named as the product doc: $(cat "$out")"
    # shellcheck disable=SC2086
    code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_STAGED)
    [[ "$code" == "3" ]] || log_fail "TEST-7912[$arm]: close expected exit 3, got $code: $(cat "$err")"
  done
  log_pass "An untracked and a staged stray docs/product file are both refused (TEST-7912)"
}

# --- TEST-7930..7931 (spec-product-doc-check-scope-edges) --------------------

# pdd_main_fixture <name> <spec_product_doc> -> a checkout ON main: main carries
# a prior delivery of docs/product/widget-board.md and a README.md, pushed; the
# ride (intake, spec, a code file) is STAGED and not committed; the tree is
# dirty with an untracked notes.txt and an unstaged edit of README.md.
pdd_main_fixture() {
  local name="$1" spd="$2" dir="$TEST_DIR/$1"
  [[ -n "$dir" && "$dir" == /* ]] || return 1
  pdd_ensure_base || return 1
  cp -R "$TEST_DIR/base" "$dir" || return 1
  pdd_write_product_doc "$dir/docs/product/widget-board.md" "widget-board" || return 1
  echo "# fixture" > "$dir/README.md" || return 1
  git -C "$dir" add -A || return 1
  git -C "$dir" commit -q -m "prior delivery" || return 1
  pdd_private_origin "$dir" "$name" || return 1
  pdd_write_intake "$dir/docs/issues/CHANGE-0001-widget-board.md" "widget-board" true "widget-board" || return 1
  pdd_write_spec "$dir/docs/specs/SPEC-0001-widget-board.md" "widget-board-spec" true "$spd" || return 1
  mkdir -p "$dir/src" || return 1
  echo "export const widget = 1;" > "$dir/src/widget.js" || return 1
  git -C "$dir" add -A || return 1
  echo "scratch" > "$dir/notes.txt" || return 1
  echo "local edit" >> "$dir/README.md" || return 1
  echo "$dir"
}

# pdd_write_state <dir> <scope> -> docs/ai/STATE.yaml focused on widget-board
# whose code_review.scope is <scope> (a whitespace-separated path list).
pdd_write_state() {
  {
    echo "current_focus:"
    echo "  ref_id: widget-board"
    echo "code_review:"
    echo "  scope: $2"
  } > "$1/docs/ai/STATE.yaml"
}

# pdd_expect_refused <tag> <dir> [extra args...]: the check and the close both
# exit 3 with the REFUSE text; the doc is still on disk.
pdd_expect_refused() {
  local tag="$1" dir="$2"; shift 2
  local out="$TEST_DIR/$tag.out" err="$TEST_DIR/$tag.err" code
  [[ -f "$dir/docs/product/widget-board.md" ]] || log_fail "TEST-$tag: the doc is not on disk (fixture)"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED "$@")
  [[ "$code" == "3" ]] || log_fail "TEST-$tag: check expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -q '^REFUSE .*no docs/product/\*\* change' "$out" || log_fail "TEST-$tag: no REFUSE line: $(cat "$out")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_STAGED "$@")
  [[ "$code" == "3" ]] || log_fail "TEST-$tag: close expected exit 3, got $code: $(cat "$err")"
  "$PDD_GREP" -qF 'REFUSED (product-doc decision)' "$err" || log_fail "TEST-$tag: close stderr lacks the decision refusal: $(cat "$err")"
}

pdd_case_7930_deleted_doc_not_counted() {
  log_info "Test: a product doc the scope deletes never counts, even with a copy on disk (TEST-7930)..."
  local dir out err code

  # (a) uncommitted ride on a branch: the doc is staged for deletion, kept on disk
  dir=$(pdd_uncommitted_fixture t7930-a true true undecided) || { log_fail "TEST-7930: fixture setup failed (a)"; return; }
  git -C "$dir" rm -q --cached docs/product/widget-board.md || { log_fail "TEST-7930: git rm --cached failed (a)"; return; }
  pdd_expect_refused 7930-a "$dir"

  # (b) the same deletion with a recorded skip reason passes
  dir=$(pdd_uncommitted_fixture t7930-b true true "skip — capability retired") || { log_fail "TEST-7930: fixture setup failed (b)"; return; }
  git -C "$dir" rm -q --cached docs/product/widget-board.md || { log_fail "TEST-7930: git rm --cached failed (b)"; return; }
  out="$TEST_DIR/t7930-b.out"; err="$TEST_DIR/t7930-b.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED)
  [[ "$code" == "0" ]] || log_fail "TEST-7930[b]: skip check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -qxF 'PASS widget-board capability retired' "$out" || log_fail "TEST-7930[b]: no PASS on the skip reason: $(cat "$out")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDD_CLOSE_ARGS_STAGED)
  [[ "$code" == "0" ]] || log_fail "TEST-7930[b]: skip close expected exit 0, got $code: $(cat "$err")"

  # (c) a dirty main checkout (untracked notes.txt, unstaged README.md edit)
  dir=$(pdd_main_fixture t7930-c undecided) || { log_fail "TEST-7930: fixture setup failed (c)"; return; }
  git -C "$dir" rm -q --cached docs/product/widget-board.md || { log_fail "TEST-7930: git rm --cached failed (c)"; return; }
  pdd_expect_refused 7930-c "$dir"

  # (d) the delivery commit deleted the doc; an untracked copy stays on disk
  dir=$(pdd_uncommitted_fixture t7930-d true true undecided) || { log_fail "TEST-7930: fixture setup failed (d)"; return; }
  git -C "$dir" rm -q --cached docs/product/widget-board.md || { log_fail "TEST-7930: git rm --cached failed (d)"; return; }
  git -C "$dir" commit -q -m "delivery deletes the doc" || { log_fail "TEST-7930: delivery commit failed (d)"; return; }
  pdd_expect_refused 7930-d "$dir" --commit HEAD

  # (e) a translation sibling staged for deletion (kept on disk) is refused as missing
  dir=$(pdt_new_fixture t7930-e yes "$PDT_DOC") || return
  echo "More text." >> "$dir/$PDT_DOC"
  pdt_write_sibling "$dir/$PDT_SIB" widget-board cs "$(pdt_body_hash "$dir/$PDT_DOC")" || { log_fail "TEST-7930: sibling write failed (e)"; return; }
  git -C "$dir" add "$PDT_DOC" "$PDT_SIB" || { log_fail "TEST-7930: stage failed (e)"; return; }
  git -C "$dir" rm -q --cached "$PDT_SIB" || { log_fail "TEST-7930: git rm --cached failed (e)"; return; }
  out="$TEST_DIR/t7930-e.out"; err="$TEST_DIR/t7930-e.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "3" ]] || log_fail "TEST-7930[e]: staged-deleted sibling, expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  "$PDD_GREP" -qF "missing translation: $PDT_DOC" "$out" || log_fail "TEST-7930[e]: the deleted sibling is not reported missing: $(cat "$out")"
  log_pass "A staged, dirty-main or committed deletion of the doc is refused, a skip passes, a deleted sibling is missing (TEST-7930)"
}

pdd_case_7931_branch_committed_doc_counted() {
  log_info "Test: a doc committed earlier on the branch counts under a path-list STATE scope (TEST-7931)..."
  local dir out err code arm

  # (a) everything committed, nothing staged; (b) uncommitted staged work on top
  for arm in a b; do
    dir=$(pdd_uncommitted_fixture "t7931-$arm" true true undecided) || { log_fail "TEST-7931: fixture setup failed ($arm)"; return; }
    git -C "$dir" commit -q -m "ride work" || { log_fail "TEST-7931: ride commit failed ($arm)"; return; }
    echo "Updated on the branch." >> "$dir/docs/product/widget-board.md"
    git -C "$dir" commit -q -am "product doc" || { log_fail "TEST-7931: doc commit failed ($arm)"; return; }
    echo "export const more = 2;" >> "$dir/src/widget.js"
    if [[ "$arm" == "a" ]]; then
      git -C "$dir" commit -q -am "more code" || { log_fail "TEST-7931: code commit failed ($arm)"; return; }
    else
      git -C "$dir" add src/widget.js || { log_fail "TEST-7931: stage failed ($arm)"; return; }
    fi
    pdd_write_state "$dir" "src/widget.js docs/specs/SPEC-0001-widget-board.md"
    out="$TEST_DIR/t7931-$arm.out"; err="$TEST_DIR/t7931-$arm.err"
    # shellcheck disable=SC2086
    code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED)
    [[ "$code" == "0" ]] || log_fail "TEST-7931[$arm]: check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
    "$PDD_GREP" -qxF 'PASS widget-board docs/product/widget-board.md' "$out" || log_fail "TEST-7931[$arm]: no PASS on the doc: $(cat "$out")"
    if [[ "$arm" == "b" ]]; then
      # negative control: the same branch without a STATE path-list scope never reads the branch commits
      rm "$dir/docs/ai/STATE.yaml"
      # shellcheck disable=SC2086
      code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED)
      [[ "$code" == "3" ]] || log_fail "TEST-7931[b-nostate]: branch commits read without a path-list STATE scope, expected exit 3, got $code: $(cat "$out")"
    fi
  done

  # (c) dirty main whose doc update is a local (unpushed) commit
  dir=$(pdd_main_fixture t7931-c undecided) || { log_fail "TEST-7931: fixture setup failed (c)"; return; }
  echo "Updated locally on main." >> "$dir/docs/product/widget-board.md"
  git -C "$dir" add docs/product/widget-board.md || { log_fail "TEST-7931: stage failed (c)"; return; }
  git -C "$dir" commit -q -m "ride and doc" || { log_fail "TEST-7931: commit failed (c)"; return; }
  echo "export const more = 2;" >> "$dir/src/widget.js"
  git -C "$dir" add src/widget.js || { log_fail "TEST-7931: stage failed (c)"; return; }
  pdd_write_state "$dir" "src/widget.js"
  out="$TEST_DIR/t7931-c.out"; err="$TEST_DIR/t7931-c.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED)
  [[ "$code" == "0" ]] || log_fail "TEST-7931[c]: dirty main with a local doc commit, expected exit 0, got $code: $(cat "$out") $(cat "$err")"

  # (d) dirty main whose doc is only edited in the working tree: never counts
  dir=$(pdd_main_fixture t7931-d undecided) || { log_fail "TEST-7931: fixture setup failed (d)"; return; }
  echo "Unstaged edit." >> "$dir/docs/product/widget-board.md"
  pdd_write_state "$dir" "src/widget.js"
  out="$TEST_DIR/t7931-d.out"; err="$TEST_DIR/t7931-d.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDD_CHECK_ARGS_STAGED)
  [[ "$code" == "3" ]] || log_fail "TEST-7931[d]: an unstaged doc edit counted, expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  log_pass "A doc committed on the branch (or a local main commit) counts under a path-list scope; an unstaged edit does not (TEST-7931)"
}

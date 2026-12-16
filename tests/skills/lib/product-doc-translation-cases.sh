#!/usr/bin/env bash
# Sourced library (no shebang execution, no top-level side effects): the
# product-doc translation cases TEST-7920..7929 (CHANGE-0307 /
# spec-product-doc-translations). Sourced by tests/skills/test-aai-product-docs.sh,
# which owns log_pass/log_fail/log_info, FAILED, TEST_DIR and PROJECT_ROOT, and
# which also sources lib/product-doc-decision-cases.sh (the pdd_ fixture
# helpers reused here). Helpers are prefixed pdt_. bash 3.2.
#
#   - TEST-7920 (Spec-AC-01): a changed canonical body with an old sibling is
#     refused as stale (committed and staged scopes); a frontmatter-only
#     change is not.
#   - TEST-7921 (Spec-AC-01): a close after merge reads the index, not an
#     unstaged edit on a dirty main.
#   - TEST-7922 (Spec-AC-02): a missing (or only untracked) sibling refuses.
#   - TEST-7923 (Spec-AC-02): translations_gate: report-only warns instead.
#   - TEST-7924 (Spec-AC-03): a current sibling passes; --source-hash is the
#     body hash; a wrong lang is invalid.
#   - TEST-7925 (Spec-AC-04): an aai-sync install without config is unchanged.
#   - TEST-7926 (Spec-AC-05): siblings are not docs of their own.
#   - TEST-7927 (Spec-AC-06): per-language coverage in the report and overview.
#   - TEST-7928 (Spec-AC-07): the config keys parse and reject.
#   - TEST-7929 (Spec-AC-08): SKILL_PR step 3c and PRODUCT_TEMPLATE wiring.

PDT_GREP=/usr/bin/grep
[[ -x "$PDT_GREP" ]] || PDT_GREP=grep

# pdt_body_hash <file> -> the SHA-256 of the body after the frontmatter, CRLF
# normalized, computed independently of the implementation under test.
pdt_body_hash() {
  node -e '
    const t = require("fs").readFileSync(process.argv[1], "utf8").replace(/^﻿/, "").replace(/\r\n/g, "\n");
    const m = t.match(/^---\n[\s\S]*?\n---(?:\n|$)/);
    const body = m ? t.slice(m[0].length) : t;
    process.stdout.write(require("crypto").createHash("sha256").update(body).digest("hex"));
  ' "$1"
}

# pdt_write_sibling <path> <capability> <lang> <hash>
pdt_write_sibling() {
  local path="$1" cap="$2" lang="$3" hash="$4"
  {
    echo "---"
    echo "translation_of: $cap.md"
    echo "lang: $lang"
    echo "source_sha256: $hash"
    echo "---"
    echo
    echo "# $cap ($lang)"
    echo
    echo "Translated text for $cap."
  } > "$path"
}

# pdt_sub <file> <from> <to> -> replace the first literal occurrence in place.
pdt_sub() {
  node -e '
    const fs = require("fs"); const [f, a, b] = process.argv.slice(1);
    const s = fs.readFileSync(f, "utf8");
    if (!s.includes(a)) { console.error("pdt_sub: not found: " + a); process.exit(1); }
    fs.writeFileSync(f, s.replace(a, () => b));
  ' "$1" "$2" "$3"
}

# pdt_write_config <dir> <langs> [gate] -> docs/ai/project-config.yaml
pdt_write_config() {
  local dir="$1" langs="$2" gate="${3:-}"
  {
    echo "product_docs:"
    echo "  translations: [$langs]"
    [[ -z "$gate" ]] || echo "  translations_gate: $gate"
  } > "$dir/docs/ai/project-config.yaml"
}

# pdt_fixture <name> <sibling: yes|no> <spec_product_doc> [gate]
# main: config translations [cs], docs/product/widget-board.md and (yes) a
# current widget-board.cs.md, committed. feature branch: intake (user_visible
# true, capability widget-board) and spec, committed. Prints the path.
pdt_fixture() {
  local name="$1" sib="$2" spd="$3" gate="${4:-}" dir="$TEST_DIR/$1"
  [[ -n "$dir" && "$dir" == /* ]] || return 1
  pdd_ensure_base || return 1
  cp -R "$TEST_DIR/base" "$dir" || return 1
  pdt_write_config "$dir" cs "$gate" || return 1
  pdd_write_product_doc "$dir/docs/product/widget-board.md" widget-board || return 1
  if [[ "$sib" == "yes" ]]; then
    pdt_write_sibling "$dir/docs/product/widget-board.cs.md" widget-board cs "$(pdt_body_hash "$dir/docs/product/widget-board.md")" || return 1
  fi
  git -C "$dir" add -A || return 1
  git -C "$dir" commit -q -m "prior delivery" || return 1
  git -C "$dir" checkout -q -b feature || return 1
  pdd_write_intake "$dir/docs/issues/CHANGE-0001-widget-board.md" widget-board true widget-board || return 1
  pdd_write_spec "$dir/docs/specs/SPEC-0001-widget-board.md" widget-board-spec true "$spd" || return 1
  git -C "$dir" add -A || return 1
  git -C "$dir" commit -q -m "feature docs" || return 1
  echo "$dir"
}

pdt_new_fixture() {
  local out
  out=$(pdt_fixture "$@") || { log_fail "translation fixture setup failed: $*"; return 1; }
  echo "$out"
}

PDT_DOC=docs/product/widget-board.md
PDT_SIB=docs/product/widget-board.cs.md
PDT_CHECK="--ref widget-board --spec widget-board-spec"
PDT_CLOSE="--ref widget-board --spec widget-board-spec --pr TBD"

# --- TEST-7920 (Spec-AC-01) --------------------------------------------------

pdt_case_7920_stale_translation_refused() {
  log_info "Test: a changed canonical body with an old sibling is stale (TEST-7920)..."
  local dir out err code
  # (a) committed scope changes the canonical body only
  dir=$(pdt_new_fixture t7920a yes "$PDT_DOC") || return
  echo "An extra paragraph of user-facing text." >> "$dir/$PDT_DOC"
  git -C "$dir" add -A && git -C "$dir" commit -q -m "update doc" || { log_fail "TEST-7920: commit failed"; return; }
  cp "$dir/docs/issues/CHANGE-0001-widget-board.md" "$TEST_DIR/t7920-intake.before"
  cp "$dir/docs/specs/SPEC-0001-widget-board.md" "$TEST_DIR/t7920-spec.before"
  cp "$dir/docs/ai/EVENTS.jsonl" "$TEST_DIR/t7920-events.before"
  out="$TEST_DIR/t7920a.out"; err="$TEST_DIR/t7920a.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK --commit HEAD)
  [[ "$code" == "3" ]] || log_fail "TEST-7920: (a) check expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -q "^REFUSE stale translation: $PDT_SIB .*$PDT_DOC" "$out" \
    || log_fail "TEST-7920: (a) no stale-translation REFUSE naming both files: $(cat "$out")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDT_CLOSE --commit HEAD)
  [[ "$code" == "3" ]] || log_fail "TEST-7920: (a) close expected exit 3, got $code: $(cat "$err")"
  "$PDT_GREP" -qF "stale translation: $PDT_SIB" "$err" || log_fail "TEST-7920: (a) close stderr lacks the stale line: $(cat "$err")"
  cmp -s "$dir/docs/issues/CHANGE-0001-widget-board.md" "$TEST_DIR/t7920-intake.before" || log_fail "TEST-7920: (a) intake changed despite the refusal"
  cmp -s "$dir/docs/specs/SPEC-0001-widget-board.md" "$TEST_DIR/t7920-spec.before" || log_fail "TEST-7920: (a) spec changed despite the refusal"
  cmp -s "$dir/docs/ai/EVENTS.jsonl" "$TEST_DIR/t7920-events.before" || log_fail "TEST-7920: (a) EVENTS changed despite the refusal"

  # (b) the same change staged, not committed
  dir=$(pdt_new_fixture t7920b yes "$PDT_DOC") || return
  echo "An extra paragraph of user-facing text." >> "$dir/$PDT_DOC"
  git -C "$dir" add "$PDT_DOC" || { log_fail "TEST-7920: stage failed"; return; }
  out="$TEST_DIR/t7920b.out"; err="$TEST_DIR/t7920b.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "3" ]] || log_fail "TEST-7920: (b) staged scope expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -qF "stale translation: $PDT_SIB" "$out" || log_fail "TEST-7920: (b) no stale line: $(cat "$out")"

  # (c) only the canonical frontmatter changes (the close's own stamp shape)
  dir=$(pdt_new_fixture t7920c yes "$PDT_DOC") || return
  pdt_sub "$dir/$PDT_DOC" "updated: 2026-01-01" "updated: 2026-02-02" || { log_fail "TEST-7920: (c) edit failed"; return; }
  pdt_sub "$dir/$PDT_DOC" "  - seed-ref" "  - seed-ref
  - widget-board" || { log_fail "TEST-7920: (c) edit failed"; return; }
  git -C "$dir" add -A && git -C "$dir" commit -q -m "stamp" || { log_fail "TEST-7920: (c) commit failed"; return; }
  out="$TEST_DIR/t7920c.out"; err="$TEST_DIR/t7920c.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK --commit HEAD)
  [[ "$code" == "0" ]] || log_fail "TEST-7920: (c) frontmatter-only change expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -qF "translation" "$out" && log_fail "TEST-7920: (c) a frontmatter-only change produced a translation finding: $(cat "$out")"
  log_pass "A changed canonical body with an old sibling is refused as stale; a frontmatter-only change is not (TEST-7920)"
}

# --- TEST-7921 (Spec-AC-01) --------------------------------------------------

# pdt_merged_fixture <name> <with_sibling_update: yes|no> -> main with a merge
# of a branch that updated the canonical body (and re-translated the sibling).
pdt_merged_fixture() {
  local name="$1" resib="$2" dir
  dir=$(pdt_fixture "$name" yes "$PDT_DOC") || return 1
  git -C "$dir" checkout -q -b upd || return 1
  echo "A second paragraph for the merged delivery." >> "$dir/$PDT_DOC" || return 1
  if [[ "$resib" == "yes" ]]; then
    pdt_write_sibling "$dir/$PDT_SIB" widget-board cs "$(pdt_body_hash "$dir/$PDT_DOC")" || return 1
  fi
  git -C "$dir" add -A || return 1
  git -C "$dir" commit -q -m "update doc" || return 1
  git -C "$dir" checkout -q main || return 1
  git -C "$dir" merge -q --no-ff -m "merge feature" upd || return 1
  echo "$dir"
}

pdt_case_7921_close_after_merge_reads_index() {
  log_info "Test: a close after merge reads the index, not a dirty main (TEST-7921)..."
  local dir out err code merge
  dir=$(pdt_merged_fixture t7921a yes) || { log_fail "TEST-7921: fixture setup failed (a)"; return; }
  merge=$(git -C "$dir" rev-parse HEAD)
  echo "scratch" > "$dir/notes.txt"
  echo "An unstaged local edit of the body." >> "$dir/$PDT_DOC"
  out="$TEST_DIR/t7921a.out"; err="$TEST_DIR/t7921a.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK --commit "$merge")
  [[ "$code" == "0" ]] || log_fail "TEST-7921: re-translated merge on a dirty main, check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -qF "translation" "$out" && log_fail "TEST-7921: (a) translation finding on a current sibling: $(cat "$out")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDT_CLOSE --commit "$merge")
  [[ "$code" == "0" ]] || log_fail "TEST-7921: re-translated merge on a dirty main, close expected exit 0, got $code: $(cat "$err")"

  dir=$(pdt_merged_fixture t7921b no) || { log_fail "TEST-7921: fixture setup failed (b)"; return; }
  merge=$(git -C "$dir" rev-parse HEAD)
  out="$TEST_DIR/t7921b.out"; err="$TEST_DIR/t7921b.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK --commit "$merge")
  [[ "$code" == "3" ]] || log_fail "TEST-7921: canonical-only merge, check expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -qF "stale translation: $PDT_SIB" "$out" || log_fail "TEST-7921: (b) no stale line: $(cat "$out")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDT_CLOSE --commit "$merge")
  [[ "$code" == "3" ]] || log_fail "TEST-7921: canonical-only merge, close expected exit 3, got $code: $(cat "$err")"
  log_pass "After merge the index decides: a re-translated merge passes on a dirty main, a canonical-only merge refuses (TEST-7921)"
}

# --- TEST-7922 (Spec-AC-02) --------------------------------------------------

pdt_case_7922_missing_translation_refused() {
  log_info "Test: a missing or only untracked sibling refuses (TEST-7922)..."
  local dir out err code
  dir=$(pdt_new_fixture t7922a no "$PDT_DOC") || return
  echo "More text." >> "$dir/$PDT_DOC"
  git -C "$dir" add "$PDT_DOC" || { log_fail "TEST-7922: stage failed"; return; }
  out="$TEST_DIR/t7922a.out"; err="$TEST_DIR/t7922a.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "3" ]] || log_fail "TEST-7922: no sibling, expected exit 3, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -q "^REFUSE missing translation: $PDT_DOC .*$PDT_SIB" "$out" \
    || log_fail "TEST-7922: no missing-translation REFUSE naming both files: $(cat "$out")"

  # an untracked sibling is not in the scope's index
  pdt_write_sibling "$dir/$PDT_SIB" widget-board cs "$(pdt_body_hash "$dir/$PDT_DOC")"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "3" ]] || log_fail "TEST-7922: untracked sibling, expected exit 3, got $code: $(cat "$out")"
  "$PDT_GREP" -qF "missing translation: $PDT_DOC" "$out" || log_fail "TEST-7922: untracked sibling not reported missing: $(cat "$out")"

  # a new canonical doc created by the scope without its sibling
  dir=$(pdt_new_fixture t7922c yes "skip — fixture") || return
  pdd_write_product_doc "$dir/docs/product/gadget.md" gadget || return
  git -C "$dir" add docs/product/gadget.md || { log_fail "TEST-7922: stage failed (c)"; return; }
  out="$TEST_DIR/t7922c.out"; err="$TEST_DIR/t7922c.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "3" ]] || log_fail "TEST-7922: new canonical without sibling, expected exit 3, got $code: $(cat "$out")"
  "$PDT_GREP" -qF "missing translation: docs/product/gadget.md has no cs translation at docs/product/gadget.cs.md" "$out" \
    || log_fail "TEST-7922: the new canonical's missing sibling is not named: $(cat "$out")"

  # the gate reads its config from the index too: an unstaged edit that turns
  # translations off does not approve a staged change that still enables them
  dir=$(pdt_new_fixture t7922d no "$PDT_DOC") || return
  echo "More text." >> "$dir/$PDT_DOC"
  git -C "$dir" add "$PDT_DOC" || { log_fail "TEST-7922: stage failed (d)"; return; }
  printf 'product_docs:\n  translations: []\n' > "$dir/docs/ai/project-config.yaml"
  out="$TEST_DIR/t7922d.out"; err="$TEST_DIR/t7922d.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "3" ]] || log_fail "TEST-7922: unstaged config edit decided the gate, expected exit 3, got $code: $(cat "$out")"
  "$PDT_GREP" -qF "missing translation: $PDT_DOC" "$out" || log_fail "TEST-7922: staged config not used: $(cat "$out")"

  # a malformed config that names translations refuses instead of silently
  # switching the check off
  dir=$(pdt_new_fixture t7922e yes "$PDT_DOC") || return
  printf 'product_docs:\n  translations: [cs]\n  translations_gate: typo\n' > "$dir/docs/ai/project-config.yaml"
  echo "More text." >> "$dir/$PDT_DOC"
  git -C "$dir" add -A || { log_fail "TEST-7922: stage failed (e)"; return; }
  out="$TEST_DIR/t7922e.out"; err="$TEST_DIR/t7922e.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "3" ]] || log_fail "TEST-7922: malformed translation config, expected exit 3, got $code: $(cat "$out")"
  "$PDT_GREP" -q "^REFUSE invalid translation config: docs/ai/project-config.yaml" "$out" \
    || log_fail "TEST-7922: malformed translation config not reported: $(cat "$out")"
  log_pass "A missing or only untracked sibling refuses, naming both files; the gate reads its config from the index and refuses a malformed translation config (TEST-7922)"
}

# --- TEST-7923 (Spec-AC-02) --------------------------------------------------

pdt_case_7923_report_only_mode_warns() {
  log_info "Test: translations_gate: report-only turns the refusals into warnings (TEST-7923)..."
  local dir out err code
  dir=$(pdt_new_fixture t7923a yes "$PDT_DOC" report-only) || return
  echo "An extra paragraph of user-facing text." >> "$dir/$PDT_DOC"
  git -C "$dir" add -A && git -C "$dir" commit -q -m "update doc" || { log_fail "TEST-7923: commit failed"; return; }
  out="$TEST_DIR/t7923a.out"; err="$TEST_DIR/t7923a.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK --commit HEAD)
  [[ "$code" == "0" ]] || log_fail "TEST-7923: report-only stale, check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -qF "WARN stale translation: $PDT_SIB" "$out" || log_fail "TEST-7923: no WARN stale line: $(cat "$out")"
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDT_CLOSE --commit HEAD)
  [[ "$code" == "0" ]] || log_fail "TEST-7923: report-only stale, close expected exit 0, got $code: $(cat "$err")"
  "$PDT_GREP" -qF "stale translation: $PDT_SIB" "$err" || log_fail "TEST-7923: close did not warn: $(cat "$err")"

  dir=$(pdt_new_fixture t7923b no "$PDT_DOC" report-only) || return
  echo "More text." >> "$dir/$PDT_DOC"
  git -C "$dir" add "$PDT_DOC" || { log_fail "TEST-7923: stage failed"; return; }
  out="$TEST_DIR/t7923b.out"; err="$TEST_DIR/t7923b.err"
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "0" ]] || log_fail "TEST-7923: report-only missing, check expected exit 0, got $code: $(cat "$out")"
  "$PDT_GREP" -qF "WARN missing translation: $PDT_DOC" "$out" || log_fail "TEST-7923: no WARN missing line: $(cat "$out")"
  log_pass "report-only prints the stale and missing findings as warnings and exits 0 (TEST-7923)"
}

# --- TEST-7924 (Spec-AC-03) --------------------------------------------------

pdt_case_7924_current_translation_passes() {
  log_info "Test: a current sibling passes; --source-hash is the body hash (TEST-7924)..."
  local dir out err code got want crlf
  dir=$(pdt_new_fixture t7924 yes "$PDT_DOC") || return
  echo "An extra paragraph of user-facing text." >> "$dir/$PDT_DOC"
  want=$(pdt_body_hash "$dir/$PDT_DOC")
  out="$TEST_DIR/t7924.out"; err="$TEST_DIR/t7924.err"
  code=0
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/product-doc-check.mjs --source-hash "$PDT_DOC" > "$out" 2> "$err" ) || code=$?
  [[ "$code" == "0" ]] || log_fail "TEST-7924: --source-hash expected exit 0, got $code: $(cat "$err")"
  got=$(cut -d' ' -f1 < "$out")
  [[ "$got" == "$want" ]] || log_fail "TEST-7924: --source-hash printed '$got', the body hash is '$want'"
  crlf="$TEST_DIR/t7924-crlf.md"
  node -e 'const fs=require("fs");fs.writeFileSync(process.argv[2], fs.readFileSync(process.argv[1],"utf8").replace(/\n/g,"\r\n"))' "$dir/$PDT_DOC" "$crlf"
  code=0
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/product-doc-check.mjs --source-hash "$crlf" > "$out" 2> "$err" ) || code=$?
  got=$(cut -d' ' -f1 < "$out")
  [[ "$code" == "0" && "$got" == "$want" ]] || log_fail "TEST-7924: a CRLF copy hashes '$got' (exit $code), want '$want'"

  pdt_write_sibling "$dir/$PDT_SIB" widget-board cs "$want"
  git -C "$dir" add "$PDT_DOC" "$PDT_SIB" || { log_fail "TEST-7924: stage failed"; return; }
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "0" ]] || log_fail "TEST-7924: current sibling, check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -qF "translation" "$out" && log_fail "TEST-7924: a current sibling produced a translation finding: $(cat "$out")"
  "$PDT_GREP" -q '^PASS widget-board' "$out" || log_fail "TEST-7924: no PASS line: $(cat "$out")"

  pdt_write_sibling "$dir/$PDT_SIB" widget-board de "$want"
  git -C "$dir" add "$PDT_SIB" || { log_fail "TEST-7924: stage failed"; return; }
  # shellcheck disable=SC2086
  code=$(pdd_run_check "$dir" "$out" "$err" $PDT_CHECK)
  [[ "$code" == "3" ]] || log_fail "TEST-7924: wrong lang, expected exit 3, got $code: $(cat "$out")"
  "$PDT_GREP" -qF "invalid translation: $PDT_SIB" "$out" || log_fail "TEST-7924: no invalid-translation line: $(cat "$out")"

  pdt_write_sibling "$dir/$PDT_SIB" widget-board cs "$want"
  git -C "$dir" add "$PDT_SIB" || { log_fail "TEST-7924: stage failed"; return; }
  # shellcheck disable=SC2086
  code=$(pdd_run_close "$dir" "$out" "$err" $PDT_CLOSE)
  [[ "$code" == "0" ]] || log_fail "TEST-7924: current sibling, close expected exit 0, got $code: $(cat "$err")"
  "$PDT_GREP" -qF "translation" "$err" && log_fail "TEST-7924: the close reported a translation finding: $(cat "$err")"
  log_pass "A sibling carrying the body hash passes the check and the close; a wrong lang is invalid (TEST-7924)"
}

# --- TEST-7925 (Spec-AC-04) --------------------------------------------------

pdt_case_7925_no_config_downstream_unchanged() {
  log_info "Test: a downstream aai-sync install without translation config is unchanged (TEST-7925)..."
  local t="$TEST_DIR/t7925" out="$TEST_DIR/t7925.out" err="$TEST_DIR/t7925.err" code before after
  [[ -n "$t" && "$t" == /* ]] || return
  mkdir -p "$t" || { log_fail "TEST-7925: mkdir failed"; return; }
  git -C "$t" init -q || { log_fail "TEST-7925: git init failed"; return; }
  git -C "$t" symbolic-ref HEAD refs/heads/main || { log_fail "TEST-7925: symbolic-ref failed"; return; }
  git -C "$t" config user.email test@example.com && git -C "$t" config user.name test || { log_fail "TEST-7925: git identity failed"; return; }
  code=0
  bash "$PROJECT_ROOT/.aai/scripts/aai-sync.sh" "$t" --profile extended > "$out" 2>&1 || code=$?
  [[ "$code" == "0" ]] || { log_fail "TEST-7925: aai-sync exited $code: $(tail -n 5 "$out")"; return; }
  mkdir -p "$t/docs/issues" "$t/docs/specs" "$t/docs/product" "$t/docs/ai" || return
  [[ -f "$t/docs/ai/EVENTS.jsonl" ]] || : > "$t/docs/ai/EVENTS.jsonl"
  pdd_write_intake "$t/docs/issues/CHANGE-0001-widget-board.md" widget-board true widget-board || return
  pdd_write_spec "$t/docs/specs/SPEC-0001-widget-board.md" widget-board-spec true "$PDT_DOC" || return
  pdd_write_product_doc "$t/$PDT_DOC" widget-board || return
  pdd_write_product_doc "$t/$PDT_SIB" widget-board-cs || return
  if [[ -f "$t/docs/ai/project-config.yaml" ]] && "$PDT_GREP" -qE 'translations|sibling_pattern|canonical_lang' "$t/docs/ai/project-config.yaml"; then
    log_fail "TEST-7925: the install seeded translation config"; return
  fi
  git -C "$t" add -A && git -C "$t" commit -q -m "downstream" || { log_fail "TEST-7925: commit failed"; return; }
  echo "A downstream edit." >> "$t/$PDT_DOC"
  git -C "$t" add "$PDT_DOC" || return

  before=$(git -C "$t" status --porcelain)
  code=0
  ( cd "$t" && env -u AAI_ROLE node .aai/scripts/product-doc-check.mjs --ref widget-board --spec widget-board-spec > "$out" 2> "$err" ) || code=$?
  [[ "$code" == "0" ]] || log_fail "TEST-7925: check expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -qiF "translation" "$out" "$err" && log_fail "TEST-7925: the check printed a translation line without config: $(cat "$out")"
  code=0
  ( cd "$t" && env -u AAI_ROLE node .aai/scripts/docs-audit.mjs --product-coverage > "$out" 2> "$err" ) || code=$?
  [[ "$code" == "0" ]] || log_fail "TEST-7925: --product-coverage expected exit 0, got $code: $(cat "$err")"
  "$PDT_GREP" -qiF "translation" "$out" && log_fail "TEST-7925: the coverage report has a translation section without config: $(cat "$out")"
  after=$(git -C "$t" status --porcelain)
  [[ "$before" == "$after" ]] || log_fail "TEST-7925: the read-only check and report changed the tree: before '$before' after '$after'"

  ( cd "$t" && env -u AAI_ROLE node .aai/scripts/generate-docs-index.mjs > "$out" 2> "$err" ) || log_fail "TEST-7925: generate-docs-index failed: $(cat "$err")"
  "$PDT_GREP" -qF "$PDT_SIB" "$t/docs/INDEX.md" || log_fail "TEST-7925: without config the INDEX no longer lists $PDT_SIB"
  ( cd "$t" && env -u AAI_ROLE node .aai/scripts/generate-overview.mjs > "$out" 2> "$err" ) || log_fail "TEST-7925: generate-overview failed: $(cat "$err")"
  "$PDT_GREP" -qF "translationCoverage" "$t/docs/ai/overview-data.json" && log_fail "TEST-7925: overview data gained translationCoverage without config"

  code=0
  ( cd "$t" && env -u AAI_ROLE node .aai/scripts/product-doc-check.mjs --source-hash "$PDT_DOC" > "$out" 2> "$err" ) || code=$?
  [[ "$code" == "0" ]] && "$PDT_GREP" -qE '^[0-9a-f]{64}  ' "$out" \
    || log_fail "TEST-7925: the installed layer has no working --source-hash (exit $code): $(cat "$out") $(cat "$err")"
  log_pass "An aai-sync install without translation config prints, lists and writes exactly what it did before (TEST-7925)"
}

# --- TEST-7926 (Spec-AC-05) --------------------------------------------------

pdt_case_7926_siblings_not_capabilities() {
  log_info "Test: siblings are not docs of their own (TEST-7926)..."
  local dir="$TEST_DIR/t7926" out="$TEST_DIR/t7926.out" err="$TEST_DIR/t7926.err" code
  [[ -n "$dir" && "$dir" == /* ]] || return
  pdd_ensure_base || { log_fail "TEST-7926: base fixture setup failed"; return; }
  cp -R "$TEST_DIR/base" "$dir" || { log_fail "TEST-7926: fixture copy failed"; return; }
  pdt_write_config "$dir" cs
  pdd_write_product_doc "$dir/$PDT_DOC" widget-board || return
  pdt_write_sibling "$dir/$PDT_SIB" widget-board cs "$(pdt_body_hash "$dir/$PDT_DOC")"
  printf '%s\n' '{"v":1,"ts":"2026-12-01T00:00:00Z","actor":"t","event":"work_item_closed","ref":"widget-board","payload":{"product_doc_path":"docs/product/widget-board.md"}}' > "$dir/docs/ai/EVENTS.jsonl"
  printf '# User guide\n\n<!-- AAI:USERGUIDE-ROLLUP:BEGIN (auto-generated by generate-userguide-rollup.mjs, do not edit by hand) -->\n<!-- AAI:USERGUIDE-ROLLUP:END -->\n' > "$dir/docs/USER_GUIDE.md"
  git -C "$dir" add -A && git -C "$dir" commit -q -m "docs" || { log_fail "TEST-7926: commit failed"; return; }

  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/generate-docs-index.mjs > "$out" 2> "$err" ) || log_fail "TEST-7926: generate-docs-index failed: $(cat "$err")"
  "$PDT_GREP" -qF "| $PDT_DOC |" "$dir/docs/INDEX.md" || log_fail "TEST-7926: INDEX does not list the canonical doc"
  "$PDT_GREP" -qF "$PDT_SIB" "$dir/docs/INDEX.md" && log_fail "TEST-7926: INDEX lists the sibling"
  code=0
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/docs-audit.mjs --check --strict > "$out" 2> "$err" ) || code=$?
  [[ "$code" == "0" ]] || log_fail "TEST-7926: docs-audit --check --strict expected exit 0, got $code: $(cat "$out") $(cat "$err")"
  "$PDT_GREP" -qF "widget-board.cs" "$out" "$err" && log_fail "TEST-7926: docs-audit names the sibling: $(cat "$out")"
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/generate-userguide-rollup.mjs > "$out" 2> "$err" ) || log_fail "TEST-7926: rollup failed: $(cat "$err")"
  "$PDT_GREP" -qF "widget-board.cs" "$out" "$dir/docs/USER_GUIDE.md" && log_fail "TEST-7926: the USER_GUIDE rollup names the sibling: $(cat "$out")"
  "$PDT_GREP" -qF "product/widget-board.md" "$dir/docs/USER_GUIDE.md" || log_fail "TEST-7926: the USER_GUIDE rollup lost the canonical doc"
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/docs-audit.mjs --product-coverage > "$out" 2> "$err" ) || log_fail "TEST-7926: --product-coverage failed"
  "$PDT_GREP" -qE '^\| widget-board\.cs' "$out" && log_fail "TEST-7926: the coverage report has a sibling row: $(cat "$out")"
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/generate-overview.mjs > "$out" 2> "$err" ) || log_fail "TEST-7926: generate-overview failed: $(cat "$err")"
  node -e '
    const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const bad = (j.productCoverage || []).filter((r) => /\.cs\b/.test(r.capability) || /\.cs\.md$/.test(r.path || ""));
    process.exit(bad.length ? 1 : 0);
  ' "$dir/docs/ai/overview-data.json" || log_fail "TEST-7926: overview productCoverage has a sibling row"
  "$PDT_GREP" -qF "$PDT_SIB" "$dir/docs/ai/overview.html" && log_fail "TEST-7926: overview.html names the sibling path"
  log_pass "Siblings stay out of the INDEX, the audit, the USER_GUIDE rollup, the coverage rows and the overview (TEST-7926)"
}

# --- TEST-7927 (Spec-AC-06) --------------------------------------------------

pdt_case_7927_per_language_coverage() {
  log_info "Test: per-language coverage in the report and the overview (TEST-7927)..."
  local dir="$TEST_DIR/t7927" out="$TEST_DIR/t7927.out" err="$TEST_DIR/t7927.err" code p
  [[ -n "$dir" && "$dir" == /* ]] || return
  pdd_ensure_base || { log_fail "TEST-7927: base fixture setup failed"; return; }
  cp -R "$TEST_DIR/base" "$dir" || { log_fail "TEST-7927: fixture copy failed"; return; }
  pdt_write_config "$dir" "cs, de"
  for p in alpha beta gamma; do pdd_write_product_doc "$dir/docs/product/$p.md" "$p" || return; done
  pdt_write_sibling "$dir/docs/product/alpha.cs.md" alpha cs "$(pdt_body_hash "$dir/docs/product/alpha.md")"
  pdt_write_sibling "$dir/docs/product/beta.cs.md" beta cs "$(pdt_body_hash "$dir/docs/product/alpha.md")"
  pdt_write_sibling "$dir/docs/product/beta.de.md" beta de "$(pdt_body_hash "$dir/docs/product/beta.md")"
  git -C "$dir" add -A && git -C "$dir" commit -q -m "docs" || { log_fail "TEST-7927: commit failed"; return; }
  code=0
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/docs-audit.mjs --product-coverage > "$out" 2> "$err" ) || code=$?
  [[ "$code" == "0" ]] || log_fail "TEST-7927: --product-coverage expected exit 0, got $code: $(cat "$err")"
  "$PDT_GREP" -qF '# Translation coverage (canonical en)' "$out" || log_fail "TEST-7927: no translation coverage heading: $(cat "$out")"
  "$PDT_GREP" -qxF '| docs/product/beta.md | stale | current |' "$out" || log_fail "TEST-7927: beta row wrong: $(cat "$out")"
  "$PDT_GREP" -qxF 'translation coverage cs: 3 product docs, 1 current, 1 stale, 1 missing' "$out" || log_fail "TEST-7927: cs summary wrong: $(cat "$out")"
  "$PDT_GREP" -qxF 'translation coverage de: 3 product docs, 1 current, 0 stale, 2 missing' "$out" || log_fail "TEST-7927: de summary wrong: $(cat "$out")"
  "$PDT_GREP" -qF 'alpha.cs.md' "$out" && log_fail "TEST-7927: the report lists a sibling path"
  ( cd "$dir" && env -u AAI_ROLE node .aai/scripts/generate-overview.mjs > "$out" 2> "$err" ) || log_fail "TEST-7927: generate-overview failed: $(cat "$err")"
  local got
  got=$(node -e '
    const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const s = (j.translationCoverage || {}).summary || {};
    const f = (l) => s[l] ? [l, s[l].docs, s[l].current, s[l].stale, s[l].missing].join(":") : l + ":none";
    process.stdout.write(f("cs") + "," + f("de"));
  ' "$dir/docs/ai/overview-data.json")
  [[ "$got" == "cs:3:1:1:1,de:3:1:0:2" ]] || log_fail "TEST-7927: overview translationCoverage summary is '$got'"
  "$PDT_GREP" -qF 'Translation coverage' "$dir/docs/ai/overview.html" || log_fail "TEST-7927: overview.html has no Translation coverage section"
  "$PDT_GREP" -qF 'beta.cs.md' "$dir/docs/ai/overview.html" && log_fail "TEST-7927: overview.html names a sibling path"
  log_pass "Coverage report and overview carry per-language current, stale and missing counts (TEST-7927)"
}

# --- TEST-7928 (Spec-AC-07) --------------------------------------------------

# pdt_cfg_status <yaml text> -> prints "<status>|<json of productDocs>"
pdt_cfg_status() {
  local d="$TEST_DIR/t7928-cfg"
  [[ -n "$d" && "$d" == /* ]] || return 1
  mkdir -p "$d/docs/ai" || return 1
  printf '%s\n' "$1" > "$d/docs/ai/project-config.yaml"
  node --input-type=module -e '
    const { loadProjectConfig } = await import(process.argv[1]);
    const c = loadProjectConfig(process.argv[2]);
    process.stdout.write(c.status + "|" + JSON.stringify(c.productDocs));
  ' "$PROJECT_ROOT/.aai/scripts/lib/project-config.mjs" "$d"
}

pdt_case_7928_config_keys_parse() {
  log_info "Test: the translation config keys parse and reject (TEST-7928)..."
  local got
  got=$(pdt_cfg_status 'product_docs:
  canonical_lang: en
  translations: [cs, de]
  sibling_pattern: "{capability}.{lang}.md"
  translations_gate: report-only')
  [[ "$got" == 'ok|{"userVisiblePaths":[],"canonicalLang":"en","translations":["cs","de"],"siblingPattern":"{capability}.{lang}.md","translationsGate":"report-only"}' ]] \
    || log_fail "TEST-7928: inline form read '$got'"
  got=$(pdt_cfg_status 'product_docs:
  translations:
    - cs
  sibling_pattern: {capability}_{lang}.md
  translations_gate: enforce')
  [[ "$got" == 'ok|{"userVisiblePaths":[],"canonicalLang":"en","translations":["cs"],"siblingPattern":"{capability}_{lang}.md","translationsGate":"enforce"}' ]] \
    || log_fail "TEST-7928: block form read '$got'"
  got=$(pdt_cfg_status 'product_docs:
  user_visible_paths: [src/ui/**]')
  [[ "$got" == 'ok|{"userVisiblePaths":["src/ui/**"],"canonicalLang":"en","translations":[],"siblingPattern":"{capability}.{lang}.md","translationsGate":"enforce"}' ]] \
    || log_fail "TEST-7928: defaults read '$got'"
  local bad
  for bad in '  translation: [cs]' \
             '  canonical_lang: en
  translations: [en]' \
             '  translations: [Czech]' \
             '  translations: [cs, cs]' \
             '  translations: [cs]
  sibling_pattern: "{capability}.md"' \
             '  translations: [cs]
  sibling_pattern: "{lang}/{capability}.md"' \
             '  translations: [cs]
  sibling_pattern: "{capability}-{lang}.md"' \
             '  translations: [cs]
  translations_gate: strict' \
             '  translations: [pt, pt-br]
  sibling_pattern: "{lang}-{capability}.translation.md"' \
             '  translations: [cs]
  sibling_pattern: "{capability}.x{lang}.md"'; do
    got=$(pdt_cfg_status "product_docs:
$bad")
    [[ "$got" == malformed\|* ]] || log_fail "TEST-7928: expected malformed for '$bad', got '$got'"
  done
  log_pass "The four translation keys parse in both list forms and every invalid value marks the file malformed (TEST-7928)"
}

# --- TEST-7929 (Spec-AC-08) --------------------------------------------------

pdt_case_7929_product_doc_step_writes_translations() {
  log_info "Test: SKILL_PR step 3c and PRODUCT_TEMPLATE carry the translation step (TEST-7929)..."
  local pr="$PROJECT_ROOT/.aai/SKILL_PR.prompt.md" tpl="$PROJECT_ROOT/.aai/templates/PRODUCT_TEMPLATE.md" step
  step=$(awk '/^3c\. PRODUCT DOCS/{f=1} /^4c\. CLOSE BEFORE PUSH/{f=0} f' "$pr")
  local w
  for w in 'product_docs.translations' 'translation_of' 'source_sha256' 'product-doc-check.mjs --source-hash'; do
    "$PDT_GREP" -qF -- "$w" <<<"$step" || log_fail "TEST-7929: SKILL_PR step 3c does not name '$w'"
  done
  for w in 'translation_of' 'sibling_pattern' 'source_sha256'; do
    "$PDT_GREP" -qF -- "$w" "$tpl" || log_fail "TEST-7929: PRODUCT_TEMPLATE does not name '$w'"
  done
  log_pass "SKILL_PR step 3c writes every configured translation with its frontmatter; PRODUCT_TEMPLATE names it (TEST-7929)"
}

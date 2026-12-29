#!/usr/bin/env bash
#
# Test: aai-legacy-migrations
# (docs/specs/SPEC-0273-spec-retire-legacy-migrations.md, TEST-3380..3402)
#
# migrate-state-to-local is one Node module (.aai/scripts/migrate-state-to-local.mjs)
# behind thin launchers. The other retired scripts (aai-canonicalize with its skill,
# migrate-yaml-to-jsonl, autonomous-loop, pre-commit-checks.ps1) are deleted
# (spec-delete-retired-launchers): TEST-3392 and TEST-9871 keep them gone. Every case
# here works in fresh mktemp fixtures; nothing touches the repository checkout.
#
# bash 3.2 compatible (no ${var^^}, no declare -A).
#
# Usage:
#   bash tests/skills/test-aai-legacy-migrations.sh                       # run all
#   bash tests/skills/test-aai-legacy-migrations.sh test_3380_pure
#
# Exit codes: 0 pass | 1 fail | 42 skipped (missing deps)

set -euo pipefail

TEST_NAME="aai-legacy-migrations"
TEST_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
MJS="$PROJECT_ROOT/.aai/scripts/migrate-state-to-local.mjs"
NODE_TEST="$PROJECT_ROOT/tests/skills/lib/migrate-state-to-local.test.mjs"
SH_LAUNCHER="$PROJECT_ROOT/.aai/scripts/migrate-state-to-local.sh"
PS1_LAUNCHER="$PROJECT_ROOT/.aai/scripts/migrate-state-to-local.ps1"
PESTER_FILE="$PROJECT_ROOT/tests/skills/legacy-migrations.Tests.ps1"
D2_LINE="migrate-state-to-local: refused - node not found in PATH or migrate-state-to-local.mjs missing; nothing was changed. Install Node.js 22 or later (https://nodejs.org/) and re-run."

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then echo "INFO: keeping fixture at $TEST_DIR"; return 0; fi
  if [[ -n "${TEST_DIR:-}" && -d "$TEST_DIR" ]]; then rm -rf "$TEST_DIR"; fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  log_info "Checking dependencies..."
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  log_pass "Dependencies checked"
}

setup_fixture() {
  TEST_DIR="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/aai-legacy-migrations-suite.XXXXXX")" && pwd -P)"
}

# run_node_tests <TEST id>: the module and node test file must exist; cases named with the id must
# pass; zero passing tests is a failure (a pattern that matches nothing is not a pass).
run_node_tests() {
  local id="$1" out rc=0
  [[ -f "$MJS" ]] || log_fail "$id: .aai/scripts/migrate-state-to-local.mjs does not exist"
  [[ -f "$NODE_TEST" ]] || log_fail "$id: tests/skills/lib/migrate-state-to-local.test.mjs does not exist"
  out="$(env -u AAI_ROLE node --test --test-name-pattern "$id" "$NODE_TEST" 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test exited $rc"; }
  [[ "$out" =~ pass\ [1-9] ]] || { printf '%s\n' "$out" >&2; log_fail "$id: node --test reported zero passing tests for the pattern"; }
}

test_3380_pure() {
  run_node_tests TEST-3380
  log_pass "TEST-3380: IGNORE_PATTERNS, parseArgs, missingPatterns and gitignoreAppend follow D1"
}

test_3381_effects() {
  run_node_tests TEST-3381
  log_pass "TEST-3381: a legacy fixture is migrated once and a second run is a byte-identical no-op"
}

test_3382_refusals_dry_run() {
  run_node_tests TEST-3382
  log_pass "TEST-3382: every refusal carries its D1 text and exit code, and a dry run changes nothing"
}

# need_tool <TEST id> <tool>: 0 when present; fail on CI when absent; named SKIP-CASE otherwise.
need_tool() {
  command -v "$2" >/dev/null 2>&1 && return 0
  [[ -z "${CI:-}" ]] || log_fail "$1: $2 is required on CI but is not on PATH"
  echo "SKIP-CASE: $1 needs $2, which is not installed here"
  return 1
}

# make_legacy <dir>: a clean committed legacy fixture (CRLF .gitignore, tracked runtime state).
make_legacy() {
  local d="$1"
  mkdir -p "$d/docs/ai/tdd/x" "$d/docs/ai/loop"
  printf 'node_modules\r\n' > "$d/.gitignore"
  echo x > "$d/docs/ai/STATE.yaml"; echo x > "$d/docs/ai/LOOP_TICKS.jsonl"
  echo x > "$d/docs/ai/tdd/.gitkeep"; echo x > "$d/docs/ai/tdd/x/red.log"; echo x > "$d/docs/ai/loop/a.txt"
  git -C "$d" init -q
  git -C "$d" config user.email fixture@example.invalid
  git -C "$d" config user.name fixture
  git -C "$d" config commit.gpgsign false
  git -C "$d" add -A
  git -C "$d" commit -q -m legacy
}

# launcher_problems <file> <sh|ps1>: prints problems of one migrate-state launcher (empty when clean).
launcher_problems() {
  node -e '
    const fs = require("fs");
    const [file, kind] = process.argv.slice(1);
    const buf = fs.readFileSync(file);
    const s = buf.toString("latin1");
    const bad = [];
    if (buf.some((b) => b > 0x7e || (b < 0x20 && b !== 10 && b !== 13 && b !== 9))) bad.push("non-ASCII byte");
    if (s.split("\n").length - (s.endsWith("\n") ? 1 : 0) > 20) bad.push("more than 20 lines");
    if (!s.includes("migrate-state-to-local.mjs")) bad.push("does not name migrate-state-to-local.mjs");
    if (kind === "sh") {
      if (s.split("\n")[0] !== "#!/bin/sh") bad.push("first line is not #!/bin/sh");
      if (s.includes("[[")) bad.push("holds [[");
      if (s.includes("BASH_SOURCE")) bad.push("holds BASH_SOURCE");
    }
    for (const w of ["rm --cached", "ls-files", ".gitignore", "EVENTS.jsonl", "UNTRACK", "docs/ai/"]) {
      if (s.includes(w)) bad.push("holds forbidden string " + w);
    }
    process.stdout.write(bad.join("; "));
  ' "$1" "$2"
}

test_3385_launchers_thin() {
  local out mode ctl
  out="$(launcher_problems "$SH_LAUNCHER" sh)"; [[ -z "$out" ]] || log_fail "TEST-3385: sh launcher: $out"
  out="$(launcher_problems "$PS1_LAUNCHER" ps1)"; [[ -z "$out" ]] || log_fail "TEST-3385: ps1 launcher: $out"
  mode="$(git -C "$PROJECT_ROOT" ls-files -s -- .aai/scripts/migrate-state-to-local.sh | cut -d' ' -f1)"
  [[ "$mode" == 100755 ]] || log_fail "TEST-3385: sh launcher git mode is '$mode', not 100755"
  ctl="$TEST_DIR/ctl.sh"
  { cat "$SH_LAUNCHER"; echo 'git rm --cached x'; } > "$ctl"
  out="$(launcher_problems "$ctl" sh)"
  [[ "$out" == *"rm --cached"* ]] || log_fail "TEST-3385: positive control: a launcher holding rm --cached was not reported"
  log_pass "TEST-3385: both migrate-state launchers are thin, ASCII, POSIX (sh) and hold no migration logic"
}

# assert_refused <TEST id> <label> <stdout file> <stderr file> <rc> <fixture>
assert_refused() {
  local id="$1" label="$2" so="$3" se="$4" rc="$5" fx="$6"
  [[ "$rc" == 1 ]] || log_fail "$id: $label exited $rc, expected 1"
  [[ ! -s "$so" ]] || log_fail "$id: $label wrote to stdout"
  [[ "$(cat "$se")" == "$D2_LINE" ]] || log_fail "$id: $label stderr was: $(cat "$se")"
  [[ -z "$(git -C "$fx" status --porcelain)" ]] || log_fail "$id: $label changed the fixture"
  [[ "$(od -An -c "$fx/.gitignore" | tr -d ' \n')" == "node_modules\r\n" ]] || log_fail "$id: $label changed .gitignore"
}

test_3386_refusal_no_node() {
  local fx="$TEST_DIR/refuse fx" bin="$TEST_DIR/nonode-bin" sh_path sh rc so se copy
  mkdir -p "$fx" "$bin"
  make_legacy "$fx"
  ln -sf "$(command -v git)" "$bin/git"; ln -sf "$(command -v dirname)" "$bin/dirname"
  so="$TEST_DIR/r.out"; se="$TEST_DIR/r.err"
  for sh in bash sh dash; do
    sh_path="$(command -v "$sh")" || { echo "SKIP-CASE: TEST-3386 needs $sh"; continue; }
    rc=0; ( cd "$fx" && PATH="$bin" "$sh_path" "$SH_LAUNCHER" "$fx" ) >"$so" 2>"$se" || rc=$?
    assert_refused TEST-3386 "sh launcher under $sh without node" "$so" "$se" "$rc" "$fx"
  done
  copy="$TEST_DIR/nomodule"; mkdir -p "$copy"; cp "$SH_LAUNCHER" "$copy/migrate-state-to-local.sh"
  rc=0; ( cd "$fx" && sh "$copy/migrate-state-to-local.sh" "$fx" ) >"$so" 2>"$se" || rc=$?
  assert_refused TEST-3386 "sh launcher copy without the module" "$so" "$se" "$rc" "$fx"
  if need_tool TEST-3386 pwsh; then
    cp "$PS1_LAUNCHER" "$copy/migrate-state-to-local.ps1"
    rc=0; ( cd "$fx" && pwsh -NoProfile -File "$copy/migrate-state-to-local.ps1" -TargetRoot "$fx" ) >"$so" 2>"$se" || rc=$?
    assert_refused TEST-3386 "ps1 launcher copy without the module" "$so" "$se" "$rc" "$fx"
  fi
  log_pass "TEST-3386: without node or without the module each launcher prints the D2 refusal, exits 1 and changes nothing"
}

# assert_migrated <TEST id> <label> <fixture>: the Spec-AC-02 effects on a launcher-migrated fixture.
assert_migrated() {
  local id="$1" label="$2" fx="$3" tracked n
  tracked="$(git -C "$fx" ls-files | sort | tr '\n' ' ')"
  [[ "$tracked" == ".gitignore docs/ai/tdd/.gitkeep " ]] || log_fail "$id: $label tracked set is: $tracked"
  n="$(grep -c -E '^(!?docs/ai/|docs/INDEX.audit.md)' "$fx/.gitignore" || true)"
  [[ "$n" == 16 ]] || log_fail "$id: $label .gitignore holds $n runtime entries, expected 16"
  [[ -f "$fx/docs/ai/EVENTS.jsonl" && ! -s "$fx/docs/ai/EVENTS.jsonl" ]] || log_fail "$id: $label EVENTS.jsonl is missing or not empty"
}

test_3387_sh_launcher_e2e() {
  local base="$TEST_DIR/e2e space" src sh sh_path fx so rc
  mkdir -p "$base"
  src="$base/src"; mkdir -p "$src"; make_legacy "$src"
  so="$TEST_DIR/e.out"
  for sh in bash sh dash; do
    sh_path="$(command -v "$sh")" || { echo "SKIP-CASE: TEST-3387 needs $sh"; continue; }
    fx="$base/arg-$sh"; cp -R "$src" "$fx"
    rc=0; ( cd "$TEST_DIR" && "$sh_path" "$SH_LAUNCHER" "$fx" ) >"$so" 2>&1 || rc=$?
    [[ "$rc" == 0 ]] || { cat "$so" >&2; log_fail "TEST-3387: $sh with an argument exited $rc"; }
    grep -qxF "Target: $fx" "$so" || log_fail "TEST-3387: $sh with an argument did not print Target: $fx"
    assert_migrated TEST-3387 "$sh with an argument" "$fx"
    fx="$base/cwd-$sh"; cp -R "$src" "$fx"
    rc=0; ( cd "$fx" && "$sh_path" "$SH_LAUNCHER" ) >"$so" 2>&1 || rc=$?
    [[ "$rc" == 0 ]] || { cat "$so" >&2; log_fail "TEST-3387: $sh with no argument exited $rc"; }
    grep -qxF "Target: $fx" "$so" || log_fail "TEST-3387: $sh with no argument did not print Target: $fx"
    assert_migrated TEST-3387 "$sh with no argument" "$fx"
  done
  fx="$base/dry"; cp -R "$src" "$fx"
  rc=0; ( cd "$TEST_DIR" && sh "$SH_LAUNCHER" "$fx" --dry-run ) >"$so" 2>&1 || rc=$?
  [[ "$rc" == 0 ]] || log_fail "TEST-3387: --dry-run exited $rc"
  grep -qxF 'Dry-run only. Re-run without the dry-run flag to apply.' "$so" || log_fail "TEST-3387: --dry-run was not forwarded to the module"
  [[ -z "$(git -C "$fx" status --porcelain)" && ! -e "$fx/docs/ai/EVENTS.jsonl" ]] || log_fail "TEST-3387: --dry-run changed the fixture"
  log_pass "TEST-3387: the sh launcher migrates a fixture in a path with a space under bash, sh and dash, with and without an argument, and forwards --dry-run"
}

test_3383_hostile_names() {
  run_node_tests TEST-3383
  log_pass "TEST-3383: hostile tracked names are untracked literally, run no command and keep .gitkeep tracked"
}

test_3402_refused_name() {
  run_node_tests TEST-3402
  log_pass "TEST-3402: a name git refuses to remove (git~1, non-UTF-8) exits 1 with the index unchanged and no untracked claim"
}

test_3384_rm_failure() {
  run_node_tests TEST-3384
  log_pass "TEST-3384: a failing git rm prints the D1 error, exits 1 and writes nothing else"
}

test_3388_pester() {
  [[ -f "$PESTER_FILE" ]] || log_fail "TEST-3388: tests/skills/legacy-migrations.Tests.ps1 does not exist"
  need_tool TEST-3388 pwsh || return 0
  local has out rc=0
  has="$(pwsh -NoProfile -Command 'if (Get-Module Pester -ListAvailable | Where-Object { $_.Version.Major -ge 5 }) { "yes" } else { "no" }' 2>/dev/null || echo no)"
  if [[ "$has" != yes ]]; then
    echo "SKIP-CASE: TEST-3388 needs Pester 5 (the ps1-quality gate job is the authoritative runner)"
    return 0
  fi
  out="$(env -u AAI_ROLE PESTER_FILE="$PESTER_FILE" pwsh -NoProfile -Command '
    $cfg = New-PesterConfiguration
    $cfg.Run.Path = $env:PESTER_FILE
    $cfg.Run.PassThru = $true
    $cfg.Output.Verbosity = "Normal"
    $r = Invoke-Pester -Configuration $cfg
    Write-Host "PESTER-RESULT: Total=$($r.TotalCount) Passed=$($r.PassedCount) Failed=$($r.FailedCount) Skipped=$($r.SkippedCount)"
    if ($r.FailedCount -gt 0 -or $r.SkippedCount -gt 0 -or $r.TotalCount -lt 5) { exit 1 }
    exit 0
  ' 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" >&2; log_fail "TEST-3388: legacy-migrations.Tests.ps1 failed, skipped a case or ran fewer than 5 cases (rc=$rc)"; }
  log_pass "TEST-3388: legacy-migrations.Tests.ps1 passes with no skip under pwsh ($(printf '%s\n' "$out" | sed -n 's/^PESTER-RESULT: //p'))"
}

test_3396_doctor_seam() {
  local fx="$TEST_DIR/doctor fx" out rc=0 f
  mkdir -p "$fx/docs/ai" "$fx/.aai"
  cp -R "${AAI_LM_SCRIPTS:-$PROJECT_ROOT/.aai/scripts}" "$fx/.aai/scripts"
  echo x > "$fx/docs/ai/STATE.yaml"
  printf 'docs/ai/STATE.yaml\n' > "$fx/.gitignore"
  git -C "$fx" init -q
  git -C "$fx" config user.email fixture@example.invalid
  git -C "$fx" config user.name fixture
  git -C "$fx" config commit.gpgsign false
  git -C "$fx" add -A -f
  git -C "$fx" commit -q -m legacy
  out="$(node "$fx/.aai/scripts/aai-doctor.mjs" --root "$fx" 2>&1)" || true
  [[ "$out" == *INCONSISTENT* && "$out" == *migrate-state-to-local.sh* ]] || { printf '%s\n' "$out" >&2; log_fail "TEST-3396: the doctor did not report INCONSISTENT naming migrate-state-to-local.sh"; }
  ( cd "$fx" && bash .aai/scripts/migrate-state-to-local.sh ) >/dev/null 2>&1 || log_fail "TEST-3396: the named launcher failed"
  git -C "$fx" add .gitignore docs/ai/EVENTS.jsonl
  git -C "$fx" commit -q -m migrate
  out="$(node "$fx/.aai/scripts/aai-doctor.mjs" --root "$fx" 2>&1)" || true
  [[ "$out" != *migrate-state-to-local* ]] || { printf '%s\n' "$out" >&2; log_fail "TEST-3396: the doctor still names migrate-state-to-local after the migration"; }
  for f in .aai/scripts/aai-doctor.mjs README.md; do
    [[ "$(git -C "$PROJECT_ROOT" show "f324b66f:$f" | grep -F migrate-state-to-local)" == "$(grep -F migrate-state-to-local "$PROJECT_ROOT/$f")" ]] \
      || log_fail "TEST-3396: the migrate-state-to-local lines of $f differ from f324b66f"
  done
  # Re-homed (sync-on-node run 6a): the sync twins that carried the pointer lines are gone; the one pointer is the module
  # library's DR-14 line, which names both launchers of the migration (the bash form first, as the old bash twin printed it).
  for f in 'run bash .aai/scripts/migrate-state-to-local.sh (or powershell -NoProfile -File .aai/scripts/migrate-state-to-local.ps1) in the target project.'; do
    /usr/bin/grep -qF -- "$f" "$PROJECT_ROOT/.aai/scripts/lib/gitignore-block.mjs" || log_fail "TEST-3396: lib/gitignore-block.mjs lacks the DR-14 pointer line"
  done
  log_pass "TEST-3396: the doctor names the launcher, the launcher clears the finding, and the caller lines equal f324b66f (the sync pointer is the module library's DR-14 line)"
}

# The deleted files and the skill trees that held the wrapper of the deleted prompt.
DELETED_SCRIPTS="autonomous-loop.sh autonomous-loop.ps1 aai-canonicalize.sh aai-canonicalize.ps1 migrate-yaml-to-jsonl.sh migrate-yaml-to-jsonl.ps1 pre-commit-checks.ps1"
DELETED_PROMPT=".aai/SKILL_CANONICALIZE.prompt.md"
WRAPPER_TREES=".claude/skills .agents/skills .codex/skills .gemini/skills"
# The last release that shipped the retired files (v2026.12.26).
LAST_RELEASE="a71abf9f58f04c063e8124711d2242416a39d25e"

# stale_names <newline list of tracked files> <root>: living tracked files that name a deleted file. Tests, the changelog and
# the documents under docs/ that record past work may name them.
# The list goes in on stdin: the tracked-file list outgrew Linux's 128 KiB cap on one argv string.
stale_names() {
  printf '%s' "$1" | node -e '
    const fs = require("fs");
    const [root] = process.argv.slice(1);
    const list = fs.readFileSync(0, "utf8");
    const re = /autonomous-loop|aai-canonicalize|SKILL_CANONICALIZE|migrate-yaml-to-jsonl|pre-commit-checks\.(ps1|\{sh,ps1\}|sh`?(\/| or )`?\.ps1)/;
    const keepDocs = new Set(["docs/USER_GUIDE.md", "docs/TECHNOLOGY.md", "docs/SKILL_CATALOG.html", "docs/skill-catalog-data.json", "docs/ai/docs-audit.yaml"]);
    const out = [];
    for (const f of list.split("\n").filter(Boolean)) {
      if ((f.startsWith("docs/") && !keepDocs.has(f)) || f.startsWith("tests/") || f === "CHANGELOG.md") continue;
      let t; try { t = fs.readFileSync(root + "/" + f, "utf8"); } catch { continue; }
      if (re.test(t)) out.push(f);
    }
    process.stdout.write(out.join(" "));
  ' "$2"
}

test_3392_deleted_and_unnamed() {
  local files out f t
  for f in $DELETED_SCRIPTS; do
    [[ ! -e "$PROJECT_ROOT/.aai/scripts/$f" ]] || log_fail "TEST-3392: .aai/scripts/$f still exists"
  done
  [[ ! -e "$PROJECT_ROOT/$DELETED_PROMPT" ]] || log_fail "TEST-3392: $DELETED_PROMPT still exists"
  for t in $WRAPPER_TREES; do
    [[ ! -e "$PROJECT_ROOT/$t/aai-canonicalize" ]] || log_fail "TEST-3392: $t/aai-canonicalize still exists"
  done
  files="$(git -C "$PROJECT_ROOT" ls-files)"
  out="$(stale_names "$files" "$PROJECT_ROOT")"
  [[ -z "$out" ]] || log_fail "TEST-3392: living files still name a deleted file: $out"
  for f in aai-canonicalize.sh autonomous-loop.ps1 pre-commit-checks.ps1; do
    printf 'see %s\n' "$f" > "$TEST_DIR/fixture-extra.md"
    out="$(stale_names "fixture-extra.md" "$TEST_DIR")"
    [[ "$out" == fixture-extra.md ]] || log_fail "TEST-3392: positive control: a fixture file naming $f was not reported"
  done
  log_pass "TEST-3392: the seven scripts, the prompt and the four wrappers are gone and no living file names one"
}

# dangling_wrappers <target>: installed skill wrappers of any tree whose prompt file is not in the target.
dangling_wrappers() {
  node -e '
    const fs = require("fs"), path = require("path");
    const [root, trees] = process.argv.slice(1);
    const out = [];
    let seen = 0;
    for (const tree of trees.split(" ")) {
      let names = []; try { names = fs.readdirSync(path.join(root, tree)); } catch { continue; }
      for (const n of names) {
        let t; try { t = fs.readFileSync(path.join(root, tree, n, "SKILL.md"), "utf8"); } catch { continue; }
        seen += 1;
        const m = /^Read the file `(\.aai\/[^`]+)`/m.exec(t);
        if (m && !fs.existsSync(path.join(root, m[1]))) out.push(tree + "/" + n);
      }
    }
    process.stdout.write(seen === 0 ? "no wrapper found at all" : out.join(" "));
  ' "$1" "$WRAPPER_TREES"
}

test_9871_update_from_last_release() {
  local old="$TEST_DIR/last-release" profile dst fresh out f t had
  if ! git -C "$PROJECT_ROOT" cat-file -e "$LAST_RELEASE^{commit}" 2>/dev/null; then
    [[ -z "${CI:-}" ]] || log_fail "TEST-9871: commit $LAST_RELEASE is not in this clone on CI"
    echo "SKIP-CASE: TEST-9871 needs commit $LAST_RELEASE in this clone"
    return 0
  fi
  mkdir -p "$old"
  git -C "$PROJECT_ROOT" archive "$LAST_RELEASE" | tar -xf - -C "$old"
  for profile in core extended; do
    dst="$TEST_DIR/update $profile"; fresh="$TEST_DIR/fresh $profile"
    mkdir -p "$dst" "$fresh"
    bash "$old/.aai/scripts/aai-sync.sh" "$dst" --profile "$profile" >/dev/null 2>&1 || log_fail "TEST-9871: installing the last release ($profile) failed"
    [[ -f "$dst/.claude/skills/aai-canonicalize/SKILL.md" ]] || log_fail "TEST-9871: the last release ($profile) installed no aai-canonicalize wrapper, so the case proves nothing"
    had=""
    for f in $DELETED_SCRIPTS; do if [[ -f "$dst/.aai/scripts/$f" ]]; then had="$had $f"; fi; done
    [[ "$had" == *autonomous-loop.sh* && "$had" == *pre-commit-checks.ps1* ]] || log_fail "TEST-9871: the last release ($profile) installed only these retired scripts:$had"
    out="$(bash "$PROJECT_ROOT/.aai/scripts/aai-sync.sh" "$dst" --profile "$profile" 2>&1)" || { printf '%s\n' "$out" | tail -n 15 >&2; log_fail "TEST-9871: the update ($profile) failed"; }
    for t in $WRAPPER_TREES; do
      [[ ! -e "$dst/$t/aai-canonicalize" ]] || log_fail "TEST-9871: $t/aai-canonicalize survived the update ($profile)"
      if grep -qsF 'aai-canonicalize' "$dst/$t/README.md"; then log_fail "TEST-9871: $t/README.md still lists aai-canonicalize ($profile)"; fi
    done
    [[ ! -e "$dst/$DELETED_PROMPT" ]] || log_fail "TEST-9871: the deleted prompt survived the update ($profile)"
    t="$(dangling_wrappers "$dst")"
    [[ -z "$t" ]] || log_fail "TEST-9871: wrappers without their prompt after the update ($profile): $t"
    for f in $had; do
      [[ -f "$dst/.aai/scripts/$f" ]] || log_fail "TEST-9871: the update ($profile) removed $f, which the sync leaves to the project"
      grep -qxF "  PRESERVE target-only script: .aai/scripts/$f" <<< "$out" || log_fail "TEST-9871: the update ($profile) has no PRESERVE line for $f"
    done
    bash "$PROJECT_ROOT/.aai/scripts/aai-sync.sh" "$fresh" --profile "$profile" >/dev/null 2>&1 || log_fail "TEST-9871: the fresh install ($profile) failed"
    for f in $DELETED_SCRIPTS; do
      [[ ! -e "$fresh/.aai/scripts/$f" ]] || log_fail "TEST-9871: the fresh install ($profile) holds $f"
    done
  done
  log_pass "TEST-9871: an update from the last release removes the retired prompt and wrappers and leaves the old scripts, in both profiles; a fresh install holds none"
}

test_3395_downstream_install() {
  local core="$TEST_DIR/core target" src="${AAI_LM_SYNC_SRC:-$PROJECT_ROOT}" f rc tracked p so="$TEST_DIR/i.out"
  mkdir -p "$core"
  make_legacy "$core"
  bash "$src/.aai/scripts/aai-sync.sh" "$core" --profile core >/dev/null 2>&1 || log_fail "TEST-3395: aai-sync.sh --profile core failed"
  for f in migrate-state-to-local.sh migrate-state-to-local.ps1 migrate-state-to-local.mjs; do
    [[ -f "$core/.aai/scripts/$f" ]] || log_fail "TEST-3395: the core install lacks .aai/scripts/$f"
  done
  git -C "$core" add -A
  git -C "$core" commit -q -m "sync" || log_fail "TEST-3395: committing the synced target failed"
  rc=0; ( cd "$core" && bash .aai/scripts/migrate-state-to-local.sh ) >"$so" 2>&1 || rc=$?
  [[ "$rc" == 0 ]] || { cat "$so" >&2; log_fail "TEST-3395: the target's own launcher exited $rc"; }
  tracked="$(git -C "$core" ls-files)"
  for f in docs/ai/STATE.yaml docs/ai/LOOP_TICKS.jsonl docs/ai/tdd/x/red.log docs/ai/loop/a.txt; do
    if grep -qxF "$f" <<< "$tracked"; then log_fail "TEST-3395: $f is still tracked after the target's own launcher"; fi
    [[ -f "$core/$f" ]] || log_fail "TEST-3395: $f is gone from disk"
  done
  grep -qxF 'docs/ai/tdd/.gitkeep' <<< "$tracked" || log_fail "TEST-3395: docs/ai/tdd/.gitkeep is no longer tracked"
  for p in 'docs/ai/STATE.yaml' 'docs/ai/LOOP_TICKS.jsonl' 'docs/ai/tdd/**' 'docs/ai/validation/**' '!docs/ai/tdd/' '!docs/ai/tdd/.gitkeep' 'docs/ai/loop/' 'docs/ai/locks/' 'docs/ai/hitl-channel.json' 'docs/ai/briefs/**' 'docs/ai/reports/**' 'docs/ai/friction/**' 'docs/ai/archive/**' 'docs/ai/.session-context.md' 'docs/ai/.pre-compact-state-backup.yaml' 'docs/INDEX.audit.md'; do
    grep -qxF -- "$p" "$core/.gitignore" || log_fail "TEST-3395: the target .gitignore lacks $p"
  done
  [[ -f "$core/docs/ai/EVENTS.jsonl" ]] || log_fail "TEST-3395: docs/ai/EVENTS.jsonl is missing"
  git -C "$core" add .gitignore docs/ai/EVENTS.jsonl
  git -C "$core" commit -q -m migrate || log_fail "TEST-3395: committing the migration failed"
  [[ -z "$(git -C "$core" status --porcelain)" ]] || log_fail "TEST-3395: the target is not clean after the next-step commit"
  log_pass "TEST-3395: a core install carries and runs the migrate-state launchers"
}

test_3397_wiring() {
  local wf="$PROJECT_ROOT/.github/workflows/ps1-quality.yml" n out id base="$PROJECT_ROOT/tests/skills/lib/cd-subshell-leak-baseline.tsv"
  n="$(awk '/^core:/{f=1;next} /^[a-z]/{f=0} f && $0=="  - .aai/scripts/migrate-state-to-local.mjs"{c++} END{print c+0}' "$PROJECT_ROOT/.aai/system/PROFILES.yaml")"
  [[ "$n" == 1 ]] || log_fail "TEST-3397: PROFILES core lists the module $n times, expected 1"
  env -u AAI_ROLE bash "$PROJECT_ROOT/tests/skills/test-aai-layer-profiles.sh" test_manifest_conformance >/dev/null 2>&1 || log_fail "TEST-3397: test-aai-layer-profiles.sh test_manifest_conformance failed"
  for id in .aai/scripts/migrate-state-to-local.mjs .aai/scripts/migrate-state-to-local.sh; do
    out="$(printf '%s\n' "$id" | node "$PROJECT_ROOT/.aai/scripts/select-suites.mjs" --files-from - --repo-root "$PROJECT_ROOT")"
    [[ "$out" == *'SELECTED aai-legacy-migrations '* ]] || log_fail "TEST-3397: $id does not select aai-legacy-migrations: $out"
  done
  n="$(awk '/^  push:/{s="push"} /^  pull_request:/{s="pr"} /^  workflow_dispatch/{s=""} s!="" && $0=="      - '"'"'.aai/scripts/migrate-state-to-local.mjs'"'"'"{c[s]++} END{print c["push"]+0, c["pr"]+0}' "$wf")"
  [[ "$n" == "1 1" ]] || log_fail "TEST-3397: the ps1-quality path lists hold the module '$n' times (push pr), expected 1 1"
  for id in test_034 test_035 test_036; do
    env -u AAI_ROLE bash "$PROJECT_ROOT/tests/skills/test-aai-win-fallback.sh" "$id" >/dev/null 2>&1 || log_fail "TEST-3397: test-aai-win-fallback.sh $id failed"
  done
  node "$PROJECT_ROOT/.aai/scripts/check-cd-subshell-leak.mjs" >/dev/null 2>&1 || log_fail "TEST-3397: check-cd-subshell-leak.mjs failed"
  if awk -F'\t' '$2 ~ /(aai-canonicalize|migrate-yaml-to-jsonl)\.sh$/ {f=1} END{exit f?0:1}' "$base"; then
    log_fail "TEST-3397: the cd-subshell baseline still has a row for a retired launcher"
  fi
  log_pass "TEST-3397: PROFILES, the suite map, both ps1-quality path lists and the cd-subshell baseline are wired"
}

RFC17="${AAI_LM_RFC:-$PROJECT_ROOT/docs/rfc/RFC-0017-smaller-node-core-and-faster-feedback.md}"
D6_SENTENCE='The fifth slice [retired the legacy migrations](../issues/CHANGE-0245-retire-legacy-migrations.md): aai-canonicalize with its skill and migrate-yaml-to-jsonl became deprecation launchers for one release, and migrate-state-to-local moved to one Node module with thin launchers.'

test_3399_rfc() {
  local row n out rc=0 name p5
  out="$(env -u AAI_ROLE bash "$PROJECT_ROOT/tests/skills/test-aai-expert-fetch.sh" test_2624_inventory_matches_tree 2>&1)" || rc=$?
  [[ "$rc" == 0 ]] || { printf '%s\n' "$out" | tail -n 10 >&2; log_fail "TEST-3399: test_2624_inventory_matches_tree exited $rc"; }
  n="$(grep -c '^| `migrate-state-to-local` |' "$RFC17" || true)"
  [[ "$n" == 0 ]] || log_fail "TEST-3399: the inventory still has a migrate-state-to-local row"
  for name in aai-canonicalize migrate-yaml-to-jsonl autonomous-loop pre-commit-checks; do
    if grep -q "^| \`$name\` |" "$RFC17"; then log_fail "TEST-3399: the inventory still has a $name row"; fi
  done
  row="$(grep '^| 5 | ' "$RFC17" || true)"
  p5="$(node "$PROJECT_ROOT/tests/skills/lib/phase5-row-status.mjs" "$RFC17" 2>&1)" || log_fail "TEST-3399: $p5"
  [[ "$row" == *"$D6_SENTENCE"* ]] || log_fail "TEST-3399: the phase 5 row lacks the D6 sentence"
  n="$(grep -cF -- "$D6_SENTENCE" "$RFC17" || true)"
  [[ "$n" == 1 ]] || log_fail "TEST-3399: the D6 sentence appears $n times, expected once"
  log_pass "TEST-3399: the RFC-0017 inventory equals the tree, no deleted script has a row and the phase 5 row holds the D6 sentence once"
}

# code_lines <file> <comment prefix: # or //>: non-blank, non-comment lines (the plan's method).
code_lines() {
  local g=grep
  [[ -x /usr/bin/grep ]] && g=/usr/bin/grep
  "$g" -cvE "^[[:space:]]*($2|\$)" "$1" || true
}

test_3400_line_budget() {
  local d="${AAI_LM_BUDGET_DIR:-$PROJECT_ROOT/.aai/scripts}" f n sum=0 total
  for f in migrate-state-to-local.sh migrate-state-to-local.ps1; do
    n="$(code_lines "$d/$f" '#')"
    [[ "$n" -le 10 ]] || log_fail "TEST-3400: $f has $n code lines, expected at most 10"
    sum=$((sum + n))
  done
  n="$(code_lines "$d/migrate-state-to-local.mjs" '//')"
  [[ "$n" -le 160 ]] || log_fail "TEST-3400: migrate-state-to-local.mjs has $n code lines, expected at most 160"
  sum=$((sum + n))
  total="$(wc -l < "$d/migrate-state-to-local.mjs" | tr -d ' ')"
  [[ "$total" -le 200 ]] || log_fail "TEST-3400: migrate-state-to-local.mjs has $total lines, expected at most 200"
  [[ "$sum" -le 180 ]] || log_fail "TEST-3400: the three files hold $sum code lines, expected at most 180"
  log_pass "TEST-3400: code lines $sum (module $n of 160, $total lines of 200)"
}

test_3401_subdir_target() {
  run_node_tests TEST-3401
  log_pass "TEST-3401: a target below the git top level migrates and leaves the rest of the repository tracked"
}

main() {
  echo "Testing $TEST_NAME (SPEC spec-retire-legacy-migrations TEST-3380..3402, spec-delete-retired-launchers TEST-9871)"
  check_deps
  setup_fixture
  test_3380_pure
  test_3381_effects
  test_3382_refusals_dry_run
  test_3383_hostile_names
  test_3384_rm_failure
  test_3385_launchers_thin
  test_3386_refusal_no_node
  test_3387_sh_launcher_e2e
  test_3388_pester
  test_3392_deleted_and_unnamed
  test_9871_update_from_last_release
  test_3395_downstream_install
  test_3396_doctor_seam
  test_3397_wiring
  test_3399_rfc
  test_3400_line_budget
  test_3401_subdir_target
  test_3402_refused_name
  echo ""
  log_pass "All $TEST_NAME tests passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ $# -ge 1 ]]; then check_deps; setup_fixture; "$1"; else main; fi
fi

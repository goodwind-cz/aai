#!/usr/bin/env bash
#
# Test: the six root instruction shims are GENERATED from one registry
# (SPEC spec-provider-adapter-registry-slice, RFC-0017 phase 4; TEST-3001..3014).
#
#   - the `shims:` section of .aai/system/HARNESS_SKILLS.yaml plus the fragment
#     file .aai/system/HARNESS_SHIMS.md render CLAUDE.md, AGENTS.md, CODEX.md,
#     GEMINI.md, .github/copilot-instructions.md and .cursor/rules/aai.mdc
#     through .aai/scripts/lib/harness-shims.mjs, driven by
#     .aai/scripts/sync-harness-skills.mjs --check / --write;
#   - .aai/system/COPILOT_SHIM_SHIPPED.list records every shipped Copilot shim
#     so aai-sync (bash and PowerShell) replaces an unmodified older shim
#     instead of keeping it as a fake "Project Overrides" block;
#   - aai-sync installs the root AGENTS.md instead of deleting it;
#   - the six #501 contract amendments read signed and their trackers done.
#
# NO NETWORK: the real generator and the real aai-sync twins run into
# throwaway directories under TMPDIR. Single-row dispatch for mutation-run.mjs:
#   bash tests/skills/test-aai-harness-shims.sh --test TEST-3004
#   bash tests/skills/test-aai-harness-shims.sh test_3004_write_restores_and_is_idempotent
#
# Exit codes: 0 all passed, 1 failed, 42 skipped (missing dependencies).

set -euo pipefail

TEST_NAME="aai-harness-shims"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/lib/pipe-safe.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
GEN="$PROJECT_ROOT/.aai/scripts/sync-harness-skills.mjs"
SYNC_SH="$PROJECT_ROOT/.aai/scripts/aai-sync.sh"
SYNC_PS1="$PROJECT_ROOT/.aai/scripts/aai-sync.ps1"
SELECT="$PROJECT_ROOT/.aai/scripts/select-suites.mjs"
SPEC_AMEND="$PROJECT_ROOT/.aai/scripts/spec-amend.mjs"
FOLLOW_UPS="$PROJECT_ROOT/.aai/scripts/follow-ups.mjs"
LEDGER="$PROJECT_ROOT/docs/ai/decisions.jsonl"
BASE_REF="ff32ec2e"
COPILOT_REL=".github/copilot-instructions.md"
SHIMS=(CLAUDE.md AGENTS.md CODEX.md GEMINI.md .github/copilot-instructions.md .cursor/rules/aai.mdc)

TMP_ROOT=""
PWSH_ARM_SKIPPED=0

cleanup() {
  if [[ -n "${KEEP_TEST_DIR:-}" ]]; then
    echo "INFO: keeping fixtures under $TMP_ROOT"
    return 0
  fi
  if [[ -n "${TMP_ROOT:-}" && -d "$TMP_ROOT" ]]; then rm -rf "$TMP_ROOT"; fi
}
trap cleanup EXIT

log_pass() { echo "PASS: $*"; }
log_fail() { echo "FAIL: $*" >&2; exit 1; }
log_skip() { echo "SKIP: $*"; exit 42; }
log_info() { echo "INFO: $*"; }

check_deps() {
  command -v node >/dev/null 2>&1 || log_skip "node not found"
  command -v git >/dev/null 2>&1 || log_skip "git not found"
  TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/aai-harness-shims.XXXXXX")"
  write_helper
}

# --- test-side helper (not shipped): fragment/registry/hash readers ------------
write_helper() {
  cat > "$TMP_ROOT/helper.mjs" <<'HELPER'
import fs from 'node:fs';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
const [, , cmd, ...a] = process.argv;
const nhash = (t) => crypto.createHash('sha256').update(t.replace(/\r/g, '').replace(/\n+$/, '')).digest('hex');
function fragments(file) {
  const out = []; let cur = null;
  for (const piece of fs.readFileSync(file, 'utf8').split(/(?<=\n)/)) {
    const m = piece.replace(/\n$/, '').match(/^<!-- fragment: ([a-z0-9-]+) -->$/);
    if (m) { cur = { id: m[1], text: '' }; out.push(cur); } else if (cur) cur.text += piece;
  }
  return out;
}
if (cmd === 'rows') {
  let on = false;
  for (const l of fs.readFileSync(a[0], 'utf8').split(/\r?\n/)) {
    if (/^shims:\s*$/.test(l)) { on = true; continue; }
    if (/^[a-z_]+:/.test(l)) on = false;
    const m = on && l.match(/^ {2}- (.*)$/);
    if (m) console.log(m[1]);
  }
} else if (cmd === 'frag-by-prefix') {
  const hit = fragments(a[0]).filter((f) => f.text.startsWith(a[1]));
  if (hit.length !== 1) { console.error(`want exactly one fragment starting ${a[1]}, got ${hit.length}`); process.exit(3); }
  process.stdout.write(hit[0].text);
} else if (cmd === 'nhash') {
  process.stdout.write(nhash(fs.readFileSync(a[0], 'utf8')));
} else if (cmd === 'hist') {
  const [repo, rel, rev] = a;
  const shas = execFileSync('git', ['-C', repo, 'log', '--format=%H', rev, '--', rel], { encoding: 'utf8' }).split('\n').filter(Boolean);
  const blobs = new Set(shas.map((c) => execFileSync('git', ['-C', repo, 'rev-parse', `${c}:${rel}`], { encoding: 'utf8' }).trim()));
  const hashes = [...blobs].map((b) => nhash(execFileSync('git', ['-C', repo, 'cat-file', 'blob', b], { encoding: 'utf8' })));
  console.log([...new Set(hashes)].sort().join('\n'));
} else if (cmd === 'replace' || cmd === 'set-body' || cmd === 'set-desc' || cmd === 'desc-len') {
  // replace <file> <from> <to> | set-body <file> <text> | set-desc <file> <raw value> | desc-len <file> <code points>
  const f = a[0]; const raw = fs.readFileSync(f, 'utf8');
  const close = raw.indexOf('\n---\n', 4);
  const front = raw.slice(0, close + 5); const body = raw.slice(close + 5);
  const setDesc = (v) => front.split('\n').map((l) => (l.startsWith('description: ') ? `description: ${v}` : l)).join('\n');
  let out;
  if (cmd === 'replace') { if (!raw.includes(a[1])) { console.error(`replace: [${a[1]}] absent from ${f}`); process.exit(3); } out = raw.split(a[1]).join(a[2]); }
  else if (cmd === 'set-body') out = front + a[1];
  else if (cmd === 'set-desc') out = setDesc(a[1]) + body;
  else {
    const tail = ' Run by reading .aai/SKILL_SHIP.prompt.md first.'; const head = 'Use when padding a description é ';
    const pad = Number(a[1]) - [...head].length - [...tail].length;
    out = setDesc(head + 'x'.repeat(pad) + tail) + body;
  }
  fs.writeFileSync(f, out);
} else if (cmd === 'tree-hash') {
  const files = [];
  const walk = (d) => { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = `${d}/${e.name}`; if (e.isDirectory()) walk(p); else files.push(p); } };
  for (const d of a) walk(d);
  const h = crypto.createHash('sha256');
  for (const f of files.sort()) h.update(f).update(fs.readFileSync(f));
  process.stdout.write(h.digest('hex'));
} else if (cmd === 'wrapper-audit') {
  // wrapper-audit <root> <live|consumer|core>: independent reader of the D1 pointer (Spec-AC-01, Spec-AC-07)
  const [root, mode] = a;
  const mirrors = mode === 'live' ? [] : ['.agents/skills', '.codex/skills', '.gemini/skills'];
  const ext = new Set();
  if (mode === 'core') {
    let on = false;
    for (const l of fs.readFileSync(`${root}/.aai/system/PROFILES.yaml`, 'utf8').split(/\r?\n/)) {
      if (/^extended:/.test(l)) { on = true; continue; }
      if (/^[a-z]+:/.test(l)) on = false;
      const m = on && l.match(/^ {2}- (.*)$/);
      if (m) ext.add(m[1]);
    }
  }
  const descLine = (f) => fs.readFileSync(f, 'utf8').split('\n').find((l) => l.startsWith('description: ')) || '';
  const names = fs.readdirSync(`${root}/.claude/skills`, { withFileTypes: true }).filter((e) => e.isDirectory()).map((e) => e.name).sort();
  const bad = [];
  for (const n of names) {
    const src = `${root}/.claude/skills/${n}/SKILL.md`;
    const line = descLine(src);
    let d = line.slice('description: '.length);
    if (/^(".*"|'.*')$/.test(d)) d = d.slice(1, -1);
    const hits = d.split('Run by reading ').length - 1 + d.split('Run via node ').length - 1;
    // a wrapper names its SKILL_<NAME> prompt, or another canonical prompt it runs (aai-tech: TECH_EXTRACT)
    const m = d.match(/\S (?:Run by reading (\.aai\/(?:SKILL_[A-Z0-9_]+|TECH_EXTRACT)\.prompt\.md) first\.|Run via node (\.aai\/scripts\/[a-z0-9-]+\.mjs)\.)$/);
    if (hits !== 1 || !m) { bad.push(`${n}: want exactly one D1 suffix, found ${hits}`); continue; }
    const target = m[1] || m[2];
    const raw = fs.readFileSync(src, 'utf8'); const text = raw.slice(raw.indexOf('\n---\n', 4) + 5);
    const pm = text.match(/\.aai\/(?:SKILL_[A-Z0-9_]+|TECH_EXTRACT)\.prompt\.md/); const nm = text.match(/`node (\.aai\/scripts\/[a-z0-9-]+\.mjs)/);
    const bt = pm ? pm[0] : (nm ? nm[1] : undefined);
    if (bt !== target) bad.push(`${n}: description names ${target}, body names ${bt}`);
    if (!fs.existsSync(`${root}/${target}`) && !(mode === 'core' && ext.has(target))) bad.push(`${n}: ${target} absent`);
    if ([...d].length > 1024) bad.push(`${n}: ${[...d].length} code points`);
    for (const t of mirrors) if (descLine(`${root}/${t}/${n}/SKILL.md`) !== line) bad.push(`${n}: ${t} description differs from the source`);
  }
  for (const b of bad) console.log(`BAD ${b}`);
  console.log(`count=${names.length}`);
  process.exit(bad.length ? 1 : 0);
} else if (cmd === 'catalog-audit') {
  const [root] = a; const bad = [];
  const cat = JSON.parse(fs.readFileSync(`${root}/docs/skill-catalog-data.json`, 'utf8'));
  const by = new Map(cat.skills.map((s) => [s.dir, s.description]));
  const names = fs.readdirSync(`${root}/.claude/skills`, { withFileTypes: true }).filter((e) => e.isDirectory()).map((e) => e.name).sort();
  for (const n of names) {
    let d = (fs.readFileSync(`${root}/.claude/skills/${n}/SKILL.md`, 'utf8').split('\n').find((l) => l.startsWith('description: ')) || '').slice('description: '.length);
    if (/^(".*"|'.*')$/.test(d)) d = d.slice(1, -1);
    if (by.get(n) !== d || !/\S (Run by reading \.aai\/(?:SKILL_[A-Z0-9_]+|TECH_EXTRACT)\.prompt\.md first\.|Run via node \.aai\/scripts\/[a-z0-9-]+\.mjs\.)$/.test(by.get(n) || '')) bad.push(n);
  }
  console.log(`count=${names.length} bad=${bad.join(',')}`);
  process.exit(bad.length ? 1 : 0);
} else {
  console.error('unknown helper command'); process.exit(2);
}
HELPER
}

H() { node "$TMP_ROOT/helper.mjs" "$@"; }

sha_file() {
  node -e 'const c=require("crypto"),fs=require("fs");process.stdout.write(c.createHash("sha256").update(fs.readFileSync(process.argv[1])).digest("hex"))' "$1"
}

# mk_root <dir> — a scratch project root carrying everything the generator reads
# or writes: the registry, the fragment file, the shipped list, the skill source
# tree, the three mirror trees and the six shims (whichever of them exist).
mk_root() {
  local dir="$1" f t
  [[ -n "$dir" && "$dir" == /* ]] || log_fail "mk_root: destination is empty or relative: [$dir]"
  rm -rf "$dir"
  mkdir -p "$dir/.aai/system"
  for f in HARNESS_SKILLS.yaml HARNESS_SHIMS.md COPILOT_SHIM_SHIPPED.list; do
    if [[ -f "$PROJECT_ROOT/.aai/system/$f" ]]; then cp "$PROJECT_ROOT/.aai/system/$f" "$dir/.aai/system/$f"; fi
  done
  for t in .claude/skills .agents/skills .codex/skills .gemini/skills; do
    mkdir -p "$dir/$t"
    cp -R "$PROJECT_ROOT/$t/." "$dir/$t/"
  done
  cp "$PROJECT_ROOT/SKILLS.md" "$dir/SKILLS.md"  # the manifest's catalog: section needs the file
  # the manifest's pointer: section checks what each description names (Spec-AC-01)
  mkdir -p "$dir/.aai/scripts"
  for f in "$PROJECT_ROOT"/.aai/SKILL_*.prompt.md "$PROJECT_ROOT"/.aai/TECH_EXTRACT.prompt.md; do cp "$f" "$dir/.aai/$(basename "$f")"; done
  for f in generate-overview.mjs generate-factory-report.mjs; do cp "$PROJECT_ROOT/.aai/scripts/$f" "$dir/.aai/scripts/$f"; done
  cp "$PROJECT_ROOT/.aai/system/PROFILES.yaml" "$dir/.aai/system/PROFILES.yaml"
  for f in "${SHIMS[@]}"; do
    if [[ -f "$PROJECT_ROOT/$f" ]]; then
      mkdir -p "$dir/$(dirname "$f")"
      cp "$PROJECT_ROOT/$f" "$dir/$f"
    fi
  done
}

# gen <root> <flag...> — runs the REAL generator; sets GEN_OUT (stdout+stderr) and GEN_RC.
gen() {
  local root="$1"; shift
  GEN_OUT="$(env -u AAI_ROLE node "$GEN" --root "$root" "$@" 2>&1)" && GEN_RC=0 || GEN_RC=$?
}

count_lines_starting() {  # <text> <prefix>
  local n=0 line
  while IFS= read -r line; do
    case "$line" in "$2"*) n=$((n + 1)) ;; esac
  done <<< "$1"
  echo "$n"
}

D2_CLAUDE=88b51794d66f6d318280dc3e143a5e7af4771001ae068f91f6939733a0cf378d
D2_AGENTS=97cb53da3daf45356f4a82409c2260b2c895e20de7a62ed72e227ca244d7d1bd
# D2_CODEX and D2_GEMINI moved 2026-12-27 (first-impression-after-install): the wrapper-tree fragment names no --prompt-file flag.
D2_CODEX=6f485522c1143ccfc94a13dda048b592ce7de4550dd90067326fcc2cab653e43
D2_GEMINI=e5baa407fd32f2690f43320871ef56d6e8facbebd1658bc6350db8e51ae5a657
# D2_CURSOR moved 2026-12-10 (cursor-is-grok-build): the cursor-rule fragment says Grok Build (formerly Cursor).
D2_CURSOR=21882730846ad55ab87cfb99b9eebd974da8e31c7877e461fb9ba4b2de2d55a4

# --- TEST-3001 -----------------------------------------------------------------
test_3001_shims_render_from_registry() {
  log_info "TEST-3001: --write recreates the six deleted shims from the registry (D2 hashes)..."
  local root="$TMP_ROOT/t3001" f want got rows path frags name cli
  mk_root "$root"
  for f in "${SHIMS[@]}"; do rm -f "$root/$f"; done
  gen "$root" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3001: --write must exit 0, got $GEN_RC: $GEN_OUT"
  local -a pairs=("CLAUDE.md:$D2_CLAUDE" "AGENTS.md:$D2_AGENTS" "CODEX.md:$D2_CODEX" "GEMINI.md:$D2_GEMINI" ".cursor/rules/aai.mdc:$D2_CURSOR")
  for f in "${pairs[@]}"; do
    [[ -f "$root/${f%%:*}" ]] || log_fail "TEST-3001: ${f%%:*} was not recreated by --write"
    got="$(sha_file "$root/${f%%:*}")"
    [[ "$got" == "${f#*:}" ]] || log_fail "TEST-3001: ${f%%:*} sha256 $got differs from the D2 value ${f#*:}"
  done
  for f in "${SHIMS[@]}"; do
    [[ -f "$root/$f" ]] || log_fail "TEST-3001: $f was not recreated by --write"
    cmp -s "$root/$f" "$PROJECT_ROOT/$f" || log_fail "TEST-3001: regenerated $f differs from the committed file"
  done
  rows="$(H rows "$PROJECT_ROOT/.aai/system/HARNESS_SKILLS.yaml")"
  [[ "$(count_lines_starting "$rows" "")" -eq 6 ]] || log_fail "TEST-3001: the shims section must hold exactly 6 rows, got: $rows"
  local claude_f="" agents_f="" codex_f="" gemini_f=""
  while IFS='|' read -r path frags name cli; do
    case "$path" in
      CLAUDE.md) claude_f="$frags" ;;
      AGENTS.md) agents_f="$frags" ;;
      CODEX.md) codex_f="$frags" ;;
      GEMINI.md) gemini_f="$frags" ;;
    esac
  done <<< "$rows"
  [[ -n "$claude_f" && -n "$agents_f" && -n "$codex_f" && -n "$gemini_f" ]] \
    || log_fail "TEST-3001: the registry lacks a row for CLAUDE.md, AGENTS.md, CODEX.md or GEMINI.md"
  [[ "${claude_f#*+}" == "${agents_f#*+}" && "$claude_f" == *+* ]] \
    || log_fail "TEST-3001: CLAUDE.md [$claude_f] and AGENTS.md [$agents_f] must name the same fragments after the first"
  [[ "${codex_f#*+}" == "${gemini_f#*+}" && "$codex_f" == *+* ]] \
    || log_fail "TEST-3001: CODEX.md [$codex_f] and GEMINI.md [$gemini_f] must name the same fragments after the first"
  log_pass "TEST-3001 the six shims render from the registry; five keep their D2 bytes"
}

# --- TEST-3002 -----------------------------------------------------------------
COPILOT_KEPT_PREFIX='# Copilot Instructions (Shim)

This repository uses a single canonical workflow and a prompt suite for consistent agent behavior.

## Canonical sources
- Agent guide: /.aai/AGENTS.md
- Playbook: /.aai/PLAYBOOK.md
- Prompts: /.aai/*.prompt.md
- Intake entrypoints: /.aai/AGENTS.md
- Workflow: /.aai/workflow/WORKFLOW.md
- Technology contract: /docs/TECHNOLOGY.md

## Rules
- Do not introduce alternative workflows or role systems.
- Do not assume frameworks or tools not documented in /docs/TECHNOLOGY.md.
- Prefer changes that preserve traceability:
  Requirement → Spec → Implementation → Evidence

## Suggested developer flow
- Use .aai/ORCHESTRATION.prompt.md to select the next role step.
- Validate with .aai/VALIDATION.prompt.md before claiming completion.

'

test_3002_copilot_lists_no_skills() {
  log_info "TEST-3002: the Copilot shim lists no skills and shares the fragment with CODEX.md and GEMINI.md..."
  local copilot="$PROJECT_ROOT/$COPILOT_REL" content frag f inline kept base
  content="$(cat "$copilot"; printf x)"; content="${content%x}"
  inline="$(/usr/bin/grep -c -F '/aai-' "$copilot" || true)"
  [[ "$inline" -eq 0 ]] || log_fail "TEST-3002: the Copilot shim still names a skill (/aai-) on $inline line(s)"
  frag="$(H frag-by-prefix "$PROJECT_ROOT/.aai/system/HARNESS_SHIMS.md" '- This shim intentionally lists no skills'; printf x)" \
    || log_fail "TEST-3002: HARNESS_SHIMS.md has no single fragment starting '- This shim intentionally lists no skills'"
  frag="${frag%x}"
  for f in "$copilot" "$PROJECT_ROOT/CODEX.md" "$PROJECT_ROOT/GEMINI.md"; do
    content="$(cat "$f"; printf x)"; content="${content%x}"
    [[ "$content" == *"$frag"* ]] || log_fail "TEST-3002: ${f#"$PROJECT_ROOT"/} does not contain the shared 'lists no skills' fragment byte-identically"
  done
  content="$(cat "$copilot"; printf x)"; content="${content%x}"
  [[ "$content" == "$COPILOT_KEPT_PREFIX"* ]] \
    || log_fail "TEST-3002: the Copilot heading and the Canonical sources, Rules and Suggested developer flow sections differ from the $BASE_REF text"
  [[ "$content" == *'## Skill discovery (AAI prefix)'* ]] || log_fail "TEST-3002: the Copilot shim lacks the '## Skill discovery (AAI prefix)' section"
  [[ "$content" == *'- Project-specific generated skills are in `.claude/skills/` and use `aai-` prefix.'* ]] \
    || log_fail "TEST-3002: the Copilot shim lost its 'Project-specific generated skills' line"
  # The embedded text above is only trustworthy while it equals the base blob.
  if git -C "$PROJECT_ROOT" cat-file -e "$BASE_REF^{commit}" 2>/dev/null; then
    base="$(git -C "$PROJECT_ROOT" show "$BASE_REF:$COPILOT_REL"; printf x)"; base="${base%x}"
    kept="${base%%## AAI Skills (post-sync)*}"
    [[ "$kept" == "$COPILOT_KEPT_PREFIX" ]] \
      || log_fail "TEST-3002: the embedded expected sections no longer equal the $BASE_REF blob (suite bug)"
  fi
  log_pass "TEST-3002 the Copilot shim lists no skills and keeps its $BASE_REF sections"
}

# --- TEST-3003 -----------------------------------------------------------------
# mini_registry <root> <fragments-text> <row...> — a self-contained registry in a scratch root.
mini_registry() {
  local root="$1" frags="$2"; shift 2
  local trees
  trees="$(sed -n '/^trees:/,/^exclusions:/p' "$PROJECT_ROOT/.aai/system/HARNESS_SKILLS.yaml")"
  {
    printf '%s\n' "$trees"
    printf 'shims:\n'
    local r
    for r in "$@"; do printf '  - %s\n' "$r"; done
  } > "$root/.aai/system/HARNESS_SKILLS.yaml"
  printf '%s' "$frags" > "$root/.aai/system/HARNESS_SHIMS.md"
}

MINI_FRAGS='header ignored
<!-- fragment: a -->
alpha {{name}} {{cli}}
<!-- fragment: b -->
beta
'
mini_rows_ok() {
  printf '%s\n' 'CLAUDE.md|a+b|N|C' 'AGENTS.md|a+b|N|C' 'CODEX.md|a+b|N|C' 'GEMINI.md|a+b|N|C' \
    '.github/copilot-instructions.md|a+b|N|C' '.cursor/rules/aai.mdc|a+b|N|C'
}

expect_registry_error() {  # <label> <cause-substring> <root>
  gen "$3" --check
  [[ "$GEN_RC" -eq 2 ]] || log_fail "TEST-3003: broken registry '$1' must exit 2, got $GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" == *"$2"* ]] || log_fail "TEST-3003: broken registry '$1' must name the cause '$2', got: $GEN_OUT"
}

test_3003_check_reports_each_divergence() {
  log_info "TEST-3003: --check prints one DIVERGE shim line per differing path, exits 1/0, and refuses broken registries with 2..."
  local root="$TMP_ROOT/t3003" n
  mk_root "$root"
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3003: a clean root must exit 0, got $GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" == *'OK: .agents/skills, .codex/skills, .gemini/skills match the declared transform'* ]] \
    || log_fail "TEST-3003: the tree OK line must stay unchanged, got: $GEN_OUT"
  [[ "$GEN_OUT" == *'OK: 6 shim(s) match the registry'* ]] || log_fail "TEST-3003: the shim OK line is missing, got: $GEN_OUT"
  printf 'hand edit\n' >> "$root/GEMINI.md"
  gen "$root" --check
  [[ "$GEN_RC" -eq 1 ]] || log_fail "TEST-3003: one edited shim must exit 1, got $GEN_RC: $GEN_OUT"
  n="$(count_lines_starting "$GEN_OUT" 'DIVERGE shim ')"
  [[ "$n" -eq 1 && "$GEN_OUT" == *'DIVERGE shim GEMINI.md'* ]] || log_fail "TEST-3003: want exactly one 'DIVERGE shim GEMINI.md' line, got $n: $GEN_OUT"
  printf 'hand edit\n' >> "$root/.cursor/rules/aai.mdc"
  gen "$root" --check
  n="$(count_lines_starting "$GEN_OUT" 'DIVERGE shim ')"
  [[ "$GEN_RC" -eq 1 && "$n" -eq 2 ]] || log_fail "TEST-3003: two edited shims must give exactly two DIVERGE shim lines, got rc=$GEN_RC n=$n: $GEN_OUT"
  rm -f "$root/CLAUDE.md"
  gen "$root" --check
  n="$(count_lines_starting "$GEN_OUT" 'DIVERGE shim ')"
  [[ "$GEN_RC" -eq 1 && "$n" -eq 3 && "$GEN_OUT" == *'DIVERGE shim CLAUDE.md: absent'* ]] \
    || log_fail "TEST-3003: a deleted shim must give an 'absent' line (3 lines in all), got rc=$GEN_RC n=$n: $GEN_OUT"
  # negative control: an unrelated file next to the shims is not a shim and is never reported
  mk_root "$root"
  printf 'notes\n' > "$root/NOTES.md"
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 && "$GEN_OUT" != *NOTES.md* ]] || log_fail "TEST-3003: an undeclared file must not be reported, got rc=$GEN_RC: $GEN_OUT"

  # eight broken registries (D1), each in a mini registry whose valid form passes
  local mini="$TMP_ROOT/t3003-mini" frags_dup frags_orphan
  mk_root "$mini"
  # shellcheck disable=SC2046
  mini_registry "$mini" "$MINI_FRAGS" $(mini_rows_ok)
  gen "$mini" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3003: the valid mini registry must --write with exit 0, got $GEN_RC: $GEN_OUT"
  gen "$mini" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3003: the valid mini registry must --check with exit 0, got $GEN_RC: $GEN_OUT"
  # shellcheck disable=SC2046
  mini_registry "$mini" "$MINI_FRAGS<!-- fragment: c -->
{{bogus}}
" $(mini_rows_ok)
  expect_registry_error "placeholder other than the two" "unknown placeholder" "$mini"
  mini_registry "$mini" "$MINI_FRAGS" 'CLAUDE.md|a+zzz|N|C' 'AGENTS.md|a+b|N|C' 'CODEX.md|a+b|N|C' 'GEMINI.md|a+b|N|C' \
    '.github/copilot-instructions.md|a+b|N|C' '.cursor/rules/aai.mdc|a+b|N|C'
  expect_registry_error "fragment the file does not define" "undefined fragment" "$mini"
  frags_orphan="$MINI_FRAGS<!-- fragment: orphan -->
unused
"
  # shellcheck disable=SC2046
  mini_registry "$mini" "$frags_orphan" $(mini_rows_ok)
  expect_registry_error "fragment no row names" "unused fragment" "$mini"
  frags_dup="$MINI_FRAGS<!-- fragment: a -->
again
"
  # shellcheck disable=SC2046
  mini_registry "$mini" "$frags_dup" $(mini_rows_ok)
  expect_registry_error "duplicate fragment id" "duplicate fragment" "$mini"
  mini_registry "$mini" "$MINI_FRAGS" 'CLAUDE.md|a+b|N' 'AGENTS.md|a+b|N|C' 'CODEX.md|a+b|N|C' 'GEMINI.md|a+b|N|C' \
    '.github/copilot-instructions.md|a+b|N|C' '.cursor/rules/aai.mdc|a+b|N|C'
  expect_registry_error "malformed row" "malformed shims row" "$mini"
  # shellcheck disable=SC2046
  mini_registry "$mini" "$MINI_FRAGS" $(mini_rows_ok) 'CLAUDE.md|a+b|N|C'
  expect_registry_error "duplicate path" "duplicate shims path" "$mini"
  mini_registry "$mini" "$MINI_FRAGS" 'NOTES.md|a+b|N|C' 'AGENTS.md|a+b|N|C' 'CODEX.md|a+b|N|C' 'GEMINI.md|a+b|N|C' \
    '.github/copilot-instructions.md|a+b|N|C' '.cursor/rules/aai.mdc|a+b|N|C'
  expect_registry_error "path outside the six" "not an allowed shim path" "$mini"
  mini_registry "$mini" "$MINI_FRAGS" 'AGENTS.md|a+b|N|C' 'CODEX.md|a+b|N|C' 'GEMINI.md|a+b|N|C' \
    '.github/copilot-instructions.md|a+b|N|C' '.cursor/rules/aai.mdc|a+b|N|C'
  expect_registry_error "section missing one of the six" "shims section missing" "$mini"

  # a manifest without a shims section: nothing generated, nothing checked
  local plain="$TMP_ROOT/t3003-plain"
  mk_root "$plain"
  sed -n '/^trees:/,/^exclusions:/p' "$PROJECT_ROOT/.aai/system/HARNESS_SKILLS.yaml" > "$TMP_ROOT/plain-manifest.yaml"
  rm -f "$plain/.aai/system/HARNESS_SHIMS.md" "$plain/GEMINI.md"
  gen "$plain" --manifest "$TMP_ROOT/plain-manifest.yaml" --check
  [[ "$GEN_RC" -eq 0 && "$GEN_OUT" == *'SHIMS: none declared'* ]] \
    || log_fail "TEST-3003: a manifest without a shims section must print 'SHIMS: none declared' and exit 0, got rc=$GEN_RC: $GEN_OUT"
  log_pass "TEST-3003 --check reports each divergence, exits 1/0, refuses eight broken registries with 2"
}

# --- TEST-3004 -----------------------------------------------------------------
mtimes_of() {  # <root> — "<path> <mtimeMs>" per shim
  node -e 'const fs=require("fs"),p=require("path");for(const f of process.argv.slice(2).slice(1)){console.log(f+" "+fs.statSync(p.join(process.argv[1],f)).mtimeMs)}' "$1" "${SHIMS[@]}"
}

test_3004_write_restores_and_is_idempotent() {
  log_info "TEST-3004: --write restores an edited and a deleted shim; a second --write changes nothing..."
  local root="$TMP_ROOT/t3004" f before after
  mk_root "$root"
  printf 'planted\n' >> "$root/AGENTS.md"
  rm -f "$root/.github/copilot-instructions.md"
  gen "$root" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3004: --write must exit 0, got $GEN_RC: $GEN_OUT"
  for f in AGENTS.md .github/copilot-instructions.md; do
    [[ -f "$root/$f" ]] || log_fail "TEST-3004: --write did not restore $f"
    cmp -s "$root/$f" "$PROJECT_ROOT/$f" || log_fail "TEST-3004: restored $f is not byte-equal to the rendered text"
  done
  before="$(mtimes_of "$root")"
  sleep 1
  gen "$root" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3004: the second --write must exit 0, got $GEN_RC: $GEN_OUT"
  after="$(mtimes_of "$root")"
  [[ "$before" == "$after" ]] || log_fail "TEST-3004: the second --write rewrote a shim (mtime changed)"
  for f in "${SHIMS[@]}"; do
    cmp -s "$root/$f" "$PROJECT_ROOT/$f" || log_fail "TEST-3004: $f changed after the second --write"
  done
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3004: --check after --write must exit 0, got $GEN_RC: $GEN_OUT"
  log_pass "TEST-3004 --write restores both shims and is idempotent"
}

# --- TEST-3015 -----------------------------------------------------------------
test_3015_write_refuses_symlinked_shim_paths() {
  log_info "TEST-3015: --write refuses a symlinked shim or shim parent before any write..."
  local root="$TMP_ROOT/t3015" out="$TMP_ROOT/t3015-outside"
  rm -rf "$out"; mkdir -p "$out"
  printf 'victim\n' > "$out/victim"
  mk_root "$root"
  printf 'planted\n' >> "$root/AGENTS.md"
  rm -f "$root/CLAUDE.md"
  ln -s "$out/victim" "$root/CLAUDE.md"
  gen "$root" --write
  [[ "$GEN_RC" -eq 2 ]] || log_fail "TEST-3015: a symlinked CLAUDE.md must exit 2, got $GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" == *"refusing CLAUDE.md: CLAUDE.md is a symlink"* ]] || log_fail "TEST-3015: the refusal must name the symlink, got: $GEN_OUT"
  [[ "$(cat "$out/victim")" == "victim" ]] || log_fail "TEST-3015: the file outside the root was overwritten through the symlink"
  [[ "$(tail -n1 "$root/AGENTS.md")" == "planted" ]] || log_fail "TEST-3015: --write restored AGENTS.md before refusing (a write ran)"
  mk_root "$root"
  rm -rf "$root/.cursor"
  mkdir -p "$out/cursor"
  ln -s "$out/cursor" "$root/.cursor"
  gen "$root" --write
  [[ "$GEN_RC" -eq 2 ]] || log_fail "TEST-3015: a symlinked .cursor parent must exit 2, got $GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" == *"refusing .cursor/rules/aai.mdc: .cursor is a symlink"* ]] || log_fail "TEST-3015: the refusal must name the symlinked parent, got: $GEN_OUT"
  [[ -z "$(ls -A "$out/cursor")" ]] || log_fail "TEST-3015: --write created files outside the root through the symlinked parent"
  log_pass "TEST-3015 --write refuses symlinked shim paths before any write"
}

# --- TEST-3016 -----------------------------------------------------------------
test_3016_write_refuses_other_unreal_paths() {
  log_info "TEST-3016: --write refuses a symlinked shipped list, a non-directory parent and a non-file shim..."
  local root="$TMP_ROOT/t3016" out="$TMP_ROOT/t3016-outside" list=".aai/system/COPILOT_SHIM_SHIPPED.list"
  rm -rf "$out"; mkdir -p "$out"
  mk_root "$root"
  cp "$root/$list" "$out/list"
  rm -f "$root/$list"
  ln -s "$out/list" "$root/$list"
  # a planted line in a Copilot fragment gives an unrecorded hash, so --write
  # appends to the list unless it refuses first
  awk '{ print } $0 == "<!-- fragment: copilot-project-skills -->" { print "planted" }' \
    "$root/.aai/system/HARNESS_SHIMS.md" > "$root/shims.tmp"
  mv "$root/shims.tmp" "$root/.aai/system/HARNESS_SHIMS.md"
  local before; before="$(sha_file "$out/list")"
  gen "$root" --write
  [[ "$GEN_RC" -eq 2 ]] || log_fail "TEST-3016: a symlinked shipped list must exit 2, got $GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" == *"refusing $list: $list is a symlink"* ]] || log_fail "TEST-3016: the refusal must name the shipped list, got: $GEN_OUT"
  [[ "$(sha_file "$out/list")" == "$before" ]] || log_fail "TEST-3016: the list outside the root was appended to through the symlink"
  mk_root "$root"
  rm -rf "$root/.github"; printf 'x\n' > "$root/.github"
  gen "$root" --write
  [[ "$GEN_RC" -eq 2 && "$GEN_OUT" == *"refusing .github/copilot-instructions.md: .github is not a directory"* ]] \
    || log_fail "TEST-3016: a .github that is a file must exit 2 naming it, got $GEN_RC: $GEN_OUT"
  mk_root "$root"
  rm -f "$root/CLAUDE.md"; mkdir -p "$root/CLAUDE.md"
  gen "$root" --write
  [[ "$GEN_RC" -eq 2 && "$GEN_OUT" == *"refusing CLAUDE.md: not a regular file"* ]] \
    || log_fail "TEST-3016: a CLAUDE.md directory must exit 2 naming it, got $GEN_RC: $GEN_OUT"
  log_pass "TEST-3016 --write refuses a symlinked shipped list, a non-directory parent and a non-file shim"
}

# --- TEST-3005 -----------------------------------------------------------------
test_3005_shim_paths_select_the_gate() {
  log_info "TEST-3005: every shim path and the three new .aai files select the hygiene gate and this suite..."
  local p out
  local -a paths=("${SHIMS[@]}" .aai/system/HARNESS_SHIMS.md .aai/system/COPILOT_SHIM_SHIPPED.list)
  for p in "${paths[@]}"; do
    out="$(printf '%s\n' "$p" | node "$SELECT" --files-from - --repo-root "$PROJECT_ROOT")"
    [[ "$out" != FULL_RUN* ]] || log_fail "TEST-3005: $p is unmapped or escalates to a full run, got: $out"
    [[ "$out" == *'aai-hygiene-pack'* ]] || log_fail "TEST-3005: $p does not select aai-hygiene-pack, got: $out"
    [[ "$out" == *'SELECTED aai-harness-shims '* ]] || log_fail "TEST-3005: $p does not select aai-harness-shims, got: $out"
  done
  # the library sits under .aai/scripts/lib/**: the selector's shared-lib rule runs every suite
  out="$(printf '%s\n' .aai/scripts/lib/harness-shims.mjs | node "$SELECT" --files-from - --repo-root "$PROJECT_ROOT")"
  [[ "$out" == 'FULL_RUN reason=shared-lib '* || ( "$out" == *'aai-hygiene-pack'* && "$out" == *'aai-harness-shims'* ) ]] \
    || log_fail "TEST-3005: lib/harness-shims.mjs must run the gate, got: $out"
  # negative control: a path no shim glob names still does not select this suite
  out="$(printf '%s\n' docs/ai/reports/x.md | node "$SELECT" --files-from - --repo-root "$PROJECT_ROOT")"
  [[ "$out" != *'aai-harness-shims'* ]] || log_fail "TEST-3005: an inert report path must not select aai-harness-shims, got: $out"
  log_pass "TEST-3005 shim paths select aai-hygiene-pack and aai-harness-shims"
}

# --- TEST-3007 -----------------------------------------------------------------
test_3007_shipped_list_complete() {
  log_info "TEST-3007: COPILOT_SHIM_SHIPPED.list holds every historical Copilot shim plus the rendered one..."
  local list="$PROJECT_ROOT/.aai/system/COPILOT_SHIM_SHIPPED.list" rendered hist expected rows dup root hash
  [[ -f "$list" ]] || log_fail "TEST-3007: $list does not exist"
  rendered="$(H nhash "$PROJECT_ROOT/$COPILOT_REL")"
  rows="$(sed -e 's/\r$//' -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d' "$list" | LC_ALL=C sort)"
  dup="$(printf '%s\n' "$rows" | uniq -d)"
  [[ -z "$dup" ]] || log_fail "TEST-3007: duplicate row(s) in the shipped list: $dup"
  [[ "$(count_lines_starting "$rows" "")" -ge 9 ]] || log_fail "TEST-3007: want at least 9 rows, got: $rows"
  while IFS= read -r hash; do
    [[ "$hash" =~ ^[0-9a-f]{64}$ ]] || log_fail "TEST-3007: row is not a lowercase 64-hex sha256: [$hash]"
  done <<< "$rows"
  hist="$(H hist "$PROJECT_ROOT" "$COPILOT_REL" HEAD)" || log_fail "TEST-3007: cannot read the Copilot shim history"
  expected="$(printf '%s\n%s\n' "$hist" "$rendered" | sed '/^$/d' | LC_ALL=C sort -u)"
  if [[ "$(git -C "$PROJECT_ROOT" rev-parse --is-shallow-repository)" == "false" ]]; then
    [[ "$rows" == "$expected" ]] || log_fail "TEST-3007: the list differs from history plus the rendered hash. want:"$'\n'"$expected"$'\n'"got:"$'\n'"$rows"
  else
    [[ "$(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$rows"))" == "" ]] \
      || log_fail "TEST-3007: the list lacks a historical or rendered hash"
  fi
  # a root whose list lacks the rendered hash: --check says so, --write appends it
  root="$TMP_ROOT/t3007"
  mk_root "$root"
  grep -vxF "$rendered" "$list" > "$root/.aai/system/COPILOT_SHIM_SHIPPED.list" || true
  gen "$root" --check
  [[ "$GEN_RC" -eq 1 && "$GEN_OUT" == *"DIVERGE shim $COPILOT_REL: unrecorded $rendered"* ]] \
    || log_fail "TEST-3007: an unrecorded rendered hash must give 'DIVERGE shim $COPILOT_REL: unrecorded <hash>' and exit 1, got rc=$GEN_RC: $GEN_OUT"
  gen "$root" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3007: --write must exit 0, got $GEN_RC: $GEN_OUT"
  grep -qxF "$rendered" "$root/.aai/system/COPILOT_SHIM_SHIPPED.list" || log_fail "TEST-3007: --write did not append the rendered hash"
  [[ "$(grep -cxF "$rendered" "$root/.aai/system/COPILOT_SHIM_SHIPPED.list")" -eq 1 ]] || log_fail "TEST-3007: the rendered hash is recorded more than once"
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3007: --check after --write must exit 0, got $GEN_RC: $GEN_OUT"
  log_pass "TEST-3007 the shipped list is complete and --check/--write keep it so"
}

# --- sync cases (TEST-3008 / TEST-3009) ----------------------------------------
run_sync() {  # <engine> <dst> [PATH-prefix]
  local engine="$1" dst="$2" pre="${3:-}" rc=0
  if [[ "$engine" == "ps1" ]]; then
    env -u AAI_ROLE pwsh -NoProfile -File "$SYNC_PS1" -TargetRoot "$dst" > "$dst.sync.log" 2>&1 || rc=$?
  elif [[ -n "$pre" ]]; then
    env -u AAI_ROLE PATH="$pre:$PATH" bash "$SYNC_SH" "$dst" > "$dst.sync.log" 2>&1 || rc=$?
  else
    env -u AAI_ROLE bash "$SYNC_SH" "$dst" > "$dst.sync.log" 2>&1 || rc=$?
  fi
  [[ "$rc" -eq 0 ]] || log_fail "run_sync: the real $engine sync into $dst failed with $rc: $(tail -5 "$dst.sync.log")"
}

seed_target() {  # <dst> <copilot-text-file>
  mkdir -p "$1/.github"
  git -C "$1" init -q -b main
  cp "$2" "$1/.github/copilot-instructions.md"
}

sync_copilot_cases() {  # <id> <engine>
  local id="$1" engine="$2" base="$TMP_ROOT/$1-$2" src="$PROJECT_ROOT/$COPILOT_REL"
  local blob_a="$base-blob-a.md" blob_b="$base-blob-b.md" blob_old="$base-blob-old.md" dst
  git -C "$PROJECT_ROOT" cat-file -e "$BASE_REF^{commit}" 2>/dev/null || log_fail "$id: base commit $BASE_REF is not in this clone (fetch-depth 0 needed)"
  git -C "$PROJECT_ROOT" show "$BASE_REF:$COPILOT_REL" > "$blob_a"
  git -C "$PROJECT_ROOT" show "070a6163:$COPILOT_REL" > "$blob_b"
  git -C "$PROJECT_ROOT" show "46751324:$COPILOT_REL" > "$blob_old"
  # (a) the previous shipped shim, unmodified
  dst="$base-a"; seed_target "$dst" "$blob_a"
  run_sync "$engine" "$dst"
  cmp -s "$src" "$dst/$COPILOT_REL" || log_fail "$id (a): a target holding the shipped $BASE_REF shim must end byte-equal to the source"
  [[ ! -e "$dst/docs/ai/project-overrides/copilot-instructions.project.md" ]] || log_fail "$id (a): the override file must not be written"
  # (a2) an older shipped shim (the 46751324 text) is replaced the same way
  dst="$base-a2"; seed_target "$dst" "$blob_old"
  run_sync "$engine" "$dst"
  cmp -s "$src" "$dst/$COPILOT_REL" || log_fail "$id (a2): a target holding the older shipped 46751324 shim must end byte-equal to the source"
  # (b) source shim plus an overrides block holding a shipped blob, with a stale override file
  dst="$base-b"; seed_target "$dst" "$src"
  {
    cat "$src"
    printf '\n---\n## Project Overrides (auto-merged)\n\n<!-- AAI-PROJECT-OVERRIDES:START -->\n'
    cat "$blob_b"
    printf '<!-- AAI-PROJECT-OVERRIDES:END -->\n'
  } > "$dst/$COPILOT_REL"
  mkdir -p "$dst/docs/ai/project-overrides"
  printf 'STALE OVERRIDE FILE\n' > "$dst/docs/ai/project-overrides/copilot-instructions.project.md"
  run_sync "$engine" "$dst"
  cmp -s "$src" "$dst/$COPILOT_REL" || log_fail "$id (b): a source shim plus a shipped-blob overrides block must end byte-equal to the source"
  [[ "$(cat "$dst/docs/ai/project-overrides/copilot-instructions.project.md")" == "STALE OVERRIDE FILE" ]] \
    || log_fail "$id (b): the override file must be left untouched"
  # (c) a real project override line is kept as before
  dst="$base-c"; seed_target "$dst" "$blob_a"
  printf -- '- PROJECT RULE: always run the linter first\n' >> "$dst/$COPILOT_REL"
  run_sync "$engine" "$dst"
  [[ "$(cat "$dst/$COPILOT_REL")" == *'Project Overrides (auto-merged)'* && "$(cat "$dst/$COPILOT_REL")" == *'PROJECT RULE: always run the linter first'* ]] \
    || log_fail "$id (c): a real project override line must stay in the auto-merged block"
}

test_3008_sync_sh_recognises_shipped_copilot() {
  log_info "TEST-3008: aai-sync.sh replaces a shipped Copilot shim, keeps a real override, degrades without a hash tool..."
  sync_copilot_cases TEST-3008 sh
  # (d) case (a) with no working hash tool: the module hashes in process (node:crypto, DR-19), so the stubbed tools do not
  # matter and the shipped shim is replaced exactly as in case (a)
  local stubs="$TMP_ROOT/t3008-stubs" dst="$TMP_ROOT/TEST-3008-sh-d" blob="$TMP_ROOT/TEST-3008-sh-blob-a.md" t
  mkdir -p "$stubs"
  for t in sha256sum shasum; do
    printf '#!/bin/sh\nexit 1\n' > "$stubs/$t"
    chmod +x "$stubs/$t"
  done
  seed_target "$dst" "$blob"
  run_sync sh "$dst" "$stubs"
  cmp -s "$PROJECT_ROOT/$COPILOT_REL" "$dst/$COPILOT_REL" \
    || log_fail "TEST-3008 (d): with no working hash tool the shipped shim must still be replaced, byte-equal to the source (DR-19)"
  log_pass "TEST-3008 aai-sync.sh recognises shipped Copilot shims"
}

need_pwsh() {  # <id>
  if ! command -v pwsh >/dev/null 2>&1; then
    PWSH_ARM_SKIPPED=1
    log_info "$1 note: pwsh absent, PowerShell arm SKIPPED"
    return 1
  fi
  return 0
}

test_3009_sync_ps1_recognises_shipped_copilot() {
  log_info "TEST-3009: aai-sync.ps1 replaces a shipped Copilot shim and keeps a real override..."
  need_pwsh TEST-3009 || return 0
  sync_copilot_cases TEST-3009 ps1
  log_pass "TEST-3009 aai-sync.ps1 recognises shipped Copilot shims"
}

# --- TEST-3010 / TEST-3011 -----------------------------------------------------
sync_agents_cases() {  # <id> <engine>
  local id="$1" engine="$2" base="$TMP_ROOT/$1-$2" dst out f report
  dst="$base-own"
  mkdir -p "$dst"
  git -C "$dst" init -q -b main
  printf '# My project agents\nproject specific rule\n' > "$dst/AGENTS.md"
  printf '# legacy playbook\n' > "$dst/PLAYBOOK.md"
  run_sync "$engine" "$dst"
  cmp -s "$PROJECT_ROOT/AGENTS.md" "$dst/AGENTS.md" || log_fail "$id: the target's own AGENTS.md must be replaced by the source AGENTS.md"
  out="$(cat "$dst.sync.log")"
  [[ "$out" != *'MIGRATE removed legacy root: AGENTS.md'* ]] || log_fail "$id: the sync must not print 'MIGRATE removed legacy root: AGENTS.md'"
  # re-homed (sync-on-node runs 6a and 6b, DR-13): the legacy-layout moves are dropped, a root PLAYBOOK.md is project-owned and stays
  [[ "$out" != *'MIGRATE'* && "$(cat "$dst/PLAYBOOK.md" 2>/dev/null)" == '# legacy playbook' ]] \
    || log_fail "$id: a root PLAYBOOK.md must be left untouched and no MIGRATE line printed (DR-13)"
  report=""
  for f in "$dst"/docs/ai/reports/sync-conflicts-*.md; do [[ -f "$f" ]] && report="$f"; done
  [[ -n "$report" ]] || log_fail "$id: no sync conflict advisory was written"
  [[ "$(cat "$report")" == *'AGENTS.md'* ]] || log_fail "$id: the conflict advisory must name AGENTS.md"
  # a fresh target receives all six shims and passes the gate with its own generator
  dst="$base-fresh"
  mkdir -p "$dst"
  git -C "$dst" init -q -b main
  run_sync "$engine" "$dst"
  for f in "${SHIMS[@]}"; do
    cmp -s "$PROJECT_ROOT/$f" "$dst/$f" || log_fail "$id: a fresh target's $f must be byte-equal to the source"
  done
  out="$(env -u AAI_ROLE node "$dst/.aai/scripts/sync-harness-skills.mjs" --check --root "$dst" 2>&1)" && f=0 || f=$?
  [[ "$f" -eq 0 && "$out" == *'OK: 6 shim(s) match the registry'* ]] \
    || log_fail "$id: the target's own generator --check --root must exit 0 with the shim OK line, got rc=$f: $out"
}

test_3010_sync_sh_installs_agents_md() {
  log_info "TEST-3010: aai-sync.sh installs AGENTS.md instead of deleting it..."
  sync_agents_cases TEST-3010 sh
  log_pass "TEST-3010 aai-sync.sh installs the root AGENTS.md and a fresh target passes the gate"
}

test_3011_sync_ps1_installs_agents_md() {
  log_info "TEST-3011: aai-sync.ps1 installs AGENTS.md instead of deleting it..."
  need_pwsh TEST-3011 || return 0
  sync_agents_cases TEST-3011 ps1
  log_pass "TEST-3011 aai-sync.ps1 installs the root AGENTS.md and a fresh target passes the gate"
}

# --- TEST-3012 / TEST-3013 / TEST-3014 -----------------------------------------
test_3012_pr501_amendments_signed() {
  log_info "TEST-3012: the six #501 amendments read signed, their trackers done, the routing records untouched..."
  local keys=(98ec877de848 949419e17d08 f4fc1fe9a179 f6993ac19a97 d2d5f37e6ed6 083edab1cd4f)
  local trackers=(fu-amend-directed-merge-and-post-35bbb0 fu-amend-merge-cleanup-submodule-b2d758 fu-amend-merge-cleanup-ride-lefto-1ce832 fu-amend-merge-cleanup-ride-lefto-007e1e fu-amend-merge-cleanup-resolves-f-1abe0b)
  local out
  out="$(node "$SPEC_AMEND" list --json --status all --ledger "$LEDGER")" || log_fail "TEST-3012: spec-amend list --json failed"
  printf '%s' "$out" > "$TMP_ROOT/amend-list.json"
  local fu
  fu="$(node "$FOLLOW_UPS" list --json --status all --ledger "$LEDGER")" || log_fail "TEST-3012: follow-ups list --json failed"
  printf '%s' "$fu" > "$TMP_ROOT/fu-list.json"
  local verdict
  verdict="$(node -e '
    const fs = require("fs");
    const [amendFile, fuFile, ledger, keys, trackers] = process.argv.slice(1);
    const amend = JSON.parse(fs.readFileSync(amendFile, "utf8"));
    const fu = JSON.parse(fs.readFileSync(fuFile, "utf8"));
    const lines = fs.readFileSync(ledger, "utf8").split("\n").filter((l) => l.startsWith("{")).map((l) => JSON.parse(l));
    const problems = [];
    if (amend.items.length < 500) problems.push("positive control: only " + amend.items.length + " amendment items read");
    const byKey = new Map(amend.items.map((i) => [i.record_key, i]));
    for (const k of keys.split(",")) {
      const it = byKey.get(k);
      if (!it) { problems.push("record " + k + " not listed"); continue; }
      if (it.bucket !== "signed") problems.push("record " + k + " reads " + it.bucket);
      const ov = lines.filter((l) => l.type === "spec_amendment_classification" && l.classifies_record === k);
      if (ov.length !== 1) { problems.push("record " + k + " has " + ov.length + " overlays"); continue; }
      const src = String(ov[0].source || "");
      if (!/PR #501/.test(src)) problems.push("overlay " + k + " source lacks PR #501");
      if (ov[0].owner_signoff !== true) problems.push("overlay " + k + " is not an owner signoff");
      const m = src.match(/hitl_decision (\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ)/);
      if (!m) { problems.push("overlay " + k + " source names no hitl_decision ts"); continue; }
      const h = lines.filter((l) => l.type === "hitl_decision" && l.ts === m[1]);
      if (h.length !== 1 || h[0].answer !== "Mergni #501 (Recommended)") problems.push("hitl_decision " + m[1] + " does not resolve to the owner answer");
    }
    const fuItems = fu.items || fu;
    for (const t of trackers.split(",")) {
      const it = fuItems.find((i) => i.id === t);
      if (!it || it.status !== "done") problems.push("tracker " + t + " reads " + (it ? it.status : "absent"));
    }
    const routing = amend.items.filter((i) => i.ref_id === "routing-tables-have-an-owner-and-a-seam" && /SPEC-0184-/.test(String(i.spec || "")));
    // Untouched by the #501 sign-off: still unsigned, or signed later by an
    // explicit owner classification of that record (2026-11-05 review).
    const ownerSigned = (k) => lines.some((l) => l.type === "spec_amendment_classification" && l.classifies_record === k && l.owner_signoff === true && !/PR #501/.test(String(l.source || "")));
    if (routing.length !== 2 || routing.some((i) => !(i.bucket === "unsigned-tracked" || (i.bucket === "signed" && ownerSigned(i.record_key))))) problems.push("the two routing-tables records must stay unsigned-tracked unless an owner classification outside #501 signs them (found " + routing.length + ")");
    process.stdout.write(problems.join("; "));
  ' "$TMP_ROOT/amend-list.json" "$TMP_ROOT/fu-list.json" "$LEDGER" "$(IFS=,; echo "${keys[*]}")" "$(IFS=,; echo "${trackers[*]}")")" \
    || log_fail "TEST-3012: the ledger reader crashed"
  [[ -z "$verdict" ]] || log_fail "TEST-3012: $verdict"
  node "$SPEC_AMEND" list --strict --ledger "$LEDGER" > "$TMP_ROOT/strict.out" 2>&1 && out=0 || out=$?
  [[ "$out" -eq 0 ]] || log_fail "TEST-3012: spec-amend list --strict must exit 0, got $out: $(tail -3 "$TMP_ROOT/strict.out")"
  log_pass "TEST-3012 the #501 amendments are signed, trackers done, routing records untouched"
}

test_3013_autonomous_loop_names_classify() {
  log_info "TEST-3013: AUTONOMOUS_LOOP.md names the classify procedure and not sign-merged..."
  local f="$PROJECT_ROOT/.aai/system/AUTONOMOUS_LOOP.md" content line hit=0
  content="$(cat "$f")"
  [[ "$content" != *'sign-merged'* ]] || log_fail "TEST-3013: AUTONOMOUS_LOOP.md still names sign-merged"
  # the sentence replacing it: one line naming spec-amend.mjs classify with --record and --signoff owner
  while IFS= read -r line; do
    if [[ "$line" == *'spec-amend.mjs classify'* && "$line" == *'--record'* && "$line" == *'--signoff owner'* ]]; then hit=$((hit + 1)); fi
  done < "$f"
  [[ "$hit" -eq 1 ]] || log_fail "TEST-3013: want exactly one line naming spec-amend.mjs classify with --record and --signoff owner, found $hit"
  log_pass "TEST-3013 AUTONOMOUS_LOOP.md names the classify procedure"
}

# followup_problems <ledger> — the TEST-3014 follow-up predicate, shared with TEST-3141.
# Prints the problems (empty = pass). fu-skills-md-quickref-missing-rows must be open (text
# carries 37 of 42) or done with resolved_by provider-adapter-surfaces-closing-slice.
followup_problems() {
  local ledger="$1" out
  out="$(node "$FOLLOW_UPS" list --json --status all --ledger "$ledger")" || return 1
  printf '%s' "$out" > "$TMP_ROOT/fu-all.json"
  node -e '
    const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); const items = j.items || j;
    const text = (i) => JSON.stringify(i);
    const p = [];
    const a = items.find((i) => i.id === "fu-skills-md-quickref-missing-rows");
    const aOpen = a && a.status === "open" && /37 of 42/.test(text(a));
    const aClosed = a && a.status === "done" && a.resolved_by === "provider-adapter-surfaces-closing-slice";
    if (!aOpen && !aClosed) p.push("fu-skills-md-quickref-missing-rows must be open and carry 37 of 42, or done with resolved_by provider-adapter-surfaces-closing-slice");
    const b = items.find((i) => i.id === "fu-shim-prompt-file-flag-unverified");
    const bState = b && (b.status === "open" || (b.status === "done" && b.resolved_by === "first-impression-after-install"));
    if (!bState || !/prompt-file/.test(text(b))) p.push("fu-shim-prompt-file-flag-unverified must be open, or done by first-impression-after-install, and name prompt-file");
    process.stdout.write(p.join("; "));
  ' "$TMP_ROOT/fu-all.json"
}

test_3014_profiles_caps_followups() {
  log_info "TEST-3014: PROFILES core rows, line caps, the two follow-ups..."
  local f profiles="$PROJECT_ROOT/.aai/system/PROFILES.yaml" core lines fu
  core="$(sed -n '/^core:/,/^extended:/p' "$profiles")"
  for f in .aai/scripts/lib/harness-shims.mjs .aai/system/HARNESS_SHIMS.md .aai/system/COPILOT_SHIM_SHIPPED.list; do
    [[ -f "$PROJECT_ROOT/$f" ]] || log_fail "TEST-3014: $f does not exist"
    grep -qxF "  - $f" <<< "$core" || log_fail "TEST-3014: $f is not in the core list of PROFILES.yaml"
  done
  lines="$(wc -l < "$PROJECT_ROOT/.aai/scripts/lib/harness-shims.mjs" | tr -d ' ')"
  [[ "$lines" -le 260 ]] || log_fail "TEST-3014: lib/harness-shims.mjs has $lines lines, cap 260"
  lines="$(wc -l < "$GEN" | tr -d ' ')"
  [[ "$lines" -le 720 ]] || log_fail "TEST-3014: sync-harness-skills.mjs has $lines lines, cap 720"
  f="$(followup_problems "$LEDGER")" || log_fail "TEST-3014: follow-up reader crashed"
  [[ -z "$f" ]] || log_fail "TEST-3014: $f"
  log_pass "TEST-3014 PROFILES rows, line caps and the two follow-ups hold"
}

# --- TEST-3141 (SPEC provider-adapter-surfaces-closing-slice D8) ---------------
test_3141_followup_predicate_arms() {
  log_info "TEST-3141: the TEST-3014 follow-up predicate on three scratch ledgers..."
  local d="$TMP_ROOT/t3141" base fin ok_open ok_done bad_done got
  mkdir -p "$d"
  base='{"v":1,"ts":"2026-10-25T13:16:41Z","actor":"orchestrator","type":"follow_up","id":"fu-skills-md-quickref-missing-rows","ref_id":"provider-adapter-registry-slice","severity":"P2","finding":"SKILLS.md Quick Reference lists 37 of 42 skills","decision":"out of scope","source":"x"}
{"v":1,"ts":"2026-10-25T13:16:42Z","actor":"orchestrator","type":"follow_up","id":"fu-shim-prompt-file-flag-unverified","ref_id":"provider-adapter-registry-slice","severity":"P3","finding":"the --prompt-file flag is unverified","decision":"deferred","source":"x"}'
  fin() { printf '{"v":1,"ts":"2026-10-30T10:00:00Z","actor":"orchestrator","type":"follow_up_status","id":"fu-skills-md-quickref-missing-rows","status":"done","resolved_by":"%s","source":"x"}' "$1"; }
  printf '%s\n' "$base" > "$d/open.jsonl"
  printf '%s\n%s\n' "$base" "$(fin provider-adapter-surfaces-closing-slice)" > "$d/done-ours.jsonl"
  printf '%s\n%s\n' "$base" "$(fin other-slice)" > "$d/done-other.jsonl"
  ok_open="$(followup_problems "$d/open.jsonl")" || log_fail "TEST-3141: predicate crashed on the open ledger"
  ok_done="$(followup_problems "$d/done-ours.jsonl")" || log_fail "TEST-3141: predicate crashed on the resolved ledger"
  bad_done="$(followup_problems "$d/done-other.jsonl")" || log_fail "TEST-3141: predicate crashed on the other-resolver ledger"
  [[ -z "$ok_open" ]] || log_fail "TEST-3141: open ledger must pass, got: $ok_open"
  [[ -z "$ok_done" ]] || log_fail "TEST-3141: ledger resolved by this ride must pass, got: $ok_done"
  [[ -n "$bad_done" ]] || log_fail "TEST-3141: ledger resolved by another ride must fail"
  # the second follow-up: closed by first-impression-after-install passes, closed by any other ride fails
  shim() { printf '{"v":1,"ts":"2026-12-27T10:00:00Z","actor":"orchestrator","type":"follow_up_status","id":"fu-shim-prompt-file-flag-unverified","status":"done","resolved_by":"%s","source":"x"}' "$1"; }
  printf '%s\n%s\n' "$base" "$(shim first-impression-after-install)" > "$d/shim-ours.jsonl"
  printf '%s\n%s\n' "$base" "$(shim other-slice)" > "$d/shim-other.jsonl"
  got="$(followup_problems "$d/shim-ours.jsonl")"; [[ -z "$got" ]] || log_fail "TEST-3141: the shim follow-up resolved by its ride must pass, got: $got"
  got="$(followup_problems "$d/shim-other.jsonl")"; [[ -n "$got" ]] || log_fail "TEST-3141: the shim follow-up resolved by another ride must fail"
  got="$(node -e '
    const fs = require("fs"); const ls = fs.readFileSync(process.argv[1], "utf8").split("\n").filter((l) => l.startsWith("{")).map((l) => JSON.parse(l));
    const r = ls.filter((l) => l.type === "spec_amendment" && l.spec_id === "spec-provider-adapter-registry-slice" && String(l.ts) >= "2026-10-30T00:00:00Z" && /TEST-3014/.test(String(l.what || "")));
    process.stdout.write(String(r.length));
  ' "$LEDGER")" || log_fail "TEST-3141: ledger reader crashed"
  [[ "$got" == 1 ]] || log_fail "TEST-3141: want exactly one spec_amendment on spec-provider-adapter-registry-slice naming TEST-3014 dated 2026-10-30 or later (this ride; an earlier record from 2026-10-25 also names TEST-3014), found $got"
  log_pass "TEST-3141 the follow-up predicate passes open and resolved-by-this-ride, fails another resolver; the D8 amendment is on the ledger"
}

# --- TEST-3130..3134: SKILLS.md Quick Reference catalog (SPEC provider-adapter-surfaces-closing-slice D1-D3) ---
CAT_BASE="34b44269"

# mk_cat_root <dir> <with-catalog 1|0> — a three-wrapper scratch root whose mirrors are already generated.
# aai-alpha has a prompt file, aai-beta has a prompt file, aai-gamma only a node command in its body.
mk_cat_root() {
  local dir="$1" withcat="$2" n
  [[ -n "$dir" && "$dir" == /* ]] || log_fail "mk_cat_root: destination is empty or relative: [$dir]"
  rm -rf "$dir"
  mkdir -p "$dir/.aai/system" "$dir/.claude/skills"
  {
    printf 'trees:\n  - .agents/skills|carry|no\n  - .codex/skills|drop|yes\n  - .gemini/skills|drop|yes\n\nexclusions:\n'
  } > "$dir/.aai/system/HARNESS_SKILLS.yaml"
  for n in alpha beta gamma; do
    mkdir -p "$dir/.claude/skills/aai-$n"
    printf -- '---\nname: aai-%s\ndescription: Does the %s thing\n---\n\nBody of %s.\n' "$n" "$n" "$n" > "$dir/.claude/skills/aai-$n/SKILL.md"
  done
  printf '\nRun `node .aai/scripts/gen-gamma.mjs` first.\n' >> "$dir/.claude/skills/aai-gamma/SKILL.md"
  printf 'x\n' > "$dir/.aai/SKILL_ALPHA.prompt.md"
  printf 'x\n' > "$dir/.aai/SKILL_BETA.prompt.md"
  gen "$dir" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "mk_cat_root: mirror generation failed: $GEN_OUT"
  # the catalog section is added after the mirrors exist, so this helper never depends on catalog support
  if [[ "$withcat" == 1 ]]; then printf '\ncatalog:\n  - SKILLS.md|## Quick Reference\n' >> "$dir/.aai/system/HARNESS_SKILLS.yaml"; fi
}

# cat_md <dest> <row-names...> — a SKILLS.md with a Quick Reference table holding hand-written rows for the names.
cat_md() {
  local dest="$1" n; shift
  {
    printf '# Skills\n\n## Quick Reference\n\nintro\n\n| Skill | Description | Claude | Codex / Gemini |\n|-------|-------------|--------|----------------|\n'
    for n in "$@"; do printf '| %s | hand text for %s | `/%s` | hand codex |\n' "$n" "$n" "$n"; done
    printf '\n## Skills in Detail\n\n### aai-alpha\n'
  } > "$dest"
}

test_3130_catalog_check_reports_each_divergence() {
  log_info "TEST-3130: --check lists each missing and orphan Quick Reference row, prints OK, stays silent without the section..."
  local root="$TMP_ROOT/t3130" n
  mk_cat_root "$root" 1
  cat_md "$root/SKILLS.md" aai-alpha aai-beta
  gen "$root" --check
  [[ "$GEN_RC" -eq 1 ]] || log_fail "TEST-3130: a missing row must exit 1, got $GEN_RC: $GEN_OUT"
  n="$(count_lines_starting "$GEN_OUT" 'DIVERGE catalog ')"
  [[ "$n" -eq 1 && "$GEN_OUT" == *'DIVERGE catalog SKILLS.md: missing row aai-gamma'* ]] \
    || log_fail "TEST-3130: want exactly one 'missing row aai-gamma' line, got $n: $GEN_OUT"
  cat_md "$root/SKILLS.md" aai-alpha aai-beta aai-gamma aai-zeta
  gen "$root" --check
  n="$(count_lines_starting "$GEN_OUT" 'DIVERGE catalog ')"
  [[ "$GEN_RC" -eq 1 && "$n" -eq 1 && "$GEN_OUT" == *'DIVERGE catalog SKILLS.md: orphan row aai-zeta'* ]] \
    || log_fail "TEST-3130: want exactly one 'orphan row aai-zeta' line and exit 1, got rc=$GEN_RC n=$n: $GEN_OUT"
  cat_md "$root/SKILLS.md" aai-alpha aai-beta aai-gamma
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 && "$GEN_OUT" == *'OK: 3 skill(s) listed in the SKILLS.md Quick Reference'* ]] \
    || log_fail "TEST-3130: a matching root must exit 0 with the OK line naming 3, got rc=$GEN_RC: $GEN_OUT"
  # negative control: no catalog section means no catalog line, whatever SKILLS.md holds
  mk_cat_root "$root" 0
  cat_md "$root/SKILLS.md" aai-alpha
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 && "$GEN_OUT" != *catalog* ]] || log_fail "TEST-3130: no catalog section must print no catalog line, got rc=$GEN_RC: $GEN_OUT"
  # structural errors exit 2 naming the offender
  mk_cat_root "$root" 1
  gen "$root" --check
  [[ "$GEN_RC" -eq 2 && "$GEN_OUT" == *SKILLS.md* ]] || log_fail "TEST-3130: a declared but absent SKILLS.md must exit 2 naming it, got rc=$GEN_RC: $GEN_OUT"
  printf '# Skills\n\nno table here\n' > "$root/SKILLS.md"
  gen "$root" --check
  [[ "$GEN_RC" -eq 2 && "$GEN_OUT" == *'## Quick Reference'* ]] || log_fail "TEST-3130: an absent heading must exit 2 naming it, got rc=$GEN_RC: $GEN_OUT"
  log_pass "TEST-3130 catalog check reports missing and orphan rows, OK line, no-section silence, exit 2 on structure"
}

test_3131_catalog_write_renders_rows() {
  log_info "TEST-3131: --write appends the D2 rows, drops orphans, keeps old rows byte-equal and is idempotent..."
  local root="$TMP_ROOT/t3131" before after
  mk_cat_root "$root" 1
  cat_md "$root/SKILLS.md" aai-alpha aai-zeta
  gen "$root" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3131: --write failed rc=$GEN_RC: $GEN_OUT"
  {
    printf '# Skills\n\n## Quick Reference\n\nintro\n\n| Skill | Description | Claude | Codex / Gemini |\n|-------|-------------|--------|----------------|\n'
    printf '| aai-alpha | hand text for aai-alpha | `/aai-alpha` | hand codex |\n'
    printf '| aai-beta | Does the beta thing | `/aai-beta` | `"Read .aai/SKILL_BETA.prompt.md and follow it"` |\n'
    printf '| aai-gamma | Does the gamma thing | `/aai-gamma` | `node .aai/scripts/gen-gamma.mjs` |\n'
    printf '\n## Skills in Detail\n\n### aai-alpha\n'
  } > "$TMP_ROOT/t3131.expected"
  cmp -s "$TMP_ROOT/t3131.expected" "$root/SKILLS.md" || log_fail "TEST-3131: SKILLS.md differs from the D2 expectation: $(diff "$TMP_ROOT/t3131.expected" "$root/SKILLS.md" | qhead -n 8)"
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3131: --check after --write must exit 0, got $GEN_RC: $GEN_OUT"
  before="$(sha_file "$root/SKILLS.md")"
  gen "$root" --write
  after="$(sha_file "$root/SKILLS.md")"
  [[ "$before" == "$after" ]] || log_fail "TEST-3131: a second --write changed SKILLS.md"
  # CRLF file keeps its line ending
  cat_md "$root/SKILLS.md" aai-alpha
  sed 's/$/\r/' "$root/SKILLS.md" > "$TMP_ROOT/t3131.crlf" && cp "$TMP_ROOT/t3131.crlf" "$root/SKILLS.md"
  gen "$root" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3131: --write on a CRLF SKILLS.md failed: $GEN_OUT"
  sed 's/$/\r/' "$TMP_ROOT/t3131.expected" > "$TMP_ROOT/t3131.expected.crlf"
  cmp -s "$TMP_ROOT/t3131.expected.crlf" "$root/SKILLS.md" || log_fail "TEST-3131: a CRLF SKILLS.md must keep CRLF and gain the rows"
  log_pass "TEST-3131 --write renders D2 rows, removes orphans, is idempotent and CRLF-preserving"
}

test_3132_catalog_write_refusals() {
  log_info "TEST-3132: pipe description, symlinked SKILLS.md are refused with exit 2..."
  local root="$TMP_ROOT/t3132" before after
  mk_cat_root "$root" 1
  cat_md "$root/SKILLS.md" aai-alpha aai-beta
  printf -- '---\nname: aai-gamma\ndescription: Does a|b\n---\n\nRun `node .aai/scripts/gen-gamma.mjs`.\n' > "$root/.claude/skills/aai-gamma/SKILL.md"
  before="$(sha_file "$root/SKILLS.md")"
  gen "$root" --write
  after="$(sha_file "$root/SKILLS.md")"
  [[ "$GEN_RC" -eq 2 && "$GEN_OUT" == *'aai-gamma'* && "$GEN_OUT" == *'contains a pipe'* ]] \
    || log_fail "TEST-3132: a pipe in a description must exit 2 naming aai-gamma, got rc=$GEN_RC: $GEN_OUT"
  [[ "$before" == "$after" ]] || log_fail "TEST-3132: a refused --write must leave SKILLS.md byte-unchanged"
  # symlinked SKILLS.md
  mk_cat_root "$root" 1
  cat_md "$TMP_ROOT/t3132.real.md" aai-alpha
  ln -s "$TMP_ROOT/t3132.real.md" "$root/SKILLS.md"
  before="$(sha_file "$TMP_ROOT/t3132.real.md")"
  gen "$root" --write
  after="$(sha_file "$TMP_ROOT/t3132.real.md")"
  [[ "$GEN_RC" -eq 2 && "$GEN_OUT" == *SKILLS.md* && "$before" == "$after" ]] \
    || log_fail "TEST-3132: a symlinked SKILLS.md must be refused with exit 2 and the target untouched, got rc=$GEN_RC: $GEN_OUT"
  # symlinked parent directory of the catalog file
  mk_cat_root "$root" 1
  mkdir -p "$TMP_ROOT/t3132.realdir"
  cat_md "$TMP_ROOT/t3132.realdir/SKILLS.md" aai-alpha
  rm -f "$root/SKILLS.md"
  ln -s "$TMP_ROOT/t3132.realdir" "$root/docsdir"
  sed -i.bak 's@SKILLS.md|## Quick Reference@docsdir/SKILLS.md|## Quick Reference@' "$root/.aai/system/HARNESS_SKILLS.yaml"
  before="$(sha_file "$TMP_ROOT/t3132.realdir/SKILLS.md")"
  gen "$root" --write
  after="$(sha_file "$TMP_ROOT/t3132.realdir/SKILLS.md")"
  [[ "$GEN_RC" -eq 2 && "$GEN_OUT" == *'docsdir is a symlink'* && "$before" == "$after" ]] \
    || log_fail "TEST-3132: a symlinked catalog parent must be refused with exit 2 and the target untouched, got rc=$GEN_RC: $GEN_OUT"
  log_pass "TEST-3132 catalog write refusals leave SKILLS.md untouched"
}

test_3133_live_catalog_lists_all_wrappers() {
  log_info "TEST-3133: the live SKILLS.md lists all 44 wrappers once, keeps the $CAT_BASE rows, and matches --write..."
  local root="$TMP_ROOT/t3133" w line rows n
  env -u AAI_ROLE node "$GEN" --check > "$TMP_ROOT/t3133.out" 2>&1 && n=0 || n=$?
  [[ "$n" -eq 0 ]] || log_fail "TEST-3133: live --check must exit 0, got $n: $(cat "$TMP_ROOT/t3133.out")"
  grep -qF 'OK: 44 skill(s) listed in the SKILLS.md Quick Reference' "$TMP_ROOT/t3133.out" || log_fail "TEST-3133: the live OK line must name 44"
  for w in "$PROJECT_ROOT"/.claude/skills/*/; do
    w="$(basename "$w")"
    n="$(grep -c "^| $w | " "$PROJECT_ROOT/SKILLS.md" || true)"
    [[ "$n" -eq 1 ]] || log_fail "TEST-3133: $w must have exactly one Quick Reference row, found $n"
  done
  git -C "$PROJECT_ROOT" cat-file -e "$CAT_BASE^{commit}" 2>/dev/null || log_fail "TEST-3133: base commit $CAT_BASE is not in this clone (fetch-depth 0 needed)"
  git -C "$PROJECT_ROOT" show "$CAT_BASE:SKILLS.md" > "$TMP_ROOT/t3133.base.md"
  n=0
  while IFS= read -r line; do
    [[ "$line" == '| aai-'* ]] || continue
    n=$((n + 1))
    # delete-retired-launchers: the skill is deleted, so its row must be gone.
    if [[ "$line" == '| aai-canonicalize | '* ]]; then
      if grep -qF -- '| aai-canonicalize |' "$PROJECT_ROOT/SKILLS.md"; then log_fail "TEST-3133: the aai-canonicalize row must be gone"; fi
      continue
    fi
    # core-install-script-skills-and-prompt-flag: only the Codex cell changed, from the --prompt-file flag to a plain prompt.
    line="$(sed 's/`--prompt-file \([^`]*\)`/`"Read \1 and follow it"`/' <<<"$line")"
    grep -qxF -- "$line" "$PROJECT_ROOT/SKILLS.md" || log_fail "TEST-3133: baseline row changed or lost: ${line:0:80}"
  done < "$TMP_ROOT/t3133.base.md"
  [[ "$n" -eq 37 ]] || log_fail "TEST-3133: the $CAT_BASE blob must hold 37 rows, found $n (suite bug)"
  # the eight generated rows equal what --write renders from a copy that lacks them
  mk_root "$root"
  cp "$PROJECT_ROOT/SKILLS.md" "$root/SKILLS.md"
  cp "$PROJECT_ROOT"/.aai/SKILL_*.prompt.md "$root/.aai/"
  rows="aai-factory-report aai-live aai-merge aai-release aai-roadmap aai-security-audit aai-tech aai-tests-audit"
  for w in $rows; do sed -i.bak "/^| $w | /d" "$root/SKILLS.md"; done
  rm -f "$root/SKILLS.md.bak"
  gen "$root" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3133: scratch --write failed: $GEN_OUT"
  cmp -s "$root/SKILLS.md" "$PROJECT_ROOT/SKILLS.md" || log_fail "TEST-3133: the live SKILLS.md differs from what --write renders: $(diff "$root/SKILLS.md" "$PROJECT_ROOT/SKILLS.md" | qhead -n 6)"
  log_pass "TEST-3133 the live Quick Reference lists 44 wrappers and keeps the 36 baseline rows that still have a wrapper"
}

test_3134_catalog_wiring() {
  log_info "TEST-3134: the selector, PROFILES core and line caps wire the catalog..."
  local p out lines lib=".aai/scripts/lib/skills-catalog.mjs"
  for p in SKILLS.md .claude/skills/aai-zz-new/SKILL.md "$lib"; do
    out="$(printf '%s\n' "$p" | node "$SELECT" --files-from - --repo-root "$PROJECT_ROOT")"
    [[ "$out" == 'FULL_RUN reason=shared-lib '* || "$out" == *'SELECTED aai-harness-shims '* ]] \
      || log_fail "TEST-3134: $p must select aai-harness-shims, got: $out"
  done
  # the lib sits under lib/**, whose shared-lib rule may escalate to a full run; the two other paths must select it by name
  for p in SKILLS.md .claude/skills/aai-zz-new/SKILL.md; do
    out="$(printf '%s\n' "$p" | node "$SELECT" --files-from - --repo-root "$PROJECT_ROOT")"
    [[ "$out" == *'SELECTED aai-harness-shims '* ]] || log_fail "TEST-3134: $p must select aai-harness-shims by name, got: $out"
  done
  grep -qxF "      - $lib" "$PROJECT_ROOT/tests/skills/suite-map.yaml" || log_fail "TEST-3134: suite-map.yaml aai-harness-shims must list $lib"
  sed -n '/^core:/,/^extended:/p' "$PROJECT_ROOT/.aai/system/PROFILES.yaml" > "$TMP_ROOT/t3134.core"
  grep -qxF "  - $lib" "$TMP_ROOT/t3134.core" || log_fail "TEST-3134: $lib is not in the core list of PROFILES.yaml"
  lines="$(wc -l < "$PROJECT_ROOT/$lib" | tr -d ' ')"
  [[ "$lines" -le 200 ]] || log_fail "TEST-3134: $lib has $lines lines, cap 200"
  lines="$(wc -l < "$GEN" | tr -d ' ')"
  [[ "$lines" -le 720 ]] || log_fail "TEST-3134: sync-harness-skills.mjs has $lines lines, cap 720"
  log_pass "TEST-3134 selector rows, PROFILES core row and line caps hold"
}

# Spec-AC-10: the catalog covers universal skills only (a project-generated wrapper is left out, never an error).
test_3142_catalog_excludes_project_wrappers() {
  log_info "TEST-3142: a bootstrap-shaped wrapper with no universal source is excluded, not refused..."
  local root="$TMP_ROOT/t3142" before after
  mk_cat_root "$root" 1
  cat_md "$root/SKILLS.md" aai-alpha aai-beta aai-gamma
  mkdir -p "$root/.claude/skills/aai-test-unit"
  printf -- '---\nname: aai-test-unit\ndescription: Run unit tests (Jest)\n---\n\n# Unit tests\n\nRun `bash .aai/scripts/aai-run-tests.sh npm test`.\n' > "$root/.claude/skills/aai-test-unit/SKILL.md"
  before="$(sha_file "$root/SKILLS.md")"
  gen "$root" --write
  after="$(sha_file "$root/SKILLS.md")"
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-3142: --write with a project wrapper must exit 0, got rc=$GEN_RC: $GEN_OUT"
  [[ "$before" == "$after" ]] || log_fail "TEST-3142: no row may be added or removed for a project wrapper"
  /usr/bin/grep -q 'aai-test-unit' "$root/SKILLS.md" && log_fail "TEST-3142: SKILLS.md must not gain a project wrapper row"
  [[ -f "$root/.codex/skills/aai-test-unit/SKILL.md" ]] || log_fail "TEST-3142: the mirrors must still be regenerated for the project wrapper"
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 && "$GEN_OUT" == *'OK: 3 skill(s) listed'* ]] || log_fail "TEST-3142: --check must be OK for 3 universal skills, got rc=$GEN_RC: $GEN_OUT"
  log_pass "TEST-3142 project wrappers are excluded from the catalog; mirrors still regenerate"
}

# Spec-AC-11: a catalog or shim path may not leave the root under either separator.
test_3143_catalog_path_traversal_refused() {
  log_info "TEST-3143: a catalog path with a parent segment under / or backslash exits 2..."
  local root="$TMP_ROOT/t3143" bad before after
  for bad in '../outside.md' '..\outside.md' 'docs\..\..\outside.md'; do
    mk_cat_root "$root" 0
    printf 'outside\n' > "$TMP_ROOT/outside.md"
    printf '\ncatalog:\n  - %s|## Quick Reference\n' "$bad" >> "$root/.aai/system/HARNESS_SKILLS.yaml"
    before="$(sha_file "$TMP_ROOT/outside.md")"
    gen "$root" --write
    after="$(sha_file "$TMP_ROOT/outside.md")"
    [[ "$GEN_RC" -eq 2 && "$GEN_OUT" == *'escapes the root'* && "$before" == "$after" ]] || log_fail "TEST-3143: $bad must exit 2 naming the escape with the outside file untouched, got rc=$GEN_RC: $GEN_OUT"
    gen "$root" --check
    [[ "$GEN_RC" -eq 2 && "$GEN_OUT" == *'escapes the root'* ]] || log_fail "TEST-3143: $bad must exit 2 on --check, got rc=$GEN_RC: $GEN_OUT"
  done
  log_pass "TEST-3143 parent segments under both separators are refused"
}

# --- TEST-3135 / TEST-3136 (CRLF Copilot shim overrides, Spec-AC-05) -----------
# crlf_copilot_cases <id> <engine>: fixture (e) is an auto-merged shim (BASE_REF blob plus a
# marker block holding one real rule) saved with CRLF line ends; fixture (f) is the source shim
# plus a marker block holding the 070a6163 shipped blob, also CRLF. Sets CRLF_E_DST.
crlf_copilot_cases() {  # <id> <engine>
  local id="$1" engine="$2" base="$TMP_ROOT/$1-$2" src="$PROJECT_ROOT/$COPILOT_REL" dst log
  local blob_a="$base-blob-a.md" blob_b="$base-blob-b.md" rule='- CRLF PROJECT RULE: always run the linter first'
  git -C "$PROJECT_ROOT" cat-file -e "$BASE_REF^{commit}" 2>/dev/null || log_fail "$id: base commit $BASE_REF is not in this clone (fetch-depth 0 needed)"
  git -C "$PROJECT_ROOT" show "$BASE_REF:$COPILOT_REL" > "$blob_a"
  git -C "$PROJECT_ROOT" show "070a6163:$COPILOT_REL" > "$blob_b"
  # (e) CRLF auto-merged shim with a real override
  dst="$base-e"; seed_target "$dst" "$blob_a"
  {
    cat "$blob_a"
    printf '\n---\n## Project Overrides (auto-merged)\n\n<!-- AAI-PROJECT-OVERRIDES:START -->\n%s\n<!-- AAI-PROJECT-OVERRIDES:END -->\n' "$rule"
  } | sed 's/$/\r/' > "$dst/$COPILOT_REL"
  run_sync "$engine" "$dst"
  log="$(cat "$dst.sync.log")"
  [[ "$log" == *'MERGE preserved project overrides'* ]] || log_fail "$id (e): $engine must log the MERGE line, got: $log"
  [[ "$log" != *'unmodified shipped shim replaced'* ]] || log_fail "$id (e): $engine must not log shipped-replaced for a real CRLF override"
  tr -d '\r' < "$dst/$COPILOT_REL" | sed -n '/AAI-PROJECT-OVERRIDES:START/,/AAI-PROJECT-OVERRIDES:END/p' | qgrep -qxF -e "$rule" \
    || log_fail "$id (e): the rule line is not between the markers of the target shim"
  /usr/bin/grep -qF -e "$rule" "$dst/docs/ai/project-overrides/copilot-instructions.project.md" \
    || log_fail "$id (e): the rule line is not in the override file"
  CRLF_E_DST="$dst"
  # (f) CRLF shim whose block holds a shipped blob is still replaced byte-equal
  dst="$base-f"; seed_target "$dst" "$src"
  {
    cat "$src"
    printf '\n---\n## Project Overrides (auto-merged)\n\n<!-- AAI-PROJECT-OVERRIDES:START -->\n'
    cat "$blob_b"
    printf '<!-- AAI-PROJECT-OVERRIDES:END -->\n'
  } | sed 's/$/\r/' > "$dst/$COPILOT_REL"
  run_sync "$engine" "$dst"
  cmp -s "$src" "$dst/$COPILOT_REL" || log_fail "$id (f): a CRLF shim holding a shipped blob must end byte-equal to the source ($engine)"
}

test_3135_sync_sh_keeps_crlf_overrides() {
  log_info "TEST-3135: aai-sync.sh keeps a real override in a CRLF Copilot shim..."
  crlf_copilot_cases TEST-3135 sh
  [[ "$(grep -c $'\r' "$CRLF_E_DST/docs/ai/project-overrides/copilot-instructions.project.md" || true)" -eq 0 ]] \
    || log_fail "TEST-3135 (e): the override file must hold no CR"
  log_pass "TEST-3135 aai-sync.sh keeps CRLF project overrides and still replaces a CRLF shipped blob"
}

test_3136_sync_ps1_matches_sh_on_crlf() {
  log_info "TEST-3136: aai-sync.ps1 gives the same CRLF outcome as aai-sync.sh..."
  need_pwsh TEST-3136 || return 0
  local sh_e ps_e f="copilot-instructions.project.md"
  crlf_copilot_cases TEST-3136 sh
  sh_e="$CRLF_E_DST"
  crlf_copilot_cases TEST-3136 ps1
  ps_e="$CRLF_E_DST"
  [[ "$(tr -d '\r' < "$sh_e/docs/ai/project-overrides/$f" | sed 's/[[:space:]]*$//')" == "$(tr -d '\r' < "$ps_e/docs/ai/project-overrides/$f" | sed 's/[[:space:]]*$//')" ]] \
    || log_fail "TEST-3136: the sh and ps1 override files differ after removing CR and trailing whitespace"
  log_pass "TEST-3136 aai-sync.sh and aai-sync.ps1 agree on CRLF Copilot overrides"
}

# --- dispatch ------------------------------------------------------------------
finish_pwsh_check() {
  if [[ "$PWSH_ARM_SKIPPED" -eq 1 && "${AAI_ALLOW_PWSH_SKIP:-}" != "1" ]]; then
    log_fail "pwsh is absent, so a PowerShell arm did not run; install pwsh or set AAI_ALLOW_PWSH_SKIP=1 to accept the skip"
  fi
}

# --- skill description canonical-prompt pointer (TEST-4130..4136, 4139, 4140) ------------------------
PTR_SHIP=" Run by reading .aai/SKILL_SHIP.prompt.md first."

# ptr_case <id> <root> <expect-rc> <wrapper> <reason> — after --write, --check exits <rc> with exactly one pointer line.
ptr_expect() {
  local id="$1" root="$2" rc="$3" wrapper="$4" reason="$5" n
  gen "$root" --write
  [[ "$GEN_RC" -eq 0 ]] || log_fail "$id: --write must exit 0, got $GEN_RC: $GEN_OUT"
  gen "$root" --check
  [[ "$GEN_RC" -eq "$rc" ]] || log_fail "$id: --check must exit $rc for $wrapper, got $GEN_RC: $GEN_OUT"
  n="$(count_lines_starting "$GEN_OUT" "DIVERGE pointer ")"
  [[ "$n" -eq 1 ]] || log_fail "$id: want exactly one DIVERGE pointer line for $wrapper, got $n: $GEN_OUT"
  [[ "$GEN_OUT" == *"DIVERGE pointer $wrapper: $reason"* ]] || log_fail "$id: want [DIVERGE pointer $wrapper: $reason], got: $GEN_OUT"
}

test_4130_live_wrappers_carry_pointer() {
  log_info "TEST-4130: the 44 live wrappers carry one D1 pointer to an existing file..."
  local out
  gen "$PROJECT_ROOT" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-4130: --check on the live tree must exit 0, got $GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" == *'OK: 44 wrapper description(s) name their canonical source'* ]] || log_fail "TEST-4130: the pointer OK line is missing: $GEN_OUT"
  out="$(H wrapper-audit "$PROJECT_ROOT" live)" || log_fail "TEST-4130: an independent reader found a bad description: $out"
  [[ "$out" == 'count=44' ]] || log_fail "TEST-4130: want count=44, got: $out"
  log_pass "TEST-4130 every live wrapper description names its canonical source"
}

test_4131_pointer_refusals() {
  log_info "TEST-4131: a missing, dangling, foreign or unbacked pointer is named by exactly one DIVERGE pointer line..."
  local root="$TMP_ROOT/t4131" f
  f=".claude/skills/aai-ship/SKILL.md"
  mk_root "$root"; gen "$root" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-4131: the unmutated fixture must exit 0, got $GEN_RC: $GEN_OUT"
  mk_root "$root"; H replace "$root/$f" "$PTR_SHIP" ""
  ptr_expect TEST-4131 "$root" 1 aai-ship "description lacks the canonical pointer"
  mk_root "$root"; H replace "$root/$f" "SKILL_SHIP.prompt.md first." "SKILL_NOPE.prompt.md first."
  ptr_expect TEST-4131 "$root" 1 aai-ship "names missing file .aai/SKILL_NOPE.prompt.md"
  mk_root "$root"; H replace "$root/$f" "SKILL_SHIP.prompt.md first." "SKILL_LOOP.prompt.md first."
  ptr_expect TEST-4131 "$root" 1 aai-ship "names .aai/SKILL_LOOP.prompt.md, the body runs .aai/SKILL_SHIP.prompt.md"
  mk_root "$root"; H set-body "$root/$f" $'\nRead the instructions somewhere else.\n'
  ptr_expect TEST-4131 "$root" 1 aai-ship "the body names no canonical source"
  log_pass "TEST-4131 the four pointer refusals each name one wrapper and one reason"
}

test_4132_yaml_safe_scalar() {
  log_info "TEST-4132: a colon-space or inner quote in a description is refused, the quoted form passes..."
  local root="$TMP_ROOT/t4132" f line n
  f=".claude/skills/aai-ship/SKILL.md"
  mk_root "$root"; H set-desc "$root/$f" "Use when X: do Y.$PTR_SHIP"
  ptr_expect TEST-4132 "$root" 1 aai-ship "description is not a YAML-safe one-line scalar"
  mk_root "$root"; H set-desc "$root/$f" "\"Use when \"quoted\" Y.$PTR_SHIP\""
  ptr_expect TEST-4132 "$root" 1 aai-ship "description is not a YAML-safe one-line scalar"
  mk_root "$root"; H set-desc "$root/$f" "Use when X #tag.$PTR_SHIP"
  ptr_expect TEST-4132 "$root" 1 aai-ship "description is not a YAML-safe one-line scalar"
  mk_root "$root"; H set-desc "$root/$f" "- Use when X.$PTR_SHIP"
  ptr_expect TEST-4132 "$root" 1 aai-ship "description is not a YAML-safe one-line scalar"
  mk_root "$root"; H set-desc "$root/$f" "\"Use when X: do Y.$PTR_SHIP\""
  gen "$root" --write; gen "$root" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-4132: the double-quoted text must exit 0, got $GEN_RC: $GEN_OUT"
  for n in aai-debug aai-deslop aai-loop; do
    line="$(grep -m1 '^description: ' "$PROJECT_ROOT/.claude/skills/$n/SKILL.md")" || line=""
    [[ "$line" == 'description: "'* ]] || log_fail "TEST-4132: $n must be double-quoted, got: $line"
  done
  line="$(grep -m1 '^description: ' "$PROJECT_ROOT/.claude/skills/aai-wrap-up/SKILL.md")" || line=""
  [[ "$line" == "description: '"* ]] || log_fail "TEST-4132: aai-wrap-up must be single-quoted, got: $line"
  mk_root "$root"; H replace "$root/$f" $'\nname: aai-ship\n' $'\nname: aai-ship\ndescription: "A second key. Run by reading .aai/SKILL_SHIP.prompt.md first."\n'
  ptr_expect TEST-4132 "$root" 1 aai-ship "description is declared 2 times, want exactly one"
  log_pass "TEST-4132 descriptions must be YAML-safe one-line scalars"
}

test_4133_length_limit() {
  log_info "TEST-4133: 1025 code points is refused, 1024 passes..."
  local root="$TMP_ROOT/t4133" f=".claude/skills/aai-ship/SKILL.md"
  mk_root "$root"; H desc-len "$root/$f" 1025
  ptr_expect TEST-4133 "$root" 1 aai-ship "description is 1025 characters, over the 1024 limit"
  mk_root "$root"; H desc-len "$root/$f" 1024
  gen "$root" --write; gen "$root" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-4133: a 1024 code point description must exit 0, got $GEN_RC: $GEN_OUT"
  log_pass "TEST-4133 the 1024 limit counts code points"
}

# ptr_bad_section <root> <label> <cause> <rows-printf-format> — a malformed pointer: section exits 2 in both modes and writes nothing.
ptr_bad_section() {
  local root="$1" label="$2" cause="$3" fmt="$4" before after mode
  mk_cat_root "$root" 0
  printf '\npointer:\n' >> "$root/.aai/system/HARNESS_SKILLS.yaml"
  if [[ -n "$fmt" ]]; then printf "$fmt" >> "$root/.aai/system/HARNESS_SKILLS.yaml"; fi
  printf 'tampered\n' >> "$root/.agents/skills/aai-alpha/SKILL.md"
  before="$(H tree-hash "$root/.claude/skills" "$root/.agents/skills" "$root/.codex/skills" "$root/.gemini/skills")"
  for mode in --check --write; do
    gen "$root" "$mode"
    [[ "$GEN_RC" -eq 2 ]] || log_fail "TEST-4134: [$label] $mode must exit 2, got $GEN_RC: $GEN_OUT"
    [[ "$GEN_OUT" == *"$cause"* ]] || log_fail "TEST-4134: [$label] $mode must name [$cause], got: $GEN_OUT"
    after="$(H tree-hash "$root/.claude/skills" "$root/.agents/skills" "$root/.codex/skills" "$root/.gemini/skills")"
    [[ "$before" == "$after" ]] || log_fail "TEST-4134: [$label] $mode changed a tree"
  done
}

test_4134_pointer_section_opt_in_and_refusals() {
  log_info "TEST-4134: no pointer section checks nothing; six malformed sections exit 2 and write nothing..."
  local root="$TMP_ROOT/t4134"
  mk_cat_root "$root" 0
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-4134: a manifest without the section must exit 0, got $GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" != *pointer* && "$GEN_OUT" != *'canonical source'* ]] || log_fail "TEST-4134: no pointer line may print without the section: $GEN_OUT"
  ptr_bad_section "$root" max-0 "from 1 to 1024" '  - 0|src\n'
  ptr_bad_section "$root" max-1025 "from 1 to 1024" '  - 1025|src\n'
  ptr_bad_section "$root" max-abc "not an integer" '  - abc|src\n'
  ptr_bad_section "$root" empty-source "source is empty" '  - 5|\n'
  ptr_bad_section "$root" two-rows "exactly one row" '  - 5|a\n  - 6|b\n'
  ptr_bad_section "$root" zero-rows "exactly one row" ''
  log_pass "TEST-4134 the pointer section is opt-in and its refusals leave the trees untouched"
}

test_4135_consumer_shaped_exceptions() {
  log_info "TEST-4135: a profile-extended target is excused, an unlisted one is not, a dynamic wrapper is skipped..."
  local root="$TMP_ROOT/t4135" row=".aai/scripts/generate-overview.mjs"
  mk_root "$root"; rm -f "$root/$row"
  gen "$root" --check
  [[ "$GEN_RC" -eq 0 && "$GEN_OUT" == *'OK: 44 wrapper description(s) name their canonical source'* ]] \
    || log_fail "TEST-4135: an extended-listed absent target must pass, got rc=$GEN_RC: $GEN_OUT"
  grep -vxF "  - $row" "$root/.aai/system/PROFILES.yaml" > "$root/profiles.new" || true
  mv "$root/profiles.new" "$root/.aai/system/PROFILES.yaml"
  gen "$root" --check
  [[ "$GEN_RC" -eq 1 && "$GEN_OUT" == *"DIVERGE pointer aai-overview: names missing file $row"* ]] \
    || log_fail "TEST-4135: an unlisted absent target must be named missing, got rc=$GEN_RC: $GEN_OUT"
  mk_root "$root"
  mkdir -p "$root/.claude/skills/aai-test-unit"
  printf -- '---\nname: aai-test-unit\ndescription: Run unit tests (Jest)\n---\n\n<!-- AAI-DYNAMIC-SKILL:START -->\nRun `bash .aai/scripts/aai-run-tests.sh npm test`.\n<!-- AAI-DYNAMIC-SKILL:END -->\n' > "$root/.claude/skills/aai-test-unit/SKILL.md"
  gen "$root" --write; gen "$root" --check
  [[ "$GEN_RC" -eq 0 ]] || log_fail "TEST-4135: a dynamic wrapper must not fail --check, got $GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" == *'SKIPPED pointer aai-test-unit: project-generated (AAI-DYNAMIC-SKILL marker)'* ]] || log_fail "TEST-4135: the SKIPPED line is missing: $GEN_OUT"
  [[ "$GEN_OUT" == *'OK: 44 wrapper description(s) name their canonical source'* ]] || log_fail "TEST-4135: the count must stay 44: $GEN_OUT"
  H replace "$root/.claude/skills/aai-test-unit/SKILL.md" "AAI-DYNAMIC-SKILL:START" "NOT-A-MARKER"
  gen "$root" --write; gen "$root" --check
  [[ "$GEN_RC" -eq 1 && "$GEN_OUT" == *'DIVERGE pointer aai-test-unit: description lacks the canonical pointer'* ]] \
    || log_fail "TEST-4135: without the marker the wrapper must be checked, got rc=$GEN_RC: $GEN_OUT"
  mk_root "$root"
  mkdir -p "$root/.claude/skills/deploy-notes"
  printf -- '---\nname: deploy-notes\ndescription: Notes on how we deploy the app to staging.\n---\n\nRead docs/deploy.md.\n' > "$root/.claude/skills/deploy-notes/SKILL.md"
  gen "$root" --write; gen "$root" --check
  [[ "$GEN_RC" -eq 0 && "$GEN_OUT" != *'DIVERGE pointer deploy-notes'* ]] || log_fail "TEST-4135: a user skill without a pointer must pass, got rc=$GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" == *'SKIPPED pointer deploy-notes: not an AAI wrapper'* ]] || log_fail "TEST-4135: a non-aai skill must be named SKIPPED, got: $GEN_OUT"
  mkdir -p "$root/.claude/skills/aai-project-deploy"
  printf -- '---\nname: aai-project-deploy\ndescription: Project owned deploy helper.\n---\n\nRead docs/deploy.md.\n' > "$root/.claude/skills/aai-project-deploy/SKILL.md"
  gen "$root" --write; gen "$root" --check
  [[ "$GEN_RC" -eq 0 && "$GEN_OUT" != *'DIVERGE pointer aai-project-deploy'* ]] || log_fail "TEST-4135: an aai-project-* skill must not be checked, got rc=$GEN_RC: $GEN_OUT"
  [[ "$GEN_OUT" == *'SKIPPED pointer aai-project-deploy: not an AAI wrapper'* ]] || log_fail "TEST-4135: an aai-project-* skill must be named SKIPPED, got: $GEN_OUT"
  [[ "$GEN_OUT" == *'OK: 44 wrapper description(s) name their canonical source'* ]] || log_fail "TEST-4135: skipped skills must not be counted: $GEN_OUT"
  mkdir -p "$root/.claude/skills/aai-no-pointer"
  printf -- '---\nname: aai-no-pointer\ndescription: A wrapper with no canonical pointer.\n---\n\nRead docs/deploy.md.\n' > "$root/.claude/skills/aai-no-pointer/SKILL.md"
  gen "$root" --write; gen "$root" --check
  [[ "$GEN_RC" -eq 1 && "$GEN_OUT" == *'DIVERGE pointer aai-no-pointer: description lacks the canonical pointer'* ]] \
    || log_fail "TEST-4135: an aai- wrapper without a pointer must still fail, got rc=$GEN_RC: $GEN_OUT"
  log_pass "TEST-4135 the consumer-shaped exceptions are named, never silent"
}

# consumer_sync <dst> [flags...] — the real aai-sync into a fresh git consumer, HOME and cache inside the fixture.
consumer_sync() {
  local dst="$1"; shift
  [[ -n "$dst" && "$dst" == /* ]] || log_fail "consumer_sync: destination is empty or relative: [$dst]"
  rm -rf "$dst"; mkdir -p "$dst" "$dst.home/.cache"
  git -C "$dst" init -q -b main
  env -u AAI_ROLE HOME="$dst.home" XDG_CACHE_HOME="$dst.home/.cache" node "$PROJECT_ROOT/.aai/scripts/aai-sync.mjs" "$dst" "$@" > "$dst.sync.log" 2>&1 \
    || log_fail "consumer_sync: aai-sync into $dst failed: $(tail -5 "$dst.sync.log")"
}

test_4136_consumer_view_after_sync() {
  log_info "TEST-4136: default and core consumers carry the pointer descriptions in all four trees..."
  local mode dst out want
  for mode in consumer core; do
    dst="$TMP_ROOT/t4136-$mode"
    want=44
    # A core install has no wrapper whose prompt or script it leaves out (first-impression-after-install, core-install-script-skills-and-prompt-flag).
    [[ "$mode" != core ]] || want=21
    if [[ "$mode" == core ]]; then consumer_sync "$dst" --profile core; else consumer_sync "$dst"; fi
    out="$(H wrapper-audit "$dst" "$mode")" || log_fail "TEST-4136: $mode consumer: $out"
    [[ "$out" == "count=$want" ]] || log_fail "TEST-4136: $mode consumer: want count=$want, got: $out"
    gen "$dst" --check
    [[ "$GEN_RC" -eq 0 && "$GEN_OUT" == *"OK: $want wrapper description(s) name their canonical source"* ]] \
      || log_fail "TEST-4136: $mode consumer's own --check must exit 0 with the pointer OK line, got $GEN_RC: $GEN_OUT"
  done
  log_pass "TEST-4136 both consumers read the pointer in every tree and pass their own --check"
}

test_4139_docs_hub_catalog_carries_descriptions() {
  log_info "TEST-4139: docs/skill-catalog-data.json carries every source description..."
  local out
  out="$(H catalog-audit "$PROJECT_ROOT")" || log_fail "TEST-4139: the committed catalog differs from the source descriptions: $out"
  [[ "$out" == 'count=44 bad=' ]] || log_fail "TEST-4139: unexpected audit output: $out"
  log_pass "TEST-4139 the committed catalog carries the pointer descriptions"
}

test_4140_changelog_heading() {
  log_info "TEST-4140: CHANGELOG.md holds the pointer entry heading..."
  grep -qE '^## (\[unreleased\]|\[v?[0-9]{4}\.[0-9]{2}\.[0-9]{2}\]) — Skill wrappers name their canonical source; /aai-ship never ends a turn silently$' "$PROJECT_ROOT/CHANGELOG.md" \
    || log_fail "TEST-4140: CHANGELOG.md lacks the heading for the skill description pointer entry"
  log_pass "TEST-4140 the CHANGELOG names the entry"
}

# --- first-impression-after-install: TEST-9744 to TEST-9746 --------------------------------
test_9744_start_command_without_flag() {
  log_info "TEST-9744: CODEX.md and GEMINI.md start a skill with a plain prompt, no --prompt-file flag..."
  local f cli body
  for f in CODEX.md GEMINI.md .aai/system/HARNESS_SHIMS.md; do
    body="$(cat "$PROJECT_ROOT/$f")"
    [[ "$body" != *'--prompt-file'* ]] || log_fail "TEST-9744: $f names the --prompt-file flag no vendor documents"
  done
  for cli in codex gemini; do
    f=CODEX.md; [[ "$cli" == codex ]] || f=GEMINI.md
    body="$(cat "$PROJECT_ROOT/$f")"
    [[ "$body" == *"\`$cli \"Read .aai/SKILL_INTAKE.prompt.md and follow it\"\`"* ]] || log_fail "TEST-9744: $f lacks the $cli start command"
  done
  log_pass "TEST-9744 the shims start a skill with the positional prompt both vendors document"
}

test_9962_no_live_text_names_the_flag() {
  log_info "TEST-9962: no shipped text or product doc names the --prompt-file flag..."
  local hits f cli
  # .aai, the skill trees, the root documents and the live docs; history (specs, issues, analysis, changelog) stays as written
  hits="$(cd "$PROJECT_ROOT" && git grep -n -F -e '--prompt-file' -- .aai .claude .codex .gemini .agents SKILLS.md README.md AGENTS.md CLAUDE.md CODEX.md GEMINI.md docs/product docs/USER_GUIDE.md)" || true
  [[ -z "$hits" ]] || log_fail "TEST-9962: the flag no vendor documents is still named:"$'\n'"$hits"
  for f in .aai/AGENTS.md SKILLS.md docs/product/issues-skill.md; do
    [[ "$(cat "$PROJECT_ROOT/$f")" == *'codex "Read .aai/SKILL_'*'.prompt.md and follow it"'* ]] || log_fail "TEST-9962: $f lacks the codex start command"
  done
  [[ "$(cat "$PROJECT_ROOT/.aai/SUBAGENT_PROTOCOL.md")" == *'claude -p "Read .aai/VALIDATION.prompt.md and follow it"'* ]] || log_fail "TEST-9962: SUBAGENT_PROTOCOL.md lacks the claude start command"
  for cli in codex gemini; do
    [[ "$(cat "$PROJECT_ROOT/SKILLS.md")" == *"\`$cli \"Read .aai/SKILL_<NAME>.prompt.md and follow it\"\`"* ]] || log_fail "TEST-9962: SKILLS.md lacks the $cli row"
  done
  log_pass "TEST-9962 every start command in the live texts is one the vendor documents"
}

test_9745_ship_description_names_scope_question() {
  log_info "TEST-9745: every aai-ship description names the scope question before the ride..."
  local f line n=0
  for f in .claude/skills/aai-ship/SKILL.md .codex/skills/aai-ship/SKILL.md .gemini/skills/aai-ship/SKILL.md .agents/skills/aai-ship/SKILL.md \
           .codex/skills/README.md .gemini/skills/README.md docs/skill-catalog-data.json; do
    while IFS= read -r line; do
      [[ "$line" == *'pausing only at one checkpoint at the merge'* ]] || continue
      n=$((n + 1))
      [[ "$line" == *'asking one scope question before the ride'* ]] || log_fail "TEST-9745: $f does not name the scope question"
    done < "$PROJECT_ROOT/$f"
  done
  [[ "$n" -eq 7 ]] || log_fail "TEST-9745: want 7 copies of the description, found $n"
  log_pass "TEST-9745 all 7 copies of the aai-ship description name the scope question"
}

test_9746_grok_build_is_named() {
  log_info "TEST-9746: README.md and SKILL_META name Grok Build (formerly Cursor)..."
  local f body
  for f in README.md .aai/SKILL_META.prompt.md; do
    body="$(cat "$PROJECT_ROOT/$f")"
    [[ "$body" == *'Grok Build (formerly Cursor)'* ]] || log_fail "TEST-9746: $f does not name Grok Build (formerly Cursor)"
    body="${body//(formerly Cursor)/}"
    [[ "$body" != *Cursor* ]] || log_fail "TEST-9746: $f still names Cursor on its own"
  done
  log_pass "TEST-9746 both files use the current product name"
}

ALL_TESTS=(
  test_3001_shims_render_from_registry
  test_3002_copilot_lists_no_skills
  test_3003_check_reports_each_divergence
  test_3004_write_restores_and_is_idempotent
  test_3005_shim_paths_select_the_gate
  test_3007_shipped_list_complete
  test_3008_sync_sh_recognises_shipped_copilot
  test_3009_sync_ps1_recognises_shipped_copilot
  test_3010_sync_sh_installs_agents_md
  test_3011_sync_ps1_installs_agents_md
  test_3012_pr501_amendments_signed
  test_3013_autonomous_loop_names_classify
  test_3014_profiles_caps_followups
  test_3141_followup_predicate_arms
  test_3015_write_refuses_symlinked_shim_paths
  test_3016_write_refuses_other_unreal_paths
  test_3130_catalog_check_reports_each_divergence
  test_3131_catalog_write_renders_rows
  test_3132_catalog_write_refusals
  test_3133_live_catalog_lists_all_wrappers
  test_3134_catalog_wiring
  test_3142_catalog_excludes_project_wrappers
  test_3143_catalog_path_traversal_refused
  test_3135_sync_sh_keeps_crlf_overrides
  test_3136_sync_ps1_matches_sh_on_crlf
  test_4130_live_wrappers_carry_pointer
  test_4131_pointer_refusals
  test_4132_yaml_safe_scalar
  test_4133_length_limit
  test_4134_pointer_section_opt_in_and_refusals
  test_4135_consumer_shaped_exceptions
  test_4136_consumer_view_after_sync
  test_4139_docs_hub_catalog_carries_descriptions
  test_4140_changelog_heading
  test_9744_start_command_without_flag
  test_9962_no_live_text_names_the_flag
  test_9745_ship_description_names_scope_question
  test_9746_grok_build_is_named
)

main() {
  echo "=== Test Suite: $TEST_NAME ==="
  check_deps
  local t fn
  if [[ "${1:-}" == "--test" ]]; then
    t="${2:-}"
    [[ "$t" =~ ^TEST-[0-9]+$ ]] || log_fail "--test wants TEST-<n>, got [$t]"
    fn="$(compgen -A function "test_${t#TEST-}_" | qhead -n1)" || fn=""
    [[ -n "$fn" ]] || log_fail "no test function for $t (TEST-3006 lives in test-aai-hygiene-pack.sh test_111)"
    "$fn"
    finish_pwsh_check
    return 0
  fi
  if [[ $# -ge 1 ]]; then
    declare -F "$1" >/dev/null 2>&1 || log_fail "unknown test function: $1"
    "$1"
    finish_pwsh_check
    return 0
  fi
  for t in "${ALL_TESTS[@]}"; do "$t"; done
  finish_pwsh_check
  echo "=== All $TEST_NAME tests passed ==="
}

main "$@"

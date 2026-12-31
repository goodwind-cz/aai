#!/usr/bin/env node
//
// lane-gate.mjs — deterministic PR fast-lane gate
// (CHANGE lightweight-e2e-lane / SPEC spec-lightweight-e2e-lane).
//
// Decides whether a finished, gated ride may take the PR FAST LANE (narrowed
// CI + on-demand bot sweep, SKILL_PR steps 5c/5d) or must run the unchanged
// HEAVY lane. The verdict is a CONJUNCTION of four machine-read predicates —
// NO agent judgment anywhere in the write path (anti-gaming): a bad or
// inflated declaration can only ever select the HEAVY lane (fail-closed,
// inheriting the SPEC-0041 / SPEC-0097 philosophy).
//
//   1. ceremony_level in {0,1}            — frozen spec frontmatter.
//   2. strategy in {direct,untested,loop} — STATE implementation_strategy.selected.
//   3. select-suites.mjs != FULL_RUN      — no protected-l3 / .aai/scripts/lib/**
//                                           / unmapped path (the exact SPEC-0097
//                                           triad, reused verbatim — never
//                                           re-implemented here).
//   4. changed-file count < N (default 5) AND every changed path classifies
//      into {docs, prose, <=1 test file, <=1 non-core script}.
//
// ANY predicate false, unknown, missing, or degenerate resolves to HEAVY.
// Exit code is ALWAYS 0 — the gate must never fail the ceremony itself; a
// heavy verdict is the safe default, not an error.
//
// Usage:
//   node .aai/scripts/lane-gate.mjs --spec <spec.md> --state <STATE.yaml>
//     (--base-ref <ref> | --files-from <path|->) [--repo-root <dir>]
//     [--max-files <N>] [--select-suites <path>] [--map <path>]
//     [--docs-audit <path>] [--json]
//
//     [--record --ref <ref>]   (append one lane_decision EVENTS line)
//
//   node .aai/scripts/lane-gate.mjs --existing-commit --base-ref <ref>
//     [--repo-root <dir>] [--max-files <N>] [--select-suites <path>] [--map <path>]
//   (CHANGE pr-fast-lane-existing-commit.) Does ONE existing, tested commit
//   qualify for ceremony level 1? Prints `QUALIFIES level=1` or
//   `DOES-NOT-QUALIFY reason=<first failing predicate>`, one line per
//   predicate, and on a qualification the `Ceremony justification:` line the
//   lean spec carries verbatim. Writes nothing; exit 0 always; any error
//   answers DOES-NOT-QUALIFY. See the header above computeExistingCommit.
//
//   node .aai/scripts/lane-gate.mjs --tree-if-clean [--repo-root <dir>]
//   Prints HEAD's tree hash when the checkout is clean apart from the
//   telemetry ledgers, else `null` (the run ledger's `tree` field).
//
//   node .aai/scripts/lane-gate.mjs --sweep-check --pr <N> [--repo-root <dir>]
//     [--spec <spec.md>] [--intake <intake.md>] [--state <STATE.yaml>]
//     [--base-ref <ref> | --files-from <path|->]
//   (Spec-AC-34, GitHub issue 338.) A SEPARATE mode with a SEPARATE exit
//   contract — 0 allow, 5 deny (stdout names what's missing/mismatched) — see
//   the header comment above runSweepCheck. --spec/--intake/--state default
//   from docs/ai/STATE.yaml (current_focus.spec_path) when omitted, so the
//   merge-time hook can call this with no ride-specific flags of its own.
//
// Output (stdout): a verdict line then one line per predicate value, e.g.
//
//   LANE fast
//   ceremony_level=1 ok
//   strategy=direct ok
//   suite_selection=selected ok
//   changed_files=2 max=5 ok
//   diff_classes=docs,test ok
//
// or, on a heavy verdict, the FIRST failing predicate names the reason:
//
//   LANE heavy reason=ceremony_level
//   ceremony_level=2 need=0|1
//   ...
//
// Zero dependencies (Node stdlib only, per docs/TECHNOLOGY.md).

import { execFileSync } from 'node:child_process';
import { readFileSync, existsSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { sweepContradictions, isStaleHeadSafeDelta, STALE_HEAD_SAFE_LEDGERS } from './lib/pr-sweep.mjs';

// ---- --sweep-check --pr <N> (Spec-AC-34, GitHub issue 338 mechanization) --
// Verifies the latest `pr_sweep` event (Spec-AC-33, append-event.mjs) of the
// given PR, if there is one: its recorded lane equals the lane THIS invocation
// computes for the branch, and its outcome is legal on that lane. This is the ONLY
// place issue 338's "merge-readiness claim" is judged — claude-hook-gate.sh's
// merge gate CALLS this mode rather than restating the predicate.
//
//   Exit 0 — ALLOW: a consistent pr_sweep record for --pr exists, or none does
//            (nothing was looked up then, and the output says so; the ceremony
//            writes no records since SPEC-0227).
//   Exit 5 — a stale, mismatched or illegal record; DENY (stdout names it).
// P1 (Codex, PR #385 bot review, Amendment 27): with no explicit --base-ref/
// --files-from, the diff surface used for the lane recomputation is now
// recovered from the upstream default branch (resolveUpstreamDefaultRef
// below) instead of silently falling to "no diff source" -> always heavy —
// the shape the merge-time hook and .aai/SKILL_PR.prompt.md step 6 actually
// invoke, which previously denied every legitimate fast-lane record. The
// record's own `head_sha` (append-event.mjs) is also checked against the
// CURRENT head (git rev-parse HEAD in --repo-root) when both resolve —
// reason=stale-head — so a sweep recorded before a later push is never
// mistaken for one that reviewed it.
// Any OTHER outcome (an uncaught throw — e.g. an existing-but-unreadable
// docs/ai/EVENTS.jsonl) is NOT a verdict: it reaches runMain's onError below
// and is reported as exit 0 (fail-open), the same contract this file's own
// header states for the lane computation itself. A MISSING file is not that
// case — it is read as "no records".

const SELF_DIR = dirname(fileURLToPath(import.meta.url));
const DEFAULT_REPO_ROOT = resolve(SELF_DIR, '..', '..');

const FAST_STRATEGIES = new Set(['direct', 'untested', 'loop']);
// Which mode is running, for runMain's onError (each fails closed in its own
// output vocabulary).
let MODE = 'lane';
const DEFAULT_MAX_FILES = 5;

function parseArgs(argv) {
  const out = {
    spec: null, intake: null, state: null, baseRef: null, filesFrom: null, repoRoot: null,
    maxFiles: DEFAULT_MAX_FILES, selectSuites: null, mapPath: null,
    auditPath: null, json: false, sweepCheck: false, pr: null,
    existingCommit: false, treeIfClean: false, record: false, ref: null,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--spec') out.spec = argv[++i];
    else if (a === '--intake') out.intake = argv[++i];
    else if (a === '--state') out.state = argv[++i];
    else if (a === '--base-ref') out.baseRef = argv[++i];
    else if (a === '--files-from') out.filesFrom = argv[++i];
    else if (a === '--repo-root') out.repoRoot = argv[++i];
    else if (a === '--max-files') out.maxFiles = Number(argv[++i]);
    else if (a === '--select-suites') out.selectSuites = argv[++i];
    else if (a === '--map') out.mapPath = argv[++i];
    else if (a === '--docs-audit') out.auditPath = argv[++i];
    else if (a === '--json') out.json = true;
    else if (a === '--sweep-check') out.sweepCheck = true;
    else if (a === '--pr') out.pr = argv[++i];
    else if (a === '--existing-commit') out.existingCommit = true;
    else if (a === '--tree-if-clean') out.treeIfClean = true;
    else if (a === '--record') out.record = true;
    else if (a === '--ref') out.ref = argv[++i];
    // Unknown flags ignored on purpose — a CLI slip must never fail the
    // ceremony; it degrades to HEAVY via the normal fail-closed path.
  }
  if (!Number.isInteger(out.maxFiles) || out.maxFiles < 1) out.maxFiles = DEFAULT_MAX_FILES;
  return out;
}

// ---- predicate 1: ceremony_level from spec frontmatter, with an intake ----
// fallback. Same TOKEN GRAMMAR as orchestration-dispatch.mjs's reader, but a
// deliberately different fail-close direction: dispatch defaults an absent/
// garbage level to ceremony 2 (run MORE process); this gate returns ok=false
// (take the HEAVY lane). Both err toward more rigor; neither trusts garbage.
//
// INTAKE FALLBACK (CHANGE lane-intake-ceremony): the lane's exact target
// class — small L0/L1 rides that ship on an intake CHANGE doc with NO spec —
// could never qualify, because this predicate only read spec frontmatter
// (measured on 2026-08-02: two 4-5-file test+docs rides, both forced heavy
// solely by ceremony_level=absent). When NO spec path is given (or the file
// does not exist), the same parser now reads `ceremony_level:` from the
// intake doc's frontmatter. Trust model is unchanged: an L0/L1 level is
// self-declared-and-reviewed in a spec too (freezing is an L3 concern), the
// intake sits in the same reviewed diff, and every degenerate input still
// fails closed to heavy. A spec, when present, always WINS — declaring a
// lower level in the intake of a spec'd ride cannot downgrade the lane.
function readCeremonyLevel(specPath, intakePath) {
  // An EXPLICITLY provided --spec that does not exist is a broken reference
  // (stale/misspelled path), NOT a spec-less ride — falling back to the
  // intake there could silently downgrade a spec'd ride (bot review P2).
  // Fail closed instead; the intake fallback applies only when no --spec
  // was passed at all.
  if (specPath && !existsSync(specPath)) {
    return { value: null, ok: false, source: 'spec-missing' };
  }
  const primary = specPath ?? null;
  const fallback = !primary && intakePath && existsSync(intakePath) ? intakePath : null;
  const source = primary ?? fallback;
  return { ...readCeremonyFrom(source), source: source === null ? null : (primary ? 'spec' : 'intake'), path: source };
}

// ---- level source (CHANGE pr-fast-lane-existing-commit, D3) ----
// Where the level the dispatch acts on came from, for the PR body `## Lane`
// section and the lane_decision record: `fail-closed-default` (absent or
// invalid -> level 2, WORKFLOW Ceremony levels), `existing-commit` (a valid
// level whose document carries the justification --existing-commit prints),
// or `declared` (any other valid level). A label, never a gate: it changes no
// verdict, and claiming `existing-commit` by hand buys nothing a declared
// level does not already buy.
const EXISTING_COMMIT_JUSTIFICATION = 'Ceremony justification: existing-commit qualification';

function ceremonySource(ceremony) {
  if (typeof ceremony.value !== 'number') return 'fail-closed-default';
  let body = '';
  try {
    body = readFileSync(ceremony.path, 'utf8').replace(/\r\n?/g, '\n');
  } catch { /* unreadable after a successful level read: plain declared */ }
  if (body.split('\n').some((l) => l.startsWith(EXISTING_COMMIT_JUSTIFICATION))) return 'existing-commit';
  return 'declared';
}

// The level the dispatch acts on: the declared one when valid, else 2.
function effectiveLevel(ceremony) {
  return typeof ceremony.value === 'number' ? ceremony.value : 2;
}

function readCeremonyFrom(specPath) {
  if (!specPath || !existsSync(specPath)) return { value: null, ok: false };
  let body;
  try {
    body = readFileSync(specPath, 'utf8').replace(/\r\n?/g, '\n');
  } catch {
    return { value: null, ok: false };
  }
  const fm = body.match(/^---\n([\s\S]*?)\n---/);
  if (!fm) return { value: null, ok: false };
  const cl = fm[1].match(/^ceremony_level:\s*(\S+)\s*$/m);
  if (!cl || !['0', '1', '2', '3'].includes(cl[1])) return { value: cl ? cl[1] : null, ok: false };
  const n = Number(cl[1]);
  return { value: n, ok: n === 0 || n === 1 };
}

// ---- predicate 2: strategy from STATE.yaml ----
// Indentation-scoped line reader (Node stdlib only, no YAML dep — the same
// discipline close-work-item.mjs's countRemediationRuns uses): top-level
// `implementation_strategy:` (col 0) -> 2-space `selected: <v>`.
function readStrategy(statePath) {
  if (!statePath || !existsSync(statePath)) return { value: null, ok: false };
  let text;
  try {
    text = readFileSync(statePath, 'utf8');
  } catch {
    return { value: null, ok: false };
  }
  let inStrat = false;
  let inFocus = false;
  let selected = null;
  let stratRef = null;
  let focusRef = null;
  for (const raw of text.split('\n')) {
    if (!raw.trim()) continue;
    const indent = raw.length - raw.trimStart().length;
    const line = raw.trim();
    if (indent === 0) {
      inStrat = /^implementation_strategy\s*:/.test(line);
      inFocus = /^current_focus\s*:/.test(line);
      continue;
    }
    if (inStrat) {
      const sm = line.match(/^selected\s*:\s*(\S+)/);
      if (indent === 2 && sm) selected = sm[1];
      const rm = line.match(/^ref_id\s*:\s*(\S+)/);
      if (indent === 2 && rm && rm[1] !== 'null') stratRef = rm[1];
    }
    if (inFocus) {
      const fm = line.match(/^ref_id\s*:\s*(\S+)/);
      if (indent === 2 && fm && fm[1] !== 'null') focusRef = fm[1];
    }
  }
  if (selected == null) return { value: null, ok: false };
  if (stratRef != null && focusRef != null && stratRef !== focusRef) {
    return { value: selected, ok: false };
  }
  return { value: selected, ok: FAST_STRATEGIES.has(selected) };
}

// ---- changed-file list (same source select-suites will see) ----
function getChangedFiles(opts) {
  if (opts.filesFrom) {
    let text;
    try {
      text = opts.filesFrom === '-' ? readFileSync(0, 'utf8') : readFileSync(opts.filesFrom, 'utf8');
    } catch {
      return null; // unreadable -> caller treats as fail-closed
    }
    return text.split('\n').map((s) => s.trim()).filter(Boolean);
  }
  if (!opts.baseRef) return null;
  try {
    // --no-renames (validation RR-rename-blindness): rename detection reports
    // only the DESTINATION path, hiding a protected source renamed to a benign
    // docs/prose path; disabling it surfaces delete+add so the old path always
    // reaches the predicates (fail-closed).
    const out = execFileSync('git', ['diff', '--name-only', '--no-renames', `${opts.baseRef}...HEAD`], {
      cwd: opts.repoRoot,
      encoding: 'utf8',
    });
    return out.split('\n').map((s) => s.trim()).filter(Boolean);
  } catch {
    return null;
  }
}

// ---- predicate 3: reuse select-suites.mjs FULL_RUN triad verbatim ----
// Feeds select-suites the SAME changed-file list via `--files-from -` so the
// protected-l3 / shared-lib / unmapped decision is byte-identical to CI's.
function runSelectSuites(opts, changed) {
  const script = opts.selectSuites
    ? resolve(opts.selectSuites)
    : resolve(SELF_DIR, 'select-suites.mjs');
  if (!existsSync(script)) return { mode: 'full', detail: 'select-suites.mjs absent' };
  const args = [script, '--files-from', '-', '--repo-root', opts.repoRoot];
  if (opts.mapPath) args.push('--map', opts.mapPath);
  if (opts.auditPath) args.push('--docs-audit', opts.auditPath);
  let out;
  try {
    out = execFileSync('node', args, { input: changed.join('\n') + '\n', encoding: 'utf8' });
  } catch (err) {
    return { mode: 'full', detail: `select-suites failed: ${String(err.message || err).slice(0, 120)}` };
  }
  const full = out.split('\n').find((l) => l.startsWith('FULL_RUN'));
  if (full) return { mode: 'full', detail: full.replace(/^FULL_RUN\s*/, '') };
  return { mode: 'selected', detail: '' };
}

// ---- predicate 4: changed-file count + diff surface classes ----
// Classify each path into exactly one of {docs, prose, test, script}. A path
// that classifies into NONE (e.g. a workflow yaml, a config file), or a diff
// with >1 test file, >1 script file, >1 prose (prompt-corpus) file, or
// count >= N, is NOT fast-eligible.
// PROFILES core list (workflow engine files). A core-classified script is a
// WORKFLOW ENGINE (close-work-item, dispatch, state tooling...) — never
// fast-eligible even when mapped and unprotected (bot-review P1). Unreadable
// PROFILES -> null -> every script classifies unknown -> heavy (fail-closed).
let PROFILES_CORE = undefined;
function profilesCore(repoRoot) {
  if (PROFILES_CORE !== undefined) return PROFILES_CORE;
  try {
    const raw = readFileSync(resolve(repoRoot, '.aai/system/PROFILES.yaml'), 'utf8');
    const set = new Set();
    let inCore = false;
    for (const line of raw.split(/\r?\n/)) {
      if (/^core:\s*$/.test(line)) { inCore = true; continue; }
      if (/^\S/.test(line)) { inCore = false; continue; }
      const m = inCore ? line.match(/^  - (.+)$/) : null;
      if (m) set.add(m[1].trim());
    }
    PROFILES_CORE = set.size > 0 ? set : null;
  } catch {
    PROFILES_CORE = null;
  }
  return PROFILES_CORE;
}

function classifyPath(p, repoRoot) {
  if (p.startsWith('tests/')) return 'test';
  if (p.startsWith('.aai/scripts/')) {
    const core = profilesCore(repoRoot);
    if (core === null) return null;          // PROFILES unreadable -> heavy
    if (core.has(p)) return null;            // core workflow engine -> heavy
    return 'script';
  }
  // prose: prompt corpus / any .aai markdown.
  if (p.startsWith('.aai/') && p.endsWith('.md')) return 'prose';
  // docs: everything under docs/, or a top-level markdown file (README,
  // CHANGELOG, SKILLS, ...). A top-level *.md has no slash before the name.
  if (p.startsWith('docs/')) return 'docs';
  if (p.endsWith('.md') && !p.includes('/')) return 'docs';
  return null;
}

function evaluateDiffSurface(changed, maxFiles, repoRoot) {
  const classes = [];
  let tests = 0;
  let scripts = 0;
  let prose = 0;
  let unclassified = null;
  for (const p of changed) {
    const c = classifyPath(p, repoRoot);
    if (c === null) { if (unclassified === null) unclassified = p; continue; }
    if (c === 'test') tests += 1;
    if (c === 'script') scripts += 1;
    if (c === 'prose') prose += 1;
    if (!classes.includes(c)) classes.push(c);
  }
  const count = changed.length;
  let ok = true;
  let detail = '';
  if (count >= maxFiles) { ok = false; detail = `count ${count} >= max ${maxFiles}`; }
  else if (unclassified !== null) { ok = false; detail = `unclassified path ${unclassified}`; }
  else if (tests > 1) { ok = false; detail = `${tests} test files (max 1)`; }
  else if (scripts > 1) { ok = false; detail = `${scripts} script files (max 1)`; }
  // prose (prompt corpus) capped at 1 (validation RR-prose-uncapped): a
  // multi-prompt ride is exactly the surface where the external sweep has
  // historically earned its keep — it stays on the heavy lane.
  else if (prose > 1) { ok = false; detail = `${prose} prompt-corpus files (max 1)`; }
  return { ok, count, classes, detail };
}

// The four-predicate conjunction, extracted so --sweep-check can recompute
// the SAME verdict the normal invocation prints — one function, never two
// readings of "the lane" (S5-style seam, kept closed inside this one file).
function computeLaneVerdict(opts) {
  const ceremony = readCeremonyLevel(opts.spec ? resolve(opts.spec) : null,
    opts.intake ? resolve(opts.intake) : null);
  const strategy = readStrategy(opts.state ? resolve(opts.state) : null);
  const changed = getChangedFiles(opts);

  // Fail closed when the protected-path configuration itself is missing:
  // select-suites cannot apply the protected-l3 triad without it, and its
  // silence would otherwise read as "no FULL_RUN" (bot-review P2).
  let protectedCfgOk = true;
  try {
    readFileSync(resolve(opts.repoRoot, 'docs/ai/docs-audit.yaml'), 'utf8');
  } catch {
    protectedCfgOk = false;
  }

  // Predicate lines (AC-007 auditability) — always emitted, fast or heavy.
  const lines = [];
  lines.push(`ceremony_level=${ceremony.value ?? 'absent'}${ceremony.source ? ` source=${ceremony.source}` : ''} ${ceremony.ok ? 'ok' : 'need=0|1'}`);
  const levelSource = ceremonySource(ceremony);
  const level = effectiveLevel(ceremony);
  lines.push(`ceremony_source=${levelSource} level=${level}`);
  lines.push(`strategy=${strategy.value ?? 'absent'} ${strategy.ok ? 'ok' : 'need=direct|untested|loop'}`);
  lines.push(`protected_config=${protectedCfgOk ? 'present ok' : 'MISSING (docs/ai/docs-audit.yaml) fail-closed'}`);

  // Fail-closed if the diff itself is unreadable.
  let suite = { mode: 'full', detail: 'no diff source' };
  let surface = { ok: false, count: 0, classes: [], detail: 'no diff source' };
  if (changed !== null) {
    suite = runSelectSuites(opts, changed);
    surface = evaluateDiffSurface(changed, opts.maxFiles, opts.repoRoot);
  }
  lines.push(`suite_selection=${suite.mode} ${suite.mode === 'full' ? `full_run=${suite.detail}` : 'ok'}`);
  lines.push(`changed_files=${surface.count} max=${opts.maxFiles} ${surface.count >= opts.maxFiles ? 'over' : 'ok'}`);
  lines.push(`diff_classes=${surface.classes.join(',') || 'none'} ${surface.ok ? 'ok' : `blocked=${surface.detail}`}`);

  // Deterministic reason priority: ceremony -> strategy -> protected_config
  // -> full_run -> diff_surface.
  let reason = null;
  if (!ceremony.ok) reason = 'ceremony_level';
  else if (!strategy.ok) reason = 'strategy';
  else if (!protectedCfgOk) reason = 'protected_config_missing';
  else if (suite.mode === 'full') reason = 'full_run';
  else if (!surface.ok) reason = 'diff_surface';

  const fast = reason === null;
  return { ceremony, levelSource, level, strategy, protectedCfgOk, suite, surface, lines, reason, fast, lane: fast ? 'fast' : 'heavy' };
}

// ---- --record: the lane decision ledger line (CHANGE pr-fast-lane-existing-commit, D4) ----
// One `lane_decision` EVENTS line per ride: lane, effective level, its
// source and the first failing predicate. Written through append-event.mjs
// (the one EVENTS writer, which validates the record) with cwd = repo root.
// A record that cannot be written is REPORTED, never an exit code: this gate
// must not fail the ceremony.
function recordLaneDecision(opts, v) {
  if (!opts.ref) return 'NOT-RECORDED reason=missing-ref';
  const args = [
    resolve(SELF_DIR, 'append-event.mjs'),
    '--event', 'lane_decision', '--ref', String(opts.ref),
    '--lane', v.lane, '--level', String(v.level), '--level-source', v.levelSource,
    '--first-failing', v.reason ?? 'none',
  ];
  try {
    execFileSync('node', args, { cwd: opts.repoRoot, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
    return 'recorded';
  } catch (err) {
    const why = String((err && (err.stderr || err.message)) || err).trim().split('\n')[0].slice(0, 160);
    return `NOT-RECORDED reason=${why || 'append-event-failed'}`;
  }
}

// ---- --existing-commit (CHANGE pr-fast-lane-existing-commit, D1/D2) ----
// The lean path for a change that was finished outside a ride: exactly one
// commit ahead of the base, a clean tree, the existing diff-size and
// diff-class limits, no protected-L3 path, and a passing run of the test
// framework recorded for THAT commit's tree (docs/ai/tests/test-runs.jsonl
// `tree`, written by tests/skills/test-framework.sh via --tree-if-clean). A
// free-text claim never qualifies; a forged ledger line could, which is why
// the level-1 path still re-runs Validation on the PR head.
//
// Clean means: no tracked change, no untracked file, outside the telemetry
// ledgers a ride appends to (STALE_HEAD_SAFE_LEDGERS — the same closed set
// --sweep-check trusts not to change reviewed code). The test run itself
// appends to one of them, so excluding them is what lets the run and the
// qualification both see the same tree.
const TEST_RUNS_REL = 'docs/ai/tests/test-runs.jsonl';

function git(args, cwd) {
  return execFileSync('git', args, {
    cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 64 * 1024 * 1024,
  }).trim();
}

// cleanTreeHash(root) -> { tree, dirty }. Throws on a git failure.
function cleanTreeHash(root) {
  const out = execFileSync('git', ['status', '--porcelain=v1', '-z', '--untracked-files=all', '--no-renames'], {
    cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 64 * 1024 * 1024,
  });
  const dirty = out.split('\0').filter(Boolean).map((e) => e.slice(3))
    .filter((p) => !STALE_HEAD_SAFE_LEDGERS.has(p));
  if (dirty.length > 0) return { tree: null, dirty };
  return { tree: git(['rev-parse', 'HEAD^{tree}'], root), dirty };
}

// findTestedRun(root, tree) -> the newest passing record for `tree`, or null.
// A missing ledger is "no record"; an unreadable one THROWS (fail-closed via
// the caller's internal-error verdict). Unparseable lines are skipped.
function findTestedRun(root, tree) {
  const abs = resolve(root, TEST_RUNS_REL);
  if (!existsSync(abs)) return null;
  let found = null;
  for (const line of readFileSync(abs, 'utf8').split('\n')) {
    if (!line.trim()) continue;
    let rec;
    try { rec = JSON.parse(line); } catch { continue; }
    // Counts must be JSON integers: null, strings and fractions are not a
    // passing run (Number(null) would read as 0 failures).
    if (rec && rec.tree === tree && rec.failed === 0
      && Number.isInteger(rec.passed) && rec.passed > 0) found = rec;
  }
  return found;
}

// protected_paths_l3 from docs/ai/docs-audit.yaml, or null when the file is
// unreadable or has no protected_paths_l3 key (an absent list is unknown,
// not "nothing is protected").
function readProtectedL3(root) {
  let text;
  try {
    text = readFileSync(resolve(root, 'docs/ai/docs-audit.yaml'), 'utf8');
  } catch {
    return null;
  }
  const out = [];
  let inList = false;
  let sawKey = false;
  for (const line of text.split(/\r?\n/)) {
    if (/^protected_paths_l3:\s*$/.test(line)) { inList = true; sawKey = true; continue; }
    if (!inList || /^\s*(#.*)?$/.test(line)) continue; // blank and comment lines
    if (/^\S/.test(line) && !line.startsWith('-')) { inList = false; continue; }
    // Strict item shape only: an unindented item or a trailing comment is a
    // list this reader cannot trust, so the whole list is unknown (fail-closed).
    const m = line.match(/^\s+-\s+(\S+)\s*$/);
    if (!m) return null;
    out.push(m[1].replace(/^['"]|['"]$/g, ''));
  }
  return sawKey ? out : null;
}

function computeExistingCommit(opts) {
  const root = opts.repoRoot;
  const lines = [];
  let reason = null;
  const check = (name, ok, line) => {
    lines.push(line);
    if (!ok && reason === null) reason = name;
  };

  let baseSha = null;
  if (opts.baseRef) {
    try { baseSha = git(['rev-parse', '--verify', '--quiet', `${opts.baseRef}^{commit}`], root); } catch { baseSha = null; }
  }
  check('base', Boolean(baseSha), `base=${opts.baseRef ?? 'absent'} ${baseSha ? 'ok' : 'unresolved'}`);
  if (!baseSha) return { qualifies: false, reason, lines };

  const ahead = Number(git(['rev-list', '--count', `${baseSha}..HEAD`], root));
  check('commits_ahead', ahead === 1, `commits_ahead=${ahead} ${ahead === 1 ? 'ok' : 'need=1'}`);

  const clean = cleanTreeHash(root);
  check('clean_tree', clean.tree !== null, clean.tree !== null ? 'clean_tree=yes ok' : `clean_tree=no first_dirty=${clean.dirty[0]}`);

  // The changed paths come from git only: a caller's --files-from could hide a
  // protected or core path from every predicate below.
  const changed = getChangedFiles({ ...opts, baseRef: baseSha, filesFrom: null });
  if (changed === null) throw new Error(`git diff ${opts.baseRef}...HEAD failed`);
  const protectedL3 = readProtectedL3(root);
  const hit = protectedL3 === null ? null : changed.find((p) => protectedL3.includes(p));
  check('protected_l3', protectedL3 !== null && !hit,
    protectedL3 === null ? 'protected_l3=unknown (docs/ai/docs-audit.yaml unreadable or without protected_paths_l3) fail-closed'
      : `protected_l3=${hit ?? 'none'} ${hit ? 'protected' : 'ok'}`);

  const suite = runSelectSuites(opts, changed);
  check('full_run', suite.mode !== 'full', `suite_selection=${suite.mode} ${suite.mode === 'full' ? `full_run=${suite.detail}` : 'ok'}`);

  const surface = evaluateDiffSurface(changed, opts.maxFiles, root);
  const countOk = surface.count >= 1 && surface.count < opts.maxFiles;
  check('changed_files', countOk, `changed_files=${surface.count} max=${opts.maxFiles} ${countOk ? 'ok' : 'need=1..' + (opts.maxFiles - 1)}`);
  check('diff_surface', surface.ok, `diff_classes=${surface.classes.join(',') || 'none'} ${surface.ok ? 'ok' : `blocked=${surface.detail}`}`);

  const headTree = git(['rev-parse', 'HEAD^{tree}'], root);
  const run = findTestedRun(root, headTree);
  check('tested_tree', run !== null,
    run !== null ? `tested_tree=${headTree} run=${run.run_id ?? 'unknown'} ok`
      : `tested_tree=${headTree} no passing run recorded in ${TEST_RUNS_REL}`);

  const justification = `${EXISTING_COMMIT_JUSTIFICATION} (lane-gate.mjs --existing-commit against ${opts.baseRef}): `
    + `one commit ahead, clean tree, no protected-L3 path, suite selection not FULL_RUN, `
    + `${surface.count} changed files (max ${opts.maxFiles}), diff classes ${surface.classes.join(',')}, `
    + `passing test run ${run ? run.run_id : 'none'} on tree ${headTree}.`;
  return { qualifies: reason === null, reason, lines, justification };
}

function runExistingCommit(opts) {
  const r = computeExistingCommit(opts);
  console.log(r.qualifies ? 'QUALIFIES level=1' : `DOES-NOT-QUALIFY reason=${r.reason}`);
  for (const l of r.lines) console.log(l);
  if (r.qualifies) console.log(r.justification);
  exit(0);
}

function runTreeIfClean(opts) {
  let tree = null;
  try { tree = cleanTreeHash(opts.repoRoot).tree; } catch { tree = null; }
  console.log(tree ?? 'null');
  exit(0);
}

// ---- pr_sweep record lookup (Spec-AC-34) -----------------------------------
function readPrSweepRecords(eventsPath, pr) {
  if (!existsSync(eventsPath)) return [];
  // Deliberately UN-guarded: an existing-but-unreadable file (permissions,
  // EISDIR, ...) must THROW here so it reaches runMain's onError and fails
  // open, rather than being swallowed into an empty (and therefore DENYING)
  // record list — see the header note above runSweepCheck.
  const text = readFileSync(eventsPath, 'utf8');
  const out = [];
  for (const line of text.split('\n')) {
    if (!line.trim()) continue;
    let obj;
    try { obj = JSON.parse(line); } catch { continue; }
    if (obj && obj.event === 'pr_sweep' && obj.payload && Number(obj.payload.pr) === pr) out.push(obj);
  }
  return out;
}

// resolveUpstreamDefaultRef(root) -> "origin/<branch>" | null. P1 (Codex, PR
// #385 bot review, Amendment 27) — --sweep-check is documented and invoked
// (claude-hook-gate.sh, .aai/SKILL_PR.prompt.md step 6) with NO --base-ref/
// --files-from of its own, so getChangedFiles() always returned null and
// computeLaneVerdict() always recomputed `heavy` (no diff source -> suite
// stays 'full' -> reason=full_run) -- denying EVERY legitimate fast-lane
// pr_sweep record at merge time, regardless of what the ride actually
// shipped. The real invocation runs from the ride's own checkout, where
// local HEAD genuinely IS the reviewed commit (that is the whole point of
// running it right before `gh pr merge`) -- so recovering the diff inputs
// needs only the BASE side, resolved the same way close-work-item.mjs's
// resolveUpstreamDefaultRef already does for its own post-merge-close
// advisory: `origin/HEAD` symbolic ref first, then the literal
// `origin/main`/`origin/master`. A small local copy (not an import) --
// close-work-item.mjs is content-hash pinned and out of scope for this ride
// to touch or gain a new caller of. Returns null on any failure (no git, no
// origin remote -- e.g. every existing sweep-check test fixture, which is
// not a git repo at all): the caller's existing "no diff source" fallback is
// unchanged, so no fixture without a real origin remote is affected.
function resolveUpstreamDefaultRef(root) {
  try {
    const out = execFileSync('git', ['symbolic-ref', '--quiet', 'refs/remotes/origin/HEAD'], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
    }).trim();
    if (out) return out.replace(/^refs\/remotes\//, '');
  } catch { /* fall through to the literal candidates */ }
  for (const ref of ['origin/main', 'origin/master']) {
    try {
      execFileSync('git', ['rev-parse', '--verify', '--quiet', ref], {
        cwd: root, stdio: ['ignore', 'ignore', 'ignore'],
      });
      return ref;
    } catch { /* try the next candidate */ }
  }
  return null;
}

// currentHeadSha(root) -> the local checkout's HEAD commit, or null when it
// cannot be resolved (no git, not a repository, no commits yet). Best-effort,
// same fail-open direction as resolveUpstreamDefaultRef above.
function currentHeadSha(root) {
  try {
    const out = execFileSync('git', ['rev-parse', 'HEAD'], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
    }).trim();
    return out || null;
  } catch {
    return null;
  }
}

// Resolve a default --spec when the caller supplies none: the SAME
// docs/ai/STATE.yaml current_focus.spec_path SKILL_PR step 5 already reads
// by hand, so claude-hook-gate.sh's merge gate can call --sweep-check with
// no ride-specific flags of its own. Sweep-check-only (an explicit --spec/
// --intake always wins; the normal mode's existing missing-spec -> heavy
// default is unchanged, so no existing fixture is affected).
function resolveDefaultSpecFromState(statePath) {
  if (!statePath || !existsSync(statePath)) return null;
  let text;
  try {
    text = readFileSync(statePath, 'utf8');
  } catch {
    return null;
  }
  let inBlock = false;
  for (const raw of text.split('\n')) {
    if (!raw.trim()) continue;
    const indent = raw.length - raw.trimStart().length;
    const line = raw.trim();
    if (!inBlock) {
      if (indent === 0 && /^current_focus\s*:/.test(line)) inBlock = true;
      continue;
    }
    if (indent === 0) break;
    const m = line.match(/^spec_path\s*:\s*(\S+)/);
    if (indent === 2 && m) return m[1];
  }
  return null;
}

function runSweepCheck(opts) {
  const pr = Number(opts.pr);
  if (!Number.isInteger(pr) || pr <= 0) {
    console.log('SWEEP-CHECK denied reason=bad-pr');
    console.log(`--sweep-check requires a positive integer --pr, got ${JSON.stringify(opts.pr)}`);
    exit(5);
  }

  const statePath = opts.state ? resolve(opts.state) : resolve(opts.repoRoot, 'docs/ai/STATE.yaml');
  let specPath = opts.spec ? resolve(opts.spec) : null;
  const intakePath = opts.intake ? resolve(opts.intake) : null;
  if (!specPath && !intakePath) {
    const derived = resolveDefaultSpecFromState(statePath);
    if (derived) specPath = resolve(opts.repoRoot, derived);
  }

  // P1 (Codex, PR #385 bot review, Amendment 27): recover the diff inputs
  // when the caller supplied neither --base-ref nor --files-from (the
  // documented, real invocation shape) by resolving the upstream default
  // branch, so computeLaneVerdict can actually recompute fast vs. heavy
  // instead of forcing 'full'/heavy on every call for lack of a diff source.
  // An explicit --base-ref/--files-from always wins (unchanged).
  let sweepOpts = opts;
  if (!opts.baseRef && !opts.filesFrom) {
    const derivedBaseRef = resolveUpstreamDefaultRef(opts.repoRoot);
    if (derivedBaseRef) sweepOpts = { ...opts, baseRef: derivedBaseRef };
  }

  const verdict = computeLaneVerdict({ ...sweepOpts, spec: specPath, intake: intakePath, state: statePath });

  const eventsPath = resolve(opts.repoRoot, 'docs/ai/EVENTS.jsonl');
  const records = readPrSweepRecords(eventsPath, pr);
  if (records.length === 0) {
    console.log(`SWEEP-CHECK allowed pr=${pr} lane=${verdict.lane} outcome=no-record`);
    console.log(`no pr_sweep record for PR ${pr}: nothing was looked up, so this says nothing about open review threads`);
    exit(0);
  }
  // Latest record for this PR wins (a re-armed sweep after new commits, RFC-0009).
  const record = records[records.length - 1];
  const recLane = record.payload && record.payload.lane;
  const recOutcome = record.payload && record.payload.outcome;
  // P1 (Codex, PR #385 bot review, Amendment 27): the record's own head_sha
  // (append-event.mjs now stamps it, best-effort) must still name the
  // CURRENT head, or a later push moved the code out from under an already-
  // recorded sweep. Compared only when BOTH sides resolve to a real sha —
  // an old-format record (predates this fix) or a non-git / no-commits
  // repoRoot (every pre-existing sweep-check fixture) degrades to "cannot
  // verify", never a new false deny, matching this file's existing
  // capability-absent-falls-open convention.
  const recHeadSha = record.payload && record.payload.head_sha;
  const headSha = currentHeadSha(opts.repoRoot);
  // Amendment 28: the commit that CARRIES the record is, by construction,
  // the commit that moves HEAD past the sha the record names (append-
  // event.mjs stamps head_sha from ITS OWN `git rev-parse HEAD`, before the
  // caller's own commit of that write exists) -- so a literal sha
  // mismatch here is not automatically a later, unreviewed push. Only deny
  // when the delta since recHeadSha is NOT explainable entirely by appends
  // to the closed set of telemetry ledgers isStaleHeadSafeDelta checks
  // against; any other differing path (source, test, doc) still denies.
  if (recHeadSha && headSha && recHeadSha !== headSha
      && !isStaleHeadSafeDelta(opts.repoRoot, recHeadSha, headSha)) {
    console.log(`SWEEP-CHECK denied reason=stale-head pr=${pr} record_head=${recHeadSha} current_head=${headSha}`);
    console.log('the recorded sweep names a different commit than the one about to merge -- re-sweep and re-record before merging');
    exit(5);
  }
  if (recLane !== verdict.lane) {
    console.log(`SWEEP-CHECK denied reason=lane-mismatch pr=${pr} record_lane=${recLane} computed_lane=${verdict.lane}`);
    exit(5);
  }
  // validation-round1 NB-2: re-validate the WHOLE record with the SAME
  // predicate append-event.mjs's writer uses, not just the lane match above
  // -- a hand-appended line (bypassing the writer entirely) can carry any
  // combination of fields, e.g. threads_unresolved: 7 with outcome: swept,
  // which the lane-mismatch check alone never looks at. This also covers the
  // one contradiction (skipped_fast_lane recorded against a non-fast lane)
  // the old, now-removed outcomeLegalOnLane duplicated -- one predicate,
  // called twice, never a second copy of it.
  const bad = sweepContradictions(record.payload || {});
  if (bad.length) {
    console.log(`SWEEP-CHECK denied reason=contradictory-record pr=${pr} lane=${verdict.lane} outcome=${recOutcome}`);
    console.log(bad.join('; '));
    exit(5);
  }
  console.log(`SWEEP-CHECK allowed pr=${pr} lane=${verdict.lane} outcome=${recOutcome}`);
  exit(0);
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  opts.repoRoot = resolve(opts.repoRoot || DEFAULT_REPO_ROOT);

  if (opts.sweepCheck) {
    runSweepCheck(opts);
    return;
  }
  if (opts.existingCommit) {
    MODE = 'existing-commit';
    runExistingCommit(opts);
    return;
  }
  if (opts.treeIfClean) {
    MODE = 'tree-if-clean';
    runTreeIfClean(opts);
    return;
  }

  const v = computeLaneVerdict(opts);
  const recorded = opts.record ? recordLaneDecision(opts, v) : null;

  if (opts.json) {
    console.log(JSON.stringify({
      lane: v.lane,
      reason: v.reason,
      predicates: {
        ceremony_level: { value: v.ceremony.value, ok: v.ceremony.ok, source: v.ceremony.source ?? null },
        ceremony_source: { value: v.levelSource, level: v.level },
        strategy: { value: v.strategy.value, ok: v.strategy.ok },
        protected_config: { ok: v.protectedCfgOk },
        suite_selection: { mode: v.suite.mode, detail: v.suite.detail },
        diff_surface: { count: v.surface.count, classes: v.surface.classes, ok: v.surface.ok, detail: v.surface.detail },
      },
      ...(recorded === null ? {} : { lane_decision: recorded }),
    }, null, 2));
    exit(0);
  }

  console.log(v.fast ? 'LANE fast' : `LANE heavy reason=${v.reason}`);
  for (const l of v.lines) console.log(l);
  if (recorded !== null) console.log(`lane_decision=${recorded}`);
  exit(0);
}

runMain(() => main(), {
  onError(err) {
    // Any unexpected internal error -> ALLOW/HEAVY, exit 0 (never fail the
    // ceremony, and never manufacture a --sweep-check DENY out of an adapter
    // error — see the header note above runSweepCheck). The two
    // pr-fast-lane-existing-commit modes fail closed in their own vocabulary:
    // an error never qualifies, and an unknown tree is null.
    if (MODE === 'tree-if-clean') {
      console.log('null');
      process.exitCode = 0;
      return;
    }
    console.log(MODE === 'existing-commit' ? 'DOES-NOT-QUALIFY reason=internal-error' : 'LANE heavy reason=internal-error');
    console.log(`internal_error=${String((err && err.message) || err).slice(0, 160)}`);
    process.exitCode = 0;
  },
});

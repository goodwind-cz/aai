#!/usr/bin/env node
//
// select-suites.mjs — deterministic CI test-impact selection
// (CHANGE ci-test-impact-selection / SPEC spec-ci-test-impact-selection).
//
// Reads a changed-path list (from `git diff --name-only <base-ref>...HEAD`,
// or an injected file list for deterministic testing) and maps it onto
// tests/skills/ suites via tests/skills/suite-map.yaml. FAIL-OPEN by design:
// the selector never tries to be clever about a path it cannot confidently
// classify — it escalates to FULL_RUN instead of silently narrowing
// coverage. Three fail-open triggers, checked in this priority order:
//   1. protected-l3  — a changed path is listed in docs/ai/docs-audit.yaml
//                       `protected_paths_l3` (read live, never duplicated).
//   2. shared-lib     — a changed path matches suite-map.yaml
//                       `full_run_triggers.shared_lib_globs`
//                       (.aai/scripts/lib/** — fan-out no single suite glob
//                       list can safely bound).
//   3. unmapped       — a changed path matches NO suite's glob list at all.
//
// Usage:
//   node .aai/scripts/select-suites.mjs --base-ref <ref> [--repo-root <dir>]
//     [--map <path>] [--docs-audit <path>]
//   node .aai/scripts/select-suites.mjs --files-from <path|->
//     [--repo-root <dir>] [--map <path>] [--docs-audit <path>]
//
//   node .aai/scripts/select-suites.mjs --delta-base <sha> [--head <sha>]
//     [--repo-root <dir>] [--map <path>] [--docs-audit <path>]
//
// INERT CLASS (D4, post-validation-pushes-reuse-test-results): suite-map.yaml
// `inert_globs` names gitignored runtime directories. An inert path selects
// nothing and is never unmapped; precedence is protected-l3, shared-lib,
// inert, suite match, unmapped.
//
// DELTA MODE: selects over `git diff --name-only --no-renames <sha> <head>`
// (head defaults to HEAD) or refuses by name. Only paths matching
// `carry_forward_globs` or `inert_globs` are eligible. Output is either
//   DELTA base=<sha>   then CORE / SELECTED / DROPPED lines, or exactly one
//   DELTA_REFUSED reason=<not-ancestor|ineligible|full-run:<reason>|internal-error> [path=<p>]
// Exit is always 0.
//
// `--files-from` reads a newline-separated list of repo-relative changed
// paths from a file (or stdin when the value is `-`) and skips `git diff`
// entirely — the deterministic hook tests/skills/test-aai-suite-select.sh
// uses to fixture every case without needing a throwaway git repo per case.
//
// Zero dependencies (Node stdlib only, per docs/TECHNOLOGY.md). Exit code is
// ALWAYS 0 for selection/shard modes (order mode is fail-closed). Selection
// must never fail the build itself; any script-internal
// error (unreadable map, bad base-ref, git failure) degrades to FULL_RUN
// with reason=internal-error rather than a non-zero exit.
//
// Output (stdout), exactly one of two shapes:
//
//   FULL_RUN reason=<protected-l3|shared-lib|unmapped|internal-error> path=<path>
//
// or, one line per always-on core suite, one per diff-matched suite, one per
// companion (suite-map.yaml `companions:`, followed transitively, each suite
// printed once), then exactly one DROPPED count line (AC-005: auditable, no
// silent truncation):
//
//   CORE <suite> reason=core
//   SELECTED <suite> reason=<path that matched it>
//   SELECTED <suite> reason=companion:<parent suite>
//   DROPPED <n>
//
// A malformed companion (no row, its own row, bad name) is a malformed map:
// FULL_RUN reason=internal-error (DELTA_REFUSED in delta mode).
//
// ORDER MODE: --order-from FILE [--weights FILE] [--repo-root DIR] emits
// unique runnable top-level names longest-first. Invalid input exits nonzero;
// weight-file failure diagnoses to stderr and falls back to name order.
//
// SELECTED PLAN: --selected-plan-from FILE [--weights FILE] validates exact
// top-level membership and emits one/two SHARD groups plus SELECTED_DECISION.
// Weight failures select one runner; unsafe inputs exit nonzero.
//
// SHARD MODE (D1, SPEC-0206-spec-ci-test-selection-narrowing-and-sharding):
//   node .aai/scripts/select-suites.mjs --shards <N> [--repo-root <dir>]
//     [--weights <path>]
//
// Enumerates every `test-aai-*.sh` file under <repo-root>/tests/skills/ (the
// SAME rule test-framework.sh's discover_tests() uses) and assigns each to
// one of N shards by LPT (longest processing time first), reading weights
// from tests/skills/suite-weights.tsv by default. Prints:
//
//   SHARD <i> <suite> weight=<w>     one per suite; i is 1-based
//   SHARDS count=<k> suites=<total>  exactly one, last
//
// plus optional report lines that never carry suites:
//   WEIGHT_ORPHAN <name>             a weight row naming no on-disk suite
//   WEIGHTS_IGNORED reason=<...>     the whole weights file was malformed
//
// On a degrade it prints `SHARD_FALLBACK reason=<...>` and NO `SHARD` line.
// Exit is always 0, like the selection modes. With no `--shards` flag, every
// existing mode is byte-for-byte unchanged.
//
// DOCS-ONLY MODE (CHANGE docs-only-pr-ci-skip / spec-docs-only-pr-ci-skip):
//   node .aai/scripts/select-suites.mjs --docs-only (--base-ref <ref> | --files-from <path|->)
//     [--repo-root <dir>] [--map <path>] [--docs-audit <path>]
//
// Decides whether a pull request is documentation only, so skill-suite.yml can
// skip the release dry-run and the self-hosting smoke. Same map, glob matcher,
// protected-L3 list and diff seam as selection. Prints exactly one line, exit 0:
//   DOCS_ONLY true reason=all-docs paths=<n>
//   DOCS_ONLY false reason=<protected-l3 path=<p>|not-docs path=<p>|empty-diff|
//     no-docs-only-globs|internal-error path=<detail>>
// true needs a non-empty diff, no protected-L3 path, and every path matching
// suite-map.yaml `docs_only_globs`. Every doubt, error included, answers false.

import { execFileSync } from 'node:child_process';
import { readFileSync, existsSync, readdirSync, realpathSync } from 'node:fs';
import { dirname, resolve, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exit, runMain, ExitSignal } from './lib/cli-pipe-guard.mjs';

const SELF_DIR = dirname(fileURLToPath(import.meta.url));
const DEFAULT_REPO_ROOT = resolve(SELF_DIR, '..', '..');

// ---- shard mode constants (D1, D2) ----
const SUITE_FILE_RE = /^test-aai-.*\.sh$/;
const MAX_SHARDS = 8;

function parseArgs(argv) {
  const out = {
    baseRef: null, filesFrom: null, repoRoot: null, mapPath: null, auditPath: null,
    shards: null, weightsPath: null, deltaBase: null, head: null, orderFrom: null, selectedPlanFrom: null,
    docsOnly: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--base-ref') out.baseRef = argv[++i];
    else if (a === '--files-from') out.filesFrom = argv[++i];
    else if (a === '--repo-root') out.repoRoot = argv[++i];
    else if (a === '--map') out.mapPath = argv[++i];
    else if (a === '--docs-audit') out.auditPath = argv[++i];
    else if (a === '--shards') out.shards = argv[++i];
    else if (a === '--selected-plan-from') out.selectedPlanFrom = argv[++i] ?? '';
    else if (a === '--order-from') out.orderFrom = argv[++i] ?? '';
    else if (a === '--weights') out.weightsPath = argv[++i];
    else if (a === '--delta-base') out.deltaBase = argv[++i];
    else if (a === '--head') out.head = argv[++i];
    else if (a === '--docs-only') out.docsOnly = true;
    // Unknown flags are ignored on purpose — a CLI usage slip must never
    // fail the build; it degrades to FULL_RUN via the normal fail-open path
    // below when it leaves required inputs missing.
  }
  return out;
}

function fullRun(reason, path) {
  console.log(`FULL_RUN reason=${reason} path=${path}`);
  exit(0);
}

function shardFallback(reason) {
  console.log(`SHARD_FALLBACK reason=${reason}`);
  exit(0);
}

// ---- shard mode (D1, D2, D3) ----

// discoverSuiteNames <repoRoot> — recursively walks <repoRoot>/tests/skills/
// for files matching SUITE_FILE_RE, mirroring discover_tests()'s
// `find "$SCRIPT_DIR" -name "test-aai-*.sh" -type f` exactly. A suite's name
// is its basename with the `test-` prefix and `.sh` suffix stripped.
function discoverSuiteNames(repoRoot) {
  const skillsDir = resolve(repoRoot, 'tests', 'skills');
  const names = [];
  function walk(dir) {
    let entries;
    try {
      entries = readdirSync(dir, { withFileTypes: true });
    } catch {
      return;
    }
    for (const e of entries) {
      const full = join(dir, e.name);
      if (e.isDirectory()) {
        walk(full);
      } else if (e.isFile() && SUITE_FILE_RE.test(e.name)) {
        names.push(e.name.slice('test-'.length, -'.sh'.length));
      }
    }
  }
  walk(skillsDir);
  return names;
}

// parseShardCount <raw> — null unless raw is a decimal integer in 1..MAX_SHARDS.
function parseShardCount(raw) {
  if (typeof raw !== 'string' || !/^[1-9][0-9]*$/.test(raw)) return null;
  const n = parseInt(raw, 10);
  if (n > MAX_SHARDS) return null;
  return n;
}

// parseWeights <text> — '#' comments, blank lines, and
// '<suite><whitespace><positive integer seconds>' rows (D3). A single
// malformed line makes the WHOLE file ignored: the caller gets an empty
// map plus the offending line number, never a partial parse.
function parseWeights(text) {
  const weights = new Map();
  const lines = text.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].replace(/\r$/, '');
    if (line.trim() === '' || /^\s*#/.test(line)) continue;
    const m = line.trim().match(/^(\S+)\s+(\S+)$/);
    if (!m || !/^[1-9][0-9]*$/.test(m[2])) {
      return { weights: new Map(), ignored: { reason: 'malformed-line', line: i + 1 } };
    }
    weights.set(m[1], parseInt(m[2], 10));
  }
  return { weights, ignored: null };
}

// byWeightDescThenName — weight descending, then name ascending (byte
// order): determinism, and longest-first inside each shard (D2).
function byWeightDescThenName(a, b) {
  return b.w - a.w || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
}

// Selected execution is fail-closed: never turn invalid/empty names into a bare
// framework invocation. Weight failures affect order only, never membership.
function orderMain(opts) {
  let names;
  try {
    const text = readFileSync(resolve(opts.repoRoot, opts.orderFrom), 'utf8');
    names = [...new Set(text.split(/\r?\n/).filter((s) => s !== ''))];
    if (names.length === 0) throw new Error('empty suite list');
    const runnable = new Set(readdirSync(resolve(opts.repoRoot, 'tests/skills'), { withFileTypes: true })
      .filter((e) => e.isFile() && SUITE_FILE_RE.test(e.name))
      .map((e) => e.name.slice(5, -3)));
    for (const name of names) {
      if (!/^[A-Za-z0-9_-]+$/.test(name) || !runnable.has(name)) {
        throw new Error('unsafe or non-runnable suite: ' + name);
      }
    }
  } catch (err) {
    console.error('ORDER_REFUSED ' + err.message);
    return exit(1);
  }
  let weights = new Map();
  try {
    const parsed = parseWeights(readFileSync(resolve(opts.repoRoot,
      opts.weightsPath || 'tests/skills/suite-weights.tsv'), 'utf8'));
    if (parsed.ignored) throw new Error('malformed-line line=' + parsed.ignored.line);
    if (parsed.weights.size === 0) throw new Error('no weight rows');
    weights = parsed.weights;
  } catch (err) {
    console.error('WEIGHTS_IGNORED reason=' + err.message);
  }
  const max = weights.size ? Math.max(...weights.values()) : 1;
  const ordered = names.map((name) => ({ name, w: weights.get(name) ?? max }))
    .sort(byWeightDescThenName);
  for (const { name } of ordered) console.log(name);
  exit(0);
}

// Conditional selected scheduling: these are conservative estimates, not timings.
// Keep this parser separate from legacy full/order modes to retain their contract.
function selectedPlanMain(opts) {
  let names;
  try {
    names = [...new Set(readFileSync(resolve(opts.repoRoot, opts.selectedPlanFrom), 'utf8')
      .split(/\r?\n/).filter((s) => s !== ''))];
    if (!names.length) throw new Error('empty suite list');
    const runnable = new Set(readdirSync(resolve(opts.repoRoot, 'tests/skills'), { withFileTypes: true })
      .filter((e) => e.isFile() && SUITE_FILE_RE.test(e.name)).map((e) => e.name.slice(5, -3)));
    for (const name of names) if (!/^[A-Za-z0-9_-]+$/.test(name) || !runnable.has(name)) {
      throw new Error('unsafe or non-runnable suite: ' + name);
    }
  } catch (err) {
    console.error('SELECTED_PLAN_REFUSED ' + err.message);
    return exit(1);
  }
  let weights = new Map(), degraded = false;
  try {
    const text = readFileSync(resolve(opts.repoRoot, opts.weightsPath || 'tests/skills/suite-weights.tsv'), 'utf8');
    for (const [i, raw] of text.split('\n').entries()) {
      if (!raw.trim() || /^\s*#/.test(raw)) continue;
      const m = raw.trim().match(/^([A-Za-z0-9_-]+)\s+([1-9][0-9]*)$/);
      if (!m || !Number.isSafeInteger(Number(m[2])) || weights.has(m[1])) {
        throw new Error('invalid-or-duplicate-weight-line-' + (i + 1));
      }
      weights.set(m[1], Number(m[2]));
    }
    for (const name of names) if (!weights.has(name)) throw new Error('missing-weight-' + name);
    if (!Number.isSafeInteger([...weights.values()].reduce((a, b) => a + b, 0) + 60)) {
      throw new Error('weight-total-overflow');
    }
  } catch (err) {
    console.error('WEIGHTS_IGNORED reason=' + err.message);
    degraded = true;
    // Same safe ordering as --order-from: usable rows retain their order,
    // unknown names use the maximum. A malformed file is ignored wholesale.
    if (!String(err.message).startsWith('missing-weight-')) weights = new Map();
  }
  const fallback = weights.size ? Math.max(...weights.values()) : 1;
  const ordered = names.map((name) => ({ name, w: weights.get(name) ?? fallback })).sort(byWeightDescThenName);
  const wall = (queue) => {
    const clocks = [0, 0, 0, 0];
    for (const item of queue) clocks[clocks.indexOf(Math.min(...clocks))] += item.w;
    return Math.max(...clocks) + 30;
  };
  const buckets = [[], []], loads = [0, 0];
  for (const item of ordered) {
    const idx = loads[0] <= loads[1] ? 0 : 1;
    buckets[idx].push(item); loads[idx] += item.w;
  }
  const w1 = wall(ordered), walls = buckets.map(wall), w2 = Math.max(...walls), r2 = walls[0] + walls[1];
  const reason = degraded ? 'unusable-weights' : names.length < 8 ? 'suite-count' : w1 < 120 ? 'minimum-wall' :
    w1 - w2 < 30 ? 'minimum-saving' : w2 > 0.80 * w1 ? 'wall-ratio' : r2 > 1.25 * w1 ? 'runner-budget' : 'eligible';
  const runners = reason === 'eligible' ? 2 : 1;
  const chosen = runners === 2 ? buckets : [ordered];
  for (const [i, queue] of chosen.entries()) for (const item of queue) {
    console.log(`SHARD ${i + 1} ${item.name} weight=${item.w}`);
  }
  console.log(`SHARDS count=${runners} suites=${names.length}`);
  console.log(`SELECTED_DECISION runners=${runners} reason=${reason} suites=${names.length} workers=4 startup_seconds=30 min_suites=8 min_wall_seconds=120 min_saving_seconds=30 max_wall_ratio=0.8 max_runner_ratio=1.25 w1=${w1} w2=${w2} r1=${w1} r2=${r2}`);
  exit(0);
}

function shardMain(opts) {
  const n = parseShardCount(opts.shards);
  if (n === null) return shardFallback('invalid-shard-count');

  const names = discoverSuiteNames(opts.repoRoot);
  if (names.length === 0) return shardFallback('no-suites');

  const weightsPath = resolve(opts.repoRoot, opts.weightsPath || 'tests/skills/suite-weights.tsv');
  let weights = new Map();
  let weightsIgnoredReason = null;
  if (existsSync(weightsPath)) {
    let text = null;
    try {
      text = readFileSync(weightsPath, 'utf8');
    } catch {
      text = null;
    }
    if (text !== null) {
      const parsed = parseWeights(text);
      if (parsed.ignored) {
        weightsIgnoredReason = `malformed-line line=${parsed.ignored.line}`;
      } else {
        weights = parsed.weights;
      }
    }
  }

  const nameSet = new Set(names);
  const orphanNames = [];
  for (const k of weights.keys()) {
    if (!nameSet.has(k)) orphanNames.push(k);
  }

  const knownForSuites = names.filter((nm) => weights.has(nm)).map((nm) => weights.get(nm));
  const maxKnownWeight = knownForSuites.length ? Math.max(...knownForSuites) : 1;
  const unknownWeight = maxKnownWeight;

  const order = names
    .map((name) => ({ name, w: weights.has(name) ? weights.get(name) : unknownWeight }))
    .sort(byWeightDescThenName);

  const loads = new Array(n).fill(0);
  const buckets = Array.from({ length: n }, () => []);
  for (const o of order) {
    const target = loads.indexOf(Math.min(...loads));
    loads[target] += o.w;
    buckets[target].push(o);
  }

  for (const orphan of orphanNames.sort()) {
    console.log(`WEIGHT_ORPHAN ${orphan}`);
  }
  if (weightsIgnoredReason) {
    console.log(`WEIGHTS_IGNORED reason=${weightsIgnoredReason}`);
  }

  let emittedShards = 0;
  for (let i = 0; i < n; i++) {
    if (buckets[i].length === 0) continue;
    emittedShards++;
    for (const o of buckets[i]) {
      console.log(`SHARD ${i + 1} ${o.name} weight=${o.w}`);
    }
  }
  console.log(`SHARDS count=${emittedShards} suites=${names.length}`);
  exit(0);
}

// ---- minimal glob matcher (zero deps): '**' = any chars incl. '/', '*' =
// any chars excluding '/'. No other glob syntax is supported or needed here.
function globToRegExp(glob) {
  let re = '';
  for (let i = 0; i < glob.length; i++) {
    const c = glob[i];
    if (c === '*') {
      if (glob[i + 1] === '*') {
        re += '.*';
        i++;
        if (glob[i + 1] === '/') i++; // 'dir/**/x' -> 'dir/' + .* already eats the slash
      } else {
        re += '[^/]*';
      }
    } else if ('.+^${}()|[]\\'.includes(c)) {
      re += '\\' + c;
    } else {
      re += c;
    }
  }
  return new RegExp('^' + re + '$');
}

function matchesGlob(path, glob) {
  return globToRegExp(glob).test(path);
}

// ---- suite-map.yaml parser ----
// Hand-rolled, fixed 3-level schema (core: / full_run_triggers: / suites:).
// This is NOT a general YAML parser — see the header comment in
// tests/skills/suite-map.yaml for the exact indentation contract it relies on.
function parseSuiteMap(text) {
  const core = [];
  const sharedLibGlobs = [];
  const inertGlobs = [];
  const carryGlobs = [];
  const docsOnlyGlobs = [];
  const suites = {}; // name -> { globs: [], companions: [] }, insertion-ordered

  let section = null; // 'core' | 'shared' | 'suites' | 'inert' | 'carry' | 'docs'
  let currentSuite = null;
  let inGlobs = false;
  let inCompanions = false;

  for (const raw of text.split('\n')) {
    const line = raw.replace(/\r$/, '');
    if (line.trim() === '' || /^\s*#/.test(line)) continue;
    const indent = line.match(/^ */)[0].length;
    const trimmed = line.trim();

    if (indent === 0) {
      if (trimmed === 'core:') { section = 'core'; currentSuite = null; inGlobs = false; continue; }
      if (trimmed === 'full_run_triggers:') { section = 'shared'; currentSuite = null; inGlobs = false; continue; }
      if (trimmed === 'suites:') { section = 'suites'; currentSuite = null; inGlobs = false; continue; }
      if (trimmed === 'inert_globs:') { section = 'inert'; currentSuite = null; inGlobs = false; continue; }
      if (trimmed === 'carry_forward_globs:') { section = 'carry'; currentSuite = null; inGlobs = false; continue; }
      if (trimmed === 'docs_only_globs:') { section = 'docs'; currentSuite = null; inGlobs = false; continue; }
      section = null; currentSuite = null; inGlobs = false;
      continue;
    }

    if (section === 'core') {
      if (trimmed.startsWith('- ')) {
        const name = trimmed.slice(2).trim();
        // Same charset contract as suite keys: core names reach the workflow
        // shell via the suites output, so a non-conforming entry is treated
        // as a malformed map (fail-open), never emitted.
        if (!/^[A-Za-z0-9_-]+$/.test(name)) {
          throw new Error(`core entry violates [A-Za-z0-9_-]+: ${name.slice(0, 80)}`);
        }
        core.push(name);
      }
      continue;
    }

    if (section === 'inert' || section === 'carry' || section === 'docs') {
      const list = section === 'inert' ? inertGlobs : section === 'carry' ? carryGlobs : docsOnlyGlobs;
      if (trimmed.startsWith('- ')) list.push(trimmed.slice(2).trim());
      continue;
    }

    if (section === 'shared') {
      if (trimmed === 'shared_lib_globs:') { inGlobs = true; continue; }
      if (inGlobs && trimmed.startsWith('- ')) sharedLibGlobs.push(trimmed.slice(2).trim());
      continue;
    }

    if (section === 'suites') {
      if (indent === 2 && /^[A-Za-z0-9_-]+:$/.test(trimmed)) {
        currentSuite = trimmed.slice(0, -1);
        suites[currentSuite] = { globs: [], companions: [] };
        inGlobs = false;
        inCompanions = false;
        continue;
      }
      if (indent === 4 && trimmed === 'globs:' && currentSuite) {
        inGlobs = true;
        inCompanions = false;
        continue;
      }
      // D1 (nested-suite-reruns-duplicate-sweep-time): `companions:` switches the
      // row into companion mode and `globs:` switches it back, so a companion
      // item can never be read as a glob.
      // A flow-form `companions: [x]` (inline content on the key line) is not
      // supported; ignoring it would silently drop the edge, so it is a
      // malformed map and fails open like any other bad companions block.
      if (indent === 4 && /^companions:\s*[^\s#]/.test(trimmed) && currentSuite) {
        throw new Error(`inline companions not supported (use a block list): ${currentSuite}`);
      }
      if (indent === 4 && trimmed === 'companions:' && currentSuite) {
        inCompanions = true;
        inGlobs = false;
        continue;
      }
      if (indent >= 6 && currentSuite && trimmed.startsWith('- ')) {
        if (inGlobs) suites[currentSuite].globs.push(trimmed.slice(2).trim());
        else if (inCompanions) suites[currentSuite].companions.push(trimmed.slice(2).trim());
      }
    }
  }

  return { core, sharedLibGlobs, inertGlobs, carryGlobs, docsOnlyGlobs, suites };
}

// ---- docs-audit.yaml protected_paths_l3 reader (live, never duplicated) ----
function parseProtectedPathsL3(text) {
  const lines = text.split('\n');
  const out = [];
  let inBlock = false;
  for (const raw of lines) {
    const line = raw.replace(/\r$/, '');
    if (/^protected_paths_l3:\s*$/.test(line)) { inBlock = true; continue; }
    if (!inBlock) continue;
    if (line.trim() === '' || /^\s*#/.test(line)) continue;
    if (/^\s*-\s+/.test(line)) { out.push(line.replace(/^\s*-\s+/, '').trim()); continue; }
    break; // dedent to the next top-level key ends the block
  }
  return out;
}

// getChangedFiles <opts> [fail] — `fail(reason, path)` reports an input error
// and exits; FULL_RUN by default, a DOCS_ONLY false line in docs-only mode.
function getChangedFiles(opts, fail = fullRun) {
  if (opts.filesFrom) {
    let text;
    try {
      text = opts.filesFrom === '-' ? readFileSync(0, 'utf8') : readFileSync(opts.filesFrom, 'utf8');
    } catch (err) {
      fail('internal-error', `--files-from unreadable: ${String(err.message || err).slice(0, 200)}`);
      return [];
    }
    return text.split('\n').map((s) => s.trim()).filter(Boolean);
  }
  if (!opts.baseRef) {
    fail('internal-error', 'no --base-ref or --files-from supplied');
    return [];
  }
  try {
    // --no-renames (lane-gate validation RR-rename-blindness): rename detection
    // hides the source path (R100 shows only the destination), letting a
    // protected-file rename read as a benign path; delete+add keeps the old
    // path visible so protected/lib/unmapped triads still trip FULL_RUN.
    const out = execFileSync('git', ['diff', '--name-only', '--no-renames', `${opts.baseRef}...HEAD`], {
      cwd: opts.repoRoot,
      encoding: 'utf8',
    });
    return out.split('\n').map((s) => s.trim()).filter(Boolean);
  } catch (err) {
    fail('internal-error', `git diff --name-only --no-renames ${opts.baseRef}...HEAD failed: ${String(err.message || err).slice(0, 160)}`);
    return [];
  }
}

// loadContext <opts> — read and validate the map and the protected-L3 list.
// Returns { ctx } or { fail: <detail> }; the caller decides how a failure is
// reported (FULL_RUN internal-error in whole-PR mode, DELTA_REFUSED in delta mode).
function loadContext(opts) {
  const mapPath = resolve(opts.repoRoot, opts.mapPath || 'tests/skills/suite-map.yaml');
  const auditPath = resolve(opts.repoRoot, opts.auditPath || 'docs/ai/docs-audit.yaml');

  let mapText;
  try {
    mapText = readFileSync(mapPath, 'utf8');
  } catch {
    return { fail: `suite-map unreadable: ${mapPath}` };
  }
  let parsedMap;
  try {
    parsedMap = parseSuiteMap(mapText);
  } catch (err) {
    return { fail: `suite-map malformed: ${String(err.message || err).slice(0, 160)}` };
  }
  const { core, sharedLibGlobs, inertGlobs, carryGlobs, docsOnlyGlobs, suites } = parsedMap;
  if (core.length === 0 || Object.keys(suites).length === 0) {
    return { fail: `suite-map empty or malformed: ${mapPath}` };
  }
  // Every core entry must name a defined suite: a misspelled/removed core
  // row would otherwise emit CORE <ghost> (workflow runs a nonexistent
  // suite) and corrupt the DROPPED arithmetic (negative count).
  for (const c of core) {
    if (!suites[c]) {
      return { fail: `core entry has no suites row: ${c}` };
    }
  }

  // Companion edges (D1): every name must be a valid, defined, non-self row.
  // A malformed edge fails open like a ghost core entry.
  for (const [name, def] of Object.entries(suites)) {
    for (const comp of def.companions) {
      if (!/^[A-Za-z0-9_-]+$/.test(comp)) {
        return { fail: `suite-map malformed: companion violates [A-Za-z0-9_-]+: ${name} -> ${comp.slice(0, 80)}` };
      }
      if (!suites[comp]) {
        return { fail: `companion has no suites row: ${name} -> ${comp}` };
      }
      if (comp === name) {
        return { fail: `companion names its own row: ${name}` };
      }
    }
  }

  let protectedL3 = [];
  if (existsSync(auditPath)) {
    try {
      protectedL3 = parseProtectedPathsL3(readFileSync(auditPath, 'utf8'));
    } catch {
      // Unreadable protected-paths config: never run with silently-zero L3
      // coverage — fall open unconditionally rather than guess.
      return { fail: `docs-audit.yaml unreadable: ${auditPath}` };
    }
  }
  return { ctx: { core, sharedLibGlobs, inertGlobs, carryGlobs, docsOnlyGlobs, suites, protectedL3 } };
}

// classifyPaths <changed> <ctx> — pure classification of a non-empty path list.
// Returns { full: { reason, path } } or { selected: Map<suite, first path> }.
function classifyPaths(changed, ctx) {
  const { core, sharedLibGlobs, inertGlobs, suites, protectedL3 } = ctx;
  const coreSet = new Set(core);

  // Priority 1: protected L3 surfaces (exact path match — docs-audit.yaml
  // lists literal files, not globs).
  for (const path of changed) {
    if (protectedL3.includes(path)) return { full: { reason: 'protected-l3', path } };
  }

  // Priority 2: shared-lib fan-out.
  for (const path of changed) {
    for (const g of sharedLibGlobs) {
      if (matchesGlob(path, g)) return { full: { reason: 'shared-lib', path } };
    }
  }

  // Priority 3 (inert) and 4 (suite match) and 5 (unmapped). Every suite
  // (core included) is checked so a path that only touches a core suite's
  // own source is correctly treated as mapped (core already always runs) —
  // only non-core matches produce a SELECTED line.
  const selected = new Map(); // suite -> first matching path
  let firstUnmapped = null;

  for (const path of changed) {
    if (inertGlobs.some((g) => matchesGlob(path, g))) continue;
    let matchedAny = false;
    for (const [name, def] of Object.entries(suites)) {
      const globs = def.globs.concat([`tests/skills/test-${name}.sh`]);
      const suiteMatched = globs.some((g) => matchesGlob(path, g));
      if (suiteMatched) {
        matchedAny = true;
        if (!coreSet.has(name) && !selected.has(name)) selected.set(name, path);
      }
    }
    if (!matchedAny && firstUnmapped === null) firstUnmapped = path;
  }

  if (firstUnmapped !== null) return { full: { reason: 'unmapped', path: firstUnmapped } };
  return { selected };
}

// expandCompanions <selected> <ctx> — D2: the selection plus every companion,
// transitively. `queue` is seeded with the core suites, then the selected ones;
// a suite is added at most once (so a cycle terminates) with the reason
// `companion:<parent>`. Core suites always run, so they are never added.
function expandCompanions(selected, ctx) {
  const coreSet = new Set(ctx.core);
  const out = new Map(selected);
  const queue = [...ctx.core, ...selected.keys()];
  for (let i = 0; i < queue.length; i++) {
    const parent = queue[i];
    const comps = (ctx.suites[parent] && ctx.suites[parent].companions) || [];
    for (const comp of comps) {
      if (coreSet.has(comp) || out.has(comp)) continue;
      out.set(comp, 'companion:' + parent);
      queue.push(comp);
    }
  }
  return out;
}

function printSelection(ctx, pathSelected) {
  const selected = expandCompanions(pathSelected, ctx);
  for (const c of ctx.core) console.log(`CORE ${c} reason=core`);
  for (const [name, path] of selected) console.log(`SELECTED ${name} reason=${path}`);
  const dropped = Object.keys(ctx.suites).length - ctx.core.length - selected.size;
  console.log(`DROPPED ${dropped}`);
}

// ---- delta mode (D4) ----

function deltaRefuse(reason, path) {
  console.log(`DELTA_REFUSED reason=${reason}${path === undefined ? '' : ` path=${path}`}`);
  exit(0);
}

function gitResolveCommit(repoRoot, rev) {
  return execFileSync('git', ['rev-parse', '--verify', '--quiet', `${rev}^{commit}`], {
    cwd: repoRoot, encoding: 'utf8',
  }).trim();
}

// gitIsAncestor — true/false from the exit status; any other failure throws.
function gitIsAncestor(repoRoot, baseSha, headSha) {
  try {
    execFileSync('git', ['merge-base', '--is-ancestor', baseSha, headSha], { cwd: repoRoot, stdio: 'ignore' });
    return true;
  } catch (err) {
    if (err && err.status === 1) return false;
    throw err;
  }
}

function deltaMain(opts) {
  const loaded = loadContext(opts);
  if (loaded.fail) return deltaRefuse('internal-error');
  const { ctx } = loaded;

  let baseSha;
  let headSha;
  try {
    baseSha = gitResolveCommit(opts.repoRoot, opts.deltaBase);
    headSha = gitResolveCommit(opts.repoRoot, opts.head || 'HEAD');
  } catch {
    return deltaRefuse('internal-error');
  }
  let ancestor;
  try {
    ancestor = gitIsAncestor(opts.repoRoot, baseSha, headSha);
  } catch {
    return deltaRefuse('internal-error');
  }
  if (!ancestor) return deltaRefuse('not-ancestor');

  let changed;
  try {
    const out = execFileSync('git', ['diff', '--name-only', '--no-renames', baseSha, headSha], {
      cwd: opts.repoRoot, encoding: 'utf8',
    });
    changed = out.split('\n').map((x) => x.trim()).filter(Boolean);
  } catch {
    return deltaRefuse('internal-error');
  }

  const eligible = (p) => ctx.inertGlobs.some((g) => matchesGlob(p, g))
    || ctx.carryGlobs.some((g) => matchesGlob(p, g));
  for (const p of changed) {
    if (!eligible(p)) return deltaRefuse('ineligible', p);
  }

  console.log(`DELTA base=${opts.deltaBase}`);
  if (changed.length === 0) {
    printSelection(ctx, new Map());
    return;
  }
  const result = classifyPaths(changed, ctx);
  if (result.full) return deltaRefuse(`full-run:${result.full.reason}`, result.full.path);
  printSelection(ctx, result.selected);
}

// ---- docs-only mode (docs-only-pr-ci-skip) ----

function docsVerdict(value, reason, path, count) {
  // One line always: an error detail (git's message) may carry newlines.
  const detail = (path === undefined ? '' : ` path=${String(path).replace(/\s+/g, ' ')}`)
    + (count === undefined ? '' : ` paths=${count}`);
  console.log(`DOCS_ONLY ${value} reason=${reason}${detail}`);
  exit(0);
}

function docsOnlyMain(opts) {
  const loaded = loadContext(opts);
  if (loaded.fail) return docsVerdict(false, 'internal-error', loaded.fail);
  const { ctx } = loaded;
  if (ctx.docsOnlyGlobs.length === 0) return docsVerdict(false, 'no-docs-only-globs');
  const changed = getChangedFiles(opts, (reason, path) => docsVerdict(false, reason, path));
  if (changed.length === 0) return docsVerdict(false, 'empty-diff');
  // The selector's own priority-1 class: a protected-L3 path is never docs-only.
  const cls = classifyPaths(changed, ctx);
  if (cls.full && cls.full.reason === 'protected-l3') return docsVerdict(false, 'protected-l3', cls.full.path);
  for (const p of changed) {
    if (!ctx.docsOnlyGlobs.some((g) => matchesGlob(p, g))) return docsVerdict(false, 'not-docs', p);
  }
  return docsVerdict(true, 'all-docs', undefined, changed.length);
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  opts.repoRoot = resolve(opts.repoRoot || DEFAULT_REPO_ROOT);
  if (opts.selectedPlanFrom !== null) return selectedPlanMain(opts);
  if (opts.orderFrom !== null) return orderMain(opts);
  if (opts.shards !== null) return shardMain(opts);
  if (opts.deltaBase !== null) return deltaMain(opts);
  if (opts.docsOnly) return docsOnlyMain(opts);

  const loaded = loadContext(opts);
  if (loaded.fail) return fullRun('internal-error', loaded.fail);
  const { ctx } = loaded;

  const changed = getChangedFiles(opts);

  if (changed.length === 0) {
    printSelection(ctx, new Map());
    return;
  }

  const result = classifyPaths(changed, ctx);
  if (result.full) return fullRun(result.full.reason, result.full.path);
  printSelection(ctx, result.selected);
}

// Importable without side effects (suite-reuse.mjs reuses the map parser and the
// glob matcher): main runs only when this file is the entry point.
function realOrResolve(p) {
  try { return realpathSync(p); } catch { return resolve(p); }
}
const isMain = process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url));

if (isMain) runMain(() => main(), {
  onError(err) {
    try {
      if (process.argv.includes('--delta-base')) deltaRefuse('internal-error');
      if (process.argv.includes('--docs-only')) docsVerdict(false, 'internal-error', String((err && err.message) || err).slice(0, 200));
      fullRun('internal-error', String((err && err.message) || err).slice(0, 200));
    } catch (e) {
      if (e instanceof ExitSignal) { process.exitCode = e.code; return; }
      throw e;
    }
  },
});

export { parseSuiteMap, matchesGlob };

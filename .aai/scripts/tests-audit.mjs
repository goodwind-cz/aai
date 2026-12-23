#!/usr/bin/env node
// tests-audit.mjs — /aai-tests-audit (CHANGE tests-audit-with-remediation).
//
// REPORT (default, read-only):
//   node .aai/scripts/tests-audit.mjs [--out <dir>] [--json] [--tdd-dir <dir>] [--results-dir <dir>]
//     Classifies orphan, duplicate, stale, never-failing and always-skipping
//     tests with evidence and writes ONE report pair under --out (default
//     docs/ai/reports): tests-audit-<stamp>.md and .json. Nothing else is
//     written. --json prints the JSON to stdout instead of the digest.
//
// REMEDIATION (operator-approved, batched, file-level):
//   --propose <id>[,<id>...]   write docs/ai/tests-audit/batch.json (approved: false)
//                              with the removal proof of each admitted item;
//                              a finding without proof is refused, never admitted
//   --approve --by <who>       mark the proposed batch approved (only after the
//                              operator approved exactly this batch)
//   --apply                    git mv each item to tests/_archive/ with a reason
//                              and back-link header, remove the CI wiring rows
//                              the move requires, record the batch in the ledger
//   --verify [--sweep-cmd <c>] run the full sweep and the mutation gate for the
//                              batch, record both results; a red result stops
//                              every later --propose/--apply
//   --status                   print the ledger
//
// EXIT CODES
//   0  report written / step done / verification green
//   2  usage error
//   3  refused (no approved batch, proof no longer holds, an earlier batch is
//      red or unverified, a file is modified or untracked)
//   5  verification red (recorded)
//
// Node stdlib only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { toPosix } from './lib/docs-model.mjs';
import {
  scan, decide, renderMarkdown, publicResult,
  ARCHIVE_DIR, BATCH_PATH, LEDGER_PATH, SUITE_MAP_PATH, SUITE_WEIGHTS_PATH,
  isFrameworkSuite, suiteNameOf,
} from './lib/tests-audit-core.mjs';

const ROOT = process.cwd();
const SCRIPTS_DIR = path.dirname(fileURLToPath(import.meta.url));
// through the canonical test dispatcher (.aai/AGENTS.md): it owns the timeout
// and reaps the whole process group (PR #760 review)
const DEFAULT_SWEEP = process.platform === 'win32'
  ? 'env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 bash tests/skills/test-framework.sh'
  : 'env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh';
const PIN_FILES_DIR = 'tests/skills/lib';

function usage(code, msg) {
  if (msg) console.error(`tests-audit: ${msg}`);
  const out = code === 0 ? console.log : console.error;
  out('Usage: tests-audit.mjs [--out <dir>] [--json] [--tdd-dir <dir>] [--results-dir <dir>]');
  out('       tests-audit.mjs --propose <id>[,<id>...] | --approve --by <who> | --apply | --verify [--sweep-cmd <cmd>] | --status');
  exit(code);
}

function parseArgs(argv) {
  const a = { mode: 'report', json: false };
  const val = (i, flag) => {
    if (i + 1 >= argv.length || argv[i + 1].startsWith('--')) usage(2, `${flag} needs a value`);
    return argv[i + 1];
  };
  const setMode = (m) => { if (a.mode !== 'report') usage(2, `--${m} cannot be combined with --${a.mode}`); a.mode = m; };
  for (let i = 2; i < argv.length; i += 1) {
    const t = argv[i];
    if (t === '--help' || t === '-h') usage(0);
    else if (t === '--json') a.json = true;
    else if (t === '--out') { a.out = val(i, t); i += 1; }
    else if (t === '--tdd-dir') { a.tddDir = val(i, t); i += 1; }
    else if (t === '--results-dir') { a.resultsDir = val(i, t); i += 1; }
    else if (t === '--propose') { setMode('propose'); a.ids = val(i, t).split(',').map((s) => s.trim()).filter(Boolean); i += 1; }
    else if (t === '--approve') setMode('approve');
    else if (t === '--by') { a.by = val(i, t); i += 1; }
    else if (t === '--apply') setMode('apply');
    else if (t === '--verify') setMode('verify');
    else if (t === '--sweep-cmd') { a.sweepCmd = val(i, t); i += 1; }
    else if (t === '--status') setMode('status');
    else usage(2, `unknown argument: ${t}`);
  }
  return a;
}

const abs = (r) => path.join(ROOT, r);
function scanOpts(a) {
  return {
    tddDir: path.resolve(ROOT, a.tddDir || 'docs/ai/tdd'),
    resultsDir: path.resolve(ROOT, a.resultsDir || 'tests/skills/results'),
  };
}
function stampNow() { return new Date().toISOString().replace(/\.\d+Z$/, 'Z').replace(/[-:]/g, ''); }

function readLedger() {
  const t = fs.existsSync(abs(LEDGER_PATH)) ? fs.readFileSync(abs(LEDGER_PATH), 'utf8') : '';
  return t.split('\n').filter((l) => l.trim()).map((l) => JSON.parse(l));
}
function appendLedger(entry) {
  fs.mkdirSync(path.dirname(abs(LEDGER_PATH)), { recursive: true });
  fs.appendFileSync(abs(LEDGER_PATH), `${JSON.stringify(entry)}\n`);
}
function readBatch() {
  if (!fs.existsSync(abs(BATCH_PATH))) return null;
  return JSON.parse(fs.readFileSync(abs(BATCH_PATH), 'utf8'));
}
function writeBatch(b) {
  fs.mkdirSync(path.dirname(abs(BATCH_PATH)), { recursive: true });
  fs.writeFileSync(abs(BATCH_PATH), `${JSON.stringify(b, null, 2)}\n`);
}
// NB-1 (review round 1): approval binds to the exact items approved.
function itemsDigest(b) {
  return createHash('sha256').update(JSON.stringify(b.items)).digest('hex');
}
function refuse(msg) { console.error(`REFUSED: ${msg}`); exit(3); }

// A red or unverified batch stops every later batch (AC-004).
function requireGreenLedger() {
  const last = new Map();
  for (const e of readLedger()) last.set(e.batch_id, e);
  for (const [id, e] of last) {
    if (e.status === 'red') refuse(`batch ${id} verification is red; fix or revert it before another batch`);
    if (e.status === 'applied') refuse(`batch ${id} is applied but not verified; run --verify first`);
  }
}

function git(args) {
  return spawnSync('git', args, { cwd: ROOT, encoding: 'utf8' });
}

// ------------------------------------------------------------------ report

function report(a) {
  const result = scan(ROOT, scanOpts(a));
  const pub = publicResult(result);
  const stamp = stampNow();
  const outDir = path.resolve(ROOT, a.out || 'docs/ai/reports');
  fs.mkdirSync(outDir, { recursive: true });
  const base = path.join(outDir, `tests-audit-${stamp}`);
  const md = renderMarkdown(pub, { date: stamp.slice(0, 8), stamp });
  fs.writeFileSync(`${base}.md`, md);
  fs.writeFileSync(`${base}.json`, `${JSON.stringify({ stamp, ...pub }, null, 2)}\n`);
  if (a.json) { console.log(JSON.stringify({ stamp, ...pub }, null, 2)); return; }
  process.stdout.write(md);
  console.log(`Report: ${toPosix(path.relative(ROOT, base))}.md (+ .json)`);
}

// ----------------------------------------------------------------- propose

function propose(a) {
  requireGreenLedger();
  const result = scan(ROOT, scanOpts(a));
  const byId = new Map(result.findings.map((f) => [f.id, f]));
  const unknown = a.ids.filter((id) => !byId.has(id));
  if (unknown.length) refuse(`unknown finding id(s): ${unknown.join(', ')} (re-run the report)`);
  const chosen = a.ids.map((id) => byId.get(id));
  const files = new Set(chosen.filter((f) => f.unit === 'file').map((f) => f.file));
  const items = [];
  const refused = [];
  for (const f of chosen) {
    if (f.unit !== 'file') { refused.push({ id: f.id, reason: `function-level finding (${f.unit}): git mv moves files; merge it by hand` }); continue; }
    // proof against the batch as a whole: no item may be covered by another item
    const d = decide(result._ctx, f, files);
    if (d.disposition !== 'remove-candidate') { refused.push({ id: f.id, reason: `${d.disposition}: ${d.missing.join('; ')}` }); continue; }
    // one move per file: several findings of one file merge into one item (PR #760 review)
    const same = items.find((x) => x.file === f.file);
    if (same) { same.ids.push(f.id); same.reason += `; ${f.class}: ${f.evidence}`; continue; }
    items.push({ id: f.id, ids: [f.id], class: f.class, file: f.file, reason: `${f.class}: ${f.evidence}`, criteria: d.criteria, proof: d.proof });
  }
  const batch = { batch_id: `batch-${stampNow()}`, approved: false, approved_by: null, status: 'proposed', scan: { tdd_dir: a.tddDir || null, results_dir: a.resultsDir || null }, items, refused };
  writeBatch(batch);
  console.log(`Proposed ${batch.batch_id}: ${items.length} item(s) admitted, ${refused.length} refused -> ${BATCH_PATH}`);
  for (const r of refused) console.log(`  REFUSED ${r.id}: ${r.reason}`);
  for (const it of items) console.log(`  ITEM ${it.id}: ${it.file} (${it.class})`);
  console.log('Approval: show the batch to the operator; only after an explicit yes run --approve --by <who>.');
}

function approve(a) {
  if (!a.by) usage(2, '--approve needs --by <who>');
  const b = readBatch();
  if (!b || b.status !== 'proposed') refuse(`no proposed batch at ${BATCH_PATH}`);
  if (!b.items.length) refuse(`${b.batch_id} admits no item`);
  b.approved = true;
  b.approved_by = a.by;
  b.approved_at = new Date().toISOString();
  b.approved_items_sha256 = itemsDigest(b);
  writeBatch(b);
  console.log(`Approved ${b.batch_id} (${b.items.length} item(s)) by ${a.by}`);
}

// ------------------------------------------------------------------- apply

function commentPrefix(r) { return /\.(mjs|js)$/.test(r) ? '//' : '#'; }
function withHeader(content, lines) {
  if (content.startsWith('#!')) {
    const nl = content.indexOf('\n');
    return nl === -1 ? `${content}\n${lines.join('\n')}\n` : `${content.slice(0, nl + 1)}${lines.join('\n')}\n${content.slice(nl + 1)}`;
  }
  return `${lines.join('\n')}\n${content}`;
}

// Remove the suite's suite-map row, its core entry and every companion edge
// to it (a companion list left empty loses its key: an empty list is a
// malformed map).
function dropSuiteMapRow(text, name) {
  const lines = text.split('\n');
  const out = [];
  let section = null;
  let skipping = false;
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    const indent = line.match(/^ */)[0].length;
    const t = line.trim();
    if (indent === 0 && t && !t.startsWith('#')) { section = t; skipping = false; }
    if (section === 'suites:' && indent === 2 && /^[A-Za-z0-9_-]+:$/.test(t)) skipping = t === `${name}:`;
    if (skipping) continue;
    if (section === 'core:' && t === `- ${name}`) continue;
    if (section === 'suites:' && indent >= 6 && t === `- ${name}`) continue;
    out.push(line);
  }
  // an emptied `companions:` key
  const cleaned = [];
  for (let i = 0; i < out.length; i += 1) {
    if (out[i].trim() === 'companions:' && !(out[i + 1] || '').trim().startsWith('- ')) continue;
    cleaned.push(out[i]);
  }
  return cleaned.join('\n');
}

function dropTsvRows(text, keys) {
  return text.split('\n').filter((l) => l.startsWith('#') || !l.split('\t').some((c) => keys.has(c.trim()))).join('\n');
}

function batchScanOpts(b) {
  return scanOpts({ tddDir: b.scan?.tdd_dir || undefined, resultsDir: b.scan?.results_dir || undefined });
}

function apply() {
  requireGreenLedger();
  const b = readBatch();
  if (!b || b.status !== 'proposed') refuse(`no proposed batch at ${BATCH_PATH}`);
  if (b.approved !== true) refuse(`${b.batch_id} is not approved (run --approve --by <who> after the operator's explicit yes)`);
  if (!b.items.length) refuse(`${b.batch_id} admits no item`);
  if (b.approved_items_sha256 !== itemsDigest(b)) refuse(`${b.batch_id} changed after its approval; propose and approve it again`);
  // the proof must still hold on the tree as it is now
  const result = scan(ROOT, batchScanOpts(b));
  const files = new Set(b.items.map((it) => it.file));
  for (const it of b.items) {
    const f = result.findings.find((x) => x.id === it.id);
    if (!f) refuse(`${it.id} (${it.file}) is no longer reported; re-run the report and propose again`);
    if (f.file !== it.file || f.unit !== 'file') refuse(`${it.id} names ${f.file}, not ${it.file}`);
    const d = decide(result._ctx, f, files);
    if (d.disposition !== 'remove-candidate') refuse(`proof for ${it.id} no longer holds: ${d.missing.join('; ')}`);
    const tracked = git(['ls-files', '--error-unmatch', it.file]);
    if (tracked.status !== 0) refuse(`${it.file} is not tracked by git`);
    const dirty = git(['status', '--porcelain', '--', it.file]);
    if (dirty.stdout.trim()) refuse(`${it.file} has uncommitted changes`);
  }
  const destOf = (it) => `${ARCHIVE_DIR}/${it.file.replace(/^tests\//, '')}`;
  // every move is checked before the first one runs, so a refusal leaves
  // the tree untouched (no half-applied batch without a ledger line)
  for (const it of b.items) {
    const dest = destOf(it);
    if (fs.existsSync(abs(dest))) refuse(`${dest} already exists`);
    fs.mkdirSync(path.dirname(abs(dest)), { recursive: true });
    const dry = git(['mv', '-n', it.file, dest]);
    if (dry.status !== 0) refuse(`git mv ${it.file} would fail: ${dry.stderr.trim()}`);
  }
  const moved = [];
  const wiring = [];
  for (const it of b.items) {
    const dest = destOf(it);
    const mv = git(['mv', it.file, dest]);
    if (mv.status !== 0) {
      appendLedger({ batch_id: b.batch_id, status: 'applied', at: new Date().toISOString(), approved_by: b.approved_by, moved, wiring, error: `git mv ${it.file} failed: ${mv.stderr.trim()}` });
      b.status = 'applied';
      writeBatch(b);
      refuse(`git mv ${it.file} failed after ${moved.length} move(s), recorded in the ledger: ${mv.stderr.trim()}`);
    }
    const p = commentPrefix(dest);
    const covered = [...new Set([...(it.proof?.criteria || []).flatMap((c) => c.covered_by), ...(it.proof?.mutations || []).flatMap((m) => m.covered_by)])].sort();
    const header = [
      `${p} ARCHIVED by /aai-tests-audit ${b.batch_id} (approved by ${b.approved_by}): ${it.reason}`,
      `${p} Original: ${it.file}. Covered by: ${covered.join(', ') || 'no remaining test needed (no criterion or mutation)'}`,
    ];
    fs.writeFileSync(abs(dest), withHeader(fs.readFileSync(abs(dest), 'utf8'), header));
    moved.push({ from: it.file, to: dest });
    const keys = new Set([path.posix.basename(it.file), it.file]);
    if (isFrameworkSuite(it.file)) {
      const name = suiteNameOf(it.file);
      keys.add(name);
      for (const [file, fn] of [[SUITE_MAP_PATH, (t) => dropSuiteMapRow(t, name)], [SUITE_WEIGHTS_PATH, (t) => dropTsvRows(t, new Set([name]))]]) {
        if (!fs.existsSync(abs(file))) continue;
        const before = fs.readFileSync(abs(file), 'utf8');
        const after = fn(before);
        if (after !== before) { fs.writeFileSync(abs(file), after); wiring.push({ file, removed: name }); }
      }
    }
    if (fs.existsSync(abs(PIN_FILES_DIR))) {
      for (const f of fs.readdirSync(abs(PIN_FILES_DIR)).sort()) {
        if (!f.endsWith('.tsv')) continue;
        const file = `${PIN_FILES_DIR}/${f}`;
        const before = fs.readFileSync(abs(file), 'utf8');
        const after = dropTsvRows(before, keys);
        if (after !== before) { fs.writeFileSync(abs(file), after); wiring.push({ file, removed: [...keys].join(' ') }); }
      }
    }
  }
  b.status = 'applied';
  writeBatch(b);
  appendLedger({ batch_id: b.batch_id, status: 'applied', at: new Date().toISOString(), approved_by: b.approved_by, moved, wiring });
  console.log(`Applied ${b.batch_id}: ${moved.length} file(s) moved to ${ARCHIVE_DIR}/, ${wiring.length} wiring change(s)`);
  for (const m of moved) console.log(`  git mv ${m.from} -> ${m.to}`);
  for (const w of wiring) console.log(`  wiring ${w.file}: removed ${w.removed}`);
  const leftover = [];
  for (const m of moved) {
    const g = git(['grep', '-l', '-F', path.posix.basename(m.from), '--', 'tests', '.github', ':!tests/_archive']);
    for (const f of (g.stdout || '').split('\n').filter(Boolean)) leftover.push(`${f} still names ${path.posix.basename(m.from)}`);
  }
  for (const l of leftover) console.log(`  NOTE: ${l} (review by hand)`);
  console.log('Next: run --verify (full sweep + mutation gate) before any other batch.');
}

// ------------------------------------------------------------------ verify

function specsOf(b) {
  const specs = new Set();
  for (const it of b.items) {
    for (const c of it.criteria || []) if (!c.startsWith('canon:')) specs.add(c.split('/')[0]);
  }
  return [...specs].sort();
}

function verify(a) {
  const b = readBatch();
  const last = readLedger().filter((e) => b && e.batch_id === b.batch_id).pop();
  // an applied batch, or a red one being re-verified after a fix or revert
  if (!b || !['applied', 'red'].includes(b.status) || !last || !['applied', 'red'].includes(last.status)) refuse('no applied or red batch to verify');
  const cmd = a.sweepCmd || DEFAULT_SWEEP;
  console.log(`Sweep: ${cmd}`);
  const sweep = spawnSync('bash', ['-c', cmd], { cwd: ROOT, stdio: ['ignore', 'inherit', 'inherit'] });
  const sweepRc = sweep.status === null ? 1 : sweep.status;
  const gates = [];
  const plan = scan(ROOT, batchScanOpts(b))._ctx.plan;
  for (const spec of specsOf(b)) {
    const specPath = plan.specPaths.get(spec);
    if (!specPath) { gates.push({ spec, rc: null, note: 'spec not found: gate could not run (counted red)' }); continue; }
    const g = spawnSync(process.execPath, [path.join(SCRIPTS_DIR, 'mutation-gate.mjs'), '--spec', specPath], { cwd: ROOT, encoding: 'utf8' });
    gates.push({ spec, path: specPath, rc: g.status, summary: (g.stdout || '').trim().split('\n').pop() || '' });
  }
  const red = sweepRc !== 0 || gates.some((g) => g.rc !== 0);
  const status = red ? 'red' : 'pass';
  appendLedger({ batch_id: b.batch_id, status, at: new Date().toISOString(), sweep: { cmd, rc: sweepRc }, mutation_gate: gates });
  b.status = status === 'pass' ? 'verified' : 'red';
  writeBatch(b);
  console.log(`Sweep rc=${sweepRc}`);
  for (const g of gates) console.log(`Mutation gate ${g.spec}: rc=${g.rc}${g.note ? ` (${g.note})` : ''}`);
  console.log(`VERIFY ${status.toUpperCase()}: ${b.batch_id}${red ? ' — no further batch until this is fixed or reverted' : ''}`);
  if (red) exit(5);
}

function status() {
  const entries = readLedger();
  if (!entries.length) { console.log('No batch recorded.'); return; }
  for (const e of entries) console.log(`${e.at} ${e.batch_id} ${e.status}`);
}

function main() {
  const a = parseArgs(process.argv);
  if (a.mode === 'report') report(a);
  else if (a.mode === 'propose') propose(a);
  else if (a.mode === 'approve') approve(a);
  else if (a.mode === 'apply') apply();
  else if (a.mode === 'verify') verify(a);
  else if (a.mode === 'status') status();
}

runMain(() => main());

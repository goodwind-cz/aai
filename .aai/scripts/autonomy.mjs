#!/usr/bin/env node
// autonomy.mjs — the `autonomy:` setting of docs/ai/project-config.yaml and the one writer of
// auto-picked decisions (spec-autonomy-setting-auto-picks-recommended D4).
//
// Under `autonomy: high` three routine stops take their recommended option instead of waiting
// for the owner, and each pick is appended to docs/ai/decisions.jsonl. The stop set is CLOSED:
// the merge, the release, the L3 pre-merge checkpoint and the L3 review waiver are not in it and
// never can be reached through this file.
//
//   node .aai/scripts/autonomy.mjs status [--root <dir>] [--json]
//   node .aai/scripts/autonomy.mjs decide --stop <review_round_cap|l3_worktree|intake_optional>
//        --ref <ref> [--round <used>/<cap>] [--recommendation <not_needed|optional|recommended|required>]
//        [--state <path>] [--root <dir>] [--ledger <path>]
//   node .aai/scripts/autonomy.mjs list --ref <ref> [--root <dir>] [--ledger <path>] [--json]
//
// Exit codes: 0 picked, already logged, or printed · 2 usage error or a stop outside the set ·
// 3 not picked (setting not high, or a `required` worktree recommendation): the caller keeps
// today's stop · 1 the STATE write or the ledger append failed (nothing logged).

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { loadProjectConfig, autonomySettings, PROJECT_CONFIG_REL } from './lib/project-config.mjs';
import { roundMenu } from './round-budget.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const STOPS = Object.freeze(['review_round_cap', 'l3_worktree', 'intake_optional']);
const WORKTREE_OPTIONS = Object.freeze(['worktree', 'inline', 'waived']);
// `required` is absent on purpose: it keeps its human gate.
const WORKTREE_PICK = Object.freeze({ not_needed: 'inline', optional: 'inline', recommended: 'worktree' });
const INTAKE_OPTIONS = Object.freeze([
  'ask the closing questions',
  'skip: human_time_minutes null, strategy left to Planning',
]);

function fail(code, msg) {
  process.stderr.write(`autonomy: ${msg}\n`);
  process.exit(code);
}

function parseFlags(argv) {
  const flags = {};
  for (let i = 0; i < argv.length; i += 1) {
    if (!argv[i].startsWith('--')) fail(2, `unexpected argument "${argv[i]}"`);
    const key = argv[i].slice(2);
    const next = argv[i + 1];
    if (next !== undefined && !next.startsWith('--')) { flags[key] = next; i += 1; } else flags[key] = true;
  }
  return flags;
}

function str(flags, key) {
  return typeof flags[key] === 'string' && flags[key] !== '' ? flags[key] : null;
}

// The three options of the round-cap menu, split at its numbered markers.
function roundOptions(ref) {
  return roundMenu(ref).split(/ (?=\(\d\) )/).map((o) => o.trim());
}

function readLedger(ledger) {
  let raw;
  try { raw = fs.readFileSync(ledger, 'utf8'); } catch { return []; }
  const out = [];
  for (const line of raw.split(/\r?\n/)) {
    if (!line.includes('autonomy_decision')) continue;
    try {
      const r = JSON.parse(line);
      if (r && r.type === 'autonomy_decision') out.push(r);
    } catch { /* not a record */ }
  }
  return out;
}

function settingsOf(root) {
  const s = autonomySettings(loadProjectConfig(root));
  for (const note of s.notes) process.stderr.write(`NOTE: ${PROJECT_CONFIG_REL} ${note}\n`);
  return s;
}

function runStatus(flags, root) {
  const s = settingsOf(root);
  if (flags.json === true) process.stdout.write(`${JSON.stringify({ autonomy: s.autonomy, round_budget: s.round_budget })}\n`);
  else process.stdout.write(`autonomy: ${s.autonomy} round_budget: ${s.round_budget}\n`);
  return 0;
}

function runDecide(flags, root, ledger) {
  const stop = str(flags, 'stop');
  const ref = str(flags, 'ref');
  if (stop === null || ref === null) fail(2, 'decide requires --stop and --ref');
  if (!STOPS.includes(stop)) {
    fail(2, `"${stop}" is not an autonomy stop (${STOPS.join(', ')}); the merge, the release, the L3 pre-merge checkpoint and the L3 review waiver stay with the owner`);
  }
  const rec = { v: 1, ts: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z'), actor: 'autonomy', type: 'autonomy_decision', ref_id: ref, stop };
  if (stop === 'review_round_cap') {
    const round = str(flags, 'round');
    if (round === null || !/^\d+\/\d+$/.test(round)) fail(2, 'review_round_cap requires --round <used>/<cap>');
    rec.options = roundOptions(ref);
    rec.picked = rec.options[0];
    rec.round = round;
  } else if (stop === 'l3_worktree') {
    const recommendation = str(flags, 'recommendation');
    if (recommendation === null) fail(2, 'l3_worktree requires --recommendation');
    rec.options = [...WORKTREE_OPTIONS];
    rec.recommendation = recommendation;
    rec.picked = Object.prototype.hasOwnProperty.call(WORKTREE_PICK, recommendation) ? WORKTREE_PICK[recommendation] : null;
  } else {
    rec.options = [...INTAKE_OPTIONS];
    rec.picked = INTAKE_OPTIONS[1];
  }
  rec.authority = 'autonomy-high';

  const settings = settingsOf(root);
  if (settings.autonomy !== 'high') {
    process.stdout.write(`NOT-PICKED ${stop} for ${ref}: autonomy is ${settings.autonomy}; keep the stop\n`);
    return 3;
  }
  if (rec.picked === null) {
    process.stdout.write(`NOT-PICKED ${stop} for ${ref}: recommendation "${rec.recommendation}" keeps its human gate\n`);
    return 3;
  }
  // One line per ref, stop and round (or pick): a repeated call logs nothing new.
  const already = readLedger(ledger).some((r) => r.ref_id === ref && r.stop === stop
    && r.picked === rec.picked && (stop !== 'review_round_cap' || r.round === rec.round));
  if (stop === 'l3_worktree') {
    const args = [path.join(HERE, 'state.mjs'), 'set-worktree', '--user-decision', rec.picked, '--rationale', 'autonomy-high'];
    if (str(flags, 'state') !== null) args.push('--state', path.resolve(flags.state));
    try {
      execFileSync(process.execPath, args, { cwd: root, stdio: ['ignore', 'ignore', 'pipe'], encoding: 'utf8' });
    } catch (err) {
      fail(1, `state.mjs set-worktree failed; nothing logged: ${String(err.stderr || err.message).trim()}`);
    }
  }
  if (already) {
    process.stdout.write(`AUTO-PICKED (autonomy: high) ${stop} for ${ref}: already logged\n`);
    return 0;
  }
  try {
    fs.mkdirSync(path.dirname(ledger), { recursive: true });
    fs.appendFileSync(ledger, `${JSON.stringify(rec)}\n`);
  } catch (err) {
    fail(1, `could not append to ${ledger} (${err.code || 'error'})`);
  }
  process.stdout.write(`AUTO-PICKED (autonomy: high) ${stop} for ${ref}: ${rec.picked}\n`);
  return 0;
}

function runList(flags, ledger) {
  const ref = str(flags, 'ref');
  if (ref === null) fail(2, 'list requires --ref');
  const rows = readLedger(ledger).filter((r) => r.ref_id === ref);
  if (flags.json === true) {
    process.stdout.write(`${JSON.stringify(rows)}\n`);
    return 0;
  }
  for (const r of rows) process.stdout.write(`${r.ts} ${r.stop}${r.round ? ` ${r.round}` : ''} -> ${r.picked}\n`);
  return 0;
}

function main(argv) {
  const cmd = argv[0];
  if (!['status', 'decide', 'list'].includes(cmd)) fail(2, 'usage: autonomy.mjs status|decide|list [flags]');
  const flags = parseFlags(argv.slice(1));
  const root = str(flags, 'root') !== null ? path.resolve(flags.root) : process.cwd();
  const ledger = str(flags, 'ledger') !== null ? path.resolve(flags.ledger) : path.join(root, 'docs/ai/decisions.jsonl');
  if (cmd === 'status') return runStatus(flags, root);
  if (cmd === 'decide') return runDecide(flags, root, ledger);
  return runList(flags, ledger);
}

export { STOPS, readLedger };

const realOrResolve = (p) => { try { return fs.realpathSync(p); } catch { return path.resolve(p); } };
if (process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url))) {
  process.exitCode = main(process.argv.slice(2));
}

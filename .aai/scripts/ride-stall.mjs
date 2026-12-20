#!/usr/bin/env node
// ride-stall.mjs — records the stall of a ride that ended without a PR or a
// parked question, for rides outside AAI Live (spec-flow-metrics-chat-stalls-live-merge D2).
//
//   node .aai/scripts/ride-stall.mjs record [--root <checkout>] [--source <slug>]
//
// Reads the ride's own STATE through `ride-status.mjs --json --root <root>` and
// appends one `ride_stalled` event { source, next } to <root>/docs/ai/EVENTS.jsonl
// through appendFlowEvent when the ride has a focus, a valid STATE, no parked
// question, a factory-owned next step and no recorded PR. state.mjs ends the
// stall at the ride's next STATE write.
// Exit: 0 recorded, not stalled or already open; 2 usage; 1 the ride state cannot be read.
// Node stdlib only; ride-status is spawned with an argument array.

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { appendFlowEvent } from './lib/flow-metrics.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const USAGE = 'usage: node ride-stall.mjs record [--root <checkout>] [--source <slug>]';

function usage(msg) {
  process.stderr.write(`ride-stall: ${msg}\n${USAGE}\n`);
  exit(2);
}

function parseArgs(argv) {
  if (argv[0] === '-h' || argv[0] === '--help') { process.stdout.write(`${USAGE}\n`); exit(0); }
  if (argv[0] !== 'record') usage('the only subcommand is record');
  const o = { root: '.', source: 'coordinator' };
  for (let i = 1; i < argv.length; i += 1) {
    const key = argv[i];
    const val = argv[i + 1];
    if (!['--root', '--source'].includes(key)) usage(`unknown argument "${key}"`);
    if (val === undefined || val.startsWith('--')) usage(`${key} requires a value`);
    o[key.slice(2)] = val;
    i += 1;
  }
  if (!/^[\w.-]+$/.test(o.source)) usage('--source must be a slug');
  return { ...o, root: path.resolve(o.root) };
}

function unreadable(reason) {
  process.stderr.write(`ride-stall: NOTE the ride state cannot be read (${reason}); nothing written\n`);
  exit(1);
}

function notStalled(reason) {
  process.stdout.write(`ride-stall: not stalled (${reason})\n`);
  return null;
}

// The D2 predicate over ride-status's view: null (not stalled, already printed)
// or the next step to record.
function stalledNext(view) {
  if (view.blocker?.kind === 'state_invalid') return notStalled('state_invalid');
  if (typeof view.ref_id !== 'string' || view.ref_id === '') return notStalled('no_focus');
  if (view.blocker?.kind === 'human_input') return notStalled('parked_question');
  if (view.next_decision?.actor !== 'loop') return notStalled('owner_next');
  if ((view.evidence?.pr ?? []).length > 0) return notStalled('pr_recorded');
  return view.current_action?.role ?? view.next_decision?.command ?? 'unknown';
}

function main(argv) {
  const { root, source } = parseArgs(argv);
  if (!fs.existsSync(path.join(root, 'docs', 'ai', 'STATE.yaml'))) unreadable('docs/ai/STATE.yaml is missing');
  const r = spawnSync(process.execPath, [path.join(HERE, 'ride-status.mjs'), '--json', '--root', root],
    { encoding: 'utf8', timeout: 60000, maxBuffer: 16 * 1024 * 1024 });
  let view;
  try { view = JSON.parse(r.stdout); } catch { unreadable(`ride-status gave no JSON, exit ${r.status ?? 'none'}`); }
  if (view === null || typeof view !== 'object') unreadable('ride-status gave no object');
  const next = stalledNext(view);
  if (next === null) exit(0);
  const written = appendFlowEvent(path.join(root, 'docs', 'ai', 'EVENTS.jsonl'), 'ride_stalled', view.ref_id, { source, next });
  process.stdout.write(written
    ? `ride-stall: recorded for ${view.ref_id} (next: ${next})\n`
    : `ride-stall: already open for ${view.ref_id}\n`);
  exit(0);
}

runMain(() => main(process.argv.slice(2)));

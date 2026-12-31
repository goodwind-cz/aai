#!/usr/bin/env node
// ride-sweep - remove the container objects one ride's test runs left behind
// (spec: docs/specs/SPEC-0375-spec-ride-cleanup-labelled-resources.md).
//
//   node .aai/scripts/ride-sweep.mjs --ref <ride ref> [--apply] [--json] [--origin <name>]
//
// A ride is the work item named by STATE current_focus.ref_id. Test runs that
// go through aai-run-tests.sh label what they create with aai.ride=<ref> (and
// aai.test.run=<run id>); this sweep removes, for ONE ref, containers,
// volumes, networks and images that carry that label, or (except images) the
// run label of a run recorded for the ref and were created at or after the
// run's start. Dry run is the default; --apply removes.
//
// WHY IT IS STRICT. On 2026-11-19 a mutation of an earlier cleanup lost its
// only label filter and, run against the owner's real daemon, removed every
// container, volume and network on it. So no single check here may be the
// only thing standing between a foreign object and removal: the listing is
// filtered by label, and every listed object is inspected by id and removed
// only on an exact label match; the ref is validated at the CLI and again in
// the listing function; a test context refuses any CLI that is not the AAI
// test stub.
//
// Single-object verbs only (rm <id> without -f, network rm <id>, volume rm <name>,
// image rm <id>). This file never deletes a directory: a temp root whose
// marker (.aai-test-run, line 2 "ride=<ref>") names the ref is removed only by
// the pinned lib/test-residue.sh function aai_residue_tmp_cleanup, which this
// file runs in a child sh with its arguments passed as argv.
//
// Exit codes: 0 done / dry run / no-op; 2 refused (usage, ref, empty filter
// value) with nothing called; 3 refused (test context without the stub CLI)
// with nothing called; 4 refused (over the cap) with nothing deleted.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';

const SWEEP_CAP = 50;
const STUB_SENTINEL = 'AAI-RESIDUE-STUB-SENTINEL-v1';
const KINDS = ['container', 'network', 'volume', 'image'];
const YAML_WORDS = ['null', 'true', 'false', 'yes', 'off'];

const LIST_ARGS = {
  container: ['ps', '-a', '-q', '--no-trunc'],
  network: ['network', 'ls', '-q', '--no-trunc'],
  volume: ['volume', 'ls', '-q'],
  image: ['image', 'ls', '-q', '--no-trunc'],
};
const INSPECT_ARGS = {
  container: ['container', 'inspect', '--format', '{{json .Config.Labels}}{{"\\t"}}{{.Created}}{{"\\t"}}{{.State.Running}}'],
  network: ['network', 'inspect', '--format', '{{json .Labels}}{{"\\t"}}{{.Created}}{{"\\t"}}'],
  volume: ['volume', 'inspect', '--format', '{{json .Labels}}{{"\\t"}}{{.CreatedAt}}{{"\\t"}}'],
  image: ['image', 'inspect', '--format', '{{json .Config.Labels}}{{"\\t"}}{{.Created}}{{"\\t"}}{{.Size}}'],
};
const RM_ARGS = {
  container: ['rm'],  // never -f: the daemon itself refuses a container that started running after the inspection
  network: ['network', 'rm'],
  volume: ['volume', 'rm'],
  image: ['image', 'rm'],
};
const ID_SHAPE = {
  container: /^[0-9a-f]{64}$/,
  network: /^[0-9a-f]{64}$/,
  image: /^sha256:[0-9a-f]{64}$/,
  volume: /^[A-Za-z0-9][A-Za-z0-9_.-]*$/,
};
const RUN_ID_SHAPE = /^aai-[0-9]{10}-[0-9]{1,10}-[0-9a-f]{8}$/;
const ROOT_NAME = /^aai-tr-[0-9a-f]{8}$/;
const MARKER_LINE1 = /^(aai-[0-9]{10}-([0-9]{1,10})-[0-9a-f]{8}) ([0-9]+)$/;
const RESIDUE_LIB = path.join(path.dirname(fileURLToPath(import.meta.url)), 'lib', 'test-residue.sh');
// Runs in a child sh; every value arrives as argv, never inside this text.
const CLEANUP_SCRIPT = '. "$1" && shift && aai_residue_tmp_cleanup "$@"';

class Refused extends Error {
  constructor(reason, code) {
    super(reason);
    this.refused = true;
    this.code = code;
  }
}

export function rideRefValid(ref) {
  if (typeof ref !== 'string') return false;
  if (YAML_WORDS.includes(ref)) return false;
  if (/^[A-Z]+-[0-9]+$/.test(ref)) return true;
  return /^(?=[a-z0-9-]{3,53}$)[a-z0-9]+(?:-[a-z0-9]+)*$/.test(ref);
}

export function labelValueOk(value) {
  return typeof value === 'string' && /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(value);
}

function inTestContext(env = process.env) {
  const v = env.AAI_RESIDUE_IN_TEST;
  return v !== undefined && v !== '' && v !== '0';
}

function resolveCli(env = process.env) {
  const name = env.AAI_RESIDUE_DOCKER || 'docker';
  if (name.includes('/')) return fs.existsSync(name) ? name : null;
  for (const dir of (env.PATH || '').split(path.delimiter)) {
    if (!dir) continue;
    const p = path.join(dir, name);
    try {
      if (fs.statSync(p).isFile()) return p;
    } catch { /* not here */ }
  }
  return null;
}

export function stubGuard(cli) {
  if (!cli) return false;
  try {
    if (!fs.statSync(cli).isFile()) return false;
    const head = fs.readFileSync(cli, 'utf8').split('\n').slice(0, 5);
    return head.some((l) => l.includes(STUB_SENTINEL));
  } catch {
    return false;
  }
}

function runCli(cli, args) {
  const r = spawnSync(cli, args, { encoding: 'utf8' });
  if (r.error || r.status !== 0) return null;
  return r.stdout;
}

// listIds(kind, key, value) -> ids the CLI lists for label key=value, [] when
// the CLI does not answer. Refuses (throws) before any call on a bad value.
export function listIds(kind, key, value) {
  if (!labelValueOk(value)) {
    throw new Refused('label filter value is empty or malformed - nothing listed', 2);
  }
  const args = LIST_ARGS[kind].slice();
  const filter = 'label=' + key + '=' + value;
  args.push('--filter', filter);
  const cli = resolveCli();
  if (!cli) return [];
  const out = runCli(cli, args);
  if (out === null) return null;
  return out.split('\n').map((s) => s.trim()).filter((s) => s !== '');
}

export function parseCreated(text) {
  const m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(\.\d+)?(Z|[+-]\d\d:\d\d)$/.exec(text || '');
  if (!m) return null;
  let t = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]) / 1000;
  if (!Number.isFinite(t)) return null;
  if (m[7]) t += Number('0' + m[7]);
  if (m[8] !== 'Z') {
    const sign = m[8][0] === '-' ? -1 : 1;
    t -= sign * (Number(m[8].slice(1, 3)) * 3600 + Number(m[8].slice(4, 6)) * 60);
  }
  return t;
}

// ownedBy(labels, created, ref, runs) -> reason string when owned, else null.
// runs: [{ run, start }] recorded for this ref (empty for images).
export function ownedBy(labels, created, ref, runs) {
  if (!labels || typeof labels !== 'object') return null;
  if (Object.prototype.hasOwnProperty.call(labels, 'aai.ride') && labels['aai.ride'] === ref) {
    return 'aai.ride label';
  }
  const label = Object.prototype.hasOwnProperty.call(labels, 'aai.test.run') ? labels['aai.test.run'] : null;
  if (label === null) return null;
  const run = runs.find((r) => r.run === label);
  if (!run) return null;
  const createdEpoch = parseCreated(created);
  if (createdEpoch !== null && createdEpoch >= run.start) return 'run label ' + run.run;
  return null;
}

function skipReason(labels, created, runs) {
  const label = labels && Object.prototype.hasOwnProperty.call(labels, 'aai.test.run') ? labels['aai.test.run'] : null;
  if (label !== null && runs.some((r) => r.run === label)) {
    return parseCreated(created) === null ? 'creation time unreadable' : 'created before the run started';
  }
  return 'not labelled for this ride';
}

function inspectObject(cli, kind, id) {
  const out = runCli(cli, INSPECT_ARGS[kind].concat([id]));
  if (out === null) return { error: 'inspection failed' };
  const body = out.endsWith('\n') ? out.slice(0, -1) : out;
  if (body.includes('\n')) return { error: 'inspection returned more than one line' };
  const parts = body.split('\t');
  if (parts.length !== 3) return { error: 'inspection output not understood' };
  let labels;
  try {
    labels = JSON.parse(parts[0]);
  } catch {
    return { error: 'labels unparseable' };
  }
  if (labels === null) labels = {};
  if (typeof labels !== 'object' || Array.isArray(labels)) return { error: 'labels unparseable' };
  const size = kind === 'container' ? null : /^[0-9]+$/.test(parts[2]) ? Number(parts[2]) : null;
  // A container's third field is its running state; only exactly true or false is understood.
  const running = kind === 'container' ? (parts[2] === 'true' ? true : parts[2] === 'false' ? false : undefined) : false;
  return { labels, created: parts[1], size, running };
}

function ledgerPath(env = process.env) {
  if (inTestContext(env)) {
    return env.AAI_RESIDUE_SANDBOX ? path.join(env.AAI_RESIDUE_SANDBOX, 'aai-ride', 'runs.jsonl') : null;
  }
  const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
  const r = spawnSync('git', ['-C', root, 'rev-parse', '--git-common-dir'], { encoding: 'utf8' });
  if (r.error || r.status !== 0) return null;
  return path.join(path.resolve(root, r.stdout.trim()), 'aai-ride', 'runs.jsonl');
}

function readRuns(ref) {
  const file = ledgerPath();
  const runs = new Map();
  const bases = new Set();
  let ignored = 0;
  if (!file || !fs.existsSync(file)) return { runs: [], ignored, bases };
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    if (line.trim() === '') continue;
    let rec;
    try {
      rec = JSON.parse(line);
    } catch {
      ignored += 1;
      continue;
    }
    if (!rec || typeof rec !== 'object' || rec.ride !== ref) continue;
    if (typeof rec.root === 'string' && path.isAbsolute(rec.root) && path.dirname(rec.root) !== rec.root) {
      bases.add(path.dirname(rec.root));
    }
    if (rec.run === null && rec.start === null) continue;
    if (typeof rec.run !== 'string' || !RUN_ID_SHAPE.test(rec.run) || !Number.isInteger(rec.start) || rec.start < 0) {
      ignored += 1;
      continue;
    }
    const prev = runs.get(rec.run);
    if (!prev || rec.start > prev.start) runs.set(rec.run, { run: rec.run, start: rec.start });
  }
  return { runs: [...runs.values()], ignored, bases };
}

function pidAlive(pid) {
  if (!Number.isInteger(pid) || pid <= 0) return true;
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    return !(e && e.code === 'ESRCH');
  }
}

function realDir(p) {
  try {
    if (fs.lstatSync(p).isSymbolicLink()) return null;
    const real = fs.realpathSync(p);
    return fs.statSync(real).isDirectory() ? real : null;
  } catch {
    return null;
  }
}

// Bytes of a temp root: the sum of lstat sizes of everything below it that is
// not a directory (never following a symlink).
function treeBytes(dir, budget = { left: 200000 }) {
  let total = 0;
  let names = [];
  try {
    names = fs.readdirSync(dir);
  } catch {
    return 0;
  }
  for (const n of names) {
    if (budget.left-- <= 0) break;
    let st;
    try {
      st = fs.lstatSync(path.join(dir, n));
    } catch {
      continue;
    }
    total += st.isDirectory() ? treeBytes(path.join(dir, n), budget) : st.size;
  }
  return total;
}

function tempRootBases(ledgerBases) {
  const bases = new Set();
  if (inTestContext()) {
    const sb = process.env.AAI_RESIDUE_SANDBOX;
    const real = sb ? realDir(sb) : null;
    if (real) bases.add(real);
    return [...bases];
  }
  const tmp = realDir(os.tmpdir());
  if (tmp) bases.add(tmp);
  for (const b of ledgerBases) {
    const real = realDir(b);
    if (real) bases.add(real);
  }
  return [...bases];
}

// classifyRoots(ref, bases) -> { attributed: [{ base, root, name, owner, pid, start }], unattributed: [name], kept: [{ root, why }] }
// Marker checks, in this order: symlink, ride line, owner line, live owner.
function classifyRoots(ref, bases) {
  const attributed = [];
  const unattributed = [];
  const kept = [];
  for (const base of bases) {
    let names = [];
    try {
      names = fs.readdirSync(base).filter((n) => ROOT_NAME.test(n)).sort();
    } catch {
      continue;
    }
    for (const name of names) {
      const root = path.join(base, name);
      let st;
      try {
        st = fs.lstatSync(root);
      } catch {
        continue;
      }
      if (st.isSymbolicLink()) {
        kept.push({ root, why: 'it is a symlink' });
        continue;
      }
      if (!st.isDirectory()) continue;
      let lines = null;
      try {
        const mark = path.join(root, '.aai-test-run');
        if (fs.lstatSync(mark).isFile()) lines = fs.readFileSync(mark, 'utf8').split('\n');
      } catch { /* no marker */ }
      const rideLine = lines ? lines[1] : undefined;
      if (rideLine !== 'ride=' + ref) {
        if (!(typeof rideLine === 'string' && /^ride=./.test(rideLine))) unattributed.push(name);
        continue;
      }
      const m = MARKER_LINE1.exec(lines[0]);
      if (!m) {
        unattributed.push(name);
        continue;
      }
      const ownerPid = Number(m[2]);
      if (pidAlive(ownerPid)) {
        kept.push({ root, why: 'the run that made it may still be running' });
        attributed.push({ base, root, name, owner: m[1], start: m[3], alive: true });
        continue;
      }
      attributed.push({ base, root, name, owner: m[1], start: m[3], alive: false });
    }
  }
  return { attributed, unattributed, kept };
}

// removeRoot(entry, apply) -> { state: 'deleted' | 'would_delete' | 'kept' | 'failed', why, bytes }
function removeRoot(entry, apply) {
  const bytes = treeBytes(entry.root);
  const env = { ...process.env, AAI_RESIDUE_DRY_RUN: apply ? '0' : '1' };
  const r = spawnSync('sh', ['-c', CLEANUP_SCRIPT, 'sh', RESIDUE_LIB, entry.owner, entry.start, entry.base, entry.root], {
    encoding: 'utf8', env,
  });
  const text = (r.stderr || '').split('\n').filter((l) => l.startsWith('AAI-RESIDUE: ')).map((l) => l.slice(13));
  if (!apply) {
    if (text.some((l) => l.startsWith('would delete temp root '))) return { state: 'would_delete', bytes };
  } else {
    let gone = false;
    try {
      fs.lstatSync(entry.root);
    } catch {
      gone = true;
    }
    let sibling = null;
    try {
      const n = fs.readdirSync(entry.base).find((x) => x.startsWith(entry.name + '.removing.'));
      if (n) sibling = path.join(entry.base, n);
    } catch { /* base unreadable: no sibling seen */ }
    const lib = text.find((l) => /^(kept|FAILED) /.test(l));
    if (gone && !sibling && !lib) return { state: 'deleted', bytes };
    if (gone || (lib && lib.startsWith('FAILED'))) {
      const m = lib ? /\((.*)\)$/.exec(lib) : null;
      const reason = lib ? (m ? m[1] : lib.replace(/^kept \S+ - /, '')) : 'a moved-aside remainder is left';
      return { state: 'failed', bytes: 0, detail: 'left at ' + (sibling || entry.root) + ': ' + reason };
    }
  }
  const kept = text.find((l) => /^kept /.test(l));
  const why = kept ? kept.replace(/^kept (temp root )?\S+ - /, '') : 'the library kept it';
  return { state: 'kept', why, bytes: 0 };
}

function shAvailable() {
  const r = spawnSync('sh', ['-c', 'exit 0']);
  return !r.error && r.status === 0 && fs.existsSync(RESIDUE_LIB);
}

function parseArgs(argv) {
  const opts = { ref: null, refGiven: false, apply: false, json: false };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--ref') {
      opts.refGiven = true;
      opts.ref = i + 1 < argv.length ? argv[i + 1] : null;
      if (opts.ref !== null && opts.ref.startsWith('--')) {
        throw new Refused('--ref needs a ride ref, not a flag (usage: ride-sweep.mjs --ref <ride ref> [--apply] [--json] [--origin <name>])', 2);
      }
      i += 1;
    } else if (a === '--apply') {
      opts.apply = true;
    } else if (a === '--json') {
      opts.json = true;
    } else if (a === '--origin') {
      if (i + 1 >= argv.length || argv[i + 1].startsWith('--')) {
        throw new Refused('--origin needs a name, not a flag (usage: ride-sweep.mjs --ref <ride ref> [--apply] [--json] [--origin <name>])', 2);
      }
      i += 1;
    } else {
      throw new Refused('unknown argument ' + JSON.stringify(a), 2);
    }
  }
  return opts;
}

function sweep(argv) {
  const opts = parseArgs(argv);
  const apply = argv.includes('--apply');
  const ref = opts.ref;
  if (!opts.refGiven || !rideRefValid(ref)) {
    throw new Refused('ride ref missing or malformed', 2);
  }
  const out = [];
  const notes = [];
  const listFailed = [];
  const emit = (line) => out.push(line);
  const items = [];
  const counts = { deleted: 0, skipped: 0, failed: 0, reclaimed: 0 };

  let cli = null;
  if (inTestContext()) {
    cli = resolveCli();
    if (!stubGuard(cli)) {
      throw new Refused('test context: the container CLI is not the AAI test stub', 3);
    }
  } else {
    cli = resolveCli();
    if (!cli) notes.push('no container CLI found - Docker objects not considered');
  }

  const ledger = readRuns(ref);
  if (ledger.ignored > 0) notes.push(ledger.ignored + ' ledger line(s) ignored');
  const roots = classifyRoots(ref, tempRootBases(ledger.bases));
  if (roots.attributed.length > SWEEP_CAP) {
    throw new Refused(roots.attributed.length + ' temp roots exceed the cap of ' + SWEEP_CAP + ' - nothing deleted', 4);
  }

  if (cli) {
    const runs = ledger.runs;
    const wanted = new Map();
    let answered = false;
    const collect = (kind, key, value) => {
      const ids = listIds(kind, key, value);
      if (ids === null) {
        // A listing the CLI did not answer is not an empty listing: name it.
        listFailed.push(kind + ' ' + key + '=' + value);
        return;
      }
      answered = true;
      for (const id of ids) wanted.set(kind + ' ' + id, { kind, id });
    };
    for (const kind of KINDS) collect(kind, 'aai.ride', ref);
    for (const r of runs) {
      for (const kind of KINDS) {
        if (kind !== 'image') collect(kind, 'aai.test.run', r.run);
      }
    }
    const candidates = [];
    for (const c of wanted.values()) {
      if (ID_SHAPE[c.kind].test(c.id)) {
        candidates.push(c);
      } else {
        counts.skipped += 1;
        items.push({ kind: c.kind, id: c.id, action: 'skipped', why: 'not an id of its kind' });
        emit('skipped ' + c.kind + ' ' + c.id + ' - not an id of its kind');
      }
    }
    if (candidates.length > SWEEP_CAP) {
      throw new Refused(candidates.length + ' candidate objects exceed the cap of ' + SWEEP_CAP + ' - nothing deleted', 4);
    }
    for (const kind of KINDS) {
      for (const c of candidates.filter((x) => x.kind === kind)) {
        const info = inspectObject(cli, kind, c.id);
        if (info.error) {
          counts.skipped += 1;
          items.push({ kind, id: c.id, action: 'skipped', why: info.error });
          emit('skipped ' + kind + ' ' + c.id + ' - ' + info.error);
          continue;
        }
        const why = ownedBy(info.labels, info.created, ref, kind === 'image' ? [] : runs);
        if (!why) {
          const reason = skipReason(info.labels, info.created, kind === 'image' ? [] : runs);
          counts.skipped += 1;
          items.push({ kind, id: c.id, action: 'skipped', why: reason });
          emit('skipped ' + kind + ' ' + c.id + ' - ' + reason);
          continue;
        }
        if (kind === 'container' && info.running !== false) {
          const reason = info.running === true ? 'running' : 'running state unreadable';
          counts.skipped += 1;
          items.push({ kind, id: c.id, action: 'skipped', why: reason });
          emit('skipped ' + kind + ' ' + c.id + ' - ' + reason);
          continue;
        }
        const size = kind === 'image' && info.size !== null ? info.size : null;
        const sizeText = size === null ? 'size unknown' : size + ' B';
        if (!apply) {
          counts.deleted += 1;
          counts.reclaimed += size || 0;
          items.push({ kind, id: c.id, action: 'would_delete', why, size });
          emit('would delete ' + kind + ' ' + c.id + ' (' + why + ', ' + sizeText + ')');
          continue;
        }
        const res = runCli(cli, RM_ARGS[kind].concat([c.id]));
        if (res === null) {
          counts.failed += 1;
          items.push({ kind, id: c.id, action: 'failed', why });
          emit('FAILED to delete ' + kind + ' ' + c.id);
        } else {
          counts.deleted += 1;
          counts.reclaimed += size || 0;
          items.push({ kind, id: c.id, action: 'deleted', why, size });
          emit('deleted ' + kind + ' ' + c.id + ' (' + why + ')');
        }
      }
    }
    if (listFailed.length > 0) {
      notes.push('listing failed for ' + listFailed.length + ' filter(s) (' + listFailed.slice(0, 4).join(', ') + '); those objects were not swept - check that the container daemon answers');
    }
    if (answered) {
      notes.push('build cache cannot be attributed to a ride by label and is not removed; inspect it with docker builder du');
    }
  }

  let keptRoots = 0;
  for (const k of roots.kept) {
    keptRoots += 1;
    items.push({ kind: 'temp_root', id: k.root, action: 'kept', why: k.why });
    emit('kept temp root ' + k.root + ' - ' + k.why);
  }
  const removable = roots.attributed.filter((e) => !e.alive);
  if (removable.length > 0 && !shAvailable()) {
    notes.push('no sh or no lib/test-residue.sh found - temp roots not touched');
  } else {
    for (const e of removable) {
      const res = removeRoot(e, apply);
      if (res.state === 'deleted' || res.state === 'would_delete') {
        counts.deleted += 1;
        counts.reclaimed += res.bytes;
        const verb = res.state === 'deleted' ? 'deleted' : 'would delete';
        items.push({ kind: 'temp_root', id: e.root, action: res.state, why: 'marker names the ride', size: res.bytes });
        emit(verb + ' temp root ' + e.root + ' (' + res.bytes + ' B)');
      } else if (res.state === 'failed') {
        counts.failed += 1;
        items.push({ kind: 'temp_root', id: e.root, action: 'failed', why: res.detail || 'marker names the ride' });
        emit('FAILED to delete temp root ' + e.root + (res.detail ? ' (' + res.detail + ')' : ''));
      } else {
        keptRoots += 1;
        items.push({ kind: 'temp_root', id: e.root, action: 'kept', why: res.why });
        emit('kept temp root ' + e.root + ' - ' + res.why);
      }
    }
  }
  if (roots.unattributed.length > 0) {
    notes.push(roots.unattributed.length + ' unattributed temp root(s) kept: ' + roots.unattributed.slice(0, 5).join(', '));
  }
  const summary = apply
    ? 'ride-sweep ' + ref + ': deleted ' + counts.deleted + ', skipped ' + counts.skipped + ', failed ' + counts.failed +
      ', kept ' + keptRoots + ' temp root(s), reclaimed ' + counts.reclaimed + ' B'
    : 'ride-sweep ' + ref + ' (dry run): would delete ' + counts.deleted + ', skipped ' + counts.skipped +
      ', kept ' + keptRoots + ' temp root(s), would reclaim ' + counts.reclaimed + ' B';
  if (opts.json) {
    process.stdout.write(JSON.stringify({
      ref, apply, deleted: counts.deleted, skipped: counts.skipped, failed: counts.failed,
      kept_roots: keptRoots, unattributed_roots: roots.unattributed.length, reclaimed_bytes: counts.reclaimed, list_failed: listFailed.length, items,
    }) + '\n');
    for (const n of notes) process.stderr.write('NOTE - ' + n + '\n');
  } else {
    for (const l of out) process.stdout.write(l + '\n');
    for (const n of notes) process.stdout.write('NOTE - ' + n + '\n');
    process.stdout.write(summary + '\n');
  }
  return 0;
}

function main() {
  let code;
  try {
    code = sweep(process.argv.slice(2));
  } catch (e) {
    if (!e || !e.refused) throw e;
    process.stderr.write('REFUSED - ' + e.message + '\n');
    code = e.code;
  }
  exit(code);
}

const realOrResolve = (p) => {
  try {
    return fs.realpathSync(p);
  } catch {
    return path.resolve(p);
  }
};
const isMain = process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url));
if (isMain) runMain(main);

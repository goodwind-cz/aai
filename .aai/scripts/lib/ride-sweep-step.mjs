// ride-sweep step of the /aai-merge engine (spec: spec-ride-cleanup-labelled-resources, D8).
// One child per merged ride ref runs ride-sweep.mjs with --apply; a refusal retains the step and
// never stops the run. This file spawns the sweep and reads its JSON; it deletes nothing itself.
import path from 'node:path';
import { spawnSync } from 'node:child_process';

// The child's REFUSED line is relayed without its leading word: the engine's own REFUSE lines are a protocol
// that callers grep for, and a retained step must not look like one.
const refusalDetail = (ref, r) => {
  const line = String(r.stderr || '').split('\n').find((l) => l.startsWith('REFUSED')) || '';
  const why = line.replace(/^REFUSED\s*-?\s*/, '');
  return `ride_sweep_refused ${ref} exit ${r.status === null ? 'signal' : r.status}${why ? ` (${why})` : ''}`;
};

export function rideSweepTargets(refs) {
  return [...refs].sort().map((ref) => `ride-sweep --ref ${ref}`);
}

// One child for one ref: { status: 'ok', j } with the child's JSON, or { status: 'retained', detail }.
function sweepOne(SWEEP, ref, origin) {
  const args = [SWEEP, '--ref', ref, '--apply', '--json', '--origin', origin];
  const r = spawnSync(process.execPath, args, { encoding: 'utf8' });
  if (r.status !== 0) return { status: 'retained', detail: refusalDetail(ref, r) };
  let j;
  try { j = JSON.parse(r.stdout); } catch { j = null; }
  if (!j) return { status: 'retained', detail: `ride_sweep_unreadable ${ref}` };
  return { status: 'ok', j };
}

export function rideSweepStep({ refs, origin, worktreeKept, scriptDir }) {
  const list = [...refs].sort();
  if (list.length === 0) return { status: 'noop', detail: 'no_ride_ref' };
  if (worktreeKept) return { status: 'retained', detail: 'kept_with_worktree' };
  const SWEEP = path.join(scriptDir, 'ride-sweep.mjs');
  const parts = [];
  let deleted = 0;
  let retained = false;
  for (const ref of list) {
    const res = sweepOne(SWEEP, ref, origin);
    if (res.status !== 'ok') {
      if (res.status === 'retained') retained = true;
      parts.push(res.detail);
      continue;
    }
    const j = res.j;
    deleted += j.deleted;
    const lf = Number.isInteger(j.list_failed) && j.list_failed > 0 ? `, listing failed ${j.list_failed}` : '';
    if (lf) retained = true;  // a listing the CLI did not answer left that ride's objects in place
    parts.push(`${ref}: deleted ${j.deleted}, skipped ${j.skipped}, failed ${j.failed}, reclaimed ${j.reclaimed_bytes} B${lf}`);
  }
  return { status: retained ? 'retained' : deleted > 0 ? 'done' : 'noop', detail: parts.join('; ') };
}

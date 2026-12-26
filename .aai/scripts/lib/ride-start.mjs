// ride-start.mjs — which files were already dirty when a ride started, and which
// dirty files a push may leave where they are (spec-inherited-workspace-files).
//
// THE RECORD. `<git dir>/aai/ride-start/<ref>.json`, one per ride and worktree,
// beside the branch pin and the session lock: git never lists or stages a file
// there. orchestration-dispatch.mjs --confirm writes it when it dispatches
// Planning for a ride, before that role runs. It is written once and never
// replaced, and it is not written once the ride can be seen to have started.
//
// WHAT IS COMPARED. For each dirty path the fingerprint of the record against
// the fingerprint of the file now: file (executable bit and sha256 of the
// bytes), symlink (sha256 of its target) or absent. nothing-left-behind.mjs lists
// a path without blocking only when the two are equal and none of the conditions
// in whyBlocks() holds. The record cannot say WHO made a file dirty: a change the
// ride made before its record, without a commit, spec, run or tick to show for
// it, reads as one that was there before.
//
// Node stdlib only.

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { claimExclusive, loadOrDegrade } from './runtime-file.mjs';
import { extractDocPathReferences, isSourceRefFile, SHARED_GENERATED_PAGES } from './docs-model.mjs';
import { readReviewScope, scopePathProblem, scopeTextProblem } from './review-scope.mjs';
import { splitLines } from './state-core.mjs';
import { readScalar, unquoteScalar } from './state-engine.mjs';

const SCHEMA = 1;
const CHUNK = 1024 * 1024;

function git(root, args) {
  const r = spawnSync('git', ['--no-optional-locks', ...args], { cwd: root, encoding: 'buffer', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 512 * CHUNK });
  if (r.error || r.status !== 0) {
    return { ok: false, out: null, error: (r.stderr?.toString() || r.error?.message || '').trim() || `exit ${r.status}` };
  }
  return { ok: true, out: r.stdout, error: null };
}

const nulFields = (buffer) => buffer.toString('latin1').split('\0').filter(Boolean).map((s) => Buffer.from(s, 'latin1'));

// Every dirty path, read NUL-separated. `line` is the text the gate prints;
// `exact` is false when the name is not valid UTF-8, so no path string names it.
export function dirtyEntries(root) {
  const r = git(root, ['status', '--porcelain', '-z', '--untracked-files=all']);
  if (!r.ok) return { error: r.error, entries: [] };
  const fields = nulFields(r.out);
  const entries = [];
  for (let i = 0; i < fields.length; i += 1) {
    const xy = fields[i].subarray(0, 2).toString();
    const name = fields[i].subarray(3);
    const rel = name.toString();
    const from = /[RC]/.test(xy) ? `${shown(fields[i += 1].toString())} -> ` : '';
    entries.push({ xy, path: rel, exact: Buffer.from(rel).equals(name), line: `${xy} ${from}${shown(rel)}` });
  }
  return { error: null, entries };
}

const shown = (rel) => (/\p{Cc}/u.test(rel) ? JSON.stringify(rel) : rel);

// null: a directory, a special file or anything that cannot be read.
export function fingerprint(root, rel) {
  const file = path.join(root, rel);
  try {
    const st = fs.lstatSync(file);
    if (st.isSymbolicLink()) return `symlink:${crypto.createHash('sha256').update(fs.readlinkSync(file, 'buffer')).digest('hex')}`;
    if (!st.isFile()) return null;
    return `file:${st.mode & 0o100 ? 'x' : '-'}:${hashFile(file)}`;
  } catch (e) {
    return e.code === 'ENOENT' ? 'absent' : null;
  }
}

function hashFile(file) {
  const hash = crypto.createHash('sha256');
  const buffer = Buffer.allocUnsafe(CHUNK);
  const fd = fs.openSync(file, 'r');
  try {
    for (let n = fs.readSync(fd, buffer); n > 0; n = fs.readSync(fd, buffer)) hash.update(buffer.subarray(0, n));
  } finally {
    fs.closeSync(fd);
  }
  return hash.digest('hex');
}

// { top, file } of this checkout's record of `ref`, or { problem }.
function recordPlace(root, ref) {
  const top = git(root, ['rev-parse', '--show-toplevel']);
  const dir = git(root, ['rev-parse', '--absolute-git-dir']);
  if (!top.ok || !dir.ok) return { problem: 'this folder is not a git checkout' };
  const real = fs.realpathSync.native(top.out.toString().replace(/\r?\n$/, ''));
  if (real !== fs.realpathSync.native(root)) return { problem: 'the project folder is not the top folder of the repository' };
  return { top: real, file: path.join(dir.out.toString().replace(/\r?\n$/, ''), 'aai', 'ride-start', `${encodeURIComponent(ref)}.json`) };
}

// The commit the ride's branch is compared with: origin/<base>, else <base>, or null.
export function resolveBaseRef(root, base) {
  const candidates = base.startsWith('origin/') ? [base] : [`origin/${base}`, base];
  return { ref: candidates.find((c) => git(root, ['rev-parse', '--verify', '--quiet', `${c}^{commit}`]).ok) ?? null, candidates };
}

// STATE worktree.base_ref, or null.
export function stateBaseRef(root) {
  let text;
  try { text = fs.readFileSync(path.join(root, 'docs', 'ai', 'STATE.yaml'), 'utf8'); } catch { return null; }
  return readScalar(splitLines(text).lines, 'worktree', 'base_ref');
}

// Why the ride has visibly started already, or null.
function startedBefore(root, ref) {
  let specs = [];
  try { specs = fs.readdirSync(path.join(root, 'docs', 'specs')); } catch { /* no specs yet */ }
  const spec = specs.find((name) => name.replace(/^SPEC-(?:DRAFT|\d+)-(?:spec-)?/, '') === `${ref}.md`);
  if (spec) return `its spec docs/specs/${spec} exists`;
  const base = stateBaseRef(root) ?? 'main';
  const { ref: baseRef } = resolveBaseRef(root, base);
  const own = baseRef && git(root, ['rev-list', '--count', `${baseRef}..HEAD`]);
  if (!own || !own.ok) return `HEAD cannot be compared with the base ${base}`;
  const count = Number(own.out.toString());
  return count > 0 ? `HEAD holds ${count} commit(s) that ${baseRef} does not` : null;
}

// Writes the record once. `started` is the caller's own evidence that the ride has
// run before (a reason text) or null. -> { status: recorded | kept | none, dirty, reason }
export function recordRideStart({ root, ref, started = null }) {
  const place = recordPlace(root, ref);
  if (place.problem) return { status: 'none', dirty: 0, reason: place.problem };
  if (fs.existsSync(place.file)) return { status: 'kept', dirty: 0, reason: null };
  const { error, entries } = dirtyEntries(root);
  const reason = error ?? started ?? startedBefore(root, ref);
  if (reason) return { status: 'none', dirty: entries.length, reason };
  const files = entries.filter((e) => e.exact).map((e) => ({ path: e.path, fingerprint: fingerprint(root, e.path) }));
  const record = { schema: SCHEMA, ref, checkout: place.top, recorded_at: new Date().toISOString(), files };
  const claim = claimExclusive(place.file, `${JSON.stringify(record, null, 1)}\n`);
  if (claim.status === 'error') return { status: 'none', dirty: entries.length, reason: `the record cannot be written (${claim.code})` };
  return { status: claim.status === 'held' ? 'kept' : 'recorded', dirty: entries.length, reason: null };
}

function readRideStart(root, ref) {
  const place = recordPlace(root, ref);
  if (place.problem) return place;
  const { status, data } = loadOrDegrade(place.file, { isShape: (d) => d?.schema === SCHEMA && Array.isArray(d.files) && d.files.every((f) => typeof f?.path === 'string') });
  if (status === 'absent') return { problem: 'this checkout has no record of the files that were dirty when this ride started' };
  if (status !== 'ok') return { problem: 'the record of the files that were dirty when this ride started cannot be read' };
  if (data.ref !== ref) return { problem: `the ride start record names another ride, ${data.ref}` };
  if (data.checkout !== place.top) return { problem: 'the ride start record names another checkout' };
  return { files: new Map(data.files.map((f) => [f.path, f.fingerprint])) };
}

function changedPaths(root, range) {
  const r = git(root, ['diff', '--name-only', '-z', '--no-renames', range, '--']);
  return r.ok ? nulFields(r.out).map(String) : null;
}

// Compared without regard to case and Unicode form, so a match is never missed.
const fold = (rel) => rel.replace(/\/$/, '').normalize('NFC').toLowerCase();

function covers(folded, rel) {
  for (let p = fold(rel); p !== '.'; p = path.posix.dirname(p)) if (folded.has(p)) return true;
  return false;
}

// { owns(path) } for the recorded review scope plus what the branch changed
// against its base, or { problem } when either cannot be told.
function ownPaths(root, ref, baseRef) {
  let lines;
  try { lines = splitLines(fs.readFileSync(path.join(root, 'docs', 'ai', 'STATE.yaml'), 'utf8')).lines; } catch { return { problem: 'docs/ai/STATE.yaml cannot be read' }; }
  const bound = readScalar(lines, 'code_review', 'scope_ref_id');
  if (bound !== null && unquoteScalar(bound) !== ref) return { problem: `the recorded review scope belongs to ${unquoteScalar(bound)}` };
  const scope = readReviewScope(lines);
  if (scope.entries.length === 0) return { problem: scope.problem ?? 'no review scope is recorded' };
  const unclear = scope.form === 'text' ? scopeTextProblem(scope.entries.map((e) => e.value).join(' '), root) : null;
  if (unclear) return { problem: `the recorded review scope is ambiguous: ${unclear}` };
  const changed = baseRef === null ? null : changedPaths(root, `${baseRef}...HEAD`);
  if (changed === null) return { problem: 'what this branch changed against its base cannot be listed' };
  const scoped = [];
  for (const { kind, value } of scope.entries) {
    const named = kind === 'range' ? changedPaths(root, value) : [value];
    const why = named === null ? `git cannot expand the range ${value}` : kind === 'path' ? scopePathProblem(value) : null;
    if (why) return { problem: `the recorded review scope cannot be used: ${why}` };
    scoped.push(...named.map(fold));
  }
  const inScope = new Set(scoped);
  if (!changed.some((p) => covers(inScope, p))) return { problem: 'the recorded review scope covers nothing this branch changed' };
  const own = new Set([...scoped, ...changed.map(fold)]);
  return { owns: (rel) => covers(own, rel) };
}

// Files the generators of the committed documentation pages read by path: the
// documents, the pages themselves, the skill wrappers and the AAI layer that
// renders them. docs/ai/ as a whole, because AAI writes there (roadmap, events)
// between the intake and the ride start record.
const PAGE_INPUT_FOLDERS = ['docs/ai/', '.aai/', '.claude/skills/'];
const PAGES = new Set([...SHARED_GENERATED_PAGES].map(fold));

export function isPageInput(rel) {
  const p = fold(rel);
  return PAGE_INPUT_FOLDERS.some((folder) => p.startsWith(folder)) || /^docs\/.*\.md$/.test(p) || PAGES.has(p);
}

// docs/INDEX.md also lists the document paths that tracked source files name.
function changesSourceRefs(root, { xy, path: rel }) {
  if (xy === '??' || !isSourceRefFile(rel)) return false;
  const committed = git(root, ['show', `HEAD:${rel}`]);
  if (!committed.ok) return true;
  let now = '';
  try { now = fs.readFileSync(path.join(root, rel), 'utf8'); } catch (e) { if (e.code !== 'ENOENT') return true; }
  const refs = (text) => [...new Set(extractDocPathReferences(text))].sort().join('\n');
  return refs(committed.out.toString()) !== refs(now);
}

function whyBlocks(root, entry, start, own) {
  if (!/^(?:\?\?| [MTD])$/.test(entry.xy)) return 'it is staged, renamed or in conflict';
  const now = entry.exact ? fingerprint(root, entry.path) : null;
  if (now === null) return 'it cannot be read or classified';
  if (now !== start.files.get(entry.path)) return start.files.has(entry.path) ? 'it changed since the work started' : 'it was not dirty when the work started';
  if (own.owns(entry.path)) return 'it belongs to this pull request';
  if (isPageInput(entry.path) || changesSourceRefs(root, entry)) return 'AAI or its generated documentation pages use it';
  return null;
}

// Splits the dirty paths of a push: `inherited` is listed, `left` blocks.
// `note` says why nothing could be told apart; then every path blocks.
export function splitDirty({ root, ref, baseRef, entries }) {
  if (entries.length === 0) return { left: [], inherited: [], note: null };
  const start = readRideStart(root, ref);
  const own = start.problem ? {} : ownPaths(root, ref, baseRef);
  const note = start.problem ?? own.problem ?? null;
  const judged = entries.map((e) => ({ ...e, reason: note ?? whyBlocks(root, e, start, own) }));
  return { left: judged.filter((e) => e.reason !== null), inherited: judged.filter((e) => e.reason === null), note };
}

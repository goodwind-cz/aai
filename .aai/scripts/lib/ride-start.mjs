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
// in whyBlocks() holds, and no path when a symlink could carry one into a
// generated page (linkProblem). The record cannot say WHO made a file dirty: a change the
// ride made before its record, without a commit, spec, run or tick to show for
// it, reads as one that was there before. Nor is every way found in which a listed
// file can influence what is committed, for example through a script or a setting.
//
// Node stdlib only.

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { claimExclusive, loadOrDegrade } from './runtime-file.mjs';
import { extractDocPathReferences, isSourceRefFile, SHARED_GENERATED_PAGES, SOURCE_REF_EXCLUDED_SEGMENTS, SOURCE_REF_ROOTS, walk } from './docs-model.mjs';
import { readInlineScope, readReviewScope, scopePathProblem, scopeTextProblem } from './review-scope.mjs';
import { splitLines } from './state-core.mjs';
import { readScalar, unquoteScalar } from './state-engine.mjs';

const SCHEMA = 1;
const CHUNK = 1024 * 1024;

function git(root, args) {
  const r = spawnSync('git', ['--no-optional-locks', ...args], { cwd: root, encoding: 'buffer', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 512 * CHUNK });
  if (r.error || r.status !== 0) {
    return { ok: false, status: r.status, out: null, error: (r.stderr?.toString() || r.error?.message || '').trim() || `exit ${r.status}` };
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

// The base this feature compares with: the given or recorded one, else the default
// branch of the remote as Git knows it here (origin/HEAD), else main. { ref, name }
// or { problem }. Both parts of nothing-left-behind.mjs use it.
export function rideBase(root, explicit = null) {
  const recorded = explicit ?? stateBaseRef(root);
  const head = recorded ? null : git(root, ['symbolic-ref', '--quiet', 'refs/remotes/origin/HEAD']);
  const names = recorded ? [recorded] : [...(head.ok ? [head.out.toString().trim().replace(/^refs\/remotes\//, '')] : []), 'main'];
  for (const name of names) {
    const { ref } = resolveBaseRef(root, name);
    if (ref) return { ref, name: name.replace(/^origin\//, '') };
  }
  return { problem: recorded ? `the base ${recorded} does not resolve` : 'no base is recorded, origin/HEAD names no branch that exists here, and there is no main' };
}

const readable = (read, otherwise) => { try { return read(); } catch { return otherwise; } };

const slugPattern = (slug) => `(?:(?:[A-Z]+-)+(?:DRAFT|\\d+)-)?(?:spec-)?${slug.replace(/[^\w-]/g, '\\$&')}(?![\\w-])`;

// The spec of the ride, by its file name or by the id or requirement in its
// frontmatter. A ride and its intake are named by a slug or a document number.
function specOf(root, ref) {
  const inside = (dir) => walk(path.join(root, 'docs', dir));
  const intakes = ['issues', 'requirements', 'rfc', 'releases'].flatMap(inside).map((f) => /^((?:[A-Z]+-)+\d+)-(.+)\.md$/.exec(path.basename(f)) ?? []);
  const alias = intakes.filter(([, number, slug]) => ref === number || ref === slug).flatMap(([, number, slug]) => [`${number}(?!\\w)`, slugPattern(slug)]);
  const own = new RegExp(`(?<![\\w-])(?:${[slugPattern(ref), ...alias].join('|')})`);
  const spec = inside('specs').find((file) => {
    if (own.test(path.basename(file))) return true;
    const head = readable(() => fs.readFileSync(file, 'utf8'), '').split(/^---\s*$/m, 2)[1] ?? '';
    return head.split(/\r?\n/).some((l) => /^\s*(?:id|requirement|intake):/.test(l) && own.test(l));
  });
  return spec ? path.relative(root, spec).split(path.sep).join('/') : null;
}

// Why the ride has visibly started already, or null.
function startedBefore(root, ref) {
  const spec = specOf(root, ref);
  if (spec) return `its spec ${spec} exists`;
  const { ref: baseRef, problem } = rideBase(root);
  if (problem) return `HEAD cannot be compared with its base: ${problem}`;
  const own = git(root, ['rev-list', '--count', `${baseRef}..HEAD`]);
  if (!own.ok) return `HEAD cannot be compared with ${baseRef}`;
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

// The paths a recorded scope names, ranges expanded, or { problem }.
function scopePaths(root, scope) {
  if (scope.problem) return { problem: scope.problem };
  const unclear = scope.form === 'text' ? scopeTextProblem(scope.entries.map((e) => e.value).join(' '), root) : null;
  if (unclear) return { problem: `the recorded review scope is ambiguous: ${unclear}` };
  const paths = [];
  for (const { kind, value } of scope.entries) {
    const named = kind === 'range' ? changedPaths(root, value) : [value];
    const why = named === null ? `git cannot expand the range ${value}` : kind === 'path' ? scopePathProblem(value) : null;
    if (why) return { problem: `the recorded review scope cannot be used: ${why}` };
    paths.push(...named.map(fold));
  }
  return { paths };
}

// { owns(path) } for the recorded review scopes plus what the branch changed
// against its base, or { problem } when one of them cannot be told.
function ownPaths(root, ref, baseRef) {
  let lines;
  try { lines = splitLines(fs.readFileSync(path.join(root, 'docs', 'ai', 'STATE.yaml'), 'utf8')).lines; } catch { return { problem: 'docs/ai/STATE.yaml cannot be read' }; }
  const bound = readScalar(lines, 'code_review', 'scope_ref_id');
  if (bound !== null && unquoteScalar(bound) !== ref) return { problem: `the recorded review scope belongs to ${unquoteScalar(bound)}` };
  const base = rideBase(root, baseRef);
  const branch = git(root, ['symbolic-ref', '--quiet', '--short', 'HEAD']);
  const onBase = branch.ok && branch.out.toString().trim() === base.name ? `HEAD is on the base branch ${base.name}` : null;
  const changed = base.problem || onBase ? null : changedPaths(root, `${base.ref}...HEAD`);
  if (changed === null) return { problem: `what this branch changed against its base cannot be listed: ${base.problem ?? onBase ?? `${base.ref} has no common commit with HEAD`}` };
  const recorded = readReviewScope(lines);
  if (!recorded.problem && recorded.entries.length === 0) return { problem: 'no review scope is recorded' };
  const review = scopePaths(root, recorded);
  const decided = readScalar(lines, 'worktree', 'ref_id');
  const inline = decided === null || unquoteScalar(decided) === ref ? scopePaths(root, readInlineScope(lines)) : { paths: [] };
  const problem = review.problem ?? inline.problem;
  if (problem) return { problem };
  const scoped = review.paths;
  const inScope = new Set(scoped);
  if (!changed.some((p) => covers(inScope, p))) return { problem: 'the recorded review scope covers nothing this branch changed' };
  const own = new Set([...scoped, ...inline.paths, ...changed.map(fold)]);
  return { owns: (rel) => covers(own, rel) };
}

// Files the generators of the committed documentation pages read by path: the
// documents, the pages themselves, the dashboard template, the skill wrappers and the AAI layer that
// renders them. docs/ai/ as a whole, because AAI writes there (roadmap, events)
// between the intake and the ride start record.
const PAGE_INPUT_FOLDERS = ['docs/ai/', '.aai/', '.claude/skills/'];
const PAGES = new Set([...SHARED_GENERATED_PAGES, 'docs/dashboard-template.html'].map(fold));

export function isPageInput(rel) {
  const p = fold(rel);
  return PAGE_INPUT_FOLDERS.some((folder) => p.startsWith(folder)) || /^docs\/.*\.md(?:\/|$)/s.test(p) || PAGES.has(p);
}

// Why a symlink could carry a dirty file into a generated page, or null. Links are
// not followed. One in the index counts wherever it is, also when Git checked it
// out as a plain file. On disk every link in a folder the generators read counts,
// also an ignored one, as does a folder that cannot be read.
const PAGE_FOLDERS = ['docs', '.aai', '.claude/skills'];
const SOURCE_FOLDERS = SOURCE_REF_ROOTS.filter((dir) => !dir.startsWith('.aai/'));

function linkProblem(root) {
  const r = git(root, ['ls-files', '-s', '-z']);
  if (!r.ok) return 'the tracked files cannot be searched for symbolic links';
  const committed = nulFields(r.out).map(String).find((e) => e.startsWith('120000 '));
  if (committed) return isLink(committed.slice(committed.indexOf('\t') + 1));
  const none = new Set();
  return onDisk(root, '.claude', null)
    ?? firstOf(PAGE_FOLDERS, (dir) => onDisk(root, dir, none))
    ?? firstOf(SOURCE_FOLDERS, (dir) => onDisk(root, dir, SOURCE_REF_EXCLUDED_SEGMENTS));
}

const isLink = (rel) => `${shown(rel)} is a symbolic link, and a file can reach the generated pages through one`;

function firstOf(items, find) {
  for (const item of items) {
    const found = find(item);
    if (found) return found;
  }
  return null;
}

// `skip` holds the names the generators leave out; null looks at `dir` alone.
function onDisk(root, dir, skip) {
  let st;
  try { st = fs.lstatSync(path.join(root, dir)); } catch (e) { return e.code === 'ENOENT' ? null : unsearched(dir); }
  if (st.isSymbolicLink()) return isLink(dir);
  return st.isDirectory() && skip ? linkInside(root, dir, skip) : null;
}

const unsearched = (dir) => `the folder ${shown(dir)} cannot be searched for symbolic links`;

function linkInside(root, dir, skip) {
  let entries;
  try { entries = fs.readdirSync(path.join(root, dir), { withFileTypes: true }); } catch { return unsearched(dir); }
  return firstOf(entries.filter((e) => !skip.has(e.name)), (e) => {
    const rel = `${dir}/${e.name}`;
    if (e.isSymbolicLink()) return isLink(rel);
    return e.isDirectory() ? linkInside(root, rel, skip) : null;
  });
}

// Files Git itself applies when it stages or commits, at any depth.
const GIT_FILES = new Set(['.gitattributes', '.gitignore', '.gitmodules']);

// { paths }: what Git takes from this repository by its own settings, folded: the
// folder of core.hooksPath, the files of core.attributesFile and core.excludesFile,
// and every config file it read. Each as written and as the disk resolves it.
// { problem } when Git or the disk gives no answer.
function gitSettings(root) {
  const used = [];
  for (const key of ['core.hooksPath', 'core.attributesFile', 'core.excludesFile']) {
    const r = git(root, ['config', '--type=path', '-z', '--get', key]);
    const value = r.ok ? r.out.toString().replace(/\0$/, '') : '';
    if (value) used.push([key, value]);
    // Empty turns the two file settings off. For the hook folder it names nothing usable.
    else if (r.ok ? key === 'core.hooksPath' : r.status !== 1) return { problem: `${key} cannot be resolved` };
  }
  const read = git(root, ['config', '--list', '--show-origin', '-z']);
  if (!read.ok) return { problem: 'the config files that Git reads cannot be listed' };
  // Pairs of origin and setting. Only an origin `file:` is a file.
  const origins = new Set(read.out.toString().split('\0').filter((field, i) => i % 2 === 0 && field.startsWith('file:')));
  for (const origin of origins) used.push(['a config file of Git', origin.slice('file:'.length)]);
  const top = fs.realpathSync.native(root);
  const paths = new Set();
  for (const [name, value] of used) {
    const written = path.resolve(root, value);
    let real = written;
    try { real = fs.realpathSync.native(written); } catch (e) { if (e.code !== 'ENOENT') return { problem: `${name} cannot be resolved` }; }
    for (const rel of [path.relative(root, written), path.relative(top, real)]) paths.add(fold(rel.split(path.sep).join('/')));
  }
  return { paths };
}

// An empty name is the top folder itself, which holds every file.
const gitApplies = (used, rel) => GIT_FILES.has(path.posix.basename(fold(rel))) || used.has('') || covers(used, rel);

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

function whyBlocks(root, entry, start, own, applied) {
  if (!/^(?:\?\?| [MTD])$/.test(entry.xy)) return 'it is staged, renamed or in conflict';
  const now = entry.exact ? fingerprint(root, entry.path) : null;
  if (now === null) return 'it cannot be read or classified';
  if (now !== start.files.get(entry.path)) return start.files.has(entry.path) ? 'it changed since the work started' : 'it was not dirty when the work started';
  if (own.owns(entry.path)) return 'it belongs to this pull request';
  if (isPageInput(entry.path) || changesSourceRefs(root, entry)) return 'AAI or its generated documentation pages use it';
  if (gitApplies(applied, entry.path)) return 'Git itself uses it in this repository';
  return null;
}

// Splits the dirty paths of a push: `inherited` is listed, `left` blocks.
// `baseRef` is the base the caller was given, or null. `note` says why nothing could be told apart; then every path blocks.
export function splitDirty({ root, ref, baseRef, entries }) {
  if (entries.length === 0) return { left: [], inherited: [], note: null };
  const start = readRideStart(root, ref);
  const own = start.problem ? {} : ownPaths(root, ref, baseRef);
  const settings = gitSettings(root);
  const note = start.problem ?? own.problem ?? linkProblem(root) ?? settings.problem ?? null;
  const judged = entries.map((e) => ({ ...e, reason: note ?? whyBlocks(root, e, start, own, settings.paths) }));
  return { left: judged.filter((e) => e.reason !== null), inherited: judged.filter((e) => e.reason === null), note };
}

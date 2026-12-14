// stranded-intakes.mjs — find intake documents that exist somewhere other than main
// (spec-intake-lands-on-main D7). Read-only: git reads of already-fetched refs, file reads of the
// pending markers intake-doc-submit.mjs leaves, and a pull-request list the caller supplies. It
// never fetches and never changes a ref, the index, the working tree, a marker or a remote.
//
// An intake path is a file directly in a type directory, named <PREFIX>-(DRAFT|<digits>)-<slug>.md,
// with the prefix/directory pairs of the INTAKE_COMMON.md table (intakeTypes). Its durable id is the
// slug (the allocator keeps it), so an intake is "on main" when main's tree holds an intake path
// with the same slug, whatever its number.
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { intakeTypes } from './intake-doc.mjs';
import { loadOrDegrade } from './runtime-file.mjs';

function gitRead(root, args) {
  const r = spawnSync('git', ['-C', root, ...args], { encoding: 'utf8', timeout: 30000, maxBuffer: 32 * 1024 * 1024 });
  return r.error || r.status !== 0 ? null : r.stdout;
}

// -> { id, prefix, dir } for an intake path, else null.
export function intakeShape(rel) {
  const m = /^(docs\/[a-z]+)\/([A-Z]+)-(?:DRAFT|[0-9]+)-([a-z0-9]+(?:-[a-z0-9]+)*)\.md$/.exec(String(rel || ''));
  if (!m) return null;
  const type = intakeTypes()[m[2]];
  if (!type || `docs/${type[0]}` !== m[1]) return null;
  return { id: m[3], prefix: m[2], dir: m[1] };
}

function intakeDirs() {
  return [...new Set(Object.values(intakeTypes()).map(([dir]) => `docs/${dir}`))].sort();
}

// The main ref: origin/HEAD's target, else origin/main, else the local main branch.
export function mainRef(root) {
  const head = gitRead(root, ['symbolic-ref', '-q', 'refs/remotes/origin/HEAD'])?.trim();
  for (const ref of [head, 'refs/remotes/origin/main', 'refs/heads/main']) {
    if (ref && gitRead(root, ['rev-parse', '--verify', '-q', `${ref}^{commit}`])) return ref;
  }
  return null;
}

function commonDir(root) {
  const out = gitRead(root, ['rev-parse', '--git-common-dir']);
  return out ? path.resolve(root, out.trim()) : null;
}

// Every pending marker. A damaged one (torn write, foreign edit, unreadable) is still reported, as
// an item named by its file stem, so a never-submitted intake can never silently disappear.
export function pendingMarkers(root, notes = []) {
  const common = commonDir(root);
  if (!common) return [];
  const dir = path.join(common, 'aai', 'intake-pending');
  const shown = file => (path.relative(root, file).startsWith('..') ? file : path.relative(root, file));
  let names;
  try { names = fs.readdirSync(dir).filter(name => name.endsWith('.json')).sort(); }
  catch (error) {
    if (error.code === 'ENOENT') return [];
    return [{ id: '(pending markers unreadable)', path: '', source: 'pending', where: shown(dir), reason: `marker directory unreadable (${error.code || error.message})` }];
  }
  const out = [];
  for (const name of names) {
    const file = path.join(dir, name);
    const read = loadOrDegrade(file, { isShape: m => typeof m?.id === 'string' && m.id.length > 0 });
    if (read.status === 'absent') continue;
    if (read.status !== 'ok') {
      out.push({ id: name.slice(0, -'.json'.length), path: '', source: 'pending', where: shown(file), reason: `marker unreadable (${read.status}${read.code ? ` ${read.code}` : ''})` });
      continue;
    }
    const m = read.data;
    out.push({ id: m.id, path: String(m.path ?? ''), source: 'pending', where: shown(file), reason: String(m.reason ?? '') });
  }
  return out;
}

// Recorded decisions not to bring an intake to main (docs/ai/decisions.jsonl, e.g. the
// stranded-intake-rescue records): a type "decision" line with source_path and source_branch.
// -> Map "<branch>\0<path>" -> verdict. A missing file is no decisions; an unreadable one adds a
// note (acknowledged intakes then show as stranded); a malformed line is skipped.
export function intakeDecisions(root, notes = []) {
  const out = new Map();
  let raw;
  try { raw = fs.readFileSync(path.join(root, 'docs', 'ai', 'decisions.jsonl'), 'utf8'); }
  catch (error) {
    if (error.code !== 'ENOENT') notes.push(`docs/ai/decisions.jsonl unreadable (${error.code || error.message}); recorded decisions not applied`);
    return out;
  }
  for (const line of raw.split('\n')) {
    if (!line.trim()) continue;
    let rec;
    try { rec = JSON.parse(line); } catch { continue; }
    if (!rec || rec.type !== 'decision' || typeof rec.source_path !== 'string' || typeof rec.source_branch !== 'string') continue;
    if (!rec.source_path || !rec.source_branch) continue;
    out.set(`${rec.source_branch}\0${rec.source_path}`, String(rec.verdict ?? ''));
  }
  return out;
}

// -> { main, items: [{ id, path, source, where, reason? }], acknowledged: [{ id, path, source, where, verdict }], notes: [string] }
// A branch or pull-request candidate with a matching decision record (intakeDecisions; for a pull
// request the head branch) is acknowledged, not stranded. Pending markers are never acknowledged.
// prs: null (no pull-request source), or { list: [...], truncated } from `gh pr list --json
// number,state,headRefName,url,files`, or { unavailable: '<reason>' }.
export function scanStranded({ root = process.cwd(), prs = null } = {}) {
  const notes = [];
  let dirs;
  try { dirs = intakeDirs(); }
  catch (error) {
    // No readable INTAKE_COMMON.md type table (a partial or older layer): nothing can be classified,
    // so the scan does not apply here. `inapplicable` lets docs-audit stay silent about it.
    notes.push(`intake type table unreadable (${error.code || error.message}); stranded-intake scan skipped`);
    return { main: null, items: [], acknowledged: [], notes, inapplicable: true };
  }
  const main = mainRef(root);
  if (!main) {
    notes.push('no main ref (origin/HEAD, origin/main or main); stranded-intake scan skipped');
    return { main: null, items: [], acknowledged: [], notes };
  }
  const onMain = new Set();
  for (const rel of (gitRead(root, ['ls-tree', '-r', '--name-only', main, '--', ...dirs]) || '').split('\n')) {
    const shape = intakeShape(rel);
    if (shape) onMain.add(shape.id);
  }
  const entries = [];
  const refs = (gitRead(root, ['for-each-ref', '--format=%(refname)', 'refs/remotes/origin/']) || '').split('\n').filter(Boolean);
  for (const ref of refs) {
    if (ref === main || ref === 'refs/remotes/origin/HEAD') continue;
    const added = gitRead(root, ['diff', '--name-only', '--no-renames', '--diff-filter=A', `${main}...${ref}`, '--', ...dirs]);
    if (added === null) { notes.push(`${ref} has no merge base with ${main}; skipped`); continue; }
    for (const rel of added.split('\n')) {
      const shape = intakeShape(rel);
      if (shape) entries.push({ id: shape.id, path: rel, source: 'branch', where: ref.slice('refs/remotes/origin/'.length), branch: ref.slice('refs/remotes/origin/'.length) });
    }
  }
  const reason = prs?.unavailable;
  if (reason) notes.push('pull requests not scanned: ' + reason);
  else if (prs?.list) {
    if (prs.truncated) notes.push(`pull request list reached its --limit (${prs.truncated}); older pull requests may be missing`);
    for (const pr of prs.list) {
      if (pr.state !== 'OPEN' && pr.state !== 'CLOSED') continue;
      for (const file of Array.isArray(pr.files) ? pr.files : []) {
        const shape = intakeShape(file?.path);
        if (shape) entries.push({ id: shape.id, path: file.path, source: 'pr', where: `#${pr.number} ${String(pr.state).toLowerCase()}`, url: pr.url, branch: typeof pr.headRefName === 'string' ? pr.headRefName : '' });
      }
    }
  }
  entries.push(...pendingMarkers(root, notes));
  const decisions = intakeDecisions(root, notes);
  const items = [];
  const acknowledged = [];
  for (const { branch, ...entry } of entries) {
    if (onMain.has(entry.id)) continue;
    const key = `${branch}\0${entry.path}`;
    if (branch && decisions.has(key)) acknowledged.push({ id: entry.id, path: entry.path, source: entry.source, where: entry.where, verdict: decisions.get(key) });
    else items.push(entry);
  }
  return { main, items, acknowledged, notes };
}

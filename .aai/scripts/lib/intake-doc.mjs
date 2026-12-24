// Immutable documentation-submission boundary, shared by submit, directed merge and CI.
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { parseFrontmatter } from './docs-model.mjs';
import { changedGitlinks } from './merge-outcomes.mjs';
import { committedBytes } from './git-blob.mjs';
// spec-open-work-age D5: docs/ai/EVENTS.jsonl carries the intake's one creation event; guardIntake holds
// its change to exactly that line (eventsChangeOk).
export const EVENTS_PATH = 'docs/ai/EVENTS.jsonl';
export const COMPANIONS = ['docs/INDEX.md', 'docs/INDEX.violations.md', 'docs/ai/overview.html', 'docs/ai/overview-data.json', 'docs/USER_GUIDE.md', EVENTS_PATH];
// isCreationEvent(line, id): the doc_lifecycle none -> draft event of intake <id>.
export function isCreationEvent(line, id) {
  try {
    const e = JSON.parse(line);
    return e?.event === 'doc_lifecycle' && e.ref === id && e.payload?.from === 'none' && e.payload?.to === 'draft';
  } catch { return false; }
}
// '' when the commit has no such file; an unreadable file throws, so it is never taken for an empty one.
function blob(cwd, rev, rel) {
  return committedBytes(cwd, rev, rel)?.toString('utf8') ?? '';
}
// The head EVENTS file must be the base file plus exactly one line, that line the intake's creation event.
function eventsChangeOk(cwd, base, head, id) {
  const before = blob(cwd, base, EVENTS_PATH), after = blob(cwd, head, EVENTS_PATH);
  const prefix = before === '' || before.endsWith('\n') ? before : before + '\n';
  if (!after.startsWith(prefix)) return false;
  // Exactly one non-empty LF-terminated line: no blank line, no CR, nothing after it.
  const added = after.slice(prefix.length).match(/^([^\r\n]+)\n$/);
  if (!added || !isCreationEvent(added[1], id)) return false;
  const ts = JSON.parse(added[1]).ts;
  return typeof ts === 'string' && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/.test(ts);
}
// Read the installed canonical type table rather than inventing another mapping.
let types;
export function intakeTypes() {
  if (!types) {
    const common = fs.readFileSync(new URL('../../INTAKE_COMMON.md', import.meta.url), 'utf8');
    types = Object.fromEntries([...common.matchAll(/^\| [a-z]+ \| ([a-z]+) \| docs\/([a-z]+) \| ([A-Z]+) \|$/gm)]
      .map(match => [match[3], [match[2], match[1]]]));
  }
  return types;
}
export function git(cwd, args) {
  const r = spawnSync('git', args, {
    cwd, encoding: 'utf8', timeout: 30000, maxBuffer: 32 * 1024 * 1024
  });
  if (r.error || r.status !== 0) throw new Error(`git ${args[0]} failed: command exited ${r.status ?? 'unavailable'}`);
  return r.stdout;
}
export function intakePath(rel, draft = false) {
  if (typeof rel !== 'string' || path.posix.normalize(rel) !== rel || rel.includes('\\')) throw new Error('intake path must be a canonical repository-relative path');
  const m = rel.match(/^docs\/([a-z]+)\/([A-Z]+)-(DRAFT|[0-9]+)-([a-z0-9]+(?:-[a-z0-9]+)*)\.md$/);
  const type = m && intakeTypes()[m[2]];
  if (!type || type[0] !== m[1] || (m[3] === 'DRAFT') !== draft || m[4].length > 48 || (!draft && Number(m[3]) < 1)) throw new Error(`invalid ${draft ? 'draft' : 'numbered'} intake path: ${rel}`);
  return {
    id: m[4], type: type[1], number: draft ? null : Number(m[3])
  };
}
export function documentIdentity(content, rel, draft = false) {
  const shape = intakePath(rel, draft), fm = parseFrontmatter(content);
  // Duplicate keys could give another parser a different status or identity.
  const header = content.split(/^---\s*$/m)[1] || '';
  for (const key of ['id', 'type', 'number', 'status', 'number_reserved']) if ((header.match(new RegExp(`^${key}:`, 'gm')) || []).length > 1) throw new Error(`duplicate intake ${key}`);
  const want = draft ? 'null' : String(shape.number);
  if (!fm) throw new Error(`intake has no frontmatter block; expected id: ${shape.id}, type: ${shape.type}, number: ${want} and status: draft`);
  const found = key => (Object.hasOwn(fm, key) ? `${key}: ${fm[key]}` : `no ${key} line`);
  const problems = [];
  if (fm.id !== shape.id) problems.push(`intake must declare id: ${shape.id} matching its file name (found ${found('id')})`);
  if (fm.type !== shape.type) problems.push(`intake must declare type: ${shape.type} matching its path (found ${found('type')})`);
  if (fm.status !== 'draft') problems.push(`intake must declare status: draft (found ${found('status')})`);
  if (draft && fm.number !== null) problems.push(`draft must declare number: null (found ${found('number')})`);
  if (!draft && Number(fm.number) !== shape.number) problems.push(`intake must declare number: ${shape.number} matching its file name (found ${found('number')})`);
  if (String(fm.number_reserved) === 'false') problems.push('intake must not declare number_reserved: false (expected true or no number_reserved line)');
  if (problems.length) throw new Error(problems.join('; '));
  return shape;
}
function commit(cwd, sha) {
  if (!/^[a-f0-9]{40,64}$/i.test(sha || '')) throw new Error('base, head and expected head must be immutable full commit SHAs');
  const resolved = git(cwd, ['rev-parse', '--verify', `${sha}^{commit}`]).trim();
  if (resolved.toLowerCase() !== sha.toLowerCase()) throw new Error('commit identity changed');
  return resolved;
}
export function changedPaths(cwd, base, head, cached = false) {
  const raw = git(cwd, ['diff', '--raw', '-z', '--no-renames', '--ignore-submodules=none', ...(cached ? ['--cached', base] : [base, head]), '--']);
  const links = changedGitlinks(raw);
  if (links.length) throw new Error(`gitlink transition refused: ${links.join(', ')}`);
  const fields = raw.split('\0'), paths = [];
  for (let i = 0;
  i + 1 < fields.length;
  i+=2) {
    if (!/^:[0-7]{6} [0-7]{6} [0-9a-f]+ [0-9a-f]+ [A-Z][0-9]*$/.test(fields[i])) throw new Error('unreadable raw Git diff');
    paths.push(fields[i + 1]);
  }
  return paths;
}
export function guardIntake( {
  cwd = process.cwd(), base, head, expectHead, intake
}) {
  base = commit(cwd, base);
  head = commit(cwd, head);
  if (head.toLowerCase() !== String(expectHead).toLowerCase()) throw new Error('head_changed: PR head differs from validated head');
  intakePath(intake);
  try {
    git(cwd, ['merge-base', '--is-ancestor', base, head]);
  }
  catch {
    throw new Error('stale_base: fetched main is not an ancestor of the intake head');
  }
  if (git(cwd, ['ls-tree', base, '--', intake]).trim()) throw new Error('submitted intake must be new on this base');
  const paths = changedPaths(cwd, base, head);
  if (!paths.includes(intake)) throw new Error('submitted intake is absent from the diff');
  const extra = paths.filter(p=>p !== intake && !COMPANIONS.includes(p));
  if (extra.length) throw new Error(`out-of-scope paths: ${extra.join(', ')}`);
  for (const p of paths) {
    const mode = git(cwd, ['ls-tree', head, '--', p]).split(' ')[0];
    if (mode !== '100644' && !(mode === '' && p !== intake)) throw new Error(`non-file path refused: ${p}`);
  }
  const identity = documentIdentity(git(cwd, ['show', `${head}:${intake}`]), intake);
  if (paths.includes(EVENTS_PATH) && !eventsChangeOk(cwd, base, head, identity.id)) throw new Error(`out-of-scope EVENTS change: ${EVENTS_PATH} may only gain the intake's one doc_lifecycle none -> draft event`);
  return {
    base, head, intake, paths
  };
}
export function stagedScope(cwd, base, intake) {
  const paths = changedPaths(cwd, base, null, true);
  if (!paths.includes(intake) || paths.some(p=>p !== intake && !COMPANIONS.includes(p))) throw new Error(`staged scope refused: ${paths.join(', ')}`);
}
export function intakeMergePreflight(cwd, pr, expected) {
  if (!String(pr.headRefName || '').startsWith('codex/intake/')) return null;
  if (pr.baseRefName !== 'main' || !/^codex\/intake\/[a-z0-9]+(?:-[a-z0-9]+)*$/.test(pr.headRefName)) throw new Error('invalid intake branch or target');
  git(cwd, ['fetch', '--no-write-fetch-head', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main', `+refs/heads/${pr.headRefName}:refs/remotes/origin/${pr.headRefName}`]);
  const base = git(cwd, ['rev-parse', 'refs/remotes/origin/main']).trim(), head = git(cwd, ['rev-parse', `refs/remotes/origin/${pr.headRefName}`]).trim();
  if (head !== pr.headRefOid || head !== expected) throw new Error('head_changed: fetched intake branch differs from validated PR');
  const candidates = changedPaths(cwd, base, head).filter(p=> {
    try {
      intakePath(p);
      return true;
    } catch {
      return false;
    }
  });
  if (candidates.length !== 1) throw new Error('intake branch must change exactly one numbered intake');
  if (intakePath(candidates[0]).id !== pr.headRefName.slice('codex/intake/'.length)) throw new Error('intake branch identity differs from document');
  return guardIntake( {
    cwd, base, head, expectHead:expected, intake:candidates[0]
  });
}
// spec-intake-push-to-main D2: classify a `git push --porcelain` result from git's own output. Only the two
// [rejected] forms git prints for a non-fast-forward are retryable; every other rejection (a [remote rejected]
// protection or ruleset refusal, HTTP 403, permission, unknown text) is `refused` and takes the PR fallback.
export function classifyPush({ status, stdout = '', stderr = '' }) {
  const lines = `${stdout}\n${stderr}`.split(/\r?\n/).map(line => line.trim()).filter(Boolean);
  const text = lines.filter(line => !/^(To |Done$)/.test(line)).pop() || `exit ${status ?? 'unavailable'}`;
  if (status === 0) return { kind: 'pushed', reason: null, text };
  if (/^!\t[^\t]*\t\[rejected\] \((?:non-fast-forward|fetch first)\)$/m.test(stdout)) return { kind: 'non-fast-forward', reason: 'non-fast-forward' };
  if (/^!\t[^\t]*\t\[remote rejected\]/m.test(stdout)) return { kind: 'refused', reason: 'protected', text };
  if (/returned error: 403\b/.test(stderr) || /Permission to \S+ denied/i.test(stderr) || /permission denied/i.test(stderr)) return { kind: 'refused', reason: 'permission', text };
  return { kind: 'refused', reason: 'unknown', text };
}
// spec-intake-push-to-main D4: the AAI:REF-GUARD exception. <next> must be a commit whose only parent is
// <old>, whose diff holds exactly one numbered intake plus companion pages, and that passes guardIntake.
export function refUpdateIntake(cwd, old, next) {
  if (/^0+$/.test(old || '') || /^0+$/.test(next || '')) throw new Error('a creation or deletion of main is never intake-only');
  old = commit(cwd, old);
  next = commit(cwd, next);
  const parents = git(cwd, ['rev-list', '--parents', '-n', '1', next]).trim().split(' ').slice(1);
  if (parents.length !== 1 || parents[0] !== old) throw new Error('not a single-commit fast-forward of main');
  const candidates = changedPaths(cwd, old, next).filter(p => {
    try { intakePath(p); return true; } catch { return false; }
  });
  if (candidates.length !== 1) throw new Error('the update must add exactly one numbered intake');
  return guardIntake({ cwd, base: old, head: next, expectHead: next, intake: candidates[0] });
}

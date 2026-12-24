import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { StringDecoder } from 'node:string_decoder';
import { parseWorkItems } from '../orchestration-dispatch.mjs';
import { gitEnv, readCheckStateLines } from './check-binding.mjs';
import {
  DOC_ID_RE, IN_FLIGHT_DOC_STATUS, asList, normalizeAcStatus, parseAcTable,
  parseFrontmatter, parseLeanAcTable, parseTestPlanTable, stripHtmlComments,
} from './docs-model.mjs';
import { claimExclusive } from './runtime-file.mjs';
import { duplicateKeys, inlineChildConflicts, splitLines } from './state-core.mjs';
import { readScalar, unquoteScalar } from './state-engine.mjs';
import { checkoutPlacement } from './index-placement.mjs';
import { intakePath } from './intake-doc.mjs';
import { specPreview } from './live-spec-preview.mjs';

const INTAKE_TYPES = new Set(['requirement', 'prd', 'change', 'issue', 'rfc', 'techdebt', 'release', 'research']);
const DOC_DIRS = ['docs/issues', 'docs/requirements', 'docs/rfc', 'docs/releases', 'docs/specs'];
const REF = /^[a-z0-9][a-z0-9.-]{0,159}$/i;
const MAX_FILE_BYTES = 2 * 1024 * 1024;
const EVENT_CHUNK_BYTES = 64 * 1024;
const ACTIVE_RUN = new Set(['starting', 'intake', 'running', 'waiting', 'finishing', 'resuming']);
const BLOCKED_RUN = new Set(['paused', 'interrupted', 'error', 'blocked']);
const ENDED_RUN = new Set(['cancelled', 'handed-over', 'moved']);
const closeIndexCache = new Map();
const cleanScalar = value => value == null ? null : unquoteScalar(value);
const worktreeKey = root => createHash('sha256').update(root).digest('hex').slice(0, 16);

function git(root, args) {
  return execFileSync('git', args, {
    cwd: root, env: gitEnv(), encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
    windowsHide: true, timeout: 2_000, maxBuffer: 1024 * 1024,
  });
}

export function discoverProjectWorktrees(root) {
  const project = fs.realpathSync(root);
  const trees = new Map([[project, path.basename(project)]]);
  try {
    for (const record of git(project, ['worktree', 'list', '--porcelain', '-z']).split('\0\0')) {
      const [location, ...fields] = record.split('\0');
      if (!location.startsWith('worktree ') || fields.some(field => /^(?:bare|prunable)(?: |$)/.test(field))) continue;
      try {
        const directory = fs.realpathSync(location.slice('worktree '.length));
        if (!fs.statSync(directory).isDirectory()) continue;
        const branch = fields.find(field => field.startsWith('branch refs/heads/'))?.slice('branch refs/heads/'.length);
        trees.set(directory, branch || path.basename(directory));
      } catch { /* A linked checkout can disappear between enumeration and lookup. */ }
    }
  } catch { /* Keep the current checkout usable when Git is absent or unavailable. */ }
  return [...trees].map(([directory, label]) => ({ id: worktreeKey(directory), label, root: directory }));
}

function localEntry(root, rel, { directory = false, maxBytes = MAX_FILE_BYTES } = {}) {
  if (typeof rel !== 'string' || /[\\:\0]/.test(rel)) return null;
  const parts = rel.split('/');
  if (parts.some(part => part === '' || part === '.' || part === '..')) return null;
  let absolute = root;
  for (const [index, part] of parts.entries()) {
    absolute = path.join(absolute, part);
    const stat = fs.lstatSync(absolute, { throwIfNoEntry: false });
    if (!stat || stat.isSymbolicLink()) return null;
    if (directory || index < parts.length - 1) {
      if (!stat.isDirectory()) return null;
    } else if (!stat.isFile() || stat.size > maxBytes) return null;
  }
  return absolute;
}

function localText(root, rel) {
  try {
    const file = localEntry(root, rel);
    return file ? fs.readFileSync(file, 'utf8') : null;
  } catch { return null; }
}

function readCompletionEvents(fd, size) {
  const byRef = new Map();
  const buffer = Buffer.alloc(EVENT_CHUNK_BYTES);
  const decoder = new StringDecoder('utf8');
  let pending = '';

  function index(line) {
    if (!line.includes('work_item_closed')) return;
    try {
      const event = JSON.parse(line);
      const time = Date.parse(event.ts);
      if (event.event === 'work_item_closed' && typeof event.ref === 'string' && REF.test(event.ref) && Number.isFinite(time)) {
        byRef.set(event.ref, Math.max(time, byRef.get(event.ref) ?? 0));
      }
    } catch { /* An incomplete event append does not supply a completion date. */ }
  }

  for (let offset = 0; offset < size;) {
    const bytes = fs.readSync(fd, buffer, 0, Math.min(buffer.length, size - offset), offset);
    if (!bytes) break;
    offset += bytes;
    const lines = (pending + decoder.write(buffer.subarray(0, bytes))).split('\n');
    pending = lines.pop();
    for (const line of lines) index(line);
  }
  index(pending + decoder.end());
  return byRef;
}

function completionEvents(root) {
  try {
    const file = localEntry(root, 'docs/ai/EVENTS.jsonl', { maxBytes: Infinity });
    if (!file) return new Map();
    const fd = fs.openSync(file, 'r');
    try {
      const { size, mtimeMs, ino, dev } = fs.fstatSync(fd);
      const cached = closeIndexCache.get(root);
      if (cached?.size === size && cached.mtimeMs === mtimeMs && cached.ino === ino && cached.dev === dev) return cached.byRef;
      const byRef = readCompletionEvents(fd, size);
      closeIndexCache.set(root, { size, mtimeMs, ino, dev, byRef });
      return byRef;
    } finally {
      fs.closeSync(fd);
    }
  } catch { return new Map(); }
}

function documents(root) {
  const result = [];
  function collect(dir) {
    let entries;
    try {
      const directory = localEntry(root, dir, { directory: true });
      if (!directory) return;
      entries = fs.readdirSync(directory, { withFileTypes: true });
    }
    catch { return; }
    for (const entry of entries) {
      if (entry.name.startsWith('.') || entry.name === 'archive') continue;
      const rel = `${dir}/${entry.name}`;
      if (entry.isDirectory()) { collect(rel); continue; }
      if (!entry.isFile() || !/^(?:CHANGE|ISSUE|DEBT|RFC|PRD|RES|RESEARCH|HOTFIX|REL|RELEASE|SPEC)-(?:DRAFT|\d+)/.test(entry.name) ||
        !entry.name.endsWith('.md')) continue;
      const text = localText(root, rel);
      if (text == null) continue;
      const fm = parseFrontmatter(text);
      if (!fm || !REF.test(fm.id ?? '') || !fm.status || (fm.type !== 'spec' && !INTAKE_TYPES.has(fm.type))) continue;
      const aliases = [...new Set([fm.id, DOC_ID_RE.exec(entry.name)?.[0]].filter(Boolean))];
      const title = stripHtmlComments(text).split(/\r?\n/).find(line => /^#\s+\S/.test(line))?.replace(/^#\s+/, '') || fm.id;
      result.push({ ref: fm.id, aliases, path: rel, text, title, status: fm.status, type: fm.type, links: fm.links ?? {} });
    }
  }
  for (const dir of DOC_DIRS) collect(dir);
  return result;
}

function stateFor(root) {
  const text = localText(root, 'docs/ai/STATE.yaml');
  if (text == null) return { focus: null, focusPath: null, items: [], checks: null };
  const { lines } = splitLines(text);
  if (duplicateKeys(lines).length || inlineChildConflicts(lines).length) return { focus: null, focusPath: null, items: [], checks: null };
  const checks = readCheckStateLines(lines);
  return {
    focus: cleanScalar(checks.focusRef), focusPath: cleanScalar(readScalar(lines, 'current_focus', 'primary_path')),
    items: parseWorkItems(lines) ?? [], checks,
  };
}

function workItemFor(state, doc) {
  const direct = state.items.filter(item => item.primary_path?.replaceAll('\\', '/') === doc.path);
  if (direct.length) return direct.length === 1 ? direct[0] : null;
  const aliases = state.items.filter(item => !item.primary_path && doc.aliases.includes(item.ref_id));
  return aliases.length === 1 ? aliases[0] : null;
}

function references(key) {
  return asList(key).filter(value => value !== 'null');
}

function matchReference(doc, value) {
  return doc.aliases.includes(value) || doc.path === value?.replaceAll('\\', '/');
}

function linkedSpec(docs, doc, state, item, run) {
  const specs = docs.filter(candidate => candidate.type === 'spec');
  const named = [item?.spec_path, run?.spec, ...(state.focusPath === doc.path ? [cleanScalar(state.checks?.specPath)] : []),
    ...references(doc.links.spec)].filter(Boolean);
  for (const reference of named) {
    const found = specs.filter(spec => matchReference(spec, reference) &&
      (!references(spec.links.requirement).length || references(spec.links.requirement).some(ref => matchReference(doc, ref))));
    if (found.length === 1) return found[0];
  }
  const candidates = specs.filter(spec => references(spec.links.requirement).some(ref => matchReference(doc, ref)));
  if (candidates.length === 1) return candidates[0];
  const conventional = specs.filter(spec => spec.ref === `spec-${doc.ref}`);
  return conventional.length === 1 ? conventional[0] : null;
}

function pullRequest(doc, spec, run) {
  if (run?.pr && Number.isSafeInteger(run.pr.number) && run.pr.number > 0) return run.pr;
  const links = [...references(spec?.links.pr), ...references(doc.links.pr)];
  for (const value of links) {
    const number = /^#?(\d+)$/.exec(value);
    if (number && Number.isSafeInteger(Number(number[1])) && Number(number[1]) > 0) return { number: Number(number[1]), url: null };
    try {
      const url = new URL(value);
      const match = /\/(?:pull|pullrequest)\/(\d+)\/?$/.exec(url.pathname);
      if (url.protocol === 'https:' && match && Number.isSafeInteger(Number(match[1])) && Number(match[1]) > 0) {
        return { number: Number(match[1]), url: url.href };
      }
    } catch { /* A non-PR link cannot grant a PR action. */ }
  }
  return null;
}

function criteriaFor(doc, spec) {
  if (spec) {
    const table = parseAcTable(spec.text);
    const chosen = table.hasGate ? table : parseLeanAcTable(spec.text);
    const rows = new Map(chosen.rows.map(row => [row['Spec-AC'], row]));
    return [...new Set(chosen.declaredIds ?? [])].map(id => {
      const row = rows.get(id);
      const status = normalizeAcStatus(row?.Status);
      const evidence = row?.Evidence?.trim();
      return { id, description: row?.Description || row?.Criterion || '', status: status.canonical ? status.status : 'unknown',
        evidence: evidence && evidence !== '—' ? evidence : null };
    });
  }
  const section = /(?:^|\n)##\s+Acceptance Criteria\s*\n([\s\S]*?)(?=\n##\s|$)/i.exec(stripHtmlComments(doc.text));
  return [...(section?.[1] ?? '').matchAll(/^\s*[-*]\s+(AC-\d+):\s+([^\n]+(?:\n {2,}[^\n]+)*)/gm)]
    .map(match => ({ id: match[1], description: match[2].replace(/\n\s+/g, ' '), status: 'planned', evidence: null }));
}

function taskStatus(doc, item, run, decision, pr) {
  if (pr?.state === 'MERGED') return 'done';
  if (!ENDED_RUN.has(run?.state)) {
    if ((decision && !decision.choice && !decision.applied) || run?.state === 'waiting') return 'waiting';
    if (BLOCKED_RUN.has(run?.state) || item?.status === 'blocked') return 'blocked';
    if (ACTIVE_RUN.has(run?.state) || item?.status === 'in_progress') return 'running';
  }
  if (pr?.state === 'OPEN' || (pr && !pr.state && doc.status !== 'done')) return 'pull-request';
  if (doc.status === 'done') return 'done';
  return 'draft';
}

function taskFor(doc, docs, tree, state, item, run, decision, completions = new Map(), placement = null) {
  const spec = linkedSpec(docs, doc, state, item, run);
  const pr = pullRequest(doc, spec, run);
  const status = placement?.group === 'done' ? 'done' : taskStatus(doc, item, run, decision, pr);
  const criteria = criteriaFor(doc, spec);
  const activity = ACTIVE_RUN.has(run?.state) ? 'active' : item?.phase ? 'recorded' : 'unknown';
  const closeTime = (placement?.group === 'done' || (!placement && status === 'done')) ? Math.max(Date.parse(run?.completed_at) || 0,
    ...doc.aliases.map(alias => completions.get(alias) ?? 0)) : 0;
  return {
    ref: doc.ref, title: doc.title, path: doc.path, spec: spec?.path ?? null, type: doc.type,
    worktree: tree.id, worktreeLabel: tree.label, status, documentStatus: placement?.group ?? null,
    statusOrigin: placement?.origin ?? 'runtime', attention: decision && !decision.choice && !decision.applied ? 'waiting' : !ENDED_RUN.has(run?.state) && (BLOCKED_RUN.has(run?.state) || placement?.group !== 'done' && item?.status === 'blocked') ? 'blocked' : null, phase: run?.phase ?? item?.phase ?? null, activity,
    run: run ?? null, completedAt: closeTime ? new Date(closeTime).toISOString() : null, progress: { done: criteria.filter(row => row.status === 'done').length, total: criteria.length }, pr,
  };
}

function byRef(rows, aliases) {
  return rows.find(row => aliases.includes(row.ref)) ?? null;
}

function readOptional(reader, root) {
  try {
    const result = reader(root);
    return Array.isArray(result) ? result : [];
  }
  catch { return []; }
}

function currentIntakes(docs, placements) {
  const key = doc => JSON.stringify([doc.ref, doc.type]);
  const local = new Set(docs.filter(doc => placements.get(doc.path)?.group === 'local-draft').map(key));
  if (!local.size) return docs;
  const indexed = new Set();
  for (const doc of docs) {
    if (!local.has(key(doc)) || placements.get(doc.path)?.origin !== 'index') continue;
    try {
      if (intakePath(doc.path).id === doc.ref) indexed.add(key(doc));
    } catch { /* Older filenames do not establish this publication relationship. */ }
  }
  return docs.filter(doc => placements.get(doc.path)?.group !== 'local-draft' || !indexed.has(key(doc)));
}

export function projectInventory(root, { readRuns = () => [], readDecisions = () => [], readSubmissions = () => [] } = {}) {
  const trees = discoverProjectWorktrees(root);
  const decisions = [];
  const tasks = [];
  const indexes = [];
  for (const tree of trees) {
    const docs = documents(tree.root);
    const placement = checkoutPlacement(tree.root, docs);
    indexes.push({ worktree: tree.id, health: placement.health, origin: placement.origin, differences: placement.differences, tracking: placement.tracking });
    const state = stateFor(tree.root);
    const completions = completionEvents(tree.root);
    const runs = readOptional(readRuns, tree.root);
    const pending = readOptional(readDecisions, tree.root);
    const submissions = readOptional(readSubmissions, tree.root);
    decisions.push(...pending.map(value => ({ ...value, worktree: tree.id, worktreeLabel: tree.label })));
    for (const [rel, entry] of placement.placements) if (!docs.some(doc => doc.path === rel)) {
      const ref = path.basename(rel, '.md');
      docs.push({ ref, aliases: [ref], path: rel, text: '', title: ref, status: entry.group === 'done' ? 'done' : 'draft', type: 'issue', links: {} });
      entry.origin = 'index-unavailable-document';
    }
    const matched = new Set();
    for (const doc of currentIntakes(docs, placement.placements).filter(doc => doc.type !== 'spec' && placement.placements.has(doc.path))) {
      const item = workItemFor(state, doc);
      const run = byRef(runs, doc.aliases);
      const decision = byRef(pending, doc.aliases);
      matched.add(doc.ref);
      if (item) matched.add(item.ref_id);
      if (run) matched.add(run.ref);
      const task = taskFor(doc, docs, tree, state, item, run, decision, completions, placement.placements.get(doc.path));
      const submission = byRef(submissions, [doc.ref]);
      if (submission) task.submission = submission;
      tasks.push(task);
    }
    for (const ref of new Set([...state.items.map(item => item.ref_id), ...runs.map(run => run.ref)])) {
      if (!REF.test(ref ?? '') || matched.has(ref)) continue;
      const doc = { ref, title: ref, aliases: [ref], text: '', path: null, type: null, status: null, links: {} };
      tasks.push(taskFor(doc, docs, tree, state, state.items.find(item => item.ref_id === ref), byRef(runs, [ref]), byRef(pending, [ref]), completions));
    }
  }
  // Keep copies addressable in their own checkout. On the project-wide board,
  // collapse passive duplicates and show every independently active checkout.
  const best = new Map();
  const weight = task => ACTIVE_RUN.has(task.run?.state) ? 6 : task.attention === 'waiting' ? 5 :
    BLOCKED_RUN.has(task.run?.state) ? 4 : task.run?.state === 'assigned' ? 3 : 0;
  for (const task of tasks) {
    const previous = best.get(task.ref);
    if (!previous || weight(task) > weight(previous) ||
        (weight(task) === weight(previous) && task.statusOrigin === 'index' && previous.documentStatus === 'local-draft')) best.set(task.ref, task);
  }
  for (const task of tasks) task.preferred = best.get(task.ref) === task || ACTIVE_RUN.has(task.run?.state) || BLOCKED_RUN.has(task.run?.state) || task.attention === 'waiting';
  tasks.sort((a, b) => Number(b.preferred) - Number(a.preferred) || a.title.localeCompare(b.title));
  return { worktrees: trees.map(({ id, label }) => ({ id, label })), tasks, decisions, indexes };
}

function documentFor(root, docs, ref, predicate = () => true) {
  const matches = docs.filter(doc => doc.type !== 'spec' && doc.aliases.includes(ref));
  const canonical = matches.length > 1 ? currentIntakes(matches, checkoutPlacement(root, docs).placements) : matches;
  const found = canonical.filter(predicate);
  if (found.length !== 1) throw new Error('Úlohu nelze jednoznačně najít v pracovní kopii.');
  return found[0];
}

export function lookupIntake(root, ref) {
  const docs = documents(root);
  const doc = documentFor(root, docs, ref, doc => IN_FLIGHT_DOC_STATUS.has(doc.status));
  const state = stateFor(root);
  const spec = linkedSpec(docs, doc, state, workItemFor(state, doc));
  return { ref: doc.ref, path: doc.path, title: doc.title, type: doc.type, status: doc.status,
    spec: spec?.path ?? `docs/specs/SPEC-DRAFT-spec-${doc.ref}.md`, pr: pullRequest(doc, spec) };
}

// A ride whose STATE here already has a spec or a phase after planning: its state cannot be left behind.
export function rideInProgress(root, ref) {
  const item = workItemFor(stateFor(root), documentFor(root, documents(root), ref, doc => IN_FLIGHT_DOC_STATUS.has(doc.status)));
  return Boolean(item && (cleanScalar(item.spec_path) || ![null, undefined, 'intake', 'planning'].includes(cleanScalar(item.phase))));
}

function knownOutcome(root, status, ref, paths, doc, spec) {
  const unknown = { status: 'unknown', ref: null, evidence: [] };
  if (!doc.aliases.includes(cleanScalar(ref)) || !['pass', 'fail', 'waived'].includes(cleanScalar(status))) return unknown;
  const evidence = paths.filter(rel => {
    if (!/^docs\/ai\/(?:reports|reviews|validation)\/.+\.md$/.test(rel)) return false;
    const text = localText(root, rel);
    if (!text) return false;
    const declaredRef = /^\s*(?:"ref"\s*:\s*"([^"]+)"|(?:ref|ref_id):\s*["']?([a-z0-9.-]+))/mi.exec(text);
    if (declaredRef && !doc.aliases.includes(declaredRef[1] ?? declaredRef[2])) return false;
    const declaredSpec = /^\s*spec(?:_path)?:\s*["']?(docs\/specs\/[^\s"']+\.md)/mi.exec(text);
    return !declaredSpec || declaredSpec[1] === spec?.path;
  });
  return evidence.length ? { status: cleanScalar(status), ref: cleanScalar(ref), evidence } : unknown;
}

export function projectTaskDetail(root, ref) {
  const docs = documents(root);
  const doc = documentFor(root, docs, ref);
  const state = stateFor(root);
  const item = workItemFor(state, doc);
  const spec = linkedSpec(docs, doc, state, item);
  const criteria = criteriaFor(doc, spec);
  const tests = (spec ? parseTestPlanTable(spec.text).rows : []).map(test => ({
    id: test.testId, criteria: test.acCell.match(/(?:Spec-)?AC-\d+/g) ?? [], type: test.typeCell,
    path: test.fileCell.replace(/^`|`$/g, '') || null, description: test.descriptionCell, status: test.statusCell || 'unknown',
  }));
  const v = state.checks?.validation;
  const r = state.checks?.review;
  return {
    intake: { path: doc.path, html: specPreview(doc.text) }, spec: spec ? { path: spec.path, html: specPreview(spec.text) } : null,
    criteria, tests, validation: knownOutcome(root, v?.status, v?.ref, v?.evidencePaths ?? [], doc, spec),
    review: knownOutcome(root, r?.status, r?.scopeRef, r?.reportPaths ?? [], doc, spec),
  };
}

export function projectTaskEvidence(root, ref, kind, index) {
  const detail = projectTaskDetail(root, ref);
  const rel = detail[kind]?.evidence?.[index];
  if (!rel) throw new Error('Důkaz pro tuto kontrolu úlohy není dostupný.');
  const text = localText(root, rel);
  if (text == null) throw new Error('Důkaz už není v pracovní kopii.');
  return { path: rel, html: specPreview(text) };
}

export function projectDraftInput(title, description) {
  if (typeof title !== 'string' || title.trim().length === 0 || title.length > 120 || /[\r\n\0]/.test(title) ||
    typeof description !== 'string' || !description.trim() || description.length > 20_000 || description.includes('\0')) {
    throw new Error('Zadej název na jednom řádku a popis úlohy.');
  }
  return { title: title.trim(), description: description.trim() };
}

export function createProjectDraft(root, title, description) {
  const input = projectDraftInput(title, description);
  const ref = input.title.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase()
    .replace(/[^a-z0-9]+/g, '-').replace(/^-+/, '').slice(0, 48).replace(/-+$/, '');
  if (!ref) throw new Error('Název musí obsahovat písmeno nebo číslici pro identifikátor.');
  const rel = `docs/issues/CHANGE-DRAFT-${ref}.md`;
  // Create one directory at a time and refuse symlinked ancestors.
  for (const dir of ['docs', 'docs/issues']) {
    try { fs.mkdirSync(path.join(root, dir)); }
    catch (error) { if (error.code !== 'EEXIST') throw error; }
    if (!localEntry(root, dir, { directory: true })) throw new Error('Složka pro draft musí být součástí této pracovní kopie.');
  }
  if (documents(root).some(doc => doc.ref === ref)) throw new Error('Úloha s tímto identifikátorem už existuje.');
  const body = `---\nid: ${ref}\ntype: change\nnumber: null\nstatus: draft\nlinks:\n  pr: []\n  commits: []\n---\n\n# ${input.title}\n\n## Summary\n\n${input.description}\n`;
  const claim = claimExclusive(path.join(root, rel), body);
  if (claim.status === 'held') throw new Error('Úloha s tímto identifikátorem už existuje.');
  if (claim.status !== 'claimed') throw new Error(`Draft se nepodařilo uložit (${claim.code ?? 'chyba zápisu'}).`);
  return { ref, path: rel, title: input.title, type: 'change', status: 'draft' };
}

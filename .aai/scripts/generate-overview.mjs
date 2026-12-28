#!/usr/bin/env node
// generate-overview.mjs — stakeholder-facing project overview generator.
//
// Renders docs/ai/overview.html (+ overview-data.json): a plain-language
// "what has been delivered / what is in progress / what waits on you" view,
// assembled deterministically from committed artifacts:
//   - docs/{issues,rfc,specs,requirements,releases}/*.md frontmatter
//   - docs/ai/EVENTS.jsonl        (close dates, lifecycle transitions)
//   - docs/ai/METRICS.jsonl       (agent effort per delivered item)
//   - docs/ai/reports|reviews     (evidence links per ref)
//   - docs/ai/STATE.yaml          (optional, local: focus/phase/blocked question)
//
// Unlike dashboard.html (operator telemetry), this page answers the
// non-technical question "what did the factory build and where does work
// stand?" and links every delivered item to its spec and evidence.
//
// Usage: node .aai/scripts/generate-overview.mjs [--output <html>] [--data-only]
// Read-only over inputs; writes only the two output files. No dependencies.

import fs from 'node:fs';
import path from 'node:path';
import { extractUsageTotal } from './lib/usage-note.mjs';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { splitLines } from './lib/state-core.mjs';
import { worktreeDecision } from './lib/state-engine.mjs';
import { toPosix } from './lib/docs-model.mjs';
import { resolveProjectIdentity } from './lib/project-identity.mjs';
import { productCoverage } from './lib/product-doc-decision.mjs';
import { translationCoverage } from './lib/product-translations.mjs';
import { readDocHistory, docAge, prNumbers } from './lib/doc-age.mjs';

import { checkoutPlacement, eligibleIntake, safeDocumentText, trackedDocumentPaths } from './lib/index-placement.mjs';

const ROOT = process.cwd();
const TRACKED = trackedDocumentPaths(ROOT);
const SCAN_DIRS = ['docs/issues', 'docs/rfc', 'docs/requirements', 'docs/releases'];
const SPEC_DIR = 'docs/specs';

// The project name comes from lib/project-identity.mjs (configuration, hosted
// remote, committed page, checkout folder); its NOTEs go to stderr in main().
let identityNotes = [];
// spec-open-work-age D2: a git-history degrade note, printed once in main().
let ageNote = null;

function parseArgs(argv) {
  const args = { outputPath: 'docs/ai/overview.html', dataOnly: false };
  for (let i = 2; i < argv.length; i += 1) {
    const tok = argv[i];
    if (tok === '--output' && argv[i + 1]) { args.outputPath = argv[i + 1]; i += 1; continue; }
    if (tok === '--data-only') { args.dataOnly = true; continue; }
    if (tok === '-h' || tok === '--help') {
      console.log('Usage: generate-overview.mjs [--output <html path>] [--data-only]');
      exit(0);
    }
  }
  return args;
}

function readFrontmatter(body) {
  const norm = body.replace(/\r\n?/g, '\n');
  const fm = norm.match(/^---\n([\s\S]*?)\n---/);
  const out = { id: null, type: null, status: null, title: null };
  if (fm) {
    for (const key of ['id', 'type', 'status', 'title']) {
      const m = fm[1].match(new RegExp(`^${key}:\\s*(.+?)\\s*$`, 'm'));
      if (m) out[key] = m[1].replace(/^["']|["']$/g, '');
    }
  }
  if (!out.title) {
    const h1 = norm.match(/^#\s+(.+)$/m);
    if (h1) out.title = h1[1].trim();
  }
  return out;
}

function scanDocs() {
  const docs = [];
  for (const dir of [...SCAN_DIRS, SPEC_DIR]) {
    // spec-close-ceremony-sweep Spec-AC-22 (D3, TEST-555): enumerate git-
    // TRACKED documents only, through the SAME shared enumerator
    // generate-docs-index.mjs uses — an untracked draft must never reach the
    // stakeholder-facing overview page. walkTracked() degrades to a
    // working-tree readdir outside a git work tree, with its own NOTE.
    let files = [];
    try {
      if (TRACKED) files = [...TRACKED].filter(rel => rel.startsWith(dir + '/') && rel.endsWith('.md')).map(rel => path.join(ROOT, rel));
      else {
        const walk = location => { for (const entry of fs.readdirSync(location, { withFileTypes: true })) {
          if (entry.isDirectory()) walk(path.join(location, entry.name));
          else if (entry.isFile() && entry.name.endsWith('.md')) files.push(path.join(location, entry.name));
        } };
        walk(path.join(ROOT, dir));
      }
    } catch { continue; }
    for (const filePath of files) {
      const fname = path.basename(filePath);
      if (fname === 'INDEX.md' || fname.startsWith('.')) continue;
      let body;
      body = safeDocumentText(ROOT, toPosix(path.relative(ROOT, filePath)));
      if (body == null) continue;
      const fm = readFrontmatter(body);
      // Codex P1 (PR #385 bot review, close-ceremony-sweep Amendment 27):
      // walkTracked() returns paths RECURSIVELY (a tracked doc may sit under
      // a subdirectory of `dir`, e.g. docs/issues/team/foo.md), but
      // `${dir}/${fname}` rebuilds the path from the SCAN ROOT plus only the
      // basename, dropping any subdirectory — the same defect
      // generate-docs-index.mjs already avoids (toPosix(path.relative(ROOT,
      // filePath)), :185). Derive it the SAME way here so a nested tracked
      // doc's `path` field (read again below for release-membership bodies,
      // and rendered as every generated link/request field) resolves to a
      // real file instead of a flattened, nonexistent one.
      const rel = toPosix(path.relative(ROOT, filePath));
      docs.push({ ...fm, path: rel, dir, file: fname, prs: prNumbers(body) });
    }
  }
  return docs;
}

function readJsonl(rel) {
  const abs = path.join(ROOT, rel);
  const rows = [];
  if (!fs.existsSync(abs)) return rows;
  for (const line of fs.readFileSync(abs, 'utf8').split(/\r?\n/)) {
    const t = line.trim();
    if (t === '' || t.startsWith('#')) continue;
    try { rows.push(JSON.parse(t)); } catch { /* skip bad line */ }
  }
  return rows;
}

// Minimal STATE probe (optional local file; absent on a fresh clone).
function readState() {
  const abs = path.join(ROOT, 'docs/ai/STATE.yaml');
  if (!fs.existsSync(abs)) return null;
  const raw = fs.readFileSync(abs, 'utf8').replace(/\r\n?/g, '\n');
  const scalar = (block, key) => {
    const m = raw.match(new RegExp(`^${block}:\\n(?:^ {2}.*\\n)*?^ {2}${key}:\\s*(.*)$`, 'm'));
    if (!m) return null;
    const v = m[1].trim();
    return v === '' || v === 'null' ? null : v.replace(/^["']|["']$/g, '');
  };
  const focusRef = scalar('current_focus', 'ref_id');
  const workItem = findActiveWorkItem(raw, focusRef);
  const decision = worktreeDecision(splitLines(raw).lines);
  return {
    focus_ref: focusRef,
    focus_type: scalar('current_focus', 'type'),
    focus_phase: workItem ? workItem.phase : null,
    strategy: scalar('implementation_strategy', 'selected'),
    worktree_recommendation: scalar('worktree', 'recommendation'),
    worktree_user_decision: decision.effective,
    validation_status: scalar('last_validation', 'status'),
    review_status: scalar('code_review', 'status'),
    human_required: scalar('human_input', 'required') === 'true',
    human_question: scalar('human_input', 'question'),
  };
}

// findActiveWorkItem(raw, refId) -> {ref_id, phase, status} for the
// active_work_items[] entry matching ref_id, or null (dev-progress-hub
// Spec-AC-01). Line-discipline parse, same house style as
// readReleaseMembers(): each item starts at "  - ref_id: <id>" (2-space
// indent); its scalar keys follow at 4-space indent until the next item or
// the block dedents to a new top-level (0-indent) key.
function findActiveWorkItem(raw, refId) {
  if (!refId) return null;
  const lines = raw.split(/\r?\n/);
  const start = lines.findIndex((l) => /^active_work_items:\s*$/.test(l));
  if (start === -1) return null;
  let current = null;
  let match = null;
  for (let i = start + 1; i < lines.length; i += 1) {
    const line = lines[i];
    if (/^\S/.test(line)) break; // dedented out of the active_work_items block
    const itemStart = line.match(/^ {2}-\s*ref_id:\s*(.+?)\s*$/);
    if (itemStart) {
      current = { ref_id: itemStart[1].replace(/^["']|["']$/g, ''), phase: null, status: null };
      if (current.ref_id === refId) match = current;
      continue;
    }
    if (!current) continue;
    const phaseMatch = line.match(/^ {4}phase:\s*(.+?)\s*$/);
    if (phaseMatch) current.phase = phaseMatch[1].replace(/^["']|["']$/g, '');
    const statusMatch = line.match(/^ {4}status:\s*(.+?)\s*$/);
    if (statusMatch) current.status = statusMatch[1].replace(/^["']|["']$/g, '');
  }
  return match;
}

// readTicks(limit) -> last <limit> LOOP_TICKS.jsonl rows shaped like a tick
// (role + scope present as strings), newest first (dev-progress-hub
// Spec-AC-01/03). Reuses readJsonl(), which already try/catches per line and
// drops anything JSON.parse can't read — a malformed line is dropped BEFORE
// the slice, so it can never occupy one of the <limit> slots regardless of
// where in the file it sits.
function readTicks(limit) {
  const rows = readJsonl('docs/ai/LOOP_TICKS.jsonl')
    .filter((r) => r && typeof r === 'object' && (r.type === undefined || r.type === 'tick' || r.type === 'recovery'))
    // Legacy producers (the retired shell loop runner, STATE_FALLBACK schema) emit
    // tick rows WITHOUT role/scope — normalize to placeholders rather than
    // dropping supported records (PR #167 Codex P2).
    .map((r) => ({
      ...r,
      role: typeof r.role === 'string' ? r.role : '(legacy tick)',
      scope: typeof r.scope === 'string' ? r.scope : '(unknown)',
    }));
  return rows.slice(-limit).reverse();
}

// A code review report by its name; docs/ai/reviews also holds logs, scripts
// and usage files (spec-untrue-reports D3).
const REVIEW_REPORT = /^review.*\.md$/i;

// Evidence links: newest validation report / review file naming the ref.
function evidenceFor(ref, dir, name = /./) {
  const abs = path.join(ROOT, dir);
  let files = [];
  try {
    files = fs.readdirSync(abs, { withFileTypes: true })
      .filter((entry) => entry.isFile() && entry.name.includes(ref) && name.test(entry.name))
      .map((entry) => `${dir}/${entry.name}`)
      .filter((rel) => (!TRACKED || TRACKED.has(rel)))
      .sort();
  } catch { return null; }
  return files.length ? files[files.length - 1] : null;
}

function esc(s) {
  return String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

// readReleaseMembers(body) -> array of work-item ref strings from a release
// doc's ADDITIVE frontmatter `links.members` list (Spec-AC-05, token-economics
// end-to-end). Backward compatible: a release with no `members:` key (e.g.
// REL-0001) yields [] and every one of its items takes the close-month
// fallback path. Supports both inline (`members: [a, b]`) and block
// (`members:\n  - a\n  - b`) YAML list forms; line-discipline parse, no YAML
// library (docs/TECHNOLOGY.md), same house style as lib/pricing.mjs.
function readReleaseMembers(body) {
  const norm = body.replace(/\r\n?/g, '\n');
  const fm = norm.match(/^---\n([\s\S]*?)\n---/);
  if (!fm) return [];
  const lines = fm[1].split('\n');
  const linksIdx = lines.findIndex((l) => /^links:\s*$/.test(l));
  if (linksIdx === -1) return [];
  let membersIdx = -1;
  for (let i = linksIdx + 1; i < lines.length; i += 1) {
    if (/^\S/.test(lines[i])) break; // dedented out of the links: block
    if (/^ {2}members:/.test(lines[i])) { membersIdx = i; break; }
  }
  if (membersIdx === -1) return [];
  const inline = lines[membersIdx].match(/^ {2}members:\s*\[(.*)\]\s*$/);
  if (inline) {
    return inline[1].split(',').map((s) => s.trim().replace(/^["']|["']$/g, '')).filter(Boolean);
  }
  const members = [];
  for (let i = membersIdx + 1; i < lines.length; i += 1) {
    const m = lines[i].match(/^ {4}-\s*(.+?)\s*$/);
    if (!m) break;
    members.push(m[1].replace(/^["']|["']$/g, ''));
  }
  return members;
}

// tokensByRef(metrics) -> Map<ref_id, integer token total>, summing valid
// usage_total_tokens markers (extractUsageTotal, the SAME shared grammar
// metrics-flush/metrics-report use) across every run of every METRICS entry
// for that ref. A ref with NO valid marker anywhere is absent from the map
// (decorate() reads that absence as null — never a fabricated zero).
function tokensByRef(metrics) {
  const map = new Map();
  for (const m of metrics) {
    if (!m.ref_id) continue;
    let sum = 0;
    let any = false;
    for (const r of m.agent_runs ?? []) {
      const t = extractUsageTotal(r.note);
      if (t !== null) { sum += t; any = true; }
    }
    if (any) map.set(m.ref_id, (map.get(m.ref_id) ?? 0) + sum);
  }
  return map;
}

function buildModel() {
  const identity = resolveProjectIdentity(ROOT, { committedDataRel: 'docs/ai/overview-data.json' });
  identityNotes = identity.notes;
  const docs = scanDocs();
  // spec-open-work-age D3: one git-history read per run, never per document.
  const history = readDocHistory(ROOT, [...SCAN_DIRS, SPEC_DIR]);
  ageNote = history.note;
  const events = readJsonl('docs/ai/EVENTS.jsonl');
  const metrics = readJsonl('docs/ai/METRICS.jsonl');
  let state = readState();
  // spec-close-ceremony-sweep Spec-AC-23 (TEST-556): docs/ai/STATE.yaml is a
  // gitignored, ONE-MACHINE file (M8 measured the committed
  // overview-data.json baking in exactly that: current_focus/in_flight from
  // whichever machine last regenerated it locally). A TRACKED artefact must
  // never carry a value derived from an untracked input, so gate the whole
  // state object here, ONCE — every downstream read (waiting_on_you,
  // current_focus, in_flight) goes through this single variable.
  const stateIsTracked = !TRACKED || TRACKED.has('docs/ai/STATE.yaml');
  state = stateIsTracked ? state : null;
  const ticks = readTicks(5);
  // in_flight (dev-progress-hub Spec-AC-01/02): built ONCE here and consumed
  // by both renderHtml() and the overview-data.json write below — a single
  // model field feeding two renderers, so they cannot drift out of sync
  // (Spec-AC-04 SEAM). null (graceful omission) unless there is a real
  // current focus AND at least one parseable recent tick. spec-dispatch-
  // state-sweep D3: a SECOND, independent input — a closed ride (the focus
  // work item's own phase is `closed`, per state.mjs clear-focus) reads as
  // null too, even if some OTHER field of current_focus were somehow still
  // populated — two inputs rather than one, because the symptom the owner
  // reads (a closed ride shown in-flight) is worth a belt and braces.
  const inFlight = (state && state.focus_ref && state.focus_phase !== 'closed' && ticks.length > 0) ? {
    focus: { ref: state.focus_ref, type: state.focus_type, phase: state.focus_phase },
    strategy: state.strategy,
    worktree: { recommendation: state.worktree_recommendation, user_decision: state.worktree_user_decision },
    validation_status: state.validation_status,
    review_status: state.review_status,
    ticks: ticks.map((t) => ({
      tick: t.tick ?? null,
      role: t.role,
      scope: t.scope,
      duration_seconds: typeof t.duration_seconds === 'number' ? t.duration_seconds : null,
      harness_version: t.harness_version ?? null,
    })),
  } : null;

  const closedAt = new Map();
  for (const e of events) {
    if (e.event === 'work_item_closed' && e.ref && e.ts) closedAt.set(e.ref, e.ts.slice(0, 10));
    if (e.event === 'doc_lifecycle' && e.payload && e.payload.to === 'done' && e.ref && e.ts
        && !closedAt.has(e.ref)) closedAt.set(e.ref, e.ts.slice(0, 10));
  }
  const effort = new Map();
  for (const m of metrics) {
    if (!m.ref_id) continue;
    const secs = (m.agent_runs ?? []).reduce((a, r) => a + (r.duration_seconds || 0), 0);
    effort.set(m.ref_id, (effort.get(m.ref_id) || 0) + secs);
  }
  const tokens = tokensByRef(metrics);
  const specs = docs.filter(d => d.dir === SPEC_DIR);
  const specsByRef = new Map();
  for (const d of specs) {
    // A spec's frontmatter id is usually the work-item slug/ref it serves.
    if (d.id) specsByRef.set(d.id, d.path);
  }
  // Fallback join: spec filenames carry the work-item slug
  // (SPEC-0041-spec-loop-ceremony-aware-dispatch.md serves loop-ceremony-aware-dispatch).
  const specByFilename = ref => {
    const hit = specs.find(d => d.file.includes(ref));
    return hit ? hit.path : null;
  };

  const items = docs.filter(d => eligibleIntake(d.path) && d.dir !== 'docs/releases');
  const placement = checkoutPlacement(ROOT, docs, TRACKED);
  for (const [rel, entry] of placement.placements) if (!rel.startsWith('docs/releases/') && !items.some(doc => doc.path === rel)) {
    const file = path.basename(rel);
    items.push({ id: file.replace(/\.md$/, ''), file, title: file, path: rel, dir: path.dirname(rel), status: entry.group });
    entry.origin = 'index-unavailable-document';
  }
  const decorate = d => {
    const ref = d.id ?? d.file.replace(/\.md$/, '');
    const closeKey = [...closedAt.keys()].find(k => k === d.id || d.file.startsWith(k) || k === d.file.replace(/\.md$/, ''));
    const done = placement.placements.get(d.path)?.group === 'done' || d.dir === 'docs/releases' && d.status === 'done';
    return {
      ref,
      title: d.title ?? d.file,
      type: d.type ?? d.dir.split('/')[1],
      status: d.status ?? 'unknown',
      documentStatus: placement.placements.get(d.path)?.group ?? null,
      statusOrigin: placement.placements.get(d.path)?.origin ?? null,
      path: d.path,
      closed_on: (placement.placements.get(d.path)?.group === 'done' || d.dir === 'docs/releases' && d.status === 'done') && closeKey ? closedAt.get(closeKey) : null,
      // null = not measured, never 0 (spec-untrue-reports D2)
      agent_minutes: effort.get(ref) > 0 ? Math.round(effort.get(ref) / 60) : null,
      token_total: tokens.has(ref) ? tokens.get(ref) : null,
      spec: specsByRef.get(ref) ?? specByFilename(ref),
      validation: evidenceFor(ref, 'docs/ai/reports'),
      review: evidenceFor(ref, 'docs/ai/reviews', REVIEW_REPORT),
      age: docAge(history, d.path, { status: done ? 'done' : d.status, prs: d.prs ?? [] }),
    };
  };

  const delivered = items.filter(d => placement.placements.get(d.path)?.group === 'done').map(decorate)
    .sort((a, b) => String(b.closed_on ?? '').localeCompare(String(a.closed_on ?? '')));
  const inProgress = items.filter(d => placement.placements.get(d.path)?.group === 'active').map(decorate);
  const drafts = items.filter(d => placement.placements.get(d.path)?.group === 'draft').map(decorate);
  const localDrafts = items.filter(d => placement.placements.get(d.path)?.group === 'local-draft').map(decorate);
  const releaseDocs = docs.filter(d => d.dir === 'docs/releases');
  const releases = releaseDocs.map(decorate);

  // Spec-AC-05: group Delivered by release membership (additive frontmatter
  // links.members), close-month fallback for items no release names. Reads
  // each release doc's raw body again (scanDocs() keeps only parsed fields).
  const releaseMembership = new Map(); // ref -> {id, title, path}
  for (const d of releaseDocs) {
    let body;
    try { body = fs.readFileSync(path.join(ROOT, d.path), 'utf8'); } catch { continue; }
    for (const member of readReleaseMembers(body)) {
      if (!releaseMembership.has(member)) {
        releaseMembership.set(member, { id: d.id ?? d.file, title: d.title ?? d.id ?? d.file, path: d.path });
      }
    }
  }
  const groups = new Map(); // key -> {key, kind, label, ref, path, items}
  for (const d of delivered) {
    const rel = releaseMembership.get(d.ref);
    if (rel) {
      const key = `release:${rel.id}`;
      if (!groups.has(key)) groups.set(key, { key, kind: 'release', label: rel.title, ref: rel.id, path: rel.path, items: [] });
      groups.get(key).items.push(d);
    } else {
      const month = d.closed_on ? d.closed_on.slice(0, 7) : 'undated';
      const key = `month:${month}`;
      if (!groups.has(key)) groups.set(key, { key, kind: 'month', label: month === 'undated' ? 'Undated' : month, items: [] });
      groups.get(key).items.push(d);
    }
  }
  const releaseGroups = [...groups.values()].filter(g => g.kind === 'release').sort((a, b) => a.label.localeCompare(b.label));
  const monthGroups = [...groups.values()].filter(g => g.kind === 'month').sort((a, b) => b.label.localeCompare(a.label));
  const deliveredGroups = [...releaseGroups, ...monthGroups];

  // spec-product-doc-on-every-path D7: one row per delivered user-visible capability.
  let coverage = [];
  try { coverage = productCoverage(ROOT); } catch { coverage = []; }
  // spec-product-doc-translations D6: present only when translations are on.
  let tcov = null;
  try { tcov = translationCoverage(ROOT); } catch { tcov = null; }

  const tokensTotal = delivered.reduce((a, d) => a + (d.token_total ?? 0), 0);

  return {
    generatedAt: new Date().toISOString(),
    project: identity.name,
    age_basis: { available: history.available, reference: 'HEAD commit date (UTC)', head_date: history.headDate, note: history.note },
    index: { health: placement.health, origin: placement.origin, differences: placement.differences, tracking: placement.tracking },
    drafts,
    local_drafts: localDrafts,
    counts: { drafts: drafts.length, delivered: delivered.length, in_progress: inProgress.length, releases: releases.length, tokens_total: tokensTotal },
    waiting_on_you: state && state.human_required
      ? { question: state.human_question, focus: state.focus_ref }
      : null,
    current_focus: state ? { ref: state.focus_ref, type: state.focus_type } : null,
    in_flight: inFlight,
    in_progress: inProgress,
    delivered,
    delivered_groups: deliveredGroups,
    releases,
    productCoverage: coverage,
    ...(tcov ? { translationCoverage: tcov } : {}),
  };
}

// spec-open-work-age D3: `created <date> · open for <n> days` for open work,
// `created <date> · realized <date> (<n> days)` for realized work; a null
// boundary reads `unknown`.
function ageText(it) {
  const a = it.age;
  if (!a) return null;
  const days = n => `${n} day${n === 1 ? '' : 's'}`;
  const created = `created ${esc(a.created ?? 'unknown')}`;
  if (it.documentStatus === 'done' || it.status === 'done') {
    return `${created} · realized ${esc(a.realized ?? 'unknown')}${a.days_to_realize != null ? ` (${days(a.days_to_realize)})` : ''}`;
  }
  return a.open_for_days != null ? `${created} · open for ${days(a.open_for_days)}` : created;
}

function itemCard(it) {
  const noTime = it.documentStatus === 'done' && !it.path.startsWith('docs/releases/') ? 'agent time not measured' : null;
  const meta = [
    ageText(it),
    it.closed_on ? `delivered ${esc(it.closed_on)}` : null,
    it.agent_minutes != null ? `${it.agent_minutes} min agent time` : noTime,
    it.token_total != null ? `${it.token_total} tokens` : null,
    esc(it.type),
  ].filter(Boolean).join(' · ');
  const links = [
    ['request', it.path],
    ['spec', it.spec],
    ['validation evidence', it.validation],
    ['code review', it.review],
  ].filter(([, p]) => p)
    .map(([label, p]) => `<a href="../../${esc(p)}">${label}</a>`)
    .join(' · ');
  return `<li><strong>${esc(it.title)}</strong><br><span class="meta">${meta}</span><br><span class="links">${links}</span></li>`;
}

// inFlightSection(model) -> "In flight now" HTML, or '' when in_flight is
// null (dev-progress-hub Spec-AC-01/02): current focus (ref/type/phase),
// strategy/worktree/validation/review chips, and the last 5 ticks
// (already newest-first from readTicks()) as a compact table.
function inFlightSection(model) {
  const f = model.in_flight;
  if (!f) return '';
  const chips = [
    f.strategy ? `strategy: ${esc(f.strategy)}` : null,
    f.worktree && f.worktree.recommendation
      ? `worktree: ${esc(f.worktree.recommendation)}${f.worktree.user_decision ? ` / ${esc(f.worktree.user_decision)}` : ''}`
      : null,
    f.validation_status ? `validation: ${esc(f.validation_status)}` : null,
    f.review_status ? `review: ${esc(f.review_status)}` : null,
  ].filter(Boolean).map((c) => `<span class="chip">${c}</span>`).join('');
  const rows = f.ticks.map((t) => `<tr><td>${esc(t.tick)}</td><td>${esc(t.role)}</td><td>${esc(t.scope)}</td><td>${t.duration_seconds ?? ''}</td><td>${esc(t.harness_version)}</td></tr>`).join('\n');
  return `<section><h2>In flight now</h2>
<p><strong>${esc(f.focus.ref)}</strong> <span class="meta">${esc(f.focus.type)}${f.focus.phase ? ` · ${esc(f.focus.phase)}` : ''}</span></p>
<div class="chips">${chips}</div>
<table class="ticks"><thead><tr><th>Tick</th><th>Role</th><th>Scope</th><th>Duration (s)</th><th>Harness version</th></tr></thead><tbody>
${rows}
</tbody></table>
</section>`;
}

function renderHtml(model) {
  const waiting = model.waiting_on_you
    ? `<section class="alert"><h2>Waiting on you</h2><p>${esc(model.waiting_on_you.question ?? 'A decision is required.')}${model.waiting_on_you.focus ? ` <span class="meta">(scope: ${esc(model.waiting_on_you.focus)})</span>` : ''}</p></section>`
    : '';
  const inFlight = inFlightSection(model);
  const inProg = model.in_progress.length
    ? `<section><h2>In progress (${model.in_progress.length})</h2><ul>${model.in_progress.map(itemCard).join('\n')}</ul></section>`
    : '<section><h2>In progress</h2><p class="meta">Nothing in flight.</p></section>';
  const drafts = `<section><h2>Drafts (${model.drafts.length})</h2><ul>${model.drafts.map(itemCard).join('\n')}</ul></section>`;
  const localDrafts = model.local_drafts.length
    ? `<section><h2>Local drafts (${model.local_drafts.length})</h2><ul>${model.local_drafts.map(itemCard).join('\n')}</ul></section>`
    : '';
  const indexHealth = model.index.health !== 'valid' ? `<p class="meta">Document index: ${esc(model.index.health)} · ${esc(model.index.origin)}</p>` : '';
  const delivered = model.delivered.length
    ? `<section><h2>Delivered (${model.delivered.length})</h2>${model.delivered_groups.map(g => `<h3>${esc(g.label)}</h3><ul>${g.items.map(itemCard).join('\n')}</ul>`).join('\n')}</section>`
    : '<section><h2>Delivered</h2><p class="meta">Nothing delivered yet.</p></section>';
  const releases = model.releases.length
    ? `<section><h2>Releases</h2><ul>${model.releases.map(itemCard).join('\n')}</ul></section>`
    : '';
  const cov = model.productCoverage || [];
  const covCount = (st) => cov.filter(r => r.status === st).length;
  const coverage = cov.length
    ? `<section><h2>Product doc coverage (${cov.length} capabilities: ${covCount('documented')} documented, ${covCount('skipped')} skipped, ${covCount('missing')} missing)</h2><table class="ticks"><thead><tr><th>Capability</th><th>Status</th><th>Product doc or reason</th><th>Delivered by</th></tr></thead><tbody>${cov.map(r => `<tr><td>${esc(r.capability)}</td><td>${esc(r.status)}</td><td>${esc(r.path ?? r.reason ?? '')}</td><td>${esc(r.refs.join(', '))}</td></tr>`).join('')}</tbody></table></section>`
    : '<section><h2>Product doc coverage</h2><p class="meta">No delivered user-visible work items.</p></section>';
  const tcov = model.translationCoverage;
  const translations = tcov
    ? `<section><h2>Translation coverage (canonical ${esc(tcov.canonicalLang)}: ${tcov.languages.map(l => `${esc(l)} ${tcov.summary[l].current} current, ${tcov.summary[l].stale} stale, ${tcov.summary[l].missing} missing`).join('; ')})</h2>${tcov.docs.length ? `<table class="ticks"><thead><tr><th>Product doc</th>${tcov.languages.map(l => `<th>${esc(l)}</th>`).join('')}</tr></thead><tbody>${tcov.docs.map(d => `<tr><td>${esc(d.path)}</td>${tcov.languages.map(l => `<td>${esc(d.langs[l])}</td>`).join('')}</tr>`).join('')}</tbody></table>` : '<p class="meta">No product docs.</p>'}</section>`
    : '';
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(model.project)} — Project Overview</title>
<style>
  :root { color-scheme: light dark; --fg: #1c1c1c; --bg: #ffffff; --muted: #6b6b6b; --line: #e3e3e3; --accent: #0b62d6; --alert-bg: #fff4e0; }
  @media (prefers-color-scheme: dark) { :root { --fg: #e8e8e8; --bg: #161616; --muted: #9a9a9a; --line: #333; --accent: #6fb0ff; --alert-bg: #3a2c10; } }
  body { margin: 0 auto; max-width: 60rem; padding: 2rem 1.25rem 4rem; font: 16px/1.55 system-ui, sans-serif; color: var(--fg); background: var(--bg); }
  h1 { font-size: 1.6rem; margin-bottom: .25rem; }
  h2 { font-size: 1.15rem; border-bottom: 1px solid var(--line); padding-bottom: .3rem; margin-top: 2rem; }
  .meta { color: var(--muted); font-size: .85rem; }
  .counts { display: flex; gap: 1.5rem; margin: 1rem 0; flex-wrap: wrap; }
  .counts div { border: 1px solid var(--line); border-radius: .5rem; padding: .6rem 1.1rem; }
  .counts b { font-size: 1.4rem; display: block; }
  ul { list-style: none; padding: 0; }
  li { border: 1px solid var(--line); border-radius: .5rem; padding: .7rem .9rem; margin: .5rem 0; }
  a { color: var(--accent); text-decoration: none; }
  a:hover { text-decoration: underline; }
  .links { font-size: .85rem; }
  .alert { background: var(--alert-bg); border-radius: .5rem; padding: .2rem 1rem .8rem; margin-top: 1.5rem; }
  .chips { display: flex; gap: .5rem; flex-wrap: wrap; margin: .5rem 0 1rem; }
  .chip { border: 1px solid var(--line); border-radius: 999px; padding: .2rem .7rem; font-size: .8rem; color: var(--muted); }
  table.ticks { border-collapse: collapse; width: 100%; font-size: .85rem; }
  table.ticks th, table.ticks td { border-bottom: 1px solid var(--line); padding: .35rem .5rem; text-align: left; }
</style>
</head>
<body>
<h1>${esc(model.project)} — Project Overview</h1>
<p class="meta">Generated ${esc(model.generatedAt)} · regenerate with <code>node .aai/scripts/generate-overview.mjs</code></p>
<div class="counts">
  <div><b>${model.counts.delivered}</b>delivered</div>
  <div><b>${model.counts.in_progress}</b>in progress</div>
  <div><b>${model.counts.releases}</b>releases</div>
  <div><b>${model.counts.tokens_total}</b>agent tokens (delivered)</div>
</div>
${waiting}
${inFlight}
${indexHealth}
${drafts}
${localDrafts}
${inProg}
${delivered}
${coverage}${translations ? `\n${translations}` : ''}
${releases}
</body>
</html>
`;
}

function main() {
  const args = parseArgs(process.argv);
  const model = buildModel();
  for (const note of identityNotes) console.error(`generate-overview: ${note}`);
  if (ageNote) console.error(`generate-overview: NOTE ${ageNote}`);
  const dataPath = path.join(ROOT, 'docs/ai/overview-data.json');
  fs.writeFileSync(dataPath, `${JSON.stringify(model, null, 2)}\n`);
  if (!args.dataOnly) {
    const htmlPath = path.resolve(ROOT, args.outputPath);
    fs.writeFileSync(htmlPath, renderHtml(model));
    console.log(`overview: ${model.counts.delivered} delivered, ${model.counts.in_progress} in progress`);
    console.log(`- ${path.relative(ROOT, htmlPath)}`);
  }
  console.log(`- docs/ai/overview-data.json`);
}

runMain(() => main());

// product-doc-decision.mjs — the ONE implementation of the product-doc
// decision (spec-product-doc-on-every-path D1-D3, D5, D6). A user-visible work
// item cannot close without a product doc change or a recorded skip, whichever
// entrypoint shipped it: close-work-item.mjs and product-doc-check.mjs both
// call evaluateDecision() so the check and the close give the same verdict for
// the same tree.
//
//   readDecision(primaryFm, specFm)   -> the decided/undecided/legacy reading
//   parseProductDoc(raw)              -> { kind: path | skip | undecided, ... }
//   scopeFiles({ root, ref, commits,
//     primaryFm, specFm })            -> { files, note, notes, sources }  (never throws)
//   globToRegExp(glob)                -> RegExp over a POSIX relative path
//   evaluateDecision({...})           -> { verdict, state, userVisible, ... }
//   userVisiblePathsFromConfig(root)  -> { globs, note }  ([] when unset)
//   productCoverage(root)             -> [{ capability, refs, status, path, reason }]
//
// Node stdlib plus the shared doc/config libs only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { DOMAIN_SLUG_RE, parseFrontmatter, slugFamilyForPath } from './docs-model.mjs';
import { scanAuditDocs, loadConfig, readEvents } from './docs-audit-core.mjs';
import { loadProjectConfig } from './project-config.mjs';
import { findBlock, fieldRe, fieldSpan, readScalar, unquoteScalar } from './state-engine.mjs';
import { splitLines } from './state-core.mjs';
import { indexedTranslationConfig, evaluateTranslations } from './product-translations.mjs';
import { mainRef } from './stranded-intakes.mjs';

export const PRODUCT_TEMPLATE_PATH = '.aai/templates/PRODUCT_TEMPLATE.md';

const PRODUCT_DOC_PATH_RE = /^docs\/product\/[^/]+\.md$/;
const SKIP_RE = /^skip\s*[—–:-]\s*(\S.*)$/i;

const unquote = (v) => String(v ?? '').trim().replace(/^["']|["']$/g, '').trim();

// A frontmatter value that records a user_visible decision: true or false.
function decidedBool(v) {
  const s = unquote(v).toLowerCase();
  if (s === 'true') return true;
  if (s === 'false') return false;
  return null;
}

// parseProductDoc(raw) -> { kind: 'path', path } | { kind: 'skip', reason } |
// { kind: 'undecided' }. A path outside docs/product/, an empty skip reason,
// `undecided` and an absent value are all undecided.
export function parseProductDoc(raw) {
  const v = unquote(raw);
  if (v === '') return { kind: 'undecided' };
  const skip = v.match(SKIP_RE);
  if (skip) return { kind: 'skip', reason: skip[1].trim() };
  if (PRODUCT_DOC_PATH_RE.test(v)) return { kind: 'path', path: v };
  return { kind: 'undecided' };
}

// readDecision(primaryFm, specFm) -> { state, userVisible, capability,
// productDoc }. For each field the spec's value wins when it is decided, else
// the primary doc's. Capability: the primary doc's, else the spec's, else the
// primary doc's id.
export function readDecision(primaryFm, specFm) {
  const p = primaryFm || {};
  const s = specFm || {};
  const hasKey = (fm) => Object.prototype.hasOwnProperty.call(fm, 'user_visible');
  let state;
  let userVisible = null;
  if (!hasKey(p) && !hasKey(s)) {
    state = 'legacy';
  } else {
    const fromSpec = decidedBool(s.user_visible);
    const fromPrimary = decidedBool(p.user_visible);
    userVisible = fromSpec !== null ? fromSpec : fromPrimary;
    state = userVisible === null ? 'undecided' : 'decided';
  }
  const specDoc = parseProductDoc(s.product_doc);
  const productDoc = specDoc.kind !== 'undecided' ? specDoc : parseProductDoc(p.product_doc);
  const cap = unquote(p.capability) || unquote(s.capability) || unquote(p.id);
  return { state, userVisible, capability: cap, productDoc };
}

const git = (root, args) =>
  execFileSync('git', ['-c', 'core.quotePath=false', ...args], {
    cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
  });

const cleanList = (out) => out.split('\n').map((f) => f.trim()).filter(Boolean);

// One delivery commit's own file list. A merge commit lists its diff against
// the first parent (the whole merged branch); an unresolvable sha is skipped
// with a note.
function commitFiles(root, sha, notes) {
  try {
    if (!/^[0-9A-Za-z][\w./^~@{}-]*$/.test(sha)) throw new Error('not a revision');
    git(root, ['rev-parse', '--verify', '--quiet', `${sha}^{commit}`]);
    return cleanList(git(root, ['show', '--name-only', '--format=', '-m', '--first-parent', sha]));
  } catch {
    notes.push(`delivery commit "${sha}" does not resolve and is skipped`);
    return [];
  }
}

const linkCommits = (fm) => {
  const c = fm && typeof fm === 'object' && fm.links && typeof fm.links === 'object' ? fm.links.commits : null;
  return Array.isArray(c) ? c.map((x) => String(x).trim()).filter(Boolean) : [];
};

const PATH_TOKEN_RE = /^[A-Za-z0-9_.@+][A-Za-z0-9_.@+-]*(\/[A-Za-z0-9_.@+-]+)*$/;
const RANGE_TOKEN_RE = /^[A-Za-z0-9_@+/][^\s]*?\.\.\.?[^\s.][^\s]*$/;

// The staged in-scope list SKILL_PR builds before the delivery commit.
function stagedFiles(root) {
  try {
    const staged = git(root, ['diff', '--cached', '--name-only']).split('\n');
    return staged;
  } catch {
    return [];
  }
}

// The STATE code_review.scope tokens for `ref`: { files, pathList }, empty
// unless STATE's current_focus.ref_id equals it. Each token is a repo-relative
// path (a file), an `A..B` / `A...B` range (that range's `git diff
// --name-only`) or ignored. pathList: at least one path token and no range.
function stateScopeFiles(root, ref, notes) {
  const none = { files: [], pathList: false };
  let lines;
  try {
    lines = splitLines(fs.readFileSync(path.join(root, 'docs/ai/STATE.yaml'), 'utf8')).lines;
  } catch { return none; }
  const focus = readScalar(lines, 'current_focus', 'ref_id');
  if (focus == null || unquoteScalar(focus) !== ref) return none;
  const block = findBlock(lines, 'code_review');
  if (!block) return none;
  const body = lines.slice(block.start + 1, block.end);
  const re = fieldRe(2, 'scope');
  const at = body.findIndex((l) => re.test(l));
  if (at === -1) return none;
  const inline = body[at].slice(body[at].indexOf(':') + 1).trim();
  const folded = /^[>|][+-]?\d*$/.test(inline);
  const text = folded
    ? body.slice(at + 1, at + fieldSpan(body, at, 2)).join(' ')
    : (inline === 'null' ? '' : unquoteScalar(inline));
  const files = [];
  let paths = 0;
  let ranges = 0;
  for (const tok of text.split(/\s+/).filter(Boolean)) {
    if (tok.startsWith('-')) continue;
    if (RANGE_TOKEN_RE.test(tok)) {
      ranges += 1;
      try {
        files.push(...cleanList(git(root, ['diff', '--name-only', tok, '--'])));
      } catch {
        notes.push(`STATE code_review.scope range "${tok}" does not resolve and is skipped`);
      }
    } else if (PATH_TOKEN_RE.test(tok) && !tok.split('/').includes('..') && !tok.split('/').includes('.')) {
      files.push(tok);
      paths += 1;
    }
  }
  return { files, pathList: paths > 0 && ranges === 0 };
}

// The branch's own committed file list since its fork point from the main
// ref (`git diff --name-only <merge-base> HEAD`): committed content only, never
// the working tree. [] plus a NOTE when no main ref or merge base resolves.
function branchFiles(root, notes) {
  const ref = mainRef(root);
  if (!ref) {
    notes.push('no main ref (origin/HEAD, origin/main or main); the branch commits were not read');
    return [];
  }
  try {
    const base = git(root, ['merge-base', ref, 'HEAD']).trim();
    return cleanList(git(root, ['diff', '--name-only', base, 'HEAD', '--']));
  } catch {
    notes.push(`no merge base between ${ref} and HEAD; the branch commits were not read`);
    return [];
  }
}

// indexedPaths(root, rels) -> the Set of `rels` present in the git index, or
// null when the index cannot be read.
function indexedPaths(root, rels) {
  if (rels.length === 0) return new Set();
  try {
    return new Set(cleanList(git(root, ['ls-files', '--cached', '--', ...rels])));
  } catch {
    return null;
  }
}

// scopeFiles({ root, ref, commits, primaryFm, specFm }) -> { files, note, notes,
// sources } (Amendment 2). `files` is the UNION of the scope's own file lists
// and never a working-tree or untracked listing: the delivery commits' own
// file lists (`commits` plus both docs' links.commits), STATE
// code_review.scope when current_focus.ref_id is `ref` (for a path list also
// the branch's own commits since its fork point,
// spec-product-doc-check-scope-edges D2), and the staged in-scope list. `files` is null
// when the union is empty; `notes` then ends with the fallback note (D2 takes
// the existence fallback). Nothing throws.
export function scopeFiles(opts) {
  const { root, ref } = opts || {};
  const notes = [];
  const sources = [];
  try {
    const commits = [...new Set([
      ...((opts && opts.commits) || []).map((c) => String(c)),
      ...linkCommits(opts && opts.primaryFm),
      ...linkCommits(opts && opts.specFm),
    ])];
    const staged = stagedFiles(root);
    const committed = commits.flatMap((sha) => commitFiles(root, sha, notes));
    const fromState = stateScopeFiles(root, ref, notes);
    const branch = fromState.pathList ? branchFiles(root, notes) : [];
    if (committed.length > 0) sources.push(`delivery commit(s): ${commits.join(', ')}`);
    if (fromState.files.length > 0) sources.push('STATE code_review.scope');
    if (branch.length > 0) sources.push('branch commits since the fork point');
    if (staged.some((f) => f.trim())) sources.push('staged index');
    const files = [...new Set([...committed, ...fromState.files, ...branch, ...staged].map((f) => f.trim()).filter(Boolean))].sort();
    if (files.length === 0) {
      notes.push(`no scope file list is determinable (no delivery commit, no STATE scope for ${ref}, nothing staged); falling back to whether the product doc exists`);
      return { files: null, note: notes.join('; '), notes, sources };
    }
    return { files, note: notes.length ? notes.join('; ') : null, notes, sources };
  } catch (err) {
    const msg = `the scope file list failed: ${String(err?.message ?? err).split('\n')[0]}; falling back to whether the product doc exists`;
    return { files: null, note: msg, notes: [msg], sources };
  }
}

// globToRegExp(glob): `**` any number of path segments, `*` any characters
// within one segment, `?` one character; everything else literal.
export function globToRegExp(glob) {
  let out = '';
  const g = String(glob);
  for (let i = 0; i < g.length; i += 1) {
    const c = g[i];
    if (c === '*') {
      if (g[i + 1] === '*') {
        if (g[i + 2] === '/') { out += '(?:.*/)?'; i += 2; } else { out += '.*'; i += 1; }
      } else {
        out += '[^/]*';
      }
    } else if (c === '?') {
      out += '[^/]';
    } else {
      out += c.replace(/[.+^${}()|[\]\\]/g, '\\$&');
    }
  }
  return new RegExp(`^${out}$`);
}

// userVisiblePathsFromConfig(root) -> { globs, note }. Empty when the key or
// the section is absent; a malformed config degrades to no globs plus a NOTE.
export function userVisiblePathsFromConfig(root) {
  let cfg;
  try {
    cfg = loadProjectConfig(root);
  } catch (err) {
    return { globs: [], note: `docs/ai/project-config.yaml could not be read (${err?.message ?? err}); product_docs.user_visible_paths ignored` };
  }
  if (cfg?.status === 'malformed') {
    return { globs: [], note: 'docs/ai/project-config.yaml is malformed; product_docs.user_visible_paths ignored' };
  }
  const list = cfg?.productDocs?.userVisiblePaths;
  return { globs: Array.isArray(list) ? list : [], note: null };
}

const warn = (text) => ({ level: 'WARN', text });
const note = (text) => ({ level: 'NOTE', text });

const refuseText = (ref, capability) =>
  `user-visible scope "${ref}" (capability "${capability}") has no docs/product/** change and no recorded skip reason: write docs/product/${capability}.md from ${PRODUCT_TEMPLATE_PATH}, or record product_doc: skip — <reason> in the spec frontmatter`;
const missingDecisionText = (ref) =>
  `product-doc decision missing: ${ref} records no user_visible decision (set user_visible: true or false in its frontmatter; see .aai/INTAKE_COMMON.md)`;

function result(verdict, decision, findings) {
  return {
    verdict,
    state: decision.state,
    userVisible: decision.userVisible,
    capability: decision.capability,
    productDocPath: decision.productDocPath,
    skipReason: decision.skipReason,
    findings,
  };
}
const pass = (decision, findings) => result('pass', decision, findings);
const refuse = (decision, findings, text) => result('refuse', decision, [...findings, { level: 'REFUSE', text }]);

// evaluateDecision({ ref, primaryFm, specFm, diff, userVisiblePaths, root,
// translations? }): `diff` is a scopeFiles() result ({ files | null, notes }).
// The decision's verdict plus the translation check over the same scope file
// list (spec-product-doc-translations D3): a translation REFUSE makes the
// verdict refuse; the decision's own findings come first. `translations`
// defaults to indexedTranslationConfig(root) (off when unset).
export function evaluateDecision(opts) {
  const base = evaluateCore(opts);
  const tc = opts.translations || indexedTranslationConfig(opts.root);
  const extra = evaluateTranslations({ root: opts.root, files: opts.diff?.files ?? null, tc });
  if (extra.length === 0) return base;
  return {
    ...base,
    verdict: extra.some((f) => f.level === 'REFUSE') ? 'refuse' : base.verdict,
    findings: [...base.findings, ...extra],
  };
}

function evaluateCore({ ref, primaryFm, specFm, diff: rawDiff, userVisiblePaths, root }) {
  const read = readDecision(primaryFm, specFm);
  const decision = {
    state: read.state,
    userVisible: read.userVisible,
    capability: read.capability,
    productDocPath: null,
    skipReason: read.productDoc.kind === 'skip' ? read.productDoc.reason : null,
  };
  const findings = [];
  const unavailable = rawDiff?.files == null;
  const diff = { files: unavailable ? [] : rawDiff.files };
  const diffNotes = Array.isArray(rawDiff?.notes) ? rawDiff.notes : rawDiff?.note ? [rawDiff.note] : [];
  const globs = (userVisiblePaths || []).map(globToRegExp);

  const flagged = decision.userVisible === true ? [] : diff.files.filter((f) => globs.some((re) => re.test(f)));
  if (flagged.length > 0) {
    findings.push({
      level: 'FLAG',
      text: `user-visible path(s) changed but ${ref} is not marked user_visible: true: ${flagged.join(', ')} (product_docs.user_visible_paths)`,
    });
  }

  if (decision.state === 'legacy') return pass(decision, findings);
  if (decision.state === 'undecided') findings.push(warn(missingDecisionText(ref)));
  if (decision.userVisible !== true) return pass(decision, findings);
  if (decision.skipReason) return pass(decision, findings);

  const cap = decision.capability;
  if (!DOMAIN_SLUG_RE.test(cap)) {
    return refuse(decision, findings, `capability "${cap}" is not a valid slug (must match ${DOMAIN_SLUG_RE}) — refusing to resolve a product-doc path from it`);
  }
  const declared = read.productDoc.kind === 'path' ? read.productDoc.path : null;
  const capabilityPath = `docs/product/${cap}.md`;
  const declaredPath = declared;
  const exists = (rel) => fs.existsSync(path.join(root, rel));
  for (const n of diffNotes) findings.push(note(n));
  if (unavailable) {
    if (diffNotes.length === 0) findings.push(note('no scope file list is determinable; falling back to whether the product doc exists'));
    // D2 existence fallback: only the capability or the declared path, never another product doc
    diff.files = [declaredPath, capabilityPath].filter((p, i, a) => p && a.indexOf(p) === i);
  }
  // a path the scope deleted is no product doc: only files that still exist are candidates
  diff.files = diff.files.filter(exists);
  // ...and are still in the index: a staged or committed deletion with a copy left on disk is no product doc
  const indexed = unavailable ? null : indexedPaths(root, [capabilityPath, declaredPath].filter(Boolean));
  if (indexed) diff.files = diff.files.filter((f) => (f !== capabilityPath && f !== declaredPath) || indexed.has(f));
  else if (!unavailable) findings.push(note('the git index could not be read; a deleted product doc still on disk is not detected'));
  // only the capability path or the declared path counts; any other docs/product/*.md never does
  const touched = diff.files.filter((f) => f === capabilityPath || f === declaredPath);
  if (touched.length === 0) return refuse(decision, findings, refuseText(ref, decision.capability));

  decision.productDocPath = declared && touched.includes(declared) ? declared : capabilityPath;
  if (declared === null) {
    findings.push(warn(`product_doc was not decided for "${ref}": record product_doc: ${decision.productDocPath} in the spec frontmatter`));
  }
  return pass(decision, findings);
}

// productCoverage(root) (D7) -> rows { capability, refs, status, path, reason },
// one per capability, sorted by capability. Candidates: non-spec, non-product
// docs that are `status: done` with `user_visible: true`, plus any doc whose
// work_item_closed event carries a product doc path or a skip reason. Status:
// documented (the event's path or docs/product/<capability>.md exists),
// skipped (a skip reason, no doc) or missing.
export function productCoverage(root) {
  const config = loadConfig(root);
  const files = scanAuditDocs(root, { scanExclude: config?.scan_exclude ?? [] });
  const closed = new Map(); // ref -> payload of its last work_item_closed event
  for (const e of readEvents(root)) {
    if (e && e.event === 'work_item_closed' && typeof e.ref === 'string') closed.set(e.ref, e.payload || {});
  }
  const groups = new Map();
  for (const f of files) {
    const family = slugFamilyForPath(f.rel)?.type;
    if (family === 'product') continue;
    let fm;
    try { fm = parseFrontmatter(fs.readFileSync(path.join(root, f.rel), 'utf8')); } catch { continue; }
    if (!fm || !fm.id) continue;
    const payload = closed.get(String(fm.id)) || {};
    const evPath = payload.product_doc_path ? String(payload.product_doc_path) : null;
    const evSkip = payload.product_doc_skip_reason ? String(payload.product_doc_skip_reason) : null;
    // D7: a spec is a capability row only when it was closed as the primary doc (its own close event carries a path or skip reason)
    if ((unquote(fm.type) === 'spec' || f.rel.startsWith('docs/specs/')) && !evPath && !evSkip) continue;
    const delivered = unquote(fm.status) === 'done' && decidedBool(fm.user_visible) === true;
    if (!delivered && !evPath && !evSkip) continue;
    const capability = unquote(fm.capability) || String(fm.id);
    const g = groups.get(capability) || { capability, refs: [], paths: [], reasons: [] };
    g.refs.push(String(fm.id));
    if (evPath) g.paths.push(evPath);
    if (evSkip) g.reasons.push(evSkip);
    groups.set(capability, g);
  }
  const rows = [];
  for (const g of groups.values()) {
    const candidates = [...g.paths, DOMAIN_SLUG_RE.test(g.capability) ? `docs/product/${g.capability}.md` : null].filter(Boolean);
    const docPath = candidates.find((rel) => fs.existsSync(path.join(root, rel))) ?? null;
    const docExists = docPath !== null;
    const skipReason = g.reasons[0] ?? null;
    const status = docExists ? 'documented' : skipReason ? 'skipped' : 'missing';
    rows.push({
      capability: g.capability,
      refs: [...g.refs].sort(),
      status,
      path: docPath,
      reason: status === 'skipped' ? skipReason : null,
    });
  }
  return rows.sort((a, b) => a.capability.localeCompare(b.capability));
}

// product-doc-decision.mjs — the ONE implementation of the product-doc
// decision (spec-product-doc-on-every-path D1-D3, D5, D6). A user-visible work
// item cannot close without a product doc change or a recorded skip, whichever
// entrypoint shipped it: close-work-item.mjs and product-doc-check.mjs both
// call evaluateDecision() so the check and the close give the same verdict for
// the same tree.
//
//   readDecision(primaryFm, specFm)   -> the decided/undecided/legacy reading
//   parseProductDoc(raw)              -> { kind: path | skip | undecided, ... }
//   changedFiles(root, base)          -> { files, note }  (never throws)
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

function resolveBase(root, explicit) {
  const verify = (ref) => {
    try { git(root, ['rev-parse', '--verify', '--quiet', `${ref}^{commit}`]); return true; } catch { return false; }
  };
  if (explicit) return verify(explicit) ? explicit : null;
  try {
    const sym = git(root, ['symbolic-ref', '-q', 'refs/remotes/origin/HEAD']).trim();
    if (sym && verify(sym)) return sym;
  } catch { /* no origin/HEAD */ }
  return verify('origin/main') ? 'origin/main' : null;
}

const mergedNote = (resolved) =>
  `HEAD is already contained in ${resolved} (an already-merged branch); working-tree changes do not decide`;

// changedFiles(root, base) -> { files: string[] | null, note: string | null }.
// null files + a note when the diff cannot be had (D3). Never throws.
export function changedFiles(root, base) {
  try {
    if (git(root, ['rev-parse', '--is-inside-work-tree']).trim() !== 'true') {
      return { files: null, note: 'the root is not a git work tree' };
    }
  } catch {
    return { files: null, note: 'git is unavailable or the root is not a git work tree' };
  }
  const resolved = resolveBase(root, base || null);
  if (!resolved) {
    return { files: null, note: `no base ref resolves (${base || 'origin/HEAD, origin/main'}), so the diff is unavailable` };
  }
  try {
    const head = git(root, ['rev-parse', 'HEAD']).trim();
    const mb = git(root, ['merge-base', 'HEAD', resolved]).trim();
    if (mb === head) return { files: null, note: mergedNote(resolved) };
    const tracked = git(root, ['diff', '--name-only', mb]).split('\n');
    const untracked = git(root, ['ls-files', '--others', '--exclude-standard']).split('\n');
    const files = [...new Set([...tracked, ...untracked].map((f) => f.trim()).filter(Boolean))].sort();
    if (files.length === 0) {
      return { files: null, note: `the diff against ${resolved} is empty (an already-merged branch)` };
    }
    return { files, note: null };
  } catch (err) {
    return { files: null, note: `the diff against ${resolved} failed: ${String(err?.message ?? err).split('\n')[0]}` };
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

// evaluateDecision({ ref, primaryFm, specFm, diff, userVisiblePaths, root })
export function evaluateDecision({ ref, primaryFm, specFm, diff: rawDiff, userVisiblePaths, root }) {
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
  const diff = { files: unavailable ? [] : rawDiff.files, note: rawDiff?.note ?? null };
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
  const exists = (rel) => fs.existsSync(path.join(root, rel));
  let touched;
  if (unavailable) {
    findings.push(note(`the diff was unavailable (${diff.note || 'no reason recorded'}); falling back to whether the product doc exists in the working tree`));
    touched = [declared, `docs/product/${cap}.md`].filter((p, i, a) => p && a.indexOf(p) === i && exists(p));
  } else {
    touched = diff.files.filter((f) => PRODUCT_DOC_PATH_RE.test(f) && exists(f));
  }
  if (touched.length === 0) return refuse(decision, findings, refuseText(ref, decision.capability));

  const sorted = [...touched].sort();
  decision.productDocPath = declared && touched.includes(declared)
    ? declared
    : touched.includes(`docs/product/${cap}.md`) ? `docs/product/${cap}.md` : sorted[0];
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

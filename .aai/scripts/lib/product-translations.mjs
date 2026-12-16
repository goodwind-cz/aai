// product-translations.mjs — the ONE implementation of product-doc
// translations (spec-product-doc-translations D2, D3, D5, D6). A project lists
// `product_docs.translations` in docs/ai/project-config.yaml; every canonical
// docs/product/<capability>.md then has one sibling per language, named by
// `sibling_pattern`, whose frontmatter records the canonical body's hash.
//
//   translationConfig(root)            -> { langs, canonicalLang, pattern, gate, invalid? }  (langs [] = off)
//   indexedTranslationConfig(root)     -> the same from the git index (the gate's config)
//   siblingRel(capability, lang, tc)   -> docs/product/<sibling file name>
//   siblingMatcher(tc)                 -> (rel) => { capability, lang } | null
//   siblingTest(root)                  -> (rel) => boolean  (always false when off)
//   canonicalCapability(rel, tc)       -> the capability of a canonical doc path, or null
//   bodyHash(text)                     -> SHA-256 hex of the body after the frontmatter
//   evaluateTranslations({ root, files, tc }) -> findings [{ level, text }]
//   translationCoverage(root, tc?)     -> per-language coverage, or null when off
//
// Node stdlib plus the shared doc/config libs only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { DOMAIN_SLUG_RE, parseFrontmatter } from './docs-model.mjs';
import { loadProjectConfig, parseProjectConfig, PROJECT_CONFIG_REL, SIBLING_PATTERN_DEFAULT } from './project-config.mjs';

const PRODUCT_DIR = 'docs/product/';
const CANONICAL_RE = /^docs\/product\/([^/]+)\.md$/;
const SLUG_SRC = '[a-z0-9][a-z0-9-]*';
const HEX64_RE = /^[0-9a-f]{64}$/;

const OFF = Object.freeze({ langs: [], canonicalLang: 'en', pattern: SIBLING_PATTERN_DEFAULT, gate: 'enforce' });

const unquote = (v) => String(v ?? '').trim().replace(/^["']|["']$/g, '').trim();

// A malformed config that still names product_docs translations: the gate
// cannot tell what was meant, so it refuses instead of switching off.
const NAMES_TRANSLATIONS_RE = /^product_docs:[ \t]*(?:#.*)?$[\s\S]*?^[ \t]+translations[ \t]*:/m;

// fromParsed(malformed, productDocs, errors, text) -> the translation config.
function fromParsed(malformed, pdIn, errors, text) {
  if (malformed) {
    if (typeof text === 'string' && NAMES_TRANSLATIONS_RE.test(text)) {
      return { ...OFF, invalid: (errors || []).join('; ') || 'malformed' };
    }
    return OFF;
  }
  const pd = pdIn || {};
  const langs = Array.isArray(pd.translations) ? pd.translations : [];
  return {
    langs,
    canonicalLang: pd.canonicalLang || 'en',
    pattern: pd.siblingPattern || SIBLING_PATTERN_DEFAULT,
    gate: pd.translationsGate || 'enforce',
  };
}

// translationConfig(root) -> { langs, canonicalLang, pattern, gate, invalid? }
// from the working tree. Off (langs []) when the file, the section or the key
// is absent, and when the config is malformed (as
// product_docs.user_visible_paths degrades); a malformed config that names
// translations also carries `invalid` (the parse errors).
export function translationConfig(root) {
  let cfg;
  try { cfg = loadProjectConfig(root); } catch { return OFF; }
  if (!cfg) return OFF;
  let text = null;
  if (cfg.status === 'malformed') {
    try { text = fs.readFileSync(path.join(root, PROJECT_CONFIG_REL), 'utf8'); } catch { text = null; }
  }
  return fromParsed(cfg.status === 'malformed', cfg.productDocs, cfg.errors, text);
}

// indexedTranslationConfig(root) -> the same, read from the git index (what
// the change commits), so an unstaged config edit never decides the gate.
// Falls back to the working tree when the config is not in the index or git
// cannot be read.
export function indexedTranslationConfig(root) {
  const text = readIndexed(root, PROJECT_CONFIG_REL);
  if (text === null) return translationConfig(root);
  const r = parseProjectConfig(text);
  return fromParsed(!r.ok, r.productDocs, r.errors, text);
}

export function siblingRel(capability, lang, tc) {
  return PRODUCT_DIR + tc.pattern.replace('{capability}', capability).replace('{lang}', lang);
}

const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

// siblingMatcher(tc) -> (rel) => { capability, lang } | null for a sibling of
// a configured language; always null when translations are off.
export function siblingMatcher(tc) {
  if (!tc || tc.langs.length === 0) return () => null;
  const langAlt = tc.langs.map(escapeRe).join('|');
  const parts = tc.pattern.split(/(\{capability\}|\{lang\})/);
  const order = [];
  const src = parts.map((p) => {
    if (p === '{capability}') { order.push('capability'); return `(${SLUG_SRC})`; }
    if (p === '{lang}') { order.push('lang'); return `(${langAlt})`; }
    return escapeRe(p);
  }).join('');
  const re = new RegExp(`^${escapeRe(PRODUCT_DIR)}${src}$`);
  return (rel) => {
    const m = String(rel ?? '').match(re);
    if (!m) return null;
    const out = {};
    order.forEach((k, i) => { out[k] = m[i + 1]; });
    return out;
  };
}

// siblingTest(root) -> (rel) => true for a sibling file (the D5 skip
// predicate every product-doc lister applies). Always false when off.
export function siblingTest(root) {
  const match = siblingMatcher(translationConfig(root));
  return (rel) => match(rel) !== null;
}

// canonicalCapability(rel, tc) -> the capability of a canonical product doc
// path (top level, a capability slug, not a sibling), else null.
export function canonicalCapability(rel, tc) {
  const m = String(rel ?? '').match(CANONICAL_RE);
  if (!m || !DOMAIN_SLUG_RE.test(m[1])) return null;
  if (siblingMatcher(tc)(rel)) return null;
  return m[1];
}

// bodyHash(text): SHA-256 hex of the body after the closing frontmatter
// `---` line, CRLF normalized to LF, BOM removed; the whole text when there
// is no frontmatter. The frontmatter is excluded because close-work-item.mjs
// stamps delivered_by/updated into it at every close.
export function bodyHash(text) {
  const t = String(text).replace(/^﻿/, '').replace(/\r\n/g, '\n');
  const m = t.match(/^---\n[\s\S]*?\n---(?:\n|$)/);
  const body = m ? t.slice(m[0].length) : t;
  return crypto.createHash('sha256').update(body).digest('hex');
}

const git = (root, args) =>
  execFileSync('git', ['-c', 'core.quotePath=false', ...args], {
    cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1 << 26,
  });

// readIndexed(root, rel) -> the file's content in the git index (after a
// commit or merge the index equals HEAD), or null when it is not there. The
// working tree never decides the gate.
function readIndexed(root, rel) {
  try {
    const text = git(root, ['show', `:${rel}`]);
    return text;
  } catch {
    return null;
  }
}

const missingText = (canonRel, sibRel, lang) =>
  `missing translation: ${canonRel} has no ${lang} translation at ${sibRel} (product_docs.translations); write it in the same change with translation_of, lang and source_sha256 frontmatter`;
const invalidText = (canonRel, sibRel, lang) =>
  `invalid translation: ${sibRel} must carry translation_of: ${path.posix.basename(canonRel)}, lang: ${lang} and the 64-hex source_sha256 of ${canonRel}`;
const staleText = (canonRel, sibRel, src, want) =>
  `stale translation: ${sibRel} was translated from an older ${canonRel} (source_sha256 ${src.slice(0, 12)} != ${want.slice(0, 12)}); re-translate it from the current ${canonRel} in the same change`;

// translationProblem(canonRel, sibRel, lang, sib, want) -> the finding text
// for an existing sibling, or null when it is current.
export function translationProblem(canonRel, sibRel, lang, sib, want) {
  let fm;
  try { fm = parseFrontmatter(sib) || {}; } catch { fm = {}; }
  const src = unquote(fm.source_sha256).toLowerCase();
  if (unquote(fm.translation_of) !== path.posix.basename(canonRel) || unquote(fm.lang) !== lang || !HEX64_RE.test(src)) {
    return invalidText(canonRel, sibRel, lang);
  }
  if (src !== want) return staleText(canonRel, sibRel, src, want);
  return null;
}

function checkPair(canonRel, sibRel, lang, sib, want) {
  if (sib === null) return missingText(canonRel, sibRel, lang);
  return translationProblem(canonRel, sibRel, lang, sib, want);
}

// evaluateTranslations({ root, files, tc }) -> findings. `files` is the
// scope file list (scopeFiles().files, null when unknown). Checks every
// capability whose canonical doc or sibling is in the list; each problem is a
// REFUSE under translations_gate: enforce and a WARN under report-only.
export function evaluateTranslations({ root, files, tc }) {
  if (tc && tc.invalid) {
    if (!Array.isArray(files) || !files.some((f) => String(f).startsWith(PRODUCT_DIR))) return [];
    return [{ level: 'REFUSE', text: `invalid translation config: ${PROJECT_CONFIG_REL} is malformed (${tc.invalid}) and names product_docs translations; product-doc translations were not checked — fix the config` }];
  }
  if (!tc || tc.langs.length === 0) return [];
  if (files == null) {
    return [{ level: 'NOTE', text: 'product_docs.translations is set but no scope file list is determinable; translations were not checked' }];
  }
  const match = siblingMatcher(tc);
  const caps = new Set();
  for (const f of files) {
    const sib = match(f);
    if (sib) { caps.add(sib.capability); continue; }
    const cap = canonicalCapability(f, tc);
    if (cap) caps.add(cap);
  }
  const level = tc.gate === 'report-only' ? 'WARN' : 'REFUSE';
  const out = [];
  for (const cap of [...caps].sort()) {
    const canonRel = `${PRODUCT_DIR}${cap}.md`;
    const canon = readIndexed(root, canonRel);
    if (canon === null) {
      out.push({ level: 'NOTE', text: `${canonRel} is not in the index (deleted or never staged); its translations were not checked` });
      continue;
    }
    const want = bodyHash(canon);
    for (const lang of tc.langs) {
      const sibRel = siblingRel(cap, lang, tc);
      const text = checkPair(canonRel, sibRel, lang, readIndexed(root, sibRel), want);
      if (text) out.push({ level, text });
    }
  }
  return out;
}

// translationCoverage(root, tc?) -> null when translations are off, else
// { canonicalLang, languages, docs: [{ path, capability, langs }], summary }
// over every canonical doc in docs/product/ (working tree: a report, not the
// gate). An invalid sibling counts as stale.
export function translationCoverage(root, tcIn) {
  const tc = tcIn || translationConfig(root);
  if (!tc || tc.langs.length === 0) return null;
  let names = [];
  try { names = fs.readdirSync(path.join(root, PRODUCT_DIR)).filter((n) => n.endsWith('.md')).sort(); } catch { names = []; }
  const read = (rel) => { try { return fs.readFileSync(path.join(root, rel), 'utf8'); } catch { return null; } };
  const docs = [];
  const summary = {};
  for (const lang of tc.langs) summary[lang] = { docs: 0, current: 0, stale: 0, missing: 0 };
  for (const name of names) {
    const canonRel = PRODUCT_DIR + name;
    const cap = canonicalCapability(canonRel, tc);
    if (!cap) continue;
    const canon = read(canonRel);
    if (canon === null) continue;
    const want = bodyHash(canon);
    const langs = {};
    for (const lang of tc.langs) {
      const sibRel = siblingRel(cap, lang, tc);
      const sib = read(sibRel);
      const state = sib === null ? 'missing' : translationProblem(canonRel, sibRel, lang, sib, want) ? 'stale' : 'current';
      langs[lang] = state;
      summary[lang].docs += 1;
      summary[lang][state] += 1;
    }
    docs.push({ path: canonRel, capability: cap, langs });
  }
  return { canonicalLang: tc.canonicalLang, languages: [...tc.langs], docs, summary };
}

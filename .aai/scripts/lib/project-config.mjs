// Consumer-owned project config reader (spec-consumer-config-routing-override).
//
// docs/ai/project-config.yaml is written by the consumer only; no AAI script
// writes it and /aai-update never touches it. Its tenants are the
// `routing_override@<harness>:` section (role -> model id), the `pricing:`
// section (project price rows, a cost fallback behind the shipped table), the
// top-level scalar `attribution:` (spec-aai-attribution-footer D1/D2), the
// top-level scalars `autonomy:` and `round_budget:`
// (spec-autonomy-setting-auto-picks-recommended D1), the top-level scalar
// `stale_work_item_days:` (spec-stale-state-work-items-warning D3; judged by
// lib/stale-work-items.mjs, never an error of the file) and the top-level
// scalar `project_name:` (spec-overview-project-identity-from-folder D1) and the
// `intake:` section (spec-intake-merge-fallback D3).
// Line-based parse, no YAML library, ALL OR NOTHING: any error means no
// override and no price from the file.
//
// Maps are null-prototype throughout so a role or harness named
// `constructor` / `toString` never resolves an inherited member.
import fs from 'node:fs';
import path from 'node:path';
import { HARNESS_VALUES } from './harness.mjs';
import { runCostUsd, loadPricing, attachProjectPrices, shippedExactPriced, modelProvider } from './pricing.mjs';

export const PROJECT_CONFIG_REL = 'docs/ai/project-config.yaml';

// HARNESS_VALUES minus `unknown`: an override keyed to "undetected" would
// apply to whatever undetected harness runs.
export const OVERRIDE_HARNESSES = Object.freeze(HARNESS_VALUES.filter((h) => h !== 'unknown'));

// Closed role set; pinned equal to the dispatch TIERS key set by TEST-3694.
export const OVERRIDE_ROLES = Object.freeze([
  'Planning',
  'Code Review',
  'Implementation',
  'TDD Implementation',
  'Remediation',
  'Validation',
  'Technology extraction',
  'Bootstrap',
  'Implementation Preparation / Worktree decision',
  'Metrics Flush',
]);

// Vendor behind each harness (D-VENDOR). cursor hosts several vendors' models,
// so nothing on it is cross-vendor. Keys equal OVERRIDE_HARNESSES; every
// non-null value is a `provider:` of the shipped PRICING sources (TEST-3702).
export const HARNESS_VENDOR = Object.freeze({
  claude: 'anthropic',
  codex: 'openai',
  gemini: 'google',
  cursor: null,
});

export const PRICING_HEADER = 'pricing:';
const PRICE_FIELDS = Object.freeze(['input_usd_per_m', 'output_usd_per_m', 'source_url', 'last_verified_utc', 'provider', 'unverified_utc']);
const PRICE_REQUIRED = Object.freeze(['input_usd_per_m', 'output_usd_per_m', 'source_url', 'last_verified_utc']);
const PRICE_KEY_RE = /^[A-Za-z0-9][A-Za-z0-9._/-]*$/;
const PRICE_ENTRY_RE = /^ {2}(\S+):\s*$/;
const PRICE_FIELD_RE = /^ {4}([a-z_]+):\s*(.*?)\s*$/;
const RATE_RE = /^[0-9]+([.][0-9]+)?$/;
const TS_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const PROVIDER_RE = /^[a-z][a-z0-9-]*$/;

function validTimestamp(v) {
  if (!TS_RE.test(v)) return false;
  const t = Date.parse(v);
  return Number.isFinite(t) && new Date(t).toISOString().replace('.000Z', 'Z') === v;
}

const HEADER_RE = /^routing_override(?:@([^:\s]*))?:\s*$/;
const ROW_RE = /^ {2}(\S[^:#]*):\s*(\S+)\s*$/;
const MODEL_RE = /^[A-Za-z0-9][A-Za-z0-9._:/[\]-]*$/;

// The model-id grammar every reader of this file shares; the attribution
// renderer omits a model id that fails it.
export function isModelId(v) {
  return typeof v === 'string' && v.toLowerCase() !== 'null' && MODEL_RE.test(v);
}

// `attribution: <value>` (spec-aai-attribution-footer D1). Absent = the
// default; `none` = no attribution; anything else is a template whose only
// braces are {model} and {harness}. Strict: an error fails closed (no
// attribution), and it also marks the file malformed like any other error.
export const ATTRIBUTION_DISABLE = 'none';
export const ATTRIBUTION_MAX = 200;
const ATTRIBUTION_RE = /^attribution:(.*)$/;
const ABSENT_ATTRIBUTION = Object.freeze({ state: 'absent', template: null, error: null });

// `stale_work_item_days: <n>` (spec-stale-state-work-items-warning D3). The raw
// value is returned as is; lib/stale-work-items.mjs decides whether it is a
// valid threshold. A bad, repeated or nested value is `invalid` there (one
// NOTE and the default), never an error that would drop the routing
// overrides, prices or attribution of the same file.
const STALE_DAYS_RE = /^stale_work_item_days:(.*)$/;
const ABSENT_STALE_DAYS = Object.freeze({ state: 'absent', raw: null });

// parseAttributionValue(raw) -> { state: none | template | invalid, template, error }
export function parseAttributionValue(raw) {
  const trimmed = String(raw ?? '').trim();
  const bad = (error) => ({ state: 'invalid', template: null, error });
  const quoted = /^(['"]).*\1$/.test(trimmed);
  if (!quoted && /\s#/.test(trimmed)) return bad('inline comment; quote the value');
  const v = unquote(trimmed);
  if (v === ATTRIBUTION_DISABLE) return { state: 'none', template: null, error: null };
  if (v.trim() === '') return bad('empty value');
  if (v.length > ATTRIBUTION_MAX) return bad(`value longer than ${ATTRIBUTION_MAX} characters`);
  if (/[\u0000-\u001f\u007f]/.test(v)) return bad('control character');
  if (/[{}]/.test(v.replace(/\{model\}|\{harness\}/g, ''))) return bad('unknown placeholder or stray brace (only {model} and {harness})');
  return { state: 'template', template: v, error: null };
}

// `autonomy: standard|high` and `round_budget: <1..10>` (spec-autonomy-setting-
// auto-picks-recommended D1). Any other value is a parse error naming the key;
// autonomySettings() then answers the defaults.
export const AUTONOMY_DEFAULT = 'standard';
export const ROUND_BUDGET_DEFAULT = 2;
export const ROUND_BUDGET_MAX = 10;
const AUTONOMY_VALUES = Object.freeze(['standard', 'high']);
const SETTING_RE = /^(autonomy|round_budget):(.*)$/;

function parseSettingValue(key, raw) {
  const v = unquote(String(raw ?? '').trim());
  if (key === 'autonomy') {
    if (!AUTONOMY_VALUES.includes(v)) return { value: null, raw: v };
    return { value: v, raw: v };
  }
  if (!/^[0-9]+$/.test(v) || Number(v) < 1 || Number(v) > ROUND_BUDGET_MAX) return { value: null, raw: v };
  return { value: Number(v), raw: v };
}

function unquote(v) {
  const m = v.match(/^(['"])(.*)\1$/);
  return m ? m[2] : v;
}

// `project_name: <value>` (spec-overview-project-identity-from-folder D1): the
// name the generated pages publish. Strict like `attribution:`; an error marks
// the whole file malformed and the name is then not applied.
export const PROJECT_NAME_MAX = 100;
const PROJECT_NAME_RE = /^project_name:(.*)$/;

// projectNameProblem(v) -> an error text, or null when v is a usable name.
function projectNameProblem(v) {
  if (typeof v !== 'string' || v.trim() === '') return 'empty value';
  if (v.length > PROJECT_NAME_MAX) return `value longer than ${PROJECT_NAME_MAX} characters`;
  if (/[\u0000-\u001f\u007f]/.test(v)) return 'control character';
  return null;
}

// isProjectName(v) -> true when v is a usable project name (also the rule for
// the committed data file's `project`, D3).
export function isProjectName(v) {
  return projectNameProblem(v) === null;
}

// parseProjectNameValue(raw) -> { state: ok | invalid, value, error }
export function parseProjectNameValue(raw) {
  const trimmed = String(raw ?? '').trim();
  const bad = (error) => ({ state: 'invalid', value: null, error });
  const quoted = /^(['"]).*\1$/.test(trimmed);
  if (!quoted && /\s#/.test(trimmed)) return bad('inline comment; quote the value');
  const v = unquote(trimmed);
  if (v === 'null' || v === '~') return bad('null value');
  const problem = projectNameProblem(v);
  return problem ? bad(problem) : { state: 'ok', value: v, error: null };
}

// The `intake:` section (spec-intake-merge-fallback D3): how an intake-only
// documentation PR reaches main. Like `attribution:`, it is returned even when
// an unrelated line of the file is malformed; its own errors also mark the file.
export const INTAKE_HEADER = 'intake:';
export const INTAKE_MERGE_VALUES = Object.freeze(['push', 'auto', 'wait', 'local']);
export const INTAKE_MERGE_DEFAULT = 'push';
export const INTAKE_WAIT_MINUTES_DEFAULT = 30;
export const INTAKE_WAIT_MINUTES_MAX = 1440;
const INTAKE_ROW_RE = /^ {2}([A-Za-z_]+):(.*)$/;

// parseIntakeValue(key, raw) -> { value, error }; value null on an error.
function parseIntakeValue(key, raw) {
  const v = unquote(String(raw ?? '').replace(/\s+#.*$/, '').trim());
  if (key === 'merge') {
    if (!INTAKE_MERGE_VALUES.includes(v)) return { value: null, error: 'invalid intake.merge "' + v + '" (push, auto, wait or local)' };
    return { value: v, error: null };
  }
  const n = /^[0-9]+([.][0-9]+)?$/.test(v) ? Number(v) : NaN;
  if (!(n > 0 && n <= INTAKE_WAIT_MINUTES_MAX)) return { value: null, error: 'invalid intake.merge_wait_minutes "' + v + '" (a number of minutes greater than 0, at most ' + INTAKE_WAIT_MINUTES_MAX + ')' };
  return { value: n, error: null };
}

// The `product_docs:` section (spec-product-doc-on-every-path D6,
// spec-product-doc-translations D1). List keys `user_visible_paths` and
// `translations` take an inline list (`[a, b]`) or a block list (`    - <x>`
// lines); `canonical_lang`, `sibling_pattern` and `translations_gate` are
// scalars. Returned as `productDocs: { userVisiblePaths, canonicalLang,
// translations, siblingPattern, translationsGate }`; its errors mark the file
// malformed like any other section.
export const PRODUCT_DOCS_HEADER = 'product_docs:';
const PRODUCT_DOCS_ROW_RE = /^ {2}([A-Za-z_]+):(.*)$/;
const PRODUCT_DOCS_ITEM_RE = /^ {4}-[ \t]+(.*)$/;
const PRODUCT_DOCS_LIST_KEYS = ['user_visible_paths', 'translations'];
const PRODUCT_DOCS_KEYS = [...PRODUCT_DOCS_LIST_KEYS, 'canonical_lang', 'sibling_pattern', 'translations_gate'];
export const SIBLING_PATTERN_DEFAULT = '{capability}.{lang}.md';
export const TRANSLATIONS_GATES = ['enforce', 'report-only'];
const LANG_RE = /^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$/;
const SIBLING_SEPARATOR_RE = /[^a-z0-9-]/;
// A placeholder edge: "." or "_" (neither a capability slug nor a language
// code can hold one), so a sibling name splits into exactly one
// (capability, lang) pair.
const PLACEHOLDER_EDGE_RE = /^[._]$/;
const absentProductDocs = () => ({
  userVisiblePaths: [], canonicalLang: 'en', translations: [],
  siblingPattern: SIBLING_PATTERN_DEFAULT, translationsGate: 'enforce',
});

// siblingPatternProblem(v) -> an error text, or null for a usable pattern:
// one `{capability}`, one `{lang}`, a `.md` suffix, no `/`, only
// [A-Za-z0-9._-] outside the placeholders, a character a capability slug
// cannot hold next to them (so a sibling name is never a capability slug) and
// "." or "_" on both sides of each placeholder (so it has only one reading).
export function siblingPatternProblem(v) {
  const p = String(v ?? '');
  const count = (tok) => p.split(tok).length - 1;
  if (count('{capability}') !== 1 || count('{lang}') !== 1) return 'sibling_pattern must contain {capability} and {lang} exactly once';
  if (!p.endsWith('.md')) return 'sibling_pattern must end in .md';
  if (p.includes('/')) return 'sibling_pattern must not contain "/"';
  const stripped = p.slice(0, -3).replace('{capability}', '').replace('{lang}', '');
  if (!/^[A-Za-z0-9._-]*$/.test(stripped)) return 'sibling_pattern may use only [A-Za-z0-9._-] outside the placeholders';
  if (!SIBLING_SEPARATOR_RE.test(stripped)) return 'sibling_pattern must keep a character outside [a-z0-9-] (such as ".") next to the placeholders, so a sibling name is never a capability slug';
  for (const tok of ['{capability}', '{lang}']) {
    const i = p.indexOf(tok);
    const before = i === 0 ? '.' : p[i - 1];
    const after = p[i + tok.length] ?? '';
    if (!PLACEHOLDER_EDGE_RE.test(before) || !PLACEHOLDER_EDGE_RE.test(after)) {
      return `sibling_pattern must put "." or "_" on both sides of ${tok} (the start of the name also counts), so a sibling name has only one reading`;
    }
  }
  return null;
}

// productDocsValueProblem(key, value) -> an error text, or null.
function productDocsValueProblem(key, value) {
  if (key === 'translations' || key === 'canonical_lang') {
    return LANG_RE.test(value) ? null : `invalid language code "${value}" in product_docs.${key}`;
  }
  if (key === 'sibling_pattern') return siblingPatternProblem(value);
  if (key === 'translations_gate') {
    return TRANSLATIONS_GATES.includes(value) ? null : `invalid product_docs.translations_gate "${value}" (${TRANSLATIONS_GATES.join(' or ')})`;
  }
  return null;
}

// parseGlobItem(raw) -> glob string, or null when empty after trimming.
function parseGlobItem(raw) {
  const v = unquote(String(raw ?? '').replace(/\s+#.*$/, '').trim());
  return v === '' ? null : v;
}

// parseProjectConfig(text) -> { ok, overrides, prices, attribution, projectName, productDocs, intake, notes, errors }
export function parseProjectConfig(text) {
  const overrides = Object.create(null);
  const prices = Object.create(null);
  const notes = [];
  const errors = [];
  const src = String(text ?? '').replace(/^﻿/, '');
  const lines = src.split(/\r?\n/);
  const seenHeaders = new Set();
  const seenPriceIds = new Set();
  let section = null; // { kind: 'active' | 'ignored' | 'unknown' | 'pricing', harness, roles }
  let entry = null;   // current pricing entry (dead: true when its header already errored)
  let attribution = ABSENT_ATTRIBUTION;
  let projectName = null;
  let projectNameSeen = false;
  let staleWorkItemDays = ABSENT_STALE_DAYS;
  const settings = Object.create(null); // key -> { value, raw } (value null = invalid)
  const intake = { merge: null, merge_wait_minutes: null, errors: [] };
  let intakeSeen = false;
  const productDocs = absentProductDocs();
  let productDocsSeen = false;
  const pdKeysSeen = new Set();
  let pdBlockKey = null; // the list key whose block items follow, or null
  const intakeError = (text) => { intake.errors.push(text); errors.push(text); };
  const closeEntry = () => {
    if (entry && !entry.dead) {
      const missing = PRICE_REQUIRED.find((f) => entry.seen[f] === undefined);
      if (missing) errors.push(`line ${entry.line}: model "${entry.id}" is missing field ${missing}`);
      else prices[entry.id] = entry.price;
    }
    entry = null;
  };

  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i];
    const n = i + 1;
    const trimmed = raw.trim();
    if (trimmed === '' || trimmed.startsWith('#')) continue;

    if (!/^\s/.test(raw)) {
      closeEntry();
      const am = raw.match(ATTRIBUTION_RE);
      if (am) {
        if (attribution.state !== 'absent') {
          errors.push(`line ${n}: repeated key "attribution"`);
          attribution = { state: 'invalid', template: null, error: 'repeated key' };
        } else {
          attribution = parseAttributionValue(am[1]);
          if (attribution.state === 'invalid') errors.push(`line ${n}: invalid attribution (${attribution.error})`);
        }
        section = { kind: 'attribution', roles: Object.create(null) };
        continue;
      }
      const pm = raw.match(PROJECT_NAME_RE);
      if (pm) {
        if (projectNameSeen) {
          errors.push(`line ${n}: repeated key "project_name"`);
        } else {
          projectNameSeen = true;
          const parsed = parseProjectNameValue(pm[1]);
          if (parsed.state === 'invalid') errors.push(`line ${n}: invalid project_name (${parsed.error})`);
          else projectName = parsed.value;
        }
        section = { kind: 'project_name', roles: Object.create(null) };
        continue;
      }
      const dm = raw.match(STALE_DAYS_RE);
      if (dm) {
        const value = dm[1].replace(/\s+#.*$/, '').trim().replace(/^["']|["']$/g, '');
        staleWorkItemDays = staleWorkItemDays.state === 'absent'
          ? { state: 'ok', raw: value }
          : { state: 'invalid', raw: value };
        section = { kind: 'stale_days', roles: Object.create(null) };
        continue;
      }
      const sm = raw.match(SETTING_RE);
      if (sm) {
        const key = sm[1];
        if (settings[key] !== undefined) {
          errors.push(`line ${n}: repeated key "${key}"`);
          settings[key] = { value: null, raw: 'repeated key' };
        } else {
          settings[key] = parseSettingValue(key, sm[2]);
          if (settings[key].value === null) errors.push(`line ${n}: invalid ${key} "${settings[key].raw}"`);
        }
        section = { kind: 'setting', key, roles: Object.create(null) };
        continue;
      }
      const header = raw.replace(/\s+$/, '');
      if (header === INTAKE_HEADER) {
        if (intakeSeen) intakeError(`line ${n}: repeated section "${INTAKE_HEADER}"`);
        intakeSeen = true;
        section = { kind: 'intake', roles: Object.create(null) };
        continue;
      }
      if (/^intake\s*[.:]/.test(header)) {
        intakeError(`line ${n}: intake settings must be a section ("intake:" with indented "merge:" and "merge_wait_minutes:" rows)`);
        section = { kind: 'unknown', roles: Object.create(null) };
        continue;
      }
      if (header === PRODUCT_DOCS_HEADER) {
        if (productDocsSeen) errors.push(`line ${n}: repeated section "${PRODUCT_DOCS_HEADER}"`);
        productDocsSeen = true;
        pdBlockKey = null;
        section = { kind: 'product_docs', roles: Object.create(null) };
        continue;
      }
      if (header === PRICING_HEADER) {
        if (seenHeaders.has(header)) {
          errors.push(`line ${n}: repeated section "${header}"`);
          section = { kind: 'unknown', roles: Object.create(null) };
        } else {
          seenHeaders.add(header);
          section = { kind: 'pricing', roles: Object.create(null) };
        }
        continue;
      }
      const m = header.match(HEADER_RE);
      if (!m) {
        errors.push(`line ${n}: unknown section "${header}"`);
        section = { kind: 'unknown', roles: Object.create(null) };
        continue;
      }
      if (seenHeaders.has(header)) {
        errors.push(`line ${n}: repeated section "${header}"`);
        section = { kind: 'unknown', roles: Object.create(null) };
        continue;
      }
      seenHeaders.add(header);
      const suffix = m[1];
      if (suffix === undefined) {
        notes.push(`ignored section "${header}": no harness suffix (use routing_override@<harness>, one of ${OVERRIDE_HARNESSES.join(', ')})`);
        section = { kind: 'ignored', roles: Object.create(null) };
        continue;
      }
      if (!OVERRIDE_HARNESSES.includes(suffix)) {
        notes.push(`ignored section "${header}": harness "${suffix}" is not one of ${OVERRIDE_HARNESSES.join(', ')}`);
        section = { kind: 'ignored', roles: Object.create(null) };
        continue;
      }
      section = { kind: 'active', harness: suffix, roles: Object.create(null) };
      if (!overrides[suffix]) overrides[suffix] = Object.create(null);
      continue;
    }

    // Indented, non-comment line: a row.
    if (!section) { errors.push(`line ${n}: row outside a section`); continue; }
    if (section.kind === 'unknown') continue; // the header already errored
    if (section.kind === 'stale_days') {
      staleWorkItemDays = { state: 'invalid', raw: staleWorkItemDays.raw };
      continue;
    }
    if (section.kind === 'setting') {
      errors.push(`line ${n}: row under the scalar key "${section.key}"`);
      settings[section.key] = { value: null, raw: 'row under the scalar key' };
      continue;
    }
    if (section.kind === 'attribution') {
      errors.push(`line ${n}: row under the scalar key "attribution"`);
      attribution = { state: 'invalid', template: null, error: 'row under the scalar key' };
      continue;
    }
    if (section.kind === 'intake') {
      const im = raw.match(INTAKE_ROW_RE);
      if (!im) { intakeError(`line ${n}: malformed intake row "${trimmed}"`); continue; }
      const key = im[1];
      if (key !== 'merge' && key !== 'merge_wait_minutes') { intakeError(`line ${n}: unknown intake key "${key}" (merge or merge_wait_minutes)`); continue; }
      if (intake[key] !== null) { intakeError(`line ${n}: repeated intake key "${key}"`); continue; }
      const parsed = parseIntakeValue(key, im[2]);
      if (parsed.error) { intakeError(`line ${n}: ${parsed.error}`); intake[key] = { value: null }; continue; }
      intake[key] = { value: parsed.value };
      continue;
    }
    if (section.kind === 'project_name') {
      errors.push(`line ${n}: row under the scalar key "project_name"`);
      continue;
    }
    if (section.kind === 'product_docs') {
      const im = raw.match(PRODUCT_DOCS_ITEM_RE);
      if (im) {
        const item = parseGlobItem(im[1]);
        if (!pdBlockKey) errors.push(`line ${n}: list item outside a product_docs list "${trimmed}"`);
        else if (item === null) errors.push(`line ${n}: empty item in product_docs.${pdBlockKey}`);
        else if (pdBlockKey === 'translations' && productDocsValueProblem('translations', item)) errors.push(`line ${n}: ${productDocsValueProblem('translations', item)}`);
        else productDocs[pdBlockKey === 'translations' ? 'translations' : 'userVisiblePaths'].push(item);
        continue;
      }
      pdBlockKey = null;
      const pm = raw.match(PRODUCT_DOCS_ROW_RE);
      if (!pm) { errors.push(`line ${n}: malformed product_docs row "${trimmed}"`); continue; }
      const key = pm[1];
      if (!PRODUCT_DOCS_KEYS.includes(key)) { errors.push(`line ${n}: unknown product_docs key "${key}" (${PRODUCT_DOCS_KEYS.join(', ')})`); continue; }
      if (pdKeysSeen.has(key)) { errors.push(`line ${n}: repeated product_docs key "${key}"`); continue; }
      pdKeysSeen.add(key);
      const rest = pm[2].replace(/\s+#.*$/, '').trim();
      if (!PRODUCT_DOCS_LIST_KEYS.includes(key)) {
        const value = unquote(rest);
        const problem = value === '' ? `empty product_docs.${key}` : productDocsValueProblem(key, value);
        if (problem) { errors.push(`line ${n}: ${problem}`); continue; }
        if (key === 'canonical_lang') productDocs.canonicalLang = value;
        else if (key === 'sibling_pattern') productDocs.siblingPattern = value;
        else productDocs.translationsGate = value;
        continue;
      }
      if (rest === '') { pdBlockKey = key; continue; }
      const inline = rest.match(/^\[(.*)\]$/);
      if (!inline) { errors.push(`line ${n}: product_docs.${key} must be a list ("[a, b]" or "- <item>" lines)`); continue; }
      if (inline[1].trim() === '') continue;
      const items = inline[1].split(',').map(parseGlobItem);
      if (items.includes(null)) { errors.push(`line ${n}: empty item in product_docs.${key}`); continue; }
      if (key === 'translations') {
        const problem = items.map((v) => productDocsValueProblem('translations', v)).find(Boolean);
        if (problem) { errors.push(`line ${n}: ${problem}`); continue; }
        productDocs.translations.push(...items);
      } else {
        productDocs.userVisiblePaths.push(...items);
      }
      continue;
    }
    if (section.kind === 'pricing') {
      const em = raw.match(PRICE_ENTRY_RE);
      if (em) {
        closeEntry();
        const id = unquote(em[1]);
        if (!PRICE_KEY_RE.test(id) || id.toLowerCase() === 'null' || id.toLowerCase() === 'unknown') {
          errors.push(`line ${n}: invalid model id "${em[1]}"`);
          entry = { dead: true };
        } else if (Object.prototype.hasOwnProperty.call(prices, id) || seenPriceIds.has(id)) {
          errors.push(`line ${n}: duplicate model "${id}"`);
          entry = { dead: true };
        } else {
          seenPriceIds.add(id);
          entry = { id, line: n, seen: Object.create(null), price: { input: null, output: null, source_url: null, last_verified_utc: null, provider: null, unverified_utc: null, line: n } };
        }
        continue;
      }
      const fm = raw.match(PRICE_FIELD_RE);
      if (!fm) { errors.push(`line ${n}: malformed row "${trimmed}"`); continue; }
      if (!entry) { errors.push(`line ${n}: field outside a model "${trimmed}"`); continue; }
      if (entry.dead) continue;
      const field = fm[1];
      if (!PRICE_FIELDS.includes(field)) { errors.push(`line ${n}: unknown field "${field}"`); continue; }
      if (entry.seen[field] !== undefined) { errors.push(`line ${n}: duplicate field "${field}"`); continue; }
      const val = unquote(fm[2]);
      entry.seen[field] = val;
      if (field === 'input_usd_per_m' || field === 'output_usd_per_m') {
        if (!RATE_RE.test(val)) { errors.push(`line ${n}: invalid rate "${fm[2]}" for ${field}`); continue; }
        entry.price[field === 'input_usd_per_m' ? 'input' : 'output'] = Number(val);
      } else if (field === 'source_url') {
        if (!/^https:\/\/\S+$/.test(val)) { errors.push(`line ${n}: invalid source_url "${fm[2]}"`); continue; }
        entry.price.source_url = val;
      } else if (field === 'provider') {
        if (!PROVIDER_RE.test(val)) { errors.push(`line ${n}: invalid provider "${fm[2]}"`); continue; }
        entry.price.provider = val;
      } else {
        if (!validTimestamp(val)) { errors.push(`line ${n}: invalid timestamp "${fm[2]}" for ${field}`); continue; }
        entry.price[field] = val;
      }
      continue;
    }
    const rm = raw.match(ROW_RE);
    if (!rm) { errors.push(`line ${n}: malformed row "${trimmed}"`); continue; }
    const key = rm[1].trim();
    if (!OVERRIDE_ROLES.includes(key)) { errors.push(`line ${n}: unknown role "${key}"`); continue; }
    const model = unquote(rm[2]);
    const isNullId = model.toLowerCase() === 'null';
    if (isNullId || !MODEL_RE.test(model)) { errors.push(`line ${n}: invalid model id "${rm[2]}"`); continue; }
    if (section.roles[key] !== undefined) { errors.push(`line ${n}: duplicate role "${key}"`); continue; }
    section.roles[key] = model;
    if (section.kind === 'active') overrides[section.harness][key] = model;
  }

  closeEntry();
  if (new Set(productDocs.translations).size !== productDocs.translations.length) {
    errors.push('product_docs.translations lists a language more than once');
  }
  if (productDocs.translations.includes(productDocs.canonicalLang)) {
    errors.push(`product_docs.translations lists the canonical language "${productDocs.canonicalLang}"`);
  }
  // `attribution` is returned whether or not the rest of the file parses: an
  // unrelated error never turns a valid `none` back into the default (D2).
  if (errors.length) return { ok: false, overrides: Object.create(null), prices: Object.create(null), attribution, projectName: null, productDocs: absentProductDocs(), settings, staleWorkItemDays, intake, notes, errors };
  return { ok: true, overrides, prices, attribution, projectName, productDocs, settings, staleWorkItemDays, intake, notes, errors };
}

// loadProjectConfig(root) -> { status: absent | ok | malformed, file, overrides, prices, attribution, projectName, settings, staleWorkItemDays, notes, errors }
export function loadProjectConfig(root) {
  const file = path.join(root, PROJECT_CONFIG_REL);
  let text;
  try { text = fs.readFileSync(file, 'utf8'); } catch (error) {
    // Only a missing file is absence. Anything else at the path (a directory,
    // an unreadable file) is a config the consumer meant to have and cannot
    // be read: malformed, so dispatch NOTEs it and CAT-22 WARNs, never silence.
    if (error && error.code === 'ENOENT') {
      return { status: 'absent', file: PROJECT_CONFIG_REL, overrides: Object.create(null), prices: Object.create(null), attribution: ABSENT_ATTRIBUTION, projectName: null, productDocs: absentProductDocs(), settings: Object.create(null), staleWorkItemDays: ABSENT_STALE_DAYS, intake: null, notes: [], errors: [] };
    }
    const unreadable = `unreadable (${(error && error.code) || 'read error'})`;
    return { status: 'malformed', file: PROJECT_CONFIG_REL, overrides: Object.create(null), prices: Object.create(null), attribution: { state: 'invalid', template: null, error: unreadable }, projectName: null, productDocs: absentProductDocs(), settings: Object.create(null), staleWorkItemDays: ABSENT_STALE_DAYS, intake: { merge: null, merge_wait_minutes: null, errors: [unreadable] }, notes: [], errors: [unreadable] };
  }
  const r = parseProjectConfig(text);
  return { status: r.ok ? 'ok' : 'malformed', file: PROJECT_CONFIG_REL, overrides: r.overrides, prices: r.prices, attribution: r.attribution, projectName: r.projectName, productDocs: r.productDocs, settings: r.settings, staleWorkItemDays: r.staleWorkItemDays, intake: r.intake, notes: r.notes, errors: r.errors };
}

// intakeSettings(cfg) -> { merge, waitMinutes, error } (spec-intake-merge-fallback D3).
// Absent file, section or key = the default; any intake error (or an unreadable
// file) is returned as `error`, never replaced by a default.
export function intakeSettings(cfg) {
  const intake = cfg && cfg.intake;
  if (intake && intake.errors.length) return { merge: null, waitMinutes: null, error: `${PROJECT_CONFIG_REL}: ${intake.errors[0]}` };
  return {
    merge: intake && intake.merge ? intake.merge.value : INTAKE_MERGE_DEFAULT,
    waitMinutes: intake && intake.merge_wait_minutes ? intake.merge_wait_minutes.value : INTAKE_WAIT_MINUTES_DEFAULT,
    error: null,
  };
}

// autonomySettings(cfg) -> { autonomy, round_budget, notes }. The parsed values
// only when the whole file is ok (all or nothing); otherwise the defaults. One
// note per invalid key, starting with the key name; one note when a valid key
// lost to another error in the file.
export function autonomySettings(cfg) {
  const s = (cfg && cfg.settings) || Object.create(null);
  const notes = [];
  if (s.autonomy && s.autonomy.value === null) notes.push(`autonomy: invalid value "${s.autonomy.raw}" (standard or high); using ${AUTONOMY_DEFAULT}`);
  if (s.round_budget && s.round_budget.value === null) notes.push(`round_budget: invalid value "${s.round_budget.raw}" (an integer from 1 to ${ROUND_BUDGET_MAX}); using ${ROUND_BUDGET_DEFAULT}`);
  if (cfg && cfg.status === 'ok') {
    return {
      autonomy: s.autonomy ? s.autonomy.value : AUTONOMY_DEFAULT,
      round_budget: s.round_budget ? s.round_budget.value : ROUND_BUDGET_DEFAULT,
      notes,
    };
  }
  if (notes.length === 0 && (s.autonomy || s.round_budget)) notes.push('autonomy, round_budget: file is malformed; using the defaults');
  return { autonomy: AUTONOMY_DEFAULT, round_budget: ROUND_BUDGET_DEFAULT, notes };
}

// loadCostPricing(root, pricingPath, cfg) -> the shipped pricing with the
// project prices attached when the file is valid (D-PREC); the shipped table
// alone for an absent or malformed file. The one costing seam of every reader.
export function loadCostPricing(root, pricingPath, cfg = loadProjectConfig(root)) {
  const pricing = loadPricing(pricingPath);
  return cfg.status === 'ok' ? attachProjectPrices(pricing, cfg.prices) : pricing;
}

// overrideFor(overrides, harness, role) -> model id or null.
export function overrideFor(overrides, harness, role) {
  const h = overrides[harness];
  return (h && h[role]) || null;
}

// projectConfigNotes(cfg) -> NOTE texts (without any tool prefix) shared by
// the dispatch (stderr) and the doctor.
export function projectConfigNotes(cfg) {
  const lines = [...cfg.notes];
  if (cfg.status === 'malformed') {
    for (const e of cfg.errors) lines.push(e);
    lines.push('file is malformed: no override from it is applied');
  }
  return lines;
}

// describeOverride({ harness, role, model }) -> "<harness>/<role> -> <model>";
// the one spelling shared by the dispatch NOTE and the doctor CAT-22 line.
export function describeOverride(o) {
  return o.harness + '/' + o.role + ' -> ' + o.model;
}

// isPricedModel(pricing, model) -> true when lib/pricing.mjs can cost the id
// (exact, bracket-suffixed or longest-prefix), the resolver metrics-flush uses.
export function isPricedModel(pricing, model) {
  if (runCostUsd(pricing, model, 1, 1) === null) return false;
  return true;
}

// unpricedOverrides(overrides, pricing) -> [{ harness, role, model }] for every
// active override whose model id cannot be costed.
export function unpricedOverrides(overrides, pricing) {
  const out = [];
  for (const harness of Object.keys(overrides)) {
    for (const role of Object.keys(overrides[harness])) {
      const model = overrides[harness][role];
      if (!isPricedModel(pricing, model)) out.push({ harness, role, model });
    }
  }
  return out;
}

// overrideVendor(pricing, harness, model) -> { vendor, harnessVendor, crossVendor }
// `pricing` is the cost pricing (shipped table plus project prices). A vendor
// neither table knows is null, and null is never cross-vendor (D-VENDOR).
export function overrideVendor(pricing, harness, model) {
  const hv = Object.prototype.hasOwnProperty.call(HARNESS_VENDOR, harness) ? HARNESS_VENDOR[harness] : null;
  const mv = modelProvider(pricing, model);
  const crossVendor = hv !== null && mv !== null && mv !== hv;
  return { vendor: mv, harnessVendor: hv, crossVendor };
}

const DAY_MS = 86400000;

// projectPriceRows(cfg, pricing, { now, horizonDays }) -> one row per project
// price (D-FRESH). `pricing` is the SHIPPED pricing alone, so `shadowed` means
// the shipped table prices the id by an exact (aliased) match and the project row
// is never used; an exact project row beating a shipped PREFIX match is used.
export function projectPriceRows(cfg, pricing, { now = new Date(), horizonDays = null } = {}) {
  const rows = [];
  for (const model of Object.keys(cfg.prices || {})) {
    const p = cfg.prices[model];
    const ageDays = Math.floor((now.getTime() - Date.parse(p.last_verified_utc)) / DAY_MS);
    rows.push({
      model,
      provider: p.provider ?? null,
      source_url: p.source_url,
      last_verified_utc: p.last_verified_utc,
      unverified_utc: p.unverified_utc ?? null,
      age_days: ageDays,
      stale: horizonDays !== null && ageDays > horizonDays,
      shadowed: shippedExactPriced(pricing, model),
    });
  }
  return rows;
}

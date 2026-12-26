// security-output.mjs — the one way out of /aai-security-audit
// (spec-security-audit-with-remediation D10). Every byte the audit prints,
// writes or sends passes through this file.
//
// THE RULE THIS FILE KEEPS: text that was read from a file is shown only in a
// field whose shape it has. Everything else reads "(withheld)", with the place.
//   - A message is a Text, made with the T`...` template. A value inside it is
//     shown only when it is a number or a Text; a plain string is withheld, so
//     a forgotten check hides too much instead of showing a secret.
//   - A record (finding, component, batch, ledger line) is built by publish()
//     from its table below: one shape per field, unknown fields are dropped.
//   - The writers at the end take only a Text or a published record.
//
// Node stdlib only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import { SECRET_PATTERNS } from './aai-redact.mjs';
import { atomicWrite } from './runtime-file.mjs';

export const WITHHELD = '(withheld)';

// ------------------------------------------------------------------ does it look like a secret

const TOKENS = SECRET_PATTERNS.map(([, re]) => new RegExp(re.source, 'i')); // a changed case is still the value
const STAMP = /^(?:19|20)\d{6}(?:\d{6}|T\d{4,6}Z?)?$/;
// One unbroken run of letters and digits that is not a word, a word with a
// number (sha256, i18n, utf8) or a time stamp; ten letters without a vowel are no word.
function tokenLike(run) {
  if (run.length < 8 || STAMP.test(run)) return false;
  if ((run.match(/\d+/g) || []).length > 1 || run.length > 40 || /\d{9}|[b-df-hj-np-tv-xz]{10}/i.test(run)) return true;
  const turns = (run.match(/[a-z][A-Z]/g) || []).length;
  return turns > 3 && run.length / turns < 3.5;
}
// A regular expression can run out of stack on a run of some million characters,
// so a longer text is read in parts that overlap: [from, text].
const PIECE = 65536; const SHARED = 1024;
export function partsOfText(text) {
  if (text.length <= PIECE) return [[0, text]];
  const out = []; for (let from = 0; from < text.length; from += PIECE - SHARED) out.push([from, text.slice(from, from + PIECE)]);
  return out;
}
export function secretLike(text) {
  if (text.length > PIECE) return true; // no field is that long
  return TOKENS.some((re) => re.test(text)) || (text.match(/[A-Za-z0-9]+/g) || []).some(tokenLike);
}
// Stricter, for names and versions: also a long run that mixes lower case, upper
// case and digits, and more than two numbers spread over the parts of a name.
const mixed = (run) => run.length >= 8 && /[a-z]/.test(run) && /[A-Z]/.test(run) && /\d/.test(run);
const oddName = (v) => (v.match(/[A-Za-z0-9]+/g) || []).some(mixed) || (v.match(/\d+/g) || []).length > 2;

// ------------------------------------------------------------------ text

const KEY = Symbol('text');
export class Text {
  #s; #made;
  constructor(key, s, made) { if (key !== KEY) throw new TypeError('a Text is made by T or a shape'); this.#s = s; this.#made = made; }
  // what it was made from, for tell() alone: raw values, which are never shown
  static made(t) { return t.#made; }
  toString() { return this.#s; }
  toJSON() { return this.#s; }
}
const text = (s, made = {}) => new Text(KEY, s, made);
const shown = (v) => (v instanceof Text ? String(v) : typeof v === 'number' && Number.isFinite(v) ? String(v) : WITHHELD);
// a note without its line number, to compare the notes of two runs
export const withoutLine = (t) => text(shown(t).replace(/:\d+: /, ': '));
// T`fixed words ${Text or number}`
export const T = (parts, ...values) => text(parts.reduce((out, p, i) => out + shown(values[i - 1]) + p), { words: parts, of: values });
export const join = (list, sep = ', ') => text(list.map(shown).join(sep), { sep, of: list });
// "1 line", "2 lines"
export const linesText = (n) => (n === 1 ? T`1 line` : T`${n} lines`);
export const isText = (v) => v instanceof Text;
// An error whose message may be shown.
export class AuditError extends Error {
  constructor(t) { super(shown(t)); this.text = t; }
}
export const errorText = (e) => (e instanceof AuditError ? e.text : T`an unexpected ${S.code(e?.code || e?.name)}`);

// ------------------------------------------------------------------ shapes: raw value → string, or null

const NUM = String.raw`\d{1,9}`;
const WORD = String.raw`(?:[a-z]{1,12}|[A-Z][a-z]{0,11}|[A-Z]{1,12})`;
const PRE = String.raw`(?:[-._+]${WORD}[-._]?\d{0,8}|[-.]\d{1,8})`;
const PLAIN = new RegExp(`^[vV]?${NUM}(?:\\.(?:${NUM}|[xX*])){0,4}(?:${WORD}\\d{0,8})?(?:${PRE}){0,4}$`);
const LABEL = /^\((?:a commit|workspace link|no version|no tag|any|an address)\)$/;
const versionWord = (w) => /^(?:\*|x|X|latest|next|-|\|\||[<>=!~^]{1,3})$/.test(w) || (PLAIN.test(w.replace(/^[<>=!~^]{1,3}/, '')) && !(w.match(/[A-Za-z0-9]+/g) || []).some(mixed));
const words = (s, max) => { const w = s.trim().split(/[\s,]+/); return w.length <= max ? w : []; };

const NAMES = {
  npm: /^(?:@[a-z0-9][a-z0-9._-]{0,60}\/)?[A-Za-z0-9_][A-Za-z0-9._-]{0,80}$/,
  PyPI: /^[A-Za-z0-9](?:[A-Za-z0-9._-]{0,80}[A-Za-z0-9])?$/,
  'GitHub Actions': /^[A-Za-z0-9][A-Za-z0-9-]{0,38}\/[A-Za-z0-9._-]{1,80}$/,
  Bitnami: /^(?:nginx|apache|haproxy|envoy)$/,
  Go: /^github\.com\/(?:traefik\/traefik\/v[23]|caddyserver\/caddy\/v2)$/,
};
const REF = /^(?:main|master|develop|trunk|latest|stable|nightly|next|beta|HEAD|release\/v?\d{1,4}(?:\.\d{1,4}){0,2}|releases\/v?\d{1,4}(?:\.\d{1,4}){0,2})$/;
const oneOf = (...list) => { const set = new Set(list); return (v) => (set.has(v) ? v : null); };
const like = (re) => (v) => (re.test(v) ? v : null);
const safe = (fn) => (v, ...more) => { if (v instanceof Text) return String(v); if (typeof v !== 'string') return null; const r = fn(v, ...more); return r === null || secretLike(v) ? null : r; };

const places = new Map(); // tracked file → its number in git ls-files
export function numberPaths(files) { files.forEach((f, i) => places.set(f, i + 1)); }

const RAW = {
  path: safe((v) => (/^[\p{L}\p{M}\p{N} ._\-+@#~,()[\]{}&'"\\|!%^$/]{1,400}$/u.test(v) ? v : null)),
  name: safe((v, eco) => (Object.hasOwn(NAMES, eco) && /[A-Za-z]/.test(v) && NAMES[eco].test(v) && !oddName(v) ? v : null)),
  version: safe((v) => (LABEL.test(v) || (v.length <= 120 && REF.test(v)) ? v : v.length <= 120 && words(v, 12).length && words(v, 12).every(versionWord) ? v : null)),
  // [host[:port]/]path[:tag]; user names, passwords and digests are dropped before this
  image: safe((v) => {
    const m = v.match(/^((?:[A-Za-z0-9.-]{1,80}(?::\d{1,5})?\/)?[a-z0-9][a-z0-9._/-]{0,120})(?::([A-Za-z0-9_][A-Za-z0-9_.-]{0,60}))?$/);
    if (!m || oddName(m[1].replace(/^[^/]*[.:][^/]*\//, ''))) return null;
    return m[2] === undefined || versionWord(m[2]) || /^[a-z]{1,16}$/.test(m[2]) ? v : `${m[1]}:${WITHHELD}`;
  }),
  advisory: safe(like(/^[A-Za-z][A-Za-z0-9]{1,15}(?:[-_:][A-Za-z0-9._]{1,24}){1,6}$/)),
  code: safe(like(/^[A-Z][A-Za-z_]{1,40}$/)),
  commit: (v) => (typeof v === 'string' && /^(?:[0-9a-f]{40}|[0-9a-f]{64})$/.test(v) ? v : null),
  id: (v) => (typeof v === 'string' && /^(?:secret|vuln|risk)-[0-9a-f]{8}$/.test(v) ? v : null),
  batch: (v) => (typeof v === 'string' && /^batch-\d{8}T\d{6}Z-[0-9a-f]{4}$/.test(v) ? v : null),
  stamp: (v) => (typeof v === 'string' && /^\d{4}-?\d\d-?\d\dT\d\d:?\d\d:?\d\d(?:\.\d{1,3})?Z$/.test(v) ? v : null),
  sha: (v) => (typeof v === 'string' && /^[0-9a-f]{64}$/.test(v) ? v : null),
  // a sentence a person wrote: words, places and numbers, nothing that looks like a secret or an assignment
  prose: safe((v) => (v.length <= 1000 && /^[\p{L}\p{M}\p{N}\s.,;:!?'"()[\]/@#%&+*<>^~|_—–-]*$/u.test(v.replace(/(^|\s)[<>=!~]{1,2}=(?=\s)/g, ' ')) && !/:\/\/[^\s/]*@/.test(v) ? v.replace(/\s+/g, ' ') : null)),
  // an entry of --private or --public, and the address of the advisory source
  listed: safe(like(/^[@\w.~*/-]{1,200}$/)),
  source: safe(like(/^https?:\/\/[^\s@]{1,300}$/)),
  // what the user typed on the command line
  typed: (v) => (typeof v === 'string' && v.length <= 1000 && !/[\0-\x1f\x7f]/.test(v) && !TOKENS.some((re) => re.test(v)) ? v : null),
  command: safe((v) => (v.length <= 1000 && !/[\0-\x08\x0b-\x1f\x7f]|:\/\/[^\s/]*@/.test(v) ? v : null)),
  text: (v) => (v instanceof Text ? String(v) : null),
  int: (v) => (Number.isInteger(v) && v >= 0 ? v : null),
  bool: (v) => v === true,
  key: (v) => (typeof v === 'string' && /^(?:[0-9a-f]{8}|reader)$/.test(v) ? v : null),
};
export const fits = (shape, v, ...more) => RAW[shape](v, ...more) !== null;
// S.path(x), S.name(x, ecosystem), ...: a Text of the value, or of "(withheld)"
export const S = Object.fromEntries(Object.entries(RAW).map(([k, fn]) => [k, (v, ...more) => { const r = fn(v, ...more); return text(r === null ? WITHHELD : String(r), v instanceof Text ? Text.made(v) : { shape: k, of: [v, ...more] }); }]));
S.path = (v) => { const r = RAW.path(v); return text(r ?? (places.has(v) ? `(withheld path: file ${places.get(v)} of git ls-files)` : '(withheld path)'), v instanceof Text ? Text.made(v) : { shape: 'path', of: [v] }); };
export const at = (file, line) => (line ? T`${S.path(file)}:${line}` : S.path(file));

// [{ file, line }] → one text per file with all its lines
export function byFile(places) {
  const files = new Map();
  for (const { file, line } of places) { if (!files.has(file)) files.set(file, []); files.get(file).push(line); }
  return [...files].map(([file, [first, ...more]]) => T`${at(file, first)}${more.length ? T`,${join(more, ',')}` : T``}`);
}

// ------------------------------------------------------------------ records

const list = (fn) => (v) => (Array.isArray(v) ? v.map((x) => fn(x)).filter((x) => x !== null) : []);
const or = (fn, other = WITHHELD) => (v, rec) => fn(v, rec) ?? other;
const file = (v) => String(S.path(v));
const STATUS = oneOf('confirmed', 'unverified', 'false-positive');
const SEVERITY = oneOf('critical', 'high', 'medium', 'low', 'unknown');
const CLASS = oneOf('secret', 'vulnerability', 'risky-pattern');
const RULE = oneOf('secret_pem', 'secret_aws', 'secret_token', 'twilio_sid', 'credential_value', 'known-advisory', 'shell-pipe-to-shell', 'shell-eval', 'shell-rm-unquoted', 'shell-chmod-broad', 'node-eval', 'node-pipe-to-shell', 'node-rm-interpolated', 'node-chmod-broad');
const ECOSYSTEM = oneOf(...Object.keys(NAMES));
const PART = oneOf('secrets in files', 'secrets in history', 'advisories', 'shell patterns', 'node patterns');
const packaged = (v, rec) => RAW.name(v, rec.ecosystem) ?? WITHHELD;

const FINDING = {
  id: or(RAW.id), class: or(CLASS), rule: or(RULE), severity: or(SEVERITY), where: oneOf('history', 'file'), file, line: RAW.int, lines: list(RAW.int), commit: RAW.commit,
  package: packaged, ecosystem: or(ECOSYSTEM), version: or(RAW.version), advisory: or(RAW.advisory), aliases: list(RAW.advisory), affected_range: or(RAW.prose), in_range: or(oneOf('yes', 'no', 'unknown')),
  evidence: or(RAW.prose), status: or(STATUS), reason: or(RAW.prose),
};
const TABLES = {
  finding: FINDING,
  component: { name: packaged, ecosystem: or(ECOSYSTEM), version: or(RAW.version), file, line: RAW.int, advisories: (v) => RAW.int(v), held: RAW.text },
  coverage: { part: or(PART), status: or(oneOf('complete', 'best-effort', 'partial', 'skipped', 'failed', 'not completed')), reason: or(RAW.text), not_judged: RAW.int, not_judged_in_tests: RAW.int, not_read: RAW.int },
  place: { file, line: RAW.int, test: RAW.bool },
  scan: { offline: RAW.bool, url: or(RAW.source), privateNames: list(RAW.listed), publicNames: list(RAW.listed) },
  refused: { id: or(RAW.id), reason: or(RAW.prose) },
  sweep: { cmd: or(RAW.command), rc: RAW.int },
};
const rec = (table) => (v) => publishOne(table, v);
TABLES.result = { stamp: or(RAW.stamp), verdict: or(RAW.text), coverage: list(rec('coverage')), findings: list(rec('finding')), components: list(rec('component')), notes: list(RAW.text), limits: list(RAW.text) };
TABLES.places = { part: or(PART), places: list(rec('place')) };
TABLES.unjudged = { stamp: or(RAW.stamp), parts: list(rec('places')) };
TABLES.batch = { batch_id: or(RAW.batch), approved: RAW.bool, approved_by: RAW.prose, approved_at: RAW.stamp, approved_items_sha256: RAW.sha, scan: rec('scan'), items: list(rec('finding')), refused: list(rec('refused')) };
TABLES.ledger = {
  batch_id: or(RAW.batch), at: or(RAW.stamp), status: or(oneOf('approved', 'red-test', 'fixed', 'pass', 'red', 'reverted')), approved_by: RAW.prose, items: list(RAW.id), id: RAW.id,
  test: RAW.command, test_file: RAW.typed, test_sha256: RAW.sha, rc: RAW.int, unread: RAW.bool, gaps: list((v) => (v instanceof Text ? String(v) : RAW.prose(v))), elsewhere: list(file), rule_lines_after: RAW.int, not_judged: list(RAW.key), judged_by: RAW.prose, read: list(RAW.key), unseen: oneOf('open', 'gone'), sweep: rec('sweep'),
};

const published = new WeakSet();
function publishOne(table, v) {
  const out = {};
  if (!v || typeof v !== 'object') return out;
  for (const [k, fn] of Object.entries(TABLES[table])) if (Object.hasOwn(v, k) && v[k] !== undefined) out[k] = fn(v[k], v);
  if (table === 'result') out.counts = countFindings(out.findings);
  published.add(out);
  return out;
}
export const publish = (table, v) => publishOne(table, v);
// counts are made here, from fields already shaped
function countFindings(findings) {
  const c = {};
  for (const f of findings) { c[f.status] = c[f.status] || {}; c[f.status][f.severity] = (c[f.status][f.severity] || 0) + 1; }
  return c;
}

// ------------------------------------------------------------------ writers

const must = (v) => { if (!published.has(v)) throw new TypeError('only a published record is written'); return v; };
export const say = (t) => { console.log(shown(t)); };
export const warn = (t) => { console.error(shown(t)); };
export const sayJson = (r) => { console.log(JSON.stringify(must(r), null, 2)); };
// The list of every line that was not judged is a file of its own, when there is one.
export const listOf = (base) => `${base}-not-judged.md`;
export function writeReport(base, result, markdown, unjudged) {
  must(result); must(unjudged);
  fs.writeFileSync(`${base}.md`, shown(markdown), { mode: 0o600 });
  fs.writeFileSync(`${base}.json`, `${JSON.stringify(result, null, 2)}\n`, { mode: 0o600 });
  if (unjudged.parts.length) fs.writeFileSync(listOf(base), shown(renderUnjudged(unjudged)), { mode: 0o600 });
}
// the report on the terminal; notes: those of the report, with the names that are held back counted
export function sayReport(r, target, notes) {
  must(r);
  const open = r.findings.filter((f) => f.status !== 'false-positive');
  const lines = [`Security audit ${r.stamp}`, r.verdict, ...r.coverage.map((c) => `  ${c.part}: ${c.status} — ${c.reason}`),
    ...open.slice(0, 40).map((f) => `  ${f.id} ${f.status} ${f.severity} ${describe(f)}${f.package ? ` ${f.package} ${f.version}` : ''}`)];
  if (open.length > 40) lines.push(`  ... and ${open.length - 40} more in the report`);
  addAll(lines, notes.map((n) => `  NOTE: ${shown(n)}`), [`Report: ${shown(S.typed(target))}.md (+ .json)`]);
  console.log(lines.join('\n'));
}
export function writeState(dir, name, record, { append = false } = {}) {
  fs.mkdirSync(dir, { recursive: true });
  // open findings must not be committed by accident
  if (!fs.existsSync(path.join(dir, '.gitignore'))) fs.writeFileSync(path.join(dir, '.gitignore'), '*\n');
  if (append) fs.appendFileSync(path.join(dir, name), `${JSON.stringify(must(record))}\n`);
  else atomicWrite(path.join(dir, name), `${JSON.stringify(must(record), null, 2)}\n`);
}
// The one request: an ecosystem and a name that has the shape of one.
export function ask(base, ecosystem, name, pageToken) {
  if (ECOSYSTEM(ecosystem) === null || RAW.name(name, ecosystem) === null) throw new AuditError(T`a name without the shape of a package name is not sent`);
  const body = { package: { ecosystem, name }, ...(typeof pageToken === 'string' ? { page_token: pageToken } : {}) };
  return fetch(`${base}/v1/query`, { method: 'POST', redirect: 'error', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body), signal: AbortSignal.timeout(30000) });
}

// ------------------------------------------------------------------ between the processes

// A part of the audit runs in a child process (security-audit-part.mjs) and tells its
// results on its standard output, one JSON value on a line. What it sends is not trusted:
// nothing in a message can say that a text is checked. A Text is taken apart into what it
// was made from, the parent makes it again and shapes each value itself:
//   { w: number of a sentence, v: [Text or number or null] }   T`...`
//   { j: number of a separator, v: [...] }                     join()
//   { s: shape, a: [raw values] }                              S.shape()
// The sentences go ahead, once each, and the parent takes only those that stand in the
// source of the audit itself, so no other words can be shown.
const SEPARATORS = [', ', '; ', ',', ' or '];
const SENT_SHAPES = new Set(['path', 'name', 'version', 'image', 'advisory', 'code', 'commit', 'prose', 'typed']);
export const MAX_STRING = 4096;
// A longer text has no shape; its begin alone must not look as if it had one.
export const clip = (v) => (v.length <= MAX_STRING ? v : `${v.slice(0, MAX_STRING)}\0`);
const numbers = new Map(); // sentence → its number
function takenApart(v, fresh) {
  if (typeof v === 'number' && Number.isFinite(v)) return v;
  if (!(v instanceof Text)) return null;
  const { words, sep, shape, of } = Text.made(v);
  if (words) { if (!numbers.has(words)) { numbers.set(words, numbers.size); fresh.push(words.raw); } return { w: numbers.get(words), v: of.map((x) => takenApart(x, fresh)) }; }
  if (sep !== undefined && SEPARATORS.includes(sep)) return { j: SEPARATORS.indexOf(sep), v: of.map((x) => takenApart(x, fresh)) };
  if (shape && SENT_SHAPES.has(shape)) return { s: shape, a: of.map((x) => (typeof x === 'string' ? clip(x) : null)) };
  throw new TypeError('this Text cannot be sent');
}
function writeOut(value) {
  const bytes = Buffer.from(`${value}\n`);
  // written at once, so that a loop that follows does not hold it back
  for (let at = 0; at < bytes.length;) {
    try { at += fs.writeSync(1, bytes, at); } catch (e) { if (e.code !== 'EAGAIN') throw e; Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 5); }
  }
}
export function tell(message) {
  const fresh = []; const body = JSON.stringify(message, function (k, v) { return this[k] instanceof Text ? takenApart(this[k], fresh) : v; });
  if (fresh.length) writeOut(JSON.stringify({ words: fresh }));
  writeOut(body);
}

let source = null; // of the modules that make a Text for a part
function isOurs(parts) {
  source ??= ['security-audit-core.mjs', 'security-advisories.mjs', 'security-audit-part.mjs', 'security-output.mjs'].map((f) => fs.readFileSync(new URL(f, import.meta.url), 'utf8').replace(/\r\n/g, '\n')).join('\n');
  return parts.every((p, i) => typeof p === 'string' && !/[`\\]|\$\{/.test(p) && source.includes(`${i ? '}' : 'T`'}${p}${i === parts.length - 1 ? '`' : '${'}`));
}
export class MalformedAnswer extends Error {}
const no = () => { throw new MalformedAnswer('not in the agreed form'); };
const hasOnly = (v, a, b) => Object.keys(v).length === 2 && Object.hasOwn(v, a) && Object.hasOwn(v, b) && Array.isArray(v[b]);
// → { learn(words), text(v) }: makes the Texts of one child. typed: what the user typed, the only values of that shape.
export function textReader(typed = []) {
  const known = []; const mine = new Set(typed);
  const make = (v, depth) => {
    if (typeof v === 'number') return Number.isFinite(v) ? v : no();
    if (v === null) return null;
    if (typeof v !== 'object' || Array.isArray(v) || depth > 20) return no();
    if (hasOnly(v, 'w', 'v')) { const parts = Number.isInteger(v.w) ? known[v.w] : null; return parts && v.v.length === parts.length - 1 ? T(parts, ...v.v.map((x) => make(x, depth + 1))) : no(); }
    if (hasOnly(v, 'j', 'v')) return Number.isInteger(v.j) && v.j >= 0 && v.j < SEPARATORS.length ? join(v.v.map((x) => make(x, depth + 1)), SEPARATORS[v.j]) : no();
    if (!hasOnly(v, 's', 'a') || !SENT_SHAPES.has(v.s) || v.a.length < 1 || v.a.length > 2 || !v.a.every((x) => x === null || (typeof x === 'string' && x.length <= MAX_STRING + 1))) return no();
    return v.s === 'typed' && !mine.has(v.a[0]) ? no() : S[v.s](...v.a);
  };
  return {
    learn(list) { if (!Array.isArray(list) || known.length + list.length > 10000) no(); for (const parts of list) { if (!Array.isArray(parts) || !parts.length || !isOurs(parts)) no(); known.push(Object.assign([...parts], { raw: [...parts] })); } },
    text(v) { const t = v && typeof v === 'object' ? make(v, 0) : no(); return t instanceof Text ? t : no(); },
  };
}

// ------------------------------------------------------------------ the report

const cell = (s) => String(s ?? '').replace(/[\r\n]+/g, ' ').replace(/\|/g, '\\|');
// the state of the pattern parts, in one sentence, wherever a result could look like a proof
export const BEST_EFFORT = T`Shell and Node patterns are best effort: an ordinary command can be missed too, so a clean result is no proof of safety.`;
// push(...items) overflows the stack when a hostile input makes the list very long
export const addAll = (list, ...parts) => { for (const items of parts) for (const x of items) list.push(x); };

const table = (head, rows) => [`| ${head.join(' | ')} |`, `|${head.map(() => '---').join('|')}|`, ...rows.map((r) => `| ${r.map(cell).join(' | ')} |`)];
const where = (f) => { const l = f.lines?.length ? f.lines.join(', ') : f.line; return `${f.file}${l ? `:${l}` : ''}${f.commit ? ` in commit ${f.commit.slice(0, 12)}` : ''}`; };
export const place = (f) => text(where(must(f)));
export const describe = (f) => text(`${must(f).advisory || f.rule} ${where(f)}`);

function renderUnjudged(u) {
  const out = [`## Security Audit — ${u.stamp}: lines not judged`, '', 'A word of the rules, or a slash, stands on each of these lines in a form the audit does not read. Most are harmless; the audit cannot tell. These are only the lines it knows about.', '', String(BEST_EFFORT), ''];
  for (const { part, places } of u.parts) addAll(out, [`### ${part}: ${linesText(places.length)}, ${places.filter((p) => p.test).length} of them in test files`], places.map((p) => `- ${p.file}:${p.line}${p.test ? ' (test file)' : ''}`), ['']);
  return text(`${out.join('\n')}\n`);
}

// `rules`: [[rule, Text]], what the audit looks for
export function renderMarkdown(r, rules) {
  must(r);
  const out = [`## Security Audit — ${r.stamp}`, '', '### Verdict', r.verdict, '', '### Coverage', ...table(['Part', 'Status', 'What was read, or why not'], r.coverage.map((c) => [c.part, c.status, c.reason])), '', String(BEST_EFFORT), ''];
  const open = r.findings.filter((f) => f.status !== 'false-positive');
  const closed = r.findings.filter((f) => f.status === 'false-positive');
  const rows = (l) => l.map((f) => [f.id, f.status, f.severity, f.advisory || f.rule, where(f), f.package ? `${f.package} ${f.version}` : '', f.package ? `${f.affected_range} — in range: ${f.in_range}` : f.evidence, f.reason]);
  const head = ['Id', 'Status', 'Severity', 'Rule or advisory', 'Place', 'Package and version', 'Evidence or affected range', 'Reason'];
  addAll(out, [`### Findings to read (${open.length})`], open.length ? table(head, rows(open)) : ['none'], ['']);
  addAll(out, [`### False positives and advisories that do not apply (${closed.length})`], closed.length ? table(head, rows(closed)) : ['none'], ['']);
  if (r.components.length) {
    addAll(out, [`### Components in use (${r.components.length})`], table(['Package', 'Ecosystem', 'Version', 'File', 'Advisories'], r.components.map((c) => [c.name, c.ecosystem, c.version, `${c.file}${c.line ? `:${c.line}` : ''}`, c.advisories === null ? `not looked up${c.held ? ': see the notes' : ''}` : c.advisories === 0 ? 'OSV lists none' : c.advisories])));
    if (r.components.some((c) => c.advisories === 0)) out.push('', 'OSV lists no advisory for the packages marked "OSV lists none"; it also gives that answer for a name it does not know.');
    out.push('');
  }
  if (r.notes.length) addAll(out, ['### Notes'], r.notes.map((n) => `- ${n.replace(/[\r\n]+/g, ' ')}`), ['']);
  out.push('### What this audit looks for', ...table(['Rule', 'Meaning'], rules.map(([k, v]) => [k, shown(v)])), '');
  out.push('### What this audit cannot see', ...r.limits.map((l) => `- ${l}`), '');
  return text(`${out.join('\n')}\n`);
}

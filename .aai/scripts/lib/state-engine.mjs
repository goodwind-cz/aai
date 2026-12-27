// state-engine.mjs — the shared STATE.yaml structural LINE ENGINE
// (CHANGE-0009 / spec-mechanize-deterministic-ticks D5).
//
// Extracted VERBATIM from state.mjs (CHANGE-0006 / SPEC-0012 D2/D3) so the
// transactional CLI, metrics-flush.mjs, and orchestration-dispatch.mjs share
// ONE implementation of the block/line machinery: no YAML library — a target
// top-level block is located by its column-0 key and ONLY the lines inside it
// are edited; comments, key order, and every other line survive byte-identical
// by construction. The commented schema header can never be mistaken for a real
// field (column-0 match — the CHANGE-0005 timestamp-regex mishap class).
//
// The engine NEVER re-serializes a whole file: writeState re-emits the exact
// line array (atomic tmp + optimistic concurrency recheck + rename).
//
// Error posture: every refusal goes through engineFail(), which prints
// `<prefix>: <message>` and exits — callers set their own prefix via
// setEngineFailPrefix('state' | 'metrics-flush' | ...) so stderr text stays
// byte-identical to the pre-extraction behavior (the 50+-test state suite
// guards this refactor).

import fs from 'node:fs';
import { BLOCK_SCALAR_REST_RE, TOP_KEY_RE, duplicateKeys, inlineChildConflicts, joinLines, lineEnding, splitLines } from './state-core.mjs';
import { nowIso } from './iso-time.mjs';

// --- failure channel ----------------------------------------------------------

let FAIL_PREFIX = 'state-engine';

export function setEngineFailPrefix(prefix) {
  FAIL_PREFIX = prefix;
}

export function engineFail(msg, code = 2) {
  console.error(`${FAIL_PREFIX}: ${msg}`);
  process.exit(code);
}

const fail = (msg, code = 2) => engineFail(msg, code);

// Re-exported so the 6 existing importers of `nowIso` from this module stay
// untouched (CHANGE-0184 / spec-dispatch-state-sweep D7). The definition
// lives in ./iso-time.mjs — never redefine it here.
export { nowIso };

// --- load / atomic write (SPEC-0012 D3) ----------------------------------------

export function loadState(statePath) {
  if (!fs.existsSync(statePath)) fail(`STATE file not found: ${statePath}`);
  const raw = fs.readFileSync(statePath, 'utf8');   // exact bytes for the pre-rename concurrency recheck
  const { lines, trailingNewline } = splitLines(raw);
  const dups = duplicateKeys(lines);
  if (dups.length > 0) {
    fail(`refusing to edit ${statePath}: it ALREADY has duplicate top-level key(s) `
      + `[${dups.map(d => `${d.key} x${d.count}`).join(', ')}] — repair first with: `
      + `node .aai/scripts/check-state.mjs --repair ${statePath}`, 1);
  }
  return { lines, trailingNewline, eol: lineEnding(raw), raw, statePath };
}

export function injectCrash(point) {
  if (process.env.AAI_STATE_INJECT_CRASH === point) {
    // Die UNCLEANLY at exactly this point (deterministic kill-mid-write tests).
    process.kill(process.pid, 'SIGKILL');
  }
}

export function writeState(statePath, lines, trailingNewline, expectedRaw, { eol = '\n' } = {}) {
  const dups = duplicateKeys(lines);
  if (dups.length > 0) {
    fail(`refusing to write ${statePath}: the mutation would create duplicate top-level key(s) `
      + `[${dups.map(d => d.key).join(', ')}] — original file preserved`, 1);
  }
  const conflicts = inlineChildConflicts(lines);
  if (conflicts.length > 0) {
    fail(`refusing to write ${statePath}: the mutation would splice child lines under an `
      + `inline-valued top-level header [${conflicts.map(c => c.key).join(', ')}] (invalid YAML) `
      + '— original file preserved', 1);
  }
  const content = joinLines(lines, trailingNewline).replaceAll('\n', eol);
  const tmp = `${statePath}.tmp-${process.pid}`;
  if (process.env.AAI_STATE_INJECT_CRASH === 'during-write') {
    // Simulate a crash mid-write: partial tmp content, then die. The TARGET is
    // untouched — rename below is the sole commit point.
    fs.writeFileSync(tmp, content.slice(0, Math.floor(content.length / 2)));
    process.kill(process.pid, 'SIGKILL');
  }
  fs.writeFileSync(tmp, content);
  injectCrash('before-rename');
  if (process.env.AAI_STATE_INJECT_CONCURRENT === 'before-rename') {
    // Test-only fault hook: simulate a SECOND writer committing between our
    // load and our rename (deterministic lost-update race).
    fs.appendFileSync(statePath, '# concurrent-writer marker (test injection)\n');
  }
  // Optimistic concurrency recheck (single-writer posture, W4): if the target
  // no longer matches the bytes captured at load, another writer committed in
  // between — renaming our stale copy over it would silently LOSE that write.
  if (expectedRaw !== undefined && fs.readFileSync(statePath, 'utf8') !== expectedRaw) {
    fs.rmSync(tmp, { force: true });
    fail(`concurrent modification detected: ${statePath} changed after it was read `
      + '— no write performed; re-run the command to retry on the fresh file', 1);
  }
  fs.renameSync(tmp, statePath);   // atomic on same-filesystem POSIX
}

export function bumpUpdatedAt(lines, stampIso) {
  const stamp = `updated_at_utc: ${stampIso ?? nowIso()}`;
  for (let i = 0; i < lines.length; i += 1) {
    if (/^updated_at_utc:/.test(lines[i])) { lines[i] = stamp; return; }
  }
  lines.push(stamp);
}

// --- block engine (SPEC-0012 D2) ------------------------------------------------

export function findBlock(lines, key) {
  for (let i = 0; i < lines.length; i += 1) {
    const m = lines[i].match(TOP_KEY_RE);
    if (!m || m[1] !== key) continue;
    let end = lines.length;
    for (let j = i + 1; j < lines.length; j += 1) {
      const l = lines[j];
      if (l.startsWith('#') || l.startsWith('---')) continue;
      if (TOP_KEY_RE.test(l)) { end = j; break; }
    }
    return { start: i, end };
  }
  return null;
}

// Ensure a top-level block exists; create it (header + defaultLines) before the
// real `updated_at_utc:` line (or at EOF) when missing.
export function ensureBlock(lines, key, defaultLines = []) {
  let b = findBlock(lines, key);
  if (b) return b;
  let insertAt = lines.length;
  for (let i = 0; i < lines.length; i += 1) {
    if (/^updated_at_utc:/.test(lines[i])) { insertAt = i; break; }
  }
  lines.splice(insertAt, 0, `${key}:`, ...defaultLines, '');
  return findBlock(lines, key);
}

// Edit one top-level block in place: fn(blockLines) returns the new block lines.
// Refuses (exit 1) when the block header carries an inline value (`metrics: {}`,
// `metrics: null`, ...): splicing nested lines under it would write invalid YAML
// (mapping value given twice) — refuse rather than corrupt (D2 posture; review
// W2). `opts.allowInline` whitelists a header rest the caller converts itself
// (e.g. set-phase handles `active_work_items: []`).
export function editBlock(lines, key, fn, defaultLines = [], opts = {}) {
  const b = ensureBlock(lines, key, defaultLines);
  const header = lines[b.start];
  const rest = header.slice(header.indexOf(':') + 1).trim();
  if (rest !== '' && !rest.startsWith('#') && !(opts.allowInline && opts.allowInline.test(rest))) {
    fail(`refusing to edit top-level block "${key}": its header carries an inline value `
      + `(\`${header.trim()}\`) that the line engine cannot safely splice nested lines under `
      + `— convert it to block form (bare \`${key}:\` header) by hand first; file preserved`, 1);
  }
  const blockLines = lines.slice(b.start, b.end);
  const next = fn(blockLines) ?? blockLines;
  lines.splice(b.start, b.end - b.start, ...next);
}

export function indentOf(line) {
  const m = line.match(/^ */);
  return m ? m[0].length : 0;
}

// Number of lines the field starting at blockLines[idx] occupies (the field
// line plus any more-indented continuation lines: `>-` scalars, list items).
// Blank lines are legal INSIDE block scalars (YAML spec): a blank run belongs
// to the span only when a MORE-indented continuation follows it — stopping at
// the first blank orphaned post-blank paragraphs of hand-edited `>-` fields on
// clear/overwrite (review-20260707T081303Z W2). Otherwise the field ends there.
//
// ZERO-RELATIVE-INDENT lists (validation-ISSUE-0007-20260715T233312Z): when
// the key line is BARE (`key:` with no inline value), YAML allows its block
// sequence's `- ` items to sit at the SAME column as the key — that sequence
// IS the key's value, so those equal-indent item lines join the span too.
// Excluding them made every whole-field rewrite (setField / listFieldLines /
// nullFieldIfPresent — e.g. the metrics-flush full reset writing
// `report_paths: []`) truncate one line short and leave the items orphaned
// below the replacement: invalid YAML. A sibling KEY at equal indent still
// terminates the span — keys never start with `- `, so the item shape
// distinguishes them. An equal-indent `- ` line here can never belong to a
// PARENT structure: a parent sequence's dash column is always at least 2 left
// of the keys of the mapping it contains (compact mappings put their keys
// right of the dash), so under a bare key at this indent an equal-indent item
// is that key's own 0-relative sequence by construction. Nested deeper lists
// were already included by the strict `>` case; keys with an inline value
// (incl. `>-`/`|` block-scalar headers) keep the strict `>` behavior — an
// equal-indent `- ` after those is NOT part of the value (the lint in
// check-state.mjs reports that shape as an orphan).
export function fieldSpan(blockLines, idx, indent) {
  const rest = blockLines[idx].slice(blockLines[idx].indexOf(':') + 1).trim();
  const bareKey = rest === '' || rest.startsWith('#');
  const inSpan = l => indentOf(l) > indent
    || (bareKey && indentOf(l) === indent && /^-(\s|$)/.test(l.slice(indent)));
  let n = 1;
  for (let j = idx + 1; j < blockLines.length; j += 1) {
    const l = blockLines[j];
    if (l.trim() === '') {
      let k = j;
      while (k < blockLines.length && blockLines[k].trim() === '') k += 1;
      if (k < blockLines.length && inSpan(blockLines[k])) {
        n = k - idx + 1;   // the blank run + its continuation join the span
        j = k;
        continue;
      }
      break;
    }
    if (inSpan(l)) n += 1;
    else break;
  }
  return n;
}

export function fieldRe(indent, name) {
  return new RegExp(`^ {${indent}}${name}:(\\s|$)`);
}

export function scalarLine(indent, name, value) {
  return `${' '.repeat(indent)}${name}: ${value}`;
}

// A plain scalar YAML could misparse: `: ` / trailing `:` (second mapping
// value), ` #` (comment opener), leading indicator characters, or leading/
// trailing whitespace. Already-safe values (paths, refs, timestamps, enums)
// never match, so they stay unquoted and diffs stay minimal (review W3).
export function needsQuoting(v) {
  if (v === '') return true;
  if (/^[\s#\[\]{}&*!|>%@`"',]/.test(v)) return true;   // leading indicator char
  if (/^[?:-](\s|$)/.test(v)) return true;              // `- x` / `? x` / `: x` / bare
  if (/:(\s|$)/.test(v)) return true;                   // `k: v` inside, or trailing colon
  if (/\s#/.test(v)) return true;                       // opens a comment mid-value
  if (/\s$/.test(v)) return true;                       // trailing whitespace
  return false;
}

// Quote a USER-SUPPLIED plain-scalar value when needed (single-quoted, `'`
// doubled). Newlines/control chars cannot live on a single plain-scalar line at
// all — reject exit 2 before any write (free-text belongs in `>-` fields).
export function yq(value) {
  const s = String(value);
  if (/[\r\n\t\0]/.test(s)) {
    fail(`value ${JSON.stringify(s)} contains a newline/control character — not representable `
      + 'as a plain scalar field (use a free-text --notes/--rationale style field)');
  }
  return needsQuoting(s) ? `'${s.replace(/'/g, "''")}'` : s;
}

// A YAML double-quoted scalar accepts every JSON string escape. JSON.stringify
// leaves a few code points raw that YAML 1.1 readers treat as line breaks
// (U+0085, U+2028, U+2029) or refuse as non-printable, so those are escaped too.
export function yamlQuoted(text) {
  return JSON.stringify(text).replace(/[\u007f-\u009f\u2028\u2029\ufeff\ufffe\uffff]/g,
    ch => `\\u${ch.charCodeAt(0).toString(16).padStart(4, '0')}`);
}

// Free-text values are always written as `>-` block scalars (D2 normalization).
// A bare CR is a line break to YAML, so it splits the text too.
export function textFieldLines(indent, name, text) {
  const sp = ' '.repeat(indent);
  const out = [`${sp}${name}: >-`];
  const segs = String(text).split(/\r\n?|\n/).map(s => s.trim()).filter(s => s !== '');
  if (segs.length === 0) return [scalarLine(indent, name, 'null')];
  for (const seg of segs) out.push(`${sp}  ${seg}`);
  return out;
}

export function listFieldLines(indent, name, items) {
  if (!items || items.length === 0) return [scalarLine(indent, name, '[]')];
  const sp = ' '.repeat(indent);
  const out = [`${sp}${name}:`];
  for (const it of items) out.push(`${sp}  - ${yq(it)}`);
  return out;
}

// Why the field `name` cannot be replaced line by line, or null. A field is its
// key line plus the deeper lines under it (fieldSpan). Anything YAML may still
// count to it outside those lines, or a comment a replacement would drop, is a
// problem -> { why, lines }. Nothing is ever deleted to repair one.
export function entryProblem(blockLines, indent, name) {
  const blank = l => /^\s*(?:#|$)/.test(l);
  const first = blockLines.findIndex((l, i) => i > 0 && !blank(l));
  if (first === -1) return null;
  if (indentOf(blockLines[first]) !== indent) return { why: `the fields are not indented by ${indent} spaces`, lines: [blockLines[first]] };
  const anyKey = new RegExp(`^ {${indent}}(["']?)${name}\\1\\s*:(\\s|$)`);
  const keys = blockLines.map((l, i) => (i > 0 && anyKey.test(l) ? i : -1)).filter(i => i !== -1);
  if (keys.length === 0) return null;
  if (keys.length > 1) return { why: `${name} stands ${keys.length} times`, lines: keys.map(i => blockLines[i]) };
  const at = keys[0];
  if (!fieldRe(indent, name).test(blockLines[at])) return { why: `the key ${name} is spelled another way`, lines: [blockLines[at]] };
  const end = at + fieldSpan(blockLines, at, indent);
  const nested = blockLines.slice(at + 1, end);
  const inline = blockLines[at].slice(blockLines[at].indexOf(':') + 1).trim();
  if (/^[&!]/.test(inline)) return { why: 'the value has a YAML tag or anchor', lines: [blockLines[at]] };
  const depth = BLOCK_SCALAR_REST_RE.test(inline) ? indentOf(nested.find(l => l.trim() !== '') ?? '') : Infinity;
  const comments = nested.filter(l => /^\s*#/.test(l) && indentOf(l) < depth);
  if (comments.length > 0) return { why: 'a comment stands inside the value', lines: comments };
  if (depth === Infinity && !endsInside([inline, ...nested].join('\n'))) return { why: 'the value does not end in its own lines', lines: blockLines.slice(at, end) };
  let from = end;
  while (from < blockLines.length && blank(blockLines[from])) from += 1;
  const isEntry = l => indentOf(l) === indent && !/^\s*-(\s|$)/.test(l) && /^\s*\?(\s|$)|:(\s|$)/.test(l);
  if (from === blockLines.length || isEntry(blockLines[from])) return null;
  let to = from + 1;
  while (to < blockLines.length && !blank(blockLines[to]) && !isEntry(blockLines[to])) to += 1;
  return { why: 'lines after the value may still belong to it', lines: blockLines.slice(from, to) };
}

// The first line of a quoted or flow value that runs over line `at`, or null:
// a key found there is text of that value, not a key.
export function valueOver(lines, at) {
  for (let i = 0; i < at; i += 1) {
    if (/^\s*(?:#|$)/.test(lines[i])) continue;
    const dash = /^\s*(?:[-?:]\s+)*/.exec(lines[i])[0];
    const rest = lines[i].slice(dash.length);
    const value = /^(?:"(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|[^\s"'[{][^]*?)\s*:\s+([^]*)$/.exec(rest)?.[1] ?? rest;
    const bare = value.replace(/^(?:[&!]\S*\s+)*/, '');
    if (BLOCK_SCALAR_REST_RE.test(bare.trim())) {
      const indent = indentOf(lines[i]);
      while (i + 1 < at && (lines[i + 1].trim() === '' || indentOf(lines[i + 1]) > indent)) i += 1;
      continue;
    }
    if (!/^["'[{]/.test(bare)) continue;
    let end = i;
    while (end < at && !endsInside([bare, ...lines.slice(i + 1, end + 1)].join('\n'))) end += 1;
    if (end >= at) return lines[i];
    i = end;
  }
  return null;
}

// True unless a quoted or flow value is still open at the end of `text`.
function endsInside(text) {
  if (!/^["'[{]/.test(text)) return true;
  let open = 0;
  for (let i = 0; i < text.length; i += 1) {
    const c = text[i];
    if ((c === '"' || c === "'") && (i === 0 || /[\s[{,:]/.test(text[i - 1]))) {
      for (i += 1; i < text.length && text[i] !== c; i += 1) {
        if (c === '"' && text[i] === '\\') i += 1;
        else if (c === "'" && text[i + 1] === "'" && text[i] === "'") i += 1;
      }
      if (i >= text.length) return false;
    } else if (c === '[' || c === '{') open += 1;
    else if (c === ']' || c === '}') open -= 1;
    if (open === 0) return true;
  }
  return open === 0;
}

// --- the exact form of the verdict regions (spec-typed-scope-and-waiver-writes D4)

// What state.mjs, metrics-flush, ride-handoff, check-state --repair and
// STATE_TEMPLATE.yaml write into `last_validation` and `metrics`: one field per
// line, two spaces per level, no quotes around a key. A new field in one of the
// writers belongs here too (TEST-007 writes every field and reads it back).
export const REF_RE = /^[A-Z]+-\d+$/;
// Doc-id slug shape.
export const SLUG_RE = /^(?=[a-z0-9-]{3,53}$)[a-z0-9]+(?:-[a-z0-9]+)*$/;
const VERDICT = v => ['pass', 'fail', 'not_run'].includes(v);
const SCALAR = v => !needsQuoting(v) || /^'(?:[^']|'')*'$/.test(v);   // the two forms of yq()
const RUN_FIELDS = { role: SCALAR, note: 'text' };   // append-run once wrote an empty note as `>-` alone
for (const name of ['model_id', 'started_utc', 'ended_utc', 'duration_seconds', 'tokens_in', 'tokens_out', 'cost_usd', 'tdd_tests',
  'prompt_hash', 'harness', 'tokens_total', 'verdict', 'requested_model', 'actual_model', 'requested_effort', 'effort_applied',
  'cache_read_tokens', 'cache_creation_tokens', 'usage_basis', 'amended_at_utc']) RUN_FIELDS[name] = SCALAR;
const RIDE = {
  human_time_minutes: { fields: { intake: SCALAR, reviews: SCALAR } },
  agent_runs: 'runs',
  validation: { fields: { status: VERDICT, at: SCALAR }, required: ['status', 'at'] },
};
// The STATE creators before STATE_TEMPLATE.yaml wrote validator_ref and this note.
const FIRST_NOTE = '"No validation run yet."';
const REGIONS = {
  last_validation: {
    fields: { status: VERDICT, run_at_utc: SCALAR, ref_id: SCALAR, validator_ref: SCALAR, evidence_paths: 'list', notes: 'text' },
    required: ['status'],
  },
  // `{}` is what the first version of the template wrote.
  metrics: { fields: { work_items: { rides: true, empty: '{}' } }, required: ['work_items'] },
};

// True for a top-level value ('=' and its text) that may go on below its line.
const runsOn = v => BLOCK_SCALAR_REST_RE.test(v.slice(1)) || !endsInside(v.slice(1));

class FormError extends Error {
  constructor(at, why) { super(why); this.at = at; }
}

// Reads the two regions, or names the first line that is not in the form above:
// { last, own } with the status of last_validation and of the ride's own record
// (null when there is none), or { line, text, why }. Whatever this function does
// not recognise is a refusal, never "no verdict".
export function readVerdicts(lines, ref) {
  const values = new Map();   // '<region>/<key>/...' -> value

  const text = (at, indent, end, path) => {
    const re = new RegExp(`^ {${indent}}\\S`);
    let i = at + 1;
    while (i < end && re.test(lines[i])) i += 1;
    if (i === at + 1 && !path.endsWith('/note')) throw new FormError(at, 'a text without a line');
    return i;
  };
  const list = (at, indent, end) => {
    let i = at + 1;
    while (i < end && lines[i].startsWith(`${' '.repeat(indent)}- `)) {
      if (!SCALAR(lines[i].slice(indent + 2))) throw new FormError(i, 'not a list item the tools write');
      i += 1;
    }
    if (i === at + 1) throw new FormError(at, 'a list without an item');
    return i;
  };
  const runs = (at, indent, end, path) => {
    let i = at + 1;
    for (let n = 0; i < end && lines[i].startsWith(`${' '.repeat(indent)}- `); n += 1) {
      i = fields(i, indent + 2, end, { fields: RUN_FIELDS, required: ['role'] }, `${path}/${n}`, true);
    }
    if (i === at + 1) throw new FormError(at, 'a list without an item');
    return i;
  };
  // One mapping whose keys stand at `indent`. With `dash` its first line opens a list item.
  const fields = (from, indent, end, spec, path, dash = false) => {
    const seen = new Set();
    let i = from;
    while (i < end) {
      const line = dash && i === from ? lines[i].replace('- ', '  ') : lines[i];
      if (/^\s*[^\s#]/.test(line) && indentOf(line) < indent) break;
      const m = new RegExp(`^ {${indent}}([A-Za-z0-9_-]+):(?: (\\S.*))?$`).exec(line);
      if (!m) throw new FormError(i, 'not a line the tools write here');
      const [, key, value] = m;
      let kind = Object.hasOwn(spec.fields ?? {}, key) ? spec.fields[key] : undefined;
      if (spec.rides && (REF_RE.test(key) || SLUG_RE.test(key))) kind = { fields: RIDE };
      if (kind === undefined) throw new FormError(i, 'a key the tools do not write here');
      if (seen.has(key)) throw new FormError(i, 'the key stands twice');
      seen.add(key);
      const at = `${path}/${key}`;
      if (typeof kind === 'function') {
        if (value === undefined || !kind(value)) throw new FormError(i, 'not a value the tools write');
        values.set(at, value);
        i += 1;
      } else if (typeof kind === 'object') {
        if (value !== undefined && value !== kind.empty) throw new FormError(i, 'a value on the line of the key');
        i = value === undefined ? fields(i + 1, indent + 2, end, kind, at) : i + 1;
      } else if (value === (kind === 'text' ? 'null' : '[]') || (at === 'last_validation/notes' && value === FIRST_NOTE)) {
        i += 1;
      } else if (value !== (kind === 'text' ? '>-' : undefined)) {
        throw new FormError(i, 'not a value the tools write');
      } else {
        i = { text, list, runs }[kind](i, indent + 2, end, at);
      }
    }
    for (const key of spec.required ?? []) if (!seen.has(key)) throw new FormError(from - 1, `${key} is missing under it`);
    return i;
  };

  try {
    const starts = { last_validation: -1, metrics: -1 };
    const top = new Set();
    let open = null;   // the value of the last top-level key; undefined while its first own line is awaited
    lines.forEach((l, i) => {
      if (/^(?:#|\s*$)/.test(l)) return;
      if (l.startsWith(' ')) {
        // A stray top-level line would cut the lines below it off from their region.
        if (open === undefined && indentOf(l) !== 2 && !/^\s*#/.test(l)) throw new FormError(i, 'the first line under a top-level key is not indented by 2 spaces');
        if (open === undefined && !/^\s*#/.test(l)) open = 'fields';
        if (open === null || (!/^(?:fields|items)$/.test(open ?? 'fields') && !runsOn(open))) throw new FormError(i, 'the line belongs to no top-level key');
        return;
      }
      if (open === undefined && l.startsWith('- ')) open = 'items';
      if (open === 'items' && l.startsWith('- ')) return;
      const m = /^([A-Za-z_][\w-]*):(?:\s+(\S.*))?$/.exec(l.trimEnd());
      if (!m) throw new FormError(i, 'not a top-level key the tools write');
      const key = m[1];
      if (top.has(key)) throw new FormError(i, 'the key stands twice');
      top.add(key);
      open = m[2] === undefined || m[2].startsWith('#') ? undefined : `=${m[2]}`;
      if (!Object.hasOwn(starts, key)) return;
      if (l !== `${key}:`) throw new FormError(i, 'something follows the key');
      starts[key] = i;
    });
    if (starts.last_validation === -1) throw new FormError(0, 'the file has no last_validation');
    for (const [key, start] of Object.entries(starts)) {
      if (start === -1) continue;   // no `metrics:` at all: STATE from before the first run
      const over = valueOver(lines, start);
      if (over !== null) throw new FormError(lines.indexOf(over), `a value that starts here runs over ${key}`);
      let end = start + 1;
      while (end < lines.length && !/^[^\s#]/.test(lines[end])) end += 1;
      while (end > start + 1 && /^(?:#|\s*$)/.test(lines[end - 1])) end -= 1;
      const odd = lines.findIndex((l, i) => i > start && i < end && /[\u0085\u2028\u2029]/.test(l));
      if (odd !== -1) throw new FormError(odd, 'a character that some YAML readers take as a line break');
      let from = start + 1;
      while (key === 'metrics' && from < end && /^ {2}#/.test(lines[from])) from += 1;   // the comment of the template
      const stop = fields(from, 2, end, REGIONS[key], key);
      if (stop < end) throw new FormError(stop, 'not a line the tools write here');
    }
  } catch (err) {
    if (!(err instanceof FormError)) throw err;
    return { line: err.at + 1, text: lines[err.at] ?? '', why: err.message };
  }
  return { last: values.get('last_validation/status'), own: values.get(`metrics/work_items/${ref}/validation/status`) ?? null };
}

// The refusal text for a { line, text, why } of readVerdicts.
export function formRefusal({ line, text, why }) {
  return `line ${line} ${JSON.stringify(text)} is not in the form the AAI tools write (${why}), so a recorded verdict could be missed. Correct that line by hand to the form of `
    + '.aai/templates/STATE_TEMPLATE.yaml and run the command again';
}

// Replace (or create at end of block) the field `name` at `indent` inside a
// top-level block's lines. `newLines` is the full replacement line array.
export function setField(blockLines, indent, name, newLines) {
  const re = fieldRe(indent, name);
  for (let i = 1; i < blockLines.length; i += 1) {
    if (re.test(blockLines[i])) {
      const n = fieldSpan(blockLines, i, indent);
      blockLines.splice(i, n, ...newLines);
      return blockLines;
    }
  }
  let at = blockLines.length;
  while (at > 1 && (blockLines[at - 1].trim() === '' || blockLines[at - 1].startsWith('#'))) at -= 1;
  blockLines.splice(at, 0, ...newLines);
  return blockLines;
}

// Null a field only when it already exists (used by set-human-input false).
export function nullFieldIfPresent(blockLines, indent, name) {
  const re = fieldRe(indent, name);
  for (let i = 1; i < blockLines.length; i += 1) {
    if (re.test(blockLines[i])) {
      const n = fieldSpan(blockLines, i, indent);
      blockLines.splice(i, n, scalarLine(indent, name, 'null'));
      return blockLines;
    }
  }
  return blockLines;
}

// Append items to a list field; converts an inline `name: []` to block form;
// creates the field when missing. New siblings take the indent of the list's
// EXISTING first `- ` item (ISSUE-0007: hardcoding key-indent+2 wrote a
// shallower sibling under any list whose items sit deeper — legal YAML a hand
// repair or foreign writer can produce — yielding a file PyYAML rejects).
// Empty/missing lists fall back to the engine convention key-indent+2.
export function appendListItems(blockLines, indent, name, items) {
  const sp = ' '.repeat(indent);
  const defaultItemSp = `${sp}  `;
  const re = fieldRe(indent, name);
  for (let i = 1; i < blockLines.length; i += 1) {
    if (!re.test(blockLines[i])) continue;
    const rest = blockLines[i].slice(blockLines[i].indexOf(':') + 1).trim();
    if (rest === '[]' || rest === '') {
      const n = fieldSpan(blockLines, i, indent);
      const existing = rest === '' ? blockLines.slice(i + 1, i + n) : [];
      let itemSp = defaultItemSp;
      for (const l of existing) {
        const m = l.match(/^( +)- /);
        if (m) { itemSp = m[1]; break; }   // first existing item sets the indent
      }
      const itemLines = items.map(it => `${itemSp}- ${yq(it)}`);
      blockLines.splice(i, n, `${sp}${name}:`, ...existing, ...itemLines);
      return blockLines;
    }
    fail(`cannot append to non-empty inline list "${name}: ${rest}" — convert it to block form first`);
  }
  let at = blockLines.length;
  while (at > 1 && (blockLines[at - 1].trim() === '' || blockLines[at - 1].startsWith('#'))) at -= 1;
  blockLines.splice(at, 0, `${sp}${name}:`, ...items.map(it => `${defaultItemSp}- ${yq(it)}`));
  return blockLines;
}

// Read a direct scalar field value from a top-level block ('null' -> null).
export function readScalar(lines, blockKey, field, indent = 2) {
  const b = findBlock(lines, blockKey);
  if (!b) return null;
  const re = fieldRe(indent, field);
  for (let i = b.start + 1; i < b.end; i += 1) {
    if (re.test(lines[i])) {
      const v = lines[i].slice(lines[i].indexOf(':') + 1).trim();
      return v === '' || v === 'null' ? null : v;
    }
  }
  return null;
}

// Strip one layer of single/double quoting from a scalar read off a YAML line.
export function unquoteScalar(v) {
  if (v.length >= 2 && v.startsWith("'") && v.endsWith("'")) {
    return v.slice(1, -1).replace(/''/g, "'");
  }
  if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) return v.slice(1, -1);
  return v;
}

// --- worktree decision (read-only) ---------------------------------------------
//
// A recorded worktree decision counts only for the ride it names
// (worktree.ref_id): `effective` is `undecided` for another ride's decision and
// for one that names no ride. `binding` is `focus`, `other`, or `none` when no
// decision or no ride is recorded.
export function worktreeDecision(lines) {
  const read = (block, field) => {
    const v = readScalar(lines, block, field);
    return v === null ? null : unquoteScalar(v);
  };
  const recorded = read('worktree', 'user_decision');
  const refId = read('worktree', 'ref_id');
  const decided = recorded !== null && recorded !== 'undecided';
  let binding = 'none';
  if (decided && refId !== null) binding = refId === read('current_focus', 'ref_id') ? 'focus' : 'other';
  return { recorded, ref_id: refId, binding, effective: decided && binding !== 'focus' ? 'undecided' : recorded };
}

// --- metrics.work_items agent_runs scan (read-only) ----------------------------
//
// One scan shared by state.mjs (validator independence), metrics-flush.mjs and
// orchestration-dispatch.mjs (validator_independence payload / forensics) — the
// "same scan as lastImplementerModel" mandate (CHANGE-0009 D2).

// Locate the `    <ref>:` entry span inside the metrics block (exact string
// compare — a ref may be an arbitrary scalar read back from
// last_validation.ref_id, never regex it). Returns { start, end } or null.
export function metricsEntrySpan(lines, ref) {
  const b = findBlock(lines, 'metrics');
  if (!b) return null;
  let e0 = -1;
  for (let i = b.start + 1; i < b.end; i += 1) {
    if (lines[i].replace(/\s+$/, '') === `    ${ref}:`) { e0 = i; break; }
  }
  if (e0 === -1) return null;
  let e1 = b.end;
  for (let j = e0 + 1; j < b.end; j += 1) {
    const l = lines[j];
    if (l.trim() === '' || l.trim().startsWith('#')) continue;
    if (indentOf(l) < 6) { e1 = j; break; }   // next work_items key or dedent
  }
  return { start: e0, end: e1 };
}

// Parse the agent_runs of a metrics.work_items entry into [{ role, model_id }]
// in file order. Returns [] when metrics/ref/agent_runs is missing or inline.
export function agentRunsFor(lines, ref) {
  const span = metricsEntrySpan(lines, ref);
  if (!span) return [];
  const { start: e0, end: e1 } = span;
  let arIdx = -1;
  for (let i = e0 + 1; i < e1; i += 1) {
    if (/^ {6}agent_runs:\s*$/.test(lines[i])) { arIdx = i; break; }
    if (/^ {6}agent_runs:\s*\S/.test(lines[i])) return [];   // inline [] / scalar
  }
  if (arIdx === -1) return [];
  const runs = [];
  let current = null;
  for (let i = arIdx + 1; i < e1; i += 1) {
    const l = lines[i];
    if (l.trim() === '') continue;
    if (indentOf(l) < 8) break;
    let m = l.match(/^ {8}- role:\s*(.*)$/);
    if (m) {
      current = { role: unquoteScalar(m[1].trim()), model_id: null };
      runs.push(current);
      continue;
    }
    m = l.match(/^ {10}model_id:\s*(.*)$/);
    if (m && current) {
      const v = unquoteScalar(m[1].trim());
      if (v !== '' && v !== 'null') current.model_id = v;
    }
  }
  return runs;
}

// model_id of the LAST run whose role is Implementation or TDD Implementation
// under metrics.work_items[<ref>].agent_runs. Returns null when metrics/ref/
// agent_runs/implementer-run is missing — callers treat null as "skip safely"
// (never block honest work).
export function lastImplementerModel(lines, ref) {
  let lastImplModel = null;
  for (const run of agentRunsFor(lines, ref)) {
    if ((run.role === 'Implementation' || run.role === 'TDD Implementation') && run.model_id !== null) {
      lastImplModel = run.model_id;
    }
  }
  return lastImplModel;
}

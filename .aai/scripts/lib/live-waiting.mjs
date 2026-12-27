// live-waiting.mjs — the one reader of docs/ai/STATE.yaml's human_input block
// for AAI Live (moved out of aai-live-serve.mjs so the classic page, the project
// panel routes and the tests share it). Line-level, no YAML library, read-only:
// Live never writes STATE.
//
// Options (decision-menu-options-parser / CHANGE-0176): buttons come ONLY from
// the structured list `state.mjs set-human-input --option` writes. The question
// text is never parsed for options — two heuristic rounds failed in opposite
// directions (fabricated options from prose, dropped real options phrased as
// questions). The reader accepts the writer's exact item shape and nothing
// else; a list it cannot read whole yields NO options, never part of a list, so
// the page falls back to the free-text box.
//
// Legacy (documented migration, follow-up fu-live-aai-options-legacy-removal):
// before the list existed, Live asked agents for an `AAI_OPTIONS <json array>`
// line, and one Codex ride put it inside --question. When STATE has no list, a
// question that ENDS in that explicit marker is read as JSON and the marker is
// stripped from the displayed question. Malformed JSON leaves the question as
// written and yields no options.

import fs from 'node:fs';

const READ_CAP = 1 << 20;
const OPTIONS_MAX = 10;
const LABEL_MAX = 500;
const LEGACY_MARKER = 'AAI_OPTIONS ';

export function focusRef(stateText) {
  // A run in its own clone writes this text, so here and in parseWaiting a value is cut at its colon and
  // trimmed: a regex with two quantifiers over the same characters takes quadratic time or worse.
  const lines = stateText.replace(/\r\n?/g, '\n').split('\n');
  const start = lines.indexOf('current_focus:');
  if (start < 0) return null;
  for (let i = start + 1; /^[ \t]/.test(lines[i] ?? ''); i += 1) {
    const field = lines[i].trim();
    const value = field.startsWith('ref_id:') ? field.slice('ref_id:'.length).trim() : '';
    if (value) return value.replace(/^["']|["']$/g, '');
  }
  return null;
}

// The `options:` field of the human_input block starting at `start`.
// -> { options: [{id, label, detail, recommended}], structured, degraded }
function structuredOptions(lines, start) {
  const none = { options: [], structured: false, degraded: null };
  let at = -1;
  for (let i = start + 1; i < lines.length && !/^\S/.test(lines[i]); i += 1) {
    if (/^ {2}options:/.test(lines[i])) { at = i; break; }
  }
  if (at < 0) return none;
  const head = lines[at].slice(lines[at].indexOf(':') + 1).trim();
  if (head === '[]' || head === 'null' || head === '~') return { ...none, structured: true };
  const refuse = why => ({ options: [], structured: true, degraded: `human_input.options ${why} — no option buttons, answer in the free-text box` });
  if (head !== '') return refuse(`has an inline value the reader does not accept (${head.slice(0, 40)})`);
  const items = [];
  let i = at + 1;
  for (; i < lines.length; i += 1) {
    const line = lines[i];
    if (line.trim() === '') continue;
    if (!/^ {4}/.test(line)) break;
    const label = /^ {4}- label: (".*")$/.exec(line);
    const mark = /^ {6}recommended: (true|false)$/.exec(lines[i + 1] ?? '');
    if (!label || !mark) return refuse(`line ${i + 1} is not the writer's item shape`);
    let text;
    try { text = JSON.parse(label[1]); } catch { return refuse(`line ${i + 1} holds a label that is not a quoted string`); }
    if (typeof text !== 'string' || text.trim() === '' || text.length > LABEL_MAX) return refuse(`line ${i + 1} holds an empty or over-long label`);
    items.push({ id: String(items.length + 1), label: text, detail: '', recommended: mark[1] === 'true' });
    i += 1;
  }
  if (items.length === 0) return refuse('is empty');
  if (items.length > OPTIONS_MAX) return refuse(`holds ${items.length} items, more than ${OPTIONS_MAX}`);
  const marked = items.filter(item => item.recommended).length;
  if (marked > 1) return refuse(`marks ${marked} options recommended, at most one may be`);
  return { options: items, structured: true, degraded: null };
}

// The legacy `AAI_OPTIONS <json>` suffix of a question. -> { question, options } or null.
function legacyMenu(question) {
  if (typeof question !== 'string') return null;
  // The last marker, at the start or after whitespace, followed by a one-line
  // JSON array to the end. Found with lastIndexOf, not a regex, so a question
  // full of unclosed markers is still read in linear time.
  const at = question.lastIndexOf(LEGACY_MARKER);
  if (at < 0 || (at > 0 && !/\s/.test(question[at - 1]))) return null;
  const tail = question.slice(at + LEGACY_MARKER.length).trimEnd();
  if (!tail.startsWith('[') || !tail.endsWith(']') || /[\r\n]/.test(tail)) return null;
  let parsed;
  try { parsed = JSON.parse(tail); } catch { return null; }
  if (!Array.isArray(parsed) || parsed.length < 1 || parsed.length > OPTIONS_MAX) return null;
  const options = [];
  for (const entry of parsed) {
    if (!entry || typeof entry !== 'object' || typeof entry.label !== 'string' || !entry.label.trim()) return null;
    if (entry.detail !== undefined && typeof entry.detail !== 'string') return null;
    if (entry.recommended !== undefined && typeof entry.recommended !== 'boolean') return null;
    options.push({ id: String(options.length + 1), label: entry.label.slice(0, LABEL_MAX),
      detail: (entry.detail ?? '').slice(0, LABEL_MAX), recommended: entry.recommended === true });
  }
  if (options.filter(option => option.recommended).length > 1) return null;
  return { question: question.slice(0, at).trim(), options };
}

// The menu of a pending decision: the structured list, else the legacy suffix.
export function humanInputMenu(lines, start, question) {
  const list = structuredOptions(lines, start);
  // An empty list (`options: []`, left by a clear) is no menu: the legacy
  // suffix may still apply. A list with items, or an unreadable one, wins.
  const structured = list.options.length > 0 || list.degraded !== null;
  const legacy = structured ? null : legacyMenu(question);
  if (legacy) return { question: legacy.question, options: legacy.options, source: 'legacy-aai-options', degraded: null };
  return { question, options: list.options, source: list.options.length ? 'state' : null, degraded: list.degraded };
}

export function readWaiting(statePath) {
  let text; let stat;
  try { stat = fs.statSync(statePath); if (!stat.isFile() || stat.size > READ_CAP) throw new Error('not a small regular file'); text = fs.readFileSync(statePath, 'utf8'); } catch { return { waiting: null, degraded: [`STATE not readable: ${statePath}`] }; }
  return parseWaiting(text, stat.mtime.toISOString());
}

// The same over text already read: a clone's STATE is read by lib/live-ship-clone.mjs.
export function parseWaiting(text, since = null) {
  // CRLF-tolerant: a Windows-edited STATE must not silently read as "no wait".
  const lines = text.replace(/\r\n?/g, '\n').split('\n');
  const start = lines.findIndex((l) => /^human_input:\s*$/.test(l));
  if (start < 0) return { waiting: null, degraded: [] };
  const block = {};
  for (let i = start + 1; i < lines.length; i += 1) {
    const line = lines[i];
    if (/^\S/.test(line)) break;                       // next top-level key
    const m = /^  ([a-z_]+):/.exec(line);
    if (!m) continue;
    let v = line.slice(m[0].length).trim();
    // Block scalars. `state.mjs set-human-input` writes `question: >-` (folded,
    // strip) and the continuation lines carry the text; reading only the header
    // line rendered every real HITL as ">-". `>`/`>-` fold with spaces, `|`/`|-`
    // keep newlines; the chomping indicator only affects a trailing newline.
    const bm = /^([>|])([+-]?)$/.exec(v);
    if (bm) {
      const parts = [];
      let j = i + 1;
      while (j < lines.length && (/^    /.test(lines[j]) || lines[j].trim() === '')) { parts.push(lines[j].replace(/^    /, '')); j += 1; }
      while (parts.length && parts[parts.length - 1].trim() === '') parts.pop();
      v = bm[1] === '>' ? parts.join(' ').replace(/ {2,}/g, ' ').trim() : parts.join('\n');
      i = j - 1;
    } else if (v === 'null' || v === '') v = null;
    else if (v === 'true') v = true; else if (v === 'false') v = false;
    else if (/^".*"$/.test(v) || /^'.*'$/.test(v)) v = v.slice(1, -1);
    block[m[1]] = v;
  }
  if (block.required !== true) {
    const unparsed = block.required === undefined && lines.slice(start + 1).some((l) => /^  \S/.test(l));
    return { waiting: null, degraded: unparsed ? ['human_input block present but its `required` key could not be read — treated as no wait'] : [] };
  }
  const menu = humanInputMenu(lines, start, block.question);
  return {
    waiting: {
      question: menu.question, blocking_reason: block.blocking_reason,
      options: menu.options,
      options_source: menu.source,
      // ORCHESTRATION_HITL stamps the token into blocking_reason as [HITL-<n>];
      // the ref is the focus the block belongs to. Both may be absent (a
      // hand-written block), and POST /answer only ENFORCES a match when the
      // live block actually carries one.
      token: ((/\[(HITL-\d+)\]/.exec(`${block.blocking_reason || ''} ${block.question || ''}`) || [])[1]) || null,
      ref: focusRef(text),
      since, since_source: 'STATE.yaml mtime (rewritten by every tick — an upper bound on the wait, not the wait itself)',
    },
    degraded: menu.degraded ? [menu.degraded] : [],
  };
}

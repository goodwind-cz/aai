#!/usr/bin/env node
// menu-guard.mjs — sends a turn back once when its final message asks the user
// to choose from numbered options in text while a menu tool is available
// (AGENTS.md Operator contract rule 2; spec-question-is-a-menu-guard).
//
// Claude Code: a Stop command hook of the opt-in overlay runs
// `menu-guard.mjs claude` with the payload on stdin. Codex: codex-hook.mjs
// calls menuGuard() for its Stop event. Both answer with the same JSON:
// {"decision":"block","reason":...} sends the turn back.
//
// A guard against habit, not a proof: it knows the ordinary forms below, and
// other wordings can pass. In doubt the turn ends. It sends back at most one
// answer per user prompt: `stop_hook_active` ends the turn, and a create-only
// claim under the Git directory is written BEFORE the block, so without the
// claim there is no block. No transcript text is read or stored.

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { claimExclusive, reapAsides } from './lib/runtime-file.mjs';

const TTL_MS = 30 * 86400000;
const MESSAGE_TAIL = 16384;  // characters of the message that are judged, from its end
const AFTER_LIST_MAX = 800;  // characters after the list; more means the message goes on
const ROLLOUT_HEAD = 1048576;  // bytes read from the start of a Codex rollout

const NOT_LETTER_BEFORE = '(?<![\\p{L}\\p{N}])';
const NOT_LETTER_AFTER = '(?![\\p{L}\\p{N}])';
const word = (src) => new RegExp(`${NOT_LETTER_BEFORE}(?:${src})${NOT_LETTER_AFTER}`, 'iu');
const start = (src) => new RegExp(`^(?:(?:so|ok|now|and|please|tak|takže|a|teď|prosím),? )*(?:${src})${NOT_LETTER_AFTER}`, 'iu');

const ITEM = /^ {0,3}(?:[*_]{1,2})?\(?(\d{1,2})[.)](?:[*_]{1,2})?\s+(\S.*)$/;
const RECOMMENDED = 'recommended|doporuč\\p{L}*';
const MARKERS = [
  new RegExp(`\\((?:[^()]{0,60}[^\\p{L}()])?(?<!not )(?:${RECOMMENDED})(?:[^\\p{L}()][^()]{0,60})?\\)`, 'iu'),
  new RegExp(`(?:\\s[-–—]|[.,]) ?(?:${RECOMMENDED})[.:]?$`, 'iu'),
  new RegExp(`^(?:${RECOMMENDED}):`, 'iu'),
];
// A question right before the list that offers its items as the answers.
const LEAD_QUESTION = start([
  'jak (?:dál|pokračovat|postupovat|budeme pokračovat)', 'jak(?: [^?]{0,40})? (?:chce(?:š|te)|mám|máme|naložit)',
  'co (?:dál|teď|s tím)', 'what next',
  'chce(?:š|te)', 'mám(?:e)?',
  'co(?: [^?]{0,40})? (?:mám|chce(?:š|te)|preferuje(?:š|te)|vybere(?:š|te)|zvolí(?:š|te))',
  'kter\\p{L}*(?: [^?]{0,80})? (?:chce(?:š|te)|preferuje(?:š|te)|mám|máme|vybere(?:š|te)|zvolí(?:š|te))',
  'kter\\p{L}* (?:možnost\\p{L}*|variant\\p{L}*|cest\\p{L}*|z nich)',
  'how (?:do you want|would you like)', 'how to (?:proceed|continue)',
  'how (?:should|shall) (?:i|we) (?:proceed|continue|go|handle|do)',
  'what (?:do you want|would you like|do you prefer|would you prefer)', 'what (?:should|shall) (?:i|we) do',
  'which(?: [^?]{0,80})? (?:do you|would you|should i|should we|shall i|shall we)',
  'which (?:one|option|approach|variant|way|of (?:these|the following))',
  'do you (?:want|prefer)', 'would you (?:like|prefer)', '(?:should|shall) (?:i|we)', 'want me to',
].join('|'));
// A request to pick, before or after the list.
const PICK = [
  start('(?:choose|pick|select) (?:one|an? |between|from|which|the option)'),
  start('(?:vyber(?:te)?|zvol(?:te)?)(?: si| prosím)?(?: jedn\\p{L}*| z| možnost\\p{L}*| variant\\p{L}*| čísl\\p{L}*|$)'),
  word('(?:reply|answer|respond) with (?:(?:a|the|one|your|just the) )?(?:number|option|choice)'),
  word('(?:tell me|let me know) which'),
  word('(?:odpov\\p{L}*|napiš|napište|stačí)(?: [^.?!]{0,40})? (?:čísl\\p{L}*|možnost\\p{L}*|variant\\p{L}*)'),
  word('(?:řekni|řekněte|napiš|napište|dej(?:te)? (?:mi )?vědět),? kter\\p{L}*'),
  new RegExp(`${NOT_LETTER_BEFORE}(?:na (?:tvou|tvoji|vaši) volbu|(?:for|needs) your (?:choice|pick)):$`, 'iu'),
];
const TAIL_QUESTION = start([
  'which (?:one|option|approach|variant|way|do you|would you|should i|should we)', 'what (?:do|would) you prefer',
  'kter\\p{L}*(?: možnost\\p{L}*| variant\\p{L}*| cest\\p{L}*| z nich)?(?: (?:chce(?:š|te)|preferuje(?:š|te)|mám|vybere(?:š|te)|zvolí(?:š|te)))?(?=\\?)',
  'kter\\p{L}*(?: možnost\\p{L}*| variant\\p{L}*| cest\\p{L}*| z nich)? (?:chce(?:š|te)|preferuje(?:š|te)|mám|vybere(?:š|te)|zvolí(?:š|te))',
  'co (?:preferuje(?:š|te)|vybere(?:š|te)|zvolí(?:š|te))',
].join('|'));

// Text of the message that is the agent's own words: no code blocks, quoted
// lines, inline code or text inside quotation marks; no emphasis marks.
function ownLines(message) {
  const out = [];
  let fence = null;
  for (const line of message.split(/\r?\n/)) {
    const mark = /^\s*(`{3,}|~{3,})/.exec(line)?.[1];
    if (fence) {
      if (mark && mark[0] === fence[0] && mark.length >= fence.length && !line.trim().slice(mark.length).trim()) fence = null;
      continue;
    }
    if (mark) { fence = mark; continue; }
    if (/^\s*>/.test(line)) { out.push(''); continue; }
    out.push(line);
  }
  return out.join('\n').slice(-MESSAGE_TAIL)
    .replace(/`[^`\n]{1,300}`/g, 'x')
    .replace(/„[^“”„]{0,600}[“”]|“[^“”]{0,600}”|«[^«»]{0,600}»|"[^"\n]{0,300}"/g, 'x')
    .replace(/\*\*|__/g, '')
    .split('\n');
}

// The last list 1., 2., ... of the text: { lead, items, tail } or null.
function lastList(lines) {
  let first = -1;
  for (let i = lines.length - 1; i >= 0 && first < 0; i--) if (ITEM.exec(lines[i])?.[1] === '1') first = i;
  if (first < 0) return null;
  const items = [];
  let last = first;
  for (let i = first; i < lines.length; i++) {
    const m = ITEM.exec(lines[i]);
    if (m && Number(m[1]) === items.length + 1) { items.push(m[2].trim()); last = i; }
  }
  if (items.length < 2) return null;
  let end = last + 1;
  while (end < lines.length && (lines[end].trim() ? /^\s/.test(lines[end]) || lines[end - 1].trim() : /^\s+\S/.test(lines[end + 1] ?? ''))) end++;
  let lead = first - 1;
  while (lead >= 0 && !lines[lead].trim()) lead--;
  return { lead: lead < 0 ? '' : lines[lead].trim(), items, tail: lines.slice(end).join('\n').trim() };
}

const plain = (s) => s.replace(/^[#*_\s-]+|[*_]+/g, '').trim();
const sentences = (s) => s.split(/(?<=[.!?:;])\s+|\n|\s[–—-]\s/).map(plain).filter(Boolean);

// True when the message ends in a request to choose from its numbered list.
export function asksFromTextList(message) {
  if (!/(?:^|\n) {0,3}[*_]{0,2}\(?1[.)]/.test(message)) return false;
  const list = lastList(ownLines(message));
  if (!list || list.tail.length > AFTER_LIST_MAX) return false;
  const marked = list.items.map((item) => MARKERS.some((m) => m.test(plain(item))));
  if (marked[0] && !marked.slice(1).includes(true)) return true;
  const asked = sentences(list.lead).at(-1) ?? '';
  if (asked.endsWith('?') && LEAD_QUESTION.test(asked)) return true;
  if (PICK.some((p) => p.test(asked))) return true;
  return sentences(list.tail).some((s) => PICK.some((p) => p.test(s)) || (s.endsWith('?') && TAIL_QUESTION.test(s)));
}

// Claude Code: the entrypoint tells a session with a person from `claude -p` and
// the SDK; `dontAsk` denies the menu tool.
const CLAUDE_INTERACTIVE = new Set(['cli', 'claude-vscode', 'claude-desktop', 'claude-desktop-3p']);
function claudeMenuTool(event, env) {
  return CLAUDE_INTERACTIVE.has(env.CLAUDE_CODE_ENTRYPOINT) && event.permission_mode !== 'dontAsk' ? 'AskUserQuestion' : null;
}

// Codex: the rollout names who started the session and which tools it has. Only
// its start is read. Anything unknown means no menu tool.
function codexMenuTool(event) {
  let fd;
  try {
    fd = fs.openSync(event.transcript_path, 'r');
    const buf = Buffer.alloc(ROLLOUT_HEAD);
    const rows = buf.toString('utf8', 0, fs.readSync(fd, buf, 0, buf.length, 0)).split('\n');
    const source = JSON.parse(rows[0]).payload.source;
    if (source !== 'cli' && source !== 'vscode') return null;
    const names = new Set();
    const walk = (v) => {
      if (!v || typeof v !== 'object') return;
      if (typeof v.name === 'string') names.add(v.name);
      Object.values(v).forEach(walk);
    };
    for (const row of rows) {
      if (!row.includes('"additional_tools"')) continue;
      try { const r = JSON.parse(row); if (r.payload?.type === 'additional_tools') walk(r.payload.tools); } catch { /* cut row */ }
    }
    if (names.has('request_user_input_async')) return 'request_user_input_async';
    return event.permission_mode === 'plan' && names.has('request_user_input') ? 'request_user_input' : null;
  } catch {
    return null;
  } finally {
    if (fd !== undefined) fs.closeSync(fd);
  }
}

function claim(root, key) {
  const git = spawnSync('git', ['rev-parse', '--git-path', 'aai/menu-guard'], { cwd: root, encoding: 'utf8' });
  if (git.status !== 0) return { status: 'error' };
  const dir = path.resolve(root, git.stdout.trim());
  reapAsides(dir, 'turn-', Date.now(), TTL_MS);
  const name = crypto.createHash('sha256').update(key).digest('hex');
  return claimExclusive(path.join(dir, `turn-${name}.json`), '{}');
}

const say = (text) => ({ systemMessage: `AAI menu guard: ${text}` });

// The hook's answer for one Stop payload, or null to let the turn end silently.
export function menuGuard(event, { host, root, env = process.env }) {
  if (event?.hook_event_name !== 'Stop' || event.stop_hook_active !== false || event.agent_id) return null;
  const message = event.last_assistant_message;
  if (typeof message === 'string' && !asksFromTextList(message)) return null;
  const tool = host === 'codex' ? codexMenuTool(event) : claudeMenuTool(event, env);
  if (!tool) return null;
  if (typeof message !== 'string') return say('the final message could not be read; the turn ends unchecked.');
  const prompt = host === 'codex' ? event.turn_id : event.prompt_id;
  const claimed = event.session_id && prompt ? claim(root, `${event.session_id}\0${prompt}`) : { status: 'error' };
  if (claimed.status === 'held') return null;
  if (claimed.status !== 'claimed') return say('this turn could not be remembered, so it is not sent back.');
  return {
    decision: 'block',
    reason: `Your last message asks the user to choose from numbered options in text. Ask the same question with the menu tool (${tool}), the recommended option first, without repeating the rest. If it asked for no choice, or you do not have that tool, say so in one short line and end the turn. This check sends a turn back only once.`,
  };
}

function main() {
  if (process.argv[2] !== 'claude') return;
  const root = process.env.CLAUDE_PROJECT_DIR || '.';
  let answer = null;
  try {
    answer = menuGuard(JSON.parse(fs.readFileSync(0, 'utf8')), { host: 'claude', root });
  } catch {
    if (CLAUDE_INTERACTIVE.has(process.env.CLAUDE_CODE_ENTRYPOINT)) answer = say('the hook input could not be read; the turn ends unchecked.');
  }
  if (answer) process.stdout.write(`${JSON.stringify(answer)}\n`);
}

const realOrResolve = (p) => { try { return fs.realpathSync(p); } catch { return path.resolve(p); } };
if (process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url))) main();

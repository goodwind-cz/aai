// security-audit-runner.mjs — runs each part of /aai-security-audit in a process of its
// own (spec-security-audit-with-remediation D11), so that a part that hangs, crashes or
// answers with something else cannot take the report with it.
//
// THE RULE THIS FILE KEEPS: a part counts as read only when its process said so in the
// agreed form and then ended by itself. What it says is data: no answer can mark a text as
// checked, the texts of the report are made here. In every other case the part is "not completed",
// what it had delivered before is kept, and nothing of the whole process tree stays behind.
//
// Node stdlib only (docs/TECHNOLOGY.md).

import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { PART_MINUTES } from './security-audit-core.mjs';
import { T, S, at, fits, addAll, textReader, MalformedAnswer, MAX_STRING } from './security-output.mjs';

const ENTRY = path.join(path.dirname(fileURLToPath(import.meta.url)), 'security-audit-part.mjs');
const LIMIT_MS = PART_MINUTES * 60 * 1000;
// Characters; more is not taken. The report holds the same up to four times, and a text
// in Node ends at about 512 million, so three full answers still fit.
const MAX_ANSWER = 64 * 1024 * 1024;
// The names of the files it reads are not kept, so they have a limit of their own.
const MAX_PROGRESS = 1024 * 1024 * 1024;
const WINDOWS = process.platform === 'win32';

// ------------------------------------------------------------------ processes

// Elsewhere than on Windows each one leads a process group of its own, so everything it
// started is ended with it. Windows has no such group: taskkill follows the tree.
const live = new Set();
function killTree(p) {
  if (!p.pid) return;
  if (WINDOWS) { if (p.exitCode === null && p.signalCode === null) spawnSync('taskkill', ['/pid', String(p.pid), '/T', '/F'], { stdio: 'ignore', windowsHide: true, timeout: 20000 }); return; }
  try { process.kill(-p.pid, 'SIGKILL'); } catch { /* nothing of it is left */ }
}
const SIGNALS = { SIGINT: 2, SIGTERM: 15, SIGHUP: 1 };
const killAll = () => { for (const p of live) killTree(p); };
const stops = Object.entries(SIGNALS).map(([name, n]) => [name, () => { killAll(); process.exit(128 + n); }]);
function started(p) {
  if (!live.size) { process.on('exit', killAll); for (const [name, fn] of stops) process.on(name, fn); }
  live.add(p);
}
function ended(p) {
  killTree(p); live.delete(p);
  if (!live.size) { process.off('exit', killAll); for (const [name, fn] of stops) process.off(name, fn); }
}

// Runs a command of the user; → its exit code, or null after the time limit or a signal.
export function runCommand(cmd, { cwd, limit }) {
  return new Promise((resolve) => {
    const p = spawn('bash', ['-c', cmd], { cwd, stdio: 'ignore', detached: !WINDOWS, windowsHide: true });
    started(p); let over = false;
    const timer = setTimeout(() => { over = true; killTree(p); }, limit);
    const end = (rc) => { clearTimeout(timer); ended(p); resolve(over ? null : rc); };
    p.on('error', () => end(null)); p.on('exit', (rc) => end(rc));
  });
}

// ------------------------------------------------------------------ the agreed form

// Each of these gives the value as the report may use it, or ends the reading. A field that
// is not named here, a value of another type or a longer text is not in the agreed form.
// Nothing here is shown as it is: publish() and the shapes judge each value after this.
const bad = () => { throw new MalformedAnswer('not in the agreed form'); };
const given = (is) => (v) => (is(v) ? v : bad());
const str = given((v) => typeof v === 'string' && v.length <= MAX_STRING + 1);
const int = given((v) => Number.isInteger(v) && v >= 0);
const bool = given((v) => typeof v === 'boolean');
const oneOf = (...list) => given((v) => list.includes(v));
const shaped = (shape) => given((v) => fits(shape, v));
const maybe = (read) => (v) => (v === undefined || v === null ? v : read(v));
const list = (read) => (v) => (Array.isArray(v) ? v.map((x) => read(x)) : bad());
const form = (fields) => (v) => {
  if (!v || typeof v !== 'object' || Array.isArray(v) || !Object.keys(v).every((k) => Object.hasOwn(fields, k))) return bad();
  const out = {}; for (const [k, read] of Object.entries(fields)) { const x = read(Object.hasOwn(v, k) ? v[k] : undefined); if (x !== undefined) out[k] = x; }
  return out;
};

const IDS = { secret: /^secret-/, vulnerability: /^vuln-/, 'risky-pattern': /^risk-/ };
const NAMES = list(str);
const ROWS = { secret: ['secrets in files', 'secrets in history'], vulnerability: ['advisories'], 'risky-pattern': ['shell patterns', 'node patterns'] };
export const CLASSES = Object.keys(ROWS);
const DONE = {
  secret: () => ({}),
  vulnerability: (text) => ({
    components: list(form({ ecosystem: str, name: str, version: str, file: str, line: maybe(int), held: maybe(text), advisories: maybe(int) })),
    gaps: list(form({ file: maybe(str), text, held: maybe(bool) })), unread: NAMES,
  }),
  'risky-pattern': () => ({
    unread: NAMES, unjudged: list(form({ part: oneOf(...ROWS['risky-pattern']), places: list(form({ file: str, line: int, test: bool })) })),
    seen: form({ shell: NAMES, node: NAMES }), keys: list(form({ file: str, lines: list(form({ line: int, key: shaped('key') })) })),
  }),
};
// → a function that reads one line of a child: [kind, value], or throws. typed: what the user typed.
export function answerReader(cls, typed = []) {
  const { learn, text } = textReader(typed);
  const row = form({ part: oneOf(...ROWS[cls]), status: oneOf('complete', 'best-effort', 'partial', 'skipped', 'failed'), reason: text, not_judged: maybe(int), not_judged_in_tests: maybe(int), not_read: maybe(int) });
  const finding = form({
    class: oneOf(cls), id: given((v) => fits('id', v) && IDS[cls].test(v)), rule: str, severity: oneOf('critical', 'high', 'medium', 'low', 'unknown'), where: maybe(oneOf('history', 'file')), file: str, line: maybe(int), lines: maybe(list(int)), commit: maybe(str),
    package: maybe(str), ecosystem: maybe(str), version: maybe(str), advisory: maybe(str), aliases: maybe(NAMES), affected_range: maybe(text), in_range: maybe(oneOf('yes', 'no', 'unknown')),
    evidence: text, status: oneOf('confirmed', 'unverified', 'false-positive'), reason: text,
  });
  const kinds = { words: learn, at: maybe(str), found: list(finding), row, stopped: text, done: form({ rows: list(row), notes: list(text), files: NAMES, ...DONE[cls](text) }) };
  return (line) => {
    let m; try { m = JSON.parse(line); } catch { bad(); }
    const keys = m && typeof m === 'object' && !Array.isArray(m) ? Object.keys(m) : [];
    if (keys.length !== 1 || !Object.hasOwn(kinds, keys[0])) bad();
    return [keys[0], kinds[keys[0]](m[keys[0]])];
  };
}

// ------------------------------------------------------------------ one part

// → { findings, coverage, notes, files, done }: done is null when the part was not completed.
export function runPart(cls, job) {
  const rows = ROWS[cls]; const read = answerReader(cls, [job.list, ...job.opts.privateNames, ...job.opts.publicNames]);
  return new Promise((resolve) => {
    const findings = []; const covered = new Map(); let file = null; let done = null; let why = null; let spoilt = false;
    const p = spawn(process.execPath, [ENTRY], { cwd: job.root, stdio: ['pipe', 'pipe', 'ignore'], detached: !WINDOWS, windowsHide: true });
    started(p);
    const stop = (text) => { why = why || text; killTree(p); };
    const malformed = () => { spoilt = true; done = null; stop(T`it gave an answer that cannot be read`); };
    const timer = setTimeout(() => stop(T`it was stopped after ${PART_MINUTES} minutes, the time limit of a part`), LIMIT_MS);
    const take = (line) => {
      if (why) return;
      let kind; let value; try { [kind, value] = done ? bad() : read(line); } catch (e) { if (!(e instanceof MalformedAnswer)) throw e; malformed(); return; }
      if (kind === 'at') { file = value; progress += line.length; if (progress > MAX_PROGRESS) stop(T`it told of more files than a repository can hold`); return; }
      size += line.length; if (size > MAX_ANSWER) { stop(T`it found more than one report can hold`); return; }
      if (kind === 'found') addAll(findings, value); else if (kind === 'stopped') why = T`it ended early: ${value}`;
      else if (kind !== 'words') for (const r of kind === 'row' ? [value] : value.rows) { if (covered.has(r.part)) { malformed(); return; } covered.set(r.part, r); }
      if (kind === 'done') { if (covered.size === rows.length) done = value; else malformed(); }
    };
    let tail = []; let size = 0; let progress = 0; let pending = 0; // of the line that has not ended yet
    p.stdout.setEncoding('utf8');
    p.stdout.on('data', (chunk) => {
      if (why) return;
      const lines = chunk.split('\n'); tail.push(lines[0]); pending += lines[0].length;
      for (const l of lines.slice(1)) { take(tail.join('')); tail = [l]; pending = l.length; }
      if (size + pending > MAX_ANSWER) stop(T`it found more than one report can hold`);
    });
    p.stdin.on('error', () => {}); // a process that is gone is named below
    p.stdin.end(JSON.stringify({ ...job, part: cls, parent: process.pid, limit: LIMIT_MS }));
    let rc = null; let finished = false;
    const finish = () => {
      if (finished) return; finished = true;
      clearTimeout(timer); ended(p); p.stdout.destroy();
      if (!why && tail.join('') !== '') malformed();
      if (!why && !(done && rc === 0)) why = T`it ended early${typeof rc === 'number' ? T` with exit ${rc}` : rc ? T` with ${S.code(rc)}` : T``}`;
      if (!why) { resolve({ findings, coverage: rows.map((r) => covered.get(r)), notes: done.notes, files: done.files, done }); return; }
      // a row that came before the trouble stands, unless it came with the answer that was not completed
      const kept = (r) => !spoilt && covered.has(r) && !(done && done.rows.includes(covered.get(r)));
      const reason = T`${why}${file === null ? T`` : T`; it was reading ${at(file)}`}. What it found before that is listed; there can be more`;
      resolve({ findings, coverage: rows.map((r) => (kept(r) ? covered.get(r) : { part: r, status: 'not completed', reason })), notes: [], files: [], done: null });
    };
    p.on('error', () => finish());
    p.on('exit', (code, signal) => { rc = code ?? signal; killTree(p); setTimeout(finish, 5000).unref(); });
    p.on('close', finish);
  });
}

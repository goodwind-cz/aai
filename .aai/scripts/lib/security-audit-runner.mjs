// security-audit-runner.mjs — runs each part of /aai-security-audit in a process of its
// own (spec-security-audit-with-remediation D11), so that a part that hangs, crashes or
// answers with something else cannot take the report with it.
//
// THE RULE THIS FILE KEEPS: a part counts as read only when its process said so in the
// agreed form and then ended by itself. In every other case the part is "not completed",
// what it had delivered before is kept, and nothing of the whole process tree stays behind.
//
// Node stdlib only (docs/TECHNOLOGY.md).

import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { PART_MINUTES } from './security-audit-core.mjs';
import { T, S, at, fits, isText, addAll, told } from './security-output.mjs';

const ENTRY = path.join(path.dirname(fileURLToPath(import.meta.url)), 'security-audit-part.mjs');
const LIMIT_MS = PART_MINUTES * 60 * 1000;
// Characters; more is not taken. The report holds the same up to four times, and a text
// in Node ends at about 512 million, so three full answers still fit.
const MAX_ANSWER = 64 * 1024 * 1024;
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

const isObject = (v) => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
const isInt = (v) => Number.isInteger(v) && v >= 0;
const isStr = (v) => typeof v === 'string';
const maybe = (is) => (v) => v === undefined || v === null || is(v);
const listOf = (is) => (v) => Array.isArray(v) && v.every(is);
// every field that is named has its form, and there is no other one
const form = (fields) => (v) => isObject(v) && Object.entries(fields).every(([k, is]) => is(Object.hasOwn(v, k) ? v[k] : undefined)) && Object.keys(v).every((k) => Object.hasOwn(fields, k));
const oneOf = (...list) => (v) => list.includes(v);

const ROW = { status: oneOf('complete', 'best-effort', 'partial', 'skipped', 'failed'), reason: isText, not_judged: maybe(isInt), not_judged_in_tests: maybe(isInt), not_read: maybe(isInt) };
const FINDING = {
  id: (v) => fits('id', v), rule: isStr, severity: isStr, where: maybe(isStr), file: isStr, line: maybe(isInt), lines: maybe(listOf(isInt)), commit: maybe(isStr),
  package: maybe(isStr), ecosystem: maybe(isStr), version: maybe(isStr), advisory: maybe(isStr), aliases: maybe(Array.isArray), affected_range: maybe(isText), in_range: maybe(oneOf('yes', 'no', 'unknown')),
  evidence: isText, status: oneOf('confirmed', 'unverified', 'false-positive'), reason: isText,
};
const PLACE = form({ file: isStr, line: isInt, test: (v) => typeof v === 'boolean' });
const NAMES = listOf(isStr);
const PARTS = {
  secret: { rows: ['secrets in files', 'secrets in history'], done: {} },
  vulnerability: {
    rows: ['advisories'],
    done: { components: listOf(form({ ecosystem: isStr, name: isStr, version: isStr, file: isStr, line: maybe(isInt), held: maybe(isText), advisories: maybe(isInt) })), gaps: listOf(form({ file: maybe(isStr), text: isText })), unread: NAMES },
  },
  'risky-pattern': {
    rows: ['shell patterns', 'node patterns'],
    done: { unread: NAMES, unjudged: listOf(form({ part: isStr, places: listOf(PLACE) })), seen: form({ shell: NAMES, node: NAMES }), keys: listOf(form({ file: isStr, lines: listOf(form({ line: isInt, key: (v) => fits('key', v) })) })) },
  },
};
export const CLASSES = Object.keys(PARTS);

// ------------------------------------------------------------------ one part

// → { findings, coverage, notes, files, done }: done is null when the part was not completed.
export function runPart(cls, job) {
  const { rows, done: fields } = PARTS[cls];
  const row = form({ part: oneOf(...rows), ...ROW }); const finding = form({ class: oneOf(cls), ...FINDING });
  const kinds = {
    at: maybe(isStr), found: listOf(finding), row, stopped: isText,
    done: form({ rows: listOf(row), notes: listOf(isText), files: NAMES, ...fields }),
  };
  return new Promise((resolve) => {
    const findings = []; const covered = new Map(); let file = null; let done = null; let why = null; let spoilt = false;
    const p = spawn(process.execPath, [ENTRY], { cwd: job.root, stdio: ['pipe', 'pipe', 'ignore'], detached: !WINDOWS, windowsHide: true });
    started(p);
    const stop = (text) => { why = why || text; killTree(p); };
    const malformed = () => { spoilt = true; done = null; stop(T`it gave an answer that cannot be read`); };
    const timer = setTimeout(() => stop(T`it was stopped after ${PART_MINUTES} minutes, the time limit of a part`), LIMIT_MS);
    const take = (line) => {
      if (why) return;
      let m; try { m = told(line); } catch { malformed(); return; }
      const [kind, more] = isObject(m) ? Object.keys(m) : [];
      if (!Object.hasOwn(kinds, kind ?? '') || more !== undefined || done || !kinds[kind](m[kind])) { malformed(); return; }
      if (kind === 'at') file = m.at; else if (kind === 'found') addAll(findings, m.found); else if (kind === 'stopped') why = T`it ended early: ${m.stopped}`;
      else for (const r of kind === 'row' ? [m.row] : m.done.rows) { if (covered.has(r.part)) { malformed(); return; } covered.set(r.part, r); }
      if (kind === 'done') { if (covered.size === rows.length) done = m.done; else malformed(); }
    };
    let tail = []; let size = 0;
    p.stdout.setEncoding('utf8');
    p.stdout.on('data', (chunk) => {
      if (why) return;
      size += chunk.length; if (size > MAX_ANSWER) { stop(T`it found more than one report can hold`); return; }
      const lines = chunk.split('\n'); tail.push(lines[0]);
      for (const l of lines.slice(1)) { take(tail.join('')); tail = [l]; }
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

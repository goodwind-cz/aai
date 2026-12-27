// security-audit-core.mjs — the local parts of /aai-security-audit
// (spec-security-audit-with-remediation D2, D3, D5, D6, D7): secrets in tracked
// files and in the history, risky patterns in shell and Node scripts, and the
// limits. Read-only; every write goes through security-output.mjs.
//
// THE RULE THIS FILE KEEPS: no line of the audited repository, no part of one and
// no length ever leaves these functions. A hit holds its text only in memory; a
// finding holds a rule name and a place.
// Two short digests do leave, and each could confirm a guess of the whole text it
// was made from: the id of a pattern finding (8 digits, from the command without
// the words that have the shape of a secret; it is in the report), and lineKeys (8
// digits, from a line that is not judged; only in the ledger that git ignores,
// and never for a line that the secrets part reports). So a secret that the audit
// does not recognise as one is not protected from such a guess.
//
// Node stdlib only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
import { SECRET_PATTERNS } from './aai-redact.mjs';
import { T, S, AuditError, linesText, at, join, isText, secretLike, numberPaths, addAll, partsOfText, BEST_EFFORT } from './security-output.mjs';

const GIT_ENV = { ...process.env, LC_ALL: 'C', GIT_OPTIONAL_LOCKS: '0', GIT_NO_LAZY_FETCH: '1', GIT_NO_REPLACE_OBJECTS: '1', GIT_TERMINAL_PROMPT: '0', GIT_PAGER: 'cat' };
const GIT_BASE = ['--literal-pathspecs', '-c', 'core.fsmonitor=false', '-c', 'core.quotePath=false', '-c', 'log.showRoot=true', '-c', 'log.showSignature=false', '-c', 'diff.suppressBlankEmpty=false'];

const sha = (s, algo = 'sha256') => createHash(algo).update(s).digest('hex');
// An id is made from what the report shows, so it tells nothing more.
export const findingId = (prefix, ...parts) => `${prefix}-${sha(parts.map((x) => (isText(x) || typeof x === 'number' ? String(x) : 'not shown')).join('\0')).slice(0, 8)}`;

// Each part of the audit has this long, in a process of its own (security-audit-runner.mjs).
export const PART_MINUTES = 10;

// ------------------------------------------------------------------ git

export function git(root, args) {
  const r = spawnSync('git', [...GIT_BASE, ...args], { cwd: root, env: GIT_ENV, encoding: 'latin1', maxBuffer: 1 << 30, timeout: PART_MINUTES * 60000, killSignal: 'SIGKILL' });
  if (r.error || r.status !== 0) throw new AuditError(T`git ${S.prose(args[0])} failed (${r.error ? S.code(r.error.code) : T`exit ${r.status}`})`);
  return r.stdout;
}
const utf8 = (latin1) => Buffer.from(latin1, 'latin1').toString('utf8');

// What git tracks; also gives each path the number that is shown when the path is withheld.
export function listTracked(root) {
  const rows = git(root, ['ls-files', '-s', '-z']).split('\0').filter(Boolean).map((row) => { const m = row.match(/^(\d{6}) [0-9a-f]+ \d\t([\s\S]+)$/); return { mode: m[1], file: utf8(m[2]) }; });
  numberPaths([...new Set(rows.map((r) => r.file))]);
  return rows;
}
// Tracked regular files: [{ file, bytes (latin1) }], plus what was not read.
export function readTracked(root) {
  const files = new Map(); const skipped = []; const failed = []; const absent = [];
  const submodules = [];
  for (const { mode, file } of listTracked(root)) {
    if (mode === '160000') { submodules.push(file); continue; }
    if (mode === '120000') { absent.push(file); continue; }
    if (files.has(file)) continue;
    const abs = path.join(root, file);
    try {
      // a tracked path below a link that points elsewhere is not followed either
      const st = fs.lstatSync(abs);
      const dir = fs.realpathSync(path.dirname(abs));
      if (!st.isFile() || !(dir === root || dir.startsWith(root + path.sep))) { skipped.push([file, T`not a regular file inside the repository, not read`]); absent.push(file); continue; }
      files.set(file, fs.readFileSync(abs, 'latin1'));
    } catch (e) {
      if (e.code === 'ENOENT' || e.code === 'ENOTDIR') { skipped.push([file, T`tracked but not on disk, only its history was read`]); absent.push(file); }
      else failed.push([file, S.code(e.code || 'Error')]);
    }
  }
  const notes = skipped.map(([f, why]) => T`${at(f)}: ${why}`);
  if (submodules.length) notes.push(T`submodules are not read: ${join(submodules.map((f) => at(f)))}`);
  return { files, notes, errors: failed.map(([f, code]) => T`${at(f)} could not be read (${code})`), absent };
}

// ------------------------------------------------------------------ secrets: the shared detector

// The pre-commit secrets gate is the one source of the line detector: its awk
// program, prefilter and minimum length are read from the script itself.
export function loadGateDetector(scriptsDir) {
  let src;
  try { src = fs.readFileSync(path.join(scriptsDir, 'pre-commit-checks.sh'), 'utf8').replace(/\r\n/g, '\n'); } catch { throw new AuditError(T`pre-commit-checks.sh, the source of the secret detector, is missing`); }
  const awk = src.match(/^PCC_AWK='\n([^']+)'$/m);
  const pre = src.match(/^PCC_PRE='([^']+)'$/m);
  const min = src.match(/^PCC_VALUE_MINLEN=(\d+)$/m);
  if (!awk || !pre || !min) throw new AuditError(T`the secret detector could not be read from pre-commit-checks.sh`);
  return { awk: awk[1], pre: pre[1], minlen: min[1] };
}

// The gate's file-name rules: which rule set a path gets.
function pathRules(file) {
  const base = file.slice(file.lastIndexOf('/') + 1);
  const dotenv = /^\.env(\..*)?$/.test(base) || base.endsWith('.env');
  if (/^docs\/ai\/(reports|tdd|validation|reviews)\//.test(file) && !dotenv) return '00';
  if (!/\.env|credentials|secret/.test(file)) return '00';
  if (/^\.env\.(example|sample|template|dist|defaults)$/.test(base)) return '10';
  const plain = base.replace(/(.)\.(j2|tpl|tmpl)$/, '$1');
  if (/^\.env(\..*)?$/.test(plain) || /\.(env|yaml|yml|json|jsonc|json5|toml|ini|cfg|cnf|conf|hcl|tfvars|txt)$/.test(plain)) return '12';
  if (plain.endsWith('.properties')) return '13';
  if (/\.[ct]sv$/.test(plain)) return '14';
  if (/\.(xml|plist|config)$/.test(plain)) return '15';
  return /.\../.test(plain) ? '11' : '12';
}

function awkHits(detector, rules, texts) {
  return new Promise((resolve, reject) => {
    const env = { ...process.env, LC_ALL: 'C', PCC_FILE: '', PCC_FPBASE: '', PCC_FPLIST: '', PCC_FPON: '0' };
    const p = spawn('awk', ['-v', `nh=${rules[0]}`, '-v', `ak=${rules[1]}`, '-v', `minlen=${detector.minlen}`, detector.awk], { env, stdio: ['pipe', 'pipe', 'ignore'] });
    let out = '';
    p.stdout.setEncoding('latin1');
    p.stdout.on('data', (c) => { out += c; });
    p.on('error', () => reject(new AuditError(T`awk, which runs the secret detector, could not be started`)));
    p.stdin.on('error', () => {}); // the exit check below reports it
    p.on('close', (rc) => {
      const rows = out.split('\n');
      if (rc !== 0 || rows.pop() !== 'done') { reject(new AuditError(T`the secret detector did not finish`)); return; }
      resolve(rows.map((n) => Number(n) - 1));
    });
    p.stdin.end(Buffer.from(texts.length ? `${texts.join('\n')}\n` : '', 'latin1'));
  });
}

// A long line is given to the detector in
// pieces that overlap, cut behind a separator where there is one. Runs of blanks are
// shortened, and so are runs of word characters, so that a name, its sign and the begin of
// its value fit into the overlap. No match is lost by that: a word of the detector stays in
// a shortened name, and the whole run is given to it as well, for the tokens inside.
const LONG_LINE = 1024; const OVERLAP = 256; const NEAR = 64; const LONG_RUN = 160;
const KEY_WORDS = [/password|passwd|secret|token|api[_-]?key|access[_-]?key|private[_-]?key/i, /pwd|[^a-z]pass(?:phrase)?[^a-z]/i];
function shortRun(r) {
  const name = r.slice(Math.max(r.lastIndexOf('/'), r.lastIndexOf('+')) + 1); // the characters a name can have
  return `${r.slice(0, LONG_RUN / 2)}${KEY_WORDS.map((re) => name.match(re)?.[0]).find(Boolean) || ''}${r.slice(-LONG_RUN / 2)}`;
}
const SEPARATOR = /[\s{,;([#]/;
const TAG = /<([A-Za-z_][^\s<>/]*)\s[^<>]*>/g;
function piecesOf(text) {
  const less = text.replace(/[ \t]{17,}/g, (r) => r.slice(0, 16));
  if (less.length <= LONG_LINE) return [less];
  const runs = []; const short = less.replace(/[A-Za-z0-9_.+/-]{161,}/g, (r) => { runs.push(r); return shortRun(r); });
  const out = []; cutInto(out, short, ''); for (const r of runs) cutInto(out, r, '.');
  return out;
}
function cutInto(out, s, first) {
  const behind = (p) => { for (let k = p; k > p - NEAR; k -= 1) if (SEPARATOR.test(s[k - 1])) return k; return p; };
  for (let from = 0; ;) {
    // a mark before a later piece: it is no start of a line, and a key starts there only behind a separator
    const mark = from === 0 ? first : SEPARATOR.test(s[from - 1]) ? ';' : '.';
    if (s.length - from <= LONG_LINE) { out.push(mark + s.slice(from)); return; }
    const end = behind(from + LONG_LINE); out.push(mark + s.slice(from, end)); from = behind(end - OVERLAP);
  }
}
// The backstop: of one file (in the history: of one change to it) the detector gets this much.
const MAX_DETECTOR = 4 * 1024 * 1024;
const BATCH_BYTES = 32 * 1024 * 1024;
const everywhere = SECRET_PATTERNS.map(([name, re]) => [name, new RegExp(re.source, `${re.flags.replace('g', '')}g`)]);
const TOKENS = everywhere.filter(([name]) => name !== 'secret_pem');
// The matches of one pattern in a text of any length. A later part starts at its
// second character, so that a word is not taken to begin where the part does.
function* matchesOf(re, text) {
  for (const [from, t] of partsOfText(text)) {
    re.lastIndex = from ? 1 : 0;
    for (let m; (m = re.exec(t)) !== null;) { yield m[0]; if (!m[0]) re.lastIndex += 1; }
  }
}
const holds = (re, text) => !matchesOf(re, text).next().done;
const PLACEHOLDER = /example|dummy|placeholder|redacted|changeme|change[_-]me|replace[_-]?me|xxxx|your[_-]/i;

// Feeds lines to both sources. A hit is { file, line, commit, text, names }.
class SecretScanner {
  constructor(detector) {
    this.detector = detector;
    this.pre = Object.fromEntries(['00', '10', '11', '12', '13', '14', '15'].map((r) => [r, r[1] > '3' ? /./ : new RegExp(`${detector.pre}${r[0] === '1' ? '|://' : ''}${r[1] !== '0' ? '|:|=' : ''}`, 'i')]));
    this.groups = {};
    this.hits = new Map();
    this.pend = false;
    this.given = 0; // of this file
    this.cut = new Set(); // files the detector did not read to the end
  }

  hit(meta, name) {
    const key = `${meta.file}\0${meta.commit}\0${meta.line}`;
    const h = this.hits.get(key) || { ...meta, names: [] };
    if (!h.names.includes(name)) h.names.push(name);
    this.hits.set(key, h);
  }

  // `meta` null: only the text around a line, never a hit itself
  add(rules, meta, text = meta.text) {
    if (meta) for (const [name, re] of TOKENS) if (holds(re, text)) this.hit(meta, name);
    const begin = text.includes('-----BEGIN');
    if (!this.pend && !begin && !this.pre[rules].test(text)) return;
    const g = this.groups[rules] || (this.groups[rules] = { texts: [], metas: [], bytes: 0 });
    this.given += text.length;
    if (this.given > MAX_DETECTOR) { if (meta) this.cut.add(meta.file); this.pend = false; return; }
    const pieces = piecesOf(text);
    // an XML tag and its value must fit into one piece: once more without the attributes
    const bare = rules[1] === '5' && pieces.length > 1 ? text.replace(TAG, '<$1>') : text;
    if (bare !== text) pieces.push(...piecesOf(bare));
    for (const piece of pieces) { g.texts.push(piece); g.metas.push(meta); g.bytes += piece.length; }
    // the detector judges a private-key header by the next line that is not blank
    if (begin) this.pend = true; else if (text.trim() !== '' && !ARMOR.test(text)) this.pend = false;
  }

  // End of one file: a key header at its end must not meet the next file's text.
  endOfText(rules) {
    if (this.pend && this.groups[rules]) { this.groups[rules].texts.push('.'); this.groups[rules].metas.push(null); }
    this.pend = false; this.given = 0;
  }

  get full() { return !this.pend && Object.values(this.groups).some((g) => g.bytes > BATCH_BYTES); }

  async flush() {
    const groups = this.groups; this.groups = {};
    for (const [rules, g] of Object.entries(groups)) {
      for (const i of await awkHits(this.detector, rules, g.texts)) if (g.metas[i]) this.hit(g.metas[i], 'gate');
    }
  }
}

function nameOf(hit) {
  const token = hit.names.find((n) => n !== 'gate');
  if (token) return token;
  const known = everywhere.find(([, re]) => holds(re, hit.text));
  if (known) return known[0];
  return /\bASIA[0-9A-Z]{16}\b/.test(hit.text) ? 'secret_aws' : /\bgh[usr]_[A-Za-z0-9]{36}/.test(hit.text) ? 'secret_token' : /PRIVATE KEY/.test(hit.text) ? 'secret_pem' : 'credential_value';
}

// A private key is the whole block, not its first line: the text from the header to the
// END line or the next header. A digest of it is held in memory only, to tell one key from another.
const isKeyHeader = (l) => l.includes('-----BEGIN') && /-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----$/.test(l.trimEnd().slice(-4096));
const MAX_KEY_LINES = 400;
const ARMOR = /^[ \t"',+]*(?:Version|Comment|MessageID|Hash|Charset): /; // a line of a PGP block before its body
function keyOf(lines, i) {
  if (!isKeyHeader(lines[i])) return { block: '' };
  let e = i + 1; while (e < lines.length && e - i < MAX_KEY_LINES && !/-----(?:END|BEGIN)/.test(lines[e])) e += 1;
  const text = lines.slice(i + 1, e).map((l) => l.trim()).filter(Boolean);
  return { block: sha(text.join('\n')), first: text.find((l) => !ARMOR.test(l)) || '', rows: e - i };
}
// What makes two hits the same secret: the file, the line and, for a key, its block.
export const sameSecret = (h) => `${h.file}\0${h.text}\0${h.block || ''}`;

// The numbers of the lines of one file that the secrets part reports, for a private key
// with its whole block; every line when the detector did not read to the end.
export async function secretLines(file, body, detector) {
  const { hits, cut } = await scanTrackedSecrets(new Map([[file, body]]), detector);
  const real = []; let n = 1; // that part also ends a line at a NUL, a script does not
  for (const c of `${body}\n`.match(/[\n\0]/g)) { real.push(n); if (c === '\n') n += 1; }
  if (cut.length) return new Set(real);
  return new Set(hits.flatMap((h) => real.slice(h.line - 1, h.line + (h.rows || 0))));
}

// onFile: told the name of the file that is read, null while the detector reads many
export async function scanTrackedSecrets(files, detector, onFile = () => {}) {
  const s = new SecretScanner(detector);
  for (const [file, body] of files) {
    onFile(file);
    const rules = pathRules(file);
    const lines = body.replaceAll('\0', '\n').split('\n').map((l) => (l.endsWith('\r') ? l.slice(0, -1) : l));
    lines.forEach((l, i) => s.add(rules, { file, line: i + 1, commit: null, text: l, ...(l.includes('-----BEGIN') ? keyOf(lines, i) : { block: '' }) }));
    s.endOfText(rules);
    if (s.full) { onFile(null); await s.flush(); }
  }
  onFile(null); await s.flush();
  return { hits: [...s.hits.values()], cut: [...s.cut] };
}

// git writes a path with a quote, a backslash or a control character C-quoted.
function unquotePath(name) {
  if (!/^".*"$/.test(name)) return name;
  const short = { a: '\x07', b: '\b', t: '\t', n: '\n', v: '\v', f: '\f', r: '\r' };
  return name.slice(1, -1).replace(/\\([0-7]{3}|.)/g, (_, x) => (x.length === 3 ? String.fromCharCode(parseInt(x, 8)) : short[x] || x));
}

// Reads `git log -p` as a stream. on.line({ commit, file, line, text, added }) gets every
// line of a result that the patch shows, on.end() comes at the end of each file.
async function readLog(root, args, paths, on) {
  const p = spawn('git', [...GIT_BASE, 'log', '--all', '--reverse', '--format=%x00commit %H', '-p', ...args, '--text',
    '--cc', // a merge result: the lines no parent has
    '--no-color', '--no-ext-diff', '--no-textconv', '--no-renames', '--no-notes', '--submodule=short', '--src-prefix=a/', '--dst-prefix=b/', '--', ...paths],
  { cwd: root, env: GIT_ENV, stdio: ['ignore', 'pipe', 'ignore'] });
  const closed = new Promise((resolve) => { p.on('error', () => resolve('could not be started')); p.on('close', (rc, sig) => resolve(sig ? `signal ${sig}` : rc)); });
  let commit = null; let commits = 0; let file = null; let hunk = false; let columns = 1; let next = 0;
  const onLine = (raw) => {
    if (raw.startsWith('\0commit ')) { on.end(); commit = raw.slice(8); commits += 1; file = null; hunk = false; return; }
    if (raw.startsWith('diff ')) { on.end(); file = null; hunk = false; return; }
    if (!hunk && raw.startsWith('+++ ')) {
      const name = raw.slice(4).replace(/\t$/, '');
      file = name === '/dev/null' ? null : utf8(unquotePath(name).replace(/^b\//, ''));
      return;
    }
    const at = raw.match(/^(@{2,}) .*?\+(\d+)(?:,\d+)? @+/);
    if (at) { hunk = true; columns = at[1].length - 1; next = Number(at[2]); return; }
    if (!hunk || !file) return;
    const marks = raw.slice(0, columns);
    if (marks.includes('-') || raw[0] === '\\') return;
    const line = next; next += 1;
    let text = raw.slice(columns);
    if (text.endsWith('\r')) text = text.slice(0, -1);
    if (text.includes('\0')) text = text.replaceAll('\0', ' ');
    on.line({ commit, file, line, text, added: marks === '+'.repeat(columns) });
  };
  let tail = '';
  p.stdout.setEncoding('latin1');
  for await (const chunk of p.stdout) {
    const lines = (tail + chunk).split('\n');
    tail = lines.pop();
    for (const l of lines) onLine(l);
    if (on.chunk) await on.chunk();
  }
  if (tail) onLine(tail);
  on.end();
  const rc = await closed;
  if (rc !== 0) throw new AuditError(T`git log failed (${typeof rc === 'number' ? T`exit ${rc}` : S.prose(rc)})`);
  return commits;
}

// Every line a commit reachable from any ref adds. `tracked` holds sameSecret()
// of what is already reported from the files on disk.
export async function scanHistorySecrets(root, detector, tracked, onFile = () => {}) {
  const count = Number(git(root, ['rev-list', '--all', '--count']).trim());
  if (!count) return { hits: [], commits: 0, cut: [] };
  const s = new SecretScanner(detector);
  const seenLines = new Set(); const keyFiles = new Set();
  let rules = '00'; let of = null;
  const commits = await readLog(root, ['-U0'], [], {
    end() { s.endOfText(rules); of = null; },
    line({ commit, file, line, text, added }) {
      if (!added) return;
      if (file !== of) { of = file; onFile(file); rules = pathRules(file); }
      if (isKeyHeader(text)) keyFiles.add(file);
      // the same line of the same file, added again later, is one finding; the
      // lines around a private-key header are always kept together
      if (!s.pend && !text.includes('-----BEGIN')) {
        const key = sha(`${file}\0${text}`, 'sha1').slice(0, 20);
        if (seenLines.has(key)) return;
        seenLines.add(key);
      }
      s.add(rules, { file, line, commit, text });
    },
    chunk: () => (s.full ? (onFile(null), s.flush()) : null),
  });
  onFile(null);
  if (commits !== count) throw new AuditError(T`git log gave ${commits} of ${count} commits`);
  await s.flush();
  const hits = [...s.hits.values()].filter((h) => !(keyFiles.has(h.file) && isKeyHeader(h.text)));
  addAll(hits, await scanHistoryKeys(root, detector, [...keyFiles]));
  return { hits: hits.filter((h) => !tracked.has(sameSecret(h))), commits, cut: [...s.cut] };
}

// A new key can replace an old one below an unchanged header line, so the files that
// ever held a header are read once more, whole, at each commit that changed them.
async function scanHistoryKeys(root, detector, files) {
  const s = new SecretScanner(detector); const seen = new Set(); // digests of keys, never passed on
  let version = [];
  const end = () => {
    const lines = version.map((v) => v.text);
    version.forEach((v, i) => {
      if (!isKeyHeader(v.text)) return;
      const meta = { file: v.file, line: v.line, commit: v.commit, text: v.text, ...keyOf(lines, i) };
      const key = sha(sameSecret(meta)); if (seen.has(key)) return; seen.add(key);
      const rules = pathRules(v.file); s.add(rules, meta);
      s.add(rules, null, meta.first || '.');
      s.endOfText(rules);
    });
    version = [];
  };
  while (files.length) {
    const some = []; let size = 0; // the length of a command line is limited
    while (files.length && size + files[0].length < 20000) { some.push(files.shift()); size += Buffer.byteLength(some.at(-1)) + 1; }
    if (!some.length) throw new AuditError(T`a path in the history is too long to read`);
    await readLog(root, ['-U1000000', '--full-history'], some, { end, line: (l) => { version.push(l); } });
  }
  await s.flush();
  return [...s.hits.values()].filter((h) => isKeyHeader(h.text));
}

// ------------------------------------------------------------------ the reviewed exceptions

const GLOB_PART = /\[(!|\^)?((?:\]|[^\]])[^\]]*)\]|[\s\S]/gu;
// The gate's rule for a glob that is almost a catch-all: it has a star and no 3 literal characters in a row.
function nearCatchAll(glob) {
  let run = 0; let max = 0;
  for (const [t, , set] of glob.matchAll(GLOB_PART)) {
    if (t === '*' || t === '?' || set !== undefined) run = 0; else if (t !== '\\') { run += 1; max = Math.max(max, run); }
  }
  return glob.includes('*') && max < 3;
}
// A shell glob (* ? [set]) as a list of one-character tests; null is a star.
function parseGlob(glob) {
  const out = [];
  for (const [t, neg, set] of glob.matchAll(GLOB_PART)) {
    if (t === '*') { if (out.at(-1) !== null) out.push(null); } else if (t === '?') out.push(() => true);
    else if (set === undefined) out.push((c) => c === t);
    else { let re; try { re = new RegExp(`^[${neg ? '^' : ''}${set.replace(/[\\\]^[]/g, '\\$&')}]$`, 'u'); } catch { return null; } out.push((c) => re.test(c)); }
  }
  return out;
}
// Goes back to the last star only, so the work stays within text times glob.
function globMatches(glob, text) {
  const s = [...text]; let i = 0; let g = 0; let star = -1; let mark = 0;
  while (i < s.length) {
    if (g < glob.length && glob[g] === null) { star = g; g += 1; mark = i; } else if (g < glob.length && glob[g](s[i])) { i += 1; g += 1; } else if (star >= 0) { g = star + 1; mark += 1; i = mark; } else return false;
  }
  while (glob[g] === null) g += 1;
  return g === glob.length;
}

const trimBlanks = (s) => { let a = 0; let b = s.length; while (a < b && (s[a] === ' ' || s[a] === '\t')) a += 1; while (b > a && (s[b - 1] === ' ' || s[b - 1] === '\t')) b -= 1; return s.slice(a, b); };
// docs/ai/secrets-allowlist.txt, the gate's own list: "path <glob>" and
// "fingerprint <hex>". → { match(hit) → reason | null, notes }
export function loadAllowlist(body) {
  const globs = []; const prints = new Set(); const notes = [];
  (body || '').replace(/^\u00ef\u00bb\u00bf/, '').split('\n').forEach((raw, i) => {
    const l = raw.trim();
    const p = l.match(/^path\s+(.+)$/);
    const f = l.match(/^fingerprint\s+([0-9a-f]{40}|[0-9a-f]{64})$/);
    if (f) prints.add(f[1]);
    else if (p) {
      const glob = p[1].length <= 1024 ? parseGlob(utf8(p[1])) : null;
      if (!glob) notes.push(T`secrets allowlist line ${i + 1}: not a readable glob, ignored`);
      else if (['zz-aai-allowlist-probe', 'zz/aai/allowlist/probe.zz'].some((x) => globMatches(glob, x))) notes.push(T`secrets allowlist line ${i + 1}: catch-all entry ignored`);
      else if (nearCatchAll(utf8(p[1]))) notes.push(T`secrets allowlist line ${i + 1}: near catch-all entry ignored`);
      else globs.push(glob);
    }
  });
  const fingerprint = (hit, algo) => {
    const b = Buffer.concat([Buffer.from(`${hit.file}\n`, 'utf8'), Buffer.from(trimBlanks(hit.text), 'latin1')]);
    return createHash(algo).update(`blob ${b.length}\0`).update(b).digest('hex');
  };
  return {
    notes,
    match(hit) {
      if (globs.some((g) => globMatches(g, hit.file))) return T`reviewed exception: a path entry of docs/ai/secrets-allowlist.txt`;
      if (prints.size && (prints.has(fingerprint(hit, 'sha1')) || prints.has(fingerprint(hit, 'sha256')))) return T`reviewed exception: a fingerprint entry of docs/ai/secrets-allowlist.txt`;
      return null;
    },
  };
}

const SECRET_RULES = {
  secret_pem: T`a private key header with a key body`,
  secret_aws: T`the shape of an AWS access key id`,
  secret_token: T`a provider token prefix (such as GitHub, Slack, Stripe, Google or an sk- key)`,
  twilio_sid: T`the shape of a Twilio account or key id`,
  credential_value: T`a credential-like name with a value that is not a word, a reference or a placeholder`,
};
const secretEvidence = (rule) => T`the line holds ${SECRET_RULES[rule]}; the value is not shown`;

export function secretFindings(hits, allow) {
  const ids = new Map();
  return hits.map((hit) => {
    const rule = nameOf(hit);
    const evidence = secretEvidence(rule);
    // a placeholder only when the gate's detector passes the line and every token on it is one
    const tokens = TOKENS.flatMap(([, re]) => [...matchesOf(re, hit.text)]);
    const sample = !hit.names.includes('gate') && tokens.length > 0 && tokens.every((t) => PLACEHOLDER.test(t));
    const allowed = allow.match(hit);
    const reason = allowed || (sample ? T`the matched text holds a placeholder word` : null);
    // two withheld paths of one commit read the same: the second gets its own id
    const key = [S.prose(rule), S.path(hit.file), S.commit(hit.commit), hit.line];
    const nth = ids.get(key.join('\0')) || 0; ids.set(key.join('\0'), nth + 1);
    return {
      id: findingId('secret', ...key, ...(nth ? [nth] : [])), class: 'secret', rule, severity: 'high',
      where: hit.commit ? 'history' : 'file', file: hit.file, line: hit.line, ...(hit.commit ? { commit: hit.commit } : {}),
      evidence, status: reason ? 'false-positive' : 'unverified',
      reason: reason || T`the audit never tests whether a credential is real or still works`,
    };
  });
}

// ------------------------------------------------------------------ risky patterns: shell

// Same-length copy of a script in which everything that is not code is set
// aside: comments become blanks, quoted text becomes \x01 (a line end in it \x04),
// an expansion inside double quotes becomes \x02 and the body of ${ } becomes \x03.
// An unquoted expansion keeps its $, of an unquoted $(( )) it is \x05. Text inside $( ), <( ) and backticks is code
// again, wherever it stands, between the marks \x0e (\x10 inside double quotes, \x06 in
// the text of a heredoc) and \x0f; an array =( ) is between \x11 and \x12.
// `comment`: 1 for each character of a comment. `heredocs`: { at, from, end, literal, outer }
// of each heredoc: where its << stands, its text, whether its word is quoted, the one around it.
// `kept`: above 0 for each character inside ${name:=text} or $(( )), where a variable gets it or
// it is calculated with.
// `body`: the text is that of a heredoc.
export function maskShell(src, { body = false, nest = 0 } = {}) {
  const out = src.split(''); const n = src.length;
  const comment = new Uint8Array(n); const kept = new Int32Array(n + 1);
  const put = (i, c) => { if (i < n) out[i] = src[i] === '\n' ? '\x04' : c; };
  const stack = [{ mode: body ? 'body' : 'code', close: null, depth: 0, cases: 0 }];
  let heredocs = []; const bodies = []; let whole = true; let i = 0;
  const code = (close, mark) => ({ mode: 'code', close, mark, depth: 0, cases: 0 });
  // Whether a word can start at i: after a blank, an operator or an opening bracket that is not
  // quoted, escaped or a part of a word. `glued`: for each open bracket, whether it belongs to a
  // word (a pattern such as @(a|b)); `ended`: the index after a bracket that ended a command.
  let ended = -1;
  const wordStarts = (f) => {
    if (i === 0 || ended === i) return true;
    const c = src[i - 1]; const m = out[i - 1];
    if (c === '(') return m !== '\x01' && !(m === '(' && f.glued?.at(-1));
    if (c === '`') return OPEN.includes(m);
    return /[\s;&|]/.test(c) && m !== '\x01' && m !== '\x04';
  };
  // A # starts a comment where a word can start, but not in the regular expression or the
  // brackets of [[ ]].
  const startsComment = (f) => wordStarts(f) && !f.inWord && !(f.test && (f.depth > f.test.depth || /=~\s*$/.test(src.slice(Math.max(0, i - 50), i))));
  const closing = (j) => { // j at a quote; the index of the one that ends it, or n
    const q = src[j]; let k = j + 1;
    while (k < n && src[k] !== q) k += q === '"' && src[k] === '\\' ? 2 : 1;
    return Math.min(k, n);
  };
  const quote = (c) => { // i at a single quote
    const end = closing(i);
    if (end === n) { whole = false; i = n; return; }
    for (; i <= end; i += 1) put(i, c);
  };
  const arithmeticEnd = (j) => { // j at "(("; index after the matching "))" or -1
    let depth = 0; const stop = Math.min(n, j + 2000);
    for (let k = j; k < stop; k += 1) {
      const c = src[k];
      if (c === '\\') k += 1;
      else if (c === "'" || c === '"') { k += 1; while (k < stop && src[k] !== c) k += c === '"' && src[k] === '\\' ? 2 : 1; } else if (c === '(') depth += 1;
      else if (c === ')') { depth -= 1; if (depth === 1 && src[k + 1] === ')') return k + 2; if (depth <= 1) return -1; }
    }
    if (stop < n) whole = false;
    return -1;
  };
  const arithmetic = (at) => { const end = arithmeticEnd(at); if (end < 0) return false; for (; i < at + 2; i += 1) put(i, '\x01'); kept[at] += 1; kept[end] -= 1; stack.push({ mode: 'arithmetic', end }); return true; };
  // mark: '$' unquoted, \x02 quoted, \x01 in arithmetic
  const expansion = (mark, ansi = mark === '$') => {
    const c = src[i + 1];
    if (c === '(' && src[i + 2] === '(') { const at1 = i; if (arithmetic(i + 1)) { if (mark === '$') out[at1] = '\x05'; return; } }
    if (c === '(') { put(i, mark); put(i + 1, mark === '$' ? '\x0e' : '\x10'); i += 2; stack.push(code(')', '\x0f')); return; }
    if (c === '{') {
      const head = src.slice(i + 1, i + 200);
      if (/^\{[\s|]/.test(head)) whole = false; // ${ command; } of newer shells
      // in double quotes a single quote counts only in a pattern
      const quotes = mark === '$' || !/^\{[#!]?(?:\w+|[@*#?$!-])(?:\[[^\]]*\])?:?[-=?+]/.test(head);
      const sets = /^\{\w+(?:\[[^\]]*\])?:?=/.test(head); if (sets) kept[i] += 1;
      put(i, mark); put(i + 1, '\x03'); i += 2; stack.push({ mode: 'param', mark, quotes, sets }); return;
    }
    if (ansi && c === "'") {
      let k = i + 2; while (k < n && src[k] !== "'") k += src[k] === '\\' ? 2 : 1;
      if (k >= n) whole = false;
      for (; i <= k && i < n; i += 1) put(i, '\x01'); return;
    }
    if (mark === '$' && c === '"') { put(i, '\x01'); i += 1; return; }
    if (c === '$') { put(i, mark); put(i + 1, '\x01'); i += 2; return; }
    if (c && /[A-Za-z0-9_@*#?!-]/.test(c)) { put(i, mark); i += 1; return; }
    if (mark !== '$') put(i, '\x01');
    i += 1;
  };
  const backtick = (open) => { put(i, open); i += 1; stack.push(code('`', '\x0f')); };
  const readHeredocs = () => {
    const pending = heredocs; heredocs = [];
    for (const h of pending) {
      const from = i; let end = i; h.done = false;
      while (i < n && !h.done) {
        let stop = src.indexOf('\n', i); if (stop === -1) stop = n;
        const line = src.slice(i, stop); end = i; i = Math.min(stop + 1, n);
        h.done = (h.dash ? line.replace(/^\t+/, '') : line).replace(/\r$/, '') === h.word;
      }
      if (!h.done) { whole = false; end = n; }
      let text = null;
      const body1 = { at: h.at, from, end, literal: h.literal, owner: null, outer: null }; bodies.push(body1);
      if (h.literal) { /* no shell reads it here */ } else if (nest >= 4) whole = false;
      else {
        const inner = maskShell(src.slice(from, end), { body: true, nest: nest + 1 });
        if (!inner.balanced) whole = false;
        text = inner.masked; inner.comment.forEach((x, k) => { if (x) comment[from + k] = 1; }); inner.kept.forEach((x, k) => { if (x) { kept[from + k] += 1; kept[from + k + 1] -= 1; } });
        for (const x of inner.heredocs) bodies.push(Object.assign(x, { at: from + x.at, from: from + x.from, end: from + x.end, outer: x.outer || body1 }));
      }
      for (let k = from; k < i; k += 1) if (src[k] !== '\n' || (text && k < end)) out[k] = text && k < end ? text[k - from] : ' ';
    }
  };
  while (i < n) {
    const f = stack.at(-1); const c = src[i];
    if (f.mode === 'dq') {
      if (c === '"') { put(i, '\x01'); i += 1; stack.pop(); } else if (c === '\\') { put(i, '\x01'); put(i + 1, '\x01'); i += 2; } else if (c === '$') expansion('\x02');
      else if (c === '`') backtick('\x10'); else { put(i, '\x01'); i += 1; }
      continue;
    }
    if (f.mode === 'param') {
      if (c === '}') { put(i, '\x03'); i += 1; stack.pop(); if (f.sets) kept[i] -= 1; } else if (c === '\\') { put(i, '\x03'); put(i + 1, '\x03'); i += 2; } else if (c === '"') { put(i, '\x03'); i += 1; stack.push({ mode: 'dq' }); } else if (c === "'" && f.quotes) quote('\x03');
      else if (c === '$') expansion(f.mark, f.quotes); else if (c === '`') backtick(f.mark === '$' ? '\x0e' : '\x10'); else { put(i, '\x03'); i += 1; }
      continue;
    }
    if (f.mode === 'arithmetic') {
      if (i >= f.end - 2) { if (i > f.end - 2) whole = false; for (; i < f.end; i += 1) put(i, '\x01'); stack.pop(); } else if (c === '$') expansion('\x01'); else if (c === '`') backtick('\x10'); else { put(i, '\x01'); if (c === '\\') { i += 1; put(i, '\x01'); } i += 1; }
      continue;
    }
    if (f.mode === 'body') {
      if (c === '\\') { put(i, ' '); put(i + 1, ' '); i += 2; } else if (c === '$') expansion('\x02'); else if (c === '`') backtick('\x10'); else { if (c !== '\n') out[i] = ' '; i += 1; }
      continue;
    }
    if (c === '\\') {
      if (src[i + 1] === '`' && stack.some((x) => x.close === '`')) whole = false; // ` ` inside ` `
      if (src[i + 1] === '\n') { const joined = i > 0 && /[^\s;&|()<>]/.test(src[i - 1]) && /[^\s;&|()<>]/.test(src[i + 2] || ' '); out[i] = joined ? '\x01' : ' '; out[i + 1] = out[i]; } else { put(i, '\x01'); if (i + 1 < n && !/[a-z]/.test(src[i + 1])) put(i + 1, '\x01'); }
      i += 2; continue;
    }
    if (c === '\n') { i += 1; if (heredocs.length) readHeredocs(); continue; }
    if (c === "'") { quote('\x01'); continue; }
    if (c === '"') { put(i, '\x01'); i += 1; stack.push({ mode: 'dq' }); continue; }
    if (c === '#' && startsComment(f)) { while (i < n && src[i] !== '\n' && !(f.close === '`' && src[i] === '`')) { out[i] = ' '; comment[i] = 1; i += 1; } continue; }
    if (c === '$') { expansion('$'); continue; }
    if (c === '`') { if (f.close === '`') { stack.pop(); put(i, '\x0f'); i += 1; } else backtick('\x0e'); continue; }
    if (c === '<' && src[i + 1] === '<') {
      if (src[i + 2] === '<') { i += 3; continue; }
      const m = src.slice(i, i + 200).match(/^<<(-?)[ \t]*(?:'([^'\n]+)'|"([^"\n]+)"|(\\?)([A-Za-z0-9_.+!%-]+))(?=[\s;&|<>()`]|$)/);
      if (m) { heredocs.push({ at: i, dash: m[1] === '-', word: m[2] ?? m[3] ?? m[5], literal: m[4] !== '' }); for (let k = i + 2; k < i + m[0].length; k += 1) out[k] = '\x01'; i += m[0].length; continue; }
      whole = false; i += 2; continue;
    }
    if (c === '(') {
      if (src[i + 1] === '(' && arithmetic(i)) continue;
      const before = src[i - 1]; const array = before === '=' && /(?:^|[\s;&|(){}])[A-Za-z_]\w*\+?=$/.test(src.slice(Math.max(0, i - 200), i));
      if (array || before === '<' || before === '>') { put(i, array ? '\x11' : '\x0e'); i += 1; stack.push(code(')', array ? '\x12' : '\x0f')); continue; }
      if (before === '=' && /(?:^|\s)=$/.test(src.slice(Math.max(0, i - 2), i))) { out[i - 1] = '<'; put(i, '\x0e'); i += 1; stack.push(code(')', '\x0f')); continue; } // =( ) of zsh
      f.depth += 1; { const g = !wordStarts(f) && !/^\(\s*\)/.test(src.slice(i, i + 50)); (f.glued ??= []).push(g); if (g) f.inWord = (f.inWord || 0) + 1; } i += 1; continue;
    }
    if (c === ')') {
      if (f.depth > 0) { f.depth -= 1; if (f.glued.pop()) f.inWord -= 1; else if (!f.test) ended = i + 1; }
      else if (f.close === ')' && f.cases === 0) { put(i, f.mark); stack.pop(); } else ended = i + 1; // the end of a pattern of case
      i += 1; continue;
    }
    if (c === '[' && !f.test && /^\[\[\s/.test(src.slice(i, i + 3)) && /(?:^|[\n;&|(){}!`]|\b(?:if|then|elif|else|while|until|do|time))[ \t]*$/.test(src.slice(Math.max(0, i - 50), i))) { f.test = { depth: f.depth }; i += 2; continue; }
    if (c === ']' && f.test && src[i + 1] === ']' && /\s/.test(src[i - 1]) && f.depth === f.test.depth) { f.test = null; i += 2; continue; }
    if (/[ce]/.test(c) && (i === 0 || /[\s;&|(`]/.test(src[i - 1]))) {
      const w = src.slice(i, i + 5);
      if (/^case\s/.test(w)) f.cases += 1;
      else if (/^esac(?:[\s;&|)`]|$)/.test(w) && f.cases > 0) f.cases -= 1;
    }
    i += 1;
  }
  if (body) { // only what stands in a substitution is code
    let depth = 0;
    for (let k = 0; k < n; k += 1) {
      const open = OPEN.includes(out[k]);
      if (!depth) out[k] = open ? '\x06' : src[k] === '\n' ? '\n' : ' ';
      if (open) depth += 1; else if (depth && CLOSE.includes(out[k])) depth -= 1;
    }
  }
  for (let k = 1; k <= n; k += 1) kept[k] += kept[k - 1];
  return { masked: out.join(''), kept: kept.subarray(0, n), balanced: whole && stack.length === 1 && heredocs.length === 0, comment, heredocs: bodies };
}

// Words that start another command, with the options of theirs that take a value.
const WRAPPERS = new Map(Object.entries({
  then: '', do: '', else: '', if: '', elif: '', while: '', until: '', coproc: '', nohup: '', builtin: '', setsid: '',
  time: 'fo format output', exec: 'a', command: '', nice: 'n adjustment', timeout: 'ks kill-after signal',
  sudo: 'ughpCrtTUDR user group host prompt close-from role type command-timeout other-user chdir chroot', env: 'uC unset chdir',
}).map(([w, o]) => { const [short, ...long] = o.split(' '); return [w, { short, long: new Set(long) }]; }));
const SHELLS = new Set(['sh', 'bash', 'dash', 'zsh', 'ksh']);
const MAX_COMMAND = 4096; // characters of one command that are looked at
const MAX_TEXT = 4 * MAX_COMMAND; // and of a text that is read as a script of its own, a heredoc excepted
const MAX_WORK = 4 * 1024 * 1024; // characters looked at in one file, nested texts counted each time

const OPEN = '\x06\x0e\x10\x11'; const CLOSE = '\x0f\x12';
const HOLE = '\ue000'; // stands for a value in a text: of an expansion, or one that Node puts in
// A word as the shell would read it, or null when it holds an expansion or character codes.
function literalWord(raw, masked) {
  if (/[\x02$\x05\x06\x0e\x10\x11]/.test(masked) || /\$\(\(/.test(raw)) return null;
  let codes = false; // $"..." reads as "...", and $'...' as '...' while no backslash is in it
  const word = raw.replace(/\\\n/g, '').replace(/\$'((?:[^'\\]|\\[\s\S])*)'|'([^']*)'|\$?"((?:[^"\\]|\\[\s\S])*)"|\\([\s\S])/g, (_, ansi, a, b, c) => { if (ansi?.includes('\\')) codes = true; return ansi ?? a ?? (b !== undefined ? b.replace(/\\(["\\$`])/g, '$1') : c); });
  return codes ? null : word;
}
// Every command of a script, in one pass from left to right, with a stack for the
// commands inside $( ), <( ), ` ` and =( ): what stands inside is a part of the word
// around it. [{ name, start, end, stop, words, piped, from, sub, block }], ordered by start.
// name: the last part of the command word, null when the word holds an expansion, or the
// word that ends a block ( } fi done esac and the bracket); stop: where the command ends;
// words: [start, end] of its arguments and redirections; piped: it reads from a pipe, from:
// the command on the other side; sub: the substitution around it, { opener: '<', '>', '$' or
// 'heredoc', host: the command that gets its text, assigned: a variable gets it }; block: the
// innermost block around it, { parent, end: the command that ends it, fn: the name when it is
// the body of a function }; away: it stands behind nohup or coproc, which keep its output. `claim(start, end, command)` is called for each word, inner words
// first, with the command it is the name, an argument or a redirection of, or null.
// `moved` gets the words of each `exec` that only redirects.
const BLOCKS = { __proto__: null, if: 'fi', while: 'done', until: 'done', for: 'done', select: 'done', case: 'esac' };
const ENDS = new Set(['}', ')', 'fi', 'done', 'esac']);
function commandsOf(masked, src, claim = () => {}, moved = []) {
  const out = []; const n = masked.length; const stack = [];
  const fresh = (t, piped = false, from = null) => {
    if (t.cur) t.cur.stop = Math.min(i, n);
    if (t.wrapper?.moves && t.ready) for (const [a, b] of t.early) moved.push([a, b]);
    return Object.assign(t, { ready: true, piped, from, wrapper: null, skip: '', start: -1, cur: null, early: [], away: false });
  };
  const frame = (sub) => fresh({ sub, subs: [], block: null, fn: null, cur: null });
  const enter = (kind) => { f.block = { kind, parent: f.block, end: null, fn: f.fn, away: f.away }; f.fn = null; };
  const leave = (kind) => { const b = f.block; if (b?.kind !== kind) return null; f.block = b.parent; return b; };
  let i = 0; let f = frame(null);
  const own = (start, end, c) => { claim(start, end, c); for (const x of f.subs) x.host = c; if (c && start !== c.start) c.words.push([start, end]); };
  const later = (start, end) => f.early.push([start, end, f.subs]); // a redirection before the name
  const found = (name, start, end, more = {}) => {
    const c = { name, start, end, stop: n, words: [], piped: f.piped, from: f.from, sub: f.sub, block: f.block, away: f.away, ...more };
    f.ready = false; f.cur = c; f.fn = null; out.push(c); const mine = f.subs;
    for (const [a, b, subs] of f.early) { f.subs = subs; own(a, b, c); } f.subs = mine; own(start, end, c); return c;
  };
  const word = () => { readWord(); f.subs = []; };
  const readWord = () => {
    if (f.start < 0) return;
    const { start } = f; const end = i; f.start = -1;
    const m = masked.slice(start, Math.min(end, start + MAX_COMMAND)); const raw = src.slice(start, Math.min(end, start + MAX_COMMAND));
    const redirect = f.array ? null : raw.match(/^(?:\{\w+\}|\d+)?(&?>>?[|&]?|<<<|<<-?|<>|<&?)([\s\S]*)$/); const isRedirect = redirect && !redirect[2].startsWith('(');
    if (!f.ready) {
      if ((f.cur?.name === ')' || f.cur?.closed) && !isRedirect && f.skip !== 'to') fresh(f); // after (a) of a case, and in ksh and zsh after ]], a command follows
      else { f.skip = isRedirect && redirect[2] === '' ? 'to' : ''; own(start, end, f.array ? null : f.cur); if (raw === ']]' && f.cur?.name === '[[') f.cur.closed = true; return; }
    }
    if (m === '!') return;
    if (m === '{') { const { piped, from } = f; enter('}'); fresh(f, piped, from); return; }
    if (f.skip) { if (f.skip === 'to') later(start, end); else { claim(start, end, null); if (f.skip === 'fn') f.fn = raw; } f.skip = ''; return; }
    if (isRedirect) { f.skip = redirect[2] === '' ? 'to' : ''; later(start, end); return; }
    // the name of a variable, also in quotes where the word is an argument of env or sudo
    if (/^[A-Za-z_]\w*(?:\[[^\]]*\])?\+?=/.test(m) || (f.wrapper?.assigns && /^["']?[A-Za-z_]\w*["']?=/.test(raw))) { claim(start, end, null); for (const x of f.subs) x.assigned = true; return; }
    const plain = literalWord(raw, m);
    if (f.wrapper && (plain ?? raw)[0] === '-') { // env -S holds a whole command in one word
      if (plain === '--') return;
      const text = plain ?? raw.match(/^[\w-]*/)[0];
      if (f.wrapper.splits && /^-(?:-split-string|[a-zA-Z]*S)/.test(text)) { found(null, start, end, { inside: true }); return; }
      if (f.wrapper.query && /^-\w*[vV]/.test(text)) { found('command -v', start, end); return; }
      claim(start, end, null); let takes = false;
      if (text.startsWith('--')) takes = f.wrapper.long.has(text.slice(2)) && !raw.includes('=');
      else { const at1 = [...text.slice(1)].findIndex((x) => f.wrapper.short.includes(x)); takes = at1 >= 0 && at1 === text.length - 2 && plain !== null; }
      f.skip = takes ? 'value' : ''; return;
    }
    if (f.wrapper?.first) { f.wrapper.first = false; claim(start, end, null); return; }
    const name = plain === null ? null : plain.slice(plain.lastIndexOf('/') + 1);
    if (name in BLOCKS) enter(BLOCKS[name]);
    if (name === 'nohup' || name === 'coproc') f.away = true;
    if (WRAPPERS.has(name)) { f.wrapper = { ...WRAPPERS.get(name), query: name === 'command', named: name === 'coproc', assigns: name === 'env' || name === 'sudo', splits: name === 'env', first: name === 'timeout', moves: name === 'exec' }; claim(start, end, null); return; }
    if (name === 'function') { f.skip = 'fn'; return; } // its name follows, then the body
    if (f.wrapper?.named && /^\s*[{(]/.test(masked.slice(end, end + 200))) return; // coproc NAME { ...; }
    const b = ENDS.has(name) ? leave(name) : null; const c = found(name, start, end); if (b) b.end = c; if (name === ']]') c.closed = true; // of a test with brackets in it
  };
  while (i < n) {
    const c = masked[i];
    if (OPEN.includes(c)) {
      if (f.start < 0 && c !== '\x06') f.start = i;
      const sub = c === '\x11' ? null : { opener: c === '\x06' ? 'heredoc' : /[<>]/.test(masked[i - 1] || '') ? masked[i - 1] : '$', host: null, assigned: false };
      if (sub && c !== '\x06') f.subs.push(sub);
      stack.push(f); f = frame(sub);
      if (c === '\x11') { f.ready = false; f.array = true; }
    } else if (CLOSE.includes(c)) { word(); fresh(f); if (stack.length) f = stack.pop(); } else if (c === ' ' || c === '\t' || c === '\r') word();
    else if (c === '\n') { word(); if (!f.array && !(f.piped && f.ready && !f.wrapper)) fresh(f); } else if (c === '|' && masked[i - 1] !== '>') {
      word(); const two = masked[i + 1] === '|'; if (!f.array) { const { cur } = f; fresh(f, !two, two ? null : cur); } if (two || masked[i + 1] === '&') i += 1;
    } else if (c === '(') {
      word();
      if (!f.array) {
        const def = /^\(\s*\)/.test(masked.slice(i, i + 50)); const name = f.fn ?? (f.cur && !f.cur.words.length ? f.cur.name : null);
        if (def && (f.fn || f.cur)) { i = masked.indexOf(')', i); if (f.cur) f.cur.def = true; fresh(f); f.fn = name ?? '?'; } else { const { piped, from, ready } = f; enter(')'); if (ready) fresh(f, piped, from); else fresh(f); }
      }
    } else if (c === ')') { word(); if (!f.array) { const b = leave(')'); fresh(f); if (b) b.end = found(')', i, i + 1); } } else if (c === ';' || (c === '&' && masked[i + 1] !== '>' && !/[<>]/.test(masked[i - 1] || ''))) { word(); if (!f.array) fresh(f); } else {
      // a redirection ends the word before it, except its own number and operator
      if (f.start >= 0 && (((c === '<' || c === '>') && masked[i + 1] !== '\x0e') || (c === '&' && masked[i + 1] === '>')) && !/^(?:\d+|\{\w+\})?[&<>|]*$/.test(src.slice(f.start, i).slice(0, 200))) word();
      if (f.start < 0) f.start = i;
    }
    i += 1;
  }
  while (f) { word(); fresh(f); f = stack.pop(); }
  return out.sort((a, b) => a.start - b.start);
}
const isFetch = (c) => c.name === 'curl' || c.name === 'wget';
// Same length, with each substitution as one word: "$( ... )" becomes \x01, $( ... ) becomes \x0e.
function flat(s) {
  let out = ''; let depth = 0; let as = '';
  for (const c of s) {
    if (OPEN.includes(c)) { if (!depth) as = c === '\x10' ? '\x01' : '\x0e'; depth += 1; }
    out += depth ? as : c;
    if (depth && CLOSE.includes(c)) depth -= 1;
  }
  return out;
}
const REDIRECT = /(?:(?<=^|[\s;&|()])(?:\d+|\{\w+\}))?(?:&>>?|>>|>\||<<<|<<|<>|[<>])[ \t]*&?[^\s<>]+/g;
const hasBareExpansion = (args) => /[$\x0e]/.test(flat(args).replace(REDIRECT, ' '));

// Whether a mode lets everyone write: true, false, or null when the audit cannot tell. An
// octal mode is read by its value. In a symbolic one, `write` and `sticky` are followed from
// clause to clause; + and = without u, g, o or a depend on the umask, so a w there is not known.
const broadBits = (v) => (v & 0o2) !== 0 && (v & 0o1000) === 0;
function broadMode(mode) {
  if (mode === null) return null;
  const octal = mode.match(/^[=+]?0*([0-7]{1,4})$/);
  if (octal) return broadBits(parseInt(octal[1], 8));
  let write = false; let sticky = false;
  for (const p of mode.split(',')) {
    const m = p.match(/^([ugoa]*)((?:[-+=](?:[rwxXst]*|[ugo]))+)$/); if (!m) return null;
    const [, who, ops] = m; const others = who === '' || /[oa]/.test(who);
    const sure = who === '' || /a/.test(who); // systems differ on o+t, go+t and u+t
    for (const [, op, what] of ops.matchAll(/([-+=])([a-zA-Z]*)/g)) {
      const t = what.includes('t');
      if (t || op === '=') sticky = !sure ? (t || sticky ? null : false) : t && op !== '-';
      if (!others) continue;
      if (/[ugo]/.test(what)) { if (op !== '-' || write) write = null; } else if (what.includes('w')) {
        if (op === '-') write = who === '' && write !== false ? null : false; else if (who !== '') write = true; else if (write !== true) write = null;
      } else if (op === '=' && (who !== '' || write !== false)) write = who === '' ? null : false;
    }
  }
  return write === false || sticky === true ? false : write === null || sticky === null ? null : true;
}
const MODE_OPTION = /^(?:-[RcfvhHLP]+|--(?:recursive|verbose|changes|silent|quiet|preserve-root|no-preserve-root|dereference|no-dereference)?)$/;
function modeOf(words) { // the mode among the arguments, null when it is not certain which one it is
  if (words.some((w) => w && /^--(?!$)/.test(w) && !MODE_OPTION.test(w))) return null;
  return words.find((w) => w === null || !MODE_OPTION.test(w)) ?? null;
}

// ---- arguments that name a file, and the options and programs that are known

// a name that can stand for what is typed or piped, an option, or nothing
const isSpecial = (t) => { const p = path.posix.normalize(t).replace(/^\/+/, '/'); return t === '' || /^[-+]/.test(t) || /^(?:\/|(?:\.\.\/)+)(?:dev|proc)(?:\/|$)/.test(p) || /(?:^|\/)(?:stdin|fd\/\d+)$/.test(p); };
const GLOB = /[*?[{]/;
const known = (short, valued, long, longValued) => ({ short: new Set(short), valued: new Set(valued), long: new Set(long.split(' ')), longValued: new Set(longValued.split(' ')) });
// options of a download: those that change nothing about where it goes. Any other is not known.
const DOWNLOADS = {
  curl: known('#012346afgGiIjklLMnNpqRsSvVZ', 'AbCdeEFHmPQrtTuUwxXyYz',
    'silent show-error fail fail-with-body fail-early location location-trusted insecure compressed head include get globoff ipv4 ipv6 http1.0 http1.1 http2 http2-prior-knowledge http3 tlsv1 tlsv1.0 tlsv1.1 tlsv1.2 tlsv1.3 ssl ssl-reqd no-buffer progress-bar no-progress-meter verbose version parallel retry-connrefused retry-all-errors post301 post302 post303 raw netrc netrc-optional junk-session-cookies no-keepalive tcp-nodelay anyauth basic digest ntlm negotiate path-as-is disable',
    'header user-agent user data data-raw data-binary data-urlencode data-ascii json form form-string request url url-query referer cookie max-time connect-timeout retry retry-delay retry-max-time proto proto-default proto-redir proxy proxy-user noproxy cacert capath cert cert-type key key-type pass write-out range resolve connect-to max-redirs max-filesize limit-rate speed-limit speed-time interface unix-socket ciphers tls-max pinnedpubkey upload-file oauth2-bearer aws-sigv4 expect100-timeout keepalive-time continue-at'),
  wget: known('qScdNvV46', 'tTUQwl',
    'quiet verbose no-verbose spider no-check-certificate continue no-cache no-cookies https-only inet4-only inet6-only server-response show-progress content-on-error no-hsts no-config no-proxy version help retry-connrefused',
    'timeout connect-timeout read-timeout dns-timeout tries wait waitretry user-agent header post-data method body-data user password referer progress max-redirect ca-certificate secure-protocol compression limit-rate retry-on-http-error prefer-family'),
};
const WRITES = { curl: { o: 1, D: 1, c: 1, output: 1, 'dump-header': 1, 'cookie-jar': 1 }, wget: { O: 1, 'output-document': 1 } };
// a sed script that only prints, deletes and replaces text
function plainSed(t) {
  let k = 0; const skip = (re) => { const m = t.slice(k).match(re)?.[0] ?? ''; k += m.length; return m; };
  const segment = (d) => { const from = k; while (k < t.length && t[k] !== d) { if (t[k] === '\n') return false; k += t[k] === '\\' ? 2 : 1; } if (k >= t.length) return false; const body = t.slice(from, k); k += 1; return !/(?:^|[^\\])\[[^\]]*$/.test(body); };
  while (k < t.length) {
    if (skip(/^[\s;{}]*/) && k >= t.length) break;
    for (let n = 0; n < 2; n += 1) { if (t[k] === '/') { k += 1; if (!segment('/')) return false; skip(/^I?/); } else skip(/^(?:\d+|\$)?/); if (n === 0 && !skip(/^\s*,\s*/)) break; }
    skip(/^\s*!?\s*/); const c = t[k]; k += 1;
    if (c === 's' || c === 'y') { const d = t[k]; k += 1; if (!d || /[\s\\\w]/.test(d) || !segment(d) || !segment(d)) return false; if (c === 's') skip(/^[gpI\d]*/); } else if (!c || !'pdqDPNnhHgGx='.includes(c)) return false; else if (c === 'q') skip(/^\d*/);
    if (!/^\s*(?:$|[;}\n])/.test(t.slice(k, k + 200))) return false;
  }
  return true;
}
// Whether a filter only reads and prints. words: its arguments as text, HOLE for a value.
function onlyFilters(name, words) {
  if (name === 'awk' || name === 'sed') {
    let program = false; const quiet = (t) => t !== undefined && !t.includes(HOLE) && (name === 'sed' ? plainSed(t) : !/system|getline|close|@|[|>]/.test(t.replace(/\|\||>=/g, ' ')));
    for (let k = 0; k < words.length; k += 1) {
      const t = words[k];
      if (name === 'sed' && /^(?:-[nErus]*e|--expression)$/.test(t)) { k += 1; if (!quiet(words[k])) return false; program = true; } else if (name === 'sed' && /^-[nErus]+$/.test(t)) continue;
      else if (name === 'awk' && /^-[Fv]$/.test(t)) k += 1; else if (name === 'awk' && /^-[Fv]./.test(t)) continue;
      else if (/^-./.test(t) || (t[0] === HOLE && !program)) return false; else if (!program) { if (!quiet(t)) return false; program = true; }
    }
    return program;
  }
  if (name === 'sort' || name === 'base64') return words.every((t) => !new RegExp(`^(?:-[^-]*[o${HOLE}]|--(?!(?:decode|unique|reverse|numeric-sort|version-sort|ignore-case|zero-terminated)$)|${HOLE})`).test(t));
  if (name === 'uniq') return words.every((t) => t[0] !== HOLE) && words.filter((t) => !/^-./.test(t)).length < 2;
  return true; // the others write no file and run nothing, whatever their options
}

const RISKY = {
  'shell-pipe-to-shell': ['high', T`a download by curl or wget is run by a shell without being checked first`],
  'shell-eval': ['medium', T`eval runs text that contains an expansion; if any of it comes from outside, it runs as code`],
  'shell-rm-unquoted': ['medium', T`rm gets an unquoted expansion; a space, a glob character or an empty value changes what is deleted`],
  'shell-chmod-broad': ['medium', T`the mode lets every user of the machine write the file`],
  'node-eval': ['medium', T`eval or new Function runs text that is not one plain string`],
  'node-pipe-to-shell': ['high', T`a shell command run from Node pipes a download into a shell`],
  'node-rm-interpolated': ['medium', T`a shell command run from Node gives rm an interpolated value`],
  'node-chmod-broad': ['medium', T`the mode lets every user of the machine write the file`],
};

// A word with the shape of a secret does not enter the form an id is made from.
const shapeOf = (t) => t.replace(/\s+/g, ' ').trim().replace(/[^\s;&|()<>]+/g, (w) => (secretLike(w) ? '?' : w));
export function lineFinder(src) {
  const starts = [0];
  for (let i = src.indexOf('\n'); i !== -1; i = src.indexOf('\n', i + 1)) starts.push(i + 1);
  return (pos) => { let lo = 0; let hi = starts.length; while (hi - lo > 1) { const m = (lo + hi) >> 1; if (starts[m] <= pos) lo = m; else hi = m; } return lo + 1; };
}

const clean = (s) => s.replace(/[\x01-\x08\x0b\x0c\x0e-\x1f\x7f\ue000]/g, '?'); // the marks are not in the text
// The rule words, also with a quote or a backslash between the letters.
const WORD = new RegExp(`(?:(?<![\\w$]|\\$\\{)|(?<=\\$[\\d$]))(?:${['rm', 'eval', 'chmod', 'curl', 'wget', 'sh', 'bash', 'dash', 'zsh', 'ksh'].map((w) => [...w].join('(?:\\$?["\']|\\\\\\n|\\\\)*')).join('|')})(?![\\w.=/-])`, 'g');
const FETCH = /curl|wget/;
// env, which can hold a command in one word, source, which can read something that is no file, and a word put together from codes or a list
const READS = /\benv\b|(?<![\w./-])(?:source|\.)["']?[ \t\\]|\$'[^'\n]*\\|\{[^\s{}]*,/;
// The closed lists: programs whose use of a text is understood.
const COMPARES = new Set([':', 'true', 'false', '[', '[[', 'test', 'grep', 'egrep', 'fgrep']); // it goes nowhere
const PRINTS = new Set(['echo', 'printf', 'type', 'which', 'hash', 'command -v']); // it goes to the output
const FILTERS = new Set(['cat', 'grep', 'egrep', 'fgrep', 'sed', 'awk', 'jq', 'head', 'tail', 'tr', 'cut', 'sort', 'uniq', 'wc', 'tee', 'gzip', 'gunzip', 'zcat', 'base64', 'od', 'cmp', 'diff', 'shasum', 'sha256sum', 'md5sum']); // from input to output
const KEEPS = new Set(['local', 'export', 'declare', 'typeset', 'readonly', 'for', 'alias', 'set']); // in a variable
const TAKES_ALL = new Set(['trap', 'find']); // it runs the text with nothing added
// tools with a command of their own called rm: options, each with at most one value, after = or a blank, then the
// kind of thing where the tool has one, then rm
const OPTION = '(?:[ \\t]+(?!-c\\b|--(?:[ \\t]|$)|--call\\b|--exec)-[\\w./:-]+(?:=[\\w./=:-]*|[ \\t]+(?!-|(?:run|exec|x|dlx|foreach|unshare)\\b)[\\w./=:-]+)?)*?';
const ownRm = (kinds) => new RegExp(`^${OPTION}(?:[ \\t]+(?:${kinds})${OPTION})?[ \\t]+$`);
const DOCKER = ownRm('container|image|volume|network|compose|buildx|builder|config|context|secret|service|stack|node|plugin|manifest'); const PLAIN_RM = ownRm('remote|cache');
const OWN_RM = new Map([['git', PLAIN_RM], ['npm', PLAIN_RM], ['pnpm', PLAIN_RM], ['yarn', PLAIN_RM], ['svn', PLAIN_RM], ['hg', PLAIN_RM], ['docker', DOCKER], ['podman', DOCKER], ['aws', ownRm('s3')]]);
const WORST = ['nowhere', 'terminal', 'variable', 'file', 'unknown'];

// → { hits: [{ rule, at, shape }], whole, lost: [index] }. Each rule word of the text is
// judged in a form of the closed lists, or its place is in `lost`. `node`: the text of a
// command that Node runs.
function readShell(src, { node = false, level = 0, work = { left: MAX_WORK } } = {}) {
  const hits = []; const lost = []; const spots = [...src.matchAll(WORD)].map((m) => ({ at: m.index, end: m.index + m[0].length, word: m[0].replace(/["'\\\n$]/g, ''), owner: undefined, from: -1, to: -1 }));
  work.left -= src.length;
  const mask = maskShell(src); let whole = mask.balanced; const { comment, heredocs, kept } = mask;
  if (!spots.length && src.search(READS) < 0) return { hits, whole, lost };
  if (level > 4 || work.left <= 0) return { hits, whole: false, lost: spots.map((s) => s.at) };
  const masked = src.includes(HOLE) ? [...mask.masked].map((c, i) => (src[i] === HOLE && c !== ' ' ? '$' : c)).join('') : mask.masked;
  const next = spots.map((_, i) => i); next.push(spots.length);
  const free = (i) => { let r = i; while (next[r] !== r) r = next[r]; for (let k = i; next[k] !== r && k !== r;) { const t = next[k]; next[k] = r; k = t; } return r; };
  const firstFrom = (p) => { let lo = 0; let hi = spots.length; while (lo < hi) { const m = (lo + hi) >> 1; if (spots[m].at < p) lo = m + 1; else hi = m; } return lo; };
  const hereAt = new Map(heredocs.map((h) => [h.at, h]));
  const claim = (start, end, c) => {
    for (let i = free(firstFrom(start)); i < spots.length && spots[i].at < end; i = free(i)) { Object.assign(spots[i], { owner: c, from: start, to: end }); next[i] = i + 1; }
    if (hereAt.size) for (const at1 of [start, start + 1, start + 2]) if (at1 < end && hereAt.has(at1)) hereAt.get(at1).owner = c;
  };
  const moved = []; const cmds = commandsOf(masked, src, claim, moved); const report = (rule, c, text) => hits.push({ rule, at: c.start, shape: shapeOf(text) });
  const textAfter = (c) => { const len = c.stop - c.end; work.left -= Math.min(len, MAX_COMMAND); if (len > MAX_COMMAND) whole = false; return masked.slice(c.end, Math.min(c.stop, c.end + MAX_COMMAND)); };
  const readers = new Map(); for (const c of cmds) if (c.piped && c.from && !readers.has(c.from)) readers.set(c.from, c);
  const calls = new Map(); for (const c of cmds) if (c.name !== null && !c.def) { if (!calls.has(c.name)) calls.set(c.name, []); calls.get(c.name).push(c); }

  // the arguments and redirections of a command
  const parts = new Map();
  const partsOf = (c) => {
    if (parts.has(c)) return parts.get(c);
    const p = { args: [], out: null, err: false, input: null, long: false }; parts.set(c, p); let to = null; let size = 0;
    for (const [a, b] of c.words) {
      size += b - a; if (size > MAX_COMMAND) { p.long = true; break; }
      const raw = src.slice(a, b); const w = { a, b, raw, lit: literalWord(raw, masked.slice(a, b)) };
      const r = to ? null : raw.match(/^(\{\w+\}|\d+)?(&?>>?[|&]?|<<<|<<-?|<>|<&?)([\s\S]*)$/);
      if (r && !r[3].startsWith('(')) { to = { fd: r[1], op: r[2] }; if (r[3] === '') continue; w.lit = w.lit === null ? null : w.lit.slice(raw.length - r[3].length); w.a = b - r[3].length; w.raw = r[3]; }
      if (!to) { p.args.push(w); continue; }
      if (to.op.includes('<')) { if (to.fd === undefined || to.fd === '0') p.input = { op: to.op, w }; } else if (to.fd === '2') p.err = w.lit !== '/dev/null'; else if (to.fd === undefined || to.fd === '1') {
        const t = w.lit; const same = to.op.endsWith('&') || t?.startsWith('&') ? t?.replace('&', '') : null;
        if (t === '/dev/null' || same === '-') p.out = 'nowhere'; else if (same === '2' || t === '/dev/stderr') p.out = 'stderr'; else if (t === '/dev/tty') p.out = 'terminal';
        else if (same !== '1' && t !== '/dev/stdout') p.out = (same !== null && same !== undefined && /^\d+$/.test(same)) || masked[w.a + 1] === '\x0e' ? 'unknown' : 'file';
      }
      to = null;
    }
    work.left -= Math.min(size, MAX_COMMAND); return p;
  };
  // `exec > f` gives the output of the whole script to something else
  const outside = { 1: 'terminal', 2: 'terminal' };
  for (const [a, b] of moved) { const m = src.slice(a, b).match(/^(\{\w+\}|\d+)?(&?>)/) || (/^[<>]/.test(src[a]) || /\d/.test(src[a]) ? null : ['']); if (!m) continue; if (!m[2] || m[2] === '&>' || m[1] === undefined || m[1] === '1') outside[1] = 'unknown'; if (!m[2] || m[2] === '&>' || m[1] === '2') outside[2] = 'unknown'; }
  // where the error output of a command goes: the terminal, unless something around it moves it
  const errs = new Map();
  const errOfFunction = (fn, depth) => { // one answer for each name, as below
    const key = `body of ${fn}`; if (errs.has(key)) return errs.get(key);
    errs.set(key, 'unknown'); const uses = calls.get(fn) || [];
    if (uses.length && depth < 20 && uses.every((u) => errOf(u, depth + 1) === 'terminal')) errs.set(key, 'terminal');
    return errs.get(key);
  };
  const errOf = (first, depth = 0) => {
    const way = []; let v = outside[2]; let c = first;
    while (c) {
      if (errs.has(c)) { v = errs.get(c); break; }
      errs.set(c, 'unknown'); way.push(c); const p = partsOf(c);
      if (p.err || p.long || c.away || (c.block?.fn && c.block.end && partsOf(c.block.end).err) || /^\|&/.test(masked.slice(c.stop, c.stop + 2))) { v = 'unknown'; break; }
      if (c.block && c.block.fn !== null) { v = errOfFunction(c.block.fn, depth); break; }
      if (c.block && !c.block.end) { v = 'unknown'; break; }
      if (c.block) c = c.block.end; else if (c.sub) { c = c.sub.host; if (!c) v = 'unknown'; } else break;
    }
    for (const x of way) errs.set(x, v);
    return v;
  };
  // where the output of a command goes, one of WORST; each step is walked once
  const flows = new Map();
  const setsVariable = (c) => { const w = partsOf(c).args[0]; return Boolean(w) && (isBare(w) || new RegExp(`^-(?:v|.*${HOLE})`).test(textOfWord(w))); }; // printf -v
  const stepOf = (c) => { // [the worst on the way, the command that gets it, or null]
    const p = partsOf(c); if (p.long || (FILTERS.has(c.name) && !onlyFilters(c.name, p.args.map(textOfWord)))) return ['unknown', null];
    const out = p.out === 'stderr' ? errOf(c) : p.out;
    if (c.name === 'tee' && p.args.some((w) => w.lit === '/dev/stderr') && errOf(c) !== 'terminal') return ['unknown', null];
    const files = c.name === 'tee' && p.args.some((w) => w.lit === null || !/^(?:-.*|\/dev\/(?:null|stderr))$/.test(w.lit)) ? (p.args.some((w) => masked[w.a + 1] === '\x0e') ? 'unknown' : 'file') : 'nowhere';
    if (out) return [WORST[Math.max(WORST.indexOf(out), WORST.indexOf(files))], null];
    const r = readers.get(c); if (r) return FILTERS.has(r.name) ? [files, r] : ['unknown', null];
    if (c.away || kept[c.start]) return ['variable', null];
    if (c.block) { // a redirection after the body of a function counts in each call
      if (!c.block.end || c.block.away) return ['unknown', null]; if (c.block.fn === null) return [files, c.block.end];
      const { out: all } = partsOf(c.block.end); return all ? [all === 'nowhere' ? all : 'unknown', null] : [files, c.block];
    }
    if (!c.sub) return [files === 'nowhere' ? outside[1] : files, null];
    const { opener, host: h, assigned } = c.sub;
    if (opener === '$' && assigned) return ['variable', null];
    if (!h || h.name === null || (opener !== '$' && opener !== '<') || (h.start <= c.start && c.start < h.end)) return ['unknown', null];
    if (opener === '$' && KEEPS.has(h.name)) return ['variable', null];
    if (h.name === 'printf' && setsVariable(h)) return ['variable', null];
    if (COMPARES.has(h.name) && partsOf(h).args.some((w) => w.lit === '-v' || (h.name === '[[' && /^-(?:eq|ne|lt|le|gt|ge)$/.test(w.lit || '')))) return h.name === 'grep' ? ['nowhere', null] : ['unknown', null]; // calculated with
    if (COMPARES.has(h.name) || (opener === '$' && h.name === 'case')) return ['nowhere', null];
    return FILTERS.has(h.name) || (opener === '$' && PRINTS.has(h.name)) ? [files, h] : ['unknown', null];
  };
  const flowOf = (first, depth = 0) => {
    const way = []; let v = 0; let c = first;
    for (;;) {
      if (c.kind) c = `body of ${c.fn}`; // one answer for each name
      if (flows.has(c)) { v = flows.get(c); break; }
      flows.set(c, 4); // a circle is unknown
      if (typeof c === 'string') { // what the calls of the function do with the output
        const uses = calls.get(c.slice(8)) || []; v = uses.length && depth < 20 ? uses.reduce((m, u) => Math.max(m, flowOf(u, depth + 1)), -Infinity) : 4; flows.set(c, v); break;
      }
      const [worst, to] = stepOf(c); way.push([c, WORST.indexOf(worst)]); if (!to) { v = 0; break; } c = to;
    }
    for (const [x, own] of way.reverse()) { v = Math.max(v, own); flows.set(x, v); }
    return v;
  };
  const upTo = (c, worst) => flowOf(c) <= WORST.indexOf(worst);

  // whether a text is harmless when it is run by c, or later, when c is null; what a download
  // in it prints goes where the output of c goes
  const quietScript = (text, c) => {
    if (text.search(FETCH) >= 0 && !(c && upTo(c, 'terminal'))) return false;
    const r = readShell(text, { level: level + 1, work }); return r.whole && !r.hits.length && !r.lost.length;
  };
  // the text of a word, with HOLE for each expansion in it
  const cooked = (a, b) => {
    let t = ''; let depth = 0;
    for (let k = a; k < b; k += 1) {
      const m = masked[k]; const c = src[k];
      if (OPEN.includes(m)) { if (!depth) t += HOLE; depth += 1; continue; }
      if (CLOSE.includes(m)) { depth -= 1; continue; }
      if (depth) continue;
      if (m === '\x03') { if (!t.endsWith(HOLE)) t += HOLE; continue; }
      if (m === '\x02' || m === '$') { t += HOLE; k += (src.slice(k, k + 200).match(/^\$(?:[A-Za-z_]\w*|[\d@*#?$!-])/)?.[0].length ?? 1) - 1; continue; }
      t += c;
    }
    return literalWord(t, '') ?? t;
  };
  const textOfWord = (w) => w.lit ?? (/\$'/.test(w.raw) ? HOLE : cooked(w.a, w.b));
  const isList = (w) => w.lit === null && /\$\{?[@*]|\[[@*]\]/.test(w.raw); // "$@": any number of arguments
  const isBare = (w) => masked[w.a] === '$' || masked[w.a] === '\x05' || OPEN.includes(masked[w.a]);
  // Whether a word is the name of a file: a path in the text, or a value in quotes, which is not followed.
  const namesFile = (w) => {
    if (/\$'/.test(w.raw) || GLOB.test(masked.slice(w.a, w.b).replace(/\$[*?]/g, '')) || /[<>]/.test(w.raw[0])) return false;
    if (w.lit !== null) return !isSpecial(w.lit);
    if (w.raw.includes('${') && /[-=+]["']?[-+]|\/(?:dev|proc)\b|stdin|\/fd\//.test(w.raw)) return false; // the value for an empty one
    return !isSpecial(cooked(w.a, w.b).replaceAll(HOLE, 'x'));
  };
  // Whether the text of a word is harmless when a shell gets it, with the words after it.
  const asScript = (c, a, b) => {
    let t = cooked(a, b).replace(/^(?:[A-Za-z_]\w*(?:\[[^\]]*\])?\+?|-[\w-]*)=/, ''); const list = c ? c.words : []; let lo = 0; let hi = list.length;
    while (lo < hi) { const m = (lo + hi) >> 1; if (list[m][0] < b) lo = m + 1; else hi = m; }
    for (; lo < list.length && t.length <= MAX_TEXT; lo += 1) { const [x, y] = list[lo]; t += ` ${y - x > MAX_TEXT ? HOLE : literalWord(src.slice(x, y), masked.slice(x, y)) ?? HOLE}`; }
    if (!c || !TAKES_ALL.has(c.name)) t += ` ${HOLE}`; // a value, or another program, can add any arguments
    work.left -= t.length; return t.length <= MAX_TEXT && quietScript(t, c && !KEEPS.has(c.name) ? c : null);
  };

  // a | b) of a case
  const patterns = new Set();
  for (let k = cmds.length - 1; k >= 0; k -= 1) { const c = cmds[k]; if (c.block?.kind === 'esac' && !c.words.length && (masked[c.stop] === ')' || (masked[c.stop] === '|' && patterns.has(readers.get(c))))) patterns.add(c); }

  // ---- downloads that a shell gets
  const given = new Set(); const toShell = new Map(); // command → the shell that its pipe ends in
  const hasC = (c) => partsOf(c).args.some((w) => /^-\w*c$/.test(w.lit || ''));
  for (let k = cmds.length - 1; k >= 0; k -= 1) { const r = readers.get(cmds[k]); toShell.set(cmds[k], r ? (SHELLS.has(r.name) ? r : toShell.get(r)) : null); }
  const byShell = new Map();
  for (const c of cmds) {
    if (!isFetch(c) || work.left <= 0) continue;
    if (patterns.has(c)) continue;
    const piped = toShell.get(c); const h = c.sub?.host;
    if (piped) { given.add(c); if (!byShell.has(piped)) { byShell.set(piped, c); report('shell-pipe-to-shell', c, masked.slice(c.start, Math.min(piped.stop, c.start + MAX_COMMAND))); } } else if (h && SHELLS.has(h.name) && c.start >= h.end && (c.sub.opener === '<' || (c.sub.opener === '$' && hasC(h)))) { given.add(c); if (!byShell.has(h)) { byShell.set(h, h); report('shell-pipe-to-shell', h, masked.slice(h.start, h.end) + textAfter(h)); } }
  }

  // ---- each command whose name is a rule word
  // A download whose options are all known and that writes no file; what happens to a file later is not followed.
  const printsOnly = (c) => {
    const p = partsOf(c); if (p.long) return false; const o = DOWNLOADS[c.name]; const w = WRITES[c.name]; let seen = c.name === 'curl'; // wget writes a file unless it is told not to
    const shown = (t) => t === '-' || t === '/dev/null' || t === '/dev/stdout';
    for (let k = 0; k < p.args.length; k += 1) {
      const x = p.args[k]; const t = textOfWord(x); if (isBare(x) || isList(x) || masked[x.a] === '{' || /^\$'/.test(x.raw)) return false;
      if (!/^-./.test(t)) continue;
      let name; let value = null; // of an option that takes one, in the same word or the next
      if (t.startsWith('--')) { const m = t.match(/^--([^=]*)(?:=([\s\S]*))?$/); name = m[1]; if (o.long.has(name) || name === '') continue; if (!o.longValued.has(name) && !Object.hasOwn(w, name)) return false; value = m[2] ?? null; } else {
        let i = 1; while (i < t.length && o.short.has(t[i])) i += 1;
        if (i === t.length) continue;
        name = t[i]; if (!o.valued.has(name) && !Object.hasOwn(w, name)) return false; value = t.slice(i + 1) || null;
      }
      if (value === null) { k += 1; if (!p.args[k] || (isBare(p.args[k]) && Object.hasOwn(w, name))) return false; value = textOfWord(p.args[k]); }
      if (Object.hasOwn(w, name)) { if (!shown(value)) return false; seen = true; }
      if ((name === 'w' && c.name === 'curl') || name === 'write-out') { if (/^@|output\{/.test(value)) return false; }
    }
    return seen;
  };
  const shellIsKnown = (c) => { // it runs a file, or a text that is read here
    const p = partsOf(c); if (p.long) return false;
    for (let k = 0; k < p.args.length; k += 1) {
      const w = p.args[k]; const { lit } = w;
      if (lit === null) return !isBare(w) && !isList(w) && !w.raw.includes(HOLE) && namesFile(w);
      if (/^-[abefhiklmnprtuvxBCEHPT]*c$/.test(lit)) { const x = p.args[k + 1]; return Boolean(x) && x.lit !== null && !/^[-+]/.test(x.lit) && !p.args.slice(k + 2).some((y) => /^[./]/.test(y.lit || '') && isSpecial(y.lit)) && quietScript(x.lit, c); }
      if (lit === '--version' || lit === '--help') return true;
      if (/^[-+][abefhkmnprtuvxlBCEHPT]*[oO]$/.test(lit)) { k += 1; if (!p.args[k] || isBare(p.args[k])) return false; continue; }
      if (/^(?:[-+][abefhkmnprtuvxlBCEHPT]+|--(?:norc|noprofile|posix|login|))$/.test(lit)) continue;
      return namesFile(w);
    }
    return p.input !== null && (p.input.op === '<' || p.input.op === '<>') && p.input.w.lit !== null && namesFile(p.input.w);
  };
  for (const c of cmds) {
    if (work.left <= 0) break; // the file is named as not read to the end
    if (patterns.has(c)) continue;
    if (c.inside || c.end - c.start > MAX_COMMAND || /\$'[^']*\\/.test(src.slice(c.start, c.end)) || /\{[^\s{]*,/.test(masked.slice(c.start, c.end))) { lost.push(c.start); continue; } // a name in codes, or in a list
    if (c.name === null) continue;
    if (c.def) continue;
    if (c.name === 'source' || c.name === '.') { const w = partsOf(c).args[0]; if (w && (isBare(w) || !namesFile(w))) lost.push(c.start); continue; }
    if (SHELLS.has(c.name)) { if (!byShell.has(c) && !shellIsKnown(c)) lost.push(c.start); continue; }
    if (isFetch(c)) { if (!given.has(c) && !(upTo(c, 'terminal') && printsOnly(c))) lost.push(c.start); continue; }
    if (!['eval', 'rm', 'chmod'].includes(c.name)) continue;
    const text = textAfter(c); const value = src.slice(c.end, c.end + text.length).includes(HOLE);
    if (c.name === 'eval') { if (/[$\x02\x0e\x10]/.test(text)) { if (node || value) lost.push(c.start); else report('shell-eval', c, text); } else if (c.words.length && (partsOf(c).args.some((w) => w.lit === null) || !quietScript(partsOf(c).args.map((w) => w.lit).join(' '), c))) lost.push(c.start); }
    if (c.name === 'rm') {
      const rmArgs = text; if (/\x05/.test(flat(rmArgs))) lost.push(c.start); // a number, not split like other text
      if (node && value) report('node-rm-interpolated', c, rmArgs);
      else if (node || value) { if (hasBareExpansion(rmArgs)) lost.push(c.start); } else { if (hasBareExpansion(rmArgs)) report('shell-rm-unquoted', c, rmArgs); }
    }
    if (c.name === 'chmod') {
      const mode = modeOf(partsOf(c).args.map((w) => w.lit)); const broad = broadMode(mode);
      if (broad === null) lost.push(c.start); else if (broad) report('shell-chmod-broad', c, `${mode} ${text}`);
    }
  }

  // ---- each rule word that is not the name of a command
  const judged = new Map(); // start of a word → whether it is quiet
  const once = (key, f) => { if (!judged.has(key)) judged.set(key, f()); return judged.get(key); };
  const hereOf = (p) => { let lo = 0; let hi = heredocs.length; while (lo < hi) { const m = (lo + hi) >> 1; if (heredocs[m].from <= p) lo = m + 1; else hi = m; } let h = heredocs[lo - 1]; while (h && p >= h.end) h = h.outer; return h || null; };
  let nest = null; // how many substitutions stand around each character
  const depthAt = (p) => { if (!nest) { nest = new Uint32Array(masked.length + 1); let d = 0; for (let k = 0; k < masked.length; k += 1) { if (CLOSE.includes(masked[k])) d -= 1; nest[k] = d; if (OPEN.includes(masked[k])) d += 1; } } return nest[p]; };
  for (const s of spots) {
    if (work.left <= 0) break;
    const { at: p, word, owner: c, from, to } = s;
    if (comment[p]) continue;
    if (src[p - 1] === '.' || (src[p - 1] === '-' && !/\$\{[^{}\s]*$/.test(src.slice(Math.max(0, p - 100), p)))) continue; // a part of a longer word or an option
    if (c && p >= c.start && p < c.end && c.name !== null && !c.inside) {
      if (c.name === word || patterns.has(c)) continue; // judged above, or a pattern
      if (!c.name.includes(' ') && !/["']/.test(src.slice(c.start, c.end)) && !/[*?{,=!]/.test(masked.slice(c.start, c.end))) continue; // another name
    }
    const h = masked[p] === ' ' ? hereOf(p) : null;
    if (h) { // the text of a heredoc
      if (!once(h.from, () => {
        const o = h.owner; if (o && FILTERS.has(o.name) && o.name !== 'sed' && o.name !== 'awk' && upTo(o, 'terminal')) return true;
        const t = h.literal ? src.slice(h.from, h.end) : cooked(h.from, h.end); return quietScript(t, o);
      })) lost.push(p);
      continue;
    }
    if (c === undefined || kept[p]) { lost.push(p); continue; }
    if (c && COMPARES.has(c.name)) continue;
    if (c && c.name === 'case' && c.words.length > 2 && from >= c.words[2][0] && src.slice(...c.words[1]) === 'in') continue; // a pattern
    if (c && SHELLS.has(c.name)) { const { args } = partsOf(c); const k = args.findIndex((w) => /^-[a-zA-Z]*c$/.test(w.lit || '')); if (k >= 0 && ((args[k + 2]?.a === from && args[k + 2].lit === word) || (args[k + 1]?.a === from && once(-1 - c.start, () => shellIsKnown(c))))) continue; } // the name a script gets, or the script, judged above
    if (c && PRINTS.has(c.name) && upTo(c, 'terminal') && !(c.name === 'printf' && setsVariable(c))) continue;
    if (c && word === 'rm' && masked.startsWith(word, p) && p - c.end < 200 && OWN_RM.get(c.name)?.test(src.slice(c.end, p))) continue;
    if (masked[p] === '\x03' || depthAt(p) !== depthAt(from) || !once(from, () => to - from <= MAX_COMMAND && asScript(c, from, to))) lost.push(p);
  }
  if (work.left <= 0) whole = false;
  return { hits, whole, lost };
}

// → { hits: [{ rule, line, shape }], whole, unknown: [line] }; shape is a digestable form
// without quoted text, whole is false when a part of the file was not read, unknown are
// the lines where a rule's words stand in a form that is not judged.
export function scanShell(text0) {
  const src = clean(text0); const lineAt = lineFinder(src);
  const { hits, whole, lost } = readShell(src);
  return { hits: hits.map(({ rule, at: p, shape }) => ({ rule, line: lineAt(p), shape })), whole, unknown: linesOf(lost, lineAt) };
}
const linesOf = (list, lineAt) => [...new Set(list.map(lineAt))].sort((a, b) => a - b);

// ------------------------------------------------------------------ risky patterns: Node

// What a word before a slash says: after these a regular expression starts, after a value a
// division. The words that can be a name or a keyword say nothing.
const BEFORE_REGEX = new Set(['return', 'typeof', 'case', 'in', 'delete', 'void', 'throw', 'new', 'else', 'do', 'instanceof', 'extends']);
const EITHER = new Set(['of', 'await', 'yield', 'let', 'static', 'async', 'get', 'set', 'default']);
const TOKEN = /(?:[\p{ID_Start}$_]|\\u)(?:[\p{ID_Continue}$\u200c\u200d]|\\u(?:\{[\da-fA-F]+\})?|(?<=\\u)\{[\da-fA-F]+\})*|0[xXoObB][\da-fA-F_]+n?|(?:\d[\d_]*(?:\.(?:\d[\d_]*)?)?|\.\d[\d_]*)(?:[eE][+-]?\d[\d_]*)?n?/uy;
// Same-length copy of a script: comments are blanks, the text of strings, templates and
// regular expressions is \x01, and the code in ${ } stays. `strings`: start → { end, parts },
// parts: the texts, with null for each ${ }. `pair`: the index of the bracket that belongs to
// one. whole is false when a string, a comment or a bracket stays open. `unsure`: each slash
// that can be a division or the start of a regular expression; it is read as a division.
function readJs(src) {
  const out = src.split(''); const n = src.length; const strings = new Map(); const pair = new Map(); const stack = [];
  let whole = true; let i = 0; const unsure = [];
  let after = 'regex'; // what a slash is here: 'regex', 'division' or 'unsure'
  let words = ['', '']; // the last two tokens, while they are words
  const is = (what) => { after = what; words = ['', '']; };
  const blank = (to, c) => { for (; i < to && i < n; i += 1) if (src[i] !== '\n' || c !== ' ') out[i] = src[i] === '\n' ? '\x04' : c; };
  const cooked = (s) => s.replace(/\\(\r?\n|x[\da-fA-F]{2}|u[\da-fA-F]{4}|u\{[\da-fA-F]+\}|[\s\S])/g, (_, x) => (/^\r?\n$/.test(x) ? '' : x === 'n' ? '\n' : x === 't' ? '\t' : x.length > 1 ? String.fromCodePoint(Math.min(parseInt(x.replace(/[^\da-fA-F]/g, ''), 16) || 0, 0x10ffff)) : x));
  const template = (s) => { // i after the opening ` or after the } of ${ }
    const from = i;
    while (i < n && src[i] !== '`' && !(src[i] === '$' && src[i + 1] === '{')) i += src[i] === '\\' ? 2 : 1;
    const to = Math.min(i, n); s.parts.push(cooked(src.slice(from, to))); i = from; blank(to, '\x01');
    if (i >= n) { whole = false; return; }
    if (src[i] === '`') { is('division'); i += 1; s.end = i; return; }
    out[i] = '\x01'; s.parts.push(null); stack.push({ at: i + 1, c: '{', s }); is('regex'); i += 2;
  };
  // JavaScript ends a line, and with it a comment, at these four characters
  const endOfLine = (from) => { const re = /[\n\r\u2028\u2029]/g; re.lastIndex = from; return re.exec(src)?.index ?? n; };
  if (src.startsWith('#!')) blank(endOfLine(0), ' ');
  while (i < n) {
    const c = src[i];
    if (/\s/.test(c)) { i += 1; continue; }
    if (c === '/' && src[i + 1] === '/') { blank(endOfLine(i), ' '); continue; }
    if (c === '/' && src[i + 1] === '*') { const e = src.indexOf('*/', i + 2); if (e < 0) whole = false; blank(e < 0 ? n : e + 2, ' '); continue; }
    if (c === '"' || c === "'") {
      let k = i + 1; while (k < n && src[k] !== c && src[k] !== '\n' && src[k] !== '\r') k += src[k] === '\\' ? (src.startsWith('\r\n', k + 1) ? 3 : 2) : 1;
      if (src[k] !== c) { whole = false; i = Math.min(k, n); is('unsure'); continue; }
      strings.set(i, { end: k + 1, parts: [cooked(src.slice(i + 1, k))] }); i += 1; blank(k, '\x01'); is('division'); i += 1; continue;
    }
    if (c === '`') { const s = { end: n, parts: [] }; strings.set(i, s); i += 1; template(s); continue; }
    if (c === '/') {
      const kind = src[i - 1] === '<' ? 'unsure' : after; // </ of a tag
      if (kind === 'unsure') unsure.push(i);
      if (kind !== 'regex') { is('regex'); i += 1; continue; }
      let k = i + 1; let set = false;
      while (k < n && src[k] !== '\n' && (set || src[k] !== '/')) { if (src[k] === '\\') k += 1; else if (src[k] === '[') set = true; else if (src[k] === ']') set = false; k += 1; }
      if (src[k] !== '/') { whole = false; i = k; is('unsure'); continue; }
      i += 1; blank(k + 1, '\x01'); while (i < n && /[a-z]/.test(src[i])) { out[i] = '\x01'; i += 1; } is('division'); continue;
    }
    TOKEN.lastIndex = i; const t = TOKEN.exec(src)?.[0];
    if (t) {
      const name = src[i - 1] === '.' || src[i - 1] === '#' || /^[\d.]/.test(t); // a property or a number
      words = [words[1], name ? '' : t]; if (t.includes('\\')) unsure.push(i); // an escape in a name
      after = name ? 'division' : BEFORE_REGEX.has(t) ? 'regex' : EITHER.has(t) ? 'unsure' : 'division'; i += t.length; continue;
    }
    if (c === '<' && src.startsWith('!--', i + 1)) unsure.push(i); // a comment in old scripts
    if ((c === '+' || c === '-') && src[i + 1] === c) { // after a value on the same line it belongs to the value
      const value = after === 'division' && !/\n/.test(src.slice(Math.max(0, i - 200), i).match(/\s*$/)[0]);
      if (c === '-' && src[i + 2] === '>' && !value) unsure.push(i);
      is(value ? 'division' : 'unsure'); i += 2; continue;
    }
    if ('([{'.includes(c)) { stack.push({ at: i, c, control: c === '(' && (/^(?:if|while|for|with)$/.test(words[1]) || (words[1] === 'await' && words[0] === 'for')) }); is('regex'); i += 1; continue; }
    if (')]}'.includes(c)) {
      const open = stack.pop();
      if (!open || '([{'.indexOf(open.c) !== ')]}'.indexOf(c)) { whole = false; if (!open) { is('unsure'); i += 1; continue; } }
      pair.set(open.at, i); is(c === '}' ? 'unsure' : open.control ? 'regex' : 'division'); // a block or a value
      if (open.s) { i += 1; template(open.s); continue; }
      i += 1; continue;
    }
    is(c === '.' && src[i + 1] !== '.' && src[i - 1] !== '.' ? 'division' : 'regex'); i += 1;
  }
  return { code: out.join(''), strings, pair, unsure, whole: whole && !stack.length };
}
// The parts of an argument list between `from` and `to`, split at `by` outside brackets.
function splitAt(js, from, to, by) {
  const out = []; let start = from;
  for (let k = from; k < to; k += 1) {
    if (js.pair.has(k)) k = js.pair.get(k); else if (js.strings.has(k)) k = js.strings.get(k).end - 1; else if (js.code[k] === by) { out.push([start, k]); start = k + 1; }
  }
  out.push([start, to]);
  return out.filter(([a, b]) => js.code.slice(a, b).trim() !== '');
}
// The one string that stands between a and b, or null.
function stringAt(js, a, b) {
  const at1 = a + js.code.slice(a, b).search(/\S/); const s = js.strings.get(at1);
  return s && js.code.slice(s.end, b).trim() === '' ? { at: at1, ...s } : null;
}
const textOf = (s) => s.parts.map((p) => (p === null ? HOLE : clean(p))).join('');

export function scanNode(text0, level = 0, work = { left: MAX_WORK }) {
  const src = clean(text0); const js = readJs(src); const { code, strings, pair } = js; const lineAt = lineFinder(src);
  const hits = []; const lost = []; const judged = new Set(); let { whole } = js;
  const report = (rule, at1, end) => hits.push({ rule, line: lineAt(at1), shape: shapeOf(code.slice(at1, Math.min(end + 1, at1 + MAX_COMMAND))) });
  // [{ at, args, end, before }] of each call; one that is not closed makes the file partial
  const isShown = (at1) => /(?:^|[^\w$.])console\s*\.\s*\w+\s*\(\s*$/.test(code.slice(Math.max(0, at1 - 50), at1)); // by console
  const calls = (re) => [...code.matchAll(re)].flatMap((m) => {
    const open = m.index + m[0].length - 1; const end = pair.get(open);
    if (end === undefined) { whole = false; return []; }
    if (/(?:^|[^\w$.])function\s*\*?\s*$/.test(code.slice(Math.max(0, m.index - 20), m.index)) || /^[^\S\n]*\{/.test(code.slice(end + 1, end + 50))) return []; // its definition; a { on the next line is a block
    if (end - open > MAX_COMMAND) { lost.push(m.index); return []; }
    return [{ at: m.index, args: splitAt(js, open + 1, end, ','), end, before: code[m.index - 1] }];
  });
  const starts = [...strings.keys()].sort((a, b) => a - b); // of the strings; the first at or after p
  const firstString = (p) => { let lo = 0; let hi = starts.length; while (lo < hi) { const m = (lo + hi) >> 1; if (starts[m] < p) lo = m + 1; else hi = m; } return lo; };
  const GLOBAL = '(?:(?:globalThis|window|global|self)\\s*(?:\\?\\.|\\.)\\s*)?';
  for (const c of calls(new RegExp(`(?<![\\w$.])${GLOBAL}(?:eval|(?:new\\s+)?${GLOBAL}Function)\\s*(?:\\?\\.\\s*)?\\(`, 'g'))) {
    const one = c.args.length === 1 && stringAt(js, ...c.args[0]);
    if (c.args.length && !(one && one.parts.length === 1)) report('node-eval', c.at, c.end);
    else if (one) { // one plain text: it is read as a script of its own
      judged.add(one.at);
      const t = textOf(one); work.left -= t.length; const r = level < 4 && work.left > 0 ? scanNode(t, level + 1, work) : null;
      if (!r || !r.whole || r.hits.length || r.unknown.length) lost.push(c.at);
    }
  }
  for (const m of code.matchAll(new RegExp(`[(,]\\s*${GLOBAL}eval\\s*\\)\\s*\\(`, 'g'))) report('node-eval', m.index, m.index + m[0].length); // (0, eval)(x)
  // passed on as a value, taken out by name, or called on a renamed global object; a method
  // of another object that is called eval is no eval
  const globals = new Set([...code.matchAll(/(?<![\w$.])([A-Za-z_$][\w$]*)\s*=\s*(?:globalThis|window|global|self)(?![\w$]|\s*(?:\?\.|\.|\[|\())/g)].map((m) => m[1]));
  const owner = (p) => code.slice(Math.max(0, p - 100), p).match(/(?:^|[^\w$.])([A-Za-z_$][\w$]*)\s*(?:\?\.|\.)\s*$/)?.[1] ?? null;
  for (const m of code.matchAll(/(?<![\w$])eval(?![\w$])/g)) {
    const next = code.slice(m.index + 4, m.index + 60); const dot = /\.\s*$/.test(code.slice(Math.max(0, m.index - 20), m.index)); const o = dot ? owner(m.index) : null;
    if (/^\s*(?:\?\.\s*)?\(/.test(next)) { if (o && globals.has(o)) lost.push(m.index); continue; }
    if (/^\s*:\s*(?:true|false|null|\d|\x01)/.test(next) || /^\s*\)\s*\(/.test(next)) continue;
    if (!dot || globals.has(o) || /^(?:globalThis|window|global|self)$/.test(o ?? '')) lost.push(m.index);
  }
  for (const c of calls(/(?<![\w$])exec(?:Sync)?\s*(?:\?\.\s*)?\(/g)) {
    if (!c.args.length) continue;
    const parts = splitAt(js, ...c.args[0], '+').map((p) => stringAt(js, ...p));
    if (!parts.some(Boolean) || splitAt(js, ...c.args[0], '?').length > 1) { // its texts are looked at below, except single words: ['rm', x].join(' ')
      for (let k = firstString(c.args[0][0]); k < starts.length && starts[k] < c.args[0][1]; k += 1) if (/^(?:\S*\/)?(?:rm|eval|chmod|curl|wget|sh|bash|dash|zsh|ksh)$/.test(textOf(strings.get(starts[k])))) { lost.push(c.at); break; }
      continue;
    }
    for (const s of parts) if (s) judged.add(s.at);
    const r = readShell(parts.map((s) => (s ? textOf(s) : HOLE)).join(''), { node: true, work }); if (!r.whole) lost.push(c.at);
    for (const h of r.hits) report({ 'shell-pipe-to-shell': 'node-pipe-to-shell', 'shell-chmod-broad': 'node-chmod-broad' }[h.rule] || h.rule, c.at, c.end);
    if (r.lost.length) lost.push(c.at);
  }
  for (const c of calls(/(?<![\w$])[fl]?chmod(?:Sync)?\s*(?:\?\.\s*)?\(/g)) {
    if (!c.args.length) continue;
    const arg = c.args.length === 1 && c.before === '.' ? c.args[0] : c.args[1]; const text = arg ? code.slice(...arg).trim() : '';
    const s = arg && stringAt(js, ...arg); const octal = (s ? (s.parts.length === 1 && s.parts[0].match(/^(?:0o)?0*([0-7]{1,8})$/)) : text.match(/^0[oO]?0*([0-7]{1,8})$/));
    const value = octal ? parseInt(octal[1], 8) : !s && /^(?:0[xX][0-9a-fA-F]{1,8}|0[bB][01]{1,32}|[1-9]\d{0,8}|0)$/.test(text) ? Number(text) : null;
    if (value === null) lost.push(c.at); else if (broadBits(value)) report('node-chmod-broad', c.at, c.end);
  }
  const isPath = (a, b) => { // path.join(...) with no part that leads to what is piped
    if (!/^\s*(?:path\s*\.\s*)?(?:join|resolve)\s*\(/.test(code.slice(a, b))) return false;
    for (let k = a; k < b; k += 1) { const x = strings.get(k); if (!x) continue; if (/^[-+]|(?:^|\/)(?:dev|proc|stdin|fd)(?:\/|$)/.test(textOf(x))) return false; k = x.end - 1; }
    return true;
  };
  // an argument after the list: a function, or an object in the text that sets no shell
  const noShell = (a, b) => {
    const text = code.slice(a, b); if (/^\s*(?:async\s*)?(?:function\b|\([^()]*\)\s*=>|\w+\s*=>)/.test(text)) return true;
    const from = a + text.search(/\S/); const end = pair.get(from); if (code[from] !== '{' || end === undefined || code.slice(end + 1, b).trim() !== '') return false;
    return splitAt(js, from + 1, end, ',').every(([x, y]) => { const key = stringAt(js, ...(splitAt(js, x, y, ':')[0] || [x, y])); return key ? textOf(key) !== 'shell' && key.parts.length === 1 : /^\s*(?!shell\b)[A-Za-z_$][\w$]*\s*(?:[:(]|$)/.test(code.slice(x, y)); });
  };
  let around = null; // the innermost bracket around each character: a list of names stands in { }
  const inNames = (p) => { if (!around) { around = new Uint8Array(code.length + 1); const open = []; for (let k = 0; k < code.length; k += 1) { if (')]}'.includes(code[k])) open.pop(); around[k] = open.at(-1) === '{' ? 1 : 0; if ('([{'.includes(code[k])) open.push(code[k]); } } return around[p] === 1; };
  // chmod or Function that is not called here but passed on, renamed or taken by its name
  for (const m of code.matchAll(/(?<![\w$])[fl]?chmod(?:Sync)?(?![\w$]|\s*(?:\?\.\s*)?\()/g)) if (!inNames(m.index) || !/[{,]\s*$/.test(code.slice(Math.max(0, m.index - 50), m.index)) || !/^\s*[,}]/.test(code.slice(m.index + m[0].length, m.index + 100))) lost.push(m.index);
  for (const m of code.matchAll(/(?<![\w$])Function(?![\w$]|\s*(?:\?\.\s*)?\(|\s*\.\s*prototype\b)/g)) if (!/(?:\binstanceof|[=!]==?)\s*$/.test(code.slice(Math.max(0, m.index - 50), m.index))) lost.push(m.index);
  for (const [at1, s] of strings) if (/^(?:[fl]?chmodSync|[fl]chmod|Function)$/.test(textOf(s)) || /(?<![\w$.])(?:eval|Function)\s*\(/.test(textOf(s).slice(0, MAX_TEXT))) { if (!judged.has(at1) && !isShown(at1)) lost.push(at1); }
  // spawn and execFile: a program and its arguments, with no shell between them
  for (const c of calls(/(?<![\w$])(?:spawn|execFile)(?:Sync)?\s*(?:\?\.\s*)?\(/g)) {
    const s = c.args.length && stringAt(js, ...c.args[0]); const m = s && s.parts.length === 1 && s.parts[0].match(/^(?:\S*\/)?(\w+)$/);
    if (!m || !c.args.slice(2).every((x) => noShell(...x))) continue;
    const list = c.args[1] ? code.slice(...c.args[1]) : ''; const from = c.args[1] && c.args[1][0] + list.search(/\S/);
    if (!/^\s*\[/.test(list) || !/^\s*$/.test(code.slice(pair.get(from) + 1, c.args[1][1]))) continue;
    const items = splitAt(js, from + 1, pair.get(from), ',').map((x) => ({ x, s: stringAt(js, ...x) }));
    if (/^(?:rm|curl|wget)$/.test(m[1])) { judged.add(s.at); continue; } // no shell reads the arguments
    if (!SHELLS.has(m[1])) continue;
    let k = 0; while (items[k]?.s?.parts.length === 1 && /^(?:-[efnuvxl]+|--(?:norc|noprofile|posix|login))$/.test(items[k].s.parts[0])) k += 1;
    const first = items[k]; if (!first) continue;
    if (first.s && first.s.parts.length === 1 && /^-[a-z]*c$/.test(first.s.parts[0])) {
      const script = items[k + 1]?.s; if (!script || /^[-+]/.test(textOf(script)) || items.slice(k + 2).some((x) => x.s && /^[./]/.test(textOf(x.s)) && isSpecial(textOf(x.s)))) continue;
      const r = readShell(textOf(script), { node: true, work }); if (r.whole && !r.hits.length && !r.lost.length) { judged.add(s.at); judged.add(script.at); }
    } else if (first.s ? textOf(first.s)[0] !== HOLE && !isSpecial(textOf(first.s).replaceAll(HOLE, 'x')) : isPath(...first.x)) judged.add(s.at); // a file
  }
  // each other text that holds a rule word: read as a script of its own, with the texts that + joins to it
  for (const [at1, s] of strings) {
    if (judged.has(at1)) continue;
    const near = (a, b) => code.slice(Math.max(0, a), b);
    let { end } = s; let own = textOf(s);
    for (;;) {
      const plus = near(end, end + 50).match(/^\s*\+(?!\+)\s*/); const more = plus && strings.get(end + plus[0].length); if (!more) break;
      judged.add(end + plus[0].length); own += textOf(more); end = more.end;
    }
    const text = `${/\+\s*$/.test(near(at1 - 50, at1)) ? HOLE : ''}${own}${/^\s*(?:\+(?!\+)|\.\s*concat\s*\()/.test(near(end, end + 50)) ? HOLE : ''}`;
    if (text.search(WORD) < 0) continue;
    if (isShown(at1)) continue;
    if (/(?:[=!]==?\s*|(?:^|[^\w$.])case\s+)$/.test(near(at1 - 50, at1)) || /^\s*[=!]==?[^>]/.test(near(end, end + 50))) continue; // only compared
    const r = readShell(`${text} ${HOLE}`, { node: true, work }); if (r.whole && !r.hits.length && !r.lost.length) continue;
    lost.push(at1);
  }
  // a rule word in a regular expression or a name is no text that a shell gets
  addAll(lost, js.unsure);
  if (work.left <= 0) whole = false;
  return { hits, whole, unknown: linesOf(lost, lineAt) };
}

// A test file: a folder of its path is named test, tests or __tests__, or its own name starts
// with test- or test_, holds .test. or .spec., or ends in -test or _test before the extension.
export const isTestFile = (file) => /(?:^|\/)(?:tests?|__tests__)\//.test(file) || /(?:^|\/)(?:test[-_][^/]*|[^/]*\.(?:test|spec)\.[^/]*|[^/]*[-_]test\.[^/.]+)$/.test(file);

const scriptText = (body) => utf8(body).replace(/^\ufeff/, '').replace(/\r\n/g, '\n');
const oddEnd = (l) => { let n = 0; while (l[l.length - 1 - n] === '\\') n += 1; return n % 2 === 1; };
// → line number → a digest of the line's text without its indent; lines that a
// backslash joins have one digest, of all of them. `secret`: numbers of lines that
// the secrets part reports; of these there is only a mark, and nothing to compare.
export const NEEDS_READER = 'reader';
export function lineKeys(body, secret = new Set()) {
  const rows = scriptText(body).split('\n'); const keys = [];
  for (let i = 0; i < rows.length;) {
    let end = i; while (end < rows.length - 1 && oddEnd(rows[end])) end += 1;
    let held = false; for (let k = i; k <= end; k += 1) held ||= secret.has(k + 1);
    const key = held ? NEEDS_READER : sha(rows.slice(i, end + 1).map((l) => l.trimStart()).join('\n')).slice(0, 8);
    for (; i <= end; i += 1) keys.push(key);
  }
  return (line) => keys[line - 1];
}

const MAX_SCRIPT = 2 * 1024 * 1024; // bytes; a larger script is named, not read
// onFile: told the name of each script before it is read; onFound: given the findings of each file
export function scanRisky(files, onFile = () => {}, onFound = () => {}) {
  const findings = new Map(); const linesSeen = new Map(); const partly = { shell: [], node: [] }; const unknown = { shell: [], node: [] }; const seen = { shell: new Set(), node: new Set() };
  for (const [file, body] of files) {
    const bang = /^(?:\u00ef\u00bb\u00bf)?#!/.test(body) ? body.slice(2, 202).split('\n')[0] : '';
    const kind = /\.(sh|bash)$/.test(file) || /\b(?:ba|da|z|k)?sh\b/.test(bang) ? 'shell' : /\.(mjs|cjs|js)$/.test(file) || /\bnode\b/.test(bang) ? 'node' : null;
    if (!kind) continue;
    seen[kind].add(file); onFile(file); const fresh = [];
    if (body.length > MAX_SCRIPT) { partly[kind].push(file); continue; }
    const text = scriptText(body);
    const { hits, whole, unknown: lines } = kind === 'shell' ? scanShell(text) : scanNode(text);
    if (!whole) partly[kind].push(file);
    addAll(unknown[kind], lines.map((line) => ({ file, line })));
    for (const h of hits) {
      const id = findingId('risk', S.prose(h.rule), S.path(file), S.sha(sha(h.shape)));
      const f = findings.get(id);
      if (f) { const seen1 = linesSeen.get(id); if (!seen1.has(h.line)) { seen1.add(h.line); f.lines.push(h.line); } continue; }
      linesSeen.set(id, new Set([h.line]));
      const [severity, meaning] = RISKY[h.rule];
      fresh.push({ id, class: 'risky-pattern', rule: h.rule, severity, file, line: h.line, lines: [h.line], evidence: meaning, status: 'unverified', reason: T`a text rule matched; a reviewer decides whether the value can be controlled from outside` });
      findings.set(id, fresh.at(-1));
    }
    if (fresh.length) onFound(fresh);
  }
  return { findings: [...findings.values()], partly, unknown, seen };
}

// ------------------------------------------------------------------ report

export const LIMITS = [
  T`Secrets: only the patterns in the table above. A secret with an ordinary name and value, one split over lines, one inside an archive, an image, a key store or UTF-16 text, one in a commit message, an issue or a submodule, and one in commits no ref reaches are not found. In a tracked file with NUL characters the line number given for a secret can be too high. Whether a credential is real or still works is never tested.`,
  T`Size: a file is read to its end up to a limit and named beyond it, and its part is then never complete. The limits are about 2 million characters for a script, a page, a YAML, Docker or requirements file and 8 million for a package.json or a lock file; a line of a YAML, Docker or requirements file above 8192 characters is named too. For secrets it is 4 million characters of lines that can hold one, in one file or in one change to it; in the rest only tokens with a shape of their own, such as an AWS key id, are looked for. A secrets line above 1024 characters is read in pieces that overlap, so a value of more than some 250 characters in it can be seen in part only.`,
  T`Time: secrets, vulnerabilities and risky patterns are each read by a process of their own that is stopped after ${PART_MINUTES} minutes. A part that is stopped or ends early reads "not completed" in the Coverage table, with the file it was reading when that is known; what it found before that is listed, and there can be more.`,
  T`Vulnerabilities: only components named in the supported files (see Coverage) and only what the OSV database lists. An empty answer is also what OSV gives for a name it does not know. Language runtimes, operating system packages, tools installed by a script or a CI step, other images and vendored copies are not looked up. In range does not mean exploitable here.`,
  T`Risky patterns: ${BEST_EFFORT} They are read by this audit's own small reader, not by a shell or by Node, and a command that is disguised on purpose is missed even more easily. Coverage never says complete for them, and the lines it names (the words rm, eval, chmod, curl, wget, sh, bash, dash, zsh and ksh in a form this audit knows it does not read) are only those it knows about; most of them are harmless. Whether chmod +w, without u, g, o or a, lets everyone write depends on the umask; its line is named. Not followed: what a variable holds, what happens to a downloaded file later, what another program does with the output of a whole script, and a name that is put together at run time. CI workflow steps, PowerShell and other languages are not read. Whether an input can be controlled from outside needs a reader.`,
  T`Not covered at all: application logic, access rights, CI permissions, servers and networks. A package name is looked up only when a file records a public origin for it or --public marks it; the record is what the file says and is not checked with the registry. A name with a public address in a lock file is sent even when another entry about it is not understood, for example an override with the value null or true, an unknown field of a lock file, or an address in yarn.lock written with percent signs; --private holds such a name back. The notes name every package that is held back. The audit scans no network and tests no service.`,
  T`This report shows a name, a version, an image or a path only when it has the shape of one, and "(withheld)" with the place otherwise. A secret that reads like an ordinary word, name or version cannot be told apart from one: a report over a repository that keeps secrets in such places is not for sharing.`,
];
export const RULES = [...Object.entries(SECRET_RULES).map(([k, v]) => [k, T`the line holds ${v}`]), ...Object.entries(RISKY).map(([k, v]) => [k, v[1]])];

const RANK = { critical: 0, high: 1, medium: 2, low: 3, unknown: 4 };
const STATUS = { confirmed: 0, unverified: 1, 'false-positive': 2 };
export function sortFindings(list) {
  return [...list].sort((a, b) => STATUS[a.status] - STATUS[b.status] || (RANK[a.severity] ?? 4) - (RANK[b.severity] ?? 4) || (a.class < b.class ? -1 : a.class > b.class ? 1 : 0) || (a.file < b.file ? -1 : a.file > b.file ? 1 : 0) || (a.line || 0) - (b.line || 0) || (a.id < b.id ? -1 : 1));
}

// Best effort says nothing about what was missed; it is open as well while lines or files are known to be not judged.
export function verdictOf(coverage, findings) {
  const best = coverage.some((c) => c.status === 'best-effort');
  const known = (c) => join([...(c.not_judged ? [T`${linesText(c.not_judged)} not judged`] : []), ...(c.not_read ? [T`${c.not_read} ${c.not_read === 1 ? T`file` : T`files`} not read to the end`] : [])]);
  const open = coverage.filter((c) => (c.status === 'best-effort' ? c.not_judged || c.not_read : c.status !== 'complete'));
  const n = (s) => findings.filter((f) => f.status === s).length;
  const counts = T`${n('confirmed')} confirmed, ${n('unverified')} unverified, ${n('false-positive')} false positive`;
  const first = open.length ? T`INCOMPLETE — not fully checked: ${join(open.map((c) => T`${S.prose(c.part)} (${S.prose(c.status)}${c.status === 'best-effort' ? T`, ${known(c)}` : T``})`))}. Findings so far: ${counts}.`
    : n('confirmed') + n('unverified') ? T`FINDINGS — ${counts}.` : T`NOTHING OPEN in what was checked — ${counts}. See what this audit cannot see.`;
  return best ? T`${first} ${BEST_EFFORT}` : first;
}

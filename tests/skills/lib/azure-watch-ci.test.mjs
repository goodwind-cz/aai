// azure-watch-ci.test.mjs — spec-azure-watch-ci: watch-ci.mjs on an Azure DevOps origin.
// Every answer is simulated: a PATH that holds only an az stub (and, where named, a gh stub), node and
// git, or an injected runner. Nothing here reaches a real Azure organization.
// Run one case: node --test --test-name-pattern TEST-9881 tests/skills/lib/azure-watch-ci.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const WATCH = path.join(ROOT, '.aai/scripts/watch-ci.mjs');
const SCRATCH = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-azure-watch-ci-'));
process.on('exit', () => { if (!process.env.KEEP_TEST_DIR) fs.rmSync(SCRATCH, { recursive: true, force: true }); });
const SHEBANG = { skip: process.platform === 'win32' ? 'a shebang stub cannot be spawned on win32' : false };
let seq = 0;

const REPO = '7d1c1f4e-8a52-4a5e-9f3b-0c2d1e0a9b11';
const PROJECT = '3b9e2a71-5c4d-4e6f-8a1b-2c3d4e5f6a7b';
const WEB = 'https://dev.azure.com/acme/proj/_git/repo';
const API = `https://dev.azure.com/acme/${PROJECT}/_apis`;
const HEAD = 'a'.repeat(40);
const OLD = 'b'.repeat(40);
const TARGET = 'c'.repeat(40);
const MERGE = 'd'.repeat(40); // the merge commit of HEAD
const OLD_MERGE = 'e'.repeat(40); // the merge commit of OLD
const TYPE = {
  build: { id: '0609b952-1397-4640-95ec-e00a01b2c241', displayName: 'Build' },
  status: { id: 'cbdc66da-9728-4af8-aada-9a5a32e4a226', displayName: 'Status' },
  reviewers: { id: 'fa4e907d-c16b-4a4c-9dfa-4906e5d171dd', displayName: 'Minimum approval count' },
  comments: { id: 'c6a1889d-b943-4856-b76f-9e46bb6b0df2', displayName: 'Comment requirements' },
  workItems: { id: '40e92b44-2fe1-4dd6-b3d8-74a9c21d0c6e', displayName: 'Work item linking' },
};

let ids = 0;
const policy = (type, status, settings = {}, blocking = true, configuration = {}) => {
  ids += 1;
  return { evaluationId: `00000000-0000-4000-8000-${String(ids).padStart(12, '0')}`, status,
    configuration: { id: ids, isEnabled: true, isDeleted: false, isBlocking: blocking, type: TYPE[type], settings, ...configuration } };
};
const buildPolicy = (name, definition, status, blocking = true, settings = {}) => policy('build', status, { buildDefinitionId: definition, displayName: name, ...settings }, blocking);
const statusPolicy = (name, status, blocking = true) => policy('status', status, { statusGenre: 'ci', statusName: name }, blocking);
const build = (id, definition, status, result, sourceVersion = MERGE) => ({ id, definition: { id: definition, name: `pipeline ${definition}` }, status, result, sourceVersion, sourceBranch: 'refs/pull/7/merge' });
const prStatus = (id, name, state, iterationId) => ({ id, state, context: { genre: 'ci', name }, ...(iterationId ? { iterationId } : {}) });
const iteration = (id, sha) => ({ id, sourceRefCommit: { commitId: sha } });
const green = () => ({ policies: [buildPolicy('unit tests', 5, 'approved')], builds: [build(11, 5, 'completed', 'succeeded')] });

// One poll's answers; an array of worlds is one per poll, the last one repeating.
function world(over = {}) {
  return { head: HEAD, iterations: [iteration(1, OLD), iteration(2, HEAD)], policies: [], builds: [], statuses: [],
    commits: { [MERGE]: [TARGET, HEAD], [OLD_MERGE]: [TARGET, OLD] }, pr: {}, ...over };
}

// The az CLI as the adapter sees it. Only read commands exist: anything else exits 90.
function answer(state, args) {
  const value = (flag) => (args.includes(flag) ? args[args.indexOf(flag) + 1] : undefined);
  const at = (list) => list[Math.min(Math.max(state.polls - 1, 0), list.length - 1)];
  const out = (v) => ({ status: 0, stdout: typeof v === 'string' ? v : JSON.stringify(v), stderr: '' });
  const no = (text, status = 1) => ({ status, stdout: '', stderr: `${text}\n` });
  const refuse = (key) => {
    const how = state.fail?.[key];
    if (how === 'html') return out('<html>Sign In</html>');
    if (how === 'shape') return out({});
    return how ? no(`ERROR: simulated ${key} failure`) : null;
  };
  const line = args.join(' ');
  if (line === 'account show --output json') return state.auth === 'signed-out' ? no('Please run az login') : out({});
  if (line.startsWith('extension show')) return state.auth === 'no-extension' ? no('not installed', 3) : out({});
  if (line.startsWith('repos show')) return refuse('repo') || out({ id: REPO, name: 'repo', webUrl: WEB, project: { id: PROJECT, name: 'proj' } });
  const pull = (w) => ({ pullRequestId: 7, status: 'active', isDraft: false, title: 't', sourceRefName: 'refs/heads/feat/x', targetRefName: 'refs/heads/main',
    repository: { id: REPO, project: { id: PROJECT } }, lastMergeSourceCommit: { commitId: w.head }, ...w.pr });
  if (line.startsWith('repos pr show --id 7 ')) { state.polls += 1; state.refs = 0; return refuse('pr') || out(pull(at(state.worlds))); }
  const w = at(state.worlds);
  if (line.startsWith('repos pr list')) return out(state.open === false ? [] : [pull(w)]);
  if (line.startsWith('repos pr policy list --id 7 ')) {
    const skip = Number(value('--skip'));
    return refuse('policies') || out(w.policies.slice(skip, skip + Math.min(Number(value('--top')), state.serverPage || 1000)));
  }
  if (args[0] === 'rest' && value('--method') === 'get' && value('--resource') === '499b84ac-1321-427f-aa17-267ca6975798') {
    const url = value('--url');
    const params = args.slice(args.indexOf('--url-parameters') + 1, args.indexOf('--resource'));
    if (!params.includes('api-version=7.1')) return no('no api-version', 90);
    const git = `${API}/git/repositories/${REPO}`;
    if (url === `${git}/refs`) {
      if (!params.includes('filter=heads/feat/x')) return no('unexpected ref filter', 90);
      const head = w.moved && state.refs > 0 ? OLD : w.head;
      state.refs += 1;
      return refuse('refs') || out({ value: [{ name: 'refs/heads/feat/x-other', objectId: OLD }, ...(w.noRef ? [] : [{ name: 'refs/heads/feat/x', objectId: head }])] });
    }
    if (url === `${git}/pullRequests/7/iterations`) return refuse('iterations') || out({ value: w.iterations });
    if (url === `${git}/pullRequests/7/statuses`) return refuse('statuses') || out({ value: w.statuses });
    if (url === `${API}/build/builds`) {
      const definition = Number(params.find((p) => p.startsWith('definitions='))?.slice('definitions='.length));
      if (!params.includes('branchName=refs/pull/7/merge') || !params.includes('queryOrder=queueTimeDescending')) return no('unexpected build filter', 90);
      return refuse('builds') || out({ value: w.builds.filter((b) => b.definition.id === definition) });
    }
    const commit = url.startsWith(`${git}/commits/`) && url.slice(`${git}/commits/`.length);
    if (commit && w.commits[commit]) return refuse('commits') || out({ commitId: commit, parents: w.commits[commit] });
  }
  return no(`unexpected az call: ${line}`, 90);
}

function repoDir(origin) {
  const dir = fs.mkdtempSync(path.join(SCRATCH, `repo-${seq++}-`));
  for (const args of [['init', '-q', '-b', 'feat/x'], ['remote', 'add', 'origin', origin]]) assert.equal(spawnSync('git', args, { cwd: dir }).status, 0);
  return dir;
}

// Run watch-ci.mjs as a process on a repository whose PATH holds only the named stubs, node and git.
function watch(worlds, { args = ['--pr', '7'], origin = WEB, az = true, gh = null, wait = '0.02', ...rest } = {}) {
  const dir = repoDir(origin);
  const bin = path.join(dir, 'bin');
  fs.mkdirSync(bin);
  fs.symlinkSync(process.execPath, path.join(bin, 'node'));
  fs.symlinkSync(spawnSync('sh', ['-c', 'command -v git'], { encoding: 'utf8' }).stdout.trim(), path.join(bin, 'git'));
  const file = path.join(dir, 'state.json');
  const log = path.join(dir, 'calls.jsonl');
  fs.writeFileSync(file, JSON.stringify({ polls: 0, refs: 0, worlds: [].concat(worlds), ...rest }));
  if (az) {
    fs.writeFileSync(path.join(dir, 'answer.mjs'), `const API=${JSON.stringify(API)},REPO=${JSON.stringify(REPO)},PROJECT=${JSON.stringify(PROJECT)},WEB=${JSON.stringify(WEB)},OLD=${JSON.stringify(OLD)};\nexport ${answer.toString()}\n`);
    fs.writeFileSync(path.join(bin, 'az'), `#!${process.execPath}
const fs = require('node:fs');
import(${JSON.stringify(pathToFileURL(path.join(dir, 'answer.mjs')).href)}).then(({ answer }) => {
  const state = JSON.parse(fs.readFileSync(${JSON.stringify(file)}, 'utf8'));
  const args = process.argv.slice(2);
  fs.appendFileSync(${JSON.stringify(log)}, JSON.stringify(args) + '\\n');
  const r = answer(state, args);
  fs.writeFileSync(${JSON.stringify(file)}, JSON.stringify(state));
  fs.writeSync(1, r.stdout); fs.writeSync(2, r.stderr); process.exitCode = r.status;
});
`, { mode: 0o755 });
  }
  if (gh) fs.writeFileSync(path.join(bin, 'gh'), gh, { mode: 0o755 });
  const r = spawnSync(process.execPath, [WATCH, ...args, '--interval-seconds', '0.01', '--max-wait-seconds', wait], { cwd: dir, encoding: 'utf8', env: { ...process.env, PATH: bin }, timeout: 60000 });
  const calls = fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').map((l) => JSON.parse(l)) : [];
  assert.ok(!calls.some((a) => a.includes('--method') && a[a.indexOf('--method') + 1] !== 'get'), 'watch-ci only reads');
  return { status: r.status, stdout: r.stdout, stderr: r.stderr, text: r.stdout + r.stderr, calls };
}
const expect = (r, status, pattern, label = '') => {
  assert.equal(r.status, status, `${label} ${r.text}`);
  if (pattern) assert.match(r.text, pattern, label);
};

test('TEST-9881 build and status checks settle with the exit codes of GitHub', SHEBANG, () => {
  expect(watch(world(green())), 0, /settled — all 1 check\(s\) passed \(1 pass, 0 skipped\)/, 'passed');
  const failed = watch(world({ policies: [...green().policies, buildPolicy('lint', 6, 'rejected')], builds: [...green().builds, build(12, 6, 'completed', 'failed')] }));
  expect(failed, 5, /FAILED — lint\n/, 'failed build');
  expect(watch(world({ policies: [buildPolicy('lint', 6, 'rejected')], builds: [build(12, 6, 'completed', 'canceled')] })), 5, /FAILED — lint/, 'cancelled build');
  // the wait: queued, then running, then done
  const waited = watch([
    world({ policies: [buildPolicy('unit tests', 5, 'queued')] }),
    world({ policies: [buildPolicy('unit tests', 5, 'running')], builds: [build(11, 5, 'inProgress', undefined)] }),
    world(green()),
  ], { wait: '30' });
  expect(waited, 0, /1 pending, 0 failed[\s\S]*settled/, 'waits for the build');
  expect(watch(world({ policies: [buildPolicy('unit tests', 5, 'running')], builds: [build(11, 5, 'inProgress')] })), 3, /still pending.*unit tests/, 'deadline');
  // skipped: a policy that does not apply is settled, and never a pass on its own
  const skip = buildPolicy('docs build', 8, 'notApplicable');
  expect(watch(world({ ...green(), policies: [...green().policies, skip] })), 0, /1 pass, 1 skipped/, 'skipped beside a pass');
  expect(watch(world({ policies: [skip] })), 3, /without a single pass/, 'only skipped');
  // status checks, with and without a policy
  expect(watch(world({ policies: [statusPolicy('scan', 'approved')], statuses: [prStatus(1, 'scan', 'pending', 2), prStatus(2, 'scan', 'succeeded', 2)] })), 0, /settled/, 'status policy passed');
  expect(watch(world({ policies: [statusPolicy('scan', 'approved'), statusPolicy('scan', 'approved', false)], statuses: [prStatus(2, 'scan', 'succeeded', 2)] })), 0, /all 2 check/, 'two policies on one status');
  for (const state of ['failed', 'error']) {
    expect(watch(world({ ...green(), policies: [...green().policies, statusPolicy('scan', 'rejected')], statuses: [prStatus(2, 'scan', state, 2)] })), 5, /FAILED — ci\/scan/, `status policy ${state}`);
    expect(watch(world({ ...green(), statuses: [prStatus(2, 'scan', state, 2)] })), 5, /FAILED — ci\/scan/, `status without a policy ${state}`);
  }
  expect(watch(world({ ...green(), statuses: [prStatus(2, 'scan', 'pending', 2)] })), 3, /still pending.*ci\/scan/, 'pending status');
  expect(watch(world({ ...green(), statuses: [prStatus(2, 'scan', 'notApplicable', 2)] })), 0, /1 pass, 1 skipped/, 'status that does not apply');
  // a success the policy does not accept (another identity posted it) is not a pass
  expect(watch(world({ policies: [statusPolicy('scan', 'queued')], statuses: [prStatus(2, 'scan', 'succeeded', 2)] })), 3, /still pending.*ci\/scan/, 'unaccepted status');
  // a posted "not applicable" does not settle a policy: only the policy itself can say that it does not apply
  for (const status of ['queued', 'rejected', 'approved']) {
    expect(watch(world({ ...green(), policies: [...green().policies, statusPolicy('scan', status)], statuses: [prStatus(2, 'scan', 'notApplicable', 2)] })), 3, /still pending.*ci\/scan/, `not applicable, policy ${status}`);
  }
});

test('TEST-9882 --required watches blocking policies only', SHEBANG, () => {
  const required = { args: ['--pr', '7', '--required'] };
  const optional = world({ ...green(), policies: [...green().policies, buildPolicy('nightly', 6, 'rejected', false)],
    builds: [...green().builds, build(12, 6, 'completed', 'failed')], statuses: [prStatus(3, 'coverage', 'failed', 2)] });
  expect(watch(optional, required), 0, /all 1 check\(s\) passed/, 'optional failures are not required');
  expect(watch(optional), 5, /FAILED — nightly, ci\/coverage/, 'without --required they count');
  expect(watch(world({ policies: [buildPolicy('nightly', 6, 'approved', false)], builds: [build(12, 6, 'completed', 'succeeded')] }), required), 3, /no checks reported/, 'nothing required is not a pass');
  expect(watch(world({ policies: [buildPolicy('unit tests', 5, 'rejected')], builds: [build(11, 5, 'completed', 'failed')] }), required), 5, /unit tests/, 'a blocking failure');
});

test('TEST-9883 a verdict of an older push never reads as the current head', SHEBANG, () => {
  const stale = (status, result) => world({ policies: [buildPolicy('unit tests', 5, status)], builds: [build(11, 5, 'completed', result, OLD_MERGE)] });
  expect(watch(stale('approved', 'succeeded')), 3, /still pending.*unit tests/, 'old pass');
  expect(watch(stale('rejected', 'failed')), 3, /still pending.*unit tests/, 'old failure');
  expect(watch([stale('rejected', 'failed'), world(green())], { wait: '30' }), 0, /settled/, 'then the current build');
  // the policy still shows the old approval while the new build runs, or has already failed
  expect(watch(world({ policies: [buildPolicy('unit tests', 5, 'approved')], builds: [build(11, 5, 'completed', 'succeeded', OLD_MERGE), build(12, 5, 'inProgress')] })), 3, /still pending/, 'new build running');
  expect(watch(world({ policies: [buildPolicy('unit tests', 5, 'approved')], builds: [build(12, 5, 'completed', 'failed')] })), 3, /still pending/, 'old approval, new failure');
  expect(watch(world({ policies: [buildPolicy('unit tests', 5, 'approved')] })), 3, /still pending/, 'approval without a build');
  // statuses
  const scan = (statuses, over = {}) => world({ policies: [statusPolicy('scan', 'approved')], statuses, ...over });
  expect(watch(scan([prStatus(2, 'scan', 'succeeded', 1)])), 3, /still pending.*ci\/scan/, 'status of the first iteration');
  expect(watch(scan([prStatus(2, 'scan', 'succeeded')])), 3, /could not tell.*ci\/scan.*older push/, 'status without an iteration');
  expect(watch(scan([prStatus(2, 'scan', 'succeeded')], { iterations: [iteration(1, HEAD)] })), 0, /settled/, 'the only push there is');
  expect(watch(world({ ...green(), statuses: [prStatus(2, 'scan', 'failed', 1)] })), 0, /all 1 check/, 'old status without a policy');
  // the CI of the first push reports after the CI of the second: it must not hide the current result
  for (const late of [1, 99]) {
    expect(watch(world({ ...green(), statuses: [prStatus(5, 'scan', 'failed', 2), prStatus(6, 'scan', 'succeeded', late)] })), 5, /FAILED — ci\/scan/, `late success of iteration ${late}`);
    expect(watch(scan([prStatus(5, 'scan', 'succeeded', 2), prStatus(6, 'scan', 'failed', late)])), 0, /settled/, `late failure of iteration ${late}`);
  }
  // the branch moved and Azure has not registered it, or it moves while the checks are read
  expect(watch(world({ ...green(), iterations: [iteration(1, OLD)] })), 3, /still pending.*latest push/, 'push not registered');
  expect(watch(world({ ...green(), moved: true })), 3, /head changed during observation/, 'moved while reading');
  expect(watch(world({ ...green(), noRef: true })), 3, /source branch/, 'source branch gone');
  expect(watch(world({ ...green(), pr: { forkSource: { name: 'refs/heads/feat/x' } } })), 3, /fork/, 'fork');
});

test('TEST-9884 reviewer, comment and work item policies are not CI', SHEBANG, () => {
  for (const status of ['queued', 'running', 'rejected', 'broken']) {
    const human = ['reviewers', 'comments', 'workItems'].map((t) => policy(t, status));
    expect(watch(world({ ...green(), policies: [...human, ...green().policies] })), 0, /all 1 check\(s\) passed/, status);
  }
  expect(watch(world({ policies: [policy('reviewers', 'approved')] })), 3, /no checks reported/, 'an approval is not a CI pass');
  // a build only a person starts, and a draft, must not hold the wait until the deadline
  const manual = (blocking) => world({ ...green(), policies: [...green().policies, buildPolicy('release build', 9, 'queued', blocking, { manualQueueOnly: true })] });
  expect(watch(manual(true), { wait: '600' }), 3, /could not tell.*release build.*started by hand/, 'blocking manual build');
  expect(watch(manual(false), { wait: '600' }), 0, /1 pass, 1 skipped/, 'optional manual build');
  expect(watch(world({ policies: [buildPolicy('unit tests', 5, 'queued')], pr: { isDraft: true } }), { wait: '600' }), 3, /could not tell.*unit tests.*draft/, 'draft');
  // a build of the previous push that still runs says nothing about this one; a build of this push is waited for
  const running = (blocking, commit) => ({ ...manual(blocking), builds: [...green().builds, build(12, 9, 'inProgress', undefined, commit)] });
  expect(watch(running(true, OLD_MERGE), { wait: '600' }), 3, /could not tell.*release build.*started by hand/, 'manual build of the previous push');
  expect(watch(running(false, OLD_MERGE), { wait: '600' }), 0, /1 pass, 1 skipped/, 'optional manual build of the previous push');
  expect(watch(world({ policies: [buildPolicy('unit tests', 5, 'running')], builds: [build(11, 5, 'inProgress', undefined, OLD_MERGE)], pr: { isDraft: true } }), { wait: '600' }), 3, /could not tell.*unit tests.*draft/, 'draft, build of the previous push');
  for (const commit of [MERGE, '']) expect(watch(running(true, commit)), 3, /still pending.*release build/, `running manual build of "${commit}"`);
});

test('TEST-9885 anything that cannot be read is exit 3, never a pass', SHEBANG, () => {
  expect(watch(world(green()), { az: false }), 3, /Azure CLI \(az\) is not installed/, 'no az');
  expect(watch(world(green()), { auth: 'signed-out' }), 3, /not signed in/, 'no sign-in');
  expect(watch(world(green()), { auth: 'no-extension' }), 3, /lacks the azure-devops extension/, 'no extension');
  const status = { statuses: [prStatus(1, 'scan', 'succeeded', 2)] };
  for (const key of ['repo', 'pr', 'refs', 'iterations', 'policies', 'builds', 'statuses', 'commits']) {
    for (const how of ['error', 'html', 'shape']) expect(watch(world({ ...green(), ...status }), { fail: { [key]: how } }), 3, /watch-ci: degraded — /, `${key} ${how}`);
  }
  const only = (p, over = {}) => watch(world({ ...green(), policies: [...green().policies, p], ...over }));
  expect(only(buildPolicy('lint', 6, 'broken')), 3, /could not tell.*lint/, 'broken policy');
  // an undocumented value is refused, also one that spells a result of watch-ci or a key of every object
  for (const value of ['mystery', 'pass', 'fail', 'skipping', 'unverified', 'constructor']) {
    expect(only(buildPolicy('lint', 6, value)), 3, new RegExp(`degraded — .*lint: unknown state "${value}"`), `policy status ${value}`);
    expect(watch(world({ ...green(), statuses: [prStatus(1, 'scan', value, 2)] })), 3, new RegExp(`degraded — .*ci/scan: unknown state "${value}"`), `status state ${value}`);
  }
  expect(only({ evaluationId: 'x', status: 'approved' }), 3, /malformed policy/, 'policy without a configuration');
  expect(only(policy('build', 'approved', {})), 3, /malformed policy/, 'build policy without a pipeline');
  expect(only(buildPolicy('lint', 6, 'approved'), { builds: [...green().builds, build(12, 6, 'completed', 'succeeded', '')] }), 3, /malformed build/, 'build without a commit');
  expect(watch(world()), 3, /no checks reported/, 'no checks at all');
  // a failing policy behind the first page, on a server that returns short pages
  const many = [...Array.from({ length: 5 }, () => policy('comments', 'approved')), ...green().policies, buildPolicy('lint', 6, 'rejected')];
  expect(watch(world({ policies: many, builds: [...green().builds, build(12, 6, 'completed', 'failed')] }), { serverPage: 3 }), 5, /lint/, 'last page read');
  // a disabled or deleted policy is not in force
  const off = [{ isEnabled: false }, { isDeleted: true }].map((c) => policy('build', 'rejected', { buildDefinitionId: 6 }, true, c));
  expect(watch(world({ ...green(), policies: [...green().policies, ...off] })), 0, /all 1 check/, 'disabled policy');
});

test('TEST-9886 command line and origin forms', SHEBANG, () => {
  const bad = watch(world(green()), { args: ['--pr', 'feat/x'] });
  expect(bad, 2, /--pr must be a pull request number/, 'usage');
  assert.equal(bad.calls.length, 0, 'a usage error reads nothing');
  expect(watch(world(green()), { args: [] }), 0, /settled/, 'the pull request of the current branch');
  expect(watch(world(green()), { args: [], open: false }), 3, /open pull request/, 'no pull request');
  for (const origin of ['git@ssh.dev.azure.com:v3/acme/proj/repo', 'https://acme.visualstudio.com/proj/_git/repo']) expect(watch(world(green()), { origin }), 0, /settled/, origin);
});

test('TEST-9887 every az call passes the Windows launcher', async () => {
  const { azSpawnSpec, createAdapter } = await import('../../../.aai/scripts/lib/platform-adapter.mjs');
  const { azureChecksReader } = await import('../../../.aai/scripts/lib/azure-checks.mjs');
  const state = { polls: 0, refs: 0, worlds: [world({ ...green(), statuses: [prStatus(1, 'scan', 'succeeded', 2)] })] };
  let calls = 0;
  const runner = (cmd, argv, options) => {
    assert.deepEqual(argv.slice(0, 4), ['/d', '/s', '/c', 'az']);
    assert.equal(options.env.NoDefaultCurrentDirectoryInExePath, '1');
    assert.equal(azSpawnSpec(argv.slice(4), 'win32').refused, undefined, JSON.stringify(argv));
    calls += 1;
    return answer(state, argv.slice(4));
  };
  const read = azureChecksReader({ release: createAdapter('azure', { cwd: repoDir(WEB), runner, hostPlatform: 'win32' }).release, pr: 7 });
  assert.deepEqual(read().checks.map((c) => `${c.name}:${c.bucket}`), ['unit tests:pass', 'ci/scan:pass']);
  assert.ok(calls >= 9, `calls ${calls}`);
});

test('TEST-9888 GitHub and other hosts answer as before', SHEBANG, () => {
  const gh = (conclusion) => `#!${process.execPath}
const a = process.argv.slice(2), sha = 'a'.repeat(40), out = (x) => console.log(JSON.stringify(x));
if (a[0] === 'pr' && a[1] === 'view') out({ headRefOid: sha, url: 'https://github.com/acme/repo/pull/7', number: 7, baseRefName: 'main' });
else if (a[0] === 'api' && a.some((x) => x.includes('/check-runs'))) out([{ total_count: 1, check_runs: [{ id: 1, name: 'unit', head_sha: sha, status: 'completed', conclusion: '${conclusion}', started_at: '2026-10-27T00:00:00Z', details_url: 'x' }] }]);
else if (a[0] === 'api' && a.some((x) => x.includes('/actions/runs?'))) out([{ total_count: 1, workflow_runs: [{ id: 1, head_sha: sha, workflow_id: 1, event: 'pull_request', status: 'completed', conclusion: '${conclusion}', created_at: '2026-10-27T00:00:00Z' }] }]);
else if (a[0] === 'api' && a.at(-1).endsWith('/branches/main')) out({ protected: false });
else if (a[0] === 'api') out([[]]);
`;
  const origin = 'https://github.com/acme/repo.git';
  const exact = (r, status, stdout, stderr) => assert.deepEqual([r.status, r.stdout, r.stderr, r.calls.length], [status, stdout, stderr, 0]);
  exact(watch(world(), { origin, gh: gh('success') }), 0, 'watch-ci: 1 check(s) — 0 pending, 0 failed\nwatch-ci: settled — all 1 check(s) passed (1 pass, 0 skipped)\n', '');
  exact(watch(world(), { origin, gh: gh('failure') }), 5, 'watch-ci: 1 check(s) — 0 pending, 1 failed\n', 'watch-ci: FAILED — unit\n');
  exact(watch(world(), { origin }), 3, '', 'watch-ci: degraded — gh not found on PATH\n');
  exact(watch(world(), { origin: 'https://gitlab.com/acme/repo.git', gh: gh('success') }), 3, '', 'watch-ci: degraded — origin remote is not a github.com URL — gh pr checks is GitHub-only\n');
});

test('TEST-9889 the PR ceremony, the product doc and the changelog name the Azure watch', () => {
  const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8').replace(/\r\n/g, '\n').replace(/\s+/g, ' ');
  assert.match(read('.aai/SKILL_PR.prompt.md'), /On GitHub or Azure, run `node \.aai\/scripts\/watch-ci\.mjs --pr <verified-n>` before step 5d/);
  const doc = read('docs/product/platform-portable-pr.md');
  assert.match(doc, /## CI watch on Azure DevOps/);
  assert.match(doc, /simulated answers, not against a real Azure DevOps project/);
  assert.equal(fs.readFileSync(path.join(ROOT, 'CHANGELOG.md'), 'utf8').split(/\r?\n/).filter((l) => /^## \[(?:unreleased|v[^\]]+)\] — feat: watch-ci waits for the checks of an Azure DevOps pull request/.test(l)).length, 1);
});

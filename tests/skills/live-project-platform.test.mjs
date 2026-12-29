import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { mergeProjectPr, readProjectPr } from '../../.aai/scripts/lib/live-project-platform.mjs';

const head = 'a'.repeat(40);
const otherHead = 'b'.repeat(40);
const commit = 'c'.repeat(40);
const wrongCommit = 'd'.repeat(40);
const number = 42;
const url = `https://github.com/acme/project/pull/${number}`;

function provider(t, options = {}) {
  const root = mkdtempSync(join(tmpdir(), 'aai-platform fixture '));
  t.after(() => rmSync(root, { force: true, recursive: true }));
  const calls = [];
  const repo = options.repo ?? 'git@github.com:ACME/project.git';
  let state = options.state ?? 'OPEN';
  let currentHead = options.head ?? head;
  const ok = data => ({ status: 0, stdout: JSON.stringify(data), stderr: '' });
  const run = async (cwd, executable, args, execOptions) => {
    assert.equal(cwd, root);
    calls.push({ executable, args, options: execOptions });
    if (executable === 'git') {
      assert.deepEqual(args, ['remote', 'get-url', 'origin']);
      return { status: 0, stdout: `${repo}\n` };
    }
    if (executable === 'gh' && args[0] === 'repo') return ok({ url: options.defaultRepo ?? 'https://github.com/acme/project' });
    if (executable === 'gh' && args[1] === 'view') {
      assert.deepEqual(args.slice(0, 5), ['pr', 'view', '42', '--repo', 'github.com/acme/project']);
      return ok({
        number, url, state, headRefOid: currentHead, headRefName: options.headBranch ?? 'feat/x', baseRefName: 'main', reviewDecision: 'APPROVED',
        statusCheckRollup: [{ name: 'CI before merge', status: 'COMPLETED', conclusion: 'SUCCESS' }],
        mergeCommit: state === 'MERGED' ? { oid: commit } : null,
      });
    }
    if (executable === process.execPath && args[0] === join(root, '.aai', 'scripts', 'ci-metrics.mjs')) {
      if (options.ciFails === 'reject') throw new Error('spawn failed');
      if (options.ciFails) return { status: options.ciFails, stdout: '', stderr: '' };
      return new Promise(() => {});
    }
    if (executable === process.execPath) {
      assert.equal(args[0], join(root, '.aai', 'scripts', 'merge-cleanup.mjs'));
      if (options.preflightDone) { state = 'MERGED'; return { status: 0, stdout: '', stderr: '' }; }
      assert.deepEqual(args.slice(1, 8), ['preflight', '--pr', '42', '--expect-head', head, '--directed-by', 'human']);
      assert.deepEqual(args.slice(10), ['--origin', root, '--json']);
      assert.equal(execOptions.repo, 'github.com/acme/project');
      if (options.refuse) return { status: 3, stdout: 'REFUSE review_unresolved one unresolved thread\n', stderr: '' };
      return {
        status: 10,
        stdout: JSON.stringify({
          ready: true, pr: number, head,
          command: `AAI_OPERATOR_MERGE=1 gh pr merge 42 --squash --match-head-commit ${options.commandHead ?? head}`,
        }),
        stderr: '',
      };
    }
    if (executable === 'gh' && args[1] === 'merge') {
      assert.deepEqual(args, ['pr', 'merge', '42', '--squash', '--match-head-commit', head]);
      assert.equal(execOptions.operator, true);
      assert.equal(execOptions.repo, 'github.com/acme/project');
      if (!options.pending) state = 'MERGED';
      currentHead = options.headAfter ?? currentHead;
      return ok({});
    }
    if (executable === 'gh' && args[0] === 'run') {
      assert.deepEqual(args.slice(0, 10), ['run', 'list', '--repo', 'github.com/acme/project', '--commit', commit, '--branch', 'main', '--event', 'push']);
      return ok([
        { name: 'review run', headSha: head, headBranch: 'main', event: 'pull_request', status: 'completed', conclusion: 'success' },
        { name: 'another push', headSha: wrongCommit, headBranch: 'main', event: 'push', status: 'completed', conclusion: 'success' },
        { name: 'exact push', headSha: commit, headBranch: 'main', event: 'push', status: 'completed', conclusion: 'failure' },
      ]);
    }
    assert.fail(`unexpected command ${executable} ${args.join(' ')}`);
  };
  // The host's side of a queued merge.
  const host = { merge: () => { state = 'MERGED'; }, push: value => { currentHead = value; } };
  return { root, run, calls, host };
}

test('PR status is bound to the project origin and rejects foreign links before contacting GitHub', async t => {
  const { root, run, calls } = provider(t);
  await assert.rejects(readProjectPr(root, { number, url: 'https://github.com/elsewhere/project/pull/42' }, { run }), /nepatří/);
  assert.deepEqual(calls.map(call => call.executable), ['git']);
  const pr = await readProjectPr(root, { number, url }, { run });
  assert.equal(pr.head, head);
  assert.equal(pr.checks.status, 'passed');
  assert.equal(pr.postMergeCi, null);
});

test('stale head, unresolved review and a mismatched preflight command each prevent any merge write', async t => {
  for (const [options, reason] of [
    [{ head: otherHead }, /Commit PR se změnil/],
    [{ refuse: true }, /REFUSE review_unresolved one unresolved thread/],
    [{ commandHead: otherHead }, /Potvrzený příkaz/],
    [{ defaultRepo: 'https://github.com/elsewhere/project' }, /Výchozí repozitář/],
  ]) {
    const { root, run, calls } = provider(t, options);
    await assert.rejects(mergeProjectPr(root, { number, url, head }, { run }), reason);
    assert.equal(calls.some(call => call.executable === 'gh' && call.args[1] === 'merge'), false);
  }
});

test('one reviewed merge trusts only push CI on the exact merge commit, not the PR checks', async t => {
  const { root, run, calls } = provider(t);
  const result = await mergeProjectPr(root, { number, url, head }, { run });
  assert.equal(result.state, 'MERGED');
  assert.equal(result.mergeCommit, commit);
  assert.equal(result.checks.status, 'passed');
  assert.equal(result.postMergeCi.status, 'failed');
  assert.equal(result.postMergeCi.commit, commit);
  assert.deepEqual(result.postMergeCi.runs.map(item => item.name), ['exact push']);
  assert.equal(calls.filter(call => call.executable === 'gh' && call.args[1] === 'merge').length, 1);
});

const ciCalls = calls => calls.filter(call => call.executable === process.execPath && call.args[0].endsWith('ci-metrics.mjs'));

async function captureStderr(work) {
  const lines = [];
  const original = process.stderr.write;
  process.stderr.write = chunk => { lines.push(String(chunk)); return true; };
  try { return { result: await work(), lines }; } finally { process.stderr.write = original; }
}

test('a confirmed merge starts the CI recorder without waiting for it', async t => {
  for (const [options, ref] of [[{}, 'x'], [{ headBranch: 'solo' }, 'solo'], [{ preflightDone: true }, 'x']]) {
    const { root, run, calls } = provider(t, options);
    const result = await mergeProjectPr(root, { number, url, head }, { run });
    assert.equal(result.state, 'MERGED');
    const recorder = ciCalls(calls);
    assert.equal(recorder.length, 1);
    assert.deepEqual(recorder[0].args, [join(root, '.aai', 'scripts', 'ci-metrics.mjs'),
      'record', '--pr', '42', '--ref', ref, '--repo', 'acme/project']);
    assert.equal(recorder[0].options.repo, 'github.com/acme/project');
  }
});

test('the idempotent re-read of an already merged PR starts no CI recorder', async t => {
  const { root, run, calls } = provider(t, { state: 'MERGED' });
  const result = await mergeProjectPr(root, { number, url, head }, { run });
  assert.equal(result.state, 'MERGED');
  assert.equal(ciCalls(calls).length, 0);
});

test('a failing CI recorder prints one WARNING and leaves the merge result alone', async t => {
  for (const ciFails of [1, 'reject']) {
    const { root, run } = provider(t, { ciFails });
    const { result, lines } = await captureStderr(async () => {
      const merged = await mergeProjectPr(root, { number, url, head }, { run });
      await new Promise(resolve => setImmediate(resolve));
      return merged;
    });
    assert.equal(result.state, 'MERGED');
    assert.equal(result.mergeCommit, commit);
    const warnings = lines.filter(line => line.startsWith('aai-live: WARNING ci-metrics record for PR #42 did not complete ('));
    assert.equal(warnings.length, 1);
  }
});

test('queued merge reports the open state and refuses a second write for the same head', async t => {
  const { root, run, calls } = provider(t, { pending: true });
  const result = await mergeProjectPr(root, { number, url, head }, { run });
  assert.equal(result.state, 'OPEN');
  assert.equal(result.mergePending, true);
  assert.equal(result.postMergeCi, null);
  await assert.rejects(mergeProjectPr(root, { number, url, head }, { run }), /ještě nepotvrdil/);
  assert.equal(calls.filter(call => call.executable === 'gh' && call.args[1] === 'merge').length, 1);
});

test('live-reliability TEST-009: a merge GitHub confirms on a later read starts the CI recorder once', async t => {
  // Another case of this file may have left this PR's merge pending; a read with another head forgets it.
  const other = provider(t);
  other.host.push(otherHead);
  await readProjectPr(other.root, { number, url }, { run: other.run });
  const queued = async options => {
    const fake = provider(t, { pending: true, ...options });
    assert.equal((await mergeProjectPr(fake.root, { number, url, head }, { run: fake.run })).mergePending, true);
    assert.equal((await readProjectPr(fake.root, { number, url }, { run: fake.run })).mergePending, true);
    assert.equal(ciCalls(fake.calls).length, 0, 'nothing is merged yet');
    return fake;
  };
  const read = await queued();
  read.host.merge();
  const [first, second] = await Promise.all([1, 2].map(() => readProjectPr(read.root, { number, url }, { run: read.run })));
  assert.deepEqual([first.state, second.state], ['MERGED', 'MERGED']);
  await readProjectPr(read.root, { number, url }, { run: read.run });
  await mergeProjectPr(read.root, { number, url, head }, { run: read.run });
  assert.equal(ciCalls(read.calls).length, 1);
  assert.deepEqual(ciCalls(read.calls)[0].args.slice(1), ['record', '--pr', '42', '--ref', 'x', '--repo', 'acme/project']);

  // A second click instead of a read meets the same merge.
  const click = await queued();
  click.host.merge();
  await mergeProjectPr(click.root, { number, url, head }, { run: click.run });
  assert.equal(ciCalls(click.calls).length, 1);

  // Another head was merged: not the merge this panel asked for.
  const foreign = await queued();
  foreign.host.push(otherHead);
  foreign.host.merge();
  await readProjectPr(foreign.root, { number, url }, { run: foreign.run });
  assert.equal(ciCalls(foreign.calls).length, 0);
});

test('Azure fails closed before dispatching a GitHub action', async t => {
  const { root, run, calls } = provider(t, { repo: 'https://dev.azure.com/org/proj/_git/repo' });
  await assert.rejects(mergeProjectPr(root, { number, head }, { run }), /GitHubu/);
  assert.deepEqual(calls.map(call => call.executable), ['git']);
});

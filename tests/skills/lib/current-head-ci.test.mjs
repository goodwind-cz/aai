import test from 'node:test';
import {readCurrentChecks} from '../../../.aai/scripts/lib/github-checks.mjs';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const head = 'a'.repeat(40);

function run(exe, args, cwd, env = {}) {
  const childEnv = {...process.env, AAI_GIT_WRITE: '1', ...env};
  delete childEnv.NODE_TEST_CONTEXT;
  return spawnSync(exe, args, {
    cwd, encoding: 'utf8', env: childEnv, timeout: 120000, maxBuffer: 8 * 1024 * 1024
  });
}

function git(dir, ...args) {
  const r = run('git', args, dir);
  assert.equal(r.status, 0, r.stderr);
  return r.stdout;
}

function put(dir, file, text) {
  fs.mkdirSync(path.dirname(path.join(dir, file)), {recursive: true});
  fs.writeFileSync(path.join(dir, file), text);
}

function fixture(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-current-head-ci-'));
  t.after(() => fs.rmSync(dir, {recursive: true, force: true}));
  git(dir, 'init', '-b', 'main');
  git(dir, 'config', 'user.email', 'fixture@example.invalid');
  git(dir, 'config', 'user.name', 'Fixture');
  put(dir, 'README.md', 'fixture\n');
  git(dir, 'add', '.');
  git(dir, 'commit', '-m', 'fixture');
  return dir;
}

function checkRun(id, conclusion = 'success', sha = head, app = {id: 1, slug: 'github-actions'}) {
  return {
    id,
    name: 'aggregate',
    head_sha: sha,
    status: conclusion === 'pending' ? 'in_progress' : 'completed',
    conclusion: conclusion === 'pending' ? null : conclusion,
    started_at: `2026-10-27T00:00:${String(id).padStart(2, '0')}Z`,
    details_url: `https://github.com/test/repo/actions/runs/${id}/job/${id}`,
    app
  };
}

function transport(t, checks, opts = {}) {
  const dir = fixture(t);
  const bin = path.join(dir, 'bin');
  fs.mkdirSync(bin);
  git(dir, 'remote', 'add', 'origin', 'https://github.com/test/repo.git');
  const data = {head, checks, ...opts};
  put(dir, 'transport.json', JSON.stringify(data));
  put(dir, 'bin/gh', `#!/usr/bin/env node
const fs=require('fs'),p=${JSON.stringify(path.join(dir, 'transport.json'))},d=JSON.parse(fs.readFileSync(p)),a=process.argv.slice(2);fs.appendFileSync(${JSON.stringify(path.join(dir, 'calls.jsonl'))},JSON.stringify(a)+'\\n');const out=x=>console.log(JSON.stringify(x));const runsOf=()=>[...new Set((d.checks||[]).concat((d.pages||[]).flatMap(q=>q.check_runs||[])).map(c=>Number((/actions\\/runs\\/(\\d+)/.exec(c.details_url||'')||[])[1])).filter(Boolean))].map(id=>({id,head_sha:d.head,workflow_id:id,event:'pull_request',status:'completed',conclusion:'success',created_at:new Date(Date.UTC(2026,9,27,0,0,id%1000)).toISOString(),...(d.workflows?.[id]||{})}));const denied=(m)=>{console.error('gh: refused (HTTP '+m+')');process.exit(1);};if(a[0]==='--version'){console.log('fixture gh');process.exit(0);}if(a[0]==='pr'&&a[1]==='view'){d.views=(d.views||0)+1;fs.writeFileSync(p,JSON.stringify(d));out({headRefOid:d.move&&d.views>1?'b'.repeat(40):d.head,url:'https://github.com/test/repo/pull/1',number:d.number??1,baseRefName:'main'});}else if(a[0]==='pr'&&a[1]==='checks'){if(d.transportFail){console.error('fixture network error');process.exit(42);}out(d.required||[{name:'aggregate',bucket:'pass',link:'x'}]);}else if(a[0]==='api'&&a.some(x=>x.includes('/annotations'))){const id=a.find(x=>x.includes('/annotations')).split('/').at(-2);if(d.annotationError){console.error('HTTP 403');process.exit(1);}if(d.annotationMalformed){console.log('{bad');}else out(d.annotations?.[id]??[[]]);}else if(a[0]==='api'&&a.some(x=>x.includes('/actions/jobs/'))){const id=a.find(x=>x.includes('/actions/jobs/')).split('/').pop();if(d.jobError){console.error('HTTP 403');process.exit(1);}out(d.jobs?.[id]??{});}else if(a[0]==='api'&&a.some(x=>x.includes('/check-runs'))){if(d.transportFail){console.error('fixture network error');process.exit(42);}if(d.checkSeq){d.crn=(d.crn||0)+1;fs.writeFileSync(p,JSON.stringify(d));const c=d.checkSeq[Math.min(d.crn,d.checkSeq.length)-1];out([{total_count:c.length,check_runs:c}]);}else out(d.malformed?{}:(d.pages||[{total_count:d.checks.length,check_runs:d.checks}]));}else if(a[0]==='api'&&a.some(x=>x.includes('/actions/runs?head_sha='))){let l=d.runList||runsOf();if(d.runSeq){d.rn=(d.rn||0)+1;fs.writeFileSync(p,JSON.stringify(d));l=d.runSeq[Math.min(d.rn,d.runSeq.length)-1];}out(d.runPages||[{total_count:l.length,workflow_runs:l}]);}else if(a[0]==='api'&&a.at(-1)==='repos/test/repo/branches/main'){if(d.branchError)denied(d.branchError);const c=d.contexts;out(d.branch||(c?{protected:true,protection:{required_status_checks:{enforcement_level:'everyone',contexts:c}}}:{protected:false}));}else if(a[0]==='api'&&a.at(-1).startsWith('repos/test/repo/rules/branches/main')){if(d.rulesError)denied(d.rulesError);out([d.rules||[]]);}else if(a[0]==='api'&&a.some(x=>x.includes('/actions/runs/'))){const id=Number(a.find(x=>x.includes('/actions/runs/')).split('/').pop());if(d.workflowSeq?.[id]){d.wfn=d.wfn||{};d.wfn[id]=(d.wfn[id]||0)+1;fs.writeFileSync(p,JSON.stringify(d));const q=d.workflowSeq[id];out(q[Math.min(d.wfn[id],q.length)-1]);}else out(d.workflows?.[id]||d.workflow||{id,head_sha:d.head,created_at:new Date(Date.UTC(2026,9,27,0,0,id)).toISOString()});}else if(a[0]==='api'&&a.some(x=>x.includes('/statuses'))){out(d.statusPages||[[]]);}else{console.error('unexpected '+a.join(' '));process.exit(90);}`);
  fs.chmodSync(path.join(bin, 'gh'), 0o755);
  return {
    dir,
    env: {PATH: bin + path.delimiter + process.env.PATH},
    data: path.join(dir, 'transport.json')
  };
}

function watcher(f, required = false, wait = '0.03') {
  return run(process.execPath, [
    path.join(root, '.aai/scripts/watch-ci.mjs'),
    '--pr', '1',
    ...(required ? [required === true ? '--required' : required] : []),
    '--interval-seconds', '0.01',
    '--max-wait-seconds', wait
  ], f.dir, f.env);
}

function releaseReader(f, expected = head) {
  return run(process.execPath, [
    '--input-type=module',
    '-e',
    `import {readReleaseRequiredChecks} from ${JSON.stringify('file://' + path.join(root, '.aai/scripts/release-finish.mjs'))};try{console.log(JSON.stringify(readReleaseRequiredChecks({pr:1,repo:'test/repo',head:${JSON.stringify(expected)},cwd:${JSON.stringify(f.dir)}})));}catch(e){console.error(e.message);process.exit(20);}`
  ], f.dir, f.env);
}

test('TEST-001 watch and release select newer pending/success over failed cancelled run', t => {
  for (const conclusion of ['success', 'pending']) {
    const f = transport(t, [checkRun(2, conclusion), checkRun(1, 'cancelled')]);
    let r = watcher(f, true);
    assert.equal(r.status, conclusion === 'success' ? 0 : 3, r.stdout + r.stderr);
    if (conclusion === 'pending') assert.match(r.stdout + r.stderr, /pending/);
    r = releaseReader(f);
    assert.equal(r.status, 0, r.stderr);
    const checks = JSON.parse(r.stdout);
    assert.equal(checks.length, 1);
    assert.equal(checks[0].bucket, conclusion === 'success' ? 'pass' : 'pending');
  }
});

test('TEST-001 queued rerun without started_at still supersedes old failure', t => {
  const queued = {...checkRun(3, 'pending'), started_at: null, details_url: 'https://github.com/test/repo/actions/runs/7/job/3'};
  const older = {...checkRun(2, 'failure'), details_url: 'https://github.com/test/repo/actions/runs/7/job/2'};
  const f = transport(t, [older, queued], {workflow: {head_sha: head, created_at: '2026-10-27T00:00:00Z'}});
  const watched = watcher(f, true);
  assert.equal(watched.status, 3, watched.stdout + watched.stderr);
  assert.match(watched.stdout + watched.stderr, /pending/);
  const released = releaseReader(f);
  assert.equal(released.status, 0, released.stderr);
  assert.equal(JSON.parse(released.stdout)[0].bucket, 'pending');
});

test('TEST-002 failures mixed heads paging required filters and malformed transport fail closed', t => {
  let f = transport(t, [checkRun(2, 'failure'), checkRun(1)]);
  assert.equal(watcher(f).status, 5);
  assert.equal(JSON.parse(releaseReader(f).stdout)[0].bucket, 'fail');
  f = transport(t, [checkRun(1), checkRun(2, 'success', 'b'.repeat(40))]);
  assert.notEqual(watcher(f).status, 0);
  assert.notEqual(releaseReader(f).status, 0);
  f = transport(t, [checkRun(1)], {move: true});
  assert.notEqual(watcher(f).status, 0);
  f = transport(t, [], {
    pages: [
      {total_count: 2, check_runs: [checkRun(1, 'failure')]},
      {total_count: 2, check_runs: [checkRun(2)]}
    ]
  });
  assert.equal(watcher(f).status, 0);
  assert.equal(releaseReader(f).status, 0);
  const calls = fs.readFileSync(path.join(f.dir, 'calls.jsonl'), 'utf8');
  assert.match(calls, /--paginate/);
  assert.match(calls, /--slurp/);
  f = transport(t, [checkRun(1), {...checkRun(2, 'failure'), name: 'optional'}]);
  assert.equal(watcher(f, true).status, 0);
  assert.equal(watcher(f).status, 5);
  for (const opts of [
    {malformed: true},
    {transportFail: true},
    {pages: [{total_count: 2, check_runs: [checkRun(1)]}]},
    {workflow: {head_sha: head, created_at: null}}
  ]) {
    f = transport(t, [checkRun(1)], opts);
    assert.notEqual(watcher(f).status, 0);
    assert.notEqual(releaseReader(f).status, 0);
  }
  f = transport(t, [checkRun(1)]);
  assert.notEqual(releaseReader(f, 'b'.repeat(40)).status, 0);
  f = transport(t, [], {
    required: [{name: 'legacy', bucket: 'pass'}],
    statusPages: [[
      {id: 2, context: 'legacy', state: 'success', sha: head, created_at: '2026-10-27T00:00:02Z', target_url: 'https://example.invalid'}
    ], [
      {id: 1, context: 'legacy', state: 'failure', sha: head, created_at: '2026-10-27T00:00:01Z'}
    ]]
  });
  assert.equal(watcher(f, true).status, 0);
});

test('TEST-002 refuses repeated pagination and inconsistent PR identity', t => {
  for (const options of [
    {pages: [{total_count: 2, check_runs: [checkRun(1)]}, {total_count: 2, check_runs: [checkRun(1)]}]},
    {number: 2},
    {statusPages: [[{id: 1, context: 'legacy', state: 'success', created_at: '2026-10-27T00:00:00Z'}], [{id: 1, context: 'legacy', state: 'success', created_at: '2026-10-27T00:00:00Z'}]]}
  ]) {
    const f = transport(t, [checkRun(1)], options);
    assert.notEqual(watcher(f).status, 0);
    assert.notEqual(releaseReader(f).status, 0);
  }
});

test('TEST-002 one authoritative ordering is invariant across every response permutation', t => {
  const checks = [
    {...checkRun(3, 'pending'), started_at: null, details_url: 'https://github.com/test/repo/actions/runs/1/job/3'},
    {...checkRun(2), started_at: '2026-10-27T10:00:10Z', details_url: 'https://github.com/test/repo/actions/runs/1/job/2'},
    {...checkRun(4, 'failure'), started_at: '2026-10-27T10:00:05Z', details_url: 'https://github.com/test/repo/actions/runs/2/job/4'}
  ];
  const workflows = {
    1: {id: 1, head_sha: head, created_at: '2026-10-27T10:00:01Z'},
    2: {id: 2, head_sha: head, created_at: '2026-10-27T10:00:02Z'}
  };
  for (const order of [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]) {
    const f = transport(t, order.map(i => checks[i]), {workflows});
    const watched = watcher(f, true);
    assert.equal(watched.status, 5, watched.stdout + watched.stderr);
    const released = releaseReader(f);
    assert.equal(released.status, 0, released.stderr);
    const selected = JSON.parse(released.stdout)[0];
    assert.equal(selected.id, 4);
    assert.equal(selected.bucket, 'fail');
  }
  const queued = {...checkRun(200, 'pending'), started_at: null, details_url: 'https://github.com/test/repo/actions/runs/200/job/200'};
  const lateOld = {...checkRun(100, 'failure'), started_at: '2026-10-27T10:05:00Z', details_url: 'https://github.com/test/repo/actions/runs/100/job/100'};
  const created = {
    100: {id: 100, head_sha: head, created_at: '2026-10-27T10:00:00Z'},
    200: {id: 200, head_sha: head, created_at: '2026-10-27T10:04:00Z'}
  };
  for (const rows of [[lateOld, queued], [queued, lateOld]]) {
    const f = transport(t, rows, {workflows: created});
    const watched = watcher(f, true);
    assert.equal(watched.status, 3, watched.stdout + watched.stderr);
    assert.match(watched.stdout + watched.stderr, /pending/);
    const released = releaseReader(f);
    assert.equal(released.status, 0, released.stderr);
    assert.equal(JSON.parse(released.stdout)[0].id, 200);
  }
});

test('TEST-002 refuses same-name checks from different apps instead of picking the newer foreign provider', t => {
  const requiredApp = checkRun(1, 'failure', head, {id: 10, slug: 'required-app'});
  const foreignNewer = checkRun(2, 'success', head, {id: 20, slug: 'foreign-app'});
  foreignNewer.details_url = 'https://github.com/test/repo/actions/runs/2/job/2';
  const f = transport(t, [requiredApp, foreignNewer], {
    required: [{name: 'aggregate', bucket: 'pass'}]
  });
  assert.notEqual(watcher(f, true).status, 0);
  assert.notEqual(releaseReader(f).status, 0);
  const err = releaseReader(f).stderr + releaseReader(f).stdout;
  assert.match(err, /ambiguous check name across apps/);
});

test('TEST-003 captured historical current-head reruns from PR 504', t => {
  const history = JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/release-first-pr504.json')));
  assert.match(history.provenance.url, /pull\/504/);
  assert.equal(history.checks.length, 2);
  const f = transport(t, history.checks, {
    head: history.head,
    required: [{name: history.checks[0].name, bucket: 'pass'}]
  });
  assert.equal(watcher(f, true).status, 0);
  assert.equal(releaseReader(f, history.head).status, 0);
});

test('TEST-004 profile suite ownership product and release notes for current-head reader', () => {
  const profiles = fs.readFileSync(path.join(root, '.aai/system/PROFILES.yaml'), 'utf8');
  const map = fs.readFileSync(path.join(root, 'tests/skills/suite-map.yaml'), 'utf8');
  for (const f of ['.aai/scripts/lib/github-checks.mjs', '.aai/scripts/lib/release-rollup.mjs']) {
    assert.equal(profiles.split(f).length - 1, 1, f);
    assert.ok(map.includes(f), f);
  }
  assert.match(map, /  aai-current-head-ci:/);
  const product = fs.readFileSync(path.join(root, 'docs/product/release-command-finish.md'), 'utf8');
  assert.match(product, /newest/);
  assert.match(fs.readFileSync(path.join(root, 'CHANGELOG.md'), 'utf8'), /current(?: |-)?head|newest run/i);
});

const CANCEL_ID = 10;
const SIBLING_ID = 20;
const WF = 5;

function jobCheck(id, runId, conclusion, name = 'aggregate') {
  return {
    ...checkRun(id, conclusion),
    name,
    started_at: `2026-10-27T00:00:${String(id).padStart(2, '0')}Z`,
    details_url: `https://github.com/test/repo/actions/runs/${runId}/job/${id}`
  };
}

function runObj(id, over = {}) {
  return {
    id,
    head_sha: head,
    workflow_id: WF,
    event: 'pull_request',
    status: 'completed',
    conclusion: 'success',
    created_at: `2026-10-27T00:00:${String(id).padStart(2, '0')}Z`,
    html_url: `https://github.com/test/repo/actions/runs/${id}`,
    ...over
  };
}

function runFixture(t, checks, runs, opts = {}) {
  const workflows = {};
  for (const r of runs) workflows[r.id] = r;
  return transport(t, checks, {workflows, runList: runs, ...opts});
}

function rewrite(f, patch) {
  const d = JSON.parse(fs.readFileSync(f.data, 'utf8'));
  fs.writeFileSync(f.data, JSON.stringify({...d, ...patch}));
}

function callLog(f) {
  const p = path.join(f.dir, 'calls.jsonl');
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
}

function releaseBucket(f) {
  const r = releaseReader(f);
  assert.equal(r.status, 0, r.stderr);
  return JSON.parse(r.stdout);
}

test('TEST-2701 superseded cancelled run stays pending until the newer run registers the check', t => {
  const cancelled = runObj(CANCEL_ID, {conclusion: 'cancelled'});
  const sibling = runObj(SIBLING_ID, {status: 'in_progress', conclusion: null});
  const f = runFixture(t, [jobCheck(1, CANCEL_ID, 'failure')], [cancelled, sibling]);
  let w = watcher(f, true);
  assert.equal(w.status, 3, w.stdout + w.stderr);
  assert.match(w.stdout + w.stderr, /pending/);
  const rel = releaseBucket(f);
  assert.equal(rel.length, 1);
  assert.equal(rel[0].bucket, 'pending');
  assert.match(callLog(f), /actions\/runs\?head_sha=/);
  rewrite(f, {
    checks: [jobCheck(1, CANCEL_ID, 'failure'), jobCheck(2, SIBLING_ID, 'success')],
    runList: [cancelled, runObj(SIBLING_ID)],
    workflows: {[CANCEL_ID]: cancelled, [SIBLING_ID]: runObj(SIBLING_ID)}
  });
  w = watcher(f, true);
  assert.equal(w.status, 0, w.stdout + w.stderr);
  assert.equal(releaseBucket(f)[0].bucket, 'pass');
});

test('TEST-2702 replay of PR 515 never reports the cancelled run as failed', t => {
  // Only the repository slug is retargeted to the stub repo; run, job and check identities stay as captured.
  const fx = JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/watch-ci-pr515.json'), 'utf8').split('goodwind-cz/aai/actions').join('test/repo/actions'));
  assert.match(fx.provenance.url, /pull\/515/);
  assert.equal(fx.phases.length, 2);
  const names = fx.required.map(c => c.name);
  const f = transport(t, fx.phases[0].checks, {
    head: fx.head,
    required: fx.required,
    workflows: fx.phases[0].workflows,
    runList: fx.phases[0].runList
  });
  let w = watcher(f, true);
  assert.equal(w.status, 3, w.stdout + w.stderr);
  assert.match(w.stdout + w.stderr, /pending/);
  let rel = JSON.parse(run(process.execPath, [
    '--input-type=module', '-e',
    `import {readCurrentChecks} from ${JSON.stringify('file://' + path.join(root, '.aai/scripts/lib/github-checks.mjs'))};console.log(JSON.stringify(readCurrentChecks({pr:1,repo:'test/repo',required:true,cwd:${JSON.stringify(f.dir)}}).checks));`
  ], f.dir, f.env).stdout);
  assert.deepEqual(rel.map(c => c.name).sort(), [...names].sort());
  for (const c of rel) assert.equal(c.bucket, /^doc-numbering/.test(c.name) ? 'pass' : 'pending', c.name);
  rewrite(f, {
    checks: fx.phases[1].checks,
    workflows: fx.phases[1].workflows,
    runList: fx.phases[1].runList
  });
  w = watcher(f, true);
  assert.equal(w.status, 0, w.stdout + w.stderr);
});

test('TEST-2703 cancelled run keeps its own bucket without a same-workflow same-event newer sibling', t => {
  const cancelled = runObj(CANCEL_ID, {conclusion: 'cancelled'});
  const arms = [
    ['no sibling', [jobCheck(1, CANCEL_ID, 'failure')], [cancelled]],
    ['newer run of another event', [jobCheck(1, CANCEL_ID, 'failure')], [cancelled, runObj(SIBLING_ID, {event: 'push', status: 'in_progress', conclusion: null})]],
    ['newer run of another workflow', [jobCheck(1, CANCEL_ID, 'failure')], [cancelled, runObj(SIBLING_ID, {workflow_id: 99, status: 'in_progress', conclusion: null})]],
    ['older run failed, in-progress sibling', [jobCheck(1, CANCEL_ID, 'failure')], [runObj(CANCEL_ID, {conclusion: 'failure'}), runObj(SIBLING_ID, {status: 'in_progress', conclusion: null})]]
  ];
  for (const [label, checks, runs] of arms) {
    const f = runFixture(t, checks, runs);
    const w = watcher(f, true);
    assert.equal(w.status, 5, `${label}: ${w.stdout}${w.stderr}`);
    assert.match(w.stdout + w.stderr, /aggregate/, label);
    assert.ok(['fail', 'cancel'].includes(releaseBucket(f)[0].bucket), label);
  }
});

test('TEST-2704 malformed or contradictory workflow-run list refuses closed', t => {
  const cancelled = runObj(CANCEL_ID, {conclusion: 'cancelled'});
  const sibling = runObj(SIBLING_ID, {status: 'in_progress', conclusion: null});
  const checks = [jobCheck(1, CANCEL_ID, 'failure')];
  const arms = {
    malformed: {runPages: {}},
    'short pagination': {runPages: [{total_count: 3, workflow_runs: [cancelled, sibling]}]},
    'repeated run id': {runPages: [{total_count: 3, workflow_runs: [cancelled, sibling]}, {total_count: 3, workflow_runs: [sibling]}]},
    'run for another head': {runPages: [{total_count: 2, workflow_runs: [cancelled, {...sibling, head_sha: 'b'.repeat(40)}]}]},
    'bad workflow_id': {runPages: [{total_count: 2, workflow_runs: [cancelled, {...sibling, workflow_id: 0}]}]},
    'bad created_at': {runPages: [{total_count: 2, workflow_runs: [cancelled, {...sibling, created_at: 'nope'}]}]},
    'completed sibling without the required check': {runList: [cancelled, runObj(SIBLING_ID)]}
  };
  for (const [label, opts] of Object.entries(arms)) {
    const f = runFixture(t, checks, [cancelled, sibling], opts);
    const w = watcher(f, true);
    assert.equal(w.status, 3, `${label}: ${w.stdout}${w.stderr}`);
    assert.match(w.stdout + w.stderr, /degraded/i, label);
    const r = releaseReader(f);
    assert.equal(r.status, 20, `${label}: ${r.stdout}${r.stderr}`);
  }
});

test('TEST-2705 the workflow-run list request lives in one file and is read lazily', t => {
  const hits = [];
  const walk = dir => {
    for (const e of fs.readdirSync(dir, {withFileTypes: true})) {
      const p = path.join(dir, e.name);
      if (e.isDirectory()) walk(p);
      else if (fs.readFileSync(p, 'utf8').includes('actions/runs?head_sha')) hits.push(path.relative(root, p).split(path.sep).join('/'));
    }
  };
  walk(path.join(root, '.aai/scripts'));
  assert.deepEqual(hits, ['.aai/scripts/lib/github-checks.mjs']);
  for (const f of ['watch-ci.mjs', 'release-finish.mjs']) {
    const text = fs.readFileSync(path.join(root, '.aai/scripts', f), 'utf8');
    assert.match(text, /readCurrentChecks/, f);
    assert.ok(!text.includes('actions/runs'), f);
  }
  const f = transport(t, [checkRun(2), checkRun(1, 'failure')]);
  assert.equal(watcher(f, '--required-reported').status, 0);
  assert.equal(releaseReader(f).status, 0);
  assert.ok(!/actions\/runs\?head_sha/.test(callLog(f)));
});

test('TEST-2711 a check the newer run registers between the check snapshot and the run list is never dropped', t => {
  // Snapshot skew: the first check-run read predates the sibling's check; the run list already shows the sibling completed.
  const cancelled = runObj(CANCEL_ID, {conclusion: 'cancelled'});
  const sibling = runObj(SIBLING_ID);
  const before = [jobCheck(1, CANCEL_ID, 'failure')];
  const after = [jobCheck(1, CANCEL_ID, 'failure'), jobCheck(2, SIBLING_ID, 'failure')];
  const f = runFixture(t, before, [cancelled, sibling], {
    checkSeq: [before, after],
    statusPages: [[{id: 1, context: 'lint', state: 'success', created_at: '2026-10-27T00:00:01Z', target_url: ''}]]
  });
  const w = watcher(f);
  assert.equal(w.status, 5, w.stdout + w.stderr);
  assert.match(w.stdout + w.stderr, /aggregate/);
  rewrite(f, {crn: 0});
  const rel = releaseBucket(f);
  assert.equal(rel.length, 1);
  assert.equal(rel[0].bucket, 'fail');
  assert.equal(rel[0].id, 2);
});

// Mid-observation cancellation (SPEC watch-ci-reread-refresh-and-p3-cleanup).
// Run A (workflow 2) is cancelled on read 1 with a completed sibling B holding its own copy of the check, which
// triggers the re-read. Run W (workflow 5) is in progress on read 1 and
// cancelled by the time of the re-read.
const RA = 10;
const RB = 11;
const RW = 30;
const RY = 40;
const WF2 = 2;

function wfRun(id, over = {}) {
  const {head_sha, ...rest} = runObj(id, over);
  return {id, head_sha, ...rest};
}

function midFixture(t, {wRead2 = 'cancelled', wSeq, listExtra, checkSeq, opts = {}} = {}) {
  const aCheck = jobCheck(1, RA, 'failure', 'aggregate');
  const wPending = jobCheck(2, RW, 'pending', 'build');
  const wCancelled = jobCheck(2, RW, 'cancelled', 'build');
  const wfA = wfRun(RA, {workflow_id: WF2, conclusion: 'cancelled'});
  const wfB = wfRun(RB, {workflow_id: WF2});
  const bCheck = jobCheck(3, RB, 'success', 'aggregate');
  const wInProgress = wfRun(RW, {status: 'in_progress', conclusion: null});
  const wCancelledRun = wfRun(RW, {conclusion: 'cancelled'});
  const seq = wSeq || [wInProgress, wCancelledRun];
  const list = [wfA, wfB, wCancelledRun, ...(listExtra === undefined ? [wfRun(RY, {status: 'in_progress', conclusion: null})] : listExtra)];
  return transport(t, [aCheck, bCheck, wPending], {
    required: [{name: 'aggregate', bucket: 'pass', link: 'x'}, {name: 'build', bucket: 'pending', link: 'x'}],
    workflows: {[RA]: wfA, [RB]: wfB},
    workflowSeq: {[RA]: [wfA], [RW]: seq},
    checkSeq: checkSeq || [[aCheck, bCheck, wPending], [aCheck, bCheck, wRead2 === 'cancelled' ? wCancelled : wPending]],
    runList: list,
    ...opts
  });
}

function resetSeq(f) {
  rewrite(f, {crn: 0, wfn: {}});
}

function workflowRunFetches(f) {
  const counts = {};
  for (const line of callLog(f).split('\n')) {
    const m = /actions\/runs\/(\d+)"\]$/.exec(line);
    if (m) counts[m[1]] = (counts[m[1]] || 0) + 1;
  }
  return counts;
}

function runListFetches(f) {
  return callLog(f).split('\n').filter(l => l.includes('actions/runs?head_sha')).length;
}

test('TEST-2931 run cancelled between the two reads with an unfinished sibling stays pending, never failed', t => {
  const f = midFixture(t);
  const w = watcher(f, true);
  assert.equal(w.status, 3, w.stdout + w.stderr);
  assert.match(w.stdout + w.stderr, /pending/);
  assert.doesNotMatch(w.stdout + w.stderr, /FAILED|moved during observation/);
  resetSeq(f);
  const rel = releaseBucket(f);
  const build = rel.find(c => c.name === 'build');
  assert.equal(build.bucket, 'pending');
  assert.equal(rel.find(c => c.name === 'aggregate').bucket, 'pass');
});

test('TEST-2939 a run cancelled on read 1 and re-run by the re-read is judged by its own checks, never superseded', t => {
  const aCheck = jobCheck(1, RA, 'failure', 'aggregate');
  const bCheck = jobCheck(3, RB, 'success', 'aggregate');
  const wAttempt1 = jobCheck(2, RW, 'cancelled', 'build');
  const wAttempt2 = jobCheck(6, RW, 'pending', 'build');
  const wCancelledRun = wfRun(RW, {conclusion: 'cancelled'});
  const wRerun = wfRun(RW, {status: 'in_progress', conclusion: null});
  // Y is newer than W in the same workflow and event, completed, and carries no build check: if W were still
  // judged cancelled, Y would supersede it and drop both of its checks (required context missing).
  const f = midFixture(t, {
    wSeq: [wCancelledRun, wRerun],
    listExtra: [wfRun(RY)],
    checkSeq: [[aCheck, bCheck, wAttempt1], [aCheck, bCheck, wAttempt1, wAttempt2]]
  });
  const w = watcher(f, true);
  assert.equal(w.status, 3, w.stdout + w.stderr);
  assert.match(w.stdout + w.stderr, /pending/);
  assert.doesNotMatch(w.stdout + w.stderr, /FAILED|moved during observation/);
  resetSeq(f);
  const rel = releaseBucket(f);
  const build = rel.find(c => c.name === 'build');
  assert.equal(build.bucket, 'pending');
  assert.equal(rel.find(c => c.name === 'aggregate').bucket, 'pass');
});

test('TEST-2932 run cancelled between the two reads without a qualifying sibling refuses closed', t => {
  const arms = {
    'no sibling': {listExtra: [], match: /workflow state moved during observation/},
    'newer run of another event': {
      listExtra: [wfRun(RY, {event: 'push', status: 'in_progress', conclusion: null})],
      match: /workflow state moved during observation/
    },
    'completed sibling without the required check': {
      listExtra: [wfRun(RY)],
      match: /required context missing/
    }
  };
  for (const [label, arm] of Object.entries(arms)) {
    const f = midFixture(t, {listExtra: arm.listExtra});
    const w = watcher(f, true);
    assert.equal(w.status, 3, `${label}: ${w.stdout}${w.stderr}`);
    assert.match(w.stdout + w.stderr, /degraded/, label);
    assert.match(w.stdout + w.stderr, arm.match, label);
    assert.doesNotMatch(w.stdout + w.stderr, /FAILED/, label);
    resetSeq(f);
    const r = releaseReader(f);
    assert.equal(r.status, 20, `${label}: ${r.stdout}${r.stderr}`);
    assert.match(r.stderr, arm.match, label);
  }
});

test('TEST-2933 the re-read refreshes every run once; the no-cancellation path fetches each run once', t => {
  const f = midFixture(t);
  releaseBucket(f);
  assert.deepEqual(workflowRunFetches(f), {[RA]: 2, [RB]: 2, [RW]: 2});
  assert.equal(runListFetches(f), 1);
  // watch-ci repeats whole polls; every poll that re-reads costs two per run and one more run list.
  const w = midFixture(t);
  watcher(w, true);
  const polls = runListFetches(w) / 2;
  assert.ok(polls >= 1);
  assert.deepEqual(workflowRunFetches(w), {[RA]: 2 * polls, [RB]: 2 * polls, [RW]: 2 * polls});
  const calm = transport(t, [jobCheck(1, RA, 'success', 'aggregate'), jobCheck(2, RW, 'success', 'build')], {
    required: [{name: 'aggregate', bucket: 'pass', link: 'x'}, {name: 'build', bucket: 'pass', link: 'x'}],
    workflows: {[RA]: wfRun(RA, {workflow_id: WF2}), [RW]: wfRun(RW)}
  });
  releaseBucket(calm);
  assert.deepEqual(workflowRunFetches(calm), {[RA]: 1, [RW]: 1});
  assert.equal(runListFetches(calm), 0);
});

test('TEST-2934 a run whose identity changes between the two reads refuses closed', t => {
  const inProgress = wfRun(RW, {status: 'in_progress', conclusion: null});
  const arms = {
    created_at: wfRun(RW, {conclusion: 'cancelled', created_at: '2026-10-27T00:09:00Z'}),
    workflow_id: wfRun(RW, {conclusion: 'cancelled', workflow_id: 77}),
    event: wfRun(RW, {conclusion: 'cancelled', event: 'push'})
  };
  for (const [label, moved] of Object.entries(arms)) {
    const f = midFixture(t, {wSeq: [inProgress, moved]});
    const w = watcher(f, true);
    assert.equal(w.status, 3, `${label}: ${w.stdout}${w.stderr}`);
    assert.match(w.stdout + w.stderr, /workflow identity moved during observation/, label);
    resetSeq(f);
    const r = releaseReader(f);
    assert.equal(r.status, 20, `${label}: ${r.stdout}${r.stderr}`);
    assert.match(r.stderr, /workflow identity moved during observation/, label);
  }
});

const billingSentence = 'The job was not started because recent account payments have failed or your spending limit needs to be increased.';
function billingFixture(t, opts = {}, checks) {
  return transport(t, checks || [checkRun(1, 'failure', head, {id: 15368, slug: 'github-actions'})], {
    annotations: {1: [[{message: billingSentence}]]},
    jobs: {1: {id: 1, status: 'completed', conclusion: 'failure', head_sha: head, check_run_url: 'https://api.github.com/repos/test/repo/check-runs/1', steps: []}},
    ...opts
  });
}
function enrichmentCalls(f) {
  return callLog(f).trim().split('\n').filter(l => /annotations|actions\/jobs\//.test(l)).map(l => JSON.parse(l).at(-1));
}
function ordinaryFailure(f, name = 'aggregate') {
  const w = watcher(f);
  assert.equal(w.status, 5, w.stdout + w.stderr);
  assert.match(w.stderr, new RegExp('FAILED.*' + name));
  assert.doesNotMatch(w.stderr, /blocked before execution|resolve account billing/i);
}
test('TEST-6091 selected zero-step Actions job reports named billing block and remedy', t => {
  const f = billingFixture(t);
  const w = watcher(f);
  assert.equal(w.status, 5, w.stdout + w.stderr);
  assert.match(w.stderr, /blocked before execution.*aggregate/i);
  assert.match(w.stderr, /resolve account billing.*spending limit.*before rerunning/i);
  assert.deepEqual(enrichmentCalls(f), ['repos/test/repo/check-runs/1/annotations?per_page=100', 'repos/test/repo/actions/jobs/1']);
});
test('TEST-6092 mixed failures stay visible and inconclusive evidence falls back', t => {
  const mixed = billingFixture(t, {statusPages: [[{id: 1, context: 'legacy', state: 'failure', created_at: '2026-10-27T00:00:01Z'}]]}, [checkRun(1, 'failure', head, {id: 15368, slug: 'github-actions'}), {...checkRun(2, 'failure'), name: 'lint'}]);
  const w = watcher(mixed);
  assert.equal(w.status, 5, w.stderr);
  assert.match(w.stderr, /blocked before execution.*aggregate/i);
  assert.match(w.stderr, /FAILED.*lint/);
  assert.match(w.stderr, /FAILED.*legacy/);
  assert.doesNotMatch(w.stderr, /blocked before execution.*legacy/i);
  for (const opts of [
    {annotations: {}}, {annotationError: true}, {annotationMalformed: true}, {annotations: {1: {message: billingSentence}}},
    {annotations: {1: [[]]}}, {annotations: {1: [[{message: 'spending limit exceeded'}]]}},
    {annotations: {1: [[{message: billingSentence.replace('not started', 'started')}]]}},
    {annotations: {1: [[{message: billingSentence}], {}]}},
    {jobError: true}, {jobs: {1: {}}}, {jobs: {1: null}},
    ...['success', 'skipped', null].map(conclusion => ({jobs: {1: {id: 1, status: 'completed', conclusion, head_sha: head, check_run_url: 'https://api.github.com/repos/test/repo/check-runs/1', steps: []}}})),
    {jobs: {1: {id: 1, status: 'completed', conclusion: 'failure', head_sha: head, check_run_url: 'https://api.github.com/repos/test/repo/check-runs/1', steps: [{name: 'build', status: 'completed'}]}}}
  ]) {
    const f = billingFixture(t, opts);
    ordinaryFailure(f);
    if (opts.annotations || opts.annotationError || opts.annotationMalformed) assert.equal(enrichmentCalls(f).length, 1);
  }
  // The exact sentence can be in a later annotation page.
  const later = billingFixture(t, {annotations: {1: [[], [{message: billingSentence}]]}});
  assert.match(watcher(later).stderr, /blocked before execution/i);
  // Exhaust a shared budget through the injected synchronous transport. This
  // proves no further job/check query starts, without a ten-second sleep.
  const budget = billingFixture(t, {}, [checkRun(1, 'failure', head, {id: 15368, slug: 'github-actions'}), {...checkRun(2, 'failure', head, {id: 15368, slug: 'github-actions'}), name: 'lint'}]);
  const originalNow = Date.now;
  let now = 0;
  const timeouts = [];
  try {
    Date.now = () => now;
    const result = readCurrentChecks({pr: 1, cwd: budget.dir, diagnoseFailures: true, run: (args, opts) => {
      if (opts) {
        timeouts.push(opts.timeout);
        now += 10001;
        return {status: 0, stdout: JSON.stringify([[{message: billingSentence}]])};
      }
      return run('gh', args, budget.dir, budget.env);
    }});
    assert.deepEqual(timeouts, [10000]);
    assert.ok(result.checks.every(c => c.bucket === 'fail' && !c.diagnostic));
  } finally {
    Date.now = originalNow;
  }
});
test('TEST-6093 moving head, wrong identities, foreign app and stale observations cannot classify', t => {
  const moving = billingFixture(t, {move: true});
  const w = watcher(moving);
  assert.equal(w.status, 3, w.stderr);
  assert.match(w.stderr, /head changed/);
  assert.doesNotMatch(w.stderr, /blocked before execution/i);
  const base = {id: 1, status: 'completed', conclusion: 'failure', head_sha: head, check_run_url: 'https://api.github.com/repos/test/repo/check-runs/1', steps: []};
  for (const job of [{...base, id: 2}, {...base, head_sha: 'b'.repeat(40)}, {...base, check_run_url: base.check_run_url + '0'}, {...base, steps: null}, {...base, status: 'in_progress'}, {...base, status: null}]) ordinaryFailure(billingFixture(t, {jobs: {1: job}}));
  for (const app of [{id: 99, slug: 'foreign'}, {id: 99, slug: 'github-actions'}, {id: 15368, slug: 'foreign'}]) {
    const f = billingFixture(t, {}, [checkRun(1, 'failure', head, app)]);
    ordinaryFailure(f);
    assert.deepEqual(enrichmentCalls(f), []);
  }
  const stale = billingFixture(t, {}, [checkRun(1, 'failure', head, {id: 15368, slug: 'github-actions'}), checkRun(2, 'failure', head, {id: 15368, slug: 'github-actions'})]);
  ordinaryFailure(stale);
  assert.deepEqual(enrichmentCalls(stale), ['repos/test/repo/check-runs/2/annotations?per_page=100']);
  const unselected = billingFixture(t, {required: [{name: 'lint', bucket: 'fail'}]}, [checkRun(1, 'failure', head, {id: 15368, slug: 'github-actions'}), {...checkRun(2, 'failure'), name: 'lint'}]);
  assert.equal(watcher(unselected, true).status, 5);
  assert.ok(enrichmentCalls(unselected).every(c => !c.includes('/1/')));
});
test('TEST-6094 passing pending and default release reads never enrich', t => {
  for (const conclusion of ['success', 'pending']) {
    const f = billingFixture(t, {}, [checkRun(1, conclusion, head, {id: 15368, slug: 'github-actions'})]);
    assert.equal(watcher(f).status, conclusion === 'success' ? 0 : 3);
    assert.equal(releaseBucket(f)[0].bucket, conclusion === 'success' ? 'pass' : 'pending');
    assert.deepEqual(enrichmentCalls(f), []);
  }
  const f = billingFixture(t);
  assert.equal(releaseBucket(f)[0].bucket, 'fail');
  assert.deepEqual(enrichmentCalls(f), []);
  const unsettled = billingFixture(t, {}, [checkRun(1, 'failure', head, {id: 15368, slug: 'github-actions'}), {...checkRun(2, 'pending'), name: 'lint'}]);
  assert.equal(watcher(unsettled).status, 3);
  assert.deepEqual(enrichmentCalls(unsettled), []);
});

// The check list of the current head is complete (spec-watch-ci-partial-check-list).
const poll821 = () => JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/watch-ci-pr821.json'), 'utf8').split('goodwind-cz/aai/actions').join('test/repo/actions'));
const OLD = 10;
const NEW = 20;
const ownCheck = (id, runId, conclusion, name) => jobCheck(id, runId, conclusion, name || 'job ' + id);
const said = r => r.stdout + r.stderr;

test('TEST-8701 replay of PR 821: a head with 2 of 13 checks registered is not a pass', t => {
  const fx = poll821();
  assert.equal(fx.checks.length, 2);
  const f = transport(t, fx.checks, fx);
  let w = watcher(f);
  assert.equal(w.status, 3, said(w));
  assert.match(w.stderr, /check list still incomplete.*skill-suite run 52591488393 \(in_progress\)/);
  assert.doesNotMatch(w.stderr, /52591486068/);
  w = watcher(f, true);
  assert.equal(w.status, 3, said(w));
  assert.match(w.stderr, /required check "skill test suite/);
  assert.match(w.stderr, /required check "self-hosting smoke/);
  // The run registers its checks and completes.
  const run = fx.runList.find(r => r.status === 'in_progress');
  const checks = conclusion => [...fx.checks, ...fx.contexts.slice(0, 2).map((name, i) => ({
    ...ownCheck(900 + i, run.id, conclusion, name), head_sha: fx.head, app: fx.checks[0].app
  }))];
  const done = conclusion => fx.runList.map(r => r.id === run.id ? {...r, status: 'completed', conclusion} : r);
  const required = fx.contexts.map(name => ({name, bucket: 'pass', link: 'x'}));
  rewrite(f, {checks: checks('success'), runList: done('success'), required});
  for (const mode of [false, true]) {
    w = watcher(f, mode);
    assert.equal(w.status, 0, said(w));
  }
  rewrite(f, {checks: checks('failure'), runList: done('failure')});
  assert.equal(watcher(f).status, 5);
});

test('TEST-8702 a run that has not said its last word holds the pass, one that has does not', t => {
  const passed = ownCheck(1, OLD, 'success');
  const fine = runObj(OLD, {workflow_id: 1});
  const other = over => runObj(NEW, {name: 'suite', ...over});
  const holds = {
    'queued, no checks': [[passed], [fine, other({status: 'queued', conclusion: null})]],
    'between two jobs': [[passed, ownCheck(2, NEW, 'success')], [fine, other({status: 'in_progress', conclusion: null})]],
    'older than a finished run of the same workflow': [[ownCheck(3, 30, 'success')], [other({status: 'in_progress', conclusion: null}), runObj(30)]],
    'waits for an approval': [[passed], [fine, other({conclusion: 'action_required'})]],
    'did not start': [[passed], [fine, other({conclusion: 'startup_failure'})]],
    'cancelled before its first check': [[passed], [fine, other({conclusion: 'cancelled'})]],
    'cancelled after one passed check': [[passed, ownCheck(2, NEW, 'success')], [fine, other({conclusion: 'cancelled'})]]
  };
  for (const [label, [checks, runs]] of Object.entries(holds)) {
    const w = watcher(runFixture(t, checks, runs));
    assert.equal(w.status, 3, label + ': ' + said(w));
    assert.match(w.stderr, /check list still incomplete.*suite run 20/, label);
  }
  const settles = {
    'one check only': [[passed], [fine]],
    'every job skipped by a filter': [[passed], [fine, other({conclusion: 'skipped'})]],
    'cancelled and replaced by a finished run': [[passed, ownCheck(3, 30, 'success')], [fine, other({conclusion: 'cancelled'}), runObj(30)]],
    'failed check replaced by a newer one of the same name': [[ownCheck(1, OLD, 'failure', 'build'), ownCheck(2, NEW, 'success', 'build')], [runObj(OLD, {workflow_id: 1, conclusion: 'failure'}), other({})]]
  };
  for (const [label, [checks, runs]] of Object.entries(settles)) {
    const f = runFixture(t, checks, runs);
    const w = watcher(f);
    assert.equal(w.status, 0, label + ': ' + said(w));
    assert.equal(runListFetches(f) <= 2, true, label + ': settled on the first poll');
  }
});

test('TEST-8703 without a pull request run the same list must be seen three times in a row', t => {
  const status = {statusPages: [[{id: 1, context: 'external', state: 'success', created_at: '2026-10-27T00:00:01Z', target_url: ''}]]};
  const polls = f => callLog(f).split('\n').filter(l => l.includes('/statuses')).length;
  const arms = {
    'no workflow run at all': [[], []],
    'only a run of the push': [[ownCheck(1, OLD, 'success')], [runObj(OLD, {event: 'push'})]]
  };
  for (const [label, [checks, runs]] of Object.entries(arms)) {
    let f = runFixture(t, checks, runs, status);
    let w = watcher(f, false, '60');
    assert.equal(w.status, 0, label + ': ' + said(w));
    assert.equal(polls(f), 3, label);
    f = runFixture(t, checks, runs, status);
    w = watcher(f);
    assert.equal(w.status, 3, label + ': ' + said(w));
    assert.match(w.stderr, /check list still incomplete.*no workflow run of a pull request event yet/, label);
  }
  // The first pull request run appears on the second poll and fails later.
  const late = runObj(NEW, {status: 'in_progress', conclusion: null});
  const f = transport(t, [], {...status, runSeq: [[], [late], [late], [late], [runObj(NEW)]]});
  const w = watcher(f, false, '60');
  assert.equal(w.status, 0, said(w));
  assert.equal(polls(f), 5);
  assert.match(w.stdout, /waiting for workflow run 20 \(in_progress\)/);
});

test('TEST-8704 required checks: a missing one holds, an optional run never does', t => {
  const req = ownCheck(1, OLD, 'success', 'aggregate');
  const fine = runObj(OLD);
  const optional = runObj(NEW, {workflow_id: 99, status: 'in_progress', conclusion: null});
  const arm = (runs, opts, required = true) => watcher(runFixture(t, [req], runs, opts), required);
  const rule = [{type: 'deletion'}, {type: 'required_status_checks', parameters: {required_status_checks: [{context: 'late'}]}}];
  let w = arm([fine, optional], {contexts: ['aggregate']});
  assert.equal(w.status, 0, said(w));
  // In-flight optional jobs of the run that already reported the required check do not hold either.
  w = arm([runObj(OLD, {status: 'in_progress', conclusion: null})], {contexts: ['aggregate']});
  assert.equal(w.status, 0, said(w));
  for (const [label, runs, opts] of [
    ['classic', [fine], {contexts: ['aggregate', 'late']}],
    ['ruleset', [fine], {rules: rule}]
  ]) {
    for (const mode of [true, false]) {
      w = arm(runs, opts, mode);
      assert.equal(w.status, 3, label + ': ' + said(w));
      assert.match(w.stderr, /check list still incomplete.*required check "late"/, label);
    }
  }
  w = arm([fine, runObj(NEW, {status: 'queued', conclusion: null, name: 'suite'})], {contexts: ['aggregate']});
  assert.equal(w.status, 3, 'the workflow of a required check started again: ' + said(w));
  assert.match(w.stderr, /suite run 20 \(queued\)/);
  for (const opts of [{branchError: 403}, {rulesError: 404}]) {
    w = arm([fine], opts);
    assert.equal(w.status, 0, said(w));
    assert.equal(w.stdout.match(/NOTE.*required checks.*HTTP 40[34]/g)?.length, 1, said(w));
  }
  for (const opts of [{branchError: 502}, {rulesError: 500}, {branchError: '403) API rate limit exceeded ('}, {branch: {protected: 'yes'}}, {rules: [{type: 'required_status_checks'}]}]) {
    w = arm([fine], opts);
    assert.equal(w.status, 3, JSON.stringify(opts) + said(w));
    assert.match(w.stderr, /degraded/);
  }
});

test('TEST-8705 the release command keeps its own reads and its own wait for missing contexts', t => {
  const fx = poll821();
  const f = transport(t, fx.checks, fx);
  assert.equal(watcher(f, '--required-reported').status, 0);
  assert.equal(releaseReader(f, fx.head).status, 0);
  assert.doesNotMatch(callLog(f), /actions\/runs\?head_sha|branches\/main/);
  const text = fs.readFileSync(path.join(root, '.aai/scripts/release-finish.mjs'), 'utf8');
  assert.match(text, /'watch-ci\.mjs'\),'--pr',String\(record\.pr\),'--required-reported'/);
});

test('TEST-8706 a failed check is reported at once, whatever else is missing', t => {
  const f = runFixture(t, [ownCheck(1, OLD, 'failure', 'lint')], [
    runObj(OLD, {workflow_id: 1, conclusion: 'failure'}), runObj(NEW, {status: 'in_progress', conclusion: null})
  ], {contexts: ['late']});
  const w = watcher(f, false, '60');
  assert.equal(w.status, 5, said(w));
  assert.match(w.stderr, /FAILED.*lint/);
});

test('TEST-8707 the run list is read before the checks, so a run that ends in between is seen complete', t => {
  const f = runFixture(t, [ownCheck(1, OLD, 'success')], [runObj(OLD)]);
  assert.equal(watcher(f).status, 0);
  const log = callLog(f).split('\n');
  const list = log.findIndex(l => l.includes('actions/runs?head_sha'));
  assert.ok(list >= 0 && list < log.findIndex(l => l.includes('/check-runs?')), log.join('\n'));
});

test('TEST-8708 the product doc and the changelog describe the complete check list', () => {
  const product = fs.readFileSync(path.join(root, 'docs/product/release-command-finish.md'), 'utf8');
  assert.match(product, /check list is complete/);
  assert.match(product, /--required-reported/);
  assert.match(fs.readFileSync(path.join(root, 'CHANGELOG.md'), 'utf8'), /watch-ci-partial-check-list/);
});

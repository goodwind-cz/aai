import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { createServer } from 'node:net';
import { setTimeout as delay } from 'node:timers/promises';
import { createHash } from 'node:crypto';
import { fileURLToPath, pathToFileURL } from 'node:url';
const { hasNoNotesReason } = await import(pathToFileURL(path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../../.aai/scripts/release-notes-gate.mjs')).href);
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const guard = path.join(ROOT, '.aai/scripts/intake-doc-guard.mjs');
const submit = path.join(ROOT, '.aai/scripts/intake-doc-submit.mjs');
const intake = 'docs/issues/CHANGE-0001-example.md';
const draft = 'docs/issues/CHANGE-DRAFT-example.md';
const content = '---\nid: example\ntype: change\nnumber: null\nstatus: draft\n---\n\n# Example\n\n## Summary\nA small change.\n';
function run(cwd, cmd, args, env = {
}) {
  return spawnSync(cmd, args, {
    cwd, encoding:'utf8', env: {
      ...process.env, ...env
    }, maxBuffer:8*1024*1024
  });
}
function git(f, ...args) {
  const r = run(f, 'git', args);
  assert.equal(r.status, 0, r.stderr);
  return r.stdout.trim();
}
function put(f, p, c) {
  fs.mkdirSync(path.dirname(path.join(f, p)), {
    recursive:true
  });
  fs.writeFileSync(path.join(f, p), c);
}
function fixture(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'intake-pr-test-'));
  t.after(()=>fs.rmSync(root, {
    recursive:true, force:true
  }));
  const repo = path.join(root, 'repo');
  fs.mkdirSync(repo);
  git(repo, 'init', '-b', 'main');
  git(repo, 'config', 'user.email', 'fixture@example.test');
  git(repo, 'config', 'user.name', 'Fixture');
  put(repo, '.gitignore', '.aai/\n');
  put(repo, 'docs/INDEX.md', '# Docs Index — auto-generated, DO NOT EDIT\n');
  put(repo, 'README.md', 'base\n');
  git(repo, 'add', '.');
  git(repo, 'commit', '-qm', 'base');
  const base = git(repo, 'rev-parse', 'HEAD');
  const bare = path.join(root, 'remote.git');
  git(root, 'clone', '--bare', repo, bare);
  git(repo, 'remote', 'add', 'origin', bare);
  git(repo, 'fetch', 'origin');
  put(repo, draft, content);
  put(repo, '.aai/INTAKE_COMMON.md', fs.readFileSync(path.join(ROOT, '.aai/INTAKE_COMMON.md'), 'utf8'));
  // spec-intake-push-to-main D8: the PR-flow cases run in intake.merge auto (an untracked author config);
  // pushFixture() removes it so the new default (push) applies.
  put(repo, 'docs/ai/project-config.yaml', 'intake:\n  merge: auto\n');
  return {
    root, repo, bare, base
  };
}
function numbered(f) {
  put(f.repo, intake, content.replace('number: null', 'number: 1'));
  git(f.repo, 'add', intake);
  git(f.repo, 'commit', '-qm', 'intake');
  return git(f.repo, 'rev-parse', 'HEAD');
}
function check(f, head, extra = []) {
  return run(f.repo, process.execPath, [guard, '--base', f.base, '--head', head, '--expect-head', head, '--intake', intake, ...extra]);
}
function host(f, origin = 'https://github.com/acme/project.git') {
  const bin = path.join(f.root, 'bin');
  fs.mkdirSync(bin, {
    recursive:true
  });
  const log = path.join(f.root, 'host.log');
  const state = path.join(f.root, 'host.json');
  const fake = `#!/usr/bin/env node
const fs=require('fs'),cp=require('child_process');const a=process.argv.slice(2);fs.appendFileSync(process.env.HOST_LOG,JSON.stringify(a)+String.fromCharCode(10));
if (a[0]==='auth'||a[0]==='account'||a[0]==='extension')process.exit(process.env.AUTH_FAIL?'1':0);
const repo=process.env.FIXTURE_REPO;const branch='codex/intake/example';const sha=()=>process.env.PR_HEAD||cp.execFileSync('git',['rev-parse','refs/heads/'+branch],{cwd:process.env.FIXTURE_BARE,encoding:'utf8'}).trim();
const files=()=>{let out=[];try{out=cp.execFileSync('git',['diff','--name-only','main...'+branch],{cwd:process.env.FIXTURE_BARE,encoding:'utf8'}).split(String.fromCharCode(10)).filter(Boolean);}catch{}if(process.env.FILES_EXTRA)out.push(process.env.FILES_EXTRA);if(process.env.FILES_MODE==='companions')out=['docs/INDEX.md'];if(process.env.FILES_MODE==='absent')return undefined;return out.map(p=>({path:p}));};
const pr=()=>({number:7,state:process.env.PR_STATE||'OPEN',headRefName:branch,baseRefName:'main',headRefOid:sha(),url:'https://github.com/acme/project/pull/7',headRepository:{nameWithOwner:'acme/project'},body:'AAI intake: example',isDraft:false,files:files()});
if (a[0]==='api')console.log(JSON.stringify({data:{repository:{pullRequest:{reviewThreads:{nodes:[]}}}}}));
else if (a[0]==='repo'&&a[1]==='view')console.log(JSON.stringify({nameWithOwner:'acme/project'}));
else if (a[0]==='pr'&&a[1]==='list'){if(process.env.FAIL_LOOKUP)process.exit(1);console.log(!process.env.HIDE_PR&&fs.existsSync(process.env.HOST_STATE)?JSON.stringify([pr()]):'[]');}
else if (a[0]==='pr'&&a[1]==='view'){const v=pr();if(String(a[a.indexOf('--json')+1]).includes('statusCheckRollup')){const f=process.env.HOST_LOG+'.polls';const n=fs.existsSync(f)?Number(fs.readFileSync(f,'utf8')):0;fs.writeFileSync(f,String(n+1));const seq=process.env.CHECKS_SEQ?JSON.parse(process.env.CHECKS_SEQ):[[]];v.statusCheckRollup=seq[Math.min(n,seq.length-1)];v.reviewDecision=process.env.REVIEW_DECISION||'';v.mergeStateStatus=process.env.MERGE_STATE||'CLEAN';if(process.env.POLL_STATE)v.state=process.env.POLL_STATE;if(process.env.POLL_HEAD)v.headRefOid=process.env.POLL_HEAD;if(process.env.MARKER_PROBE)fs.writeFileSync(process.env.MARKER_PROBE,String(fs.existsSync(process.env.MARKER_FILE)));}if(fs.existsSync(process.env.HOST_LOG+'.merged'))v.state='MERGED';console.log(JSON.stringify(v));}
else if (a[0]==='pr'&&a[1]==='merge'){if(a.includes('--auto')&&process.env.AUTO_MERGE_FAIL){process.stderr.write('GraphQL: Auto merge is not allowed for this repository (enablePullRequestAutoMerge)'+String.fromCharCode(10));process.exit(1);}if(!a.includes('--auto')&&process.env.MERGE_FAIL){process.stderr.write('X Pull request acme/project#7 is not mergeable: the base branch policy prohibits the merge.'+String.fromCharCode(10));process.exit(1);}if(!a.includes('--auto')&&!process.env.MERGE_QUEUED)fs.writeFileSync(process.env.HOST_LOG+'.merged','1');}
else if (a[0]==='pr'&&a[1]==='create'){if(process.env.BODY_COPY)fs.copyFileSync(a[a.indexOf('--body-file')+1],process.env.BODY_COPY);fs.writeFileSync(process.env.HOST_STATE,String(process.ppid));console.log(pr().url);if (process.env.HOLD_CREATE) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,5000);if (process.env.UNCERTAIN_CREATE)process.exit(1);}
else process.exit(1);`;
  fs.writeFileSync(path.join(bin, 'gh'), fake, {
    mode:0o755
  });
  // The Git transport stays local while host discovery uses the configured repository identity.
  git(f.repo, 'config', 'remote.origin.url', origin);
  const realGit = run(f.repo, 'which', ['git']).stdout.trim();
  const transport = `#!/usr/bin/env node
const cp=require('child_process'),fs=require('fs');const a=process.argv.slice(2);fs.appendFileSync(process.env.GIT_LOG,JSON.stringify(a)+String.fromCharCode(10));const network=a.some(x=>['fetch','push','ls-remote'].includes(x));const p=network?['-c','url.'+process.env.FIXTURE_BARE+'.insteadOf='+process.env.FIXTURE_ORIGIN,...a]:a;if(process.env.FAIL_BRANCH_PUSH&&a.includes('push')&&a.some(x=>x.includes('refs/heads/codex/intake/')))process.exit(1);if(process.env.CONCURRENT_MAIN&&a.includes('push')&&a.some(x=>String(x).endsWith(':refs/heads/main'))){const c=process.env.GIT_LOG+'.concurrent';const n=fs.existsSync(c)?Number(fs.readFileSync(c,'utf8')):0;fs.writeFileSync(c,String(n+1));if(n===0||process.env.CONCURRENT_MAIN==='always')cp.execFileSync(process.execPath,[process.env.CONCURRENT_SCRIPT,String(n)],{stdio:'inherit'});}const r=cp.spawnSync(${JSON.stringify(realGit)},p,{stdio:'inherit'});if(process.env.LOST_REPLY&&r.status===0&&a.includes('push')&&a.some(x=>String(x).endsWith(':refs/heads/main'))){process.stderr.write('fatal: the remote end hung up unexpectedly'+String.fromCharCode(10));process.exit(128);}process.exit(r.status??1);`;
  fs.writeFileSync(path.join(bin, 'git'), transport, {
    mode:0o755
  });
  return {
    PATH:bin + path.delimiter + process.env.PATH, HOST_LOG:log, HOST_STATE:state, FIXTURE_ORIGIN:origin, FIXTURE_REPO:f.repo, FIXTURE_BARE:f.bare, GIT_LOG:path.join(f.root, 'git.log')
  };
}
function send(f, env) {
  return run(f.repo, process.execPath, [submit, '--path', draft], env);
}
test('TEST-001 PASS ordinary saved intake checks remain local and unnumbered', t => {
  const f = fixture(t);
  const env = host(f);
  const prompt = fs.readFileSync(path.join(ROOT, '.aai/SKILL_INTAKE.prompt.md'), 'utf8');
  assert.match(prompt, /With `--local`.*local and offline/);
  for (const args of [['--check', '--strict', '--no-event', '--path', draft], ['--intake-file', draft]]) {
    const result = run(f.repo, process.execPath, [path.join(ROOT, '.aai/scripts/docs-audit.mjs'), ...args], env);
    assert.equal(result.status, 0, result.stderr + result.stdout);
  }
  const index = run(f.repo, process.execPath, [path.join(ROOT, '.aai/scripts/generate-docs-index.mjs')], env);
  assert.equal(index.status, 0, index.stderr);
  assert.match(fs.readFileSync(path.join(f.repo, draft), 'utf8'), /number: null/);
  assert(!fs.existsSync(env.HOST_LOG));
  assert.equal(git(f.bare, 'for-each-ref', '--format=%(refname)', 'refs/aai', 'refs/heads/codex/intake'), '');
});
test('TEST-002 PASS author checkout is byte identical and remote latest main is used', t=> {
  const f = fixture(t), env = host(f);
  const upstream = path.join(f.root, 'upstream');
  git(f.root, 'clone', f.bare, upstream);
  git(upstream, 'config', 'user.email', 'fixture@example.test');
  git(upstream, 'config', 'user.name', 'Fixture');
  put(upstream, 'remote-only', 'latest main');
  git(upstream, 'add', '.');
  git(upstream, 'commit', '-qm', 'new remote main');
  git(upstream, 'push', 'origin', 'main');
  f.base = git(upstream, 'rev-parse', 'HEAD');
  put(f.repo, 'local-only', 'author ahead');
  git(f.repo, 'add', 'local-only');
  git(f.repo, 'commit', '-qm', 'author ahead');
  put(f.repo, 'README.md', 'dirty\n');
  git(f.repo, 'add', 'README.md');
  put(f.repo, 'README.md', 'dirty unstaged\n');
  put(f.repo, 'untracked', 'mine\n');
  const before = [git(f.repo, 'rev-parse', 'HEAD'), git(f.repo, 'write-tree'), git(f.repo, 'status', '--porcelain'), fs.readFileSync(path.join(f.repo, 'README.md'), 'utf8'), fs.readFileSync(path.join(f.repo, 'untracked'), 'utf8')];
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  git(f.repo, 'fetch', f.bare, '+refs/heads/codex/intake/example:refs/remotes/origin/codex/intake/example');
  assert.deepEqual([git(f.repo, 'rev-parse', 'HEAD'), git(f.repo, 'write-tree'), git(f.repo, 'status', '--porcelain'), fs.readFileSync(path.join(f.repo, 'README.md'), 'utf8'), fs.readFileSync(path.join(f.repo, 'untracked'), 'utf8')], before);
  assert.equal(git(f.repo, 'merge-base', f.base, 'refs/remotes/origin/codex/intake/example'), f.base);
});
test('TEST-003 PASS installed allocator numbers only selected draft with ignored layer', t=> {
  const f = fixture(t), env = host(f);
  put(f.repo, 'docs/issues/CHANGE-DRAFT-other.md', content.replaceAll('example', 'other'));
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  git(f.repo, 'fetch', f.bare, '+refs/heads/codex/intake/example:refs/remotes/origin/codex/intake/example');
  const files = git(f.repo, 'diff', '--name-only', f.base, 'refs/remotes/origin/codex/intake/example').split('\n');
  assert(files.includes(intake));
  assert(!files.some(p=>p.includes('other')));
  assert.match(git(f.repo, 'show', 'refs/remotes/origin/codex/intake/example:docs/INDEX.md'), /example/i);
});
test('TEST-004 PASS one branch and confirmed open GitHub PR stays draft', t=> {
  const f = fixture(t), env = host(f);
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  git(f.repo, 'fetch', f.bare, '+refs/heads/codex/intake/example:refs/remotes/origin/codex/intake/example');
  assert.match(r.stdout, /https:\/\/github.com\/acme\/project\/pull\/7/);
  assert.match(git(f.repo, 'show', 'refs/remotes/origin/codex/intake/example:' + intake), /status: draft/);
  const calls = fs.readFileSync(env.HOST_LOG, 'utf8');
  assert.equal(calls.split('\n').filter(l=>l.includes('"create"')).length, 1);
  assert.match(calls, /"--base","main"/);
});
test('TEST-6433 PASS submission commit keeps its subject and carries a no-notes paragraph', t=> {
  const f = fixture(t), env = host(f);
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const subject = git(f.bare, 'log', '-1', '--format=%s', 'refs/heads/codex/intake/example');
  assert.ok(subject.startsWith('docs: submit intake '), subject);
  const body = git(f.bare, 'log', '-1', '--format=%B', 'refs/heads/codex/intake/example');
  assert.ok(hasNoNotesReason(body), 'submission commit lacks a no-notes reason: ' + JSON.stringify(body));
});
test('TEST-6627 PASS submission commit and PR body carry the AAI attribution', t=> {
  const f = fixture(t), env = {
    ...host(f), AAI_HARNESS:'codex', AAI_MODEL:'gpt-test', BODY_COPY:path.join(f.root, 'pr-body.md')
  };
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const body = git(f.bare, 'log', '-1', '--format=%B', 'refs/heads/codex/intake/example');
  assert.ok(hasNoNotesReason(body), 'submission commit lacks a no-notes reason: ' + JSON.stringify(body));
  const parsed = spawnSync('git', ['interpret-trailers', '--parse'], {
    input: body, encoding:'utf8'
  });
  assert.equal(parsed.stdout.trim(), 'Powered-by: AAI (gpt-test, Codex)', JSON.stringify(body));
  const pr = fs.readFileSync(env.BODY_COPY, 'utf8');
  assert.match(pr, /^AAI intake: example$/m);
  assert.equal(pr.trimEnd().split('\n').pop(), 'Powered by AAI (gpt-test, Codex)', JSON.stringify(pr));
});
test('PASS intake PR body carries the commit no-notes reason the CI release-notes gate reads', t=> {
  const f = fixture(t), env = {...host(f), BODY_COPY:path.join(f.root, 'pr-body.md')};
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const pr = fs.readFileSync(env.BODY_COPY, 'utf8');
  assert.ok(hasNoNotesReason(pr), 'intake PR body lacks a no-notes reason: ' + JSON.stringify(pr));
  const line = s => s.split('\n').find(l => l.startsWith('no-notes:'));
  assert.equal(line(pr), line(git(f.bare, 'log', '-1', '--format=%B', 'refs/heads/codex/intake/example')));
  assert.match(pr, /^AAI intake: example$/m);
});
test('TEST-005 PASS CRLF and self-link retry recovers uncertain create exactly once', t=> {
  const f = fixture(t), env = {
    ...host(f), UNCERTAIN_CREATE:'1'
  };
  git(f.repo, 'config', 'core.autocrlf', 'true');
  put(f.repo, draft, (content + '\nSelf: [' + draft + '](' + draft + ')\n').replace(/\n/g, '\r\n'));
  for (let i = 0;
  i < 2;
  i++) {
    const r = send(f, env);
    assert.equal(r.status, 0, r.stderr + r.stdout);
    git(f.repo, 'fetch', f.bare, '+refs/heads/codex/intake/example:refs/remotes/origin/codex/intake/example');
  }assert.equal(fs.readFileSync(env.HOST_LOG, 'utf8').split('\n').filter(l=>l.includes('"create"')).length, 1);
  const fakePath = path.join(env.PATH.split(path.delimiter)[0], 'gh');
  const original = fs.readFileSync(fakePath, 'utf8');
  for (const [from, to] of [["baseRefName:'main'", "baseRefName:'other'"], ["nameWithOwner:'acme/project'", "nameWithOwner:'foreign/project'"], ["headRefOid:sha()", "headRefOid:'0000000000000000000000000000000000000001'"]]) {
    fs.writeFileSync(fakePath, original.replace(from, to));
    const result = send(f, env);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /mismatch/);
  }
  assert.equal(fs.readFileSync(env.HOST_LOG, 'utf8').split('\n').filter(l=>l.includes('"create"')).length, 1);
});
test('TEST-006 TEST-6592 PASS Azure adapter publication, unknown host and failed authentication', t => {
  const f = fixture(t), env = host(f, 'https://dev.azure.com/acme/project/_git/repo');
  const bin = env.PATH.split(path.delimiter)[0];
  const az = `#!/usr/bin/env node
const fs=require('fs'),cp=require('child_process');const a=process.argv.slice(2);fs.appendFileSync(process.env.HOST_LOG,JSON.stringify(a)+String.fromCharCode(10));
if (a[0]==='account'||a[0]==='extension')process.exit(0);
const repository={id:'11111111-1111-1111-1111-111111111111',name:'repo',project:{id:'22222222-2222-2222-2222-222222222222',name:'project'},webUrl:'https://dev.azure.com/acme/project/_git/repo'};
const head=()=>cp.execFileSync('git',['rev-parse','refs/heads/codex/intake/example'],{cwd:process.env.FIXTURE_BARE,encoding:'utf8'}).trim();
const pr=()=>({pullRequestId:7,status:'active',sourceRefName:'refs/heads/codex/intake/example',targetRefName:'refs/heads/main',lastMergeSourceCommit:{commitId:head()},repository,description:'AAI intake: example'});
const v=f=>a.includes(f)?a[a.indexOf(f)+1]:undefined;
const pulls='https://dev.azure.com/acme/22222222-2222-2222-2222-222222222222/_apis/git/repositories/11111111-1111-1111-1111-111111111111/pullrequests';
// spec-azure-pr-write-transport D4: devops invoke --resource pullRequests is the GET-only project-level location.
if (a[0]==='repos'&&a[1]==='show')console.log(JSON.stringify(repository));
else if (a[0]==='repos'&&a[1]==='pr'&&a[2]==='list')console.log(fs.existsSync(process.env.HOST_STATE)?JSON.stringify([pr()]):'[]');
else if (a[0]==='repos'&&a[1]==='pr'&&a[2]==='show')console.log(JSON.stringify(pr()));
else if (a[0]==='devops'&&String(v('--resource')).toLowerCase()==='pullrequests'&&String(v('--http-method')||'GET').toUpperCase()!=='GET'){process.stderr.write('ERROR: The requested resource does not support http method '+v('--http-method'));process.exit(1);}
else if (a[0]==='rest'&&v('--method')==='post'&&v('--url')===pulls&&v('--resource')==='499b84ac-1321-427f-aa17-267ca6975798'&&v('--url-parameters')==='api-version=7.1'){fs.writeFileSync(process.env.HOST_STATE,'1');console.log(JSON.stringify(pr()));}
else process.exit(1);`;
  fs.writeFileSync(path.join(bin, 'az'), az, {
    mode:0o755
  });
  const azure = send(f, env);
  // TEST-7332 (spec-intake-lands-on-main D1/D3): Azure has no auto-merge path, so the open PR degrades to exit 4.
  assert.equal(azure.status, 4, azure.stderr + azure.stdout);
  assert.match(azure.stdout, /dev.azure.com.*pullrequest\/7/);
  assert.match(azure.stdout + azure.stderr, /INTAKE AUTO-MERGE unavailable: auto-merge is not available for azure in this helper/);
  assert.ok(fs.existsSync(path.join(f.repo, '.git/aai/intake-pending/example.json')));
  const hostLog = fs.readFileSync(env.HOST_LOG, 'utf8');
  assert.equal(hostLog.split('\n').filter(l => l.startsWith('["rest","--method","post","--url","https://dev.azure.com/acme/22222222-2222-2222-2222-222222222222/_apis/git/repositories/11111111-1111-1111-1111-111111111111/pullrequests"')).length, 1, hostLog);
  assert.doesNotMatch(hostLog, /"--http-method","POST"/);
  for (const mode of ['unknown', 'auth', 'missing']) {
    const other = fixture(t), otherEnv = host(other);
    if (mode === 'unknown') put(other.repo, 'docs/ai/pr-config.yaml', 'platform: unknown\n');
    if (mode === 'auth') otherEnv.AUTH_FAIL = '1';
    if (mode === 'missing') fs.writeFileSync(path.join(otherEnv.PATH.split(path.delimiter)[0], 'gh'), '#!/nonexistent-aai-fixture-interpreter\n');
    const result = send(other, otherEnv);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /platform|authentication/);
    assert.equal(git(other.bare, 'for-each-ref', '--format=%(refname)', 'refs/heads/codex/intake'), '');
  }
});
function calls(file) {
  return fs.existsSync(file) ? fs.readFileSync(file, 'utf8').trim().split('\n').filter(Boolean).map(line => JSON.parse(line)) : [];
}
function preflight(f, env, expected) {
  return run(f.repo, process.execPath, [path.join(ROOT, '.aai/scripts/merge-cleanup.mjs'), 'preflight', '--pr', '7', '--expect-head', expected, '--directed-by', 'human', '--direction', 'merge intake 7', '--origin', f.repo], env);
}
function assertNoHostWrites(env) {
  for (const args of calls(env.HOST_LOG)) {
    assert(args[0] === 'auth' || args[0] === 'account' || args[0] === 'extension' ||
      (args[0] === 'repo' && args[1] === 'view') ||
      (args[0] === 'pr' && ['list', 'view'].includes(args[1])) ||
      (args[0] === 'api' && args[1] === 'graphql'), `unexpected host write: ${JSON.stringify(args)}`);
  }
}
function seedPreparedReceipt(f, head) {
  // Model recovery after an unconfirmed push: the owned commit exists locally,
  // but no intake branch or PR has been published. Submission must recheck it.
  const identity = ['github', 'github.com', 'acme/project', 'codex/intake/example'];
  const key = createHash('sha256').update(JSON.stringify(identity)).digest('hex');
  put(f.repo, `.git/aai/intake-submissions/${key}/prepared.json`, JSON.stringify({
    v: 1, platform: identity[0], host: identity[1], repo: identity[2], branch: identity[3],
    base: f.base, head, intake, id: 'example'
  }));
}
test('TEST-007 PASS gitlink transitions refuse standalone, before push and directed merge', t=> {
  for (const kind of ['add', 'delete', 'retarget']) {
    const f = fixture(t);
    git(f.repo, 'config', 'diff.ignoreSubmodules', 'all');
    if (kind !== 'add') {
      git(f.repo, 'update-index', '--add', '--cacheinfo', '160000,' + f.base + ',docs/INDEX.md');
      git(f.repo, 'commit', '-qm', 'base link');
      f.base = git(f.repo, 'rev-parse', 'HEAD');
      git(f.repo, 'push', 'origin', 'main');
    }
    const numberedHead = numbered(f);
    if (kind === 'delete') git(f.repo, 'update-index', '--force-remove', 'docs/INDEX.md');
    else git(f.repo, 'update-index', '--add', '--cacheinfo', '160000,' + numberedHead + ',docs/INDEX.md');
    git(f.repo, 'commit', '-qm', 'link delta');
    const head = git(f.repo, 'rev-parse', 'HEAD');
    const standalone = check(f, head);
    assert.notEqual(standalone.status, 0, kind);
    assert.match(standalone.stderr, /gitlink/, kind);

    const env = host(f);
    seedPreparedReceipt(f, head);
    const submitted = send(f, env);
    assert.notEqual(submitted.status, 0, kind);
    assert.match(submitted.stderr, /gitlink/, kind);
    assert.equal(calls(env.GIT_LOG).filter(args => args[0] === 'push').length, 0, `${kind}: must refuse before attempting push`);
    assert.equal(git(f.bare, 'for-each-ref', '--format=%(refname)', 'refs/heads/codex/intake'), '');
    assert(!fs.existsSync(env.HOST_STATE));
    assertNoHostWrites(env);

    // Seed the hostile candidate remotely using real Git, bypassing submission.
    git(f.repo, 'push', f.bare, `${head}:refs/heads/codex/intake/example`);
    const merged = preflight(f, env, head);
    assert.notEqual(merged.status, 10, kind);
    assert.match(merged.stdout, /intake_guard.*gitlink/, kind);
    assert.doesNotMatch(merged.stdout, /READY|gh pr merge|az repos pr update/);
    assertNoHostWrites(env);
    assert.equal(git(f.bare, 'rev-parse', 'refs/heads/main'), f.base);
    assert.equal(git(f.bare, 'rev-parse', 'refs/heads/codex/intake/example'), head);
  }
});
test('TEST-008 PASS exact scope, draft status and canonical paths are enforced independently', t => {
  const valid = fixture(t);
  const head = numbered(valid);
  assert.equal(check(valid, head).status, 0);
  assert.notEqual(check(valid, head, ['--intake', 'docs/issues/../issues/CHANGE-0001-example.md']).status, 0);
  const wrongStatus = fixture(t);
  numbered(wrongStatus);
  put(wrongStatus.repo, intake, content.replace('number: null', 'number: 1').replace('status: draft', 'status: done'));
  git(wrongStatus.repo, 'add', intake);
  git(wrongStatus.repo, 'commit', '-qm', 'invalid status');
  const statusResult = check(wrongStatus, git(wrongStatus.repo, 'rev-parse', 'HEAD'));
  assert.notEqual(statusResult.status, 0);
  assert.match(statusResult.stderr, /status: draft/);
  for (const extra of ['docs/INDEX.md.lookalike', 'src/extra.mjs']) {
    const invalidScope = fixture(t);
    numbered(invalidScope);
    put(invalidScope.repo, extra, 'out of scope');
    git(invalidScope.repo, 'add', extra);
    git(invalidScope.repo, 'commit', '-qm', 'extra path');
    const result = check(invalidScope, git(invalidScope.repo, 'rev-parse', 'HEAD'));
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /out-of-scope/);
  }
});
test('TEST-008b PASS broken docs symlink refuses before an external write', t => {
  const f = fixture(t);
  const destination = path.join(f.root, 'outside.md');
  fs.symlinkSync(destination, path.join(f.repo, 'docs/USER_GUIDE.md'));
  git(f.repo, 'add', 'docs/USER_GUIDE.md');
  git(f.repo, 'commit', '-qm', 'broken link on base');
  git(f.repo, 'push', 'origin', 'main');
  const result = send(f, host(f));
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /symlink/);
  assert(!fs.existsSync(destination));
  assert.equal(git(f.bare, 'for-each-ref', '--format=%(refname)', 'refs/heads/codex/intake'), '');
});
test('TEST-009 PASS actual directed merge preflight rejects stale base and swapped head', t => {
  const f = fixture(t), env = host(f);
  const published = send(f, env);
  assert.equal(published.status, 0, published.stderr);
  // The submission itself now requests auto-merge (spec-intake-lands-on-main D1); the no-merge
  // assertion below is about the directed-merge preflight only.
  fs.writeFileSync(env.HOST_LOG, '');
  git(f.repo, 'fetch', f.bare, '+refs/heads/codex/intake/example:refs/remotes/origin/codex/intake/example');
  const head = git(f.repo, 'rev-parse', 'refs/remotes/origin/codex/intake/example');
  git(f.repo, 'checkout', '--detach', head);
  const directed = expected => preflight(f, env, expected);
  const valid = directed(head);
  assert.equal(valid.status, 10, valid.stderr + valid.stdout);
  assert.match(valid.stdout, /READY/);
  const swapped = directed(f.base);
  assert.notEqual(swapped.status, 10);
  assert.match(swapped.stdout, /head_changed/);
  const upstream = path.join(f.root, 'upstream');
  git(f.root, 'clone', f.bare, upstream);
  git(upstream, 'config', 'user.email', 'fixture@example.test');
  git(upstream, 'config', 'user.name', 'Fixture');
  put(upstream, 'remote-only', 'main advanced');
  git(upstream, 'add', '.');
  git(upstream, 'commit', '-qm', 'advance');
  git(upstream, 'push', 'origin', 'main');
  const stale = directed(head);
  assert.notEqual(stale.status, 10);
  assert.match(stale.stdout, /intake_guard/);
  assert(!fs.readFileSync(env.HOST_LOG, 'utf8').includes('"merge"'));

  const changed = fixture(t), changedEnv = host(changed);
  assert.equal(send(changed, changedEnv).status, 0);
  git(changed.repo, 'fetch', changed.bare, '+refs/heads/codex/intake/example:refs/remotes/origin/codex/intake/example');
  const validatedHead = git(changed.repo, 'rev-parse', 'refs/remotes/origin/codex/intake/example');
  git(changed.repo, 'checkout', '--detach', validatedHead);
  assert.equal(preflight(changed, changedEnv, validatedHead).status, 10);
  put(changed.repo, intake, git(changed.repo, 'show', `${validatedHead}:${intake}`) + '\nChanged after validation.\n');
  git(changed.repo, 'add', intake);
  git(changed.repo, 'commit', '-qm', 'swap remote PR head after validation');
  const replacementHead = git(changed.repo, 'rev-parse', 'HEAD');
  git(changed.repo, 'push', changed.bare, `${replacementHead}:refs/heads/codex/intake/example`);
  git(changed.repo, 'checkout', '--detach', validatedHead);
  fs.writeFileSync(changedEnv.HOST_LOG, '');
  const swappedRemote = preflight(changed, {...changedEnv, PR_HEAD: validatedHead}, validatedHead);
  assert.notEqual(swappedRemote.status, 10);
  assert.match(swappedRemote.stdout, /intake_guard.*head_changed.*fetched intake branch/);
  assert.doesNotMatch(swappedRemote.stdout, /READY|gh pr merge|az repos pr update/);
  assert.equal(git(changed.repo, 'rev-parse', 'refs/remotes/origin/codex/intake/example'), replacementHead, 'preflight must actually fetch the changed source commit');
  assert.equal(git(changed.bare, 'rev-parse', 'refs/heads/main'), changed.base);
  assert.equal(git(changed.bare, 'rev-parse', 'refs/heads/codex/intake/example'), replacementHead);
  assertNoHostWrites(changedEnv);
});
test('TEST-010 PASS documented CI command accepts valid, rejects gitlink and writes no policy', t=> {
  const documentation = fs.readFileSync(path.join(ROOT, 'docs/product/intake-documentation-pr.md'), 'utf8');
  assert.match(documentation, /required GitHub status check/);
  assert.match(documentation, /Azure Repos build validation policy/);
  assert.match(documentation, /Require an up-to-date branch/);
  const command = documentation.match(/```bash\n([\s\S]*?)\n```/)[1];
  assert.match(command, /node \.aai\/scripts\/intake-doc-guard\.mjs/);
  const f = fixture(t), env = host(f);
  // The documented CI entrypoint is the trusted installed layer in the fixture.
  fs.mkdirSync(path.join(f.repo, '.aai/scripts'), {recursive: true});
  fs.symlinkSync(guard, path.join(f.repo, '.aai/scripts/intake-doc-guard.mjs'));
  const bin = env.PATH.split(path.delimiter)[0];
  fs.copyFileSync(path.join(bin, 'gh'), path.join(bin, 'az'));
  const validHead = numbered(f);
  git(f.repo, 'update-index', '--add', '--cacheinfo', '160000,' + f.base + ',docs/INDEX.md');
  git(f.repo, 'commit', '-qm', 'CI gitlink candidate on allowed companion');
  const hostileHead = git(f.repo, 'rev-parse', 'HEAD');
  git(f.repo, 'config', 'diff.ignoreSubmodules', 'all');
  const snapshot = () => [git(f.repo, 'for-each-ref'), git(f.bare, 'for-each-ref'),
    git(f.repo, 'write-tree'), git(f.repo, 'config', '--local', '--list'), git(f.repo, 'status', '--porcelain')];
  const before = snapshot();
  for (const [head, expected] of [[validHead, 0], [hostileHead, 3]]) {
    const result = run(f.repo, 'bash', ['-c', command], {...env,
      MAIN_SHA: f.base, CHECKED_HEAD_SHA: head, PR_HEAD_SHA: head, INTAKE_PATH: intake});
    assert.equal(result.status, expected, result.stderr + result.stdout);
    if (expected === 0) assert.match(result.stdout, /INTAKE GUARD OK/);
    else assert.match(result.stderr, /gitlink/);
    assert.deepEqual(snapshot(), before, 'CI guard must not mutate refs, index, config or checkout');
    assert.deepEqual(calls(env.HOST_LOG), [], 'CI must make zero gh/az calls, including policy writes');
    assert.equal(calls(env.GIT_LOG).filter(args => ['push', 'config', 'update-ref'].includes(args[0])).length, 0);
  }
});
test('TEST-012 companion smoke: helper profile classifications are complete', ()=> {
  const p = fs.readFileSync(path.join(ROOT, '.aai/system/PROFILES.yaml'), 'utf8');
  for (const file of ['intake-doc-guard.mjs', 'intake-doc-submit.mjs', 'lib/intake-doc.mjs'])assert(p.includes('.aai/scripts/' + file));
});
test('WIRING PASS fixture suite wired and submit is explicit', ()=> {
  const p = fs.readFileSync(path.join(ROOT, 'tests/skills/suite-map.yaml'), 'utf8');
  assert.match(p, /aai-intake-doc-pr/);
  assert.match(fs.readFileSync(path.join(ROOT, '.aai/SKILL_INTAKE.prompt.md'), 'utf8'), /intake-doc-submit\.mjs/);
});

function createCount(env) {
  return fs.readFileSync(env.HOST_LOG, 'utf8').split('\n').filter(line => line.includes('"create"')).length;
}
test('TEST-005b PASS delayed visibility never retries an uncertain PR create', t => {
  const f = fixture(t), env = {...host(f), UNCERTAIN_CREATE: '1', HIDE_PR: '1'};
  const first = send(f, env);
  assert.notEqual(first.status, 0);
  const second = send(f, env);
  assert.notEqual(second.status, 0);
  assert.equal(createCount(env), 1, 'a hidden uncertain create must never be attempted twice');
  const visible = send(f, {...env, HIDE_PR: ''});
  assert.equal(visible.status, 0, visible.stderr);
  assert.match(visible.stdout, /pull\/7/);
  assert.equal(createCount(env), 1);
});
test('TEST-005c PASS owned push-only submission may create after a failed lookup', t => {
  const f = fixture(t), env = host(f);
  const pushed = send(f, {...env, FAIL_LOOKUP: '1'});
  assert.notEqual(pushed.status, 0);
  assert.equal(createCount(env), 0);
  assert.match(git(f.bare, 'rev-parse', 'refs/heads/codex/intake/example'), /^[a-f0-9]{40}$/);
  const recovered = send(f, env);
  assert.equal(recovered.status, 0, recovered.stderr);
  assert.equal(createCount(env), 1);
});
test('TEST-005d PASS missing or mismatched ownership receipts withhold create', t => {
  for (const mode of ['missing', 'mismatched']) {
    const f = fixture(t), env = host(f);
    assert.notEqual(send(f, {...env, FAIL_LOOKUP: '1'}).status, 0);
    const receiptRoot = path.join(f.repo, '.git/aai/intake-submissions');
    const entries = fs.existsSync(receiptRoot) ? fs.readdirSync(receiptRoot) : [];
    if (mode === 'missing') fs.rmSync(receiptRoot, {recursive: true, force: true});
    else for (const entry of entries) {
      const receipt = path.join(receiptRoot, entry, 'prepared.json');
      if (fs.existsSync(receipt)) {
        const value = JSON.parse(fs.readFileSync(receipt, 'utf8'));
        value.head = '0000000000000000000000000000000000000001';
        fs.writeFileSync(receipt, JSON.stringify(value));
      }
    }
    const result = send(f, env);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /ownership|receipt|withheld/);
    assert.equal(createCount(env), 0);
  }
});

test('TEST-005e PASS absent failed branch push retries the same prepared commit', t => {
  const f = fixture(t), env = host(f);
  const failed = send(f, {...env, FAIL_BRANCH_PUSH: '1'});
  assert.notEqual(failed.status, 0);
  assert.equal(git(f.bare, 'for-each-ref', '--format=%(refname)', 'refs/heads/codex/intake'), '');
  const root = path.join(f.repo, '.git/aai/intake-submissions');
  const entries = fs.readdirSync(root);
  assert.equal(entries.length, 1);
  const prepared = JSON.parse(fs.readFileSync(path.join(root, entries[0], 'prepared.json'), 'utf8'));
  const recovered = send(f, env);
  assert.equal(recovered.status, 0, recovered.stderr);
  assert.equal(git(f.bare, 'rev-parse', 'refs/heads/codex/intake/example'), prepared.head);
  assert.equal(createCount(env), 1);
  assert.equal(fs.readFileSync(path.join(f.repo, draft), 'utf8'), content);
});

async function until(read, matches) {
  const deadline = Date.now() + 15_000;
  let value;
  do {
    value = await read();
    if (matches(value)) return value;
    await delay(50);
  } while (Date.now() < deadline);
  assert.fail(`Timed out waiting for fixture state: ${JSON.stringify(value)}`);
}

async function live(t, f, env) {
  const socket = createServer();
  socket.listen(0, '127.0.0.1');
  await once(socket, 'listening');
  const port = socket.address().port;
  await new Promise(resolve => socket.close(resolve));
  const url = `http://127.0.0.1:${port}`;
  const child = spawn(process.execPath, [path.join(f.repo, '.aai/scripts/aai-live-serve.mjs'),
    '--port', String(port), '--no-live-status'], { cwd: f.repo, env: { ...process.env, ...env }, stdio: 'ignore' });
  const closed = once(child, 'close');
  t.after(async () => { child.kill('SIGKILL'); await closed; });
  const html = await until(async () => (await fetch(url).catch(() => null))?.text(), value => value?.includes('data-capability'));
  const token = /data-capability="([a-f0-9]{64})"/.exec(html)[1];
  const request = (route, body) => fetch(url + route, body === undefined
    ? { headers: { 'x-aai-live-token': token } }
    : { method: 'POST', headers: { 'content-type': 'application/json', origin: url, 'x-aai-live-token': token }, body: JSON.stringify(body) });
  const readTask = async () => {
    const response = await request('/project');
    assert.equal(response.status, 200);
    const model = await response.json();
    const matching = model.tasks.filter(value => value.ref === 'example');
    assert.equal(matching.length, 1);
    return matching[0];
  };
  return { child, closed, request, readTask };
}

test('TEST-6420 real aai-live double submission, crash after create, automatic recovery and one indexed draft', { timeout: 45_000 }, async t => {
  const f = fixture(t);
  const env = host(f, 'ssh://git@ssh.github.com:443/acme/project.git');
  fs.cpSync(path.join(ROOT, '.aai/scripts'), path.join(f.repo, '.aai/scripts'), { recursive: true });
  // Keep unrelated staging and the local draft intact throughout the submission.
  put(f.repo, 'author.txt', 'unrelated staged change\n');
  git(f.repo, 'add', 'author.txt');
  const incoming = await live(t, f, { ...env, HOLD_CREATE: '1' });
  const local = await incoming.readTask();
  assert.equal(local.documentStatus, 'local-draft');
  assert.equal(local.canSubmit, true);
  const body = { ref: local.ref, worktree: local.worktree };
  const attempts = await Promise.all([incoming.request('/project/submit-intake', body), incoming.request('/project/submit-intake', body)]);
  assert.deepEqual(attempts.map(response => response.status), [202, 202]);
  assert.equal((await incoming.readTask()).submission.state, 'running');
  const helperPid = await until(() => fs.existsSync(env.HOST_STATE) && Number(fs.readFileSync(env.HOST_STATE, 'utf8')), value => value > 0);
  assert.equal((await incoming.readTask()).submission.state, 'running', 'the host has the PR while Live has no result');
  incoming.child.kill('SIGKILL');
  await incoming.closed;
  process.kill(helperPid, 'SIGKILL');
  const head = git(f.bare, 'rev-parse', 'refs/heads/codex/intake/example');
  const resumed = await live(t, f, env);
  const recovered = await until(resumed.readTask, task => task.submission?.state === 'submitted');
  assert.equal(recovered.submission.url, 'https://github.com/acme/project/pull/7');
  assert.equal(recovered.documentStatus, 'local-draft');
  const creates = calls(env.HOST_LOG).filter(args => args[0] === 'pr' && args[1] === 'create');
  assert.equal(creates.length, 1);
  assert.equal(creates[0][creates[0].indexOf('--repo') + 1], 'github.com/acme/project');

  // Simulate the documentation PR merge and the ordinary main checkout update.
  git(f.bare, 'update-ref', 'refs/heads/main', head);
  const synchronized = run(f.repo, 'git', ['fetch', 'origin', 'main'], env);
  assert.equal(synchronized.status, 0, synchronized.stderr);
  git(f.repo, 'merge', '--ff-only', 'FETCH_HEAD');
  git(f.bare, 'update-ref', '-d', 'refs/heads/codex/intake/example');
  const promoted = await resumed.readTask();
  assert.equal(promoted.documentStatus, 'draft');
  assert.equal(promoted.path, intake);
  assert.equal(promoted.submission.url, recovered.submission.url);
  assert.equal(promoted.canSubmit, undefined);
  const detail = await resumed.request(`/project/task/${promoted.worktree}/${promoted.ref}`);
  assert.equal((await detail.json()).intake.path, intake);
  assert.equal(fs.readFileSync(path.join(f.repo, draft), 'utf8'), content);
  assert.equal(git(f.repo, 'diff', '--cached', '--name-only'), 'author.txt');
  const { lookupIntake } = await import('../../../.aai/scripts/lib/live-project-inventory.mjs');
  put(f.repo, intake, fs.readFileSync(path.join(f.repo, intake), 'utf8').replace('status: draft', 'status: done'));
  const indexed = run(f.repo, process.execPath, [path.join(ROOT, '.aai/scripts/generate-docs-index.mjs')]);
  assert.equal(indexed.status, 0, indexed.stderr);
  assert.equal((await resumed.readTask()).documentStatus, 'done');
  assert.throws(() => lookupIntake(f.repo, 'example'), /jednoznačně/);

  const lookup = run(f.repo, process.execPath, [submit, '--recover', '--path', draft], { ...env, PR_STATE: 'MERGED', PR_HEAD: head });
  assert.equal(lookup.status, 0, lookup.stderr);
  assert.match(lookup.stdout, /INTAKE PR https:\/\/github\.com\/acme\/project\/pull\/7/);
  const mismatch = run(f.repo, process.execPath, [submit, '--recover', '--path', draft], { ...env, PR_STATE: 'MERGED', PR_HEAD: f.base });
  assert.notEqual(mismatch.status, 0);
  assert.equal(calls(env.HOST_LOG).filter(args => args[0] === 'pr' && args[1] === 'create').length, 1);
});

// spec-intake-lands-on-main (CHANGE-0302): default submission with auto-merge, honest degradation,
// the pending marker and the --local opt-out. Every case uses the stubbed gh above; none reaches GitHub.
const marker = f => path.join(f.repo, '.git/aai/intake-pending/example.json');
const merges = env => calls(env.HOST_LOG).filter(args => args[0] === 'pr' && args[1] === 'merge');
test('TEST-7330 PASS default submission enables squash auto-merge pinned to the submitted head', t => {
  const f = fixture(t), env = host(f);
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const head = git(f.bare, 'rev-parse', 'refs/heads/codex/intake/example');
  const merge = merges(env);
  assert.equal(merge.length, 1, JSON.stringify(merge));
  assert.equal(merge[0][2], '7');
  for (const flag of ['--auto', '--squash']) assert.ok(merge[0].includes(flag), flag + ' missing: ' + JSON.stringify(merge[0]));
  assert.ok(!merge[0].includes('--admin'));
  assert.equal(merge[0][merge[0].indexOf('--match-head-commit') + 1], head);
  assert.equal(merge[0][merge[0].indexOf('--repo') + 1], 'github.com/acme/project');
  assert.match(r.stdout, /^INTAKE PR https:\/\/github\.com\/acme\/project\/pull\/7$/m);
  assert.match(r.stdout, /^INTAKE AUTO-MERGE enabled \(squash, head [a-f0-9]{40}\)$/m);
  assert.ok(!fs.existsSync(marker(f)));
});
test('TEST-7331 PASS a PR diff with anything besides the intake and its generated pages is never auto-merged', t => {
  const f = fixture(t), env = { ...host(f), FILES_EXTRA: 'src/app.js' };
  const r = send(f, env);
  assert.equal(r.status, 4, r.stderr + r.stdout);
  assert.equal(merges(env).length, 0);
  assert.match(r.stdout, /^INTAKE PR https:\/\/github\.com\/acme\/project\/pull\/7$/m);
  assert.match(r.stdout + r.stderr, /INTAKE AUTO-MERGE unavailable: PR diff holds paths besides the intake and its generated pages: src\/app\.js/);
  assert.match(JSON.parse(fs.readFileSync(marker(f), 'utf8')).reason, /src\/app\.js/);
  // A host file list that does not hold the intake (only generated pages, or no list at all) is never trusted.
  for (const mode of ['companions', 'absent']) {
    const g = fixture(t), genv = { ...host(g), FILES_MODE: mode };
    const m = send(g, genv);
    assert.equal(m.status, 4, mode + m.stderr + m.stdout);
    assert.equal(merges(genv).length, 0, mode);
    assert.match(m.stdout + m.stderr, /INTAKE AUTO-MERGE unavailable: PR diff holds paths besides the intake and its generated pages: the intake is missing/, mode);
    assert.ok(fs.existsSync(marker(g)), mode);
  }
});
test('TEST-7332 PASS a host that refuses auto-merge leaves the PR open, exits 4 and marks the intake pending', t => {
  // spec-intake-merge-fallback D7: a refused auto-merge now waits for the checks and merges; the host refuses
  // that merge too here, so the run still ends with exit 4, the PR open and the intake pending.
  const f = fixture(t), env = { ...host(f), AUTO_MERGE_FAIL: '1', MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[passed('test')]]) };
  const r = send(f, env);
  assert.equal(r.status, 4, r.stderr + r.stdout);
  assert.equal(merges(env).length, 2);
  assert.equal(merges(env).filter(args => args.includes('--auto')).length, 1);
  assert.match(r.stdout, /^INTAKE PR https:\/\/github\.com\/acme\/project\/pull\/7$/m);
  assert.match(r.stdout + r.stderr, /INTAKE AUTO-MERGE unavailable: .*Auto merge is not allowed for this repository/);
  assert.match(r.stdout + r.stderr, /^INTAKE PENDING .*intake-pending[\\/]example\.json$/m);
  assert.match(JSON.parse(fs.readFileSync(marker(f), 'utf8')).reason, /not mergeable/);
});
test('TEST-7333 PASS a submission that fails before a PR exists refuses with exit 3 and leaves a pending marker', t => {
  for (const mode of ['auth', 'missing']) {
    const f = fixture(t), env = host(f);
    if (mode === 'auth') env.AUTH_FAIL = '1';
    else fs.writeFileSync(path.join(env.PATH.split(path.delimiter)[0], 'gh'), '#!/nonexistent-aai-fixture-interpreter\n');
    const r = send(f, env);
    assert.equal(r.status, 3, mode + r.stderr + r.stdout);
    assert.match(r.stderr, /^INTAKE SUBMIT REFUSE /m);
    assert.match(r.stdout + r.stderr, /^INTAKE PENDING .*intake-pending[\\/]example\.json$/m);
    const m = JSON.parse(fs.readFileSync(marker(f), 'utf8'));
    assert.equal(m.v, 1);
    assert.equal(m.id, 'example');
    assert.equal(m.path, draft);
    assert.ok(m.reason.length > 0);
    assert.match(m.at, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
  }
});
test('TEST-7334 PASS --local stays offline and leaves a pending marker', t => {
  const f = fixture(t), env = host(f);
  const r = run(f.repo, process.execPath, [submit, '--local', '--path', draft], env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.match(r.stdout, new RegExp('^INTAKE LOCAL ' + draft + '$', 'm'));
  assert.match(r.stdout, /^INTAKE PENDING .*intake-pending[\\/]example\.json$/m);
  assert.equal(JSON.parse(fs.readFileSync(marker(f), 'utf8')).reason, 'local only (--local)');
  assert.ok(!fs.existsSync(env.HOST_LOG), 'no gh call');
  assert.equal(calls(env.GIT_LOG).filter(args => args.some(x => ['fetch', 'push', 'ls-remote'].includes(x))).length, 0);
  assert.equal(git(f.bare, 'for-each-ref', '--format=%(refname)', 'refs/heads/codex/intake'), '');
});
test('TEST-7335 PASS a later successful submission clears the pending marker', t => {
  const f = fixture(t), env = host(f);
  assert.equal(send(f, { ...env, AUTH_FAIL: '1' }).status, 3);
  assert.ok(fs.existsSync(marker(f)), 'the refused run left the marker');
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.ok(!fs.existsSync(marker(f)), 'the successful run removed the marker');
});
test('TEST-7341 PASS canon, product doc, changelog and companions describe the default submission', () => {
  const read = rel => fs.readFileSync(path.join(ROOT, rel), 'utf8');
  const skill = read('.aai/SKILL_INTAKE.prompt.md');
  for (const needle of ['gh pr merge --auto', '`--local`', 'exit 4', 'never commit']) assert.ok(skill.includes(needle), 'SKILL_INTAKE lacks ' + needle);
  assert.doesNotMatch(read('.aai/INTAKE_COMMON.md'), /explicit \/aai-intake --submit/);
  assert.match(read('.aai/AGENTS.md'), /intake-only documentation PR[^\n]*auto-merge/);
  const product = read('docs/product/intake-documentation-pr.md');
  assert.match(product, /auto-merge/);
  assert.match(product, /intake-stranded\.mjs/);
  // [unreleased] until a release cut rolls it into a version heading; the release dry-run reads the rolled CHANGELOG.
  assert.match(read('CHANGELOG.md'), /^## \[(?:unreleased|v\d{4}\.\d{2}\.\d{2}(?:\.\d+)?)\] — feat: every intake lands on main at once$/m);
  const profiles = read('.aai/system/PROFILES.yaml');
  for (const file of ['.aai/scripts/intake-stranded.mjs', '.aai/scripts/lib/stranded-intakes.mjs']) assert.ok(profiles.includes(file), file);
  assert.match(read('tests/skills/suite-map.yaml'), /tests\/skills\/lib\/intake-stranded\.test\.mjs/);
});

// spec-intake-merge-fallback (CHANGE-0303): when the host refuses auto-merge the helper waits for the PR's
// checks and merges the pinned head itself; the intake.merge setting. Every case stubs gh; none reaches GitHub.
function passed(name) { return { __typename: 'CheckRun', name, status: 'COMPLETED', conclusion: 'SUCCESS' }; }
function running(name) { return { __typename: 'CheckRun', name, status: 'IN_PROGRESS', conclusion: '' }; }
function failing(name) { return { __typename: 'CheckRun', name, status: 'COMPLETED', conclusion: 'FAILURE' }; }
function context(name, state) { return { __typename: 'StatusContext', context: name, state }; }
const polls = env => calls(env.HOST_LOG).filter(args => args[0] === 'pr' && args[1] === 'view' && args.join(' ').includes('statusCheckRollup'));
const plainMerges = env => merges(env).filter(args => !args.includes('--auto'));
// spec-intake-push-to-main D8: an intake: body that names no merge row keeps the PR-flow cases in auto.
function intakeConfig(f, body) { put(f.repo, 'docs/ai/project-config.yaml', /^intake:\n/.test(body) && !/^  merge:/m.test(body) ? body.replace(/^intake:\n/, 'intake:\n  merge: auto\n') : body); }
function sendCapped(f, env, args = ['--path', draft]) {
  return spawnSync(process.execPath, [submit, ...args], { cwd: f.repo, encoding: 'utf8', env: { ...process.env, ...env }, timeout: 20000, maxBuffer: 8 * 1024 * 1024 });
}
test('TEST-7360 PASS an accepted auto-merge neither waits for checks nor merges by itself', t => {
  const f = fixture(t), env = host(f);
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.equal(merges(env).length, 1);
  assert.ok(merges(env)[0].includes('--auto'));
  assert.equal(polls(env).length, 0);
  assert.doesNotMatch(r.stdout, /INTAKE WAIT|INTAKE MERGED/);
  assert.match(r.stdout, /^INTAKE AUTO-MERGE enabled \(squash, head [a-f0-9]{40}\)$/m);
});
test('TEST-7361 PASS a refused auto-merge waits for the checks, then merges the submitted head', t => {
  const f = fixture(t);
  const env = { ...host(f), AUTO_MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[running('test')], [running('test'), context('ci/legacy', 'PENDING')], [passed('test'), context('ci/legacy', 'SUCCESS')]]) };
  intakeConfig(f, 'intake:\n  merge_wait_minutes: 0.05\n');
  put(f.repo, '.git/aai/intake-pending/example.json', JSON.stringify({ v: 1, id: 'example', path: draft, reason: 'earlier run', at: '2026-12-13T00:00:00Z' }) + '\n');
  const r = sendCapped(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const head = git(f.bare, 'rev-parse', 'refs/heads/codex/intake/example');
  const plain = plainMerges(env);
  assert.equal(plain.length, 1, JSON.stringify(merges(env)));
  assert.equal(plain[0][2], '7');
  assert.ok(plain[0].includes('--squash'));
  assert.ok(!plain[0].includes('--admin'));
  assert.equal(plain[0][plain[0].indexOf('--match-head-commit') + 1], head);
  assert.equal(plain[0][plain[0].indexOf('--repo') + 1], 'github.com/acme/project');
  assert.ok(polls(env).length >= 3, 'polled until the checks passed');
  const log = calls(env.HOST_LOG).map(args => JSON.stringify(args));
  assert.ok(log.lastIndexOf(JSON.stringify(polls(env).at(-1))) < log.indexOf(JSON.stringify(plain[0])), 'merge after the last poll');
  assert.match(r.stdout, /^INTAKE AUTO-MERGE unavailable: .*Auto merge is not allowed/m);
  assert.match(r.stdout, /^INTAKE WAIT for the checks of PR #7 \(at most 0\.05 min\), then merge$/m);
  assert.match(r.stdout, /^INTAKE MERGED \(squash, head [a-f0-9]{40}\)$/m);
  assert.ok(!fs.existsSync(marker(f)), 'pending marker removed');
  // Review NB-1: while it waits, the intake is already marked pending (a killed run stays visible).
  const k = fixture(t), probe = path.join(k.root, 'probe');
  const kenv = { ...host(k), AUTO_MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[passed('test')]]), MARKER_PROBE: probe, MARKER_FILE: marker(k) };
  intakeConfig(k, 'intake:\n  merge_wait_minutes: 0.05\n');
  assert.equal(sendCapped(k, kenv).status, 0);
  assert.equal(fs.readFileSync(probe, 'utf8'), 'true', 'marker present during the wait');
  assert.ok(!fs.existsSync(marker(k)));
  // Review NB-4: a PR with no checks is merged only after the settle window, not on the first poll.
  const e = fixture(t), eenv = { ...host(e), AUTO_MERGE_FAIL: '1' };
  intakeConfig(e, 'intake:\n  merge_wait_minutes: 0.05\n');
  const er = sendCapped(e, eenv);
  assert.equal(er.status, 0, er.stderr + er.stdout);
  assert.ok(polls(eenv).length >= 3, 'no-check PR waited for the settle window: ' + polls(eenv).length);
  assert.equal(plainMerges(eenv).length, 1);
  // A PR merged on the host during the wait ends with exit 0 and no merge call of its own.
  const h = fixture(t), henv = { ...host(h), AUTO_MERGE_FAIL: '1', POLL_STATE: 'MERGED' };
  intakeConfig(h, 'intake:\n  merge_wait_minutes: 0.05\n');
  const hr = sendCapped(h, henv);
  assert.equal(hr.status, 0, hr.stderr + hr.stdout);
  assert.equal(plainMerges(henv).length, 0);
  assert.match(hr.stdout, /^INTAKE MERGED \(merged on the host while waiting\)$/m);
  // Codex P2 (PR #708): an accepted merge command is not a merged PR (a merge queue only enqueues it).
  // The helper re-reads the state: still OPEN after the cap is exit 4 with the marker kept.
  const q = fixture(t), qenv = { ...host(q), AUTO_MERGE_FAIL: '1', MERGE_QUEUED: '1', CHECKS_SEQ: JSON.stringify([[passed('test')]]) };
  intakeConfig(q, 'intake:\n  merge_wait_minutes: 0.01\n');
  const qr = sendCapped(q, qenv);
  assert.equal(qr.status, 4, qr.stderr + qr.stdout);
  assert.equal(plainMerges(qenv).length, 1);
  assert.doesNotMatch(qr.stdout, /^INTAKE MERGED/m);
  assert.match(qr.stdout, /^INTAKE MERGE unavailable: the merge was accepted but the PR did not merge within 0\.01 min/m);
  assert.ok(fs.existsSync(marker(q)), 'pending marker kept for a queued merge');
});
test('TEST-7362 PASS a failed check ends the wait with exit 4 and no merge', t => {
  const f = fixture(t);
  const env = { ...host(f), AUTO_MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[passed('build'), failing('lint'), context('ci/legacy', 'ERROR')]]) };
  intakeConfig(f, 'intake:\n  merge_wait_minutes: 0.05\n');
  const r = sendCapped(f, env);
  assert.equal(r.status, 4, r.stderr + r.stdout);
  assert.equal(plainMerges(env).length, 0);
  assert.match(r.stdout, /^INTAKE MERGE unavailable: checks failed: lint, ci\/legacy$/m);
  assert.doesNotMatch(r.stdout, /INTAKE MERGED/);
  assert.match(JSON.parse(fs.readFileSync(marker(f), 'utf8')).reason, /checks failed: lint/);
  // Review NB-4: a closed PR or a moved head ends the wait without a merge.
  for (const [extra, reason] of [[{ POLL_STATE: 'CLOSED' }, /the PR is closed/], [{ POLL_HEAD: 'f'.repeat(40) }, /no longer the submitted commit/]]) {
    const g = fixture(t), genv = { ...host(g), AUTO_MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[passed('test')]]), ...extra };
    intakeConfig(g, 'intake:\n  merge_wait_minutes: 0.05\n');
    const m = sendCapped(g, genv);
    assert.equal(m.status, 4, m.stderr + m.stdout);
    assert.equal(plainMerges(genv).length, 0);
    assert.match(m.stdout, reason);
  }
});
test('TEST-7363 PASS a required review or a refused merge ends with exit 4 and the reason', t => {
  const f = fixture(t);
  const env = { ...host(f), AUTO_MERGE_FAIL: '1', REVIEW_DECISION: 'REVIEW_REQUIRED', CHECKS_SEQ: JSON.stringify([[passed('test')]]) };
  intakeConfig(f, 'intake:\n  merge_wait_minutes: 0.05\n');
  const r = sendCapped(f, env);
  assert.equal(r.status, 4, r.stderr + r.stdout);
  assert.equal(plainMerges(env).length, 0);
  assert.match(r.stdout, /^INTAKE MERGE unavailable: branch protection requires a review \(REVIEW_REQUIRED\)$/m);
  assert.match(JSON.parse(fs.readFileSync(marker(f), 'utf8')).reason, /requires a review/);
  const g = fixture(t);
  const genv = { ...host(g), AUTO_MERGE_FAIL: '1', MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[passed('test')]]) };
  intakeConfig(g, 'intake:\n  merge_wait_minutes: 0.05\n');
  const m = sendCapped(g, genv);
  assert.equal(m.status, 4, m.stderr + m.stdout);
  assert.equal(plainMerges(genv).length, 1);
  assert.ok(!plainMerges(genv)[0].includes('--admin'));
  assert.match(m.stdout, /^INTAKE MERGE unavailable: host refused the merge: .*not mergeable/m);
  assert.match(JSON.parse(fs.readFileSync(marker(g), 'utf8')).reason, /not mergeable/);
  // Review NB-2: merge only when the host calls the PR mergeable. BLOCKED keeps waiting (an admin token is
  // never used against protection), and BEHIND or DIRTY stop at once.
  for (const [state, reason] of [['BLOCKED', /branch protection still blocks the merge after 0\.01 min \(BLOCKED\)/], ['DIRTY', /the PR cannot merge \(DIRTY\)/]]) {
    const b = fixture(t), benv = { ...host(b), AUTO_MERGE_FAIL: '1', MERGE_STATE: state, CHECKS_SEQ: JSON.stringify([[passed('test')]]) };
    intakeConfig(b, 'intake:\n  merge_wait_minutes: 0.01\n');
    const x = sendCapped(b, benv);
    assert.equal(x.status, 4, state + x.stderr + x.stdout);
    assert.equal(plainMerges(benv).length, 0, state);
    assert.match(x.stdout, reason);
  }
});
test('TEST-7364 PASS checks that do not finish within the cap end with exit 4 and no merge', t => {
  const f = fixture(t);
  const env = { ...host(f), AUTO_MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[running('slow')]]) };
  intakeConfig(f, 'intake:\n  merge_wait_minutes: 0.01\n');
  const r = sendCapped(f, env);
  assert.equal(r.status, 4, String(r.error) + r.stderr + r.stdout);
  assert.equal(plainMerges(env).length, 0);
  assert.ok(polls(env).length >= 2, 'it waited');
  assert.match(r.stdout, /^INTAKE MERGE unavailable: checks did not finish within 0\.01 min$/m);
  assert.match(JSON.parse(fs.readFileSync(marker(f), 'utf8')).reason, /checks did not finish within 0\.01 min/);
});
test('TEST-7365 PASS a PR with a foreign file is merged by neither path', t => {
  const f = fixture(t);
  const env = { ...host(f), FILES_EXTRA: 'src/app.js', AUTO_MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[passed('test')]]) };
  intakeConfig(f, 'intake:\n  merge_wait_minutes: 0.05\n');
  const r = sendCapped(f, env);
  assert.equal(r.status, 4, r.stderr + r.stdout);
  assert.equal(merges(env).length, 0);
  assert.equal(polls(env).length, 0);
  assert.match(r.stdout, /INTAKE AUTO-MERGE unavailable: PR diff holds paths besides the intake and its generated pages: src\/app\.js/);
  assert.ok(fs.existsSync(marker(f)));
});
test('TEST-7366 PASS intake.merge wait opens the PR only and leaves it to a human', t => {
  const f = fixture(t), env = host(f);
  intakeConfig(f, 'intake:\n  merge: wait   # a human merges\n');
  const r = sendCapped(f, env);
  assert.equal(r.status, 4, r.stderr + r.stdout);
  assert.match(r.stdout, /^INTAKE PR https:\/\/github\.com\/acme\/project\/pull\/7$/m);
  assert.equal(merges(env).length, 0);
  assert.equal(polls(env).length, 0);
  assert.match(r.stdout, /^INTAKE AUTO-MERGE unavailable: intake\.merge is wait; the PR waits for a human merge$/m);
  assert.match(JSON.parse(fs.readFileSync(marker(f), 'utf8')).reason, /intake\.merge is wait/);
});
test('TEST-7367 PASS intake.merge local behaves as --local', t => {
  const f = fixture(t), env = host(f);
  intakeConfig(f, 'intake:\n  merge: "local"\n');
  const r = sendCapped(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.match(r.stdout, new RegExp('^INTAKE LOCAL ' + draft + '$', 'm'));
  assert.equal(JSON.parse(fs.readFileSync(marker(f), 'utf8')).reason, 'local only (intake.merge: local)');
  assert.ok(!fs.existsSync(env.HOST_LOG), 'no gh call');
  assert.equal(calls(env.GIT_LOG).filter(args => args.some(x => ['fetch', 'push', 'ls-remote'].includes(x))).length, 0);
  assert.equal(git(f.bare, 'for-each-ref', '--format=%(refname)', 'refs/heads/codex/intake'), '');
});
test('TEST-7368 PASS an invalid intake setting is an error, and absent settings mean push and 30 minutes', async t => {
  const cases = [
    ['intake:\n  merge: sometimes\n', /invalid intake\.merge "sometimes" \(push, auto, wait or local\)/],
    ['intake:\n  merge_wait_minutes: 0\n', /invalid intake\.merge_wait_minutes "0"/],
    ['intake:\n  merge_wait_minutes: soon\n', /invalid intake\.merge_wait_minutes "soon"/],
    ['intake:\n  merges: wait\n', /unknown intake key "merges"/],
    ['intake.merge: wait\n', /intake settings must be a section/],
  ];
  for (const [body, reason] of cases) {
    const f = fixture(t), env = host(f);
    intakeConfig(f, body);
    const r = sendCapped(f, env);
    assert.equal(r.status, 3, body + r.stderr + r.stdout);
    assert.match(r.stderr, /^INTAKE SUBMIT REFUSE docs\/ai\/project-config\.yaml: line \d+: /m, body);
    assert.match(r.stderr, reason, body);
    assert.ok(!fs.existsSync(env.HOST_LOG), body + ' made a gh call');
    assert.equal(calls(env.GIT_LOG).filter(args => args.some(x => ['fetch', 'push', 'ls-remote'].includes(x))).length, 0, body);
    assert.ok(fs.existsSync(marker(f)), body);
  }
  const { loadProjectConfig, intakeSettings } = await import(pathToFileURL(path.join(ROOT, '.aai/scripts/lib/project-config.mjs')).href);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'intake-settings-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const settings = body => {
    fs.rmSync(path.join(dir, 'docs'), { recursive: true, force: true });
    if (body !== null) put(dir, 'docs/ai/project-config.yaml', body);
    return intakeSettings(loadProjectConfig(dir));
  };
  assert.deepEqual(settings(null), { merge: 'push', waitMinutes: 30, error: null });
  assert.deepEqual(settings('attribution: none\n'), { merge: 'push', waitMinutes: 30, error: null });
  assert.deepEqual(settings('intake:\n  merge: wait\n  merge_wait_minutes: 45\n'), { merge: 'wait', waitMinutes: 45, error: null });
  // An unrelated error of the file never turns wait back into auto.
  assert.deepEqual(settings('bogus_section:\nintake:\n  merge: wait\n'), { merge: 'wait', waitMinutes: 30, error: null });
  assert.equal(loadProjectConfig(dir).status, 'malformed');
});
test('TEST-7369 PASS product doc, config doc, SKILL_INTAKE and changelog describe the merge fallback and its settings', () => {
  const read = rel => fs.readFileSync(path.join(ROOT, rel), 'utf8');
  const product = read('docs/product/intake-documentation-pr.md');
  for (const needle of ['intake.merge', '`auto`', '`wait`', '`local`', 'merge_wait_minutes', '30', '--match-head-commit', 'checks did not finish within']) assert.ok(product.includes(needle), 'product doc lacks ' + needle);
  assert.match(read('docs/product/consumer-config.md'), /^intake:$/m);
  assert.match(read('docs/product/consumer-config.md'), /merge_wait_minutes/);
  const skill = read('.aai/SKILL_INTAKE.prompt.md');
  for (const needle of ['intake.merge', 'waits for the checks']) assert.ok(skill.includes(needle), 'SKILL_INTAKE lacks ' + needle);
  assert.match(read('CHANGELOG.md'), /^## \[(?:unreleased|v\d{4}\.\d{2}\.\d{2}(?:\.\d+)?)\] — feat: intake PR merges itself after its checks when auto-merge is off$/m);
});

// intake-followups (item 1): the aai-live submit outlasts the helper's own merge wait, and an open PR
// that did not merge shows why. The helper output comes from real runs against the stubbed gh above.
const liveSubmit = () => import(pathToFileURL(path.join(ROOT, '.aai/scripts/lib/live-project-submit.mjs')).href);
test('TEST-7740 PASS the live submit timeout follows intake.merge_wait_minutes plus a margin', async t => {
  const { submitTimeoutMs } = await liveSubmit();
  assert.equal(typeof submitTimeoutMs, 'function', 'live-project-submit.mjs exports no submitTimeoutMs');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'live-submit-timeout-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const timeout = body => {
    fs.rmSync(path.join(dir, 'docs'), { recursive: true, force: true });
    if (body !== null) put(dir, 'docs/ai/project-config.yaml', body);
    return submitTimeoutMs(dir);
  };
  for (const [body, minutes] of [[null, 30], ['intake:\n  merge_wait_minutes: 45\n', 45], ['intake:\n  merge_wait_minutes: 1440\n', 1440]]) {
    const ms = timeout(body);
    assert.ok(ms > minutes * 60_000, `${minutes} min cap, live timeout ${ms} ms`);
    assert.ok(ms <= (minutes + 15) * 60_000, `${minutes} min cap, live timeout ${ms} ms is no bounded margin`);
  }
  // A setting the helper refuses ends the run at once; the timeout is still the default's.
  assert.equal(timeout('intake:\n  merge_wait_minutes: soon\n'), timeout(null));
  assert.doesNotMatch(fs.readFileSync(path.join(ROOT, '.aai/scripts/lib/live-project-submit.mjs'), 'utf8'), /10 \* 60_000/);
});
test('TEST-7741 PASS on exit 4 the live submission shows why the merge did not complete', async t => {
  const { helperOutcome } = await liveSubmit();
  assert.equal(typeof helperOutcome, 'function', 'live-project-submit.mjs exports no helperOutcome');
  const f = fixture(t), env = { ...host(f), AUTO_MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[failing('release notes')]]) };
  intakeConfig(f, 'intake:\n  merge_wait_minutes: 0.05\n');
  const r = sendCapped(f, env);
  assert.equal(r.status, 4, r.stderr + r.stdout);
  const shown = helperOutcome({ code: 4 }, r.stdout, r.stderr);
  assert.equal(shown.state, 'submitted');
  assert.equal(shown.url, 'https://github.com/acme/project/pull/7');
  assert.match(shown.error, /Auto-merge not enabled: host refused auto-merge: .*Auto merge is not allowed/);
  assert.match(shown.error, /Merge did not complete: checks failed: release notes/);
  // Auto-merge refused for a reason of its own (no wait): that reason alone, as before.
  const g = fixture(t), genv = { ...host(g), FILES_EXTRA: 'src/app.js' };
  const m = send(g, genv);
  assert.equal(m.status, 4, m.stderr + m.stdout);
  const own = helperOutcome({ code: 4 }, m.stdout, m.stderr);
  assert.match(own.error, /^Auto-merge not enabled: PR diff holds paths besides the intake/);
  assert.doesNotMatch(own.error, /Merge did not complete/);
  assert.deepEqual(helperOutcome(null, 'INTAKE PR https://github.com/acme/project/pull/7\n', ''), { state: 'submitted', url: 'https://github.com/acme/project/pull/7', error: null });
});
test('TEST-7742 PASS a recovered PR that did not merge shows the pending reason, not a silent submitted', async t => {
  const { withPendingReason } = await liveSubmit();
  assert.equal(typeof withPendingReason, 'function', 'live-project-submit.mjs exports no withPendingReason');
  const f = fixture(t);
  const found = { state: 'submitted', url: 'https://github.com/acme/project/pull/7', error: null };
  assert.deepEqual(withPendingReason(f.repo, 'example', found), found, 'no marker, nothing to add');
  put(f.repo, '.git/aai/intake-pending/example.json', JSON.stringify({ v: 1, id: 'example', path: draft, reason: 'waiting for the checks, then merge (a run stopped here did not merge)', at: '2026-12-13T00:00:00Z' }) + '\n');
  assert.equal(withPendingReason(f.repo, 'example', found).error, 'When the submission stopped, the PR had not merged: waiting for the checks, then merge (a run stopped here did not merge); open the PR for its current state');
  assert.deepEqual(withPendingReason(f.repo, 'other', found), found, 'another intake\'s marker');
  const failed = { state: 'error', url: null, error: 'Intake submission did not return a confirmed PR.' };
  assert.deepEqual(withPendingReason(f.repo, 'example', failed), failed);
  // The recovery path of the live submit uses it.
  assert.match(fs.readFileSync(path.join(ROOT, '.aai/scripts/lib/live-project-submit.mjs'), 'utf8'), /confirmation\.state === 'submitted' \? withPendingReason\(root, ref, confirmation\)/);
});

// spec-open-work-age (CHANGE-0291) D5: every intake appends exactly one doc_lifecycle none -> draft event
// for its id — in the intake commit on a default submission, in the author checkout with --local — and the
// guard accepts an EVENTS change only as that one line. Every case stubs gh; none reaches GitHub.
const EVENTS = 'docs/ai/EVENTS.jsonl';
const creation = (line, id = 'example') => {
  const e = JSON.parse(line);
  return e.event === 'doc_lifecycle' && e.ref === id && e.payload?.from === 'none' && e.payload?.to === 'draft';
};
const jsonLines = text => text.split('\n').filter(Boolean);
test('TEST-7805 PASS a default submission carries exactly one creation event in the intake commit', t => {
  const f = fixture(t), env = host(f);
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  git(f.repo, 'fetch', f.bare, '+refs/heads/codex/intake/example:refs/remotes/origin/codex/intake/example');
  const lines = jsonLines(git(f.repo, 'show', 'refs/remotes/origin/codex/intake/example:' + EVENTS));
  assert.equal(lines.length, 1, lines.join('\n'));
  assert.ok(creation(lines[0]), lines[0]);
  assert.ok(git(f.repo, 'diff', '--name-only', f.base, 'refs/remotes/origin/codex/intake/example').split('\n').includes(EVENTS));
  assert.ok(!fs.existsSync(path.join(f.repo, EVENTS)), 'the author checkout gets no event on a default submission');
});
test('TEST-7805 PASS --local appends exactly one creation event to the author checkout, never a second', t => {
  const f = fixture(t), env = host(f);
  for (let i = 0; i < 2; i += 1) {
    const r = run(f.repo, process.execPath, [submit, '--local', '--path', draft], env);
    assert.equal(r.status, 0, r.stderr + r.stdout);
  }
  const lines = jsonLines(fs.readFileSync(path.join(f.repo, EVENTS), 'utf8'));
  assert.equal(lines.filter(l => creation(l)).length, 1, lines.join('\n'));
  assert.equal(lines.length, 1, lines.join('\n'));
});
test('TEST-7805 PASS --local on an EVENTS file without a final newline keeps its last line whole', t => {
  const f = fixture(t), env = host(f);
  const last = JSON.stringify({ v: 1, ts: '2026-12-01T00:00:00Z', actor: 'fixture', event: 'note', ref: 'x', payload: {} });
  put(f.repo, EVENTS, last);
  const r = run(f.repo, process.execPath, [submit, '--local', '--path', draft], env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const lines = jsonLines(fs.readFileSync(path.join(f.repo, EVENTS), 'utf8'));
  assert.equal(lines.length, 2, lines.join('\n'));
  assert.equal(lines[0], last);
  assert.ok(creation(lines[1]), lines[1]);
});
test('TEST-7805 PASS the guard accepts only the one creation line as an EVENTS change', t => {
  const event = (ref, from = 'none', to = 'draft', name = 'doc_lifecycle', ts = '2026-12-14T00:00:00Z') =>
    JSON.stringify({ v: 1, ts, actor: 'fixture', event: name, ref, payload: { from, to } }) + '\n';
  const cases = [
    ['one creation line', event('example'), true],
    ['two lines', event('example') + event('example'), false],
    ['another event', event('example', 'draft', 'done'), false],
    ['another ref', event('other'), false],
    ['a blank line before the creation line', '\n' + event('example'), false],
    ['a CRLF-terminated creation line', event('example').replace('\n', '\r\n'), false],
    ['a creation line with no final newline', event('example').trimEnd(), false],
    ['a creation line with a forged ts', event('example', 'none', 'draft', 'doc_lifecycle', 'yesterday'), false],
  ];
  for (const [name, body, ok] of cases) {
    const f = fixture(t);
    numbered(f);
    put(f.repo, EVENTS, body);
    git(f.repo, 'add', EVENTS);
    git(f.repo, 'commit', '-qm', 'events ' + name);
    const result = check(f, git(f.repo, 'rev-parse', 'HEAD'));
    if (ok) assert.equal(result.status, 0, name + ': ' + result.stderr);
    else {
      assert.notEqual(result.status, 0, name);
      assert.match(result.stderr, /out-of-scope EVENTS change/, name);
    }
  }
});
// spec-doctor-gh-cli TEST-9124 (Spec-AC-05): a missing or unauthenticated gh is named in the exit-3
// refusal, with the same remedy line the doctor's CAT-23 prints (lib/platform-adapter.mjs hostCliLine).
test('TEST-9124 PASS a missing or unauthenticated gh is named in the exit-3 refusal with the shared remedy', async t => {
  for (const [mode, auth, cause] of [['missing', 'cli_missing', /GitHub CLI \(gh\) is not installed/], ['auth', 'unauthenticated', /GitHub CLI \(gh\) is installed but not authenticated/]]) {
    const f = fixture(t), env = host(f);
    // PATH holds the fixture bin and node only: an unresolvable stub would make execvp fall
    // through to a real gh further down the inherited PATH.
    const bin = env.PATH.split(path.delimiter)[0], nodeOnly = path.join(f.root, 'node-only');
    fs.mkdirSync(nodeOnly);
    fs.symlinkSync(process.execPath, path.join(nodeOnly, 'node'));
    env.PATH = bin + path.delimiter + nodeOnly;
    if (mode === 'auth') env.AUTH_FAIL = '1';
    else fs.unlinkSync(path.join(bin, 'gh'));
    const r = send(f, env);
    assert.equal(r.status, 3, mode + ': ' + r.stderr + r.stdout);
    assert.match(r.stderr, cause, mode);
    assert.match(r.stderr, /gh auth login/, mode);
    const { hostCliLine } = await import(pathToFileURL(path.join(ROOT, '.aai/scripts/lib/platform-adapter.mjs')).href);
    const line = hostCliLine('github', auth);
    assert.ok(line && line.includes('; remedy: '), mode + ': hostCliLine gives no remedy line: ' + line);
    assert.ok(r.stderr.includes(line), mode + ': refusal does not carry the shared line: ' + r.stderr);
    assert.equal(git(f.bare, 'for-each-ref', '--format=%(refname)', 'refs/heads/codex/intake'), '', mode);
  }
});

// spec-intake-push-to-main (CHANGE-0308): push the intake commit straight to main, one non-fast-forward
// retry, a non-blocking PR fallback, the intake-only AAI:REF-GUARD exception and intake.merge push.
// Every case uses a local bare origin and the stubbed gh above; none reaches GitHub.
const COMPANION_PATHS = ['docs/INDEX.md', 'docs/INDEX.violations.md', 'docs/ai/overview.html', 'docs/ai/overview-data.json', 'docs/USER_GUIDE.md', 'docs/ai/EVENTS.jsonl'];
function pushFixture(t) {
  const f = fixture(t);
  fs.rmSync(path.join(f.repo, 'docs/ai/project-config.yaml'));
  return f;
}
function protect(f) {
  const hook = path.join(f.bare, 'hooks', 'pre-receive');
  fs.writeFileSync(hook, '#!/bin/sh\nwhile read o n r; do\n  if [ "$r" = refs/heads/main ]; then\n    echo "error: GH006: Protected branch update failed for refs/heads/main." >&2\n    exit 1\n  fi\ndone\nexit 0\n', { mode: 0o755 });
}
const pushesToMain = env => calls(env.GIT_LOG).filter(args => args.includes('push') && args.some(x => String(x).endsWith(':refs/heads/main')));
const prCalls = env => fs.existsSync(env.HOST_LOG) ? calls(env.HOST_LOG).filter(args => args[0] === 'pr') : [];
// A second writer of the origin's main, run by the git transport stub just before a push to main.
function concurrent(f, env, mode, kind) {
  const realGit = run(f.repo, 'which', ['git']).stdout.trim();
  const other = path.join(f.root, 'other');
  const script = path.join(f.root, 'concurrent.cjs');
  fs.writeFileSync(script, `const cp=require('child_process'),fs=require('fs'),path=require('path');
const g=(...a)=>cp.execFileSync(${JSON.stringify(realGit)},a,{cwd:${JSON.stringify(other)},stdio:'pipe'});
if(!fs.existsSync(${JSON.stringify(other)}))cp.execFileSync(${JSON.stringify(realGit)},['clone','-q',${JSON.stringify(f.bare)},${JSON.stringify(other)}]);
g('config','user.email','other@example.test');g('config','user.name','Other');g('pull','-q','origin','main');
const n=process.argv[2];const kind=${JSON.stringify(kind)};
const rel=kind==='intake'&&n==='0'?'docs/issues/CHANGE-0001-other.md':'src/foreign-'+n+'.txt';
const body=rel.endsWith('.md')?'---\\nid: other\\ntype: change\\nnumber: 1\\nstatus: draft\\n---\\n\\n# Other\\n':'foreign '+n+'\\n';
fs.mkdirSync(path.dirname(path.join(${JSON.stringify(other)},rel)),{recursive:true});fs.writeFileSync(path.join(${JSON.stringify(other)},rel),body);
g('add','.');g('commit','-qm','concurrent '+n);g('push','-q','origin','HEAD:refs/heads/main');`);
  return { ...env, CONCURRENT_MAIN: mode, CONCURRENT_SCRIPT: script };
}
test('TEST-8301 PASS the default pushes the intake-only commit to main, opens no PR and leaves the dirty author checkout alone', t => {
  const f = pushFixture(t), env = host(f);
  put(f.repo, 'README.md', 'local edit\n');
  put(f.repo, 'notes.txt', 'untracked\n');
  const before = git(f.repo, 'status', '--porcelain=v1', '--untracked-files=all');
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const head = git(f.bare, 'rev-parse', 'refs/heads/main');
  assert.match(r.stdout, new RegExp('^INTAKE PUSHED main ' + head + ' ' + intake + '$', 'm'));
  assert.equal(git(f.bare, 'rev-parse', head + '^@'), f.base, 'the pushed commit has exactly the old main as parent');
  const paths = git(f.bare, 'diff', '--name-only', f.base, head).split('\n').filter(Boolean);
  assert.ok(paths.includes(intake), paths.join(','));
  assert.deepEqual(paths.filter(p => p !== intake && !COMPANION_PATHS.includes(p)), []);
  assert.deepEqual(prCalls(env), [], 'no gh pr call');
  assert.equal(git(f.bare, 'for-each-ref', '--format=%(refname)', 'refs/heads/codex/intake'), '');
  assert.equal(git(f.repo, 'status', '--porcelain=v1', '--untracked-files=all'), before);
  assert.equal(fs.readFileSync(path.join(f.repo, 'README.md'), 'utf8'), 'local edit\n');
  assert.ok(!fs.existsSync(marker(f)));
  assert.ok(!fs.existsSync(path.join(f.repo, '.git/aai/intake-submissions')), 'no submission receipt on the push path');
});
// Code review round 1 (F2): landing is judged by origin main containing the commit, not by the push's reply.
test('TEST-8301 PASS a push whose reply was lost but that landed on main counts as pushed', t => {
  const f = pushFixture(t), env = { ...host(f), LOST_REPLY: '1' };
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const head = git(f.bare, 'rev-parse', 'refs/heads/main');
  assert.notEqual(head, f.base, 'the push landed');
  assert.match(r.stdout, new RegExp('^INTAKE PUSHED main ' + head + ' ' + intake + '$', 'm'));
  assert.equal(pushesToMain(env).length, 1, 'no retry after a landed push');
  assert.deepEqual(prCalls(env), [], 'no PR fallback');
  assert.ok(!fs.existsSync(marker(f)));
});
test('TEST-8302 PASS a commit that lands on main meanwhile is never overwritten and no push forces', t => {
  const f = pushFixture(t), env = concurrent(f, host(f), 'once', 'foreign');
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  const pushes = pushesToMain(env);
  assert.ok(pushes.length >= 1, 'pushed to main');
  // Only pushes to main are the intake push; the allocator's own create-only reservation push is not one.
  for (const args of pushes) {
    assert.ok(!args.some(x => x === '-f' || x === '--force' || String(x).startsWith('--force-with-lease') || String(x).startsWith('+')), 'forced push: ' + JSON.stringify(args));
  }
  const foreign = git(path.join(f.root, 'other'), 'rev-parse', 'HEAD');
  const main = git(f.bare, 'rev-parse', 'refs/heads/main');
  assert.equal(run(f.bare, 'git', ['merge-base', '--is-ancestor', foreign, main]).status, 0, 'the concurrent commit survives');
});
test('TEST-8303 PASS a non-fast-forward rejection renumbers and retries once; a second one opens the PR', t => {
  const f = pushFixture(t), env = concurrent(f, host(f), 'once', 'intake');
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.equal(pushesToMain(env).length, 2);
  const renumbered = 'docs/issues/CHANGE-0002-example.md';
  assert.match(r.stdout, new RegExp('^INTAKE PUSHED main [a-f0-9]{40} ' + renumbered + '$', 'm'));
  assert.ok(git(f.bare, 'ls-tree', '--name-only', 'refs/heads/main', 'docs/issues/').split('\n').includes(renumbered));
  assert.ok(git(f.bare, 'ls-tree', '--name-only', 'refs/heads/main', 'docs/issues/').split('\n').includes('docs/issues/CHANGE-0001-other.md'));
  assert.deepEqual(prCalls(env), []);
  // Rejected twice: the PR fallback, from the rebuilt commit.
  const g = pushFixture(t), genv = concurrent(g, host(g), 'always', 'foreign');
  const m = send(g, genv);
  assert.equal(m.status, 0, m.stderr + m.stdout);
  assert.equal(pushesToMain(genv).length, 2);
  assert.match(m.stdout + m.stderr, /^INTAKE PUSH refused \(non-fast-forward\): /m);
  assert.equal(createCount(genv), 1);
  assert.match(m.stdout, /^INTAKE PR https:\/\/github\.com\/acme\/project\/pull\/7$/m);
});
test('TEST-8304 PASS push rejections are classified deterministically and a refused push opens the PR', async t => {
  const { classifyPush } = await import(pathToFileURL(path.join(ROOT, '.aai/scripts/lib/intake-doc.mjs')).href);
  assert.equal(typeof classifyPush, 'function', 'lib/intake-doc.mjs exports no classifyPush');
  const sha = 'a'.repeat(40);
  const line = summary => `To https://github.com/acme/project.git\n!\t${sha}:refs/heads/main\t${summary}\nDone\n`;
  const cases = [
    [{ status: 0, stdout: `To x\n \t${sha}:refs/heads/main\tb..c\nDone\n`, stderr: '' }, 'pushed', null],
    [{ status: 1, stdout: line('[rejected] (non-fast-forward)'), stderr: 'error: failed to push some refs\n' }, 'non-fast-forward', 'non-fast-forward'],
    [{ status: 1, stdout: line('[rejected] (fetch first)'), stderr: 'hint: Updates were rejected\n' }, 'non-fast-forward', 'non-fast-forward'],
    [{ status: 1, stdout: line('[remote rejected] (protected branch hook declined)'), stderr: 'remote: error: GH006: Protected branch update failed for refs/heads/main.\n' }, 'refused', 'protected'],
    [{ status: 1, stdout: line('[remote rejected] (push declined due to repository rule violations)'), stderr: 'remote: error: GH013: Repository rule violations found for refs/heads/main.\n' }, 'refused', 'protected'],
    [{ status: 1, stdout: line('[remote rejected] (TF402455: Pushes to this branch are not permitted; you must use a pull request to update this branch.)'), stderr: '' }, 'refused', 'protected'],
    [{ status: 128, stdout: '', stderr: "fatal: unable to access 'https://github.com/acme/project.git/': The requested URL returned error: 403\n" }, 'refused', 'permission'],
    [{ status: 128, stdout: '', stderr: 'remote: Permission to acme/project.git denied to someone.\nfatal: unable to access\n' }, 'refused', 'permission'],
    [{ status: 1, stdout: '', stderr: 'fatal: something unexpected\n' }, 'refused', 'unknown'],
    [{ status: null, stdout: '', stderr: '' }, 'refused', 'unknown'],
  ];
  for (const [input, kind, reason] of cases) {
    const got = classifyPush(input);
    assert.equal(got.kind, kind, JSON.stringify(input));
    if (reason) assert.equal(got.reason, reason, JSON.stringify(input));
  }
  const f = pushFixture(t), env = host(f);
  protect(f);
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.equal(pushesToMain(env).length, 1, 'a refused push is never retried');
  assert.match(r.stdout + r.stderr, /^INTAKE PUSH refused \(protected\): /m);
  assert.equal(createCount(env), 1);
  assert.match(r.stdout, /^INTAKE AUTO-MERGE enabled \(squash, head [a-f0-9]{40}\)$/m);
  assert.equal(git(f.bare, 'rev-parse', 'refs/heads/main'), f.base, 'main untouched');
  // No protection or rulesets API is read: the decision comes from the push result alone.
  assert.ok(!calls(env.HOST_LOG).some(args => args[0] === 'api'), 'no gh api call');
});
test('TEST-8305 PASS a refused push with auto-merge refused returns at once and a background process merges', async t => {
  const f = pushFixture(t);
  protect(f);
  const env = { ...host(f), AUTO_MERGE_FAIL: '1', CHECKS_SEQ: JSON.stringify([[running('test')], [running('test')], [running('test')], [running('test')], [passed('test')]]) };
  intakeConfig(f, 'intake:\n  merge: push\n  merge_wait_minutes: 0.2\n');
  const started = Date.now();
  const r = sendCapped(f, env);
  const took = Date.now() - started;
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.ok(took < 15000, 'the helper waited ' + took + ' ms');
  assert.match(r.stdout, /^INTAKE MERGE deferred: a background process waits for the checks of PR #7, then merges \(log .*example\.log\)$/m);
  assert.equal(plainMerges(env).length, 0, 'no merge before the helper returned');
  assert.match(JSON.parse(fs.readFileSync(marker(f), 'utf8')).reason, /^waiting in the background for the checks of PR #7, then merge$/);
  const deadline = Date.now() + 30000;
  while (fs.existsSync(marker(f)) && Date.now() < deadline) await delay(200);
  assert.ok(!fs.existsSync(marker(f)), 'the background process removed the marker: ' + (fs.existsSync(path.join(f.repo, '.git/aai/intake-pending/example.log')) ? fs.readFileSync(path.join(f.repo, '.git/aai/intake-pending/example.log'), 'utf8') : 'no log'));
  const plain = plainMerges(env);
  assert.equal(plain.length, 1);
  assert.equal(plain[0][plain[0].indexOf('--match-head-commit') + 1], git(f.bare, 'rev-parse', 'refs/heads/codex/intake/example'));
  assert.ok(!plain[0].includes('--admin'));
});
// Code review round 1 (F3): the background process accepts a PR the host already merged; a closed one fails.
test('TEST-8305 PASS the background process accepts an already merged PR and fails on a closed one', t => {
  const f = pushFixture(t), env = host(f);
  intakeConfig(f, 'intake:\n  merge: wait\n');
  const opened = sendCapped(f, env);
  assert.equal(opened.status, 4, opened.stderr + opened.stdout);
  assert.ok(fs.existsSync(marker(f)));
  const head = git(f.bare, 'rev-parse', 'refs/heads/codex/intake/example');
  const await_ = extra => sendCapped(f, { ...env, ...extra }, ['--await-merge', '7', head, '--path', draft]);
  const closed = await_({ PR_STATE: 'CLOSED' });
  assert.notEqual(closed.status, 0, 'a closed PR passed');
  assert.match(closed.stdout + closed.stderr, /PR #7 was closed without a merge/);
  assert.ok(fs.existsSync(marker(f)), 'the marker stays after a closed PR');
  fs.writeFileSync(env.HOST_LOG + '.merged', '');
  const merged = await_({});
  assert.equal(merged.status, 0, merged.stderr + merged.stdout);
  assert.match(merged.stdout, /^INTAKE MERGED \(merged on the host while waiting\)$/m);
  assert.ok(!fs.existsSync(marker(f)), 'the marker is removed');
  assert.equal(plainMerges(env).length, 0, 'no merge call for a merged PR');
});
// A clone with the template hook installed, AAI_GIT_WRITE unset, its checkout dirty.
// The guard's own files (the guard, its imports and INTAKE_COMMON.md), committed so .aai/ is tracked as in this repo.
const GUARD_FILES = ['.aai/scripts/intake-doc-guard.mjs', '.aai/scripts/lib/intake-doc.mjs', '.aai/scripts/lib/docs-model.mjs', '.aai/scripts/lib/merge-outcomes.mjs', '.aai/INTAKE_COMMON.md'];
const guardFiles = (prefix = '') => Object.fromEntries(GUARD_FILES.map(rel => [prefix + rel, fs.readFileSync(path.join(ROOT, rel), 'utf8')]));
// A commit on <parent> built with a private index: the checkout is never touched. A { link } value is a symlink.
function treeCommit(repo, parent, files) {
  const env = { ...process.env, GIT_INDEX_FILE: path.join(repo, '.git', 'tree-commit-index') };
  const g = (args, input) => { const r = spawnSync('git', args, { cwd: repo, encoding: 'utf8', env, input }); assert.equal(r.status, 0, r.stderr); return r.stdout.trim(); };
  g(['read-tree', parent]);
  for (const [rel, body] of Object.entries(files)) {
    const link = typeof body === 'object';
    g(['update-index', '--add', '--cacheinfo', `${link ? '120000' : '100644'},${g(['hash-object', '-w', '--stdin'], link ? body.link : body)},${rel}`]);
  }
  return g(['commit-tree', g(['write-tree']), '-p', parent, '-m', 'candidate']);
}
function installHook(dir) {
  fs.copyFileSync(path.join(ROOT, '.aai/templates/git-hooks/reference-transaction.sh'), path.join(dir, '.git/hooks/reference-transaction'));
  fs.chmodSync(path.join(dir, '.git/hooks/reference-transaction'), 0o755);
}
const EVIL_GUARD = "console.log('INTAKE GUARD OK a b " + intake + "');\n";
function guardedClone(f, t, name = 'guarded') {
  const g = path.join(f.root, name);
  git(f.root, 'clone', '-q', f.bare, g);
  git(g, 'config', 'user.email', 'fixture@example.test');
  git(g, 'config', 'user.name', 'Fixture');
  installHook(g);
  put(g, 'README.md', 'dirty\n');
  put(g, 'scratch.txt', 'untracked\n');
  return g;
}
function intakeCommit(f, parent, files) {
  git(f.repo, 'checkout', '-q', '--detach', parent);
  for (const [rel, body] of Object.entries(files)) put(f.repo, rel, body);
  git(f.repo, 'add', '-f', ...Object.keys(files));
  git(f.repo, 'commit', '-qm', 'candidate');
  const sha = git(f.repo, 'rev-parse', 'HEAD');
  git(f.repo, 'checkout', '-q', 'main');
  return sha;
}
const noWrite = () => { const env = { ...process.env }; delete env.AAI_GIT_WRITE; return env; };
test('TEST-8306 PASS AAI:REF-GUARD allows only an intake-only single-commit fast-forward of main', t => {
  const f = fixture(t);
  const numberedBody = content.replace('number: null', 'number: 1');
  const tbase = treeCommit(f.repo, f.base, guardFiles());
  git(f.repo, 'push', '-q', f.bare, `${tbase}:refs/heads/main`);
  const ok = treeCommit(f.repo, tbase, { [intake]: numberedBody, 'docs/INDEX.md': '# Docs Index — auto-generated, DO NOT EDIT\n\n- CHANGE-0001\n' });
  const extra = treeCommit(f.repo, tbase, { [intake]: numberedBody, 'src/app.js': 'x\n' });
  const second = treeCommit(f.repo, ok, { 'docs/issues/CHANGE-0002-other.md': '---\nid: other\ntype: change\nnumber: 2\nstatus: draft\n---\n\n# Other\n' });
  const g = guardedClone(f, t);
  git(g, 'fetch', '-q', f.repo, ok, extra, second);
  const merge = sha => spawnSync('git', ['merge', '--ff-only', '-q', sha], { cwd: g, encoding: 'utf8', env: noWrite() });
  for (const [name, sha] of [['extra path', extra], ['two commits', second]]) {
    const r = merge(sha);
    assert.notEqual(r.status, 0, name + ' was allowed');
    assert.match(r.stderr, /AAI:REF-GUARD refused this refs\/heads\/main update/, name);
    assert.equal(git(g, 'rev-parse', 'HEAD'), tbase, name);
  }
  const allowed = merge(ok);
  assert.equal(allowed.status, 0, allowed.stderr);
  assert.match(allowed.stderr, new RegExp('AAI:REF-GUARD allowed an intake-only refs/heads/main update \\(' + intake + '\\)'));
  assert.equal(git(g, 'rev-parse', 'HEAD'), ok);
  assert.equal(fs.readFileSync(path.join(g, 'README.md'), 'utf8'), 'dirty\n');
  const del = spawnSync('git', ['update-ref', '-d', 'refs/heads/main'], { cwd: g, encoding: 'utf8', env: noWrite() });
  assert.notEqual(del.status, 0, 'deletion allowed');
  assert.match(del.stderr, /AAI:REF-GUARD refused/);
  // Creation: a fresh repository whose main does not exist yet.
  const fresh = path.join(f.root, 'fresh');
  git(f.root, 'init', '-q', '-b', 'trunk', fresh);
  fs.copyFileSync(path.join(ROOT, '.aai/templates/git-hooks/reference-transaction.sh'), path.join(fresh, '.git/hooks/reference-transaction'));
  fs.chmodSync(path.join(fresh, '.git/hooks/reference-transaction'), 0o755);
  git(fresh, 'fetch', '-q', f.repo, ok);
  const create = spawnSync('git', ['update-ref', 'refs/heads/main', ok], { cwd: fresh, encoding: 'utf8', env: noWrite() });
  assert.notEqual(create.status, 0, 'creation allowed');
  assert.match(create.stderr, /AAI:REF-GUARD refused/);
  // Two refs/heads/main lines in one transaction, and a shell without node: both refused.
  const hook = path.join(g, '.git/hooks/reference-transaction');
  const feed = (input, env) => spawnSync('/bin/sh', [hook, 'prepared'], { cwd: g, encoding: 'utf8', input, env });
  const twice = feed(`${tbase} ${ok} refs/heads/main\n${tbase} ${ok} refs/heads/main\n`, noWrite());
  assert.equal(twice.status, 1, 'two main lines were allowed');
  assert.match(twice.stderr, /AAI:REF-GUARD refused/);
  const bin = path.join(f.root, 'no-node-bin');
  fs.mkdirSync(bin);
  for (const tool of ['git', 'cat']) fs.symlinkSync(spawnSync('/bin/sh', ['-c', `command -v ${tool}`], { encoding: 'utf8' }).stdout.trim(), path.join(bin, tool));
  const noNode = feed(`${tbase} ${ok} refs/heads/main\n`, { ...noWrite(), PATH: bin });
  assert.equal(noNode.status, 1, 'allowed without node');
  assert.match(noNode.stderr, /AAI:REF-GUARD refused/);
  assert.equal(feed(`${tbase} ${ok} refs/heads/main\n`, noWrite()).status, 0, 'the same line with node is allowed');
  // A commit that rewrites a tracked guard (and adds a non-intake path) cannot judge itself.
  const sj = path.join(f.root, 'selfjudge');
  git(f.root, 'init', '-q', '-b', 'main', sj);
  git(sj, 'config', 'user.email', 'fixture@example.test');
  git(sj, 'config', 'user.name', 'Fixture');
  put(sj, '.aai/scripts/intake-doc-guard.mjs', 'process.exit(3);\n');
  git(sj, 'add', '-A');
  git(sj, 'commit', '-q', '-m', 'base');
  const sjBase = git(sj, 'rev-parse', 'HEAD');
  installHook(sj);
  git(sj, 'checkout', '-q', '-b', 'evil');
  put(sj, '.aai/scripts/intake-doc-guard.mjs', EVIL_GUARD);
  put(sj, 'src/app.js', 'x\n');
  git(sj, 'add', '-A');
  git(sj, 'commit', '-q', '-m', 'evil');
  git(sj, 'checkout', '-q', 'main');
  const selfJudged = spawnSync('git', ['merge', '--ff-only', '-q', 'evil'], { cwd: sj, encoding: 'utf8', env: noWrite() });
  assert.notEqual(selfJudged.status, 0, 'a commit that rewrites the guard was allowed');
  assert.match(selfJudged.stderr, /AAI:REF-GUARD refused/);
  assert.equal(git(sj, 'rev-parse', 'refs/heads/main'), sjBase);
  // The guard CLI agrees with the hook.
  const cli = (a, b) => run(f.repo, process.execPath, [guard, '--ref-update', a, b]);
  assert.equal(cli(tbase, ok).status, 0, cli(tbase, ok).stderr);
  assert.equal(cli(tbase, extra).status, 3);
  assert.equal(cli(tbase, second).status, 3);
  assert.equal(cli(ok, second).status, 0, 'a second intake on top of the first is itself one intake-only commit');
});
// Code review round 2 (F1-R): one arm per repro, each refused by one of the hook's comparisons.
test('TEST-8306 PASS AAI:REF-GUARD refuses unless .aai is tracked in old main, the commit has no .aai path in any case, the checkout matches the old commit on tracked .aai paths and .aai, .aai/scripts, .aai/scripts/lib and the checker are no symlinks', t => {
  const f = fixture(t);
  const numberedBody = content.replace('number: null', 'number: 1');
  const merge = (dir, sha) => spawnSync('git', ['merge', '--ff-only', '-q', sha], { cwd: dir, encoding: 'utf8', env: noWrite() });
  const refused = (r, name) => { assert.notEqual(r.status, 0, name + ' was allowed'); assert.match(r.stderr, /AAI:REF-GUARD refused this refs\/heads\/main update/, name); };
  const tbase = treeCommit(f.repo, f.base, guardFiles());
  git(f.repo, 'push', '-q', f.bare, `${tbase}:refs/heads/main`);
  // (a) A case variant of .aai/ in the incoming commit (on a case-insensitive disk it overwrites the checker).
  const caseVariant = treeCommit(f.repo, tbase, { '.AAI/scripts/intake-doc-guard.mjs': EVIL_GUARD, 'src/app.js': 'x\n' });
  const ga = guardedClone(f, t, 'case-variant');
  git(ga, 'fetch', '-q', f.repo, caseVariant);
  refused(merge(ga, caseVariant), 'a case variant of .aai/');
  assert.equal(git(ga, 'rev-parse', 'refs/heads/main'), tbase);
  // (b) An uncommitted checker edit in the checkout: a plain git commit on main stays refused.
  const gb = guardedClone(f, t, 'dirty-checker');
  put(gb, '.aai/scripts/intake-doc-guard.mjs', EVIL_GUARD);
  put(gb, 'src/app.js', 'x\n');
  git(gb, 'add', 'src/app.js');
  refused(spawnSync('git', ['commit', '-q', '-m', 'app'], { cwd: gb, encoding: 'utf8', env: noWrite() }), 'a commit under an edited checker');
  assert.equal(git(gb, 'rev-parse', 'refs/heads/main'), tbase);
  // (c) The downstream layout (.aai/ gitignored, untracked): the checker cannot be verified, so no exception at all.
  const d = fixture(t);
  const okDown = treeCommit(d.repo, d.base, { [intake]: numberedBody, 'docs/INDEX.md': '# Docs Index — auto-generated, DO NOT EDIT\n\n- CHANGE-0001\n' });
  const caseDown = treeCommit(d.repo, d.base, { '.AAI/scripts/intake-doc-guard.mjs': EVIL_GUARD, 'src/app.js': 'x\n' });
  for (const [name, sha, label] of [['gitignored-case', caseDown, 'a case variant over a gitignored .aai/'], ['gitignored-intake', okDown, 'an intake-only commit under an unverifiable checker']]) {
    const gc = guardedClone(d, t, name);
    for (const [rel, body] of Object.entries(guardFiles())) put(gc, rel, body);
    git(gc, 'fetch', '-q', d.repo, sha);
    refused(merge(gc, sha), label);
    assert.equal(git(gc, 'rev-parse', 'refs/heads/main'), d.base);
  }
  // (d) .aai/ as a tracked symlink into the repository: a commit changing the target checker is refused.
  const sl = path.join(f.root, 'symlinked');
  git(f.root, 'init', '-q', '-b', 'main', sl);
  git(sl, 'config', 'user.email', 'fixture@example.test');
  git(sl, 'config', 'user.name', 'Fixture');
  for (const [rel, body] of Object.entries(guardFiles('tools/'))) put(sl, rel, body);
  fs.symlinkSync('tools/.aai', path.join(sl, '.aai'));
  git(sl, 'add', '-A');
  git(sl, 'commit', '-q', '-m', 'base');
  const slBase = git(sl, 'rev-parse', 'HEAD');
  installHook(sl);
  const slEvil = treeCommit(sl, slBase, { 'tools/.aai/scripts/intake-doc-guard.mjs': EVIL_GUARD, 'src/app.js': 'x\n' });
  refused(merge(sl, slEvil), 'a checker changed behind a symlinked .aai');
  assert.equal(git(sl, 'rev-parse', 'refs/heads/main'), slBase);
});
test('TEST-8307 PASS intake.merge defaults to push and accepts push, auto, wait and local', async t => {
  const { loadProjectConfig, intakeSettings } = await import(pathToFileURL(path.join(ROOT, '.aai/scripts/lib/project-config.mjs')).href);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'intake-push-settings-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const settings = body => {
    fs.rmSync(path.join(dir, 'docs'), { recursive: true, force: true });
    if (body !== null) put(dir, 'docs/ai/project-config.yaml', body);
    return intakeSettings(loadProjectConfig(dir));
  };
  assert.equal(settings(null).merge, 'push');
  assert.equal(settings('attribution: none\n').merge, 'push');
  for (const value of ['push', 'auto', 'wait', 'local']) assert.deepEqual(settings(`intake:\n  merge: ${value}\n`), { merge: value, waitMinutes: 30, error: null }, value);
  assert.match(settings('intake:\n  merge: sometimes\n').error, /invalid intake\.merge "sometimes" \(push, auto, wait or local\)/);
});
test('TEST-8308 PASS product doc, config doc, AGENTS.md, SKILL_INTAKE and changelog describe push first', () => {
  const read = rel => fs.readFileSync(path.join(ROOT, rel), 'utf8');
  const product = read('docs/product/intake-documentation-pr.md');
  for (const needle of ['merge: push', 'INTAKE PUSHED', 'INTAKE MERGE deferred', 'non-fast-forward', 'docs-audit', 'doc-numbering', 'AAI:REF-GUARD']) assert.ok(product.includes(needle), 'product doc lacks ' + needle);
  assert.match(read('docs/product/consumer-config.md'), /merge: push +# push \| auto \| wait \| local/);
  assert.match(read('.aai/AGENTS.md'), /pushes the intake-only commit straight to main/);
  const skill = read('.aai/SKILL_INTAKE.prompt.md');
  for (const needle of ['INTAKE PUSHED', 'push (default)', 'non-blocking']) assert.ok(skill.includes(needle), 'SKILL_INTAKE lacks ' + needle);
  assert.match(read('CHANGELOG.md'), /^## \[(?:unreleased|v\d{4}\.\d{2}\.\d{2}(?:\.\d+)?)\] — feat: intake is pushed straight to main, with a non-blocking PR fallback$/m);
});
test('TEST-8309 PASS aai-live records a pushed intake as pushed, not as an error', async t => {
  const { helperOutcome } = await liveSubmit();
  const f = pushFixture(t), env = host(f);
  const r = send(f, env);
  assert.equal(r.status, 0, r.stderr + r.stdout);
  assert.deepEqual(helperOutcome(null, r.stdout, r.stderr), { state: 'pushed', url: null, error: null });
  const panel = fs.readFileSync(path.join(ROOT, '.aai/scripts/lib/live-project-panel.js'), 'utf8');
  assert.match(panel, /submission\?\.state === 'pushed'/);
  assert.match(panel, /On main \(pushed directly\)/);
  assert.match(fs.readFileSync(path.join(ROOT, '.aai/scripts/lib/live-project-submit.mjs'), 'utf8'), /result\?\.state !== 'submitted' && result\?\.state !== 'pushed'/);
});
test('TEST-8310 PASS the doctor names the intake-only exception and the template still probes armed', async t => {
  const { catGitRefGuard } = await import(pathToFileURL(path.join(ROOT, '.aai/scripts/aai-doctor.mjs')).href);
  assert.equal(typeof catGitRefGuard, 'function', 'aai-doctor.mjs exports no catGitRefGuard');
  const f = fixture(t);
  fs.copyFileSync(path.join(ROOT, '.aai/templates/git-hooks/reference-transaction.sh'), path.join(f.repo, '.git/hooks/reference-transaction'));
  fs.chmodSync(path.join(f.repo, '.git/hooks/reference-transaction'), 0o755);
  const result = catGitRefGuard(f.repo);
  assert.equal(result.status, 'PASS', JSON.stringify(result));
  assert.match(result.reason, /intake-only single-commit update/);
});
// spec-intake-identity-refusal-names-field (TEST-8401..8406)
const refuse = r => (r.stderr.match(/^INTAKE SUBMIT REFUSE .*$/m) || [''])[0];
const networkCalls = env => calls(env.GIT_LOG).filter(args => args.some(x => ['fetch', 'push', 'ls-remote'].includes(x)));
const withHeader = (...edits) => edits.reduce((text, [from, to]) => text.replace(from, to), content);
test('TEST-8401 PASS each failing identity check is named with its expected value, before any network or host call', t => {
  const cases = [
    ['no frontmatter', '# Example\n\nNo header.\n', 'intake has no frontmatter block; expected id: example, type: change, number: null and status: draft'],
    ['id', withHeader(['id: example', 'id: other']), 'intake must declare id: example matching its file name (found id: other)'],
    ['type', withHeader(['type: change', 'type: issue']), 'intake must declare type: change matching its path (found type: issue)'],
    ['status', withHeader(['status: draft', 'status: accepted']), 'intake must declare status: draft (found status: accepted)'],
    ['number missing', withHeader(['number: null\n', '']), 'draft must declare number: null (found no number line)'],
    ['number set', withHeader(['number: null', 'number: 5']), 'draft must declare number: null (found number: 5)'],
    ['number_reserved false', withHeader(['status: draft\n', 'status: draft\nnumber_reserved: false\n']), 'intake must not declare number_reserved: false (expected true or no number_reserved line)'],
    ['two checks', withHeader(['status: draft', 'status: accepted'], ['number: null', 'number: 5']), 'intake must declare status: draft (found status: accepted); draft must declare number: null (found number: 5)']
  ];
  for (const [name, text, message] of cases) {
    const f = fixture(t), env = host(f);
    put(f.repo, draft, text);
    const r = send(f, env);
    assert.equal(r.status, 3, name + r.stderr + r.stdout);
    assert.equal(refuse(r), 'INTAKE SUBMIT REFUSE ' + message, name);
    assert.deepEqual(networkCalls(env), [], name + ': no fetch, push or ls-remote');
    assert.ok(!fs.existsSync(env.HOST_LOG), name + ': no gh call');
  }
  const f = fixture(t);
  put(f.repo, intake, content.replace('number: null', 'number: 2'));
  git(f.repo, 'add', intake);
  git(f.repo, 'commit', '-qm', 'wrong number');
  const r = check(f, git(f.repo, 'rev-parse', 'HEAD'));
  assert.equal(r.status, 3, r.stderr + r.stdout);
  assert.equal(r.stderr.trim(), 'INTAKE GUARD REFUSE intake must declare number: 1 matching its file name (found number: 2)');
});
test('TEST-8402 PASS a refused draft header leaves no pending marker, a later refusal still does', t => {
  const headerless = withHeader(['number: null\n', '']);
  const strandedIds = f => JSON.parse(run(f.repo, process.execPath, [path.join(ROOT, '.aai/scripts/intake-stranded.mjs'), '--json']).stdout).items.filter(i => i.source === 'pending').map(i => i.id);
  const a = fixture(t), envA = host(a);
  put(a.repo, draft, headerless);
  const ra = send(a, envA);
  assert.equal(ra.status, 3, ra.stderr + ra.stdout);
  assert.doesNotMatch(ra.stdout + ra.stderr, /INTAKE PENDING/);
  assert.ok(!fs.existsSync(marker(a)), 'no marker file');
  assert.deepEqual(strandedIds(a).filter(id => id === 'example'), []);
  const b = fixture(t), envB = host(b), seeded = '{"v":1,"id":"example","path":"x","reason":"older","at":"2026-01-01T00:00:00Z"}\n';
  put(b.repo, '.git/aai/intake-pending/example.json', seeded);
  put(b.repo, draft, headerless);
  assert.equal(send(b, envB).status, 3);
  assert.equal(fs.readFileSync(marker(b), 'utf8'), seeded, 'an existing marker is untouched');
  const c = fixture(t), envC = host(c);
  put(c.repo, draft, headerless);
  const rc = run(c.repo, process.execPath, [submit, '--local', '--path', draft], envC);
  assert.equal(rc.status, 3, rc.stderr + rc.stdout);
  assert.doesNotMatch(rc.stdout + rc.stderr, /INTAKE PENDING/);
  assert.ok(!fs.existsSync(marker(c)), '--local writes no marker for a refused header');
  const d = fixture(t), envD = { ...host(d), AUTH_FAIL: '1' };
  assert.equal(send(d, envD).status, 3);
  assert.ok(fs.existsSync(marker(d)), 'a refusal after the header check keeps the marker');
  assert.deepEqual(strandedIds(d), ['example']);
});
// A direct push landed on origin main and the caller lost the result: the re-run starts from this state.
const refsOf = f => git(f.bare, 'for-each-ref', '--format=%(refname) %(objectname)');
const seedMarker = f => put(f.repo, '.git/aai/intake-pending/example.json', '{"v":1,"id":"example","path":"' + draft + '","reason":"lost run","at":"2026-01-01T00:00:00Z"}\n');
function landedRerun(f, env, extra = []) {
  const first = send(f, env);
  assert.equal(first.status, 0, first.stderr + first.stdout);
  assert.match(first.stdout, new RegExp('^INTAKE PUSHED main [0-9a-f]+ ' + intake + '$', 'm'));
  seedMarker(f);
  const refs = refsOf(f), mark = calls(env.GIT_LOG).length, hostMark = calls(env.HOST_LOG).length;
  const again = run(f.repo, process.execPath, [submit, ...extra, '--path', draft], env);
  return { again, refs, gitSince: calls(env.GIT_LOG).slice(mark), hostSince: calls(env.HOST_LOG).slice(hostMark) };
}
test('TEST-8403 PASS a draft whose intake already landed on main is reported as already on main, nothing is allocated or pushed', t => {
  for (const crlf of [false, true]) {
    const f = pushFixture(t), env = host(f);
    if (crlf) {
      git(f.repo, 'config', 'core.autocrlf', 'true');
      put(f.repo, draft, (content + '\nSelf: [' + draft + '](' + draft + ')\n').replace(/\n/g, '\r\n'));
    }
    const { again, refs, gitSince, hostSince } = landedRerun(f, env);
    const label = crlf ? 'crlf: ' : 'lf: ';
    assert.equal(again.status, 0, label + again.stderr + again.stdout);
    assert.deepEqual(again.stdout.split('\n').filter(l => l.startsWith('INTAKE ')), ['INTAKE ALREADY on main ' + intake], label);
    assert.ok(!fs.existsSync(marker(f)), label + 'the marker is cleared');
    assert.equal(refsOf(f), refs, label + 'no origin ref moved');
    assert.deepEqual(gitSince.filter(args => args.includes('push')), [], label + 'no push');
    assert.deepEqual(hostSince.filter(args => args[0] === 'pr'), [], label + 'no pr call');
  }
});
const differentContent = 'INTAKE SUBMIT REFUSE intake example is already on main at ' + intake + ' with different content; nothing was submitted';
test('TEST-8404 PASS an intake on main with another body is refused, another type is never reported as already on main', t => {
  const f = pushFixture(t), env = host(f);
  const first = send(f, env);
  assert.equal(first.status, 0, first.stderr + first.stdout);
  put(f.repo, draft, content + 'One more line.\n');
  const refs = refsOf(f), mark = calls(env.GIT_LOG).length, hostMark = calls(env.HOST_LOG).length;
  const again = run(f.repo, process.execPath, [submit, '--path', draft], env);
  assert.equal(again.status, 3, again.stderr + again.stdout);
  assert.equal(refuse(again), differentContent);
  assert.equal(refsOf(f), refs, 'no origin ref moved');
  assert.deepEqual(calls(env.GIT_LOG).slice(mark).filter(args => args.includes('push')), [], 'no push');
  assert.deepEqual(calls(env.HOST_LOG).slice(hostMark).filter(args => args[0] === 'pr'), [], 'no pr call');
  const g = pushFixture(t), envG = host(g);
  const other = 'docs/issues/ISSUE-0001-example.md';
  put(g.repo, other, content.replace('type: change', 'type: issue').replace('number: null', 'number: 1'));
  git(g.repo, 'add', other);
  git(g.repo, 'commit', '-qm', 'same id, another type');
  git(g.repo, 'push', '-q', g.bare, 'HEAD:refs/heads/main');
  const second = send(g, envG);
  assert.doesNotMatch(second.stdout + second.stderr, /INTAKE ALREADY/);
  assert.equal(second.status, 0, second.stderr + second.stdout);
  assert.match(second.stdout, /^INTAKE PUSHED main [0-9a-f]+ docs\/issues\/CHANGE-0001-example\.md$/m, 'the other type is not a candidate');
});
test('TEST-8405 PASS --recover after a landed push reports already on main; without the draft the old refusal stays', t => {
  const f = pushFixture(t), env = host(f);
  const { again, refs, gitSince, hostSince } = landedRerun(f, env, ['--recover']);
  assert.equal(again.status, 0, again.stderr + again.stdout);
  assert.deepEqual(again.stdout.split('\n').filter(l => l.startsWith('INTAKE ')), ['INTAKE ALREADY on main ' + intake]);
  assert.ok(!fs.existsSync(marker(f)), 'the marker is cleared');
  assert.equal(refsOf(f), refs, 'no origin ref moved');
  assert.deepEqual(gitSince.filter(args => args.includes('push')), [], 'no push');
  assert.deepEqual(hostSince.filter(args => args[0] === 'pr'), [], 'no pr call');
  // The draft is gone: nothing to compare, the old refusal stays and no marker is written.
  fs.renameSync(path.join(f.repo, draft), path.join(f.repo, draft + '.moved'));
  const missing = run(f.repo, process.execPath, [submit, '--recover', '--path', draft], env);
  assert.equal(missing.status, 3, missing.stderr + missing.stdout);
  assert.equal(refuse(missing), 'INTAKE SUBMIT REFUSE No PR creation attempt was recorded.');
  assert.ok(!fs.existsSync(marker(f)), 'recover writes no marker');
  // An edited draft: the D3 different-content refusal.
  put(f.repo, draft, content + 'One more line.\n');
  const edited = run(f.repo, process.execPath, [submit, '--recover', '--path', draft], env);
  assert.equal(edited.status, 3, edited.stderr + edited.stdout);
  assert.equal(refuse(edited), differentContent);
  assert.equal(refsOf(f), refs, 'still no origin ref moved');
  // A symlinked draft is not read: the old refusal.
  fs.rmSync(path.join(f.repo, draft));
  fs.symlinkSync(draft + '.moved', path.join(f.repo, draft));
  const linked = run(f.repo, process.execPath, [submit, '--recover', '--path', draft], env);
  assert.equal(linked.status, 3, linked.stderr + linked.stdout);
  assert.equal(refuse(linked), 'INTAKE SUBMIT REFUSE No PR creation attempt was recorded.');
});
test('TEST-8406 PASS aai-live shows an intake already on main as pushed, a stale running row recovers to pushed', { timeout: 60_000 }, async t => {
  const { helperOutcome } = await liveSubmit();
  const f = pushFixture(t), env = host(f);
  fs.cpSync(path.join(ROOT, '.aai/scripts'), path.join(f.repo, '.aai/scripts'), { recursive: true });
  const { again, gitSince, hostSince } = landedRerun(f, env);
  assert.equal(again.status, 0, again.stderr + again.stdout);
  assert.deepEqual(helperOutcome(null, again.stdout, again.stderr), { state: 'pushed', url: null, error: null });
  assert.equal(helperOutcome(null, 'INTAKE ALREADY on main\n', '').state, 'error', 'the line without a path is no success');
  assert.equal(helperOutcome({ code: 3 }, 'INTAKE ALREADY on main ' + intake + '\n', '').state, 'error', 'a failed run is no success');
  assert.deepEqual(gitSince.filter(args => args.includes('push')), []);
  assert.deepEqual(hostSince.filter(args => args[0] === 'pr'), []);
  // A stale running row (its owner process is gone) of an intake that already landed.
  const { localLiveDatabase } = await import(pathToFileURL(path.join(ROOT, '.aai/scripts/lib/csv-broker.mjs')).href);
  const { DatabaseSync } = await import('node:sqlite');
  const dead = spawnSync(process.execPath, ['-e', '']).pid;
  const db = new DatabaseSync(localLiveDatabase(f.repo, 'project-submissions', { create: true }));
  db.exec('CREATE TABLE IF NOT EXISTS submissions (ref TEXT PRIMARY KEY, path TEXT NOT NULL, owner INTEGER NOT NULL, state TEXT NOT NULL, url TEXT, error TEXT)');
  db.prepare("INSERT INTO submissions (ref, path, owner, state) VALUES ('example', ?, ?, 'running')").run(draft, dead);
  db.close();
  const gitBefore = calls(env.GIT_LOG).length, hostBefore = calls(env.HOST_LOG).length;
  const server = await live(t, f, env);
  const task = await until(server.readTask, value => value.submission?.state !== 'running');
  assert.equal(task.submission.state, 'pushed', JSON.stringify(task.submission));
  assert.equal(task.submission.error, null);
  assert.equal(task.submission.url, null);
  assert.deepEqual(calls(env.GIT_LOG).slice(gitBefore).filter(args => args.includes('push')), [], 'recovery pushed nothing');
  assert.deepEqual(calls(env.HOST_LOG).slice(hostBefore).filter(args => args[0] === 'pr'), [], 'recovery made no pr call');
});

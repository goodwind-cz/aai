// Real disposable Git refs, with a transport shim for ambiguous network outcomes.
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
const [root, repo, bare, id] = process.argv.slice(2);
const realGit = execFileSync('which', ['git'], {encoding:'utf8'}).trim();
const git = (...args) => execFileSync(realGit, args, {cwd:repo, encoding:'utf8', stdio:['ignore','pipe','pipe']}).trim();
const bin = path.join(repo, 'shim'); fs.mkdirSync(bin);
const planPath = path.join(repo,'plan.json'), trace = path.join(repo,'trace.jsonl');
fs.writeFileSync(path.join(bin,'git'), `#!${process.execPath}
const fs=require('node:fs'), cp=require('node:child_process');
const args=process.argv.slice(2), p=JSON.parse(fs.readFileSync(${JSON.stringify(planPath)}));
fs.appendFileSync(${JSON.stringify(trace)},JSON.stringify({args,time:Date.now()})+'\\n');
let ref=args.find(a=>a.includes(':refs/aai/docnums/'));
const release=ref&&ref.startsWith(':');
let rule=p.rules.find(r=>args[0]===r.op&&(!r.ref||args.some(a=>a.includes(':refs/aai/docnums/')&&a.endsWith(r.ref)))&&(r.release===undefined||r.release===!!release));
if(rule?.skip){rule.skip--;fs.writeFileSync(${JSON.stringify(planPath)},JSON.stringify(p));rule=undefined;}
if(rule?.ref)ref=args.find(a=>a.includes(':refs/aai/docnums/')&&a.endsWith(rule.ref));
const real=()=>cp.spawnSync(${JSON.stringify(realGit)},args,{encoding:'utf8'});
if(rule){
 if(rule.once){p.rules=p.rules.filter(r=>r!==rule); fs.writeFileSync(${JSON.stringify(planPath)},JSON.stringify(p));}
 if(rule.action==='land'||rule.action==='land-foreign'){
  const r=real(); if(r.status)process.exit(r.status);
 }
 if(rule.action==='foreign'||rule.action==='land-foreign') cp.execFileSync(${JSON.stringify(realGit)},['--git-dir',${JSON.stringify(bare)},'update-ref',ref.split(':').pop(),p.foreign]);
 if(rule.action==='first-only'){const one=args.map(a=>a==='origin'?${JSON.stringify(bare)}:a);const r=cp.spawnSync(${JSON.stringify(realGit)},one,{encoding:'utf8'});if(r.status)process.exit(r.status);}
 if(rule.action==='replace-before-fail') cp.execFileSync(${JSON.stringify(realGit)},['--git-dir',p.replaceEndpoint||${JSON.stringify(bare)},'update-ref',p.replaceRef,p.foreign]);
 if(rule.action==='malformed'){process.stdout.write('broken remote response\\n');process.exit(0);}
 if(rule.action==='fail'||rule.action==='replace-before-fail'){
  process.stderr.write('stale info https://user:secret@example.com/repo\\nLocking support detected on remote "origin". Consider enabling it with:\\n');process.exit(1);
 }
 if(rule.partial)process.stderr.write('stale info https://user:secret@example.com/repo\\n');
 Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,3500); process.exit(1);
}
const r=real();process.stdout.write(r.stdout||'');process.stderr.write(r.stderr||'');process.exit(r.status??1);
`); fs.chmodSync(path.join(bin,'git'),0o755);
git('push','origin','HEAD:refs/heads/main');
const foreign=git('rev-parse','HEAD');
const a='refs/aai/docnums/FAMA-0001', b='refs/aai/docnums/FAMB-0001';
function configure(rules=[], azure=false, extra={}) {
 fs.writeFileSync(planPath,JSON.stringify({rules,foreign,...extra})); fs.writeFileSync(trace,'');
 fs.writeFileSync(path.join(repo,'docs/ai/pr-config.yaml'),`platform: ${azure?'azure':'github'}\n`);
}
function refs(){return git('--git-dir',bare,'for-each-ref','--format=%(refname) %(objectname)','refs/aai/docnums');}
const pushTimings = path.join(repo, 'push-timings.jsonl');
// The allocator process owns this timer. A timed-out Git shim is killed before
// it could log completion, and the next Git invocation may start much later.
function measurePushCalls() {
 fs.writeFileSync(pushTimings, '');
 return `
import fs from 'node:fs';
import childProcess from 'node:child_process';
import { syncBuiltinESMExports } from 'node:module';
import { performance } from 'node:perf_hooks';
const execute = childProcess.execFileSync;
childProcess.execFileSync = (file, args, options) => {
 if (file !== 'git' || args[0] !== 'push') return execute(file, args, options);
 const start = performance.now();
 try {
  return execute(file, args, options);
 } finally {
  const elapsed = performance.now() - start;
  fs.appendFileSync(${JSON.stringify(pushTimings)}, JSON.stringify({refspec: args.at(-1), elapsed}) + '\\n');
 }
};
syncBuiltinESMExports();
`;
}
function assertAzurePushDeadline(ref, release = false) {
 const calls = fs.readFileSync(pushTimings, 'utf8').trim().split('\n').filter(Boolean).map(JSON.parse);
 const matching = calls.filter(({refspec}) => refspec.endsWith(':'+ref) && refspec.startsWith(':') === release);
 const label = `Azure ${release ? 'release' : 'claim'} ${ref}`;
 assert.equal(matching.length, 1, `${label}: measured exactly one push`);
 const [{elapsed}] = matching;
 console.log(JSON.stringify({op: label, elapsed: Math.round(elapsed)}));
 assert.ok(elapsed <= 2000, `${label} exceeded 2000 ms`);
}
function run(members=['FAMA'], cap=3, remote='origin') {
 const memberConfig = members.map(prefix => ({prefix, width: 4}));
 const code = `${id === '004' ? measurePushCalls() : ''}
const {reserveAtomic} = await import('./.aai/scripts/allocate-doc-number.mjs');
console.log(JSON.stringify(reserveAtomic(process.cwd(), ${JSON.stringify(remote)}, ${JSON.stringify(memberConfig)}, 1, ${cap})));
`;
 const start=Date.now();
 const r=spawnSync(process.execPath,['--input-type=module','-e',code],{cwd:repo,encoding:'utf8',env:{...process.env,PATH:`${bin}:${process.env.PATH}`,AAI_DOCNUM_NETWORK_TIMEOUT_MS:'500'}});
 assert.equal(r.status,0,r.stderr); const out=JSON.parse(r.stdout.trim());
 console.log(JSON.stringify({id,elapsed:Date.now()-start,result:out,refs:refs()})); return out;
}
const calls=()=>fs.readFileSync(trace,'utf8').trim().split('\n').filter(Boolean).map(JSON.parse).map(x=>x.args);
const pushes=()=>calls().filter(x=>x[0]==='push');
const rule=(action,ref=a,release=false)=>({op:'push',action,ref,release,once:true});
// Real multi-pushurl transport: the first endpoint accepts before the second
// endpoint's receive hook stalls. Observe again after the hook's full delay,
// so a killed Git parent cannot conceal a late ref installation.
function secondPushRemote() {
 const second=bare+'.second'; git('init','--bare',second);
 git('remote','set-url','--push','origin',bare);
 git('remote','set-url','--add','--push','origin',second);
 git('push',second,'HEAD:refs/heads/main');
 return second;
}
function stallReceiver(second) {
 const hook=path.join(second,'hooks/pre-receive');
 fs.writeFileSync(hook,'#!/bin/sh\nsleep 3.5\ntouch "$0.done"\n'); fs.chmodSync(hook,0o755);
}
function remoteRefs(second) {return git('--git-dir',second,'for-each-ref','--format=%(refname) %(objectname)','refs/aai/docnums');}
function assertSplitAfterClosure(second, ref) {
 assert.ok(refs().includes(ref+' '),'first destination accepted');
 assert.equal(remoteRefs(second),'','second destination absent at timeout');
 const done=path.join(second,'hooks/pre-receive.done'), deadline=Date.now()+6000;
 while(!fs.existsSync(done)&&Date.now()<deadline) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,50);
 assert.ok(fs.existsSync(done),'receiver hook finished before fixture cleanup');
 // The receiver may still install the ref after its caller timed out. This is
 // diagnostic only: timeout process-tree semantics differ across hosts.
 Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,200);
 console.log(JSON.stringify({closure:'receiver hook finished; second absent at timeout',laterRefs:remoteRefs(second)}));
}

function clean(){for(const line of refs().split('\n'))if(line)git('--git-dir',bare,'update-ref','-d',line.split(' ')[0]);}
function provisional(r){assert.equal(r.ok,false);assert.equal(r.collision,false);assert.ok(pushes().every(x=>!x.some(a=>/refs\/aai\/docnums\/[^:]+-0002$/.test(a))),'no blind next-number retry');}
if(id==='001'){
 git('--git-dir',bare,'config','receive.advertiseAtomic','false');configure();assert.equal(run().ok,true);assert.ok(!pushes()[0].includes('--atomic')); const sha=refs();assert.equal(run().number,2);assert.ok(refs().includes(sha));
}else if(id==='002'){
 configure();assert.equal(run(['FAMA','FAMB']).ok,true);assert.ok(pushes()[0].includes('--atomic'));clean();git('--git-dir',bare,'update-ref',b,foreign);configure();assert.equal(run(['FAMA','FAMB']).number,2);assert.ok(!refs().includes(a+' '));clean();git('--git-dir',bare,'config','receive.advertiseAtomic','false');configure();provisional(run(['FAMA','FAMB']));assert.equal(refs(),'');
}else if(id==='003'){
 for(const op of ['push','ls-remote','fetch','fetch-batch']){
  configure([{op:op==='fetch-batch'?'fetch':op,action:'stall'}]);const start=Date.now();
  if(op==='push')provisional(run());
  else {
   const args=op==='fetch'?['--guard','--base-ref','origin/main']:['--path','docs/rfc/RFC-DRAFT-net.md','--base-ref','main'];
   fs.writeFileSync(path.join(repo,'docs/rfc/RFC-DRAFT-net.md'),'---\nid: net\ntype: rfc\nnumber: null\n---\n# Net\n');
   const r=spawnSync(process.execPath,['.aai/scripts/allocate-doc-number.mjs',...args],{cwd:repo,encoding:'utf8',env:{...process.env,PATH:`${bin}:${process.env.PATH}`,AAI_DOCNUM_NETWORK_TIMEOUT_MS:'500'}});
   console.log(r.stderr);assert.ok(calls().some(x=>x[0]===(op==='fetch-batch'?'fetch':op)));
   if(op==='fetch-batch') assert.equal(calls().filter(x=>x[0]==='fetch').length,1,'candidate fetch executed');
  }
  const end=Date.now();
  const events=fs.readFileSync(trace,'utf8').trim().split('\n').filter(Boolean).map(JSON.parse);
  for(let i=0;i<events.length;i++) if(events[i].args[0]===(op==='fetch-batch'?'fetch':op)){
   const elapsed=(events[i+1]?.time??end)-events[i].time;console.log(JSON.stringify({op,elapsed}));assert.ok(elapsed<2000,`${op} exceeded 2000 ms`);
  }
  clean();
 }
 for(const value of ['0','300001','1.5','garbage']){
  configure(); const r=spawnSync(process.execPath,['.aai/scripts/allocate-doc-number.mjs','--guard','--base-ref','main'],{cwd:repo,encoding:'utf8',env:{...process.env,AAI_DOCNUM_NETWORK_TIMEOUT_MS:value}});
  assert.match(r.stderr,/30000/,'invalid timeout warns and names fallback');
 }
}else if(id==='004'){
 for (const target of [a, b]) {
  configure([{...rule('stall', target), partial: true}], true);
  const result = run(['FAMA', 'FAMB']);
  provisional(result);
  assert.match(result.error, /timed out after 500 ms/);
  assert.doesNotMatch(result.error, /secret/);
  assertAzurePushDeadline(target);
  clean();
 }
 configure([rule('fail', b), rule('stall', a, true)], true);
 const result = run(['FAMA', 'FAMB']);
 provisional(result);
 assert.match(result.error, /could not release.*FAMA.*timed out after 500 ms/);
 assertAzurePushDeadline(a, true);
}else if(id==='005'){
 configure([{...rule('land'),partial:true}]);assert.equal(run().ok,true);assert.equal(pushes().length,1);assert.ok(refs().includes(a));
 const second=secondPushRemote(); clean(); configure(); stallReceiver(second);
 const split=run(); assertSplitAfterClosure(second,a); provisional(split);
 fs.unlinkSync(path.join(second,'hooks/pre-receive')); clean(); git('--git-dir',second,'update-ref','-d',a);
 configure([rule('land')]); assert.equal(run().ok,true,'both destinations owned proves success');
 assert.ok(remoteRefs(second).includes(a+' '));
 assert.equal(calls().filter(x=>x[0]==='ls-remote').length,2,'query both distinct push destinations');
 clean(); git('--git-dir',second,'update-ref','-d',a);
 configure([rule('stall')]); provisional(run()); // every destination absent
 configure([rule('foreign')]); assert.equal(run().number,2,'fully observed foreign+absent permits collision retry');
 clean(); git('--git-dir',second,'update-ref','-d','refs/aai/docnums/FAMA-0002');
 configure([rule('land'),{op:'ls-remote',action:'malformed',skip:1}]); provisional(run());
 clean(); configure([rule('land')]); assert.equal(run(['FAMA'],3,bare).ok,true,'literal remote remains supported');
}else if(id==='006'){
 for(const action of ['stall','foreign']){clean();configure([rule(action)]);const r=run();if(action==='foreign')assert.equal(r.number,2);else provisional(r);}
 for(const action of ['fail','malformed']){clean();configure([rule('foreign'),{op:'ls-remote',action}]);provisional(run());assert.equal(pushes().length,1);}
}else if(id==='007'){
 configure([rule('land',b)]);assert.equal(run(['FAMA','FAMB']).ok,true);assert.equal(refs().split('\n').length,2);clean();
 // Shim lands the atomic family then replaces one member: owned+foreign is uncertain.
 configure([rule('land-foreign',b)]);provisional(run(['FAMA','FAMB']));assert.equal(pushes().length,1);
}else if(id==='008'){
 configure([rule('land'),rule('fail',b)],true);provisional(run(['FAMA','FAMB']));assert.equal(refs(),'');assert.ok(pushes().some(x=>x.includes(':'+a)));
 clean();configure([rule('replace-before-fail',b)],true,{replaceRef:a});const r=run(['FAMA','FAMB']);provisional(r);assert.match(r.error,/could not release.*FAMA/);assert.ok(refs().includes(a+' '+foreign));assert.ok(!pushes().some(x=>x.includes(':'+a)),'foreign ref is never sent for deletion');
 clean();configure([rule('land',b),rule('fail','refs/aai/docnums/FAMC-0001')],true);provisional(run(['FAMA','FAMB','FAMC']));assert.equal(refs(),'');assert.equal(pushes().filter(x=>x.some(y=>y.startsWith(':refs/'))).length,2,'landed later claim also rolled back');
 // A foreign replacement at one endpoint defeats aggregate ownership:
 // rollback must not send any delete to this mixed ref.
 clean(); const second=secondPushRemote();
 configure([rule('replace-before-fail',b)],true,{replaceRef:a,replaceEndpoint:second});
 const mixed=run(['FAMA','FAMB']); provisional(mixed); assert.match(mixed.error,/mixed ownership/);
 assert.ok(!pushes().some(x=>x.includes(':'+a)),'mixed destinations are never deleted');
 assert.ok(refs().includes(a+' ')); assert.ok(remoteRefs(second).includes(a+' '+foreign));
}else if(id==='009'){
 for(const action of ['land','stall','land-foreign']){clean();configure([rule('foreign',b),rule(action,a,true)],true);const r=run(['FAMA','FAMB']);if(action==='land')assert.equal(r.number,2);else {provisional(r);assert.match(r.error,/could not release.*FAMA/);}}
 clean();configure([rule('foreign',b),rule('stall',a,true),{op:'ls-remote',action:'fail',skip:2}],true);const r=run(['FAMA','FAMB']);provisional(r);assert.match(r.error,/could not release.*inconclusive/);assert.ok(pushes().some(x=>x.includes(':'+a)));
 // A deletion that reaches only the first endpoint is not a full release.
 clean(); const second=secondPushRemote();
 configure([rule('foreign',b),rule('first-only',a,true)],true);
 const mixed=run(['FAMA','FAMB']); provisional(mixed); assert.match(mixed.error,/could not release.*mixed/);
 assert.ok(!refs().includes(a+' ')); assert.ok(remoteRefs(second).includes(a+' '));
}else if(id==='010'){
 fs.writeFileSync(path.join(repo,'docs/rfc/RFC-DRAFT-net.md'),'---\nid: net\ntype: rfc\nnumber: null\n---\n# Net\n');
 const invoke=(args)=>spawnSync(process.execPath,['.aai/scripts/allocate-doc-number.mjs',...args],{cwd:repo,encoding:'utf8',env:{...process.env,PATH:`${bin}:${process.env.PATH}`,AAI_DOCNUM_NETWORK_TIMEOUT_MS:'500'}});
 const ref='refs/aai/docnums/RFC-0001';configure([rule('stall',ref)]);let r=invoke(['--path','docs/rfc/RFC-DRAFT-net.md','--base-ref','main']);assert.equal(r.status,0,r.stderr);
 const doc=path.join(repo,'docs/rfc/RFC-0001-net.md');assert.match(fs.readFileSync(doc,'utf8'),/number_reserved: false/);
 configure([rule('stall',ref)]);r=invoke(['--reserve','--path','docs/rfc/RFC-0001-net.md']);assert.equal(r.status,0,r.stderr);assert.match(fs.readFileSync(doc,'utf8'),/number_reserved: false/);
 configure([rule('land',ref)]);r=invoke(['--reserve','--path','docs/rfc/RFC-0001-net.md']);assert.equal(r.status,0,r.stderr);assert.doesNotMatch(fs.readFileSync(doc,'utf8'),/number_reserved/);assert.ok(refs().includes(ref));
 // Completion must preserve the marker when only the first push URL owns it.
 clean(); const second=secondPushRemote(); stallReceiver(second);
 fs.writeFileSync(doc,fs.readFileSync(doc,'utf8').replace('number: 1','number: 1\nnumber_reserved: false'));
 configure(); r=invoke(['--reserve','--path','docs/rfc/RFC-0001-net.md']);
 assert.equal(r.status,0,r.stderr); assertSplitAfterClosure(second,ref);
 assert.match(fs.readFileSync(doc,'utf8'),/number_reserved: false/);
}else if(id==='011'){
 configure();git('--git-dir',bare,'update-ref',a,foreign);git('--git-dir',bare,'update-ref','refs/aai/docnums/FAMA-0002',foreign);assert.equal(run(['FAMA'],2).exhausted,true);assert.ok(pushes().every(x=>!x.includes('--atomic')),'singleton portability regression');
}else if(id==='012'){
 configure([rule('land'),rule('fail',b),rule('fail',a,true)],true);const r=run(['FAMA','FAMB']);provisional(r);assert.match(r.error,/could not release.*FAMA-0001/);assert.doesNotMatch(r.error,/secret|user:|Locking support detected/);assert.match(r.error,/git-lfs locking advisory omitted/);
}else throw Error('unknown case '+id);
console.log(`PASS TEST-${id}`);

// CI splits test files over several runners (ci-dry-run-shards): the release dry-run over three,
// the Node 22 lib tests over two. These cases run the real splitter, runner and checker on small
// repositories. The release-notes file name is spelled in two halves so that this file is not
// itself one of the readers that the release dry-run discovers.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {discover,readerSchedule,shardFiles} from '../../../.aai/scripts/release-dry-run.mjs';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'../../..');
const notes='CHANGE'+'LOG.md';
const checker=path.join(root,'tests/skills/lib/file-shard-check.mjs');
const floor=path.join(root,'tests/skills/lib/node-floor-shard.mjs');
const dryCli='.aai/scripts/release-dry-run.mjs';

function run(exe,args,cwd,env={}) {
  const childEnv={...process.env,AAI_GIT_WRITE:'1',GIT_CONFIG_GLOBAL:'/dev/null',GIT_CONFIG_NOSYSTEM:'1',...env};
  delete childEnv.NODE_TEST_CONTEXT;
  const r=spawnSync(exe,args,{cwd,encoding:'utf8',env:childEnv,timeout:120000,maxBuffer:32*1024*1024});
  return {...r,text:`${r.stdout}\n${r.stderr}`};
}
function scratch(t) {
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'aai-file-shards-'));
  t.after(()=>fs.rmSync(dir,{recursive:true,force:true}));
  return dir;
}
function put(dir,file,text) {
  fs.mkdirSync(path.dirname(path.join(dir,file)),{recursive:true});
  fs.writeFileSync(path.join(dir,file),text);
}
const reader=(name)=>`// ${notes}\nimport test from 'node:test';test('${name}',()=>{});`;
function repository(t,names,extra={}) {
  const dir=scratch(t);
  put(dir,notes,'# Changes\n\n## [unreleased] — Fixture\n\nA real note.\n');
  for(const f of [dryCli,'.aai/scripts/lib/release-rollup.mjs'])put(dir,f,fs.readFileSync(path.join(root,f),'utf8'));
  for(const n of names)put(dir,`tests/${n}.test.mjs`,reader(n));
  for(const [f,text] of Object.entries(extra))put(dir,f,text);
  for(const args of [['init','-q','-b','main'],['add','.'],['-c','user.name=Fixture','-c','user.email=fixture@example.invalid','commit','-qm','fixture']]) {
    const r=run('git',args,dir);
    assert.equal(r.status,0,r.text);
  }
  return dir;
}
// Runs every part as the workflow does; the reports land where the gate downloads them.
function runParts(t,dir,count) {
  const reports=scratch(t);
  for(let i=1;i<=count;i++) {
    const report=path.join(reports,`release-dry-run-${i}`,'release-dry-run.json');
    fs.mkdirSync(path.dirname(report));
    const r=run(process.execPath,[dryCli,'--shard',`${i}/${count}`,'--report',report],dir);
    assert.equal(r.status,0,r.text);
  }
  return reports;
}
const reportOf=(reports,i)=>path.join(reports,`release-dry-run-${i}`,'release-dry-run.json');
const load=(reports,i)=>JSON.parse(fs.readFileSync(reportOf(reports,i),'utf8'));
const rolled=(report)=>report.results.filter((r)=>r.arm==='rolled').map((r)=>r.file);
const tsv=(rows)=>rows.map((r)=>r.join('\t')+'\n').join('');

test('TEST-9971 three real parts run each fixture reader once, and the split is a partition for the listed weights',(t)=>{
  const names=['alpha','bravo','charlie','delta','echo'];
  const weights=tsv([['dry-run','tests/echo.test.mjs','90'],['dry-run','tests/alpha.test.mjs','50'],['dry-run','tests/bravo.test.mjs','30'],['dry-run','tests/charlie.test.mjs','20'],['dry-run','tests/delta.test.mjs','10'],['node-floor','tests/delta.test.mjs','999']]);
  const dir=repository(t,names,{'tests/skills/test-file-weights.tsv':weights});
  const all=names.map((n)=>`tests/${n}.test.mjs`);
  const reports=runParts(t,dir,3);
  const parts=[1,2,3].map((i)=>load(reports,i));
  assert.deepEqual(parts.flatMap(rolled).sort(),all);
  assert.deepEqual(parts.map((p)=>p.shard.readers),[['tests/echo.test.mjs'],['tests/alpha.test.mjs','tests/delta.test.mjs'],['tests/bravo.test.mjs','tests/charlie.test.mjs']],'measured seconds of the dry-run lane decide the parts');
  for(const [i,p] of parts.entries()) {
    assert.deepEqual({index:p.shard.index,count:p.shard.count},{index:i+1,count:3});
    assert.deepEqual(p.inventory.readers,all,'each report keeps the full inventory');
    assert.equal(p.complete,true);
    assert.deepEqual(p.pending,[]);
  }
  // Without --shard one run still owns everything.
  const whole=path.join(scratch(t),'whole.json');
  assert.equal(run(process.execPath,[dryCli,'--report',whole],dir).status,0);
  const single=JSON.parse(fs.readFileSync(whole,'utf8'));
  assert.equal(single.shard,null);
  assert.deepEqual(rolled(single).sort(),all);
  // Any weights, usable or not, give a partition, also with more parts than files.
  for(const text of ['',weights,'broken\n',weights+weights.split('\n')[0]+'\n']) {
    put(dir,'tests/skills/test-file-weights.tsv',text);
    const schedule=readerSchedule(dir,all);
    assert.equal(/FILE_WEIGHTS_IGNORED/.test(schedule.warning||''),text!==''&&text!==weights,JSON.stringify(text));
    for(const count of [1,2,3,8]) {
      const split=Array.from({length:count},(_,i)=>shardFiles(schedule,i+1,count));
      assert.deepEqual(split.flat().sort(),all,`${count} parts`);
    }
  }
  for(const args of [['--shard','0/3'],['--shard','4/3'],['--shard','2'],['--shard'],['--list','--shard','1/3']]) {
    const r=run(process.execPath,[dryCli,...args],dir);
    assert.equal(r.status,1,args.join(' '));
    assert.doesNotMatch(r.stdout,/READER|PASS/);
  }
});

test('TEST-9972 the independent check refuses each listed set of broken dry-run results',(t)=>{
  const dir=repository(t,['alpha','bravo','charlie','delta']);
  const good=runParts(t,dir,3);
  const check=(reports)=>run(process.execPath,[checker,'--dry-run',reports],dir);
  const ok=check(good);
  assert.equal(ok.status,0,ok.text);
  assert.match(ok.stdout,/^FILE_SHARD_CHECK OK files=4 parts=3$/m);
  const broken=(edit,want,label)=>{
    const reports=path.join(scratch(t),'reports');
    fs.cpSync(good,reports,{recursive:true});
    edit(reports);
    const r=check(reports);
    assert.equal(r.status,1,`${label}: ${r.text}`);
    assert.match(r.stdout,want,label);
    assert.doesNotMatch(r.stdout,/CHECK OK/,label);
  };
  const change=(i,edit)=>(reports)=>{ const p=load(reports,i); edit(p,reports); fs.writeFileSync(reportOf(reports,i),JSON.stringify(p)); };
  const lost=load(good,1).shard.readers[0],other=load(good,2).results[0];
  broken(change(1,(p)=>{ p.shard.readers=p.shard.readers.filter((f)=>f!==lost); p.results=p.results.filter((r)=>r.file!==lost); }),new RegExp(`missing from every part: ${lost}`),'in no list');
  broken(change(1,(p)=>{ p.shard.readers.push(other.file); p.results.push(other); }),new RegExp(`listed more than once: ${other.file} \\(parts 1, 2\\)`),'in two lists');
  broken(change(2,(p)=>{ p.results.push(p.results[0]); }),/listed more than once: .* \(parts 2, 2\)/,'ran twice in one part');
  broken(change(1,(p)=>{ p.results=p.results.filter((r)=>r.file!==lost); }),new RegExp(`part 1 planned but did not run: ${lost}`),'planned only');
  broken((reports)=>fs.rmSync(path.dirname(reportOf(reports,2)),{recursive:true}),/no result for part 2 of 3/,'missing result');
  broken((reports)=>fs.rmSync(path.dirname(reportOf(reports,3)),{recursive:true}),/no result for part 3 of 3/,'missing last result');
  broken((reports)=>fs.rmSync(reports,{recursive:true}),/no part has a result/,'no results at all');
  broken((reports)=>fs.writeFileSync(reportOf(reports,1),'{'),/unreadable report/,'cut-off report');
  broken((reports)=>fs.copyFileSync(reportOf(reports,1),reportOf(reports,2)),/unexpected result for part 1 of 3/,'one part twice');
  broken(change(3,(p)=>{ p.complete=false; p.termination='budget-exhausted'; }),/part 3 did not finish \(budget-exhausted\)/,'cancelled part');
  broken(change(3,(p)=>{ p.results[0].exitCode=1; }),/part 3 failed: /,'red part');
  broken(change(2,(p)=>{ p.sourceHead='0'.repeat(40); }),/part 2 tested 0{40}, not /,'other commit');
  broken(change(2,(p)=>{ p.shard=null; }),/report without a part/,'unsplit report');
  broken(change(2,(p)=>{ p.shard.count=2; }),/disagree on the number of parts: 2, 3/,'other split');
  // A reader that the shared discovery loses is caught by the checker's own scan.
  const script=path.join(dir,dryCli),text=fs.readFileSync(script,'utf8');
  const blind=text.replace("for(const f of inventory.readers)console.log(`READER ${f}`);","for(const f of inventory.readers)if(f!=='"+lost+"')console.log(`READER ${f}`);");
  assert.notEqual(blind,text);
  fs.writeFileSync(script,blind);
  broken(change(1,(p)=>{ p.shard.readers=p.shard.readers.filter((f)=>f!==lost); p.results=p.results.filter((r)=>r.file!==lost); }),new RegExp(`missing from every part: ${lost}`),'lost by the discovery');
});

function jobBlock(workflow,id) {
  const block=workflow.split(`\n  ${id}:\n`)[1];
  assert.ok(block,`job ${id} exists`);
  return block.split(/\n  [a-z][a-z-]*:\n/)[0];
}
test('TEST-9973 the workflow splits the dry-run in three and its gate runs the check',(t)=>{
  const workflow=fs.readFileSync(path.join(root,'.github/workflows/skill-suite.yml'),'utf8');
  const job=jobBlock(workflow,'release-dry-run');
  assert.match(job,/\n      fail-fast: false\n      matrix:\n        shard: \[1, 2, 3\]\n/);
  assert.match(job,/release-dry-run\.mjs --shard \$\{\{ matrix\.shard \}\}\/\$\{\{ strategy\.job-total \}\} --jobs 4 --budget-seconds 1800 --report release-dry-run\.json\n/);
  assert.match(job,/if: always\(\)\n        with:\n          name: release-dry-run-\$\{\{ matrix\.shard \}\}\n          path: release-dry-run\.json\n          overwrite: true\n/,'a repeated part replaces its report');
  const gate=jobBlock(workflow,'gate');
  assert.match(gate,/^    name: skill test suite \(tests\/skills\/, via test-framework\.sh\)\n/);
  assert.match(gate,/\n    if: always\(\)\n/);
  assert.doesNotMatch(gate,/continue-on-error/);
  const steps=gate.split('\n    steps:\n')[1].replace(/^ *#.*\n/gm,'').split(/\n(?=      - )/);
  assert.equal(steps.length,5);
  for(const step of steps.slice(0,4))assert.match(step,/\n        if: github\.event_name == 'pull_request' && needs\.select\.outputs\.docs_only != 'true'\n/,'the check runs whenever the dry-run must have run');
  assert.match(steps[2],/download-artifact@v4[\s\S]*pattern: release-dry-run-\*\n          path: \$\{\{ runner\.temp \}\}\/release-dry-run/);
  assert.match(steps[4],/name: Require the mode-relevant skills job to have succeeded\n        if: always\(\)\n/);
  // The step's real command, on real reports.
  const command=/\n        run: (.+)$/.exec(steps[3].trimEnd())[1];
  const dir=repository(t,['alpha','bravo'],{'tests/skills/lib/file-shard-check.mjs':fs.readFileSync(checker,'utf8')});
  const temp=scratch(t);
  fs.cpSync(runParts(t,dir,3),path.join(temp,'release-dry-run'),{recursive:true});
  const good=run('bash',['-c',command],dir,{RUNNER_TEMP:temp});
  assert.equal(good.status,0,good.text);
  fs.rmSync(path.join(temp,'release-dry-run','release-dry-run-3'),{recursive:true});
  assert.equal(run('bash',['-c',command],dir,{RUNNER_TEMP:temp}).status,1,'a missing part turns the step red');
});

test('TEST-9974 the measured file weights load and balance both real splits',()=>{
  const lib='tests/skills/lib';
  const lanes={'dry-run':[discover(root).readers,3],'node-floor':[fs.readdirSync(path.join(root,lib)).filter((f)=>f.endsWith('.test.mjs')).map((f)=>`${lib}/${f}`),2]};
  for(const [lane,[files,count]] of Object.entries(lanes)) {
    const schedule=readerSchedule(root,files,lane);
    assert.equal(schedule.warning,undefined,lane);
    const sum=(part)=>part.reduce((a,f)=>a+schedule.estimatedWeights[f],0);
    const loads=Array.from({length:count},(_,i)=>sum(shardFiles(schedule,i+1,count)));
    const bound=Math.max(Math.ceil(1.05*sum(files)/count),...files.map((f)=>schedule.estimatedWeights[f]));
    assert.ok(Math.max(...loads)<=bound,`${lane}: ${loads.join(' ')} exceeds ${bound}`);
  }
});

test('TEST-9975 the Node 22 parts run every lib test once and a red file fails its part',(t)=>{
  const dir=scratch(t),lib='tests/skills/lib';
  const file=(n)=>`${lib}/${n}.test.mjs`;
  for(const n of ['alpha','bravo','charlie'])put(dir,file(n),"import test from 'node:test';test('ok',()=>{});");
  put(dir,'tests/skills/test-file-weights.tsv',tsv([['node-floor',file('charlie'),'9'],['node-floor',file('bravo'),'5'],['node-floor',file('alpha'),'1']]));
  const plan=path.join(dir,'plan.txt');
  const planned=run(process.execPath,[floor,'--plan','2'],dir);
  assert.equal(planned.stdout,`SHARD 1 ${file('charlie')} weight=9\nSHARD 2 ${file('bravo')} weight=5\nSHARD 2 ${file('alpha')} weight=1\n`,planned.text);
  fs.writeFileSync(plan,planned.stdout);
  const check=()=>run(process.execPath,[checker,'--node-floor',plan,'2'],dir);
  assert.match(check().stdout,/^FILE_SHARD_CHECK OK files=3 parts=2$/m);
  const second=run(process.execPath,[floor,'--run',plan,'2'],dir);
  assert.equal(second.status,0,second.text);
  assert.deepEqual([...second.stdout.matchAll(/^NODE_FLOOR START (\S+)$/gm)].map((m)=>m[1]),[file('bravo'),file('alpha')],'longest first');
  assert.match(second.stdout,/^NODE_FLOOR part 2: 2 of 2 files passed on v/m);
  put(dir,file('alpha'),"import test from 'node:test';test('red',()=>{throw Error('RED_MARKER')});");
  const red=run(process.execPath,[floor,'--run',plan,'2'],dir);
  assert.equal(red.status,1,red.text);
  assert.match(red.text,/NODE_FLOOR FAIL tests\/skills\/lib\/alpha\.test\.mjs/);
  assert.match(red.text,/RED_MARKER/);
  assert.equal(run(process.execPath,[floor,'--run',plan,'3'],dir).status,1,'a part without files is an error');
  const lines=planned.stdout;
  for(const [text,want] of [
    [lines.replace(/.*alpha.*\n/,''),/missing from every part: .*alpha/],
    [lines+`SHARD 1 ${file('alpha')} weight=1\n`,/listed more than once: .*alpha/],
    [lines+`SHARD 1 ${file('gone')} weight=1\n`,/not an expected test file: .*gone/],
    [lines.replaceAll('SHARD 2','SHARD 1'),/no files for part 2 of 2/],
    [lines.replace(/SHARD 2 (.*alpha)/,'SHARD 3 $1'),/unexpected part 3 of 2/],
    [lines+'SHARD 1 ../x.test.mjs weight=1\n',/malformed plan line/],
    ['',/missing from every part/]
  ]) {
    fs.writeFileSync(plan,text);
    const r=check();
    assert.equal(r.status,1,r.text);
    assert.match(r.stdout,want);
  }
});

test('TEST-9976 the Node 22 job keeps every former check and the gate needs both parts',(t)=>{
  const workflow=fs.readFileSync(path.join(root,'.github/workflows/skill-suite.yml'),'utf8');
  const smoke=jobBlock(workflow,'self-hosting-smoke'),job=jobBlock(workflow,'node-floor'),gate=jobBlock(workflow,'gate');
  assert.doesNotMatch(smoke,/node --test|'22'/);
  assert.match(job,/\n      fail-fast: false\n      matrix:\n        shard: \[1, 2\]\n/);
  assert.match(job,/node-version: '22'/);
  assert.match(job,/if \[ "\$SHARD" = "\$SHARDS" \]; then\n[^]*xargs -0 -n1 node --check\n[^]*test-self-hosting-smoke\.sh\n[^]*aai-doctor\.mjs --json[^]*\n          fi\n/);
  const order=['node-floor-shard.mjs --plan','file-shard-check.mjs --node-floor','node-floor-shard.mjs --run'].map((s)=>job.indexOf(s));
  assert.ok(order.every((at,i)=>at>0&&(i===0||at>order[i-1])),'plan, check, run');
  assert.match(gate,/\n    needs: \[[^\]]*\bnode-floor\b[^\]]*\]\n/);
  const script=gate.split('\n        run: |\n')[1];
  const verdict=(mode,docsOnly,nodeFloor)=>{
    const skipped=mode==='body-reuse'||docsOnly==='true';
    const values={'github.event_name':'pull_request','needs.select.outputs.mode':mode,'needs.select.outputs.docs_only':docsOnly,'needs.node-floor.result':nodeFloor};
    for(const id of ['self-hosting-smoke','native-worktree-seed'])values[`needs.${id}.result`]=mode==='body-reuse'||(id==='self-hosting-smoke'&&skipped)?'skipped':'success';
    values['needs.release-dry-run.result']=docsOnly==='true'?'skipped':'success';
    const ran={selected:'skills-selected',full:'skills-full'}[mode];
    for(const id of ['skills-selected','skills-selected-sharded','skills-full'])values[`needs.${id}.result`]=id===ran?'success':'skipped';
    values['needs.select.outputs.selected_runners']=mode==='selected'?'1':'';
    const text=script.replace(/\$\{\{ ([^}]+) \}\}/g,(_,key)=>values[key]??(key.endsWith('.result')?'success':''));
    const r=run('bash',['-c',text],scratch(t),{BODY_PROOF:'proof'});
    return {status:r.status,text:r.text};
  };
  for(const [mode,docsOnly,want] of [['selected','false','success'],['full','false','success'],['selected','true','skipped'],['body-reuse','false','skipped']]) {
    for(const result of ['success','failure','cancelled','skipped']) {
      const r=verdict(mode,docsOnly,result);
      assert.equal(r.status===0,result===want,`${mode} docs_only=${docsOnly} node-floor=${result}: ${r.text}`);
    }
  }
});

test('TEST-9978 the capability page states the split jobs and their check',()=>{
  const page=fs.readFileSync(path.join(root,'docs/product/ci-test-impact-selection.md'),'utf8').replace(/\s+/g,' ');
  for(const text of ['The release dry-run runs on three runners','every release-note reader ran exactly once','The Node 22 tests run in their own job on two runners','the release dry-run, the self-hosting smoke and the Node 22 job'])assert.ok(page.includes(text),text);
});

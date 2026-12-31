#!/usr/bin/env node
// Independent completeness check for test files that CI splits over several runners. It shares no
// code with the splitter on purpose: a mistake in the split must not repeat itself here.
//   --dry-run <reports-dir>          the release dry-run reports of every part
//   --node-floor <plan-file> <count> the plan of the Node 22 job, before a part runs
// Prints one FILE_SHARD_CHECK line per problem and exits 1, or one OK line and exits 0.
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';

function command(exe,args) {
  const r=spawnSync(exe,args,{encoding:'utf8',maxBuffer:32*1024*1024});
  if(r.error||r.status!==0)throw Error(`${exe} ${args.join(' ')}: ${r.error?.message||r.stderr||r.status}`);
  return r.stdout;
}
// Every expected file in exactly one part, and nothing else.
function membership(expected,parts) {
  const owners=new Map(),problems=[];
  for(const [id,files] of parts)for(const file of files)owners.set(file,[...(owners.get(file)||[]),id]);
  for(const file of expected)if(!owners.has(file))problems.push(`missing from every part: ${file}`);
  for(const [file,ids] of owners) {
    if(ids.length>1)problems.push(`listed more than once: ${file} (parts ${ids.join(', ')})`);
    if(!expected.has(file))problems.push(`not an expected test file: ${file}`);
  }
  return problems;
}
// The dry-run's own full inventory, plus this file's plain scan of the tests that name the release
// notes, so a reader that the discovery loses is a problem here too.
function expectedReaders() {
  const files=new Set(command(process.execPath,['.aai/scripts/release-dry-run.mjs','--list']).split('\n').filter((l)=>l.startsWith('READER ')).map((l)=>l.slice(7)));
  const notes=new RegExp(['change','log'].join(''),'i');
  for(const f of command('git',['ls-files','-z','--','tests']).split('\0').filter(Boolean)) {
    if(/(?:\.test\.mjs|\.Tests\.ps1|(?:^|\/)test-[^/]+\.(?:sh|mjs))$/i.test(f)&&notes.test(fs.readFileSync(f,'utf8')))files.add(f);
  }
  return files;
}
function reportFiles(dir) {
  if(!fs.existsSync(dir))return [];
  return fs.readdirSync(dir,{recursive:true,withFileTypes:true}).filter((e)=>e.isFile()&&e.name.endsWith('.json')).map((e)=>path.join(e.parentPath??e.path,e.name)).sort();
}
function dryRun(dir) {
  const problems=[],parts=[],counts=new Set(),head=command('git',['rev-parse','HEAD']).trim();
  for(const file of reportFiles(dir)) {
    let report;
    try { report=JSON.parse(fs.readFileSync(file,'utf8')); }
    catch(e) { problems.push(`unreadable report ${file}: ${e.message}`); continue; }
    const id=report?.shard?.index,name=`part ${id}`;
    if(!Number.isInteger(id)||!Number.isInteger(report.shard.count)||!Array.isArray(report.shard.readers)||!Array.isArray(report.results)) {
      problems.push(`report without a part: ${file}`);
      continue;
    }
    counts.add(report.shard.count);
    if(report.complete!==true||report.sourcePreserved!==true)problems.push(`${name} did not finish (${report.termination||'incomplete report'})`);
    if(report.sourceHead!==head)problems.push(`${name} tested ${report.sourceHead}, not ${head}`);
    // What counts is what ran on the rolled tree, not what the part planned.
    const ran=report.results.filter((r)=>r.arm==='rolled');
    for(const r of ran)if(r.exitCode!==0)problems.push(`${name} failed: ${r.file}`);
    const ranFiles=ran.map((r)=>r.file);
    for(const f of report.shard.readers)if(!ranFiles.includes(f))problems.push(`${name} planned but did not run: ${f}`);
    parts.push([id,ranFiles]);
  }
  if(counts.size>1)problems.push(`the reports disagree on the number of parts: ${[...counts].sort().join(', ')}`);
  const count=Math.max(0,...counts),ids=parts.map(([id])=>id);
  if(!count)problems.push(`no part has a result in ${dir}`);
  for(let id=1;id<=count;id++)if(!ids.includes(id))problems.push(`no result for part ${id} of ${count}`);
  for(const id of new Set(ids))if(id<1||id>count||ids.filter((x)=>x===id).length>1)problems.push(`unexpected result for part ${id} of ${count}`);
  const expected=expectedReaders();
  if(!expected.size)problems.push('no expected test file found');
  return {problems:[...problems,...membership(expected,parts)],files:expected.size,count};
}
function nodeFloor(planFile,countText) {
  const problems=[],count=Number(countText),parts=new Map(),dir='tests/skills/lib';
  for(const line of fs.readFileSync(planFile,'utf8').split('\n').filter(Boolean)) {
    const m=/^SHARD ([1-9]) (tests\/skills\/lib\/[A-Za-z0-9._-]+\.test\.mjs) weight=[1-9][0-9]*$/.exec(line);
    if(!m) { problems.push(`malformed plan line: ${line}`); continue; }
    parts.set(Number(m[1]),[...(parts.get(Number(m[1]))||[]),m[2]]);
  }
  for(let id=1;id<=count;id++)if(!parts.has(id))problems.push(`no files for part ${id} of ${count}`);
  for(const id of parts.keys())if(id>count)problems.push(`unexpected part ${id} of ${count}`);
  const expected=new Set(fs.readdirSync(dir).filter((f)=>f.endsWith('.test.mjs')).map((f)=>`${dir}/${f}`));
  if(!expected.size||!Number.isInteger(count)||count<1)problems.push('no expected test file or part');
  return {problems:[...problems,...membership(expected,parts)],files:expected.size,count};
}
const [mode,...args]=process.argv.slice(2);
try {
  let result;
  if(mode==='--dry-run'&&args.length===1)result=dryRun(args[0]);
  else if(mode==='--node-floor'&&args.length===2)result=nodeFloor(...args);
  else throw Error('usage: --dry-run <reports-dir> | --node-floor <plan-file> <count>');
  for(const p of result.problems)console.log(`FILE_SHARD_CHECK ${p}`);
  if(result.problems.length)process.exitCode=1;
  else console.log(`FILE_SHARD_CHECK OK files=${result.files} parts=${result.count}`);
}
catch(e) {
  console.error(`file-shard-check: ${e.message}`);
  process.exitCode=1;
}

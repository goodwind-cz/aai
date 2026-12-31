#!/usr/bin/env node
// Splits tests/skills/lib/*.test.mjs over the CI runners of the Node 22 job and runs one part.
//   --plan <count>           prints `SHARD <id> <file> weight=<seconds>`, longest first
//   --run <plan-file> <id>   runs that part, one `node --test` process per file
// file-shard-check.mjs proves the plan complete before a part runs. The files start in plan order;
// `node --test <files>` would sort them by name and start the longest file late.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawn} from 'node:child_process';
import {readerSchedule,shardFiles} from '../../../.aai/scripts/release-dry-run.mjs';
const DIR='tests/skills/lib';

function plan(count) {
  const files=fs.readdirSync(DIR).filter((f)=>f.endsWith('.test.mjs')).sort().map((f)=>`${DIR}/${f}`);
  const schedule=readerSchedule(process.cwd(),files,'node-floor');
  if(schedule.warning)console.error(schedule.warning);
  for(let id=1;id<=count;id++)for(const file of shardFiles(schedule,id,count))console.log(`SHARD ${id} ${file} weight=${schedule.estimatedWeights[file]}`);
}
function execute(file) {
  return new Promise((resolve)=>{
    const started=performance.now(),chunks=[];
    console.log(`NODE_FLOOR START ${file}`);
    const child=spawn(process.execPath,['--test','--test-reporter=tap',file],{stdio:['ignore','pipe','pipe']});
    for(const pipe of [child.stdout,child.stderr])pipe.on('data',(b)=>chunks.push(b));
    child.on('error',(e)=>chunks.push(Buffer.from(`${e.message}\n`)));
    child.on('close',(code,signal)=>{
      const ok=code===0;
      console.log(`::group::${file}\n${Buffer.concat(chunks).toString('utf8')}\n::endgroup::`);
      console.log(`NODE_FLOOR ${ok?'PASS':'FAIL'} ${file} ${((performance.now()-started)/1000).toFixed(1)}s${ok?'':` exit=${signal||code}`}`);
      resolve(ok);
    });
  });
}
async function runPart(planFile,id) {
  const files=fs.readFileSync(planFile,'utf8').split('\n').map((l)=>l.split(' ')).filter((c)=>c[0]==='SHARD'&&c[1]===id).map((c)=>c[2]);
  if(!files.length)throw Error(`no files for part ${id}`);
  const queue=[...files],failed=[];
  // The same width `node --test` uses by default.
  await Promise.all(Array.from({length:Math.max(1,os.availableParallelism()-1)},async()=>{
    for(let file=queue.shift();file;file=queue.shift())if(!await execute(file))failed.push(file);
  }));
  console.log(`NODE_FLOOR part ${id}: ${files.length-failed.length} of ${files.length} files passed on ${process.version}`);
  if(failed.length)throw Error(`failed: ${failed.sort().join(', ')}`);
}
const [mode,...args]=process.argv.slice(2);
try {
  if(mode==='--plan'&&args.length===1&&/^[1-9]$/.test(args[0]))plan(Number(args[0]));
  else if(mode==='--run'&&args.length===2)await runPart(...args);
  else throw Error('usage: --plan <count> | --run <plan-file> <id>');
}
catch(e) {
  console.error(`node-floor-shard: ${e.message}`);
  process.exitCode=1;
}

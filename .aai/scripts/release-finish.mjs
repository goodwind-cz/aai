#!/usr/bin/env node
// Shared release-only state machine. Durable identity lives in Git metadata;
// remote facts are re-read on every resume. No general PR merge authorization.
import fs from 'node:fs';
import {readCurrentChecks} from './lib/github-checks.mjs';
import {resolvePlatform,createAdapter,azureRepoId} from './lib/platform-adapter.mjs';
import {verifySubmodulePins} from './lib/release-submodule-pins.mjs';
import {resolvePromotion,promoteRelease,noopLine} from './lib/release-promotion.mjs';
import {rollup as rollRelease} from './lib/release-rollup.mjs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import {spawn,spawnSync} from 'node:child_process';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {isShipped, hasNoNotesReason, hasAddedNotes, aaiAuthoredExemption} from './release-notes-gate.mjs';
import {atomicWrite,loadOrDegrade,claimExclusive} from './lib/runtime-file.mjs';
import {resolveAttribution} from './lib/attribution.mjs';

// Canonical path identity: Git for Windows prints forward slashes while Node
// realpaths use backslashes (and win32 paths are case-insensitive).
export function samePath(a,b,platform=process.platform) {
  const norm=p=>{let n=String(p).replace(/\\/g,'/').replace(/\/+$/,'');if(platform==='win32')n=n.toLowerCase();return n;};
  return norm(a)===norm(b);
}
export function worktreeBlock(porcelain,wt,platform=process.platform) {
  return porcelain.split('\n\n').find(block=>block.split('\n').some(l=>l.startsWith('worktree ')&&samePath(l.slice(9),wt,platform)));
}
// Tag shape the publication workflow (release.yml) accepts: v?[0-9][^\s]*
export function validTagVersion(v) {return /^v?[0-9]\S*$/.test(String(v||''));}
const here=path.dirname(fileURLToPath(import.meta.url));
let version='',root=process.cwd(),auditFile='',auditOnly=false,onlineAudit=false,confirmed=false,sinceRef='';
function parseArgv(argv) {
for(let i=0;i<argv.length;i++) {
  if(argv[i]==='--version')version=argv[++i];
  else if(argv[i]==='--root')root=argv[++i];
  else if(argv[i]==='--confirm') confirmed=true;
  else if(argv[i]==='--online') onlineAudit=true;
  else if(argv[i]==='--audit') {auditOnly=true;auditFile=argv[++i];}
  else if(argv[i]==='--since'&&argv[i+1]) sinceRef=argv[++i];
  else throw Error(`Unknown release-finish argument ${argv[i]}`);
}
root=root||process.cwd();
}
let journal,record,claimPath,claimToken;
const maxWait=Number(process.env.AAI_RELEASE_WAIT_SECONDS||3600);
const interval=Number(process.env.AAI_RELEASE_POLL_SECONDS||15);
const graceRaw=String(process.env.AAI_RELEASE_CHECKS_GRACE_SECONDS??60).trim();
// Unset or blank means the default; only a plain decimal is a number (no hex, exponent or Infinity), anything else refuses `arguments`.
const checksGrace=graceRaw===''?60:/^[+-]?(\d+\.?\d*|\.\d+)$/.test(graceRaw)?Number(graceRaw):NaN;
const preflightRaw=String(process.env.AAI_RELEASE_PREFLIGHT_SECONDS??900).trim();
// Same plain-decimal rule as the grace parse; blank means the default 900.
const preflightSeconds=preflightRaw===''?900:/^[+-]?(\d+\.?\d*|\.\d+)$/.test(preflightRaw)?Number(preflightRaw):NaN;
function refuse(cause,detail) {const e=new Error(detail);e.causeName=cause;throw e;}
// Not a refusal: the release is progressing remotely (exit 8, the gh pending code); resume re-reads it.
function pending(cause,detail) {const e=new Error(detail);e.causeName=cause;e.pending=true;throw e;}
function command(exe,args,cwd=root,allowFailure=false,timeout=60000,env={}) {
 const r=spawnSync(exe,args,{cwd,encoding:'utf8',timeout,maxBuffer:8*1024*1024,env:exe==='git'?{...process.env,GIT_NO_LAZY_FETCH:'1',...env}:{...process.env,...env}});
 if(!allowFailure&&(r.error||r.status!==0))refuse(exe==='gh'?'github-command':'git-command',`${exe} ${args.join(' ')}: ${r.error?.message||r.stderr?.trim()||`exit ${r.status}`}`);
 return r;
}
function git(...args){return command('git',args).stdout.trim();}
// Exact bytes (no trim): a release payload must keep the file's own BOM, line endings and EOF state.
function blob(spec){return command('git',['cat-file','blob',spec]).stdout;}
// Every host call goes through the release group of the platform adapter.
let host=null,platform='github';
const isAzure=()=>platform==='azure';
function resolveHost(){
 const rp=resolvePlatform({repoRoot:root});
 if(rp.mismatch||rp.platform===null)refuse('platform-mismatch',`recorded=${rp.recorded} detected=${rp.detected}; re-record: node .aai/scripts/platform.mjs record --force`);
 const adapter=createAdapter(rp.platform,{cwd:root});
 if(!adapter.release)refuse('release-platform',`the remote release finish runs on GitHub and Azure DevOps (platform ${rp.platform}); cut locally with --no-remote and open the release PR on your host`);
 host=adapter.release;platform=rp.platform;
}
function hostText(r){
 if(r.error||r.status!==0){
  if(isAzure())refuse('azure-command',`az ${r.args.slice(0,3).join(' ')} did not succeed; check az login, the Azure DevOps CLI extension and repository access`);
  refuse('github-command',`gh ${r.args.join(' ')}: ${r.error?.message||r.stderr?.trim()||`exit ${r.status}`}`);
 }
 return r.stdout.trim();
}
function hostJson(r){const s=hostText(r);try{return JSON.parse(s);}catch{
 if(isAzure())refuse('azure-data','Azure CLI returned invalid JSON');
 refuse('github-data',`Invalid JSON for gh ${r.args.join(' ')}`);
}}
function sha(value,name){if(!/^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(value||''))refuse('empty-sha',`${name} did not return a full SHA`);return value;}
function privateFile(write){const prior=process.umask(0o077);try{return write();}finally{process.umask(prior);}}
function atomicSave(){privateFile(()=>atomicWrite(journal,JSON.stringify(record,null,2)+'\n'));}
const fullSha=v=>/^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(v||'');
const exactKeys=(o,keys)=>o!==null&&typeof o==='object'&&!Array.isArray(o)&&Object.keys(o).sort().join()===[...keys].sort().join();
// Additive journal keys (a journal without them loads unchanged); unknown keys inside either shape make the journal corrupt.
const promotionShape=o=>exactKeys(o,['repo','ref','from','to','mode'])&&typeof o.repo==='string'&&typeof o.ref==='string'&&fullSha(o.from)&&fullSha(o.to)&&['fast-forward','merge'].includes(o.mode);
const recutShape=o=>exactKeys(o,['fromBase','fromHead'])&&fullSha(o.fromBase)&&(o.fromHead===null||fullSha(o.fromHead));
const recutsShape=o=>exactKeys(o,['fromBase','toBase','fromHead','toHead','at'])&&[o.fromBase,o.toBase,o.toHead].every(fullSha)&&(o.fromHead===null||fullSha(o.fromHead))&&typeof o.at==='string'&&!Number.isNaN(Date.parse(o.at));
function journalShape(value){
 return value!==null&&typeof value==='object'&&!Array.isArray(value)&&
 ['version','repo','origin','base','baseRef','baseHead','branch','notes','content','stage'].every(k=>typeof value[k]==='string'&&value[k].length>0)&&
 /^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(value.baseHead)&&
 [value.head,value.merge].every(v=>v===null||/^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(v||''))&&
 (value.pr===null||Number.isSafeInteger(value.pr)&&value.pr>0)&&
 (value.repositoryId===undefined||typeof value.repositoryId==='string'&&/^[a-f0-9-]{36}$/i.test(value.repositoryId))&&
 (value.superseded===undefined||Array.isArray(value.superseded)&&value.superseded.every(fullSha))&&
 (value.since===undefined||value.since===null||fullSha(value.since))&&
 (value.promotion===undefined||Array.isArray(value.promotion)&&value.promotion.every(promotionShape))&&
 (value.recut===undefined||value.recut===null||recutShape(value.recut))&&(value.recuts===undefined||Array.isArray(value.recuts)&&value.recuts.every(recutsShape))&&
 ['initialized','recut','worktree','payload','prepared','pushed','pr','merged','workflow','verified','promoted','remote-deleted','local-deleted','synced'].includes(value.stage);
}
function claimShape(value){return value!==null&&typeof value==='object'&&Number.isSafeInteger(value.pid)&&value.pid>0&&typeof value.host==='string'&&/^[a-f0-9]{32}$/.test(value.token||'')&&value.version===version;}
function deadOwner(owner){
 if(owner.host!==os.hostname())return false;
 return !processAlive(owner.pid);
}
function removeOwnClaim(file,token){
 const current=loadOrDegrade(file,{isShape:claimShape});
 if(current.status==='ok'&&current.data.token===token)fs.unlinkSync(file);
}
function exclusiveRunClaim(file,depth=0){
 const owner={token:crypto.randomBytes(16).toString('hex'),pid:process.pid,host:os.hostname(),version};
 const claimed=privateFile(()=>claimExclusive(file,JSON.stringify(owner)+'\n'));
 if(claimed.status!=='held')return {...claimed,token:owner.token};
 const old=loadOrDegrade(file,{isShape:claimShape});
 if(old.status!=='ok'||!deadOwner(old.data)||depth>=3)return {status:'held'};
 // One exclusive guard per dead ownership generation serializes reclaim.
 // A crashed reclaimer is recovered through another generation guard, bounded
 // to keep path length finite. Live/foreign/corrupt owners never expire by age.
 const guard=file+'.reclaim.'+old.data.token;const right=exclusiveRunClaim(guard,depth+1);
 if(right.status!=='claimed')return right;
 try{
  const fresh=loadOrDegrade(file,{isShape:claimShape});
  if(fresh.status==='ok'&&fresh.data.token===old.data.token&&deadOwner(fresh.data))fs.unlinkSync(file);
  const next=privateFile(()=>claimExclusive(file,JSON.stringify(owner)+'\n'));
  return {...next,token:owner.token};
 }finally{removeOwnClaim(guard,right.token);}
}
function claimRun(){
 claimPath=journal+'.claim';const held=exclusiveRunClaim(claimPath);
 if(held.status==='held')refuse('release-busy','Another confirmation owns this version, or its owner cannot safely be proven dead; retry when the owner finishes');
 if(held.status!=='claimed')refuse('release-claim',`Cannot exclusively own release: ${held.code||'unknown error'}`);
 claimToken=held.token;
}
function releaseClaim(){if(claimToken)removeOwnClaim(claimPath,claimToken);}
function githubOrigin(origin){
 const scp=/^git@github\.com:([\w.-]+\/[\w.-]+?)(?:\.git)?$/.exec(origin);if(scp)return scp[1];
 let url;try{url=new URL(origin);}catch{return null;}
 if(!['https:','ssh:'].includes(url.protocol)||url.hostname!=='github.com'||url.port||url.search||url.hash)return null;
 const match=/^\/([\w.-]+\/[\w.-]+?)(?:\.git)?$/.exec(url.pathname);return match?.[1]||null;
}
// A pushurl or pushInsteadOf can make Git write to a different peer from the
// one used for ls-remote and policy/merge verification. Never write there.
function verifyAzureGitOrigin(repo){
 const fetch=git('remote','get-url','--all','origin').split('\n');
 const push=git('remote','get-url','--push','--all','origin').split('\n');
 const fetchRepo=fetch.length===1&&azureRepoId(fetch[0]);
 const pushRepo=push.length===1&&azureRepoId(push[0]);
 if(fetch.length!==1||push.length!==1||fetchRepo!==repo||pushRepo!==repo) {
  refuse('identity','Azure release requires one origin fetch URL and push URL for the same bound repository');
 }
}
function stage(name){record.stage=name;atomicSave();console.log(`release: ${name}`);if(process.env.AAI_RELEASE_TEST_STOP_AFTER===name)refuse('interrupted',`Test interruption after ${name}`);}
function remoteHead(ref){return git('ls-remote','origin',ref).split(/\s/)[0]||'';}
function trim(s){return s.replace(/\r\n/g,'\n').trim();}
function rollup(source) { return rollRelease(source, version); }

function historyBoundary(head,online){
 if(git('rev-parse','--is-shallow-repository')!=='false')refuse('notes-history','Complete release history is required; obtain full history before retrying');
 const local=online?null:command('git',['show-ref','--tags','--dereference'],root,true);
 if(local&&(local.error||![0,1].includes(local.status)))refuse('notes-history','Cannot read local release tags');
 const snapshot=online?git('ls-remote','--tags','origin'):local.stdout.trim();
 const tags=new Map(),peeled=new Map();
 for(const line of snapshot.split('\n').filter(Boolean)){
  const match=/^([a-f0-9]{40}|[a-f0-9]{64})\s+(refs\/tags\/.+?)(\^\{\})?$/.exec(line);
  if(!match)refuse('notes-history','Malformed release tag history');
  // Only release tags (release.yml cuts tags named by its 'v?[0-9]' commit-message pattern) bound the audit.
  if(!/^refs\/tags\/v?[0-9]/.test(match[2]))continue;
  (match[3]?peeled:tags).set(match[2],match[1]);
 }
 let previous='',distance=Infinity;
 for(const [ref,object] of tags){
  const commit=peeled.get(ref)||object;
  const kind=command('git',['cat-file','-t',commit],root,true);
  if(kind.status===0&&kind.stdout.trim()!=='commit')continue;
  if(command('git',['cat-file','-e',commit+'^{commit}'],root,true).status!==0)refuse('notes-history',`Release history for ${ref} is unavailable; obtain its objects before retrying`);
  const ancestor=command('git',['merge-base','--is-ancestor',commit,head],root,true);
  if(ancestor.error||![0,1].includes(ancestor.status))refuse('notes-history',`Cannot establish release ancestry for ${ref}`);
  if(ancestor.status===0){const count=Number(git('rev-list','--count',commit+'..'+head));if(!Number.isSafeInteger(count))refuse('notes-history','Invalid release history length');if(count<distance){distance=count;previous=commit;}}
 }
 // A genuine first release still audits all shipped changes in the full graph.
 command('git',['rev-list','--count',head]);
 return {previous,snapshot};
}
// A PR's own diff added rollable unreleased notes (shared classifier) that survive in the rolled notes.
function addedRolledNotes(commit,parents,notes){
 const range=parents.length>1?[parents[1],commit]:['--root',commit];
 const patch=command('git',parents.length>1?['diff','--no-ext-diff','--no-textconv','--no-renames','--ignore-space-at-eol','--unified=0',...range,'--','CHANGELOG.md']:['diff-tree','-p','--root','--no-commit-id','--no-ext-diff','--no-textconv','--no-renames','--ignore-space-at-eol','--unified=0',commit,'--','CHANGELOG.md']).stdout;
 const content=command('git',['show',`${commit}:CHANGELOG.md`],root,true);
 if(content.status!==0||!hasAddedNotes(content.stdout,patch))return false;
 // The PR's own added entry heading, rewritten to this version, must survive as a rolled heading.
 // Preview audits (--audit) run without --version and compare headings regardless of the version bracket.
 const norm=l=>l.trim().replace(/\s+/g,' ');
 const key=l=>version?norm(l):norm(l).replace(/^## \[[^\]]*\]/,'##');
 const rolled=new Set(notes.split('\n').filter(l=>/^## /.test(l)).map(key));
 return patch.split('\n').some(l=>/^\+## \[unreleased\] — \S/.test(l)&&rolled.has(key(l.slice(1).replace('## [unreleased]',`## [${version}]`))));
}
// Degrade-with-NOTE: every commit the audit skips without notes is named on stderr, apart from the missing list on stdout.
function excluded(commit,subject,reason){console.error(`NOTE: excluded ${commit.slice(0,12)} ${subject} (${reason})`);}
// --since <ref>: the operator's audit baseline. It only narrows the audit (commits reachable from it are not audited); a newer release tag still bounds it.
const AZURE_MERGE_SUBJECT=/^Merge pull request ([1-9]\d*) from \S+ into \S+$/;
function resolveSince(head){
 if(!sinceRef)return null;
 const r=command('git',['rev-parse','--verify','--quiet',`${sinceRef}^{commit}`],root,true);
 const sinceCommit=r.status===0?r.stdout.trim():'';
 if(!sinceCommit)refuse('since',`Baseline ${sinceRef} does not resolve to a commit; fetch it or name an existing ref (nothing was changed)`);
 if(command('git',['merge-base','--is-ancestor',sinceCommit,head],root,true).status!==0)refuse('since',`Baseline ${sinceRef} is not an ancestor of the release base; name a commit on the released history (nothing was changed)`);
 return sinceCommit;
}
function audit(notes,online,head,since=null) {
 const history=historyBoundary(head,online);
 const exclude=[history.previous,since].filter(Boolean).map(c=>'^'+c);
 const lines=git('log','--format=%H%x09%s',head,...exclude,'--').split('\n').filter(Boolean);const missing=[];
 const azure=isAzure();
 const parseSubject=subject=>{
  // The host's merge prefix identifies the Azure PR even if its title also contains a PR reference.
  const azureMerge=azure?subject.match(/^Merged PR ([1-9]\d*): (.+)$/):null;
  if(azureMerge)return {id:azureMerge[1],title:azureMerge[2].trim()};
  // Azure Repos' merge-commit form carries the PR number without a '#'; like GitHub's merge form its subject is the title.
  const azureMergeCommit=azure?subject.match(AZURE_MERGE_SUBJECT):null;
  if(azureMergeCommit)return {id:azureMergeCommit[1],title:subject};
  const tokens=[...subject.matchAll(/\((?:[\w.-]+\/[\w.-]+)?#(\d+)\)/g)];
  const last=tokens[tokens.length-1];
  if(last)return {id:last[1],title:subject.slice(0,last.index).trim()};
  const merge=subject.match(/^Merge pull request #(\d+)/);
  return {id:merge?.[1]||'',title:subject};
 };
 // Commits reachable from M^2 but not M^1 of a numbered merge M belong to that PR; M's own audit (diff vs M^1) covers them.
 const covered=new Set();
 for(const line of lines){const [commit,subject]=line.split('\t');if(!parseSubject(subject).id)continue;
  const parents=git('rev-list','--parents','-n','1',commit).split(' ');
  if(parents.length>2)for(const c of git('rev-list',`${parents[1]}..${parents[2]}`).split('\n').filter(Boolean))covered.add(c);}
 for(const line of lines){const [commit,subject]=line.split('\t');
 let {id:n,title}=parseSubject(subject);
 // A covered commit with its own PR number is audited as that PR; only unnumbered ones stay attributed to the outer merge.
 if(covered.has(commit)&&!n)continue;
 const parents=git('rev-list','--parents','-n','1',commit).split(' ');
 // An unnumbered merge commit adds nothing of its own; the commits it merged are in this range and audited individually.
 if(!n&&parents.length>2)continue;
 const diff=parents.length>1?['diff','--raw','-z','--no-renames','--no-ext-diff',parents[1],commit,'--']:['diff-tree','--root','--no-commit-id','-r','--raw','-z','--no-renames','--no-ext-diff',commit,'--'];
 const raw=command('git',diff).stdout.split('\0');
 const files=[];let shipped=false;
 for(let i=0;i<raw.length&&raw[i];i+=2){
  const modes=/^:(\d+) (\d+) \S+ \S+ \S+$/.exec(raw[i]);
  if(!modes||raw[i+1]===undefined)refuse('notes-history','Malformed Git changed-path modes');
  files.push(raw[i+1]);shipped ||= isShipped(raw[i+1],modes[1])||isShipped(raw[i+1],modes[2]);
 }
 if(!shipped)continue;
 // A preceding release cut has no new shipped behavior; validate its payload.
 if(/^chore\(release\): /.test(subject)&&files.every(f=>['CHANGELOG.md','docs/ai/AAI_VERSION.md'].includes(f))){excluded(commit,subject,'previous release cut');continue;}
 if(!n&&online&&!azure&&parents.length===2){
  // A rebase-merged PR leaves unnumbered commits; GitHub knows which merged PR each belongs to.
  const r=host.api({endpoint:'repos/{owner}/{repo}/commits/'+commit+'/pulls'});
  let prs=[];if(!r.error&&r.status===0)try{prs=JSON.parse(r.stdout);}catch{}
  const hit=Array.isArray(prs)?prs.find(p=>p&&Number.isSafeInteger(p.number)&&p.merged_at):null;
  if(hit){n=String(hit.number);title=typeof hit.title==='string'?hit.title:subject;}
 }
 if(!n){
  // A direct or rebase-merged commit has no PR number: its own added notes or its message body must cover it.
  if(files.includes('CHANGELOG.md')&&addedRolledNotes(commit,parents,notes))continue;
  const body=git('show','-s','--format=%B',commit);if(hasNoNotesReason(body)){excluded(commit,subject,body.match(/^no-notes:[ \t]*(\S[^\r\n]*)$/m)[1]);continue;}
  const aai=aaiAuthoredExemption(subject,raw,{pinAtCommit:()=>{const r=command('git',['cat-file','blob',commit+':.aai/system/AAI_PIN.md'],root,true);return r.status===0?r.stdout:null;},pinInCheckout:()=>{try{return fs.readFileSync(path.join(root,'.aai/system/AAI_PIN.md'),'utf8');}catch{return '';}},addedEvents:()=>command('git',['show','--format=','--no-ext-diff','--no-textconv','--no-color','--no-renames',commit,'--','docs/ai/EVENTS.jsonl'],root,true).stdout||''});if(aai){excluded(commit,subject,aai);continue;}
  missing.push(`${commit.slice(0,12)} ${subject} (no PR number; add notes or a no-notes: line to the commit message)`);continue;
 }
 if(new RegExp(`(?:#|/)${n}(?![0-9])`).test(notes)||notes.includes(title))continue;
 if(files.includes('CHANGELOG.md')&&addedRolledNotes(commit,parents,notes))continue;
 if(online){if(isAzure())hostJson(host.repoView());const pr=hostJson(host.prView({n:Number(n),json:'body,files'}));if((!isAzure()&&!Array.isArray(pr.files))||typeof pr.body!=='string')refuse('notes-history',`Unknown changed files/body for PR #${n}`);if(hasNoNotesReason(pr.body)){excluded(commit,subject,`PR #${n} body: `+pr.body.match(/^no-notes:[ \t]*(\S[^\r\n]*)$/m)[1]);continue;}}
 missing.push(`#${n} ${title}`);
 }
 if(online&&git('ls-remote','--tags','origin')!==history.snapshot)refuse('notes-history','Remote release tags moved during audit; retry confirmation');
 return missing;
}
const fields='number,url,title,baseRefName,headRefName,headRefOid,state,mergeCommit,headRepository,isCrossRepository';
function validPrUrl(url){
 return isAzure()?/^https:\/\//.test(url||'')&&azureRepoId(url)===record.repo&&/\/pullrequest\/\d+$/.test(url):/^https:\/\/github\.com\//.test(url||'');
}
function identity(pr){
 if(!pr||pr.isDraft||pr.baseRefName!==record.base||pr.headRefName!==record.branch||pr.title!==`chore(release): ${version}`||pr.isCrossRepository||pr.headRepository?.nameWithOwner!==record.repo||!validPrUrl(pr.url))refuse('identity','Release PR identity does not match repository/version/base/branch/pushed head');
 if(record.pr&&pr.number!==record.pr)refuse('identity','Release PR number changed');
 if(isAzure()&&pr.state==='OPEN'&&(!pr.headRefOid||/^0+$/.test(pr.headRefOid)))pending('pr-head',`Azure PR #${pr.number} is still resolving its source commit; resume this version`);
 if(pr.headRefOid!==record.head)refuse('identity','Release PR identity does not match repository/version/base/branch/pushed head');
 return pr;
}
function boundedPoll(read,ready,cause){const end=Date.now()+maxWait*1000;for(;;){const v=read();if(ready(v))return v;if(Date.now()>=end)refuse(cause,'Bounded wait expired');Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,interval*1000);}}
// The AAI:REF-GUARD hook refuses a refs/heads/main update unless AAI_GIT_WRITE=1. This one transaction (confirmed run, verified merge SHA, fast-forward only) is the narrow exception: the variable is set on this child alone, never on process.env or the frontends.
// Keep the expected-old base ref locked while updating its checkout. HEAD is not
// locked: the base index.lock (baseIndexClaim) keeps porcelain checkouts out, and
// syncBase re-verifies HEAD and the ref after the update.
async function baseTransaction(cwd,ref,oldHead,newHead){
 const child=spawn('git',['update-ref','--stdin'],{cwd,env:{...process.env,GIT_NO_LAZY_FETCH:'1',AAI_GIT_WRITE:'1'},stdio:['pipe','pipe','pipe']});
 let output='',errors='',failure=null;const waiters=new Set();
 const wake=()=>{for(const fn of waiters)fn();};
 child.stdout.on('data',b=>{output+=b;wake();});child.stderr.on('data',b=>{errors+=b;});
 child.on('error',e=>{failure=e.message;wake();});child.stdin.on('error',e=>{failure=e.message;wake();});
 const closed=new Promise(resolve=>child.on('close',code=>{failure ||= `transaction exited ${code}: ${errors.trim()}`;wake();resolve(code);}));
 async function send(text,ack){
  const offset=output.length;
  const ready=new Promise((resolve,reject)=>{
   const check=()=>{if(output.slice(offset).includes(ack+'\n')){cleanup();resolve();}else if(failure){cleanup();reject(new Error(failure));}};
   const timer=setTimeout(()=>{cleanup();child.kill();reject(new Error('Base ref transaction timed out'));},60000);
   const cleanup=()=>{clearTimeout(timer);waiters.delete(check);};waiters.add(check);check();
  });child.stdin.write(text+'\n');await ready;
 }
 try{await send(`start\nupdate ${ref} ${newHead} ${oldHead}\nprepare`,'prepare: ok');}
 catch(e){child.stdin.end();await closed;refuse('base-transaction',e.message);}
 return {async commit(){await send('commit','commit: ok');child.stdin.end();const code=await closed;if(code!==0)refuse('base-transaction',errors||`exit ${code}`);},async abort(){if(!failure){try{await send('abort','abort: ok');}catch{child.kill();}}child.stdin.end();await closed;}};
}
function baseIndexShape(o){return o&&o.kind==='aai-release-base-index'&&Number.isSafeInteger(o.pid)&&o.pid>0&&typeof o.host==='string'&&/^[a-f0-9]{32}$/.test(o.token||'')&&['claimed','updating','updated'].includes(o.phase)&&[o.version,o.repo,o.base].every(v=>typeof v==='string'&&v.length)&&[o.old,o.merge].every(v=>/^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(v||''))&&/^[a-f0-9]{64}$/.test(o.indexHash||'')&& (o.worker===null||Number.isSafeInteger(o.worker)&&o.worker>0);}
// An exited-but-unreaped child (zombie) still answers kill(pid,0); containers without a reaping init leave
// orphaned workers in that state, so state Z/X counts as dead.
export function processAlive(pid,platform=process.platform){
 try{process.kill(pid,0);}catch(e){return e.code!=='ESRCH';}
 if(platform==='win32')return true;
 let state='';
 try{state=fs.readFileSync(`/proc/${pid}/stat`,'utf8').replace(/^.*\) /s,'').slice(0,1);}
 catch{const r=spawnSync('ps',['-o','stat=','-p',String(pid)],{encoding:'utf8'});if(r.status===0)state=(r.stdout||'').trim().slice(0,1);else if(r.status===1&&!(r.stdout||'').trim())return false;}
 return !['Z','X'].includes(state);
}
function baseIndexClaim(index,cwd,ref){
 const file=index+'.lock',hash=()=>crypto.createHash('sha256').update(fs.readFileSync(index)).digest('hex');
 let owner={kind:'aai-release-base-index',pid:process.pid,host:os.hostname(),token:crypto.randomBytes(16).toString('hex'),phase:'claimed',worker:null,version,repo:record.repo,base:ref,old:command('git',['rev-parse',ref],cwd).stdout.trim(),merge:record.merge,indexHash:hash()};
 const claimed=claimExclusive(file,JSON.stringify(owner)+'\n');let recovered=false;
 if(claimed.status==='held'){
  const saved=loadOrDegrade(file,{isShape:baseIndexShape});
  if(saved.status!=='ok'||!deadOwner(saved.data)||saved.data.version!==version||saved.data.repo!==record.repo||saved.data.base!==ref||saved.data.merge!==record.merge||saved.data.worker&&saved.data.phase!=='updated'&&processAlive(saved.data.worker))refuse('base-busy','Registered base index lock has an unknown, live or foreign owner; preserve it and retry after its owner finishes');
  owner=saved.data;const privateIndex=index+'.aai-release-'+owner.token;
  if(![owner.indexHash,owner.updatedHash].includes(hash())||owner.phase==='updating'||owner.phase==='updated'&&owner.result!==0)refuse('base-busy','Interrupted base index update cannot be safely recovered; preserve its lock and private index for Git recovery');
  // Native ref transactions release their locks when their parent's pipe closes.
  for(const name of ['HEAD',ref])if(fs.existsSync(path.resolve(cwd,command('git',['rev-parse','--git-path',name],cwd).stdout.trim())+'.lock'))refuse('base-busy','Native Git ref transaction still owns the registered base');
  if(owner.phase==='updated'){if(!fs.existsSync(privateIndex)){if(hash()!==owner.updatedHash||command('git',['rev-parse',ref],cwd).stdout.trim()!==record.merge)refuse('base-busy','Interrupted base private index is unavailable');fs.copyFileSync(index,privateIndex);}recovered=true;}
  owner.pid=process.pid;owner.worker=null;atomicWrite(file,JSON.stringify(owner)+'\n');
 }else if(claimed.status!=='claimed')refuse('base-busy',`Cannot own registered base index: ${claimed.code||claimed.status}`);
 const privateIndex=index+'.aai-release-'+owner.token;
 if(!recovered)fs.copyFileSync(index,privateIndex);
 return {file,privateIndex,owner,recovered};
}
async function updateBaseTree(lock,cwd,oldHead){
 // The worker waits for permission until its PID is durably recorded. If the
 // helper is killed, this PID remains live through the native Git operation;
 // a resume never reclaims the index while that operation can still mutate it.
 const source=`import fs from 'node:fs';import crypto from 'node:crypto';import {spawnSync} from 'node:child_process';import {atomicWrite} from ${JSON.stringify(pathToFileURL(path.join(here,'lib/runtime-file.mjs')).href)};
 const c=JSON.parse(process.env.AAI_RELEASE_BASE_WORKER);let allowed=false;process.stdin.once('data',()=>{allowed=true;const r=spawnSync('git',c.args,{cwd:c.cwd,env:{...process.env,GIT_NO_LAZY_FETCH:'1',GIT_INDEX_FILE:c.index},encoding:'utf8',timeout:60000,maxBuffer:8*1024*1024});const owner=JSON.parse(fs.readFileSync(c.lock));if(owner.token!==c.token)process.exit(21);atomicWrite(c.lock,JSON.stringify({...owner,phase:'updated',result:r.status,updatedHash:r.status===0?crypto.createHash('sha256').update(fs.readFileSync(c.index)).digest('hex'):null,error:r.error?.message||r.stderr||''})+'\\n');process.exitCode=r.status===0?0:20;});process.stdin.on('end',()=>{if(!allowed)process.exitCode=20;});`;
 const child=spawn(process.execPath,['--input-type=module','-e',source],{cwd,stdio:['pipe','ignore','ignore'],env:{...process.env,AAI_RELEASE_BASE_WORKER:JSON.stringify({cwd,args:['read-tree','-u','-m',oldHead,record.merge],index:lock.privateIndex,lock:lock.file,token:lock.owner.token})}});
 child.stdin.on('error',()=>{});
 const closed=new Promise((resolve,reject)=>{child.on('error',reject);child.on('close',resolve);});
 if(!Number.isSafeInteger(child.pid)){try{await closed;}catch(e){refuse('base-update',e.message);}refuse('base-update','Base worker did not start');}
 lock.owner.worker=child.pid;lock.owner.phase='updating';atomicWrite(lock.file,JSON.stringify(lock.owner)+'\n');child.stdin.end('go');
 const code=await closed;const result=loadOrDegrade(lock.file,{isShape:baseIndexShape});
 if(code!==0||result.status!=='ok'||result.data.result!==0)refuse('base-update',result.data?.error||`Native base update failed (${code}); preserve Git recovery evidence`);
 lock.owner=result.data;
}
async function syncBase(){
 const list=git('worktree','list','--porcelain').split('\n\n');let basePath='';
 for(const block of list){if(block.split('\n').includes(`branch refs/heads/${record.base}`)){basePath=block.split('\n').find(l=>l.startsWith('worktree '))?.slice(9)||'';break;}}
 if(!basePath){console.log('- Base: SKIPPED (no registered base checkout)');stage('synced');return;}
 const ref=`refs/heads/${record.base}`;
 const at=(...args)=>command('git',args,basePath).stdout.trim();
 const index=path.resolve(basePath,at('rev-parse','--git-path','index'));
 let lock,transaction;
 try{
  lock=baseIndexClaim(index,basePath,ref);
  if(at('symbolic-ref','--quiet','HEAD')!==ref)refuse('base-checkout-moved','Registered base checkout changed branch');
  const baseHead=sha(at('rev-parse',ref),'registered base');
  if(at('rev-parse','HEAD')!==baseHead||![lock.owner.old,record.merge].includes(baseHead))refuse('base-checkout-moved','Registered base checkout changed head');
  const changed=at('diff','--name-only',lock.owner.old,record.merge).split('\n');
  const overlaps=files=>files.some(f=>changed.some(c=>c===f||c.startsWith(f+'/')||f.startsWith(c+'/')));
  if(lock.recovered){
   const differences=command('git',['diff','--name-only',record.merge,'--'],basePath,false,60000,{GIT_INDEX_FILE:lock.privateIndex}).stdout.trim().split('\n').filter(Boolean);
   if(overlaps(differences))refuse('base-dirty-overlap','Recovered base data changed after the completed native update; preserve it');
  }
  if(baseHead!==record.merge){
   if(command('git',['merge-base','--is-ancestor',baseHead,record.merge],basePath,true).status!==0)refuse('base-diverged','Registered base checkout cannot fast-forward');
   const hidden=command('git',['ls-files','-v','-z'],basePath).stdout.split('\0').filter(Boolean).filter(l=>/^[a-zS] /.test(l)).map(l=>l.slice(2));
   if(overlaps(hidden))refuse('base-hidden-edits','Registered base has hidden index paths overlapping release changes');
   if(!lock.recovered){const dirty=command('git',['status','--porcelain','-z','--untracked-files=all'],basePath).stdout.split('\0').filter(Boolean).map(l=>l.slice(3));if(overlaps(dirty))refuse('base-dirty-overlap','Registered base has dirty files overlapping release changes');}
   transaction=await baseTransaction(basePath,ref,baseHead,record.merge);
   await updateBaseTree(lock,basePath,baseHead);
   await transaction.commit();transaction=null;
  }
  if(at('symbolic-ref','--quiet','HEAD')!==ref||at('rev-parse',ref)!==record.merge)refuse('base-checkout-moved','Registered base changed during synchronization');
  fs.renameSync(lock.privateIndex,index);
  fs.unlinkSync(lock.file);lock=null;
  console.log('- Base: synced');stage('synced');
 }finally{
  if(transaction)await transaction.abort();
  if(lock){const current=loadOrDegrade(lock.file,{isShape:baseIndexShape});if(current.status==='ok'&&current.data.token===lock.owner.token&&(!current.data.worker||!processAlive(current.data.worker))){fs.rmSync(lock.privateIndex,{force:true});fs.unlinkSync(lock.file);}}
 }
}
function releaseBase(){
 let base=command('git',['symbolic-ref','refs/remotes/origin/HEAD'],root,true).stdout.trim().replace(/^refs\/remotes\/origin\//,'');
 if(!base){
  const mainExists=['refs/remotes/origin/main','refs/heads/main'].some(ref=>command('git',['rev-parse','--verify',ref],root,true).status===0);
  base=mainExists?'main':command('git',['symbolic-ref','--quiet','--short','HEAD'],root,true).stdout.trim()||'main';
 }
 const remote=`origin/${base}`;
 const baseRef=command('git',['rev-parse','--verify',`refs/remotes/${remote}`],root,true).status===0?remote:
  command('git',['rev-parse','--verify',`refs/heads/${base}`],root,true).status===0?base:'HEAD';
 return {base,baseRef,baseHead:sha(git('rev-parse',baseRef),'release base')};
}
// Read the authoritative branch without changing tracking refs. Confirm may
// obtain missing objects, but refusal must not move refs or FETCH_HEAD.
function authoritativeBase(base,obtainObjects){
 const ref=`refs/heads/${base}`,head=sha(remoteHead(ref),'remote release base');
 if(command('git',['cat-file','-e',head+'^{commit}'],root,true).status!==0){
  if(!obtainObjects)refuse('base-history','Remote base is not locally available; fetch it before a write-free preview');
  command('git',['fetch','--no-tags','--no-write-fetch-head','origin',head]);
 }
 if(remoteHead(ref)!==head)refuse('base-moved','Remote release base moved while reading its history; retry confirmation');
 return head;
}
function unchangedBase(){
 if(authoritativeBase(record.base,true)!==record.baseHead)refuse('base-moved','Remote release base moved while CI ran; re-run this same --version --confirm to re-cut it on the new base');
}
const closedPr=()=>`Bound release PR #${record.pr} is closed without merge; reopen it and re-run this same --version`;
const fixHint=()=>`; fix the failure on ${record.base} and re-run this same --version`;
// A moved base is not a refusal: the same version is re-cut on it (audit, rollup, preflight, leased push), keeping the PR.
function recutIfMoved(){
 if(record.merge)return;
 const current=authoritativeBase(record.base,true);
 const moved=current!==record.baseHead||record.recut?current:null;
 if(moved&&record.pr){
  const pr=hostJson(host.prView({n:record.pr,repo:record.repo,json:fields}));
  if(pr.state==='MERGED'){if(record.recut)abandonRecut(pr);return;}
  if(pr.state!=='OPEN')refuse('identity',closedPr());
  queuedOrRefuse();
 }
 if(moved)recutRelease(moved);
}
// A merged release PR is never re-cut (D9): the pending re-cut is dropped and the journal returns to the binding the merged head was cut with.
function abandonRecut(pr){
 const cut=record.recut,at=new Date().toISOString();
 if(record.head&&pr.headRefOid===record.head&&record.head!==cut.fromHead){
  // The re-cut head was pushed and then merged: the re-cut is complete, only its journal write was missing.
  record.recuts=[...(record.recuts||[]),{fromBase:cut.fromBase,toBase:record.baseHead,fromHead:cut.fromHead,toHead:record.head,at}];
  record.recut=null;stage('pr');return;
 }
 if(pr.headRefOid!==cut.fromHead)refuse('head-moved',`Merged release PR head ${pr.headRefOid} is neither the journaled head ${cut.fromHead} nor the pending re-cut head ${record.head||'(none)'}`);
 restoreMergedBinding(cut,false);
}
// Returns the journal to the binding a merged head was cut with; the merged head must carry the rollup of that binding's base.
function restoreMergedBinding(cut,dropLastRecut){
 const rolled=rollup(blob(`${cut.fromBase}:CHANGELOG.md`));
 const merged=command('git',['cat-file','blob',`${cut.fromHead}:CHANGELOG.md`],root,true);
 if(merged.status!==0||merged.stdout!==rolled.content)refuse('identity','Merged release head does not carry the rollup of the journaled base; preserve the journal for recovery');
 const ref=`refs/heads/${record.branch}`,local=command('git',['rev-parse','--verify',ref],root,true);
 const localHead=local.status===0?local.stdout.trim():'';
 const ours=!localHead||localHead===cut.fromHead||[record.head,record.baseHead,cut.fromBase].includes(localHead)||(command('git',['rev-parse',localHead+'^'],root,true).stdout.trim()===record.baseHead&&command('git',['log','-1','--format=%s',localHead],root,true).stdout.trim()===`chore(release): ${version}`);
 if(!ours)refuse('head-moved',`Local ${ref} is ${localHead}, not a head of this release`);
 if(record.worktree){
  if(worktreeBlock(git('worktree','list','--porcelain'),record.worktree))command('git',['worktree','remove','--force',record.worktree]);
  fs.rmSync(record.worktree,{recursive:true,force:true});record.worktree=null;
 }
 if(localHead&&localHead!==cut.fromHead)command('git',['update-ref','-d',ref,localHead]);
 if(dropLastRecut){const gone=record.recuts[record.recuts.length-1];record.recuts=record.recuts.slice(0,-1);record.superseded=[...(record.superseded||[]),gone.toHead];}
 Object.assign(record,{baseHead:cut.fromBase,head:cut.fromHead,content:rolled.content,notes:rolled.notes,recut:null});
 stage('pr');
}
// The PR was read OPEN before the preflight; it is read again right before the leased push, and a PR that is no longer OPEN is never pushed to or edited.
function settlePrAfterPreflight(){
 const pr=hostJson(host.prView({n:record.pr,repo:record.repo,json:fields}));
 if(pr.state==='MERGED'){abandonRecut(pr);return;}
 refuse('identity',pr.state==='CLOSED'?closedPr():`Release PR #${record.pr} changed state while the re-cut was prepared; re-run this same --version`);
}
function recutRelease(newBase){
 const ref=`refs/heads/${record.branch}`;
 const live=remoteHead(ref);
 // In memory until the journal write below: a refusing guard leaves the journal byte-identical.
 if(!record.recut)record.recut={fromBase:record.baseHead,fromHead:live===''&&!record.pr?null:record.head};
 const tagSeen=Boolean(remoteHead(`refs/tags/${version}`))||command('git',['rev-parse','--verify',`refs/tags/${version}`],root,true).status===0;
 if(tagSeen)refuse('tag-exists',`Tag ${version} exists; a published version is never re-cut`);
 const descends=command('git',['merge-base','--is-ancestor',record.baseHead,newBase],root,true).status===0;
 if(!descends)refuse('base-rewritten',`Remote ${record.base} no longer contains the audited base ${record.baseHead}`);
 const remote=live||null;
 const allowedHeads=[record.recut.fromHead,...(record.head?[record.head]:[])];
 if(!allowedHeads.includes(remote))refuse('head-moved',`Remote release head ${remote||'(absent)'} is neither the journaled head ${record.recut.fromHead||'(never pushed)'} nor the pending re-cut head ${record.head||'(none)'}`);
 if(newBase===record.baseHead)return;
 if(record.head&&remote===record.head&&record.head!==record.recut.fromHead){
  // A pending re-cut that was pushed before its journal write: fold it in, so the next lease is on the pushed head.
  record.recuts=[...(record.recuts||[]),{fromBase:record.recut.fromBase,toBase:record.baseHead,fromHead:record.recut.fromHead,toHead:record.head,at:new Date().toISOString()}];
  record.recut={fromBase:record.baseHead,fromHead:record.head};
 }
 const local=command('git',['rev-parse','--verify',ref],root,true);
 const localHead=local.status===0?local.stdout.trim():'';
 if(localHead&&![record.head,record.baseHead].includes(localHead))refuse('head-moved',`Local ${ref} is ${localHead}, not the journaled ${record.head||record.baseHead}`);
 const rolled=rollup(blob(`${newBase}:CHANGELOG.md`));
 const missing=audit(rolled.notes,true,newBase,record.since||null);if(missing.length)refuse('missing-notes',missing.join('; '));
 if(authoritativeBase(record.base,true)!==newBase)refuse('base-moved','Remote release base moved during notes audit; retry confirmation');
 if(record.worktree){
  if(worktreeBlock(git('worktree','list','--porcelain'),record.worktree))command('git',['worktree','remove','--force',record.worktree]);
  record.worktree=null;
 }
 // Compare-and-swap from the journaled tip: a local branch that moved meanwhile makes git refuse.
 if(localHead)command('git',['update-ref','-d',ref,localHead]);
 Object.assign(record,{baseHead:newBase,content:rolled.content,notes:rolled.notes,head:null});
 stage('recut');
}
// Release preflight: the tracked node tests that read CHANGELOG run against the rolled tree before any push of a release head.
function preflightRun(commit,file){
 const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'aai-release-pf.'));
 try{
  const wt=path.join(tmp,'repo'),home=path.join(tmp,'home'),cache=path.join(tmp,'cache'),conf=path.join(tmp,'config');
  for(const d of [home,cache,conf])fs.mkdirSync(d,{recursive:true});
  // An allowlisted environment: the operator's credentials, GIT_*/GH_*/GITHUB_*/AAI_* variables and caches never reach the test
  // (the only GIT_* keys it holds are the two set below).
  const env={};
  for(const k of ['PATH','LANG','LC_ALL','LC_CTYPE','TZ','TERM','TMPDIR','TEMP','TMP','SYSTEMROOT','WINDIR','COMSPEC','PATHEXT'])if(process.env[k]!==undefined)env[k]=process.env[k];
  // The system git config is not read either (it can name an OS credential helper), and git never prompts.
  Object.assign(env,{HOME:home,USERPROFILE:home,XDG_CACHE_HOME:cache,XDG_CONFIG_HOME:conf,GIT_CONFIG_NOSYSTEM:'1',GIT_TERMINAL_PROMPT:'0'});
  const sh=(args,cwd)=>{const r=spawnSync('git',args,{cwd,encoding:'utf8',timeout:60000,maxBuffer:8*1024*1024,env});if(r.error||r.status!==0)refuse('git-command',`git ${args.join(' ')}: ${r.error?.message||r.stderr?.trim()||`exit ${r.status}`}`);return r;};
  sh(['clone','--quiet','--shared','--no-checkout',root,wt],tmp);
  sh(['-C',wt,'checkout','--quiet','--detach',commit],tmp);
  sh(['-C',wt,'remote','remove','origin'],tmp);
  // Own process group: the timeout kills only the runner, so the whole group is killed afterwards (POSIX). Windows has no group; taskkill /T reaches only children the dead runner still parents, a documented limit.
  const r=spawnSync(process.execPath,['--test',file],{cwd:wt,env,encoding:'utf8',timeout:preflightSeconds*1000,killSignal:'SIGKILL',maxBuffer:8*1024*1024,detached:process.platform!=='win32'});
  const timedOut=Boolean(r.error&&r.error.code==='ETIMEDOUT');
  if(r.pid){if(process.platform==='win32'){if(timedOut)spawnSync('taskkill',['/PID',String(r.pid),'/T','/F'],{windowsHide:true});}else{try{process.kill(-r.pid,'SIGKILL');}catch{}}}
  return {ok:!r.error&&r.status===0,timedOut,tail:`${r.stdout||''}${r.stderr||''}`.trim().split('\n').slice(-20).join('\n')};
 }finally{
  fs.rmSync(tmp,{recursive:true,force:true});
 }
}
function releasePreflight(){
 const tracked=git('ls-tree','-r','-z','--name-only',record.head).split('\0').filter(Boolean).filter(p=>p.split('/').includes('tests')&&p.endsWith('.test.mjs'));
 const files=tracked.filter(p=>{const text=blob(`${record.head}:${p}`);return text.includes('CHANGELOG');});
 if(!files.length){console.log('- Release preflight: SKIPPED (no tracked tests/**/*.test.mjs reads CHANGELOG)');return;}
 let passed=0;
 for(const file of files){
  const rolled=preflightRun(record.head,file);
  if(rolled.ok){passed++;continue;}
  const baseFails=!preflightRun(record.baseHead,file).ok;
  if(!baseFails)refuse('release-preflight',`${file} fails only on the rolled payload${rolled.timedOut?` (timed out after ${preflightSeconds}s)`:''}; last 20 output lines:\n${rolled.tail}`);
  console.log(`- Release preflight: ${file} FAILS ON BASE TOO (not caused by the rollup; CI decides)`);
 }
 console.log(`- Release preflight: ${passed} of ${files.length} file(s) passed on the rolled payload`);
}
// The one place a release head is pushed (first cut and re-cut): preflight first, then the leased push.
function pushRelease(){
 releasePreflight();
 if(record.pr&&hostJson(host.prView({n:record.pr,repo:record.repo,json:fields})).state!=='OPEN')return false;
 const branch=record.branch;
 if(isAzure())verifyAzureGitOrigin(record.repo);
 const lease=record.recut&&record.recut.fromHead?`--force-with-lease=refs/heads/${branch}:${record.recut.fromHead}`:`--force-with-lease=refs/heads/${branch}:`;
 command('git',['push','--no-follow-tags',lease,'origin',`${record.head}:refs/heads/${branch}`]);
 return true;
}
// A merge queue only enqueues: an OPEN PR that is in the queue is pending, not refused. An armed auto-merge alone is not a queue; its checks are still evaluated.
function queuedOrRefuse(){
 if(isAzure())return;
 const r=host.prView({n:record.pr,repo:record.repo,json:'state,isInMergeQueue,autoMergeRequest'});
 let q=null;if(!r.error&&r.status===0)try{q=JSON.parse(r.stdout);}catch{}
 if(q&&q.state==='OPEN'&&q.isInMergeQueue===true)pending('merge-queue',`Release PR #${record.pr} is queued in the merge queue and has not merged yet`);
}
// Export the same boundary used by every release required-check observation.
export function readReleaseRequiredChecks({pr,repo,head,cwd=root,run=host?.checksRunner()}={}) {
 return readCurrentChecks({pr,repo,expectedHead:head,required:true,cwd,run}).checks;
}
function requiredChecks(allowEmpty=false){
 let checks;try{checks=readReleaseRequiredChecks({pr:record.pr,repo:record.repo,head:record.head});}catch(e){refuse('github-checks',e.message);}
 if(!checks.length&&!allowEmpty)refuse('required-checks','No required checks reported');return checks;
}

// Required contexts of the base branch, read-access only: classic protection (branch endpoint) plus rulesets. Unreadable = named degrade (D2); malformed = refusal (D3).
// paged: read every page of a list endpoint. `gh api --paginate --slurp` (gh 2.48+) answers one array of page arrays; an older gh rejects --slurp, which lands in the unreadable branch below (named line), never a silent first-page read.
function contextSource(source,endpoint,extract,paged=false) {
 const r=host.api({endpoint,paged});
 if(r.error||r.status!==0)return {source,unreadable:r.error?.message||(r.stderr||'').split('\n')[0].trim()||`exit ${r.status}`};
 let data;try{data=JSON.parse(r.stdout);}catch{refuse('required-contexts','Invalid JSON from gh api '+endpoint);}
 const shape=why=>refuse('required-contexts',`Unexpected shape from gh api ${endpoint}: ${why}`);
 if(paged){if(!Array.isArray(data)||data.some(p=>!Array.isArray(p)))shape('rules answer is not an array');data=data.flat();}
 const found=extract(data,shape);
 return found===null?{source,unreadable:'protected branch without a readable protection object'}:{source,contexts:found};
}
function classicContexts(data,shape) {
 if(data===null||typeof data!=='object'||Array.isArray(data)||typeof data.protected!=='boolean')shape('branch answer without a boolean protected');
 if(!data.protected)return [];
 if(data.protection===undefined||data.protection===null)return null;
 if(typeof data.protection!=='object'||Array.isArray(data.protection))shape('protection is not an object');
 const rsc=data.protection.required_status_checks;
 if(rsc===undefined||rsc===null)return [];
 if(typeof rsc!=='object'||Array.isArray(rsc))shape('required_status_checks is not an object');
 if(rsc.enforcement_level==='off')return [];
 const names=[];
 if(rsc.contexts!==undefined){if(!Array.isArray(rsc.contexts)||rsc.contexts.some(c=>typeof c!=='string'))shape('contexts is not a list of strings');names.push(...rsc.contexts);}
 if(rsc.checks!==undefined){if(!Array.isArray(rsc.checks)||rsc.checks.some(c=>!c||typeof c.context!=='string'))shape('checks is not a list of context entries');names.push(...rsc.checks.map(c=>c.context));}
 return names;
}
function rulesetContexts(data,shape) {
 if(!Array.isArray(data))shape('rules answer is not an array');
 const names=[];
 for(const rule of data.filter(r=>r&&r.type==='required_status_checks')){
  const list=rule.parameters&&rule.parameters.required_status_checks;
  if(!Array.isArray(list)||list.some(c=>!c||typeof c.context!=='string'))shape('required_status_checks rule without a list of contexts');
  names.push(...list.map(c=>c.context));
 }
 return names;
}
function requiredContexts() {
 const base=`repos/${record.repo}`,branch=encodeURIComponent(record.base);
 const answers=[contextSource('protection',`${base}/branches/${branch}`,classicContexts),contextSource('rulesets',`${base}/rules/branches/${branch}`,rulesetContexts,true)];
 const lost=answers.filter(a=>a.unreadable!==undefined);
 if(lost.length)console.log(`- Required contexts: ${lost.map(a=>`UNREADABLE ${a.source} (${a.unreadable})`).join('; ')}${lost.length===answers.length?'; waiting on reported required checks only':''}`);
 return [...new Set(answers.flatMap(a=>a.contexts||[]))];
}
function registeredChecks(){
 const end=Date.now()+checksGrace*1000;
 for(;;){
  const c=requiredChecks(true);
  if(c.length)return c;
  if(Date.now()>=end)refuse('required-checks',`No required checks registered within ${checksGrace}s`);
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,interval*1000);
 }
}
// After watch-ci: every reported check passes and every required context appears by name with bucket pass, bounded by AAI_RELEASE_WAIT_SECONDS.
function awaitContexts(contexts) {
 const end=Date.now()+maxWait*1000;
 for(;;){
  const settled=requiredChecks();
  const bad=settled.filter(c=>!['pass','pending'].includes(c.bucket));
  if(bad.length)refuse('required-checks',`Required check not passing: ${bad.map(c=>`${c.name} (${c.bucket})`).join(', ')}${fixHint()}`);
  const unsettled=contexts.filter(n=>!settled.some(c=>c.name===n&&c.bucket==='pass'));
  const waiting=settled.filter(c=>c.bucket==='pending').map(c=>c.name);
  if(!unsettled.length&&!waiting.length)return settled;
  if(Date.now()>=end)refuse('required-contexts',`Required contexts not passed within ${maxWait}s: ${[...new Set([...unsettled,...waiting])].join(', ')}`);
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,interval*1000);
 }
}
function azureTagSnapshot(ref){
 const peeledRef=`${ref}^{}`;
 const facts=new Map();
 for(const row of git('ls-remote','--tags','origin',ref,peeledRef).split('\n').filter(Boolean)){
  const [oid,name]=row.split('\t');
  if(!fullSha(oid)||![ref,peeledRef].includes(name)||facts.has(name))refuse('tag-mismatch','Malformed remote Azure release tag');
  facts.set(name,oid);
 }
 if(facts.has(peeledRef)&&!facts.has(ref))refuse('tag-mismatch','Remote release tag has a peeled result without a tag object');
 return {object:facts.get(ref),peeled:facts.get(peeledRef)};
}
function verifyAzureTagObject(oid){
 const read=command('git',['cat-file','tag',oid],root,true);
 if(read.status!==0)refuse('tag-mismatch','Release tag is not an annotated tag');
 const separator=read.stdout.indexOf('\n\n');
 const header=read.stdout.slice(0,separator).split('\n');
 if(separator<0||header[0]!==`object ${record.merge}`||header[1]!=='type commit'||header[2]!==`tag ${version}`||
  trim(read.stdout.slice(separator+2))!==trim(record.notes))refuse('tag-mismatch','Annotated release tag does not match the recorded merge and release notes');
}
function publishAzureTag(){
 const base=authoritativeBase(record.base,false);
 const parents=git('rev-list','--parents','-n','1',record.merge).split(' ');
 if(parents.length!==2||command('git',['merge-base','--is-ancestor',record.baseHead,parents[1]],root,true).status!==0||
  command('git',['merge-base','--is-ancestor',record.merge,base],root,true).status!==0||
  blob(`${record.merge}:CHANGELOG.md`)!==record.content||blob(`${record.merge}:docs/ai/AAI_VERSION.md`)!==blob(`${record.head}:docs/ai/AAI_VERSION.md`)){
  refuse('merge-identity','Azure merge is not on the target branch with the recorded release payload');
 }
 const ref=`refs/tags/${version}`;
 const remote=azureTagSnapshot(ref);
 if(remote.object){
  if(remote.peeled!==record.merge)refuse('tag-mismatch','Remote tag does not peel to the Azure merge SHA');
  if(command('git',['cat-file','-e',remote.object],root,true).status!==0)command('git',['fetch','--no-tags','--no-write-fetch-head','origin',ref]);
  verifyAzureTagObject(remote.object);
  const again=azureTagSnapshot(ref);
  if(again.object!==remote.object||again.peeled!==record.merge)refuse('tag-mismatch','Remote release tag changed during verification');
 }else{
  let pins;
  try{pins=verifySubmodulePins({root,commit:record.merge,origin:record.origin,timeout:preflightSeconds*1000});}
  catch(error){refuse('submodule-pins',error.message);}
  console.log(`- Submodules: ${pins} distinct pinned commit(s) verified from configured remotes`);
  const local=command('git',['rev-parse','--verify',ref],root,true);
  if(local.status!==0){
   const notes=path.join(path.dirname(journal),`tag-${crypto.randomBytes(6).toString('hex')}.md`);
   try{
    fs.writeFileSync(notes,record.notes,{mode:0o600});
    command('git',['tag','--annotate','--no-sign','--cleanup=verbatim','--file',notes,'--',version,record.merge]);
   }finally{fs.rmSync(notes,{force:true});}
  }
  const object=sha(git('rev-parse',ref),'local release tag');
  verifyAzureTagObject(object);
  // Use the immutable object ID, not a local ref that can be changed by another process.
  verifyAzureGitOrigin(record.repo);
  command('git',['push','--no-follow-tags',`--force-with-lease=${ref}:`,'origin',`${object}:${ref}`]);
  const after=azureTagSnapshot(ref);
  if(after.object!==object||after.peeled!==record.merge)refuse('tag-mismatch','Pushed Azure release tag could not be verified');
 }
 stage('verified');
}
async function main(){
 if(!Number.isFinite(maxWait)||maxWait<0||!Number.isFinite(interval)||interval<0||!Number.isFinite(checksGrace)||checksGrace<0)refuse('arguments','Invalid wait interval');
 if(!Number.isFinite(preflightSeconds)||preflightSeconds<=0)refuse('arguments','Invalid AAI_RELEASE_PREFLIGHT_SECONDS');
 root=git('rev-parse','--show-toplevel');
 if(auditOnly){if(onlineAudit)resolveHost();const local=releaseBase();const head=onlineAudit?authoritativeBase(local.base,false):local.baseHead;const missing=audit(fs.readFileSync(auditFile,'utf8'),onlineAudit,head,resolveSince(head));for(const item of missing)console.log(item);return;}
 if(!confirmed)refuse('confirmation','Explicit --confirm is required for release mutations');
 // The AAI attribution of the project on the release commit and PR body (spec-aai-attribution-footer D6).
 const attr=resolveAttribution({root});for(const n of attr.notes)console.error('NOTE '+n);
 if(!version||command('git',['check-ref-format',`refs/tags/${version}`],root,true).status!==0)refuse('version','Explicit valid tag version is required');
 if(!validTagVersion(version))refuse('version',`Version ${version} does not match the release.yml tag pattern v?[0-9]...; the release would merge but never publish`);
 resolveHost();
 if(!isAzure())hostText(host.authStatus());
 const binding=hostJson(host.repoView()),repo=binding.nameWithOwner;
 const origin=git('config','--get','remote.origin.url');
 if(!repo||(isAzure()?azureRepoId(origin):githubOrigin(origin))!==repo)refuse('identity','Origin and release repository disagree');
 const repositoryId=isAzure()?binding.repositoryId:undefined;
 if(isAzure())verifyAzureGitOrigin(repo);
 const common=path.resolve(root,git('rev-parse','--git-common-dir'));journal=path.join(common,'aai/releases',crypto.createHash('sha256').update(version).digest('hex')+'.json');
 const branch=`chore/release-${version}`;
 // Opt-in promotion (docs/ai/release-config.yaml): validated before any journal, branch or ref write.
 const promotion=resolvePromotion({root,base:releaseBase().base});
 if(promotion.state==='on'&&!remoteHead(`refs/heads/${promotion.target}`))refuse('promotion-target-missing',`Target branch ${promotion.target} does not exist on origin; create it or change promote_target in docs/ai/release-config.yaml`);
 const promote=tagPublished=>{
  if(promotion.state==='noop')console.log(noopLine(promotion.target,version));
  if(promotion.state!=='on')return;
  promoteRelease({root,version,merge:record.merge,source:promotion.source,target:promotion.target,submodules:promotion.submodules,tagPublished,out:l=>console.log(l),progress:e=>{record.promotion=[...(record.promotion||[]),e];atomicSave();}});
  stage('promoted');
 };
 claimRun();
 const loaded=loadOrDegrade(journal,{isShape:journalShape});
 if(loaded.status==='corrupt')refuse('journal-corrupt','Release journal is unreadable, malformed or has invalid durable fields; preserve it for recovery');
 if(loaded.status==='ok'){
  record=loaded.data;
  if(record.repo!==repo||record.repositoryId!==repositoryId||record.origin!==origin||record.version!==version||record.branch!==branch)refuse('identity','Journal repository/version/branch mismatch');
  if(!record.pr&&rollup(blob(`${record.baseHead}:CHANGELOG.md`)).content!==record.content)refuse('identity','Journal content differs from the base rollup');
  // A resume keeps the journaled audit baseline; naming a different one is a different release.
  const since=resolveSince(record.baseHead);
  if(since&&record.since!==since)refuse('identity',`Audit baseline ${sinceRef} differs from the journaled baseline ${record.since||'(none)'}; resume without --since or with the same baseline`);
 }else{
  // Preflight before persistent refs, journal, worktree, commit or push.
  const {base,baseRef}=releaseBase();const baseHead=authoritativeBase(base,true);
  if(remoteHead(`refs/heads/${branch}`)||command('git',['rev-parse','--verify',`refs/heads/${branch}`],root,true).status===0)refuse('identity','Release branch exists without durable authorization');
  if(remoteHead(`refs/tags/${version}`)||command('git',['rev-parse','--verify',`refs/tags/${version}`],root,true).status===0)refuse('tag-exists',`Tag ${version} exists without a matching journal`);
  const since=resolveSince(baseHead);
  const rolled=rollup(blob(`${baseHead}:CHANGELOG.md`));const missing=audit(rolled.notes,true,baseHead,since);if(missing.length)refuse('missing-notes',missing.join('; '));
  if(authoritativeBase(base,true)!==baseHead)refuse('base-moved','Remote release base moved during notes audit; retry confirmation');
  const ambiguous=hostJson(host.prList({repo,head:branch,state:'all',json:fields}));if(Array.isArray(ambiguous)&&ambiguous.length===1&&ambiguous[0].state==='CLOSED')refuse('identity',`Release PR #${ambiguous[0].number} on ${branch} is closed without a matching journal; delete branch ${branch} and re-run this same --version`);if(!Array.isArray(ambiguous)||ambiguous.length)refuse('identity','Existing or ambiguous release PR has no matching journal');
  record={version,repo,repositoryId,origin,base,baseRef,baseHead,branch,notes:rolled.notes,content:rolled.content,head:null,pr:null,merge:null,since,stage:'initialized'};
  fs.mkdirSync(path.dirname(journal),{recursive:true});atomicSave();
 }
 recutIfMoved();
 if(!record.head){
  const existing=command('git',['rev-parse','--verify',`refs/heads/${branch}`],root,true);
  if(existing.status===0&&existing.stdout.trim()!==record.baseHead){
   // A crash after commit may precede saving its SHA. Recover only the exact
   // payload and parent authorized by the initialized journal.
   const head=sha(existing.stdout.trim(),'prepared');
   if(git('rev-parse',head+'^')!==record.baseHead||git('log','-1','--format=%s',head)!==`chore(release): ${version}`||git('diff-tree','--no-commit-id','--name-only','-r',head)!=='CHANGELOG.md\ndocs/ai/AAI_VERSION.md'||blob(head+':CHANGELOG.md')!==record.content)refuse('identity','Unbound prepared release branch');
   record.head=head;atomicSave();
  }else{
   if(existing.status===0&&!record.worktree)refuse('identity','Unbound uncommitted release branch');
   if(!record.worktree){record.worktree=fs.realpathSync.native(fs.mkdtempSync(path.join(os.tmpdir(),'aai-release-wt.')));atomicSave();}
   const wt=record.worktree;
   const registered=worktreeBlock(git('worktree','list','--porcelain'),wt);
   if(registered){
    if(!registered.split('\n').includes(`branch refs/heads/${branch}`))refuse('identity','Preparation worktree changed branch');
    const dirty=command('git',['status','--porcelain','--untracked-files=all'],wt).stdout.trimEnd().split('\n').filter(Boolean).map(l=>l.slice(3));
    if(dirty.some(f=>!['CHANGELOG.md','docs/ai/AAI_VERSION.md'].includes(f)))refuse('preparation-dirty','Preparation worktree has unrelated changes');
   }else if(existing.status===0)command('git',['worktree','add','-q',wt,branch]);
   else command('git',['worktree','add','-q','-b',branch,wt,record.baseHead]);
   stage('worktree');
   fs.writeFileSync(path.join(wt,'CHANGELOG.md'),record.content);fs.mkdirSync(path.join(wt,'docs/ai'),{recursive:true});
   fs.writeFileSync(path.join(wt,'docs/ai/AAI_VERSION.md'),`# AAI Version\n\n- Version: ${version}\n\nNotes:\n- Written by the release engines at each cut.\n`);
   stage('payload');
   command('git',['add','--','CHANGELOG.md','docs/ai/AAI_VERSION.md'],wt);command('git',['commit','-q','-m',`chore(release): ${version}`,'-m','no-notes: release cut rolls up previously recorded entries',...attr.commitArgs],wt);
   const made=sha(command('git',['rev-parse','HEAD'],wt).stdout.trim(),'release');
   // .gitattributes (text/eol/filter) can make `git add` rewrite the bytes; fail closed before the head is journaled or pushed.
   if(blob(made+':CHANGELOG.md')!==record.content)refuse('changelog-normalized','Committed CHANGELOG.md differs from the journaled rollup (git attributes such as eol/text/filter rewrote it); release refused so the byte-exact guarantee is not broken silently');
   record.head=made;atomicSave();
  }
 }
 if(record.worktree){
  const registered=worktreeBlock(git('worktree','list','--porcelain'),record.worktree);
  if(registered){
   if(!registered.split('\n').includes(`branch refs/heads/${branch}`)||command('git',['status','--porcelain'],record.worktree).stdout.trim())refuse('preparation-dirty','Prepared worktree changed after commit');
   command('git',['worktree','remove',record.worktree]);
  }
  record.worktree=null;atomicSave();
 }
 if(!record.pr)stage('prepared');
 sha(record.head,'journal release');
 if(record.recut){
  if(remoteHead(`refs/heads/${branch}`)!==record.head&&!pushRelease())settlePrAfterPreflight();
  else{
   record.recuts=record.recuts||[];
   record.recuts.push({fromBase:record.recut.fromBase,toBase:record.baseHead,fromHead:record.recut.fromHead,toHead:record.head,at:new Date().toISOString()});
   record.recut=null;stage('pushed');
  }
 }
 if(record.pr&&record.stage==='pushed'&&(record.recuts||[]).length){
  // The PR follows the branch: GitHub updates its head asynchronously, so wait for it before rewriting the body and reading checks.
  const followed=boundedPoll(()=>hostJson(host.prView({n:record.pr,repo,json:fields})),p=>p.state!=='OPEN'||p.headRefOid===record.head,'identity');
  if(followed.state!=='OPEN'){
   // Merged or closed while the push propagated: never edit it; the bound head decides what continues.
   if(followed.headRefOid!==record.head){
    // GitHub completed a merge of the previous head while the re-cut was pushed: return to that binding and publish the merged head.
    const last=record.recuts[record.recuts.length-1];
    if(followed.state==='MERGED'&&last.fromHead&&followed.headRefOid===last.fromHead)restoreMergedBinding({fromBase:last.fromBase,fromHead:last.fromHead},true);
    else refuse('identity',`Release PR #${record.pr} is ${followed.state} on ${followed.headRefOid}, not on the re-cut head ${record.head}; preserve the journal for recovery`);
   }else{record.stage='pr';atomicSave();}
  }else{
  const edited=path.join(path.dirname(journal),'body-'+crypto.randomBytes(6).toString('hex')+'.md');
  try{fs.writeFileSync(edited,attr.footer(`Automated release cut for ${version}.\n\nBound release: ${repo} ${branch} ${record.head}.\n\nno-notes: release rollup contains the previously recorded entries.\n`+record.recuts.map(e=>`\nRe-cut: ${e.fromHead} on ${e.fromBase} -> ${e.toHead} on ${e.toBase}.\n`).join('')));hostText(host.prEdit({repo,n:record.pr,bodyFile:edited}));}finally{fs.unlinkSync(edited);}
  record.stage='pr';atomicSave();
  }
 }
 let prs=hostJson(host.prList({repo,head:branch,state:'all',json:fields}));if(!Array.isArray(prs)||prs.length>1)refuse('identity','Ambiguous release PRs');
 let pr=prs.length?identity(prs[0]):null;
 if(isAzure()&&record.pr&&!pr)pr=identity(hostJson(host.prView({n:record.pr,repo,json:fields})));
 if(record.pr&&!pr)refuse('identity','Journal PR no longer exists');
 if(!pr){
  const head=remoteHead(`refs/heads/${branch}`);if(head&&head!==record.head)refuse('head-moved','Remote release head moved');
  if(!head)pushRelease();stage('pushed');
  const body=path.join(path.dirname(journal),'body-'+crypto.randomBytes(6).toString('hex')+'.md');
  try{
   fs.writeFileSync(body,attr.footer(`Automated release cut for ${version}.\n\nBound release: ${repo} ${branch} ${record.head}.\n\nno-notes: release rollup contains the previously recorded entries.\n`));
   const url=hostText(host.prCreate({repo,base:record.base,head:branch,title:`chore(release): ${version}`,bodyFile:body}));
   if(isAzure()?!validPrUrl(url):!/^https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/pull\/\d+$/.test(url))refuse('empty-pr-url','PR creation did not return a valid URL');
   if(isAzure()){
    // Azure can return a created PR before the list or its source commit propagates.
    record.pr=Number(url.split('/').at(-1));
    atomicSave();
   }
  }finally{fs.unlinkSync(body);}
  prs=hostJson(host.prList({repo,head:branch,state:'all',json:fields}));
  if(isAzure()&&prs.length===0)pr=identity(hostJson(host.prView({n:record.pr,repo,json:fields})));
  else {
   if(prs.length!==1)refuse('identity','Could not bind unique created PR');
   pr=identity(prs[0]);
  }
  record.pr=pr.number;stage('pr');
 }else{record.pr=pr.number;atomicSave();}
 if(pr.state!=='MERGED'){
  if(pr.state!=='OPEN')refuse('identity',closedPr());
  queuedOrRefuse();
  unchangedBase();
  if(!isAzure()){
   const contexts=requiredContexts();
   const required=registeredChecks();if(!Array.isArray(required)||!required.length||required.some(c=>!['pass','pending'].includes(c.bucket))){const bad=Array.isArray(required)?required.filter(c=>!['pass','pending'].includes(c.bucket)).map(c=>`${c.name} (${c.bucket})`):[];refuse('required-checks','Required checks missing, skipped or failed'+(bad.length?': '+bad.join(', '):'')+fixHint());}
   console.log(`release: waiting for required CI on PR #${record.pr}`);
   const watcher=spawnSync(process.execPath,[path.join(here,'watch-ci.mjs'),'--pr',String(record.pr),'--required','--interval-seconds',String(interval),'--max-wait-seconds',String(maxWait)],{cwd:root,encoding:'utf8',timeout:(maxWait+15)*1000,stdio:['ignore','inherit','pipe']});
   if(watcher.error||watcher.status!==0)refuse('ci',watcher.error?.message||trim(watcher.stderr||'CI watcher failed'));
   awaitContexts(contexts);
  }
  pr=identity(hostJson(host.prView({n:record.pr,repo,json:fields})));if(remoteHead(`refs/heads/${branch}`)!==record.head)refuse('head-moved','Release head moved before merge');
  unchangedBase();
  const attempt=host.prMerge({repo,n:record.pr,head:record.head});
  const failed=Boolean(attempt.error)||attempt.status!==0;
  pr=identity(hostJson(host.prView({n:record.pr,repo,json:fields})));
  if(pr.state!=='MERGED'){
   queuedOrRefuse();
   if(isAzure()){
    if(!failed||/polic(?:y|ies)/i.test(attempt.stderr||''))pending('merge-policy',`Azure PR #${record.pr} is still open; check branch policies and resume this version`);
    hostText(attempt);
   }
   const policyRefusal=/the base branch policy prohibits the merge/;
   if(failed){
    if(policyRefusal.test(attempt.stderr||''))pending('merge-policy',`Release PR #${record.pr} is still open: GitHub's base branch policy has not accepted the merge yet; resume once it is satisfied`);
    refuse('github-command',`gh pr merge ${record.pr}: ${attempt.error?.message||(attempt.stderr||'').trim()||`exit ${attempt.status}`}`);
   }
   refuse('merge','Release PR did not merge');
  }
 }
 const merged=sha(pr.mergeCommit?.oid,'merge');
 if(isAzure()&&record.merge&&record.merge!==merged)refuse('merge-identity','Azure PR merge changed since the previous run');
 record.merge=merged;stage('merged');
 command('git',['fetch','--no-tags','origin',record.base]);
 if(isAzure()){verifyAzureGitOrigin(record.repo);publishAzureTag();}
 else {
  if(command('git',['cat-file','-e',`${record.merge}:.github/workflows/release.yml`],root,true).status!==0){console.log('- Publication: SKIPPED (no release.yml; manual tagging retained)');promote(false);console.log(`- Version: ${version}\n- PR: ${pr.url}\n- Merge SHA: ${record.merge}`);return;}
  boundedPoll(()=>hostJson(host.runList({repo,workflow:'release.yml',commit:record.merge,json:'databaseId,headSha,status,conclusion'})),runs=>{if(!Array.isArray(runs)||runs.length>1)refuse('workflow','Ambiguous workflow runs');if(!runs.length)return false;const r=runs[0];if(r.headSha!==record.merge)refuse('workflow','Workflow SHA mismatch');if(r.status!=='completed')return false;if(r.conclusion!=='success')refuse('workflow','Release workflow failed');return true;},'workflow-timeout');stage('workflow');
  const tags=git('ls-remote','--tags','origin',`refs/tags/${version}`,`refs/tags/${version}^{}`).split('\n').filter(Boolean);const peeled=tags.find(l=>l.endsWith(`refs/tags/${version}^{}`));if(!peeled||peeled.split(/\s/)[0]!==record.merge)refuse('tag-mismatch','Peeled remote tag does not equal merged release SHA');
  const release=hostJson(host.releaseView({repo,tag:version,json:'body,url'}));if(typeof release.body!=='string'||trim(release.body)!==trim(record.notes))refuse('notes-mismatch','Published release body differs from rolled notes');if(!/^https:\/\/github\.com\//.test(release.url||''))refuse('release-url','Published release URL is missing');record.releaseUrl=release.url;stage('verified');
 }
 promote(true);
 const dependents=hostJson(host.prList({repo,base:branch,state:'open',json:'number'}));if(!Array.isArray(dependents)||dependents.length)refuse('dependent-pr','Release branch has dependent PRs');
 if(isAzure())verifyAzureGitOrigin(record.repo);
 const head=remoteHead(`refs/heads/${branch}`);if(head&&head!==record.head&&!(record.superseded||[]).includes(head))refuse('cleanup-head-moved','Release branch moved before deletion');if(head)command('git',['push',`--force-with-lease=refs/heads/${branch}:${head}`,'origin',`:refs/heads/${branch}`]);stage('remote-deleted');
 const local=command('git',['rev-parse','--verify',`refs/heads/${branch}`],root,true);if(local.status===0){if(local.stdout.trim()!==record.head)refuse('cleanup-local-head','Local release branch moved');if(git('worktree','list','--porcelain').split('\n').map(l=>l.trimEnd()).includes(`branch refs/heads/${branch}`))refuse('cleanup-worktree','Release branch is checked out');command('git',['update-ref','-d',`refs/heads/${branch}`,record.head]);}stage('local-deleted');
 await syncBase();console.log(`## aai-release — complete\n- Version: ${version}\n- PR: ${pr.url}\n- Merge SHA: ${record.merge}\n- Tag SHA: ${record.merge}\n- ${isAzure()?'Publication: verified Azure Repos Git tag '+version:'Release: '+record.releaseUrl}\n- Branch: deleted`);
}
// The baseline a resume must repeat: the journaled one once a journal exists, else the operator's --since.
function resumeSince(){const s=record?record.since:sinceRef;return s?' --since '+(/^[A-Za-z0-9._/+\-~^]+$/.test(s)?s:shellQuote(s)):'';}
function shellQuote(value){return "'"+String(value).replaceAll("'",process.platform==='win32'?"''":"'\\''")+"'";}
const realOrResolve=p=>{try{return fs.realpathSync(p);}catch{return path.resolve(p);}};
// runCli: the whole command in process (aai-release.mjs imports it, so killing the launcher stops the release); returns the exit code.
export async function runCli(args=process.argv.slice(2)) {
parseArgv(args);
try{await main();}catch(e){console.error(`${e.pending?'PENDING':'REFUSED'}: ${e.causeName||'release'} — ${e.message}`);if(record)console.error(`Completed: stage=${record.stage}; release-head=${record.head||'pending'}; PR=${record.pr||'pending'}; merge=${record.merge||'pending'}`);if(version)console.error(`Resume: node ${shellQuote(path.join(here,'release-finish.mjs'))} --root ${shellQuote(root)} --version ${/^[A-Za-z0-9._/+\-]+$/.test(version)?version:shellQuote(version)} --confirm${resumeSince()}`);process.exitCode=e.pending?8:20;}finally{try{releaseClaim();}catch(e){console.error('Release claim cleanup failed: '+e.message);process.exitCode=20;}}
return process.exitCode||0;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(realOrResolve(process.argv[1])).href)await runCli();

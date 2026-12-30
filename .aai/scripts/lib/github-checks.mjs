// Current-head observations shared by watch-ci and release required-check reads.
// Use complete API pages and creation/start identity, never response order or
// conclusion preference. The PR head is read on both sides of the observation.
// Same-name checks from different apps stay distinct; required names that map
// to more than one app refuse closed instead of picking the wrong provider.
// A run whose run-level conclusion is cancelled is superseded by a newer run of
// the same workflow and event on the head (concurrency cancel-in-progress): its
// checks are pending while the sibling runs, dropped once it completed.
// The re-read that follows a cancellation refetches every run: status and
// conclusion may move, identity (created_at, workflow_id, event) may not. A run
// that is cancelled only on the re-read is superseded the same way, and refuses
// closed (workflow state moved during observation) when no sibling qualifies.
// With `completeness` the answer also says why the check list may lack a check (`incomplete`): the platform
// lists a workflow run before that run registers its checks, and names the contexts the base branch requires.
import {spawnSync} from 'node:child_process';
const REPORTED=['success','neutral','skipped'];
const sha=s=>/^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(s||'');
function fail(message) {
  throw Error(`github-checks: ${message}`);
}
function bucket(status,conclusion) {
  if(status!=='completed') {
    if(['queued','in_progress','waiting','requested','pending'].includes(status))return 'pending';
    fail(`unknown check status ${status}`);
  }
  const map= {
    success:'pass',neutral:'skipping',skipped:'skipping',failure:'fail',timed_out:'fail',action_required:'fail',startup_failure:'fail',cancelled:'cancel',stale:'fail'
  };
  if(!(conclusion in map))fail(`unknown check conclusion ${conclusion}`);
  return map[conclusion];
}
function newer(a,b) {
  for(let i=0;i<a.order.length;i++) {
    if(a.order[i]!==b.order[i])return a.order[i] > b.order[i];
  }
  return false;
}
function providerKey(c,kind) {
  if(kind==='status')return 'legacy-status';
  const app=c?.app;
  if(app&&typeof app==='object') {
    if(Number.isSafeInteger(app.id)&&app.id>0)return `app:${app.id}`;
    if(typeof app.slug==='string'&&app.slug)return `app:${app.slug}`;
    if(typeof app.name==='string'&&app.name)return `app:${app.name}`;
  }
  return 'app:none';
}
// Required contexts of a base branch, from the answers of the branch endpoint and of the rules endpoint.
export function classicContexts(data,shape) {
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
export function rulesetContexts(data,shape) {
 if(!Array.isArray(data))shape('rules answer is not an array');
 const names=[];
 for(const rule of data.filter(r=>r&&r.type==='required_status_checks')){
  const list=rule.parameters&&rule.parameters.required_status_checks;
  if(!Array.isArray(list)||list.some(c=>!c||typeof c.context!=='string'))shape('required_status_checks rule without a list of contexts');
  names.push(...list.map(c=>c.context));
 }
 return names;
}
export function readCurrentChecks({
  pr,repo,expectedHead,required=false,completeness=false,diagnoseFailures=false,cwd=process.cwd(),run
}
= {
}) {
  const invoke=run||((args,{timeout=60000}={})=>spawnSync('gh',args, {
    cwd,encoding:'utf8',timeout,maxBuffer:32*1024*1024
  }));
  function raw(args,allowed=[0]) {
    const r=invoke(args);
    if(r.error||!allowed.includes(r.status))fail(`transport ${args.join(' ')}: ${r.error?.message||r.stderr||`exit ${r.status}`}`);
    return r;
  }
  function json(args) {
    const r=raw(args);
    try {
      return JSON.parse(r.stdout);
    }
    catch {
      fail(`invalid JSON: ${args.join(' ')}`);
    }
  }
  const view=['pr','view',...(pr===undefined?[]:[String(pr)]),...(repo?['--repo',repo]:[]),'--json',completeness?'headRefOid,url,number,baseRefName':'headRefOid,url,number'];
  const before=json(view);
  if(!sha(before?.headRefOid))fail('missing PR head identity');
  const head=before.headRefOid;
  if(expectedHead&&head!==expectedHead)fail('head-SHA mismatch with release journal');
  const match=/^https:\/\/github\.com\/([\w.-]+\/[\w.-]+)\/pull\/(\d+)$/.exec(before.url||'');
  if(!match || repo&&repo!==match[1] || !Number.isSafeInteger(before.number) || before.number<1 || String(before.number)!==match[2] || /^\d+$/.test(String(pr))&&Number(pr)!==before.number)fail('missing or inconsistent repository/PR identity');
  repo=match[1];
  let names=null;
  if(required) {
    const args=['pr','checks',String(before.number||pr),'--repo',repo,'--required','--json','name,bucket,link'];
    const r=raw(args,[0,1,8]);
    let list;
    if(r.status===1&&!r.stdout.trim()&&/^no (required )?checks reported on the '[^']*' branch$/.test((r.stderr||'').trim()))list=[];
    else try {
      list=JSON.parse(r.stdout);
    }
    catch {
      fail('invalid JSON from required-check reader');
    }
    if(!Array.isArray(list)||list.some(c=>!c||typeof c.name!=='string'||!c.name||!['pass','fail','cancel','pending','skipping'].includes(c.bucket)))fail('malformed required checks');
    if(r.status===8&&!list.some(c=>c.bucket==='pending')||r.status===1&&list.length&&!list.some(c=>['fail','cancel'].includes(c.bucket)))fail('inconsistent required-check exit status');
    names=new Set(list.map(c=>c.name));
  }
  const workflows=new Map();
  let observations=[];
  const readRunList=()=>{
    const runPages=json(['api','--paginate','--slurp',`repos/${repo}/actions/runs?head_sha=${head}&per_page=100`]);
    if(!Array.isArray(runPages)||!runPages.length||runPages.some(p=>!p||!Number.isSafeInteger(p.total_count)||!Array.isArray(p.workflow_runs)))fail('malformed workflow-run pages');
    const listed=runPages.flatMap(p=>p.workflow_runs),listedTotal=runPages[0].total_count;
    if(runPages.some(p=>p.total_count!==listedTotal)||listed.length!==listedTotal)fail('incomplete or moving workflow-run pagination');
    const listedIds=new Set();
    for(const w of listed) {
      if(!w||!Number.isSafeInteger(w.id)||w.id<1)fail('malformed workflow-run identity');
      if(listedIds.has(w.id))fail('duplicate workflow-run identity across pages');
      listedIds.add(w.id);
      if(w.head_sha!==head)fail(`workflow-run head-SHA mismatch: ${w.id}`);
      if(!Number.isFinite(Date.parse(w.created_at||''))||!Number.isSafeInteger(w.workflow_id)||w.workflow_id<1||typeof w.event!=='string'||!w.event||typeof w.status!=='string')fail(`malformed workflow-run identity: ${w.id}`);
    }
    return listed;
  };
  const newerRun=(a,b)=>{
    const ta=Date.parse(a.created_at),tb=Date.parse(b.created_at);
    return ta!==tb?ta>tb:a.id>b.id;
  };
  const readCheckRuns=(refresh=false)=>{
    const fetched=new Set();
    const pages=json(['api','--paginate','--slurp',`repos/${repo}/commits/${head}/check-runs?filter=all&per_page=100`]);
    if(!Array.isArray(pages)||!pages.length||pages.some(p=>!p||!Number.isSafeInteger(p.total_count)||!Array.isArray(p.check_runs)))fail('malformed check-run pages');
    const runs=pages.flatMap(p=>p.check_runs),total=pages[0].total_count;
    if(pages.some(p=>p.total_count!==total)||runs.length!==total)fail('incomplete or moving check-run pagination');
    observations=[];
    const seenRunIds=new Set();
    for(const c of runs) {
      if(seenRunIds.has(c.id))fail('duplicate check-run identity across pages');
      seenRunIds.add(c.id);
      if(c.head_sha!==head)fail(`head-SHA mismatch: ${c.name||'(unnamed)'}`);
      if(typeof c.name!=='string'||!c.name||!Number.isSafeInteger(c.id)||c.id<=0)fail('malformed check-run identity');
      // Every Actions job uses the SAME immutable workflow creation identity.
      // Job start time can be later in an older workflow, and queued jobs lack
      // a start time. Mixing those clocks makes pairwise ordering nontransitive.
      const runMatch=new RegExp(`^https://github\\.com/${repo}/actions/runs/(\\d+)(?:/|$)`).exec(c.details_url||c.html_url||'');
      let time,runId=0,orderKind='check';
      if(runMatch) {
        runId=Number(runMatch[1]);
        if(!Number.isSafeInteger(runId)||runId<1)fail(`malformed workflow identity: ${c.name}`);
        if(!workflows.has(runId)||refresh&&!fetched.has(runId)) {
          const workflow=json(['api',`repos/${repo}/actions/runs/${runId}`]);
          if(workflow?.head_sha!==head || workflow.id!==undefined&&workflow.id!==runId)fail(`workflow identity/head-SHA mismatch: ${c.name}`);
          const created=Date.parse(workflow.created_at||'');
          if(!Number.isFinite(created))fail(`missing workflow creation identity: ${c.name}`);
          const old=workflows.get(runId);
          if(old&&(old.created!==created||old.workflowId!==workflow.workflow_id||old.event!==workflow.event))fail('workflow identity moved during observation');
          fetched.add(runId);
          workflows.set(runId, {
            created,workflowId:workflow.workflow_id,event:workflow.event,status:workflow.status,conclusion:workflow.conclusion
          });
        }
        time=workflows.get(runId).created;
        orderKind='workflow';
      } else time=Date.parse(c.started_at||c.created_at||'');
      if(!Number.isFinite(time))fail(`missing check-run ordering identity: ${c.name}`);
      const provider=providerKey(c,'check');
      observations.push({
        name:c.name,provider,bucket:(()=> {
          try {
            return bucket(c.status,c.conclusion);
          }
          catch(e) {
            fail(`${c.name}: ${e.message}`);
          }
        })(),link:c.details_url||c.html_url||'',id:c.id,order:[time,runId,c.id],orderKind,kind:'check',conclusion:c.conclusion,actionsApp:c.app?.id===15368&&c.app?.slug==='github-actions'
      });
    }
  };
  // Before the check runs: a run that ends in between is then seen with every check it registered.
  const runsBefore=completeness?readRunList():[];
  readCheckRuns();
  const cancelledRuns=[...workflows].filter(([,w])=>w.conclusion==='cancelled');
  if(cancelledRuns.length) {
    for(const [,w] of cancelledRuns) {
      if(!Number.isSafeInteger(w.workflowId)||w.workflowId<1||typeof w.event!=='string'||!w.event)fail('malformed cancelled workflow identity');
    }
    const listed=readRunList();
    // Snapshot skew: a sibling that completed after the first check-run read
    // may have registered (and failed) its checks since. Re-read the check
    // runs AFTER the run list so a completed sibling's checks are always
    // visible before supersession decides anything.
    readCheckRuns(true);
    const firstRead=new Set(cancelledRuns.map(([r])=>r));
    const nowCancelled=[...workflows].filter(([,w])=>w.conclusion==='cancelled');
    for(const [,w] of nowCancelled) {
      if(!Number.isSafeInteger(w.workflowId)||w.workflowId<1||typeof w.event!=='string'||!w.event)fail('malformed cancelled workflow identity');
    }
    const drop=new Set();
    for(const [runId,w] of nowCancelled) {
      const self= {
        id:runId,created_at:new Date(w.created).toISOString()
      };
      let newest=null;
      for(const sibling of listed) {
        const same=sibling.workflow_id===w.workflowId&&w.event===sibling.event;
        if(sibling.id===runId||!same||!newerRun(sibling,self))continue;
        if(!newest||newerRun(sibling,newest))newest=sibling;
      }
      if(!newest) {
        if(!firstRead.has(runId))fail('workflow state moved during observation');
        continue;
      }
      const sibling=newest;
      const siblingTime=Date.parse(sibling.created_at);
      for(let i=0;i<observations.length;i++) {
        const o=observations[i];
        if(o.kind!=='check'||o.order[1]!==runId)continue;
        if(observations.some(x=>x.kind==='check'&&x.order[1]===sibling.id&&x.name===o.name&&x.provider===o.provider))continue;
        if(sibling.status!=='completed')observations[i]= {
          ...o,bucket:'pending',link:sibling.html_url||o.link,order:[siblingTime,sibling.id,0]
        };
        else drop.add(o);
      }
    }
    if(drop.size)observations.splice(0,observations.length,...observations.filter(o=>!drop.has(o)));
  }
  const statusPages=json(['api','--paginate','--slurp',`repos/${repo}/commits/${head}/statuses?per_page=100`]);
  if(!Array.isArray(statusPages)||!statusPages.length||statusPages.some(p=>!Array.isArray(p)))fail('malformed status pages');
  const seenStatusIds=new Set();
  for(const c of statusPages.flat()) {
    if(seenStatusIds.has(c.id))fail('duplicate legacy status identity across pages');
    seenStatusIds.add(c.id);
    if(c.sha!==undefined&&c.sha!==head)fail(`head-SHA mismatch: ${c.context}`);
    const time=Date.parse(c.created_at||'');
    if(!c.context||!Number.isSafeInteger(c.id)||c.id<1||!Number.isFinite(time)||!['success','failure','error','pending'].includes(c.state))fail('malformed legacy status identity');
    observations.push({
      name:c.context,provider:providerKey(c,'status'),bucket: {
        success:'pass',failure:'fail',error:'fail',pending:'pending'
      }
      [c.state],link:c.target_url||'',id:c.id,order:[time,0,c.id],orderKind:'status',kind:'status'
    });
  }
  const latest=new Map();
  for(const c of observations) {
    const key=`${c.name}\0${c.provider}`;
    const old=latest.get(key);
    if(old&&old.kind!==c.kind)fail(`ambiguous check and status context: ${c.name}`);
    if(old&&c.id===old.id&&JSON.stringify(c)!==JSON.stringify(old))fail(`ambiguous duplicate check identity: ${c.name}`);
    if(old&&old.orderKind!==c.orderKind)fail(`ambiguous ordering identities: ${c.name}`);
    if(!old||newer(c,old))latest.set(key,c);
  }
  const byName=new Map();
  for(const c of latest.values()) {
    const group=byName.get(c.name)||[];
    group.push(c);
    byName.set(c.name,group);
  }
  const selected=[];
  const wanted=names?names:new Set(byName.keys());
  for(const name of wanted) {
    const group=byName.get(name)||[];
    if(!group.length)fail(`required context missing from current head: ${name}`);
    const providers=new Set(group.map(c=>c.provider));
    if(providers.size>1)fail(`ambiguous check name across apps: ${name}`);
    selected.push(group[0]);
  }
  const incomplete=[],unreadable=[];
  if(completeness&&!selected.some(c=>['pending','fail','cancel'].includes(c.bucket))) {
    const twins=(a,b)=>a.workflow_id===b.workflow_id&&a.event===b.event;
    const ofRun=(c,id)=>c.orderKind==='workflow'&&c.order[1]===id;
    // Not ended yet, or ended badly without a check that says so and without a newer run to say it instead.
    const unreported=runsBefore.filter(w=>w.status!=='completed'
      ||!REPORTED.includes(w.conclusion)&&!runsBefore.some(x=>twins(x,w)&&newerRun(x,w))
      &&!observations.some(c=>ofRun(c,w.id)&&['fail','cancel'].includes(c.bucket)));
    // Required only: such a run matters when it repeats the workflow a required check came from.
    const repeats=w=>runsBefore.some(x=>twins(x,w)&&newerRun(w,x)&&selected.some(c=>ofRun(c,x.id)));
    for(const w of unreported)if(!required||repeats(w))incomplete.push(`${w.name||'workflow'} run ${w.id} (${w.status==='completed'?w.conclusion:w.status})`);
    const branch=encodeURIComponent(before.baseRefName||fail('missing base branch'));
    const contexts=[];
    for(const [source,args,parse] of [
      ['classic protection',['api',`repos/${repo}/branches/${branch}`],classicContexts],
      ['rulesets',['api','--paginate','--slurp',`repos/${repo}/rules/branches/${branch}?per_page=100`],rulesetContexts]
    ]) {
      const r=invoke(args),denied=r.status!==0&&!/rate limit/i.test(r.stderr||'')&&/\(HTTP 40[34]\)/.exec(r.stderr||'');
      if(denied) {
        unreadable.push(`${source} ${denied[0]}`);
        continue;
      }
      if(r.error||r.status!==0)fail(`transport ${args.join(' ')}: ${r.error?.message||r.stderr||`exit ${r.status}`}`);
      let data;
      try {
        data=JSON.parse(r.stdout);
      }
      catch {
        fail(`invalid JSON: ${args.join(' ')}`);
      }
      const shape=why=>fail(`malformed ${source}: ${why}`);
      if(parse===rulesetContexts) {
        if(!Array.isArray(data)||data.some(p=>!Array.isArray(p)))shape('rules answer is not an array');
        data=data.flat();
      }
      const found=parse(data,shape);
      if(found===null)unreadable.push(`${source} (no protection object)`);
      else contexts.push(...found);
    }
    const seen=new Set(selected.map(c=>c.name));
    incomplete.push(...contexts.filter((n,i)=>!seen.has(n)&&contexts.indexOf(n)===i).map(n=>`required check "${n}"`));
  }
  // Optional diagnostics must never change settlement or hide the ordinary
  // failure when GitHub cannot supply complete, corroborating evidence. Each
  // paginated query is one bounded process, with no retries. Share a 10-second
  // enrichment budget across all checks and pages so terminal failure remains
  // prompt even for large failed matrices. Keep reads inside the head bracket.
  const billingSentence='The job was not started because recent account payments have failed or your spending limit needs to be increased.';
  const diagnosticDeadline=Date.now()+10000;
  const optionalJson=args=>{
    const remaining=diagnosticDeadline-Date.now();
    if(remaining<=0)throw Error('optional diagnostic deadline');
    const r=invoke(args,{timeout:Math.min(10000,remaining)});
    if(r.error||r.status!==0)throw Error('optional diagnostic unavailable');
    return JSON.parse(r.stdout);
  };
  const blocked=new Set();
  if(diagnoseFailures&&!selected.some(c=>c.bucket==='pending')) {
    for(const c of selected) {
      if(c.kind!=='check'||c.bucket!=='fail'||!c.actionsApp)continue;
      try {
        const pages=optionalJson(['api','--paginate','--slurp',`repos/${repo}/check-runs/${c.id}/annotations?per_page=100`]);
        if(!Array.isArray(pages)||!pages.length||pages.some(p=>!Array.isArray(p)||p.some(a=>!a||typeof a.message!=='string')))continue;
        if(!pages.flat().some(a=>a.message.includes(billingSentence)))continue;
        // GitHub Actions uses the check-run ID as the workflow job ID. Do not
        // trust that relation alone: the job must bind back to this exact check
        // and head and explicitly report that it has no steps.
        const job=optionalJson(['api',`repos/${repo}/actions/jobs/${c.id}`]);
        if(job?.id===c.id&&job.status==='completed'
          &&(job.conclusion===c.conclusion||c.conclusion==='startup_failure'&&job.conclusion==='failure')
          &&job.head_sha===head
          &&job.check_run_url===`https://api.github.com/repos/${repo}/check-runs/${c.id}`
          &&Array.isArray(job.steps)&&job.steps.length===0)blocked.add(c.id);
      } catch {
        // Best-effort enrichment: retain the existing named failure.
      }
    }
  }
  const after=json(view);
  if(after?.headRefOid!==head||after?.url!==before.url||after?.number!==before.number)fail('PR head changed during observation');
  const checks=selected.map(({
    name,bucket,link,id,provider,kind
  })=>({
    name,bucket,link,id,head,provider,...(kind==='check'&&blocked.has(id)?{diagnostic:'pre-execution-billing-block'}:{})
  }));
  return {
    head,checks,...(completeness?{
      incomplete,unreadable,prRun:runsBefore.some(w=>w.event.startsWith('pull_request'))
    }:{})
  };
}

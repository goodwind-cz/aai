import { execFile } from 'node:child_process';
import { join } from 'node:path';
import { githubRepoSlug, PR_FIELDS, resolvePlatform } from './platform-adapter.mjs';
import { extractHost } from '../pr-platform.mjs';

const SHA = /^[a-f0-9]{40}$/i;
const PR_STATUS_FIELDS = `${PR_FIELDS},reviewDecision`;
const RUN_FIELDS = 'name,workflowName,status,conclusion,url,headSha,headBranch,event';
const FAILED = new Set(['failure', 'error', 'cancelled', 'timed_out', 'action_required', 'startup_failure', 'stale']);
const inFlightMerges = new Set();
const awaitingMerge = new Map();

function execute(cwd, command, args, { timeout = 30_000, operator = false, repo } = {}) {
  const env = { ...process.env, GH_PROMPT_DISABLED: '1' };
  if (repo) env.GH_REPO = repo;
  if (operator) env.AAI_OPERATOR_MERGE = '1';
  else delete env.AAI_OPERATOR_MERGE;
  return new Promise(resolve => {
    execFile(command, args, { cwd, env, timeout, maxBuffer: 8 * 1024 * 1024, windowsHide: true },
      (error, stdout, stderr) => resolve({ status: error ? error.code : 0, stdout, stderr }));
  });
}

function readJson(result, label) {
  if (result.status !== 0) throw new Error(`${label}: příkaz skončil stavem ${result.status ?? 'neznámý'}.`);
  try { return JSON.parse(result.stdout); }
  catch { throw new Error(`${label}: odpověď nemá očekávaný formát.`); }
}

function webUrl(value) {
  try {
    const url = new URL(value);
    if (['https:', 'http:'].includes(url.protocol) && !url.username && !url.password) return url;
  } catch { /* Missing or invalid link. */ }
  return null;
}

function projectLink(value, target, number) {
  const url = webUrl(value);
  if (!url || url.hostname.toLowerCase() !== target.host) return null;
  const expected = `/${target.slug}${number ? `/pull/${number}` : ''}`;
  if (url.pathname.toLowerCase().replace(/\/$/, '') !== expected) return null;
  return url.href;
}

async function targetFor(root, request, run) {
  const { number, url } = request;
  if (!Number.isSafeInteger(number) || number < 1) throw new Error('Zadej platné číslo pull requestu.');
  const origin = await run(root, 'git', ['remote', 'get-url', 'origin']);
  if (origin.status !== 0) throw new Error('Projekt nemá dostupný vzdálený repozitář origin.');
  const remoteUrl = origin.stdout.trim();
  const effective = resolvePlatform({ repoRoot: root, remoteUrl });
  if (effective.mismatch) throw new Error('Nastavená platforma PR neodpovídá vzdálenému repozitáři origin.');
  if (effective.platform !== 'github') throw new Error('Tento panel ovládá PR na GitHubu, kde lze merge podmínit přesným commitem.');
  const slug = githubRepoSlug(remoteUrl);
  const host = extractHost(remoteUrl);
  if (!host || !/^[a-z0-9.-]+$/.test(host) ||
      !/^[a-z0-9_][a-z0-9_.-]*\/[a-z0-9_.-]+$/i.test(slug ?? '') ||
      /(?:^|\/)\.{1,2}(?:$|\/)/.test(slug)) {
    throw new Error('Z origin nelze jednoznačně určit GitHub repozitář.');
  }
  const target = { host, slug, repo: `${host}/${slug}`, number };
  if (url && !projectLink(url, target, number)) throw new Error('Odkaz na PR nepatří tomuto projektu.');
  return target;
}

async function readPr(root, target, run) {
  const result = await run(root, 'gh', ['pr', 'view', String(target.number), '--repo', target.repo, '--json', PR_STATUS_FIELDS]);
  const pr = readJson(result, 'Nelze přečíst stav PR');
  if (pr?.number !== target.number || !projectLink(pr.url, target, target.number) ||
      !['OPEN', 'MERGED', 'CLOSED'].includes(pr.state)) {
    throw new Error('Platforma nepotvrdila identitu nebo stav požadovaného PR.');
  }
  return pr;
}

function checkStatus(runs) {
  if (runs.some(run => FAILED.has(run.conclusion))) return 'failed';
  if (runs.some(run => ['queued', 'in_progress', 'requested', 'waiting', 'pending', 'expected'].includes(run.status))) return 'pending';
  if (runs.some(run => run.conclusion === 'success') &&
      runs.every(run => run.status === 'completed' && ['success', 'neutral', 'skipped'].includes(run.conclusion))) return 'passed';
  return 'unknown';
}

function prChecks(rollup) {
  const runs = (Array.isArray(rollup) ? rollup : []).filter(check => check && typeof check === 'object').map(check => {
    const state = String(check.state ?? '').toLowerCase();
    const conclusion = String(check.conclusion || state).toLowerCase();
    const status = String(check.status || (state === 'success' || FAILED.has(state) ? 'completed' : state)).toLowerCase();
    return { name: check.name || check.context || 'Kontrola', status, conclusion, url: webUrl(check.detailsUrl ?? check.targetUrl)?.href ?? null };
  });
  return { status: checkStatus(runs), runs };
}

async function postMergeCi(root, target, pr, run) {
  const commit = pr.mergeCommit?.oid;
  const base = pr.baseRefName;
  if (!SHA.test(commit ?? '') || typeof base !== 'string' || !base) return null;
  try {
    const result = await run(root, 'gh', ['run', 'list', '--repo', target.repo, '--commit', commit, '--branch', base,
      '--event', 'push', '--limit', '100', '--json', RUN_FIELDS]);
    const evidence = readJson(result, 'Nelze přečíst CI po merge');
    if (!Array.isArray(evidence)) throw new Error('Chybí seznam běhů.');
    const runs = evidence.filter(row => row?.headSha === commit && row.headBranch === base && row.event === 'push').map(row => ({
      name: row.workflowName || row.name || 'Workflow',
      status: row.status || 'unknown',
      conclusion: row.conclusion || '',
      url: webUrl(row.url)?.href ?? null,
    }));
    return { commit, base, status: runs.length ? checkStatus(runs) : 'pending', runs,
      ...(!runs.length ? { reason: 'GitHub pro tento commit zatím nevrátil žádný běh po pushi.' } : {}) };
  } catch {
    return { commit, base, status: 'unknown', runs: [], reason: 'CI pro commit po merge se nepodařilo načíst.' };
  }
}

// spec-flow-metrics-chat-stalls-live-merge D4: after a confirmed merge, record the
// PR's CI (ci-metrics.mjs record) without making the merge wait for it. A failure is one
// WARNING line on stderr and never reaches the merge result.
export function recordMergedPrCi(root, target, pr, run) {
  const number = target.number;
  const warn = reason => process.stderr.write(
    `aai-live: WARNING ci-metrics record for PR #${number} did not complete (${String(reason).replace(/\s+/g, ' ').slice(0, 200)})\n`);
  return Promise.resolve().then(() => {
    const branch = typeof pr?.headRefName === 'string' ? pr.headRefName : '';
    const ref = branch.replace(/^[A-Za-z]+\//, '');
    if (!ref) throw new Error('no head branch');
    const args = [join(root, '.aai', 'scripts', 'ci-metrics.mjs'), 'record', '--pr', String(number), '--ref', ref, '--repo', target.slug];
    return run(root, process.execPath, args, { timeout: 300_000, repo: target.repo });
  }).then(result => {
    if (result?.status !== 0) return warn(`exit ${result?.status ?? 'unknown'}`);
    // Degrade-with-NOTE: a record written with unknown values says why on the server's stderr.
    const note = String(result.stderr ?? '').split(/\r?\n/).find(line => line.startsWith('ci-metrics: NOTE '));
    if (note) process.stderr.write(`aai-live: NOTE ci-metrics record for PR #${number} degraded (${note.slice('ci-metrics: NOTE '.length).replace(/\s+/g, ' ').slice(0, 200)})\n`);
  }, error => warn(error?.message ?? 'failed to start'));
}

function mayRetry(preflight) {
  return [3, 4].includes(preflight.status) && preflight.stdout.split('\n').some(line => {
    if (!line.startsWith('OUTCOME ')) return false;
    try { return JSON.parse(line.slice(8)).state === 'retry'; }
    catch { return false; }
  });
}

function refusal(preflight) {
  const line = `${preflight.stdout}\n${preflight.stderr}`.split(/\r?\n/).find(text => /^(REFUSE|STOPPED|platform:)/.test(text));
  return line?.replace(/[\x00-\x1f\x7f]/g, ' ').slice(0, 1000) || `AAI nepotvrdilo merge (stav ${preflight.status ?? 'neznámý'}).`;
}

function mergeKey(target) { return `${target.repo}#${target.number}`; }

function exactHead(value) {
  return typeof value === 'string' && SHA.test(value) ? value.toLowerCase() : null;
}

// Forgets a pending merge once its outcome is known. Whoever forgets the merge this panel asked for
// also starts its CI record, so a merge confirmed late is recorded once.
function queuedFor(root, target, pr, run) {
  const key = mergeKey(target);
  const pending = awaitingMerge.get(key);
  if (!pending) return false;
  if (pr.state !== 'OPEN' || pending !== exactHead(pr.headRefOid)) {
    const landed = pr.state === 'MERGED' && pending === exactHead(pr.headRefOid);
    awaitingMerge.delete(key);
    if (landed) recordMergedPrCi(root, target, pr, run);
    return false;
  }
  return true;
}

async function projection(root, target, pr, run) {
  const pending = queuedFor(root, target, pr, run);
  return {
    number: pr.number,
    head: exactHead(pr.headRefOid),
    headRef: typeof pr.headRefName === 'string' ? pr.headRefName : null,
    url: projectLink(pr.url, target, pr.number),
    state: pr.state,
    isDraft: Boolean(pr.isDraft),
    review: pr.reviewDecision || null,
    checks: prChecks(pr.statusCheckRollup),
    mergeCommit: pr.state === 'MERGED' && SHA.test(pr.mergeCommit?.oid ?? '') ? pr.mergeCommit.oid : null,
    postMergeCi: pr.state === 'MERGED' ? await postMergeCi(root, target, pr, run) : null,
    ...(pending ? { mergePending: true } : {}),
  };
}

export async function readProjectPr(root, request, { run = execute } = {}) {
  const target = await targetFor(root, request, run);
  return projection(root, target, await readPr(root, target, run), run);
}

export async function mergeProjectPr(root, request, { run = execute } = {}) {
  const wanted = exactHead(request.head);
  if (!wanted) throw new Error('Potvrď přesný commit zobrazený u PR.');
  const target = await targetFor(root, request, run);
  const key = mergeKey(target);
  if (inFlightMerges.has(key)) throw new Error('Pro tento PR už probíhá ověření merge.');
  inFlightMerges.add(key);
  try {
    let pr = await readPr(root, target, run);
    if (exactHead(pr.headRefOid) !== wanted) throw new Error('Commit PR se změnil. Znovu načti stav a potvrď nový commit.');
    if (queuedFor(root, target, pr, run)) throw new Error('GitHub původní merge ještě nepotvrdil. Znovu načti stav PR.');
    if (pr.state === 'MERGED' && SHA.test(pr.mergeCommit?.oid ?? '')) return projection(root, target, pr, run);
    if (pr.state !== 'OPEN' || pr.isDraft) throw new Error('Merge lze potvrdit pouze u otevřeného PR, který je připravený k recenzi.');

    // The existing preflight and its emitted command both use gh's default repo.
    // Prove it matches the explicit read target before running either command.
    const defaultRepo = readJson(await run(root, 'gh', ['repo', 'view', '--json', 'url']), 'Nelze ověřit cílový repozitář');
    if (!projectLink(defaultRepo?.url, target)) throw new Error('Výchozí repozitář gh se liší od origin projektu.');
    const { number } = target;
    const direction = `V lokálním panelu potvrzen merge PR #${number}, commit ${wanted}.`;
    const preflightArgs = [join(root, '.aai', 'scripts', 'merge-cleanup.mjs'), 'preflight',
      '--pr', String(number), '--expect-head', wanted, '--directed-by', 'human', '--direction', direction,
      '--origin', root, '--json'];
    const deadline = Date.now() + 60_000;
    let preflight;
    for (let attempt = 0; attempt < 3; attempt++) {
      preflight = await run(root, process.execPath, preflightArgs, {
        timeout: Math.max(1, deadline - Date.now()), repo: target.repo,
      });
      if (!mayRetry(preflight) || Date.now() >= deadline) break;
    }
    if (preflight.status === 0) {
      pr = await readPr(root, target, run);
      if (pr.state === 'MERGED' && exactHead(pr.headRefOid) === wanted && SHA.test(pr.mergeCommit?.oid ?? '')) {
        recordMergedPrCi(root, target, pr, run);
        return projection(root, target, pr, run);
      }
      throw new Error('AAI už merge nevydalo. Načti znovu stav PR a jeho commit.');
    }
    if (preflight.status !== 10) throw new Error(refusal(preflight));
    let approval;
    try { approval = JSON.parse(preflight.stdout); }
    catch { throw new Error('AAI nevrátilo ověřitelné potvrzení merge.'); }
    const args = ['pr', 'merge', String(number), '--squash', '--match-head-commit', wanted];
    if (!approval?.ready || approval.pr !== number || exactHead(approval.head) !== wanted ||
        approval.command !== `AAI_OPERATOR_MERGE=1 gh ${args.join(' ')}`) {
      throw new Error('Potvrzený příkaz AAI neodpovídá tomuto PR a commitu.');
    }

    // A read timeout or queued completion cannot authorize a second write.
    awaitingMerge.set(key, wanted);
    const submitted = await run(root, 'gh', args, { operator: true, repo: target.repo });
    try { pr = await readPr(root, target, run); }
    catch { throw new Error('Pokyn k merge byl odeslán, ale GitHub zatím nepotvrdil jeho výsledek. Načti stav PR.'); }
    if (exactHead(pr.headRefOid) !== wanted) {
      awaitingMerge.delete(key);
      throw new Error('GitHub po odeslání hlásí jiný commit PR. Merge původního commitu nelze potvrdit.');
    }
    if (pr.state === 'MERGED' && SHA.test(pr.mergeCommit?.oid ?? '')) {
      if (awaitingMerge.delete(key)) recordMergedPrCi(root, target, pr, run);
      const result = await projection(root, target, pr, run);
      const cleanupBlockers = (approval.cleanup_blockers ?? []).filter(item => typeof item?.reason === 'string');
      return cleanupBlockers.length ? { ...result, cleanupBlockers } : result;
    }
    if (pr.state === 'OPEN' && submitted.status === 0) return projection(root, target, pr, run);
    if (pr.state !== 'OPEN' || Number.isInteger(submitted.status)) awaitingMerge.delete(key);
    if (submitted.status !== 0) {
      throw new Error(`GitHub nepotvrdil merge (stav ${submitted.status ?? 'neznámý'}). Načti znovu stav PR.`);
    }
    throw new Error('GitHub nevrátil ověřitelný commit po merge. Načti znovu stav PR.');
  } finally { inFlightMerges.delete(key); }
}

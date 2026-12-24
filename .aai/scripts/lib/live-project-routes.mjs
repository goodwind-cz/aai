import { appendFileSync, lstatSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { answerDashboardIntake, dashboardIntakeCards } from './csv-broker.mjs';
import { sanitizeBody } from '../hitl-channel.mjs';
import { recordFlowEvent } from './flow-metrics.mjs';
import { assignDraft, cancelDraft, ENDED_RUN_STATES, pauseDraft, prepareProjectDraft, projectAgents, projectRuns, projectRunSpec, readProgress, readProjectRuns, resumeDraft, setServingPort, startDraft } from './live-project-runs.mjs';
import { createProjectDraft, discoverProjectWorktrees, projectInventory, projectTaskDetail, projectTaskEvidence } from './live-project-inventory.mjs';
import { mergeProjectPr, readProjectPr } from './live-project-platform.mjs';
import { discoverProjectUpdate } from './live-project-update.mjs';
import { specPreview } from './live-spec-preview.mjs';
import { canSubmitIntake, readProjectSubmissions, submitProjectIntake } from './live-project-submit.mjs';
import { projectSkillHelp, projectSkills, skillHistoryPageSize, skillReceipts, startProjectSkill, startProjectUpdate } from './live-project-skills.mjs';

function permitted(req, port, capability) {
  const { host = '', origin, 'sec-fetch-site': site, 'x-aai-live-token': token } = req.headers;
  return /^(127\.0\.0\.1|localhost|\[::1\]):\d+$/i.test(host) && host.endsWith(`:${port}`) &&
    (!site || site === 'same-origin' || site === 'none') &&
    (!origin || origin === `http://${host}`) && (req.method !== 'POST' || origin === `http://${host}`) && token === capability;
}

async function readJson(req, limit) {
  if (req.headers['content-type'] !== 'application/json') throw new Error('Očekávám JSON.');
  const chunks = [];
  let bytes = 0;
  for await (const chunk of req) {
    bytes += chunk.length;
    if (bytes > limit) throw new Error('Požadavek je příliš dlouhý.');
    chunks.push(chunk);
  }
  const value = JSON.parse(Buffer.concat(chunks).toString('utf8'));
  if (!value || Array.isArray(value) || typeof value !== 'object') throw new Error('Požadavek musí být objekt.');
  return value;
}

function projectAnswer(root, waiting) {
  for (const dir of ['docs', 'docs/ai']) {
    if (!lstatSync(join(root, dir)).isDirectory()) throw new Error('Adresář odpovědí není součástí tohoto checkoutu.');
  }
  const file = join(root, 'docs/ai/hitl-answers.jsonl');
  let previous = [];
  try {
    if (!lstatSync(file).isFile()) throw new Error('Evidence odpovědí musí být místní soubor.');
    previous = readFileSync(file, 'utf8').split('\n').flatMap(line => {
      try { return [JSON.parse(line)]; } catch { return []; }
    });
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
  const records = previous.filter(record => record?.token === waiting.token && record.ref === waiting.ref);
  const resolved = new Set(records.filter(record => record.resolved).map(record => record.resolves_ts));
  return { file, first: records.find(record => typeof record.answer === 'string' && !resolved.has(record.ts)) };
}

// A HITL decision's buttons: the options STATE carries (human_input.options, or
// the legacy AAI_OPTIONS question suffix — both read by lib/live-waiting.mjs),
// else the legacy run-row choices a ship agent reported before the list existed.
const decisionChoices = (waiting, run) => waiting.options?.length ? waiting.options : (run?.decision ?? []);

// `wrote` is false when an earlier answer to the same question was already on file.
function appendProjectAnswer(root, waiting, answer) {
  const { file, first } = projectAnswer(root, waiting);
  if (first) return { record: first, wrote: false };
  const record = { v: 1, ts: new Date().toISOString(), token: waiting.token, ref: waiting.ref, answer, source: 'local-dashboard' };
  appendFileSync(file, `${JSON.stringify(record)}\n`, { mode: 0o600 });
  return { record, wrote: true };
}

export function projectRoutes({ root, port, capability, children, getWaiting }) {
  setServingPort(port);
  const remotePrs = new Map();
  const mergeInProgress = new Set();
  const keyOf = (worktree, ref) => JSON.stringify([worktree, ref]);
  function worktree(id) {
    if (id === undefined) return { root, id: discoverProjectWorktrees(root).find(item => item.root === root)?.id };
    const target = discoverProjectWorktrees(root).find(item => item.id === id);
    if (!target) throw new Error('Pracovní kopie není součástí tohoto projektu.');
    return target;
  }
  // Questions parked by runs in their own clones, from the run row: the clone itself is untrusted.
  const cloneDecisions = checkout => readProjectRuns(checkout).filter(run => run.clone && run.state === 'waiting' && run.parked).map(run => ({
    token: run.parked.token, ref: run.ref, prompt: run.parked.question, citations: [], agent: run.agent, session: run.session,
    choices: run.parked.options, choice: null, applied: false }));
  const decisionsFor = checkout => [...cloneDecisions(checkout), ...checkoutDecisions(checkout)];
  function checkoutDecisions(checkout) {
    const decisions = dashboardIntakeCards(checkout);
    const waiting = getWaiting(checkout);
    if (!waiting?.token || !waiting.ref || !waiting.question || decisions.some(decision => decision.ref === waiting.ref && !decision.applied)) return decisions;
    const run = readProjectRuns(checkout).find(item => item.ref === waiting.ref);
    if (ENDED_RUN_STATES.includes(run?.state)) return decisions;
    let saved;
    try { saved = projectAnswer(checkout, waiting).first; }
    catch (error) { process.stderr.write(`aai-live: ${error.message}\n`); }
    if (saved && ['waiting', 'interrupted'].includes(run?.state)) resumeAccepted(checkout, run.ref);
    return [...decisions, { token: waiting.token, ref: waiting.ref, prompt: waiting.question, citations: [],
      agent: run?.agent, session: run?.session, choices: decisionChoices(waiting, run), choice: saved?.answer ?? null, applied: false }];
  }
  function board() {
    const model = projectInventory(root, { readRuns: readProjectRuns, readDecisions: decisionsFor,
      readSubmissions: checkout => readProjectSubmissions(checkout, children) });
    for (const task of model.tasks) {
      if (canSubmitIntake(task)) task.canSubmit = true;
      const pr = remotePrs.get(keyOf(task.worktree, task.ref));
      if (pr && pr.number === task.pr?.number) {
        task.pr = pr;
        if (!task.documentStatus && pr?.state === 'MERGED') task.status = 'done';
        else if (!task.documentStatus && pr?.state === 'OPEN' && task.status === 'done') task.status = 'pull-request';
      }
    }
    return { ...model, agents: projectAgents(), drafts: projectRuns(root).drafts };
  }
  function resumeAccepted(checkout, ref) {
    try {
      const waiting = getWaiting(checkout);
      if (!waiting?.token || waiting.ref !== ref) return;
      const run = readProjectRuns(checkout).find(item => item.ref === ref);
      if (!run?.session || !['waiting', 'interrupted'].includes(run.state)) return;
      const { first } = projectAnswer(checkout, waiting);
      if (first?.ts) resumeDraft(checkout, ref, children, { answerId: `${waiting.token}/${first.ts}`, onPark: resumeAccepted });
    } catch (error) { process.stderr.write(`aai-live: ${error.message}\n`); }
  }
  // `choice` is an option id from a button; `text` is what the operator typed
  // and is recorded as typed, even when it equals an option id.
  async function answer(checkout, token, choice, typedText) {
    const typed = typeof typedText === 'string';
    const value = typed ? typedText : choice;
    if (typeof value !== 'string') throw new Error('Zadej odpověď.');
    if (/^[a-f0-9]{64}$/.test(token)) return answerDashboardIntake(checkout, token, value);
    if (token.startsWith('RUN-')) {
      const run = readProjectRuns(checkout).find(item => item.clone && item.state === 'waiting' && item.parked?.token === token);
      if (!run) return null;
      const label = typed ? undefined : run.parked.options.find(item => item.id === value)?.label;
      const reply = sanitizeBody(label ?? value);
      if (!reply) throw new Error('Zadej odpověď.');
      if (!resumeDraft(checkout, run.ref, children, { answer: reply })) return null;
      recordFlowEvent(checkout, 'hitl_answered', run.ref, { source: 'aai-live' });
      return { recorded: { token, ref: run.ref, answer: reply } };
    }
    const waiting = getWaiting(checkout);
    if (!waiting?.ref || waiting.token !== token) return null;
    if (ENDED_RUN_STATES.includes(readProjectRuns(checkout).find(item => item.ref === waiting.ref)?.state)) return null;
    const saved = projectAnswer(checkout, waiting).first;
    if (saved) {
      resumeAccepted(checkout, waiting.ref);
      return { recorded: saved };
    }
    const run = readProjectRuns(checkout).find(item => item.ref === waiting.ref);
    // An option id records that option's label; anything else is the operator's
    // own answer — the free-text box stays next to the options.
    const option = typed ? undefined : decisionChoices(waiting, run).find(item => item.id === value);
    const text = sanitizeBody(option?.label ?? value);
    if (!text) throw new Error('Zadej odpověď.');
    const { record, wrote } = appendProjectAnswer(checkout, waiting, text);
    // spec-flow-metrics-waits-stalls-ci D2: the owner's own answer moment.
    if (wrote) {
      recordFlowEvent(checkout, 'hitl_answered', waiting.ref, { source: 'aai-live' });
    }
    resumeAccepted(checkout, waiting.ref);
    return { recorded: record };
  }
  async function pullRequest(target, route, data) {
    const task = board().tasks.find(item => item.worktree === target.id && item.ref === data.ref);
    if (!task?.pr?.number || (data.number !== undefined && task.pr.number !== data.number)) {
      throw new Error('Tento PR není doložený u vybrané úlohy.');
    }
    const key = keyOf(target.id, task.ref);
    const wanted = { number: task.pr.number, url: task.pr.url };
    let value;
    if (route === 'status') value = await readProjectPr(target.root, wanted);
    else {
      const displayed = remotePrs.get(key);
      if (!displayed?.head || data.head !== displayed.head) throw new Error('Načti aktuální stav a potvrď přesný commit PR.');
      if (mergeInProgress.has(key)) throw new Error('Začlenění už probíhá.');
      mergeInProgress.add(key);
      try { value = await mergeProjectPr(target.root, { ...wanted, head: data.head }); }
      finally { mergeInProgress.delete(key); }
    }
    remotePrs.set(key, value);
    return { pr: value };
  }

  return async (req, res, route) => {
    const send = (status, data) => {
      res.writeHead(status, { 'content-type': 'application/json', 'cache-control': 'no-store' });
      res.end(JSON.stringify(data));
    };
    if (!permitted(req, port, capability)) return send(403, { error: 'Přístup je povolen jen z místního panelu.' });
    try {
      if (req.method === 'GET') {
        if (route === '/project') return send(200, board());
        const update = /^\/project\/skills\/([a-f0-9]{16})\/update$/.exec(route);
        if (update) return send(200, await discoverProjectUpdate(worktree(update[1]).root));
        const skill = /^\/project\/skills\/([a-f0-9]{16})\/(aai-[a-z0-9-]+)$/.exec(route);
        if (skill) {
          const help = projectSkillHelp(worktree(skill[1]).root, skill[2]);
          return help ? send(200, help) : send(404, { error: 'Skill is unavailable in this checkout.' });
        }
        const skills = /^\/project\/skills\/([a-f0-9]{16})$/.exec(route);
        if (skills) {
          const { root: target } = worktree(skills[1]);
          const page = new URLSearchParams(req.url?.split('?')[1]).get('page') ?? '0';
          if (!/^\d{1,7}$/.test(page)) return send(400, { error: 'Invalid skill history page.' });
          const runs = skillReceipts(target, Number(page));
          return send(200, { skills: projectSkills(target), runs: runs.slice(0, skillHistoryPageSize),
            page: Number(page), hasOlderRuns: runs.length > skillHistoryPageSize });
        }
        const detail = /^\/project\/task\/([a-f0-9]{16})\/([a-z0-9-]+)$/i.exec(route);
        if (detail) return send(200, projectTaskDetail(worktree(detail[1]).root, detail[2]));
        const evidence = /^\/project\/evidence\/([a-f0-9]{16})\/([a-z0-9-]+)\/(validation|review)\/(\d{1,4})$/i.exec(route);
        if (evidence) return send(200, projectTaskEvidence(worktree(evidence[1]).root, evidence[2], evidence[3], Number(evidence[4])));
        const progress = /^\/project\/progress\/([a-f0-9]{16})\/([a-z0-9-]+)$/i.exec(route);
        if (progress) return send(200, { rows: readProgress(worktree(progress[1]).root, progress[2]) });
        const spec = /^\/project\/spec\/([a-z0-9-]+)$/.exec(route);
        if (spec) {
          const value = projectRunSpec(root, spec[1]);
          return send(200, { ...value, html: specPreview(value.text) });
        }
        return send(404, { error: 'Neznámý přehled.' });
      }
      if (req.method !== 'POST') return send(405, { error: 'Nepodporovaná akce.' });
      const data = await readJson(req, route === '/project/create' ? 32_000 : 6_000);
      const target = worktree(data.worktree);
      if (route === '/project/skills/start') {
        const allowed = data.skill === 'aai-update' ? ['worktree', 'skill', 'token'] : ['worktree', 'skill'];
        if (Object.keys(data).some(key => !allowed.includes(key))) return send(400, { error: 'Unexpected skill input.' });
        const run = data.skill === 'aai-update' ? await startProjectUpdate(target.root, data.token) : startProjectSkill(target.root, data.skill);
        return run ? send(202, run) : send(409, { error: 'Skill is unavailable in this checkout.' });
      }
      if (route === '/project/create') {
        const draft = await prepareProjectDraft(target.root, data.title, data.description, children);
        return send(201, createProjectDraft(target.root, draft.title, draft.description));
      }
      const decision = /^\/project\/decisions\/([a-f0-9]{64}|HITL-\d+|RUN-[a-f0-9-]{36})$/.exec(route);
      if (decision) {
        const result = await answer(target.root, decision[1], data.choice, data.text);
        return result ? send(200, result) : send(409, { error: 'Tato otázka už není dostupná.' });
      }
      if (typeof data.ref !== 'string') return send(400, { error: 'Vyber úlohu.' });
      if (route === '/project/submit-intake') {
        const task = typeof data.worktree === 'string' && Object.keys(data).every(key => ['worktree', 'ref'].includes(key)) &&
          board().tasks.find(item => item.worktree === target.id && item.ref === data.ref);
        return task && submitProjectIntake(target.root, task, children) ? send(202, { accepted: true }) :
          send(409, { error: 'Odeslat lze jen lokální draft z vybraného checkoutu.' });
      }
      const pr = /^\/project\/pr\/(status|merge)$/.exec(route);
      if (pr) return send(200, await pullRequest(target, pr[1], data));
      let accepted;
      if (route === '/project/assign') accepted = assignDraft(target.root, data.ref, data.agent);
      else if (route === '/project/start') accepted = startDraft(target.root, data.ref, children, data.mode, resumeAccepted);
      else if (route === '/project/cancel') {
        if (Object.keys(data).sort().join() !== 'reason,ref,worktree' || !['cancel', 'handover'].includes(data.reason)) {
          return send(400, { error: 'Neplatná žádost o ukončení běhu.' });
        }
        accepted = cancelDraft(target.root, data.ref, data.reason);
      } else if (route === '/project/pause') accepted = pauseDraft(target.root, data.ref);
      else if (route === '/project/resume') accepted = resumeDraft(target.root, data.ref, children, { onPark: resumeAccepted });
      else return send(404, { error: 'Neznámá akce.' });
      return accepted ? send(202, { accepted }) : send(409, { error: 'Stav úlohy už tuto akci neumožňuje.' });
    } catch (error) {
      send(error.status === 409 ? 409 : 400, { error: error.message });
    }
  };
}

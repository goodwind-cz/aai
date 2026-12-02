#!/usr/bin/env node
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { copyFile, mkdir, mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { request } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { runMain } from './lib/cli-pipe-guard.mjs';

const layer = new URL('../', import.meta.url);
const script = name => fileURLToPath(new URL(`scripts/${name}`, layer));
const intake = join('docs', 'issues', 'CHANGE-DRAFT-contact-form.md');
const spec = join('docs', 'specs', 'SPEC-DRAFT-spec-contact-form.md');
const emit = value => process.stdout.write(`${JSON.stringify(value)}\n`);
const binding = session => ['--intake', intake, '--session', session];
const answerArgs = session => [script('intake-form.mjs'), 'answer', ...binding(session), '--choice'];
const hash = data => createHash('sha256').update(data).digest('hex');
const receipts = text => text.trim().split('\n').map(line => JSON.parse(line));

async function seed(worktree) {
  for (const directory of ['docs/issues', 'docs/ai', '.aai/workflow']) {
    await mkdir(join(worktree, directory), { recursive: true });
  }
  await copyFile(new URL('templates/STATE_TEMPLATE.yaml', layer), join(worktree, 'docs/ai/STATE.yaml'));
  await copyFile(new URL('workflow/WORKFLOW.md', layer), join(worktree, '.aai/workflow/WORKFLOW.md'));
  await writeFile(join(worktree, 'docs/TECHNOLOGY.md'), '# Technology\n\nNode.js.\n');
  await writeFile(join(worktree, intake), `---
id: contact-form
type: change
number: null
status: draft
links:
  pr: []
  commits: []
---

# Contact form

Define the response to a retry of the same contact form submission.
`);
}

function run(args, cwd, env = process.env) {
  const result = spawnSync(process.execPath, args, { cwd, env: { ...env, TMPDIR: cwd }, encoding: 'utf8', timeout: 10000 });
  if (result.error) throw result.error;
  assert.equal(result.status, 0, result.stderr.trim() || `Command failed: ${args.slice(0, 2).join(' ')}`);
  return result.stdout;
}

async function deliver(pending, choice, worktree) {
  const url = pending.url ? new URL(pending.url) : null;
  let answer;
  if (url) {
    assert.equal(url.origin, `http://127.0.0.1:${url.port}`);
    assert.match(url.pathname, /^\/d\/[0-9a-f]{64}$/);
    // Use a direct loopback connection even when Node enables environment proxies.
    const response = await new Promise((resolve, reject) => {
      request(new URL(`${url.pathname}/answer`, url), {
        method: 'POST', agent: false, signal: AbortSignal.timeout(5000),
        headers: { Origin: url.origin, 'Content-Type': 'application/json' }
      }, resolve).once('error', reject).end(JSON.stringify({ choice }));
    });
    let body = '';
    for await (const chunk of response.setEncoding('utf8')) body += chunk;
    assert.equal(response.statusCode, 200);
    answer = JSON.parse(body);
  } else {
    answer = JSON.parse(run([...answerArgs(pending.session), choice], worktree));
  }
  assert.equal(answer.accepted, true);
  assert.equal(answer.choice, choice);
}

async function supervise(args, worktree, env, timeout, signal, onReceipt) {
  const child = spawn(process.execPath, args, { cwd: worktree, env, stdio: ['ignore', 'pipe', 'pipe'] });
  const finished = new Promise(finish => {
    child.once('error', error => finish({ error }));
    child.once('close', (code, signal) => finish({ code, signal }));
  });
  let errors = '';
  let timedOut = false;
  child.stderr.setEncoding('utf8').on('data', chunk => { errors += chunk; });
  const stop = () => child.kill('SIGTERM');
  const timer = setTimeout(() => { timedOut = true; stop(); }, timeout);
  signal.addEventListener('abort', stop, { once: true });
  try {
    if (signal.aborted) stop();
    for await (const line of createInterface({ input: child.stdout })) await onReceipt(JSON.parse(line));
    const outcome = await finished;
    if (outcome.error) throw outcome.error;
    if (signal.aborted) throw new Error('Crash check interrupted');
    if (timedOut) throw new Error('Timed out waiting for the intake worker or operator choice');
    assert.equal(outcome.code, 0, errors.trim() || `Intake worker failed: ${outcome.signal}`);
    assert.match(errors, /resuming the original decision/, 'Intake did not report automatic recovery');
  } finally {
    clearTimeout(timer);
    signal.removeEventListener('abort', stop);
    if (child.exitCode === null && child.signalCode === null) stop();
    await finished;
  }
}

function checkPlanning(worktree, ref) {
  const env = { ...process.env };
  delete env.AAI_ROLE;
  run([script('state.mjs'), 'set-focus', '--type', 'intake_change', '--ref', ref, '--path', intake, '--spec-path', spec], worktree, env);
  run([script('state.mjs'), 'set-phase', '--ref', ref, '--phase', 'planning', '--status', 'in_progress', '--spec-path', spec], worktree, env);
  const next = JSON.parse(run([script('orchestration-dispatch.mjs'), '--confirm'], worktree, env));
  assert.equal(next.role, 'Planning');
  assert.equal(next.ref_id, ref);
  assert.ok(next.inputs.includes(intake) && next.inputs.includes(spec));
}

async function checkCheckpoint(root, checkpoint, session, interactive, savedChoice, signal) {
  const worktree = join(root, checkpoint);
  await seed(worktree);
  const env = { ...process.env, AAI_INTAKE_CRASH_CHECKPOINT: checkpoint, AAI_INTAKE_CRASH_FIXTURE: worktree, TMPDIR: worktree };
  const args = [`--import=${new URL('scripts/lib/intake-crash-probe.mjs', layer).href}`,
    script('intake-form.mjs'), 'run', ...binding(session)];
  let pending;
  let final;
  await supervise(args, worktree, env, interactive ? 120000 : 10000, signal, async receipt => {
    if (!receipt.waiting) {
      assert.equal(final, undefined, 'Intake emitted two final receipts');
      final = receipt;
      return;
    }
    assert.equal(pending, undefined, 'Intake asked for the choice again');
    pending = receipt;
    if (interactive) {
      emit({ event: 'waiting', session, question: pending.question, prompt: pending.prompt,
        choices: pending.choices, panel: pending.url,
        chat: { cwd: worktree, executable: process.execPath, args: answerArgs(session) } });
    } else if (checkpoint === 'accepted') {
      await deliver({ ...pending, url: null }, 'reuse', worktree);
    } else {
      await deliver(pending, savedChoice ?? 'reuse', worktree);
    }
  });
  assert.ok(pending && final, 'Intake must emit one question and one final receipt');
  const crash = JSON.parse(await readFile(join(worktree, 'crash.json'), 'utf8'));
  assert.equal(crash.checkpoint, checkpoint);
  assert.equal(crash.effects, 0);
  assert.equal(final.effects, 1);
  assert.equal(final.next, 'planning');
  assert.equal(final.session, session);
  assert.equal(final.spec, spec);
  assert.equal(final.choice, savedChoice ?? crash.choice, 'The second check must use the accepted choice');
  for (const key of ['session', 'question', 'spec', 'ref']) {
    assert.equal(final[key], pending[key]);
    assert.equal(final[key], crash[key]);
  }
  assert.equal(final.choice, crash.choice);
  assert.equal(final.via, crash.via);
  assert.equal(crash.pid, pending.workerPid);
  assert.notEqual(final.workerPid, crash.pid);
  const bytes = await readFile(join(worktree, spec));
  assert.equal(bytes.toString().split('<!-- AAI:FORM-RESUBMISSION-POLICY v1').length - 1, 1);
  assert.ok(bytes.includes(`Form resubmission policy: ${final.choice}\n`));
  const accepted = checkpoint === 'accepted';
  assert.equal(final.effect.written, accepted);
  assert.equal(crash.publication, accepted ? null : hash(bytes));
  const [replay, ...extra] = receipts(run(args, worktree, env));
  assert.equal(extra.length, 0);
  assert.equal(replay.waiting, false);
  assert.equal(replay.effects, 1);
  assert.equal(replay.question, final.question);
  assert.deepEqual(await readFile(join(worktree, spec)), bytes);
  const publications = receipts(await readFile(join(worktree, 'publications.jsonl'), 'utf8'));
  assert.deepEqual(publications, [{ pid: accepted ? final.workerPid : crash.pid, hash: hash(bytes) }]);
  checkPlanning(worktree, final.ref);
  emit({ event: 'pass', checkpoint, session, question: final.question, choice: final.choice, via: final.via,
    interruptedPid: crash.pid, resumedPid: final.workerPid, publications: publications.length, effects: final.effects,
    replayByteIdentical: true, planning: true });
  return final.choice;
}

runMain(async () => {
  const { values } = parseArgs({ options: {
    interactive: { type: 'boolean' }, session: { type: 'string' }, help: { type: 'boolean', short: 'h' }
  } });
  if (values.help) {
    console.log('Usage: node .aai/scripts/intake-crash-check.mjs [--interactive] [--session <id>]');
    return;
  }
  if (process.platform === 'win32') throw new Error('This SIGKILL check requires macOS, Linux, or WSL');
  const session = values.session ?? process.env.CODEX_THREAD_ID ?? randomUUID();
  assert.match(session, /^[A-Za-z0-9][A-Za-z0-9_.:-]{0,159}$/);
  const root = await realpath(await mkdtemp(join(tmpdir(), 'aai-intake-crash-check-')));
  const controller = new AbortController();
  const stop = () => controller.abort();
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
  try {
    const choice = await checkCheckpoint(root, 'accepted', session, values.interactive, undefined, controller.signal);
    await checkCheckpoint(root, 'published', session, false, choice, controller.signal);
  } finally {
    process.removeListener('SIGINT', stop);
    process.removeListener('SIGTERM', stop);
    await rm(root, { recursive: true, force: true });
  }
}, { onError(error) {
  process.stderr.write(`Intake crash check failed: ${error.message.split('\n')[0]}\n`);
  process.exitCode = 1;
} });

#!/usr/bin/env node
// A bounded intake effect: resolve CSV row-error policy in the original draft.
import { createHash } from 'node:crypto';
import { fork } from 'node:child_process';
import { chmodSync, lstatSync, mkdirSync, realpathSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { DecisionBroker, serve } from './lib/csv-broker.mjs';
import { intakeBinding, projectRule, writeRule } from './lib/csv-spec.mjs';

const choices = ['atomic', 'partial'];
const emit = value => process.stdout.write(`${JSON.stringify(value)}\n`);
function receipt(value) {
  const { token, ...safe } = value;
  return safe;
}
function scope(options) {
  if (typeof options.session !== 'string' || !/^[A-Za-z0-9][A-Za-z0-9_.:-]{0,159}$/.test(options.session))
    throw new Error('Supply the original native session ID or a stable session scope with --session');
  const binding = intakeBinding(options.intake);
  if (options.intake !== binding.intake) throw new Error('--intake must be the canonical relative intake path');
  const worktree = realpathSync(process.cwd());
  const question = `csv-${createHash('sha256').update(JSON.stringify([worktree, options.session, binding.intake, binding.ref])).digest('hex')}`;
  const directory = join(worktree, 'docs', 'ai', 'live', 'csv-intake');
  // Check every existing ancestor before creating anything below it. Recursive
  // mkdir would otherwise follow an existing docs/ai/live symlink first.
  let cursor = worktree;
  for (const part of ['docs', 'ai', 'live', 'csv-intake']) {
    cursor = join(cursor, part);
    try {
      const stat = lstatSync(cursor);
      if (stat.isSymbolicLink() || !stat.isDirectory())
        throw new Error('CSV decision directory must have regular local ancestors');
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
      try { mkdirSync(cursor, { mode: 0o700 }); }
      catch (creationError) {
        if (creationError.code !== 'EEXIST' || !lstatSync(cursor).isDirectory() || lstatSync(cursor).isSymbolicLink())
          throw creationError;
      }
    }
  }
  chmodSync(directory, 0o700);
  const db = join(directory, 'decisions.sqlite');
  for (const file of [db, `${db}-wal`, `${db}-shm`]) {
    try { if (!lstatSync(file).isFile()) throw new Error('CSV decision database must use regular files'); }
    catch (error) { if (error.code !== 'ENOENT') throw error; }
  }
  return { ...binding, worktree, question, session: options.session, db };
}

// Accepted decisions bypass discovery and questions. Filesystem reconciliation
// completes before the ordinary Planning handoff is emitted.
export async function runIntake(options, output = emit) {
  const binding = scope(options);
  const broker = new DecisionBroker(binding);
  let panel;
  const controller = new AbortController();
  const stop = () => controller.abort();
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
  if (typeof process.send === 'function') process.once('disconnect', stop);
  try {
    let current = broker.open();
    let evidence;
    if (!current.choice) {
      if (!current.active) throw new Error('This unresolved intake was superseded in the original session');
      ({ current, evidence } = broker.resolveProject(() => projectRule(binding, options.evidence ?? [])));
    }
    if (!current.choice) {
      try { panel = await serve(binding); }
      catch (error) {
        if (!['EPERM', 'EACCES', 'EADDRNOTAVAIL', 'EAFNOSUPPORT'].includes(error.code)) throw error;
        // A sandbox without loopback can still accept the original chat answer.
      }
      current = broker.status();
      // A simultaneous chat delivery can win while the local server starts.
      if (!current.choice) {
        output({ ...receipt(current), waiting: true, url: panel?.url ?? null,
          conflict: Boolean(evidence?.conflict), citations: evidence?.citations ?? [], workerPid: process.pid,
          recovery: 'Worker recovery is automatic. If the entire foreground command is interrupted, retry with the same --intake and --session.' });
      }
      while (!current.choice) {
        if (!current.active) throw new Error('This unresolved intake was superseded in the original session');
        await delay(100, undefined, { signal: controller.signal });
        current = broker.status();
      }
    }
    if (controller.signal.aborted) throw new Error('CSV intake worker interrupted; retry the same intake and session');
    const result = broker.apply(winner => writeRule(binding, {
      choice: winner.choice, via: winner.via, citations: winner.citations, alreadyApplied: Boolean(winner.effects)
    }));
    const final = { ...receipt(result), waiting: false, next: 'planning', workerPid: process.pid };
    output(final);
    // Let an already-open panel display the winning chat answer and the actual
    // write receipt during its next status poll before closing the endpoint.
    if (panel) await delay(1200);
    return final;
  } finally {
    process.removeListener('SIGINT', stop);
    process.removeListener('SIGTERM', stop);
    process.removeListener('disconnect', stop);
    if (panel) await panel.close();
    broker.close();
  }
}

// The foreground host owns this supervisor. Only unexpected worker signals
// after durable acceptance trigger a retry; explicit stops and input/writer
// errors propagate. Killing the entire foreground command remains host retry.
async function superviseIntake(options, argv) {
  const binding = scope(options);
  let child, stopping;
  const stop = signal => { stopping = signal; child?.kill(signal); };
  const onInt = () => stop('SIGINT');
  const onTerm = () => stop('SIGTERM');
  process.once('SIGINT', onInt);
  process.once('SIGTERM', onTerm);
  try {
    for (let attempt = 0; ; attempt++) {
      child = fork(fileURLToPath(import.meta.url), argv, {
        stdio: ['ignore', 'pipe', 'pipe', 'ipc'], execArgv: process.execArgv
      });
      child.stdout.pipe(process.stdout, { end: false });
      child.stderr.pipe(process.stderr, { end: false });
      const outcome = await new Promise((accept, reject) => {
        child.once('error', reject);
        child.once('close', (code, signal) => accept({ code, signal }));
      });
      if (outcome.code === 0) return;
      if (stopping || ['SIGINT', 'SIGTERM'].includes(outcome.signal)) {
        process.exitCode = (stopping ?? outcome.signal) === 'SIGINT' ? 130 : 143;
        return;
      }
      let accepted = false;
      if (outcome.signal && attempt < 2) {
        const broker = new DecisionBroker(binding);
        try { accepted = Boolean(broker.status().choice); }
        finally { broker.close(); }
      }
      if (!accepted) {
        process.exitCode = outcome.code ?? 1;
        return;
      }
      process.stderr.write('CSV intake worker interrupted after acceptance; resuming the original decision.\n');
    }
  } finally {
    process.removeListener('SIGINT', onInt);
    process.removeListener('SIGTERM', onTerm);
  }
}

export async function intakeMain(argv = process.argv.slice(2)) {
  const [command, ...args] = argv;
  if (!['run', 'answer', 'status'].includes(command)) throw new Error('Expected run, answer or status');
  const options = { evidence: [] };
  for (let i = 0; i < args.length; i += 2) {
    const key = args[i].slice(2), value = args[i + 1];
    if (!args[i].startsWith('--') || !['intake', 'session', 'choice', 'evidence'].includes(key) ||
      !value || value.startsWith('--') || (key !== 'evidence' && Object.hasOwn(options, key)))
      throw new Error('Invalid or duplicate option');
    if (key === 'evidence') options.evidence.push(value);
    else options[key] = value;
  }
  if (!options.intake || !options.session) throw new Error('--intake and --session are required');
  if (command === 'answer' ? !choices.includes(options.choice) : options.choice !== undefined)
    throw new Error('Only answer accepts --choice atomic|partial');
  if (command !== 'run' && options.evidence.length) throw new Error('Only run accepts --evidence');
  if (command === 'run') {
    if (typeof process.send === 'function') {
      try { return await runIntake(options); }
      finally { if (process.connected) process.disconnect(); }
    }
    return superviseIntake(options, argv);
  }
  const binding = scope(options);
  const broker = new DecisionBroker(binding);
  try {
    emit(receipt(command === 'answer'
      ? broker.answer(options.choice, 'chat', [`decision:${binding.question}`])
      : broker.status()));
  } finally { broker.close(); }
}
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  intakeMain().catch(error => {
    process.stderr.write(`${JSON.stringify({ error: error.message })}\n`);
    process.exitCode = 1;
  });
}

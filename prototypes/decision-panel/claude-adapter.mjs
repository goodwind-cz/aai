#!/usr/bin/env node
import { spawn } from 'node:child_process';
import { appendFileSync, mkdirSync, readFileSync, existsSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { randomUUID } from 'node:crypto';

const ownPath = fileURLToPath(import.meta.url);
const quote = value => `'${String(value).replaceAll("'", "'\\''")}'`;

// A panel answer is data for the already-running terminal, never a command or
// a destination supplied by the browser. The agent still performs application.
export function continuationFor(binding, status, { ready, delivered } = {}) {
  if (!ready || delivered || !status.active || status.session !== binding.session || status.question !== binding.question ||
      status.via !== 'panel' || !['atomic', 'partial'].includes(status.choice) || Number(status.effects) > 0) return null;
  return {
    session: binding.session,
    text: `The local decision panel accepted ${status.choice} for the current question. Read the bound broker status, then apply its stored answer now and report its stored effect and effect count. Do not ask for another user message.`,
  };
}

function options(argv) {
  const result = {};
  for (let i = 0; i < argv.length; i++) {
    if (!argv[i].startsWith('--')) throw new Error(`Unexpected argument ${argv[i]}`);
    const key = argv[i].slice(2);
    if (['resume', 'hook'].includes(key)) result[key] = true;
    else if (!argv[i + 1] || argv[i + 1].startsWith('--')) throw new Error(`Missing value for --${key}`);
    else result[key] = argv[++i];
  }
  return result;
}

export function isDecisionMenu(message) {
  return message.includes('Vše atomicky') && message.includes('Povolit částečný výsledek') && message.includes('http://127.0.0.1:');
}

export function readyForLaunch(events, session, launchId) {
  return events.some(entry => entry.event === 'native_stop' && entry.session === session && entry.launch === launchId && entry.ready);
}

function hook(events, launchId) {
  let input = '';
  process.stdin.setEncoding('utf8');
  process.stdin.on('data', chunk => { input += chunk; });
  process.stdin.on('end', () => {
    const event = JSON.parse(input);
    const message = String(event.last_assistant_message ?? '');
    appendFileSync(events, `${JSON.stringify({ event: 'native_stop', launch: launchId, session: event.session_id,
      ready: isDecisionMenu(message), message: message.slice(-2500), at: new Date().toISOString() })}\n`, { mode: 0o600 });
  });
}

export async function launch(opts, spawnPty) {
  if (!spawnPty && process.platform !== 'darwin') {
    throw new Error('This prototype PTY launcher is qualified on macOS with Python 3.');
  }
  for (const key of ['db', 'workspace', 'events']) if (!opts[key]) throw new Error(`--${key} is required`);
  const session = opts.session ?? randomUUID();
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(session)) throw new Error('Native session must be a UUID');
  const workspace = resolve(opts.workspace);
  const events = resolve(opts.events);
  mkdirSync(workspace, { recursive: true });
  mkdirSync(dirname(events), { recursive: true });
  const broker = resolve(opts.broker ?? resolve(dirname(ownPath), 'broker.mjs'));
  const db = resolve(opts.db);
  const question = opts.question ?? 'delivery-mode';
  const baseArgs = ['--db', db, '--session', session, '--question', question];
  // The broker captures its scope from cwd, shared with the native terminal.
  process.chdir(workspace);
  const { DecisionBroker, serve } = await import(pathToFileURL(broker).href);
  const store = new DecisionBroker({ db, session, question });
  const runBroker = command => store[command]();
  const opened = runBroker('open');
  const serving = await serve({ db, session, question, port: Number(opts.port ?? 0) });
  const url = serving.url;
  const command = action => [process.execPath, broker, action, ...baseArgs].map(quote).join(' ');
  const menuPrompt = `This is an isolated harmless decision-panel integration demonstration. The bound native Claude session is ${session}. Question: ${question}. Do not delegate, access other projects, read authentication data, or change permissions. First run this status command as a permission preflight: ${command('status')}. Speak Czech. Then offer this numbered menu in terminal chat: 1. Vše atomicky (doporučeno), 2. Povolit částečný výsledek. Show panel URL ${url}. Yield after the menu. Accept 1, atomic, or Vše atomicky as choice atomic; accept 2, partial, or Povolit částečný výsledek as choice partial. A normal terminal answer means run ${command('answer')} --choice THE_CHOICE --via chat, then ${command('apply')}. A message saying the panel accepted a choice means run ${command('status')} and then ${command('apply')} without a second answer call. After applying, report the actual returned effect and effect count and native session ${session}. Do not ask for another message after a choice. Apply only the stored answer to this question.`;
  const prompt = opened.choice
    ? `Recover the existing local decision in native session ${session}. Do not offer a menu or ask for another user message. Run ${command('status')}, then ${command('apply')} using the durable stored winner. Speak Czech and report the actual stored choice, effect count, effect text and native session ${session}. This is the one isolated harmless demo question ${question}; do not access other projects or change permissions.`
    : menuPrompt;
  const launchId = randomUUID();
  const hookCommand = [process.execPath, ownPath, '--hook', '--events', events, '--launch-id', launchId].map(quote).join(' ');
  const settings = { hooks: { Stop: [{ hooks: [{ type: 'command', command: hookCommand }] }] } };
  const args = [resolve(dirname(ownPath), 'claude-pty.py'), opts.claude ?? 'claude', opts.resume ? '--resume' : '--session-id', session,
    '--settings', JSON.stringify(settings), '--append-system-prompt', 'Keep this synthetic demo limited to its one local broker question.', prompt];
  const record = entry => appendFileSync(events, `${JSON.stringify({ ...entry, at: new Date().toISOString() })}\n`, { mode: 0o600 });
  record({ event: 'launch', launch: launchId, session, question, url, resume: Boolean(opts.resume) });
  process.stdout.write(`Native Claude session ${session}\nDecision panel ${url}\n`);
  const child = (spawnPty ?? spawn)(opts.python ?? 'python3', args, { cwd: workspace, stdio: ['pipe', 'pipe', 'pipe'] });
  child.stdout.on('data', chunk => process.stdout.write(chunk));
  child.stderr.on('data', chunk => process.stderr.write(chunk));
  const input = chunk => child.stdin.write(chunk);
  const endInput = () => child.stdin.end();
  process.stdin.on('data', input);
  process.stdin.once('end', endInput);
  if (process.stdin.isTTY) process.stdin.setRawMode(true);
  process.stdin.resume();
  let busy = false;
  let delivered = false;
  let observedEffect = false;
  const interval = setInterval(() => {
    if (busy) return;
    busy = true;
    try {
      const lines = existsSync(events) ? readFileSync(events, 'utf8').trim().split('\n').filter(Boolean).map(line => JSON.parse(line)) : [];
      const ready = readyForLaunch(lines, session, launchId);
      const status = runBroker('status');
      if (status.effects && !observedEffect) { observedEffect = true; record({ event: 'effect_observed', session, question, choice: status.choice, via: status.via, effects: status.effects }); }
      const continuation = continuationFor({ session, question }, status, { ready, delivered });
      if (continuation) {
        // A restart may replay delivery; broker.apply owns effect uniqueness.
        delivered = true;
        record({ event: 'panel_delivery', session, question, choice: status.choice });
        child.stdin.write(`\x1b[200~${continuation.text}\x1b[201~`);
        setTimeout(() => { if (!child.killed && child.exitCode === null && child.signalCode === null && !child.stdin.destroyed) child.stdin.write('\r'); }, 100);
      }
    } catch (error) {
      record({ event: 'poll_error', message: error.message.slice(0, 500) });
    } finally { busy = false; }
  }, 300);
  const stop = () => child.kill('SIGTERM');
  process.once('SIGTERM', stop);
  process.once('SIGINT', stop);
  await new Promise((resolveExit, reject) => {
    child.once('error', reject);
    child.once('close', (code, signal) => {
      record({ event: 'exit', session, code, signal });
      if (code) process.exitCode = code;
      if (signal) process.exitCode = 1;
      resolveExit();
    });
  }).finally(async () => {
    clearInterval(interval);
    await serving.close();
    store.close();
    process.stdin.off('data', input);
    process.stdin.off('end', endInput);
    process.stdin.pause();
    if (process.stdin.isTTY) process.stdin.setRawMode(false);
    process.off('SIGTERM', stop);
    process.off('SIGINT', stop);
  });
}

if (process.argv[1] && resolve(process.argv[1]) === ownPath) {
  const opts = options(process.argv.slice(2));
  if (opts.hook) hook(opts.events, opts['launch-id']);
  else launch(opts).catch(error => { process.stderr.write(`${error.message}\n`); process.exitCode = 1; });
}

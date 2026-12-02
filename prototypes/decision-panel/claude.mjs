#!/usr/bin/env node
import { randomUUID } from 'node:crypto';
import { spawn } from 'node:child_process';
import { mkdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { DecisionBroker } from './broker.mjs';

const directory = dirname(fileURLToPath(import.meta.url));
const uuid = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;

export async function supervise(options, start) {
  let resume = options.resume;
  for (let attempt = 0; ; attempt++) {
    const { code, signal, stopping } = await start(resume);
    if (stopping || code === 0) return code ?? 1;
    // Reattach only after a crash across the persisted decision boundary.
    // Other failures (e.g. unavailable authentication) need the original error.
    if (!signal || attempt >= 2) return code ?? 1;
    const store = new DecisionBroker(options);
    let decision;
    try { decision = store.status(); }
    finally { store.close(); }
    if (!decision.choice) return code ?? 1;
    process.stderr.write('Obnovuji stejnou relaci Claude Code s uloženou odpovědí.\n');
    resume = true;
  }
}

async function main() {
  const { values } = parseArgs({ options: {
    resume: { type: 'string' }, question: { type: 'string', default: 'delivery-mode' }
  } });
  const session = values.resume ?? randomUUID();
  if (!uuid.test(session)) throw new Error('Zadejte platné ID relace Claude Code.');
  const runtime = join(directory, '.runtime', 'claude', session);
  mkdirSync(runtime, { recursive: true, mode: 0o700 });
  const db = join(runtime, 'decisions.sqlite');
  const workspace = process.cwd();
  const question = values.question;
  const args = [join(directory, 'claude-adapter.mjs'), '--workspace', workspace, '--db', db,
    '--session', session, '--question', question, '--events', join(runtime, 'events.jsonl')];
  let child;
  let stopping = false;
  const stop = () => { stopping = true; child?.kill('SIGTERM'); };
  process.once('SIGTERM', stop);
  process.once('SIGINT', stop);
  try {
    process.exitCode = await supervise({ db, session, question, resume: Boolean(values.resume) }, resume =>
      new Promise((accept, reject) => {
        child = spawn(process.execPath, resume ? [...args, '--resume'] : args, { stdio: 'inherit' });
        child.once('error', reject);
        child.once('close', (code, signal) => {
          if (process.stdin.isTTY) process.stdin.setRawMode(false);
          accept({ code, signal, stopping });
        });
      }));
  } finally {
    process.removeListener('SIGTERM', stop);
    process.removeListener('SIGINT', stop);
  }
}
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch(error => { process.stderr.write(error.message + '\n'); process.exitCode = 1; });
}

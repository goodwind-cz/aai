#!/usr/bin/env node
import { mkdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as sleep } from 'node:timers/promises';
import { DecisionBroker, serve } from './broker.mjs';

const directory = dirname(fileURLToPath(import.meta.url));
const [action, question, choice, ...extra] = process.argv.slice(2);
const session = process.env.CODEX_THREAD_ID;

function emit(record) {
  const { token, ...receipt } = record;
  process.stdout.write(JSON.stringify(receipt) + '\n');
}

async function main() {
  if (!session) throw new Error('Spusťte z aktivní úlohy v Codex Desktop. Chybí CODEX_THREAD_ID.');
  if (!['ask', 'answer', 'apply', 'status'].includes(action) || !question || extra.length ||
      (action === 'answer' ? !['atomic', 'partial'].includes(choice) : choice !== undefined)) {
    throw new Error('Použití: codex.mjs ask|apply|status OTÁZKA, nebo answer OTÁZKA atomic|partial');
  }

  const db = resolve(process.env.AAI_DECISION_DB || join(directory, '.runtime', 'decisions.sqlite'));
  if (!process.env.AAI_DECISION_DB) mkdirSync(dirname(db), { recursive: true, mode: 0o700 });
  const scope = { db, session, question };
  const broker = new DecisionBroker(scope);
  try {
    if (action === 'answer') return emit(broker.answer(choice, 'chat'));
    if (action === 'apply') return emit(broker.apply());
    if (action === 'status') return emit(broker.status());
    const decision = broker.open();
    if (decision.choice) return emit(decision);
    if (!decision.active) throw new Error('Otázku nahradila novější volba v tomto chatu.');
    const panel = await serve({ ...scope, port: 0 });
    let panelOpened = false;
    panel.server.on('request', request => {
      if (request.method === 'GET' && request.url === new URL(panel.url).pathname) panelOpened = true;
    });
    try {
      emit({ session, question, url: panel.url, prompt: decision.prompt, choices: decision.choices, waiting: true });
      while (true) {
        const current = broker.status();
        if (current.choice) {
          emit(current);
          // Let an open panel observe a chat answer on its next refresh.
          if (panelOpened && current.via === 'chat') await sleep(1600);
          return;
        }
        if (!current.active) throw new Error('Otázku nahradila novější volba v tomto chatu.');
        await sleep(350);
      }
    } finally { await panel.close(); }
  } finally { broker.close(); }
}

main().catch(error => {
  process.stderr.write(error.message + '\n');
  process.exitCode = 1;
});

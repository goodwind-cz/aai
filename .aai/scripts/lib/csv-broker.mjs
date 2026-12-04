import { DatabaseSync } from 'node:sqlite';
import { randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import { readFileSync, realpathSync, chmodSync, lstatSync, mkdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';

const choices = Object.freeze([
  { id: 'atomic', label: 'Vše atomicky', recommended: true, detail: 'Při chybě jedné položky se vrátí celá změna.' },
  { id: 'partial', label: 'Povolit částečný výsledek', detail: 'Platné položky se zpracují i při chybě jiné položky.' }
]);
const csvChoices = Object.freeze([
  { ...choices[0], detail: 'Při chybě se nevloží žádný řádek a import označí chybné řádky.' },
  { ...choices[1], detail: 'Import vloží platné řádky a označí ty chybné.' }
]);
const prompt = 'Jak má import CSV zpracovat chybné řádky?';
const formChoices = Object.freeze([
  { id: 'reuse', label: 'Vrátit původní výsledek', recommended: true, detail: 'Po opakování se zobrazí původní potvrzení.' },
  { id: 'reject', label: 'Oznámit již zpracované odeslání', detail: 'Po opakování se zobrazí informace, že požadavek už byl zpracován.' }
]);
const formPrompt = 'Co má formulář odpovědět při opakovaném odeslání se stejným klíčem a obsahem?';
export const choicesFor = kind => kind === 'form' ? formChoices : csvChoices;
const WAIT_MS = 30_000;
const RECEIPT_MS = 60_000;
export const INTAKE_WAIT_REFRESH_MS = 10_000;
const validId = value => typeof value === 'string' && /^[A-Za-z0-9][A-Za-z0-9_.:-]{0,159}$/.test(value);

export function localLiveDatabase(worktree, area, { create = false } = {}) {
  let directory = worktree;
  for (const part of ['docs', 'ai', 'live', area]) {
    directory = join(directory, part);
    if (create) {
      try { mkdirSync(directory, { mode: 0o700 }); }
      catch (error) { if (error.code !== 'EEXIST') throw error; }
    }
    let stat;
    try { stat = lstatSync(directory); }
    catch (error) { if (!create && error.code === 'ENOENT') return null; throw error; }
    if (!stat.isDirectory()) throw new Error('Live database directory must have regular local ancestors');
  }
  if (create) chmodSync(directory, 0o700);
  const db = join(directory, 'decisions.sqlite');
  for (const file of [db, `${db}-wal`, `${db}-shm`]) {
    try { if (!lstatSync(file).isFile()) throw new Error('Intake decision database must use regular files'); }
    catch (error) {
      if (error.code !== 'ENOENT') throw error;
      if (!create && file === db) return null;
    }
  }
  return db;
}

export const intakeDatabase = (worktree, kind, options) => localLiveDatabase(worktree, `${kind}-intake`, options);
function validateBinding({ db, session, question }) {
  if (typeof db !== 'string' || !db || db.includes('\0')) throw new Error('A database path is required');
  if (!validId(session) || !validId(question)) throw new Error('Invalid session or question ID');
}
function validatePort(port) {
  if (!Number.isInteger(port) || port < 0 || port > 65535) throw new Error('Invalid port');
}

// Acceptance and the bounded local effect each commit in a separate transaction.
// This models recovery between those boundaries without claiming exactly-once
// execution for arbitrary external commands.
export class DecisionBroker {
  constructor(binding) {
    validateBinding(binding);
    this.binding = binding;
    this.choices = binding.intake ? choicesFor(binding.kind) : choices;
    this.session = binding.session;
    this.question = binding.question;
    this.worktree = realpathSync(binding.worktree ?? process.cwd());
    const previousMask = process.umask(0o077);
    // Both alternatives in each fixed, built-in intake profile share one
    // schema. The CSV and form ledgers have separate directories, so existing
    // CSV databases keep their original CHECK constraints.
    const choiceValues = binding.kind === 'form' ? "'reuse', 'reject'" : "'atomic', 'partial'";
    try {
      this.db = new DatabaseSync(resolve(binding.db));
      chmodSync(resolve(binding.db), 0o600);
      this.db.exec(`
        PRAGMA busy_timeout = 10000;
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = FULL;
        PRAGMA foreign_keys = ON;
        CREATE TABLE IF NOT EXISTS decisions (
          id INTEGER PRIMARY KEY,
          worktree TEXT NOT NULL, session TEXT NOT NULL, question TEXT NOT NULL,
          token TEXT NOT NULL UNIQUE,
          choice TEXT CHECK (choice IN (${choiceValues})),
          via TEXT CHECK (via IN ('chat', 'panel', 'project')),
          accepted_at TEXT,
          UNIQUE (worktree, session, question)
        );
        CREATE TABLE IF NOT EXISTS active_questions (
          worktree TEXT NOT NULL, session TEXT NOT NULL, question TEXT NOT NULL,
          PRIMARY KEY (worktree, session)
        );
        CREATE TABLE IF NOT EXISTS intake_bindings (
          decision_id INTEGER PRIMARY KEY REFERENCES decisions(id),
          intake TEXT NOT NULL, ref TEXT NOT NULL, spec TEXT NOT NULL,
          citations TEXT NOT NULL DEFAULT '[]', ready INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS effects (
          decision_id INTEGER PRIMARY KEY REFERENCES decisions(id),
          choice TEXT NOT NULL CHECK (choice IN (${choiceValues})),
          applied_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS intake_waiters (
          decision_id INTEGER PRIMARY KEY REFERENCES decisions(id),
          pid INTEGER NOT NULL, seen_at INTEGER NOT NULL
        );
      `);
    } catch (error) {
      this.db?.close();
      throw error;
    } finally { process.umask(previousMask); }
  }
  transaction(fn) {
    this.db.exec('BEGIN IMMEDIATE');
    try { const result = fn(); this.db.exec('COMMIT'); return result; }
    catch (error) { this.db.exec('ROLLBACK'); throw error; }
  }
  row() {
    const row = this.db.prepare(`SELECT d.*,
      (SELECT count(*) FROM effects e WHERE e.decision_id = d.id) AS effects,
      EXISTS (SELECT 1 FROM active_questions a WHERE a.worktree = d.worktree
        AND a.session = d.session AND a.question = d.question) AS active
      FROM decisions d WHERE worktree = ? AND session = ? AND question = ?`)
      .get(this.worktree, this.session, this.question);
    if (!row) throw new Error('No decision bound to this worktree, session and question; open it first');
    return row;
  }
  status() {
    const row = this.row();
    const form = this.binding.kind === 'form';
    return { session: row.session, question: row.question, token: row.token,
      prompt: form ? formPrompt : this.binding.intake ? prompt : 'Jak má agent provést ukázkovou změnu?',
      choices: this.choices, choice: row.choice, via: row.via, effects: row.effects,
      acceptedAt: row.accepted_at, active: Boolean(row.active),
      status: row.effects ? 'applied' : row.choice ? 'accepted' : row.active ? 'pending' : 'stale',
      ...(form ? { kind: 'form' } : {}),
      ...this.intakeStatus(row.id) };
  }
  intakeStatus(id) {
    const saved = this.db.prepare('SELECT * FROM intake_bindings WHERE decision_id = ?').get(id);
    if (!saved) {
      if (this.binding.intake) throw new Error('Decision has no matching intake binding');
      return {};
    }
    for (const key of ['intake', 'ref', 'spec']) {
      if (this.binding[key] !== saved[key]) throw new Error(`Decision ${key} binding mismatch`);
    }
    return { intake: saved.intake, ref: saved.ref, spec: saved.spec,
      citations: JSON.parse(saved.citations), ready: Boolean(saved.ready) };
  }
  open() {
    return this.transaction(() => {
      const inserted = this.db.prepare(`INSERT OR IGNORE INTO decisions
        (worktree, session, question, token) VALUES (?, ?, ?, ?)`)
        .run(this.worktree, this.session, this.question, randomBytes(32).toString('hex'));
      if (inserted.changes) this.db.prepare(`INSERT INTO active_questions VALUES (?, ?, ?)
        ON CONFLICT (worktree, session) DO UPDATE SET question = excluded.question`)
        .run(this.worktree, this.session, this.question);
      if (inserted.changes && this.binding.intake) {
        const row = this.row();
        this.db.prepare('INSERT INTO intake_bindings (decision_id, intake, ref, spec) VALUES (?, ?, ?, ?)')
          .run(row.id, this.binding.intake, this.binding.ref, this.binding.spec);
      }
      return this.status();
    });
  }
  // Discovery and opening the operator decision share a write lock, so a
  // guessed chat delivery cannot beat an already applicable project rule.
  resolveProject(discover) {
    return this.transaction(() => {
      const current = this.status();
      if (current.choice) return { current, evidence: null };
      if (!current.active) throw new Error('This pending question is stale');
      if (current.ready) return { current, evidence: { conflict: current.citations.length > 0, citations: current.citations } };
      const evidence = discover();
      if (evidence.choice && !evidence.conflict) {
        return { current: this.accept(evidence.choice, 'project', evidence.citations), evidence };
      }
      this.db.prepare('UPDATE intake_bindings SET ready = 1, citations = ? WHERE decision_id = ?')
        .run(JSON.stringify(evidence.citations), this.row().id);
      return { current: this.status(), evidence };
    });
  }
  answer(choice, via, citations = this.binding.intake && via !== 'project' ? [`decision:${this.question}`] : []) {
    return this.transaction(() => this.accept(choice, via, citations));
  }
  waitForOperator() {
    this.db.prepare(`INSERT INTO intake_waiters VALUES (?, ?, ?)
      ON CONFLICT (decision_id) DO UPDATE SET pid = excluded.pid, seen_at = excluded.seen_at`)
      .run(this.row().id, process.pid, Date.now());
  }
  stopWaiting() {
    this.db.prepare('DELETE FROM intake_waiters WHERE decision_id = ? AND pid = ?').run(this.row().id, process.pid);
  }
  answerFromDashboard(choice) {
    return this.transaction(() => {
      const row = this.row();
      if (!row.active) return null;
      if (!row.choice && !this.db.prepare('SELECT 1 FROM intake_waiters WHERE decision_id = ? AND seen_at > ?')
        .get(row.id, Date.now() - WAIT_MS)) return null;
      return this.accept(choice, 'panel', [`decision:${this.question}`]);
    });
  }
  accept(choice, via, citations) {
    if (!this.choices.some(option => option.id === choice) || !['chat', 'panel', 'project'].includes(via))
      throw new Error('Invalid declared choice or transport');
    const row = this.row();
    const bound = this.intakeStatus(row.id);
    if (row.choice) return { ...this.status(), accepted: false };
    if (!row.active) throw new Error('This pending question is stale');
    if (this.binding.intake && via !== 'project' && !bound.ready)
      throw new Error('Project discovery has not opened an operator decision');
    const result = this.db.prepare(`UPDATE decisions SET choice = ?, via = ?, accepted_at = ?
      WHERE id = ? AND choice IS NULL`).run(choice, via, new Date().toISOString(), row.id);
    if (result.changes && this.binding.intake) {
      if (!Array.isArray(citations) || citations.some(item => typeof item !== 'string'))
        throw new Error('Invalid citations');
      const sources = [...new Set([...bound.citations, ...citations])];
      this.db.prepare('UPDATE intake_bindings SET citations = ? WHERE decision_id = ?')
        .run(JSON.stringify(sources), row.id);
    }
    return { ...this.status(), accepted: Boolean(result.changes) };
  }
  apply(reconcile) {
    return this.transaction(() => {
      const row = this.row();
      if (!row.choice) throw new Error('Cannot apply a pending decision');
      const current = this.status();
      if (this.binding.intake && typeof reconcile !== 'function')
        throw new Error('Intake decisions require a spec reconciliation writer');
      // The write and acknowledgement share this lock. A lost process rolls back
      // only the acknowledgement: reconciliation recognizes its durable file edit.
      const effect = reconcile ? reconcile(current) : null;
      if (effect && typeof effect.then === 'function') throw new Error('Reconciliation must be synchronous');
      const inserted = this.db.prepare(`INSERT OR IGNORE INTO effects
        (decision_id, choice, applied_at) VALUES (?, ?, ?)`).run(row.id, row.choice, new Date().toISOString());
      return { ...this.status(), applied: Boolean(inserted.changes),
        effect: effect ?? `Ukázková změna zaznamenána: ${row.choice}` };
    });
  }
  close() { this.db.close(); }
}

// Read the same ledger as the worker. The time-bound waiter keeps interrupted
// or abandoned sessions from becoming permanent actionable cards.
function dashboardRows(worktree, kind, dbPath, token) {
  const db = new DatabaseSync(dbPath, { readOnly: true });
  try {
    if (!db.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'intake_waiters'").get()) return [];
    return db.prepare(`SELECT d.token, d.session, d.question, d.choice, d.via,
      i.intake, i.ref, i.spec, i.citations, e.applied_at AS applied
      FROM active_questions a
      JOIN decisions d USING (worktree, session, question)
      JOIN intake_bindings i ON i.decision_id = d.id
      LEFT JOIN intake_waiters w ON w.decision_id = d.id
      LEFT JOIN effects e ON e.decision_id = d.id
      WHERE a.worktree = ? AND i.ready = 1 AND (? IS NULL OR d.token = ?)
        AND ((d.choice IS NULL AND w.seen_at > ?)
          OR (d.via IN ('chat', 'panel') AND coalesce(e.applied_at, d.accepted_at) >= ?))
      ORDER BY d.choice IS NOT NULL, d.id DESC`)
      .all(worktree, token, token, Date.now() - WAIT_MS, new Date(Date.now() - RECEIPT_MS).toISOString())
      .map(row => ({ ...row, citations: JSON.parse(row.citations), db: dbPath, kind, worktree }));
  } finally { db.close(); }
}

function dashboardCard(row) {
  return { token: row.token, ref: row.ref, session: row.session, prompt: row.kind === 'form' ? formPrompt : prompt,
    choices: choicesFor(row.kind), choice: row.choice, via: row.via, applied: Boolean(row.applied),
    citations: row.citations };
}

function dashboardIntakeDecisions(worktree, token = null) {
  return ['csv', 'form'].flatMap(kind => {
    const db = intakeDatabase(worktree, kind);
    return db ? dashboardRows(worktree, kind, db, token) : [];
  });
}

export function dashboardIntakeCards(worktree) {
  return dashboardIntakeDecisions(worktree).map(dashboardCard);
}

export function answerDashboardIntake(worktree, token, choice) {
  if (!/^[a-f0-9]{64}$/.test(token)) return null;
  const rows = dashboardIntakeDecisions(worktree, token);
  if (rows.length !== 1) return null;
  const broker = new DecisionBroker(rows[0]);
  try {
    const result = broker.answerFromDashboard(choice);
    return result ? dashboardCard({ ...result, applied: result.effects > 0 }) : null;
  } finally { broker.close(); }
}

function publicStatus(value) {
  const { token, ...safe } = value;
  return safe;
}
function json(response, code, value) {
  response.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8' });
  response.end(JSON.stringify(value));
}
export async function readChoice(request) {
  if (request.headers['content-type'] !== 'application/json') throw new Error('Expected application/json');
  let body = '', bytes = 0;
  for await (const chunk of request) {
    bytes += chunk.length;
    if (bytes > 1024) throw new Error('Request is too large');
    body += chunk.toString('utf8');
  }
  const value = JSON.parse(body);
  if (!value || Array.isArray(value) || typeof value !== 'object' ||
    Object.keys(value).length !== 1 || !Object.hasOwn(value, 'choice')) throw new Error('Expected only choice');
  return value.choice;
}

// In-process host adapters use the same server as the CLI; no detached child or
// native client permissions are needed. The capability is emitted only locally.
export async function serve({ port = 0, ...binding }) {
  validatePort(port);
  const broker = new DecisionBroker(binding);
  let current;
  try { current = broker.status(); }
  catch (error) { broker.close(); throw error; }
  const basePath = `/d/${current.token}`;
  const template = readFileSync(new URL('./csv-panel.html', import.meta.url), 'utf8');
  let origin;
  const server = createServer(async (request, response) => {
    response.setHeader('Cache-Control', 'no-store');
    response.setHeader('Referrer-Policy', 'no-referrer');
    response.setHeader('X-Content-Type-Options', 'nosniff');
    response.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
    const navigation = request.method === 'GET' && request.url === basePath &&
      request.headers['sec-fetch-mode'] === 'navigate' && request.headers['sec-fetch-dest'] === 'document';
    if (request.socket.remoteAddress !== '127.0.0.1' || request.headers.host !== new URL(origin).host ||
      (request.headers.origin && request.headers.origin !== origin) || (request.headers['sec-fetch-site'] === 'cross-site' && !navigation)) {
      json(response, 403, { error: 'Local same-origin access required' }); return;
    }
    const path = request.url;
    if (![basePath, `${basePath}/status`, `${basePath}/answer`].includes(path)) {
      json(response, 404, { error: 'Not found' }); return;
    }
    try {
      if (request.method === 'GET' && path === basePath) {
        const nonce = randomBytes(24).toString('base64');
        response.setHeader('Content-Security-Policy', `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'`);
        response.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        response.end(template.replaceAll('__NONCE__', nonce));
      } else if (request.method === 'GET' && path === `${basePath}/status`) {
        json(response, 200, publicStatus(broker.status()));
      } else if (request.method === 'POST' && path === `${basePath}/answer`) {
        if (request.headers.origin !== origin) { json(response, 403, { error: 'Same origin required' }); return; }
        const choice = await readChoice(request);
        json(response, 200, publicStatus(broker.answer(choice, 'panel')));
      } else { json(response, 405, { error: 'Method not allowed' }); }
    } catch (error) { json(response, 400, { error: error.message }); }
  });
  server.requestTimeout = 5000;
  server.headersTimeout = 5000;
  try {
    await new Promise((accept, reject) => {
      server.once('error', reject);
      server.listen(port, '127.0.0.1', accept);
    });
  } catch (error) { broker.close(); throw error; }
  const actualPort = server.address().port;
  origin = `http://127.0.0.1:${actualPort}`;
  let closing;
  function close() {
    closing ??= new Promise((accept, reject) => {
      server.close(error => { broker.close(); error ? reject(error) : accept(); });
      server.closeAllConnections();
    });
    return closing;
  }
  return { server, url: `${origin}${basePath}`, port: actualPort, close };
}

function parse(argv) {
  const [command, ...args] = argv;
  const allowed = {
    open: [], status: [], answer: ['choice', 'via'], apply: [], wait: [], serve: ['port']
  };
  if (!Object.hasOwn(allowed, command ?? '')) throw new Error('Expected open, status, answer, apply, wait or serve');
  const options = {};
  for (let i = 0; i < args.length; i += 2) {
    const key = args[i].slice(2), value = args[i + 1];
    if (!args[i].startsWith('--') || !['db', 'session', 'question', ...allowed[command]].includes(key) ||
      Object.hasOwn(options, key) || !value || value.startsWith('--')) throw new Error('Invalid or duplicate option');
    options[key] = value;
  }
  validateBinding(options);
  if (command === 'answer' && (options.via !== 'chat' || !choices.some(option => option.id === options.choice)))
    throw new Error('answer requires --choice atomic|partial --via chat');
  if (command === 'serve') {
    if (options.port !== undefined && !/^\d{1,5}$/.test(options.port)) throw new Error('Invalid port');
    options.port = options.port === undefined ? 0 : Number(options.port);
    validatePort(options.port);
  }
  return { command, options };
}
export async function brokerMain() {
  const { command, options } = parse(process.argv.slice(2));
  if (command === 'serve') {
    const serving = await serve(options);
    process.stdout.write(`${JSON.stringify({ session: options.session, question: options.question,
      port: serving.port, url: serving.url })}\n`);
    const stop = () => { serving.close().catch(error => { process.stderr.write(`${error.message}\n`); process.exitCode = 1; }); };
    process.once('SIGINT', stop);
    process.once('SIGTERM', stop);
    return;
  }
  const broker = new DecisionBroker(options);
  try {
    let value;
    if (command === 'wait') {
      do { value = broker.status(); if (!value.choice) {
        if (!value.active) throw new Error('This pending question is stale');
        await delay(100);
      } } while (!value.choice);
    } else value = command === 'answer' ? broker.answer(options.choice, options.via) : broker[command]();
    process.stdout.write(`${JSON.stringify(value)}\n`);
  } finally { broker.close(); }
}
export function realOrResolve(file) {
  try { return realpathSync(file); } catch { return resolve(file); }
}

if (process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url))) {
  brokerMain().catch(error => { process.stderr.write(`${JSON.stringify({ error: error.message })}\n`); process.exitCode = 1; });
}

import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { DatabaseSync } from 'node:sqlite';
import { mkdtemp, mkdir, writeFile, readFile, realpath, rm, readdir, access, cp } from 'node:fs/promises';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';

const root = fileURLToPath(new URL('../../', import.meta.url));
const cliPath = join(root, '.aai/scripts/intake-csv.mjs');
const ref = 'csv-intake-decision';
const intake = `docs/issues/CHANGE-DRAFT-${ref}.md`;
const spec = `docs/specs/SPEC-DRAFT-spec-${ref}.md`;
const policyDoc = ['docs', 'requirements', 'csv-import.md'].join('/');
const marker = '<!-- AAI:CSV-ROW-POLICY v1';
const atomic = 'CSV import must reject the entire batch if any row is invalid.';
const partial = 'CSV import must import every valid row and report each invalid row.';
const importer = `// CSV import implementation, exercised with real batches below.
export function importCsv(csv, policy) {
  const rows = csv.trim().split(/\\r?\\n/).slice(1).map((line, i) => {
    const [id, quantity] = line.split(',');
    return { id, quantity: Number(quantity), line: i + 2 };
  });
  const rejected = rows.filter(row => !row.id || !Number.isInteger(row.quantity) || row.quantity <= 0);
  const imported = policy === 'atomic' && rejected.length ? [] : rows.filter(row => !rejected.includes(row));
  return { imported, rejected };
}
`;

async function put(f, path, text) {
  await mkdir(dirname(join(f.dir, path)), { recursive: true });
  await writeFile(join(f.dir, path), text);
}
async function exists(path) { try { await access(path); return true; } catch { return false; } }
async function fixture(t, name, form = false) {
  const f = { dir: await mkdtemp(join(tmpdir(), `aai-intake-${name}-`)), session: `original-${name}`, children: [],
    ref, intake, spec, cliPath };
  t.after(async () => {
    for (const w of f.children) if (w.child.exitCode === null && w.child.signalCode === null) w.child.kill('SIGKILL');
    await Promise.all(f.children.map(w => w.done));
    await rm(f.dir, { recursive: true, force: true });
  });
  if (form) {
    f.ref = 'contact-form'; f.intake = 'docs/issues/CHANGE-DRAFT-contact-form.md';
    f.spec = 'docs/specs/SPEC-DRAFT-spec-contact-form.md'; f.cliPath = join(root, '.aai/scripts/intake-form.mjs');
  }
  const request = form ? '# Contact form\n\nDefine what happens when the same contact form submission is retried.'
    : '# CSV import\n\nResolve how CSV imports handle row errors.';
  await put(f, f.intake, `---\nid: ${f.ref}\ntype: change\nnumber: null\nstatus: draft\nlinks:\n  pr: []\n  commits: []\n---\n\n${request}\n`);
  if (form) return f;
  await put(f, 'src/csv-import.mjs', importer);
  await put(f, 'valid.csv', 'id,quantity\na,1\nb,2\nc,3\n');
  await put(f, 'single-invalid.csv', 'id,quantity\na,1\nb,0\nc,3\n');
  await put(f, 'mixed.csv', 'id,quantity\na,1\nb,broken\nc,3\nd,1.5\n');
  // This fixture importer reads the delivered draft, never a test-supplied choice.
  await put(f, 'import-batch.mjs', `import { readFileSync, writeFileSync } from 'node:fs';
import { importCsv } from './src/csv-import.mjs';
const draft = readFileSync(${JSON.stringify(spec)}, 'utf8');
const policy = draft.match(/^CSV row-error policy: (atomic|partial)$/m)?.[1];
if (!policy) throw new Error('Draft has no resolved CSV policy');
const [file, inventory] = process.argv.slice(2);
const result = importCsv(readFileSync(file, 'utf8'), policy);
if (result.imported.length) {
  const existing = JSON.parse(readFileSync(inventory, 'utf8'));
  const added = result.imported.map(({ id, quantity }) => [id, quantity]);
  writeFileSync(inventory, JSON.stringify([...existing, ...added]));
}
console.log(JSON.stringify(result));
`);
  t.diagnostic(`fixture=${f.dir}; session=${f.session}; ref=${ref}; spec=${spec}`);
  return f;
}
function start(f, command, options = [], env = {}) {
  const child = spawn(process.execPath, [f.cliPath, command, '--intake', f.intake, '--session', f.session, ...options], {
    cwd: f.dir, env: { ...process.env, ...env }, stdio: ['ignore', 'pipe', 'pipe']
  });
  const w = { child, lines: [], out: '', err: '', closed: false };
  let buffer = '';
  child.stdout.on('data', data => {
    w.out += data; buffer += data;
    while (buffer.includes('\n')) {
      const end = buffer.indexOf('\n');
      const line = buffer.slice(0, end); buffer = buffer.slice(end + 1);
      if (line.trim()) w.lines.push(JSON.parse(line));
    }
  });
  child.stderr.on('data', data => { w.err += data; });
  w.done = new Promise((resolve, reject) => {
    child.once('error', reject);
    child.once('close', (code, signal) => { w.closed = true; w.code = code; w.signal = signal; resolve(w); });
  });
  f.children.push(w);
  return w;
}
async function message(w, predicate) {
  const limit = Date.now() + 12000;
  while (Date.now() < limit) {
    const found = w.lines.find(predicate);
    if (found) return found;
    assert.equal(w.closed, false, `Worker exited ${w.code}/${w.signal}: ${w.err}\n${w.out}`);
    await delay(20);
  }
  throw new Error(`Worker output timeout: ${w.err}\n${w.out}`);
}
async function finish(w, expected = 0) {
  const timer = setTimeout(() => w.child.kill('SIGKILL'), 15000);
  try { await w.done; } finally { clearTimeout(timer); }
  assert.equal(w.code, expected, `${w.signal ?? ''}: ${w.err}\n${w.out}`);
  return w.lines.at(-1);
}
async function cli(f, command, options = [], expected = 0) { return finish(start(f, command, options), expected); }
async function panel(url, choice) {
  const response = await fetch(`${url}/answer`, { method: 'POST', headers: {
    Origin: new URL(url).origin, 'Content-Type': 'application/json'
  }, body: JSON.stringify({ choice }) });
  assert.equal(response.status, 200);
  return response.json();
}
async function checkMenu(pending, expected) {
  assert.deepEqual(pending.choices.map(option => option.id), expected);
  assert.deepEqual(pending.choices.filter(option => option.recommended).map(option => option.id), [expected[0]]);
  assert.ok(pending.choices.every(option => option.label && option.detail));
  if (pending.url) {
    const response = await fetch(`${pending.url}/status`);
    assert.equal(response.status, 200);
    const panelStatus = await response.json();
    assert.equal(panelStatus.question, pending.question);
    assert.deepEqual(panelStatus.choices, pending.choices);
  }
}
async function readSpec(f) { return readFile(join(f.dir, f.spec), 'utf8'); }
function assertRule(raw, choice) {
  assert.equal(raw.split(marker).length - 1, 1, 'one bounded rule in the actual draft');
  assert.match(raw, new RegExp(`^CSV row-error policy: ${choice}$`, 'm'));
  assert.match(raw, /An all-valid CSV batch SHALL import every row exactly once/);
}
function binding(value, f) {
  assert.equal(value.ref, f.ref);
  assert.equal(value.spec, f.spec);
  assert.equal(value.intake, f.intake);
  assert.equal(value.session, f.session);
}
async function batches(t, f, policy) {
  const baseline = [['existing', 7]];
  const validSubset = policy === 'atomic' ? [] : [['a', 1], ['c', 3]];
  const cases = [
    { file: 'valid.csv', stored: [['a', 1], ['b', 2], ['c', 3]], rejected: [] },
    { file: 'single-invalid.csv', stored: validSubset, rejected: [3] },
    { file: 'mixed.csv', stored: validSubset, rejected: [3, 5] },
  ];
  for (const { file, stored, rejected } of cases) {
    await put(f, 'inventory.json', JSON.stringify(baseline));
    const result = spawnSync(process.execPath, ['import-batch.mjs', file, 'inventory.json'], {
      cwd: f.dir, encoding: 'utf8'
    });
    assert.equal(result.status, 0, result.stderr);
    const value = JSON.parse(result.stdout);
    assert.deepEqual(value.rejected.map(row => row.line), rejected, `${file}: rejected row numbers`);
    const inventory = JSON.parse(await readFile(join(f.dir, 'inventory.json'), 'utf8'));
    assert.deepEqual(inventory, [...baseline, ...stored], `${file}: stored inventory`);
    t.diagnostic(`choice=${policy}; batch=${file}; added=${stored.length}; rejected lines=${rejected.join(',') || 'none'}`);
  }
}

test('TEST-001: project evidence resolves atomic imports without a question', { timeout: 30000 }, async t => {
  for (const name of ['three-sources', 'requirement-only']) {
    const f = await fixture(t, name);
    await put(f, policyDoc, `# CSV import\n\n${atomic}\n`);
    await put(f, 'README.md', '# CSV imports\n\nSupplier CSV import policy: partial\n\n## Supplier CSV import\n\n### Row handling\n\nCSV import policy: partial\n');
    const evidence = [];
    const citations = [`${policyDoc}:3`];
    if (name === 'three-sources') {
      await put(f, 'src/csv-import.mjs', `// ${atomic}\n${importer}`);
      await put(f, 'tests/csv-import.test.mjs', `// CSV import regression: ${atomic}\nimport assert from 'node:assert/strict';\nimport { importCsv } from '../src/csv-import.mjs';\nassert.equal(importCsv('id,quantity\\na,1\\nb,bad', 'atomic').imported.length, 0);\n`);
      for (const citation of ['src/csv-import.mjs:1', 'tests/csv-import.test.mjs:1']) {
        evidence.push('--evidence', `atomic:${citation}`); citations.push(citation);
      }
      const check = spawnSync(process.execPath, ['tests/csv-import.test.mjs'], { cwd: f.dir, encoding: 'utf8' });
      assert.equal(check.status, 0, check.stderr);
    } else await rm(join(f.dir, 'src'), { recursive: true });
    const worker = start(f, 'run', evidence);
    const result = await finish(worker);
    assert.equal(worker.lines.some(line => line.waiting), false, 'no row-error question');
    assert.equal(result.choice, 'atomic'); assert.equal(result.via, 'project');
    assert.deepEqual(result.citations, citations.sort()); binding(result, f);
    const raw = await readSpec(f); assertRule(raw, 'atomic');
    for (const citation of citations) assert.ok(raw.includes(citation));
    if (name === 'requirement-only') await put(f, 'src/csv-import.mjs', importer);
    t.diagnostic(`policy source=${result.citations.join(',')}; actual spec=${raw}`);
    await batches(t, f, 'atomic');
    assert.equal((await cli(f, 'status')).status, 'applied');
  }
});

test('TEST-010: applicable repository instructions resolve each profile before any menu', { timeout: 30000 }, async t => {
  const cases = [
    { name: 'csv', form: false, rule: atomic, example: partial, choice: 'atomic' },
    { name: 'form', form: true, rule: 'Repeated contact form submissions with the same submission key and identical payload return the original result.',
      example: 'Form resubmission policy: reject', choice: 'reuse' },
  ];
  for (const { name, form, rule, example, choice } of cases) {
    const f = await fixture(t, `instructions-${name}`, form);
    await put(f, 'AGENTS.md', `# Project rules\n\n${rule}\n\n## Examples\n\n${example}\n\n## Historical behavior\n\n${example}\n`);
    const worker = start(f, 'run');
    const result = await finish(worker);
    assert.equal(worker.lines.some(line => line.waiting), false);
    assert.equal(result.choice, choice);
    assert.equal(result.via, 'project');
    assert.deepEqual(result.citations, ['AGENTS.md:3']);
    assert.equal(result.next, 'planning');
  }
});

test('TEST-012: bare retired sections do not create a form policy conflict', { timeout: 30000 }, async t => {
  const f = await fixture(t, 'bare-retired-form', true);
  await put(f, 'AGENTS.md', [
    '# Project rules',
    '',
    '## Deprecated',
    'Form resubmission policy: reject',
    '',
    '## Legacy',
    'Form resubmission policy: reject',
    '',
    '## Superseded',
    'Form resubmission policy: reject',
    '',
    '## Deprecated ##',
    'Form resubmission policy: reject',
    '',
    '  ## Legacy',
    'Form resubmission policy: reject',
    '',
    '## Current behavior',
    'Form resubmission policy: reuse',
  ].join('\n') + '\n');
  const worker = start(f, 'run');
  const decision = await message(worker, receipt => receipt.waiting || receipt.next === 'planning');
  assert.equal(decision.waiting, false, JSON.stringify(decision.citations));
  assert.equal(decision.choice, 'reuse');
  assert.equal(decision.via, 'project');
  assert.deepEqual(decision.citations, ['AGENTS.md:19']);
  await finish(worker);
});

test('TEST-011: the router and direct intake types use one evidence-first policy', async () => {
  const aai = join(root, '.aai');
  const common = await readFile(join(aai, 'INTAKE_COMMON.md'), 'utf8');
  assert.match(common, /## PROJECT RULES FIRST \(before any intake question\)/);
  assert.match(common, /One current, applicable source suffices/);
  assert.match(common, /For a blocking decision, send one menu/);
  assert.match(common, /When the request already makes the choice,[\s\S]*?use ordinary Planning\. Run the resolver below only when the[\s\S]*?choice still needs to be established/);
  const router = await readFile(join(aai, 'SKILL_INTAKE.prompt.md'), 'utf8');
  assert.match(router, /STEP 2 — EXECUTE INTAKE[\s\S]*?Apply PROJECT RULES FIRST/);
  const prompts = (await readdir(aai)).filter(name => /^INTAKE_.*\.prompt\.md$/.test(name));
  assert.equal(prompts.length, 8);
  for (const name of prompts) {
    const prompt = await readFile(join(aai, name), 'utf8');
    assert.match(prompt, /CAPTURE CHECKLIST \(apply PROJECT RULES FIRST before asking\)/, name);
    assert.doesNotMatch(prompt, /^(?:\d+\) Ask|BEGIN with)/m, name);
  }
});

test('TEST-013: Planning and Validation select risk-based checks', async () => {
  const [planning, validation, template] = await Promise.all([
    '.aai/PLANNING.prompt.md', '.aai/VALIDATION.prompt.md', '.aai/templates/SPEC_TEMPLATE.md'
  ].map(path => readFile(join(root, path), 'utf8')));
  assert.match(planning, /failure impact and likelihood/);
  assert.match(planning, /one representative\s+per equivalent input class/);
  assert.match(planning, /nearest valid and invalid sides of a boundary in value, count, or/);
  assert.match(validation, /material invalid or boundary outcome/);
  assert.match(validation, /same input class and effect/);
  assert.match(validation, /stored state when a write can be lost, duplicated, or corrupted/);
  assert.match(template, /observable response or state/);
  assert.match(template, /material gaps as residual risks/);
});

test('TEST-002: contradictory sources leave one unresolved decision', { timeout: 30000 }, async t => {
  const f = await fixture(t, 'conflict');
  const specification = ['docs', 'specs', 'SPEC-9876-spec-csv-import.md'].join('/');
  await put(f, specification, `---\nid: spec-csv-import\ntype: spec\nnumber: 9876\nstatus: done\n---\n\n# CSV import\n\nSPEC-FROZEN: true\n\n${atomic}\n`);
  await put(f, 'src/csv-import.mjs', `// ${partial}\n${importer}`);
  const worker = start(f, 'run', ['--evidence', 'partial:src/csv-import.mjs:1']);
  const pending = await message(worker, line => line.waiting);
  assert.equal(pending.conflict, true);
  await checkMenu(pending, ['atomic', 'partial']);
  assert.deepEqual(pending.citations, [`${specification}:12`, 'src/csv-import.mjs:1']);
  assert.equal(await exists(join(f.dir, spec)), false, 'no silent rule before the answer');
  const repeated = await cli(f, 'status');
  assert.equal(repeated.question, pending.question); assert.equal(repeated.choice, null);
  t.diagnostic(`conflicting sources=${pending.citations.join(',')}; question=${pending.question}`);
  await cli(f, 'answer', ['--choice', 'partial']);
  assert.equal((await finish(worker)).choice, 'partial');
});

test('TEST-008: canonical PRD policy wins and commented alternatives are ignored', { timeout: 30000 }, async t => {
  const f = await fixture(t, 'numbered-prd');
  const requirement = ['docs', 'requirements', 'PRD-9876-csv-import.md'].join('/');
  const request = await readFile(join(f.dir, f.intake), 'utf8');
  await put(f, f.intake, request.replace('# CSV import', '# Proposal CSV import'));
  await put(f, requirement, `---\nid: csv-import\ntype: requirement\nnumber: 9876\nstatus: accepted\n---\n\n# Proposal CSV import\n\n<!--\n${partial}\n-->\n${atomic}\n`);
  const worker = start(f, 'run');
  const result = await finish(worker);
  assert.equal(worker.lines.some(line => line.waiting), false);
  assert.equal(result.choice, 'atomic');
  assert.deepEqual(result.citations, [`${requirement}:13`]);
});

test('TEST-009: named policy that contradicts its prose opens a decision', { timeout: 30000 }, async t => {
  const f = await fixture(t, 'same-line-conflict');
  await put(f, policyDoc, `# CSV import\n\nCSV row-error policy: atomic. ${partial}\n`);
  const worker = start(f, 'run');
  const pending = await message(worker, line => line.waiting);
  assert.equal(pending.conflict, true);
  assert.deepEqual(pending.citations, [`${policyDoc}:3`]);
  await cli(f, 'answer', ['--choice', 'partial']);
  await finish(worker);
});

test('TEST-003: original chat and panel each win and competing answers share the winner', { timeout: 30000 }, async t => {
  for (const origin of ['chat', 'panel']) {
    const f = await fixture(t, `missing-${origin}`);
    await cli(f, 'answer', ['--choice', 'partial'], 1);
    const worker = start(f, 'run');
    const pending = await message(worker, line => line.waiting);
    binding(pending, f); assert.equal(pending.conflict, false);
    await checkMenu(pending, ['atomic', 'partial']);
    const first = origin === 'chat' ? await cli(f, 'answer', ['--choice', 'partial']) : await panel(pending.url, 'partial');
    assert.equal(first.accepted, true); assert.equal(first.via, origin);
    // Both deliveries begin together while the original worker is still alive.
    const [chat, web] = await Promise.all([
      cli(f, 'answer', ['--choice', 'atomic']), panel(pending.url, 'atomic')
    ]);
    for (const loser of [chat, web]) {
      assert.equal(loser.choice, 'partial'); assert.equal(loser.accepted, false);
      assert.equal(loser.question, pending.question); binding(loser, f);
    }
    const result = await finish(worker);
    binding(result, f); assert.equal(result.via, origin); assert.equal(result.next, 'planning');
    assert.equal(worker.lines.filter(line => line.waiting).length, 1);
    const raw = await readSpec(f); assertRule(raw, 'partial');
    assert.ok(raw.includes(`decision:${pending.question}`));
    await batches(t, f, 'partial');
    assert.equal((await cli(f, 'run')).question, pending.question, 'replay does not ask again');
  }
  const f = await fixture(t, 'live-race');
  const worker = start(f, 'run');
  const pending = await message(worker, line => line.waiting);
  const [chat, web] = await Promise.all([cli(f, 'answer', ['--choice', 'partial']), panel(pending.url, 'atomic')]);
  assert.equal(Number(chat.accepted) + Number(web.accepted), 1);
  assert.equal(chat.choice, web.choice);
  assertRule(await readAfter(worker, f), chat.choice);
});
async function readAfter(worker, f) { await finish(worker); return readSpec(f); }

async function crashPreload(f, phase) {
  const file = join(f.dir, `crash-${phase}.mjs`);
  const signalFile = join(f.dir, `paused-${phase}`);
  const imports = `import fs from 'node:fs';\nimport { syncBuiltinESMExports } from 'node:module';\n`;
  const pause = `function pause() {\n  try { fs.writeFileSync(${JSON.stringify(signalFile)}, String(process.pid), {flag:'wx'}); }\n  catch (error) { if (error.code === 'EEXIST') return; throw error; }\n  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0);\n}\n`;
  const destination = join(await realpath(f.dir), f.spec);
  const hook = phase === 'accepted'
    ? `import { DecisionBroker } from ${JSON.stringify(pathToFileURL(join(root, '.aai/scripts/lib/csv-broker.mjs')).href)};\nconst apply = DecisionBroker.prototype.apply;\nDecisionBroker.prototype.apply = function (...args) { pause(); return apply.apply(this, args); };\n`
    : `for (const name of ['renameSync', 'linkSync']) {\n const publish = fs[name];\n fs[name] = function (from, to) {\n  const result = publish.call(this, from, to);\n  if (String(to) === ${JSON.stringify(destination)}) pause();\n  return result;\n };\n}\nsyncBuiltinESMExports();\n`;
  await writeFile(file, imports + pause + hook);
  return { env: { NODE_OPTIONS: `--import=${pathToFileURL(file).href}` }, signalFile };
}
async function checkpointReached(worker, checkpoint) {
  const until = Date.now() + 12000;
  while (!(await exists(checkpoint.signalFile))) {
    assert.equal(worker.closed, false, `Worker exited ${worker.code}/${worker.signal}: ${worker.err}\n${worker.out}`);
    assert.ok(Date.now() < until, `Crash checkpoint not reached: ${worker.err}`);
    await delay(20);
  }
}
async function killAt(t, worker, checkpoint) {
  await checkpointReached(worker, checkpoint);
  const pid = Number(await readFile(checkpoint.signalFile, 'utf8'));
  assert.ok(Number.isInteger(pid) && pid > 0);
  assert.notEqual(pid, worker.child.pid, 'the foreground supervisor survives the worker loss');
  process.kill(pid, 'SIGKILL');
  t.diagnostic(`real SIGKILL pid=${pid}; checkpoint=${checkpoint.signalFile}`);
}

test('TEST-004: SIGKILL after saved answer recovers its choice before spec write', { timeout: 30000 }, async t => {
  const f = await fixture(t, 'accepted-crash');
  const checkpoint = await crashPreload(f, 'accepted');
  const worker = start(f, 'run', [], checkpoint.env);
  const pending = await message(worker, line => line.waiting);
  await cli(f, 'answer', ['--choice', 'partial']);
  // The preload blocks apply only after the answer transaction has committed.
  // Wait for the accepted checkpoint before inspecting the pre-write boundary.
  await checkpointReached(worker, checkpoint);
  assert.equal(await exists(join(f.dir, spec)), false, 'accepted answer precedes the draft write');
  const accepted = await cli(f, 'status');
  assert.equal(accepted.choice, 'partial'); assert.equal(accepted.effects, 0);
  await killAt(t, worker, checkpoint);
  const resumed = await finish(worker);
  assert.match(worker.err, /resuming the original decision/);
  assert.equal(worker.lines.filter(line => line.waiting).length, 1);
  assert.equal(resumed.question, pending.question); binding(resumed, f);
  assert.equal(resumed.choice, 'partial'); assert.equal(resumed.effects, 1);
  assertRule(await readSpec(f), 'partial');
});

test('TEST-005: SIGKILL after spec rename, replay and protected draft bytes', { timeout: 30000 }, async t => {
  const f = await fixture(t, 'renamed-crash');
  const sentinel = `---\nid: spec-${ref}\ntype: spec\nnumber: null\nstatus: draft\nlinks:\n  requirement: ${intake}\n---\n\n# Existing draft\n\nSPEC-FROZEN: false\n\nUnrelated sentinel: café\r\n  exact whitespace\t\n`;
  await put(f, spec, sentinel);
  const checkpoint = await crashPreload(f, 'renamed');
  const worker = start(f, 'run', [], checkpoint.env);
  const pending = await message(worker, line => line.waiting);
  await panel(pending.url, 'partial');
  await checkpointReached(worker, checkpoint);
  const afterRename = await readSpec(f);
  assertRule(afterRename, 'partial'); assert.ok(afterRename.startsWith(sentinel));
  const beforeAck = await cli(f, 'status');
  assert.equal(beforeAck.choice, 'partial'); assert.equal(beforeAck.effects, 0, 'draft is durable before effect acknowledgement');
  await killAt(t, worker, checkpoint);
  const resumed = await finish(worker);
  assert.match(worker.err, /resuming the original decision/);
  assert.equal(worker.lines.filter(line => line.waiting).length, 1);
  assert.equal(resumed.effects, 1); assert.equal(resumed.question, pending.question);
  const deliveries = await Promise.all(Array.from({ length: 5 }, (_, i) =>
    cli(f, i % 2 ? 'answer' : 'run', i % 2 ? ['--choice', 'atomic'] : [])));
  for (const delivery of deliveries) { assert.equal(delivery.choice, 'partial'); assert.equal(delivery.effects, 1); }
  assert.equal(await readSpec(f), afterRename, 'replay preserves every draft byte');
  const edited = afterRename.replace('CSV row-error policy: partial', 'CSV row-error policy: atomic');
  await put(f, spec, edited);
  const manualWorker = start(f, 'run');
  await finish(manualWorker, 1);
  assert.match(manualWorker.err, /manually edited|duplicated/);
  assert.equal(await readSpec(f), edited, 'manual edit survives refusal');
  const frozen = afterRename.replace('SPEC-FROZEN: false', 'SPEC-FROZEN: true');
  await put(f, spec, frozen);
  assert.equal((await cli(f, 'run')).effect.written, false, 'retry after Planning freezes the applied rule is read-only');
  assert.equal(await readSpec(f), frozen);
  const changedFrozen = frozen.replace('CSV row-error policy: partial', 'CSV row-error policy: atomic');
  await put(f, spec, changedFrozen);
  const frozenWorker = start(f, 'run');
  await finish(frozenWorker, 1);
  assert.match(frozenWorker.err, /frozen|no longer a draft/);
  assert.equal(await readSpec(f), changedFrozen, 'frozen spec survives refusal');
});

test('TEST-006: actual intake entrypoint hands the same draft to ordinary Planning', { timeout: 30000 }, async t => {
  const f = await fixture(t, 'planning');
  await put(f, policyDoc, `# CSV import\n\n${atomic}\n`);
  const resolved = await cli(f, 'run'); binding(resolved, f);
  assert.equal(resolved.next, 'planning'); assertRule(await readSpec(f), 'atomic');
  await checkPlanning(t, f);
  const prompts = await Promise.all(['.aai/SKILL_INTAKE.prompt.md', '.aai/INTAKE_COMMON.md', '.aai/PLANNING.prompt.md'].map(path => readFile(join(root, path), 'utf8')));
  assert.ok(prompts.some(raw => raw.includes('intake-csv.mjs')));
  assert.match(prompts[2], /resolved intake rule/);
});

async function checkPlanning(t, f) {
  // Only the canonical state CLI initializes this disposable project's state.
  await cp(join(root, '.aai/templates/STATE_TEMPLATE.yaml'), join(f.dir, 'docs/ai/STATE.yaml'));
  await mkdir(join(f.dir, '.aai/workflow'), { recursive: true });
  await cp(join(root, '.aai/workflow/WORKFLOW.md'), join(f.dir, '.aai/workflow/WORKFLOW.md'));
  await put(f, 'docs/TECHNOLOGY.md', '# Technology\n\nNode.js, dependency-free application.\n');
  const env = { ...process.env }; delete env.AAI_ROLE;
  for (const args of [
    ['set-focus', '--type', 'intake_change', '--ref', f.ref, '--path', f.intake, '--spec-path', f.spec],
    ['set-phase', '--ref', f.ref, '--phase', 'planning', '--status', 'in_progress', '--spec-path', f.spec]
  ]) {
    const result = spawnSync(process.execPath, [join(root, '.aai/scripts/state.mjs'), ...args], { cwd: f.dir, env, encoding: 'utf8' });
    assert.equal(result.status, 0, result.stderr + result.stdout);
  }
  const dispatched = spawnSync(process.execPath, [join(root, '.aai/scripts/orchestration-dispatch.mjs')], { cwd: f.dir, env, encoding: 'utf8' });
  assert.equal(dispatched.status, 0, dispatched.stderr + dispatched.stdout);
  const next = JSON.parse(dispatched.stdout);
  assert.equal(next.role, 'Planning'); assert.equal(next.ref_id, f.ref);
  assert.ok(next.inputs.includes(f.spec)); assert.ok(next.inputs.includes(f.intake));
  assert.equal(next.state_summary.spec.path, f.spec); assert.equal(next.state_summary.spec.present, true);
  t.diagnostic(`ordinary dispatch role=${next.role}; ref=${next.ref_id}; inputs=${next.inputs.join(',')}`);
}

async function walk(dir) {
  const files = [];
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    if (entry.name === 'cache') continue;
    const path = join(dir, entry.name);
    if (entry.isDirectory()) files.push(...await walk(path));
    else if (entry.isFile()) files.push(relative(root, path).split('\\').join('/'));
  }
  return files;
}
function formPolicy(raw, choice) {
  assert.equal(raw.split('<!-- AAI:FORM-RESUBMISSION-POLICY v1').length - 1, 1);
  assert.match(raw, new RegExp(`^Form resubmission policy: ${choice}$`, 'm'));
}

async function exerciseForm(t, f, choice) {
  await put(f, 'submit.mjs', `import { DatabaseSync } from 'node:sqlite';
import { readFileSync } from 'node:fs';
const draft = readFileSync(${JSON.stringify(f.spec)}, 'utf8');
const policy = draft.match(/^Form resubmission policy: (reuse|reject)$/m)?.[1];
if (!policy) throw new Error('Specification has no form policy');
const db = new DatabaseSync('submissions.sqlite');
db.exec('CREATE TABLE IF NOT EXISTS submissions (id INTEGER PRIMARY KEY, key TEXT UNIQUE, payload TEXT NOT NULL)');
const [key, payload] = process.argv.slice(2);
const insert = db.prepare('INSERT OR IGNORE INTO submissions (key,payload) VALUES (?,?)').run(key,payload);
const record = db.prepare('SELECT * FROM submissions WHERE key=?').get(key);
const status = insert.changes ? 'created' : record.payload !== payload ? 'conflict' : policy === 'reuse' ? 'reused' : 'already-processed';
console.log(JSON.stringify({ status, id: record.id, count: db.prepare('SELECT count(*) n FROM submissions').get().n }));
db.close();
`);
  function submit(key, payload) {
    const outcome = spawnSync(process.execPath, ['submit.mjs', key, payload], { cwd: f.dir, encoding: 'utf8' });
    assert.equal(outcome.status, 0, outcome.stderr);
    return JSON.parse(outcome.stdout);
  }
  const first = submit('submission-1', 'text');
  const duplicate = submit('submission-1', 'text');
  const conflict = submit('submission-1', 'changed');
  const other = submit('submission-2', 'text');
  assert.deepEqual(first, { status: 'created', id: 1, count: 1 });
  assert.deepEqual(duplicate, { status: choice === 'reuse' ? 'reused' : 'already-processed', id: first.id, count: 1 });
  assert.deepEqual(conflict, { status: 'conflict', id: first.id, count: 1 });
  assert.deepEqual(other, { status: 'created', id: 2, count: 2 });
  const db = new DatabaseSync(join(f.dir, 'submissions.sqlite'), { readOnly: true });
  try {
    const stored = db.prepare('SELECT key, payload FROM submissions ORDER BY id').all();
    assert.deepEqual(stored.map(({ key, payload }) => [key, payload]), [
      ['submission-1', 'text'],
      ['submission-2', 'text'],
    ], 'the conflict cannot overwrite the original submission');
  } finally {
    db.close();
  }
  t.diagnostic(`form=${choice}; duplicate=${duplicate.status}; changed=${conflict.status}; counts ${first.count}/${duplicate.count}/${conflict.count}/${other.count}`);
}

test('TEST-101: project rule resolves repeat submissions without opening a question', { timeout: 30000 }, async t => {
  const f = await fixture(t, 'form-project', true);
  const evidence = ['docs', 'product', 'contact-form.md'].join('/');
  await put(f, 'docs/product/employee-contact-form.md', '# Employee contact form\n\nForm resubmission policy: reject\n');
  await put(f, evidence, '# Contact form\n\nRepeated contact form submissions with the same submission key and identical payload return the original result.\n');
  const worker = start(f, 'run');
  const result = await finish(worker);
  assert.equal(worker.lines.some(line => line.waiting), false);
  assert.equal(result.via, 'project'); assert.equal(result.choice, 'reuse');
  assert.deepEqual(result.citations, [`${evidence}:3`]); binding(result, f);
  formPolicy(await readSpec(f), 'reuse');
  assert.equal(result.next, 'planning');
  await checkPlanning(t, f);
  await exerciseForm(t, f, 'reuse');
});

for (const [origin, phase, choice] of [['chat', 'accepted', 'reuse'], ['panel', 'renamed', 'reject']]) {
  test(`TEST-10${origin === 'chat' ? 2 : 3}: ${origin} continuation survives a crash at ${phase}`, { timeout: 30000 }, async t => {
    const f = await fixture(t, `form-${origin}`, true);
    const checkpoint = await crashPreload(f, phase);
    const worker = start(f, 'run', [], checkpoint.env);
    const pending = await message(worker, line => line.waiting);
    await checkMenu(pending, ['reuse', 'reject']);
    assert.match(pending.prompt, /formulář|form/i);
    const answer = origin === 'chat' ? await cli(f, 'answer', ['--choice', choice]) : await panel(pending.url, choice);
    assert.equal(answer.accepted, true); assert.equal(answer.via, origin);
    await checkpointReached(worker, checkpoint);
    const written = await exists(join(f.dir, f.spec));
    assert.equal(written, phase === 'renamed');
    const before = written ? await readSpec(f) : null;
    assert.equal((await cli(f, 'status')).effects, 0);
    await killAt(t, worker, checkpoint);
    const result = await finish(worker); binding(result, f);
    assert.match(worker.err, /resuming the original decision/);
    assert.equal(worker.lines.filter(line => line.waiting).length, 1);
    assert.equal(result.question, pending.question); assert.equal(result.choice, choice);
    assert.equal(result.effects, 1); assert.equal(result.next, 'planning');
    const raw = await readSpec(f); formPolicy(raw, choice);
    if (before) assert.equal(raw, before, 'spec already written before interruption is byte-identical');
    assert.deepEqual(await readdir(join(f.dir, 'docs/specs')), [f.spec.split('/').at(-1)]);
    const runtimeFiles = await readdir(join(f.dir, 'docs/ai/live/form-intake'));
    assert.equal(runtimeFiles.some(file => file.endsWith('.stage')), false, 'recovery removes any private publication stage');
    const losingReply = await cli(f, 'answer', ['--choice', choice === 'reuse' ? 'reject' : 'reuse']);
    assert.equal(losingReply.choice, choice); assert.equal(losingReply.accepted, false);
    assert.equal((await cli(f, 'run')).effects, 1);
    assert.equal(await readSpec(f), raw);
    await checkPlanning(t, f);
    await exerciseForm(t, f, choice);
  });
}

test('TEST-007: layer profiles and measured CSV prompt growth stay accounted', async t => {
  const profiles = await readFile(join(root, '.aai/system/PROFILES.yaml'), 'utf8');
  const listed = [...profiles.matchAll(/^  - (\.aai\/[^\r\n]+)$/gm)].map(match => match[1]);
  for (const path of await walk(join(root, '.aai'))) assert.equal(listed.filter(item => item === path).length, 1, `profile classification: ${path}`);
  const ledger = await readFile(join(root, 'tests/skills/lib/prompt-diet-ledger.sh'), 'utf8');
  const entries = [...ledger.matchAll(/"(-?\d+) csv-intake-decision ([^"\n]+)"/g)];
  assert.equal(entries.length, 1, 'one measured CSV prompt growth entry');
  assert.match(entries[0][2], /a87bedab/);
  const snapshot = ledger.match(/# Snapshot against a87bedab[^\n]*\n((?:# [^\n]*\n)+)/)?.[1];
  assert.ok(snapshot, 'CSV ledger records the per-file byte measurements');
  let measured = 0;
  for (const file of ['INTAKE_CHANGE', 'INTAKE_PRD', 'PLANNING', 'SKILL_INTAKE', 'INTAKE_COMMON']) {
    const sizes = snapshot.match(new RegExp(`${file} (\\d+) -> (\\d+)`));
    assert.ok(sizes, `itemized ledger measurement: ${file}`);
    measured += Number(sizes[2]) - Number(sizes[1]);
  }
  assert.equal(Number(entries[0][1]), measured, 'CSV ledger credit equals measured prompt delta');
  const sum = spawnSync('bash', ['-c', 'source tests/skills/lib/prompt-diet-ledger.sh; printf "%s" "$JUSTIFIED_GROWTH_BYTES"'], { cwd: root, encoding: 'utf8' });
  assert.equal(sum.status, 0, sum.stderr);
  const diet = await readFile(join(root, 'tests/skills/test-aai-prompt-diet.sh'), 'utf8');
  assert.equal(Number(diet.match(/local want_growth=(\d+)/)?.[1]), Number(sum.stdout));
  t.diagnostic(`CSV counted corpus growth=${measured} bytes; TEST-012 checkpoint=${sum.stdout}`);
});

// Run the actual served script: assertions inspect its DOM effects, including
// delayed status responses arriving after the durable applied acknowledgement.
async function panelRenderer(html, url) {
  const { runInNewContext } = await import('node:vm');
  const elements = new Map();
  const element = key => {
    if (!elements.has(key)) elements.set(key, { textContent: '', hidden: false, disabled: true, dataset: {},
      addEventListener() {}, querySelector: child => element(`${key} ${child}`) });
    return elements.get(key);
  };
  const buttons = [element('button0'), element('button1')];
  const context = { document: { querySelector: element, querySelectorAll: () => buttons },
    location: new URL(url), setInterval: () => 1, clearInterval() {}, fetch: () => new Promise(() => {}) };
  runInNewContext(html.match(/<script[^>]*>([\s\S]*?)<\/script>/)[1] + '\nglobalThis.draw = render;', context);
  return { draw: context.draw, element, buttons };
}

test('workflow TEST-003: actual status routes render lookup, waiting, accepted, applied and historical bindings', { timeout: 30000 }, async t => {
  const { DecisionBroker, serve } = await import('../../.aai/scripts/lib/csv-broker.mjs');
  for (const form of [false, true]) {
    const f = await fixture(t, `progress-${form}`, form);
    const binding = { db: join(f.dir, 'progress.sqlite'), session: f.session, question: `${form ? 'form' : 'csv'}-${'a'.repeat(64)}`,
      intake: f.intake, ref: f.ref, spec: f.spec, ...(form ? { kind: 'form' } : {}) };
    const broker = new DecisionBroker(binding); broker.open();
    const server = await serve(binding);
    try {
      const page = await fetch(server.url);
      assert.match(page.headers.get('content-security-policy'), /nonce-/);
      const dom = await panelRenderer(await page.text(), server.url);
      const status = async () => { const response = await fetch(`${server.url}/status`); assert.equal(response.status, 200); return response.json(); };
      const lookup = await status(); dom.draw(lookup);
      assert.match(dom.element('#progress').textContent, /vyhledávání/);
      assert.equal(dom.element('#options').hidden, true);
      broker.resolveProject(() => ({ choice: null, conflict: false, citations: [] }));
      const waiting = await status(); dom.draw(waiting);
      assert.match(dom.element('#progress').textContent, /čekání na rozhodnutí/);
      assert.equal(dom.element('#options').hidden, false);
      assert.ok(dom.buttons.every(button => !button.disabled));
      const choice = form ? 'reuse' : 'partial';
      await panel(server.url, choice);
      const accepted = await status(); dom.draw(accepted);
      assert.equal(accepted.effects, 0); assert.match(dom.element('#progress').textContent, /zápis specifikace čeká/);
      const competing = broker.answer(form ? 'reject' : 'atomic', 'chat');
      assert.equal(competing.choice, choice); assert.equal(competing.via, 'panel');
      assert.match(dom.element('#result').textContent, /Zdroj: panel/);
      // Exercise the real specification writer before the broker acknowledges it.
      const writerUrl = pathToFileURL(join(root, '.aai/scripts/lib/csv-spec.mjs')).href;
      broker.apply(winner => {
        const code = `import { writeRule } from ${JSON.stringify(writerUrl)}; writeRule(JSON.parse(process.argv[1]), JSON.parse(process.argv[2]));`;
        const out = spawnSync(process.execPath, ['--input-type=module', '-e', code, JSON.stringify(binding), JSON.stringify(winner)], { cwd: f.dir, encoding: 'utf8' });
        assert.equal(out.status, 0, out.stderr);
      });
      assert.match(await readSpec(f), new RegExp(`${form ? 'Form resubmission' : 'CSV row-error'} policy: ${choice}`));
      const applied = await status(); dom.draw(applied);
      assert.equal(applied.effects, 1); assert.match(dom.element('#progress').textContent, /dokončen/);
      const final = dom.element('#result').textContent;
      dom.draw(accepted); dom.draw(waiting); dom.draw(lookup);
      assert.equal(dom.element('#result').textContent, final, 'late polls cannot downgrade applied output');
      const next = new DecisionBroker({ ...binding, question: 'new-question' }); next.open(); next.close();
      const historical = await status(); assert.equal(historical.active, false);
      const oldDom = await panelRenderer(await (await fetch(server.url)).text(), server.url); oldDom.draw(historical);
      assert.equal(oldDom.element('#options').hidden, true); assert.ok(oldDom.buttons.every(button => button.disabled));
      assert.match(oldDom.element('#result').textContent, /Přijato/);
    } finally { await server.close(); broker.close(); }
  }
});

test('live-reliability TEST-010: the panel shows the finished write after a failed read, and gives up in the end', async () => {
  const { runInNewContext } = await import('node:vm');
  const html = await readFile(join(root, '.aai/scripts/lib/csv-panel.html'), 'utf8');
  const status = { kind: 'csv', intake: 'docs/issues/CHANGE-DRAFT-x.md', ref: 'x', session: 's', question: 'q', prompt: 'Which?', phase: 'waiting', active: true, citations: [], via: 'panel', effects: 0, choice: 'partial',
    choices: [{ id: 'atomic', label: 'All', detail: '' }, { id: 'partial', label: 'Some', detail: '' }] };
  // Each reply is one status read: a value, or null for a failed request.
  const open = async replies => {
    const elements = new Map();
    const element = key => {
      if (!elements.has(key)) elements.set(key, { textContent: '', hidden: false, dataset: {}, addEventListener() {}, querySelector: child => element(`${key} ${child}`) });
      return elements.get(key);
    };
    let tick; let reads = 0;
    const settle = () => new Promise(resolve => setImmediate(resolve));
    runInNewContext(html.match(/<script[^>]*>([\s\S]*?)<\/script>/)[1], { document: { querySelector: element, querySelectorAll: () => [element('b0'), element('b1')] },
      location: { pathname: '/p' }, setInterval: handler => { tick = handler; return 1; }, clearInterval: () => { tick = null; },
      fetch: async () => { const value = replies(reads++); if (!value) throw new Error('offline'); return { ok: true, json: async () => value }; } });
    await settle();
    return { text: id => element(id).textContent, running: () => Boolean(tick), reads: () => reads, tick: async () => { await tick?.(); await settle(); } };
  };
  const page = await open(index => index === 0 ? status : index < 3 ? null : { ...status, effects: 1 });
  assert.match(page.text('#progress'), /zápis specifikace čeká/);
  for (let i = 0; i < 3; i++) await page.tick();
  assert.match(page.text('#progress'), /zápis specifikace dokončen/);
  assert.equal(page.running(), false, 'a confirmed write ends the reads');

  const lost = await open(index => index === 0 ? status : null);
  for (let i = 0; i < 39; i++) await lost.tick();
  assert.equal(lost.running(), true);
  assert.match(lost.text('#progress'), /zápis specifikace čeká/);
  for (let i = 0; i < 5; i++) await lost.tick();
  assert.equal(lost.running(), false, 'the page of an ended task does not read forever');
  assert.equal(lost.reads(), 41);
  assert.match(lost.text('#progress'), /původním chatu/);

  const flaky = await open(index => index % 30 === 0 ? status : null);
  for (let i = 0; i < 100; i++) await flaky.tick();
  assert.equal(flaky.running(), true, 'only failures in a row count');
});

test('project dashboard starts one assigned intake, accepts one answer and displays the resumed result', {
  timeout: 45000, skip: process.platform === 'win32' && 'fixture uses a POSIX executable Codex stand-in'
}, async t => {
  const f = await fixture(t, 'project-dashboard');
  const approved = 'approved-csv-rule';
  await put(f, `docs/issues/CHANGE-DRAFT-${approved}.md`, `---
id: ${approved}
type: change
number: null
status: draft
---
# Approved CSV rule
Apply the current CSV policy.
`);
  const occupied = createServer();
  await new Promise(resolve => occupied.listen(0, '127.0.0.1', resolve));
  const port = occupied.address().port;
  await new Promise(resolve => occupied.close(resolve));
  const origin = `http://127.0.0.1:${port}`;
  const scripts = join(f.dir, '.aai/scripts');
  await cp(join(root, '.aai/scripts'), scripts, { recursive: true });
  // The draft list reads the intake identity table that ships beside the scripts.
  await cp(join(root, '.aai/INTAKE_COMMON.md'), join(f.dir, '.aai/INTAKE_COMMON.md'));
  const bin = join(f.dir, 'bin');
  await mkdir(bin);
  const sessionId = 'c1103c26-77ed-4148-87cb-18e912beeeba';
  await writeFile(join(bin, 'codex'), `#!${process.execPath}
const fs = require('node:fs');
const resume = process.argv.includes('resume');
fs.appendFileSync('agent-turns.log', (resume ? 'resume' : 'start') + '\\n');
const emit = value => console.log(JSON.stringify(value));
emit({ type: 'thread.started', thread_id: ${JSON.stringify(sessionId)} });
emit({ type: 'item.completed', item: { type: 'agent_message', text: resume ? 'Pravidlo uloženo.' : 'CSV' } });
`, { mode: 0o700 });
  const child = spawn(process.execPath, [join(scripts, 'aai-live-serve.mjs'), '--port', String(port), '--no-live-status'], {
    cwd: f.dir, env: { ...process.env, PATH: `${bin}:${process.env.PATH}` }, stdio: ['ignore', 'pipe', 'pipe'],
  });
  const finished = new Promise(resolve => child.once('close', resolve));
  async function until(read, predicate) {
    for (let attempt = 0; attempt < 160; attempt++) {
      const value = await read();
      if (predicate(value)) return value;
      await delay(50);
    }
    assert.fail('Timed out waiting for the dashboard');
  }
  try {
    const html = await until(async () => {
      try { return await (await fetch(origin)).text(); } catch { return ''; }
    }, value => value.includes('Drafty a úlohy'));
    const capability = html.match(/data-capability="([a-f0-9]{64})"/)[1];
    const headers = { 'x-aai-live-token': capability };
    const get = async () => {
      const response = await fetch(`${origin}/project`, { headers });
      assert.equal(response.status, 200);
      return response.json();
    };
    const post = (route, body, requestOrigin = origin) => fetch(origin + route, {
      method: 'POST', headers: { ...headers, 'content-type': 'application/json', origin: requestOrigin },
      body: JSON.stringify(body),
    });
    const run = (view, ref = f.ref) => view.drafts.find(task => task.ref === ref).run;
    assert.equal((await fetch(`${origin}/project`)).status, 403);
    assert.equal((await post('/project/assign', { ref: f.ref, agent: 'codex' }, 'https://other.invalid')).status, 403);
    assert.equal((await post('/project/assign', { ref: f.ref, agent: 'terminal' })).status, 400);
    assert.equal((await post('/project/assign', { ref: '../other', agent: 'codex' })).status, 400);
    assert.equal((await post('/project/assign', { ref: f.ref, agent: 'codex' })).status, 202);
    assert.equal(run(await get()).state, 'assigned');
    const starts = await Promise.all([post('/project/start', { ref: f.ref }), post('/project/start', { ref: f.ref })]);
    assert.deepEqual(starts.map(response => response.status).sort(), [202, 409]);
    const before = await until(get, view => run(view)?.state === 'waiting' && view.decisions.length === 1);
    const decision = before.decisions[0];
    assert.equal(run(before).session, sessionId);
    assert.equal(decision.session, sessionId);
    assert.deepEqual(decision.choices.map(option => option.id), ['atomic', 'partial']);
    assert.equal((await post('/project/decisions/' + 'a'.repeat(64), { choice: 'atomic' })).status, 409);
    const answer = await post(`/project/decisions/${decision.token}`, { choice: 'atomic' });
    assert.equal(answer.status, 200);
    assert.equal((await answer.json()).choice, 'atomic');
    const duplicate = await post(`/project/decisions/${decision.token}`, { choice: 'partial' });
    assert.equal((await duplicate.json()).choice, 'atomic');
    const after = await until(get, view => run(view)?.state === 'done');
    assert.equal(run(after).session, sessionId);
    assert.equal(run(after).question, run(before).question);
    assert.equal(after.decisions[0].applied, true);
    const spec = await fetch(`${origin}/project/spec/${f.ref}`, { headers });
    assert.equal(spec.status, 200);
    const preview = await spec.json();
    assertRule(preview.text, 'atomic');
    assert.match(preview.html, /<h3>CSV import row-error handling<\/h3>/);
    assert.match(preview.html, /<ul><li>Requirement:/);
    assert.doesNotMatch(preview.html, /AAI:CSV-ROW-POLICY|frozen_sha256/);
    assert.equal(await readFile(join(f.dir, 'agent-turns.log'), 'utf8'), 'start\nresume\n');

    await put(f, 'README.md', `# Project rules\n\n${atomic}\n`);
    assert.equal((await post('/project/assign', { ref: approved, agent: 'codex' })).status, 202);
    assert.equal((await post('/project/start', { ref: approved })).status, 202);
    const ruled = await until(get, view => {
      assert.notEqual(run(view, approved)?.state, 'waiting');
      assert.ok(view.decisions.every(item => item.ref !== approved));
      return run(view, approved)?.state === 'done';
    });
    assert.equal(run(ruled, approved).choice, 'atomic');
    assert.match(await readFile(join(f.dir, run(ruled, approved).spec), 'utf8'), /Policy origin: project/);
  } finally { child.kill('SIGTERM'); await finished; }
});

test('spec preview renders Markdown structure and keeps active HTML escaped', async () => {
  const { specPreview } = await import('../../.aai/scripts/lib/live-spec-preview.mjs');
  const preview = specPreview([
    '---', 'id: hidden', '---', '# Policy', '', '**Required** and `safe input`', '',
    '| Check | Result |', '| --- | --- |', '| Validation | ok \\| pass |', '',
    '1. First', '2. Second', '', '~~~js', '<img src=x onerror=alert(1)>', '~~~', '',
    '<script>alert(1)</script>', '[unsafe](javascript:alert)', '[docs](https://example.test/docs)',
  ].join('\n'));
  assert.match(preview, /<h3>Policy<\/h3>/);
  assert.match(preview, /<strong>Required<\/strong> and <code>safe input<\/code>/);
  assert.match(preview, /<th>Check<\/th><th>Result<\/th>/);
  assert.match(preview, /<td>ok \| pass<\/td>/);
  assert.match(preview, /<ol><li>First<\/li><li>Second<\/li><\/ol>/);
  assert.match(preview, /<pre><code>&lt;img src=x onerror=alert\(1\)&gt;<\/code><\/pre>/);
  assert.match(preview, /&lt;script&gt;alert\(1\)&lt;\/script&gt;/);
  assert.match(preview, /href="https:\/\/example\.test\/docs"/);
  assert.doesNotMatch(preview, /hidden|href="javascript:|<script>|<img /);
});

// node:test cases of the menu guard (spec-question-is-a-menu-guard), run by
// tests/skills/test-aai-menu-guard.sh, one TEST id at a time.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { asksFromTextList } from '../../../.aai/scripts/menu-guard.mjs';
import { samples } from '../fixtures/menu-guard-samples.mjs';

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const GUARD = path.join(REPO, '.aai/scripts/menu-guard.mjs');
const CODEX = path.join(REPO, '.aai/scripts/codex-hook.mjs');
const ASK = 'Jak dál?\n1. Vydat (doporučuju)\n2. Počkat';
const REPORT = 'Hotovo.\n1. sestavení prošlo\n2. testy prošly';

const roots = [];
test.after(() => { for (const r of roots) fs.rmSync(r, { recursive: true, force: true }); });
function folder({ git = true } = {}) {
  const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'menu-guard-')));
  roots.push(dir);
  if (git) assert.equal(spawnSync('git', ['init', '-q', dir]).status, 0);
  return dir;
}
function env(extra) {
  const e = { ...process.env, ...extra };
  for (const k of Object.keys(e)) if (/^(GIT_|AAI_)/.test(k) || e[k] === undefined) delete e[k];
  return e;
}
function answer(p) {
  assert.equal(p.status, 0, p.stderr);
  return p.stdout === '' ? null : JSON.parse(p.stdout);
}
// One Stop event of Claude Code, with the fields it sends.
function claude(root, patch = {}, extraEnv = {}) {
  const event = {
    session_id: 's1', prompt_id: 'p1', transcript_path: path.join(root, 'absent.jsonl'), cwd: root, permission_mode: 'default',
    hook_event_name: 'Stop', stop_hook_active: false, last_assistant_message: ASK, background_tasks: [], session_crons: [], ...patch,
  };
  return answer(spawnSync(process.execPath, [GUARD, 'claude'], {
    cwd: root, encoding: 'utf8', input: patch.raw ?? JSON.stringify(event),
    env: env({ CLAUDE_PROJECT_DIR: root, CLAUDE_CODE_ENTRYPOINT: 'cli', ...extraEnv }),
  }));
}
function rollout(root, { source = 'cli', tools = ['exec', 'request_user_input', 'request_user_input_async'], filler = 0 } = {}) {
  const file = path.join(root, `rollout-${roots.length}-${Math.random()}.jsonl`);
  const rows = [JSON.stringify({ type: 'session_meta', payload: { id: 's1', source } })];
  if (filler) rows.push(JSON.stringify({ type: 'event_msg', payload: { type: 'x', text: 'x'.repeat(filler) } }));
  if (tools) rows.push(JSON.stringify({ type: 'response_item', payload: { type: 'additional_tools', tools: [{ type: 'namespace', name: 'functions', tools: tools.map((name) => ({ type: 'function', name })) }] } }));
  fs.writeFileSync(file, `${rows.join('\n')}\n`);
  return file;
}
function codex(root, patch = {}) {
  const event = {
    session_id: 's1', turn_id: 't1', transcript_path: rollout(root), cwd: root, permission_mode: 'default', model: 'm',
    hook_event_name: 'Stop', stop_hook_active: false, last_assistant_message: ASK, ...patch,
  };
  return answer(spawnSync(process.execPath, [CODEX], { cwd: root, encoding: 'utf8', input: JSON.stringify(event), env: env({}) }));
}

test('TEST-9602 every sample is judged as recorded and the spec states the misses and false hits', () => {
  const wrong = [];
  for (const s of samples) {
    const expected = s.miss ? false : s.falseHit ? true : s.ask;
    if (asksFromTextList(s.text) !== expected) wrong.push(s.id);
  }
  assert.deepEqual(wrong, []);
  const n = (f) => samples.filter(f).length;
  const dir = path.join(REPO, 'docs/specs');
  const spec = fs.readdirSync(dir).find((f) => f.endsWith('-spec-question-is-a-menu-guard.md'));
  assert.ok(spec, 'the spec exists');
  const text = fs.readFileSync(path.join(dir, spec), 'utf8');
  for (const [name, group] of [['Rewritten messages', ['recorded']], ['Hand-made', ['cs', 'en']]]) {
    const g = (s) => group.includes(s.group);
    const row = `| ${name} | ${n((s) => g(s) && s.ask)} | ${n((s) => g(s) && s.ask && s.miss)} | ${n((s) => g(s) && !s.ask)} | ${n((s) => g(s) && s.falseHit)} |`;
    assert.ok(text.includes(row), `the spec holds the row ${row}`);
  }
});

test('TEST-9603 Claude Code: one block per prompt, none without the claim', () => {
  const root = folder();
  const first = claude(root);
  assert.equal(first.decision, 'block');
  assert.match(first.reason, /AskUserQuestion/);
  assert.match(first.reason, /do not have that tool/);
  assert.equal(claude(root), null, 'the same prompt is never sent back again, also when the harness resets its flag');
  assert.equal(claude(root, { prompt_id: 'p2', stop_hook_active: true }), null, 'a continued turn ends');
  assert.equal(claude(root, { prompt_id: 'p2', stop_hook_active: undefined }), null, 'an unknown flag ends the turn');
  assert.equal(claude(root, { prompt_id: 'p2' }).decision, 'block', 'the next prompt is judged again');
  assert.equal(claude(root, { prompt_id: 'p3', last_assistant_message: REPORT }), null);
  const store = path.join(root, '.git/aai/menu-guard');
  const [old, recent] = fs.readdirSync(store).map((f) => path.join(store, f));
  const daysAgo = (n) => new Date(Date.now() - n * 86400000);
  fs.utimesSync(old, daysAgo(31), daysAgo(31));
  fs.utimesSync(recent, daysAgo(29), daysAgo(29));
  assert.equal(claude(root, { prompt_id: 'p4' }).decision, 'block');
  assert.deepEqual([fs.existsSync(old), fs.existsSync(recent)], [false, true], 'a record goes after 30 days');
  assert.equal(spawnSync('git', ['-C', root, 'status', '--porcelain'], { encoding: 'utf8' }).stdout, '', 'nothing in the working tree');
  assert.match(claude(root, { prompt_id: undefined }).systemMessage, /not sent back/);
  assert.match(claude(folder({ git: false })).systemMessage, /not sent back/, 'no repository, no claim, no block');
  const blocked = folder();
  fs.mkdirSync(path.join(blocked, '.git/aai'), { recursive: true });
  fs.writeFileSync(path.join(blocked, '.git/aai/menu-guard'), 'a file where the folder should be');
  for (let i = 0; i < 3; i++) {
    const a = claude(blocked);
    assert.equal(a.decision, undefined, 'a claim that cannot be written never blocks');
    assert.match(a.systemMessage, /could not be remembered/);
  }
});

test('TEST-9604 Claude Code: subagents, runs without a person and unreadable input end the turn', () => {
  const root = folder();
  assert.equal(claude(root, { agent_id: 'a1' }), null, 'in-process agent');
  assert.equal(claude(root, { hook_event_name: 'SubagentStop', agent_id: 'a1' }), null, 'subagent');
  assert.equal(claude(root, { hook_event_name: 'SubagentStop' }), null, 'subagent event');
  for (const entry of ['sdk-cli', 'sdk-ts', 'sdk-py', '', undefined]) assert.equal(claude(root, {}, { CLAUDE_CODE_ENTRYPOINT: entry }), null, `entrypoint ${entry}`);
  assert.equal(claude(root, { permission_mode: 'dontAsk' }), null, 'the menu tool is denied');
  assert.match(claude(root, { last_assistant_message: undefined }).systemMessage, /could not be read/);
  assert.match(claude(root, { raw: '{' }).systemMessage, /could not be read/);
  assert.equal(claude(root, { raw: '{' }, { CLAUDE_CODE_ENTRYPOINT: 'sdk-cli' }), null);
  assert.equal(claude(root).decision, 'block', 'none of them used up the prompt');
});

test('TEST-9605 Codex: only an interactive session with a menu tool is sent back, once', () => {
  const root = folder();
  const first = codex(root);
  assert.equal(first.decision, 'block');
  assert.match(first.reason, /request_user_input_async/);
  assert.equal(codex(root), null, 'once per turn');
  const turn = (id, patch) => codex(root, { turn_id: id, ...patch });
  assert.equal(turn('t2', { stop_hook_active: true }), null);
  assert.equal(turn('t2', { transcript_path: rollout(root, { source: 'exec' }) }), null, 'codex exec');
  assert.equal(turn('t2', { transcript_path: rollout(root, { source: { subagent: 'review' } }) }), null, 'subagent session');
  assert.equal(turn('t2', { transcript_path: rollout(root, { tools: null }) }), null, 'no tool list');
  assert.equal(turn('t2', { transcript_path: rollout(root, { tools: ['exec'] }) }), null, 'no menu tool');
  assert.equal(turn('t2', { transcript_path: rollout(root, { tools: ['request_user_input'] }) }), null, 'the Plan tool outside Plan mode');
  assert.equal(turn('t2', { transcript_path: null }), null);
  assert.equal(turn('t2', { last_assistant_message: REPORT }), null);
  assert.match(turn('t2', { last_assistant_message: null }).systemMessage, /could not be read/);
  assert.equal(turn('t2', { permission_mode: 'plan', transcript_path: rollout(root, { source: 'vscode', tools: ['request_user_input'] }) }).decision, 'block', 'Plan mode');
});

test('TEST-9606 the overlay registers the guard and its command sends a turn back', () => {
  const overlay = JSON.parse(fs.readFileSync(path.join(REPO, '.aai/templates/hooks/settings-hooks.json'), 'utf8'));
  const commands = overlay.hooks.Stop.flatMap((g) => g.hooks).filter((h) => h.command.includes('menu-guard.mjs'));
  assert.equal(commands.length, 1);
  const root = folder();
  const run = (extra) => spawnSync('/bin/sh', ['-c', commands[0].command], {
    cwd: root, encoding: 'utf8', env: env({ CLAUDE_PROJECT_DIR: root, CLAUDE_CODE_ENTRYPOINT: 'cli', ...extra }),
    input: JSON.stringify({ hook_event_name: 'Stop', session_id: 's', prompt_id: 'p', stop_hook_active: false, last_assistant_message: ASK }),
  });
  const absent = run({});
  assert.equal(absent.status, 0);
  assert.equal(absent.stdout + absent.stderr, '', 'a project without the script');
  fs.mkdirSync(path.join(root, '.aai/scripts/lib'), { recursive: true });
  for (const f of ['menu-guard.mjs', 'lib/runtime-file.mjs']) fs.copyFileSync(path.join(REPO, '.aai/scripts', f), path.join(root, '.aai/scripts', f));
  const tools = path.join(root, 'bin');
  fs.mkdirSync(tools);
  const noNode = run({ PATH: tools });
  assert.equal(noNode.stdout + noNode.stderr, '', 'no node, no message');
  assert.equal(answer(run({})).decision, 'block');
});

test('TEST-9607 the cost does not grow with the session and stays linear in the message', () => {
  const root = folder();
  // Claude: the transcript is never opened (the path of every other case does not exist).
  // Codex: a tool list behind the first MiB is not seen, so no more than that is read.
  assert.equal(codex(root, { transcript_path: rollout(root, { filler: 2 * 1048576 }) }), null);
  assert.equal(codex(root, { transcript_path: rollout(root, { filler: 262144 }) }).decision, 'block');
  const cpu = (fn) => {
    let best = Infinity;
    for (let i = 0; i < 5; i++) { const t = process.cpuUsage(); fn(); const u = process.cpuUsage(t); best = Math.min(best, u.user + u.system); }
    return best;
  };
  const size = 1048576;
  for (const unit of ['(', 'which ', 'odpov ', '„', '`', ' ', '. ', '1. x\n', '> x\n', '```\n', 'recommended ', '? ', '"', '**']) {
    const fill = (n) => unit.replaceAll('\n', ' ').repeat(Math.ceil(n / unit.length)).slice(0, n);
    // The unit fills the 1 MiB before the list and every part that the patterns read: lead, items and tail.
    const text = `1. a\n${unit.includes('\n') ? '' : 'z '}${unit.repeat(size / unit.length)}\n\nz ${fill(5000)}\n1. a ${fill(4000)}\n2. b ${fill(4000)}\n\nz ${fill(700)}\nPick one.`;
    assert.equal(asksFromTextList(text), true, `unit ${JSON.stringify(unit)}: only the last sentence asks, so every pattern has read the text`);
    const reference = cpu(() => { for (let i = 0; i < 20; i++) text.split(/\r?\n/).map((l) => /^\s*(x|y)/.exec(l)).join('\n').replace(/x{3}|y/g, ''); });
    const guard = cpu(() => asksFromTextList(text));
    assert.ok(guard <= reference * 20, `unit ${JSON.stringify(unit)}: guard ${guard} us, reference ${reference} us`);
  }
});

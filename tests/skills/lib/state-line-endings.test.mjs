// Every reader of docs/ai/STATE.yaml gives the same answer for a file with CRLF
// line endings as for the same file with LF (spec-state-file-crlf).
//
// PROBES holds one or more calls per reader. Each call runs against the same
// STATE in LF, in CRLF and with mixed line endings; stdout, stderr and the exit
// code must be equal, and the answer must hold a value that is only in STATE,
// so a reader that finds nothing in either form fails too.
// A script that names STATE and is in neither PROBES nor NOT_READERS fails the
// list test: add a probe for it.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { after, before, test } from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';

const SOURCE = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const REF = 'ride-crlf';
const RUN_REF = 'last_validation';
const INTAKE = 'docs/issues/ISSUE-DRAFT-ride-crlf.md';
const SPEC = 'docs/specs/SPEC-DRAFT-spec-ride-crlf.md';
const HEAD = 'a'.repeat(40);

const STATE = `# docs/ai/STATE.yaml
project_status: active
current_focus:
  type: intake_issue
  ref_id: ${REF}
  primary_path: ${INTAKE}
  spec_path: ${SPEC}

active_work_items:
  - ref_id: ${REF}
    status: in_progress
    phase: implementation
    primary_path: ${INTAKE}
    spec_path: ${SPEC}
  - ref_id: old-ride
    status: in_progress
    phase: validation
    primary_path: docs/issues/ISSUE-DRAFT-old-ride.md
implementation_strategy:
  selected: loop
  source: ${SPEC}
  rationale: small
  ref_id: ${REF}
worktree:
  recommendation: recommended
  user_decision: worktree
  base_ref: release-base
  branch: fix/${REF}
  path: null
  inline_review_scope: null
  rationale: null
  ref_id: ${REF}
code_review:
  required: true
  status: pass
  scope:
    - "src/a.mjs"
    - "src/b.mjs"
  scope_ref_id: ${REF}
  base_ref: main
  head_ref: null
  report_paths:
    - docs/ai/reviews/review-a.md
  notes: null
last_validation:
  status: pass
  run_at_utc: 2026-01-02T03:04:05Z
  ref_id: ${REF}
  evidence_paths:
    - docs/ai/reports/validation-a.md
  notes: >-
    first note line
    second note line
human_input:
  required: true
  question: >-
    Which way
    do we go?
  blocking_reason: "[HITL-7] a decision"
  options:
    - label: "left"
      recommended: true
    - label: "right"
      recommended: false
check_binding:
  ref_id: ${REF}
  checkout: /nowhere
  spec_path: ${SPEC}
  security_sticky: false
  validation_head: ${HEAD}
  validation_status: pass
  validation_reports:
    - docs/ai/reports/validation-a.md
  validation_digests:
    - ${'b'.repeat(64)}
  validation_security: false
check_sticky:
  - '{"ref_id":"${REF}","security":true,"spec_paths":["${SPEC}"]}'
metrics:
  work_items:
    ${REF}:
      human_time_minutes:
        intake: 5
      agent_runs:
        - role: Remediation
          model_id: claude-sonnet-5-5
          started_utc: 2026-01-01T00:00:00Z
          ended_utc: 2026-01-01T00:10:00Z
          duration_seconds: 600
          tokens_in: null
          tokens_out: null
          cost_usd: null
          note: >-
            usage_total_tokens=1234
            worked in two steps
        - role: Validation
          model_id: claude-sonnet-5-5
          started_utc: 2026-01-01T00:20:00Z
          ended_utc: 2026-01-01T00:30:00Z
          duration_seconds: 600
          tokens_in: 10
          tokens_out: 20
          cost_usd: null
updated_at_utc: 2026-01-02T03:04:05Z
`;
// The gates answer a parked ride before they read the rest of the file.
const RUNNING = STATE.replace('  required: true\n  question', '  required: false\n  question');

const FORMS = {
  lf: text => text,
  crlf: text => text.replace(/\n/g, '\r\n'),
  mixed: text => text.split('\n').map((line, i) => line + (i % 2 ? '\r\n' : '\n')).join('').slice(0, -1),
};

let root;
const at = rel => path.join(root, rel);
const script = name => at(`.aai/scripts/${name}`);
const put = (rel, text) => { fs.mkdirSync(path.dirname(at(rel)), { recursive: true }); fs.writeFileSync(at(rel), text); };

function run(cmd, args, input) {
  // Node 22 warns about SQLite with the process id in the text, which differs between two equal answers.
  const env = { ...process.env, LC_ALL: 'C', NODE_NO_WARNINGS: '1' };
  for (const key of Object.keys(env)) if (/^(AAI_|GIT_)/.test(key)) delete env[key];
  const r = spawnSync(cmd, args, { cwd: root, env, input: input ?? '', encoding: 'utf8', timeout: 60_000 });
  assert.equal(r.error, undefined, `${cmd} ${args[0]}: ${r.error?.message}`);
  return `exit ${r.status}\n${r.stdout}${r.stderr}`;
}
const cli = (name, ...args) => () => run(process.execPath, [script(name), ...args]);
// Runs an expression with `m`, the exports of a module.
const lib = (name, expression) => () => run(process.execPath, ['--input-type=module', '-e',
  `const m = await import(${JSON.stringify(pathToFileURL(script(name)).href)}); const root = process.cwd();
   const state = root + '/docs/ai/STATE.yaml'; const text = (await import('node:fs')).readFileSync(state, 'utf8');
   console.log(JSON.stringify(${expression}));`]);
// Runs functions a script does not export: their own source, with the imports of that script.
const inner = (name, functions, expression, setup = '') => () => {
  const source = fs.readFileSync(script(name), 'utf8').replace(/\r\n/g, '\n');
  const imports = source.match(/^import [^;]*;/gm).join('\n');
  const bodies = functions.map(fn => {
    const found = new RegExp(`^(?:export )?(function ${fn}\\([\\s\\S]*?\\n}\\n|const ${fn} = .*;.*\\n)`, 'm').exec(source);
    assert.ok(found, `${name}: no function ${fn}`);
    return found[1];
  });
  const probe = path.join(path.dirname(script(name)), `probe-${process.pid}.mjs`);
  fs.writeFileSync(probe, `${imports}\nconst root = process.cwd(); const state = root + '/docs/ai/STATE.yaml';\n${setup}\n${bodies.join('\n')}\nconsole.log(JSON.stringify(${expression}));\n`);
  try { return run(process.execPath, [probe]); } finally { fs.rmSync(probe); }
};

// file -> [[what is read, call, values the answer must hold, STATE text]]
const PROBES = {
  'aai-doctor.mjs': [['health check', cli('aai-doctor.mjs'), ['no duplicate top-level keys']]],
  'aai-live-serve.mjs': [['progress', inner('aai-live-serve.mjs', ['readProgress', 'SWEEP_READ_CAP'], 'readProgress(state, [])'), [REF, 'implementation']]],
  'autonomy.mjs': [['recorded worktree', inner('autonomy.mjs', ['recordedWorktree'], 'recordedWorktree(state)'), ['"recorded":"worktree"', `"ref_id":"${REF}"`]]],
  'branch-guard.mjs': [['focus', cli('branch-guard.mjs', '--suggest'), [`fix/${REF}`]]],
  'check-committed-scope.mjs': [['review scope', cli('check-committed-scope.mjs', '--from-state', '--json'), ['src/a.mjs', 'src/b.mjs']]],
  'check-state.mjs': [
    ['validity', cli('check-state.mjs'), ['has exactly one of every top-level key']],
    ['duplicate key', cli('check-state.mjs'), ['metrics'], STATE + 'metrics:\n  work_items:\n'],
    ['stale items', cli('check-state.mjs', '--stale', '--json'), ['old-ride']],
  ],
  'claude-hook-gate.sh': [['open work at the end of a turn', () => run('bash', [script('claude-hook-gate.sh'), 'stop-nudge'], JSON.stringify({ cwd: root })), ['wrap-up nudge']]],
  'close-work-item.mjs': [
    ['remediation runs', inner('close-work-item.mjs', ['countRemediationRuns'], `countRemediationRuns('${REF}')`, 'const ROOT = root;'), ['\n1\n']],
    ['usage notes of the runs', inner('close-work-item.mjs', ['stripQuotes', 'scanAgentRuns'], `scanAgentRuns('${REF}')`, 'const ROOT = root;'), ['usage_total_tokens=1234 worked in two steps', '"tokensOut":20']],
    ['what to reconcile', inner('close-work-item.mjs', ['RECONCILE_REF_RE', 'RECONCILE_SLUG_RE', 'RECONCILE_PHASES', 'parseActiveWorkItems', 'readFocusScalar', 'reconcileRefShapeOk', 'planStateReconcile'], `planStateReconcile(root, [{ fmId: '${REF}', fileIds: [], rel: '${INTAKE}', fm: {} }], {})`,
      "const STATE_CLI = 'state.mjs'; const RECONCILE_FOCUS_TYPES = new Set(['intake_issue']);"), [`--ref ${REF}`]],
  ],
  'deslop-unrequested.mjs': [['documents in focus', inner('deslop-unrequested.mjs', ['cleanYamlScalar', 'readCurrentFocusPaths'], `readCurrentFocusPaths(fs.readFileSync(state, 'utf8'))`), [INTAKE, SPEC]]],
  'evidence-digest.mjs': [['spec path', inner('evidence-digest.mjs', ['stateSpecPath'], 'stateSpecPath(root)'), [SPEC]]],
  'generate-overview.mjs': [['focus, phase, verdicts, question', inner('generate-overview.mjs', ['readState', 'findActiveWorkItem'], 'readState()', 'const ROOT = root;'),
    [`"focus_ref":"${REF}"`, '"focus_phase":"implementation"', '"strategy":"loop"', '"worktree_user_decision":"worktree"', '"validation_status":"pass"', '"review_status":"pass"', '"human_required":true']]],
  'hook-gate.mjs': [['open work at the end of a turn', lib('hook-gate.mjs', `m.decide('stop-nudge', { root }, { exists: p => p === state, readFile: () => text })`), ['wrap-up nudge']]],
  'lane-gate.mjs': [
    ['strategy', inner('lane-gate.mjs', ['readStrategy', 'FAST_STRATEGIES'], 'readStrategy(state)'), ['"value":"loop","ok":true']],
    ['spec path', inner('lane-gate.mjs', ['resolveDefaultSpecFromState'], 'resolveDefaultSpecFromState(state)'), [SPEC]],
  ],
  'lib/check-binding.mjs': [
    ['check state', lib('lib/check-binding.mjs', 'm.readCheckState(state)'), [REF, 'docs/ai/reviews/review-a.md', 'docs/ai/reports/validation-a.md']],
    ['binding', lib('lib/check-binding.mjs', 'm.readBinding(state)'), [HEAD, '"problems":[]']],
    ['security flag', lib('lib/check-binding.mjs', '[...m.readSticky(state).entries]'), ['"security":true', SPEC]],
  ],
  'lib/live-project-inventory.mjs': [['ride in progress', lib('lib/live-project-inventory.mjs', `[m.rideInProgress(root, '${REF}'), m.projectTaskDetail(root, '${REF}')]`), ['"status":"pass"', 'docs/ai/reviews/review-a.md']]],
  'lib/live-project-runs.mjs': [['parked ride', inner('lib/live-project-runs.mjs', ['stateLines', 'activeWaiting'], `[activeWaiting(root, '${REF}')]`), ['[true]']]],
  'lib/live-ship-clone.mjs': [['question of a clone', lib('lib/live-ship-clone.mjs', `m.cloneWaiting(root, '${REF}')`), ['Which way do we go?', REF]]],
  'lib/live-waiting.mjs': [
    ['ride in focus', lib('lib/live-waiting.mjs', '[m.focusRef(text)]'), [REF]],
    ['question, options, ride', lib('lib/live-waiting.mjs', 'm.parseWaiting(text)'), ['Which way do we go?', '"label":"right"', 'HITL-7', `"ref":"${REF}"`]],
  ],
  'lib/product-doc-decision.mjs': [['review scope', inner('lib/product-doc-decision.mjs', ['stateScopeFiles'], `stateScopeFiles(root, '${REF}', [])`), ['src/a.mjs', 'src/b.mjs']]],
  'lib/recheck.mjs': [['checks to stamp', lib('lib/recheck.mjs', `m.planCheckStamps({ root, ref: '${REF}', dispatchRole: 'Validation' })`), ['2026-01-02T03:04:05Z']]],
  'lib/ride-start.mjs': [
    ['base', lib('lib/ride-start.mjs', 'm.stateBaseRef(root)'), ['release-base']],
    ['own paths', inner('lib/ride-start.mjs', ['CHUNK', 'git', 'resolveBaseRef', 'stateBaseRef', 'rideBase', 'ownPaths'], `ownPaths(root, '${REF}', null)`), ['the base release-base does not resolve']],
  ],
  'lib/stale-work-items.mjs': [['open items', lib('lib/stale-work-items.mjs', 'm.scanStaleWorkItems({ root, statePath: state, now: Date.UTC(2026, 5, 1) })'), ['old-ride']]],
  'lib/state-core.mjs': [['lines', lib('lib/state-core.mjs', 'm.splitLines(text)'), [REF]]],
  'lib/state-engine.mjs': [['lines', lib('lib/state-engine.mjs', 'm.loadState(state).lines'), [REF]]],
  'lib/test-residue.sh': [['ride in focus', () => run('bash', ['-c', '. "$1"; aai_residue_ride_ref .', 'probe', script('lib/test-residue.sh')]), [REF]]],
  'merge-policy.mjs': [
    ['documents in focus', inner('merge-policy.mjs', ['unquote', 'resolveCurrentFocusPaths'], 'resolveCurrentFocusPaths(state)'), [INTAKE, SPEC, `"ref":"${REF}"`]],
    ['verdicts', inner('merge-policy.mjs', ['unquote', 'readStateStatus'], `[['last_validation', 'ref_id'], ['code_review', 'scope_ref_id']].map(([b, k]) => readStateStatus(state, b, k, null, '${REF}'))`), ['["pass","pass"]']],
  ],
  'metrics-flush.mjs': [['runs to flush', cli('metrics-flush.mjs', '--dry-run', '--now', '2026-01-03T00:00:00Z'), [REF]]],
  'nothing-left-behind.mjs': [['ride in focus', cli('nothing-left-behind.mjs', '--ref', 'other-ride'), [`current_focus.ref_id (${REF})`]]],
  'orchestration-dispatch.mjs': [
    ['snapshot', lib('orchestration-dispatch.mjs', 'm.buildSnapshot(state, root)'), [REF, '"human_input_required":true', '"strategy_selected":"loop"']],
    ['start of the ride', inner('orchestration-dispatch.mjs', ['rideStarted'], `rideStarted(state, root, '${REF}')`), ['a role has already run']],
  ],
  'pre-commit-checks.sh': [['phase, verdicts', () => run('bash', [script('pre-commit-checks.sh')]), ['TDD evidence appears complete', 'Code review gate satisfied']]],
  'ride-handoff.mjs': [['trace of the ride', cli('ride-handoff.mjs', 'reconcile', '--ref', REF, '--dry-run'), [REF, 'Remediation']]],
  'ride-stall.mjs': [['parked ride', cli('ride-stall.mjs', 'record'), ['parked_question']]],
  'ride-status.mjs': [['status', cli('ride-status.mjs', '--json'), [REF, 'Which way']]],
  'round-budget.mjs': [['ceremony of the spec', inner('round-budget.mjs', ['ceremonyOf'], `[ceremonyOf(root, 'no-such-ride')]`), ['["1"]']]],
  'state.mjs': [['defaults of a tick', () => {
    fs.rmSync(at('docs/ai/LOOP_TICKS.jsonl'), { force: true });
    const out = cli('state.mjs', 'log-tick', '--tick', '1', '--role', 'Validation', '--scope', REF, '--started', '2026-01-01T00:00:00Z')();
    const ticks = at('docs/ai/LOOP_TICKS.jsonl');
    const text = out + (fs.existsSync(ticks) ? fs.readFileSync(ticks, 'utf8') : '');
    fs.rmSync(ticks, { force: true });
    return text;
  }, ['"focus_ref_id_after":"ride-crlf"', '"validation_status_after":"pass"']]],
  'triage.mjs': [['project status', lib('triage.mjs', '[m.stateLine(text)]'), ['project_status=active)']]],
  'validation-outcome-check.mjs': [['documents in focus', inner('validation-outcome-check.mjs', ['readStateFocus'], `readStateFocus(root, '${REF}')`), [INTAKE, SPEC]]],
  'validation-waiver.mjs': [
    ['verdict and its notes', lib('validation-waiver.mjs', '[m.readValidationBlock(text), m.readFocusRef(text)]'), ['first note line second note line', REF]],
    ['gate', cli('validation-waiver.mjs', '--state', 'docs/ai/STATE.yaml'), [REF, 'pass']],
  ],
};

// Scripts that name STATE and do not read what is in it.
const NOT_READERS = {
  'aai-run-tests.sh': 'copies the file into the isolated checkout',
  'aai-sync.mjs': 'names it in a message',
  'intake-crash-check.mjs': 'copies the template',
  'lib/gitignore-block.mjs': 'the name in an ignore list',
  'lib/metrics-flush-record.mjs': 'passes the path to metrics-flush.mjs',
  'lib/tree-hash.mjs': 'the name in an exclusion list',
  'merge-cleanup.mjs': 'archives the file and passes its path to ride-handoff.mjs and metrics-flush.mjs',
  'migrate-state-to-local.mjs': 'stops tracking the file',
  'suite-reuse.mjs': 'the name in a list of files a suite reads',
};

before(() => {
  root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'aai-state-eol-')));
  fs.cpSync(path.join(SOURCE, '.aai'), at('.aai'), { recursive: true });
  const doc = (id, type, more) => `---\nid: ${id}\ntype: ${type}\nnumber: null\nstatus: implementing\nceremony_level: 1\nlinks:\n  requirement: ${REF}\n  pr: []\n---\n\n# A ride\n${more}`;
  put(INTAKE, doc(REF, 'issue', ''));
  put(SPEC, doc(`spec-${REF}`, 'spec', '\nSPEC-FROZEN: true\n'));
  put('docs/ai/reviews/review-a.md', 'security_relevant: false\n');
  put('docs/ai/reports/validation-a.md', 'security_relevant: false\n');
  for (const dir of ['requirements', 'rfc', 'releases', 'knowledge']) put(`docs/${dir}/.gitkeep`, '');
  put('.gitignore', 'docs/ai/STATE.yaml\ndocs/ai/LOOP_TICKS.jsonl\n');
  const git = (...args) => assert.match(run('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.invalid', '-c', 'core.autocrlf=false', ...args]), /^exit 0\n/);
  git('init', '-q', '-b', 'main');
  git('add', 'docs', '.gitignore');
  git('commit', '-q', '-m', 'fixture');
});
after(() => { if (root) fs.rmSync(root, { recursive: true, force: true, maxRetries: 3 }); });

// Times of this run are not part of an answer.
const settle = text => text.replace(/\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z/g, time => (time.startsWith('2026-01-0') ? time : 'NOW'))
  .replace(/"duration_seconds":\d{7,}/g, '"duration_seconds":N');

for (const [file, probes] of Object.entries(PROBES)) {
  for (const [what, call, values, text = file === 'metrics-flush.mjs' ? RUNNING : STATE] of probes) {
    test(`TEST-001: ${file}, ${what}: one answer for LF, CRLF and mixed line endings`, () => {
      const answers = {};
      for (const [form, convert] of Object.entries(FORMS)) {
        put('docs/ai/STATE.yaml', convert(text));
        answers[form] = settle(call());
      }
      for (const value of values) assert.ok(answers.lf.includes(value), `LF: the answer must hold ${JSON.stringify(value)}:\n${answers.lf}`);
      assert.equal(answers.crlf, answers.lf, 'CRLF gives another answer than LF');
      assert.equal(answers.mixed, answers.lf, 'mixed line endings give another answer than LF');
    });
  }
}

test('TEST-002: every script that names STATE has a probe or a reason why it needs none', () => {
  const names = /STATE\.yaml|\bstatePath\b|\bstateText\b|\bSTATE_FILE\b|\bSTATE_REL\b/;
  const found = [];
  const walk = dir => {
    for (const entry of fs.readdirSync(path.join(SOURCE, '.aai/scripts', dir), { withFileTypes: true })) {
      const rel = path.posix.join(dir, entry.name);
      if (entry.isDirectory()) { walk(rel); continue; }
      if (!/\.(mjs|cjs|js|sh|ps1|psm1|py)$/.test(entry.name)) continue;
      const code = fs.readFileSync(path.join(SOURCE, '.aai/scripts', rel), 'utf8').split(/\r?\n/).filter(line => !/^\s*(\/\/|#|\*)/.test(line));
      if (code.some(line => names.test(line))) found.push(rel);
    }
  };
  walk('');
  assert.ok(found.length > 40, `the search finds the scripts: ${found.length}`);
  assert.deepEqual(found.filter(rel => !PROBES[rel] && !NOT_READERS[rel]), [], 'new readers of STATE without an LF-versus-CRLF probe');
  assert.deepEqual(Object.keys(NOT_READERS).filter(rel => PROBES[rel] || !found.includes(rel)), [], 'entries of NOT_READERS that are wrong or gone');
});

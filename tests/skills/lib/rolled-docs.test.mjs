import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { cleanEnvironment, discover } from '../../../.aai/scripts/release-dry-run.mjs';
import { rollup } from '../../../.aai/scripts/lib/release-rollup.mjs';

const PROJECT_ROOT = fileURLToPath(new URL('../../../', import.meta.url));
const readRel = (file) => readFileSync(path.join(PROJECT_ROOT, file), 'utf8').replace(/\r\n/g, '\n');

function productionRollup(notes) {
  try {
    return rollup(notes, 'v2099.01.01').content;
  } catch (error) {
    if (error.causeName === 'empty-notes') return notes;
    throw error;
  }
}

const sourceNotes = readFileSync(path.join(PROJECT_ROOT, 'CHANGELOG.md'), 'utf8');
const noteVersions = [...new Set([sourceNotes, productionRollup(sourceNotes)].map((notes) => notes.replace(/\r\n/g, '\n')))];

function uniqueHeading(notes, title) {
  const headings = notes.split('\n').flatMap((line) => {
    const match = /^## \[(?:unreleased|v\d{4}\.\d{2}\.\d{2})\] — (.*)$/.exec(line);
    return match && match[1] === title ? [match[1]] : [];
  });
  assert.equal(headings.length, 1, `expected exactly one release heading for ${title}`);
}

const telemetryNotes = [
  ['TEST-3727', 'fix: a flush after a reopen keeps the new runs instead of dropping them', ['flush_segment', 'continuation', 'kept in STATE', 'reconstructed']],
  ['TEST-3750', 'fix: role runs held only by archived STATE copies are written to the ledger', ['--recover-archives', 'never a PASS', 'started_utc', 'reconstructed']],
  ['TEST-3758', "fix: archiving a ride's STATE copy writes the role runs the ledger lacks", ['--include-focus', 'merge-cleanup', 'ledger_runs_unchecked']],
  ['TEST-3777', 'fix: an unreadable base ledger or temp file keeps the archive step, and the outcome check reads docs/ai/STATE.yaml (metrics-integrity-fixes)', [
    'base-branch ledger', 'ledger_runs_unchecked', 'unwritable temporary copy', 'binds scope sources from `docs/ai/STATE.yaml`',
  ]],
];

for (const [id, title, phrases] of telemetryNotes) {
  test(`${id} the release entry and telemetry documentation describe the same change`, () => {
    for (const notes of noteVersions) uniqueHeading(notes, title);
    const telemetry = readRel('docs/product/telemetry.md');
    for (const phrase of phrases) assert.ok(telemetry.includes(phrase), `telemetry.md lacks ${phrase}`);
  });
}

const BANNED = ['tamper-proof', 'guarantee', 'closes every', 'cannot be forged'];
const bannedIn = (text) => BANNED.filter((word) => text.toLowerCase().includes(word));

const protocolSection = () => {
  const t = readRel('.aai/SUBAGENT_PROTOCOL.md');
  const at = t.indexOf('## Delta re-check');
  assert.ok(at >= 0, 'SUBAGENT_PROTOCOL.md has no Delta re-check section');
  const rest = t.slice(at + 3);
  const next = rest.search(/^## /m);
  return t.slice(at, next < 0 ? undefined : at + 3 + next);
};
const workflowLines = () => readRel('.aai/workflow/WORKFLOW.md').split('\n').filter((l) => /delta re-check/i.test(l));
const changelogEntry = (t) => {
  const parts = t.split(/^## \[(?:unreleased|v[^\]]+)\] — /m).slice(1);
  const mine = parts.filter((p) => p.includes('recheck-verdict-binding'));
  assert.equal(mine.length, 1, 'exactly one CHANGELOG entry names recheck-verdict-binding, got ' + mine.length);
  return mine[0];
};


test('TEST-2819 the protocol, the workflow line and the changelog entry name the comparison and carry one Residual: line', () => {
  const proto = protocolSection();
  const wf = workflowLines();
  assert.ok(wf.length >= 1, 'WORKFLOW.md has no delta re-check line');
  const documents = [['protocol', proto], ['workflow', wf.join('\n')],
    ...noteVersions.map((version) => ['changelog', changelogEntry(version)])];
  for (const [name, text] of documents) {
    assert.ok(text.includes('check_binding'), name + ' does not name check_binding');
    assert.ok(text.includes('bind-check'), name + ' does not name bind-check');
    assert.deepEqual(bannedIn(text), [], name + ' names a banned phrase');
  }
  assert.equal(proto.split('\n').filter((l) => l.startsWith('Residual:')).length, 1, 'the protocol section has exactly one line starting Residual:');
});

test('TEST-2821 the docs state the default as on with AAI_RECHECK_MODE=full as the opt-out', () => {
  const recheckLines = (t) => t.split('\n').filter((l) => /recheck|delta/i.test(l));
  const docs = {
    protocol: protocolSection(),
    workflow: workflowLines().join('\n'),
    orchestration: readRel('.aai/ORCHESTRATION.prompt.md'),
    parallel: readRel('.aai/ORCHESTRATION_PARALLEL.prompt.md'),
    ...Object.fromEntries(noteVersions.map((v, i) => [`changelog ${i + 1}`, changelogEntry(v)])),
  };
  for (const [name, text] of Object.entries(docs)) {
    assert.ok(text.includes('AAI_RECHECK_MODE=full'), name + ' lacks AAI_RECHECK_MODE=full');
    const bad = recheckLines(text).filter((l) => /opt-in|off by default/i.test(l));
    assert.deepEqual(bad, [], name + ' still calls the mode opt-in or off by default');
  }
  const name = readdirSync(path.join(PROJECT_ROOT, 'docs/specs')).find((f) => /-spec-cheap-transitions-slice\.md$/.test(f));
  const row = readRel('docs/specs/' + name).split('\n').find((l) => l.startsWith('| Spec-AC-17 |'));
  assert.ok(row && row.includes('spec-recheck-verdict-binding'), 'SPEC-0250 Spec-AC-17 does not name spec-recheck-verdict-binding');
  // the escalation sentence names the opt-out explicitly, and no place calls an unset variable the full default
  const esc = docs.protocol.split('\n').filter((l) => l.includes('RECHECK-ESCALATION'));
  assert.ok(esc.length > 0 && esc.every((l) => l.includes('AAI_RECHECK_MODE=full') && !/full[^.]*or unset/.test(l)), 'the escalation re-dispatch must name AAI_RECHECK_MODE=full set explicitly');
  const rfc = readRel('docs/rfc/RFC-0017-smaller-node-core-and-faster-feedback.md').split('\n').filter((l) => l.includes('recheck-verdict-binding'));
  assert.ok(rfc.length > 0 && rfc.every((l) => !/stays opt-in|opt-in until/.test(l)), 'the RFC-0017 row still says the mode stays opt-in');
  for (const notes of noteVersions) {
    const log498 = notes.split(/^## \[(?:unreleased|v[^\]]+)\] — /m).find((p) => /^feat\(recheck\): (an opt-in )?slim payload|^feat\(recheck\): a slim payload/.test(p));
    assert.ok(log498 && /changes the default/.test(log498), 'the #498 CHANGELOG entry does not say that the later entry changes the default');
  }
  const spec250 = readRel('docs/specs/' + name);
  const stale = spec250.split('\n').filter((l) => /delta is OPT-IN|opt-in by proof|Delta is off by default|leave `AAI_RECHECK_MODE` unset \(the default\)|unset \(the default\) keeps/.test(l));
  assert.deepEqual(stale, [], 'SPEC-0250 still states the old default');
  // wording after the flip (remediation round 2): no present-tense off/opt-in claim in SPEC-0250's risk line,
  // the binding entry's CHANGELOG heading does not call the mode opt-in (the #498 heading keeps its merged text: aai-release
  // TEST-024 forbids rewriting an unreleased heading present at the merge-base), and a vendored comment that names what recheck reads
  assert.deepEqual(spec250.split('\n').filter((l) => /the mode is off unless/i.test(l)), [], 'SPEC-0250 still says the mode is off unless exported');
  for (const notes of noteVersions) {
    const headings = notes.split('\n').filter((l) => /^## \[(?:unreleased|v[^\]]+)\] — /.test(l) && /recheck/i.test(l));
    assert.ok(headings.length >= 2, 'both recheck CHANGELOG headings present: ' + JSON.stringify(headings));
    assert.deepEqual(headings.filter((l) => /bind each judged/.test(l) && /opt-in|off by default/i.test(l)), [], 'the binding CHANGELOG heading calls the mode opt-in');
    assert.ok(headings.some((l) => /bind each judged/.test(l)), 'the binding CHANGELOG heading is present');
  }
  const ae = readRel('.aai/scripts/append-event.mjs');
  assert.ok(!/reads them back|opt-in default|decide whether the next round may run/.test(ae), 'append-event.mjs still says recheck reads the stamps or an opt-in default');
  assert.ok(/does\s+not\s+read\s+them/.test(ae.replace(/\n\s*\/\/\s*/g, ' ')), 'append-event.mjs does not say the stamps are telemetry');
});

test('reports the native platform used for verification', (context) => {
  const expected = process.env.AAI_ROLLED_DOCS_EXPECT_PLATFORM;
  if (expected) assert.equal(process.platform, expected);
  context.diagnostic(`Node ${process.version} on ${process.platform}/${process.arch}`);
});

test('TEST-001 the production transform preserves the exact heading and rejects malformed entries', () => {
  const title = 'fix: representative release entry';
  const header = '## [unreleased]';
  const entry = `## [unreleased] — ${title}`;
  const ordinary = ['# Changes', '', header, '', entry, '', 'Body.', ''].join('\n');
  uniqueHeading(ordinary, title);
  const rolled = productionRollup(ordinary);
  assert.ok(rolled.includes(`## [v2099.01.01] — ${title}`));
  uniqueHeading(rolled, title);
  assert.throws(() => uniqueHeading(rolled + `\n${entry}\n`, title), /exactly one release heading/);
  assert.throws(() => uniqueHeading(ordinary.replace(entry, ''), title), /exactly one release heading/);
  const renamed = ordinary.replace(entry, `${entry} (obsolete)`);
  assert.throws(() => uniqueHeading(renamed, title), /exactly one release heading/, 'unreleased title with a suffix');
  assert.throws(() => uniqueHeading(productionRollup(renamed), title), /exactly one release heading/, 'rolled title with a suffix');
});

test('release rehearsal suppresses Git global configuration on the native platform', () => {
  const env = cleanEnvironment({ ...process.env, GIT_CONFIG_GLOBAL: 'should-not-be-used' });
  const config = execFileSync('git', ['config', '--global', '--list'], { cwd: PROJECT_ROOT, env, encoding: 'utf8' });
  assert.equal(config.trim(), '');
});

test('release rehearsal discovers the documentation reader separately from runtime suites', () => {
  const { readers } = discover(PROJECT_ROOT);
  assert.equal(readers.filter((file) => file === 'tests/skills/lib/rolled-docs.test.mjs').length, 1);
  for (const file of [
    'tests/skills/test-aai-merge-cleanup.sh',
    'tests/skills/test-aai-metrics.sh',
    'tests/skills/test-aai-recheck.sh',
    'tests/skills/lib/recheck.test.mjs',
  ]) {
    assert.ok(!readers.includes(file), `the release rehearsal still selects ${file}`);
  }
});

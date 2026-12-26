#!/usr/bin/env node
// security-audit.mjs — /aai-security-audit (spec-security-audit-with-remediation).
//
// REPORT (default, read-only):
//   node .aai/scripts/security-audit.mjs [--out <dir>] [--json] [--offline]
//        [--private <name|@scope>[,...]] [--public <name|@scope/*|owner/*>[,...]]
//        [--verdicts <file>] [--advisory-url <url>]
//     Committed secrets (rule and place only, never a value), known
//     vulnerabilities for the versions in use, risky shell and Node patterns.
//     Writes ONE report pair under --out (default docs/ai/reports):
//     security-audit-<stamp>.md and .json. Nothing else is written.
//     The advisory lookup sends package names only, to the OSV database, and
//     only names whose public origin the files record or --public marks; the
//     report names every other one. --private always wins; --offline sends
//     nothing. Each part runs in a process of its own for at most 10 minutes; one
//     that hangs or crashes reads "not completed" and the report is still written. --verdicts is a reviewer's file:
//     { "<finding id>": { "status": "confirmed|false-positive|unverified", "reason": "..." } }
//
// REMEDIATION (owner-approved, batched; the agent edits the files, this script
// keeps the order and the evidence):
//   --propose <id>[,<id>...]   docs/ai/security-audit/batch.json from confirmed findings
//   --approve --by <who>       only after the owner approved exactly this batch
//   --red <id> --test "<cmd>" --test-file <path>   the test fails before the fix
//   --green <id>               the same test passes and the finding is gone. For a pattern
//                              that is no proof: a line of the file that is not judged and
//                              was not there at --red needs --judged-by <who read it>
//   --verify [--sweep-cmd <c>] every test again, then the full sweep; red stops later batches
//   --verify --reverted        close a red or abandoned batch whose fixes were taken back
//   --status                   print the ledger
//   --propose, --red, --green and --verify scan again with the report options
//   given to --propose.
//
// EXIT CODES
//   0  report written / step done / sweep green; it says nothing about safety: the
//      shell and Node patterns are best-effort in every report, never complete
//   2  usage error
//   3  refused (nothing was recorded)
//   4  report written, but a part of the audit failed or was not completed: read its
//      Coverage table;
//      or an unexpected error stopped the step, named on stderr
//   5  sweep red (recorded)
//
// Node stdlib only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { exit, runMain, ExitSignal } from './lib/cli-pipe-guard.mjs';
import { loadOrDegrade } from './lib/runtime-file.mjs';
import { git, listTracked, NEEDS_READER, sortFindings, verdictOf, LIMITS, RULES } from './lib/security-audit-core.mjs';
import { OSV_URL } from './lib/security-advisories.mjs';
import { CLASSES, runPart, runCommand } from './lib/security-audit-runner.mjs';
import { T, S, BEST_EFFORT, addAll, byFile, linesText, join, fits, errorText, publish, say, warn, sayJson, sayReport, place, describe, renderMarkdown, writeReport, listOf, writeState, withoutLine } from './lib/security-output.mjs';

const STATE_DIR = 'docs/ai/security-audit';
const BATCH = `${STATE_DIR}/batch.json`;
const LEDGER = `${STATE_DIR}/ledger.jsonl`;
const TEST_TIMEOUT_MS = 10 * 60 * 1000;
// through the canonical test dispatcher (.aai/AGENTS.md)
const DEFAULT_SWEEP = process.platform === 'win32'
  ? 'env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 bash tests/skills/test-framework.sh'
  : 'env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh';
let ROOT = process.cwd();

function refuse(msg) { warn(T`REFUSED: ${msg}`); exit(3); }
function usage(code, msg) {
  if (msg) warn(T`security-audit: ${msg}`);
  (code === 0 ? say : warn)(T`Usage: security-audit.mjs [--out <dir>] [--json] [--offline] [--private <names>] [--public <names>] [--verdicts <file>] [--advisory-url <url>]
       security-audit.mjs --propose <id>[,<id>...] | --approve --by <who> | --red <id> --test "<command>" --test-file <path>
                          | --green <id> [--judged-by <who>] | --verify [--reverted] [--sweep-cmd <command>] | --status`);
  exit(code);
}

function parseArgs(argv) {
  const a = { mode: 'report', scan: { offline: false, url: OSV_URL, privateNames: [], publicNames: [], verdicts: null } };
  const values = { '--out': 'out', '--by': 'by', '--judged-by': 'judgedBy', '--test': 'test', '--test-file': 'testFile', '--sweep-cmd': 'sweepCmd' };
  const once = new Set();
  // a value that cannot be written down again must not be dropped in silence
  if (argv.some((x) => !fits('typed', x))) usage(2, T`an argument holds a control character or has the shape of a secret`);
  const modes = { '--propose': true, '--red': true, '--green': true, '--approve': false, '--verify': false, '--status': false };
  for (let i = 0; i < argv.length; i += 1) {
    const t = argv[i];
    const val = () => { if (i + 1 >= argv.length || argv[i + 1].startsWith('--')) usage(2, T`${S.typed(t)} needs a value`); i += 1; return argv[i]; };
    if (!['--private', '--public'].includes(t) && t.startsWith('--') && once.has(t)) usage(2, T`${S.typed(t)} is given twice`);
    once.add(t);
    if (t === '--help' || t === '-h') usage(0);
    else if (t === '--json') a.json = true;
    else if (t === '--offline') a.scan.offline = true;
    else if (t === '--reverted') a.reverted = true;
    else if (t === '--private' || t === '--public') {
      const names = val().split(',').map((x) => x.trim()).filter(Boolean);
      if (!names.length) usage(2, T`${S.typed(t)} holds no name`);
      if (t === '--public' && names.some((n) => /\*/.test(n.replace(/^@?[^/*]+\/\*$/, '')))) usage(2, T`--public takes a name, @scope/* or owner/*`);
      // such a name is never sent, and it must not be written into the batch file
      if (names.some((n) => !fits('listed', n))) usage(2, T`${S.typed(t)} takes package names; one of these does not have the shape of one, and such a name is never sent`);
      a.scan[t === '--private' ? 'privateNames' : 'publicNames'].push(...names);
    }
    else if (t === '--verdicts') a.scan.verdicts = path.resolve(val());
    else if (t === '--advisory-url') {
      a.scan.url = val().replace(/\/+$/, '');
      if (!fits('source', a.scan.url) || (!/^https:\/\/[^/@\s]+(?:\/[^@\s]*)?$/.test(a.scan.url) && !/^http:\/\/(127\.0\.0\.1|localhost|\[::1\])(:\d+)?$/.test(a.scan.url))) usage(2, T`--advisory-url must be https without a user name, or http on this machine`);
    } else if (t in values) a[values[t]] = val();
    else if (t in modes) {
      if (a.mode !== 'report') usage(2, T`${S.typed(t)} cannot be combined with --${S.typed(a.mode)}`);
      a.mode = t.slice(2);
      if (modes[t]) a.ids = val().split(',').map((s) => s.trim()).filter(Boolean);
    } else usage(2, T`unknown argument`);
  }
  if (a.judgedBy && (a.mode !== 'green' || !fits('prose', a.judgedBy))) usage(2, T`--judged-by takes a plain name and belongs to --green`);
  return a;
}

const abs = (r) => path.join(ROOT, r);
const stampNow = () => new Date().toISOString().replace(/\.\d+Z$/, 'Z').replace(/[-:]/g, '');

// JSON errors quote the text they could not parse, so none is ever passed on.
function readJson(file, onError) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return onError(); }
}

function loadVerdicts(file) {
  if (!file) return {};
  const v = readJson(file, () => usage(2, T`--verdicts: the file cannot be read as JSON`));
  if (!v || typeof v !== 'object' || Array.isArray(v)) usage(2, T`--verdicts: want an object keyed by finding id`);
  for (const [id, x] of Object.entries(v)) if (!x || !['confirmed', 'false-positive', 'unverified'].includes(x.status) || typeof x.reason !== 'string' || !x.reason) usage(2, T`--verdicts: ${S.id(id)} needs a status (confirmed, false-positive or unverified) and a reason`);
  return v;
}

// ------------------------------------------------------------------ scan

// classes: which parts to scan (the remediation steps skip the secrets). Each one runs in a
// process of its own, one after another; one that does not come to its end costs its rows only.
// list: the file that will hold every line not judged, for the report. keysFor: files whose
// lines that are not judged are compared by the remediation steps.
async function scan(opts, { classes = CLASSES, list = null, keysFor = [] } = {}) {
  const verdicts = loadVerdicts(opts.verdicts);
  // the numbers that stand for withheld paths; without them such a path is only "(withheld path)"
  try { listTracked(ROOT); } catch { /* each part names the same error */ }
  const coverage = []; const unread = []; let findings = []; const notes = new Map(); const held = new Set(); const ran = {};
  const { offline, url, privateNames, publicNames, recheck } = opts;
  for (const cls of classes) {
    const r = await runPart(cls, { root: ROOT, opts: { offline, url, privateNames, publicNames, recheck: recheck === true }, list, keysFor });
    ran[cls] = r.done || {}; addAll(findings, r.findings); coverage.push(...r.coverage); addAll(unread, r.done?.unread || []);
    for (const n of [...r.notes, ...(r.done?.gaps || []).map((g) => g.text)]) notes.set(String(n), n);
    for (const g of r.done?.gaps || []) if (g.held) held.add(String(g.text));
    if (r.done) ran.files = new Set(r.files);
  }
  for (const f of findings) if (Object.hasOwn(verdicts, f.id)) { f.status = verdicts[f.id].status; f.reason = T`reviewer: ${S.prose(verdicts[f.id].reason)}`; }
  if (classes === CLASSES) for (const id of Object.keys(verdicts)) if (!findings.some((f) => f.id === id)) notes.set(id, T`--verdicts names ${S.id(id)}, which is not a finding of this run`);
  findings = sortFindings(findings);
  const { components = [], gaps = [] } = ran.vulnerability || {}; const { unjudged = [], seen = {}, keys = [] } = ran['risky-pattern'] || {};
  return { findings, components, coverage, notes: [...notes.values()], held, gaps, unread, unjudged, keys, files: ran.files || new Set(), seen: { shell: new Set(seen.shell), node: new Set(seen.node) }, failed: coverage.some((c) => ['failed', 'not completed'].includes(c.status)) };
}

// ------------------------------------------------------------------ report

async function report(a) {
  const outDir = path.resolve(a.out || abs('docs/ai/reports'));
  try { fs.mkdirSync(outDir, { recursive: true }); fs.accessSync(outDir, fs.constants.W_OK); } catch (e) { usage(2, T`the report directory cannot be written (${S.code(e.code)})`); }
  const stamp = stampNow();
  const base = path.join(outDir, `security-audit-${stamp}`);
  const r = await scan(a.scan, { list: listOf(base) });
  const rel = path.relative(fs.realpathSync(ROOT), path.join(fs.realpathSync(outDir), 'x.md'));
  const inRepo = !rel.startsWith('..') && !path.isAbsolute(rel);
  if (inRepo && spawnSync('git', ['check-ignore', '-q', rel], { cwd: ROOT, timeout: 60000, killSignal: 'SIGKILL' }).status !== 0) r.notes.push(T`the report directory is not ignored by git: do not commit this report while a finding is open`);
  const result = publish('result', { stamp, verdict: verdictOf(r.coverage, r.findings), coverage: r.coverage, findings: r.findings, components: r.components, notes: r.notes, limits: LIMITS });
  writeReport(base, result, renderMarkdown(result, RULES), publish('unjudged', { stamp, parts: r.unjudged }));
  // on the terminal the names that were held back are one line
  const { held } = r; const brief = r.notes.filter((n) => !held.has(String(n))); if (held.size) brief.push(T`${held.size} package name${held.size === 1 ? T`` : T`s`} held back and not looked up; the report names each with its reason`);
  if (a.json) sayJson(result); else sayReport(result, base, brief);
  if (r.failed) exit(4);
}

// ------------------------------------------------------------------ remediation

function readLedger() {
  if (!fs.existsSync(abs(LEDGER))) return [];
  let rows = null;
  try { rows = fs.readFileSync(abs(LEDGER), 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l)); } catch { /* refused below */ }
  return rows && rows.every((e) => e && typeof e === 'object') ? rows : refuse(T`the ledger cannot be read: ${S.path(LEDGER)}`);
}
const saveBatch = (b) => writeState(abs(STATE_DIR), path.basename(BATCH), b);
const record = (b, entry) => writeState(abs(STATE_DIR), path.basename(LEDGER), publish('ledger', { batch_id: b.batch_id, at: new Date().toISOString(), ...entry }), { append: true });
const itemsDigest = (b) => createHash('sha256').update(JSON.stringify([b.batch_id, b.items, b.scan])).digest('hex');
function readBatch() {
  const { status, data } = loadOrDegrade(abs(BATCH), { isShape: (b) => b && typeof b.batch_id === 'string' && Array.isArray(b.items) && b.items.every((i) => i && fits('id', i.id) && fits('path', i.file)) });
  if (status === 'absent') refuse(T`no batch at ${S.path(BATCH)}; run --propose first`);
  return status === 'ok' ? data : refuse(T`${S.path(BATCH)} cannot be read`);
}

// A started batch must end in pass or a proven revert before anything else.
function requireNoOpenBatch(except = null) {
  const lastOfBatch = new Map();
  for (const e of readLedger()) if (e.status !== 'approved') lastOfBatch.set(e.batch_id, e);
  lastOfBatch.delete(except);
  for (const [id, last] of lastOfBatch) {
    if (last.status === 'red') refuse(T`the sweep of batch ${S.batch(id)} is red; fix it and run --verify, or take the fixes back and run --verify --reverted`);
    if (!['pass', 'reverted', 'red'].includes(last.status)) refuse(T`batch ${S.batch(id)} is started but not verified; finish it with --verify, or take it back and run --verify --reverted`);
  }
}

async function rescan(opts, keysFor = []) {
  const r = await scan({ ...opts, verdicts: null, recheck: true }, { classes: ['vulnerability', 'risky-pattern'], keysFor });
  if (r.failed) refuse(T`the findings could not be checked again: ${join(r.coverage.filter((c) => ['failed', 'not completed'].includes(c.status)).map((c) => T`${S.prose(c.part)}: ${c.reason}`), '; ')}`);
  return r;
}
// Still there: the same rule in the same file, or the same advisory for the
// same package in the same file, whatever the version is now.
function stillReported(findings, item) {
  return item.class === 'vulnerability'
    ? findings.filter((f) => f.class === 'vulnerability' && f.file === item.file && f.package === item.package && f.advisory === item.advisory && f.in_range !== 'no')
    : findings.filter((f) => f.id === item.id);
}

// The lines of a file that the pattern check knows it did not judge, each with a digest of its text.
const notJudged = ({ keys }, file) => keys.filter((k) => k.file === file).flatMap((k) => k.lines.map((l) => ({ file, ...l })));
const patternFiles = (items) => items.filter((i) => i.class === 'risky-pattern').map((i) => i.file);
const keysOf = (lines) => lines.map((l) => l.key);
const times = (keys) => { const n = new Map(); for (const k of keys || []) n.set(k, (n.get(k) || 0) + 1); return n; };
// The lines that `known` (text → how often) does not hold, or holds less often.
function newLines(lines, known) {
  const n = new Map();
  return lines.filter(({ key }) => { n.set(key, (n.get(key) || 0) + 1); return n.get(key) > (known(key) || 0); });
}
// 'gone': the file is not scanned any more; 'open': it is not read to its end.
const kindOf = (item) => (item.rule.startsWith('node-') ? 'node' : 'shell');
function unseenOf({ files, seen, unread }, item) {
  if (item.class === 'vulnerability' ? !files.has(item.file) : !seen[kindOf(item)].has(item.file)) return 'gone';
  return unread.includes(item.file) ? 'open' : null;
}
const unseenText = (item, unseen) => (unseen === 'open' ? T`${S.path(item.file)} cannot be read to its end` : item.class === 'vulnerability' ? T`${S.path(item.file)} is no longer read` : T`${S.path(item.file)} is no longer read as a ${S.prose(kindOf(item))} file`);

// How many lines of the item's file its rule reports; a fix must lower it, so
// that a rewritten line with the same defect is not taken for a fix.
const ruleLines = (findings, item) => findings.filter((f) => f.class === 'risky-pattern' && f.file === item.file && f.rule === item.rule).reduce((n, f) => n + f.lines.length, 0);

async function propose(a) {
  requireNoOpenBatch();
  const r = await scan(a.scan);
  if (r.failed) warn(T`NOTE: a part of the audit failed or was not completed; run the report and read its Coverage table`);
  const items = []; const refused = [];
  for (const id of new Set(a.ids)) {
    const f = r.findings.find((x) => x.id === id);
    if (!f) refuse(T`${S.id(id)} is not a finding of this run; run the report again with the same options`);
    if (f.class === 'secret') refused.push({ id, reason: T`a secret is never changed by this skill; its owner rotates it and removes it` });
    else if (!fits('path', f.file)) refused.push({ id, reason: T`its path is withheld; rename the file or fix it by hand` });
    else if (f.status !== 'confirmed') refused.push({ id, reason: T`the finding is ${S.prose(f.status)}; only a confirmed finding is fixed (give a verdict with --verdicts)` });
    else {
      const { class: cls, rule, severity, file, lines, package: pkg, ecosystem, version, advisory, affected_range: range, evidence, reason } = f;
      items.push({ id, class: cls, rule, severity, file, lines, package: pkg, ecosystem, version, advisory, affected_range: range, evidence, reason });
    }
  }
  if (!items.length) refuse(T`no finding can enter a batch: ${join(refused.map((x) => T`${S.id(x.id)}: ${x.reason}`), '; ')}`);
  const b = publish('batch', { batch_id: `batch-${stampNow()}-${createHash('sha256').update(String(process.hrtime.bigint())).digest('hex').slice(0, 4)}`, approved: false, scan: a.scan, items, refused });
  saveBatch(b);
  say(T`Proposed ${S.batch(b.batch_id)}: ${items.length} item(s) admitted, ${refused.length} refused -> ${S.path(BATCH)}`);
  for (const x of b.refused) say(T`  REFUSED ${S.id(x.id)}: ${S.prose(x.reason)}`);
  for (const x of b.items) say(T`  ITEM ${S.id(x.id)}: ${describe(x)}`);
  say(T`Show the batch to the owner. Only after an explicit yes to exactly this batch run --approve --by <who>.`);
}

function approve(a) {
  if (!a.by) usage(2, T`--approve needs --by <who>`);
  requireNoOpenBatch();
  if (!fits('prose', a.by)) usage(2, T`--by takes a plain name`);
  const b = publish('batch', readBatch());
  if (b.approved) refuse(T`${S.batch(b.batch_id)} is already approved`);
  Object.assign(b, { approved: true, approved_by: a.by, approved_at: new Date().toISOString(), approved_items_sha256: itemsDigest(b) });
  saveBatch(b);
  record(b, { status: 'approved', approved_by: a.by, items: b.items.map((i) => i.id) });
  say(T`Approved ${S.batch(b.batch_id)} (${b.items.length} item(s)) by ${S.prose(a.by)}`);
}

function approvedBatch() {
  const b = readBatch();
  if (b.approved !== true) refuse(T`${S.batch(b.batch_id)} is not approved (run --approve --by <who> after the owner's explicit yes)`);
  if (b.approved_items_sha256 !== itemsDigest(b)) refuse(T`${S.batch(b.batch_id)} changed after its approval; propose and approve it again`);
  const steps = readLedger().filter((e) => e.batch_id === b.batch_id);
  const last = steps.at(-1);
  if (last && ['pass', 'reverted'].includes(last.status)) refuse(T`${S.batch(b.batch_id)} is closed (${S.prose(last.status)})`);
  return { b, steps };
}
function itemOf(b, a) {
  const item = a.ids.length === 1 && b.items.find((i) => i.id === a.ids[0]);
  return item || refuse(T`${join(a.ids.map((i) => S.id(i)))} is not one item of ${S.batch(b.batch_id)}`);
}
const lastOf = (steps, id, status) => steps.filter((e) => e.id === id && e.status === status).at(-1);

// The command's output is not kept or shown: it could hold a secret.
const runTest = (cmd) => runCommand(cmd, { cwd: ROOT, limit: TEST_TIMEOUT_MS });
function fileDigest(file) {
  try { return createHash('sha256').update(fs.readFileSync(abs(file))).digest('hex'); } catch { return refuse(T`the test file ${S.typed(file)} cannot be read`); }
}

// What could not be read in the item's file and in the lock files beside it.
function gapsOf(gaps, item) {
  const files = [item.file, ...['package-lock.json', 'npm-shrinkwrap.json'].map((f) => path.posix.join(path.posix.dirname(item.file), f))];
  return [...new Map(gaps.filter((g) => files.includes(g.file)).map((g) => { const t = withoutLine(g.text); return [String(t), t]; })).values()];
}
// The other files where the same package has the same advisory.
const elsewhere = (findings, item) => (item.class === 'vulnerability' ? [...new Set(findings.filter((f) => f.file !== item.file && f.ecosystem === item.ecosystem && f.package === item.package && f.advisory === item.advisory && f.in_range !== 'no').map((f) => f.file))] : []);

async function red(a) {
  if (!a.test || !a.testFile) usage(2, T`--red needs --test "<command>" and --test-file <path>`);
  // the command is written down, so it must not hold a secret
  if (!fits('command', a.test)) refuse(T`the test command has the shape of a secret or an address with a password; put it into the test file`);
  const { b, steps } = approvedBatch();
  requireNoOpenBatch(b.batch_id);
  const item = itemOf(b, a);
  if (lastOf(steps, item.id, 'fixed')) refuse(T`${S.id(item.id)} is already fixed in ${S.batch(b.batch_id)}`);
  const digest = fileDigest(a.testFile);
  const r = await rescan(b.scan, patternFiles([item])); const { findings, unread, gaps } = r;
  const there = stillReported(findings, item);
  if (!there.length) refuse(T`${S.id(item.id)} is no longer reported: the test must fail before the fix, not after it`);
  const rc = await runTest(a.test);
  if (rc === null) refuse(T`the test was stopped by a signal or the time limit; that is not a failing test`);
  if (rc === 0) refuse(T`the test passes before the fix, so it proves nothing about it`);
  if (rc === 126 || rc === 127) refuse(T`the test command could not be run (exit ${rc})`);
  record(b, { status: 'red-test', id: item.id, test: a.test, test_file: a.testFile, test_sha256: digest, rc, unread: unread.includes(item.file), gaps: gapsOf(gaps, item), elsewhere: elsewhere(findings, item), ...(item.class === 'risky-pattern' ? { rule_lines_after: ruleLines(findings, item) - there[0].lines.length, not_judged: keysOf(notJudged(r, item.file)) } : {}) });
  say(T`RED recorded for ${S.id(item.id)} (exit ${rc}). Apply the fix, then run --green ${S.id(item.id)}.`);
}

async function green(a) {
  const { b, steps } = approvedBatch();
  const item = itemOf(b, a);
  const before = lastOf(steps, item.id, 'red-test');
  if (!before) refuse(T`${S.id(item.id)} has no failing test recorded; run --red first`);
  const pattern = item.class === 'risky-pattern';
  const { lines, fresh, unseen } = await checkFixed(b, [item], steps, a);
  const reader = fresh.length || unseen ? a.judgedBy : null; const shown = new Set(keysOf(fresh));
  record(b, { status: 'fixed', id: item.id, test: before.test, test_file: before.test_file, rc: 0, ...(pattern ? { not_judged: keysOf(lines) } : {}), ...(reader ? { judged_by: reader, read: keysOf(lines).filter((k) => shown.has(k)) } : {}), ...(unseen ? { unseen } : {}) });
  if (lines.length) say(T`NOTE: not judged by the audit in this file: ${join(byFile(lines), ', ')}${fresh.length ? T`; new, read by ${S.prose(reader)}: ${join(byFile(fresh), ', ')}` : T``}. The audit compares the text of these lines only, not what they use from other lines.`);
  if (unseen) say(T`GREEN recorded, but not from the audit: ${unseenText(item, unseen)}. For ${S.id(item.id)} it rests on the test and on ${S.prose(reader)}. When every item is green run --verify.${pattern ? T` ${BEST_EFFORT}` : T``}`);
  else say(T`GREEN recorded for ${S.id(item.id)}: its test passes and it is no longer reported. When every item is green run --verify.${pattern ? T` ${BEST_EFFORT}` : T``}`);
}

// → for the last item: the lines of its file that are not judged, those of them that are new, and why its file is not seen.
// green: the arguments of --green; without them the state must be that of GREEN, and a file that was not seen is named.
async function checkFixed(b, items, steps, green = null) {
  const r = await rescan(b.scan, patternFiles(items)); const { findings, unread, gaps, components } = r; let lines = []; let fresh = []; let unseen = null;
  for (const item of items) {
    const before = lastOf(steps, item.id, 'red-test');
    if (fileDigest(before.test_file) !== before.test_sha256) refuse(T`${S.path(before.test_file)} changed after the failing run of ${S.id(item.id)}; it must be the same test`);
    const rc = await runTest(before.test);
    if (rc !== 0) refuse(T`the test of ${S.id(item.id)} does not pass (${rc === null ? T`stopped` : T`exit ${rc}`})`);
    if (unread.includes(item.file) && !before.unread) refuse(T`${S.path(item.file)} cannot be read to its end any more, so ${S.id(item.id)} cannot be checked`);
    if (item.class === 'vulnerability') {
      if (components.some((c) => c.ecosystem === item.ecosystem && c.name === item.package && c.advisories === null)) refuse(T`${S.name(item.package, item.ecosystem)} is no longer looked up, so ${S.id(item.id)} cannot be checked`);
      const fresh = gapsOf(gaps, item).filter((g) => !(before.gaps || []).includes(String(g)));
      if (fresh.length) refuse(T`${S.id(item.id)} cannot be checked: there is a new part that is not read (${join(fresh, '; ')})`);
      const moved = elsewhere(findings, item).filter((f) => !(before.elsewhere || []).includes(String(S.path(f))));
      if (moved.length) refuse(T`${S.id(item.id)} only moved: ${S.name(item.package, item.ecosystem)} still has ${S.advisory(item.advisory)} in ${join(moved.map((f) => S.path(f)))}`);
    }
    const left = stillReported(findings, item);
    if (left.length) refuse(T`${S.id(item.id)} is still reported: ${join(left.map((f) => place(publish('finding', f))), '; ')}`);
    if (item.class === 'risky-pattern' && ruleLines(findings, item) > before.rule_lines_after) refuse(T`${S.path(item.file)} still has a line of the same kind (${S.prose(item.rule)}) in place of the one of ${S.id(item.id)}`);
    // no longer reported is not the same as gone: a file that is not seen, or a new line that is not judged, needs a reader
    const pattern = item.class === 'risky-pattern'; const mine = steps.filter((e) => e.id === item.id); const own = mine.filter((e) => e.status === 'fixed').at(-1);
    unseen = unseenOf(r, item); lines = pattern ? notJudged(r, item.file) : [];
    if (green) {
      // known at every --red of this item, so that a second --red does not take in what the first one did not have
      const reds = mine.filter((e) => e.status === 'red-test').map((e) => times(e.not_judged)); fresh = newLines(lines, (k) => (k === NEEDS_READER ? 0 : Math.min(...reds.map((n) => n.get(k) || 0))));
      if (green.judgedBy && !pattern && !unseen) usage(2, T`--judged-by belongs to a pattern finding, or to a file that is no longer read`);
    } else {
      // known at its GREEN, or read by a named reader at the GREEN of another item of the file
      const same = new Set(b.items.filter((i) => i.file === item.file).map((i) => i.id));
      const read = [times(own.not_judged), ...steps.filter((e) => e.status === 'fixed' && same.has(e.id)).map((e) => times(e.read))]; fresh = newLines(lines, (k) => Math.max(...read.map((n) => n.get(k) || 0)));
    }
    const why = [];
    if (unseen && (green || own.unseen !== unseen)) why.push(unseenText(item, unseen));
    const isKept = (l) => green && l.key === NEEDS_READER; const kept = fresh.filter(isKept); const other = fresh.filter((l) => !isKept(l));
    if (kept.length) why.push(T`${S.path(item.file)} has ${linesText(kept.length)} that the secrets part reports and that ${kept.length === 1 ? T`is` : T`are`} not judged: ${join(byFile(kept), ', ')}; the audit keeps nothing of such a line, so it cannot tell whether it changed`);
    if (other.length) why.push(T`${S.path(item.file)} has ${linesText(other.length)} that ${other.length === 1 ? T`is not judged and was` : T`are not judged and were`} not there at ${green ? T`--red` : T`--green`}: ${join(byFile(other), ', ')}`);
    if (why.length && !green?.judgedBy) refuse(T`${join(why, '; ')}. The audit cannot tell whether ${S.id(item.id)} is fixed; read this, then run --green ${S.id(item.id)} --judged-by <who read it>`);
    if (unseen && !green) say(T`NOTE: ${unseenText(item, unseen)}; for ${S.id(item.id)} GREEN rests on the test and on ${S.prose(own.judged_by)}`);
  }
  return { lines, fresh, unseen };
}

async function verify(a) {
  const { b, steps } = approvedBatch();
  if (a.reverted) {
    if (!steps.some((e) => e.status !== 'approved')) refuse(T`${S.batch(b.batch_id)} was never started; propose another one`);
    const { findings } = await rescan(b.scan);
    // an item this batch did not touch, or whose file another change removed, is not in its way
    const gone = b.items.filter((i) => !stillReported(findings, i).length && lastOf(steps, i.id, 'red-test') && (lastOf(steps, i.id, 'fixed') || fs.existsSync(abs(i.file))));
    if (gone.length) refuse(T`not taken back: ${join(gone.map((i) => S.id(i.id)))} is not reported, so its change is still in place`);
  } else {
    const open = b.items.filter((i) => !lastOf(steps, i.id, 'fixed'));
    if (open.length) refuse(T`not fixed yet: ${join(open.map((i) => S.id(i.id)))} (--red, the fix, then --green)`);
    await checkFixed(b, b.items, steps);
  }
  // a project without the AAI test suite must name its own; a missing file is no failed sweep
  if (!a.sweepCmd && !fs.existsSync(abs('tests/skills/test-framework.sh'))) refuse(T`this repository has no default sweep (tests/skills/test-framework.sh); name the command of its full test run with --sweep-cmd. Nothing was run or recorded`);
  const cmd = a.sweepCmd || DEFAULT_SWEEP;
  if (!fits('command', cmd)) refuse(T`the sweep command has the shape of a secret or an address with a password`);
  say(T`Sweep, its output is not shown: ${S.command(cmd)}`);
  const s = spawnSync('bash', ['-c', cmd], { cwd: ROOT, stdio: 'ignore' });
  const rc = s.status === null ? 1 : s.status;
  const status = rc !== 0 ? 'red' : a.reverted ? 'reverted' : 'pass';
  record(b, { status, sweep: { cmd, rc } });
  say(T`VERIFY ${rc ? T`RED` : a.reverted ? T`REVERTED` : T`PASS`}: ${S.batch(b.batch_id)}, sweep exit ${rc}${rc ? T` — no other batch until it is fixed or taken back` : T``}${!rc && b.items.some((i) => i.class === 'risky-pattern') ? T`. ${BEST_EFFORT}` : T``}`);
  if (rc) exit(5);
}

function status() {
  const all = readLedger();
  if (!all.length) say(T`No batch recorded.`);
  for (const row of all) {
    const e = publish('ledger', row);
    say(T`${S.stamp(e.at)} ${S.batch(e.batch_id)} ${S.prose(e.status)}${e.id ? T` ${S.id(e.id)}` : T``}${Number.isInteger(e.sweep?.rc) ? T` sweep exit ${e.sweep.rc}` : T``}`);
  }
}

async function main() {
  const a = parseArgs(process.argv.slice(2));
  try { ROOT = fs.realpathSync(Buffer.from(git(process.cwd(), ['rev-parse', '--show-toplevel']).replace(/\n$/, ''), 'latin1').toString('utf8')); } catch { usage(2, T`not inside a git work tree`); }
  await { report, propose, approve, red, green, verify, status }[a.mode](a);
}

// An unexpected error is named by its kind only: its message may quote a file.
runMain(() => main(), {
  onError(e) {
    if (e instanceof ExitSignal) throw e;
    const [, file, line] = String(e.stack).match(/([\w-]+\.mjs):(\d+)/) || [];
    warn(T`security-audit: stopped by ${errorText(e)}${file ? T` at ${S.path(file)}:${Number(line)}` : T``}`);
    process.exitCode = 4;
  },
});

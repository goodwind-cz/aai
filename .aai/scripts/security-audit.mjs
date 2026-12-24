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
//     nothing. --verdicts is a reviewer's file:
//     { "<finding id>": { "status": "confirmed|false-positive|unverified", "reason": "..." } }
//
// REMEDIATION (owner-approved, batched; the agent edits the files, this script
// keeps the order and the evidence):
//   --propose <id>[,<id>...]   docs/ai/security-audit/batch.json from confirmed findings
//   --approve --by <who>       only after the owner approved exactly this batch
//   --red <id> --test "<cmd>" --test-file <path>   the test fails before the fix
//   --green <id>               the same test passes and the finding is gone
//   --verify [--sweep-cmd <c>] every test again, then the full sweep; red stops later batches
//   --verify --reverted        close a red or abandoned batch whose fixes were taken back
//   --status                   print the ledger
//   --propose, --red, --green and --verify scan again with the report options
//   given to --propose.
//
// EXIT CODES
//   0  report written / step done / sweep green
//   2  usage error
//   3  refused (nothing was recorded)
//   4  report written, but a part of the audit failed: read its Coverage table;
//      or an unexpected error stopped the step, named on stderr
//   5  sweep red (recorded)
//
// Node stdlib only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { exit, runMain, ExitSignal } from './lib/cli-pipe-guard.mjs';
import { atomicWrite, loadOrDegrade } from './lib/runtime-file.mjs';
import {
  git, readTracked, loadGateDetector, scanTrackedSecrets, scanHistorySecrets, loadAllowlist, secretFindings,
  scanRisky, findingId, scrub, scrubDeep, sortFindings, place, countFindings, verdictOf, renderMarkdown, LIMITS,
} from './lib/security-audit-core.mjs';
import { OSV_URL, UNSUPPORTED, isComponentFile, collectComponents, lookup, affectedOf, rangeText, inRange, severityOf, decide, listedPrivate, listedPublic } from './lib/security-advisories.mjs';

const SCRIPTS_DIR = path.dirname(fileURLToPath(import.meta.url));
const STATE_DIR = 'docs/ai/security-audit';
const BATCH = `${STATE_DIR}/batch.json`;
const LEDGER = `${STATE_DIR}/ledger.jsonl`;
const ALLOWLIST = 'docs/ai/secrets-allowlist.txt';
const TEST_TIMEOUT_MS = 10 * 60 * 1000;
// through the canonical test dispatcher (.aai/AGENTS.md)
const DEFAULT_SWEEP = process.platform === 'win32'
  ? 'env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 bash tests/skills/test-framework.sh'
  : 'env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh';
let ROOT = process.cwd();

const say = (s) => console.log(scrub(s));
function refuse(msg) { console.error(scrub(`REFUSED: ${msg}`)); exit(3); }
function usage(code, msg) {
  if (msg) console.error(scrub(`security-audit: ${msg}`));
  (code === 0 ? console.log : console.error)('Usage: security-audit.mjs [--out <dir>] [--json] [--offline] [--private <names>] [--public <names>] [--verdicts <file>] [--advisory-url <url>]\n'
    + '       security-audit.mjs --propose <id>[,<id>...] | --approve --by <who> | --red <id> --test "<command>" --test-file <path>\n'
    + '                          | --green <id> | --verify [--reverted] [--sweep-cmd <command>] | --status');
  exit(code);
}

function parseArgs(argv) {
  const a = { mode: 'report', scan: { offline: false, url: OSV_URL, privateNames: [], publicNames: [], verdicts: null } };
  const values = { '--out': 'out', '--by': 'by', '--test': 'test', '--test-file': 'testFile', '--sweep-cmd': 'sweepCmd' };
  const once = new Set();
  const modes = { '--propose': true, '--red': true, '--green': true, '--approve': false, '--verify': false, '--status': false };
  for (let i = 0; i < argv.length; i += 1) {
    const t = argv[i];
    const val = () => { if (i + 1 >= argv.length || argv[i + 1].startsWith('--')) usage(2, `${t} needs a value`); i += 1; return argv[i]; };
    if (!['--private', '--public'].includes(t) && t.startsWith('--') && once.has(t)) usage(2, `${t} is given twice`);
    once.add(t);
    if (t === '--help' || t === '-h') usage(0);
    else if (t === '--json') a.json = true;
    else if (t === '--offline') a.scan.offline = true;
    else if (t === '--reverted') a.reverted = true;
    else if (t === '--private' || t === '--public') {
      const names = val().split(',').map((x) => x.trim()).filter(Boolean);
      if (!names.length) usage(2, `${t} holds no name`);
      if (t === '--public' && names.some((n) => /\*/.test(n.replace(/^@?[^/*]+\/\*$/, '')))) usage(2, '--public takes a name, @scope/* or owner/*');
      a.scan[t === '--private' ? 'privateNames' : 'publicNames'].push(...names);
    }
    else if (t === '--verdicts') a.scan.verdicts = path.resolve(val());
    else if (t === '--advisory-url') {
      a.scan.url = val().replace(/\/+$/, '');
      if (!/^https:\/\/[^/]+/.test(a.scan.url) && !/^http:\/\/(127\.0\.0\.1|localhost|\[::1\])(:\d+)?$/.test(a.scan.url)) usage(2, '--advisory-url must be https, or http on this machine');
    } else if (t in values) a[values[t]] = val();
    else if (t in modes) {
      if (a.mode !== 'report') usage(2, `${t} cannot be combined with --${a.mode}`);
      a.mode = t.slice(2);
      if (modes[t]) a.ids = val().split(',').map((s) => s.trim()).filter(Boolean);
    } else usage(2, 'unknown argument');
  }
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
  const v = readJson(file, () => usage(2, '--verdicts: the file cannot be read as JSON'));
  if (!v || typeof v !== 'object' || Array.isArray(v)) usage(2, '--verdicts: want an object keyed by finding id');
  for (const [id, x] of Object.entries(v)) if (!x || !['confirmed', 'false-positive', 'unverified'].includes(x.status) || typeof x.reason !== 'string' || !x.reason) usage(2, `--verdicts: ${id} needs a status (confirmed, false-positive or unverified) and a reason`);
  return v;
}

// ------------------------------------------------------------------ scan

// absent: tracked files that were not read, for example in a sparse checkout.
async function scanAdvisories(files, opts, { readable, absent }) {
  const texts = new Map([...files].filter(([f]) => isComponentFile(f)).map(([f, b]) => [f, Buffer.from(b, 'latin1').toString('utf8').replace(/^\ufeff/, '')]));
  const { components, gaps, unread } = collectComponents(texts);
  const known = (f) => isComponentFile(f) || UNSUPPORTED.has(path.posix.basename(f));
  for (const f of absent.filter(known)) gaps.push(`${f}: tracked but not read, so what it names is not looked up`);
  const unsupported = [...files.keys()].filter((f) => UNSUPPORTED.has(path.posix.basename(f)));
  if (unsupported.length) gaps.push(`version files this audit does not read: ${unsupported.join(', ')}`);
  decide(components, opts);
  // a mistyped --private entry must not send the name it was meant to hold back
  const typos = opts.recheck ? [] : opts.privateNames.filter((p) => !components.some((c) => listedPrivate(c.name, p)));
  for (const p of typos) gaps.push(`--private ${p} matches no name in use`);
  for (const p of opts.publicNames) if (!components.some((c) => listedPublic(c, p))) gaps.push(`--public ${p} matches no name in use`);
  const blocked = opts.offline ? '' : typos.length ? `--private ${typos.join(', ')} matches no name in use; correct or drop it` : readable ? '' : 'a tracked file cannot be read';
  const res = opts.offline || blocked ? { answers: new Map(), errors: new Map() } : await lookup(components, { base: opts.url });
  const names = new Set(components.map((c) => `${c.ecosystem} ${c.name}`)).size;
  const held = new Map(components.filter((c) => c.held).map((c) => [`${c.ecosystem} ${c.name}${c.unnamed ? ` in ${c.file}` : ''}`, c.held]));
  for (const [name, why] of [...held, ...res.errors]) gaps.push(`not looked up: ${name} (${why})`);
  const merged = new Map();
  for (const c of components) {
    const list = res.answers.get(`${c.ecosystem}\0${c.name}`);
    c.advisories = list ? list.length : null;
    for (const adv of list || []) {
      const aff = affectedOf(adv, c.ecosystem, c.name);
      const inside = inRange(aff, c.set);
      // one finding per file, package, advisory and version in use
      const key = [c.file, c.ecosystem, c.name, adv.id, c.version].join('\0');
      const line = c.line ? [c.line] : [];
      if (merged.has(key)) { const f = merged.get(key); for (const l of line) if (!f.lines?.includes(l)) f.lines?.push(l); continue; }
      merged.set(key, {
        id: findingId('vuln', c.file, c.ecosystem, c.name, adv.id, c.version), class: 'vulnerability', rule: 'known-advisory', severity: severityOf(adv),
        file: c.file, ...(line.length ? { line: c.line, lines: line } : {}), package: c.name, ecosystem: c.ecosystem, version: c.version,
        advisory: adv.id, aliases: (Array.isArray(adv.aliases) ? adv.aliases : []).map(String), affected_range: rangeText(aff), in_range: inside,
        evidence: `${adv.id} in the OSV database; the version in use is ${c.version}${c.note ? ` (${c.note})` : ''}`,
        status: { yes: 'confirmed', no: 'false-positive', unknown: 'unverified' }[inside],
        reason: {
          yes: 'the version in use is in the affected range; whether the affected code is reached here is not checked',
          no: 'the version in use is not in the affected range',
          unknown: c.set ? 'the reference can resolve to affected and to unaffected versions, or the range cannot be compared' : 'the version in use is not known from the file',
        }[inside],
      });
    }
  }
  const what = components.length ? `${names} package name(s) in use, ${held.size} of them held back` : 'no supported component found';
  let cov;
  if (blocked) cov = { status: 'failed', reason: `nothing was looked up: ${blocked}` };
  else if (res.errors.size) cov = { status: 'failed', reason: `${[...new Set(res.errors.values())].join('; ')}: ${res.errors.size} of ${names} name(s) got no answer, named in the notes` };
  else if (opts.offline) cov = { status: 'skipped', reason: `--offline: nothing was looked up; ${what}` };
  else if (gaps.length) cov = { status: 'partial', reason: `${what}; ${gaps.length} gap(s), named in the notes` };
  else cov = { status: 'complete', reason: components.length ? `${what}, looked up in OSV` : 'no supported component found' };
  return { findings: [...merged.values()], components: components.map(({ set, note, origin, contrary, unnamed, ...c }) => c), cov, notes: gaps, unread };
}

// classes: which parts to scan (the remediation steps skip the secrets).
async function scan(opts, classes = ['secret', 'vulnerability', 'risky-pattern']) {
  const verdicts = loadVerdicts(opts.verdicts);
  const { files, notes, errors, absent } = readTracked(ROOT);
  const coverage = []; const unread = []; let findings = []; let components = [];
  const readState = (reason) => (errors.length ? { status: 'failed', reason: errors.join('; ') } : { status: 'complete', reason });
  if (classes.includes('secret')) {
    const allow = loadAllowlist(files.get(ALLOWLIST));
    notes.push(...allow.notes);
    let detector = null; let why = '';
    try { detector = loadGateDetector(SCRIPTS_DIR); } catch (e) { why = e.message; }
    let tracked = new Set();
    try {
      if (!detector) throw new Error(why);
      const hits = await scanTrackedSecrets(files, detector);
      tracked = new Set(hits.map((h) => `${h.file}\0${h.text}`));
      findings.push(...secretFindings(hits, allow));
      coverage.push({ part: 'secrets in files', ...readState(`${files.size} tracked files as they are on disk`) });
    } catch (e) { coverage.push({ part: 'secrets in files', status: 'failed', reason: e.message }); }
    try {
      if (!detector) throw new Error(why);
      const { hits, commits } = await scanHistorySecrets(ROOT, detector, tracked);
      findings.push(...secretFindings(hits, allow));
      const shallow = git(ROOT, ['rev-parse', '--is-shallow-repository']).trim() === 'true';
      const read = commits ? `the lines added by ${commits} commits reachable from the refs of this clone` : 'no commits yet';
      coverage.push({ part: 'secrets in history', status: shallow ? 'partial' : 'complete', reason: shallow ? `shallow clone: only ${read}` : read });
    } catch (e) { coverage.push({ part: 'secrets in history', status: 'failed', reason: e.message }); }
  }
  if (classes.includes('vulnerability')) {
    const v = await scanAdvisories(files, opts, { readable: !errors.length, absent });
    findings.push(...v.findings); components = v.components; notes.push(...v.notes); unread.push(...v.unread);
    coverage.push({ part: 'advisories', ...v.cov });
  }
  if (classes.includes('risky-pattern')) {
    const r = scanRisky(files);
    findings.push(...r.findings); unread.push(...r.unbalanced);
    const shell = readState(`${r.counts.shell} shell files`);
    if (r.unbalanced.length && shell.status === 'complete') { shell.status = 'partial'; shell.reason = `${r.counts.shell} shell files; quotes or brackets could not be followed to the end of: ${r.unbalanced.join(', ')}`; }
    coverage.push({ part: 'shell patterns', ...shell }, { part: 'node patterns', ...readState(`${r.counts.node} Node files`) });
  }
  for (const f of findings) if (Object.hasOwn(verdicts, f.id)) { f.status = verdicts[f.id].status; f.reason = `reviewer: ${verdicts[f.id].reason}`; }
  if (classes.length === 3) for (const id of Object.keys(verdicts)) if (!findings.some((f) => f.id === id)) notes.push(`--verdicts names ${id}, which is not a finding of this run`);
  findings = sortFindings(findings);
  return { findings, components, coverage, notes, unread, failed: coverage.some((c) => c.status === 'failed') };
}

// ------------------------------------------------------------------ report

async function report(a) {
  const outDir = path.resolve(a.out || abs('docs/ai/reports'));
  try { fs.mkdirSync(outDir, { recursive: true }); fs.accessSync(outDir, fs.constants.W_OK); } catch (e) { usage(2, `the report directory cannot be written (${e.code})`); }
  const r = await scan(a.scan);
  const stamp = stampNow();
  const base = path.join(outDir, `security-audit-${stamp}`);
  const result = scrubDeep({
    stamp, verdict: verdictOf(r.coverage, r.findings), coverage: r.coverage, counts: countFindings(r.findings),
    findings: r.findings, components: r.components, notes: r.notes, limits: LIMITS,
  });
  const rel = path.relative(fs.realpathSync(ROOT), path.join(fs.realpathSync(outDir), 'x.md'));
  const inRepo = !rel.startsWith('..') && !path.isAbsolute(rel);
  if (inRepo && spawnSync('git', ['check-ignore', '-q', rel], { cwd: ROOT }).status !== 0) result.notes.push('the report directory is not ignored by git: do not commit this report while a finding is open');
  fs.writeFileSync(`${base}.md`, scrub(renderMarkdown(result)), { mode: 0o600 });
  fs.writeFileSync(`${base}.json`, `${JSON.stringify(result, null, 2)}\n`, { mode: 0o600 });
  if (a.json) console.log(JSON.stringify(result, null, 2));
  else {
    say(`Security audit ${stamp}`);
    say(result.verdict);
    for (const c of result.coverage) say(`  ${c.part}: ${c.status} — ${c.reason}`);
    const open = result.findings.filter((f) => f.status !== 'false-positive');
    for (const f of open.slice(0, 40)) say(`  ${f.id} ${f.status} ${f.severity} ${f.advisory || f.rule} ${place(f)}${f.package ? ` ${f.package} ${f.version}` : ''}`);
    if (open.length > 40) say(`  ... and ${open.length - 40} more in the report`);
    for (const n of result.notes) say(`  NOTE: ${n}`);
    say(`Report: ${base}.md (+ .json)`);
  }
  if (r.failed) exit(4);
}

// ------------------------------------------------------------------ remediation

function readLedger() {
  if (!fs.existsSync(abs(LEDGER))) return [];
  try { return fs.readFileSync(abs(LEDGER), 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l)); } catch { return refuse(`${LEDGER} cannot be read`); }
}
function writeState(file, body, append = false) {
  fs.mkdirSync(abs(STATE_DIR), { recursive: true });
  // open findings must not be committed by accident
  if (!fs.existsSync(abs(`${STATE_DIR}/.gitignore`))) fs.writeFileSync(abs(`${STATE_DIR}/.gitignore`), '*\n');
  (append ? fs.appendFileSync : atomicWrite)(abs(file), body);
}
const record = (b, entry) => writeState(LEDGER, `${JSON.stringify(scrubDeep({ batch_id: b.batch_id, at: new Date().toISOString(), ...entry }))}\n`, true);
const itemsDigest = (b) => createHash('sha256').update(JSON.stringify([b.batch_id, b.items, b.scan])).digest('hex');
function readBatch() {
  const { status, data } = loadOrDegrade(abs(BATCH), { isShape: (b) => b && typeof b.batch_id === 'string' && Array.isArray(b.items) });
  if (status === 'absent') refuse(`no batch at ${BATCH}; run --propose first`);
  return status === 'ok' ? data : refuse(`${BATCH} cannot be read`);
}

// A started batch must end in pass or a proven revert before anything else.
function requireNoOpenBatch(except = null) {
  const lastOfBatch = new Map();
  for (const e of readLedger()) if (e.status !== 'approved') lastOfBatch.set(e.batch_id, e);
  lastOfBatch.delete(except);
  for (const [id, last] of lastOfBatch) {
    if (last.status === 'red') refuse(`the sweep of batch ${id} is red; fix it and run --verify, or take the fixes back and run --verify --reverted`);
    if (!['pass', 'reverted', 'red'].includes(last.status)) refuse(`batch ${id} is started but not verified; finish it with --verify, or take it back and run --verify --reverted`);
  }
}

async function rescan(opts) {
  const r = await scan({ ...opts, verdicts: null, recheck: true }, ['vulnerability', 'risky-pattern']);
  if (r.failed) refuse(`the findings could not be checked again: ${r.coverage.filter((c) => c.status === 'failed').map((c) => `${c.part}: ${c.reason}`).join('; ')}`);
  return r;
}
// Still there: the same rule in the same file, or the same advisory for the
// same package in the same file, whatever the version is now.
function stillReported(findings, item) {
  return item.class === 'vulnerability'
    ? findings.filter((f) => f.class === 'vulnerability' && f.file === item.file && f.package === item.package && f.advisory === item.advisory && f.in_range !== 'no')
    : findings.filter((f) => f.id === item.id);
}

// How many lines of the item's file its rule reports; a fix must lower it, so
// that a rewritten line with the same defect is not taken for a fix.
const ruleLines = (findings, item) => findings.filter((f) => f.class === 'risky-pattern' && f.file === item.file && f.rule === item.rule).reduce((n, f) => n + f.lines.length, 0);

async function propose(a) {
  requireNoOpenBatch();
  const r = await scan(a.scan);
  if (r.failed) console.error('NOTE: a part of the audit failed; run the report and read its Coverage table');
  const items = []; const refused = [];
  for (const id of new Set(a.ids)) {
    const f = r.findings.find((x) => x.id === id);
    if (!f) refuse(`${id} is not a finding of this run; run the report again with the same options`);
    if (f.class === 'secret') refused.push({ id, reason: 'a secret is never changed by this skill; its owner rotates it and removes it' });
    else if (f.status !== 'confirmed') refused.push({ id, reason: `the finding is ${f.status}; only a confirmed finding is fixed (give a verdict with --verdicts)` });
    else {
      const { class: cls, rule, severity, file, lines, package: pkg, ecosystem, version, advisory, affected_range: range, evidence, reason } = f;
      items.push({ id, class: cls, rule, severity, file, lines, package: pkg, ecosystem, version, advisory, affected_range: range, evidence, reason });
    }
  }
  if (!items.length) refuse(`no finding can enter a batch: ${refused.map((x) => `${x.id}: ${x.reason}`).join('; ')}`);
  const b = scrubDeep({ batch_id: `batch-${stampNow()}-${createHash('sha256').update(String(process.hrtime.bigint())).digest('hex').slice(0, 4)}`, approved: false, scan: a.scan, items, refused });
  writeState(BATCH, `${JSON.stringify(b, null, 2)}\n`);
  say(`Proposed ${b.batch_id}: ${items.length} item(s) admitted, ${refused.length} refused -> ${BATCH}`);
  for (const x of b.refused) say(`  REFUSED ${x.id}: ${x.reason}`);
  for (const x of b.items) say(`  ITEM ${x.id}: ${x.advisory || x.rule} ${place(x)}`);
  say('Show the batch to the owner. Only after an explicit yes to exactly this batch run --approve --by <who>.');
}

function approve(a) {
  if (!a.by) usage(2, '--approve needs --by <who>');
  requireNoOpenBatch();
  const b = readBatch();
  if (b.approved) refuse(`${b.batch_id} is already approved`);
  Object.assign(b, { approved: true, approved_by: a.by, approved_at: new Date().toISOString(), approved_items_sha256: itemsDigest(b) });
  writeState(BATCH, `${JSON.stringify(b, null, 2)}\n`);
  record(b, { status: 'approved', approved_by: a.by, items: b.items.map((i) => i.id) });
  say(`Approved ${b.batch_id} (${b.items.length} item(s)) by ${a.by}`);
}

function approvedBatch() {
  const b = readBatch();
  if (b.approved !== true) refuse(`${b.batch_id} is not approved (run --approve --by <who> after the owner's explicit yes)`);
  if (b.approved_items_sha256 !== itemsDigest(b)) refuse(`${b.batch_id} changed after its approval; propose and approve it again`);
  const steps = readLedger().filter((e) => e.batch_id === b.batch_id);
  const last = steps.at(-1);
  if (last && ['pass', 'reverted'].includes(last.status)) refuse(`${b.batch_id} is closed (${last.status})`);
  return { b, steps };
}
function itemOf(b, a) {
  const item = a.ids.length === 1 && b.items.find((i) => i.id === a.ids[0]);
  return item || refuse(`${a.ids.join(', ')} is not one item of ${b.batch_id}`);
}
const lastOf = (steps, id, status) => steps.filter((e) => e.id === id && e.status === status).at(-1);

// The command's output is not kept or shown: it could hold a secret.
function runTest(cmd) {
  const r = spawnSync('bash', ['-c', cmd], { cwd: ROOT, stdio: 'ignore', timeout: TEST_TIMEOUT_MS });
  return r.error || r.signal ? null : r.status;
}
function fileDigest(file) {
  try { return createHash('sha256').update(fs.readFileSync(abs(file))).digest('hex'); } catch { return refuse(`the test file ${file} cannot be read`); }
}

// What could not be read in the item's file and in the lock files beside it.
function gapsOf(notes, item) {
  const files = [item.file, ...['package-lock.json', 'npm-shrinkwrap.json'].map((f) => path.posix.join(path.posix.dirname(item.file), f))];
  return [...new Set(notes.filter((n) => files.some((f) => n.startsWith(`${f}:`))).map((n) => n.replace(/:\d+: /, ': ')))];
}
// The other files where the same package has the same advisory.
const elsewhere = (findings, item) => (item.class === 'vulnerability' ? [...new Set(findings.filter((f) => f.file !== item.file && f.ecosystem === item.ecosystem && f.package === item.package && f.advisory === item.advisory && f.in_range !== 'no').map((f) => f.file))] : []);

async function red(a) {
  if (!a.test || !a.testFile) usage(2, '--red needs --test "<command>" and --test-file <path>');
  const { b, steps } = approvedBatch();
  requireNoOpenBatch(b.batch_id);
  const item = itemOf(b, a);
  if (lastOf(steps, item.id, 'fixed')) refuse(`${item.id} is already fixed in ${b.batch_id}`);
  const digest = fileDigest(a.testFile);
  const { findings, unread, notes } = await rescan(b.scan);
  const there = stillReported(findings, item);
  if (!there.length) refuse(`${item.id} is no longer reported: the test must fail before the fix, not after it`);
  const rc = runTest(a.test);
  if (rc === null) refuse('the test was stopped by a signal or the time limit; that is not a failing test');
  if (rc === 0) refuse('the test passes before the fix, so it proves nothing about it');
  if (rc === 126 || rc === 127) refuse(`the test command could not be run (exit ${rc})`);
  record(b, { status: 'red-test', id: item.id, test: a.test, test_file: a.testFile, test_sha256: digest, rc, unread: unread.includes(item.file), gaps: gapsOf(notes, item), elsewhere: elsewhere(findings, item), ...(item.class === 'risky-pattern' ? { rule_lines_after: ruleLines(findings, item) - there[0].lines.length } : {}) });
  say(`RED recorded for ${item.id} (exit ${rc}). Apply the fix, then run --green ${item.id}.`);
}

async function green(a) {
  const { b, steps } = approvedBatch();
  const item = itemOf(b, a);
  const before = lastOf(steps, item.id, 'red-test');
  if (!before) refuse(`${item.id} has no failing test recorded; run --red first`);
  await checkFixed(b, [item], steps);
  record(b, { status: 'fixed', id: item.id, test: before.test, test_file: before.test_file, rc: 0 });
  say(`GREEN recorded for ${item.id}. When every item is green run --verify.`);
}

async function checkFixed(b, items, steps) {
  const { findings, unread, notes, components } = await rescan(b.scan);
  for (const item of items) {
    const before = lastOf(steps, item.id, 'red-test');
    if (fileDigest(before.test_file) !== before.test_sha256) refuse(`${before.test_file} changed after the failing run of ${item.id}; it must be the same test`);
    const rc = runTest(before.test);
    if (rc !== 0) refuse(`the test of ${item.id} does not pass (${rc === null ? 'stopped' : `exit ${rc}`})`);
    if (unread.includes(item.file) && !before.unread) refuse(`${item.file} cannot be read to its end any more, so ${item.id} cannot be checked`);
    if (item.class === 'vulnerability') {
      if (components.some((c) => c.ecosystem === item.ecosystem && c.name === item.package && c.advisories === null)) refuse(`${item.package} is no longer looked up, so ${item.id} cannot be checked`);
      const fresh = gapsOf(notes, item).filter((g) => !before.gaps.includes(g));
      if (fresh.length) refuse(`${item.id} cannot be checked: there is a new part that is not read (${fresh.join('; ')})`);
      const moved = elsewhere(findings, item).filter((f) => !before.elsewhere.includes(f));
      if (moved.length) refuse(`${item.id} only moved: ${item.package} still has ${item.advisory} in ${moved.join(', ')}`);
    }
    const left = stillReported(findings, item);
    if (left.length) refuse(`${item.id} is still reported: ${left.map(place).join('; ')}`);
    if (item.class === 'risky-pattern' && ruleLines(findings, item) > before.rule_lines_after) refuse(`${item.file} still has a line of the same kind (${item.rule}) in place of the one of ${item.id}`);
  }
}

async function verify(a) {
  const { b, steps } = approvedBatch();
  if (a.reverted) {
    if (!steps.some((e) => e.status !== 'approved')) refuse(`${b.batch_id} was never started; propose another one`);
    const { findings } = await rescan(b.scan);
    // an item this batch did not touch, or whose file another change removed, is not in its way
    const gone = b.items.filter((i) => !stillReported(findings, i).length && lastOf(steps, i.id, 'red-test') && (lastOf(steps, i.id, 'fixed') || fs.existsSync(abs(i.file))));
    if (gone.length) refuse(`not taken back: ${gone.map((i) => i.id).join(', ')} is not reported, so its change is still in place`);
  } else {
    const open = b.items.filter((i) => !lastOf(steps, i.id, 'fixed'));
    if (open.length) refuse(`not fixed yet: ${open.map((i) => i.id).join(', ')} (--red, the fix, then --green)`);
    await checkFixed(b, b.items, steps);
  }
  const cmd = a.sweepCmd || DEFAULT_SWEEP;
  say(`Sweep: ${cmd}`);
  const s = spawnSync('bash', ['-c', cmd], { cwd: ROOT, stdio: ['ignore', 'inherit', 'inherit'] });
  const rc = s.status === null ? 1 : s.status;
  const status = rc !== 0 ? 'red' : a.reverted ? 'reverted' : 'pass';
  record(b, { status, sweep: { cmd, rc } });
  say(`VERIFY ${status.toUpperCase()}: ${b.batch_id}, sweep exit ${rc}${rc ? ' — no other batch until it is fixed or taken back' : ''}`);
  if (rc) exit(5);
}

function status() {
  const all = readLedger();
  if (!all.length) say('No batch recorded.');
  for (const e of all) say(`${e.at} ${e.batch_id} ${e.status}${e.id ? ` ${e.id}` : ''}${e.sweep ? ` sweep exit ${e.sweep.rc}` : ''}`);
}

async function main() {
  const a = parseArgs(process.argv.slice(2));
  try { ROOT = fs.realpathSync(Buffer.from(git(process.cwd(), ['rev-parse', '--show-toplevel']).replace(/\n$/, ''), 'latin1').toString('utf8')); } catch { usage(2, 'not inside a git work tree'); }
  await { report, propose, approve, red, green, verify, status }[a.mode](a);
}

// An unexpected error is named by its kind only: its message may quote a file.
runMain(() => main(), {
  onError(e) {
    if (e instanceof ExitSignal) throw e;
    console.error(`security-audit: stopped by an unexpected ${e.code || e.name} at ${String(e.stack).split('\n').find((l) => /\.mjs:\d+/.test(l))?.trim() || 'an unknown place'}`);
    process.exitCode = 4;
  },
});

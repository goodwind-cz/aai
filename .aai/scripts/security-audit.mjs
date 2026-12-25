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
import { loadOrDegrade } from './lib/runtime-file.mjs';
import {
  git, readTracked, loadGateDetector, scanTrackedSecrets, scanHistorySecrets, sameSecret, loadAllowlist, secretFindings,
  scanRisky, lineKeys, secretLines, NEEDS_READER, isTestFile, findingId, sortFindings, verdictOf, LIMITS, RULES,
} from './lib/security-audit-core.mjs';
import { OSV_URL, UNSUPPORTED, NPM_MENTIONS, isComponentFile, collectComponents, lookup, affectedOf, rangeText, inRange, severityOf, decide, listedPrivate, listedPublic } from './lib/security-advisories.mjs';
import { T, S, BEST_EFFORT, addAll, at, join, fits, errorText, publish, say, warn, sayJson, sayReport, place, describe, renderMarkdown, writeReport, listOf, writeState, withoutLine } from './lib/security-output.mjs';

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

// absent: tracked files that were not read, for example in a sparse checkout.
async function scanAdvisories(files, opts, { readable, absent }) {
  const texts = new Map([...files].filter(([f]) => isComponentFile(f)).map(([f, b]) => [f, Buffer.from(b, 'latin1').toString('utf8').replace(/^\ufeff/, '')]));
  const mentions = new Map([...files].filter(([f]) => NPM_MENTIONS.has(path.posix.basename(f))).map(([f, b]) => [f, Buffer.from(b, 'latin1').toString('utf8')]));
  const { components, against, gaps, unread } = collectComponents(texts, mentions);
  const more = (text, file = null) => gaps.push({ file, text });
  const known = (f) => isComponentFile(f) || UNSUPPORTED.has(path.posix.basename(f));
  for (const f of absent.filter(known)) more(T`${at(f)}: tracked but not read, so what it names is not looked up`, f);
  const unsupported = [...files.keys()].filter((f) => UNSUPPORTED.has(path.posix.basename(f)));
  if (unsupported.length) more(T`version files this audit does not read: ${join(unsupported.map((f) => at(f)))}`);
  decide(components, { ...opts, against });
  // a mistyped --private entry must not send the name it was meant to hold back
  const typos = opts.recheck ? [] : opts.privateNames.filter((p) => !components.some((c) => listedPrivate(c.name, p)));
  for (const p of typos) more(T`--private ${S.typed(p)} matches no name in use`);
  for (const p of opts.publicNames) if (!components.some((c) => listedPublic(c, p))) more(T`--public ${S.typed(p)} matches no name in use`);
  const blocked = opts.offline ? null : typos.length ? T`--private ${join(typos.map((p) => S.typed(p)))} matches no name in use; correct or drop it` : readable ? null : T`a tracked file cannot be read`;
  const res = opts.offline || blocked ? { answers: new Map(), errors: [] } : await lookup(components, { base: opts.url });
  const names = new Set(components.map((c) => `${c.ecosystem} ${c.name}`)).size;
  const nameOf = (c) => T`${S.prose(c.ecosystem)} ${S.name(c.name, c.ecosystem)}`;
  const heldNames = new Set();
  for (const c of components.filter((x) => x.held)) {
    const key = `${c.ecosystem} ${c.name}${c.unnamed ? ` ${c.file} ${c.line}` : ''}`;
    if (!heldNames.has(key)) more(c.unnamed ? T`not looked up: ${nameOf(c)} in ${at(c.file, c.line)} (${c.held})` : T`not looked up: ${nameOf(c)} (${c.held})`);
    heldNames.add(key);
  }
  const held = new Set(components.filter((c) => c.held).map((c) => `${c.ecosystem} ${c.name}`));
  for (const [c, why] of res.errors) more(T`not looked up: ${nameOf(c)} (${why})`);
  const merged = new Map();
  for (const c of components) {
    const list = res.answers.get(`${c.ecosystem}\0${c.name}`);
    c.advisories = list ? list.length : null;
    for (const adv of list || []) {
      const aff = affectedOf(adv, c.ecosystem, c.name);
      const inside = inRange(aff, c.set);
      // one finding per file, package, advisory and version in use
      const key = [c.file, c.ecosystem, c.name, adv.id, c.version].join('\0');
      const [id, version] = [S.advisory(adv.id), S.version(c.version)];
      const line = c.line ? [c.line] : [];
      if (merged.has(key)) { const f = merged.get(key); for (const l of line) if (!f.lines?.includes(l)) f.lines?.push(l); continue; }
      merged.set(key, {
        id: findingId('vuln', S.path(c.file), S.prose(c.ecosystem), S.name(c.name, c.ecosystem), id, version), class: 'vulnerability', rule: 'known-advisory', severity: severityOf(adv),
        file: c.file, ...(line.length ? { line: c.line, lines: line } : {}), package: c.name, ecosystem: c.ecosystem, version: c.version,
        advisory: adv.id, aliases: Array.isArray(adv.aliases) ? adv.aliases : [], affected_range: rangeText(aff), in_range: inside,
        evidence: T`${id} in the OSV database; the version in use is ${version}${c.note ? T` (${c.note})` : T``}`,
        status: { yes: 'confirmed', no: 'false-positive', unknown: 'unverified' }[inside],
        reason: {
          yes: T`the version in use is in the affected range; whether the affected code is reached here is not checked`,
          no: T`the version in use is not in the affected range`,
          unknown: c.set ? T`the reference can resolve to affected and to unaffected versions, or the range cannot be compared` : T`the version in use is not known from the file`,
        }[inside],
      });
    }
  }
  const what = components.length ? T`${names} package name(s) in use, ${held.size} of them held back` : T`no supported component found`;
  const said = new Map(res.errors.map(([, why]) => [String(why), why]));
  let cov;
  if (blocked) cov = { status: 'failed', reason: T`nothing was looked up: ${blocked}` };
  else if (res.errors.length) cov = { status: 'failed', reason: T`${join([...said.values()], '; ')}: ${res.errors.length} of ${names} name(s) got no answer, named in the notes` };
  else if (opts.offline) cov = { status: 'skipped', reason: T`--offline: nothing was looked up; ${what}` };
  else if (gaps.length) cov = { status: 'partial', reason: T`${what}; ${gaps.length} gap(s), named in the notes` };
  else cov = { status: 'complete', reason: components.length ? T`${what}, looked up in OSV` : what };
  return { findings: [...merged.values()], components, cov, gaps, unread };
}

// [{ file, line }] → one text per file with all its lines
function byFile(places) {
  const files = new Map();
  for (const { file, line } of places) { if (!files.has(file)) files.set(file, []); files.get(file).push(line); }
  return [...files].map(([file, [first, ...more]]) => T`${at(file, first)}${more.length ? T`,${join(more, ',')}` : T``}`);
}
// classes: which parts to scan (the remediation steps skip the secrets).
// list: the file that will hold every line not judged, for the report.
async function scan(opts, classes = ['secret', 'vulnerability', 'risky-pattern'], list = null) {
  const verdicts = loadVerdicts(opts.verdicts);
  const { files, notes, errors, absent } = readTracked(ROOT);
  const coverage = []; const unread = []; const unjudged = []; const gaps = []; let findings = []; let components = []; let seen = {};
  const readState = (reason) => (errors.length ? { status: 'failed', reason: join(errors, '; ') } : { status: 'complete', reason });
  // a file beyond the size limit of the detector is never read as clean
  const cutState = (c, cut) => ({ ...c, ...(cut.length ? { status: c.status === 'failed' ? 'failed' : 'partial', reason: T`${c.reason}; not read to the end, for their size: ${join(cut.map((f) => at(f)))}; only tokens with a shape of their own were looked for in the rest` } : {}), not_read: cut.length });
  if (classes.includes('secret')) {
    const allow = loadAllowlist(files.get(ALLOWLIST));
    addAll(notes, allow.notes);
    let detector = null; let why = null;
    try { detector = loadGateDetector(SCRIPTS_DIR); } catch (e) { why = e; }
    let tracked = new Set();
    try {
      if (!detector) throw why;
      const { hits, cut } = await scanTrackedSecrets(files, detector);
      tracked = new Set(hits.map(sameSecret));
      addAll(findings, secretFindings(hits, allow));
      coverage.push({ part: 'secrets in files', ...cutState(readState(T`${files.size} tracked files as they are on disk`), cut) });
    } catch (e) { coverage.push({ part: 'secrets in files', status: 'failed', reason: errorText(e) }); }
    try {
      if (!detector) throw why;
      const { hits, commits, cut } = await scanHistorySecrets(ROOT, detector, tracked);
      addAll(findings, secretFindings(hits, allow));
      const shallow = git(ROOT, ['rev-parse', '--is-shallow-repository']).trim() === 'true';
      const read = commits ? T`the lines added by ${commits} commits reachable from the refs of this clone` : T`no commits yet`;
      coverage.push({ part: 'secrets in history', ...cutState({ status: shallow ? 'partial' : 'complete', reason: shallow ? T`shallow clone: only ${read}` : read }, cut) });
    } catch (e) { coverage.push({ part: 'secrets in history', status: 'failed', reason: errorText(e) }); }
  }
  if (classes.includes('vulnerability')) {
    const v = await scanAdvisories(files, opts, { readable: !errors.length, absent });
    addAll(findings, v.findings); components = v.components; addAll(gaps, v.gaps); addAll(notes, v.gaps.map((g) => g.text)); addAll(unread, v.unread);
    coverage.push({ part: 'advisories', ...v.cov });
  }
  if (classes.includes('risky-pattern')) {
    const r = scanRisky(files); seen = r.seen;
    addAll(findings, r.findings); addAll(unread, r.partly.shell, r.partly.node);
    for (const [kind, what] of [['shell', T`shell files`], ['node', T`Node files`]]) {
      const c = readState(T`${r.seen[kind].size} ${what}`); if (c.status === 'complete') c.status = 'best-effort'; // never complete, whatever was found
      if (r.partly[kind].length && c.status !== 'failed') { c.reason = T`${c.reason}; not read to the end, because of open quotes or brackets, or for their size: ${join(r.partly[kind].map((f) => at(f)))}`; }
      const all = r.unknown[kind].map((u) => ({ ...u, test: isTestFile(u.file) })); const tests = all.filter((u) => u.test); const inFiles = new Set(tests.map((u) => u.file)).size;
      if (all.length) {
        // test files are counted here and listed in `list`; every other place is named here too
        const places = byFile(all.filter((u) => !u.test)); if (inFiles) places.push(T`${tests.length} lines in ${inFiles} test files`);
        c.reason = T`${c.reason}; ${all.length} lines not judged, because a word of the rules (a shell, a download, rm, eval, chmod) or a slash stands there in a form this audit does not read: ${join(places, ', ')}${list ? T`; every line is listed in ${S.typed(list)}` : T``}`;
        unjudged.push({ part: `${kind} patterns`, places: all });
      }
      coverage.push({ part: `${kind} patterns`, ...c, not_judged: all.length, not_judged_in_tests: tests.length, not_read: r.partly[kind].length });
    }
  }
  for (const f of findings) if (Object.hasOwn(verdicts, f.id)) { f.status = verdicts[f.id].status; f.reason = T`reviewer: ${S.prose(verdicts[f.id].reason)}`; }
  if (classes.length === 3) for (const id of Object.keys(verdicts)) if (!findings.some((f) => f.id === id)) notes.push(T`--verdicts names ${S.id(id)}, which is not a finding of this run`);
  findings = sortFindings(findings);
  return { findings, components, coverage, notes, gaps, unread, unjudged, files, seen, failed: coverage.some((c) => c.status === 'failed') };
}

// ------------------------------------------------------------------ report

async function report(a) {
  const outDir = path.resolve(a.out || abs('docs/ai/reports'));
  try { fs.mkdirSync(outDir, { recursive: true }); fs.accessSync(outDir, fs.constants.W_OK); } catch (e) { usage(2, T`the report directory cannot be written (${S.code(e.code)})`); }
  const stamp = stampNow();
  const base = path.join(outDir, `security-audit-${stamp}`);
  const r = await scan(a.scan, undefined, listOf(base));
  const rel = path.relative(fs.realpathSync(ROOT), path.join(fs.realpathSync(outDir), 'x.md'));
  const inRepo = !rel.startsWith('..') && !path.isAbsolute(rel);
  if (inRepo && spawnSync('git', ['check-ignore', '-q', rel], { cwd: ROOT }).status !== 0) r.notes.push(T`the report directory is not ignored by git: do not commit this report while a finding is open`);
  const result = publish('result', { stamp, verdict: verdictOf(r.coverage, r.findings), coverage: r.coverage, findings: r.findings, components: r.components, notes: r.notes, limits: LIMITS });
  writeReport(base, result, renderMarkdown(result, RULES), publish('unjudged', { stamp, parts: r.unjudged }));
  if (a.json) sayJson(result); else sayReport(result, base);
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

async function rescan(opts) {
  const r = await scan({ ...opts, verdicts: null, recheck: true }, ['vulnerability', 'risky-pattern']);
  if (r.failed) refuse(T`the findings could not be checked again: ${join(r.coverage.filter((c) => c.status === 'failed').map((c) => T`${S.prose(c.part)}: ${c.reason}`), '; ')}`);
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
async function notJudged({ unjudged, files }, file) {
  const places = unjudged.flatMap((u) => u.places).filter((p) => p.file === file); if (!places.length) return [];
  const body = files.get(file); const key = lineKeys(body, await secretLines(file, body, loadGateDetector(SCRIPTS_DIR)));
  return places.map((p) => ({ file, line: p.line, key: key(p.line) }));
}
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
  if (r.failed) warn(T`NOTE: a part of the audit failed; run the report and read its Coverage table`);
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
function runTest(cmd) {
  const r = spawnSync('bash', ['-c', cmd], { cwd: ROOT, stdio: 'ignore', timeout: TEST_TIMEOUT_MS });
  return r.error || r.signal ? null : r.status;
}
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
  const r = await rescan(b.scan); const { findings, unread, gaps } = r;
  const there = stillReported(findings, item);
  if (!there.length) refuse(T`${S.id(item.id)} is no longer reported: the test must fail before the fix, not after it`);
  const rc = runTest(a.test);
  if (rc === null) refuse(T`the test was stopped by a signal or the time limit; that is not a failing test`);
  if (rc === 0) refuse(T`the test passes before the fix, so it proves nothing about it`);
  if (rc === 126 || rc === 127) refuse(T`the test command could not be run (exit ${rc})`);
  record(b, { status: 'red-test', id: item.id, test: a.test, test_file: a.testFile, test_sha256: digest, rc, unread: unread.includes(item.file), gaps: gapsOf(gaps, item), elsewhere: elsewhere(findings, item), ...(item.class === 'risky-pattern' ? { rule_lines_after: ruleLines(findings, item) - there[0].lines.length, not_judged: keysOf(await notJudged(r, item.file)) } : {}) });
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
  const r = await rescan(b.scan); const { findings, unread, gaps, components } = r; let lines = []; let fresh = []; let unseen = null;
  for (const item of items) {
    const before = lastOf(steps, item.id, 'red-test');
    if (fileDigest(before.test_file) !== before.test_sha256) refuse(T`${S.path(before.test_file)} changed after the failing run of ${S.id(item.id)}; it must be the same test`);
    const rc = runTest(before.test);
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
    unseen = unseenOf(r, item); lines = pattern ? await notJudged(r, item.file) : [];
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
    if (kept.length) why.push(T`${S.path(item.file)} has ${kept.length} lines that the secrets part reports and that are not judged: ${join(byFile(kept), ', ')}; the audit keeps nothing of them, so it cannot tell whether they changed`);
    if (other.length) why.push(T`${S.path(item.file)} has ${other.length} lines that are not judged and were not there at ${green ? T`--red` : T`--green`}: ${join(byFile(other), ', ')}`);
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

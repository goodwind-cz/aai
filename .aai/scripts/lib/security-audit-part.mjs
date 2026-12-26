// security-audit-part.mjs — the child process of /aai-security-audit that reads one part:
// secrets, vulnerabilities or risky patterns (spec-security-audit-with-remediation D11).
// security-audit-runner.mjs starts it, gives it a job on standard input, reads its answers
// and ends it at the time limit. It is no command of its own.
//
// It tells: { at: <file it reads> }, { found: [findings] }, { row: <a finished row of the
// Coverage table> }, and at the end { done: ... }, or { stopped: <class of the error> }.
//
// Node stdlib only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import { Worker } from 'node:worker_threads';
import { fileURLToPath } from 'node:url';
import {
  git, readTracked, loadGateDetector, scanTrackedSecrets, scanHistorySecrets, sameSecret, loadAllowlist, secretFindings,
  scanRisky, lineKeys, secretLines, isTestFile, findingId,
} from './security-audit-core.mjs';
import { UNSUPPORTED, NPM_MENTIONS, isComponentFile, collectComponents, lookup, affectedOf, rangeText, inRange, severityOf, decide, listedPrivate, listedPublic } from './security-advisories.mjs';
import { T, S, AuditError, byFile, linesText, at, join, errorText, tell, clip } from './security-output.mjs';

const SCRIPTS_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const ALLOWLIST = 'docs/ai/secrets-allowlist.txt';
const reading = (file) => tell({ at: file === null ? null : clip(file) });
const found = (list) => { for (let i = 0; i < list.length; i += 200) tell({ found: list.slice(i, i + 200) }); };
const readState = (errors, reason) => (errors.length ? { status: 'failed', reason: join(errors, '; ') } : { status: 'complete', reason });

// ------------------------------------------------------------------ secrets

// a file beyond the size limit of the detector is never read as clean
const cutState = (c, cut) => ({ ...c, ...(cut.length ? { status: c.status === 'failed' ? 'failed' : 'partial', reason: T`${c.reason}; not read to the end, for their size: ${join(cut.map((f) => at(f)))}; only tokens with a shape of their own were looked for in the rest` } : {}), not_read: cut.length });
// a source that cannot be read is named as failed; any other error ends the part
const failed = (part, e) => { if (!(e instanceof AuditError)) throw e; return { part, status: 'failed', reason: errorText(e) }; };

async function secrets({ root }, { files, errors }) {
  const allow = loadAllowlist(files.get(ALLOWLIST));
  let detector = null; let why = null; let tracked = new Set(); let row;
  try { detector = loadGateDetector(SCRIPTS_DIR); } catch (e) { why = e; }
  try {
    if (!detector) throw why;
    const { hits, cut } = await scanTrackedSecrets(files, detector, reading);
    tracked = new Set(hits.map(sameSecret));
    found(secretFindings(hits, allow));
    row = { part: 'secrets in files', ...cutState(readState(errors, T`${files.size} tracked files as they are on disk`), cut) };
  } catch (e) { row = failed('secrets in files', e); }
  tell({ row });
  try {
    if (!detector) throw why;
    const { hits, commits, cut } = await scanHistorySecrets(root, detector, tracked, reading);
    found(secretFindings(hits, allow));
    const shallow = git(root, ['rev-parse', '--is-shallow-repository']).trim() === 'true';
    const read = commits ? T`the lines added by ${commits} commits reachable from the refs of this clone` : T`no commits yet`;
    row = { part: 'secrets in history', ...cutState({ status: shallow ? 'partial' : 'complete', reason: shallow ? T`shallow clone: only ${read}` : read }, cut) };
  } catch (e) { row = failed('secrets in history', e); }
  return { rows: [row], notes: allow.notes };
}

// ------------------------------------------------------------------ vulnerabilities

// absent: tracked files that were not read, for example in a sparse checkout.
async function vulnerabilities({ opts }, { files, errors, absent }) {
  const texts = new Map([...files].filter(([f]) => isComponentFile(f)).map(([f, b]) => [f, Buffer.from(b, 'latin1').toString('utf8').replace(/^\ufeff/, '')]));
  const mentions = new Map([...files].filter(([f]) => NPM_MENTIONS.has(path.posix.basename(f))).map(([f, b]) => [f, Buffer.from(b, 'latin1').toString('utf8')]));
  const { components, against, gaps, unread } = collectComponents(texts, mentions, reading);
  reading(null);
  const more = (text, file = null, held = false) => gaps.push({ file, text, held });
  const known = (f) => isComponentFile(f) || UNSUPPORTED.has(path.posix.basename(f));
  for (const f of absent.filter(known)) more(T`${at(f)}: tracked but not read, so what it names is not looked up`, f);
  const unsupported = [...files.keys()].filter((f) => UNSUPPORTED.has(path.posix.basename(f)));
  if (unsupported.length) more(T`version files this audit does not read: ${join(unsupported.map((f) => at(f)))}`);
  decide(components, { ...opts, against });
  // a mistyped --private entry must not send the name it was meant to hold back
  const typos = opts.recheck ? [] : opts.privateNames.filter((p) => !components.some((c) => listedPrivate(c.name, p)));
  for (const p of typos) more(T`--private ${S.typed(p)} matches no name in use`);
  for (const p of opts.publicNames) if (!components.some((c) => listedPublic(c, p))) more(T`--public ${S.typed(p)} matches no name in use`);
  const blocked = opts.offline ? null : typos.length ? T`--private ${join(typos.map((p) => S.typed(p)))} matches no name in use; correct or drop it` : errors.length ? T`a tracked file cannot be read` : null;
  const res = opts.offline || blocked ? { answers: new Map(), errors: [] } : await lookup(components, { base: opts.url });
  const names = new Set(components.map((c) => `${c.ecosystem} ${c.name}`)).size;
  const nameOf = (c) => T`${S.prose(c.ecosystem)} ${S.name(c.name, c.ecosystem)}`;
  const heldNames = new Set();
  for (const c of components.filter((x) => x.held)) {
    const key = `${c.ecosystem} ${c.name}${c.unnamed ? ` ${c.file} ${c.line}` : ''}`;
    if (!heldNames.has(key)) more(c.unnamed ? T`not looked up: ${nameOf(c)} in ${at(c.file, c.line)} (${c.held})` : T`not looked up: ${nameOf(c)} (${c.held})`, null, true);
    heldNames.add(key);
  }
  const held = new Set(components.filter((c) => c.held).map((c) => `${c.ecosystem} ${c.name}`));
  for (const [c, why] of res.errors) more(T`not looked up: ${nameOf(c)} (${why})`);
  const merged = new Map(); const oddOnes = new Set();
  for (const c of components) {
    const list = res.answers.get(`${c.ecosystem}\0${c.name}`);
    c.advisories = list ? list.length : null;
    for (const adv of list || []) {
      const aff = affectedOf(adv, c.ecosystem, c.name);
      const inside = inRange(aff, c.set);
      if (aff.odd && !oddOnes.has(adv)) { oddOnes.add(adv); more(T`${S.advisory(adv.id)} for ${nameOf(c)}: a part of this advisory has a form that is not understood`); }
      // one finding per file, package, advisory and version in use
      const key = [c.file, c.ecosystem, c.name, adv.id, c.version].join('\0');
      const [id, version] = [S.advisory(adv.id), S.version(c.version)];
      const line = c.line ? [c.line] : [];
      if (merged.has(key)) { const f = merged.get(key); for (const l of line) if (!f.lines?.includes(l)) f.lines?.push(l); continue; }
      merged.set(key, {
        id: findingId('vuln', S.path(c.file), S.prose(c.ecosystem), S.name(c.name, c.ecosystem), id, version), class: 'vulnerability', rule: 'known-advisory', severity: severityOf(adv),
        file: c.file, ...(line.length ? { line: c.line, lines: line } : {}), package: clip(c.name), ecosystem: c.ecosystem, version: clip(c.version),
        advisory: clip(adv.id), aliases: (Array.isArray(adv.aliases) ? adv.aliases : []).filter((x) => typeof x === 'string').map(clip), affected_range: rangeText(aff), in_range: inside,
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
  found([...merged.values()]);
  return { rows: [{ part: 'advisories', ...cov }], notes: [], components: components.map(({ ecosystem, name, version, file, line, held, advisories }) => ({ ecosystem, name: clip(name), version: clip(version), file, line, held, advisories })), gaps, unread };
}

// ------------------------------------------------------------------ risky patterns

// list: the file that will hold every line not judged, for the report.
// keysFor: files whose lines that are not judged get a digest of their text, for the remediation steps.
async function patterns({ list, keysFor }, { files, errors }) {
  const r = scanRisky(files, reading, found); const unjudged = []; const rows = [];
  for (const [kind, what] of [['shell', T`shell files`], ['node', T`Node files`]]) {
    const c = readState(errors, T`${r.seen[kind].size} ${what}`); if (c.status === 'complete') c.status = 'best-effort'; // never complete, whatever was found
    if (r.partly[kind].length && c.status !== 'failed') { c.reason = T`${c.reason}; not read to the end, because of open quotes or brackets, or for their size: ${join(r.partly[kind].map((f) => at(f)))}`; }
    const all = r.unknown[kind].map((u) => ({ ...u, test: isTestFile(u.file) })); const tests = all.filter((u) => u.test); const inFiles = new Set(tests.map((u) => u.file)).size;
    if (all.length) {
      // test files are counted here and listed in `list`; every other place is named here too
      const places = byFile(all.filter((u) => !u.test)); if (inFiles) places.push(T`${linesText(tests.length)} in ${inFiles} test file${inFiles === 1 ? T`` : T`s`}`);
      c.reason = T`${c.reason}; ${linesText(all.length)} not judged, because a word of the rules (a shell, a download, rm, eval, chmod) or a slash stands there in a form this audit does not read: ${join(places, ', ')}${list ? T`; every line is listed in ${S.typed(list)}` : T``}`;
      unjudged.push({ part: `${kind} patterns`, places: all });
    }
    rows.push({ part: `${kind} patterns`, ...c, not_judged: all.length, not_judged_in_tests: tests.length, not_read: r.partly[kind].length });
  }
  const keys = [];
  for (const file of new Set(keysFor)) {
    const places = unjudged.flatMap((u) => u.places).filter((p) => p.file === file); if (!places.length) continue;
    reading(file); const body = files.get(file); const key = lineKeys(body, await secretLines(file, body, loadGateDetector(SCRIPTS_DIR)));
    keys.push({ file, lines: places.map((p) => ({ line: p.line, key: key(p.line) })) });
  }
  return { rows, notes: [], unread: [...r.partly.shell, ...r.partly.node], unjudged, seen: { shell: [...r.seen.shell], node: [...r.seen.node] }, keys };
}

// ------------------------------------------------------------------ the job

// A thread of its own ends this process and all it started when the parent is gone, or
// long after the time limit: a loop in the main thread does not hold it up.
const WATCH = `const { workerData: w } = require('node:worker_threads');
setInterval(() => {
  let gone = process.uptime() * 1000 > w.until;
  try { process.kill(w.parent, 0); } catch (e) { gone = gone || e.code === 'ESRCH'; }
  if (gone || (w.group < 0 && process.ppid !== w.parent)) process.kill(w.group, 'SIGKILL');
}, 500);`;

try {
  const job = JSON.parse(fs.readFileSync(0, 'utf8'));
  new Worker(WATCH, { eval: true, workerData: { parent: job.parent, until: job.limit + 60000, group: process.platform === 'win32' ? process.pid : -process.pid } }).unref();
  const tracked = readTracked(job.root);
  const { notes, ...rest } = await { secret: secrets, vulnerability: vulnerabilities, 'risky-pattern': patterns }[job.part](job, tracked);
  tell({ done: { ...rest, notes: [...tracked.notes, ...notes], files: [...tracked.files.keys()] } });
} catch (e) { tell({ stopped: errorText(e) }); }
process.exit(0);

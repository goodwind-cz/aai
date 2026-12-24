#!/usr/bin/env node
//
// reconcile-telemetry.mjs — worktree-stranded committed telemetry reconciler
// (CHANGE-0039 / SPEC-0055-spec-worktree-telemetry-reconciliation.md).
//
// PURPOSE
//   STATE.yaml/LOOP_TICKS.jsonl are gitignored per-developer, so orchestration
//   and metrics-flush.mjs MUST run in the MAIN checkout. But docs/ai/METRICS.jsonl
//   and docs/ai/EVENTS.jsonl are COMMITTED-class shared ledgers. When a scope is
//   built in a git worktree, flush/an agent write the scope's ledger record(s)
//   into the MAIN checkout's working tree — never staged into the worktree's PR
//   branch — and they are LOST on branch/worktree cleanup (observed on PR #99).
//   This script, run FROM the scope tree at PR time, carries those stranded
//   lines onto the scope tree, append-only union deduped, and stages them —
//   then scrubs the exact carried lines from the source (carry-before-clean).
//
// CLI GRAMMAR (frozen)
//   node .aai/scripts/reconcile-telemetry.mjs --ref <slug>
//     [--metrics <path>] [--events <path>]   # repo-relative, default docs/ai/*
//     [--no-source-cleanup]                   # carry+stage only; skip source scrub
//     [--dry-run]                             # print the plan JSON, write nothing
//
// DETECTION (no STATE read — STATE is gitignored and absent in a worktree):
//   `git worktree list --porcelain` enumerates every linked worktree. The
//   CURRENT tree (`git rev-parse --show-toplevel`) is compared against that
//   list; every OTHER worktree is a candidate SOURCE. Zero siblings (a normal,
//   non-worktree checkout) is a verified no-op.
//
// HARVEST: for each sibling, per file, the committed bytes at that sibling's
//   HEAD (as a checkout holds them) must be an exact prefix of the file on
//   disk; the lines after that prefix are the uncommitted candidates. A file
//   absent at HEAD is uncommitted as a whole. A file that holds no line of the
//   ref is skipped before git is asked.
//
// REFUSAL (spec-large-ledger-loses-committed-lines D2): a ledger or committed
//   blob that cannot be read, committed bytes that are not that prefix, and a
//   ledger with staged or unmerged changes beside a line of the ref (a merge in
//   progress) each print `REFUSED <worktree>: <file>: <reason>` on stderr.
//   Nothing is carried from or removed in that file of that worktree; the other
//   worktrees are processed as usual and the run exits 3.
//
// FILTER: a METRICS candidate matches --ref when its parsed `ref_id` equals
//   the ref or `String(ref_id).split('/')` includes it (flush's `refMatches`
//   semantics). An EVENTS candidate matches when its `ref` equals the ref or
//   starts with `<ref>/` (the append-event PARENT/suffix rollup). Comment/
//   blank lines and unparseable JSON are always skipped — fail-safe, never a
//   speculative carry.
//
// CARRY: matched candidates are appended (source order, dedup by full-line
//   trimmed identity against the destination) onto the CURRENT tree's same
//   file, after its existing bytes; it is created fresh if absent. Changed destinations
//   are `git add`-ed. A post-write VERIFY confirms every carried line is
//   present; on mismatch the partial write is reverted and the run exits 1
//   (fail-closed) without touching the source.
//
// CLEAN (default on; `--no-source-cleanup` skips): once a candidate is
//   confirmed present in the destination, that EXACT uncommitted-added line
//   is removed from the SOURCE sibling's working tree. The source is read and
//   its committed prefix compared again first, and the write starts at the end
//   of that prefix, so committed bytes are not written.
//
// EXIT CONTRACT (frozen)
//   0 = reconciled (carried, reports counts) OR nothing to carry (reports why).
//   1 = a write happened and post-write VERIFY failed, a write/stage
//       operation raised an error, or the destination or the worktree list
//       could not be read — fail-closed, nonzero, ceremony STOPS.
//   2 = usage error (missing/invalid --ref, unknown flag); nothing written.
//   3 = done, except for the worktrees named REFUSED (--dry-run too).
//
// Node stdlib only (docs/TECHNOLOGY.md); no network; deterministic.

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { committedBytes } from './lib/git-blob.mjs';

const PREFIX = 'reconcile-telemetry';

function fail(msg, code = 2) {
  console.error(`${PREFIX}: ${msg}`);
  exit(code);
}

function parseArgs(argv) {
  const args = {
    ref: null,
    metrics: 'docs/ai/METRICS.jsonl',
    events: 'docs/ai/EVENTS.jsonl',
    noSourceCleanup: false,
    dryRun: false,
  };
  const rest = argv.slice(2);
  for (let i = 0; i < rest.length; i += 1) {
    const tok = rest[i];
    if (tok === '--ref') { args.ref = rest[++i]; }
    else if (tok === '--metrics') { args.metrics = rest[++i]; }
    else if (tok === '--events') { args.events = rest[++i]; }
    else if (tok === '--no-source-cleanup') { args.noSourceCleanup = true; }
    else if (tok === '--dry-run') { args.dryRun = true; }
    else fail(`unknown flag "${tok}"`);
  }
  if (!args.ref || args.ref.startsWith('--')) fail('missing or invalid --ref <slug>');
  if (!args.metrics || args.metrics.startsWith('--')) fail('missing value for --metrics');
  if (!args.events || args.events.startsWith('--')) fail('missing value for --events');
  return args;
}

// --- git helpers --------------------------------------------------------------

function git(cwd, gitArgs, { silent = false } = {}) {
  return execFileSync('git', gitArgs, {
    cwd,
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', silent ? 'ignore' : 'pipe'],
  });
}

function realpathOrSelf(p) {
  try { return fs.realpathSync(p); } catch { return path.resolve(p); }
}

function currentRoot() {
  let out;
  try { out = git(process.cwd(), ['rev-parse', '--show-toplevel']); }
  catch { fail('not inside a git working tree'); }
  return realpathOrSelf(out.trim());
}

// Every linked worktree path, per `git worktree list --porcelain`. A git error
// stops the run: "no siblings" would report stranded telemetry as absent.
function listWorktrees(root) {
  let out;
  try { out = git(root, ['worktree', 'list', '--porcelain']); }
  catch (e) { return fail(`cannot list the worktrees of ${root}: ${reasonOf(e)}`, 1); }
  const paths = [];
  for (const line of out.split('\n')) {
    if (line.startsWith('worktree ')) paths.push(realpathOrSelf(line.slice('worktree '.length).trim()));
  }
  return paths.length ? paths : [root];
}

// True when the file differs between HEAD and the index, or is unmerged.
function hasStagedChange(repoRoot, relPath) {
  try {
    git(repoRoot, ['--literal-pathspecs', 'diff', '--cached', '--quiet', 'HEAD', '--', relPath]);
    return false;
  } catch (e) {
    if (e.status === 1) return true;
    throw e;
  }
}

function reasonOf(e) {
  return String(e.stderr || e.message).trim().split('\n')[0];
}

// The file's bytes, or null when there is no such file; any other error throws.
function readFileOrNull(p) {
  try { return fs.readFileSync(p); }
  catch (e) {
    if (e.code === 'ENOENT' || e.code === 'ENOTDIR') return null;
    throw e;
  }
}

// --- line-set helpers ----------------------------------------------------------

const LF = 10;
const CR = 13;

function splitLines(content) {
  if (content === null || content === undefined) return [];
  const parts = content.toString('utf8').split(/\r?\n/);
  if (parts.length && parts[parts.length - 1] === '') parts.pop();
  return parts;
}

function isCommentOrBlank(line) {
  const t = line.trim();
  return t === '' || t.startsWith('#');
}

// True when `head` is an exact prefix of `bytes` that ends on a line boundary.
function committedPrefixHolds(bytes, head) {
  if (!bytes.subarray(0, head.length).equals(head)) return false;
  if (head.length === 0 || bytes.length === head.length || head[head.length - 1] === LF) return true;
  const next = bytes[head.length];
  return next === LF || (next === CR && bytes[head.length + 1] === LF);
}

function metricsMatches(obj, ref) {
  if (!obj || typeof obj !== 'object') return false;
  const rid = obj.ref_id;
  if (rid == null) return false;
  return rid === ref || String(rid).split('/').includes(ref);
}

function eventsMatches(obj, ref) {
  if (!obj || typeof obj !== 'object') return false;
  const r = obj.ref;
  if (r == null) return false;
  return r === ref || String(r).startsWith(`${ref}/`);
}

function lineMatches(line, ref, matcher) {
  if (isCommentOrBlank(line)) return false;
  let obj;
  try { obj = JSON.parse(line.trim()); } catch { return false; } // fail-safe: never carry garbage
  return matcher(obj, ref);
}

// The uncommitted part of one sibling's ledger: { bytes, prefixLength }, null
// when the ledger is not on disk or holds no line of the ref. Throws when it
// cannot be read, or when the committed bytes are not its exact prefix.
function uncommittedPart(sib, relPath, ref, matcher) {
  const bytes = readFileOrNull(path.join(sib, relPath));
  if (bytes === null || !splitLines(bytes).some((l) => lineMatches(l, ref, matcher))) return null;
  const head = committedBytes(sib, 'HEAD', relPath, { filters: true }) ?? Buffer.alloc(0);
  if (!committedPrefixHolds(bytes, head)) {
    throw new Error('its committed content is no longer an exact prefix of the file on disk');
  }
  return { bytes, prefixLength: head.length };
}

// Harvest one (sibling, relPath) pair: the uncommitted lines of the ref, in
// order, or the reason this ledger is refused.
function harvestFile(sib, relPath, ref, matcher) {
  try {
    const part = uncommittedPart(sib, relPath, ref, matcher);
    if (part === null) return { sib, carriedLines: [] };
    const { bytes, prefixLength } = part;
    const tail = bytes.subarray(prefixLength);
    const carriedLines = splitLines(tail).filter((l) => lineMatches(l, ref, matcher));
    if (carriedLines.length === 0) return { sib, carriedLines };
    if (hasStagedChange(sib, relPath)) {
      throw new Error('it has staged or unmerged changes (a merge or commit in progress)');
    }
    return { sib, carriedLines };
  } catch (e) {
    return { sib, carriedLines: [], refused: reasonOf(e) };
  }
}

// --- destination union / write / verify -----------------------------------------

function computeUnion(rootAbs, relPath, allCarried) {
  const destPath = path.join(rootAbs, relPath);
  const existingContent = readFileOrNull(destPath);
  const existingLines = splitLines(existingContent);
  const existingSet = new Set(existingLines.map((l) => l.trim()));

  const toAppend = [];
  const seenThisRun = new Set();
  for (const line of allCarried) {
    const t = line.trim();
    if (existingSet.has(t) || seenThisRun.has(t)) continue;
    seenThisRun.add(t);
    toAppend.push(line);
  }
  return { destPath, existingContent, toAppend };
}

// Appends toAppend after the existing bytes, then re-reads and verifies those
// bytes and every appended line. On any failure (write error, or a post-write
// mismatch) the appended part is taken back and ok:false is returned — the
// caller fails closed (exit 1), never touching the source.
function writeAndVerify(destPath, existingContent, toAppend) {
  const existing = existingContent ?? Buffer.alloc(0);
  const glue = existing.length > 0 && existing[existing.length - 1] !== LF ? '\n' : '';
  const revert = () => {
    try {
      if (existingContent === null) fs.rmSync(destPath, { force: true });
      else fs.truncateSync(destPath, existing.length);
    } catch { /* best-effort revert; the failure is already fatal */ }
  };
  try {
    fs.mkdirSync(path.dirname(destPath), { recursive: true });
    fs.appendFileSync(destPath, `${glue}${toAppend.join('\n')}\n`);
  } catch (e) {
    revert();
    return { changed: false, ok: false, reason: `write failed: ${e.message}` };
  }

  let verifyContent;
  try { verifyContent = fs.readFileSync(destPath); }
  catch (e) { return { changed: false, ok: false, reason: `post-write read failed: ${e.message}` }; }

  const verifySet = new Set(splitLines(verifyContent).map((l) => l.trim()));
  const missing = toAppend.filter((l) => !verifySet.has(l.trim()));
  if (missing.length > 0 || !verifyContent.subarray(0, existing.length).equals(existing)) {
    revert();
    return { changed: false, ok: false, reason: `verify mismatch: ${missing.length} carried line(s) missing after write` };
  }
  return { changed: true, ok: true };
}

// Removes the carried lines that the destination now holds from the
// uncommitted part of a sibling's ledger. The file is read again, so lines
// appended since the harvest are kept and changed committed bytes refuse. The
// kept lines are written first and the rest is cut off after them.
function cleanupSource(sib, relPath, ref, matcher, carriedLines, destPresenceSet) {
  const part = uncommittedPart(sib, relPath, ref, matcher);
  if (part === null) return { removed: 0 };
  const { bytes, prefixLength } = part;
  const carried = new Set(carriedLines);
  const text = bytes.subarray(prefixLength).toString('latin1'); // one character per byte: kept lines stay exact
  const pieces = text.match(/[^\n]*\n|[^\n]+$/g) ?? [];
  const kept = pieces.filter((piece) => {
    const line = Buffer.from(piece, 'latin1').toString('utf8').replace(/\r?\n$/, '');
    return !(carried.has(line) && destPresenceSet.has(line.trim()));
  });
  if (kept.length === pieces.length) return { removed: 0 };
  // The line break that ended an unterminated committed last line goes with the lines it introduced.
  const keptText = kept.join('');
  const keptBytes = Buffer.from(/^\r?\n$/.test(keptText) && prefixLength > 0 && bytes[prefixLength - 1] !== LF ? '' : keptText, 'latin1');
  const fd = fs.openSync(path.join(sib, relPath), 'r+');
  try {
    let done = 0;
    while (done < keptBytes.length) done += fs.writeSync(fd, keptBytes, done, keptBytes.length - done, prefixLength + done);
    fs.ftruncateSync(fd, prefixLength + keptBytes.length);
  } finally { fs.closeSync(fd); }
  return { removed: pieces.length - kept.length };
}

// Processes one destination file end-to-end: union -> write+verify -> git add
// -> cleanup (unless disabled). Returns a report object; throws-free — errors
// are surfaced via `ok: false`, a refused source cleanup via `source.refused`.
function processFile(rootAbs, relPath, sources, matcher, args) {
  const allCarried = sources.flatMap((s) => s.carriedLines);
  let union;
  try { union = computeUnion(rootAbs, relPath, allCarried); }
  catch (e) { return { relPath, ok: false, reason: `destination read failed: ${e.message}` }; }

  let writeResult = { changed: false, ok: true };
  if (union.toAppend.length > 0) {
    writeResult = writeAndVerify(union.destPath, union.existingContent, union.toAppend);
    if (!writeResult.ok) return { relPath, ok: false, reason: writeResult.reason };
    try {
      git(rootAbs, ['add', relPath]);
    } catch (e) {
      return { relPath, ok: false, reason: `git add failed: ${e.message}` };
    }
  }

  const cleanupReports = [];
  if (!args.noSourceCleanup && allCarried.length > 0) {
    const destContent = readFileOrNull(union.destPath);
    const destSet = new Set(splitLines(destContent).map((l) => l.trim()));
    for (const s of sources) {
      if (s.carriedLines.length === 0) continue;
      try {
        const { removed } = cleanupSource(s.sib, relPath, args.ref, matcher, s.carriedLines, destSet);
        if (removed > 0) cleanupReports.push({ sibling: s.sib, removed });
      } catch (e) { s.refused = reasonOf(e); }
    }
  }

  return {
    relPath, ok: true, allCarried, toAppend: union.toAppend,
    cleanup: cleanupReports,
  };
}

// --- main -----------------------------------------------------------------------

function main() {
  const args = parseArgs(process.argv);
  const rootAbs = currentRoot();
  const worktrees = listWorktrees(rootAbs);
  const siblings = worktrees.filter((w) => w !== rootAbs);

  const metricsSources = siblings.map((sib) => harvestFile(sib, args.metrics, args.ref, metricsMatches));
  const eventsSources = siblings.map((sib) => harvestFile(sib, args.events, args.ref, eventsMatches));

  const metricsAllCarried = metricsSources.flatMap((s) => s.carriedLines);
  const eventsAllCarried = eventsSources.flatMap((s) => s.carriedLines);
  const refusals = () => [[args.metrics, metricsSources], [args.events, eventsSources]]
    .flatMap(([file, sources]) => sources.filter((s) => s.refused).map((s) => ({ sibling: s.sib, file, reason: s.refused })));
  const finish = () => {
    const refused = refusals();
    for (const r of refused) console.error(`${PREFIX}: REFUSED ${r.sibling}: ${r.file}: ${r.reason} — left unchanged`);
    exit(refused.length > 0 ? 3 : 0);
  };
  const totalCarried = metricsAllCarried.length + eventsAllCarried.length;
  const noop = siblings.length === 0 || totalCarried === 0;

  if (args.dryRun) {
    const plan = {
      ref: args.ref,
      siblings,
      carry: { metrics: metricsAllCarried, events: eventsAllCarried },
      cleanup: args.noSourceCleanup ? [] : [
        ...metricsSources.filter((s) => s.carriedLines.length).map((s) => ({ sibling: s.sib, file: args.metrics, count: s.carriedLines.length })),
        ...eventsSources.filter((s) => s.carriedLines.length).map((s) => ({ sibling: s.sib, file: args.events, count: s.carriedLines.length })),
      ],
      refused: refusals(),
      noop,
    };
    console.log(JSON.stringify(plan, null, 2));
    finish();
  }

  if (siblings.length === 0) {
    console.log(`${PREFIX}: inline scope (no sibling worktree) — nothing to carry for ref=${args.ref}`);
    exit(0);
  }
  if (totalCarried === 0) {
    console.log(`${PREFIX}: nothing to carry for ref=${args.ref} (checked ${siblings.length} sibling worktree(s))`);
    finish();
  }

  const metricsResult = processFile(rootAbs, args.metrics, metricsSources, metricsMatches, args);
  if (!metricsResult.ok) {
    console.error(`${PREFIX}: ${args.metrics} — ${metricsResult.reason} — reverted, source untouched, ceremony STOPPED`);
    exit(1);
  }
  const eventsResult = processFile(rootAbs, args.events, eventsSources, eventsMatches, args);
  if (!eventsResult.ok) {
    console.error(`${PREFIX}: ${args.events} — ${eventsResult.reason} — reverted, source untouched, ceremony STOPPED`);
    exit(1);
  }

  const alreadyPresentMetrics = metricsResult.allCarried.length - metricsResult.toAppend.length;
  const alreadyPresentEvents = eventsResult.allCarried.length - eventsResult.toAppend.length;
  console.log(
    `${PREFIX}: ref=${args.ref} carried metrics=${metricsResult.toAppend.length} events=${eventsResult.toAppend.length} `
    + `(already-present metrics=${alreadyPresentMetrics} events=${alreadyPresentEvents})`,
  );

  if (args.noSourceCleanup) {
    console.log(`${PREFIX}: source cleanup skipped (--no-source-cleanup)`);
  } else {
    const allCleanup = [...metricsResult.cleanup, ...eventsResult.cleanup];
    if (allCleanup.length === 0) {
      console.log(`${PREFIX}: no source cleanup needed`);
    } else {
      for (const r of allCleanup) {
        console.log(`${PREFIX}: cleaned ${r.removed} line(s) from ${r.sibling}`);
      }
    }
  }

  finish();
}

runMain(() => main());
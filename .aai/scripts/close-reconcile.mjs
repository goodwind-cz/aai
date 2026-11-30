#!/usr/bin/env node
// close-reconcile.mjs — route-independent close-ceremony gate
// (ride ref close-ceremony-fires-only-via-aai-pr, docs/specs/
// SPEC-0175-spec-close-ceremony-fires-only-via-aai-pr.md).
//
// WHY THIS EXISTS: the close ceremony (frontmatter status flip, links.pr /
// links.commits stamping, the close event set — all mechanized by
// close-work-item.mjs) was reachable only through `/aai-pr` /
// .aai/SKILL_PR.prompt.md step 5. A PR opened with `gh pr create`, the
// GitHub UI, or a merge queue merges, deploys, and leaves the intake doc
// reading `status: draft` with nothing failing. This CLI reads a pushed
// range on the default branch with git ALONE — no `--ref`, no PR API — so
// every route that lands code on `main` produces exactly one pushed range,
// and exactly one thing triggers the check.
//
// GRAMMAR (D1)
//   node .aai/scripts/close-reconcile.mjs --range <A>..<B> [--root <dir>] [--check|--apply]
//   --range <A>..<B>  required. Two git-resolvable refs/shas joined by "..".
//                      Read with git alone: `git diff --name-only A..B` and
//                      `git log --format=%H%x09%s A..B`.
//   --root <dir>       default process.cwd().
//   --check             default mode. Report-only, never writes. Exit 0
//                       CLEAN, 1 when items are found.
//   --apply             spawns the REAL close-work-item.mjs (D3) once per
//                       item (never re-implemented, never edited by this
//                       scope — it is hash-pinned by four other suites).
// Exit codes: 0 clean/applied | 1 items found (--check) or an apply
// refusal/failure | 2 usage error or an unresolvable --range.
//
// D2 — ONE named delivery arm, so an intake-only PR is never a false
// positive. A touched doc is an ITEM only when its post-merge frontmatter
// status is non-terminal (docs-model.mjs TERMINAL_DOC_STATUS — the SHARED
// list, never a private copy) AND the arm fires:
//   frozen_work_merged  — the doc's own status is `implementing`, or the
//                          doc body carries the `SPEC-FROZEN: true` marker
//                          line spec-freeze.mjs writes.
// A range that only ADDS a draft doc fires NEITHER this arm nor any other
// and is CLEAN — the one false-positive class this design exists to rule
// out (D2).
//
// AMENDED 2026-09-11 (owner decision, post-freeze remediation; see the
// spec's `## Amendment` section, item 1): a second arm, `code_with_open_doc`
// (fired when the range ALSO touched a non-doc path), shipped at first
// implementation and was REMOVED here. A CI-faithful 40-push replay of this
// repository's own `main` history measured it at 1 true / 7 false, with 3 of
// the 4 firing pushes carrying ZERO true items — "the doc was added by the
// same range" does not discriminate a delivery from a backlog intake filed
// alongside unrelated code. `frozen_work_merged` measured 1 true / 0 false
// over the same corpus. The recall gap this narrowing leaves open (one of
// three documented close-ceremony escapes in this repo's history was
// detected only by the arm now removed) is knowingly NOT closed here; it is
// filed as follow-up `fu-close-gate-status-trigger-blind`.
//
// REMEDIATION ROUND 3 (owner decision recorded 2026-09-12, code review
// docs/ai/reviews/review-20260911T222047Z.md) — two fixes at cause, both in
// computeItems below, neither touching pairItems or close-work-item.mjs:
//
// BLOCKING-1 — the pair, not just the spec, is the item. spec-freeze.mjs is
// the SOLE writer of `status: implementing`, and it writes it ONLY to
// docs/specs/** (the census: 0 of 268 docs/issues docs have ever carried
// it). So a primary (intake) doc never independently satisfies the arm
// above, and pairItems() — which can only pair a spec FROM a primary that
// is already an item — never sees it: `--apply` closed the spec alone,
// leaving the primary `draft` with `links.pr: []` (issue #352's
// corruption), and a REPEAT `--check` over the same range then read both
// docs fresh off disk — the spec now `done` (terminal, skipped), the
// primary still `draft` and non-firing — and reported CLEAN over that
// half-closed state. The fix adds a second pass after the arm loop: for
// every SPEC touched by this same range whose id is `spec-<primary id>`
// and whose status shows the pair's delivery is underway or already
// recorded (`implementing`, the frozen marker, or already `done` — the
// half-closed-replay case), its primary is added as an item too, by the
// SAME naming convention pairItems() already assumes, WHENEVER that
// primary is still non-terminal — so `--apply` closes both in the ONE
// transaction pairItems() builds, and a repeat `--check` keeps reporting
// the primary until it is. Deliberately bounded to primary and spec BOTH
// touched in the same range (matching the reproduced corruption and this
// factory's single-squash-merge convention); a spec-only range whose
// primary was never touched by any commit in this push is out of scope —
// not reproduced, not required by the round-3 dispatch, left unfixed.
//
// BLOCKING-2 — `umbrella: true` is exempt, matching docs-audit-core.mjs's
// OWN predicate (`String(fm.umbrella ?? '').toLowerCase() === 'true'`,
// read verbatim, not re-derived) rather than a second, weaker notion of
// what an umbrella parent is. Before this fix this CLI had zero awareness
// of the marker, so a deliberately-open multi-phase parent (e.g.
// docs/rfc/RFC-0012, `status: implementing` + `umbrella: true`) fired
// `frozen_work_merged` on every child-phase delivery that merely touched
// it, with no dial (D5) and no legitimate remedy — the parent is SUPPOSED
// to stay open. A marked doc is now skipped before either arm pass runs,
// so it can never become an item on its own account NOR be resolved as a
// pairing primary.
//
// D4 — the PR number comes from the merge subject or it does not come at
// all: the trailing `(#N)` of a commit subject in the range, newest first
// (git log's own default order). No subject carries one -> every
// resolvable item is refused by name with reason `pr-number-unknown`,
// --apply exits non-zero, and nothing is written. A guessed number is
// never stamped.
//
// D3 — the remediation is close-work-item.mjs, invoked as a child process,
// never re-implemented. This file owns NO frontmatter write and NO
// EVENTS.jsonl write of its own (Spec-AC-04 / TEST-005) — every mutation
// happens inside that script's own D6 snapshot/rollback transaction.
//
// REMEDIATION ROUND 4 (2026-09-12, owner decision recorded in
// docs/ai/decisions.jsonl ts=2026-09-12T08:08:23Z; PR #372 bot review) —
// two fixes at cause, both in computeItems below, neither touching
// pairItems() or close-work-item.mjs:
//
// P1 (Codex) — attribution was computed ONCE for the whole range and
// applied to EVERY item: `commits[0].sha` (the newest commit overall) and
// `parsePrNumber(commits)` (the newest commit overall carrying a trailing
// "(#N)"). A pushed range carrying two delivery commits — `deliver a
// (#101)` then `deliver b (#102)` — stamped BOTH documents with commit b
// and PR 102, regardless of which commit actually touched which document.
// `--apply`, or an operator pasting the printed remediation command, then
// wrote wrong links.pr/links.commits and wrong close telemetry into an
// append-only ledger. This was ALSO a divergence from D4's own written
// framing ("the item is reported... REFUSES THAT ITEM by name"), which was
// already per-item in prose; the code just never matched it. Fixed by
// resolving attribution PER ITEM (`attributionFor`, per doc rel), from
// `git log a..b -- <rel>` — only the commits that touched THAT path, never
// the range's aggregate list. RULE CHOSEN: when several commits in the
// range touch the same path, the newest one (git log's own default order)
// is that path's delivery commit, and the PR number comes from the newest
// of those SAME path-scoped commits whose subject carries a trailing
// "(#N)" — the identical "newest wins" convention D1 already uses
// range-wide, scoped down to one path. A path with zero path-scoped
// commits cannot occur through normal flow (it reached `docPaths` via
// `git diff --name-only`, so some commit touched it) but is refused
// (reason `attribution-unresolvable`) rather than falling back to the
// range's aggregate `b` sha the way the pre-fix code silently did.
// Residual R4 is corrected: its claim that the per-push CI trigger
// mitigates this is now false (a batched direct push defeats it — this
// very remediation branch received one) and is superseded by this fix.
// New Spec-AC-11 / TEST-014.
//
// P2 (Codex) — an unreadable touched document (`fs.readFileSync` throwing
// on permissions or a filesystem race) was silently dropped by a bare
// `catch { continue; }`. When it was the ONLY firing document, `--check`
// printed CLEAN and exited 0: the gate certified an incomplete scan as
// clean. Fixed by collecting these into a separate `unreadable` list
// (never merged into `items`, since its frontmatter/status genuinely
// cannot be read) that both `runCheck` and `runApply` treat as an
// unconditional non-CLEAN, non-zero-exit condition, naming the path and
// the read error — independent of whether `items` itself is empty. The
// neighbouring `if (!fs.existsSync(abs)) continue;` immediately above is
// UNCHANGED and stays correct: a document deleted by the range genuinely
// has nothing to close. New Spec-AC-12 / TEST-015.

// close-ceremony-sweep (Spec-AC-04 / Spec-AC-05) — two escapes M2 measured on
// this repository's own history (docs-audit --check CLEAN over two delivered
// maintenance halves left at `status: draft` with empty `links`): D2's ONE
// named arm only ever looked at a doc the range itself TOUCHED, and
// pairItems() only ever matched the literal `spec-<primary id>` convention.
//
// Spec-AC-04(a) TERMINAL-WITHOUT-TELEMETRY — a doc can be flipped to a
// terminal status BY the range (its own frontmatter edited alongside the
// delivery) while the close ceremony's telemetry step never ran: no
// `links.commits` entry, no `work_item_closed` event. `--check` was silently
// CLEAN over this shape (the D2 loop `continue`d past every terminal doc).
// `missingTerminalTelemetry` names it; `--apply` REFUSES it (there is no
// commit/PR to guess — the doc is already terminal), never guesses.
//
// Spec-AC-04(b) ID-MENTION-UNPAIRED — the corpus-real shape (M2): a
// maintenance half's OWN path is never touched by the ride that delivers it
// — only the ride's OWN intake/spec are, and THEY name the maintenance
// half's id in prose (the "Paired maintenance half: `<id>`" convention).
// `missingPairedSpecMention` scans every doc the range DID touch for a
// CLAIM of any OTHER non-terminal corpus doc (claimSpans: its path or whole
// id under a Paired/Carried label; a bare mention or a disclosure is not
// one — ci-flake-root-causes), and fires only when
// that id has NO paired spec anywhere in the corpus (a real pairing, even a
// terminal one, means closing it is somebody else's job, not this range's).
// Deliberately corpus-wide (not range-scoped): the mentioned doc's OWN path
// was never touched, so `--apply` refuses it by name (`attribution-
// unresolvable` — never a guessed commit/PR); it is NAMED, not closed.
//
// Spec-AC-05 LINKS.REQUIREMENT PAIRING FALLBACK — pairItems() gains a second
// lookup, `specByRequirement`, keyed off each spec item's OWN
// `links.requirement` value (read verbatim, never re-derived), consulted
// only when the literal `spec-<primary id>` convention misses.

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { scanAuditDocs, loadConfig, readEvents } from './lib/docs-audit-core.mjs';
import { parseFrontmatter, TERMINAL_DOC_STATUS, slugFamilyForPath } from './lib/docs-model.mjs';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { classify, extractHost } from './pr-platform.mjs';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const CLOSE_WORK_ITEM = path.join(SCRIPT_DIR, 'close-work-item.mjs');

// PR-SUBJECT GRAMMAR TABLE (shipped-guards-have-no-downstream-trigger D3).
// D4 used to know ONE grammar — GitHub's trailing `(#N)` — so a range merged
// on Azure DevOps (`Merged PR <n>: <title>`) refused every item with
// `pr-number-unknown` and no hint that the grammar, not the range, was the
// problem (issue #390). The table is CLOSED and ORDERED: `github` keeps the
// exact bytes it always had; `azure` matches the merge subject Azure DevOps
// writes. Which grammar(s) apply is decided by `grammarsFor(platform)`
// below, never by trying everything and hoping.
const PR_GRAMMARS = {
  github: /\(#(\d+)\)\s*$/,
  azure: /^Merged PR (\d+):/,
};
const PR_PLATFORMS = Object.keys(PR_GRAMMARS); // the closed set --platform accepts
const FROZEN_MARKER_RE = /^SPEC-FROZEN:\s*true\s*$/m;

function usage() {
  return (
    'usage: node .aai/scripts/close-reconcile.mjs --range <A>..<B> [--root <dir>] [--check|--apply] [--platform <github|azure>]\n'
  );
}

function usageError(msg) {
  process.stderr.write(`close-reconcile: ${msg}\n${usage()}`);
  exit(2);
}

function parseArgs(argv) {
  const args = { mode: 'check', platform: null };
  for (let i = 0; i < argv.length; i += 1) {
    const tok = argv[i];
    if (tok === '--range') args.range = argv[++i];
    else if (tok === '--root') args.root = argv[++i];
    else if (tok === '--check') args.mode = 'check';
    else if (tok === '--apply') args.mode = 'apply';
    else if (tok === '--platform') {
      const v = argv[++i];
      if (!PR_PLATFORMS.includes(v)) {
        usageError(`--platform must be one of ${PR_PLATFORMS.join(', ')} (got ${v === undefined ? '(nothing)' : JSON.stringify(v)})`);
      }
      args.platform = v;
    }
    else usageError(`unrecognized argument "${tok}"`);
  }
  return args;
}

// detectPlatform(root) -> github | azure | unknown | none — pr-platform.mjs's
// OWN classifier over `git remote get-url origin` run in --root (the same
// probe SKILL_PR step 5 and aai-issues.mjs use, imported, never re-typed).
// A failing probe (no origin, not a repo) is `none`, not a guess.
function detectPlatform(root) {
  let url;
  try {
    url = execFileSync('git', ['remote', 'get-url', 'origin'], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
    }).trim();
  } catch {
    return 'none';
  }
  if (!url) return 'none';
  return classify(extractHost(url));
}

// grammarsFor(platform) -> [{ name, re }] in table order. A recognised host
// selects its single grammar; `unknown` and `none` try the UNION in table
// order — an honest fallback, since with no (recognised) host there is
// nothing to detect — and a miss is refused naming every grammar tried.
function grammarsFor(platform) {
  if (PR_GRAMMARS[platform]) return [{ name: platform, re: PR_GRAMMARS[platform] }];
  return PR_PLATFORMS.map((name) => ({ name, re: PR_GRAMMARS[name] }));
}

// platformNote(platform, grammars) -> the refusal fragment naming what was
// tried, so a miss on an unrecognised host says WHY (D3): a grammar is
// missing from this file, not a PR number from the range.
function platformNote(platform, grammars) {
  const tried = grammars.map((g) => g.name).join(',');
  let s = `platform=${platform} grammars-tried=${tried}`;
  if (platform === 'unknown') s += ' — no shipped grammar matches this host; add one to close-reconcile.mjs';
  return s;
}

function isAllZero(s) {
  return /^0+$/.test(s);
}

// resolveRange(root, rawRange) -> { ok: true, a, b } with a/b resolved to
// full commit shas, or { ok: false, reason }. Fail-closed (Spec-AC-06):
// missing, empty, all-zero, and unresolvable each report a distinct named
// reason — never a silent 0.
function resolveRange(root, rawRange) {
  if (rawRange === undefined) return { ok: false, reason: 'no --range given' };
  if (rawRange === '') return { ok: false, reason: 'empty --range value' };
  const parts = rawRange.split('..');
  if (parts.length !== 2 || parts[0] === '' || parts[1] === '') {
    return { ok: false, reason: 'not a resolvable A..B range' };
  }
  const [a, b] = parts;
  if (isAllZero(a) || isAllZero(b)) {
    return { ok: false, reason: 'names the all-zero placeholder ref' };
  }
  try {
    const shaA = execFileSync('git', ['rev-parse', '--verify', `${a}^{commit}`], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'],
    }).trim();
    const shaB = execFileSync('git', ['rev-parse', '--verify', `${b}^{commit}`], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'],
    }).trim();
    return { ok: true, a: shaA, b: shaB };
  } catch (err) {
    const detail = String(err?.stderr || err?.message || err).trim().split('\n')[0];
    return { ok: false, reason: `git could not resolve it (${detail})` };
  }
}

function rangeErrorMessage(rawRange, reason) {
  const shown = rawRange === undefined ? '(not given)' : JSON.stringify(rawRange);
  return `close-reconcile: invalid --range ${shown} — ${reason}`;
}

function changedPaths(root, a, b) {
  const out = execFileSync('git', ['diff', '--name-only', `${a}..${b}`], {
    cwd: root, encoding: 'utf8',
  });
  return out.split('\n').map((s) => s.trim()).filter(Boolean);
}

// commitLog(root, a, b, pathspec?) -> [{ sha, subject }] newest-first (git
// log's own default order for a..b). commits[0] is the delivery sha (D1:
// "the newest commit in the range"). REMEDIATION ROUND 4 (P1): an optional
// `pathspec` scopes the log to only the commits that touched that ONE path
// (`git log a..b -- pathspec`) — the per-item attribution `attributionFor`
// in computeItems uses this to resolve each document's OWN delivery
// commit/PR, instead of the range's aggregate newest commit.
function commitLog(root, a, b, pathspec) {
  const args = ['log', '--format=%H%x09%s', `${a}..${b}`];
  if (pathspec) args.push('--', pathspec);
  const out = execFileSync('git', args, {
    cwd: root, encoding: 'utf8',
  });
  return out.split('\n').filter(Boolean).map((line) => {
    const idx = line.indexOf('\t');
    return { sha: line.slice(0, idx), subject: line.slice(idx + 1) };
  });
}

// parsePrNumber(commits, grammars) -> { prNumber, grammar } — the newest
// commit whose subject matches ANY of the selected grammars, grammars tried
// in table order per commit; `grammar` names which one matched so the
// resolution can be printed (`platform=<p> grammar=<g>`).
function parsePrNumber(commits, grammars) {
  for (const c of commits) {
    for (const g of grammars) {
      const m = g.re.exec(c.subject);
      if (m) return { prNumber: m[1], grammar: g.name };
    }
  }
  return { prNumber: null, grammar: null };
}

// claimSpans(body) -> string[]. ci-flake-root-causes Spec-AC-03. A body is cut
// into list items and paragraphs (an item runs to a blank line, a heading or
// the next list item, so a label's value may sit on the next line). An item
// claims what follows a "Paired <words> half|ride:" label anywhere in it, or
// what follows a "Carried ...:" / "Also carried ...:" label at its head. A
// label with `not` in it or in the clause before it claims nothing. Everything else in
// an item is a mention, never a claim.
const PAIRED_LABEL_RE = /\bpaired(?: [a-z]+){0,6} (?:half|ride)\b[^:\n]{0,30}:/gi;
const CARRIED_HEAD_RE = /^\s*(?:[-*+]|\d+[.)])?\s*\**\s*(?:also )?carried\b[^:\n]{0,40}:/i;
const ITEM_START_RE = /^\s*(?:[-*+]|\d+[.)])\s/;
function claimSpans(body) {
  const items = [];
  let cur = null;
  for (const line of String(body).split('\n')) {
    if (!line.trim() || /^\s*#/.test(line)) { if (cur) items.push(cur); cur = null; continue; }
    if (ITEM_START_RE.test(line) || cur === null) { if (cur) items.push(cur); cur = line; continue; }
    cur += `\n${line}`;
  }
  if (cur) items.push(cur);
  const spans = [];
  for (const item of items) {
    const head = item.match(CARRIED_HEAD_RE);
    if (head && !/\bnot\b/i.test(head[0])) spans.push(item.slice(head[0].length));
    for (const m of item.matchAll(PAIRED_LABEL_RE)) {
      // Negated: `not` inside the label, or in the same clause before it.
      if (/\bnot\b/i.test(m[0]) || /\bnot\b[^.;:\n]{0,40}$/i.test(item.slice(Math.max(0, m.index - 40), m.index))) continue;
      spans.push(item.slice(m.index + m[0].length));
    }
  }
  return spans;
}
function escapeRegExp(s) {
  return String(s).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function bodyOf(content) {
  if (!content.startsWith('---\n')) return content;
  const end = content.indexOf('\n---', 4);
  if (end < 0) return content;
  return content.slice(end + 4);
}

// isUmbrellaDoc(fm) -> bool. BLOCKING-2 — the SAME predicate
// docs-audit-core.mjs applies for its own umbrella suppression (read
// verbatim, never re-derived): a deliberately-open multi-phase parent
// declares itself with frontmatter `umbrella: true`, string-compared
// case-insensitively.
function isUmbrellaDoc(fm) {
  return String(fm?.umbrella ?? '').toLowerCase() === 'true';
}

// hasWorkItemClosedEvent(events, id) -> bool. The SAME predicate
// close-work-item.mjs's own hasWorkItemClosed applies (read here, never
// re-derived — this file owns no EVENTS.jsonl write of its own, D3/TEST-005).
function hasWorkItemClosedEvent(events, id) {
  return events.some((e) => e && e.event === 'work_item_closed' && e.ref === id);
}

// computeItems(root, a, b) -> { items, unreadable }
// items: [{ rel, fmId, status, arm, reason, isSpec, deliverySha, prNumber }].
// `reason` (fail-closed: still reported, never silently skipped, always
// refused by --apply):
//   'slug-unresolvable'         doc frontmatter has no usable `id:`.
//   'attribution-unresolvable'  REMEDIATION ROUND 4 (P1) — no commit in the
//                                range touches this doc's own path (should
//                                not occur: the path only reaches here via
//                                `git diff --name-only`, so SOME commit
//                                touched it — refused rather than guessed).
//   'pr-number-unknown'         a commit touches this doc's own path, but
//                                none of THOSE commits' subjects carry a
//                                trailing "(#N)" (now resolved per item,
//                                never from some OTHER item's commit).
// `unreadable`: [{ rel, error }] — REMEDIATION ROUND 4 (P2) — a touched doc
// whose fs.readFileSync failed (permissions, a filesystem race). Kept OUT
// of `items` (its frontmatter genuinely cannot be read) but surfaced
// separately so runCheck/runApply both fail closed whenever it is
// non-empty, independent of whether `items` itself is empty.
function computeItems(root, a, b, platform, grammars) {
  const changed = changedPaths(root, a, b);
  const config = loadConfig(root);
  const corpusDocs = scanAuditDocs(root, { scanExclude: config?.scan_exclude ?? [] });
  const docSet = new Set(corpusDocs.map((d) => d.rel));
  const docPaths = changed.filter((rel) => docSet.has(rel));
  const events = readEvents(root);
  const latestLifecycleState = new Map();
  for (const event of events) {
    if (event?.event === 'doc_lifecycle' && typeof event.ref === 'string' && event.ref.trim()) {
      latestLifecycleState.set(event.ref, event.payload?.to);
    }
  }

  // attributionFor(rel) -> { ok, deliverySha, prNumber, grammar }.
  // REMEDIATION ROUND 4 (P1) — resolved from ONLY the commits in this
  // range that touched THIS path (see commitLog's pathspec above), never
  // from the range's aggregate commit list. See the file-header comment for
  // the full rationale and the "newest wins" rule. D3: the PR number is
  // parsed with the grammar(s) the platform selects.
  function attributionFor(rel) {
    const commits = commitLog(root, a, b, rel);
    if (commits.length === 0) return { ok: false, deliverySha: null, prNumber: null, grammar: null };
    const { prNumber, grammar } = parsePrNumber(commits, grammars);
    return { ok: true, deliverySha: commits[0].sha, prNumber, grammar };
  }

  // Read every touched doc's frontmatter + body ONCE, regardless of its own
  // terminal status. BLOCKING-1's pairing pass below needs to see an
  // ALREADY-done spec too (the half-closed-replay case), not only a
  // currently-firing one, so terminal docs stay in `touched` and are only
  // excluded per-purpose (own-arm firing skips them; pairing does not).
  const touched = [];
  const unreadable = [];
  const excluded = [];
  for (const rel of docPaths) {
    const abs = path.join(root, rel);
    if (!fs.existsSync(abs)) continue; // deleted by the range: nothing to close
    let content;
    try {
      content = fs.readFileSync(abs, 'utf8');
    } catch (err) {
      // REMEDIATION ROUND 4 (P2) — named and surfaced, never a silent
      // drop: see the file-header comment and runCheck/runApply below.
      unreadable.push({ rel, error: String(err?.message || err).trim() });
      continue;
    }
    const fm = parseFrontmatter(content);
    if (isUmbrellaDoc(fm)) continue; // BLOCKING-2 — exempt, full stop, either role
    // A docs/product capability doc is not a work item: rides update it in
    // place and close-work-item.mjs never closes it, so the terminal/frozen
    // arms below can never be satisfied for it. Keyed on the REGISTERED PATH
    // (slugFamilyForPath, the same classifier close-work-item.mjs uses), never
    // on the frontmatter type, and disclosed as an EXCLUDED line, not dropped.
    if (slugFamilyForPath(rel)?.type === 'product') { excluded.push({ rel, reason: 'product-capability-doc' }); continue; }
    const status = String(fm?.status ?? '').toLowerCase();
    const linksCommits = Array.isArray(fm?.links?.commits) ? fm.links.commits : [];
    touched.push({
      rel,
      // TERMINAL_DOC_STATUS is the shared partition (docs-model.mjs);
      // anything NOT in it (including an empty/unclassified status) is
      // non-terminal by the library's own fail-safe direction — never a
      // private re-derivation.
      terminal: TERMINAL_DOC_STATUS.has(status),
      fmId: fm?.id ?? null,
      status,
      isFrozen: FROZEN_MARKER_RE.test(bodyOf(content)),
      isSpec: rel.startsWith('docs/specs/'),
      attribution: attributionFor(rel),
      content, // Spec-AC-04(b) — the range's OWN delivered text, scanned below
               // for a mention of some OTHER, untouched doc's id.
      linksCommitsEmpty: linksCommits.length === 0, // Spec-AC-04(a)
      hasCloseEvent: fm?.id ? hasWorkItemClosedEvent(events, fm.id) : false, // Spec-AC-04(a)
      linksRequirement: fm?.links?.requirement ?? null, // Spec-AC-05 — read verbatim
    });
  }

  // Spec-AC-04(b) candidate index — every OTHER corpus doc (i.e. NOT touched
  // by this range), read best-effort.
  //
  // REMEDIATION ROUND 5 (P1, Codex / PR #385 bot review, Amendment 27) — an
  // unreadable doc here used to be SILENTLY skipped (`catch { continue; }`,
  // no record kept): the file-header note this replaced argued it "never
  // widens TEST-015/P2's unreadable-scan-incomplete contract... deliberately
  // scoped to docs the range itself touched" — but that scoping is exactly
  // the hole. A range that MENTIONS an untouched doc's id (the
  // `id-mention-unpaired` arm below) can only flag it by finding it in THIS
  // candidate scan; an unreadable candidate never reaches that check and the
  // scan reports CLEAN precisely because it could not look, not because
  // there was nothing to find — the Spec-AC-24/28 property ("could not look
  // is not the same as nothing to find") this ride exists to enforce,
  // reproduced in its own gate. Fixed by folding an unreadable CANDIDATE
  // into the SAME `unreadable` list a touched doc's read failure already
  // populates: `runCheck`/`runApply` already fail closed unconditionally on
  // a non-empty `unreadable`, so no caller-side wiring changes.
  //
  // `specIdsInCorpus` collects every spec id in the WHOLE corpus (terminal or
  // not — a real pairing, even an already-closed one, still means this range
  // does not own the close) plus every spec already in `touched`.
  // `specRequirementsInCorpus` is the SAME idea for Spec-AC-05's fallback
  // pairing key (P2, Codex): a spec's OWN `links.requirement` path, read
  // verbatim, so an off-convention spec id (one that does not spell
  // `spec-<primary id>`) still counts as a real pairing for a CANDIDATE the
  // range never touched, the same way pairItems() already honours it for
  // docs already in `items`.
  const specIdsInCorpus = new Set();
  const specRequirementsInCorpus = new Set();
  for (const d of touched) {
    if (d.isSpec && d.fmId) specIdsInCorpus.add(d.fmId);
    if (d.isSpec && d.linksRequirement) specRequirementsInCorpus.add(d.linksRequirement);
  }
  const touchedRelSet = new Set(touched.map((d) => d.rel));
  const nonTerminalCandidates = [];
  for (const { rel } of corpusDocs) {
    if (touchedRelSet.has(rel)) continue;
    const abs = path.join(root, rel);
    let content;
    try {
      content = fs.readFileSync(abs, 'utf8');
    } catch (err) {
      unreadable.push({ rel, error: String(err?.message || err).trim() });
      continue;
    }
    const fm = parseFrontmatter(content);
    if (!fm?.id) continue;
    const isSpec = rel.startsWith('docs/specs/');
    if (isSpec) {
      specIdsInCorpus.add(fm.id);
      if (fm?.links?.requirement) specRequirementsInCorpus.add(fm.links.requirement);
    }
    if (isUmbrellaDoc(fm)) continue;
    const status = String(fm?.status ?? '').toLowerCase();
    if (TERMINAL_DOC_STATUS.has(status)) continue;
    nonTerminalCandidates.push({ rel, fmId: fm.id, status, isSpec, terminal: false });
  }

  // rangeClaims — the CLAIM spans of every doc the range ITSELF touched
  // (claimSpans below: the text under a "Paired ... half|ride:" or
  // "Carried ...:" label, the convention this corpus's own intake/spec docs
  // use — see docs/issues/CHANGE-0186-dispatch-state-sweep.md and
  // docs/specs/SPEC-0180-spec-dispatch-state-sweep.md for the real shape).
  // ci-flake-root-causes: a bare mention used to count, so a delivered doc
  // that named an open doc to say it was NOT absorbed, or a follow-up id that
  // merely contains a doc id, reported that doc as a false-open.
  const rangeClaims = touched.flatMap((d) => claimSpans(bodyOf(d.content)));
  function claimedByRange(doc) {
    const id = new RegExp(`(?<![A-Za-z0-9_-])${escapeRegExp(doc.fmId)}(?![A-Za-z0-9_-])`);
    return rangeClaims.some((span) => span.includes(doc.rel) || id.test(span));
  }
  // missingTerminalTelemetry(doc) -> bool. Spec-AC-04(a). (Named with a
  // `doc` parameter, not `d` — the two call sites below pass the loop's own
  // `d` variable, so their exact call spelling is unique to those two sites
  // and never collides with a declaration above them.)
  function missingTerminalTelemetry(doc) {
    // An administrative deferral has its own evidence. A later lifecycle
    // transition supersedes it, and it cannot stand in for a delivery.
    const recordedDeferral = doc.status === 'deferred'
      && typeof doc.fmId === 'string' && doc.fmId.trim()
      && latestLifecycleState.get(doc.fmId) === 'deferred';
    return !recordedDeferral && doc.linksCommitsEmpty && !doc.hasCloseEvent;
  }
  // missingPairedSpecMention(doc) -> bool. Spec-AC-04(b). P2 (Codex, Amendment
  // 27): the literal `spec-<primaryId>` convention is the FAST path, but an
  // off-convention spec that names `doc.rel` in its OWN `links.requirement`
  // is a real pairing too — the same fallback pairItems() already applies to
  // docs already flagged as items, now also applied here so a candidate is
  // never flagged unpaired for a spec that already, verbatim, claims it.
  function missingPairedSpecMention(doc) {
    if (doc.fmId == null) return false;
    if (!claimedByRange(doc)) return false;
    if (specIdsInCorpus.has(`spec-${doc.fmId}`)) return false;
    return !specRequirementsInCorpus.has(doc.rel);
  }
  // Dispatches to whichever of the two Spec-AC-04 escapes applies to the
  // candidate's own terminal/non-terminal shape.
  function missingCloseEvidence(doc) {
    return doc.terminal ? missingTerminalTelemetry(doc) : missingPairedSpecMention(doc);
  }

  const byId = new Map(touched.filter((d) => d.fmId).map((d) => [d.fmId, d]));
  const items = [];
  const pushed = new Set();
  const pushItem = (d, forcedReason) => {
    if (pushed.has(d.rel)) return; // already an item via the other pass
    pushed.add(d.rel);
    const attribution = d.attribution ?? attributionFor(d.rel);
    let reason = forcedReason ?? null;
    if (!reason) {
      if (!d.fmId) reason = 'slug-unresolvable';
      else if (!attribution.ok) reason = 'attribution-unresolvable';
      else if (attribution.prNumber === null) reason = 'pr-number-unknown';
    }
    items.push({
      rel: d.rel,
      fmId: d.fmId,
      status: d.status,
      arm: forcedReason === 'terminal-without-telemetry' ? 'terminal_without_telemetry'
        : forcedReason === 'id-mention-unpaired' ? 'id_mention_unpaired'
          : 'frozen_work_merged',
      reason,
      isSpec: d.isSpec,
      deliverySha: attribution.ok ? attribution.deliverySha : null,
      prNumber: attribution.ok ? attribution.prNumber : null,
      grammar: attribution.ok ? attribution.grammar : null,
      platform,
      linksRequirement: d.linksRequirement ?? null,
    });
  };

  // D2 (amended) — a doc's OWN state fires the one named arm; Spec-AC-04(a)
  // adds a SECOND, terminal-side arm for a doc already terminal at b whose
  // close telemetry never landed.
  for (const d of touched) {
    if (d.terminal) {
      if (missingCloseEvidence(d)) pushItem(d, 'terminal-without-telemetry');
      continue;
    }
    if (d.status === 'implementing' || d.isFrozen) pushItem(d);
  }

  // Spec-AC-04(b) — a candidate the range never touched, but whose id a doc
  // the range DID touch names, with no paired spec anywhere in the corpus.
  for (const d of nonTerminalCandidates) {
    if (missingCloseEvidence(d)) pushItem(d, 'id-mention-unpaired');
  }

  // BLOCKING-1 remediation — pair resolution. In this factory's own
  // convention (spec-freeze.mjs is the SOLE writer of `implementing`, and
  // only ever to a docs/specs/** doc) a primary/intake doc never fires on
  // its own account, so without this pass it never becomes an item and
  // pairItems() below — which can only match a spec TO a primary already
  // in `items` — never sees it. A spec doc whose id is `spec-<primary id>`
  // (pairItems()'s own naming convention) and whose status shows its
  // delivery is underway (`implementing`/frozen) OR was already recorded
  // (`done` — a prior half-close) means its paired primary belongs in this
  // closure too, whenever that primary is present in this SAME range and
  // still non-terminal — so `--apply` closes both in one transaction and a
  // repeat `--check` keeps reporting the primary instead of going CLEAN.
  for (const d of touched) {
    if (!d.isSpec || !d.fmId || !d.fmId.startsWith('spec-')) continue;
    if (d.status !== 'implementing' && !d.isFrozen && d.status !== 'done') continue;
    const primary = byId.get(d.fmId.slice('spec-'.length));
    if (!primary || primary.terminal) continue;
    pushItem(primary);
  }

  return { items, unreadable, excluded };
}

function runCheck(root, a, b, platform, grammars) {
  const { items, unreadable, excluded } = computeItems(root, a, b, platform, grammars);
  for (const x of excluded) console.log(`close-reconcile: EXCLUDED ${x.rel} reason=${x.reason}`);
  // REMEDIATION ROUND 4 (P2) — an unreadable doc is reported and forces a
  // non-CLEAN result UNCONDITIONALLY, even when `items` is otherwise empty:
  // a gate that could not read part of its input has not verified anything
  // about that part.
  for (const u of unreadable) {
    console.log(`close-reconcile: OPEN ${u.rel} reason=doc-unreadable detail=${u.error}`);
  }
  if (items.length === 0 && unreadable.length === 0) {
    console.log('close-reconcile: CLEAN');
    exit(0);
  }
  for (const it of items) {
    if (it.reason === 'slug-unresolvable') {
      console.log(`close-reconcile: OPEN ${it.rel} reason=slug-unresolvable sha=${it.deliverySha ?? 'unknown'}`);
      continue;
    }
    if (it.reason === 'attribution-unresolvable') {
      console.log(
        `close-reconcile: OPEN ${it.rel} id=${it.fmId} reason=attribution-unresolvable — no commit in the range touches this path, so no delivery commit can be resolved`
      );
      continue;
    }
    if (it.reason === 'terminal-without-telemetry') {
      console.log(
        `close-reconcile: OPEN ${it.rel} id=${it.fmId} reason=terminal-without-telemetry — status "${it.status}" is already terminal but links.commits is empty and no work_item_closed event names this id; the close ceremony's telemetry step ran incompletely`
      );
      continue;
    }
    if (it.reason === 'id-mention-unpaired') {
      console.log(
        `close-reconcile: OPEN ${it.rel} id=${it.fmId} reason=id-mention-unpaired — a document this range delivered claims this doc (a Paired or Carried label), and it has no paired spec anywhere in the corpus`
      );
      continue;
    }
    if (it.reason === 'pr-number-unknown') {
      console.log(`close-reconcile: OPEN ${it.rel} id=${it.fmId} arm=${it.arm} sha=${it.deliverySha} reason=pr-number-unknown ${platformNote(platform, grammars)}`);
      console.log(
        `close-reconcile:   remediation: BLOCKED — no commit subject touching ${it.rel} matches a PR-number grammar (${platformNote(platform, grammars)}), so no PR number can be resolved for this item; this cannot be closed by command until one is known`
      );
      continue;
    }
    console.log(`close-reconcile: OPEN ${it.rel} id=${it.fmId} arm=${it.arm} sha=${it.deliverySha} pr=${it.prNumber} platform=${it.platform} grammar=${it.grammar}`);
    console.log(
      `close-reconcile:   remediation: node .aai/scripts/close-work-item.mjs --ref ${it.fmId} --pr ${it.prNumber} --commit ${it.deliverySha}`
    );
  }
  if (unreadable.length > 0) {
    console.log(
      `close-reconcile: ${items.length} item(s) found, ${unreadable.length} document(s) could not be read — the close ceremony did not run before merge, or the scan is incomplete`
    );
  } else {
    console.log(`close-reconcile: ${items.length} item(s) found — the close ceremony did not run before merge`);
  }
  exit(1);
}

// pairItems(items) -> [{ primary, spec|null }]. D3's "never two" rule for an
// intake doc and its paired spec: a spec doc (docs/specs/**) whose
// frontmatter id equals "spec-<primary id>" is closed in the SAME
// close-work-item.mjs invocation as its primary doc (--spec), never as a
// second standalone invocation. An unpaired spec item still closes on its
// own.
//
// Spec-AC-05 — WHEN the literal `spec-<primary id>` convention misses (an
// off-convention id pair), a spec item's OWN `links.requirement` — the path
// it already declares as its primary, read verbatim — is the fallback pair
// key: `specByRequirement`, matched against the primary item's own `rel`.
function pairItems(items) {
  const specs = items.filter((i) => i.isSpec);
  const primaries = items.filter((i) => !i.isSpec);
  const specById = new Map(specs.map((s) => [s.fmId, s]));
  const specByRequirement = new Map(
    specs.filter((s) => s.linksRequirement).map((s) => [s.linksRequirement, s])
  );
  const paired = new Set();
  const plan = [];
  for (const p of primaries) {
    const spec = (p.fmId ? specById.get(`spec-${p.fmId}`) : undefined) ?? specByRequirement.get(p.rel) ?? null;
    if (spec) paired.add(spec);
    plan.push({ primary: p, spec });
  }
  for (const s of specs) {
    if (!paired.has(s)) plan.push({ primary: s, spec: null });
  }
  return plan;
}

function runApply(root, a, b, platform, grammars) {
  const { items, unreadable, excluded } = computeItems(root, a, b, platform, grammars);
  for (const x of excluded) console.log(`close-reconcile: EXCLUDED ${x.rel} reason=${x.reason}`);
  if (items.length === 0 && unreadable.length === 0) {
    console.log('close-reconcile: CLEAN — nothing to apply');
    exit(0);
  }

  let failed = false;

  // REMEDIATION ROUND 4 (P2) — an unreadable doc refuses --apply too; the
  // scan is incomplete and this file writes nothing for a path it cannot
  // even read.
  for (const u of unreadable) {
    failed = true;
    process.stderr.write(
      `close-reconcile: REFUSED ${u.rel} reason=doc-unreadable — could not read this touched document (${u.error}); the scan is incomplete, nothing written for it\n`
    );
  }

  const unresolvableSlug = items.filter((i) => i.reason === 'slug-unresolvable');
  for (const it of unresolvableSlug) {
    failed = true;
    process.stderr.write(
      `close-reconcile: REFUSED ${it.rel} reason=slug-unresolvable — no frontmatter "id:", cannot close, nothing written\n`
    );
  }

  const unresolvableAttribution = items.filter((i) => i.reason === 'attribution-unresolvable');
  for (const it of unresolvableAttribution) {
    failed = true;
    process.stderr.write(
      `close-reconcile: REFUSED ${it.rel} id=${it.fmId} reason=attribution-unresolvable — no commit in the range touches this path, cannot close, nothing written\n`
    );
  }

  // D4 (REMEDIATION ROUND 4, P1) — a document's PR number comes ONLY from
  // the commits that touched IT; when none of those carry a trailing
  // "(#N)" this ONE item is refused by name — never the whole batch, and
  // never a silent fallback to some OTHER item's PR number.
  const prUnknown = items.filter((i) => i.reason === 'pr-number-unknown');
  for (const it of prUnknown) {
    failed = true;
    process.stderr.write(
      `close-reconcile: REFUSED ${it.rel} id=${it.fmId} reason=pr-number-unknown ${platformNote(platform, grammars)} — no commit subject touching ${it.rel} matches a PR-number grammar, nothing written\n`
    );
  }

  // Spec-AC-04(a) — already terminal; there is no commit/PR to close it
  // WITH, only telemetry to backfill by hand. Never guessed by --apply.
  const terminalNoTelemetry = items.filter((i) => i.reason === 'terminal-without-telemetry');
  for (const it of terminalNoTelemetry) {
    failed = true;
    process.stderr.write(
      `close-reconcile: REFUSED ${it.rel} id=${it.fmId} reason=terminal-without-telemetry — already terminal with empty links.commits and no work_item_closed event; fix this doc's telemetry directly, nothing written by --apply\n`
    );
  }

  // Spec-AC-04(b) — the mentioned doc's own path was never touched by this
  // range, so it carries no delivery commit to close WITH either; close it
  // as data (M2's own remedy), never through --apply.
  const idMentionUnpaired = items.filter((i) => i.reason === 'id-mention-unpaired');
  for (const it of idMentionUnpaired) {
    failed = true;
    process.stderr.write(
      `close-reconcile: REFUSED ${it.rel} id=${it.fmId} reason=id-mention-unpaired — a delivered document claims this doc (a Paired or Carried label) but it has no paired spec anywhere in the corpus; close it manually, nothing written by --apply\n`
    );
  }

  const resolvable = items.filter((i) => !i.reason);
  const plan = pairItems(resolvable);
  for (const { primary, spec } of plan) {
    // The PAIR shares ONE close-work-item.mjs invocation, so it shares ONE
    // --pr/--commit pair: the PRIMARY's own per-item attribution drives it
    // (primary is the document this pairing pass exists to close
    // correctly — BLOCKING-1 — and is always in `resolvable` here since a
    // blocked reason would have excluded it above).
    const cliArgs = ['--ref', primary.fmId, '--pr', primary.prNumber, '--commit', primary.deliverySha];
    if (spec) cliArgs.push('--spec', spec.fmId);
    try {
      execFileSync('node', [CLOSE_WORK_ITEM, ...cliArgs], {
        cwd: root, stdio: ['ignore', 'pipe', 'pipe'], encoding: 'utf8',
      });
    } catch (err) {
      failed = true;
      const detail = String(err?.stderr || err?.message || err).trim();
      process.stderr.write(`close-reconcile: close-work-item.mjs failed for ${primary.fmId}: ${detail}\n`);
      continue;
    }
    // Re-read to confirm the flip actually landed (defense-in-depth; the
    // write itself is owned entirely by close-work-item.mjs's own D6
    // transaction — this is a read, never a second write). Guarded like the
    // spawn above it: one item's unreadable doc (EACCES, a concurrent
    // checkout) must not abort the remaining items in the batch.
    const abs = path.join(root, primary.rel);
    let statusAfter;
    try {
      const after = fs.readFileSync(abs, 'utf8');
      const fmAfter = parseFrontmatter(after);
      statusAfter = String(fmAfter?.status ?? '').toLowerCase();
    } catch (err) {
      failed = true;
      const detail = String(err?.message || err).trim();
      process.stderr.write(
        `close-reconcile: ${primary.rel} could not be re-read to confirm the close-work-item.mjs flip: ${detail}\n`
      );
      continue;
    }
    if (!TERMINAL_DOC_STATUS.has(statusAfter)) {
      failed = true;
      process.stderr.write(
        `close-reconcile: ${primary.rel} still reads status "${statusAfter}" after close-work-item.mjs returned — apply did not flip it\n`
      );
      continue;
    }
    console.log(`close-reconcile: CLOSED ${primary.rel} (pr #${primary.prNumber}, commit ${primary.deliverySha}) platform=${primary.platform} grammar=${primary.grammar}`);
  }
  exit(failed ? 1 : 0);
}

function main() {
  const args = parseArgs(process.argv.slice(2));
  const root = args.root ? path.resolve(args.root) : process.cwd();
  const range = resolveRange(root, args.range);
  if (!range.ok) {
    process.stderr.write(`${rangeErrorMessage(args.range, range.reason)}\n`);
    exit(2);
  }
  // D3: --platform wins; otherwise the shared classifier over --root's origin.
  const platform = args.platform ?? detectPlatform(root);
  const grammars = grammarsFor(platform);
  if (args.mode === 'apply') runApply(root, range.a, range.b, platform, grammars);
  else runCheck(root, range.a, range.b, platform, grammars);
}

runMain(() => main(), {
  onError(err) {
    process.stderr.write(`close-reconcile: internal error (${err.message})\n`);
    process.exitCode = 1;
  },
});

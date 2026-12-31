// Docs hygiene & drift audit core (RFC-0002 / SPEC-0001).
// Pure analysis: classifies every prefixed doc under docs/ and derives drift
// verdicts. REPORTS only — never writes to any doc, plan, or backlog file.

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync, execSync } from 'node:child_process';
import {
  DOC_STATUS_ENUM, TERMINAL_AC, TERMINAL_DOC_STATUS, DOC_TYPE_ENUM, DOC_ID_RE,
  DEFAULT_CATEGORY_PREFIXES, extractDocIds, normalizeAcStatus,
  parseFrontmatter, parseAcTable, parseLeanAcTable, parseISODate, parseReviewBy,
  specFrozenInBody, validateCanonicalFrontmatter, validateProductFrontmatter,
  asList, toPosix, slugFamilyForPath,
  detectNearMissAcTable, parseRequirementsSection, splitRawTableCells,
} from './docs-model.mjs';
import { guardConfigPresent } from './guard-config.mjs';
import { siblingTest } from './product-translations.mjs';
import { isMetricsFlushRecord, isRecoveryRecord, metricsFlushDateToTs } from './metrics-flush-record.mjs';

// CONFIG_PATH stays here (audit-core owns its scan root); the PRESENCE probe
// that flips enforced vs report-only mode is the SHARED one from
// lib/guard-config.mjs (CHANGE-0009 D8) — the same file also carries the
// independence/close_gate/doc_number_guard dials read by state.mjs and the
// pre-commit hooks, so the coupling is documented at one import site.
export const CONFIG_PATH = 'docs/ai/docs-audit.yaml';
export const EVENTS_PATH = 'docs/ai/EVENTS.jsonl';
// CHANGE docs-ai-canon — the vendored inventory of allowed DIRECT children of
// docs/ai/, and the runtime dir it governs. Read root-relative (the same
// discipline as CONFIG_PATH): the audited project's OWN synced copy is the
// authority, so a project pinned to an older layer is judged by the canon it
// actually has.
export const DOCS_AI_DIR = 'docs/ai';
export const DOCS_AI_CANON_PATH = '.aai/system/DOCS_AI_CANON.list';
// #133 — the flush ledger (metrics-flush.mjs writes one compact JSON object per
// line, keyed by ref_id, behind a `#`-comment preamble). Same path convention
// as EVENTS_PATH; read-only consumption by falseOpenEvidence's Arm D.
export const METRICS_PATH = 'docs/ai/METRICS.jsonl';
const SCAN_ROOT = 'docs';
// RFC-0003 / SPEC-0002 SEAM-3: the canonicalization layer archives originals to
// `docs/_archive/` (with underscore). The historical exclude list named
// `archive` (no underscore), which would let archived docs be scanned and
// mis-flagged as orphans. Both names are excluded so the chosen archive dir is
// consistently treated as preserved-not-active.
const EXCLUDE_DIRS = new Set(['ai', 'knowledge', 'archive', '_archive', 'project-sessions', 'templates']);
const ID_FILE_RE = DOC_ID_RE;
// CHANGE-0012 / spec-slug-refs-across-tooling D3: `<TYPE>-DRAFT-<slug>.md`
// basenames (SPEC-0015 slug-first drafts) are first-class audit citizens —
// the same `(?:DRAFT|\d{1,5})` filename form generate-docs-index.mjs and
// allocate-doc-number.mjs already accept. A DRAFT doc's audit id is its
// frontmatter slug `id`; its fileId stays null (no display id until merge).
const DRAFT_FILE_RE = /^[A-Z]+(?:-[A-Z]+)*-DRAFT(?=[-.])/;
const OPEN_STATUSES = new Set(['draft', 'implementing']);
// CHANGE-0027 / SPEC-0039 D1 — eligible statuses for the false-open drift
// heuristic. Deliberately separate from OPEN_STATUSES (which still drives
// ONLY probable-stale-open): false-open additionally covers `accepted`.
const FALSE_OPEN_STATUSES = new Set(['draft', 'implementing', 'accepted']);
// RFC-0009 L0/L1 level-inflation guard: the literal `Ceremony justification: `
// body line. Shared by the close gate and the done-drift check
// (spec-l1-close-gate D2/D3) — one definition, no fork.
const CEREMONY_JUSTIFICATION_RE = /(?:^|\n)Ceremony justification:[ \t]*\S/;
// spec-l1-close-gate D2 — lean-eligibility comes ONLY from a validly declared
// ceremony_level of 0 or 1. Absent/null = legacy implicit L2; a garbage value
// keeps full canonical requirements (fail-closed, same discipline as the
// dispatch: a bad declaration can only ever ADD ceremony, never remove it).
const isLeanCeremonyLevel = (clRaw) => clRaw !== undefined && clRaw !== null
  && (String(clRaw) === '0' || String(clRaw) === '1');
// spec-l1-close-gate / gate-ac-row-escaped-pipe-blind — the AC table parsers
// (both the lean `parseLeanAcTable` and the canonical `parseAcTable`) split
// rows on a naive `|`, so a row whose cell carries a literal pipe (plain `|`
// OR an escaped `\|`, which neither parser unescapes) gains a phantom cell,
// fails the column-count check, and is SILENTLY dropped — leaving a consumer
// to validate only the survivors while a declared row goes unchecked. Both
// parsers return `declaredIds` (every Spec-AC id in the SAME line set the row
// loop walks, dropped rows included); a declared id absent from the parsed
// `rows` is an unparseable row. One shared reconciliation function serves
// BOTH table shapes (gate-ac-row-escaped-pipe-blind D2) so the close gate and
// the done-drift check can never diverge from each other, for either shape.
const unparseableAcIds = (table) => {
  // Compare on the LEADING Spec-AC-NN of each parsed row's id cell, matching how
  // declaredIds is extracted (`^\s*\|\s*(Spec-AC-\d+)\b`). A well-formed but
  // suffixed id cell (e.g. "Spec-AC-02 (note)") parses cleanly and must NOT be
  // misreported as an unparseable pipe-drop — it declared and it parsed.
  //
  // spec-close-ceremony-sweep Spec-AC-12 — reconciled by MULTIPLICITY, not
  // presence. A plain Set membership check (the pre-fix shape) collapses a
  // DUPLICATE id: if "Spec-AC-01" is declared twice — once as a row that
  // parses cleanly, once as a pipe-broken row the header-length check drops —
  // `parsed.has('Spec-AC-01')` is true from the good copy alone, so the
  // second, unparseable copy silently disappears. Counting BOTH sides and
  // requiring declaredCount > parsedCount catches the id even when one of its
  // copies parsed fine.
  const parsedCounts = new Map();
  for (const r of table.rows) {
    const m = String(r['Spec-AC'] ?? '').match(/^(Spec-AC-\d+)\b/);
    const id = m ? m[1] : r['Spec-AC'];
    parsedCounts.set(id, (parsedCounts.get(id) ?? 0) + 1);
  }
  const declaredCounts = new Map();
  for (const id of (table.declaredIds ?? [])) {
    declaredCounts.set(id, (declaredCounts.get(id) ?? 0) + 1);
  }
  const out = [];
  for (const [id, declaredCount] of declaredCounts) {
    const parsedCount = parsedCounts.get(id) ?? 0;
    if (declaredCount > parsedCount) out.push(id);
  }
  return out;
};
const DEFAULT_STALE_DAYS = 90;
// closeout-candidate detection (SPEC-0003 / CHANGE-0004): parents are scoped to
// rfc/prd only (change docs also carry links.spec and would false-positive), and
// only non-terminal, ready statuses are eligible (draft excluded — not yet ready).
const CLOSEOUT_PARENT_TYPES = new Set(['rfc', 'prd']);
const CLOSEOUT_PARENT_STATUSES = new Set(['proposed', 'accepted', 'implementing']);
// Rollout-progress parents: EVERY non-terminal status, INCLUDING draft/frozen —
// a draft umbrella that already spawned child docs is making progress worth
// showing (broader than closeout's "ready to close" set, which excludes draft;
// PR #154 review, Codex P2).
const ROLLUP_PARENT_STATUSES = new Set(['draft', 'proposed', 'accepted', 'implementing', 'frozen']);

// SPEC-0006 Spec-AC-06 — open-decision-on-done guard. A body line that asserts an
// UNRESOLVED decision: a token below combined with a WARNING context (a literal
// WARNING word or a GitHub `> [!WARNING]` callout block), or an explicit
// `<!-- OPEN-DECISION -->` marker. Narrow on purpose — an ordinary informational
// note (no token, no WARNING) must NOT trip it (false-positive negative control).
const OPEN_DECISION_TOKEN_RE = /\b(?:unresolved|open decisions?|must be (?:resolved|confirmed|decided)|pending (?:confirmations?|decisions?)|to be (?:resolved|confirmed|decided))\b/i;
const OPEN_DECISION_COMMENT_RE = /<!--\s*OPEN-DECISION\s*-->/i;

// --- config -----------------------------------------------------------------

// `text` (hook-gate-staged-content D1, Codex P1 on PR #569): parse this
// content instead of the working-tree file; `null` means no config at all.
export function loadConfig(root, { text } = {}) {
  const p = path.join(root, CONFIG_PATH);
  if (text === null) return null;
  if (text === undefined && !guardConfigPresent(path.dirname(p))) return null;
  const cfg = {
    legacy_until_date: null,
    stale_after_days: DEFAULT_STALE_DAYS,
    plan_scan_mode: 'lenient',
    scan_exclude: [],
    backlog_globs: [],
    review_by_methods: [],
    category_prefixes: [...DEFAULT_CATEGORY_PREFIXES],
    // SPEC-0011 G5/config — close-time gate enforcement mode. Only the CALLERS
    // (the G5 pre-commit hook, the closeout skills) consult this to choose
    // block-vs-warn; `--gate` itself always returns the raw predicate exit code.
    // Default report-only keeps mid-migration downstream repos non-blocking.
    close_gate: 'report-only',
    // SPEC-0013 H1/config — body-lint enforcement mode, mirroring close_gate.
    // Consulted only by the pre-commit hook to choose block-vs-warn;
    // `--lint-body-file` itself always returns the raw predicate exit code.
    body_lint: 'report-only',
    // RFC-0009 / spec-scale-adaptive-ceremony — project-owned L3
    // protected-surface list (POLICY + canonical defaults live in
    // .aai/workflow/WORKFLOW.md "Ceremony levels"). Consult-time input for
    // Planning (a spec touching a listed path must declare ceremony_level: 3)
    // and review upward re-classification; no mechanical diff enforcement yet.
    protected_paths_l3: [],
    // CHANGE docs-ai-canon — project-owned ADDITIONS to the vendored
    // .aai/system/DOCS_AI_CANON.list (allowed direct children of docs/ai/).
    // Lives here, not in the vendored list, so an /aai-update never clobbers a
    // target project's legitimate extra dir. Absent key / absent file / a
    // malformed value all yield [] — the fail-safe direction is STRICTER
    // (more entries reported), and the class is WARN-only, so an over-report
    // costs the operator a glance, never a blocked commit.
    docs_ai_canon_extra: [],
  };
  const LIST_KEYS = new Set(['scan_exclude', 'backlog_globs', 'review_by_methods', 'category_prefixes', 'protected_paths_l3', 'docs_ai_canon_extra']);
  let listKey = null;
  for (const raw of (text ?? fs.readFileSync(p, 'utf8')).split('\n')) {
    const line = raw.replace(/#.*$/, '').trimEnd();
    if (!line.trim()) continue;
    const item = line.match(/^\s+-\s+(.*)$/);
    if (item && listKey) { cfg[listKey].push(item[1].trim().replace(/^["']|["']$/g, '')); continue; }
    // key pattern allows digits after the first char (protected_paths_l3)
    const kv = line.match(/^([a-zA-Z_][a-zA-Z0-9_]*):\s*(.*)$/);
    if (!kv) continue;
    const [, key, rawVal] = kv;
    const val = rawVal.trim();
    if (LIST_KEYS.has(key)) {
      listKey = key;
      // an explicit value replaces the default (block items follow when empty)
      if (val && val !== '[]') {
        cfg[key] = val.replace(/^\[|\]$/g, '').split(',').map(s => s.trim().replace(/^["']|["']$/g, '')).filter(Boolean);
        listKey = null;
      } else {
        cfg[key] = [];
        if (val === '[]') listKey = null;
      }
      continue;
    }
    listKey = null;
    if (key === 'legacy_until_date') cfg.legacy_until_date = val || null;
    else if (key === 'stale_after_days') cfg.stale_after_days = Number(val) || DEFAULT_STALE_DAYS;
    else if (key === 'plan_scan_mode') cfg.plan_scan_mode = (val === 'strict') ? 'strict' : 'lenient';
    else if (key === 'close_gate') cfg.close_gate = (val === 'enforce') ? 'enforce' : 'report-only';
    else if (key === 'body_lint') cfg.body_lint = (val === 'enforce') ? 'enforce' : 'report-only';
  }
  return cfg;
}

// --- docs/ai canon (CHANGE docs-ai-canon) ------------------------------------
// Downstream agents invented TWO ad-hoc dirs under docs/ai/ in two days
// (docs/ai/validation/, since canonicalized as CHANGE-0118, and docs/ai/hitl/,
// which is NOT canonical — HITL decisions belong in docs/decisions/DECISION-*.md
// per SKILL_HITL step 4a, channel state in docs/ai/hitl-channel.json). Both
// leaked as untracked noise / mislocated evidence and were found only by the
// operator, by hand. Prose does not fire; a deterministic inventory does.
//
// Pure fs — no git, no EVENTS — so the class runs identically under --quick
// (the umbrella --quick lesson: a summary signal that vanishes in quick mode is
// a signal nobody trusts). REPORT-ONLY (WARN): never feeds hardFail or
// needsTriage. A future dial could escalate it; deliberately not built here.

// The vendored inventory as a Set of exact names, or null when the file is
// absent/empty — which DISABLES the class. Judging a repo that never synced the
// list would flag every child of docs/ai at once; silence is the only safe
// reading of "no canon".
export function loadDocsAiCanon(root) {
  let raw;
  try {
    raw = fs.readFileSync(path.join(root, DOCS_AI_CANON_PATH), 'utf8');
  } catch (err) {
    // ENOENT = unsynced/older layer -> class disabled by design (silent).
    // Anything else (EACCES, broken symlink, EIO) is a REAL failure: say so
    // loudly instead of silently disabling the guard (runtime-file EACCES
    // lesson — an unreadable registry must not masquerade as an absent one).
    if (err && err.code !== 'ENOENT') {
      console.error(`docs-audit: WARNING — docs/ai canon registry unreadable (${err.code || err.message}); docs_ai_noncanon class disabled this run`);
    }
    return null;
  }
  const names = new Set();
  for (const line of raw.split('\n')) {
    const name = line.replace(/#.*$/, '').trim();
    if (name) names.add(name);
  }
  return names.size ? names : null;
}

// Project-owned extras, sanitized. Only a plain basename can ever BE a direct
// child of docs/ai/, so entries with path separators or the special names
// '.'/'..' are dropped rather than silently widening the allow-set
// (fail-safe = stricter). Dotfiles (.session-context.md) remain valid names.
function docsAiCanonExtra(config) {
  const raw = config?.docs_ai_canon_extra;
  if (raw !== undefined && raw !== null && !Array.isArray(raw)) {
    // A scalar (docs_ai_canon_extra: scratch.md) is a config mistake; the
    // fail-safe direction (treat as empty = stricter) stands, but silently
    // ignoring the operator's intent hides the mistake — say so (bot P2).
    console.error('docs-audit: WARNING — docs_ai_canon_extra must be a YAML list; scalar value ignored (treated as empty)');
    return [];
  }
  if (!Array.isArray(raw)) return [];
  return raw.filter(n => typeof n === 'string'
    && n.trim() !== '' && n === n.trim()
    && !n.includes('/') && !n.includes('\\')
    && n !== '.' && n !== '..');
}

// A directory whose contents are nothing but run output (*.log / *.txt / *.md
// files, no subdirs) — the shape both live incidents took. `.gitkeep` is
// ignored (a placeholder, not content); an EMPTY dir is not claimed as run
// output (no evidence either way -> generic hint).
const RUN_OUTPUT_FILE_RE = /\.(?:log|txt|md)$/i;
function isRunOutputDir(abs) {
  let kids;
  try {
    kids = fs.readdirSync(abs, { withFileTypes: true });
  } catch {
    return false;
  }
  if (kids.some(k => k.isDirectory())) return false;
  const files = kids.filter(k => k.name !== '.gitkeep');
  return files.length > 0 && files.every(k => RUN_OUTPUT_FILE_RE.test(k.name));
}

// One deterministic hint per entry, chosen by SHAPE (never by guesswork), so
// the report tells the operator where the thing actually belongs.
function docsAiRemediationHint(abs, name, isDir) {
  if (/^hitl/.test(name)) {
    return 'HITL decisions belong in docs/decisions/DECISION-*.md; channel state is docs/ai/hitl-channel.json';
  }
  if (isDir && isRunOutputDir(abs)) {
    return 'runtime run output: move under a canonical ignored dir (tdd/validation/reports) or delete';
  }
  return 'not a canonical docs/ai entry — see .aai/system/DOCS_AI_CANON.list; project-specific additions go in docs-audit.yaml docs_ai_canon_extra';
}

// Every DIRECT child of docs/ai/ that is in neither the vendored canon nor the
// project extension. Returns [{ name, kind, hint }] sorted by name; an absent
// canon list or an absent docs/ai/ yields [] (both skip, never throw).
export function docsAiNonCanonFor(root, config) {
  const canon = loadDocsAiCanon(root);
  if (!canon) return [];
  const allowed = new Set([...canon, ...docsAiCanonExtra(config)]);
  const dir = path.join(root, DOCS_AI_DIR);
  let entries;
  try {
    entries = fs.readdirSync(dir, { withFileTypes: true });
  } catch {
    return [];
  }
  const out = [];
  for (const entry of entries) {
    if (allowed.has(entry.name)) continue;
    const isDir = entry.isDirectory();
    out.push({
      name: entry.name,
      kind: isDir ? 'dir' : 'file',
      hint: docsAiRemediationHint(path.join(dir, entry.name), entry.name, isDir),
    });
  }
  return out.sort((a, b) => a.name.localeCompare(b.name));
}

// --- git probes (skipped in quick mode) --------------------------------------

function git(root, cmd) {
  try {
    return execSync(`git ${cmd}`, { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  } catch {
    return null;
  }
}

export function firstCommitDate(root, rel) {
  // no --follow: its rename detection mis-attributes a file's add commit to
  // an unrelated commit that added similar content (CHANGE-0002 D13 fixture)
  const out = git(root, `log --diff-filter=A --format=%cs -- "${rel}"`);
  if (!out) return null;
  const lines = out.split('\n').filter(Boolean);
  return lines.length ? lines[lines.length - 1] : null;
}

// SPEC docs-history-is-one-git-call-per-doc — the question firstCommitDate
// answers with one subprocess PER DOCUMENT, answered for every document in ONE
// walk of the add-history (measured: 536 subprocesses / 15.8 s -> 1 walk / 49 ms).
//
// D5 — the records are separated by real NUL bytes, not by a date-shaped regex.
// argv cannot carry a NUL but the stream does not need it to: `-z` makes
// --name-only emit NUL-TERMINATED paths and the pretty placeholder `%x00` puts a
// literal NUL in the header from an ASCII format string. Splitting on NUL then
// yields an EMPTY token immediately before every date, so a header is told apart
// from a path by POSITION, never by what it looks like. `-z` also settles a live
// hazard: in line mode core.quotePath (default true) C-quotes a non-ASCII path
// ("docs/specs/SPEC-0001-caf\303\251.md"), a key that would match no scanned doc
// and silently cost that document its date.
// D6 — --no-renames is mandatory: without it a close-ceremony
// CHANGE-DRAFT-x.md -> CHANGE-0046-x.md rename is reported as R, --diff-filter=A
// drops it, and documents lose their date silently (measured on this corpus by
// dropping the flag: 21 of 536 on 2026-08-21, 23 when the intake measured it on
// e0223a7 — the corpus moved, the defect did not). It is the CHANGE-0002
// D13 --follow hazard arriving from the other direction. --full-history is
// deliberately NOT passed: the shipped per-file call does not use it either.
// D7 — the stream is newest-first, so the LAST write for a path is its OLDEST
// add, which is exactly the value firstCommitDate takes from its own output.
const ADD_DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export function buildFirstCommitDateMap(root) {
  let raw;
  try {
    raw = execFileSync('git', [
      'log', '-z', '--no-renames', '--diff-filter=A', '--format=%x00%cs',
      '--name-only',
      // --name-only prints paths relative to the REPOSITORY ROOT while callers
      // hold paths relative to `root`; with `root` a subdirectory of the repo
      // every lookup would miss silently. --relative re-bases them on the
      // process cwd, which is `root`, and is a no-op at a repository root.
      '--relative',
      '--', SCAN_ROOT,
    ], { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1 << 28 });
  } catch {
    return null;   // D3 — no git, no history, or a failed walk: the caller falls
  }                // back to the shipped per-file call rather than to a wrong date
  const map = new Map();
  let date = null, expectDate = false, firstPath = false;
  for (const token of raw.split('\0')) {
    if (token === '') { expectDate = true; firstPath = false; continue; }
    if (expectDate) {
      // A parser that cannot recognise its own stream must not guess at it.
      if (!ADD_DATE_RE.test(token)) return null;
      date = token; expectDate = false; firstPath = true; continue;
    }
    // one newline separates the header record from the name list that follows it
    const rel = firstPath && token.charCodeAt(0) === 10 ? token.slice(1) : token;
    firstPath = false;
    if (rel && date) map.set(rel, date);
  }
  return map;
}

function lastEditDate(root, rel) {
  return git(root, `log -1 --format=%cs -- "${rel}"`) || null;
}

// spec-close-ceremony-sweep Spec-AC-15 (fu-docsaudit-idmention-probe-per-doc)
// — the sibling of buildFirstCommitDateMap/SPEC docs-history-is-one-git-call-
// per-doc, applied to MENTION dates instead of ADD dates: the shipped
// per-document call (`git log -1 --grep="<id>" --format=%cs`, preserved below
// only as the historical comment) cost one subprocess per scanned doc and
// searched the FULL commit message (subject + body) — git's own --grep scope,
// no boundary anchoring, whatever `lastIdMentionDate` used to hand it.
// buildCommitMessageLog walks the WHOLE history ONCE — no --grep, no per-id
// filter at the git level — and every id's mention date is then resolved by a
// plain substring search of the SAME cached full message against every id
// (this project's ids carry no BRE metacharacters, so a substring test is
// git-grep-equivalent here). Records are NUL-delimited (`%x00` before each,
// mirroring buildFirstCommitDateMap's D5) because `%B` (the raw body) can
// itself contain newlines a `\n`-split would misparse as new records.
// Newest-first (git log's default order) is exactly what "last mention"
// needs: the FIRST match in this order is the most recent one.
function buildCommitMessageLog(root) {
  let raw;
  try {
    raw = execFileSync('git', ['log', '--format=%x00%cs%x1f%B'], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1 << 28,
    });
  } catch {
    return null;   // no git, or no commits: caller degrades to "no mention found"
  }
  const entries = [];
  for (const rec of raw.split('\0')) {
    if (!rec) continue;
    const sep = rec.indexOf('\x1f');
    if (sep < 0) continue;
    entries.push({ date: rec.slice(0, sep), message: rec.slice(sep + 1) });
  }
  return entries;
}

// One-call-per-audit id-mention map: EVERY scanned doc's id resolved against
// the SAME cached commit list (one buildCommitMessageLog walk), never a
// second subprocess per id. A repository with no history (or no git at all)
// yields an EMPTY map — every lookup then falls back to `?? null` below,
// matching what the per-file call would have returned for the same repo.
export function buildIdMentionDateMap(root, files, categoryPrefixes) {
  const map = new Map();
  const commitLog = buildCommitMessageLog(root);
  if (!commitLog) return map;
  for (const f of files) {
    let content;
    try {
      content = fs.readFileSync(path.join(root, f.rel), 'utf8');
    } catch {
      continue;
    }
    const fm = parseFrontmatter(content);
    const ids = extractDocIds(path.basename(f.rel), categoryPrefixes) ?? { primary: f.fileId };
    const id = fm?.id ?? ids.primary;
    if (!id || map.has(id)) continue;
    let found = null;
    for (const c of commitLog) {
      if (c.message.includes(id)) { found = c.date; break; }
    }
    map.set(id, found);
  }
  return map;
}

// CHANGE-0027 / SPEC-0039 D4 — mention boundary (CHANGE-0002 D11 extended to
// slugs). A numbered id (TYPE-NNNN, e.g. CHANGE-0027) allows a trailing "-"
// (so a basename mention "CHANGE-0009-<slug>" counts for CHANGE-0009) but
// never matches inside a longer sibling numeric id (CHANGE-030 never matches
// inside CHANGE-0301). A slug id (no trailing digit) never matches inside a
// longer sibling slug (its right boundary excludes "-" too).
const NUMBERED_ID_RE = /^[A-Z]+(?:-[A-Z]+)*-\d{1,5}(?:-\d+)?$/;
function idMentionRegex(id) {
  const esc = String(id).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  return NUMBERED_ID_RE.test(id)
    ? new RegExp(`(?<![0-9A-Za-z])${esc}(?![0-9])`)
    : new RegExp(`(?<![0-9A-Za-z-])${esc}(?![0-9A-Za-z-])`);
}

// D3 — commit hashes that ADDED the doc's file (the intake commit(s)); these
// never count as delivery evidence (no --follow, per CHANGE-0002 D13, mirrors
// firstCommitDate).
function addCommitHashes(root, rel) {
  const out = git(root, `log --diff-filter=A --format=%H -- "${rel}"`);
  return out ? new Set(out.split('\n').filter(Boolean)) : new Set();
}

// D2(a)/D3/D4 — every commit whose SUBJECT is delivery-shaped (feat/fix/chore)
// AND mentions `id` at a real boundary. `git log --grep` pre-filters at the
// git level (cheap, may over-match); the exact D4 boundary regex re-checks
// the SUBJECT only (never the body), so a coincidental body-only mention can
// never masquerade as delivery evidence.
const DELIVERY_SUBJECT_RE = /^(feat|fix|chore)(\([^)]*\))?!?:/;

// D2(c) corroboration — an Evidence cell whose ONLY content is a path under
// docs/ai/tdd/ (this project's RED/GREEN proof-log convention) is same-session
// test-pass proof, not delivery corroboration. See falseOpenEvidence below.
const TDD_LOG_EVIDENCE_RE = /docs\/ai\/tdd\//;

// CHANGE-0028 / SPEC-docs-audit-d2-evidence-hardening D2(c) v2 — a mixed cell
// (TDD log path PLUS other content) still counts toward hasDeliveryEvidence
// when it also carries a delivery-grade citation: a git-verified commit hash,
// or a PR reference. Hash tokens are boundary-guarded (never match inside a
// longer alphanumeric run, e.g. a TDD log timestamp like
// `20260716T233008Z`) so only a maximal, isolated lowercase-hex run is a
// candidate; each candidate is then verified against the audited repo's git
// object store (a failed probe simply does not count — never a flag).
const HASH_TOKEN_RE = /(?<![0-9A-Za-z])[0-9a-f]{7,40}(?![0-9A-Za-z])/g;
const PR_REF_RE = /\bPR\s*#\d+/i;
const PR_URL_RE = /\/pull\/\d+(?![0-9])/;
// D2(b) Arm B in-flight discriminator — payload.commit's trimmed WHOLE value
// must be hash-shaped; a descriptive validation-window sentence never matches.
const PLAUSIBLE_HASH_RE = /^[0-9a-f]{7,40}$/;

// D2(c) v2 — does `cell` carry a delivery-grade citation (D2(ii))? Only
// consulted for a cell that ALSO mentions docs/ai/tdd/ (the mixed-cell case);
// a TDD-mention-free cell is already handled by the preserved v1 arm.
function cellHasDeliveryCitation(root, cell) {
  return deliveryCitationToken(root, cell) !== null;
}

// spec-ac-table-premature-flip-recurs D4 — the SAME probe as
// cellHasDeliveryCitation, returning WHICH token made the cell delivery-grade
// instead of a bare boolean. The pre-handoff guard has to name the offending
// citation for the agent to fix it; a predicate that only says "somewhere in
// this cell" would send the agent hunting (Constitution Art. 4). Hash tokens
// are probed first and in cell order, exactly as the v2 arm did, so the
// boolean wrapper above is behavior-identical to its previous body.
function deliveryCitationToken(root, cell) {
  const tokens = cell.match(HASH_TOKEN_RE) ?? [];
  for (const tok of tokens) {
    if (git(root, `rev-parse --quiet --verify ${tok}^{commit}`) !== null) return tok;
  }
  const pr = PR_REF_RE.exec(cell) ?? PR_URL_RE.exec(cell);
  return pr ? pr[0] : null;
}

// #134 — committer date of a delivery commit, normalized to UTC `Z` so it
// compares lexically against event `ts` / flush ts as one total order. Read-only
// and never throws: a git-probe failure or an unparseable date yields '' (that
// hash contributes no delivery timestamp — fail-closed, keeps the doc flagged).
function commitDateTs(root, hash) {
  const iso = git(root, `show -s --format=%cI ${hash}`);
  if (!iso) return '';
  const d = new Date(iso.trim());
  return Number.isNaN(d.getTime()) ? '' : d.toISOString();
}

function deliveryCommitsForId(root, id) {
  const out = git(root, `log --grep="${id}" --format=%H%x1f%s`);
  if (!out) return [];
  const re = idMentionRegex(id);
  const commits = [];
  for (const line of out.split('\n')) {
    if (!line) continue;
    const sep = line.indexOf('\x1f');
    if (sep < 0) continue;
    const hash = line.slice(0, sep);
    const subject = line.slice(sep + 1);
    if (DELIVERY_SUBJECT_RE.test(subject) && re.test(subject)) commits.push([hash, subject]);
  }
  return commits;
}

// Date-only summaries represent the end of their day for supersession;
// historical timestamped summaries retain their exact delivery instant.
const flushDateToTs = metricsFlushDateToTs;

// spec-ac-table-premature-flip-recurs D1 — D2(c) as ONE function with TWO
// consumers: falseOpenEvidence below (the audit's own arm, unchanged in
// behavior) and acFlipCheckDoc (the pre-handoff guard). The guard's whole
// value is that it agrees with the audit case for case; keying it on the
// audit's own arm makes that agreement STRUCTURAL instead of maintained, the
// same one-definition/two-gate-consumers pattern SPEC-0160 D2 established
// after a live instance of exactly this divergence.
//
// Returns { fires, deliveryRows }. `fires` is the D2(c) verdict; `deliveryRows`
// are the done rows whose Evidence carries the delivery-grade citation, which
// the guard needs to name and the audit ignores.
//
// Read the block's doc comment (above falseOpenEvidence's call site) for WHY
// the TDD-log discriminator exists — it is the distinction between "the tests
// passed here" and "this shipped", and it is what keeps a mid-flight terminal
// table legitimate.
//
// spec-close-ceremony-sweep Spec-AC-13 — LEAN fallback. `ac` is always the
// CANONICAL parseAcTable result; a ceremony 0/1 doc's `## Acceptance
// Criteria` table never sets `ac.hasGate` (parseAcTable only recognizes the
// `## Acceptance Criteria Status` heading), so before this fallback the
// premature-flip guard was structurally blind to every lean doc — the exact
// gap TEST-539 closes. `content`, when given, is parsed with
// parseLeanAcTable and used ONLY when the canonical table did not already
// fire; a doc that volunteers the full canonical table keeps reading through
// the canonical path unchanged (mirrors gateContent's own precedence).
export function acTableDeliverySignal(root, ac, content = null) {
  let table = ac;
  if (!table?.hasGate && content != null) {
    const lean = parseLeanAcTable(content);
    if (lean.hasLean) table = lean;
  }
  if (!table || (!table.hasGate && !table.hasLean) || table.rows.length === 0) {
    return { fires: false, deliveryRows: [] };
  }
  const statuses = table.rows.map(r => normalizeAcStatus(r['Status'] ?? '').status);
  const allTerminal = statuses.every(s => TERMINAL_AC.has(s));
  const doneRows = table.rows.filter((r, i) => statuses[i] === 'done');
  const allDoneEvidenced = doneRows.every(r => rowHasEvidence(r));
  const deliveryRows = doneRows.filter(r => {
    if (!rowHasEvidence(r)) return false;
    const cell = String(r['Evidence'] ?? '');
    return !TDD_LOG_EVIDENCE_RE.test(cell) || cellHasDeliveryCitation(root, cell);
  });
  return {
    fires: allTerminal && allDoneEvidenced && deliveryRows.length > 0,
    deliveryRows,
  };
}

function pendingAcProof(doc, ac, content, extraMethods) {
  const none = { rowIds: new Set(), pending: [] };
  const table = ac.hasGate || !isLeanCeremonyLevel(doc.fm?.ceremony_level) ? ac : parseLeanAcTable(content);
  if (!table.rows.length || unparseableAcIds(table).length || doc.nearMiss.length) return none;
  const rowIds = new Set(table.declaredIds);
  if (rowIds.size !== table.rows.length) return none;

  const pending = [];
  for (const row of table.rows) {
    const id = row['Spec-AC'].match(/^(Spec-AC-\d+)\b/)?.[1];
    const { status, canonical } = normalizeAcStatus(row['Status']);
    const reviewBy = row['Review-By'];
    const review = parseReviewBy(reviewBy, extraMethods);
    if (!rowIds.has(id) || !canonical || review.kind === 'invalid') return none;
    if (status !== 'blocked' && status !== 'deferred') continue;
    const reason = String(row['Notes'] ?? '').trim();
    const reasonText = reason.replace(/^[\s`*_]+|[\s`*_.!?]+$/g, '');
    if (review.kind === 'none' || !/\p{L}/u.test(reasonText)
      || /^(?:tbd|todo|n\/a|none|pending|blocked|deferred|unknown)$/i.test(reasonText)) return none;
    pending.push({ ref: `${doc.id}/${id}`, status, reason, reviewBy });
  }
  return { rowIds, pending };
}

// A parent subject is partial only when it names a uniquely resolved,
// requirement-linked spec with its own verified pending obligations.
function parentPartialDelivery(doc, commits, entries, extraMethods) {
  const parentRefs = [doc.id, doc.fileId, doc.rel].filter(Boolean);
  const hashes = new Set();
  const pending = [];
  for (const spec of entries) {
    if (docTypeOf(spec.fm) !== 'spec' || !spec.fmId
      || !FALSE_OPEN_STATUSES.has(String(spec.fm.status).toLowerCase())
      || !asList(spec.fm.links?.requirement).some(ref => parentRefs.includes(ref.replace(/^\.\//, '')))) continue;
    const refs = [...new Set([spec.fmId, ...spec.fileIds].filter(Boolean))]
      .filter(ref => {
        const { matches } = matchDocId(entries, ref);
        return matches.length === 1 && matches[0] === spec;
      }).map(idMentionRegex);
    const mentioned = [...commits].filter(([, subject]) => refs.some(re => re.test(subject)));
    if (!mentioned.length) continue;
    const ac = parseAcTable(spec.content);
    const nearMiss = detectNearMissAcTable(spec.content).warnings;
    const proof = pendingAcProof({ id: spec.fmId, fm: spec.fm, nearMiss }, ac, spec.content, extraMethods);
    if (!proof.pending.length) continue;
    pending.push(...proof.pending);
    for (const [hash] of mentioned) hashes.add(hash);
  }
  return { hashes, pending };
}

// The latest whole-doc reopen (terminal -> open), or null. AC-row lifecycle
// entries and open-to-open transitions are no reopen evidence.
function wholeDocReopen(events, idCandidates) {
  const lifecycle = events.filter(e => {
    if (e.event !== 'doc_lifecycle' || !idCandidates.includes(e.ref) || !Number.isFinite(Date.parse(e.ts))) return false;
    const from = String(e.payload?.from ?? '').toLowerCase();
    const to = String(e.payload?.to ?? '').toLowerCase();
    return !(FALSE_OPEN_STATUSES.has(from) && FALSE_OPEN_STATUSES.has(to));
  });
  const latest = lifecycle.reduce((a, b) => !a || Date.parse(b.ts) > Date.parse(a.ts) ? b : a, null);
  const to = String(latest?.payload?.to ?? '').toLowerCase();
  const from = String(latest?.payload?.from ?? '').toLowerCase();
  return FALSE_OPEN_STATUSES.has(to) && TERMINAL_DOC_STATUS.has(from) ? { at: Date.parse(latest.ts), to } : null;
}

// Governed documents, the records under docs/ai (its .yaml files are settings)
// and the generated indexes: a commit that changes nothing else tells about a
// document, it does not deliver one. An unanswered git probe is no such commit.
const RECORD_PATH_RE = /^docs\/(?:(?:issues|specs|requirements|rfc|releases)\/|INDEX[^/]*\.md$|ai\/(?!.*\.ya?ml$))/;
function isRecordOnlyCommit(root, hash) {
  const out = git(root, `show -m --first-parent --no-renames --name-only -z --format= ${hash}`);
  return out !== null && out.split('\0').filter(Boolean).every(p => RECORD_PATH_RE.test(p));
}

// Classify the existing evidence signals before deciding whether any attest
// whole-item delivery. Keep partial evidence visible without feeding drift.
function falseOpenEvidence(root, doc, events, local, classifyParentCommits) {
  const reasons = [];
  const partial = [];
  const pending = [...local.pending];
  const idCandidates = [...new Set([doc.id, doc.fileId].filter(Boolean))];
  const idRef = (ref, cand) => ref === cand || String(ref).startsWith(cand + '/');

  const commits = new Map();
  const addCommits = addCommitHashes(root, doc.rel);
  for (const id of idCandidates) {
    for (const [hash, subject] of deliveryCommitsForId(root, id)) {
      if (!addCommits.has(hash)) commits.set(hash, subject);
    }
  }
  // Talk about a reopened document must not raise the finding again.
  const reopen = wholeDocReopen(events, idCandidates);
  if (reopen) {
    for (const hash of [...commits.keys()]) {
      if (!(Date.parse(commitDateTs(root, hash)) < reopen.at) && isRecordOnlyCommit(root, hash)) commits.delete(hash);
    }
  }
  const parent = commits.size ? classifyParentCommits(commits) : null;
  if (parent) pending.push(...parent.pending);
  const partialHashes = local.pending.length ? new Set(commits.keys()) : parent?.hashes ?? new Set();
  const deliveryHashes = [...commits.keys()].filter(hash => !partialHashes.has(hash));
  const commitReason = hashes => {
    const shortHashes = [...hashes].slice(0, 3).map(h => h.slice(0, 7));
    return `delivery commit(s) ${shortHashes.join(', ')} mention ${doc.id}`;
  };
  if (partialHashes.size) partial.push(commitReason(partialHashes));
  if (deliveryHashes.length) reasons.push(commitReason(deliveryHashes));

  // Preserve the legacy numbered-ref hash discriminator. A row is partial
  // only at the exact id/Spec-AC boundary and only when that row parsed.
  const acEvents = events.filter(e => e.event === 'ac_evidence' && (idRef(e.ref, doc.id)
    || (doc.fileId && doc.fileId !== doc.id && idRef(e.ref, doc.fileId)
      && typeof e.payload?.commit === 'string' && PLAUSIBLE_HASH_RE.test(e.payload.commit.trim()))));
  const rowEvents = new Set(acEvents.filter(e => local.pending.length && idCandidates.some(id =>
    String(e.ref).startsWith(id + '/') && local.rowIds.has(String(e.ref).slice(id.length + 1)))));
  const deliveryEvents = acEvents.filter(e => !rowEvents.has(e));
  if (rowEvents.size) partial.push('ac_evidence event(s) for ' + [...new Set([...rowEvents].map(e => e.ref))].join(', '));
  if (deliveryEvents.length) reasons.push('ac_evidence event');

  const closeEvents = events.filter(e => e.event === 'work_item_closed' && idCandidates.some(id => idRef(e.ref, id)));
  if (closeEvents.length) reasons.push('work_item_closed event');
  deliveryEvents.push(...closeEvents);

  // The pre-handoff check keeps using the unaltered status-table signal.
  if (acTableDeliverySignal(root, doc.ac).fires) {
    if (local.pending.length) partial.push('AC Status table has delivery evidence and pending rows');
    else reasons.push('AC Status table fully terminal with evidence');
  }

  // Flush records are keyed only by the frontmatter work-item slug.
  const metricsDates = [...readMetricsFlushes(root)]
    .filter(([ref]) => doc.id && idRef(ref, doc.id))
    .map(([, date]) => Date.parse(flushDateToTs(date)));
  if (metricsDates.length) reasons.push('work-item flush record (METRICS.jsonl)');

  // A real whole-doc reopen must postdate the remaining delivery evidence.
  // An undated ledger entry cannot be proven older than the reopen.
  if (reasons.length && reopen) {
    const deliveryDates = [
      ...deliveryEvents.map(e => Date.parse(e.ts)),
      ...deliveryHashes.map(hash => Date.parse(commitDateTs(root, hash))),
      ...metricsDates,
    ];
    if (deliveryDates.length && deliveryDates.every(t => Number.isFinite(t) && t < reopen.at)) {
      return { evidenced: false, reasons: [`reopened (doc_lifecycle -> ${reopen.to}) supersedes prior delivery evidence`], partial, pending };
    }
  }
  return { evidenced: reasons.length > 0, reasons, partial, pending };
}

// --- events -----------------------------------------------------------------

export function readEvents(root) {
  const p = path.join(root, EVENTS_PATH);
  if (!fs.existsSync(p)) return [];
  const events = [];
  for (const line of fs.readFileSync(p, 'utf8').split('\n')) {
    if (!line.trim()) continue;
    try { events.push(JSON.parse(line)); } catch { /* tolerate partial lines */ }
  }
  return events;
}

// #133 / D1/D4 — a Map of every final flush `ref_id` in docs/ai/METRICS.jsonl to
// its latest flush `date_utc` (or null when a record carries none). The ledger
// is JSONL with a leading `#`-comment preamble, so blank and `#`-prefixed lines
// are skipped and each JSON.parse is guarded — a missing file, a comment-only
// file, or a malformed line yields no entry and never throws (fail-closed,
// mirroring readEvents's existsSync + per-line try/catch). The date is carried
// (not just the ref) so supersession can timestamp a METRICS-only delivery
// (#133 x #134): without it a flush-only doc has no delivery time and ANY
// reopen — even one predating the flush — would wrongly supersede it.
export function readMetricsFlushes(root) {
  const flushes = new Map();   // ref_id -> latest date_utc (date or UTC timestamp) | null
  const p = path.join(root, METRICS_PATH);
  if (!fs.existsSync(p)) return flushes;
  for (const line of fs.readFileSync(p, 'utf8').split('\n')) {
    const t = line.trim();
    if (!t || t.startsWith('#')) continue;
    try {
      const rec = JSON.parse(t);
      if (!isMetricsFlushRecord(rec)) continue;
      // recover-archived-state-runs: runs written late by --recover-archives are not delivery evidence.
      if (isRecoveryRecord(rec)) continue;
      const rid = String(rec.ref_id);
      const date = (rec.date_utc != null) ? String(rec.date_utc) : null;
      const prev = flushes.has(rid) ? flushes.get(rid) : null;
      // Compare normalized instants: a date-only flush is the end of its day,
      // while a historical timestamp has second-level precision.
      flushes.set(rid, (prev && date)
        ? (flushDateToTs(date) > flushDateToTs(prev) ? date : prev)
        : (date ?? prev));
    } catch { /* tolerate a malformed flush line */ }
  }
  return flushes;
}

// SPEC-0011 G3 — read-only probe for a corroborating code-review artifact under
// docs/ai/{reviews,reports}/ whose filename contains the doc id, per the naming
// convention `docs/ai/{reviews,reports}/*<ID>*`. Boundary-aware: the id must not be
// immediately flanked by an ADDITIONAL digit, so a shorter id (e.g. SPEC-001) is not
// falsely corroborated by an artifact named for a longer sibling (e.g. SPEC-0011) —
// mirroring the `id + '/'` roll-up boundary discipline used elsewhere in the engine.
function reviewArtifactExists(root, id) {
  const esc = String(id).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const re = new RegExp(`(?<![0-9])${esc}(?![0-9])`);
  for (const sub of ['reviews', 'reports']) {
    const dir = path.join(root, 'docs/ai', sub);
    if (!fs.existsSync(dir) || !fs.statSync(dir).isDirectory()) continue;
    for (const name of fs.readdirSync(dir)) {
      if (re.test(name)) return true;
    }
  }
  return false;
}

// SPEC-0011 G3 — is a `Review-By: code-review` claim on `id` corroborated by an
// event (code_review_completed, or work_item_closed with code_review ~ /^pass/i)
// whose ref equals or rolls up to the id, OR by a review/report artifact?
function reviewClaimBacked(events, id, root) {
  const refMatch = (ref) => String(ref) === id || String(ref).startsWith(id + '/');
  const byEvent = events.some(e => {
    if (!refMatch(e.ref)) return false;
    if (e.event === 'code_review_completed') return true;
    if (e.event === 'work_item_closed') {
      const cr = e.payload?.code_review;
      return typeof cr === 'string' && /^pass/i.test(cr);
    }
    return false;
  });
  return byEvent || reviewArtifactExists(root, id);
}

// --- scan -------------------------------------------------------------------

export function scanAuditDocs(root, { scopePath = null, scanExclude = [] } = {}) {
  const found = [];
  const base = path.join(root, SCAN_ROOT);
  // spec-product-doc-translations D5: a product-doc translation sibling is
  // not a doc of its own (never audited, indexed or resolved); off unless
  // product_docs.translations is set.
  const isSibling = siblingTest(root);
  const visit = (dir, depth) => {
    if (!fs.existsSync(dir)) return;
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (depth === 0 && entry.isDirectory() && EXCLUDE_DIRS.has(entry.name)) continue;
      const full = path.join(dir, entry.name);
      // SPEC-0007 WARNING-1 — normalize to POSIX forward-slash separators so that
      // scanExclude glob matching (POSIX) and the Orphans section of docs/INDEX.md
      // carry forward-slash paths on every OS (no backslashes on Windows).
      const rel = toPosix(path.relative(root, full));
      if (scanExcluded(rel, scanExclude)) continue;
      if (entry.isDirectory()) { visit(full, depth + 1); continue; }
      if (isSibling(rel)) continue;
      const admitted = admitScanFile(rel, entry.name);
      if (!admitted) continue;
      if (scopePath) {
        const scope = toPosix(path.relative(root, path.resolve(root, scopePath)));
        if (rel !== scope && !rel.startsWith(scope.replace(/\/+$/, '') + '/')) continue;
      }
      found.push(admitted);
    }
  };
  visit(base, 0);
  return found.sort((a, b) => a.rel.localeCompare(b.rel));
}

const scanExcluded = (rel, scanExclude) =>
  scanExclude.some(g => rel === g || rel.startsWith(g.replace(/\/+$/, '') + '/'));

// The per-file admission rule of the scan, shared by the working-tree walk
// above and the staged doc set below (hook-gate-staged-content D1), so the two
// cannot disagree on which docs exist. Returns { rel, fileId } or null.
function admitScanFile(rel, name) {
  if (!name.endsWith('.md') || name === 'INDEX.md') return null;
  const m = name.match(ID_FILE_RE);
  // RFC-0003 / SPEC-0002: canonical docs are named <domain>.md (no ID
  // prefix); they carry their id in frontmatter and must still be scanned
  // so their canonical-provenance schema is validated. Their fileId is
  // derived from the frontmatter id at parse time.
  // rel is POSIX-normalized (SPEC-0007 WARNING-1), so compare against a
  // POSIX literal — path.join(...)+path.sep would be backslash on Windows
  // and never match the forward-slash rel, dropping family docs there.
  // spec-product-docs-capability-model D1 (SEAM-1, Spec-AC-02): the
  // hardcoded `inCanonical` literal is generalized into the shared
  // DOC_FAMILIES registry predicate — canonical AND product (and any
  // future family) are admitted through this ONE scan-admit branch.
  const inFamily = !!slugFamilyForPath(rel);
  // CHANGE-0012 D3: DRAFT basenames join the scan set so `--gate <slug>`
  // can resolve them and `--check --strict --path <DRAFT>` is non-vacuous.
  const isDraft = !m && DRAFT_FILE_RE.test(name);
  if (!m && !isDraft && !inFamily) return null;
  return { rel, fileId: m ? m[1] : null };
}

// --- backlog cross-check (read-only) -----------------------------------------

function backlogDoneClaims(root, globs, knownIds) {
  const claims = new Set();
  for (const g of globs) {
    const p = path.join(root, g);
    if (!fs.existsSync(p) || !fs.statSync(p).isFile()) continue;
    for (const line of fs.readFileSync(p, 'utf8').split('\n')) {
      if (!/✅|\bDone\b/i.test(line)) continue;
      for (const id of knownIds) {
        if (line.includes(id)) claims.add(id);
      }
    }
  }
  return claims;
}

// --- classification + drift ---------------------------------------------------

function daysBetween(fromYmd, toDate) {
  const d = parseISODate(fromYmd);
  if (!d || d.invalid) return null;
  return Math.floor((toDate.getTime() - d.getTime()) / 86400000);
}

function rowHasEvidence(row) {
  const e = (row['Evidence'] ?? '').trim();
  return e !== '' && e !== '—' && e !== '-';
}

// SPEC-0006 Spec-AC-06 — scan a doc body for an open-decision marker OUTSIDE
// fenced code blocks. Returns { marker, line } (1-based) for the first hit, or
// null. Fenced ``` / ~~~ regions are skipped so inline examples never trip it.
export function findOpenDecisionMarker(content) {
  const lines = String(content ?? '').split('\n');
  let inFence = false;
  let fenceCh = null;
  let calloutActive = false;
  for (let i = 0; i < lines.length; i += 1) {
    const raw = lines[i];
    const fence = raw.match(/^\s*(```|~~~)/);
    if (fence) {
      const ch = fence[1][0];
      if (!inFence) { inFence = true; fenceCh = ch; }
      else if (raw.trim()[0] === fenceCh) { inFence = false; fenceCh = null; }
      continue;
    }
    if (inFence) continue;

    // Strip inline code spans before any pattern test so markers that appear
    // only inside backticks (documentation examples, not real callouts) are not
    // matched. Fenced-code-block awareness is handled above; this covers the
    // single-line inline case.
    const stripped = raw.replace(/`[^`\n]*`/g, '');

    if (OPEN_DECISION_COMMENT_RE.test(stripped)) return { marker: 'OPEN-DECISION marker', line: i + 1 };

    // Track a `> [!WARNING]` callout: its contiguous blockquote lines are a
    // warning context too (the token may sit on a following quoted line).
    const isCalloutHeader = /^\s*>\s*\[!WARNING\]/i.test(raw);
    const isBlockquote = /^\s*>/.test(raw);
    if (isCalloutHeader) calloutActive = true;
    else if (calloutActive && !isBlockquote) calloutActive = false;

    const inWarning = /\bWARNING\b/.test(stripped) || (calloutActive && isBlockquote);
    if (inWarning && OPEN_DECISION_TOKEN_RE.test(stripped)) {
      return { marker: 'WARNING with open-decision token', line: i + 1 };
    }
  }
  return null;
}

// --- body lint (SPEC-0013 H1 / D1-D2) -----------------------------------------
// Three conservative rules over the body AFTER the frontmatter block. Fenced
// code blocks and inline code spans are NEVER flagged (the CHANGE-0007 intake
// itself carries `</content>` in inline code — mandatory negative control).
// Fence model (D1, CommonMark-aligned, conservative): a fence opens at a line
// starting (after optional whitespace) with N >= 3 backticks or tildes; it
// closes only at a fence-chars-only line of >= N of the SAME character. Nested
// shorter fences inside an open fence are content, not fences. Two SPEC-0013
// review-W3 refinements: a line-initial backtick run with another backtick on
// the same line is an inline span, not a fence (backtick info strings may not
// contain backticks), and inline code spans may cross line breaks within a
// paragraph (minimal multi-line pairing; the span interior is never flagged).

const STRAY_MARKUP_RE = /<\/content>|<content>|<\/invoke>|<invoke |<result>|<\/result>|<function_results>|<\/function_results>|<parameter /i;
// (a) unfilled ID residue (literal X's): SPEC-XXXX, PRD-XXXX, ...
const PLACEHOLDER_ID_RE = /\b[A-Z]{2,}-X{4,}\b/;
// (b) literal all-caps angle token: <PLACEHOLDER>, <TODO_FILL>. Mixed-case /
// prose angle text (`<why isolation is or is not useful>`) is intentionally
// NOT flagged — false-positive posture wins (D1).
const PLACEHOLDER_ANGLE_RE = /<[A-Z][A-Z0-9_]{2,}>/;

// All backtick runs in a string, with positions and lengths.
function backtickRuns(s) {
  const runs = [];
  const re = /`+/g;
  let m;
  while ((m = re.exec(s)) !== null) runs.push({ start: m.index, end: m.index + m[0].length, len: m[0].length });
  return runs;
}

// Mask inline code spans in a single line, CommonMark-style: a run of N
// backticks opens a span closed by the NEXT run of exactly N backticks; the
// span content (and its delimiters) is blanked. Unpaired runs stay literal, so
// a lone ``` in prose cannot mis-pair with a later single-backtick span.
function maskInlineCode(line) {
  const runs = backtickRuns(line);
  if (runs.length < 2) return line;
  const chars = line.split('');
  let i = 0;
  while (i < runs.length) {
    let j = i + 1;
    while (j < runs.length && runs[j].len !== runs[i].len) j += 1;
    if (j < runs.length) {
      for (let k = runs[i].start; k < runs[j].end; k += 1) chars[k] = ' ';
      i = j + 1;
    } else {
      i += 1;
    }
  }
  return chars.join('');
}

// spec-close-ceremony-sweep Spec-AC-14 (fu-mask-duplicates-docs-audit-core) —
// THE canonical fenced/inline code-specimen masker. lintBody below and
// spec-lint.mjs's clarification-marker / ac-vague-term rules both call
// maskSpecimens; there is no second copy. Masked characters become spaces,
// but NEWLINES and `|` are PRESERVED, so line numbers stay exact and no table
// row's cell count can shift (spec-lint relies on this for its AC-table
// findings; lintBody does not care either way, so sharing costs it nothing).
//
// Fence tracking: an opening run of >= 3 backticks or tildes closes ONLY at a
// later line consisting solely of the SAME character, in a run at least as
// long as the opener — a shorter or differently-charactered run never closes
// it (previously: any same-character run closed it regardless of length, so a
// short stray run inside a longer specimen leaked the remainder as live).
// SPEC-0013 W3b (CommonMark): a backtick fence's info string may not contain
// a backtick, so a line-initial backtick run that closes on the SAME line
// (e.g. ``` x ``` as a 3-run inline code span) is not a fence open at all —
// it falls through to ordinary inline masking instead of opening a phantom
// fence that swallows everything after it, including a live marker several
// lines later (previously: any line-initial backtick run of >= 3 opened a
// fence unconditionally).
// Inline spans: a run of N backticks is closed by the NEXT run of exactly N
// backticks, on the same line or (conservatively, SPEC-0013 W3a) later in the
// same paragraph — a span never crosses a blank line or a fence-shaped line.
function maskSpecimensState(content) {
  const blank = (s) => s.replace(/[^\n|]/g, ' ');
  // maskInlineCode blanks a matched span with plain spaces (no pipe carve-out
  // — lintBody's own findings never needed one); restorePipes reinstates any
  // `|` the raw line actually carried, positions unchanged, so both consumers
  // share ONE masking pass regardless of which one needs the pipe contract.
  const restorePipes = (raw, maskedStr) => {
    let out = '';
    for (let k = 0; k < maskedStr.length; k += 1) out += raw[k] === '|' ? '|' : maskedStr[k];
    return out;
  };
  const maskLine = (raw) => restorePipes(raw, maskInlineCode(raw));
  const lines = String(content ?? '').split(/\r\n|\r|\n/);
  const out = new Array(lines.length);
  let fence = null;   // { ch, len, line }
  for (let i = 0; i < lines.length; i += 1) {
    const raw = lines[i];
    const f = raw.match(/^\s*(`{3,}|~{3,})/);
    const isInlineSpanNotFence = f && !fence && f[1][0] === '`' && raw.slice(f[0].length).includes('`');
    if (f && !isInlineSpanNotFence) {
      const ch = f[1][0];
      const len = f[1].length;
      out[i] = blank(raw);
      if (!fence) {
        fence = { ch, len, line: i + 1 };
      } else {
        const closing = raw.trim();
        const fenceCharsOnly = closing.length > 0 && closing.split('').every((c) => c === ch);
        if (ch === fence.ch && len >= fence.len && fenceCharsOnly) fence = null;
      }
      continue;
    }
    if (fence) { out[i] = blank(raw); continue; }
    const masked = maskLine(raw);
    const leftover = backtickRuns(masked);
    if (leftover.length > 0) {
      const open = leftover[leftover.length - 1];
      let closeAt = -1;
      let closeRun = null;
      for (let j = i + 1; j < lines.length; j += 1) {
        const look = lines[j];
        if (look.trim() === '') break;               // spans cannot cross blank lines
        if (/^\s*(`{3,}|~{3,})/.test(look)) break;   // fence-shaped boundary — stay conservative
        const r = backtickRuns(look).find((x) => x.len === open.len);
        if (r) { closeAt = j; closeRun = r; break; }
      }
      if (closeAt !== -1) {
        out[i] = masked.slice(0, open.start) + blank(masked.slice(open.start));
        for (let j = i + 1; j < closeAt; j += 1) out[j] = blank(lines[j]);
        const closeLine = lines[closeAt];
        out[closeAt] = blank(closeLine.slice(0, closeRun.end)) + maskLine(closeLine.slice(closeRun.end));
        i = closeAt;   // interior lines are span content — skipped entirely
        continue;
      }
    }
    out[i] = masked;
  }
  return { masked: out.join('\n'), unclosedFence: fence };
}

export function maskSpecimens(content) {
  return maskSpecimensState(content).masked;
}

// Lint one doc's content. Returns [{ rule, line, detail }] with 1-based line
// numbers over the ORIGINAL file (frontmatter included in the numbering, never
// in the linted range). Pure function — no filesystem, no git.
export function lintBody(content) {
  const lines = String(content ?? '').split(/\r\n|\r|\n/);
  // skip the frontmatter block if present (parseFrontmatter contract: opening
  // '---' on line 1, closing line starting with '---')
  let start = 0;
  if (lines[0] === '---') {
    for (let i = 1; i < lines.length; i += 1) {
      if (lines[i].startsWith('---')) { start = i + 1; break; }
    }
  }
  const findings = [];
  const lintMaskedLine = (masked, idx) => {
    const stray = masked.match(STRAY_MARKUP_RE);
    if (stray) findings.push({ rule: 'stray-tool-markup', line: idx + 1, detail: `stray tool markup "${stray[0]}"` });
    const phId = masked.match(PLACEHOLDER_ID_RE);
    if (phId) findings.push({ rule: 'template-placeholder', line: idx + 1, detail: `unfilled template id "${phId[0]}"` });
    const phAngle = masked.match(PLACEHOLDER_ANGLE_RE);
    if (phAngle) findings.push({ rule: 'template-placeholder', line: idx + 1, detail: `template placeholder token "${phAngle[0]}"` });
  };
  const body = lines.slice(start).join('\n');
  const { masked, unclosedFence } = maskSpecimensState(body);
  const maskedLines = masked.split('\n');
  for (let i = 0; i < maskedLines.length; i += 1) lintMaskedLine(maskedLines[i], start + i);
  if (unclosedFence) {
    findings.push({ rule: 'unbalanced-fence', line: start + unclosedFence.line, detail: `fence opened here (${unclosedFence.ch.repeat(unclosedFence.len)}) is still open at EOF` });
  }
  return findings;
}

// A scanned document can vanish between the directory scan and its read (a
// concurrent writer, a draft removed by a test). That is not a finding: the
// document is skipped and reported by name (degrade-with-NOTE). Only ENOENT is
// narrowed; every other read error still throws.
export function readScannedDoc(root, rel, vanished) {
  try {
    return fs.readFileSync(path.join(root, rel), 'utf8');
  } catch (err) {
    if (err?.code !== 'ENOENT') throw err;
    vanished.push(rel);
    return null;
  }
}

export function vanishedNoteLine(rel) {
  return `NOTE: vanished during the scan (not audited): ${rel}`;
}

export function runAudit(root, { quick = false, scopePath = null, today = new Date(), strict = false, strictTypes = false } = {}) {
  const config = loadConfig(root);
  const mode = quick ? 'quick' : ((config || strict) ? 'enforced' : 'report-only');
  const staleDays = config?.stale_after_days ?? DEFAULT_STALE_DAYS;
  const legacyUntil = config?.legacy_until_date ?? null;
  const todayUTC = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate()));

  const files = scanAuditDocs(root, { scopePath, scanExclude: config?.scan_exclude ?? [] });
  // SPEC docs-history-is-one-git-call-per-doc D1/D4 — one add-history walk for
  // the whole call, built under EXACTLY the gate the per-document branch below
  // uses (that condition is loop-invariant, so it is hoisted verbatim): --quick
  // and a repository with no legacy_until_date still spawn nothing. The map is
  // discarded with this call — a process-lifetime cache would be wrong the
  // moment a fixture commits.
  // files.length > 1, not > 0: a scoped audit (--path <one doc>, the intake
  // post-save gate) would otherwise pay a whole-corpus walk to answer about a
  // single document. Measured on this repository: walk 49.9 ms against one
  // per-file call 27.6 ms, and the ratio grows with the corpus. Review of this
  // spec found it; a map of null sends the single document down the D3 path.
  const firstCommitMap = (!quick && legacyUntil && files.length > 1) ? buildFirstCommitDateMap(root) : null;
  const events = quick ? [] : readEvents(root);
  const categoryPrefixes = config?.category_prefixes ?? DEFAULT_CATEGORY_PREFIXES;
  // Spec-AC-15 — ONE git log walk resolves every scanned doc's id-mention
  // date; --quick skips it (no git probes at all, same gate every other
  // git-backed signal in this function already honors).
  const idMentionMap = quick ? new Map() : buildIdMentionDateMap(root, files, categoryPrefixes);
  const extraMethods = config?.review_by_methods ?? [];
  const planMode = config?.plan_scan_mode ?? 'lenient';
  const docs = [];
  const violations = [];
  const typeWarnings = [];
  const annotations = [];
  const openDecisionDoneDocs = [];   // SPEC-0006 Spec-AC-06 (report-only)
  const nearMissWarnings = [];       // SPEC-0011 G4 (report-only)
  const reviewClaimUnbacked = [];    // SPEC-0011 G3 (report-only)
  const missingCloseTelemetry = [];  // SPEC-0011 G2 (report-only)
  const bodyLint = [];               // SPEC-0013 H1 (report-only; --strict promotes)
  // RFC-0011 (delta-spec lifecycle) D3 — canonical-provenance drift. Collected
  // per canonical doc during the scan, resolved in a post-pass once every
  // scanned id is known. NO-OP when there are no canonical docs (this repo's
  // live state) — contributes nothing, no false positive.
  const canonicalTrace = [];         // [{ rel, id, requirements: [{ id, provenance }] }]

  const vanished = [];
  let gateEntries;
  const getGateEntries = () => (gateEntries ??= scanGateEntries(root).entries);
  for (const f of files) {
    const content = readScannedDoc(root, f.rel, vanished);
    if (content === null) continue;
    const fm = parseFrontmatter(content);
    const ac = parseAcTable(content);
    // SPEC-0011 G4 — near-miss AC table detection (report-only; NEVER hardFail).
    // Attached to the doc record and aggregated; consumed by docs-audit.mjs and
    // (independently recomputed) by generate-docs-index.mjs.
    const nearMiss = detectNearMissAcTable(content).warnings;
    // filename-derived primary/related/scope (CHANGE-0002 D14/D15)
    const ids = extractDocIds(path.basename(f.rel), categoryPrefixes) ?? { primary: f.fileId, related: [], scope: null };
    const id = fm?.id ?? ids.primary;
    const nextRolloutPhase = nextUnfinishedRolloutPhase(content);
    const doc = {
      rel: f.rel, id, fileId: ids.primary, relatedIds: ids.related, scope: ids.scope,
      fm, ac, cls: null, verdict: null, reasons: [], legacy: false, nearMiss,
      // A `## Rollout Status` roadmap row that is not `done` marks an umbrella with
      // unfinished, not-yet-spec'd work — closeout uses this to avoid a false close
      // suggestion when the linked specs are all done but phases remain.
      rolloutUnfinished: nextRolloutPhase !== null, nextRolloutPhase,
    };
    docs.push(doc);
    // spec-close-ceremony-sweep Spec-AC-11 (amended D7): --strict hard-fails
    // the near-miss shape check ONLY for a doc whose frontmatter status is
    // NON-terminal. TERMINAL_DOC_STATUS (done/deferred/rejected/superseded/
    // legacy/current — the SAME partition IN_FLIGHT_DOC_STATUS/TERMINAL_
    // DOC_STATUS already uses elsewhere in this module for "settled vs in
    // flight") is a PROXY for "pre-existing, not newly introduced", not a
    // mechanism that enforces it: nothing requires a --strict run while a
    // document is open, so a doc created draft with a broken table and
    // flipped to done inside one PR reaches main permanently exempt too
    // (validation-round1 NB-7; code review 20260918T172546Z NON-BLOCKING,
    // both left unremediated by owner decision — the eight live near-miss
    // documents this exemption was measured against are, and were always,
    // all `done`, which is what makes the proxy hold today). A baseline-
    // recorded exemption (the pattern this same diff already uses elsewhere:
    // cd-subshell-leak-baseline.tsv, base-ref-pin-baseline.tsv,
    // degenerate-pass-baseline.tsv) would pin the eight NAMED documents
    // instead of the whole terminal-status class; filed as a follow-up, not
    // shipped here. Report-only even under --strict for a terminal doc,
    // still listed here unconditionally either way.
    if (nearMiss.length) {
      const terminal = TERMINAL_DOC_STATUS.has(String(fm?.status ?? '').toLowerCase());
      nearMissWarnings.push({ id, rel: f.rel, warnings: nearMiss, terminal });
    }

    // SPEC-0013 H1 — body lint over the governed scan set, further excluding
    // docs/plans/ under plan_scan_mode: lenient (operator notes, not authored
    // content). Report-only in the digest; counts toward hardFail ONLY under
    // the explicit --strict flag (D2 — never in config-enforced mode alone).
    if (!(planMode === 'lenient' && f.rel.startsWith('docs/plans/'))) {
      for (const bl of lintBody(content)) {
        bodyLint.push({ rel: f.rel, id, rule: bl.rule, line: bl.line, detail: bl.detail });
      }
    }

    // legacy/new split (D4): first-commit date vs legacy_until_date; untracked => new
    if (!quick && legacyUntil) {
      // D2/D3 — an absent key (untracked, or added outside the walk) and a
      // failed walk both fall back to the shipped per-file call. A key-shape
      // divergence then costs TIME, never a wrong date: the alternative reads
      // an absent key as `null` and reclassifies the whole corpus as new.
      const first = firstCommitMap?.has(f.rel) ? firstCommitMap.get(f.rel) : firstCommitDate(root, f.rel);
      doc.firstCommit = first;
      doc.legacy = first != null && first < legacyUntil;
    } else if (quick || !legacyUntil) {
      // report-only / quick: nothing hard-fails; strict (intake post-save
      // check) treats every doc as new even without a config
      doc.legacy = !strict;
      doc.softLegacy = !strict;
    }

    if (!fm || !fm.id || !fm.status) {
      // operator plan files are work-tracking artifacts, not authored content
      // needing canonical schema (CHANGE-0002 D12)
      if (planMode === 'lenient' && f.rel.startsWith('docs/plans/')) {
        doc.cls = 'tracked-open';
        doc.verdict = 'aligned';
        doc.reasons.push('operator plan file (plan_scan_mode: lenient)');
        continue;
      }
      doc.cls = 'orphan';
      doc.reasons.push(!fm ? 'no frontmatter' : `missing ${!fm.id ? 'id' : 'status'} in frontmatter`);
      continue;
    }
    const status = String(fm.status).toLowerCase();
    if (!DOC_STATUS_ENUM.has(status)) {
      doc.cls = 'orphan';
      doc.reasons.push(`unknown status "${fm.status}"`);
      violations.push({ rel: f.rel, msg: `unknown frontmatter status "${fm.status}"` });
      continue;
    }
    for (const row of ac.rows) {
      // SPEC-0010 Group C (ISSUE-0005) — same shared normalizer as the generator,
      // so a qualified `<canonical> (<qualifier>)` is accepted (base status carried
      // on the row) and only a genuinely-invalid status is a violation.
      const rawStatus = row['Status'] ?? '';
      const norm = normalizeAcStatus(rawStatus);
      row._baseStatus = norm.status;
      if (rawStatus.trim() && !norm.canonical) violations.push({ rel: f.rel, msg: `unknown AC status "${rawStatus}" for ${row['Spec-AC']}` });
      const rb = parseReviewBy(row['Review-By'], extraMethods);
      if (rb.kind === 'invalid') violations.push({ rel: f.rel, msg: `invalid Review-By "${rb.raw}" for ${row['Spec-AC']} (ISO date, skill label, label:date, or "<actor> <method>")` });
    }
    doc.status = status;

    // SPEC-0011 G3 — Review-By truthfulness cross-check (report-only; NEVER
    // hardFail). For any AC row whose Review-By label is `code-review`, require a
    // corroborating review event OR a docs/ai/{reviews,reports}/*<id>* artifact;
    // absent all corroboration → verdict `review-claim-unbacked`. Skipped in quick
    // mode (no EVENTS read). Cross-checked regardless of the row's own status.
    if (!quick) {
      let backed = null;   // computed lazily, once per doc
      for (const row of ac.rows) {
        const rb = parseReviewBy(row['Review-By'], extraMethods);
        if (rb.label && rb.label.toLowerCase() === 'code-review') {
          if (backed === null) backed = reviewClaimBacked(events, id, root);
          if (!backed) {
            reviewClaimUnbacked.push({ id, rel: f.rel, specAc: row['Spec-AC'], reviewBy: row['Review-By'], verdict: 'review-claim-unbacked' });
          }
        }
      }
    }

    // SPEC-0011 G2 — telemetry-at-close (report-only; NEVER hardFail). A
    // `status: done` doc with NO `work_item_closed` event whose ref equals the id
    // (or rolls up id/<suffix>, mirroring the ac_evidence roll-up) is surfaced as
    // `missing-close-telemetry`. Skipped in quick mode (no EVENTS read).
    if (status === 'done' && !quick) {
      const hasClose = events.some(e => e.event === 'work_item_closed'
        && (String(e.ref) === id || String(e.ref).startsWith(id + '/')));
      if (!hasClose) missingCloseTelemetry.push({ id, rel: f.rel });
    }

    // SPEC-0006 Spec-AC-06 — READ-ONLY: a done doc carrying a buried open-decision
    // marker (outside fenced code). Surfaced in its own digest section; NEVER
    // feeds hardFail/needsTriage or any exit code (RFC-0001 mechanism-over-
    // discipline: gated/indexed, not a hard gate until the signal is proven clean).
    if (status === 'done') {
      const od = findOpenDecisionMarker(content);
      if (od) openDecisionDoneDocs.push({ id, rel: f.rel, marker: od.marker, line: od.line });
    }

    // type validation (CHANGE-0001 D7): soft warning, hard with --strict-types
    if (fm.type && !DOC_TYPE_ENUM.has(String(fm.type).toLowerCase())) {
      const msg = `unknown type "${fm.type}" (allowed: ${[...DOC_TYPE_ENUM].join(', ')})`;
      typeWarnings.push({ rel: f.rel, id, msg });
      if (strictTypes) violations.push({ rel: f.rel, msg });
    }

    // canonical provenance validation (RFC-0003 / SPEC-0002 Spec-AC-02):
    // a canonical doc must carry a valid domain slug + non-empty sources list.
    // These are hard schema violations (count toward hardFail under --strict).
    if (String(fm.type ?? '').toLowerCase() === 'canonical') {
      const v = validateCanonicalFrontmatter(fm);
      for (const msg of v.violations) {
        violations.push({ rel: f.rel, msg: `canonical frontmatter: ${msg}` });
      }
      // RFC-0011 D3 — harvest this canonical doc's requirement provenance for
      // the post-scan drift resolution. parseRequirementsSection is the shared
      // reader (D5 — no grammar re-expressed).
      const req = parseRequirementsSection(content);
      if (req.present && req.requirements.length) {
        canonicalTrace.push({
          id, rel: f.rel,
          // sources travel with the trace: the D3 resolver treats ids derivable
          // from a canonical doc's own (archived) sources as traceable.
          sources: Array.isArray(fm.sources) ? fm.sources.map(String) : [],
          requirements: req.requirements.map(r => ({ id: r.id, provenance: r.provenance })),
        });
      }
    }

    // product provenance validation (spec-product-docs-capability-model D2,
    // Spec-AC-01/02): a product doc must carry a valid capability slug and a
    // non-empty delivered_by list. Hard schema violations (count toward
    // hardFail under --strict / enforced mode), parallel to the canonical
    // branch above — audited by construction.
    // Key on the REGISTERED PATH (same source as admission + placement), not
    // the type field: a product-PATH doc with a wrong type must still be
    // product-validated (validateProductFrontmatter flags the type), and a
    // non-product-path doc with a stray type:product must NOT be (Codex P1).
    if (slugFamilyForPath(f.rel)?.type === 'product') {
      const v = validateProductFrontmatter(fm);
      for (const msg of v.violations) {
        violations.push({ rel: f.rel, msg: `product frontmatter: ${msg}` });
      }
    }

    // amendment annotations (CHANGE-0001 D3): recognized sibling fields
    for (const key of ['amendment_note', 'amended_by', 'superseded_by']) {
      if (fm[key]) annotations.push({ id, rel: f.rel, key, value: fm[key] });
    }

    if (status === 'superseded' || status === 'rejected') { doc.cls = 'superseded'; continue; }

    // CHANGE-0027 / SPEC-0039 — false-open drift heuristic. Runs BEFORE the
    // frozen-marker early exit (D6 — a frozen-in-body draft is still checked)
    // and BEFORE the stale-open branch below (D5 — a doc that is both stale
    // and delivery-evidenced upgrades to the more actionable
    // probable-false-open). Skipped entirely in --quick (D7 — no git/EVENTS
    // probes). A doc without delivery evidence falls through unchanged.
    // UMBRELLA MARKER (fix/umbrella-false-open): a deliberately-open
    // multi-phase parent (frontmatter `umbrella: true`, e.g. a phased RFC)
    // accumulates child-phase delivery commits that mention its ref, so the
    // heuristic re-flagged it after EVERY child delivery and the operator had
    // to re-suppress with a fresh doc_lifecycle event each time (recorded
    // recurring toil). The marker declares the open state intentional: the
    // false-open probe is skipped for the doc while it stays open, and every
    // suppressed umbrella is NAMED in the summary line — suppressed noise,
    // never hidden state. Recognition is frontmatter-only (no git/EVENTS
    // probes), so it runs in --quick too (bot review: quick counts must not
    // silently differ). Abuse guard: the marker affects ONLY this heuristic;
    // stale-open, AC-table gates, orphan and every other class unchanged.
    const isUmbrella = FALSE_OPEN_STATUSES.has(status)
      && String(doc.fm?.umbrella ?? '').toLowerCase() === 'true';
    if (isUmbrella) doc.umbrellaOpen = true;

    if (FALSE_OPEN_STATUSES.has(status) && !quick && !isUmbrella) {
      const local = pendingAcProof(doc, ac, content, extraMethods);
      const classifyParentCommits = commits => !ac.hasGate && !nearMiss.length
        && gatesThroughLinkedSpecs(fm, f.rel) && !declaresOwnAcRows(content)
        ? parentPartialDelivery(doc, commits, getGateEntries(), extraMethods) : null;
      const fo = falseOpenEvidence(root, doc, events, local, classifyParentCommits);
      for (const row of fo.pending) {
        annotations.push({ id, rel: f.rel, key: 'pending obligation',
          value: `${row.ref} (${row.status}, Review-By ${row.reviewBy}) — ${row.reason}` });
      }
      if (fo.partial.length) {
        annotations.push({ id, rel: f.rel, key: 'partial delivery evidence', value: fo.partial.join('; ') });
      }
      if (fo.evidenced) {
        doc.verdict = 'probable-false-open';
        doc.reasons.push(...fo.reasons);
        doc.cls = 'drifted';
        continue;
      }
    }

    // legacy frozen-in-body marker (CHANGE-0001 D2): a draft doc carrying
    // SPEC-FROZEN: true is effectively frozen, not a stale-open candidate
    if (status === 'draft' && specFrozenInBody(content)) {
      doc.effectiveStatus = 'frozen';
      doc.reasons.push('SPEC-FROZEN marker in body');
      doc.verdict = 'aligned';
      doc.cls = 'tracked-open';
      continue;
    }

    // drift heuristics (deliverable 2)
    const type = (fm.type ?? '').toLowerCase();
    if (status === 'done') {
      // SPEC-0010 Group C — classify by the normalized BASE status so a qualified
      // `done (pre-existing)` counts as terminal `done`, aligned with the generator.
      const baseOf = (r) => r._baseStatus ?? (r['Status'] ?? '').toLowerCase();
      const nonTerminal = ac.rows.filter(r => !TERMINAL_AC.has(baseOf(r)));
      const doneNoEvidence = ac.rows.filter(r => baseOf(r) === 'done' && !rowHasEvidence(r));
      // gate-ac-row-escaped-pipe-blind D4 — mirror the gate's silent-drop
      // reconciliation on the canonical table too: an unparseable declared row
      // hides its own status, so a done spec carrying one cannot read
      // tracked-done/aligned just because the survivors all look terminal.
      const unparseableCanonical = ac.hasGate ? unparseableAcIds(ac) : [];
      if (ac.hasGate && (nonTerminal.length || doneNoEvidence.length || unparseableCanonical.length)) {
        doc.verdict = 'probable-false-done';
        if (unparseableCanonical.length) doc.reasons.push(`${unparseableCanonical.length} AC row(s) unparseable (${unparseableCanonical.join(', ')} — the cell count does not match the header, so the row's status is hidden; check for a raw or escaped "|" in a cell, or a missing cell)`);
        if (nonTerminal.length) doc.reasons.push(`${nonTerminal.length} AC row(s) non-terminal`);
        if (doneNoEvidence.length) doc.reasons.push(`${doneNoEvidence.length} done AC row(s) without evidence`);
      } else if (!ac.hasGate && type === 'spec') {
        // spec-l1-close-gate D3 — a validly declared ceremony_level 0/1 spec
        // closes on the lean shape (mirrors gateContent exactly): lean AC
        // table (Spec-AC + Status) with terminal rows + the `Ceremony
        // justification: ` line. Anything else (incl. garbage levels —
        // fail-closed) keeps the legacy probable-partial verdict.
        const clRaw = fm.ceremony_level;
        const lean = isLeanCeremonyLevel(clRaw) ? parseLeanAcTable(content) : null;
        if (!isLeanCeremonyLevel(clRaw)) {
          doc.verdict = 'probable-partial';
          doc.reasons.push('status done but mandated AC Status table is absent');
        } else if (!lean.hasLean || lean.rows.length === 0) {
          doc.verdict = 'probable-partial';
          doc.reasons.push(`status done but the ceremony_level ${clRaw} lean AC table (Spec-AC + Status columns) is absent`);
        } else if (!CEREMONY_JUSTIFICATION_RE.test(content)) {
          doc.verdict = 'probable-partial';
          doc.reasons.push(`status done but the ceremony_level ${clRaw} "Ceremony justification: ..." body line is absent`);
        } else {
          // D3 — mirror the gate's silent-drop reconciliation: an unparseable
          // declared row (literal pipe) hides its own status, so a done spec
          // carrying one cannot be trusted done (probable-false-done), exactly
          // as the close gate refuses to pass it.
          const unparseable = unparseableAcIds(lean);
          const leanNonTerminal = lean.rows.filter(r => !TERMINAL_AC.has(normalizeAcStatus(r['Status'] ?? '').status));
          if (unparseable.length) {
            doc.verdict = 'probable-false-done';
            doc.reasons.push(`${unparseable.length} lean AC row(s) unparseable (${unparseable.join(', ')} — the cell count does not match the header, so the row's status is hidden; check for a raw or escaped "|" in a cell, or a missing cell)`);
          }
          if (leanNonTerminal.length) {
            doc.verdict = 'probable-false-done';
            doc.reasons.push(`${leanNonTerminal.length} lean AC row(s) non-terminal`);
          }
          // all lean rows terminal, parseable + justified: aligned (tracked-done below)
        }
      } else if (!ac.hasGate && !quick) {
        const hasCommit = (idMentionMap.get(id) ?? null) != null;
        // PARENT-ID/sub-item refs roll up to the parent, but sibling IDs
        // (CHANGE-0045 vs CHANGE-004) must not cross-match (CHANGE-0002 D11)
        const hasEvidence = events.some(e => (e.event === 'ac_evidence' || e.event === 'work_item_closed')
          && (String(e.ref) === id || String(e.ref).startsWith(id + '/')));
        if (!hasCommit && !hasEvidence) {
          doc.verdict = 'probable-false-done';
          doc.reasons.push('no commit, work_item_closed, or ac_evidence event references this doc');
        }
      }
    } else if (OPEN_STATUSES.has(status) && !quick) {
      const lastEdit = lastEditDate(root, f.rel);
      const lastMention = idMentionMap.get(id) ?? null;
      const editAge = lastEdit ? daysBetween(lastEdit, todayUTC) : null;
      const mentionAge = lastMention ? daysBetween(lastMention, todayUTC) : null;
      if (editAge != null && editAge > staleDays && (mentionAge == null || mentionAge > staleDays)) {
        doc.verdict = 'probable-stale-open';
        doc.reasons.push(`status ${status}, last edit ${lastEdit}, last DOC-ID commit ${lastMention ?? 'never'} (> ${staleDays}d)`);
      }
    }
    if (doc.verdict) { doc.cls = 'drifted'; continue; }
    doc.verdict = 'aligned';

    if (status === 'done') { doc.cls = 'tracked-done'; continue; }

    // obsolete: deferred with every Review-By overdue, or inactive legacy doc
    if (status === 'deferred') {
      const reviewDates = ac.rows.map(r => parseReviewBy(r['Review-By']).date).filter(d => d instanceof Date);
      if (reviewDates.length && reviewDates.every(d => d < todayUTC)) {
        doc.cls = 'obsolete';
        doc.reasons.push('deferred with all Review-By dates overdue');
        continue;
      }
    }
    doc.cls = 'tracked-open';
  }

  // backlog cross-check (read-only, strengthens false-done)
  if (!quick && config?.backlog_globs?.length) {
    const claims = backlogDoneClaims(root, config.backlog_globs, docs.map(d => d.id));
    for (const d of docs) {
      if (claims.has(d.id) && d.cls !== 'tracked-done' && d.cls !== 'superseded') {
        if (d.verdict === 'aligned') d.verdict = 'probable-false-done';
        if (d.cls === 'tracked-open' || d.cls === 'obsolete') d.cls = 'drifted';
        d.reasons.push('backlog row claims Done but doc state disagrees');
      }
    }
  }

  // closeout-candidate detection (SPEC-0003 / CHANGE-0004): READ-ONLY post-pass.
  // Surface every non-terminal rfc/prd parent whose every resolved linked spec
  // is `done`, so an operator can close the parent. Reuses the in-memory docs[]
  // id index and asList() — no second scan. NOT part of hardFail/needsTriage.
  const closeoutCandidates = closeoutCandidatesFor(docs);

  // Rollout progress rollup (done/total children per non-terminal rfc/prd parent):
  // makes an in-flight umbrella's PARTIAL progress visible, which its coarse
  // `status` enum never shows. READ-ONLY, same docs[], runs in --quick.
  const parentProgress = parentProgressFor(docs);
  const lifecycleReviews = lifecycleReviewsFor(docs, parentProgress, todayUTC);

  // duplicate-doc-id detection (SPEC-0057 / ISSUE-0014): READ-ONLY post-pass,
  // same docs[] as closeoutCandidatesFor above — no second scan, no git/EVENTS
  // read, so it runs identically in --quick.
  const duplicateDocIds = duplicateDocIdsFor(docs);

  // docs/ai canon (CHANGE docs-ai-canon): READ-ONLY, pure fs (no git/EVENTS),
  // so it runs identically in --quick. Report-only WARN class — deliberately
  // absent from hardFail AND from needsTriage.
  const docsAiNonCanon = docsAiNonCanonFor(root, config);

  // pending-commit notice (CHANGE-0001 D6): the verdict already reflects the
  // working tree; this only tells the operator which scanned docs differ from git
  let pendingCommit = [];
  if (!quick) {
    const porcelain = git(root, 'status --porcelain -- docs');
    if (porcelain) {
      const dirty = new Set(porcelain.split('\n').map(l => l.slice(3).trim()).filter(Boolean));
      pendingCommit = docs.filter(d => dirty.has(d.rel)).map(d => d.rel);
    }
  }

  // RFC-0011 D3 — resolve canonical-provenance drift now that every scanned id
  // is known. A requirement with an empty/null Provenance is untraced; one
  // naming a spec id that resolves to no scanned doc is broken. When there are
  // no canonical docs this loop is empty — the check contributes nothing.
  const provenanceDrift = [];
  if (canonicalTrace.length) {
    const knownIds = new Set();
    for (const d of docs) {
      for (const k of [d.id, d.fileId, ...(d.relatedIds ?? [])]) {
        if (k) knownIds.add(String(k));
      }
    }
    // RFC-0011 D3 amendment: a canonical doc's own frontmatter `sources:` are
    // part of its provenance universe. docs-canon MOVES contributing specs to
    // docs/_archive/ (excluded from the scan), so a faithful Provenance naming
    // an archived defining spec could never resolve against scanned ids alone
    // — every backfilled/merged requirement in a fully canonicalized repo
    // would be a false "broken-canonical-provenance". Ids derivable from any
    // canonical doc's sources (filename-extracted, same extractDocIds grammar
    // as the scan) are therefore known/traceable — the bidirectional archive
    // back-link guarantees the doc exists.
    for (const c of canonicalTrace) {
      for (const src of c.sources ?? []) {
        const base = String(src).split('/').pop() ?? '';
        const stem = base.replace(/\.md$/i, '');
        if (!stem) continue;
        knownIds.add(stem);
        const ids = extractDocIds(base, categoryPrefixes);
        if (ids?.primary) knownIds.add(ids.primary);
        for (const rid of ids?.related ?? []) knownIds.add(rid);
      }
    }
    for (const c of canonicalTrace) {
      for (const r of c.requirements) {
        if (r.provenance == null) {
          provenanceDrift.push({ rel: c.rel, id: c.id, reqId: r.id, kind: 'untraced-canonical-requirement', detail: 'empty Provenance (never merged from a spec)' });
        } else if (!knownIds.has(String(r.provenance))) {
          provenanceDrift.push({ rel: c.rel, id: c.id, reqId: r.id, kind: 'broken-canonical-provenance', detail: `Provenance "${r.provenance}" resolves to no scanned doc` });
        }
      }
    }
  }

  const orphans = docs.filter(d => d.cls === 'orphan');
  const orphansNew = orphans.filter(d => !d.legacy);
  const orphansLegacy = orphans.filter(d => d.legacy);
  const drift = docs.filter(d => d.cls === 'drifted');
  const planLenient = docs.filter(d => d.reasons.some(r => r.startsWith('operator plan file')));
  const counts = {
    total: docs.length,
    orphans: orphans.length,
    orphansNew: orphansNew.length,
    drifted: drift.length,
    stale: drift.filter(d => d.verdict === 'probable-stale-open').length,
    falseOpen: drift.filter(d => d.verdict === 'probable-false-open').length,
    umbrellaOpen: docs.filter(d => d.umbrellaOpen).length,
    umbrellaIds: docs.filter(d => d.umbrellaOpen).map(d => d.id || d.fileId).filter(Boolean),
    obsolete: docs.filter(d => d.cls === 'obsolete').length,
    trackedOpen: docs.filter(d => d.cls === 'tracked-open').length,
    currentProduct: docs.filter(d => d.status === 'current' && d.cls === 'tracked-open'
      && slugFamilyForPath(d.rel)?.type === 'product').length,
    trackedDone: docs.filter(d => d.cls === 'tracked-done').length,
    superseded: docs.filter(d => d.cls === 'superseded').length,
    violations: violations.length,
    typeWarnings: typeWarnings.length,
    closeoutCandidates: closeoutCandidates.length,
    duplicateDocId: duplicateDocIds.length,
    openDecisionDone: openDecisionDoneDocs.length,
    nearMiss: nearMissWarnings.length,
    // spec-close-ceremony-sweep Spec-AC-11 (amended D7): the subset of
    // nearMiss that is NON-terminal, i.e. the count --strict actually acts
    // on — named separately from the total so the CHECK FAILED line never
    // overstates what promoted it (a terminal doc's finding stays listed but
    // never counted here).
    nearMissBlocking: nearMissWarnings.filter(w => !w.terminal).length,
    reviewClaimUnbacked: reviewClaimUnbacked.length,
    missingCloseTelemetry: missingCloseTelemetry.length,
    bodyLint: bodyLint.length,
    provenanceDrift: provenanceDrift.length,
    docsAiNonCanon: docsAiNonCanon.length,
    docsAiNonCanonNames: docsAiNonCanon.map(e => e.name),
  };
  // SPEC-0011 G2/G3 signals (reviewClaimUnbacked, missingCloseTelemetry) are
  // deliberately ABSENT from hardFail AND from the NEEDS-TRIAGE tally —
  // report-only, preserving the RFC-0002 report-not-block posture (the audit
  // REPORTS; the operator DECIDES).
  // SPEC-0013 H1 (D2): body lint promotes to hardFail ONLY under the explicit
  // --strict flag (the intake POST-SAVE path) — never in config-enforced mode
  // alone, so mid-migration repos with legacy bodies keep a passing --check.
  // spec-close-ceremony-sweep Spec-AC-11 (amended D7): the near-miss AC-table
  // shape check (SPEC-0011 G4) is report-only by default, and under --strict
  // promotes ONLY for a NON-terminal doc (the `terminal` flag set above,
  // TERMINAL_DOC_STATUS) — never in config-enforced mode alone, and never for
  // a terminal doc even under --strict: the table only gates OPEN work, so a
  // terminal doc (M9's 8 live documents are all `done`) cannot newly reach
  // done with a broken table and stays report-only, keeping every existing
  // `--check --strict` seam over this repository's live corpus CLEAN.
  // RFC-0011 D3 — canonical-provenance drift is a hard governance gate: it
  // fails --check in enforced OR --strict mode (mirroring the violations gate),
  // and stays a report-only digest signal otherwise. Empty canonical => zero
  // findings => no effect (this repo stays CLEAN).
  const hardFail = computeHardFail({
    mode, strict, orphansNew, violations, bodyLint,
    nearMissBlocking: counts.nearMissBlocking, provenanceDrift,
  });

  return {
    mode, config, docs, orphansNew, orphansLegacy, drift, violations,
    typeWarnings, annotations, pendingCommit, planLenient, closeoutCandidates,
    parentProgress, lifecycleReviews, duplicateDocIds, openDecisionDoneDocs, nearMissWarnings,
    reviewClaimUnbacked, missingCloseTelemetry, bodyLint, provenanceDrift,
    docsAiNonCanon, counts, hardFail, vanished,
  };
}

// The --check hard-fail rule, ONE copy: runAudit uses it for the whole
// corpus and scopeFindingsToPaths uses it for the in-diff subset, so the two
// can never disagree about what promotes a finding to a failed check.
export function computeHardFail({ mode, strict, orphansNew, violations, bodyLint, nearMissBlocking, provenanceDrift }) {
  return (mode === 'enforced' && (orphansNew.length > 0 || violations.length > 0))
    || (strict && bodyLint.length > 0)
    || (strict && nearMissBlocking > 0)
    || ((mode === 'enforced' || strict) && provenanceDrift.length > 0);
}

// pr-docs-audit-blocks-on-base-findings D2 — the paths a ride changed against
// `ref`: the diff from the merge base to the working tree (committed, staged
// and unstaged; a rename contributes its new path) plus untracked files, as
// repository-relative POSIX paths (the form every finding's `rel` uses).
// Every case where the set cannot be computed returns ok:false with the
// reason, and the caller falls back to the unscoped audit (when in doubt,
// every finding blocks).
export function changedPathsSince(root, ref) {
  const unscoped = (reason) => {
    return { ok: false, paths: null, reason };
  };
  const git = (args) => {
    try {
      return execFileSync('git', ['-C', root, ...args], {
        encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1 << 28,
      });
    } catch { return null; }
  };
  if (git(['rev-parse', '--verify', '--quiet', `${ref}^{commit}`]) === null) return unscoped(`base ref ${ref} does not resolve`);
  const mb = git(['merge-base', ref, 'HEAD']);
  if (mb === null || !mb.trim()) return unscoped(`no merge base between ${ref} and HEAD`);
  const diff = git(['diff', '--name-only', '--no-renames', '-z', '--relative', mb.trim()]);
  const untracked = git(['ls-files', '--others', '--exclude-standard', '-z']);
  if (diff === null || untracked === null) return unscoped(`git could not list the changes against ${ref}`);
  const paths = new Set();
  for (const p of `${diff}\0${untracked}`.split('\0')) if (p) paths.add(toPosix(p));
  return { ok: true, paths, mergeBase: mb.trim(), reason: null };
}

// pr-docs-audit-blocks-on-base-findings D3 — split runAudit's result into the
// findings in documents the ride changed (`view`, rendered and gated exactly
// like an unscoped result) and every other finding (`outside`, listed, never
// counted). Only the classes that feed the verdict or hardFail (plus type
// warnings, and only the blocking subset of near-miss tables) are split;
// report-only classes pass through untouched. A
// duplicate-id group is in the diff when ANY of its paths is.
export function scopeFindingsToPaths(result, changed, { strict = false } = {}) {
  const inDiff = (rel) => changed.has(toPosix(rel));
  const outside = [];
  const split = (items, relOf, describe) => {
    const kept = [];
    for (const it of items) {
      const rels = [].concat(relOf(it));
      if (rels.some(inDiff)) kept.push(it);
      else outside.push({ rel: rels.join(' + '), ...describe(it) });
    }
    return kept;
  };
  const reasons = (d) => (d.reasons ?? []).join('; ');
  const orphansNew = split(result.orphansNew, (d) => d.rel, (d) => ({ kind: 'orphan', detail: reasons(d) }));
  const orphansLegacy = split(result.orphansLegacy, (d) => d.rel, (d) => ({ kind: 'orphan (legacy)', detail: reasons(d) }));
  const drift = split(result.drift, (d) => d.rel, (d) => ({ kind: d.verdict, detail: reasons(d) }));
  const obsolete = split(result.docs.filter((d) => d.cls === 'obsolete'), (d) => d.rel, (d) => ({ kind: 'obsolete', detail: reasons(d) }));
  const violations = split(result.violations, (v) => v.rel, (v) => ({ kind: 'schema violation', detail: v.msg }));
  const typeWarnings = split(result.typeWarnings, (w) => w.rel, (w) => ({ kind: 'type warning', detail: w.msg }));
  const duplicateDocIds = split(result.duplicateDocIds, (g) => g.paths, (g) => ({ kind: 'duplicate doc id', detail: g.id }));
  const bodyLint = split(result.bodyLint, (f) => f.rel, (f) => ({ kind: 'body lint', detail: `line ${f.line} [${f.rule}] ${f.detail}` }));
  // A terminal doc's near-miss table is report-only even under --strict, so
  // it stays where it is; only the blocking (non-terminal) subset is split.
  const nearMissWarnings = [
    ...result.nearMissWarnings.filter((d) => d.terminal),
    ...split(result.nearMissWarnings.filter((d) => !d.terminal), (d) => d.rel, (d) => ({ kind: 'near-miss AC table', detail: d.warnings.map((w) => w.kind).join('; ') })),
  ];
  const provenanceDrift = split(result.provenanceDrift, (p) => p.rel, (p) => ({ kind: p.kind, detail: `${p.reqId}: ${p.detail}` }));
  const nearMissBlocking = nearMissWarnings.filter((w) => !w.terminal).length;
  const counts = {
    ...result.counts,
    orphans: orphansNew.length + orphansLegacy.length,
    orphansNew: orphansNew.length,
    drifted: drift.length,
    stale: drift.filter((d) => d.verdict === 'probable-stale-open').length,
    falseOpen: drift.filter((d) => d.verdict === 'probable-false-open').length,
    obsolete: obsolete.length,
    violations: violations.length,
    typeWarnings: typeWarnings.length,
    duplicateDocId: duplicateDocIds.length,
    nearMiss: nearMissWarnings.length,
    nearMissBlocking,
    bodyLint: bodyLint.length,
    provenanceDrift: provenanceDrift.length,
  };
  const hardFail = computeHardFail({
    mode: result.mode, strict, orphansNew, violations, bodyLint, nearMissBlocking, provenanceDrift,
  });
  const view = {
    ...result, orphansNew, orphansLegacy, drift, violations, typeWarnings,
    duplicateDocIds, bodyLint, nearMissWarnings, provenanceDrift, counts, hardFail,
  };
  return { view, outside };
}

// True iff the doc body declares a `## Rollout Status` roadmap with at least one
// phase/proposal row that is NOT `done` — i.e. the human roadmap says there is
// unfinished, not-yet-spec'd work beyond whatever child specs already exist. The
// "Status" column is located BY HEADER NAME (it sits at different positions in
// RFC-0012 vs RFC-0013), so the check is robust to column order. Used to STOP
// closeout from suggesting an umbrella be closed just because its linked specs are
// all done while phases 3-5 (no child doc yet) are still pending.
export function nextUnfinishedRolloutPhase(content) {
  const lines = String(content ?? '').split(/\r?\n/);
  let inSection = false;
  let statusIdx = -1;
  let phaseIdx = -1;
  let sawHeader = false;
  for (const raw of lines) {
    if (/^##\s/.test(raw)) { inSection = /^##\s+Rollout Status\s*$/i.test(raw); sawHeader = false; continue; }
    if (!inSection) continue;
    const line = raw.trim();
    if (!line.includes('|')) continue;   // a pipe-table row (outer pipes optional)
    let parts = splitRawTableCells(line);
    // Drop the empty edge cells ONLY when the row carries outer pipes, so a table
    // written WITHOUT them (`Phase | Status | ...`) parses identically (PR #155
    // review, Codex P2).
    if (parts[0] === '') parts = parts.slice(1);
    if (parts.at(-1) === '') parts = parts.slice(0, -1);
    const cells = parts.map((c) => c.trim());
    if (cells.every((c) => /^[-:\s]*$/.test(c))) continue;   // separator row (---)
    if (!sawHeader) {
      const headings = cells.map(c => c.toLowerCase());
      statusIdx = headings.indexOf('status');
      phaseIdx = headings.indexOf('phase');
      sawHeader = true;
      continue;
    }
    if (statusIdx < 0) continue;
    const status = (cells[statusIdx] ?? '').toLowerCase();
    if (status && status !== 'done') return { phase: cells[phaseIdx] || null, status };
  }
  return null;
}

export function hasUnfinishedRolloutPhases(content) {
  return nextUnfinishedRolloutPhase(content) !== null;
}

// Does a doc link back to a parent? True when its frontmatter links.rfc or
// links.requirement (scalar or list) names any of parentRefs — the parent's
// slug id and/or its numbered display id (children link by either). The ONE
// reverse-link test: closeoutCandidatesFor, parentProgressFor and the close
// gate's linked-spec lookup (gateViaLinkedSpecs, issue-gate-via-spec D2) all
// call it, so the reports and the gate cannot disagree on what "linked" means.
export function linksBackTo(fm, parentRefs) {
  const reverse = [...asList(fm?.links?.rfc), ...asList(fm?.links?.requirement)];
  return reverse.some((r) => parentRefs.includes(r));
}

// Resolve non-terminal rfc/prd parents whose every linked spec is done.
// Returns [{ id, rel, type, status, specs: [doneSpecId...], suggestedStep }].
// Linked-spec resolution = forward asList(links.spec) UNION reverse links
// (a scanned doc whose links.rfc / links.requirement names the parent, matched on
// the parent's SLUG id OR its numbered DISPLAY id — children link by display id).
// A parent is flagged iff it resolves >= 1 spec, every resolved spec is done, AND
// its body declares no unfinished Rollout Status phase (else all-specs-done is a
// FALSE close signal for an umbrella with not-yet-spec'd phases).
export function closeoutCandidatesFor(docs) {
  // Slug id keeps SPEC-0057's last-writer-wins on a duplicate id; the numbered
  // display id is added ONLY as an alias for a still-free key, so display-id
  // resolution never changes which doc a colliding slug id resolves to (PR #155
  // review, Copilot).
  const byId = new Map();
  for (const d of docs) { if (d.id) byId.set(d.id, d); }
  for (const d of docs) { if (d.fileId && !byId.has(d.fileId)) byId.set(d.fileId, d); }
  const docType = (d) => String(d.fm?.type ?? '').toLowerCase();
  const out = [];
  for (const parent of docs) {
    if (!CLOSEOUT_PARENT_TYPES.has(docType(parent))) continue;
    if (!CLOSEOUT_PARENT_STATUSES.has(parent.status)) continue;
    // The human roadmap declares work beyond the linked specs -> never suggest close.
    if (parent.rolloutUnfinished) continue;
    const parentRefs = [parent.id, parent.fileId].filter(Boolean);
    const specIds = new Set(asList(parent.fm?.links?.spec));
    for (const d of docs) {
      if (docType(d) !== 'spec' || !d.id) continue;
      if (linksBackTo(d.fm, parentRefs)) specIds.add(d.id);
    }
    if (specIds.size === 0) continue;
    const resolved = [...specIds].map(sid => byId.get(sid));
    // Every resolved id must be an actual spec that is done. A forward
    // links.spec that names a non-spec (e.g. a done CHANGE) or an unresolvable
    // id does not count as "all linked specs done" (guards a misfiled link).
    if (resolved.some(r => !r || docType(r) !== 'spec' || r.status !== 'done')) continue;
    out.push({
      id: parent.fileId || parent.id,
      rel: parent.rel,
      type: docType(parent),
      status: parent.status,
      specs: [...specIds].sort(),
      suggestedStep: `advance ${parent.fileId || parent.id} to done/accepted; record the implementing commit`,
    });
  }
  return out.sort((a, b) => a.id.localeCompare(b.id));
}

// Rollout progress rollup: for every non-terminal rfc/prd parent that has child
// docs, count how many children are `done`. Where closeoutCandidatesFor flags ONLY
// parents whose specs are ALL done (and counts specs), this reports the raw
// done/total over EVERY linked child doc (any type), so an operator can see PARTIAL
// progress on an in-flight umbrella — the parent's `status` is a coarse lifecycle
// enum (draft→implementing→done) that never shows how far along it is. Children =
// forward asList(links.spec) UNION reverse links (a scanned doc whose links.rfc /
// links.requirement names the parent). READ-ONLY post-scan pass over the same
// docs[] — no git/EVENTS read, so it runs identically in --quick. Informational —
// NOT part of hardFail/needsTriage. Returns
// [{ id, rel, type, status, done, total }] sorted by id; parents with 0 children
// are omitted (nothing to roll up).
export function parentProgressFor(docs) {
  // Index by BOTH the slug id AND the numbered display id (fileId): a child links
  // its parent by the DISPLAY id (e.g. `links.rfc: RFC-0012`) while the parent's
  // own `id` is the slug, so matching on the slug alone resolves nothing.
  // Slug id last-writer-wins (SPEC-0057); display id only aliases a free key.
  const byId = new Map();
  for (const d of docs) { if (d.id) byId.set(d.id, d); }
  for (const d of docs) { if (d.fileId && !byId.has(d.fileId)) byId.set(d.fileId, d); }
  const docType = (d) => String(d.fm?.type ?? '').toLowerCase();
  const out = [];
  for (const parent of docs) {
    if (!CLOSEOUT_PARENT_TYPES.has(docType(parent))) continue;
    if (!ROLLUP_PARENT_STATUSES.has(parent.status)) continue;
    const parentRefs = [parent.id, parent.fileId].filter(Boolean);
    const children = new Set();   // doc objects, deduped by identity
    const unresolved = new Set();
    // Forward: the parent's own links.spec (each id resolved slug-or-display).
    for (const sid of asList(parent.fm?.links?.spec)) {
      const d = byId.get(sid);
      if (d && d !== parent) children.add(d);
      else unresolved.add(sid);
    }
    // Reverse: any scanned doc whose links.rfc / links.requirement names the parent
    // (by slug OR display id).
    for (const d of docs) {
      if (d === parent) continue;
      if (linksBackTo(d.fm, parentRefs)) children.add(d);
    }
    if (children.size === 0) continue;
    const arr = [...children];
    const done = arr.filter((c) => c.status === 'done').length;
    // Report the display id (RFC-0012) when present — what an operator recognizes.
    out.push({
      id: parent.fileId || parent.id, rel: parent.rel, type: docType(parent),
      status: parent.status, done, total: arr.length, unresolved: unresolved.size, nextPhase: parent.nextRolloutPhase,
    });
  }
  return out.sort((a, b) => a.id.localeCompare(b.id));
}

// Whole-document review dates are advisory and independent of per-AC reviews.
export function lifecycleReviewsFor(docs, parentProgress, today) {
  const deferred = docs.filter(doc => doc.status === 'deferred').map(doc => {
    const raw = doc.fm?.review_by;
    const iso = typeof raw === 'string' ? raw.trim() : null;
    const hasDate = raw != null && iso !== '';
    const date = parseISODate(iso);
    const reviewBy = date instanceof Date && date.toISOString().slice(0, 10) === iso ? iso : null;
    const kind = reviewBy ? (date < today ? 'overdue' : 'scheduled') : (hasDate ? 'invalid' : 'missing');
    const reason = reviewBy ? 'Deferred work' : `${hasDate ? 'Invalid' : 'Missing'} whole-document review date`;
    const action = reviewBy ? 'Review the deferral and record a disposition' : 'Set review_by to a valid UTC date (YYYY-MM-DD)';
    return { id: doc.fileId || doc.id, rel: doc.rel, kind, reviewBy, reason, action };
  });
  const rollout = parentProgress.flatMap(parent => {
    const draftWithDelivery = parent.status === 'draft' && parent.done > 0;
    const finishedLinkedWork = parent.done === parent.total && parent.unresolved === 0;
    if (!draftWithDelivery && !(parent.nextPhase && finishedLinkedWork)) return [];
    const phase = parent.nextPhase?.phase ? `Phase ${parent.nextPhase.phase} (${parent.nextPhase.status})` : 'Review the roadmap';
    return [{
      id: parent.id, rel: parent.rel, reviewBy: null,
      kind: draftWithDelivery ? 'draft-with-delivery' : 'unfinished-rollout',
      reason: `${parent.done}/${parent.total} resolved linked documents done; ${draftWithDelivery ? 'parent is draft' : 'roadmap remains open'}`,
      action: `${phase}. Reconcile against delivery evidence`,
    }];
  });
  return [...deferred, ...rollout].sort((a, b) => a.rel.localeCompare(b.rel));
}

// SPEC-0057 / ISSUE-0014 — detect >=2 scanned docs sharing one EFFECTIVE
// frontmatter id (`fm.id ?? primary`, the SAME key `byId` and every id-keyed
// check use). Mirrors closeoutCandidatesFor: a READ-ONLY post-scan pass over
// the same docs[] (no git, no EVENTS) — runs identically in --quick. Does NOT
// change how `id` is computed and does NOT change byId's last-writer-wins
// semantics (detection-only; byId hardening is a separate, out-of-scope
// follow-up). Each scanned doc contributes exactly one docs[] record (one
// file = one record), so a single doc's slug id vs its own numbered fileId
// can never self-collide — a duplicate requires >=2 distinct docs[] entries.
//
// spec-product-docs-capability-model — a DOC_FAMILIES doc (canonical
// `domain`, product `capability`) lives on a SEPARATE identity axis from the
// ride-ref id space every other doc type shares (the architecture's own
// "axes stay SEPARATE" constraint); a capability slug coinciding with its
// originating change/issue doc's ref id (the common 1:1 migration case) is
// BY DESIGN, not an identity collision. Bucket the id space per family (a
// bare id bucket for every non-family doc) so a cross-axis coincidence is
// never flagged, while two docs of the SAME family — or two non-family docs
// — sharing one id is still a genuine collision.
export function duplicateDocIdsFor(docs) {
  const byId = new Map();
  for (const d of docs) {
    if (!d.id) continue;
    const fam = slugFamilyForPath(d.rel);
    const key = `${fam ? fam.type : ''}\u0000${d.id}`;
    if (!byId.has(key)) byId.set(key, []);
    byId.get(key).push(d.rel);
  }
  const out = [];
  for (const [key, paths] of byId) {
    if (paths.length > 1) out.push({ id: key.slice(key.indexOf('\u0000') + 1), paths: [...paths].sort() });
  }
  return out.sort((a, b) => a.id.localeCompare(b.id));
}

// SPEC-0011 G1 — offline structural close-time gate for ONE doc. Resolves docId
// against the scanned docs (frontmatter id or filename id) and returns
// { found, ok, reasons }. FAILS (ok:false) when the doc has no canonical AC
// Status gate table, any AC row is non-terminal, any done row lacks Evidence, or
// any Review-By token is schema-invalid. Purely on-disk (no git/event probing),
// so it is deterministic and testable. Reuses the shared parsers — no fork.
// Shared structural gate over already-read doc CONTENT (no filesystem/id
// resolution). Reused by both gateDoc (resolve-by-id, worktree file) and gateFile
// (an explicit file path — e.g. a materialized STAGED blob) so the two entry points
// apply byte-identical gate logic to whatever content they were handed.
// issue-gate-via-spec D1 (amended after review round 3) — does the doc
// declare an AC row of its OWN? True when any `| Spec-AC-NN` table row sits
// under a `## Acceptance Criteria` heading or a `## Acceptance Criteria
// Status` heading (with any suffix, as parseAcTable reads it), whatever that
// table's header columns are and whether or not the parsers accept its shape
// (an unparseable or near-miss own table is still the doc's own). The section
// runs to the next `## ` heading, as in the parsers. Fenced code blocks are
// skipped, and only those headings count, so an example table elsewhere in
// the body does not.
function declaresOwnAcRows(content) {
  let inSection = false;
  let inFence = false;
  for (const line of String(content ?? '').split(/\r?\n/)) {
    if (/^\s*(```|~~~)/.test(line)) { inFence = !inFence; continue; }
    if (inFence) continue;
    if (/^##\s/.test(line)) { inSection = /^##\s+Acceptance Criteria(?:\s*$|\s+Status\b)/i.test(line); continue; }
    if (inSection && /^\s*\|\s*Spec-AC-\d+\b/.test(line)) return true;
  }
  return false;
}

function gateContent(content, extraMethods) {
  const ac = parseAcTable(content);
  const reasons = [];
  // issue-gate-via-spec D1 — the missing-table reason, when this doc carries
  // no AC table of its own (null otherwise). gateDoc/gateFile read it to send
  // a non-spec doc to its linked spec(s) instead. A table that DECLARES
  // Spec-AC rows the parser could not read (a raw or escaped pipe, a cell
  // count off) is still the doc's own table: it keeps the missing-table
  // failure and never delegates (D1 as amended after review round 2).
  let missingTable = null;
  // RFC-0009 / spec-scale-adaptive-ceremony — ceremony-level close checks.
  // The enum lives in SPEC frontmatter (a governed docs surface), so its
  // validation belongs HERE, not in check-state (which validates only
  // docs/ai/STATE.yaml structure — STATE never stores the level). An ABSENT
  // field is legacy implicit L2 and is never flagged (zero migration); a YAML
  // `null` counts as absent. Enforcement rides the existing `close_gate` dial
  // (report-only by default) — the dispatch fail-closes independently, so an
  // invalid value can only be reported here, never prune a gate there.
  const fm = parseFrontmatter(content);
  const clRaw = fm ? fm.ceremony_level : undefined;
  if (clRaw !== undefined && clRaw !== null) {
    if (!['0', '1', '2', '3'].includes(String(clRaw))) {
      reasons.push(`schema-invalid ceremony_level "${clRaw}" (allowed: 0 | 1 | 2 | 3)`);
    } else if (isLeanCeremonyLevel(clRaw)
      && !CEREMONY_JUSTIFICATION_RE.test(content)) {
      reasons.push(`ceremony_level ${clRaw} requires a "Ceremony justification: ..." body line (RFC-0009 level-inflation guard)`);
    }
  }
  // Canonical vs lean structural check (spec-l1-close-gate D1/D2). `canonical`
  // = true runs the exact legacy row checks (Review-By always schema-checked,
  // done rows always need Evidence) so every non-lean-eligible doc keeps
  // byte-identical gate reasons. Lean rows check the optional columns only
  // when the table actually carries them.
  const checkRows = (rows, canonical) => {
    for (const row of rows) {
      const specAc = row['Spec-AC'];
      const base = normalizeAcStatus(row['Status'] ?? '').status;
      if (!TERMINAL_AC.has(base)) {
        reasons.push(`${specAc} is non-terminal (status "${row['Status'] ?? ''}")`);
      }
      if (base === 'done' && (canonical || row['Evidence'] !== undefined) && !rowHasEvidence(row)) {
        reasons.push(`${specAc} is done but Evidence is empty`);
      }
      if (canonical || row['Review-By'] !== undefined) {
        const rb = parseReviewBy(row['Review-By'], extraMethods);
        if (rb.kind === 'invalid') {
          reasons.push(`${specAc} has schema-invalid Review-By "${rb.raw}"`);
        }
      }
    }
  };
  // gate-ac-row-escaped-pipe-blind D3 — before trusting `ac.rows` as the
  // complete canonical table, reconcile it against `ac.declaredIds`: a
  // declared row the parser silently dropped (cell count breaks on a literal
  // or escaped pipe) must fail the gate by name, not evaluate as absent.
  const reconcileCanonical = () => {
    for (const id of unparseableAcIds(ac)) {
      reasons.push(`${id} is declared in the AC Status table but its row did not parse (its cell count does not match the header — check for a raw or escaped "|" in a cell, or a missing cell)`);
    }
  };
  if (!isLeanCeremonyLevel(clRaw)) {
    // Legacy path — absent/null/garbage/2/3: unchanged behavior.
    if (!ac.hasGate || ac.rows.length === 0) {
      if (!declaresOwnAcRows(content)) missingTable = 'missing AC Status table';
      reasons.push('missing AC Status table');
    } else {
      reconcileCanonical();
      checkRows(ac.rows, true);
    }
  } else if (ac.hasGate && ac.rows.length > 0) {
    // A lean-eligible doc that volunteers the full canonical table gets the
    // full canonical checks — this is the SAME gap SPEC-0036 review F3
    // flagged and explicitly left open.
    reconcileCanonical();
    checkRows(ac.rows, true);
  } else {
    const lean = parseLeanAcTable(content);
    if (!lean.hasLean || lean.rows.length === 0) {
      const leanMissing = `missing AC table (ceremony_level ${clRaw} lean shape: a "## Acceptance Criteria" table with Spec-AC + Status columns)`;
      if (!declaresOwnAcRows(content)) missingTable = leanMissing;
      reasons.push(leanMissing);
    } else {
      for (const id of unparseableAcIds(lean)) {
        reasons.push(`${id} is declared in the AC table but its row did not parse (its cell count does not match the header — check for a raw or escaped "|" in a cell, or a missing cell)`);
      }
      checkRows(lean.rows, false);
    }
  }
  return { ok: reasons.length === 0, reasons, missingTable };
}

// CHANGE-0012 D2 — two-pass resolution over the scanned docs (DRAFT basenames
// included per D3): (1) exact frontmatter `id` match (the durable PK per
// SPEC-0015 D2 — covers slug DRAFTs and legacy docs whose frontmatter carries
// `id: TYPE-000N`); (2) only when pass 1 finds nothing, filename-derived
// display-id match. MORE THAN ONE match within a pass is an ERROR (found:false
// => exit 2) listing every candidate path — the old per-file first-match loop
// silently gated whichever file sorted first, i.e. the WRONG doc on an id
// collision.
//
// Shared by every by-id predicate mode. Extracted from gateDoc
// (spec-ac-table-premature-flip-recurs D2, SEAM S2) so `--gate` and
// `--ac-flip-check` cannot resolve the same id to different docs: the close
// path reaches BOTH, and a resolution change made for one of them silently
// moving the other is precisely the class of drift this scope exists to stop.
// Returns { found, entry, config } or { found:false, reasons } with gateDoc's
// original, byte-identical reason strings.
//
// The scan and the two-pass match are split out (scanGateEntries, matchDocId)
// so the close gate's linked-spec lookup resolves a `links.spec` id with the
// very same two passes (issue-gate-via-spec D2) — one resolver, not two.
//
// hook-gate-staged-content D1: `{ staged: true }` builds the same entries from
// the commit being made (readStagedDocSet) instead of the working tree.
function scanGateEntries(root, { staged = false } = {}) {
  const config = staged ? loadStagedConfig(root) : loadConfig(root);
  const scanExclude = config?.scan_exclude ?? [];
  const vanished = [];
  const files = staged
    ? readStagedDocSet(root, scanExclude)
    : scanAuditDocs(root, { scanExclude })
      .map(f => ({ ...f, content: readScannedDoc(root, f.rel, vanished) }))
      .filter(f => f.content !== null);
  for (const rel of vanished) process.stderr.write(vanishedNoteLine(rel) + '\n');
  const categoryPrefixes = config?.category_prefixes ?? DEFAULT_CATEGORY_PREFIXES;
  const entries = files.map(f => {
    const fm = parseFrontmatter(f.content);
    const ids = extractDocIds(path.basename(f.rel), categoryPrefixes) ?? { primary: f.fileId };
    return { rel: f.rel, content: f.content, fm, fmId: fm?.id ?? null, fileIds: [ids.primary, f.fileId] };
  });
  return { config, entries };
}

// hook-gate-staged-content D1 — the governed doc set as the commit being made
// records it: every path under docs/ in the index or in HEAD, admitted by the
// scan's own rule (admitScanFile), each read from its stage-0 index blob, else
// from HEAD's committed blob. A path only in the working tree is not part of
// the commit and is not read. spec-precommit-residual-defects D1: neither is a
// path the commit deletes (git rm, git rm --cached), so a linked spec removed
// in the commit is not found and cannot pass the gate on HEAD's copy. Throws
// when root is not inside a git work tree. Returns [{ rel, fileId, content }]
// sorted by rel.
function readStagedDocSet(root, scanExclude) {
  const git = (args) => execFileSync('git', ['-C', root, ...args], {
    stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 1 << 30,
  });
  const prefix = git(['rev-parse', '--show-prefix']).toString('utf8').trim();
  const zList = (buf) => buf.toString('utf8').split('\0').filter(Boolean);
  const inIndex = new Set(zList(git(['ls-files', '-z', '--', SCAN_ROOT])));
  let inHead = [];
  try {
    inHead = zList(git(['ls-tree', '-r', '-z', '--name-only', 'HEAD', '--', SCAN_ROOT]));
  } catch {
    inHead = [];   // no commit yet: HEAD contributes nothing
  }
  const deleted = new Set(zList(git(['diff', '--cached', '--relative', '--name-only', '-z', '--no-renames', '--diff-filter=D', '--', SCAN_ROOT])));
  const admitted = [];
  const isSibling = siblingTest(root);
  for (const rel of new Set([...inIndex, ...inHead])) {
    if (deleted.has(rel)) continue;
    if (isSibling(rel)) continue;
    const parts = rel.split('/');
    if (parts.length > 2 && EXCLUDE_DIRS.has(parts[1])) continue;
    if (scanExcluded(rel, scanExclude)) continue;
    const doc = admitScanFile(rel, parts[parts.length - 1]);
    if (doc) admitted.push(doc);
  }
  const refs = admitted.map((d) => {
    const rel = prefix + d.rel;   // revision paths are relative to the top level
    return inIndex.has(d.rel) ? ':0:' + rel : 'HEAD:' + rel;
  });
  const blobs = readBlobs(root, refs);
  const read = [];
  admitted.forEach((d, i) => {
    if (blobs[i] == null) return;
    read.push({ ...d, content: blobs[i], fromHead: !inIndex.has(d.rel), fmId: parseFrontmatter(blobs[i])?.id ?? null });
  });
  // A doc the commit renames (a DRAFT numbered at close) is in the index under
  // its new path and in HEAD under its old one: the index copy carrying the
  // same frontmatter id is the doc, so the stale HEAD copy is not read.
  const indexIds = new Set(read.filter((d) => !d.fromHead && d.fmId).map((d) => d.fmId));
  return read
    .filter((d) => !(d.fromHead && indexIds.has(d.fmId)))
    .map(({ rel, fileId, content }) => ({ rel, fileId, content }))
    .sort((a, b) => a.rel.localeCompare(b.rel));
}

// hook-gate-staged-content D1 (Codex P1 on PR #569): in staged mode the
// gate's config (scan_exclude, review_by_methods) is the one the commit
// records: the staged docs-audit.yaml, else HEAD's, else none — never an
// unstaged working-tree edit. Throws when root is not inside a git work tree.
function loadStagedConfig(root) {
  const prefix = execFileSync('git', ['-C', root, 'rev-parse', '--show-prefix'], {
    stdio: ['ignore', 'pipe', 'pipe'],
  }).toString('utf8').trim();
  const [indexText, headText] = readBlobs(root, [':0:' + prefix + CONFIG_PATH, 'HEAD:' + prefix + CONFIG_PATH]);
  return loadConfig(root, { text: indexText ?? headText ?? null });
}

// Read blobs by revision name through ONE `git cat-file --batch` process; a
// name holding a newline cannot ride that line protocol and is read by its
// own `git show`. Returns the utf8 contents in order (null for a missing name).
function readBlobs(root, refs) {
  const contents = new Array(refs.length).fill(null);
  const batched = [];
  refs.forEach((r, i) => {
    if (!r.includes('\n')) { batched.push(i); return; }
    try {
      contents[i] = execFileSync('git', ['-C', root, 'show', r], { stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 1 << 30 }).toString('utf8');
    } catch {
      contents[i] = null;
    }
  });
  if (batched.length === 0) return contents;
  const buf = execFileSync('git', ['-C', root, 'cat-file', '--batch'], {
    input: batched.map(i => refs[i]).join('\n') + '\n',
    stdio: ['pipe', 'pipe', 'pipe'], maxBuffer: 1 << 30,
  });
  let pos = 0;
  for (const i of batched) {
    const eol = buf.indexOf(0x0a, pos);
    const header = buf.subarray(pos, eol).toString('utf8');
    pos = eol + 1;
    const m = header.match(/^[0-9a-f]+ (\S+) (\d+)$/);
    if (!m) continue;   // "<name> missing" (or ambiguous): no content
    const size = Number(m[2]);
    if (m[1] === 'blob') contents[i] = buf.subarray(pos, pos + size).toString('utf8');
    pos += size + 1;
  }
  return contents;
}

function matchDocId(entries, docId) {
  let pass = 'frontmatter-id';
  let matches = entries.filter(e => e.fmId === docId);
  if (matches.length === 0) {
    pass = 'display-id';
    matches = entries.filter(e => e.fileIds.includes(docId));
  }
  return { pass, matches };
}

function resolveDocById(root, docId) {
  const { config, entries } = scanGateEntries(root);
  const { pass, matches } = matchDocId(entries, docId);
  if (matches.length === 0) {
    return { found: false, reasons: [`no scanned doc resolves to id "${docId}"`] };
  }
  if (matches.length > 1) {
    return {
      found: false,
      reasons: [
        `ambiguous id "${docId}": ${matches.length} scanned docs match in the ${pass} pass — fail-closed, no doc gated`,
        ...matches.map(m => `candidate: ${m.rel}`),
      ],
    };
  }
  return { found: true, entry: matches[0], config, entries };
}

const docTypeOf = (fm) => String(fm?.type ?? '').toLowerCase();

// issue-gate-via-spec D1 (PR #564 Codex P2) — may this doc gate through its
// linked specs? Only a doc whose frontmatter type is a KNOWN non-spec type
// and whose file is not a SPEC- display id. A spec with a missing or
// misspelled type, and any doc whose type is missing or unknown, fail closed
// on their own (missing) table instead of delegating.
function gatesThroughLinkedSpecs(fm, rel) {
  const type = docTypeOf(fm);
  if (type === 'spec') return false;
  if (!DOC_TYPE_ENUM.has(type)) return false;
  return !/^SPEC-/.test(path.basename(String(rel ?? '')));
}

// issue-gate-via-spec D2/D3 — gate a non-spec doc that carries no AC table of
// its own through the spec(s) linked to it: forward `links.spec` ids (each
// resolved by matchDocId; one that resolves to no doc, to several, or to a
// non-spec is a reason of its own) UNION every scanned spec that linksBackTo
// the doc by slug or display id. Every linked spec is gated with the
// unchanged spec gate and its reasons are prefixed with its display id. The
// doc's own reasons other than the missing table (e.g. an invalid
// ceremony_level) still count. No linked spec at all keeps the missing-table
// failure and names what would link one.
// D5: a doc whose own `## Rollout Status` still declares an unfinished phase
// (an umbrella RFC/PRD with not-yet-spec'd phases) keeps a reason of its own —
// "every linked spec passes" is the same false close signal
// closeoutCandidatesFor already refuses for that parent.
// parent: { fm, fmId, fileIds, content }; own: gateContent(parent content).
// Returns { ok, reasons, via: [{ id, rel, ok }] }.
function gateViaLinkedSpecs(entries, parent, own, extraMethods) {
  const parentRefs = [...new Set([parent.fmId, ...parent.fileIds].filter(Boolean))];
  const kept = own.reasons.filter((r) => r !== own.missingTable);
  if (hasUnfinishedRolloutPhases(parent.content)) {
    kept.push('Rollout Status declares an unfinished phase: linked specs cannot close a doc whose own roadmap still lists open work');
  }
  const linkProblems = [];
  const linked = new Map();   // rel -> entry: a spec linked both ways is gated once
  for (const sid of asList(parent.fm?.links?.spec)) {
    // D2 (amended): a links.spec written as the spec's repo path names that
    // doc directly; anything else goes through the two-pass id resolver.
    const byPath = entries.filter((e) => e.rel === String(sid).replace(/^\.\//, ''));
    const { matches } = byPath.length ? { matches: byPath } : matchDocId(entries, String(sid));
    if (matches.length !== 1) {
      linkProblems.push(`links.spec "${sid}" resolves to ${matches.length} scanned docs, not exactly one`);
    } else if (docTypeOf(matches[0].fm) !== 'spec') {
      linkProblems.push(`links.spec "${sid}" names ${matches[0].rel}, which is not a spec`);
    } else {
      linked.set(matches[0].rel, matches[0]);
    }
  }
  for (const e of entries) {
    if (docTypeOf(e.fm) === 'spec' && linksBackTo(e.fm, parentRefs)) linked.set(e.rel, e);
  }
  if (linked.size === 0) {
    const names = parentRefs.length ? parentRefs.map((r) => `"${r}"`).join(' or ') : 'this doc (it has no frontmatter id)';
    return {
      ok: false,
      via: [],
      reasons: [
        ...own.reasons,
        ...linkProblems,
        `no linked spec: this doc has no AC table of its own and no spec is linked to it — add the table here, set links.spec on this doc, or set links.requirement (or links.rfc) to ${names} on the spec that carries its acceptance table`,
      ],
    };
  }
  const via = [];
  const specReasons = [];
  for (const spec of [...linked.values()].sort((a, b) => a.rel.localeCompare(b.rel))) {
    const sid = spec.fileIds.find(Boolean) ?? spec.fmId ?? spec.rel;
    const sres = gateContent(spec.content, extraMethods);
    via.push({ id: sid, rel: spec.rel, ok: sres.ok });
    for (const r of sres.reasons) specReasons.push(`${sid}: ${r}`);
  }
  const reasons = [...kept, ...linkProblems, ...specReasons];
  return { ok: reasons.length === 0, reasons, via };
}

export function gateDoc(root, docId) {
  const res = resolveDocById(root, docId);
  if (!res.found) return { found: false, ok: false, reasons: res.reasons };
  const extraMethods = res.config?.review_by_methods ?? [];
  const own = gateContent(res.entry.content, extraMethods);
  if (own.missingTable && gatesThroughLinkedSpecs(res.entry.fm, res.entry.rel)) {
    return { found: true, ...gateViaLinkedSpecs(res.entries, res.entry, own, extraMethods) };
  }
  return { found: true, ok: own.ok, reasons: own.reasons };
}

// spec-ac-table-premature-flip-recurs D2/D3 — the PRE-HANDOFF guard: does this
// still-open doc's AC Status table already claim DELIVERY? Returns
// { found, ok, rel, status, rows, reasons }.
//
// What it refuses is narrower than it looks, and deliberately so: NOT "a
// terminal AC table on an open doc" (SPEC-0040 D2(c) v2 tolerates that when
// the Evidence cites only a docs/ai/tdd/ proof path, `--check --strict` calls
// it CLEAN, and `--gate` — which the same PRE-HANDOFF step requires to exit 0
// — DEMANDS every row terminal, so a stricter guard would deadlock against
// its own caller). What it refuses is a terminal table whose Evidence claims
// delivery while the frontmatter still says the work is open.
//
// The discrimination is structural, not heuristic: the table is not read at
// all unless the frontmatter status is open, which is what excludes the close
// ceremony's `status: done` end state before any content is inspected. The
// `umbrella: true` suppression mirrors runAudit's own frontmatter-only carve
// for a deliberately-open multi-phase parent.
export function acFlipCheckDoc(root, docId) {
  const res = resolveDocById(root, docId);
  if (!res.found) return { found: false, ok: false, rel: null, status: null, rows: [], reasons: res.reasons };
  const { rel, content } = res.entry;
  const fm = parseFrontmatter(content);
  const status = String(fm?.status ?? '').toLowerCase();
  const clean = { found: true, ok: true, rel, status, rows: [], reasons: [] };
  if (!FALSE_OPEN_STATUSES.has(status)) return clean;
  if (String(fm?.umbrella ?? '').toLowerCase() === 'true') return clean;
  // Spec-AC-13: pass `content` so a LEAN ceremony 0/1 table (no `## Acceptance
  // Criteria Status` heading, so parseAcTable never sets hasGate) still gets
  // seen by the fallback inside acTableDeliverySignal — the PRE-HANDOFF guard
  // this predicate backs is exactly where a lean premature flip must be caught.
  const signal = acTableDeliverySignal(root, parseAcTable(content), content);
  if (!signal.fires) return clean;
  const rows = signal.deliveryRows.map(r => {
    const cell = String(r['Evidence'] ?? '');
    return {
      id: String(r['Spec-AC'] ?? '(unnamed row)'),
      token: deliveryCitationToken(root, cell),
      cell,
    };
  });
  return { found: true, ok: false, rel, status, rows, reasons: [] };
}

// SPEC-0011 G5 — gate the content of an EXPLICIT file path (not resolved by id).
// The G5 pre-commit hook materializes the STAGED blob (`git show :<path>`) into a
// temp file and gates THAT, so a staged-but-unreconciled `status: done` cannot pass
// merely because the worktree has unstaged Evidence. Config (review_by_methods) is
// still loaded from `root` so a project's configured methods are honored.
export function gateFile(root, filePath, { staged = false } = {}) {
  let config;
  try {
    config = staged ? loadStagedConfig(root) : loadConfig(root);
  } catch (err) {
    const why = String(err?.stderr ?? err?.message ?? err).trim().split('\n')[0];
    return { found: false, ok: false, reasons: [`staged mode could not read the index: ${why}`] };
  }
  const extraMethods = config?.review_by_methods ?? [];
  const abs = path.isAbsolute(filePath) ? filePath : path.join(root, filePath);
  if (!fs.existsSync(abs)) return { found: false, ok: false, reasons: [`file not found: "${filePath}"`] };
  const content = fs.readFileSync(abs, 'utf8');
  const own = gateContent(content, extraMethods);
  const fm = parseFrontmatter(content);
  if (own.missingTable && gatesThroughLinkedSpecs(fm, filePath)) {
    // issue-gate-via-spec D4 — the file may be a temporary copy (the hook's
    // staged blob), so its identity is its frontmatter id, plus the display
    // id of the ONE scanned doc carrying that same id (a spec may link back by
    // either). Linked specs are read from the working tree, or with
    // `staged` (hook-gate-staged-content D1) from the index, HEAD as the
    // fallback, so the verdict is the one of the content being committed.
    let entries;
    if (!staged) {
      ({ entries } = scanGateEntries(root));
    } else {
      try {
        ({ entries } = scanGateEntries(root, { staged }));
      } catch (err) {
        const why = String(err?.stderr ?? err?.message ?? err).trim().split('\n')[0];
        return { found: false, ok: false, reasons: [`staged mode could not read the index: ${why}`] };
      }
    }
    const fmId = fm?.id ?? null;
    const self = fmId ? entries.filter((e) => e.fmId === fmId) : [];
    const parent = { fm, fmId, fileIds: self.length === 1 ? self[0].fileIds : [], content };
    if (self.length === 1 && !gatesThroughLinkedSpecs(fm, self[0].rel)) {
      return { found: true, ok: own.ok, reasons: own.reasons };
    }
    return { found: true, ...gateViaLinkedSpecs(entries, parent, own, extraMethods) };
  }
  return { found: true, ok: own.ok, reasons: own.reasons };
}

// SPEC-0013 H1 — lint the content of an EXPLICIT file path (not resolved by id),
// mirroring gateFile (SPEC-0011 G5). The pre-commit hook materializes the STAGED
// blob (`git show :<path>`, LEARNED 2026-07-03) into a temp file and lints THAT,
// so a staged-but-dirty body cannot pass merely because the worktree copy was
// fixed after staging. Returns { found, findings }.
export function lintFile(root, filePath) {
  const abs = path.isAbsolute(filePath) ? filePath : path.join(root, filePath);
  if (!fs.existsSync(abs)) return { found: false, findings: [] };
  let content;
  try {
    content = fs.readFileSync(abs, 'utf8');
  } catch {
    return { found: false, findings: [] };
  }
  return { found: true, findings: lintBody(content) };
}

export function suggestedStep(doc) {
  if (doc.cls === 'orphan') return `add frontmatter per .aai/templates (type ${doc.rel.split('/')[1] ?? 'doc'})`;
  switch (doc.verdict) {
    case 'probable-false-done': return 'reconcile AC table / evidence, then re-confirm done status';
    case 'probable-false-open': return 'confirm delivery, then run close ceremony (status flip + links.pr/commits + doc_lifecycle/work_item_closed events)';
    case 'probable-partial': return 'add the Acceptance Criteria Status table, then re-validate';
    case 'probable-stale-open': return 'confirm whether work shipped elsewhere; close or revive';
    default: return doc.cls === 'obsolete' ? 're-decide overdue deferral' : '—';
  }
}

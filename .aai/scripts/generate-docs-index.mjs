#!/usr/bin/env node
// Generate docs/INDEX.md from frontmatter and Acceptance Criteria Status tables
// across docs/{issues,rfc,specs,requirements,releases}/**/*.md.
//
// RFC-0001 layer 4. Idempotent. Tolerant to legacy docs (no frontmatter,
// no Spec-AC table) — they appear in the Legacy section.
//
// Failure MODE: degrade-and-report by DEFAULT. Schema violations (unknown
// status enum, malformed Review-By/dates) never abort the run — the offending
// docs are skipped, listed in the "Skipped (schema violations)" section of the
// index, mirrored to a companion docs/INDEX.violations.md, and printed as
// warnings. A best-effort docs/INDEX.md is ALWAYS written. Pass --strict (or
// the `lint-docs` subcommand) to flip back to fatal-abort (exit 1 on any
// violation) for CI / pre-commit enforcement. The schema RULES are unchanged;
// only the failure mode differs between default and strict.
//
// Output order (non-strict): a doc dropped by a whole-doc schema violation is
// reported as the LAST stderr block (DROPPED header, one line per doc, one Fix
// line), so a long run of standing warnings cannot bury it. The standing
// zero-placement coverage gaps print one summary line; --verbose lists each doc.
// --verbose never changes docs/INDEX.md, docs/INDEX.violations.md or any exit code.
//
// Marker discipline: refuses to overwrite an existing INDEX.md whose
// first non-empty line is not the auto-generated marker.

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import {
  DOC_STATUS_ENUM, walkTracked, DOC_FAMILIES, slugFamilyForPath,
  parseFrontmatter, parseAcTable, parseReviewBy, extractReferences, extractDocPathReferences, toPosix,
  isGitWorkTree, normalizeAcStatus, detectNearMissAcTable, TERMINAL_DOC_STATUS,
} from './lib/docs-model.mjs';
import {
  runAudit, suggestedStep, loadConfig, firstCommitDate, lifecycleReviewsFor,
  nextUnfinishedRolloutPhase, parentProgressFor,
} from './lib/docs-audit-core.mjs';
import { siblingTest } from './lib/product-translations.mjs';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { readDocHistory, docAge, prNumbers } from './lib/doc-age.mjs';

import { INDEX_MARKER, INDEX_GROUP_STATUSES } from './lib/index-placement.mjs';

const ROOT = process.cwd();
const ARGV = process.argv.slice(2);
// --strict / lint-docs: fatal-abort on any non-legacy schema violation (CI / pre-commit gate).
// Default (no flag): degrade-and-report — always write a best-effort index.
// --continue-on-error: retained as a no-op alias (degrade-and-report is now the default).
const strict = ARGV.includes('--strict') || ARGV.includes('lint-docs');
// --verbose: list every standing coverage-gap doc on stderr (default: one summary line).
const verbose = ARGV.includes('--verbose');
// RFC-0003 / SPEC-0002 + spec-product-docs-capability-model D1 (SEAM-1,
// Spec-AC-02): index every DOC_FAMILIES directory (canonical, product, ...)
// alongside the intake dirs, derived from the SAME shared registry
// docs-audit-core.mjs's scan-admit predicate consumes — no duplicated family
// list to drift. docs/_archive is deliberately NOT scanned here — archived
// originals are preserved-not-active and must not surface in the
// Active/Drafts sections.
const FAMILY_DIR_NAMES = DOC_FAMILIES.map((f) => f.dir.replace(/^docs\//, '').replace(/\/$/, ''));
const SCAN_DIRS = [
  'docs/issues', 'docs/rfc', 'docs/specs', 'docs/requirements', 'docs/releases',
  ...DOC_FAMILIES.map((f) => f.dir.replace(/\/$/, '')),
];
const OUT_PATH = path.join(ROOT, 'docs/INDEX.md');
const VIOLATIONS_PATH = path.join(ROOT, 'docs/INDEX.violations.md');
// SPEC-0010 Group A (ISSUE-0003) — the git-history-dependent audit sections
// (Orphans + Drift report) are relocated here, OUT of the committed docs/INDEX.md,
// into a git-ignored, marker-guarded companion (see .gitignore; never staged by
// the AAI:INDEX-AUTOGEN pre-commit hook), so the committed index is a pure
// function of on-disk docs (idempotent).
const AUDIT_PATH = path.join(ROOT, 'docs/INDEX.audit.md');
const MARKER = INDEX_MARKER;
const VIOLATIONS_MARKER = '# Docs Index Violations — auto-generated, DO NOT EDIT';
const AUDIT_MARKER = '# Docs Index Audit — auto-generated, DO NOT EDIT';

const SOURCE_REF_ROOTS = ['.aai/scripts', 'tests', 'services', 'apps', 'packages', 'convex', 'supabase'];
const SOURCE_REF_EXTENSIONS = new Set(['.mjs', '.js', '.cjs', '.ts', '.tsx', '.jsx', '.sh', '.ps1', '.py']);
const SOURCE_REF_EXCLUDED_SEGMENTS = new Set(['node_modules', '_archive', 'archive', 'dist', 'coverage', '.git']);
// This command owns these paths. INDEX.md and INDEX.audit.md are stubbed
// before the walk; INDEX.violations.md is removed when the tree is clean.
// A literal mention in the generator or a hook is not a missing document.
const SOURCE_REF_GENERATOR_PATHS = new Set([
  'docs/INDEX.md',
  'docs/INDEX.audit.md',
  'docs/INDEX.violations.md',
]);
// Same token shape as scan_stale_draft_refs in test-aai-doc-numbering.sh.
// A draft path whose numbered successor is already on disk was renamed, not
// lost. Writing the draft token into docs/INDEX.md fails that scan.
const RETIRED_DRAFT_REF_RE = /^docs\/(rfc|specs|issues|requirements|releases)\/([A-Z]+(?:-[A-Z]+)*)-DRAFT-([a-z0-9]+(?:-[a-z0-9]+)*)\.md$/;

function compareSourceRefRows(a, b) {
  if (a.source < b.source) return -1;
  if (a.source > b.source) return 1;
  if (a.ref < b.ref) return -1;
  if (a.ref > b.ref) return 1;
  return 0;
}

function hasNumberedDraftSuccessor(root, matchedPath) {
  const m = RETIRED_DRAFT_REF_RE.exec(matchedPath);
  if (!m) return false;
  const dir = m[1];
  const prefix = m[2];
  const slug = m[3];
  let names;
  try {
    names = fs.readdirSync(path.join(root, 'docs', dir));
  } catch (e) {
    if (e && e.code === 'ENOENT') return false;
    throw e;
  }
  const fileRe = new RegExp(`^${prefix}-\\d+-${slug}\\.md$`);
  return names.some((name) => fileRe.test(name));
}

function listSourceRefWorkingTree(root, sourceRefRoot) {
  const rels = [];
  const walkDir = (dir) => {
    const entries = fs.readdirSync(dir, { withFileTypes: true });
    for (const entry of entries) {
      if (SOURCE_REF_EXCLUDED_SEGMENTS.has(entry.name)) continue;
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walkDir(full);
      else if (entry.isFile()) rels.push(toPosix(path.relative(root, full)));
    }
  };
  walkDir(path.join(root, sourceRefRoot));
  return rels;
}

function collectSourceBrokenRefs(root) {
  const rows = [];
  const seenSourceRefs = new Set();
  for (const sourceRefRoot of SOURCE_REF_ROOTS) {
    const abs = path.join(root, sourceRefRoot);
    let st;
    try {
      st = fs.statSync(abs);
    } catch (e) {
      if (e && e.code === 'ENOENT') continue;
      throw e;
    }
    if (!st.isDirectory()) continue;

    let rels;
    if (!isGitWorkTree(root)) {
      console.error(`NOTE: ${root} is not a git work tree — ${sourceRefRoot} source-ref walk falls back to a working-tree walk (untracked files may be included).`);
      rels = listSourceRefWorkingTree(root, sourceRefRoot);
    } else {
      let listing;
      try {
        listing = execFileSync('git', ['-C', root, 'ls-files', '-z', '--', sourceRefRoot], { encoding: 'utf8' });
      } catch {
        console.error(`NOTE: "git ls-files -- ${sourceRefRoot}" failed under ${root} — ${sourceRefRoot} source-ref walk falls back to a working-tree walk (untracked files may be included).`);
        rels = listSourceRefWorkingTree(root, sourceRefRoot);
        listing = null;
      }
      if (listing != null) rels = listing.split('\0').filter(Boolean);
    }

    for (const rel of rels) {
      const posix = toPosix(rel).replace(/^\.\//, '');
      if (posix.split('/').some((seg) => SOURCE_REF_EXCLUDED_SEGMENTS.has(seg))) continue;
      if (!SOURCE_REF_EXTENSIONS.has(path.posix.extname(posix))) continue;
      const absSource = path.join(root, posix);
      let text;
      try {
        text = fs.readFileSync(absSource, 'utf8');
      } catch (e) {
        if (e && e.code === 'ENOENT') {
          console.error(`NOTE: ${posix} is tracked but absent on disk — source-ref walk skips it.`);
          continue;
        }
        throw e;
      }
      for (const matchedPath of extractDocPathReferences(text)) {
        if (SOURCE_REF_GENERATOR_PATHS.has(matchedPath)) continue;
        if (hasNumberedDraftSuccessor(root, matchedPath)) continue;
        try {
          fs.statSync(path.join(root, matchedPath));
          continue;
        } catch (e) {
          if (!e || e.code !== 'ENOENT') throw e;
        }
        const key = `${posix}\t${matchedPath}`;
        if (seenSourceRefs.has(key)) continue;
        seenSourceRefs.add(key);
        rows.push({ source: posix, ref: matchedPath });
      }
    }
  }
  rows.sort(compareSourceRefRows);
  return rows;
}

const today = new Date();
const todayUTC = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate()));

function checkMarker() {
  if (!fs.existsSync(OUT_PATH)) return true;
  const existing = fs.readFileSync(OUT_PATH, 'utf8');
  const firstLine = existing.split('\n').find(l => l.trim().length > 0) ?? '';
  return firstLine.trim() === MARKER;
}

function ymd(d) {
  return d.toISOString().slice(0, 10);
}

// Manage docs/INDEX.violations.md: write it when there are skipped violations,
// remove it when the repo is clean. Refuses to touch a pre-existing file whose
// first non-empty line is not our marker (don't clobber a user's file).
function writeViolationsReport(skipped, acStatusViolations = [], nearMissWarnings = [], missingStatus = []) {
  if (fs.existsSync(VIOLATIONS_PATH)) {
    const firstLine = fs.readFileSync(VIOLATIONS_PATH, 'utf8').split('\n').find(l => l.trim().length > 0) ?? '';
    if (firstLine.trim() !== VIOLATIONS_MARKER) {
      console.warn(`WARNING: ${path.relative(ROOT, VIOLATIONS_PATH)} exists without the auto-generated marker — leaving it untouched.`);
      return;
    }
  }
  if (skipped.length === 0 && acStatusViolations.length === 0 && nearMissWarnings.length === 0 && missingStatus.length === 0) {
    if (fs.existsSync(VIOLATIONS_PATH)) fs.rmSync(VIOLATIONS_PATH);
    return;
  }
  const out = [
    VIOLATIONS_MARKER,
    '',
  ];
  if (skipped.length > 0) {
    out.push(
      'These docs were SKIPPED (whole-doc) from docs/INDEX.md because their frontmatter',
      'or Acceptance-Criteria table violates the schema. The index is still produced',
      '(degrade-and-report); fix the docs below and re-run the generator. Run',
      '`node .aai/scripts/generate-docs-index.mjs --strict` to fail CI on these.',
      '',
      '## Skipped (whole-doc schema violations)',
      '',
      ...skipped.map(f => `- ${f}`),
      '',
    );
  }
  // SPEC-0010 Group C (ISSUE-0005) — row-level AC-status violations. The doc is
  // still INDEXED normally (not whole-doc-skipped); only the offending row is
  // flagged here. --strict promotes these to a fatal error (handled in main()).
  if (acStatusViolations.length > 0) {
    out.push(
      '## AC status violations (row-level)',
      '',
      'These rows carry a non-canonical AC status. The doc stays in the index; the',
      'row below is flagged. Fix the status (or use `<canonical> (<qualifier>)`).',
      '',
      ...acStatusViolations.map(v => `- ${v.rel}: unknown AC status "${v.raw}" for ${v.specAc}`),
      '',
    );
  }
  // SPEC-0011 G4 — near-miss AC tables. The doc stays in the index; the malformed
  // table is flagged here (mirroring docs-audit.mjs), so a table that only LOOKS
  // like an AC Status table is not silently mis-classified.
  if (nearMissWarnings.length > 0) {
    out.push(
      '## Near-miss AC tables (malformed — verdict may be inaccurate)',
      '',
      'These docs carry a table that LOOKS like an Acceptance Criteria Status table',
      'but is not the canonical shape (`## Acceptance Criteria Status` with exact',
      '`Review-By` / `Evidence` columns), so drift verdicts may be inaccurate.',
      '',
      ...nearMissWarnings.flatMap(n => n.warnings.map(w => `- ${n.rel}: ${w.detail}`)),
      '',
    );
  }
  // docs-index-missing-status-warning D3 — frontmatter without a status key.
  // The doc stays in the index as draft; it is listed here so the default is
  // not silent. Report-only: never a --strict failure.
  if (missingStatus.length > 0) {
    out.push(
      '## Missing frontmatter status (indexed as draft)',
      '',
      `These docs have frontmatter but no \`status\` key, so the index lists them as draft. Add a \`status:\` line with one of ${[...DOC_STATUS_ENUM].join(', ')}.`,
      '',
      ...missingStatus.map(rel => `- ${rel}`),
      '',
    );
  }
  fs.mkdirSync(path.dirname(VIOLATIONS_PATH), { recursive: true });
  fs.writeFileSync(VIOLATIONS_PATH, out.join('\n'));
}

// SPEC-0010 Group A (ISSUE-0003) — write the git-ignored companion carrying the
// relocated (git-history-dependent) Orphans + Drift sections. Marker-guarded like
// the violations report. Because it is git-ignored and never staged by the hook,
// it does not affect the committed index's idempotence.
function writeAuditCompanion(body) {
  if (fs.existsSync(AUDIT_PATH)) {
    const firstLine = fs.readFileSync(AUDIT_PATH, 'utf8').split('\n').find(l => l.trim().length > 0) ?? '';
    if (firstLine.trim() !== AUDIT_MARKER) {
      console.warn(`WARNING: ${path.relative(ROOT, AUDIT_PATH)} exists without the auto-generated marker — leaving it untouched.`);
      return;
    }
  }
  fs.mkdirSync(path.dirname(AUDIT_PATH), { recursive: true });
  fs.writeFileSync(AUDIT_PATH, body);
}

// The source-ref walk stats docs paths named by tracked sources, including
// this generator's own companions. INDEX.audit.md is always written below.
// If that write happens after the stat, a missing companion is a broken ref
// on run 1 and present on run 2, so two runs over an unmodified tree differ.
// A marker stub exists for the stat; the real body still replaces it later.
// A pre-existing file without the marker is left untouched, matching
// writeAuditCompanion.
function ensureAuditCompanionPath() {
  if (fs.existsSync(AUDIT_PATH)) return;
  fs.mkdirSync(path.dirname(AUDIT_PATH), { recursive: true });
  fs.writeFileSync(AUDIT_PATH, `${AUDIT_MARKER}\n`);
}

// docs/INDEX.md is this command's own output, written after the source-ref
// stat. Without a marker stub, run 1 counts the generator's own `docs/INDEX.md`
// mention as missing and run 2 finds the file it just wrote. The real body
// still replaces the stub. checkMarker() already refused a marker-less file.
function ensureIndexPath() {
  if (fs.existsSync(OUT_PATH)) return;
  fs.mkdirSync(path.dirname(OUT_PATH), { recursive: true });
  fs.writeFileSync(OUT_PATH, `${MARKER}\n`);
}

// spec-open-work-age D4: the `## Work age` section of docs/INDEX.audit.md.
function renderAgeSection(target, { history, open, realized }) {
  const v = (x) => (x == null ? 'unknown' : String(x));
  target.push('## Work age');
  target.push('');
  target.push(history.available
    ? `Reference: HEAD commit date ${history.headDate} (UTC). Dates come from git history: created = first commit adding the file; realized = the earlier of the commit setting status done and the merge of a PR in links.pr.`
    : `Reference: unavailable — ${history.note}.`);
  target.push('');
  target.push(`### Open (${open.length})`);
  target.push('');
  target.push('| ID | Type | Status | Created | Open for (days) | Path |', '|---|---|---|---|---|---|');
  for (const { d, age } of open) target.push(`| ${d.id} | ${d.type} | ${d.status} | ${v(age.created)} | ${v(age.open_for_days)} | ${d.path} |`);
  target.push('');
  target.push(`### Realized (${realized.length})`);
  target.push('');
  target.push('| ID | Type | Created | Realized | Days | Path |', '|---|---|---|---|---|---|');
  for (const { d, age } of realized) target.push(`| ${d.id} | ${d.type} | ${v(age.created)} | ${v(age.realized)} | ${v(age.days_to_realize)} | ${d.path} |`);
  target.push('');
}

function main() {
  // Whole-doc schema violations that dropped a doc from the index (not the legacy
  // window); printed last by reportDropped() so they are never buried.
  const hard = [];
  const reportDropped = () => {
    if (hard.length === 0) return;
    // One doc can fail on several rows (e.g. two invalid Review-By cells): count docs, list every reason.
    const droppedDocs = new Set(hard.map(f => f.slice(0, f.indexOf(': ')))).size;
    console.error(`WARNING: ${droppedDocs} doc(s) DROPPED from ${toPosix(path.relative(ROOT, OUT_PATH))} by schema violations — missing from the index until fixed (run with --strict to fail):`);
    for (const f of hard) console.error(`  - ${f}`);
    console.error(`  Fix: set frontmatter status to one of ${[...DOC_STATUS_ENUM].join(', ')}, and write Review-By as an ISO date, a skill label, label:date, or "<actor> <method>"; the full list is in ${toPosix(path.relative(ROOT, VIOLATIONS_PATH))}.`);
  };

  if (!checkMarker()) {
    console.error(`ERROR: ${path.relative(ROOT, OUT_PATH)} exists without the auto-generated marker.`);
    console.error(`       Rename or delete it, or restore the marker line: "${MARKER}"`);
    exit(2);
  }

  const docs = [];
  const warnings = [];
  const failures = [];
  // SPEC-0010 Group C (ISSUE-0005) — row-level AC-status violations kept SEPARATE
  // from whole-doc `failures`: they never splice the doc out of the index (the doc
  // stays placed), they are surfaced in INDEX.violations.md, and under --strict
  // they remain fatal.
  const acStatusViolations = [];
  // SPEC-0011 G4 — near-miss AC tables, surfaced in INDEX.violations.md (mirroring
  // docs-audit.mjs). Never splices the doc out of the index; report-only.
  const nearMissWarnings = [];
  // docs-index-missing-status-warning D1 — docs whose frontmatter has no status
  // key (still indexed as draft); warned about and listed in INDEX.violations.md.
  const missingStatus = [];

  // spec-product-doc-translations D5: translation siblings are not docs.
  const isSibling = siblingTest(ROOT);
  for (const dir of SCAN_DIRS) {
    // spec-close-ceremony-sweep Spec-AC-22 (D3, TEST-554): enumerate git-
    // TRACKED documents only — an untracked draft must never reach the
    // committed index. walkTracked() degrades to a working-tree walk
    // outside a git work tree, printing a NOTE naming the fallback.
    for (const filePath of walkTracked(ROOT, dir)) {
      // SPEC-0007 — emit POSIX paths wherever a path enters a record/row, so the
      // committed docs/INDEX.md is OS-independent. No-op on POSIX (path.sep === '/').
      // toPosix() splits on both separator types so it is unit-testable on any OS.
      const rel = toPosix(path.relative(ROOT, filePath));
      if (isSibling(rel)) continue;
      const content = fs.readFileSync(filePath, 'utf8');
      const fm = parseFrontmatter(content);
      const type = path.basename(path.dirname(filePath));
      if (!fm) {
        warnings.push(`legacy doc (no frontmatter): ${rel}`);
        docs.push({ path: rel, id: path.basename(rel, '.md'), type, status: 'legacy', legacy: true, ac: { hasGate: false, rows: [] } });
        continue;
      }
      if (!Object.hasOwn(fm, 'status')) {
        missingStatus.push(rel);
        warnings.push(`no frontmatter status (indexed as draft): ${rel} — add a status: line with one of ${[...DOC_STATUS_ENUM].join(', ')}`);
      }
      const status = (fm.status ?? 'draft').toLowerCase();
      if (!DOC_STATUS_ENUM.has(status)) {
        failures.push(`${rel}: unknown frontmatter status "${fm.status}"`);
        continue;
      }
      const acTable = parseAcTable(content);
      const nearMiss = detectNearMissAcTable(content).warnings;
      // spec-close-ceremony-sweep Spec-AC-14/22 hazard (fu-index-violations-
      // mirrors-terminal-docs) — same partition as docs-audit.mjs's --strict
      // promotion (Amendment 3): a near-miss finding on a document whose
      // frontmatter status is already TERMINAL (done/deferred/rejected/
      // superseded/legacy/current) is NEVER mirrored into the untracked
      // docs/INDEX.violations.md companion. A terminal document cannot newly
      // reach that status with a broken table (the audit's own --strict gate
      // refuses it while the doc is still open), so mirroring it here only
      // regenerates an untracked file for historical docs this generator does
      // not own — the "untracked file reaches a committed page" class this
      // sweep exists to remove (M9: 8 such `done` docs on the live tree).
      // The finding is NOT lost: docs-audit.mjs's own report still lists it
      // under "### Near-miss AC tables" regardless of terminal status.
      if (nearMiss.length && !TERMINAL_DOC_STATUS.has(status)) nearMissWarnings.push({ rel, warnings: nearMiss });
      for (const row of acTable.rows) {
        // SPEC-0010 Group C — normalize via the shared helper. A qualified
        // `<canonical> (<qualifier>)` normalizes to its base status (not a
        // violation, qualifier preserved on the row). A genuinely-invalid status
        // is a ROW-LEVEL violation (doc stays indexed) — NOT a whole-doc failure.
        const rawStatus = row['Status'] ?? '';
        const norm = normalizeAcStatus(rawStatus);
        row._baseStatus = norm.status;       // drives placement/progress/deferred-blocked reads
        row._acQualifier = norm.qualifier;   // preserved, never silently dropped
        if (rawStatus.trim() && !norm.canonical) {
          acStatusViolations.push({ rel, specAc: row['Spec-AC'], raw: rawStatus });
        }
        // ISO date, skill label (TDD/Loop/code-review/manual/deferred), or
        // label:date combo (CHANGE-0001 D4); only dated forms feed overdue checks
        const rb = parseReviewBy(row['Review-By']);
        if (rb.kind === 'invalid') {
          failures.push(`${rel}: invalid Review-By "${rb.raw}" for ${row['Spec-AC']} (ISO date, skill label, or label:date)`);
        }
        row._parsedReviewBy = rb.date;
      }
      // SPEC-0015 D5 — display-id resolution. When `number` is a non-null
      // integer, the doc's DISPLAY id is `<TYPE>-<zero-padded number>` (TYPE
      // read from the filename leading token, which survives the merge-time
      // DRAFT->TYPE-000N rename); otherwise fall back to the slug `fm.id`, then
      // the basename (legacy behavior — existing numbered docs whose id already
      // IS the display id are unchanged). An unnumbered DRAFT file (`-DRAFT-` in
      // the basename AND number null/absent) is surfaced distinctly in Drafts.
      const base = path.basename(rel, '.md');
      const rawNum = fm.number;
      const num = (rawNum != null && /^\d+$/.test(String(rawNum).trim()))
        ? parseInt(String(rawNum).trim(), 10) : null;
      const prefixMatch = base.match(/^([A-Z]+(?:-[A-Z]+)*)-(?:DRAFT|\d{1,5})(?=[-.])/);
      const prefix = prefixMatch ? prefixMatch[1] : null;
      // ISSUE per-type-digit-width: a numbered FILENAME is the display id
      // verbatim (PRD-001-x.md -> PRD-001, never re-padded to PRD-0001); the
      // padStart fallback only covers number-in-frontmatter-but-DRAFT-filename.
      const numToken = base.match(/^([A-Z]+(?:-[A-Z]+)*-\d{1,5})(?=[-.])/);
      const displayId = (num != null && prefix)
        ? (numToken ? numToken[1] : `${prefix}-${String(num).padStart(4, '0')}`)
        : (fm.id ?? base);
      const unnumbered = /-DRAFT-/.test(base) && num == null;
      const nextRolloutPhase = nextUnfinishedRolloutPhase(content);
      docs.push({ path: rel, id: displayId, type, status, fm, ac: acTable, legacy: false, unnumbered, prs: prNumbers(content), nextRolloutPhase });
    }
  }

  // Failure mode. DEFAULT: degrade-and-report — skip the offending docs, keep
  // generating, and surface the violations (index section + companion file +
  // stderr warnings). STRICT (--strict / lint-docs): fatal-abort on any
  // non-legacy violation, for CI / pre-commit enforcement.
  // CHANGE-0002 D13: during the legacy migration window (legacy_until_date
  // set), violations in legacy-classified docs auto-demote to the Skipped
  // section regardless of mode — the window closes itself once legacy docs
  // are migrated.
  let skipped = [];
  // SPEC-0010 (ISSUE-0003) WARNING-1: the legacy-window auto-skip label uses
  // firstCommitDate (git history), which is NOT a pure function of on-disk docs
  // (null pre-commit, a date post-commit). The committed index lists violations
  // PLAINLY (git-invariant); the git-dependent "[legacy — auto-skipped]"
  // annotation is relocated to the git-ignored companion docs/INDEX.audit.md.
  // firstCommitDate (git history) is still queried to CLASSIFY violations
  // (legacy-window auto-skip vs hard) — driving the companion annotation and the
  // --strict abort — but it NO LONGER affects committed index CONTENT: the
  // committed "Skipped" section lists violations plainly (git-invariant).
  let legacySkipped = [];
  if (failures.length > 0) {
    const legacyUntil = loadConfig(ROOT)?.legacy_until_date ?? null;
    for (const f of failures) {
      const rel = f.slice(0, f.indexOf(': '));
      const first = legacyUntil ? firstCommitDate(ROOT, rel) : null;
      if (first && first < legacyUntil) legacySkipped.push(f);
      else hard.push(f);
      skipped.push(f);   // committed index: plain, git-invariant
    }
    if (hard.length > 0 && strict) {
      console.error('FAIL (strict): schema violations:');
      for (const f of hard) console.error(`  - ${f}`);
      console.error('Fix the docs above, or run without --strict for a best-effort index.');
      exit(1);
    }
    // Non-strict default: never abort — every violation is already in `skipped`.
    const failedRels = new Set(failures.map(f => f.slice(0, f.indexOf(': '))));
    for (let i = docs.length - 1; i >= 0; i -= 1) {
      if (failedRels.has(docs[i].path)) docs.splice(i, 1);
    }
  }

  // SPEC-0010 Group C (ISSUE-0005) — row-level AC-status violations. Under
  // --strict / lint-docs they remain FATAL (detection is not weakened); by
  // default they are surfaced (INDEX.violations.md) while the doc stays indexed.
  if (acStatusViolations.length > 0) {
    if (strict) {
      console.error('FAIL (strict): row-level AC status violation(s):');
      for (const v of acStatusViolations) console.error(`  - ${v.rel}: unknown AC status "${v.raw}" for ${v.specAc}`);
      console.error('Use a canonical status or `<canonical> (<qualifier>)`; run without --strict for a best-effort index.');
      exit(1);
    }
    console.warn(`WARNING: ${acStatusViolations.length} row-level AC status violation(s) — doc(s) kept in index, rows flagged in INDEX.violations.md (run with --strict to fail):`);
    for (const v of acStatusViolations) console.warn(`  - ${v.rel}: unknown AC status "${v.raw}" for ${v.specAc}`);
  }

  // SPEC-0007 Spec-AC-06 — report-only legacy-ratio tripwire. SPEC-0006's
  // zero-section coverage invariant treats Legacy as a valid/exempt placement, so
  // it structurally cannot detect a parser failure (e.g. a CRLF checkout) that
  // collapses the whole corpus into Legacy. This guard closes that gap: a LOUD
  // stderr WARNING when the Legacy bucket exceeds 50% of scanned docs AND the
  // legacy count is greater than 1 (the >1 floor keeps a tiny corpus quiet). It
  // is report-only — it changes NO exit code (a --strict fatal is deferred until
  // the threshold is field-validated).
  const legacyCount = docs.filter(d => d.legacy).length;
  if (legacyCount > 1 && legacyCount / docs.length > 0.5) {
    console.warn(`WARNING: legacy-ratio guard — ${legacyCount} of ${docs.length} scanned docs are Legacy (no frontmatter), over 50%. This often indicates a parser failure (e.g. CRLF/lone-CR line endings) collapsing the corpus into Legacy. Investigate before trusting docs/INDEX.md. (report-only; exit code unchanged)`);
  }

  const knownIds = new Set(docs.map(d => d.id));
  const lifecycleDocs = docs.map(doc => ({
    id: doc.fm?.id ?? doc.id, fileId: doc.id, rel: doc.path,
    status: doc.status, fm: doc.fm, nextRolloutPhase: doc.nextRolloutPhase,
  }));
  const lifecycleReviews = lifecycleReviewsFor(lifecycleDocs, parentProgressFor(lifecycleDocs), todayUTC);
  const overdue = [];
  const deferredItems = [];
  const blockedItems = [];
  const brokenRefs = [];

  for (const d of docs) {
    for (const row of d.ac.rows) {
      // SPEC-0010 Group C — read the normalized BASE status so a qualified
      // `deferred (external)` / `blocked (upstream)` still lands in the right bucket.
      const s = row._baseStatus ?? (row['Status'] ?? '').toLowerCase();
      if (s === 'deferred' || s === 'blocked') {
        const entry = { doc: d.id, ac: row['Spec-AC'], status: s, reviewBy: row['Review-By'] ?? '—', notes: row['Notes'] ?? '—' };
        if (s === 'deferred') deferredItems.push(entry);
        else blockedItems.push(entry);
        if (row._parsedReviewBy && row._parsedReviewBy < todayUTC) {
          overdue.push(entry);
        }
      }
      for (const ref of extractReferences(row['Notes'])) {
        if (!knownIds.has(ref)) {
          brokenRefs.push({ source: `${d.id}/${row['Spec-AC']}`, ref });
        }
      }
    }
  }
  for (const item of lifecycleReviews.filter(review => review.kind === 'overdue')) {
    overdue.push({ doc: item.id, ac: 'Whole document', status: 'deferred', reviewBy: item.reviewBy, notes: item.action });
  }

  writeViolationsReport(skipped, acStatusViolations, nearMissWarnings, missingStatus);
  ensureAuditCompanionPath();
  ensureIndexPath();
  const sourceBrokenRefs = collectSourceBrokenRefs(ROOT);
  for (const row of sourceBrokenRefs) brokenRefs.push(row);

  const sortByReviewBy = (a, b) => String(a.reviewBy).localeCompare(String(b.reviewBy));
  overdue.sort(sortByReviewBy);
  deferredItems.sort(sortByReviewBy);
  blockedItems.sort(sortByReviewBy);

  // spec-product-docs-capability-model D1 (SEAM-1, Spec-AC-02): the hardcoded
  // isCanonical predicate is generalized to familyOf, driven by the SAME
  // DOC_FAMILIES registry docs-audit-core.mjs's scan-admit consumes. Every
  // family doc (canonical, product, ...) gets its own dedicated grouping and
  // is kept out of the generic status sections so it is never double-listed.
  const familyOf = (d) => slugFamilyForPath(d.path);
  const familyMembers = new Map(DOC_FAMILIES.map((f) => [f.type, []]));
  for (const d of docs) {
    const fam = familyOf(d);
    if (fam) familyMembers.get(fam.type).push(d);
  }
  const byStatus = (st) => docs.filter(d => d.status === st && !familyOf(d));
  const progressFor = (d) => {
    if (!d.ac.hasGate || d.ac.rows.length === 0) return '—';
    const counts = {};
    // SPEC-0010 Group C — count by the normalized base status.
    for (const r of d.ac.rows) {
      const k = r._baseStatus || (r['Status']?.toLowerCase() ?? 'planned') || 'planned';
      counts[k] = (counts[k] ?? 0) + 1;
    }
    return Object.entries(counts).map(([k, v]) => `${v} ${k}`).join(', ');
  };

  // SPEC-0006 — doc-level PLACEMENT sections. These are the only sections that
  // "place" a whole doc (as opposed to per-AC / cross-cutting sections like
  // Overdue, per-AC Deferred/Blocked, Broken references, or the audit sections).
  // Computed once and reused both to render and to drive the coverage invariant,
  // so the invariant is data-driven over actual section membership — any future
  // DOC_STATUS_ENUM value added without a section is caught automatically.
  const activeMembers = INDEX_GROUP_STATUSES.active.flatMap(byStatus);
  const doneMembers = INDEX_GROUP_STATUSES.done.flatMap(byStatus);
  const draftMembers = INDEX_GROUP_STATUSES.draft.flatMap(byStatus);
  const deferredMembers = byStatus('deferred');           // Spec-AC-01 whole-doc deferred
  const rejectedMembers = byStatus('rejected').concat(byStatus('superseded'));
  const placementMembers = [
    ...DOC_FAMILIES.map((f) => familyMembers.get(f.type)),
    activeMembers, doneMembers, draftMembers, deferredMembers, rejectedMembers,
  ];

  // Spec-AC-02/03 — zero-section coverage invariant. A non-legacy doc that lands
  // in NO placement section silently vanished before; surface it. Under --strict
  // / lint-docs this is fatal (CI / pre-commit gate); otherwise degrade-and-report
  // (best-effort index still written, gap surfaced). Legacy (no-frontmatter) docs
  // are exempt — they land in the Legacy section.
  const placedDocs = new Set();
  for (const arr of placementMembers) for (const d of arr) placedDocs.add(d);
  // NOTE: d.legacy (boolean) is true only for no-frontmatter docs (exempt from
  // the invariant). d.status === 'legacy' is set for those same docs AND for any
  // doc with frontmatter `status: legacy` — the two are distinct; a doc with
  // `status: legacy` in its frontmatter has d.legacy = false and IS subject to
  // the coverage invariant (intentional: no byStatus('legacy') placement section).
  const coverageGaps = docs.filter(d => !d.legacy && !placedDocs.has(d));
  if (coverageGaps.length > 0) {
    if (strict) {
      console.error('FAIL (strict): coverage invariant — doc(s) land in zero placement sections:');
      for (const d of coverageGaps) console.error(`  - ${d.id} (${d.path}, status: ${d.status})`);
      console.error('Add a doc-level section for that status, or fix the doc frontmatter; run without --strict for a best-effort index.');
      exit(1);
    }
    console.warn(`WARNING: ${coverageGaps.length} doc(s) land in zero placement sections — listed under "Coverage gaps" in ${toPosix(path.relative(ROOT, OUT_PATH))} (run with --verbose to list them here, --strict to fail).`);
    if (verbose) for (const d of coverageGaps) console.warn(`  - ${d.id} (${d.path}, status: ${d.status})`);
  }

  const lines = [];
  lines.push(MARKER);
  lines.push('');
  lines.push(`Source: docs/{issues,rfc,specs,requirements,releases,${FAMILY_DIR_NAMES.join(',')}}/**/*.md`);
  lines.push('');

  const renderSection = (target, title, items, renderRow) => {
    target.push(`## ${title} (${items.length})`);
    target.push('');
    if (items.length === 0) { target.push('_None._'); target.push(''); return; }
    for (const row of renderRow(items)) target.push(row);
    target.push('');
  };
  const section = (title, items, renderRow) => renderSection(lines, title, items, renderRow);

  if (lifecycleReviews.length) {
    lines.push(`[Drafts](#drafts-${draftMembers.length}) · [Implementing](#active-implementing-${activeMembers.length}) · [Done](#done-${doneMembers.length})`, '');
    section('Lifecycle review queue', lifecycleReviews, items => {
      const out = ['| ID | Reason | Review by (UTC) | Suggested next step | Path |', '|---|---|---|---|---|'];
      for (const item of items) out.push(`| ${item.id} | ${item.reason} | ${item.reviewBy ?? '—'} | ${item.action.replace(/\\?\|/g, '\\|')} | ${item.rel} |`);
      return out;
    });
  }

  section('Overdue reviews', overdue, items => {
    const out = ['| Doc | AC | Status | Was Due | Notes |', '|---|---|---|---|---|'];
    for (const e of items) out.push(`| ${e.doc} | ${e.ac} | ${e.status} | ${e.reviewBy} | ${e.notes} |`);
    return out;
  });

  section('Active (implementing)', activeMembers, items => {
    const out = ['| ID | Type | Status | Progress | Path |', '|---|---|---|---|---|'];
    for (const d of items) out.push(`| ${d.id} | ${d.type} | ${d.status} | ${progressFor(d)} | ${d.path} |`);
    return out;
  });

  // spec-product-docs-capability-model D1 — ONE placement section PER
  // DOC_FAMILIES entry (RFC-0003's "Canonical layer" is now the canonical
  // instance; "Product" is the product instance of the SAME mechanism). Row
  // shape is family-specific (canonical: Domain/Sources; product:
  // Capability/Delivered by); a future family with no special-cased columns
  // falls back to the generic ID/Type/Status/Path shape.
  for (const fam of DOC_FAMILIES) {
    section(fam.indexSection, familyMembers.get(fam.type), items => {
      if (fam.type === 'canonical') {
        const out = ['| ID | Domain | Sources | Path |', '|---|---|---|---|'];
        for (const d of items) {
          const domain = d.fm?.domain ?? '—';
          const srcCount = Array.isArray(d.fm?.sources) ? d.fm.sources.length
            : (d.fm?.sources ? 1 : 0);
          out.push(`| ${d.id} | ${domain} | ${srcCount} | ${d.path} |`);
        }
        return out;
      }
      if (fam.type === 'product') {
        const out = ['| ID | Capability | Delivered by | Path |', '|---|---|---|---|'];
        for (const d of items) {
          const capability = d.fm?.capability ?? '—';
          const deliveredCount = Array.isArray(d.fm?.delivered_by) ? d.fm.delivered_by.length
            : (d.fm?.delivered_by ? 1 : 0);
          out.push(`| ${d.id} | ${capability} | ${deliveredCount} | ${d.path} |`);
        }
        return out;
      }
      const out = ['| ID | Type | Status | Path |', '|---|---|---|---|'];
      for (const d of items) out.push(`| ${d.id} | ${d.type} | ${d.status} | ${d.path} |`);
      return out;
    });
  }

  section('Done', doneMembers, items => {
    const out = ['| ID | Type | Path |', '|---|---|---|'];
    for (const d of items) out.push(`| ${d.id} | ${d.type} | ${d.path} |`);
    return out;
  });

  // Unnumbered tracked drafts use their slug until the allocator assigns a number.
  section('Drafts', draftMembers, items => {
    const out = ['| ID | Type | Path |', '|---|---|---|'];
    for (const d of items) out.push(`| ${d.id}${d.unnumbered ? ' (unnumbered draft)' : ''} | ${d.type} | ${d.path} |`);
    return out;
  });

  // SPEC-0006 Spec-AC-01 — doc-level whole-doc `deferred` section. Distinct from
  // the per-AC "Deferred items" section below (which lists deferred AC *rows*).
  section('Deferred (whole-doc)', deferredMembers, items => {
    const out = ['| ID | Type | Path |', '|---|---|---|'];
    for (const d of items) out.push(`| ${d.id} | ${d.type} | ${d.path} |`);
    return out;
  });

  section('Deferred items (per-AC, across all specs)', deferredItems, items => {
    const out = ['| Source Doc | AC | Review-By | Notes |', '|---|---|---|---|'];
    for (const e of items) out.push(`| ${e.doc} | ${e.ac} | ${e.reviewBy} | ${e.notes} |`);
    return out;
  });

  section('Blocked items (per-AC, across all specs)', blockedItems, items => {
    const out = ['| Source Doc | AC | Review-By | Notes |', '|---|---|---|---|'];
    for (const e of items) out.push(`| ${e.doc} | ${e.ac} | ${e.reviewBy} | ${e.notes} |`);
    return out;
  });

  section('Broken references', brokenRefs, items => {
    const out = ['| Source | Reference | Status |', '|---|---|---|'];
    for (const b of items) out.push(`| ${b.source} | ${b.ref} | NOT FOUND |`);
    return out;
  });

  section('Rejected / Superseded', rejectedMembers, items => {
    const out = ['| ID | Type | Status | Path |', '|---|---|---|---|'];
    for (const d of items) out.push(`| ${d.id} | ${d.type} | ${d.status} | ${d.path} |`);
    return out;
  });

  section('Legacy (no frontmatter)', docs.filter(d => d.legacy), items => {
    const out = ['| Path |', '|---|'];
    for (const d of items) out.push(`| ${d.path} |`);
    return out;
  });

  // RFC-0002 audit data — broader scan (all prefixed docs under docs/),
  // classification + drift verdicts. Report-only; tolerant to missing git.
  // SPEC-0010 Group A (ISSUE-0003): these Orphans + Drift sections are
  // git-history-dependent (runAudit probes git), so they are NO LONGER embedded
  // in the committed docs/INDEX.md. They are written to the git-ignored companion
  // docs/INDEX.audit.md below; docs-audit.mjs remains the on-demand authority.
  const audit = runAudit(ROOT, { today: todayUTC });
  const auditOrphans = [...audit.orphansNew, ...audit.orphansLegacy];
  const auditLines = [
    AUDIT_MARKER,
    '',
    'Git-ignored companion to docs/INDEX.md carrying the git-history-dependent',
    'Orphans + Drift sections relocated out of the committed index (SPEC-0010 /',
    'ISSUE-0003). NOT staged by the AAI:INDEX-AUTOGEN pre-commit hook. The same',
    'drift/orphan analysis is reported on demand by',
    '`node .aai/scripts/docs-audit.mjs`.',
    '',
  ];
  renderSection(auditLines, 'Orphans (need triage)', auditOrphans, items => {
    const out = ['| Path | Age class | Problem |', '|---|---|---|'];
    for (const d of items) out.push(`| ${d.rel} | ${d.legacy ? 'legacy (soft)' : 'new (hard)'} | ${d.reasons.join('; ')} |`);
    return out;
  });
  renderSection(auditLines, 'Drift report', audit.drift, items => {
    const out = ['| Doc | Verdict | Evidence | Suggested next step |', '|---|---|---|---|'];
    for (const d of items) out.push(`| ${d.id} | ${d.verdict} | ${d.reasons.join('; ')} | ${suggestedStep(d)} |`);
    return out;
  });
  // SPEC-0010 (ISSUE-0003) WARNING-1: which skipped docs were auto-demoted by the
  // legacy_until_date migration window is git-history-dependent (firstCommitDate),
  // so it lives in the companion, not the committed index.
  renderSection(auditLines, 'Legacy auto-skipped (migration window)', legacySkipped,
    items => items.map(f => `- ${f} [legacy — auto-skipped]`));
  // spec-open-work-age D4: document age from git history. Git-history
  // dependent, so it lives in this git-ignored companion only — the
  // committed docs/INDEX.md stays a pure function of the tracked docs
  // (SPEC-0010 Spec-AC-01; owner decision 2026-12-14).
  const history = readDocHistory(ROOT, SCAN_DIRS);
  if (history.note) console.error(`NOTE: ${history.note}`);
  const ageRows = {
    history,
    open: [...draftMembers, ...activeMembers].map(d => ({ d, age: docAge(history, d.path, { status: d.status, prs: d.prs ?? [] }) })),
    realized: doneMembers.map(d => ({ d, age: docAge(history, d.path, { status: 'done', prs: d.prs ?? [] }) })),
  };
  renderAgeSection(auditLines, ageRows);
  if (skipped.length > 0) {
    section('Skipped (schema violations)', skipped, items => items.map(f => `- ${f}`));
  }
  // SPEC-0006 Spec-AC-03 — degrade-and-report surface for the coverage invariant:
  // non-legacy docs that land in zero placement sections (best-effort run only;
  // --strict aborted earlier). Rendered only when non-empty so a clean repo's
  // index is unchanged.
  if (coverageGaps.length > 0) {
    section('Coverage gaps (zero placement sections)', coverageGaps, items => {
      const out = ['| ID | Type | Status | Path |', '|---|---|---|---|'];
      for (const d of items) out.push(`| ${d.id} | ${d.type} | ${d.status} | ${d.path} |`);
      return out;
    });
  }

  const today = ymd(todayUTC);
  lines.push(`---`);
  lines.push(`Today (UTC): ${today} — counts above use this date for overdue checks.`);
  lines.push('');

  const output = lines.join('\n');
  fs.mkdirSync(path.dirname(OUT_PATH), { recursive: true });
  fs.writeFileSync(OUT_PATH, output);

  // Companion violations report — keeps skipped-doc problems and row-level
  // AC-status violations visible and machine-readable even when the
  // (degrade-and-report) index itself is clean. Written only when there are
  // violations; removed when the repo is clean so its mere existence is a signal.
  // Marker-guarded like the index.
  writeViolationsReport(skipped, acStatusViolations, nearMissWarnings, missingStatus);

  // SPEC-0010 Group A — git-ignored companion carrying the relocated Orphans +
  // Drift sections (git-history-dependent; never in the committed index).
  writeAuditCompanion(auditLines.join('\n'));

  console.log(`Wrote ${path.relative(ROOT, OUT_PATH)} (${docs.length} docs, ${overdue.length} overdue, ${deferredItems.length} deferred, ${brokenRefs.length} broken refs)`);
  if (skipped.length > 0 || acStatusViolations.length > 0 || nearMissWarnings.length > 0 || missingStatus.length > 0) {
    console.log(`Wrote ${path.relative(ROOT, VIOLATIONS_PATH)} (${skipped.length} whole-doc skipped, ${acStatusViolations.length} row-level AC-status violation(s), ${nearMissWarnings.length} near-miss AC table(s), ${missingStatus.length} doc(s) without status)`);
  }
  if (warnings.length > 0) {
    console.warn(`${warnings.length} warning(s):`);
    for (const w of warnings) console.warn(`  - ${w}`);
  }
  reportDropped();
}

runMain(() => main());

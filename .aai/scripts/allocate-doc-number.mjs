#!/usr/bin/env node
// Merge-time sequential doc-number allocator (RFC-0007 Option C / SPEC-0015).
//
// Durable doc identity is the slug `id`, assigned at intake on the DRAFT file
// `docs/<type>/<TYPE>-DRAFT-<slug>.md` with `number: null`. The sequential
// `TYPE-000N` DISPLAY number is assigned HERE, at the merge serialization point:
// the next number is derived from the BASE REF (read via git, not the working
// tree) unioned with any locally-numbered-but-unmerged docs, so two branches
// minted off one main can never both merge the same number — the second
// re-derives the next (the exact bug RFC-0007 fixes).
//
// Node stdlib only (zero deps, plain `node` invocation, per docs/TECHNOLOGY.md).
//
// CHANGE-0035 / SPEC-0047 — atomic doc-number RESERVATION in origin. Before
// the local rename, the allocator creates a create-only ref
// `refs/aai/docnums/<TYPE>-<NNNN>` in `origin` (D2:
// `git push --atomic --force-with-lease=<ref>: origin HEAD:<ref>`) so two
// clones racing on the same number cannot both win: the loser's push is
// rejected and it retries the next free number (cap 50). Candidate scan is a
// union of local + base ref + ALL fetched `origin/*` trees + existing
// reservation refs (D3), so a number taken on an unmerged origin branch, or
// held only by a naked reservation ref, is never re-granted. When the
// reservation push fails for a NON-collision reason (offline, no push
// permission), allocation still proceeds but stamps `number_reserved: false`
// (D4) and prints a WARNING — never a silent collision; complete later with
// `--reserve --path <numbered-doc>`. `--guard` gained two predicates (D5):
// cross-branch collision (same TYPE-NNNN on the base ref under a different
// slug id) and the unreserved marker. `coupled_families` (docs/ai/docs-audit.
// yaml, D7, parsed by lib/guard-config.mjs) lets doc families share one
// counter; allocating for one member reserves ALL members' refs in one
// atomic push.
//
// spec-azure-rejects-doc-number-reservation-push — AZURE REPOS TRANSPORT.
// Azure Repos does not advertise the `atomic` push capability, so the git
// client refuses every `--atomic` push there before a ref is sent ("fatal:
// the receiving end does not support --atomic push"); the git-lfs pre-push
// advisory "Locking support detected on remote" printed just before it is
// not the cause. When the shared platform resolution (lib/platform-adapter.mjs
// resolvePlatform: the docs/ai/pr-config.yaml `platform:` record, else the
// origin URL classified by pr-platform.mjs) answers azure, a reservation is
// one create-only push per ref, no `--atomic`, in sorted ref order; a coupled
// family that collides part-way releases the refs it already claimed. Every
// other platform uses atomic family pushes and plain singleton pushes.
//
// CHANGE-0143 / spec-close-regenerate-order — REGENERATION ORDER CONTRACT.
// The rename is the event that invalidates every PROJECTION of the renamed
// file, so the rename and the regeneration are ONE operation. On the success
// path of an allocation ONLY (never --dry-run/--guard/--backfill/--reserve),
// this script regenerates, in this order: docs/INDEX.md
// (generate-docs-index.mjs), then docs/ai/overview.html + overview-data.json
// (generate-overview.mjs), then the docs/USER_GUIDE.md rollup block
// (generate-userguide-rollup.mjs). The last two are the order
// close-work-item.mjs already uses, so no second convention exists. All three
// are BEST-EFFORT: an absent generator is skipped silently and the exit code
// never changes. A FAILING one is named on stderr by the two SPEC_PAGE
// generators only; regenerateIndex() still degrades SILENTLY (pre-existing,
// out of CHANGE-0143's signed scope — see fu-index-regen-silent-degrade).
// The completion line names every page actually regenerated — that
// list is the stage-me list (an unstaged regenerated page makes the fix
// inert; .aai/SKILL_PR.prompt.md step 1b carries the same list).
//
// Usage:
//   node .aai/scripts/allocate-doc-number.mjs [--path <draft-file>] [--type <t>]
//        [--base-ref <ref>] [--all] [--backfill] [--dry-run] [--guard] [--reserve]
//        [--no-page-regen]  (allocation only: skip the index/overview/user-guide
//                            regeneration; for a caller that regenerates them
//                            itself, such as intake-doc-submit.mjs)
//   Default --base-ref is origin/main.
//
// Exit codes (SPEC-0015 D3, unchanged by CHANGE-0035 D8):
//   0  success (drafts numbered, backfilled, guard clean, --reserve completed,
//      or nothing to do); a provisional (D4) allocation is STILL exit 0.
//   2  usage error (unknown flag / unknown --type / --path not a DRAFT doc). No writes.
//   3  base ref unreachable (offline / fetch failed): degrade-and-report, DRAFT byte-identical.
//   4  guard failure: computed number collides on the base ref, malformed DRAFT
//      frontmatter (no slug id), a --guard predicate found a violation, the
//      reservation retry cap (50) was hit, or a --reserve completion found the
//      ref already taken (potential collision).

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { parseFrontmatter } from './lib/docs-model.mjs';
import { readCoupledFamilies, coupledGroupFor } from './lib/guard-config.mjs';
import { timeStep } from './lib/pr-timing.mjs';

// The platform adapter is optional at load time: a layer that vendors the
// allocator without it (a partial fixture) keeps the default transport, and
// says so on the first reservation push (reservationTransportFor).
let platformAdapter = null;
let platformAdapterError = null;
try {
  platformAdapter = await import('./lib/platform-adapter.mjs');
} catch (e) {
  platformAdapterError = e?.message ?? String(e);
}

// --- doc-type map ------------------------------------------------------------
// Intake-facing type -> (directory, id prefix). The directory is not 1:1 with a
// prefix (docs/issues hosts ISSUE, CHANGE, DEBT), so the DISPLAY prefix for an
// already-named file is always read from the filename leading token; this map is
// only for creating a fresh DRAFT path from an intake `type`.
export const TYPE_MAP = {
  rfc: { dir: 'rfc', prefix: 'RFC' },
  spec: { dir: 'specs', prefix: 'SPEC' },
  issue: { dir: 'issues', prefix: 'ISSUE' },
  change: { dir: 'issues', prefix: 'CHANGE' },
  techdebt: { dir: 'issues', prefix: 'DEBT' },
  debt: { dir: 'issues', prefix: 'DEBT' },
  prd: { dir: 'requirements', prefix: 'PRD' },
  requirement: { dir: 'requirements', prefix: 'PRD' },
  release: { dir: 'releases', prefix: 'REL' },
  research: { dir: 'specs', prefix: 'RES' },
  hotfix: { dir: 'issues', prefix: 'ISSUE' },
};

// Directories that hold governed, numberable docs (index/guard scope).
export const GOVERNED_DIRS = ['rfc', 'specs', 'issues', 'requirements', 'releases'];

// Committed-class markdown roots scanned by the reference-rewrite pass
// (allocator-rewrite-all-trees, Spec-AC-01/Spec-AC-05). Each entry is either
// a directory (walked recursively for *.md) or a specific file. Includes the
// five GOVERNED_DIRS roots (existing scan preserved) plus every other
// committed-class tree that has carried a dangling DRAFT reference in
// practice (product docs, review reports, session notes, knowledge docs,
// repo-root README/CHANGELOG).
export const REWRITE_TREES = [
  ...GOVERNED_DIRS.map((d) => `docs/${d}`),
  'docs/product',
  'docs/ai/reviews',
  'docs/project-sessions',
  'docs/knowledge',
  'README.md',
  'CHANGELOG.md',
];

// Runtime/archive prefixes that must NEVER be rewritten, even when nested
// under a scanned REWRITE_TREES root — e.g. docs/ai/reports sits under
// docs/ai, whose sibling docs/ai/reviews IS scanned (Spec-AC-02 nesting
// case). Defense-in-depth: the allowlist above already excludes these by
// construction; this explicit list documents the guarantee and anchors the
// byte-identity tests.
export const EXCLUDED_TREES = [
  'docs/archive',
  'docs/_archive',
  'docs/ai/reports',
  'docs/ai/briefs',
  'docs/ai/tdd',
  'docs/ai/friction',
  'docs/ai/archive',
  'docs/ai/loop',
  'docs/ai/locks',
  'docs/ai/tests',
  '.aai/cache',
];

// Committed-class SCRIPT/TEST roots scanned by the reference-rewrite pass
// (allocator-header-rewrite). The SAME verbatim DRAFT-basename ->
// numbered-basename substitution as the markdown pass, applied to shell /
// PowerShell / Node sources, so numbering a draft leaves no dangling DRAFT
// slug in a test/script header comment or fixture path constant — the manual
// per-ride sed sweep this eliminates. Walked recursively for REWRITE_CODE_EXTS.
export const REWRITE_CODE_TREES = ['tests', '.aai/scripts'];

// Source extensions the code-tree pass touches (never data files / binaries).
export const REWRITE_CODE_EXTS = ['.sh', '.ps1', '.mjs'];

// Files/dirs under REWRITE_CODE_TREES that MUST NOT be rewritten because they
// TEACH the DRAFT convention or assert on DRAFT literals as test data — the
// code-pass mirror of EXCLUDED_TREES: the allocator's own source, its two
// suites (doc-numbering + reservation), the spec-lint / docs-audit / state
// suites (each creates DRAFT fixtures and asserts on the DRAFT basename
// verbatim), the historical prompt-diet byte-accounting ledger (its
// point-in-time rationale entries are a deliberately frozen audit trail), and
// the shared fixtures tree. Prefix match (exact file or a path-segment
// boundary), same semantics as isExcludedTree.
export const EXCLUDED_CODE_PATHS = [
  '.aai/scripts/allocate-doc-number.mjs',
  'tests/fixtures',
  'tests/skills/test-aai-doc-numbering.sh',
  'tests/skills/test-aai-doc-number-reservation.sh',
  'tests/skills/test-aai-spec-lint.sh',
  'tests/skills/test-aai-docs-audit.sh',
  'tests/skills/test-aai-state.sh',
  'tests/skills/lib/prompt-diet-ledger.sh',
  // These two embed a STATIC synthetic DRAFT basename in LOGIC (E2E_DRAFT=...);
  // a future real draft whose slug prefixes those literals must never rewrite
  // them mid-logic (L3 review finding, RR-1 class — loud break, excluded).
  'tests/skills/test-aai-prompt-diet.sh',
  'tests/skills/test-aai-secrets-preflight.sh',
];

// --- pure helpers (unit-testable without git) --------------------------------

// Slug = kebab-case of the topic (SPEC-0015 D1). lowercase; transliterate to
// ASCII (NFKD + strip diacritics); replace any run of non-[a-z0-9] with a single
// hyphen; strip leading/trailing hyphens; collapse repeats; truncate to at most
// 48 characters at a hyphen boundary (never mid-word). Empty-reduced -> ''.
export function deriveSlug(topic) {
  const ascii = String(topic ?? '')
    .normalize('NFKD')
    .replace(/[̀-ͯ]/g, '') // strip combining diacritics
    .toLowerCase();
  let slug = ascii
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/-+/g, '-')
    .replace(/^-+|-+$/g, '');
  if (slug.length > 48) {
    slug = slug.slice(0, 48);
    const lastHyphen = slug.lastIndexOf('-');
    if (lastHyphen > 0) slug = slug.slice(0, lastHyphen);
    slug = slug.replace(/-+$/g, '');
  }
  return slug;
}

// Deterministic 4-char lowercase base36 collision-defeating suffix derived from
// a seed (branch name, or author + intake timestamp). Same seed -> same suffix;
// different seeds -> (with overwhelming probability) different suffixes.
export function collisionSuffix(seed) {
  const h = crypto.createHash('sha256').update(String(seed ?? '')).digest();
  const n = h.readUInt32BE(0);
  return n.toString(36).padStart(4, '0').slice(-4);
}

// Resolve an intake `type` to its (dir, prefix). Throws on an unknown type.
export function resolveType(type) {
  const t = String(type ?? '').toLowerCase();
  const m = TYPE_MAP[t];
  if (!m) throw new Error(`unknown --type "${type}"`);
  return m;
}

// docs/<dir>/<PREFIX>-DRAFT-<slug>[-<suffix>].md
export function draftFilename(type, slug, suffix) {
  const { dir, prefix } = resolveType(type);
  const tail = suffix ? `${slug}-${suffix}` : slug;
  return `docs/${dir}/${prefix}-DRAFT-${tail}.md`;
}

// Zero-padded display id from a prefix + integer number. Width defaults to 4
// (this repo's universal practice) but callers that know the type's existing
// convention pass it explicitly (ISSUE per-type-digit-width: PRD is 3-digit).
export function displayId(prefix, number, width = 4) {
  return `${prefix}-${String(number).padStart(width, '0')}`;
}

// Digit-width of the number token in a numbered basename, else null
// (PRD-001-x.md -> 3, RFC-0007-x.md -> 4).
export function numberWidthFromBasename(basename) {
  const m = String(basename).match(/^[A-Z]+(?:-[A-Z]+)*-(\d{1,5})(?=[-.])/);
  return m ? m[1].length : null;
}

// Default widths for types with NO existing numbered docs. PRD keeps the
// original documented convention (PRD-001 examples across the canon); every
// other prefix follows this repo's practice (RFC-0001, SPEC-0001, ...).
export const DEFAULT_WIDTHS = { PRD: 3 };

// Display width for a prefix — cascade (ISSUE per-type-digit-width +
// ISSUE project-dominant-width):
//   1. the width recorded on the type's HIGHEST-numbered existing doc
//      (base ref preferred over local on a tie);
//   2. else the PROJECT's dominant width across all numbered governed docs
//      (a vendored project with an all-3-digit convention mints 3-digit for
//      its first doc of a new type);
//   3. else the per-type greenfield default.
// Maps are number -> digit-width as produced by baseRefNumbers/localNumbers.
export function deriveWidth(prefix, baseMap, localMap, projectWidth = null) {
  let bestNum = -1;
  let bestWidth = null;
  for (const m of [localMap, baseMap]) { // base last so it wins ties
    for (const [num, width] of m) {
      if (num >= bestNum) { bestNum = num; bestWidth = width; }
    }
  }
  return bestWidth ?? projectWidth ?? DEFAULT_WIDTHS[prefix] ?? 4;
}

// Dominant (modal) digit-width across ALL numbered governed docs on the base
// ref ∪ local working tree; null when the project has no numbered docs.
// Tie-break: 4 if 4 is among the tied widths, else the smallest tied width
// (deterministic).
export function projectDominantWidth(root, baseSha) {
  const counts = new Map(); // width -> occurrences
  const bump = (basename) => {
    const w = numberWidthFromBasename(basename);
    if (w != null) counts.set(w, (counts.get(w) ?? 0) + 1);
  };
  for (const dir of GOVERNED_DIRS) {
    if (baseSha) {
      const listing = git(root, ['ls-tree', '-r', '--name-only', baseSha, '--', `docs/${dir}`]);
      if (listing) for (const line of listing.split('\n')) bump(path.basename(line));
    }
    const abs = path.join(root, 'docs', dir);
    if (fs.existsSync(abs)) for (const f of fs.readdirSync(abs)) bump(f);
  }
  if (counts.size === 0) return null;
  let best = null;
  let bestCount = -1;
  for (const [w, c] of counts) {
    if (c > bestCount || (c === bestCount && (w === 4 || (best !== 4 && w < best)))) {
      best = w; bestCount = c;
    }
  }
  return best;
}

// Leading id-prefix token from a basename: RFC, SPEC, CHANGE, DECISION-RFC, ...
export function prefixFromBasename(basename) {
  const m = String(basename).match(/^([A-Z]+(?:-[A-Z]+)*)-(?:DRAFT|\d{1,5})(?=[-.])/);
  return m ? m[1] : null;
}

// Numeric TYPE-000N number encoded in a basename, else null.
export function numberFromBasename(basename) {
  const m = String(basename).match(/^[A-Z]+(?:-[A-Z]+)*-(\d{1,5})(?=[-.])/);
  return m ? parseInt(m[1], 10) : null;
}

// Next number = max(existing) + 1 over a set/array of integers (1 when empty).
export function nextNumber(existingNumbers) {
  let max = 0;
  for (const n of existingNumbers) {
    const v = Number(n);
    if (Number.isInteger(v) && v > max) max = v;
  }
  return max + 1;
}

// Parse the frontmatter `number:` as an integer, else null.
export function numberFromFrontmatter(fm) {
  if (!fm) return null;
  const raw = fm.number;
  if (raw == null) return null;
  const s = String(raw).trim();
  return /^\d+$/.test(s) ? parseInt(s, 10) : null;
}

// Stamp `number: N` into a doc's frontmatter, preserving all other bytes.
// Replaces an existing `number:` line, else inserts one right after `id:`.
// EOL-agnostic: detects whether the frontmatter block uses LF or CRLF and
// preserves the file's existing line endings byte-for-byte (a CRLF `---\r\n…`
// draft is stamped exactly like an LF one — SPEC-0015 CRLF preservation).
export function stampNumber(content, n) {
  const open = content.match(/^---(\r?\n)/);
  if (!open) return null;
  const eol = open[1]; // '\n' or '\r\n'
  const fmEnd = content.indexOf(`${eol}---`, open[0].length);
  if (fmEnd < 0) return null;
  const head = content.slice(0, fmEnd);
  const rest = content.slice(fmEnd);
  if (/(\r?\n)[ \t]*number:[^\r\n]*/.test(head)) {
    return head.replace(/((\r?\n)[ \t]*number:)[^\r\n]*/, `$1 ${n}`) + rest;
  }
  if (/(\r?\n)[ \t]*id:[^\r\n]*/.test(head)) {
    return head.replace(/(\r?\n[ \t]*id:[^\r\n]*)/, `$1${eol}number: ${n}`) + rest;
  }
  return null;
}

// --- reservation (CHANGE-0035 / SPEC-0047) ------------------------------------

// D1: one ref per reserved number. Content is irrelevant; ref EXISTENCE is
// the semaphore.
export function reservationRef(displayIdStr) {
  return `refs/aai/docnums/${displayIdStr}`;
}

// Parse "refs/aai/docnums/<PREFIX>-<NUM>" -> { prefix, num } or null.
function parseReservationRef(refName) {
  const m = String(refName ?? '').match(/^refs\/aai\/docnums\/([A-Z]+(?:-[A-Z]+)*)-(\d{1,5})$/);
  if (!m) return null;
  return { prefix: m[1], num: parseInt(m[2], 10) };
}

function hasOrigin(root) {
  const remotes = git(root, ['remote']);
  return !!(remotes && remotes.split('\n').includes('origin'));
}

// Numbers for `prefix`, scanned across ALL governed dirs (coupled-family
// members may not share the drafted doc's own directory) — local tree ∪ base
// ref tree.
function numbersForPrefixAllDirs(root, baseSha, prefix) {
  const nums = new Set();
  for (const dir of GOVERNED_DIRS) {
    for (const n of baseRefNumbers(root, baseSha, dir, prefix).keys()) nums.add(n);
    for (const n of localNumbers(root, dir, prefix).keys()) nums.add(n);
  }
  return nums;
}

// D3(b): numbers taken on ALL fetched `origin/*` branch trees, for `prefix`
// (any governed dir). Caller is responsible for a prior best-effort
// `git fetch origin` (done once per runAllocate/runGuard call, not per draft).
//
// intake-allocator-speed: the listing is read through `git cat-file` batches
// (one process per tree depth, not one `ls-tree` per branch and directory —
// 493 branches x 5 dirs was ~2465 Git processes, minutes on Windows). The
// basenames are exactly the entries `ls-tree -r --name-only` lists (every
// non-tree entry, recursively). They are cached per root for the process:
// the origin/* refs do not move between the per-prefix calls of one run. Any
// batch failure falls back to the per-ref `ls-tree` listing.
const originBranchBasenameCache = new Map();

function originBranchNumbersAllDirs(root, prefix) {
  const nums = new Set();
  for (const base of originBranchBasenames(root)) {
    if (prefixFromBasename(base) === prefix) {
      const n = numberFromBasename(base);
      if (n != null) nums.add(n);
    }
  }
  return nums;
}

function originBranchBasenames(root) {
  if (originBranchBasenameCache.has(root)) return originBranchBasenameCache.get(root);
  const refs = git(root, ['for-each-ref', '--format=%(refname)', 'refs/remotes/origin']);
  const refList = refs ? refs.split('\n').filter(Boolean) : [];
  let names = refList.length ? batchTreeBasenames(root, refList.flatMap((ref) => GOVERNED_DIRS.map((dir) => `${ref}:docs/${dir}`))) : new Set();
  if (names === null) {
    names = new Set();
    for (const ref of refList) {
      for (const dir of GOVERNED_DIRS) {
        const listing = git(root, ['ls-tree', '-r', '--name-only', ref, '--', `docs/${dir}`]);
        if (!listing) continue;
        for (const line of listing.split('\n')) if (line) names.add(path.basename(line));
      }
    }
  }
  originBranchBasenameCache.set(root, names);
  return names;
}

const CAT_FILE_CHUNK = 400;

function catFile(root, mode, lines) {
  try {
    return execFileSync('git', ['cat-file', mode], { cwd: root, input: `${lines.join('\n')}\n`, stdio: ['pipe', 'pipe', 'ignore'], maxBuffer: 1024 * 1024 * 1024 });
  } catch {
    return null;
  }
}

// Every non-tree entry name under the given `<rev>:<path>` trees, recursively.
// Returns null when Git cannot answer (caller falls back to ls-tree).
function batchTreeBasenames(root, specs) {
  const check = catFile(root, '--batch-check', specs);
  if (check == null) return null;
  let pending = [];
  for (const line of check.toString('utf8').split('\n')) {
    const m = line.match(/^([0-9a-f]{40}|[0-9a-f]{64}) (\w+) \d+$/);
    if (m && m[2] === 'tree') pending.push(m[1]);
  }
  const names = new Set();
  const seen = new Set();
  while (pending.length) {
    const unique = [...new Set(pending)].filter((oid) => !seen.has(oid));
    unique.forEach((oid) => seen.add(oid));
    pending = [];
    for (let i = 0; i < unique.length; i += CAT_FILE_CHUNK) {
      const out = catFile(root, '--batch', unique.slice(i, i + CAT_FILE_CHUNK));
      if (out == null) return null;
      if (!parseTreeBatch(out, names, pending)) return null;
    }
  }
  return names;
}

// Parse `git cat-file --batch` output of tree objects: per object a header
// "<oid> tree <size>\n", <size> bytes of entries "<mode> <name>\0<raw oid>",
// then "\n". Subtrees are queued; every other entry name is collected.
function parseTreeBatch(buf, names, subtrees) {
  let pos = 0;
  while (pos < buf.length) {
    const nl = buf.indexOf(0x0a, pos);
    if (nl < 0) return false;
    const m = buf.toString('utf8', pos, nl).match(/^([0-9a-f]{40}|[0-9a-f]{64}) (\w+) (\d+)$/);
    if (!m) return false;
    const rawLen = m[1].length / 2;
    const start = nl + 1;
    const end = start + Number(m[3]);
    if (end > buf.length) return false;
    if (m[2] === 'tree') {
      let p = start;
      while (p < end) {
        const sp = buf.indexOf(0x20, p);
        const nul = buf.indexOf(0x00, sp);
        if (sp < 0 || nul < 0 || nul + 1 + rawLen > end) return false;
        const mode = buf.toString('utf8', p, sp);
        const name = buf.toString('utf8', sp + 1, nul);
        const oid = buf.toString('hex', nul + 1, nul + 1 + rawLen);
        // Octal type bits, so a zero-padded "040000" tree mode (written by
        // old tools) is still recursed, as ls-tree -r does.
        if ((parseInt(mode, 8) & 0o170000) === 0o040000) subtrees.push(oid);
        else names.add(name);
        p = nul + 1 + rawLen;
      }
    }
    pos = end + 1;
  }
  return true;
}

// D3(c): numbers claimed by reservation refs in `remote`, for `prefix`. A
// live `git ls-remote` call (no prior fetch needed). On failure, when an
// `origin` remote IS configured, this is a genuine degrade: fall back to any
// locally-known `refs/aai/docnums/*` and report (never silent). No `origin`
// configured at all is the ordinary D9 back-compat path — no warning.
function reservationRefNumbers(root, remote, prefix) {
  const nums = new Set();
  const out = git(root, ['ls-remote', remote, `refs/aai/docnums/${prefix}-*`]);
  if (out != null) {
    if (out !== '') {
      for (const line of out.split('\n')) {
        const refName = line.split(/\s+/)[1];
        const parsed = refName && parseReservationRef(refName);
        if (parsed && parsed.prefix === prefix) nums.add(parsed.num);
      }
    }
    return nums;
  }
  if (hasOrigin(root)) {
    console.error(`WARNING: git ls-remote ${remote} unreachable — degrading refs/aai/docnums/${prefix}-* scan to locally-known refs (D3c)`);
    const local = git(root, ['for-each-ref', '--format=%(refname)', 'refs/aai/docnums']);
    if (local) {
      for (const line of local.split('\n')) {
        const parsed = parseReservationRef(line);
        if (parsed && parsed.prefix === prefix) nums.add(parsed.num);
      }
    }
  }
  return nums;
}

// Git's well-known empty-tree object — valid in every repository without
// needing to be written first (`git commit-tree <empty-tree> -m ...` always
// succeeds, even in a brand-new repo with zero commits).
const EMPTY_TREE_SHA = '4b825dc642cb6eb9a060e54bf8d69288fbee4904';

// F1 remediation (post-implementation validation defect): a ref pointing at
// the SAME sha as the pusher's HEAD is the COMMON case (two clones sharing
// an unmodified base commit), and it makes
// `--force-with-lease=<ref>:<expect-absent>` a silent "Everything
// up-to-date" no-op — git only evaluates the lease when the push would
// actually MOVE the ref. Pushing a per-attempt, globally-unique dangling
// commit (empty tree + a random nonce message) instead of HEAD guarantees
// the pushed object can never coincide with whatever a peer already pushed,
// so ANY pre-existing ref is a genuine update the lease evaluates and (when
// the ref truly pre-exists) rejects. Ref CONTENT is irrelevant (D1: ref
// EXISTENCE is the semaphore) — only the sha's uniqueness matters. Returns
// null on failure (extremely unlikely: commit-tree has no network I/O).
function createReservationCommit(root) {
  const nonce = `${process.pid}-${Date.now()}-${crypto.randomBytes(8).toString('hex')}`;
  try {
    return execFileSync('git', ['commit-tree', EMPTY_TREE_SHA, '-m', `aai-docnum-reservation ${nonce}`],
      { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
  } catch {
    return null;
  }
}

// D2: one create-only atomic push of `refNames` (>1 for a coupled family).
// `--force-with-lease=<ref>:` (empty expected value) requires each ref be
// ABSENT; `--atomic` makes the set all-or-nothing. Returns { ok: true } on
// success, { ok:false, collision:true } on a create-only rejection (retry-
// worthy), or { ok:false, collision:false, error } for any other failure
// (D4 provisional-fallback territory).
function pushReservation(root, remote, refNames) {
  const sha = createReservationCommit(root);
  if (!sha) {
    return { ok: false, collision: false, error: 'failed to create a reservation commit object (git commit-tree)' };
  }
  const leases = refNames.map(createOnlyLease);
  const refspecs = refNames.map((r) => `${sha}:${r}`);
  const r = runNetworkGit(root, ['push', ...(refNames.length > 1 ? ['--atomic'] : []), ...leases, remote, ...refspecs]);
  if (r.ok) return { ok: true };
  if (!r.timedOut && !/stale info/i.test(r.out)) return { ok: false, collision: false, cause: classifyPushFailure(r), error: describePushFailure(r.out) };
  const states = reconcileRefs(root, remote, refNames, sha);
  if (states.every((s) => s.state === 'owned')) return { ok: true };
  const collision = states.every((s) => s.state === 'foreign' || s.state === 'absent') && states.some((s) => s.state === 'foreign');
  return { ok: false, collision, cause: classifyPushFailure(r), error: recoveryFailure(r, states) };
}

// --- Azure Repos transport (spec-azure-rejects-doc-number-reservation-push) ---

const AZURE_PUSH_FLAGS = [];
const LFS_ADVISORY = /^\s*(?:Locking support detected on remote\b.*|Remote \S+ does not support the Git LFS locking API\b.*|\$ git config lfs\..*\.locksverify (?:true|false))\s*$/;
const URL_USERINFO = /([a-zA-Z][a-zA-Z0-9+.-]*:\/\/)[^\s/'"]*@/g;
const LFS_OMITTED_NOTE = '(git-lfs locking advisory omitted: it is not the rejection reason)';

// 'azure-sequential' only when `remote` is origin and the shared platform
// resolution answers azure; 'default' for everything else. Memoized per root.
const transportCache = new Map();
export function reservationTransportFor(root, remote) {
  if (remote !== 'origin') return 'default';
  const key = path.resolve(root);
  if (transportCache.has(key)) return transportCache.get(key);
  let transport = 'default';
  if (platformAdapter) {
    const { platform } = platformAdapter.resolvePlatform({ repoRoot: key });
    if (platform === 'azure') transport = 'azure-sequential';
  } else {
    console.error(`NOTE: platform detection unavailable (${platformAdapterError}) — using the default reservation transport`);
  }
  transportCache.set(key, transport);
  return transport;
}

// The push output as the operator should read it: every line verbatim except
// the git-lfs locking advisory (named, not shown), with URL userinfo masked.
export function describePushFailure(output) {
  const kept = [];
  let omitted = false;
  for (const line of String(output ?? '').split(/\r?\n/)) {
    if (LFS_ADVISORY.test(line)) {
      omitted = true;
      continue;
    }
    kept.push(line.replace(URL_USERINFO, '$1'));
  }
  const text = kept.join('\n').trim();
  if (!omitted) return text;
  return text ? `${text}\n${LFS_OMITTED_NOTE}` : LFS_OMITTED_NOTE;
}

// Why a push failed, from Git's own output (its language is fixed in
// runNetworkGit). Every pattern matches a whole-line start that Git, curl or ssh
// writes. A `remote:` line is free text of the server and counts only with a
// known refusal of the account. No match, or two causes: unknown, never a guess.
const HTTP_FAILURE = "^(?:fatal: unable to access '.*': |error: RPC failed; (?:HTTP \\d+ )?curl \\d+ )";
const PUSH_CAUSES = {
  unsupported: [/^fatal: the receiving end does not support --atomic push$/],
  permission: [
    /^remote:.*\bTF401027\b/,
    /^(?:remote: |ERROR: )Permission to \S+ denied to /,
    /^(?:remote: )?error: insufficient permission for adding an object to repository database/,
    /^(?:\S+@\S+: )?Permission denied \([a-z,-]+\)\.$/,
    /^fatal: Authentication failed for /,
    /^fatal: could not read (?:Username|Password) for /,
    new RegExp(`${HTTP_FAILURE}The requested URL returned error: 40[13]\\b`),
  ],
  connection: [
    new RegExp(`${HTTP_FAILURE}(?:Could not resolve (?:host|proxy)|Failed to connect to|Couldn't connect to server|Connection timed out|Operation timed out|Recv failure|CONNECT tunnel failed)`),
    /^ssh: (?:connect to host \S+ port \d+|Could not resolve hostname)/,
    /^fatal: (?:unable to connect to|Unable to look up) /,
  ],
};
export function classifyPushFailure(r) {
  if (r.timedOut) return 'timeout';
  const lines = String(r.out ?? '').split(/\r?\n/).map((l) => l.trimEnd());
  const causes = Object.keys(PUSH_CAUSES).filter((c) => PUSH_CAUSES[c].some((re) => lines.some((l) => re.test(l))));
  return causes.length === 1 ? causes[0] : 'unknown';
}

const createOnlyLease = (ref) => `--force-with-lease=${ref}:`;

// One deadline per network operation, never applied to local Git plumbing.
const NETWORK_TIMEOUT_DEFAULT_MS = 30000;
const rawNetworkTimeout = process.env.AAI_DOCNUM_NETWORK_TIMEOUT_MS;
const networkTimeoutValid = rawNetworkTimeout === undefined || (/^\d+$/.test(rawNetworkTimeout) && Number.isSafeInteger(Number(rawNetworkTimeout)) && Number(rawNetworkTimeout) >= 1 && Number(rawNetworkTimeout) <= 300000);
const networkTimeoutMs = networkTimeoutValid && rawNetworkTimeout !== undefined ? Number(rawNetworkTimeout) : NETWORK_TIMEOUT_DEFAULT_MS;
if (!networkTimeoutValid) console.error('WARNING: invalid AAI_DOCNUM_NETWORK_TIMEOUT_MS; using 30000 ms (integer 1..300000 required)');

function runNetworkGit(root, args) {
  // The text of a push is read (collision, cause), so Git must not translate it.
  const env = args[0] === 'push' ? { ...process.env, LC_ALL: 'C' } : process.env;
  try {
    const out = execFileSync('git', args, { cwd: root, env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], timeout: networkTimeoutMs, killSignal: 'SIGKILL' });
    return { ok: true, out };
  } catch (e) {
    const timedOut = e.code === 'ETIMEDOUT';
    // Never use e.message: it embeds the full command, including remote credentials.
    const out = `${e.stdout ?? ''}${e.stderr ?? ''}`.trim();
    const reason = describePushFailure(out);
    const summary = timedOut ? `network Git ${args[0]} timed out after ${networkTimeoutMs} ms` : `network Git ${args[0]} failed`;
    return { ok: false, timedOut, out: timedOut ? `${summary}${reason ? `; ${reason}` : ''}` : reason || summary };
  }
}

const PUSH_ADVICE = {
  unsupported: ['unsupported — the server cannot create several refs in one all-or-nothing push',
    'repeating the command alone cannot help. On Azure DevOps set "platform: azure" in docs/ai/pr-config.yaml; on another server remove this pair from coupled_families in docs/ai/docs-audit.yaml'],
  permission: ['permission — the server did not accept this account or sign-in',
    'sign in to origin with an account that may create refs/aai/docnums/*, or ask its administrator for that right'],
  connection: ['connection — origin could not be reached',
    'check the network, VPN or proxy and the address shown by "git remote get-url --push origin"'],
  timeout: [`connection — no answer within ${networkTimeoutMs} ms`,
    'check the network, VPN or proxy; if the server is only slow, raise AAI_DOCNUM_NETWORK_TIMEOUT_MS (at most 300000)'],
  unknown: ['unknown — Git reported something this tool does not recognise', "fix what Git's text names"],
};

// The lines under both reservation warnings: operation, cause, Git's text, next step.
function explainReservationFailure(root, refNames, res, rel) {
  const [cause, advice] = PUSH_ADVICE[res.cause ?? 'unknown'];
  const how = refNames.length < 2 ? ''
    : reservationTransportFor(root, 'origin') === 'azure-sequential' ? ', one push each' : ' in one push, all or none';
  return [
    `  operation: create ${refNames.join(' and ')} on origin${how}`,
    `  cause: ${cause}`,
    `  Git's text: ${res.error || '(none)'}`,
    `  next step: ${advice}. Then complete the number: node .aai/scripts/allocate-doc-number.mjs --reserve --path ${rel}`,
  ].join('\n');
}

// A successful exact-ref query's omitted refs are absent. Malformed, duplicate,
// unexpected or failed output invalidates the entire snapshot, including absence.
function reconcileRefs(root, remote, refs, sha) {
  // A configured pushurl may differ from the fetch URL; inspect the endpoint
  // that received the claim, not a possibly unrelated fetch remote.
  const configured = git(root, ['remote', 'get-url', '--push', '--all', remote]);
  // Literal URLs/paths are legal remote arguments too. A named remote without
  // pushurl resolves to its ordinary URL through get-url --push --all.
  const endpoints = [...new Set(configured ? configured.split(/\r?\n/).filter(Boolean) : [remote])];
  const snapshots = endpoints.map((endpoint) => reconcileEndpoint(root, endpoint, refs, sha));
  return refs.map((ref, i) => {
    const states = snapshots.map((snapshot) => snapshot[i].state);
    const state = states.every((s) => s === 'owned') ? 'owned'
      : states.every((s) => s === 'absent') ? 'absent'
      : states.some((s) => s === 'inconclusive') ? 'inconclusive'
      : states.every((s) => s === 'foreign' || s === 'absent') ? 'foreign'
      : 'mixed';
    return { ref, state };
  });
}

// Each destination gets its own deadline and independently validated snapshot.
// Never include destination URLs in recovery diagnostics (they may carry auth).
function reconcileEndpoint(root, endpoint, refs, sha) {
  const r = runNetworkGit(root, ['ls-remote', '--refs', endpoint, ...refs]);
  const found = new Map();
  let valid = r.ok;
  for (const line of r.out.trim().split(/\r?\n/).filter(Boolean)) {
    const m = line.match(/^([a-f0-9]{40}|[a-f0-9]{64})\s+(refs\/\S+)$/);
    if (!m || !refs.includes(m[2]) || found.has(m[2])) { valid = false; break; }
    found.set(m[2], m[1]);
  }
  return refs.map((ref) => ({ ref, state: !valid ? 'inconclusive' : !found.has(ref) ? 'absent' : found.get(ref) === sha ? 'owned' : 'foreign' }));
}

function recoveryFailure(r, states) {
  return `${describePushFailure(r.out)}; remote reservation state: ${states.map((s) => `${s.ref}: ${s.state}`).join(', ')}`;
}

// Delete newest first, only after an exact SHA check and with the same SHA lease.
function releaseClaims(root, remote, sha, claimed) {
  const failures = [];
  for (const ref of claimed.slice().reverse()) {
    let state = reconcileRefs(root, remote, [ref], sha)[0].state;
    if (state === 'absent') continue;
    if (state !== 'owned') {
      failures.push(`could not release ${ref}: ${state} ownership; no delete attempted`);
      continue;
    }
    const r = runNetworkGit(root, ['push', `--force-with-lease=${ref}:${sha}`, remote, `:${ref}`]);
    if (r.ok) continue;
    state = reconcileRefs(root, remote, [ref], sha)[0].state;
    if (state !== 'absent') failures.push(`could not release ${ref}: ${state}${state === 'owned' ? ' (unreleased orphan)' : ''}; ${describePushFailure(r.out)}`);
  }
  return failures;
}

// Same result contract as pushReservation(), without `--atomic`: one
// create-only push per ref in sorted order, so racing clones contend on the
// same first ref and the loser holds nothing.
function pushReservationSequential(root, remote, refNames) {
  const sha = createReservationCommit(root);
  if (!sha) {
    return { ok: false, collision: false, error: 'failed to create a reservation commit object (git commit-tree)' };
  }
  const claimed = [];
  for (const ref of [...refNames].sort()) {
    const lease = createOnlyLease(ref);
    const r = runNetworkGit(root, ['push', ...AZURE_PUSH_FLAGS, lease, remote, `${sha}:${ref}`]);
    if (r.ok) {
      claimed.push(ref);
      continue;
    }
    const states = reconcileRefs(root, remote, [ref], sha);
    const state = states[0].state;
    if (state === 'owned') {
      claimed.push(ref);
      continue;
    }
    const released = releaseClaims(root, remote, sha, claimed);
    const collision = state === 'foreign' && released.length === 0;
    return { ok: false, collision, cause: classifyPushFailure(r), error: [recoveryFailure(r, states), ...released].join('\n') };
  }
  return { ok: true };
}

function reservationPush(root, remote, refNames) {
  if (reservationTransportFor(root, remote) === 'azure-sequential') return pushReservationSequential(root, remote, refNames);
  return pushReservation(root, remote, refNames);
}

// D2/D8: attempt to reserve `startNumber` for every member (a singleton for
// the uncoupled case, D7's full group otherwise), retrying the NEXT number on
// a create-only rejection up to `capAttempts` (default 50). Exported for
// direct unit testing of the atomic/retry primitive (TEST-002, TEST-010) and
// used internally by runAllocate/runReserveCompletion.
export function reserveAtomic(root, remote, members, startNumber, capAttempts = 50) {
  let n = startNumber;
  for (let attempt = 0; attempt < capAttempts; attempt += 1) {
    const refNames = members.map((m) => reservationRef(displayId(m.prefix, n, m.width)));
    const res = reservationPush(root, remote, refNames);
    if (res.ok) return { ok: true, number: n, refNames };
    if (!res.collision) return { ok: false, collision: false, number: n, refNames, cause: res.cause, error: res.error };
    n += 1;
  }
  return { ok: false, exhausted: true, number: n };
}

// D4: stamp `number_reserved: false` (provisional marker), inserted right
// after `number:` when present (it always is by the time GREEN calls this —
// stampNumber runs first), else after `id:`. EOL-agnostic, same discipline
// as stampNumber.
export function stampProvisionalMarker(content) {
  const open = content.match(/^---(\r?\n)/);
  if (!open) return null;
  const eol = open[1];
  const fmEnd = content.indexOf(`${eol}---`, open[0].length);
  if (fmEnd < 0) return null;
  const head = content.slice(0, fmEnd);
  const rest = content.slice(fmEnd);
  if (/(\r?\n)[ \t]*number_reserved:[^\r\n]*/.test(head)) {
    return head.replace(/((\r?\n)[ \t]*number_reserved:)[^\r\n]*/, `$1 false`) + rest;
  }
  if (/(\r?\n)[ \t]*number:[^\r\n]*/.test(head)) {
    return head.replace(/(\r?\n[ \t]*number:[^\r\n]*)/, `$1${eol}number_reserved: false`) + rest;
  }
  if (/(\r?\n)[ \t]*id:[^\r\n]*/.test(head)) {
    return head.replace(/(\r?\n[ \t]*id:[^\r\n]*)/, `$1${eol}number_reserved: false`) + rest;
  }
  return null;
}

// D4 completion: remove the `number_reserved:` line entirely (confirmed).
export function removeProvisionalMarker(content) {
  const open = content.match(/^---(\r?\n)/);
  if (!open) return null;
  const eol = open[1];
  const fmEnd = content.indexOf(`${eol}---`, open[0].length);
  if (fmEnd < 0) return null;
  const head = content.slice(0, fmEnd);
  const rest = content.slice(fmEnd);
  const lineRe = new RegExp(`${eol}[ \\t]*number_reserved:[^\r\n]*`);
  if (!lineRe.test(head)) return null;
  return head.replace(lineRe, '') + rest;
}

// --- git plumbing ------------------------------------------------------------

function git(root, args, { allowFail = true } = {}) {
  try {
    if (['push', 'fetch', 'ls-remote'].includes(args[0])) {
      const r = runNetworkGit(root, args);
      if (!r.ok) { if (allowFail) return null; throw new Error(r.out); }
      return r.out.trim();
    }
    return execFileSync('git', args, { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  } catch (e) {
    if (allowFail) return null;
    throw e;
  }
}

// Doc numbers live in branch trees and refs/aai/docnums, never in tags or
// submodules: every allocator fetch skips both.
const FETCH_FLAGS = ['--no-tags', '--no-recurse-submodules'];

// Best-effort fetch (when base ref is <remote>/<branch>), then resolve to a
// commit SHA. Returns null when the ref is unreachable (offline / bad ref).
function resolveBaseRef(root, baseRef) {
  const slash = baseRef.indexOf('/');
  if (slash > 0) {
    const remote = baseRef.slice(0, slash);
    const branch = baseRef.slice(slash + 1);
    git(root, ['fetch', ...FETCH_FLAGS, remote, branch]); // best-effort; ignore failure
  }
  return git(root, ['rev-parse', '--verify', `${baseRef}^{commit}`]);
}

// Numbers for a given prefix present under docs/<dir> ON the base ref (read via
// git, NEVER the working tree). Union with locally-numbered-but-unmerged docs.
// Both return Map<number, digit-width> so allocation can inherit the type's
// existing zero-padding convention (ISSUE per-type-digit-width). Map.has(n)
// keeps the previous Set-style membership checks working.
function baseRefNumbers(root, baseRef, dir, prefix) {
  const nums = new Map();
  const listing = git(root, ['ls-tree', '-r', '--name-only', baseRef, '--', `docs/${dir}`]);
  if (listing) {
    for (const line of listing.split('\n')) {
      const base = path.basename(line);
      if (prefixFromBasename(base) === prefix) {
        const n = numberFromBasename(base);
        if (n != null) nums.set(n, numberWidthFromBasename(base));
      }
    }
  }
  return nums;
}

function localNumbers(root, dir, prefix) {
  const nums = new Map();
  const abs = path.join(root, 'docs', dir);
  if (!fs.existsSync(abs)) return nums;
  for (const f of fs.readdirSync(abs)) {
    if (!f.endsWith('.md')) continue;
    if (prefixFromBasename(f) === prefix) {
      const n = numberFromBasename(f);
      if (n != null) nums.set(n, numberWidthFromBasename(f));
    }
  }
  return nums;
}

// --- draft selection ---------------------------------------------------------

function isDraftBasename(base) {
  return /-DRAFT-/.test(base);
}

// True when `root` is inside a git work tree.
function isGitWorkTree(root) {
  return git(root, ['rev-parse', '--is-inside-work-tree']) === 'true';
}

// Governed doc files to evaluate for the guards (SPEC-0015 D6: the STAGED/MERGED
// tree). Inside a git work tree we enumerate the git-tracked + staged-add set via
// `git ls-files` so purely-untracked local drafts never trip the guard; content
// is still read from the working tree. Not a git repo -> fs walk (degrade-and-report).
function guardDocFiles(root) {
  if (isGitWorkTree(root)) {
    const specs = GOVERNED_DIRS.map((d) => `docs/${d}`);
    const listing = git(root, ['ls-files', '--', ...specs]);
    const files = [];
    if (listing) {
      for (const line of listing.split('\n')) {
        if (line.endsWith('.md')) files.push(line);
      }
    }
    return files;
  }
  const files = [];
  for (const dir of GOVERNED_DIRS) {
    const abs = path.join(root, 'docs', dir);
    if (!fs.existsSync(abs)) continue;
    for (const f of fs.readdirSync(abs)) {
      if (f.endsWith('.md')) files.push(`docs/${dir}/${f}`);
    }
  }
  return files;
}

function findAllDrafts(root) {
  const out = [];
  for (const dir of GOVERNED_DIRS) {
    const abs = path.join(root, 'docs', dir);
    if (!fs.existsSync(abs)) continue;
    for (const f of fs.readdirSync(abs)) {
      if (f.endsWith('.md') && isDraftBasename(f)) out.push(`docs/${dir}/${f}`);
    }
  }
  return out.sort();
}

// True when repo-relative `rel` falls under an EXCLUDED_TREES prefix
// (exact match or a path segment boundary — a prefix never matches a
// same-named sibling, e.g. "docs/ai/reports" does not exclude
// "docs/ai/reports-extra").
export function isExcludedTree(rel) {
  return EXCLUDED_TREES.some((ex) => rel === ex || rel.startsWith(`${ex}/`));
}

// True when repo-relative `rel` is an EXCLUDED_CODE_PATHS entry (exact file or
// under one as a path-segment prefix) — the code-pass analogue of
// isExcludedTree. Exported to anchor the byte-identity exclusion tests.
export function isExcludedCodePath(rel) {
  return EXCLUDED_CODE_PATHS.some((ex) => rel === ex || rel.startsWith(`${ex}/`));
}

// Recursive *.md collector for one REWRITE_TREES directory root. Skips any
// path under an EXCLUDED_TREES prefix; an unreadable subdirectory is
// silently skipped (not fatal, no report — allocation must not fail on a
// permissions oddity in a non-governed tree).
function walkMarkdown(absDir, relDir, out) {
  let entries;
  try {
    entries = fs.readdirSync(absDir, { withFileTypes: true });
  } catch {
    return;
  }
  for (const entry of entries) {
    const rel = `${relDir}/${entry.name}`;
    if (isExcludedTree(rel)) continue;
    const abs = path.join(absDir, entry.name);
    if (entry.isDirectory()) {
      walkMarkdown(abs, rel, out);
    } else if (entry.isFile() && entry.name.endsWith('.md')) {
      out.push(rel);
    }
  }
}

// Deduplicated repo-relative *.md paths across REWRITE_TREES, skipping
// missing roots (fs.existsSync guard — silently skipped) and any path under
// an EXCLUDED_TREES prefix; symlinked roots are rejected with a WARNING.
function collectRewriteFiles(root) {
  const seen = new Set();
  const out = [];
  for (const treeRoot of REWRITE_TREES) {
    if (isExcludedTree(treeRoot)) continue; // defensive; not expected in practice
    const abs = path.join(root, treeRoot);
    if (!fs.existsSync(abs)) continue;
    // Symlinked roots are REJECTED, never traversed (PR #164 Codex P1): a
    // vendored docs/product or README.md symlink would otherwise let the
    // rewrite escape the repository. lstat sees the link itself.
    if (fs.lstatSync(abs).isSymbolicLink()) {
      process.stderr.write(`allocate-doc-number: WARNING rewrite root ${treeRoot} is a symlink — skipped (never followed)\n`);
      continue;
    }
    if (fs.statSync(abs).isDirectory()) {
      const files = [];
      walkMarkdown(abs, treeRoot, files);
      for (const f of files) {
        if (!seen.has(f)) { seen.add(f); out.push(f); }
      }
    } else if (treeRoot.endsWith('.md') && !seen.has(treeRoot)) {
      seen.add(treeRoot);
      out.push(treeRoot);
    }
  }
  return out;
}

// Recursive source-file collector for one REWRITE_CODE_TREES root
// (allocator-header-rewrite). Skips any path under an EXCLUDED_CODE_PATHS
// prefix and only admits REWRITE_CODE_EXTS files. Dirents reflect lstat, so a
// symlink is neither isFile()/isDirectory() -> never followed (byte-safe).
// An unreadable subdirectory is skipped LOUDLY (bot-review P1): a silent skip
// would let allocation report success while stale DRAFT refs linger in the
// unreadable subtree — every skip is surfaced as a WARNING naming the path
// (no-silent-truncation discipline), without failing the allocation itself
// (numbering has already happened; the warning makes the gap actionable).
function walkCode(absDir, relDir, out) {
  let entries;
  try {
    entries = fs.readdirSync(absDir, { withFileTypes: true });
  } catch (e) {
    console.warn(`WARNING: rewrite pass skipped unreadable code subtree ${relDir} `
      + `(${e && e.code ? e.code : 'unreadable'}) — DRAFT refs inside it were NOT rewritten; `
      + 'fix permissions and re-run the allocator to complete the rewrite');
    return;
  }
  for (const entry of entries) {
    const rel = `${relDir}/${entry.name}`;
    if (isExcludedCodePath(rel)) continue;
    const abs = path.join(absDir, entry.name);
    if (entry.isDirectory()) {
      walkCode(abs, rel, out);
    } else if (entry.isFile() && REWRITE_CODE_EXTS.includes(path.extname(entry.name))) {
      out.push(rel);
    }
  }
}

// Deduplicated repo-relative source paths across REWRITE_CODE_TREES, skipping
// missing roots and any EXCLUDED_CODE_PATHS prefix; symlinked roots are
// rejected with a WARNING (never followed — same guard as collectRewriteFiles).
function collectRewriteCodeFiles(root) {
  const seen = new Set();
  const out = [];
  for (const treeRoot of REWRITE_CODE_TREES) {
    if (isExcludedCodePath(treeRoot)) continue; // defensive; not expected
    const abs = path.join(root, treeRoot);
    if (!fs.existsSync(abs)) continue;
    if (fs.lstatSync(abs).isSymbolicLink()) {
      process.stderr.write(`allocate-doc-number: WARNING code rewrite root ${treeRoot} is a symlink — skipped (never followed)\n`);
      continue;
    }
    if (fs.statSync(abs).isDirectory()) {
      const files = [];
      walkCode(abs, treeRoot, files);
      for (const f of files) {
        if (!seen.has(f)) { seen.add(f); out.push(f); }
      }
    }
  }
  return out;
}

// The REWRITE_TREES / REWRITE_CODE_TREES entry a collected file belongs to
// (longest-prefix match) — used only to group the dry-run report by tree.
function ownerTreeFor(rel) {
  let best = null;
  for (const treeRoot of [...REWRITE_TREES, ...REWRITE_CODE_TREES]) {
    if ((rel === treeRoot || rel.startsWith(`${treeRoot}/`)) && (!best || treeRoot.length > best.length)) {
      best = treeRoot;
    }
  }
  return best ?? rel;
}

// Rewrite in-repo references to the old DRAFT basename -> the new numbered
// basename across every REWRITE_TREES location (path/link references; the
// slug `id` is unchanged so cross-references keyed on `id` need no rewrite).
// Reuses the EXISTING verbatim substring matcher (content.includes guard +
// content.split(oldBase).join(newBase) + write-only-if-changed) — no new or
// boundary-aware matcher. { dryRun: true } computes and returns the planned
// per-tree change set WITHOUT writing anything (Spec-AC-04).
function rewriteReferences(root, oldBase, newBase, { dryRun = false } = {}) {
  const report = new Map(); // tree root -> changed file[]
  // Markdown committed-class trees (CHANGE-0064) + script/test source trees
  // (allocator-header-rewrite) share the exact same verbatim substring
  // substitution, guard, and write-only-if-changed idempotence.
  for (const rel of [...collectRewriteFiles(root), ...collectRewriteCodeFiles(root)]) {
    const p = path.join(root, rel);
    const content = fs.readFileSync(p, 'utf8');
    if (!content.includes(oldBase)) continue;
    const updated = content.split(oldBase).join(newBase);
    if (updated !== content) {
      if (!dryRun) fs.writeFileSync(p, updated);
      const tree = ownerTreeFor(rel);
      if (!report.has(tree)) report.set(tree, []);
      report.get(tree).push(rel);
    }
  }
  return report;
}

// Returns true only when the index was ACTUALLY regenerated, so the completion
// line can name it honestly. The previous version's catch was commented
// "degrade-and-report" and reported nothing, and the completion line prepended
// docs/INDEX.md unconditionally — so a missing or failing generator produced a
// "stage every page listed here" naming a file that had not been rewritten.
// Neither the numbering nor the move logic is touched; this is the reporting
// tail only. The shape is copied verbatim from regenerateSpecPagesBestEffort
// below, which already reports and already returns what it really did — this
// function was the one place in the file that did not follow its own sibling.
function regenerateIndex(root) {
  const gen = path.join(root, '.aai/scripts/generate-docs-index.mjs');
  if (!fs.existsSync(gen)) {
    process.stderr.write('allocate-doc-number: INFO generate-docs-index.mjs absent — docs/INDEX.md NOT regenerated\n');
    return false;
  }
  try {
    execFileSync('node', [gen], { cwd: root, stdio: 'ignore' });
    return true;
  } catch (err) {
    process.stderr.write(`allocate-doc-number: INFO docs/INDEX.md regen skipped (best-effort, non-fatal): ${err.message}\n`);
    return false;
  }
}

// The PROJECTION generators whose output embeds a spec PATH (CHANGE-0143 D2,
// survey-verified on this tree), each with the tracked pages it writes. Order
// is copied from close-work-item.mjs's regen tail (overview, then the
// USER_GUIDE rollup) so no second convention is invented; neither generator
// reads the other's output, so the order is a stability convention, not a
// dependency. factory-report and dashboard are deliberately EXCLUDED: their
// artifacts embed bare ids, never a docs/specs path, so running them here
// would add timestamp churn to every allocation commit and buy nothing.
const SPEC_PAGE_GENERATORS = [
  { gen: '.aai/scripts/generate-overview.mjs', pages: ['docs/ai/overview.html', 'docs/ai/overview-data.json'] },
  { gen: '.aai/scripts/generate-userguide-rollup.mjs', pages: ['docs/USER_GUIDE.md'] },
];

// Best-effort regen of the spec-path projections, invoked immediately after
// regenerateIndex(root) on the success path of runAllocate only. Mirrors
// close-work-item.mjs's regenerateFactoryReportBestEffort(): fs.existsSync
// guard (these are `extended`-profile generators and may be absent in a
// core-only sync -> silent skip), every throw swallowed into ONE named INFO
// stderr line, no rollback path reachable, the exit code never changed.
// Returns the pages actually regenerated, so the completion line can name
// them honestly instead of claiming a generator that never ran.
function regenerateSpecPagesBestEffort(root) {
  const regenerated = [];
  for (const { gen, pages } of SPEC_PAGE_GENERATORS) {
    try {
      const abs = path.join(root, gen);
      if (!fs.existsSync(abs)) continue;
      execFileSync('node', [abs], { cwd: root, stdio: 'ignore' });
      regenerated.push(...pages);
    } catch (err) {
      process.stderr.write(`allocate-doc-number: INFO ${path.basename(gen)} regen skipped (best-effort, non-fatal): ${err.message}\n`);
    }
  }
  return regenerated;
}

function moveFile(root, fromRel, toRel) {
  const tracked = git(root, ['ls-files', '--error-unmatch', fromRel]) !== null;
  if (tracked) {
    const ok = git(root, ['mv', fromRel, toRel]);
    if (ok !== null) return;
  }
  fs.renameSync(path.join(root, fromRel), path.join(root, toRel));
  git(root, ['add', toRel]);
}

// --- CLI ---------------------------------------------------------------------

function parseArgs(argv) {
  const opts = { path: null, type: null, baseRef: 'origin/main', all: false, backfill: false, dryRun: false, guard: false, reserve: false };
  for (let i = 0; i < argv.length; i += 1) {
    const tok = argv[i];
    switch (tok) {
      case '--path': opts.path = argv[++i]; break;
      case '--type': opts.type = argv[++i]; break;
      case '--base-ref': opts.baseRef = argv[++i]; break;
      case '--all': opts.all = true; break;
      case '--backfill': opts.backfill = true; break;
      case '--dry-run': opts.dryRun = true; break;
      case '--no-page-regen': opts.noPageRegen = true; break;
      case '--guard': opts.guard = true; break;
      case '--reserve': opts.reserve = true; break;
      case '-h': case '--help': opts.help = true; break;
      default:
        if (tok.startsWith('--')) { opts._badFlag = tok; }
        else { (opts._extra ||= []).push(tok); }
    }
  }
  return opts;
}

function die(code, msg) {
  if (msg) console.error(msg);
  process.exit(code);
}

// Governed docs on `baseSha` for prefix/dir -> Map<num, id> (frontmatter id,
// else the filename stem). Used by the D5(a) cross-branch collision predicate.
function baseRefDocIds(root, baseSha, dir, prefix) {
  const ids = new Map();
  const listing = git(root, ['ls-tree', '-r', '--name-only', baseSha, '--', `docs/${dir}`]);
  if (!listing) return ids;
  for (const line of listing.split('\n')) {
    if (!line) continue;
    const base = path.basename(line);
    if (prefixFromBasename(base) !== prefix) continue;
    const num = numberFromBasename(base);
    if (num == null) continue;
    const content = git(root, ['show', `${baseSha}:${line}`]);
    if (content == null) continue;
    const fm = parseFrontmatter(content);
    ids.set(num, fm?.id ?? path.basename(base, '.md'));
  }
  return ids;
}

// --guard: scan the working (STAGED) tree for (a) any DRAFT / number:null
// governed doc, (b) two governed docs of the same prefix resolving to the
// same TYPE-000N, (c) CHANGE-0035 D5(a) — a staged doc's TYPE-000N already
// exists on the base ref under a DIFFERENT slug id (cross-branch collision),
// and (d) D5(b) — any governed doc carrying `number_reserved: false`
// (unreserved marker). `--base-ref` (previously ignored in guard mode) now
// gates predicate (c); an unreachable base ref degrades to skipping ONLY
// that predicate, with a WARNING (D5 degrade-and-report) — (a)/(b)/(d) are
// unaffected.
function runGuard(root, opts) {
  const drafts = [];
  const byDisplay = new Map(); // "PREFIX-000N" -> [{rel, id}]
  const stagedDocs = [];       // {rel, dir, prefix, num, id}
  const markerHits = [];       // rel[] carrying number_reserved: false
  for (const rel of guardDocFiles(root)) {
    const abs = path.join(root, rel);
    if (!fs.existsSync(abs)) continue; // read content from the working tree
    const f = path.basename(rel);
    const content = fs.readFileSync(abs, 'utf8');
    const fm = parseFrontmatter(content);
    const prefix = prefixFromBasename(f);
    const fmNum = numberFromFrontmatter(fm);
    // no-DRAFT-at-merge predicate
    if (isDraftBasename(f) || (fm && 'number' in fm && fmNum == null && prefix)) {
      drafts.push(rel);
      continue;
    }
    // duplicate-number predicate
    const num = fmNum ?? numberFromBasename(f);
    const id = fm?.id ?? path.basename(f, '.md');
    if (prefix && num != null) {
      const key = displayId(prefix, num);
      if (!byDisplay.has(key)) byDisplay.set(key, []);
      byDisplay.get(key).push({ rel, id });
      stagedDocs.push({ rel, dir: path.basename(path.dirname(rel)), prefix, num, id });
    }
    // D5(b) unreserved-marker predicate
    if (fm && String(fm.number_reserved) === 'false') markerHits.push(rel);
  }
  let violations = 0;
  if (drafts.length > 0) {
    violations += drafts.length;
    console.error('GUARD FAIL (no-DRAFT-at-merge): unnumbered draft(s) present at the merge point:');
    for (const d of drafts) console.error(`  - ${d} — run /aai-pr or node .aai/scripts/allocate-doc-number.mjs`);
  }
  for (const [key, members] of byDisplay) {
    if (members.length > 1) {
      violations += 1;
      console.error(`GUARD FAIL (duplicate-number): ${members.length} docs resolve to ${key}:`);
      for (const m of members) console.error(`  - ${m.rel} (id: ${m.id})`);
    }
  }

  // D5(a) cross-branch collision
  const baseRef = opts?.baseRef ?? 'origin/main';
  const baseSha = resolveBaseRef(root, baseRef);
  if (baseSha) {
    const idsCache = new Map(); // "dir/prefix" -> Map<num,id>
    for (const doc of stagedDocs) {
      const cacheKey = `${doc.dir}/${doc.prefix}`;
      if (!idsCache.has(cacheKey)) idsCache.set(cacheKey, baseRefDocIds(root, baseSha, doc.dir, doc.prefix));
      const baseId = idsCache.get(cacheKey).get(doc.num);
      if (baseId != null && baseId !== doc.id) {
        violations += 1;
        console.error(`GUARD FAIL (cross-branch collision): ${displayId(doc.prefix, doc.num)} is staged as id "${doc.id}" (${doc.rel}) but already exists on ${baseRef} under a different id "${baseId}"`);
      }
    }
  } else {
    console.error(`WARNING: guard base ref "${baseRef}" is unreachable — skipping the cross-branch collision predicate (D5 degrade-and-report; other predicates unaffected)`);
  }

  // D5(b) unreserved marker
  if (markerHits.length > 0) {
    violations += markerHits.length;
    console.error('GUARD FAIL (unreserved marker): doc(s) carry number_reserved: false — complete the reservation before merge:');
    for (const rel of markerHits) console.error(`  - ${rel} — run node .aai/scripts/allocate-doc-number.mjs --reserve --path ${rel}`);
  }

  if (violations > 0) die(4, `Doc-numbering guard found ${violations} violation(s).`);
  console.log('Doc-numbering guard: clean (no DRAFT / number:null, no duplicate numbers, no cross-branch collision, no unreserved marker).');
}

// --backfill: stamp `number:` from the TYPE-000N filename prefix. No rename, no
// fetch. Idempotent: a doc already carrying the correct number is byte-untouched.
function runBackfill(root, opts) {
  const targets = opts.path ? [opts.path] : findNumberedDocs(root);
  let stamped = 0;
  for (const rel of targets) {
    const abs = path.join(root, rel);
    if (!fs.existsSync(abs)) die(2, `--backfill: path not found: ${rel}`);
    const base = path.basename(rel);
    const n = numberFromBasename(base);
    if (n == null) {
      if (opts.path) die(2, `--backfill: ${rel} has no TYPE-000N filename number to stamp`);
      continue;
    }
    const content = fs.readFileSync(abs, 'utf8');
    const fm = parseFrontmatter(content);
    if (numberFromFrontmatter(fm) === n) continue; // already correct — untouched
    const updated = stampNumber(content, n);
    if (updated == null) {
      if (opts.path) die(4, `--backfill: ${rel} has malformed frontmatter (cannot stamp)`);
      continue;
    }
    if (!opts.dryRun) fs.writeFileSync(abs, updated);
    stamped += 1;
    console.log(`backfill: ${rel} -> number: ${n}${opts.dryRun ? ' (dry-run)' : ''}`);
  }
  console.log(`backfill complete: ${stamped} doc(s) stamped.`);
}

function findNumberedDocs(root) {
  const out = [];
  for (const dir of GOVERNED_DIRS) {
    const abs = path.join(root, 'docs', dir);
    if (!fs.existsSync(abs)) continue;
    for (const f of fs.readdirSync(abs)) {
      if (f.endsWith('.md') && !isDraftBasename(f) && numberFromBasename(f) != null) {
        out.push(`docs/${dir}/${f}`);
      }
    }
  }
  return out;
}

// Normal allocation: number the selected DRAFT(s) from the base ref.
function runAllocate(root, opts) {
  // Selection (SPEC-0015 D3): the explicit --path, else (--all) every
  // docs/*/*-DRAFT-*.md. Neither given is a usage error — a path-less call must
  // opt into the blanket rename with --all (so it can never silently sweep in
  // out-of-scope drafts left behind by an inline run).
  let drafts;
  if (opts.path) {
    const base = path.basename(opts.path);
    if (!isDraftBasename(base)) die(2, `--path is not a DRAFT doc (needs <TYPE>-DRAFT-<slug>.md): ${opts.path}`);
    if (!fs.existsSync(path.join(root, opts.path))) die(2, `--path not found: ${opts.path}`);
    drafts = [opts.path];
  } else if (opts.all) {
    drafts = findAllDrafts(root);
    if (drafts.length === 0) {
      console.log('allocate: no DRAFT docs present — nothing to do.');
      return; // clean no-op (exit 0)
    }
  } else {
    die(2, 'nothing selected: specify --path <draft> or --all (SPEC-0015 D3). No writes.');
  }

  // Resolve the base ref (best-effort fetch + rev-parse). Unreachable -> exit 3,
  // leaving every DRAFT byte-identical (degrade-and-report).
  const baseSha = resolveBaseRef(root, opts.baseRef);
  if (!baseSha) {
    die(3, `WARNING: base ref "${opts.baseRef}" is unreachable (offline / fetch failed). No draft numbered; files left byte-identical. The no-DRAFT-at-merge guard remains the backstop.`);
  }

  // CHANGE-0035 D3(b): widen the fetch once per batch (not per draft) so
  // refs/remotes/origin/* trees are current for the union scan below.
  // Best-effort — a failure here just leaves origin/* scanning at whatever
  // was already locally known (degrade-and-report happens per-prefix below).
  // intake-allocator-speed: no tags and no submodule recursion (neither holds
  // a doc number; both can cost minutes in a monorepo). A failed or timed-out
  // fetch is named, never silent.
  if (hasOrigin(root) && git(root, ['fetch', ...FETCH_FLAGS, 'origin']) == null) {
    console.error(`WARNING: git fetch origin failed or exceeded ${networkTimeoutMs} ms — origin/* branches may be stale or partly updated; scanning what is locally known (reservation refs are still queried live)`);
  }
  const coupledGroups = readCoupledFamilies(path.join(root, 'docs/ai'));

  // Validate + plan every draft BEFORE writing anything (no partial rename).
  const plan = [];
  const claimed = new Map(); // prefix -> next running number within this batch
  const widths = new Map();  // prefix -> derived display width (stable within the batch)
  let projWidth;             // lazily-computed project-dominant width (once per batch)
  for (const rel of drafts) {
    const abs = path.join(root, rel);
    const content = fs.readFileSync(abs, 'utf8');
    const fm = parseFrontmatter(content);
    const slug = fm && fm.id ? String(fm.id).trim() : '';
    if (!slug) die(4, `GUARD FAIL: ${rel} has malformed frontmatter (no slug id). No rename performed.`);
    const base = path.basename(rel, '.md');
    const prefix = prefixFromBasename(base);
    if (!prefix) die(4, `GUARD FAIL: ${rel} filename carries no TYPE prefix. No rename performed.`);
    const dir = path.basename(path.dirname(rel));
    // union: base-ref numbers ∪ local numbers ∪ numbers already claimed in this batch
    const baseMap = baseRefNumbers(root, baseSha, dir, prefix);
    const localMap = localNumbers(root, dir, prefix);
    const nums = new Set([...baseMap.keys(), ...localMap.keys()]);
    // CHANGE-0035 D3(b)/(c)/D7: fold in origin/* branch trees, existing
    // reservation refs, and any coupled-family peers' taken numbers (union
    // over every group member — D7; a singleton [prefix] when uncoupled).
    const group = coupledGroupFor(coupledGroups, prefix);
    for (const member of group) {
      for (const n of numbersForPrefixAllDirs(root, baseSha, member)) nums.add(n);
      for (const n of originBranchNumbersAllDirs(root, member)) nums.add(n);
      for (const n of reservationRefNumbers(root, 'origin', member)) nums.add(n);
    }
    // Width follows the type's existing convention (ISSUE per-type-digit-width):
    // inherit from the highest-numbered existing doc, else the project's
    // dominant width (ISSUE project-dominant-width), else per-type defaults.
    if (projWidth === undefined) projWidth = projectDominantWidth(root, baseSha);
    const width = widths.get(prefix) ?? deriveWidth(prefix, baseMap, localMap, projWidth);
    widths.set(prefix, width);
    const start = claimed.get(prefix) ?? nextNumber(nums);
    const n = Math.max(start, nextNumber(nums));
    claimed.set(prefix, n + 1);
    // collision guard: the computed target must not already exist on the base ref.
    if (baseMap.has(n)) {
      die(4, `GUARD FAIL: computed ${displayId(prefix, n, width)} already exists on ${opts.baseRef}. No rename performed.`);
    }
    const newBase = `${displayId(prefix, n, width)}-${slug}`;
    plan.push({ rel, dir, prefix, slug, n, width, oldBase: base, newBase, newRel: `docs/${dir}/${newBase}.md` });
  }

  if (opts.dryRun) {
    for (const p of plan) {
      console.log(`${p.rel} -> ${p.newRel} (number ${p.n})`);
      const report = rewriteReferences(root, p.oldBase, p.newBase, { dryRun: true });
      for (const [tree, files] of report) {
        console.log(`  planned rewrite in ${tree}: ${files.join(', ')}`);
      }
    }
    console.log(`dry-run: ${plan.length} draft(s) would be numbered.`);
    return;
  }

  for (const p of plan) {
    // CHANGE-0035 D2: reserve BEFORE rename. Per-draft, sequential (a batch's
    // drafts each get their own atomic push — never one push across drafts).
    const group = coupledGroupFor(coupledGroups, p.prefix);
    const members = group.map((pfx) => ({ prefix: pfx, width: p.width }));
    const reserved = reserveAtomic(root, 'origin', members, p.n, 50);
    let provisional = false;
    if (reserved.ok) {
      if (reserved.number !== p.n) {
        // Retried past the plan's candidate — recompute the display id.
        p.n = reserved.number;
        p.newBase = `${displayId(p.prefix, p.n, p.width)}-${p.slug}`;
        p.newRel = `docs/${p.dir}/${p.newBase}.md`;
      }
    } else if (reserved.exhausted) {
      die(4, `GUARD FAIL: could not reserve a doc number for ${p.rel} after 50 attempts (refs/aai/docnums/${p.prefix}-* exhausted). No further writes.`);
    } else {
      // D4: non-collision push failure (offline, no permission, no origin
      // configured) -> provisional fallback. Fail-open with a visible tax,
      // never a silent collision.
      provisional = true;
      console.error(`WARNING: reservation push failed for ${displayId(p.prefix, p.n, p.width)} — allocating provisionally with number_reserved: false\n${explainReservationFailure(root, reserved.refNames, reserved, p.newRel)}`);
    }
    const abs = path.join(root, p.rel);
    const content = fs.readFileSync(abs, 'utf8');
    let stamped = stampNumber(content, p.n);
    if (stamped == null) die(4, `GUARD FAIL: ${p.rel} frontmatter could not be stamped. No further writes.`);
    if (provisional) {
      stamped = stampProvisionalMarker(stamped);
      if (stamped == null) die(4, `GUARD FAIL: ${p.rel} frontmatter could not be marked provisional. No further writes.`);
    }
    fs.writeFileSync(abs, stamped);
    moveFile(root, p.rel, p.newRel);
    rewriteReferences(root, p.oldBase, p.newBase);
    console.log(`allocated ${p.rel} -> ${p.newRel} (number ${p.n}, id ${p.slug}${provisional ? ', number_reserved: false' : ''})`);
  }
  if (opts.noPageRegen) {
    console.log(`allocate complete: ${plan.length} draft(s) numbered; pages not regenerated (--no-page-regen: the caller regenerates them).`);
    return;
  }
  const indexRegenerated = regenerateIndex(root);
  const regenerated = [
    ...(indexRegenerated ? ['docs/INDEX.md'] : []),
    ...regenerateSpecPagesBestEffort(root),
  ];
  if (regenerated.length > 0) {
    console.log(`allocate complete: ${plan.length} draft(s) numbered; regenerated ${regenerated.join(', ')} — stage every page listed here.`);
  } else {
    // Copilot on PR #284: with every generator absent the old line read
    // "regenerated  — stage every page listed here", an instruction with an
    // empty subject. Say the true thing instead.
    console.log(`allocate complete: ${plan.length} draft(s) numbered; NO pages regenerated (no generator ran) — nothing extra to stage.`);
  }
}

// --reserve: complete a provisional (D4) reservation for an already-numbered
// doc. Re-attempts the SAME create-only push (no retry — the number is
// already committed to the filename/frontmatter); success removes the
// marker, an already-taken ref exits 4 naming the potential collision
// (operator renumbers via re-allocation), any other failure leaves the doc
// provisional with a WARNING (still exit 0 — never silent, never a false
// success).
function runReserveCompletion(root, opts) {
  if (!opts.path) die(2, '--reserve requires --path <numbered-doc>');
  const rel = opts.path;
  const abs = path.join(root, rel);
  if (!fs.existsSync(abs)) die(2, `--reserve: path not found: ${rel}`);
  const content = fs.readFileSync(abs, 'utf8');
  const fm = parseFrontmatter(content);
  if (!fm || String(fm.number_reserved) !== 'false') {
    die(2, `--reserve: ${rel} carries no number_reserved: false marker to complete`);
  }
  const base = path.basename(rel, '.md');
  const prefix = prefixFromBasename(base);
  const num = numberFromFrontmatter(fm) ?? numberFromBasename(base);
  if (!prefix || num == null) die(4, `--reserve: ${rel} carries no resolvable TYPE-NNNN (malformed). No writes.`);
  const width = numberWidthFromBasename(base) ?? 4;
  const coupledGroups = readCoupledFamilies(path.join(root, 'docs/ai'));
  const group = coupledGroupFor(coupledGroups, prefix);
  const members = group.map((pfx) => ({ prefix: pfx, width }));
  const refNames = members.map((m) => reservationRef(displayId(m.prefix, num, m.width)));
  const res = reservationPush(root, 'origin', refNames);
  if (res.ok) {
    const updated = removeProvisionalMarker(content);
    if (updated == null) die(4, `--reserve: ${rel} frontmatter could not be updated. No writes.`);
    fs.writeFileSync(abs, updated);
    console.log(`reserve complete: ${rel} -> number_reserved marker removed (${refNames.join(', ')})`);
    return;
  }
  if (res.collision) {
    die(4, `--reserve: ${refNames.join(', ')} already exists — potential collision for ${rel} (${displayId(prefix, num, width)}). Re-run allocation to renumber (operator decision).`);
  }
  console.error(`WARNING: --reserve: push still failing for a non-collision reason — ${rel} remains provisional (number_reserved: false)\n${explainReservationFailure(root, refNames, res, rel)}`);
}

const USAGE = 'Usage: allocate-doc-number.mjs [--path <draft>] [--type <t>] [--base-ref <ref>] [--all] [--backfill] [--dry-run] [--guard] [--reserve] [--no-page-regen]';

function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.help) {
    console.log(USAGE);
    process.exit(0);
  }
  if (opts._badFlag) die(2, `unknown flag "${opts._badFlag}"`);
  if (opts._extra && opts._extra.length) {
    die(2, `unexpected positional argument(s): ${opts._extra.join(' ')}\n${USAGE}`);
  }
  if (opts.type != null) { try { resolveType(opts.type); } catch (e) { die(2, e.message); } }
  const root = process.cwd();
  if (opts.guard) return runGuard(root, opts);
  if (!opts.dryRun && !opts.backfill) timeStep('numbering', { tool: 'allocate-doc-number.mjs', refused: [3, 4] });
  if (opts.reserve) return runReserveCompletion(root, opts);
  if (opts.backfill) return runBackfill(root, opts);
  return runAllocate(root, opts);
}

const realOrResolve = (p) => { try { return fs.realpathSync(p); } catch { return path.resolve(p); } };
if (process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url))) {
  main();
}

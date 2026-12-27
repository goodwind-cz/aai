#!/usr/bin/env node
// spec-amend.mjs — post-freeze spec amendments get a DRAINABLE outflow
// (CHANGE unsigned-spec-amendment-has-no-outflow /
//  SPEC spec-unsigned-spec-amendment-has-no-outflow).
//
// PURPOSE
//   When an autonomous ride outgrows its frozen spec, the house convention is
//   additive-with-disclosure: amend the spec, append a `type: spec_amendment`
//   record, and say plainly that no owner sign-off was obtained. That
//   disclosure had no outflow. It landed in an append-only ledger no role is
//   obliged to read, set no `human_input`, filed no follow-up and entered no
//   queue — so a HITL gate was discharged by self-disclosure. Nine such
//   amendments across five specs stood unsigned when this script was written.
//
//   This script gives the disclosure a terminus, WITHOUT giving an autonomous
//   ride a new way to strand itself:
//
//     a fail-OPEN writer that co-creates, plus a fail-CLOSED detector at a gate
//
//   `add` never refuses an amendment for want of a tracked item — it
//   MANUFACTURES the tracked item in the same invocation. So after any
//   successful `add --signoff none` a follow-up naming the spec and the
//   sign-off still owed provably exists, satisfied by CONSTRUCTION rather than
//   by a refusal path that could halt a remediation round. The only non-zero
//   exits on `add` are usage errors — defects in the invocation, never states
//   of the world the ride cannot fix.
//
//   `list --strict` is the other half: it exits 1 when any amendment on the
//   ledger is untracked or unclassified. That is wired at the PR/close gate,
//   where stopping costs a re-run and not a stranded ride.
//
// THE FORMAT TRAP (why every query here parses JSON per line)
//   Measured on the live ledger at be0c8ed:
//     /usr/bin/grep -c '"type":"spec_amendment"' docs/ai/decisions.jsonl -> 4
//     JSON.parse per line                                                -> 10
//   Six of the ten records serialize the key WITH a space
//   (`"type": "spec_amendment"`). A grep-based query under-reports this
//   population by 60%. Nothing in this file may match the ledger by text.
//
// THE HEADING IS NOT A LOCATOR EITHER
//   SPEC-0164 carries three of the nine unsigned amendments and has no
//   `## Amendment` heading at all — it records them as inline `CORRECTED
//   post-freeze (…, amendment item N)` annotations. Heading text cannot
//   classify what heading text does not exist. The classifier is the
//   `owner_signoff` key, and nothing else.
//
// THREE BUCKETS, NOT TWO (D3)
//   owner_signoff === true   -> signed
//   owner_signoff === false  -> unsigned-tracked | unsigned-untracked
//   key absent, no overlay   -> unclassified
//
//   `unclassified` is a distinct bucket ON PURPOSE. Reading an absent field as
//   "unsigned" is a guess; reading it as "signed" is exactly how the one
//   genuinely owner-signed amendment on this ledger got laundered into a
//   precedent chain for unsigned ones (named, with its authority record, in
//   .aai/system/AUTONOMOUS_LOOP.md section 6a — the convention's only
//   statement, and the only file allowed to cite it). `--strict` fails on
//   `unclassified` for the same reason it fails on untracked: this mechanism
//   must never silently decide which of the two an old record was.
//
// RECORD SHAPES
//   {"v":1,"ts":"<ISO8601Z>","actor":"<slug>","type":"spec_amendment",
//    "ref_id":"<ride ref>","spec":"<repo-relative path>",
//    "spec_id":"<frontmatter id>","owner_signoff":<bool>,
//    "what":"<one line>","why":"<one line>",
//    "authority":"<evidence>",     // present iff owner_signoff true
//    "tracked_by":"fu-amend-…"}    // present iff owner_signoff false
//
//   {"v":1,"ts":"<ISO8601Z>","actor":"<slug>",
//    "type":"spec_amendment_classification",
//    "classifies_ts":"<target record ts>","classifies_ref":"<target ref_id>",
//    "owner_signoff":<bool>,"why":"<one line>","origin":"backfill",
//    "source":"<evidence>",
//    "tracked_by":"fu-amend-…"}    // OPTIONAL, see BACK-CLASSIFICATION below
//
//   The `follow_up` line this script writes is follow-ups.mjs's OWN documented
//   shape, unchanged — this script produces what that script consumes. It does
//   not import follow-ups.mjs's internals; it writes the same documented shape,
//   and tests/skills/test-aai-spec-amend.sh asserts the result THROUGH the real
//   `follow-ups.mjs list`, never through a mock.
//
// BACK-CLASSIFICATION IS BY APPEND (HAZ-LEDGER)
//   docs/ai/decisions.jsonl is append-only. The pre-existing records are never
//   edited. A `spec_amendment_classification` overlay carries the verdict, and
//   the fold takes the LATEST overlay per target, else the record's own
//   `owner_signoff` key, else `unclassified` — the same latest-wins shape
//   follow-ups.mjs already uses for `follow_up_status`.
//
//   The target is addressed by the `(ts, ref_id)` PAIR, never by line number:
//   line numbers are not stable identifiers. `classify` refuses an unmatched
//   or ambiguous target with exit 2 rather than guessing.
//
//   A pair is not always unique. A record is then addressed by its content key
//   (`record_key`: first 12 hex of sha256 over the re-serialised record), and
//   `classify --record <key>` appends an overlay carrying `classifies_record`
//   and NO `classifies_ts`/`classifies_ref`: a reader that predates the field
//   counts it as dangling and applies it to no record, never to a sibling.
//
//   The overlay's `tracked_by` is the one field beyond the classification
//   itself: a record written before this script existed carries no
//   `tracked_by`, so without it a back-classified unsigned amendment could
//   never leave `unsigned-untracked` and `--strict` could never reach 0 on the
//   live ledger. It is OPTIONAL and only ever consulted when the amendment
//   record itself has none.
//
// THE ITEM ID KEYS ON THE FRONTMATTER `id`, NEVER THE FILENAME (SEAM-1)
//   allocate-doc-number.mjs renames `SPEC-DRAFT-<slug>.md` to
//   `SPEC-000N-<slug>.md` at merge. Every one of the nine standing amendments
//   cites a `SPEC-DRAFT-…` path that no longer exists on disk. A path-keyed id
//   would silently fork into two items across that rename, so the id is
//   `fu-amend-<spec frontmatter id>` — one durable item per SPEC, because the
//   owner's decision is per spec ("do I accept the amended SPEC-0161, or
//   reverse it?"), not per ledger line.
//
//   MEASURED CONSTRAINT: follow-ups.mjs enforces ^fu-[a-z0-9]+(-[a-z0-9]+)*$
//   at 40 chars max, and marks a longer id MALFORMED-ID on every read. TWO
//   of the five live spec ids fit (38 and 37 chars); THREE do not (44, 47,
//   55) — one is shortened, two are truncated-and-hashed
//   (`fu-amend-spec-metrics-flush-invalidates-pr-precondition` is 55). So
//   `amendItemId` is a FITTING function, not a concatenation: it returns the
//   plain form when it fits, else drops the redundant leading `spec-`, else
//   truncates and appends 6 hex of sha256(<full spec id>). The hash is taken
//   over the frontmatter id, so the durability SEAM-1 needs is preserved
//   exactly — the id is still a pure function of the spec's durable identity
//   and of nothing else.
//
//   Because it FITS, it is not the identity: the id is `fu-amend-<spec id>`
//   only when that fits, and THREE of the five live ids are the shortened or
//   hashed form (one shortened, two hashed). Anything that states the rule as a plain concatenation is
//   wrong, and `.aai/system/AUTONOMOUS_LOOP.md` section 6a and
//   `.aai/ROLE_COMMON.md` say "fitted" for that reason.
//
//   NOT INJECTIVE ACROSS THE `spec-` STRIP, accepted (validation NB-1). The
//   shortening branch maps `spec-<X>` and `<X>` to the same id whenever
//   `fu-amend-spec-<X>` exceeds 40 chars and `fu-amend-<X>` does not.
//   Measured: 0 collisions across all 167 spec frontmatter ids in docs/specs.
//   Hashing that branch too would restore injectivity and cost every future
//   id its readability at the gate, where a human reads
//   `fu-amend-spec-close-leaves-state-stale` and knows which spec is owed a
//   sign-off without resolving a hash first. The failure it would prevent
//   is two specs sharing ONE owner obligation — visible in the item's own
//   `finding`, which names its spec, and never a laundering: the record still
//   reads `unsigned-tracked`, never `signed`. Readability wins until a
//   collision is reachable.
//
// EXIT CONTRACT
//   0  success (including `list` with a non-empty unsigned backlog — a backlog
//      is the point of this tool, never an error)
//   1  a `--strict` violation, or a post-append re-read that did not confirm
//      the write
//   2  usage error: unknown flag/subcommand, missing required flag, an
//      unreadable ledger or spec, a spec with no frontmatter `id`, or an
//      ambiguous/unmatched `classify` target
//
// APPEND DISCIPLINE — one fs.appendFileSync of one serialized line, the house
//   JSONL pattern, with a leading \n when the ledger's last byte is not one.
//   The JSON is machine-serialized so this path can never be the source of the
//   malformed line that fails routine-emit.mjs's authorization reader CLOSED
//   over the whole ledger (SEAM-4).
//
// Node stdlib only, zero network, no LLM (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { nowIso } from './lib/iso-time.mjs';
import { walk, parseFrontmatter, specFrozenInBody } from './lib/docs-model.mjs';
import { contractHash } from './lib/spec-contract-hash.mjs';

const DEFAULT_LEDGER = 'docs/ai/decisions.jsonl';
const ITEM_PREFIX = 'fu-amend-';
const FOLLOW_UP_ID_RE = /^fu-[a-z0-9]+(-[a-z0-9]+)*$/;
const ID_MAX_LEN = 40;
const HASH_LEN = 6;
const ITEM_SEVERITY = 'P2';
const TERMINAL_STATUSES = ['done', 'dropped'];
const BUCKETS = ['signed', 'measurement', 'unsigned-tracked', 'unsigned-untracked', 'unclassified'];

// THE AMENDMENT CLASS IS DECLARED, NEVER READ OUT OF PROSE
// (SPEC-DRAFT spec-amendment-signature-asks-the-owner-too-often D1)
//   contract     the amendment changes WHAT the spec promises — an AC
//                predicate, its scope, an AC added or removed. That is a
//                scope decision, so it owes the owner a signature and carries
//                the fu-amend- tracker, exactly as every amendment did before
//                this field existed.
//   measurement  the amendment changes only HOW a claim is measured — a
//                Mutation cell that did not redden, a renumbered TEST id, an
//                allocator restamp. That is the author fixing their own
//                instrument: disclosed and counted, owing neither signature
//                nor tracker.
//
// The WRITER declares it. Nothing here classifies by matching `what`/`why`
// text — the same rule the header states for the ledger ("Nothing in this
// file may match the ledger by text"), and the scar
// .aai/scripts/nothing-left-behind.mjs carries from the other design.
//
// The flag is OPTIONAL and the omission lands in the HEAVIER lane: the
// direction that costs something (claiming the lighter lane) needs an
// affirmative declaration, while every invocation written before this field
// existed keeps its meaning (Constitution Article 5 — this layer is vendored
// downstream).
const AMENDMENT_CLASSES = ['contract', 'measurement'];
const DEFAULT_AMENDMENT_CLASS = 'contract';
const MEASUREMENT_CLASS = 'measurement';
const CLASS_NOTE = 'NOTE no --class given, so this amendment is recorded as contract — the lane that owes an owner signature. Pass --class measurement when the change only alters HOW a claim is measured (a mutation cell, a renumbered TEST id, an allocator restamp)';
// The label `list` prints the resolved class under, named once so the human
// surface and anything grepping it move together (D4: the mitigation for a
// self-reported class is VISIBILITY, so the label is part of the contract,
// not a formatting detail).
const CLASS_LABEL = 'class=';

// RESTAMP_WHAT — cmdRestamp's own `what`, HOISTED out of that function so the
// structural selector below and the writer can never disagree. This literal
// is the second half of the `tool_restamp` conjunction (D3): a record carries
// both frozen-sha anchors AND a `what` BYTE-EQUAL to this string, or it is
// not a tool-emitted restamp. Nothing reads prose; it is identity of a
// literal only this file ever emits.
const RESTAMP_WHAT = 'mechanical restamp: the allocator rewrote this frozen spec’s own SPEC-DRAFT- path(s) at merge';

// RESTAMP_UNVERIFIED_WHAT / RESTAMP_UNVERIFIED_WHY — the OTHER lane `restamp`
// can land in. `restamp` used to HARDCODE the measurement class on the
// strength of a comment asserting it was "reachable only" after an allocator
// rewrite; nothing in the code checked that (`computeSpecRestamp` only asks
// whether the hash moved), so ANY post-freeze content edit followed by
// `restamp` bought the light lane — a laundering route opened by the very
// tool built to close one. The cause is now DECIDED from the bytes
// (verifyAllocatorCause below) and these two literals are what the record
// says when the bytes do NOT prove it: the drift is named as unexplained
// rather than attributed to a cause this tool could not confirm.
const RESTAMP_UNVERIFIED_WHAT = 'restamp of an UNVERIFIED cause: this frozen spec’s content drifted from its anchor in a shape the allocator’s DRAFT-to-numbered rewrite does not explain';
const RESTAMP_UNVERIFIED_WHY = 'reverse-applying the allocator’s own DRAFT-to-numbered substitution to the current content does not reproduce the stored frozen_sha256, so nothing here knows what changed — the re-anchor is disclosed in the contract lane, owing an owner signature and a tracked item, rather than claiming a mechanical cause it cannot show';

// --- reading ------------------------------------------------------------------

// Same contract as follow-ups.mjs's reader: blank and `#` comment lines are
// skipped (the real ledger opens with a comment header), a malformed
// non-comment line is COUNTED and named, never fatal to a REPORTER. The split
// by err.code matters: ENOENT is an ABSENT ledger; anything else (EISDIR,
// EACCES, EIO) is UNREADABLE and must never be folded into "absent" — a
// directory answering "no amendments here" is the failure shape this split
// exists to remove.
function readDecisionsLedger(absPath) {
  const records = [];
  let malformed = 0;
  let raw;
  try {
    raw = fs.readFileSync(absPath, 'utf8');
  } catch (err) {
    if (err && err.code === 'ENOENT') return { records, malformed, missing: true, unreadable: null };
    return { records, malformed, missing: false, unreadable: { code: err && err.code, message: err && err.message } };
  }
  for (const line of raw.split(/\r?\n/)) {
    const t = line.trim();
    if (t === '' || t.startsWith('#')) continue;
    try {
      records.push(JSON.parse(t));
    } catch {
      malformed += 1;
    }
  }
  return { records, malformed, missing: false, unreadable: null };
}

function str(value) {
  return typeof value === 'string' && value.trim() !== '' ? value.trim() : null;
}

function slugify(value) {
  const s = String(value ?? '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');
  return s === '' ? 'unknown' : s;
}

// fitItemId(core) — render one slug into follow-ups.mjs's id grammar. See the
// MEASURED CONSTRAINT note in the header: this is a fitting function, and the
// hashed branch is reached by real spec ids on this repo today, not
// hypothetically.
function fitItemId(core) {
  const slug = slugify(core);
  const full = `${ITEM_PREFIX}${slug}`;
  if (full.length <= ID_MAX_LEN && FOLLOW_UP_ID_RE.test(full)) return full;
  const short = slug.replace(/^spec-/, '');
  const shortened = `${ITEM_PREFIX}${short}`;
  if (shortened.length <= ID_MAX_LEN && FOLLOW_UP_ID_RE.test(shortened)) return shortened;
  const hash = crypto.createHash('sha256').update(slug).digest('hex').slice(0, HASH_LEN);
  const budget = ID_MAX_LEN - ITEM_PREFIX.length - 1 - HASH_LEN;
  const stem = short.slice(0, budget).replace(/-+$/, '') || 'spec';
  return `${ITEM_PREFIX}${stem}-${hash}`;
}

function amendItemId(specId) {
  return fitItemId(specId);
}

// A second amendment on a spec whose item was already CLOSED reopens the
// obligation under a disambiguated id. The stamp is lowercase on purpose:
// follow-ups.mjs's grammar has no uppercase, so a `yyyymmddThhmm` stamp would
// be marked MALFORMED-ID on every read of the registry forever.
function stampFor(iso) {
  const m = String(iso ?? '').match(/^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})/);
  return m ? `${m[1]}${m[2]}${m[3]}t${m[4]}${m[5]}` : 'unknown';
}

function amendItemIdStamped(specId, stamp) {
  return fitItemId(`${specId}-${stamp}`);
}

// RECORD KEY (spec-classify-same-ts-pair D1/D2). A (ts, ref_id) pair is not
// unique on the ledger, so a record is also addressable by the first 12 hex
// characters of sha256 over its re-serialised parsed form. Computed, never
// stored on the amendment record.
const RECORD_KEY_LEN = 12;
// The field a record-addressed overlay carries INSTEAD of classifies_ts /
// classifies_ref, so a reader that predates it counts the overlay as dangling
// and applies it to no record (D3).
const RECORD_OVERLAY_FIELD = 'classifies_record';

function recordKey(rec) {
  return crypto.createHash('sha256').update(JSON.stringify(rec)).digest('hex').slice(0, RECORD_KEY_LEN);
}

// D7: a pair is SHARED when more than one spec_amendment record carries its
// (ts, ref_id). Only a shared pair needs `--record` to be addressed; an
// unshared pair keeps every printed line byte-identical to before.
function pairIsShared(reg, ts, ref) {
  const key = overlayKey(ts, ref);
  if (key === null) return false;
  return reg.items.filter((i) => overlayKey(i.ts, i.ref_id) === key).length > 1;
}

// Bot-sweep round (PR #449): two records of one pair with the SAME key are
// byte-identical once re-serialised, so no `--record` can tell them apart and
// `classify` refuses either as indistinguishable. A printed remedy for such a
// record would be a line that cannot run, so callers print a named note.
const INDISTINGUISHABLE_NOTE = 'indistinguishable duplicate records: no classify can address one; see the ledger lines';
function indistinguishableInPair(reg, ts, ref, key) {
  const pair = overlayKey(ts, ref);
  if (pair === null || key === null || key === undefined) return false;
  return reg.items.filter((i) => overlayKey(i.ts, i.ref_id) === pair && i.record_key === key).length > 1;
}

// D6: the record a writer just appended, read back through its content key.
// `byKey` (one record per (ts, ref_id)) returns the EARLIER record of a
// same-second collision and so judges the wrong one.
function landedRecord(after, entry) {
  return after.byRecord.get(recordKey(entry)) ?? null;
}

// D6: how many records already held the (ts, ref_id) of `entry` before it was
// appended, and the NOTE a writer prints when that is not zero.
function earlierInPair(reg, entry) {
  const key = overlayKey(entry.ts, entry.ref_id);
  if (key === null) return 0;
  return reg.items.filter((i) => overlayKey(i.ts, i.ref_id) === key).length;
}
function collisionNote(earlier, entry) {
  if (earlier === 0) return null;
  return `NOTE this record shares (ts, ref_id) with ${earlier} earlier record(s); address it with --record ${recordKey(entry)}`;
}

function overlayKey(ts, ref) {
  const t = str(ts);
  const r = str(ref);
  if (t === null || r === null) return null;
  return `${t}\u0000${r}`;
}

// Codepoint ordering, never localeCompare: "latest wins" must not depend on
// the machine's LANG/ICU build (follow-ups.mjs review NB-2, same reasoning).
function byTsAscending(a, b) {
  const at = String(a.ts ?? '');
  const bt = String(b.ts ?? '');
  return at < bt ? -1 : at > bt ? 1 : 0;
}

// Base-ref ride cache: Map<`${cwd}:${baseRef}`, Map<rideKey, { id, status, prs, isDone, rel }>>.
// An entry compares the ride doc's status and links.pr on the base ref, and, when
// links.pr is empty, the subject of the newest first-parent base commit that
// touched the doc (squashPr, filled on first use).
const BASE_DOCS_CACHE = new Map();
const RESOLVE_BASE_REF_CACHE = new Map();

// The PR number the base branch's squash merge writes at the end of its subject.
const SQUASH_PR_SUFFIX = / \(#([1-9][0-9]*)\)$/;

// The PR number in the subject of the newest first-parent commit of baseRef that
// touched rel; null when git fails, the repository is not reported complete
// (`git rev-parse --is-shallow-repository` must print exactly `false`), or the
// subject does not end in the suffix.
function squashPrFromBase(cwd, baseRef, rel) {
  const shallow = spawnSync('git', ['rev-parse', '--is-shallow-repository'], { cwd, encoding: 'utf8' });
  if (shallow.status !== 0 || shallow.stdout.trim() !== 'false') return null;
  const r = spawnSync('git', ['--literal-pathspecs', 'log', '-1', '--first-parent', '--format=%s', baseRef, '--', rel], { cwd, encoding: 'utf8' });
  if (r.status !== 0) return null;
  const m = r.stdout.replace(/\n$/, '').match(SQUASH_PR_SUFFIX);
  return m ? Number(m[1]) : null;
}

function resolveBaseRef(cwd, explicitBaseRef) {
  const cacheKey = `${cwd}:${explicitBaseRef ?? ''}`;
  if (RESOLVE_BASE_REF_CACHE.has(cacheKey)) return RESOLVE_BASE_REF_CACHE.get(cacheKey);

  let res = null;
  if (explicitBaseRef) {
    const r = spawnSync('git', ['rev-parse', '--verify', '-q', `${explicitBaseRef}^{commit}`], { cwd, encoding: 'utf8' });
    if (r.status === 0) res = explicitBaseRef;
  } else {
    const rem = spawnSync('git', ['rev-parse', '--verify', '-q', 'refs/remotes/origin/main^{commit}'], { cwd, encoding: 'utf8' });
    if (rem.status === 0) res = 'refs/remotes/origin/main';
    else {
      const main = spawnSync('git', ['rev-parse', '--verify', '-q', 'refs/heads/main^{commit}'], { cwd, encoding: 'utf8' });
      if (main.status === 0) res = 'refs/heads/main';
    }
  }
  RESOLVE_BASE_REF_CACHE.set(cacheKey, res);
  return res;
}

function getBaseDocIndex(cwd, baseRef) {
  const cacheKey = `${cwd}:${baseRef}`;
  if (BASE_DOCS_CACHE.has(cacheKey)) return BASE_DOCS_CACHE.get(cacheKey);

  const byKey = new Map();
  BASE_DOCS_CACHE.set(cacheKey, byKey);

  const ls = spawnSync('git', ['ls-tree', '-r', '-z', '--name-only', baseRef, '--', 'docs'], { cwd, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
  if (ls.status !== 0 || !ls.stdout) return byKey;

  const rels = ls.stdout.split('\0').filter((p) => p.endsWith('.md'));
  if (rels.length === 0) return byKey;

  const input = rels.map((r) => `${baseRef}:${r}`).join('\n') + '\n';
  const cat = spawnSync('git', ['cat-file', '--batch'], { cwd, input, maxBuffer: 64 * 1024 * 1024 });
  if (cat.status !== 0 || !cat.stdout) return byKey;

  const buf = cat.stdout;
  let at = 0;
  for (let n = 0; n < rels.length; n += 1) {
    const nl = buf.indexOf(10, at);
    if (nl < 0) break;
    const header = buf.subarray(at, nl).toString('utf8');
    const m = header.match(/^[0-9a-f]+ (\w+) (\d+)$/);
    if (!m) { at = nl + 1; continue; }
    const size = Number(m[2]);
    const body = m[1] === 'blob' ? buf.subarray(nl + 1, nl + 1 + size).toString('utf8') : '';
    at = nl + 1 + size + 1;

    const fm = parseFrontmatter(body);
    if (fm && fm.id) {
      const prs = (Array.isArray(fm.links?.pr) ? fm.links.pr : [fm.links?.pr]).filter(Boolean);
      const isDone = fm.status === 'done' && prs.length > 0;
      const info = { id: String(fm.id), status: fm.status, prs, isDone, rel: rels[n] };
      byKey.set(String(fm.id), info);
      byKey.set(`spec-${fm.id}`, info);
      if (String(fm.id).startsWith('spec-')) byKey.set(String(fm.id).slice(5), info);
      if (fm.links?.requirement) byKey.set(String(fm.links.requirement), info);
      const dm = rels[n].match(/\/([A-Z]+-\d+)-/);
      if (dm) byKey.set(dm[1], info);
    }
  }
  return byKey;
}

function isShallowRepo(cwd) {
  const shallow = spawnSync('git', ['rev-parse', '--is-shallow-repository'], { cwd, encoding: 'utf8' });
  return shallow.status !== 0 || shallow.stdout.trim() !== 'false';
}

// The ride's merge time (D6): the committer time, as YYYY-MM-DDTHH:MM:SSZ, of the
// oldest first-parent commit of baseRef touching rel at which the doc reads
// `status: done`. null when git fails or no such commit exists.
function rideMergeTimeFromBase(cwd, baseRef, rel) {
  const log = spawnSync('git', ['--literal-pathspecs', 'log', '--first-parent', '--format=%H %ct', baseRef, '--', rel], { cwd, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
  if (log.status !== 0) return null;
  const rows = log.stdout.split('\n').filter(Boolean).reverse();
  for (const row of rows) {
    const [sha, ct] = row.split(' ');
    const show = spawnSync('git', ['show', `${sha}:${rel}`], { cwd, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
    if (show.status !== 0) continue;
    const fm = parseFrontmatter(show.stdout);
    if (fm && fm.status === 'done') {
      const n = Number(ct);
      return Number.isFinite(n) ? new Date(n * 1000).toISOString().replace(/\.\d{3}Z$/, 'Z') : null;
    }
  }
  return null;
}

// -> { merged, mergeTime, shallow }. merged is the unbound SPEC-0226 / SPEC-0254
// reading; mergeTime is null when it cannot be computed (a shallow repository
// never computes it, D6).
function rideMergeState(refId, cwd, explicitBaseRef) {
  const none = { merged: false, mergeTime: null, shallow: false };
  if (!refId) return none;
  const baseRef = resolveBaseRef(cwd, explicitBaseRef);
  if (!baseRef) return none;
  const info = getBaseDocIndex(cwd, baseRef).get(refId);
  if (!info || info.status !== 'done') return none;
  if (isShallowRepo(cwd)) return { merged: false, mergeTime: null, shallow: true };
  if (info.prs.length === 0) {
    if (info.squashPr === undefined) info.squashPr = squashPrFromBase(cwd, baseRef, info.rel);
    if (info.squashPr === null) return none;
  }
  if (info.mergeTime === undefined) info.mergeTime = rideMergeTimeFromBase(cwd, baseRef, info.rel);
  return { merged: true, mergeTime: info.mergeTime, shallow: false };
}

function checkRideMerged(refId, cwd, explicitBaseRef) {
  return rideMergeState(refId, cwd, explicitBaseRef).merged;
}

// foldAmendments(records, opts = {}) -> { items, followUps, notes, counts, byKey, byRecord }
// The projection is computed, never stored. Every read in this file goes
// through here so the CLI's four surfaces cannot drift from each other.
function foldAmendments(records, opts = {}) {
  const notes = [];
  const amendments = [];
  const overlays = new Map();
  const recordOverlays = new Map();
  const fuItems = new Map();
  const fuStatuses = new Map();
  let danglingOverlays = 0;
  let shallowNoted = false;

  for (const rec of records) {
    if (!rec || typeof rec !== 'object') continue;
    // THE TWO ERROR DIRECTIONS ARE DELIBERATELY OPPOSITE (validation NB-2).
    // A `type` value carrying stray whitespace (`" spec_amendment "`) reads as
    // an amendment to every human and to no exact-match query, so the two
    // AMENDMENT types are matched on the TRIMMED value: over-detecting what
    // the gate must catch can only turn a green gate red, never launder a
    // record. The follow-up types keep the house exact-match convention on
    // purpose — those are what EXCUSE an amendment, and over-detecting an
    // excuse is the one error this file must not make. A record that reaches
    // `--strict` through the trim and is tracked by an item that only a trim
    // would find therefore still fails, which is the correct answer.
    const recType = typeof rec.type === 'string' ? rec.type.trim() : rec.type;
    if (recType === 'spec_amendment') {
      amendments.push(rec);
    } else if (recType === 'spec_amendment_classification') {
      const key = overlayKey(rec.classifies_ts, rec.classifies_ref);
      if (key === null) {
        const recKey = str(rec[RECORD_OVERLAY_FIELD]);
        if (recKey === null) {
          danglingOverlays += 1;
        } else {
          if (!recordOverlays.has(recKey)) recordOverlays.set(recKey, []);
          recordOverlays.get(recKey).push(rec);
        }
        continue;
      }
      if (!overlays.has(key)) overlays.set(key, []);
      overlays.get(key).push(rec);
    } else if (rec.type === 'follow_up') {
      const id = str(rec.id);
      if (id !== null && !fuItems.has(id)) fuItems.set(id, rec);
    } else if (rec.type === 'follow_up_status') {
      const id = str(rec.id);
      if (id === null) continue;
      if (!fuStatuses.has(id)) fuStatuses.set(id, []);
      fuStatuses.get(id).push(rec);
    }
  }

  // follow-ups.mjs's own fold, narrowed to the one question asked here: is
  // this id present, and is it closed? Latest usable status wins; a status
  // record with no usable `status` key never re-opens or closes anything.
  const followUps = new Map();
  for (const [id, rec] of fuItems) {
    const history = (fuStatuses.get(id) ?? []).slice().sort(byTsAscending);
    const usable = history.filter((h) => str(h.status) !== null).pop() ?? null;
    const status = usable ? usable.status.trim() : 'open';
    followUps.set(id, { id, rec, status, closed: TERMINAL_STATUSES.includes(status) });
  }

  const byKey = new Map();
  const byRecord = new Map();
  const items = [];
  let duplicateKeys = 0;
  for (const rec of amendments) {
    const key = overlayKey(rec.ts, rec.ref_id);
    const recKey = recordKey(rec);
    // D4: the pair-addressed overlays (exactly today's list) plus the
    // record-addressed ones for this record's key, latest-wins over the union.
    // With no record-addressed overlay on the ledger this is today's history.
    const history = (key === null ? [] : (overlays.get(key) ?? []))
      .concat(recordOverlays.get(recKey) ?? [])
      .sort(byTsAscending);
    const overlay = history.filter((h) => typeof h.owner_signoff === 'boolean').pop() ?? null;

    let signoff = null;
    let classifiedBy = null;
    if (overlay !== null) {
      signoff = overlay.owner_signoff;
      classifiedBy = str(overlay.ts);
    } else if (typeof rec.owner_signoff === 'boolean') {
      signoff = rec.owner_signoff;
    }

    // The record's OWN tracked_by wins; the overlay's is the back-fill route
    // for a record written before this script existed. Never the other way
    // round — an overlay must not be able to re-point a live record's item.
    const trackedBy = str(rec.tracked_by)
      ?? (overlay !== null ? str(overlay.tracked_by) : null)
      ?? (history.map((h) => str(h.tracked_by)).filter((v) => v !== null).pop() ?? null);
    const trackedItem = trackedBy === null ? null : followUps.get(trackedBy) ?? null;

    // D16 (SPEC-DRAFT spec-mutation-gate-for-tests, fu-spec-amend-terminal-
    // tracker-counts): existence is not enough — a DROPPED or DONE tracker
    // satisfies `trackedItem !== null` forever, so the unsigned-tracked
    // bucket (the one `--strict` treats as SATISFIED) requires the tracker
    // to still be OPEN. A closed tracker is exactly as untracked as no
    // tracker at all: the obligation it was supposed to drain is gone.
    const trackerOpen = trackedItem !== null && trackedItem.closed !== true;

    // THE CLASS IS RESOLVED HERE AND NOWHERE ELSE, and this is the only
    // reader of it. Same record-wins-over-overlay precedence `tracked_by`
    // above already has — an overlay back-fills a record written before the
    // field existed, it never re-points a live record's own declaration.
    //
    // The third fallback is the one reading in this file that is NOT a
    // decision about the record. A class-absent legacy record folds to
    // DEFAULT_AMENDMENT_CLASS, which is the CONTRACT lane: same bucket, same
    // tracker, same row it folded to before this field existed. Reading an
    // absent class as `measurement` would discharge every unsigned record on
    // the ledger at once — an obligation nobody decided, waived by a default:
    // the laundering this tool exists to stop. Reading it as `contract`
    // discharges nothing, so it is not a verdict at all. That asymmetry is
    // why the class needs no `unclassified`-style third value while
    // `owner_signoff` does.
    const classOnRecord = AMENDMENT_CLASSES.includes(str(rec.amendment_class)) ? str(rec.amendment_class) : null;
    const classOverlay = history.filter((h) => AMENDMENT_CLASSES.includes(str(h.amendment_class))).pop() ?? null;
    const amendmentClass = classOnRecord
      ?? (classOverlay === null ? null : str(classOverlay.amendment_class))
      ?? DEFAULT_AMENDMENT_CLASS;

    // `signed` is tested FIRST and alone: a signature outranks the class and
    // is never downgraded by it (the record keeps its resolved class on the
    // item either way — the signature outranked the class, it did not
    // rewrite it).
    //
    // Implied signature fold (DEBT-0013 / SPEC-0226): an unsigned contract-class
    // amendment is signed at read time when its ride doc is status: done and
    // merged into the base branch with a PR number in links.pr, or, when links.pr
    // is empty, with the newest first-parent base commit touching the ride doc
    // carrying a subject that ends in ` (#<n>)`. Zero overlays
    // written, zero dirty checkout after merge. Unmerged rides stay unsigned.
    let bucket;
    let impliedByMerge = false;
    if (signoff === true) {
      bucket = 'signed';
    } else if (amendmentClass === MEASUREMENT_CLASS) {
      bucket = MEASUREMENT_CLASS;
    } else {
      if (signoff === false && amendmentClass === 'contract') {
        const cwd = opts.cwd || process.cwd();
        const baseRef = opts.base_ref || opts.baseRef;
        const ride = rideMergeState(str(rec.ref_id), cwd, baseRef);
        if (ride.shallow && !shallowNoted) {
          shallowNoted = true;
          notes.push('NOTE merge-time binding skipped: shallow repository');
        }
        const mergeTime = ride.mergeTime;
        if (ride.merged && mergeTime !== null && str(rec.ts) !== null && str(rec.ts) <= mergeTime) {
          signoff = true;
          impliedByMerge = true;
        }
      }
      if (signoff === true) bucket = 'signed';
      else if (signoff === false) bucket = trackerOpen ? 'unsigned-tracked' : 'unsigned-untracked';
      else bucket = 'unclassified';
    }

    // tool_restamp (D3) — the STRUCTURAL selector the one migrated cohort is
    // picked by, exposed here rather than reimplemented by whoever runs the
    // migration, so the selector and the writer are the same two facts in one
    // place. It is a CONJUNCTION on purpose: `from_frozen_sha256` and
    // `to_frozen_sha256` are written by cmdRestamp alone, and the `what` is
    // byte-equal to the literal cmdRestamp emits. Either half alone is false.
    // This is identity of a tool-emitted literal, never a reading of prose —
    // the laundering this tool exists to stop would start the moment a
    // substring or a keyword decided a bucket.
    const toolRestamp = str(rec.from_frozen_sha256) !== null && str(rec.to_frozen_sha256) !== null
      && str(rec.what) === RESTAMP_WHAT;

    const item = {
      ts: str(rec.ts),
      ref_id: str(rec.ref_id),
      record_key: recKey,
      spec: str(rec.spec) ?? str(rec.amends),
      spec_id: str(rec.spec_id),
      actor: str(rec.actor),
      owner_signoff: signoff,
      amendment_class: amendmentClass,
      tool_restamp: toolRestamp,
      classified_by: classifiedBy,
      tracked_by: trackedBy,
      tracked_status: trackedItem === null ? null : (impliedByMerge && trackedItem.closed !== true ? 'done' : trackedItem.status),
      bucket,
      what: str(rec.what) ?? str(rec.change) ?? str(rec.finding) ?? '',
    };
    items.push(item);
    if (!byRecord.has(recKey)) byRecord.set(recKey, item);
    if (key !== null) {
      if (byKey.has(key)) duplicateKeys += 1;
      else byKey.set(key, item);
    }
  }

  // Any open fu-amend-* tracker whose contract records ALL fold signed is
  // satisfied (closed) by construction (DEBT-0013 tracker lifecycle).
  const trackerStats = new Map();
  for (const item of items) {
    if (!item.tracked_by) continue;
    if (!trackerStats.has(item.tracked_by)) trackerStats.set(item.tracked_by, { s: 0, u: 0 });
    const st = trackerStats.get(item.tracked_by);
    if (item.bucket === 'signed') st.s += 1;
    else if (item.bucket !== MEASUREMENT_CLASS) st.u += 1;
  }
  for (const [id, fu] of followUps) {
    if (!fu.closed && id.startsWith(ITEM_PREFIX)) {
      const st = trackerStats.get(id);
      if (st && st.s > 0 && st.u === 0) {
        fu.status = 'done';
        fu.closed = true;
      }
    }
  }

  let orphanOverlays = 0;
  for (const key of overlays.keys()) if (!byKey.has(key)) orphanOverlays += 1;
  let orphanRecordOverlays = 0;
  for (const key of recordOverlays.keys()) if (!byRecord.has(key)) orphanRecordOverlays += 1;

  if (danglingOverlays) {
    notes.push(`NOTE ${danglingOverlays} spec_amendment_classification record(s) carry no usable classifies_ts/classifies_ref pair — counted, never applied`);
  }
  if (orphanOverlays) {
    notes.push(`NOTE ${orphanOverlays} spec_amendment_classification record(s) address a (ts, ref_id) pair with no spec_amendment — counted, never applied`);
  }
  if (orphanRecordOverlays) {
    notes.push(`NOTE ${orphanRecordOverlays} spec_amendment_classification record(s) address a record key with no spec_amendment — counted, never applied`);
  }
  if (duplicateKeys) {
    notes.push(`NOTE ${duplicateKeys} spec_amendment record(s) share a (ts, ref_id) pair with an earlier one — every record is still LISTED and counted; only \`classify\` without --record refuses such a pair, as ambiguous`);
  }

  const counts = { total: items.length };
  for (const b of BUCKETS) counts[b] = items.filter((i) => i.bucket === b).length;
  return { items, followUps, notes, counts, byKey, byRecord };
}

function loadLedger(absPath, opts = {}) {
  const { records, malformed, missing, unreadable } = readDecisionsLedger(absPath);
  const folded = foldAmendments(records, opts);
  const notes = [];
  // UNREACHABLE FROM THIS CLI, on purpose: `loadLedgerOrRefuse` calls
  // `requireReadableFile` first, so an absent `--ledger` exits 2 rather than
  // reporting "nothing to report". A gate that reads a missing path as clean
  // could be silenced by naming one, which is the attack class `--strict` is
  // built to survive (validation probed it: absent, directory, chmod 000 and
  // /dev/null all exit 2). The note stays because `loadLedger` is also the
  // plain reader, where absence is genuinely not a refusal (external review).
  if (missing) notes.push(`NOTE decision ledger absent at ${absPath} — no amendments to report`);
  if (unreadable) notes.push(`NOTE decision ledger at ${absPath} could not be read (${unreadable.code}: ${unreadable.message}) — refused, never treated as an empty ledger`);
  if (malformed) {
    notes.push(`EXCLUDED ${malformed} malformed decision ledger line(s) (unparseable JSON, skipped — comment lines are not counted) — the counts above may therefore be UNDERSTATED`);
  }
  // `records` — the RAW parsed lines, carried alongside the projection so a
  // writer can re-fold them with its own prospective record appended and read
  // the answer off the same `foldAmendments` every other surface reads
  // (cmdClassify). Never a second projection: the only legal use is to call
  // `foldAmendments` again.
  return { ...folded, records, notes: notes.concat(folded.notes), malformed, missing, unreadable };
}

// --- writing ------------------------------------------------------------------

// nowIso is imported from lib/iso-time.mjs (CHANGE-0184 / spec-dispatch-state-sweep
// D7 / validation-round1 B5) — this file previously carried its own private,
// non-exported `nowIso` function (second precision, same emitted bytes) that
// was invisible to the "exactly one definition" guard (TEST-036), which is
// exactly the failure mode D7 exists to remove.

// owesOwnerObligation(amendmentClass, signed) — the ONE place that decides
// WHETHER a post-freeze amendment owes the owner anything, sitting ABOVE
// pickAmendItemId, which stays the ONE place that decides WHICH item carries
// that obligation when it is owed. Two questions, two functions: WHETHER is a
// property of the declared class and the signature, WHICH is a property of the
// spec's identity and the registry's state. pickAmendItemId therefore gains no
// parameter, and the three writers that share it (cmdAdd, cmdClassify,
// cmdRestamp) still cannot drift from one another.
//
// A signature is never downgraded by a class: `owner_signoff` true owes
// nothing further whatever the record says it changed, which is why `signed`
// is tested first and alone.
function owesOwnerObligation(amendmentClass, signed) {
  return signed !== true && amendmentClass !== MEASUREMENT_CLASS;
}

// pickAmendItemId — the ONE place that decides which item an unsigned
// amendment attaches to, shared by `add` and `classify` so the two writers
// cannot drift. A base item that is already open is reused (the owner's
// decision is per SPEC, not per ledger line); one that is already CLOSED is
// not silently re-used, because attaching a new amendment to a discharged
// obligation would mark it signed by an owner who never saw it — the
// obligation reopens under a disambiguated, stamped id instead.
function pickAmendItemId(reg, specKey, tsIso) {
  const base = amendItemId(specKey);
  const existing = reg.followUps.get(base) ?? null;
  if (existing === null) return { itemId: base, note: null };
  if (!existing.closed) {
    return { itemId: base, note: `tracked item ${base} already open — this amendment attaches to it (the owner's decision is per SPEC, not per ledger line)` };
  }
  // Search until the id is genuinely FREE or OPEN — a single retry was not
  // enough: with the base id and the first stamped id both CLOSED, the one
  // fallback landed on another discharged item, the gate went green and
  // `follow-ups.mjs list --status open` was EMPTY (external review, reproduced).
  // That is the same defect the `--tracked-by` guard above refuses, reached
  // by the automatic path instead of the explicit one, so it gets the same
  // answer rather than a second special case.
  const stamp = stampFor(tsIso);
  let candidate = amendItemIdStamped(specKey, stamp);
  for (let n = 2; n <= 50; n += 1) {
    const held = reg.followUps.get(candidate) ?? null;
    // Free, or open: either is a real obligation the owner can still drain.
    if (held === null || !held.closed) {
      return { itemId: candidate, note: `tracked item ${base} is ${existing.status} — this amendment reopens the obligation as ${candidate}` };
    }
    candidate = amendItemIdStamped(`${specKey}-${stamp}`, String(n));
  }
  // 50 discharged ids in one stamp window is not a state any writer produces.
  // Refusing beats returning a closed id: a green gate with an empty drain
  // list is the failure this whole script exists to prevent.
  usageError(`cannot reopen the obligation for ${specKey}: ${base} and 50 stamped variants are all discharged. Attaching to any of them would mark this amendment signed by an owner who never saw it. File a fresh item with follow-ups.mjs add and pass it with --tracked-by.`);
  return { itemId: candidate, note: null };
}

// appendAmendItem — the follow-ups.mjs `follow_up` line both writers file, in
// ONE place: the item `add` co-creates and the item `classify` co-creates are
// the same obligation in the same words, so a gate cleared by either route
// reads identically in `follow-ups.mjs list`.
function appendAmendItem(absPath, { actor, itemId, ref, specId, specRel, what, why, sourceTs }) {
  appendLine(absPath, {
    v: 1,
    ts: nowIso(),
    actor,
    type: 'follow_up',
    id: itemId,
    ref_id: ref,
    severity: ITEM_SEVERITY,
    // The spec is named by its FRONTMATTER ID, never by its path. A draft path
    // dies the moment allocate-doc-number.mjs renames the file, and this ledger
    // is append-only, so the dead reference can never be corrected at the
    // source — it then lands in a generated page and fails the doc-numbering
    // stale-draft-ref guard on every later run. The id survives renaming by
    // construction (RFC-0007 durable doc identity).
    finding: `owner sign-off owed on the post-freeze amendment(s) to ${specId}: ${what}`,
    decision: `filed unsigned under the additive-with-disclosure convention by ${actor}; the owner may accept the amended spec or reverse it. ${why}`,
    source: `${path.relative(process.cwd(), absPath) || absPath} ts=${sourceTs} type=spec_amendment ref_id=${ref}`,
  });
}

function appendLine(absPath, entry) {
  let prefix = '';
  try {
    const size = fs.statSync(absPath).size;
    if (size > 0) {
      const fd = fs.openSync(absPath, 'r');
      try {
        const buf = Buffer.alloc(1);
        fs.readSync(fd, buf, 0, 1, size - 1);
        if (buf[0] !== 0x0a) prefix = '\n';
      } finally {
        fs.closeSync(fd);
      }
    }
  } catch { /* absent file: appendFileSync creates it */ }
  fs.appendFileSync(absPath, `${prefix}${JSON.stringify(entry)}\n`);
}

// --- CLI ----------------------------------------------------------------------

const USAGE = `Usage:
  node .aai/scripts/spec-amend.mjs add --spec <path> --ref <ref_id>
       --what "<one line>" --why "<one line>" --signoff owner|none
       [--authority "<evidence>"]   (REQUIRED when --signoff owner)
       [--class contract|measurement]   (default contract)
       [--actor <slug>] [--ledger <path>]

  node .aai/scripts/spec-amend.mjs classify --ts <ISO8601Z> --ref <ref_id>
       --signoff owner|none --why "<one line>" --source "<evidence>"
       [--record <12-hex record key>]   (one record of a shared (ts, ref) pair)
       [--origin backfill] [--tracked-by fu-amend-<id>] [--actor <slug>]
       [--class contract|measurement] [--ledger <path>]

  node .aai/scripts/spec-amend.mjs list [--status unsigned|signed|measurement|unclassified|all]
       [--json] [--strict] [--ledger <path>]

  node .aai/scripts/spec-amend.mjs restamp --spec <path> [--ref <ref_id>]
       [--actor <slug>] [--ledger <path>]

  node .aai/scripts/spec-amend.mjs --help

\`restamp\` (D2 / Spec-AC-20) is for the ONE case \`add\` does not cover: a frozen
spec whose content drifted from its OWN \`frozen_sha256\` anchor for a purely
MECHANICAL reason — allocate-doc-number.mjs rewriting this very spec's
SPEC-DRAFT- self-references at merge — with nothing else having disclosed it.
It re-anchors the spec to its current contract-projection hash and appends a
\`spec_amendment\` record carrying \`from_frozen_sha256\`/\`to_frozen_sha256\`
(Spec-AC-19), so \`list --strict\` reads a DISCLOSED restamp rather than an
undisclosed-amendment. It is the ONE writer whose \`amendment_class\` is not a
self-report but a MEASUREMENT of the bytes: it reverse-applies the allocator's
own DRAFT-to-numbered substitution (over this spec's own id and the numbered
documents its frontmatter \`links\` name) and re-hashes. Reproducing the stored
anchor PROVES the allocator was the cause, and only then is the record
\`measurement\` with no tracked item — disclosed, counted, owing no signature.
When no reversal reproduces the anchor the cause is NOT verified, and the
record takes the \`contract\` lane instead: an owner signature, a co-created
\`fu-amend-\` item, and a \`what\`/\`why\` saying the drift was not allocator-shaped
rather than naming a cause this tool could not confirm. A spec with no \`frozen_sha256\`, or whose content
already matches its stored anchor, is a no-op: exit 0, nothing written. The
ledger record lands BEFORE the spec file is ever touched, and the file write
itself is temp-file-plus-rename in the spec's own directory, so a process
killed at any point through the write leaves the spec byte-identical to its
pre-restamp state with the ledger already telling the truth.

\`add\` NEVER refuses an unsigned amendment for want of a tracked item: it
appends the amendment AND manufactures the follow-up naming the spec and the
sign-off still owed, in one invocation. Its only non-zero exits are usage
errors. Enforcement that nobody bypassed this writer lives in \`list --strict\`,
which is a GATE, not a writer: it exits 1 on any untracked or unclassified
amendment and is run at the PR/close gate.

\`--class\` DECLARES what the amendment changed, and is never inferred from the
prose in \`--what\`/\`--why\`. \`contract\` (the default) changes what the spec
PROMISES — a scope decision, which owes the owner a signature and co-creates
the tracked item exactly as before. \`measurement\` changes only HOW a claim is
measured — a mutation cell that did not redden, a renumbered TEST id, an
allocator restamp — and is disclosed and counted while owing neither. The
omission lands in the heavier lane: claiming the lighter one takes an
affirmative flag.

Buckets are decided by the \`owner_signoff\` key alone — never by heading text
and never by prose inside \`authority\`. A record with the key absent and no
classification overlay is \`unclassified\`, its own bucket, because deciding
which of the other two an old record "must have been" is the laundering this
tool exists to stop.

\`classify\` back-classifies an existing record by APPENDING an overlay
(docs/ai/decisions.jsonl is append-only — HAZ-LEDGER); the target record is
never edited. The target is the (--ts, --ref) PAIR, never a line number.
When several records share one pair, \`classify\` refuses (exit 2) and lists
each candidate's \`record=<key>\`; \`--record <key>\` then addresses exactly
that record with an overlay carrying \`classifies_record\` instead of the pair.
Like \`add\`, \`classify --signoff none\` CO-CREATES the tracked item when the
target has none, so ONE call takes a record from \`unsigned-untracked\` or
\`unclassified\` to \`unsigned-tracked\` and \`list --strict\` to exit 0. Pass
\`--tracked-by fu-…\` to NAME the item this amendment attaches to: an id that
does not exist yet is FILED for you, and one naming a DISCHARGED item is
REFUSED (attaching to it would mark this amendment signed by an owner who
never saw it). Omitted, the id is derived from the target's own \`spec_id\`.
\`--class\` is REFUSED when the fold would not adopt it: a record's OWN
\`amendment_class\` outranks every overlay, so the flag cannot re-classify a
record a live writer already stamped, and \`classify\` reads the obligation
decision off that same fold — the two can never disagree. Drop the flag to
record the sign-off alone. That is why the ONLY
remedy \`--strict\` names is \`classify\`: \`add\` records a NEW amendment and
leaves the offending record untracked, and \`follow-ups.mjs add\` files an item
that is attached to nothing.

A flag value may begin with two dashes as long as it is not EXACTLY a flag
token this CLI knows. When it is, write it as --flag=value instead, which
takes everything after the FIRST = verbatim.

Exit codes: 0 success (a non-empty unsigned backlog is NEVER an error) |
1 a --strict violation, or a post-append re-read that did not confirm the
write | 2 usage error, an unreadable ledger or spec, a spec with no
frontmatter id, or an ambiguous/unmatched classify target.`;

// Every command this script PRINTS is advice the reader is meant to run
// verbatim, so every value it interpolates must survive a shell. POSIX
// single-quote wrapping is the only form that is safe for EVERY byte a ref,
// a timestamp or a path can hold: inside `'...'` nothing expands, and the
// one byte that cannot appear there — the quote itself — is closed, escaped
// and reopened. JSON.stringify was the previous convention and is strictly
// weaker: its double quotes still expand `$`, a backtick and a backslash.
// Codex P2 on PR #422 reproduced the gap with `--ref 'ref with space'` and a
// ledger named `decision ledger.jsonl`, which split into stray tokens and
// exited 2. TEST-1378 runs the printed line with both and scans this file so
// a future interpolation cannot skip the helper.
//
// ...BUT POSIX IS NOT THE ONLY SHELL THIS REPO SUPPORTS (code review round 5,
// Codex P2 on PR #422). `.aai/AGENTS.md`'s Canonical test invocation names a
// PowerShell form beside the POSIX one, `.github/workflows/ps1-quality.yml`
// runs a real Windows PowerShell 5.1 leg and a WSL1 leg, and there is a full
// `.ps1` layer under `.aai/scripts`. Both shells treat `'...'` literally and
// diverge on exactly ONE byte — the quote itself — and each form is not
// merely REJECTED by the other, it is MISREAD by it. Measured here, bash 3.2
// against pwsh 7.6.3, rendering `O'Brien`:
//   'O'\''Brien'   bash: O'Brien  | pwsh: parse error, missing terminator
//   'O''Brien'     pwsh: O'Brien  | bash: OBrien        (silently wrong)
//   'O'"'"'Brien'  bash: O'Brien  | pwsh: three args    (silently wrong)
//   "O'Brien"      bash: O'Brien  | pwsh: O'Brien       (identical)
//
// So this file does NOT sniff a host shell and pick one. A wrong guess is the
// silent-misread row above rather than a refusal, and one Windows box runs
// PowerShell, Git Bash and WSL with three different right answers — the same
// reason `routine-emit.mjs` reaches for a form that "parses in BOTH runtimes"
// where one exists and emits a per-OS variant only where none does. The
// universal form is used wherever it exists: `'...'` for a value with no
// quote (which is every ref, timestamp and path in practice, so the printed
// bytes are unchanged), `"..."` for a quote-bearing value holding none of the
// bytes the two shells treat differently inside double quotes. Where neither
// covers it, BOTH forms are printed, labelled — the convention AGENTS.md
// already uses for the test invocation itself. TEST-1381 runs the printed
// remedy in bash and, where `pwsh` resolves, in PowerShell too.

// Inside `"..."`: `$` and a backtick expand in BOTH shells, `"` terminates in
// both, `\` escapes in POSIX only, `!` is bash history expansion in the
// interactive shell this advice is pasted into, and CR/LF would break the
// line. A value free of all of them means the same thing in both shells
// inside double quotes, and a single quote there is literal in both.
const UNIVERSAL_DQ_SAFE = /^[^"$`\\!\r\n]*$/;

// universalLiteral(value) -> a literal that is byte-identical and
// semantically identical in POSIX sh and in PowerShell, or null when no such
// literal exists for this value.
function universalLiteral(value) {
  const s = String(value);
  if (!s.includes("'")) return `'${s}'`;
  if (UNIVERSAL_DQ_SAFE.test(s)) return `"${s}"`;
  return null;
}

function shqPosix(value) {
  return universalLiteral(value) ?? `'${String(value).replace(/'/g, "'\\''")}'`;
}

function shqPowerShell(value) {
  return universalLiteral(value) ?? `'${String(value).replace(/'/g, "''")}'`;
}

// remedyLines(build) — the ONE place a printed command's shell renderings are
// produced. `build` carries the command text ONCE and is called once per
// shell with that shell's quoter, so the two renderings cannot drift the way
// two hand-kept copies would. Its parameter is named `shq` on purpose: the
// command text in the call sites below therefore still reads `${shq(value)}`,
// which is exactly what TEST-1378's source scan requires of every
// interpolation inside a printed command — the guard is unchanged and
// un-weakened by this becoming per-shell.
//
// One line when the two renderings are byte-equal (the universal case, which
// is every value in practice). Two labelled lines when they are not, rather
// than one line that is right in one shell and silently misread in the other.
function remedyLines(build) {
  const posix = build(shqPosix);
  const pwsh = build(shqPowerShell);
  if (posix === pwsh) return [posix];
  return [`POSIX sh: ${posix}`, `PowerShell: ${pwsh}`];
}

// The one place a printed `classify` remedy is assembled. `--record` appears
// only for a shared pair (D7), so every other printed line stays byte-identical.
// Tokens are joined here, not interpolated into a template, so the value of
// every user-derived token passes through `shq`.
function printedClassify(shq, ts, ref, recordKeyOrNull, tail) {
  const head = ['--ts', shq(ts), '--ref', shq(ref)];
  if (recordKeyOrNull !== null) head.push('--record', recordKeyOrNull); // 12 lowercase hex by construction (recordKey), never user text: nothing to quote
  return ['node .aai/scripts/spec-amend.mjs classify', ...head, ...tail].join(' ');
}

function usageError(msg) {
  process.stderr.write(`spec-amend: ${msg}\n`);
  process.stderr.write('Run `node .aai/scripts/spec-amend.mjs --help` for the grammar.\n');
  exit(2);
}

const FLAG_SPECS = {
  add: ['--ledger', '--spec', '--ref', '--what', '--why', '--signoff', '--authority', '--actor', '--class'],
  classify: ['--ledger', '--ts', '--ref', '--record', '--signoff', '--why', '--source', '--origin', '--tracked-by', '--actor', '--class'],
  // --specs-dir (D11): where `list --strict` scans for frozen specs to
  // re-hash against their own `frozen_sha256` anchor. Defaults to
  // docs/specs — overridable so a fixture test can point at a scratch
  // corpus without touching the live tree, the same seam `--ledger` already
  // is for the amendment-record half of this gate.
  list: ['--ledger', '--status', '--specs-dir', '--base-ref'],
  // restamp (D2 / Spec-AC-20): --ref is OPTIONAL, unlike add/classify — a
  // mechanical allocator-rewrite restamp has no ride to blame if the caller
  // omits it, so it falls back to the spec's own frontmatter id (readSpecId),
  // never an invented placeholder.
  restamp: ['--ledger', '--spec', '--ref', '--actor'],
};

// A value is a value unless it is EXACTLY a token this CLI knows — never a
// prefix test, and the known-token set is built from EVERY subcommand's flags
// (follow-ups.mjs review NB-1): a per-subcommand set lets a mistyped or
// foreign-subcommand flag in value position be silently swallowed as a value,
// which is "a bad input reads as success" one function over from where this
// tool removes it.
function parseArgs(argv) {
  const rest = argv.slice(2);
  let sub = 'list';
  if (rest.length > 0 && !rest[0].startsWith('-')) sub = rest.shift();
  if (sub === 'help') {
    console.log(USAGE);
    exit(0);
  }
  if (!Object.prototype.hasOwnProperty.call(FLAG_SPECS, sub)) {
    usageError(`unknown subcommand "${sub}" (expected add, classify or list)`);
  }
  const valueFlags = FLAG_SPECS[sub];
  const knownTokens = new Set([...Object.values(FLAG_SPECS).flat(), '--json', '--strict', '--list-degraded', '--help', '-h']);
  const opts = { json: false, strict: false, list_degraded: false };
  for (let i = 0; i < rest.length; i += 1) {
    const tok = rest[i];
    if (tok === '-h' || tok === '--help') {
      console.log(USAGE);
      exit(0);
    }
    if (tok === '--json') {
      if (sub !== 'list') usageError('--json is only valid on `list`');
      opts.json = true;
      continue;
    }
    if (tok === '--strict') {
      if (sub !== 'list') usageError('--strict is only valid on `list`');
      opts.strict = true;
      continue;
    }
    if (tok === '--list-degraded') {
      if (sub !== 'list') usageError('--list-degraded is only valid on `list`');
      opts.list_degraded = true;
      continue;
    }
    if (tok.startsWith('--') && tok.includes('=')) {
      const eq = tok.indexOf('=');
      const flag = tok.slice(0, eq);
      const val = tok.slice(eq + 1);
      if (!valueFlags.includes(flag)) usageError(`unknown flag "${flag}" for \`${sub}\``);
      opts[flag.replace(/^--/, '').replace(/-/g, '_')] = val;
      continue;
    }
    if (!valueFlags.includes(tok)) usageError(`unknown flag "${tok}" for \`${sub}\``);
    const val = rest[i + 1];
    if (val === undefined || knownTokens.has(val)) usageError(`flag "${tok}" requires a value`);
    opts[tok.replace(/^--/, '').replace(/-/g, '_')] = val;
    i += 1;
  }
  opts._sub = sub;
  return opts;
}

function ledgerPath(opts) {
  return path.resolve(process.cwd(), opts.ledger ?? DEFAULT_LEDGER);
}

function requireReadableFile(abs, label) {
  let st;
  try {
    st = fs.statSync(abs);
  } catch (err) {
    usageError(`${label} not found or not readable: ${abs} (${err && err.code})`);
    return;
  }
  if (!st.isFile()) usageError(`${label} is not a regular file: ${abs}`);
  try {
    fs.accessSync(abs, fs.constants.R_OK);
  } catch {
    usageError(`${label} not readable: ${abs}`);
  }
}

function loadLedgerOrRefuse(abs, opts = {}) {
  requireReadableFile(abs, 'ledger');
  const reg = loadLedger(abs, opts);
  if (reg.unreadable) usageError(`ledger not readable: ${abs} (${reg.unreadable.code}: ${reg.unreadable.message})`);
  return reg;
}

function requireSignoff(opts, sub) {
  const v = str(opts.signoff);
  if (v === null) usageError(`\`${sub}\` requires --signoff (owner or none)`);
  if (v !== 'owner' && v !== 'none') usageError(`--signoff must be "owner" or "none" (got "${v}")`);
  return v === 'owner';
}

// requireAmendmentClass — the closed-vocabulary check, the same shape
// `requireSignoff` above gives `--signoff`. Returns null when the flag is
// ABSENT rather than defaulting here, so the caller can still tell "declared
// contract" from "declared nothing": `add` resolves the absence to
// DEFAULT_AMENDMENT_CLASS and says so, while `classify` leaves the target's
// class exactly as it found it. The refusal NAMES every legal value instead of
// describing the set, so the remedy is readable off the message.
function requireAmendmentClass(opts, sub) {
  const v = str(opts.class);
  if (v === null) return null;
  if (!AMENDMENT_CLASSES.includes(v)) {
    usageError(`\`${sub}\` --class must be one of ${AMENDMENT_CLASSES.join(', ')} (got "${v}")`);
  }
  return v;
}

// refuseMeasurementSignedByOwner — D4's single refusal, and it is a gate on a
// CONTRADICTION, not on the class. The measurement lane exists to reduce an
// obligation to disclosure; letting it also carry `--signoff owner` would let
// the lighter lane MANUFACTURE the very authority it was built to stop asking
// for. `--class contract --signoff owner` is untouched, and a record whose
// `owner_signoff` is literally true still folds to `signed` whatever its class
// says — a signature is never downgraded, it is only never minted here.
//
// Shared by both writers on purpose: D4 states the contradiction without
// naming a subcommand, and a per-record `classify` route that could still mint
// the pair would reopen by the back door what `add` closes.
//
// `classSource` says WHERE the class came from, because the two callers reach
// this refusal by different routes and owe different remedies. `'flag'` is a
// caller's own `--class measurement` and the remedy is to declare `contract`
// instead. `'projection'` is the class `foldAmendments` resolves for a record
// that already exists, where declaring `contract` would NOT help — a record's
// own `amendment_class` outranks every overlay, so the only honest routes are
// to drop the signature or to append a corrected amendment with `add`.
function refuseMeasurementSignedByOwner(amendmentClass, signed, sub, classSource) {
  if (signed && amendmentClass === MEASUREMENT_CLASS) {
    const lead = classSource === 'projection'
      ? `\`${sub} --signoff owner\` against a record the fold resolves to \`amendment_class: ${MEASUREMENT_CLASS}\``
      : `\`${sub} --class ${MEASUREMENT_CLASS} --signoff owner\``;
    const remedy = classSource === 'projection'
      ? `Drop --signoff owner, or — if the owner really signed off on a change to what the spec promises — append a NEW corrected amendment with \`add --class contract --signoff owner --authority "<the owner decision>"\`, because a record's OWN amendment_class outranks every classification overlay and \`--class contract\` here would be refused for that reason.`
      : `Declare --class contract if the owner really signed off on a change to what the spec promises, or drop --signoff owner.`;
    usageError(`${lead} is a contradiction: the ${MEASUREMENT_CLASS} class says this amendment only changed HOW a claim is measured, which owes no owner signature — it can never CARRY one. ${remedy}`);
  }
}

// readSpecId — SEAM-1. The tracked item's key is the spec's frontmatter `id`
// and is NEVER guessed from the filename: allocate-doc-number.mjs renames the
// file at merge, and every standing amendment on this ledger cites a
// SPEC-DRAFT-… path that no longer exists.
function readSpecId(absSpec) {
  requireReadableFile(absSpec, '--spec');
  let text;
  try {
    text = fs.readFileSync(absSpec, 'utf8');
  } catch (err) {
    usageError(`--spec not readable: ${absSpec} (${err && err.code})`);
    return null;
  }
  const fm = text.match(/^---\r?\n([\s\S]*?)\r?\n---/);
  if (!fm) {
    usageError(`--spec ${absSpec} has no YAML frontmatter block — the tracked item keys on the frontmatter \`id\`, never on the filename, so it cannot be derived here`);
    return null;
  }
  const idLine = fm[1].match(/^id:[ \t]*(.+?)[ \t]*$/m);
  const id = idLine ? str(idLine[1]) : null;
  if (id === null) {
    usageError(`--spec ${absSpec} has no frontmatter \`id\` — the tracked item keys on it, never on the filename, so it cannot be derived here`);
    return null;
  }
  return id;
}

function cmdAdd(opts) {
  const abs = ledgerPath(opts);
  for (const [flag, key] of [['--spec', 'spec'], ['--ref', 'ref'], ['--what', 'what'], ['--why', 'why']]) {
    if (str(opts[key]) === null) usageError(`\`add\` requires ${flag}`);
  }
  const signed = requireSignoff(opts, 'add');
  // The one REJECTED input this writer has that is not a missing flag: an
  // owner-signed amendment with nothing on the record saying who authorized
  // it would be indistinguishable from the laundering this tool exists to
  // stop, so the message names the flag rather than describing it.
  if (signed && str(opts.authority) === null) {
    usageError('`add --signoff owner` requires --authority naming the owner decision that authorized this amendment (an owner sign-off with no evidence on the record is exactly the laundering this tool exists to prevent)');
  }

  // D1 — the class is resolved BEFORE anything is written, so an illegal
  // value is a usage error that appended nothing. `declaredClass` is kept
  // apart from the resolved value because the NOTE below is owed to the
  // writer who declared NOTHING, never to one who chose contract on purpose.
  const declaredClass = requireAmendmentClass(opts, 'add');
  const amendmentClass = declaredClass ?? DEFAULT_AMENDMENT_CLASS;
  refuseMeasurementSignedByOwner(amendmentClass, signed, 'add', 'flag');

  const absSpec = path.resolve(process.cwd(), opts.spec);
  const specId = readSpecId(absSpec);
  const specRel = path.relative(process.cwd(), absSpec) || opts.spec;

  const reg = loadLedgerOrRefuse(abs);

  const entry = {
    v: 1,
    ts: nowIso(),
    actor: str(opts.actor) ?? 'orchestrator',
    type: 'spec_amendment',
    ref_id: opts.ref,
    spec: specRel,
    spec_id: specId,
    owner_signoff: signed,
    // The writer always STAMPS the resolved class, so a record written by a
    // live writer is never class-absent and the reader's absent-key default
    // is only ever consulted for the legacy cohort.
    amendment_class: amendmentClass,
    what: opts.what,
    why: opts.why,
  };

  // WHETHER first, then WHICH — the two questions never collapse into one
  // test here, so this writer and `classify` ask them in the same order and
  // of the same two functions.
  const owes = owesOwnerObligation(amendmentClass, signed);
  let itemId = null;
  let reusedNote = null;
  if (owes) {
    const picked = pickAmendItemId(reg, specId, entry.ts);
    itemId = picked.itemId;
    reusedNote = picked.note;
    entry.tracked_by = itemId;
  }
  if (signed) entry.authority = opts.authority;

  // An `add` repeated inside one second can build a record byte-identical to
  // one already on the ledger (the timestamp has second precision). Appending
  // it would mint a second line no `--record` can address, so an exact
  // duplicate is an idempotent no-op that names the existing record's key.
  // Every NON-identical collision still appends (fail-open, D6).
  const dupKey = recordKey(entry);
  if (reg.byRecord.has(dupKey)) {
    const dupAnchor = restampSpecAnchor(absSpec);
    if (dupAnchor) console.log(`NOTE re-stamped frozen_sha256 on ${specRel} to the current contract projection (${dupAnchor})`);
    console.log(`spec-amend: add: an identical amendment for ${opts.ref} already sits on the ledger — nothing appended (idempotent no-op); the existing record is addressed by --record ${dupKey}`);
    exit(0);
    return;
  }

  const earlierSamePair = earlierInPair(reg, entry);
  appendLine(abs, entry);

  if (owes && !reg.followUps.has(itemId)) {
    appendAmendItem(abs, {
      actor: entry.actor,
      itemId,
      ref: opts.ref,
      specId,
      specRel,
      what: opts.what,
      why: opts.why,
      sourceTs: entry.ts,
    });
  }

  // Prove BOTH writes by re-reading from disk and re-folding — the same
  // discipline follow-ups.mjs's `close` uses. A claim that the ledger now
  // holds the obligation is worth nothing if it was never read back.
  const after = loadLedger(abs);
  const landed = landedRecord(after, entry);
  if (landed === null) {
    process.stderr.write(`spec-amend: appended the amendment for ${opts.ref} but the re-read of ${abs} did not show it\n`);
    exit(1);
  }
  if (owes && (landed.tracked_by !== itemId || !after.followUps.has(itemId))) {
    process.stderr.write(`spec-amend: appended the amendment for ${opts.ref} but the re-read of ${abs} does not show the tracked item ${itemId} — AC-001 is NOT satisfied by this write\n`);
    exit(1);
  }

  // D11 — the OTHER half of the printed remedy's promise: `add` re-stamps
  // `frozen_sha256` to the CURRENT contract projection in this same call, so
  // the record that just landed is what makes the next `list --strict` exit
  // 0. Only re-stamps a spec that ALREADY carries an anchor (never manufactures
  // one — that is spec-freeze.mjs's job); a spec with no anchor, or none
  // findable, is silently left alone.
  const newAnchor = restampSpecAnchor(absSpec);
  if (newAnchor) console.log(`NOTE re-stamped frozen_sha256 on ${specRel} to the current contract projection (${newAnchor})`);
  const collision = collisionNote(earlierSamePair, entry);
  if (collision !== null) console.log(collision);

  if (signed) {
    console.log(`spec-amend: recorded a SIGNED amendment on ${specId} (ref ${opts.ref}, authority on the record) — no tracked item is owed`);
  } else if (!owes) {
    console.log(`spec-amend: recorded a ${MEASUREMENT_CLASS}-class amendment on ${specId} (ref ${opts.ref}) — disclosed and counted on the ledger, owing no owner signature and no tracked item`);
  } else {
    console.log(`spec-amend: recorded an UNSIGNED amendment on ${specId} (ref ${opts.ref}) tracked by ${itemId} — bucket ${landed.bucket}`);
    if (reusedNote) console.log(`NOTE ${reusedNote}`);
    console.log(`NOTE drain it with: node .aai/scripts/follow-ups.mjs list --status open`);
    // Named only on the lane that could have been the other one. A SIGNED
    // amendment is never offered `--class measurement`: the signature already
    // outranks the class, and the measurement lane can never carry one.
    if (declaredClass === null) console.log(CLASS_NOTE);
  }
  exit(0);
}

// setFrontmatterScalar(fmBody, key, value) -> fmBody with an EXISTING
// `key: <old>` line rewritten to `key: <value>`, or fmBody UNCHANGED when the
// key is absent (never manufactures a key that was not already there — the
// same "never invent an anchor" discipline restampSpecAnchor's header
// documents, now shared by both restamp paths below).
function setFrontmatterScalar(fmBody, key, value) {
  const re = new RegExp(`^${key}:[ \\t]*\\S*[ \\t]*$`, 'm');
  return re.test(fmBody) ? fmBody.replace(re, `${key}: ${value}`) : fmBody;
}

// computeSpecRestamp(absSpec) -> { fromHash, nextHash, out } | null. Reads
// absSpec and returns the WOULD-BE re-anchored bytes without writing
// anything — null when the file could not be read, has no frontmatter,
// carries no existing `frozen_sha256` key (nothing to re-stamp; never
// MANUFACTURES an anchor, that is spec-freeze.mjs's job, D9/D17), or the
// current contract-projection hash already matches the stored anchor
// (nothing drifted, so restamp is an idempotent no-op). Splitting "compute"
// from "commit" (below) is what lets a caller record the LEDGER disclosure
// BEFORE the file is ever touched (Spec-AC-19).
function computeSpecRestamp(absSpec) {
  let raw;
  try {
    raw = fs.readFileSync(absSpec, 'utf8');
  } catch {
    return null;
  }
  const crlf = raw.includes('\r\n');
  const norm = raw.replace(/\r\n/g, '\n');
  const fm = norm.match(/^---\n([\s\S]*?)\n---/);
  if (!fm) return null;
  const anchorMatch = fm[1].match(/^frozen_sha256:[ \t]*(\S+)[ \t]*$/m);
  if (!anchorMatch) return null;
  const fromHash = anchorMatch[1];
  const nextHash = contractHash(norm);
  if (nextHash === fromHash) return null;
  let fmBody = fm[1];
  fmBody = setFrontmatterScalar(fmBody, 'frozen_sha256', nextHash);
  const fmStart = fm.index + 4;
  let out = `${norm.slice(0, fmStart)}${fmBody}${norm.slice(fmStart + fm[1].length)}`;
  if (crlf) out = out.replace(/\n/g, '\r\n');
  return { fromHash, nextHash, out, norm, frontmatter: fm[1] };
}

// --- is the allocator really the cause? ---------------------------------------
//
// `restamp` exists for exactly ONE drift: allocate-doc-number.mjs numbered a
// draft at merge and its `rewriteReferences` pass replaced, verbatim, every
// occurrence of the DRAFT basename with the numbered one
// (`content.split(oldBase).join(newBase)`) across docs/specs — including
// inside a frozen spec, whose anchor then no longer matches its own content.
// Read in allocate-doc-number.mjs, that pass is the ONLY thing it does to a
// spec's CONTRACT PROJECTION: `stampNumber` and `stampProvisionalMarker`
// write frontmatter only (`number:`, `number_reserved:`), which
// spec-contract-hash.mjs strips before hashing, and `moveFile` renames
// without touching bytes.
//
// That substitution is REVERSIBLE, which is what makes the cause decidable
// instead of merely asserted: reverse-apply it to the current content, hash
// the result with the same contractHash, and compare against the anchor the
// spec still carries. Match => the allocator really did this. No match =>
// something else did, and nothing here may claim otherwise.
//
// WHICH substitutions may be reversed is deliberately narrow — only basenames
// THIS SPEC names as its own ride's documents, never any numbered id that
// happens to appear in its prose:
//   (a) its own identity: `<PREFIX>-<NNNN>-<frontmatter id>` occurring in the
//       content (the self-reference the old comment named); and
//   (b) every numbered governed-doc basename in its FRONTMATTER — `links.intake`
//       above all. A ride's `--all` allocator run numbers the intake in the
//       same batch, so a frozen spec that cites `CHANGE-DRAFT-<slug>` in its
//       `## Links` section (every spec in this corpus does) has THAT token
//       rewritten inside the hashed projection too. Reversing only the SPEC's
//       own self-reference would therefore fail to clear a perfectly genuine
//       allocator drift.
//   (c) every numbered document whose slug its `links` give as a bare value
//       (`requirement: <slug>`). The slug has no number, so the numbered name is
//       taken from the document's own file under docs/, never from the text: a
//       number in the spec that no such document has is not a rename.
// All three sources are the spec's own declarations, so the candidate set
// cannot be widened by the edit under suspicion.
//
// Each candidate is independent (the allocator may have numbered one draft or
// several), so every non-empty subset is tried. The set is tiny by
// construction; past the cap the answer is "not verified", never a guess.
const RESTAMP_CAUSE_CANDIDATE_CAP = 8;
const NUMBERED_BASENAME_RE = /\b([A-Z]+(?:-[A-Z]+)*)-\d{3,5}-([a-z0-9]+(?:-[a-z0-9]+)*)\b/g;

// linkedDocuments(absSpec, norm) -> [[prefix, number, slug]] of source (c).
function linkedDocuments(absSpec, norm) {
  const docs = absSpec.split(path.sep).lastIndexOf('docs');
  const links = parseFrontmatter(norm)?.links;
  if (docs === -1 || links === null || typeof links !== 'object') return [];
  const slugs = new Set(Object.values(links).flat().filter((v) => typeof v === 'string'));
  return walk(absSpec.split(path.sep).slice(0, docs + 1).join(path.sep))
    .map((file) => /^([A-Z]+(?:-[A-Z]+)*)-(\d+)-(.+)\.md$/.exec(path.basename(file))?.slice(1))
    .filter((m) => m && slugs.has(m[2]));
}

// allocatorRewriteCandidates(norm, frontmatter, specId, linked) -> [{ numbered, draft }]
// in a deterministic order, deduplicated, and filtered to the ones that
// actually occur in `norm` and would actually change it.
function allocatorRewriteCandidates(norm, frontmatter, specId, linked) {
  const seen = new Map();
  const add = (prefix, number, slug) => {
    const numbered = `${prefix}-${number}-${slug}`;
    const draft = `${prefix}-DRAFT-${slug}`;
    if (numbered === draft || seen.has(numbered)) return;
    if (!norm.includes(numbered)) return;
    seen.set(numbered, { numbered, draft });
  };
  // (a) this spec's own numbered self-reference(s), keyed on the frontmatter
  // `id` — never on the filename, the same SEAM-1 rule readSpecId follows.
  if (specId !== null) {
    const selfRe = new RegExp(`\\b([A-Z]+(?:-[A-Z]+)*)-(\\d{3,5})-${specId.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`, 'g');
    for (const m of norm.matchAll(selfRe)) add(m[1], m[2], specId);
  }
  // (b) the ride's other documents, as the spec's own frontmatter names them.
  for (const m of String(frontmatter ?? '').matchAll(NUMBERED_BASENAME_RE)) {
    add(m[1], m[0].slice(m[1].length + 1).split('-')[0], m[2]);
  }
  // (c) the documents its links name by slug.
  for (const [prefix, number, slug] of linked) add(prefix, number, slug);
  return [...seen.values()];
}

// verifyAllocatorCause(computed, specId, linked) -> { verified, candidates, reversed, reason }.
// `verified` true ONLY when some subset of the candidate reversals reproduces
// the stored anchor byte-for-byte through contractHash. Everything else —
// no candidates, too many candidates, no matching subset — is `false` with a
// reason the caller prints: an unverified cause is never silently folded into
// a verified one.
function verifyAllocatorCause(computed, specId, linked) {
  const candidates = allocatorRewriteCandidates(computed.norm, computed.frontmatter, specId, linked);
  if (candidates.length === 0) {
    return { verified: false, candidates, reversed: [], reason: 'this spec names no numbered document whose DRAFT form the allocator could have rewritten, so there is no allocator rewrite to reverse' };
  }
  if (candidates.length > RESTAMP_CAUSE_CANDIDATE_CAP) {
    return { verified: false, candidates, reversed: [], reason: `this spec names ${candidates.length} candidate allocator rewrites, above the cap of ${RESTAMP_CAUSE_CANDIDATE_CAP} — the cause is left UNVERIFIED rather than searched past the bound` };
  }
  for (let mask = 1; mask < (1 << candidates.length); mask += 1) {
    let text = computed.norm;
    const reversed = [];
    for (let i = 0; i < candidates.length; i += 1) {
      if ((mask & (1 << i)) === 0) continue;
      text = text.split(candidates[i].numbered).join(candidates[i].draft);
      reversed.push(candidates[i].numbered);
    }
    if (contractHash(text) === computed.fromHash) {
      return { verified: true, candidates, reversed, reason: null };
    }
  }
  return { verified: false, candidates, reversed: [], reason: `reversing the allocator's DRAFT-to-numbered rewrite of ${candidates.map((c) => c.numbered).join(', ')} does not reproduce the stored anchor ${computed.fromHash} — the drift is NOT allocator-shaped` };
}

// injectCrash(point) — test-only fault hook, inert unless
// AAI_SPEC_AMEND_INJECT_CRASH is set to exactly this point. SIGKILL (not
// process.exit) so no cleanup code in THIS process can run afterward,
// mirroring lib/state-engine.mjs's own AAI_STATE_INJECT_CRASH convention —
// the same technique, not a second one, for the same "prove atomicity by
// actually dying mid-write" property.
function injectCrash(point) {
  if (process.env.AAI_SPEC_AMEND_INJECT_CRASH === point) {
    process.kill(process.pid, 'SIGKILL');
  }
}

// commitSpecRestamp(absSpec, out) — the ONE write, always temp file + rename
// in the SAME directory (Spec-AC-19): a process killed at any point up to and
// including the tmp write leaves absSpec byte-identical to what it held
// before this call; fs.renameSync is the sole commit point and also cleans up
// the tmp file (a non-atomic direct write would leave it stranded).
function commitSpecRestamp(absSpec, out) {
  const dir = path.dirname(absSpec);
  const tmpSpec = path.join(dir, `.${path.basename(absSpec)}.restamp-${process.pid}.tmp`);
  fs.writeFileSync(tmpSpec, out);
  injectCrash('before-rename');
  fs.renameSync(tmpSpec, absSpec);
}

// restampSpecAnchor(absSpec) -> the new hex digest written, or null when
// there was nothing to re-stamp (see computeSpecRestamp). Used by `add`
// ONLY: the amendment record `add` just appended in the SAME invocation is
// already this edit's disclosure, so the restamp here carries no ledger
// record of its own — never a second, undisclosed re-anchor mechanism. The
// standalone `restamp` subcommand below is for the OTHER case, where nothing
// has disclosed the drift yet, and it manufactures its own record.
function restampSpecAnchor(absSpec) {
  const computed = computeSpecRestamp(absSpec);
  if (computed === null) return null;
  commitSpecRestamp(absSpec, computed.out);
  return computed.nextHash;
}

function cmdClassify(opts) {
  const abs = ledgerPath(opts);
  for (const [flag, key] of [['--ts', 'ts'], ['--ref', 'ref'], ['--why', 'why'], ['--source', 'source']]) {
    if (str(opts[key]) === null) usageError(`\`classify\` requires ${flag}`);
  }
  const signed = requireSignoff(opts, 'classify');
  // The per-record route into the partition. Omitted, it declares NOTHING:
  // the overlay carries no class key and the target's resolved class is left
  // exactly as it was, which is what keeps the remedy line `list --strict`
  // prints runnable verbatim.
  const amendmentClass = requireAmendmentClass(opts, 'classify');
  refuseMeasurementSignedByOwner(amendmentClass, signed, 'classify', 'flag');
  if (opts.origin !== undefined && opts.origin !== 'backfill') {
    usageError(`--origin only accepts "backfill" (got "${opts.origin}")`);
  }
  const trackedBy = str(opts.tracked_by);
  if (trackedBy !== null && !FOLLOW_UP_ID_RE.test(trackedBy)) {
    usageError(`--tracked-by "${trackedBy}" does not match ^fu-[a-z0-9]+(-[a-z0-9]+)*$`);
  }

  // --record (D5): the 12-hex content key of ONE record of a shared pair.
  const wantRecord = opts.record === undefined ? null : opts.record;
  if (wantRecord !== null && !new RegExp(`^[0-9a-f]{${RECORD_KEY_LEN}}$`).test(wantRecord)) {
    usageError(`--record "${wantRecord}" is not a record key: it must be exactly ${RECORD_KEY_LEN} lowercase hex characters (copy it from \`list --json\` \`record_key\`)`);
  }

  const reg = loadLedgerOrRefuse(abs);
  const candidates = reg.items.filter((i) => i.ts === str(opts.ts) && i.ref_id === str(opts.ref));
  if (candidates.length === 0) {
    usageError(`no spec_amendment matches --ts "${opts.ts}" --ref "${opts.ref}" in ${abs} — the target is addressed by the (ts, ref_id) pair, never by line number`);
  }
  let targets = candidates;
  if (wantRecord === null) {
    if (candidates.length > 1) {
      // Byte-identical candidates share one key: no --record can tell them apart, so list the key once and print no template that exits 2.
      if (new Set(candidates.map((i) => i.record_key)).size === 1) {
        usageError(`--ts "${opts.ts}" --ref "${opts.ref}" matches ${candidates.length} spec_amendment records in ${abs} that are ambiguous and indistinguishable (equal content, equal key) — refused rather than guessed; no --record can address one of them:\n  record=${candidates[0].record_key} class=${candidates[0].amendment_class} bucket=${candidates[0].bucket} what=${candidates[0].what.slice(0, 80)}`);
      }
      const lines = candidates.map((i) => `  record=${i.record_key} class=${i.amendment_class} bucket=${i.bucket} what=${i.what.slice(0, 80)}`);
      const runnable = remedyLines((shq) => printedClassify(shq, str(opts.ts), str(opts.ref), '<key>', ['--signoff', str(opts.signoff) || '<owner|none>', '--why', '"<one line>"', '--source', '"<evidence>"']));
      usageError(`--ts "${opts.ts}" --ref "${opts.ref}" matches ${candidates.length} spec_amendment records in ${abs} — ambiguous, refused rather than guessed. Address one with --record <key>:\n${lines.join('\n')}\n${runnable.map((r) => `  ${r}`).join('\n')}`);
    }
  } else {
    const matched = candidates.filter((i) => i.record_key === wantRecord);
    if (matched.length === 0) {
      usageError(`--record ${wantRecord} matches no record of ts="${opts.ts}" ref="${opts.ref}" in ${abs}; the pair's record keys are: ${candidates.map((i) => i.record_key).join(', ')}`);
    }
    if (matched.length > 1) {
      usageError(`--record ${wantRecord} matches ${matched.length} records of ts="${opts.ts}" ref="${opts.ref}" that are indistinguishable (equal content, equal key) — refused rather than guessed`);
    }
    targets = matched;
  }
  // The fold's view of the target, by whichever address the caller used.
  const lookup = (fold) => (wantRecord === null
    ? fold.byKey.get(overlayKey(opts.ts, opts.ref))
    : fold.byRecord.get(wantRecord));

  const entry = {
    v: 1,
    ts: nowIso(),
    actor: str(opts.actor) ?? 'orchestrator',
    type: 'spec_amendment_classification',
  };
  if (wantRecord === null) { entry.classifies_ts = opts.ts; entry.classifies_ref = opts.ref; } else { entry[RECORD_OVERLAY_FIELD] = wantRecord; }
  entry.owner_signoff = signed;
  entry.why = opts.why;
  if (opts.origin !== undefined) entry.origin = opts.origin;
  if (amendmentClass !== null) entry.amendment_class = amendmentClass;
  entry.source = opts.source;

  // `classify --signoff none` CO-CREATES, exactly as `add` does (validation
  // F1). Until this was here, `classify` was a writer that could leave the
  // gate red: back-classifying a record as unsigned told `--strict` the
  // record was unsigned and untracked, and the only route to a green gate ran
  // through `--tracked-by` plus a separately filed item — a fixed point named
  // in no prose, while the prose that WAS written named `classify` alone.
  // D2's fail-OPEN half applies to BOTH writers or to neither: a refusal whose
  // documented remedy does not clear the refusal is the very defect this
  // script exists to remove, one level up.
  const target = targets[0];
  const specKey = target.spec_id ?? target.ref_id;

  // THE CLASS IS READ OFF THE FOLD ITSELF, never re-derived here — the ONE
  // thing that makes the invariant hold BY CONSTRUCTION: the obligation
  // decision and the bucket are two readings of the SAME `foldAmendments`
  // call over the SAME records, so they cannot disagree. `trial` is this
  // ledger as it WOULD be with the overlay below appended; `projected` is
  // the target as that fold resolves it.
  //
  // This line used to read `amendmentClass ?? target.amendment_class`, which
  // gave the CALLER'S `--class` the last word while the fold gives it to the
  // RECORD'S own `amendment_class` (the same precedence `tracked_by` has:
  // an overlay back-fills a record written before the field existed, it
  // never re-points a live record's own declaration). The two therefore
  // disagreed for every record a live writer produces, both ways round
  // (code review round 1, BLOCKING, reproduced; TEST-1373):
  //   `--class contract` over a self-declared `measurement` record filed an
  //   open P2 owner obligation against a record whose bucket stayed
  //   `measurement` — an obligation the measurement lane exists to not
  //   create, and one nothing drains, because the drain route reads the
  //   bucket; and the mirror direction printed "owing no owner signature and
  //   no tracked item" directly beneath a `unsigned-tracked` bucket line in
  //   the same output.
  // Asking the fold removes the second precedence rule rather than teaching
  // it to agree with the first, which is the only version of this that a
  // later edit to `foldAmendments` cannot quietly undo.
  const trial = foldAmendments(reg.records.concat([entry]));
  const projected = lookup(trial);

  // THE SIGNING REFUSAL IS A GATE ON THE PROJECTED CLASS, NOT ON THE FLAG —
  // the SAME correction `owesOwnerObligation` took above, applied to its
  // sibling, which round 1 left reading the caller's declaration (code
  // review round 5, Codex P2 on PR #422, reproduced). The early
  // `refuseMeasurementSignedByOwner(amendmentClass, …)` call near the top of
  // this function sees `null` whenever `--class` is OMITTED, so
  // `classify --signoff owner` against a record whose OWN class is
  // `measurement` sailed past it, the fold then resolved
  // `amendment_class: measurement` with `bucket: signed`, and the stated
  // invariant — the light lane can never produce a signed record — was
  // bypassed by leaving a flag off. Both class-reading predicates in this
  // writer now take their answer off the SAME `foldAmendments` call that
  // assigns the bucket, so neither can disagree with the fold or with the
  // other; `classify` is the only writer where this can differ at all,
  // because it is the only one that overlays a record it did not create
  // (`add` stamps the class it resolved onto the record it appends, and
  // `restamp` measures it from the bytes — in both, declared IS projected).
  //
  // REFUSE THE CONTRADICTION, NOT THE SIGNATURE. `--signoff owner` with no
  // `--class` over a CONTRACT record stays legal, and deliberately: it is the
  // normal drain route for the unsigned backlog, and it is the exact line an
  // unverified `restamp` PRINTS as its own remedy (`classify … --signoff
  // owner --source … --why …`, no `--class`). Refusing the signature outright
  // whenever the class is unstated would make this tool's own advertised
  // remedy unrunnable — the defect class this script exists to remove, one
  // level up. What can never happen is a SIGNED record whose class the fold
  // resolves to `measurement`: that is the lighter lane minting the authority
  // it was built to stop asking for.
  refuseMeasurementSignedByOwner(projected.amendment_class, signed, 'classify', 'projection');

  // A `--class` the fold would NOT adopt is REFUSED, never silently ignored:
  // accepting a flag that cannot change the record's class, its bucket, or
  // what it owes is the same defect one level up, and it is the input that
  // produced the disagreement above. Refused BEFORE the append, so nothing
  // lands. `--class`-less classify is untouched (it declares nothing), and
  // so is the remedy line `list --strict` prints, which carries no `--class`.
  if (amendmentClass !== null && projected.amendment_class !== amendmentClass) {
    usageError(`\`classify --class ${amendmentClass}\` cannot be applied to ts=${opts.ts} ref=${opts.ref}: folding the ledger with this overlay appended still resolves that record's amendment_class to "${projected.amendment_class}". A record's OWN amendment_class outranks every classification overlay (the same precedence \`tracked_by\` has), and a later-dated overlay outranks an earlier one — so this flag cannot move the record's class, its bucket, or what it owes, and acting on it would decide the owner obligation from a class the fold never adopts. Drop --class and re-run to record the sign-off alone; if the declared class is genuinely wrong, append a NEW corrected amendment with \`add\` rather than overlaying this one.`);
  }

  // WHETHER, then WHICH — the same two questions in the same order `add`
  // asks them, of the same two functions.
  const owes = owesOwnerObligation(projected.amendment_class, signed);
  let reusedNote = null;
  if (owes) {
    const candidate = trackedBy ?? target.tracked_by;
    if (candidate !== null) {
      // `pickAmendItemId` refuses to attach a NEW amendment to a DISCHARGED
      // obligation — "it would mark it signed by an owner who never saw it".
      // An explicit `--tracked-by` bypassed that check entirely, so naming a
      // CLOSED item took the gate green while `follow-ups.mjs list --status
      // open` — the drain list the refusal itself advertises — stayed empty.
      // That is this script's own defect class: an obligation with no outflow
      // (code review NB-B, reproduced). Refusing here does not strand anyone:
      // D2's fail-OPEN rule covers a MISSING item, and the remedy is to drop
      // the flag and let the writer reopen the obligation under a stamped id,
      // which the message below names.
      const named = reg.followUps.get(candidate) ?? null;
      if (trackedBy !== null && named !== null && named.closed) {
        usageError(`--tracked-by ${candidate} names an obligation that is already ${named.status}; attaching a new amendment to a discharged item would mark it signed by an owner who never saw it, and it would not appear in \`follow-ups.mjs list --status open\`. Drop --tracked-by and re-run: the writer reopens the obligation under a stamped id.`);
      }
      entry.tracked_by = candidate;
    } else {
      const picked = pickAmendItemId(reg, specKey, entry.ts);
      entry.tracked_by = picked.itemId;
      reusedNote = picked.note;
    }
  } else if (trackedBy !== null) {
    entry.tracked_by = trackedBy;
  }
  appendLine(abs, entry);

  // The item is filed against the EFFECTIVE tracked id read back off disk, not
  // against the one this call proposed: the fold lets a record's OWN
  // `tracked_by` outrank any overlay's, so filing before the re-read could
  // manufacture an orphan item for an id the gate will never consult.
  let after = loadLedger(abs);
  let landed = lookup(after) ?? null;
  if (owes && landed !== null && landed.tracked_by !== null && !after.followUps.has(landed.tracked_by)) {
    appendAmendItem(abs, {
      actor: entry.actor,
      itemId: landed.tracked_by,
      ref: opts.ref,
      specId: target.spec_id ?? specKey,
      specRel: target.spec ?? '(spec path not on the record)',
      what: target.what || `back-classified as unsigned: ${opts.why}`,
      why: opts.why,
      sourceTs: opts.ts,
    });
    after = loadLedger(abs);
    landed = lookup(after) ?? null;
  }

  if (landed === null || landed.owner_signoff !== signed) {
    process.stderr.write(`spec-amend: appended the classification for ts=${opts.ts} ref=${opts.ref}, but the re-read of ${abs} shows owner_signoff "${landed ? landed.owner_signoff : 'MISSING'}" — the classification is NOT proven (a later-dated overlay for this target may shadow it)\n`);
    exit(1);
  }
  if (!signed && landed.bucket === 'unsigned-untracked') {
    process.stderr.write(`spec-amend: appended the classification for ts=${opts.ts} ref=${opts.ref} but the re-read of ${abs} still shows it ${landed.bucket} — the tracked item this call owed is NOT on the ledger, so \`list --strict\` would still refuse\n`);
    exit(1);
  }
  console.log(`spec-amend: classified ts=${opts.ts} ref=${opts.ref} as owner_signoff=${signed} — bucket ${landed.bucket}, proven by re-reading ${abs}`);
  if (!signed && !owes) {
    console.log(`spec-amend: ${MEASUREMENT_CLASS}-class — disclosed and counted, owing no owner signature and no tracked item`);
  }
  if (owes) {
    console.log(`spec-amend: tracked by ${landed.tracked_by} — drain it with: node .aai/scripts/follow-ups.mjs list --status open`);
    if (reusedNote) console.log(`NOTE ${reusedNote}`);
  }
  exit(0);
}

// cmdRestamp (D2 / Spec-AC-19, Spec-AC-20) — the disclosed-restamp writer.
// Order matters and is the WHOLE point: the ledger record is appended FIRST,
// then (and only then) the spec file is committed atomically. A process
// killed anywhere from the ledger append through the tmp write
// (AAI_SPEC_AMEND_INJECT_CRASH=before-rename) leaves the spec
// byte-identical to its pre-restamp state while the ledger already carries
// the from/to disclosure — never the reverse, which could re-anchor a spec
// with no record explaining why.
function cmdRestamp(opts) {
  if (str(opts.spec) === null) usageError('`restamp` requires --spec');
  const abs = ledgerPath(opts);
  const absSpec = path.resolve(process.cwd(), opts.spec);
  requireReadableFile(absSpec, '--spec');
  const specRel = path.relative(process.cwd(), absSpec) || opts.spec;

  const computed = computeSpecRestamp(absSpec);
  if (computed === null) {
    console.log(`spec-amend: restamp: ${specRel} carries no frozen_sha256, or its content already matches the stored anchor — nothing to restamp`);
    exit(0);
    return;
  }

  const specId = readSpecId(absSpec);
  const reg = loadLedgerOrRefuse(abs);
  const actor = str(opts.actor) ?? 'orchestrator';
  const ref = str(opts.ref) ?? specId;
  const ts = nowIso();
  // THE CAUSE IS MEASURED, NEVER ASSERTED (Codex P1 on PR #422). The lane
  // this record lands in is decided by whether reverse-applying the
  // allocator's own rewrite reproduces the stored anchor — see
  // verifyAllocatorCause. A `restamp` can no longer name the allocator as its
  // cause without the bytes proving it.
  const cause = verifyAllocatorCause(computed, specId, linkedDocuments(absSpec, computed.norm));
  // Hoisted to module scope (D3) so the structural selector in foldAmendments
  // compares against the SAME literal this writer emits.
  const what = cause.verified ? RESTAMP_WHAT : RESTAMP_UNVERIFIED_WHAT;
  const why = cause.verified
    ? 'discloses the frozen_sha256 drift the allocator’s DRAFT-to-numbered rewrite caused, so list --strict reads a disclosed restamp rather than an undisclosed-amendment'
    : RESTAMP_UNVERIFIED_WHY;
  const entry = {
    v: 1,
    ts,
    actor,
    type: 'spec_amendment',
    ref_id: ref,
    spec: specRel,
    spec_id: specId,
    owner_signoff: false,
    // D1 — the ONE site where the class is NOT a self-report, and the only
    // site where it is MEASURED. The light lane is reachable only when
    // verifyAllocatorCause reproduced this spec's own stored anchor by
    // reverse-applying the allocator's DRAFT-to-numbered rewrite: then the
    // mechanical cause is shown, not claimed, and the record owes nothing.
    // Unverified, the drift is an ordinary post-freeze amendment and takes
    // the contract lane — the signature and the tracker — because nobody
    // here can say what changed. The class is still never a caller's
    // self-report; it is now a property of the bytes.
    amendment_class: cause.verified ? MEASUREMENT_CLASS : DEFAULT_AMENDMENT_CLASS,
    what,
    why,
    from_frozen_sha256: computed.fromHash,
    to_frozen_sha256: computed.nextHash,
  };

  // The gate reads the RECORD THIS CALL IS ABOUT TO WRITE, never a second
  // copy of its intent: whatever the two fields above say is what decides
  // the obligation, so the write and the gate cannot drift apart.
  const owes = owesOwnerObligation(entry.amendment_class, entry.owner_signoff);
  let itemId = null;
  let reusedNote = null;
  if (owes) {
    const picked = pickAmendItemId(reg, specId, ts);
    itemId = picked.itemId;
    reusedNote = picked.note;
    entry.tracked_by = itemId;
  }

  // THE LEDGER LANDS BEFORE THE FILE IS TOUCHED (Spec-AC-19) — appendLine and
  // the co-created tracked item both happen here, then commitSpecRestamp does
  // the ONE atomic write.
  const earlierSamePair = earlierInPair(reg, entry);
  // Same rule as `add`: a record byte-identical to one already on the ledger is
  // not appended a second time (nothing could address it); the file re-anchor
  // below still lands, since that is what the disclosure is for.
  const duplicateRecord = reg.byRecord.has(recordKey(entry));
  if (!duplicateRecord) {
    appendLine(abs, entry);
    if (owes && !reg.followUps.has(itemId)) {
      appendAmendItem(abs, { actor, itemId, ref, specId, specRel, what, why, sourceTs: ts });
    }
  }

  commitSpecRestamp(absSpec, computed.out);

  // Prove the write by re-reading, the same discipline `add`/`classify` use.
  const after = loadLedger(abs);
  const landed = landedRecord(after, entry);
  // The proof this write owes is the BUCKET, and WHICH bucket is itself
  // decided by the measured cause: `measurement` when the allocator was
  // shown to be the cause, `unsigned-tracked` when it was not (the obligation
  // this re-anchor really carries). Landing anywhere else means the class was
  // not stamped or was overridden, and the disclosure is not proven.
  const expectedBucket = cause.verified ? MEASUREMENT_CLASS : 'unsigned-tracked';
  if (landed === null || landed.bucket !== expectedBucket) {
    process.stderr.write(`spec-amend: restamp: appended the amendment for ${specRel} but the re-read of ${abs} shows bucket "${landed === null ? 'MISSING' : landed.bucket}" rather than ${expectedBucket} — the disclosure is NOT proven by this write\n`);
    exit(1);
  }
  if (owes && (landed.tracked_by !== itemId || !after.followUps.has(itemId))) {
    process.stderr.write(`spec-amend: restamp: appended the amendment for ${specRel} but the re-read of ${abs} does not show the tracked item ${itemId}\n`);
    exit(1);
  }

  if (cause.verified) {
    console.log(`spec-amend: restamp: re-anchored ${specRel} from ${computed.fromHash} to ${computed.nextHash} (ref ${ref}) — bucket ${landed.bucket}, a ${MEASUREMENT_CLASS}-class disclosure owing no owner signature and no tracked item`);
    console.log(`NOTE the allocator is PROVEN to be the cause: reversing its DRAFT-to-numbered rewrite of ${cause.reversed.join(', ')} reproduces the stored anchor ${computed.fromHash}`);
  } else {
    console.log(`spec-amend: restamp: re-anchored ${specRel} from ${computed.fromHash} to ${computed.nextHash} (ref ${ref}) — bucket ${landed.bucket}, a ${DEFAULT_AMENDMENT_CLASS}-class disclosure owing an owner signature and tracked by ${itemId}`);
    console.log(`NOTE the allocator is NOT verified as the cause: ${cause.reason}`);
    // `--source`, NEVER `--authority`: `classify` names the evidence field
    // `--source` (FLAG_SPECS above) while `add` names it `--authority`, so the
    // line this used to print exited 2 on an unknown flag (Codex P2, PR #422).
    // A remedy that cannot be run is the defect this script exists to remove,
    // one level up — TEST-1376 runs this line verbatim and checks EVERY
    // printed invocation in this file against FLAG_SPECS itself.
    const recordKeyArg = pairIsShared(after, ts, ref) ? recordKey(entry) : null;
    if (indistinguishableInPair(after, ts, ref, recordKey(entry))) {
      console.log(`NOTE ${INDISTINGUISHABLE_NOTE}`);
    } else {
      for (const remedy of remedyLines((shq) => printedClassify(shq, ts, ref, recordKeyArg, ['--signoff', 'owner', '--source', '"<who decided, where>"', '--why', '"<what the drift really was>"', '--ledger', shq(abs)]))) {
        console.log(`NOTE sign it off once someone has said what changed: ${remedy}`);
      }
    }
  }
  if (duplicateRecord) {
    console.log(`NOTE an identical amendment already sat on the ledger, so none was appended (idempotent); the existing record is addressed by --record ${recordKey(entry)}`);
  } else {
    const collision = collisionNote(earlierSamePair, entry);
    if (collision !== null) console.log(collision);
  }
  if (reusedNote) console.log(`NOTE ${reusedNote}`);
  if (owes) console.log('NOTE drain it with: node .aai/scripts/follow-ups.mjs list --status open');
  exit(0);
}

function formatRow(item) {
  return [
    item.bucket,
    item.ts ?? '-',
    item.ref_id ?? '-',
    `spec=${item.spec_id ?? '-'}`,
    `tracked_by=${item.tracked_by ?? '-'}`,
    // D16: the tracker's own status is what turns `unsigned-tracked` into
    // `unsigned-untracked` the moment it closes — name it beside the id, not
    // only the boolean bucket, so `list --strict`'s refusal is readable
    // without a second lookup into follow-ups.mjs.
    `tracked_status=${item.tracked_status ?? '-'}`,
    `signoff=${item.owner_signoff === null ? 'absent' : String(item.owner_signoff)}`,
    // D4 — the class prints on EVERY row, not only the measurement ones: a
    // label that appeared selectively would leave the reader unable to tell
    // a contract row from a row whose class was never resolved at all.
    `${CLASS_LABEL}${item.amendment_class ?? '-'}`,
  ].join('  ');
}

const STATUS_FILTERS = {
  all: BUCKETS,
  signed: ['signed'],
  unsigned: ['unsigned-tracked', 'unsigned-untracked'],
  // D4 — "show me every obligation that was waived and who waived it" is ONE
  // command. The actor is already on every record, so the view is the whole
  // mitigation: a wrong claim is enumerable and attributable, not invisible.
  measurement: ['measurement'],
  unclassified: ['unclassified'],
};

// A --strict violation is exactly the two buckets that mean "this ledger
// cannot answer the question this tool exists to answer": an unsigned
// amendment nobody can drain, and a record whose sign-off state is unknown.
const STRICT_VIOLATION_BUCKETS = ['unsigned-untracked', 'unclassified'];

const DEFAULT_SPECS_DIR = 'docs/specs';

// scanSpecAnchors(specsDirAbs) -> { violations: [{spec_id, path}], degraded:
// [{spec_id, path}] } — SPEC-DRAFT spec-mutation-gate-for-tests D11/D9. Walks
// every frozen spec under specsDirAbs and recomputes its contract-projection
// hash against the frontmatter's own `frozen_sha256` anchor.
//   - not a `type: spec` document, or never frozen (no SPEC-FROZEN body
//     marker) -> skipped entirely, not even counted: Spec-AC-13's "editing a
//     non-frozen spec [or] a non-spec document ... change the gate's output
//     not at all".
//   - frozen but carrying no `frozen_sha256` -> DEGRADED (D9's degrade-by-
//     name discipline, reused here: every spec frozen before this ride
//     shipped, 174 measured, must never turn the gate red for an anchor
//     nobody stamped).
//   - frozen, anchored, current projection hash still matches -> silent,
//     satisfied. `add` re-stamps this anchor in the SAME call that appends
//     the disclosure record (D11), so a mismatch can only mean the content
//     changed with no `add` call since the last stamp — never that a record
//     merely exists somewhere for this spec (D11: "what keeps the gate live
//     for the SECOND undisclosed edit").
//   - frozen, anchored, mismatch -> an `undisclosed-amendment` violation.
function scanSpecAnchors(specsDirAbs) {
  const violations = [];
  const degraded = [];
  let scanned = 0;
  for (const abs of walk(specsDirAbs).sort()) {
    let content;
    try {
      content = fs.readFileSync(abs, 'utf8');
    } catch (err) {
      // Remediation round 7 (Codex P2, PR #384): an unreadable spec must
      // fail CLOSED rather than being silently omitted from the strict
      // scan — a file this scanner cannot read is exactly the file an
      // undisclosed amendment could hide behind. Reported as its own
      // STRICT violation bucket (never a hard exit(2) here) so the scan
      // still names every OTHER offending spec in the same run.
      const rel = path.relative(process.cwd(), abs) || abs;
      violations.push({ spec_id: path.basename(abs), path: rel, bucket: 'unreadable-spec', error: err.message });
      continue;
    }
    const fm = parseFrontmatter(content);
    if (!fm || String(fm.type ?? '').trim().toLowerCase() !== 'spec') continue;
    const anchor = str(fm.frozen_sha256);
    const frozenMarker = specFrozenInBody(content);
    // Never frozen AND never anchored: not this scan's business, unchanged
    // from before this round ("a non-frozen spec ... change the gate's
    // output not at all", Spec-AC-13).
    if (!frozenMarker && anchor === null) continue;
    scanned += 1; // NB-2: a frozen-or-anchored spec this scan actually looked at
    const specId = str(fm.id) ?? path.basename(abs);
    const rel = path.relative(process.cwd(), abs) || abs;
    if (!frozenMarker) {
      // Remediation round 7 (Codex P1, PR #384): an anchored spec (carries
      // frozen_sha256) that LOST its SPEC-FROZEN body marker must never be
      // skipped before its own anchor is even compared — deleting one line
      // would otherwise bypass the whole undisclosed-amendment gate, since
      // nothing would ever read frozen_sha256 again. A different cause from
      // a content mismatch, so it is its own STRICT violation bucket rather
      // than folded into 'undisclosed-amendment'.
      violations.push({ spec_id: specId, path: rel, bucket: 'anchor-without-freeze-marker' });
      continue;
    }
    if (anchor === null) {
      degraded.push({ spec_id: specId, path: rel });
      continue;
    }
    if (contractHash(content) !== anchor) {
      violations.push({ spec_id: specId, path: rel, bucket: 'undisclosed-amendment' });
    }
  }
  return { violations, degraded, scanned };
}

function cmdList(opts) {
  const abs = ledgerPath(opts);
  const reg = loadLedgerOrRefuse(abs, opts);
  const wantStatus = str(opts.status) ?? 'all';
  if (!Object.prototype.hasOwnProperty.call(STATUS_FILTERS, wantStatus)) {
    usageError(`--status must be one of ${Object.keys(STATUS_FILTERS).join(', ')} (got "${wantStatus}")`);
  }
  const allowed = STATUS_FILTERS[wantStatus];
  const shown = reg.items.filter((i) => allowed.includes(i.bucket));
  // --strict is judged over the WHOLE ledger, never over the filtered view: a
  // gate that could be silenced by narrowing its own query is not a gate.
  const violations = reg.items.filter((i) => STRICT_VIOLATION_BUCKETS.includes(i.bucket));
  const counts = { shown: shown.length, ...reg.counts };

  // The spec-anchor scan (D11) runs ONLY under --strict — a plain `list`
  // stays byte-identical to before this scope, and the (small but real) cost
  // of walking docs/specs is paid only by the gate that needs the answer.
  const specsDirAbs = path.resolve(process.cwd(), str(opts.specs_dir) ?? DEFAULT_SPECS_DIR);
  // NB-2 (remediation round 3): scanSpecAnchors' own walk() returns [] for a
  // missing directory (shared behavior with every other walk() caller in
  // docs-model.mjs, so walk() itself is not the thing to change) — that made
  // `list --strict` from the wrong cwd, or with a typo'd --specs-dir, scan
  // NOTHING and still print `spec_degraded=0` and exit 0: indistinguishable
  // from a clean corpus, exactly the failure the spec's own Isolation section
  // names ("a gate that finds nothing is indistinguishable from a gate that
  // found compliance"). Refuse instead of scanning nothing.
  if (opts.strict && !fs.existsSync(specsDirAbs)) {
    process.stderr.write(`spec-amend: --strict specs_dir does not exist: ${specsDirAbs} — refusing rather than silently scanning nothing\n`);
    exit(2);
  }
  const specReg = opts.strict ? scanSpecAnchors(specsDirAbs) : { violations: [], degraded: [], scanned: 0 };
  const specViolations = specReg.violations;

  if (opts.json) {
    console.log(JSON.stringify({
      ledger: abs,
      specs_dir: specsDirAbs,
      strict: opts.strict,
      counts,
      items: shown,
      violations: violations.map((v) => ({ ts: v.ts, ref_id: v.ref_id, bucket: v.bucket })),
      spec_violations: specViolations,
      spec_scanned: specReg.scanned,
      spec_degraded: specReg.degraded,
      notes: reg.notes,
    }, null, 2));
  } else {
    console.log(`spec-amend: shown=${counts.shown} total=${counts.total} signed=${counts.signed} measurement=${counts.measurement} unsigned-tracked=${counts['unsigned-tracked']} unsigned-untracked=${counts['unsigned-untracked']} unclassified=${counts.unclassified} ledger=${abs}`);
    for (const item of shown) console.log(formatRow(item));
    if (shown.length === 0) console.log('(no spec_amendment records match this view)');
    for (const n of reg.notes) console.log(n);
    if (opts.strict) {
      // Degrade summary — ONE line carrying the count, mirroring
      // mutation-gate.mjs's own D9 discipline: 174 legacy specs with no
      // anchor must not produce 174 lines on every run. `--list-degraded`
      // prints the per-spec detail (small fixture corpora in tests want it
      // by name).
      console.log(`spec-amend: spec_scanned=${specReg.scanned} spec_degraded=${specReg.degraded.length} (no freeze anchor) specs_dir=${specsDirAbs}`);
      if (opts.list_degraded) {
        for (const d of specReg.degraded) console.log(`DEGRADED no freeze anchor spec=${d.spec_id} path=${d.path}`);
      }
    }
    for (const v of violations) {
      console.log(`STRICT-VIOLATION ${v.bucket} ts=${v.ts ?? '-'} ref=${v.ref_id ?? '-'} spec=${v.spec_id ?? '-'}`);
    }
    for (const v of specViolations) {
      console.log(`STRICT-VIOLATION ${v.bucket ?? 'undisclosed-amendment'} spec=${v.spec_id ?? '-'} path=${v.path ?? '-'}`);
    }
  }

  // Remediation round 7 (PR #384): three DIFFERENT causes now share
  // specViolations, each with its own remedy — an anchor mismatch is
  // cleared by `add` (it re-stamps), a missing freeze marker is cleared by
  // restoring the body line (no ledger record fixes that), and an
  // unreadable file is cleared by fixing its permissions/existence. Bucket
  // them so each prints only the remedy that actually applies.
  const undisclosedViolations = specViolations.filter((v) => (v.bucket ?? 'undisclosed-amendment') === 'undisclosed-amendment');
  const markerViolations = specViolations.filter((v) => v.bucket === 'anchor-without-freeze-marker');
  const unreadableViolations = specViolations.filter((v) => v.bucket === 'unreadable-spec');

  if (opts.strict && undisclosedViolations.length > 0) {
    process.stderr.write(`spec-amend: --strict found ${undisclosedViolations.length} frozen spec(s) whose content no longer matches their frozen_sha256 anchor with no explaining spec_amendment record — an undisclosed post-freeze edit.\n`);
    for (const v of undisclosedViolations) {
      // NB2 (spec-mutation-gate-for-tests): this line must be RUNNABLE
      // VERBATIM in a shell (Spec-AC-12), never printed with `<placeholder>`
      // tokens a shell would try to redirect or expand. `--ref` is filled
      // from the offending spec's OWN frontmatter id (the only "ride
      // reference" this tool can read without inventing one); `--what`/
      // `--why` are filled with a real, honest default sentence the author
      // is expected to EDIT for specificity but that clears the violation
      // as-is if run unedited (D2 fail-open never refuses on their
      // content). `add` never refuses on their content (D2 fail-open), so
      // the line is runnable exactly as printed.
      // `--class contract` is printed VERBATIM and is the conservative value:
      // the heavier lane, the one that owes a signature. The author edits it
      // to `measurement` when the change really was only a measurement,
      // exactly as they already edit `--what`/`--why` — a printed remedy must
      // never be the thing that quietly claims the lighter lane for them.
      for (const remedy of remedyLines((shq) => `node .aai/scripts/spec-amend.mjs add --spec ${shq(v.path)} --ref ${shq(v.spec_id ?? 'unknown-ref')} --what ${shq('undisclosed post-freeze content change (edit this line to name what changed)')} --why ${shq('closing the strict amendment gate after the frozen anchor stopped matching (edit this line to name why)')} --class contract --signoff none`)) {
        process.stderr.write(`  ${remedy}\n`);
      }
    }
    process.stderr.write('`add` RE-STAMPS frozen_sha256 to the current projection in the SAME call that appends the record, so running the line above is what clears this violation — never `spec-amend.mjs classify`, which judges an EXISTING record\'s sign-off and touches no spec.\n');
  }

  if (opts.strict && markerViolations.length > 0) {
    process.stderr.write(`spec-amend: --strict found ${markerViolations.length} anchored spec(s) (frozen_sha256 present) whose SPEC-FROZEN body marker is missing — an anchor with nothing left to compare it against would otherwise bypass this gate entirely.\n`);
    for (const v of markerViolations) {
      process.stderr.write(`  restore "SPEC-FROZEN: true" in the body of ${v.path} (spec=${v.spec_id}) — an anchored spec must carry the freeze marker; if the freeze is being deliberately undone, remove frozen_sha256 too, as a reviewed edit, never a silent deletion of the marker alone\n`);
    }
  }

  if (opts.strict && unreadableViolations.length > 0) {
    process.stderr.write(`spec-amend: --strict could not read ${unreadableViolations.length} spec(s) under ${specsDirAbs} — an unreadable file is refused rather than silently omitted from the scan.\n`);
    for (const v of unreadableViolations) {
      process.stderr.write(`  restore read access to ${v.path} (spec=${v.spec_id}) so it can be scanned: ${v.error ?? 'unreadable'}\n`);
    }
  }

  if (opts.strict && violations.length > 0) {
    // A refusal whose named remedy does not clear the refusal is the defect
    // this script exists to remove, one level up (validation F1). Every
    // command named here is one that takes a record OUT of the two violating
    // buckets, and the two commands that do NOT are named as not doing it.
    process.stderr.write(`spec-amend: --strict found ${violations.length} amendment record(s) that are untracked or unclassified — an unsigned amendment with no tracked item has no outflow, and an unclassified one cannot be told from a signed one.\n`);
    process.stderr.write('Clear EACH record named above by APPEND, with its own ts and ref:\n');
    let noCommand = 0;
    for (const v of violations) {
      // A record missing `ts` or `ref_id` cannot be matched by `classify`,
      // which keys on that pair — so printing a `<ts>` placeholder would be
      // a remedy that cannot be run, the degenerate cousin of the very
      // defect this block was rewritten to remove (validation OBS-1). Say
      // that instead. Neither writer can produce such a record (`add`
      // always stamps both), so reaching this line means the ledger was
      // hand-appended.
      if (v.ts === undefined || v.ts === null || v.ref_id === undefined || v.ref_id === null) {
        const missing = [
          (v.ts === undefined || v.ts === null) ? 'ts' : null,
          (v.ref_id === undefined || v.ref_id === null) ? 'ref_id' : null,
        ].filter(Boolean).join(' and ');
        process.stderr.write(`  (no runnable remedy: this record carries no ${missing}, and classify matches on the ts+ref pair. Neither writer can emit that, so the record was hand-appended; append a corrected record rather than editing it.)\n`);
        continue;
      }
      // shq, not bare quotes: `--ref` is unvalidated free text at `add`, so a
      // ref carrying a quote or whitespace produced a line that breaks when
      // pasted — and TEST-013 runs this line through `eval` (code review
      // NB-E, reproduced through the writer, not only by hand-append).
      if (indistinguishableInPair(reg, v.ts, v.ref_id, v.record_key)) {
        process.stderr.write(`  (no runnable remedy for ts=${v.ts} ref=${v.ref_id}: ${INDISTINGUISHABLE_NOTE})\n`);
        noCommand += 1;
        continue;
      }
      const recordKeyArg = pairIsShared(reg, v.ts, v.ref_id) ? v.record_key : null;
      for (const remedy of remedyLines((shq) => printedClassify(shq, v.ts, v.ref_id, recordKeyArg, ['--signoff', 'none', '--why', '"<one line>"', '--source', '"<evidence>"']))) {
        process.stderr.write(`  ${remedy}\n`);
      }
    }
    if (noCommand > 0) {
      // The trailer must not promise what the printed lines cannot deliver: a record that got only the indistinguishable note has NO command, so exit 0 is out of reach for it.
      process.stderr.write(`${noCommand} record(s) above got only the indistinguishable note: no command above can clear them, so this gate stays at exit 1 while they sit on the ledger. For any command printed above, \`--signoff none\` also FILES the tracked item in that same call and takes its record to \`unsigned-tracked\`; use \`--signoff owner --why … --source …\` instead when the owner actually decided, naming the record that proves it, and \`--tracked-by fu-…\` to name the item it attaches to (a new id is filed for you; a discharged one is refused).\n`);
    } else {
      process.stderr.write('`--signoff none` also FILES the tracked item in that same call, so each command above takes its record to `unsigned-tracked` and this gate to exit 0; use `--signoff owner --why … --source …` instead when the owner actually decided, naming the record that proves it, and `--tracked-by fu-…` to name the item it attaches to (a new id is filed for you; a discharged one is refused).\n');
    }
    process.stderr.write('NOT remedies: `spec-amend.mjs add` records a NEW amendment and leaves the record named above untracked; `follow-ups.mjs add` files an item but attaches it to nothing. Never edit the ledger in place (HAZ-LEDGER).\n');
  }
  if (opts.strict && (violations.length > 0 || specViolations.length > 0)) exit(1);
  exit(0);
}

function main() {
  const opts = parseArgs(process.argv);
  if (opts._sub === 'add') return cmdAdd(opts);
  if (opts._sub === 'classify') return cmdClassify(opts);
  if (opts._sub === 'restamp') return cmdRestamp(opts);
  return cmdList(opts);
}

// path.resolve() never follows symlinks, so invoking this script through a
// symlinked path (macOS TMPDIR under /var -> /private/var, or a vendored
// symlink) makes argv[1] differ from the module path and isMain silently
// false. Compare REALPATHS on both sides (follow-ups.mjs carries the same
// hardening for the same reason).
function realpathOrResolve(p) {
  try { return fs.realpathSync(p); } catch { return path.resolve(p); }
}
const __filename = fileURLToPath(import.meta.url);
const isMain = process.argv[1] && realpathOrResolve(process.argv[1]) === realpathOrResolve(__filename);
if (isMain) runMain(() => main());

export {
  // FLAG_SPECS is exported for ONE reader: the guard that checks every command
  // this script PRINTS against the flags the parser actually accepts
  // (TEST-1376). Exporting the table rather than re-typing it in the test is
  // what keeps the check and the parser from drifting apart.
  FLAG_SPECS,
  DEFAULT_LEDGER,
  ITEM_PREFIX,
  ID_MAX_LEN,
  BUCKETS,
  STRICT_VIOLATION_BUCKETS,
  readDecisionsLedger,
  foldAmendments,
  loadLedger,
  checkRideMerged,
  resolveBaseRef,
  BASE_DOCS_CACHE,
  amendItemId,
  amendItemIdStamped,
};

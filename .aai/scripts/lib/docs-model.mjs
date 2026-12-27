// Shared doc-model parsers for the RFC-0001 docs layer (SPEC-0001 / RFC-0002).
// Consumed by generate-docs-index.mjs and docs-audit.mjs. No side effects.

import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';

// ISSUE-0001 / SPEC-0007 — normalize line endings ONCE at parser entry so every
// `\n`-splitting parser behaves identically for LF, CRLF (Windows / core.autocrlf),
// and lone-CR (classic-Mac) checkouts. CRLF first, then any remaining lone CR.
// Files on disk are never mutated — only the in-memory working copy is normalized.
export function normalizeNewlines(content) {
  return String(content).replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

// SPEC-0007 WARNING-1 — convert any filesystem path to POSIX forward-slash form.
// Splits on BOTH separator types so the helper is testable on any OS with a
// literal-backslash input (not just path.sep), making Windows bugs unit-catchable
// on macOS/Linux. No-op on POSIX (path.sep === '/').
export function toPosix(p) {
  return String(p).split(/[\\/]/).join('/');
}

export const DOC_STATUS_ENUM = new Set([
  'draft', 'proposed', 'accepted', 'implementing', 'frozen',
  'done', 'deferred', 'rejected', 'superseded', 'legacy',
  // spec-product-docs-capability-model D2 — `current` is the steady-state
  // status of a capability-keyed product doc (docs/product/<capability>.md).
  // Chosen over reusing `done` so a product doc never drags the false-done /
  // git-mention heuristics designed for specs/changes into its verdict path
  // (see docs-audit-core.mjs runAudit: `current` falls straight to
  // verdict=aligned/cls=tracked-open). `superseded` is reused for a retired
  // capability doc — no new status needed there.
  'current',
]);

// spec-simple-and-friendly-to-use review round 2 — the ONE doc-status
// partition for status TERMINALITY: is this doc's lifecycle settled, or is the
// work still in flight? That question, and only that one, is answered here.
// It is NOT a general status registry: the per-heuristic subsets elsewhere in
// the layer — docs-audit-core.mjs OPEN_STATUSES (probable-stale-open) and
// FALSE_OPEN_STATUSES (the false-open drift heuristic), close-work-item.mjs
// FLIP_ELIGIBLE (which statuses a close may flip to done) — are deliberately
// NARROWER than IN_FLIGHT_DOC_STATUS and are NOT to be migrated onto it. Each
// answers a different question ("which open docs does THIS heuristic act on"),
// each is a strict subset of IN_FLIGHT_DOC_STATUS, and FLIP_ELIGIBLE is
// disjoint from TERMINAL_DOC_STATUS; widening one to match this partition
// would change that heuristic's behaviour, not de-duplicate a copy. Only a set
// that means "settled vs in flight" belongs here.
//
// A different namespace is also out of scope: follow-ups.mjs:134 and
// spec-amend.mjs each carry `TERMINAL_STATUSES = ['done','dropped']` for
// REGISTRY items, not docs — same word, different lifecycle, not this pin's.
//
// Two private copies of the TERMINALITY question itself had drifted:
// prune-stale-briefs.mjs listed five terminal statuses (its comment still
// enumerated the enum as it stood BEFORE `current` was added, so a
// steady-state product doc kept its consumed brief forever), and
// nothing-left-behind.mjs listed four (dropping BOTH `legacy` and `current`,
// so a retired or steady-state doc read as "still open for work" on every run
// with no way to clear the item). Neither disagreement was intentional: both
// are the same drift — a private copy written against an older enum.
// TERMINAL_DOC_STATUS is the answer, because `legacy` (retired) and `current`
// (the documented steady state of a capability-keyed product doc, see the
// DOC_STATUS_ENUM note above) are both settled, not in flight.
//
// Both halves are LITERAL, not derived by complement: an unclassified status
// must not silently default to terminal (prune-stale-briefs DELETES on
// terminal, and PR #152 review fixed exactly that over-prune — keep on any
// uncertainty). The partition assertion below is the anti-drift pin: adding a
// status to DOC_STATUS_ENUM without classifying it here throws at import,
// loudly, instead of picking a default for you. Everything in NEITHER set
// (an empty status, a typo, a future unclassified value) is non-terminal by
// construction at every call site, which is the safe direction for a delete.
export const IN_FLIGHT_DOC_STATUS = new Set([
  'draft', 'proposed', 'accepted', 'implementing', 'frozen',
]);
export const TERMINAL_DOC_STATUS = new Set([
  'done', 'deferred', 'rejected', 'superseded', 'legacy', 'current',
]);
{
  const classified = new Set([...IN_FLIGHT_DOC_STATUS, ...TERMINAL_DOC_STATUS]);
  const unclassified = [...DOC_STATUS_ENUM].filter((s) => !classified.has(s));
  const stray = [...classified].filter((s) => !DOC_STATUS_ENUM.has(s));
  const overlap = [...IN_FLIGHT_DOC_STATUS].filter((s) => TERMINAL_DOC_STATUS.has(s));
  if (unclassified.length || stray.length || overlap.length) {
    throw new Error(
      'docs-model: IN_FLIGHT_DOC_STATUS + TERMINAL_DOC_STATUS must partition DOC_STATUS_ENUM'
      + (unclassified.length ? ` (unclassified: ${unclassified.join(', ')})` : '')
      + (stray.length ? ` (not in the enum: ${stray.join(', ')})` : '')
      + (overlap.length ? ` (in both: ${overlap.join(', ')})` : ''),
    );
  }
}

export const AC_STATUS_ENUM = new Set([
  'planned', 'implementing', 'done', 'deferred', 'blocked', 'rejected',
]);
export const TERMINAL_AC = new Set(['done', 'deferred', 'blocked', 'rejected']);

// SPEC-0010 Group C (ISSUE-0005) — shared AC-status normalizer consumed by BOTH
// generate-docs-index.mjs AND docs-audit-core.mjs so the two engines never drift
// on which AC statuses are accepted/terminal. Returns { status, qualifier,
// canonical }:
//   - bare canonical enum member (e.g. "done")            -> { status:'done', qualifier:null, canonical:true }
//   - "<canonical> (<qualifier>)" (e.g. "done (pre-existing)")
//                                                          -> { status:'done', qualifier:'pre-existing', canonical:true }
//   - anything else (e.g. "finished", "donee", "done ()", "done (a) (b)")
//                                                          -> { status:<lowered raw>, qualifier:null, canonical:false }
// Narrow by construction: the leading token MUST be a canonical AC_STATUS_ENUM
// member and there MUST be exactly ONE non-empty trailing parenthetical with no
// nested parentheses. Base status drives placement, progress, and drift terminal
// classification; the qualifier is preserved (never silently dropped).
export function normalizeAcStatus(raw) {
  const value = String(raw ?? '').trim().toLowerCase();
  const m = value.match(/^([a-z][a-z-]*)\s*\((.+)\)$/);
  if (m) {
    const token = m[1].trim();
    const qualifier = m[2].trim();
    if (AC_STATUS_ENUM.has(token) && qualifier !== ''
        && !qualifier.includes('(') && !qualifier.includes(')')) {
      return { status: token, qualifier, canonical: true };
    }
    return { status: value, qualifier: null, canonical: false };
  }
  if (AC_STATUS_ENUM.has(value)) return { status: value, qualifier: null, canonical: true };
  return { status: value, qualifier: null, canonical: false };
}
export const DOC_TYPE_ENUM = new Set([
  'issue', 'change', 'prd', 'decision', 'spec', 'rfc', 'techdebt',
  'plan', 'release', 'research', 'requirement',
  // RFC-0003 / SPEC-0002: canonicalization layer
  'canonical', 'archived',
  // spec-product-docs-capability-model D1/D2: the product doc family
  // (docs/product/<capability>.md), the SECOND doc family on the shared
  // DOC_FAMILIES scan-admit primitive (see below).
  'product',
]);

// --- spec-product-docs-capability-model D1 (SEAM-1) --------------------------
//
// The shared doc-family scan-admit primitive. Both docs-audit-core.mjs
// (scanAuditDocs) AND generate-docs-index.mjs consume this SAME registry —
// one config, two consumers, no parallel scan/index/drift code. A doc family
// is admitted to the scan (slug-named, no numeric ID prefix required) and
// placed under its own dedicated INDEX section, keyed by directory prefix.
// `dir` MUST end in '/' and is matched against a toPosix-normalized relative
// path (rel.startsWith(dir)). Deleting an entry here drops that family from
// BOTH engines in lockstep (anti-duplication proof, Spec-AC-02).
export const DOC_FAMILIES = [
  { type: 'canonical', dir: 'docs/canonical/', indexSection: 'Canonical layer' },
  { type: 'product', dir: 'docs/product/', indexSection: 'Product' },
];

// slugFamilyForPath(rel) -> the DOC_FAMILIES entry whose dir prefixes `rel`,
// or null. `rel` must already be POSIX-normalized (toPosix) — every call
// site in docs-audit-core.mjs / generate-docs-index.mjs normalizes before
// calling this.
export function slugFamilyForPath(rel) {
  const s = String(rel ?? '');
  return DOC_FAMILIES.find((f) => s.startsWith(f.dir)) ?? null;
}

// RFC-0003 / SPEC-0002 — fixed hybrid layer sections, in order. The canonical
// synthesizer must emit exactly these level-2 headings in this order, and
// any content classified `superseded` belongs only under the last one.
// RFC-0011 (delta-spec lifecycle): `Requirements` joins as the SECOND fixed
// section — the per-domain requirements contract and the close-time
// delta-merge target. Explicit contract tightening: pre-RFC-0011 canonical
// docs re-enter compliance via `docs-canon.mjs --phase2 --resync`.
export const CANONICAL_SECTIONS = [
  'Overview / Intent',
  'Requirements',
  'UI',
  'Processes / Behavior',
  'Data model',
  'Superseded decisions',
];

// A domain slug is lowercased, starts alnum, then alnum/hyphen (RFC-0003 step 7).
export const DOMAIN_SLUG_RE = /^[a-z0-9][a-z0-9-]*$/;

// --- RFC-0011 (delta-spec lifecycle) — canonical Requirements contract ------
//
// A requirement id is `REQ-<DOMAIN>-NNN`: <DOMAIN> is the uppercase
// kebab→snake derivation of the canonical doc's domain slug
// ("auth" -> "AUTH", "oauth2-login" -> "OAUTH2_LOGIN"; see
// domainToReqDomain), NNN a per-domain sequential number zero-padded to at
// least three digits (unbounded — never capped at 999). Because the derived
// domain token contains underscores only, the trailing `-NNN` boundary stays
// unambiguous even for slugs containing digits. Ids are STABLE: never
// renumbered and never reused; a removed requirement retires its id (gaps are
// legal). Shape reference: .aai/templates/CANONICAL_TEMPLATE.md.
export const REQ_ID_RE = /^REQ-[A-Z0-9][A-Z0-9_]*-\d{3,}$/;
// Requirement heading inside `## Requirements`: `### REQ-<DOMAIN>-NNN — <title>`
export const REQ_HEADING_RE = /^###\s+(REQ-[A-Z0-9][A-Z0-9_]*-\d{3,})\s+—\s+(\S.*?)\s*$/;
// Provenance line: names the spec that merged the requirement into the
// canonical layer (the delta merge writes it at PR ceremony); `Provenance: —` (or an
// empty value) is the defined not-yet-merged state.
const REQ_PROVENANCE_RE = /^Provenance:\s*(.*)$/;

// Derive the REQ id domain token from a canonical domain slug:
// uppercase, kebab→snake. Throws on a non-slug input (fail fast, art. 4).
export function domainToReqDomain(slug) {
  const s = String(slug ?? '').trim();
  if (!DOMAIN_SLUG_RE.test(s)) {
    throw new Error(`domainToReqDomain: "${s}" is not a valid domain slug (${DOMAIN_SLUG_RE})`);
  }
  return s.toUpperCase().replace(/-/g, '_');
}

// Exact inverse of domainToReqDomain: reverse a REQ id domain token back to its
// canonical domain slug (snake→kebab, lowercase). "OAUTH2_LOGIN" -> "oauth2-login",
// "AUTH" -> "auth". Because a domain slug is kebab with no underscores, the
// reversal is unambiguous. Throws on any token that does NOT round-trip to a
// DOMAIN_SLUG_RE slug — i.e. the reversal must reproduce the input under
// domainToReqDomain (fail fast, matching domainToReqDomain's convention). A
// lowercase input is not a canonical REQ domain token and is rejected (never
// silently lowercased). Consumers: parseDeltasSection here; the delta merge that
// RFC-0011 (delta-spec lifecycle) schedules for a later delivery.
export function reqDomainToSlug(token) {
  const t = String(token ?? '').trim();
  const slug = t.toLowerCase().replace(/_/g, '-');
  if (!DOMAIN_SLUG_RE.test(slug) || domainToReqDomain(slug) !== t) {
    throw new Error(`reqDomainToSlug: "${t}" does not reverse to a valid domain slug (${DOMAIN_SLUG_RE})`);
  }
  return slug;
}

// Parse the `## Requirements` section of a canonical doc body (RFC-0011).
// Returns { present, requirements, violations }:
//   - present: whether the `## Requirements` heading exists;
//   - requirements: [{ id, title, shallCount, scenarios, provenance }] —
//     provenance is null while the block reads `Provenance: —`/empty, else
//     the merging-spec ref string (the close-time delta merge fills it);
//   - violations: contract breaches (missing section, malformed `###`
//     heading, duplicate id, id/domain mismatch when `domain` is given,
//     SHALL count != 1, missing/duplicate Provenance line).
// An EMPTY section (no `###` blocks) is a VALID state — a domain may carry
// zero formalized requirements until specs declare deltas against it.
// Consumers: tests today; by design, the later RFC-0011 stages consume it
// (spec-lint Deltas validation; delta-merge + docs-audit provenance drift).
export function parseRequirementsSection(content, { domain } = {}) {
  const body = normalizeNewlines(content);
  const violations = [];
  const requirements = [];

  const m = body.match(/(?:^|\n)##\s+Requirements\s*\n([\s\S]*?)(?=\n##\s|$)/);
  if (!m) {
    return { present: false, requirements, violations: ['missing "## Requirements" section'] };
  }
  const section = m[1];
  const expectedDomain = domain != null ? domainToReqDomain(domain) : null;

  // split into blocks at level-3 headings; text before the first heading is
  // skeleton prose (placeholder/comment) and carries no requirement.
  const lines = section.split('\n');
  const seen = new Set();
  let current = null; // { id, title, lines: [] }
  const flush = () => {
    if (!current) return;
    const { id, title, lines: blockLines } = current;
    let shallCount = 0;
    const scenarios = [];
    let provenance;
    let provenanceSeen = 0;
    for (const line of blockLines) {
      const sc = line.match(/^-\s+Scenario:\s*(.+)$/);
      if (sc) { scenarios.push(sc[1].trim()); continue; }
      const pv = line.match(REQ_PROVENANCE_RE);
      if (pv) {
        provenanceSeen += 1;
        const v = pv[1].trim();
        provenance = (v === '' || v === '—' || v === '-') ? null : v;
        continue;
      }
      if (/\bSHALL\b/.test(line)) shallCount += 1;
    }
    if (shallCount !== 1) {
      violations.push(`${id}: exactly one SHALL statement required (found ${shallCount})`);
    }
    if (provenanceSeen === 0) {
      violations.push(`${id}: missing "Provenance:" line (use "Provenance: —" until a delta merge fills it)`);
    } else if (provenanceSeen > 1) {
      violations.push(`${id}: duplicate "Provenance:" line`);
    }
    if (expectedDomain != null) {
      const tok = id.replace(/^REQ-/, '').replace(/-\d+$/, '');
      if (tok !== expectedDomain) {
        violations.push(`${id}: domain token "${tok}" does not match doc domain "${expectedDomain}"`);
      }
    }
    requirements.push({
      id, title, shallCount, scenarios,
      provenance: provenance === undefined ? null : provenance,
    });
    current = null;
  };

  for (const line of lines) {
    if (/^###\s/.test(line)) {
      flush();
      const h = line.match(REQ_HEADING_RE);
      if (!h) {
        violations.push(`malformed requirement heading "${line.trim()}" (expected "### REQ-<DOMAIN>-NNN — <title>")`);
        current = null;
        continue;
      }
      if (seen.has(h[1])) violations.push(`duplicate requirement id ${h[1]}`);
      seen.add(h[1]);
      current = { id: h[1], title: h[2], lines: [] };
      continue;
    }
    if (current) current.lines.push(line);
  }
  flush();

  return { present: true, requirements, violations };
}

// Parse the optional SPEC `## Deltas` section (RFC-0011, delta-spec lifecycle).
// A SPEC may declare intended requirement changes as level-3 delta blocks, each
// an operation on ONE canonical requirement; spec-lint checks their SHAPE and
// the later delta merge consumes the SAME parsed `deltas` to resolve targets, so
// the grammar is implemented ONCE (mirrors parseRequirementsSection).
//
// Returns { present, deltas, violations }:
//   - present: whether an EXACT `## Deltas` heading exists (nothing else on the
//     line, so `## Deltas Rationale` never matches);
//   - deltas: one entry per block with a recognized op —
//     { op, id, domain, slug, title, shallCount, scenarios }. `op` is
//     ADDED|MODIFIED|REMOVED; `id` the full REQ-… string as authored (no NNN for
//     ADDED); `domain` the uppercase-snake token (null when underivable/malformed);
//     `slug` the reversed kebab slug (null when underivable); `title` null for
//     REMOVED;
//   - violations: [{ code, detail, line }] — the D2 finding codes, most-specific
//     first: delta-op-invalid, delta-added-numbered, delta-id-malformed,
//     delta-domain-underivable, delta-shall-count, delta-scenario-malformed,
//     delta-duplicate.
//
// SHAPE ONLY — this asserts nothing about the live canonical layer (does the
// MODIFIED/REMOVED id exist? is the target doc present?). Cross-doc resolution
// and the NNN assignment for ADDED belong to the delta merge. An absent section
// -> { present:false, deltas:[], violations:[] }; a present-but-empty section
// (no `###` blocks) is a VALID state -> { present:true, deltas:[], violations:[] }.
// Reuses REQ_ID_RE and reqDomainToSlug so a delta id is exactly an id the
// canonical layer accepts (single source of truth).
// Blank out HTML-comment regions while preserving line count (each stripped
// char except newlines becomes empty), so line numbers reported downstream stay
// accurate. Commented-out content is INACTIVE by author intent — a `## Deltas`
// example shipped commented in SPEC_TEMPLATE, or a delta block an author
// comments out to disable it, must not be parsed as live content.
export function stripHtmlComments(content) {
  return String(content).replace(/<!--[\s\S]*?-->/g, (m) => m.replace(/[^\n]/g, ''));
}

export function parseDeltasSection(content) {
  const lines = stripHtmlComments(normalizeNewlines(content)).split('\n');
  const deltas = [];
  const violations = [];

  // Locate the EXACT `## Deltas` heading (nothing else on the line). Commented
  // headings are already blanked by stripHtmlComments, so a template-derived
  // spec that leaves the example commented reports present:false (not phantom
  // deltas) — the shape the delta merge relies on (no accidental canonical writes).
  let start = -1;
  for (let i = 0; i < lines.length; i += 1) {
    if (/^##\s+Deltas\s*$/.test(lines[i])) { start = i; break; }
  }
  if (start < 0) return { present: false, deltas, violations };

  // Gather level-3 blocks until the next level-2 heading. `^##\s` never matches
  // a `### ` line (its third char is `#`, not whitespace), so nested blocks stay in.
  const blocks = [];
  let cur = null;
  for (let i = start + 1; i < lines.length; i += 1) {
    const line = lines[i];
    if (/^##\s/.test(line)) break;
    if (/^###\s/.test(line)) {
      if (cur) blocks.push(cur);
      cur = { heading: line, lineNo: i + 1, bodyLines: [] };
      continue;
    }
    if (cur) cur.bodyLines.push(line);
  }
  if (cur) blocks.push(cur);

  const OPS = new Set(['ADDED', 'MODIFIED', 'REMOVED']);
  const numberedSeen = new Set();    // full REQ-<DOMAIN>-NNN ids already targeted
  const addedTitleSeen = new Set();  // `${domain}\u0000${title.toLowerCase()}`

  for (const b of blocks) {
    const V = (code, detail) => violations.push({ code, detail, line: b.lineNo });
    const hm = b.heading.match(/^###\s+(\S+)(?:\s+(.*\S))?\s*$/);
    const op = hm ? hm[1] : '';
    if (!OPS.has(op)) {
      V('delta-op-invalid', `delta heading "${b.heading.trim()}" — first token must be ADDED, MODIFIED, or REMOVED`);
      continue;
    }
    const rest = (hm && hm[2]) ? hm[2].trim() : '';

    // Body facts: SHALL-line count, scenario bullets (WHEN … THEN … validity).
    let shallCount = 0;
    const scenarios = [];
    const badScenarios = [];
    for (const bl of b.bodyLines) {
      const sc = bl.match(/^-\s+Scenario:\s*(.+)$/);
      if (sc) {
        const text = sc[1].trim();
        scenarios.push(text);
        if (!/\bWHEN\b[\s\S]*\bTHEN\b/.test(text)) badScenarios.push(text);
        continue;
      }
      if (/\bSHALL\b/.test(bl)) shallCount += 1;
    }

    // Id + title. ADDED/MODIFIED carry `<id> — <title>`; REMOVED is id-only.
    const dash = rest.split(/\s+—\s+/);
    const idToken = (dash[0] || '').trim();
    const title = dash.length > 1 ? dash.slice(1).join(' — ').trim() : null;

    let domain = null;
    let slug = null;
    if (op === 'ADDED') {
      if (/^REQ-.+-\d{3,}$/.test(idToken)) {
        V('delta-added-numbered', `ADDED id "${idToken}" carries a number — the NNN is assigned at merge, never authored`);
      } else if (!/^REQ-\S+$/.test(idToken)) {
        V('delta-id-malformed', `ADDED id "${idToken}" must be REQ-<DOMAIN> (uppercase-snake domain, no number)`);
      } else {
        const domTok = idToken.slice(4);
        try {
          slug = reqDomainToSlug(domTok);
          domain = domTok;
        } catch {
          V('delta-domain-underivable', `ADDED domain "${domTok}" does not reverse to a valid canonical slug`);
        }
      }
    } else {
      // MODIFIED / REMOVED target an EXISTING REQ-<DOMAIN>-NNN id.
      if (!REQ_ID_RE.test(idToken)) {
        V('delta-id-malformed', `${op} id "${idToken}" must match REQ-<DOMAIN>-NNN`);
      } else {
        const domTok = idToken.replace(/^REQ-/, '').replace(/-\d+$/, '');
        try {
          slug = reqDomainToSlug(domTok);
          domain = domTok;
        } catch {
          V('delta-domain-underivable', `${op} domain "${domTok}" does not reverse to a valid canonical slug`);
        }
      }
    }

    // Body-shape rules.
    if (op === 'REMOVED') {
      if (shallCount > 0 || scenarios.length > 0 || title != null) {
        V('delta-shall-count', `REMOVED block for "${idToken}" must be empty — no title, SHALL line, or scenario`);
      }
    } else {
      if (shallCount !== 1) {
        V('delta-shall-count', `${op} block for "${idToken}" must carry exactly one SHALL line (found ${shallCount})`);
      }
      for (const bad of badScenarios) {
        V('delta-scenario-malformed', `scenario "${bad}" must match "WHEN … THEN …"`);
      }
    }

    // Duplicate targeting.
    if (REQ_ID_RE.test(idToken)) {
      if (numberedSeen.has(idToken)) V('delta-duplicate', `${idToken} is targeted by more than one delta block`);
      else numberedSeen.add(idToken);
    }
    if (op === 'ADDED' && domain != null && title != null) {
      const key = `${domain}\u0000${title.toLowerCase()}`;
      if (addedTitleSeen.has(key)) V('delta-duplicate', `ADDED title "${title}" collides with another ADDED in domain ${domain}`);
      else addedTitleSeen.add(key);
    }

    deltas.push({ op, id: idToken, domain, slug, title, shallCount, scenarios });
  }

  return { present: true, deltas, violations };
}

// Doc IDs in filenames: PREFIX-DIGITS plus compound forms with letter
// segments between prefix and number (SPEC-CHANGE-027, DECISION-RFC-002,
// SPEC-PROC-10, DECISION-SPEC-FE-13). The lookahead stops half-matches
// like SPEC-001abc (CHANGE-0001 D1).
export const DOC_ID_RE = /^([A-Z]+(?:-[A-Z]+)*-\d{1,5}(?:-\d+)?)(?=[-.])/;

// Review-By accepts ISO dates, skill literals, <label>:<date> combos
// (CHANGE-0001 D4), or "<actor> <method>" composition where the actor is a
// Claude model id or human/operator identity (CHANGE-0002 D10). Only dated
// forms feed overdue checks. A bare actor without a method is invalid —
// the method is what asserts the AC was validated.
export const REVIEW_BY_LABELS = new Set(['tdd', 'loop', 'code-review', 'manual', 'deferred']);
export const REVIEW_BY_METHODS = new Set([
  ...REVIEW_BY_LABELS, 'playwrightsuites', 'validation', 'tdd-snapshot-scripts',
]);
const REVIEW_BY_ACTOR_RE = /^(?:claude-(?:sonnet|opus|haiku|fable)-\d+(?:-\d+)?|(?:human|operator)(?::[\w.-]+)?)$/i;

function parseMethodToken(token, methods) {
  const combo = token.match(/^([A-Za-z][\w-]*):(\d{4}-\d{2}-\d{2})$/);
  if (combo && methods.has(combo[1].toLowerCase())) {
    const d = parseISODate(combo[2]);
    if (d instanceof Date) return { date: d, label: combo[1] };
    return null;
  }
  if (methods.has(token.toLowerCase())) return { date: null, label: token };
  return null;
}

export function parseReviewBy(s, extraMethods = []) {
  if (!s || s === '—' || s === '-') return { kind: 'none', date: null, label: null, actor: null };
  const raw = String(s).trim();
  const methods = extraMethods.length
    ? new Set([...REVIEW_BY_METHODS, ...extraMethods.map(m => String(m).toLowerCase())])
    : REVIEW_BY_METHODS;

  const tokens = raw.split(/\s+/);
  if (tokens.length === 2 && REVIEW_BY_ACTOR_RE.test(tokens[0])) {
    const method = parseMethodToken(tokens[1], methods);
    if (method) return { kind: 'actor-method', date: method.date, label: method.label, actor: tokens[0] };
    return { kind: 'invalid', date: null, label: null, actor: null, raw };
  }
  if (tokens.length > 1) return { kind: 'invalid', date: null, label: null, actor: null, raw };

  // single-token forms (CHANGE-0001 D4): bare labels stay on the narrow
  // whitelist; combos accept extended methods
  const combo = raw.match(/^([A-Za-z][\w-]*):(\d{4}-\d{2}-\d{2})$/);
  if (combo && methods.has(combo[1].toLowerCase())) {
    const d = parseISODate(combo[2]);
    if (d instanceof Date) return { kind: 'combo', date: d, label: combo[1], actor: null };
    return { kind: 'invalid', date: null, label: null, actor: null, raw };
  }
  if (REVIEW_BY_LABELS.has(raw.toLowerCase())) return { kind: 'label', date: null, label: raw, actor: null };
  const d = parseISODate(raw);
  if (d instanceof Date) return { kind: 'date', date: d, label: null, actor: null };
  return { kind: 'invalid', date: null, label: null, actor: null, raw };
}

// Filename ID extraction (CHANGE-0002 D14/D15). Returns the primary ID,
// related IDs encoded in the same filename (numeric siblings like
// PRD-022-024-025, embedded shapes like PRD-022-TEST-021-...), and a scope
// when the segment after the type prefix is a category (PHASE-0 etc.) —
// category-scoped files get the full filename slug as their unique ID.
export const DEFAULT_CATEGORY_PREFIXES = ['PHASE', 'MILESTONE', 'EPIC'];

export function extractDocIds(fileName, categoryPrefixes = DEFAULT_CATEGORY_PREFIXES) {
  const name = fileName.replace(/\.md$/i, '');
  const m = name.match(/^([A-Z]+(?:-[A-Z]+)*)-(\d{1,5})(?=-|$)/);
  if (!m) return null;
  const prefixSegs = m[1].split('-');
  const lastSeg = prefixSegs[prefixSegs.length - 1];
  if (prefixSegs.length >= 2 && categoryPrefixes.includes(lastSeg)) {
    return { primary: name, related: [], scope: `${lastSeg}-${m[2]}` };
  }
  const primary = `${m[1]}-${m[2]}`;
  const related = [];
  let rest = name.slice(primary.length);
  let sib;
  while ((sib = rest.match(/^-(\d{1,5})(?=-|$)/))) {
    related.push(`${m[1]}-${sib[1]}`);
    rest = rest.slice(sib[0].length);
  }
  for (const g of rest.matchAll(/(?:^|-)([A-Z]+(?:-[A-Z]+)*-\d{1,5})(?=-|$)/g)) {
    related.push(g[1]);
  }
  return { primary, related, scope: null };
}

// Legacy body freeze marker tolerance (CHANGE-0001 D2). Matches the forms
// seen in real projects: "SPEC-FROZEN: true", "**SPEC-FROZEN:** true",
// "**SPEC-FROZEN**: true", "📋 SPEC-FROZEN: true". Upstream templates
// dropped the marker in RFC-0001; this exists only for legacy docs.
const SPEC_FROZEN_TRUE_RE = /SPEC-FROZEN\s*(?::\s*(?:\*\*)?|\*\*\s*:)\s*true\b/i;

export function specFrozenInBody(content) {
  return SPEC_FROZEN_TRUE_RE.test(content);
}

// NB-4 (validation-round2, spec-roadmap-takes-direction): fs.readdirSync
// order is NOT a sorted guarantee, so a consumer that stops at the FIRST
// match for a duplicated id (resolveDoc in roadmap-propose.mjs, findDoc in
// ride-select.mjs) used to get an answer that depended on directory-entry
// order rather than on anything about the documents themselves. Sorting each
// directory's entries by name before recursing makes every walk() traversal
// (and therefore every first-match consumer built on it) deterministic and
// reproducible across machines/filesystems, not just "usually alphabetical
// by accident" as it was before.
export function walk(dir, out = []) {
  if (!fs.existsSync(dir)) return out;
  const entries = fs.readdirSync(dir, { withFileTypes: true })
    .sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(full, out);
    else if (entry.isFile() && entry.name.endsWith('.md') && entry.name !== 'INDEX.md' && entry.name !== '.gitkeep') {
      out.push(full);
    }
  }
  return out;
}

// True when `root` is inside a git work tree. The SAME predicate
// allocate-doc-number.mjs's own guardDocFiles gate already uses (git
// rev-parse --is-inside-work-tree), exported here so a second generator does
// not reimplement it (spec-close-ceremony-sweep D3).
export function isGitWorkTree(root) {
  try {
    return execFileSync(
      'git', ['-C', root, 'rev-parse', '--is-inside-work-tree'],
      { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] },
    ).trim() === 'true';
  } catch {
    return false;
  }
}

// existsOnDisk(p) -> true/false for "the path is there to read", but ONLY
// for the ordinary-dirty-tree shape (ENOENT): a tracked path git's INDEX
// still names after the file was moved, renamed or deleted on disk without
// staging either side of the move — exactly what `docs-canon.mjs` phase 2
// (and a plain `mv`/`rm`) produce, in every dirty tree, all the time. Any
// OTHER stat failure (EACCES, ELOOP, ENOTDIR, ...) is NOT that shape and is
// rethrown rather than swallowed — "could not look" must never read as
// "nothing to find" (spec-close-ceremony-sweep D9's own class, applied here
// to the walk itself, not only to the AC-table shape check it was written
// for).
function existsOnDisk(p) {
  try {
    fs.statSync(p);
    return true;
  } catch (e) {
    if (e && e.code === 'ENOENT') return false;
    throw e;
  }
}

// walkTracked(root, dir) -> absolute paths of every git-TRACKED .md file
// under root/dir that ALSO exists on disk right now (recursive; excludes
// INDEX.md and .gitkeep, the same filter walk() applies), replacing a
// working-tree readdir/walk with `git ls-files` (spec-close-ceremony-sweep
// D3, M8: a generated page must be built from what git tracks, never from an
// untracked draft or one machine's scratch file sitting in the working
// tree). The tracked set and the on-disk set differ in every dirty tree —
// this is the ONE place that reconciles them (Spec-AC-22 robustness
// contract, spec-close-ceremony-sweep TEST-576): a tracked-but-vanished path
// is SKIPPED, never handed to a caller's `readFileSync` to crash on: the
// walk enumerates what git tracks and reads what exists. Outside a git work
// tree, degrades to walk() with a NOTE on stderr naming the fallback
// (degrade-with-NOTE convention, .aai/AGENTS.md) — a non-git consumer of the
// generator still gets a best-effort index rather than an empty one.
export function walkTracked(root, dir) {
  if (!isGitWorkTree(root)) {
    console.error(`NOTE: ${root} is not a git work tree — ${dir} falls back to a working-tree walk (untracked files may be included).`);
    return walk(path.join(root, dir));
  }
  let listing;
  try {
    listing = execFileSync('git', ['-C', root, 'ls-files', '-z', '--', dir], { encoding: 'utf8' });
  } catch {
    console.error(`NOTE: "git ls-files -- ${dir}" failed under ${root} — falling back to a working-tree walk (untracked files may be included).`);
    return walk(path.join(root, dir));
  }
  const out = [];
  for (const rel of listing.split('\0')) {
    if (!rel || !rel.endsWith('.md')) continue;
    const base = path.basename(rel);
    if (base === 'INDEX.md' || base === '.gitkeep') continue;
    const abs = path.join(root, rel);
    if (!existsOnDisk(abs)) continue;
    out.push(abs);
  }
  return out.sort();
}

// isTrackedFile(root, relPath) -> true when relPath is present in root's git
// index (spec-close-ceremony-sweep Spec-AC-23): a generated, TRACKED page
// must never carry a value derived from an untracked, one-machine input
// (docs/ai/STATE.yaml is gitignored by every project this layer vendors
// into — M8 measured the committed overview-data.json baking in exactly
// that). Outside a git work tree there is no index to consult to tell
// tracked from untracked, so this degrades to true (permissive — same
// direction walkTracked()'s own degrade takes, matching pre-existing
// behavior for a non-git consumer) rather than blinding every caller.
export function isTrackedFile(root, relPath) {
  if (!isGitWorkTree(root)) return true;
  try {
    execFileSync(
      'git', ['-C', root, 'ls-files', '--error-unmatch', '--', relPath],
      { encoding: 'utf8', stdio: ['ignore', 'ignore', 'ignore'] },
    );
    return true;
  } catch {
    return false;
  }
}

export function parseFrontmatter(content) {
  content = normalizeNewlines(content);
  if (!content.startsWith('---\n')) return null;
  const end = content.indexOf('\n---', 4);
  if (end < 0) return null;
  const block = content.slice(4, end);
  const fm = {};
  let currentKey = null;
  let nested = null;
  let nestedKey = null;   // last scalar key seen INSIDE a nested object (e.g. links.pr)
  let list = null;
  for (const rawLine of block.split('\n')) {
    if (!rawLine.trim() || rawLine.trim().startsWith('#')) continue;
    if (rawLine.startsWith('  ')) {
      if (currentKey == null) continue;
      // YAML block list item: "  - value" (RFC-0003 sources:, links lists).
      const li = rawLine.trim().match(/^-\s*(.*)$/);
      if (li) {
        const item = li[1].trim().replace(/^["']|["']$/g, '');
        // The item belongs to the most recent scalar key at the deeper indent: a
        // NESTED key (e.g. links.pr) when we are inside a nested object, else the
        // top-level currentKey list (e.g. RFC-0003 sources:). Previously a block
        // item under a nested key clobbered the WHOLE nested object with a fresh
        // list, silently DROPPING sibling scalar keys like links.rfc /
        // links.requirement — which broke every reverse-link consumer.
        if (nested != null && nestedKey != null) {
          if (!Array.isArray(nested[nestedKey])) nested[nestedKey] = [];
          if (item !== '') nested[nestedKey].push(item);
        } else {
          if (list == null) { list = []; fm[currentKey] = list; }
          if (item !== '') list.push(item);
        }
        continue;
      }
      if (nested == null) { nested = {}; fm[currentKey] = nested; list = null; }
      const m = rawLine.trim().match(/^([a-zA-Z_][\w-]*):\s*(.*)$/);
      if (m) {
        nestedKey = m[1];
        const v = m[2].trim();
        if (v === '' || v === '[]') nested[m[1]] = (v === '[]') ? [] : null;
        else if (v === 'null') nested[m[1]] = null;
        else nested[m[1]] = v.replace(/^["']|["']$/g, '');
      }
      continue;
    }
    nested = null;
    nestedKey = null;
    list = null;
    const m = rawLine.match(/^([a-zA-Z_][\w-]*):\s*(.*)$/);
    if (!m) continue;
    const v = m[2].trim();
    currentKey = m[1];
    if (v === '') fm[currentKey] = null;
    else if (v === '[]') fm[currentKey] = [];
    else if (v === 'null') fm[currentKey] = null;
    else if (v.startsWith('[') && v.endsWith(']')) {
      fm[currentKey] = v.slice(1, -1).split(',').map(s => s.trim().replace(/^["']|["']$/g, '')).filter(Boolean);
    } else fm[currentKey] = v.replace(/^["']|["']$/g, '');
  }
  return fm;
}

export function parseAcTable(content) {
  // SPEC-0007 — normalize once at entry so the `.split('\n')` row scan below
  // yields identical cells for LF / CRLF / lone-CR (and no value carries \r).
  content = normalizeNewlines(content);
  // Find "## Acceptance Criteria Status" section, then the first markdown table.
  // Anchor the heading to line-start (string start or after a newline) so a prose
  // mention of `## Acceptance Criteria Status` in backticks — common in meta-docs
  // that document the AC-table format — does not shadow the real heading. The `$`
  // semantics are unchanged (no `m` flag), so the non-greedy capture still runs to
  // the next line-start `## ` heading or end of string.
  const sectionRe = /(?:^|\n)##\s+Acceptance Criteria Status\b[^\n]*\n([\s\S]+?)(?=\n##\s|\n*$)/i;
  const m = content.match(sectionRe);
  if (!m) return { hasGate: false, rows: [], declaredIds: [] };
  const section = m[1];
  const lines = section.split('\n').filter(l => l.trim().startsWith('|'));
  if (lines.length < 2) return { hasGate: false, rows: [], declaredIds: [] };
  const header = lines[0].split('|').map(c => c.trim()).filter(Boolean);
  const hasGate = header.some(c => c === 'Review-By');
  if (!hasGate) return { hasGate: false, rows: [], declaredIds: [] };
  const sepIdx = lines.findIndex((l, i) => i > 0 && /^\|\s*[-:|\s]+\|/.test(l));
  if (sepIdx < 0) return { hasGate: true, rows: [], declaredIds: [] };
  const rows = [];
  // declaredIds is drawn from the SAME line set the parser walks — a row whose
  // cell-count breaks (e.g. a literal or escaped pipe) is still counted as
  // declared, so a consumer can reconcile declared-vs-parsed and never
  // silently lose an AC. Mirrors parseLeanAcTable's identical discipline
  // (docs-audit-core F1): one source of truth for both table shapes.
  const declaredIds = [];
  for (const line of lines.slice(sepIdx + 1)) {
    const idm = line.match(/^\s*\|\s*(Spec-AC-\d+)\b/);
    if (idm) declaredIds.push(idm[1]);
    const cells = line.split('|').map(c => c.trim()).slice(1, -1);
    if (cells.length !== header.length) continue;
    const row = {};
    header.forEach((h, i) => { row[h] = cells[i]; });
    if (!row['Spec-AC'] || row['Spec-AC'].startsWith('Spec-AC-xx') || row['Spec-AC'].startsWith('<')) continue;
    rows.push(row);
  }
  return { hasGate: true, rows, declaredIds };
}

// spec-l1-close-gate D1 — lean AC table for ceremony_level 0/1 docs
// (RFC-0009 / SPEC-0030 WORKFLOW ceremony table: "lean SPEC (AC table only) +
// justification"). Recognizes the first markdown table under a heading line
// that is exactly `## Acceptance Criteria` or `## Acceptance Criteria Status`
// (case-insensitive; nothing else on the heading line, so `## Acceptance
// Criteria Mapping` never matches) whose header row has BOTH a `Spec-AC` and a
// `Status` column. `Review-By` / `Evidence` columns are OPTIONAL — the caller
// validates them only when present. Placeholder rows are skipped exactly as in
// parseAcTable. Returns { hasLean, rows }. Lean tables never trip
// detectNearMissAcTable by construction (no Review-By/Evidence-like columns).
export function parseLeanAcTable(content) {
  content = normalizeNewlines(content);
  const sectionRe = /(?:^|\n)##\s+Acceptance Criteria(?:\s+Status)?[ \t]*\n([\s\S]+?)(?=\n##\s|\n*$)/i;
  const m = content.match(sectionRe);
  if (!m) return { hasLean: false, rows: [], declaredIds: [] };
  const lines = m[1].split('\n').filter(l => l.trim().startsWith('|'));
  if (lines.length < 2) return { hasLean: false, rows: [], declaredIds: [] };
  const header = lines[0].split('|').map(c => c.trim()).filter(Boolean);
  if (!header.includes('Spec-AC') || !header.includes('Status')) return { hasLean: false, rows: [], declaredIds: [] };
  const sepIdx = lines.findIndex((l, i) => i > 0 && /^\s*\|\s*[-:|\s]+\|/.test(l));
  if (sepIdx < 0) return { hasLean: true, rows: [], declaredIds: [] };
  const rows = [];
  // declaredIds is drawn from the SAME line set the parser walks — a row whose
  // cell-count breaks (e.g. a literal pipe) is still counted as declared, so a
  // consumer can reconcile declared-vs-parsed and never silently lose an AC.
  // No sibling regex to drift from (docs-audit-core F1): one source of truth.
  const declaredIds = [];
  for (const line of lines.slice(sepIdx + 1)) {
    const idm = line.match(/^\s*\|\s*(Spec-AC-\d+)\b/);
    if (idm) declaredIds.push(idm[1]);
    const cells = line.split('|').map(c => c.trim()).slice(1, -1);
    if (cells.length !== header.length) continue;
    const row = {};
    header.forEach((h, i) => { row[h] = cells[i]; });
    if (!row['Spec-AC'] || row['Spec-AC'].startsWith('Spec-AC-xx') || row['Spec-AC'].startsWith('<')) continue;
    rows.push(row);
  }
  return { hasLean: true, rows, declaredIds };
}

// --- Test Plan table + spec content identity (CHANGE-0120) --------------------

// Split a markdown table line into RAW cells (untrimmed, still carrying the
// leading/trailing empty elements a `|`-bounded row produces — the same
// shape a plain `line.split('|')` would return), honoring an escaped `\|`
// inside a cell as literal text rather than a column boundary. The ONE
// escaping rule every table-cell splitter in this repo shares (D1's rule
// applied to table parsing): splitTableCells below builds on it, and
// spec-contract-hash.mjs's blankTableSection (remediation round 7, Codex
// P1, PR #384) reuses this SAME function directly, rather than a second
// hand-rolled splitter, so an escaped pipe inside a Test Plan/AC cell (e.g.
// a sed mutation expression containing `\|\|`) can never desynchronize the
// two readers of the same table.
export function splitRawTableCells(line) {
  return String(line).split(/(?<!\\)\|/);
}

// Split a markdown table line into TRIMMED cells, honoring escaped pipes
// (`\|`). Owned here because BOTH spec-lint's Test Plan reader and the
// content-hash below must agree on what a cell IS (a divergence would make
// the dispatcher's no-delta verdict disagree with the lint the same table
// just passed).
export function splitTableCells(line) {
  const parts = splitRawTableCells(line).map((c) => c.trim());
  return parts.slice(1, parts.length - 1);
}

// 1-based line number of a character offset in normalized content.
function lineNumberAt(norm, offset) {
  return norm.slice(0, offset).split('\n').length;
}

// Header cell text (lower-cased, trimmed) -> row key. Resolving BY NAME
// (SPEC-DRAFT spec-mutation-gate-for-tests D15) is what lets a column be
// INSERTED anywhere (a Mutation column between Description and Status, e.g.)
// without silently shifting every cell after it — the exact defect measured
// against the old positional reader (measurement 14 in that spec).
const TEST_PLAN_HEADER_MAP = {
  'test id': 'testId',
  'spec-ac': 'acCell',
  'type': 'typeCell',
  'file path (expected)': 'fileCell',
  'file path': 'fileCell', // tolerate a header without the "(expected)" suffix
  'description': 'descriptionCell',
  'mutation': 'mutationCell',
  'status': 'statusCell',
};

// resolveTestPlanHeaderKey(headerText) -> canonical row key, or null.
// Remediation round 3 NB-1 (SPEC-DRAFT spec-mutation-gate-for-tests): the map
// above is a CLOSED exact-match table, so a header spelled differently than
// the template's own (e.g. SPEC-0062's "File path (existing suite)") yields
// '' for that whole cell — silently, for every row. Prefix-matched for the
// columns measured to vary with a parenthetical suffix or vendor wording
// (`test id*`, `spec-ac*`, `file path*`, `mutation*`, `status*`); `type` and
// `description` stay exact — neither varies in the corpus, and a prefix match
// on `type` would swallow an unrelated future column ("type of change", say).
export function resolveTestPlanHeaderKey(headerText) {
  const h = String(headerText ?? '').trim().toLowerCase();
  if (!h) return null;
  if (h.startsWith('test id')) return 'testId';
  if (h.startsWith('spec-ac')) return 'acCell';
  if (h === 'type') return 'typeCell';
  if (h.startsWith('file path')) return 'fileCell';
  if (h === 'description') return 'descriptionCell';
  if (h.startsWith('mutation')) return 'mutationCell';
  if (h.startsWith('status')) return 'statusCell';
  return null;
}

// Parse the `## Test Plan` table: rows whose first cell is TEST-xxx.
// Returns { present, rows: [{ testId, acCell, typeCell, fileCell,
// descriptionCell, mutationCell, statusCell, header, line }] }. `line` is
// 1-based in the NORMALIZED content, matching every other parser in this
// module.
//
// Columns are resolved BY NAME from the table's own header row (the first
// table line whose cells include "Test ID", case-insensitively) — never by
// position. `testId`/`acCell`/`typeCell`/`fileCell` are kept byte-identical
// for every existing six-column table (the CHANGE-0120 shape `specContentHash`
// below and spec-lint's Test Plan walk both already consume); a seventh
// `Mutation` column, in any position, is additive. A table with no locatable
// header row (hand-edited/malformed) degrades to the original fixed CHANGE-
// 0120 positions 0-3 rather than dropping every row.
export function parseTestPlanTable(content) {
  const norm = normalizeNewlines(content);
  const m = norm.match(/(?:^|\n)##\s+Test Plan\b[^\n]*\n([\s\S]+?)(?=\n##\s|\n*$)/i);
  if (!m) return { present: false, rows: [] };
  const sectionStart = m.index + m[0].indexOf(m[1]);
  const lines = m[1].split('\n');

  let headerCells = null;
  let headerLineNo = null;
  let offsetToHeader = 0;
  for (const line of lines) {
    if (!line.trim().startsWith('|')) { offsetToHeader += line.length + 1; continue; }
    const cells = splitTableCells(line);
    if (cells.some((c) => resolveTestPlanHeaderKey(c) === 'testId')) {
      headerCells = cells;
      headerLineNo = lineNumberAt(norm, sectionStart + offsetToHeader);
      break;
    }
    offsetToHeader += line.length + 1;
  }

  const colIndex = {};
  // NB-1: a header cell this reader does not recognize is collected here
  // (never silently dropped) so a caller (spec-lint's `test-plan-header-
  // unmapped` finding) can name it — the old exact-match map just returned
  // '' for that whole column with nothing to grep.
  const unrecognizedHeaderCells = [];
  if (headerCells) {
    headerCells.forEach((h, i) => {
      const key = resolveTestPlanHeaderKey(h);
      if (key) {
        if (!(key in colIndex)) colIndex[key] = i;
      } else if (h.trim()) {
        unrecognizedHeaderCells.push(h.trim());
      }
    });
    // Positional fallback (NB-1): an unrecognized header cell must not
    // silently drop one of the four byte-identical CHANGE-0120 columns —
    // fall back to the original fixed position for exactly those four keys,
    // and only when the header row is actually wide enough to carry it.
    const FIXED_POSITIONS = { testId: 0, acCell: 1, typeCell: 2, fileCell: 3 };
    for (const key of Object.keys(FIXED_POSITIONS)) {
      if (!(key in colIndex) && headerCells.length > FIXED_POSITIONS[key]) {
        colIndex[key] = FIXED_POSITIONS[key];
      }
    }
  } else {
    // No header row located: fall back to the original fixed positions so a
    // malformed table still yields the four fields every existing consumer
    // has always gotten, rather than nothing.
    colIndex.testId = 0; colIndex.acCell = 1; colIndex.typeCell = 2; colIndex.fileCell = 3;
  }
  const cellAt = (cells, key) => {
    const idx = colIndex[key];
    return idx === undefined ? '' : (cells[idx] ?? '');
  };

  const rows = [];
  let offset = 0;
  for (const line of lines) {
    const lineNo = lineNumberAt(norm, sectionStart + offset);
    offset += line.length + 1;
    if (!line.trim().startsWith('|')) continue;
    const cells = splitTableCells(line);
    const testId = cellAt(cells, 'testId');
    if (!/^TEST-\d+$/.test(testId)) continue;
    // typeCell/fileCell: captured for the confirm hash (re-validation R3: a
    // re-plan retargeting a test's file or type must count as a delta);
    // absent columns hash as ''.
    rows.push({
      testId,
      acCell: cellAt(cells, 'acCell'),
      typeCell: cellAt(cells, 'typeCell'),
      fileCell: cellAt(cells, 'fileCell'),
      descriptionCell: cellAt(cells, 'descriptionCell'),
      mutationCell: cellAt(cells, 'mutationCell'),
      statusCell: cellAt(cells, 'statusCell'),
      header: headerCells ?? [],
      line: lineNo,
    });
  }
  return { present: true, rows, unrecognizedHeaderCells, headerLine: headerLineNo };
}

// The closed placeholder vocabulary a Mutation cell must not merely echo
// (SPEC-DRAFT spec-mutation-gate-for-tests D8): a cell holding one of these
// names no real mutation. Case-insensitive, trimmed. Empty is NOT a
// placeholder here — it is "missing", a distinct class callers report
// separately (D15 `mutation-cell-missing` vs `mutation-cell-malformed`).
const MUTATION_CELL_PLACEHOLDERS = new Set(['-', '—', 'tbd', 'pending']);

// isMutationCellPlaceholder(cell) -> true for a non-empty cell whose trimmed,
// lower-cased text is one of the placeholder tokens above. ONE definition
// shared by mutation-gate.mjs (D8's "non-empty and not a placeholder"
// precondition) and spec-lint.mjs's `mutation-cell-malformed` finding (D15),
// so the two tools can never disagree about what a placeholder IS.
export function isMutationCellPlaceholder(cell) {
  const c = String(cell ?? '').trim();
  if (!c) return false;
  return MUTATION_CELL_PLACEHOLDERS.has(c.toLowerCase());
}

// SHARED_GENERATED_PAGES — every committed page a ride's own numbering/close
// ceremony regenerates, so a tool that must recognize "a generated page just
// changed" (pr-platform.mjs's Spec-AC-30 shared-page push check today) reads
// ONE list instead of hand-maintaining its own copy that can drift from the
// real paths. Mirrors allocate-doc-number.mjs's own SPEC_PAGE_GENERATORS
// (docs/ai/overview.html + overview-data.json, docs/USER_GUIDE.md) plus
// docs/INDEX.md (generate-docs-index.mjs), docs/ai/factory-report.html +
// docs/ai/factory-report-data.json (generate-factory-report.mjs, both halves
// — the data JSON is written FIRST and UNCONDITIONALLY, the HTML is the one
// behind a --data-only flag) and docs/SKILL_CATALOG.html +
// docs/skill-catalog-data.json (generate-docs-hub.mjs, invoked via
// close-work-item.mjs's regenerateDocsHubBestEffort()) — the EIGHT pages
// close-work-item.mjs's regen tail actually writes.
//
// Amendment 20: this is the THIRD time this set's membership was hand-
// counted and the SECOND time the count was wrong (Amendment 18 said five,
// omitting the docs-hub pair; Amendment 19 said seven, omitting
// factory-report-data.json — the same html+data-JSON pair shape it had just
// corrected for the docs hub, one generator further down the same tail).
// TEST-580 (tests/skills/test-aai-pr-platform.sh) no longer asserts equality
// against a second hand-written twin of this list: it RUNS the five
// generators the regen tail invokes in an isolated scratch clone and asserts
// this set against what they are MEASURED to write. This set itself is still
// hand-written (something has to declare the authoritative membership for
// sharedPageConflicts() to import), but the ONLY thing measured against it
// now is a real generator run, not a second hand count of the same list.
//
// allocate-doc-number.mjs is `protected_paths_l3` and cannot import this
// file (or export its own local list) without a ceremony-3 ride (D1); until
// then the two lists are kept in sync BY HAND at every edit of either, not
// by a shared import both directions (its own SPEC_PAGE_GENERATORS subset —
// overview.html/overview-data.json/USER_GUIDE.md — is unaffected by the
// docs-hub or factory-report pairs, which it never named: pinned from the
// test side by test-aai-doc-numbering.sh instead, see its own comment).
export const SHARED_GENERATED_PAGES = new Set([
  'docs/INDEX.md',
  'docs/ai/overview.html',
  'docs/ai/overview-data.json',
  'docs/USER_GUIDE.md',
  'docs/ai/factory-report.html',
  'docs/ai/factory-report-data.json',
  'docs/SKILL_CATALOG.html',
  'docs/skill-catalog-data.json',
]);

export const STRATEGY_ENUM = ['loop', 'tdd', 'hybrid', 'direct', 'untested', 'undecided'];

// resolveStrategy(content, callerStrategy) -> the normalized strategy token
// (one of STRATEGY_ENUM minus 'undecided') or null. Precedence, spec-lint's
// own, reused VERBATIM (SPEC-DRAFT spec-mutation-gate-for-tests D9: applicability
// is "read with spec-lint.mjs's own precedence, never a private parser"): an
// explicit caller-supplied value (already validated by the caller, e.g.
// spec-lint's --strategy) first, then frontmatter `strategy:`, then the
// `- Strategy: <v>` body line SPEC_TEMPLATE writes under `## Implementation
// strategy`. Absent/unrecognized/`undecided` -> null; callers fail open on
// null rather than guess.
export function resolveStrategy(content, callerStrategy = null) {
  const norm = normalizeNewlines(content);
  const fm = parseFrontmatter(norm) ?? {};
  const bodyStrategy = norm.match(/^-\s*Strategy:\s*(\S+)/m);
  const fmStrategy = fm.strategy === undefined || fm.strategy === null ? null : String(fm.strategy);
  const declared = callerStrategy ?? fmStrategy ?? (bodyStrategy ? bodyStrategy[1] : null);
  const declaredLc = declared ? String(declared).toLowerCase() : null;
  return STRATEGY_ENUM.includes(declaredLc) && declaredLc !== 'undecided' ? declaredLc : null;
}

// specContentHash(content) -> a content-addressed identity of what a spec
// MEANS to the implementation contract (CHANGE-0120 confirm-by-script): the
// AC table's ids + normalized statuses and the Test Plan's ids + AC mapping,
// and NOTHING else.
//
// Deliberately blind to: prose, whitespace, table re-formatting, evidence-cell
// edits, section reordering, added narrative. Deliberately sensitive to:
// adding/removing/renaming an AC or a TEST, flipping an AC status, re-mapping
// a test to a different AC. That asymmetry is the whole point — a re-plan that
// only rewords must not respawn an implementer, and a re-plan that moves the
// contract always must.
//
// Returns null when the doc carries NEITHER table: there is nothing to compare,
// and every caller must fail closed on null rather than treat "no content" as
// "no delta".
export function specContentHash(content) {
  const norm = normalizeNewlines(content);
  const ac = parseAcTable(norm);
  const acRows = ac.hasGate ? ac.rows : parseLeanAcTable(norm).rows;
  const tp = parseTestPlanTable(norm);
  if (acRows.length === 0 && tp.rows.length === 0) return null;
  const parts = [];
  for (const r of [...acRows].sort((a, b) => String(a['Spec-AC']).localeCompare(String(b['Spec-AC'])))) {
    parts.push(`ac\t${r['Spec-AC']}\t${normalizeAcStatus(r['Status'] ?? '').status}`);
  }
  // Hash covers AC-mapping + Type + File path (R3). Test STATUS stays
  // excluded BY DESIGN: status is updated by RUNNING tests, not by a re-plan,
  // and hashing it would force a dispatch after every legitimate green flip.
  for (const r of [...tp.rows].sort((a, b) => a.testId.localeCompare(b.testId))) {
    const c = (v) => String(v).replace(/\s+/g, ' ').trim();
    parts.push(`test\t${r.testId}\t${c(r.acCell)}\t${c(r.typeCell)}\t${c(r.fileCell)}`);
  }
  return createHash('sha256').update(parts.join('\n')).digest('hex');
}

// acTableGreen(content) -> { green, total, open: [ids] }
// GREEN means EVERY AC row is `done`, and — when the canonical gate table is
// present — carries evidence (the same empty-evidence rule spec-lint and
// docs-audit-core use). Zero rows is never green, and a terminal-but-not-done
// status (deferred / blocked / rejected) is never green either: the confirm
// arm may only skip work that is provably finished, so anything else falls
// through to a normal dispatch.
export function acTableGreen(content) {
  const norm = normalizeNewlines(content);
  const ac = parseAcTable(norm);
  const gate = ac.hasGate;
  const rows = gate ? ac.rows : parseLeanAcTable(norm).rows;
  const open = [];
  for (const r of rows) {
    const ev = String(r['Evidence'] ?? '').trim();
    const emptyEvidence = ev === '' || ev === '—' || ev === '-';
    if (normalizeAcStatus(r['Status'] ?? '').status !== 'done' || (gate && emptyEvidence)) {
      open.push(r['Spec-AC']);
    }
  }
  return { green: rows.length > 0 && open.length === 0, total: rows.length, open };
}

// SPEC-0011 G4 / spec-close-ceremony-sweep Spec-AC-11 (issue 370) — near-miss
// AC-table detection. Returns { warnings: [{kind, detail}] }. Fires when a doc
// carries a table that LOOKS like an Acceptance Criteria Status table (a
// markdown table whose header has a `Spec-AC` OR bare `AC` id column AND a
// Review-By-like, Evidence-like, or Status column) but is NOT the exact
// canonical or lean shape parseAcTable/parseLeanAcTable recognizes — so the
// drift engine would silently mis-report or skip it. Narrow by construction:
// the canonical `## Acceptance Criteria Status` heading with exact
// `Review-By` + `Evidence` columns trips nothing, and neither does a
// gate-accepted lean table (Spec-AC-13's `leanAccepted` suppression below).
// Tables that merely share the `Spec-AC` key (Test Plan, Acceptance Criteria
// Mapping) are NOT AC-status-like (they carry neither a Review-By, Evidence,
// nor bare-AC-id shape) and never warn.
//
// Five independent `kind`s, each on its own trigger:
//  1. `heading` — a heading that MATCHES /acceptance criteria/i but is NOT the
//     canonical `## Acceptance Criteria Status`, UNLESS the table is a
//     gate-accepted lean table (Spec-AC-13 D7 "one authority": the shape check
//     must not warn about a table `--gate` simultaneously accepts).
//  2. `evidence-column` — a malformed Evidence column (`Evidence (TEST)`).
//  3. `review-by-column` — a malformed Review-By-like column (`Review By`, ...).
//  4. `column-set` (Spec-AC-11 / issue 370) — the id column reads bare `AC`
//     instead of `Spec-AC` and NEITHER parseAcTable NOR parseLeanAcTable
//     recognizes any row in the WHOLE document (M9's live-corpus shape:
//     `AC | Status | Evidence`). A doc whose `AC`-headed table nonetheless has
//     a literal `Review-By` column IS seen by parseAcTable (hasGate: true,
//     merely zero rows) and is deliberately NOT column-set (that gap is a
//     separate, unmeasured concern this AC does not claim).
//  5. `status-vocabulary` (Spec-AC-11) — a data row's Status cell, once
//     normalized, is outside `planned/implementing/done/deferred/blocked/
//     rejected`.
export function detectNearMissAcTable(content) {
  content = normalizeNewlines(content);
  const lines = content.split('\n');
  const warnings = [];
  let heading = null;            // most-recent heading line (trimmed)
  let headingCanonical = false;  // exactly the canonical `## Acceptance Criteria Status`
  let headingAcLike = false;     // matches /acceptance criteria/i (any level)
  // Computed ONCE per doc (single-AC-table assumption shared with the rest of
  // this module): whether ANY table in the doc parses as canonical/lean, and
  // whether a lean table with real rows exists (the "gate accepts it" fact
  // Spec-AC-13 needs the heading warning to defer to).
  const acGate = parseAcTable(content);
  const acLean = parseLeanAcTable(content);
  const neitherParses = !acGate.hasGate && !acLean.hasLean;
  const leanAccepted = acLean.hasLean && acLean.rows.length > 0;
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (/^#{1,6}\s+/.test(line)) {
      heading = line.trim();
      headingCanonical = /^##\s+Acceptance Criteria Status\b/.test(line);
      headingAcLike = /acceptance criteria/i.test(line);
      continue;
    }
    // A markdown table header row: a `|` line immediately followed by a separator.
    if (!line.trim().startsWith('|')) continue;
    const next = lines[i + 1] ?? '';
    if (!/^\s*\|\s*[-:|\s]+\|/.test(next)) continue;
    const cells = line.split('|').map(c => c.trim()).filter(Boolean);
    if (!cells.includes('Spec-AC') && !cells.includes('AC')) continue;
    const hasSpecAcCol = cells.includes('Spec-AC');
    const hasBareAcCol = cells.includes('AC');
    const hasReviewByCol = cells.some(c => /^review[\s_-]?by\b/i.test(c));
    const hasEvidenceCol = cells.some(c => /^evidence\b/i.test(c));
    const hasStatusCol = cells.includes('Status');
    // The M9 "AC | Status | Evidence" shape (bare AC id, no Review-By) is
    // AC-status-like even without Evidence: it is a candidate for `column-set`
    // precisely because neither parser recognizes it anywhere in the doc.
    const acLikeUnparsed = hasBareAcCol && !hasSpecAcCol && hasStatusCol && neitherParses;
    if (!hasReviewByCol && !hasEvidenceCol && !acLikeUnparsed) continue;   // Test Plan / Mapping tables: not AC-status-like
    const reviewByMalformed = cells.find(c => /^review[\s_-]?by\b/i.test(c) && c !== 'Review-By');
    const evidenceMalformed = cells.find(c => /^evidence\b.+/i.test(c));   // trailing text, e.g. "Evidence (TEST)"
    // Narrow triggers (each independent, per Spec-AC-04 wording):
    //  1. a heading that MATCHES /acceptance criteria/i but is NOT the canonical
    //     `## Acceptance Criteria Status` — an AC section that parseAcTable will miss.
    //     (A well-formed EXAMPLE table under an ordinary prose heading — e.g. an RFC
    //     documenting the AC-table format — does NOT match and never trips.) A
    //     gate-accepted lean table is the one shape this deliberately EXCLUDES
    //     (Spec-AC-13 D7): the near-miss report and `--gate` must agree.
    //  2. a malformed Evidence column (`Evidence (TEST)`), even under the canonical heading.
    //  3. a malformed Review-By-like column (`Review By`, `ReviewBy`, ...).
    if (headingAcLike && !headingCanonical && !leanAccepted) {
      warnings.push({ kind: 'heading', detail: `malformed AC table — AC-like table under non-canonical heading ${heading ? `"${heading}"` : '(none)'}, expected "## Acceptance Criteria Status"; treated as missing, verdict may be inaccurate` });
    }
    if (evidenceMalformed) {
      warnings.push({ kind: 'evidence-column', detail: `malformed AC table — Evidence column is "${evidenceMalformed}", not "Evidence"; evidence reads as empty, verdict may be inaccurate` });
    }
    if (reviewByMalformed) {
      warnings.push({ kind: 'review-by-column', detail: `malformed AC table — Review-By column is "${reviewByMalformed}", not "Review-By"; gate table not recognized, verdict may be inaccurate` });
    }
    // 4. column-set (Spec-AC-11 / issue 370): the id column is bare "AC", and
    //    neither parser sees any row of it anywhere in the doc.
    if (acLikeUnparsed) {
      warnings.push({ kind: 'column-set', detail: `malformed AC table — id column is "AC", not "Spec-AC" (header: ${cells.join(' | ')}); neither the canonical nor the lean parser recognizes any row, so the table reads as absent, verdict may be inaccurate` });
    }
    // 5. status-vocabulary (Spec-AC-11): walk this table's DATA rows (from the
    //    separator we already matched to the first non-`|` line) and flag any
    //    Status cell that does not normalize to a canonical AC_STATUS_ENUM
    //    member. Positional, via splitTableCells, so an empty interior cell
    //    never desyncs the column index (unlike the filter(Boolean) `cells`
    //    above, which is header-only and never mis-indexes a row).
    //    CORRECTED (spec-close-ceremony-sweep Amendment 16, T5): this used to
    //    read `if (hasStatusCol && hasSpecAcCol)`, with a comment claiming
    //    the `hasSpecAcCol` half was REQUIRED for M9's "0 live hits" — a
    //    mutation dropping it (`if (hasStatusCol)`) STAYED GREEN against the
    //    live corpus AND a fixture built specifically to exercise a bare-"AC"
    //    table with an out-of-vocabulary status word (TEST-582): the real,
    //    load-bearing guard is `idIdx`/`idVal` below. A bare-"AC" table has no
    //    "Spec-AC" header, so `idIdx` is always -1, `idVal` is always empty,
    //    and every row is already skipped by the placeholder-row check two
    //    lines down — REGARDLESS of `hasSpecAcCol`. The M9 docs read 0 hits
    //    because they have no Spec-AC column (this row-level check), not
    //    because of a table-level scoping condition; their status words
    //    ("planned"/"done") also happen to be canonical, which is coincidence,
    //    not the mechanism. `hasSpecAcCol` is removed here as dead weight.
    if (hasStatusCol) {
      const headerPositional = splitTableCells(line);
      const statusIdx = headerPositional.indexOf('Status');
      const idIdx = headerPositional.indexOf('Spec-AC');
      // spec-a-check-cannot-tell-silence-from-a-verdict Spec-AC-10 (D6/M8): a
      // bare-"AC" table has no 'Spec-AC' header, so `idIdx` was always -1,
      // `idVal` was always '', and EVERY row was skipped by the placeholder
      // check below — the bare-"AC" shape was reported as a SHAPE problem
      // (column-set) and never as a VOCABULARY problem, however far out of
      // vocabulary its Status words were. The id column for such a table is
      // its bare 'AC' column; the placeholder-row skip is unchanged.
      const bareAcIdx = headerPositional.indexOf('AC');
      const idCol = idIdx >= 0 ? idIdx : bareAcIdx;
      if (statusIdx >= 0) {
        for (let j = i + 2; j < lines.length; j += 1) {
          const rowLine = lines[j];
          if (!rowLine.trim().startsWith('|')) break;
          const rowCells = splitTableCells(rowLine);
          if (rowCells.length !== headerPositional.length) continue;   // pipe-broken row: Spec-AC-12's concern, not this one
          // `idCol` is the 'Spec-AC' column when there is one and the bare
          // 'AC' column otherwise; it is -1 only for a table with neither,
          // which this detector never admits in the first place.
          const idVal = idCol >= 0 ? (rowCells[idCol] ?? '') : '';
          if (!idVal || idVal.startsWith('Spec-AC-xx') || idVal.startsWith('<')) continue;   // placeholder row, or no Spec-AC column at all
          const rawStatus = rowCells[statusIdx] ?? '';
          if (rawStatus === '' || rawStatus === '—' || rawStatus === '-') continue;   // empty is a separate, existing signal
          if (!normalizeAcStatus(rawStatus).canonical) {
            warnings.push({ kind: 'status-vocabulary', detail: `malformed AC table — status "${rawStatus}" for ${idVal} is outside planned/implementing/done/deferred/blocked/rejected; treated as open, verdict may be inaccurate` });
          }
        }
      }
    }
  }
  return { warnings };
}

export function parseISODate(s) {
  if (!s || s === '—' || s === '-') return null;
  const m = String(s).trim().match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return { invalid: true, raw: s };
  const d = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  if (Number.isNaN(d.getTime())) return { invalid: true, raw: s };
  return d;
}

export function extractReferences(notes) {
  if (!notes) return [];
  const refs = [];
  for (const m of String(notes).matchAll(/→\s*([A-Z]+(?:-[A-Z]+)*-\d{1,5})\b/g)) refs.push(m[1]);
  return refs;
}

const DOC_PATH_REF_RE = /(?:^|[\s`'"(=])(docs\/(?:[A-Za-z0-9._-]+\/)*[A-Za-z0-9._-]+\.md)(?![A-Za-z0-9._-])/g;

// The source files whose document paths docs/INDEX.md checks.
export const SOURCE_REF_ROOTS = ['.aai/scripts', 'tests', 'services', 'apps', 'packages', 'convex', 'supabase'];
const SOURCE_REF_EXTENSIONS = new Set(['.mjs', '.js', '.cjs', '.ts', '.tsx', '.jsx', '.sh', '.ps1', '.py']);
export const SOURCE_REF_EXCLUDED_SEGMENTS = new Set(['node_modules', '_archive', 'archive', 'dist', 'coverage', '.git']);

export function isSourceRefFile(rel) {
  return SOURCE_REF_ROOTS.some((dir) => rel.startsWith(`${dir}/`))
    && SOURCE_REF_EXTENSIONS.has(path.posix.extname(rel))
    && !rel.split('/').some((seg) => SOURCE_REF_EXCLUDED_SEGMENTS.has(seg));
}

export function extractDocPathReferences(text) {
  const normalized = normalizeNewlines(text);
  DOC_PATH_REF_RE.lastIndex = 0;
  const refs = [];
  for (const m of normalized.matchAll(DOC_PATH_REF_RE)) {
    const captured = m[1];
    const segments = captured.split('/');
    if (segments.includes('..')) continue;
    refs.push(captured);
  }
  return refs;
}

// --- RFC-0003 / SPEC-0002 canonicalization schema ---------------------------

// Normalize a frontmatter value that should be a list into a string array.
// Tolerates a single scalar, an inline [a, b] form, or an already-parsed array.
export function asList(value) {
  if (value == null) return [];
  if (Array.isArray(value)) return value.map(v => String(v).trim()).filter(Boolean);
  const s = String(value).trim();
  if (s === '' || s === '[]') return [];
  if (s.startsWith('[') && s.endsWith(']')) {
    return s.slice(1, -1).split(',').map(x => x.trim().replace(/^["']|["']$/g, '')).filter(Boolean);
  }
  return [s];
}

// Validate the frontmatter of a `type: canonical` doc (Spec-AC-02).
// Returns { ok, violations: [string] }. A canonical doc requires:
//   - type === 'canonical'
//   - domain: non-empty, matches DOMAIN_SLUG_RE (lowercased slug)
//   - sources: a non-empty list of contributing original doc paths
export function validateCanonicalFrontmatter(fm) {
  const violations = [];
  if (!fm) return { ok: false, violations: ['no frontmatter'] };
  if (String(fm.type ?? '').toLowerCase() !== 'canonical') {
    violations.push(`type must be "canonical" (got "${fm.type ?? ''}")`);
  }
  const domain = fm.domain == null ? '' : String(fm.domain).trim();
  if (domain === '') {
    violations.push('missing domain');
  } else if (!DOMAIN_SLUG_RE.test(domain)) {
    violations.push(`bad domain slug "${domain}" (must match ${DOMAIN_SLUG_RE})`);
  }
  const sources = asList(fm.sources);
  if (sources.length === 0) violations.push('empty sources list');
  return { ok: violations.length === 0, violations };
}

// Validate the frontmatter of a `type: product` doc (spec-product-docs-
// capability-model D2, mirrors validateCanonicalFrontmatter). Returns
// { ok, violations: [string] }. A product doc requires:
//   - type === 'product'
//   - capability: non-empty, matches DOMAIN_SLUG_RE (lowercased slug) — the
//     SAME slug shape canonical's `domain` uses, on the SEPARATE user-value
//     axis (D-Architecture-constraint).
//   - delivered_by: a non-empty list of provenance refs.
export function validateProductFrontmatter(fm) {
  const violations = [];
  if (!fm) return { ok: false, violations: ['no frontmatter'] };
  if (String(fm.type ?? '').toLowerCase() !== 'product') {
    violations.push(`type must be "product" (got "${fm.type ?? ''}")`);
  }
  const capability = fm.capability == null ? '' : String(fm.capability).trim();
  if (capability === '') {
    violations.push('missing capability');
  } else if (!DOMAIN_SLUG_RE.test(capability)) {
    violations.push(`bad capability slug "${capability}" (must match ${DOMAIN_SLUG_RE})`);
  }
  const deliveredBy = asList(fm.delivered_by);
  if (deliveredBy.length === 0) violations.push('empty delivered_by list');
  return { ok: violations.length === 0, violations };
}

// Note: archived-doc frontmatter integrity (status: archived + a resolving
// canonical: pointer) is enforced by checkLinkIntegrity in docs-canon-core.mjs,
// which walks the docs/_archive/ tree directly. Archived docs are intentionally
// excluded from the docs-audit scan (EXCLUDE_DIRS), so no separate
// validate-on-scan helper is needed here.

// Validate that the body contains exactly the five fixed layer sections as
// level-2 headings, in order (Spec-AC-06). Returns { ok, violations }.
export function validateSectionContract(content) {
  const violations = [];
  const headings = [];
  for (const m of content.matchAll(/^##\s+(.+?)\s*$/gm)) headings.push(m[1].trim());
  let idx = 0;
  for (const want of CANONICAL_SECTIONS) {
    const at = headings.indexOf(want, idx);
    if (at < 0) {
      violations.push(`missing or out-of-order section "## ${want}"`);
      // continue checking remaining sections from current idx to report all gaps
    } else {
      idx = at + 1;
    }
  }
  return { ok: violations.length === 0, violations };
}

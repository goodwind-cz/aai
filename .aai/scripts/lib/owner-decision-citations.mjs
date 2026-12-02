import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

export const SOURCE_LEDGER = 'docs/ai/decisions.jsonl';
export const CITATION_PROOF = '.aai/system/owner-decision-citations.json';
export const PROOF_PIN_FIELD = '- Decision citations SHA-256: ';
export const UPSTREAM_PROMPT = /^\.aai\/[^/]+\.prompt\.md$/;
const CITATION = /owner decision ([a-z][a-z0-9-]*), (\d{4}-\d{2}-\d{2})/g;
const GIT_ID = /^(?:[0-9a-f]{40}|[0-9a-f]{64})$/;
const SHA256 = /^[0-9a-f]{64}$/;
const CITATION_KEY = /^[a-z][a-z0-9-]*:\d{4}-\d{2}-\d{2}$/;
const MAX_PROOF_BYTES = 128 * 1024;

// Exact signed JSONL lines from the upstream policy-introducing commit
// fea2855598088b11ff32fd0137035ff17d0d8a2a. A shallow checkout can check
// these two approvals without relying on an asserted remote URL alone.
const SHALLOW_DECISION_DIGESTS = new Map([
  ['review-round-cap:2026-09-05', '1ec0411a84928f8fd162bf9a4caa1cc4e6423831b743b77e3ebe3d33f393e64d'],
  ['wave-2-roadmap:2026-09-12', 'c9e4166f67954e7984ba4d0d99f8dad5d65cd98d910294f26296da26c68dd31e'],
]);

export function digest(data) {
  return createHash('sha256').update(data).digest('hex');
}

export function findCitations(text) {
  return text.split(/\r?\n/).flatMap((line, i) =>
    Array.from(line.matchAll(CITATION), ([, refId, date]) => ({ line: i + 1, refId, date })),
  );
}

export function citationKey(ref, date) {
  return `${ref}:${date}`;
}

function decisionKey(record) {
  if (record?.type !== 'hitl_decision' || record.owner_signoff !== true) return null;
  if (typeof record.ref_id !== 'string' || typeof record.ts !== 'string') return null;
  const date = record.ts.slice(0, 10);
  if (!/^[a-z][a-z0-9-]*$/.test(record.ref_id) || !/^\d{4}-\d{2}-\d{2}$/.test(date)) return null;
  return citationKey(record.ref_id, date);
}

function signedDecisions(ledger, approvedDigests) {
  const decisions = new Map();
  for (const line of ledger.split(/\r?\n/)) {
    if (!line.trim()) continue;
    let record;
    try { record = JSON.parse(line); } catch { continue; }
    const key = decisionKey(record);
    if (approvedDigests && approvedDigests.get(key) !== digest(line)) continue;
    if (key && !decisions.has(key)) {
      const { ref_id, ts, type, owner_signoff } = record;
      decisions.set(key, { ref_id, ts, type, owner_signoff });
    }
  }
  return decisions;
}

export function projectDecisions(root) {
  try { return signedDecisions(fs.readFileSync(path.join(root, SOURCE_LEDGER), 'utf8')); }
  catch { return new Map(); }
}

export function shallowSourceDecisions(ledger) {
  return signedDecisions(ledger, SHALLOW_DECISION_DIGESTS);
}

export function buildCitationProof({ commit, ledgerBlob, ledger, prompts, matchesByPrompt }) {
  if (!GIT_ID.test(commit) || !GIT_ID.test(ledgerBlob) || !prompts.length) return null;
  const decisions = signedDecisions(ledger);
  const required = Object.fromEntries([...matchesByPrompt.keys()].sort().map((file) => [
    file, [...matchesByPrompt.get(file)].sort(),
  ]));
  const cited = new Set(Object.values(required).flat());
  const records = [...cited].sort().map((key) => decisions.get(key)).filter(Boolean);
  const proof = {
    schema_version: 1,
    source_commit: commit,
    source_ledger_blob: ledgerBlob,
    source_ledger_sha256: digest(ledger),
    prompts: [...new Set(prompts)].sort(),
    required_citations: required,
    records,
  };
  const bytes = `${JSON.stringify(proof, null, 2)}\n`;
  return Buffer.byteLength(bytes) <= MAX_PROOF_BYTES ? bytes : null;
}

function installedField(pin, field) {
  const values = pin.split(/\r?\n/).filter((line) => line.startsWith(field));
  return values.length === 1 ? values[0].slice(field.length).trim() : '';
}

export function installedDecisions(root, readNativeSource) {
  const proofPath = path.join(root, CITATION_PROOF);
  const pinRelative = '.aai/system/AAI_PIN.md';
  const pinFile = path.join(root, pinRelative);
  let pin = '';
  try { pin = fs.readFileSync(pinFile, 'utf8'); }
  catch (error) {
    if (error.code !== 'ENOENT') return { error: 'cannot read the installed AAI pin' };
  }
  const commit = installedField(pin, '- Template commit: ');
  // The source repository owns its committed placeholder. A synced layer
  // may lose its generated metadata while still carrying the standard policy
  // prompt. Keep that prompt out of the standalone project-ledger fallback.
  if (!fs.existsSync(proofPath)) {
    if (commit === '<set by sync script>') {
      const native = readNativeSource(pinRelative);
      if (native?.pin.replace(/\r\n/g, '\n') === pin.replace(/\r\n/g, '\n')) {
        return native.shallowDecisions ? { nativeDecisions: native.shallowDecisions } : null;
      }
    }
    const hasManagedLayer = fs.existsSync(path.join(root, '.aai/system/PROFILES.yaml'))
      || fs.existsSync(path.join(root, '.aai/VALIDATION.prompt.md'));
    if (!pin && !hasManagedLayer) return null;
  }
  const expected = installedField(pin, PROOF_PIN_FIELD);
  if (!GIT_ID.test(commit) || !SHA256.test(expected)) {
    return { error: 'installed AAI pin lacks a verified citation export; re-sync from the canonical checkout' };
  }
  let proof;
  try {
    const stat = fs.lstatSync(proofPath);
    if (!stat.isFile() || stat.size > MAX_PROOF_BYTES) return { error: 'invalid citation export file' };
    const bytes = fs.readFileSync(proofPath);
    if (digest(bytes) !== expected) return { error: 'citation export digest differs from the installed pin' };
    proof = JSON.parse(bytes.toString('utf8'));
  } catch { return { error: 'cannot read the installed citation export' }; }
  if (proof?.schema_version !== 1 || proof.source_commit !== commit || !GIT_ID.test(proof.source_ledger_blob)
      || !SHA256.test(proof.source_ledger_sha256) || !Array.isArray(proof.prompts) || !proof.prompts.length
      || !proof.prompts.every((item) => typeof item === 'string' && UPSTREAM_PROMPT.test(item))
      || !proof.required_citations || typeof proof.required_citations !== 'object'
      || Array.isArray(proof.required_citations) || !Array.isArray(proof.records)) {
    return { error: 'citation export does not match the installed AAI version or format' };
  }
  const keys = proof.records.map(decisionKey);
  if (keys.some((key) => key === null) || new Set(keys).size !== keys.length) {
    return { error: 'citation export has unsigned, invalid, or duplicate decisions' };
  }
  const prompts = new Set(proof.prompts);
  const required = Object.entries(proof.required_citations);
  if (required.some(([file, entries]) => !prompts.has(file) || !Array.isArray(entries)
      || !entries.length || entries.some((key) => typeof key !== 'string' || !CITATION_KEY.test(key)))) {
    return { error: 'citation export has invalid required prompt bindings' };
  }
  return { prompts, decisions: new Set(keys), required };
}

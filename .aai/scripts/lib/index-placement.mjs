// Shared generated-index placement contract. Reads never regenerate or stage inputs.
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { parseFrontmatter, parseAcTable, parseReviewBy, slugFamilyForPath } from './docs-model.mjs';

export const INDEX_MARKER = '# Docs Index — auto-generated, DO NOT EDIT';
export const INDEX_GROUP_STATUSES = {
  active: ['implementing', 'accepted', 'proposed', 'frozen'], done: ['done'], draft: ['draft'],
};
export function documentPlacement(doc) {
  if (slugFamilyForPath(doc.path)) return null;
  return Object.keys(INDEX_GROUP_STATUSES).find(group => INDEX_GROUP_STATUSES[group].includes(doc.status)) ?? null;
}
export function eligibleIntake(rel) {
  return /^docs\/(?:issues|requirements|rfc|specs|releases)\/(?:[^/]+\/)*(?:CHANGE|ISSUE|DEBT|HOTFIX|PRD|RFC|RES|RESEARCH|REL|RELEASE)-(?:DRAFT|\d+)[-.][^/]*\.md$/.test(rel);
}
export function safeDocumentText(root, rel) {
  if (typeof rel !== 'string' || /[\\:\0]/.test(rel) || !rel.endsWith('.md')) return null;
  const parts = rel.split('/');
  if (parts.some(part => !part || part === '.' || part === '..')) return null;
  let file = root;
  try {
    for (const [i, part] of parts.entries()) {
      file = path.join(file, part);
      const st = fs.lstatSync(file);
      if (st.isSymbolicLink() || (i < parts.length - 1 ? !st.isDirectory() : !st.isFile() || st.size > 2 * 1024 * 1024)) return null;
    }
    return fs.readFileSync(file, 'utf8');
  } catch { return null; }
}
export function trackedDocumentPaths(root) {
  try {
    return new Set(execFileSync('git', ['ls-files', '-z', '--', 'docs'], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], timeout: 2000, maxBuffer: 8 * 1024 * 1024,
      env: { ...process.env, GIT_OPTIONAL_LOCKS: '0' }, windowsHide: true,
    }).split('\0').filter(Boolean));
  } catch { return null; }
}
export function parseIndexPlacement(text) {
  const groups = new Map();
  if (text?.split(/\r?\n/).find(line => line.trim()) !== INDEX_MARKER) throw new Error('marker');
  const seen = new Set();
  for (const [heading, group, headers] of [
    ['Active \\(implementing\\)', 'active', ['ID', 'Type', 'Status', 'Progress', 'Path']],
    ['Done', 'done', ['ID', 'Type', 'Path']], ['Drafts', 'draft', ['ID', 'Type', 'Path']],
  ]) {
    const matches = [...text.matchAll(new RegExp(`^## ${heading} \\((\\d+)\\)\\r?\\n([\\s\\S]*?)(?=^## |$(?![\\s\\S]))`, 'gm'))];
    if (matches.length !== 1) throw new Error('sections');
    const count = Number(matches[0][1]);
    const body = matches[0][2].trim();
    if (!count) { if (body !== '_None._') throw new Error('empty section'); continue; }
    const lines = body.split(/\r?\n/);
    const cells = line => line.split('|').slice(1, -1).map(cell => cell.trim());
    if (JSON.stringify(cells(lines[0])) !== JSON.stringify(headers) ||
      !/^\|(?:\s*:?-+:?\s*\|)+$/.test(lines[1] ?? '') || lines.length !== count + 2) throw new Error('table');
    for (const line of lines.slice(2)) {
      const row = cells(line);
      const rel = row.at(-1);
      if (!line.startsWith('|') || !line.endsWith('|') || row.length !== headers.length ||
        !/^docs\/(?:[^/]+\/)*[^/]+\.md$/.test(rel) || /[\\:\0]/.test(rel) ||
        rel.split('/').some(part => part === '.' || part === '..') || seen.has(rel)) throw new Error('path');
      seen.add(rel);
      if (eligibleIntake(rel)) groups.set(rel, group);
    }
  }
  return groups;
}
export function checkoutPlacement(root, docs, tracked = trackedDocumentPaths(root)) {
  const observed = new Map();
  for (const doc of docs) {
    if (!eligibleIntake(doc.path) || (tracked && !tracked.has(doc.path))) continue;
    const text = doc.text ?? safeDocumentText(root, doc.path);
    const fm = text == null ? null : parseFrontmatter(text);
    if (!fm || parseAcTable(text).rows.some(row => parseReviewBy(row['Review-By']).kind === 'invalid')) continue;
    const group = documentPlacement({ path: doc.path, status: (fm.status ?? 'draft').toLowerCase() });
    if (group) observed.set(doc.path, group);
  }
  const text = safeDocumentText(root, 'docs/INDEX.md');
  let groups;
  let health = text == null ? 'missing' : 'valid';
  try { groups = parseIndexPlacement(text); } catch { health = text == null ? 'missing' : 'invalid'; }
  const differences = [];
  if (groups && tracked) {
    for (const rel of new Set([...groups.keys(), ...observed.keys()])) {
      if (groups.get(rel) !== observed.get(rel)) differences.push(rel);
    }
    if (differences.length) health = 'stale';
  }
  const valid = !!groups;
  if (!groups) groups = observed;
  const placements = new Map([...groups].map(([rel, group]) => [rel, { group, origin: valid ? 'index' : 'document-fallback' }]));
  for (const doc of docs) {
    if (!eligibleIntake(doc.path) || placements.has(doc.path)) continue;
    const group = documentPlacement(doc);
    if (group === 'draft') placements.set(doc.path, { group: 'local-draft', origin: valid ? 'local-document' : 'document-fallback' });
    else if (group) placements.set(doc.path, { group, origin: 'document-fallback' });
  }
  return { placements, health, origin: valid ? 'index' : 'document-fallback', differences,
    tracking: tracked ? 'available' : 'unavailable' };
}

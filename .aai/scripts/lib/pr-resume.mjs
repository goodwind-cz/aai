// A create can reach the host before its response reaches the caller.
// Record the intent in the common Git directory before making that write.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { githubApiHost } from '../pr-platform.mjs';
import { extractDocIds, parseFrontmatter } from './docs-model.mjs';
import { azureRepoId, findResumePr, githubRepoSlug, resolvePlatform } from './platform-adapter.mjs';

export function prCreateAttemptPath(root, { platform, origin, head, base, ref }) {
  const identity = platform === 'github'
    ? [githubApiHost(origin), githubRepoSlug(origin)]
    : [azureRepoId(origin)];
  if (identity.some(value => !value) || !head || !base || !ref) {
    throw new Error('incomplete PR create identity');
  }
  const common = execFileSync('git', ['rev-parse', '--git-common-dir'], {
    cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], timeout: 5000,
  }).trim();
  const key = createHash('sha256')
    .update(JSON.stringify([platform, ...identity, head, base, ref])).digest('hex');
  return path.resolve(root, common, 'aai', 'pr-create-attempts', key);
}

export function recordPrCreateAttempt(file) {
  fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
  fs.writeFileSync(file, 'create requested\n', { flag: 'wx', mode: 0o600 });
}

export function hasPrCreateAttempt(file) {
  try {
    fs.lstatSync(file);
    return true;
  } catch (error) {
    if (error.code === 'ENOENT') return false;
    throw error;
  }
}

export function readPrOrigin(root) {
  const git = args => execFileSync('git', args, {
    cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], timeout: 5000,
  }).trim();
  let fetch;
  try { fetch = git(['remote', 'get-url', '--all', '--', 'origin']); }
  catch { return null; }
  const push = git(['remote', 'get-url', '--push', '--all', '--', 'origin']);
  if (!fetch || /[\r\n]/.test(fetch) || fetch !== push) throw new Error('origin_fetch_push_mismatch');
  return fetch;
}

export function probePrOpen(root, branch, base, ref) {
  if (!branch) return { state: 'unknown', detail: 'no branch (detached HEAD)', prs: [] };
  let origin;
  try { origin = readPrOrigin(root); }
  catch { return { state: 'unknown', detail: 'origin_fetch_push_mismatch', prs: [] }; }
  const { platform, legacy, mismatch } = resolvePlatform({ repoRoot: root, remoteUrl: origin });
  if (legacy || !['github', 'azure'].includes(platform)) {
    return { state: 'skipped', detail: 'platform_generic', prs: [] };
  }
  if (mismatch) return { state: 'unknown', detail: 'platform_mismatch', prs: [] };
  if (!base) return { state: 'unknown', detail: 'target branch is unavailable', prs: [] };
  const r = findResumePr({ platform, root, origin, head: branch, base });
  if (!r.ok) return { state: 'unknown', detail: r.reason ?? 'read_failed', prs: [] };
  if (!r.value) {
    if (ref) {
      try {
        if (hasPrCreateAttempt(prCreateAttemptPath(root, { platform, origin, head: branch, base, ref }))) {
          return { state: 'unknown', detail: 'pr_create_uncertain: a prior create may have reached the host', prs: [] };
        }
      } catch {
        return { state: 'unknown', detail: 'pr_create_attempt_unreadable', prs: [] };
      }
    }
    return { state: 'not_done', detail: 'no open pull request matches origin and both branches', prs: [] };
  }
  return { state: 'done', detail: `verified ${r.value.number}`, prs: [r.value.number] };
}

export function hasPendingPrStamp(root, branch, ref) {
  const git = args => execFileSync('git', args, {
    cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], timeout: 5000,
  });
  const tree = git(['rev-parse', '--verify', `refs/heads/${branch}`]).trim();
  let matches;
  try {
    matches = git(['grep', '-l', '-z', '-F', '-e', 'TBD', '-e', ref, tree, '--',
      'docs/issues', 'docs/requirements', 'docs/specs', 'docs/rfc', 'docs/releases']);
  } catch (error) {
    if (error.status === 1) return false;
    throw error;
  }
  const docs = matches.split('\0').filter(Boolean).flatMap(object => {
    const fm = parseFrontmatter(git(['show', object]));
    const rel = object.slice(tree.length + 1);
    return fm?.status === 'done' && fm.type !== 'product' ? [{ rel, fm }] : [];
  });
  const primary = docs.filter(({ fm }) => fm.id === ref);
  const primaryIds = new Set([ref, ...primary.flatMap(({ rel }) => [
    rel, extractDocIds(path.basename(rel))?.primary,
  ])].filter(Boolean));
  const specLinks = new Set(primary.flatMap(({ fm }) => fm.links?.spec ?? []));
  return docs.some(({ rel, fm }) => {
    const requirements = [fm.links?.requirement].flat();
    const linkedSpec = fm.type === 'spec' && (specLinks.has(fm.id) || specLinks.has(rel) ||
      specLinks.has(extractDocIds(path.basename(rel))?.primary) ||
      requirements.some(value => primaryIds.has(value)));
    return (fm.id === ref || linkedSpec) && [fm.links?.pr].flat().some(value => value === 'TBD' || value === '[TBD]');
  });
}

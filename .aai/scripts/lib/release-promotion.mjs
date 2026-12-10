// release-promotion.mjs: opt-in promotion of a finished release to a configurable target branch
// (docs/ai/release-config.yaml). Off by default. After the release is merged and tagged on its base, the target branch
// of the workspace and of each direct submodule that has both branches is brought to the released commit: fast-forward,
// else a merge commit with a no-notes: line; any conflict refuses before anything is pushed. Pushes go one ref at a time
// with a lease on the observed head (no atomic multi-ref push on Azure Repos), submodules first, the workspace last, and a
// rerun resumes from the remote facts. Node stdlib only; importing it has no side effect.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

export const RELEASE_CONFIG_REL = 'docs/ai/release-config.yaml';
const KEYS = ['promote', 'promote_target', 'promote_source', 'promote_submodules'];
const ON_OFF = ['on', 'off'];

// redact: a refusal never echoes a remote URL (it may carry credentials).
export const redact = (text) => String(text).replace(/[a-z][a-z0-9+.-]*:\/\/[^\s'"]+/gi, '<url>').replace(/[\w.-]+@[\w.-]+:[^\s'"]+/g, '<url>');
export function promotionError(cause, detail) {
  const e = new Error(redact(detail));
  e.causeName = cause;
  return e;
}

// parseReleaseConfig: a column-0 line scan, not a general YAML file. Returns
// { promote, target, source, submodules } or { error }.
export function parseReleaseConfig(text) {
  const seen = Object.create(null);
  const lines = String(text).split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i].replace(/(^|\s)#.*$/, '').trimEnd();
    if (!raw.trim()) continue;
    const m = /^([A-Za-z_][A-Za-z0-9_]*):(?:[ \t]+(.*))?$/.exec(raw);
    if (!m) return { error: `line ${i + 1}: expected "key: value" at column 0` };
    const [, key, value = ''] = m;
    if (!KEYS.includes(key)) return { error: `line ${i + 1}: unknown key "${key}" (allowed: ${KEYS.join(', ')})` };
    if (key in seen) return { error: `line ${i + 1}: repeated key "${key}"` };
    seen[key] = value.trim();
  }
  for (const key of ['promote', 'promote_submodules']) {
    if (key in seen && !ON_OFF.includes(seen[key])) return { error: `${key} must be on or off, not "${seen[key]}"` };
  }
  return {
    promote: seen.promote === 'on',
    target: seen.promote_target || 'main',
    source: seen.promote_source || '',
    submodules: seen.promote_submodules !== 'off',
  };
}

// Scratch submodule repositories (dir -> workspace root) run through the isolated runner below.
const SCRATCH = new Map();
const run = (cwd, args, { env = {}, allow = false, timeout = 120000 } = {}) => {
  if (SCRATCH.has(cwd)) return scratchRun(SCRATCH.get(cwd), cwd, args, { env, allow });
  const r = spawnSync('git', args, { cwd, encoding: 'utf8', timeout, maxBuffer: 16 << 20, env: { ...process.env, GIT_TERMINAL_PROMPT: '0', ...env } });
  const out = { status: r.error ? 1 : (r.status ?? 1), stdout: r.stdout ?? '', stderr: r.error ? String(r.error.message) : (r.stderr ?? '') };
  if (!allow && out.status !== 0) {
    const detail = out.stderr.split('\n').find((l) => l.trim()) ?? `exit ${out.status}`;
    throw promotionError('promotion-git', `git ${args[0]}: ${detail.trim()}`);
  }
  return out;
};
const validBranch = (root, name) => run(root, ['check-ref-format', `refs/heads/${name}`], { allow: true }).status === 0 && !name.startsWith('-');

// resolvePromotion: the validated setting for a release whose base is `base`. Returns { state: 'off' },
// { state: 'noop', target } or { state: 'on', source, target, submodules }; a bad config throws promotion-config.
export function resolvePromotion({ root, base }) {
  const file = path.join(root, RELEASE_CONFIG_REL);
  if (!fs.existsSync(file)) return { state: 'off' };
  const c = parseReleaseConfig(fs.readFileSync(file, 'utf8'));
  if (c.error) throw promotionError('promotion-config', `${RELEASE_CONFIG_REL}: ${c.error}`);
  if (!c.promote) return { state: 'off' };
  for (const [key, name] of [['promote_target', c.target], ['promote_source', c.source]]) {
    if (name && !validBranch(root, name)) throw promotionError('promotion-config', `${RELEASE_CONFIG_REL}: ${key} "${name}" is not a valid branch name`);
  }
  const source = c.source || base;
  if (source !== base) throw promotionError('promotion-config', `${RELEASE_CONFIG_REL}: promote_source "${source}" is not the release base ${base}; the released commit lands on ${base}`);
  if (c.target === source) return { state: 'noop', source, target: c.target };
  return { state: 'on', source, target: c.target, submodules: c.submodules };
}

export const noopLine = (target, version) => `promotion: target ${target} is the release branch — nothing to promote (tag ${version} already on it)`;

const ancestor = (cwd, a, b) => run(cwd, ['merge-base', '--is-ancestor', a, b], { allow: true }).status === 0;
const has = (cwd, oid) => run(cwd, ['cat-file', '-e', `${oid}^{commit}`], { allow: true }).status === 0;
const verify = (cwd, ref) => { const r = run(cwd, ['rev-parse', '-q', '--verify', `${ref}^{commit}`], { allow: true }); return r.status === 0 ? r.stdout.trim() : ''; };
// modeFor: how a target head relates to the commit it must contain.
function modeFor(cwd, targetHead, commit) {
  if (ancestor(cwd, commit, targetHead)) return 'up-to-date';
  return ancestor(cwd, targetHead, commit) ? 'fast-forward' : 'merge';
}

// gitlinks: the direct submodule pins of a tree, with their .gitmodules URL (raw, possibly relative).
function gitlinks(cwd, commit) {
  const links = run(cwd, ['ls-tree', '-r', '-z', commit]).stdout.split('\0').flatMap((entry) => {
    const m = /^160000 commit ([0-9a-f]{40,64})\t([\s\S]+)$/.exec(entry);
    return m ? [{ path: m[2], pin: m[1] }] : [];
  });
  if (!links.length) return [];
  const conf = run(cwd, ['config', '--blob', `${commit}:.gitmodules`, '--null', '--get-regexp', '^submodule\\..*\\.(path|url)$'], { allow: true });
  const byName = Object.create(null);
  for (const row of conf.stdout.split('\0').filter(Boolean)) {
    const nl = row.indexOf('\n');
    const key = row.slice(0, nl), value = row.slice(nl + 1);
    const m = /^submodule\.(.+)\.(path|url)$/.exec(key);
    if (m) (byName[m[1]] ??= {})[m[2]] = value;
  }
  const mapped = Object.values(byName);
  return links.map((l) => {
    const hits = mapped.filter((e) => e.path === l.path);
    if (hits.length !== 1 || !hits[0].url) throw promotionError('promotion-submodule-config', `Submodule ${JSON.stringify(l.path)}: missing or ambiguous .gitmodules URL in the promoted tree`);
    return { ...l, rawUrl: hits[0].url };
  });
}

// resolveUrl: Git's rule for a relative submodule URL (./ or ../), against the superproject's origin URL.
export function resolveUrl(origin, url) {
  if (!/^\.\.?\//.test(url)) return url;
  let base = origin.replace(/\/+$/, '');
  let rest = url;
  for (;;) {
    if (rest.startsWith('./')) rest = rest.slice(2);
    else if (rest.startsWith('../')) {
      rest = rest.slice(3);
      const cut = Math.max(base.lastIndexOf('/'), base.lastIndexOf(':'));
      if (cut < 0 || /^[a-z][a-z0-9+.-]*:\/\/[^/]*$/i.test(base)) throw promotionError('promotion-submodule-config', `Relative submodule URL ${url} climbs above the origin ${origin}`);
      base = base.slice(0, cut + (base[cut] === ':' ? 1 : 0));
    } else break;
  }
  return base.endsWith(':') ? base + rest : `${base}/${rest}`;
}

// identityEnv: the workspace's configured identity for the promotion merge commits.
function identityEnv(root) {
  const get = (key) => run(root, ['config', '--get', key], { allow: true }).stdout.trim();
  const name = process.env.GIT_COMMITTER_NAME || get('user.name'), email = process.env.GIT_COMMITTER_EMAIL || get('user.email');
  if (!name || !email) throw promotionError('promotion-identity', 'No Git identity (user.name and user.email) is configured for the promotion merge commit; set it and re-run this same --version');
  return { GIT_AUTHOR_NAME: name, GIT_AUTHOR_EMAIL: email, GIT_COMMITTER_NAME: name, GIT_COMMITTER_EMAIL: email };
}

// mergeCommit: a two-parent merge built without a checkout; a conflict refuses naming the paths.
function mergeCommit(cwd, label, targetHead, commit, { version, target }, env) {
  const r = run(cwd, ['merge-tree', '--write-tree', '--name-only', '--no-messages', targetHead, commit], { allow: true });
  const [tree, ...paths] = r.stdout.split('\n').filter(Boolean);
  if (r.status === 1) throw promotionError('promotion-conflict', `${label}: merging the release into the target conflicts in ${paths.join(', ') || '(unnamed paths)'}; resolve it on the target branch, then re-run this same --version`);
  if (r.status !== 0 || !/^[0-9a-f]{40,64}$/.test(tree || '')) throw promotionError('promotion-git', `${label}: git merge-tree failed: ${r.stderr.trim() || `exit ${r.status}`}`);
  return run(cwd, ['commit-tree', tree, '-p', targetHead, '-p', commit, '-m', `chore(release): promote ${version} to ${target}`, '-m', `no-notes: release promotion merge of ${version}`], { env }).stdout.trim();
}

// remoteHeads: one ls-remote read of the named branches (missing branches are absent from the map).
function remoteHeads(cwd, remote, names) {
  const out = run(cwd, ['ls-remote', '--heads', remote, ...names.map((n) => `refs/heads/${n}`)]).stdout;
  const map = Object.create(null);
  for (const row of out.split('\n').filter(Boolean)) {
    const [oid, ref] = row.split('\t');
    map[ref.replace(/^refs\/heads\//, '')] = oid;
  }
  return map;
}

// scratchRepo: an isolated bare repository whose origin is a submodule remote; no checkout, no hooks, no submodule content run.
// Isolation as in release-submodule-pins.mjs: no inherited repository env, no template, no hooks, no ext:: transport.
let scrubbed = null;
function scratchEnv(root) {
  if (scrubbed) return scrubbed;
  const local = run(root, ['rev-parse', '--local-env-vars']).stdout.trim().split(/\s+/);
  const env = { ...process.env, GIT_TERMINAL_PROMPT: '0', GIT_NO_LAZY_FETCH: '1', GIT_PROTOCOL_FROM_USER: '0' };
  for (const key of [...local, 'GIT_NAMESPACE']) if (!['GIT_CONFIG_COUNT', 'GIT_CONFIG_PARAMETERS'].includes(key)) delete env[key];
  return (scrubbed = env);
}
const ISOLATION = ['-c', 'protocol.ext.allow=never', '-c', 'core.fsmonitor=false', '-c', 'fetch.recurseSubmodules=false'];
function scratchRun(root, cwd, args, opts = {}) {
  const r = spawnSync('git', [...ISOLATION, ...args], { cwd, encoding: 'utf8', timeout: 120000, maxBuffer: 16 << 20, env: { ...scratchEnv(root), ...(opts.env || {}) } });
  const out = { status: r.error ? 1 : (r.status ?? 1), stdout: r.stdout ?? '', stderr: r.error ? String(r.error.message) : (r.stderr ?? '') };
  if (!opts.allow && out.status !== 0) throw promotionError('promotion-git', `git ${args[0]}: ${(out.stderr.split('\n').find((l) => l.trim()) ?? `exit ${out.status}`).trim()}`);
  return out;
}
function scratchRepo(root, temp, url, format) {
  const dir = fs.mkdtempSync(path.join(temp, 'sub-'));
  scratchRun(root, dir, ['init', '-q', '--bare', '--template=', `--object-format=${format}`]);
  scratchRun(root, dir, ['config', 'core.hooksPath', path.join(temp, 'no-hooks')]);
  scratchRun(root, dir, ['remote', 'add', '--', 'origin', url]);
  SCRATCH.set(dir, root);
  return dir;
}

function fetchBranches(cwd, names) {
  run(cwd, ['fetch', '-q', '--no-tags', '--no-recurse-submodules', '--no-write-fetch-head', 'origin', ...names.map((n) => `+refs/heads/${n}:refs/remotes/origin/${n}`)]);
}

// promoteRelease: the confirmed promotion (see the header). `progress(entry)` is told each completed push.
export function promoteRelease({ root, version, merge, source, target, submodules, tagPublished, out = () => {}, progress = () => {} }) {
  const message = { version, target };
  const origin = run(root, ['config', '--get', 'remote.origin.url']).stdout.trim();
  const observed = remoteHeads(root, 'origin', [target])[target];
  if (!observed) throw promotionError('promotion-target-missing', `Target branch ${target} does not exist on origin; create it or change promote_target in ${RELEASE_CONFIG_REL}`);
  fetchBranches(root, [target]);
  if (verify(root, `refs/remotes/origin/${target}`) !== observed) throw promotionError('promotion-push', `workspace ${target} moved while it was read; re-run this same --version`);
  let env = null;
  const identity = () => (env ??= identityEnv(root));
  // 1. Every plan, every merge commit and every refusal before the first push.
  const ws = { label: 'workspace', cwd: root, remote: 'origin', observed, commit: merge, mode: modeFor(root, observed, merge) };
  ws.next = ws.mode === 'up-to-date' ? observed : ws.mode === 'fast-forward' ? merge : mergeCommit(root, 'workspace', observed, merge, message, identity());
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-release-promote-'));
  try {
    fs.mkdirSync(path.join(temp, 'no-hooks'));
    const subs = [];
    for (const link of gitlinks(root, ws.next)) {
      const url = resolveUrl(origin, link.rawUrl);
      const cwd = scratchRepo(root, temp, url, link.pin.length === 64 ? 'sha256' : 'sha1');
      const heads = remoteHeads(cwd, 'origin', [source, target]);
      if (!heads[source] || !heads[target]) { subs.push({ label: link.path, skipped: true }); continue; }
      fetchBranches(cwd, [source, target]);
      // A pin already on the target (e.g. a hotfix bump the workspace merge kept) is verify-only; otherwise it must come from source.
      const present = has(cwd, link.pin), onTarget = present && ancestor(cwd, link.pin, heads[target]);
      if (!present || (!onTarget && !ancestor(cwd, link.pin, heads[source]))) throw promotionError('promotion-pin-off-source', `Submodule ${link.path} pins ${link.pin}, which is on neither its ${source} nor its ${target} branch; push it to ${source} first`);
      const sub = { label: link.path, cwd, remote: 'origin', observed: heads[target], commit: link.pin, mode: modeFor(cwd, heads[target], link.pin) };
      if (sub.mode !== 'up-to-date' && !submodules) throw promotionError('promotion-pin-unreachable', `Submodule ${link.path} pins ${link.pin}, which is not on its ${target} branch and promote_submodules is off`);
      sub.next = sub.mode === 'up-to-date' ? sub.observed : sub.mode === 'fast-forward' ? link.pin : mergeCommit(cwd, link.path, sub.observed, link.pin, message, identity());
      subs.push(sub);
    }
    for (const s of subs.filter((x) => x.skipped)) out(`- Promotion ${s.label}: skipped (no ${source}/${target} branch)`);
    // 2. Ordered single-ref pushes, each leased on the observed head: submodules first, the workspace last.
    const order = [...subs.filter((x) => !x.skipped), ws];
    const done = [];
    for (const step of order) {
      if (step === ws) {
        // 3. Every matching pin must be on its submodule target before the workspace points at it.
        for (const sub of subs.filter((x) => !x.skipped)) {
          const now = remoteHeads(sub.cwd, 'origin', [target])[target];
          if (now) fetchBranches(sub.cwd, [target]);
          if (!now || !ancestor(sub.cwd, sub.commit, now)) throw promotionError('promotion-pin-unreachable', `Submodule ${sub.label} pin ${sub.commit} is not reachable from its remote ${target} branch`);
        }
      }
      if (step.mode === 'up-to-date') { out(`- Promotion ${step.label}: up-to-date ${target}`); continue; }
      const push = run(step.cwd, ['push', '--no-follow-tags', '--porcelain', `--force-with-lease=refs/heads/${target}:${step.observed}`, step.remote, `${step.next}:refs/heads/${target}`], { allow: true });
      if (push.status !== 0) {
        const why = (push.stderr + push.stdout).split('\n').map((l) => l.trim()).find((l) => /rejected|stale|error|denied|remote:/.test(l)) ?? `exit ${push.status}`;
        const pending = order.slice(order.indexOf(step)).filter((x) => x.mode !== 'up-to-date').map((x) => `${x.label} ${target}`);
        throw promotionError('promotion-push', `push of ${step.label} ${target} failed (${why}); completed: ${done.join(', ') || 'none'}; pending: ${pending.join(', ')}; nothing was overwritten — re-run this same --version`);
      }
      done.push(`${step.label} ${target}`);
      progress({ repo: step.label, ref: `refs/heads/${target}`, from: step.observed, to: step.next, mode: step.mode });
      out(`- Promotion ${step.label}: ${step.mode} ${target} -> ${step.next}`);
    }
    // 4. Read back: the target contains the release merge, and the tag (when published) peels to it.
    const after = remoteHeads(root, 'origin', [target])[target];
    if (after) fetchBranches(root, [target]);
    if (!after || !ancestor(root, merge, after)) throw promotionError('promotion-verify', `Remote ${target} does not contain the release merge ${merge} after promotion`);
    if (tagPublished) {
      const tag = run(root, ['ls-remote', '--tags', 'origin', `refs/tags/${version}^{}`]).stdout.split(/\s/)[0];
      if (tag !== merge) throw promotionError('promotion-verify', `Tag ${version} does not peel to the release merge ${merge}`);
      out(`- Promotion tag: ${version} reachable from ${target}`);
    } else out(`- Promotion tag: manual (no published tag to verify); ${target} contains the release merge`);
  } finally {
    for (const dir of SCRATCH.keys()) if (dir.startsWith(temp)) SCRATCH.delete(dir);
    fs.rmSync(temp, { recursive: true, force: true });
  }
}

// previewPromotion: the dry-run block, from local refs and objects plus one read-only `ls-remote` of the workspace target
// (an absent target is BLOCKED promotion-target-missing; a failed probe falls back to local data). No fetch, no object or
// ref write. A submodule whose mode local data cannot show reads unknown; skipped is decided only at --confirm.
export function previewPromotion({ root, base, version }) {
  let p;
  try { p = resolvePromotion({ root, base }); } catch (e) { return [`- Promotion: BLOCKED (${e.causeName} — ${e.message})`]; }
  if (p.state === 'off') return [];
  if (p.state === 'noop') return [noopLine(p.target, version)];
  const { source, target } = p;
  const probe = run(root, ['ls-remote', '--heads', 'origin', `refs/heads/${target}`], { allow: true });
  if (probe.status === 0 && !probe.stdout.trim()) return [`- Promotion: BLOCKED (promotion-target-missing — target branch ${target} does not exist on origin; create it or change promote_target in ${RELEASE_CONFIG_REL})`];
  const lines = [`- Promotion: ${source} -> ${target} (${RELEASE_CONFIG_REL})`];
  const unknown = 'unknown until --confirm (no fetch in preview)';
  const describe = (cwd, s, t) => {
    const m = modeFor(cwd, t, s);
    return m === 'merge' ? 'merge (conflicts checked at --confirm)' : m;
  };
  const baseHead = verify(root, `refs/remotes/origin/${source}`) || verify(root, `refs/heads/${source}`);
  // The release adds a new commit on top of the base: the workspace fast-forwards only when its target is behind the base.
  const targetHead = verify(root, `refs/remotes/origin/${target}`);
  const ws = !baseHead || !targetHead ? unknown : ancestor(root, targetHead, baseHead) ? 'fast-forward' : 'merge (conflicts checked at --confirm)';
  const order = [];
  let links = [];
  try { links = baseHead ? gitlinks(root, baseHead) : []; } catch (e) { lines.push(`- Promotion: BLOCKED (${e.causeName} — ${e.message})`); }
  for (const link of links) {
    const dir = path.join(root, link.path);
    const checkout = fs.existsSync(path.join(dir, '.git')) ? run(dir, ['rev-parse', '--show-toplevel'], { allow: true }).stdout.trim() : '';
    const local = !!checkout && path.resolve(checkout) === path.resolve(dir) && has(dir, link.pin);
    const t = local ? verify(dir, `refs/remotes/origin/${target}`) : '';
    // No pin object, or no local origin/<source> or origin/<target> ref (a single-branch clone, a branch created after the
    // last fetch): local data cannot tell the mode, nor that the remote lacks a branch. Unknown, never skipped; --confirm decides.
    if (!t || !verify(dir, `refs/remotes/origin/${source}`)) {
      lines.push(`- Promotion ${link.path}: ${unknown}${p.submodules ? '' : ' (verify only; promote_submodules is off)'}`);
      if (p.submodules) order.push(link.path);
      continue;
    }
    const mode = describe(dir, link.pin, t);
    lines.push(`- Promotion ${link.path}: ${p.submodules || mode === 'up-to-date' ? mode : `verify only (${mode} needed; promote_submodules is off)`}`);
    if (mode !== 'up-to-date' && p.submodules) order.push(link.path);
  }
  lines.splice(1, 0, `- Promotion workspace: ${ws}`);
  lines.push(`- Promotion push order: ${[...order, 'workspace'].join(', ')}`);
  lines.push(`- Promotion tag: ${version} stays on the release merge and must be reachable from ${target}`);
  return lines;
}

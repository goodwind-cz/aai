#!/usr/bin/env node
// Installed helpers execute by absolute path in a detached fetched-main worktree.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawn, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { claimExclusive, atomicWrite } from './lib/runtime-file.mjs';
import { createAdapter, resolvePlatform, githubRepoSlug, azureRepoId, hostCliLine } from './lib/platform-adapter.mjs';
import { extractHost, githubApiHost } from './pr-platform.mjs';
import { git, documentIdentity, intakePath, COMPANIONS, EVENTS_PATH, isCreationEvent, changedPaths, stagedScope, guardIntake, classifyPush } from './lib/intake-doc.mjs';
import { resolveAttribution } from './lib/attribution.mjs';
import { loadProjectConfig, intakeSettings } from './lib/project-config.mjs';
const SCRIPTS = path.dirname(fileURLToPath(import.meta.url));
const fields = 'number,state,headRefOid,headRefName,baseRefName,url,headRepository,body,isCrossRepository';
function json(result, label) {
  if (result.error || result.status !== 0)throw new Error(`${label} unavailable: command failed; check host CLI and authentication`);
  try {
    return JSON.parse(result.stdout);
  } catch {
    throw new Error(`${label} returned unreadable JSON`);
  }
}
function helper(cwd, name, args = []) {
  const r = spawnSync(process.execPath, [path.join(SCRIPTS, name), ...args], {
    cwd, encoding:'utf8', timeout:120000, maxBuffer:16*1024*1024
  });
  if (r.error || r.status !== 0)throw new Error(`${name} failed (exit ${r.status ?? 'unavailable'}); check the draft or retained isolated checkout`);
  return r.stdout;
}
function normalize(content) {
  return content.replace(/\r\n/g, '\n').replace(/^number:.*$/m, 'number: null');
}
// spec-intake-identity-refusal-names-field D3: the numbered path of this draft's intake already on `rev`
// (same id and type, same body apart from the number), null when there is none; a same-id intake with
// another body is a refusal. Shared by the submission and by --recover.
function landedIntake(cwd, rev, rel, content, identity) {
  const listed = git(cwd, ['ls-tree', '--name-only', rev, '--', `${path.posix.dirname(rel)}/`]).split('\n').filter(Boolean);
  const candidates = listed.filter(candidate => {
    try {
      const shape = intakePath(candidate);
      return shape.id === identity.id && shape.type === identity.type;
    } catch {
      return false;
    }
  });
  for (const candidate of candidates) {
    const expected = content.split(path.basename(rel, '.md')).join(path.basename(candidate, '.md'));
    if (normalize(git(cwd, ['show', `${rev}:${candidate}`])) === normalize(expected)) return candidate;
  }
  if (candidates.length) throw new Error(`intake ${identity.id} is already on main at ${candidates.join(', ')} with different content; nothing was submitted`);
  return null;
}
function remoteHead(cwd, branch) {
  const lines = git(cwd, ['ls-remote', '--heads', 'origin', `refs/heads/${branch}`]).trim();
  if (!lines)return null;
  const matches = lines.split('\n');
  if (matches.length !== 1 || !matches[0].endsWith(`\trefs/heads/${branch}`))throw new Error('remote intake branch is ambiguous');
  return matches[0].split('\t')[0];
}
function confirmedPR(adapter, release, repo, branch, head, id, recover = false) {
  const origin = git(process.cwd(), ['config', '--get', 'remote.origin.url']).trim();
  const github = adapter.platform === 'github';
  const host = githubApiHost(origin);
  const target = github ? `${host}/${repo}` : repo;
  const pulls = json(release.prList( {
    repo:target, head:branch, state:'all', json:fields
  }), 'PR lookup');
  if (!Array.isArray(pulls))throw new Error('PR lookup is not a list');
  if (!pulls.length)return null;
  if (pulls.length !== 1)throw new Error('ambiguous intake PR matches');
  const p = json(release.prView( {
    n:pulls[0].number, repo:target, json:fields
  }), 'PR read');
  const states = recover ? ['OPEN', 'MERGED', 'CLOSED'] : ['OPEN'];
  const url = new URL(p.url);
  const sameHost = !github || url.hostname.toLowerCase() === host;
  const prPath = `/${github ? 'pull' : 'pullrequest'}/${p.number}`;
  if (!states.includes(p.state) || p.headRefName !== branch || p.baseRefName !== 'main' || p.headRefOid !== head || p.isCrossRepository ||
      p.headRepository?.nameWithOwner?.toLowerCase() !== repo.toLowerCase() || !p.body?.split('\n').includes(`AAI intake: ${id}`) ||
      !Number.isSafeInteger(p.number) || p.number < 1 || url.protocol !== 'https:' || url.username || url.password || !sameHost ||
      !url.pathname.endsWith(prPath) || (github ? githubRepoSlug(p.url) : azureRepoId(p.url)) !== repo.toLowerCase()) {
    throw new Error('intake PR repository, base, head or identity mismatch; no duplicate will be created');
  }
  return p;
}
// Receipts are permanent safety evidence, shared by every checkout of this repo.
// A missing/malformed record never grants permission to repeat a host write.
function sameReceipt(file, expected) {
  try {
    const actual = JSON.parse(fs.readFileSync(file, 'utf8'));
    return Object.keys(actual).length === Object.keys(expected).length &&
      Object.entries(expected).every(([key, value]) => actual[key] === value);
  } catch { return false; }
}
function receiptFiles(cwd, platform, host, repo, branch) {
  const common = path.resolve(cwd, git(cwd, ['rev-parse', '--git-common-dir']).trim());
  const key = createHash('sha256').update(JSON.stringify([platform, host, repo.toLowerCase(), branch])).digest('hex');
  const directory = path.join(common, 'aai', 'intake-submissions', key);
  return {prepared: path.join(directory, 'prepared.json'), attempted: path.join(directory, 'create-attempt.json')};
}
function recoverPR({ cwd, platform, host, repo, branch, identity, adapter, release }) {
  const receipts = receiptFiles(cwd, platform, host, repo, branch);
  if (!fs.existsSync(receipts.attempted)) throw new Error('No PR creation attempt was recorded.');
  const previous = JSON.parse(fs.readFileSync(receipts.attempted, 'utf8'));
  const { base, head, intake } = previous;
  const record = { v: 1, platform, host, repo: repo.toLowerCase(), branch, base, head, intake, id: identity.id };
  const sha = /^[a-f0-9]{40,64}$/;
  const numbered = intakePath(intake);
  if (!sha.test(base) || !sha.test(head) || numbered.id !== identity.id || numbered.type !== identity.type ||
      !sameReceipt(receipts.attempted, record) || !sameReceipt(receipts.prepared, record)) {
    throw new Error('Intake PR recovery receipt does not match this draft and repository.');
  }
  // Match the immutable head from before the host write. Recovery remains
  // read-only when main moved or the host removed the submitted branch.
  const pr = confirmedPR(adapter, release, repo, branch, head, identity.id, true);
  if (!pr) throw new Error('PR creation outcome unconfirmed; the host has not confirmed the earlier request.');
  return pr;
}
// spec-intake-identity-refusal-names-field D4: with no PR creation attempt recorded, the intake may have
// landed on main by a direct push whose result was lost. Null keeps the caller's refusal.
function recoverLanded({ cwd, rel, identity, receipts }) {
  if (fs.existsSync(receipts.attempted)) return null;
  const abs = path.resolve(cwd, rel);
  let stat;
  try { stat = fs.lstatSync(abs); }
  catch { return null; }
  if (!stat.isFile() || fs.realpathSync(abs) !== abs) return null;
  git(cwd, ['fetch', '--no-write-fetch-head', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main']);
  return landedIntake(cwd, 'refs/remotes/origin/main', rel, fs.readFileSync(abs, 'utf8'), identity);
}
function safeDocs(cwd) {
  const scan = directory => {
    let stat;
    try { stat = fs.lstatSync(directory); }
    catch (error) { if (error.code === 'ENOENT') return; throw error; }
    if (stat.isSymbolicLink()) throw new Error('symlinked docs hierarchy refused');
    if (stat.isDirectory()) for (const name of fs.readdirSync(directory)) scan(path.join(directory, name));
  };
  scan(path.join(cwd, 'docs'));
}
function currentBase(cwd, expected) {
  git(cwd, ['fetch', '--no-write-fetch-head', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main']);
  if (git(cwd, ['rev-parse', 'refs/remotes/origin/main']).trim() !== expected) throw new Error('main changed during submission; retry against latest main');
}
function pushPrepared(cwd, base, branch, head, receipts, publication, source = cwd) {
  currentBase(cwd, base);
  const prepared = claimExclusive(receipts.prepared, JSON.stringify(publication));
  if (prepared.status === 'error') throw new Error(`submission receipt unavailable (${prepared.code}); publication withheld`);
  if (prepared.status === 'held' && !sameReceipt(receipts.prepared, publication)) throw new Error('prepared submission receipt differs from this head; publication withheld');
  spawnSync('git', ['push', '--force-with-lease=refs/heads/' + branch + ':', 'origin', `${head}:refs/heads/${branch}`], {
    cwd: source, encoding: 'utf8', timeout: 120000
  });
  if (remoteHead(cwd, branch) !== head) throw new Error('branch push unconfirmed; retry this intake');
}
// spec-intake-lands-on-main D4: one pending marker per intake id, beside the submission receipts in the
// git common dir (shared by every worktree, never committed). stranded-intakes.mjs reads them.
function pendingFile(root, id) {
  const common = path.resolve(root, git(root, ['rev-parse', '--git-common-dir']).trim());
  return path.join(common, 'aai', 'intake-pending', `${id}.json`);
}
// spec-open-work-age D5: one doc_lifecycle none -> draft event per intake, written through append-event.mjs
// into <dir>'s EVENTS file; skipped when that file already holds it, so a retried run never adds a second.
function appendCreationEvent(dir, id) {
  const file = path.join(dir, EVENTS_PATH);
  const existing = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '';
  if (existing.split('\n').some(line => isCreationEvent(line, id))) return;
  // A file without a final newline would fuse the new event onto its last line.
  if (existing && !existing.endsWith('\n')) fs.appendFileSync(file, '\n');
  helper(dir, 'append-event.mjs', ['--event', 'doc_lifecycle', '--ref', id, '--from', 'none', '--to', 'draft']);
}
function markPending(root, id, draftPath, reason, quiet = false) {
  try {
    const file = pendingFile(root, id);
    const at = new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
    // A runtime sidecar: written whole or not at all (runtime-file.mjs), so a killed run cannot tear it.
    atomicWrite(file, JSON.stringify({ v: 1, id, path: draftPath, reason: String(reason), at }) + '\n');
    if (!quiet) console.log(`INTAKE PENDING ${file}`);
  } catch (error) {
    console.error(`NOTE pending marker not written: ${error.message}`);
  }
}
function clearPending(root, id) {
  try { fs.rmSync(pendingFile(root, id), { force: true }); }
  catch (error) { console.error(`NOTE pending marker not removed: ${error.message}`); }
}
function lastLine(result) {
  return String(result.stderr || result.error?.message || '').trim().split(/\r?\n/).filter(Boolean).pop() || `exit ${result.status ?? 'unavailable'}`;
}
// spec-intake-lands-on-main D1/D2: request host auto-merge only for a PR whose host-side file list is
// the numbered intake plus generated companion pages. Never throws; a refusal is a reason (exit 4).
// spec-intake-merge-fallback D2: only a host refusal of the request itself sets `fallback`, so the
// helper's own merge (waitAndMerge) is reachable only through this one file-list guard.
function autoMerge({ release, platform, target, pr, head, numbered }) {
  if (platform !== 'github' || typeof release.prAutoMerge !== 'function') {
    return { enabled: false, reason: `auto-merge is not available for ${platform} in this helper` };
  }
  let paths;
  try {
    const view = json(release.prView({ n: pr.number, repo: target, json: 'files' }), 'PR file list');
    paths = (Array.isArray(view?.files) ? view.files : []).map(file => file?.path);
  } catch (error) {
    return { enabled: false, reason: error.message };
  }
  const extra = paths.filter(p => p !== numbered && !COMPANIONS.includes(p));
  const outside = extra.length > 0 ? extra : paths.includes(numbered) ? [] : ['the intake is missing'];
  if (outside.length) return { enabled: false, reason: 'PR diff holds paths besides the intake and its generated pages: ' + outside.join(', ') };
  const result = release.prAutoMerge({ repo: target, n: pr.number, head });
  if (result.error || result.status !== 0) return { enabled: false, fallback: true, reason: `host refused auto-merge: ${lastLine(result)}` };
  return { enabled: true };
}
// spec-intake-merge-fallback D1: a check run passes when COMPLETED with SUCCESS, NEUTRAL or SKIPPED and is
// pending until COMPLETED; a status context passes on SUCCESS and is pending on PENDING or EXPECTED.
function checkBuckets(rollup) {
  const out = { passed: 0, pending: [], failed: [] };
  for (const check of Array.isArray(rollup) ? rollup : []) {
    const name = check?.name || check?.context || 'unnamed check';
    const status = check?.__typename === 'StatusContext'
      ? ({ SUCCESS: 'pass', PENDING: 'pending', EXPECTED: 'pending' })[check.state] || 'fail'
      : check?.status !== 'COMPLETED' ? 'pending' : ['SUCCESS', 'NEUTRAL', 'SKIPPED'].includes(check.conclusion) ? 'pass' : 'fail';
    if (status === 'pass') out.passed++;
    else out[status === 'pending' ? 'pending' : 'failed'].push(name);
  }
  return out;
}
const REVIEW_BLOCKS = ['REVIEW_REQUIRED', 'CHANGES_REQUESTED'];
// GitHub's mergeStateStatus: merge only in a state the host itself calls mergeable, so a token that could
// bypass protection (an admin) is never used against BLOCKED; BLOCKED and UNKNOWN keep waiting.
const MERGEABLE = ['CLEAN', 'HAS_HOOKS', 'UNSTABLE'];
const UNMERGEABLE = ['BEHIND', 'DIRTY', 'DRAFT'];
// spec-intake-merge-fallback D1: wait for the PR's checks, then merge the submitted head once. Never
// --admin and never --auto, so branch protection still decides. Never throws; a stop is a reason (exit 4).
function waitAndMerge({ release, target, pr, head, minutes }) {
  const capMs = minutes * 60000, interval = Math.min(15000, Math.max(50, capMs / 20)), settle = Math.min(60000, capMs / 2);
  const started = Date.now();
  console.log(`INTAKE WAIT for the checks of PR #${pr.number} (at most ${minutes} min), then merge`);
  for (;;) {
    let view;
    try { view = json(release.prView({ n: pr.number, repo: target, json: 'state,headRefOid,reviewDecision,mergeStateStatus,statusCheckRollup' }), 'PR checks'); }
    catch (error) { return { merged: false, reason: error.message }; }
    if (view?.state === 'MERGED') return { merged: true, already: true };
    if (view?.state !== 'OPEN') return { merged: false, reason: `the PR is ${String(view?.state).toLowerCase()}` };
    if (view.headRefOid !== head) return { merged: false, reason: 'the PR head is no longer the submitted commit' };
    if (REVIEW_BLOCKS.includes(view.reviewDecision)) return { merged: false, reason: 'branch protection requires a review (' + view.reviewDecision + ')' };
    const checks = checkBuckets(view.statusCheckRollup);
    if (checks.failed.length) return { merged: false, reason: 'checks failed: ' + checks.failed.join(', ') };
    const waited = Date.now() - started;
    // No check registered yet counts as pending for the settle window; after it branch protection decides.
    const done = !checks.pending.length && (checks.passed || waited >= settle);
    if (done && UNMERGEABLE.includes(view.mergeStateStatus)) return { merged: false, reason: 'the PR cannot merge (' + view.mergeStateStatus + ')' };
    if (done && MERGEABLE.includes(view.mergeStateStatus)) break;
    if (done && waited >= capMs) return { merged: false, reason: 'branch protection still blocks the merge after ' + minutes + ' min (' + view.mergeStateStatus + ')' };
    if (waited >= capMs) return { merged: false, reason: 'checks did not finish within ' + minutes + ' min' };
    Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, interval);
  }
  const result = release.prMerge({ repo: target, n: pr.number, head });
  if (result.error || result.status !== 0) return { merged: false, reason: `host refused the merge: ${lastLine(result)}` };
  // An accepted command is not a merged PR: a merge queue only enqueues it. Success is the host's MERGED.
  for (;;) {
    let state;
    try { state = json(release.prView({ n: pr.number, repo: target, json: 'state' }), 'PR state')?.state; }
    catch (error) { return { merged: false, reason: 'the merge was accepted but ' + error.message }; }
    if (state === 'MERGED') return { merged: true };
    if (state !== 'OPEN') return { merged: false, reason: `the merge was accepted but the PR is ${String(state).toLowerCase()}` };
    if (Date.now() - started >= capMs) return { merged: false, reason: 'the merge was accepted but the PR did not merge within ' + minutes + ' min (merge queue?)' };
    Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, interval);
  }
}
// The one outcome after a confirmed PR: merged (exit 0) or pending with a marker reason (exit 4).
function deliver({ release, platform, target, pr, head, numbered, settings, beforeWait, deferMerge }) {
  if (settings.merge === 'wait') {
    const reason = 'intake.merge is wait; the PR waits for a human merge';
    console.log(`INTAKE AUTO-MERGE unavailable: ${reason}`);
    return { merged: false, marker: reason };
  }
  const merge = autoMerge({ release, platform, target, pr, head, numbered });
  if (merge.enabled) return { merged: true, line: `INTAKE AUTO-MERGE enabled (squash, head ${head})` };
  console.log(`INTAKE AUTO-MERGE unavailable: ${merge.reason}`);
  if (!merge.fallback) return { merged: false, marker: 'auto-merge unavailable: ' + merge.reason };
  // spec-intake-push-to-main D3: after a refused push the agent never waits; a detached process does.
  if (settings.merge === 'push' && merge.fallback) return deferMerge(beforeWait, pr);
  beforeWait('waiting for the checks, then merge (a run stopped here did not merge)');
  const done = waitAndMerge({ release, target, pr, head, minutes: settings.waitMinutes });
  if (done.merged) return { merged: true, line: done.already ? 'INTAKE MERGED (merged on the host while waiting)' : `INTAKE MERGED (squash, head ${head})` };
  console.log(`INTAKE MERGE unavailable: ${done.reason}`);
  return { merged: false, marker: 'merge unavailable: ' + done.reason };
}
// spec-intake-push-to-main D1: one plain push of the intake commit to main; never a force or lease option.
// Landed means origin main contains the pushed commit after a fresh fetch, whatever the push reported
// (a timeout or a lost reply can hide a push that did land; a commit on top since then is fine).
function pushMain(cwd, head) {
  const pushed = spawnSync('git', ['push', '--porcelain', 'origin', `${head}:refs/heads/main`], { cwd, encoding: 'utf8', timeout: 120000 });
  const outcome = classifyPush(pushed);
  const fetched = spawnSync('git', ['fetch', '--no-write-fetch-head', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main'], { cwd, encoding: 'utf8', timeout: 120000 });
  const landed = fetched.status === 0 && spawnSync('git', ['merge-base', '--is-ancestor', head, 'refs/remotes/origin/main'], { cwd }).status === 0;
  if (landed) return { kind: 'pushed', reason: null, text: outcome.text };
  if (outcome.kind === 'pushed') return { kind: 'refused', reason: 'unknown', text: 'the push exited 0 but origin main does not contain the pushed commit' };
  return outcome;
}
// Build the intake commit on <base> in a disposable detached checkout: allocate the number, add the creation
// event, regenerate the tracked companion pages and commit only those paths. The checkout is removed again;
// the commit stays in the shared object store.
function build({ cwd, base, rel, content, identity, attr }) {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-intake-submit-')), wt = path.join(temporary, 'worktree');
  let added = false, numbered;
  try {
    git(cwd, ['worktree', 'add', '--detach', wt, base]);
    added = true;
    safeDocs(wt);
    if (fs.existsSync(path.join(wt, rel)))throw new Error('draft already exists on main');
    fs.mkdirSync(path.dirname(path.join(wt, rel)), {
      recursive:true
    });
    fs.writeFileSync(path.join(wt, rel), content);
    helper(wt, 'allocate-doc-number.mjs', ['--path', rel, '--base-ref', 'origin/main']);
    const files = fs.readdirSync(path.join(wt, path.dirname(rel))).map(p=>`${path.dirname(rel)}/${p}`);
    numbered = files.find(p=> {
      try {
        return intakePath(p).id === identity.id;
      } catch {
        return false;
      }
    });
    if (!numbered)throw new Error('allocator did not produce the numbered intake');
    documentIdentity(fs.readFileSync(path.join(wt, numbered), 'utf8'), numbered);
    appendCreationEvent(wt, identity.id);
    // Every helper is the installed module, even when .aai is ignored in main.
    const tracked = p=> {
      try {
        return git(wt, ['ls-files', '--error-unmatch', '--', p]).trim() === p;
      } catch {
        return false;
      }
    };
    const generators = [['generate-docs-index.mjs', ['docs/INDEX.md', 'docs/INDEX.violations.md']], ['generate-overview.mjs', ['docs/ai/overview.html', 'docs/ai/overview-data.json']], ['generate-userguide-rollup.mjs', ['docs/USER_GUIDE.md']]];
    for (const [name, pages] of generators) {
      if (pages.some(tracked) && fs.existsSync(path.join(SCRIPTS, name)))helper(wt, name);
      else console.log(`NOTE ${name} skipped: helper or tracked companion target unavailable`);
    }
    // Drop only known untracked projections in this owned disposable checkout.
    for (const page of [...COMPANIONS, 'docs/INDEX.audit.md']) {
      if (page !== EVENTS_PATH && !tracked(page) && fs.existsSync(path.join(wt, page))) fs.unlinkSync(path.join(wt, page));
    }
    const status = git(wt, ['status', '--porcelain=v1', '-z', '--untracked-files=all']);
    const unexpected = status.split('\0').filter(Boolean).map(entry => entry.slice(3))
    .filter(file => file !== numbered && file !== rel && !COMPANIONS.includes(file));
    if (unexpected.length) throw new Error(`isolated checkout has unexpected changes: ${unexpected.join(', ')}`);
    // The EVENTS ledger is staged when tracked, or new on this base and not ignored by the project.
    const ignored = p => spawnSync('git', ['check-ignore', '-q', '--', p], { cwd: wt }).status === 0;
    const stage = COMPANIONS.filter(p => tracked(p) || (p === EVENTS_PATH && fs.existsSync(path.join(wt, p)) && !ignored(p)));
    git(wt, ['add', '--', numbered, ...stage]);
    stagedScope(wt, base, numbered);
    git(wt, ['commit', '-m', `docs: submit intake ${identity.id}`, '-m', 'no-notes: intake document submission; no shipped behaviour change', ...attr.commitArgs]);
    const head = git(wt, ['rev-parse', 'HEAD']).trim();
    guardIntake( {
      cwd:wt, base, head, expectHead:head, intake:numbered
    });
    return { head, numbered };
  } finally {
    if (added) {
      try {
        git(cwd, ['worktree', 'remove', wt]);
      } catch {
        console.error(`NOTE retained isolated worktree: ${wt}`);
      }
    }if (!fs.existsSync(wt))fs.rmSync(temporary, {
      recursive:true, force:true
    });
  }
}
const cwd = process.cwd();
let rel = null, pendingId = null;
function main() {
  const args = process.argv.slice(2);
  const recover = args[0] === '--recover';
  if (recover) args.shift();
  const localFlag = !recover && args[0] === '--local';
  if (localFlag) args.shift();
  // spec-intake-push-to-main D3: the detached background waiter of a deferred intake PR merge.
  let awaiting = null;
  if (!recover && !localFlag && args[0] === '--await-merge') {
    const [, n, sha] = args.splice(0, 3);
    if (!/^[1-9][0-9]*$/.test(n || '') || !/^[a-f0-9]{40,64}$/.test(sha || '')) throw new Error('usage: intake-doc-submit.mjs --await-merge <pr-number> <head-sha> --path <draft>');
    awaiting = { number: Number(n), head: sha };
  }
  if (args.length !== 2 || args[0] !== '--path') throw new Error('usage: intake-doc-submit.mjs [--recover | --local | --await-merge <pr> <head>] --path <accepted-draft>');
  for (const key of ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_COMMON_DIR']) {
    if (process.env[key]) throw new Error(`unset ${key} before submitting from the repository root`);
  }
  rel = args[1];
  // The AAI attribution of the project (spec-aai-attribution-footer D6).
  const attr = resolveAttribution({ root: cwd });
  for (const n of attr.notes) console.error(`NOTE ${n}`);
  const identity = intakePath(rel, true);
  if (!recover) pendingId = identity.id;
  // spec-intake-merge-fallback D3: an invalid intake setting is a refusal, never a silent default.
  const settings = recover ? null : intakeSettings(loadProjectConfig(cwd));
  if (settings?.error) throw new Error(settings.error);
  const local = localFlag || settings?.merge === 'local';
  const branch = `codex/intake/${identity.id}`;
  let content;
  if (!recover && !awaiting) {
    const abs = path.resolve(cwd, rel);
    if (fs.realpathSync(abs) !== abs || !fs.statSync(abs).isFile()) throw new Error('draft path aliases and symlinks are refused');
    content = fs.readFileSync(abs, 'utf8');
    // A refusal of the draft's own header is no stranded intake: leave no marker for it.
    try { documentIdentity(content, rel, true); }
    catch (error) { pendingId = null; throw error; }
    helper(cwd, 'docs-audit.mjs', ['--check', '--strict', '--no-event', '--path', rel]);
    helper(cwd, 'docs-audit.mjs', ['--intake-file', rel]);
  }
  // spec-intake-lands-on-main D5: the one opt-out stays offline and leaves the intake visibly pending.
  if (local && !awaiting) {
    appendCreationEvent(cwd, identity.id);
    console.log(`INTAKE LOCAL ${rel}`);
    markPending(cwd, identity.id, rel, localFlag ? 'local only (--local)' : 'local only (intake.merge: local)');
    return;
  }
  const platform = resolvePlatform( {
    repoRoot:cwd
  });
  if (!['github', 'azure'].includes(platform.platform) || platform.mismatch || platform.detected === 'unknown' && platform.legacy)throw new Error('unsupported or mismatched Git host platform; configure docs/ai/pr-config.yaml');
  const fetchUrls = git(cwd, ['remote', 'get-url', '--all', 'origin']).trim().split(/\r?\n/);
  const pushUrls = git(cwd, ['remote', 'get-url', '--push', '--all', 'origin']).trim().split(/\r?\n/);
  if (fetchUrls.length !== 1 || pushUrls.length !== 1) throw new Error('origin must identify one fetch and one push destination');
  const [fetchUrl] = fetchUrls, [pushUrl] = pushUrls;
  if (fetchUrl !== pushUrl)throw new Error('fetch and push destinations differ; configure a single repository origin');
  const adapter = createAdapter(platform.platform, {
    cwd
  });
  const auth = adapter.authStatus();
  if (auth !== 'ok') {
    // spec-doctor-gh-cli D3: name the missing or signed-out CLI with the remedy /aai-doctor prints.
    const line = hostCliLine(platform.platform, auth);
    throw new Error(line ? `host authentication failed: ${line}` : `host authentication ${auth}; install and authenticate ${platform.platform === 'github'?'gh':'az with azure-devops'}`);
  }
  const release = adapter.release, repo = json(release.repoView(), 'repository lookup').nameWithOwner;
  if (!repo)throw new Error('repository identity is unavailable');
  const idOf = platform.platform === 'github' ? githubRepoSlug : azureRepoId;
  const nominalUrl = git(cwd, ['config', '--get', 'remote.origin.url']).trim();
  const nominal = idOf(nominalUrl);
  if ([fetchUrl, pushUrl].some(url => extractHost(url) !== extractHost(nominalUrl))) throw new Error('effective origin host differs from configured repository');
  if (!nominal || [repo, idOf(fetchUrl), idOf(pushUrl)].some(value => value?.toLowerCase() !== nominal)) throw new Error('host repository and effective origin destinations mismatch');
  const host = extractHost(nominalUrl);
  if (recover) {
    const landedPath = recoverLanded({ cwd, rel, identity, receipts: receiptFiles(cwd, platform.platform, host, repo, branch) });
    if (landedPath) {
      clearPending(cwd, identity.id);
      console.log(`INTAKE ALREADY on main ${landedPath}`);
      return;
    }
    const pr = recoverPR({ cwd, platform: platform.platform, host, repo, branch, identity, adapter, release });
    console.log(`INTAKE PR ${pr.url}`);
    return;
  }
  const target = platform.platform === 'github' ? `${githubApiHost(nominalUrl)}/${repo}` : repo;
  if (awaiting) {
    const pr = confirmedPR(adapter, release, repo, branch, awaiting.head, identity.id, true);
    if (!pr || pr.number !== awaiting.number) throw new Error(`PR #${awaiting.number} is not the intake PR at the submitted head`);
    if (pr.state === 'MERGED') {
      clearPending(cwd, identity.id);
      console.log('INTAKE MERGED (merged on the host while waiting)');
      return;
    }
    if (pr.state !== 'OPEN') throw new Error(`PR #${awaiting.number} was closed without a merge`);
    const done = waitAndMerge({ release, target, pr, head: awaiting.head, minutes: settings.waitMinutes });
    if (done.merged) {
      clearPending(cwd, identity.id);
      console.log(done.already ? 'INTAKE MERGED (merged on the host while waiting)' : `INTAKE MERGED (squash, head ${awaiting.head})`);
      return;
    }
    console.log(`INTAKE MERGE unavailable: ${done.reason}`);
    markPending(cwd, identity.id, rel, 'merge unavailable: ' + done.reason);
    process.exitCode = 4;
    return;
  }
  git(cwd, ['fetch', '--no-write-fetch-head', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main']);
  let base = git(cwd, ['rev-parse', 'refs/remotes/origin/main']).trim();
  let head = remoteHead(cwd, branch), numbered;
  const receipts = receiptFiles(cwd, platform.platform, host, repo, branch);
  const record = () => ({v: 1, platform: platform.platform, host, repo: repo.toLowerCase(), branch, base, head, intake: numbered, id: identity.id});
  // An absent branch is retryable only from this exact prepared immutable
  // commit. Rebuilding would allocate another number/head and lose ownership.
  if (!head && fs.existsSync(receipts.attempted)) throw new Error('PR create previously attempted and branch is absent; publication withheld');
  if (!head && fs.existsSync(receipts.prepared)) {
    let previous;
    try { previous = JSON.parse(fs.readFileSync(receipts.prepared, 'utf8')); }
    catch { throw new Error('prepared submission receipt is unreadable; publication withheld'); }
    head = previous?.head;
    numbered = previous?.intake;
    if (!sameReceipt(receipts.prepared, record())) throw new Error('prepared submission receipt differs from this intake/base; publication withheld');
    guardIntake({cwd, base, head, expectHead: head, intake: numbered});
    const expected = content.split(path.basename(rel, '.md')).join(path.basename(numbered, '.md'));
    if (normalize(git(cwd, ['show', `${head}:${numbered}`])) !== normalize(expected)) throw new Error('prepared intake content differs from saved draft; publication withheld');
    pushPrepared(cwd, base, branch, head, receipts, record());
  }
  if (head) {
    git(cwd, ['fetch', '--no-write-fetch-head', '--no-tags', 'origin', `+refs/heads/${branch}:refs/remotes/origin/${branch}`]);
    const fetched = git(cwd, ['rev-parse', `refs/remotes/origin/${branch}`]).trim();
    if (fetched !== head)throw new Error('head_changed during recovery');
    const candidates = changedPaths(cwd, base, head).filter(p=> {
      try {
        return intakePath(p).id === identity.id;
      } catch {
        return false;
      }
    });
    if (candidates.length !== 1)throw new Error('remote branch does not identify this intake');
    numbered = candidates[0];
    guardIntake( {
      cwd, base, head, expectHead:head, intake:numbered
    });
    const expected = content.split(path.basename(rel, '.md')).join(path.basename(numbered, '.md'));
    if (normalize(git(cwd, ['show', `${head}:${numbered}`])) !== normalize(expected))throw new Error('remote intake content differs from saved draft');
  } else {
    // A direct push that landed while its result was lost: the intake is already numbered on main.
    const onMain = landedIntake(cwd, base, rel, content, identity);
    if (onMain) {
      clearPending(cwd, identity.id);
      console.log(`INTAKE ALREADY on main ${onMain}`);
      return;
    }
    ({ head, numbered } = build({ cwd, base, rel, content, identity, attr }));
    // Someone pushed meanwhile: fetch main once more and number the intake again on it.
    const rebuild = () => {
      git(cwd, ['fetch', '--no-write-fetch-head', '--no-tags', 'origin', '+refs/heads/main:refs/remotes/origin/main']);
      base = git(cwd, ['rev-parse', 'refs/remotes/origin/main']).trim();
      ({ head, numbered } = build({ cwd, base, rel, content, identity, attr }));
    };
    if (settings.merge === 'push') {
      for (let attempt = 0; ; attempt++) {
        const outcome = pushMain(cwd, head);
        if (outcome.kind === 'pushed') {
          clearPending(cwd, identity.id);
          console.log(`INTAKE PUSHED main ${head} ${numbered}`);
          return;
        }
        if (outcome.kind === 'non-fast-forward' && attempt === 0) {
          rebuild();
          continue;
        }
        console.log(`INTAKE PUSH refused (${outcome.reason}): ${outcome.text || 'origin main moved again'}`);
        // The PR is opened against the current main, never a stale base (no third push to main).
        if (outcome.kind === 'non-fast-forward') rebuild();
        break;
      }
    }
    pushPrepared(cwd, base, branch, head, receipts, record());
  }
  currentBase(cwd, base);
  let pr = confirmedPR(adapter, release, repo, branch, head, identity.id);
  if (!pr) {
    if (!sameReceipt(receipts.prepared, record())) throw new Error('PR create withheld: no matching local ownership receipt; retry read-only when the PR is visible');
    const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-intake-body-'));
    try {
      const bodyFile = path.join(temporary, 'body.md');
      fs.writeFileSync(bodyFile, attr.footer(`AAI intake: ${identity.id}\n\nDocumentation intake ${numbered}. Status remains draft.\n\n` +
        // The CI release-notes gate reads the PR body, not the commit message.
        `no-notes: intake document submission; no shipped behaviour change\n`));
      // Claim permanently BEFORE the POST. A crash, timeout, empty host lookup
      // or concurrent retry cannot safely prove that this request never landed.
      const attempt = claimExclusive(receipts.attempted, JSON.stringify(record()));
      if (attempt.status === 'error') throw new Error(`PR create receipt unavailable (${attempt.code}); create withheld`);
      if (attempt.status !== 'claimed') throw new Error('PR create previously attempted; outcome unconfirmed; retry read-only when the PR is visible');
      release.prCreate( {
        repo: platform.platform === 'github' ? `${githubApiHost(nominalUrl)}/${repo}` : repo,
        base:'main', head:branch, title:`docs: submit intake ${identity.id}`, bodyFile
      });
    } finally {
      fs.rmSync(temporary, {
        recursive:true, force:true
      });
    }
    pr = confirmedPR(adapter, release, repo, branch, head, identity.id);
    if (!pr)throw new Error('PR creation outcome unconfirmed; retry this intake; do not create another PR manually');
  }
  console.log(`INTAKE PR ${pr.url}`);
  // A run killed during the wait still leaves the intake visibly pending (review NB-1).
  const beforeWait = reason => markPending(cwd, identity.id, rel, reason, true);
  // spec-intake-push-to-main D3: hand the wait and the merge to a detached process of this helper.
  const deferMerge = (mark, open) => {
    mark(`waiting in the background for the checks of PR #${open.number}, then merge`);
    const log = path.join(path.dirname(pendingFile(cwd, identity.id)), `${identity.id}.log`);
    let child;
    try {
      const fd = fs.openSync(log, 'a');
      try {
        child = spawn(process.execPath, [fileURLToPath(import.meta.url), '--await-merge', String(open.number), head, '--path', rel],
          { cwd, detached: true, stdio: ['ignore', fd, fd], windowsHide: true });
      } finally { fs.closeSync(fd); }
    } catch (error) {
      return { merged: false, marker: 'background merge did not start: ' + error.message };
    }
    if (!child.pid) return { merged: false, marker: 'background merge did not start' };
    child.on('error', () => {});
    child.unref();
    return { merged: false, deferred: true, line: `INTAKE MERGE deferred: a background process waits for the checks of PR #${open.number}, then merges (log ${log})` };
  };
  const outcome = deliver({ release, platform: platform.platform, target, pr, head, numbered, settings, beforeWait, deferMerge });
  if (outcome.merged) {
    clearPending(cwd, identity.id);
    console.log(outcome.line);
    return;
  }
  if (outcome.deferred) {
    console.log(outcome.line);
    return;
  }
  markPending(cwd, identity.id, rel, outcome.marker);
  process.exitCode = 4;
}
try {
  main();
} catch (error) {
  console.error(`INTAKE SUBMIT REFUSE ${error.message}`);
  if (pendingId) markPending(cwd, pendingId, rel, error.message);
  process.exitCode = 3;
}

#!/usr/bin/env node
// platform.mjs — record the git host platform (spec-git-platform-detected-at-bootstrap).
//
//   node .aai/scripts/platform.mjs record [--repo-root <dir>] [--remote-url <url>]
//                                         [--force] [--dry-run]
//   node .aai/scripts/platform.mjs merge --pr <n> --expect-head <sha> --operator-merge
//                                         [--repo-root <dir>]   (AAI_OPERATOR_MERGE=1 also accepted)
//
// record classifies origin with pr-platform.mjs's classifier and keeps ONE
// column-0 `platform:` line in docs/ai/pr-config.yaml (D2). It never
// overwrites a differing value without --force, then prints one AUTH line
// (D3) that never changes the exit code or the file.
//
// merge is the Azure merge executor (D9): it compares the PR head to the owner's
// sha, completes the PR exactly once (`az repos pr update --status completed`),
// then re-reads it to prove which head was merged.
//
// pr-create and pr-edit (spec-azure-pr-description-over-limit D6) write a PR
// description through the adapter: the body is fitted to the host limit first
// (Azure 4000, GitHub 65536 characters) and moved sections go to one PR thread.
//   node .aai/scripts/platform.mjs pr-create --title <t> --base <b> --head <h> --body-file <f> [--resume-ref <ref>] [--repo-root <dir>]
//   node .aai/scripts/platform.mjs pr-edit --pr <n> --body-file <f> [--repo-root <dir>]
// They print `PR <url>` or `EDITED <n>`, then `OVERFLOW posted <location>` or
// `OVERFLOW not_posted <reason>` when sections moved; exit 1 = a host write failed
// (including the final description edit after the overflow was posted).
//
// Exit codes: 0 recorded / unchanged / would-record / MERGED / written, 1 PR write
// failed, 2 usage, 3 refused (no merge or write happened), 4 completion_pending,
// 5 head_race_lost, 6 MISMATCH.
import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { githubApiHost, sanitize } from './pr-platform.mjs';
import {
  PR_CONFIG_REL, authStatus, azSpawnSpec, createAdapter, detectPlatform, isMismatch,
  findResumePr, fitPrBody, githubRepoSlug, readRecordedPlatform, resolvePlatform,
} from './lib/platform-adapter.mjs';

import { timeStep } from './lib/pr-timing.mjs';
import { prCreateAttemptPath, readPrOrigin, recordPrCreateAttempt } from './lib/pr-resume.mjs';

const USAGE = 'Usage: node platform.mjs record [--repo-root <dir>] [--remote-url <url>] [--force] [--dry-run]\n'
  + '       node platform.mjs merge --pr <n> --expect-head <sha> --operator-merge [--repo-root <dir>]\n'
  + '       node platform.mjs pr-create --title <t> --base <b> --head <h> --body-file <f> [--resume-ref <ref>] [--repo-root <dir>]\n'
  + '       node platform.mjs pr-edit --pr <n> --body-file <f> [--repo-root <dir>]';
const NEW_FILE_HEADER = [
  '# AAI PR-ceremony policy (docs/ai/pr-config.yaml). Parsed by a COLUMN-0 line scan; keep keys at column 0.',
  '# platform: github | azure | unknown | none -- the git host, recorded by',
  '# `node .aai/scripts/platform.mjs record` (re-record a changed origin with --force).',
];

function usageError(msg) {
  console.error(`platform: ${msg}`);
  console.error(USAGE);
  exit(2);
}

function parseRecordArgs(args) {
  const opts = { repoRoot: null, remoteUrl: undefined, force: false, dryRun: false };
  for (let i = 0; i < args.length; i += 1) {
    const tok = args[i];
    if (tok === '--repo-root' || tok === '--remote-url') {
      if (args[i + 1] === undefined) usageError(`${tok} requires a value`);
      if (tok === '--repo-root') opts.repoRoot = args[i + 1]; else opts.remoteUrl = args[i + 1];
      i += 1;
    } else if (tok === '--force') opts.force = true;
    else if (tok === '--dry-run') opts.dryRun = true;
    else usageError(`unknown flag "${tok}"`);
  }
  return opts;
}

function gitToplevel() {
  try {
    const out = execFileSync('git', ['rev-parse', '--show-toplevel'], {
      encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'],
    }).trim();
    return out || null;
  } catch {
    return null;
  }
}

function eolOf(text) {
  return text.includes('\r\n') ? '\r\n' : '\n';
}

// Replace only the first column-0 `platform:` line, keeping its line ending.
function rewritePlatformLine(text, value) {
  const parts = text.split(/(\r?\n)/);
  for (let i = 0; i < parts.length; i += 2) {
    if (/^platform:/.test(parts[i])) {
      parts[i] = `platform: ${value}`;
      break;
    }
  }
  return parts.join('');
}

function appendPlatformLine(text, value) {
  const eol = eolOf(text);
  const sep = text === '' || text.endsWith('\n') ? '' : eol;
  return `${text}${sep}platform: ${value}${eol}`;
}

function runRecord(args) {
  const opts = parseRecordArgs(args);
  const repoRoot = path.resolve(opts.repoRoot || gitToplevel() || process.cwd());
  const cfg = path.join(repoRoot, PR_CONFIG_REL);
  const detected = detectPlatform({ repoRoot, remoteUrl: opts.remoteUrl });
  const recorded = readRecordedPlatform(repoRoot);
  const mismatch = isMismatch(recorded, detected);
  let after = detected;
  let code = 0;
  let line;

  if (mismatch && !opts.force) {
    line = `MISMATCH recorded=${recorded} detected=${detected} re-record: node .aai/scripts/platform.mjs record --force`;
    code = 6;
    after = detected;
  } else if (recorded !== null && !mismatch) {
    line = `UNCHANGED platform=${recorded}`;
    after = recorded;
  } else if (opts.dryRun) {
    const remote = sanitize(opts.remoteUrl !== undefined ? opts.remoteUrl : null);
    line = `WOULD-RECORD platform=${detected}${recorded !== null ? ` (was ${recorded})` : ''}${remote ? ` remote=${remote}` : ''}`;
  } else if (recorded === null) {
    const exists = fs.existsSync(cfg);
    if (exists) {
      fs.writeFileSync(cfg, appendPlatformLine(fs.readFileSync(cfg, 'utf8'), detected));
      line = `RECORDED platform=${detected}`;
    } else {
      fs.mkdirSync(path.dirname(cfg), { recursive: true });
      fs.writeFileSync(cfg, `${NEW_FILE_HEADER.join('\n')}\nplatform: ${detected}\n`);
      line = `RECORDED platform=${detected} (new file)`;
    }
  } else {
    fs.writeFileSync(cfg, rewritePlatformLine(fs.readFileSync(cfg, 'utf8'), detected));
    line = `RECORDED platform=${detected} (was ${recorded})`;
  }

  console.log(line);
  console.log(`AUTH ${after} ${authStatus(after)}`);
  exit(code);
}

function parseMergeArgs(args) {
  const opts = { pr: null, expectHead: null, repoRoot: null, operatorMerge: false };
  for (let i = 0; i < args.length; i += 1) {
    const tok = args[i];
    if (tok === '--operator-merge') { opts.operatorMerge = true; continue; }
    if (tok !== '--pr' && tok !== '--expect-head' && tok !== '--repo-root') usageError(`unknown flag "${tok}"`);
    if (args[i + 1] === undefined) usageError(`${tok} requires a value`);
    if (tok === '--pr') opts.pr = args[i + 1];
    else if (tok === '--expect-head') opts.expectHead = args[i + 1];
    else opts.repoRoot = args[i + 1];
    i += 1;
  }
  if (!/^[1-9][0-9]*$/.test(opts.pr ?? '')) usageError('--pr <n> must be a positive integer');
  if (opts.expectHead === null) usageError('--expect-head <sha> is required');
  return opts;
}

function refuse(reason, detail) {
  console.error(`platform: ${reason}${detail ? ` ${detail}` : ''}`);
  exit(3);
}

// A5 (D8): the one write. Runs through azSpawnSpec so Windows gets the safe cmd.exe route.
function completePr(n, cwd) {
  const spec = azSpawnSpec(['repos', 'pr', 'update', '--id', String(n), '--status', 'completed', '--squash', 'true', '--delete-source-branch', 'false', '--detect', 'true', '--output', 'json']);
  if (spec.refused) return { ok: false, detail: spec.detail };
  const res = spawnSync(spec.cmd, spec.args, { cwd, encoding: 'utf8', timeout: 120000, env: spec.env });
  if (res.error || res.status !== 0) {
    const first = String(res.stderr || res.error?.message || '').split(/\r?\n/).find((l) => l.trim()) || `exit ${res.status}`;
    return { ok: false, detail: first.trim() };
  }
  return { ok: true };
}

function runMerge(args) {
  const opts = parseMergeArgs(args);
  const n = Number(opts.pr);
  const repoRoot = path.resolve(opts.repoRoot || gitToplevel() || process.cwd());
  if (process.env.AAI_OPERATOR_MERGE !== '1' && !opts.operatorMerge) refuse('no_operator_merge', 'add --operator-merge (or set AAI_OPERATOR_MERGE=1) on the owner-directed merge command');
  if (!/^[0-9a-f]{40}$/.test(opts.expectHead)) refuse('bad_expect_head', '--expect-head must be 40 lower-case hex characters');
  const eff = resolvePlatform({ repoRoot });
  if (eff.mismatch) {
    console.log(`REFUSE platform_mismatch recorded=${eff.recorded} detected=${eff.detected} re-record: node .aai/scripts/platform.mjs record --force`);
    exit(3);
  }
  if (eff.platform !== 'azure') refuse('platform_not_azure', `effective platform is ${eff.platform}`);
  const adapter = createAdapter('azure', { cwd: repoRoot });
  const expectHead = opts.expectHead;
  const read = adapter.prView(n);
  if (!read.ok) refuse(adapter.refusalReason(read), read.detail);
  const before = read.value;
  if (before.state !== 'OPEN') refuse('not_open', `PR #${n} is ${before.state}`);
  if (before.isDraft) refuse('draft', `PR #${n} is a draft`);
  if (before.headRefOid !== expectHead) refuse('head_changed', `expected ${expectHead} found ${before.headRefOid}`);
  const done = completePr(n, repoRoot);
  if (!done.ok) refuse('merge_rejected', done.detail);
  const again = adapter.prView(n);
  if (!again.ok) { console.error(`platform: completion_pending re-read failed (${again.detail})`); exit(4); }
  const after = again.value;
  if (after.state === 'MERGED') {
    if (after.headRefOid === expectHead) {
      console.log(`MERGED PR #${n} head ${expectHead} merge ${after.mergeCommit?.oid ?? 'unknown'}`);
      exit(0);
    }
    console.error(`platform: head_race_lost expected ${expectHead} merged ${after.headRefOid}`);
    exit(5);
  }
  if (after.state === 'OPEN') { console.error(`platform: completion_pending PR #${n} is still active (branch policies or a queued completion)`); exit(4); }
  refuse('merge_rejected', `PR #${n} is ${after.state} after completion`);
}

const PR_WRITE_FLAGS = { 'pr-create': ['--title', '--base', '--head', '--body-file', '--resume-ref', '--repo-root'], 'pr-edit': ['--pr', '--body-file', '--repo-root'] };

function parsePrWriteArgs(sub, args) {
  const opts = {};
  for (let i = 0; i < args.length; i += 2) {
    if (!PR_WRITE_FLAGS[sub].includes(args[i])) usageError(`unknown flag "${args[i]}"`);
    if (args[i + 1] === undefined) usageError(`${args[i]} requires a value`);
    opts[args[i].slice(2)] = args[i + 1];
  }
  for (const flag of PR_WRITE_FLAGS[sub]) if (flag !== '--repo-root' && flag !== '--resume-ref' && opts[flag.slice(2)] === undefined) usageError(`${flag} is required`);
  if (sub === 'pr-edit' && !/^[1-9][0-9]*$/.test(opts.pr)) usageError('--pr <n> must be a positive integer');
  return opts;
}

function prepareResumeCreate(root, platform, opts, origin) {
  const identity = { platform, origin, head: opts.head, base: opts.base, ref: opts['resume-ref'] };
  const lookup = () => findResumePr({ root, ...identity });
  const result = lookup();
  if (!result.ok) refuse(result.reason, result.detail);
  if (result.value) {
    console.log(`PR ${result.value.url}`);
    exit(0);
  }
  return { origin, lookup, file: prCreateAttemptPath(root, identity) };
}

// D6: the /aai-pr create and description edit, through the adapter's fitted release writes.
function runPrWrite(sub, args) {
  const opts = parsePrWriteArgs(sub, args);
  const repoRoot = path.resolve(opts['repo-root'] || gitToplevel() || process.cwd());
  let origin;
  if (opts['resume-ref']) {
    try { origin = readPrOrigin(repoRoot); }
    catch { refuse('origin_fetch_push_mismatch', 'origin must have one matching fetch and push endpoint'); }
    if (!origin) refuse('repo_unreadable', 'origin is not configured');
  }
  const eff = resolvePlatform({ repoRoot, remoteUrl: origin });
  if (eff.mismatch) {
    console.log(`REFUSE platform_mismatch recorded=${eff.recorded} detected=${eff.detected} re-record: node .aai/scripts/platform.mjs record --force`);
    exit(3);
  }
  if (eff.platform !== 'github' && eff.platform !== 'azure') refuse('platform_generic', `effective platform is ${eff.platform}; open the pull request on your git host`);
  opts['body-file'] = path.resolve(opts['body-file']); // the fitted file and the file the host CLI sends are one file
  let text;
  try { text = fs.readFileSync(opts['body-file'], 'utf8'); } catch (e) { usageError(`cannot read --body-file (${e.code || e.message})`); }
  const fit = fitPrBody(text, eff.platform);
  if (fit.refused) refuse('description_over_limit', fit.refused);
  const release = createAdapter(eff.platform, { cwd: repoRoot }).release;
  const resume = opts['resume-ref'] ? prepareResumeCreate(repoRoot, eff.platform, opts, origin) : null;
  let repo;
  if (resume && eff.platform === 'github') {
    repo = `${githubApiHost(resume.origin)}/${githubRepoSlug(resume.origin)}`;
  } else {
    const view = release.repoView();
    try { repo = JSON.parse(view.stdout).nameWithOwner; } catch { /* below */ }
    if (view.error || view.status !== 0 || !repo) refuse('repo_unreadable', String(view.stderr || view.error?.message || '').split(/\r?\n/)[0]);
  }
  if (resume) {
    const claim = recordPrCreateAttempt(resume.file);
    if (claim.status === 'held') refuse('pr_create_uncertain', 'A previous create may have reached the host. Find and verify the existing PR before continuing.');
    if (claim.status !== 'claimed') refuse('pr_create_attempt_unwritable', 'Could not record the create intent before contacting the host.');
  }
  const n = Number(opts.pr);
  const result = sub === 'pr-create'
    ? release.prCreate({ repo, base: opts.base, head: opts.head, title: opts.title, bodyFile: opts['body-file'] })
    : release.prEdit({ repo, n, bodyFile: opts['body-file'] });
  if (result.refused) refuse(result.refused, String(result.stderr).trim());
  const overflowLine = (o) => (o.posted ? `OVERFLOW posted ${o.location}` : `OVERFLOW not_posted ${o.reason}`);
  if (result.error || result.status !== 0) {
    if (result.overflow) console.log(overflowLine(result.overflow));
    console.error(`platform: pr_write_failed ${String(result.stderr || result.error?.message || '').split(/\r?\n/).find((l) => l.trim()) || `exit ${result.status}`}`);
    exit(1);
  }
  if (resume) {
    const verified = resume.lookup();
    if (!verified.ok || !verified.value || verified.value.url !== String(result.stdout).trim().split('\n').pop().trim()) {
      refuse('pr_create_uncertain', 'The create result could not be verified against the open PR for origin and both branches.');
    }
  }
  console.log(sub === 'pr-create' ? `PR ${String(result.stdout).trim().split('\n').pop().trim()}` : `EDITED ${n}`);
  if (result.overflow) {
    console.log(overflowLine(result.overflow));
    if (result.overflow.described === false) {
      console.error('platform: description_not_updated the PR description still says the text is being posted; re-run pr-edit with the same body');
      exit(1);
    }
  }
  exit(0);
}

function main() {
  const [sub, ...rest] = process.argv.slice(2);
  if (sub === '-h' || sub === '--help') { console.log(USAGE); exit(0); }
  if (sub === 'record') runRecord(rest);
  if (sub === 'merge') runMerge(rest);
  if (sub === 'pr-create') {
    const at = rest.indexOf('--repo-root');
    timeStep('pr_create', { tool: 'platform.mjs', refused: [3], cwd: at < 0 ? undefined : rest[at + 1] });
    runPrWrite(sub, rest);
  }
  if (sub === 'pr-edit') runPrWrite(sub, rest);
  usageError(sub === undefined ? 'a subcommand is required' : `unknown subcommand "${sub}"`);
}

function realOrResolve(p) {
  try { return fs.realpathSync(p); } catch { return path.resolve(p); }
}
const isMain = process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url));
if (isMain) runMain(() => main());

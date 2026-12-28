#!/usr/bin/env node
// ci-metrics.mjs — CI wall time and reruns of a merged pull request
// (spec-flow-metrics-waits-stalls-ci D5, CHANGE-0292).
//
//   node .aai/scripts/ci-metrics.mjs record --pr <n> --ref <ref> [--repo <owner/name>] [--metrics <path>]
//
// Reads the PR's check data through `gh` and appends ONE record to
// docs/ai/METRICS.jsonl in the shape of the ledger's other typed records
// (timestamp, type, task — no ref_id, no date_utc, so no reader takes it for a
// ride summary):
//   { timestamp, type: 'pr_ci', task, pr, merged_utc, ci_wall_seconds,
//     ci_reruns, rerun_jobs: [{ name, reruns }], settle_basis, note }
// - ci_wall_seconds: the earliest created_at of the workflow runs on the PR's
//   final head commit to the latest completedAt of its required checks (all
//   checks when the repository requires none).
// - ci_reruns: the sum of run_attempt - 1 over the workflow runs of the PR: head
//   branch and head repository match, and the run was created while the PR was
//   open or for one of its commits (spec-untrue-reports D7).
// - rerun_jobs: per attempt k >= 2, the jobs that are not skipped and whose
//   started_at differs from the same-named job of attempt k-1 (a job that was
//   not rerun is listed again with its earlier started_at).
// A value that cannot be read is the string `unknown`, never a number; `gh`
// missing or failing still writes the record, with a NOTE (Degrade-with-NOTE).
// Exit: 0 written, already recorded or degraded; 2 usage; 3 the PR is not merged.
// Node stdlib only; `gh` is called with argument arrays.

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { nowIso } from './lib/iso-time.mjs';

const UNKNOWN = 'unknown';
const USAGE = 'usage: node ci-metrics.mjs record --pr <n> --ref <ref> [--repo <owner/name>] [--metrics <path>]';

function usage(msg) {
  process.stderr.write(`ci-metrics: ${msg}\n${USAGE}\n`);
  exit(2);
}

function parseArgs(argv) {
  if (argv[0] === '-h' || argv[0] === '--help') { process.stdout.write(`${USAGE}\n`); exit(0); }
  if (argv[0] !== 'record') usage('the only subcommand is record');
  const o = { pr: null, ref: null, repo: null, metrics: 'docs/ai/METRICS.jsonl' };
  for (let i = 1; i < argv.length; i += 1) {
    const key = argv[i];
    const val = argv[i + 1];
    if (!['--pr', '--ref', '--repo', '--metrics'].includes(key)) usage(`unknown argument "${key}"`);
    if (val === undefined || val.startsWith('--')) usage(`${key} requires a value`);
    o[key.slice(2)] = val;
    i += 1;
  }
  if (!/^\d+$/.test(o.pr ?? '') || Number(o.pr) < 1) usage('--pr must be a positive integer');
  if (!o.ref) usage('--ref is required');
  if (o.repo !== null && !/^[\w.-]+\/[\w.-]+$/.test(o.repo)) usage('--repo must be <owner>/<name>');
  return { ...o, pr: Number(o.pr) };
}

class ReadFailure extends Error {}

function gh(args, allowed = [0]) {
  const r = spawnSync('gh', args, { encoding: 'utf8', timeout: 60000, maxBuffer: 64 * 1024 * 1024 });
  if (r.error) throw new ReadFailure(r.error.code === 'ENOENT' ? 'gh not found on PATH' : `gh failed: ${r.error.message}`);
  if (!allowed.includes(r.status)) throw new ReadFailure(`gh ${args.slice(0, 2).join(' ')} exited ${r.status}: ${(r.stderr || '').trim().slice(0, 200)}`);
  // `gh pr checks` with nothing to list exits 1 with an empty stdout and says so on stderr.
  if (args[1] === 'checks' && !(r.stdout || '').trim() && /^no (required )?checks reported/.test((r.stderr || '').trim())) return [];
  try { return JSON.parse(r.stdout); } catch { throw new ReadFailure(`gh ${args.slice(0, 2).join(' ')} returned invalid JSON`); }
}

const pages = (value, key) => {
  if (!Array.isArray(value) || value.some((p) => !p || !Array.isArray(p[key]))) throw new ReadFailure(`malformed ${key} pages`);
  return value.flatMap((p) => p[key]);
};

const seconds = (from, to) => {
  const s = Math.round((Date.parse(to) - Date.parse(from)) / 1000);
  return Number.isFinite(s) && s >= 0 ? s : UNKNOWN;
};

// Whether a workflow run of the head branch name is this PR's. The time covers
// commits a force push replaced, the commits cover a push run that started
// before the PR was opened. A deleted fork leaves no repository on both sides.
function belongsToPr(run, pr) {
  const name = pr.headRepository?.name;
  const owner = pr.headRepositoryOwner?.login;
  const repo = name && owner ? `${owner}/${name}`.toLowerCase() : null;
  if ((run.head_repository?.full_name?.toLowerCase() ?? null) !== repo) return false;
  const at = Date.parse(run.created_at ?? '');
  return (at >= Date.parse(pr.createdAt) && at <= Date.parse(pr.mergedAt))
    || run.head_sha === pr.headRefOid || (pr.commits ?? []).some((c) => c.oid === run.head_sha);
}

// The wall time of the final head: first workflow run created -> last check completed.
function wallSeconds(headRuns, checks) {
  if (headRuns.length === 0 || checks.length === 0) return UNKNOWN;
  if (checks.some((c) => c.bucket === 'pending' || !Number.isFinite(Date.parse(c.completedAt ?? '')))) return UNKNOWN;
  const start = headRuns.map((r) => r.created_at).filter((t) => Number.isFinite(Date.parse(t ?? ''))).sort((a, b) => Date.parse(a) - Date.parse(b))[0];
  if (!start) return UNKNOWN;
  const end = checks.map((c) => c.completedAt).sort((a, b) => Date.parse(b) - Date.parse(a))[0];
  return seconds(start, end);
}

function rerunJobs(repo, runs) {
  const counts = new Map();
  for (const run of runs) {
    const attempts = Number(run.run_attempt);
    if (!Number.isSafeInteger(attempts) || attempts < 2) continue;
    let prevJobs = new Map();
    for (let k = 1; k <= attempts; k += 1) {
      const jobs = pages(gh(['api', '--paginate', '--slurp', `repos/${repo}/actions/runs/${run.id}/attempts/${k}/jobs?per_page=100`]), 'jobs');
      if (k >= 2) {
        for (const job of jobs) {
          const prev = prevJobs.get(job.name);
          const rerun = job.conclusion !== 'skipped' && (!prev || prev.started_at !== job.started_at);
          if (rerun) counts.set(job.name, (counts.get(job.name) ?? 0) + 1);
        }
      }
      prevJobs = new Map(jobs.map((j) => [j.name, j]));
    }
  }
  return [...counts].map(([name, reruns]) => ({ name, reruns }))
    .sort((a, b) => (b.reruns - a.reruns) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
}

// Reads what it can; the first failure leaves the remaining fields unknown.
function observe(opts) {
  const rec = { merged_utc: UNKNOWN, ci_wall_seconds: UNKNOWN, ci_reruns: UNKNOWN, rerun_jobs: UNKNOWN, settle_basis: null, note: null };
  let pr;
  try {
    pr = gh(['pr', 'view', String(opts.pr), ...(opts.repo ? ['--repo', opts.repo] : []), '--json', 'number,url,state,createdAt,mergedAt,headRefName,headRefOid,headRepository,headRepositoryOwner,commits']);
  } catch (err) {
    if (!(err instanceof ReadFailure)) throw err;
    return { rec: { ...rec, note: err.message } };
  }
  if (pr?.state !== 'MERGED') return { open: true, state: pr?.state ?? 'unknown' };
  rec.merged_utc = typeof pr.mergedAt === 'string' && Number.isFinite(Date.parse(pr.mergedAt)) ? pr.mergedAt : UNKNOWN;
  try {
    const repo = opts.repo ?? /^https:\/\/github\.com\/([\w.-]+\/[\w.-]+)\/pull\/\d+$/.exec(pr.url ?? '')?.[1];
    if (!repo) throw new ReadFailure('cannot name the PR repository from its URL');
    const runs = pages(gh(['api', '--paginate', '--slurp', `repos/${repo}/actions/runs?branch=${encodeURIComponent(pr.headRefName)}&per_page=100`]), 'workflow_runs')
      .filter((r) => r && r.head_branch === pr.headRefName).filter((r) => belongsToPr(r, pr));
    rec.ci_reruns = runs.reduce((sum, r) => sum + Math.max(0, (Number.isSafeInteger(r.run_attempt) ? r.run_attempt : 1) - 1), 0);
    const checkArgs = ['pr', 'checks', String(pr.number), '--repo', repo, '--json', 'name,bucket,completedAt'];
    let checks = gh([...checkArgs.slice(0, 5), '--required', ...checkArgs.slice(5)], [0, 1, 8]);
    rec.settle_basis = 'required';
    if (Array.isArray(checks) && checks.length === 0) {
      checks = gh(checkArgs, [0, 1, 8]);
      rec.settle_basis = 'all';
    }
    if (!Array.isArray(checks)) throw new ReadFailure('malformed checks');
    rec.ci_wall_seconds = wallSeconds(runs.filter((r) => r.head_sha === pr.headRefOid), checks);
    rec.rerun_jobs = rerunJobs(repo, runs);
  } catch (err) {
    if (!(err instanceof ReadFailure)) throw err;
    rec.note = err.message;
  }
  return { rec };
}

function latestFor(metricsPath, pr) {
  let text;
  try { text = fs.readFileSync(metricsPath, 'utf8'); } catch { return null; }
  let last = null;
  for (const line of text.split(/\r?\n/)) {
    if (!line.includes('"pr_ci"')) continue;
    try {
      const r = JSON.parse(line);
      if (r?.type === 'pr_ci' && r.pr === pr) last = r;
    } catch { /* not a record */ }
  }
  return last;
}

function main(argv) {
  const opts = parseArgs(argv);
  const metricsPath = path.resolve(opts.metrics);
  const previous = latestFor(metricsPath, opts.pr);
  // Only a record with every measurement read is final; a partial one is
  // superseded by the next run (readers take the latest record per PR).
  const complete = previous && previous.merged_utc !== UNKNOWN && typeof previous.ci_wall_seconds === 'number'
    && typeof previous.ci_reruns === 'number' && Array.isArray(previous.rerun_jobs);
  if (complete) {
    console.log(`ci-metrics: PR ${opts.pr} already recorded (${previous.timestamp}); nothing appended`);
    exit(0);
  }
  const seen = observe(opts);
  if (seen.open) {
    process.stderr.write(`ci-metrics: PR ${opts.pr} is ${seen.state}, not merged; nothing written\n`);
    exit(3);
  }
  const record = { timestamp: nowIso(), type: 'pr_ci', task: opts.ref, pr: opts.pr, ...seen.rec };
  fs.mkdirSync(path.dirname(metricsPath), { recursive: true });
  fs.appendFileSync(metricsPath, `${JSON.stringify(record)}\n`);
  if (record.note) process.stderr.write(`ci-metrics: NOTE ${record.note}; the fields it could not read are recorded as unknown\n`);
  console.log(`ci-metrics: PR ${opts.pr} recorded -> ${path.relative(process.cwd(), metricsPath) || metricsPath} (wall ${record.ci_wall_seconds}, reruns ${record.ci_reruns})`);
  exit(0);
}

runMain(() => main(process.argv.slice(2)));

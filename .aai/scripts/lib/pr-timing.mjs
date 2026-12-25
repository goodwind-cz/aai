// pr-timing.mjs — how long each step of the PR ceremony took
// (spec-pr-phase-timing, RFC-0016 phase E).
//
// The scripts that perform the steps call timeStep(); it appends one line at
// the start and one when the process exits. Staging and push are git commands
// of the shell, timed around by pr-step.mjs start and end. The record is
// `<git common dir>/aai/pr-steps.jsonl`: git never stages or reports it, one
// file serves every worktree of the clone, and it survives the removal of a
// worktree. It is never committed.
//
// `branch-guard.mjs --pr-run` opens a run (`open: true`). Every other caller
// records only while the newest run of the current branch passed its opening
// guard; outside a ceremony timeStep() writes and prints nothing.
//
// A failure here never reaches the caller: it prints one NOTE on stderr and
// the step goes on with the same stdout and exit code.
import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { parseRemoteUrl } from './project-identity.mjs';

export const PR_STEPS = ['preconditions', 'numbering', 'staging', 'close', 'push', 'pr_create', 'pr_stamp'];
const IDENTITY = ['run', 'attempt', 'step', 'tool', 'ref', 'repo', 'base', 'branch', 'head'];

const ENV = { ...process.env, GIT_TERMINAL_PROMPT: '0', GH_PROMPT_DISABLED: '1' };
function git(cwd, args) {
  return execFileSync('git', args, { cwd, encoding: 'utf8', timeout: 5000, env: ENV, stdio: ['ignore', 'pipe', 'ignore'] }).trim();
}

const firstLine = (err) => String(err?.message ?? err).split('\n')[0];
const note = (what) => { try { process.stderr.write(`NOTE pr-timing: ${what}; the step itself is not affected\n`); } catch { /* no stderr */ } };
const newId = () => `${new Date().toISOString().replace(/[-:]|\.\d+/g, '')}-${randomBytes(3).toString('hex')}`;

export function prStepsFile(cwd) {
  return path.join(path.resolve(cwd, git(cwd, ['rev-parse', '--git-common-dir'])), 'aai', 'pr-steps.jsonl');
}

// owner/name of origin without credentials, else the path of the main checkout.
function repoName(cwd, file) {
  try {
    const { slug } = parseRemoteUrl(git(cwd, ['remote', 'get-url', 'origin']));
    if (slug) return slug;
  } catch { /* no origin */ }
  return path.dirname(path.dirname(path.dirname(file)));
}

// The focused ride counts only when the branch carries its slug, the rule of
// the branch guard. Otherwise (the close cleared the focus, or the focus is on
// another ride) it is the ride of the newest run on this branch, else null.
function rideOf(file, branch, focus) {
  if (isText(focus) && branch.includes(focus)) return focus;
  return readPrRuns(file).runs.filter((r) => r.branch === branch && isText(r.ref)).pop()?.ref ?? null;
}

function append(file, line) {
  let lead = '';
  try {
    const size = fs.statSync(file).size;
    const last = Buffer.alloc(1);
    const fd = fs.openSync(file, 'r');
    try { if (size > 0 && fs.readSync(fd, last, 0, 1, size - 1) === 1 && last[0] !== 10) lead = '\n'; } finally { fs.closeSync(fd); }
  } catch (err) { if (err.code !== 'ENOENT') throw err; }
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.appendFileSync(file, `${lead}${JSON.stringify(line)}\n`);
}

// A run marked as a test records nothing. The test runners export AAI_RESIDUE_IN_TEST for every
// command they start, a suite that calls these scripts exports it itself, and
// `node --test` sets NODE_TEST_CONTEXT in the test files it runs. A test file
// started with plain `node` sets neither. Without this a suite run in the
// checkout of a ride would write its steps into the record of that ride.
const inTest = () => !['', '0'].includes(process.env.AAI_RESIDUE_IN_TEST ?? '') || Boolean(process.env.NODE_TEST_CONTEXT);

// The record, head and branch of the checkout, or null when there is nothing to record.
function placeOf(cwd, open) {
  if (inTest()) return null;
  try {
    let file;
    try { file = prStepsFile(cwd); } catch { cwd = process.cwd(); file = prStepsFile(cwd); }
    if (!open && !fs.existsSync(file)) return null;
    const [head, branch] = git(cwd, ['rev-parse', 'HEAD', '--abbrev-ref', 'HEAD']).split(/\r?\n/);
    return { cwd, file, head, branch };
  } catch (err) {
    if (open) throw err;
    return null;
  }
}

// The newest run of the branch, when its opening guard passed.
function openRun({ file, branch }) {
  const run = readPrRuns(file).runs.filter((r) => r.branch === branch).pop();
  return run?.attempts[0].outcome === 'ok' ? run : null;
}

// Appends the start line and returns { file, line }, or null when nothing is recorded.
function begin(step, { tool, cwd = process.cwd(), open = false, ref = null, base = null }, extra = {}) {
  try {
    const at = placeOf(cwd, open);
    if (!at) return null;
    const { file, head, branch } = at;
    const owner = open ? { run: newId(), ref: rideOf(file, branch, ref), base, repo: repoName(at.cwd, file) } : openRun(at);
    if (!owner) return null;
    const line = { v: 1, type: 'pr_step', phase: 'start', run: owner.run, attempt: newId(), step, tool,
      ref: owner.ref, repo: owner.repo, base: owner.base, branch, head, ts: new Date().toISOString(), ...extra };
    append(file, line);
    return { file, line };
  } catch (err) {
    note(`the start of ${step} is not recorded (${firstLine(err)})`);
    return null;
  }
}

function finish(file, line, code, outcome, durationMs) {
  const end = { v: 1, type: 'pr_step', phase: 'end' };
  for (const k of IDENTITY) end[k] = line[k];
  append(file, { ...end, ts: new Date().toISOString(), outcome, exit_code: code, duration_ms: durationMs });
}

// timeStep(step, { tool, cwd, open, ref, base, refused, ok }): the script that
// calls it is the step; the end is written when its process exits.
// `cwd` is the checkout the step works on, for a script that can be pointed at another one;
// when that is no git checkout, the step counts for the caller's own.
// `ref` is the focused ride; only an opening passes it.
// `refused` and `ok` are exit codes; 0 is always ok, any other code is failed.
export function timeStep(step, { refused = [], ok = [], ...opts }) {
  const begun = begin(step, opts);
  if (!begun) return;
  const from = process.hrtime.bigint();
  process.on('exit', (code) => {
    try {
      const outcome = code === 0 || ok.includes(code) ? 'ok' : refused.includes(code) ? 'refused' : 'failed';
      finish(begun.file, begun.line, code, outcome, Number((process.hrtime.bigint() - from) / 1000000n));
    } catch (err) {
      note(`the end of ${step} is not recorded (${firstLine(err)})`);
    }
  });
}

// startStep and endStep time a git command that runs between two processes of
// one shell. The start keeps the reading of the monotonic clock, which all
// processes of a machine share, and the id of that shell.
const monotonicMs = () => Number(process.hrtime.bigint() / 1000000n);

export function startStep(step, { tool }) {
  begin(step, { tool }, { shell: process.ppid, mono_ms: monotonicMs() });
}

// The pin guard in front of the git command refuses with these; git uses none of them.
const GUARD_REFUSED = [4, 5, 6, 7, 8];
const KILLED = [130, 137, 143, -1073741510]; // SIGINT, SIGKILL, SIGTERM as a shell reports them, Ctrl-C on Windows

// `code` null: the caller has no exit code, so the outcome is unknown.
export function endStep(step, { tool, code }) {
  try {
    const at = placeOf(process.cwd(), false);
    const run = at && openRun(at);
    if (!run) return;
    const last = run.attempts.filter((a) => a.step === step && a.tool === tool).pop();
    // A shell may replace itself with its last command, so this process can be the shell.
    // On Windows a POSIX shell starts every command through a process of its own, so the id says nothing.
    const mine = last?.outcome === 'no_end' && (process.platform === 'win32' || [process.ppid, process.pid].includes(last.shell));
    if (!mine) throw new Error('no start of this command');
    const ms = monotonicMs() - (last.mono_ms ?? NaN);
    const outcome = code === null ? 'unknown' : code === 0 ? 'ok' : GUARD_REFUSED.includes(code) ? 'refused' : KILLED.includes(code) ? 'interrupted' : 'failed';
    finish(at.file, { ...run, ...last }, code, outcome, ms >= 0 ? ms : null);
  } catch (err) {
    note(`the end of ${step} is not recorded (${firstLine(err)})`);
  }
}

const isText = (v) => typeof v === 'string' && v !== '';

// readPrRuns(file) -> { runs, unreadable }. Runs and attempts keep file order.
// An attempt without an end has outcome `no_end`; anything not measured is null.
export function readPrRuns(file) {
  const runs = new Map();
  const attempts = new Map();
  let unreadable = 0;
  let text = '';
  try { text = fs.readFileSync(file, 'utf8'); } catch (err) { if (err.code !== 'ENOENT') throw err; }
  for (const raw of text.split('\n')) {
    if (raw.trim() === '') continue;
    let e = null;
    try { e = JSON.parse(raw); } catch { /* counted below */ }
    const usable = e?.type === 'pr_step' && isText(e.run) && isText(e.attempt) && isText(e.step) && Number.isFinite(Date.parse(e.ts));
    if (usable && e.phase === 'start' && !attempts.has(e.attempt)) {
      if (!runs.has(e.run)) runs.set(e.run, { run: e.run, ref: e.ref, repo: e.repo, base: e.base, branch: e.branch, head: e.head, times: [], attempts: [] });
      const run = runs.get(e.run);
      const a = { attempt: e.attempt, shell: e.shell ?? null, mono_ms: e.mono_ms ?? null, step: e.step, tool: e.tool, head: e.head, started: e.ts, ended: null, duration_ms: null, outcome: 'no_end', exit_code: null, again_after: null };
      run.times.push(Date.parse(e.ts));
      run.attempts.push(a);
      attempts.set(e.attempt, a);
    } else if (usable && e.phase === 'end' && attempts.get(e.attempt)?.outcome === 'no_end') {
      const a = attempts.get(e.attempt);
      runs.get(e.run)?.times.push(Date.parse(e.ts));
      a.ended = e.ts;
      a.outcome = isText(e.outcome) ? e.outcome : 'unknown';
      a.exit_code = Number.isInteger(e.exit_code) ? e.exit_code : null;
      if (Number.isFinite(e.duration_ms) && e.duration_ms >= 0) a.duration_ms = e.duration_ms;
    } else unreadable += 1;
  }
  return { runs: [...runs.values()], unreadable };
}

// ceremonyOf(cwd, ref) -> the runs of one ride with their totals, or null when
// there is no run. Without a ref: the ride of the newest run on this branch, or
// the runs of this branch that name no ride when the newest one names none.
export function ceremonyOf(cwd, ref = null) {
  const file = prStepsFile(cwd);
  const { runs, unreadable } = readPrRuns(file);
  if (ref === null && runs.length === 0 && !unreadable) return null;
  let wanted = ref;
  let mine;
  if (ref === null) {
    const branch = git(cwd, ['rev-parse', '--abbrev-ref', 'HEAD']);
    const here = runs.filter((r) => r.branch === branch);
    wanted = here[here.length - 1]?.ref ?? null;
    if (wanted === null) mine = here.filter((r) => !isText(r.ref));
  }
  mine ??= runs.filter((r) => r.ref === wanted);
  if (mine.length === 0) {
    if (ref !== null) return { ref, file, unreadable, runs: [] };
    if (unreadable) throw new Error(`${unreadable} unreadable line(s) in ${file}, no run of this branch`);
    return null;
  }
  const last = new Map();
  return {
    ref: wanted, file, unreadable,
    runs: mine.map(({ times, ...run }) => {
      for (const a of run.attempts) {
        const key = `${run.branch}\n${a.step}\n${a.tool}`;
        const before = last.get(key);
        if (before && before !== 'ok') a.again_after = before;
        last.set(key, a.outcome);
      }
      const inside = run.attempts.some((a) => a.duration_ms === null) ? null : run.attempts.reduce((s, a) => s + a.duration_ms, 0);
      const ordered = times.every((t, i) => i === 0 || t >= times[i - 1]);
      const elapsed = ordered && times.length > 1 ? times[times.length - 1] - times[0] : null;
      const rest = inside === null || elapsed === null ? null : elapsed - inside;
      return {
        ...run,
        attempts: run.attempts.map(({ attempt, shell, mono_ms, ...shown }) => shown),
        no_record: PR_STEPS.filter((s) => !run.attempts.some((a) => a.step === s)),
        recorded_ms: inside,
        elapsed_ms: elapsed,
        // The two clocks may differ by a few milliseconds; a larger deficit is a moved clock.
        outside_ms: rest === null || rest < -1000 ? null : Math.max(0, rest),
        human_wait_ms: null, tokens: null, cost_usd: null,
      };
    }),
  };
}

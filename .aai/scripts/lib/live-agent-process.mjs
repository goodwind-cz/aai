// live-agent-process.mjs — ending the processes this server started, and nothing else
// (spec-live-reliability).
//
// On POSIX an agent leads its own process group, so a signal reaches whatever it spawned too. The
// group's number stays taken while any member lives, and can belong to somebody else afterwards:
// a group that was once seen empty is therefore never signalled again. Windows has neither groups
// nor a catchable SIGTERM: any signal force-ends the agent's whole process tree (taskkill /T /F, by
// absolute path because PATH may lack System32).
import { spawn, spawnSync } from 'node:child_process';
import { readFileSync, readlinkSync, realpathSync } from 'node:fs';
import { join, resolve } from 'node:path';

export const GROUPS = process.platform !== 'win32';
const KILL_GRACE_MS = 4_000;
const STOP_CAP_MS = 30_000;
const POLL_MS = 100;
const STEP_TIMEOUT_MS = 10 * 60_000;
const MAX_STEP_OUTPUT = 64 * 1024;

const running = child => child.exitCode === null && child.signalCode === null;
const emptied = new WeakSet();

function groupAlive(child) {
  if (!GROUPS || !child.pid || emptied.has(child)) return false;
  try { process.kill(-child.pid, 0); return true; }
  catch (error) { if (error.code === 'EPERM') return true; }
  if (!running(child)) emptied.add(child);
  return false;
}

// Looks at the group from the moment its leader exits, so that its end is noticed before the number
// can be used again. Returns the function that stops looking.
export function watchGroup(child) {
  let poll;
  const look = () => { if (!groupAlive(child)) clearInterval(poll); };
  const start = () => { poll = setInterval(look, POLL_MS); poll.unref(); look(); };
  child.once('exit', start);
  return () => { child.removeListener('exit', start); clearInterval(poll); };
}

export function signalAgent(child, signal, { groups = GROUPS, start = spawn } = {}) {
  const direct = () => { if (running(child)) child.kill(signal); };
  if (!child.pid) return;
  if (groups) {
    if (!running(child) && !groupAlive(child)) return;
    try { process.kill(-child.pid, signal); }
    catch { direct(); /* Not a group leader, or already gone. */ }
    return;
  }
  if (!running(child)) return;
  const taskkill = join(process.env.SystemRoot ?? 'C:\\Windows', 'System32', 'taskkill.exe');
  const killer = start(taskkill, ['/PID', String(child.pid), '/T', '/F'], { windowsHide: true, stdio: 'ignore' });
  killer.once('error', direct);
  killer.once('exit', code => { if (code !== 0) direct(); });
}

// Agents told to stop, with the checkout they still occupy, until nothing of them is left.
const ending = new Map();
export const checkoutKey = root => { try { return realpathSync(root); } catch { return resolve(root); } };

export function stoppingIn(root) {
  const key = checkoutKey(root);
  const held = () => [...ending.values()].filter(item => item.key === key);
  // Looks now instead of trusting the last poll: a run may read as paused before the next one.
  for (const item of held()) item.look();
  return held().length > 0;
}

// SIGTERM first; an agent (or anything it left behind) that ignores it is killed once the grace
// period passes. Resolves when nothing is left, or at the cap: something that cannot be ended must
// not hold its checkout until the server restarts.
export function terminate(child, root, { graceMs = KILL_GRACE_MS, capMs = STOP_CAP_MS,
  remains = item => running(item) || groupAlive(item), warn = line => process.stderr.write(line) } = {}) {
  if (!child.pid) return Promise.resolve();
  const known = ending.get(child);
  if (known) return known.ended;
  const begun = Date.now();
  let killed = false;
  let look;
  const ended = new Promise(done => {
    look = () => {
      const waited = Date.now() - begun;
      const left = remains(child);
      if (left && waited >= capMs) {
        warn(`aai-live: WARNING process ${child.pid} did not end within ${Math.round(capMs / 1000)} s; its checkout is released\n`);
      } else if (left) {
        if (!killed && waited >= graceMs) { killed = true; signalAgent(child, 'SIGKILL'); }
        return;
      }
      clearInterval(poll);
      ending.delete(child);
      done();
    };
    const poll = setInterval(look, POLL_MS);
    poll.unref();
  });
  ending.set(child, { key: root ? checkoutKey(root) : null, ended, look });
  signalAgent(child, 'SIGTERM');
  return ended;
}

// Every process of this server, including the ones already told to stop.
export function endAll(children) {
  for (const child of children) terminate(child, null);
  return Promise.all([...ending.values()].map(item => item.ended));
}

// One preparation step without blocking the server. A step that is aborted or timed out has fully
// ended, with everything it spawned, before the promise settles.
export function runStep(executable, args, { cwd, env, signal, step, timeoutMs = STEP_TIMEOUT_MS }) {
  return new Promise((done, reject) => {
    if (signal?.aborted) { reject(new Error(`${step}: aborted`)); return; }
    const child = spawn(executable, args, { cwd, env, windowsHide: true, detached: GROUPS, stdio: ['ignore', 'pipe', 'pipe'] });
    const unwatch = watchGroup(child);
    const output = { stdout: '', stderr: '' };
    for (const name of ['stdout', 'stderr']) {
      child[name].setEncoding('utf8').on('data', text => { output[name] = (output[name] + text).slice(-MAX_STEP_OUTPUT); });
    }
    let stopped;
    const stop = reason => { stopped ??= { reason, ended: terminate(child, null) }; };
    const abort = () => stop('aborted');
    signal?.addEventListener('abort', abort, { once: true });
    const timer = setTimeout(() => stop(`timed out after ${Math.round(timeoutMs / 1000)} s`), timeoutMs);
    const settle = async (error, code) => {
      clearTimeout(timer);
      signal?.removeEventListener('abort', abort);
      await stopped?.ended;
      unwatch();
      if (!stopped && !error && code === 0) { done(output.stdout.trim()); return; }
      const detail = stopped?.reason ?? (output.stderr.trim() || output.stdout.trim() || error?.message || `exit ${code}`);
      reject(new Error(`${step}: ${detail.split('\n').at(-1)}`.slice(0, 300)));
    };
    child.once('error', error => { void settle(error); });
    child.once('close', code => { void settle(null, code); });
  });
}

// --- the owning server of a run --------------------------------------------------------------

export function processAlive(pid) {
  if (!pid) return false;
  try { process.kill(pid, 0); return true; }
  catch (error) { return error.code === 'EPERM'; }
}

// What tells a process from a later one with the same pid, or null when it cannot be told. It names
// the pid: an older server claims a run without touching the identity its previous owner left there.
export function processIdentity(pid) {
  try {
    if (process.platform === 'linux') {
      const stat = readFileSync(`/proc/${pid}/stat`, 'utf8');
      const ticks = stat.slice(stat.lastIndexOf(')') + 2).split(' ')[19];
      const boot = readFileSync('/proc/sys/kernel/random/boot_id', 'utf8').trim();
      return /^\d+$/.test(ticks) && boot ? `linux ${pid} ${readlinkSync('/proc/self/ns/pid')} ${boot} ${ticks}` : null;
    }
    if (process.platform === 'win32') return null;
    // By absolute path: the server may run with a PATH that lacks /bin.
    const run = spawnSync('/bin/ps', ['-o', 'lstart=', '-p', String(pid)],
      { encoding: 'utf8', timeout: 2_000, env: { ...process.env, LC_ALL: 'C', TZ: 'UTC0' } });
    const started = run.status === 0 ? run.stdout.trim().replace(/\s+/g, ' ') : '';
    return started ? `ps ${pid} ${started}` : null;
  } catch { return null; }
}

// Another pid, pid namespace or kind of record, or an unreadable process, proves nothing.
function differs(recorded, current) {
  if (!current || recorded === current) return false;
  const [a, b] = [recorded.split(' '), current.split(' ')];
  return a[0] === b[0] && a[1] === b[1] && a.length === b.length && (a[0] === 'ps' || a[2] === b[2]);
}

const verdicts = new Map();
const SAME_FOR_MS = 5_000;

function replaced(pid, started) {
  if (!started) return false;
  const key = `${pid} ${started}`;
  const known = verdicts.get(key);
  if (known && (known.other || Date.now() - known.at < SAME_FOR_MS)) return known.other;
  const other = differs(started, processIdentity(pid));
  verdicts.set(key, { other, at: Date.now() });
  return other;
}

// False only when the recorded owner is provably gone; any doubt counts as alive.
export function ownerAlive(pid, started) {
  return processAlive(pid) && !replaced(pid, started);
}

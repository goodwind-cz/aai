// live-ship-clone.mjs — the own clone of a Codex ship run (spec-live-codex-ship-reaches-pr).
//
// A Codex run may write its whole clone, `.git` included, so once the agent has started
// everything in the clone is untrusted: git there can execute what the run planted (config,
// config.worktree, commondir, hooks) and any path can be a symlink. Two halves follow:
//   prepareShipClone  runs git and project scripts in the clone, only BEFORE the agent starts;
//   cloneWaiting      reads one bounded regular file AFTER it, and nothing else ever does.
import { execFile } from 'node:child_process';
import { closeSync, constants, copyFileSync, existsSync, fstatSync, lstatSync, mkdirSync, openSync, readSync,
  realpathSync, renameSync, rmSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { gitEnv } from './check-binding.mjs';
import { parseWaiting } from './live-waiting.mjs';

export const CLONE_ERROR_PREFIX = 'Příprava vlastní kopie selhala';
export const CLONE_PATH_EXISTS = 'cesta už existuje a zůstává beze změny';
const STEP_TIMEOUT_MS = 10 * 60_000;
const MAX_STATE_BYTES = 1 << 20;

function run(executable, args, { cwd, signal, step }) {
  const env = { ...gitEnv(), GIT_TERMINAL_PROMPT: '0' };
  delete env.AAI_ROLE;
  return new Promise((done, reject) => {
    execFile(executable, args, { cwd, env, signal, encoding: 'utf8', windowsHide: true, timeout: STEP_TIMEOUT_MS, maxBuffer: 16 * 1024 * 1024 },
      (error, stdout, stderr) => {
        if (!error) return done(stdout.trim());
        const detail = (stderr || stdout || error.message).trim().split('\n').at(-1);
        reject(new Error(`${step}: ${detail}`));
      });
  });
}

// Beside the primary checkout, also when the ship starts from a linked one.
export const shipClonePath = (primary, ref) => join(dirname(primary), `${basename(primary)}-codex-${ref}`);

// Options of one run: its own .git and the network. Everything else outside the clone stays as
// workspace-write leaves it, so the main repository is not writable.
export function cloneSandboxArgs(clone) {
  return ['-c', `sandbox_workspace_write.writable_roots=${JSON.stringify([join(clone, '.git')])}`,
    '-c', 'sandbox_workspace_write.network_access=true'];
}

export function cloneExists(clone) {
  try { return lstatSync(clone).isDirectory(); } catch { return false; }
}

// Returns the notes the operator and the agent must know. Any failure removes the directory this
// call created: no agent has run in it, it holds only copies.
export async function prepareShipClone({ root, path, draft, focusType, signal }) {
  const fail = error => new Error(error.message.startsWith(CLONE_ERROR_PREFIX) ? error.message : `${CLONE_ERROR_PREFIX}: ${error.message}`.slice(0, 500));
  let created = false;
  try {
    if (existsSync(path)) throw new Error(`${CLONE_PATH_EXISTS}: ${path}`);
    const branch = `feature/${draft.ref}`;
    const source = args => run('git', args, { cwd: root, signal, step: `git ${args[0]}` });
    const optional = args => source(args).catch(() => '');
    const origin = await source(['remote', 'get-url', 'origin']);
    if (await optional(['rev-parse', '--verify', '--quiet', `refs/remotes/origin/${branch}`])) throw new Error(`${branch} už existuje v origin: ${path}`);
    const head = await source(['rev-parse', '--verify', 'HEAD^{commit}']);
    const base = await optional(['symbolic-ref', '--short', '-q', 'HEAD']);

    mkdirSync(path);
    created = true;
    const git = args => run('git', args, { cwd: path, signal, step: `git ${args[0]}` });
    await git(['init', '-q', '-b', branch]);
    for (const key of ['user.name', 'user.email']) {
      const value = await optional(['config', '--get', key]);
      if (value) await git(['config', key, value]);
    }
    // A pack transfer from the checkout: no hardlinks, no alternates, no network, no other local branch.
    await git(['fetch', '-q', '--no-tags', '--no-write-fetch-head', '--no-recurse-submodules', '--update-shallow', realpathSync(root),
      'HEAD', '+refs/remotes/origin/*:refs/remotes/origin/*', '^refs/remotes/origin/HEAD']);
    await git(['remote', 'add', 'origin', origin]);
    const remoteHead = await optional(['symbolic-ref', '-q', 'refs/remotes/origin/HEAD']);
    if (remoteHead) await git(['symbolic-ref', 'refs/remotes/origin/HEAD', remoteHead]);
    if (base && base !== branch) await git(['update-ref', `refs/heads/${base}`, head]);
    await git(['reset', '-q', '--hard', head]);

    const node = (script, args, step) => run(process.execPath, [script, ...args], { cwd: path, signal, step });
    const own = name => join(path, '.aai/scripts', name);
    await node(join(root, '.aai/scripts/worktree-seed.mjs'), ['--source', realpathSync(root), '--target', path, '--clone'], 'worktree-seed');
    mkdirSync(dirname(join(path, draft.path)), { recursive: true });
    copyFileSync(join(root, draft.path), join(path, draft.path));
    mkdirSync(join(path, 'docs/ai'), { recursive: true });
    const state = join(path, 'docs/ai/STATE.yaml');
    if (existsSync(state)) renameSync(state, `${state}.pre-worktree`);
    await node(own('check-state.mjs'), ['--repair'], 'check-state --repair');
    await node(own('state.mjs'), ['set-focus', '--type', focusType, '--ref', draft.ref, '--path', draft.path], 'state set-focus');
    await node(own('state.mjs'), ['set-worktree', '--user-decision', 'worktree', '--base-ref', base || head, '--branch', branch, '--path', path], 'state set-worktree');
    await node(own('check-state.mjs'), [], 'check-state');
    const notes = [];
    // A user-wide core.hooksPath would send the installer outside the clone.
    const hooks = resolve(path, await git(['rev-parse', '--git-path', 'hooks']));
    const installed = hooks === join(path, '.git', 'hooks')
      ? node(own('install-pre-commit-hook.mjs'), [], 'install-pre-commit-hook')
      : Promise.reject(new Error(`core.hooksPath points outside the clone: ${hooks}`));
    await installed.catch(error => {
      if (signal?.aborted) throw error;
      notes.push(`The AAI git hooks are not installed in this clone (${error.message.slice(0, 200)}). Run the checks they would run yourself.`);
    });
    return notes;
  } catch (error) {
    if (created) rmSync(path, { recursive: true, force: true, maxRetries: 3 });
    throw fail(error);
  }
}

// One regular file of the clone, at most MAX_STATE_BYTES, reached without following a symlink.
function readCloneFile(clone, rel) {
  let file = clone;
  for (const part of rel.split('/')) {
    file = join(file, part);
    const stat = lstatSync(file, { throwIfNoEntry: false });
    if (!stat || stat.isSymbolicLink()) return null;
  }
  const fd = openSync(file, constants.O_RDONLY | (constants.O_NOFOLLOW ?? 0) | (constants.O_NONBLOCK ?? 0));
  try {
    const stat = fstatSync(fd);
    if (!stat.isFile() || stat.size > MAX_STATE_BYTES) return null;
    const buffer = Buffer.alloc(MAX_STATE_BYTES);
    return buffer.toString('utf8', 0, readSync(fd, buffer, 0, buffer.length, 0));
  } finally { closeSync(fd); }
}

// The question the ride parked in its clone, or null.
export function cloneWaiting(clone, ref) {
  let text;
  try { text = readCloneFile(clone, 'docs/ai/STATE.yaml'); } catch { return null; }
  const waiting = text === null ? null : parseWaiting(text).waiting;
  return waiting?.ref === ref ? waiting : null;
}

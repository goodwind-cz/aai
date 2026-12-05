// Read-only update discovery. Network work stays outside the board poll.
import { spawn } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { lstatSync, readFileSync, realpathSync } from 'node:fs';
import { isAbsolute, join, relative, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { parsePin } from '../layer-drift.mjs';
import { canonicalGuard, linkedWorktreeRefusal } from '../aai-update.mjs';

const cache = new Map();
const ttl = 60_000;
export const updateEnvironment = () => {
  const env = { ...process.env, GIT_TERMINAL_PROMPT: '0', GCM_INTERACTIVE: 'never' };
  for (const key of ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'AAI_UPDATE_SYNC_RUNNER']) delete env[key];
  return env;
};

export function updateInstalledFile(root, rel) {
  try {
    const path = join(root, rel), stat = lstatSync(path);
    const inside = relative(realpathSync(root), realpathSync(path));
    if (stat.isFile() && stat.size <= 2 * 1024 * 1024 && inside && !isAbsolute(inside) && inside !== '..' && !inside.startsWith(`..${sep}`)) return path;
  } catch { /* Missing installed component. */ }
  return null;
}

function pinIdentity(root) {
  const file = updateInstalledFile(root, '.aai/system/AAI_PIN.md');
  let text = '';
  try { if (file) text = readFileSync(file, 'utf8'); } catch { /* Unreadable pin remains unverifiable. */ }
  return { pin: parsePin(text), identity: createHash('sha256').update(text).digest('hex') };
}

// Credential-free HTTPS or a verified local repository; never a Git transport
// helper, shell expression, option, or implicit fallback repository.
function trustedSource(pin) {
  const value = pin.canonicalRepo ?? pin.sourcePath;
  if (!value) return null;
  try {
    if (value.startsWith('https://')) {
      const url = new URL(value);
      if (url.protocol !== 'https:' || url.username || url.password || url.search || url.hash) return null;
      return { probe: url.href, apply: url.href };
    }
    let path = value;
    if (value.startsWith('file:')) {
      const url = new URL(value);
      if (url.hostname || url.search || url.hash) return null;
      path = fileURLToPath(url);
    }
    if (!isAbsolute(path)) return null;
    path = realpathSync(path);
    if (!lstatSync(path).isDirectory()) return null;
    return { probe: path, apply: pathToFileURL(path).href };
  } catch { return null; }
}

function command(file, argv, root, limit = 8_000) {
  return new Promise(resolve => {
    let output = '', overflow = false, timedOut = false;
    const child = spawn(file, argv, { cwd: root, env: updateEnvironment(), stdio: ['ignore', 'pipe', 'ignore'], windowsHide: true });
    const timer = setTimeout(() => { timedOut = true; child.kill('SIGKILL'); }, limit);
    child.stdout.setEncoding('utf8').on('data', chunk => {
      output += chunk;
      if (output.length > 32 * 1024) { overflow = true; child.kill('SIGKILL'); output = ''; }
    });
    child.once('error', () => { clearTimeout(timer); resolve(null); });
    child.once('close', code => { clearTimeout(timer); resolve(timedOut || overflow ? null : { code, output: output.trim() }); });
  });
}

async function check(root, identity, pin) {
  const base = { state: 'unavailable', checkedAt: new Date().toISOString(), pinCommit: pin.commit ?? null,
    upstreamCommit: null, source: null, ref: 'main', reason: null, eligible: false, token: null };
  const source = trustedSource(pin);
  base.source = source?.probe ?? null;
  const updater = updateInstalledFile(root, '.aai/scripts/aai-update.mjs');
  const drift = updateInstalledFile(root, '.aai/scripts/layer-drift.mjs');
  if (!updater || !drift) return { ...base, reason: 'missing-script' };
  const git = (...argv) => command('git', ['-C', root, ...argv], root, 2_000);
  const [gitDir, commonDir, origin, sourceRepo] = await Promise.all([
    git('rev-parse', '--absolute-git-dir'), git('rev-parse', '--git-common-dir'), git('config', '--get', 'remote.origin.url'),
    source && isAbsolute(source.probe) ? command('git', ['-C', source.probe, 'rev-parse', '--git-dir'], root, 2_000) : Promise.resolve({ code: 0 }),
  ]);
  // Reuse canonical refusal policy with already bounded, asynchronously read Git values.
  const canned = (_file, argv) => {
    const value = argv.includes('--absolute-git-dir') ? gitDir : argv.includes('--git-common-dir') ? commonDir : origin;
    return { status: value?.code, stdout: value?.output ?? '' };
  };
  if (linkedWorktreeRefusal(root, canned, updateEnvironment())) return { ...base, reason: 'linked-worktree' };
  if (canonicalGuard({ repo: 'goodwind-cz/aai', target: root, spawn: canned }).refused) return { ...base, reason: 'canonical-checkout' };
  if (!source || !/^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(pin.commit ?? '') || sourceRepo?.code !== 0) return { ...base, reason: 'untrusted-source' };
  if ((isAbsolute(source.probe) && realpathSync(root) === source.probe) || canonicalGuard({ repo: source.apply, target: root, spawn: canned }).refused) return { ...base, reason: 'canonical-checkout' };
  const result = await command(process.execPath, [drift, '--json', '--remote', source.probe, '--ref', 'main', '--timeout-ms', '1500'], root);
  try {
    const data = JSON.parse(result?.output ?? '');
    if (![0, 3].includes(result.code) || !['up_to_date', 'behind'].includes(data.status) || !/^[a-f0-9]{40,64}$/.test(data.canonical_head ?? '') || data.pin_commit !== pin.commit) throw new Error('unavailable');
    const state = data.status === 'behind' ? 'update_available' : 'current';
    return { ...base, state, upstreamCommit: data.canonical_head, eligible: true, token: randomUUID(),
      _binding: { identity, source: source.apply, ref: 'main', sha: data.canonical_head } };
  } catch { return { ...base, reason: 'probe-unavailable' }; }
}

export async function discoverProjectUpdate(root, { fresh = false, internal = false } = {}) {
  root = realpathSync(root);
  const { identity, pin } = pinIdentity(root);
  let entry = cache.get(root);
  if (fresh || !entry || entry.identity !== identity || Date.now() - entry.at >= ttl) {
    entry = { identity, at: Date.now(), promise: check(root, identity, pin).catch(() => ({
      state: 'unavailable', checkedAt: new Date().toISOString(), pinCommit: pin.commit ?? null,
      upstreamCommit: null, source: null, ref: 'main', reason: 'probe-unavailable', eligible: false, token: null,
    })) };
    cache.set(root, entry);
  }
  const value = await entry.promise;
  if (internal) return value;
  const { _binding, ...publicValue } = value;
  return publicValue;
}

export async function checkedProjectUpdate(root, token) {
  const previous = await discoverProjectUpdate(root, { internal: true });
  if (typeof token !== 'string' || token !== previous.token || previous.state !== 'update_available') throw new Error('stale-check');
  const next = await discoverProjectUpdate(root, { fresh: true, internal: true });
  if (!next.eligible || JSON.stringify(previous._binding) !== JSON.stringify(next._binding)) throw new Error('stale-check');
  return next._binding;
}

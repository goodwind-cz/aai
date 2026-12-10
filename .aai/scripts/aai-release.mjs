#!/usr/bin/env node
// aai-release.mjs: the whole /aai-release command in one module (RFC-0017 phase 5). aai-release.sh and aai-release.ps1 are
// permanent thin launchers of it. It parses the flags, checks the repository and CHANGELOG.md, resolves the version, hands a
// remote --confirm to release-finish.mjs (run in process), prints the plan (release-cut.mjs plan) or runs the local cut (release-cut.mjs check
// and roll, a release branch in a temporary worktree). Node stdlib only; importing it has no side effect.
//
//   aai-release.mjs [--launcher sh|ps1] [--launcher-path P] [--version V] [--dry-run] [--confirm|--yes] [--no-remote] [--since REF] [-h|--help]
//
// Exit codes: 0 ok | 1 bad argument or version | 10 not a git repository | 11 no CHANGELOG.md | 14 release branch with unmerged
//   commits | 20 refused (a failing git step, an interruption keeps 130 or 143) | the exit codes of release-cut.mjs and
//   release-finish.mjs relayed (12 13 15 20 8). See .aai/SKILL_RELEASE.prompt.md.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { main as cutMain } from './release-cut.mjs';
import { resolvePlatform, createAdapter } from './lib/platform-adapter.mjs';
import { previewPromotion } from './lib/release-promotion.mjs';
import { resolveAttribution } from './lib/attribution.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const FINISH_SCRIPT = 'release-finish.mjs';
const REPORT_HEADER = '## aai-release — cut complete';
const EXIT = { USAGE: 1, NOT_REPO: 10, NO_CHANGELOG: 11, BRANCH: 14, REFUSED: 20 };
const SIGNALS = { SIGINT: 130, SIGTERM: 143 };

const FLAG_NAMES = {
  sh: { head: 'usage: aai-release.sh [--version <v>] [--dry-run] [--confirm] [--no-remote]', yes: '--yes', nr: '--no-remote', since: '--since' },
  ps1: { head: 'usage: aai-release.ps1 [-Version <v>] [-DryRun] [-Confirm] [-NoRemote]', yes: '-Yes', nr: '-NoRemote', since: '-Since' },
};

export function usage(launcher) {
  const f = FLAG_NAMES[launcher] ?? FLAG_NAMES.sh;
  return [
    f.head,
    `  ${f.yes} is the same as the confirm flag (the cut)`,
    '  default version: CalVer vYYYY.MM.DD (UTC); AAI_RELEASE_DATE=YYYY-MM-DD pins the date',
    `  AAI_RELEASE_NO_REMOTE=1 is the same as ${f.nr}`,
    `  ${f.since} <ref> audits only commits after <ref> (a first release on existing history)`,
    'Exit codes: see .aai/SKILL_RELEASE.prompt.md',
  ];
}

// PS1_FLAGS: the PowerShell spellings (lower-cased) accepted under --launcher ps1 and the double-dash flag each stands for.
const PS1_FLAGS = { '-version': '--version', '-dryrun': '--dry-run', '-confirm': '--confirm', '-yes': '--yes', '-noremote': '--no-remote', '-since': '--since' };
// The PowerShell flags that take a value rather than a switch boolean.
const VALUE_FLAGS = new Set(['--version', '--since']);

// matchPs1Flag: a PowerShell flag name by its full name or an unambiguous prefix, as the old parameter binder bound it, in any
// letter case. Returns { flag }, { ambiguous: [names] } for a prefix of more than one flag, or null.
function matchPs1Flag(name, table = PS1_FLAGS) {
  const low = name.toLowerCase();
  if (low.length < 2) return null;
  if (table[low]) return { flag: table[low] };
  const hits = Object.keys(table).filter((k) => k.startsWith(low));
  if (hits.length === 1) return { flag: table[hits[0]] };
  return hits.length > 1 ? { ambiguous: hits } : null;
}

// ps1Form: under --launcher ps1 a PowerShell spelling mapped to the double-dash form ('' = a switch given false), a
// { ambiguous } refusal, or null when it is not a PowerShell flag.
function ps1Form(a, table) {
  const m = /^(-[A-Za-z]+)(?::([\s\S]*))?$/.exec(a);
  const hit = m && matchPs1Flag(m[1], table);
  if (!hit || hit.ambiguous) return hit;
  if (m[2] === undefined) return hit.flag;
  if (VALUE_FLAGS.has(hit.flag)) return `${hit.flag}=${m[2]}`;
  const b = /^\$?(true|false)$/i.exec(m[2]);
  return !b ? null : b[1].toLowerCase() === 'true' ? hit.flag : '';
}

// parseArgs: the launcher pair comes first, the user's flags follow verbatim. Returns the options or { error, code }.
export function parseArgs(argv, env = {}, ps1Flags = PS1_FLAGS) {
  const o = { launcher: 'sh', launcherPath: '', version: '', dryRun: false, confirm: false, noRemote: env.AAI_RELEASE_NO_REMOTE === '1', help: false };
  let bare = null;
  for (let i = 0; i < argv.length; i++) {
    let orig = argv[i];
    // Windows PowerShell 5.1 under -File hands -Switch:value over as two tokens (-Switch: then the value): join them.
    if (o.launcher === 'ps1' && /^-[A-Za-z]+:$/.test(orig) && i + 1 < argv.length && !/^-[A-Za-z]/.test(argv[i + 1])) orig += argv[++i];
    // It may also drop the colon (-Switch, then the boolean word): a switch followed by a boolean word takes it as its value.
    else if (o.launcher === 'ps1' && /^-[A-Za-z]+$/.test(orig) && /^\$?(true|false)$/i.test(argv[i + 1] ?? '')) {
      const hit = matchPs1Flag(orig, ps1Flags);
      if (hit?.flag && !VALUE_FLAGS.has(hit.flag)) orig += `:${argv[++i]}`;
    }
    const mapped = o.launcher === 'ps1' ? ps1Form(orig, ps1Flags) : null;
    if (mapped === '') continue;
    if (mapped?.ambiguous) return { error: [`REFUSED: ambiguous argument ${orig}: matches ${mapped.ambiguous.join(', ')}.`], code: EXIT.USAGE };
    const a = mapped ?? orig;
    // The first bare word is the version, as the old launcher bound it by position; it is checked after the loop.
    if (o.launcher === 'ps1' && mapped === null && orig !== '' && !orig.startsWith('-')) {
      if (bare !== null) return { error: [`Unknown argument: ${orig}`, 'Run with --help for usage.'], code: EXIT.USAGE };
      bare = orig;
      continue;
    }
    if (a === '--launcher' && (argv[i + 1] === 'sh' || argv[i + 1] === 'ps1')) o.launcher = argv[++i];
    else if (a === '--launcher-path' && i + 1 < argv.length) o.launcherPath = argv[++i];
    else if (a === '--version' || a.startsWith('--version=')) {
      const v = a === '--version' ? argv[i + 1] : a.slice('--version='.length);
      if (!v || v.startsWith('-')) return { error: ['REFUSED: --version needs a value.'], code: EXIT.USAGE };
      o.version = v;
      if (a === '--version') i++;
    } else if (a === '--since' || a.startsWith('--since=')) {
      const v = a === '--since' ? argv[i + 1] : a.slice('--since='.length);
      if (!v || v.startsWith('-')) return { error: ['REFUSED: --since needs a value.'], code: EXIT.USAGE };
      o.since = v;
      if (a === '--since') i++;
    } else if (a === '--dry-run') o.dryRun = true;
    else if (a === '--confirm' || a === '--yes') o.confirm = true;
    else if (a === '--no-remote') o.noRemote = true;
    else if (a === '-h' || a === '--help') { o.help = true; return o; }
    else return { error: [`Unknown argument: ${orig}`, 'Run with --help for usage.'], code: EXIT.USAGE };
  }
  if (bare !== null) {
    if (o.version) return { error: [`Unknown argument: ${bare}`, 'Run with --help for usage.'], code: EXIT.USAGE };
    o.version = bare;
  }
  if (o.dryRun) o.confirm = false;
  if (!o.launcherPath) o.launcherPath = path.join(HERE, o.launcher === 'ps1' ? 'aai-release.ps1' : 'aai-release.sh');
  return o;
}

export function resolveVersion({ version, env, now }) {
  if (version) return version;
  if (env.AAI_RELEASE_DATE) return `v${env.AAI_RELEASE_DATE.replace(/-/g, '.')}`;
  return `v${now.toISOString().slice(0, 10).replace(/-/g, '.')}`;
}

const nrFlag = (launcher) => FLAG_NAMES[launcher === 'ps1' ? 'ps1' : 'sh'].nr;

// platformBlock: the reason the plan's publish path is blocked, or '' (DB-15, DB-16 and the two GitHub reasons).
export function platformBlock({ root, noRemote, launcher = 'sh', deps, platform }) {
  if (noRemote) return '';
  const { resolved, adapter } = platform ?? deps.adapter(root);
  if (resolved.mismatch) {
    return `platform record does not match the remote (recorded=${resolved.recorded}, detected=${resolved.detected}); re-record: node .aai/scripts/platform.mjs record --force`;
  }
  if (resolved.platform === 'azure') return '';
  if (resolved.platform !== 'github') {
    return `the remote release finish runs on GitHub and Azure DevOps (platform ${resolved.platform}); cut locally with ${nrFlag(launcher)}`;
  }
  const auth = adapter.authStatus();
  if (auth === 'cli_missing') return 'gh CLI not found on PATH';
  if (auth !== 'ok') return 'gh CLI not authenticated (gh auth status failed)';
  return '';
}

export function cutReport({ version, branch, sha, short, launcher }) {
  return [
    REPORT_HEADER,
    `- Version: ${version}`,
    `- Commit:  ${short}`,
    `- Release branch: ${branch} (${sha})`,
    `- Remote:  SKIPPED (${nrFlag(launcher)}/AAI_RELEASE_NO_REMOTE=1) — release branch ${branch} created locally at ${sha}`,
  ];
}

const first = (r) => String(r.stdout ?? '').trim();

function targetBranch(root, deps) {
  const sym = deps.git(['symbolic-ref', 'refs/remotes/origin/HEAD'], root);
  const fromOrigin = sym.status === 0 ? first(sym).replace(/^refs\/remotes\/origin\//, '') : '';
  if (fromOrigin) return fromOrigin;
  const has = (ref) => deps.git(['rev-parse', '-q', '--verify', ref], root).status === 0;
  if (has('refs/remotes/origin/main') || has('refs/heads/main')) return 'main';
  const head = deps.git(['rev-parse', '--abbrev-ref', 'HEAD'], root);
  const name = head.status === 0 ? first(head) : '';
  return !name || name === 'HEAD' ? 'main' : name;
}

const VERSION_DOC = (version) => [
  '# AAI Version', '', `- Version: ${version}`, '', 'Notes:',
  '- Written by the release engines (aai-release.sh / aai-release.ps1) at each cut;',
  '  consumed by `.aai/scripts/aai-sync.*` to stamp `Template version:` into the',
  "  target project's `.aai/system/AAI_PIN.md`. Do not edit by hand.", '',
].join('\n');

// gitStep: a failing git step of the cut ends the cut with the git-command refusal (DB-07).
class Refusal extends Error {}
function gitStep(deps, args, cwd) {
  const r = deps.git(args, cwd);
  if (r.status !== 0) {
    const detail = String(r.stderr ?? '').split('\n').find((l) => l.trim()) ?? `exit ${r.status}`;
    const e = new Refusal(`REFUSED: git-command — git ${args.join(' ')}: ${detail.trim()}`);
    // The signal that killed the git child, when it was one the cut handles (DB-14).
    e.signal = SIGNALS[r.signal] ? r.signal : '';
    throw e;
  }
  return first(r);
}

// localCut: reuse rule for an existing release branch (14 when it holds unmerged work), then the worktree and the commit.
async function localCut(o, version, root, target, deps, since) {
  const check = deps.cut(['check', '--root', root, '--version', version, '--launcher', o.launcher, '--launcher-path', o.launcherPath, ...since]);
  if (check !== 0) return check;
  const branch = `chore/release-${version}`;
  const has = (ref) => deps.git(['rev-parse', '-q', '--verify', ref], root).status === 0;
  const base = has(`refs/remotes/origin/${target}`) ? `origin/${target}` : has(`refs/heads/${target}`) ? target : 'HEAD';
  if (has(`refs/heads/${branch}`)) {
    const subject = first(deps.git(['log', '-1', '--format=%s', `refs/heads/${branch}`], root));
    if (subject.startsWith(`chore(release): ${version}`) || deps.git(['merge-base', '--is-ancestor', branch, base], root).status === 0) {
      deps.git(['branch', '-D', branch], root);
    } else {
      deps.err(`REFUSED: branch ${branch} already exists with unmerged commits (${subject}).`);
      return EXIT.BRANCH;
    }
  }
  deps.arm?.();
  let wt = '';
  // `killed` is the signal that killed a git child. node runs its own handler for the same group signal from the
  // event loop, which on a loaded runner can still be pending after the tick, so the child's death decides too.
  const stop = async (killed = '') => {
    await deps.tick();
    const sig = deps.interrupted() || killed;
    if (!sig) return 0;
    deps.err(`REFUSED: interrupted (${sig}) — the temporary worktree was removed.`);
    return SIGNALS[sig];
  };
  try {
    wt = deps.mkdtemp();
    gitStep(deps, ['worktree', 'add', '-q', '-b', branch, wt, base], root);
    let code = await stop();
    if (code) return code;
    code = deps.cut(['roll', '--file', path.join(wt, 'CHANGELOG.md'), '--version', version]);
    if (code !== 0) return code;
    deps.writeFile(path.join(wt, 'docs/ai/AAI_VERSION.md'), VERSION_DOC(version));
    gitStep(deps, ['add', '--', 'CHANGELOG.md', 'docs/ai/AAI_VERSION.md'], wt);
    // The AAI attribution of the project (spec-aai-attribution-footer D6).
    const attr = resolveAttribution({ root, env: deps.env });
    attr.notes.forEach((n) => deps.err(`NOTE ${n}`));
    gitStep(deps, ['commit', '-q', '-m', `chore(release): ${version}`, '-m', 'no-notes: release cut rolls up previously recorded entries', ...attr.commitArgs], wt);
    code = await stop();
    if (code) return code;
    const sha = gitStep(deps, ['rev-parse', 'HEAD'], wt);
    const short = gitStep(deps, ['rev-parse', '--short', sha], root);
    wt = removeWorktree(deps, root, wt);
    cutReport({ version, branch, sha, short, launcher: o.launcher }).forEach(deps.out);
    return 0;
  } catch (e) {
    if (!(e instanceof Refusal)) throw e;
    // A process-group signal kills the git child too; the interrupt, not the git failure, is what happened (DB-14).
    const code = await stop(e.signal);
    if (code) return code;
    deps.err(e.message);
    return EXIT.REFUSED;
  } finally {
    removeWorktree(deps, root, wt);
    deps.disarm?.();
  }
}

function removeWorktree(deps, root, wt) {
  if (wt && deps.git(['worktree', 'remove', '--force', wt], root).status !== 0) deps.rm(wt);
  return '';
}

export async function run(argv, deps) {
  const o = parseArgs(argv, deps.env);
  if (o.error) { o.error.forEach(deps.err); return o.code; }
  if (o.help) { usage(o.launcher).forEach(deps.out); return 0; }
  const top = deps.git(['rev-parse', '--show-toplevel'], deps.cwd());
  if (top.status !== 0 || !first(top)) { deps.err(`REFUSED: not a git repository (cwd=${deps.cwd()}).`); return EXIT.NOT_REPO; }
  const root = first(top);
  if (!deps.exists(path.join(root, 'CHANGELOG.md'))) { deps.err(`REFUSED: no CHANGELOG.md at repo root: ${path.join(root, 'CHANGELOG.md')}`); return EXIT.NO_CHANGELOG; }
  const version = resolveVersion({ version: o.version, env: deps.env, now: deps.now() });
  const bad = deps.git(['check-ref-format', `refs/tags/${version}`], root).status !== 0
    || deps.git(['check-ref-format', '--branch', `chore/release-${version}`], root).status !== 0;
  if (bad) { deps.err(`REFUSED: invalid version '${version}' — not a valid git tag or branch name.`); return EXIT.USAGE; }
  const since = o.since ? ['--since', o.since] : [];
  if (o.confirm && !o.noRemote) return deps.finish([path.join(HERE, FINISH_SCRIPT), '--root', root, '--version', version, '--confirm', ...since]);
  const target = targetBranch(root, deps);
  if (!o.confirm) {
    const args = ['plan', '--root', root, '--version', version, '--target-branch', target, '--launcher', o.launcher];
    if (o.noRemote) args.push('--no-remote');
    else {
      const platform = deps.adapter(root);
      const block = platformBlock({ root, noRemote: false, launcher: o.launcher, deps, platform });
      if (block) args.push('--gh-block', block);
      else if (platform.resolved.platform === 'azure') args.push('--platform', 'azure');
    }
    const code = deps.cut([...args, ...since]);
    // The opt-in promotion plan (docs/ai/release-config.yaml) follows the remote plan; with promotion off it adds nothing.
    if (code === 0 && !o.noRemote && deps.promotionPreview) for (const l of deps.promotionPreview({ root, base: target, version })) deps.out(l);
    return code;
  }
  return localCut(o, version, root, target, deps, since);
}

function realDeps() {
  const spawn = (cmd, args, cwd) => {
    const r = spawnSync(cmd, args, { cwd, encoding: 'utf8', maxBuffer: 64 << 20 });
    return { status: r.status ?? 1, signal: r.signal ?? '', stdout: r.stdout ?? '', stderr: r.error ? String(r.error.message) : (r.stderr ?? '') };
  };
  const interrupted = { name: '' };
  const handlers = Object.keys(SIGNALS).map((sig) => [sig, () => { interrupted.name = sig; }]);
  return {
    git: (args, cwd) => spawn('git', args, cwd),
    // In process: killing the launcher stops the release, as the old exec did.
    finish: async (args) => (await import(pathToFileURL(args[0]).href)).runCli(args.slice(1)),
    cut: (args) => cutMain(args),
    promotionPreview: (args) => previewPromotion(args),
    adapter: (root) => {
      const resolved = resolvePlatform({ repoRoot: root });
      return { resolved, adapter: resolved.platform ? createAdapter(resolved.platform, { cwd: root }) : null };
    },
    exists: (p) => fs.existsSync(p),
    writeFile: (p, d) => { fs.mkdirSync(path.dirname(p), { recursive: true }); fs.writeFileSync(p, d); },
    mkdtemp: () => fs.mkdtempSync(path.join(os.tmpdir(), 'aai-release-wt-')),
    rm: (p) => fs.rmSync(p, { recursive: true, force: true }),
    env: process.env, now: () => new Date(), cwd: () => process.cwd(),
    out: (l) => process.stdout.write(`${l}\n`),
    err: (l) => process.stderr.write(`${l}\n`),
    tick: () => new Promise((r) => setImmediate(r)),
    arm: () => { for (const [sig, fn] of handlers) process.on(sig, fn); },
    disarm: () => { for (const [sig, fn] of handlers) process.off(sig, fn); },
    interrupted: () => interrupted.name,
  };
}

const realOrResolve = (p) => { try { return fs.realpathSync(p); } catch { return path.resolve(p); } };
if (process.argv[1] && realOrResolve(process.argv[1]) === realOrResolve(fileURLToPath(import.meta.url))) {
  // A reader that closes early (`| head -1`) ends the command quietly with the SIGPIPE status, not a stack trace.
  process.stdout.on('error', (e) => { if (e.code === 'EPIPE') process.exit(141); throw e; });
  process.exitCode = await run(process.argv.slice(2), realDeps());
}

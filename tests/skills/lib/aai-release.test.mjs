// aai-release.test.mjs - node:test cases for .aai/scripts/aai-release.mjs and the release groups of the GitHub and Azure DevOps adapters
// (docs/specs/SPEC-0282-spec-release-publish-on-node.md, TEST-3520 to TEST-3526 and TEST-3536; one case per drift DB-01..DB-18,
// DB-10 and DB-19 live in tests/skills/release-cut.Tests.ps1).
// Every case works in a fresh temp directory: recording fakes for the unit cases, scratch git repositories and the real
// release-cut.mjs / release-finish.mjs for the integration cases, a stub gh (and az) first on PATH that logs its argv.
// Hosting calls are stubbed. All pushes and tags stay in temporary local remotes, and no case reads or writes
// the repository's own CHANGELOG.md.
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';
// The modules may not exist yet (RED on the baseline): every case must fail on its own assertion.
const M = await import('../../../.aai/scripts/aai-release.mjs').catch(() => ({}));
const A = await import('../../../.aai/scripts/lib/platform-adapter.mjs').catch(() => ({}));
// Here, not at its first use: after an await between two tests node runs the after() hooks of the file before the later
// tests, and what those make is never removed.
const R = await import('./release-reference.mjs');

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '../../..');
const MODULE = path.join(ROOT, '.aai/scripts/aai-release.mjs');
const FINISH = path.join(ROOT, '.aai/scripts/release-finish.mjs');
const SH = path.join(ROOT, '.aai/scripts/aai-release.sh');
const TMP = [];
after(() => { for (const d of TMP) fs.rmSync(d, { recursive: true, force: true }); });

const MISSING_NODE = 'REFUSED: missing-node — Node.js 22 or later is required for /aai-release (https://nodejs.org/); nothing was changed.';
const GOOD = ['# Changelog', '', '## [unreleased]', '', '## [unreleased] — feat: thing', '', 'Body.', ''].join('\n');
const HOST_FREE = (extra = {}) => ({ ...process.env, AAI_ROLE: '', AAI_GIT_WRITE: '', AAI_RELEASE_DATE: '', AAI_RELEASE_NO_REMOTE: '', ...extra });

const scratch = (label) => {
  const d = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), `aai-rel-${label}-`)));
  TMP.push(d);
  return d;
};
const git = (cwd, ...args) => {
  const r = spawnSync('git', args, { cwd, encoding: 'utf8' });
  if (r.status !== 0) throw new Error(`git ${args.join(' ')} failed: ${r.stderr}`);
  return r.stdout;
};
const initRepo = (dir, { identity = true } = {}) => {
  fs.mkdirSync(dir, { recursive: true });
  git(dir, 'init', '-q', '-b', 'main');
  if (identity) { git(dir, 'config', 'user.email', 'fixture@example.invalid'); git(dir, 'config', 'user.name', 'fixture'); }
  git(dir, 'config', 'commit.gpgsign', 'false');
  git(dir, 'config', 'core.autocrlf', 'false');
};
const commitAll = (dir, msg) => { git(dir, 'add', '-A'); git(dir, 'commit', '-q', '-m', msg); };
// fixture: a committed repository on main holding a rollable CHANGELOG.md; origin optional.
function fixture({ origin = '', record = '' } = {}) {
  const dir = path.join(scratch('fx'), 'repo dir');
  initRepo(dir);
  fs.writeFileSync(path.join(dir, 'CHANGELOG.md'), GOOD);
  if (record) { fs.mkdirSync(path.join(dir, 'docs/ai'), { recursive: true }); fs.writeFileSync(path.join(dir, 'docs/ai/pr-config.yaml'), `platform: ${record}\n`); }
  commitAll(dir, 'chore: base');
  if (origin) git(dir, 'remote', 'add', 'origin', origin);
  return dir;
}
// snapshot: working tree bytes, index, every ref and the file list (outside .git), as one comparable string.
function snapshot(dir) {
  const files = [];
  const walk = (d) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true })) {
      if (e.name === '.git') continue;
      const p = path.join(d, e.name);
      if (e.isDirectory()) walk(p); else files.push(`${path.relative(dir, p)}:${fs.readFileSync(p).toString('base64')}`);
    }
  };
  walk(dir);
  return [files.sort().join('\n'), git(dir, 'status', '--porcelain'), git(dir, 'ls-files', '-s'), git(dir, 'show-ref'), git(dir, 'worktree', 'list')].join('\n--\n');
}
// stubBin: gh and az stubs that log their argv, answer `auth status` with GH_STUB_AUTH_RC (default 0) and fail anything else.
function stubBin() {
  const bin = path.join(scratch('bin'), 'bin');
  fs.mkdirSync(bin, { recursive: true });
  for (const tool of ['gh', 'az']) {
    fs.writeFileSync(path.join(bin, tool), `#!/bin/sh\nprintf '%s\\n' "$*" >> "\${0%/*}/${tool}.log"\n[ "$1 $2" = "auth status" ] && exit "\${GH_STUB_AUTH_RC:-0}"\nexit 1\n`, { mode: 0o755 });
  }
  const log = (tool) => (fs.existsSync(path.join(bin, `${tool}.log`)) ? fs.readFileSync(path.join(bin, `${tool}.log`), 'utf8') : '');
  return { bin, log };
}
const cli = (args, { cwd, env = {}, bin = '' } = {}) => spawnSync(process.execPath, [MODULE, ...args], {
  cwd, encoding: 'utf8', env: HOST_FREE({ ...(bin ? { PATH: `${bin}${path.delimiter}${process.env.PATH}` } : {}), ...env }),
});
const lines = (s) => s.split('\n').filter((l) => l !== '');

// mk: run() deps with recording fakes for the unit cases.
const GIT_WRITE = /^(worktree|branch|add|commit|update-ref|tag|push|checkout|reset|config)$/;
function mk({ gitFn, adapter, env = {}, version = 'v9' } = {}) {
  const log = { git: [], finish: [], cut: [], out: [], err: [], adapter: [], rm: [], write: [] };
  const defaults = (args) => {
    const k = args.join(' ');
    if (k === 'rev-parse --show-toplevel') return { status: 0, stdout: '/repo\n', stderr: '' };
    if (args[0] === 'check-ref-format') return { status: 0, stdout: '', stderr: '' };
    if (k === 'symbolic-ref refs/remotes/origin/HEAD') return { status: 0, stdout: 'refs/remotes/origin/main\n', stderr: '' };
    return { status: 1, stdout: '', stderr: '' };
  };
  const deps = {
    git: (args, cwd) => { log.git.push(args); return gitFn ? gitFn(args, cwd, defaults) : defaults(args); },
    finish: (args) => { log.finish.push(args); return 0; },
    cut: (args) => { log.cut.push(args); return 0; },
    adapter: (root) => { log.adapter.push(root); return adapter ?? { resolved: { platform: 'github', recorded: null, detected: 'unknown', mismatch: false, legacy: true }, adapter: { authStatus: () => 'ok' } }; },
    exists: () => true,
    writeFile: (p, d) => log.write.push([p, d]),
    mkdtemp: () => '/fake/tmp/wt',
    rm: (p) => log.rm.push(p),
    env, now: () => new Date('2026-07-20T10:00:00Z'), cwd: () => '/work',
    out: (l) => log.out.push(l), err: (l) => log.err.push(l),
    tick: async () => {}, interrupted: () => '',
  };
  return { deps, log, version };
}
const run = async (argv, deps) => {
  assert.equal(typeof M.run, 'function', 'aai-release.mjs must export run');
  return M.run(argv, deps);
};
const writes = (log) => log.git.filter((a) => GIT_WRITE.test(a[0]));

// ---- TEST-3520: the seam -------------------------------------------------------------------------------
test('TEST-3520 importing the module in a child node with a temp cwd writes nothing and exposes the six exports', () => {
  const cwd = scratch('imp');
  const r = spawnSync(process.execPath, ['--input-type=module', '-e', `
    const m = await import(${JSON.stringify(pathToFileURL(MODULE).href)});
    process.stdout.write(Object.keys(m).sort().join(','));
  `], { cwd, encoding: 'utf8' });
  assert.equal(r.status, 0, r.stderr);
  assert.deepEqual(r.stdout.split(',').sort(), ['cutReport', 'parseArgs', 'platformBlock', 'resolveVersion', 'run', 'usage']);
  assert.deepEqual(fs.readdirSync(cwd), [], 'import wrote into the cwd');
  assert.equal(r.stderr, '');
});

test('TEST-3520 a remote confirm hands off to finish once with the FINISH_SCRIPT path and the three flags after the 10 and 11 checks', async () => {
  const { deps, log } = mk();
  const rc = await run(['--launcher', 'sh', '--launcher-path', '/p/aai-release.sh', '--version', 'v9', '--confirm'], deps);
  assert.equal(rc, 0, log.err.join('\n'));
  assert.equal(log.finish.length, 1, 'finish runs exactly once');
  const f = log.finish[0];
  assert.equal(path.basename(f[0]), 'release-finish.mjs');
  assert.equal(path.dirname(f[0]), path.dirname(MODULE), 'the finish script lives next to the module');
  assert.deepEqual(f.slice(1), ['--root', '/repo', '--version', 'v9', '--confirm']);
  assert.equal(log.git[0].join(' '), 'rev-parse --show-toplevel', 'the repository check comes first');
  assert.deepEqual([log.cut.length, log.adapter.length, writes(log).length], [0, 0, 0], 'no cut, adapter or git write call');
});

test('TEST-3520 a bare run calls cut with plan, root, version, target branch and launcher', async () => {
  const { deps, log } = mk();
  const rc = await run(['--launcher', 'ps1', '--launcher-path', '/p/aai-release.ps1', '--version', 'v9'], deps);
  assert.equal(rc, 0, log.err.join('\n'));
  assert.deepEqual(log.cut, [['plan', '--root', '/repo', '--version', 'v9', '--target-branch', 'main', '--launcher', 'ps1']]);
  assert.equal(log.finish.length, 0);
  assert.equal(writes(log).length, 0);
});

test('TEST-3520 --dry-run wins over --confirm and --yes is --confirm', async () => {
  const dry = mk();
  await run(['--launcher', 'sh', '--dry-run', '--confirm', '--version', 'v9'], dry.deps);
  assert.equal(dry.log.finish.length, 0);
  assert.equal(dry.log.cut[0][0], 'plan');
  const yes = mk();
  await run(['--launcher', 'sh', '--yes', '--version', 'v9'], yes.deps);
  assert.equal(yes.log.finish.length, 1);
});

test('TEST-3520 resolveVersion prefers the explicit version, then AAI_RELEASE_DATE with dots, then the UTC date of now', () => {
  assert.equal(typeof M.resolveVersion, 'function');
  const now = new Date('2026-07-20T23:30:00Z');
  assert.equal(M.resolveVersion({ version: 'v1.2.3', env: { AAI_RELEASE_DATE: '2026-01-02' }, now }), 'v1.2.3');
  assert.equal(M.resolveVersion({ version: '', env: { AAI_RELEASE_DATE: '2026-01-02' }, now }), 'v2026.01.02');
  assert.equal(M.resolveVersion({ version: '', env: {}, now }), 'v2026.07.20');
});

test('TEST-3520 parseArgs reads the launcher pair first, then the user flags, and AAI_RELEASE_NO_REMOTE=1', () => {
  assert.equal(typeof M.parseArgs, 'function');
  const o = M.parseArgs(['--launcher', 'ps1', '--launcher-path', '/p/x.ps1', '--version', 'v9', '--dry-run', '--no-remote'], {});
  assert.deepEqual({ ...o }, { launcher: 'ps1', launcherPath: '/p/x.ps1', version: 'v9', dryRun: true, confirm: false, noRemote: true, help: false });
  assert.equal(M.parseArgs(['--launcher', 'sh'], { AAI_RELEASE_NO_REMOTE: '1' }).noRemote, true);
  assert.equal(M.parseArgs(['--launcher', 'sh'], { AAI_RELEASE_NO_REMOTE: '0' }).noRemote, false);
});

// ---- TEST-3521: argument drifts ------------------------------------------------------------------------
test('TEST-3521 DB-01 an unknown argument gives two stderr lines, nothing on stdout and exit 1 with no git write', async () => {
  const { deps, log } = mk();
  const rc = await run(['--launcher', 'sh', '--bogus'], deps);
  assert.equal(rc, 1);
  assert.deepEqual(log.err, ['Unknown argument: --bogus', 'Run with --help for usage.']);
  assert.deepEqual(log.out, []);
  assert.deepEqual([writes(log).length, log.cut.length, log.finish.length], [0, 0, 0]);
});

test('TEST-3521 DB-02 -h and --help print the usage in the launcher spelling to stdout and exit 0 without running anything', async () => {
  for (const [launcher, flag, first, yes, nr] of [
    ['sh', '-h', 'usage: aai-release.sh [--version <v>] [--dry-run] [--confirm] [--no-remote]', '--yes', '--no-remote'],
    ['sh', '--help', 'usage: aai-release.sh [--version <v>] [--dry-run] [--confirm] [--no-remote]', '--yes', '--no-remote'],
    ['ps1', '-h', 'usage: aai-release.ps1 [-Version <v>] [-DryRun] [-Confirm] [-NoRemote]', '-Yes', '-NoRemote'],
  ]) {
    const { deps, log } = mk();
    const rc = await run(['--launcher', launcher, flag], deps);
    assert.equal(rc, 0, `${launcher} ${flag}`);
    assert.deepEqual(log.err, []);
    assert.equal(log.out[0], first);
    const text = log.out.join('\n');
    for (const t of [yes, nr, 'AAI_RELEASE_DATE', 'AAI_RELEASE_NO_REMOTE=1']) assert.ok(text.includes(t), `${launcher} usage names ${t}`);
    assert.equal(log.out.at(-1), 'Exit codes: see .aai/SKILL_RELEASE.prompt.md');
    assert.deepEqual([log.git.length, log.cut.length, log.finish.length], [0, 0, 0], 'nothing else runs');
  }
});

test('TEST-3521 DB-03 --version=<v> is accepted and equals --version <v>', async () => {
  const dir = fixture();
  const a = cli(['--launcher', 'sh', '--dry-run', '--no-remote', '--version=v9'], { cwd: dir });
  const b = cli(['--launcher', 'sh', '--dry-run', '--no-remote', '--version', 'v9'], { cwd: dir });
  assert.equal(a.status, 0, a.stderr);
  assert.equal(a.stderr, '');
  assert.ok(a.stdout.includes('- Resolved version: v9'), a.stdout);
  assert.equal(a.stdout, b.stdout);
});

test('TEST-3521 DB-04 --version without a value, or followed by a flag, refuses with exit 1 and runs nothing', async () => {
  for (const argv of [['--version'], ['--version', '--no-remote'], ['--version=']]) {
    const { deps, log } = mk();
    const rc = await run(['--launcher', 'sh', ...argv], deps);
    assert.equal(rc, 1, argv.join(' '));
    assert.deepEqual(log.err, ['REFUSED: --version needs a value.'], argv.join(' '));
    assert.deepEqual(log.out, []);
    assert.deepEqual([log.git.length, log.cut.length, log.finish.length], [0, 0, 0]);
  }
});

test('TEST-3521 DB-05 a version that is not a valid tag and branch name is refused in every mode before any git write', () => {
  for (const bad of ['v 1', 'v1..2']) {
    for (const mode of [[], ['--dry-run'], ['--confirm', '--no-remote'], ['--confirm']]) {
      const dir = fixture();
      const before = snapshot(dir);
      const r = cli(['--launcher', 'sh', ...mode, '--version', bad], { cwd: dir });
      assert.equal(r.status, 1, `${bad} ${mode.join(' ')}: ${r.stdout}${r.stderr}`);
      assert.equal(r.stderr, `REFUSED: invalid version '${bad}' — not a valid git tag or branch name.\n`);
      assert.equal(r.stdout, '');
      assert.equal(snapshot(dir), before, 'no git write');
    }
  }
});

// ---- TEST-3522: the local cut --------------------------------------------------------------------------
const VERSION_DOC = [
  '# AAI Version', '', '- Version: v9', '', 'Notes:',
  '- Written by the release engines (aai-release.sh / aai-release.ps1) at each cut;',
  '  consumed by `.aai/scripts/aai-sync.*` to stamp `Template version:` into the',
  "  target project's `.aai/system/AAI_PIN.md`. Do not edit by hand.", '',
].join('\n');

test('TEST-3522 DB-06 a release branch with unmerged commits refuses with exit 14 and the unchanged line', () => {
  const dir = fixture();
  git(dir, 'checkout', '-q', '-b', 'chore/release-v9');
  fs.writeFileSync(path.join(dir, 'other.txt'), 'other work\n');
  commitAll(dir, 'feat: other work');
  git(dir, 'checkout', '-q', 'main');
  const before = snapshot(dir);
  const r = cli(['--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'], { cwd: dir });
  assert.equal(r.status, 14, `${r.stdout}${r.stderr}`);
  assert.equal(r.stderr, 'REFUSED: branch chore/release-v9 already exists with unmerged commits (feat: other work).\n');
  assert.equal(r.stdout, '');
  assert.equal(snapshot(dir), before, 'the branch and the tree are untouched and no worktree is left');
});

test('TEST-3522 DB-07 a failing git step of the cut refuses with git-command, exit 20, and leaves no worktree', () => {
  const dir = path.join(scratch('noid'), 'repo');
  initRepo(dir, { identity: false });
  git(dir, '-c', 'user.email=f@example.invalid', '-c', 'user.name=f', 'config', 'commit.gpgsign', 'false');
  fs.writeFileSync(path.join(dir, 'CHANGELOG.md'), GOOD);
  git(dir, '-c', 'user.email=f@example.invalid', '-c', 'user.name=f', 'add', '-A');
  git(dir, '-c', 'user.email=f@example.invalid', '-c', 'user.name=f', 'commit', '-q', '-m', 'chore: base');
  git(dir, 'config', 'user.useConfigOnly', 'true');
  const home = scratch('home');
  const r = cli(['--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'], {
    cwd: dir, env: { HOME: home, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_NOSYSTEM: '1', EMAIL: '', GIT_AUTHOR_NAME: '', GIT_AUTHOR_EMAIL: '', GIT_COMMITTER_NAME: '', GIT_COMMITTER_EMAIL: '' },
  });
  assert.equal(r.status, 20, `${r.stdout}${r.stderr}`);
  const err = lines(r.stderr);
  assert.equal(err.length, 1, r.stderr);
  assert.match(err[0], /^REFUSED: git-command — git commit -q -m chore\(release\): v9 -m no-notes: release [^:]*: .+/);
  assert.equal(r.stdout, '');
  assert.equal(git(dir, 'worktree', 'list').trim().split('\n').length, 1, 'only the main worktree is left');
});

test('TEST-3522 DB-08 the cut report header carries the em dash', () => {
  const dir = fixture();
  const r = cli(['--launcher', 'ps1', '--confirm', '--no-remote', '--version', 'v9'], { cwd: dir });
  assert.equal(r.status, 0, `${r.stdout}${r.stderr}`);
  assert.equal(lines(r.stdout)[0], '## aai-release — cut complete');
});

test('TEST-3522 DB-09 the cut report names the release SHA on the Remote line, in the launcher flag spelling', () => {
  for (const [launcher, nr] of [['sh', '--no-remote'], ['ps1', '-NoRemote']]) {
    const dir = fixture();
    const r = cli(['--launcher', launcher, '--confirm', '--no-remote', '--version', 'v9'], { cwd: dir });
    assert.equal(r.status, 0, `${r.stdout}${r.stderr}`);
    const sha = git(dir, 'rev-parse', 'chore/release-v9').trim();
    const short = git(dir, 'rev-parse', '--short', sha).trim();
    assert.deepEqual(lines(r.stdout), [
      '## aai-release — cut complete', '- Version: v9', `- Commit:  ${short}`, `- Release branch: chore/release-v9 (${sha})`,
      `- Remote:  SKIPPED (${nr}/AAI_RELEASE_NO_REMOTE=1) — release branch chore/release-v9 created locally at ${sha}`,
    ]);
    assert.equal(r.stderr, '');
  }
});

test('TEST-3522 DB-11 AAI_VERSION.md has LF line ends and a final newline, byte for byte', () => {
  const dir = fixture();
  const r = cli(['--launcher', 'ps1', '--confirm', '--no-remote', '--version', 'v9'], { cwd: dir });
  assert.equal(r.status, 0, `${r.stdout}${r.stderr}`);
  const bytes = spawnSync('git', ['show', 'chore/release-v9:docs/ai/AAI_VERSION.md'], { cwd: dir }).stdout;
  assert.equal(Buffer.compare(bytes, Buffer.from(VERSION_DOC, 'utf8')), 0, bytes.toString('utf8'));
  assert.equal(git(dir, 'log', '-1', '--format=%s', 'chore/release-v9').trim(), 'chore(release): v9');
  assert.equal(git(dir, 'worktree', 'list').trim().split('\n').length, 1, 'the temporary worktree is removed');
});

test('TEST-3522 DB-14 SIGTERM during the local cut removes the worktree, prints the interrupted line and exits 143', async () => {
  const dir = fixture();
  const bin = path.join(scratch('slow'), 'bin');
  fs.mkdirSync(bin, { recursive: true });
  const marker = path.join(bin, 'marker');
  const real = spawnSync('sh', ['-c', 'command -v git'], { encoding: 'utf8' }).stdout.trim();
  fs.writeFileSync(path.join(bin, 'git'), `#!/bin/sh\ncase " $* " in *" commit "*) : > "${marker}"; sleep 2;; esac\nexec "${real}" "$@"\n`, { mode: 0o755 });
  const child = spawn(process.execPath, [MODULE, '--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'], {
    cwd: dir, env: HOST_FREE({ PATH: `${bin}${path.delimiter}${process.env.PATH}` }),
  });
  let stdout = ''; let stderr = '';
  child.stdout.on('data', (d) => { stdout += d; });
  child.stderr.on('data', (d) => { stderr += d; });
  const closed = new Promise((resolve) => child.on('close', (code, signal) => resolve({ code, signal })));
  const t0 = Date.now();
  while (!fs.existsSync(marker)) {
    if (Date.now() - t0 > 20000) { child.kill('SIGKILL'); assert.fail('the cut never reached the commit step'); }
    await new Promise((r) => setTimeout(r, 20));
  }
  child.kill('SIGTERM');
  const { code, signal } = await closed;
  assert.equal(signal, null, 'the module handles SIGTERM itself');
  assert.equal(code, 143, `${stdout}${stderr}`);
  assert.equal(stderr, 'REFUSED: interrupted (SIGTERM) — the temporary worktree was removed.\n');
  assert.equal(git(dir, 'worktree', 'list').trim().split('\n').length, 1, 'git worktree list shows only the main tree');
});

// ---- TEST-3523: launcher-neutral drifts ----------------------------------------------------------------
test('TEST-3523 DB-12 a missing node gives the one D-LAUNCH line for every mode, exit 20, no Resume line', () => {
  const bin = path.join(scratch('nonode'), 'bin');
  fs.mkdirSync(bin, { recursive: true });
  const dir = fixture();
  for (const mode of [[], ['--dry-run'], ['--confirm', '--no-remote'], ['--confirm'], ['--version', 'v9', '--confirm']]) {
    const r = spawnSync('/bin/sh', [SH, ...mode], { cwd: dir, encoding: 'utf8', env: { PATH: bin } });
    assert.equal(r.status, 20, mode.join(' '));
    assert.equal(r.stderr, `${MISSING_NODE}\n`, mode.join(' '));
    assert.equal(r.stdout, '');
  }
});

test('TEST-3523 DB-13 the cwd of the not-a-repository refusal is the process cwd, not the logical pwd', () => {
  const dir = scratch('norepo');
  const r = spawnSync('/bin/sh', ['-c', `cd "${dir}" && PWD="/logical/elsewhere" exec "${process.execPath}" "${MODULE}" --launcher sh`], { encoding: 'utf8', env: HOST_FREE() });
  assert.equal(r.status, 10, `${r.stdout}${r.stderr}`);
  assert.equal(r.stderr, `REFUSED: not a git repository (cwd=${dir}).\n`);
  assert.equal(r.stdout, '');
});

test('TEST-3523 a repository without CHANGELOG.md refuses with exit 11 and the root path', () => {
  const dir = path.join(scratch('nocl'), 'repo');
  initRepo(dir);
  const r = cli(['--launcher', 'sh', '--dry-run'], { cwd: dir });
  assert.equal(r.status, 11);
  assert.equal(r.stderr, `REFUSED: no CHANGELOG.md at repo root: ${path.join(dir, 'CHANGELOG.md')}\n`);
});

// ---- TEST-3524: the platform block of the plan ---------------------------------------------------------
const BLOCK = '- would block (publish path): ';
test('TEST-3524 DB-15 a plan on an unsupported platform blocks by name and calls neither gh nor az', () => {
  const { bin, log } = stubBin();
  const bare = path.join(scratch('bare'), 'origin.git');
  git(scratch('x'), 'init', '-q', '--bare', '-b', 'main', bare);
  const cases = [
    [fixture({ origin: bare, record: 'none' }), 'ps1', 'none', '-NoRemote'],
    [fixture({ origin: bare, record: 'unknown' }), 'sh', 'unknown', '--no-remote'],
  ];
  for (const [dir, launcher, platform, nr] of cases) {
    const r = cli(['--launcher', launcher, '--dry-run', '--version', 'v9'], { cwd: dir, bin });
    assert.equal(r.status, 0, `${r.stdout}${r.stderr}`);
    assert.ok(lines(r.stdout).includes(`${BLOCK}the remote release finish runs on GitHub and Azure DevOps (platform ${platform}); cut locally with ${nr}`), r.stdout);
    const skipped = cli(['--launcher', launcher, '--dry-run', '--no-remote', '--version', 'v9'], { cwd: dir, bin });
    assert.equal(skipped.stdout.includes('would block (publish path)'), false, 'the skip flag leaves no block');
  }
  assert.equal(log('gh'), '', 'no gh call');
  assert.equal(log('az'), '', 'no az call');
});

test('TEST-3524 DB-16 a platform record that disagrees with the remote is named in the plan and the origin is never fetched', () => {
  const { bin, log } = stubBin();
  const dir = fixture({ origin: 'https://github.com/example-owner/example-repo.git', record: 'azure' });
  const r = cli(['--launcher', 'sh', '--dry-run', '--version', 'v9'], { cwd: dir, bin });
  assert.equal(r.status, 0, `${r.stdout}${r.stderr}`);
  assert.ok(lines(r.stdout).includes(`${BLOCK}platform record does not match the remote (recorded=azure, detected=github); re-record: node .aai/scripts/platform.mjs record --force`), r.stdout);
  assert.equal(log('gh') + log('az'), '', 'no host call');
});

test('TEST-3524 the two GitHub reasons stay: gh absent and gh unauthenticated', () => {
  const bare = path.join(scratch('bare2'), 'origin.git');
  git(scratch('y'), 'init', '-q', '--bare', '-b', 'main', bare);
  const dir = fixture({ origin: bare });
  const real = spawnSync('sh', ['-c', 'command -v git'], { encoding: 'utf8' }).stdout.trim();
  const only = path.join(scratch('gitonly'), 'bin');
  fs.mkdirSync(only, { recursive: true });
  fs.symlinkSync(real, path.join(only, 'git'));
  const absent = spawnSync(process.execPath, [MODULE, '--launcher', 'sh', '--dry-run', '--version', 'v9'], { cwd: dir, encoding: 'utf8', env: HOST_FREE({ PATH: only }) });
  assert.equal(absent.status, 0, `${absent.stdout}${absent.stderr}`);
  assert.ok(lines(absent.stdout).includes(`${BLOCK}gh CLI not found on PATH`), absent.stdout);
  const { bin } = stubBin();
  const denied = cli(['--launcher', 'sh', '--dry-run', '--version', 'v9'], { cwd: dir, bin, env: { GH_STUB_AUTH_RC: '1' } });
  assert.equal(denied.status, 0, `${denied.stdout}${denied.stderr}`);
  assert.ok(lines(denied.stdout).includes(`${BLOCK}gh CLI not authenticated (gh auth status failed)`), denied.stdout);
  const fine = cli(['--launcher', 'sh', '--dry-run', '--version', 'v9'], { cwd: dir, bin });
  assert.equal(fine.stdout.includes('would block (publish path)'), false);
});

test('TEST-3524 platformBlock is empty with the remote skipped and names the reason otherwise', () => {
  assert.equal(typeof M.platformBlock, 'function');
  const mkDeps = (resolved, auth) => ({ adapter: () => ({ resolved, adapter: { authStatus: () => auth } }) });
  const gh = { platform: 'github', recorded: null, detected: 'github', mismatch: false, legacy: false };
  assert.equal(M.platformBlock({ root: '/r', noRemote: true, launcher: 'sh', deps: mkDeps(gh, 'cli_missing') }), '');
  assert.equal(M.platformBlock({ root: '/r', noRemote: false, launcher: 'sh', deps: mkDeps(gh, 'ok') }), '');
  assert.equal(M.platformBlock({ root: '/r', noRemote: false, launcher: 'sh', deps: mkDeps(gh, 'cli_missing') }), 'gh CLI not found on PATH');
  assert.equal(M.platformBlock({ root: '/r', noRemote: false, launcher: 'sh', deps: mkDeps(gh, 'unauthenticated') }), 'gh CLI not authenticated (gh auth status failed)');
});

// ---- TEST-3525: the release group of the GitHub adapter ------------------------------------------------
const OPTS = { cwd: '/w', encoding: 'utf8', timeout: 60000, maxBuffer: 8 * 1024 * 1024, env: process.env };
function recorder() {
  const calls = [];
  const runner = (cmd, args, opts) => { calls.push([cmd, args, opts]); return { status: 0, stdout: '{}', stderr: '' }; };
  return { calls, runner };
}
test('TEST-3525 every release method of the github adapter spawns gh with exactly its D-HOST argv and options', () => {
  assert.equal(typeof A.createAdapter, 'function');
  assert.deepEqual({ ...A.RELEASE_GH_OPTIONS }, { encoding: 'utf8', timeout: 60000, maxBuffer: 8 * 1024 * 1024 });
  const { calls, runner } = recorder();
  const rel = A.createAdapter('github', { cwd: '/w', runner }).release;
  assert.ok(rel, 'the github adapter has a release group');
  const table = [
    [() => rel.authStatus(), ['auth', 'status']],
    [() => rel.repoView(), ['repo', 'view', '--json', 'nameWithOwner']],
    [() => rel.prList({ repo: 'o/r', head: 'b', state: 'all', json: 'number,state' }), ['pr', 'list', '--repo', 'o/r', '--head', 'b', '--state', 'all', '--json', 'number,state']],
    [() => rel.prList({ repo: 'o/r', base: 'b', state: 'open', json: 'number' }), ['pr', 'list', '--repo', 'o/r', '--base', 'b', '--state', 'open', '--json', 'number']],
    [() => rel.prView({ n: 7, repo: 'o/r', json: 'state' }), ['pr', 'view', '7', '--repo', 'o/r', '--json', 'state']],
    [() => rel.prView({ n: '7', json: 'body,files' }), ['pr', 'view', '7', '--json', 'body,files']],
    [() => rel.prCreate({ repo: 'o/r', base: 'main', head: 'h', title: 'T', bodyFile: '/f' }), ['pr', 'create', '--repo', 'o/r', '--base', 'main', '--head', 'h', '--title', 'T', '--body-file', '/f']],
    [() => rel.prEdit({ repo: 'o/r', n: 7, bodyFile: '/f' }), ['pr', 'edit', '7', '--repo', 'o/r', '--body-file', '/f']],
    [() => rel.prMerge({ repo: 'o/r', n: 7, head: 'abc' }), ['pr', 'merge', '7', '--repo', 'o/r', '--squash', '--match-head-commit', 'abc']],
    [() => rel.api({ endpoint: 'repos/o/r/x' }), ['api', 'repos/o/r/x']],
    [() => rel.api({ endpoint: 'repos/o/r/x', paged: true }), ['api', '--paginate', '--slurp', 'repos/o/r/x?per_page=100']],
    [() => rel.runList({ repo: 'o/r', workflow: 'release.yml', commit: 'abc', json: 'databaseId' }), ['run', 'list', '--repo', 'o/r', '--workflow', 'release.yml', '--commit', 'abc', '--json', 'databaseId']],
    [() => rel.releaseView({ repo: 'o/r', tag: 'v9', json: 'body,url' }), ['release', 'view', 'v9', '--repo', 'o/r', '--json', 'body,url']],
  ];
  for (const [call, argv] of table) {
    calls.length = 0;
    const res = call();
    assert.equal(calls.length, 1, argv.join(' '));
    assert.equal(calls[0][0], 'gh');
    assert.deepEqual(calls[0][1], argv);
    assert.deepEqual(calls[0][2], OPTS, argv.join(' '));
    assert.equal(res.status, 0, 'the raw spawn result comes back');
    assert.equal(res.stdout, '{}');
  }
});

test('TEST-3525 checksRunner spawns gh with 32 MiB and the 60 second timeout of github-checks', () => {
  const { calls, runner } = recorder();
  const run2 = A.createAdapter('github', { cwd: '/w', runner }).release.checksRunner();
  assert.equal(typeof run2, 'function');
  const res = run2(['api', 'x']);
  assert.deepEqual(calls, [['gh', ['api', 'x'], { cwd: '/w', encoding: 'utf8', timeout: 60000, maxBuffer: 32 * 1024 * 1024 }]]);
  assert.equal(res.status, 0);
});

test('TEST-3525 release groups exist only for GitHub and Azure DevOps', () => {
  for (const p of ['unknown', 'none']) assert.equal(A.createAdapter(p, { cwd: '/w' }).release, undefined, p);
  for (const p of ['github', 'azure']) assert.ok(A.createAdapter(p, { cwd: '/w' }).release, p);
});

// ---- TEST-3526: release-finish on the adapter ----------------------------------------------------------
function finishRefusal(origin, record) {
  const { bin, log } = stubBin();
  const dir = fixture({ origin, record });
  const commonDir = path.resolve(dir, git(dir, 'rev-parse', '--git-common-dir').trim());
  const before = snapshot(dir);
  const r = spawnSync(process.execPath, [FINISH, '--root', dir, '--version', 'v9', '--confirm'], {
    cwd: dir, encoding: 'utf8', env: HOST_FREE({ PATH: `${bin}${path.delimiter}${process.env.PATH}` }),
  });
  assert.equal(r.status, 20, `${r.stdout}${r.stderr}`);
  assert.equal(r.stdout, '');
  assert.equal(log('gh') + log('az'), '', 'no host call');
  assert.equal(fs.existsSync(path.join(commonDir, 'aai/releases')), false, 'no journal');
  assert.equal(snapshot(dir), before, 'refs and tree unchanged');
  return lines(r.stderr);
}
test('TEST-3526 DB-17 a remote confirm on an unsupported platform refuses release-platform before any host call, journal or ref change', () => {
  const err = finishRefusal('https://unsupported.example.invalid/org/repo', 'unknown');
  assert.equal(err[0], 'REFUSED: release-platform — the remote release finish runs on GitHub and Azure DevOps (platform unknown); cut locally with --no-remote and open the release PR on your host');
  assert.ok(err.some((l) => l.startsWith('Resume: node ')), err.join('\n'));
});

test('TEST-3526 DB-18 a remote confirm with a platform mismatch refuses platform-mismatch before any host call', () => {
  const err = finishRefusal('https://github.com/example-owner/example-repo.git', 'azure');
  assert.equal(err[0], 'REFUSED: platform-mismatch — recorded=azure detected=github; re-record: node .aai/scripts/platform.mjs record --force');
  assert.ok(err.some((l) => l.startsWith('Resume: node ')), err.join('\n'));
});

// ---- TEST-3536: an early-closed stdout ends quietly ----------------------------------------------------
test('TEST-3536 the sh launcher plan and the usage piped into head -1 print no stack trace and exit 0 or 141', () => {
  const dir = fixture();
  const env = HOST_FREE({ RC_SH: SH, RC_DIR: dir });
  for (const args of ['--dry-run --no-remote --version v9', '--help']) {
    const r = spawnSync('bash', ['-c', `cd "$RC_DIR" && bash "$RC_SH" ${args} | head -1 >/dev/null; exit "\${PIPESTATUS[0]}"`], { encoding: 'utf8', env });
    assert.equal(r.stderr, '', `no stderr when the reader closes early: ${r.stderr}`);
    assert.ok(r.status === 0 || r.status === 141, `exit 0 or 141, got ${r.status}`);
  }
});

test('TEST-3536 a plan or a usage written to a pipe whose reader has already exited ends quietly with exit 141', () => {
  const dir = fixture();
  const env = HOST_FREE({ RC_SH: SH, RC_DIR: dir });
  for (const args of ['--dry-run --no-remote --version v9', '--help']) {
    // Deterministic: the writer sleeps until the reader (true) is long gone, so its first write meets a closed pipe.
    const r = spawnSync('bash', ['-c', `(cd "$RC_DIR" && sleep 1 && exec bash "$RC_SH" ${args}) | true; exit "\${PIPESTATUS[0]}"`], { encoding: 'utf8', env });
    assert.equal(r.stderr, '', `no stderr when the reader is gone: ${r.stderr}`);
    assert.equal(r.status, 141, args);
  }
});

// ---- TEST-3537: a signal to the whole process group, and the handlers' lifetime ------------------------
// A terminal Ctrl-C reaches the git child as well as node: the git step dies, and the interrupt still wins over the git-command refusal.
for (const [sig, exit] of [['SIGINT', 130], ['SIGTERM', 143]]) {
  test(`TEST-3537 ${sig} sent to the whole process group during a git step of the local cut prints the interrupted line and exits ${exit}`, async () => {
    const dir = fixture();
    const bin = path.join(scratch('grp'), 'bin');
    fs.mkdirSync(bin, { recursive: true });
    const marker = path.join(bin, 'marker');
    const real = spawnSync('sh', ['-c', 'command -v git'], { encoding: 'utf8' }).stdout.trim();
    fs.writeFileSync(path.join(bin, 'git'), `#!/bin/sh\ncase " $* " in *" commit "*) : > "${marker}"; sleep 5;; esac\nexec "${real}" "$@"\n`, { mode: 0o755 });
    const child = spawn(process.execPath, [MODULE, '--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'], {
      cwd: dir, detached: true, env: HOST_FREE({ PATH: `${bin}${path.delimiter}${process.env.PATH}` }),
    });
    let stdout = ''; let stderr = '';
    child.stdout.on('data', (d) => { stdout += d; });
    child.stderr.on('data', (d) => { stderr += d; });
    const closed = new Promise((resolve) => child.on('close', (code, signal) => resolve({ code, signal })));
    const t0 = Date.now();
    while (!fs.existsSync(marker)) {
      if (Date.now() - t0 > 20000) { process.kill(-child.pid, 'SIGKILL'); assert.fail('the cut never reached the commit step'); }
      await new Promise((r) => setTimeout(r, 20));
    }
    process.kill(-child.pid, sig);
    const { code, signal } = await closed;
    assert.equal(signal, null, 'the module handles the signal itself');
    assert.equal(code, exit, `${stdout}${stderr}`);
    assert.equal(stderr, `REFUSED: interrupted (${sig}) — the temporary worktree was removed.\n`);
    assert.equal(stdout, '');
    assert.equal(git(dir, 'worktree', 'list').trim().split('\n').length, 1, 'git worktree list shows only the main tree');
  });
}

// ci-flake-root-causes: the git child's own death by the signal decides the interrupt. node's handler for the
// same signal runs from its event loop, and on a loaded Linux runner it had not run yet when the failed git step
// was read (the CI red of PR #597), so a cut whose handler is late must still report the interrupt.
for (const [sig, exit] of [['SIGINT', 130], ['SIGTERM', 143]]) {
  test(`TEST-4164 a git step killed by ${sig} before node's own handler has run still prints the interrupted line and exits ${exit}`, async () => {
    const { deps, log } = mk({
      gitFn: (a, cwd, defaults) => (a[0] === 'rev-parse' && a[1] === '-q' ? { status: 1, stdout: '', stderr: '' }
        : a[0] === 'check-ref-format' || a.join(' ') === 'rev-parse --show-toplevel' || a[0] === 'symbolic-ref' ? defaults(a)
          : a[0] === 'commit' ? { status: 1, signal: sig, stdout: '', stderr: '' }
            : { status: 0, stdout: 'abc1234\n', stderr: '' }),
    });
    const code = await run(['--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'], deps);
    assert.equal(code, exit, log.err.join('|'));
    assert.deepEqual(log.err, [`REFUSED: interrupted (${sig}) — the temporary worktree was removed.`]);
    assert.ok(log.git.some((a) => a[0] === 'worktree' && a[1] === 'remove'), 'the temporary worktree is removed');
  });
}

test('TEST-4164 a git step killed by a signal other than SIGINT or SIGTERM stays a git-command refusal', async () => {
  const { deps, log } = mk({
    gitFn: (a, cwd, defaults) => (a[0] === 'rev-parse' && a[1] === '-q' ? { status: 1, stdout: '', stderr: '' }
      : a[0] === 'check-ref-format' || a.join(' ') === 'rev-parse --show-toplevel' || a[0] === 'symbolic-ref' ? defaults(a)
        : a[0] === 'commit' ? { status: 1, signal: 'SIGKILL', stdout: '', stderr: '' }
          : { status: 0, stdout: 'abc1234\n', stderr: '' }),
  });
  const code = await run(['--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'], deps);
  assert.equal(code, 20, log.err.join('|'));
  assert.match(log.err[0], /^REFUSED: git-command — git commit /);
});

test('TEST-3537 the signal handlers are removed after the cut on success, on a git refusal and on an interrupt', async () => {
  const cases = [
    ['success', () => ({ status: 0, stdout: 'abc1234\n', stderr: '' }), '', 0],
    ['refusal', (a) => (a[0] === 'commit' ? { status: 1, stdout: '', stderr: 'boom\n' } : { status: 0, stdout: 'abc1234\n', stderr: '' }), '', 20],
    ['interrupt', () => ({ status: 0, stdout: 'abc1234\n', stderr: '' }), 'SIGINT', 130],
  ];
  for (const [label, ok, sig, exit] of cases) {
    const { deps, log } = mk({
      gitFn: (a, cwd, defaults) => (a[0] === 'rev-parse' && a[1] === '-q' ? { status: 1, stdout: '', stderr: '' } : a[0] === 'check-ref-format' || a.join(' ') === 'rev-parse --show-toplevel' || a[0] === 'symbolic-ref' ? defaults(a) : ok(a)),
    });
    const events = [];
    deps.arm = () => events.push('arm');
    deps.disarm = () => events.push('disarm');
    deps.interrupted = () => sig;
    const origGit = deps.git;
    deps.git = (a, cwd) => { if (a[0] === 'worktree' && a[1] === 'remove') events.push('remove'); return origGit(a, cwd); };
    const code = await run(['--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'], deps);
    assert.equal(code, exit, `${label}: ${log.err.join('|')}`);
    assert.deepEqual(events.filter((e) => e !== 'remove'), ['arm', 'disarm'], `${label}: armed once, disarmed once`);
    assert.ok(events.lastIndexOf('disarm') > events.lastIndexOf('remove'), `${label}: disarmed after the worktree was removed`);
  }
});

// ---- TEST-3538: DB-20, a repository with no origin and no record ---------------------------------------
test('TEST-3538 DB-20 an unrecorded repository with no origin resolves to platform none: the plan blocks and a remote confirm refuses release-platform', () => {
  const { bin, log } = stubBin();
  const dir = fixture();
  const r = cli(['--launcher', 'sh', '--dry-run', '--version', 'v9'], { cwd: dir, bin });
  assert.equal(r.status, 0, `${r.stdout}${r.stderr}`);
  assert.ok(lines(r.stdout).includes(`${BLOCK}the remote release finish runs on GitHub and Azure DevOps (platform none); cut locally with --no-remote`), r.stdout);
  const err = finishRefusal('', '');
  assert.equal(err[0], 'REFUSED: release-platform — the remote release finish runs on GitHub and Azure DevOps (platform none); cut locally with --no-remote and open the release PR on your host');
  assert.equal(log('gh') + log('az'), '', 'no host call');
});

// ---- TEST-4026: the PowerShell grammar of the module under --launcher ps1 (SPEC node-first-phase5-closeout D-RELEASE) ----
const PS1_FORMS = [
  // [name, double-dash form, option patch]
  ['-DryRun', ['--dry-run'], { dryRun: true }],
  ['-Confirm', ['--confirm'], { confirm: true }],
  ['-Yes', ['--yes'], { confirm: true }],
  ['-NoRemote', ['--no-remote'], { noRemote: true }],
];
const cases3 = (name) => [name, name.toLowerCase(), name.toUpperCase()];
const parse = (argv) => M.parseArgs(argv, {});
const LP = ['--launcher', 'ps1', '--launcher-path', '/p/aai-release.ps1'];

test('TEST-4026 each PowerShell switch in three letter cases parses as its double-dash form under ps1', () => {
  assert.equal(typeof M.parseArgs, 'function');
  for (const [name, dd, patch] of PS1_FORMS) {
    const want = parse([...LP, ...dd]);
    assert.equal(want.dryRun === (patch.dryRun === true), true);
    for (const form of cases3(name)) {
      assert.deepEqual(parse([...LP, form]), want, form);
      for (const on of ['$true', 'true', '$TRUE', 'True']) assert.deepEqual(parse([...LP, `${form}:${on}`]), want, `${form}:${on}`);
      const off = parse([...LP]);
      for (const v of ['$false', 'false', '$FALSE', 'False']) assert.deepEqual(parse([...LP, `${form}:${v}`]), off, `${form}:${v}`);
    }
  }
});

test('TEST-4026 -Version takes a value by space or colon in any letter case, and refuses a missing value', () => {
  const want = parse([...LP, '--version', 'v9']);
  assert.equal(want.version, 'v9');
  for (const form of cases3('-Version')) {
    assert.deepEqual(parse([...LP, form, 'v9']), want, form);
    assert.deepEqual(parse([...LP, `${form}:v9`]), want, `${form}:v9`);
  }
  for (const argv of [['-Version'], ['-Version:'], ['-Version', '-DryRun']]) {
    assert.deepEqual(parse([...LP, ...argv]), { error: ['REFUSED: --version needs a value.'], code: 1 }, argv.join(' '));
  }
});

test('TEST-4026 every form accepted today is still accepted under ps1, and common parameters and a second bare word are not', () => {
  for (const argv of [['--version', 'v9'], ['--version=v9'], ['--dry-run'], ['--confirm'], ['--yes'], ['--no-remote'], ['-h'], ['--help']]) {
    assert.equal(parse([...LP, ...argv]).error, undefined, argv.join(' '));
  }
  assert.equal(parse([...LP, '--dry-run', '-Confirm']).confirm, false, 'dry run wins over confirm as before');
  for (const bad of ['-Verbose', '-Debug', '-ErrorAction', '-Deb', '-Verb', '-Bogus', '-DryRun:maybe', '-Yes:0', '-X']) {
    assert.deepEqual(parse([...LP, bad]), { error: [`Unknown argument: ${bad}`, 'Run with --help for usage.'], code: 1 }, bad);
  }
});

test('TEST-4026 Windows PowerShell 5.1 -File hands -Switch:value over as two tokens (-Switch: then the value); the colon value binds to its flag', () => {
  for (const [name, dd] of PS1_FORMS) {
    const on = parse([...LP, ...dd]);
    const off = parse([...LP]);
    for (const form of cases3(name)) {
      for (const v of ['true', '$true', 'True', '$TRUE']) assert.deepEqual(parse([...LP, `${form}:`, v]), on, `${form}: ${v}`);
      for (const v of ['false', '$false', 'False', '$FALSE']) assert.deepEqual(parse([...LP, `${form}:`, v]), off, `${form}: ${v}`);
    }
  }
  const want = parse([...LP, '--version', 'v9', '--dry-run', '--no-remote']);
  assert.deepEqual(parse([...LP, '-Version:', 'v9', '-DryRun:', 'true', '-NoRemote:', 'true']), want);
  assert.deepEqual(parse([...LP, '-VERSION:', 'v9', '-dryrun:', '$true', '-noremote:', '$true']), want);
  assert.deepEqual(parse([...LP, '-Version:', 'v9', '-DryRun:', '$false']), parse([...LP, '--version', 'v9']));
  assert.deepEqual(parse([...LP, '-Version:']), { error: ['REFUSED: --version needs a value.'], code: 1 });
  assert.deepEqual(parse([...LP, '-Version:', '-DryRun']), { error: ['REFUSED: --version needs a value.'], code: 1 });
  assert.deepEqual(parse([...LP, '-DryRun:', 'maybe']), { error: ['Unknown argument: -DryRun:maybe', 'Run with --help for usage.'], code: 1 });
  assert.deepEqual(parse([...LP, '-DryRun:']), { error: ['Unknown argument: -DryRun:', 'Run with --help for usage.'], code: 1 });
});

// Hosted run 45115879244 (Windows PowerShell 5.1 -File, both 5.1 legs): -DryRun:$false gave 'Unknown argument: $false' and
// -Version:v9 -DryRun:$true -NoRemote:true gave 'Unknown argument: true', so 5.1 -File hands the switch over WITHOUT its colon
// (-DryRun, then the value as its own token). A switch followed by a boolean word takes it as its value.
test('TEST-4026 Windows PowerShell 5.1 -File drops the colon of -Switch:value (-Switch, then the boolean word); the word binds to its switch', () => {
  const want = parse([...LP, '--version', 'v9', '--dry-run', '--no-remote']);
  assert.deepEqual(parse([...LP, '-Version', 'v9', '-DryRun', '$true', '-NoRemote', 'true']), want);
  assert.deepEqual(parse([...LP, '-Version', 'v9', '-DryRun', '$false']), parse([...LP, '--version', 'v9']));
  for (const [name, dd] of PS1_FORMS) {
    if (dd[0] === '--version') continue;
    const on = parse([...LP, ...dd]);
    for (const form of cases3(name)) {
      for (const v of ['true', '$true', 'TRUE']) assert.deepEqual(parse([...LP, form, v]), on, `${form} ${v}`);
      for (const v of ['false', '$false', 'False']) assert.deepEqual(parse([...LP, form, v]), parse([...LP]), `${form} ${v}`);
    }
  }
  // a non-boolean bare word after a switch is still the positional version, as before
  assert.deepEqual(parse([...LP, '-DryRun', 'v9']), parse([...LP, '--dry-run', '--version', 'v9']));
});

test('TEST-4026 an unambiguous prefix of a PowerShell flag binds like the full name, in any letter case, with the colon forms', () => {
  const want = {
    '-Ver': parse([...LP, '--version', 'v9']), '-V': parse([...LP, '--version', 'v9']), '-Versio': parse([...LP, '--version', 'v9']),
    '-Dry': parse([...LP, '--dry-run']), '-D': parse([...LP, '--dry-run']), '-Conf': parse([...LP, '--confirm']), '-C': parse([...LP, '--confirm']),
    '-Y': parse([...LP, '--yes']), '-NoR': parse([...LP, '--no-remote']), '-N': parse([...LP, '--no-remote']),
  };
  for (const [prefix, expected] of Object.entries(want)) {
    const isVersion = expected.version !== '';
    for (const form of [prefix, prefix.toLowerCase(), prefix.toUpperCase()]) {
      if (isVersion) {
        assert.deepEqual(parse([...LP, form, 'v9']), expected, `${form} v9`);
        assert.deepEqual(parse([...LP, `${form}:v9`]), expected, `${form}:v9`);
      } else {
        assert.deepEqual(parse([...LP, form]), expected, form);
        assert.deepEqual(parse([...LP, `${form}:$true`]), expected, `${form}:$true`);
        assert.deepEqual(parse([...LP, `${form}:$false`]), parse([...LP]), `${form}:$false`);
      }
    }
  }
  assert.deepEqual(parse(['-Ver', 'v9']), { error: ['Unknown argument: -Ver', 'Run with --help for usage.'], code: 1 }, 'a prefix is a PowerShell form: still refused without the ps1 launcher');
});

test('TEST-4026 a name that is a prefix of more than one flag is refused on one line naming the candidates (parseArgs over a synthetic flag table)', () => {
  const table = { '-verbose': '--verbose', '-version': '--version', '-dryrun': '--dry-run' };
  const run3 = (argv) => M.parseArgs([...LP, ...argv], {}, table);
  assert.deepEqual(run3(['-ver']), { error: ['REFUSED: ambiguous argument -ver: matches -verbose, -version.'], code: 1 });
  assert.deepEqual(run3(['-VER:v9']), { error: ['REFUSED: ambiguous argument -VER:v9: matches -verbose, -version.'], code: 1 });
  assert.equal(run3(['-vers', 'v9']).version, 'v9');
  assert.equal(run3(['-Dry']).dryRun, true);
  assert.deepEqual(run3(['-x']), { error: ['Unknown argument: -x', 'Run with --help for usage.'], code: 1 });
  // every prefix of the five real flags is unambiguous (measured: the old binder agrees), so no real argument reaches the refusal
  for (const f of ['-Version', '-DryRun', '-Confirm', '-Yes', '-NoRemote']) for (let n = 2; n <= f.length; n++) {
    const r = parse([...LP, f.slice(0, n)]);
    assert.ok(r.error === undefined || r.error[0].startsWith('REFUSED: --version needs a value'), `${f.slice(0, n)}: ${JSON.stringify(r.error)}`);
  }
});

test('TEST-4026 the first bare word is the version when no -Version is given (the old positional binding); a second bare word or a bare word beside -Version is refused', () => {
  assert.equal(parse([...LP, 'extra']).version, 'extra');
  assert.deepEqual(parse([...LP, '-DryRun', 'extra']), parse([...LP, '--dry-run', '--version', 'extra']));
  assert.deepEqual(parse([...LP, 'extra', '-DryRun']), parse([...LP, '--dry-run', '--version', 'extra']));
  const second = { error: ['Unknown argument: two', 'Run with --help for usage.'], code: 1 };
  assert.deepEqual(parse([...LP, 'one', 'two']), second);
  assert.deepEqual(parse([...LP, '-Version', 'v9', 'two']), second);
  assert.deepEqual(parse([...LP, 'two', '-Version', 'v9']), second);
  assert.deepEqual(parse(['extra']), { error: ['Unknown argument: extra', 'Run with --help for usage.'], code: 1 }, 'under sh a bare word is still refused');
});

test('TEST-4026 under --launcher sh or none each PowerShell form is Unknown argument with exit 1', () => {
  for (const lp of [['--launcher', 'sh'], []]) {
    for (const form of ['-Version', '-DryRun', '-Confirm', '-Yes', '-NoRemote', '-dryrun', '-DryRun:$true']) {
      assert.deepEqual(parse([...lp, form]), { error: [`Unknown argument: ${form}`, 'Run with --help for usage.'], code: 1 }, `${lp.join(' ')} ${form}`);
    }
  }
});

// ---- TEST-4027: D-RELEASE-MATRIX, the frozen launcher against the new one under pwsh (M01 to M20) ----------
// Both launchers sit next to the same module copy (two copies of .aai/scripts: the old one holds the hash-verified frozen
// launcher). Each case runs in a fresh scratch repository, by -File and in session; the remote finish is never run, and a
// stub gh and az on PATH record any host call (none is expected).
const PWSH = (() => { const r = spawnSync('sh', ['-c', 'command -v pwsh'], { encoding: 'utf8' }); return r.status === 0 ? r.stdout.trim() : ''; })();
const OWN = [];
after(() => { for (const d of OWN) R.removeOwnScratch(d); });
const ownScratch = (label) => { const d = R.createOwnScratch(label); OWN.push(d); return d; };
const MATRIX_ENV = (extra = {}) => {
  const env = {};
  for (const [k, v] of Object.entries(process.env)) if (!/^GIT_/.test(k)) env[k] = v;
  return { ...env, AAI_ROLE: '', AAI_GIT_WRITE: '', AAI_RELEASE_DATE: '2026-07-20', AAI_RELEASE_NO_REMOTE: '', GIT_CONFIG_NOSYSTEM: '1', ...extra };
};
// Every pwsh spawn gets its own cache directory, so a broken operator PowerShell cache cannot fail these cases.
const PWSH_CACHES = [];
after(() => { for (const d of PWSH_CACHES) fs.rmSync(d, { recursive: true, force: true }); });
function pwshEnv(t, env = process.env) {
  const cache = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-pwsh-cache-'));
  if (t && typeof t.after === 'function') t.after(() => fs.rmSync(cache, { recursive: true, force: true }));
  else PWSH_CACHES.push(cache);
  return { ...env, XDG_CACHE_HOME: cache };
}
const D = (...t) => t;
const MATRIX = [
  ['M01', D('-h')], ['M02', D('--help')], ['M03', D('-Version', 'v9', '-DryRun')], ['M04', D('-Version:v9', '-DryRun')],
  ['M05', D('-version', 'v9', '-dryrun')], ['M06', D('--version', 'v9', '--dry-run')], ['M07', D('-DryRun', '-NoRemote')],
  ['M08', D('-Confirm', '-NoRemote', '-Version', 'v9')], ['M09', D('-Yes', '-NoRemote', '-Version', 'v9')],
  ['M10', D('-DryRun:$false', '-NoRemote', '-Version', 'v9')], ['M11', D('-Bogus')],
  ['M12', D('-DryRun', '-Version', 'v9'), { repo: 'none' }], ['M13', D('-DryRun', '-Version', 'v9'), { repo: 'nochangelog' }],
  ['M14', D('-DryRun'), { env: { AAI_RELEASE_DATE: '2026-07-20', AAI_RELEASE_NO_REMOTE: '1' } }], ['M15', D('-DryRun', 'extra')],
  ['M16', D('-DryRun', '-Version', 'v9'), { nonode: true }],
  // old-equal after the owner's decision 3: prefixes and the bare first word keep the old binding (DR-R1, DR-R3 preserved)
  ['M17', D('-Ver', 'v9', '-Dry')], ['M19', D('v9')], ['M21', D('-Conf', '-NoR', '-V', 'v9')], ['M22', D('-Y', '-N', '-Ver:v9')],
  ['M23', D('-D', '-NoR', '-V:v9')], ['M24', D('v9', 'extra')], ['M25', D('-Version', 'v9', 'extra')], ['M26', D('-Dry:$false', '-N', '-Ver', 'v9')],
];
// Measured, not predicted by D-RELEASE-MATRIX: in session the old launcher binds a bare first word by position to -Version, and
// PowerShell reads --help and --version there as bare words, so M02 and M06 (session only) fail in the old launcher. The
// first bare word, the unambiguous prefixes and the second bare word are old-equal (M15, M17, M19, M21 to M26).
const MEASURED_BARE_WORD = {
  'M02 session': { old: (o) => o.code === 1 && o.out === '' && o.err === 'REFUSED: --version needs a value.\n', new: (f) => f },
  'M06 session': { old: (o) => o.code === 1 && o.out === '' && o.err === 'REFUSED: --version needs a value.\n', new: (f) => f },
};
const DR = [
  ['M18', D('-Verbose'), 1, ['Unknown argument: -Verbose', 'Run with --help for usage.']],
  ['M20', D('-Version'), 1, ['REFUSED: --version needs a value.']],
];
function matrixRepo(kind) {
  if (kind === 'none') return scratch('nogit');
  const dir = path.join(scratch('mx'), 'repo dir');
  initRepo(dir);
  if (kind === 'nochangelog') fs.writeFileSync(path.join(dir, 'README.md'), 'x\n'); else fs.writeFileSync(path.join(dir, 'CHANGELOG.md'), GOOD);
  commitAll(dir, 'chore: base');
  return dir;
}
function launcherDirs() {
  const root = ownScratch('lx-');
  const dirs = {};
  for (const kind of ['old', 'new']) {
    const dir = path.join(root, kind, '.aai', 'scripts');
    fs.cpSync(path.join(ROOT, '.aai/scripts'), dir, { recursive: true });
    if (kind === 'old') R.materializeReleaseReference(ROOT, dir);
    dirs[kind] = dir;
  }
  return dirs;
}
function gitOnlyBin() {
  const bin = path.join(ownScratch('gb-'), 'bin');
  fs.mkdirSync(bin, { recursive: true });
  const g = spawnSync('sh', ['-c', 'command -v git'], { encoding: 'utf8' }).stdout.trim();
  fs.writeFileSync(path.join(bin, 'git'), `#!/bin/sh\nexec "${g}" "$@"\n`, { mode: 0o755 });
  return bin;
}
function runPwsh(mode, launcher, tokens, { cwd, env }) {
  const base = ['-NoProfile', '-NonInteractive'];
  const args = mode === 'file' ? [...base, '-File', launcher, ...tokens] : [...base, '-Command', `& '${launcher}' ${tokens.join(' ')}; exit $LASTEXITCODE`];
  return spawnSync(PWSH, args, { cwd, encoding: 'utf8', env: pwshEnv(null, env) });
}
const normalize = (s, pairs) => pairs.reduce((t, [from, to]) => t.split(from).join(to), s)
  .replace(/[0-9a-f]{40}/g, '<SHA>').replace(/(Commit: +)[0-9a-f]{7,}/g, '$1<SHORT>');
const hasPwsh = () => {
  if (PWSH) return true;
  assert.ok(!process.env.CI, 'TEST-4027: pwsh is required on CI but is not on PATH');
  console.log('SKIP-CASE: TEST-4027 needs pwsh, which is not installed here');
  return false;
};
function measure(kind, mode, id, tokens, opts, dirs, bin) {
  const cwd = matrixRepo(opts.repo ?? 'repo');
  const pathVar = opts.nonode ? gitOnlyBin() : `${bin}${path.delimiter}${process.env.PATH}`;
  const r = runPwsh(mode, path.join(dirs[kind], 'aai-release.ps1'), tokens, { cwd, env: MATRIX_ENV({ ...(opts.env ?? {}), PATH: pathVar }) });
  const pairs = [[dirs[kind], '<L>'], [cwd, '<R>'], [path.dirname(cwd), '<RP>']];
  return { code: r.status, out: normalize(r.stdout ?? '', pairs), err: normalize(r.stderr ?? '', pairs) };
}

test('TEST-4027 the frozen launcher reference is hash-verified and D-RELEASE-MATRIX M01 to M16, M17, M19 and M21 to M26 give identical results old and new, by -File and in session', () => {
  if (!hasPwsh()) return;
  const dirs = launcherDirs();
  const { bin, log } = stubBin();
  const diffs = [];
  const seen = [];
  for (const [id, tokens, opts = {}] of MATRIX) {
    let newFile = null;
    for (const mode of ['file', 'session']) {
      const o = measure('old', mode, id, tokens, opts, dirs, bin);
      const n = measure('new', mode, id, tokens, opts, dirs, bin);
      if (mode === 'file') newFile = n;
      const known = MEASURED_BARE_WORD[`${id} ${mode}`];
      if (known) {
        // A measured case of DR-R3 (the old binder takes a bare word by position): the old value and the new one are both pinned.
        seen.push(`${id} ${mode}`);
        if (!known.old(o) || JSON.stringify(n) !== JSON.stringify(known.new(newFile))) diffs.push(`${id} ${mode} (measured bare word): old=${JSON.stringify(o)} new=${JSON.stringify(n)}`);
      } else if (o.code !== n.code || o.out !== n.out || o.err !== n.err) diffs.push(`${id} ${mode}: old=${JSON.stringify(o)} new=${JSON.stringify(n)}`);
    }
  }
  assert.deepEqual(seen.sort(), Object.keys(MEASURED_BARE_WORD).sort(), 'every measured bare-word case was observed');
  assert.deepEqual(diffs, [], diffs.join('\n'));
  assert.equal(log('gh') + log('az'), '', 'no hosting platform call');
});

test('TEST-4027 M08 and M09 really cut the local release branch and M16 names the missing node with exit 20 (negative controls on the matrix)', () => {
  if (!hasPwsh()) return;
  const dirs = launcherDirs();
  const { bin } = stubBin();
  const cut = measure('new', 'file', 'M08', ['-Confirm', '-NoRemote', '-Version', 'v9'], {}, dirs, bin);
  assert.equal(cut.code, 0, cut.err);
  assert.ok(cut.out.includes('cut complete'), cut.out);
  const nonode = measure('new', 'file', 'M16', ['-DryRun'], { nonode: true }, dirs, bin);
  assert.deepEqual([nonode.code, nonode.out, nonode.err.trim()], [20, '', MISSING_NODE]);
  const outside = measure('new', 'session', 'M12', ['-DryRun'], { repo: 'none' }, dirs, bin);
  assert.equal(outside.code, 10, outside.err);
  const nolog = measure('new', 'session', 'M13', ['-DryRun'], { repo: 'nochangelog' }, dirs, bin);
  assert.equal(nolog.code, 11, nolog.err);
});

test('TEST-4027 M18 and M20 give the New column of DR-R2 and DR-R4 under the new launcher, by -File and in session', () => {
  if (!hasPwsh()) return;
  const dirs = launcherDirs();
  const { bin } = stubBin();
  for (const [id, tokens, code, errLines] of DR) {
    for (const mode of ['file', 'session']) {
      const n = measure('new', mode, id, tokens, {}, dirs, bin);
      assert.deepEqual([n.code, n.out, n.err.split(/\r?\n/).filter((l) => l !== '')], [code, '', errLines], `${id} ${mode}`);
    }
  }
});

// TEST-4168 (ci-flake-root-causes Spec-AC-02, validation round 1): the REAL git spawn reports the signal that killed
// the git child. The child kills only itself, so node's own handler never runs and the child's signal alone decides.
for (const [sig, exit] of [['SIGINT', 130], ['SIGTERM', 143], ['SIGKILL', 20]]) {
  test(`TEST-4168 a real git child killed by ${sig} alone (node not signalled) ends the local cut with exit ${exit}`, () => {
    const dir = fixture();
    const bin = path.join(scratch('self'), 'bin');
    fs.mkdirSync(bin, { recursive: true });
    const real = spawnSync('sh', ['-c', 'command -v git'], { encoding: 'utf8' }).stdout.trim();
    fs.writeFileSync(path.join(bin, 'git'), `#!/bin/sh\ncase " $* " in *" commit "*) kill -${sig.slice(3)} $$;; esac\nexec "${real}" "$@"\n`, { mode: 0o755 });
    const r = spawnSync(process.execPath, [MODULE, '--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'], {
      cwd: dir, encoding: 'utf8', env: HOST_FREE({ PATH: `${bin}${path.delimiter}${process.env.PATH}` }),
    });
    assert.equal(r.status, exit, `${r.stdout}${r.stderr}`);
    if (exit !== 20) assert.equal(r.stderr, `REFUSED: interrupted (${sig}) — the temporary worktree was removed.\n`);
    else assert.match(r.stderr, /^REFUSED: git-command — git commit /);
    assert.equal(git(dir, 'worktree', 'list').trim().split('\n').length, 1, 'git worktree list shows only the main tree');
  });
}
// Azure API boundary fixture. The `az` process simulates PR state and policy;
// the release branch, merge tree, submodule objects and tags use real Git repos.
const AZ_ORG = 'https://dev.azure.com/org';
const AZ_REPO = `${AZ_ORG}/proj/_git/repo`;
const AZ_PROJECT_ID = '8d43e86a-37ab-456e-a18b-5157818f9cbc';
const AZ_REPO_ID = '7c0e8ba6-1c35-4987-b6a4-9084b6379fb7';
const AZ_BRANCH = 'refs/heads/chore/release-v9';
const AZ_TAG = 'refs/tags/v9';
const AZ_DEVOPS_RESOURCE = '499b84ac-1321-427f-aa17-267ca6975798';

function azureTransport() {
  const args = process.argv.slice(2);
  const value = (flag) => args.includes(flag) ? args[args.indexOf(flag) + 1] : undefined;
  const stateFile = process.env.AAI_TEST_AZ_STATE;
  const origin = process.env.AAI_TEST_AZ_BARE;
  const state = JSON.parse(fs.readFileSync(stateFile, 'utf8'));
  const bodyArg = value('--body');
  const bodyFile = bodyArg?.startsWith('@') ? bodyArg.slice(1) : value('--in-file');
  const body = bodyFile ? JSON.parse(fs.readFileSync(bodyFile, 'utf8')) : null;
  state.calls.push({ args, body });
  const save = () => fs.writeFileSync(stateFile, JSON.stringify(state));
  const respond = (data) => { save(); console.log(JSON.stringify(data)); };
  const fail = (message) => { save(); throw new Error(message); };
  if (args[0] !== 'rest' && value('--org') !== AZ_ORG) fail('Azure org did not match the fixture');
  const gitBare = (...argv) => git(origin, ...argv).trim();
  const repo = { id: AZ_REPO_ID, project: { id: AZ_PROJECT_ID, name: 'proj' }, name: 'repo', webUrl: AZ_REPO, remoteUrl: AZ_REPO };
  const fixturePr = (id, fields = {}) => ({
    pullRequestId: id, title: 'chore(release): v9', description: '',
    repository: { id: repo.id, project: repo.project }, sourceRefName: AZ_BRANCH, targetRefName: 'refs/heads/main',
    isDraft: false, status: 'active', mergeStatus: 'succeeded', ...fields,
  });
  const [service, command, subcommand] = args;
  if (service === 'repos' && command === 'show') {
    if (value('--repository') !== 'repo' || value('--project') !== 'proj') fail('Repository lookup was not scoped');
    respond(repo);
    return;
  }
  if (service === 'repos' && command === 'pr') {
    if (subcommand === 'list') {
      if (value('--repository') !== AZ_REPO_ID || value('--project') !== AZ_PROJECT_ID) fail('PR list was not scoped');
      const target = value('--target-branch');
      if (target) { respond([]); return; }
      if (![AZ_BRANCH, AZ_BRANCH.replace('refs/heads/', '')].includes(value('--source-branch'))) fail('PR list was not limited to the release branch');
      const skip = Number(value('--skip') ?? 0);
      if (state.mode === 'duplicate') {
        const rows = skip === 0 ? Array.from({ length: Number(value('--top')) }, (_, index) => fixturePr(index + 10)) : [fixturePr(1)];
        respond(rows);
        return;
      }
      respond(state.pr?.lastMergeSourceCommit ? [state.pr] : []);
      return;
    }
    if (subcommand === 'show') {
      if (value('--id') !== '1' || !state.pr) fail('PR lookup was not bound to the fixture');
      const view = { ...state.pr };
      if (state.mode === 'delayed' && !state.pr.lastMergeSourceCommit) {
        state.pr.lastMergeSourceCommit = { commitId: gitBare('rev-parse', AZ_BRANCH) };
      }
      respond(view);
      return;
    }
  }
  // spec-azure-pr-write-transport D4: like the real CLI, `devops invoke --resource pullRequests` lands on the
  // project-level location, which serves GET only; a write must name the repository-scoped URL through `az rest`.
  const method = String((service === 'rest' ? value('--method') : value('--http-method')) ?? 'GET').toUpperCase();
  if (service === 'devops' && command === 'invoke' && method !== 'GET') fail(`The requested resource does not support http method '${method}'.`);
  if (service !== 'rest') fail('Unknown Azure operation');
  if (state.mode === 'unauthenticated') fail("Please run 'az login' to setup account.");
  if (/\/_apis\/git\/pullrequests(?:\/|$)/i.test(value('--url') ?? '') && method !== 'GET') fail(`The requested resource does not support http method '${method}'.`);
  if (value('--resource') !== AZ_DEVOPS_RESOURCE || value('--url-parameters') !== 'api-version=7.1') fail('az rest request lacks the Azure DevOps token resource or api-version');
  const pulls = `${AZ_ORG}/${AZ_PROJECT_ID}/_apis/git/repositories/${AZ_REPO_ID}/pullrequests`;
  if (method === 'POST') {
    if (value('--url') !== pulls) fail('Azure mutation not scoped to the fixture');
    if (state.pr) fail('Duplicate release PR');
    if (body.sourceRefName !== AZ_BRANCH || body.targetRefName !== 'refs/heads/main') fail('Wrong release refs');
    const source = state.mode === 'head' ? '1'.repeat(40) : gitBare('rev-parse', AZ_BRANCH);
    state.pr = fixturePr(1, {
      title: body.title, description: body.description,
      lastMergeSourceCommit: state.mode === 'delayed' ? null : { commitId: source },
    });
    respond(state.pr);
    return;
  }
  if (method !== 'PATCH' || value('--url') !== `${pulls}/1` || !state.pr) fail('PR update was not bound to the fixture');
  if (body.status === 'completed') {
    const source = gitBare('rev-parse', AZ_BRANCH);
    const target = gitBare('rev-parse', 'refs/heads/main');
    if (state.mode === 'policy') fail('Branch policy denied completion');
    if (body.lastMergeSourceCommit?.commitId !== source || body.lastMergeSourceCommit.commitId !== state.pr.lastMergeSourceCommit.commitId) fail('Source-head precondition was not met');
    const options = body.completionOptions;
    if (options.mergeStrategy !== 'squash' || options.bypassPolicy !== false || options.deleteSourceBranch !== false) fail('Release completion requires squash, branch policies and journal-owned cleanup');
    const merged = gitBare('commit-tree', `${source}^{tree}`, '-p', target, '-m', `Merged PR ${state.pr.pullRequestId}: ${state.pr.title}`);
    gitBare('update-ref', 'refs/heads/main', merged, target);
    state.pr.status = 'completed';
    state.pr.lastMergeCommit = { commitId: state.mode === 'wrong-merge' ? target : merged };
    state.pr.lastMergeTargetCommit = { commitId: target };
  } else {
    state.pr.description = body.description;
  }
  respond(state.pr);
}

function makeAzureFixture(mode = 'clean') {
  const dir = fixture({ origin: AZ_REPO, record: 'azure' });
  const server = scratch('azure-server');
  const bare = path.join(server, 'repo');
  git(server, 'init', '-q', '--bare', '-b', 'main', bare);
  git(bare, 'config', 'user.email', 'fixture@example.invalid');
  git(bare, 'config', 'user.name', 'fixture');
  git(bare, 'config', 'commit.gpgsign', 'false');
  const { bin, log } = stubBin();
  const stateFile = path.join(bin, 'state.json');
  fs.writeFileSync(stateFile, JSON.stringify({ mode, calls: [] }));
  // Reuse the same Git helper in the transport subprocess so every operation
  // remains an argv call, including paths containing spaces.
  const vars = { AZ_ORG, AZ_REPO, AZ_PROJECT_ID, AZ_REPO_ID, AZ_BRANCH, AZ_DEVOPS_RESOURCE };
  fs.writeFileSync(path.join(bin, 'az.mjs'), `import fs from 'node:fs';
import { spawnSync } from 'node:child_process';
const { ${Object.keys(vars).join(', ')} } = ${JSON.stringify(vars)};
const git = ${git.toString()};
(${azureTransport.toString()})();
`);
  fs.writeFileSync(path.join(bin, 'az'), `#!/bin/sh
exec "${process.execPath}" "\${0%/*}/az.mjs" "$@"
`, { mode: 0o755 });
  // Redirect only transport commands. Identity checks see Git's real effective
  // endpoints, including explicit insteadOf and pushurl negative probes.
  const realGit = spawnSync('which', ['git'], { encoding: 'utf8' }).stdout.trim();
  assert.ok(path.isAbsolute(realGit), 'fixture requires the real Git executable');
  fs.writeFileSync(path.join(bin, 'git.mjs'), `import { spawnSync } from 'node:child_process';
const args = process.argv.slice(2);
const transport = args.some(a => ['fetch', 'ls-remote', 'push'].includes(a));
// Promotion cases (TEST-6455): log every push argv; move a remote ref once, just before a push that names it.
if (args.includes('push') && process.env.AAI_TEST_PUSH_LOG) (await import('node:fs')).appendFileSync(process.env.AAI_TEST_PUSH_LOG, JSON.stringify(args) + '\\n');
if (args.includes('push') && process.env.AAI_TEST_MOVE_BEFORE_PUSH) {
  const fs = await import('node:fs');
  const move = JSON.parse(process.env.AAI_TEST_MOVE_BEFORE_PUSH);
  if (!fs.existsSync(move.marker) && args.some(a => a.endsWith(':' + move.ref))) { fs.writeFileSync(move.marker, '1'); spawnSync(${JSON.stringify(realGit)}, ['update-ref', move.ref, move.to], { cwd: move.bare }); }
}
const config = transport ? ['-c', ${JSON.stringify(`url.file://${server}/.insteadOf=${AZ_ORG}/proj/_git/`)}, '-c', 'protocol.file.allow=always'] : [];
const result = spawnSync(${JSON.stringify(realGit)}, [...config, ...args], { stdio: 'inherit' });
process.exit(result.status ?? 1);
`);
  fs.writeFileSync(path.join(bin, 'git'), `#!/bin/sh
exec "${process.execPath}" "\${0%/*}/git.mjs" "$@"
`, { mode: 0o755 });
  const invoke = (mode = ['--confirm'], extra = {}) => cli(['--launcher', 'sh', '--version', 'v9', ...mode], {
    cwd: dir,
    bin,
    env: {
      AAI_TEST_AZ_STATE: stateFile,
      AAI_TEST_AZ_BARE: bare,
      AAI_RELEASE_TEST_STOP_AFTER: '',
      AAI_RELEASE_WAIT_SECONDS: '0',
      AAI_RELEASE_POLL_SECONDS: '0',
      GIT_TERMINAL_PROMPT: '0',
      ...extra,
    },
  });
  const publishBase = () => {
    git(dir, 'push', '-q', bare, 'main');
    git(dir, 'fetch', '-q', bare, 'main:refs/remotes/origin/main');
    git(dir, 'symbolic-ref', 'refs/remotes/origin/HEAD', 'refs/remotes/origin/main');
  };
  const state = () => JSON.parse(fs.readFileSync(stateFile, 'utf8'));
  const refs = () => git(bare, 'show-ref', '--head', '--dereference');
  const assertNoTag = () => assert.ok(!refs().includes(AZ_TAG), refs());
  return { dir, server, bare, bin, log, invoke, publishBase, state, refs, assertNoTag };
}

function moduleCommit(f, name, { publish = true } = {}) {
  const repo = path.join(scratch(`pin-${name}`), name);
  initRepo(repo);
  fs.writeFileSync(path.join(repo, 'README.md'), `${name}\n`);
  commitAll(repo, 'chore: base');
  const bare = path.join(f.server, name);
  git(f.server, 'init', '-q', '--bare', '-b', 'main', bare);
  if (publish) git(repo, 'push', '-q', bare, 'main');
  return { repo, bare, pin: git(repo, 'rev-parse', 'HEAD').trim() };
}

function addPin(repo, location, url, pin) {
  if (url) {
    git(repo, 'config', '--file', '.gitmodules', `submodule.${location}.path`, location);
    git(repo, 'config', '--file', '.gitmodules', `submodule.${location}.url`, url);
    git(repo, 'add', '.gitmodules');
  }
  git(repo, 'update-index', '--add', '--cacheinfo', '160000', pin, location);
  git(repo, 'commit', '-q', '-m', 'chore: record fixture pins', '-m', 'no-notes: fixture only');
}

const completions = (f) => f.state().calls.filter(({ body }) => body?.status === 'completed');
const creations = (f) => f.state().calls.filter(({ args }) => args.some((a) => String(a).toUpperCase() === 'POST'));
const finishText = ({ stdout, stderr }) => stdout + stderr;

function assertAzureTag(f) {
  const pr = f.state().pr;
  const sha = pr.lastMergeCommit.commitId;
  assert.equal(git(f.bare, 'cat-file', '-t', AZ_TAG).trim(), 'tag');
  assert.equal(git(f.bare, 'rev-parse', `${AZ_TAG}^{}`).trim(), sha);
  assert.notEqual(sha, pr.lastMergeSourceCommit.commitId, 'merge was a true squash onto the base');
  assert.match(git(f.bare, 'for-each-ref', '--format=%(contents)', AZ_TAG), /## \[v9\] — feat: thing/);
  assert.equal(f.log('gh'), '', 'Azure release never uses gh');
}

test('TEST-5401 Azure dry-run describes the Git-tag path with no writes', () => {
  const f = makeAzureFixture();
  f.publishBase();
  const before = snapshot(f.dir);
  const refs = f.refs();
  const result = f.invoke(['--dry-run', '--confirm']);
  assert.equal(result.status, 0, finishText(result));
  assert.match(result.stdout, /Azure DevOps/i);
  assert.match(result.stdout, /(?:annotated Git tag|push.*tag)/i);
  assert.doesNotMatch(result.stdout, /would block \(publish path\)|CI will tag/);
  assert.equal(f.log('gh'), '');
  assert.deepEqual(creations(f), []);
  assert.deepEqual(completions(f), []);
  assert.equal(snapshot(f.dir), before);
  assert.equal(f.refs(), refs);
  assert.equal(fs.existsSync(path.join(f.dir, '.git/aai/releases')), false);
});

test('P2 TEST-5402 Azure release audits Merged PR 42 subjects using the recorded notes', () => {
  const f = makeAzureFixture();
  const changelog = path.join(f.dir, 'CHANGELOG.md');
  fs.appendFileSync(changelog, '\n## [unreleased] — Record #42 and feat: retain audit subjects\n\nAzure release notes.\n');
  commitAll(f.dir, 'docs: record release notes');

  const scripts = path.join(f.dir, '.aai/scripts');
  fs.mkdirSync(scripts, { recursive: true });
  fs.writeFileSync(path.join(scripts, 'azure-squash-42.mjs'), 'export {};\n');
  commitAll(f.dir, 'Merged PR 42: feat: shipped');
  fs.writeFileSync(path.join(scripts, 'azure-squash-43.mjs'), 'export {};\n');
  commitAll(f.dir, 'Merged PR 43: feat: retain audit subjects');
  f.publishBase();

  const result = f.invoke();
  assert.equal(result.status, 0, finishText(result));
  assertAzureTag(f);
});

test('TEST-5402 Azure release requests exact-head squash completion without policy bypass', () => {
  const f = makeAzureFixture();
  f.publishBase();
  const result = f.invoke();
  assert.equal(result.status, 0, finishText(result));
  assert.equal(creations(f).length, 1);
  assert.equal(completions(f).length, 1);
  assert.deepEqual(completions(f)[0].body.lastMergeSourceCommit, f.state().pr.lastMergeSourceCommit);
  assertAzureTag(f);
  for (const mode of ['head', 'policy', 'duplicate', 'wrong-merge']) {
    const denied = makeAzureFixture(mode);
    denied.publishBase();
    const rejected = denied.invoke();
    assert.notEqual(rejected.status, 0, `${mode}: ${finishText(rejected)}`);
    denied.assertNoTag();
    assert.equal(completions(denied).length, ['policy', 'wrong-merge'].includes(mode) ? 1 : 0, mode);
    if (mode === 'policy') assert.match(finishText(rejected), /merge-policy/i);
    if (mode === 'wrong-merge') assert.match(finishText(rejected), /merge-identity/i);
    if (mode === 'duplicate') {
      assert.equal(creations(denied).length, 0);
      const skips = denied.state().calls.filter(({ args }) => args.includes('--skip')).map(({ args }) => args[args.indexOf('--skip') + 1]);
      assert.deepEqual(skips, ['0', '100']);
    }
  }
  const delayed = makeAzureFixture('delayed');
  delayed.publishBase();
  const pending = delayed.invoke();
  assert.notEqual(pending.status, 0, finishText(pending));
  assert.match(pending.stderr, /PENDING: pr-head/);
  delayed.assertNoTag();
  const resumed = delayed.invoke();
  assert.equal(resumed.status, 0, finishText(resumed));
  assert.equal(creations(delayed).length, 1, 'a PR hidden from list after creation was not duplicated');
  assertAzureTag(delayed);

  const rewritten = makeAzureFixture();
  rewritten.publishBase();
  const unrelated = path.join(rewritten.server, 'unrelated');
  git(rewritten.server, 'init', '-q', '--bare', '-b', 'main', unrelated);
  git(rewritten.dir, 'push', '-q', unrelated, 'main');
  git(rewritten.dir, 'config', `url.file://${unrelated}.insteadOf`, AZ_REPO);
  const effectiveFetch = git(rewritten.dir, 'remote', 'get-url', 'origin').trim();
  assert.equal(effectiveFetch, `file://${unrelated}`);
  assert.equal(git(rewritten.dir, 'remote', 'get-url', '--push', 'origin').trim(), effectiveFetch);
  const checkoutBefore = snapshot(rewritten.dir);
  const intendedBefore = rewritten.refs();
  const unrelatedBefore = git(unrelated, 'show-ref', '--head', '--dereference');
  const refusedRewrite = rewritten.invoke();
  assert.notEqual(refusedRewrite.status, 0, finishText(refusedRewrite));
  assert.match(refusedRewrite.stderr, /REFUSED: identity.*one origin fetch URL and push URL/);
  assert.equal(snapshot(rewritten.dir), checkoutBefore, 'no local branch or tag mutation');
  assert.equal(rewritten.refs(), intendedBefore);
  assert.equal(git(unrelated, 'show-ref', '--head', '--dereference'), unrelatedBefore, 'no unintended branch or tag publication');
  assert.equal(rewritten.state().calls.some(({ args }) => args.includes('pr') || args.includes('invoke') || args[0] === 'rest'), false, 'identity refusal precedes hosted mutation');

  const divergent = makeAzureFixture();
  divergent.publishBase();
  const other = path.join(divergent.server, 'other');
  git(divergent.server, 'init', '-q', '--bare', '-b', 'main', other);
  git(divergent.dir, 'remote', 'set-url', '--push', 'origin', other);
  const before = divergent.refs();
  const resultWithPushUrl = divergent.invoke();
  assert.notEqual(resultWithPushUrl.status, 0, finishText(resultWithPushUrl));
  assert.match(resultWithPushUrl.stderr, /REFUSED: identity.*one origin fetch URL and push URL/);
  assert.equal(divergent.refs(), before);
  assert.equal(git(other, 'for-each-ref', '--format=%(refname)'), '');
  assert.equal(divergent.state().calls.some(({ args }) => args.includes('pr') || args.includes('invoke') || args[0] === 'rest'), false);
});

test('TEST-5403 Azure checks a relative submodule URL against the release tree before publishing', () => {
  const f = makeAzureFixture();
  const sub = moduleCommit(f, 'module');
  addPin(f.dir, 'vendor/module', '../module', sub.pin);
  f.publishBase();
  // Dirty caller configuration does not influence the immutable gate.
  git(f.dir, 'config', '--file', '.gitmodules', 'submodule.vendor/module.url', '../caller-only');
  const result = f.invoke();
  assert.equal(result.status, 0, finishText(result));
  assertAzureTag(f);
  assert.equal(git(f.dir, 'config', '--file', '.gitmodules', 'submodule.vendor/module.url').trim(), '../caller-only');
});

test('TEST-5404 an unavailable or unconfigured pin, including a nested pin, leaves the Azure tag absent', () => {
  for (const mode of ['unpublished', 'unconfigured', 'nested']) {
    const f = makeAzureFixture();
    const sub = moduleCommit(f, 'module', { publish: mode === 'unconfigured' });
    let missing = sub.pin;
    if (mode === 'nested') {
      const nested = moduleCommit(f, 'nested', { publish: false });
      missing = nested.pin;
      addPin(sub.repo, 'child', '../nested', missing);
      git(sub.repo, 'push', '-q', sub.bare, 'main');
      sub.pin = git(sub.repo, 'rev-parse', 'HEAD').trim();
    }
    addPin(f.dir, 'vendor/module', mode === 'unconfigured' ? null : '../module', sub.pin);
    f.publishBase();
    const result = f.invoke();
    assert.notEqual(result.status, 0, `${mode}: ${finishText(result)}`);
    assert.ok(finishText(result).includes(mode === 'nested' ? 'child' : 'vendor/module'), finishText(result));
    assert.ok(finishText(result).includes(missing), finishText(result));
    f.assertNoTag();
    assert.equal(git(f.dir, 'tag', '--list', 'v9'), '', 'a missing pin also prevents local tag creation');
  }
});

test('TEST-5405 Azure resumes after merge or tag publication and preserves conflicting tags', () => {
  for (const [stop, conflict] of [['merged', null], ['merged', 'commit'], ['merged', 'notes'], ['verified', null]]) {
    const f = makeAzureFixture();
    f.publishBase();
    const interrupted = f.invoke(['--confirm'], { AAI_RELEASE_TEST_STOP_AFTER: stop });
    assert.notEqual(interrupted.status, 0, finishText(interrupted));
    assert.ok(interrupted.stderr.includes(`Test interruption after ${stop}`), finishText(interrupted));
    const tagBefore = stop === 'verified' ? git(f.bare, 'rev-parse', AZ_TAG).trim() : null;
    if (tagBefore) assertAzureTag(f);
    else f.assertNoTag();
    const nonRelease = git(f.dir, 'rev-parse', 'HEAD').trim();
    const target = conflict === 'notes' ? f.state().pr.lastMergeCommit.commitId : nonRelease;
    if (conflict) git(f.bare, 'tag', '-a', 'v9', '-m', 'different release', target);
    const conflictingTag = conflict ? git(f.bare, 'rev-parse', AZ_TAG).trim() : null;
    const resumed = f.invoke();
    if (conflict) {
      assert.notEqual(resumed.status, 0, finishText(resumed));
      assert.match(finishText(resumed), /tag-mismatch/i);
      assert.equal(git(f.bare, 'rev-parse', AZ_TAG).trim(), conflictingTag);
    } else {
      assert.equal(resumed.status, 0, finishText(resumed));
      assertAzureTag(f);
      if (tagBefore) assert.equal(git(f.bare, 'rev-parse', AZ_TAG).trim(), tagBefore);
    }
    assert.equal(creations(f).length, 1);
    assert.equal(completions(f).length, 1);
  }
});

// B-02: exercise the release adapter's Windows launcher, without a Windows host.
function windowsAzureRelease({ project = 'My Project', name = 'répo space', repositories } = {}) {
  const webUrl = `https://dev.azure.com/acme/${encodeURIComponent(project)}/_git/${encodeURIComponent(name)}`;
  const cwd = fixture({ origin: webUrl });
  const repository = { id: '11111111-1111-1111-1111-111111111111', name, webUrl, remoteUrl: webUrl,
    sshUrl: `acme@vs-ssh.visualstudio.com:v3/acme/${encodeURIComponent(project)}/${encodeURIComponent(name)}`,
    project: { id: '22222222-2222-2222-2222-222222222222', name: project } };
  const calls = [];
  let page = () => [];
  const release = A.createAdapter('azure', { cwd, hostPlatform: 'win32', runner(cmd, argv, options) {
    assert.equal(cmd, process.env.ComSpec || 'cmd.exe');
    assert.deepEqual(argv.slice(0, 4), ['/d', '/s', '/c', 'az']);
    const args = argv.slice(4);
    assert.equal(A.azSpawnSpec(args, 'win32').refused, undefined);
    assert.equal(options.env.NoDefaultCurrentDirectoryInExePath, '1');
    assert.equal(options.env.AZURE_EXTENSION_USE_DYNAMIC_INSTALL, 'no');
    calls.push(args);
    let value;
    if (args[0] === 'devops') {
      assert.deepEqual(args, ['devops', 'invoke', '--area', 'git', '--resource', 'repositories',
        '--org', 'https://dev.azure.com/acme', '--api-version', '7.1', '--http-method', 'GET', '--output', 'json']);
      value = { value: repositories ? repositories(repository) : [
        { ...repository, name: 'other', webUrl: webUrl + '-other' }, repository] };
    } else if (args[1] === 'show') value = repository;
    else {
      assert.equal(args[args.indexOf('--repository') + 1], repository.id);
      assert.equal(args[args.indexOf('--project') + 1], repository.project.id);
      value = page(args);
    }
    return { status: 0, stdout: JSON.stringify(value) };
  } }).release;
  return { release, repository, calls, setPage: (fn) => { page = fn; } };
}

test('B-02 TEST-5402 Windows Azure release resolves spaces and Unicode to one origin-bound UUID pair', () => {
  for (const names of [{}, { project: 'Projekt č', name: 'repo' }, { project: 'Project', name: 'Repo space' },
    { project: '-Project', name: 'repo' }, { project: 'Project', name: '-Repo' }]) {
    const f = windowsAzureRelease(names);
    const result = f.release.repoView();
    assert.equal(result.status, 0, result.stderr || result.error?.message);
    assert.equal(JSON.parse(result.stdout).repositoryId, f.repository.id);
    assert.equal(f.calls[0][0], 'devops');
    assert.equal(f.release.repoView().status, 0);
    assert.equal(f.calls.length, 1, 'cached binding must retain the resolved UUID pair');
  }
  for (const repositories of [() => [], (r) => [r, { ...r, id: '33333333-3333-3333-3333-333333333333' }],
    (r) => [{ ...r, id: 'invalid' }], (r) => [{ ...r, webUrl: 'https://dev.azure.com/other/My%20Project/_git/repo' }]]) {
    const f = windowsAzureRelease({ repositories });
    assert.equal(f.release.repoView().status, 1, 'absent, ambiguous or invalid identities must fail closed');
    assert.equal(f.calls.length, 1);
  }
});

test('B-02 TEST-5402 Windows Azure release plus-sign lookup and cleanup retain exact paginated branch filtering', () => {
  const f = windowsAzureRelease({ project: 'Project', name: 'repo' });
  assert.equal(f.release.repoView().status, 0);
  const pull = (n, head, base) => ({ pullRequestId: n, status: 'active', repository: f.repository,
    sourceRefName: `refs/heads/${head}`, targetRefName: `refs/heads/${base}` });
  for (const query of [{ head: 'chore/release-v9+patch' }, { base: 'release+support' }]) {
    const filterFlag = query.head ? '--source-branch' : '--target-branch';
    f.setPage((args) => {
      assert.equal(args.includes(filterFlag), false, 'unsafe branch must stay outside CLI argv');
      const skip = Number(args[args.indexOf('--skip') + 1]);
      return skip === 0 ? Array.from({ length: 100 }, (_, i) => pull(i + 1, 'other', 'main'))
        : [pull(101, query.head || 'dependent', query.base || 'main'), pull(102, 'unrelated', 'unrelated')];
    });
    const result = f.release.prList({ ...query, state: 'open' });
    assert.equal(result.status, 0, result.stderr || result.error?.message);
    assert.deepEqual(JSON.parse(result.stdout).map((pr) => pr.number), [101]);
  }
  f.setPage(() => [pull(1, 'safe/branch', 'main')]);
  assert.equal(f.release.prList({ head: 'safe/branch', state: 'open' }).status, 0);
  assert.equal(f.calls.at(-1).includes('--source-branch'), true, 'safe filters should stay server-side');
});

// ---- azure-release-merge-subject (GitHub issue #635): Azure merge-commit subjects and the --since audit baseline ----
const shipped = (dir, name) => {
  const scripts = path.join(dir, '.aai/scripts');
  fs.mkdirSync(scripts, { recursive: true });
  fs.writeFileSync(path.join(scripts, `${name}.mjs`), `export const ${name.replace(/\W/g, '_')} = 1;\n`);
};
const addNotes = (dir, heading) => fs.appendFileSync(path.join(dir, 'CHANGELOG.md'), `\n## [unreleased] — ${heading}\n\nNotes.\n`);
// mergeBranch: one shipped commit on a side branch, merged with --no-ff under the given subject.
function mergeBranch(dir, branch, file, commitSubject, mergeSubject) {
  git(dir, 'checkout', '-q', '-b', branch);
  shipped(dir, file);
  commitAll(dir, commitSubject);
  git(dir, 'checkout', '-q', 'main');
  git(dir, 'merge', '-q', '--no-ff', branch, '-m', mergeSubject);
}
const headSha = (dir) => git(dir, 'rev-parse', 'HEAD').trim();
// spec-azure-pr-write-transport D4: an in-process double of the Azure CLI's location choice. `devops invoke --resource
// pullRequests` lands on the project-level location, which serves GET only; `az rest` writes only to the bound
// repository-scoped Pull Requests URL with the Azure DevOps token resource.
function azureLocationDouble({ repository, pr, calls, platform }) {
  return (cmd, argv, options) => {
    const args = platform === 'win32' ? argv.slice(4) : argv;
    if (platform === 'win32') {
      assert.equal(cmd, process.env.ComSpec || 'cmd.exe');
      assert.deepEqual(argv.slice(0, 4), ['/d', '/s', '/c', 'az']);
      assert.equal(A.azSpawnSpec(args, 'win32').refused, undefined, `win32 launcher refused ${JSON.stringify(args)}`);
    } else assert.equal(cmd, 'az');
    const value = (flag) => args.includes(flag) ? args[args.indexOf(flag) + 1] : undefined;
    const bodyArg = value('--body');
    const body = bodyArg?.startsWith('@') ? JSON.parse(fs.readFileSync(path.join(options.cwd, bodyArg.slice(1)), 'utf8')) : null;
    calls.push({ args, body });
    const refuse = (method) => ({ status: 1, stdout: '', stderr: `ERROR: The requested resource does not support http method '${method}'.\n` });
    if (args[0] === 'repos' && args[1] === 'show') return { status: 0, stdout: JSON.stringify(repository) };
    if (args[0] === 'devops' && args[1] === 'invoke') {
      const method = String(value('--http-method') ?? 'GET').toUpperCase();
      if (String(value('--resource')).toLowerCase() === 'pullrequests' && method !== 'GET') return refuse(method);
      return { status: 0, stdout: JSON.stringify(pr) };
    }
    if (args[0] === 'rest') {
      const method = String(value('--method')).toUpperCase();
      const url = String(value('--url'));
      if (/\/_apis\/git\/pullrequests(?:\/|$)/i.test(url) && method !== 'GET') return refuse(method);
      const pulls = `https://dev.azure.com/acme/${repository.project.id}/_apis/git/repositories/${repository.id}/pullrequests`;
      const scoped = (method === 'POST' && url === pulls) || (method === 'PATCH' && url === `${pulls}/${pr.pullRequestId}`);
      if (scoped && value('--resource') === AZ_DEVOPS_RESOURCE && value('--url-parameters') === 'api-version=7.1') {
        return { status: 0, stdout: JSON.stringify({ ...pr, ...body }) };
      }
      return { status: 1, stdout: '', stderr: 'ERROR: unexpected az rest request\n' };
    }
    return { status: 1, stdout: '', stderr: 'ERROR: unexpected az call\n' };
  };
}

test('TEST-6590 the Azure release writes reach the repository-scoped Pull Requests URL through az rest, head-bound, on both launchers', () => {
  for (const platform of ['linux', 'win32']) {
    const webUrl = 'https://dev.azure.com/acme/proj/_git/repo';
    const cwd = fixture({ origin: webUrl });
    const repository = { id: AZ_REPO_ID, name: 'repo', webUrl, remoteUrl: webUrl, project: { id: AZ_PROJECT_ID, name: 'proj' } };
    const pr = { pullRequestId: 7, status: 'active', title: 'chore(release): v9', description: '', isDraft: false,
      sourceRefName: AZ_BRANCH, targetRefName: 'refs/heads/main', repository: { id: AZ_REPO_ID, project: { id: AZ_PROJECT_ID } } };
    const calls = [];
    const release = A.createAdapter('azure', { cwd, hostPlatform: platform, runner: azureLocationDouble({ repository, pr, calls, platform }) }).release;
    assert.equal(release.repoView().status, 0, platform);
    const bodyFile = path.join(scratch('azure-write-body'), 'body.md');
    fs.writeFileSync(bodyFile, 'Release notes\n');
    const created = release.prCreate({ base: 'main', head: 'chore/release-v9', title: 'chore(release): v9', bodyFile });
    assert.equal(created.status, 0, `${platform} create: ${created.stderr}`);
    assert.equal(created.stdout, 'https://dev.azure.com/acme/proj/_git/repo/pullrequest/7');
    const edited = release.prEdit({ n: 7, bodyFile });
    assert.equal(edited.status, 0, `${platform} edit: ${edited.stderr}`);
    const head = 'a'.repeat(40);
    const merged = release.prMerge({ n: 7, head });
    assert.equal(merged.status, 0, `${platform} merge: ${merged.stderr}`);
    const pulls = `https://dev.azure.com/acme/${AZ_PROJECT_ID}/_apis/git/repositories/${AZ_REPO_ID}/pullrequests`;
    const argv = (method, url) => ['rest', '--method', method, '--url', url, '--url-parameters', 'api-version=7.1',
      '--resource', AZ_DEVOPS_RESOURCE, '--headers', 'Content-Type=application/json', '--body', '@request.json', '--output', 'json'];
    const writes = calls.filter(({ args }) => args[0] === 'rest');
    assert.deepEqual(writes.map(({ args }) => args), [argv('post', pulls), argv('patch', `${pulls}/7`), argv('patch', `${pulls}/7`)], platform);
    assert.deepEqual(writes[0].body, { sourceRefName: AZ_BRANCH, targetRefName: 'refs/heads/main', title: 'chore(release): v9', description: 'Release notes\n' });
    assert.deepEqual(writes[1].body, { description: 'Release notes\n' });
    assert.deepEqual(writes[2].body, { status: 'completed', lastMergeSourceCommit: { commitId: head },
      completionOptions: { mergeStrategy: 'squash', bypassPolicy: false, deleteSourceBranch: false } });
    assert.equal(calls.some(({ args }) => args[0] === 'devops'), false, `${platform}: a write went through devops invoke`);
    const spawned = calls.length;
    for (const n of [0, -1, 1.5, '7', null, undefined, Number.MAX_SAFE_INTEGER + 1]) {
      assert.notEqual(release.prEdit({ n, bodyFile }).status, 0, `${platform} prEdit n=${String(n)}`);
      assert.notEqual(release.prMerge({ n, head }).status, 0, `${platform} prMerge n=${String(n)}`);
    }
    assert.equal(calls.length, spawned, `${platform}: an invalid PR id reached the CLI`);
  }
});

test('TEST-6591 a confirmed Azure release creates and completes its PR through az rest on repository-scoped URLs, bound to the branch head', () => {
  const f = makeAzureFixture();
  f.publishBase();
  const result = f.invoke();
  assert.equal(result.status, 0, finishText(result));
  const { calls, pr } = f.state();
  const value = (args, flag) => args[args.indexOf(flag) + 1];
  const pulls = `${AZ_ORG}/${AZ_PROJECT_ID}/_apis/git/repositories/${AZ_REPO_ID}/pullrequests`;
  const writes = calls.filter(({ body }) => body);
  assert.ok(writes.length >= 2, JSON.stringify(calls.map(({ args }) => args.slice(0, 3))));
  for (const { args } of writes) {
    assert.equal(args[0], 'rest', `a write left az rest: ${JSON.stringify(args)}`);
    assert.equal(value(args, '--resource'), AZ_DEVOPS_RESOURCE);
  }
  assert.deepEqual(creations(f).map(({ args }) => [value(args, '--method'), value(args, '--url')]), [['post', pulls]]);
  const [complete] = completions(f);
  assert.equal(completions(f).length, 1);
  assert.deepEqual([value(complete.args, '--method'), value(complete.args, '--url')], ['patch', `${pulls}/1`]);
  assert.equal(complete.body.lastMergeSourceCommit.commitId, pr.lastMergeSourceCommit.commitId);
  assert.equal(git(f.bare, 'rev-parse', `${pr.lastMergeCommit.commitId}^{tree}`).trim(),
    git(f.bare, 'rev-parse', `${complete.body.lastMergeSourceCommit.commitId}^{tree}`).trim(), 'the squash carries the bound head tree');
  for (const { args } of calls.filter(({ args }) => args[0] === 'devops')) assert.equal(value(args, '--http-method'), 'GET');
  assertAzureTag(f);

  // Only an `az devops login` token: the reads pass, the write refuses after the push and names az login; a resume finishes.
  const signedOut = makeAzureFixture('unauthenticated');
  signedOut.publishBase();
  const refused = signedOut.invoke();
  assert.equal(refused.status, 20, finishText(refused));
  assert.match(refused.stderr, /^REFUSED: azure-command — az rest --method post did not succeed; check az login, the Azure DevOps CLI extension and repository access$/m);
  assert.equal(signedOut.state().pr, undefined);
  assert.equal(completions(signedOut).length, 0);
  signedOut.assertNoTag();
  fs.writeFileSync(path.join(signedOut.bin, 'state.json'), JSON.stringify({ ...signedOut.state(), mode: 'clean' }));
  const resumed = signedOut.invoke();
  assert.equal(resumed.status, 0, finishText(resumed));
  assert.equal(completions(signedOut).length, 1);
  assertAzureTag(signedOut);
});

const hasBranch = (dir, ref) => spawnSync('git', ['rev-parse', '-q', '--verify', ref], { cwd: dir }).status === 0;
const plan = (dir, extra = []) => cli(['--launcher', 'sh', '--version', 'v9', '--no-remote', ...extra], { cwd: dir });
const localCut = (dir, extra = []) => cli(['--launcher', 'sh', '--version', 'v9', '--confirm', '--no-remote', ...extra], { cwd: dir });

test('TEST-5411 Azure plan attributes a "Merge pull request N from src into target" merge commit and a Merged PR squash to their PRs', () => {
  const f = makeAzureFixture();
  addNotes(f.dir, 'Azure merge-commit work (#7, #8)');
  commitAll(f.dir, 'docs: record release notes');
  mergeBranch(f.dir, 'feature/x', 'azure-merge-7', 'feat: unnumbered work on the branch', 'Merge pull request 7 from feature/x into main');
  shipped(f.dir, 'azure-squash-8');
  commitAll(f.dir, 'Merged PR 8: feat: squash');
  f.publishBase();
  const result = f.invoke(['--dry-run']);
  assert.equal(result.status, 0, finishText(result));
  assert.doesNotMatch(result.stdout, /NAMED|unnumbered work/, result.stdout);
  assert.match(result.stdout, /- none — ready to cut with --confirm/);
  assert.equal(f.log('gh'), '');
});

test('TEST-5412 off Azure the hashless merge subject stays unnumbered and GitHub "Merge pull request #N from" still yields N', () => {
  const dir = fixture();
  mergeBranch(dir, 'feature/x', 'hidden-7', 'feat: hidden work', 'Merge pull request 7 from feature/x into main');
  mergeBranch(dir, 'feature/y', 'github-9', 'feat: github work', 'Merge pull request #9 from owner/feature-y');
  const notes = path.join(scratch('notes'), 'notes.md');
  fs.writeFileSync(notes, '## [v9] — thing (#7, #9)\n');
  const r = spawnSync(process.execPath, [FINISH, '--root', dir, '--audit', notes], { cwd: dir, encoding: 'utf8', env: HOST_FREE() });
  assert.equal(r.status, 0, r.stderr);
  const missing = lines(r.stdout);
  assert.equal(missing.length, 1, r.stdout);
  assert.match(missing[0], /feat: hidden work \(no PR number/);
  assert.doesNotMatch(r.stdout, /github work|#9/);
});

test('TEST-5413 --since narrows a first-release audit for the plan and the local cut; a newer release tag still bounds it', () => {
  const dir = fixture();
  shipped(dir, 'legacy');
  commitAll(dir, 'feat: legacy work');
  const baseline = headSha(dir);
  git(dir, 'tag', 'aai-adopt');
  shipped(dir, 'fresh');
  addNotes(dir, 'fresh work (#12)');
  commitAll(dir, 'feat: fresh work (#12)');

  const without = plan(dir);
  assert.equal(without.status, 0, without.stderr);
  assert.match(without.stdout, /NAMED \(not blocking\): 1 PR/);
  assert.match(without.stdout, /feat: legacy work/);
  const narrowed = plan(dir, ['--since', 'aai-adopt']);
  assert.equal(narrowed.status, 0, narrowed.stderr);
  assert.doesNotMatch(narrowed.stdout, /NAMED|legacy work/);
  assert.match(narrowed.stdout, /- none — ready to cut with --confirm/);
  assert.match(narrowed.stdout, new RegExp(`audit baseline: aai-adopt \\(${baseline.slice(0, 12)}`));

  const refused = localCut(dir);
  assert.equal(refused.status, 20, refused.stdout + refused.stderr);
  assert.match(refused.stderr, /REFUSED: missing-notes — .*feat: legacy work/);
  assert.equal(hasBranch(dir, 'refs/heads/chore/release-v9'), false);
  const cut = localCut(dir, ['--since', baseline]);
  assert.equal(cut.status, 0, cut.stdout + cut.stderr);
  assert.equal(hasBranch(dir, 'refs/heads/chore/release-v9'), true);

  // A baseline older than the previous release tag never widens the audit past that tag.
  const tagged = fixture();
  shipped(tagged, 'old');
  commitAll(tagged, 'feat: before the baseline');
  git(tagged, 'tag', 'aai-adopt');
  shipped(tagged, 'pretag');
  commitAll(tagged, 'feat: released before v1');
  git(tagged, 'tag', 'v1');
  shipped(tagged, 'after');
  addNotes(tagged, 'after v1 (#21)');
  commitAll(tagged, 'feat: after v1 (#21)');
  const bounded = plan(tagged, ['--since', 'aai-adopt']);
  assert.equal(bounded.status, 0, bounded.stderr);
  assert.doesNotMatch(bounded.stdout, /NAMED|released before v1|before the baseline/);
});

test('TEST-5414 an unresolvable or unrelated --since refuses loudly and the local cut creates no release branch', () => {
  const dir = fixture();
  shipped(dir, 'work');
  addNotes(dir, 'work (#3)');
  commitAll(dir, 'feat: work (#3)');
  git(dir, 'checkout', '-q', '--orphan', 'unrelated');
  commitAll(dir, 'chore: unrelated root');
  git(dir, 'checkout', '-q', 'main');

  for (const run of [plan, localCut]) {
    const missing = run(dir, ['--since', 'no-such-ref']);
    assert.equal(missing.status, 20, missing.stdout + missing.stderr);
    assert.match(missing.stderr, /REFUSED: since — Baseline no-such-ref does not resolve to a commit/);
    const foreign = run(dir, ['--since', 'unrelated']);
    assert.equal(foreign.status, 20, foreign.stdout + foreign.stderr);
    assert.match(foreign.stderr, /REFUSED: since — Baseline unrelated is not an ancestor of the release base/);
  }
  assert.equal(hasBranch(dir, 'refs/heads/chore/release-v9'), false);
});

test('TEST-5415 an Azure remote confirm journals the --since baseline; resume reuses it on a re-cut and refuses a different one', () => {
  const f = makeAzureFixture();
  shipped(f.dir, 'legacy');
  commitAll(f.dir, 'feat: legacy work');
  const baseline = headSha(f.dir);
  shipped(f.dir, 'fresh');
  addNotes(f.dir, 'fresh work (#12)');
  commitAll(f.dir, 'Merged PR 12: feat: fresh work');
  f.publishBase();

  // Before a journal exists the printed Resume line carries the operator's --since verbatim.
  const early = f.invoke(['--confirm', '--since', 'no-such-ref']);
  assert.equal(early.status, 20, finishText(early));
  assert.match(early.stderr, /^Resume: .* --confirm --since no-such-ref$/m);

  const stopped = f.invoke(['--confirm', '--since', baseline], { AAI_RELEASE_TEST_STOP_AFTER: 'pushed' });
  assert.equal(stopped.status, 20, finishText(stopped));
  assert.match(stopped.stderr, /REFUSED: interrupted/);
  assert.match(stopped.stderr, new RegExp(`^Resume: .* --confirm --since ${baseline}$`, 'm'));
  const journals = path.join(f.dir, '.git/aai/releases');
  const journal = JSON.parse(fs.readFileSync(path.join(journals, fs.readdirSync(journals).find((n) => n.endsWith('.json'))), 'utf8'));
  assert.equal(journal.since, baseline);

  const other = f.invoke(['--confirm', '--since', `${baseline}~1`]);
  assert.equal(other.status, 20, finishText(other));
  assert.match(other.stderr, /REFUSED: identity — .*baseline/i);
  // Once journaled, the Resume line names the journaled baseline, not the differing one just passed.
  assert.match(other.stderr, new RegExp(`^Resume: .* --confirm --since ${baseline}$`, 'm'));

  // Move the base so the resume re-cuts and re-audits: only the journaled baseline keeps legacy work out of the audit.
  shipped(f.dir, 'later');
  addNotes(f.dir, 'later work (#13)');
  commitAll(f.dir, 'Merged PR 13: feat: later work');
  git(f.dir, 'push', '-q', f.bare, 'main');
  const resumed = f.invoke(['--confirm']);
  assert.equal(resumed.status, 0, finishText(resumed));
  assertAzureTag(f);
});

test('TEST-5416 --since and -Since parse in every launcher spelling, refuse a missing value, appear in the usage and reach plan, check and finish', async () => {
  for (const argv of [['--since', 'abc'], ['--since=abc']]) assert.equal(parse(['--launcher', 'sh', ...argv]).since, 'abc', argv.join(' '));
  for (const argv of [['-Since', 'abc'], ['-since:abc'], ['-SINCE', 'abc'], ['-Since:', 'abc'], ['--since', 'abc']]) assert.equal(parse(['--launcher', 'ps1', ...argv]).since, 'abc', argv.join(' '));
  for (const argv of [['--since'], ['--since', '--confirm'], ['--since=']]) {
    const o = parse(['--launcher', 'sh', ...argv]);
    assert.equal(o.code, 1, argv.join(' '));
    assert.match(o.error[0], /--since needs a value/);
  }
  assert.match(M.usage('sh').join('\n'), /^  --since <ref> audits only commits after <ref>/m);
  assert.match(M.usage('ps1').join('\n'), /^  -Since <ref> audits only commits after <ref>/m);

  const remote = mk();
  assert.equal(await run(['--launcher', 'sh', '--version', 'v9', '--confirm', '--since', 'abc'], remote.deps), 0);
  assert.deepEqual(remote.log.finish[0].slice(1), ['--root', '/repo', '--version', 'v9', '--confirm', '--since', 'abc']);
  const planned = mk();
  await run(['--launcher', 'sh', '--version', 'v9', '--since', 'abc'], planned.deps);
  assert.deepEqual(planned.log.cut[0].slice(-2), ['--since', 'abc']);
  const local = mk();
  await run(['--launcher', 'sh', '--version', 'v9', '--confirm', '--no-remote', '--since', 'abc'], local.deps);
  assert.equal(local.log.cut[0][0], 'check');
  assert.deepEqual(local.log.cut[0].slice(-2), ['--since', 'abc']);
  const none = mk();
  await run(['--launcher', 'sh', '--version', 'v9', '--confirm'], none.deps);
  assert.ok(!none.log.finish[0].includes('--since'), 'no baseline flag without --since');
});

// ---- TEST-6450..6458: release promotion to a configurable target branch (docs/specs/SPEC-0353-spec-release-promote-target.md) ----
// The Azure fixture releases into main; promotion targets a second branch on the same scratch bare remotes.
const PROMO_CONFIG = (lines) => lines.join('\n') + '\n';
function promotionFixture({ config = ['promote: on', 'promote_target: master'], module = false, plain = false, target = 'ff' } = {}) {
  const f = makeAzureFixture();
  let sub = null;
  if (module) {
    sub = moduleCommit(f, 'module');
    const old = sub.pin;
    fs.writeFileSync(path.join(sub.repo, 'NEXT.md'), 'next\n');
    commitAll(sub.repo, 'feat: next');
    git(sub.repo, 'push', '-q', sub.bare, 'main');
    sub.pin = git(sub.repo, 'rev-parse', 'HEAD').trim();
    git(sub.bare, 'update-ref', 'refs/heads/master', old);
    addPin(f.dir, 'vendor/module', '../module', sub.pin);
  }
  if (plain) {
    const p = moduleCommit(f, 'plain');
    addPin(f.dir, 'vendor/plain', '../plain', p.pin);
  }
  f.publishBase();
  const base = git(f.bare, 'rev-parse', 'refs/heads/main').trim();
  if (target !== 'absent') git(f.bare, 'update-ref', 'refs/heads/master', base);
  if (target === 'merge' || target === 'conflict') {
    const side = path.join(scratch('side'), 'side');
    git(f.server, 'clone', '-q', '-b', 'master', f.bare, side);
    git(side, 'config', 'user.email', 'fixture@example.invalid'); git(side, 'config', 'user.name', 'fixture');
    if (target === 'merge') fs.writeFileSync(path.join(side, 'HOTFIX.md'), 'hotfix on master\n');
    else fs.writeFileSync(path.join(side, 'CHANGELOG.md'), '# Changelog\n\nmaster-only rewrite\n');
    commitAll(side, 'fix: master only');
    git(side, 'push', '-q', 'origin', 'master');
  }
  if (config) {
    fs.mkdirSync(path.join(f.dir, 'docs/ai'), { recursive: true });
    fs.writeFileSync(path.join(f.dir, 'docs/ai/release-config.yaml'), PROMO_CONFIG(config));
  }
  return { ...f, sub };
}
const promoRef = (bare, ref = 'refs/heads/master') => spawnSync('git', ['rev-parse', '-q', '--verify', ref], { cwd: bare, encoding: 'utf8' }).stdout.trim();
const azureMerge = (f) => f.state().pr.lastMergeCommit.commitId;

test('TEST-6450 promotion absent or off leaves the dry-run and the Azure finish unchanged', () => {
  for (const config of [null, ['promote: off', 'promote_target: master']]) {
    const plainRun = makeAzureFixture();
    plainRun.publishBase();
    git(plainRun.bare, 'update-ref', 'refs/heads/master', git(plainRun.bare, 'rev-parse', 'refs/heads/main').trim());
    const baseline = plainRun.invoke(['--dry-run']);
    const f = promotionFixture({ config });
    const before = promoRef(f.bare);
    const preview = f.invoke(['--dry-run']);
    assert.equal(preview.status, 0, finishText(preview));
    assert.equal(preview.stdout.replaceAll(f.dir, '<dir>'), baseline.stdout.replaceAll(plainRun.dir, '<dir>'), 'dry-run byte-identical');
    assert.doesNotMatch(preview.stdout, /romotion/);
    const result = f.invoke();
    assert.equal(result.status, 0, finishText(result));
    assert.doesNotMatch(finishText(result), /romot/);
    assert.equal(promoRef(f.bare), before, 'the target branch is never touched');
    assertAzureTag(f);
  }
});

test('TEST-6451 promotion config: defaults, any branch name, and named refusals before any write', () => {
  const cases = [
    [['promote: on', 'promote_target: master', 'colour: blue'], /promotion-config.*unknown key "colour"/],
    [['promote: yes'], /promotion-config.*promote/],
    [['promote: on', 'promote_target: bad..name'], /promotion-config.*bad\.\.name/],
    [['promote: on', 'promote_target: master', 'promote_source: develop'], /promotion-config.*develop.*release base main/],
    [['promote: on', 'promote_target: master', 'promote: on'], /promotion-config.*repeated key "promote"/],
  ];
  for (const [config, cause] of cases) {
    const f = promotionFixture({ config });
    const refs = f.refs();
    const preview = f.invoke(['--dry-run']);
    assert.equal(preview.status, 0, finishText(preview));
    assert.match(preview.stdout, /- Promotion: BLOCKED \(promotion-config/);
    const result = f.invoke();
    assert.equal(result.status, 20, finishText(result));
    assert.match(result.stderr, cause);
    assert.equal(f.refs(), refs, 'no ref written');
    assert.deepEqual(creations(f), []);
    assert.equal(fs.existsSync(path.join(f.dir, '.git/aai/releases')), false, 'no journal');
  }
  const missing = promotionFixture({ target: 'absent' });
  const refs = missing.refs();
  const blocked = missing.invoke(['--dry-run']);
  assert.equal(blocked.status, 0, finishText(blocked));
  assert.match(blocked.stdout, /^- Promotion: BLOCKED \(promotion-target-missing — target branch master does not exist on origin/m);
  assert.doesNotMatch(blocked.stdout, /- Promotion workspace:/);
  const refused = missing.invoke();
  assert.equal(refused.status, 20, finishText(refused));
  assert.match(refused.stderr, /REFUSED: promotion-target-missing — .*master/);
  assert.equal(missing.refs(), refs);
  assert.equal(fs.existsSync(path.join(missing.dir, '.git/aai/releases')), false);
  // Defaults: promote on alone targets main; with main as the release base that is the no-op (TEST-6458).
  const defaults = promotionFixture({ config: ['promote: on'] });
  const dry = defaults.invoke(['--dry-run']);
  assert.match(dry.stdout, /promotion: target main is the release branch — nothing to promote/);
  // Any branch name: develop as the target.
  const develop = promotionFixture({ config: ['promote: on', 'promote_target: develop'], target: 'absent' });
  git(develop.bare, 'update-ref', 'refs/heads/develop', git(develop.bare, 'rev-parse', 'refs/heads/main').trim());
  const ok = develop.invoke();
  assert.equal(ok.status, 0, finishText(ok));
  assert.equal(promoRef(develop.bare, 'refs/heads/develop'), azureMerge(develop));
});

test('TEST-6452 promotion dry-run shows the plan per repository and writes nothing', () => {
  const f = promotionFixture({ module: true, plain: true, target: 'merge' });
  git(f.dir, 'fetch', '-q', f.bare, 'master:refs/remotes/origin/master');
  for (const name of ['module', 'plain']) {
    const at = path.join(f.dir, 'vendor', name);
    fs.rmSync(at, { recursive: true, force: true });
    git(f.dir, 'clone', '-q', path.join(f.server, name), at);
  }
  git(path.join(f.dir, 'vendor/module'), 'checkout', '-q', f.sub.pin);
  const before = snapshot(f.dir);
  const refs = f.refs();
  const fetchHead = fs.existsSync(path.join(f.dir, '.git/FETCH_HEAD')) ? fs.readFileSync(path.join(f.dir, '.git/FETCH_HEAD'), 'utf8') : '';
  const objects = git(f.dir, 'count-objects', '-v');
  const result = f.invoke(['--dry-run']);
  assert.equal(result.status, 0, finishText(result));
  const out = result.stdout;
  assert.match(out, /^- Promotion: main -> master \(docs\/ai\/release-config\.yaml\)$/m);
  assert.match(out, /^- Promotion workspace: merge \(conflicts checked at --confirm\)$/m);
  assert.match(out, /^- Promotion vendor\/module: fast-forward$/m);
  // vendor/plain has no local origin/master: the preview cannot tell whether its remote lacks the branch (spec-release-promotion-followups D1).
  assert.match(out, /^- Promotion vendor\/plain: unknown until --confirm \(no fetch in preview\)$/m);
  assert.match(out, /^- Promotion push order: vendor\/module, vendor\/plain, workspace$/m);
  assert.match(out, /^- Promotion tag: v9 stays on the release merge and must be reachable from master$/m);
  assert.equal(snapshot(f.dir), before);
  assert.equal(f.refs(), refs);
  assert.equal(fs.existsSync(path.join(f.dir, '.git/FETCH_HEAD')) ? fs.readFileSync(path.join(f.dir, '.git/FETCH_HEAD'), 'utf8') : '', fetchHead);
  assert.equal(git(f.dir, 'count-objects', '-v'), objects);
  // promote_submodules off: the submodule is verify-only and never in the push order.
  fs.writeFileSync(path.join(f.dir, 'docs/ai/release-config.yaml'), PROMO_CONFIG(['promote: on', 'promote_target: master', 'promote_submodules: off']));
  const verifyOnly = f.invoke(['--dry-run']);
  assert.match(verifyOnly.stdout, /^- Promotion vendor\/module: verify only \(fast-forward needed; promote_submodules is off\)$/m);
  assert.match(verifyOnly.stdout, /^- Promotion push order: workspace$/m);
  // Without local objects the mode is unknown, never guessed.
  const bare = promotionFixture({ module: true });
  const unknown = bare.invoke(['--dry-run']);
  assert.match(unknown.stdout, /^- Promotion workspace: unknown until --confirm \(no fetch in preview\)$/m);
  assert.match(unknown.stdout, /^- Promotion vendor\/module: unknown until --confirm \(no fetch in preview\)$/m);
});

test('TEST-6453 promotion fast-forwards, merges with a no-notes line, or refuses a conflict with nothing pushed', async () => {
  const gate = await import(pathToFileURL(path.join(ROOT, '.aai/scripts/release-notes-gate.mjs')).href);
  const ff = promotionFixture();
  const r1 = ff.invoke();
  assert.equal(r1.status, 0, finishText(r1));
  assert.equal(promoRef(ff.bare), azureMerge(ff));
  assert.match(r1.stdout, new RegExp(`^- Promotion workspace: fast-forward master -> ${azureMerge(ff)}$`, 'm'));

  const merge = promotionFixture({ target: 'merge' });
  const hotfix = promoRef(merge.bare);
  const r2 = merge.invoke();
  assert.equal(r2.status, 0, finishText(r2));
  const head = promoRef(merge.bare);
  assert.deepEqual(git(merge.bare, 'rev-list', '--parents', '-n', '1', head).trim().split(' ').slice(1), [hotfix, azureMerge(merge)]);
  const body = git(merge.bare, 'log', '-1', '--format=%B', head);
  assert.match(body, /^chore\(release\): promote v9 to master$/m);
  assert.ok(gate.hasNoNotesReason(body), body);
  assert.match(r2.stdout, new RegExp(`^- Promotion workspace: merge master -> ${head}$`, 'm'));
  assert.equal(git(merge.dir, 'symbolic-ref', 'refs/remotes/origin/HEAD').trim(), 'refs/remotes/origin/main', 'base detection unchanged');

  const conflict = promotionFixture({ target: 'conflict', module: true });
  const masterBefore = promoRef(conflict.bare), subBefore = promoRef(conflict.sub.bare);
  const r3 = conflict.invoke();
  assert.equal(r3.status, 20, finishText(r3));
  assert.match(r3.stderr, /REFUSED: promotion-conflict — .*CHANGELOG\.md/);
  assert.equal(promoRef(conflict.bare), masterBefore);
  assert.equal(promoRef(conflict.sub.bare), subBefore, 'no submodule push before a workspace conflict');
  assertAzureTag(conflict);
});

test('TEST-6454 matching submodules are promoted before the workspace and their pins verified; others are skipped or refused', () => {
  const f = promotionFixture({ module: true, plain: true });
  const log = path.join(f.bin, 'push.log');
  const r = f.invoke(['--confirm'], { AAI_TEST_PUSH_LOG: log });
  assert.equal(r.status, 0, finishText(r));
  assert.equal(promoRef(f.sub.bare), f.sub.pin, 'submodule target fast-forwarded to the pin');
  assert.equal(promoRef(f.bare), azureMerge(f));
  const pushes = fs.readFileSync(log, 'utf8').trim().split('\n').map((l) => JSON.parse(l)).filter((a) => a.some((x) => x.endsWith(':refs/heads/master')));
  assert.deepEqual(pushes.map((a) => a.at(-1).split(':')[0]), [f.sub.pin, azureMerge(f)], 'submodule first, workspace last');
  assert.match(r.stdout, new RegExp(`^- Promotion vendor/module: fast-forward master -> ${f.sub.pin}$`, 'm'));
  assert.match(r.stdout, /^- Promotion vendor\/plain: skipped \(no main\/master branch\)$/m);
  assert.equal(promoRef(path.join(f.server, 'plain')), '', 'a skipped submodule gets no target branch');

  // A pin missing from the submodule's source branch refuses before any push.
  const off = promotionFixture({ module: true });
  git(off.sub.bare, 'update-ref', 'refs/heads/main', promoRef(off.sub.bare));
  const offBefore = [promoRef(off.bare), promoRef(off.sub.bare)];
  const r2 = off.invoke();
  assert.equal(r2.status, 20, finishText(r2));
  assert.match(r2.stderr, /REFUSED: promotion-pin-off-source — .*vendor\/module/);
  assert.deepEqual([promoRef(off.bare), promoRef(off.sub.bare)], offBefore);

  // promote_submodules off: verify only; a pin not on the submodule target refuses with the workspace target unchanged.
  const verifyOnly = promotionFixture({ module: true, config: ['promote: on', 'promote_target: master', 'promote_submodules: off'] });
  const vBefore = [promoRef(verifyOnly.bare), promoRef(verifyOnly.sub.bare)];
  const r3 = verifyOnly.invoke();
  assert.equal(r3.status, 20, finishText(r3));
  assert.match(r3.stderr, /REFUSED: promotion-pin-unreachable — .*vendor\/module/);
  assert.deepEqual([promoRef(verifyOnly.bare), promoRef(verifyOnly.sub.bare)], vBefore);
  git(verifyOnly.sub.bare, 'update-ref', 'refs/heads/master', verifyOnly.sub.pin);
  const r4 = verifyOnly.invoke();
  assert.equal(r4.status, 0, finishText(r4));
  assert.match(r4.stdout, /^- Promotion vendor\/module: up-to-date master$/m);
  assert.equal(promoRef(verifyOnly.bare), azureMerge(verifyOnly));
});

test('TEST-6455 promotion pushes one leased ref at a time, refuses a moved target and resumes after a failed second push', () => {
  const f = promotionFixture({ module: true });
  const log = path.join(f.bin, 'push.log');
  const hook = path.join(f.bare, 'hooks/pre-receive');
  const marker = path.join(f.bin, 'rejected-once');
  fs.writeFileSync(hook, `#!/bin/sh\nwhile read old new ref; do\n  if [ "$ref" = refs/heads/master ] && [ ! -f '${marker}' ]; then : > '${marker}'; echo 'fixture: rejected once' >&2; exit 1; fi\ndone\nexit 0\n`, { mode: 0o755 });
  const failed = f.invoke(['--confirm'], { AAI_TEST_PUSH_LOG: log });
  assert.equal(failed.status, 20, finishText(failed));
  assert.match(failed.stderr, /REFUSED: promotion-push — .*workspace master/);
  assert.match(failed.stderr, /completed: vendor\/module master; pending: workspace master/);
  assert.match(failed.stderr, /^Resume: .*--version v9 --confirm/m);
  assert.equal(promoRef(f.sub.bare), f.sub.pin);
  const resumed = f.invoke(['--confirm'], { AAI_TEST_PUSH_LOG: log });
  assert.equal(resumed.status, 0, finishText(resumed));
  assert.equal(promoRef(f.bare), azureMerge(f));
  assert.match(resumed.stdout, /^- Promotion vendor\/module: up-to-date master$/m);
  const pushes = fs.readFileSync(log, 'utf8').trim().split('\n').map((l) => JSON.parse(l)).filter((a) => a.some((x) => x.endsWith(':refs/heads/master')));
  for (const a of pushes) {
    assert.equal(a.filter((x) => x.includes(':refs/heads/')).length, 1, `one ref per push: ${a}`);
    assert.ok(a.some((x) => /^--force-with-lease=refs\/heads\/master:[0-9a-f]{40}$/.test(x)), `lease on the observed head: ${a}`);
  }
  assert.equal(pushes.filter((a) => a.at(-1) === `${f.sub.pin}:refs/heads/master`).length, 1, 'the submodule ref was pushed once');
  assert.equal(creations(f).length, 1);

  // A target that moves after observation is never overwritten.
  const moved = promotionFixture();
  const base = promoRef(moved.bare);
  const other = git(moved.bare, 'commit-tree', `${base}^{tree}`, '-p', base, '-m', 'fix: pushed by someone else').trim();
  const r = moved.invoke(['--confirm'], { AAI_TEST_MOVE_BEFORE_PUSH: JSON.stringify({ bare: moved.bare, ref: 'refs/heads/master', to: other, marker: path.join(moved.bin, 'moved') }) });
  assert.equal(r.status, 20, finishText(r));
  assert.match(r.stderr, /REFUSED: promotion-push — .*workspace master/);
  assert.equal(promoRef(moved.bare), other, 'the moved target was not overwritten');
  assert.doesNotMatch(finishText(r), /file:\/\/|dev\.azure\.com/, 'refusals never echo a remote URL');
});

test('TEST-6456 a promoted Azure release leaves the tag on the release merge, reachable from the target, and reports it', () => {
  const f = promotionFixture({ target: 'merge' });
  const r = f.invoke();
  assert.equal(r.status, 0, finishText(r));
  assertAzureTag(f);
  const merge = azureMerge(f), head = promoRef(f.bare);
  assert.equal(git(f.bare, 'rev-parse', `${AZ_TAG}^{}`).trim(), merge);
  assert.equal(spawnSync('git', ['merge-base', '--is-ancestor', merge, head], { cwd: f.bare }).status, 0);
  assert.match(r.stdout, /^- Promotion tag: v9 reachable from master$/m);
});

test('TEST-6458 a single-branch project (target equals the release base) is a no-op: nothing to promote, exit 0, no push', () => {
  const f = promotionFixture({ config: ['promote: on', 'promote_target: main'], module: true });
  const subBefore = promoRef(f.sub.bare);
  const line = 'promotion: target main is the release branch — nothing to promote (tag v9 already on it)';
  const dry = f.invoke(['--dry-run']);
  assert.equal(dry.status, 0, finishText(dry));
  assert.ok(dry.stdout.split('\n').includes(line), dry.stdout);
  assert.doesNotMatch(dry.stdout, /- Promotion /);
  const log = path.join(f.bin, 'push.log');
  const r = f.invoke(['--confirm'], { AAI_TEST_PUSH_LOG: log });
  assert.equal(r.status, 0, finishText(r));
  assert.ok(r.stdout.split('\n').includes(line), r.stdout);
  assert.doesNotMatch(r.stdout, /release: promoted/);
  assert.equal(promoRef(f.sub.bare), subBefore, 'submodules are skipped');
  const promoted = fs.readFileSync(log, 'utf8').trim().split('\n').map((l) => JSON.parse(l)).filter((a) => a.some((x) => /^--force-with-lease=refs\/heads\/(main|master):/.test(x)));
  assert.deepEqual(promoted, [], 'no promotion push');
  assertAzureTag(f);
});

// ---- TEST-6459..6460: a submodule pin that only the target branch introduced (docs/specs/SPEC-0355-spec-promo-target-side-pin.md) ----
// The release leaves the pin alone; a hotfix on the workspace master bumps it to `hotfix`, which the merge keeps.
// `where` names the submodule branch that receives the hotfix commit: master (the target) or a third branch.
function targetSidePinFixture({ where = 'master', config } = {}) {
  const f = promotionFixture({ module: true, ...(config ? { config } : {}) });
  git(f.sub.bare, 'update-ref', 'refs/heads/master', f.sub.pin);
  fs.writeFileSync(path.join(f.sub.repo, 'HOTFIX.md'), 'hotfix\n');
  commitAll(f.sub.repo, 'fix: submodule hotfix');
  const hotfix = git(f.sub.repo, 'rev-parse', 'HEAD').trim();
  git(f.sub.repo, 'push', '-q', f.sub.bare, `HEAD:refs/heads/${where}`);
  const side = path.join(scratch('side'), 'side');
  git(f.server, 'clone', '-q', '-b', 'master', f.bare, side);
  git(side, 'config', 'user.email', 'fixture@example.invalid'); git(side, 'config', 'user.name', 'fixture');
  git(side, 'update-index', '--cacheinfo', `160000,${hotfix},vendor/module`);
  git(side, 'commit', '-q', '-m', 'fix: hotfix bumps the module pin');
  git(side, 'push', '-q', 'origin', 'master');
  return { ...f, hotfix };
}
const masterPushes = (log) => (fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').filter(Boolean).map((l) => JSON.parse(l)) : []).filter((a) => a.some((x) => x.endsWith(':refs/heads/master')));

test('TEST-6459 a pin only the target branch introduced is verified on the submodule target, not refused or pushed', () => {
  for (const config of [undefined, ['promote: on', 'promote_target: master', 'promote_submodules: off']]) {
    const f = targetSidePinFixture({ config });
    const log = path.join(f.bin, 'push.log');
    const r = f.invoke(['--confirm'], { AAI_TEST_PUSH_LOG: log });
    assert.equal(r.status, 0, finishText(r));
    assert.doesNotMatch(finishText(r), /promotion-pin-off-source/);
    assert.match(r.stdout, /^- Promotion vendor\/module: up-to-date master$/m);
    assert.equal(promoRef(f.sub.bare), f.hotfix, 'the submodule target is left where the hotfix put it');
    const head = promoRef(f.bare);
    assert.deepEqual(masterPushes(log).map((a) => a.at(-1).split(':')[0]), [head], 'only the workspace target is pushed');
    assert.equal(spawnSync('git', ['merge-base', '--is-ancestor', azureMerge(f), head], { cwd: f.bare }).status, 0, 'the workspace target contains the release merge');
    assert.equal(git(f.bare, 'rev-parse', `${head}:vendor/module`).trim(), f.hotfix, 'the promoted tree keeps the hotfix pin');
  }
});

test('TEST-6460 a target-side pin on neither the submodule source nor its target still refuses before any push', () => {
  const f = targetSidePinFixture({ where: 'feature' });
  const before = [promoRef(f.bare), promoRef(f.sub.bare)];
  const log = path.join(f.bin, 'push.log');
  const r = f.invoke(['--confirm'], { AAI_TEST_PUSH_LOG: log });
  assert.equal(r.status, 20, finishText(r));
  assert.match(r.stderr, /REFUSED: promotion-pin-off-source — .*vendor\/module/);
  assert.deepEqual([promoRef(f.bare), promoRef(f.sub.bare)], before);
  assert.deepEqual(masterPushes(log), [], 'no promotion push');
});

// ---- TEST-6560..6562: release promotion follow-ups (spec-release-promotion-followups) ----
// The preview says unknown whenever local data cannot tell (D1); the identity rule is stricter than Git's auto-detection (D2).
const fetchHeadOf = (dir) => (fs.existsSync(path.join(dir, '.git/FETCH_HEAD')) ? fs.readFileSync(path.join(dir, '.git/FETCH_HEAD'), 'utf8') : '');

test('TEST-6560 a submodule checkout without a local tracking ref reads unknown in the preview, never skipped, and --confirm decides', () => {
  const f = promotionFixture({ module: true, plain: true });
  git(f.dir, 'fetch', '-q', f.bare, 'master:refs/remotes/origin/master');
  const moduleAt = path.join(f.dir, 'vendor/module'), plainAt = path.join(f.dir, 'vendor/plain');
  // The module's remote has main and master; a single-branch clone of main has the pin but no origin/master.
  fs.rmSync(moduleAt, { recursive: true, force: true });
  git(f.dir, 'clone', '-q', '--single-branch', '-b', 'main', path.join(f.server, 'module'), moduleAt);
  assert.equal(git(f.sub.bare, 'for-each-ref', '--format=%(refname)', 'refs/heads').trim().split('\n').sort().join(' '), 'refs/heads/main refs/heads/master');
  assert.equal(spawnSync('git', ['rev-parse', '-q', '--verify', 'refs/remotes/origin/master'], { cwd: moduleAt }).status, 1, 'the checkout has no origin/master');
  // The plain module's remote has main only; its full clone cannot show that either.
  fs.rmSync(plainAt, { recursive: true, force: true });
  git(f.dir, 'clone', '-q', path.join(f.server, 'plain'), plainAt);
  const before = snapshot(f.dir), refs = f.refs(), fetchHead = fetchHeadOf(f.dir), objects = git(f.dir, 'count-objects', '-v');
  const dry = f.invoke(['--dry-run']);
  assert.equal(dry.status, 0, finishText(dry));
  assert.match(dry.stdout, /^- Promotion vendor\/module: unknown until --confirm \(no fetch in preview\)$/m);
  assert.match(dry.stdout, /^- Promotion vendor\/plain: unknown until --confirm \(no fetch in preview\)$/m);
  assert.match(dry.stdout, /^- Promotion push order: vendor\/module, vendor\/plain, workspace$/m);
  assert.doesNotMatch(dry.stdout, /skipped/, 'the preview never claims an absence it cannot see');
  assert.equal(snapshot(f.dir), before);
  assert.equal(f.refs(), refs);
  assert.equal(fetchHeadOf(f.dir), fetchHead);
  assert.equal(git(f.dir, 'count-objects', '-v'), objects);
  // --confirm reads the remotes: the module the old preview called skipped is promoted; the plain one is skipped.
  const r = f.invoke();
  assert.equal(r.status, 0, finishText(r));
  assert.match(r.stdout, new RegExp(`^- Promotion vendor/module: fast-forward master -> ${f.sub.pin}$`, 'm'));
  assert.match(r.stdout, /^- Promotion vendor\/plain: skipped \(no main\/master branch\)$/m);
  assert.equal(promoRef(f.sub.bare), f.sub.pin);
});

test('TEST-6561 a verify-only submodule without local objects reads unknown with the verify-only note and stays out of the push order', () => {
  const f = promotionFixture({ module: true, config: ['promote: on', 'promote_target: master', 'promote_submodules: off'] });
  assert.equal(fs.existsSync(path.join(f.dir, 'vendor/module/.git')), false, 'no submodule checkout');
  const dry = f.invoke(['--dry-run']);
  assert.equal(dry.status, 0, finishText(dry));
  assert.match(dry.stdout, /^- Promotion vendor\/module: unknown until --confirm \(no fetch in preview\) \(verify only; promote_submodules is off\)$/m);
  assert.match(dry.stdout, /^- Promotion push order: workspace$/m);
});

test('TEST-6562 a promotion merge without a configured identity refuses promotion-identity before any push; config or the committer pair alone succeed', () => {
  const empty = path.join(scratch('no-identity'), 'gitconfig');
  fs.writeFileSync(empty, '');
  const bare = { GIT_CONFIG_GLOBAL: empty, GIT_CONFIG_NOSYSTEM: '1', GIT_COMMITTER_NAME: '', GIT_COMMITTER_EMAIL: '', GIT_AUTHOR_NAME: '', GIT_AUTHOR_EMAIL: '', EMAIL: '' };
  const journalOf = (f) => {
    const dir = path.join(f.dir, '.git/aai/releases');
    const files = fs.readdirSync(dir).filter((n) => n.endsWith('.json'));
    assert.equal(files.length, 1, files.join(','));
    return JSON.parse(fs.readFileSync(path.join(dir, files[0]), 'utf8'));
  };
  const committer = (f) => git(f.bare, 'log', '-1', '--format=%cn <%ce>', promoRef(f.bare)).trim();
  const prepare = () => {
    const f = promotionFixture({ module: true, target: 'merge' });
    // The release is merged and tagged with the fixture identity; the run stops before promotion.
    const first = f.invoke(['--confirm'], { AAI_RELEASE_TEST_STOP_AFTER: 'verified' });
    assert.equal(first.status, 20, finishText(first));
    assert.match(first.stderr, /REFUSED: interrupted/);
    assertAzureTag(f);
    git(f.dir, 'config', '--unset', 'user.name');
    git(f.dir, 'config', '--unset', 'user.email');
    // Git alone would auto-detect a host identity here; AAI's rule reads configuration only (D2).
    const probe = spawnSync('git', ['config', '--get', 'user.name'], { cwd: f.dir, env: { ...process.env, ...bare }, encoding: 'utf8' });
    assert.equal(probe.status, 1, `no user.name is configured in the test environment: ${probe.stdout}`);
    return f;
  };

  const f = prepare();
  const before = [promoRef(f.bare), promoRef(f.sub.bare)];
  const refused = f.invoke(['--confirm'], bare);
  assert.equal(refused.status, 20, finishText(refused));
  assert.match(refused.stderr, /^REFUSED: promotion-identity — No Git identity/m);
  assert.deepEqual([promoRef(f.bare), promoRef(f.sub.bare)], before, 'no promotion ref moved in the workspace or the submodule');
  assert.equal(journalOf(f).promotion, undefined, 'no promotion entry journaled');
  // The committer pair alone is enough.
  const env = f.invoke(['--confirm'], { ...bare, GIT_COMMITTER_NAME: 'Env Promoter', GIT_COMMITTER_EMAIL: 'env@example.invalid' });
  assert.equal(env.status, 0, finishText(env));
  assert.equal(git(f.bare, 'rev-list', '--parents', '-n', '1', promoRef(f.bare)).trim().split(' ').length, 3, 'a two-parent promotion merge');
  assert.equal(committer(f), 'Env Promoter <env@example.invalid>');
  assert.equal(promoRef(f.sub.bare), f.sub.pin);

  // Configuration restored in the workspace is enough too.
  const g = prepare();
  git(g.dir, 'config', 'user.name', 'Config Promoter');
  git(g.dir, 'config', 'user.email', 'config@example.invalid');
  const cfg = g.invoke(['--confirm'], bare);
  assert.equal(cfg.status, 0, finishText(cfg));
  assert.equal(committer(g), 'Config Promoter <config@example.invalid>');
});

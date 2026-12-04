import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

// A fresh object store per pin proves the remote supplies the pinned object.
// Only .gitmodules is materialized. Git resolves relative URLs against each
// parent origin using its own submodule initialization rules.
export function verifySubmodulePins({ root, commit, origin, timeout }) {
  const env = { ...process.env, GIT_TERMINAL_PROMPT: '0', GIT_NO_LAZY_FETCH: '1' };
  const git = (cwd, args, extra = {}) => spawnSync('git', args, {
    cwd, env: { ...env, ...extra }, encoding: 'utf8', timeout, maxBuffer: 8 * 1024 * 1024,
  });
  const names = (cwd, sha) => {
    const result = git(cwd, ['ls-tree', '-r', '-z', sha]);
    if (result.status !== 0) throw new Error('Cannot read release tree while checking submodule pins');
    return result.stdout.split('\0').flatMap(entry => {
      const link = /^160000 commit ([a-f0-9]{40}|[a-f0-9]{64})\t([\s\S]+)$/.exec(entry);
      return link ? [{ revision: link[1], module: link[2] }] : [];
    });
  };
  const links = names(root, commit);
  if (!links.length) return 0;
  const inherited = git(root, ['rev-parse', '--local-env-vars']);
  if (inherited.status !== 0) throw new Error('Cannot isolate Git state while checking submodule pins');
  const scratchEnv = { ...env };
  for (const key of [...inherited.stdout.trim().split(/\s+/), 'GIT_NAMESPACE']) {
    // Command-scoped config carries transport credentials and insteadOf rules.
    if (!['GIT_CONFIG_COUNT', 'GIT_CONFIG_PARAMETERS'].includes(key)) delete scratchEnv[key];
  }
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-release-pins-'));
  const scratchGit = (cwd, args, extra) => spawnSync('git', [
    '-c', `core.hooksPath=${path.join(temporary, 'no-hooks')}`, '-c', 'core.fsmonitor=false',
    '-c', 'protocol.ext.allow=never', '-c', 'fetch.recurseSubmodules=false', '--literal-pathspecs', ...args,
  ], { cwd, env: { ...scratchEnv, ...extra }, encoding: 'utf8', timeout, maxBuffer: 8 * 1024 * 1024 });
  const fetch = (cwd, oid, local) => {
    const args = ['fetch', '--depth=1', '--no-tags', '--no-recurse-submodules', 'origin', oid];
    const result = local ? scratchGit(cwd, ['-c', 'protocol.file.allow=always', ...args])
      : scratchGit(cwd, args, { GIT_PROTOCOL_FROM_USER: '0' });
    if (result.status === 0 || local || result.error) return result.status === 0;
    // Some hosts refuse a direct object-ID fetch even for commits published
    // in the history of a branch. Advertised refs also prove availability.
    return scratchGit(cwd, ['fetch', '--no-tags', '--no-recurse-submodules', 'origin',
      '+refs/heads/*:refs/remotes/origin/*', '+refs/tags/*:refs/tags/*'], { GIT_PROTOCOL_FROM_USER: '0' }).status === 0;
  };
  const repository = (oid, url, local = false) => {
    const cwd = fs.mkdtempSync(path.join(temporary, 'repo-'));
    const format = oid.length === 64 ? 'sha256' : 'sha1';
    if (scratchGit(cwd, ['init', '-q', '--template=', `--object-format=${format}`]).status !== 0 ||
        scratchGit(cwd, ['remote', 'add', '--', 'origin', local ? root : url]).status !== 0 ||
        !fetch(cwd, oid, local) || scratchGit(cwd, ['cat-file', '-t', oid]).stdout?.trim() !== 'commit' ||
        (local && scratchGit(cwd, ['remote', 'set-url', '--', 'origin', url]).status !== 0)) return null;
    return cwd;
  };
  const checked = new Set();
  function descend(cwd, oid, pins, prefix) {
    if (!pins.length) return 0;
    const configuration = scratchGit(cwd, ['config', '--blob', `${oid}:.gitmodules`, '--null', '--get-regexp', '^submodule\\..*\\.path$']);
    const inspect = scratchGit(cwd, ['read-tree', oid]);
    const metadata = scratchGit(cwd, ['ls-tree', oid, '--', '.gitmodules']);
    const modules = scratchGit(cwd, ['cat-file', 'blob', `${oid}:.gitmodules`]);
    const validMetadata = inspect.status === 0 && /^100(?:644|755) blob /.test(metadata.stdout ?? '') && modules.status === 0;
    if (validMetadata) fs.writeFileSync(path.join(cwd, '.gitmodules'), modules.stdout);
    const mappings = configuration.status === 0 ? configuration.stdout.split('\0').filter(Boolean) : [];
    let count = 0;
    for (const { revision, module } of pins) {
      const label = prefix ? `${prefix}/${module}` : module;
      const fail = reason => { throw new Error(`Submodule ${JSON.stringify(label)} at ${revision}: ${reason}`); };
      const entries = mappings.filter(entry => entry.slice(entry.indexOf('\n') + 1) === module);
      if (!validMetadata || entries.length !== 1) fail('missing or ambiguous .gitmodules mapping in the release tree');
      const key = entries[0].slice(0, entries[0].indexOf('\n')).slice(0, -'.path'.length);
      const source = scratchGit(cwd, ['config', '--blob', `${oid}:.gitmodules`, '--null', '--get-all', `${key}.url`]);
      if (source.status !== 0 || source.stdout.split('\0').length !== 2 || !source.stdout.slice(0, -1)) fail('missing or ambiguous .gitmodules URL');
      if (scratchGit(cwd, ['submodule', 'init', '--', module]).status !== 0) fail('Git could not resolve the configured remote');
      const resolved = scratchGit(cwd, ['config', '--local', '--null', '--get', `${key}.url`]);
      const url = resolved.stdout?.slice(0, -1);
      if (resolved.status !== 0 || !url || /[\r\n]/.test(url)) fail('Git could not resolve the configured remote');
      const identity = JSON.stringify([url, revision]);
      if (checked.has(identity)) continue;
      const child = repository(revision, url);
      if (!child) fail('the configured remote did not supply the pinned commit');
      checked.add(identity);
      count += 1 + descend(child, revision, names(child, revision), label);
    }
    return count;
  }
  try {
    const parent = repository(commit, origin, true);
    if (!parent) throw new Error('Cannot prepare the release tree for submodule verification');
    return descend(parent, commit, links, '');
  } finally { fs.rmSync(temporary, { recursive: true, force: true }); }
}

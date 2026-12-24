// hidden-edits.mjs — tracked files whose working copy differs from the index while an index flag
// (skip-worktree or assume-unchanged) keeps the difference out of `git status`
// (spec-silent-loss-in-cleanup-hooks-and-sweep D1).
//
// What is compared: for every path that `git ls-files -v` marks `S` (skip-worktree) or with a lowercase
// letter (assume-unchanged), the working copy against the index entry, by `git diff-files` over a private
// temporary index that holds the same entries without flags and without stat data. Git therefore compares
// the content (through the path's own filters), the file mode and the type; a submodule is compared by its
// HEAD commit. The checkout's own index is only read.
//
// What is accepted without a comparison: a skip-worktree path that is absent from disk while
// `core.sparseCheckout` is true. The flag alone does not tell a path the sparse patterns left out from a
// marked file someone deleted, so in a sparse checkout such a deletion is not reported.
//
// Node stdlib only.

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

function git(cwd, args, { input, index } = {}) {
  const env = index ? { ...process.env, GIT_INDEX_FILE: index } : process.env;
  const r = spawnSync('git', ['-c', 'core.fsmonitor=false', '-c', 'core.splitIndex=false', '-c', 'core.ignoreStat=false', ...args],
    { cwd, env, input, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
  return { status: r.status ?? 1, stdout: r.stdout ?? '' };
}

const records = (out) => out.split('\0').filter(Boolean);

// Only "no such entry" is absence; any other failure says nothing about the file.
function absent(abs) {
  try { fs.lstatSync(abs); return false; } catch (err) { return err?.code === 'ENOENT' || err?.code === 'ENOTDIR'; }
}

// hiddenEdits(dir) -> { paths } (relative to the checkout root `dir`, sorted, empty when nothing is
// hidden) or { error } when git or the file system did not answer; the caller must refuse on an error.
export function hiddenEdits(dir) {
  const listed = git(dir, ['ls-files', '-v', '-z']);
  if (listed.status !== 0) return { error: 'git ls-files -v failed' };
  const marked = records(listed.stdout).filter((e) => /^[Sa-z] /.test(e)).map((e) => ({ skip: /^s/i.test(e), rel: e.slice(2) }));
  if (marked.length === 0) return { paths: [] };
  const sparse = git(dir, ['config', '--type=bool', '--get', 'core.sparseCheckout']).stdout.trim() === 'true';
  const wanted = new Set(marked.filter((m) => !(sparse && m.skip && absent(path.join(dir, m.rel)))).map((m) => m.rel));
  if (wanted.size === 0) return { paths: [] };
  const staged = git(dir, ['ls-files', '--stage', '-z']);
  if (staged.status !== 0) return { error: 'git ls-files --stage failed' };
  // the attribute files stay in the temporary index: git reads them from there when they are not on disk
  const entries = records(staged.stdout).filter((e) => {
    const rel = e.slice(e.indexOf('\t') + 1);
    return wanted.has(rel) || path.posix.basename(rel) === '.gitattributes';
  });
  let tmp = null;
  try {
    tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-hidden-edits-'));
    const index = path.join(tmp, 'index');
    if (git(dir, ['update-index', '-z', '--index-info'], { index, input: entries.map((e) => `${e}\0`).join('') }).status !== 0) return { error: 'git update-index failed' };
    // exits non-zero when an entry differs, so its status decides nothing: an entry it could not refresh
    // is reported by diff-files below
    git(dir, ['update-index', '-q', '--refresh'], { index });
    const diff = git(dir, ['diff-files', '--name-only', '--no-renames', '--ignore-submodules=dirty', '-z'], { index });
    if (diff.status !== 0) return { error: 'git diff-files failed' };
    return { paths: [...new Set(records(diff.stdout).filter((rel) => wanted.has(rel)))].sort() };
  } catch (err) {
    return { error: `temporary index: ${err?.code ?? err?.message ?? err}` };
  } finally {
    if (tmp) fs.rmSync(tmp, { recursive: true, force: true });
  }
}

// hiddenEditDetail(root, members) -> null when the checkout and its initialized submodules hide no
// difference, else one line for a refusal: the paths relative to `root`, or what could not be read.
export function hiddenEditDetail(root, members = []) {
  const paths = [];
  for (const member of ['', ...members]) {
    const r = hiddenEdits(path.join(root, member));
    if (r.error) return `${path.join(root, member)} (hidden index flags unverifiable: ${r.error})`;
    paths.push(...r.paths.map((rel) => (member ? `${member}/${rel}` : rel)));
  }
  if (paths.length === 0) return null;
  return `${root}: ${paths.join(', ')} (differs from the index, hidden by skip-worktree or assume-unchanged)`;
}

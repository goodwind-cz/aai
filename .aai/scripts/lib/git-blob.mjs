// git-blob.mjs — a committed file's bytes, with "not in that commit" kept apart from "could not be read"
// (spec-large-ledger-loses-committed-lines D1).
//
// The ledgers grow past the 1 MiB default output limit of a Node child process. A reader that takes every
// failure of `git show` for "no such file" then treats a whole committed ledger as uncommitted or empty.
//
// Node stdlib plus lib/check-binding.mjs (its git calls drop inherited GIT_* variables and read at most 64 MiB).

import { gitBytes, gitOut } from './check-binding.mjs';

// committedBytes(root, rev, rel, { filters }) -> Buffer, or null when the tree of <rev> was read and has no
// entry <rel> (a path relative to the repository's top level). Throws on every other failure: an unknown
// revision, a tree or blob git cannot read, output past the limit. With `filters` the bytes are the ones a
// checkout of that file holds (end-of-line conversion included).
export function committedBytes(root, rev, rel, { filters = false } = {}) {
  const listed = gitOut(root, ['ls-tree', '--full-tree', '-z', rev, '--', rel]);
  if (listed === '') return null;
  return gitBytes(root, ['cat-file', filters ? '--filters' : 'blob', `${rev}:${rel}`]);
}

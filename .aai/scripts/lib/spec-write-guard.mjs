import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);

function guardDirectory(root) {
  let directory = fs.realpathSync(root);
  for (const component of ['docs', 'ai', 'live', 'intake-spec-guard']) {
    directory = path.join(directory, component);
    try { fs.mkdirSync(directory, { mode: 0o700 }); }
    catch (error) { if (error.code !== 'EEXIST') throw error; }
    if (!fs.lstatSync(directory).isDirectory())
      throw new Error('Specification guard requires real directories in this checkout');
  }
  return directory;
}

// Both canonical publishers acquire this guard before checking and replacing
// the same draft. A process exit releases the SQLite lock even after SIGKILL.
export function withSpecWriteGuard(root, target, publish) {
  const checkout = fs.realpathSync(root);
  let destination = target;
  try { destination = fs.realpathSync(target); }
  catch (error) {
    // Intake can publish a draft whose parent directory is not yet present.
    if (error.code !== 'ENOENT') throw error;
  }
  const relative = path.relative(checkout, destination).split(path.sep).join('/');
  if (!/^docs\/specs\/SPEC-DRAFT-spec-[a-z0-9]+(?:-[a-z0-9]+)*\.md$/.test(relative))
    return publish(false);

  let DatabaseSync;
  try { ({ DatabaseSync } = require('node:sqlite')); }
  catch (error) {
    // Older runtimes can freeze specs but cannot start an SQLite intake.
    if (error.code === 'ERR_UNKNOWN_BUILTIN_MODULE') return publish(false);
    throw error;
  }
  const ledger = path.join(guardDirectory(checkout), 'writer.sqlite');
  const existing = fs.lstatSync(ledger, { throwIfNoEntry: false });
  if (existing && (!existing.isFile() || existing.nlink !== 1))
    throw new Error('Specification guard requires a regular local SQLite file');
  const guard = new DatabaseSync(ledger);
  try {
    guard.exec('PRAGMA busy_timeout = 10000; BEGIN IMMEDIATE');
    return publish(true);
  } finally {
    // There are no database changes; closing rolls back and unlocks.
    guard.close();
  }
}

#!/usr/bin/env node
import { guardIntake, refUpdateIntake } from './lib/intake-doc.mjs';
const opts = {
};
try {
  // spec-intake-push-to-main D4: the AAI:REF-GUARD hook asks whether one refs/heads/main update is an
  // intake-only single-commit fast-forward.
  if (process.argv[2] === '--ref-update') {
    if (process.argv.length !== 5) throw new Error('usage: intake-doc-guard.mjs --ref-update <old-sha> <new-sha>');
    const result = refUpdateIntake(process.cwd(), process.argv[3], process.argv[4]);
    console.log(`INTAKE GUARD OK ${result.base} ${result.head} ${result.intake}`);
  } else {
    const names = {
      '--base':'base', '--head':'head', '--expect-head':'expectHead', '--intake':'intake'
    };
    for (let i = 2;
    i < process.argv.length;
    i+=2) {
      const key = names[process.argv[i]], value = process.argv[i + 1];
      if (!key || !value || opts[key])throw new Error('usage: intake-doc-guard.mjs --base <sha> --head <sha> --expect-head <sha> --intake <numbered-path> | --ref-update <old-sha> <new-sha>');
      opts[key] = value;
    }
    const result = guardIntake(opts);
    console.log(`INTAKE GUARD OK ${result.base} ${result.head} ${result.intake}`);
  }
} catch (error) {
  console.error(`INTAKE GUARD REFUSE ${error.message}`);
  process.exitCode = 3;
}

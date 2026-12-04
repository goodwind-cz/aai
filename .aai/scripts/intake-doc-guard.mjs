#!/usr/bin/env node
import { guardIntake } from './lib/intake-doc.mjs';
const opts = {
};
try {
  const names = {
    '--base':'base', '--head':'head', '--expect-head':'expectHead', '--intake':'intake'
  };
  for (let i = 2;
  i < process.argv.length;
  i+=2) {
    const key = names[process.argv[i]], value = process.argv[i + 1];
    if (!key || !value || opts[key])throw new Error('usage: intake-doc-guard.mjs --base <sha> --head <sha> --expect-head <sha> --intake <numbered-path>');
    opts[key] = value;
  }
  const result = guardIntake(opts);
  console.log(`INTAKE GUARD OK ${result.base} ${result.head} ${result.intake}`);
} catch (error) {
  console.error(`INTAKE GUARD REFUSE ${error.message}`);
  process.exitCode = 3;
}

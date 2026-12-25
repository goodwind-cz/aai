#!/usr/bin/env node
// pr-step.mjs — run the staging or the push of the PR ceremony and record how
// long it took (spec-pr-phase-timing D4). These two steps are bare git
// commands, so this wrapper is the script that performs them.
//
//   node .aai/scripts/pr-step.mjs git add <path>...
//   node .aai/scripts/pr-step.mjs git push -u origin <branch>
//
// It runs exactly that git command, passes its output and exit code through,
// and refuses any other command. Exit: git's own code, 128+n when signal n
// killed git, 2 usage, 127 when git cannot be started.
import { spawnSync } from 'node:child_process';
import os from 'node:os';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';
import { timeStep } from './lib/pr-timing.mjs';

const STEP = { add: 'staging', push: 'push' };

function main([bin, verb, ...rest]) {
  if (bin !== 'git' || !Object.hasOwn(STEP, verb ?? '')) {
    console.error('Usage: node pr-step.mjs git add <path>... | git push <args>...');
    exit(2);
  }
  const timed = timeStep(STEP[verb], { tool: 'pr-step.mjs' });
  const r = spawnSync('git', [verb, ...rest], { stdio: 'inherit' });
  if (r.signal) {
    timed.outcome = 'interrupted';
    exit(128 + (os.constants.signals[r.signal] ?? 0));
  }
  if (r.error) {
    console.error(`pr-step: cannot run git (${r.error.message})`);
    exit(127);
  }
  exit(r.status);
}

runMain(() => main(process.argv.slice(2)));

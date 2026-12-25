#!/usr/bin/env node
// pr-step.mjs — record when the staging or the push of the PR ceremony starts
// and ends (spec-pr-phase-timing D4). It never runs git add or git push: they
// stay commands of their own, visible to every permission rule and hook that
// matches them. One shell command holds all three parts:
//
//   node .aai/scripts/pr-step.mjs start push; <pin-guard> && git push -u origin <branch>; node .aai/scripts/pr-step.mjs end push --exit $?
//
// `start` always exits 0. `end` exits with the code it is given, also when the
// time cannot be recorded, so the whole command ends with the code of git.
// PowerShell needs $LASTEXITCODE there: its $? is True or False. True exits 0 and
// False exits 1. An empty or missing value, or any other that is no exit code,
// exits 1 even if git succeeded. The outcome of all these is recorded as unknown.
// Exit 2: usage.
const STEPS = ['staging', 'push'];
const [verb, step, flag, value, ...more] = process.argv.slice(2);
const started = verb === 'start' && flag === undefined;
const ended = verb === 'end' && flag === '--exit' && more.length === 0;

if (!STEPS.includes(step) || !(started || ended)) {
  console.error('Usage: node pr-step.mjs start staging|push | end staging|push --exit <exit code of the git command>');
  process.exitCode = 2;
} else {
  const code = ended && /^-?\d{1,10}$/.test(value ?? '') ? Number(value) : null;
  if (ended && code === null) {
    process.exitCode = /^true$/i.test(value ?? '') ? 0 : 1;
    console.error(`NOTE pr-step: "${value ?? ''}" is no exit code, so the outcome of ${step} is unknown; in PowerShell pass $LASTEXITCODE`);
  } else if (ended) {
    // POSIX keeps 8 bits: a multiple of 256 would read as success.
    process.exitCode = process.platform !== 'win32' && code !== 0 && code % 256 === 0 ? 1 : code;
  }
  try {
    const { startStep, endStep } = await import('./lib/pr-timing.mjs');
    if (started) startStep(step, { tool: 'pr-step.mjs' });
    else endStep(step, { tool: 'pr-step.mjs', code });
  } catch (err) {
    console.error(`NOTE pr-timing: ${step} is not recorded (${String(err?.message ?? err).split('\n')[0]}); the step itself is not affected`);
  }
}

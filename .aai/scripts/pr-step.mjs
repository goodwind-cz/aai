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
// Exit 2: usage.
const STEPS = ['staging', 'push'];
const [verb, step, flag, code, ...more] = process.argv.slice(2);
const started = verb === 'start' && flag === undefined;
const ended = verb === 'end' && flag === '--exit' && /^\d{1,3}$/.test(code ?? '') && Number(code) < 256 && more.length === 0;

if (!STEPS.includes(step) || !(started || ended)) {
  console.error('Usage: node pr-step.mjs start staging|push | end staging|push --exit <exit code of the git command>');
  process.exitCode = 2;
} else {
  process.exitCode = ended ? Number(code) : 0;
  try {
    const { startStep, endStep } = await import('./lib/pr-timing.mjs');
    if (started) startStep(step, { tool: 'pr-step.mjs' });
    else endStep(step, { tool: 'pr-step.mjs', code: Number(code) });
  } catch (err) {
    console.error(`NOTE pr-timing: ${step} is not recorded (${String(err?.message ?? err).split('\n')[0]}); the step itself is not affected`);
  }
}

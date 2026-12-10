#!/usr/bin/env node
// attribution.mjs — render the AAI attribution from the project's
// `attribution:` key in docs/ai/project-config.yaml
// (spec-aai-attribution-footer D5; logic in lib/attribution.mjs).
//
// USAGE
//   node .aai/scripts/attribution.mjs line    [--model <id>] [--root <dir>]
//   node .aai/scripts/attribution.mjs trailer [--model <id>] [--root <dir>]
//   node .aai/scripts/attribution.mjs footer     --body-file <f>    [--model <id>] [--root <dir>]
//   node .aai/scripts/attribution.mjs commit-msg --message-file <f> [--model <id>] [--root <dir>]
//
//   line        prints `Powered by AAI (<model>, <harness>)`, or nothing
//   trailer     prints `Powered-by: AAI (<model>, <harness>)`, or nothing
//   footer      rewrites a PR body or issue comment file in place: removes the
//               harness default footer, ends it with the line
//   commit-msg  rewrites a commit message file in place: removes the harness
//               Co-Authored-By: Claude / Claude-Session trailers, appends the
//               trailer
// --model defaults to AAI_MODEL; the harness comes from the environment.
// --root defaults to the git top level of the working directory.
//
// EXIT: 0 done (NOTEs on stderr); 2 usage error or unreadable file.
import fs from 'node:fs';
import { resolveAttribution } from './lib/attribution.mjs';

const USAGE = 'usage: attribution.mjs <line|trailer|footer --body-file <f>|commit-msg --message-file <f>> [--model <id>] [--root <dir>]';

function fail(msg) {
  process.stderr.write(`attribution: ${msg}\n${USAGE}\n`);
  process.exit(2);
}

function parse(argv) {
  const [cmd, ...rest] = argv;
  if (!['line', 'trailer', 'footer', 'commit-msg'].includes(cmd)) fail(cmd ? `unknown subcommand "${cmd}"` : 'missing subcommand');
  const allowed = { '--model': 'model', '--root': 'root' };
  if (cmd === 'footer') allowed['--body-file'] = 'file';
  if (cmd === 'commit-msg') allowed['--message-file'] = 'file';
  const o = { cmd, model: null, root: null, file: null };
  for (let i = 0; i < rest.length; i++) {
    const key = allowed[rest[i]];
    if (!key) fail(`unknown flag "${rest[i]}" for ${cmd}`);
    const v = rest[i + 1];
    if (v === undefined || v.startsWith('--')) fail(`${rest[i]} needs a value`);
    o[key] = v;
    i++;
  }
  if ((cmd === 'footer' || cmd === 'commit-msg') && !o.file) fail(`${cmd} needs ${cmd === 'footer' ? '--body-file' : '--message-file'}`);
  return o;
}

const o = parse(process.argv.slice(2));
const attr = resolveAttribution({ root: o.root, env: process.env, model: o.model });
for (const n of attr.notes) process.stderr.write(`NOTE ${n}\n`);

if (o.cmd === 'line') {
  if (attr.line) process.stdout.write(attr.line + '\n');
} else if (o.cmd === 'trailer') {
  if (attr.trailer) process.stdout.write(attr.trailer + '\n');
} else {
  let text;
  try { text = fs.readFileSync(o.file, 'utf8'); } catch (e) { fail(`cannot read ${o.file} (${e.code || e.message})`); }
  const out = o.cmd === 'footer' ? attr.footer(text) : attr.commitMessage(text);
  if (out !== text) fs.writeFileSync(o.file, out);
}

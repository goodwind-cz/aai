#!/usr/bin/env node
// intake-stranded.mjs — list intake documents that exist on a remote branch, in an open or
// closed-unmerged pull request, or only as a local pending submission, but not on main
// (spec-intake-lands-on-main D7). Read-only: no fetch, no ref, index, working-tree, marker or
// remote change. Refs are as of the last fetch (`git fetch --prune` for fresh ones).
//
// USAGE
//   node .aai/scripts/intake-stranded.mjs [--json] [--prs] [--input <gh-pr-list.json>] [--limit <n>]
//     --prs     also read open and closed-unmerged pull requests with `gh pr list` (network, read-only)
//     --input   read that pull-request list from a file instead of gh (tests, offline)
//     --limit   pull requests to read per state (default 100)
// EXIT: 0 scan done (stranded or not), 2 usage.
import fs from 'node:fs';
import { spawnSync } from 'node:child_process';
import { scanStranded } from './lib/stranded-intakes.mjs';

const USAGE = 'usage: intake-stranded.mjs [--json] [--prs] [--input <gh-pr-list.json>] [--limit <n>]';

function parse(argv) {
  const args = { json: false, prs: false, input: null, limit: 100 };
  for (let i = 0; i < argv.length; i += 1) {
    const tok = argv[i];
    if (tok === '--json') args.json = true;
    else if (tok === '--prs') args.prs = true;
    else if (tok === '--input' && argv[i + 1]) { args.input = argv[++i]; args.prs = true; }
    else if (tok === '--limit' && /^[1-9][0-9]*$/.test(argv[i + 1] || '')) args.limit = Number(argv[++i]);
    else if (tok === '-h' || tok === '--help') { console.log(USAGE); process.exit(0); }
    else { console.error(USAGE); process.exit(2); }
  }
  return args;
}

function readList(raw) {
  try {
    const list = JSON.parse(raw);
    return Array.isArray(list) ? { list } : { unavailable: 'pull request list is not a JSON array' };
  } catch {
    return { unavailable: 'pull request list is unreadable JSON' };
  }
}

// Two small queries (open; closed and unmerged): one `--state all` query with `files` for a few
// hundred pull requests is more than the host answers in one response.
function pullRequests(args) {
  if (!args.prs) return null;
  if (args.input) {
    try { return readList(fs.readFileSync(args.input, 'utf8')); }
    catch (error) { return { unavailable: `--input unreadable (${error.code || error.message})` }; }
  }
  const list = [];
  let truncated = 0;
  for (const state of [['--state', 'open'], ['--state', 'closed', '--search', 'is:unmerged']]) {
    const r = spawnSync('gh', ['pr', 'list', ...state, '--limit', String(args.limit), '--json', 'number,state,headRefName,url,files'], {
      encoding: 'utf8', timeout: 60000, maxBuffer: 32 * 1024 * 1024, env: { ...process.env, GH_PROMPT_DISABLED: '1' },
    });
    if (r.error || r.status !== 0) {
      const said = String(r.stderr || r.error?.message || '').trim().split(/\r?\n/).filter(Boolean).pop();
      return { unavailable: `gh pr list failed (${said || `exit ${r.status ?? 'unavailable'}`})` };
    }
    const part = readList(r.stdout);
    if (part.unavailable) return part;
    if (part.list.length >= args.limit) truncated = args.limit;
    list.push(...part.list);
  }
  return { list, truncated };
}

const args = parse(process.argv.slice(2));
const result = scanStranded({ root: process.cwd(), prs: pullRequests(args) });
if (args.json) {
  console.log(JSON.stringify(result, null, 2));
} else {
  console.log(`Stranded intakes (not on main${result.main ? ` ${result.main}` : ''}): ${result.items.length}`);
  for (const item of result.items) {
    console.log(`- ${item.id}  ${item.source}  ${item.where}  ${item.path}${item.reason ? `  (${item.reason})` : ''}`);
  }
  if (!args.prs) console.log('Pull requests not scanned; add --prs to include open and closed-unmerged ones.');
}
for (const note of result.notes) console.error(`NOTE ${note}`);

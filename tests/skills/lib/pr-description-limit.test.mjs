// pr-description-limit.test.mjs — spec-azure-pr-description-over-limit (ISSUE-0153, GitHub issue #674).
// PR descriptions are fitted to the host limit before every write; moved sections go to one PR thread or comment.
// Every host is a double: an injected runner for the adapter, or a PATH that holds only a gh stub, node and git.
// Run one case: node --test --test-name-pattern TEST-6740 tests/skills/lib/pr-description-limit.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as A from '../../../.aai/scripts/lib/platform-adapter.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '../../..');
const PLATFORM_CLI = path.join(ROOT, '.aai/scripts/platform.mjs');
const SCRATCH = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-pr-description-limit-'));
process.on('exit', () => { if (!process.env.KEEP_TEST_DIR) fs.rmSync(SCRATCH, { recursive: true, force: true }); });
let seq = 0;
const scratch = (name) => fs.mkdtempSync(path.join(SCRATCH, `${name}-${seq++}-`));

const LIMITS = { azure: 4000, github: 65536 };
const FOOTER = 'Powered by AAI (claude-opus-5-5, Claude Code)';
const SUMMARY = 'Fit the PR description to the host limit. Change doc docs/issues/ISSUE-0153-azure-pr-description-over-limit.md.';
const REVIEW = 'Validation: pass docs/ai/reports/VALIDATION-x.md | Code review: pass docs/ai/reviews/REVIEW-x.md';
const LANE = 'LANE heavy (ceremony_level 2)';
const LINKS = 'docs/issues/ISSUE-0153-azure-pr-description-over-limit.md, docs/specs/SPEC-0367-spec-azure-pr-description-over-limit.md';

// filler(n, ch): exactly n UTF-16 code units of text in lines of at most 80, ending in a newline when n > 0.
function filler(n, ch = 'x') {
  if (n <= 0) return '';
  const unit = ch.length;
  let out = '';
  while (out.length < n) {
    const room = n - out.length;
    if (room <= 1) { out += room === 1 ? '\n' : ''; break; }
    const take = Math.min(80, room - 1);
    out += ch.repeat(Math.floor(take / unit)) + '.'.repeat(take % unit) + '\n';
  }
  return out;
}

// The /aai-pr body template with every section and the attribution footer, padded in the three movable
// sections so the whole body is exactly `target` UTF-16 code units long.
function templateBody(target, { summary = SUMMARY, ch = 'x' } = {}) {
  const build = (test, table, scope) => [
    '## Summary', summary, '',
    '## Scope', `${scope}- .aai/scripts/lib/platform-adapter.mjs`, '',
    '## Spec-AC / TEST evidence', '| Spec-AC | TEST | Status | Evidence |', '|---|---|---|---|', `${table}| Spec-AC-01 | TEST-6740 | done | red/green logs |`, '',
    '## Review status', REVIEW, '',
    '## Lane', LANE, '',
    '## Test evidence', `${test}platform adapter suite: 12 passed, exit 0`, '',
    '## Contract amendments', 'none', '',
    '## Links', LINKS, '',
    FOOTER, '',
  ].join('\n');
  const extra = target - build('', '', '').length;
  assert.ok(extra >= 0, `template base is longer than ${target}`);
  const a = Math.floor(extra / 3);
  const body = build(filler(extra - 2 * a, ch), filler(a), filler(a));
  assert.equal(body.length, target);
  return body;
}

function writeBody(text) {
  const file = path.join(scratch('body'), 'body.md');
  fs.writeFileSync(file, text);
  return file;
}

function kept(description) {
  assert.ok(description.includes(`## Summary\n${SUMMARY}\n`), 'Summary kept');
  assert.ok(description.includes(`## Review status\n${REVIEW}\n`), 'Review status kept');
  assert.ok(description.includes(`## Lane\n${LANE}\n`), 'Lane kept');
  assert.ok(description.includes(`## Links\n${LINKS}\n`), 'Links kept');
  assert.ok(description.endsWith(`${FOOTER}\n`), 'attribution footer kept last');
}

// ---- doubles ------------------------------------------------------------------------------------------
const AZ_REPO_ID = '7d1c1f4e-8a52-4a5e-9f3b-0c2d1e0a9b11';
const AZ_PROJECT_ID = '3b9e2a71-5c4d-4e6f-8a1b-2c3d4e5f6a7b';
const AZ_DEVOPS_RESOURCE = '499b84ac-1321-427f-aa17-267ca6975798';
const AZ_WEB = 'https://dev.azure.com/acme/proj/_git/repo';
const AZ_PULLS = `https://dev.azure.com/acme/${AZ_PROJECT_ID}/_apis/git/repositories/${AZ_REPO_ID}/pullrequests`;

function gitFixture(origin) {
  const dir = scratch('repo');
  const run = (...args) => assert.equal(spawnSync('git', args, { cwd: dir, encoding: 'utf8' }).status, 0, `git ${args.join(' ')}`);
  run('init', '-q');
  run('remote', 'add', 'origin', origin);
  return dir;
}

// The Azure CLI as the adapter sees it after SPEC-0364: repos show binds the repository; az rest accepts POST and
// PATCH on the bound repository-scoped pull request URL and POST on its threads URL, nothing else.
function azureDouble({ calls, failThread = false, platform = 'linux' }) {
  const repository = { id: AZ_REPO_ID, name: 'repo', webUrl: AZ_WEB, remoteUrl: AZ_WEB, project: { id: AZ_PROJECT_ID, name: 'proj' } };
  const pr = { pullRequestId: 7, status: 'active', title: 'fix: t', description: '', isDraft: false,
    sourceRefName: 'refs/heads/fix/x', targetRefName: 'refs/heads/main', repository: { id: AZ_REPO_ID, project: { id: AZ_PROJECT_ID } } };
  return (cmd, argv, options) => {
    const args = platform === 'win32' ? argv.slice(4) : argv;
    if (platform === 'win32') {
      assert.deepEqual(argv.slice(0, 4), ['/d', '/s', '/c', 'az']);
      assert.equal(A.azSpawnSpec(args, 'win32').refused, undefined, `win32 launcher refused ${JSON.stringify(args)}`);
    } else assert.equal(cmd, 'az');
    const value = (flag) => (args.includes(flag) ? args[args.indexOf(flag) + 1] : undefined);
    const bodyArg = value('--body');
    const body = bodyArg?.startsWith('@') ? JSON.parse(fs.readFileSync(path.join(options.cwd, bodyArg.slice(1)), 'utf8')) : null;
    calls.push({ args, body });
    if (args[0] === 'repos' && args[1] === 'show') return { status: 0, stdout: JSON.stringify(repository), stderr: '' };
    if (args[0] === 'rest' && value('--resource') === AZ_DEVOPS_RESOURCE && value('--url-parameters') === 'api-version=7.1') {
      const method = String(value('--method')).toUpperCase();
      const url = String(value('--url'));
      if (method === 'POST' && url === AZ_PULLS) return { status: 0, stdout: JSON.stringify({ ...pr, ...body }), stderr: '' };
      if (method === 'PATCH' && url === `${AZ_PULLS}/7`) return { status: 0, stdout: JSON.stringify({ ...pr, ...body }), stderr: '' };
      if (method === 'POST' && url === `${AZ_PULLS}/7/threads`) {
        if (failThread) return { status: 1, stdout: '', stderr: 'ERROR: thread refused by the double\n' };
        return { status: 0, stdout: JSON.stringify({ id: 42, status: body.status, comments: body.comments }), stderr: '' };
      }
    }
    return { status: 1, stdout: '', stderr: `ERROR: unexpected az call ${args.join(' ')}\n` };
  };
}

function azureRelease({ failThread = false, platform = 'linux' } = {}) {
  const calls = [];
  const release = A.createAdapter('azure', { cwd: gitFixture(AZ_WEB), hostPlatform: platform,
    runner: azureDouble({ calls, failThread, platform }) }).release;
  assert.equal(release.repoView().status, 0, 'azure repoView binds');
  calls.length = 0;
  return { release, calls };
}
const restWrites = (calls) => calls.filter(({ args }) => args[0] === 'rest');
const urlOf = ({ args }) => args[args.indexOf('--url') + 1];
const methodOf = ({ args }) => args[args.indexOf('--method') + 1];

const GH_PR = 'https://github.com/acme/foo/pull/7';
const GH_COMMENT = 'https://github.com/acme/foo/pull/7#issuecomment-99';
function githubDouble({ calls, failComment = false }) {
  return (cmd, args) => {
    assert.equal(cmd, 'gh');
    const file = args.includes('--body-file') ? args[args.indexOf('--body-file') + 1] : null;
    calls.push({ args, file, body: file ? fs.readFileSync(file, 'utf8') : null });
    if (args[0] === 'pr' && args[1] === 'create') return { status: 0, stdout: `${GH_PR}\n`, stderr: '' };
    if (args[0] === 'pr' && args[1] === 'comment') {
      return failComment ? { status: 1, stdout: '', stderr: 'comment refused by the double\n' } : { status: 0, stdout: `${GH_COMMENT}\n`, stderr: '' };
    }
    if (args[0] === 'pr' && args[1] === 'edit') return { status: 0, stdout: `${GH_PR}\n`, stderr: '' };
    return { status: 1, stdout: '', stderr: `STUB-DENY gh ${args.join(' ')}\n` };
  };
}
function githubRelease({ failComment = false } = {}) {
  const calls = [];
  const release = A.createAdapter('github', { cwd: SCRATCH, runner: githubDouble({ calls, failComment }) }).release;
  return { release, calls };
}
const ghCreate = { repo: 'acme/foo', base: 'main', head: 'fix/x', title: 'fix: t' };

// ---- TEST-6740 Spec-AC-01 ---------------------------------------------------------------------------------
test('TEST-6740 one limits table; a body at the limit is unchanged, one character more is fitted', () => {
  assert.deepEqual({ ...A.PR_DESCRIPTION_LIMITS }, LIMITS);
  for (const platform of ['azure', 'github']) {
    const limit = LIMITS[platform];
    const exact = templateBody(limit);
    const same = A.fitPrBody(exact, platform);
    assert.equal(same.body, exact, `${platform}: a body at the limit changed`);
    assert.deepEqual(same.moved, []);
    const over = A.fitPrBody(templateBody(limit + 1), platform);
    assert.equal(over.refused, undefined, `${platform}: refused a fittable body`);
    assert.ok(over.moved.length >= 1, `${platform}: nothing moved`);
    assert.ok(over.body.length <= limit, `${platform}: fitted body is ${over.body.length}`);
  }
  assert.equal(A.fitPrBody(templateBody(70000), 'unknown').body.length, 70000, 'a generic platform is not fitted');
});

// ---- TEST-6741 Spec-AC-02 ---------------------------------------------------------------------------------
test('TEST-6741 a body at or under the limit is sent byte-for-byte on create and edit, with no thread', () => {
  for (const text of [templateBody(LIMITS.azure), 'Small body with é and 😀\n']) {
    assert.equal(A.fitPrBody(text, 'azure').body, text, 'fitPrBody changed a body within the Azure limit');
    const { release, calls } = azureRelease();
    const file = writeBody(text);
    assert.equal(release.prCreate({ base: 'main', head: 'fix/x', title: 'fix: t', bodyFile: file }).status, 0);
    assert.equal(release.prEdit({ n: 7, bodyFile: file }).status, 0);
    const writes = restWrites(calls);
    assert.deepEqual(writes.map(urlOf), [AZ_PULLS, `${AZ_PULLS}/7`]);
    for (const w of writes) assert.equal(w.body.description, text);
  }
  for (const text of [templateBody(LIMITS.github), 'Small body\n']) {
    assert.equal(A.fitPrBody(text, 'github').body, text, 'fitPrBody changed a body within the GitHub limit');
    const { release, calls } = githubRelease();
    const file = writeBody(text);
    assert.equal(release.prCreate({ ...ghCreate, bodyFile: file }).status, 0);
    assert.equal(release.prEdit({ repo: 'acme/foo', n: 7, bodyFile: file }).status, 0);
    assert.deepEqual(calls.map(({ args }) => args.slice(0, 2).join(' ')), ['pr create', 'pr edit']);
    for (const c of calls) { assert.equal(c.file, file, 'the caller file is passed as is'); assert.equal(c.body, text); }
  }
});

// ---- TEST-6742 Spec-AC-03 ---------------------------------------------------------------------------------
test('TEST-6742 a 4500-character Azure body is sent within 4000 with the kept sections intact; UTF-16 units are counted', () => {
  const { release, calls } = azureRelease();
  const created = release.prCreate({ base: 'main', head: 'fix/x', title: 'fix: t', bodyFile: writeBody(templateBody(4500)) });
  assert.equal(created.status, 0, created.stderr);
  const descriptions = restWrites(calls).map((w) => w.body?.description).filter((d) => typeof d === 'string');
  assert.ok(descriptions.length >= 1);
  for (const d of descriptions) { assert.ok(d.length <= 4000, `description of ${d.length}`); kept(d); }
  assert.ok(!descriptions.at(-1).includes('## Test evidence'), 'Test evidence was moved first');
  // 2100 emoji are 4200 UTF-16 code units but 2100 code points: counting code points would leave the body unfitted.
  const emoji = templateBody(4300, { ch: '😀' });
  assert.ok([...emoji].length < 4000 && emoji.length > 4000, 'the fixture straddles the two counts');
  // A `## ` line inside a fenced block of a movable section is text: the section still moves whole.
  const fenced = templateBody(4500).replace('## Test evidence\n', '## Test evidence\n```text\n## not a heading\n```\n');
  const fencedFit = A.fitPrBody(fenced, 'azure');
  assert.equal(fencedFit.refused, undefined, 'a fenced heading made the section unmovable');
  assert.ok(!fencedFit.body.includes('## not a heading') && fencedFit.overflow.includes('## not a heading'));
  // A no-notes: line inside a moved section stays in the description (the release-notes gate reads it there).
  const notes = templateBody(4500).replace('## Test evidence\n', '## Test evidence\nno-notes: tests only\n');
  const notesFit = A.fitPrBody(notes, 'azure');
  assert.ok(notesFit.moved.length >= 1);
  assert.match(notesFit.body, /^no-notes: tests only$/m, 'the no-notes: line left the description');
  assert.ok(notesFit.body.length <= 4000);
  assert.ok(!notesFit.overflow.includes('no-notes:'), 'the no-notes: line was also moved');
  const fit = A.fitPrBody(emoji, 'azure');
  assert.ok(fit.moved.includes('Test evidence'), 'the emoji body was not fitted');
  assert.ok(fit.body.length <= 4000);
});

// ---- TEST-6743 Spec-AC-04 (Azure) -------------------------------------------------------------------------
test('TEST-6743 the Azure overflow is one closed PR thread the description names; a failed thread is said so', () => {
  for (const platform of ['linux', 'win32']) {
    const { release, calls } = azureRelease({ platform });
    const text = templateBody(4500);
    const created = release.prCreate({ base: 'main', head: 'fix/x', title: 'fix: t', bodyFile: writeBody(text) });
    assert.equal(created.status, 0, created.stderr);
    assert.equal(created.stdout, `${AZ_WEB}/pullrequest/7`);
    const writes = restWrites(calls);
    assert.deepEqual(writes.map((w) => `${methodOf(w)} ${urlOf(w)}`), [`post ${AZ_PULLS}`, `post ${AZ_PULLS}/7/threads`, `patch ${AZ_PULLS}/7`], platform);
    assert.ok(!writes[0].body.description.includes('discussionId'), 'the create claims a thread before it exists');
    const thread = writes[1].body;
    assert.equal(thread.status, 'closed');
    assert.equal(thread.comments.length, 1);
    for (const name of created.overflow.moved) assert.ok(thread.comments[0].content.includes(`## ${name}\n`), `thread lacks ${name}`);
    const testSection = text.slice(text.indexOf('## Test evidence'), text.indexOf('## Contract amendments'));
    assert.ok(thread.comments[0].content.includes(testSection), 'the moved text was not kept whole');
    const final = writes[2].body.description;
    assert.ok(final.length <= 4000);
    assert.ok(final.includes('PR thread 42'), 'description does not name the thread');
    assert.ok(final.includes(`${AZ_WEB}/pullrequest/7?discussionId=42`), 'description does not link the thread');
    assert.equal(created.overflow.posted, true);
  }
  const { release, calls } = azureRelease({ failThread: true });
  const created = release.prCreate({ base: 'main', head: 'fix/x', title: 'fix: t', bodyFile: writeBody(templateBody(4500)) });
  assert.equal(created.status, 0, 'a failed thread fails the PR write');
  assert.equal(created.overflow.posted, false);
  const final = restWrites(calls).at(-1).body.description;
  assert.ok(final.includes('could not be posted'), 'the failure is not said');
  assert.ok(!final.includes('discussionId') && !final.includes('PR thread 42'), 'a thread that does not exist is named');
  assert.ok(final.length <= 4000);
});

// ---- TEST-6744 Spec-AC-04 (GitHub) ------------------------------------------------------------------------
test('TEST-6744 the GitHub overflow is one comment the description names; a failed comment is said so', () => {
  const { release, calls } = githubRelease();
  const created = release.prCreate({ ...ghCreate, bodyFile: writeBody(templateBody(70000)) });
  assert.equal(created.status, 0, created.stderr);
  assert.equal(created.stdout.trim(), GH_PR);
  assert.deepEqual(calls.map(({ args }) => args.slice(0, 3).join(' ')), ['pr create --repo', 'pr comment 7', 'pr edit 7']);
  for (const c of calls) assert.ok(c.body.length <= 65536, `${c.args[1]} body of ${c.body.length}`);
  assert.ok(calls[1].body.includes('## Test evidence\n'), 'the comment lacks the moved section');
  assert.ok(calls[2].body.includes(GH_COMMENT), 'the description does not name the comment');
  kept(calls[2].body);
  assert.equal(created.overflow.posted, true);
  const failed = githubRelease({ failComment: true });
  const r = failed.release.prCreate({ ...ghCreate, bodyFile: writeBody(templateBody(70000)) });
  assert.equal(r.status, 0);
  assert.equal(r.overflow.posted, false);
  const final = failed.calls.at(-1);
  assert.equal(final.args[1], 'edit');
  assert.ok(final.body.includes('could not be posted') && !final.body.includes('issuecomment'), 'an honest failure line is missing');
});

// ---- TEST-6745 Spec-AC-05 ---------------------------------------------------------------------------------
test('TEST-6745 a body whose kept sections exceed the limit is refused before any host call', () => {
  for (const platform of ['azure', 'github']) {
    const limit = LIMITS[platform];
    const text = templateBody(limit + 1000, { summary: 'S'.repeat(limit + 10) });
    const file = writeBody(text);
    const { release, calls } = platform === 'azure' ? azureRelease() : githubRelease();
    const results = [
      release.prCreate({ ...ghCreate, bodyFile: file }),
      release.prEdit({ repo: 'acme/foo', n: 7, bodyFile: file }),
    ];
    for (const r of results) {
      assert.notEqual(r.status, 0, `${platform} was not refused`);
      assert.equal(r.refused, 'description_over_limit');
      assert.ok(r.stderr.includes(platform) && r.stderr.includes(String(limit)) && r.stderr.includes(String(text.length)),
        `${platform} message lacks platform, limit or length: ${r.stderr}`);
    }
    assert.equal(calls.length, 0, `${platform} reached the host`);
    assert.ok(A.fitPrBody(text, platform).refused, 'fitPrBody does not refuse');
  }
});

// ---- TEST-6746 Spec-AC-06 ---------------------------------------------------------------------------------
test('TEST-6746 an over-limit edit posts the overflow first, then writes one fitted description naming it', () => {
  const az = azureRelease();
  const edited = az.release.prEdit({ n: 7, bodyFile: writeBody(templateBody(4500)) });
  assert.equal(edited.status, 0, edited.stderr);
  const writes = restWrites(az.calls);
  assert.deepEqual(writes.map((w) => `${methodOf(w)} ${urlOf(w)}`), [`post ${AZ_PULLS}/7/threads`, `patch ${AZ_PULLS}/7`]);
  const patched = writes[1].body.description;
  assert.ok(patched.length <= 4000, `patched ${patched.length}`);
  assert.ok(patched.includes('PR thread 42'));
  kept(patched);
  const gh = githubRelease();
  const r = gh.release.prEdit({ repo: 'acme/foo', n: 7, bodyFile: writeBody(templateBody(70000)) });
  assert.equal(r.status, 0, r.stderr);
  assert.deepEqual(gh.calls.map(({ args }) => args.slice(0, 2).join(' ')), ['pr comment', 'pr edit']);
  assert.ok(gh.calls[1].body.length <= 65536 && gh.calls[1].body.includes(GH_COMMENT));
});

// ---- TEST-6747 Spec-AC-07 ---------------------------------------------------------------------------------
test('TEST-6747 platform.mjs pr-create and pr-edit route /aai-pr through the adapter', { skip: process.platform === 'win32' ? 'a shebang stub cannot be spawned on win32' : false }, () => {
  const bin = scratch('bin');
  const log = path.join(bin, 'gh.log');
  fs.symlinkSync(process.execPath, path.join(bin, 'node'));
  const git = spawnSync('sh', ['-c', 'command -v git'], { encoding: 'utf8' }).stdout.trim();
  fs.symlinkSync(git, path.join(bin, 'git'));
  fs.writeFileSync(path.join(bin, 'gh'), [
    '#!/bin/sh',
    'echo "$*" >> "$GH_LOG"',
    'case "$1 $2" in',
    '  "repo view") echo \'{"nameWithOwner":"acme/foo"}\' ;;',
    `  "pr create") echo "${GH_PR}" ;;`,
    `  "pr comment") echo "${GH_COMMENT}" ;;`,
    `  "pr edit") [ -n "$GH_EDIT_FAIL" ] && exit 1; echo "${GH_PR}" ;;`,
    '  *) echo "STUB-DENY gh $*" >&2; exit 1 ;;',
    'esac',
    '',
  ].join('\n'), { mode: 0o755 });
  const repo = gitFixture('https://github.com/acme/foo.git');
  const env = { PATH: bin, GH_LOG: log, HOME: scratch('home') };
  const cli = (...args) => spawnSync(process.execPath, [PLATFORM_CLI, ...args, '--repo-root', repo], { cwd: repo, env, encoding: 'utf8' });
  const lines = () => (fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').filter(Boolean) : []);

  const created = cli('pr-create', '--title', 'fix: t', '--base', 'main', '--head', 'fix/x', '--body-file', writeBody(templateBody(70000)));
  assert.equal(created.status, 0, created.stderr);
  assert.match(created.stdout, new RegExp(`^PR ${GH_PR}$`, 'm'));
  assert.match(created.stdout, new RegExp(`^OVERFLOW posted ${GH_COMMENT.replace(/[.#]/g, '\\$&')}$`, 'm'));
  assert.deepEqual(lines().map((l) => l.split(' ').slice(0, 2).join(' ')), ['repo view', 'pr create', 'pr comment', 'pr edit']);

  // The overflow posts but the final description edit fails: the stale pending pointer is not reported as done.
  fs.rmSync(log, { force: true });
  env.GH_EDIT_FAIL = '1';
  const stale = cli('pr-create', '--title', 'fix: t', '--base', 'main', '--head', 'fix/x', '--body-file', writeBody(templateBody(70000)));
  delete env.GH_EDIT_FAIL;
  assert.equal(stale.status, 1, stale.stdout + stale.stderr);
  assert.match(stale.stderr, /description_not_updated/);

  fs.rmSync(log, { force: true });
  // A relative --body-file is resolved against the caller's directory, so the fitted file is the file gh sends.
  const sub = path.join(repo, 'sub');
  fs.mkdirSync(sub);
  fs.writeFileSync(path.join(sub, 'body.md'), 'Small body\n');
  const edited = spawnSync(process.execPath, [PLATFORM_CLI, 'pr-edit', '--pr', '7', '--body-file', 'body.md', '--repo-root', repo],
    { cwd: sub, env, encoding: 'utf8' });
  assert.equal(edited.status, 0, edited.stderr);
  assert.match(edited.stdout, /^EDITED 7$/m);
  assert.deepEqual(lines().map((l) => l.split(' ').slice(0, 3).join(' ')), ['repo view --json', 'pr edit 7']);
  assert.ok(lines()[1].endsWith(`--body-file ${path.join(fs.realpathSync(sub), 'body.md')}`), `gh got ${lines()[1]}`);

  fs.rmSync(log, { force: true });
  const refused = cli('pr-create', '--title', 'fix: t', '--base', 'main', '--head', 'fix/x',
    '--body-file', writeBody(templateBody(67000, { summary: 'S'.repeat(65600) })));
  assert.equal(refused.status, 3, refused.stdout + refused.stderr);
  assert.match(refused.stderr, /github/);
  assert.deepEqual(lines(), [], 'a refused body reached the host');

  const skill = fs.readFileSync(path.join(ROOT, '.aai/SKILL_PR.prompt.md'), 'utf8');
  const step = skill.split('5. PLATFORM GATE + PUSH + PR:', 2)[1].split('5b. ', 1)[0];
  assert.ok(step.includes('platform.mjs pr-create'), 'SKILL_PR step 5 does not name platform.mjs pr-create');
  assert.ok(step.includes('platform.mjs pr-edit'), 'SKILL_PR step 5 does not name platform.mjs pr-edit');
});

// ---- TEST-6748 Spec-AC-08 ---------------------------------------------------------------------------------
test('TEST-6748 the product doc and the changelog record the change', () => {
  const doc = fs.readFileSync(path.join(ROOT, 'docs/product/platform-portable-pr.md'), 'utf8');
  for (const s of ['4000', '65536', 'platform.mjs pr-create', 'PR thread']) assert.ok(doc.includes(s), `product doc lacks ${s}`);
  const changelog = fs.readFileSync(path.join(ROOT, 'CHANGELOG.md'), 'utf8');
  const title = 'fix: PR descriptions are fitted to the host limit (Azure 4000 characters) and moved sections go to one PR thread';
  const heading = new RegExp(`^## (\\[unreleased\\]|\\[v?\\d{4}\\.\\d{2}\\.\\d{2}(\\.\\d+)?\\]) — ${title.replace(/[()]/g, '\\$&')}$`, 'gm');
  assert.equal((changelog.match(heading) ?? []).length, 1, 'want exactly one changelog heading');
});

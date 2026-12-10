import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath, pathToFileURL} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const gate = path.join(root, '.aai/scripts/release-notes-gate.mjs');
const finish = path.join(root, '.aai/scripts/release-finish.mjs');
const {isShipped, hasNoNotesReason} = await import(pathToFileURL(gate).href);

const SHIPPED_DOCS = ['README.md', 'AGENTS.md', 'CLAUDE.md', 'CODEX.md', 'GEMINI.md', 'SKILLS.md',
  'docs/USER_GUIDE.md', 'docs/product/x.md'];
const INTERNAL_DOCS = ['docs/specs/x.md', 'docs/issues/x.md', 'docs/rfc/x.md', 'docs/analysis/x.md',
  'docs/ai/x.md', 'docs/knowledge/x.md', 'docs/decisions/x.md', 'docs/INDEX.md', 'docs/README.md'];

function run(exe, args, cwd) {
  const env = {...process.env, AAI_GIT_WRITE: '1'};
  delete env.NODE_TEST_CONTEXT;
  for (const k of ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE']) delete env[k];
  return spawnSync(exe, args, {cwd, encoding: 'utf8', env, timeout: 120000});
}
function git(dir, ...args) {
  const r = run('git', args, dir);
  assert.equal(r.status, 0, `git ${args.join(' ')}: ${r.stderr}`);
  return r.stdout.trim();
}
function repo(files) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-notes-docs-'));
  git(dir, 'init', '-q', '-b', 'main');
  git(dir, 'config', 'user.name', 'notes-docs-fixture');
  git(dir, 'config', 'user.email', 'notes-docs@example.invalid');
  git(dir, 'config', 'core.hooksPath', '/dev/null');
  put(dir, 'CHANGELOG.md', '# Changelog\n\n## [unreleased]\n');
  for (const f of files) put(dir, f, 'old\n');
  git(dir, 'add', '-A');
  git(dir, 'commit', '-qm', 'initial');
  return dir;
}
function put(dir, rel, text) {
  fs.mkdirSync(path.dirname(path.join(dir, rel)), {recursive: true});
  fs.writeFileSync(path.join(dir, rel), text);
}
// Run the gate staged and over the committed range; return both results.
function gateBoth(dir, body) {
  const bodyFile = path.join(dir, '..', `${path.basename(dir)}.body`);
  fs.writeFileSync(bodyFile, body);
  const out = [];
  const base = git(dir, 'rev-parse', 'HEAD');
  const staged = run(process.execPath, [gate, '--staged', '--body-file', bodyFile], dir);
  out.push(staged);
  git(dir, 'commit', '-qm', 'change');
  out.push(run(process.execPath, [gate, '--base', base, '--head', 'HEAD', '--body-file', bodyFile], dir));
  fs.rmSync(bodyFile, {force: true});
  return out;
}

test('TEST-2706 each shipped documentation path alone needs a note or a no-notes reason', () => {
  for (const rel of SHIPPED_DOCS) {
    const dirs = [];
    try {
      // refused: only the doc changes, empty body
      let dir = repo([rel]); dirs.push(dir);
      put(dir, rel, 'new\n'); git(dir, 'add', '-A');
      for (const r of gateBoth(dir, 'Summary\n')) {
        assert.equal(r.status, 1, `${rel}: ${r.stdout}${r.stderr}`);
        assert.match(r.stderr, /^REFUSED: release-notes /, rel);
        assert.ok(r.stderr.includes(rel), `${rel} not named: ${r.stderr}`);
      }
      // passes with a new unreleased entry
      dir = repo([rel]); dirs.push(dir);
      put(dir, rel, 'new\n');
      fs.appendFileSync(path.join(dir, 'CHANGELOG.md'), '\n## [unreleased] — docs: change ' + rel + '\n\n- A user-facing change.\n');
      git(dir, 'add', '-A');
      for (const r of gateBoth(dir, 'Summary\n')) {
        assert.equal(r.status, 0, `${rel}: ${r.stdout}${r.stderr}`);
        assert.match(r.stdout, /newly added unreleased entry/, rel);
      }
      // passes with a no-notes reason
      dir = repo([rel]); dirs.push(dir);
      put(dir, rel, 'new\n'); git(dir, 'add', '-A');
      for (const r of gateBoth(dir, 'no-notes: typo fix needs no operator action\n')) {
        assert.equal(r.status, 0, `${rel}: ${r.stdout}${r.stderr}`);
        assert.match(r.stdout, /explicit no-notes reason/, rel);
      }
    } finally {
      for (const d of dirs) fs.rmSync(d, {recursive: true, force: true});
    }
  }
});

test('TEST-2707 internal docs stay exempt and near-miss paths are not shipped', () => {
  const dir = repo(INTERNAL_DOCS);
  try {
    for (const rel of INTERNAL_DOCS) put(dir, rel, 'new\n');
    git(dir, 'add', '-A');
    for (const r of gateBoth(dir, 'Summary\n')) {
      assert.equal(r.status, 0, r.stdout + r.stderr);
      assert.match(r.stdout, /^PASS: release-notes exempt/);
    }
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
  for (const rel of ['docs/product-notes.md', 'sub/README.md', 'tests/README.md', 'docs/README.md',
    'CHANGELOG.md', 'docs/USER_GUIDE.md.bak', 'docs/ai/x.md', 'readme.md']) {
    assert.equal(isShipped(rel, '100644'), false, rel);
  }
  for (const rel of SHIPPED_DOCS) assert.equal(isShipped(rel, '100644'), true, rel);
});

test('TEST-2708 every file aai-sync installs from the source root is classified shipped', () => {
  // Re-homed (sync-on-node run 6a): both sync twins are launchers; the root shim list is ROOT_SHIMS of the module.
  const mjs = fs.readFileSync(path.join(root, '.aai/scripts/aai-sync.mjs'), 'utf8');
  const list = /^const ROOT_SHIMS = \[([^\]\n]*'AGENTS\.md'[^\]\n]*)\];$/m.exec(mjs);
  assert.ok(list, 'ROOT_SHIMS not found in aai-sync.mjs');
  const names = new Set([...[...list[1].matchAll(/'([^']+)'/g)].map(m => m[1]), 'README.md']);
  assert.ok(names.size >= 6, [...names].join(','));
  for (const name of names) assert.equal(isShipped(name, '100644'), true, `${name} is installed by aai-sync but not shipped`);
});

test('TEST-2709 release history audit names an unnoted product page and accepts a noted guide change', () => {
  const dir = repo(['docs/USER_GUIDE.md', 'docs/product/x.md']);
  try {
    git(dir, 'tag', 'v1');
    put(dir, 'docs/USER_GUIDE.md', 'new\n');
    fs.appendFileSync(path.join(dir, 'CHANGELOG.md'), '\n## [unreleased] — docs: new section about guides\n\n- Guide gained a section.\n');
    git(dir, 'add', '-A'); git(dir, 'commit', '-qm', 'docs: change the guide (#101)');
    put(dir, 'docs/product/x.md', 'new\n');
    git(dir, 'add', '-A'); git(dir, 'commit', '-qm', 'docs: change a product page (#102)');
    const rolled = path.join(dir, '..', `${path.basename(dir)}.notes`);
    fs.writeFileSync(rolled, '## [unreleased] — docs: new section about guides\n\n- Guide gained a section.\n');
    const withNotes = run(process.execPath, [finish, '--root', dir, '--audit', rolled], dir);
    assert.equal(withNotes.status, 0, withNotes.stderr);
    assert.ok(withNotes.stdout.includes('#102'), withNotes.stdout);
    assert.ok(!withNotes.stdout.includes('#101'), withNotes.stdout);
    // without the rolled entry the guide change is named as well: the classifier, not the notes, decides
    fs.writeFileSync(rolled, 'nothing relevant\n');
    const bare = run(process.execPath, [finish, '--root', dir, '--audit', rolled], dir);
    assert.equal(bare.status, 0, bare.stderr);
    assert.ok(bare.stdout.includes('#101') && bare.stdout.includes('#102'), bare.stdout);
    fs.rmSync(rolled, {force: true});
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
});

test('TEST-2710 the CHANGELOG preamble and the product page name all eight paths', () => {
  const changelog = fs.readFileSync(path.join(root, 'CHANGELOG.md'), 'utf8');
  const preamble = changelog.slice(0, changelog.search(/^## /m));
  const page = fs.readFileSync(path.join(root, 'docs/product/release-notes-gate.md'), 'utf8');
  const names = ['README.md', 'AGENTS.md', 'CLAUDE.md', 'CODEX.md', 'GEMINI.md', 'SKILLS.md',
    'docs/USER_GUIDE.md', 'docs/product/'];
  for (const name of names) {
    assert.ok(preamble.includes(name), `CHANGELOG preamble lacks ${name}`);
    assert.ok(page.includes(name), `release-notes-gate.md lacks ${name}`);
  }
  assert.match(preamble, /other docs paths stay exempt/i);
  assert.match(page, /other docs paths stay exempt/i);
  assert.ok(!/Documentation, tests, and evidence-only changes are exempt/.test(page), 'old wholesale exemption remains');
  const finishPage = fs.readFileSync(path.join(root, 'docs/product/release-command-finish.md'), 'utf8');
  assert.match(finishPage, /superseded cancelled (workflow )?run/i);
  // The release dry-run rehearses this test on a rolled CHANGELOG, where
  // `[unreleased]` has become the version label; accept either heading.
  const heading = /^## \[(?:unreleased|v[^\]]+)\] — fix: .*watch-ci-cancelled-runs-and-release-gate-docs/m;
  assert.match(changelog, heading);
  const entry = changelog.split(/^## /m).find(s => /^\[(?:unreleased|v[^\]]+)\] — fix: /.test(s) && s.includes('watch-ci-cancelled-runs-and-release-gate-docs')) || '';
  assert.match(entry, /watch-ci/);
  assert.match(entry, /release[- ]notes gate/i);
});

test('TEST-2935 SKILL_PR step 3b names user-facing docs as shipped and keeps tests and evidence exempt', () => {
  const text = fs.readFileSync(path.join(root, '.aai/SKILL_PR.prompt.md'), 'utf8');
  const start = text.search(/^3b\. /m);
  assert.ok(start >= 0, 'step 3b is missing');
  const rest = text.slice(start + 3);
  const next = rest.search(/^\d+[a-z]?\. /m);
  const block = next < 0 ? rest : rest.slice(0, next);
  assert.ok(!block.includes('Docs/test/evidence-only changes are exempt.'), 'old wholesale exemption remains');
  assert.ok(block.includes('docs/product/release-notes-gate.md'), 'the exact list is not pointed to');
  assert.match(block, /user-facing docs[^.]*shipped/i);
  assert.match(block, /tests,? evidence[^.]*exempt/i);
});

// ---- spec-aai-authored-commits-no-notes ------------------------------------------------------------------------

// D1 inventory: every commit call site under .aai/scripts is a no-notes path or an exempt one with a stated reason.
const INVENTORY = [
  {file: '.aai/scripts/intake-doc-submit.mjs', match: "['commit', '-m', `docs: submit intake", kind: 'no-notes', reason: 'intake submission commit'},
  {file: '.aai/scripts/aai-release.mjs', match: "['commit', '-q', '-m', `chore(release)", kind: 'no-notes', reason: 'local release cut'},
  {file: '.aai/scripts/release-finish.mjs', match: "command('git',['commit','-q','-m'", kind: 'no-notes', reason: 'release-finish cut'},
  {file: '.aai/scripts/lib/release-promotion.mjs', match: "'commit-tree', tree", kind: 'no-notes', reason: 'release promotion merge commit'},
  {file: '.aai/scripts/release-finish.mjs', match: "send('commit'", kind: 'exempt', reason: 'worker protocol message, not a git invocation'},
  {file: '.aai/scripts/allocate-doc-number.mjs', match: "'commit-tree'", kind: 'exempt', reason: 'reservation objects on no branch'},
  {file: '.aai/scripts/release-dry-run.mjs', match: "'commit','--quiet'", kind: 'exempt', reason: 'disposable rehearsal snapshot'},
  {file: '.aai/scripts/golden-flow.mjs', match: "git('commit'", kind: 'exempt', reason: 'commits inside its own fixture repository'},
  {file: '.aai/scripts/golden-flow.mjs', match: "git('merge'", kind: 'exempt', reason: 'merge inside its own fixture repository'},
  {file: '.aai/scripts/golden-flow.mjs', match: "git(fixture, ['commit'", kind: 'exempt', reason: 'commit inside its own fixture repository'},
  {file: '.aai/scripts/hook-gate.mjs', match: "const GATES = ['commit'", kind: 'exempt', reason: 'gate name list, not a git invocation'},
  {file: '.aai/scripts/hook-gate.mjs', match: "c.includes('commit')", kind: 'exempt', reason: 'command matcher, not a git invocation'},
  {file: '.aai/scripts/hook-gate.mjs', match: "readCommand('commit'", kind: 'exempt', reason: 'gate input reader, not a git invocation'},
  {file: '.aai/scripts/hook-gate.mjs', match: "gitSubcommand(cmd, 'commit')", kind: 'exempt', reason: 'command matcher, not a git invocation'},
  {file: '.aai/scripts/aai-update.mjs', match: 'PIN_KEYWORDS', kind: 'exempt', reason: 'pin keyword list, not a git invocation'},
];
const SCRIPT_EXT = /\.(?:mjs|js|cjs|sh|ps1|psm1)$/;
const JS_EXT = /\.(?:mjs|js|cjs)$/;
const JS_COMMIT = /[\[(,]\s*['"`](?:commit|commit-tree)['"`]\s*[,\])]/;
const SH_COMMIT = /\bgit(?:\s+-\S+(?:\s+[^\s-]\S*)?)*\s+commit\b/;

// Detect commit call sites in one file's text; comment lines are skipped.
function detectCommitSites(file, text) {
  const sites = [];
  text.split('\n').forEach((line, i) => {
    if (/^\s*(?:\/\/|#|\*)/.test(line)) return;
    const hit = JS_EXT.test(file)
      ? JS_COMMIT.test(line) || (line.includes("'merge'") && line.includes("'-m'"))
      : SH_COMMIT.test(line);
    if (hit) sites.push({file, line: i + 1, text: line});
  });
  return sites;
}
function listScripts(dir) {
  return fs.readdirSync(dir, {withFileTypes: true}).flatMap(e => e.isDirectory()
    ? listScripts(path.join(dir, e.name)) : [path.join(dir, e.name)]);
}
function scanScripts() {
  return listScripts(path.join(root, '.aai/scripts')).filter(f => SCRIPT_EXT.test(f)).flatMap(f =>
    detectCommitSites(path.relative(root, f).split(path.sep).join('/'), fs.readFileSync(f, 'utf8')));
}
const entriesFor = site => INVENTORY.filter(e => e.file === site.file && site.text.includes(e.match));

test('TEST-6431 every commit call site under .aai/scripts is in the pinned inventory and no-notes sites carry a reason', () => {
  const sites = scanScripts();
  for (const site of sites) {
    const hits = entriesFor(site);
    assert.equal(hits.length, 1, `${site.file}:${site.line} matches ${hits.length} inventory entries (want exactly 1): ${site.text.trim()}`);
    if (hits[0].kind !== 'no-notes') continue;
    const literal = /no-notes: [^'"`\n]*\S/.exec(site.text);
    assert.ok(literal && hasNoNotesReason(literal[0]),
      `${site.file}:${site.line} is a no-notes commit path without a no-notes: <reason> literal: ${site.text.trim()}`);
  }
  for (const entry of INVENTORY) {
    assert.ok(sites.some(s => s.file === entry.file && s.text.includes(entry.match)), `inventory entry matches no site: ${entry.file} ${entry.match}`);
  }
  // an unlisted site is reported with its file and line
  const fake = detectCommitSites('.aai/scripts/fake.mjs', "const a = 1;\n  run(['commit', '-m', 'x']);\n// ['commit', '-m']\n");
  assert.deepEqual(fake.map(s => `${s.file}:${s.line}`), ['.aai/scripts/fake.mjs:2']);
  assert.equal(entriesFor(fake[0]).length, 0);
  assert.deepEqual(detectCommitSites('x.sh', 'git -C d commit -m x\n# git commit\necho "a commit to branch"\n').map(s => s.line), [1]);
});

test('TEST-6432 aai-release cut commit keeps its subject and carries a no-notes paragraph', () => {
  const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'aai-notes-cut-')));
  try {
    git(dir, 'init', '-q', '-b', 'main');
    git(dir, 'config', 'user.email', 'fixture@example.invalid');
    git(dir, 'config', 'user.name', 'fixture');
    git(dir, 'config', 'commit.gpgsign', 'false');
    put(dir, 'CHANGELOG.md', ['# Changelog', '', '## [unreleased]', '', '## [unreleased] — feat: thing', '', 'Body.', ''].join('\n'));
    git(dir, 'add', '-A');
    git(dir, 'commit', '-q', '-m', 'chore: base');
    const env = {...process.env, AAI_ROLE: '', AAI_GIT_WRITE: '', AAI_RELEASE_DATE: '', AAI_RELEASE_NO_REMOTE: ''};
    delete env.NODE_TEST_CONTEXT;
    const r = spawnSync(process.execPath, [path.join(root, '.aai/scripts/aai-release.mjs'), '--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'],
      {cwd: dir, encoding: 'utf8', env, timeout: 120000});
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(git(dir, 'log', '-1', '--format=%s', 'refs/heads/chore/release-v9'), 'chore(release): v9');
    const body = git(dir, 'log', '-1', '--format=%B', 'refs/heads/chore/release-v9');
    assert.ok(hasNoNotesReason(body), `release cut message lacks a no-notes reason: ${JSON.stringify(body)}`);
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
});

test('TEST-6628 aai-release cut commit carries the AAI attribution trailer and its no-notes reason', () => {
  const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'aai-notes-attr-')));
  try {
    git(dir, 'init', '-q', '-b', 'main');
    git(dir, 'config', 'user.email', 'fixture@example.invalid');
    git(dir, 'config', 'user.name', 'fixture');
    git(dir, 'config', 'commit.gpgsign', 'false');
    put(dir, 'CHANGELOG.md', ['# Changelog', '', '## [unreleased]', '', '## [unreleased] — feat: thing', '', 'Body.', ''].join('\n'));
    git(dir, 'add', '-A');
    git(dir, 'commit', '-q', '-m', 'chore: base');
    const env = {...process.env, AAI_ROLE: '', AAI_GIT_WRITE: '', AAI_RELEASE_DATE: '', AAI_RELEASE_NO_REMOTE: '', AAI_HARNESS: 'codex', AAI_MODEL: 'gpt-test'};
    delete env.NODE_TEST_CONTEXT;
    const r = spawnSync(process.execPath, [path.join(root, '.aai/scripts/aai-release.mjs'), '--launcher', 'sh', '--confirm', '--no-remote', '--version', 'v9'],
      {cwd: dir, encoding: 'utf8', env, timeout: 120000});
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const body = git(dir, 'log', '-1', '--format=%B', 'refs/heads/chore/release-v9');
    assert.ok(hasNoNotesReason(body), `release cut message lacks a no-notes reason: ${JSON.stringify(body)}`);
    const parsed = spawnSync('git', ['interpret-trailers', '--parse'], {input: body, encoding: 'utf8'});
    assert.equal(parsed.stdout.trim(), 'Powered-by: AAI (gpt-test, Codex)', JSON.stringify(body));
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
});

test('TEST-6434 release audit omits vendored layer updates and ceremony commits but lists code-touching shapes', () => {
  const dir = repo(['README.md', 'docs/USER_GUIDE.md', 'docs/product/x.md', '.aai/scripts/x.mjs', '.aai/system/AAI_PIN.md']);
  try {
    git(dir, 'tag', 'v1');
    const pin = tail => `# AAI Pin\n\n- Source path: /src\n- Version: 1\n- Template commit: ${tail}\n- Canonical repo: x\n`;
    const stamped = pin('0123456789abcdef0123456789abcdef01234567');
    const placeholder = pin('<set by sync script>');
    const change = (subject, files) => {
      for (const [rel, text] of Object.entries(files)) put(dir, rel, text);
      git(dir, 'add', '-A');
      git(dir, 'commit', '-qm', subject);
    };
    change('chore(sync): vendored update stamped', {'.aai/system/AAI_PIN.md': stamped, '.aai/prompt-a.md': 'a\n'});
    change('chore(sync): layer placeholder pin', {'.aai/system/AAI_PIN.md': placeholder, '.aai/prompt-b.md': 'b\n'});
    change('chore(sync): vendored plus readme', {'.aai/system/AAI_PIN.md': stamped, '.aai/prompt-c.md': 'c\n', 'README.md': 'changed\n'});
    change('chore(close): CHANGE-0001 close ceremony (pr #1)', {'docs/product/x.md': 'closed 1\n'});
    change('chore(close): CHANGE-0002 closed (PR #262, commit 838c8a1)', {'docs/product/x.md': 'closed 2\n'});
    change('chore(close): sneak', {'.aai/scripts/x.mjs': 'changed\n', 'docs/product/x.md': 'closed 3\n'});
    change('docs: submit intake foo', {'docs/USER_GUIDE.md': 'guide a\n'});
    change('chore(autogen): regenerate', {'docs/USER_GUIDE.md': 'guide b\n'});
    change('docs: change product page', {'docs/product/x.md': 'product page\n'});
    // Review NB-1: with a tracked pin, a layer-only commit that leaves the pin alone is not a sync.
    change('chore(sync): hand edit under layer', {'.aai/prompt-d.md': 'd\n'});
    const notes = path.join(dir, '..', `${path.basename(dir)}.audit-notes`);
    fs.writeFileSync(notes, 'nothing relevant\n');
    const r = run(process.execPath, [finish, '--root', dir, '--audit', notes], dir);
    fs.rmSync(notes, {force: true});
    assert.equal(r.status, 0, r.stderr);
    const listed = s => r.stdout.includes(s);
    const expect = [
      ['chore(sync): vendored update stamped', false],
      ['chore(sync): layer placeholder pin', true],
      ['chore(sync): vendored plus readme', true],
      ['chore(close): CHANGE-0001 close ceremony (pr #1)', false],
      ['chore(close): CHANGE-0002 closed (PR #262, commit 838c8a1)', false],
      ['chore(close): sneak', true],
      ['docs: submit intake foo', false],
      ['chore(autogen): regenerate', false],
      ['docs: change product page', true],
      ['chore(sync): hand edit under layer', true],
    ];
    for (const [subject, want] of expect) assert.equal(listed(subject), want, `${subject}: expected listed=${want}\n${r.stdout}`);
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
});

// Synthetic mirror of a downstream that gitignores .aai/ (the #636 reporter's shape, no private content): the
// vendored update and close-work-item close commits it records, plus controls that must stay listed.
test('TEST-6435 release audit omits gitignored-layer vendored updates and close-work-item closes in a downstream', () => {
  const dir = repo(['.claude/skills/aai-build/SKILL.md', '.codex/skills.local/README.md', 'SKILLS.md', 'README_AAI.md',
    'docs/INDEX.md', 'docs/USER_GUIDE.md', 'docs/product/x.md', 'docs/ai/EVENTS.jsonl', 'docs/issues/CHANGE-1-x.md',
    '.github/workflows/ci.yml']);
  try {
    put(dir, '.gitignore', '.aai/\n');
    git(dir, 'add', '-A'); git(dir, 'commit', '-qm', 'chore: ignore the vendored layer');
    git(dir, 'tag', 'v1');
    const pin = tail => `# AAI Pin\n\n- Source path: /src\n- Version: 1\n- Template commit: ${tail}\n- Canonical repo: x\n`;
    put(dir, '.aai/system/AAI_PIN.md', pin('0123456789abcdef0123456789abcdef01234567'));
    const closed = ref => `{"v":1,"ts":"2026-12-01T00:00:00Z","actor":"x","event":"work_item_closed","ref":"${ref}"}\n`;
    const change = (subject, files) => {
      for (const [rel, text] of Object.entries(files)) {
        if (rel === 'docs/ai/EVENTS.jsonl') fs.appendFileSync(path.join(dir, rel), text); else put(dir, rel, text);
      }
      git(dir, 'add', '-A');
      git(dir, 'commit', '-qm', subject);
    };
    change('chore(aai): update vendored AAI to v2 and re-run bootstrap', {'.claude/skills/aai-build/SKILL.md': 'v2\n',
      '.codex/skills.local/README.md': 'v2\n', 'SKILLS.md': 'v2\n', '.gitignore': '.aai/\n.aai-cache/\n', 'README_AAI.md': 'v2\n', 'docs/INDEX.md': 'v2\n'});
    change('chore(widget): close CHANGE-1 / SPEC-1 (close-work-item)', {'docs/product/x.md': 'delivered\n',
      'docs/USER_GUIDE.md': 'rolled up\n', 'docs/issues/CHANGE-1-x.md': 'status: done\n', 'docs/ai/EVENTS.jsonl': closed('widget')});
    change('chore(widget): renumber CHANGE-2 in the product page', {'docs/product/x.md': 'renumbered\n'});
    change('chore(gadget): close CHANGE-3 (close-work-item)', {'docs/product/x.md': 'gadget\n',
      '.claude/skills/aai-build/SKILL.md': 'hand edit\n', 'docs/ai/EVENTS.jsonl': closed('gadget')});
    change('ci: tighten the pipeline', {'.github/workflows/ci.yml': 'changed\n'});
    const notes = path.join(dir, '..', `${path.basename(dir)}.audit-notes`);
    fs.writeFileSync(notes, 'nothing relevant\n');
    const audit = () => run(process.execPath, [finish, '--root', dir, '--audit', notes], dir);
    const r = audit();
    assert.equal(r.status, 0, r.stderr);
    const expect = [
      ['chore(aai): update vendored AAI to v2 and re-run bootstrap', false],
      ['chore(widget): close CHANGE-1 / SPEC-1 (close-work-item)', false],
      ['chore(widget): renumber CHANGE-2 in the product page', true],
      ['chore(gadget): close CHANGE-3 (close-work-item)', true],
      ['ci: tighten the pipeline', true],
    ];
    for (const [subject, want] of expect) assert.equal(r.stdout.includes(subject), want, `${subject}: expected listed=${want}\n${r.stdout}`);
    // Without a sync-stamped pin in the checkout the repository is not a downstream: the layer commit is listed again.
    put(dir, '.aai/system/AAI_PIN.md', pin('<set by sync script>'));
    const source = audit();
    fs.rmSync(notes, {force: true});
    assert.equal(source.status, 0, source.stderr);
    assert.ok(source.stdout.includes('chore(aai): update vendored AAI to v2 and re-run bootstrap'), source.stdout);
    assert.ok(!source.stdout.includes('chore(widget): close CHANGE-1 / SPEC-1 (close-work-item)'), source.stdout);
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
});

// Review r2 NB-1: in a gitignored-layer downstream only paths aai-sync / aai-bootstrap write are exempt; a vendored
// update that also carries a hand edit of an instruction shim, harness settings or a project skill stays listed.
test('TEST-6436 gitignored-layer vendored update stays listed when it also edits a shim, settings or a project skill', () => {
  const dir = repo(['.claude/skills/aai-build/SKILL.md', '.claude/skills/project-deploy/SKILL.md', '.claude/skills/aai-project-deploy/SKILL.md', '.claude/settings.json',
    '.agents/skills/aai-loop/SKILL.md', '.gemini/skills/README.md', 'CLAUDE.md', 'AGENTS.md', 'SKILLS.md']);
  try {
    put(dir, '.gitignore', '.aai/\n');
    git(dir, 'add', '-A'); git(dir, 'commit', '-qm', 'chore: ignore the vendored layer');
    git(dir, 'tag', 'v1');
    put(dir, '.aai/system/AAI_PIN.md', '# AAI Pin\n\n- Template commit: 0123456789abcdef0123456789abcdef01234567\n');
    let n = 0;
    const update = (subject, extra) => {
      n++;
      put(dir, '.claude/skills/aai-build/SKILL.md', `v${n}\n`);
      put(dir, '.agents/skills/aai-loop/SKILL.md', `v${n}\n`);
      put(dir, '.gemini/skills/README.md', `v${n}\n`);
      put(dir, 'SKILLS.md', `v${n}\n`);
      for (const rel of extra) put(dir, rel, `hand edit ${n}\n`);
      git(dir, 'add', '-A'); git(dir, 'commit', '-qm', subject);
    };
    update('chore(aai): update vendored AAI to v2', []);
    update('chore(aai): update vendored AAI to v3 plus settings', ['.claude/settings.json']);
    update('chore(aai): update vendored AAI to v4 plus CLAUDE.md', ['CLAUDE.md']);
    update('chore(aai): update vendored AAI to v5 plus AGENTS.md', ['AGENTS.md']);
    update('chore(aai): update vendored AAI to v6 plus a project skill', ['.claude/skills/project-deploy/SKILL.md']);
    // Review r2 BLOCKING-1: AAI tells projects to name their own skills aai-project-<topic>; those are project-owned.
    update('chore(aai): update vendored AAI to v7 plus an aai-project skill', ['.claude/skills/aai-project-deploy/SKILL.md']);
    const notes = path.join(dir, '..', `${path.basename(dir)}.audit-notes`);
    fs.writeFileSync(notes, 'nothing relevant\n');
    const r = run(process.execPath, [finish, '--root', dir, '--audit', notes], dir);
    fs.rmSync(notes, {force: true});
    assert.equal(r.status, 0, r.stderr);
    const expect = [
      ['chore(aai): update vendored AAI to v2', false],
      ['chore(aai): update vendored AAI to v3 plus settings', true],
      ['chore(aai): update vendored AAI to v4 plus CLAUDE.md', true],
      ['chore(aai): update vendored AAI to v5 plus AGENTS.md', true],
      ['chore(aai): update vendored AAI to v6 plus a project skill', true],
      ['chore(aai): update vendored AAI to v7 plus an aai-project skill', true],
    ];
    for (const [subject, want] of expect) assert.equal(r.stdout.includes(subject + '\n') || r.stdout.includes(subject + ' ('), want, `${subject}: expected listed=${want}\n${r.stdout}`);
  } finally { fs.rmSync(dir, {recursive: true, force: true}); }
  // Ratchet: the exempt set mirrors what the writers write; a renamed step or a non-aai template skill fails here.
  const sync = fs.readFileSync(path.join(root, '.aai/scripts/aai-sync.mjs'), 'utf8');
  for (const call of ["stepSkillTree(ctx, '.claude/skills')", "stepSkillTree(ctx, '.agents/skills')", "stepIndex(ctx, '.codex/skills'", "stepIndex(ctx, '.gemini/skills'"]) {
    assert.ok(sync.includes(call), `aai-sync.mjs no longer has ${call}`);
  }
  const boot = fs.readFileSync(path.join(root, '.aai/scripts/aai-bootstrap.mjs'), 'utf8');
  assert.ok(boot.includes("const OUTPUT_PATHS = ['.claude/skills/AAI_DYNAMIC_SKILLS.md', '.codex/skills.local/README.md', '.gemini/skills.local/README.md'];"), 'aai-bootstrap.mjs OUTPUT_PATHS changed');
  for (const tree of ['.claude/skills', '.agents/skills']) {
    for (const name of fs.readdirSync(path.join(root, tree))) {
      if (!fs.statSync(path.join(root, tree, name)).isDirectory()) continue;
      assert.match(name, /^aai-/, `${tree}/${name} is a template skill not named aai-*`);
      assert.doesNotMatch(name, /^aai-project-/, `${tree}/${name} uses the project-owned aai-project-* prefix`);
    }
  }
});

test('TEST-6437 release audit names every commit it skips without notes on stderr, apart from the missing list', () => {
  const dir = repo(['docs/product/x.md', 'docs/product/y.md', 'README.md']);
  try {
    git(dir, 'tag', 'v1');
    const change = (message, rel, text) => {
      put(dir, rel, text);
      git(dir, 'add', '-A');
      git(dir, 'commit', '-qm', message);
      return git(dir, 'rev-parse', 'HEAD').slice(0, 12);
    };
    const close = change('chore(close): close scope', 'docs/product/x.md', 'closed\n');
    const explicit = change('docs: reword product page\n\nno-notes: wording only, no behaviour change', 'docs/product/y.md', 'reworded\n');
    const listedSha = change('docs: change readme', 'README.md', 'changed\n');
    // A cut payload is only shipped when a mode change makes CHANGELOG.md executable; the skip still names it.
    put(dir, 'CHANGELOG.md', '# Changelog\n\n## [unreleased]\n\n## [v2] — cut\n');
    git(dir, 'add', 'CHANGELOG.md');
    git(dir, 'update-index', '--chmod=+x', 'CHANGELOG.md');
    git(dir, 'commit', '-qm', 'chore(release): v2');
    const cutSha = git(dir, 'rev-parse', 'HEAD').slice(0, 12);
    const notes = path.join(dir, '..', `${path.basename(dir)}.audit-notes`);
    fs.writeFileSync(notes, 'nothing relevant\n');
    const r = run(process.execPath, [finish, '--root', dir, '--audit', notes], dir);
    fs.rmSync(notes, {force: true});
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stderr, new RegExp(`^NOTE: excluded ${close} chore\\(close\\): close scope \\(AAI ceremony commit\\)$`, 'm'), r.stderr);
    assert.match(r.stderr, new RegExp(`^NOTE: excluded ${explicit} docs: reword product page \\(wording only, no behaviour change\\)$`, 'm'), r.stderr);
    assert.match(r.stderr, new RegExp(`^NOTE: excluded ${cutSha} chore\\(release\\): v2 \\(previous release cut\\)$`, 'm'), r.stderr);
    assert.doesNotMatch(r.stderr, new RegExp(listedSha), 'a listed commit is not also noted as excluded');
    assert.doesNotMatch(r.stdout, /NOTE:|close scope|reword product page/, 'exclusions stay out of the missing list');
    assert.match(r.stdout, new RegExp(`^${listedSha} docs: change readme `, 'm'), r.stdout);
  } finally {
    fs.rmSync(dir, {recursive: true, force: true});
  }
});

test('TEST-6438 aai-release relays the audit NOTE lines on plan and check, and keeps other audit stderr private', async () => {
  const cut = await import(pathToFileURL(path.join(root, '.aai/scripts/release-cut.mjs')).href);
  const NOTE = 'NOTE: excluded 0123456789ab chore(close): close scope (AAI ceremony commit)';
  const fake = () => {
    const files = new Map([[path.join('/fake-root', 'CHANGELOG.md'), Buffer.from('# C\n\n## [unreleased] — a\n\nA\n')]]);
    const log = {out: [], err: []};
    const deps = {
      readFile: p => { if (!files.has(p)) throw Object.assign(new Error('ENOENT'), {code: 'ENOENT'}); return files.get(p); },
      writeFile: (p, d) => files.set(p, Buffer.from(String(d))), rename: () => {}, rm: p => files.delete(p),
      tmpdir: () => '/fake-tmp', git: () => ({status: 1, stdout: '', stderr: ''}),
      audit: () => ({status: 0, stdout: '', stderr: `${NOTE}\nchild debug chatter\n`}),
      out: l => log.out.push(l), err: l => log.err.push(l),
    };
    return {deps, log};
  };
  const plan = fake();
  assert.equal(cut.run(['plan', '--root', '/fake-root', '--version', 'v9', '--target-branch', 'main', '--launcher', 'sh'], plan.deps), 0);
  assert.deepEqual(plan.log.err, [NOTE]);
  const check = fake();
  assert.equal(cut.run(['check', '--root', '/fake-root', '--version', 'v9', '--launcher', 'sh', '--launcher-path', '/p/aai-release'], check.deps), 0);
  assert.deepEqual([check.log.out, check.log.err], [[], [NOTE]]);
});

// shim-hard-rules.test.mjs - node:test cases of spec-shim-hard-rules: the project-owned hard-rules file
// (docs/ai/project-overrides/hard-rules.md) rendered by aai-sync into a marked region near the top of every agent
// instruction shim, preserved on every sync, capped at 3072 bytes. Every case name starts with its TEST id; the suite
// tests/skills/test-aai-shim-hard-rules.sh selects them with --test-name-pattern.
//
// Safety: scratch directories are created and removed only through sync-reference.mjs (own prefix, ownership marker,
// re-verified before removal). Each sync runs as a child of node with every GIT_ and AAI_ variable removed, a source
// layer built under the scratch root (the real aai-sync.mjs, its libs and the real shims) and a target under the same
// root; nothing syncs into this checkout.

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { chmodSync, copyFileSync, existsSync, lstatSync, mkdirSync, readdirSync, readFileSync, readlinkSync, realpathSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { after, describe, test } from 'node:test';
import { fileURLToPath, pathToFileURL } from 'node:url';

import { createOwnScratch, removeOwnScratchAll } from './sync-reference.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..', '..');
const MODULE = path.join(ROOT, '.aai', 'scripts', 'aai-sync.mjs');
const MODULE_LIBS = ['resolve-base.mjs', 'gitignore-block.mjs', 'merge-hooks-json.mjs', 'owner-decision-citations.mjs'];
const SHIMS = ['AGENTS.md', 'CLAUDE.md', 'CODEX.md', 'GEMINI.md', '.github/copilot-instructions.md', '.cursor/rules/aai.mdc'];
const RULES_REL = 'docs/ai/project-overrides/hard-rules.md';
const OV_REL = 'docs/ai/project-overrides/copilot-instructions.project.md';
const START_PREFIX = '<!-- AAI-HARD-RULES:START';
const END = '<!-- AAI-HARD-RULES:END -->';
const OV_START = '<!-- AAI-PROJECT-OVERRIDES:START -->';
const OV_END = '<!-- AAI-PROJECT-OVERRIDES:END -->';
const CAP = 3072;
const RULES = '- Never deploy to production outside a release.\n- Never print secrets or tokens.\n- Ask before deleting data.\n';

const scratchDirs = [];
const scratch = (label) => {
  const dir = createOwnScratch(`hr-${label}-`);
  scratchDirs.push(dir);
  return dir;
};
after(() => {
  if (scratchDirs.length > 0) removeOwnScratchAll(scratchDirs.splice(0));
});

const read = (file) => readFileSync(file, 'utf8');
const write = (file, text) => {
  mkdirSync(path.dirname(file), { recursive: true });
  writeFileSync(file, text);
};

// makeSource(root): a source layer under root: the real sync module and its libs, the real six shims and README.md.
function makeSource(root) {
  const src = path.join(root, 'src');
  mkdirSync(path.join(src, '.aai', 'scripts', 'lib'), { recursive: true });
  copyFileSync(MODULE, path.join(src, '.aai', 'scripts', 'aai-sync.mjs'));
  for (const lib of MODULE_LIBS) copyFileSync(path.join(ROOT, '.aai', 'scripts', 'lib', lib), path.join(src, '.aai', 'scripts', 'lib', lib));
  for (const rel of [...SHIMS, 'README.md', '.aai/system/COPILOT_SHIM_SHIPPED.list', '.aai/system/RUNTIME_IGNORE.list']) {
    mkdirSync(path.dirname(path.join(src, rel)), { recursive: true });
    copyFileSync(path.join(ROOT, rel), path.join(src, rel));
  }
  return src;
}

// syncEnv(root): the caller's environment minus every GIT_ and AAI_ variable, no system git config, an empty global one.
function syncEnv(root) {
  const env = {};
  for (const [k, v] of Object.entries(process.env)) if (!k.startsWith('GIT_') && !k.startsWith('AAI_')) env[k] = v;
  const gitconfig = path.join(root, 'gitconfig');
  writeFileSync(gitconfig, '');
  return { ...env, GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: gitconfig, GIT_CEILING_DIRECTORIES: path.dirname(realpathSync(root)) };
}

// sync(root, src, target): one sync run as a child; the target must lie under the own scratch root.
function sync(root, src, target) {
  const realRoot = realpathSync(root);
  mkdirSync(target, { recursive: true });
  assert.ok(realpathSync(target).startsWith(realRoot + path.sep), `target ${target} outside the scratch root`);
  assert.ok(!realpathSync(target).startsWith(realpathSync(ROOT) + path.sep), 'target under this checkout');
  const r = spawnSync(process.execPath, [path.join(src, '.aai', 'scripts', 'aai-sync.mjs'), target], { cwd: root, env: syncEnv(root), encoding: 'utf8' });
  return { status: r.status, stdout: r.stdout, stderr: r.stderr };
}

// snapshot(dir): every path with its type and bytes hash, links not followed.
function snapshot(dir) {
  const rows = [];
  const walk = (d, rel) => {
    for (const name of readdirSync(d).sort()) {
      const full = path.join(d, name);
      const r = rel === '' ? name : `${rel}/${name}`;
      const st = lstatSync(full);
      if (st.isSymbolicLink()) rows.push(`${r}\tlink\t${readlinkSync(full)}`);
      else if (st.isDirectory()) {
        rows.push(`${r}\tdir`);
        walk(full, r);
      } else rows.push(`${r}\tfile\t${createHash('sha256').update(readFileSync(full)).digest('hex')}`);
    }
  };
  walk(dir, '');
  return rows;
}

// regionOf(text): the lines strictly between the one START line and the one END line, with their line numbers.
function regionOf(text) {
  const lines = text.split('\n');
  const starts = lines.flatMap((l, i) => (l.startsWith(START_PREFIX) ? [i] : []));
  const ends = lines.flatMap((l, i) => (l === END ? [i] : []));
  assert.equal(starts.length, 1, `one START marker (got ${starts.length})`);
  assert.equal(ends.length, 1, `one END marker (got ${ends.length})`);
  assert.ok(starts[0] < ends[0], 'START before END');
  return { start: starts[0], end: ends[0], body: lines.slice(starts[0] + 1, ends[0]).join('\n') };
}

const conflictReport = (target) => {
  const dir = path.join(target, 'docs', 'ai', 'reports');
  if (!existsSync(dir)) return '';
  return readdirSync(dir).filter((n) => n.startsWith('sync-conflicts-')).map((n) => read(path.join(dir, n))).join('\n');
};

const mod = () => import(pathToFileURL(MODULE).href);

// --- TEST-6640 (Spec-AC-01): no hard-rules file, shims exactly as today ------------------------------------------------
describe('TEST-6640 no hard-rules file leaves every shim as shipped', () => {
  test('TEST-6640 absent file: the six shims equal the source bytes and no HARD-RULES line is printed', () => {
    const root = scratch('absent');
    const src = makeSource(root);
    const t = path.join(root, 't');
    const r = sync(root, src, t);
    assert.equal(r.status, 0, r.stderr);
    for (const rel of SHIMS) assert.equal(read(path.join(t, rel)), read(path.join(src, rel)), `${rel} equals the source`);
    assert.ok(!/HARD-RULES/.test(r.stdout + r.stderr), 'no hard-rules output');
  });

  test('TEST-6640 a stale region with no file is removed with a NOTE and is not a conflict', () => {
    const root = scratch('stale');
    const src = makeSource(root);
    const t = path.join(root, 't');
    for (const rel of SHIMS) {
      const shipped = read(path.join(src, rel));
      write(path.join(t, rel), shipped.replace('\n\n', `\n\n${START_PREFIX} -->\nold rule\n${END}\n\n`));
    }
    const r = sync(root, src, t);
    assert.equal(r.status, 0, r.stderr);
    for (const rel of SHIMS) assert.equal(read(path.join(t, rel)), read(path.join(src, rel)), `${rel} back to the source`);
    assert.ok(r.stdout.split('\n').some((l) => l.includes('NOTE') && l.includes('AGENTS.md') && l.includes(RULES_REL)), `a NOTE names the removal: ${r.stdout}`);
    const report = conflictReport(t);
    for (const rel of ['AGENTS.md', 'CLAUDE.md', 'CODEX.md', 'GEMINI.md']) assert.ok(!report.includes(`- Path: ${rel}\n`), `${rel} is no conflict`);
  });
});

// --- TEST-6641 (Spec-AC-02): the file is rendered near the top of all six shims --------------------------------------
describe('TEST-6641 the hard-rules file is rendered into every shim', () => {
  test('TEST-6641 each shim carries one region with the generic lines and the file text, right after its title', () => {
    const root = scratch('render');
    const src = makeSource(root);
    const t = path.join(root, 't');
    write(path.join(t, RULES_REL), RULES);
    const r = sync(root, src, t);
    assert.equal(r.status, 0, r.stderr);
    for (const rel of SHIMS) {
      const text = read(path.join(t, rel));
      const { start, end, body } = regionOf(text);
      const lines = text.split('\n');
      const titleAt = lines.findIndex((l) => l.startsWith('# '));
      assert.equal(start, titleAt + 2, `${rel}: region starts right after the title and its blank line (line ${start + 1})`);
      assert.ok(start <= 10, `${rel}: region near the top (line ${start + 1})`);
      assert.ok(body.endsWith(RULES.replace(/\n$/, '')), `${rel}: the file text ends the region`);
      assert.match(body, /after context compaction/i, `${rel}: the re-read line`);
      assert.match(body, /\.aai\/AGENTS\.md/, `${rel}: names the canonical guide`);
      assert.match(body, /docs\/knowledge\/LEARNED\.md/, `${rel}: names LEARNED`);
      assert.match(body, /however it is phrased/i, `${rel}: the AAI-path line`);
      assert.equal(lines[end + 1], '', `${rel}: one blank line follows the region`);
      // without the region and the blank line after it, the shim is the shipped source
      const outside = lines.filter((_, i) => i < start || i > end + 1).join('\n');
      assert.equal(outside, read(path.join(src, rel)), `${rel}: outside the region the shim is the source`);
      const lineFor = r.stdout.split('\n').filter((l) => l.startsWith(`  HARD-RULES ${rel} (`));
      assert.equal(lineFor.length, 1, `${rel}: exactly one HARD-RULES line`);
    }
    const cursor = read(path.join(t, '.cursor/rules/aai.mdc'));
    assert.ok(cursor.startsWith('---\n'), 'the cursor rule still starts with its frontmatter');
  });
});

// --- TEST-6642 (Spec-AC-03): preserved and idempotent across syncs ---------------------------------------------------
describe('TEST-6642 the region survives every sync', () => {
  test('TEST-6642 a second sync changes nothing and records no conflict; an edit replaces the region', () => {
    const root = scratch('resync');
    const src = makeSource(root);
    const t = path.join(root, 't');
    write(path.join(t, RULES_REL), RULES);
    assert.equal(sync(root, src, t).status, 0);
    const first = Object.fromEntries(SHIMS.map((rel) => [rel, read(path.join(t, rel))]));
    const r2 = sync(root, src, t);
    assert.equal(r2.status, 0, r2.stderr);
    for (const rel of SHIMS) assert.equal(read(path.join(t, rel)), first[rel], `${rel}: unchanged by a re-sync`);
    const report = conflictReport(t);
    for (const rel of SHIMS) assert.ok(!report.includes(`- Path: ${rel}\n`), `${rel}: no conflict on re-sync`);
    write(path.join(t, RULES_REL), '- A changed rule.\n');
    assert.equal(sync(root, src, t).status, 0);
    for (const rel of SHIMS) {
      const { body } = regionOf(read(path.join(t, rel)));
      assert.ok(body.endsWith('- A changed rule.'), `${rel}: the edit is rendered`);
      assert.ok(!body.includes('Never deploy'), `${rel}: the old text is gone`);
    }
  });

  test('TEST-6642 Copilot project overrides and the hard-rules region are both kept, and neither leaks into the other', () => {
    const root = scratch('copilot');
    const src = makeSource(root);
    const t = path.join(root, 't');
    const shipped = read(path.join(src, '.github/copilot-instructions.md'));
    write(path.join(t, '.github/copilot-instructions.md'), `${shipped}\n---\n## Project Overrides (auto-merged)\n\n${OV_START}\nmy copilot rule\n${OV_END}\n`);
    write(path.join(t, RULES_REL), RULES);
    for (let i = 0; i < 2; i += 1) {
      const r = sync(root, src, t);
      assert.equal(r.status, 0, r.stderr);
      const text = read(path.join(t, '.github/copilot-instructions.md'));
      regionOf(text);
      assert.ok(text.includes(`${OV_START}\nmy copilot rule\n${OV_END}\n`), `run ${i + 1}: overrides kept`);
      assert.equal(read(path.join(t, OV_REL)), 'my copilot rule\n', `run ${i + 1}: the override file holds only the override`);
    }
  });

  test('TEST-6642 upgrade: a target holding the previous shipped Copilot shim plus a region takes the new shim, writes no override file and keeps one region', () => {
    const root = scratch('copilot-upgrade');
    const src = makeSource(root);
    const t = path.join(root, 't');
    write(path.join(t, RULES_REL), RULES);
    assert.equal(sync(root, src, t).status, 0);
    // the source ships a newer Copilot shim; the target still holds the previous one (listed as shipped) plus the region
    const newer = `${read(path.join(src, '.github/copilot-instructions.md'))}- A line added upstream.\n`;
    write(path.join(src, '.github/copilot-instructions.md'), newer);
    const r = sync(root, src, t);
    assert.equal(r.status, 0, r.stderr);
    assert.ok(!existsSync(path.join(t, OV_REL)), 'no override file is written');
    const text = read(path.join(t, '.github/copilot-instructions.md'));
    const { start, end } = regionOf(text);
    const lines = text.split('\n');
    assert.equal(lines.filter((_, i) => i < start || i > end + 1).join('\n'), newer, 'outside the region the shim is the newer source');
    assert.ok(!text.includes(OV_START), 'no overrides region is added');
  });

  test('TEST-6642 a shipped-identical Copilot shim with a region is not mistaken for project overrides', () => {
    const root = scratch('copilot-plain');
    const src = makeSource(root);
    const t = path.join(root, 't');
    write(path.join(t, RULES_REL), RULES);
    assert.equal(sync(root, src, t).status, 0);
    const r = sync(root, src, t);
    assert.equal(r.status, 0, r.stderr);
    assert.ok(!existsSync(path.join(t, OV_REL)), 'no override file is written');
    assert.ok(!read(path.join(t, '.github/copilot-instructions.md')).includes(OV_START), 'no overrides region is added');
  });
});

// --- TEST-6643 (Spec-AC-04): the cap and the refusals ---------------------------------------------------------------
describe('TEST-6643 the size cap and the invalid file refuse before any write', () => {
  test('TEST-6643 a file over 3072 bytes fails the sync with one clear line and writes nothing', () => {
    const root = scratch('cap');
    const src = makeSource(root);
    const t = path.join(root, 't');
    write(path.join(t, RULES_REL), `${'- rule\n'.repeat(Math.ceil((CAP + 1) / 7))}`.slice(0, CAP + 1));
    const before = snapshot(t);
    const r = sync(root, src, t);
    assert.equal(r.status, 1, `exit 1 (got ${r.status})`);
    assert.match(r.stderr, new RegExp(`${RULES_REL.replace(/[./]/g, '\\$&')} is ${CAP + 1} bytes`));
    assert.match(r.stderr, /3072/);
    assert.match(r.stderr, /nothing was written/);
    assert.deepEqual(snapshot(t), before, 'the target is unchanged');
  });

  test('TEST-6643 exactly 3072 bytes is accepted', () => {
    const root = scratch('cap-ok');
    const src = makeSource(root);
    const t = path.join(root, 't');
    write(path.join(t, RULES_REL), `${'x'.repeat(CAP - 1)}\n`);
    const r = sync(root, src, t);
    assert.equal(r.status, 0, r.stderr);
    regionOf(read(path.join(t, 'AGENTS.md')));
  });

  test('TEST-6643 a marker line inside the file is refused; an empty file renders nothing with a NOTE', () => {
    const root = scratch('invalid');
    const src = makeSource(root);
    const t = path.join(root, 't');
    write(path.join(t, RULES_REL), `- rule\n${END}\n`);
    const before = snapshot(t);
    const r = sync(root, src, t);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /marker/);
    assert.deepEqual(snapshot(t), before);
    write(path.join(t, RULES_REL), '- rule\n- \u0000\n');
    const rNul = sync(root, src, t);
    assert.equal(rNul.status, 1);
    assert.match(rNul.stderr, /NUL byte[^\n]*nothing was written/);
    write(path.join(t, RULES_REL), Buffer.from([0x2d, 0x20, 0xff, 0x0a]));
    const rBin = sync(root, src, t);
    assert.equal(rBin.status, 1);
    assert.match(rBin.stderr, /not UTF-8 text/);
    const outside = path.join(root, 'outside-rules.md');
    writeFileSync(outside, RULES);
    rmSync(path.join(t, RULES_REL));
    let linked = true;
    try {
      symlinkSync(outside, path.join(t, RULES_REL));
    } catch (e) {
      if (process.platform !== 'win32') throw e;
      linked = false; // a Windows runner without the symlink privilege
    }
    if (linked) {
      const rLink = sync(root, src, t);
      assert.equal(rLink.status, 1);
      assert.match(rLink.stderr, /not a regular file/);
      rmSync(path.join(t, RULES_REL));
    }
    assert.deepEqual(snapshot(t), before.filter((row) => !row.startsWith(`${RULES_REL}\t`)), 'no refusal wrote anything');
    // an untraversable override directory is refused, never read as "no hard rules" (POSIX, not as root)
    if (process.platform !== 'win32' && process.getuid?.() !== 0) {
      write(path.join(t, RULES_REL), RULES);
      const dir = path.join(t, path.dirname(RULES_REL));
      chmodSync(dir, 0o000);
      let rPerm;
      try {
        rPerm = sync(root, src, t);
      } finally {
        chmodSync(dir, 0o755);
      }
      assert.equal(rPerm.status, 1, rPerm.stdout);
      assert.match(rPerm.stderr, /cannot be read \(EACCES\)[^\n]*nothing was written/);
      rmSync(path.join(t, RULES_REL));
    }
    write(path.join(t, RULES_REL), '\n  \n');
    const r2 = sync(root, src, t);
    assert.equal(r2.status, 0, r2.stderr);
    assert.ok(r2.stdout.split('\n').some((l) => l.includes('NOTE') && l.includes(RULES_REL) && /empty/.test(l)), 'a NOTE names the empty file');
    for (const rel of SHIMS) assert.equal(read(path.join(t, rel)), read(path.join(src, rel)), `${rel}: no region`);
  });
});

// --- TEST-6644 (Spec-AC-05): shims stay far below Codex's project_doc_max_bytes ----------------------------------------
describe('TEST-6644 shim size budget', () => {
  test('TEST-6644 with a file at the cap every shim stays under 8192 bytes (Codex default limit 32768)', () => {
    const root = scratch('budget');
    const src = makeSource(root);
    const t = path.join(root, 't');
    write(path.join(t, RULES_REL), `${'- a long hard rule line that fills the cap.\n'.repeat(80)}`.slice(0, CAP));
    assert.equal(sync(root, src, t).status, 0);
    for (const rel of SHIMS) {
      regionOf(read(path.join(t, rel)));
      const n = readFileSync(path.join(t, rel)).length;
      assert.ok(n < 8192, `${rel}: ${n} bytes`);
    }
  });
});

// --- TEST-6645 (Spec-AC-06): the pure helpers ------------------------------------------------------------------------
describe('TEST-6645 render, strip and insert helpers', () => {
  test('TEST-6645 insert places the region after the title or the frontmatter title, strip undoes it, CRLF and duplicates are handled', async () => {
    const { renderHardRulesRegion, insertHardRulesRegion, stripHardRulesRegion, HARD_RULES_MAX_BYTES } = await mod();
    assert.equal(HARD_RULES_MAX_BYTES, CAP);
    const region = renderHardRulesRegion('- r1\n- r2');
    assert.ok(region.startsWith(START_PREFIX) && region.endsWith(`${END}\n`));
    const md = Buffer.from('# Title\n\nBody line.\n');
    const withRegion = insertHardRulesRegion(md, region).toString('utf8');
    assert.equal(withRegion, `# Title\n\n${region}\nBody line.\n`);
    assert.equal(stripHardRulesRegion(Buffer.from(withRegion)).toString('utf8'), md.toString('utf8'));
    assert.equal(insertHardRulesRegion(Buffer.from(withRegion), region).toString('utf8'), withRegion, 'idempotent');
    const fm = Buffer.from('---\na: 1\n---\n\n# H\n\nText\n');
    assert.equal(insertHardRulesRegion(fm, region).toString('utf8'), `---\na: 1\n---\n\n# H\n\n${region}\nText\n`);
    const plain = Buffer.from('no title here\n');
    assert.equal(insertHardRulesRegion(plain, region).toString('utf8'), `${region}\nno title here\n`);
    const crlf = Buffer.from(`# T\r\n\r\n${START_PREFIX} -->\r\nold\r\n${END}\r\n\r\nBody\r\n`);
    assert.equal(stripHardRulesRegion(crlf).toString('utf8'), '# T\r\n\r\nBody\r\n');
    const twice = Buffer.from(`# T\n\n${START_PREFIX} -->\na\n${END}\n\n${START_PREFIX} -->\nb\n${END}\n\nBody\n`);
    assert.equal(stripHardRulesRegion(twice).toString('utf8'), '# T\n\nBody\n');
    const open = Buffer.from(`# T\n\n${START_PREFIX} -->\nno end\n`);
    assert.equal(stripHardRulesRegion(open).toString('utf8'), open.toString('utf8'), 'an unterminated START is left alone');
    const crlfIn = Buffer.from('# T\r\n\r\nBody\r\n');
    const crlfOut = insertHardRulesRegion(crlfIn, region);
    assert.equal(stripHardRulesRegion(crlfOut).toString('utf8'), crlfIn.toString('utf8'), 'CRLF text round-trips');
    const noLf = Buffer.from('# T\n\nlast line without LF');
    const noLfOut = insertHardRulesRegion(noLf, region);
    assert.ok(noLfOut.toString('utf8').endsWith('last line without LF'), 'a missing final LF stays missing');
    assert.equal(stripHardRulesRegion(noLfOut).toString('utf8'), noLf.toString('utf8'));
    const utf = renderHardRulesRegion('- caf\u00e9 na\u00efve \u2014 \u65e5\u672c');
    assert.ok(insertHardRulesRegion(md, utf).toString('utf8').includes('- caf\u00e9 na\u00efve \u2014 \u65e5\u672c'), 'UTF-8 text survives');
  });
});

// --- TEST-6646 (Spec-AC-07): the canon carries the generic rules ------------------------------------------------------
describe('TEST-6646 canon and sub-agent guidance', () => {
  test('TEST-6646 .aai/AGENTS.md carries the re-read and AAI-path rules; SUBAGENT_PROTOCOL tells briefs to carry the hard rules', () => {
    const agents = read(path.join(ROOT, '.aai', 'AGENTS.md'));
    assert.match(agents, /after context compaction[^\n]*re-read[^\n]*\.aai\/AGENTS\.md[^\n]*LEARNED/i, 'AGENTS.md: the re-read rule');
    assert.match(agents, /however it is phrased/i, 'AGENTS.md: the AAI-path rule');
    assert.match(agents, /docs\/ai\/project-overrides\/hard-rules\.md/, 'AGENTS.md: names the hard-rules file');
    const proto = read(path.join(ROOT, '.aai', 'SUBAGENT_PROTOCOL.md'));
    assert.match(proto, /docs\/ai\/project-overrides\/hard-rules\.md/, 'SUBAGENT_PROTOCOL.md: names the hard-rules file');
    assert.match(proto, /verbatim/i, 'SUBAGENT_PROTOCOL.md: verbatim in the brief');
  });
});

// tests-audit-core.mjs — the engine behind /aai-tests-audit
// (CHANGE tests-audit-with-remediation).
//
// It classifies the repository's tests into five finding classes and decides,
// per finding, whether a removal could be proven safe:
//
//   orphan           a framework suite without a suite-map row, a test file no
//                    runner references, or a shell test_* function with no call
//                    site in its own file
//   duplicate        a test_* function defined twice in one file (the later
//                    definition shadows the earlier one), or two test_*
//                    functions whose bodies are identical after normalization
//                    and read the same suite variable values
//   stale            a test references a .aai script or prompt that does not
//                    exist, or a document id no docs/ file carries
//   never-failing    mutation records exist for the test and none is RED, or
//                    every line of a test_* body only logs, echoes or does
//                    nothing
//   always-skipping  the same SKIP line in every recorded run of a suite
//
// Traceability (test -> acceptance criteria) has two sources: the
// test-canon Phase 1 matrix (buildTraceability, shared with /aai-test-canon,
// read-only here) and the Test Plan rows of docs/specs, docs/issues and
// docs/rfc. Mutation evidence is the v1 records of the mutation gate
// (docs/ai/tdd/<spec>/mutation-<TEST-id>.txt, lib/mutation-record.mjs).
//
// DISPOSITION of a finding:
//   untraced          no criterion is known for the test: kept untouched
//   suspect           a criterion or a caught mutation has no remaining
//                     covering test, or the test has no mutation evidence
//   remove-candidate  every criterion and every caught mutation is covered by
//                     a remaining test; the proof is recorded on the finding
// Only a file-level remove-candidate can enter a remediation batch (git mv
// moves files; a function inside a suite is reported, never edited).
//
// Node stdlib only (docs/TECHNOLOGY.md).

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { parseFrontmatter, parseTestPlanTable, toPosix } from './docs-model.mjs';
import { parseRecord, canonicalizeMutation } from './mutation-record.mjs';
import { buildTraceability, findCoveredCriteria } from './test-canon-core.mjs';
import { parseSuiteMap } from '../select-suites.mjs';

export const ARCHIVE_DIR = 'tests/_archive';
export const STATE_DIR = 'docs/ai/tests-audit';
export const BATCH_PATH = `${STATE_DIR}/batch.json`;
export const LEDGER_PATH = `${STATE_DIR}/ledger.jsonl`;
export const SUITE_MAP_PATH = 'tests/skills/suite-map.yaml';
export const SUITE_WEIGHTS_PATH = 'tests/skills/suite-weights.tsv';
export const CLASSES = ['orphan', 'duplicate', 'stale', 'never-failing', 'always-skipping'];

const TEST_ROOTS = ['tests'];
const EXCLUDED_PREFIXES = ['tests/_archive/', 'tests/fixtures/', 'tests/skills/fixtures/', 'tests/skills/results/', 'tests/canonical/'];
const RUNNER_FILES_NOT_TESTS = new Set(['tests/skills/test-framework.sh']);
const DOC_DIRS_FOR_TEST_PLANS = ['docs/specs', 'docs/issues', 'docs/rfc'];
const DOC_ID_RE = /\b(SPEC|CHANGE|RFC|ISSUE|FEAT|PRD|HOTFIX|TECHDEBT|DEBT|RES|RESEARCH)-(\d{4})\b/g;
// A path counts only where the test resolves it against the real checkout
// ($PROJECT_ROOT/.aai/..., path.join(ROOT, '.aai/...')): a bare path is
// almost always fixture content a test writes into its own scratch tree.
const AAI_PATH_RE = /(?:\$\{?[A-Z_]*ROOT\}?\/|\$\{?[A-Z_]*REPO[A-Z_]*\}?\/|\$\{?SCRIPT_DIR\}?\/\.\.\/\.\.\/|\bROOT\b[^'"\n]{0,4}['"]\/?|\$\{[A-Za-z_]*[Rr]oot\}\/)(\.aai\/(?:scripts\/(?:lib\/)?[A-Za-z0-9_.-]+\.(?:mjs|sh|ps1|js|py)|[A-Z][A-Z0-9_]*\.prompt\.md))/g;
// A line that names a path in order to say it is gone is evidence of a
// retirement check, not of a stale reference.
const ABSENCE_WORDS_RE = /retired|removed|absent|deleted|no longer|not exist|must not|legacy|! -[ef] /i;
const MIN_DUP_BODY_LINES = 4;
const TERMINAL_NOT_GREEN = new Set(['deferred', 'dropped', 'rejected']);

function sha(s) { return crypto.createHash('sha256').update(s).digest('hex'); }
function rel(root, abs) { return toPosix(path.relative(root, abs)); }
function readText(abs) { try { return fs.readFileSync(abs, 'utf8'); } catch { return null; } }
function isExcluded(r) { return EXCLUDED_PREFIXES.some((p) => r.startsWith(p)); }

export function findingId(cls, file, unit, detail = '') {
  return `${cls}-${sha(`${file}#${unit}#${detail}`).slice(0, 8)}`;
}

// ---------------------------------------------------------------- discovery

function walkFiles(root, dir, out = []) {
  const abs = path.join(root, dir);
  let entries;
  try { entries = fs.readdirSync(abs, { withFileTypes: true }); } catch { return out; }
  for (const e of entries.sort((a, b) => a.name.localeCompare(b.name))) {
    const r = toPosix(path.join(dir, e.name));
    if (e.isDirectory()) {
      if (isExcluded(`${r}/`) || e.name === 'node_modules' || e.name === '.git') continue;
      walkFiles(root, r, out);
    } else if (e.isFile()) {
      out.push(r);
    }
  }
  return out;
}

// A test file: a framework suite (tests/skills/test-*.sh), a Pester file
// (*.Tests.ps1), a node test (*.test.mjs) or a self-hosting script.
export function isTestFile(r) {
  if (isExcluded(r) || RUNNER_FILES_NOT_TESTS.has(r)) return false;
  const base = path.posix.basename(r);
  if (/^test-[A-Za-z0-9_.-]+\.sh$/.test(base)) return true;
  if (/\.Tests\.ps1$/.test(base)) return true;
  if (/\.test\.mjs$/.test(base)) return true;
  if (r.startsWith('tests/self-hosting/') && /\.(sh|ps1|mjs|py)$/.test(base)) return true;
  return false;
}

export function isFrameworkSuite(r) {
  return /^tests\/skills\/test-aai-[A-Za-z0-9_.-]+\.sh$/.test(r);
}

export function suiteNameOf(r) {
  const m = r.match(/^tests\/skills\/test-(.+)\.sh$/);
  return m ? m[1] : null;
}

// Shell test functions: `test_name() {` or `function test_name {`, column 0
// or indented. The body ends at the first line that is exactly `}`.
export function parseShellFunctions(content) {
  const lines = content.split('\n');
  const out = [];
  const headRe = /^\s*(?:function\s+)?(test_[A-Za-z0-9_]+)\s*(?:\(\s*\))?\s*\{\s*(?:#.*)?$/;
  for (let i = 0; i < lines.length; i += 1) {
    const m = lines[i].match(headRe);
    if (!m) continue;
    let end = i + 1;
    while (end < lines.length && lines[end] !== '}') end += 1;
    out.push({ name: m[1], line: i + 1, body: lines.slice(i + 1, end) });
  }
  return out;
}

// Blank out heredoc bodies (keeping line numbers): a test that WRITES a
// fixture suite must not have the fixture's functions read as its own.
// onUnclosed(line, word) is called when the file ends inside a body: the rest
// of the file was blanked, perhaps after a word that only looks like a heredoc.
export function stripHeredocs(content, onUnclosed = () => {}) {
  const lines = content.split('\n');
  let term = null; let dash = false; let opened = 0;
  for (let i = 0; i < lines.length; i += 1) {
    if (term !== null) {
      const t = dash ? lines[i].replace(/^\t+/, '') : lines[i];
      lines[i] = '';
      if (t.trim() === term) term = null;
      continue;
    }
    const m = lines[i].match(/<<(-?)\s*(['"]?)([A-Za-z_][A-Za-z0-9_]*)\2/);
    if (m && !/<<<|\(\(/.test(lines[i])) { term = m[3]; dash = m[1] === '-'; opened = i + 1; }
  }
  if (term !== null) onUnclosed(opened, term);
  return lines.join('\n');
}

// ---- when two test bodies are the same test. The text rules below are no Bash
// parser. In doubt they see a difference: a missed duplicate costs a manual
// look, a false one invites removing a live test.

// Reads shell text on from a stack of open quotes and parentheses; a $( inside
// double quotes opens a level of its own. Stops at a comment.
function scanShell(text, open) {
  for (let i = 0; i < text.length; i += 1) {
    const c = text[i];
    const top = open[open.length - 1];
    if (top === "'") { if (c === "'") open.pop(); } else if (c === '\\') i += 1;
    else if (top === '"' ? c === '"' : c === ')' && top === '(') open.pop();
    else if (c === '`') { if (top === '`') open.pop(); else open.push(c); }
    else if (top === '"') { if (c === '$' && text[i + 1] === '(') { open.push('('); i += 1; } }
    else if (c === '"' || c === "'" || c === '(') open.push(c);
    else if (c === '#' && (i === 0 || /\s/.test(text[i - 1]))) return text.slice(0, i);
  }
  return text;
}

// A command that only reports: a log helper, or an echo/printf that starts
// with a verdict word, up to the next operator or command substitution. A
// TEST id there is a label. Anywhere else it is data and is compared.
const MESSAGE_RE = /(?:^|;|&&|\|\||\{|\b(?:then|else|do)\b)\s*(?:log_(?:pass|passed|fail|info|skip|warn|success|error|ok)\b|(?:fail|pass|ok|skip)\s|(?:echo|printf)\s+["']?(?:PASS|FAIL|SKIP|INFO|WARN|ERROR|OK|ok|not ok)\b)(?:[^;&|`$]|\$(?!\())*/g;
const PIPED_OR_WRITTEN = String.raw`(?:(?<!\|)\|(?!\|)|(?<![-=])>(?!&2|\s*\/dev\/null))`;
const PIPED_OR_WRITTEN_RE = new RegExp(PIPED_OR_WRITTEN);
const CAPTURING_RE = new RegExp(String.raw`(?:^|[\s;])(?:\}|\)|done|fi|esac)(?=[\s;|>\d]).*${PIPED_OR_WRITTEN}|^exec\b|^(?:function\s+)?[\w:.-]+\s*\(\s*\)|^function\s`);

// Whether a body may send a message somewhere other than the log: a block that
// is piped or written, an exec, an inner function, or a quote, substitution or
// subshell that spans lines. Then every id in it is data.
function capturesOutput(lines) {
  return lines.some((t) => {
    const open = [];
    scanShell(t, open);
    return open.length > 0 || CAPTURING_RE.test(t);
  });
}

// Only a message outside every quote, substitution and subshell is masked.
function maskMessageIds(line) {
  const inside = (at) => { const open = []; scanShell(line.slice(0, at), open); return open.length > 0; };
  return line.replace(MESSAGE_RE, (msg, at) => (inside(at) || PIPED_OR_WRITTEN_RE.test(line.slice(at)) ? msg : msg.replace(/TEST-\d+/g, 'TEST-#')));
}

// Whether each line is a comment. A # line inside an open quote is text.
function commentLines(lines) {
  const open = [];
  return lines.map((line) => {
    const quoted = ["'", '"'].includes(open[open.length - 1]);
    if (!quoted && line.trim().startsWith('#')) return true;
    scanShell(line, open);
    return false;
  });
}

// The body as compared: no comments or spacing, continued lines joined, its
// own name and its message ids masked, heredoc text kept as written; and the
// names it mentions that it does not declare itself.
function normalizeBody(fn, rawLines) {
  const code = [];
  const heredoc = [];
  const comment = commentLines(fn.body);
  let open = '';
  fn.body.forEach((line, i) => {
    const t = line.trim();
    const raw = rawLines[fn.line + i];
    if (!t && raw && raw.trim()) heredoc.push(raw);
    if (!t || (!open && comment[i])) return;
    if (/(?:^|[^\\])\\$/.test(t)) { open += `${t.slice(0, -1)} `; return; }
    code.push(open + t);
    open = '';
  });
  if (open) code.push(open);
  const mask = capturesOutput(code) ? (t) => t : maskMessageIds;
  const lines = [...code.map((t) => mask(t).split(fn.name).join('<self>').replace(/\s+/g, ' ')), ...heredoc];
  const shadowed = shadowedNames(fn);
  return { lines, mentions: [...new Set(lines.flatMap((l) => [...namesRead(l)]))].filter((n) => !shadowed.has(n)) };
}

// The statement text from a position on, over as many lines as it spans. The
// quote is the one already open there, as in export "NAME=value".
function valueFrom(lines, i, at, quote) {
  const open = quote ? [quote] : [];
  let value = scanShell(lines[i].slice(at), open);
  for (let j = i + 1; j < lines.length && (open.length > 0 || value.endsWith('\\')); j += 1) value += `\n${scanShell(lines[j], open)}`;
  return value.replace(/\s+/g, ' ').trim();
}

// Every value a file gives a variable outside its test_* functions, as
// written: name -> [value text]. An empty initialisation is no value, and a
// mktemp directory is the same value whatever its template.
function suiteVariables(content, fns) {
  const lines = content.split('\n');
  for (const fn of fns) lines.fill('', fn.line - 1, fn.line + fn.body.length);
  const vars = new Map();
  const give = (name, value) => vars.set(name, [...(vars.get(name) || []), value]);
  lines.forEach((line, i) => {
    if (/^\s*#/.test(line)) return;
    const local = line.match(/^\s*local\s[^;&|]*/);
    for (const m of line.matchAll(/(?:^|[\s;&({]|(["']))([A-Za-z_]\w*)(?:\[(?:[^[\]]|\[[^\]]*\])*\])?\+?=/g)) {
      if (local && m.index < local[0].length) continue;
      const value = valueFrom(lines, i, m.index + m[0].length, m[1]).replace(/\$\(mktemp\b[^()]*\)/g, '<mktemp>');
      if (!/^(?:""|'')?(?:\s*;.*)?$/.test(value)) give(m[2], value);
    }
    for (const m of line.matchAll(/\$\{([A-Za-z_]\w*):?=/g)) give(m[1], valueFrom(lines, i, 0));
    for (const m of line.matchAll(/\b(?:for|select|printf\s+-v)\s+([A-Za-z_]\w*)/g)) give(m[1], valueFrom(lines, i, 0));
    for (const m of line.matchAll(/\b(?:read|mapfile|readarray|getopts)\s([^;|&<]*)/g)) {
      for (const name of wordsOf(m[1])) give(name, valueFrom(lines, i, 0));
    }
  });
  return vars;
}

const wordsOf = (text) => new Set(text.match(/[A-Za-z_]\w*/g) || []);

// The names a text may read: after a $; any word where Bash or a child reads
// a variable without one (arithmetic, [[ ]], an expansion, a subscript, let,
// process.env); and any other word that stands alone outside a message, so not
// an option letter, an escape or part of a file name.
function namesRead(text) {
  const names = new Set();
  const take = (re, src) => { for (const m of src.matchAll(re)) for (const w of wordsOf(m[1])) names.add(w); };
  take(/\$\{?[#!]?([A-Za-z_]\w*)/g, text);
  take(/\(\((.*)/g, text);
  take(/\$\{([^}]*)/g, text);
  take(/\w\[([^\]]*)\]/g, text);
  take(/\blet\s(.*)/g, text);
  take(/\benv\.([A-Za-z_]\w*)/g, text);
  take(/\[\[\s(.*?)\s\]\]/g, text.replace(/\s-[a-z]+(?=\s)/g, ' '));
  take(/(?<![\w.\/\\%-])([A-Za-z_]\w*)(?![\w.\/-])/g, text.replace(MESSAGE_RE, ' '));
  return names;
}

// The names a body declares local before any other use of them: a top-level
// `local` line that mentions the name once, as a declaration.
function shadowedNames(fn) {
  const comment = commentLines(fn.body);
  const code = fn.body.filter((l, i) => l.trim() && !comment[i]);
  const indent = code.length ? code[0].match(/^\s*/)[0] : '';
  const seen = new Set();
  const shadowed = new Set();
  for (const line of code) {
    if (line.startsWith(`${indent}local `)) {
      const declared = line.slice(indent.length + 5).match(/^(?:\s+(?:-\w+|[A-Za-z_]\w*(?:=(?:"(?:[^"`$]|\$(?!\())*"|'[^']*'|[^\s"'`();&|]*))?)(?=[\s;]|$))*/)[0];
      for (const [, n] of declared.replace(/"[^"]*"|'[^']*'/g, '').matchAll(/\s([A-Za-z_]\w*)/g)) {
        if (!seen.has(n) && line.match(new RegExp(`\\b${n}\\b`, 'g')).length === 1) shadowed.add(n);
      }
    }
    for (const w of wordsOf(line)) seen.add(w);
  }
  return shadowed;
}

// The suite variables a body mentions, followed through the values that
// mention further ones, each with every value the file gives it. The same text
// over another value (another prompt file, another script) is another test.
function suiteValuesRead(norm, vars) {
  const read = new Map();
  const queue = [...norm.mentions];
  for (const n of queue) {
    if (read.has(n) || !vars.has(n)) continue;
    read.set(n, `${n}=${vars.get(n).join('\u0000')}`);
    for (const value of vars.get(n)) queue.push(...namesRead(value));
  }
  return [...read.values()].sort();
}

// ---- when a test checks nothing. An allow list of whole lines: in doubt a line
// may fail, because a false finding invites removing a live test. An argument
// is a quoted text without an expansion, or a plain word.
const INERT_LINE_RE = /^\s*(?:(?:log_info|log_pass|echo)(?:\s+(?:"[^"$`\\]*"|'[^']*'|[\w.,:/=-]+))*|:|true)\s*$/;

// The lines that may be the text of a fixture: every heredoc, where any << with
// a delimiter counts as an opener and runs to its exact terminator or to the end
// of the file, and every line that starts inside an open quote or parenthesis.
function maybeFixtureLines(lines) {
  const inside = new Set();
  lines.forEach((line, i) => {
    for (const m of line.matchAll(/(?<!<)<<(-?)(?!<)\s*((?:'[^']*'|"[^"]*"|\\.|[^\s;|&<>()'"\\])+)/g)) {
      const word = m[2].replace(/['"\\]/g, '');
      for (let j = i + 1; j < lines.length && (m[1] ? lines[j].replace(/^\t+/, '') : lines[j]) !== word; j += 1) inside.add(j);
    }
  });
  const open = [];
  lines.forEach((line, i) => {
    if (inside.has(i)) return;
    if (open.length > 0) inside.add(i);
    scanShell(line, open);
  });
  return inside;
}

// The number of inert lines of a test that has no other line, else 0. It reads
// the raw file: parseShellFunctions saw a text whose heredocs were blanked. A
// name that is defined twice, or whose output a line may capture, is not judged.
// leftOut collects what these two exclusions skipped, for the report.
function uncheckedLines(fn, rawLines, inside, leftOut) {
  const end = fn.line + fn.body.length;
  // A function that only holds a heredoc has a check line: name just the ones
  // whose head stands in a region.
  if (inside.has(fn.line - 1)) leftOut.region.push(fn.name);
  if (rawLines[end] !== '}') return 0;
  for (let at = fn.line - 1; at <= end; at += 1) if (inside.has(at)) return 0;
  let n = 0;
  for (const line of rawLines.slice(fn.line, end)) {
    if (!line.trim() || line.trim().startsWith('#')) continue;
    if (!INERT_LINE_RE.test(line)) return 0;
    n += 1;
  }
  const named = rawLines.filter((l) => new RegExp(`\\b${fn.name}\\b`).test(l));
  const defined = named.join('\n').match(new RegExp(`\\bfunction\\s+${fn.name}\\b|\\b${fn.name}\\s*\\(\\s*\\)`, 'g')) || [];
  if (defined.length > 1 || named.some((l) => /\$\(|`|<\(/.test(l) || PIPED_OR_WRITTEN_RE.test(l))) {
    if (n && !leftOut.reader.includes(fn.name)) leftOut.reader.push(fn.name);
    return 0;
  }
  return n;
}

function hasDynamicDispatch(content) {
  return /declare\s+-F|compgen\s+-A\s+function|typeset\s+-f/.test(content);
}

// `"test_${t}"` over a list of name suffixes: a call site is the suffix.
function hasPrefixDispatch(content) {
  return /test_\$\{?[A-Za-z_]/.test(content);
}

function countOccurrences(hay, needle) {
  let n = 0; let i = hay.indexOf(needle);
  while (i !== -1) { n += 1; i = hay.indexOf(needle, i + needle.length); }
  return n;
}

// ----------------------------------------------------------- traceability

function firstPath(cell) {
  const m = String(cell || '').match(/[A-Za-z0-9_./-]+\.(?:sh|mjs|ps1|py|js)/);
  return m ? m[0] : null;
}

// Test Plan rows of every spec/intake/RFC: file -> [{ key, spec, testId, ac }].
export function collectTestPlanRows(root) {
  const byFile = new Map();
  const bySpecTest = new Map();
  const specPaths = new Map();
  for (const dir of DOC_DIRS_FOR_TEST_PLANS) {
    for (const r of walkFiles(root, dir)) {
      if (!r.endsWith('.md')) continue;
      const content = readText(path.join(root, r));
      if (!content || !/##\s+Test Plan/i.test(content)) continue;
      const fm = parseFrontmatter(content) || {};
      const specId = fm.id || path.posix.basename(r, '.md');
      specPaths.set(specId, r);
      const tp = parseTestPlanTable(content);
      for (const row of tp.rows) {
        // a row that will never run green (review round 1 NB-2) is no coverage
        if (TERMINAL_NOT_GREEN.has(String(row.statusCell || '').trim().toLowerCase())) continue;
        const file = firstPath(row.fileCell);
        const acs = (String(row.acCell).match(/[A-Za-z]+-AC-[A-Za-z0-9-]+|\bAC-\d+\b/g) || []);
        const entry = { spec: specId, testId: row.testId, acs: acs.map((a) => `${specId}/${a}`) };
        bySpecTest.set(`${specId}/${row.testId}`, entry);
        if (!file) continue;
        if (!byFile.has(file)) byFile.set(file, []);
        byFile.get(file).push(entry);
      }
    }
  }
  return { byFile, bySpecTest, specPaths };
}

// The test-canon Phase 1 matrix, read-only: file -> [canon criterion keys].
function canonCriteriaByFile(root) {
  const t = buildTraceability(root, { warn: () => {} });
  const out = new Map();
  for (const [r, m] of Object.entries(t.matrix)) {
    const file = toPosix(r);
    const keys = [];
    for (const domain of m.domains) {
      const criteria = t.criteriaMap[domain] || [];
      const tf = t.testFiles.find((x) => toPosix(x.rel) === file);
      if (!tf) continue;
      for (const i of findCoveredCriteria([{ rel: file, content: tf.content }], criteria, domain)) {
        keys.push(`canon:${domain}/AC-${domain}-${i + 1}`);
      }
    }
    if (keys.length) out.set(file, keys);
  }
  return { byFile: out, degraded: t.degraded, mapped: Object.values(t.matrix).filter((m) => m.domains.length > 0).length, scanned: t.testFiles.length };
}

// ------------------------------------------------------- mutation evidence

export function collectMutationRecords(tddDir) {
  const records = [];
  const notes = [];
  if (!tddDir || !fs.existsSync(tddDir)) return { records, notes, present: false };
  for (const spec of fs.readdirSync(tddDir, { withFileTypes: true })) {
    if (!spec.isDirectory()) continue;
    const dir = path.join(tddDir, spec.name);
    for (const f of fs.readdirSync(dir).sort()) {
      // live records only: mutation-TEST-<n>.txt (rotated copies carry a stamp)
      if (!/^mutation-TEST-\d+\.txt$/.test(f)) continue;
      const parsed = parseRecord(readText(path.join(dir, f)) || '');
      if (!parsed.ok) { notes.push(`malformed mutation record ${spec.name}/${f}: ${parsed.error}`); continue; }
      const fl = parsed.fields;
      records.push({
        path: `${spec.name}/${f}`, spec: fl.spec_id, testId: fl.test_id, suite: fl.suite,
        selector: fl.selector, target: fl.target, mutation: fl.mutation, verdict: fl.verdict,
        key: `${fl.target}\u0000${canonicalizeMutation(fl.mutation)}`,
      });
    }
  }
  return { records, notes, present: true };
}

// ----------------------------------------------------------- run results

// results/<run>/<suite>.log and .result (written by test-framework.sh).
export function collectRunResults(resultsDir) {
  const suites = new Map(); // suite -> { runs, skipRuns: Map(msg -> n), resultSkip }
  if (!resultsDir || !fs.existsSync(resultsDir)) return { suites, present: false, runs: 0 };
  let runs = 0;
  for (const run of fs.readdirSync(resultsDir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    if (!run.isDirectory() || !/^test-\d/.test(run.name)) continue;
    runs += 1;
    const dir = path.join(resultsDir, run.name);
    for (const f of fs.readdirSync(dir)) {
      if (!f.endsWith('.log')) continue;
      const suite = f.slice(0, -4);
      const log = readText(path.join(dir, f)) || '';
      const result = (readText(path.join(dir, `${suite}.result`)) || '').trim();
      if (!suites.has(suite)) suites.set(suite, { runs: 0, skipRuns: new Map(), resultSkip: 0 });
      const s = suites.get(suite);
      s.runs += 1;
      if (result === 'SKIP') s.resultSkip += 1;
      const seen = new Set();
      for (const line of log.split('\n')) {
        const m = line.match(/^\s*(?:\[SKIP\]|SKIP:?)\s+(.*\S)/);
        if (!m) continue;
        const msg = m[1].replace(/\(\d+(?:\.\d+)?s\)/g, '').trim();
        seen.add(msg);
      }
      for (const msg of seen) s.skipRuns.set(msg, (s.skipRuns.get(msg) || 0) + 1);
    }
  }
  return { suites, present: true, runs };
}

// ---------------------------------------------------------------- the scan

function collectDocIds(root) {
  const ids = new Set();
  const max = {};
  for (const r of walkFiles(root, 'docs')) {
    const base = path.posix.basename(r);
    for (const m of base.matchAll(DOC_ID_RE)) {
      ids.add(`${m[1]}-${m[2]}`);
      max[m[1]] = Math.max(max[m[1]] || 0, Number(m[2]));
    }
  }
  return { ids, max };
}

function runnerCorpus(root, testFiles) {
  const files = [];
  for (const r of walkFiles(root, 'tests')) {
    if (/\.(sh|mjs|ps1|py|js|ya?ml|json|tsv)$/.test(r) && !r.startsWith('tests/skills/results/')) files.push(r);
  }
  for (const r of walkFiles(root, '.github/workflows')) files.push(r);
  for (const r of walkFiles(root, '.aai/scripts')) if (/\.(sh|mjs|ps1)$/.test(r)) files.push(r);
  const texts = new Map();
  for (const r of files) texts.set(r, readText(path.join(root, r)) || '');
  void testFiles;
  return texts;
}

export function scan(root, { tddDir, resultsDir } = {}) {
  const notes = [];
  const all = [];
  for (const d of TEST_ROOTS) walkFiles(root, d, all);
  const testFiles = all.filter(isTestFile);
  const contents = new Map(testFiles.map((r) => [r, readText(path.join(root, r)) || '']));
  const shellFns = new Map();
  const unread = [];
  const code = new Map(testFiles.map((r) => [r, r.endsWith('.sh')
    ? stripHeredocs(contents.get(r), (line, word) => unread.push(`${r}:${line} (<<${word})`)) : contents.get(r)]));
  if (unread.length) notes.push(`not read to the end, no line closes a heredoc word (its tests after that line are in no finding and not in the total): ${unread.join(', ')}`);
  for (const r of testFiles) if (r.endsWith('.sh')) shellFns.set(r, parseShellFunctions(code.get(r)));

  const plan = collectTestPlanRows(root);
  const canon = canonCriteriaByFile(root);
  if (canon.degraded) notes.push(`test-canon matrix: degraded (no docs/canonical), ${canon.mapped} of ${canon.scanned} test file(s) mapped to a domain`);
  else notes.push(`test-canon matrix: ${canon.mapped} of ${canon.scanned} test file(s) mapped to a domain`);
  const mut = collectMutationRecords(tddDir);
  notes.push(...mut.notes);
  if (!mut.present) notes.push(`mutation evidence absent (${tddDir ? toPosix(tddDir) : 'docs/ai/tdd'} not found): never-failing judged only by test bodies without a check; every removal is suspect`);
  const runs = collectRunResults(resultsDir);
  if (!runs.present) notes.push(`run results absent (${resultsDir ? toPosix(resultsDir) : 'tests/skills/results'} not found): always-skipping class not evaluated`);

  let suiteMap = { suites: {}, core: [] };
  const mapText = readText(path.join(root, SUITE_MAP_PATH));
  if (mapText === null) notes.push(`${SUITE_MAP_PATH} absent: suite-map orphan check not evaluated`);
  else {
    try { suiteMap = parseSuiteMap(mapText); } catch (e) { notes.push(`${SUITE_MAP_PATH} unparseable (${e.message}): suite-map orphan check not evaluated`); }
  }

  // ---- traceability per unit
  const recordsBySuite = new Map();
  for (const rec of mut.records) {
    if (!recordsBySuite.has(rec.suite)) recordsBySuite.set(rec.suite, []);
    recordsBySuite.get(rec.suite).push(rec);
  }
  const fileCriteria = (file) => {
    const set = new Set();
    for (const e of plan.byFile.get(file) || []) for (const a of e.acs) set.add(a);
    for (const k of canon.byFile.get(file) || []) set.add(k);
    return [...set].sort();
  };
  const fnCriteria = (file, fn) => {
    const set = new Set();
    for (const rec of recordsBySuite.get(file) || []) {
      if (rec.selector !== fn) continue;
      const e = plan.bySpecTest.get(`${rec.spec}/${rec.testId}`);
      if (e) for (const a of e.acs) set.add(a);
    }
    return [...set].sort();
  };
  const fileTestIds = (file) => [...new Set((plan.byFile.get(file) || []).map((e) => `${e.spec}/${e.testId}`))].sort();
  const fnTestIds = (file, fn) => [...new Set((recordsBySuite.get(file) || []).filter((r) => r.selector === fn).map((r) => `${r.spec}/${r.testId}`))].sort();

  const findings = [];
  const add = (f) => {
    f.id = findingId(f.class, f.file, f.unit, f.detail || '');
    f.test_ids = f.unit === 'file' ? fileTestIds(f.file) : fnTestIds(f.file, f.unit);
    findings.push(f);
  };

  // ---- orphan
  const corpus = runnerCorpus(root, testFiles);
  for (const r of testFiles) {
    if (isFrameworkSuite(r)) {
      if (mapText !== null && !Object.prototype.hasOwnProperty.call(suiteMap.suites, suiteNameOf(r))) {
        add({ class: 'orphan', file: r, unit: 'file', line: null, evidence: `no suites.${suiteNameOf(r)} row in ${SUITE_MAP_PATH}` });
      }
    } else {
      const base = path.posix.basename(r);
      const suffix = base.endsWith('.Tests.ps1') ? '*.Tests.ps1' : base.endsWith('.test.mjs') ? '*.test.mjs' : null;
      let referenced = false;
      for (const [cr, text] of corpus) {
        if (cr === r) continue;
        if (text.includes(base) || (suffix && text.includes(suffix))) { referenced = true; break; }
      }
      if (!referenced) add({ class: 'orphan', file: r, unit: 'file', line: null, evidence: `referenced by none of ${corpus.size - 1} runner/workflow/test file(s)` });
    }
    const fns = shellFns.get(r);
    if (fns && !hasDynamicDispatch(code.get(r))) {
      const text = code.get(r);
      const prefixed = hasPrefixDispatch(text);
      const seenNames = new Set();
      for (const fn of fns) {
        if (seenNames.has(fn.name)) continue;
        seenNames.add(fn.name);
        const defs = fns.filter((x) => x.name === fn.name).length;
        const suffix = fn.name.slice('test_'.length);
        const called = countOccurrences(text, fn.name) > defs
          || (prefixed && countOccurrences(text, suffix) > countOccurrences(text, fn.name));
        if (!called) {
          add({ class: 'orphan', file: r, unit: fn.name, line: fn.line, evidence: `${fn.name} defined at line ${fn.line}; no call site in the file and no dynamic dispatch` });
        }
      }
    }
  }

  // ---- duplicate
  const bodyGroups = new Map();
  for (const [r, fns] of shellFns) {
    const byName = new Map();
    const vars = suiteVariables(code.get(r), fns);
    const rawLines = contents.get(r).split('\n');
    for (const fn of fns) {
      if (byName.has(fn.name)) {
        add({ class: 'duplicate', file: r, unit: fn.name, line: byName.get(fn.name), detail: 'shadowed', evidence: `${fn.name} defined at lines ${byName.get(fn.name)} and ${fn.line}; the later definition shadows the earlier one` });
      } else byName.set(fn.name, fn.line);
      const norm = normalizeBody(fn, rawLines);
      if (norm.lines.length < MIN_DUP_BODY_LINES) continue;
      const h = sha([...norm.lines, ...suiteValuesRead(norm, vars)].join('\n'));
      if (!bodyGroups.has(h)) bodyGroups.set(h, []);
      bodyGroups.get(h).push({ file: r, fn: fn.name, line: fn.line });
    }
  }
  for (const group of bodyGroups.values()) {
    if (group.length < 2) continue;
    group.sort((a, b) => (a.file === b.file ? a.line - b.line : a.file.localeCompare(b.file)));
    const [first, ...rest] = group;
    for (const g of rest) {
      if (g.file === first.file && g.fn === first.fn) continue;
      add({ class: 'duplicate', file: g.file, unit: g.fn, line: g.line, detail: 'body', evidence: `body identical after normalization to ${first.file}:${first.line} ${first.fn}` });
    }
  }

  // ---- stale
  const docIds = collectDocIds(root);
  for (const r of testFiles) {
    const lines = code.get(r).split('\n');
    const seen = new Set();
    lines.forEach((line, i) => {
      // the line and its neighbours: `local x=$ROOT/...` then `[[ ! -e "$x" ]]`
      if (ABSENCE_WORDS_RE.test(lines.slice(Math.max(0, i - 3), i + 4).join('\n'))) return;
      for (const m of line.matchAll(AAI_PATH_RE)) {
        const p = m[1];
        if (seen.has(p) || fs.existsSync(path.join(root, p))) continue;
        seen.add(p);
        add({ class: 'stale', file: r, unit: 'file', line: i + 1, detail: p, evidence: `references ${p} at line ${i + 1}; the path does not exist` });
      }
      for (const m of line.matchAll(DOC_ID_RE)) {
        const id = `${m[1]}-${m[2]}`;
        const n = Number(m[2]);
        if (seen.has(id) || n === 0 || docIds.ids.has(id)) continue;
        if (!docIds.max[m[1]] || n > docIds.max[m[1]]) continue; // beyond the corpus: a fixture id
        seen.add(id);
        add({ class: 'stale', file: r, unit: 'file', line: i + 1, detail: id, evidence: `references ${id} at line ${i + 1}; no docs/ file carries that id` });
      }
    });
  }

  // ---- never-failing: no check in the body, then no RED mutation record
  const unchecked = new Map();
  const notJudged = { region: [], reader: [] };
  let regionCount = 0;
  let readerCount = 0;
  for (const [r, fns] of shellFns) {
    const rawLines = contents.get(r).split('\n');
    const inside = maybeFixtureLines(rawLines);
    const leftOut = { region: [], reader: [] };
    for (const fn of fns) {
      const n = uncheckedLines(fn, rawLines, inside, leftOut);
      if (!n) continue;
      const f = { class: 'never-failing', file: r, unit: fn.name, line: fn.line, evidence: `no check: all ${n} line(s) are log, echo or no-op` };
      add(f);
      unchecked.set(`${r}\u0000${fn.name}`, f);
    }
    if (leftOut.region.length) notJudged.region.push(`${r} (${leftOut.region.length} of ${fns.length})`);
    if (leftOut.reader.length) notJudged.reader.push(`${r} (${leftOut.reader.join(', ')})`);
    regionCount += leftOut.region.length;
    readerCount += leftOut.reader.length;
  }
  if (regionCount) notes.push(`no-check rule: ${regionCount} shell test function(s) not judged, their text may be fixture text after a heredoc opener or an open quote: ${notJudged.region.join(', ')}`);
  if (readerCount) notes.push(`no-check rule: ${readerCount} shell test function(s) with only log, echo or no-op lines not reported, defined twice or named on a line that captures, pipes or writes: ${notJudged.reader.join(', ')}`);
  const byUnit = new Map();
  for (const rec of mut.records) {
    const k = `${rec.suite}\u0000${rec.selector}`;
    if (!byUnit.has(k)) byUnit.set(k, []);
    byUnit.get(k).push(rec);
  }
  for (const [k, recs] of byUnit) {
    const { suite, selector } = recs[0];
    if (!contents.has(suite)) { notes.push(`mutation records name ${suite}, which is not a scanned test file: skipped`); continue; }
    if (recs.some((x) => x.verdict === 'RED')) continue;
    const green = recs.filter((x) => x.verdict === 'STAYED GREEN');
    if (!green.length) continue;
    const evidence = `STAYED GREEN in ${green.length} of ${recs.length} mutation record(s), RED in none: ${green.map((g) => `${g.path} (${g.mutation} on ${g.target})`).join('; ')}`;
    if (unchecked.has(k)) unchecked.get(k).evidence += `; ${evidence}`;
    else add({ class: 'never-failing', file: suite, unit: selector, line: null, evidence });
  }
  const judged = new Set(mut.records.filter((r) => r.verdict !== 'INCONCLUSIVE').map((r) => `${r.suite}\u0000${r.selector}`));
  const shellTests = [...shellFns].flatMap(([r, fns]) => fns.map((fn) => `${r}\u0000${fn.name}`));

  // ---- always-skipping
  for (const [suite, s] of runs.suites) {
    const file = `tests/skills/test-${suite}.sh`;
    const target = contents.has(file) ? file : null;
    if (!target) continue;
    if (s.runs >= 2 && s.resultSkip === s.runs) {
      add({ class: 'always-skipping', file: target, unit: 'file', line: null, detail: 'result', evidence: `suite result SKIP in ${s.runs} of ${s.runs} recorded run(s)` });
    }
    for (const [msg, n] of s.skipRuns) {
      if (s.runs >= 2 && n === s.runs) {
        add({ class: 'always-skipping', file: target, unit: 'file', line: null, detail: msg, evidence: `SKIP "${msg}" in ${n} of ${s.runs} recorded run(s)` });
      }
    }
  }

  // ---- dispositions + removal proof
  const ctx = { plan, canon, mut, recordsBySuite, fileCriteria, fnCriteria, testFiles, shellFns };
  for (const f of findings) Object.assign(f, decide(ctx, f, new Set([f.file])));

  findings.sort((a, b) => CLASSES.indexOf(a.class) - CLASSES.indexOf(b.class) || a.file.localeCompare(b.file) || String(a.unit).localeCompare(String(b.unit)) || a.id.localeCompare(b.id));
  const counts = Object.fromEntries(CLASSES.map((c) => [c, findings.filter((f) => f.class === c).length]));
  const dispositions = { 'remove-candidate': 0, suspect: 0, untraced: 0 };
  for (const f of findings) dispositions[f.disposition] += 1;
  return {
    scanned: { test_files: testFiles.length, shell_test_functions: shellTests.length, without_conclusive_record: shellTests.filter((k) => !judged.has(k)).length, mutation_records: mut.records.length, recorded_runs: runs.runs, test_plan_files: plan.byFile.size },
    counts, dispositions, findings, notes: [...new Set(notes)],
    _ctx: ctx,
  };
}

// decide(ctx, finding, excludedFiles) -> { disposition, criteria, proof }.
// excludedFiles: the files that would no longer exist (the finding's own file,
// plus every other file of the same batch) — coverage must come from outside.
export function decide(ctx, f, excludedFiles) {
  const isFile = f.unit === 'file';
  const criteria = isFile ? ctx.fileCriteria(f.file) : ctx.fnCriteria(f.file, f.unit);
  if (!criteria.length) return { disposition: 'untraced', criteria, proof: null, missing: ['no acceptance criterion traced to this test'] };
  const remainingFile = (file) => ctx.testFiles.includes(file) && !excludedFiles.has(file);
  const missing = [];
  const acProof = [];
  for (const ac of criteria) {
    const by = [];
    for (const file of ctx.testFiles) {
      if (file === f.file || !remainingFile(file)) continue;
      if (ctx.fileCriteria(file).includes(ac)) by.push(file);
    }
    if (!isFile) {
      for (const fn of ctx.shellFns.get(f.file) || []) {
        if (fn.name !== f.unit && ctx.fnCriteria(f.file, fn.name).includes(ac)) by.push(`${f.file}#${fn.name}`);
      }
    }
    if (by.length) acProof.push({ criterion: ac, covered_by: [...new Set(by)].sort().slice(0, 5) });
    else missing.push(`criterion ${ac} has no remaining covering test`);
  }
  // Only shell files are traced test by test (spec-five-old-follow-ups D6).
  if (!f.file.endsWith('.sh')) missing.push('the single tests of a non-shell file are not traced: always kept');
  // B1 (review round 1): a file moves with every test function in it, so
  // each of them must itself be traced and carry mutation evidence — an
  // untraced function is never archived along with a proven neighbour.
  if (isFile) {
    const recs = ctx.recordsBySuite.get(f.file) || [];
    for (const fn of ctx.shellFns.get(f.file) || []) {
      if (!ctx.fnCriteria(f.file, fn.name).length) missing.push(`function ${fn.name} has no traced criterion and would move with the file`);
      else if (!recs.some((r) => r.selector === fn.name && r.verdict !== 'INCONCLUSIVE')) missing.push(`function ${fn.name} has no conclusive mutation record: the mutations it catches are unknown`);
    }
  }
  const own = (ctx.recordsBySuite.get(f.file) || []).filter((r) => isFile || r.selector === f.unit);
  const mutProof = [];
  // an INCONCLUSIVE run proves nothing about what the test catches (PR #760 review)
  if (!own.some((r) => r.verdict !== 'INCONCLUSIVE')) missing.push('no conclusive mutation evidence for this test: the mutations it catches are unknown');
  for (const rec of own.filter((r) => r.verdict === 'INCONCLUSIVE')) missing.push(`mutation record ${rec.path} is INCONCLUSIVE: what it catches is unknown`);
  for (const rec of own.filter((r) => r.verdict === 'RED')) {
    const cover = ctx.mut.records.filter((o) => o.verdict === 'RED' && o.key === rec.key && o !== rec
      && remainingFile(o.suite) && (o.suite !== f.file || (!isFile && o.selector !== f.unit)));
    if (cover.length) mutProof.push({ mutation: `${rec.mutation} on ${rec.target}`, record: rec.path, covered_by: cover.map((c) => c.path).sort().slice(0, 5) });
    else missing.push(`mutation ${rec.mutation} on ${rec.target} (${rec.path}) is caught by no remaining test`);
  }
  if (missing.length) return { disposition: 'suspect', criteria, proof: null, missing };
  return { disposition: 'remove-candidate', criteria, proof: { criteria: acProof, mutations: mutProof }, missing: [] };
}

// ------------------------------------------------------------- rendering

export function renderMarkdown(result, { date, stamp }) {
  const c = result.counts;
  const total = result.findings.length;
  const L = [];
  L.push(`## Tests Audit — ${date}`);
  L.push(`- Scanned: ${result.scanned.test_files} test files, ${result.scanned.shell_test_functions} shell test functions, ${result.scanned.mutation_records} mutation records, ${result.scanned.recorded_runs} recorded runs`);
  L.push(`- Orphan: ${c.orphan} | Duplicate: ${c.duplicate} | Stale: ${c.stale} | Never-failing: ${c['never-failing']} (${result.scanned.without_conclusive_record} of ${result.scanned.shell_test_functions} shell test functions have no conclusive mutation record) | Always-skipping: ${c['always-skipping']}`);
  L.push(`- Remove-candidate (proof recorded): ${result.dispositions['remove-candidate']} | Suspect (kept): ${result.dispositions.suspect} | Untraced (kept untouched): ${result.dispositions.untraced}`);
  for (const n of result.notes) L.push(`- NOTE: ${n}`);
  L.push('');
  L.push('### Findings');
  L.push('');
  L.push('| id | class | file | unit | TEST-id | evidence | disposition |');
  L.push('|----|-------|------|------|---------|----------|-------------|');
  const cell = (s) => String(s).replace(/\|/g, '/').replace(/\n/g, ' ');
  for (const f of result.findings) {
    const ids = f.test_ids.length ? `${f.test_ids.slice(0, 3).join(', ')}${f.test_ids.length > 3 ? ` (+${f.test_ids.length - 3})` : ''}` : '-';
    L.push(`| ${f.id} | ${f.class} | ${cell(f.file)}${f.line ? `:${f.line}` : ''} | ${cell(f.unit)} | ${cell(ids)} | ${cell(f.evidence)} | ${f.disposition} |`);
  }
  L.push('');
  L.push('### Verdict');
  L.push(total === 0 ? 'CLEAN' : `NEEDS-TRIAGE (${total} findings)`);
  L.push('');
  L.push(`Report stamp: ${stamp}. Read-only: no test, wiring or ledger file was changed.`);
  return L.join('\n') + '\n';
}

export function publicResult(result) {
  const { _ctx, ...rest } = result;
  void _ctx;
  return rest;
}

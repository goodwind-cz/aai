// review-scope.mjs — the ONE reading of `code_review.scope`
// (spec-typed-scope-and-waiver-writes D1-D3), shared by check-committed-scope.mjs
// and lib/product-doc-decision.mjs, plus the checks state.mjs runs before a write.
//
// The field has two shapes, told apart by their YAML type:
//   path list   scope:
//                 - "docs/my file.md"      one JSON-quoted literal repo-relative
//                                          path per line, never a range or pattern
//   text        scope: >-  ...             whitespace or comma separated tokens,
//                                          each a path or an A..B / A...B range
//                                          (A... and ...B too: Git reads HEAD)
// Nested lines in any other shape are unreadable as a whole, never read in part.
//
//   readReviewScope(lines) -> { form: absent | empty | text | list | unreadable,
//                               entries: [{ kind: path | range, value }], problem }
//   readInlineScope(lines)  -> the same for `worktree.inline_review_scope`
//   scopeListLines(indent, name, paths) -> the stored lines
//   scopePathProblem(path)              -> why it cannot be a list item, or null
//   scopeTextProblem(text, root)        -> why the text is ambiguous, or null
//
// Node stdlib plus lib/state-engine.mjs only.

import fs from 'node:fs';
import path from 'node:path';
import { entryProblem, fieldRe, fieldSpan, findBlock, unquoteScalar, yamlQuoted } from './state-engine.mjs';

const SEPARATOR_RE = /[\s,]+/;
const CONTROL_RE = /[\p{Cc}\p{Zl}\p{Zp}]/u;
const LIST_ITEM_RE = /^ {4}- ("(?:[^"\\]|\\.)*")$/;

// One side of a range: a Git revision. Excludes what Git forbids in a ref name
// plus `,` and `;`, and the edges only a file path has.
const REVISION_RE = /^(?![-/.])(?!.*\.\.)[^\s[?*\\:,;]*[^\s[?*\\:,;/.]$/;

function rangeOf(token) {
  const m = /^(.*?)(\.{2,3})([^.].*|)$/.exec(token);
  if (m === null) return false;
  const [, from, dots, to] = m;
  if (from === '' || to === '') return dots === '...' && REVISION_RE.test(from || to);
  return REVISION_RE.test(from) && REVISION_RE.test(to);
}

function textEntries(text) {
  return text.split(SEPARATOR_RE).filter(Boolean).map((token) => (rangeOf(token)
    ? { kind: 'range', value: token }
    : { kind: 'path', value: token.replace(/^(?:\.\/+)+(?=.)/, '') }));
}

const REVIEW_SCOPE = { block: 'code_review', field: 'scope', write: 'set-code-review --scope-path <path> [--scope-path <path>]...' };
const INLINE_SCOPE = { block: 'worktree', field: 'inline_review_scope', write: 'set-worktree --inline-scope <text>' };

export const readReviewScope = (lines) => readScope(lines, REVIEW_SCOPE);
export const readInlineScope = (lines) => readScope(lines, INLINE_SCOPE);

function readScope(lines, source) {
  const unreadable = (why, first = '') => ({
    form: 'unreadable',
    entries: [],
    problem: `${source.block}.${source.field} is not readable (${why}); nothing from it is used. ${first}${first && ' '}`
      + `Write it again: node .aai/scripts/state.mjs ${source.write}`,
  });
  const none = { form: 'absent', entries: [], problem: null };
  const block = findBlock(lines, source.block);
  if (!block) return none;
  const body = lines.slice(block.start + 1, block.end);
  const re = fieldRe(2, source.field);
  const cut = entryProblem([lines[block.start], ...body], 2, source.field);
  if (cut) return unreadable(`${cut.why}: ${JSON.stringify(cut.lines)}`, 'Correct these lines by hand first.');
  const at = body.findIndex((l) => re.test(l));
  if (at === -1) return none;
  const inline = body[at].slice(body[at].indexOf(':') + 1).trim();
  const nested = body.slice(at + 1, at + fieldSpan(body, at, 2));
  if (inline === '' && nested.length > 0) return listScope(nested, unreadable);
  if (inline !== '[]' && /^[[{]/.test(inline)) return unreadable('an inline YAML collection');
  const isBlock = /^[>|][+-]?\d*$/.test(inline);
  if (!isBlock && nested.some((l) => l.trim() !== '')) return unreadable(`more lines follow the value ${JSON.stringify(inline)}`);
  const text = isBlock ? nested.join(' ') : unquoteScalar(inline);
  const entries = /^(?:null|~|\[\])?$/.test(inline) ? [] : textEntries(text);
  return { form: entries.length > 0 ? 'text' : 'empty', entries, problem: null };
}

function listScope(nested, unreadable) {
  const entries = [];
  for (const line of nested) {
    const m = LIST_ITEM_RE.exec(line);
    if (!m) return unreadable(`the line ${JSON.stringify(line)} is not a quoted list item`);
    let value;
    try { value = JSON.parse(m[1]); } catch { return unreadable(`${m[1]} is not a valid quoted string`); }
    const problem = scopePathProblem(value);
    if (problem) return unreadable(problem);
    entries.push({ kind: 'path', value });
  }
  return { form: 'list', entries, problem: null };
}

export function scopeListLines(indent, name, paths) {
  const sp = ' '.repeat(indent);
  return [`${sp}${name}:`, ...paths.map((p) => `${sp}  - ${yamlQuoted(p)}`)];
}

export function scopePathProblem(value) {
  const shown = JSON.stringify(value);
  if (value === '') return 'an empty path';
  if (!value.isWellFormed()) return `the path ${shown} is not well-formed text`;
  if (CONTROL_RE.test(value)) return `the path ${shown} holds a control character or line break`;
  if (value.trim() !== value) return `the path ${shown} starts or ends with whitespace`;
  if (value.includes('\\')) return `the path ${shown} holds a backslash; write / between folders`;
  if (/^\/|^[A-Za-z]:/.test(value)) return `the path ${shown} is not repository-relative`;
  if (value.replace(/\/$/, '').split('/').some((s) => s === '' || s === '.' || s === '..')) {
    return `the path ${shown} has an empty, "." or ".." segment`;
  }
  return null;
}

const AMBIGUOUS = [[/;/, 'it holds ";", which separates nothing here'], [/\\/, 'it holds a backslash'], [/[*?]/, 'it holds a pattern character (* or ?), and no reader expands patterns'], [/[^\P{Cc}\t\r\n]|[\p{Zl}\p{Zp}]/u, 'it holds a control character'], [/(?:^|[\s,])["'`]|["'`](?:$|[\s,])/, 'it quotes a path, and text has no quoting']];

export function scopeTextProblem(text, root) {
  for (const [re, why] of AMBIGUOUS) if (re.test(text)) return why;
  for (const m of text.matchAll(/[^\s,]+/g)) {
    if (rangeOf(m[0]) && exists(path.join(root, m[0]))) return `${m[0]} reads as a range and is also a file`;
    const skip = /^(?:\.\/+)*/.exec(m[0])[0].length;
    const hit = separatorPath(root, text.slice(m.index + skip), '');
    if (hit) return `it names the existing path ${JSON.stringify(hit)}, which text would split at the space or comma`;
  }
  return null;
}

function exists(file) {
  try { fs.lstatSync(file); return true; } catch { return false; }
}

// The existing path at the start of `rest` that holds whitespace or a comma, or null.
function separatorPath(dir, rest, prefix) {
  let names;
  try { names = fs.readdirSync(dir); } catch { return null; }
  const text = rest.normalize('NFC');
  for (const raw of names) {
    const name = raw.normalize('NFC');
    if (!text.startsWith(name)) continue;
    const next = text.slice(name.length);
    if (next !== '' && !/^[\s,/]/.test(next)) continue;
    const found = prefix + name;
    if (SEPARATOR_RE.test(found)) return found;
    const deeper = next.startsWith('/') ? separatorPath(path.join(dir, raw), next.slice(1), `${found}/`) : null;
    if (deeper) return deeper;
  }
  return null;
}

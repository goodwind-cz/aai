// doc-age.mjs — creation and realization dates of documents, from git history
// only (CHANGE-0291 / spec-open-work-age D1, D2).
//
// readDocHistory(root, dirs) runs a fixed handful of read-only git commands
// once per generator run (never once per document) and returns a history object;
// docAge(history, rel, { status, prs }) answers one document from it.
// Every date is the committer date of a commit, as a UTC calendar date
// (YYYY-MM-DD). `open_for_days` counts to the HEAD commit's date, never the
// wall clock, so two runs on the same commit give the same answer. A missing
// boundary is null (rendered `unknown`), never today's date. History is read
// from HEAD, so an untracked or only-staged file has no creation date.
// Unavailable history (not a git work tree, shallow clone, no HEAD, a failing
// git command) never throws: it returns { available: false, note } and the
// caller prints the note.

import { execFileSync } from 'node:child_process';

// core.quotePath=false: a non-ASCII path prints as itself, not as a quoted
// octal escape that would never match the document's own path.
function git(root, args, input) {
  return execFileSync('git', ['-C', root, '-c', 'core.quotePath=false', ...args], {
    encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, stdio: [input === undefined ? 'ignore' : 'pipe', 'pipe', 'ignore'], input,
  }).trim();
}

// The frontmatter `status:` value of one document text, or null.
function frontmatterStatus(text) {
  const fm = String(text).replace(/\r\n?/g, '\n').match(/^---\n([\s\S]*?)\n---(?:\n|$)/);
  const m = fm && fm[1].match(/^status:[ \t]*["']?([A-Za-z_-]+)/m);
  return m ? m[1] : null;
}

// The first commit, oldest first, whose version of each file has frontmatter
// status done. `-G` names every commit that added or removed a `status: done`
// line anywhere in a file (a fenced example in the body too), so each
// candidate's blob is read through one `git cat-file --batch` and only a
// frontmatter status counts.
function firstDoneDates(root, output) {
  const candidates = [];
  let sha = null, date = null;
  for (const line of output.split('\n')) {
    if (!line) continue;
    const cols = line.split('\t');
    if (cols[0] === 'C') { date = utcDate(cols[1]); sha = cols[2] || null; continue; }
    if (date && sha) candidates.push({ file: cols[0], sha, date });
  }
  const done = new Map();
  if (!candidates.length) return done;
  const batch = execFileSync('git', ['-C', root, 'cat-file', '--batch'], {
    input: candidates.map(c => `${c.sha}:${c.file}`).join('\n') + '\n',
    maxBuffer: 256 * 1024 * 1024, stdio: ['pipe', 'pipe', 'ignore'],
  });
  let pos = 0;
  for (const c of candidates) {
    const nl = batch.indexOf(10, pos);
    if (nl < 0) break;
    const header = batch.toString('utf8', pos, nl).split(' ');
    pos = nl + 1;
    if (header[1] !== 'blob') continue;  // "<name> missing": the path did not exist at that commit
    const size = Number(header[2]);
    const text = batch.toString('utf8', pos, pos + size);
    pos += size + 1;
    if (!done.has(c.file) && frontmatterStatus(text) === 'done') done.set(c.file, c.date);
  }
  return done;
}

// "<host>/<owner>/<repo>" of the origin remote, lower case, or null. Accepts
// https (with or without credentials), ssh:// (with or without a port) and
// scp-like `git@host:owner/repo` remotes.
function originRepo(root) {
  let url;
  try { url = git(root, ['remote', 'get-url', 'origin']); } catch { return null; }
  const m = url.replace(/\.git\/?$/, '').match(/^(?:[a-z+]+:\/\/)?(?:[^@/]+@)?([^/:]+)(?::\d+(?=\/))?[:/](.+?)\/?$/i);
  return m ? `${m[1]}/${m[2]}`.toLowerCase() : null;
}

function utcDate(iso) {
  const t = Date.parse(iso);
  return Number.isNaN(t) ? null : new Date(t).toISOString().slice(0, 10);
}

function unavailable(note) {
  return { available: false, note, headDate: null, created: new Map(), doneAt: new Map(), mergedAt: new Map() };
}

// Walk `git log --reverse --name-status|--name-only` output ("C\t<iso>" commit
// lines followed by file lines) and record the first date per path; a rename
// (R<score>\told\tnew) carries the old path's date to the new path.
function firstDates(output, renames) {
  const first = new Map();
  let date = null;
  for (const line of output.split('\n')) {
    if (!line) continue;
    const cols = line.split('\t');
    if (cols[0] === 'C') { date = utcDate(cols[1]); continue; }
    if (!date) continue;
    if (/^R\d*$/.test(cols[0]) && cols.length === 3) {
      if (renames) renames.push([cols[1], cols[2]]);
      const file = cols[2];
      if (!first.has(file)) first.set(file, first.get(cols[1]) ?? date);
      continue;
    }
    const file = cols.length === 1 ? cols[0] : cols[1];
    if (!first.has(file)) first.set(file, date);
  }
  return first;
}

export function readDocHistory(root, dirs) {
  try {
    if (git(root, ['rev-parse', '--is-inside-work-tree']) !== 'true') return unavailable('not a git work tree: document ages are unknown');
  } catch {
    return unavailable('not a git work tree: document ages are unknown');
  }
  try {
    if (git(root, ['rev-parse', '--is-shallow-repository']) === 'true') return unavailable('shallow clone: git history is incomplete, document ages are unknown');
    let headIso;
    try { headIso = git(root, ['log', '-1', '--format=%cI', 'HEAD']); } catch { return unavailable('no HEAD commit: document ages are unknown'); }
    const headDate = utcDate(headIso);
    if (!headDate) return unavailable('no HEAD commit: document ages are unknown');
    const renames = [];
    const created = firstDates(git(root, ['log', '--reverse', '-M', '--diff-filter=AR', '--name-status', '--format=C%x09%cI', '--', ...dirs]), renames);
    const doneAt = firstDoneDates(root, git(root, ['log', '--reverse', '-M', '-G^status:[[:space:]]*["\']?done', '--format=C%x09%cI%x09%H', '--name-only', '--', ...dirs]));
    // A `status: done` line set before a rename stays with the renamed file.
    for (const [from, to] of renames) if (doneAt.has(from) && !doneAt.has(to)) doneAt.set(to, doneAt.get(from));
    const mergedAt = new Map();
    for (const line of git(root, ['log', '--format=%cI%x09%s', 'HEAD']).split('\n')) {
      const tab = line.indexOf('\t');
      if (tab < 0) continue;
      const subject = line.slice(tab + 1);
      if (/^Revert\b/.test(subject)) continue;
      const m = subject.match(/\(#(\d+)\)\s*$/) || subject.match(/^Merge pull request #(\d+)\b/);
      if (!m) continue;
      const date = utcDate(line.slice(0, tab));
      const n = Number(m[1]);
      // git log is newest first: the last write per number is the earliest merge.
      if (date) mergedAt.set(n, date);
    }
    return { available: true, note: null, headDate, created, doneAt, mergedAt, repo: originRepo(root) };
  } catch (error) {
    return unavailable(`git history unreadable (${String(error.message).split('\n')[0]}): document ages are unknown`);
  }
}

// prNumbers(text) -> the pull requests listed under frontmatter links.pr,
// written inline (`pr: [12, 13]`) or as a block list: a bare number as an
// integer, a PR URL as "<host>/<owner>/<repo>#<n>" in lower case. docAge
// counts a URL only when its host and repository are the origin remote's.
export function prNumbers(text) {
  const norm = String(text ?? '').replace(/\r\n?/g, '\n');
  const fm = norm.match(/^---\n([\s\S]*?)\n---/);
  if (!fm) return [];
  const lines = fm[1].split('\n');
  const links = lines.findIndex((l) => /^links:\s*$/.test(l));
  if (links < 0) return [];
  const values = [];
  for (let i = links + 1; i < lines.length; i += 1) {
    if (/^\S/.test(lines[i])) break;
    const inline = lines[i].match(/^ {2}pr:\s*\[(.*)\]\s*$/);
    if (inline) { values.push(...inline[1].split(',')); break; }
    if (!/^ {2}pr:\s*$/.test(lines[i])) continue;
    for (let j = i + 1; j < lines.length; j += 1) {
      const item = lines[j].match(/^ {4}-\s*(.+?)\s*$/);
      if (!item) break;
      values.push(item[1]);
    }
    break;
  }
  const out = [];
  for (const raw of values) {
    const v = raw.trim().replace(/^["']|["']$/g, '');
    const bare = v.match(/^#?(\d+)$/);
    if (bare) { out.push(Number(bare[1])); continue; }
    const url = v.match(/^(?:[a-z+]+:\/\/)?([^/:]+)(?::\d+)?\/(.+?)\/(?:-\/)?pull(?:request)?s?\/(\d+)\/?$/i);
    if (url) out.push(`${url[1]}/${url[2]}`.toLowerCase() + `#${url[3]}`);
  }
  return out;
}

export function daysBetween(from, to) {
  return Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86400000);
}

// A bare number is this repository's; a URL counts only when it names origin.
function prNumberHere(pr, repo) {
  if (typeof pr === 'number') return pr;
  const hash = String(pr).lastIndexOf('#');
  return repo && String(pr).slice(0, hash) === repo ? Number(String(pr).slice(hash + 1)) : undefined;
}

function earliest(...dates) {
  const known = dates.filter(Boolean).sort();
  return known.length ? known[0] : null;
}

export function docAge(history, rel, { status = null, prs = [] } = {}) {
  const created = history.created.get(rel) ?? null;
  if (status === 'done') {
    const doneAt = history.doneAt.get(rel) ?? null;
    const mergedAt = earliest(...prs.map((pr) => history.mergedAt.get(prNumberHere(pr, history.repo))));
    const realized = earliest(doneAt, mergedAt);
    return {
      created,
      realized,
      open_for_days: null,
      days_to_realize: created && realized ? daysBetween(created, realized) : null,
    };
  }
  return {
    created,
    realized: null,
    open_for_days: created && history.headDate ? daysBetween(created, history.headDate) : null,
    days_to_realize: null,
  };
}

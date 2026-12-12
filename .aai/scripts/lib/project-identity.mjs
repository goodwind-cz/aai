// Project identity for the generated pages (spec-overview-project-identity-from-folder).
//
// resolveProjectIdentity(root, { committedDataRel }) names the project in this
// order: (1) `project_name:` in docs/ai/project-config.yaml, (2) the first
// hosted git remote (origin first, a local filesystem path never counts),
// (3) the `project` of the page's data file as committed at HEAD, (4) the
// checkout folder (the main checkout for a linked worktree).
//
// Steps 3 and 4, and a malformed config file, return one NOTE text each; the
// caller prints them to stderr. Nothing here throws, and no remote userinfo is
// ever returned: it is cut at the last '@' before any parsing, and a name or
// slug that still looks like userinfo makes the remote not hosted.
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { loadProjectConfig, isProjectName, PROJECT_CONFIG_REL } from './project-config.mjs';

const MALFORMED_NOTE = `NOTE ${PROJECT_CONFIG_REL} is malformed: project_name from it is not applied`;
const NOT_HOSTED = Object.freeze({ hosted: false, name: null, slug: null });
const SCHEME_PREFIX_RE = /^[A-Za-z][A-Za-z0-9+.-]*:\/\//;
// Both regexes apply to the URL after stripUserinfo: `host[:port]/path` for a
// scheme URL, `host:path` for an scp-like one.
const SCHEME_URL_RE = /^([^/\s]+)\/(\S+)$/;
const SCP_URL_RE = /^[^:/\s@]{2,}:\S+$/;
// Left in a name or slug, any of these means userinfo survived: fail closed.
const USERINFO_RESIDUE_RE = /[@:\s]|%40/i;

function git(root, args) {
  return execFileSync('git', ['-C', root, ...args], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'ignore'],
    maxBuffer: 64 * 1024 * 1024,
  });
}

// stripUserinfo(url) -> { scheme, bare }: `scheme` is the `scheme://` prefix
// or '', `bare` the rest with userinfo removed. Userinfo is everything up to
// the LAST '@', in both URL forms: a password may itself hold ':', '/', '?',
// '#' or '@'. A '@' inside a repository path is cut too; at worst that remote
// reads as not hosted, never as a leak.
function stripUserinfo(url) {
  const u = String(url ?? '').trim();
  const scheme = (u.match(SCHEME_PREFIX_RE) ?? [''])[0];
  const rest = u.slice(scheme.length);
  return { scheme, bare: rest.slice(rest.lastIndexOf('@') + 1) };
}

// isLocalPath(url) -> true for anything that is not a hosted remote URL: an
// absolute, relative, home or file: path, a Windows drive path, or a string
// that is neither `scheme://host/...` nor scp-like `[user@]host:path`.
function isLocalPath(url) {
  const u = String(url ?? '').trim();
  if (u === '' || /^(\/|\.\/|\.\.\/|~|file:)/.test(u)) return true;
  if (/^[A-Za-z]:[\\/]/.test(u)) return true;
  const { scheme, bare } = stripUserinfo(u);
  return scheme ? !SCHEME_URL_RE.test(bare) : !SCP_URL_RE.test(bare);
}

// parseRemoteUrl(url) -> { hosted, name, slug }. `name` is the last path
// segment without `.git`; `slug` the last two segments with any `_git` dropped
// (null when fewer than two remain).
export function parseRemoteUrl(url) {
  const u = String(url ?? '').trim();
  if (isLocalPath(u)) return NOT_HOSTED;
  let host;
  let pathPart;
  const { scheme, bare } = stripUserinfo(u);
  if (scheme) {
    const cut = bare.indexOf('/');
    host = (cut < 0 ? bare : bare.slice(0, cut)).replace(/:\d*$/, '');
    pathPart = cut < 0 ? '' : bare.slice(cut + 1);
  } else {
    const tokens = bare.split(/[:/\\]+/).filter(Boolean);
    host = tokens[0] ?? '';
    pathPart = tokens.slice(1).join('/');
  }
  const parts = pathPart.replace(/[?#].*$/, '').split('/').filter(Boolean);
  if (parts.length && parts[parts.length - 1] === '.git') parts.pop();
  if (parts.length) parts[parts.length - 1] = parts[parts.length - 1].replace(/\.git$/i, '');
  if (!host || !parts.length || !parts[parts.length - 1]) return NOT_HOSTED;
  const name = parts[parts.length - 1];
  const segs = parts.filter((p) => p !== '_git');
  const slug = segs.length >= 2 ? segs.slice(-2).join('/') : null;
  if (USERINFO_RESIDUE_RE.test(name) || (slug && USERINFO_RESIDUE_RE.test(slug))) return NOT_HOSTED;
  return { hosted: true, name, slug };
}

// listRemotes(root) -> remote names, origin first, the rest in `git remote` order.
function listRemotes(root) {
  let names;
  try {
    names = git(root, ['remote']).split(/\r?\n/).map((n) => n.trim()).filter(Boolean);
  } catch {
    return [];
  }
  return names.includes('origin') ? ['origin', ...names.filter((n) => n !== 'origin')] : names;
}

// readCommittedProject(root, rel) -> the usable `project` of the data file at
// HEAD (the blob, never the working-tree file), or null.
function readCommittedProject(root, rel) {
  try {
    const v = JSON.parse(git(root, ['show', `HEAD:./${rel}`])).project;
    return isProjectName(v) ? v : null;
  } catch {
    return null;
  }
}

// folderName(root) -> the main checkout's folder name (a linked worktree
// reports its main checkout, PR #376), else the basename of root.
function folderName(root) {
  try {
    const common = git(root, ['rev-parse', '--path-format=absolute', '--git-common-dir']).trim();
    if (common) return path.basename(path.dirname(common));
  } catch {
    // git unavailable or not a repository: fall back below.
  }
  return path.basename(root);
}

const committedNote = (v, rel) => `NOTE project name "${v}" kept from the committed ${rel}: no project_name in ${PROJECT_CONFIG_REL} and no hosted git remote`;
const folderNote = (v, rel) => `NOTE project name "${v}" taken from the checkout folder: no project_name in ${PROJECT_CONFIG_REL}, no hosted git remote and no committed ${rel}`;

// resolveProjectIdentity(root, { committedDataRel }) -> { name, slug, source, remote, notes }
// `source` is config | remote | committed | folder; `remote` the remote's
// name (never its URL) when source is remote.
export function resolveProjectIdentity(root, { committedDataRel = null } = {}) {
  const notes = [];
  const cfg = loadProjectConfig(root);
  if (cfg.status === 'malformed') notes.push(MALFORMED_NOTE);
  if (cfg.projectName) return { name: cfg.projectName, slug: null, source: 'config', remote: null, notes };

  for (const remote of listRemotes(root)) {
    let url;
    try {
      url = git(root, ['remote', 'get-url', remote]).trim();
    } catch {
      continue;
    }
    const p = parseRemoteUrl(url);
    if (p.hosted) return { name: p.name, slug: p.slug, source: 'remote', remote, notes };
  }

  const rel = committedDataRel ?? 'the data file';
  const committed = committedDataRel ? readCommittedProject(root, committedDataRel) : null;
  if (committed) {
    notes.push(committedNote(committed, rel));
    return { name: committed, slug: null, source: 'committed', remote: null, notes };
  }

  const name = folderName(root);
  notes.push(folderNote(name, rel));
  return { name, slug: null, source: 'folder', remote: null, notes };
}

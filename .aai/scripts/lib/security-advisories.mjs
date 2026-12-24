// security-advisories.mjs — the "known vulnerabilities" part of /aai-security-audit
// (spec-security-audit-with-remediation D4): which components the tracked files
// use, which versions a reference can mean, and what the public OSV database
// says about them. Pure functions plus one fetch loop; the caller passes file
// contents in. Only the ecosystem and the package name ever leave the machine.
//
// Node stdlib only (docs/TECHNOLOGY.md).

import path from 'node:path';
import { SECRET_PATTERNS } from './aai-redact.mjs';

const P = path.posix;
export const OSV_URL = 'https://api.osv.dev';

// ------------------------------------------------------------------ versions

// { n: [ints], pre: [ids] | null } or null. Missing parts read as 0.
export function parseVersion(raw, { py = false } = {}) {
  const m = String(raw).trim().match(/^[vV]?(\d+(?:\.\d+)*)(.*)$/);
  if (!m) return null;
  const n = m[1].split('.').map(Number);
  let rest = m[2];
  if (py) {
    if (rest === '') return { n, pre: null };
    if (/^[-_.]?(a|b|c|rc|alpha|beta|pre|preview|dev)[-_.]?\d*$/i.test(rest)) return { n, pre: [rest.toLowerCase()], opaque: true };
    return null; // post releases, epochs and local versions are not compared
  }
  rest = rest.replace(/\+[0-9A-Za-z.-]+$/, '');
  if (rest === '') return { n, pre: null };
  if (!/^-[0-9A-Za-z.-]+$/.test(rest)) return null;
  return { n, pre: rest.slice(1).split('.') };
}

// -1, 0, 1, or null when the order is not known.
export function compareVersions(a, b) {
  const len = Math.max(a.n.length, b.n.length);
  for (let i = 0; i < len; i += 1) {
    const d = (a.n[i] || 0) - (b.n[i] || 0);
    if (d) return d < 0 ? -1 : 1;
  }
  if (!a.pre && !b.pre) return 0;
  if (!a.pre) return 1;
  if (!b.pre) return -1;
  if (a.opaque || b.opaque) return a.pre[0] === b.pre[0] ? 0 : null;
  for (let i = 0; i < Math.max(a.pre.length, b.pre.length); i += 1) {
    const x = a.pre[i]; const y = b.pre[i];
    if (x === undefined) return -1;
    if (y === undefined) return 1;
    if (x === y) continue;
    const nx = /^\d+$/.test(x); const ny = /^\d+$/.test(y);
    if (nx && ny) return Number(x) < Number(y) ? -1 : 1;
    if (nx !== ny) return nx ? -1 : 1;
    return x < y ? -1 : 1;
  }
  return 0;
}

// What a reference can resolve to: { point } | { lo, hi } (hi exclusive, null
// for no upper bound) | null when unknown.
const floor = (n) => ({ n, pre: ['0'] }); // below every release and prerelease of n
function interval(nums) {
  const up = [...nums]; up[up.length - 1] += 1;
  return { lo: { n: nums, pre: null }, hi: floor(up) };
}
export function versionSet(ref, kind) {
  const s = String(ref || '').trim();
  if (kind === 'pip') {
    const exact = s.match(/^={2,3}\s*([^\s,*]+)$/);
    if (exact) { const v = parseVersion(exact[1], { py: true }); return { point: v, text: exact[1] }; }
    const from = s.match(/^>=\s*(\d+(?:\.\d+)*)$/);
    return from ? { lo: { n: from[1].split('.').map(Number), pre: null }, hi: null } : null;
  }
  const nums = s.match(/^[vV]?(\d+)(?:\.(\d+))?(?:\.(\d+))?(.*)$/);
  const parts = nums ? nums.slice(1, 4).filter((x) => x !== undefined).map(Number) : [];
  if (kind === 'npm') {
    const r = s.match(/^([\^~])\s*(\d+)(?:\.(\d+))?(?:\.(\d+))?$/);
    if (r) {
      const p = r.slice(2, 5).filter((x) => x !== undefined).map(Number);
      const lo = { n: p, pre: null };
      if (r[1] === '~') return { lo, hi: floor(p.length === 1 ? [p[0] + 1] : [p[0], p[1] + 1]) };
      let i = p.findIndex((x) => x > 0);
      if (i === -1) i = p.length - 1;
      return { lo, hi: floor([...p.slice(0, i), p[i] + 1]) };
    }
    const x = s.match(/^(\d+)(?:\.(\d+))?\.[xX*](?:\.[xX*])?$/);
    if (x) return interval(x.slice(1, 3).filter((y) => y !== undefined).map(Number));
    const from = s.match(/^>=\s*(\d+(?:\.\d+){0,2})$/);
    if (from) return { lo: { n: from[1].split('.').map(Number), pre: null }, hi: null };
  }
  if (!nums) return null;
  if (kind === 'image') { // a variant suffix (-alpine, -bookworm) is not a prerelease
    if (/^-(rc|alpha\d|beta)/i.test(nums[4]) && parts.length === 3) return { point: parseVersion(s) };
    if (nums[4] !== '' && !/^-[A-Za-z]/.test(nums[4])) return null;
    return parts.length === 3 ? { point: { n: parts, pre: null } } : interval(parts);
  }
  if (parts.length === 3) { const v = parseVersion(s); return v && { point: v }; }
  return nums[4] === '' ? interval(parts) : null;
}

// ------------------------------------------------------------------ advisories

const normPy = (n) => n.toLowerCase().replace(/[-_.]+/g, '-');
export function sameName(eco, a, b) {
  if (eco === 'PyPI') return normPy(a) === normPy(b);
  if (eco === 'GitHub Actions') return a.toLowerCase() === b.toLowerCase();
  return a === b;
}

// Affected intervals of one advisory for one package.
// → { ranges: [{lo, hi, incl, bad}], versions, listOnly, blind }: listOnly when an entry has
// only a version list, blind when it has only commit ranges or nothing.
export function affectedOf(adv, eco, name) {
  const py = eco === 'PyPI';
  const ranges = []; const versions = [];
  let blind = false; let matched = false; let listOnly = false;
  for (const a of Array.isArray(adv.affected) ? adv.affected : []) {
    if (!a || !a.package || a.package.ecosystem !== eco || !sameName(eco, String(a.package.name), name)) continue;
    matched = true;
    const own = [];
    for (const r of Array.isArray(a.ranges) ? a.ranges : []) {
      if (r.type === 'GIT') continue;
      let cur = null;
      for (const e of Array.isArray(r.events) ? r.events : []) {
        if (e.introduced !== undefined) {
          if (cur) own.push(cur);
          const all = String(e.introduced) === '0';
          const lo = all ? null : parseVersion(e.introduced, { py });
          cur = { lo, hi: null, incl: false, text: [all ? '' : `>= ${e.introduced}`], bad: !all && !lo };
        } else if (cur && (e.fixed !== undefined || e.last_affected !== undefined)) {
          const incl = e.fixed === undefined;
          const raw = incl ? e.last_affected : e.fixed;
          cur.hi = parseVersion(raw, { py }); cur.incl = incl; cur.bad = cur.bad || !cur.hi;
          cur.text.push(`${incl ? '<=' : '<'} ${raw}`);
          own.push(cur); cur = null;
        }
      }
      if (cur) own.push(cur);
    }
    // an open range can carry the last version known to be affected: later ones are not known
    const known = String(a.database_specific?.last_known_affected_version_range || '').match(/^\s*(<=?)\s*(\S+)\s*$/);
    for (const r of own) {
      if (r.hi || !known) continue;
      r.known = parseVersion(known[2], { py }) || 'unreadable'; r.knownIncl = known[1] === '<=';
      r.text.push(`(last known affected: ${known[1]} ${known[2]})`);
    }
    const listed = (Array.isArray(a.versions) ? a.versions : []).map(String);
    versions.push(...listed); ranges.push(...own);
    if (!own.length && !listed.length) blind = true;
    if (!own.length && listed.length) listOnly = true;
  }
  return { ranges, versions, listOnly, blind: blind || !matched };
}

export function rangeText(aff) {
  const parts = aff.ranges.map((r) => r.text.filter(Boolean).join(', ').replace(/^\(/, 'all versions (').replace(', (', ' (') || 'all versions');
  if (!parts.length && aff.versions.length) parts.push(`versions ${aff.versions.slice(0, 12).join(', ')}${aff.versions.length > 12 ? ` and ${aff.versions.length - 12} more` : ''}`);
  return parts.length ? [...new Set(parts)].join(' or ') : 'not stated as versions';
}

function pointIn(r, v) {
  if (r.bad) return null;
  if (r.lo) { const c = compareVersions(v, r.lo); if (c === null) return null; if (c < 0) return false; }
  if (r.hi) { const c = compareVersions(v, r.hi); if (c === null) return null; if (r.incl ? c > 0 : c >= 0) return false; }
  if (r.known) { const c = r.known === 'unreadable' ? null : compareVersions(v, r.known); if (c === null || (r.knownIncl ? c > 0 : c >= 0)) return null; }
  return true;
}
// How much of [set.lo, set.hi) the affected range r covers.
function overlap(r, set) {
  if (r.bad) return 'some';
  if (r.hi) { const c = compareVersions(r.hi, set.lo); if (c === null) return 'some'; if (r.incl ? c < 0 : c <= 0) return 'none'; }
  if (r.lo && set.hi) { const c = compareVersions(r.lo, set.hi); if (c === null) return 'some'; if (c >= 0) return 'none'; }
  const fromStart = !r.lo || (compareVersions(r.lo, set.lo) ?? 1) <= 0;
  const toEnd = r.known ? r.known !== 'unreadable' && set.hi !== null && (compareVersions(r.known, set.hi) ?? -1) >= 0 : !r.hi || (set.hi !== null && (compareVersions(r.hi, set.hi) ?? -1) >= 0);
  return fromStart && toEnd ? 'all' : 'some';
}

// 'yes' | 'no' | 'unknown'
export function inRange(aff, set) {
  if (!set) return 'unknown';
  if (set.point !== undefined) {
    if (set.text !== undefined && aff.versions.includes(set.text)) return 'yes';
    if (!set.point) return 'unknown';
    if (aff.versions.some((x) => { const v = parseVersion(x, { py: true }); return v && compareVersions(v, set.point) === 0; })) return 'yes';
    const hits = aff.ranges.map((r) => pointIn(r, set.point));
    if (hits.includes(true)) return 'yes';
    return hits.includes(null) || aff.blind ? 'unknown' : 'no';
  }
  const covers = aff.ranges.map((r) => overlap(r, set));
  const inside = covers.includes('all') ? 'all' : covers.includes('some') || aff.blind || aff.listOnly ? 'some' : 'none';
  if (inside === 'all') return 'yes';
  return inside === 'some' ? 'unknown' : 'no';
}

export function severityOf(adv) {
  const s = String(adv.database_specific?.severity || '').toLowerCase();
  return { critical: 'critical', high: 'high', moderate: 'medium', medium: 'medium', low: 'low' }[s] || 'unknown';
}

// ------------------------------------------------------------------ components

export const UNSUPPORTED = new Set(['yarn.lock', 'pnpm-lock.yaml', 'poetry.lock', 'uv.lock', 'Pipfile.lock', 'pyproject.toml', 'go.mod', 'Gemfile.lock', 'Cargo.lock', 'composer.lock']);
const PUBLIC_NPM = /^https:\/\/registry\.(npmjs\.org|yarnpkg\.com)\//;
const isWorkflow = (f) => /^\.github\/workflows\/[^/]+\.ya?ml$/.test(f) || /^action\.ya?ml$/.test(P.basename(f));
const isLock = (f) => /^(package-lock|npm-shrinkwrap)\.json$/.test(P.basename(f));
const isRequirements = (f) => /(^|[/._-])(requirements|constraints)([^/]*|\/[^/]+)\.(txt|in)$/i.test(f);
const isDockerfile = (f) => /^(docker|container)file[^/]*$|\.(docker|container)file$/i.test(P.basename(f));
const isCompose = (f) => /^(docker-)?compose([.-][^/]+)?\.ya?ml$/.test(P.basename(f));
const isHtml = (f) => /\.html?$/i.test(f);
// Package-manager settings; read only for where packages come from and for own names.
export const SOURCE_CONFIG = ['.npmrc', '.yarnrc', '.yarnrc.yml', 'bunfig.toml', 'pnpm-workspace.yaml', 'pip.conf', 'pip.ini', 'uv.toml', 'poetry.toml', 'Pipfile', 'pyproject.toml', 'setup.cfg', 'setup.py'];
export function isComponentFile(f) {
  return SOURCE_CONFIG.includes(P.basename(f)) || isWorkflow(f) || isLock(f) || P.basename(f) === 'package.json' || isRequirements(f) || isDockerfile(f) || isCompose(f) || isHtml(f);
}

const IMAGES = {
  nginx: ['Bitnami', 'nginx'], httpd: ['Bitnami', 'apache'], haproxy: ['Bitnami', 'haproxy'], 'envoyproxy/envoy': ['Bitnami', 'envoy'],
};
const GO_IMAGES = { traefik: { 2: 'github.com/traefik/traefik/v2', 3: 'github.com/traefik/traefik/v3' }, caddy: { 2: 'github.com/caddyserver/caddy/v2' } };

// cdnjs has its own library names; only these are known to be this npm package.
const CDNJS = {
  'angular.js': 'angular', 'twitter-bootstrap': 'bootstrap', 'lodash.js': 'lodash', 'moment.js': 'moment', 'handlebars.js': 'handlebars',
  jquery: 'jquery', vue: 'vue', react: 'react', 'chart.js': 'chart.js', d3: 'd3', axios: 'axios',
};

// Two spellings of one name, for the decision to hold a name back.
const foldName = (n) => normPy(String(n)).replace(/^@/, '');

// Is any package source in the repository not the public one? A sent name cannot
// be taken back, so one such setting, wherever it is, holds back every name of
// that ecosystem whose public origin is not recorded (scope settings: that scope).
// → { npm: file | null, scopes: Map(scope -> file), pypi: file | null }
function privateSources(files) {
  const out = { npm: null, scopes: new Map(), pypi: null };
  const urls = (t) => t.match(/[a-z][a-z0-9+.-]*:\/\/[^\s"',;)}\]]+/gi) || [];
  const only = (re, t) => { const u = urls(t); return u.length > 0 && u.every((x) => re.test(x)); };
  const PYPI = /^https:\/\/pypi\.org(\/|$)/; const NPM = /^https:\/\/registry\.(npmjs\.org|yarnpkg\.com)(\/|$)/;
  for (const [file, text] of files) {
    const base = P.basename(file);
    const recipe = isDockerfile(file) || isCompose(file) || isWorkflow(file);
    const lines = text.split(/\r?\n/);
    if (text.includes('\0') && (isRequirements(file) || SOURCE_CONFIG.includes(base))) { out.npm ||= file; out.pypi ||= file; }
    // the name of an own package that is computed cannot be told from the names in use
    if (base === 'setup.py' && /\bsetup\s*\(/.test(text) && !/\bname\s*=\s*["']/.test(text)) out.pypi ||= file;
    lines.forEach((l, i) => {
      if (/^\s*[#;]/.test(l)) return;
      if (base === '.npmrc' || base === '.yarnrc') {
        const m = l.match(/^\s*"?(?:(@[^:\s"]+):)?registry"?\s*[=\s]\s*(.+)$/);
        if (m && !only(NPM, m[2])) { if (m[1]) out.scopes.set(m[1].toLowerCase(), file); else out.npm ||= file; }
      } else if (['.yarnrc.yml', 'bunfig.toml', 'pnpm-workspace.yaml'].includes(base)) {
        if (/registry\w*["']?\s*[:=]\s*\S/i.test(l) ? !only(NPM, l) : urls(l).length > 0 && !only(NPM, l) && /(?:@[\w.-]+|default)["']?\s*[:=]/.test(l)) out.npm ||= file;
      } else if (recipe && /\b(?:npm|pnpm|yarn|bun)\b.*registry|(?:NPM|YARN|BUN)_\w*REGISTRY|\bregistry-url\b/i.test(l) && !only(NPM, l)) out.npm ||= file;
      if (isRequirements(file)) {
        const m = l.match(/^\s*(?:-i|-f|--(?:extra-)?index-url|--find-links|--no-index)(.*)$/);
        if (m && !only(PYPI, m[1])) out.pypi ||= file;
      } else if (recipe || ['pip.conf', 'pip.ini', 'uv.toml', 'poetry.toml', 'pyproject.toml', 'setup.cfg', 'Pipfile'].includes(base)) {
        const set = /index[-_]urls?\b|find[-_]links\b|\bPIP_\w*(?:INDEX|LINKS)\w*|\bUV_\w*INDEX\w*|\bpip[\d.]*\s.*\s(?:-[if]|--no-index)/i.test(l) || (!recipe && /^\s*(?:no[-_]index\b|index\s*=\s*\[)/.test(l));
        if (set && !only(PYPI, l)) out.pypi ||= file;
        if (!recipe && /^\s*\[\[\s*(?:source|tool\.(?:poetry\.source|uv\.index|pdm\.source)|index)\s*\]\]/.test(l)) {
          let end = i + 1; while (end < lines.length && !/^\s*\[/.test(lines[end])) end += 1;
          const body = lines.slice(i + 1, end).join('\n');
          if (!only(PYPI, body) && !(/^\s*name\s*=\s*["']pypi["']/im.test(body) && !/\burl\b/.test(body))) out.pypi ||= file;
        }
      }
    });
  }
  return out;
}

// Names of the packages this repository defines, per ecosystem.
function ownNames(files) {
  const own = { npm: new Set(), PyPI: new Set() };
  for (const [f, t] of files) {
    const base = P.basename(f);
    const py = { 'pyproject.toml': /^\s*name\s*=\s*["']([^"']+)["']/gm, 'setup.cfg': /^\s*name\s*=\s*(\S+)/gm, 'setup.py': /\bname\s*=\s*["']([^"']+)["']/g }[base];
    if (py) for (const m of t.matchAll(py)) own.PyPI.add(foldName(m[1]));
    if (base !== 'package.json' && !isLock(f)) continue;
    let v; try { v = JSON.parse(t); } catch { for (const m of t.matchAll(/"name"\s*:\s*"([^"]+)"/g)) own.npm.add(foldName(m[1])); continue; }
    if (v && typeof v.name === 'string') own.npm.add(foldName(v.name));
    for (const [k, e] of Object.entries((isLock(f) && v && v.packages) || {})) if (!k.includes('node_modules/') && e && typeof e.name === 'string') own.npm.add(foldName(e.name));
  }
  return own;
}

const NAME = { npm: /^(?:@[\w~-][\w.~-]*\/)?[\w~-][\w.~-]*$/, 'GitHub Actions': /^[\w.-]+\/[\w.-]+$/ };

// The values of `key:` on one YAML line, also inside { } and with quotes; '' when none is on the line.
const yamlValues = (l, key) => [...l.matchAll(new RegExp(`(?:^\\s*(?:-\\s+)?|[{,]\\s*)["']?${key}["']?\\s*:(?=\\s|$)\\s*(?:"([^"]*)"|'([^']*)'|([^\\s"',}#]+))?`, 'g'))].map((m) => m[1] ?? m[2] ?? m[3] ?? '');

// files: Map(path -> text). ctx: { owners: Set of lower-case owners of the
// remotes, config: Map of source settings git does not track }.
// → { components: [{ecosystem, name, version, file, line, set, note?, private?}], gaps: [text], unread: [file] }
export function collectComponents(files, ctx = {}) {
  const components = []; const gaps = []; const unread = [];
  const add = (c) => {
    // a URL can hold credentials: a version that is not a plain one is not shown
    if (!/^[\w.+~^<>=!*|,() -]*$/.test(c.version)) { c.version = '(not a plain version)'; c.set = null; }
    if (SECRET_PATTERNS.some(([, re]) => re.test(c.name)) || (NAME[c.ecosystem] && !NAME[c.ecosystem].test(c.name))) { c.name = '(not a package name)'; c.private = 'it is not a package name, or has the shape of a secret'; }
    components.push(c);
  };
  const image = (ref, file, line) => {
    const clean = ref.replace(/@sha256:[0-9a-f]+$/i, '');
    const m = clean.match(/^(.*?)(?::([^:/]+))?$/);
    const base = m[1].replace(/^docker\.io\//, '').replace(/^library\//, '');
    const tag = m[2] || '';
    if (/\$/.test(ref)) { gaps.push(`${file}:${line}: image name with a variable`); return; }
    if (IMAGES[base]) { add({ ecosystem: IMAGES[base][0], name: IMAGES[base][1], version: tag || '(no tag)', file, line, set: versionSet(tag, 'image') }); return; }
    if (GO_IMAGES[base]) {
      const set = versionSet(tag, 'image');
      const major = set && (set.point || set.lo).n[0];
      const name = set && GO_IMAGES[base][major];
      if (name) { add({ ecosystem: 'Go', name, version: tag, file, line, set }); return; }
    }
    if (base !== 'scratch') gaps.push(`${file}:${line}: no advisory mapping for image ${clean}`);
  };
  const json = (file, text) => {
    try { const v = JSON.parse(text); if (v && typeof v === 'object') return v; } catch { /* named below, without the parser's quote of the file */ }
    gaps.push(`${file}: not valid JSON, not read`); unread.push(file);
    return null;
  };
  const src = privateSources(new Map([...files, ...(ctx.config || [])]));
  const own = ownNames(files);
  const lockDirs = new Set([...files.keys()].filter(isLock).map((f) => P.dirname(f)));

  for (const [file, text] of files) {
    const lines = text.split(/\r?\n/);
    if (text.includes('\0')) { gaps.push(`${file}: not plain text, not read`); unread.push(file); continue; }
    if (isWorkflow(file)) {
      lines.forEach((l, i) => {
       for (const ref of yamlValues(l, 'uses')) {
        if (ref.startsWith('./')) continue;
        if (ref.startsWith('docker://')) { image(ref.slice(9), file, i + 1); continue; }
        const r = ref.match(/^([^/@]+\/[^/@]+)(?:\/[^@]*)?@(.+)$/);
        if (!r) { gaps.push(`${file}:${i + 1}: a uses line that is not owner/repo@ref`); continue; }
        const c = { ecosystem: 'GitHub Actions', name: r[1], version: r[2], file, line: i + 1 };
        if (/^[0-9a-f]{40}$/i.test(r[2])) {
          const v = ((l.match(/\s#\s*(.*)$/) || [])[1] || '').match(/^v?\d+(\.\d+){0,2}(?=\s|$)/);
          if (v) { c.version = v[0]; c.note = `commit-pinned; version ${v[0]} is taken from the comment on the line`; }
          c.set = v ? versionSet(v[0], 'action') : null;
        } else c.set = versionSet(r[2], 'action');
        if (ctx.owners?.has(r[1].split('/')[0].toLowerCase())) c.private = 'an action of this repository\'s own owner';
        add(c);
       }
      });
    } else if (isLock(file)) {
      const v = json(file, text);
      if (!v) continue;
      const lockEntry = (name, e) => {
        if (!e || typeof e !== 'object') return;
        const c = { ecosystem: 'npm', name: String(e.name || name), version: String(e.version || ''), file, set: versionSet(e.version, 'npm') };
        if (e.link) { c.version = '(workspace link)'; c.set = null; c.private = 'a package of this repository'; } else if (!PUBLIC_NPM.test(String(e.resolved || ''))) c.private = 'the lock file does not say it comes from the public npm registry';
        add(c);
      };
      if (v.packages && typeof v.packages === 'object') {
        for (const [k, e] of Object.entries(v.packages)) if (k.includes('node_modules/')) lockEntry(k.slice(k.lastIndexOf('node_modules/') + 13), e);
      } else {
        const walk = (deps) => { for (const [k, e] of Object.entries(deps || {})) { lockEntry(k, e); if (e && e.dependencies) walk(e.dependencies); } };
        walk(v.dependencies);
      }
    } else if (P.basename(file) === 'package.json') {
      if (lockDirs.has(P.dirname(file))) continue;
      const v = json(file, text);
      if (!v) continue;
      for (const key of ['dependencies', 'devDependencies', 'optionalDependencies']) {
        for (const [name, spec] of Object.entries(v[key] || {})) {
          const c = { ecosystem: 'npm', name, version: String(spec), file, set: versionSet(spec, 'npm') };
          if (/[:/]/.test(String(spec))) { c.private = 'it is installed from a URL, a path or an alias'; } else {
            if (src.npm) c.private = `${src.npm} names a registry that is not known to be the public one`;
          }
          add(c);
        }
      }
    } else if (isRequirements(file)) {
      // the settings of an included file that is not read here are not known
      const includes = lines.map((l) => l.match(/^\s*(?:-r|-c|--requirement|--constraint)[\s=]*([^\s#]+)/)).filter(Boolean).map((m) => P.normalize(P.join(P.dirname(file), m[1])));
      const blind = includes.some((f) => !isRequirements(f) || !files.has(f));
      lines.forEach((l, i) => {
        const s = l.replace(/(^|\s)#.*$/, '').replace(/\s*\\$/, '').trim();
        if (!s || s.startsWith('--hash')) return;
        if (s.startsWith('-')) { if (/^(-[rce]|--requirement|--constraint|--editable)/.test(s)) gaps.push(`${file}:${i + 1}: an included file or editable install is not followed`); return; }
        if (/^[^\s;@[]*(?:[/\\]|\.(?:whl|zip|tar\.gz|tgz)(?=[\s;@[]|$))/.test(s)) { gaps.push(`${file}:${i + 1}: a URL, a local file or a path is not looked up`); return; }
        const m = s.match(/^([A-Za-z0-9][A-Za-z0-9._-]*)\s*(?:\[[^\]]*\])?\s*(.*)$/);
        if (!m) return;
        const spec = m[2].replace(/;.*$/, '').replace(/\s--hash.*$/, '').trim();
        const c = { ecosystem: 'PyPI', name: normPy(m[1]), version: spec.replace(/^={2,3}\s*/, '') || '(any)', file, line: i + 1, set: versionSet(spec, 'pip') };
        if (/^@|:\/\//.test(spec)) { c.private = 'it is installed from a URL'; } else if (src.pypi) c.private = `${src.pypi} names a package index that is not known to be the public one, or could not be read for one`;
        else if (blind) c.private = 'its requirements file includes a file that is not read';
        add(c);
      });
    } else if (isDockerfile(file)) {
      const stages = new Set();
      lines.forEach((l, i) => {
        const m = l.match(/^\s*FROM\s+(?:--\S+\s+)*(\S+)(?:\s+AS\s+(\S+))?/i);
        if (!m) return;
        if (!stages.has(m[1].toLowerCase())) image(m[1], file, i + 1);
        if (m[2]) stages.add(m[2].toLowerCase());
      });
    } else if (isCompose(file)) {
      lines.forEach((l, i) => { for (const ref of yamlValues(l, 'image')) { if (ref) image(ref, file, i + 1); else gaps.push(`${file}:${i + 1}: an image line without a name`); } });
    } else if (isHtml(file)) {
      lines.forEach((l, i) => {
        const mentions = [...l.matchAll(/\/\/(?:cdn\.jsdelivr\.net|unpkg\.com|cdnjs\.cloudflare\.com)\/[^"'\s<>]/gi)].length;
        let read = 0;
        for (const m of l.matchAll(/\/\/cdn\.jsdelivr\.net\/combine\/([^"'\s?]+)/gi)) {
          const parts = m[1].split(',').map((x) => x.match(/^npm\/((?:@[a-z0-9._-]+\/)?[a-z0-9._-]+)(?:@([^/]+))?/i));
          if (parts.every(Boolean)) read += 1;
          for (const x of parts.filter(Boolean)) add({ ecosystem: 'npm', name: x[1], version: x[2] || '(no version)', file, line: i + 1, set: versionSet(x[2], 'npm') });
        }
        for (const m of l.matchAll(/\/\/(?:cdn\.jsdelivr\.net\/npm|unpkg\.com)\/((?:@[a-z0-9._-]+\/)?[a-z0-9._-]+)(?:@([^/"'\s?]+))?/gi)) { read += 1; add({ ecosystem: 'npm', name: m[1], version: m[2] || '(no version)', file, line: i + 1, set: versionSet(m[2], 'npm') }); }
        for (const m of l.matchAll(/\/\/cdnjs\.cloudflare\.com\/ajax\/libs\/([a-z0-9._-]+)\/([^/"'\s?]+)/gi)) {
          read += 1;
          const name = CDNJS[m[1].toLowerCase()];
          if (name) add({ ecosystem: 'npm', name, version: m[2], file, line: i + 1, set: versionSet(m[2], 'npm') });
          else gaps.push(`${file}:${i + 1}: no npm name is known for the cdnjs library ${m[1]} ${m[2]}`);
        }
        for (const m of l.matchAll(/<script\b[^>]*\ssrc\s*=\s*["']?(?:https?:)?\/\/([^"'\s>/]+)/gi)) if (!/^(cdn\.jsdelivr\.net|unpkg\.com|cdnjs\.cloudflare\.com)$/i.test(m[1])) gaps.push(`${file}:${i + 1}: a script from another address is not looked up`);
        if (mentions > read) gaps.push(`${file}:${i + 1}: a CDN address that is not read`);
      });
    }
  }
  for (const c of components) {
    const scope = c.ecosystem === 'npm' && src.scopes.get(c.name.split('/')[0].toLowerCase());
    if (!c.private && scope) c.private = `${scope} names a registry for its scope that is not known to be the public one`;
  }
  for (const c of components) if (!c.private && own[c.ecosystem]?.has(foldName(c.name))) c.private = 'a package of this repository';
  return { components, gaps, unread };
}

// ------------------------------------------------------------------ lookup

// A name listed with --private in any spelling, or anything below a listed @scope or owner.
export function listedPrivate(name, entry) {
  const n = foldName(name); const p = foldName(entry.replace(/\/\*?$/, ''));
  return n === p || n.startsWith(`${p}/`);
}
export function isPrivateName(c, privateNames) {
  return Boolean(c.private) || privateNames.some((p) => listedPrivate(c.name, p));
}

async function post(base, body) {
  let res;
  try {
    res = await fetch(`${base}/v1/query`, { method: 'POST', redirect: 'error', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body), signal: AbortSignal.timeout(30000) });
  } catch { throw new Error('the advisory source could not be reached'); }
  if (!res.ok) throw new Error(`the advisory source answered HTTP ${res.status}`);
  let v;
  try { v = await res.json(); } catch { throw new Error('the advisory source did not answer with JSON'); }
  if (!v || typeof v !== 'object' || Array.isArray(v) || Object.keys(v).some((k) => k !== 'vulns' && k !== 'next_page_token')) throw new Error('the answer is not an OSV answer');
  if (v.vulns !== undefined && (!Array.isArray(v.vulns) || v.vulns.some((a) => !a || typeof a.id !== 'string'))) throw new Error('the answer is not an OSV answer');
  return v;
}

async function queryAll(base, ecosystem, name) {
  const out = []; const tokens = new Set();
  let token;
  for (;;) {
    const v = await post(base, { package: { ecosystem, name }, ...(token ? { page_token: token } : {}) });
    out.push(...(v.vulns || []));
    token = v.next_page_token;
    if (!token) return out.filter((a) => !a.withdrawn);
    if (tokens.has(token)) throw new Error('the advisory source repeats a page');
    tokens.add(token);
  }
}

// Look up every distinct public name once, eight at a time.
// → { answers: Map("eco\0name" -> [advisories]), errors: Map(message -> [names]), skipped: [{name, why}] }
export async function lookup(components, { base = OSV_URL, privateNames = [] } = {}) {
  const held = new Set(); const wanted = new Map(); const skipped = new Map(); const answers = new Map(); const errors = new Map();
  for (const c of components) {
    if (isPrivateName(c, privateNames)) { held.add(`${c.ecosystem}\0${foldName(c.name)}`); skipped.set(`${c.ecosystem} ${c.name}`, c.private || 'listed with --private'); continue; }
    wanted.set(`${c.ecosystem}\0${c.name}`, c);
  }
  // a name known to be private in one place is not sent for another
  for (const c of components) if (held.has(`${c.ecosystem}\0${foldName(c.name)}`)) wanted.delete(`${c.ecosystem}\0${c.name}`);
  const queue = [...wanted.entries()];
  await Promise.all(Array.from({ length: 8 }, async () => {
    for (let next = queue.shift(); next; next = queue.shift()) {
      const [key, c] = next;
      try { answers.set(key, await queryAll(base, c.ecosystem, c.name)); } catch (e) { errors.set(e.message, [...(errors.get(e.message) || []), c.name]); }
    }
  }));
  return { answers, errors, skipped };
}

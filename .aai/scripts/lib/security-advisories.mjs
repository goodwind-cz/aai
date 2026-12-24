// security-advisories.mjs — the "known vulnerabilities" part of /aai-security-audit
// (spec-security-audit-with-remediation D4): which components the tracked files
// use, which versions a reference can mean, and what the public OSV database
// says about them. Pure functions plus one fetch loop; the caller passes file
// contents in. What is shown or sent passes security-output.mjs.
//
// Node stdlib only (docs/TECHNOLOGY.md).

import path from 'node:path';
import { T, S, AuditError, errorText, ask, at, fits, join } from './security-output.mjs';
import { lineFinder } from './security-audit-core.mjs';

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
      if (!r || r.type === 'GIT') continue;
      let cur = null;
      for (const e of Array.isArray(r.events) ? r.events : []) {
        if (!e) continue;
        if (e.introduced !== undefined) {
          if (cur) own.push(cur);
          const all = String(e.introduced) === '0';
          const lo = all ? null : parseVersion(e.introduced, { py });
          cur = { lo, hi: null, incl: false, text: all ? [] : [T`>= ${S.version(String(e.introduced))}`], bad: !all && !lo };
        } else if (cur && (e.fixed !== undefined || e.last_affected !== undefined)) {
          const incl = e.fixed === undefined;
          const raw = incl ? e.last_affected : e.fixed;
          cur.hi = parseVersion(raw, { py }); cur.incl = incl; cur.bad = cur.bad || !cur.hi;
          cur.text.push(incl ? T`<= ${S.version(String(raw))}` : T`< ${S.version(String(raw))}`);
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
      r.last = known[1] === '<=' ? T`(last known affected: <= ${S.version(known[2])})` : T`(last known affected: < ${S.version(known[2])})`;
    }
    const listed = (Array.isArray(a.versions) ? a.versions : []).map(String);
    versions.push(...listed); ranges.push(...own);
    if (!own.length && !listed.length) blind = true;
    if (!own.length && listed.length) listOnly = true;
  }
  return { ranges, versions, listOnly, blind: blind || !matched };
}

export function rangeText(aff) {
  const parts = new Map(aff.ranges.map((r) => { const t = T`${r.text.length ? join(r.text) : T`all versions`}${r.last ? T` ${r.last}` : T``}`; return [String(t), t]; }));
  if (parts.size) return join([...parts.values()], ' or ');
  if (!aff.versions.length) return T`not stated as versions`;
  return T`versions ${join(aff.versions.slice(0, 12).map((v) => S.version(v)))}${aff.versions.length > 12 ? T` and ${aff.versions.length - 12} more` : T``}`;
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
  return s === 'moderate' ? 'medium' : ['critical', 'high', 'medium', 'low'].includes(s) ? s : 'unknown';
}

// ------------------------------------------------------------------ components

export const UNSUPPORTED = new Set(['yarn.lock', 'pnpm-lock.yaml', 'poetry.lock', 'uv.lock', 'Pipfile.lock', 'pyproject.toml', 'Pipfile', 'setup.cfg', 'setup.py', 'bun.lock', 'bun.lockb', 'go.mod', 'Gemfile.lock', 'Cargo.lock', 'composer.lock']);
const isWorkflow = (f) => /^\.github\/workflows\/[^/]+\.ya?ml$/.test(f) || /^action\.ya?ml$/.test(P.basename(f));
const isLock = (f) => /^(package-lock|npm-shrinkwrap)\.json$/.test(P.basename(f));
const isRequirements = (f) => /(^|[/._-])(requirements|constraints)([^/]*|\/[^/]+)\.(txt|in)$/i.test(f);
const isDockerfile = (f) => /^(docker|container)file[^/]*$|\.(docker|container)file$/i.test(P.basename(f));
const isCompose = (f) => /^(docker-)?compose([.-][^/]+)?\.ya?ml$/.test(P.basename(f));
const isHtml = (f) => /\.html?$/i.test(f);
export function isComponentFile(f) {
  return isWorkflow(f) || isLock(f) || P.basename(f) === 'package.json' || isRequirements(f) || isDockerfile(f) || isCompose(f) || isHtml(f);
}

// An image counts only when its whole reference has this form.
const IMAGE = /^(?:(?:docker\.io\/)?(?:library\/)?(nginx|httpd|haproxy|traefik|caddy)|(?:docker\.io\/)?(envoyproxy\/envoy))(?::([A-Za-z0-9_][A-Za-z0-9_.-]{0,127}))?(?:@sha256:[0-9a-f]{64})?$/;
const IMAGES = new Map(Object.entries({
  nginx: ['Bitnami', 'nginx'], httpd: ['Bitnami', 'apache'], haproxy: ['Bitnami', 'haproxy'], 'envoyproxy/envoy': ['Bitnami', 'envoy'],
}));
const GO_IMAGES = new Map([['traefik 2', 'github.com/traefik/traefik/v2'], ['traefik 3', 'github.com/traefik/traefik/v3'], ['caddy 2', 'github.com/caddyserver/caddy/v2']]);

// Well-known public libraries. cdnjs has its own names for some; a page can only
// make the audit send one of the npm names on the right.
const CDNJS = new Map(Object.entries({
  'angular.js': 'angular', 'twitter-bootstrap': 'bootstrap', 'lodash.js': 'lodash', 'moment.js': 'moment', 'handlebars.js': 'handlebars',
  jquery: 'jquery', vue: 'vue', react: 'react', 'chart.js': 'chart.js', d3: 'd3', axios: 'axios',
}));
const LIBRARIES = new Set(CDNJS.values());

// ------------------------------------------------------------------ public origin

// A name is sent only when the files record a public origin for it, or the user
// marks it as public (D4). Nothing is concluded from what a file does not say.
//
// npm: one form, compared as a whole text. Nothing of the address is dropped,
// decoded or changed first, so an address that differs in one character is no
// record. A scoped name can be private on the public registry too, and a name
// with an upper case letter can be a secret, so neither has the form.
const NPM_NAME = /^[a-z0-9][a-z0-9._-]{0,79}$/;
const NPM_VERSION = /^\d{1,9}\.\d{1,9}\.\d{1,9}(?:-[0-9A-Za-z.-]{1,60})?$/;
const isPublicEntry = (name, { version, resolved }) => typeof version === 'string' && NPM_NAME.test(name) && NPM_VERSION.test(version) && resolved === `https://registry.npmjs.org/${name}/-/${name}-${version}.tgz`;
// What a manifest may say about a name without being a record against it: a
// range of versions, as whole words.
const RANGE_WORD = /^(?:\|\||-|latest|next|[<>]=?|[~^=]|(?:[<>]=?|[~^=])?v?(?:\d{1,9}|[xX*])(?:\.(?:\d{1,9}|[xX*])){0,2}(?:-[0-9A-Za-z-]{1,40}(?:\.[0-9A-Za-z-]{1,40}){0,5})?)$/;
const isRange = (v) => typeof v === 'string' && v.length <= 200 && !/\.(?:tgz|tar)/i.test(v) && v.trim().split(/ +/).every((w) => w === '' || RANGE_WORD.test(w));
// The package a key of `overrides` or `resolutions` is about: its last name, without a version.
const keyName = (k) => { const m = k.match(/(?:^|[/>])((?:@[^/@>]+\/)?[^/@>]+)(?:@[^>]*)?$/); return m ? m[1] : k; };

// Actions: exact repositories whose page github.com served without a sign-in on
// 2026-12-24. An owner is not enough: it can have private repositories too.
const PUBLIC_ACTIONS = new Set(`actions/cache actions/checkout actions/configure-pages actions/create-github-app-token actions/dependency-review-action
  actions/deploy-pages actions/download-artifact actions/github-script actions/labeler actions/setup-dotnet actions/setup-go actions/setup-java
  actions/setup-node actions/setup-python actions/stale actions/upload-artifact actions/upload-pages-artifact aquasecurity/trivy-action
  astral-sh/setup-uv aws-actions/configure-aws-credentials azure/login codecov/codecov-action denoland/setup-deno docker/build-push-action
  docker/login-action docker/metadata-action docker/setup-buildx-action docker/setup-qemu-action dorny/paths-filter github/codeql-action
  gitleaks/gitleaks-action google-github-actions/auth hashicorp/setup-terraform oven-sh/setup-bun peter-evans/create-pull-request
  pnpm/action-setup reviewdog/action-setup ruby/setup-ruby shivammathur/setup-php softprops/action-gh-release tj-actions/changed-files
  vampire/setup-wsl`.split(/\s+/));

const foldName = (n) => normPy(String(n)).replace(/^@/, '');
const keyOf = (c) => `${c.ecosystem}\0${c.name}`;

// --private: any spelling, and anything below a listed @scope or owner.
export function listedPrivate(name, entry) {
  const n = foldName(name); const p = foldName(entry.replace(/\/\*?$/, ''));
  return n === p || n.startsWith(`${p}/`);
}
const isPrivateName = (c, privateNames) => privateNames.some((p) => listedPrivate(c.name, p));
// --public: exactly this name, or @scope/* or owner/* for what is below it.
export function listedPublic(c, entry) {
  const spell = (n) => (c.ecosystem === 'PyPI' ? normPy(n) : c.ecosystem === 'GitHub Actions' ? n.toLowerCase() : n);
  return entry.endsWith('/*') ? spell(c.name).startsWith(spell(entry.slice(0, -1))) : spell(c.name) === spell(entry);
}

// Sets c.held on each component: null when its name may be sent, else why not.
// `against`: [{ ecosystem, name, why }], what the files say against a public origin.
export function decide(components, { privateNames = [], publicNames = [], against: records = [] } = {}) {
  const recorded = new Set(components.filter((c) => c.origin).map(keyOf));
  const contrary = new Map(records.map((c) => [`${c.ecosystem}\0${foldName(c.name)}`, c.why]));
  for (const c of components) {
    const against = contrary.get(`${c.ecosystem}\0${foldName(c.name)}`);
    c.held = null;
    if (c.unnamed) c.held = T`it does not have the shape of a package name`;
    else if (isPrivateName(c, privateNames)) c.held = T`marked with --private`;
    else if (publicNames.some((p) => listedPublic(c, p))) c.held = null;
    else if (against) c.held = against;
    else if (!recorded.has(keyOf(c))) c.held = T`no public origin is recorded${c.ecosystem === 'npm' && c.name.startsWith('@') ? T`, and a scoped name can be private on the public registry too` : T``}; if it is public, allow it with --public`;
  }
}

// ------------------------------------------------------------------ pages

// A page is not read as HTML: whether a tag is live, in a comment or in the text
// of a script is not decided, and a page never records an origin. A tag of one
// exact form names a component; every other mention of these sites is a gap.
const CDN = /(?:cdn\.jsdelivr\.net|unpkg\.com|cdnjs\.cloudflare\.com)/gi;
const TAG = /<(script|link)((?:[ \t\r\n]+[A-Za-z][A-Za-z-]*(?:=(?:"[^"<>]*"|'[^'<>]*'))?)+)[ \t\r\n]*\/?>/g;
const ATTRIBUTE = /([A-Za-z-]+)(?:=(?:"([^"]*)"|'([^']*)'))?/g;
// The packages one address names, [[name, version, isCdnjs]], or null when it has another form.
function cdnPackages(address) {
  const m = address.match(/^(?:https?:)?\/\/(unpkg\.com|cdn\.jsdelivr\.net|cdnjs\.cloudflare\.com)\/([A-Za-z0-9@._/,-]+)$/);
  if (!m || /(?:^|\/)\.\.?(?:\/|$)/.test(m[2])) return null;
  const spec = (p) => { const x = p.match(/^((?:@[^/@,]+\/)?[^/@,]+)(?:@([^/@,]+))?(?:\/[^,]*)?$/); return x && [x[1], x[2] || '']; };
  const all = (l) => (l.length && l.every(Boolean) ? l : null);
  if (m[1] === 'unpkg.com') return all([spec(m[2])]);
  if (m[1] === 'cdnjs.cloudflare.com') { const x = m[2].match(/^ajax\/libs\/([^/,]+)\/([^/,]+)(?:\/[^,]*)?$/); return x && [[x[1], x[2], true]]; }
  const npm = (p) => (p.startsWith('npm/') ? spec(p.slice(4)) : null);
  return m[2].startsWith('combine/') ? all(m[2].slice(8).split(',').map(npm)) : all([npm(m[2])]);
}

// ------------------------------------------------------------------ YAML and Dockerfiles

const MAX_LINE = 8192; // characters; a longer line is named, not read

// The lines of a YAML file without comments and without the text of block
// scalars ("run: |"), which is no key of the file.
function yamlCode(lines) {
  let block = -1;
  return lines.map((l) => {
    if (l.length > MAX_LINE) return '';
    const indent = l.match(/^\s*/)[0].length;
    if (block >= 0 && (indent > block || indent === l.length)) return '';
    block = -1;
    let quote = ''; let end = l.length;
    for (let i = indent; i < l.length; i += 1) {
      const c = l[i];
      if (quote) { if (c === '\\' && quote === '"') i += 1; else if (c === quote) quote = ''; } else if ((c === '"' || c === "'") && /[\s{[,:-]/.test(l[i - 1] ?? ' ')) quote = c;
      else if (c === '#' && /\s/.test(l[i - 1] ?? ' ')) { end = i; break; }
    }
    const code = l.slice(0, end).trimEnd();
    if (/(?:^|[\s:-])[|>][-+0-9]{0,2}$/.test(code)) {
      const lead = code.match(/^(?:\s*-(?=\s))*\s*/)[0];
      block = /[|>]/.test(code[lead.length]) ? lead.lastIndexOf('-') : lead.length;
    }
    return code;
  });
}
// The values of `key:` on one such line, also inside { } and with quotes; '' when none is on the line.
const yamlValues = (l, key) => [...l.matchAll(new RegExp(`(?:^\\s*(?:-\\s+)*|[{,]\\s*)["']?${key}["']?\\s*:(?=\\s|$)\\s*(?:"([^"]*)"|'([^']*)'|([^\\s"',}#]+))?`, 'g'))].map((m) => m[1] ?? m[2] ?? m[3] ?? '');

// The instructions of a Dockerfile: [{ text, line }]; the lines of a heredoc belong to none.
function dockerInstructions(lines) {
  const out = [];
  for (let i = 0; i < lines.length; i += 1) {
    if (/^\s*#/.test(lines[i])) continue;
    const line = i + 1; const parts = [lines[i]];
    while (parts.at(-1) !== null && /\\\s{0,50}$/.test(parts.at(-1)) && i + 1 < lines.length) { i += 1; while (i + 1 < lines.length && /^\s*#/.test(lines[i])) i += 1; parts.push(/^\s*#/.test(lines[i]) ? '' : lines[i]); }
    const text = parts.map((p) => p.replace(/\\\s{0,50}$/, ' ')).join('');
    let open = false;
    if (/^\s*(?:RUN|COPY|ADD)\s/i.test(text)) {
      for (const [, dash, word] of text.matchAll(/(?<!<)<<(-?)["']?([A-Za-z_]\w*)["']?/g)) {
        do i += 1; while (i < lines.length && (dash ? lines[i].replace(/^\t+/, '') : lines[i]) !== word);
        if (i >= lines.length) { open = true; break; }
      }
    }
    out.push({ text, line, open });
  }
  return out;
}

// ------------------------------------------------------------------ what the files name

const REQUIREMENT = /^([A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?)\s*(?:\[[A-Za-z0-9._,\s-]*\])?\s*(.*)$/;
const PIP_SPEC = /^(?:===|==|~=|!=|<=|>=|<|>)\s*[A-Za-z0-9.*+!_-]+$/;

// files: Map(path -> text).
// → { components: [{ecosystem, name, version, file, line, set, note?, origin?, unnamed?}], against, gaps: [{ file, text }], unread: [file] }
// origin: what records that the name is public; against: [{ ecosystem, name, why }], what records that it is not from there.
export function collectComponents(files) {
  const components = []; const against = []; const gaps = []; const unread = [];
  const gap = (file, line, why) => gaps.push({ file, text: T`${at(file, line)}: ${why}` });
  // `name` is judged as the file spells it, before any folding
  const add = (c, spelled = c.name) => {
    if (!fits('name', spelled, c.ecosystem)) { c.unnamed = true; c.name = `\0${spelled}`; } // folding must not make it a name again
    if (!fits('version', c.version)) { gap(c.file, c.line, T`a version that does not have the shape of one is withheld and not compared`); c.set = null; }
    components.push(c);
  };
  const contrary = (name, file, why) => against.push({ ecosystem: 'npm', name, why: T`${at(file)}: ${why}` });
  const image = (ref, file, line) => {
    if (/\$/.test(ref)) { gap(file, line, T`image name with a variable`); return; }
    if (ref === 'scratch') return;
    const m = ref.match(IMAGE); const base = m && (m[1] || m[2]); const tag = (m && m[3]) || ''; const set = m && versionSet(tag, 'image');
    const c = { origin: 'a fixed name of this tool', version: tag || '(no tag)', file, line, set };
    const go = set && GO_IMAGES.get(`${base} ${(set.point || set.lo).n[0]}`);
    if (m && IMAGES.has(base)) { const [ecosystem, name] = IMAGES.get(base); add({ ...c, ecosystem, name }); } else if (go) add({ ...c, ecosystem: 'Go', name: go });
    else gap(file, line, T`no advisory mapping for image ${S.image(ref.replace(/@sha256:[0-9a-f]{64}$/, ''))}`);
  };
  const json = (file, text) => {
    try { const v = JSON.parse(text); if (v && typeof v === 'object') return v; } catch { /* named below, without the parser's quote of the file */ }
    gap(file, 0, T`not valid JSON, not read`); unread.push(file);
    return null;
  };
  // Every place where a manifest or a lock file says how a name is installed: a
  // value that is no range of versions is a record against the name.
  const installs = (o, file, nested = false) => {
    const todo = [[o, '']];
    for (const [x, parent] of todo) for (const [k, v] of Object.entries(x || {})) {
      const name = k === '.' ? parent : keyName(k);
      if (nested && v && typeof v === 'object' && !Array.isArray(v)) todo.push([v, name]);
      else if (!isRange(v)) contrary(name, file, T`it is installed from a URL, a path or an alias`);
    }
  };
  const FIELDS = ['dependencies', 'devDependencies', 'optionalDependencies'];
  const manifest = (v, file) => {
    if (typeof v.name === 'string') contrary(v.name, file, T`a package of this repository has this name`);
    for (const x of [...FIELDS.map((k) => v[k]), v.peerDependencies]) if (x && typeof x === 'object') installs(x, file);
    for (const x of [v.overrides, v.resolutions, v.pnpm?.overrides]) if (x && typeof x === 'object') installs(x, file, true);
  };
  const lockDirs = new Set([...files.keys()].filter(isLock).map((f) => P.dirname(f)));

  for (const [file, body] of files) {
    if (body.includes('\0')) { gap(file, 0, T`not plain text, not read`); unread.push(file); continue; }
    const text = body;
    const lines = isLock(file) || P.basename(file) === 'package.json' || isHtml(file) ? [] : text.split(/\r?\n/);
    lines.forEach((l, i) => { if (l.length > MAX_LINE) { gap(file, i + 1, T`a line too long to read`); lines[i] = ''; } });
    if (isWorkflow(file)) {
      yamlCode(lines).forEach((l, i) => {
        for (const ref of yamlValues(l, 'uses')) {
          if (ref.startsWith('./')) continue;
          if (ref.startsWith('docker://')) { image(ref.slice(9), file, i + 1); continue; }
          const r = ref.match(/^([A-Za-z0-9._-]+\/[A-Za-z0-9._-]+)(?:\/[A-Za-z0-9._/-]+)?@([A-Za-z0-9._/+-]+)$/);
          if (!r) { gap(file, i + 1, T`a uses line that is not owner/repo@ref`); continue; }
          const c = { ecosystem: 'GitHub Actions', name: r[1], version: r[2], file, line: i + 1 };
          if (/^[0-9a-f]{40}$/i.test(r[2])) {
            const v = ((lines[i].match(/\s#\s*(.*)$/) || [])[1] || '').match(/^v?\d{1,9}(\.\d{1,9}){0,2}(?=\s|$)/);
            c.version = v ? v[0] : '(a commit)';
            if (v) c.note = T`commit-pinned; version ${S.version(v[0])} is taken from the comment on the line`;
            c.set = v ? versionSet(v[0], 'action') : null;
          } else c.set = versionSet(r[2], 'action');
          if (PUBLIC_ACTIONS.has(r[1])) c.origin = 'a repository known to be public';
          add(c);
        }
      });
    } else if (isLock(file)) {
      const v = json(file, text);
      if (!v) continue;
      // `key`: the name of the entry; an alias has another one in its field `name`
      const lockEntry = (key, e, list) => {
        if (!e || typeof e !== 'object') { contrary(key, file, T`an entry of the lock file that cannot be read`); return; }
        const name = typeof e.name === 'string' ? e.name : key;
        const c = { ecosystem: 'npm', name, file, version: e.version === undefined ? '(no version)' : String(e.version), set: versionSet(e.version, 'npm') };
        if (name !== key) contrary(key, file, T`the lock file installs another package under this name`);
        if (e.link) { c.version = '(workspace link)'; c.set = null; contrary(name, file, T`a package of this repository`); } else if (isPublicEntry(name, e)) c.origin = 'its address in the lock file';
        else {
          if (e.version !== undefined && (typeof e.version !== 'string' || /[:/]/.test(e.version))) { c.version = '(an address)'; c.set = null; }
          if (!name.startsWith('@')) contrary(name, file, e.resolved === undefined ? T`the lock file gives no address for it` : T`the lock file gives an address that is not its address on the public npm registry`);
        }
        if (list) add(c);
      };
      const packages = v.packages && typeof v.packages === 'object' ? v.packages : null;
      for (const [k, e] of Object.entries(packages || {})) {
        const i = k.lastIndexOf('node_modules/');
        if (i >= 0) lockEntry(k.slice(i + 13), e, true);
        if (e && typeof e === 'object') manifest(i >= 0 ? { ...e, name: undefined } : e, file);
      }
      // the tree of version 1; version 2 holds it beside `packages`, where it can still speak against a name
      const todo = [v.dependencies];
      for (const deps of todo) for (const [k, e] of Object.entries(deps || {})) {
        lockEntry(k, e, !packages);
        if (e && typeof e.requires === 'object') installs(e.requires, file);
        if (e && e.dependencies) todo.push(e.dependencies);
      }
    } else if (P.basename(file) === 'package.json') {
      const v = json(file, text);
      if (!v) continue;
      manifest(v, file);
      if (lockDirs.has(P.dirname(file))) continue;
      for (const key of FIELDS) {
        for (const [name, spec] of Object.entries(v[key] || {})) {
          const c = { ecosystem: 'npm', name, version: String(spec), file, set: versionSet(spec, 'npm') };
          if (typeof spec !== 'string' || /[:/]/.test(spec)) { c.version = '(an address)'; c.set = null; }
          add(c);
        }
      }
    } else if (isRequirements(file)) {
      lines.forEach((l, i) => {
        const s = l.replace(/(^|\s)#.*$/, '').trim().replace(/\\$/, '').trim();
        if (!s || s.startsWith('--hash')) return;
        if (s.startsWith('-')) { if (/^(-[rce]|--requirement|--constraint|--editable)/.test(s)) gap(file, i + 1, T`an included file or editable install is not followed`); return; }
        if (/^[^\s;@[]*(?:[/\\]|\.(?:whl|zip|tar\.gz|tgz)(?=[\s;@[]|$))/.test(s)) { gap(file, i + 1, T`a URL, a local file or a path is not looked up`); return; }
        const m = s.match(REQUIREMENT);
        const spec = m ? m[2].replace(/;.*$/, '').replace(/(^|\s)--.*$/, '').trim().replace(/^\((.*)\)$/, '$1') : '';
        const url = spec.startsWith('@');
        if (!m || !(url || spec === '' || spec.split(',').every((x) => PIP_SPEC.test(x.trim())))) { gap(file, i + 1, T`a line that is not a requirement is withheld and not read`); return; }
        const c = { ecosystem: 'PyPI', name: normPy(m[1]), version: url ? '(an address)' : spec.replace(/^={2,3}\s*/, '') || '(any)', file, line: i + 1, set: url ? null : versionSet(spec, 'pip') };
        add(c, m[1]);
      });
    } else if (isDockerfile(file)) {
      const stages = new Set();
      for (const { text: l, line, open } of dockerInstructions(lines)) {
        if (open) { gap(file, line, T`a heredoc that does not end; the rest of the file is not read`); unread.push(file); }
        const m = l.match(/^\s*FROM\s+(?:--\S+\s+)*(\S+)(?:\s+AS\s+(\S+))?/i);
        const refs = m ? [m[1]] : /^\s*(?:COPY|ADD)\s/i.test(l) ? [...l.matchAll(/\s--from=(\S+)/gi)].map((x) => x[1])
          : /^\s*RUN\s/i.test(l) ? [...l.matchAll(/\s--mount=(\S+)/gi)].flatMap((x) => [...x[1].matchAll(/(?:^|,)["']?from=([^,"']+)/gi)].map((y) => y[1])) : [];
        for (const ref of refs.map((x) => x.replace(/["']/g, ''))) if (!stages.has(ref.toLowerCase()) && (m || !/^\d+$/.test(ref))) image(ref, file, line);
        if (m && m[2]) stages.add(m[2].toLowerCase());
      }
    } else if (isCompose(file)) {
      yamlCode(lines).forEach((l, i) => { for (const ref of yamlValues(l, 'image')) { if (ref) image(ref, file, i + 1); else gap(file, i + 1, T`an image line without a name`); } });
    } else if (isHtml(file)) {
      const lineAt = lineFinder(text); let read = 0;
      for (const tag of text.matchAll(TAG)) {
        const values = [...tag[2].matchAll(ATTRIBUTE)].filter((a) => a[1].toLowerCase() === (tag[1] === 'script' ? 'src' : 'href')).map((a) => a[2] ?? a[3] ?? '');
        if (values.length !== 1) continue;
        const line = lineAt(tag.index); const list = cdnPackages(values[0]);
        if (list) read += (tag[0].match(CDN) || []).length;
        else if (tag[1] === 'script' && /^\s*(?:https?:)?\/\//i.test(values[0])) gap(file, line, T`a script from another address is not looked up`);
        for (const [name, version, cdnjs] of list || []) {
          const c = { ecosystem: 'npm', name: cdnjs ? CDNJS.get(name) : name, version: version || '(no version)', file, line, set: versionSet(version, 'npm') };
          if (LIBRARIES.has(c.name)) c.origin = 'a fixed name of this tool';
          if (c.name) add(c); else gap(file, line, T`no npm name is known for the cdnjs library ${S.name(name, 'npm')} ${S.version(version)}`);
        }
      }
      const rest = (text.match(CDN) || []).length - read;
      if (rest > 0) gap(file, 0, T`${rest} other mention(s) of a CDN address, in text or in a tag of another form, are not looked up`);
    }
  }
  // versions are read from the lock file, so what it lacks is named
  const inLock = new Map(); // folder → names in its lock files
  for (const c of components) if (isLock(c.file)) { const d = P.dirname(c.file); if (!inLock.has(d)) inLock.set(d, new Set()); inLock.get(d).add(c.name); }
  const lost = new Set(unread.filter(isLock).map((f) => P.dirname(f)));
  for (const [file, text] of files) {
    const dir = P.dirname(file);
    if (P.basename(file) !== 'package.json' || !lockDirs.has(dir) || lost.has(dir)) continue;
    let v = {}; try { v = JSON.parse(text) || {}; } catch { /* already a gap */ }
    for (const key of FIELDS) for (const name of Object.keys(v[key] || {})) if (!inLock.get(dir)?.has(name)) gap(file, 0, T`${S.name(name, 'npm')} is not in the lock file beside it, so its version is not known`);
  }
  return { components, against, gaps, unread };
}

// ------------------------------------------------------------------ lookup

async function post(base, ecosystem, name, token) {
  let res;
  try { res = await ask(base, ecosystem, name, token); } catch (e) { throw e instanceof AuditError ? e : new AuditError(T`the advisory source could not be reached`); }
  if (!res.ok) throw new AuditError(T`the advisory source answered HTTP ${res.status}`);
  let v;
  try { v = await res.json(); } catch { throw new AuditError(T`the advisory source did not answer with JSON`); }
  if (!v || typeof v !== 'object' || Array.isArray(v) || Object.keys(v).some((k) => k !== 'vulns' && k !== 'next_page_token')) throw new AuditError(T`the answer is not an OSV answer`);
  if (v.vulns !== undefined && (!Array.isArray(v.vulns) || v.vulns.some((a) => !a || typeof a.id !== 'string'))) throw new AuditError(T`the answer is not an OSV answer`);
  return v;
}

async function queryAll(base, ecosystem, name) {
  const out = []; const tokens = new Set();
  let token;
  for (;;) {
    const v = await post(base, ecosystem, name, token);
    out.push(...(v.vulns || []));
    token = v.next_page_token;
    if (!token || typeof token !== 'string') return out.filter((a) => !a.withdrawn);
    if (tokens.has(token)) throw new AuditError(T`the advisory source repeats a page`);
    tokens.add(token);
  }
}

// Look up every distinct name that decide() did not hold back, eight at a time.
// → { answers: Map("eco\0name" -> [advisories]), errors: [[component, Text]] }
export async function lookup(components, { base = OSV_URL } = {}) {
  const answers = new Map(); const errors = [];
  const wanted = new Map(components.filter((c) => c.held === null).map((c) => [keyOf(c), c]));
  const queue = [...wanted.entries()];
  await Promise.all(Array.from({ length: 8 }, async () => {
    for (let next = queue.shift(); next; next = queue.shift()) {
      const [key, c] = next;
      try { answers.set(key, await queryAll(base, c.ecosystem, c.name)); } catch (e) { errors.push([c, errorText(e)]); }
    }
  }));
  return { answers, errors };
}

// attribution.mjs — the AAI attribution on PR bodies, issue comments and
// commit messages (spec-aai-attribution-footer D3-D5).
//
// One project key drives every surface: `attribution:` in
// docs/ai/project-config.yaml (lib/project-config.mjs owns the grammar).
//   absent      -> DEFAULT_TEMPLATE below
//   none        -> no attribution anywhere
//   <template>  -> the text after "Powered by", with {model} / {harness}
//   invalid     -> no attribution and a NOTE (fails closed: a project may set
//                  the key for licensing reasons)
// PR and issue line:  `Powered by <rendered>`
// Commit trailer:     `Powered-by: <rendered>`
//
// {model}: the caller's --model, else AAI_MODEL; a value that fails the
// project-config model-id grammar is omitted with a NOTE. {harness}: the
// label of detectHarness(env); `unknown` is omitted. No harness tells a
// script which model runs it, so nothing here guesses one.
//
// In an AAI project this attribution REPLACES the harness default footer and
// the harness co-author/session trailers, so both rewriters delete those
// lines first (also under `none`).
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { detectHarness, HARNESS_LABELS } from './harness.mjs';
import { loadProjectConfig, isModelId } from './project-config.mjs';

export const DEFAULT_TEMPLATE = 'AAI ({model}, {harness})';
export const LINE_PREFIX = 'Powered by ';
export const TRAILER_KEY = 'Powered-by';

// The harness default PR footer: link form with or without the robot emoji,
// and the plain form. The only place in .aai/ that spells it.
const HARNESS_FOOTER_RE = /^\s*(?:\u{1F916}\s*)?Generated with (?:\[Claude Code\]\([^)\s]*\)|Claude Code)\s*$/u;
// The harness default commit trailers.
const HARNESS_TRAILER_RE = /^(?:co-authored-by:\s*claude\b.*|claude-session:.*)$/i;
const OWN_TRAILER_RE = new RegExp(`^${TRAILER_KEY}:`, 'i');
const TRAILER_LINE_RE = /^[A-Za-z0-9][A-Za-z0-9-]*:\s/;
// A folded trailer value continues on lines that start with whitespace.
const CONTINUATION_RE = /^\s+\S/;

// renderTemplate(template, { model, harness }) -> text with unknown parts
// omitted and the brackets they leave tidied.
export function renderTemplate(template, { model = null, harness = null } = {}) {
  return template
    .replace(/\{model\}/g, model || '')
    .replace(/\{harness\}/g, harness || '')
    .replace(/\(\s*,\s*/g, '(')
    .replace(/\s*,\s*\)/g, ')')
    .replace(/,\s*,/g, ',')
    .replace(/\s*\(\s*\)/g, '')
    .replace(/\s{2,}/g, ' ')
    .trim();
}

function projectRoot(root) {
  if (root) return path.resolve(root);
  const top = spawnSync('git', ['rev-parse', '--show-toplevel'], { encoding: 'utf8' });
  return top.status === 0 && top.stdout.trim() ? top.stdout.trim() : process.cwd();
}

function trimTrailingBlank(lines) {
  const out = [...lines];
  while (out.length && out[out.length - 1].trim() === '') out.pop();
  return out;
}

// bodyLines(text) -> lines without the harness PR footer.
function bodyLines(text) {
  return String(text).replace(/\r\n/g, '\n').split('\n').filter((l) => !HARNESS_FOOTER_RE.test(l));
}

// applyFooter(text, line) -> body ending with a blank line and `line`
// (harness footer and any earlier copy of `line` removed; idempotent).
export function applyFooter(text, line) {
  let lines = bodyLines(text);
  if (line) lines = lines.filter((l) => l !== line);
  lines = trimTrailingBlank(lines);
  if (line) lines.push(...(lines.length ? ['', line] : [line]));
  return lines.length ? lines.join('\n') + '\n' : '';
}

// applyTrailer(text, trailer) -> commit message without the harness
// trailers or an earlier Powered-by line, ending with `trailer` in the
// trailer block (never in the subject paragraph); idempotent.
export function applyTrailer(text, trailer) {
  // A removed trailer takes its folded continuation lines with it.
  let lines = [];
  let dropping = false;
  for (const l of String(text).replace(/\r\n/g, '\n').split('\n')) {
    if (dropping && CONTINUATION_RE.test(l)) continue;
    const keep = !HARNESS_TRAILER_RE.test(l) && !OWN_TRAILER_RE.test(l);
    dropping = !keep;
    if (keep) lines.push(l);
  }
  lines = trimTrailingBlank(lines);
  if (trailer) {
    let start = lines.length;
    while (start > 0 && lines[start - 1].trim() !== '') start--;
    const last = lines.slice(start);
    const joins = start > 0 && last.length > 0 && TRAILER_LINE_RE.test(last[0])
      && last.every((l) => TRAILER_LINE_RE.test(l) || CONTINUATION_RE.test(l));
    if (joins || lines.length === 0) lines.push(trailer);
    else lines.push('', trailer);
  }
  return lines.length ? lines.join('\n') + '\n' : '';
}

// resolveAttribution({ root, env, model }) -> { line, trailer, notes,
// commitArgs, footer(text), commitMessage(text) }. line/trailer are null
// when there is no attribution.
export function resolveAttribution({ root = null, env = process.env, model = null } = {}) {
  const notes = [];
  const cfg = loadProjectConfig(projectRoot(root));
  const a = cfg.attribution || { state: 'absent', template: null, error: null };
  let template = null;
  if (a.state === 'absent') template = DEFAULT_TEMPLATE;
  else if (a.state === 'template') template = a.template;
  else if (a.state === 'invalid') notes.push(`attribution: ${cfg.file} value is invalid (${a.error}); no attribution written`);

  let text = null;
  if (template !== null) {
    let id = model !== null && model !== undefined && model !== '' ? String(model) : (env && env.AAI_MODEL) || null;
    if (id !== null && !isModelId(id)) {
      notes.push(`attribution: model id ${JSON.stringify(id)} is not a valid model id; omitted`);
      id = null;
    }
    const h = detectHarness(env || {});
    text = renderTemplate(template, { model: id, harness: HARNESS_LABELS[h] || null }) || null;
    if (text === null) notes.push('attribution: the template rendered empty; no attribution written');
  }
  const line = text ? LINE_PREFIX + text : null;
  const trailer = text ? TRAILER_KEY + ': ' + text : null;
  return {
    line,
    trailer,
    notes,
    commitArgs: trailer ? ['-m', trailer] : [],
    footer: (body) => applyFooter(body, line),
    commitMessage: (message) => applyTrailer(message, trailer),
  };
}

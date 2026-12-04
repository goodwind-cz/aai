// Source-backed intake rules and bounded draft edits. The caller serializes
// writes for one intake with the decision broker's SQLite transaction.
import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { parseFrontmatter } from './docs-model.mjs';
import { withSpecWriteGuard } from './spec-write-guard.mjs';

const PROFILES = {
  csv: {
    choices: ['atomic', 'partial'],
    mark: 'AAI:CSV-ROW-POLICY',
    title: 'CSV import row-error handling',
    heading: 'CSV row-error policy',
  },
  form: {
    choices: ['reuse', 'reject'],
    mark: 'AAI:FORM-RESUBMISSION-POLICY',
    title: 'Repeated form submission handling',
    heading: 'Form resubmission policy',
  },
};
const SLUG = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const INTAKES = new Map([['CHANGE', ['issues', 'change']], ['PRD', ['requirements', 'requirement']]]);
const digest = value => createHash('sha256').update(value).digest('hex');
const posix = value => value.split(path.sep).join('/');

// Refuse aliases, links at any component, and files outside the current checkout.
// Missing trailing components are allowed only while preparing a new spec.
function localPath(input, { missing = false, worktree = process.cwd() } = {}) {
  if (typeof input !== 'string' || !input || /[\0\r\n]/.test(input)) throw new Error('CSV path is invalid');
  const root = fs.realpathSync(worktree);
  const abs = path.resolve(root, input);
  const rel = path.relative(root, abs);
  if (!rel || rel === '..' || rel.startsWith(`..${path.sep}`) || path.isAbsolute(rel)) throw new Error(`CSV path is outside checkout: ${input}`);
  let cursor = root;
  const parts = rel.split(path.sep);
  for (let i = 0; i < parts.length; i++) {
    cursor = path.join(cursor, parts[i]);
    let stat;
    try { stat = fs.lstatSync(cursor); }
    catch (error) { if (missing && error.code === 'ENOENT') break; throw error; }
    if (stat.isSymbolicLink()) throw new Error(`CSV path may not contain a symlink: ${input}`);
    if (i < parts.length - 1 && !stat.isDirectory()) throw new Error(`CSV parent is not a directory: ${input}`);
    if (i === parts.length - 1 && !stat.isFile()) throw new Error(`CSV target is not a regular file: ${input}`);
  }
  return { abs, rel: posix(rel) };
}

function frontmatter(raw, label) {
  const fm = parseFrontmatter(raw);
  if (!fm) throw new Error(`${label}: missing frontmatter`);
  const block = raw.replace(/\r\n/g, '\n').split('\n---')[0];
  for (const key of ['id', 'type', 'status', 'number', 'frozen_sha256']) {
    if ((block.match(new RegExp(`^${key}:`, 'gm')) || []).length > 1) throw new Error(`${label}: duplicate ${key}`);
  }
  return fm;
}

export function intakeBinding(intakePath, kind = 'csv', worktree = process.cwd()) {
  if (!Object.hasOwn(PROFILES, kind)) throw new Error('Unsupported intake decision profile');
  const file = localPath(intakePath, { worktree });
  const fm = frontmatter(fs.readFileSync(file.abs, 'utf8'), file.rel);
  if (typeof fm.id !== 'string' || !SLUG.test(fm.id)) throw new Error('CSV intake must have a stable slug id');
  const name = path.basename(file.rel).match(/^([A-Z]+)-(?:DRAFT|\d+)-(.+)\.md$/);
  const family = name && INTAKES.get(name[1]);
  if (!family || file.rel !== `docs/${family[0]}/${name[0]}` || name[2] !== fm.id || fm.type !== family[1]) throw new Error('CSV intake frontmatter and canonical path disagree');
  if (!['draft', 'proposed', 'accepted'].includes(fm.status)) throw new Error('CSV intake is not open for Planning');
  const spec = `docs/specs/SPEC-DRAFT-spec-${fm.id}.md`;
  localPath(spec, { missing: true, worktree });
  return { ref: fm.id, intake: file.rel, spec, ...(kind === 'form' ? { kind } : {}) };
}

function checkBinding(binding) {
  const current = intakeBinding(binding?.intake, binding?.kind);
  if (current.ref !== binding.ref || current.spec !== binding.spec) throw new Error('CSV intake/spec binding changed');
  return current;
}

// Discovery reads project policy prose only: unfrozen specs, fixture examples,
// generated workflow reports, exports, and this intake cannot define policy.
const SHARED_POLICY_DOCUMENTS = ['AGENTS.md', 'README.md', 'REQUIREMENTS.md', 'docs/CONSTITUTION.md'];

function policyDocument(rel) {
  return SHARED_POLICY_DOCUMENTS.includes(rel)
    || /^docs\/specs\/SPEC-(?:\d+|DRAFT)-[^/]+\.md$/.test(rel)
    || /^docs\/(?:requirements|canonical|product|decisions)\/(?!.*(?:^|\/)(?:_archive|archive|examples?|fixtures?|tests?)(?:\/|\.)).*\.md$/i.test(rel);
}
function source(rel, binding, { reviewed = false } = {}) {
  const file = localPath(rel);
  const eligible = reviewed
    ? !/(?:^|\/)(?:\.[^/]+|node_modules|vendor)(?:\/|$)/.test(file.rel)
      && !file.rel.startsWith('docs/ai/')
    : policyDocument(file.rel);
  if (file.rel === binding.spec || (!reviewed && file.rel === binding.intake) || !eligible) throw new Error(`CSV evidence is not an eligible project source: ${rel}`);
  const raw = fs.readFileSync(file.abs, 'utf8');
  if (raw.includes('\0')) throw new Error(`CSV evidence must be a text file: ${rel}`);
  const fm = parseFrontmatter(raw);
  if (fm && ['superseded', 'deferred', 'rejected', 'legacy', 'archived'].includes(fm.status)) {
    if (reviewed) throw new Error(`CSV evidence is stale: ${rel}`);
    return null; // Historic documents are outside automatic policy discovery.
  }
  if (!reviewed && file.rel.startsWith('docs/specs/') &&
      !(fm?.type === 'spec' && ['implementing', 'done', 'accepted'].includes(fm.status) &&
        /^SPEC-FROZEN:\s*true\s*$/im.test(raw))) return null;
  // Leave newline offsets intact so every citation still points to the exact
  // line in the original document. Disabled Markdown cannot choose a policy.
  const prose = file.rel.endsWith('.md')
    ? raw.replace(/<!--[\s\S]*?(?:-->|$)/g, comment => comment.replace(/[^\r\n]/g, ' '))
    : raw;
  return { rel: file.rel, raw: prose, lines: prose.split(/\r?\n/) };
}

// Autonomous discovery cannot know that two CSV importers share a policy.
// A generic CSV-import policy applies broadly; a named importer/section must
// share its topic with the bound intake. Explicit reviewed citations bypass
// this language heuristic because the canonical agent already read the scope.
const GENERIC = new Set(('doc docs spec prd draft knowledge overview validation rule processing a an the to of for from with and or if when any all every no zero valid invalid bad malformed rejected error row batch entire whole complete full csv import importer importing handling handle policy requirement requirements readme canonical product decision project feature add support implement new existing change resolve during intake shall must should be is are as on in at by it this that').split(' '));
function topics(text) {
  return new Set((text.toLowerCase().match(/[a-z][a-z0-9]*/g) || [])
    .map(word => word.endsWith('s') ? word.slice(0, -1) : word)
    .filter(word => !GENERIC.has(word) && !/^\d+$/.test(word)));
}
function policyApplicability(binding) {
  const intakeRaw = fs.readFileSync(localPath(binding.intake).abs, 'utf8');
  const title = intakeRaw.match(/^#\s+(.+)$/m)?.[1] || binding.ref;
  const target = topics(title);
  function matches(scope) {
    const subject = topics(scope);
    return [...subject].every(word => target.has(word));
  }
  return (rel, headings, line) => {
    // A generic subheading must not erase a named parent importer. A shared
    // project README may also name different importers in individual rules.
    const prefix = line.match(/^\s*(?:[-*]\s+)?([^.!?:]+?)\s+CSV\s+import(?:s|er)?\b/i)?.[1];
    const qualifier = line.match(/\bCSV\s+imports?\s+(?:for|of)\s+(.+?)\s+(?:must|shall|should|is|are|reject|skip|accept|import)\b/i)?.[1];
    return (SHARED_POLICY_DOCUMENTS.includes(rel) || intakeRaw.includes(rel) || matches(rel.replace(/\.md$/, '')))
      && headings.every(matches) && matches(prefix || '') && matches(qualifier || '');
  };
}

// Intentionally conservative recognition. An unrecognized sentence remains a
// missing rule for the canonical agent to inspect; it never creates a default.
function explicitRule(line, context = '') {
  const text = line.toLowerCase();
  const scope = `${context} ${text}`.replace(/[-_/]/g, ' ');
  if (!/\bcsv\b/.test(scope) || !/\bimport(?:s|er|ing)?\b/.test(scope)) return null;
  if (/\bexport(?:s|er|ing)?\b/.test(context) && !/\bimport(?:s|er|ing)?\b/.test(context)) return null;
  if (/\b(?:example|suppose|perhaps|could|might|should we|whether|option|alternative)\b|\?|^\s*>/.test(text)) return null;
  if (/\b(?:not|never)\s+(?:reject|abort|import|commit|persist|insert|skip)|\b(?:do|does|must|shall|should)\s+not\b/.test(text)) return null;
  const invalid = /\b(?:invalid|malformed|rejected|erroneous|bad)\s+(?:csv\s+)?rows?\b|\brows?\s+(?:(?:is|are)\s+)?(?:invalid|malformed|bad)\b|\brow\s+errors?\b|\bvalidation\s+(?:errors?|fails?|failure)\b/.test(text);
  const named = [...text.matchAll(/(?:row[- ]error\s+policy|import\s+(?:policy|mode))\s*[:=]\s*[`"']?(atomic|partial)\b/g)];
  const atomic = named.some(match => match[1] === 'atomic')
    || /\bcsv\s+imports?\s+(?:(?:must|shall)\s+be|(?:is|are))\s+atomic\b/.test(text)
    || (invalid && /(?:reject|abort|roll\s*back|rollback|cancel|fail)(?:s|ed)?\s+(?:the\s+)?(?:entire|whole|complete|full)\s+(?:import\s+)?batch|(?:import|commit|persist|insert)(?:s)?\s+(?:zero|no|0)\s+rows|all[- ]or[- ]nothing/.test(text));
  const partial = named.some(match => match[1] === 'partial')
    || (invalid && /(?:import|commit|persist|insert|process)(?:s)?\s+(?:all|every|the)?\s*(?:remaining\s+)?valid\s+rows?|(?:skip|reject)(?:s)?\s+(?:only\s+)?(?:the\s+)?invalid\s+rows?/.test(text));
  if (atomic && partial) return 'conflict';
  if (atomic) return 'atomic';
  if (partial) return 'partial';
  return null;
}

// A named form heading or sentence has to refer to the current form. Match
// before and after the keyword ("contact form" / "form for contact").
function formSubjects(text) {
  const normalized = text.toLowerCase().replace(/[-_/]/g, ' ');
  const generic = /^(?:applicable|web|same|repeat|repeated|duplicate|html|submitted|submission|resubmission|after|before)$/;
  const phrases = [...normalized.matchAll(/([^.!?,:;]+?)\bforms?\b/gu),
    ...normalized.matchAll(/\bform +for +([\p{L}\d]+)\b/gu)];
  return phrases.flatMap(match => [...topics(match[1])]).filter(word => !generic.test(word));
}

function formApplicability(binding) {
  const intakeRaw = fs.readFileSync(localPath(binding.intake).abs, 'utf8');
  const title = intakeRaw.match(/^#\s+(.+)$/m)?.[1] || '';
  const topic = new Set([...topics(title), ...topics(binding.ref)]);
  return (rel, headings, line) => [path.basename(rel, '.md'), ...headings, line]
    .every(scope => formSubjects(scope).every(name => topic.has(name)));
}

function explicitFormRule(line, context = '') {
  const text = line.toLowerCase();
  if (!/\bform\b/.test(`${context.toLowerCase()} ${text}`.replace(/[-_/]/g, ' '))) return null;
  if (/\b(?:example|suppose|perhaps|could|might|should we|whether|option|alternative)\b|\?|^\s*>/.test(text)) return null;
  if (/\b(?:not|never)\s+(?:reuse|return|report|reject)|\b(?:do|does|must|shall|should)\s+not\b/.test(text)) return null;
  const named = [...text.matchAll(/\b(?:form\s+)?(?:resubmission|duplicate[- ]submission)\s+policy\s*[:=]\s*[`"']?(reuse|reject)\b/g)];
  const sameSubmission = /\b(?:same|identical)\s+(?:submission|idempotency)\s+key\b/.test(text)
    && /\b(?:same|identical|unchanged)\s+(?:data|payload|content)\b/.test(text);
  const reuse = named.some(match => match[1] === 'reuse') || (sameSubmission && /\b(?:reuse|return|replay)s?\s+(?:the\s+)?(?:original|previous|prior|stored|same)\s+(?:result|response|confirmation)\b/.test(text));
  const reject = named.some(match => match[1] === 'reject') || (sameSubmission && /\b(?:report|respond|return|reject)s?\b.*\b(?:already[- ]processed|already[- ]submitted)\b/.test(text));
  if (reuse && reject) return 'conflict';
  return reuse ? 'reuse' : reject ? 'reject' : null;
}

function discover(binding) {
  const form = binding.kind === 'form';
  const profile = PROFILES[binding.kind ?? 'csv'];
  const applicable = form ? formApplicability(binding) : policyApplicability(binding);
  const recognize = form ? explicitFormRule : explicitRule;
  const found = [];
  function visit(dir) {
    if (!fs.existsSync(dir)) return;
    localPath(`${dir}/.csv-unused`, { missing: true });
    for (const entry of fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
      const rel = posix(path.join(dir, entry.name));
      if (entry.isSymbolicLink()) continue;
      if (entry.isDirectory()) { if (!/^(?:_archive|archive|examples?|fixtures?|tests?)$/i.test(entry.name)) visit(rel); }
      else if (entry.isFile() && policyDocument(rel) && rel !== binding.intake) found.push(rel);
    }
  }
  for (const dir of ['docs/requirements', 'docs/specs', 'docs/canonical', 'docs/product', 'docs/decisions']) visit(dir);
  for (const rel of SHARED_POLICY_DOCUMENTS) {
    if (fs.lstatSync(rel, { throwIfNoEntry: false })?.isFile()) found.push(rel);
  }
  const rules = [];
  const nonCurrentSection = /^(?:examples?|fixtures?|alternatives?|proposals?|(?:historical|previous|former|legacy|deprecated|obsolete|superseded|retired)(?: (?:behavior|rules?|policy|notes))?)(?:\s*[:–—].*)?$/i;
  const nonCurrentLine = /^\s*(?:[-*]\s+)?(?:historically|previously|formerly)\b/i;
  for (const rel of found) {
    if (rel === binding.spec) continue;
    const doc = source(rel, binding);
    if (!doc || !(form ? /\bform\b/i : /\bcsv\b/i).test(`${rel} ${doc.raw}`)) continue;
    let headings = []; let fence = null;
    for (let i = 0; i < doc.lines.length; i++) {
      const line = doc.lines[i];
      const mark = line.match(/^\s*(`{3,}|~{3,})/);
      if (mark) { if (!fence) fence = mark[1][0]; else if (fence === mark[1][0]) fence = null; continue; }
      if (fence) continue;
      const heading = line.match(/^ {0,3}(#{1,6})(?:[ \t]+(.*)|$)/);
      if (heading) {
        const level = heading[1].length;
        const title = (heading[2] ?? '').replace(/(?:^|[ \t]+)#+[ \t]*$/, '').trim();
        headings = headings.slice(0, level - 1);
        headings[level - 1] = title;
        continue;
      }
      if (!form && (/\bexport(?:s|er|ing)?\b/i.test(line) || headings.some(h => /\bexport(?:s|er|ing)?\b/i.test(h) && !/\bimport(?:s|er|ing)?\b/i.test(h)))) continue;
      if (headings.some(h => nonCurrentSection.test(h.trim())) || nonCurrentLine.test(line)) continue;
      if (!applicable(rel, headings, line)) continue;
      const choice = recognize(line, `${rel} ${headings.join(' ')}`);
      if (choice) {
        for (const resolved of choice === 'conflict' ? profile.choices : [choice]) rules.push({ choice: resolved, citation: `${rel}:${i + 1}`, policy: true });
      }
    }
  }
  return rules;
}

export function projectRule(binding, evidenceStrings = []) {
  checkBinding(binding);
  const profile = PROFILES[binding.kind ?? 'csv'];
  const recognize = binding.kind === 'form' ? explicitFormRule : explicitRule;
  if (!Array.isArray(evidenceStrings)) throw new Error('Intake evidence must be an array');
  const rules = discover(binding);
  for (const evidence of evidenceStrings) {
    const match = typeof evidence === 'string' && evidence.match(/^([^:]+):(.+):([1-9]\d*)$/);
    if (!match || !profile.choices.includes(match[1])) throw new Error(`Intake evidence must be a declared choice:path:line: ${evidence}`);
    const doc = source(match[2], binding, { reviewed: true });
    const line = doc.lines[Number(match[3]) - 1];
    if (!line?.trim()) throw new Error(`CSV evidence line is missing: ${match[2]}:${match[3]}`);
    const heading = doc.lines.slice(0, Number(match[3])).filter(item => /^#{1,6}\s/.test(item)).at(-1) || '';
    const detected = recognize(line, `${doc.rel} ${heading}`);
    // These are deliberate source attestations from the canonical agent after
    // reading actual project scope, including languages this heuristic cannot
    // interpret. Validate the location; do not second-guess its semantic read.
    rules.push({ choice: match[1], citation: `${doc.rel}:${match[3]}`, policy: true });
    for (const resolved of detected === 'conflict' ? profile.choices : detected ? [detected] : []) {
      if (resolved !== match[1]) rules.push({ choice: resolved, citation: `${doc.rel}:${match[3]}`, policy: policyDocument(doc.rel) });
    }
  }
  const choices = new Set(rules.map(rule => rule.choice));
  const conflict = choices.size > 1;
  return {
    choice: !conflict && rules.some(rule => rule.policy) ? rules[0].choice : null,
    citations: [...new Set(rules.map(rule => rule.citation))].sort(),
    conflict,
  };
}

function managedPayload(binding, rule) {
  const { heading } = PROFILES[binding.kind ?? 'csv'];
  let behavior;
  if (binding.kind === 'form') {
    const response = rule.choice === 'reuse' ? 'return the original result' : 'report that the submission was already processed';
    behavior = `A repeated submission with the same submission key and identical payload SHALL ${response} and SHALL create no additional record.\nA changed payload with the same submission key SHALL report a conflict. A different submission key SHALL identify a separate submission.`;
  } else {
    const invalid = rule.choice === 'atomic'
      ? 'A CSV batch containing any invalid row SHALL import zero rows and SHALL report each row error.'
      : 'A CSV batch containing invalid rows SHALL import every valid row exactly once and SHALL report each rejected row.';
    behavior = `${invalid}\nAn all-valid CSV batch SHALL import every row exactly once.`;
  }
  return `## ${heading}\n\n${heading}: ${rule.choice}\n\n${behavior}\n\nPolicy origin: ${rule.via}\nIntake: ${binding.intake}\nEvidence:\n${rule.citations.map(citation => `- ${citation}`).join('\n')}\n`;
}

function seed(binding) {
  const { title } = PROFILES[binding.kind ?? 'csv'];
  return `---\nid: spec-${binding.ref}\ntype: spec\nnumber: null\nstatus: draft\nceremony_level: 2\nlinks:\n  requirement: ${binding.intake}\n  pr: []\n  commits: []\n---\n\n# ${title}\n\nSPEC-FROZEN: false\n\n## Links\n\n- Requirement: ${binding.intake}\n- Technology contract: docs/TECHNOLOGY.md\n\n## Planning handoff\n\nThis draft records the resolved intake policy. Planning must inspect the linked intake, define the implementation scope, acceptance criteria, test plan, implementation strategy, and isolation decision before freezing.\n\n## Implementation strategy\n\n- Strategy: undecided\n- Rationale: ordinary Planning determines the implementation approach.\n\n`;
}

function syncDirectory(directory) {
  let fd;
  try { fd = fs.openSync(directory, 'r'); fs.fsyncSync(fd); }
  catch (error) { if (!['EINVAL', 'ENOTSUP', 'EISDIR', 'EPERM', 'EACCES'].includes(error.code)) throw error; }
  finally { if (fd !== undefined) fs.closeSync(fd); }
}

function discardStage(stage, target) {
  const stat = fs.lstatSync(stage, { throwIfNoEntry: false });
  if (!stat) return;
  if (!stat.isFile()) throw new Error('Intake draft stage must be a regular file');
  if (stat.nlink !== 1) {
    // A worker can die right after publishing a new draft by hard link.
    const installed = fs.lstatSync(target, { throwIfNoEntry: false });
    if (stat.nlink !== 2 || !installed?.isFile() || installed.dev !== stat.dev || installed.ino !== stat.ino)
      throw new Error('Intake draft stage has an unexpected hard link');
  }
  fs.unlinkSync(stage);
}

export function writeRule(binding, decision) {
  checkBinding(binding);
  const root = process.cwd();
  return withSpecWriteGuard(root, path.resolve(root, binding.spec), () => publishRule(binding, decision));
}

function publishRule(binding, { choice, via, citations = [], alreadyApplied = false }) {
  const kind = binding.kind ?? 'csv';
  const { choices, heading, mark } = PROFILES[kind];
  if (!choices.includes(choice) || !['project', 'chat', 'panel'].includes(via)) throw new Error('Intake policy choice/origin is invalid');
  if (!Array.isArray(citations) || !citations.length || citations.some(item => typeof item !== 'string' || !item.trim() || /[\r\n<>]/.test(item))) throw new Error('CSV policy requires single-line source citations or a durable decision identity');
  citations = [...new Set(citations)].sort();
  if (via !== 'project' && !citations.some(citation => new RegExp(`^decision:${kind}-[a-f0-9]{64}$`).test(citation))) throw new Error('Intake operator policy requires its durable decision identity');
  const file = localPath(binding.spec, { missing: true });
  const directory = path.dirname(file.abs);
  // The caller holds the durable broker transaction. Use one reserved stage
  // per draft in the private ledger directory so retry reclaims a killed
  // worker's stage without leaving another copy in the specification tree.
  const stageDirectory = binding.db ? path.dirname(binding.db) : directory;
  const stage = path.join(stageDirectory, `.spec-${kind}-${binding.ref}.stage`);
  discardStage(stage, file.abs);
  const existed = fs.existsSync(file.abs);
  const before = existed ? fs.readFileSync(file.abs) : null;
  const raw = before?.toString('utf8') ?? seed(binding);
  if (before && !before.equals(Buffer.from(raw))) throw new Error('Intake spec must be valid UTF-8');
  const fm = frontmatter(raw, file.rel);
  if (fm.id !== `spec-${binding.ref}` || fm.type !== 'spec' || fm.number != null || (fm.links?.requirement && fm.links.requirement !== binding.intake)) throw new Error('CSV spec identity does not match intake');
  const payload = managedPayload(binding, { choice, via, citations });
  const block = `<!-- ${mark} v1 ref=${binding.ref} sha256=${digest(payload)} -->\n${payload}<!-- /${mark} -->`;
  const markerText = raw.replace(/\r\n/g, '\n');
  const starts = [...markerText.matchAll(new RegExp(`<!-- ${mark}\\b`, 'g'))];
  const ends = [...markerText.matchAll(new RegExp(`<!-- /${mark} -->`, 'g'))];
  // Planning may freeze an already durable write after the intake worker died
  // and before SQLite acknowledged it. Reconcile this exact block read-only.
  if (starts.length === 1 && ends.length === 1 && markerText.includes(block)) {
    if (!alreadyApplied) syncDirectory(directory);
    return { written: false, spec: binding.spec };
  }
  if (fm.status !== 'draft' || fm.frozen_sha256 || /^\s*SPEC-FROZEN:\s*true\b/im.test(raw)) throw new Error('CSV spec is frozen or is no longer a draft');
  if (starts.length || ends.length) {
    const existing = markerText.match(new RegExp(`<!-- ${mark} v1 ref=([a-z0-9-]+) sha256=([a-f0-9]{64}) -->\\n([\\s\\S]*?)<!-- /${mark} -->`));
    if (starts.length !== 1 || ends.length !== 1 || !existing || existing[1] !== binding.ref || digest(existing[3]) !== existing[2]) throw new Error('CSV managed rule was manually edited or duplicated');
    throw new Error('CSV intake already has a different rule; refusing replacement');
  }
  if (alreadyApplied || new RegExp(`^${heading}:`, 'im').test(raw) || raw.includes(mark)) throw new Error('Intake rule marker was removed or manually edited');
  if (via === 'project') {
    const checked = projectRule(binding, citations.map(citation => `${choice}:${citation}`));
    if (checked.choice !== choice || checked.conflict) throw new Error('CSV project policy is missing or conflicting');
  }
  // Preserve all existing bytes; only append the bounded managed span.
  const next = `${raw}${raw.endsWith('\n') ? '' : '\n'}\n${block}\n`;
  fs.mkdirSync(directory, { recursive: true });
  localPath(binding.spec, { missing: true });
  const fd = fs.openSync(stage, 'wx', 0o600);
  try {
    try {
      fs.writeFileSync(fd, next);
      if (existed) fs.fchmodSync(fd, fs.statSync(file.abs).mode & 0o777);
      fs.fsyncSync(fd);
    } finally { fs.closeSync(fd); }
    localPath(binding.spec, { missing: true });
    if (existed) {
      if (!fs.readFileSync(file.abs).equals(before)) throw new Error('Intake draft changed during rule write');
      fs.renameSync(stage, file.abs);
    } else {
      // Unlike rename, link fails if another writer creates the destination
      // between the initial read and publication.
      try { fs.linkSync(stage, file.abs); }
      catch (error) {
        if (error.code !== 'EEXIST') throw error;
        throw new Error('Intake draft appeared during rule write');
      }
    }
    syncDirectory(directory);
  } finally { if (fs.existsSync(stage)) fs.unlinkSync(stage); }
  return { written: true, spec: binding.spec };
}

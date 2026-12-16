#!/usr/bin/env node
// product-doc-check.mjs — the pre-PR product-doc check
// (spec-product-doc-on-every-path D5). Calls the same scopeFiles() and
// evaluateDecision() close-work-item.mjs calls, so the check and the close
// give the same verdict for the same tree.
//
// usage: node .aai/scripts/product-doc-check.mjs --ref <slug> [--spec <slug>] [--commit <sha>]... [--json]
//        node .aai/scripts/product-doc-check.mjs --source-hash <path>
//
// --source-hash prints `<hex>  <path>`: the SHA-256 of the doc's body after its
// frontmatter, the value a translation records as source_sha256
// (spec-product-doc-translations D2). Read-only; it never writes a sibling.
//
// --commit <sha> (repeatable) names a delivery commit whose own file list is
// part of the scope; the staged index, the STATE code_review.scope and both
// docs' links.commits are read too (scopeFiles, Amendment 2).
//
// Output: one line per finding (REFUSE|WARN|FLAG|NOTE <text>) and, on pass,
// a last line `PASS <ref> <product doc path, skip reason, or state>`.
// Exit 0 pass, 3 refuse, 2 usage (including an unresolvable or ambiguous id).

import fs from 'node:fs';
import path from 'node:path';
import { scanAuditDocs, loadConfig } from './lib/docs-audit-core.mjs';
import { parseFrontmatter, slugFamilyForPath } from './lib/docs-model.mjs';
import { scopeFiles, evaluateDecision, userVisiblePathsFromConfig } from './lib/product-doc-decision.mjs';
import { bodyHash } from './lib/product-translations.mjs';
import { exit, runMain } from './lib/cli-pipe-guard.mjs';

const ROOT = process.cwd();

function usage(msg) {
  if (msg) process.stderr.write(`product-doc-check: ${msg}\n`);
  process.stderr.write('usage: node .aai/scripts/product-doc-check.mjs --ref <slug> [--spec <slug>] [--commit <sha>]... [--json]\n');
  process.stderr.write('       node .aai/scripts/product-doc-check.mjs --source-hash <path>\n');
  exit(2);
}

function parseArgs(argv) {
  const args = { ref: null, spec: null, commits: [], json: false, sourceHash: null };
  for (let i = 0; i < argv.length; i += 1) {
    const tok = argv[i];
    if (tok === '--json') args.json = true;
    else if (tok === '--source-hash') {
      const v = argv[i + 1];
      if (v === undefined || v === '' || v.startsWith('--')) usage('--source-hash needs a path');
      args.sourceHash = v;
      i += 1;
    } else if (tok === '--ref' || tok === '--spec' || tok === '--commit') {
      const v = argv[i + 1];
      if (v === undefined || v === '' || v.startsWith('--')) usage(`${tok} needs a value`);
      if (tok === '--commit') args.commits.push(v); else args[tok.slice(2)] = v;
      i += 1;
    } else usage(`unknown argument ${tok}`);
  }
  if (args.sourceHash !== null) {
    if (args.ref || args.spec || args.commits.length || args.json) usage('--source-hash takes no other option');
    return args;
  }
  if (!args.ref) usage('--ref is required');
  return args;
}

function resolveById(slug, files) {
  const matches = [];
  for (const f of files) {
    let content;
    try { content = fs.readFileSync(path.join(ROOT, f.rel), 'utf8'); } catch { continue; }
    const fm = parseFrontmatter(content);
    if (fm && String(fm.id ?? '') === slug) matches.push({ rel: f.rel, fm });
  }
  if (matches.length === 1) return matches[0];
  if (matches.length === 0) usage(`no doc has frontmatter id "${slug}"`);
  return usage(`id "${slug}" is ambiguous, candidates: ${matches.map((m) => m.rel).join(', ')}`);
}

function printSourceHash(rel) {
  let text;
  try { text = fs.readFileSync(path.resolve(ROOT, rel), 'utf8'); } catch (err) { return usage(`cannot read ${rel} (${err.code || err.message})`); }
  console.log(`${bodyHash(text)}  ${rel}`);
  return exit(0);
}

function main() {
  const args = parseArgs(process.argv.slice(2));
  if (args.sourceHash !== null) return printSourceHash(args.sourceHash);
  const config = loadConfig(ROOT);
  const files = scanAuditDocs(ROOT, { scanExclude: config?.scan_exclude ?? [] })
    .filter((f) => slugFamilyForPath(f.rel)?.type !== 'product');
  const primary = resolveById(args.ref, files);
  const spec = args.spec ? resolveById(args.spec, files) : null;
  const { globs, note } = userVisiblePathsFromConfig(ROOT);
  const verdict = evaluateDecision({
    ref: args.ref,
    primaryFm: primary.fm,
    specFm: spec ? spec.fm : null,
    diff: scopeFiles({ root: ROOT, ref: args.ref, commits: args.commits, primaryFm: primary.fm, specFm: spec ? spec.fm : null }),
    userVisiblePaths: globs,
    root: ROOT,
  });
  if (note) verdict.findings.push({ level: 'NOTE', text: note });
  if (args.json) {
    console.log(JSON.stringify(verdict, null, 2));
  } else {
    for (const f of verdict.findings) console.log(`${f.level} ${f.text}`);
    if (verdict.verdict === 'pass') {
      console.log(`PASS ${args.ref} ${verdict.productDocPath ?? verdict.skipReason ?? verdict.state}`);
    }
  }
  exit(verdict.verdict === 'refuse' ? 3 : 0);
}

runMain(() => main(), {
  onError(err) {
    process.stderr.write(`product-doc-check: internal error (${err.message})\n`);
    process.exitCode = 2;
  },
});

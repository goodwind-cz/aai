# Code review, round 3: inherited-workspace-files

```yaml
review:
  scope: origin/main...HEAD (whole branch, head 1bdec608, pull request 794)
  spec: docs/specs/SPEC-0411-spec-inherited-workspace-files.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:143-157; .aai/scripts/orchestration-dispatch.mjs:1042-1054, 2065-2066; TEST-8951 (rerun green)" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:117-141; .aai/scripts/orchestration-dispatch.mjs:1029-1039; TEST-8961, 8962, 8963, 8969, 8970 (rerun green). Residual: R3-1, R2-1 (evidence under a name or folder the dispatcher does not read)" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:290-302; TEST-8951" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:226-302; TEST-8952 to 8958, 8967, 8971, 8972 (rerun green). The row says 'is an input of AAI or its pages' and D4 reads that as generator inputs; R3-2 shows a second kind of input (what Git stores at commit time)" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:156-216, 263-271; TEST-8959, 8960, 8973, 8974, 8975 (rerun green)" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:41-60; TEST-8964" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:94; .aai/scripts/nothing-left-behind.mjs:441-464; TEST-8965, 8966" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/SKILL_PR.prompt.md:350-351; docs/product/ride-completion.md; CHANGELOG.md; RFC-0016 row D; TEST-8968" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to the Will do item (record, gate, tests, documentation) or to a companion the plan names: PROFILES.yaml, suite-map.yaml, prompt-diet ledger and checkpoints, roadmap row, generated pages, evidence. tests/skills/test-aai-suite-reuse.sh (poisoned count of two digits or more) is a test fix that the added fixtures needed; it is not named in the plan, it maps to 'tests'. Behaviour changes line: 'would leak into the generated documentation pages' is met for generator inputs only, see R3-2" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 117,
          issue: "specOf and the intake alias lookup list only the top level of docs/specs, docs/issues, docs/requirements, docs/rfc and docs/releases; the rest of the repository accepts documents in subfolders (eligibleIntake in lib/index-placement.mjs, walkTracked, scanAuditDocs)",
          failure_scenario: "the spec of the ride lies in docs/specs/team/, no role run, commit, tick or STATE path exists yet (a ride begun before the upgrade, or STATE was reset) and the ride has an uncommitted file of its own: the next confirmed tick makes a record, and the gate lists the ride's file as inherited, so the push leaves it out. Same family as R2-1; repro R3-1a and R3-1b" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 226,
          issue: "isPageInput covers what the generators read, not what Git does to a generated page when it is staged or committed. A listed .gitattributes (clean filter such as LFS or git-crypt, working-tree-encoding) or an untracked hook directory named by core.hooksPath changes the bytes of a committed generated page",
          failure_scenario: "an uncommitted .gitattributes with a filter line for html or json (git lfs track writes exactly that) is listed as inherited; the ride stages docs/ai/overview-data.json and Git stores the filtered text, not the generated page; the gate said nothing. Before this change that file blocked. Repro R3-2 and R3-2b. A filter without its driver, or a hook that does not edit staged files, does nothing; an unusable encoding fails loudly at git add" }
    notes:
      - "R3-3 INFO: TEST-8967 traces readFileSync and openSync of string paths in one clone of this repository; stat, exists, readdir and the spawned git commands are not traced. A wider trace of the same five generators shows only directory listings of docs/* (names filtered to .md) and the source roots outside the rule, so the property holds; the test name is accurate for what it traces (files opened)."
  cannot_verify:
    - { claim: "the property for downstream projects, which have other data, a project-config.yaml with translations, a different set of skill folders", closes_with: "the same wide trace (read, stat, exists, readdir, git) in a synced downstream project" }
    - { claim: "native Windows: names such as a.md. or a.md::stream, junctions, the executable bit", closes_with: "the Windows CI legs of aai-golden-flow on this pull request" }
    - { claim: "a Git LFS install: R3-2 was shown with a clean filter driver, not with the LFS client", closes_with: "run R3-2 with git lfs track '*.json' in a machine that has the client" }
    - { claim: "AC-008 of the requirement, one full sweep before the close", closes_with: "the sweep" }
  overall: pass
```

security_relevant: false

Reviewer model: claude-sonnet-5-5. The dispatch named no expected findings, severities or excluded areas.
The code and the generators were read and traced before the earlier reports; the earlier reports were read midway and used only to avoid repeating their cases.

## Answer to the question

Can a file that the gate only lists (files_inherited) affect a committed generated page, or belong to the ride?

1. Through the generators: no way found. The five generators and every library they import were read, then traced
   (reads, stats, existence checks, directory listings, spawned Git commands) in a clone of this repository, and
   then run again in a ride with a start record and foreign files of every class that stays listed (below).
   Every file they look at is an input by the rule, a tracked source file, or a directory whose listing is filtered
   to names ending .md (docs/*) or to Git's tracked list (the source roots). A listed foreign file changed no page.
2. Through what Git does when the ride stages or commits a page: yes, R3-2 (a listed .gitattributes, an untracked
   hook directory). Not a generator input, so the rule in D4 does not see it.
3. Belongs to the ride: a file that was dirty at the start and unchanged, outside scope and branch diff, cannot
   be told from ride work when the record was made late. Two ways to a late record were found (R3-1), plus the two
   of round 2 that are still present (R2-1a, R2-1b). A record can also be edited by hand (T12 below, INFO).

## Findings

### R3-1 NON-BLOCKING (P3): evidence of a started ride is missed when the spec or intake is in a subfolder

- Where: `specOf` and the `intakes` list read `fs.readdirSync(docs/<dir>)` of one level.
- Documents in subfolders are accepted elsewhere (`eligibleIntake` allows `(?:[^/]+/)*`, `walkTracked` and
  `scanAuditDocs` recurse, a comment in generate-overview names docs/issues/team/foo.md).
- a) The spec docs/specs/team/SPEC-0007-spec-demo-ride.md names the ride; no other trace. Tick: record made.
  The ride's own uncommitted `mine.txt` is listed as inherited and exit 0.
- b) The intake is docs/issues/team/CHANGE-0005-demo-ride.md and the spec names it by number only: the alias is not
  built, record made.
- Reproduction: `docs/ai/reviews/review-inherited-workspace-files-r3-<stamp>.repro.txt`, cases R3-1a and R3-1b (exit 1).
- Recommended disposition: remediate in tree together with R2-1 (one listing helper that recurses, used for specs and
  intakes), or fold into the follow-up that exists: `fu-ride-start-evidence-other-name` (P3). Name the subfolder case in it.

### R3-2 NON-BLOCKING (P2): a listed Git configuration file can change what is committed of a generated page

- Where: `isPageInput` (ride-start.mjs:226) and `whyBlocks` (:290-302) decide only by what the generators read.
- `.gitattributes` with a filter (LFS, git-crypt, any clean filter), `working-tree-encoding`, and a hook directory that
  `core.hooksPath` names (husky style) act on every page the ride stages. They were dirty at the start and unchanged,
  so they are listed and the gate exits 0.
- Shown: with `docs/INDEX.md filter=demo` untracked at the start and a clean filter in the repository config, the gate
  lists `?? .gitattributes` and `git add` stores `AUTO-GENERATED` where the generator wrote `auto-generated`.
  With an untracked `.githooks/pre-commit` named by core.hooksPath that appends to docs/INDEX.md, the commit of the
  ride stores a page the generator did not write.
- Calibration: needs a filter driver or a hook in the tree. `git lfs track` writes exactly such a dirty .gitattributes.
  Not BLOCKING because the page change is visible in the pull request diff and the precondition is uncommon, but it is
  the one place where the spec's own sentence (a file that "would leak into the generated documentation pages" still
  blocks) is not met in plain reading. Before this change that file blocked.
- Reproduction: same file, cases R3-2 and R3-2b (exit 1).
- Recommended disposition: remediate in tree (small): make a path whose name is `.gitattributes`, `.gitignore`,
  `.gitmodules` (any folder) or that lies under the folder `core.hooksPath` names, blocking, with the reason
  "Git uses it when it stages or commits". A `.gitignore` edit is not a page change but it hides ride files from
  the gate (unchanged pre-change behaviour was to block it).

## Routes tried

Generators and pages (every foreign file below was dirty before the tick, unchanged, then the ride delivered, the gate
ran, and the eight pages were generated and compared with a ride without the foreign file; timestamps and age_days
ignored):

| Route | Gate | Pages |
|---|---|---|
| untracked docs/assets/x.png, docs/data.json, docs/note.txt, docs/product/diagram.png | listed | unchanged (held) |
| README.md edited; package.json; .claude/settings.json; .gitignore edited (adds docs/specs/) | listed | unchanged (held) |
| untracked tests/foreign-new.sh naming a missing document | listed | unchanged: git ls-files does not list it (held) |
| tracked test script, comment added, same document paths; mode flipped and back | listed | unchanged (held) |
| tracked test script, new missing document path added | blocks, "pages use it" | page differs, as the rule says (held) |
| tracked docs file other than .md, edited (SKILL_CATALOG.html) | blocks (page) | held |
| nested repository, unreadable file, staged file, staged rename, intent-to-add | blocks | held (suite) |
| empty folder named like a document (docs/x.md/) | not a dirty path at all | would change the page; Git does not report empty folders; outside this change, as before |
| .gitattributes with working-tree-encoding for a page | listed | git add fails loudly (not silent) |
| .gitattributes with a clean filter for a page; untracked hooks directory | listed | page bytes differ: R3-2 |
| wide trace of the five generators: reads, stat, lstat, exists, readdir, access, spawned git | n/a | outside the rule: directory listings of docs/* filtered to .md, `statSync` of the source roots, `git ls-files`, `git show HEAD:`, `git log`, `git remote`: none depends on a listed file |
| libraries in the import closure with configured paths: docs-audit backlog_globs (a root file such as TODO.md) | n/a | feeds docs/INDEX.audit.md (ignored) and the gate's own audit, not a committed page |
| project identity, usage note, pricing, product translations, follow-ups, validation waiver | n/a | read docs/ai, .aai, docs/product/*.md, or Git config and history only |
| symlinks: committed (mode 120000, also checked out plain), untracked or ignored, in docs, .aai, .claude/skills, the source roots, in place of those folders, unreadable folder | blocks all | held (TEST-8973 to 8975 rerun green) |
| hard link from a foreign file to a page | not detected (D6) | the generator would write through the link; the later gate sees the file as changed if it runs after the generators (INFO) |

Late record (the tick is `orchestration-dispatch.mjs --confirm` from a ride with a start record):

| Route | Result |
|---|---|
| spec of the ride in docs/specs, the intake alias, STATE phase and spec path, role run, tick, commit ahead of base, unresolvable base | no record (held, tests) |
| spec in a subfolder; intake in a subfolder | record made late: R3-1a, R3-1b |
| spec linking an intake of another file name; role run stored under the document number (round 2) | still present: R2-1a, R2-1b; follow-up fu-ride-start-evidence-other-name exists |
| commit on main itself while origin/main is behind | no record, gate blocks (held) |
| tick from a subfolder of the repository | no record (held) |
| second tick after the ride made a file | first record kept, the new file blocks (held) |
| ref reused in the same checkout after the first ride (branch deleted) | old record kept; a new foreign file blocks, an old one stays listed (held, direction safe) |
| record edited by hand to hold the ride's own file | listed as inherited: the record is not protected (INFO: the gate guards against accidents, not against an agent with a shell) |
| intake step files before the first tick (documents, roadmap, EVENTS) | all under docs/, so they block, they are not recorded as inherited (held) |
| ride moved into a worktree after Planning | the worktree has its own Git directory, no record, everything blocks as before (held) |

## Warning dispositions requested

- R3-1: remediate in tree with R2-1, or promote to `fu-ride-start-evidence-other-name` and name the subfolder case.
- R3-2: remediate in tree (blocking names above); else promote to a follow-up ref, P2.
- R3-3: INFO, no disposition.

## Commands

| Command | Exit |
|---|---|
| `env -u AAI_ROLE node --test tests/skills/lib/ride-start.test.mjs` (25 cases) | 0 |
| `node --input-type=module - < docs/ai/reviews/review-inherited-workspace-files-r3-<stamp>.repro.txt` | 1 (four cases present) |
| round 2 repro | 1 (R2-1a, R2-1b present, R2-2 gone) |
| generators, five, in a traced clone and in a ride with foreign files | 0 |

No full sweep was run.

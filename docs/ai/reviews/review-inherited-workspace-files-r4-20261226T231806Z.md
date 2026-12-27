# Code review r4 - inherited workspace files (CHANGE-0317 / SPEC-0411, pull request 794)

Scope: the whole branch, `git diff origin/main...HEAD` (35 files). Spec: `docs/specs/SPEC-0411-spec-inherited-workspace-files.md`; requirement and owner-confirmed scope: `docs/issues/CHANGE-0317-inherited-workspace-files.md`. Own view formed from the code, the spec and scratch-repository probes before earlier reports were opened. Reproductions are in the `.repro.txt` sibling.

```yaml
review:
  scope: "git diff origin/main...HEAD"
  spec: docs/specs/SPEC-0411-spec-inherited-workspace-files.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "lib/ride-start.mjs recordRideStart; orchestration-dispatch.mjs:1042-1065; TEST-8951 (real first tick) green in this run" }
      - { ac: Spec-AC-02, call: compliant, citation: "ride-start.mjs startedBefore/kept; TEST-8961, 8962, 8963, 8969, 8970, 8979 green; probed: a plain (unconfirmed) tick leaves no log and does not stop the later record" }
      - { ac: Spec-AC-03, call: compliant, citation: "ride-start.mjs splitDirty/whyBlocks; TEST-8951 green; probed 30000 listed files, exit 0" }
      - { ac: Spec-AC-04, call: compliant, citation: "whyBlocks:327-338; TEST-8952..8958, 8967, 8971, 8972, 8976, 8977, 8980 green; probe routes in the repro file found no way to list an owned file" }
      - { ac: Spec-AC-05, call: compliant, citation: "splitDirty note chain; TEST-8959, 8960, 8973, 8974, 8975, 8978 green; probed empty core.hooksPath, committed symlink, non-top folder" }
      - { ac: Spec-AC-06, call: compliant, citation: "dirtyEntries uses -z; TEST-8964 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "record under the git dir; TEST-8965, 8966 green; golden-flow reads files_left and is unchanged in meaning" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/SKILL_PR.prompt.md step 5, docs/product/ride-completion.md Limits, CHANGELOG.md:31, RFC-0016 row; TEST-8968 green" }
      - { ac: confirmed-scope, call: compliant, citation: "every path maps to Will do (record, listing, tests, documentation) or a named companion. tests/skills/test-aai-suite-reuse.sh (poisoned count of 100 and more) and .aai/scripts/lib/review-scope.mjs (readInlineScope) are not named in the plan: the first is a test fix the added fixtures needed (maps to 'tests'), the second reads the inline scope the 'belongs to the pull request' rule needs. Behaviour changes line 'would leak into the generated documentation pages' holds for the five named generators, see F4 for one more" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 135, issue: "F1 the base branch for the start check defaults to main when STATE has no worktree.base_ref, and at the first tick it has none", failure_scenario: "a project whose default branch is master or develop: the first Planning tick prints 'HEAD cannot be compared with the base main', writes no record, and no later tick can (a tick is then in LOOP_TICKS), so the feature never applies to that project" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 319, issue: "F2 one git process per dirty tracked source file (git show HEAD:path) in the gate", failure_scenario: "200 modified tracked files under services/ or tests/ add 2.2 s, 1500 add 15 s, to a check that was one git status; linear, no timeout seen" }
      - { rank: NON-BLOCKING, file: tests/skills/lib/ride-start.test.mjs, line: 791, issue: "F3 TEST-8967 states 'every project file the page generators open' but traces only string-path readFileSync and openSync of five generators in one clone", failure_scenario: "a generator that tests presence with existsSync, statSync, lstatSync or readdirSync, reads through a URL or Buffer path, an async or stream API, or runs git over the work tree is invisible to it; a new input of that kind stays unlisted and the test stays green. A widened trace over the same five generators found no such file today, so nothing fails now" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 225, issue: "F4 docs/dashboard-template.html is not a page input, but generate-dashboard.mjs:403 embeds it into the committed docs/ai/dashboard.html", failure_scenario: "a tracked, modified, unchanged template is listed; running the dashboard generator writes its content into the page (reproduced). The page then shows as changed under docs/ai/ and blocks, so it surfaces as a visible diff, not silently; the dashboard is outside the ceremony's regeneration tail" }
    cannot_verify:
      - { claim: "behaviour on Windows (case and trailing-dot name folding on NTFS, no executable bit, CRLF, native Pester legs)", closes_with: "run tests/skills/lib/ride-start.test.mjs on a Windows runner" }
      - { claim: "a real husky, lefthook or pre-commit-framework install; only the folder layout was reproduced", closes_with: "install each tool in a scratch project and run the gate with an edited, unchanged hook file" }
      - { claim: "the 5 generators in a downstream project layout; traced only in this repository (a clone of the branch)", closes_with: "the same trace in a scratch aai-sync installation" }
      - { claim: "a Git older than the one used here for config --type=path and --show-origin -z", closes_with: "run TEST-8977, 8978, 8980 on the oldest supported Git" }
  overall: pass
```

security_relevant: true

## Verdicts

- spec_compliance: pass. All eight rows compliant, `confirmed-scope` compliant. The 30 cases of `tests/skills/lib/ride-start.test.mjs` (TEST-8951 to TEST-8980) ran under `env -u AAI_ROLE node --test`: 30 pass, 0 fail, 77 s.
- code_quality: pass. No BLOCKING finding: none of my probes produced a failing check against a stated requirement. Four NON-BLOCKING findings, below.

## Questions asked of this round

### 1. Can the content or presence of a listed file reach a committed page through AAI's generators?

Held for the five named generators and everything they import, in this repository.

- Wide trace (readFileSync, openSync, existsSync, statSync, lstatSync, readdirSync, accessSync, realpathSync, readlinkSync, and every child process) of the five generators in a clone: every project path touched is under `docs/`, `.aai/`, `.claude/skills/` or a source root (`tests/`, `services/`, `apps/`, `packages/`, `convex/`, `supabase/`); no root-level file, no `.github/`, no `package.json`. The git children read HEAD, the index and `.git/config`, never the work tree.
- Differential test: baseline run of the five generators, then about 40 decoy files the gate lists (README.md, CHANGELOG.md, AGENTS.md, CLAUDE.md, `.claude/settings.json`, `.github/*`, `docs/assets/x.png`, `docs/specs/foo.txt`, `docs/x.json`, `tests/x.txt`, a modified tracked test script, a modified tracked file under `hooks/` and others), then a second run. Every generated page and the ignored `docs/INDEX.audit.md` were identical (timestamps stripped).
- Source-file rule: a listed tracked source file has the same document paths as HEAD, so the index rows are the same; a deleted one without references and a listed untracked one produce the same output as before.
- One more generator exists: F4 (`generate-dashboard.mjs`, outside the list asked about).
- Theoretical, not reproduced: `productCoverage` (lib/product-doc-decision.mjs) tests `fs.existsSync` on a `product_doc_path` taken from a close event; an event naming a path outside `docs/` would let a listed file flip a row of the overview. The writer only produces `docs/product/*.md`.

### 2. Can a file that belongs to the ride be listed instead of blocked?

Not by any route I found other than the one D6 names.

- Listing needs the file in the record, the same fingerprint, and no match in the scope, the inline scope or the branch changes. A file the ride edits changes its fingerprint and blocks, whatever the scope says; the scope test only matters for a file the ride was meant to deliver and left untouched.
- Tried, all blocked as expected: folder scope without a trailing slash, text scope with a folder, ranges, case and Unicode forms, `git mv`, intent-to-add, staged, deleted-then-recreated, a file restored with other content, a nested repository, an unreadable file, a ride on a branch with a leftover scope of another ride.
- Listed, as designed: an edit the ride made before its first tick with no trace (D6). A second run with the same ref in the same checkout keeps the first record (no clean-up); that is safe but gives a wrong reason (F5).
- Listed through a name fold that differs from the file system: scope `STRASSE.txt` against a dirty `straße.txt` on a case-insensitive volume names one file, but the gate lists it (F6). Negligible: the ride must not have changed the file.

### 3. Does the check now block, crash or slow down in an ordinary project?

- Block: never more than before. With no dirty file the code path returns early, and every new block condition is a case the old gate blocked too. Cases that now block with a NOTE where the list would have helped: committed symbolic link, symbolic link in a generator folder (also an ignored one, such as a Python `.venv` under `services/` or `apps/`; reproduced), empty `core.hooksPath`, gate run from a subfolder, no record.
- Crash: none found. Non-git folder (gate prints the old git-status item, tick exits as before), unborn repository, HOME unset with a `~` setting (git status itself fails, as before), 30000 dirty files, a 1 GiB untracked file (0.7 s), names with spaces and line breaks.
- Slow: F2. Everything else measured in seconds: 30000 listed files 2.2 s, 60000 ignored files under `packages/` 0.4 s, `specOf` on 416 specs 95 ms.
- Reach: F1 (non-main base).

## Findings

### F1 NON-BLOCKING - no record in a project whose base branch is not main
`lib/ride-start.mjs:132-141` reads `STATE worktree.base_ref ?? 'main'`. At the first Planning tick `base_ref` is null (the worktree step comes later), so for a project on `master` or `develop` (and with no local `main`) `rev-list main..HEAD` fails, the tick records nothing and prints the reason, and because that tick is then logged no later tick records. Reproduction R1. Recommended disposition: remediate in-tree, resolve the base like `mainRef` in `lib/product-doc-decision.mjs` (origin/HEAD, origin/main, main) when STATE has none, and add a line to Limits; otherwise promote to a follow-up. The NOTE is honest, so this fails closed.

### F2 NON-BLOCKING - one process per dirty tracked source file
`changesSourceRefs` (`lib/ride-start.mjs:317-325`) spawns `git show HEAD:<path>` per file. Reproduction R2: 200 files 2.2 s, 1500 files 15 s. Recommended disposition: remediate in-tree with one `git cat-file --batch` or by first comparing the blob id (`git ls-files -s` against `git hash-object`), then only reading the files that differ.

### F3 NON-BLOCKING - TEST-8967 is narrower than its name
`tests/skills/lib/ride-start.test.mjs:791-820` traces `readFileSync` and `openSync` with string arguments. Under the skill's rule on universal claims this is borderline; I rank it NON-BLOCKING because no failing check backs it (the widened trace, R3, finds nothing new). Recommended disposition: remediate in-tree, either rename to what it proves (string-path reads of five generators) or add the stat family, readdir and the git children to the trace; the checking of directory listings is the part that guards "presence".

### F4 NON-BLOCKING - docs/dashboard-template.html reaches a committed page
`isPageInput` (`ride-start.mjs:225-231`) knows `docs/ai/`, `.aai/`, `.claude/skills/`, `docs/**/*.md` and the eight shared pages. `generate-dashboard.mjs:403-410` embeds `docs/dashboard-template.html` into the tracked `docs/ai/dashboard.html`. Reproduction R4: an edited, unchanged template is listed; the generator copies the edit into the page. Surfaces as a changed page, so low. Recommended disposition: remediate in-tree (add the file; TEST-8967 would then need the dashboard generator in its list, which also closes part of F3).

### F5 INFO - a record is never removed; a reused ref keeps the first record
No clean-up code names the record. Same ref in the same checkout later (branch deleted, ride repeated): the first record is kept, a newly dirty foreign file blocks with 'it was not dirty when the work started', which is not the cause. Fails closed. Disposition: note only, or delete the record in the merge clean-up.

### F6 INFO - name folding differs from the file system
`fold` is NFC plus `toLowerCase` (`ride-start.mjs:176`). On a case-insensitive volume `STRASSE.txt` and `straße.txt` are one file; the gate treats them as two. Needs a scope that names an unchanged file in a different spelling. Disposition: note only.

### F7 INFO - record written after the dispatch line is printed
`orchestration-dispatch.mjs:2063-2065` prints the JSON verdict first and records afterwards in the same process. A caller that acts on the line before the process exits could start before the record exists. The loop waits for exit, so nothing observed; D1 says 'before that role runs'. Disposition: note only.

## D6: new cases and the wording

D6 says the check does not find every way a listed file can influence what is committed, for example through a script, a tool or a Git setting. That is true and clear for tools, but it says 'committed' and the commonest effect is on what the ride was validated against. New cases, ranked by effect (R5):

1. **A listed file the ride's own committed code depends on** (a helper it imports, a config a test reads). The gate prints CLEAN, the ride's tests passed in a tree that contains the file, and a clean checkout of the branch fails (reproduced: `ERR_MODULE_NOT_FOUND`). Before this change the file stopped the push. Effect: a red CI or a pull request that was never validated as it was pushed. Not a script, a tool or a Git setting, so D6 does not name it. Suggested wording: add 'or on what the ride's tests ran against', and have the gate output say 'the validation ran with these files present'.
2. **A hook script outside the hook folder**: with husky 9 the setting is `core.hooksPath=.husky/_` and the dispatcher runs `.husky/pre-commit` one folder up. An edited but unchanged `.husky/pre-commit` is listed; with the husky 8 layout (`core.hooksPath=.husky`) the same file blocks. Same for `lefthook.yml`, `.pre-commit-config.yaml`, `.lintstagedrc`, `package.json` scripts, `.lfsconfig`. The hook runs at the ride's commit and can restage. Effect: moderate, only for projects with such a tool.
3. **A Git setting that names a repository program**: `filter.<name>.clean` pointing at `./script`, `core.fsmonitor`, `commit.template`, `diff.external`, `gpg.program`. Reproduced: a clean filter script that is a listed foreign file changed the stored content of a committed file. The gate blocks the config files and the attribute files, not the programs they name. Effect: low, needs prior setup.

The wording is honest. It is a little too small for case 1; D4's table row 'Git itself does not use it' can be read as covering 2 and 3, and the CHANGELOG bullet repeats it ('used by ... Git itself'), so the general sentence next to it carries the load.

## Warning dispositions (H6)

F1 remediate in-tree; F2 remediate in-tree; F3 remediate in-tree; F4 remediate in-tree; F5 to F7 promote to one follow-up or leave as notes. The D6 cases: wording change in the spec, product document and CHANGELOG (additive).

## Next steps

Pass. The remediation items are small and independent; none changes the owner-confirmed scope. A re-check after F1 and F4 needs only TEST-8951, 8960, 8961 and 8967.

# Review r5: inherited workspace files (CHANGE-0317 / SPEC-0411, pull request 794)

```yaml
review:
  scope: git diff origin/main...HEAD (weight on a5936b99..HEAD = 5a622b2c)
  spec: docs/specs/SPEC-0411-spec-inherited-workspace-files.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs recordRideStart; TEST-8951 green (re-run)" }
      - { ac: Spec-AC-02, call: compliant, citation: "ride-start.mjs rideBase/startedBefore; TEST-8961, TEST-8981 green (re-run); scratch routes S2, S2b, S6, S10, S11" }
      - { ac: Spec-AC-03, call: compliant, citation: "ride-start.mjs whyBlocks; TEST-8951; scratch S0, S3, S4, S7, S8" }
      - { ac: Spec-AC-04, call: compliant, citation: "ride-start.mjs PAGES (dashboard template), isPageInput; TEST-8956, TEST-8967 green (re-run); scratch DASH" }
      - { ac: Spec-AC-05, call: compliant, citation: "ride-start.mjs ownPaths base problem / onBase; scratch S6, E, no-main" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-8964 green (re-run), unchanged since r4" }
      - { ac: Spec-AC-07, call: compliant, citation: "TEST-8965, TEST-8966 green (re-run); HINT line only in text output, JSON unchanged" }
      - { ac: Spec-AC-08, call: compliant, citation: "TEST-8968 green; docs/product/ride-completion.md Limits, CHANGELOG, spec D6 carry the new sentence" }
      - { ac: confirmed-scope, call: compliant, citation: "Every changed path maps to Will do (record, listing, tests, documentation) or to the Behaviour changes line; generated pages, ledgers, suite-map, prompt-diet ledger and PROFILES are companions named in the spec plan. Nothing unmapped." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 316, issue: "Git's default per-user ignore and attributes files (XDG location) are not recognised as used by Git when the repository root is the home folder", failure_scenario: "see F1 in the repro file" }
      - { rank: NON-BLOCKING, file: .aai/scripts/nothing-left-behind.mjs, line: 431, issue: "The files class and the audit class now choose their base by different rules", failure_scenario: "see F2 in the repro file" }
  cannot_verify:
    - { claim: "A generator added later that writes a page through an asynchronous or stream API is traced", closes_with: "a generator fixture using fs.promises.writeFile run through TEST-8967" }
    - { claim: "Behaviour on Windows (path folding, links, git config origins)", closes_with: "the Windows CI leg of the suite" }
    - { claim: "Behaviour in a very large checkout (tens of thousands of dirty files)", closes_with: "a timed run in such a checkout; measured here only to 1001 dirty files" }
  overall: pass
```

security_relevant: true

## Scope and method

Whole branch diff read once, weight on the last commit (dashboard template blocks, `rideBase`, HINT line, TEST-8967 derived from the repository, TEST-8981). I formed my view from the code and ran everything against the real scripts in scratch repositories built the way tests/skills/lib/ride-start.test.mjs builds them (local bare origin, real first tick, real gate). The suite tests/skills/lib/ride-start.test.mjs ran under `env -u AAI_ROLE`: 31 of 31 green, including TEST-8967 and TEST-8981. No full sweep. Earlier reports were read after this view was formed; none of their closed findings was found reopened.

The dispatch prompt did not pre-rate findings or exclude areas.

## Question 1: the new choice of base

Rule read from the code: STATE base, else the symbolic `origin/HEAD` if it names an existing commit, else `main`; `origin/<name>` is tried before `<name>`. The same helper serves the tick (startedBefore) and the gate (ownPaths).

Why it cannot record too late or list a ride file, by construction: a record is refused when `base..HEAD` holds a commit. A base that is ahead of or contains the work either makes that count 0 (record made) or makes `base...HEAD` empty, and an empty change set makes the gate's own check "the recorded scope covers nothing this branch changed" fire, so every path blocks. A base that is behind the fork point only widens the set of the ride's own paths. Both directions fail toward blocking. Tried (results in the repro file): default branch master with and without origin/HEAD; no origin/HEAD and no main; stale origin/HEAD naming an old branch; dangling origin/HEAD; origin/HEAD that is a cycle or a plain ref; origin/HEAD naming a pruned remote branch with a local main; no remote; the only remote renamed; origin/HEAD naming another remote's branch; detached HEAD at the tick and at the gate; a recorded base that contains the ride's commits; origin/HEAD naming a branch that contains the ride's commits; a ride cut from a develop branch ahead of main; main moved on after the fork; odd or quoted base_ref values in STATE. No case recorded late, none listed a file of the ride, none crashed. Cases without a resolvable base block everything with a named NOTE.

## Question 2: can a listed file reach a committed page

I traced every `generate-*.mjs` of the repository in a clone, not only reads and writes but also exists, stat, lstat, readdir, access, realpath, and the child processes they start, then removed everything the gate treats as an input. What remains is only directory probes inside `docs/` and the home folder, plus `git log`, `git status -- docs` and `git ls-files` calls. All generators that write a committed page read the dashboard template, and it now blocks, also under another case. Then the other direction: eleven dirty, untracked non-input files (`docs/assets/*.png`, `docs/*.json`, `docs/*.html`, `docs/product/*.txt`, `docs/templates/*.txt`, `docs/specs/*.txt`, `docs/ai/reviews/*.txt`, `CHANGELOG.local`, `README.local.md`, `package.json`, `.editorconfig`) were put in the clone and all six generators run; after removing timestamps all seven regenerated pages were byte-identical to the run without them. Held. Listed files that are not read by any generator stay listed (`docs/dashboard-template.htm`, `tools/dashboard-template.html`).

New case of the Git-setting kind found: F1.

## Question 3: block, crash, slow

- Crash: base_ref values empty, quoted, `null`, `origin/HEAD`, option-like, with a space, a range, `HEAD`: no crash, each blocks with a named NOTE (a hand-quoted STATE value is not unquoted by `stateBaseRef`, so it blocks; fails safe, older behaviour).
- Block where it should not: a ride on a repository with default branch master now lists correctly (before the last commit it could not). The audit class does not follow (F2).
- Slow: 1001 dirty files (600 modified tracked source files, 400 untracked, one 300 MB file) took 5.6 s in the gate and 0.5 s in the tick. The cost is one `git show` per modified tracked source file, already recorded as fu-ride-start-many-source-files. Nothing new in this delta.
- The HINT line is printed once, only in text output and only when something is listed; no script reads that text (checked by search); JSON is unchanged.

## Findings

F1 (NON-BLOCKING, low; D6 kind "a Git setting"). `gitSettings` takes core.attributesFile and core.excludesFile only when they are set. Git's defaults, `$XDG_CONFIG_HOME/git/ignore` and `.../attributes` (`~/.config/git/` unless set), are used with no setting. When the repository root is the home folder (a dotfiles repository), a dirty `.config/git/ignore` or `.config/git/attributes` is listed, though the first hides untracked files from status and the second can change line endings or filters when files are added. Reproduction in the repro file. Real effect: only home-folder repositories; the effect is on what is staged, not on a page. Recommended disposition (d): accepted residual: a home-folder repository is a project shape this feature does not target and the caveat in D6 already names Git settings.

F2 (NON-BLOCKING, low). `runGate` still takes the audit base from `resolveAuditBase` (STATE base, else `main`) while the files class uses `rideBase`. In a project whose default branch is master the files class is correct and the audit class prints "base ref main does not resolve ... every finding blocks". It fails toward blocking, leaves no false record, and the spec says the other checks keep their own rule. Recommended disposition (c) or (d): accepted residual for this pull request; one follow-up to move the audit base to `rideBase` when the owner wants the whole check to work for non-main projects.

I1 (INFO). TEST-8967 traces readFileSync, openSync, writeFileSync and renameSync, and skips a generator that writes no tracked page by those calls. A future generator that writes with `fs.promises` or a stream would be skipped silently, and a read through those would be missed. Today all six committed-page generators pass (checked with a wider trace, above). Not a defect now.

I2 (INFO). Hook tools beside the hook folder (`.pre-commit-config.yaml`, `lefthook.yml`) and a `.lfsconfig` are listed when dirty at the start (tried: listed). Already recorded as fu-ride-start-hook-tool-files and covered by D6. No new effect found.

## Warning dispositions (H6)

F1: accepted residual: the repository root being the home folder is outside what the feature targets, and D6 names Git settings. F2: accepted residual: files class correct, audit class stricter, per the spec's "other checks keep their rule". The orchestrator records the choice.

## Next steps

None blocking. Merge readiness: both verdicts pass.

---
id: spec-inherited-workspace-files
type: spec
number: 411
status: done
mutation_gate: v1
frozen_sha256: 745ea92270d63bf1ba97f01182943f414ec1532445099d552bcfafa2c184613e
ceremony_level: 2
user_visible: true
product_doc: docs/product/ride-completion.md
links:
  requirement: inherited-workspace-files
  intake: docs/issues/CHANGE-0317-inherited-workspace-files.md
  rfc: RFC-0016
  pr:
    - 794
  commits: []
---

# Files that were dirty before a ride started are listed, not blocking

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0317-inherited-workspace-files.md` (id `inherited-workspace-files`), RFC-0016 phase D, narrow option.
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `fu-gate-head-in-base-scopes-empty` concerns the audit class; the files class blocks everything in that situation (D4).

## Confirmed Scope
Confirmed by: owner, 2026-12-26 (menu answer "Potvrdit a spustit (Recommended)")

### Will do
- When work starts, AAI records which files were already dirty and a fingerprint of their content. A file unchanged since then that does not belong to the PR is only listed by the check before the push. Tests and documentation for this.

### Won't do
- Relax overdue reviews, unsigned spec amendments or any other check. AAI does not add foreign files to the PR, change them or delete them.

### Behaviour changes
- A file that was dirty before the work started no longer stops the PR. Still blocking: a file that appeared or changed during the work, belongs to the PR, is staged, or would leak into the generated documentation pages. If the start record is missing, everything blocks as today.

## Implementation strategy

- Strategy: tdd
- Rationale: the change lets a gate pass where it blocked. Every condition that must keep blocking gets a test that was red and a mutation that removes the condition.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: a multi-file change of a pre-push gate, delivered as a pull request.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `change/inherited-workspace-files`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Design

### D1. The start record

`orchestration-dispatch.mjs --confirm` writes it when it dispatches Planning for
a ride, before that role runs. This is the first step every ride of the loop
passes through, and it is a script, so no agent has to remember it. The logic is
in the new `.aai/scripts/lib/ride-start.mjs`.

The record is `<git dir>/aai/ride-start/<ref>.json`. The git dir is the one of
the worktree (`git rev-parse --absolute-git-dir`), where the branch pin and the
session lock already live. Git never lists or stages a file there, so the record
cannot be a dirty file or a part of the pull request, and no project needs a new
ignore rule. It holds the ride, the path of the checkout, the time, and for each
dirty path a fingerprint.

`state.mjs set-focus` was the other candidate. It is a protected surface and it
also runs when a ride is only looked at or resumed, so it was not chosen.

### D2. The fingerprint

`file:<x or ->:<sha256 of the bytes>`, `symlink:<sha256 of the target>` or
`absent`. A directory (a nested repository, a submodule), a special file and
anything that cannot be read have no fingerprint and always block. Git status is
read with `-z`, so names are exact; a name that is not valid UTF-8 blocks.

### D3. When the record is not made or not used

- An existing record of the ride is never replaced, also not when the ride is resumed.
- No record is made when the ride can be seen to have started: a role run, a phase after planning or a spec path in STATE, a tick in LOOP_TICKS, its spec under `docs/specs/` or a subfolder (by file name, id or requirement; the intake it names may lie in a subfolder too), or a commit on HEAD that the base does not hold. The evidence is that of the ride the record is for, also when it is not the focused one. It is not made either when HEAD cannot be compared with the base. The base, here and in D4, is the one recorded in STATE, else the default branch of the remote as Git knows it locally (`origin/HEAD`), else `main`. The other checks keep their own rule for the base.
- A record of another ride or another checkout does not count. The checkout is compared by its real path.
- The folder the gate runs in must be the top folder of the repository.

The tick prints one NOTE when it recorded dirty files, and one with the reason
when it did not and there are dirty files.

### D4. The gate

`filesLeft` splits the dirty paths. A path is listed as inherited only when all
of this holds, else it blocks with a named reason:

| Condition | Blocks when it fails |
|---|---|
| status is untracked, or modified, type-changed or deleted in the worktree only | staged, renamed, in conflict |
| the file has a fingerprint now | cannot be read or classified |
| the fingerprint equals the recorded one | appeared or changed |
| it is outside the ride's own paths | belongs to the pull request |
| it is no input of AAI or its generated pages | would leak |
| Git itself does not use it in this repository | can change what Git stores |

The ride's own paths are `code_review.scope` and, when it is recorded for this
ride, `worktree.inline_review_scope`, both read by `lib/review-scope.mjs` with
ranges expanded, plus every path changed between the merge base and HEAD.
They are compared without regard to case and Unicode form, folders cover what is
in them. When they cannot be told, everything blocks with one NOTE: no STATE, a
scope that is missing, unreadable, ambiguous or bound to another ride, no
resolvable base, HEAD on the base branch, or a scope that covers nothing the
branch changed (`clear-focus` removes the binding of the scope before the gate
runs, and this catches a scope left over from another ride unless it happens to
cover a path of this one).

Inputs of the generated pages: `docs/**/*.md` (a file, or a folder with such a name), the pages of
`SHARED_GENERATED_PAGES`, the dashboard template, `.claude/skills/`, `.aai/`, and all of `docs/ai/`,
because AAI itself writes there (roadmap, events) between the intake and the
record. A tracked source file also counts when the document paths it names
differ from its committed version, because `docs/INDEX.md` lists broken ones.
The constants of that rule move from the index generator to `lib/docs-model.mjs`
so both use the same.

A symlink can carry the content of any file into a page. So when there is one
that could, every dirty path blocks with one NOTE that names it. Links are not
followed. These count:

- a symlink in the index (mode 120000), wherever it is, also when Git checked it
  out as a plain file;
- a symlink on disk, also an ignored one, in a folder the generators read:
  `docs/`, `.aai/`, `.claude/skills/` and the folders of the source file rule
  (without the names that rule leaves out, such as `node_modules`), or in place
  of one of them.

A folder of these that cannot be read also blocks every dirty path.

Files that Git itself uses block: `.gitattributes`, `.gitignore` and
`.gitmodules` at any depth, everything in the folder of `core.hooksPath`, the
files of `core.attributesFile` and `core.excludesFile`, and every config file
that `git config --list --show-origin` names, so also included ones. When Git
cannot resolve one of these settings, every dirty path blocks with one NOTE.

### D5. Output

New JSON fields: `files_inherited` (count), `items.files_inherited`,
`files_left_reasons` (path and reason) and `files_inherited_note` (null, or why
nothing could be told apart). `files_left`, `items.files_left`, `clean` and the
exit codes keep their meaning. The text output lists the class under
`## files_inherited (non-blocking): <n>`. An item of `files_left` with a name
that Git used to quote is now printed unquoted.

### D6. What the comparison cannot tell

It compares each dirty file now with the one record. It does not know who made a
file dirty. A change the ride made before its record without leaving one of the
traces in D3 reads as one that was there before. The check does not find every way in which a listed
file can influence what is committed, for example through a script, a tool or a
Git setting. The ride's own code may also depend on a listed file, so tests can
pass locally and fail in a clean checkout.
The text output says the latter in one line when it lists files.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Will do item | Verification |
|---|---|---|---|
| AC-001 | Spec-AC-01, Spec-AC-02 | record | TEST-8951, TEST-8961, TEST-8962, TEST-8963, TEST-8969, TEST-8970, TEST-8979, TEST-8981 |
| AC-002 | Spec-AC-03 | listed only | TEST-8951 |
| AC-003 | Spec-AC-04 | listed only | TEST-8952 to TEST-8958, TEST-8967, TEST-8971, TEST-8972, TEST-8976, TEST-8977, TEST-8980 |
| AC-004 | Spec-AC-05 | listed only | TEST-8959, TEST-8960, TEST-8973, TEST-8974, TEST-8975, TEST-8978 |
| AC-005 | Spec-AC-06 | listed only | TEST-8964 |
| AC-006 | Spec-AC-07 | listed only | TEST-8965, TEST-8966 |
| AC-007 | Spec-AC-08 | documentation | TEST-8968 |
| AC-008 | — | tests | one full sweep before the close |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a confirmed tick dispatches Planning for a ride that shows no sign of having started THEN the system SHALL write one record with the ride, the checkout and a fingerprint of every dirty path. | done | TEST-8951 green: docs/ai/tdd/spec-inherited-workspace-files/red.log, docs/ai/tdd/spec-inherited-workspace-files/green.log | — | — |
| Spec-AC-02 | WHEN the ride already has a record, or shows a commit, a spec, a role run or a tick THEN the tick SHALL not write or replace a record. | done | TEST-8961, TEST-8962, TEST-8963, TEST-8969, TEST-8970, TEST-8979, TEST-8981 green: docs/ai/tdd/spec-inherited-workspace-files/red.log, docs/ai/tdd/spec-inherited-workspace-files/red-r4.log, docs/ai/tdd/spec-inherited-workspace-files/red-r6.log, docs/ai/tdd/spec-inherited-workspace-files/green-r6.log, docs/ai/tdd/spec-inherited-workspace-files/green.log | — | — |
| Spec-AC-03 | WHEN a dirty path has the fingerprint of the record, is not staged, is outside the ride's own paths, is no input of the pages and is not used by Git itself THEN the gate SHALL list it as inherited and exit 0. | done | TEST-8951 green: docs/ai/tdd/spec-inherited-workspace-files/red.log, docs/ai/tdd/spec-inherited-workspace-files/green.log | — | — |
| Spec-AC-04 | WHEN a dirty path appeared or changed, is staged, belongs to the pull request, is an input of AAI or its pages, is used by Git itself, or cannot be read or classified THEN the gate SHALL exit 1 and name it with its reason. | done | TEST-8952 to TEST-8958, TEST-8967, TEST-8971, TEST-8972, TEST-8976, TEST-8977, TEST-8980 green: docs/ai/tdd/spec-inherited-workspace-files/red.log, docs/ai/tdd/spec-inherited-workspace-files/red-r3.log, docs/ai/tdd/spec-inherited-workspace-files/red-r4.log, docs/ai/tdd/spec-inherited-workspace-files/red-r6.log, docs/ai/tdd/spec-inherited-workspace-files/green-r6.log, docs/ai/tdd/spec-inherited-workspace-files/green.log | — | — |
| Spec-AC-05 | WHEN there is no valid record of this ride and checkout, or the ride's own paths cannot be told, or a symlink could carry a file into the pages, or Git cannot resolve its own settings THEN every dirty path SHALL block and one NOTE SHALL say why. | done | TEST-8959, TEST-8960, TEST-8973, TEST-8974, TEST-8975, TEST-8978 green: docs/ai/tdd/spec-inherited-workspace-files/red.log, docs/ai/tdd/spec-inherited-workspace-files/red-r3.log, docs/ai/tdd/spec-inherited-workspace-files/red-r4.log, docs/ai/tdd/spec-inherited-workspace-files/green-r4.log | — | — |
| Spec-AC-06 | Names with spaces, quotes, arrows, line breaks and non-ASCII letters SHALL be recorded, compared and listed exactly. | done | TEST-8964 green: docs/ai/tdd/spec-inherited-workspace-files/red.log, docs/ai/tdd/spec-inherited-workspace-files/green.log | — | — |
| Spec-AC-07 | The record SHALL never appear in git status or in a commit; exit codes and the existing JSON fields SHALL keep their meaning. | done | TEST-8965, TEST-8966 green: docs/ai/tdd/spec-inherited-workspace-files/red.log, docs/ai/tdd/spec-inherited-workspace-files/green.log | — | — |
| Spec-AC-08 | SKILL_PR, the product document, the changelog and the phase D row of RFC-0016 SHALL describe the new class, what is compared and one general caveat. | done | TEST-8968 green: docs/ai/tdd/spec-inherited-workspace-files/red.log, docs/ai/tdd/spec-inherited-workspace-files/green.log | — | — |

## Implementation plan

- New: `.aai/scripts/lib/ride-start.mjs`, `tests/skills/lib/ride-start.test.mjs`.
- Changed: `.aai/scripts/nothing-left-behind.mjs`, `.aai/scripts/orchestration-dispatch.mjs`, `.aai/scripts/generate-docs-index.mjs`, `.aai/scripts/lib/docs-model.mjs`, `.aai/SKILL_PR.prompt.md`, `tests/skills/test-aai-golden-flow.sh`.
- Companions: `.aai/system/PROFILES.yaml`, `tests/skills/suite-map.yaml`, the prompt-diet ledger and its checkpoints, `docs/product/ride-completion.md`, `CHANGELOG.md`, `docs/ai/roadmap.yaml`, `docs/rfc/RFC-0016-downstream-pr-ceremony-reliability.md`, the generated pages.

Seams: the dispatcher writes what the gate reads (TEST-8951 runs both real
scripts), `state.mjs` writes the scope the gate reads, and the page generators
read what the gate treats as their input (TEST-8967 runs the real generators and
compares every file they open).

## Test Plan

Each row runs as `bash tests/skills/test-aai-golden-flow.sh <function>`; the cases
are in `tests/skills/lib/ride-start.test.mjs`. Unless a row says otherwise the
mutation is applied to `.aai/scripts/lib/ride-start.mjs`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-8951 | Spec-AC-01, Spec-AC-03 | integration | tests/skills/test-aai-golden-flow.sh | Modified, untracked, deleted, executable and symlinked foreign files, a real first tick, a committed ride: gate exit 0, all listed as inherited, with one hint about clean checkouts; the record holds ride, checkout and fingerprints. | sed:s/out\.role === 'Planning'/out.role === 'Nobody'/ in .aai/scripts/orchestration-dispatch.mjs writes no record | green |
| TEST-8952 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | Changed content, executable bit, symlink target, a deleted file, a restored one that differs, and a new file each block with their reason; an unchanged one beside them is listed. | sed:s/if \(now !== start\.files\.get\(entry\.path\)\)/if (false)/ drops the comparison | green |
| TEST-8953 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | An unchanged foreign file that is staged blocks, also when it was staged at the start; so do a staged rename and intent-to-add. | sed:s/return 'it is staged, renamed or in conflict';/;/ drops the condition | green |
| TEST-8954 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | An unchanged foreign file inside the recorded scope blocks: by name, by folder, and with another case or Unicode form. | sed:s/new Set\(\[\.\.\.scoped, /new Set([/ drops the scope | green |
| TEST-8955 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | An unchanged foreign file that the branch changed against its base, outside the recorded scope, blocks. | sed:s/, \.\.\.changed\.map\(fold\)\]/]/ drops the branch changes | green |
| TEST-8956 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | Unchanged foreign files under docs/ai, .aai, .claude/skills, a document and a generated page block; an image under docs is listed. | sed:s/return 'AAI or its generated documentation pages use it';/;/ drops the condition | green |
| TEST-8957 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | A tracked source file whose named document paths differ from HEAD blocks, also when deleted; one with the same paths is listed. | sed:s/return refs\(committed\.out\.toString\(\)\) !== refs\(now\);/return false;/ drops the comparison | green |
| TEST-8958 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | A nested repository and a file without read permission, dirty at the start and unchanged, block. | sed:s/return 'it cannot be read or classified';/;/ drops the condition | green |
| TEST-8959 | Spec-AC-05 | integration | tests/skills/test-aai-golden-flow.sh | No record, a damaged one, one of another ride, a copied checkout and a second worktree: every path blocks with one NOTE. | sed:s/if \(data\.checkout !== place\.top\)/if (false)/ accepts the record of another checkout | green |
| TEST-8960 | Spec-AC-05 | integration | tests/skills/test-aai-golden-flow.sh | No STATE, no scope, a scope bound to another ride, an ambiguous text scope, one that covers nothing of the branch, HEAD on the base: every path blocks with one NOTE. | sed:s/if \(!changed\.some\(\(p\) => covers\(inScope, p\)\)\)/if (false)/ accepts a leftover scope | green |
| TEST-8961 | Spec-AC-02 | integration | tests/skills/test-aai-golden-flow.sh | With a commit of its own or a spec, or with a base that does not resolve, the tick writes no record, names the reason, and the gate blocks. | sed:s/if \(reason\) return/if (false) return/ records late | green |
| TEST-8962 | Spec-AC-02 | integration | tests/skills/test-aai-golden-flow.sh | With a role run in STATE or a tick in LOOP_TICKS, the tick writes no record and names the reason. | sed:s/started: rideStarted\(/started: ((() => null))(/ in .aai/scripts/orchestration-dispatch.mjs hides the evidence | green |
| TEST-8963 | Spec-AC-02 | integration | tests/skills/test-aai-golden-flow.sh | A second first-dispatch tick after the ride made a file dirty leaves the record byte-identical and that file blocks. | sed:s/if \(fs\.existsSync\(place\.file\)\) return .*;/fs.rmSync(place.file, { force: true });/ replaces the record | green |
| TEST-8964 | Spec-AC-06 | integration | tests/skills/test-aai-golden-flow.sh | Names with inner, leading and trailing spaces, both quotes, an arrow, a line break and Czech letters are listed exactly when unchanged and block when changed. | sed:s/'--porcelain', '-z', /'--porcelain', / reads quoted lines | green |
| TEST-8965 | Spec-AC-07 | integration | tests/skills/test-aai-golden-flow.sh | After the tick git status is the same as before it, and `git add -A` stages no record. | sed:s/'--absolute-git-dir'/'--show-toplevel'/ stores it in the project | green |
| TEST-8966 | Spec-AC-07 | integration | tests/skills/test-aai-golden-flow.sh | Exit 0, 1 and 2, every former JSON field with its type, `clean` true with only inherited files, and the four new fields. | sed:s/files_inherited: files\.inherited\.length,/files_kept: files.inherited.length,/ in .aai/scripts/nothing-left-behind.mjs renames the count | green |
| TEST-8967 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | Every `generate-*.mjs` of the repository runs traced in a clone; for each one that writes a tracked page, every project file it opens is an input by the gate's rule or a tracked source file. A new generator is traced without a change to the test. | sed:s/, 'docs\/dashboard-template\.html'\]/]/ forgets the dashboard template | green |
| TEST-8968 | Spec-AC-08 | inspection | tests/skills/test-aai-golden-flow.sh | SKILL_PR names the class and forbids staging, changing or deleting its files; the product document has the comparison and the caveat; the RFC row names the decision and the option not chosen. | sed:s/never stage, change or delete them/ignore them/ in .aai/SKILL_PR.prompt.md drops the instruction | green |
| TEST-8969 | Spec-AC-02 | integration | tests/skills/test-aai-golden-flow.sh | A tick that moves from a finished ride to this one makes no record when this one has a role run or a later phase in STATE, and makes one when it has neither. | sed:s/agentRunsFor\(lines, ref\)\.length/agentRunsFor(lines, readScalar(lines, 'current_focus', 'ref_id')).length/ in .aai/scripts/orchestration-dispatch.mjs asks about the focused ride | green |
| TEST-8970 | Spec-AC-02 | integration | tests/skills/test-aai-golden-flow.sh | A spec with another file name that names the ride by path, slug or number, or that STATE names, prevents the record; the spec of a ride with a similar name does not. | sed:s/ && own\.test\(l\)/ && false/ reads the file name only | green |
| TEST-8971 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | An unchanged foreign file inside the recorded inline scope blocks; an ambiguous inline scope blocks everything. | sed:s/\.\.\.inline\.paths, // drops the inline scope | green |
| TEST-8972 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | A document whose name has a line break blocks, and so does a file in a folder named like a document. | sed:s/\/s\.test\(p\)/\/.test(p)/ knows plain names only | green |
| TEST-8973 | Spec-AC-05 | integration | tests/skills/test-aai-golden-flow.sh | An unchanged foreign text file is listed; with a committed symlink to it from a source file or a document, through a second link, or checked out as a plain file, every dirty path blocks with one NOTE. | sed:s/if \(committed\) return/if (false) return/ ignores the index | green |
| TEST-8974 | Spec-AC-05 | integration | tests/skills/test-aai-golden-flow.sh | An untracked or ignored symlink to a file or a folder inside docs, .aai, .claude/skills or tests, and one in place of tests or .claude, blocks every dirty path; one under node_modules or outside those folders does not. | sed:s/if \(e\.isSymbolicLink\(\)\) return/if (false) return/ ignores links on disk | green |
| TEST-8975 | Spec-AC-05 | integration | tests/skills/test-aai-golden-flow.sh | A folder the generators read that cannot be listed blocks every dirty path with one NOTE. | sed:s/catch \{ return unsearched\(dir\); \}/catch { return null; }/ skips the folder | green |
| TEST-8976 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | An unchanged foreign .gitattributes with a filter, one in a subfolder, a nested .gitignore, an edited one and .gitmodules block; a file with a similar name is listed. | sed:s/GIT_FILES\.has\(path\.posix\.basename\(fold\(rel\)\)\)/false/ forgets the names | green |
| TEST-8977 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | Unchanged foreign files in the folder of core.hooksPath block, with a relative, absolute, linked or top folder value; a file beside it is listed, and a folder outside the repository blocks nothing. | sed:s/'core\.hooksPath', 'core\.attributesFile'/'core.attributesFile'/ forgets the hook folder | green |
| TEST-8978 | Spec-AC-05 | integration | tests/skills/test-aai-golden-flow.sh | An empty core.hooksPath blocks every dirty path with one NOTE; with a home folder Git cannot expand, Git status itself fails and the gate blocks. | sed:s/ \?\? settings\.problem// drops the condition | green |
| TEST-8979 | Spec-AC-02 | integration | tests/skills/test-aai-golden-flow.sh | A spec in a subfolder of docs/specs, or one that names an intake in a subfolder by its number, prevents the record. | sed:s/const inside = \(dir\) => walk\(path\.join\(root, 'docs', dir\)\);/const inside = (dir) => walk(path.join(root, 'docs', dir)).filter((f) => path.dirname(f) === path.join(root, 'docs', dir));/ reads the top level only | green |
| TEST-8980 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | Unchanged foreign files that core.attributesFile and core.excludesFile name block, and so does a chain of three config files, the last one included under a condition; a config file Git does not read is listed. | sed:s/for \(const origin of origins\) /for (const origin of []) / forgets the config files | green |
| TEST-8981 | Spec-AC-02 | integration | tests/skills/test-aai-golden-flow.sh | With `master` as the default branch the record is made and the file is listed; without origin/HEAD the base is main; when no base resolves no record is made and the reason is named; a recorded base wins, also when it does not resolve. | sed:s/\.\.\.\(head\.ok \? /...(false ? / ignores origin/HEAD | green |

Residual risks: the native Windows file mode has no executable bit, so there a
change of the bit alone is not seen; Git does not show it there either. A file
name that is not UTF-8 can only be created on Linux.

## Verification

- Each Test Plan command exits non-zero before the change and 0 after it.
- `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Selected and CORE suites each round; one full sweep before the close: `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 AAI_TEST_PARALLEL=3 bash tests/skills/test-framework.sh`.

## Evidence contract

Per test: command, exit code and the red and green output and the mutation record
under `docs/ai/tdd/spec-inherited-workspace-files/`; one independent validation
report and one code review over the inline review scope.

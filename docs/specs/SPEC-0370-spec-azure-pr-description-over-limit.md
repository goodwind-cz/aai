---
id: spec-azure-pr-description-over-limit
type: spec
number: 370
status: done
mutation_gate: v1
frozen_sha256: 8b4140f51ce70d0cac059c3a10e6f02dbf2504a3bfa95422af0d887472eed69f
ceremony_level: 2
links:
  requirement: azure-pr-description-over-limit
  intake: docs/issues/ISSUE-0153-azure-pr-description-over-limit.md
  rfc: null
  pr: []
  commits: []
---

# PR descriptions are fitted to the host's limit before every write; moved sections go to one PR thread

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0153-azure-pr-description-over-limit.md` (GitHub issue #674).
- Related: `docs/specs/SPEC-0364-spec-azure-pr-write-transport.md` (the Azure REST write path this scope extends; its transport, URL and head binding stay as they are).
- Product doc: `docs/product/platform-portable-pr.md` (updated, section "PR description limits").
- Technology contract: `docs/TECHNOLOGY.md`.
- Registry items closed by this scope: none. `fu-azure-live-proof-on-adoption` stays open: no test here calls a live Azure endpoint, so the exact server count (D2) is not proven against a real host. `fu-platform-adapter-watch-ci` concerns `watch-ci.mjs`, which this scope does not touch.

## Implementation strategy

- Strategy: tdd
- Rationale: every behaviour is observable through the adapter's injected runner (in-process doubles of `az` and `gh`) or through PATH stubs for the CLI. Each TEST-674x is written first and observed failing on the pre-change tree: today the adapter has no limits table, sends any body unchanged, and `platform.mjs` has no `pr-create` or `pr-edit` subcommand.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in the dedicated worktree `/Users/ales/Projects/aai-worktrees/azure-pr-description-limit` on branch `fix/azure-pr-description-limit`.
- User decision: worktree (caller-provided)
- Base ref: main
- Inline review scope: `origin/main...fix/azure-pr-description-limit`. In scope:
  - `.aai/scripts/lib/platform-adapter.mjs`, `.aai/scripts/platform.mjs`
  - `.aai/SKILL_PR.prompt.md` (step 5 Azure create and body-edit route)
  - `tests/skills/lib/pr-description-limit.test.mjs` (new), `tests/skills/test-aai-platform-adapter.sh`, `tests/skills/suite-map.yaml`, `tests/skills/test-aai-attribution.sh` (amended)
  - `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/test-aai-pr-preflight.sh` (ledger true-up for the SKILL_PR bytes; amended, see Amendments)
  - `docs/product/platform-portable-pr.md`, `CHANGELOG.md`
  - the intake (frontmatter `capability:`) and this spec
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3` (`docs/ai/docs-audit.yaml`). The change alters what every PR create and description edit sends on GitHub and Azure. The full pipeline applies.

## Decisions

### D1: one limits table, one pure fitting function

`.aai/scripts/lib/platform-adapter.mjs` exports `PR_DESCRIPTION_LIMITS = { azure: 4000, github: 65536 }` and `fitPrBody(body, platform)`. A platform with no entry (unknown, none) is returned unchanged. The limits are host facts and are not configurable (intake D3).

### D2: the count is UTF-16 code units

Azure DevOps is a .NET service; its description check counts `String.Length`, which is UTF-16 code units. GitHub's "characters" are never more than the UTF-16 count either. The adapter counts JavaScript `string.length` (UTF-16 code units), which is never less than the code point count, so a fitted body is within the limit under either reading. UTF-8 bytes are not used: they would refuse valid non-ASCII bodies early. This is not proven against a live host (residual risk, `fu-azure-live-proof-on-adoption`).

### D3: what is kept and what moves

A body is split at lines that start with `## `, outside fenced code blocks (amended after validation round 1). The attribution footer is the trailing part that starts at the last line beginning with `Powered by ` (`LINE_PREFIX` of `.aai/scripts/lib/attribution.mjs`); it is always kept.

- Movable sections, moved whole in this order until the body fits: `## Test evidence`, `## Spec-AC / TEST evidence`, `## Scope` (intake D2: section boundaries).
- Everything else is kept: the text before the first heading, `## Summary`, `## Review status`, `## Lane` (reviewers read it), `## Contract amendments`, `## Links`, any section the template does not name, any `no-notes:` line (the release-notes gate reads it), and the footer.
- One pointer paragraph is inserted before the footer (or at the end without one). It names the moved sections, the platform and the limit, and where the text went. The fit reserves room for the longest pointer, so the final pointer never pushes the body over the limit.

### D4: moved text goes to one PR thread or comment (intake D1)

- Azure: one thread, `POST <orgUrl>/<projectId>/_apis/git/repositories/<repositoryId>/pullrequests/<n>/threads` through `az rest` (same transport, resource and api-version as SPEC-0364), payload `{ comments: [{ parentCommentId: 0, content, commentType: 1 }], status: 'closed' }`. A `closed` thread is not counted by `reviewThreads` (it counts `active` and `pending`), so the overflow never blocks a merge gate. The pointer names `PR thread <id>` and its web URL `.../pullrequest/<n>?discussionId=<id>`.
- GitHub: one comment, `gh pr comment <n> --repo <repo> --body-file <file>`; the pointer names the comment URL gh prints.
- A thread or comment holds at most 65536 UTF-16 code units; a longer overflow is cut there and ends with a line saying how many characters were dropped.
- Create: the PR is created with the pointer saying the text is being posted, then the thread is posted, then the description is edited once to name it. Edit: the thread is posted first, then the description is written once.
- If the thread or comment fails, the description says the text could not be posted and why, and never names a thread. The PR write itself still succeeds; the result carries `overflow: { posted: false, reason }`.

### D5: refusal before any host call

If the body is still over the limit after every movable section has moved, `prCreate` and `prEdit` return a non-zero result with `refused: 'description_over_limit'` and the message `PR description over the <platform> limit: <platform> accepts at most <limit> characters; the body has <length>, and <kept> remain after moving every movable section`, and spawn nothing.

### D6: the /aai-pr route

`/aai-pr` on Azure today runs `az repos pr create --description <body>` by hand. `platform.mjs` gains two subcommands that go through the adapter, so the agent never shortens a body by hand:

```text
node .aai/scripts/platform.mjs pr-create --title <t> --base <b> --head <h> --body-file <f> [--repo-root <dir>]
node .aai/scripts/platform.mjs pr-edit --pr <n> --body-file <f> [--repo-root <dir>]
```

They resolve the platform as `merge` does (a mismatch or a generic platform refuses, exit 3), fit the body first (a refusal exits 3 before any host call), bind the repository with the adapter's `repoView`, write, and print `PR <url>` (create) or `EDITED <n>` (edit), then `OVERFLOW posted <location>` or `OVERFLOW not_posted <reason>` when sections moved. Exit 1: the host write failed, or the overflow was posted but the final description edit failed (`platform: description_not_updated`; amended). `SKILL_PR.prompt.md` step 5 names them for Azure create and for every later description edit; GitHub keeps `gh pr create` (its limit is 65536).

## Scope

1. `.aai/scripts/lib/platform-adapter.mjs`: D1 to D5 in `githubRelease()` and `azureRelease()` (`prCreate`, `prEdit`); the Azure `write()` gains the threads path.
2. `.aai/scripts/platform.mjs`: `pr-create` and `pr-edit` (D6), usage text.
3. `.aai/SKILL_PR.prompt.md`: the step 5 Azure bullet and the body-template line name the two subcommands.
4. `tests/skills/lib/pr-description-limit.test.mjs` (new): TEST-6740 to TEST-6747. `tests/skills/test-aai-platform-adapter.sh`: one wrapper per test, registered in the run list and the selector. `tests/skills/suite-map.yaml`: the aai-platform-adapter row gains the new test file, `.aai/SKILL_PR.prompt.md`, `docs/product/platform-portable-pr.md` and `CHANGELOG.md`.
5. `tests/skills/lib/prompt-diet-ledger.sh` and `tests/skills/test-aai-prompt-diet.sh`: one ledger entry and the TEST-012 pin for the SKILL_PR bytes. `tests/skills/test-aai-pr-preflight.sh`: its TEST-008 sum of later SKILL_PR growth gains the same +233 B (amended, see Amendments).
6. `docs/product/platform-portable-pr.md`, `CHANGELOG.md`, the intake's `capability: platform-portable-pr`.

Out of scope:
- `watch-ci.mjs` and other direct `gh` users.
- A configurable limit (intake D3).
- Posting the overflow to a committed document (intake D1 rejected: a commit would move the reviewed head).

## Amendments

- 2026-12-11, additive with disclosure: `tests/skills/test-aai-pr-preflight.sh` joins the scope. Its TEST-008 pins the SKILL_PR byte growth since its own baseline as a sum of named later credits, and TEST-076 (Spec-AC-09) runs it; the SKILL_PR edit of this scope (+233 B) is added to that sum. No AC, decision or test row changes.
- 2026-12-11, additive with disclosure (validation round 1, B1 and NB1): `tests/skills/test-aai-attribution.sh` joins the scope; its TEST-6625 call-site inventory excludes `platform.mjs`, whose `pr-create` and `pr-edit` send the caller's body file as is (the caller ends it with `attribution.mjs footer`). D6 gains one exit rule: when the overflow was posted but the final description edit failed, `pr-create` exits 1 with `platform: description_not_updated`; TEST-6747 asserts it. `tests/skills/test-aai-prompt-diet.sh` TEST-2936 and TEST-3837 credit the same +233 B (B2).
- 2026-12-11, additive with disclosure (code review round 1, B1 and NB1-NB2): a `no-notes:` line inside a moved section is kept in the description, just before the pointer, and left out of the overflow (D3 conformance; TEST-6742). D6: `--body-file` is resolved against the caller's directory before fitting, so the fitted file is the file the host CLI sends (TEST-6747); a failed description write after a posted overflow also prints the `OVERFLOW` line; a GitHub create whose PR number is unreadable reports `described: false`.
- 2026-12-11, additive with disclosure (validation round 1, NB2): a `## ` line inside a fenced code block is not a section boundary (D3), so a movable section with such a block still moves whole; TEST-6742 asserts it.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01.
- Intake AC-002 maps to Spec-AC-02.
- Intake AC-003 maps to Spec-AC-03.
- Intake AC-004 maps to Spec-AC-04.
- Intake AC-005 maps to Spec-AC-05.
- Intake AC-006 maps to Spec-AC-06.
- Intake AC-007 maps to every Test Plan row: each test injects a runner double into the adapter or puts only stubs, node and git on PATH; Spec-AC-07 asserts the PATH form.
- Intake Impact (`/aai-pr`) maps to Spec-AC-07; the consumer-visible record maps to Spec-AC-08 and Spec-AC-09.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | `PR_DESCRIPTION_LIMITS` exported by `.aai/scripts/lib/platform-adapter.mjs` SHALL equal `{ azure: 4000, github: 65536 }`, AND `fitPrBody` SHALL return a template body of exactly the limit unchanged and fit a body of the limit plus one to at most the limit, for both platforms. | done | TEST-6740 PASS (docs/ai/reports/VALIDATION-azure-pr-description-over-limit-r3.md) | — | D1. |
| Spec-AC-02 | WHEN `prCreate` or `prEdit` of the Azure or GitHub release adapter runs with a body at or under the limit THEN the description sent (Azure payload `description`, GitHub `--body-file` content) SHALL be byte-for-byte the input file, AND no thread or comment SHALL be posted. | done | TEST-6741 PASS (docs/ai/reports/VALIDATION-azure-pr-description-over-limit-r3.md) | — | D3. |
| Spec-AC-03 | WHEN the Azure `prCreate` runs with a 4500-character template body THEN every description it sends SHALL be at most 4000 UTF-16 code units AND SHALL contain the Summary section, the Review status line, the Lane section, the Links section and the attribution footer unchanged; a body of non-ASCII text (2-unit emoji) SHALL be counted in UTF-16 code units. | done | TEST-6742 PASS (docs/ai/reports/VALIDATION-azure-pr-description-over-limit-r3.md) | — | D2, D3. |
| Spec-AC-04 | WHEN an over-limit body is created on Azure THEN exactly one thread SHALL be posted to the repository-scoped `.../pullrequests/<n>/threads` URL with status `closed` and the moved sections, AND the final description SHALL name that thread's id and URL; on GitHub exactly one `gh pr comment` SHALL be posted and the final description SHALL name its URL; WHEN the thread or comment fails THEN the PR write SHALL still succeed with `overflow.posted` false AND the final description SHALL say the text could not be posted and name no thread. | done | TEST-6743, TEST-6744 PASS (docs/ai/reports/VALIDATION-azure-pr-description-over-limit-r3.md) | — | D4. |
| Spec-AC-05 | WHEN the kept sections alone exceed the limit THEN `prCreate` and `prEdit` SHALL return a non-zero result with `refused` equal to `description_over_limit` and a message naming the platform, the limit and the body length, AND the runner SHALL have been called zero times. | done | TEST-6745 PASS (docs/ai/reports/VALIDATION-azure-pr-description-over-limit-r3.md) | — | D5. |
| Spec-AC-06 | WHEN `prEdit` runs with an over-limit body on Azure or GitHub THEN the thread or comment SHALL be posted before the one description write, AND the description written SHALL be at most the limit and name the thread or comment. | done | TEST-6746 PASS (docs/ai/reports/VALIDATION-azure-pr-description-over-limit-r3.md) | — | D4. |
| Spec-AC-07 | WHEN `platform.mjs pr-create` runs on a GitHub fixture with only stubs, node and git on PATH and a 70000-character body THEN it SHALL exit 0, print `PR <url>` and `OVERFLOW posted <url>`, and the stub log SHALL hold one create, one comment and one edit; `pr-edit` SHALL print `EDITED <n>`; a body whose kept sections exceed the limit SHALL exit 3 with zero stub calls; AND `.aai/SKILL_PR.prompt.md` step 5 SHALL name `platform.mjs pr-create` and `platform.mjs pr-edit`. | done | TEST-6747 PASS (docs/ai/reports/VALIDATION-azure-pr-description-over-limit-r3.md) | — | D6. |
| Spec-AC-08 | `docs/product/platform-portable-pr.md` SHALL name the 4000 and 65536 limits, `platform.mjs pr-create` and the overflow thread, AND `CHANGELOG.md` SHALL hold exactly one heading `## [unreleased] — fix: PR descriptions are fitted to the host limit (Azure 4000 characters) and moved sections go to one PR thread`, or after a release rollup the same title under a dated heading. | done | TEST-6748 PASS (docs/ai/reports/VALIDATION-azure-pr-description-over-limit-r3.md) | — | Consumer-visible record. |
| Spec-AC-09 | The prompt-diet audit SHALL stay clean with headroom in range and the TEST-012 ledger sum SHALL equal its pin after the SKILL_PR growth is credited. | done | TEST-076 PASS; prompt-diet and pr-preflight suites rc 0 after both main merges (r4, r5) (docs/ai/reports/VALIDATION-azure-pr-description-over-limit-r3.md) | — | Companion obligation (prompt corpus). |

## Implementation plan

Components: the adapter's two release objects and one pure function; two CLI subcommands; one skill paragraph; one new node test file with eight cases and their bash wrappers.

Test design (all in `tests/skills/lib/pr-description-limit.test.mjs`, run by `node --test --test-name-pattern <id>` from the suite wrappers):
- A `templateBody(sizes)` helper builds an `/aai-pr` template body with every section and the attribution footer, padded to a target length in the movable sections.
- Azure double: the SPEC-0364 location-modelling runner shape (`repos show`, `rest` POST and PATCH on the bound repository-scoped URL, plus POST on `.../pullrequests/<n>/threads`), logging argv and the parsed `@request.json` body. A flag makes the threads POST fail.
- GitHub double: an injected runner logging `gh` argv and reading `--body-file` content at call time; `pr create` prints a PR URL, `pr comment` prints a comment URL, `pr edit` exits 0; a flag makes `pr comment` fail.
- TEST-6747 builds a PATH directory with a `gh` stub script and node and git links only, and runs `platform.mjs` as a subprocess (skipped on win32, where a shebang stub cannot be spawned).
- RED on the pre-change tree: TEST-6740 to 6746 fail on the missing export or the unfitted description; TEST-6747 fails on the unknown subcommand; TEST-6748 on the missing doc text and changelog heading.

## Test Plan

Every row names a directly executable command. Run suites with `env -u AAI_ROLE`.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-6740 | Spec-AC-01 | unit | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_6740_limits_table`; the exported table and the limit and limit-plus-one boundary for both platforms. RED: no export. | sed:s/azure: 4000/azure: 4001/ in .aai/scripts/lib/platform-adapter.mjs moves the Azure limit | green |
| TEST-6741 | Spec-AC-02 | integration | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_6741_under_limit_unchanged`; create and edit on both doubles send the file byte-for-byte and post nothing. RED: no export to build the limit-sized body. | sed:s/if \(text\.length <= limit\) return/if (text.length < limit) return/ in .aai/scripts/lib/platform-adapter.mjs fits a body exactly at the limit | green |
| TEST-6742 | Spec-AC-03 | integration | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_6742_azure_fit_keeps_sections`; a 4500-character body on Azure: every description at most 4000, kept sections and footer intact; an emoji body counted in UTF-16 units. RED: 4500 characters sent. | sed:s/const MOVABLE_SECTIONS = \[/const MOVABLE_SECTIONS = ['Links', / in .aai/scripts/lib/platform-adapter.mjs moves the Links section | green |
| TEST-6743 | Spec-AC-04 | integration | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_6743_azure_overflow_thread`; one closed thread on the repository-scoped threads URL, the final description names its id and URL; a failing thread leaves an honest description. RED: no thread. | sed:s/discussionId=/thread=/ in .aai/scripts/lib/platform-adapter.mjs breaks the thread link the description names | green |
| TEST-6744 | Spec-AC-04 | integration | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_6744_github_overflow_comment`; a 70000-character GitHub body: one comment, the final description names its URL; a failing comment leaves an honest description. RED: 70000 characters sent. | sed:s/'pr', 'comment'/'pr', 'review'/ in .aai/scripts/lib/platform-adapter.mjs posts to a command the double refuses | green |
| TEST-6745 | Spec-AC-05 | unit | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_6745_refuse_before_host`; an oversized Summary on both platforms, create and edit: refused with platform, limit and length named, zero runner calls. RED: the body is sent. | sed:s/if \(kept > limit\) return/if (kept > limit + 100000) return/ in .aai/scripts/lib/platform-adapter.mjs lets an over-limit body through | green |
| TEST-6746 | Spec-AC-06 | integration | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_6746_edit_fits`; Azure and GitHub prEdit with an over-limit body post the overflow first, then write one fitted description that names it. RED: the full body is patched. | sed:s/const fit = fitWrite\(bodyFile, 'azure'\); \/\/ edit/const fit = { body: null, moved: [] }; \/\/ edit/ in .aai/scripts/lib/platform-adapter.mjs skips fitting on the Azure edit | green |
| TEST-6747 | Spec-AC-07 | integration | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_6747_cli_route`; platform.mjs pr-create and pr-edit over a PATH holding only a gh stub, node and git; exit 3 with zero stub calls on refusal; SKILL_PR names both subcommands. RED: unknown subcommand. | sed:s/if \(sub === 'pr-create'\) runPrWrite/if (sub === 'pr-create-x') runPrWrite/ in .aai/scripts/platform.mjs unregisters the subcommand | green |
| TEST-6748 | Spec-AC-08 | integration | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_6748_docs_and_changelog`; the product doc names both limits, pr-create and the thread; one changelog heading, unreleased or dated. RED: absent. | sed:s/moved sections go to one PR thread/moved sections are dropped/ in CHANGELOG.md breaks the heading | green |
| TEST-076 | Spec-AC-09 | integration | tests/skills/test-aai-platform-adapter.sh | `bash tests/skills/test-aai-platform-adapter.sh test_076_canon_and_governance`; runs prompt-diet TEST-010 (audit, headroom) and TEST-012 (ledger sum equals the pin). RED: TEST-010 deficit after the SKILL_PR edit. | sed:s/local want_growth=/local want_growth=1/ in tests/skills/test-aai-prompt-diet.sh breaks the pinned ledger sum | green |

Coverage reasoning: one representative per class. Boundaries: the exact limit and limit plus one (TEST-6740, TEST-6741), the over-limit fit (TEST-6742), the unfittable body (TEST-6745). Data-loss risks: the moved text (TEST-6743, TEST-6744 assert the thread content holds every moved section), the footer and gate-read sections (TEST-6742). Second-write failure (TEST-6743, TEST-6744). Residual risk: the live Azure count and the live thread payload are not proven (D2, `fu-azure-live-proof-on-adoption`); the Windows launcher for the CLI subprocess is not exercised (TEST-6747 skips on win32; the adapter's own win32 argv path is unchanged from SPEC-0364 and its thread argv passes `azSpawnSpec`, asserted in TEST-6743).

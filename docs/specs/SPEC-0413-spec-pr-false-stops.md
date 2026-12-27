---
id: spec-pr-false-stops
type: spec
number: 413
status: done
mutation_gate: v1
frozen_sha256: 46eb28e917aaf9c2b20e5adbb05cd2d26796a226d87a5aa1ac6a163b73d3ef60
ceremony_level: 2
user_visible: true
product_doc: docs/product/ride-completion.md
links:
  requirement: pr-false-stops
  rfc: null
  pr:
    - 800
  commits: []
---

# The way to a pull request stops only where something is wrong

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0178-pr-false-stops.md` (id `pr-false-stops`).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: `fu-shared-page-check-flags-own-pr`, `fu-restamp-slug-links-unverified`, `fu-gate-audit-base-default-branch`, `fu-gate-head-in-base-scopes-empty`, `fu-nlb-stranded-section-report-only`, `fu-outcome-check-l0-same-file`, `fu-closure-none-label-before-list`.

## Confirmed Scope
Confirmed by: orchestrator under the owner's standing grant 2026-12-13, 2026-12-27, batch chosen by the owner

### Will do
- Fix the seven points, each reproduced first by a failing test. A point that does not reproduce is closed with that proof instead.

### Won't do
- Relax a check that is right to stop.
- Change what needs the owner's signature, beyond a purely mechanical renumbering that is proven by recomputing the frozen hash.
- Add a function or a setting.

### Behaviour changes
- The wrong stops go away.
- Point 4 makes the check see more: until now it could look at an empty scope and pass.

## Implementation strategy

- Strategy: tdd
- Rationale: every point lets a check pass where it stopped, or the reverse. Each gets a test that was red on origin/main and a neighbouring case that must still stop.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: several checks of the pull request path, delivered as a pull request beside other work.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/pr-false-stops`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Design

### D1. The own pull request (`pr-platform.mjs`)

The open pull requests are read with their head branch and head repository. One is
the own one when its head branch is the current branch and its head repository is
the repository of origin's push URL. It is named in a NOTE and not compared. What
cannot be told (detached HEAD, deleted head repository, a remote that is no
repository URL) is not the own one. `githubRepoSlug` moves here from
`lib/platform-adapter.mjs`, which already imports this file and exports it on.

### D2. The renumbered intake (`spec-amend.mjs`)

`restamp` gets one more source of renames it may reverse: a bare slug in `links`.
The numbered name is taken from the document file under `docs/` with that slug,
never from the text of the spec. As before the cause is proven only when reversing
exactly these renames gives the stored `frozen_sha256` again. A change beside the
rename, or a number that is not the one of the document, keeps the contract lane.

### D3. The base of the audit part (`nothing-left-behind.mjs`)

- Without `--base-ref` the base comes from `rideBase`: the recorded one, the default branch of the remote (`origin/HEAD`), `main`. The files part already uses it.
- When the base already contains HEAD, the audit is not scoped and one NOTE says so, as it is when HEAD is on the base branch. The check then sees more than before.
- The section "Stranded intakes" joins the sections that are not listed as findings.

### D4. One document as intake and spec (`validation-outcome-check.mjs`)

The same path twice is accepted only when the scope itself names one document as
intake and as spec and that document declares `ceremony_level: 0`. All other
checks of both sources stay.

### D5. `none` before a list (`follow-ups.mjs`)

When the text behind the inline label opens with `none`, a list below it is not
taken as the content of the label.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification |
|---|---|---|
| point 1 | Spec-AC-01 | TEST-9701, TEST-9702 |
| point 2 | Spec-AC-02, Spec-AC-03 | TEST-9703, TEST-9704 |
| point 3 | Spec-AC-04 | TEST-9705 |
| point 4 | Spec-AC-05 | TEST-9706 |
| point 5 | Spec-AC-06 | TEST-9707 |
| point 6 | Spec-AC-07 | TEST-9708, TEST-9709 |
| point 7 | Spec-AC-08 | TEST-9710 |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN an open pull request has the pushed branch and the pushed repository as its head THEN the shared page check SHALL name it and not count it, and SHALL still exit 1 for every other open pull request that touches the same shared page. | done | TEST-9701, TEST-9702 green; docs/ai/reports/VALIDATION-20261227T105416Z-pr-false-stops.md | — | — |
| Spec-AC-02 | WHEN reversing the exact rename of a document that the spec links by slug gives the stored hash THEN `restamp` SHALL record a measurement that owes no signature. | done | TEST-9703 green; docs/ai/reports/VALIDATION-20261227T105416Z-pr-false-stops.md | — | — |
| Spec-AC-03 | WHEN anything else changed beside the rename, or the text has a number the document does not have, or the document is not linked, THEN `restamp` SHALL record a contract amendment that owes a signature. | done | TEST-9704 green; docs/ai/reports/VALIDATION-20261227T105416Z-pr-false-stops.md | — | — |
| Spec-AC-04 | WHEN no base is recorded THEN the audit part SHALL compare with the default branch of the remote, and with `main` only without one; a finding in a document the branch changed SHALL still block. | done | TEST-9705 green; docs/ai/reports/VALIDATION-20261227T105416Z-pr-false-stops.md | — | — |
| Spec-AC-05 | WHEN the base already contains HEAD THEN every audit finding SHALL block and one NOTE SHALL say why. | done | TEST-9706 green; docs/ai/reports/VALIDATION-20261227T105416Z-pr-false-stops.md | — | — |
| Spec-AC-06 | Entries of the section Stranded intakes SHALL not be listed as audit findings; the real findings beside them SHALL. | done | TEST-9707 green; docs/ai/reports/VALIDATION-20261227T105416Z-pr-false-stops.md | — | — |
| Spec-AC-07 | A report SHALL be admissible with one document as intake and spec only when the scope names that document as both and it declares ceremony level 0. | done | TEST-9708, TEST-9709 green; docs/ai/reports/VALIDATION-20261227T105416Z-pr-false-stops.md | — | — |
| Spec-AC-08 | WHEN the inline closure label is followed by `none` THEN a list below it SHALL claim nothing; the same label without `none` SHALL still claim its list. | done | TEST-9710 green; docs/ai/reports/VALIDATION-20261227T105416Z-pr-false-stops.md | — | — |

## Implementation plan

- Changed: `.aai/scripts/pr-platform.mjs`, `.aai/scripts/lib/platform-adapter.mjs`, `.aai/scripts/spec-amend.mjs`, `.aai/scripts/nothing-left-behind.mjs`, `.aai/scripts/lib/ride-start.mjs` (one comment), `.aai/scripts/validation-outcome-check.mjs`, `.aai/scripts/follow-ups.mjs`.
- Tests: `tests/skills/test-aai-pr-platform.sh`, `tests/skills/test-aai-spec-amend.sh`, `tests/skills/test-aai-golden-flow.sh`, `tests/skills/test-aai-outcome-backcheck.sh`, `tests/skills/test-aai-follow-ups.sh`.
- Companions: `docs/product/ride-completion.md`, `CHANGELOG.md`, the generated pages and the ledgers.

Seams: `spec-freeze.mjs` writes the hash that `restamp` recomputes (TEST-9703 runs
both), `docs-audit.mjs` prints the sections the gate reads (TEST-9707 runs the real
audit), `state.mjs` writes the scope the outcome check reads (TEST-9708).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-9701 | Spec-AC-01 | integration | tests/skills/test-aai-pr-platform.sh | The own open pull request is named and the check exits 0, also with a separate push URL. | sed:s/const own = ownHead\(opts\);/const own = null;/ in .aai/scripts/pr-platform.mjs forgets the own one | green |
| TEST-9702 | Spec-AC-01 | integration | tests/skills/test-aai-pr-platform.sh | Another branch, the same branch in a fork or in another repository, a deleted head repository, another case of the name and a detached HEAD still stop. | sed:s/\.toLowerCase\(\) === own\.repo/ !== own.repo + own.repo/ in .aai/scripts/pr-platform.mjs ignores the repository | green |
| TEST-9703 | Spec-AC-02 | integration | tests/skills/test-aai-spec-amend.sh | An intake linked by slug, cited by name or by path, with and without a renumbered self-reference, and one linked in a list, is proven. | sed:s/for \(const \[prefix, number, slug\] of linked\) add\(prefix, number, slug\);// in .aai/scripts/spec-amend.mjs drops the source | green |
| TEST-9704 | Spec-AC-03 | integration | tests/skills/test-aai-spec-amend.sh | A changed requirement beside the rename, a number no document has and an unlinked document owe a signature. | sed:s/if \(contractHash\(text\) === computed\.fromHash\)/if (true)/ in .aai/scripts/spec-amend.mjs drops the comparison | green |
| TEST-9705 | Spec-AC-04 | integration | tests/skills/test-aai-golden-flow.sh | With another default branch its findings are outside the diff, the finding of the branch blocks, and so does everything on that branch or without any base. | sed:s/ : rideBase\(root\);/ : rideBase(root, 'main');/ in .aai/scripts/nothing-left-behind.mjs always takes main | green |
| TEST-9706 | Spec-AC-05 | integration | tests/skills/test-aai-golden-flow.sh | With HEAD in the base, on a branch, detached, behind it and with --base-ref, the committed finding of the branch blocks; with one more commit the audit is scoped again. | sed:s/'--is-ancestor', 'HEAD', base\.ref\], root\)\.code === 0/'--is-ancestor', 'HEAD', base.ref], root).code === 9/ in .aai/scripts/nothing-left-behind.mjs drops the condition | green |
| TEST-9707 | Spec-AC-06 | integration | tests/skills/test-aai-golden-flow.sh | The stranded intake of a real audit is not listed, the false-open document beside it is. | sed:s/Stranded intakes.Outside/Outside/ in .aai/scripts/nothing-left-behind.mjs forgets the section | green |
| TEST-9708 | Spec-AC-07 | integration | tests/skills/test-aai-outcome-backcheck.sh | A level 0 document is admissible as both sources, bound by the flags and by STATE. | sed:s/if \(repeated && !oneDocument\)/if (repeated)/ in .aai/scripts/validation-outcome-check.mjs refuses every repetition | green |
| TEST-9709 | Spec-AC-07 | integration | tests/skills/test-aai-outcome-backcheck.sh | The same report is refused at level 1, 2 and without a level, for a scope with a spec of its own, and after a change of the document. | sed:s/binding\.intake === binding\.spec && isLevelZero\(sourceFile\)/true/ in .aai/scripts/validation-outcome-check.mjs accepts every repetition | green |
| TEST-9710 | Spec-AC-08 | integration | tests/skills/test-aai-follow-ups.sh | `none` before a blank line and a list claims nothing; the list of a later label without it is still a claim that fails --strict. | sed:s/ && !opensWithNoneSentinel\(after\)// in .aai/scripts/follow-ups.mjs drops the condition | green |

Residual risks: the head repository is compared by owner and name; the host is the
one `gh` answers for. A project whose recorded base is `main` although it has no
such branch still blocks, because a recorded base wins.

## Verification

- Each fix has a test that exits non-zero on origin/main and 0 after it.
- `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Selected and CORE suites each round; one full sweep before the close: `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 AAI_TEST_PARALLEL=3 bash tests/skills/test-framework.sh`.

## Evidence contract

Per test: command, exit code, the red and green output and the mutation record
under `docs/ai/tdd/spec-pr-false-stops/`; one independent validation report and one
code review over the inline review scope.

# Code review, round 3: tests-audit-misses-empty-tests

```yaml
review:
  scope: 311e3dcf166ab0311d5209df9c4662f2cff4419c..0ce793d7956efe840b512b814b02dbdf5e39f03a
  spec: docs/specs/SPEC-0401-spec-tests-audit-misses-empty-tests.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs:322 and :348-368; TEST-9451 rerun rc 0, reddens without the inert-line, redefinition or caller guard" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs:327-341; TEST-9452 rerun rc 0, reddens when the regions are ignored" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/tests-audit-core.mjs:803; TEST-9453 rerun rc 0; the report over the head prints 3066 of 4106" }
      - { ac: Spec-AC-04, call: compliant, citation: "seven definitions and calls removed; TEST-9454 rerun rc 0; the engine lists exactly these seven over the base suites and none over the head" }
      - { ac: Spec-AC-05, call: compliant, citation: "sweep test-20261224-132346 at 0ce793d7, rc 0, 155 PASS, 1 SKIP, 0 FAIL (validation round 5); TEST-487 rerun rc 0" }
      - { ac: confirmed-scope, call: compliant, citation: "all 20 changed paths mapped, none unannounced; the two NOTE lines of D7 are a disclosed, unsigned amendment" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/product/tests-audit.md, line: 110,
          issue: "NB-6 (P2, new): the product doc and the changelog promise a NOTE for every suite that the rule could not judge, but there is none when the opener is << and a plain word in a message or comment",
          failure_scenario: "a suite with the comment '# see the text after a << or an open quote' before an empty test: the test is missing from the findings, from every NOTE and from the total of shell test functions" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/tests-audit-core.mjs, line: 330,
          issue: "NB-4 (P3, open from round 1): a fixture function can be reported in two spellings the spec does not name",
          failure_scenario: "cat > a.sh << backslash, delimiter on the next line; or a quoted quote inside a parameter expansion before a single-quoted fixture text" }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-test-canon.sh, line: 1949,
          issue: "NB-5 (P3, open from round 2): no fixture calls a test inside backticks, so the backtick part of the caller guard has no proof",
          failure_scenario: "drop the backtick from the caller guard in uncheckedLines: TEST-9451 to TEST-9453 stay green, and a test whose output a backtick call checks would be reported as never-failing" }
  cannot_verify:
    - { claim: "the changed suites pass on the Linux CI runner", closes_with: "a green CI run at the final head" }
    - { claim: "the mutation evidence travels with the change", closes_with: "a replay by whoever holds docs/ai/tdd; the records are gitignored" }
    - { claim: "the owner accepts D7", closes_with: "a sign-off on fu-amend-tests-audit-misses-empty-tests" }
  overall: pass
```

security_relevant: false

- Reviewer model: claude-opus-5-6, the same model as the implementer. This review is independent in context but not in model. Validation ran on claude-sonnet-5-5.
- Preflight: `worktree.user_decision` is `worktree` for this ride. HEAD of the publication checkout is 0ce793d7. Its only uncommitted changes are one appended line each in `docs/ai/EVENTS.jsonl` and `docs/ai/tests/test-runs.jsonl`, outside the range.
- All probes ran in scratch copies. I ran no sweep. The dispatch held no coaching.

## Findings of the earlier rounds

| Finding | State | Evidence observed in this round |
|---|---|---|
| Review NB-1 (P2): seven cases of TEST-9451 could not fail | fixed | Without the redefinition guard TEST-9451 names test_517; without the caller guard it names test_518. |
| Review NB-2 (P3): one misread `<<` ends the judging of a file, unsaid | fixed for shifts, not for words | After `1 << 28` the report now names the file and the number of tests. After `<<` and a word it says nothing: see NB-6. |
| Review NB-3 (P3): the quote count over heredoc text had no test | fixed | The delta does not touch the fixture or the code. TEST-9452 passes. Round 2 saw it fail without the early return; I did not repeat that edit. |
| Review NB-4 (P3): two more spellings report a fixture function | open, accepted | The split opener is still reported in a probe. The report over this repository has no never-failing finding. |
| Review NB-5 (P3): the backtick guard has no test | open, accepted | The edit still leaves TEST-9451 to TEST-9453 green. A probe shows that the engine leaves such a test out and names it in the NOTE. |
| Validation round 4 B1: 26 false orphans | fixed | The report over the head says `Orphan: 0`; over 5cf99cd4 it says 26. With the old phrase put back, TEST-9454 fails and names the 26 tests. |

## Verdict 1: spec_compliance pass

The citations are in the block above.

Deviations from the frozen spec:
1. D7 was added after the freeze. It is recorded as an unsigned contract amendment and tracked by `fu-amend-tests-audit-misses-empty-tests` (open). The "Behaviour changes" list of the confirmed scope does not name the two NOTE lines.
2. D7 says that the report names "every file in which a shell test function starts in a D2 region". The code does not do this in the case of NB-6. No acceptance criterion states D7, so no row fails.
3. D1 says that the log helpers and `echo` come "with arguments"; the code also accepts them bare. Such a test cannot fail either.

Scope map:
- Will do 1 and 2: `.aai/scripts/lib/tests-audit-core.mjs`, `tests/skills/test-aai-test-canon.sh`.
- Will do 3: `tests/skills/test-aai-close-work-item.sh`, `tests/skills/test-aai-release.sh`.
- Behaviour changes, disclosed: `docs/product/tests-audit.md`, `CHANGELOG.md`.
- Support for all items: the intake, the spec, the two earlier review reports, and the generated or ledger files `docs/INDEX.md`, `docs/USER_GUIDE.md`, `docs/ai/EVENTS.jsonl`, `docs/ai/METRICS.jsonl`, `docs/ai/decisions.jsonl`, `docs/ai/tests/test-runs.jsonl`, `docs/ai/factory-report*` and `docs/ai/overview*`. The four ledgers keep the base as an exact prefix. A new run of the index and user guide generators changes nothing.
- Won't do: nothing in the range touches it.

## Verdict 2: code_quality pass

No BLOCKING finding. The delta adds the two NOTE lines, their fixtures in TEST-9453 and the orphan check in TEST-9454. Nine edits of the new note logic turn TEST-9453 red. One does not: without the `n &&` condition nothing changes, because only a body without any command could show it, and Bash refuses such a body.

### NB-6 (P2): some left-out tests are in no NOTE, and the doc says that they are

`docs/product/tests-audit.md:110`, `CHANGELOG.md:36`, cause in `.aai/scripts/lib/tests-audit-core.mjs:135` and `:352`.

The product doc says that a `<<` "inside a message" ends the judging of its file, and that a NOTE "names each such file and how many of its tests were not judged". This holds for `1 << 28`. It does not hold when a word follows, as in `cat <<USAGE` or `a << or`. `stripHeredocs` then blanks the rest of the file before the functions are read. The later tests are in no list, so the new NOTE cannot count them, and the total in the digest is too small.

| Probe suite, each with one empty test after the line | Finding | NOTE | In the total |
|---|---|---|---|
| `node -e "1 << 28"` | none | yes, 1 of 1 | yes |
| message `"usage: cat <<USAGE"` | none | no | no |
| comment `# see the text after a << or an open quote` | none | no | no |

A second shape is smaller: an empty test whose own message holds `1 << 28`. It starts before the region, so it is not counted. If no test follows, its file is not named.

This happened in this ride. At 5cf99cd4 the report gave 4104 functions, and 4106 at the head: two tests of the canon suite were gone without a NOTE. The 26 orphans were the only sign. In the comment probe there is no orphan either, because the earlier test is called before the comment.

No suite at the head has this problem: no heredoc runs to the end of its file, and no called test is lost. So the current report is right; the promise is not. Before the D7 commit the doc said that a suite can be left out "without a word in the report", which was true for this case.

Proposed disposition:
- (a) Correct the sentences in the product doc and the changelog in this branch. For example: "After a `<<` with a word the rest of the file is not read at all; the report does not name those tests."
- (b) Promote the code part to a follow-up (suggested: `fu-tests-audit-unread-rest-of-file`): when `stripHeredocs` reaches the end of a file inside a heredoc, add a NOTE with the file and the line. No file triggers it today, so it adds no noise.
- Doing the code part now instead of the text is also fine. It needs a fixture in TEST-9453.

### NB-4 (P3): two more spellings report a fixture function

`.aai/scripts/lib/tests-audit-core.mjs:330`. Unchanged.

Proposed disposition: (d).
accepted residual: no observed bite, and the tool never edits a function.

### NB-5 (P3): the backtick part of the caller guard has no test

`tests/skills/test-aai-test-canon.sh:1949`. Unchanged.

Proposed disposition: (d).
accepted residual: an unexercised edge with no observed bite; one fixture line can close it when the file is next edited.

## Verdict 3: cannot_verify

- The changed suites on the Linux CI runner. All evidence I saw is from macOS, and the dispatch forbids GitHub calls. A green CI run at the final head closes it.
- The mutation evidence outside this machine. The records are gitignored. I replayed them here: 5 of 5 still redden.
- Whether the owner accepts D7. The amendment is unsigned.

## Commands

| Command | Result |
|---|---|
| `test-aai-test-canon.sh` with test_9401, test_9406, test_9451, test_9452, test_9453 and test_9454, one at a time | exit 0 each |
| `test-aai-hygiene-pack.sh test_129_mutation_gate_suite_registration` | exit 0 |
| 15 edits of the engine, each with TEST-9451 to TEST-9453 | 13 caught, 2 not (NB-5 and the `n &&` condition) |
| the old NOTE phrase put back, TEST-9454 | exit 1, 26 orphans named |
| `mutation-run.mjs --replay --spec <spec>` with the local records | 5 of 5 redden |
| `tests-audit.mjs` over the head, over 5cf99cd4 (its own engine), and over the base suites (head engine) | orphan 0, 26, 0; never-failing 0, 0, 7 |
| `spec-lint.mjs --path <spec>`, `docs-audit.mjs --gate SPEC-0401`, `spec-amend.mjs list --strict` | exit 0 each |

## Next steps

1. Correct the two sentences of NB-6, or add the NOTE in the engine, and file the follow-up for the part that is left.
2. Record the dispositions of NB-4, NB-5 and NB-6 in the `code_review` notes.
3. Read the CI result at the final head.

# Code Review — open-work-age (CHANGE-0291 / spec-open-work-age)

- Reviewer model: claude-opus-5-5 (independent subagent; implementer claude-opus-5-5 in another context)
- Scope: `git diff 82c23bc2...0508b2ee`, without the files the origin/main merge brought in
- spec_compliance: PASS
- code_quality: PASS (0 BLOCKING, 7 NON-BLOCKING)

## spec_compliance

| AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | lib/doc-age.mjs: a rename carries the first date; TEST-7800 |
| Spec-AC-02 | compliant | lib/doc-age.mjs `earliest(doneAt, mergedAt)`; TEST-7801 |
| Spec-AC-03 | compliant | open for counts to `headDate`, never the wall clock; TEST-7802 |
| Spec-AC-04 | compliant | shallow, non-git and no-HEAD cases degrade with a NOTE; TEST-7803 |
| Spec-AC-05 | compliant | the age section goes to `auditLines` only; TEST-7804 |
| Spec-AC-06 | compliant | appendCreationEvent plus the guard in lib/intake-doc.mjs; TEST-7805 |
| Spec-AC-07 | compliant | metrics-flush.mjs lead_time; TEST-7806 |
| confirmed scope | compliant | every changed path maps to Will do 1, 2 or 3, or is a ride record |

## code_quality findings (all NON-BLOCKING)

1. A base EVENTS file without a final newline fuses the appended creation event onto its last line (intake-doc-submit.mjs appendCreationEvent). **Fixed in round 1.**
2. The guard dropped blank lines (`.filter(Boolean)`) and accepted any `ts`. **Fixed:** the guard now takes exactly one LF-terminated non-empty line with an ISO UTC `ts`. Tests added for blank line, CRLF, missing final newline and forged ts.
3. `-G^status: done` matched a body line, such as a fenced example. **Fixed:** each candidate commit's blob is read through one `git cat-file --batch`, and only a frontmatter `status: done` counts. Fixture age-c added to TEST-7801.
4. A PR URL of another repository resolved to this repository's PR number. **Fixed:** a URL counts only when its owner/repo path equals the origin remote's. Fixture age-c added to TEST-7801.
5. Results depended on git config (`diff.renames`, `core.quotePath`). **Fixed:** `-M` on the done query and `-c core.quotePath=false` on every doc-age git call.
6. A reopened document keeps its first done date. **Not changed:** this is the residual risk the spec already declares.
7. No tests for `Merge pull request #n` subjects, Revert skipping, or add/delete/re-add. Behaviour was correct in the reviewer's probes. **Left as a gap.**

## cannot_verify

- Real GitHub squash and merge subjects, and the EVENTS end-of-file conflict when two PRs append.
- Downstream projects where docs/ai/EVENTS.jsonl is gitignored: the intake commit cannot carry the event there (staging checks `check-ignore`).
- Windows timing of the history read added to every pre-commit `generate-docs-index` run (about 250 ms here).

```yaml
review:
  scope: git show 30a79269 (code + tests only; regenerated pages, INDEX, test-runs, round-1 report skipped)
  spec: docs/specs/SPEC-DRAFT-spec-open-work-age.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "unchanged by 30a79269 except -c core.quotePath=false; created map identical on the real repo" }
      - { ac: Spec-AC-02, call: compliant, citation: "lib/doc-age.mjs firstDoneDates + prNumberHere; TEST-7801 age-a/age-b/age-c green" }
      - { ac: Spec-AC-03, call: compliant, citation: "unchanged" }
      - { ac: Spec-AC-04, call: compliant, citation: "cat-file failure is inside readDocHistory try -> unavailable note" }
      - { ac: Spec-AC-05, call: compliant, citation: "unchanged" }
      - { ac: Spec-AC-06, call: compliant, citation: "intake-doc-submit.mjs:137-138, lib/intake-doc.mjs:27-31; TEST-7805 4/4 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "unchanged" }
      - { ac: confirmed-scope, call: compliant, citation: "the 4 code/test paths map to Will do 1 and 2" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-DRAFT-spec-open-work-age.md, line: 93, issue: "D1 still says three git commands and quotes the old -G query; the code now runs cat-file --batch and remote get-url, adds -M/%H, counts only a frontmatter status: done and only origin PR URLs", failure_scenario: "a reader of the frozen spec expects a body status: done or a foreign-repo PR URL to count; the code says no" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/doc-age.mjs, line: 72, issue: "originRepo keeps an ssh port in the path", failure_scenario: "origin ssh://git@github.com:22/acme/project.git -> repo '22/acme/project'; no PR URL ever matches" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/doc-age.mjs, line: 173, issue: "URL host is not compared, only owner/repo path; and a fork checkout (origin = fork) never counts upstream PR URLs", failure_scenario: "https://gitlab.com/acme/project/pull/13 counts for a github acme/project origin; in a fork clone links.pr URLs to upstream are dropped and realized falls back to the done commit" }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-overview.sh, line: 1307, issue: "round-1 finding 5 (core.quotePath, -M) has no pinning fixture", failure_scenario: "dropping -c core.quotePath=false leaves every suite green while a non-ASCII document gets no age" }
  cannot_verify:
    - { claim: "cat-file --batch memory on very large doc histories (13.4 MiB of candidate blobs here; maxBuffer 256 MiB)", closes_with: "a measurement on the largest downstream repo" }
    - { claim: "round-1 cannot_verify items carry over unchanged", closes_with: "see round-1 report" }
  overall: pass
```

Reviewer: claude-opus-5-5. Round 2 of the open-work-age review.

All five round-1 fixes close their findings. Probes: a scratch repo with paths containing spaces, non-ASCII names, a 6 KB multibyte body, a deleted done file (the "missing" header), a rename that also set done, and a reopen. All parsed correctly. The doneAt map on this repository is identical before and after (841 entries), at the same runtime (about 2.0 s). The append-event ts (`nowIso`, which drops milliseconds) matches the guard regex. Mutations, each run on a scratch copy: removing the newline fix, the origin check, the frontmatter check, or the ts check each turns its new case red.

## Orchestrator disposition (2026-12-14)

- 1 (stale D1): amended as additive-with-disclosure (measurement class) on the spec ledger.
- 2 (ssh port): fixed; the fixture origin is now `ssh://git@github.com:22/acme/project.git`.
- 3 (host not compared, fork upstream): host is compared now; fork/upstream URLs are a declared residual risk in the spec.
- 4 (no pin for quotePath): non-ASCII fixture age-d added to TEST-7800; RED without core.quotePath=false.

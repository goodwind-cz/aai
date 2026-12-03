```yaml
review:
  scope: PR 617 with the CI and review fixes
  spec: docs/specs/SPEC-0335-spec-intake-project-rules.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "Intake TEST-010/011/012"}
      - { ac: Spec-AC-02, call: compliant, citation: "Intake TEST-002/003/012"}
      - { ac: Spec-AC-03, call: compliant, citation: "Intake TEST-004/005/006/102/103 and crash-check TEST-001/002"}
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Native GUI rendering and model interpretation across every intake type", closes_with: "End-to-end client smoke tests for the remaining types" }
  overall: pass
```

# PR 617 CI and review follow-up

security_relevant: false

Spec-AC-01 through Spec-AC-03 passed independent review. Form intake ignores
bare retired section headings, including valid indentation and closing hash
markers. An active rule in a later section is applied with its citation.
A genuine conflict still produces the common chat and panel menu.
The integration suite preserves the original Planning handoff and crash recovery.

- The original review finding and the equivalent Markdown headings both failed
  TEST-012 before the corresponding fixes. TEST-012 now passes.
  [Review thread](https://github.com/goodwind-cz/aai/pull/617#discussion_r4778030004)
- The intake router names the documented numbering fallback. TEST-010 failed
  first, then all 37 document-numbering arms passed. Repo-tripwire TEST-006
  and its full suite passed.
- TEST-2923 accounts for the shared intake policy bytes outside the prompt
  glob. The fallback reference adds 25 bytes to the ledger. TEST-2923 and
  the full prompt-diet suite passed.
  [Original failing CI run](https://github.com/goodwind-cz/aai/actions/runs/47001235512)

The release dry-run replayed the same two failing suites before and after
the changelog rollup. The aggregate check reported the underlying failures.

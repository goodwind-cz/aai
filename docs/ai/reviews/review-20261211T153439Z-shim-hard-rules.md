# Code review: shim-hard-rules

```yaml
review:
  scope: "git diff origin/main...HEAD (branch change/shim-hard-rules), first round on commit 96d3bb64, remediation in the amended commit"
  spec: docs/specs/SPEC-0367-spec-shim-hard-rules.md
  reviewer: independent sub-agent (no implementation context), read-only
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "aai-sync.mjs applyHardRules NOTE, stepRootShims shimDiffersOutsideRegion; TEST-6640; reviewer diffed origin/main vs branch sync on identical targets without the file: stdout and trees identical; aai-sync.test.mjs parity 0 fail" }
      - { ac: Spec-AC-02, call: compliant, citation: "insertHardRulesRegion; TEST-6641 (region at title+2, rest equals source, exactly one HARD-RULES line per shim)" }
      - { ac: Spec-AC-03, call: compliant, citation: "stepCopilot strips the region before the local-change test and the override extraction; TEST-6642 incl. the upgrade case added in round 1" }
      - { ac: Spec-AC-04, call: compliant, citation: "loadHardRules, runSteps refusal before the first write; TEST-6643 (cap, marker, NUL, non-UTF-8, symlink, empty NOTE, snapshot unchanged)" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-6644" }
      - { ac: Spec-AC-06, call: compliant, citation: "TEST-6645 (title, frontmatter, no title, CRLF, no final LF, two regions, unterminated START, UTF-8, idempotent)" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/AGENTS.md Project hard rules section, .aai/SUBAGENT_PROTOCOL.md paragraph; TEST-6646" }
  code_quality:
    verdict: pass
    findings:
      - { rank: BLOCKING, status: fixed, file: .aai/scripts/aai-sync.mjs, issue: "The Copilot override extraction strip was untested: reverting it kept all cases green, and on the upgrade path (previous shipped shim plus region, newer source) the old shim with the region leaked into copilot-instructions.project.md.", fix: "TEST-6642 upgrade case; the reverted line now fails it (checked by hand)." }
      - { rank: NON-BLOCKING, status: fixed, issue: "loadHardRules read the whole file before the cap check", fix: "lstat size checked first" }
      - { rank: NON-BLOCKING, status: fixed, issue: "an unreadable file gave an internal error", fix: "refused with 'cannot be read (...)'; nothing was written" }
      - { rank: NON-BLOCKING, status: fixed, issue: "a NUL byte was reported as not UTF-8", fix: "own message 'holds a NUL byte'" }
      - { rank: NON-BLOCKING, status: fixed, issue: "literal U+FEFF in a regex (module must be ASCII, TEST-4001)", fix: "\\uFEFF escape" }
      - { rank: NON-BLOCKING, status: fixed, issue: "CHANGELOG migration note wrong for hand-pasted Copilot text (kept as a project override)", fix: "CHANGELOG and product doc say to delete it from the override file and region" }
      - { rank: NON-BLOCKING, status: disclosed, issue: "sync-harness-skills.mjs run in a project does not know the region", fix: "product doc Limits names it" }
      - { rank: NON-BLOCKING, status: accepted, issue: "a START without END in a Copilot target moves into the overrides", fix: "none; edge case, the spec leaves an unterminated START alone" }
      - { rank: NON-BLOCKING, status: fixed, issue: "wording drift (block vs file text, 'at the top' vs after the title)", fix: "SUBAGENT_PROTOCOL and AGENTS.md aligned" }
  cannot_verify:
    - whether a given harness re-injects its shim after compaction
    - Windows and PowerShell beyond the CI matrix
```

# Code review: core-install-script-skills-and-prompt-flag (round 1)

Scope: the uncommitted change on branch fix/core-install-script-skills-and-prompt-flag against base cd306fc5 (`git diff` plus the untracked spec).
Spec: docs/specs/SPEC-0425-spec-core-install-script-skills-and-prompt-flag.md (ceremony level 2). Intake: ISSUE-0187.

```yaml
review:
  scope: "git diff cd306fc5 (working tree) + untracked spec"
  spec: docs/specs/SPEC-0425-spec-core-install-script-skills-and-prompt-flag.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/aai-sync.mjs:788-835 (neededFile, planUnavailable); TEST-9960; scratch core sync after an extended sync removed both skills in all four trees and dropped their rows from SKILLS.md and the codex/gemini lists" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/aai-sync.mjs:802-812 (isShippedScriptWrapper), removeUnavailable; TEST-9961; scratch run: symlinked skill dir and symlinked SKILL.md stayed and were named PRESERVE" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-9962; git grep of the flag over live trees finds only a test-fixture JSON (historical before/after text)" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/routine-emit.mjs agentCliInvocation; TEST-9963; emitted gemini linux/windows and generic runners inspected" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to Will do 1 (sync, profiles comment, tests, parity allowlist, SPEC-0035/0310 amendments, product docs, CHANGELOG) or Will do 2 (routine-emit, skills-catalog, AGENTS, SUBAGENT_PROTOCOL, SKILLS.md, SPEC-0263 amendment, USER_GUIDE, issues-skill); ledgers and evidence are generated" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/routine-emit.mjs, line: 529, issue: "generic runner line `cat file | <agent-cli>  # ...` is not valid PowerShell (the `<` token after a pipe is a parse error), as the old `<agent-cli> --prompt-file` line also was", failure_scenario: "a user pastes the generic Windows emission unchanged into pwsh and gets a parse error instead of a clear placeholder; it is a template to adapt, and not a regression" }
  cannot_verify:
    - { claim: "gemini reads the whole prompt from piped stdin and runs headless when signed in", closes_with: "one signed-in run of the emitted runner on a real Gemini CLI install (the stub only proves what the CLI receives)" }
    - { claim: "the shared sync module on Windows (PowerShell launcher) behaves as on macOS", closes_with: "the hosted Windows CI job" }
    - { claim: "Linux (GNU) behavior of the new suites", closes_with: "the Ubuntu CI run" }
  overall: pass
```

## What I checked by running

- The two historical wrapper hashes in `SHIPPED_SCRIPT_WRAPPERS` are the only earlier texts in git history for all eight files (history of the four trees per skill hashed with line ends removed: one earlier text per skill, the same in every tree; the current texts are the source ones). So no shipped text is missed, and a miss would only leave a copy, never delete one.
- A scratch target synced extended, then with a symlinked skill directory and a symlinked SKILL.md planted, then synced core: both symlinked entries were preserved and named, the other six copies pruned, the three lists consistent, exit 0. The extended sync gave 44 skills.
- All 44 wrappers classified: the only wrappers that run a script instead of reading a prompt are the two named; both scripts are in the extended list only (PROFILES.yaml lines 426 and 428).
- Emitted gemini runner for linux and windows, and the generic one, read as text; the stub-run TEST-9963 passes.
- `spec-amend list --strict` exits 0. The full sweep log shows 157 passed, 1 skipped (a Hermes suite, exit 42), 0 failed.

## Notes

- The deletion path is conservative: only a regular directory with exactly one entry, a regular SKILL.md, and a whole-text hash match is removed. Trailing-whitespace edits count as the project's and stay.
- Frozen specs SPEC-0263 and SPEC-0310 changed their `frozen_sha256` with the amendment; consistent with the additive-amendment convention, and the strict amend list is clean.
- NON-BLOCKING disposition: accepted residual: the generic Windows line is a pre-existing template placeholder, P3, no bite, no false record (the CHANGELOG does not claim it runs).

Next steps: none blocking; orchestrator may record the verdict.

security_relevant: true

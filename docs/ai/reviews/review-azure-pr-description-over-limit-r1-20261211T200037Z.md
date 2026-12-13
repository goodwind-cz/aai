# Code review — azure-pr-description-over-limit, round 1

- Scope: f32ab4cd..a4841a25 (branch fix/azure-pr-description-limit)
- Reviewer: claude-opus-5-5, fresh context (independent subagent), canonical SKILL_CODE_REVIEW prompt (hash a3d5b9394972)
- spec_compliance: pass (Spec-AC-01..09 compliant)
- code_quality: FAIL
- overall: FAIL

## Findings

- BLOCKING B1 (.aai/scripts/lib/platform-adapter.mjs splitBody/fitPrBody): a `no-notes:` line inside a movable section moved out of the description with it, contrary to D3; the release-notes gate (release-finish.mjs reads the PR body) would then refuse the release. [Remediation note, added at daf0685b by the implementer, not reviewer text] Fixed: the line is kept just before the pointer and left out of the overflow; TEST-6742 asserts it (RED: docs/ai/tdd/azure-pr-description-over-limit/red-6742-nonotes.log).
- NON-BLOCKING NB1 (.aai/scripts/platform.mjs): a relative `--body-file` was read from the caller's directory but sent by gh from the repository root. [Remediation note, added at daf0685b by the implementer, not reviewer text] Fixed: resolved to an absolute path before fitting; TEST-6747 asserts it (RED: red-6747-relpath.log).
- NON-BLOCKING NB2: a failed final description write after a posted overflow printed no OVERFLOW line; a GitHub create with an unreadable PR number left `described` undefined. [Remediation note, added at daf0685b by the implementer, not reviewer text] Fixed: the OVERFLOW line prints before `pr_write_failed`; `described: false` is set.

## cannot_verify

- Live Azure UTF-16 count and threads payload (fu-azure-live-proof-on-adoption).
- GitHub 65536 count and gh pr comment URL output against a live host.
- Windows subprocess path of platform.mjs (TEST-6747 skips on win32).

security_relevant: false

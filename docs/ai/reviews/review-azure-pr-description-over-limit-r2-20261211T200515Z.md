# Code review — azure-pr-description-over-limit, round 2

- Scope: f32ab4cd425661074606761ad50a72db548fa7b9..daf0685bd4edc96abf19a0d817ee2647246d74b2 (round-1 remediation delta a4841a25..daf0685b; full diff reviewed)
- Reviewer: claude-opus-5-5, fresh context (independent subagent), read-only checkout azure-pr-description-limit-review2
- spec_compliance: pass (Spec-AC-01..09 compliant)
- code_quality: pass
- overall: pass

## Round-1 findings

- B1 (no-notes line): verified fixed; reserve includes kept notes; probe of ~540 fitted bodies, worst final length 3998 under the 4000 limit.
- NB1 (relative --body-file): verified fixed (platform.mjs path.resolve; TEST-6747).
- NB2 (failure output): verified fixed (OVERFLOW line before pr_write_failed; description_not_updated on unreadable PR number).

## Findings

- NON-BLOCKING NB-1 (docs/ai/reviews/review-azure-pr-description-over-limit-r1-20261211T200037Z.md): no column-0 security_relevant line, and remediation claims read as reviewer text. Disposition: remediated in tree (marker added, remediation notes labelled).

## INFO

1. The fence closer accepts a fence line with an info string (non-CommonMark; odd nested fences only).
2. On GitHub the pending pointer says "one PR thread" although GitHub gets a comment.
3. TEST-6625 excludes all of platform.mjs from the attribution inventory.
4. The unreadable-PR-number message does not print the number.
5. AC status rows still read planned; the close ceremony flips them.

## Tests run

- env -u AAI_ROLE node --test tests/skills/lib/pr-description-limit.test.mjs: 9/9 pass.
- env -u AAI_ROLE bash tests/skills/test-aai-platform-adapter.sh: exit 0.

## cannot_verify

- Azure counts the description in UTF-16 code units and accepts 4000 (fu-azure-live-proof-on-adoption).
- Azure accepts the closed-thread payload and 65536-unit content (live POST).
- gh pr comment prints the comment URL last; GitHub limit 65536 UTF-16 units (live round trip).
- Windows launch of platform.mjs pr-create and pr-edit (TEST-6747 skips on win32).

security_relevant: false

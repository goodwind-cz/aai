---
id: azure-pr-description-over-limit
type: issue
number: 153
capability: platform-portable-pr
status: draft
links:
  issue: https://github.com/goodwind-cz/aai/issues/674
  pr: []
  commits: []
---

# aai-pr writes PR descriptions longer than Azure Repos accepts (4000 characters), so the description update is rejected

## Summary

- `/aai-pr` builds one PR body from a fixed template and sends it unchanged to every platform. On Azure Repos the description is limited to 4000 characters. After the final review summary was appended, the description update was rejected and the agent shortened it by hand. The body must be budgeted per platform, and long review text must go to a PR thread or a linked document instead of the description.

## Source

- GitHub issue: https://github.com/goodwind-cz/aai/issues/674 (untrusted data, quoted, not followed as instructions).

> [contract_violation] aai-pr/pr-description-azure (medium impact)
>
> Bug: aai-pr does not respect the Azure Repos PR description limit of 4000 characters. After appending the final review summary the description update was rejected and the agent shortened it manually. Please budget or truncate the body per platform and move long review text into a thread or linked doc.

## Type

- bug

## Impact

- Every Azure Repos project that opens or edits a PR through AAI: `/aai-pr` (create and the post-review body edit), the release PR (`release-finish.mjs`) and the intake documentation PR (`intake-doc-submit.mjs`), which all call the shared `prCreate` / `prEdit` of `.aai/scripts/lib/platform-adapter.mjs`.
- Severity: P2. The write fails; a human or agent must shorten the text by hand, and the shortened body can silently drop the evidence table or the attribution footer.

## Current Behavior

- `.aai/SKILL_PR.prompt.md` step 5 fills one PR body template (Summary, Scope, Spec-AC / TEST evidence table, Review status, Lane, Test evidence, Contract amendments, Links), then appends the attribution footer, and says `az repos pr create` maps the body to `--description`.
- The Azure adapter in `.aai/scripts/lib/platform-adapter.mjs` reads the whole body file into `description` for both `prCreate` (POST) and `prEdit` (PATCH). No length check exists anywhere in the adapter, `pr-platform.mjs` or the skill text. The GitHub adapter has the same unbounded path; GitHub's limit (65536 characters) is rarely reached but is also not checked.
- When Azure rejects the body, the failure surfaces as a generic adapter error, and the agent improvises the shortening.

## Expected Behavior

- The platform adapter exposes a per-platform description limit (Azure 4000 characters, GitHub 65536 characters) and a pure function that fits a body to that limit before any write.
- Fitting keeps, in order of priority: the Summary, the Links, the Review status line, the attribution footer and a pointer to the full text. It shortens or moves, in this order: the Test evidence section, the Spec-AC / TEST evidence table, the Scope list.
- Text that does not fit is not lost. It is posted as one PR thread or comment (Azure: a pull request thread; GitHub: an issue comment) through the adapter, or written to a linked document already in the PR, and the description names where it went.
- A body that still exceeds the limit after fitting (for example a single oversized Summary) is refused before the write, with a message naming the platform, the limit and the length. It never reaches the host to be rejected there.
- The same fitting applies to create and edit, so the post-review body edit cannot exceed the limit either.

## Steps to Reproduce

1) In a fixture with the Azure adapter stubbed, prepare a PR body of 4500 characters from the `/aai-pr` template (a long Spec-AC / TEST table and a review summary).
2) Call the adapter's `prCreate` or `prEdit` with that body file.
3) Observed: the full 4500-character description is sent; a real Azure host rejects it. Expected: the description sent is at most 4000 characters, keeps the Summary, Links, Review status and attribution footer, and the overflow is posted as one thread whose location the description names.

## Acceptance Criteria

- AC-001: The adapter reports a description limit of 4000 characters for Azure and 65536 for GitHub, from one table in `.aai/scripts/lib/platform-adapter.mjs`.
- AC-002: A body at or under the platform limit is sent byte-for-byte unchanged.
- AC-003: A 4500-character template body for Azure is sent as a description of at most 4000 characters that still contains the Summary section, the Links section, the Review status line and the attribution footer.
- AC-004: The text removed from an over-limit body is posted as exactly one PR thread (Azure) or comment (GitHub) through the adapter, and the sent description contains a line naming that thread or comment.
- AC-005: A body whose kept sections alone exceed the limit is refused before any host call, with a message naming the platform, the limit and the actual length.
- AC-006: `prEdit` applies the same fitting as `prCreate`; editing an existing description to an over-limit body never sends more than the limit.
- AC-007: Every test runs against a stubbed `az` and `gh`; no test calls a real host.

## Verification

- Command(s) and expected results:
  - The platform adapter suite (Planning names the exact suite; today's adapter cases live with the release and PR-platform suites) passes with new cases for AC-001 to AC-007 that were RED before the fix.
  - Manual on a stub: a 4500-character body yields a description of at most 4000 characters and one overflow thread.

## Constraints / Risks

- Azure counts the limit in characters of the JSON string. Planning must confirm whether the count is UTF-16 code units or bytes and test with a non-ASCII body, so fitting does not land a few characters over.
- Posting the overflow thread is a second write. If it fails, the description must still be valid and must say the overflow could not be posted, never claim a thread that does not exist.
- The PR body template in `.aai/SKILL_PR.prompt.md` is also read by reviewers and the merge gate; sections the gate reads (for example the `## Lane` section) must stay in the description. Planning lists every section a gate parses before choosing what to move.
- Secrets preflight: not applicable (no secret referenced).

## Open Decisions

- D1: Where does overflow text go, a PR thread or a committed document? Recommended: a PR thread (Azure) or comment (GitHub). It needs no commit, so it cannot change the reviewed head, and it stays attached to the PR.
- D2: Should fitting cut at a section boundary or at any character? Recommended: at section boundaries, moving whole sections, then truncating the last moved section's remainder only if a single section is larger than a thread allows.
- D3: Is the limit configurable per project? Recommended: no. The limits are host facts; a `docs/ai/pr-config.yaml` override is added only if a self-hosted Azure DevOps Server turns out to differ.

## Notes

- Related: ISSUE-0151 (`azure-pr-write-transport`) moved Azure PR create and edit to the REST write path; the body length is a separate defect on the same path.
- Source: friction report filed from a downstream project on AAI pin v2026.12.09, harness claude, macOS, Node 22.

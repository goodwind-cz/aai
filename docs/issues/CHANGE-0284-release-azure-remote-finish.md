---
id: release-azure-remote-finish
type: change
number: 284
status: done
capability: release-command-finish
user_visible: true
created: 2026-12-04
updated: 2026-12-04
links:
  pr: []
  commits: []
---

# Finish aai-release on Azure DevOps

## Summary

Finish an approved release on Azure Repos through the normal `aai-release` entry point.

## Motivation / Business Value

[GitHub issue #623](https://github.com/goodwind-cz/aai/issues/623) reports that Azure DevOps downstreams still need manual release handling. Source report:

> [missing_or_invalid_artifact] aai-release/remote-finish (high impact)
>
> aai-release can finish a release only on GitHub; Azure DevOps projects need an adapter for the release PR, merge, tag and verification without hosted CI, and submodule pin reachability before tagging.

## Scope

Use the existing platform adapter, release confirmation, and recovery journal for Azure Repos. Preserve the GitHub workflow and local-only mode. Azure publication consists of a verified annotated Git tag.

## Affected Area

Release entry point, Azure Repos adapter, release finish, and release validation.

## Desired Behavior (To-Be)

Create and bind the Azure release PR, honor Azure branch policies, squash-merge the approved head, and tag the verified merge commit after proving the pinned submodule commits can be fetched from their configured remotes. Report the PR and verified tag.

## Acceptance Criteria

- AC-001: Azure dry-run describes the Azure release path with no writes. Confirmed execution creates or resumes one PR, validates the repository, base, and release head, and respects Azure merge policies without bypass.
- AC-002: Before creating or pushing a tag, verify remote availability of the submodule gitlinks in the merge commit, including relative URLs. An unavailable pin blocks tag creation with an actionable diagnostic.
- AC-003: Publish the annotated tag without overwriting an existing tag, verify that it peels to the approved merge commit, and resume safely after an interruption. Preserve GitHub and local-only behavior.

## Verification

Use an Azure adapter test harness and temporary Git remotes to prove policy refusal, exact-head binding, reachable and unavailable pins, tag verification, and retry behavior. Run existing GitHub and local release regression tests. Report the evidence boundary if live Azure publication cannot be exercised.

## Constraints / Risks

Azure branch policies remain authoritative. Do not consume a real release version or publish a test tag to an existing project. Follow the platform adapter boundary in SPEC-0282.

## Notes

Follows up on `fu-release-azure-remote-finish` from SPEC-0282. Human time in minutes: null (autopilot default).

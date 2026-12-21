---
id: pr-resume-identity
type: issue
number: 167
status: done
user_visible: true
capability: ride-status-and-resume
links:
  rfc: downstream-pr-ceremony-reliability
  pr:
    - TBD
  commits: []
---

# Verify pull request identity when resuming an interrupted ride

## Summary

RFC-0016 phase A1 shipped provider readiness in PR #434. PR #520 shipped the read-only ride probe and basic resume flow. The probe still looks up candidates by source branch alone. It can report the first number as the merge target without verifying the target branch or refusing multiple candidates.

## Type

Bug.

## Impact

A retry of an interrupted delivery can offer the wrong pull request when branches share a name or when a source branch has pull requests against multiple target branches. A pull request created immediately before an interruption also needs a verified read-back before its number can be recorded in the closed documents.

## Current behavior

The ride probe calls the provider's branch-dependency lookup and receives a list of numbers. A nonempty list means the pull request is found. If the branch is already pushed, the resume verdict uses the first number. The current pull request ceremony uses that lookup before deciding whether to create a PR.

## Expected behavior

Resolve the intended repository, source branch and target branch. Continue with exactly one matching pull request, or stop with a named reason when the lookup is ambiguous or unreadable. Resume a pushed branch without repeating completed writes. If the verified pull request exists and the closeout documents lack its number, use the existing writer to record it.

## Steps to reproduce

1. Use a disposable repository fixture and a provider stub with two open pull requests for one source branch against different targets.
2. Run the existing ride probe for that pushed source branch.
3. Observe that the probe reports both numbers and the resume verdict uses the first provider result.

## Verification

- Cover the interruption after push and before create with a hermetic fixture.
- Cover the interruption after create and before stamping with a hermetic fixture.
- Exercise GitHub and Azure lookup responses with unrelated, ambiguous and unreadable candidates and an uncertain create response. Assert that an unresolved read never authorizes a duplicate create or an incorrect stamp.
- Verify that generic mode keeps its current behavior and that the existing ride probe callers remain compatible.

## Confirmed Scope

Confirmed by: user in chat, 2026-12-21

### Will do

- Complete the pull request resumption slice of RFC-0016 phase A using the existing ride probe and closeout writer.
- Verify repository, source and target identity and handle ambiguity during resumption.
- Add focused regression evidence and update the ride status documentation and RFC with the resulting evidence.

### Won't do

- Change phases B through E, change merge policy, or install provider tooling.
- Create a pull request in a live Azure project for verification. Keep live adoption evidence tracked separately.

### Behaviour changes

- A resumable pull request must match the intended repository and both branches before it can be reused or stamped.
- An unresolved or ambiguous provider response stops resumption with a named reason.
- Resumption preserves completed push and closeout steps and records the verified PR number when needed.

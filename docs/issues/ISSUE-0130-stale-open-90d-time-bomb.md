---
id: stale-open-90d-time-bomb
type: issue
number: 130
status: done
links:
  pr: []
  commits: []
---

# Keep repository checks stable as backlog documents age or are deferred

## Summary

At the 90-day threshold, the live docs audit starts including stale drafts
in its triage verdict. Several repository tests interpret that verdict as a
regression even when the same commit passed the preceding day.
The administrative deferral in PR #602 then tripped the push-to-main
close gate, which required delivery evidence despite recorded deferrals.

## Type

- bug

## Impact

The skill-suite runs on main and PRs. A calendar transition in the backlog
can break deslop, doc numbering and docs-content, and transitively break
the repository tripwire test.

## Current Behavior

The live-corpus tests require both a zero exit status and a CLEAN audit
verdict. The exit already treats age findings as advisory, but the verdict
counts probable-stale-open results as requiring triage.

## Expected Behavior

Live-corpus regression tests can opt into reporting age findings separately
from the clean verdict. The standard audit still asks for triage and names
the stale documents. Other findings retain the existing verdict and exit
behavior in both modes.

The close gate accepts a deferred item whose latest matching lifecycle
record says it was deferred. A later reopen invalidates that evidence,
and a done item still needs delivery evidence.

## Steps to Reproduce

1. Audit a valid open issue whose last activity is more than 90 days old.
2. Observe the stale finding and NEEDS-TRIAGE despite a successful exit.
3. Run the live-corpus test assertions that require the CLEAN headline.

## Verification

Use a backdated issue fixture to check both verdicts and verify that mixed
findings still require triage. Run the affected skill suites through the
canonical wrapper. Replay PR #602 through close-reconcile and exercise
the done and reopened controls in TEST-524.

## Notes

Registry item: fu-stale-open-90d-time-bomb. The one-off backlog deferral
landed in PR #602. The historical close-reconcile fixture repair in #602
covers a different dependency on mutable backlog status.

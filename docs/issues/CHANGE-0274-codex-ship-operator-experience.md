---
id: codex-ship-operator-experience
type: change
number: 274
status: done
links:
  pr: []
  commits: []
---

# Make the AAI ship and merge flow easier to operate in Codex

## Summary

Make a routine AAI ride in Codex continue through executable steps, ask real
operator decisions through native choices when supported, and report concise
milestones.

## Motivation / Business Value

In recent Codex sessions, users repeatedly asked the status or told the agent
to continue. Required decisions arrived as prose, and command traces obscured
the outcome. The backlog fix in PR #603 also ran a full validation sweep twice
because the first proof lacked a commit identity.

## Scope

- The Codex operator interaction contract for ship, HITL, and directed merge,
  with the existing text alternative for other clients.
- Resumption of an existing PR when its lookup is temporarily unavailable.
- Continuation through an already-authorized pending merge, with explicit
  head identity and existing cleanup protections.
- Short milestone reporting and a bounded, opt-in Codex Stop hook for a ride
  with an actionable local next step.
- Start any required full validation on a scoped test commit when the
  evidence contract requires a commit identity.

## Affected Area

AAI skill prompts, ride status and resumption, Codex integration, and the
existing validation and merge entry points.

## Desired Behavior (To-Be)

Show the operator two or three actionable choices with a recommendation and
apply the chosen answer to the same ride. Continue executable, in-scope steps
without asking for permission to continue. Keep the known PR on a transient
lookup error. When a pending merge already has direction, recheck the same
head and continue through verified cleanup when permitted. Make progress
messages readable alongside tool output by stating the last verified result,
current action, and whether the operator is needed.

## Acceptance Criteria

- AC-001: A real decision in ship or merge uses an available native question
  tool, including Codex Default mode where supported, or the same choices as
  a numbered menu. An explicit answer resumes the correct ride without a
  duplicate command. Silence cannot grant approval.
- AC-002: A closed and pushed ride whose remote PR lookup is temporarily
  unknown remains the target of resumption. It cannot fall into fresh roadmap
  selection or duplicate PR creation.
- AC-003: For a pending directed merge, the skill rechecks within a bounded
  wait and continues only for the already-authorized PR and SHA. A different
  head, refusal, or expiry is reported with the exact next action.
- AC-004: Ship and merge report human-readable milestones, and an opt-in Stop
  check can continue one unfinished eligible turn while yielding to parked or
  already finished work and explicit human stops.
- AC-005: When proof must be bound to a commit, the required full sweep starts
  on the scoped test commit. Existing validation, review, and operator merge
  authority remain enforceable.

## Verification

Run the ride-status, ship, merge, validation, and harness contract suites
through the repository test dispatcher. Exercise the native decision and
continuation path in a Codex session when a genuine decision is available.
Record client behavior independently of automated prompt and script tests.

## Constraints / Risks

Reuse the existing state, PR probes and merge engine. Keep merge approval
specific to the judged head. Treat remote lookup failures as unknown. Do not
change desktop tool rendering, add a background daemon, or install a client
hook globally. Do not write to the user's existing checkout or PRs.

## Notes

This is the first operator-facing slice of the Codex workflow improvements.

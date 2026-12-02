---
id: spec-dual-surface-decision-prototype
type: spec
number: 330
status: done
mutation_gate: v1
frozen_sha256: d6e2fcc7357685cc4f5f2a99a4446fffd85b4774811ef48fc55f1509280b460c
ceremony_level: 2
links:
  requirement: docs/issues/CHANGE-0276-dual-surface-decision-prototype.md
  pr:
    - TBD
  commits:
    - 0d1f40e6701ee4f1db91190eb399df7dbaf9739b
---

# Continue a local agent decision from either surface

SPEC-FROZEN: true

## Implementation strategy

- Strategy: hybrid
- Rationale: exercise acceptance and recovery through RED and GREEN. Qualify actual client UI behaviour using native integration runs.

## Isolation and review

- Worktree recommendation: not_needed
- Base ref: a87bedabfa5614835273cd885e097d53ad61457b
- Inline review scope: prototypes/decision-panel, this spec and its linked intake
- Worktree rationale: the caller provided an isolated checkout and a dedicated prototype directory.

## Acceptance Criteria Mapping

Intake AC-001 maps to Spec-AC-01. Intake AC-002 maps to Spec-AC-02 and Spec-AC-03. Intake AC-003 maps to Spec-AC-04.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | A chat answer and a panel answer for the same pending question compete for one accepted choice. Replays produce the existing outcome. A different task or stale question cannot change the recorded choice. | done | docs/ai/tdd/spec-dual-surface-decision-prototype/broker-green.log | — | Concurrent winners, replay and stale question covered. |
| Spec-AC-02 | In a real Codex Desktop chat the operator can answer from either surface. Each scenario shows the same native thread ID before and after the answer, one applied choice, and a subsequent agent action with zero further user clicks. | done | docs/ai/tdd/spec-dual-surface-decision-prototype/desktop-native.json | — | Original native chat menu response and browser button each applied once in the issuing thread. |
| Spec-AC-03 | In a real Claude Code terminal the operator can answer from either surface. Each scenario shows the same native session ID before and after the answer, one applied choice, and a subsequent agent action with zero further user clicks. | done | docs/ai/tdd/spec-dual-surface-decision-prototype/claude-native.json | — | Native terminal input 2 and real browser selection each produced one effect in the issuing session. |
| Spec-AC-04 | When the component delivering the decision terminates after durable acceptance and before application, recovery returns the accepted answer to the bound task and records one local sample effect. A duplicate delivery leaves the effect count at one. | done | docs/ai/tdd/spec-dual-surface-decision-prototype/desktop-native.json | — | Actual adapter exited 137 after saving the answer. Recovery applied the effect once. |

## Implementation plan

Bind a decision to its issuing worktree, host session and question. Offer stable option IDs over the existing local browser and chat transports available in the tested hosts. Use a single acceptance transition. Distinguish acceptance, delivery and the observable downstream sample effect. Keep recovery and repeat delivery idempotent for that effect. Input from a browser selects a declared option and cannot designate a command or a different conversation. Preserve client permission settings.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-001 | Spec-AC-01 | integration | prototypes/decision-panel/test-broker.sh | Race two conflicting choices, replay the winner and address another task. Read the stored outcome. | patch:docs/ai/tdd/spec-dual-surface-decision-prototype/mutation-TEST-001.patch — Allow a second answer to overwrite the winner. | green |
| TEST-002 | Spec-AC-02 | native | prototypes/decision-panel/test-broker.sh | Run the same question twice in separate cases. Select in the chat in one and in the browser in the other. Compare native thread IDs and observe the next action. | patch:docs/ai/tdd/spec-dual-surface-decision-prototype/mutation-TEST-002.patch — Route the continuation to a fresh thread. | green |
| TEST-003 | Spec-AC-03 | native | prototypes/decision-panel/test-broker.sh | Repeat TEST-002 in an interactive Claude Code terminal and compare native session IDs. | patch:docs/ai/tdd/spec-dual-surface-decision-prototype/mutation-TEST-003.patch — Return the answer to a forked session. | green |
| TEST-004 | Spec-AC-04 | integration | prototypes/decision-panel/test-broker.sh | Kill the delivery process across the persisted acceptance boundary, restart it, then retry. Compare decision identity, original task and count of effective applications. | patch:docs/ai/tdd/spec-dual-surface-decision-prototype/mutation-TEST-004.patch — Remove the effect uniqueness check so repeated delivery increments the applied count. | green |

## Verification

Run the prototype's focused Node test through the canonical test wrapper. Capture process exit status, fault injection point, counts after restart and replay, and evidence from the original Codex or Claude conversation. An API-only transport test may support debugging. Report each native surface separately as observed, failed or blocked, with the original error when blocked. A passing fixture establishes only its own contract.

Registry items closed by this scope: none. Existing worktree ref-binding and merge-policy decisions belong to production state, outside the isolated prototype.

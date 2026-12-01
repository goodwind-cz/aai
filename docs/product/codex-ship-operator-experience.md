---
id: codex-ship-operator-experience
type: product
capability: codex-ship-operator-experience
status: current
delivered_by:
  - codex-ship-operator-experience
spec: docs/specs/SPEC-0327-spec-codex-ship-operator-experience.md
updated: 2026-12-01
---

# Operating an AAI ride in Codex

## What it does

During an AAI ride, the agent reports the last verified result, what is
happening now, and whether an operator decision is needed. When the client
supports clickable options, an actual decision uses that interface. AAI
remembers a closed ride when the PR provider is temporarily unavailable
and rechecks the same branch before publishing, even if a newer close
commit is still local.

## How to use it

Start with `$aai-ship` in Codex and answer a decision when the ride needs
one. To authorize a directed merge, use `$aai-merge <PR>` for the PR you
have reviewed. For an existing ride, the optional project Stop hook can
recover one premature turn completion. See the project hook example in the
[User Guide](../USER_GUIDE.md).

## Data model

The optional hook stores turn-scoped readiness in local Git runtime
metadata. Operator decisions use the existing decision records. Merge
authorization is specific to the PR and expected head.

## Interfaces and contracts

- The ship and merge skills present the same choices through native controls
  or a numbered menu, depending on client capabilities.
- `ride-status.mjs probe` can return `pr_lookup_retry ref=<ref>` when it
  cannot establish the PR state for a closed ride. On GitHub and Azure,
  PR publication stops while that lookup is unknown.
- The optional Codex command hook handles UserPromptSubmit, Stop, and
  Interrupt for a matching ship turn. It can ask Codex to continue once.

## Limits and non-goals

The hook requires project-local registration and trust in Codex. Provider
lookups and pending merge polling are bounded. Each merge still requires the
existing authorization and evidence for the judged head. A required full
validation sweep tests a scoped commit in a temporary detached checkout
or disposable local clone. The publication branch can cite that run as
reused only when the existing gate proves reuse for its head.

## Links

- Request: [Codex ship operator experience](../issues/CHANGE-0274-codex-ship-operator-experience.md)
- Spec: [Codex ship operator experience](../specs/SPEC-0327-spec-codex-ship-operator-experience.md)

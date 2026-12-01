---
id: docnum-reservation-timeouts
type: issue
number: 132
status: done
links:
  pr: []
  commits: []
---

# Make single-number reservations portable and bound Git transport calls

## Summary

On the current main allocator, reserving one document number via the
default transport requires a server that supports atomic push. A stalled
network operation can also delay numbering because the allocator lacks a
per-operation deadline. Port the relevant behavior from PR #535 onto the
current allocator and cover the Azure sequential transport added by #598.

## Type

- bug

## Impact

A single-number reservation can fail on a Git server without atomic push
support. A stalled reservation, fetch, or remote lookup can stall the
numbering and PR workflow. A timed-out push may already have reached the
server, so retries must account for its uncertain result.

## Current Behavior

At main commit `c6a84707b836`, the generic single-number fixture fails
when its local bare server disables atomic push. With a 500 ms setting
and a simulated 3.5 s stall, Git push, remote lookup, and both fetch paths
leave the transport running beyond the requested deadline.

A disposable integration of the allocator changes from #535 passes the
generic reservation and deadline probes. Existing Azure sequential
family and rollback fixtures also pass. Its sequential Azure push
still ignores the deadline and returns after approximately 3.6 s in the
same stalled-transport fixture.

## Expected Behavior

- A default-transport single-number reservation succeeds without atomic
  push support and retains the create-only protection against collisions.
- The default transport reserves a coupled family atomically. The
  existing Azure sequential strategy keeps its collision and rollback
  guarantees and its redaction of transport diagnostics.
- The allocator applies a bounded per-call deadline to network operations,
  including Azure sequential claims and rollback pushes, fetches, and
  remote lookups. Preserve the 30-second default and validate the
  configured override proposed in #535.
- After an ambiguous timeout, verify the state of the attempted
  reservation before retrying or reporting success. An inconclusive
  lookup leaves an actionable diagnostic and no blind retry. Confirm
  ownership before releasing any reservation during recovery.

## Steps to Reproduce

1. Use a disposable checkout of main at `c6a84707b836` with a local bare
   Git server configured with `receive.advertiseAtomic=false`. Run the
   single-number transport probe from #535; the generic reservation fails.
2. Run #535's network deadline probe against main with a 500 ms setting.
   The fixture deliberately stalls pushes, remote lookups, and fetches for
   about 3.5 s and reports the observed durations.
3. In a separate disposable checkout, combine the allocator code from
   #535 with main. Run the existing Azure sequential family and release
   fixtures, then stall the first Azure sequential push. The family and
   release fixtures pass, while the timed push takes about 3.6 s.

## Verification

- Run the reservation and numbering suites through the canonical test
  wrapper. Verify single-number reservations on a non-atomic fixture,
  coupled atomic success and refusal, Azure sequential collision and
  rollback, and credential redaction.
- Simulate stalled calls for each network operation, including Azure
  claim and release. Verify the deadline and operation-specific recovery
  message against failing-first controls.
- Exercise a push that creates its ref before timing out, a timeout
  without a ref, and a failed follow-up lookup. Verify that recovery
  distinguishes confirmed ownership, confirmed absence, and uncertainty.
  Use only disposable local repositories and transport fixtures.

## Constraints / Risks

- The allocator is in `protected_paths_l3`. Use the L3 workflow.
- Start from the current main. Scope the change to allocator behavior,
  its regression tests, and directly affected documentation.
- Existing Azure platform selection and lease-based rollback must keep
  their behavior. A timeout alone does not establish a collision.

## Notes

- [Earlier portability work, PR #535](https://github.com/goodwind-cz/aai/pull/535)
- [Azure sequential reservation, PR #598](https://github.com/goodwind-cz/aai/pull/598)
- Diagnostic evidence came from local Git fixtures; live Azure behavior
  was outside the diagnostic run.

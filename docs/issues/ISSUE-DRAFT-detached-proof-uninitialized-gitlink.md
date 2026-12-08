---
id: detached-proof-uninitialized-gitlink
type: issue
number: null
status: draft
links:
  pr: []
  commits: []
---

# Detached validation proof refuses clean, uninitialized Git submodules

## Summary

The detached Validation proof handoff (`check-role-output.mjs --proof-root/--proof-head/--proof-base`) refuses any repository that tracks a Git submodule whose working directory is not initialized. The input comparison reads every Git-listed path as a file or symlink and stops at the submodule's empty directory, even when the proof and publication checkouts record the same submodule pin.

Source report (GitHub issue https://github.com/goodwind-cz/aai/issues/634, `aai-friction`, v2026.12.06, harness codex), quoted as data:

> Detached validation proof rejects a repository with clean, uninitialized Git submodules even when the proof and publication index pins match exactly. Preserve byte checks and verify matching stage-zero Gitlink pins only when both directories are empty and ordinary.

Reported classification: failure_class `deterministic_script_failure`, skill `Validation / detached_proof_handoff`, impact high, confidence high, reproducible, workaround manual.

## Type

- bug

## Impact

- Every downstream project that tracks a submodule (gitlink, mode 160000) and leaves it uninitialized cannot complete a detached Validation PASS handoff; the mandatory checker always exits 1 with `E-VALIDATION-PROOF`, so the ride cannot open its pull request without a manual workaround.
- Severity/priority: high (blocks the ride's validation gate deterministically for affected repositories).

## Current Behavior

`verifyValidationProof` in `.aai/scripts/check-role-output.mjs` builds the input set from `git ls-files -z --cached --others --exclude-standard`, which lists the gitlink path itself. `readProofInput` then `lstat`s it, finds a directory and throws. Reproduced on a scratch fixture (the TEST-5109 handoff fixture plus one index entry `160000 <sha> 0 vendor/sub` and an empty `vendor/sub` directory in both checkouts):

```text
ROLE-OUTPUT-VIOLATION: E-VALIDATION-PROOF unsupported proof input: vendor/sub
rc=1
```

The same fixture shows that Git hides files placed inside an uninitialized gitlink directory: `git status --porcelain --untracked-files=all --ignore-submodules=none` and `git ls-files --others` report nothing for `vendor/sub/hidden`. So neither the proof's clean-status check nor the input set can see content there.

## Expected Behavior

- A path whose stage-0 index entry is a gitlink (mode 160000) in a checkout is accepted as an input when, in BOTH checkouts, the path is an ordinary (non-symlink) directory with no entries and the stage-0 gitlink pins (object ids) are identical.
- Every other input keeps today's exact comparison: regular files by executable bit and bytes, symlinks by target bytes.
- The handoff still refuses when: the pins differ; either side's gitlink directory is non-empty (including an initialized submodule or a hidden file); either side is a symlink, a regular file or missing at that path; or the path has no single stage-0 gitlink entry (for example an unmerged entry).

## Steps to Reproduce

1. Build the TEST-5109 detached handoff fixture (`tests/skills/test-aai-role-output.sh`).
2. Before the base commit, add `git update-index --add --cacheinfo 160000,<40-hex>,vendor/sub` in the candidate and keep `vendor/sub` an empty directory; clone the proof and detach it (clone creates the same empty directory).
3. Run `node .aai/scripts/check-role-output.mjs ... --proof-root <proof> --proof-head <head> --proof-base <base>` from the candidate.
4. Observe exit 1 with `unsupported proof input: vendor/sub`.

## Verification

- Command(s) and expected results: a new case in `tests/skills/test-aai-role-output.sh` runs the step above and expects exit 0; variants with a mismatching pin, a non-empty directory on either side, a symlink, a regular file, and an unmerged (non-stage-0) entry each expect exit 1 with `E-VALIDATION-PROOF`. The existing TEST-5109 assertions stay green.

## Constraints / Risks

- Project rule: the proof handoff is intentionally stricter than ordinary sweep reuse and compares raw bytes ("The proof identity comes from the orchestrator's dispatch record ... Exact comparison here is intentionally stricter", `.aai/scripts/check-role-output.mjs` lines 793-795); this fix must not weaken that for any non-gitlink path.
- Risk: accepting a directory without checking emptiness would let untested content inside an uninitialized submodule directory pass unseen, because Git does not report it. Emptiness on both sides is therefore mandatory.
- No secret is referenced.

## Notes

- Originating scope: CHANGE-0274 / SPEC-0327 (Spec-AC-06, TEST-5109 handoff case).
- The reporter's evidence path (`docs/ai/reports/local-prod-project-switch-r3/stock-proof-gitlink.log`) is reporter-local and does not resolve here; the reproduction above replaces it.
- Assumption: initialized submodules (a populated directory) stay refused in proof handoff; supporting them would need a recursive identity check and is out of scope.
- Human intake time: null (autopilot default).

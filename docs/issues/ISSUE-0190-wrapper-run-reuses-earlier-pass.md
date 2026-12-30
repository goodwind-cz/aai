---
id: wrapper-run-reuses-earlier-pass
type: issue
number: 190
status: done
user_visible: true
capability: precise-suite-evidence-reuse
links:
  pr:
    - 831
  commits: []
---

# A test run started through the wrapper never reuses an earlier pass

## Summary
- Suite runs started through `.aai/scripts/aai-run-tests.sh`, the canonical way to run tests, never report a suite as REUSED. The reuse identity holds values the wrapper makes new for every run.

## Type
- bug

## Impact
- Everybody who runs suites by the canonical command. Every repeated run executes suites that already passed on the same content.
- Severity: P2.

## Current Behavior
- Two identical runs of `bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-runtime-file` on an unchanged tree both print `Evidence reuse: on (0 of 1 suites reused`. The same with `AAI_TEST_TMPDIR=keep`. Reproduced on main `28a89bf0`.
- Two direct runs of the framework do reuse.

## Expected Behavior
- The second wrapper run of an unchanged tree reuses the earlier pass, under the same conditions as a direct framework run.

## Steps to Reproduce (if applicable)
1) Run the command above twice in a clean checkout.
2) Read the `Evidence reuse` line of the second run.

## Verification
- A test that runs the real wrapper twice fails before the fix and passes after it.
- Two real wrapper runs in this repository: the second one reports the suite as REUSED.
- `bash tests/skills/test-framework.sh --skill <suite>` for the affected suites; one full sweep before close.

## Constraints / Risks
- Current rule (context): `docs/product/precise-suite-evidence-reuse.md`, "What it does": the identity holds the relevant environment. `prefixEnv` in `.aai/scripts/suite-reuse.mjs` takes every `AAI_`, `GIT_`, `NODE_` and `npm_config_` variable.
- Main risk: a false reuse, that is a suite reported as passed that would fail now. Only values that are noise of one run by nature may leave the identity, by exact name. A variable that can change a result stays in, and an unknown `AAI_` variable stays in.
- No secret is referenced.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-30

### Will do
- A repeated wrapper run of an unchanged tree reuses the earlier pass, under the same conditions as a direct framework run.

### Won't do
- Loosen what counts as unchanged.
- Reuse in CI.
- New reuse options.
- Reuse outside the framework (`fu-reuse-admit-outside-framework` stays open).

### Behaviour changes
- Repeated wrapper runs skip suites that already passed on the same content.

## Notes
- Follow-up addressed: fu-wrapper-run-never-reuses.

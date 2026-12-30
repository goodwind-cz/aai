---
id: spec-wrapper-run-reuses-earlier-pass
type: spec
number: null
status: implementing
frozen_sha256: 90c07115d4c73f35c49506fa30f2680c3877d0dd234d1310f356e660c83f340a
mutation_gate: v1
ceremony_level: 2
user_visible: true
product_doc: docs/product/precise-suite-evidence-reuse.md
links:
  requirement: wrapper-run-reuses-earlier-pass
  rfc: null
  pr: []
  commits: []
---

# A wrapper run reuses an earlier pass

SPEC-FROZEN: true

## Links

- Requirement: the intake with the id `wrapper-run-reuses-earlier-pass` in `docs/issues/`.
- Technology contract: `docs/TECHNOLOGY.md`.
- Builds on `spec-precise-suite-evidence-reuse` D3 and `spec-reuse-for-docs-reading-suites` D2, which stay in force. One clause is narrowed: the `env` component holds name to value for every matching variable, except that the four per-run values of D1 are held by presence.
- Registry items closed by this scope: `fu-wrapper-run-never-reuses`. Not closed: `fu-reuse-admit-outside-framework`, excluded by the confirmed scope.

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

## Implementation strategy

- Strategy: tdd
- Rationale: the defect shows in two runs of the real wrapper on a fixture repository, which gives the first failing test.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: another ride is in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/wrapper-run-reuses-earlier-pass`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

Ceremony level 2: no touched path is in `protected_paths_l3`.

## Observations

- [O1] On main `28a89bf0`, two identical wrapper runs of `aai-runtime-file` both report 0 of 1 suites reused; the first one did record its pass.
- [O2] Two wrapper runs of `env` differ in exactly four variables: `AAI_TEST_OWNER`, `AAI_TEST_OWNER_START`, `TMPDIR` and `XDG_CACHE_HOME`.
- [O3] They enter the identity in two ways: by prefix or fixed name (the first three), and by reference, when a file the suite read names them (all four). `aai-runtime-file` names `TMPDIR`; a suite that reads every script names all four.
- [O4] The framework gives every suite its own `TMPDIR` and `XDG_CACHE_HOME`, new in every run, for wrapper and direct runs alike. So the wrapper's values of these two never reach a suite; only the directory in which its `TMPDIR` lies does.

## Every variable the wrapper sets or changes

| Variable | Value | Can the value change a result? | In the identity |
|----------|-------|--------------------------------|-----------------|
| `AAI_TEST_OWNER` | run id, new per run | No. A nested wrapper or cleanup only tests whether it is set. | presence |
| `AAI_TEST_OWNER_START` | start time in seconds | No. It is only handed on together with the id. | presence |
| `TMPDIR` | `<parent>/aai-tr-<8 hex of the id>` | The name does not; the parent can (another disk, a long path). | presence and parent |
| `XDG_CACHE_HOME` | `<root>/xdg-cache` | No, the framework replaces it for every suite. | presence and parent, only when named |
| `AAI_RIDE_REF` | the ride in focus | Yes, a nested wrapper reads it. Equal within a ride. | value |
| `AAI_RESIDUE_IN_TEST` | `1` | Yes. Constant; the framework sets the same. | value |
| `DOCKER_HOST`, `CONTAINER_HOST`, `CONTAINERD_ADDRESS`, `DOCKER_CONTEXT` | constants | The framework sets the same for every run. | value, when named |
| `AAI_TEST_RUN_ID`, `AAI_TEST_RUN_START` | only with `AAI_TEST_DOCKER=1` | The framework removes all three before it asks for reuse. | absent |
| `PLAYWRIGHT_BROWSERS_PATH` | Linux: derived from the caller's cache or home | Yes. Equal between runs of one caller. | value, when named |
| `BASH_ENV` | Git Bash only | Yes. Reuse is off with a startup hook. | reuse off |

What the caller sets and the wrapper only passes on (`AAI_TEST_TIMEOUT`, `AAI_TEST_ISOLATION`, `AAI_TEST_PARALLEL`, `AAI_ROLE`, `AAI_TEST_TMPDIR` and any unknown `AAI_` name) keeps its value in the identity.

## Decisions

### D1: per-run values are compared by presence, in their exact form

The four names of [O2] are held by presence. This applies only while `AAI_TEST_OWNER` has the form the wrapper mints (`aai-<seconds>-<pid>-<8 hex>`). The start must be digits only. `TMPDIR` must end in `/aai-tr-` and the 8 hex digits of that same id, `XDG_CACHE_HOME` in that and `/xdg-cache`; their parent directory stays in the identity. Any other value is compared as it is. There is no prefix rule, and no name is dropped.

The rule covers both ways of [O3]. The older exclusions keep their rule: an excluded name that a read file names is compared.

### D2: a wrapper run and a direct run do not reuse each other

Presence stays in the identity, because a suite can see the difference: inside a wrapper run a nested wrapper owns nothing (no temp root, no ride ref of its own, no cleanup), and the suite holds the wrapper's marker on descriptor 9. There is one record per suite, so the later of the two kinds of run replaces the record of the other. This costs a run, never a false pass.

### D3: no new policy version

The identity of a direct run does not change. An old record of a wrapper run holds a raw run id and matches nothing.

### D4: what stays a miss

A wrapper whose temp root could not be made uses a cache directory with a random name outside a root. A suite that names `XDG_CACHE_HOME` then runs again. The wrapper has printed a NOTE about the missing root in that case.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN the framework is started twice through `aai-run-tests.sh` on an unchanged tree THEN the second run SHALL report the suite as REUSED and not execute it, also with `AAI_TEST_TMPDIR=keep` and also when the suite names all four per-run variables. | done | docs/ai/tdd/spec-wrapper-run-reuses-earlier-pass/green-TEST-3373.txt | — | D1 |
| Spec-AC-02 | WHEN a file the suite read, `AAI_TEST_TIMEOUT`, `AAI_RIDE_REF`, the parent of the temp root or an unknown `AAI_` variable differs, or the last run of the suite failed, THEN the wrapper run SHALL execute the suite. | done | docs/ai/tdd/spec-wrapper-run-reuses-earlier-pass/green-TEST-3373.txt | — | D1 |
| Spec-AC-03 | A per-run variable whose value does not have the exact form of D1 SHALL be compared by its value. | done | docs/ai/tdd/spec-wrapper-run-reuses-earlier-pass/green-TEST-3374.txt | — | D1 |
| Spec-AC-04 | A wrapper run SHALL NOT reuse the pass of a direct run, nor a direct run that of a wrapper run; a direct run SHALL still reuse a direct run. | done | docs/ai/tdd/spec-wrapper-run-reuses-earlier-pass/green-TEST-3375.txt | — | D2 |
| Spec-AC-05 | The variables that differ between two wrapper runs SHALL be exactly the four of D1. | done | docs/ai/tdd/spec-wrapper-run-reuses-earlier-pass/green-TEST-3376.txt | — | O2 |
| Spec-AC-06 | The product doc SHALL state the rule for wrapper runs; the changelog SHALL hold one entry. | done | docs/ai/tdd/spec-wrapper-run-reuses-earlier-pass/green-TEST-3377.txt | — | D1, D2 |

Every Spec-AC maps to the one Will do item. Spec-AC-02 to 05 guard that nothing else counts as unchanged.

## Implementation plan

- `.aai/scripts/lib/checkout-trace.mjs`: `envValue(env, name)`, the rule of D1.
- `.aai/scripts/suite-reuse.mjs`: uses it at both places that put a variable into the identity.
- `docs/product/precise-suite-evidence-reuse.md`, `CHANGELOG.md`.
- Tests: `tests/skills/test-aai-suite-reuse.sh`, `tests/skills/lib/suite-reuse.test.mjs`; `tests/skills/suite-map.yaml` selects the reuse suite for a change of the wrapper.

## Test Plan

Command: `bash tests/skills/test-aai-suite-reuse.sh <function>`, where the function name starts with `test_<number>`. The wrapper runs are real, in a fixture repository, with a sandbox as temp directory. TEST-3375 and TEST-3376 pin what must not move and are green before the change.

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-3373 | Spec-AC-01, Spec-AC-02 | integration | tests/skills/test-aai-suite-reuse.sh | Two wrapper runs, the second reused; keep mode; timeout, ride, temp parent, unknown variable, file and failure each execute | sed:s/envMap\[name\] = envValue\(ctx\.env, name\); *$/envMap[name] = ctx.env[name];/gm in .aai/scripts/suite-reuse.mjs puts the raw values back | green |
| TEST-3374 | Spec-AC-01, Spec-AC-03 | unit | tests/skills/test-aai-suite-reuse.sh | Fourteen changed values each give RUN, with the names in the trace and without; the next wrapper run gives REUSE | sed:s/tail && v\.endsWith\(tail\) \?/tail ?/ in .aai/scripts/lib/checkout-trace.mjs takes any temp directory as per-run | green |
| TEST-3375 | Spec-AC-04 | integration | tests/skills/test-aai-suite-reuse.sh | Wrapper, direct, direct, wrapper: only the second direct run is reused | sed:s/if \(!run .. v === null\) return v;/if (!name.startsWith('AAI_R')) return 'x';/ in .aai/scripts/lib/checkout-trace.mjs hides the difference between the two kinds of run | green |
| TEST-3376 | Spec-AC-05 | integration | tests/skills/test-aai-suite-reuse.sh | Two wrapper runs of env differ in exactly the four names | sed:s/^export AAI_RESIDUE_IN_TEST$/export AAI_RESIDUE_IN_TEST AAI_NOISE=$$$$/m in .aai/scripts/aai-run-tests.sh exports a new random value | green |
| TEST-3377 | Spec-AC-06 | integration | tests/skills/test-aai-suite-reuse.sh | Product doc and changelog text | sed:s/the same through the test wrapper/another/ in docs/product/precise-suite-evidence-reuse.md drops the rule | green |

Residual risk: the table above was read from the wrapper's code; TEST-3376 finds a new random value but not a new constant one, which is compared by value anyway. Linux and Windows wrapper runs were not repeated by hand.

## Verification

- `bash tests/skills/test-framework.sh --skill aai-suite-reuse --skill aai-run-tests --skill aai-suite-isolation --skill aai-suite-select`
- Every suite of `tests/skills/suite-reuse.json` twice through the wrapper in this repository; the second run reports them reused as a direct run does.
- One full sweep before close.
- PASS: every TEST-xxx green and every Spec-AC in a terminal status.

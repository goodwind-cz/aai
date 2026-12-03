```yaml
review:
  scope: ci-critical-path
  spec: docs/specs/SPEC-0337-spec-ci-critical-path.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "Nine focused assertions, sole replacement reader, legacy selector checks" }
      - { ac: Spec-AC-02, call: compliant, citation: "Independent four-shard checker, five-run replay, TEST-4037 and TEST-4039" }
      - { ac: Spec-AC-03, call: compliant, citation: "Native-platform contract and hosted matrix wiring" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Hosted checks on all three platforms and hosted wall time", closes_with: "CI workflows on the PR head" }
  overall: pass
```

# CI critical path review

security_relevant: true

## Evidence

- The rehearsal inventory went from 49 files to 46. The four removed readers
  were the merge cleanup, metrics and recheck shell suites and the recheck Node
  suite. The replacement Node file preserves the six document assertions. All
  other readers are present. The production rollup passed in a disposable copy,
  and a duplicated real heading failed TEST-3777.
- Native macOS passed all nine cases. Existing exact legacy selections pass,
  and the misspelled merge-cleanup selection still fails. The Windows job
  requires `win32` in delegated argv to enforce native execution.
- The independent checker accepted four disjoint shards and all 147 suites.
  The existing selected fixture is 595 seconds against its 600-second cap.
  The largest modeled selected plan leaves 300 seconds inside the current job
  timeout. Test registration and nested-suite lint passed.
- Five main runs supplied observed suite durations. The following replay keeps
  those durations fixed, models four workers on each of four shards, and gives
  the new small suite a one-second duration for the comparison.

| Main run | Previous maximum (s) | New maximum (s) |
| --- | ---: | ---: |
| [47141802039](https://github.com/goodwind-cz/aai/actions/runs/47141802039) | 834 | 659 |
| [47110087006](https://github.com/goodwind-cz/aai/actions/runs/47110087006) | 681 | 581 |
| [46999033932](https://github.com/goodwind-cz/aai/actions/runs/46999033932) | 722 | 632 |
| [46990623392](https://github.com/goodwind-cz/aai/actions/runs/46990623392) | 677 | 620 |
| [46964045747](https://github.com/goodwind-cz/aai/actions/runs/46964045747) | 699 | 652 |

These are scheduling estimates. They do not model runner setup, changing CPU
contention or GitHub queue time. Actual platform verdicts and hosted rehearsal
wall time are captured on the pull request.

## Native Windows follow-up

The first hosted Windows check ran native Node. Eight cases passed and reader
discovery failed when Git tried to open Node's Windows device path as a global
config file. The rehearsal now uses `/dev/null`, the documented Git spelling.
Git for Windows recognizes that spelling in config-file access and open. The
portable check also verifies that native Git reads an empty global config.
Independent review passed for the configuration-isolation change. All ten
focused checks passed on native macOS before starting the new hosted run.

[Windows failure log](https://github.com/goodwind-cz/aai/actions/runs/47151007896/job/144412147747) ·
[Git configuration environment](https://git-scm.com/docs/git.html#Documentation/git.txt-GITCONFIGGLOBAL) ·
[Git for Windows config-file support](https://github.com/git-for-windows/git/blob/main/compat/mingw.c)

## External review follow-up

- The [P2 finding on PR #619](https://github.com/goodwind-cz/aai/pull/619#discussion_r4787910514) reproduced on `289e4afc`. The prefix matcher accepted a renamed telemetry release heading with an extra suffix.
- `TEST-001` failed with `Missing expected exception: unreleased title with a suffix` before the fix. The matcher compares the complete title and requires exactly one match. The four telemetry cases use the full titles from `CHANGELOG.md`. The regression case rejects the suffix in the original and rehearsed release notes.
- The isolated native macOS check and its suite wrapper each passed 10 tests. The release rehearsal still discovers the same 46 readers. Evidence is in `docs/ai/tdd/ci-critical-path-heading-red.log` and `docs/ai/validation/ci-critical-path-heading-green.log`.
- Independent re-review passed for specification compliance and code quality. It verified all four titles against the production rollup and reproduced the 10 passing cases on macOS. Hosted CI on the follow-up commit supplies the remaining platform evidence.

## Targeted metrics selectors

- The [second P2 finding](https://github.com/goodwind-cz/aai/pull/619#discussion_r4788265168) reproduced on `e115cdef`. The former metrics command exited 127, and the documentation wrapper ran all ten cases when given one test ID.
- The three standalone metrics selectors delegate to the focused documentation wrapper. The wrapper puts the test-name option before the file and checks for one passing case with the requested ID. A missing ID exits with failure.
- Isolated runs on Node 24 and 26 verified all three legacy names, stable IDs on both entry points, the unknown-ID failure, the unfiltered 10-case suite, and an unchanged operational selector. The release rehearsal still discovers the same 46 readers. Evidence is in `docs/ai/tdd/ci-critical-path-selectors-red.log` and `docs/ai/validation/ci-critical-path-selectors-green-node24.log`.
- Independent re-review passed for specification compliance and code quality. It confirmed the exact case counts, unfiltered suite, reader inventory, and nested-suite lint. Hosted CI verifies the updated branch after the push.

## Unknown selector handling

- The [Linux selected-suite shard](https://github.com/goodwind-cz/aai/actions/runs/47157475935/job/144435937501) failed the existing corpus-wide TEST-473. The wrapper rejected missing numeric IDs but forwarded an arbitrary name to Node, which ran the full suite and exited successfully. The canonical selector probe reproduced the zero exit on `576fde11` in `docs/ai/tdd/ci-critical-path-invalid-selector-red.log`.
- The wrapper accepts zero arguments for the full suite or one numeric test ID for a focused run. Extra arguments and malformed selectors fail before Node. All three legacy metrics commands and nine focused entry points still pass exactly one test each. The 10-case suite and 46-reader inventory remain unchanged.
- The isolated TEST-473 rerun on Node 24 passed its 122-suite corpus probe. Independent re-review passed for specification compliance and code quality. It verified the full run, valid IDs, unknown IDs, invalid arities and reader inventory. Evidence is in `docs/ai/validation/ci-critical-path-invalid-selector-green.log` and `docs/ai/validation/ci-critical-path-selectors-final-node24.log`.

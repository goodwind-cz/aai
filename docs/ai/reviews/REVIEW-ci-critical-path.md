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

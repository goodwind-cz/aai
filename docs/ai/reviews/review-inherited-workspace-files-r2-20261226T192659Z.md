# Code review, round 2: inherited-workspace-files

```yaml
review:
  scope: origin/main...HEAD (head 534a65b8); remediation 93b4b63c..534a65b8
  spec: docs/specs/SPEC-DRAFT-spec-inherited-workspace-files.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:142-154; TEST-8951" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/orchestration-dispatch.mjs:1029-1038; .aai/scripts/lib/ride-start.mjs:112-138; TEST-8961 to TEST-8963, TEST-8969, TEST-8970; edge R2-1" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:251-259; TEST-8951" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:197-259; TEST-8952 to TEST-8958, TEST-8967, TEST-8971, TEST-8972; edge R2-2" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:156-216,263-271; TEST-8959, TEST-8960, TEST-8971" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:41-60; TEST-8964" }
      - { ac: Spec-AC-07, call: compliant, citation: ".aai/scripts/lib/ride-start.mjs:94; .aai/scripts/nothing-left-behind.mjs:441-464; TEST-8965, TEST-8966" }
      - { ac: Spec-AC-08, call: compliant, citation: ".aai/SKILL_PR.prompt.md:350-351; docs/product/ride-completion.md; CHANGELOG.md; RFC-0016 row D; TEST-8968" }
      - { ac: confirmed-scope, call: compliant, citation: "all changed paths map to the one Will do item: record, gate, tests, documentation, companions, evidence and generated pages" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 118,
          issue: "evidence of the start is missed when it names the ride in another way than its id or the intake file name",
          failure_scenario: "the intake file name does not contain the ride id and only the spec links that file, or STATE keeps the role run under the document number and the tick names the slug; a late record is made" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/ride-start.mjs, line: 236,
          issue: "only the final target of a chain of symlinks counts as a page input",
          failure_scenario: "a link in the middle of the chain was redirected before the start; it is listed although it changes which text the page reads" }
  cannot_verify:
    - { claim: "AC-008 of the requirement, a full sweep passes", closes_with: "the full sweep before the close" }
    - { claim: "the 22 cases pass on Linux and native Windows, including the non-UTF-8 name", closes_with: "the CI legs on the pull request head" }
    - { claim: "TEST-8967 works from a shallow, detached CI checkout", closes_with: "the CI run of aai-golden-flow" }
    - { claim: "the page input rule is complete for other projects; TEST-8967 traces a clone of this repository only", closes_with: "the same trace in a synced downstream project" }
  overall: pass
```

security_relevant: false

Reviewer model: claude-opus-5-6, the same model as the implementer's.
The dispatch named no expected findings, severities or excluded areas.

## Round 1 findings

| Finding | State | Evidence |
|---|---|---|
| F-1 late record after a retarget | resolved | `rideStarted` asks about `out.ref_id`; the round 1 repro now exits 0; TEST-8969 |
| F-2 spec with another file name | resolved | the spec path in STATE and the frontmatter links count; the round 1 repro now exits 0; TEST-8970. Edge: R2-1 |
| F-3 inline review scope | resolved | with the scope bound to this ride, and with no ride named, the file blocks; with another ride named it is ignored, as D4 says; TEST-8971 |
| F-4 symlinked document | resolved | a linked folder, a chain's final target and a deleted target all block; TEST-8972. Edge: R2-2 |

For F-2 the rule was run over all documents of this repository. Of 401 intakes
that a spec links, it misses 5. All 5 are linked only by the older frontmatter
keys `change:` or `issue:` (SPEC-0003, 0007, 0009, 0012, 0014). D3 names id and
requirement, so this is no deviation.

## Findings

### R2-1 NON-BLOCKING (P3): evidence under another name of the ride is missed

- a) `specOf` finds the intake by its file name. If the frontmatter id is not in
  that name, a spec whose `requirement` is the intake's path is not found.
- b) `rideStarted` compares the ref exactly. A role run stored under
  `CHANGE-0005` is not seen when the tick names the slug. It is seen when the
  work item in STATE carries the path of the intake, because the dispatcher then
  uses the stored ref.

In both cases the record was made late and held the ride's own file. In case a)
the gate then listed that file as inherited. Not blocking: every other
trace (spec path, phase, tick, commit) must be missing too, and in this
repository no intake has a slug id that differs from its file name.

Reproduction: `docs/ai/reviews/review-inherited-workspace-files-r2-20261226T192659Z.repro.txt`, cases R2-1a and R2-1b.
Recommended disposition: promote to a follow-up (suggested: `fu-ride-start-evidence-other-name`, P3).
Fix: take the intake path and the document number from the intake whose frontmatter id is the ref, as
`docsOpen` in `nothing-left-behind.mjs` does, and ask for runs under each name.

### R2-2 NON-BLOCKING (P3): a link in the middle of a chain

`docs/chain.md -> texts/mid -> texts/one.txt`: when `texts/mid` was redirected
before the start, the gate lists ` M texts/mid` as inherited. The final target blocks.

Reproduction: the same file, case R2-2.
Recommended disposition: accepted residual: a chain of symlinks from a document
to a file outside the page folders was only constructed, never observed.

## Notes (no disposition needed)

- The evidence cells of Spec-AC-02 and Spec-AC-04 do not name TEST-8969 to
  TEST-8972. The logs they link do hold those four cases.
- `docs/product/ride-completion.md` does not name the inline review scope, the
  phase in STATE or linked files among its conditions. The gate prints the reason in each case.
- An intake that sets `--spec-path` before the first tick gets no record, also when
  that spec does not exist yet. This blocks as before the change and the NOTE says why.
- The amendment is recorded, unsigned and tracked (`fu-amend-spec-inherited-workspace-files`).
- `EVENTS.jsonl` and `decisions.jsonl` keep the base as an exact prefix.

## Commands

| Command | Exit |
|---|---|
| `env -u AAI_ROLE bash tests/skills/test-aai-golden-flow.sh` | 0 |
| `env -u AAI_ROLE bash tests/skills/test-aai-orchestration-dispatch.sh` | 0 |
| `env -u AAI_ROLE bash tests/skills/test-aai-pr-preflight.sh` | 0 |
| `env -u AAI_ROLE bash tests/skills/test-aai-layer-profiles.sh` | 0 |
| `env -u AAI_ROLE bash tests/skills/test-aai-typed-writes.sh` | 0 |
| `env -u AAI_ROLE bash tests/skills/test-aai-prompt-diet.sh` | 0 |
| `node .aai/scripts/spec-amend.mjs list --strict` | 0 |
| `node .aai/scripts/mutation-gate.mjs --spec <the spec>` (22 rows) | 0 |
| `node .aai/scripts/docs-audit.mjs --gate spec-inherited-workspace-files` | 0 |
| `node .aai/scripts/docs-audit.mjs --ac-flip-check spec-inherited-workspace-files` | 0 |
| `node .aai/scripts/spec-lint.mjs --path <the spec>` | 0 |
| round 1 repro | 0 |
| `node --input-type=module - < docs/ai/reviews/review-inherited-workspace-files-r2-20261226T192659Z.repro.txt` | 1 (three cases present) |

## Next steps

1. Record the dispositions of R2-1 and R2-2.
2. Run the full sweep before the close.

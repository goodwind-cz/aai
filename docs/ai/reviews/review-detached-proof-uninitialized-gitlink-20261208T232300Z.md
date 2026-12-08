# Code Review: detached-proof-uninitialized-gitlink (round 1)

security_relevant: true

```yaml
review:
  scope: "git diff origin/main...HEAD (bb00473b scope commit + dafb0e95 merge of main) plus uncommitted appends in docs/ai/EVENTS.jsonl and docs/ai/decisions.jsonl; checkout /Users/ales/Projects/aai-worktrees/detached-proof-gitlink"
  spec: docs/specs/SPEC-0349-spec-detached-proof-uninitialized-gitlink.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: ".aai/scripts/check-role-output.mjs:881-890 (gitlink branch) + 799-817; TEST-5440 rc=0 (re-run by reviewer); RED log red-20261208T204800Z.log:8 shows 'unsupported proof input: vendor/sub'" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "check-role-output.mjs:804-806 testedPin !== candidatePin; TEST-5441 rc=0; mutation-TEST-5441.txt RED" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "check-role-output.mjs:815 readdirSync(file).length === 0 on both checkouts; TEST-5442 rc=0 (asserts Git-status-hidden premise first); reviewer probe P3 (initialized nested repo in publication) refuses 'gitlink directory is not empty at vendor/sub'" }
      - { ac: Spec-AC-04, call: compliant,
          citation: "check-role-output.mjs:800-803 single stage-0 gate, 809-814 lstat shape; TEST-5443 rc=0; reviewer probe P1 (blob in publication, gitlink in proof) refuses 'not a single stage-0 gitlink ... at vendor/sub'" }
      - { ac: Spec-AC-05, call: compliant,
          citation: "non-gitlink inputs still reach readProofInput unchanged (check-role-output.mjs:891-895); full tests/skills/test-aai-role-output.sh rc=0 (reviewer run); mutation-TEST-5109.txt RED" }
  code_quality:
    verdict: pass
    findings: []
  cannot_verify:
    - { claim: "Suite passes on Linux and Windows (Git Bash) CI, including the gitlink fixture's clone of a pin to a non-existent commit and MSYS path conversion of --proof-root",
        closes_with: "green CI run of test-aai-role-output.sh on ubuntu and windows legs at the PR head" }
    - { claim: "A Windows directory junction at the gitlink path is refused (relies on Node lstat reporting junctions as symbolic links); the symlink variant of TEST-5443 is skipped on Windows_NT by design",
        closes_with: "a Windows-only probe creating a junction (mklink /J) at vendor/sub and observing exit 1" }
    - { claim: "The orchestrator merge step stops on the checker's nonzero exit (spec residual risk; contract unchanged by this diff)",
        closes_with: "a test that drives the SUBAGENT_PROTOCOL merge step end to end" }
    - { claim: "The detached --proof-root path itself was not exercised for THIS ride (validated through the ordinary checker path at the committed HEAD, disclosed; fu-detached-sweep-test-runs-dirty)",
        closes_with: "a detached Validation PASS on a repo with an uninitialized submodule once the test-runs.jsonl exclusion is fixed" }
  overall: pass
```

## Scope and spec

- Branch `fix/detached-proof-gitlink`, `git diff origin/main...HEAD`: `.aai/scripts/check-role-output.mjs` (+47/-1), `tests/skills/test-aai-role-output.sh` (+127), `CHANGELOG.md` (+4), the issue and spec drafts, `docs/INDEX.md` (hook-regenerated rows for the new drafts), ledger appends. Plus uncommitted `docs/ai/EVENTS.jsonl` (+8) and `docs/ai/decisions.jsonl` (+2) appends.
- Frozen spec: `docs/specs/SPEC-0349-spec-detached-proof-uninitialized-gitlink.md` (spec-lint rc=0, mutation-gate GATE PASS 5 rows, rc=0).
- No coaching in the dispatch: the orchestrator gave focus areas and disclosed context but did not pre-rate findings or exclude scope.

## AC table walk

| Spec-AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | Gitlink branch `check-role-output.mjs:881-890`, `verifyGitlinkInput` 799-817. TEST-5440 rc=0 by selector (reviewer re-run). RED log line 8 shows the pre-change `unsupported proof input: vendor/sub`. |
| Spec-AC-02 | compliant | `testedPin !== candidatePin` at 806. TEST-5441 rc=0. The mutation record is RED. |
| Spec-AC-03 | compliant | `readdirSync(file).length === 0` at 815, on both checkouts. TEST-5442 rc=0 and asserts the Git-hidden premise first. Reviewer probe P3 (`git init` inside publication `vendor/sub`) refuses with `gitlink directory is not empty at vendor/sub`. |
| Spec-AC-04 | compliant | The single stage-0 gate at 800-803 and the lstat shape check at 809-814. TEST-5443 rc=0. Reviewer probe P1 (proof gitlink, publication blob) refuses with `gitlink input is not a single stage-0 gitlink in both checkouts at vendor/sub`. |
| Spec-AC-05 | compliant | A non-gitlink path falls through to the unchanged `readProofInput` comparison at 891-895. The whole `test-aai-role-output.sh` suite rc=0 (reviewer run). The TEST-5109 mutation record is RED. |

TEST-xxx entries: TEST-5440..5443 exist, are wired into `main()` and have selector aliases. The reviewer ran each selector and the whole suite: all rc=0. Mutation records exist for all five rows. `mutation-gate` rc=0. The declared sed fragments appear verbatim in the source.

Deviations from the frozen spec: none found.
- `GITLINK_MODE`, `testedPin`/`candidatePin`, `readdirSync(file).length === 0` and `stat.isDirectory() && !stat.isSymbolicLink()` are written exactly as the spec binds them.
- ENOENT is rethrown naming the path.
- The `ls-files --stage -z` read runs once per checkout.
- The order of the existing checks (clean status, hidden flags, ledger prefix, input-set equality, report binding) is unchanged.
- CHANGELOG heading count = 1.

## Code quality

No BLOCKING and no NON-BLOCKING findings.

Checked against the dispatch focus list, with reviewer probes run against scratch copies of the kept TEST-5440 fixture (`/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/review/`):
- **Path parsing with `-z`.** Path keys come from `git ls-files -z` for both the input set and the stage map, so the keys are identical and unquoted. A probe with gitlink paths containing a space, a TAB, a newline and non-ASCII characters parsed every path correctly, and each key matched the `--cached` set.
- **sha256 object format.** The `[0-9a-f]+` regex parses 64-hex index records (probe confirmed). See INFO-2 for a pre-existing limit.
- **Gitlink on one side, blob on the other.** The `some(mode === GITLINK_MODE)` trigger covers both sides, and `single()` fails on the blob side (probe P1 refuses). If publication drops the gitlink entirely, the input set differs and the handoff refuses (probe P2).
- **Unmerged entries.** The input `Set` deduplicates them. The stage map refuses them through `single()` (TEST-5443).
- **Proof-side wrong shapes.** Probes covered a regular file (P6, ` T`), a missing path (P7, ` D`), a symlink (P5) and an empty subdirectory (P8). The unchanged status check refuses P5-P7, and the new emptiness check refuses P8. All four exit 1.
- **Symlinks and junctions.** `lstatSync` never follows the final component. The Windows junction case is listed under cannot_verify.
- **TOCTOU.** Not a concern here: the proof is an orchestrator-owned, detached and immutable checkout.
- **Non-gitlink behavior.** It is unchanged except for two extra `ls-files --stage -z` subprocesses. They read the same index as the `inputs()` call that runs just before, and `gitOut` uses `maxBuffer` 64 MiB.
- **Tests.**
  - Every refusal path goes through `|| GL_RC=$?` under `set -euo pipefail`.
  - The one pipe (`ls-files | wc -l | tr`) has full-consuming readers.
  - There is no `rm -rf` on a variable. Deletions are `rm -f "${GL_PROOF:?}/..."`, `rm -f "${sub:?}"` and `rmdir "${sub:?}"`.
  - `run_in_handoff_fixture` checks that the root is absolute before `cd`.
  - The symlink variant is skipped on `OS=Windows_NT`.
  - There are no restoring Git commands.

INFO (no failure mode that gates; no disposition required):
- INFO-1 (`check-role-output.mjs:811,815`). A non-ENOENT error is rethrown as a raw Node message. Examples: ENOTDIR when a parent component of the gitlink path is a regular file, or EACCES from `readdirSync`. The checker still exits 1 with `E-VALIDATION-PROOF`. On Windows, though, the message shows the absolute path with backslashes (`vendor\sub`), not the repository-relative `vendor/sub`.
- INFO-2. This is pre-existing and outside the scope: `verifyValidationProof` requires `HEX40` for `--proof-head` and `--proof-base`, so sha256-object-format repositories cannot use the detached handoff at all. The new parser's sha256 tolerance is therefore moot today.
- INFO-3. This is telemetry outside the scope's code. The uncommitted EVENTS append `check_verdict role=validation` (23:20:05Z) carries `head 29271bfd…`, which is the r1 dispatch head. The verdict it closes is the r2 PASS at `dafb0e95`. `append-event.mjs` documents check events as telemetry that `lib/recheck.mjs` does not read, so nothing gates on it. The orchestrator may still want to know that the stamp attributes r2's verdict to r1's head.
- INFO-4. In `stat.isDirectory() && !stat.isSymbolicLink()`, the second conjunct is redundant on an `lstat` result. The spec binds that wording as a mutation anchor, so it stays.

## Disclosed orchestrator context

1. **The sweep flake.**
   - The r2 report and the decisions.jsonl record agree on the facts:
     - The sweep `test-20261208-224504` at `dafb0e95` had rc=1.
     - The only failure was TEST-443 in aai-follow-ups (`Unexpected end of JSON input`).
     - The single by-suite rerun was green.
     - Follow-up `fu-follow-ups-test443-empty-json` (P2) is filed.
   - The decision record says the sweep obligation stays formally owed and that the record is the disclosed acceptance. That matches the r2 report's own wording, so the record does not misstate anything.
2. **The `--proof-root` handoff.** It went unused because of `fu-detached-sweep-test-runs-dirty` (P1, filed). The r2 report discloses this. As a consequence, this ride validated the gitlink feature only through the test suite and probes, never through a live detached handoff (see cannot_verify).

## Ledger appends

- On `origin/main...HEAD`, the EVENTS.jsonl and decisions.jsonl diffs are pure appends at the end of the file. The uncommitted `git diff` appends are also pure tail additions. No existing line is modified.

## cannot_verify

See the YAML block. In short:
- No CI on Linux or Windows has run yet.
- The Windows junction case is unprobed.
- The orchestrator's merge-stop on a nonzero exit is not tested.
- No live detached handoff was exercised for this ride.

## Warning dispositions

None: no NON-BLOCKING findings. The INFO items need no disposition.

## Next steps

- Stage this report with the scope's next commit (H4).
- Watch the Windows leg of CI for TEST-5440..5443.

```yaml
review:
  scope: "git diff origin/main...HEAD (origin/main 4e40416b, head e274ebe3)"
  spec: docs/specs/SPEC-DRAFT-spec-update-prunes-stale-remote-branches.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/aai-update.mjs:516-547, :692; TEST-9441 green (rerun in this review)" }
      - { ac: Spec-AC-02, call: compliant, citation: "aai-update.mjs:541-544, renderPrune; TEST-9442 green for its fixture (refs/aai refspec, no overlapping source)" }
      - { ac: Spec-AC-03, call: compliant, citation: "dry-run returns before syncStep; TEST-9443 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "aai-update.mjs:522-546 skip paths; TEST-9444 green (5 arms)" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-9445 green with bash and pwsh present locally; compareRuns SKIP insertion test.mjs:2391-2394" }
      - { ac: Spec-AC-06, call: compliant, citation: ".aai/SKILL_UPDATE.prompt.md:40-42; TEST-9446 green" }
      - { ac: D2-scope-text, call: non-compliant, citation: "D2 says a configured refspec into refs/heads/* or any other namespace is never fetched by this step and the fetch can change nothing outside refs/remotes/origin/; git's opportunistic remote-tracking update rewrites such refs (finding B1)" }
      - { ac: confirmed-scope, call: compliant, citation: "aai-update.mjs -> Will do 1+2; SKILL_UPDATE/product doc -> Will do 2 relay (D7); tests/ledger/TEST-012/TEST-3998 -> Will do 3 tests; CHANGELOG, USER_GUIDE -> Will do 3; intake/spec/INDEX/roadmap/EVENTS -> ceremony; Behaviour changes line covers the extra fetch" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/aai-update.mjs, line: 534,
          issue: "fetch with command-line refspecs still runs git's opportunistic update through every CONFIGURED remote.origin.fetch refspec whose source matches a fetched ref, so the filter at :529 does not keep writes inside refs/remotes/origin/",
          failure_scenario: "target has remote.origin.fetch '+refs/heads/keep:refs/heads/keep' (or '+refs/heads/*:refs/remotes/mirror/*') and an unpushed local commit on keep; a real /aai-update force-resets local keep to origin's commit (local commit only in reflog) / creates refs/remotes/mirror/*. Reproduced against e274ebe3 by calling pruneOrigin directly (repro below). Fix: add '--refmap=' (verified: no opportunistic update, prune still removes stale origin refs)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/aai-update.mjs, line: 534,
          issue: "submodule recursion is not disabled; git passes --prune to submodule fetches, which use the submodule's own unfiltered refspecs",
          failure_scenario: "submodule.recurse=true (global) and a submodule with '+refs/aai/*:refs/aai/*' plus local refs/aai/marker: the update deletes refs/aai/marker in the submodule and fetches every submodule over the network inside the 120 s budget. Reproduced; '--no-recurse-submodules' prevents it (verified)" }
      - { rank: NON-BLOCKING, file: tests/skills/lib/aai-update.test.mjs, line: 2564,
          issue: "TEST-9442 name claims 'nothing outside refs/remotes/origin changes' but its fixture only configures a refspec whose source (refs/aai/*) is never fetched, so the B1 path is unexercised",
          failure_scenario: "B1 ships green: the fixture has no configured refspec whose source overlaps refs/heads/*; add '+refs/heads/keep:refs/heads/local-keep'-style or '+refs/heads/*:refs/remotes/mirror/*' to the extra fixture so the assertion proves the claim" }
  cannot_verify:
    - { claim: "Real https/ssh fetch behaviour (credential helpers such as Git Credential Manager GUI, ssh passphrase/host-key prompts on /dev/tty) ends within 120 s and never leaves a lingering child on Windows (spawnSync timeout kills only git, not ssh/git-remote-https grandchildren)", closes_with: "a manual run on Windows and macOS against an ssh origin with an encrypted key and no agent" }
    - { claim: "Windows git argv/CRLF handling of pruneOrigin", closes_with: "the Windows CI leg (Pester + node suite) green on this head; not run here" }
    - { claim: "Older git (<2.29) with a negative refspec in config: passing '^...' on the command line fails the fetch -> SKIP (acceptable), but behaviour not exercised", closes_with: "a fixture with a negative refspec, or a stated minimum git version" }
    - { claim: "Existing suites stay network-free: test-aai-update-check.sh TEST-003 now runs a real detached update in a target whose origin is https://example.invalid without GIT_ALLOW_PROTOCOL, so the new fetch does a DNS lookup of a reserved .invalid name (no data leaves)", closes_with: "GIT_ALLOW_PROTOCOL=file in that suite, or acceptance as harmless" }
  overall: fail
```

# Code review: update-prunes-stale-remote-branches

security_relevant: false

- Scope: `git diff origin/main...HEAD` in `/Users/ales/Projects/aai-worktrees/update-prune`, branch `change/update-prunes-stale-remote-branches`, origin/main `4e40416b`, head `e274ebe3`.
- Spec: `docs/specs/SPEC-DRAFT-spec-update-prunes-stale-remote-branches.md` (frozen).
- Dispatch note: the dispatch prompt listed areas to "look hard at"; that is a focus list, not severity pre-rating or exclusion. The full scope was reviewed anyway.

## AC table walk

All six Spec-AC rows are compliant and their selectors were re-run green in this review
(`env -u AAI_ROLE bash tests/skills/test-aai-update-node.sh test_9441..test_9446`, each rc=0;
`test-aai-hook-installer-docs.sh test_3998_docs` rc=0; pwsh present at /opt/homebrew/bin/pwsh so
TEST-9445 ran both launchers). Prompt bytes check: SKILL_UPDATE 3890 -> 4078 (+188) with
/usr/bin/wc -c, matching the ledger entry and the TEST-012 checkpoint 94767 -> 94955.

Deviation from frozen spec text: D2 states that a configured refspec into `refs/heads/*` or any
other namespace "is never fetched or pruned by this step" and the product doc says the fetch "can
remove nothing outside that namespace". Removal is indeed confined (prune uses only the
command-line refspecs), but writes are not: see B1. Confirmed Scope: every changed path maps to a
Will do item or ceremony; no unannounced extra.

## Findings

### B1 (BLOCKING): opportunistic remote-tracking update escapes the refspec filter

`.aai/scripts/aai-update.mjs:534`. When `git fetch` gets command-line refspecs it still maps each
fetched ref through every configured `remote.origin.fetch` refspec (the "opportunistic
remote-tracking branch update" since git 1.8.4). The filter at `:529` decides only what is passed
on the command line, so a configured refspec whose source matches `refs/heads/*` is still applied.

backed-by: repro `docs/ai/reviews/review-update-prunes-stale-remote-branches-20261219T020405Z-repro-B1.sh`
(`bash <it> <worktree-root>`; exits 1 on head e274ebe3 with "DEFECT: local branch keep was rewritten").
Outline (git 2.54.0, file transport, `pruneOrigin` imported from the head module):

```bash
git init -q --bare -b main origin.git        # main + keep pushed from a seed
git clone -q origin.git t
git -C t checkout -q -b keep origin/keep; echo l > t/l; git -C t add -A; git -C t commit -q -m "local work"; git -C t checkout -q main
git -C t config --add remote.origin.fetch '+refs/heads/keep:refs/heads/keep'
node --input-type=module -e "import {pruneOrigin} from '<worktree>/.aai/scripts/aai-update.mjs'; pruneOrigin(process.argv[1])" "$PWD/t"
git -C t log --format=%s -1 keep             # before: "local work"   after: "s" (origin's commit)
```

With `+refs/heads/*:refs/remotes/mirror/*` configured, the run creates `refs/remotes/mirror/keep`
and `refs/remotes/mirror/main`. Adding `--refmap=` to the fetch argv stops both effects and the
stale `refs/remotes/origin/*` refs are still pruned (verified by hand on the same fixture).

Remediation: add `'--refmap='` to `args` and extend the TEST-9442 fixture (see N2). The `const
args = ...` line is a mutation-contract line in D2, so the spec needs an additive-with-disclosure
amendment for the new argv. Disposition: remediate-in-tree.

### N1 (NON-BLOCKING): submodule recursion carries `--prune` into unfiltered submodule fetches

`.aai/scripts/aai-update.mjs:534`. git forwards `--prune` to submodule fetches, and those use the
submodule's own configured refspecs. Repro: with `submodule.recurse=true` in the global config
and a submodule holding `+refs/aai/*:refs/aai/*` and a local `refs/aai/marker`, one `pruneOrigin`
run deleted the submodule's `refs/aai/marker`. It also makes network fetches in every submodule
within the single 120 s budget. `--no-recurse-submodules` prevents it (verified). It is narrow
(a nested repository, opt-in config), but it is the same one-line argv change as B1.
Recommended disposition: remediate-in-tree together with B1.

### N2 (NON-BLOCKING): TEST-9442's name overstates what its fixture proves

`tests/skills/lib/aai-update.test.mjs:2564`. The name says "nothing outside refs/remotes/origin
changes". The fixture's extra refspec `+refs/aai/*:refs/aai/*` has a source the fetch never
receives, so the B1 path is never exercised and B1 passes green. Add an overlapping configured
refspec (for example `+refs/heads/keep:refs/heads/local-keep` or
`+refs/heads/*:refs/remotes/mirror/*`) to the `extra` fixture and keep the whole-ref comparison.
A mutation that drops `--refmap=` should turn it red. Recommended disposition: remediate-in-tree
with B1.

### INFO (no gate)

- `renderPrune` quotes with POSIX `'\''`, which is wrong for a PowerShell user if a branch name
  contains `'`. git allows that but it is rare.
- If the post-fetch `for-each-ref` fails (`read` returns null), `removed` counts every pre-fetch
  ref. That is a reporting-only edge.
- The SKIP line follows the doctor section with no heading or blank line, so it reads as part of
  `## Doctor field report`. That is cosmetic. Exit codes are unaffected: `pruneOrigin` catches
  everything and `renderPrune` cannot throw on its return shapes.
- `fetch.pruneTags=true` (global) and `remote.origin.pruneTags=true` were tested and left local
  tags intact under `--no-tags` on git 2.54. Older gits were not checked.
- `remote.origin.mirror` / `+refs/*:refs/*`: the filter rejects that refspec, so the run gives a
  SKIP. That is correct.
- The `-c gc.auto=0 -c maintenance.auto=false` flags are per-invocation only. TEST-9442 shows
  `.git/config` is byte-identical.
- TEST-3998 chain change: it accepts later ledger entries only when before equals the previous
  after and credit equals after minus before. Other entries cannot shift it. It is sound.
- Test hygiene in the new code: no `cd` inside command substitutions, no `| head` pipes. The
  fixtures use local bare repos over the file transport, `GIT_ALLOW_PROTOCOL=file` blocks the
  https arm, and the timeout and throw arms are injected.

## cannot_verify

See the YAML block: real ssh/https prompt and credential-helper behaviour within the 120 s timeout,
including lingering grandchildren on Windows; the Windows CI leg on this head; older git with
negative refspecs; and a DNS lookup of `example.invalid` that `test-aai-update-check.sh` TEST-003
now triggers.

## Warning dispositions (H6)

- N1: remediate-in-tree (same argv change as B1).
- N2: remediate-in-tree (fixture extension with B1).

## Next steps

1. Remediation: add `'--refmap='` and `'--no-recurse-submodules'` to the fetch argv. Amend D2's
   contract line (additive-with-disclosure) and the product doc command line. Extend the TEST-9442
   fixture with an overlapping configured refspec, record RED against the current head and a
   mutation row for the dropped `--refmap=`.
2. Re-validate the targeted suites (update-node, corpus TEST-3969/3970, parity TEST-3975), then
   re-review.

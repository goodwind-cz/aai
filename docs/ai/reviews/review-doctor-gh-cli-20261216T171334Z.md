```yaml
review:
  scope: "git diff origin/main...HEAD (HEAD 73ecdb79), restricted to .aai/scripts/aai-doctor.mjs, .aai/scripts/lib/platform-adapter.mjs, .aai/scripts/intake-doc-submit.mjs, tests/skills/test-aai-doctor.sh, tests/skills/lib/intake-doc-pr.test.mjs, tests/skills/test-aai-intake-doc-pr.sh, tests/skills/suite-map.yaml, CHANGELOG.md, docs/product/aai-doctor.md, docs/issues/ISSUE-0160-doctor-gh-cli.md, docs/specs/SPEC-0384-spec-doctor-gh-cli.md"
  spec: docs/specs/SPEC-0384-spec-doctor-gh-cli.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/aai-doctor.mjs:848-850; TEST-9120 rc 0 (re-run by reviewer)" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/aai-doctor.mjs:838-848; TEST-9121 rc 0, stub argv log asserted exactly 'auth status' x2" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/scripts/aai-doctor.mjs:832; TEST-9122 rc 0 (gitlab, local bare path, dev.azure.com)" }
      - { ac: Spec-AC-04, call: compliant, citation: ".aai/scripts/aai-doctor.mjs:806-812,820-823,844-847; TEST-9123 rc 0 (SKIP in 6s; no-adapter SKIP exit 0)" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/intake-doc-submit.mjs:307-311; TEST-9124 rc 0" }
      - { ac: Spec-AC-06, call: compliant, citation: "tests/skills/suite-map.yaml:534; CHANGELOG.md:33; docs/product/aai-doctor.md:147; TEST-9125 rc 0" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to a Will do item or Behaviour changes line (see body)" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/aai-doctor.mjs, line: 849,
          issue: "catHostCli assumes the loaded adapter exports hostCliLine/HOST_CLI_FEATURES; a loadable adapter from before this change throws an uncaught TypeError, and runDoctor has no per-category guard, so the whole doctor crashes",
          failure_scenario: "new aai-doctor.mjs next to the origin/main lib/platform-adapter.mjs (interrupted /aai-update, hand-copied layer), GitHub origin, gh absent: 'TypeError: adapter.hostCliLine is not a function', rc 1, no category printed. backed-by: repro in body (scratchpad stale-adapter fixture)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/aai-doctor.mjs, line: 849,
          issue: "an offline machine or a gh multi-account with one stale token makes `gh auth status` exit non-zero; CAT-23 then says 'not authenticated; run gh auth login'",
          failure_scenario: "laptop offline, gh signed in: doctor reports DEGRADED with a wrong remedy" }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-doctor.sh, line: 669,
          issue: "TEST-015 and TEST-4124 run the doctor on this repo with the real PATH, so the suite now spawns the real `gh auth status` (network, up to 5 s each) and accepts PASS/WARN/SKIP",
          failure_scenario: "slow or offline CI runner: two extra 5 s waits per doctor-suite run; result is non-deterministic across hosts (count still stable)" }
  cannot_verify:
    - { claim: "Windows: Azure with az absent is reported as cli_missing", closes_with: "a Windows run: azSpawnSpec routes az through cmd.exe, which exits 9009 with no spawn error, so authStatus returns 'unauthenticated' and CAT-23 says 'not signed in; run az login' (pre-existing adapter semantics, not changed here)" }
    - { claim: "Windows: the 5 s timeout ends a hung az probe", closes_with: "a Windows run with a hanging az.cmd: the timeout kills cmd.exe, not necessarily the az grandchild" }
    - { claim: "real gh: `gh auth status` exit codes match the ok/unauthenticated mapping across gh versions and multi-account setups", closes_with: "manual run against real gh versions; tests use a stub" }
    - { claim: "aai-live rendering of the new refusal text (backticks, URL) in the submission row", closes_with: "aai-live UI check; the parser lib/live-project-submit.mjs:54 takes the single line verbatim, so parsing itself is unaffected" }
  overall: fail
```

# Code review: doctor-gh-cli (CAT-23 Host CLI + named intake refusal)

security_relevant: false

- Scope: `git diff origin/main...HEAD` in `/Users/ales/Projects/aai-worktrees/doctor-gh-cli`, HEAD `73ecdb79`, branch `fix/doctor-gh-cli`; STATE `worktree.user_decision: worktree`, base `main`. Paths: the eleven listed in the dispatch. Also in the branch diff and mapped below: `docs/INDEX.md` (generated), `docs/ai/EVENTS.jsonl`, `docs/ai/decisions.jsonl` (ride telemetry).
- Spec: `docs/specs/SPEC-0384-spec-doctor-gh-cli.md` (frozen). Intake: `docs/issues/ISSUE-0160-doctor-gh-cli.md`.
- Dispatch coaching: the prompt listed areas "worth independent judgement" and explicitly did not pre-rate them; no characterization of expected findings. Full scope reviewed.

## Verdict 1: spec_compliance = pass

| AC | Call | Citation |
|---|---|---|
| Spec-AC-01 | compliant | WARN built at aai-doctor.mjs:849-850 from `hostCliLine` + `HOST_CLI_FEATURES`; TEST-9120 rc 0 (reviewer re-ran) |
| Spec-AC-02 | compliant | runner/authStatus at :838-848; TEST-9121 rc 0; stub argv log asserted line-for-line `auth status`, exactly two calls |
| Spec-AC-03 | compliant | gate at :832 (`legacy`, `mismatch`, not github/azure); TEST-9122 rc 0 (gitlab, local bare-repo path, Azure with no az) |
| Spec-AC-04 | compliant | timeout runner :838-842, SKIP :844-847, import guard :806-812 / :820-823; TEST-9123 rc 0 (SKIP after 6 s; no adapter gives SKIP, exit 0) |
| Spec-AC-05 | compliant | intake-doc-submit.mjs:307-311; TEST-9124 rc 0 (stderr carries the exact `hostCliLine` text; no intake branch pushed) |
| Spec-AC-06 | compliant | suite-map.yaml:534, CHANGELOG.md:33, product doc CAT-23 section; TEST-9125 rc 0 |
| confirmed-scope | compliant | see mapping below |

Checks the reviewer ran: all six Test Plan commands (`env -u AAI_ROLE`), rc 0 each. `spec-lint` LINT PASS. `mutation-gate --spec` GATE PASS 6 rows.

Confirmed Scope mapping:
- `aai-doctor.mjs`: Will do 1 and 2.
- `lib/platform-adapter.mjs`: the shared remedy wording for Will do 1 and 3.
- `intake-doc-submit.mjs`: Will do 3.
- The doctor suite, the intake-doc-pr test and runner, and `suite-map.yaml`: Will do 4.
- `CHANGELOG.md` and the product doc: the Behaviour changes line.
- Intake and spec: the item itself.
- `INDEX.md`, `EVENTS.jsonl` and `decisions.jsonl`: generated output or ride telemetry.

No unmapped path. Won't do is respected: nothing installs gh or handles auth, submission flow is unchanged, and no new Azure code is added (Azure goes through the existing `authStatus('azure')`).

Deviations from the frozen spec: none found. D2's `--json` detail `{ platform, cli, auth, timeout_ms }` matches. The SKIP path adds an `error` key and sets `auth: null`. That is additive, not a deviation.

## Verdict 2: code_quality = fail

### B1 (BLOCKING): a stale adapter crashes the whole doctor
- Location: `.aai/scripts/aai-doctor.mjs:849` (and the `adapter.HOST_CLI_FEATURES` read at :850).
- Issue: the dynamic import guard (:806-812) covers only an adapter that fails to load. An adapter that loads but predates this change has `resolvePlatform` and `authStatus` but no `hostCliLine`. Whenever gh is missing or unauthenticated, `adapter.hostCliLine(...)` throws `TypeError`. `runDoctor` (:1288-1312) builds its array with no per-category guard, so the exception ends the process. Every other category is lost too.
- Failure scenario: a downstream layer with the new `aai-doctor.mjs` and the previous `lib/platform-adapter.mjs` hits this. Two ways to get there: an interrupted `/aai-update`, or a hand-copied doctor. These are the "partial copy of the layer" D2 explicitly says must degrade. The doctor is the tool run exactly when the layer may be broken.
- backed-by (repro): copy `.aai/scripts/` from this branch into a scratch dir, then replace `lib/platform-adapter.mjs` with `git show origin/main:.aai/scripts/lib/platform-adapter.mjs`. Add `git init` with origin `https://github.com/acme/x.git`. Run with a PATH holding only node and git: `node .aai/scripts/aai-doctor.mjs --root <dir>`. Result: `TypeError: adapter.hostCliLine is not a function`, rc 1, no report. With the branch's adapter restored, the same run prints `CAT-23 WARN github: the GitHub CLI (gh) is not installed ...`, rc 0. Fixture path: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/stale-adapter`.
- Recommended fix (implementer's call): treat an adapter without the needed exports as unavailable. One option is to SKIP when `typeof adapter.hostCliLine !== 'function'` or the other used exports are missing. Another is to wrap `catHostCli`'s body in try/catch that returns SKIP. Add a regression arm to TEST-9123 that uses the origin/main adapter.
- Why BLOCKING: this hazard is introduced by the feature, inside the degrade path the spec promises. The fix is small and one more round is cheap.

### N1 (NON-BLOCKING, P3): "not authenticated" can be the wrong cause
- Location: `.aai/scripts/aai-doctor.mjs:849`.
- `authStatus` maps every non-zero `gh auth status` to `unauthenticated`. Offline, or with gh's multi-account mode holding one expired token, gh exits non-zero while the user is signed in. CAT-23 then advises `gh auth login`.
- The same mapping already drives the intake refusal, so this is pre-existing token semantics surfaced in a new place.
- Recommended disposition: (d) accepted residual. Reason: it is P3 wording strength, nothing bites beyond a possibly misdirected remedy, and the WARN is still a true "gh not usable right now". Or file a follow-up if the owner wants offline detection.

### N2 (NON-BLOCKING, P3): two existing doctor tests now spawn the real gh
- Location: `tests/skills/test-aai-doctor.sh:669` (TEST-015) and :3221 (TEST-4124).
- Both run the doctor on this repo with the inherited PATH. That now spawns the real `gh auth status`: a network call, up to 5 s each. The tests accept any CAT-23 status, so they stay deterministic in count but not in latency.
- The round-1 validator raised this as N2 too.
- Recommended disposition: promote to a follow-up (`fu-doctor-suite-real-gh-probe`, P3). The fix is to run those two cases with a PATH lacking gh, or with a stub.

### Other areas the dispatch asked about: no defect found
- **Platform gating.** A recorded platform wins over an unknown host, consistent with D5. A record that contradicts a detected host gives null. Recorded `none` or `unknown`, and no-origin, give null. Legacy (unknown or absent remote with no record) gives null.
- **Runner wrapper.** It keeps authStatus's argv, `stdio` and `env`, and forces only `timeout`. `ETIMEDOUT` and other non-ENOENT errors are recorded once and give SKIP. ENOENT still gives `cli_missing`. The Azure two-probe chain stops at the first failure, so the worst case is one 5 s timeout.
- **Top-level await.** Nothing in `.aai/` or `tests/` `require()`s `aai-doctor.mjs`, so ERR_REQUIRE_ASYNC_MODULE cannot bite. Importing the adapter has no side effects: pr-platform.mjs guards its `main` with `isMain`.
- **Refusal text consumers.** `lib/live-project-submit.mjs:54` takes `INTAKE SUBMIT REFUSE (.+)` verbatim, on one line. The new message is single-line and under 1000 chars. No test or script matches the old `host authentication <token>` text, and `aai-release.mjs` keeps its own messages (out of scope per spec).
- **Test realism.** The stub PATH holds only node and git symlinks. `/bin/sleep` is run via `exec`, so the timeout leaves no orphan. `rm -f "${fx:?}/..."` is guarded. The 20 s bound against a 5 s timeout leaves headroom for CI load. TEST-9124 confines PATH so a real gh cannot be reached.
- **Docs.** The CHANGELOG uses the per-entry `## [unreleased] — <title>` heading. The product doc correctly narrows "zero network" to the CAT-23 probe. Its "Azure: `az account show`" note omits `az extension show`, which is local and harmless.

## cannot_verify
1. **Windows, Azure with no az.** The claim that a missing az reads as `cli_missing` cannot be checked here. `azSpawnSpec` spawns `cmd.exe /c az`, which exits 9009 with no spawn error, so CAT-23 would say "not signed in; run az login". The mapping is pre-existing and unchanged by this diff. Closes with: a Windows run.
2. **Windows, hung az.** The 5 s timeout kills `cmd.exe`, but possibly not the `az` grandchild. Closes with: a Windows run with a hanging az.cmd.
3. **Real gh.** Tests use a stub, so the ok/unauthenticated mapping is unchecked across gh versions and multi-account setups. Closes with: a manual run against real gh.
4. **aai-live display.** Parsing is unaffected, but how aai-live renders the new refusal text (backticks, URL) is unchecked. Closes with: a UI check.

## Warning dispositions (H6)
- N1: recommended (d) accepted residual. accepted residual: P3 wording strength, the WARN remains a true "gh not usable now"; no false record.
- N2: recommended (b) follow-up `fu-doctor-suite-real-gh-probe` (P3); the orchestrator records it.

## Next steps
1. Remediate B1, with a RED-first regression arm that uses the origin/main adapter. Then re-run TEST-9120..9125 and the doctor suite.
2. Re-review.

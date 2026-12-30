review:
  scope: git diff origin/main...HEAD (fix/wrapper-run-reuses-earlier-pass)
  spec: docs/specs/SPEC-DRAFT-spec-wrapper-run-reuses-earlier-pass.md
  spec_compliance: {verdict: pass}
  code_quality: {verdict: pass, findings: 2 NON-BLOCKING}
  overall: pass

AC walk: Spec-AC-01..06 compliant (TEST-3373..3377 re-run green here). Variable table held against
aai-run-tests.sh (exports at 504, 511, 518, 530, 556, 1014-1021, 1066, 1085) and test-framework.sh
(54, 733-740, 1474): complete and accurate. confirmed-scope: suite-map.yaml glob maps to the
implementation plan (selection of the reuse suite on a wrapper change), not named in Will do: NB-2.
Mutations on a scratch copy of TEST-3374 (endsWith, digits, parent, start-presence, xdg tail): all bitten.
security_relevant: false

## Findings (first round, head 20cc9616)

- NB-1 NON-BLOCKING, tests/skills/lib/suite-reuse.test.mjs TEST-3374 (rule at .aai/scripts/lib/checkout-trace.mjs:37): the owner-id regex end anchor was not pinned. Scenario: AAI_TEST_OWNER=aai-1-2-0badf00dx with a matching TMPDIR is taken as per-run and reuses; a scratch mutation dropping `$` still passed. Disposition: remediate in tree (add a case).
- NB-2 NON-BLOCKING, tests/skills/suite-map.yaml:2048: the aai-run-tests.sh glob is in the implementation plan but not in Will do / Behaviour changes. Scenario: none that fails; a scope reader finds an unannounced path. Disposition: no action, mention in the PR.
- NB-3 NON-BLOCKING, tests/skills/test-aai-suite-reuse.sh test_3373 ("another temp base"): it also changes AAI_RESIDUE_SANDBOX, so the miss could come from either variable. Scenario: the TMPDIR-parent rule could regress unseen in this test; TEST-3374 isolates it. Disposition: no action.
- No BLOCKING findings.

## cannot_verify

- Linux (PLAYWRIGHT_BROWSERS_PATH) and Windows/Git Bash (BASH_ENV) wrapper runs behave as the table says: closes with CI on those legs or a hand run twice.
- Verification steps "every suite of suite-reuse.json twice through the wrapper" and the full sweep: closes with that sweep (out of scope here).
- mutation-gate --require-evidence exit 0: closes with running mutation-gate.mjs (writes evidence, not run read-only).

## Re-check of b29ee72e (diff 20cc9616..b29ee72e), 2026-12-30 12:18Z to 12:19Z

Changed: one case in TEST-3374, `'an owner id with a tail': { AAI_TEST_OWNER: `${next.AAI_TEST_OWNER}x` }` (plus EVENTS lines). The case is right: the owner has the minted form plus a tail, TMPDIR and XDG still carry the matching hex, so without the end anchor the identity would be equal and give REUSE, and the case expects RUN. On a scratch copy, dropping the `$` anchor now fails TEST-3374 (before: passed); the unmutated test passes, also through test_3374_per_run_values in the checkout. NB-1 is closed. Verdicts unchanged: spec_compliance pass, code_quality pass, overall pass; NB-2 and NB-3 stand. security_relevant: false

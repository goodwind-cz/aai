# Code review: security-audit-with-remediation (round 2)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `311e3dcf166ab0311d5209df9c4662f2cff4419c...1c53c73a8bded6a7924775c8ec50affa26effa29` (worktree mode, detached checkout, clean tree).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (frozen; amended after round 1, unsigned and tracked by fu-amend-security-audit-with-remediation).

security_relevant: true

```yaml
review:
  scope: 311e3dcf166ab0311d5209df9c4662f2cff4419c...1c53c73a8bded6a7924775c8ec50affa26effa29
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-audit-core.mjs secretFindings: every token on the line decides; TEST-9501 green; round 1 B4 replay ok" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs scanHistorySecrets; TEST-9502 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs affectedOf, inRange; TEST-9503 green; gap N1" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs scanAdvisories; TEST-9504 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "security-audit-core.mjs scanShell, scanNode; TEST-9505 green" }
      - { ac: Spec-AC-06, call: non-compliant, citation: "security-audit.mjs:84; security-advisories.mjs:256-264, 320, 354 (B1, B2, B3): names listed or known as private are sent" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs red, green, checkFixed; TEST-9507 green; gap N2" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs verify, requireNoOpenBatch; TEST-9508 green; gap N3" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 36 changed paths map to Will do 1 or 2 or Behaviour changes 1; indexes, catalog, factory-report, overview, roadmap, ledgers and the round 1 review report are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/security-audit.mjs, line: 84, issue: "a second --private replaces the first one without a word", failure_scenario: "--private @acme --private corp-x sends @acme/w" }
      - { rank: BLOCKING, id: B2, file: .aai/scripts/lib/security-advisories.mjs, line: 354, issue: "a package this repository defines is held back only for npm", failure_scenario: "pyproject.toml or setup.cfg defines corp-core, a requirements file has corp-core==1.0: corp-core is sent" }
      - { rank: BLOCKING, id: B3, file: .aai/scripts/lib/security-advisories.mjs, line: 320, issue: "a private Python index is missed when it comes from an included file or is written -i<url>", failure_scenario: "requirements-dev.txt with -r requirements.txt, which sets --index-url: corp-dev is sent" }
      - { rank: NON-BLOCKING, id: N1, file: .aai/scripts/lib/security-advisories.mjs, line: 345, issue: "spellings of D4 sources are missed and the part is still complete", failure_scenario: "script src=//cdnjs.cloudflare.com/ajax/libs/jquery/1.9.0/..., or Dockerfile_web: no component, no note, NOTHING OPEN" }
      - { rank: NON-BLOCKING, id: N2, file: .aai/scripts/security-audit.mjs, line: 403, issue: "a package that is no longer looked up counts as fixed", failure_scenario: "the lock entry loses its resolved field, same vulnerable version: GREEN" }
      - { rank: NON-BLOCKING, id: N3, file: .aai/scripts/security-audit.mjs, line: 422, issue: "a started batch cannot be closed when an item goes away by itself", failure_scenario: "another change removes the file of an open item: red, verify, revert and propose are all refused" }
      - { rank: NON-BLOCKING, id: N4, file: .aai/scripts/security-audit.mjs, line: 151, issue: "a --private entry that matches nothing is named only after the lookup", failure_scenario: "--private acme with @acme/w in use: the name is sent, then the note appears" }
      - { rank: NON-BLOCKING, id: N5, file: .aai/scripts/lib/security-advisories.mjs, line: 409, issue: "a package name with the shape of a secret is sent", failure_scenario: "a token pasted as a dependency key in package.json goes to the advisory server" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape, including last_known_affected_version_range", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "the full sweep is green at this head", closes_with: "the validation round that follows; the last recorded sweep is on an earlier head with rc 1" }
  overall: fail
```

## Round 1 findings

Fixed: B1 to B4 (round 1 repro replayed on this head, exit 0), B5 (batch.json uses atomicWrite and loadOrDegrade), N1 to N7 (code read; the new cases in TEST-9501, 9503, 9505, 9506 and 9507 pass).

## Blocking findings

One repro shows all three with a loopback server and invented names. It exits 1:
backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev-r2/repro-r2-blocking.mjs (output in repro-r2-blocking.log beside it).
All three break Spec-AC-06 and D4. A sent name cannot be taken back.

- B1, `security-audit.mjs:84`. The option is assigned, not added to. `--private @acme --private corp-x` keeps only corp-x and sends `@acme/w`. The notes name corp-x as held back and say nothing about @acme. Fix: collect the values of all occurrences, or refuse a repeated option.
- B2, `security-advisories.mjs:256-264, 354`. D4 and the product doc say that a package this repository defines is not sent. The code reads names only from package.json and npm lock files and applies them only to npm. `corp-core` from pyproject.toml or setup.cfg is sent; with setup.cfg coverage is `complete` and there is no note. Fix: read the project name from pyproject.toml, setup.cfg and, where it is a plain string, setup.py.
- B3, `security-advisories.mjs:320`. The index test looks only at lines of the same file and needs a word boundary after `-i`. pip applies the index of an included file to the whole install, and accepts `-ihttps://...` (checked with the local pip parser, no network). `corp-dev` and `corp-a` are sent; the second case has coverage `complete`. Fix: follow `-r` and `-c` among the tracked files in both directions for the index setting, accept the glued form, and treat `--no-index` the same way.

## Non-blocking findings and recommended disposition

Seen with /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev-r2/probe.mjs and /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev-r2/probe2.mjs.

- N1 remediate in tree. Not seen and not named: script addresses that start with `//`, `Dockerfile_web` and `Dockerfile2` (D4 says `Dockerfile*`), jsdelivr `/combine/` addresses, and `uses` or `image` in a one-line YAML map. Read the first two; name the others as gaps or in the limits.
- N2 remediate in tree. `--green` should refuse when the item's package is still in the same file but was not looked up.
- N3 remediate in tree, or a follow-up P2. Today the only way out is to edit the ledger by hand. For example, let `--reverted` accept an item that has no RED and no GREEN record.
- N4 remediate in tree. Check the entries before the lookup and stop with exit 2 when one matches nothing.
- N5 remediate in tree. Hold back every name that matches `SECRET_PATTERNS`, with a note that does not show it.

## Information

- Line numbers in a tracked file with NUL bytes are too high, because each NUL counts as a line end.
- `execSync` with `/bin/rm` or `|&` is not reported; D5 can be read either way for the Node rules.
- A shell line of 60,000 `!` characters takes about 8 seconds.

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 pass. `test-aai-redact.sh`: exit 0.
- spec-lint exit 0. mutation-gate exit 0, 9 rows satisfied. product-doc-check exit 0.
- The tool ran over this repository with --offline, report in scratch: exit 0, the four local parts complete. No findings are given here.
- No network was used except loopback. No product file was changed.

## Next steps

Fix B1 to B3 with a failing test first for each, decide N1 to N5, then review again before the full validation round.

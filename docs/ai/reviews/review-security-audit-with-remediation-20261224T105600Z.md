# Code review: security-audit-with-remediation (round 1)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `16457c0322654e21f4798df5cf77db097c3e13f6...4c08a76e87a73ec48eb9f6cc7d4f82477c5b5f7f` (worktree mode, detached checkout; the uncommitted line in docs/ai/EVENTS.jsonl is outside the scope).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (frozen).

security_relevant: true

```yaml
review:
  scope: 16457c0322654e21f4798df5cf77db097c3e13f6...4c08a76e87a73ec48eb9f6cc7d4f82477c5b5f7f
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: non-compliant, citation: "security-audit-core.mjs:164-170, 287-290 (B4): a line with a placeholder token and a second secret gets status false-positive" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs:187-240; TEST-9502 green; own probe with interHunkContext, log.diffMerges and diff.relative set" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs:111-183; TEST-9503 green; gaps N1 and N2" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs:156-160; TEST-9504 green" }
      - { ac: Spec-AC-05, call: compliant, citation: "security-audit-core.mjs:466-524; TEST-9505 green for every fixture spelling; gap N4" }
      - { ac: Spec-AC-06, call: non-compliant, citation: "security-advisories.mjs:271, 328-330; security-audit.mjs:115-120 (B1, B2, B3): names known to be private are sent" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs:320-383; TEST-9507 green; gap N3" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs:258-266, 385-405; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps to Will do 1 or 2 or Behaviour changes 1; INDEX, catalog, factory-report, overview, roadmap and ledgers are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: B1, file: .aai/scripts/lib/security-advisories.mjs, line: 329, issue: "--private is compared by exact spelling", failure_scenario: "--private Corp_Internal with Corp_Internal==1.0 sends corp-internal" }
      - { rank: BLOCKING, id: B2, file: .aai/scripts/lib/security-advisories.mjs, line: 271, issue: "a workspace link in the lock file is dropped instead of marked private", failure_scenario: "npm workspaces: the internal package name in packages/web/package.json is sent" }
      - { rank: BLOCKING, id: B3, file: .aai/scripts/security-audit.mjs, line: 118, issue: "the repository owner is read only from a literal github.com:/ URL", failure_scenario: "origin git@github.com-work:acme/app.git sends acme/private-deploy" }
      - { rank: BLOCKING, id: B4, file: .aai/scripts/lib/security-audit-core.mjs, line: 288, issue: "only the first token of a line decides the placeholder status of the whole line", failure_scenario: "documentation key and a second key on one line: false-positive, verdict NOTHING OPEN" }
      - { rank: BLOCKING, id: B5, file: .aai/scripts/security-audit.mjs, line: 251, issue: "new gitignored sidecar batch.json bypasses lib/runtime-file.mjs", failure_scenario: "a kill during the plain write leaves a torn batch.json" }
      - { rank: NON-BLOCKING, id: N1, file: .aai/scripts/lib/security-advisories.mjs, line: 319, issue: "cdnjs library names are looked up as npm names, and the note that says so is lost", failure_scenario: "angular.js 1.2.0 and twitter-bootstrap 3.3.0 from cdnjs: complete, NOTHING OPEN, no note" }
      - { rank: NON-BLOCKING, id: N2, file: .aai/scripts/lib/security-advisories.mjs, line: 122, issue: "last_known_affected_version_range is ignored", failure_scenario: "introduced 0, last known <= 1.0.3, version 2.0.0: confirmed, range all versions" }
      - { rank: NON-BLOCKING, id: N3, file: .aai/scripts/security-audit.mjs, line: 268, issue: "a file that can no longer be read counts as the finding being gone", failure_scenario: "a lock file broken by the fix gets GREEN and verify pass" }
      - { rank: NON-BLOCKING, id: N4, file: .aai/scripts/lib/security-audit-core.mjs, line: 478, issue: "rm, chmod, curl and wget called by path are not seen, nor |& or | /usr/bin/env bash", failure_scenario: "/bin/rm -rf $X is not reported, and rewriting rm to /bin/rm gets GREEN" }
      - { rank: NON-BLOCKING, id: N5, file: .aai/scripts/lib/security-advisories.mjs, line: 299, issue: "a local wheel or path in a requirements file is read as a PyPI name", failure_scenario: "corp_secret_tool-1.0-py3-none-any.whl: the file name is sent" }
      - { rank: NON-BLOCKING, id: N6, file: .aai/scripts/lib/security-advisories.mjs, line: 238, issue: "an untracked .npmrc is not read", failure_scenario: ".npmrc is gitignored because it holds a token: the scoped private name is sent" }
      - { rank: NON-BLOCKING, id: N7, file: .aai/scripts/lib/security-audit-core.mjs, line: 201, issue: "a history path that git quotes is not decoded", failure_scenario: "a file name with a double quote: one secret is reported twice, the second under a wrong path" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "real advisories use last_known_affected_version_range with an open range (N2)", closes_with: "a look at live OSV data, or a fixture from a real advisory" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "the full sweep is green at this head", closes_with: "a sweep with no failure; validation reports one suite failed under load and passed alone" }
  overall: fail
```

## Blocking findings

B1 to B4 are shown by one repro with a loopback server and invented values; it exits 1 and prints DEFECT for each: /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev/repro-blocking.mjs (output in repro-blocking.log beside it).

- B1, `security-advisories.mjs:329`. PyPI names are normalised when collected, but the `--private` value is not, and GitHub names are compared case-sensitively although `sameName` treats them as equal. `--private Corp_Internal` with the line `Corp_Internal==1.0` sends `corp-internal`; `--private acme/tool` sends `Acme/Tool`. Coverage is `complete` and no note is given. The owner named the package as private and it left the machine; that cannot be undone. Fix: compare with `sameName`, and refuse or name a `--private` entry that matches nothing (`@acme/*` is ignored silently too).
- B2, `security-advisories.mjs:271`. A lock entry with `link: true` returns early, so it is never marked private, and the `package.json` of a workspace has no lock beside it. The name the lock calls local is sent. D4 excludes "a lock entry not resolved from the public npm registry". This hits any npm workspaces repository whose packages depend on each other. Fix: record link entries, and the names of the repository's own `package.json` files, as private.
- B3, `security-audit.mjs:118`. An SSH host alias or a GitHub Enterprise host gives no owner, and `ssh.github.com:443` gives the owner `443`. The repository's own actions are then sent. D4 excludes them. Fix: take the owner from the URL path on any host, and add a gap when it cannot be read.
- B4, `security-audit-core.mjs:164-170, 287-290`. One line gives one finding with one rule, and the first match decides. A documentation key next to a real-shaped key, or next to a keyed password the gate detector did report, becomes `false-positive` with the reason "the matched text holds a placeholder word". The terminal output leaves it out and the verdict is NOTHING OPEN. Fix: false-positive only when every match on the line is a placeholder and the detector did not report the line.
- B5, `security-audit.mjs:247-255`. The review canon and the pin in `lib/runtime-file.mjs` make a hand-written load and write of a new gitignored sidecar a blocking finding. Observed harm is small: a torn `batch.json` is refused by name and can be proposed again. `ledger.jsonl` is append-only and outside that rule. Fix: `atomicWrite` and `loadOrDegrade` for `batch.json`. Check: /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev/sidecar-check.sh, exit 1.

## Non-blocking findings and recommended disposition

N1 to N7 were each observed with /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev/probe.mjs or /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/rev/h2.mjs. The orchestrator records the disposition.

- N1 remediate in tree: map the known cdnjs names or add a gap, and keep the note in the report.
- N2 remediate in tree: read the field, or give `unknown`.
- N3 remediate in tree: refuse GREEN when the item's own file is in the gaps or unbalanced list.
- N4 remediate in tree: accept a path before the command as the shell rule already does, or name these spellings under the limits.
- N5 remediate in tree: treat a value with `/` or ending in `.whl`, `.zip` or `.tar.gz` as local.
- N6 remediate in tree: read an untracked `.npmrc` for its registry lines only; at least name it in the limits.
- N7 follow-up, P3.

## Notes on the validation report

- Its statement that private names are never sent holds for the spellings it tried; B1 to B3 are others.
- Its NB-1 to NB-5 were read and not repeated here. NB-2 (exit 4 with no report written) contradicts the exit codes of D6; I recommend fixing it in the same round.

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 pass.
- spec-lint on the spec: exit 0. mutation-gate: exit 0, 9 rows satisfied.
- The tool was not run over this repository. No network was used except loopback.

## Next steps

Fix B1 to B5 with a failing test first for each, decide N1 to N7, then validate and review again.

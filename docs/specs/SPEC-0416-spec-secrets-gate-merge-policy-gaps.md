---
id: spec-secrets-gate-merge-policy-gaps
type: spec
number: 416
status: done
frozen_sha256: 753d381b7fd3bebe291dfa7e79a8397cceb0ba1a444a9c30c6b951bef41e8d4a
mutation_gate: v1
ceremony_level: 3
user_visible: true
product_doc: docs/product/pre-commit-secrets-gate.md
links:
  requirement: secrets-gate-merge-policy-gaps
  rfc: null
  pr:
    - TBD
  commits: []
---

# The secrets gate and the merge policy judge what they are meant to judge

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/ISSUE-0181-secrets-gate-merge-policy-gaps.md` (id `secrets-gate-merge-policy-gaps`).
- Technology contract: `docs/TECHNOLOGY.md` (Bash 3.2 and POSIX awk for the gate, Node stdlib only for the policy).
- Changed contracts: SPEC-0316 (the gate), SPEC-0207 (the merge policy). See "Superseded criteria".
- Registry items closed by this scope: `fu-sg-r6-config-ext-and-xml`, `fu-sg-pk-armored-header-lines`, `fu-sg-allowlist-near-catch-all`, `fu-sg-r6-linear-scan`, `fu-sg-r1-keyword-coverage`, `fu-merge-policy-ride-pr-binding`, `fu-merge-policy-glob-unicode-question`.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-27

### Will do
- `fu-sg-r6-config-ext-and-xml`: more config file types and XML element values are judged in name-hit files.
- `fu-sg-pk-armored-header-lines`: more private key layouts are recognised.
- `fu-sg-allowlist-near-catch-all`: an allowlist glob that is almost a catch-all is refused, as a catch-all is today.
- `fu-sg-r6-linear-scan`: large one-line files are scanned in linear time.
- `fu-sg-r1-keyword-coverage`: in ordinary files keys named token, secret, pwd and access_key are judged too, and block only when the value is credential-shaped and not a plain word (it holds a digit or a symbol beyond the plain-word joiners). The keywords judged today keep their behaviour.
- `fu-merge-policy-ride-pr-binding`: the merge policy judges a pull request by the inputs of the ride that belongs to it; when it cannot tell, it fails closed.
- `fu-merge-policy-glob-unicode-question`: `?` matches one character, not one UTF-16 unit.

### Won't do
- Entropy scoring.
- New detectors for the tokens of other vendors.
- Any change to who may merge.
- Any CI gate.

### Behaviour changes
- An allowlist with an almost catch-all glob blocks the commit until the glob is narrowed.
- Some lines that committed before are now blocked: in ordinary files under the four added key names, in more config file types, and more private key layouts.
- The merge policy denies when the work in focus does not belong to the pull request.

## Implementation strategy

- Strategy: tdd
- Rationale: both checks are protective. Each point gets a test that is red on origin/main and neighbouring cases that keep their result.

## Isolation and review

- Worktree recommendation: required
- Worktree rationale: a protected surface (`pre-commit-checks.sh`), delivered beside other rides.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `fix/secrets-gate-merge-policy-gaps`, a worktree of its own
- Inline review scope: the paths of the implementation plan, against main.
- Code review required: true

## Design

The formats below are closed lists. Another shape
is a new requirement, not a defect of this scope.

### D1. File kinds of name-hit files

One table in the gate, repeated by `pathRules` of the security audit. A last
suffix `.j2`, `.tpl` or `.tmpl` is dropped before the lookup.

| Kind | Files | Judged |
|---|---|---|
| pairs | as before, and `.jsonc`, `.json5`, `.cnf`, `.hcl` | `key = value`, `key: value`, as before |
| properties | `.properties` | pairs, and `key:value` at the start of a line; `scheme://` is no pair |
| table | `.csv`, `.tsv` | pairs, and each cell |
| elements | `.xml`, `.plist`, `.config` | pairs, and each element value |

- A cell stands between `,`, `;` or a tab, without surrounding blanks and one pair of double quotes. It is judged when it holds a letter and a digit and is not a date or time.
- An element value is the text between a start tag and the end tag behind it, on one line, without a child element. Its key is the text of the start tag. The text of a `key` element (a plist name) is judged only when it holds a digit.

### D2. Private key layouts

- Behind the marker the lines `Version:`, `Comment:`, `MessageID:`, `Hash:` and `Charset:`, each with a blank behind the colon, are skipped, as separate lines or as escaped lines of one string. A ` BLOCK` in the marker is part of it.
- The first body line may end in a backslash, an escaped line end, a quote, a comma, a semicolon, a plus sign or a closing bracket. The body needs 40 base64 characters, as before.

### D3. Almost a catch-all

A `path` glob with a `*` whose longest run of literal characters is shorter than 3
is refused with an error that names the line. `*`, `?` and a bracket expression end
a run; a slash counts as a character, a backslash does not. A complete catch-all
keeps its own message. The security audit ignores the same entries and says so.

### D4. Linear time

A long line is halved until a piece has at most 4096 bytes. A piece is read with
1024 bytes of context before it and 4096 behind it, so a key and its value stay
together. Runs of blanks in such a line count as one blank. The user part of a URL and the way
from a key marker to its body are read to their end.

### D5. Four more keys in ordinary files

A key that ends in `token`, `secret`, `pwd` or `access_key` (any case, an optional
`-` or `_`), then `:` or `=`, then a quoted value. It blocks when the value is
credential-shaped under the rule for keys that name no secret, and holds a byte
that is no letter, hyphen, dot or apostrophe. The seven older keywords are matched
first and keep their rule.

### D6. The ride of the pull request

- The ride inputs are the spec and the intake given by flags, or the ones of the focus. They belong to the pull request when each given document, at the head commit of the pull request, names its number in `links.pr`, and the checkout holds the same text (line ends aside). The close ceremony writes the number.
- Otherwise the ride counts as ceremony 3 without intake type and without a ride, also for the sweep check, and one more line `ride=not_bound reason=<code>` follows the lane lines. Codes: `ride_document_unreadable`, `ride_document_not_in_pr`, `ride_does_not_name_pr`, `ride_document_differs_from_pr`. Without any document the result is the same and no line is added, as before.
- A validation or review status in STATE counts only for the ride it was recorded for: the reference in its block, or without one the focused ride, equals the id of the intake.

### D7. `?` in a policy glob

The compiled expression gets the `u` flag.

### Superseded criteria

SPEC-0316 is a finished spec. Its text stays; this section says what no longer holds.

- Spec-AC-08 (monotonicity) required that in ordinary paths the gate reports nothing the old expression or a token pattern did not match. The owner decided on 2026-12-27 to judge four more key names there. The bound is now: the old expression, a token pattern, or one of the four keys of D5. TEST-4093 checks this bound.
- Spec-AC-26 reads as if a plain word under `token`, `secret`, `pwd` or `access_key` blocked in every file. The code never did that in ordinary files, and the owner decided that it shall not: under these four keys a plain word passes there. In name-hit files Spec-AC-26 holds as written.
- Spec-AC-24 lists the data and config file types. D1 is the list now.
- Spec-AC-11, Spec-AC-22 and Spec-AC-25 name globs that raise no error. All of them still raise none; D3 adds a second reason to refuse.
- SPEC-0207 took the ride inputs from the focus or the flags without a check. D6 adds the check. Its fixtures now carry ride documents that name their pull request.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification |
|---|---|---|
| point 1 | Spec-AC-01, Spec-AC-02 | TEST-9805, TEST-9806 |
| point 2 | Spec-AC-03 | TEST-9807 |
| point 3 | Spec-AC-04 | TEST-9808 |
| point 4 | Spec-AC-05 | TEST-9809 |
| point 5 | Spec-AC-06, Spec-AC-07 | TEST-9810, TEST-4093 |
| every awk | Spec-AC-08 | TEST-4101 |
| point 6 | Spec-AC-09, Spec-AC-10, Spec-AC-11 | TEST-9801, TEST-9802, TEST-9803 |
| point 7 | Spec-AC-12 | TEST-9804 |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---|---|---|---|---|---|
| Spec-AC-01 | WHEN a name-hit file of a kind in D1 holds a credential-shaped value as a pair, a properties pair or a table cell THEN the gate SHALL exit 1 with one line for the file; references, plain words, dates, a header row, code templates and the same content in ordinary paths SHALL pass; the security audit SHALL report the same files. | done | TEST-9805 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-02 | WHEN a name-hit `.xml`, `.plist` or `.config` file holds a credential-shaped element value THEN the gate SHALL exit 1; labels, references, URLs, a plist name without a digit and an ordinary XML file SHALL pass; the security audit SHALL report the same files. | done | TEST-9806 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-03 | WHEN a private key marker is followed by armor header lines, or its body line has one of the ends of D2, THEN the gate SHALL exit 1; a header without a body, prose behind the body characters and a short body SHALL pass. | done | TEST-9807 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-04 | WHEN an allowlist holds a glob D3 refuses THEN the gate SHALL exit 1 with one error that names the line and SHALL exempt nothing by it, and the security audit SHALL ignore the same entries; narrower globs SHALL raise no error. | done | TEST-9808 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-05 | A one-line name-hit file SHALL be scanned in time linear in its size: 1 MB takes at most 16 times the seconds of 125 KB plus 20; a value SHALL be found, and a label SHALL pass, at ten offsets including those around the cuts. | done | TEST-9809 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-06 | WHEN an ordinary file holds a quoted value under a key of D5 THEN the gate SHALL block it when it is credential-shaped and holds a digit or a symbol beyond the joiners; plain words, references, placeholders, URLs and values under 8 bytes SHALL pass; an older keyword SHALL still block a plain word. | done | TEST-9810 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-07 | In ordinary paths every reported file SHALL match the old expression, a token pattern or one of the four keys. | done | TEST-4093 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | replaces the bound of SPEC-0316 Spec-AC-08 |
| Spec-AC-08 | The gate SHALL print the same CHECK 2 output for the corpus and the new shapes under every awk on PATH and with a failing `node`. | done | TEST-4101 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-09 | WHEN the ride in focus, or the one given by flags, does not name the pull request THEN the policy SHALL deny a lane with ride conditions; WHEN the validation or review status belongs to another ride THEN it SHALL not count; the own ride SHALL be allowed as before. | done | TEST-9801 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-10 | WHEN a ride document is missing, not in the pull request, changed in the checkout or has no number of the pull request in `links.pr` THEN the policy SHALL deny and name the reason; both list forms of `links.pr` and CRLF checkouts SHALL be read. | done | TEST-9802 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-11 | The sweep check SHALL get the documents of the own ride, and SHALL not get or fall back to those of another ride. | done | TEST-9803 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |
| Spec-AC-12 | `?` SHALL match exactly one character, also one outside the basic plane. | done | TEST-9804 green, mutation red; docs/ai/reports/VALIDATION-20261227T162039Z-secrets-gate-merge-policy-gaps.md | — | — |

## Implementation plan

- Changed: `.aai/scripts/pre-commit-checks.sh`, `.aai/scripts/lib/security-audit-core.mjs`, `.aai/scripts/merge-policy.mjs`.
- Renamed constants only, because the new rule would flag them: `.aai/scripts/spec-lint.mjs`, `.aai/scripts/validation-waiver.mjs`.
- `docs/ai/secrets-allowlist.txt`: fingerprints of reviewed constants in this repository's own tests.
- Tests: `tests/skills/test-aai-pre-commit-checks.sh`, `tests/skills/test-aai-merge-policy.sh`, and two fixtures of `tests/skills/test-aai-hooks-overlay.sh` that name their pull request.
- Companions: `docs/product/pre-commit-secrets-gate.md`, `docs/product/configurable-merge-policy-lanes.md`, `CHANGELOG.md`, the generated pages and the ledgers.

Seams: the security audit runs the awk program of the gate and repeats its file
table and allowlist rules (TEST-9805 to TEST-9808 and TEST-9810 compare both);
`merge-policy.mjs` hands the ride to `lane-gate.mjs` (TEST-9803); the close
ceremony writes `links.pr` in the list form TEST-9802 reads.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---|---|---|---|---|---|---|
| TEST-9801 | Spec-AC-09 | integration | tests/skills/test-aai-merge-policy.sh | The own ride is allowed; another ride in focus, by flag, or behind the validation or review status denies. | sed:s/if \(unbound\) \{/if (false) {/ in .aai/scripts/merge-policy.mjs keeps the foreign inputs | green |
| TEST-9802 | Spec-AC-10 | integration | tests/skills/test-aai-merge-policy.sh | Each reason of D6, the forms of `links.pr` and a CRLF checkout. | sed:s/lf\(own\) !== lf\(inHead\)/false/ in .aai/scripts/merge-policy.mjs ignores a changed checkout | green |
| TEST-9803 | Spec-AC-11 | integration | tests/skills/test-aai-merge-policy.sh | A recording `lane-gate.mjs` shows which documents it gets. | sed:s/rideSpec = NO_RIDE;/rideSpec = null;/ in .aai/scripts/merge-policy.mjs lets it fall back to the focus | green |
| TEST-9804 | Spec-AC-12 | integration | tests/skills/test-aai-merge-policy.sh | `?` against none, one and two characters, with and without a surrogate pair. | sed:s/, 'su'\)/, 's')/ in .aai/scripts/merge-policy.mjs drops the flag | green |
| TEST-9805 | Spec-AC-01 | integration | tests/skills/test-aai-pre-commit-checks.sh | Eleven files of the new kinds block; neighbours pass; the audit agrees. | sed:s/pcc_anydata=3 ;;/pcc_anydata=0 ;;/ in .aai/scripts/pre-commit-checks.sh drops the tables | green |
| TEST-9806 | Spec-AC-02 | integration | tests/skills/test-aai-pre-commit-checks.sh | Five element values block; neighbours pass; the audit agrees. | sed:s/pcc_anydata=4 ;;/pcc_anydata=1 ;;/ in .aai/scripts/pre-commit-checks.sh drops the elements | green |
| TEST-9807 | Spec-AC-03 | integration | tests/skills/test-aai-pre-commit-checks.sh | Six layouts block; a header without a body, prose and a short body pass; the audit agrees. | sed:s/function armor\(t\) \{/function armor(t) { return 0/ in .aai/scripts/pre-commit-checks.sh knows no header line | green |
| TEST-9808 | Spec-AC-04 | integration | tests/skills/test-aai-pre-commit-checks.sh | Eleven globs are refused and exempt nothing, eight are accepted; the audit agrees. | sed:s/pcc_max" -lt 3/pcc_max" -lt 0/ in .aai/scripts/pre-commit-checks.sh refuses none | green |
| TEST-9809 | Spec-AC-05 | integration | tests/skills/test-aai-pre-commit-checks.sh | Ten offsets in a long line, with a value and with labels, and the time of 1 MB against 125 KB. | sed:s/CTX, hi - m \+ CTX, end\)/CTX, CTX, end)/ in .aai/scripts/pre-commit-checks.sh forgets the second half | green |
| TEST-9810 | Spec-AC-06 | integration | tests/skills/test-aai-pre-commit-checks.sh | Nine key spellings block, 14 harmless values under each of the four keys pass, an older keyword keeps its rule; the audit agrees. | sed:s/index\("\.-\\047", c\) == 0/1 == 1/ in .aai/scripts/pre-commit-checks.sh takes joiners for symbols | green |
| TEST-4093 | Spec-AC-07 | integration | tests/skills/test-aai-pre-commit-checks.sh | The corpus in ordinary paths against the new bound. | sed:s/pcc_namehit=0/pcc_namehit=1/ in .aai/scripts/pre-commit-checks.sh judges every file as a name hit | green |
| TEST-4101 | Spec-AC-08 | integration | tests/skills/test-aai-pre-commit-checks.sh | The corpus and the new shapes under every awk on PATH, and the anchors of SPEC-0316. | sed:s/PCC_VALUE_MINLEN=8/PCC_VALUE_MINLEN=9/ in .aai/scripts/pre-commit-checks.sh moves an anchor | green |

Residual risks: harmless constants under the four added keys block and need an
allowlist entry. The policy cannot bind a ride whose documents do not name the
pull request yet, that is before the close ceremony; it denies then.

## Verification

- Each fix has a test that exits non-zero on origin/main and 0 after it.
- The old and the new gate over generated lines under three awks: the new one loses no finding.
- The new gate over all tracked files of this repository: the number of newly flagged lines is reported.
- `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- Affected suites each round; one full sweep before the close: `env -u AAI_ROLE AAI_TEST_TIMEOUT=3600 AAI_TEST_PARALLEL=3 bash tests/skills/test-framework.sh`.

## Evidence contract

Per test: command, exit code, the red and green output and the mutation record
under `docs/ai/tdd/spec-secrets-gate-merge-policy-gaps/`; one independent validation
report and one code review over the inline review scope.

---
id: secrets-gate-merge-policy-gaps
type: issue
number: 181
status: done
user_visible: true
capability: pre-commit-secrets-gate
links:
  pr:
    - 808
  commits: []
---

# ISSUE DRAFT: the secrets gate and the merge policy judge what they are meant to judge

## Summary

- Seven follow-ups on two protective checks. Five make the pre-commit secrets gate judge more of what it is meant to judge, or judge it faster. Two make the merge policy judge a pull request by its own inputs.

## Type

- bug

## Impact

- Everybody who commits with the AAI pre-commit checks, and every project with a signed merge policy.
- Severity: P2 (the two merge policy items), P3 (the others).

## Current Behavior

Each item was reproduced on origin/main at 8069f8e7.

1. `fu-sg-r6-config-ext-and-xml`: the rules for data and config files are applied to a fixed list of file types.
2. `fu-sg-pk-armored-header-lines`: the private key rule knows a limited set of layouts.
3. `fu-sg-allowlist-near-catch-all`: only a complete catch-all glob in the allowlist is refused.
4. `fu-sg-r6-linear-scan`: the time for a one-line file grows with the square of its length. A one-line `credentials.json` of 0.49 MB took 33 seconds.
5. `fu-sg-r1-keyword-coverage`: in ordinary files the gate judges the keys it always judged. The names `token`, `secret`, `pwd` and `access_key` are judged only in files whose name says credentials.
6. `fu-merge-policy-ride-pr-binding`: the merge policy reads intake, spec, validation and review from the work in focus, without checking that this work belongs to the pull request it was asked about.
7. `fu-merge-policy-glob-unicode-question`: `?` in a policy glob matches one UTF-16 unit. A character outside the basic plane has two.

## Expected Behavior

1. More config file types and XML element values are judged in files whose name says credentials.
2. More private key layouts are recognised.
3. An allowlist glob that is almost a catch-all is refused like a catch-all.
4. A large one-line file is scanned in linear time.
5. In ordinary files keys named `token`, `secret`, `pwd` and `access_key` are judged too, and block only when the value is credential-shaped and not a plain word.
6. The merge policy judges a pull request by the inputs of the ride that belongs to it. When it cannot tell, it denies.
7. `?` matches one character.

## Steps to Reproduce

1) Items 1 to 5: stage a file with a value built for the test in a disposable repository and run `bash .aai/scripts/pre-commit-checks.sh`.
2) Items 6 and 7: run `node .aai/scripts/merge-policy.mjs --check` and `--classify` in the fixtures of its suite.

## Verification

- For each item one test that fails on origin/main and passes after the fix, and one neighbouring case that must keep its result.
- The gate gives the same findings under every awk its suite covers.
- A run over all tracked files of this repository, with the number of newly flagged lines reported.
- The affected suites, one full sweep and CI are green.

## Constraints / Risks

- Both checks are protective. No change may make either of them pass something it stops today.
- The security audit reads the detector and the allowlist of the gate and must stay consistent with it.
- The gate stays Bash and POSIX awk, without Node.
- A value of a finding is never printed.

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

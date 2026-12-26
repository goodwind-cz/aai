---
id: security-audit-with-remediation
type: change
number: 313
status: done
links:
  spec: null
  pr:
    - 790
  commits: []
---

# CHANGE DRAFT: security audit with approved remediation (/aai-security-audit)

## Summary

- Add `/aai-security-audit`, a read-only report of security findings in this repository: committed secrets, known vulnerabilities in the versions the repository uses, and risky patterns in shell and Node scripts. Fixes are applied only in batches the owner approves.

## Motivation / Business Value

- The repository has no security scanning in CI today. `secrets-preflight.mjs` only checks that an environment variable exists; it never reads or searches code.
- The stack includes CI workflows, Node and Python dependencies, a frontend framework and proxy or server configuration; none of these versions is checked against published advisories.
- Owner request, chat 2026-12-23: a security audit, with fixes after approval, covering the technologies in use.

## Scope

- In scope:
  - Secrets in tracked files and in git history: key and token patterns, reported by file, line and pattern name, never with the value printed.
  - Known vulnerabilities for the versions the repository actually uses: dependency manifests and lock files (npm audit, pip audit where available), plus CI workflow actions and any proxy, server or frontend-framework version pinned in the repo. Each finding is matched to its advisory and marked as applicable or not.
  - Risky patterns in shell and Node scripts: `curl | sh`, `eval` over input, unquoted `rm`, broad `chmod`.
  - Remediation mode, owner-approved per batch: concrete, safe fixes, each with a test that fails before the fix and passes after; a full sweep after each batch.
- Out of scope:
  - Changing or rotating secrets, or printing their values.
  - Any network scan, and any test run against a live or external service. Advisory lookup reads public advisory data and sends only package names and versions.
  - Active exploitation of any service.
  - A CI step or blocking gate.
  - Changes to scripts whose behaviour has no security defect.

## Acceptance Criteria

- AC-001: Each finding carries its class, the file or package and version, its evidence, and its status: confirmed, false positive or unverified; no secret value appears in any report or log.
- AC-002: A vulnerability finding names its advisory identifier and the affected version range, and states whether the repository version falls in that range.
- AC-003: Remediation runs only on a batch the owner approved, and each fix has a test that fails before it and passes after it.
- AC-004: After each remediation batch the full sweep runs and its result is recorded; a red result stops later batches.
- AC-005: The audit writes only its report and nothing else in audit mode, and sends no data beyond package names and versions to any external service.

## Verification

- Fixture repository with planted secret patterns, a vulnerable pinned version and a risky shell pattern; tests for AC-001 to AC-005.
- One real report over this repository, presented to the owner before any batch is approved.

## Notes

- Source: owner chat 2026-12-23 (`/aai-intake`, "skill na bezpečnostní audit"); scope confirmed through four menus in that chat.
- The skill reuses the proof-and-batch pattern of CHANGE-0312 (`/aai-tests-audit`).

## Confirmed Scope
Confirmed by: owner, 2026-12-23 (chat answers: "Jako výše + opravy po schválení", then "Upravit rozsah" with "Prověřit exploity na používané technologie", then "Zranitelnosti pro zjištěné verze")

### Will do
- Read-only report of committed secrets (pattern name and location only), known vulnerabilities for the versions in use (CI actions, npm and pip dependencies, pinned proxy, server and frontend-framework versions), and risky patterns in shell and Node scripts.
- Remediation after the owner approves each batch: concrete safe fixes, each with a failing-then-passing test and a full sweep.

### Won't do
- Print, change, rotate or send out secret values.
- Scan the network, test a live or external service, or exploit anything actively.
- Add a CI step or blocking gate.
- Change scripts that have no security defect.

### Behaviour changes
- New manual-only skill `/aai-security-audit` and its script.
- Approved remediation batches may change files in `.aai/scripts` and `tests/skills`.

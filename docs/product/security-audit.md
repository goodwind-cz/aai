---
id: security-audit
type: product
capability: security-audit
status: current
delivered_by:
  - security-audit-with-remediation
spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
updated: 2026-12-24
---

# Security audit: secrets, known vulnerabilities and risky scripts, fixed only with your approval

## What it does

`/aai-security-audit` runs `node .aai/scripts/security-audit.mjs` and reports
three kinds of finding, each with its place, its evidence and a status
(`confirmed`, `unverified` or `false-positive`):

- Committed secrets, in the tracked files and in every line the commits of
  this clone ever added. It uses the detector of the pre-commit secrets gate
  and the provider token shapes of the friction redactor, and respects
  `docs/ai/secrets-allowlist.txt`. The report names the rule and the place.
  It never shows the value.
- Known vulnerabilities for the versions in use: GitHub Actions in workflows,
  npm and pip packages, the nginx, httpd, haproxy, envoy, traefik (2 and 3)
  and caddy (2) images in Dockerfiles and compose files, and frontend
  libraries loaded from jsdelivr, unpkg or cdnjs. Each finding names the
  advisory, the affected range and whether your version is in it: yes, no or
  unknown. A floating reference such as `actions/checkout@v4` or `^1.2.3` is
  compared as the whole interval of versions it can mean.
- Risky patterns in shell and Node scripts: a download piped into a shell,
  `eval` over an expansion, `rm` with an unquoted expansion, and a `chmod`
  that lets everyone write.

A finding is something to read, not a proof. The Coverage table says for each
part whether it is `complete`, `partial`, `skipped` or `failed`, and the
verdict is `INCOMPLETE` whenever one part is not complete.

## How to use it

Run `/aai-security-audit`. Useful options of the script:

- `--offline`: send nothing; the report lists the packages a lookup would send.
- `--private <name,@scope>`: names that are never sent; it can be given more
  than once. An entry that matches no name in use stops the whole lookup, so a
  typing error cannot send the name it was meant to hold back.
- `--verdicts <file>`: your decision per finding id, as
  `{"<id>": {"status": "confirmed", "reason": "..."}}`.
- `--out <dir>`: where the report goes.

To fix findings, approve a batch. Only confirmed findings enter it, and a
secret never does: rotate it at its provider first.

1. `--propose <id>,<id>` writes the batch.
2. `--approve --by "<you>"` records your approval of exactly that batch.
3. For each item: `--red <id> --test "<command>" --test-file <path>` records
   that the test fails before the fix; after the fix `--green <id>` records
   that the same test passes and the finding is gone.
4. `--verify` runs each test again and the full sweep. A red sweep stops every
   later batch until it is fixed, or taken back with `--verify --reverted`.

## Data model

- Report: `docs/ai/reports/security-audit-<stamp>.md` and `.json`.
- Batch and ledger: `docs/ai/security-audit/batch.json` and `ledger.jsonl`.
  The folder ignores itself in git, so open findings are not committed by
  accident.
- What leaves the machine: the ecosystem and name of each public package, to
  the OSV database (`api.osv.dev`), which also carries the GitHub, npm and
  PyPI advisories. Versions are compared on your machine. A name is not sent
  when the repository says it is not public: a lock entry from another
  registry, a scope with its own registry, a package this repository defines,
  or an action of an owner in the address of a remote. One private registry or
  package index in the files the audit reads holds back every name of that
  ecosystem whose public origin is not recorded in a lock file or a page. The
  report names each one. Settings outside the repository, for example in your
  home folder or in a shell script, are not read: use `--private` or
  `--offline` for those.

## Interfaces and contracts

- The report run writes only its report pair and changes no file and no git
  state.
- Exit codes: 0 done; 2 usage error, or a report directory that cannot be
  written; 3 refused; 4 the report was written but a
  part failed, for example an unreachable advisory source or a git error;
  5 the sweep of a batch is red.
- The script never edits project files. It keeps the order (approval, failing
  test, fix, passing test, sweep) and the evidence.
- The output of a test command is neither stored nor shown.

## Limits and non-goals

What it cannot see is also printed in every report:

- Secrets: only the listed patterns. A secret with an ordinary name, one split
  over lines, one in an archive, an image or UTF-16 text, one in a commit
  message, or one in commits that no ref reaches is not found. The audit never
  tests whether a credential works.
- Vulnerabilities: `yarn.lock`, `pnpm-lock.yaml`, `poetry.lock` and other lock
  formats are named but not read. Language runtimes, operating system
  packages, other images and tools installed by a script are not looked up.
  OSV answers a name it does not know the same way as a package without
  advisories. A cdnjs library is looked up only when its npm name is known; the
  report names the others. In range does not mean exploitable.
- Patterns: commands inside quoted text, heredocs, `xargs`, `find -exec`,
  workflow steps and PowerShell are not read.
- It scans no network, tests no service, exploits nothing, rotates no secret,
  and adds no CI step or gate.

## Links

- Spec: `docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md`
- Intake: `docs/issues/CHANGE-0313-security-audit-with-remediation.md`
- Prompt: `.aai/SKILL_SECURITY_AUDIT.prompt.md`
- Related: `docs/product/pre-commit-secrets-gate.md`, `docs/product/tests-audit.md`

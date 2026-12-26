---
id: security-audit
type: product
capability: security-audit
status: current
delivered_by:
  - security-audit-with-remediation
spec: docs/specs/SPEC-0410-spec-security-audit-with-remediation.md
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
  It never shows the value. Everywhere else a name, a version, an image or a
  path is shown only when it has the shape of one; anything else reads
  `(withheld)`, with the file and line, or the number of the file in
  `git ls-files`.
- Known vulnerabilities for the versions in use: GitHub Actions in workflows,
  npm and pip packages, the nginx, httpd, haproxy, envoy, traefik (2 and 3)
  and caddy (2) images in Dockerfiles and compose files, and frontend
  libraries loaded from jsdelivr, unpkg or cdnjs. Each finding names the
  advisory, the affected range and whether your version is in it: yes, no or
  unknown. A floating reference such as `actions/checkout@v4` or `^1.2.3` is
  compared as the whole interval of versions it can mean. A version the audit
  cannot compare is reported as unknown, never as not affected.
- Risky patterns in shell and Node scripts: a download piped into a shell,
  `eval` over an expansion, `rm` with an unquoted expansion, and a `chmod`
  that lets everyone write.

A finding is something to read, not a proof. The Coverage table says for each
part whether it is `complete`, `partial`, `skipped` or `failed`. The two parts
for shell and Node patterns say `best-effort` instead of `complete`, always. The
verdict is `INCOMPLETE` whenever a secrets or package part is not complete, or
the audit knows of script lines it did not judge.

## How to use it

Run `/aai-security-audit`. Useful options of the script:

- `--offline`: send nothing; the report lists the packages in use and names
  those a lookup would hold back.
- `--public <name,@scope/*,owner/*>`: names that may be sent although no file
  records where they come from. It can be given more than once.
- `--private <name,@scope>`: names that are never sent, also when `--public`
  or a file says they are public; it can be given more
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
   that the same test passes and the finding is gone. For a script pattern this
   is no proof: when the file has lines the audit does not judge and that were
   not there at `--red`, or when it can no longer read the file, `--green` says
   so and stops until someone has read it and it is repeated with
   `--judged-by "<who read it>"`. It compares only the text of these lines, not
   the values they take from other lines. A line that is reported as a secret
   always needs a reader.
4. `--verify` runs each test again and the full sweep. The default sweep is the
   AAI test suite; a project without it names its own full test run with
   `--sweep-cmd "<command>"`, else the step is refused. A red sweep stops every
   later batch until it is fixed, or taken back with `--verify --reverted`.

## Data model

- Report: `docs/ai/reports/security-audit-<stamp>.md` and `.json`. Lines of
  shell and Node files that the audit could not judge are counted in the
  report. Those outside test files are named there one by one; all of them are
  in `security-audit-<stamp>-not-judged.md` beside it. A finding in a test file
  is always listed as a finding.
- Batch and ledger: `docs/ai/security-audit/batch.json` and `ledger.jsonl`.
  The folder ignores itself in git, so open findings are not committed by
  accident. The ledger keeps a short digest of each line that was not judged,
  never its text, and none of a line reported as a secret. Someone who has the
  ledger could use a digest to confirm a guess of the whole line.
- What leaves the machine: the ecosystem and name of a package, to the OSV
  database (`api.osv.dev`), which also carries the GitHub, npm and PyPI
  advisories. Versions are compared on your machine. A name is sent only when
  a file records that it is public, or you mark it with `--public`:

  | Source | Sent without a mark |
  |---|---|
  | npm lock file | names without a scope whose address is exactly the public npm address of that name and version, and only while no other file says something else about the name (a git address, a folder, another registry, a package of your own). An entry the audit does not understand holds back the names in it, with the exceptions under Limits |
  | HTML page | eleven well-known libraries, such as jquery, vue and bootstrap. Any other library a page loads needs `--public` |
  | Workflow | the well-known public actions in a fixed list, such as `actions/checkout` |
  | Dockerfile, compose file | the supported images |
  | `package.json` without a lock file, pip requirements, scoped npm names, other actions | nothing |

  Every other package is named in the report as not looked up, with the
  reason, and the advisories part is then `partial`, never `complete`.
  The terminal shows only how many names were held back.

## Interfaces and contracts

- The report run writes only its report files and changes no file and no git
  state.
- Exit codes: 0 done; 2 usage error, or a report directory that cannot be
  written; 3 refused; 4 the report was written but a
  part failed, for example an unreachable advisory source or a git error, or was not completed;
  5 the sweep of a batch is red.
- The script never edits project files. It keeps the order (approval, failing
  test, fix, passing test, sweep) and the evidence.
- The output of a test command and of the sweep is neither stored nor shown.

## Limits and non-goals

What it cannot see is also printed in every report:

- Secrets: only the listed patterns. A secret with an ordinary name, one split
  over lines, one in an archive, an image or UTF-16 text, one in a commit
  message, or one in commits that no ref reaches is not found. The audit never
  tests whether a credential works. In a tracked file with NUL characters, each
  one counts as a line end, so the line number given can be too high.
- Withheld text: a secret that reads like an ordinary word, name or version,
  such as two words with a hyphen, cannot be told apart from one and is shown
  when it stands where a name belongs. Read the report before you share it.
- Public origin: the audit believes what a file says and does not ask the
  registry. A lock file that gives a public address for a private
  package would get its name sent: use `--private` for such names.
- Entries that are not understood: a name with a public address in a lock file
  is sent even when another entry about it is not understood, and the part can
  then read `complete`. This is so for a value `null`, `true`, `false` or a
  number in `overrides`, `resolutions`, `pnpm` or an unknown field; for a field
  with a harmless name (such as `version` or `config`) below an unknown field;
  for an unknown field at the top of a lock file or in an entry of a version 1
  lock file; and for an address in `yarn.lock` written with percent signs
  (`https%3A%2F%2F`). Use `--private` for names that must never leave.
- Vulnerabilities: `yarn.lock`, `pnpm-lock.yaml`, `poetry.lock` and other lock
  formats are named but not read. Language runtimes, operating system
  packages, other images and tools installed by a script are not looked up.
  OSV answers a name it does not know the same way as a package without
  advisories. A cdnjs library is looked up only when its npm name is known; the
  report names the others. In range does not mean exploitable.
- Patterns in shell and Node scripts are a check for orientation (best effort).
  An ordinary command can be missed too, one that is disguised on purpose even
  more easily, so a clean result is no proof of safety. The Coverage table
  always says `best-effort` for these two parts, never `complete`.
- What the audit knows it did not judge is named with its line: a word such as
  `rm`, `eval`, `chmod`, `curl`, `sh` or `bash` in a form it does not read. That
  is, for example, a download that is saved to a file or a variable, a shell
  that reads its commands from a pipe, a command after a name that comes from a
  variable (`$run rm $x`), a text that another program gets (`ssh`, `xargs`), and
  `bash` as a value. Most named lines are harmless, so expect many of them in
  test scripts. The list holds only the lines the audit knows about.
- Not followed in patterns: what a variable holds, what happens to a downloaded
  file later, and a name that is put together when the script runs. Workflow
  steps, PowerShell and other languages are not read. Very large commands are
  named, not read.
- Time: secrets, vulnerabilities and patterns are each read by a process of
  their own for at most 10 minutes. A part that hangs or crashes reads
  `not completed`; the report is still written, with what the part found before,
  and a remediation step is refused.
- Size: a file above a limit is named and its part is never `complete`. The
  limits are about 2 million characters for a script or a line-based package
  file, 8 million for `package.json` and lock files, and for secrets 4 million
  characters of lines that can hold one.
- It scans no network, tests no service, exploits nothing, rotates no secret,
  and adds no CI step or gate.

## Links

- Spec: `docs/specs/SPEC-0410-spec-security-audit-with-remediation.md`
- Intake: `docs/issues/CHANGE-0313-security-audit-with-remediation.md`
- Prompt: `.aai/SKILL_SECURITY_AUDIT.prompt.md`
- Related: `docs/product/pre-commit-secrets-gate.md`, `docs/product/tests-audit.md`

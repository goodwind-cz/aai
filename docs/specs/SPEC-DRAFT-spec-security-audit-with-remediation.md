---
id: spec-security-audit-with-remediation
type: spec
number: null
status: implementing
frozen_sha256: 20131d9107fe1acafd6fe0020d4b26329d03d487211c0434291f8cc600054dcf
mutation_gate: v1
ceremony_level: 2
user_visible: true
product_doc: docs/product/security-audit.md
links:
  requirement: security-audit-with-remediation
  intake: docs/issues/CHANGE-0313-security-audit-with-remediation.md
  rfc: null
  pr: []
  commits: []
---

# /aai-security-audit: report secrets, known vulnerabilities and risky scripts, fix only approved batches

SPEC-FROZEN: true

## Links

- Requirement: `docs/issues/CHANGE-0313-security-audit-with-remediation.md` (id `security-audit-with-remediation`).
- Code: new `.aai/scripts/security-audit.mjs` (CLI), `.aai/scripts/lib/security-audit-core.mjs` (secrets, risky patterns), `.aai/scripts/lib/security-advisories.mjs` (components, version ranges, advisory lookup) and `.aai/scripts/lib/security-output.mjs` (the one way out: shapes, report, state files, the request).
- Reused, one source for secret patterns: the reviewed line detector `PCC_AWK` with its `PCC_PRE` prefilter and minimum length, read at run time from `.aai/scripts/pre-commit-checks.sh` (that file is not changed), and the provider token shapes of `.aai/scripts/lib/aai-redact.mjs`, which only gains an exported `SECRET_PATTERNS` constant holding its existing four secret entries (same expressions, same order, same behaviour).
- Reused, unchanged: `.aai/scripts/lib/cli-pipe-guard.mjs`; the reviewed exceptions in `docs/ai/secrets-allowlist.txt`.
- Model: `/aai-tests-audit` (`.aai/scripts/tests-audit.mjs`, SPEC-0397).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only; Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds items on the pre-commit secrets gate (`fu-sg-*`), which concern the shared detector itself; this scope reads that detector and does not change it.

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

## Frontmatter status values
- draft: spec being written, not yet ready for implementation
- implementing: spec frozen, work in flight
- done: all Spec-AC reached terminal status; validation PASS recorded
- deferred: entire spec postponed; explain reason in this section
- rejected: spec was abandoned; explain rationale
- superseded: replaced by a newer spec; set links to the replacement

## Implementation strategy

- Strategy: tdd
- Rationale: every behaviour is decided by the script on a fixture repository and a loopback advisory server, so each test reproduces deterministically and is observed failing on the pre-change tree.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: new scripts and shared index pages while other rides are in flight.
- User decision: worktree
- Base ref: main
- Worktree branch/path: `change/security-audit-with-remediation` at `/Users/ales/Projects/aai-worktrees/security-audit`
- Inline review scope: `.aai/scripts/security-audit.mjs`, `.aai/scripts/lib/security-audit-core.mjs`, `.aai/scripts/lib/security-advisories.mjs`, `.aai/scripts/lib/security-output.mjs`, `.aai/scripts/lib/aai-redact.mjs`, `.aai/SKILL_SECURITY_AUDIT.prompt.md`, `.aai/system/PROFILES.yaml`, `.aai/system/DOCS_AI_CANON.list`, the four `aai-security-audit` wrappers and the generated indexes, `SKILLS.md`, `docs/USER_GUIDE.md`, `docs/SKILL_CATALOG.html`, `docs/skill-catalog-data.json`, `tests/skills/lib/security-audit.test.mjs`, `tests/skills/test-aai-secrets-preflight.sh`, `tests/skills/test-aai-harness-shims.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/suite-map.yaml`, `CHANGELOG.md`, `docs/product/security-audit.md`, the intake and this spec, against main.
- Code review required: true

## Scope

D1 (promise). The report promises only the spellings D2, D4 and D5 name; each has a fixture in the Test Plan. Everything else is listed in the report's section "What this audit cannot see" (D7). A finding is a candidate to read, not a proof.

D2 (secrets). Sources: every tracked regular file as it is on disk (symbolic links are not followed; submodules are named in a NOTE), and every line added by a commit reachable from any ref of the clone, merge results included. A line is a finding when the pre-commit detector reports it (keyed credential values, AWS key ids, GitHub tokens, private keys with a body; file-name rules as in the gate) or when it matches a token shape of `SECRET_PATTERNS` (AWS key id, provider token prefix, Twilio id). The rule name is `secret_pem`, `secret_aws`, `secret_token`, `twilio_sid`, or `credential_value` for a detector hit with no more specific name. A history line that is also in the tracked file of the same path is reported once, as the tracked finding. A private key is compared as its whole block, from the header to the END line: a key that another key replaced in the same file is a finding of its own, also when the header line did not change. The report carries rule, path, line and, for history, the commit; it never quotes the line, a part of it, its length or a digest of it. Status is `false-positive` when the allowlist covers the line (a path glob or a fingerprint) or, on a line the detector does not report, every matched token holds a placeholder word; otherwise `unverified`, because the audit never tests whether a credential works.

D3 (history reading). The audit streams `git log --all` output instead of buffering it, with text conversion, external diff, colour, rename detection and lazy object fetching switched off and binary or `-diff` files read as text. A non-zero git exit, a signal, or a commit count that differs from `git rev-list --all --count` makes the part `failed`: the report says so and the exit code is 4. Files that ever held a private-key header are read a second time, whole, at each commit that changed them. A shallow clone is a NOTE and makes the part `partial`.

D4 (known vulnerabilities). Components in use are read from: `uses: owner/repo@ref` lines in `.github/workflows/*.yml`, `*.yaml` and `action.yml` files; `package-lock.json` or `npm-shrinkwrap.json` (versions 1, 2 and 3); the `dependencies`, `devDependencies` and `optionalDependencies` of a `package.json` with no lock file beside it; `requirements*.txt` and `constraints*.txt`; image names in `Dockerfile*`, `Containerfile` and compose files for nginx, httpd, haproxy, envoy, traefik (2 and 3) and caddy (2), also in a `docker://` step; and frontend libraries that a `script` or `link` tag in tracked HTML names on jsdelivr, unpkg or cdnjs (cdnjs has its own names: only those in a short fixed list are mapped to an npm name, any other is a gap). Advisories come from the public OSV database (`https://api.osv.dev/v1/query`), which carries the GitHub, npm, PyPI, Go and Bitnami advisories. It replaces `npm audit` and `pip-audit`: those need their own tools and send a whole dependency tree, OSV needs one request per package name. Only the ecosystem and the package name are sent; the version is compared locally. A name is sent only when its public origin is recorded or the user marks it as public; everything else, including what cannot be read, is not looked up.

What counts as a recorded public origin. The whole value is compared with one form as the file gives it (in JSON: the value of the string). Nothing is dropped, decoded or changed first, so an address with a user name, port, query, fragment, percent sign, other letter case or any other difference is no record:
- npm: a lock file entry whose `resolved` is exactly `https://registry.npmjs.org/<name>/-/<name>-<version>.tgz`, with the name and the version of that entry. The name has only lower case letters, digits, `.`, `_` and `-`; the version is three numbers with an optional prerelease. The public registry has no private unscoped package. A scoped name can be private on the same registry, so no address counts for it.
- GitHub Actions: a repository in the fixed list `PUBLIC_ACTIONS`, exact owner and name, in the same letter case. The criterion for the list is that `https://github.com/<owner>/<name>` answered HTTP 200 without a sign-in on 2026-12-24. An owner alone never counts.
- Images, and libraries that a page loads: the name sent is a fixed name of this tool (for example Bitnami `nginx`, or `jquery`), not a text from the repository. The libraries are those of the cdnjs list: angular, bootstrap, lodash, moment, handlebars, jquery, vue, react, chart.js, d3 and axios.
- HTML pages: nothing else. A page is not read as HTML; whether a tag is live, in a comment or in the text of a script is not decided. A `script` or `link` tag of the plain form (attributes with quoted values or none, one `src` or `href`) names a component with its version, and its name needs the mark unless it is one of these libraries. Any other mention of the three sites is a gap.
- PyPI: nothing. A requirements file does not record where a package comes from, so every name needs the mark.

A record counts for the name in the whole repository, unless another file read says something else about it; then the name is held back, in any spelling. The forms this does not cover are accepted limit L1 below. That is: another lock file entry for the name that has not the exact form (another address, no address, an address in place of a version, a link, an alias); a package of this repository with that name, or a folder of the lock file; and an entry of a `package.json` or of a lock file that is not understood, with the exceptions of L1. Every field of a `package.json` is read, except a fixed list of fields that say nothing about an origin (such as `scripts`, `engines`, `files`, `exports`, `license`). In a field that is read only a range of versions, or the tag `latest` or `next`, says nothing against a name. After any other text the key and the value are not parsed: every word of both is held back, also without a version or a file ending and with percent signs decoded, because which part of `x@>1>corp-a@>=2` or `file:..%2Fcorp-a-1.0.0.tgz` is the package is not decided. The one exception is `npm:<name>@<range>`, where only the key is held back. The same holds for every word of a `package.json` or lock file that cannot be read, of a `pnpm-workspace.yaml`, and of a `yarn.lock`, `pnpm-lock.yaml` or `bun.lock` that names any address other than the two public registries, or a path. A file that is missing (a sparse checkout) is not searched; it makes the part `partial`. The audit does not look for private registry or index settings, and concludes nothing from their absence.

User marks, each repeatable: `--public <name>` allows exactly that name, `@scope/*` or `owner/*` what is below it; there is no mark for everything. The mark counts over a record of another source. `--private <name or @scope>` holds a name back in any spelling and always wins. An empty value is a usage error. A `--private` entry that matches no name in use stops the whole lookup (`failed`), because it may be a typing error; with `--offline` it is a NOTE. A name with the shape of a secret is never sent, whatever the marks.

What the record cannot prove: it is what the file says and is not checked with the registry. A lock file edited by hand, or written by a client that records the public address for a package it serves from elsewhere, can name a private package. A repository in the list can have become private later. That a name is public says nothing about the version in use being the public one. The use of a public package is itself visible to the advisory source.

Each advisory becomes a finding with its identifier, aliases, the affected range and `in_range`: `yes` (status confirmed), `no` (status false-positive, reason not in range) or `unknown` (status unverified). An exact version is a point. A floating reference (`@v4`, `^1.2.3`, `~1.2`, `nginx:1.25`) is the interval of versions it can resolve to: `yes` only when the whole interval is affected, `no` only when none of it is, else `unknown`. `no` needs a decision for every range and every listed version of the advisory: Python versions are ordered by PEP 440 with all its spellings, others by semantic versioning with prereleases; a version on either side that has no known order, a listed version inside the interval, a local Python build, a number suffix outside npm (`1.2.3-4`), a commit range without a version range, an event or a field of another form, and events that contradict each other all give `unknown`. The same text on both sides is always `yes`. A commit-pinned action uses the version in its trailing comment, else its version is unknown. An advisory with no upper bound that states the last version known to be affected gives `unknown` above it. Withdrawn advisories are skipped.

D5 (risky patterns). Shell files (`.sh`, `.bash`, or a sh, bash, dash, zsh or ksh shebang) are read by a small lexer that sets aside comments, quoted text and heredoc bodies, and then by one pass that finds each command; Node files (`.mjs`, `.js`, `.cjs`, or a node shebang) are read by a lexer for comments, strings, templates, regular expressions and brackets. Rules:
- `shell-pipe-to-shell`: `curl` or `wget` piped into sh, bash, dash, zsh or ksh; `bash <(curl ...)`; `sh -c "$(curl ...)"`. Line ends, empty lines, comments, continued lines and other commands of the same substitution between the parts change nothing.
- `shell-eval`: `eval` with a variable or a command substitution in its arguments.
- `shell-rm-unquoted`: `rm` with an unquoted variable or command substitution in its arguments.
- `shell-chmod-broad`: `chmod` with a mode that lets everyone write (last octal digit with the write bit, or `o` or `a` plus or equals `w`), except a sticky mode.
The command may be written with a path, a backslash or quotes (`/bin/rm`, `\rm`, `"rm"`), after variable assignments and redirections, whatever their values hold, after `time`, `exec`, `command`, `builtin`, `coproc` or `nohup`, after `sudo` (options with a value: `-u -g -h -p -C -r -t -T -U -D -R` and their long forms) or `env` (`-u -C` and their long forms), and the pipe as `|&`. A redirection ends the word it is joined to. Text inside `$( )`, `<( )`, backticks and an array is a part of the word around it, and a command of its own, also inside `${ }`, `$(( ))`, double quotes and an unquoted heredoc.
The default is "not judged". The rule words are `rm`, `eval`, `chmod`, `curl`, `wget`, `sh`, `bash`, `dash`, `zsh` and `ksh`, also with quotes or backslashes between the letters, outside comments. Each one in a shell file is reported, or stands in a form of the following closed list, or is named as not judged with its line, which makes the part `partial`. So `complete` means that every rule word of the files was judged. The closed list, by the place of the word:
- The name of a command. `rm`: no unquoted expansion in its arguments. `eval`: literal text that is quiet when read as a script. `chmod`: a mode that is in the file. A shell: it runs a file (a literal path outside `/dev` and `/proc`, a path in quotes, or `< file`), a literal text after `-c` that is quiet when read as a script, or `--version` or `--help`; its options are the usual one-letter ones, `-o` and `-O` with a value, `--norc`, `--noprofile`, `--posix` and `--login`. `curl` and `wget`: the output is only printed or compared, also through a closed list of filters (`cat`, `grep`, `sed`, `awk`, `jq`, `head`, `tail`, `tr`, `cut`, `sort`, `uniq`, `wc`, `tee`, the gzip tools, `base64`, `od`, `cmp`, `diff`, checksum tools), and no file or variable gets it. The output of a block goes where the block's goes, that of a function where the output of each call in the file goes.
- An argument of `[`, `[[`, `test`, `:`, `true`, `false` or `grep`; an argument of `echo`, `printf`, `type`, `which`, `hash` or `command -v` whose output is only printed or compared; the text of a heredoc that a filter other than `sed` and `awk` only prints; a pattern of `case`; the `rm` of another tool (`git rm`); the name after the text of `sh -c`.
- Any other text (an argument, a value, a heredoc): it is read as a script of its own, with a placeholder for each expansion in it, followed by the later arguments, and, except for `trap` and `find`, by a further placeholder, because another program can add arguments. It is quiet when that script is. A text with a download is quiet only while its output is only printed.
- A longer word that holds the letters (`--rm`, `a.sh`, `my-rm`) is not a rule word.
Named as well: `env -S`, and `source` or `.` that reads `/dev/`, `/proc/`, `-` or `<( )`. Not followed, and so not promised: what a variable holds (`bash "$f"`, `$c a`), what happens to a downloaded file later (its download is named), and a name that is put together when the script runs or written with character codes.
In a Node file the rule words count in every string and template, and `eval`, `Function` and `chmod` in the code. A string is quiet when it is compared (`===`, `case`), shown by `console`, or quiet when read as a script as above; a program name given to `spawn` or `execFile` when no shell option is there and, for a shell, the first argument is a literal script file, `path.join(...)`, or `-c` with a text that is quiet. A slash after a value is a division and after an operator, an opening bracket, a keyword such as `return` or the bracket of `if`, `for` or `while` the start of a regular expression. Where that is not certain (after `}`, after `++` or `--` that does not belong to a value, after a word such as `of`, `await`, `get` or `default`, in `</` and at `<!--`) the line is named as not judged and the part is `partial`.
- `node-eval`: `eval(` or `new Function(` with an argument that is not one plain string.
- `node-pipe-to-shell`, `node-rm-interpolated`: an `exec` or `execSync` call whose first argument (a string, a template or a sum of them, on any number of lines) pipes `curl` or `wget` into a shell, or gives `rm` a value put into the text, in any quotes.
- `node-chmod-broad`: `chmod` or `chmodSync` with a literal that lets everyone write, except a sticky mode; a mode that is no literal is named as not judged.
Identical occurrences of one rule in one file are one finding listing every line. The evidence is the rule's meaning and the location; the report never quotes the source line. Status is `unverified` until a reviewer decides. A file the lexer cannot read to a balanced end makes the part `partial` and is named. The work is bounded: a script above 2 MiB, a Node call or a shell command above 4096 characters, and a file whose nested commands need more than 4 MiB of reading are not read further, make the part `partial` and are named. The time grows with the size of a file and not faster.

D6 (report). The default run writes exactly `security-audit-<stamp>.md` and `.json` under `docs/ai/reports` (or `--out <dir>`) and nothing else. Every finding has id, class (`secret`, `vulnerability`, `risky-pattern`), rule or advisory, severity, file or package with version, evidence, status (`confirmed`, `false-positive`, `unverified`) and reason. `--verdicts <file>` applies a reviewer's status and reason by finding id. Every output follows D10. A NOTE says when the report directory is not ignored by git. Exit codes: 0 report written or step done; 2 usage error; 3 refused; 4 report written, but a part failed; 5 verification red.

D7 (honest coverage). The report has a "Coverage" table with one status per part (secrets in files, secrets in history, advisories, shell patterns, Node patterns): `complete`, `partial`, `skipped` or `failed`, with the reason. An unreachable, refusing or malformed advisory source is `failed`; `--offline` is `skipped`; an unsupported manifest (`yarn.lock`, `pnpm-lock.yaml`, `pnpm-workspace.yaml`, `poetry.lock`, `uv.lock`, `Pipfile.lock`, `pyproject.toml`, `go.mod`, `Gemfile.lock`, `Cargo.lock`, `composer.lock`), an image with no advisory mapping or a name that was not sent is `partial`. Every name that was not looked up is a NOTE with its reason: held back by D4, or no answer from the source. A tracked component file that was not read (a sparse checkout, a link) is a NOTE too, and so is a dependency of a `package.json` that the lock file beside it lacks. With any of these the part is never `complete`. The verdict line is `INCOMPLETE` whenever a part is not `complete`, and never says that there are no vulnerabilities; for a package OSV answers with an empty result the report says that OSV lists none, which is also its answer for a name it does not know.

D8 (remediation). State lives in `docs/ai/security-audit/` (`batch.json`, `ledger.jsonl`), which the script makes ignored by git with its own `.gitignore`, so unfixed findings are not committed by accident. `--propose <ids>` admits only findings with status `confirmed` of class `vulnerability` or `risky-pattern`; a secret is always refused, because changing or rotating it is the owner's action. `--approve --by <who>` binds the approval to a digest of the items. `--red <id> --test "<command>" --test-file <path>` refuses an unapproved or edited batch, requires the finding to be still reported, runs the command and records RED only for a real failure (not exit 0, 126, 127, a signal or a timeout) with the digest of the test file. `--green <id>` requires that RED, an unchanged test file, exit 0 from the same command and the finding to be gone; a file that could be read at RED and no longer can is refused. A batch with no admitted item is refused. The agent writes the fix between the two; the script never edits project files. The output of the test command and of the sweep is neither stored nor shown. A test or sweep command with the shape of a secret, and an item whose path is withheld, are refused. `--verify [--sweep-cmd <command>]` requires GREEN for every item, runs each test again, then the full sweep through the canonical dispatcher, and records `pass` or `red` (exit 5). A started batch that is not `pass` refuses every later `--propose`, `--approve` and `--red` of another batch. `--verify --reverted` closes a red or abandoned batch: it requires every item with a RED to be reported again, or its file to be gone while it has no GREEN, and a green sweep. `--green` also refuses a package that is no longer looked up, a new unread part in the item's file or in the lock file beside it, and the same advisory for the same package in a file that did not have it at RED.

D9 (skill). `.aai/SKILL_SECURITY_AUDIT.prompt.md`, the `.claude` wrapper and its generated mirrors, PROFILES extended entries for the five new `.aai` files, a `DOCS_AI_CANON.list` entry `security-audit`, a prompt-diet ledger entry with its pin, the `aai-secrets-preflight` suite-map row widened to the new files, one CHANGELOG entry and the product doc. No CI step and no gate is added.

Accepted limits. The owner chose on 2026-12-25, by menu, "Opravit jen první" (fix only the first): of the round 7 review findings N1 is fixed, and N2 to N4 were accepted. On 2026-12-25, after round 8, the owner chose "Opravit vše v kódu" (fix everything in code): N3, which was L2, is fixed with the rest of D5. L1 and L3 stand. They narrow D4 and the line numbers of D2.
- L1 (N2, narrows D4): a name with a public address in a lock file is sent even when another entry about it is not understood. This is so for a value `null`, `true`, `false` or a number in `overrides`, `resolutions`, `pnpm` or a field the audit does not know; for a field with a name of the fixed list (such as `version`, `files`, `config`) below a field the audit does not know; for a field the audit does not know at the top of a lock file or in an entry of the tree of lock file version 1; and for an address in a lock file that is only named (`yarn.lock`) when it is written with percent signs (`https%3A%2F%2F`). Nothing is named then and the part can read `complete`. `--private` holds such a name back.
- L3 (N4, narrows D2): in a tracked file, each NUL character counts as a line end for the secrets part. A secret below one is found, but the line number given is higher than the one an editor shows.

D10 (one way out). `security-output.mjs` holds every write to the terminal, the report, the state files and the advisory source; the other three modules have none. Text read from a file is shown only in a field whose shape it has; any other value reads `(withheld)`, and a note names the file and line. A message shows an inserted value only when that value went through a shape, so a missing check hides text instead of showing it. The shapes: package name per ecosystem, judged as the file spells it, before folding; version, a list of comparators and version numbers with short prerelease words, or a known branch word (a commit is shown as "(a commit)", an address as "(an address)"); image, host, words and a tag with the shape of a version or of one word; path; advisory id; a sentence for a reviewer's reason and `--by`; a command. A path that is withheld is named by its number in `git ls-files`. None of them accepts a text that matches `SECRET_PATTERNS` in any case, or that holds a run of eight or more letters and digits with two separate numbers, a number of nine or more digits (a date excepted), ten consonants in a row, more than three changes of case in short parts, or more than 40 characters. An address or an image name with a user name has no such shape and is withheld whole. A finding id is made from shown values only. An argument with the shape of a secret, and an `--advisory-url` with a user name, are usage errors. The state files are read back through the same shapes.

What D10 cannot do: a secret that reads like an ordinary word, name, version or path (for example two words with a hyphen, or a word with one number) has the shape of the field and is shown. The report says so.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| Intake AC-001, Will do 1 | Spec-AC-01 | `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh test_9501_secrets_without_values` | Exit 0. Each planted secret is reported by rule, file, line and commit; no planted value occurs in the report, stdout or stderr; nine invented secrets planted in every field of every supported file type occur in no output, state file or request, also on the error paths. RED on the pre-change tree. |
| Intake AC-001, Will do 1 | Spec-AC-02 | `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh test_9502_history_reading` | Exit 0. Secrets added and removed, in a merge result and in a `-diff` file are found; more than 1 MiB of history output is read; a git failure gives `failed` and exit 4. RED on the pre-change tree. |
| Intake AC-002, Will do 1 | Spec-AC-03 | `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh test_9503_advisories_and_ranges` | Exit 0. Findings name the advisory, the range and in_range yes, no or unknown for every source of D4. RED on the pre-change tree. |
| Intake AC-002 | Spec-AC-04 | `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh test_9504_unavailable_is_not_clean` | Exit 0. Unreachable, refusing and malformed sources exit 4 with `failed`; `--offline` and unsupported manifests are named; the verdict is INCOMPLETE in every case. RED on the pre-change tree. |
| Intake AC-001, Will do 1 | Spec-AC-05 | `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh test_9505_risky_patterns` | Exit 0. Every D5 spelling is reported at its line and every negative control is not. RED on the pre-change tree. |
| Intake AC-005 | Spec-AC-06 | `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh test_9506_writes_report_sends_names` | Exit 0. The tree and the git directory outside the report directory are byte-identical; the requests a loopback server received hold only ecosystem and name, and only names D4 allows. RED on the pre-change tree. |
| Intake AC-003, Will do 2 | Spec-AC-07 | `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh test_9507_approved_batch_red_then_green` | Exit 0. Unapproved, edited, secret and unverified items are refused; RED and GREEN are recorded only in that order with the same test. RED on the pre-change tree. |
| Intake AC-004, Will do 2 | Spec-AC-08 | `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh test_9508_sweep_red_stops_batches` | Exit 0. The sweep result is recorded; red exits 5 and blocks later batches until pass or a proven revert. RED on the pre-change tree. |
| Will do 1 and 2, Behaviour changes 1 | Spec-AC-09 | `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh test_9509_skill_wiring_and_docs` | Exit 0. Wrappers, indexes, PROFILES, canon list, suite map, CHANGELOG and product doc name the skill; no workflow names it. RED on the pre-change tree. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN a tracked file or an added history line matches a D2 pattern THEN the audit SHALL report its rule, path, line, commit for history, and status, AND the value of such a line SHALL NOT appear in any output, AND text read from a file SHALL appear in the report, the state files, stdout, stderr or a request only in a field whose D10 shape it has. | planned | — | — | |
| Spec-AC-02 | WHEN the history is read THEN every added line of every commit reachable from a ref SHALL be scanned as a stream, AND a git failure or a missing commit SHALL give status failed and exit 4, never an empty result. | planned | — | — | |
| Spec-AC-03 | WHEN OSV lists an advisory for a component in use THEN the finding SHALL name the advisory, the affected range and whether the version is in it: yes, no or unknown. | planned | — | — | |
| Spec-AC-04 | WHEN the advisory source is unavailable, switched off or cannot cover a component, or a name is held back, THEN the report SHALL name each package that was not looked up and why, AND its verdict SHALL be INCOMPLETE. | planned | — | — | |
| Spec-AC-05 | WHEN a shell or Node script holds a D5 spelling THEN the audit SHALL report its rule, file and lines, AND SHALL NOT report the negative controls, AND WHEN a rule word stands in a form outside the closed list of D5 THEN the audit SHALL name its line and the part SHALL be `partial`. | planned | — | — | |
| Spec-AC-06 | WHEN the audit runs THEN it SHALL write only its report pair, AND SHALL send only ecosystem and package names, AND only a name whose public origin is recorded as D4 defines or that the user marked with --public, never one marked with --private. | planned | — | — | |
| Spec-AC-07 | WHEN a remediation step runs THEN it SHALL be refused without an approved, unchanged batch, AND a fix SHALL count only with the same test recorded failing before it and passing after it. | planned | — | — | |
| Spec-AC-08 | WHEN a batch is verified THEN the full sweep SHALL run and its result SHALL be recorded, AND a red or unfinished batch SHALL refuse every later batch. | planned | — | — | |
| Spec-AC-09 | The skill SHALL have the four wrappers, the index and catalog rows, the PROFILES, canon list and suite-map entries, one CHANGELOG heading and the product doc, AND no CI workflow SHALL run it. | planned | — | — | |

## Implementation plan

Engine in two library modules, CLI in `security-audit.mjs`; tests in one node test file driven by nine selectors of the existing `tests/skills/test-aai-secrets-preflight.sh` (no new suite, so no CI weight or timeout changes). Secret fixtures are built at run time from parts, so no file in the repository holds a string a secret scanner flags.

Seams:
- S1 `pre-commit-checks.sh` to the audit: TEST-9501 runs the real detector text read from the real script, and a missing or renamed `PCC_AWK` block makes the parts `failed`.
- S2 `aai-redact.mjs` export: TEST-9501 finds a provider token by its shape, and `test-aai-redact.sh` stays green.
- S3 the allowlist: TEST-9501 uses the path and fingerprint entry forms of `docs/ai/secrets-allowlist.txt`, the fingerprint computed as the gate prints it.
- S4 the advisory protocol: TEST-9503 and TEST-9504 use a loopback server that answers in the OSV shape, with pages. The live service is exercised only by the real report run.
- S5 git: TEST-9502 uses real repositories, a merge, attributes and a damaged object.

Edge cases: a repository with no commits; no manifests at all; a path with a space or a pipe character; an empty `package.json`; an advisory with several affected intervals, with `last_affected`, or with only commit ranges.

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-9501 | Spec-AC-01 | integration | tests/skills/test-aai-secrets-preflight.sh | `test_9501_secrets_without_values`: planted keyed value, AWS id, GitHub, Slack-like and private-key fixtures in files and history; allowlist path and fingerprint; placeholder; verdicts file; output holds no planted value. The canary case plants nine shapes of an invented secret in every field of each file type, in file names, commit messages and branch names, in the advisory answers, the verdicts file, the batch and the ledger, and checks every output, state file and request of every mode; ordinary names, versions, images and paths are still shown; no module but the output module writes. RED pre-change: no script. | sed:s/String\(v\) : WITHHELD\);/String(v) : String(v));/ in .aai/scripts/lib/security-output.mjs shows a value that went through no shape | green |
| TEST-9502 | Spec-AC-02 | integration | tests/skills/test-aai-secrets-preflight.sh | `test_9502_history_reading`: removed secret, merge-only line, `-diff` attribute, history output above 1 MiB, a private key replaced twice below the same header, damaged object gives failed and exit 4, shallow clone and empty repository named. RED pre-change: no script. | sed:s/'--cc', // in .aai/scripts/lib/security-audit-core.mjs drops what only a merge result adds | green |
| TEST-9503 | Spec-AC-03 | integration | tests/skills/test-aai-secrets-preflight.sh | `test_9503_advisories_and_ranges`: every component source of D4 against a loopback advisory server; one fixture per file name, tag and version file D4 and D7 name; yes, no and unknown; intervals, last_affected, prerelease, pages, withdrawn; a table of about 110 pairs of a version and an advisory in the orders of npm and PEP 440, where what cannot be compared must be `unknown`. RED pre-change: no script. | sed:s/if \(inside === 'all'\) return 'yes';/if (inside === 'all') return 'no';/ in .aai/scripts/lib/security-advisories.mjs calls an affected version safe | green |
| TEST-9504 | Spec-AC-04 | integration | tests/skills/test-aai-secrets-preflight.sh | `test_9504_unavailable_is_not_clean`: closed port, HTTP 500, malformed body, repeating page token, offline, unsupported lock file, unmapped image. RED pre-change: no script. | sed:s/if \(!res\.ok\) throw/if (false) throw/ in .aai/scripts/lib/security-advisories.mjs reads an error answer as no advisory | green |
| TEST-9505 | Spec-AC-05 | integration | tests/skills/test-aai-secrets-preflight.sh | `test_9505_risky_patterns`: one positive per spelling of D5 with its line, every combination of 19 beginnings, 17 wrappers and 20 commands, lines whose command is not known are named, downloads that reach a shell over several lines, in 10 kinds of gap and about 45 layouts, each reported or named, with quiet controls; rule words in forms outside the closed list are named and those inside it are quiet; a slash after 34 kinds of value in a Node file; CPU time for 48 crafted shapes at 20,000 and 160,000 characters, against a linear reference on the same machine; crafted files that must be read within a time limit and named as partly read, negative controls (quoted, comment, heredoc, string, sticky mode, literal eval), unbalanced file named; 6 commands inside each of about 40 nested constructs, joined redirections, commands in quoted text and behind other programs, 60 Node calls, each reported or named, with quiet controls. RED pre-change: no script. | sed:s/if \(hasBareExpansion\(rmArgs\)\)/if (false)/ in .aai/scripts/lib/security-audit-core.mjs drops the unquoted rm rule | green |
| TEST-9506 | Spec-AC-06 | integration | tests/skills/test-aai-secrets-preflight.sh | `test_9506_writes_report_sends_names`: digest of the work tree and git directory before and after; recorded request bodies; only names with a recorded public origin or a `--public` mark are sent; every case of review rounds 1 to 3 (private registries and indexes, own packages, own-owner actions, sparse checkout), look-alike addresses, tags that record no origin, 20 records against a good address, names of built-in object members and `--private` names are absent. A second case makes the inputs itself: every delimiter put in at, and in place of, every character of the public address, the version, the name, an action, an image, a page address, a tag and nine invented secrets, and every character taken out; none of them is sent, also not beside a good entry for the same name. A third case holds a good entry back by 24 key shapes in 9 fields, 16 targets in 5 fields, unread and broken files, with controls for the fields that say nothing. RED pre-change: no script. | sed:s/else if \(!recorded\.has\(keyOf\(c\)\)\)/else if (false)/ in .aai/scripts/lib/security-advisories.mjs sends a name without a recorded origin | green |
| TEST-9507 | Spec-AC-07 | integration | tests/skills/test-aai-secrets-preflight.sh | `test_9507_approved_batch_red_then_green`: refusals (unapproved, edited, secret, unverified, passing test as RED, missing command as RED, GREEN without RED, changed test, finding still there) and the accepted path. RED pre-change: no script. | sed:s/if \(b\.approved_items_sha256 !== itemsDigest\(b\)\) refuse/if (false) refuse/ in .aai/scripts/security-audit.mjs accepts a batch edited after its approval | green |
| TEST-9508 | Spec-AC-08 | integration | tests/skills/test-aai-secrets-preflight.sh | `test_9508_sweep_red_stops_batches`: verify before GREEN refused; red sweep recorded, exit 5, later proposal refused; pass and proven revert unblock. RED pre-change: no script. | sed:s/if \(last\.status === 'red'\) refuse/if (false) refuse/ in .aai/scripts/security-audit.mjs lets a batch follow a red one | green |
| TEST-9509 | Spec-AC-09 | inspection | tests/skills/test-aai-secrets-preflight.sh | `test_9509_skill_wiring_and_docs`: wrappers, indexes, sync check, PROFILES, canon list, suite map, CHANGELOG, product doc, no workflow reference. RED pre-change: no wrapper. | sed:s/SKILL_SECURITY_AUDIT\.prompt\.md first/SKILL_SECURITY_AUDT.prompt.md first/ in .claude/skills/aai-security-audit/SKILL.md breaks the pointer | green |

Updated existing assertions (not new rows): the wrapper counts and generated-row list of `tests/skills/test-aai-harness-shims.sh`, and the TEST-012 pin of `tests/skills/test-aai-prompt-diet.sh`.

Material untested risk: the live OSV service (shape or availability) is seen only in the real report run; a secret with the shape of an ordinary name is shown (D10); the risky-pattern and lexer rules are text rules, so other spellings are missed by design and listed in the report; a recorded public origin is what a file says, with the limits D4 names.

## Attack on the change before validation

Tried on the implementation, input by input against every output (Markdown, JSON, terminal, stderr, `batch.json`, `ledger.jsonl`, the request). Scripts, not only reading; each defect found has a fixture now.

| Input | What was planted or crafted | Result |
|-------|-----------------------------|--------|
| Workflow, action file | name, owner, ref, comment after a commit, docker reference with password, block scalar text | withheld or dropped; text of a `run` block is no component |
| Lock files 1, 2 and 3, `package.json` | name, version, address, alias, key, nested entry, broken JSON | withheld; an address in `version` is a record against the name. Found by review and fixed: a key with `>` in its range |
| Requirements | bare name, value line, extras, marker, URL, index, hash, include | a line outside the requirement form is withheld whole. Found and fixed: a withheld PyPI name came back after folding |
| Dockerfile, compose file | user and password, tag, digest, variable default, stage, `--from`, mount, heredoc | withheld or dropped |
| HTML | package, version, host, combine list, text, comments, unfinished tags | withheld; a page records no origin, so no reading of its markup decides what is sent |
| Edited public forms | about 5000 edits of the registry address, each with its own name, alone and beside a good entry; the same for name, version, action, image, page address, tag and nine secrets in two letter cases | nothing sent |
| Shell lines, compared with bash | 6000 random lines of assignments, redirections, wrappers, quotes and nested commands, run with stub commands; each line where bash started `rm` with a bare expansion must be reported or named | none missed. Found and fixed: `function g { rm $x; }`, a redirection before the command |
| Nested shell forms, compared with bash | 9000 random scripts of `${ }`, `$(( ))`, heredocs, quoted scripts, `eval`, `trap` and joined redirections, one to three deep | none missed. Found and fixed: a line end inside quotes ended the command, `rm&>f`, `r"m"` inside quoted text |
| 250 further spellings, tried one by one | pipes into blocks, interpreters, arrays, modes, Node calls | silent only where the rules or the limits say so |
| Downloads over several lines, compared with bash | 3500 random layouts of pipes, blocks, substitutions, heredocs and quoted scripts with a stub download | none missed. Found by review and fixed: a line end after `$(`, a comment after a pipe. Found by this comparison and fixed: a block piped into a block |
| Random shell scripts, run by bash with stubs for rm, chmod, curl, wget and ssh | 7000 scripts: every rule in blocks, functions, substitutions, heredocs, quoted texts written to files or given to other shells | none silent at the end. Found by this comparison and fixed: `-c "$v"`, a download by an unknown program, a default value in a quoted text, a heredoc inside a substitution, a value read with its name |
| Random Node sources, run in a `vm` context with stubs | 18000 sources, 16500 of them valid: 35 kinds of value before a slash, regular expressions with quotes, rules in every kind of text | none silent |
| CPU time of crafted input | 5500 shapes, 60,000 to 480,000 characters | linear. Found and fixed: a function defined and called thousands of times |
| Private keys in the history | RSA, EC and OpenSSH blocks replaced below the same header, moved, merged | each key once |
| Shell and Node files | arguments, headers, assignments, modes | never quoted; a word with the shape of a secret does not enter the id |
| File names, links, deleted files, commit messages, branches | the value itself | withheld, named by number |
| Allowlist | globs, fingerprints, nonsense, many stars | named by line; the match is linear in text times glob |
| Advisory answers | id, alias, severity, range, version list, error body | withheld; error bodies are not read |
| Verdicts, batch, ledger, arguments | id, reason, name, command, path, torn JSON | withheld or refused |
| About 200 crafted long or nested files | options, brackets, quotes, templates, stars, continuations, 200000 listed versions | at most 3 s each. Found and fixed: 60000 nested `rm $(` took 13 s, 60000 open regular expressions 8 s |
| 14 further shapes of a secret | UUID, JWT, base64 with a slash, symbols, digits, random letters, words, name with a number | words, short parts, capitals with vowels, and a word with one number are shown: the limit D10 names |

## Verification

- RED: each selector exits non-zero on the pre-change tree; logs under `docs/ai/tdd/spec-security-audit-with-remediation/`.
- GREEN: each selector exits 0, and `test-aai-secrets-preflight.sh`, `test-aai-redact.sh`, `test-aai-prompt-diet.sh`, `test-aai-layer-profiles.sh`, `test-aai-harness-shims.sh` and `test-aai-hygiene-pack.sh` pass whole.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- One real report over this repository with advisory lookups, kept outside the repository and given to the owner; its findings are never put in the pull request.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test and mutation records under `docs/ai/tdd/spec-security-audit-with-remediation/`, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.

### Evidence by strategy

| Strategy     | Evidence this spec may demand                                   |
|--------------|-----------------------------------------------------------------|
| tdd / hybrid | stored RED artifact per AC-gating test (docs/ai/tdd/) plus the full verification matrix — unchanged |
| loop         | per-TEST-xxx green runs; RED-proof observed, storage optional    |
| direct       | targeted regression tests green (exit codes) plus the scoped diff — NO stored RED artifact, NO matrix beyond the declared versions |
| untested     | the recorded strategy rationale plus the scoped diff — no test suites demanded for the scope itself |

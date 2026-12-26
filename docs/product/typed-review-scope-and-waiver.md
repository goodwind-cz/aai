---
id: typed-review-scope-and-waiver
type: product
capability: typed-review-scope-and-waiver
status: current
delivered_by:
  - typed-scope-and-waiver-writes
spec: docs/specs/SPEC-0408-spec-typed-scope-and-waiver-writes.md
updated: 2026-12-26
---

# Review scopes for file names with spaces and commas, and validation waivers written by a command

## What it does

The list of files a review covers can now hold file names with spaces, commas, semicolons or accented letters. A few names are refused, for example one with a backslash or a control character. Each path is written on its own and every tool reads back exactly that path. A scope that could be read in two ways is refused when it is written, instead of failing later while the pull request is being opened.

A validation waiver, the recorded decision to open a pull request without a validation run, is written by one command instead of typing a fixed text format by hand. Who may waive and what must be named has not changed.

## How to use it

Write a list of paths, one flag per path. A folder ends with `/`:

```
node .aai/scripts/state.mjs set-code-review --scope-path "docs/my file, v2.md" --scope-path src/lib/
```

A range or plain paths still work as text:

```
node .aai/scripts/state.mjs set-code-review --scope "main...HEAD"
```

Write a waiver. The reason and the owner's authority come from files, or one of them from standard input with `-`:

```
node .aai/scripts/validation-waiver.mjs write --by operator --ref <ride> --at 2026-12-24T10:00:00Z --reason-file reason.txt --authority-file authority.txt
```

`authority.txt` says where the owner decided, for example `chat, 2026-12-24, answer "2"`. A waiver the agent gives itself uses `--by agent` and no authority file; it is reported as self-waived, as before.

On Windows PowerShell 5.1 use files for text with accented letters: its pipeline replaces them with `?` unless `$OutputEncoding` is set to UTF-8.

## Data model

- `docs/ai/STATE.yaml`, `code_review.scope`: either text as before, or a list with one quoted path per line. Existing files are not rewritten.
- `docs/ai/STATE.yaml`, `last_validation.notes`: the waiver record in its unchanged format, followed by `Owner authority: <text>` for an owner waiver.

## Interfaces and contracts

- `state.mjs set-code-review --scope-path <path>` (repeatable): stores the list. Refused with exit 2: an empty path, an absolute path or drive letter, a backslash, `.` or `..` segments, whitespace at either end, control characters, or use together with `--scope`.
- `state.mjs set-code-review --scope <text>`: refused with exit 2 when the text holds `;`, a backslash, `*`, `?` or a quoted path, when it names an existing file whose name has a space or comma, or when a range is also a file name. The message names the cause and `--scope-path`.
- `check-committed-scope.mjs --from-state` and the product documentation check read a scope the same way. Text splits at spaces and commas. A list edited by hand into another shape is reported as not readable, and nothing from it is used.
- `validation-waiver.mjs write`: exit 0 written and read back, 1 refused because of the current state (a pass or fail recorded last or for this ride, another ride in focus, or a file that is not in the form the tools write), 2 a missing value or text that cannot be stored unchanged (a double quote in the reason, more than one line, more than 8000 characters), 3 a subagent may not write.
- In a STATE file that only the AAI tools wrote, a scope write and a scope clear change only their own entries. Many hand edits that make this unsafe are noticed: the command then exits 1, names the lines and writes nothing. Not all are; see Limits.
- A waiver is written only when `last_validation` and `metrics` stand in the exact form the AAI tools write. Otherwise the command exits 1, names the first line that does not fit and writes nothing. Bring that line into the form of `.aai/templates/STATE_TEMPLATE.yaml` and run the command again.
- `state.mjs set-validation --keep-verdict`: refused with exit 1 while a pass or fail is recorded, another ride is in focus or the file is not in that form; the waiver command uses it.
- `unattended-gate.mjs`: an ambiguous scope answer gives no command, so the ride stops for a person.

## Limits

- A path with a space that does not exist yet, written with `--scope`, is still read as two paths. The check before the pull request then reports the parts as missing. Use `--scope-path`.
- `--scope-path` takes the path literally. A range or a pattern given there is stored as a file name, and the check before the pull request reports it as missing.
- On a STATE file edited by hand, a scope write can go wrong without a message: it may land in the wrong block, add a second key or leave a file that is no longer valid YAML, and still exit 0. Bring the file into the form of `.aai/templates/STATE_TEMPLATE.yaml` first. Examples, not a complete list:
  - the key of the next block has a space before its colon or stands in quotes (`last_validation :`): a scope field can go into that block;
  - the scope key is written as `? scope`: a second `scope:` is added;
  - the key `code_review` is quoted, has a space before the colon or uses `? `: a second block is added that hides the first; with all fields in one `{...}` line under it the file can no longer be read;
  - a `---` or `...` line stands right after `code_review`: the file can no longer be read;
  - the last value of the block is `|+` or `>+` text that ends in blank lines: the text can lose them.
- Text with the characters U+0085, U+2028 or U+2029 that another `state.mjs` command stored in `last_validation` or `metrics` also makes the waiver command refuse.
- The waiver command also refuses harmless hand edits in `last_validation` and `metrics`, for example a comment, a quoted key or a key of your own.
- The characters U+FFFE and U+FFFF in a reason, an authority text or a `--scope` text are stored as given, and a strict YAML parser then rejects `docs/ai/STATE.yaml`.
- Scripts from before this change read a list of paths as an empty scope: `check-committed-scope.mjs` then reports nothing to check and exits 0 unless `--strict` is given. Update all scripts of a project together.
- The command records who waived and the stated authority; it cannot verify them.

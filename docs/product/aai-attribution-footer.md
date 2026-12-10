---
id: aai-attribution-footer
type: product
capability: aai-attribution-footer
status: current
delivered_by:
  - aai-attribution-footer
spec: docs/specs/SPEC-DRAFT-spec-aai-attribution-footer.md
updated: 2026-12-10
---

# AAI attribution on commits, pull requests and issue comments

## What it does

Commits, pull request bodies and issue write-back comments that AAI writes in a
project now end with an AAI attribution. It replaces the harness default
"Generated with Claude Code" footer and the `Co-Authored-By: Claude` and
`Claude-Session` commit trailers. The line names the factory, then the model and
the harness: `Powered by AAI (claude-opus-5-5, Claude Code)` on a pull request or
issue comment, and the git trailer `Powered-by: AAI (claude-opus-5-5, Claude Code)`
on a commit. A project can change the text or turn it off with one config key,
for example for licensing reasons.

## How to use it

Nothing to do for the default. To change it, add one line to the project-owned
`docs/ai/project-config.yaml`:

```yaml
attribution: "ACME factory ({model}, {harness})"
```

The value is the text after `Powered by` (pull request and issue line) and after
`Powered-by:` (commit trailer). `{model}` and `{harness}` are filled from the
running session, and a part that is not known is left out with its comma. Use
`attribution: none` to write no attribution at all. Remove the line to go back
to the default.

Agents render the attribution with one command:

```bash
node .aai/scripts/attribution.mjs footer --body-file pr-body.md --model claude-opus-5-5
node .aai/scripts/attribution.mjs commit-msg --message-file msg.txt --model claude-opus-5-5
node .aai/scripts/attribution.mjs line      # print the line only
node .aai/scripts/attribution.mjs trailer   # print the trailer only
```

The scripts that commit or open a pull request themselves (intake submission,
the release cut and the release finish) apply the same attribution. They take
the model from the `AAI_MODEL` environment variable.

## Data model

One new key in `docs/ai/project-config.yaml`: `attribution:`, a top-level
scalar. Absent means the default template `AAI ({model}, {harness})`; `none`
disables; any other value of 1 to 200 characters is a template whose only braces
are `{model}` and `{harness}`. An invalid value writes no attribution and prints
a NOTE, and the file is reported as malformed like any other error in it. A
valid `none` stays in force even when another section of the file has an error.

## Interfaces and contracts

- `node .aai/scripts/attribution.mjs line|trailer [--model <id>] [--root <dir>]`:
  prints the line or the trailer, or nothing when disabled. Exit 0; NOTEs on
  stderr.
- `node .aai/scripts/attribution.mjs footer --body-file <f>`: rewrites the file
  in place. Removes the harness default footer, then ends the body with a blank
  line and the attribution line. Running it twice changes nothing.
- `node .aai/scripts/attribution.mjs commit-msg --message-file <f>`: rewrites
  the message in place. Removes `Co-Authored-By: Claude ...` and
  `Claude-Session:` lines and appends the `Powered-by:` trailer, which
  `git interpret-trailers --parse` reads. A human co-author line stays.
- Exit 2 on a usage error or an unreadable file.
- `AAI_MODEL`: the model id a script uses when no `--model` is given. The
  harness comes from the same detection the telemetry uses (`AAI_HARNESS`
  overrides it).

## Limits and non-goals

- AAI controls only what AAI writes. A harness can still add its own footer to
  a pull request created outside AAI.
- Agent-written commits follow the rule in `.aai/AGENTS.md`; no git hook
  enforces it.
- No harness tells a script which model runs it. A script run without
  `AAI_MODEL` names the harness only.
- The harness footer forms that get removed are a fixed list of known strings.

## Links

- Request: docs/issues/CHANGE-0290-aai-attribution-footer.md
- Spec: docs/specs/SPEC-DRAFT-spec-aai-attribution-footer.md
- Validation evidence: docs/ai/reports/ (validation report for aai-attribution-footer)

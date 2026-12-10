---
id: spec-aai-attribution-footer
type: spec
number: 366
status: done
mutation_gate: v1
frozen_sha256: 5a3aa4e1ad9124288e85f5de57f23337ab668afd8af65655a6777b0d04840425
ceremony_level: 2
links:
  requirement: aai-attribution-footer
  intake: docs/issues/CHANGE-0290-aai-attribution-footer.md
  rfc: null
  pr: []
  commits: []
---

# Commits, PR bodies and issue comments written in an AAI project carry an AAI attribution, set per project

SPEC-FROZEN: true

## Links

- Intake: docs/issues/CHANGE-0290-aai-attribution-footer.md (ref `aai-attribution-footer`)
- Owner decisions (2026-12-10, recorded as `planning_decision` lines for ref `aai-attribution-footer` in `docs/ai/decisions.jsonl`): the default PR and issue line, the default commit trailer, model and harness from the running session with unknown parts omitted, one per-project key with absent, template and `none` values, a canon rule that the AAI attribution replaces the harness default, and one shared helper for every script that composes a commit message, a PR body or an issue comment.
- Canon read: .aai/AGENTS.md (Rules, commit gating policy), .aai/SKILL_PR.prompt.md (steps 4 and 5, PR body template), .aai/SKILL_SHIP.prompt.md (step 6), .aai/SKILL_ISSUES.prompt.md (step 6 write-back), .aai/workflow/WORKFLOW.md (Ceremony levels), `protected_paths_l3` in docs/ai/docs-audit.yaml
- Prior art: docs/specs/SPEC-0290-spec-consumer-config-routing-override.md (the project-owned config file and its parser), .aai/scripts/lib/harness.mjs (harness detection, SPEC-0177)
- Technology contract: docs/TECHNOLOGY.md

## Implementation strategy

- Strategy: tdd
- Rationale: The change adds a parser grammar to a shared config file, a renderer with an omission rule, and two text rewriters (PR or issue body, commit message) that delete harness lines. Each can lose or corrupt text, and each is observable from a fixture through the real CLI or the real script. Every row is observed RED on the pre-change tree first, with a stored RED artifact and a mutation record.

## Isolation and review

- Worktree recommendation: recommended
- Worktree rationale: PR-bound scope across the vendored layer (scripts, prompts, a shared config parser) while two other rides run in sibling worktrees; the main checkout holds another session.
- User decision: worktree (the orchestrator directed a dedicated worktree from origin/main before planning)
- Base ref: main
- Worktree branch/path: change/aai-attribution-footer at /Users/ales/Projects/aai-worktrees/aai-attribution-footer
- Inline review scope: not applicable (worktree)
- Code review: required. Scope: `.aai/scripts/lib/attribution.mjs`, `.aai/scripts/attribution.mjs`, `.aai/scripts/lib/project-config.mjs`, `.aai/scripts/lib/harness.mjs`, `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/aai-release.mjs`, `.aai/scripts/release-finish.mjs`, `.aai/AGENTS.md`, `.aai/SKILL_PR.prompt.md`, `.aai/SKILL_SHIP.prompt.md`, `.aai/SKILL_ISSUES.prompt.md`, `.aai/system/PROFILES.yaml`, `tests/skills/test-aai-attribution.sh`, `tests/skills/test-aai-release.sh`, `tests/skills/test-aai-release-notes.sh`, `tests/skills/lib/intake-doc-pr.test.mjs`, `tests/skills/lib/release-notes-docs.test.mjs`, `tests/skills/suite-map.yaml`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `tests/skills/test-aai-suite-reuse.sh`, `docs/product/aai-attribution-footer.md`, `docs/product/consumer-config.md`, `CHANGELOG.md`

## Design

D1 Config key. The key is `attribution:`, a top-level scalar line in `docs/ai/project-config.yaml`. That file is the project-owned config (SPEC-0290): no sync, update or AAI script writes, seeds or deletes it, and it already has a zero-dependency parser in `.aai/scripts/lib/project-config.mjs`. The other project-owned files are worse homes: `docs/ai/docs-audit.yaml` configures gates, `docs/ai/merge-policy.yaml` configures merge lanes, and anything under `.aai/` is replaced on update. Grammar: `attribution: <value>`, the value optionally wrapped in one pair of single or double quotes.
- Absent key: the default applies.
- `none` (after unquoting): no attribution on any surface.
- Any other value is a template: 1 to 200 characters, no control characters, and the only `{` and `}` allowed are the placeholders `{model}` and `{harness}`.
- An empty value, an over-long value, an unknown placeholder or a stray brace, a repeated `attribution:` line, or an indented row under it is an error.

D2 Errors and the rest of the file. The file stays all or nothing for `routing_override@<harness>` and `pricing:`: an attribution error makes the file malformed, so dispatch and `/aai-doctor` report it as they report any other error. The attribution value resolves from its own line only, so an error elsewhere in the file never turns a valid `attribution: none` back into the default. An invalid attribution value means no attribution, with a NOTE on stderr. It fails closed because a project may set the key for licensing reasons.

D3 Rendering. The default template is `AAI ({model}, {harness})`. The PR and issue line is `Powered by ` plus the rendered template, and the commit trailer is `Powered-by: ` plus the rendered template. The key therefore sets the text after `Powered by`, and one key drives all three surfaces. `{model}` is the `--model` argument, else the `AAI_MODEL` environment variable. A value that fails the model-id grammar the routing override already uses is omitted with a NOTE. `{harness}` is the display label of `detectHarness(process.env)` from `.aai/scripts/lib/harness.mjs`: `claude` is Claude Code, `codex` is Codex, `gemini` is Gemini CLI, `cursor` is Cursor, and `unknown` is omitted. The labels sit next to `HARNESS_VALUES`, and no new detection is added. When a part is unknown it is omitted and the brackets are tidied: `(, x)` becomes `(x)`, `(x, )` becomes `(x)`, and `()` is removed. A template that renders empty means no attribution, with a NOTE.

D4 Rewriters.
- `footer` deletes every line that is the harness default PR footer (`Generated with Claude Code`, in plain or link form, with or without the robot emoji prefix). It also deletes any earlier copy of the current line and trailing blank lines, then appends a blank line and the attribution line. Running it twice gives identical bytes. Under `none` it only deletes.
- `commit-msg` deletes every `Co-Authored-By:` trailer whose value starts with `Claude`, every `Claude-Session:` line, and every earlier `Powered-by:` line. It then appends the trailer: joined to the last paragraph when that paragraph is already a trailer block and is not the subject, otherwise as a new paragraph. `git interpret-trailers --parse` reads it as a trailer. A human `Co-Authored-By:` line survives. Under `none` it only deletes.

D5 One helper. `.aai/scripts/lib/attribution.mjs` exports `resolveAttribution({ root, env, model })`, which returns `{ line, trailer, notes, commitArgs, footer(text), commitMessage(text) }`. `commitArgs` is `['-m', trailer]`, or `[]` when there is no trailer. The CLI `.aai/scripts/attribution.mjs` exposes `line`, `trailer`, `footer --body-file <f>` and `commit-msg --message-file <f>`, each with `--model <id>` and `--root <dir>`. It exits 0, prints NOTEs on stderr, and exits 2 on a usage error or an unreadable file.

D6 Script call sites. These are measured with a grep for `commit -m`, `'commit'`, `prCreate`, `prEdit`, `gh issue comment` and `gh pr create` over `.aai/scripts`:
- `intake-doc-submit.mjs`: its commit and its PR body.
- `aai-release.mjs`: the release-cut commit.
- `release-finish.mjs`: its commit, the PR body it creates and the PR body it rewrites on a re-cut.
- Excluded, each for a stated reason that TEST-6625 pins:
  - `golden-flow.mjs`: fixture commits in a scratch repository.
  - `release-dry-run.mjs`: a disposable rehearsal commit that is never pushed.
  - `migrate-state-to-local.mjs`: prints a command for a person to run.
  - `allocate-doc-number.mjs`: an L3 path, and its reservation objects never reach a branch.
  - `aai-feedback-upsert.mjs`: upstream feedback filings, whose redacted and deduplicated payloads are not delivered work.
  - `hitl-channel.mjs`: HITL questions posted to a PR thread.
- Not changed, because measurement disproves the intake's assumption: `close-work-item.mjs`, `merge-cleanup.mjs` and `release-cut.mjs` compose no commit message, PR body or issue comment. The issue close comment is agent-written under SKILL_ISSUES step 6.

D7 Canon.
- `.aai/AGENTS.md` Rules gains an attribution policy: in an AAI project the AAI attribution replaces the harness default PR footer and the harness `Co-Authored-By` and `Claude-Session` trailers. It is rendered only by `attribution.mjs` from the project's `attribution` key. A script that commits reads the model from `AAI_MODEL`.
- SKILL_PR step 4 runs `commit-msg` on the message file before `git commit -F`.
- SKILL_PR step 5 runs `footer` on the PR body file before `gh pr create` or `az repos pr create`.
- SKILL_SHIP step 6 keeps that line last when it saves evidence in the PR body.
- SKILL_ISSUES step 6 runs `footer` on the write-back comment body.
- Harness instructions say the project's own instructions take precedence over their attribution guidance, so the AGENTS.md rule is the mechanism for agent-written commits. Text a harness adds outside AAI stays outside scope (intake).

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01: the helper's line, SKILL_PR naming it, and the script-authored PR bodies.
- Intake AC-002 maps to Spec-AC-02: the issue comment carries the same line, and SKILL_ISSUES names the helper.
- Intake AC-003 maps to Spec-AC-03: a custom value, `none`, an invalid value, and the shared-file seam with routing and pricing.
- Intake AC-004 maps to Spec-AC-04: the harness footer is deleted, and no AAI file hard-codes it.
- Intake AC-005 maps to Spec-AC-05: commit trailers from the helper, from both committing scripts, and from the canon rule.
- Intake AC-006 maps to Spec-AC-06: the config value changes or removes the trailer.
- The companion obligations of the prompt corpus map to Spec-AC-07.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
| --- | --- | --- | --- | --- | --- |
| Spec-AC-01 | WHEN `attribution.mjs footer --body-file <f> --model claude-opus-5-5` runs with `AAI_HARNESS=claude` and no project config on a PR body, the body's last line SHALL be exactly `Powered by AAI (claude-opus-5-5, Claude Code)`, preceded by a blank line, and a second run SHALL leave the file byte-identical. Without a model the line SHALL be `Powered by AAI (Claude Code)`. With `AAI_HARNESS=unknown` it SHALL be `Powered by AAI (claude-opus-5-5)`. With neither it SHALL be `Powered by AAI`. `AAI_MODEL` SHALL fill the model when `--model` is absent, and an invalid model id SHALL be omitted with a NOTE. WHEN `release-finish.mjs` creates the release PR and when it rewrites that body on a re-cut, each body file SHALL end with the line rendered for that environment. | done | TEST-6620, TEST-6621; docs/ai/reports/VALIDATION-20261210T162100Z-aai-attribution-footer.md | — | — |
| Spec-AC-02 | WHEN an issue write-back comment body is passed through `attribution.mjs footer`, its last line SHALL equal the stdout of `attribution.mjs line` for the same environment, which is the same line a PR body gets. SKILL_ISSUES step 6 SHALL name `attribution.mjs footer --body-file`. No `.aai/scripts` file other than the excluded `aai-feedback-upsert.mjs` SHALL run `gh issue comment` or `gh issue close`. | done | TEST-6622; docs/ai/reports/VALIDATION-20261210T162100Z-aai-attribution-footer.md | — | — |
| Spec-AC-03 | WHEN `docs/ai/project-config.yaml` holds `attribution: "ACME ({model})"`, `line --model m` SHALL print `Powered by ACME (m)`. WHEN it holds `attribution: none`, `line` and `trailer` SHALL print nothing and `footer` SHALL add no line. WHEN the value is empty, 201 characters long, holds `{modle}`, or the key is repeated, `line` SHALL print nothing and exit 0 with a NOTE on stderr, and `loadProjectConfig` SHALL report the file malformed. WHEN the same file also holds a valid `routing_override@claude` row and a valid attribution, the orchestration dispatch SHALL still apply the override. WHEN a pricing error sits next to `attribution: none`, the attribution SHALL stay none. | done | TEST-6623, TEST-6624; docs/ai/reports/VALIDATION-20261210T162100Z-aai-attribution-footer.md | — | — |
| Spec-AC-04 | WHEN a body ends with the harness default footer in any of its three forms (link form with the robot emoji, link form without it, plain `Generated with Claude Code`), `footer` SHALL remove it under the default and under `none`. No file under `.aai/` other than `.aai/scripts/lib/attribution.mjs` SHALL contain the text `Generated with`. Every `.aai/scripts` file that runs a git commit with `-m`, `prCreate`, `prEdit` or `gh issue comment` SHALL import `lib/attribution.mjs` or appear on the D6 exclusion list. | done | TEST-6625; docs/ai/reports/VALIDATION-20261210T162100Z-aai-attribution-footer.md | — | — |
| Spec-AC-05 | WHEN `attribution.mjs commit-msg --message-file <f> --model claude-opus-5-5` runs with `AAI_HARNESS=claude` on a message carrying `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` and `Claude-Session: <url>`, `git interpret-trailers --parse` SHALL print exactly one line, `Powered-by: AAI (claude-opus-5-5, Claude Code)`. A human `Co-Authored-By:` line SHALL survive. A subject-only message SHALL gain the trailer as a separate paragraph. A second run SHALL be byte-identical. A real `git commit -F` of the result SHALL show the trailer in `%(trailers)`. The commits made by `intake-doc-submit.mjs` and `aai-release.mjs` in their fixtures SHALL carry that trailer, with `AAI_MODEL` and `AAI_HARNESS` set, and SHALL still carry their `no-notes:` reason. `.aai/AGENTS.md` SHALL state that the AAI attribution replaces the harness default footer and the `Co-Authored-By` and `Claude-Session` trailers. SKILL_PR step 4 SHALL name `attribution.mjs commit-msg`, and SKILL_PR SHALL name `attribution.mjs footer` for the PR body. | done | TEST-6626, TEST-6627, TEST-6628, TEST-6629; docs/ai/reports/VALIDATION-20261210T162100Z-aai-attribution-footer.md | — | — |
| Spec-AC-06 | WHEN the config holds `attribution: "ACME ({model})"`, `trailer --model m` SHALL print `Powered-by: ACME (m)`, and `commit-msg` SHALL append that trailer. WHEN it holds `attribution: none`, `trailer` SHALL print nothing, `commit-msg` SHALL delete the Claude trailers and add none, and `resolveAttribution(...).commitArgs` SHALL be an empty array. | done | TEST-6630; docs/ai/reports/VALIDATION-20261210T162100Z-aai-attribution-footer.md | — | — |
| Spec-AC-07 | `.aai/system/PROFILES.yaml` SHALL classify `.aai/scripts/attribution.mjs` and `.aai/scripts/lib/attribution.mjs`. The diet ledger SHALL carry a `JUSTIFIED_ADDITIONS` entry for `aai-attribution-footer` equal to the measured prompt-corpus growth. The TEST-012 pin and the TEST-3278 dated credit SHALL pass with that growth credited. `.aai/ORCHESTRATION.prompt.md` SHALL stay within its 45-line ceiling (hygiene-pack TEST-011); this ride does not edit it. | done | TEST-6631; docs/ai/reports/VALIDATION-20261210T162100Z-aai-attribution-footer.md | — | — |

## Implementation plan

- `.aai/scripts/lib/project-config.mjs`: `parseProjectConfig` accepts the `attribution:` line per D1 and D2 and returns `attribution: { state: absent, template, none or invalid, template, error }` whether or not the rest of the file parses. It exports `ATTRIBUTION_DISABLE = 'none'` and `parseAttributionValue`.
- `.aai/scripts/lib/harness.mjs`: `HARNESS_LABELS`, keyed by every non-unknown `HARNESS_VALUES` entry.
- `.aai/scripts/lib/attribution.mjs` (new): `resolveAttribution`, `renderTemplate`, and the two rewriters per D3 to D5.
- `.aai/scripts/attribution.mjs` (new): the CLI per D5.
- `.aai/scripts/intake-doc-submit.mjs`, `.aai/scripts/aai-release.mjs`, `.aai/scripts/release-finish.mjs`: call sites per D6.
- Prompts per D7. `.aai/system/PROFILES.yaml` classifies the two new files with their script and lib siblings. `tests/skills/suite-map.yaml` gains an `aai-attribution` row.
- Docs: `docs/product/aai-attribution-footer.md` (new), a paragraph in `docs/product/consumer-config.md`, and one `CHANGELOG.md` entry `## [unreleased] — feat: ...`.

Seams crossed:
- One config file has three tenants. TEST-6624 writes routing, pricing and attribution into one file and asserts the dispatch result and the attribution result.
- The helper feeds the scripts. TEST-6621, TEST-6627 and TEST-6628 run the real scripts and read the real commit or body file.
- The helper's output is read by git. TEST-6626 parses it with `git interpret-trailers` and makes a real commit.
- Prompts instruct agents that call the CLI. TEST-6622 and TEST-6629 are static; see residual risks.

## Test Plan

Bash rows run as `bash tests/skills/<suite> <test function>` through `bash .aai/scripts/aai-run-tests.sh`. Rows in `test-aai-release-notes.sh` are bash wrapper functions that run the node test with that TEST id (the suite's existing `run_docs_case` pattern).

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
| --- | --- | --- | --- | --- | --- | --- |
| TEST-6620 | Spec-AC-01 | integration | tests/skills/test-aai-attribution.sh | `test_6620_footer_default_and_omission`: footer on a PR body fixture with AAI_HARNESS=claude and --model, then the omission matrix (no model, harness unknown, neither, AAI_MODEL fallback, invalid id with NOTE) and a byte-identical second run. RED pre-change (no CLI). | sed:s/AAI \(\{model\}, \{harness\}\)/AAI (\{harness\})/ in .aai/scripts/lib/attribution.mjs drops the model | green |
| TEST-6621 | Spec-AC-01 | integration | tests/skills/test-aai-release.sh | `test_6621_release_pr_body_attribution`: the fake gh of the release-finish fixture records the create and re-cut edit body files under AAI_HARNESS=codex and AAI_MODEL=gpt-test; each ends with `Powered by AAI (gpt-test, Codex)` and still carries its no-notes line. RED pre-change. | sed:s/attr\.footer\(/String(/g in .aai/scripts/release-finish.mjs writes bodies without the line | green |
| TEST-6622 | Spec-AC-02 | integration | tests/skills/test-aai-attribution.sh | `test_6622_issue_comment_same_line`: a write-back comment body through footer ends with the stdout of `line` for the same environment; SKILL_ISSUES step 6 names `attribution.mjs footer --body-file`; a grep over .aai/scripts finds `issue comment` or `issue close` only in aai-feedback-upsert.mjs. RED pre-change. | sed:s/attribution\.mjs footer --body-file/attribution.mjs line/ in .aai/SKILL_ISSUES.prompt.md drops the write-back step | green |
| TEST-6623 | Spec-AC-03 | integration | tests/skills/test-aai-attribution.sh | `test_6623_config_values`: custom template, quoted and unquoted `none`, absent key, and the four invalid values (empty, 201 characters, `{modle}`, repeated key) each give the stated stdout, exit 0 and NOTE; 200 characters is accepted at the boundary. RED pre-change. | sed:s/ATTRIBUTION_DISABLE = 'none'/ATTRIBUTION_DISABLE = 'off'/ in .aai/scripts/lib/project-config.mjs stops none from disabling | green |
| TEST-6624 | Spec-AC-03 | integration | tests/skills/test-aai-attribution.sh | `test_6624_shared_config_seam`: a fixture root whose project-config holds routing_override@claude plus attribution dispatches with the override applied; an invalid attribution makes loadProjectConfig malformed and gives no attribution; a pricing error next to `attribution: none` still gives none. RED pre-change (attribution line is an unknown section). | sed:s/const am = raw\.match\(ATTRIBUTION_RE\);/const am = null;/ in .aai/scripts/lib/project-config.mjs makes the key an unknown section | green |
| TEST-6625 | Spec-AC-04 | integration | tests/skills/test-aai-attribution.sh | `test_6625_harness_footer_removed_and_inventory`: the three harness footer forms are removed under the default and under none; no .aai file other than lib/attribution.mjs contains `Generated with`; every .aai/scripts file with a commit -m, prCreate, prEdit or gh issue comment call imports lib/attribution.mjs or is on the D6 exclusion list. RED pre-change. | sed:s/!HARNESS_FOOTER_RE\.test\(l\)/true/ in .aai/scripts/lib/attribution.mjs keeps the harness footer | green |
| TEST-6626 | Spec-AC-05 | integration | tests/skills/test-aai-attribution.sh | `test_6626_commit_msg_trailer`: commit-msg on a message with the two Claude trailers and a human co-author; interpret-trailers --parse output; subject-only message; idempotence; a real `git commit -F` in a scratch repo with its own user.email and user.name shows the trailer in `%(trailers)`. RED pre-change. | sed:s/!HARNESS_TRAILER_RE\.test\(l\)/true/ in .aai/scripts/lib/attribution.mjs keeps the Claude trailers | green |
| TEST-6627 | Spec-AC-05 | integration | tests/skills/test-aai-release-notes.sh | `test_6627` runs the `TEST-6627` node test in tests/skills/lib/intake-doc-pr.test.mjs: the submission commit's interpret-trailers output is the Powered-by trailer for AAI_HARNESS=codex and AAI_MODEL=gpt-test, the no-notes reason is kept, and the recorded PR body ends with the line. RED pre-change. | sed:s/\.\.\.attr\.commitArgs/...[]/ in .aai/scripts/intake-doc-submit.mjs drops the trailer | green |
| TEST-6628 | Spec-AC-05 | integration | tests/skills/test-aai-release-notes.sh | `test_6628` runs the `TEST-6628` node test in tests/skills/lib/release-notes-docs.test.mjs: the aai-release cut commit carries the Powered-by trailer and the no-notes reason. RED pre-change. | sed:s/\.\.\.attr\.commitArgs/...[]/ in .aai/scripts/aai-release.mjs drops the trailer | green |
| TEST-6629 | Spec-AC-05 | static | tests/skills/test-aai-attribution.sh | `test_6629_canon_names_the_helper`: AGENTS.md has the attribution policy naming replaces, Co-Authored-By and Claude-Session; SKILL_PR step 4 names `attribution.mjs commit-msg`; SKILL_PR names `attribution.mjs footer` for the body; SKILL_SHIP step 6 names the attribution line. RED pre-change. | sed:s/attribution\.mjs commit-msg/attribution.mjs trailer/ in .aai/SKILL_PR.prompt.md drops the commit step | green |
| TEST-6630 | Spec-AC-06 | integration | tests/skills/test-aai-attribution.sh | `test_6630_config_drives_trailer`: custom template gives `Powered-by: ACME (m)` from trailer and commit-msg; none gives no trailer, deletes the Claude trailers, and an empty commitArgs through the library. RED pre-change. | sed:s/TRAILER_KEY \+ ': ' \+ text/TRAILER_KEY + ': AAI'/ in .aai/scripts/lib/attribution.mjs ignores the template in the trailer | green |
| TEST-6631 | Spec-AC-07 | static | tests/skills/test-aai-attribution.sh | `test_6631_corpus_obligations`: PROFILES.yaml lists both new files; the diet ledger has an `aai-attribution-footer` entry; ORCHESTRATION.prompt.md has at most 45 lines. The TEST-012 and TEST-3278 pins are proven by the existing prompt-diet and suite-reuse suites in Verification. RED pre-change. | sed:s/scripts\/lib\/attribution\.mjs/scripts\/lib\/attribution-x.mjs/ in .aai/system/PROFILES.yaml drops the lib classification | green |

Mutation patterns are JavaScript regular expressions, as `mutation-run.mjs --sed` reads them. Implementation runs each declared `--sed` through `mutation-run.mjs`, with the row's test function as selector, and stores the records under `docs/ai/tdd/spec-aai-attribution-footer/`. If a fragment must change, amend the spec before recording.

Test selection rationale:

- One representative per class: the omission matrix covers each combination of known and unknown parts once (TEST-6620). The config values cover each D1 class once, with the 200 and 201 character boundary on both sides (TEST-6623).
- Data loss and corruption get their own rows:
  - a harness footer left in place (TEST-6625);
  - a Claude trailer left in place, or a human co-author deleted (TEST-6626);
  - a trailer git does not parse, the subject-only case (TEST-6626);
  - an unrelated config error re-enabling a disabled attribution, or an attribution line dropping the routing override (TEST-6624).
- Lowest level that sees the effect: the CLI rows run the real CLI on files. The script rows run the real scripts in their existing fixtures, and one row makes a real git commit.

Residual risks:

- An agent can still ignore the canon and keep the harness trailers. TEST-6629 only proves the canon says it. A commit-msg hook would enforce it, but the git hook templates are L3 paths and stay out of scope.
- The harness can add its own footer after AAI writes the body, for example in a PR created outside AAI (intake out of scope).
- The model id comes from the agent (`--model`) or the environment (`AAI_MODEL`). No harness tells a script which model runs it, so a script run without `AAI_MODEL` renders the harness only.
- The harness footer forms are a list of known strings. A harness that changes its wording leaves the new form in place until the list learns it.

## Verification

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-aai-attribution.sh` exits 0, and so do the touched suites (`test-aai-release.sh`, `test-aai-release-notes.sh`, `test-aai-intake-doc-pr.sh`, `test-aai-project-config.sh`, `test-aai-prompt-diet.sh`, `test-aai-suite-reuse.sh`). Then the suites `node .aai/scripts/select-suites.mjs` selects for the changed paths, plus CORE. One full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- RED: each TEST row is run against the pre-change tree first, and the failing line is stored under `docs/ai/tdd/spec-aai-attribution-footer/`.
- Mutation: one `mutation-run.mjs` record per Test Plan row with verdict RED; `node .aai/scripts/mutation-gate.mjs --spec <this spec>` exits 0.
- `printf 'feat: x\n\nbody\n\nPowered-by: AAI (claude-opus-5-5, Claude Code)\n' | git interpret-trailers --parse` prints the trailer line (manual check of the default shape).
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.
- `grep -c '^## \[unreleased\] — feat: ' CHANGELOG.md` grows by exactly one for this scope.
- Registry items closed by this scope: none. `follow-ups.mjs list` was scanned for attribution, footer, trailer, co-author, commit message, PR body and project-config subjects. The open `fu-project-config-dangling-symlink` and `fu-doctor-doc-shadowed-exact-wording` items concern symlink handling and the pricing wording, not this key.
- PASS criteria: all TEST rows green and all Spec-AC in a terminal status.

## Amendments

- 2026-12-10, Implementation (signoff none, autopilot default, class measurement): Spec-AC-07 and TEST-6631 name the 45-line ORCHESTRATION ceiling the hygiene pack (TEST-011) and the model-effort suite (TEST-3642) already pin, instead of 40. The file is 45 lines on the base commit 2814cad3 and this ride does not edit it, so the 40-line figure was a planning error, not a requirement.

## Evidence contract

For each implementation, validation and code review artifact, record: ref_id `aai-attribution-footer`, the Spec-AC and TEST ids, the command, its exit code, the evidence path under docs/ai/, and the commit SHA or diff range.

### Evidence by strategy

Strategy tdd: a stored RED artifact per AC-gating test under docs/ai/tdd/spec-aai-attribution-footer/ plus the mutation records and the full verification above.

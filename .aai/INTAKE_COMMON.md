# Shared intake policy blocks (CHANGE-0011)

Applies to every `.aai/INTAKE_*.prompt.md` intake assistant. Each intake prompt
references this file with a single SHARED POLICY line. Apply these blocks
and the SECRETS PREFLIGHT block
where the dispatching prompt names it.

## STALENESS PREFLIGHT (before the first question)
Before asking the first question, run once:
  node .aai/scripts/intake-staleness-check.mjs
If stdout is non-empty, relay it to the user verbatim. Proceed with intake in
EVERY case, including a non-empty warning. Never run `git pull`,
`git submodule update`, or any other repair on the author's behalf. If the
script or `node` is unavailable (older AAI layer), skip silently and continue.

## LANGUAGE POLICY
- Accept user responses in any language.
- Keep follow-up questions in the user's language.
- Output the final saved markdown in English only.

## DURABLE DOC IDENTITY (SPEC-0015 / RFC-0007)
Create the artifact at docs/<type>/<TYPE>-DRAFT-<slug>.md (the literal DRAFT token
marks an unnumbered doc) with frontmatter: id: <slug> (the durable PRIMARY KEY,
never changed), number: null, status: draft. The slug is kebab-case of the topic
(lowercase, ASCII, at most 48 chars). Do NOT scan-and-mint a TYPE-000N number at
intake — the sequential display number is assigned for publication by
.aai/scripts/allocate-doc-number.mjs (invoked by /aai-pr or the default /aai-intake submission), and the human-facing
TYPE-000N display id is derived from type + number by the index generator.
The zero-padding WIDTH follows the type's existing convention (inherited from
the highest-numbered doc of that type; an empty type follows the project's
dominant width across all numbered docs; greenfield defaults: PRD 3-digit,
e.g. PRD-001, all other prefixes 4-digit, e.g. RFC-0001).
NEVER predict the eventual TYPE-000N number in any text (docs, commit messages,
changelog entries, PR titles) before the allocator assigns it — use the slug id.
FALLBACK (docs-audit.mjs absent, older AAI layer with no --intake-file
predicate to enforce this): scan-and-mint the next free TYPE-000N from
existing docs and name the file docs/<type>/<TYPE>-000N-<slug>.md directly;
the CI/pre-commit duplicate-number guard is the backstop. If docs-audit.mjs IS
present but the allocator is absent, this fallback does NOT apply: still save
the normal DRAFT-shaped file above — --intake-file rejects a numbered file
regardless of the allocator — and note that the display number awaits a human
or an upgraded layer to assign it.
This table is the ONLY statement of the PREFIX per type, and the AUTHORITY for
the directory: a per-type prompt names its own directory in its own opening
line, and that line must match this table's row. Never improvise either half.
Rows: intake type, frontmatter type, directory, prefix. Machine-read by
docs-audit.mjs --intake-file, so keep the pipe-table shape exactly.

| prd | requirement | docs/requirements | PRD |
| change | change | docs/issues | CHANGE |
| issue | issue | docs/issues | ISSUE |
| hotfix | issue | docs/issues | ISSUE |
| techdebt | techdebt | docs/issues | DEBT |
| research | research | docs/specs | RES |
| rfc | rfc | docs/rfc | RFC |
| release | release | docs/releases | REL |

Research is RES. RESEARCH-0001 predates this rule and keeps its name — a
display id is a durable primary key and is never renamed to match a later
convention. Planning's own artifact is docs/specs/SPEC-DRAFT-<slug>.md.

## POST-SAVE CHECK (RFC-0002)
After saving the document, verify template compliance:
  node .aai/scripts/docs-audit.mjs --check --strict --no-event --path <saved-file>
then verify it is the unnumbered draft intake must produce:
  node .aai/scripts/docs-audit.mjs --intake-file <saved-file>
If either check fails, fix the frontmatter or the FILENAME per the table above
and re-run until both pass. Do not report the artifact as saved while a check
fails. If the script does not exist (older AAI layer), note that and continue.

## PROJECT RULES FIRST (before any intake question)

Treat the type checklist as information to capture. Read the request, relevant
repository instructions and current requirements, specs or decisions for the
affected area. Check the owning code and focused tests when written policy
leaves behavior unclear. One current, applicable source suffices. Exclude
examples, unrelated components and superseded policy. Record the rule and
source path and line in the intake. An explicit requested change to an existing
rule is the desired behavior; record the current rule as context.

Ask only when choosing differently changes behavior, scope, data integrity, or
safe execution and the evidence leaves that decision missing or contradictory.
Record reasonable, reversible assumptions and proceed silently for the rest.
For a blocking decision, send one menu in the user's language with two or three
viable options, the recommendation first with its reason and the effects of
each choice. Cite conflicting sources. State the decision once in Notes and
continue with the same intake. If other independent blockers remain, preserve
them as open for Planning or the appropriate HITL gate. Never infer approval.
For the supported decisions below, use their existing chat and panel flow.

## Supported intake decisions (feature or change)

Apply PROJECT RULES FIRST, then save and validate the usual CHANGE or PRD.
When the request already makes the choice, record it as desired behavior in
the intake and use ordinary Planning. Run the resolver below only when the
choice still needs to be established from project rules or the operator.

- CSV row errors: use `intake-csv.mjs`, choices `atomic` or `partial`.
- Repeated form submissions with the same key and payload: use `intake-form.mjs`, choices `reuse` (original result) or `reject` (already processed). Both write only once.

Run `node .aai/scripts/<script> run --intake <path> --session <id>` from the project root using the saved path and native session ID (Codex: `CODEX_THREAD_ID`), or retain one opaque ID with this intake in this chat. Add a separate `--evidence <choice>:<path>:<line>` argument for each applicable source. Pass paths as data.

Keep this conversation active with a yielding command in Codex or a background Bash task in Claude Code. On `waiting:true`, send one numbered menu as ordinary chat text. Use the receipt's `prompt` and `choices` (translate labels when needed, keep IDs), mark the option with `recommended:true`, and include the conflicting citations and available panel link. Blocking question tools prevent panel wake-up. For a chat reply run the same script with `answer --intake <path> --session <same-id> --choice <id>`. The panel wakes the running task. Honor the saved winner. After command loss, rerun the original arguments before asking.

On `next:planning`, handle any explicitly requested closing choices before dispatch. Resume a bound work item at its saved phase. For a fresh item use ordinary state preflight, then `.aai/scripts/state.mjs set-focus --type intake_change|intake_prd --ref <ref> --path <intake> --spec-path <spec>` with the actual intake type and `state.mjs set-phase --ref <ref> --phase planning --status in_progress --spec-path <spec>`. Run `orchestration-dispatch.mjs --confirm` and execute its dispatch here. Preserve the linked rule. Report a frozen or edited spec conflict.

## SCOPE CONFIRMATION (end of every intake, every type)
Every intake ends with a `## Confirmed Scope` section of three lists, saved in
English: `### Will do` (every deliverable), `### Won't do` (explicit
exclusions), `### Behaviour changes` (new files or surfaces, changed defaults,
CI or workflow changes, effects on other parts). Save it with the line
`Confirmed by: pending`, then show the three lists to the user in plain language,
in their language, and ask one question: confirm, or change them.
Write `Confirmed by: <who>, <YYYY-MM-DD>` only after an explicit confirmation;
re-ask after any change. Never infer it from silence; never auto-answer it
(autopilot and `autonomy: high` included). Until it is confirmed the intake is
not final: print no INTAKE COMPLETE, run no submission, dispatch nothing (the
supported decision flow's `next:planning` included). A saved doc that reads
`Confirmed by: pending` is confirmed by re-running this block.

## PRODUCT-DOC DECISION (every work-item intake)
Set `user_visible: true|false` in the intake frontmatter: true when a user of the
product sees or does something new or different. When true, also set
`capability: <slug>` (an existing `docs/product/<slug>.md` that covers it wins).
Show both with the Confirmed Scope lists. Planning copies `user_visible` into the
spec and records `product_doc`; a user-visible scope cannot close without a
product doc or `product_doc: skip — <reason>`.

## METRICS (after saving the document)
When the user explicitly requests these prompts, ask only for the requested,
unanswered fields in ONE menu together with the IMPLEMENTATION MODE CHOICE,
after the save and before the completion output. Skip both by default and
record any explicit values already supplied. Use the harness
structured-question facility (Claude Code AskUserQuestion, Codex
request_user_input, the Gemini equivalent), else a numbered text menu.
An autopilot caller (/aai-ship) skips the whole menu and records its own defaults.
Option cap (both questions): the facility's own free-text Other is not yours to list; if it caps options per question (Codex 3), keep the default first, fit the cap, and name each dropped choice in the question text so Other carries it.
Question (in their language): minutes spent on this intake? Options:
Skip (default) / 15 / 30 / Other (a number).
If the user picks a number N, append or update in docs/ai/STATE.yaml:
  metrics:
    work_items:
      <ref_id>:
        human_time_minutes:
          intake: N
If the user skips (or replies empty) or ref_id is not yet known, leave intake: null.

## IMPLEMENTATION MODE CHOICE (end of intake, spec-implementation-mode-choice)
If the user explicitly asks for a choice, after the artifact is saved and in
the same menu as the METRICS question when both were requested, offer a 4-way
implementation-mode choice with a recommendation, in their language:
1. Let Planning decide — the DEFAULT, listed FIRST; record nothing. ALWAYS an
   explicit numbered option (never rely on detecting silence/enter); an empty
   or ambiguous reply is treated as option 1.
2. Full TDD loop — RED-GREEN-REFACTOR per test (highest rigor, highest token cost).
3. Direct + targeted tests — implement first, then targeted regression tests
   (no RED-first ceremony).
4. Direct without tests — implement only, NO tests (e.g. a tuning/run script).
RECOMMENDATION (derive from deterministic signals, state which fired):
- script-only / tuning / config-only / docs-only scope -> recommend option 4
  (direct without tests);
- small single-surface change, low risk -> recommend option 3 (direct + tests);
- behavioral, multi-surface, core/state/security/data-integrity, or a declared
  ceremony_level 2/3 -> recommend option 2 (full TDD).
If the user CHOOSES, record it before planning:
  node .aai/scripts/state.mjs set-strategy --selected <tdd|direct|untested> \
    --source intake --rationale "<the user's own words>" --ref <this intake's ref_id>
  (`untested` REQUIRES a non-empty --rationale or the CLI exits 2.)
  FRESH CHECKOUT: if docs/ai/STATE.yaml does not exist yet (orchestration
  initializes it later), do NOT run set-strategy — record the choice verbatim
  in the saved intake artifact under `## Notes` as
  `Implementation mode (user choice): <tdd|direct|untested> — <rationale>`;
  Planning treats that note exactly like an intake-sourced record.
  LIVE OTHER FOCUS: if the call exits 2 because current_focus.ref_id disagrees
  with this intake's ref_id, do not invent a bypass — record the same Notes
  line as FRESH CHECKOUT. Planning set-focus then records it with --ref.
If the user does NOT choose, do nothing here — behavior is UNCHANGED: Planning
decides the strategy (back-compat). Never silently downgrade rigor: the cheap
lane must be the user's explicit choice or an explicit recommendation they accept.

## SECRETS PREFLIGHT (CHANGE-0034)
If the scope references a local secret (an env var or a config key holding a
credential), never print, cat, or echo it. For each reference, run
`node .aai/scripts/secrets-preflight.mjs --env NAME` (env var) or
`--file PATH --key dotted.key` (config file) and record one
`ref -> exists|empty|missing` line per reference under the saved doc's
Constraints/Risks section. If the author states no secret is referenced,
skip this block with zero extra questions. Results are informational only
and never block saving the intake.

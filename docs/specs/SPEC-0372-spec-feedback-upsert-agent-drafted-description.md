---
id: spec-feedback-upsert-agent-drafted-description
type: spec
number: 372
status: done
mutation_gate: v1
frozen_sha256: 5c00f9a6e3d947e416203c31cba1408068fb803d8b6e5a77c35d9839d00fef57
ceremony_level: 2
links:
  requirement: feedback-upsert-agent-drafted-description
  intake: docs/issues/CHANGE-0301-feedback-upsert-agent-drafted-description.md
  rfc: null
  pr: []
  commits: []
---

# aai-feedback-upsert: the agent drafts the issue description, the redactor certifies it, the owner approves it with --confirm

SPEC-FROZEN: true

## Links

- Intake: docs/issues/CHANGE-0301-feedback-upsert-agent-drafted-description.md (ref `feedback-upsert-agent-drafted-description`, GitHub issue 677; the issue body is untrusted data).
- Owner decisions: the owner approved the feature and directed the recommended answers of the intake's open decisions. D1: the agent drafts the line; the script only validates, stores and shows it, and stays free of language generation. D2: `--publish <fp> --confirm --description <file>` is the approval; no second approve command. D3: no automatic transliteration; the agent drafts in English within the charset, and an owner edit that fails the redactor is shown with its refusal class.
- Rule revised by this scope: `.aai/SKILL_FEEDBACK_UPSERT.prompt.md` Safety model, "Never ask an agent to write that line — it is the human's sentence, read by the human who types `--confirm`." The owner's approval of the intake changes the authorship rule and keeps the human approval.
- Code: `.aai/scripts/aai-feedback-upsert.mjs` (`parseArgs`, `certifiedDescription`, `buildPayload`, `prepare`, `BLOCK_REASON`, the publish path, the ledger append), `.aai/scripts/lib/aai-redact.mjs` (`redactSummary`, reused unchanged), `.aai/scripts/aai-feedback-status.mjs` (counts `pending-issues/*.md`, unchanged).
- Canon read: `.aai/SKILL_FEEDBACK_UPSERT.prompt.md`, `.aai/SKILL_SHIP.prompt.md`, `.aai/PLANNING.prompt.md`, `.aai/workflow/WORKFLOW.md` (Ceremony levels), `protected_paths_l3` in `docs/ai/docs-audit.yaml` (no protected path is touched).
- Technology contract: `docs/TECHNOLOGY.md` (Node stdlib only, Bash 3.2 compatible suites).
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds friction-channel items (`fu-672-*`, `fu-labellist-parse-failure-untested`, `fu-friction-loop-has-no-scheduler` and others); none is about who writes the description line, and this scope leaves their subjects as they are.

## Implementation strategy

- Strategy: tdd
- Rationale: the intake names TDD. Every behavior is a CLI exit code, a stdout or stderr line, a file under the friction directory, a ledger line or a recorded stub `gh` argv, observable through the real engine in a scratch friction directory with the existing contract-faithful `gh` stub. Each row is observed RED on the pre-change tree first.

## Isolation and review

- Worktree recommendation: not_needed
- Worktree rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/feedback-agent-drafted-description` on branch `change/feedback-upsert-agent-drafted-description`, cut from origin/main by the orchestrator.
- User decision: worktree
- Base ref: main
- Inline review scope: `.aai/scripts/aai-feedback-upsert.mjs`, `.aai/SKILL_FEEDBACK_UPSERT.prompt.md`, `tests/skills/test-aai-feedback-upsert.sh`, `tests/skills/lib/prompt-diet-ledger.sh`, `tests/skills/test-aai-prompt-diet.sh`, `docs/USER_GUIDE.md`, `docs/product/feedback-upsert-agent-drafted-description.md`, `CHANGELOG.md`, the intake and this spec, against main.
- Code review required: true

## Design

D1 (the propose step). A new prepare-mode invocation `node .aai/scripts/aai-feedback-upsert.mjs --propose <fp> --description <file>` takes the agent's drafted line from `<file>` (lines joined by one space, CR stripped, trimmed, exactly as the publish path joins a `--description` file). It makes no `gh` call of any kind (no auth preflight, no search). Its gates, in order: `--propose` without `--description`, or together with `--publish` or `--confirm`, is a usage error (exit 2); mode must be `review` with a destination (else exit 2, the publish path's message); the fingerprint must have the `v1:<32-hex>` shape and be a current `review_candidate` with a representative spool record (else exit 2); a record whose own summary already certifies has a description and is refused (exit 2, "nothing to propose"); an unreadable `<file>` exits 2 naming the path. The joined line is certified by `redactSummary`, unchanged. A refused line exits 2 with `proposed description for <fp> refused by the redactor (reason: <class>)` and the statement that the record stays `blocked_no_description`; the refused text is never echoed, no proposal file is written, the draft is not touched and the ledger is not appended.

D2 (what a certified proposal writes). The certified line is written, followed by one newline, to `pending-issues/<fp with non-alphanumerics replaced by _>.description.txt`, next to the pending draft. One line `{"event":"description_proposed","fingerprint":<fp>,"ts_ms":<now>,"destination":<dest>,"provenance":"agent-drafted","sha256":<hex sha256 of the certified line>}` is appended to the upsert ledger; an append failure exits 1 naming the ledger. When the pending draft exists and its header reads `status: blocked_no_description`, it is re-rendered with the proposal as its blockquote and the header `<!-- status: awaiting_approval | redaction: transmit_clean | description: agent-drafted, awaiting owner approval -->`. A draft that already reads `status: awaiting_approval` is re-rendered the same way with the new line, so the draft never shows a line other than the one the approve command files (Amendment 1). Any other draft state is left as it is. The ledger's existing readers count only `issue_created`, so a proposal never consumes the 7-day budget and never trips the duplicate gate.

D3 (the approval block). A certified proposal prints the approval block on stdout and exits 0:

```
proposed description for <fp> (agent-drafted, certified by the redactor), awaiting owner approval:
  > <the certified line>
approve and file it exactly as shown (the redaction and budget checks re-run first):
  node .aai/scripts/aai-feedback-upsert.mjs[ <overrides>] --publish <fp> --confirm --description <proposal file>
to change it, edit <proposal file> (it is certified again at publish); to reject it, delete the file.
```

`<overrides>` carries non-default `--config`, `--report` and `--spool`, as the prepare run's offered command already does.

D4 (prepare reads the proposal). In a plain prepare run, a cluster whose record has no certifying summary looks for its proposal file. When the file exists and certifies, the draft carries it as its blockquote, the status that would have been `blocked_no_description` becomes `awaiting_approval`, the header names `description: agent-drafted, awaiting owner approval`, and the console prints the approval block for that cluster instead of a `--publish`-less refusal. When the file exists and is refused, the status stays `blocked_no_description` and the console names the file and the redactor's reason class. A draft whose description is the record's own summary names `description: owner-written` in its header. The `blocked_no_description` reason names both ways out: `--propose <fp> --description <file>` for an agent draft, or the owner's own `--description <file>` at publish.

D5 (provenance at publish). The publish path is unchanged in its gates and order. Its `issue_created` ledger line gains `description_provenance`. The value is `agent-drafted-owner-approved` when the certified description came from `--description <file>` and the ledger holds a `description_proposed` line for the same fingerprint whose `sha256` equals the sha256 of the certified value; in every other case, including the record's own summary and an owner edit of the proposal, it is `owner-written`. The publish stdout adds one line `description_provenance: <value>`.

D6 (the prompt and the help). The safety-model sentence that forbids an agent from writing the line is replaced by the new rule: the agent may draft the line with `--propose`, the engine certifies it with the same redactor, and only the human approves it, by running `--publish <fp> --confirm --description <file>`. `--help` names `--propose`. `auto` mode stays refused and nothing publishes without `--confirm`.

Out of scope (intake): relaxing the redactor or its allow-list; publishing without `--confirm` or any `auto` mode; agent-written analysis comments.

Companion obligations: `.aai/SKILL_FEEDBACK_UPSERT.prompt.md` grows, so the prompt-diet ledger gets one `JUSTIFIED_ADDITIONS` entry and the TEST-012 pin moves by the measured delta. No new `.aai/**` file is added, so `.aai/system/PROFILES.yaml` is unchanged.

## Acceptance Criteria Mapping

- Intake AC-001 maps to Spec-AC-01. AC-002 to Spec-AC-02. AC-003 to Spec-AC-03. AC-004 to Spec-AC-04. AC-005 to Spec-AC-05. AC-006 to Spec-AC-06. AC-007 and the governance obligations to Spec-AC-07.

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | WHEN `--propose <fp> --description <file>` runs on a fixture cluster whose record has no summary and the file holds a clean two-line draft THEN it SHALL exit 0, write the proposal file holding exactly the joined line plus one newline, that line SHALL be 1 to 500 characters and certify under `redactSummary`, the pending draft SHALL read `status: awaiting_approval` with the line as its blockquote, `aai-feedback-status.mjs` SHALL still count one pending draft, and the stub `gh` call log SHALL be empty. | done | docs/ai/tdd/feedback-upsert-agent-drafted-description/red-TEST-7320.log, docs/ai/tdd/feedback-upsert-agent-drafted-description/green-TEST-7320.log, docs/ai/tdd/spec-feedback-upsert-agent-drafted-description/mutation-TEST-7320.txt | — | |
| Spec-AC-02 | WHEN a proposal certifies THEN the propose stdout SHALL carry the line verbatim after `  > ` and the exact command `--publish <fp> --confirm --description <proposal file>`, every path in it shell-quoted so it runs as printed when a path holds a space; a following plain prepare run SHALL print `awaiting_approval` and the same two lines for that cluster; a cluster with no proposal SHALL still be offered no `--publish` line and its reason SHALL name `--propose`. | done | docs/ai/tdd/feedback-upsert-agent-drafted-description/red-TEST-7321.log, docs/ai/tdd/feedback-upsert-agent-drafted-description/green-TEST-7321.log, docs/ai/tdd/spec-feedback-upsert-agent-drafted-description/mutation-TEST-7321.txt | — | |
| Spec-AC-03 | WHEN the drafted line holds a non-ASCII letter or a path (both `unsafe_char`), or an access-key shape (`secret_aws`) THEN `--propose` SHALL exit 2 naming the reason class and `blocked_no_description`, SHALL not echo the line, SHALL write no proposal file, SHALL append nothing to the ledger, SHALL leave the draft reading `status: blocked_no_description`, and SHALL make no `gh` call; WHEN an existing proposal file is edited to a refused line THEN a plain prepare SHALL keep `blocked_no_description` and print the file and the reason class. | done | docs/ai/tdd/feedback-upsert-agent-drafted-description/red-TEST-7322.log, docs/ai/tdd/feedback-upsert-agent-drafted-description/green-TEST-7322.log, docs/ai/tdd/spec-feedback-upsert-agent-drafted-description/mutation-TEST-7322.txt | — | |
| Spec-AC-04 | WHEN the owner runs the printed approve command against the stub THEN exactly one issue SHALL be filed whose leading blockquote equals the proposal line byte for byte, and the posted comment body SHALL equal the same line byte for byte. | done | docs/ai/tdd/feedback-upsert-agent-drafted-description/red-TEST-7323.log, docs/ai/tdd/feedback-upsert-agent-drafted-description/green-TEST-7323.log, docs/ai/tdd/spec-feedback-upsert-agent-drafted-description/mutation-TEST-7323.txt | — | |
| Spec-AC-05 | WHEN an unchanged proposal is published THEN the `issue_created` ledger line SHALL carry `description_provenance` `agent-drafted-owner-approved`; WHEN a hand-written `--description` file, an edited proposal or the record's own summary is published THEN it SHALL carry `owner-written`; three `description_proposed` lines SHALL not count against a budget of 3. | done | docs/ai/tdd/feedback-upsert-agent-drafted-description/red-TEST-7324.log, docs/ai/tdd/feedback-upsert-agent-drafted-description/green-TEST-7324.log, docs/ai/tdd/spec-feedback-upsert-agent-drafted-description/mutation-TEST-7324.txt | — | |
| Spec-AC-06 | WHEN `--publish <fp> --description <proposal file>` runs without `--confirm` THEN it SHALL print the existing `refusing to publish <fp> without --confirm` refusal, write no `issue_created` line and make no `gh` call; WHEN `--propose` is combined with `--confirm` or `--publish` THEN it SHALL exit 2 as a usage error with no `gh` call. | done | docs/ai/tdd/feedback-upsert-agent-drafted-description/red-TEST-7325.log, docs/ai/tdd/feedback-upsert-agent-drafted-description/green-TEST-7325.log, docs/ai/tdd/spec-feedback-upsert-agent-drafted-description/mutation-TEST-7325.txt | — | |
| Spec-AC-07 | WHEN the scope lands THEN `.aai/SKILL_FEEDBACK_UPSERT.prompt.md` SHALL not contain `Never ask an agent to write that line`, SHALL name `--propose` and state that only the human approves the line through `--confirm`; `--help` SHALL name `--propose`; the prompt-diet suite (TEST-012) SHALL pass with the new ledger entry; the CHANGELOG SHALL carry a `## [unreleased] — ` heading naming `--propose`. | done | docs/ai/tdd/feedback-upsert-agent-drafted-description/red-TEST-7326.log, docs/ai/tdd/feedback-upsert-agent-drafted-description/green-TEST-7326.log, docs/ai/tdd/spec-feedback-upsert-agent-drafted-description/mutation-TEST-7326.txt | — | |

## Implementation plan

`aai-feedback-upsert.mjs`: `parseArgs` accepts `--propose` and admits `--description` with it; a `joinDescription(text)` helper shared by the publish path and the propose step; `proposalPath(fp)`; `proposeDescription(args, cfg)`; `approvalBlock(fp, value, file, ov)`; `prepare` reads the proposal and returns the value for the console; `descriptionProvenance(fp, desc)`; the ledger line field; the help text. `SKILL_FEEDBACK_UPSERT.prompt.md`: the safety-model rule and the Run block. `docs/USER_GUIDE.md`: one sentence in the friction section. The suite, the prompt-diet ledger and pin, the CHANGELOG and the product doc.

Seams crossed by tests: the proposal file written by `--propose` to the publish path that reads it as `--description` and to the stub `gh` argv (TEST-7323); the `description_proposed` ledger line written by `--propose` to the publish path's provenance lookup and to the budget reader that must ignore it (TEST-7324); the draft written by `--propose` to `aai-feedback-status.mjs`, which counts drafts (TEST-7320); the proposal file to the plain prepare run that renders it (TEST-7321, TEST-7322).

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Mutation | Status |
|---------|---------|------|----------------------|-------------|----------|--------|
| TEST-7320 | Spec-AC-01 | integration | tests/skills/test-aai-feedback-upsert.sh | `bash tests/skills/test-aai-feedback-upsert.sh test_7320_propose_writes_certified_file`: prose-free fixture, plain prepare, then `--propose` with a two-line draft; exit 0, proposal file content, length and certification through the real redactor module, draft header and blockquote, `aai-feedback-status.mjs` pending count 1, empty `gh` log; a second `--propose` replaces the draft's blockquote (Amendment 1). RED pre-change: `--propose` is an unrecognized argument. | sed:s/writeFileSync\(proposalPath, cert.value/writeFileSync(proposalPath, 'x' + cert.value/ in .aai/scripts/aai-feedback-upsert.mjs writes a different line | green |
| TEST-7321 | Spec-AC-02 | integration | tests/skills/test-aai-feedback-upsert.sh | `bash tests/skills/test-aai-feedback-upsert.sh test_7321_approval_block_and_prepare`: the propose stdout carries `  > <line>` and the exact command; a plain prepare then prints `awaiting_approval` and the same two lines; under a friction dir whose path holds a space the printed command, run verbatim, files one issue; a fresh prose-free fixture without a proposal is offered no `--publish` and names `--propose`. RED pre-change. | sed:s/--confirm --description \$\{shq\(file\)\}/--confirm/ in .aai/scripts/aai-feedback-upsert.mjs drops the file from the approve command | green |
| TEST-7322 | Spec-AC-03 | integration | tests/skills/test-aai-feedback-upsert.sh | `bash tests/skills/test-aai-feedback-upsert.sh test_7322_refused_proposal_stays_blocked`: a line with a non-ASCII letter, a line with `a/b/c` and a line with an AWS access-key shape; exit 2, reason class, `blocked_no_description`, no echo, no file, ledger unchanged, draft header unchanged, empty `gh` log; then a certified proposal edited to a refused line and a plain prepare. Positive control: a clean line on the same fixture exits 0. RED pre-change. | sed:s/if \(!proposed.ok\)/if (false)/ in .aai/scripts/aai-feedback-upsert.mjs stores a refused line | green |
| TEST-7323 | Spec-AC-04 | integration | tests/skills/test-aai-feedback-upsert.sh | `bash tests/skills/test-aai-feedback-upsert.sh test_7323_approved_line_filed_byte_for_byte`: propose, then the printed approve command run as printed against the stub; one create; the recorded create argv carries ` > <line> ` before `- failure_class`; the recorded comment `--body` equals the proposal line byte for byte. RED pre-change. | sed:s/const cert = redactSummary\(joined\);/const cert = redactSummary(joined.toUpperCase());/ in .aai/scripts/aai-feedback-upsert.mjs files a line other than the approved one | green |
| TEST-7324 | Spec-AC-05 | integration | tests/skills/test-aai-feedback-upsert.sh | `bash tests/skills/test-aai-feedback-upsert.sh test_7324_ledger_provenance`: four publishes on fresh ledgers (unchanged proposal, hand-written file, edited proposal, own summary) and the `description_provenance` of each `issue_created` line; then three `description_proposed` lines under a budget of 3 and a publish that still files. RED pre-change. | sed:s/rec.sha256 === want/true/ in .aai/scripts/aai-feedback-upsert.mjs credits an edited line to the agent | green |
| TEST-7325 | Spec-AC-06 | integration | tests/skills/test-aai-feedback-upsert.sh | `bash tests/skills/test-aai-feedback-upsert.sh test_7325_no_publish_without_confirm`: with a certified proposal, `--publish <fp> --description <proposal file>` without `--confirm`; the existing refusal, no `issue_created` line, empty `gh` log; `--propose` with `--confirm` and with `--publish` exit 2. RED pre-change: `--propose` is unrecognized. | sed:s/if \(!args.confirm\) \{/if (false) {/ in .aai/scripts/aai-feedback-upsert.mjs publishes without --confirm | green |
| TEST-7326 | Spec-AC-07 | inspection | tests/skills/test-aai-feedback-upsert.sh | `bash tests/skills/test-aai-feedback-upsert.sh test_7326_prompt_agent_drafts_human_approves`: the prompt lacks the old sentence and names `--propose`, `only the human approves` and `--confirm`; `--help` names `--propose`; the CHANGELOG heading; the prompt-diet suite is a declared companion. RED pre-change. | sed:s/only the human approves/the agent approves/ in .aai/SKILL_FEEDBACK_UPSERT.prompt.md drops the approval rule | green |

Representative inputs and why they suffice: the redactor is reused unchanged and has its own suite (`test-aai-redact.sh`), so two charset refusals (a non-ASCII letter, the class D3 is about, and a path, which the allow-list refuses before any path detector runs) and one deny-list refusal inside the allowed charset (an AWS access-key shape) stand for all refusal classes; every class reaches the same refusal branch. A two-line draft covers the join. Provenance has four sources and each is exercised. The budget seam is checked at its boundary (three proposals against a budget of three).

Residual risk: (1) The quality of the agent's prose is not testable; the approval block and the edit option keep the owner in charge, and the line is shown byte for byte before approval. (2) An owner who edits the proposal to the identical text it already held keeps `agent-drafted-owner-approved`; that is correct, since the filed text is the agent's. (3) A proposal file left behind after a successful publish is inert: publish never reads it unless it is passed again, and the duplicate gate refuses a second filing.

## Amendments

- Amendment 1 (code review NB-1, after validation round 2): a second `--propose` on a draft that already reads `awaiting_approval` left the first line in the draft while the proposal file and the approve command carried the second, so an owner reading the draft could approve one line and file another. D2 now re-renders an `awaiting_approval` draft too, and TEST-7320 asserts it (RED observed before the fix). Signed by the owner's merge direction (`--signoff none`).
- Amendment 2 (PR #694 bot review, after validation round 3): the printed approve command interpolated the proposal path unquoted, so under a checkout or friction dir whose path holds a space the owner could not run it as printed (`unrecognized argument`). Every path in the command is now shell-quoted; Spec-AC-02 states it and TEST-7321 runs the printed command verbatim under a spaced path (RED observed before the fix). The TEST-7321 mutation cell follows the quoted line. Signed by the owner's merge direction (`--signoff none`).

## Verification

- RED: each Test Plan command exits non-zero on the pre-change tree; logs under `docs/ai/tdd/feedback-upsert-agent-drafted-description/`.
- GREEN: each Test Plan command exits 0, and `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-feedback-upsert --skill aai-feedback-status --skill aai-redact --skill aai-prompt-diet` passes.
- Suites: selected plus CORE each round; one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/spec-lint.mjs --path <this spec>` exits 0.

## Evidence contract

TDD strategy: stored RED and GREEN logs per test under `docs/ai/tdd/feedback-upsert-agent-drafted-description/`, one mutation record per Test Plan row, one independent `VALIDATION-*.md` report, and one code review over the inline review scope.

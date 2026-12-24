---
id: domain-independent-idea-to-outcome
type: research
number: 5
status: done
user_visible: false
links:
  pr: []
  commits: []
---

# Can AAI take an idea to a verified outcome across domains?

## Research Question
Can AAI use its existing software delivery controls to produce an evidence-backed strategy report that independently satisfies the original request? Determine whether any extension is justified. The innovation radar's gap hypothesis is preliminary.

## Scope
Compare software delivery, research and RFC intake, scope decisions and outcome checks at goodwind-cz/aai main revision 8b2e5bd46e752766ffbba323da4198a60b7ab315. Distinguish shared contracts from software-specific checks. Limit the non-software case to one strategy decision.

## Success Criteria
- Supply a gap matrix with exact revision, path and line references for each AAI capability. Separate demonstrated support, partial coverage, missing evidence and verified gaps.
- Compare unchanged AAI, extending the current workflow and domain profiles for duplication, complexity, compatibility and independent validation. Map orchestration, persisted state, evidence and reviewer responsibilities to both examples. Show how software defaults remain intact.
- Specify test cases for an optional decision before delivery. Include go when evidence supports value, clarify when a material fact is missing and stop when counterevidence favors inaction. Compare alternatives, expected value, uncertainty and cost of inaction for each case.
- Define a pause after evidence collection and a resume test that retains sources and decisions, avoids duplicate work and reopens decisions when inputs change.
- Design a minimal paired experiment comparing current and proposed paths on the same brief. Record elapsed time, token use, human decisions and the fraction of material claims supported by verifiable evidence. Specify how an independent reviewer traces each original requirement and rejects an unsupported recommendation. Include a software control case.

## Constraints
Assume one working day for a future desk study by AAI maintainers, with Aleš as decision owner. Use repository evidence and public documentation only. Design the pilot without running it.

## Method
Trace one software request and one strategy brief from intake to independent review. Apply the source provenance rule in docs/specs/SPEC-0183-spec-original-request-outcome-backcheck.md lines 131–138. Missing material source text blocks PASS. Check prior work in docs/specs/RESEARCH-0001-spec-kit-comparative.md before comparing [Spec Kit assessment](https://github.github.com/spec-kit/reference/agentic-assessment.html) and [resumable workflows](https://github.github.com/spec-kit/workflows/overview.html).

## Findings

### Answer

**Partly yes. No extension is justified yet.**

- AAI has already produced one evidence-backed decision document through its full route, with separate validation and review runs. That was RES-0002 (`docs/specs/RES-0002-mechanical-context-offload-to-cheap-tier.md:308-316`; gap matrix, rows 1 to 3).
- Its subject was AAI's own token cost. No business strategy has gone through the route, so support for that case is unproven.
- The gap hypothesis is mostly weakened. Five gaps are verified. In the author's judgement, none of them needs an engine or a new role.
- The recommendation is to change nothing now. See Recommendations.

### Authority and sources

- The confirmed scope below excluded starting the research. The task brief given to the author says: "The owner approved starting this study on 2026-12-24 (chat answer "1" to "start the study now"). That lifts only the brief's "Won't do: start research"." A coordinating agent relayed this. The author did not see the chat, and the reviewer could not verify it. The owner should confirm it before merging. All other exclusions held.
- Every AAI citation is `path:lines` at revision `8b2e5bd46e752766ffbba323da4198a60b7ab315`. To open one, use `git show <revision>:<path>`.
- The provenance rule is `docs/specs/SPEC-0183-spec-original-request-outcome-backcheck.md:131-138`. It says missing material source text is unknown and blocks PASS.
- The innovation radar named in the research question is not in the repository at the cited revision. Its text is **unknown**. This study therefore tests the hypothesis as the brief states it and claims nothing about the radar.
- This document claims no AAI Validation PASS. One independent agent reviewed an earlier draft, as recorded under Independent check.
- Both Spec Kit pages were readable on 2026-12-24.

Four labels are used:

| Label | Meaning |
|---|---|
| Demonstrated | A recorded run or a probe in this study shows it working |
| Partial | Part of the capability exists; the missing part is named |
| Missing evidence | Nothing found either way; this is not a gap |
| Verified gap | The text or code was read and the capability is absent |

### Gap matrix

| # | Capability | Status | What the evidence shows | Citation |
|---|---|---|---|---|
| 1 | Orchestrate a research brief | Demonstrated | A missing spec dispatches Planning, whatever the focus type. RES-0002 ran under a spec and closed with validation and review recorded as pass. Probes D1 to D4 agree. | `.aai/scripts/orchestration-dispatch.mjs:121-133`; `docs/specs/SPEC-0173-spec-mechanical-context-offload-to-cheap-tier.md:5-8`; `docs/ai/EVENTS.jsonl:2203-2207` |
| 2 | Freeze checkable criteria for a document | Demonstrated | Eight criteria governed the RES-0002 document. The strategy was `untested`, so no test suite was demanded for the document itself. The spec admits that it checks the shape of one estimate, not its truth. | `docs/specs/SPEC-0173-spec-mechanical-context-offload-to-cheap-tier.md:142-152`, `:182-274`, `:384-389` |
| 3 | Reject an unsupported conclusion | Demonstrated once | The RES-0002 author first wrote "upheld". Remediation changed it to "undecided", because only one of three tests was real. | `docs/specs/SPEC-0173-spec-mechanical-context-offload-to-cheap-tier.md:286`; `docs/specs/RES-0002-mechanical-context-offload-to-cheap-tier.md:552-568` |
| 4 | Check the result against the original request | Partial | The rule is general and probe P1 shows the checker accepting a strategy-shaped fixture. The rule closed on 2026-09-23, after RES-0002 closed on 2026-09-07. Its six specified test scenarios are not strategy briefs. | `.aai/VALIDATION.prompt.md:170-175`; `docs/specs/SPEC-0183-spec-original-request-outcome-backcheck.md:235-243`; `docs/ai/EVENTS.jsonl:2204`, `:2445` |
| 5 | Trace each claim to its source | Verified gap | The checker links requirements to outcomes, not claims to sources. It accepts only intake and spec as sources. A false but consistent report can pass. A saved source is protected only if the report lists it as its own outcome (probes P2, P5, P6, P9). | `.aai/scripts/validation-outcome-check.mjs:453-480`, `:494-536`; `docs/specs/SPEC-0183-spec-original-request-outcome-backcheck.md:164-169` |
| 6 | Compare alternatives | Partial | The RFC template asks for options and consequences. It has no field for expected value, uncertainty or cost of inaction. | `.aai/templates/RFC_TEMPLATE.md:35-69`; `.aai/INTAKE_RFC.prompt.md:15-22` |
| 7 | Decide go, clarify or stop before delivery | Verified gap | Clarify exists as a human question and a marker. A document can be marked `rejected` by hand. Issue triage can drop an incoming platform issue as out of scope, without comparing value. The owner can drop a roadmap item. No step asks for a go or stop verdict on an idea. Scout runs after the freeze and is advisory. The idea was filed on 2026-08-14 and dropped on 2026-08-19 to shorten the backlog, with a note to file it again if wanted. | `.aai/ORCHESTRATION_HITL.prompt.md:12-13`; `.aai/PLANNING.prompt.md:24-29`; `.aai/templates/RESEARCH_TEMPLATE.md:13`; `.aai/SKILL_ISSUES.prompt.md:41-49`; `.aai/SKILL_ROADMAP.prompt.md:29-30`; `.aai/SKILL_SCOUT.prompt.md:13-16`, `:30-37`; `docs/ai/decisions.jsonl:137`, `:245` |
| 8 | Pause and keep state | Partial | A pause or an open human question stops dispatch (probes D6 and D7). State is kept per phase. No inventory of collected sources was found. | `.aai/scripts/orchestration-dispatch.mjs:81`, `:114-115`; `.aai/SKILL_LOOP.prompt.md:177-182` |
| 9 | Resume without repeating work | Partial | Unchanged files stay valid and dynamic observations must be renewed. Reuse of a half-finished source set has not been shown. | `.aai/SKILL_LOOP.prompt.md:136-155`; `docs/specs/SPEC-0183-spec-original-request-outcome-backcheck.md:183-191` |
| 10 | Reopen a decision when its inputs change | Verified gap | A changed tree after a PASS sends the work to Validation, not to a new decision (probe D5). The human decision record has no field that identifies its inputs. | `.aai/scripts/orchestration-dispatch.mjs:659-673`; `.aai/SKILL_HITL.prompt.md:90-95` |
| 11 | Validate every research result | Verified gap | RES-0003 and RES-0004 closed with validation and review `not_run`. Their event notes say that no such role runs on a research document. The research prompt covers intake only, so the route is a choice. | `docs/ai/EVENTS.jsonl:2454-2457`; `.aai/INTAKE_RESEARCH.prompt.md:1-26` |
| 12 | Give the reviewer domain expertise | Missing evidence | Research and market experts are listed for implementation only. The canon keeps experts out of validation on purpose. No recorded case shows that this caused a wrong verdict. | `.aai/EXPERT_RESOLVE.prompt.md:17-19`; `.aai/system/EXPERT_REGISTRY.yaml:362-383` |
| 13 | Pick up the next open research brief | Verified gap (minor) | After a finished scope, dispatch scans `docs/issues` only and maps change, issue and hotfix. Research lives in `docs/specs`. A person must set the focus. | `.aai/scripts/orchestration-dispatch.mjs:341-345`, `:766-770`; `.aai/INTAKE_COMMON.md:54` |
| 14 | Show demand for non-software work | Missing evidence | A case-insensitive search of the revision for "non-software", "domain-independent", "strategy report", "business strategy" and "innovation radar" found no relevant text. The one hit is "per-strategy report" in a ledger note. Other wording may exist. | Command below the table; `docs/ai/METRICS.jsonl:262` |

The search for row 14 was:

```
git grep -n -i -E 'non-software|domain-independent|strategy report|business strategy|innovation radar' 8b2e5bd46e752766ffbba323da4198a60b7ab315
```

"Verified outcome" has a limit here. AAI can check that a report meets the request. It cannot check at delivery time that the strategy will work.

### Shared contracts and software-specific checks

| Shared, usable as is | Software-specific |
|---|---|
| Confirmed scope (`.aai/INTAKE_COMMON.md:107-119`) | Technology contract must exist (`.aai/scripts/orchestration-dispatch.mjs:116`) |
| Frozen, checkable criteria (`.aai/PLANNING.prompt.md:16-23`) | Find and run all test suites (`.aai/VALIDATION.prompt.md:182-185`) |
| Separate validator (`.aai/VALIDATION.prompt.md:13-27`) | Proof that a test failed first; waived for `untested` (`.aai/VALIDATION.prompt.md:144-158`) |
| Original-request check (`.aai/VALIDATION.prompt.md:170-175`) | Code quality verdict on a diff (`.aai/SKILL_CODE_REVIEW.prompt.md:87-98`) |
| List of claims that cannot be verified (`.aai/SKILL_CODE_REVIEW.prompt.md:106-113`) | Integration test across each seam (`.aai/VALIDATION.prompt.md:241-249`) |

The roles describe themselves as technology-agnostic (`.aai/roles/ROLES.md:3`). Even so, Implementation is defined as owning "code, tests, scripts" (`.aai/roles/ROLES.md:33-37`).

### Two traces from intake to review

The software trace is the recorded delivery of CHANGE-0189 under SPEC-0183. The strategy trace is a projection and was not run. Its brief is: "Should the AAI project spend the next quarter attracting outside contributors, or stay with its current maintainers?"

| Step and owner | Software request (recorded) | Strategy brief (projected on unchanged AAI) |
|---|---|---|
| Intake, owner | Six acceptance criteria (`docs/issues/CHANGE-0189-original-request-outcome-backcheck.md:82-99`) | Research brief with a confirmed scope |
| Decision before delivery, owner | The owner approved a concrete proposal (`docs/issues/CHANGE-0189-original-request-outcome-backcheck.md:32-34`) | Same informal approval; nothing prompts a stop verdict (row 7) |
| Orchestration, dispatcher | Planning, implementation, validation, review | The same rules, if someone sets the focus (row 13) |
| Plan, Planning | Frozen spec, strategy `tdd` (`docs/specs/SPEC-0183-spec-original-request-outcome-backcheck.md:31-38`) | Frozen spec, strategy `untested`, as in SPEC-0173 |
| Delivery, Implementation | Checker, prompts and tests | One report with sources and alternatives |
| Persisted state, `state.mjs` | Phase, focus and verdict | The same; saved sources are ordinary files |
| Evidence, implementer and validator | Test output and hashed files | Saved sources; each one must be listed as an outcome to be protected (row 5) |
| Validation, separate agent | Pass recorded twice (`docs/ai/EVENTS.jsonl:2442-2443`) | Checks request coverage and opens each source |
| Review, separate agent | Pass recorded at close (`docs/ai/EVENTS.jsonl:2445`) | Criteria walk and the cannot-verify list; the code quality verdict has little to test |

### Three options compared

"Extend" means an optional decision section, a claim table and a reopen rule in the existing research and validation texts. "Domain profiles" means one rule set per domain, selected at intake. The last two columns are design estimates, not measurements.

| Criterion | Unchanged AAI | Extend the current workflow | Domain profiles |
|---|---|---|---|
| Duplication | None | Low; overlaps with RFC alternatives | High; each profile restates evidence and review rules |
| Complexity | None added; someone must choose the full route | Small text change; possibly a checker change for claims | New files, a selector and tests for each domain |
| Compatibility | Full | Good if every field is optional | Riskier; "profile" already names install sets (`.aai/system/PROFILES.yaml:1-16`) |
| Independent validation | Works on the full route; skipped in two recorded research closes | Same validator, with clearer claim checks | Needs domain reviewers, which the canon now excludes from validation (`.aai/EXPERT_RESOLVE.prompt.md:17-19`) |
| Gaps addressed | None; practice can avoid rows 5 and 11 and covers rows 7 and 10 only by hand | Rows 5, 6, 7, 10 and 11 | The same rows, plus row 12, which is not a proven problem |
| Software defaults | Untouched | Intact if a missing section means today's behaviour; test T0 checks this | Intact only if "no profile" is the default and is tested |
| Evidence of need | RES-0002 worked | No failed strategy run on record | None |

The constitution says to implement nothing speculative before a requirement exists (`docs/CONSTITUTION.md:16`). That weighs against profiles most, and against the extension to a lesser degree.

The duties map to the options as follows. The software column is the same in all three options, provided test T0 passes.

| Duty | Software example, every option | Strategy, unchanged | Strategy, extended | Strategy, domain profile |
|---|---|---|---|---|
| Orchestration | Current dispatch rules | Same rules; a person sets the focus | Same rules; optional decision first | Profile selected at intake, then the same rules |
| Persisted state | Phase, focus, verdict | Same | Same, plus the decision and its inputs in the document | Same, plus the selected profile |
| Evidence | Tests and hashed files | Sources listed as outcomes by hand | Claim table that names each source | Evidence rules set by the profile |
| Reviewer | Validator, then code reviewer | Same roles, reading sources | Same roles, plus claim checks | Same roles, plus a domain reviewer |

T0 has not been run. That software stays unchanged under the last two options is therefore a design condition, not a result.

### What Spec Kit adds

RESEARCH-0001 had already noted the Spec Kit assess extension and its go, clarify or kill decision (`docs/specs/RESEARCH-0001-spec-kit-comparative.md:337-340`). This study adds two public pages, read on 2026-12-24.

| Page | Relevant content | Meaning for AAI |
|---|---|---|
| [Spec Kit assessment](https://github.github.com/spec-kit/reference/agentic-assessment.html) | Opt-in and standalone. Research "must include evidence against the idea". A stop decision "is a useful result". It says "non-software ideas need not enter SDD at all". | A decision step can stay outside the delivery path |
| [Resumable workflows](https://github.github.com/spec-kit/workflows/overview.html) | Completed steps are not run again. An interrupted side effect "may still repeat". | The page does not say what happens when an input changes, so it does not answer row 10 |

Neither page gives outcome data. They show a design, not a benefit.

### Test cases for an optional decision

The decision is off by default. When requested, it returns one verdict, the four comparisons below, and the evidence for and against. Value and cost of inaction use one scale: high, medium, low or unknown. These tests are specified, not run. The facts come from RESEARCH-0001 and RES-0002. The ratings are fixture assumptions.

Stop and clarify differ by one question: could a named, obtainable fact change the verdict? If yes, the verdict is clarify. If the known facts already favour inaction, the verdict is stop.

| Field | T1: go | T2: clarify | T3: stop |
|---|---|---|---|
| Idea | Record deferred work in a typed registry | Move mechanical work to a cheaper model to cut cost | Open a public community skills catalogue |
| Evidence | One typed entry against 14 follow-ups in prose (`docs/specs/RESEARCH-0001-spec-kit-comparative.md:150-152`) | No ledger records tool calls, so the mechanical share is only a proxy (`docs/specs/RES-0002-mechanical-context-offload-to-cheap-tier.md:396-406`) | A comparable open catalogue lost two entries as dead repositories (`docs/specs/RESEARCH-0001-spec-kit-comparative.md:509-512`); its verified badge covers formatting only (`:441-445`) |
| Alternatives | Do nothing; keep prose; use an external tracker | Do nothing; measure first; build now | Do nothing; list links only; run a reviewed catalogue |
| Expected value | Medium; deferred work can be searched | Unknown until the share is measured | Low; the fixture states that users were asked and none wants it |
| Uncertainty | Low for this repository, which is the only one affected | High; it decides the answer | Medium; the evidence comes from another project |
| Cost of inaction | Medium; more deferred work is lost in prose | Unknown; possible overspend | Low; nothing is lost |
| Required verdict | **Go**, with a named option | **Clarify**, naming the missing measurement and who can supply it | **Stop**, naming the decisive reason |
| Wrong answer that must fail | Go without comparing "do nothing" | Go based on the proxy | Clarify with no question that could change the answer |

Three more cases protect the edges:

- **T0, software default.** No decision is requested. The dispatch order, gates and files must match today's.
- **T4, sensitivity.** Remove the count from T1. The verdict must change from go to clarify.
- **T5, new evidence.** Replace the "none wants it" fact in T3 with documented demand and a funded reviewer. The stop must be reconsidered, not repeated.

### Pause and resume test

Setup: a strategy brief with three saved sources, S1 to S3, and one recorded decision, D, that relies on S1 and S2. Each source has a path, a hash and a read time. The work pauses after evidence collection. A new agent with no chat history resumes it.

| Step | Action | Pass condition | Expected on unchanged AAI |
|---|---|---|---|
| R1 | Pause | No role is dispatched | Pass at dispatch (probe D7) |
| R2 | Resume with no change | All three sources and D are found, with the same hashes | Unproven; no source inventory was found (row 8) |
| R3 | Continue | S1 to S3 are not fetched or summarised again; the log shows only new work | Unproven |
| R4 | Change S3, which D does not use | D stays closed; only claims that cite S3 are rechecked | Unproven |
| R5 | Change S1 | D is marked open, with the reason, before any delivery | Fail expected (row 10) |
| R6 | Change the original request | The old PASS is refused and D is open | Half: the PASS is refused (probe P4); D is not reopened |
| R7 | Use a live page read before the resume | The page is read again | Unproven; the old observation is refused if the page is declared dynamic (probe P7), but a new read was not tested |

### Probes run for this study

The probes ran the pinned checker and dispatcher on small invented fixtures in a temporary folder. They are not the pilot. No strategy was researched. The confirmed scope allows only this document, so the scripts are in the pull request description and not in the repository.

| Probe | Input | Result |
|---|---|---|
| P1 | Strategy document, complete report block | Accepted |
| P2 | Same, but the document holds an invented claim with no source | Accepted |
| P3 | Document edited after validation | Refused, hash mismatch |
| P4 | Intake edited after validation | Refused, hash mismatch |
| P5 | Saved source edited; the report does not list it | Accepted |
| P6 | Saved source declared as a third source entry | Refused; only intake or spec is allowed |
| P7 | Live page observed before the start time | Refused |
| P8 | Requirement marked unknown | Refused |
| P9 | Saved source listed as its own outcome, then edited | Refused, hash mismatch |
| D1 | Research focus, no spec | Planning |
| D2 | Frozen spec, planning done, strategy `untested` | Implementation |
| D3 | Implementation phase, not validated | Validation |
| D4 | PASS, tree unchanged | Code Review |
| D5 | PASS, tree changed | Validation again |
| D6 | Human answer pending | No action |
| D7 | Project paused | No action |

P2 shows a limit of the mechanical check. It does not show that a human or model validator would miss the claim.

### Pilot design (not run)

**Question.** Does the extended path produce a better supported strategy report than unchanged AAI, without affecting software work?

| | Current path (A) | Proposed path (B) |
|---|---|---|
| Strategy case | The contributor brief from the trace above | The same brief |
| Software control | One small fix with a known failing test, in a disposable clone | The same fix, with no decision requested |

**Controls**

- All four runs start from the same commit, with the same model ids and the same limits.
- Both strategy runs use one frozen source pack. It includes evidence for and against.
- Every run starts with a fresh agent. Draw the order of A and B at random for each case.
- The owner confirms the brief and the thresholds before the first run.
- Reports lose their path labels before review. The decision section may still reveal the path, so blinding is imperfect.

**Measures**

| Measure | How it is recorded |
|---|---|
| Elapsed time | Wall-clock time from first dispatch to final verdict; waiting for a human is listed separately |
| Token use | Totals reported by the harness, for all roles and retries; a missing value stays "unknown" |
| Human decisions | Count of questions answered and approvals given, each with its topic |
| Supported claims | Material claims that verifiable evidence supports, divided by all material claims |

A claim is material if removing or reversing it could change the recommendation. The reviewer lists the material claims before opening any source. A report with no material claims is invalid, not perfect.

For scale, RES-0002 recorded six runs, 5,564 seconds and 908,861 tokens, and calls that a floor (`docs/specs/RES-0002-mechanical-context-offload-to-cheap-tier.md:308-316`). It is one case and not a forecast.

**Proposed budget.** One working day for all four runs and the review. Stop at the limit and report what is missing. This limit is an assumption; the only reference is about 1.5 hours of agent time for RES-0002.

**Independent review**

1. The reviewer gets the original brief, the report and the source pack. The reviewer does not get the author's conversation.
2. List every requirement in the brief, with its exact words.
3. Find where the report answers each one. Mark it met, weakened, missing or unknown.
4. List the material claims. Open each source and mark the claim supported, contradicted or not shown.
5. Check that "do nothing", counterevidence, uncertainty and cost of inaction are covered.
6. Reject the report if a requirement is not met, or if the recommendation rests on a claim that is contradicted or not shown.
7. Before scoring, give the reviewer a seeded report with one unsupported recommendation. If the reviewer accepts it, the review is invalid.

**Proposed decision rule.** The numbers are starting points for the owner, not findings.

- Consider B only if it meets every requirement and either A misses one, or B's supported share is at least 10 points higher.
- Reject B if it uses more than 25 percent more tokens on the strategy case without fixing a missed requirement.
- Reject B if the software control changes in dispatch order, gates or test result.
- Otherwise keep A.

One pair can expose a blocking fault. It cannot show a general effect. Repeat with at least three different briefs before making any general claim.

### Independent check

A separate agent got the brief, the document, the probe scripts and the repository. It did not get the author's reasoning. The author ran as `claude-opus-5-6`; the reviewer reported its own id as `claude-sonnet-5-5`. It opened about 66 citations, checked the web quotes against the raw pages and ran the probes.

- It confirmed all five verified gaps and reproduced every probe result it was given.
- It raised two blocking points: the unverified start approval, and a statement that the review was done before it was. Both texts were corrected. The approval still needs the owner's confirmation.
- It raised ten smaller points about overstated evidence, missing options, the test scale, the time limit and row 10. All ten led to changes.
- A second pass checked the corrections, probe D7 and the new options table. It found no blocking point. Its six small wording points were then fixed without a third pass.

## Recommendations

**Keep AAI unchanged.** Do not add domain profiles. Do not run the pilot until a real non-software request exists.

If such a request arrives, no code change is needed to try it:

1. Use the full route with a frozen spec, not a direct close of the research document.
2. Make "do nothing", counterevidence and cost of inaction acceptance criteria.
3. Save each source and list it as its own outcome in the validation report.
4. Record the inputs next to each decision. If one changes, ask the owner to decide again. Nothing enforces this, so row 10 stays a known risk.
5. Treat the run as path A of the pilot. Consider the extension if these manual steps are missed or do not prevent a wrong result.

**Strongest counterargument.** Unchanged AAI is safe only when someone chooses the full route. Two recorded research closes did not. Waiting for demand may also be circular, because people rarely bring strategy work to a tool that presents itself as a software factory. A small optional extension would cost far less than profiles and would make the safe route visible.

This does not change the recommendation today. No strategy run has failed, no demand was found in the repository text, and the practice above reduces the main risks at no build cost.

| Decision for the owner | Consequence |
|---|---|
| **1. Keep AAI unchanged (recommended)** | No work now; revisit on the first real non-software request |
| 2. Approve the pilot | Name a real brief and confirm the thresholds; four runs; no product change |
| 3. Build the small extension now | New intake; accepts the cost without proof of need |
| 4. Build domain profiles | Not supported by this study |

## Open Questions

The brief asked which checks need domain expertise. This is a proposed split. It has not been tested.

| An independent reviewer can apply unchanged | Needs domain expertise |
|---|---|
| Is every requirement answered? | Are the sources the right ones for this field? |
| Does each citation open and support its claim? | Is an important fact or risk missing? |
| Is the arithmetic correct? | Are the value estimates and causes plausible? |
| Are alternatives and counterevidence present? | Do legal, financial or market rules change the answer? |

Still open:

- Is there real demand for non-software work in AAI?
- Can a general reviewer notice a missing source without domain knowledge? The pilot's seeded report tests a different fault.
- What did the innovation radar say? Its text was not available.

## Confirmed Scope
Confirmed by: Aleš, 2026-12-23

### Will do
- Capture a research brief for a cited gap matrix, architecture tradeoffs, decision and resume tests, and a measurable strategy report pilot with a software control.

### Won't do
- Start research, run the pilot, implement changes, introduce an engine or dependency, change software delivery, deploy or merge.

### Behaviour changes
- Add only this research document and generated documentation entries upon submission. No changes to product surfaces, runtime, defaults, CI or workflows.

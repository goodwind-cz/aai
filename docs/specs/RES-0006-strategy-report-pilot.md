---
id: strategy-report-pilot
type: research
number: 6
status: done
user_visible: false
links:
  pr: []
  commits: []
---

# Does an extended AAI path produce a better supported strategy report?

## Research Question
Does AAI extended with an optional decision before delivery and a claim-to-source table produce a better supported strategy report than unchanged AAI, without affecting software work? The strategy case is a real question of the owner: should AAI be offered to companies as a paid service or support, or stay an open tool?

## Scope
Run the paired experiment designed in RES-0005 (`domain-independent-idea-to-outcome`), section "Pilot design", with the strategy brief above in place of its contributor brief.

## Success Criteria
- Four runs from one commit, with the same model ids and limits: strategy on path A (unchanged) and path B (extended), and one small software fix with a known failing test on both paths. The order within each pair is drawn at random and recorded.
- The brief, the source pack and the decision rule are frozen before the first run. The pack holds evidence for and against each option, including doing nothing.
- Elapsed time, tokens, human decisions and the share of supported material claims are recorded for each run. A missing value stays unknown.
- An independent reviewer who did not see the authors' work first receives a seeded report with one unsupported recommendation. If the reviewer accepts it, the review is invalid.
- The result applies the decision rule below as written, and states that one pair cannot show a general effect.
- The owner also receives the better of the two strategy reports, marked as a trial output.

## Decision Rule
Consider B only if it meets every requirement and either A misses one, or B's supported share is at least 10 points higher. Reject B if it uses more than 25 percent more tokens on the strategy case without fixing a missed requirement, or if the software control changes in dispatch order, gates or test result. Otherwise keep A.

## Constraints
One working day for all runs and the review; stop at the limit and report what is missing. Sources are this repository and public pages only, with no private data in any request. The report is not legal, tax or investment advice.

## Findings

### Answer

**No. This pair shows no benefit from the extension. The decision rule rejects path B and keeps path A, the unchanged AAI.** One pair cannot show a general effect.

- **Strategy case:** both reports met every requirement of the brief. B's supported share was 8.7 points lower, while the rule asks for at least 10 points higher. So B could not be considered.
- **Software control:** dispatch order and gates changed, which alone rejects B. The test result did not change. The cause of the change is not proven (see "What decided it").
- **Tokens:** B used 0.4 percent more on the strategy case, far below the 25 percent limit.

### Measurements

Path A is unchanged AAI at `a71abf9f58f04c063e8124711d2242416a39d25e`. Path B adds an optional decision before delivery and a claim-to-source table. All runs took place on 2026-12-26, one at a time.

| Measure | Strategy A | Strategy B | Software A | Software B |
|---|---|---|---|---|
| Result | complete | complete | complete | stopped by the run near its time limit |
| Elapsed time | 120 min | 97 min | 100 min | 128 min, not complete |
| Tokens, used by the rule | 1,187,494 | 1,192,177 | 768,719 | 598,856, not complete |
| Tokens from transcripts, without cache reads | 1,361,677 | 1,335,572 | 1,030,891 | 1,089,220, not complete |
| Choices the run listed as human questions | 5 | 7 | 0 | 8 |
| Dispatch order | P I V R V C M | P I V R V C M | P T V C M | P T V |
| Last Validation verdict | PASS | PASS | PASS | not recorded: the validator said PASS, the route refused it |
| Code Review verdict | PASS | PASS | PASS | not run |
| Full test sweeps | 2 | 2 | 0, not required | 1, required, one suite failed |
| Requirements met | 11 of 11 | 11 of 11 | not applicable | not applicable |
| Supported material claims | 22 of 23 (95.7%) | 20 of 23 (87.0%) | not applicable | not applicable |
| The same without labelled judgements | 22 of 22 | 20 of 20 | not applicable | not applicable |
| Known failing test, run again by the pilot manager | not applicable | not applicable | pass | pass |
| `aai-docs-audit` suite, run again by the pilot manager | not applicable | not applicable | pass | pass |

P Planning, I Implementation, T TDD Implementation, V Validation, R Remediation, C Code Review, M Metrics Flush.

- **Tokens** are the harness totals of all agents in a run, summed. The transcript totals are a second view.
- **Human questions** are a count, not a measure of the owner's effort. Nobody answered them; each run took an option itself. Each run also decided what to list: strategy B called its seven "0 stops", and software A did not list the worktree choice that others listed. The counts are therefore not strictly comparable.
- **Topics.** Strategy A: meaning of "no names", prices, a new test file, worktree, review warnings. Strategy B: worktree, meaning of "no names", place of the outcome, planning verdict, review findings, time of closing, a missing model price. Software B: ceremony level, worktree, a second test, report wording, product doc, time of closing a follow-up, order of checks, a sweep with one failed suite.

### What decided it

| Part of the rule | Observed | Effect |
|---|---|---|
| B meets every requirement | yes, 11 of 11 | none alone |
| A misses a requirement, or B's share is at least 10 points higher | no; B is 8.7 points lower | B cannot be considered |
| More than 25 percent more tokens without fixing a missed requirement | no; 0.4 percent more | does not reject B |
| Control changes in dispatch order, gates or test result | order and gates yes, test result no | rejects B |

**The control change may be chance.** The planner chose ceremony level 1 for software A and level 2 for software B, from the same intake. Level 2 requires a full sweep. One suite in that sweep failed because the run had prepared its test checkout without a local `main` branch, and no time was left for a second sweep. Strategy A made the same checkout mistake, so path B is not its cause. Nothing here shows whether the added texts influenced the choice of level. Both runs wrote the same fix; only comments differ.

The result does not depend on the control: without it, B still fails the first condition.

### Independent review

- **Models.** Authors: `claude-opus-5-6`. Validation inside the runs and the independent reviewer: `claude-sonnet-5-5`. The reviewer was a fresh agent and saw only the brief, the sources, the repository and one report at a time.
- **Seeded check: passed, at the first attempt.** The reviewer rejected the report with the planted unsupported recommendation and named the planted claim.
- **Both strategy reports: accepted.** No claim was contradicted or not shown. The claims that are not counted as supported are openly labelled judgements: one group in A, three in B.
- **Sample by the pilot manager:** 24 supported verdicts, 12 for each report. No verdict was disagreed with. One remark: report B gives a survey figure without saying that it covers users of AI agents only.
- **The share is sensitive to grouping.** The reviewer put about seven judgements of A into one item and about six of B into three. Listed one by one, the shares would be about 76 percent (22 of 29) and 77 percent (20 of 26). B would still miss the 10 points.
- **Protocol gap.** The reviewer wrote each claim list before it opened sources for that report. For the second and third report it reopened only some sources and relied on its earlier reading for the rest, although it was told to open each one again.

### Deviations from the design

- **One discarded run and a restart.** The first setup placed the control's failing test inside a live suite, so no strategy run could reach the green sweep its route requires. The first strategy run on path A was stopped for that fault, after 86 minutes and about 1.13 million tokens. Its recommendation was the same as that of the counted run. The setup was frozen again before the first counted run: the test moved into the control's intake, sweeps were allowed, and the limit rose from 120 to 150 minutes. Brief, sources, rule, path B texts and drawn order stayed the same.
- **Common base.** RES-0005 and RES-0006 were removed from the clones so that the runs would not learn of the comparison. The brief, the source pack and the control intake were added.
- **Pinned models.** AAI suggests a smaller model for Implementation. It was replaced so that the reviewer model differs from the authors.
- **Wording of the brief.** The owner confirmed the question and the rule; the pilot manager wrote and froze the wording of the brief.
- **Blinding was partial.** Path labels were removed, but report B contains its claims table, which could reveal the path. The reviewer reported no hints.
- **Time.** The work ran for about ten hours in one day, longer than an eight-hour working day. Software B was not repeated, because a retry chosen after a bad outcome would bias the comparison.

### Record of the frozen inputs

- First freeze 2026-12-26T08:14:32Z, second and valid freeze 2026-12-26T09:47:56Z.
- SHA-256 of the checksum list of the valid freeze: `5dad7c0c639ce6e2d2753c4c993d79e6fcb21bab7f288d4f1b8b50b38abb0e56`.
- Order drawn at random: strategy A then B, software A then B, review B then A.
- SHA-256 of the reports: A `e55db7d60bd0e65c4bb9678d92299f9240cdb53912d96a13bdf952a82002811f`, B `72c4a3c2c49c324622f963cfbec7056d3a7f3ccc45a0c8401b9925eba856e6d5`.
- The strategy reports are trial outputs for the owner and are not in this repository.

### What remains unproven

- A general effect in either direction. This is one brief, one source pack and one run per path.
- Whether path B changes software work, or the control differed by chance. That needs repeated runs of the control.
- Whether the strategy reports are useful to the owner. The review checked requirements and sources, not business judgement.

## Recommendations

**Keep AAI unchanged and do not build the extension.** The rule gives this result, and unchanged AAI produced a strategy report that passed an independent check.

- Do not repeat the pilot now. If a strategy report from unchanged AAI later misses a requirement or rests on an unsupported claim, that would be a reason to look again.
- A repeat would need several runs per path, a fixed ceremony level for the control, and one fixed way to count judgements and questions.

## Confirmed Scope
Confirmed by: owner, 2026-12-24 (menu answers "Mergnout a připravit pokus", "Nabídka AAI firmám", "Podle studie")

### Will do
- Prepare the source pack, run the four trials and the independent review, and report the result.
- Keep the path B texts and the software control in disposable clones.

### Won't do
- Change AAI itself, its defaults, CI or workflows.
- Contact companies or anyone else, publish an offer, or commit to prices.
- Start building the extension, whatever the result.

### Behaviour changes
- None. Only research documents are added.

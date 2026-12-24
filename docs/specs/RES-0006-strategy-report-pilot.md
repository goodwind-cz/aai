---
id: strategy-report-pilot
type: research
number: 6
status: draft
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
The experiment has not been run.

## Recommendations
None before the result.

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

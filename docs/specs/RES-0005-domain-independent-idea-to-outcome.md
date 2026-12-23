---
id: domain-independent-idea-to-outcome
type: research
number: 5
status: draft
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
No study has been run. Existing coverage may invalidate the hypothesis.

## Recommendations
Leave the architecture decision open until the comparison establishes a need.

## Open Questions
Which checks require domain expertise, and which can an independent reviewer apply unchanged?

## Confirmed Scope
Confirmed by: Aleš, 2026-12-23

### Will do
- Capture a research brief for a cited gap matrix, architecture tradeoffs, decision and resume tests, and a measurable strategy report pilot with a software control.

### Won't do
- Start research, run the pilot, implement changes, introduce an engine or dependency, change software delivery, deploy or merge.

### Behaviour changes
- Add only this research document and generated documentation entries upon submission. No changes to product surfaces, runtime, defaults, CI or workflows.

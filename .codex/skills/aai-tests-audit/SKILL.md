---
name: aai-tests-audit
description: Use when tests/ may hold orphan, duplicate, stale, never-failing or always-skipping tests, for a periodic test hygiene review, or to shrink the suite without losing coverage. Reports each finding with evidence and a removal proof; moves tests to tests/_archive/ only in the operator-approved remediation mode. Run by reading .aai/SKILL_TESTS_AUDIT.prompt.md first.
---

<SUBAGENT-STOP>
If you were dispatched as a subagent to execute a specific role (Planning, Implementation, Validation, Remediation), skip this skill. This skill is only for top-level use initiated by the user or orchestrator.
</SUBAGENT-STOP>

Read the file `.aai/SKILL_TESTS_AUDIT.prompt.md` from the current project root and follow its instructions exactly. Invoke this as `/aai-tests-audit`.

If `.aai/SKILL_TESTS_AUDIT.prompt.md` does not exist, say: "SKILL_TESTS_AUDIT not found — are you in an AAI project? Expected: .aai/SKILL_TESTS_AUDIT.prompt.md"

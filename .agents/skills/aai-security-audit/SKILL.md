---
name: aai-security-audit
description: Use when the repository may hold committed secrets, dependencies or CI actions with known vulnerabilities, or risky shell and Node patterns, or for a periodic security review. Reports each finding by place and evidence, never a secret value; fixes only batches the owner approves. Run by reading .aai/SKILL_SECURITY_AUDIT.prompt.md first.
---

<SUBAGENT-STOP>
If you were dispatched as a subagent to execute a specific role (Planning, Implementation, Validation, Remediation), skip this skill. This skill is only for top-level use initiated by the user or orchestrator.
</SUBAGENT-STOP>

Read the file `.aai/SKILL_SECURITY_AUDIT.prompt.md` from the current project root and follow its instructions exactly. Invoke this as `/aai-security-audit`.

If `.aai/SKILL_SECURITY_AUDIT.prompt.md` does not exist, say: "SKILL_SECURITY_AUDIT not found — are you in an AAI project? Expected: .aai/SKILL_SECURITY_AUDIT.prompt.md"

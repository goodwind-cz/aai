---
name: aai-tech
description: Use when docs/TECHNOLOGY.md is still the template seed (bootstrap or /aai-doctor says so) or the technology contract needs regenerating from the repository - extracts the stack, commands and constraints into docs/TECHNOLOGY.md. Trigger phrases - "technology contract", "fill TECHNOLOGY.md", "tech extract". Run by reading .aai/TECH_EXTRACT.prompt.md first.
---

<SUBAGENT-STOP>
If you were dispatched as a subagent to execute a specific role (Planning, Implementation, Validation, Remediation), skip this skill. This skill is only for top-level use initiated by the user or orchestrator.
</SUBAGENT-STOP>


Read the file `.aai/TECH_EXTRACT.prompt.md` from the current project root and follow its instructions exactly. Invoke this as `/aai-tech`.

If `.aai/TECH_EXTRACT.prompt.md` does not exist, say: "TECH_EXTRACT not found — are you in an AAI project? Expected: .aai/TECH_EXTRACT.prompt.md"

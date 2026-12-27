---
name: aai-ship
description: Use when the user states a need and wants the factory to take it end-to-end autonomously — intake, planning, implementation, validation, review, product docs — asking one scope question before the ride, then opening the pull request on PASS with no question and pausing only at one checkpoint at the merge. Never merges. Run by reading .aai/SKILL_SHIP.prompt.md first.
---

Read the file `.aai/SKILL_SHIP.prompt.md` from the current project root and follow its instructions exactly. Invoke this as `/aai-ship <need>`.

If `.aai/SKILL_SHIP.prompt.md` does not exist, say: "SKILL_SHIP not found — are you in an AAI project? Expected: .aai/SKILL_SHIP.prompt.md"

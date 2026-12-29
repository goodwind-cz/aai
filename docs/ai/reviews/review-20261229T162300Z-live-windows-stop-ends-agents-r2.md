# Code review round 2: live-windows-stop-ends-agents (git diff HEAD, ca24ef64)

Read-only review of the corrected tree. The four live-stop tests were run in a scratch copy (4 of 4 pass), which was then removed.

## Fix check
- B1 fixed. TEST-001 and TEST-003 titles and the shell wrapper text now claim only what is asserted ("not a bystander or a second server", "likely stop routes", "an old request"). The spec text was left alone.
- N1 fixed. The TEST-002 bound is 60 s and the test timeout 120 s. The 30 s plus 15 s code limits are unchanged.
- N3 fixed. The message says "ended without taking" when the process is gone, and the playbook says to pass the pid of the listener and not of a shell around it.
- N4 fixed. Playbook, product doc and changelog all say 30 s for an answer and then 15 s for the exit, which matches STOP_TAKE_MS and STOP_EXIT_MS.
- N2, N5, N6 filed as a follow-up. The code comment is now accurate: "whoever can write here can normally change this script too, and gains no more than a stop".

## spec_compliance: pass
- Spec-AC-01 to 04: compliant, same hunks as round 1; the tests exist and pass.
- confirmed-scope: unchanged, every path maps to Will do 1 or its tests and docs. No route, button or guard was added.

## code_quality: pass
- BLOCKING: none.
- NON-BLOCKING: none new. The whole diff was read again: shutdown path (existing stop(), idempotent), the startup discard of a stale request, the order of the playbook steps and the macOS/Linux signal path are unchanged from round 1.
- INFO: the "ended without taking" message still says agents may still run. That is true when the server died on its own, so it is kept.

## cannot_verify
- Native Windows behaviour (delete-pending, process.kill(pid, 0), the agent stub and process-tree kill in TEST-001): the CI job "Project control dashboard under native Windows".
- The playbook's PowerShell steps, run by an agent and tested only for order.
- Timing of TEST-002 and the 1.5 s window of TEST-003 on a slow runner.
- A full sweep of this tree: not started here.

security_relevant: true

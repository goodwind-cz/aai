# Code review round 3: live-windows-stop-ends-agents (PR 821, commit 1c80ed4d)

Read-only review of the branch diff, with weight on 1c80ed4d (a request another caller left waiting is kept). The five live-stop tests were run and pass. Written down from the reviewer's returned text.

## spec_compliance: pass
- Spec-AC-01 to 04: compliant.
- Disclosed deviation: D3 and Spec-AC-02 were changed after the freeze. The amendment is recorded unsigned and tracked by `fu-amend-live-windows-stop-ends-agents`; the owner still owes the sign-off.

## code_quality: pass
- BLOCKING: none.
- NB-1: a caller that joined another caller's request can print "took the stop request but did not exit" when the first caller timed out and withdrew it. It stays exit 1, so no process is wrongly reported as stopped. Filed as `fu-live-stop-joined-request-timeout`.
- NB-2: a caller killed while it waits leaves its file until a server starts with that pid. Not new. Note only.
- NB-3: a second request during the shutdown can exit 1 although the server is gone. Already in `fu-live-stop-request-edge-cases`.
- NB-4: no test has two real callers meeting one real server. Filed with NB-1.

## cannot_verify
- Native Windows: not run by the reviewer.
- The full suite and the TEST-005 mutation: not run by the reviewer.
- NB-1 and NB-3 are reasoned from the code, not reproduced.
- Behaviour against a real older server.

security_relevant: false

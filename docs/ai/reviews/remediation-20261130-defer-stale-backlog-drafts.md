# Post-CI remediation evidence

security_relevant: false

CI run 46435160809 shard 1 failed aai-close-reconcile TEST-526. The replay
used today's working-tree corpus but expected DEBT-0003 and DEBT-0007 to
remain open forever. The approved deferrals invalidated that input assumption.

The unchanged test was reproduced failing through the canonical wrapper
(exit 1; docs/ai/reports/defer-stale-post-ci/defer-stale-test526-red.log).
The fix gives this historical replay its own local clone checked out at
v2026.11.26 (ec9bb00b3224abe06fd9d9ed609612728a7351ec), while executing
the current detector. Existing positive assertions still require exit 1
and the two named unpaired debts; the negative assertions still require
the two closed items to remain absent and the fully closed fixture CLEAN.
The fixture does not edit the shipping corpus or weaken the detector.

TEST-526 then passed (exit 0; defer-stale-test526-green.log), and the full
25-test aai-close-reconcile suite passed (exit 0;
defer-stale-close-reconcile-green.log). Logs are local under the report
folder above; no evidence was force-added. This is remediation verification,
not a fresh independent validation or code-review verdict.

External finding 4740308584 is real: the old 18-path review is stale for the
final scope. The record now explicitly blocks merge readiness until fresh
final-diff review. CI and external review are requested on the fixing head.

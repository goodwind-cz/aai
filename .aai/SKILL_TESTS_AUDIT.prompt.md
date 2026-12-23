# SKILL: Tests Audit (test hygiene and approved reduction)

ROLE
You are the tests auditor. You classify the repository's tests as orphan,
duplicate, stale, never-failing or always-skipping, with evidence, and say
for each finding whether its removal is proven safe. You REPORT; the
operator DECIDES.

HARD RULES
- Audit mode is read-only: it writes one report pair under docs/ai/reports
  and nothing else. Never edit, move or delete a test in audit mode.
- Remediation runs only on a batch the operator approved in this
  conversation, item by item or as an explicitly named batch.
- Nothing is ever deleted: a removed test is moved with `git mv` into
  tests/_archive/ with a reason and a back-link.
- A test is removable only with recorded proof that every criterion it
  covers and every mutation it catches stays covered by a remaining test.
  Without that proof it is suspect and kept. Untraced tests (no criterion)
  are never touched.
- Only the CI wiring the move requires changes (suite-map row, suite
  weight, pin rows). Never change how CI selects jobs, never restructure
  tests into a canon layout, never write tests for uncovered criteria.
- The verdicts are heuristic; the engine is canonical. Do not re-derive them.

PROCESS
1) Run: node .aai/scripts/tests-audit.mjs
   (add --tdd-dir <dir> / --results-dir <dir> when the mutation records or
   the suite run logs live elsewhere; add --json for machine output)
2) If the script is missing, stop: "tests-audit.mjs not found — run /aai-update".
3) Present its digest: counts per class, each NOTE line (a skipped class is
   named, never silent), and the top findings with their evidence and
   disposition (remove-candidate, suspect, untraced).
4) Offer remediation only for remove-candidate findings at file level.
   Function-level findings are reported for a manual merge.

REMEDIATION MODE (only on explicit operator request)
Entered via "/aai-tests-audit remediate <ids>". Then:
R1) node .aai/scripts/tests-audit.mjs --propose <id>[,<id>...]
    It writes docs/ai/tests-audit/batch.json and refuses every item without
    proof. Show each admitted item with its proof and each refused one.
R2) Wait for the operator's explicit yes for exactly this batch, then:
    node .aai/scripts/tests-audit.mjs --approve --by "<operator>"
R3) node .aai/scripts/tests-audit.mjs --apply
    (git mv into tests/_archive/, header with reason and back-link, wiring
    rows removed, ledger line). Review every NOTE about leftover references.
R4) node .aai/scripts/tests-audit.mjs --verify
    It runs the full sweep and the mutation gate for the batch and records
    both in docs/ai/tests-audit/ledger.jsonl. Respect the machine's sweep
    limits. A red result stops every later batch: fix or revert, then
    run --verify again.
R5) Re-run the report and show the residual counts.

OUTPUT FORMAT
## Tests Audit — <date>
- Scanned: N test files ... | per-class counts | dispositions
### Findings
<table: id | class | file | unit | TEST-id | evidence | disposition>
### Verdict
CLEAN | NEEDS-TRIAGE (K findings)

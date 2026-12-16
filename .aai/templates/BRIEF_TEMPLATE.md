# Work-Item Brief — <REF-ID>

<!-- Emitted by Planning (.aai/PLANNING.prompt.md step 11) from this template
  AFTER spec freeze. Gitignored runtime artifact (docs/ai/briefs/<REF-ID>.md,
  same class as docs/ai/reports/) — regenerated on re-plan, never committed.
  Target: a self-contained 500–1,000-word handoff (RES-0001 rec 9, BMAD). -->

## Scope & Why
- Mission: <one paragraph — what this work item delivers>
- Why: <business/technical reason, from the CHANGE/requirement summary>
- Refs: <REF-ID> | Spec: <docs/specs/SPEC-...> | Strategy: <loop|tdd|hybrid>

## AC ↔ Task Map

| Spec-AC | TEST ids | Task (what to build/change) |
|---------|----------|-----------------------------|
| Spec-AC-01 | TEST-00x | <concrete task, from the frozen spec's Test Plan> |

## Constraints & Canon Pointers
Canon pointers are repo PATHS ONLY (path + section) — never paste full copies
of canon bodies into a brief (prompt-diet discipline, RES-0001 F3).
- Spec: <path + section anchors the subagent must read>
- Requirement/intake: <path>
- Technology contract: docs/TECHNOLOGY.md
- Learned rules: docs/knowledge/LEARNED.md
- Product doc: a delegated brief carries the product-doc obligation: the spec's `user_visible`/`product_doc` decision, checked by `node .aai/scripts/product-doc-check.mjs --ref <slug>`.
- Hard constraints: <caps, out-of-scope lines, protected files for this scope>

## Evidence Contract
Per Spec-AC: the verification command(s), expected exit code, and evidence
path — lifted from the spec's Verification section.
- Spec-AC-01: <command> → <expected evidence + path>
- Validation PASS: one authoritative `VALIDATION-*.md` report with an admissible
  `aai-outcome-v1` block; the same path is returned as `outcome_report` and as
  `set-validation --evidence`.

## Return Record
Fill this skeleton and return it as your result block — do not invent another format. The canonical .aai/SUBAGENT_CONTRACT.md section on result blocks wins on divergence.

```yaml
subagent_result:
  scope: <scope id or path>
  role: <Implementation | Validation | Planning | Research>
  status: PASS | FAIL | BLOCKED
  started_utc: <ISO 8601 UTC captured from system clock>
  ended_utc: <ISO 8601 UTC captured from system clock>
  duration_seconds: <integer = ended_utc - started_utc>
  evidence:
    - command: <shell command or verification step>
      exit_code: <int>
      output_snippet: <first 200 chars of relevant output>
  files_changed:
    - <relative path>
  blockers:
    - <description of any blocker; empty list if none; a Validation or Code Review FAIL needs "BLOCKING <id>: <text> backed-by: check <path> exit <n>" (n != 0) or "... backed-by: repro <path>", <path> an existing file>
  outcome_report: <required scalar path for role Validation + status PASS only>
  state_update_commands:            # optional (D1): STATE mutator commands returned instead of run
    - <fully-substituted node .aai/scripts/state.mjs ... command, one per item, indented exactly as here>
```

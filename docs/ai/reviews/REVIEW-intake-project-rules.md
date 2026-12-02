# Intake project rules review

Independent validation and code review of the intake change from base
`f190b9d0f5f300b1faa1867e2e2632aa806e76df`. The final review rechecked the
earlier findings for explicit user intent, historical form evidence and
a current rule for a named CSV import.

## Spec compliance

Verdict: PASS.

| Spec-AC | Result | Evidence |
| --- | --- | --- |
| Spec-AC-01 | Compliant | The intake suite covers requirements, repository instructions and named component rules. It checks the common policy from all eight direct entry points and the router. A Codex CLI smoke run cited an inventory CSV rule and returned `waiting:false` with the draft ready for Planning. |
| Spec-AC-02 | Compliant | The same receipt supplies the recommendation to chat and panel. Intake tests exercise both missing and conflicting rules. A Claude Code CLI smoke run found no rule, presented one menu and opened the corresponding local panel. |
| Spec-AC-03 | Compliant | The shipped form and CSV flows recover after a worker crash after accepting the choice and after writing the spec. The tested session and question stay bound, the rule appears once, and Planning sees the same draft. The Claude Code smoke fixture accepted the panel reply and recorded one effect. |

Independent policy discovery over 412 real AAI sources found zero matches
for two unrelated probes. The full intake, implementation-mode and
prompt-diet suites passed through the canonical test runner.

## Code quality

Verdict: PASS. No remaining actionable findings. Earlier repros confirmed
that historical content could be misread and that an explicit requested
replacement could be treated as an unresolved conflict. The shared policy and
scanner now handle these cases, and focused tests cover the boundaries.

## Cannot verify

- The CLI smoke runs cover inventory CSV examples. They do not prove model
  interpretation for every request or all eight prompts.
- The panel was tested over HTTP. Native desktop rendering was outside these
  smoke runs.

```yaml
review:
  scope: git diff origin/main...HEAD on feat/kill-by-name-guard
  spec: docs/specs/SPEC-DRAFT-spec-kill-by-name-guard.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/hook-gate.mjs:596-780 (killsByName/runsKill); TEST-8911; 150+ own block probes, 0 misses on habitual forms" }
      - { ac: Spec-AC-02, call: compliant, citation: "TEST-8912; 85 own ordinary-work probes, 1 false block (case pattern pkill|killall), documented in the product page" }
      - { ac: Spec-AC-03, call: compliant, citation: "hook-gate.mjs KILL_LINES; TEST-8913 (stderr text, escaped payload, unreadable payload, missing module, crashing module all allow)" }
      - { ac: Spec-AC-04, call: compliant, citation: "readCommand ceiling check; TEST-8914 (22 repeated shapes, whole file 0.16 s); 200000 random token strings: 0 throws, max 0.4 ms" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/templates/hooks/settings-hooks.json; TEST-8915 ('1 hook(s) added, 0 updated'); hooks-overlay suite passes with counts 4/6/5" }
      - { ac: Spec-AC-06, call: compliant, citation: "docs/product/kill-by-name-guard.md; CHANGELOG.md one entry; TEST-8916" }
      - { ac: confirmed-scope, call: compliant, citation: "Every changed path maps to the one Will do item: hook-gate.mjs, claude-hook-gate.sh, settings-hooks.json (implementation); product page, CHANGELOG (Spec-AC-06); SPEC-0029 and SPEC-0283 amendments with decisions.jsonl records (spec Implementation plan); tests and suite-map.yaml (plan; the two extra suite-map inputs hash the files test 8915/8916 read); intake and spec drafts; docs/INDEX.md and EVENTS.jsonl (generated telemetry). No unmapped path. Behaviour change line matches the code (no exception, kill <pid> passes)." }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, file: .aai/scripts/hook-gate.mjs, line: 607, issue: "noglob and nocorrect are runners that neither D2, any AC, the product page nor any test names; dropping them loses no acceptance criterion", failure_scenario: "delete the two entries: every test still passes (sudo noglob pkill x is blocked today, untested)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/hook-gate.mjs, line: 610, issue: "LONG_VALUE holds 17 long options, only --user is exercised by a test", failure_scenario: "remove --signal or --kill-after: no test fails; timeout --signal KILL 5 pkill x is the case that would silently start to pass" }
      - { rank: NON-BLOCKING, file: tests/skills/lib/hook-gate-kill.test.mjs, line: 71, issue: "test names claim more than they assert: 'every ordinary form' (a fixed list) and 'linear time' (line 102: 22 shapes under a 4 s CPU budget)", failure_scenario: "a shape outside the 22 that is quadratic still leaves TEST-8914 green" }
      - { rank: NON-BLOCKING, file: tests/skills/lib/hook-gate-kill.test.mjs, line: 92, issue: "the comment lists 'no node' among the tested fail-open cases; only a missing module and a crashing module are run", failure_scenario: "a launcher that exits 2 when node is absent keeps TEST-8913 green (the rule is also in the older gates' tests, so low weight)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/hook-gate.mjs, line: 159, issue: "the ceiling text for this gate reads 'may hold a kill-by-name the gate cannot check'; line 15 is a header line left unwrapped", failure_scenario: "an agent sends a 300 KiB command naming pkill and reads an awkward sentence" }
      - { rank: NON-BLOCKING, file: .aai/scripts/hook-gate.mjs, line: 617, issue: "after timeout the duration is skipped by position, so 'timeout 5 -- pkill x' passes (the word -- is read as the program)", failure_scenario: "timeout 5 -- pkill x exits 0. Exotic, no agent writes it by habit" }
      - { rank: NON-BLOCKING, file: docs/specs/SPEC-DRAFT-spec-kill-by-name-guard.md, line: 95, issue: "D4 says the launcher starts no node process for a payload without the names; the older pre-filter line '*\\u*' continues for every gate, so a payload holding a backslash-u escape and no name still starts node", failure_scenario: "a Bash command with a non-ASCII character that the client escapes as backslash-u starts node, decides 'allow'. Harmless, the sentence is only too strong" }
    notes: "Known N1 to N4 of validation round 2 not repeated. One more false block found beyond the documented case patterns: none. Probes: 85 ordinary commands, 150+ blocked forms, a 200000-string fuzz over shell tokens (no throw, no hang). The older four gates and the launcher: suites test-aai-hook-gate.sh (all PASS, 2m34s) and test-aai-hooks-overlay.sh (all PASS) green; the diff only adds to them."
  cannot_verify:
    - { claim: "The product page says the check was tried in a live headless Claude Code session (main agent and sub-agent blocked, a quoted mention passed)", closes_with: "the session logs the validator cites; no live session was started by this review" }
    - { claim: "bypassPermissions mode and Windows behave as the documentation says", closes_with: "a live run in each, named as residual risk in the spec" }
    - { claim: "the full sweep is green with the new suite-map inputs", closes_with: "the ride owner's one full sweep before close" }
  overall: pass
```

# Code review: kill-by-name-guard

Scope: `git diff origin/main...HEAD`, branch feat/kill-by-name-guard. Spec: `docs/specs/SPEC-DRAFT-spec-kill-by-name-guard.md`. No pkill or killall was run; the gate was judged on text only (imported `decide`).

## Findings
All NON-BLOCKING; the table above carries file, line and failing input. Recommended disposition: remediate in tree for the first five (drop or test the two runner entries and the long options, rename two tests, fix the comment, reword the ceiling text); the `timeout 5 -- pkill` miss and the D4 sentence are `accepted residual: exotic form, no observed bite, no false record` (P3, a guard against habit).

## Notes on the scanner
- No state leaks between words, commands or frames were found: every frame carries its own words, redirect and literal flag; heredoc queue is drained at the first newline. The fuzz found no throw (a throw would allow silently) and every long shape ran in well under the 4 s budget.
- Ordinary work: 85 realistic commands (commit messages, heredocs, grep/sed/find, awk, ssh, docker exec, trap, case, for/while) passed; one false block, the `pkill|killall)` case pattern, is already named in the product page.
- Wrong claims in prose: none found. The amendments of SPEC-0029 (TEST-002/004/008/011) and SPEC-0283 (GATES, pre-filter, DG-15, DG-16, TEST-3506) match the diff; DG-16 not applying is true (crash exits 0 for non-merge gates).

security_relevant: true

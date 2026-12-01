```yaml
review:
  scope: "6f008526da3a26140b9a0374aabba183608b0310..670aacd1e31afaa67565ed6ec393f09d77ccba06 (PR #608 detached proof)"
  spec: docs/specs/SPEC-0327-spec-codex-ship-operator-experience.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/ROLE_COMMON.md:118; TEST-5101/5102; saved decision and live Codex native choice" }
      - { ac: Spec-AC-02, call: compliant, citation: ".aai/scripts/ride-status.mjs:284; TEST-5103/5104 and the Azure retry fixture for supported providers" }
      - { ac: Spec-AC-03, call: compliant, citation: ".aai/SKILL_MERGE.prompt.md:9; TEST-5105/5106; local preflight and cleanup coverage" }
      - { ac: Spec-AC-04, call: non-compliant, citation: ".aai/SKILL_MERGE.prompt.md:75; merge summary reproduction R3" }
      - { ac: Spec-AC-05, call: compliant, citation: ".aai/scripts/codex-hook.mjs:37; TEST-5108 and docs/USER_GUIDE.md:3193" }
      - { ac: Spec-AC-06, call: non-compliant, citation: ".aai/VALIDATION.prompt.md:199; TEST-5109/5110; mandatory Validation handoff reproduction R1" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/VALIDATION.prompt.md, line: 207, issue: "Isolated full-sweep proof cannot pass the default orchestrator handoff", failure_scenario: "A regular L2/L3 Validation records the detached SHA and returns PASS; the orchestrator rechecks in the ride checkout and refuses the unmerged proof as not-ancestor.", backed-by: "repro R1 in this report" }
      - { rank: BLOCKING, file: .aai/scripts/ride-status.mjs, line: 249, issue: "A generic remote can enter a GitHub lookup retry loop", failure_scenario: "A closed GitLab ride with an unpublished close commit, no recorded platform, and no gh CLI is stopped by ship before the documented generic route.", backed-by: "repro R2 in this report" }
      - { rank: BLOCKING, file: .aai/SKILL_MERGE.prompt.md, line: 75, issue: "Directed merge relays more than three cleanup milestone lines", failure_scenario: "Cleanup keeps two items and the mandatory verbatim relay expands to four lines without the required milestone fields.", backed-by: "repro R3 in this report" }
  cannot_verify:
    - { claim: "Project trust and live desktop Stop delivery", closes_with: "An opted-in Codex session showing project trust and delivery of the project-local events" }
    - { claim: "Hosted completion of a genuinely queued merge and post-queue read-back", closes_with: "A supported provider session showing one write, bounded read-only polling and cleanup on the matching merged head" }
    - { claim: "Hermes suite execution", closes_with: "A supported Hermes runtime executing the explicitly skipped suite" }
  overall: fail
```

security_relevant: false

# Independent external review of PR #608

Review started 2026-12-01T16:39:17Z. The committed range spans 41 paths and uses detached proof `670aacd1e31afaa67565ed6ec393f09d77ccba06`, tree `bf8834150fc644fd20f552c72e6214132c87bd6d`. The 10-path post-open delta starts at `7d97af54dd8487b9d5a025dfa58e7d0bb2170aed`. The shipping clone has inline worktree policy and carries the scoped candidate changes over that post-open head. The committed proof range controls this review. The only tracked proof working-tree change was the independent Validation sweep event append. The prior review informed the unchanged portions of the range.

## Acceptance criteria

| Criterion | Verdict | Evidence |
|---|---|---|
| Spec-AC-01 | Compliant | The shared contract and TEST-5101/5102 cover the native menu, identical numbered fallback, refusal on ambiguity, and application bound to the ride. The operator selected the recommended option through the native Codex Default menu in the current conversation and its application is recorded in `docs/decisions/DECISION-codex-ship-operator-experience.md`. |
| Spec-AC-02 | Compliant for the frozen supported-provider scenario | TEST-5103/5104 and the independent Azure fixture show that an unknown response stays on an exact closed ref before any push or create, including an unpublished close commit. Recovery routes to the known existing PR or the same-branch publication path. The default generic configuration has the separate compatibility regression R2. |
| Spec-AC-03 | Compliant | `.aai/SKILL_MERGE.prompt.md:9` binds the direction to the named PR and 40-hex head, caps attempts, handles refusal and new-head direction, and forbids a second write after queued completion. TEST-5105/5106 exercise the prompt and the real preflight/cleanup fixture. Hosted queue behavior remains an evidence limit. |
| Spec-AC-04 | Non-compliant | TEST-5107 reads Ship's final template and the shared milestone rule. The directed merge prompt separately orders a verbatim cleanup relay. R3 shows an ordinary cleanup summary with two retained items that exceeds three lines. |
| Spec-AC-05 | Compliant | TEST-5108 exercises the project command hook and the read-only status helper using local events, including ready, disarmed, interrupted, parked, invalid, repeated, stale and portable exclusive-claim cases. The guide scopes installation to explicit project opt-in. The live desktop event path remains an evidence limit. |
| Spec-AC-06 | Non-compliant | TEST-5109 establishes isolated staging, exact commit and event binding, close-only reuse, and changed-input refusal. It also confirms that the publication HEAD fails the ancestry gate. R1 shows that this refusal blocks the same Validation PASS at the actual orchestrator handoff. TEST-5110 and prompt diet pass. |

All ten frozen test IDs are registered and their suites passed as reported in `docs/ai/reports/VALIDATION-20261201T163828Z-codex-ship-operator-experience-external-pass.md`. The exact detached Linux run completed 144 clean suites out of 146. The exact-head STATE suite passed with a disposable seed and Hermes was explicitly skipped. Independent mutation replay reported 10 REDs. `git diff --check` passed. Measured prompt growth against the prior PR head is 344 bytes for SKILL_PR and 221 for VALIDATION, matching the 565-byte ledger entry and the suite pins.

## External threads

| Thread | Disposition |
|---|---|
| 4755813719 | The originally reported supported-provider false absence is fixed at `ride-status.mjs:295` and `SKILL_PR.prompt.md:298`. TEST-5103/5104 cover the exact branch. R2 remains in the generic fallback. |
| 4755813731 | The commit now stays in the isolated proof checkout before Validation and review. R1 remains at the canonical orchestration handoff. |
| 4755845552 | Fixed. The helper validates and returns all five ordered resume clauses and TEST-3162 checks the retry clause. |
| 4755845658 | Fixed. `ride-status` usage names `stop --context <path>` and TEST-5108 checks it. |

## Blocking findings and replays

### R1. The Validation PASS cannot cross the normal detached-proof handoff

`VALIDATION.prompt.md:207` tells the validator to run the PASS check in the proof checkout. `SUBAGENT_PROTOCOL.md:310` still directs the sole writer to run the canonical checker before replaying the returned STATE commands and carries no proof checkout or source binding. `check-role-output.mjs:921` uses its process cwd for the sweep. The shipping checkout has the actual full-sweep event, but its tested proof is neither available as a local object in the independent clone case nor an ancestor of the shipping HEAD. The gate returns `E-SWEEP-OWED` before any STATE update. Running the same default checker from the detached checkout instead gives `E-OUTCOME-REPORT` because the proof lacks the ignored STATE. Running it from the proof with explicit outcome sources succeeds.

Run this read-only check once from `/private/tmp/aai-codex-ship.Sc9ehx` and once from `/private/tmp/aai-codex-ship-external-proof.MjzyFW` against the actual Validation role result.

```bash
node .aai/scripts/check-role-output.mjs \
  --file /private/tmp/aai-codex-ship-external-validation-result.yml \
  --recheck-mode full \
  --outcome-intake docs/issues/CHANGE-0274-codex-ship-operator-experience.md \
  --outcome-spec docs/specs/SPEC-0327-spec-codex-ship-operator-experience.md
```

The shipping invocation exits 1 with only `E-SWEEP-OWED ... reason=not-ancestor sha=670aacd1e31afaa67565ed6ec393f09d77ccba06`. The proof invocation exits 0. `round-budget.mjs sweep-plan --ref codex-ship-operator-experience` agrees in both checkouts. Preserve both outcomes. Use the proof root and frozen paths in the orchestrator's canonical pre-STATE checker, verify it still represents the scoped publication tested inputs, then replay STATE and confirm from the publication checkout. Later reuse still requires the existing ancestor and tested-input checks. Extend TEST-5109 to cross the real orchestrator checker in both checkouts and refuse a changed publication input.

### R2. Unrecorded generic repositories lose the Ship fallback

`ride-status.mjs:249` uses the shared legacy resolver, which defaults to GitHub when the origin is a generic host and the config has no recorded platform. The PR ceremony instead classifies the same remote as `unknown` and supports generic mode. In the closed ride with no remote branch or a newer local close commit, the post-open head routed `pr_step5` despite the failed guessed lookup. The candidate retries that lookup twice and returns `pr_lookup_retry`, causing Ship to stop before the generic route. Ordinary generic projects with no GitHub CLI cannot recover the lookup. The supported-provider stop is appropriate when a real GitHub or Azure lookup fails.

Replay from the shipping checkout with a closed ride and the current remediation files. The process-local stub substitutes an unrecorded config, GitLab origin, absent upstream branch, and missing `gh`. It performs no provider calls or ref changes.

```bash
node --input-type=module <<'JS'
import child from 'node:child_process';
import assert from 'node:assert/strict';
const preload = `
import fs from 'node:fs';
import child from 'node:child_process';
import { syncBuiltinESMExports } from 'node:module';
const read = fs.readFileSync;
const git = child.execFileSync;
const spawn = child.spawnSync;
fs.readFileSync = function (file, ...args) {
  if (typeof file === 'string' && file.endsWith('/docs/ai/pr-config.yaml')) return 'reviewer_bots: none\\n';
  return read.call(this, file, ...args);
};
child.execFileSync = function (cmd, args, ...rest) {
  if (cmd === 'git' && args.join(' ') === 'remote get-url origin') return 'https://gitlab.com/group/name.git\\n';
  if (cmd === 'git' && args[0] === 'ls-remote' && args[1] === 'origin') return '';
  return git.call(this, cmd, args, ...rest);
};
child.spawnSync = function (cmd, args, ...rest) {
  if (cmd === 'gh') {
    process.stderr.write('Unexpected provider lookup ' + args.join(' ') + '\\n');
    return { status: null, error: Object.assign(new Error('spawn gh ENOENT'), { code: 'ENOENT' }) };
  }
  return spawn.call(this, cmd, args, ...rest);
};
syncBuiltinESMExports();
`;
const extra = ['--import', 'data:text/javascript,' + encodeURIComponent(preload)];
const run = (...args) => child.spawnSync(process.execPath, [...extra, ...args], { encoding: 'utf8' });
const platform = run('.aai/scripts/pr-platform.mjs', '--json');
const probe = run('.aai/scripts/ride-status.mjs', 'probe', '--retry-unknown', '--json');
process.stdout.write(platform.stdout + probe.stdout);
process.stderr.write(probe.stderr);
assert.equal(JSON.parse(platform.stdout).platform, 'unknown');
assert.match(JSON.parse(probe.stdout).resume, /^pr_step5 /);
JS
```

The actual final probe emitted two guessed read-only `gh pr list` calls and `resume: pr_lookup_retry`. The `7d97af54` probe with identical stubs emitted `resume: pr_step5`. Align the probe's generic decision with the PR ceremony or explicitly route generic mode through both Ship branches. Regress the unrecorded generic case and keep the supported GitHub and Azure negative controls.

### R3. A directed-merge cleanup boundary breaks the three-line contract

`SKILL_MERGE.prompt.md:75` orders all five classes of detail to be relayed verbatim. The shared milestone rule requires a verified result, current action, and whether the operator is needed in at most three lines. The cleanup engine has separate output for each retained item. TEST-5107 asserts only the Ship template and shared prose, so merge-side output still passes that test.

```bash
node --input-type=module <<'JS'
import assert from 'node:assert/strict';
import { keptLine, summaryLines } from './.aai/scripts/lib/merge-outcomes.mjs';
const kept = [
  keptLine({ reason: 'dirty_worktree', subject: 'ride' }, 'worktree'),
  keptLine({ reason: 'remote_head_moved', subject: 'change/ride' }, 'remote-branch'),
];
const { lines } = summaryLines({ pr: 608, mc: 'a'.repeat(40), kind: 'complete', kept, pending: [], needs: [] });
console.log(lines.join('\n'));
assert.ok(lines.length <= 3, `merge prompt relays ${lines.length} milestone lines`);
JS
```

This exits 1 after `Merge:`, `Cleanup:`, and two `Kept:` lines. Keep the engine output as evidence and give the directed merge skill its own three-line operator milestone, including when a real cleanup choice follows. Test the actual merge prompt against a multi-item engine summary.

## Cannot verify

- Live desktop project trust and delivery of the opted-in Stop events. Close with a trusted Codex project exercising `UserPromptSubmit`, `Stop`, and `Interrupt`.
- Hosted pending merge completion and read-back on the same head after one submitted write. Close with a supported provider session observing the complete transition.
- The explicitly skipped Hermes suite. Close with a supported Hermes runtime.

Validation executed successfully on the detached proof. The review fails for R1–R3. No warning dispositions are outstanding. Remediation and independent re-review are required before delivery.

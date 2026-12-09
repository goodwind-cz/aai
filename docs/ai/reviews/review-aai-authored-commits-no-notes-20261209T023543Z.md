```yaml
review:
  scope: "git diff c79c30b1..dbe9db5f -- . ':!docs/INDEX.md' ':!docs/ai/EVENTS.jsonl' ':!docs/ai/decisions.jsonl', limited to commits 951ae8b5, d079c3d7, dbe9db5f (equal to git diff b3422a8c..dbe9db5f; files from merge b3422a8c of origin/main are out of scope)"
  spec: docs/specs/SPEC-0350-spec-aai-authored-commits-no-notes.md (amended D6, D7)
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant,
          citation: "unchanged since round 1 (TEST-6431); the delta adds no commit call site" }
      - { ac: Spec-AC-02, call: compliant,
          citation: "unchanged since round 1 (TEST-6432)" }
      - { ac: Spec-AC-03, call: compliant,
          citation: "unchanged since round 1 (TEST-6433)" }
      - { ac: Spec-AC-04, call: compliant,
          citation: ".aai/scripts/release-notes-gate.mjs:53-58 rule a1; TEST-6434 with the new NB-1 fixture at tests/skills/lib/release-notes-docs.test.mjs:290-291,308; selector green; dropping the pin conjunct now fails TEST-6434 (reviewer mutation)" }
      - { ac: Spec-AC-05, call: compliant,
          citation: ".aai/scripts/release-notes-gate.mjs:59-68 rules a2 and b, call site .aai/scripts/release-finish.mjs:245; TEST-6435 at tests/skills/lib/release-notes-docs.test.mjs:314-361; selector green; the declared mutation and removing the close-event witness both fail it" }
      - { ac: Spec-AC-06, call: compliant,
          citation: ".aai/scripts/release-notes-gate.mjs:31-33 (SYNC_ROOT_FILES, SYNC_MANAGED_PATH); TEST-6436 at tests/skills/lib/release-notes-docs.test.mjs:365-416; selector green; the declared mutation and removing the aai- prefix both fail it. This matches the letter of D7 and the AC. The project-skill gap is reported under code_quality as BLOCKING-1." }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/release-notes-gate.mjs, line: 32,
          issue: "SYNC_MANAGED_PATH exempts every `.claude/skills/aai-*` and `.agents/skills/aai-*` folder. AAI's own convention names project-owned skills `aai-project-<topic>` (aai-sync.mjs:793 conflict text; aai-sync.mjs:669 never removes an `aai-project-*` folder as a retired wrapper; sync-harness-skills skips `aai-project-*` as project-owned, TEST-4135). So rule a2 exempts a commit that changes only a project-owned skill. D7 says a project-owned skill must keep the commit listed.",
          failure_scenario: "A downstream gitignores .aai/ and its checkout pin is sync-stamped. It lands an unnumbered commit 'feat: add deploy guidance' that changes only .claude/skills/aai-project-deploy/SKILL.md, a shipped path under isShipped. aaiAuthoredExemption returns 'vendored layer update', so the release audit drops the commit and the release ships without notes for it. backed-by: the repro probe below (reviewer run: `vendored layer update` for .claude/skills/aai-project-deploy and .agents/skills/aai-project-x). TEST-6436 does not catch this because its project skill is named `project-deploy`." }
      - { rank: NON-BLOCKING, file: docs/product/release-notes-gate.md, line: 29,
          issue: "The vendored-update bullet ends with 'An update that also edits CLAUDE.md, AGENTS.md, CODEX.md, GEMINI.md, harness settings, a project-owned skill or .github/ is still listed.' The bullet covers both branches, but this holds only for a2. Rule a1 (tracked pin, LAYER_PATH at release-notes-gate.mjs:25) still exempts such an update.",
          failure_scenario: "In a downstream that tracks .aai/, an operator commits a sync that rewrites the stamped pin and also hand-edits CLAUDE.md or .github/workflows/deploy.yml. The commit is exempt (reviewer probe: 'vendored layer update' for both), while the product page tells the operator it would be listed. The code matches spec D6 ('a1 unchanged'); only the page is wrong. Scope the sentence to the gitignored case, or narrow a1 the same way (that needs a spec amendment)." }
  cannot_verify:
    - { claim: "Rule a2 relieves the #636 reporter's real history",
        closes_with: "Run release-finish.mjs --audit in the reporter's main checkout and confirm that its vendored update and close commits leave the missing list. TEST-6435 is a synthetic mirror only." }
    - { claim: "Rule a2 works when the release runs from a fresh git worktree or clone of a gitignored-layer downstream",
        closes_with: "pinInCheckout reads <root>/.aai/system/AAI_PIN.md, and root is the toplevel of the cwd (release-finish.mjs:671). A worktree of such a downstream has no .aai/, so a2 stays inert: it fails safe (the commits stay listed) and the relief is lost. Closed by an observed release from a worktree, or by reading the pin next to the running script." }
    - { claim: "Windows/CRLF behaviour of TEST-6435/6436",
        closes_with: "A Windows CI leg. The reviewer probe shows STAMPED_PIN accepts a CRLF checkout pin and CLOSE_EVENT accepts a CRLF patch line; git -z paths use forward slashes. No Windows run was observed." }
    - { claim: "A user git config such as color.ui=always or a textconv for *.jsonl does not alter `git show` output of docs/ai/EVENTS.jsonl",
        closes_with: "Not exercised. Either case fails safe (no '+{' match, so the commit stays listed). Adding --no-color --no-textconv to the addedEvents call would close it." }
  overall: fail
```

security_relevant: false

# Code review round 2 (delta): aai-authored-commits-no-notes

## Scope and spec
- Delta `c79c30b1..dbe9db5f` with the requested exclusions, restricted to commits 951ae8b5, d079c3d7 and dbe9db5f. `git diff b3422a8c..dbe9db5f` gives the same file set. The check-role-output, role-output, suite-reuse and ISSUE/SPEC-0349 files in the wider range come from the origin/main merge and were not reviewed.
- Spec: docs/specs/SPEC-0350-spec-aai-authored-commits-no-notes.md, amended by D6 and D7 (spec_amendment records in decisions.jsonl, owner sign-off owed under fu-amend-aai-authored-commits-no-notes).
- Dispatch note: the dispatch named areas to "look hard at" but did not pre-rate severity or exclude any area. I reviewed the full delta.

## Round-1 findings
- NB-1 (TEST-6434 did not pin the pin-changed conjunct): **resolved.** The fixture 'chore(sync): hand edit under layer' (.aai/prompt-d.md, with a tracked stamped pin from an earlier commit) is expected listed. Reviewer mutation `s/paths.includes(PIN_PATH) && //` on a scratch copy: TEST-6434 goes from pass 1 / fail 0 to pass 0 / fail 1.
- NB-3 (untracked-pin downstreams get no relief): **resolved** by rule a2 (D6/D7), with TEST-6435 and TEST-6436. One gap remains for audits run from a worktree or clone (see cannot_verify).
- NB-2 (detector blind spots): already promoted to fu-commit-inventory-shell-string-blind (P3). Not part of this delta.

## AC walk evidence
Reviewer runs:
- `env -u AAI_ROLE bash tests/skills/test-aai-release-notes.sh test_6434`, then the same for test_6435 and test_6436. Each exits 0 and prints PASS.

Mutations, run with `node --test` against a `git archive HEAD` copy in the session scratchpad. The worktree was not touched.

| Mutation | Result |
|---|---|
| Drop the a1 pin conjunct (NB-1) | TEST-6434 fails |
| TEST-6435 declared mutation (`pinInCheckout` test replaced by false) | TEST-6435 fails |
| TEST-6436 declared mutation (CLAUDE.md added to SYNC_ROOT_FILES) | TEST-6436 fails |
| Drop `read.pinAtCommit() === null` | One of 6434-6436 fails |
| Drop the CLOSE_EVENT witness | TEST-6435 fails |
| Drop the `aai-` prefix in SYNC_MANAGED_PATH | TEST-6436 fails |
| Drop the `!shipped.length` guard | Nothing fails. INFO: the guard is unreachable from the only caller, which `continue`s on unshipped commits first. |

TEST-6436 ratchet: it pins the four stepSkillTree/stepIndex call strings, the exact aai-bootstrap OUTPUT_PATHS line, and that every template skill folder in this repository is named aai-*. I checked aai-sync.mjs:864-871: stepIndex copy-replaces `.codex/skills` and `.gemini/skills` as whole trees, so exempting those trees matches the writer. aai-bootstrap's generated skills are all aai-* (aai-bootstrap.mjs planSkills). The ratchet does not check the bootstrap skill names, nor that the exempt regex excludes the `aai-project-*` names reserved for project-owned skills. BLOCKING-1 is the result.

## Findings

### BLOCKING-1: project-owned `aai-project-*` skills are exempt under a2
See the YAML block. Repro, run by the reviewer with `node <file>`:

```js
import { aaiAuthoredExemption } from '/Users/ales/Projects/aai-worktrees/aai-commits-no-notes/.aai/scripts/release-notes-gate.mjs';
const rec = ':100644 100644 aaaaaaa bbbbbbb M';
const read = { pinAtCommit: () => null, pinInCheckout: () => '- Template commit: 0123456789abcdef0123456789abcdef01234567\n', addedEvents: () => '' };
console.log(aaiAuthoredExemption('feat: add deploy guidance', [rec, '.claude/skills/aai-project-deploy/SKILL.md'], read));
// prints: vendored layer update   (expected: '' — listed)
```

Suggested fix (remediate in tree):
- Change the regex to `^\.(?:claude|agents)\/skills\/aai-(?!project-)[^/]+\/`.
- Add an `aai-project-deploy` case to TEST-6436, expected listed.
- Optionally ratchet the reserved prefix against the aai-sync conflict text.

The spec D7 wording ("every template skill and every aai-bootstrap skill is named aai-*") should also name the `aai-project-*` exclusion. That is a disclosed additive amendment.

### NB-1 (round 2): the product page overstates the a1 rule
See the YAML block. Recommended disposition: remediate in tree (P3, documentation only). Scope the last sentence of the bullet to "In a project that gitignores `.aai/`, an update that also edits ...".

## Correctness notes (no finding)
- The release-finish call site is read-only:
  - `git cat-file blob` returns null on a non-zero status, which means untracked or deleted at the commit.
  - The working-tree pin is read with fs.readFileSync and gives '' on error.
  - `git show --format= --no-ext-diff --no-renames <commit> -- docs/ai/EVENTS.jsonl` reads the commit's patch.

  Nothing is written.
- Rule a2 cannot fire in the source repository: its pin is tracked, so pinAtCommit is not null, and it holds the placeholder. In a downstream that tracks .aai/, a2 also stays off because the pin is tracked. A commit that runs `git rm --cached -r .aai` deletes the pin, so pinAtCommit is null and every shipped path is under .aai/. That commit is exempt as a "vendored layer update". INFO: it removes the layer from tracking and ships nothing user-facing.
- Rule b:
  - The subject alone never exempts. Every shipped path must be docs/USER_GUIDE.md or under docs/product/, and the commit must either add a `work_item_closed` event or carry a ceremony subject.
  - CLOSE_EVENT matches only added (`+{`) compact-JSON lines. close-work-item writes compact JSON (checked in EVENTS.jsonl), and a removed event line does not match (probe).
  - INFO, sanctioned by D6: a direct commit that adds a substantive new product page together with a close event is exempt whatever its subject. The feature's code commits stay listed.
- Rule a2 also exempts hand edits of aai-bootstrap's generated skills (for example `.claude/skills/aai-deploy/SKILL.md`). INFO: D7 sanctions this, and bootstrap regenerates those files.
- CHANGELOG entry: it uses the per-entry `## [unreleased] — <title>` heading and its claims match the code.
- Product page: `aaiAuthoredExemption` is listed among the exports, which is correct. INFO: the frontmatter `updated: 2026-10-29` was not bumped.

## Warning dispositions (H6), recommended
1. BLOCKING-1: remediate in tree before PR, with a RED-first TEST-6436 case. It needs an additive D7 disclosure.
2. NB-1 (r2): remediate in tree. This is a one-sentence change to the product page.

## Next steps
Remediate BLOCKING-1 and NB-1 (r2). Then run a delta re-review of release-notes-gate.mjs, the TEST-6436 change and the product page.

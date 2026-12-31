# Code review: close-feedback-and-node-rfcs (head 1897cf55)

spec_compliance: PASS
code_quality: PASS (4 NON-BLOCKING findings, 0 BLOCKING)

Scope: git diff origin/main...HEAD, against the frozen draft spec. AC rows are "planned" on purpose until close.

## Walk of the AC rows
- Spec-AC-01: DOC_ID_RE is anchored and takes only a document number; the only reader of evidence_ref in a transmit path is safeEvidenceRef (grep of .aai/scripts: upsert line 698, triage allowlist line 53, capture side only). TEST-9040 run: PASS. Covers a path, a path containing a number, a bare folder, and a number; checks draft, ledger, gh argv, stdout/stderr.
- Spec-AC-02: TEST-9041 run: PASS (one-slash paths, both separators, summary, description, proposal; proposal files sit in pending-issues so the helper sees them).
- Spec-AC-03: TEST-9042 run: PASS. Help, post-publish text, skill prompt, FRICTION_PROTOCOL and product page all changed.
- Spec-AC-04: TEST-9043 run: PASS; figures in the RFC are internally consistent (719+71=790; 54 by hand - 25 = 29; 38+2+6=46; 38/46 = 83%).
- Spec-AC-05: TEST-2310 and TEST-2623 run: PASS; nine targets, nine reconciliation rows; 17% byte claim recomputes (59,764 to 49,443).
- Spec-AC-06: TEST-9044 run: PASS; median of 86,92,95,93,70 is 92.
- Spec-AC-07: TEST-9045 run: PASS; ride-select validate: "roadmap OK ... 0 wave-2 item(s)"; next still resolves.
Also run: test-aai-prompt-diet, test-aai-feedback-triage, test-aai-feedback-status: PASS.
No tracked-but-ignored files (git ls-files -ci empty). No absolute paths or private names in added lines; the only foreign-looking tokens are the synthetic fixture names in the test.

## Findings

1. NON-BLOCKING - tests/skills/lib/ci-body-recheck.test.mjs:296. The changed assertion is `/^status: done$/m` over the whole file, not the frontmatter. Any line `status: done` in the RFC body (a code block, a quoted row) satisfies it, so it could pass while the frontmatter says something else. Every other changed status test reads the frontmatter. Fix: slice the frontmatter first, as recheck.test.mjs does.

2. NON-BLOCKING - stale "slice" wording left next to the edited lines. .aai/SKILL_FEEDBACK_TRIAGE.prompt.md:32 ("always false in this slice"), .aai/scripts/aai-feedback-triage.mjs:233 ("LOCKED in this slice") and :279 ("review/auto land in a later slice"). The same ride rewrote the neighbouring lines to say auto is dropped, so these now contradict RFC-0012 phase 4 "dropped". Fix: same one-line rewording as lines 7 and 85 of that file.

3. NON-BLOCKING - hidden user-visible change not in CHANGELOG or spec: the stderr text of the refused auto mode changed from "locked until a later slice" to "not available" (aai-feedback-upsert.mjs, main()), and the help text for auto and for the post-publish line changed. No test pins the old strings, so nothing broke, but it is a changed message. Fix: one clause in the CHANGELOG entry, or accept as wording-only.

4. NON-BLOCKING - amendment coverage. Spec amendments exist for all six specs in the Links list plus SPEC-0313 (measurement). Not recorded: SPEC-0372, the owner of the product page whose "Limits" bullets were rewritten (analysis comments no longer "paths", new limits). It is a doc-only narrowing and the product page itself is updated, so I treat it as optional, but the convention (additive-with-disclosure) would add one unsigned line. Related: the follow-up fu-docs-repeat-foreign-doc-path states that two committed docs still repeat a foreign document path in this public repo; that is a known, recorded, owner-deferred residue and is not caused by this diff.

Minor notes (no action required):
- The three synthetic fixture paths now appear in docs/INDEX.md "Broken references" (+3 rows). Harmless noise, regenerated mechanically.
- everything_shown is a new helper here (not a changed one). It redirects cat errors to /dev/null, so a missing file makes the "not contains" assertions vacuous; both new tests guard this with a positive assertion (skill line, create count, or a refusal rc plus empty GH_CALLS), so they do not pass for the wrong reason.
- RFC-0017 reconciliation wording "the follow-up was dropped" is accurate (fu-parity-win-odd-root-cause dropped 2026-12-27) but a successor row tracker (fu-parity-odd-row-tracker-successor) is still open; a normal reader will not know the term "odd root folders". Consider one plain sentence.
- Residual risk stated by the spec and documented: a file name without a folder or a name written as words passes the redactor in description/skill/phase/pin; the owner reads the line before --confirm.

## Hidden behaviour changes
- evidence_ref with docs/ path: line omitted (intended). A value like "SPEC-0113-name" (not a pure number) is also omitted (intended, tested).
- wave_2 left as an empty key; the loader and `next` handle it.
- aai-state scheduling weight 512 to 92: CI ordering only.

## cannot_verify
- The five hosted run seconds for aai-state (86,92,95,93,70) and that each run is a passing main run (no network read performed; the audit checks the median against the sample, not the sample against GitHub).
- RFC-0012 and RFC-0017 measured figures (46 reports, 2,319 observations, 1,014 s / 1,525 s / 246 s CI medians, parity harness passed): derived from private local records and GitHub history.
- The statement that eight public reports carried a foreign document path (a judgement, by the owner).
- Full sweep and CI behaviour; Windows legs.
- That reports already published remain unedited (by design, Won't do).

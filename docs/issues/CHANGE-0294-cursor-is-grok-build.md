---
id: cursor-is-grok-build
type: change
number: 294
status: done
frozen_sha256: 42176dbf741ed683e563b2d897bdd4339c98b2ef9e35500e74d73f468ff77b0f
ceremony_level: 0
links:
  pr: []
  commits: []
---

# Cursor is now Grok Build: source URLs and wording

SPEC-FROZEN: true

Ceremony justification: level 0. URLs, comments and user-facing wording only; no executable line changes (the harness.mjs edit is inside its header comment), and the two test edits move pins (a hash and URL needles) to the new bytes. No `protected_paths_l3` path is touched. Independent validation and one code review still run.

## Technical note

Tech-note for this level-0 change; it carries the frozen contract (WORKFLOW.md "Ceremony levels", L0 row).

- Implementation strategy: direct. Rationale: wording and URL edits whose regression guards already exist (TEST-3704 pins the routine URLs, TEST-3001 pins the Cursor rule hash). Those pins go red on the edited bytes and are moved in the same change; TEST-3704 also gains the two old URLs as retired needles, so a revert of the routine fails it.
- Worktree recommendation: not_needed. Rationale: the ride already runs in its own worktree `/Users/ales/Projects/aai-worktrees/cursor-is-grok-build` on branch `docs/cursor-is-grok-build`.
- Code review required: true. Inline review scope: `.aai/routines/ROUTING_REFRESH.routine.md`, `.aai/system/PRICING.yaml`, `.aai/system/HARNESS_SHIMS.md`, `.cursor/rules/aai.mdc`, `.aai/system/HARNESS_SKILLS.yaml`, `.aai/scripts/lib/harness.mjs`, `docs/product/provider-adapter-registry.md`, `docs/product/consumer-config.md`, `docs/product/aai-doctor.md`, `tests/skills/test-aai-routine.sh`, `tests/skills/test-aai-harness-shims.sh`, `CHANGELOG.md`, `docs/ai/decisions.jsonl`, this document, against `origin/main`.
- Companion obligations: none. No `.aai/*.prompt.md` or `.aai/AGENTS.md` bytes (TEST-010, TEST-012 and TEST-3278 measure only that glob plus INTAKE_COMMON, STATE_FALLBACK and ROLE_COMMON), and no new `.aai/**` file.
- Registry items closed by this scope: none. `node .aai/scripts/follow-ups.mjs list` holds no item on the Cursor rename; `fu-effort-params-cursor-accepted` concerns the `cursor` value, which stays.
- Seams: the `cursor-rule` fragment in HARNESS_SHIMS.md renders `.cursor/rules/aai.mdc` through `sync-harness-skills.mjs` (TEST-001 regenerates and hashes it); the routine body is what the ROUTING_REFRESH emitter renders for every harness (TEST-002 reads the rendered text, not the source file).
- Material untested risk: whether the `grok` TUI sets any `CURSOR_*` variable needs a live session; recorded as follow-up `fu-grok-terminal-ui-harness`.

Wording rule: the first mention in each edited passage says "Grok Build (formerly Cursor)"; later mentions in the same passage may say "Grok Build". Code values, keys and paths (`cursor`, `routing_override@cursor`, `cursor-pricing`, `.cursor/`) are unchanged.

## Summary
- Point the stale Cursor and xAI rate-card URLs at docs.grok.com, say "Grok Build (formerly Cursor)" in the user-facing text, and record in the harness detector header what the rename means for detection. The harness value `cursor` stays.

## Motivation / Business Value
- SpaceX acquired Cursor (Cursor blog, 2026-08-14). On 2026-11-30 grok.com announced that the Cursor desktop app becomes Grok Build; the agent surface is the "Agents Window" (https://grok.com/news/cursor-is-now-grok-build).
- The old `cursor.com/docs/*` URLs answer 308 (permanent) to `docs.grok.com/build/*`. The routine `.aai/routines/ROUTING_REFRESH.routine.md` itself says a `sources:` URL that moved is updated to the vendor's current page in the same change, and its body still cites `cursor.com/docs/models-and-pricing` and `docs.x.ai/developers/models`.
- Users who read "Cursor" in the shipped Cursor rule, the product docs and the PRICING notes look for a product name that no longer exists.
- Research: `/private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/research-cursor-grok-build.md` (spike 2026-12-10, primary sources only; recommendation (b), a CHANGE intake, approved by the owner on 2026-12-10).

## Scope
- In scope:
  - Source URLs: `.aai/routines/ROUTING_REFRESH.routine.md` (Cursor rate card and the xAI model page) and the `pricing_meta` comment lines of `.aai/system/PRICING.yaml` that still cite `cursor.com/docs/models-and-pricing`.
  - Wording "Grok Build (formerly Cursor)": `.aai/system/HARNESS_SHIMS.md` `cursor-rule` fragment (and the regenerated `.cursor/rules/aai.mdc`), the D2/D3 comments of `.aai/system/HARNESS_SKILLS.yaml`, `docs/product/provider-adapter-registry.md`, `docs/product/consumer-config.md`, `docs/product/aai-doctor.md`, and the `notes:` of the three `cursor-pricing` rows of `.aai/system/PRICING.yaml`.
  - The header comment of `.aai/scripts/lib/harness.mjs`: the Agents Window still sets `CURSOR_AGENT`, `CURSOR_TRACE_ID` is unverified, and the `grok` Terminal UI (GROK_* env only) resolves to `unknown` until a live check.
  - Tests that pin the old URLs or the old shim bytes, one CHANGELOG entry, one follow-up `fu-grok-terminal-ui-harness` (P3).
- Out of scope:
  - The harness value `cursor`, `HARNESS_VALUES`, the `detectHarness` logic, `.cursor/` paths, config keys such as `routing_override@cursor`, and the PRICING keys (`cursor-pricing`, `cursor-grok-4.6`).
  - `.aai/system/MODEL_ROUTING.yaml` (users still choose their model; another ride edits it).
  - Supporting the `grok` Terminal UI as a harness (an RFC if the owner wants it; research option (c)).
  - Historical text: CHANGELOG entries already released, closed intakes and specs, and the dated history comments in PRICING `pricing_meta`.

## Affected Area
- Pricing source comments and the ROUTING_REFRESH routine body (vendored to consumers).
- The Cursor rule shim fragment, synced to consumers as `.cursor/rules/aai.mdc`.
- Product docs for the provider adapter registry, consumer config and aai-doctor.
- Comment-only header of the harness detector.

## Desired Behavior (To-Be)
- The routine names `https://docs.grok.com/build/agents-window/models-and-pricing` as the rate card for the `cursor` rows and `https://docs.grok.com/developers/models` as the xAI model and price page. Both answered HTTP 200 on 2026-12-10.
- No shipped, current-tense text calls the product only "Cursor"; it says "Grok Build (formerly Cursor)" at first mention, and the harness value stays `cursor`.
- The harness.mjs header tells the next reader which signals are verified and that the TUI is a known gap.

## Requirement acceptance criteria
- AC-001: `.aai/routines/ROUTING_REFRESH.routine.md` and the `pricing_meta` comments of `.aai/system/PRICING.yaml` cite the docs.grok.com URLs and no longer cite `cursor.com/docs/models-and-pricing` or `docs.x.ai/developers/models` in current-tense text; each new URL resolved with HTTP 200 before it was written.
- AC-002: The user-facing files in scope say "Grok Build (formerly Cursor)"; the harness value `cursor`, `HARNESS_VALUES` and the `detectHarness` logic are byte-unchanged.
- AC-003: The `.aai/scripts/lib/harness.mjs` header records the `CURSOR_AGENT`, `CURSOR_TRACE_ID` and `grok` TUI facts, and follow-up `fu-grok-terminal-ui-harness` (P3) is open in `docs/ai/decisions.jsonl`.
- AC-004: The pinned tests follow the new bytes (routine URL needles, shim D2 hash) and the affected suites pass.

## Verification

- Each new URL answered HTTP 200 with `curl -s -o /dev/null -w '%{http_code}'` on 2026-12-10 before it was written; the old `cursor.com/docs/models-and-pricing` answers 308 to the new rate card.
- Suites through the wrapper: `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/<suite>.sh` for aai-harness-shims, aai-hygiene-pack, aai-routine, aai-pricing and aai-orchestration-dispatch; selected plus CORE between rounds, one full sweep with `AAI_TEST_TIMEOUT=3600` before close.
- `node .aai/scripts/sync-harness-skills.mjs --check` exits 0.

## Acceptance Criteria Mapping

| Requirement | Spec-AC | Verification | Observable and evidence |
|-------------|---------|--------------|-------------------------|
| AC-001 | Spec-AC-01 | TEST-002, TEST-003 | The rendered routine names the docs.grok.com URLs and neither old URL; PRICING.yaml has zero `cursor.com/docs/models-and-pricing` hits. |
| AC-002 | Spec-AC-02 | TEST-001, TEST-004, TEST-005 | The Cursor rule renders from the edited fragment at the new pinned hash; each in-scope file carries the new wording; detection is unchanged. |
| AC-003 | Spec-AC-03 | TEST-006 | The header carries the three facts and the follow-up is open. |
| AC-004 | Spec-AC-04 | TEST-001, TEST-002, TEST-005 | The moved pins pass in their suites. |

## Constitution deviations

None.

## Acceptance Criteria Status

| Spec-AC | Description | Status | Evidence | Review-By | Notes |
|---------|-------------|--------|----------|-----------|-------|
| Spec-AC-01 | The ROUTING_REFRESH routine as rendered SHALL cite `https://docs.grok.com/build/agents-window/models-and-pricing` and `https://docs.grok.com/developers/models` and SHALL NOT cite `https://cursor.com/docs/models-and-pricing` or `https://docs.x.ai/developers/models`; `.aai/system/PRICING.yaml` SHALL contain zero occurrences of `cursor.com/docs/models-and-pricing`. | done | docs/ai/reports/VALIDATION-20261210T165323Z-cursor-is-grok-build.md (TEST-002, TEST-003) | — | |
| Spec-AC-02 | The `cursor-rule` fragment, the HARNESS_SKILLS.yaml D2/D3 comments, the three product docs and the three `cursor-pricing` row notes SHALL each contain `Grok Build (formerly Cursor)`; `HARNESS_VALUES` SHALL still equal claude, codex, gemini, cursor, unknown and `detectHarness` SHALL still map `CURSOR_AGENT` to `cursor`. | done | docs/ai/reports/VALIDATION-20261210T165323Z-cursor-is-grok-build.md (TEST-001, TEST-004, TEST-005) | — | |
| Spec-AC-03 | The header comment of `.aai/scripts/lib/harness.mjs` SHALL name `CURSOR_AGENT` as set by the Grok Build Agents Window, `CURSOR_TRACE_ID` as unverified and the `grok` Terminal UI as resolving to `unknown`; `docs/ai/decisions.jsonl` SHALL hold an open follow-up `fu-grok-terminal-ui-harness` with severity P3. | done | docs/ai/reports/VALIDATION-20261210T165323Z-cursor-is-grok-build.md (TEST-006) | — | |
| Spec-AC-04 | TEST-3001 SHALL pass with `D2_CURSOR` equal to the sha256 of the regenerated `.cursor/rules/aai.mdc`, and TEST-3704 SHALL pass with the new URL needles and the two old URLs listed as retired. | done | docs/ai/reports/VALIDATION-20261210T165323Z-cursor-is-grok-build.md (TEST-001, TEST-002; full sweep 148/149 pass, 1 env skip) | — | |

## Test Plan

| Test ID | Spec-AC | Type | File path (expected) | Description | Status |
|---------|---------|------|----------------------|-------------|--------|
| TEST-001 | Spec-AC-02, Spec-AC-04 | integration | tests/skills/test-aai-harness-shims.sh | `env -u AAI_ROLE bash tests/skills/test-aai-harness-shims.sh --test TEST-3001`: the six shims regenerate from the registry and `.cursor/rules/aai.mdc` hashes to the moved `D2_CURSOR`. Red on the edited fragment before the pin moves. | green |
| TEST-002 | Spec-AC-01, Spec-AC-04 | integration | tests/skills/test-aai-routine.sh | `env -u AAI_ROLE bash tests/skills/test-aai-routine.sh test_3704_routing_refresh_full_table`: the rendered routine for four harnesses names the new URLs and no retired one. Red on the pre-change routine once the needles move. | green |
| TEST-003 | Spec-AC-01 | inspection | .aai/system/PRICING.yaml | `node -e "const s=require('fs').readFileSync('.aai/system/PRICING.yaml','utf8'); if (s.includes('cursor.com/docs/models-and-pricing')) process.exit(1)"` exits 0. Red on the pre-change file. | green |
| TEST-004 | Spec-AC-02 | inspection | docs/product/consumer-config.md | `node -e "const fs=require('fs'); const fl=['.aai/system/HARNESS_SHIMS.md','.cursor/rules/aai.mdc','.aai/system/HARNESS_SKILLS.yaml','docs/product/provider-adapter-registry.md','docs/product/consumer-config.md','docs/product/aai-doctor.md','.aai/system/PRICING.yaml']; for (const f of fl) if (!fs.readFileSync(f,'utf8').includes('Grok Build (formerly Cursor)')) { console.error(f); process.exit(1) }"` exits 0. Red on the pre-change tree. | green |
| TEST-005 | Spec-AC-02, Spec-AC-04 | unit | tests/skills/test-aai-orchestration-dispatch.sh | `env -u AAI_ROLE bash tests/skills/test-aai-orchestration-dispatch.sh test_048_pure_detect_harness_ladder`: the detection ladder, `CURSOR_AGENT` and `CURSOR_TRACE_ID` to `cursor` included, is unchanged. | green |
| TEST-006 | Spec-AC-03 | inspection | .aai/scripts/lib/harness.mjs | `node -e "const fs=require('fs'); const h=fs.readFileSync('.aai/scripts/lib/harness.mjs','utf8'); const l=fs.readFileSync('docs/ai/decisions.jsonl','utf8'); for (const n of ['Agents Window','CURSOR_TRACE_ID is unverified','GROK_','fu-grok-terminal-ui-harness']) if (!h.includes(n)) process.exit(1); if (!l.includes('fu-grok-terminal-ui-harness')) process.exit(2)"` exits 0, and `node .aai/scripts/follow-ups.mjs list --ref cursor-is-grok-build` shows the item open at P3. Red on the pre-change tree. | green |

## Constraints / Risks
- The harness value must not change: it matches the `CURSOR_AGENT` env var and the `.cursor/` paths the vendor still documents (research, Evidence table).
- `CURSOR_TRACE_ID` was not found in the current docs; it stays as a harmless second signal.
- The `grok` TUI documents only `GROK_*` env vars, so it most likely resolves to `unknown`; confirming needs a live TUI session (follow-up).
- The shim fragment is hashed (`D2_CURSOR` in tests/skills/test-aai-harness-shims.sh); the pin moves with the bytes.
- No secret is referenced.

## Notes
- Rule (project): ".aai/routines/ROUTING_REFRESH.routine.md:74-76: A `sources:` URL that moved is updated to the vendor's current page in the same change, and a retired page is never cited." The `sources:` entries of PRICING.yaml were already moved on 2026-12-10 (chore/routing-refresh-2026-12); this change finishes the comments and the routine body.
- The $60B acquisition price appears only in press coverage and is not used.
- Autopilot defaults (/aai-ship): human_time_minutes null; Planning decides the strategy.
- Amendment 2026-12-10 (after validation round 1, B-2): the intake bullet heading `## Acceptance Criteria` was renamed `## Requirement acceptance criteria`, because `validation-outcome-check.mjs` reads the first `## Acceptance Criteria` heading and found no Spec-AC ids there. No criterion, test or scope changed. Recorded with `spec-amend.mjs add --signoff none`; the owner signs on merge.

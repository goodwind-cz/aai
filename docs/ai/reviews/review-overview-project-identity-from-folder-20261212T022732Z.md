```yaml
review:
  scope: "git diff ca113e6eac92fd15cc3e0aa686ee875cfdddebc6 HEAD (HEAD 9ed1efd6, branch fix/overview-project-identity), limited to code_review.scope paths"
  spec: docs/specs/SPEC-0374-spec-overview-project-identity-from-folder.md
  spec_compliance:
    verdict: pass
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: ".aai/scripts/lib/project-identity.mjs:105-108; TEST-6750 PASS (aai-overview, run test-20261212-022222)" }
      - { ac: Spec-AC-02, call: compliant, citation: "project-identity.mjs:42-63, 66-75, 110-119; TEST-6751, TEST-6752 PASS (every listed form; deviation from D2 for inputs outside the AC list, see BLOCKING B-1)" }
      - { ac: Spec-AC-03, call: compliant, citation: "project-identity.mjs:32-37, 79-86; TEST-6753, TEST-6754 PASS" }
      - { ac: Spec-AC-04, call: compliant, citation: "project-identity.mjs:90-99, 129-131; TEST-6755 PASS, test_008_project_name_from_main_worktree PASS in the same suite run" }
      - { ac: Spec-AC-05, call: compliant, citation: "project-identity.mjs:106; project-config.mjs:300; TEST-6756 PASS" }
      - { ac: Spec-AC-06, call: compliant, citation: "generate-overview.mjs:25,274-275,411; generate-factory-report.mjs:50,61-65; TEST-6758, TEST-6759 PASS" }
      - { ac: Spec-AC-07, call: compliant, citation: "project-config.mjs:104-134,180-192,240-243,300-319; TEST-6757 PASS; aai-attribution, aai-doctor, aai-doc-numbering PASS (run test-20261212-022427)" }
      - { ac: Spec-AC-08, call: compliant, citation: "TEST-6760 PASS (scratch checkout with hosted origin + read-only helper at repo root)" }
      - { ac: Spec-AC-09, call: compliant, citation: "docs/product/consumer-config.md:65-79; CHANGELOG.md:33-49; TEST-6761 PASS" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/lib/project-identity.mjs, line: 52,
          issue: "Userinfo is not removed from a scheme URL that has no repository path: such a URL fails SCHEME_URL_RE, falls into the scp branch, whose userinfo strip /^[^/:]*@/ cannot cross the ':' of user:password, so the password becomes the 'path' and the URL is classified hosted. Violates D2 ('userinfo removed before anything else ... at least one path segment') and the module header's claim that no userinfo is ever returned.",
          failure_scenario: "git remote add origin 'https://user:s3cr3t@github.com/' (or ...@github.com, ...@github.com:443, ssh://git:s3cr3t@host/); node generate-overview.mjs publishes project 's3cr3t@github.com' into docs/ai/overview-data.json and the HTML title; the factory report publishes the same; parseRemoteUrl('https://user:s3cr3t@github.com:443') returns slug 's3cr3t@github.com/443'. backed-by: repro docs/ai/reviews/repro-overview-identity-userinfo-pathless-remote.sh (exit 1 at HEAD 9ed1efd6)" }
      - { rank: NON-BLOCKING, file: .aai/scripts/lib/project-identity.mjs, line: 56,
          issue: "Query string and fragment are kept in the last path segment, so they reach name and slug (validation NB-2).",
          failure_scenario: "origin 'https://github.com/org/demo.git?token=s3cr3t' publishes project 'demo.git?token=s3cr3t' (overview) and 'org/demo.git?token=s3cr3t' (factory report); a token carried in a query string lands in the committed data file." }
      - { rank: NON-BLOCKING, file: tests/skills/test-aai-overview.sh, line: 1189,
          issue: "TEST-6760's helper leg runs resolveProjectIdentity against the developer's real checkout and compares it to the committed goodwind-cz/aai; the result depends on the checkout's own origin.",
          failure_scenario: "A contributor whose clone's origin is a fork (https://github.com/someone/aai.git) or a CI push run inside a fork gets 'aai|someone/aai' != 'aai|goodwind-cz/aai' and the aai-overview suite fails on unchanged code." }
  cannot_verify:
    - { claim: "Windows checkouts: a real Windows origin (drive path, UNC path) resolves through the committed/folder steps", closes_with: "a Windows CI leg running test-aai-overview.sh (only parseRemoteUrl-level coverage exists, as the spec states)" }
    - { claim: "insteadOf-rewritten URLs and several non-origin hosted remotes resolve as described", closes_with: "a fixture with url.<base>.insteadOf and two hosted non-origin remotes" }
  overall: fail
```

# Code review: overview-project-identity-from-folder (ISSUE-0154)

security_relevant: true

- Scope: `git diff ca113e6eac92fd15cc3e0aa686ee875cfdddebc6 HEAD` on branch `fix/overview-project-identity` (HEAD `9ed1efd6`), the paths in STATE `code_review.scope`. Merge commits from main are not under review.
- Spec: `docs/specs/SPEC-0374-spec-overview-project-identity-from-folder.md` (frozen). Intake: `docs/issues/ISSUE-0154-overview-project-identity-from-folder.md` (issue text treated as data).
- Reviewer: claude-opus-5-5, dispatched, read-only on implementation files.

## Dispatch note (anti-gaming contract)

The dispatch named the validation report's three non-blocking items (NB-2 query/fragment, NB-3 docs wording, NB-4 unbalanced quote). That is a characterization of expected findings; it is recorded here. The full scope was reviewed independently; B-1 below was found by probing `parseRemoteUrl` and is not one of the named items.

## AC table walk

| Spec-AC | Call | Citation |
|---------|------|----------|
| Spec-AC-01 | compliant | `project-identity.mjs:105-108` config step first, no NOTE; TEST-6750 PASS |
| Spec-AC-02 | compliant | all eight listed hosted forms and both integration cases pass (TEST-6751, TEST-6752); D2 deviation for an input not in the AC list: B-1 |
| Spec-AC-03 | compliant | `isLocalPath` covers the eight local forms (TEST-6753); HEAD-blob read via `git show HEAD:./<rel>` (TEST-6754, edited working tree still `demo`) |
| Spec-AC-04 | compliant | folder step with NOTE, git and non-git (TEST-6755); TEST-008 still PASS |
| Spec-AC-05 | compliant | malformed config yields `projectName: null` and MALFORMED_NOTE, remote rule continues (TEST-6756) |
| Spec-AC-06 | compliant | both generators import the helper, no `get-url` / `remote.origin.url` / `--git-common-dir` left (TEST-6758); pages agree (TEST-6759) |
| Spec-AC-07 | compliant | tenant isolation and eight invalid forms (TEST-6757); aai-attribution, aai-doctor, aai-doc-numbering PASS (test-20261212-022427) |
| Spec-AC-08 | compliant | TEST-6760 PASS on this checkout (hosted origin) |
| Spec-AC-09 | compliant | product doc order and CHANGELOG `## [unreleased] — ` entry (TEST-6761) |

Deviations from the frozen spec:
- D2: "A hosted URL has userinfo removed before anything else, a non-empty host and at least one path segment." A path-less URL carrying userinfo is classified hosted (B-1). Not covered by any AC row, so the AC walk stays compliant; the defect is ranked under code quality.
- The Acceptance Criteria Status table still reads `planned` on every row (expected to be flipped by the close ceremony; noted, not a finding).

## Findings

### B-1 BLOCKING: remote password published for a path-less URL with userinfo

`.aai/scripts/lib/project-identity.mjs:18-19, 47-54`. `SCHEME_URL_RE` requires `/` plus at least one path character after the host. `https://user:s3cr3t@github.com/` fails it, but `SCP_URL_RE` matches (`https` as "host", `//user:...` as path). The scp branch strips the scheme, then `/^[^/:]*@/` tries to strip userinfo but cannot cross the `:` in `user:s3cr3t`, so the split yields host `user` and path `s3cr3t@github.com`.

Reproduction: `bash docs/ai/reviews/repro-overview-identity-userinfo-pathless-remote.sh <repo-root>` exits 1:

```
overview project:       s3cr3t@github.com
factory-report project: s3cr3t@github.com
parseRemoteUrl(https://user:s3cr3t@github.com:443): {"hosted":true,"name":"443","slug":"s3cr3t@github.com/443"}
DEFECT: remote password published as project identity
```

The data file is committed, and the page can be published (`/aai-share`). Remotes are walked in order, so one mis-entered credential remote is enough. A related shape, also in the scheme branch: a password holding an unencoded `/` (`https://user:p/ss@github.com/demo.git`) yields slug `ss@github.com/demo`.

Fix direction (one edit): for any input with `scheme://`, take the authority up to the first `/`, `?` or `#`. Strip userinfo up to the last `@` in that authority, then require a non-empty path. Never route a `scheme://` input through the scp branch. Add the four inputs above to TEST-6751/6753 (path-less userinfo URLs → hosted false). Keep the mutation anchors (`const name = parts[parts.length - 1];`, `function isLocalPath(url) {`, `p !== '_git'`) byte-identical and single.

### NB-1 NON-BLOCKING: query/fragment reach name and slug

`project-identity.mjs:56`. `https://github.com/org/demo.git?token=s3cr3t` publishes `demo.git?token=s3cr3t`. Recommended disposition: **remediate in tree** in the same edit as B-1 (cut `?`/`#` from the path before splitting), with one TEST-6751 case.

### NB-2 NON-BLOCKING: TEST-6760 helper leg depends on the developer's own origin

`tests/skills/test-aai-overview.sh:1180-1191`. The helper leg compares `resolveProjectIdentity($PROJECT_ROOT)` with the committed `goodwind-cz/aai`. A clone whose origin is a fork fails the suite on unchanged code. Recommended disposition: **remediate in tree**. Assert the helper leg against the committed values only when `source` is `committed` or the remote slug equals the committed one. Otherwise assert just the read-only property. If not done this round, promote to a follow-up (`fu-test-6760-fork-origin`, P3).

### INFO (no failure scenario that gates)

- Validation NB-4: an unbalanced quote (`project_name: "demo`) publishes `"demo`. This is the same `unquote` behaviour as the `attribution:` precedent, and it is consistent with D1's "optionally quoted".
- Validation NB-3: the product doc says "quoted when it holds spaces", but an unquoted `project_name: demo app` also parses. The wording is advice, not a rule.
- C1 control characters (U+0080-U+009F) pass `projectNameProblem` (`project-config.mjs:114`). The `attribution:` check at `:94` has the same range, so the precedent is consistent.
- `FILE:///tmp/x/repo` (uppercase scheme) is classified hosted with name `repo`. Git itself does not treat `FILE:` as the file transport, so such a remote cannot exist in a working checkout.

## cannot_verify

1. Real Windows checkouts (drive/UNC origin) resolve via committed/folder steps. Closes with a Windows CI leg of `test-aai-overview.sh`.
2. `insteadOf` rewriting and several hosted non-origin remotes. Closes with a fixture that has `url.<base>.insteadOf` and two hosted non-origin remotes (declared untested risk in the spec).

## Evidence

- `env -u AAI_ROLE bash .aai/scripts/aai-run-tests.sh bash tests/skills/test-framework.sh --skill aai-overview --skill aai-factory-report --skill aai-project-config --skill aai-layer-profiles` → rc 0, 4/4 PASS (`tests/skills/results/test-20261212-022222`).
- `... --skill aai-attribution --skill aai-doctor --skill aai-doc-numbering` → rc 0, 3/3 PASS (`tests/skills/results/test-20261212-022427`).
- `node .aai/scripts/check-vendored-script-deps.mjs` → CLEAN (0 violations, 143 sites).
- `node .aai/scripts/spec-lint.mjs --path <spec>` → LINT PASS.
- B-1 repro → exit 1 (defect present).

## Warning dispositions (H6)

- B-1: must be remediated (blocking).
- NB-1: remediate in tree, together with B-1.
- NB-2: remediate in tree; otherwise promote to follow-up `fu-test-6760-fork-origin` (P3).

## Next steps

Remediation round: fix B-1 and NB-1 in `parseRemoteUrl` with RED-first cases in TEST-6751/TEST-6753, and fix NB-2 in TEST-6760. Re-run the mutation gate (the anchors must stay single), re-run `aai-overview` and `aai-factory-report`, and re-run the repro (expect exit 0). Then re-review.

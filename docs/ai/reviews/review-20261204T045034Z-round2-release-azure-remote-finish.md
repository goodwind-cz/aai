```yaml
review:
  scope: "1f3975da8db00bdd1a8db45878461944dc05cf4b...f004a3c6b003e6b68d0e5045aa7995bd47dc10fe"
  spec: docs/specs/SPEC-0342-spec-release-azure-remote-finish.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "TEST-5401; tests/skills/lib/aai-release.test.mjs:1127" }
      - { ac: Spec-AC-02, call: non-compliant, citation: ".aai/scripts/lib/platform-adapter.mjs:76-80,285,313; B-02" }
      - { ac: Spec-AC-03, call: compliant, citation: "TEST-5403; .aai/scripts/lib/release-submodule-pins.mjs:14-90" }
      - { ac: Spec-AC-04, call: compliant, citation: "TEST-5404; tests/skills/lib/aai-release.test.mjs:1227" }
      - { ac: Spec-AC-05, call: compliant, citation: "TEST-5405; .aai/scripts/release-finish.mjs:620-657" }
      - { ac: Spec-AC-06, call: compliant, citation: "tests/skills/test-aai-release-cut.sh:950-955; round-2 validation full-suite.log" }
  code_quality:
    verdict: fail
    findings:
      - rank: BLOCKING
        file: .aai/scripts/lib/platform-adapter.mjs
        line: 79
        issue: "B-02: the Windows Azure CLI argument gate rejects valid decoded repository/project names and Git branch names. backed-by: failing Node assertion recorded below"
        failure_scenario: "On Windows, origin https://dev.azure.com/acme/My%20Project/_git/repo resolves to project My Project; repoView supplies that value to azSpawnSpec, which returns az_arg_unsafe before Azure release PR lookup or creation. A valid version v9+patch or target branch release+support similarly fails PR listing."
  cannot_verify:
    - { claim: "Live Azure DevOps CLI, PR Update API, branch-policy and authorization behavior", closes_with: "A disposable authorized Azure project round trip with policy denial, completion and remote tag read-back" }
    - { claim: "Successful native Windows Azure release after B-02 remediation", closes_with: "A Windows PowerShell 5.1/pwsh run against an Azure fixture with spaces in the project or repository name and a valid plus-sign branch" }
  overall: fail
```

# Review, round 2 — release-azure-remote-finish

security_relevant: true

## Scope

Reviewed the intake, frozen spec and full committed diff from `1f3975da8db00bdd1a8db45878461944dc05cf4b` to `f004a3c6b003e6b68d0e5045aa7995bd47dc10fe` in the independent proof checkout. `git status --porcelain` showed only an uncommitted `docs/ai/EVENTS.jsonl` validation append, outside this explicit committed-diff scope. The previous report's B-01 origin-rewrite finding is fixed: both effective Git URLs must independently identify the bound Azure repository (`release-finish.mjs:143-150`), and TEST-5402 now rejects identical rewrites to an unrelated writable peer before local, Git or Azure PR writes (`aai-release.test.mjs:1180-1200`).

## Spec compliance

| AC | Call | Evidence |
| --- | --- | --- |
| Spec-AC-01 | Compliant | TEST-5401 checks the actual CLI plan, stable checkout and refs, absent journal, and no GitHub CLI call (`tests/skills/lib/aai-release.test.mjs:1127`). |
| Spec-AC-02 | Non-compliant | A valid Windows Azure project or repository name containing a space is rejected by `azSpawnSpec` before the bound PR can be found or created (`platform-adapter.mjs:76-80,283-285`). B-02 also affects PR source/target branch lookup (`platform-adapter.mjs:313`). The positive exact-head, policy, identity, pagination and rewrite tests pass on the POSIX fixture (TEST-5402). |
| Spec-AC-03 | Compliant | The helper reads gitlinks from the merge tree and checks fresh remotes recursively, including relative URLs (`release-submodule-pins.mjs:14-90`); TEST-5403 passes. |
| Spec-AC-04 | Compliant | TEST-5404 checks unavailable, missing mapping and nested pins and absence of local and remote tags (`aai-release.test.mjs:1227`). |
| Spec-AC-05 | Compliant | The tag uses an absent-ref lease, verifies annotated object, notes and peeled merge, and preserves conflicts on retry (`release-finish.mjs:620-657`); TEST-5405 passes. |
| Spec-AC-06 | Compliant | Independent full framework run passed 146 suites with one optional Hermes skip. GitHub, unsupported-host and local-only suites ran through `test-aai-release-cut.sh`, `test-aai-release.sh` and platform-adapter coverage. |

The independent round-2 targeted run passed TEST-5401 through TEST-5405, and the full framework exited 0 (146 passed, zero failed, one optional skip). TEST-5406 is still a Test Plan labeling deviation: its specified Bash suite passes, but neither a literal TEST-5406 case nor the spec's direct filtered Node command exists. The AC behavior has passing regression evidence. The frozen spec's AC rows and Test Plan remain `planned`/`pending`; the separate validation report records the permitted Rule-1 deferral, so those status fields are not treated as missing runtime proof here.

## Code quality

**B-02 — BLOCKING, `.aai/scripts/lib/platform-adapter.mjs:79`.** The existing Windows `cmd.exe` safety gate accepts only ASCII letters, numbers and a narrow punctuation set. The new Azure release `repoView` decodes the origin's project and repository path segments, then sends their names as CLI arguments (`:283-285`). Azure permits spaces in [project and Git repository names](https://learn.microsoft.com/en-us/azure/devops/organizations/settings/naming-restrictions?view=azure-devops), and Microsoft's [CLI example uses a project named `Fabrikam Fiber`](https://learn.microsoft.com/en-us/azure/devops/repos/git/repository-settings?view=azure-devops). On Windows, a release for `https://dev.azure.com/acme/My%20Project/_git/repo` stops at `az_arg_unsafe` before its first Azure PR read. The same gate rejects a repository name with spaces or Unicode. Azure `prList` passes the source or target branch through this gate during initial lookup, resume and dependent-PR cleanup; valid Git names such as `chore/release-v9+patch` and `release+support` also fail. PR writes use an input JSON file and ID-based route parameters; tag notes are handled by Git, so those seams do not add a separate finding.

**Failing check:** `azureRepoId('https://dev.azure.com/acme/My%20Project/_git/repo')` returns `acme/my project/repo`, while `azSpawnSpec(['repos','show','--repository','repo','--project','My Project','--org','https://dev.azure.com/acme','--detect','false','--output','json'],'win32').refused` returns `az_arg_unsafe`. A Node `assert.equal(...refused, undefined)` exited 1 with `actual: 'az_arg_unsafe'`. `git check-ref-format` accepted both plus-sign branch examples and tag `v9+patch`. Existing platform-adapter TEST-069 intentionally treats spaces as unsafe shell arguments; the release flow now needs a safe route for valid names. Remediate in tree with a Windows safe argument transport, retaining the current shell injection guard and a regression that exercises the actual release adapter.

## Cannot verify

The fixtures prove request shape and local Git behavior, but no live Azure CLI/PR Update API, branch policy or authorization round trip ran. A disposable Azure project with a policy refusal, successful completion and remote tag read-back would close this gap. Native Windows release success with valid names and branches needs a hosted run after B-02 is fixed. These evidence gaps are named separately from the demonstrated B-02 failure.

## Next step

Fix B-02 and re-run a Windows targeted regression, the Azure release tests and independent review. There are no NON-BLOCKING findings to disposition.

---
id: first-impression-after-install
type: issue
number: 182
status: done
user_visible: true
capability: aai-update
links:
  pr:
    - 805
  commits: []
---

# ISSUE DRAFT: what a new user meets first after an install is partly wrong

## Summary

- Six small faults a person meets right after installing AAI: skills that lead to a missing file, a command line that does not exist, a wrong catalog card, a skill description that leaves out a question, an outdated product name and an odd Docker tag.

## Type

- bug

## Impact

- Everybody who installs AAI with the core profile, or starts with Codex, Gemini or Grok Build. Nothing is lost, but the first steps fail or mislead.
- Severity: P3.

## Current Behavior

Observed on origin/main at 8069f8e7.

1. `fu-sync-core-profile-dangling-wrappers`: after `aai-sync.sh <target> --profile core` each of `.claude/skills`, `.codex/skills`, `.gemini/skills` and `.agents/skills` holds 22 skill wrappers whose `.aai/SKILL_*.prompt.md` the core profile does not install.
2. `fu-shim-prompt-file-flag-unverified`: `CODEX.md` and `GEMINI.md` tell the user to run `codex --prompt-file` and `gemini --prompt-file`. Neither vendor's command reference lists such a flag.
3. `fu-docs-hub-non-skill-prompt`: `generate-docs-hub.mjs` finds only prompts named `SKILL_*`. The card of `aai-tech`, which runs `.aai/TECH_EXTRACT.prompt.md`, has no prompt file and is called script-first.
4. `fu-ship-skill-desc-scope-question`: every copy of the `aai-ship` description says the ride pauses only at the merge. The intake asks one scope question before the ride.
5. `fu-grok-build-readme-skill-meta`: `README.md` and `.aai/SKILL_META.prompt.md` name the product only Cursor. The rest of the repository says "Grok Build (formerly Cursor)".
6. `fu-bootstrap-docker-tag-trailing-dash`: for a project with only a Dockerfile, bootstrap writes `docker build -t my-proj- .`, with a dash that belongs to nothing.

## Expected Behavior

- A core install has no skill wrapper whose prompt it does not install. Every documented start command exists. The catalog, the descriptions and the product name are right. The Docker tag has no trailing dash.

## Steps to Reproduce

1) Sync into a disposable repository with `--profile core` and look up the prompt file of every wrapper.
2) Compare the invocation line of `CODEX.md` and `GEMINI.md` with the vendors' command references.
3) Run `generate-docs-hub.mjs` and read the `aai-tech` entry of `docs/skill-catalog-data.json`.
4) Read the `aai-ship` description, `README.md` and `.aai/SKILL_META.prompt.md`.
5) Bootstrap a project that holds only a Dockerfile and read the build command.

## Verification

- For each point one test that fails on origin/main and passes after the fix.
- For point 1 also: a re-sync over an older core install, a return to the extended profile, and a wrapper the project wrote itself.
- The affected suites, one full sweep and CI are green.

## Constraints / Risks

- The sync deletes files in a user's project. It may remove only what is provably an AAI template wrapper.
- Bash and PowerShell launchers must agree, and the install parity check must stay strict: each divergence from the frozen reference is listed with a reason.
- Generated copies change through their generator, never by hand.
- Project rule in force: `.aai/system/PROFILES.yaml` says wrappers are independent of the profile and always synced. This work changes that rule on the owner's request.

## Confirmed Scope
Confirmed by: owner, by menu, 2026-12-27

### Will do
- A core-profile install no longer has skill wrappers whose prompt file the core prune removed, on a first install and on a re-sync over an older one. A wrapper the project wrote itself is never deleted.
- Check `codex --prompt-file` and `gemini --prompt-file` in the vendors' official documentation and correct `CODEX.md` and `GEMINI.md` through the shared generator fragment. The source is cited in the spec.
- The docs hub recognises prompts that are not named `SKILL_*`, so the `aai-tech` card has its prompt file and the right note.
- The `aai-ship` descriptions mention the scope question before the ride.
- "Grok Build (formerly Cursor)" where `README.md` and `.aai/SKILL_META.prompt.md` still name only Cursor in the present tense.
- No trailing dash in the Docker build tag of a Dockerfile-only project, with the divergence from the frozen reference recorded in its reviewed allowlist.

### Won't do
- New skills, a new install path, or a redesign of the docs.

### Behaviour changes
- A core-profile sync installs fewer skills and removes the unusable template wrappers of an older core install. Each removal is printed and reported. A sync with the extended profile brings all skills back.
- The generated Docker build command of a Dockerfile-only project uses a tag without the trailing dash.
